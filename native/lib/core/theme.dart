import 'package:flutter/material.dart';

import 'strings.dart';

/// Colors and decorations mirrored exactly from the web version
/// (src/app/globals.css: --gold, --gold-2, --line, .panel, .btn-*).
abstract final class GameColors {
  static const bg = Color(0xFF120A06);
  static const gold = Color(0xFFECBF62);
  static const gold2 = Color(0xFFB8913A);
  static const line = Color(0x4DECBF62); // rgba(236,191,98,.30)
  static const panel = Color(0xE63E2414); // legacy flat panel tone
  static const textMain = Color(0xFFF4EFE0);
  static const danger = Color(0xFFE5484D);
  static const onlineGreen = Color(0xFF4ADE80);

  // web button gradients (.btn-gold / .btn-green / .btn-red / .btn-ghost)
  static const goldBtn1 = Color(0xFFF7D27C);
  static const goldBtn2 = Color(0xFFC08A2E);
  static const goldBtnEdge = Color(0xFF7A4F12);
  static const onGold = Color(0xFF2A1500);
  static const greenBtn1 = Color(0xFF2F8F84);
  static const greenBtn2 = Color(0xFF185A52);
  static const greenBtnEdge = Color(0xFF0C302B);
  static const redBtn1 = Color(0xFFD9534F);
  static const redBtn2 = Color(0xFFA12A27);
  static const redBtnEdge = Color(0xFF5E1614);
  static const ghostBg = Color(0xC722130A); // rgba(34,19,10,.78)

  // web play buttons (.btn-play-online / .btn-play-offline)
  static const playOnline1 = Color(0xFFA42A3D);
  static const playOnline2 = Color(0xFF4A0E1A);
  static const playOffline1 = Color(0xFF1B7A60);
  static const playOffline2 = Color(0xFF08352A);
  static const playEdge = Color(0xFF2E1A07);
  static const playText = Color(0xFFFFF3CF);

  // misc web accents
  static const success = Color(0xFF7BE0A8);
  static const successDeep = Color(0xFF1B5E3F);
  static const errText = Color(0xFFFF8F86);
  static const errDeep = Color(0xFF7A1F1F);
  static const aiGreen = Color(0xFF9FE0BD);
  static const aiBg = Color(0xFF1D2F27);
  static const linkBlue = Color(0xFF7CC4FF);
  static const epicPurple = Color(0xFFD7C0FF);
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
    // Explicit text colors: colorless Texts must render warm-white.
    // (Root-causing the red-label bug: with no textTheme and no color in
    // the app-wide DefaultTextStyle, every Text without an explicit
    // color rendered RED on device.)
    textTheme: Typography.material2021()
        .englishLike2021
        .apply(
          bodyColor: GameColors.textMain,
          displayColor: GameColors.textMain,
          fontFamily: 'Vazirmatn',
        ),
    useMaterial3: true,
    // Web screens fade/slide in (.anim-fade/.anim-up), never the stock
    // Android slide — fade-up also avoids full-screen raster churn
    // over the photo backdrop during route changes.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
  );
}

/// Web `.panel`: linear-gradient(180deg, rgba(62,36,20,.94), rgba(26,14,8,.97)),
/// 1px line border, radius 18, shadow 0 10px 30px rgba(0,0,0,.45).
BoxDecoration panelDecoration({bool highlighted = false}) {
  return BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xF03E2414), Color(0xF71A0E08)],
    ),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(
      color: highlighted ? GameColors.gold : GameColors.line,
      width: highlighted ? 2 : 1,
    ),
    boxShadow: const [
      BoxShadow(color: Color(0x73000000), blurRadius: 22, offset: Offset(0, 10)),
    ],
  );
}

/// Persian digits with thousands separators (mirrors web `n()` helper).
String faNum(num value) {
  if (!AppLang.isFa) {
    final neg = value < 0;
    final raw = value.abs().toInt().toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && (raw.length - i) % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    return neg ? '-$buf' : '$buf';
  }
  final neg = value < 0;
  final raw = value.abs().toInt().toString();
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) buf.write('٬');
    buf.write(raw[i]);
  }
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  final body = buf.toString().split('').map((ch) {
    final code = ch.codeUnitAt(0);
    if (code >= 48 && code <= 57) return digits[code - 48];
    return ch;
  }).join();
  return neg ? '−$body' : body;
}

/// `faNum` keeping LTR sign/plus placement for values like net coins.
String faSigned(num value) => value > 0 ? '+${faNum(value)}' : faNum(value);

// ---------------------------------------------------------------------------
// Persian (Jalali) date formatting — mirrors web `date()` helper
// (Intl.DateTimeFormat fa-IR, Asia/Tehran, medium date + short time).
// ---------------------------------------------------------------------------

const _faMonths = [
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
  'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
];

bool _isJalaliLeap(int jy) {
  // 33-year cycle rule; exact for the foreseeable range around 1400 SH.
  const leaps = {1, 5, 9, 13, 17, 22, 26, 30};
  return leaps.contains(((jy % 33) + 33) % 33);
}

/// Converts a Gregorian [DateTime] instant to Jalali (jy, jm, jd) fields
/// in Asia/Tehran time (UTC+3:30, no DST since 2023).
({int y, int m, int d}) _toJalali(DateTime instantUtc) {
  final t = instantUtc.toUtc().add(const Duration(hours: 3, minutes: 30));
  final anchor = DateTime.utc(2021, 3, 21); // 1400-01-01
  final day = DateTime.utc(t.year, t.month, t.day);
  var rem = day.difference(anchor).inDays;
  var jy = 1400;
  while (rem < 0) {
    jy--;
    rem += _isJalaliLeap(jy) ? 366 : 365;
  }
  while (true) {
    final len = _isJalaliLeap(jy) ? 366 : 365;
    if (rem < len) break;
    rem -= len;
    jy++;
  }
  const monthLens = [31, 31, 31, 31, 31, 31, 30, 30, 30, 30, 30, 29];
  var jm = 1;
  while (true) {
    var len = monthLens[jm - 1];
    if (jm == 12 && _isJalaliLeap(jy)) len = 30;
    if (rem < len) break;
    rem -= len;
    jm++;
  }
  return (y: jy, m: jm, d: rem + 1);
}

/// Full fa-IR date+time like «۲۱ آذر ۱۴۰۵، ۱۹:۰۸» (Tehran).
String faDateTime(DateTime instant) {
  final t = instant.toUtc().add(const Duration(hours: 3, minutes: 30));
  if (!AppLang.isFa) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${months[t.month - 1]} ${t.day}, ${t.year}, $hh:$mm';
  }
  final j = _toJalali(instant);
  final hh = faNum(t.hour);
  final mm = t.minute.toString().padLeft(2, '0');
  final mmFa = mm.split('').map((c) {
    final code = c.codeUnitAt(0);
    const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    return (code >= 48 && code <= 57) ? digits[code - 48] : c;
  }).join();
  return '${faNum(j.d)} ${_faMonths[j.m - 1]} ${faNum(j.y)}، $hh:$mmFa';
}

/// Parses an ISO/server timestamp into a [DateTime] (null on failure).
DateTime? parseServerDate(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  if (iso.contains('T')) {
    final d = DateTime.tryParse(iso);
    if (d != null) return d.toUtc();
  }
  final ms = int.tryParse(iso);
  if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return null;
}
