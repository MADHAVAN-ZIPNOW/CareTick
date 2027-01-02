import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:path_provider/path_provider.dart';

import 'jobs.dart';
import 'services.dart';

/// Where waiting patient files are kept.
Future<Directory> jobsFolder() async =>
    Directory('${(await getApplicationDocumentsDirectory()).path}/jobs');

/// Removes photos that are no longer shown anywhere.
Future<void> cleanPhotos() async {
  try {
    await removeUnusedPhotos(
      await Store.open(),
      await getApplicationDocumentsDirectory(),
    );
  } catch (e) {
    debugPrint('$e');
  }
}

/// Runs the waiting jobs in an Android service with a notification, so they go
/// on after the app is closed.
@pragma('vm:entry-point')
void backgroundEntry() {
  FlutterForegroundTask.setTaskHandler(_Sender());
}

class _Sender extends TaskHandler {
  bool _working = false;
  bool _again = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    unawaited(_work());
  }

  /// The app says there is more to do.
  @override
  void onReceiveData(Object data) => unawaited(_work());

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp();

  void _say(String text) {
    FlutterForegroundTask.updateService(notificationText: text);
    FlutterForegroundTask.sendDataToMain(text);
  }

  Future<void> _work() async {
    if (_working) {
      _again = true;
      return;
    }
    _working = true;
    var problem = '';
    try {
      final store = await Store.open();
      final api = SheetApi(store);
      final root = await jobsFolder();
      // A weak network gets three tries, a little apart.
      for (var attempt = 1; attempt <= 3; attempt++) {
        problem = '';
        do {
          _again = false;
          for (final job in Job.pending(root)) {
            try {
              await runJob(
                job,
                store,
                api,
                onProgress: (read, total) => _say(
                  read == total
                      ? 'Writing to the sheet…'
                      : 'Reading page ${read + 1} of $total…',
                ),
              );
            } on SheetException catch (e) {
              problem = e.message;
            }
          }
        } while (_again);
        if (problem.isEmpty) break;
        if (attempt < 3) {
          await Future<void>.delayed(const Duration(seconds: 30));
        }
      }
    } catch (e) {
      debugPrint('$e');
      problem = 'Something went wrong.';
    }
    _working = false;
    if (problem.isEmpty) {
      await cleanPhotos();
      FlutterForegroundTask.sendDataToMain('');
      await FlutterForegroundTask.stopService();
    } else {
      // The notification stays, so the nurse knows it has not been sent.
      _say('Not sent yet. Tap to open and try again. $problem');
    }
  }
}

/// Starts sending, or tells the running service there is more.
Future<void> startSending() async {
  if (await FlutterForegroundTask.isRunningService) {
    FlutterForegroundTask.sendDataToTask('more');
    return;
  }
  if (await FlutterForegroundTask.checkNotificationPermission() !=
      NotificationPermission.granted) {
    await FlutterForegroundTask.requestNotificationPermission();
  }
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'sending',
      channelName: 'Sending patient files',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
  final result = await FlutterForegroundTask.startService(
    serviceId: 7,
    serviceTypes: [ForegroundServiceTypes.dataSync],
    notificationTitle: 'CareTick',
    notificationText: 'Reading the patient file…',
    callback: backgroundEntry,
  );
  if (result is ServiceRequestFailure &&
      !await FlutterForegroundTask.isRunningService) {
    throw StateError('${result.error}');
  }
}

/// Keeps the photos on the phone and starts sending them.
Future<void> submitPages(List<String> photos) async {
  await Job.create(await jobsFolder(), photos);
  try {
    await startSending();
  } catch (_) {
    // The photos are kept; the home screen shows it and offers to try again.
  }
}
