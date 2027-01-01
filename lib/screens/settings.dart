import 'package:flutter/material.dart';

import '../services.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});

  final Store store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _url = TextEditingController(text: widget.store.sheetUrl);
  late final _code = TextEditingController(text: widget.store.accessCode);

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
      messenger.showSnackBar(const SnackBar(
          content: Text('The link must start with https://')));
      return;
    }
    await widget.store.connect(url, _code.text);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Connect sheet')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                    'Paste the link you get after deploying the sheet script. '
                    'Leave it empty to use practice mode.',
                    style: TextStyle(color: AppColors.muted)),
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
                const Spacer(),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ),
        ),
      );
}
