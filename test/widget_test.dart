import 'dart:convert';
import 'dart:io';

import 'package:caretick/main.dart';
import 'package:caretick/models.dart';
import 'package:caretick/screens/review.dart';
import 'package:caretick/services.dart';
import 'package:caretick/theme.dart';
import 'package:caretick/update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
      await tester.pumpWidget(MaterialApp(
        theme: appTheme(),
        home: ReviewScreen(
          store: store,
          entry: SheetEntry(
              room: '201',
              date: DateTime(2026, 12, 23),
              marks: SheetApi.exampleMarks(),
              sample: true),
        ),
      ));
      final seen = <String>{};
      while (true) {
        seen.addAll(documentNames
            .where((n) => find.text(n).evaluate().isNotEmpty));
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
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('version: $appVersion+'));
    expect(isNewer('1.0.10', '1.0.9'), isTrue);
    expect(isNewer('1.0.0', '1.0.0'), isFalse);
    MockClient feed(String v) => MockClient((_) async => http.Response(
        '{"version":"$v","url":"https://x.example/a.apk"}', 200));
    expect(await checkForUpdate(client: feed(appVersion)), isNull);
    expect((await checkForUpdate(client: feed('9.0.0')))?.version, '9.0.0');
  });

  test('follows the redirect Apps Script sends after a POST', () async {
    final store = await Store.open();
    await store.connect('https://script.example/exec', 'code1');
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expect(jsonDecode(request.body)['accessCode'], 'code1');
        return http.Response('', 302,
            headers: {'location': 'https://result.example/r'});
      }
      return http.Response('{"ok":true}', 200);
    });
    await SheetApi(store, client: client).save(SheetEntry(
        room: '201',
        date: DateTime(2026, 12, 23),
        marks: SheetApi.exampleMarks()));
  });
}
