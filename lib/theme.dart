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

ThemeData appTheme([Brightness brightness = Brightness.light]) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? const Color(0xFF101A24) : Colors.white;
  final text = dark ? const Color(0xFFE8EEF4) : AppColors.ink;
  final line = dark ? const Color(0xFF2C3B4A) : AppColors.line;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.teal,
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xFF4FD1D9) : AppColors.teal,
        onPrimary: dark ? const Color(0xFF00363B) : Colors.white,
        primaryContainer: dark ? const Color(0xFF143A40) : AppColors.tealSoft,
        onPrimaryContainer: dark ? const Color(0xFFB8EEF2) : AppColors.tealDark,
        surface: surface,
        onSurface: text,
        outlineVariant: line,
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: text,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface),
    dialogTheme: DialogThemeData(backgroundColor: surface),
    dividerTheme: DividerThemeData(color: line),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: scheme.primaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: border(line),
      enabledBorder: border(line),
      focusedBorder: border(scheme.primary),
    ),
  );
}

/// The CareTick logo: a smart camera lens with a spark.
/// Keep it the same as logo.svg and the Android icon.
/// The logo drawn straight onto a canvas, for the PDF.
void paintLogo(Canvas canvas, Size size) => _LogoPainter().paint(canvas, size);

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
      _gradient(
        const Rect.fromLTWH(37, 43, 30, 30),
        const Color(0xFF5EEAD4),
        const Color(0xFF38BDF8),
      ),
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
