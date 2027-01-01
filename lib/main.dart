import 'package:flutter/material.dart';

import 'screens/auth.dart';
import 'screens/home.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(CareTickApp(store: await Store.open()));
}

class CareTickApp extends StatelessWidget {
  const CareTickApp({super.key, required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CareTick',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: store.signedIn
            ? HomeScreen(store: store)
            : AuthScreen(store: store),
      );
}
