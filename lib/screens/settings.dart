import 'package:flutter/material.dart';

import '../services.dart';
import '../update.dart';
import 'auth.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});

  final Store store;

  Future<void> _signOut(BuildContext context) async {
    final navigator = Navigator.of(context);
    await store.signOut();
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => AuthScreen(store: store)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Column(
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: store.darkMode,
            builder: (context, dark, _) => SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('Dark mode'),
              value: dark,
              onChanged: store.setDarkMode,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('Connect sheet'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ConnectSheetScreen(store: store),
              ),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Version'),
            trailing: Text(appVersion),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(20),
            child: OutlinedButton.icon(
              onPressed: () => _signOut(context),
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ),
        ],
      ),
    ),
  );
}

class ConnectSheetScreen extends StatefulWidget {
  const ConnectSheetScreen({super.key, required this.store});

  final Store store;

  @override
  State<ConnectSheetScreen> createState() => _ConnectSheetScreenState();
}

class _ConnectSheetScreenState extends State<ConnectSheetScreen> {
  late final _url = TextEditingController(text: widget.store.typedUrl);
  late final _code = TextEditingController(text: widget.store.typedCode);

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _url.text.trim();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (url.isNotEmpty && Uri.tryParse(url)?.scheme != 'https') {
      messenger.showSnackBar(
        const SnackBar(content: Text('The link must start with https://')),
      );
      return;
    }
    await widget.store.connect(url, _code.text);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connect sheet')),
    body: SafeArea(
      // Scrolls only when the keyboard covers the form.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              Store.builtInUrl.isEmpty
                  ? 'Paste the link you get after deploying the sheet script. '
                        'Leave it empty to use practice mode.'
                  : 'Your sheet is already set up. Fill these in only to use '
                        'a different one.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Sheet link'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Access code'),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ),
    ),
  );
}
