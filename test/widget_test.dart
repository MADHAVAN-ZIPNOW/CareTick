import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caretick/chat_pdf.dart';
import 'package:caretick/main.dart';
import 'package:caretick/models.dart';
import 'package:caretick/screens/camera.dart';
import 'package:caretick/screens/chat.dart';
import 'package:caretick/screens/capture.dart';
import 'package:caretick/screens/crop.dart';
import 'package:caretick/screens/forms.dart';
import 'package:caretick/screens/home.dart';
import 'package:caretick/screens/profile.dart';
import 'package:caretick/screens/review.dart';
import 'package:caretick/screens/talk.dart';
import 'package:caretick/voice.dart';
import 'package:caretick/services.dart';
import 'package:caretick/trim.dart';
import 'package:caretick/jobs.dart';
import 'package:image/image.dart' as img;
import 'package:caretick/share.dart';
import 'package:archive/archive.dart';
import 'package:caretick/theme.dart';
import 'package:caretick/update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hears one question, then silence.
class FakeVoice implements Voice {
  final spoken = <String>[];
  var _asked = false;

  @override
  String? get problem => null;

  @override
  double get level => 0.5;

  @override
  Future<String> listen({
    required bool tamil,
    required void Function(String words) onWords,
  }) async {
    if (_asked) return '';
    _asked = true;
    onWords('how many today');
    return 'how many today';
  }

  @override
  Future<void> finish() async {}

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> watch(void Function() onSpeech) async {}

  @override
  Future<void> unwatch() async {}

  @override
  Future<List<VoiceChoice>> voices(bool tamil) async => const [];

  @override
  Future<void> choose(bool tamil, String name) async {}

  @override
  Future<void> stop() async {}
}

/// The chat's sand cloud never stops moving, so wait a while instead of
/// waiting for everything to settle.
Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void usePhone(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('sign up opens the home screen', (tester) async {
    usePhone(tester, const Size(360, 720));
    await tester.pumpWidget(CareTickApp(store: await Store.open()));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Priya');
    await tester.enterText(fields.at(1), 'priya@example.com');
    await tester.enterText(fields.at(2), 'secret123');
    await tester.ensureVisible(find.text('Sign up'));
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    expect(find.text('Photograph the patient file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('profile, dark mode and sign out at $size', (tester) async {
      usePhone(tester, size);
      final store = await Store.open();
      await store.signUp('Priya K', 'priya@example.com', 'secret123');
      await tester.pumpWidget(CareTickApp(store: store));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.logout), findsNothing);

      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('priya.k'), findsOneWidget);
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      final bio = find.byKey(const Key('Bio'));
      await tester.ensureVisible(bio);
      for (final entry in {
        'Job title': 'Ward assistant',
        'Hospital name': 'City Hospital',
      }.entries) {
        final field = find.byKey(Key(entry.key));
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }
      await tester.enterText(bio, 'Inpatient desk');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Ward assistant'), findsOneWidget);
      expect(find.text('City Hospital'), findsOneWidget);
      expect(find.text('Inpatient desk'), findsOneWidget);
      expect(find.byType(Avatar), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(Switch))).brightness,
        Brightness.dark,
      );
      expect((await Store.open()).darkMode.value, isTrue);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('crop gives a square 600 pixel photo', (tester) async {
    usePhone(tester, const Size(360, 720));
    final file = File('${Directory.systemTemp.path}/caretick_crop_test.png');

    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 900, 500),
        Paint()..color = Colors.orange,
      );
      final image = await recorder.endRecording().toImage(900, 500);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await file.writeAsBytes(png!.buffer.asUint8List());
    });

    Uint8List? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => CropScreen(path: file.path)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 25; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await tester.tap(find.text('open'));
    await settle();
    await tester.tap(find.text('Use photo'));
    await settle();
    expect(result, isNotNull);
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(result!);
      final image = (await codec.getNextFrame()).image;
      expect((image.width, image.height), (600, 600));
    });
    file.deleteSync();
  });

  test('wrong password is refused', () async {
    final store = await Store.open();
    await store.signUp('Priya', 'priya@example.com', 'secret123');
    await store.signOut();
    expect(await store.signIn('priya@example.com', 'nope'), isFalse);
    expect(await store.signIn('Priya@example.com', 'secret123'), isTrue);
  });

  for (final size in const [Size(320, 568), Size(360, 720), Size(412, 915)]) {
    testWidgets('all 37 rows can be checked at $size', (tester) async {
      usePhone(tester, size);
      final store = await Store.open();
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: ReviewScreen(
            store: store,
            entry: SheetEntry(
              room: '201',
              date: DateTime(2026, 12, 23),
              marks: SheetApi.exampleMarks(),
              sample: true,
            ),
          ),
        ),
      );
      final seen = <String>{};
      while (true) {
        seen.addAll(
          documentNames.where((n) => find.text(n).evaluate().isNotEmpty),
        );
        if (find.text('Next').evaluate().isEmpty) break;
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(seen.length, documentNames.length);
      expect(find.text('Save to sheet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  FormPage page(
    String form, {
    List<String> empty = const [],
    String nurse = 'not_asked',
    String doctor = 'signed',
    bool readable = true,
    String room = '',
  }) => FormPage(
    form: form,
    path: 'x.jpg',
    emptyFields: empty,
    nurseSign: nurse,
    doctorSign: doctor,
    readable: readable,
    room: room,
    date: room.isEmpty ? '' : '2026-12-29',
  );

  test('marks follow the sheet rules', () {
    expect(markFor([]), Mark.notApplicable);
    expect(markFor([page('a')]), Mark.complete);
    expect(markFor([page('a', empty: ['Weight'])]), Mark.incomplete);
    expect(markFor([page('a', nurse: 'missing')]), Mark.incomplete);
    expect(markFor([page('a', doctor: 'missing')]), Mark.doctorSign);
    expect(markFor([page('a', readable: false)]), Mark.unclear);
    expect(
      markFor([page('a'), page('a', empty: ['Time'])]),
      Mark.incomplete,
      reason: 'the back side counts too',
    );
  });

  test('pages are grouped by form, and new forms get their own row', () {
    final entry = SheetEntry.fromPages([
      page('Pain score', room: '105'),
      page('Admission Form', room: '208'),
      page('Consent for Photos', doctor: 'missing'),
    ], newForms: ['Older New Form']);
    expect(entry.room, '208', reason: 'the admission form is trusted first');
    expect(entry.marks[0], Mark.complete);
    expect(entry.marks[32], Mark.complete);
    expect(entry.marks[1], Mark.notApplicable);
    expect(entry.extra, {
      'Older New Form': Mark.notApplicable,
      'Consent for Photos': Mark.doctorSign,
    });
    final back = SheetEntry.fromJson(
      jsonDecode(jsonEncode(entry.toJson())) as Map<String, dynamic>,
    );
    expect(back.names.length, 39);
    expect(back.pagesOf('pain score'), hasLength(1));
    expect(activityText([back]), contains("Doctor's sign missing"));
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('confirmed pages are handed over and the screen closes at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      final store = await Store.open();
      await store.connect('https://script.example/exec', 'code1');
      final handed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CaptureScreen(
                      store: store,
                      scan: () async => ['a.jpg', 'b.jpg'],
                      submit: (photos) async => handed.addAll(photos),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('2 pages'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete page 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(handed, ['a.jpg']);
      expect(find.text('open'), findsOneWidget);
      expect(find.text('Sending to the sheet. You can close the app.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved patient shows each form by name at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: FormsScreen(
            entry: SheetEntry.fromPages([
              page('Pain score', empty: ['Time'], room: '208'),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pain score'), findsOneWidget);
      expect(find.text('Empty: Time'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('only a newer version is offered', () async {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: $appVersion+'),
    );
    expect(isNewer('1.0.10', '1.0.9'), isTrue);
    expect(isNewer('1.0.0', '1.0.0'), isFalse);
    MockClient feed(String v) => MockClient(
      (_) async => http.Response(
        '{"version":"$v","url":"https://x.example/a.apk"}',
        200,
      ),
    );
    expect(await checkForUpdate(client: feed(appVersion)), isNull);
    expect((await checkForUpdate(client: feed('9.0.0')))?.version, '9.0.0');
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('chat answers from saved entries at $size', (tester) async {
      usePhone(tester, size);
      final store = await Store.open();
      await store.signUp('Priya', 'priya@example.com', 'secret123');
      await store.addChat(const ChatTurn('hello', 'Hi Priya'));
      await tester.pumpWidget(CareTickApp(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat'));
      await frames(tester);
      expect(find.byTooltip('Live talk'), findsOneWidget);
      expect(find.text('Hi Priya'), findsOneWidget);
      expect(find.byTooltip('Send'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('live talk hears, answers aloud and saves at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      final store = await Store.open();
      await store.signUp('Priya K', 'priya@example.com', 'secret123');
      await store.connect('https://script.example/exec', 'code1');
      final voice = FakeVoice();
      final api = SheetApi(
        store,
        client: MockClient((request) async {
          expect(jsonDecode(request.body)['name'], 'Priya');
          return http.Response('{"ok":true,"answer":"Two, Priya."}', 200);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: TalkScreen(store: store, voice: voice, api: api)),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(greeting('Priya')), findsOneWidget);
      expect(voice.spoken, ['Two, Priya.']);
      expect(store.chat.single.answer, 'Two, Priya.');
      expect(find.text('Tap to talk'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('the chat sends the saved entries, without practice ones', () async {
    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    for (final (room, sample) in [('208', false), ('999', true)]) {
      await store.addHistory(
        SheetEntry(
          room: room,
          date: DateTime(2026, 12, 23),
          marks: SheetApi.exampleMarks(),
          sample: sample,
        ),
      );
    }
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['action'], 'chat');
      expect(body.containsKey('name'), isTrue);
      expect(body['activity'], contains('Room 208'));
      expect(body['activity'], isNot(contains('999')));
      return http.Response('{"ok":true,"answer":"One sheet."}', 200);
    });
    expect(
      await SheetApi(store, client: client).ask('How many?', const []),
      'One sheet.',
    );
  });

  test('with a chat key the question goes straight to Team Pulse', () async {
    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    final client = MockClient((request) async {
      expect(request.url, SheetApi.chatUrl);
      expect(request.headers['X-App-Key'], 'k1');
      expect(request.body, isNot(contains('code1')));
      return http.Response('{"ok":true,"answer":"Hello."}', 200);
    });
    final api = SheetApi(store, client: client, chatKey: 'k1');
    expect(await api.ask('hi', const []), 'Hello.');
  });

  test('follows the redirect Apps Script sends after a POST', () async {
    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expect(jsonDecode(request.body)['accessCode'], 'code1');
        return http.Response(
          '',
          302,
          headers: {'location': 'https://result.example/r'},
        );
      }
      return http.Response('{"ok":true}', 200);
    });
    await SheetApi(store, client: client).save(
      SheetEntry(
        room: '201',
        date: DateTime(2026, 12, 23),
        marks: SheetApi.exampleMarks(),
      ),
    );
  });

  test('the ZIP carries the patient name, the exact time and all photos', () async {
    final folder = Directory.systemTemp.createTempSync('caretick_zip');
    addTearDown(() => folder.deleteSync(recursive: true));
    final photo = File('${folder.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
    final entry = SheetEntry(
      room: '208',
      date: DateTime(2026, 12, 29),
      marks: SheetApi.exampleMarks(),
      patient: 'Test Patient',
      savedAt: DateTime(2027, 1, 2, 15, 5, 9),
      pages: [
        for (var i = 0; i < 2; i++)
          FormPage.fromJson({'form': 'Pain score'}, photo.path),
      ],
    );
    final zip = await zipEntry(entry, folder);
    expect(zip.path, endsWith('Test_Patient_2027-01-02_15-05-09.zip'));
    final names = ZipDecoder().decodeBytes(zip.readAsBytesSync()).files
        .map((f) => f.name);
    expect(names, ['Pain score 1.jpg', 'Pain score 2.jpg']);
    expect(uploadedAt(entry.savedAt), '2-Jan-2027, 3:05:09 PM');
  });

  test('chats can be started, searched, pinned, dated and deleted', () async {
    SharedPreferences.setMockInitialValues({
      'chat': ['{"question":"old one","answer":"yes"}'],
    });
    final store = await Store.open();
    expect(store.chat.single.question, 'old one', reason: 'nothing is lost');
    await store.newChat();
    expect(store.chat, isEmpty);
    await store.addChat(ChatTurn('about Meena', 'ok', DateTime(2027, 1, 2)));
    expect(store.chats, hasLength(2));
    expect(store.chats.where((c) => c.matches('meena')), hasLength(1));
    final meena = store.chats.firstWhere((c) => c.matches('meena'));
    expect(meena.within(DateTime(2027, 1, 2), DateTime(2027, 1, 2)), isTrue);
    expect(meena.within(DateTime(2027, 1, 3), DateTime(2027, 1, 4)), isFalse);
    final old = store.chats.firstWhere((c) => c.matches('old one'));
    await store.pinChat(old.id, true);
    expect(store.chats.first.title, 'old one');
    await store.deleteChat(meena.id);
    expect(store.chats, hasLength(1));
    expect(store.chat, isEmpty);
  });

  test('a patient named in the question is sent first', () {
    SheetEntry entry(String room, String patient) => SheetEntry(
      room: room,
      date: DateTime(2026, 12, 29),
      marks: SheetApi.exampleMarks(),
      patient: patient,
    );
    final text = activityText([
      entry('101', 'Kavitha'),
      entry('102', 'Mrs. Meena R'),
    ], 'any doubt in meena file?');
    expect(text.indexOf('Room 102'), lessThan(text.indexOf('Room 101')));
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('the chat side panel opens and starts a new chat at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      final store = await Store.open();
      await store.signUp('Priya', 'priya@example.com', 'secret123');
      await store.addChat(const ChatTurn('hello', 'Hi Priya'));
      await tester.pumpWidget(CareTickApp(store: store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chat'));
      await frames(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await frames(tester);
      expect(find.text('Search chats'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'New chat'));
      await frames(tester);
      expect(find.text('What is a partograph?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('uploading an old file again changes only what was photographed', () async {
    final first = SheetEntry.fromPages([
      page('Admission Form', room: '208'),
      page('Pain score', empty: ['Time']),
      page('TPR Chart'),
    ]);
    final again = SheetEntry.fromPages([page('Pain score')]);
    final previous = previousOf(
      [first],
      again,
      room: '208',
      patient: '',
      date: again.date,
    );
    expect(previous, same(first));
    final merged = combine(
      previous,
      again,
      manual: {},
      room: '208',
      patient: '',
      date: first.date,
    );
    expect(merged.markAt(merged.names.indexOf('Pain score')), Mark.complete);
    expect(merged.markAt(merged.names.indexOf('TPR Chart')), Mark.complete);
    expect(merged.pagesOf('Pain score'), hasLength(1));
    expect(merged.pagesOf('TPR Chart'), hasLength(1));

    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    await store.addHistory(first);
    await store.addHistory(merged, replacing: first);
    expect(store.history, hasLength(1), reason: 'no duplicate');

    late List<dynamic> sent;
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['action'] == 'write') sent = body['rows'] as List;
      return http.Response('{"ok":true}', 200);
    });
    await SheetApi(store, client: client).save(merged, changed: {'Pain score'});
    final rows = {for (final r in sent) r['name']: r};
    expect(rows['Pain score']['keep'], isNull);
    expect(rows['TPR Chart']['keep'], isTrue);
    expect(rows.containsKey('Partograph'), isFalse);
  });

  test('a different patient in the same room is not merged', () {
    SheetEntry entry(String name) => SheetEntry(
      room: '208',
      date: DateTime(2026, 12, 29),
      marks: SheetApi.exampleMarks(),
      patient: name,
    );
    SheetEntry? found(String name) => previousOf(
      [entry('Mrs. Meena')],
      entry(name),
      room: '208',
      patient: name,
      date: DateTime(2026, 12, 29),
    );
    expect(found('Kavitha'), isNull);
    expect(found('meena'), isNotNull);
  });

  test('a photo is cut to the paper, but never on a doubtful box', () {
    final photo = img.encodeJpg(img.Image(width: 1000, height: 800));
    final cut = img.decodeJpg(trimToPage((photo, [0.2, 0.1, 0.8, 0.9])))!;
    expect((cut.width, cut.height), (640, 672));
    expect(trimToPage((photo, [0.4, 0.4, 0.5, 0.5])), same(photo));
  });

  test('a waiting file survives a failure and is sent on the next run', () async {
    final folder = Directory.systemTemp.createTempSync('caretick_job');
    addTearDown(() => folder.deleteSync(recursive: true));
    final photos = [
      for (final n in ['a', 'b'])
        (File('${folder.path}/$n.jpg')..writeAsBytesSync([1])).path,
    ];
    final root = Directory('${folder.path}/jobs');
    await Job.create(root, photos);
    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    var online = false;
    var reads = 0;
    final api = SheetApi(
      store,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] != 'page') return http.Response('{"ok":true}', 200);
        reads++;
        // The second page fails while there is no network.
        if (!online && reads > 1) return http.Response('', 500);
        return http.Response(
          '{"ok":true,"form":"Pain score","emptyFields":[],"readable":true,'
          '"nurseSign":"not_asked","doctorSign":"signed","room":"208"}',
          200,
        );
      }),
    );
    Future<List<int>> prepare(String path) async => [1];
    await expectLater(
      runJob(Job.pending(root).single, store, api, prepare: prepare),
      throwsA(isA<SheetException>()),
    );
    expect(Job.pending(root).single.read, hasLength(1));
    online = true;
    reads = 0;
    final entry = await runJob(
      Job.pending(root).single,
      store,
      api,
      prepare: prepare,
    );
    expect(reads, 1, reason: 'the page already read is not read again');
    expect(entry.room, '208');
    expect(Job.pending(root), isEmpty);
    expect(store.history, hasLength(1));
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('the camera view keeps most of the screen at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      await tester.pumpWidget(const MaterialApp(home: CameraScreen()));
      await tester.pumpAndSettle();
      final view = tester.getSize(find.byKey(const Key('view')));
      expect(view.height, greaterThan(size.height * 0.6));
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('a patient already in the sheet is reported, not doubled', () async {
    SharedPreferences.setMockInitialValues({
      'sheetUrl': 'https://example.com/exec',
      'accessCode': 'code',
    });
    final store = await Store.open();
    var existed = true;
    String? patient;
    final api = SheetApi(
      store,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['action'] != 'write') {
          return http.Response(jsonEncode({'ok': true, 'entries': []}), 200);
        }
        patient = body['patient'] as String;
        return http.Response(
          jsonEncode({
            'ok': true,
            'existed': existed,
            'column': 'H',
            'changed': 2,
          }),
          200,
        );
      }),
    );
    final entry = SheetEntry.fromPages(const [
      FormPage(form: 'Admission Form', path: 'a', room: '202', patient: 'Asha'),
    ]);
    expect(
      await api.save(entry),
      'Asha, Room 202 is already in the sheet (column H). '
      'No second copy was made. Marks updated: 2.',
    );
    expect(patient, 'Asha');
    existed = false;
    expect(await api.save(entry), '');
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('history lists patients in cards at $size', (tester) async {
      usePhone(tester, size);
      SharedPreferences.setMockInitialValues({
        'name': 'Priya',
        'email': 'priya@example.com',
        'signedIn': true,
      });
      final store = await Store.open();
      await store.addHistory(
        SheetEntry.fromPages(const [
          FormPage(form: 'Admission Form', path: 'a', patient: 'Mrs. Asha Devi'),
        ]),
      );
      await tester.pumpWidget(
        MaterialApp(home: HomeScreen(store: store)),
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Mrs. Asha Devi'), findsWidgets);
      expect(find.byType(Card), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('a correction waits on the phone until the sheet takes it', () async {
    SharedPreferences.setMockInitialValues({
      'sheetUrl': 'https://example.com/exec',
      'accessCode': 'code',
    });
    final store = await Store.open();
    var online = false;
    final api = SheetApi(
      store,
      client: MockClient((request) async {
        if (!online) throw const SocketException('offline');
        return http.Response(
          jsonEncode({'ok': true, 'entries': [], 'existed': true}),
          200,
        );
      }),
    );
    await store.addToOutbox(
      SheetEntry.fromPages(const [
        FormPage(form: 'Admission Form', path: 'a', room: '202'),
      ]),
      null,
    );
    await expectLater(sendEdits(store, api), throwsA(isA<SheetException>()));
    expect(store.outbox, hasLength(1));
    online = true;
    await sendEdits(store, api);
    expect(store.outbox, isEmpty);
    expect(store.directSheet, isTrue);
  });

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('the update pop-up fits at $size', (tester) async {
      usePhone(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUpdatePopup(
                context,
                AppUpdate('9.0.0', 'https://example.com/a.apk', null, 'News'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('New version 9.0.0'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(320, 568), Size(360, 720)]) {
    testWidgets('chat scrolls, types by voice and clears at $size', (
      tester,
    ) async {
      usePhone(tester, size);
      SharedPreferences.setMockInitialValues({
        'sheetUrl': 'https://example.com/exec',
        'accessCode': 'code',
      });
      final store = await Store.open();
      await store.addChat(const ChatTurn('first question', 'first answer'));
      await store.addChat(const ChatTurn('second question', 'second answer'));
      final api = SheetApi(
        store,
        chatKey: '',
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({'ok': true, 'answer': 'Two.'}),
            200,
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatPage(store: store, api: api, voice: FakeVoice()),
          ),
        ),
      );
      await frames(tester);
      // Both are on one screen that scrolls; there are no pages.
      expect(find.text('second answer'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      await tester.tap(find.byTooltip('Speak'));
      await frames(tester);
      final box = tester.widget<TextField>(find.byType(TextField));
      expect(box.controller!.text, 'how many today');
      await tester.tap(find.byTooltip('Send'));
      await frames(tester);
      expect(box.controller!.text, isEmpty);
      expect(find.text('Two.'), findsOneWidget);
      expect(find.byTooltip('Live talk'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit question').first);
      await frames(tester);
      expect(box.controller!.text, isNotEmpty);
      expect(find.byTooltip('Copy answer'), findsWidgets);
      expect(find.byTooltip('Read aloud'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a chat becomes a PDF, over as many pages as it needs', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final pages = await drawChatPages([
        ChatTurn('What is a partograph?', 'A chart of labour. ' * 500),
        const ChatTurn('தமிழில் சொல்லு', 'சரி, சொல்கிறேன்.'),
      ]);
      expect(pages.length, greaterThan(1));
      final bytes = await pdfOf(pages);
      expect(String.fromCharCodes(bytes.take(8)), '%PDF-1.4');
      expect(String.fromCharCodes(bytes.skip(bytes.length - 6)), '%%EOF\n');
    });
  });

  test('the greeting follows the clock', () {
    String at(int hour) => greeting('Priya', DateTime(2027, 1, 2, hour));
    expect(at(6), contains('Rise and shine, Priya'));
    expect(at(10), contains('superstar Priya'));
    expect(at(14), contains('Keep glowing, Priya'));
    expect(at(19), contains('Lovely evening, Priya'));
    expect(at(23), contains('Night hero Priya'));
    expect(at(2), contains('Night hero Priya'));
  });

  test('talking over the reading is noticed, its own echo is not', () {
    const piece = Duration(milliseconds: 100);
    final over = TalkOver();
    for (var i = 0; i < 30; i++) {
      expect(over.hear(-35, piece), isFalse, reason: 'its own sound');
    }
    expect(over.hear(-12, piece), isFalse, reason: 'one bang is not talking');
    expect(over.hear(-35, piece), isFalse);
    expect(over.hear(-12, piece), isFalse);
    expect(over.hear(-12, piece), isFalse);
    expect(over.hear(-12, piece), isTrue);
    expect(loudness(Uint8List(320)), -120);
    expect(
      loudness(Uint8List.fromList([for (var i = 0; i < 160; i++) ...[0, 64]])),
      closeTo(-6, 0.1),
    );
  });

  test('a woman reads English, and the stored voice is used', () {
    const voices = [
      (name: 'en-us-x-iom-local', online: false),
      (name: 'en-us-x-sfg-network', online: true),
      (name: 'en-us-x-sfg-local', online: false),
    ];
    expect(defaultVoice(voices, false), 'en-us-x-sfg-local');
    expect(
      defaultVoice(const [
        (name: 'ta-in-x-tac-local', online: false),
        (name: 'ta-in-x-tac-network', online: true),
      ], true),
      'ta-in-x-tac-local',
    );
    expect(sentences('Hi there. How are you? சரி.'), hasLength(3));
  });

  testWidgets('a history entry can be changed and deleted', (tester) async {
    usePhone(tester, const Size(360, 720));
    SharedPreferences.setMockInitialValues({
      'name': 'Priya',
      'email': 'priya@example.com',
      'signedIn': true,
    });
    final store = await Store.open();
    await store.addHistory(
      SheetEntry.fromPages(const [
        FormPage(form: 'Admission Form', path: 'a', patient: 'Asha'),
      ]),
    );
    await tester.pumpWidget(MaterialApp(home: HomeScreen(store: store)));
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text(Mark.doctorSign.label));
    await tester.pumpAndSettle();
    expect(store.history.single.marks.first, Mark.doctorSign);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Share or delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.history, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('only the photos still shown are kept on the phone', () async {
    final docs = await Directory.systemTemp.createTemp('caretick');
    addTearDown(() => docs.delete(recursive: true));
    final store = await Store.open();
    Future<File> photo(String path) async =>
        (await File('${docs.path}/$path').create(recursive: true));
    final old = await photo('patient_1/Admission Form 1.jpg');
    final fresh = await photo('patient_2/Admission Form 1.jpg');
    final other = await photo('profile.jpg');
    final first = SheetEntry.fromPages([
      FormPage(form: 'Admission Form', path: old.path, patient: 'Asha'),
    ]);
    await store.addHistory(first);
    final second = SheetEntry.fromPages([
      FormPage(form: 'Admission Form', path: fresh.path, patient: 'Asha'),
    ]);
    await store.addHistory(second, replacing: first);

    // While a file waits to be sent, nothing is touched.
    final job = await Job.create(Directory('${docs.path}/jobs'), [other.path]);
    await removeUnusedPhotos(store, docs);
    expect(old.existsSync(), isTrue);
    await job.folder.delete(recursive: true);

    await removeUnusedPhotos(store, docs);
    expect(old.existsSync(), isFalse, reason: 'replaced by a newer photo');
    expect(fresh.existsSync(), isTrue);
    expect(other.existsSync(), isTrue, reason: 'not a patient photo');

    await store.deleteHistory(second);
    await removeUnusedPhotos(store, docs);
    expect(fresh.existsSync(), isFalse, reason: 'deleted from history');
  });

  testWidgets('editing a saved file sends only what was changed', (
    tester,
  ) async {
    usePhone(tester, const Size(360, 720));
    SharedPreferences.setMockInitialValues({});
    final store = await Store.open();
    final entry = SheetEntry.fromPages(const [
      FormPage(form: 'Admission Form', path: 'a', room: '202'),
    ]);
    await store.addHistory(entry);
    await tester.pumpWidget(
      MaterialApp(
        home: ReviewScreen(store: store, entry: store.history.single),
      ),
    );
    await tester.pumpAndSettle();
    // The button is on the last page.
    while (find.text('Save to sheet').evaluate().isEmpty) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Save to sheet'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(jsonDecode(store.outbox.single)['changed'], isEmpty);
  });
}
