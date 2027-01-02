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
            title: pages.length == 1
                ? name
                : '$name ${i + 1}/${pages.length}',
          ),
      ],
    ),
  ),
);

/// A patient's saved forms: the ones photographed, under their names.
class FormsScreen extends StatelessWidget {
  const FormsScreen({super.key, required this.entry, this.store});

  /// When given, the marks can be corrected from here.
  final Store? store;

  final SheetEntry entry;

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
                          errorBuilder: (_, _, _) =>
                              const Text('The photo is no longer on the phone.'),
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
                  MarkChip(entry.markAt(i)),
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
