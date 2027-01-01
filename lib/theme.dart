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

/// The CareTick logo: a smart camera lens with a spark.
/// Keep it the same as logo.svg and the Android icon.
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  static Paint _gradient(Rect rect, Color from, Color to) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [from, to],
    ).createShader(rect);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108);
    const tile = Rect.fromLTWH(0, 0, 108, 108);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tile, const Radius.circular(26)),
      _gradient(tile, const Color(0xFF2B2F77), const Color(0xFF5B4BC4)),
    );

    final white = Paint()..color = Colors.white;
    canvas.drawCircle(
      const Offset(52, 58),
      30,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    canvas.drawCircle(
      const Offset(52, 58),
      15,
      _gradient(const Rect.fromLTWH(37, 43, 30, 30), const Color(0xFF5EEAD4),
          const Color(0xFF38BDF8)),
    );
    canvas.drawCircle(const Offset(47, 53), 4.5, white);

    final spark = Path()
      ..moveTo(82, 12)
      ..quadraticBezierTo(84, 24, 96, 26)
      ..quadraticBezierTo(84, 28, 82, 40)
      ..quadraticBezierTo(80, 28, 68, 26)
      ..quadraticBezierTo(80, 24, 82, 12)
      ..close();
    canvas.drawPath(spark, Paint()..color = const Color(0xFFFFD166));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
