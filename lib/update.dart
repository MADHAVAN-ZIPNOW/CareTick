import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

/// This build's version. publish.ps1 keeps it the same as pubspec.yaml.
const appVersion = '1.10.0';

/// Where each new release is announced.
const updateFeed =
    'https://raw.githubusercontent.com/MADHAVAN-ZIPNOW/CareTick/main/release/version.json';

class AppUpdate {
  AppUpdate(this.version, this.url, this.sha256, this.notes);

  final String version;
  final String url;
  final String? sha256;
  final String notes;
}

bool isNewer(String candidate, String current) {
  List<int> parts(String v) => [
    for (final p in v.split('.')) int.tryParse(p) ?? 0,
    0,
    0,
    0,
  ];
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// Returns null when the app is up to date or the check cannot be made.
Future<AppUpdate?> checkForUpdate({http.Client? client}) async {
  try {
    final uri = Uri.parse(updateFeed);
    final response = await (client?.get(uri) ?? http.get(uri)).timeout(
      const Duration(seconds: 10),
    );
    if (response.statusCode != 200) return null;
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final version = '${json['version']}', url = '${json['url']}';
    if (!url.startsWith('https://') || !isNewer(version, appVersion)) {
      return null;
    }
    return AppUpdate(
      version,
      url,
      json['sha256'] as String?,
      '${json['notes'] ?? ''}',
    );
  } catch (_) {
    return null;
  }
}

Future<void> showUpdatePopup(BuildContext context, AppUpdate update) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(update),
    );

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog(this.update);

  final AppUpdate update;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  StreamSubscription<OtaEvent>? _download;
  String? _status;
  bool _busy = false;

  @override
  void dispose() {
    _download?.cancel();
    super.dispose();
  }

  void _show(String status, {required bool busy}) {
    if (!mounted) return;
    setState(() {
      _status = status;
      _busy = busy;
    });
  }

  void _start() {
    _show('Starting download…', busy: true);
    _download?.cancel();
    try {
      _download = OtaUpdate()
          .execute(
            widget.update.url,
            destinationFilename: 'caretick.apk',
            sha256checksum: widget.update.sha256,
          )
          .listen((event) {
            switch (event.status) {
              case OtaStatus.DOWNLOADING:
                _show('Downloading ${event.value ?? '0'}%', busy: true);
              case OtaStatus.INSTALLING:
                _show('Tap "Install" on the Android screen.', busy: false);
              case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
                _show(
                  'Please allow CareTick to install updates, then try again.',
                  busy: false,
                );
              default:
                _show(
                  'The update did not finish. Please try again.',
                  busy: false,
                );
            }
          });
    } catch (_) {
      _show('The update could not start.', busy: false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('New version ${widget.update.version}'),
    content: Text(
      _status ??
          (widget.update.notes.isEmpty
              ? 'Please update CareTick to get the latest changes.'
              : widget.update.notes),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Later'),
      ),
      TextButton(onPressed: _busy ? null : _start, child: const Text('Update')),
    ],
  );
}
