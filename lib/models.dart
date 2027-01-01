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

class SheetEntry {
  SheetEntry({
    required this.room,
    required this.date,
    required this.marks,
    this.photoPath,
    this.sample = false,
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  String room;
  DateTime date;
  final List<Mark> marks;
  final String? photoPath;

  /// True when the marks are example data and were not read from the photo.
  final bool sample;
  final DateTime savedAt;

  int count(Mark mark) => marks.where((m) => m == mark).length;

  Map<String, dynamic> toJson() => {
    'room': room,
    'date': date.toIso8601String(),
    'marks': [for (final m in marks) m.code],
    'photoPath': photoPath,
    'sample': sample,
    'savedAt': savedAt.toIso8601String(),
  };

  factory SheetEntry.fromJson(Map<String, dynamic> json) => SheetEntry(
    room: json['room'] as String,
    date: DateTime.parse(json['date'] as String),
    marks: [for (final c in json['marks'] as List) Mark.fromCode(c)],
    photoPath: json['photoPath'] as String?,
    sample: json['sample'] == true,
    savedAt: DateTime.parse(json['savedAt'] as String),
  );
}

/// One question in the chat and its answer.
class ChatTurn {
  const ChatTurn(this.question, this.answer);

  final String question;
  final String answer;

  Map<String, dynamic> toJson() => {'question': question, 'answer': answer};

  factory ChatTurn.fromJson(Map<String, dynamic> json) =>
      ChatTurn(json['question'] as String, json['answer'] as String);
}

/// The saved entries as text, newest first, for the chat to answer from.
/// Practice entries are left out.
String activityText(List<SheetEntry> entries) {
  final lines = <String>[];
  var length = 0;
  for (final e in entries.where((e) => !e.sample)) {
    String named(Mark mark) => [
      for (var i = 0; i < e.marks.length; i++)
        if (e.marks[i] == mark) documentNames[i],
    ].join(', ');
    final line =
        'Room ${e.room}, chart date ${e.date.toIso8601String().substring(0, 10)}, '
        'saved ${e.savedAt.toIso8601String().substring(0, 16).replaceFirst('T', ' ')}: '
        '${e.count(Mark.complete)} complete, ${e.count(Mark.notApplicable)} N/A, '
        'incomplete [${named(Mark.incomplete)}], '
        "waiting for doctor's sign [${named(Mark.doctorSign)}]";
    length += line.length + 1;
    if (length > 19000) break;
    lines.add(line);
  }
  return lines.join('\n');
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortDate(DateTime d) => '${d.day}-${_months[d.month - 1]}';
