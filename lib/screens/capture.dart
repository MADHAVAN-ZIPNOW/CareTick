import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../trim.dart';
import 'camera.dart';
import 'forms.dart';
import 'pager.dart';
import 'photo.dart';
import 'review.dart';

Future<List<String>> pickPages() async => [
  for (final photo in await ImagePicker().pickMultiImage()) photo.path,
];

/// Small enough to send quickly, large enough to read handwriting.
Future<List<int>> shrink(String path) async =>
    await FlutterImageCompress.compressWithFile(
      path,
      minWidth: 1600,
      minHeight: 1600,
      quality: 85,
    ) ??
    await File(path).readAsBytes();

/// Collect the pages and confirm. Claude reads them and fills the sheet.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({
    super.key,
    required this.store,
    this.fromGallery = false,
    this.scan,
    this.pick = pickPages,
    this.prepare = shrink,
    this.api,
  });

  final Store store;
  final bool fromGallery;
  /// Takes the pages. Null means CareTick's own camera.
  final Future<List<String>> Function()? scan;
  final Future<List<String>> Function() pick;
  final Future<List<int>> Function(String path) prepare;
  final SheetApi? api;

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  late final SheetApi _api = widget.api ?? SheetApi(widget.store);
  final _photos = <String>[];

  /// What has been read already, so a retry only reads the rest.
  final _read = <String, FormPage>{};
  bool _reading = false;
  String _error = '';

  /// Set once every page is read, so that a failed send can be tried again.
  SheetEntry? _entry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _add(widget.fromGallery ? widget.pick : _camera),
    );
  }

  Future<List<String>> _camera() async {
    final scan = widget.scan;
    if (scan != null) return scan();
    final photos = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => const CameraScreen()),
    );
    return photos ?? const [];
  }

  Future<void> _add(Future<List<String>> Function() source) async {
    try {
      final photos = await source();
      if (mounted) {
        setState(() {
          _photos.addAll(photos);
          _entry = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'The camera did not open. Allow the camera, or use the gallery.',
        );
      }
    }
  }

  Future<void> _confirm() async {
    setState(() {
      _reading = true;
      _error = '';
    });
    final store = widget.store;
    final forms = [...documentNames, ...store.newForms];
    final waiting = [
      for (final p in _photos)
        if (!_read.containsKey(p)) p,
    ];
    var next = 0;
    // Three pages at a time.
    Future<void> worker() async {
      while (next < waiting.length && mounted) {
        final path = waiting[next++];
        try {
          if (store.connected) {
            final picture = await widget.prepare(path);
            final page = await _api.readPage(path, picture, forms);
            _read[path] = await _trimmed(page, picture);
          }
        } on SheetException catch (e) {
          _error = e.message;
        } catch (_) {
          _error = 'A photo could not be opened.';
        }
        if (mounted) setState(() {});
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    if (!mounted) return;
    if (store.connected && _photos.any((p) => !_read.containsKey(p))) {
      setState(() => _reading = false);
      return;
    }
    if (!store.connected) {
      // Practice mode has no sheet, so the example marks are only shown.
      final entry = SheetEntry(
        room: '201',
        date: DateTime.now(),
        marks: SheetApi.exampleMarks(),
        photoPath: _photos.first,
        sample: true,
      );
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ReviewScreen(store: store, entry: entry),
        ),
      );
      return;
    }
    await _send();
  }

  /// Writes to the sheet with no questions asked. An older file of the same
  /// patient is updated, not doubled.
  Future<void> _send() async {
    final store = widget.store;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final fresh = _entry ??= SheetEntry.fromPages(
      await _keep([for (final p in _photos) _read[p]!]),
      newForms: store.newForms,
    );
    final previous = previousOf(
      store.history,
      fresh,
      room: fresh.room,
      patient: fresh.patient,
      date: fresh.date,
    );
    final admission = fresh.pagesOf(documentNames.first).isNotEmpty;
    // The sheet needs a heading for the column: the room, else the name.
    var room = fresh.room.isNotEmpty ? fresh.room : previous?.room ?? '';
    if (room.isEmpty) room = fresh.patient;
    if (room.isEmpty) room = 'No room';
    final entry = combine(
      previous,
      fresh,
      // A page that could not be judged is red, so that someone looks at it.
      manual: {
        for (var i = 0; i < fresh.names.length; i++)
          if (fresh.markAt(i) == Mark.unclear) fresh.names[i]: Mark.incomplete,
      },
      room: room,
      patient: fresh.patient,
      date: previous != null && !admission ? previous.date : fresh.date,
    );
    try {
      await _api.save(entry, changed: {for (final p in fresh.pages) p.form});
    } on SheetException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _reading = false;
        });
      }
      return;
    }
    await store.addNewForms(entry.extra.keys);
    await store.addHistory(entry, replacing: previous);
    if (!mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Sent to the sheet.')),
    );
    await navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => FormsScreen(entry: entry, store: store),
      ),
    );
  }

  /// A copy of the photo cut to the paper, if the paper was found.
  Future<FormPage> _trimmed(FormPage page, List<int> picture) async {
    final box = page.box;
    if (box == null) return page;
    try {
      final cut = await compute(trimToPage, (
        Uint8List.fromList(picture),
        box,
      ));
      final file = await File('${page.path}_page.jpg').writeAsBytes(cut);
      return FormPage.fromJson(page.toJson(), file.path);
    } catch (_) {
      return page;
    }
  }

  /// Keeps each photo under its form's name, as the scanner's files are
  /// temporary.
  Future<List<FormPage>> _keep(List<FormPage> pages) async {
    final count = <String, int>{};
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final kept = <FormPage>[];
    for (final page in pages) {
      final n = count.update(page.form, (v) => v + 1, ifAbsent: () => 1);
      var path = page.path;
      try {
        path = await widget.store.keepPage(page.path, stamp, page.form, n);
      } catch (_) {
        // Keep the original if it cannot be copied.
      }
      kept.add(FormPage.fromJson(page.toJson(), path));
    }
    return kept;
  }

  @override
  Widget build(BuildContext context) {
    final left = _photos.where((p) => !_read.containsKey(p)).length;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_photos.length} pages'),
      ),
      body: SafeArea(child: _reading ? _progress() : _grid()),
      bottomNavigationBar: _reading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          left == 0
                              ? '$_error\nTap Confirm to send again.'
                              : '$_error\n$left pages not read. Try again, '
                                    'or delete them.',
                          textAlign: TextAlign.center,
                          maxLines: 4,
                          style: const TextStyle(color: AppColors.red),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _add(_camera),
                            icon: const Icon(Icons.add_a_photo_outlined),
                            label: const Text('Add pages'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _photos.isEmpty ? null : _confirm,
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('Confirm'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _progress() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text(
          _read.length == _photos.length
              ? 'Writing to the sheet…'
              : 'Reading page ${min(_read.length + 1, _photos.length)} '
                    'of ${_photos.length}…',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          'Keep this screen open',
          style: TextStyle(color: AppColors.muted),
        ),
      ],
    ),
  );

  Widget _grid() {
    if (_photos.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error.isEmpty
                ? 'Lay each page flat in good light.\n'
                      'Keep the title and the signatures inside the photo.'
                : _error,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final rows = ((box.maxHeight - Pager.barHeight) ~/ 160).clamp(1, 4);
        final height = (box.maxHeight - Pager.barHeight) / rows;
        return Pager(
          key: ValueKey(_photos.length),
          itemCount: _photos.length,
          perPage: rows * 3,
          pageBuilder: (context, start, end) => Wrap(
            children: [
              for (var i = start; i < end; i++)
                SizedBox(
                  width: box.maxWidth / 3,
                  height: height,
                  child: _thumbnail(i),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _thumbnail(int i) => Padding(
    padding: const EdgeInsets.all(5),
    child: Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  PhotoScreen(path: _photos[i], title: 'Page ${i + 1}'),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(_photos[i]),
              fit: BoxFit.cover,
              cacheWidth: 300,
              errorBuilder: (_, _, _) => const ColoredBox(
                color: AppColors.grey,
                child: Icon(Icons.description_outlined, color: Colors.white),
              ),
            ),
          ),
        ),
        Positioned(
          left: 6,
          bottom: 6,
          child: CircleAvatar(
            radius: 12,
            child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: IconButton.filledTonal(
            tooltip: 'Delete page ${i + 1}',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _read.remove(_photos.removeAt(i));
              _entry = null;
              if (_photos.isEmpty) _error = '';
            }),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ),
      ],
    ),
  );
}
