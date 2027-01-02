import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  /// Calls [onSpeech] once if the user starts talking over the reading.
  Future<void> watch(void Function() onSpeech);

  Future<void> unwatch();

  /// The voices on this phone for one language.
  Future<List<VoiceChoice>> voices(bool tamil);

  /// Keeps this voice for the language from now on.
  Future<void> choose(bool tamil, String name);
}

typedef VoiceChoice = ({String name, bool online});

String _code(bool tamil) => tamil ? 'ta-IN' : 'en-US';

/// Google's American women's voices, best first.
const _women = ['en-us-x-sfg', 'en-us-x-tpf', 'en-us-x-tpc'];

/// The voice used until the user picks one: one kept on the phone, and for
/// English a woman's.
String? defaultVoice(List<VoiceChoice> voices, bool tamil) {
  if (voices.isEmpty) return null;
  int rank(VoiceChoice v) {
    final woman = tamil
        ? 0
        : _women.indexWhere((w) => v.name.toLowerCase().startsWith(w));
    // A stored voice starts at once; an online one keeps the user waiting.
    return (v.online ? 100 : 0) + (woman < 0 ? 10 : woman);
  }

  return ([...voices]..sort((a, b) => rank(a).compareTo(rank(b)))).first.name;
}

/// An answer in sentences, so that reading starts without waiting for all of it.
List<String> sentences(String text) => [
  for (final part in text.split(RegExp(r'(?<=[.!?।])\s+')))
    if (part.trim().isNotEmpty) part.trim(),
];

/// How loud a piece of 16-bit sound is, in decibels below full.
double loudness(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var sum = 0.0;
  final count = bytes.length ~/ 2;
  for (var i = 0; i < count; i++) {
    final value = data.getInt16(i * 2, Endian.little) / 32768;
    sum += value * value;
  }
  return count == 0 || sum == 0 ? -120 : 10 * log(sum / count) / ln10;
}

/// Decides whether someone is talking over the reading. The first moment of
/// reading shows how much of it the microphone still hears; only something
/// clearly louder, for a little while, counts.
class TalkOver {
  static const _learning = Duration(milliseconds: 900);
  static const _needed = Duration(milliseconds: 250);

  var _heard = Duration.zero;
  var _loud = Duration.zero;
  var _echo = -120.0;

  bool hear(double decibels, Duration length) {
    _heard += length;
    if (_heard <= _learning) {
      _echo = max(_echo, decibels);
      return false;
    }
    _loud = decibels > max(_echo + 8, -30) ? _loud + length : Duration.zero;
    return _loud >= _needed;
  }
}

class DeviceVoice implements Voice {
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  Completer<String>? _heard;
  String _words = '';
  bool _ready = false;
  Future<void>? _prepared;
  final _voices = <bool, List<Map<String, String>>>{};

  /// Goes up on every stop, so an old reading does not carry on.
  var _reading = 0;

  /// The language and voice the engine is set to, so it is not set again.
  String _set = '';
  Future<void>? _watching;

  /// True while sound is coming out of the speaker.
  var _sounding = false;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _mic;

  /// Gets the voice ready early, so that reading starts at once.
  Future<void> _prepare() => _prepared ??= () async {
    try {
      _tts.setStartHandler(() => _sounding = true);
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(0.5);
      final all = await _tts.getVoices as List;
      for (final tamil in [true, false]) {
        final locale = _code(tamil).toLowerCase();
        _voices[tamil] = [
          for (final voice in all.cast<Map>())
            if ('${voice['locale']}'.toLowerCase().replaceAll('_', '-') ==
                    locale &&
                !'${voice['features']}'.contains('notInstalled'))
              {for (final e in voice.entries) '${e.key}': '${e.value}'},
        ];
      }
    } catch (_) {
      // The phone's usual voice is used.
    }
  }();

  @override
  Future<List<VoiceChoice>> voices(bool tamil) async {
    await _prepare();
    return [
      for (final v in _voices[tamil] ?? const <Map<String, String>>[])
        (name: v['name'] ?? '', online: v['network_required'] == '1'),
    ];
  }

  @override
  Future<void> choose(bool tamil, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('voice_${_code(tamil)}', name);
  }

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
    // While they speak, the voice for the answer is made ready.
    unawaited(_prepare());
    if (!_ready) {
      _ready = await _speech.initialize(
        onError: (error) {
          final code = error.errorMsg;
          // Hearing nothing is not a fault; anything else is worth showing.
          if (code.contains('language')) {
            problem = 'This phone cannot listen in this language yet.';
          } else if (code.contains('permission')) {
            problem = 'Allow the microphone for CareTick, then tap to talk.';
          } else if (code.contains('network')) {
            problem = 'Listening needs the internet. Please check it.';
          }
          _done();
        },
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
        // Once they are talking, a short silence means they have finished.
        if (_words.isNotEmpty && !result.finalResult) {
          _speech.changePauseFor(const Duration(milliseconds: 900));
        }
        if (result.finalResult) _done();
      },
      listenOptions: SpeechListenOptions(
        localeId: tamil ? 'ta_IN' : 'en_IN',
        listenFor: const Duration(seconds: 30),
        // Counted from the moment the mic opens, so leave time to start.
        pauseFor: const Duration(seconds: 6),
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
    final reading = ++_reading;
    final tamil = RegExp(r'[\u0B80-\u0BFF]').hasMatch(text);
    problem = null;
    await _prepare();
    final language = _code(tamil);
    final prefs = await SharedPreferences.getInstance();
    final available = await voices(tamil);
    final saved = prefs.getString('voice_$language');
    final name = available.any((v) => v.name == saved)
        ? saved
        : defaultVoice(available, tamil);
    // Changing the voice takes time, so it is done only when it differs.
    if (_set != '$language $name') {
      if (await _tts.isLanguageAvailable(language) != true) {
        problem =
            'This phone has no ${tamil ? 'Tamil' : 'English'} voice. Add it in '
            'the phone settings under Text-to-speech.';
        return;
      }
      await _tts.setLanguage(language);
      if (name != null) {
        await _tts.setVoice({'name': name, 'locale': language});
      }
      _set = '$language $name';
    }
    for (final sentence in sentences(text)) {
      if (reading != _reading) break;
      await _tts.speak(sentence);
    }
    _sounding = false;
  }

  @override
  Future<void> watch(void Function() onSpeech) => _watching = _watch(onSpeech);

  Future<void> _watch(void Function() onSpeech) async {
    await _stopMic();
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) return;
      final sound = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          androidConfig: AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceCommunication,
          ),
          // The recorder must not pause the reading it is listening over.
          audioInterruption: AudioInterruptionMode.none,
        ),
      );
      final over = TalkOver();
      var called = false;
      _mic = sound.listen((bytes) {
        if (called || !_sounding) return;
        final length = Duration(microseconds: bytes.length * 1000000 ~/ 32000);
        if (over.hear(loudness(bytes), length)) {
          called = true;
          onSpeech();
        }
      });
    } catch (_) {
      // Tapping still interrupts.
    }
  }

  @override
  Future<void> unwatch() async {
    // The microphone may still be starting.
    await _watching;
    _watching = null;
    await _stopMic();
  }

  Future<void> _stopMic() async {
    final mic = _mic;
    _mic = null;
    if (mic == null) return;
    try {
      await mic.cancel();
      await _recorder?.stop();
    } catch (_) {
      // Already stopped.
    }
  }

  @override
  Future<void> stop() async {
    _reading++;
    _sounding = false;
    _words = '';
    _done();
    await unwatch();
    await _speech.cancel();
    await _tts.stop();
  }
}
