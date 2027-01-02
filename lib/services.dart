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

  /// The language the chat box microphone writes in. Kept apart from live
  /// talk, which follows the language of the last answer.
  bool get typeTamil => _prefs.getBool('typeTamil') ?? false;
  Future<void> setTypeTamil(bool on) => _prefs.setBool('typeTamil', on);

  /// Picks up what the background sending has written.
  Future<void> reload() => _prefs.reload();

  /// Corrections saved on the phone that have not reached the sheet yet.
  List<String> get outbox => _prefs.getStringList('outbox') ?? const [];

  Future<void> addToOutbox(SheetEntry entry, Set<String>? changed) =>
      _prefs.setStringList('outbox', [
        ...outbox,
        jsonEncode({'entry': entry.toJson(), 'changed': changed?.toList()}),
      ]);

  Future<void> dropFromOutbox(String item) => _prefs.setStringList(
    'outbox',
    [for (final i in outbox) if (i != item) i],
  );

  /// True once the sheet has shown it is filled directly, with no script
  /// collecting the marks later.
  bool get directSheet => _prefs.getBool('directSheet') ?? false;
  Future<void> setDirectSheet() => _prefs.setBool('directSheet', true);

  /// Something to tell the user the next time they look at the app.
  String get notice => _prefs.getString('notice') ?? '';

  Future<void> setNotice(String text) => _prefs.setString('notice', text);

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

  /// Newest first. [replacing] is the older save of the same file, which is
  /// dropped so that a patient is not listed twice.
  /// Rewrites one saved entry where it is in the list, or removes it.
  Future<void> _rewrite(SheetEntry entry, String? replacement) {
    final id = entry.savedAt.toIso8601String();
    return _prefs.setStringList('history', [
      for (final s in _prefs.getStringList('history') ?? const <String>[])
        if ((jsonDecode(s) as Map)['savedAt'] != id) s else ?replacement,
    ]);
  }

  Future<void> updateHistory(SheetEntry entry) =>
      _rewrite(entry, jsonEncode(entry.toJson()));

  Future<void> deleteHistory(SheetEntry entry) => _rewrite(entry, null);

  Future<void> addHistory(SheetEntry entry, {SheetEntry? replacing}) {
    final gone = replacing?.savedAt.toIso8601String();
    return _prefs.setStringList('history', [
      jsonEncode(entry.toJson()),
      ...(_prefs.getStringList('history') ?? const <String>[])
          .where((s) => (jsonDecode(s) as Map)['savedAt'] != gone)
          .take(99),
    ]);
  }

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  /// The language it listens for. Replies follow the language of the question.
  bool get tamil => _prefs.getBool('tamil') ?? false;
  Future<void> setTamil(bool on) => _prefs.setBool('tamil', on);

  /// Every chat kept on this phone: pinned first, then the newest.
  List<Conversation> get chats {
    final saved = _prefs.getStringList('chats');
    final all = <Conversation>[
      for (final c in saved ?? const <String>[])
        Conversation.fromJson(jsonDecode(c) as Map<String, dynamic>),
    ];
    // The one chat kept by older versions.
    final old = _prefs.getStringList('chat');
    if (saved == null && old != null && old.isNotEmpty) {
      all.add(
        Conversation(
          id: 'first',
          updatedAt: DateTime.now(),
          turns: [
            for (final t in old)
              ChatTurn.fromJson(jsonDecode(t) as Map<String, dynamic>),
          ],
        ),
      );
    }
    return all..sort(
      (a, b) => a.pinned == b.pinned
          ? b.updatedAt.compareTo(a.updatedAt)
          : (a.pinned ? -1 : 1),
    );
  }

  /// The chat on screen. Empty means a new one, not started yet.
  String get chatId =>
      _prefs.getString('chatId') ??
      (_prefs.getStringList('chats') == null ? 'first' : '');
  Future<void> openChat(String id) => _prefs.setString('chatId', id);
  Future<void> newChat() => openChat('');

  List<ChatTurn> get chat {
    final id = chatId;
    for (final c in chats) {
      if (c.id == id) return c.turns;
    }
    return const [];
  }

  /// Keeps 100 chats of up to 50 turns; pinned chats are never dropped.
  Future<void> _keepChats(List<Conversation> all) {
    var unpinned = 100 - all.where((c) => c.pinned).length;
    return _prefs.setStringList('chats', [
      for (final c in all)
        if (c.pinned || unpinned-- > 0) jsonEncode(c.toJson()),
    ]);
  }

  Future<void> addChat(ChatTurn turn) async {
    final all = chats;
    final now = turn.at ?? DateTime.now();
    var current = all.where((c) => c.id == chatId).firstOrNull;
    if (current == null) {
      current = Conversation(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        turns: [],
        updatedAt: now,
      );
      all.add(current);
    }
    current.turns.add(ChatTurn(turn.question, turn.answer, now));
    if (current.turns.length > 50) current.turns.removeAt(0);
    current.updatedAt = now;
    all.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await openChat(current.id);
    await _keepChats(all);
  }

  Future<void> pinChat(String id, bool pinned) async {
    final all = chats;
    for (final c in all.where((c) => c.id == id)) {
      c.pinned = pinned;
    }
    await _keepChats(all);
  }

  Future<void> deleteChat(String id) async {
    final all = chats..removeWhere((c) => c.id == id);
    if (chatId == id) await newChat();
    await _keepChats(all);
  }

  /// Forms added to the sheet beyond the usual list.
  List<String> get newForms => _prefs.getStringList('newForms') ?? const [];
  Future<void> addNewForms(Iterable<String> names) =>
      _prefs.setStringList('newForms', {...newForms, ...names}.toList());

  /// Keeps a scanned page in the app's own folder, named after its form.
  Future<String> keepPage(String path, int patient, String form, int n) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = await Directory('${dir.path}/patient_$patient').create();
    final name = form.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
    return (await File(path).copy('${folder.path}/$name $n.jpg')).path;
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
  SheetApi(this.store, {http.Client? client, this.chatKey = builtInChatKey})
    : _client = client ?? http.Client();

  /// A key that may only chat. With it, questions go straight to Team Pulse,
  /// which is quicker than going through the sheet script.
  static const builtInChatKey = String.fromEnvironment('CHAT_KEY');
  static final chatUrl = Uri.parse(
    'https://team-pulse-mj1g.onrender.com/api/pool/chat',
  );
  final String chatKey;

  final Store store;
  final http.Client _client;

  /// Reads one photographed page. [forms] are the names in the sheet.
  Future<FormPage> readPage(
    String path,
    List<int> picture,
    List<String> forms,
  ) async {
    final reply = await _post({
      'action': 'page',
      'mimeType': 'image/jpeg',
      'image': base64Encode(picture),
      'forms': forms,
    });
    return FormPage.fromJson(reply, path);
  }

  /// Sends the marks to the sheet. [changed] are the forms photographed or set
  /// by hand this time. The others only fill cells that are still empty, so
  /// what is already in the sheet is not touched.
  ///
  /// Returns what the user should be told: that this patient was already in the
  /// sheet. Empty when it is a new column.
  Future<String> save(SheetEntry entry, {Set<String>? changed}) async {
    final date = entry.date.toIso8601String().substring(0, 10);
    final rows = <String, Map<String, dynamic>>{
      for (var i = 0; i < entry.names.length; i++)
        if (changed == null || changed.contains(entry.names[i]))
          entry.names[i]: {
            'name': entry.names[i],
            'status': entry.markAt(i).code,
          }
        else if (entry.markAt(i) != Mark.notApplicable)
          entry.names[i]: {
            'name': entry.names[i],
            'status': entry.markAt(i).code,
            'keep': true,
          },
    };
    // A save still waiting for the WPS script is replaced by this one, so its
    // changes are carried along.
    final waiting = store.directSheet
        ? null
        : (await _post({'action': 'pull'}))['entries'] as List?;
    for (final e in waiting ?? const []) {
      if (e is! Map || e['room'] != entry.room || e['date'] != date) continue;
      for (final row in e['rows'] as List? ?? const []) {
        if (row is! Map || row['keep'] == true || row['status'] == 'na') {
          continue;
        }
        final name = '${row['name']}';
        if (changed != null && !changed.contains(name)) {
          rows[name] = {'name': name, 'status': row['status']};
        }
      }
    }
    final reply = await _post({
      'action': 'write',
      'room': entry.room,
      'patient': entry.patient,
      'date': date,
      'rows': rows.values.toList(),
    });
    if (reply.containsKey('existed')) await store.setDirectSheet();
    if (reply['existed'] != true) return '';
    final who = [
      if (entry.patient.isNotEmpty) entry.patient,
      if (entry.room != entry.patient) 'Room ${entry.room}',
    ].join(', ');
    final count = reply['changed'] ?? 0;
    return '$who is already in the sheet (column ${reply['column']}). '
        'No second copy was made. '
        '${count == 0 ? 'Nothing had changed.' : 'Marks updated: $count.'}';
  }

  /// Asks the chat, sending the saved entries and the last few turns.
  Future<String> ask(String question, List<ChatTurn> earlier) async {
    if (!store.connected) {
      throw SheetException('Connect your sheet to use the chat.');
    }
    final body = <String, dynamic>{
      'question': question,
      'name': store.firstName,
      'activity': activityText(store.history, question),
      'history': [
        for (final t in earlier.skip(earlier.length > 4 ? earlier.length - 4 : 0))
          t.toJson(),
      ],
    };
    final reply = chatKey.isEmpty
        ? await _post({'action': 'chat', ...body})
        : await _direct(body);
    final answer = '${reply['answer'] ?? ''}'.trim();
    if (answer.isEmpty) throw SheetException('No answer came. Please ask again.');
    return answer;
  }

  Future<Map<String, dynamic>> _direct(Map<String, dynamic> body) async {
    try {
      final response = await _client
          .post(
            chatUrl,
            headers: {'Content-Type': 'application/json', 'X-App-Key': chatKey},
            body: jsonEncode(body),
          )
          // The server may have to wake up first.
          .timeout(const Duration(seconds: 90));
      final reply = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200 && reply is Map<String, dynamic>) {
        return reply;
      }
      final detail = reply is Map ? reply['detail'] : null;
      throw SheetException(
        detail is String ? detail : 'No answer came. Please ask again.',
      );
    } on SheetException {
      rethrow;
    } catch (_) {
      throw SheetException('No answer came. Check the internet and try again.');
    }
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

Future<void>? _sendingEdits;

/// Sends the corrections waiting on the phone, oldest first. Throws a
/// [SheetException] if one cannot be sent; it stays for the next try.
Future<void> sendEdits(Store store, SheetApi api) =>
    _sendingEdits ??= _sendEdits(store, api).whenComplete(() {
      _sendingEdits = null;
    });

Future<void> _sendEdits(Store store, SheetApi api) async {
  while (store.outbox.isNotEmpty) {
    final item = store.outbox.first;
    final json = jsonDecode(item) as Map<String, dynamic>;
    final changed = json['changed'] as List?;
    await api.save(
      SheetEntry.fromJson(json['entry'] as Map<String, dynamic>),
      changed: changed == null ? null : {for (final c in changed) '$c'},
    );
    await store.dropFromOutbox(item);
  }
}
