import 'dart:async';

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

  late final _history = widget.store.history;

  /// Marks the nurse set by hand.
  final _manual = <String, Mark>{};
  DateTime? _picked;
  bool _asNew = false;

  /// The file saved earlier for this patient, if there is one.
  SheetEntry? get _previous => _asNew
      ? null
      : previousOf(
          _history,
          entry,
          room: _room.text.trim(),
          patient: _patient.text.trim(),
          date: _picked ?? entry.date,
        );

  /// What will be saved: the earlier file with this upload laid over it.
  SheetEntry get _view {
    final previous = _previous;
    final admission = entry.pagesOf(documentNames.first).isNotEmpty;
    return combine(
      previous,
      entry,
      manual: _manual,
      room: _room.text.trim(),
      patient: _patient.text.trim(),
      date:
          _picked ??
          (previous != null && !admission ? previous.date : entry.date),
    );
  }

  /// The old mark of a row that this upload changes, else null.
  Mark? _was(SheetEntry? previous, SheetEntry view, int i) {
    final j = previous?.names.indexOf(view.names[i]) ?? -1;
    if (j < 0) return null;
    final old = previous!.markAt(j);
    return old == view.markAt(i) ? null : old;
  }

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
      initialDate: _view.date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _picked = picked);
  }

  Future<void> _pickMark(int index) async {
    final view = _view;
    final name = view.names[index];
    final pages = view.pagesOf(name);
    final reason = view.pages.isEmpty ? '' : reasonFor(pages);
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
    if (mark != null) setState(() => _manual[name] = mark);
  }

  Future<void> _save() async {
    final previous = _previous;
    final view = _view;
    if (view.room.isEmpty) return _tell('Enter the room number.');
    final unclear = [
      for (var i = 0; i < view.names.length; i++) view.markAt(i),
    ].indexOf(Mark.unclear);
    if (unclear >= 0) {
      _pages.jumpToPage(unclear ~/ _perPage);
      return _tell('Please check "${view.names[unclear]}" first.');
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    final store = widget.store;
    await store.addNewForms(view.extra.keys);
    await store.addHistory(view, replacing: previous);
    if (!view.sample) {
      // Correcting a saved file sends only what was changed by hand now, so a
      // tick somebody made in the sheet is not overwritten by an old reading.
      final saved = _history.any((e) => e.savedAt == entry.savedAt);
      await store.addToOutbox(
        view,
        saved
            ? {..._manual.keys}
            : entry.pages.isEmpty
            ? null
            : {for (final p in entry.pages) p.form, ..._manual.keys},
      );
      // The screen does not wait for the sheet.
      unawaited(
        sendEdits(store, SheetApi(store)).then(
          (_) => messenger.showSnackBar(
            SnackBar(content: Text('Sheet updated: room ${view.room}.')),
          ),
          onError: (Object _) => messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Saved on the phone. The sheet will be updated when the '
                'internet is back.',
              ),
            ),
          ),
        ),
      );
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          view.sample
              ? 'Practice entry kept on this phone. Nothing was sent to a sheet.'
              : 'Saved. Updating the sheet…',
        ),
      ),
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final previous = _previous;
    final view = _view;
    final changes = [
      for (var i = 0; i < view.names.length; i++)
        if (_was(previous, view, i) != null) i,
    ];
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
                onChanged: (_) => setState(() {}),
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
                      onChanged: (_) => setState(() {}),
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
                        child: Text(shortDate(view.date)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (previous != null && previous.savedAt != entry.savedAt)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saved before on ${shortDate(previous.savedAt)}. '
                        '${changes.length} changed.',
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _asNew = true),
                      child: const Text('Not the same'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  _perPage = ((box.maxHeight - Pager.barHeight) ~/ _rowHeight)
                      .clamp(1, view.names.length);
                  return Pager(
                    controller: _pages,
                    itemCount: view.names.length,
                    perPage: _perPage,
                    pageBuilder: (context, start, end) => Column(
                      children: [
                        for (var i = start; i < end; i++)
                          _row(view, i, _was(previous, view, i)),
                      ],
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

  Widget _row(SheetEntry view, int i, Mark? was) {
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
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    view.names[i],
                    maxLines: was == null ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (was != null)
                    Text(
                      'Changed, was ${was.label}',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.amber,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            MarkChip(view.markAt(i)),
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
