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

  static const _rowHeight = 88.0;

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
    return SizedBox(
      height: _rowHeight,
      child: ListTile(
        onTap: () => showPages(context, name, pages),
        leading: SizedBox(
          width: 48,
          height: 60,
          child: Image.file(
            File(pages.first.path),
            fit: BoxFit.cover,
            cacheWidth: 150,
            errorBuilder: (_, _, _) =>
                const Icon(Icons.description_outlined, color: AppColors.muted),
          ),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          reasonFor(pages).isEmpty ? 'Everything filled' : reasonFor(pages),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: MarkChip(entry.markAt(i)),
      ),
    );
  }
}
