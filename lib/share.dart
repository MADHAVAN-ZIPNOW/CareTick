import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Patient name, date and exact time of saving, safe to use as a file name.
String zipName(SheetEntry e) {
  final name = (e.patient.isEmpty ? 'Room ${e.room}' : e.patient)
      // Keeps letters of every language, Tamil too.
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  final t = e.savedAt;
  return '${name}_${t.year}-${_two(t.month)}-${_two(t.day)}_'
      '${_two(t.hour)}-${_two(t.minute)}-${_two(t.second)}.zip';
}

/// All the photos of one patient in one ZIP, each named after its form.
Future<File> zipEntry(SheetEntry e, Directory folder) async {
  final archive = Archive();
  final seen = <String, int>{};
  Future<void> add(String form, String path) async {
    final file = File(path);
    if (!await file.exists()) return;
    final name = form.replaceAll(RegExp(r'[^A-Za-z0-9 _()-]'), ' ').trim();
    final n = seen[name] = (seen[name] ?? 0) + 1;
    final bytes = await file.readAsBytes();
    // Photos are already compressed, so they are only packed together.
    archive.addFile(
      ArchiveFile('$name $n.jpg', bytes.length, bytes)
        ..compression = CompressionType.none,
    );
  }

  for (final page in e.pages) {
    await add(page.form, page.path);
  }
  if (e.pages.isEmpty && e.photoPath != null) {
    await add('Chart', e.photoPath!);
  }
  if (archive.isEmpty) throw const FileSystemException('no photos');
  final target = File('${folder.path}/${zipName(e)}');
  return target.writeAsBytes(ZipEncoder().encode(archive));
}

/// Makes the ZIP and opens the share sheet, for WhatsApp and the rest.
Future<void> shareEntry(BuildContext context, SheetEntry e) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final zip = await zipEntry(e, await getTemporaryDirectory());
    final t = e.savedAt;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(zip.path, mimeType: 'application/zip')],
        text:
            'Patient: ${e.patient.isEmpty ? 'name not read' : e.patient}\n'
            'Room: ${e.room}\n'
            'Uploaded: ${uploadedAt(t)}',
      ),
    );
  } on FileSystemException {
    messenger.showSnackBar(
      const SnackBar(content: Text('No photos are kept for this patient.')),
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not share. Please try again.')),
    );
  }
}
