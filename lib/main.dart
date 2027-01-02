import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'screens/auth.dart';
import 'screens/home.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  runApp(CareTickApp(store: await Store.open()));
}

class CareTickApp extends StatelessWidget {
  const CareTickApp({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: store.darkMode,
    builder: (context, dark, _) => MaterialApp(
      title: 'CareTick',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      darkTheme: appTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: store.signedIn
          ? HomeScreen(store: store)
          : AuthScreen(store: store),
    ),
  );
}
