import 'package:flutter/material.dart';

/// Colors and decorations mirrored from the web version
/// (src/app/globals.css: --gold, --panel, felt greens).
abstract final class GameColors {
  static const bg = Color(0xFF120A06);
  static const gold = Color(0xFFECBF62);
  static const gold2 = Color(0xFFB8913A);
  static const line = Color(0x4DECBF62); // rgba(236,191,98,.30)
  static const panel = Color(0xE63E2414); // rgba(62,36,20,.90)
  static const textMain = Color(0xFFF4EFE0);
  static const danger = Color(0xFFE5484D);
  static const onlineGreen = Color(0xFF4ADE80);
}

ThemeData buildGameTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: GameColors.gold,
    brightness: Brightness.dark,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: GameColors.bg,
    fontFamily: 'Vazirmatn',
    useMaterial3: true,
  );
}

BoxDecoration panelDecoration({bool highlighted = false}) {
  return BoxDecoration(
    color: GameColors.panel,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(
      color: highlighted ? GameColors.gold : GameColors.line,
      width: highlighted ? 2 : 1,
    ),
    boxShadow: const [
      BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6)),
    ],
  );
}

BoxDecoration goldButtonDecoration({required List<Color> gradient}) {
  return BoxDecoration(
    gradient: LinearGradient(
      colors: gradient,
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    ),
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: GameColors.gold, width: 2),
    boxShadow: const [
      BoxShadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 4)),
    ],
  );
}

/// Persian digits with thousands separators (mirrors web `n()` helper).
String faNum(num value) {
  final raw = value.toInt().toString();
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) buf.write('٬');
    buf.write(raw[i]);
  }
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  return buf.toString().split('').map((ch) {
    final code = ch.codeUnitAt(0);
    if (code >= 48 && code <= 57) return digits[code - 48];
    return ch;
  }).join();
}
