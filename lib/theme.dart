import 'package:flutter/material.dart';

class AppColors {
  static const teal = Color(0xFF0E7C86);
  static const tealDark = Color(0xFF0A5C66);
  static const tealSoft = Color(0xFFE6F4F5);
  static const ink = Color(0xFF14283C);
  static const muted = Color(0xFF66788A);
  static const line = Color(0xFFE3EAF0);
  static const green = Color(0xFF2E9E5B);
  static const red = Color(0xFFD93A3A);
  static const blue = Color(0xFF2676D9);
  static const grey = Color(0xFF8795A3);
  static const amber = Color(0xFFC98200);
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.teal).copyWith(
    primary: AppColors.teal,
    surface: Colors.white,
    onSurface: AppColors.ink,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
        textStyle: const TextStyle(
            fontFamily: 'Roboto', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
        side: const BorderSide(color: AppColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: border(AppColors.line),
      enabledBorder: border(AppColors.line),
      focusedBorder: border(AppColors.teal),
    ),
  );
}

/// The CareTick logo: a heart with a tick, inside camera scan corners.
/// Keep it the same as logo.svg and the Android icon.
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108);
    const tile = Rect.fromLTWH(0, 0, 108, 108);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tile, const Radius.circular(26)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14B8A6), Color(0xFF0B4F7A)],
        ).createShader(tile),
    );

    final frame = Path()
      ..moveTo(22, 36)
      ..lineTo(22, 31)
      ..quadraticBezierTo(22, 22, 31, 22)
      ..lineTo(36, 22)
      ..moveTo(72, 22)
      ..lineTo(77, 22)
      ..quadraticBezierTo(86, 22, 86, 31)
      ..lineTo(86, 36)
      ..moveTo(86, 72)
      ..lineTo(86, 77)
      ..quadraticBezierTo(86, 86, 77, 86)
      ..lineTo(72, 86)
      ..moveTo(36, 86)
      ..lineTo(31, 86)
      ..quadraticBezierTo(22, 86, 22, 77)
      ..lineTo(22, 72);
    canvas.drawPath(frame, _stroke(const Color(0xCCFFFFFF), 5));

    final heart = Path()
      ..moveTo(54, 76)
      ..cubicTo(40, 67, 32, 59, 32, 49)
      ..cubicTo(32, 42, 37, 37, 43.5, 37)
      ..cubicTo(48, 37, 52, 39.5, 54, 43.5)
      ..cubicTo(56, 39.5, 60, 37, 64.5, 37)
      ..cubicTo(71, 37, 76, 42, 76, 49)
      ..cubicTo(76, 59, 68, 67, 54, 76)
      ..close();
    canvas.drawPath(heart, Paint()..color = Colors.white);

    canvas.drawPath(
      Path()
        ..moveTo(44, 53)
        ..lineTo(51, 60)
        ..lineTo(65, 47),
      _stroke(AppColors.teal, 5.5),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
