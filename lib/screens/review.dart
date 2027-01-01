import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'forms.dart';
import 'pager.dart';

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
  late final _patient = TextEditingController(text: widget.entry.patient);
  final _pages = PageController();
  int _perPage = 1;
  bool _saving = false;

  SheetEntry get entry => widget.entry;

  @override
  void dispose() {
    _room.dispose();
    _patient.dispose();
    _pages.dispose();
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
    final name = entry.names[index];
    final pages = entry.pagesOf(name);
    final reason = entry.pages.isEmpty ? '' : reasonFor(pages);
    final mark = await showModalBottomSheet<Mark>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  reason,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            if (pages.isNotEmpty)
              TextButton.icon(
                onPressed: () => showPages(context, name, pages),
                icon: const Icon(Icons.image_outlined),
                label: const Text('See photo'),
              ),
            for (final m in Mark.values.where((m) => m != Mark.unclear))
              ListTile(
                dense: true,
                leading: MarkChip(m),
                title: Text(m.label),
                onTap: () => Navigator.pop(context, m),
              ),
          ],
        ),
      ),
    );
    if (mark != null) setState(() => entry.setMark(index, mark));
  }

  Future<void> _save() async {
    entry.room = _room.text.trim();
    entry.patient = _patient.text.trim();
    if (entry.room.isEmpty) return _tell('Enter the room number.');
    final unclear = [
      for (var i = 0; i < entry.names.length; i++) entry.markAt(i),
    ].indexOf(Mark.unclear);
    if (unclear >= 0) {
      _pages.jumpToPage(unclear ~/ _perPage);
      return _tell('Please check "${entry.names[unclear]}" first.');
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      if (!entry.sample) await SheetApi(widget.store).save(entry);
      await widget.store.addNewForms(entry.extra.keys);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Check the marks')),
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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _patient,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Patient name',
                  isDense: true,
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
                  _perPage = ((box.maxHeight - Pager.barHeight) ~/ _rowHeight)
                      .clamp(1, entry.names.length);
                  return Pager(
                    controller: _pages,
                    itemCount: entry.names.length,
                    perPage: _perPage,
                    pageBuilder: (context, start, end) => Column(
                      children: [for (var i = start; i < end; i++) _row(i)],
                    ),
                    lastButton: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save to sheet'),
                    ),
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
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Theme.of(context).dividerColor),
          ),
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
                entry.names[i],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            MarkChip(entry.markAt(i)),
          ],
        ),
      ),
    );
  }
}

class MarkChip extends StatelessWidget {
  const MarkChip(this.mark, {super.key});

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
