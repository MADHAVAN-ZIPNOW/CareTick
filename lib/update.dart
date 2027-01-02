import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

/// This build's version. publish.ps1 keeps it the same as pubspec.yaml.
const appVersion = '1.14.1';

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

  /// The part downloaded, from 0 to 1, while it is downloading.
  double? get _done {
    final found = RegExp(r'(\d+)%').firstMatch(_status ?? '');
    return found == null ? null : int.parse(found[1]!) / 100;
  }

  static const _colours = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6C4DF6), Color(0xFF1FB6C9), Color(0xFF35C48D)],
  );

  @override
  Widget build(BuildContext context) => Dialog(
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    // Shrinks on a very small screen.
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              decoration: const BoxDecoration(gradient: _colours),
              child: Column(
                children: [
                  const CircleAvatar(
                    radius: 32,
                    backgroundColor: Colors.white,
                    child: Icon(
                      Icons.rocket_launch_rounded,
                      size: 34,
                      color: Color(0xFFFF7A45),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'New version ${widget.update.version}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
              child: Column(
                children: [
                  Text(
                    _status ??
                        (widget.update.notes.isEmpty
                            ? 'Please update CareTick to get the latest changes.'
                            : widget.update.notes),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, height: 1.35),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: _done,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      color: const Color(0xFF6C4DF6),
                    ),
                  ],
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: _busy ? null : _colours,
                      color: _busy ? Colors.grey : null,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: _busy ? null : _start,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text(
                          'Update',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Later'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
