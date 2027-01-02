import 'package:flutter/material.dart';

import 'theme.dart';

/// The documents in the same order as the Excel sheet (S.No 1 to 37).
/// The paper chart may list them in another order; rows are matched by name.
const documentNames = <String>[
  'Admission Form',
  'Admission Format (In Tamil)',
  'Cost estimation chart',
  'Investigation chart',
  'Room readiness',
  "Doctor's Initial assessment",
  'Patient Transfer Chart',
  'Progress and Treatment Record',
  'Pre anaesthesia evaluation record',
  'Pre operative surgical assessment',
  'Surgery consent',
  'Anaesthesia consent',
  'Labour consent',
  'Blood transfusion consent',
  'High risk consent',
  'Universal consent',
  'Pre operative check list',
  'Surgical safety check list',
  'Anaesthesia record',
  'Operation Notes',
  'Critical Care Monitoring Chart',
  'Blood transfusion Record',
  'Diabetes Treatment chart',
  'Fetal Monitoring chart',
  'Partograph',
  'MOEW Chart',
  'TPR Chart',
  'Patient Monitoring chart',
  'Medication Chart',
  'Nurses Record',
  'Handing over chart',
  'Nurses initial assessment Chart',
  'Pain score',
  'Daily service billing log',
  'IP Process',
  'Discharge - No due certificate',
  'Discharge Summary',
];

enum Mark {
  complete('complete', 'Complete', Icons.check_rounded, AppColors.green),
  incomplete('incomplete', 'Incomplete', Icons.close_rounded, AppColors.red),
  doctorSign(
    'doctor_sign',
    "Doctor's sign",
    Icons.close_rounded,
    AppColors.blue,
  ),
  notApplicable('na', 'N/A', null, AppColors.grey),
  unclear(
    'unclear',
    'Please check',
    Icons.question_mark_rounded,
    AppColors.amber,
  );

  const Mark(this.code, this.label, this.icon, this.color);

  final String code;
  final String label;

  /// Null means the cell shows the text N/A.
  final IconData? icon;
  final Color color;

  static Mark fromCode(Object? code) =>
      values.firstWhere((m) => m.code == code, orElse: () => unclear);
}

/// One photographed page and what Claude found on it.
class FormPage {
  const FormPage({
    required this.form,
    required this.path,
    this.emptyFields = const [],
    this.nurseSign = 'not_asked',
    this.doctorSign = 'not_asked',
    this.readable = true,
    this.room = '',
    this.date = '',
    this.patient = '',
    this.summary = '',
    this.box,
  });

  /// The form's name, as written in the sheet.
  final String form;
  final String path;
  final List<String> emptyFields;

  /// 'signed', 'missing' or 'not_asked' (the page has no place for it).
  final String nurseSign;
  final String doctorSign;
  final bool readable;
  final String room;
  final String date;
  final String patient;
  final String summary;

  /// Where the paper is in the photo, when it was just read. Not kept.
  final List<double>? box;

  factory FormPage.fromJson(Map<String, dynamic> json, [String? path]) {
    final form = '${json['form'] ?? ''}'.trim();
    return FormPage(
      form: form.isEmpty ? 'Unnamed form' : form,
      path: path ?? '${json['path'] ?? ''}',
      emptyFields: [for (final f in json['emptyFields'] as List? ?? []) '$f'],
      nurseSign: '${json['nurseSign'] ?? 'not_asked'}',
      doctorSign: '${json['doctorSign'] ?? 'not_asked'}',
      readable: json['readable'] == true,
      room: '${json['room'] ?? ''}',
      date: '${json['date'] ?? ''}',
      patient: '${json['patient'] ?? ''}',
      summary: '${json['summary'] ?? ''}',
      box: (json['box'] as List?)?.map((v) => (v as num).toDouble()).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'form': form,
    'path': path,
    'emptyFields': emptyFields,
    'nurseSign': nurseSign,
    'doctorSign': doctorSign,
    'readable': readable,
    'room': room,
    'date': date,
    'patient': patient,
    'summary': summary,
  };
}

/// The mark for one form from all its pages. Anything empty or a missing nurse
/// signature is red; only a missing doctor signature is blue.
Mark markFor(List<FormPage> pages) {
  if (pages.isEmpty) return Mark.notApplicable;
  if (pages.any(
    (p) => p.readable && (p.emptyFields.isNotEmpty || p.nurseSign == 'missing'),
  )) {
    return Mark.incomplete;
  }
  if (pages.any((p) => !p.readable)) return Mark.unclear;
  if (pages.any((p) => p.doctorSign == 'missing')) return Mark.doctorSign;
  return Mark.complete;
}

/// Why a form got its mark, in words.
String reasonFor(List<FormPage> pages) {
  if (pages.isEmpty) return 'No photo taken';
  final empty = {for (final p in pages) ...p.emptyFields};
  return [
    if (pages.any((p) => !p.readable)) 'Photo not clear',
    if (empty.isNotEmpty) 'Empty: ${empty.join(', ')}',
    if (pages.any((p) => p.nurseSign == 'missing')) 'Nurse sign missing',
    if (pages.any((p) => p.doctorSign == 'missing')) "Doctor's sign missing",
  ].join(' · ');
}

class SheetEntry {
  SheetEntry({
    required this.room,
    required this.date,
    required this.marks,
    Map<String, Mark>? extra,
    this.pages = const [],
    this.patient = '',
    this.photoPath,
    this.sample = false,
    DateTime? savedAt,
  }) : extra = extra ?? {},
       savedAt = savedAt ?? DateTime.now();

  /// Builds a patient's marks from the photographed pages. [newForms] are
  /// names added to the sheet earlier, beyond [documentNames].
  factory SheetEntry.fromPages(
    List<FormPage> pages, {
    List<String> newForms = const [],
  }) {
    List<FormPage> of(String name) => [
      for (final p in pages)
        if (p.form.toLowerCase() == name.toLowerCase()) p,
    ];
    final listed = {for (final n in documentNames) n.toLowerCase()};
    final others = <String, String>{
      for (final n in [...newForms, for (final p in pages) p.form])
        if (!listed.contains(n.toLowerCase())) n.toLowerCase(): n,
    };
    // The admission form is the best source for the room, date and name.
    final ordered = [
      ...of(documentNames.first),
      ...pages.where((p) => p.form != documentNames.first),
    ];
    String first(String Function(FormPage p) read) =>
        ordered.map(read).firstWhere((v) => v.isNotEmpty, orElse: () => '');
    return SheetEntry(
      room: first((p) => p.room),
      date: DateTime.tryParse(first((p) => p.date)) ?? DateTime.now(),
      patient: first((p) => p.patient),
      marks: [for (final n in documentNames) markFor(of(n))],
      extra: {for (final n in others.values) n: markFor(of(n))},
      pages: pages,
      photoPath: pages.isEmpty ? null : pages.first.path,
    );
  }

  String room;
  DateTime date;
  final List<Mark> marks;

  /// Marks for forms that are not in [documentNames].
  final Map<String, Mark> extra;
  final List<FormPage> pages;
  String patient;
  final String? photoPath;

  /// True when the marks are example data and were not read from the photo.
  final bool sample;
  final DateTime savedAt;

  List<String> get names => [...documentNames, ...extra.keys];

  Mark markAt(int i) => i < marks.length ? marks[i] : extra[names[i]]!;

  void setMark(int i, Mark mark) {
    if (i < marks.length) {
      marks[i] = mark;
    } else {
      extra[names[i]] = mark;
    }
  }

  List<FormPage> pagesOf(String name) => [
    for (final p in pages)
      if (p.form.toLowerCase() == name.toLowerCase()) p,
  ];

  int count(Mark mark) =>
      marks.where((m) => m == mark).length +
      extra.values.where((m) => m == mark).length;

  Map<String, dynamic> toJson() => {
    'room': room,
    'date': date.toIso8601String(),
    'marks': [for (final m in marks) m.code],
    'extra': {for (final e in extra.entries) e.key: e.value.code},
    'pages': [for (final p in pages) p.toJson()],
    'patient': patient,
    'photoPath': photoPath,
    'sample': sample,
    'savedAt': savedAt.toIso8601String(),
  };

  factory SheetEntry.fromJson(Map<String, dynamic> json) => SheetEntry(
    room: json['room'] as String,
    date: DateTime.parse(json['date'] as String),
    marks: [for (final c in json['marks'] as List) Mark.fromCode(c)],
    extra: {
      for (final e in (json['extra'] as Map? ?? const {}).entries)
        '${e.key}': Mark.fromCode(e.value),
    },
    pages: [
      for (final p in json['pages'] as List? ?? const [])
        FormPage.fromJson(p as Map<String, dynamic>),
    ],
    patient: '${json['patient'] ?? ''}',
    photoPath: json['photoPath'] as String?,
    sample: json['sample'] == true,
    savedAt: DateTime.parse(json['savedAt'] as String),
  );
}

String _plainName(String name) => name
    .toLowerCase()
    .replaceFirst(RegExp(r'^\s*(mrs|mr|ms|miss|baby|master)\b'), '')
    .replaceAll(RegExp(r'[\s.,_/-]'), '');

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The saved file this upload belongs to, or null for a new patient. Two
/// different names never match. With the admission form photographed its date
/// must match too; without it the room or the name is enough.
SheetEntry? previousOf(
  List<SheetEntry> history,
  SheetEntry fresh, {
  required String room,
  required String patient,
  required DateTime date,
}) {
  final name = _plainName(patient);
  final dated =
      fresh.pages.isEmpty || fresh.pagesOf(documentNames.first).isNotEmpty;
  for (final old in history) {
    if (old.sample != fresh.sample) continue;
    final oldName = _plainName(old.patient);
    if (name.isNotEmpty && oldName.isNotEmpty && name != oldName) continue;
    final sameRoom = room.isNotEmpty && room == old.room;
    final sameName = name.isNotEmpty && name == oldName;
    if ((sameRoom || sameName) && (!dated || _sameDay(date, old.date))) {
      return old;
    }
  }
  return null;
}

/// The old file with the new upload laid over it: forms photographed or set
/// by hand this time take the new mark, all the others keep the old one.
SheetEntry combine(
  SheetEntry? previous,
  SheetEntry fresh, {
  required Map<String, Mark> manual,
  required String room,
  required String patient,
  required DateTime date,
}) {
  Mark? markIn(SheetEntry? e, String name) {
    final i = e?.names.indexOf(name) ?? -1;
    return i < 0 ? null : e!.markAt(i);
  }

  final names = <String>{...documentNames, ...?previous?.extra.keys, ...fresh.extra.keys};
  Mark mark(String name) =>
      manual[name] ??
      (fresh.pagesOf(name).isEmpty ? markIn(previous, name) : null) ??
      markIn(fresh, name) ??
      Mark.notApplicable;
  final again = {for (final p in fresh.pages) p.form.toLowerCase()};
  final pages = [
    ...?previous?.pages.where((p) => !again.contains(p.form.toLowerCase())),
    ...fresh.pages,
  ];
  return SheetEntry(
    room: room.isEmpty ? previous?.room ?? '' : room,
    date: date,
    patient: patient.isEmpty ? previous?.patient ?? '' : patient,
    marks: [for (final n in documentNames) mark(n)],
    extra: {for (final n in names.skip(documentNames.length)) n: mark(n)},
    pages: pages,
    photoPath: fresh.photoPath ?? previous?.photoPath,
    sample: fresh.sample,
    savedAt: fresh.savedAt,
  );
}

/// One question in the chat and its answer.
class ChatTurn {
  const ChatTurn(this.question, this.answer, [this.at]);

  final String question;
  final String answer;

  /// When it was asked. Null for turns kept by older versions.
  final DateTime? at;

  Map<String, dynamic> toJson() => {
    'question': question,
    'answer': answer,
    if (at != null) 'at': at!.toIso8601String(),
  };

  factory ChatTurn.fromJson(Map<String, dynamic> json) => ChatTurn(
    json['question'] as String,
    json['answer'] as String,
    DateTime.tryParse('${json['at']}'),
  );
}

/// One chat in the history list: its turns, oldest first.
class Conversation {
  Conversation({
    required this.id,
    required this.turns,
    required this.updatedAt,
    this.pinned = false,
  });

  final String id;
  final List<ChatTurn> turns;
  DateTime updatedAt;
  bool pinned;

  String get title => turns.isEmpty ? 'New chat' : turns.first.question;

  bool matches(String text) {
    final wanted = text.trim().toLowerCase();
    return wanted.isEmpty ||
        turns.any(
          (t) =>
              t.question.toLowerCase().contains(wanted) ||
              t.answer.toLowerCase().contains(wanted),
        );
  }

  /// True when something was asked on a day from [from] to [to], both included.
  bool within(DateTime from, DateTime to) {
    final end = DateTime(to.year, to.month, to.day + 1);
    final times = [for (final t in turns) ?t.at];
    return (times.isEmpty ? [updatedAt] : times).any(
      (t) => !t.isBefore(from) && t.isBefore(end),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'pinned': pinned,
    'updatedAt': updatedAt.toIso8601String(),
    'turns': [for (final t in turns) t.toJson()],
  };

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: '${json['id']}',
    pinned: json['pinned'] == true,
    updatedAt:
        DateTime.tryParse('${json['updatedAt']}') ?? DateTime.now(),
    turns: [
      for (final t in json['turns'] as List? ?? const [])
        ChatTurn.fromJson(t as Map<String, dynamic>),
    ],
  );
}

/// The saved entries as text, newest first, for the chat to answer from.
/// Practice entries are left out. Patients named in [question] come first, so
/// they are never the ones cut off when there is too much to send.
String activityText(List<SheetEntry> entries, [String question = '']) {
  final asked = question.toLowerCase();
  bool named(SheetEntry e) => e.patient
      .toLowerCase()
      .split(RegExp(r'[\s.,]+'))
      .any((part) => part.length > 2 && asked.contains(part));
  final real = entries.where((e) => !e.sample).toList();
  final ordered = [
    ...real.where(named),
    ...real.where((e) => !named(e)),
  ];
  final lines = <String>[];
  var length = 0;
  for (final e in ordered) {
    String marked(Mark mark) => [
      for (var i = 0; i < e.names.length; i++)
        if (e.markAt(i) == mark) e.names[i],
    ].join(', ');
    final forms = {for (final p in e.pages) p.form};
    final text = [
      'Room ${e.room}${e.patient.isEmpty ? '' : ', patient ${e.patient}'}, '
          'chart date ${e.date.toIso8601String().substring(0, 10)}, '
          'saved ${e.savedAt.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}: '
          '${e.count(Mark.complete)} complete, ${e.count(Mark.notApplicable)} N/A, '
          'incomplete [${marked(Mark.incomplete)}], '
          "waiting for doctor's sign [${marked(Mark.doctorSign)}]",
      for (final form in forms)
        '  $form: ${reasonFor(e.pagesOf(form))} | '
            '${e.pagesOf(form).map((p) => p.summary).join(' ')}',
    ].join('\n');
    length += text.length + 1;
    if (length > 19000) break;
    lines.add(text);
  }
  return lines.join('\n');
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortDate(DateTime d) => '${d.day}-${_months[d.month - 1]}';

/// The date and the exact time, for example 2-Jan-2027, 3:05:09 PM.
String uploadedAt(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${shortDate(d)}-${d.year}, $hour:${two(d.minute)}:${two(d.second)} '
      '${d.hour < 12 ? 'AM' : 'PM'}';
}

/// A cheerful hello that changes with the time of day.
String greeting(String name, [DateTime? now]) {
  final hour = (now ?? DateTime.now()).hour;
  final words = hour >= 5 && hour < 9
      ? '🌅 Rise and shine,'
      : hour >= 9 && hour < 12
      ? '☀️ Good morning, superstar'
      : hour >= 12 && hour < 17
      ? '🌤️ Keep glowing,'
      : hour >= 17 && hour < 21
      ? '🌇 Lovely evening,'
      : '🌙 Night hero';
  return '$words $name';
}
