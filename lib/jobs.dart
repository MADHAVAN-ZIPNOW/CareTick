import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import 'models.dart';
import 'services.dart';
import 'trim.dart';

/// Small enough to send quickly, large enough to read handwriting.
Future<List<int>> shrink(String path) async =>
    await FlutterImageCompress.compressWithFile(
      path,
      minWidth: 1600,
      minHeight: 1600,
      quality: 85,
    ) ??
    await File(path).readAsBytes();

/// One confirmed patient file waiting to reach the sheet. It is kept on the
/// phone, with what has been read so far, so that nothing is lost if the app is
/// closed or the internet drops.
class Job {
  Job(this.folder, this.photos, this.read);

  final Directory folder;
  final List<String> photos;

  /// Pages already read, by photo.
  final Map<String, FormPage> read;

  File get _file => File('${folder.path}/job.json');

  /// Writes in one step, so a half-written file is never read back.
  Future<void> save() async {
    final part = File('${folder.path}/job.part');
    await part.writeAsString(
      jsonEncode({
        'photos': photos,
        'read': {for (final e in read.entries) e.key: e.value.toJson()},
      }),
    );
    await part.rename(_file.path);
  }

  /// Copies the photos, as the camera's files are temporary.
  static Future<Job> create(Directory root, List<String> photos) async {
    final folder = await Directory(
      '${root.path}/${DateTime.now().microsecondsSinceEpoch}',
    ).create(recursive: true);
    final kept = <String>[];
    for (var i = 0; i < photos.length; i++) {
      kept.add((await File(photos[i]).copy('${folder.path}/$i.jpg')).path);
    }
    final job = Job(folder, kept, {});
    await job.save();
    return job;
  }

  /// Oldest first.
  static List<Job> pending(Directory root) {
    if (!root.existsSync()) return [];
    final folders = root.listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final jobs = <Job>[];
    for (final folder in folders) {
      try {
        final json = jsonDecode(
          File('${folder.path}/job.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        jobs.add(
          Job(folder, List<String>.from(json['photos'] as List), {
            for (final e in (json['read'] as Map).entries)
              '${e.key}': FormPage.fromJson(e.value as Map<String, dynamic>),
          }),
        );
      } catch (_) {
        // Not a job, or not finished being made.
      }
    }
    return jobs;
  }
}

/// Reads every page and writes the marks to the sheet with no questions asked.
/// Throws a [SheetException] if it cannot finish; running it again carries on
/// from where it stopped.
Future<SheetEntry> runJob(
  Job job,
  Store store,
  SheetApi api, {
  Future<List<int>> Function(String path) prepare = shrink,
  void Function(int read, int total)? onProgress,
}) async {
  await store.reload();
  final forms = [...documentNames, ...store.newForms];
  final waiting = [
    for (final p in job.photos)
      if (!job.read.containsKey(p)) p,
  ];
  var next = 0;
  SheetException? failed;
  Future<void> saving = Future.value();
  onProgress?.call(job.read.length, job.photos.length);
  // Three pages at a time.
  Future<void> worker() async {
    while (next < waiting.length) {
      final path = waiting[next++];
      try {
        final picture = await prepare(path);
        final page = await api.readPage(path, picture, forms);
        job.read[path] = await _trimmed(page, picture);
        await (saving = saving.then((_) => job.save()));
        onProgress?.call(job.read.length, job.photos.length);
      } on SheetException catch (e) {
        failed = e;
      } catch (_) {
        failed = SheetException('A photo could not be opened.');
      }
    }
  }

  await Future.wait([worker(), worker(), worker()]);
  if (failed != null) throw failed!;

  final fresh = SheetEntry.fromPages(
    await _keep(store, job),
    newForms: store.newForms,
  );
  final entry = await _send(store, api, fresh);
  await job.folder.delete(recursive: true);
  return entry;
}

/// A copy of the photo cut to the paper, if the paper was found.
Future<FormPage> _trimmed(FormPage page, List<int> picture) async {
  final box = page.box;
  if (box == null) return page;
  try {
    final cut = await compute(trimToPage, (Uint8List.fromList(picture), box));
    final file = await File('${page.path}_page.jpg').writeAsBytes(cut);
    return FormPage.fromJson(page.toJson(), file.path);
  } catch (_) {
    return page;
  }
}

/// Keeps each photo under its form's name.
Future<List<FormPage>> _keep(Store store, Job job) async {
  final count = <String, int>{};
  final stamp = int.parse(job.folder.uri.pathSegments.reversed.skip(1).first);
  final kept = <FormPage>[];
  for (final photo in job.photos) {
    final page = job.read[photo]!;
    final n = count.update(page.form, (v) => v + 1, ifAbsent: () => 1);
    var path = page.path;
    try {
      path = await store.keepPage(page.path, stamp, page.form, n);
    } catch (_) {
      // Keep the original if it cannot be copied.
    }
    kept.add(FormPage.fromJson(page.toJson(), path));
  }
  return kept;
}

/// An older file of the same patient is updated, not doubled.
Future<SheetEntry> _send(Store store, SheetApi api, SheetEntry fresh) async {
  await store.reload();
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
  final notice = await api.save(
    entry,
    changed: {for (final p in fresh.pages) p.form},
  );
  await store.reload();
  if (notice.isNotEmpty) await store.setNotice(notice);
  await store.addNewForms(entry.extra.keys);
  await store.addHistory(entry, replacing: previous);
  return entry;
}

/// Deletes the patient photos that no saved entry shows any more: replaced by a
/// newer photo, or deleted from History. [documents] is the app's own folder.
/// Does nothing while a file is waiting to be sent, as its photos are not in
/// History yet.
Future<void> removeUnusedPhotos(Store store, Directory documents) async {
  await store.reload();
  if (Job.pending(Directory('${documents.path}/jobs')).isNotEmpty) return;
  String plain(String path) => path.replaceAll('\\', '/');
  final used = <String>{
    for (final e in store.history) ...[
      for (final p in e.pages) plain(p.path),
      if (e.photoPath != null) plain(e.photoPath!),
    ],
  };
  String nameOf(FileSystemEntity f) => plain(f.path).split('/').last;
  for (final item in documents.listSync()) {
    try {
      if (item is Directory && nameOf(item).startsWith('patient_')) {
        for (final file in item.listSync().whereType<File>()) {
          if (!used.contains(plain(file.path))) await file.delete();
        }
        if (item.listSync().isEmpty) await item.delete();
      } else if (item is File &&
          nameOf(item).startsWith('chart_') &&
          !used.contains(plain(item.path))) {
        await item.delete();
      }
    } catch (_) {
      // Tried again the next time.
    }
  }
}
