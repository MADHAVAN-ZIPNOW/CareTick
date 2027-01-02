import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../background.dart';
import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'camera.dart';
import 'pager.dart';
import 'photo.dart';
import 'review.dart';

Future<List<String>> pickPages() async => [
  for (final photo in await ImagePicker().pickMultiImage()) photo.path,
];

/// Collect the pages and confirm. Claude reads them and fills the sheet.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({
    super.key,
    required this.store,
    this.fromGallery = false,
    this.scan,
    this.pick = pickPages,
    this.submit = submitPages,
  });

  final Store store;
  final bool fromGallery;
  /// Takes the pages. Null means CareTick's own camera.
  final Future<List<String>> Function()? scan;
  final Future<List<String>> Function() pick;
  /// Takes the confirmed pages away to be read and sent.
  final Future<void> Function(List<String> photos) submit;

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  final _photos = <String>[];
  bool _sending = false;
  String _error = '';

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
        setState(() => _photos.addAll(photos));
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
    final store = widget.store;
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
    setState(() {
      _sending = true;
      _error = '';
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.submit(List.of(_photos));
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = 'Could not start sending. Please tap Confirm again.';
        });
      }
      return;
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Sending to the sheet. You can close the app.'),
      ),
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_photos.length} pages'),
      ),
      body: SafeArea(
        child: _sending
            ? const Center(child: CircularProgressIndicator())
            : _grid(),
      ),
      bottomNavigationBar: _sending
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
                          _error,
                          textAlign: TextAlign.center,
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
              _photos.removeAt(i);
              if (_photos.isEmpty) _error = '';
            }),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ),
      ],
    ),
  );
}
