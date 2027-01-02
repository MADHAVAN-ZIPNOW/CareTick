import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../share.dart';
import '../theme.dart';
import 'pager.dart';
import 'photo.dart';
import 'review.dart';

/// Opens the photos of one form; swipe between its pages.
Future<void> showPages(
  BuildContext context,
  String name,
  List<FormPage> pages,
) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => PageView(
      children: [
        for (var i = 0; i < pages.length; i++)
          PhotoScreen(
            path: pages[i].path,
            title: pages.length == 1 ? name : '$name ${i + 1}/${pages.length}',
          ),
      ],
    ),
  ),
);

/// A patient's saved forms: the ones photographed, under their names.
class FormsScreen extends StatefulWidget {
  const FormsScreen({super.key, required this.entry, this.store});

  /// When given, the marks can be corrected from here.
  final Store? store;

  final SheetEntry entry;

  @override
  State<FormsScreen> createState() => _FormsScreenState();
}

class _FormsScreenState extends State<FormsScreen> {
  Store? get store => widget.store;
  SheetEntry get entry => widget.entry;

  /// Changes one mark on the spot, here and in the sheet.
  Future<void> _change(int i) async {
    final name = entry.names[i];
    final mark = await showModalBottomSheet<Mark>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800),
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
    if (mark == null || mark == entry.markAt(i) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => entry.setMark(i, mark));
    final saved = store!;
    await saved.updateHistory(entry);
    if (entry.sample) return;
    await saved.addToOutbox(entry, {name});
    messenger.showSnackBar(
      const SnackBar(content: Text('Saved. Updating the sheet…')),
    );
    unawaited(
      sendEdits(saved, SheetApi(saved)).catchError((Object _) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Saved on the phone. The sheet will be updated later.',
            ),
          ),
        );
      }),
    );
  }

  static const _rowHeight = 156.0;

  @override
  Widget build(BuildContext context) {
    final photographed = [
      for (var i = 0; i < entry.names.length; i++)
        if (entry.pagesOf(entry.names[i]).isNotEmpty) i,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          entry.patient.isEmpty ? 'Room ${entry.room}' : entry.patient,
        ),
        actions: [
          if (store != null)
            IconButton(
              tooltip: 'Correct the marks',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => ReviewScreen(store: store!, entry: entry),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Share as ZIP',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => shareEntry(context, entry),
          ),
        ],
      ),
      body: SafeArea(
        child: photographed.isEmpty
            ? entry.photoPath == null
                  ? const Center(
                      child: Text('No photos were kept for this entry.'),
                    )
                  : InteractiveViewer(
                      maxScale: 6,
                      child: Center(
                        child: Image.file(
                          File(entry.photoPath!),
                          errorBuilder: (_, _, _) => const Text(
                            'The photo is no longer on the phone.',
                          ),
                        ),
                      ),
                    )
            : LayoutBuilder(
                builder: (context, box) => Pager(
                  itemCount: photographed.length,
                  perPage: ((box.maxHeight - Pager.barHeight) ~/ _rowHeight)
                      .clamp(1, 20),
                  pageBuilder: (context, start, end) => Column(
                    children: [
                      for (final i in photographed.sublist(start, end))
                        _row(context, i),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _row(BuildContext context, int i) {
    final name = entry.names[i];
    final pages = entry.pagesOf(name);
    final reason = reasonFor(pages);
    return SizedBox(
      height: _rowHeight,
      child: InkWell(
        onTap: () => showPages(context, name, pages),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 36,
                    height: 44,
                    child: Image.file(
                      File(pages.first.path),
                      fit: BoxFit.cover,
                      cacheWidth: 120,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.description_outlined,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (store == null)
                    MarkChip(entry.markAt(i))
                  else
                    // Tap the mark to change it.
                    InkWell(
                      onTap: () => _change(i),
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MarkChip(entry.markAt(i)),
                          const Icon(
                            Icons.arrow_drop_down,
                            color: AppColors.muted,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              // Every word is shown: a long list is made smaller, not cut.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: box.maxWidth,
                      child: Text(
                        reason.isEmpty ? 'Everything filled' : reason,
                        style: const TextStyle(fontSize: 13, height: 1.3),
                      ),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
            ],
          ),
        ),
      ),
    );
  }
}
