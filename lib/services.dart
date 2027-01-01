import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Data kept on this phone: the account, the sheet link and the saved entries.
class Store {
  Store._(this._prefs)
    : darkMode = ValueNotifier(_prefs.getBool('darkMode') ?? false);

  final SharedPreferences _prefs;

  static Future<Store> open() async =>
      Store._(await SharedPreferences.getInstance());

  /// The whole app listens to this, so the theme changes at once.
  final ValueNotifier<bool> darkMode;

  Future<void> setDarkMode(bool on) async {
    darkMode.value = on;
    await _prefs.setBool('darkMode', on);
  }

  String get username =>
      _prefs.getString('username') ??
      name.toLowerCase().replaceAll(RegExp(r'\s+'), '.');
  String get jobTitle => _prefs.getString('jobTitle') ?? '';
  String get workplace => _prefs.getString('workplace') ?? '';
  String get bio => _prefs.getString('bio') ?? '';
  String get photoPath => _prefs.getString('photo') ?? '';

  Future<void> setPhoto(String path) => _prefs.setString('photo', path);

  Future<void> saveProfile({
    required String name,
    required String username,
    required String jobTitle,
    required String workplace,
    required String bio,
  }) async {
    await _prefs.setString('name', name.trim());
    if (username.trim().isEmpty) {
      await _prefs.remove('username');
    } else {
      await _prefs.setString('username', username.trim());
    }
    await _prefs.setString('jobTitle', jobTitle.trim());
    await _prefs.setString('workplace', workplace.trim());
    await _prefs.setString('bio', bio.trim());
  }

  bool get hasAccount => _prefs.containsKey('email');
  bool get signedIn => _prefs.getBool('signedIn') ?? false;
  String get name => _prefs.getString('name') ?? '';
  String get email => _prefs.getString('email') ?? '';
  /// Filled in by publish.ps1 from secrets.json, which is not in the source.
  static const builtInUrl = String.fromEnvironment('SHEET_URL');
  static const builtInCode = String.fromEnvironment('ACCESS_CODE');

  /// What was typed on this phone. Empty means the built-in sheet is used.
  String get typedUrl => _prefs.getString('sheetUrl') ?? '';
  String get typedCode => _prefs.getString('accessCode') ?? '';

  String get sheetUrl => typedUrl.isEmpty ? builtInUrl : typedUrl;

  /// The built-in code is only ever sent to the built-in sheet.
  String get accessCode =>
      typedCode.isEmpty && sheetUrl == builtInUrl ? builtInCode : typedCode;
  bool get connected => sheetUrl.isNotEmpty;

  String _hash(String password, String salt) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  Future<void> signUp(String name, String email, String password) async {
    final random = Random.secure();
    final salt = base64Url.encode(
      List.generate(16, (_) => random.nextInt(256)),
    );
    for (final key in ['username', 'jobTitle', 'workplace', 'bio', 'photo']) {
      await _prefs.remove(key);
    }
    await _prefs.setString('name', name.trim());
    await _prefs.setString('email', email.trim().toLowerCase());
    await _prefs.setString('salt', salt);
    await _prefs.setString('password', _hash(password, salt));
    await _prefs.setBool('signedIn', true);
  }

  Future<bool> signIn(String email, String password) async {
    final ok =
        email.trim().toLowerCase() == this.email &&
        _hash(password, _prefs.getString('salt') ?? '') ==
            _prefs.getString('password');
    if (ok) await _prefs.setBool('signedIn', true);
    return ok;
  }

  Future<void> signOut() => _prefs.setBool('signedIn', false);

  Future<void> connect(String url, String code) async {
    await _prefs.setString('sheetUrl', url.trim());
    await _prefs.setString('accessCode', code.trim());
  }

  List<SheetEntry> get history => [
    for (final s in _prefs.getStringList('history') ?? const <String>[])
      SheetEntry.fromJson(jsonDecode(s) as Map<String, dynamic>),
  ];

  Future<void> addHistory(SheetEntry entry) => _prefs.setStringList('history', [
    jsonEncode(entry.toJson()),
    ...(_prefs.getStringList('history') ?? const <String>[]).take(99),
  ]);

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  /// The language it listens for. Replies follow the language of the question.
  bool get tamil => _prefs.getBool('tamil') ?? false;
  Future<void> setTamil(bool on) => _prefs.setBool('tamil', on);

  List<ChatTurn> get chat => [
    for (final s in _prefs.getStringList('chat') ?? const <String>[])
      ChatTurn.fromJson(jsonDecode(s) as Map<String, dynamic>),
  ];

  /// Oldest first; only the last 30 are kept.
  Future<void> addChat(ChatTurn turn) {
    final all = [
      ...(_prefs.getStringList('chat') ?? const <String>[]),
      jsonEncode(turn.toJson()),
    ];
    return _prefs.setStringList(
      'chat',
      all.sublist(all.length > 30 ? all.length - 30 : 0),
    );
  }

  /// The camera saves into a temporary folder, so keep our own copy.
  Future<String> keepPhoto(String path) async {
    final dir = await getApplicationDocumentsDirectory();
    final target =
        '${dir.path}/chart_${DateTime.now().millisecondsSinceEpoch}.jpg';
    return (await File(path).copy(target)).path;
  }

  /// A new file name each time, so the old picture is not shown from memory.
  Future<String> saveProfilePhoto(List<int> png) async {
    final dir = await getApplicationDocumentsDirectory();
    final target =
        '${dir.path}/profile_${DateTime.now().millisecondsSinceEpoch}.png';
    return (await File(target).writeAsBytes(png)).path;
  }
}

class SheetException implements Exception {
  SheetException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Talks to the script deployed on the Excel sheet. The Claude key lives in
/// that script, never inside this app.
class SheetApi {
  SheetApi(this.store, {http.Client? client})
    : _client = client ?? http.Client();

  final Store store;
  final http.Client _client;

  /// Reads a photo of the paper chart. Without a connected sheet it returns
  /// clearly marked example data, so the app can be tried out.
  Future<SheetEntry> scan(String photoPath) async {
    if (!store.connected) {
      await Future<void>.delayed(const Duration(seconds: 1));
      return SheetEntry(
        room: '201',
        date: DateTime.now(),
        marks: exampleMarks(),
        photoPath: photoPath,
        sample: true,
      );
    }
    final reply = await _post({
      'action': 'scan',
      'mimeType': 'image/jpeg',
      'image': base64Encode(await File(photoPath).readAsBytes()),
      'documents': documentNames,
    });
    return parseScan(reply, photoPath);
  }

  Future<void> save(SheetEntry entry) async {
    await _post({
      'action': 'write',
      'room': entry.room,
      'date': entry.date.toIso8601String().substring(0, 10),
      'rows': [
        for (var i = 0; i < documentNames.length; i++)
          {'name': documentNames[i], 'status': entry.marks[i].code},
      ],
    });
  }

  /// Asks the chat, sending the saved entries and the last few turns.
  Future<String> ask(String question, List<ChatTurn> earlier) async {
    if (!store.connected) {
      throw SheetException('Connect your sheet to use the chat.');
    }
    final reply = await _post({
      'action': 'chat',
      'question': question,
      'name': store.firstName,
      'activity': activityText(store.history),
      'history': [
        for (final t in earlier.skip(earlier.length > 4 ? earlier.length - 4 : 0))
          t.toJson(),
      ],
    });
    final answer = '${reply['answer'] ?? ''}'.trim();
    if (answer.isEmpty) throw SheetException('No answer came. Please ask again.');
    return answer;
  }

  static SheetEntry parseScan(Map<String, dynamic> reply, String photoPath) {
    final byName = <String, Mark>{
      for (final row in reply['rows'] as List? ?? const [])
        if (row is Map) '${row['name']}': Mark.fromCode(row['status']),
    };
    return SheetEntry(
      room: '${reply['room'] ?? ''}',
      date: DateTime.tryParse('${reply['date']}') ?? DateTime.now(),
      marks: [for (final n in documentNames) byName[n] ?? Mark.unclear],
      photoPath: photoPath,
    );
  }

  static List<Mark> exampleMarks() {
    const na = {2, 3, 13, 14, 22, 24, 25, 26, 36, 37};
    return [
      for (var no = 1; no <= documentNames.length; no++)
        na.contains(no)
            ? Mark.notApplicable
            : no == 1
            ? Mark.doctorSign
            : no >= 34
            ? Mark.incomplete
            : Mark.complete,
    ];
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    try {
      final request = http.Request('POST', Uri.parse(store.sheetUrl))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({...body, 'accessCode': store.accessCode});
      var response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 90)),
      );
      // Google Apps Script answers a POST with a redirect to the result.
      final location = response.headers['location'];
      if (response.statusCode == 302 && location != null) {
        response = await _client
            .get(Uri.parse(location))
            .timeout(const Duration(seconds: 90));
      }
      if (response.statusCode != 200) {
        throw SheetException(
          'The sheet answered with an error '
          '(${response.statusCode}). Check the link in Settings.',
        );
      }
      final reply = jsonDecode(utf8.decode(response.bodyBytes));
      if (reply is! Map<String, dynamic> || reply['ok'] != true) {
        throw SheetException(
          reply is Map && reply['error'] != null
              ? '${reply['error']}'
              : 'The sheet did not accept the request.',
        );
      }
      return reply;
    } on SheetException {
      rethrow;
    } catch (_) {
      throw SheetException(
        'Could not reach the sheet. Check the internet and the link.',
      );
    }
  }
}
