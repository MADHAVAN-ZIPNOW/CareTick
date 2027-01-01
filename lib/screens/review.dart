import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';

/// The nurse checks every mark here before anything is written to the sheet.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.store, required this.entry});

  final Store store;
  final SheetEntry entry;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  static const _rowHeight = 60.0;

  late final _room = TextEditingController(text: widget.entry.room);
  int _first = 0;
  int _perPage = 1;
  bool _saving = false;

  SheetEntry get entry => widget.entry;

  @override
  void dispose() {
    _room.dispose();
    super.dispose();
  }

  void _tell(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: entry.date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) setState(() => entry.date = picked);
  }

  Future<void> _pickMark(int index) async {
    final mark = await showModalBottomSheet<Mark>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                documentNames[index],
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final m in Mark.values.where((m) => m != Mark.unclear))
              ListTile(
                leading: _Chip(m),
                title: Text(m.label),
                onTap: () => Navigator.pop(context, m),
              ),
          ],
        ),
      ),
    );
    if (mark != null) setState(() => entry.marks[index] = mark);
  }

  Future<void> _save() async {
    entry.room = _room.text.trim();
    if (entry.room.isEmpty) return _tell('Enter the room number.');
    final unclear = entry.marks.indexOf(Mark.unclear);
    if (unclear >= 0) {
      setState(() => _first = unclear - unclear % _perPage);
      return _tell('Please check "${documentNames[unclear]}" first.');
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      if (!entry.sample) await SheetApi(widget.store).save(entry);
      await widget.store.addHistory(entry);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            entry.sample
                ? 'Practice entry kept on this phone. Nothing was sent to a sheet.'
                : 'Saved to the sheet: room ${entry.room}.',
          ),
        ),
      );
      navigator.pop();
    } on SheetException catch (e) {
      _tell(e.message);
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showPhoto() {
    final path = entry.photoPath;
    if (path == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: const Text('Chart photo'),
            actions: [
              IconButton(
                tooltip: 'Share photo',
                icon: const Icon(Icons.share_outlined),
                onPressed: () =>
                    SharePlus.instance.share(ShareParams(files: [XFile(path)])),
              ),
            ],
          ),
          body: InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image.file(File(path))),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Check the marks'),
        actions: [
          IconButton(
            tooltip: 'See photo',
            onPressed: _showPhoto,
            icon: const Icon(Icons.image_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (entry.sample)
              Container(
                width: double.infinity,
                color: const Color(0xFFFFF3D9),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: const Text(
                  'Practice mode: these are example marks, NOT read from your '
                  'photo.',
                  style: TextStyle(
                    color: Color(0xFF7A4F00),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _room,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Room no.',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Date',
                          isDense: true,
                        ),
                        child: Text(shortDate(entry.date)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  // 72 is the height of the buttons under the rows.
                  _perPage = ((box.maxHeight - 72) ~/ _rowHeight).clamp(1, 37);
                  final first = _first - _first % _perPage;
                  final last = (first + _perPage).clamp(
                    0,
                    documentNames.length,
                  );
                  return Column(
                    children: [
                      for (var i = first; i < last; i++) _row(i),
                      const Spacer(),
                      _bottomBar(),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(int i) {
    return InkWell(
      onTap: () => _pickMark(i),
      child: Container(
        height: _rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '${i + 1}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
            Expanded(
              child: Text(
                documentNames[i],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            _Chip(entry.marks[i]),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final total = documentNames.length;
    final hasNext = _first - _first % _perPage + _perPage < total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _first >= _perPage
                  ? () => setState(
                      () => _first = _first - _first % _perPage - _perPage,
                    )
                  : null,
              child: const Text('Previous'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _saving
                  ? null
                  : hasNext
                  ? () => setState(
                      () => _first = _first - _first % _perPage + _perPage,
                    )
                  : _save,
              child: Text(
                _saving
                    ? 'Saving…'
                    : hasNext
                    ? 'Next'
                    : 'Save to sheet',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.mark);

  final Mark mark;

  @override
  Widget build(BuildContext context) => Semantics(
    label: mark.label,
    child: Container(
      width: 52,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: mark.color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: mark.icon == null
          ? const Text(
              'N/A',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            )
          : Icon(mark.icon, color: Colors.white, size: 22),
    ),
  );
}
