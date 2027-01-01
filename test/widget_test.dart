import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:caretick/main.dart';
import 'package:caretick/models.dart';
import 'package:caretick/screens/crop.dart';
import 'package:caretick/screens/profile.dart';
import 'package:caretick/screens/review.dart';
import 'package:caretick/screens/talk.dart';
import 'package:caretick/voice.dart';
import 'package:caretick/services.dart';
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
  Future<void> stop() async {}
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
    expect(find.text('Take photo of the chart'), findsOneWidget);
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

  test('rows are matched by name, whatever order the chart uses', () {
    final entry = SheetApi.parseScan({
      'room': '202',
      'date': '2026-12-22',
      'rows': [
        {'name': 'Pain score', 'status': 'incomplete'},
        {'name': 'Admission Form', 'status': 'complete'},
      ],
    }, 'x.jpg');
    expect(entry.marks.first, Mark.complete);
    expect(entry.marks[32], Mark.incomplete);
    expect(entry.marks[1], Mark.unclear, reason: 'missing rows need a check');
  });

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
      await tester.pumpAndSettle();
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
      expect(find.text('Hi Priya'), findsOneWidget);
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
}
