import 'package:flutter/material.dart' hide Card;

import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import 'avatar_widget.dart';
import 'ui_kit.dart';
import '../core/strings.dart';

/// Playing-card and suit widgets ported 1:1 from web ui.tsx (PlayingCard,
/// CardBack, SuitIcon) and globals.css (.pcard/.cardback): serif ranks,
/// red #c3202b / black #111, legal glow, no dimension scaling tricks.

bool isRedSuit(Suit s) => s == Suit.h || s == Suit.d;

Widget suitIcon(Suit suit, double size) {
  return _SuitShape(
      suit, size, isRedSuit(suit) ? Color(0xFFC3202B) : Color(0xFF111111));
}

/// Suit pip (heart/spade/club/diamond). Text glyphs are avoided on
/// purpose: Android renders the ♥/♦/♣ codepoints as multicolor emoji
/// at unpredictable sizes, which destroyed pip placement/size
/// consistency across ranks and screens.
///
/// The artwork is the classic French-deck silhouette set from the
/// public-domain "vector-playing-cards" deck (code.google.com/p/
/// vector-playing-cards, mirrored at github.com/notpeter/
/// Vector-Playing-Cards), extracted as transparent PNGs under
/// assets/suits/ and tinted to [color] here. The hand-drawn
/// _SuitPainter below remains only as a fallback if an asset is
/// missing.
class _SuitShape extends StatelessWidget {
  final Suit suit;
  final double size;
  final Color color;

  const _SuitShape(this.suit, this.size, this.color);

  @override
  Widget build(BuildContext context) {
    final name = switch (suit) {
      Suit.s => 'spades',
      Suit.c => 'clubs',
      Suit.h => 'hearts',
      Suit.d => 'diamonds',
    };
    return SizedBox(
      width: size,
      height: size,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        child: Image.asset(
          'assets/suits/$name.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          cacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) =>
              CustomPaint(painter: _SuitPainter(suit, color)),
        ),
      ),
    );
  }
}

class _SuitPainter extends CustomPainter {
  final Suit suit;
  final Color color;

  const _SuitPainter(this.suit, this.color);

  Path _heartPath(double w, double h) {
    final u = w / 100, v = h / 100;
    final p = Path();
    p.moveTo(50 * u, 88 * v);
    p.cubicTo(22 * u, 64 * v, 7 * u, 46 * v, 7 * u, 29 * v);
    p.cubicTo(7 * u, 13 * v, 19 * u, 5 * v, 31 * u, 5 * v);
    p.cubicTo(38 * u, 5 * v, 45 * u, 12 * v, 50 * u, 22 * v);
    p.cubicTo(55 * u, 12 * v, 62 * u, 5 * v, 69 * u, 5 * v);
    p.cubicTo(81 * u, 5 * v, 93 * u, 13 * v, 93 * u, 29 * v);
    p.cubicTo(93 * u, 46 * v, 78 * u, 64 * v, 50 * u, 88 * v);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final w = size.width, h = size.height;
    final u = w / 100, v = h / 100;
    switch (suit) {
      case Suit.d:
        final p = Path()
          ..moveTo(50 * u, 5 * v)
          ..lineTo(85 * u, 50 * v)
          ..lineTo(50 * u, 95 * v)
          ..lineTo(15 * u, 50 * v)
          ..close();
        canvas.drawPath(p, paint);
      case Suit.h:
        canvas.drawPath(_heartPath(w, h), paint);
      case Suit.s:
        // Proper spade: pointed top, wide shoulders, two lobes
        // with a center notch, flared stem. (The old flipped-
        // heart + trapezoid read as a blob at card sizes.)
        final spade = Path()
          ..moveTo(50 * u, 4 * v)
          ..cubicTo(58 * u, 16 * v, 86 * u, 34 * v, 86 * u, 52 * v)
          ..cubicTo(86 * u, 66 * v, 76 * u, 74 * v, 64 * u, 74 * v)
          ..cubicTo(57 * u, 74 * v, 53 * u, 70 * v, 50 * u, 63 * v)
          ..cubicTo(47 * u, 70 * v, 43 * u, 74 * v, 36 * u, 74 * v)
          ..cubicTo(24 * u, 74 * v, 14 * u, 66 * v, 14 * u, 52 * v)
          ..cubicTo(14 * u, 34 * v, 42 * u, 16 * v, 50 * u, 4 * v)
          ..close();
        canvas.drawPath(spade, paint);
        final stem = Path()
          ..moveTo(44 * u, 68 * v)
          ..cubicTo(42 * u, 79 * v, 36 * u, 89 * v, 30 * u, 96 * v)
          ..lineTo(70 * u, 96 * v)
          ..cubicTo(64 * u, 89 * v, 58 * u, 79 * v, 56 * u, 68 * v)
          ..close();
        canvas.drawPath(stem, paint);
      case Suit.c:
        for (final (cx, cy, r) in [
          (50.0, 30.0, 16.0),
          (31.0, 59.0, 16.0),
          (69.0, 59.0, 16.0),
          (50.0, 57.0, 15.0),
        ]) {
          canvas.drawOval(
              Rect.fromCircle(center: Offset(cx * u, cy * v), radius: r * u),
              paint);
        }
        final stem = Path()
          ..moveTo(44 * u, 60 * v)
          ..lineTo(56 * u, 60 * v)
          ..lineTo(62 * u, 96 * v)
          ..lineTo(38 * u, 96 * v)
          ..close();
        canvas.drawPath(stem, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SuitPainter old) =>
      old.suit != suit || old.color != color;
}

/// Trump tile icon in the top bar (SuitIcon 26; '?' when none).
Widget trumpTileIcon(Suit? trump, [BuildContext? context]) {
  if (trump == null) {
    return Text(s('ui_qmark'),
        style: TextStyle(
            fontSize: context == null
                ? 22
                : (MediaQuery.sizeOf(context).width * 0.056)
                    .clamp(18.0, 22.0),
            fontWeight: FontWeight.w800,
            color: Color(0xFF111111)));
  }
  return suitIcon(trump, 26);
}

/// Card back (web CardBack): layered gradient bg, 2px white inset ring,
/// accent inner border (inset 5%, or 8% royal), spade mask center.
class CardBack extends StatelessWidget {
  final double w;
  final String backId;

  CardBack({super.key, required this.w, required this.backId});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final item = shopItemById[backId];
    final c1 = parseHex(item?.color1 ?? '#0f4c3a');
    final c2 = parseHex(item?.color2 ?? '#062a20');
    final acc = parseHex(item?.accent ?? '#e8c767');
    final h = w * 1.42;
    // Designed artwork per card theme (assets/cardbacks/<id>.webp);
    // the vector design remains as fallback for unknown themes.
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight, // 145deg
          colors: [c1, c2],
        ),
        boxShadow: [
          BoxShadow(
              color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 2)),
          BoxShadow(
              color: Colors.white.withAlpha(217),
              blurRadius: 0,
              spreadRadius: -0.5),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        // Plain default deck for new players: simple vector back
        // with no artwork until a card theme is bought/equipped.
        child: backId == 'cb_classic'
            ? _vectorBack(acc)
            : Image.asset(
                'assets/cardbacks/$backId.webp',
                width: w,
                height: h,
                fit: BoxFit.cover,
                cacheWidth: (w * MediaQuery.of(context).devicePixelRatio).round(),
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => _vectorBack(acc),
              ),
      ),
    );
  }

  Widget _vectorBack(Color acc) {
    final royal = backId == 'cb_shah' || backId == 'cb_pari';
    return SizedBox(
      width: w,
      height: w * 1.42,
      child: Stack(
        children: [
          // radial accent glow + diagonal sheen
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 0.9,
                  colors: [
                    acc.withAlpha(34), // acc22
                    acc.withAlpha(0),
                  ],
                  stops: [0, 0.13],
                ),
              ),
            ),
          ),
          if (backId != 'cb_classic')
            Positioned.fill(
              child: CustomPaint(
                painter: _DiagonalSheenPainter(),
                child: SizedBox.expand(),
              ),
            ),
          // ::before inner accent border
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(w * (royal ? 0.08 : 0.05)),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(royal ? 5 : 6),
                  border: Border.all(
                      color: acc.withAlpha(230),
                      width: royal ? 2 : 1.5),
                ),
              ),
            ),
          ),
          // ::after spade
          Center(
            child: _SuitShape(
                Suit.s, w * (royal ? 0.52 : 0.48), acc.withAlpha(230)),
          ),
        ],
      ),
    );
  }
}

class _DiagonalSheenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Color(0x0FFFFFFF) // rgba(255,255,255,.055)
      ..strokeWidth = 2;
    // repeating-linear-gradient(45deg, white .055 0 2px, transparent 2px 7px)
    final step = 7.0;
    final diag = size.width + size.height;
    for (var d = -diag; d < diag; d += step) {
      final p = Path()
        ..moveTo(d, size.height)
        ..lineTo(d + size.height, 0);
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

const _dimMatrix = ColorFilter.matrix([
  0.62, 0, 0, 0, 0, //
  0, 0.62, 0, 0, 0, //
  0, 0, 0.62, 0, 0, //
  0, 0, 0, 1, 0,
]);

/// Front face (web PlayingCard): white gradient, radius 9, serif corners,
/// pip/face/ace center treatments; [legal] adds the gold glow ring.
class CardFace extends StatelessWidget {
  final Card card;
  final double w;
  final bool legal;
  final bool dim;
  final bool isTrump;

  /// Equipped card-theme item id. Themes with full-deck artwork
  /// (classic/royal/persian/midnight) show real illustrated faces;
  /// the rest accent the programmatic front (border, hairline,
  /// watermark, tint) over their designed front plate.
  final String? themeId;

  CardFace({
    super.key,
    required this.card,
    required this.w,
    this.legal = false,
    this.dim = false,
    this.themeId,
    this.isTrump = false,
  });

  String _rankLabel(int r) => switch (r) {
        14 => 'A',
        13 => 'K',
        12 => 'Q',
        11 => 'J',
        _ => '$r',
      };

  /// Standard pip arrangements for ranks 2-10 (x, y fractions of the
  /// card; third = bottom-half pips rotated 180 degrees).
  Widget _pipGrid(int r, Suit suit, Color color, double w, double h,
      {bool inPanel = false}) {
    const layouts = <int, List<(double, double, bool)>>{
      2: [(0.5, 0.20, false), (0.5, 0.80, true)],
      3: [(0.5, 0.20, false), (0.5, 0.50, false), (0.5, 0.80, true)],
      4: [
        (0.30, 0.18, false), (0.70, 0.18, false),
        (0.30, 0.82, true), (0.70, 0.82, true),
      ],
      5: [
        (0.30, 0.18, false), (0.70, 0.18, false), (0.5, 0.50, false),
        (0.30, 0.82, true), (0.70, 0.82, true),
      ],
      6: [
        (0.30, 0.18, false), (0.70, 0.18, false),
        (0.30, 0.50, false), (0.70, 0.50, false),
        (0.30, 0.82, true), (0.70, 0.82, true),
      ],
      7: [
        (0.30, 0.18, false), (0.70, 0.18, false), (0.5, 0.34, false),
        (0.30, 0.50, false), (0.70, 0.50, false),
        (0.30, 0.82, true), (0.70, 0.82, true),
      ],
      8: [
        (0.30, 0.18, false), (0.70, 0.18, false),
        (0.30, 0.50, false), (0.70, 0.50, false),
        (0.30, 0.82, true), (0.70, 0.82, true),
        (0.5, 0.34, false), (0.5, 0.66, true),
      ],
      9: [
        (0.30, 0.16, false), (0.70, 0.16, false),
        (0.30, 0.39, false), (0.70, 0.39, false),
        (0.5, 0.50, false),
        (0.30, 0.61, true), (0.70, 0.61, true),
        (0.30, 0.84, true), (0.70, 0.84, true),
      ],
      10: [
        (0.30, 0.16, false), (0.70, 0.16, false), (0.5, 0.27, false),
        (0.30, 0.39, false), (0.70, 0.39, false),
        (0.30, 0.61, true), (0.70, 0.61, true),
        (0.5, 0.73, true),
        (0.30, 0.84, true), (0.70, 0.84, true),
      ],
    };
    final ps = switch (r) {
      <= 3 => w * 0.32,
      <= 5 => w * 0.27,
      6 => w * 0.24,
      <= 8 => w * 0.22,
      _ => w * 0.20,
    };
    // Shah plate: numbered pips live ONLY inside the cream center
    // panel of the artwork (measured on the plate: x .195-.820,
    // y .173-.819 of the card; inset a safety margin here).
    // Layout centers are remapped into that panel (inset by half a
    // pip) instead of spanning the full card, and rank 3 — the only
    // layout that would touch inside the shorter panel — uses a
    // slightly smaller pip. Verified by measurement: with this
    // remap every rank's pips stay inside the panel and clear of
    // each other. Other themes keep the full-card layout untouched.
    final effPs = inPanel && r == 3 ? w * 0.30 : ps;
    final glyph = effPs * 0.95;
    final lay = layouts[r]!;
    var fxMin = lay.first.$1, fxMax = lay.first.$1;
    var fyMin = lay.first.$2, fyMax = lay.first.$2;
    for (final e in lay) {
      if (e.$1 < fxMin) fxMin = e.$1;
      if (e.$1 > fxMax) fxMax = e.$1;
      if (e.$2 < fyMin) fyMin = e.$2;
      if (e.$2 > fyMax) fyMax = e.$2;
    }
    Offset pipCenter(double fx, double fy) {
      if (!inPanel) return Offset(fx * w, fy * h);
      const pL = 0.20, pR = 0.815, pT = 0.18, pB = 0.815;
      final nx = fxMax == fxMin ? 0.5 : (fx - fxMin) / (fxMax - fxMin);
      final ny = fyMax == fyMin ? 0.5 : (fy - fyMin) / (fyMax - fyMin);
      final xLo = pL * w + w * 0.012 + glyph / 2;
      final xHi = pR * w - w * 0.012 - glyph / 2;
      final yLo = pT * h + h * 0.010 + glyph / 2;
      final yHi = pB * h - h * 0.010 - glyph / 2;
      return Offset(xLo + nx * (xHi - xLo), yLo + ny * (yHi - yLo));
    }

    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          for (final (fx, fy, flip) in lay)
            Positioned(
              left: pipCenter(fx, fy).dx - effPs / 2,
              top: pipCenter(fx, fy).dy - effPs / 2,
              width: effPs,
              height: effPs,
              child: Transform.rotate(
                angle: flip ? 3.14159 : 0,
                child: Center(
                  child: _SuitShape(suit, glyph, color),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    final h = w * 1.42;
    final red = isRedSuit(card.s);
    final color = red ? Color(0xFFC3202B) : Color(0xFF111111);
    final rank = _rankLabel(card.r);
    final themeItem = themeId == null ? null : shopItemById[themeId];
    final isPlainDefault = themeId == 'cb_classic';
    // Full-deck artwork themes (real illustrated faces, no accent
    // tint/border): the default classic deck is ianrastall's
    // standard design (github.com/ianrastall/playing-cards,
    // designs/standard; card assets CC0-1.0) — same maker as
    // royal/persian/midnight (designs 1-3, MIT). Sunset and the
    // bundle themes keep the programmatic face over their
    // designed front plate.
    final String? artDir;
    if (themeId == null || isPlainDefault) {
      artDir = 'classic';
    } else if (themeId == 'cb_royal') {
      artDir = 'royal';
    } else if (themeId == 'cb_persian') {
      artDir = 'persian';
    } else if (themeId == 'cb_midnight') {
      artDir = 'midnight';
    } else {
      artDir = null;
    }
    final useArt = artDir != null;
    final acc = themeItem == null || isPlainDefault || useArt
        ? null
        : parseHex(themeItem.accent);
    final face = card.r >= 11 && card.r <= 13;
    const serif = 'Georgia';

    // Cyrus (cb_shah) corners sit in the small blank spaces baked
    // into the plate artwork at the extreme corners — same size
    // and position as the full-art themes' corner plaques
    // (rank over suit). Every other theme keeps the original
    // corner placement below, untouched.
    final shahCorner = themeId == 'cb_shah';
    // Sunset/Pari fronts are programmatic over themed plates whose
    // borders have no corner space baked in, so their corners get
    // a small themed plaque instead (same footprint/position as
    // the Shah baked plaques: rank over suit inside the box).
    final plaqueCorner = themeId == 'cb_sunset' || themeId == 'cb_pari';
    final smallCorner = shahCorner || plaqueCorner;
    final cornerInsetX = smallCorner ? w * 0.03 : w * 0.08;
    final cornerInsetY = smallCorner ? h * 0.018 : h * 0.04;

    Widget corner() {
      if (shahCorner) {
        final twoDigit = rank.length > 1;
        return Container(
          width: w * 0.13,
          height: h * 0.175,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(rank,
                  style: TextStyle(
                      fontSize: w * (twoDigit ? 0.082 : 0.115),
                      height: 1,
                      fontWeight: FontWeight.w800,
                      fontFamily: serif,
                      color: color)),
              SizedBox(height: w * 0.008),
              _SuitShape(card.s, w * 0.072, color),
            ],
          ),
        );
      }
      if (plaqueCorner) {
        final twoDigit = rank.length > 1;
        final sunset = themeId == 'cb_sunset';
        // Light ink so rank+suit read on the dark themed plaque:
        // cream for spades/clubs, soft light red for hearts/diamonds.
        final ink = red
            ? const Color(0xFFFF8A7A)
            : const Color(0xFFFFF3D6);
        return Container(
          width: w * 0.13,
          height: h * 0.175,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: sunset
                  ? [Color(0xFF571F4E), Color(0xFF8A3324)]
                  : [Color(0xFF3B1263), Color(0xFF5B21B6)],
            ),
            borderRadius: BorderRadius.circular(w * 0.018),
            border: Border.all(
                color: sunset
                    ? Color(0xFFE8C767)
                    : Color(0xFFC4B5FD),
                width: 1.5),
            boxShadow: [
              BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 4,
                  offset: Offset(0, 1)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(rank,
                  style: TextStyle(
                      fontSize: w * (twoDigit ? 0.082 : 0.115),
                      height: 1,
                      fontWeight: FontWeight.w800,
                      fontFamily: serif,
                      color: ink)),
              SizedBox(height: w * 0.008),
              _SuitShape(card.s, w * 0.072, ink),
            ],
          ),
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(rank,
              style: TextStyle(
                  fontSize: w * 0.21,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  fontFamily: serif,
                  color: color)),
          SizedBox(height: w * 0.015),
          _SuitShape(card.s, w * 0.17, color),
        ],
      );
    }

    Widget center;
    if (face && themeId == 'cb_shah') {
      // Shah bundle courts: illustrated Achaemenid portraits
      // (Cyrus / queen / Immortal guard) in suit-colored frames.
      // Corners stay programmatic, so indices are always exact.
      final court = card.r == 13 ? 'king' : card.r == 12 ? 'queen' : 'jack';
      center = Container(
        width: w * 0.58,
        height: h * 0.54,
        decoration: BoxDecoration(
          color: const Color(0xFF241A12),
          border: Border.all(color: color, width: 2),
          borderRadius: BorderRadius.circular(6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Image.asset(
            'assets/cards/shah_courts/$court.webp',
            fit: BoxFit.contain,
            cacheWidth: (w * MediaQuery.of(context).devicePixelRatio).round(),
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      );
    } else if (face) {
      center = Container(
        width: w * 0.5,
        height: h * 0.5,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(5),
          color: Color(0x2EE8C767), // rgba(232,199,103,.18)
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(rank,
                style: TextStyle(
                    fontSize: w * 0.34,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    fontFamily: serif,
                    color: color)),
            _SuitShape(card.s, w * 0.24, color),
          ],
        ),
      );
    } else if (card.r == 14) {
      center = _SuitShape(card.s, w * 0.5, color);
    } else {
      center = _pipGrid(card.r, card.s, color, w, h,
          inPanel: themeId == 'cb_shah');
    }

    Widget body = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white,
            acc == null
                ? Color(0xFFF2EFE6)
                : Color.alphaBlend(acc.withAlpha(26), Colors.white),
          ],
        ),
        border: isTrump
            ? Border.all(color: GameColors.gold, width: 2)
            : (acc == null ? null : Border.all(color: acc, width: 1.6)),
        boxShadow: [
          if (isTrump)
            BoxShadow(color: GameColors.gold, blurRadius: 14, spreadRadius: 2),
          if (legal)
            BoxShadow(color: GameColors.gold, blurRadius: 0, spreadRadius: 1),
          if (legal)
            BoxShadow(
                color: Color(0xB3E8C767), blurRadius: 12, spreadRadius: 1),
          BoxShadow(
              color: Color(0x80000000),
              blurRadius: legal ? 8 : 5,
              offset: legal ? Offset(0, 6) : Offset(0, 2)),
          if (!legal)
            BoxShadow(color: Color(0x1F000000), blurRadius: 0, spreadRadius: 0.5),
        ],
      ),
      child: Stack(
        children: [
          // Designed front plate per card theme (border art matching
          // the back); pips/corners render on top. The default
          // classic theme has no plate — it uses the real deck
          // artwork layer below instead.
          if (themeItem != null && !useArt)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  'assets/cardfronts/$themeId.webp',
                  fit: BoxFit.cover,
                  cacheWidth: (w * MediaQuery.of(context).devicePixelRatio).round(),
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          // Full-deck faces: the illustrated card artwork
          // (jokers excluded — Hokm never deals them). Contain over
          // the white gradient so the card's own border stays whole.
          if (useArt)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  'assets/cards/$artDir/${card.id}.webp',
                  fit: BoxFit.contain,
                  cacheWidth: (w * MediaQuery.of(context).devicePixelRatio).round(),
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          // Physical (not directional) corners: the ambient
          // directionality is RTL on shop/profile screens, where
          // PositionedDirectional would flip these to the wrong
          // visual corners — over dark relief instead of the
          // plaques, hiding the indices entirely.
          if (!useArt)
            Positioned(
              top: cornerInsetY,
              left: cornerInsetX,
              child: corner(),
            ),
          if (!useArt)
            Positioned(
              bottom: cornerInsetY,
              right: cornerInsetX,
              child: Transform.rotate(angle: 3.14159, child: corner()),
            ),
          if (!useArt) Center(child: center),
          // Trump ring drawn OVER the artwork (the container's own
          // border sits under the card image and would be hidden).
          if (isTrump)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: GameColors.gold, width: 2.5),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (dim) body = ColorFiltered(colorFilter: _dimMatrix, child: body);
    return body;
  }
}

/// ItemPreview (web ui.tsx): avatar → portrait; frame → av_fox framed;
/// cardback → CardBack; badge → emoji disc; table → felt swatch.
/// Card-theme preview: back + face fanned together with a slight
/// overlap and tilt, so both sides of the theme are visible at once
/// (Ace of spades shows the designed front plate + accent).
class CardPairPreview extends StatelessWidget {
  final String backId;
  final double width;

  const CardPairPreview({super.key, required this.backId, required this.width});

  @override
  Widget build(BuildContext context) {
    final cw = width * 0.66;
    final ch = cw * 1.42;
    return SizedBox(
      width: width,
      height: ch * 1.14,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: ch * 0.10,
            child: Transform.rotate(
              angle: -0.15,
              child: CardBack(w: cw, backId: backId),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: Transform.rotate(
              angle: 0.11,
              child: CardFace(
                card: const Card(Suit.s, 14),
                w: cw,
                themeId: backId,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ItemPreview extends StatelessWidget {
  final ShopItem item;
  final double size;

  ItemPreview({super.key, required this.item, required this.size});

  @override
  Widget build(BuildContext context) {
    LangScope.of(context);
    switch (item.type) {
      case 'avatar':
        return AvatarPortrait(avatar: item.id, size: size);
      case 'frame':
        return AvatarWidget(avatar: 'av_fox', frame: item.id, size: size);
      case 'cardback':
        return CardPairPreview(backId: item.id, width: size);
      case 'badge':
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Color(0x4D000000),
            shape: BoxShape.circle,
            border: Border.all(color: GameColors.gold2, width: 2),
          ),
          child: ClipOval(
            child: Image.asset(
              'assets/badges/${item.id}.webp',
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => Center(
                child: Text(item.emoji,
                    style: TextStyle(fontSize: size * 0.55, height: 1)),
              ),
            ),
          ),
        );
      default:
        return SizedBox(
          width: size,
          height: size,
          child: Center(
              child:
                  Text('🎁', style: TextStyle(fontSize: size * 0.6, height: 1))),
        );
    }
  }
}
