import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

enum OrbPhase { idle, listening, thinking, speaking }

/// The live-voice "sand orb" of the Neravai app: a cloud of teal grains that
/// drift around a ball. It breathes when idle, swells with the loudness of the
/// voice while listening, draws together while thinking and waves while it
/// speaks.
class SandOrb extends StatefulWidget {
  const SandOrb({super.key, required this.phase, required this.level});

  final OrbPhase phase;

  /// How loud the microphone is right now, from 0 to 1.
  final double Function() level;

  @override
  State<SandOrb> createState() => _SandOrbState();
}

class _SandOrbState extends State<SandOrb> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _cloud = _Cloud();
  var _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((now) {
      final dt = min(0.05, (now - _last).inMicroseconds / 1e6);
      _last = now;
      _cloud.step(dt, widget.phase, widget.level());
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _cloud.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: CustomPaint(painter: _SandPainter(_cloud)),
  );
}

/// Where every grain is. It tells the painter after each step.
class _Cloud extends ChangeNotifier {
  _Cloud() {
    final random = Random(1234567); // the same cloud every time
    for (var i = 0; i < count; i++) {
      // A full ball: most grains near the surface, some deeper.
      final u = random.nextDouble() * 2 - 1;
      final a = random.nextDouble() * pi * 2;
      final s = sqrt(1 - u * u);
      final r = 0.62 + 0.38 * pow(random.nextDouble(), 1 / 3);
      start.setAll(i * 3, [s * cos(a) * r, u * r, s * sin(a) * r]);
      // Its own axis and speed to flow around.
      final bu = random.nextDouble() * 2 - 1;
      final ba = random.nextDouble() * pi * 2;
      final bs = sqrt(1 - bu * bu);
      axis.setAll(i * 3, [bs * cos(ba), bu, bs * sin(ba)]);
      speed[i] =
          (0.22 + random.nextDouble() * 0.45) * (random.nextBool() ? 1 : -1);
      offset[i] = random.nextDouble() * 6.28;
    }
  }

  static const count = 2000;
  static const _tilt = 0.38;

  final start = Float32List(count * 3);
  final axis = Float32List(count * 3);
  final speed = Float32List(count);
  final offset = Float32List(count);

  /// x, y in units of the ball's radius, and depth (-1 far, 1 near).
  final now = Float32List(count * 3);

  double _time = 0;
  double _level = 0;
  double _swell = 0;
  double _turn = 0;

  void step(double dt, OrbPhase phase, double loudness) {
    _time += dt;
    final raw = switch (phase) {
      OrbPhase.listening => loudness.clamp(0.0, 1.0),
      // A gentle wave while it talks.
      OrbPhase.speaking => max(
        0.0,
        0.32 + 0.26 * (sin(_time * 5.3) + 0.5 * sin(_time * 8.7)) / 1.5,
      ),
      _ => 0.0,
    };
    _level += (raw - _level) * min(1.0, dt * 4);
    final flow = switch (phase) {
      OrbPhase.thinking => 0.6,
      OrbPhase.listening => 0.16 + _level * 0.3,
      OrbPhase.speaking => 0.45,
      OrbPhase.idle => 0.2,
    };
    // Added up, so a change of speed never makes the grains jump.
    _turn += dt * flow;
    final target = switch (phase) {
      OrbPhase.thinking => 0.1 + 0.06 * sin(_time * 3),
      OrbPhase.idle => 0.04,
      _ => _level,
    };
    _swell += (target - _swell) * min(1.0, dt * 3);
    final squeeze = phase == OrbPhase.thinking ? 0.84 : 1.0;
    final cosT = cos(_tilt), sinT = sin(_tilt);

    for (var i = 0; i < count; i++) {
      final j = i * 3;
      final th = _turn * speed[i] + offset[i];
      final c = cos(th), s = sin(th);
      final x = start[j], y = start[j + 1], z = start[j + 2];
      final kx = axis[j], ky = axis[j + 1], kz = axis[j + 2];
      final dot = (kx * x + ky * y + kz * z) * (1 - c);
      var rx = x * c + (ky * z - kz * y) * s + kx * dot;
      var ry = y * c + (kz * x - kx * z) * s + ky * dot;
      var rz = z * c + (kx * y - ky * x) * s + kz * dot;
      final swell =
          squeeze *
          (1 +
              _swell * 0.16 * sin(_time * (0.7 + 0.9 * _swell) + offset[i]) +
              (phase == OrbPhase.speaking
                  ? 0.08 * sin(_time * 3.5 + ry * 5)
                  : 0) +
              0.025 * sin(_time * 0.6 + offset[i]));
      rx *= swell;
      ry *= swell;
      rz *= swell;
      now[j] = rx;
      now[j + 1] = ry * cosT - rz * sinT;
      now[j + 2] = rz * cosT + ry * sinT;
    }
    notifyListeners();
  }
}

class _SandPainter extends CustomPainter {
  _SandPainter(this.cloud) : super(repaint: cloud);

  final _Cloud cloud;

  static const _colours = [
    Color(0xFF20808D),
    Color(0xFF20808D),
    Color(0xFF1FB8CD),
    Color(0xFF8FDDE7),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final centre = size.center(Offset.zero);
    final radius = side * 0.4;
    final k = side / 360;
    // A button-sized cloud shows fewer, finer grains.
    final small = side < 120;
    // Far grains are faint and small, near grains solid: one draw call per
    // colour and depth keeps it smooth on a phone.
    final groups = List.generate(_colours.length * 3, (_) => <Offset>[]);
    for (var i = 0; i < _Cloud.count; i += small ? 5 : 1) {
      final depth = cloud.now[i * 3 + 2];
      final band = depth < 0 ? 0 : (depth < 0.5 ? 1 : 2);
      groups[(i % _colours.length) * 3 + band].add(
        centre +
            Offset(cloud.now[i * 3], cloud.now[i * 3 + 1]) * radius.toDouble(),
      );
    }
    for (var g = 0; g < groups.length; g++) {
      final band = g % 3;
      canvas.drawPoints(
        PointMode.points,
        groups[g],
        Paint()
          ..color = _colours[g ~/ 3].withValues(alpha: [0.45, 0.75, 1.0][band])
          ..strokeWidth = [1.8, 2.5, 3.2][band] * (small ? 0.6 : max(k, 0.7))
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_SandPainter old) => old.cloud != cloud;
}
