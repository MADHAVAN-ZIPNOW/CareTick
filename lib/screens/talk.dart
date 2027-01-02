import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../voice.dart';
import 'sand_orb.dart';

/// Live talk: it listens, answers aloud and listens again. Tap the circle to
/// stop or to interrupt.
class TalkScreen extends StatefulWidget {
  const TalkScreen({super.key, required this.store, this.voice, this.api});

  final Store store;
  final Voice? voice;
  final SheetApi? api;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  late final Voice _voice = widget.voice ?? DeviceVoice();
  late final SheetApi _api = widget.api ?? SheetApi(widget.store);
  OrbPhase _state = OrbPhase.idle;
  String _heard = '';
  String _reply = '';

  /// Goes up on every interruption, so an old turn stops where it is.
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _talk());
  }

  @override
  void dispose() {
    _turn++;
    _voice.stop();
    super.dispose();
  }

  void _show(OrbPhase state) => setState(() => _state = state);

  Future<void> _talk() async {
    final turn = ++_turn;
    bool old() => !mounted || turn != _turn;
    var quiet = 0;
    try {
      while (!old()) {
        setState(() {
          _state = OrbPhase.listening;
          _heard = '';
        });
        final words = await _voice.listen(
          tamil: widget.store.tamil,
          onWords: (w) {
            if (!old()) setState(() => _heard = w);
          },
        );
        if (old()) return;
        if (words.trim().isEmpty) {
          // A few quiet moments are fine: it keeps listening without a tap.
          if (_voice.problem == null && ++quiet < 4) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            continue;
          }
          setState(() {
            _state = OrbPhase.idle;
            _reply =
                _voice.problem ??
                (widget.store.tamil
                    ? 'எதுவும் கேட்கவில்லை. தட்டி பேசுங்கள்.'
                    : 'I did not hear you. Tap the cloud and speak.');
          });
          return;
        }
        quiet = 0;
        _show(OrbPhase.thinking);
        final answer = await _api.ask(words.trim(), widget.store.chat);
        await widget.store.addChat(ChatTurn(words.trim(), answer));
        // Listen next in whatever language the answer came in, so saying
        // "talk in Tamil" is all it takes.
        await widget.store.setTamil(
          RegExp(r'[\u0B80-\u0BFF]').hasMatch(answer),
        );
        if (old()) return;
        setState(() {
          _state = OrbPhase.speaking;
          _reply = answer;
        });
        var talkedOver = false;
        // The microphone starts alongside, so the answer is not kept waiting.
        final watching = _voice.watch(() {
          talkedOver = true;
          _voice.stop();
        });
        await _voice.speak(answer);
        await watching;
        await _voice.unwatch();
        if (talkedOver && !old()) await _goAhead();
        // No voice on this phone: stop and say why, with the answer.
        if (!old() && _voice.problem != null) {
          setState(() {
            _state = OrbPhase.idle;
            _reply = '$answer\n\n${_voice.problem}';
          });
          return;
        }
      }
    } on SheetException catch (e) {
      if (old()) return;
      setState(() {
        _state = OrbPhase.idle;
        _reply = e.message;
      });
    } catch (_) {
      if (old()) return;
      setState(() {
        _state = OrbPhase.idle;
        _reply = 'Voice is not working on this phone. Type your question.';
      });
    }
  }

  Future<void> _goAhead() =>
      _voice.speak(widget.store.tamil ? 'சொல்லுங்க.' : 'Go ahead.');

  /// Picks the language to listen in and the voice to answer with.
  Future<void> _settings() async {
    _turn++;
    _show(OrbPhase.idle);
    await _voice.stop();
    if (!mounted) return;
    var tamil = widget.store.tamil;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('English')),
                    ButtonSegment(value: true, label: Text('தமிழ்')),
                  ],
                  selected: {tamil},
                  onSelectionChanged: (choice) async {
                    update(() => tamil = choice.first);
                    await widget.store.setTamil(tamil);
                  },
                ),
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Tap a voice to hear it and keep it.'),
                ),
                Flexible(
                  child: FutureBuilder<List<VoiceChoice>>(
                    key: ValueKey(tamil),
                    future: _voice.voices(tamil),
                    builder: (context, found) => ListView(
                      shrinkWrap: true,
                      children: [
                        for (final (i, v) in (found.data ?? const []).indexed)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.record_voice_over),
                            title: Text('Voice ${i + 1}'),
                            subtitle: Text(
                              '${v.online ? 'Online' : 'On phone'} · ${v.name}',
                            ),
                            onTap: () async {
                              await _voice.stop();
                              await _voice.choose(tamil, v.name);
                              await _voice.speak(
                                tamil
                                    ? 'வணக்கம், நான் உங்களுக்கு உதவுகிறேன்.'
                                    : 'Hi there, I am happy to help you.',
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _voice.stop();
  }

  Future<void> _tap() async {
    switch (_state) {
      case OrbPhase.idle:
        await _talk();
      case OrbPhase.listening:
        await _voice.finish();
      case OrbPhase.thinking:
        _turn++;
        _show(OrbPhase.idle);
        await _voice.stop();
      case OrbPhase.speaking:
        _turn++;
        await _voice.stop();
        await _goAhead();
        if (mounted) await _talk();
    }
  }

  String get _caption {
    final ta = widget.store.tamil;
    return switch (_state) {
      OrbPhase.idle => ta ? 'பேச தட்டவும்' : 'Tap to talk',
      OrbPhase.listening => ta ? 'கேட்கிறேன்…' : 'Listening…',
      OrbPhase.thinking => ta ? 'யோசிக்கிறேன்…' : 'Thinking…',
      OrbPhase.speaking =>
        ta ? 'பேசுங்க அல்லது தட்டவும்' : 'Speak or tap to stop',
    };
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? const [Color(0xFF101A24), Color(0xFF12313A)]
                : const [Colors.white, Color(0xFFE8F4F6)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close),
                    ),
                    Expanded(
                      child: Text(
                        greeting(widget.store.firstName),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton.outlined(
                      tooltip: 'Voice and language',
                      onPressed: _settings,
                      icon: const Icon(Icons.record_voice_over_outlined),
                    ),
                  ],
                ),
                Expanded(
                  flex: 4,
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: _caption,
                      child: GestureDetector(
                        key: const Key('orb'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _tap,
                        child: SandOrb(
                          phase: _state,
                          level: () => _voice.level,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(_caption, style: const TextStyle(fontSize: 20)),
                const Text(
                  'Say "talk in Tamil" or "talk in English" any time',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      if (_heard.isNotEmpty)
                        Text(
                          _heard,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Text(
                          _reply,
                          overflow: TextOverflow.fade,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(140, 44),
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('End'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
