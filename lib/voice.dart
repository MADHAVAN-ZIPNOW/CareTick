import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Listening and speaking. The phone does both itself, which is quick and free.
abstract class Voice {
  /// Returns what was said, or '' if nothing was heard or the mic is not
  /// allowed (then [problem] says why).
  Future<String> listen({
    required bool tamil,
    required void Function(String words) onWords,
  });

  /// Stops listening but keeps the words heard so far.
  Future<void> finish();

  /// Completes when the text has been read out.
  Future<void> speak(String text);

  Future<void> stop();

  String? get problem;

  /// How loud the microphone is right now, from 0 to 1.
  double get level;
}

class DeviceVoice implements Voice {
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  Completer<String>? _heard;
  String _words = '';
  bool _ready = false;

  @override
  String? problem;

  @override
  double level = 0;

  void _done() {
    level = 0;
    final heard = _heard;
    if (heard != null && !heard.isCompleted) heard.complete(_words);
  }

  @override
  Future<String> listen({
    required bool tamil,
    required void Function(String words) onWords,
  }) async {
    problem = null;
    _words = '';
    if (!_ready) {
      _ready = await _speech.initialize(
        onError: (_) => _done(),
        // The last words can arrive a moment after "done".
        onStatus: (status) {
          if (status == 'done') {
            Future.delayed(const Duration(milliseconds: 400), _done);
          }
        },
      );
    }
    if (!_ready) {
      problem = 'Allow the microphone for CareTick, then tap to talk.';
      return '';
    }
    final heard = _heard = Completer<String>();
    await _speech.listen(
      // Android reports roughly -2 (quiet) to 10 (loud).
      onSoundLevelChange: (value) => level = ((value + 2) / 12).clamp(0, 1),
      onResult: (result) {
        _words = result.recognizedWords;
        onWords(_words);
        if (result.finalResult) _done();
      },
      listenOptions: SpeechListenOptions(
        localeId: tamil ? 'ta_IN' : 'en_IN',
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 1),
        partialResults: true,
      ),
    );
    // Never wait for ever, whatever the phone's recogniser does.
    return heard.future.timeout(
      const Duration(seconds: 35),
      onTimeout: () => _words,
    );
  }

  @override
  Future<void> finish() async {
    await _speech.stop();
    Future.delayed(const Duration(milliseconds: 400), _done);
  }

  @override
  Future<void> speak(String text) async {
    final tamil = RegExp(r'[\u0B80-\u0BFF]').hasMatch(text);
    await _tts.awaitSpeakCompletion(true);
    await _tts.setLanguage(tamil ? 'ta-IN' : 'en-US');
    await _tts.setSpeechRate(0.5);
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    _words = '';
    _done();
    await _speech.cancel();
    await _tts.stop();
  }
}
