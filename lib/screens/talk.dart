import 'dart:math';

import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../voice.dart';

enum TalkState { idle, listening, thinking, speaking }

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

class _TalkScreenState extends State<TalkScreen>
    with SingleTickerProviderStateMixin {
  late final Voice _voice = widget.voice ?? DeviceVoice();
  late final SheetApi _api = widget.api ?? SheetApi(widget.store);
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  TalkState _state = TalkState.idle;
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
    _wave.dispose();
    super.dispose();
  }

  void _show(TalkState state) => setState(() => _state = state);

  Future<void> _talk() async {
    final turn = ++_turn;
    bool old() => !mounted || turn != _turn;
    try {
      while (!old()) {
        setState(() {
          _state = TalkState.listening;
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
          setState(() {
            _state = TalkState.idle;
            _reply = _voice.problem ?? '';
          });
          return;
        }
        _show(TalkState.thinking);
        final answer = await _api.ask(words.trim(), widget.store.chat);
        await widget.store.addChat(ChatTurn(words.trim(), answer));
        if (old()) return;
        setState(() {
          _state = TalkState.speaking;
          _reply = answer;
        });
        await _voice.speak(answer);
      }
    } on SheetException catch (e) {
      if (old()) return;
      setState(() {
        _state = TalkState.idle;
        _reply = e.message;
      });
    } catch (_) {
      if (old()) return;
      setState(() {
        _state = TalkState.idle;
        _reply = 'Voice is not working on this phone. Type your question.';
      });
    }
  }

  Future<void> _tap() async {
    switch (_state) {
      case TalkState.idle:
        await _talk();
      case TalkState.listening:
        await _voice.finish();
      case TalkState.thinking:
        _turn++;
        _show(TalkState.idle);
        await _voice.stop();
      case TalkState.speaking:
        _turn++;
        await _voice.stop();
        await _talk();
    }
  }

  Future<void> _language(bool tamil) async {
    _turn++;
    await _voice.stop();
    await widget.store.setTamil(tamil);
    if (mounted) await _talk();
  }

  String get _caption {
    final ta = widget.store.tamil;
    return switch (_state) {
      TalkState.idle => ta ? 'பேச தட்டவும்' : 'Tap to talk',
      TalkState.listening => ta ? 'கேட்கிறேன்…' : 'Listening…',
      TalkState.thinking => ta ? 'யோசிக்கிறேன்…' : 'Thinking…',
      TalkState.speaking => ta ? 'நிறுத்த தட்டவும்' : 'Tap to interrupt',
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Hi ${widget.store.firstName}')),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('English')),
                ButtonSegment(value: true, label: Text('தமிழ்')),
              ],
              selected: {widget.store.tamil},
              onSelectionChanged: (s) => _language(s.first),
            ),
            Expanded(
              flex: 3,
              child: Center(
                child: Semantics(
                  button: true,
                  label: _caption,
                  child: GestureDetector(
                    key: const Key('orb'),
                    onTap: _tap,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: CustomPaint(painter: _Orb(_wave, _state)),
                    ),
                  ),
                ),
              ),
            ),
            Text(
              _caption,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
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
          ],
        ),
      ),
    ),
  );
}

/// The circle: breathes when idle, ripples when listening or speaking and
/// has a turning arc while thinking.
class _Orb extends CustomPainter {
  _Orb(this.wave, this.state) : super(repaint: wave);

  final Animation<double> wave;
  final TalkState state;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final full = size.shortestSide / 2;
    final t = wave.value;
    final color = switch (state) {
      TalkState.idle => AppColors.grey,
      TalkState.listening => AppColors.teal,
      TalkState.thinking => AppColors.amber,
      TalkState.speaking => AppColors.blue,
    };
    final live = state == TalkState.listening || state == TalkState.speaking;
    if (live) {
      for (var i = 0; i < 3; i++) {
        final p = (t + i / 3) % 1;
        canvas.drawCircle(
          centre,
          full * (0.55 + 0.45 * p),
          Paint()..color = color.withValues(alpha: 0.3 * (1 - p)),
        );
      }
    }
    final beat = sin(2 * pi * t * (state == TalkState.speaking ? 4 : 1));
    final radius = full * (0.55 + beat * (live ? 0.05 : 0.02));
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: [Color.lerp(color, Colors.white, 0.55)!, color],
        ).createShader(Rect.fromCircle(center: centre, radius: radius)),
    );
    if (state == TalkState.thinking) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: full * 0.7),
        2 * pi * t * 2,
        pi / 2,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_Orb old) => old.state != state;
}
