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
  return Text(
    suitGlyph(suit),
    style: TextStyle(
      fontSize: size,
      height: 1,
      color: isRedSuit(suit) ? Color(0xFFC3202B) : Color(0xFF111111),
    ),
  );
}

/// Trump tile icon in the top bar (SuitIcon 26; '?' when none).
Widget trumpTileIcon(Suit? trump) {
  if (trump == null) {
    return Text(s('ui_qmark'),
        style: TextStyle(
            fontSize: 22,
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
        child: Image.asset(
          'assets/cardbacks/$backId.webp',
          width: w,
          height: h,
          fit: BoxFit.cover,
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
            child: Text('♠',
                style: TextStyle(
                  fontSize: w * (royal ? 0.55 : 0.5),
                  height: 1,
                  color: acc.withAlpha(230),
                  shadows: royal
                      ? [
                          Shadow(
                              color: acc.withAlpha(255),
                              blurRadius: 6),
                        ]
                      : null,
                )),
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

  /// Equipped card-theme item id: accents the front (border, inner
  /// hairline, watermark, tint). Pips stay programmatic and exact.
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
  Widget _pipGrid(int r, String glyph, Color color, double w, double h) {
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
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          for (final (fx, fy, flip) in layouts[r]!)
            Positioned(
              left: fx * w - ps / 2,
              top: fy * h - ps / 2,
              width: ps,
              height: ps,
              child: Transform.rotate(
                angle: flip ? 3.14159 : 0,
                child: Center(
                  child: Text(glyph,
                      style: TextStyle(
                          fontSize: ps * 0.86, height: 1, color: color)),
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
    final glyph = suitGlyph(card.s);
    final themeItem = themeId == null ? null : shopItemById[themeId];
    final acc = themeItem == null ? null : parseHex(themeItem.accent);
    final face = card.r >= 11 && card.r <= 13;
    const serif = 'Georgia';

    Widget corner() => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(rank,
                style: TextStyle(
                    fontSize: w * 0.3,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    fontFamily: serif,
                    color: color)),
            SizedBox(height: w * 0.02),
            Text(
              glyph,
              style: TextStyle(
                  fontSize: w * 0.26, height: 1, color: color),
            ),
          ],
        );

    Widget center;
    if (face) {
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
            Text(glyph,
                style: TextStyle(
                    fontSize: w * 0.26, height: 1, color: color)),
          ],
        ),
      );
    } else if (card.r == 14) {
      center = Text(glyph,
          style: TextStyle(fontSize: w * 0.62, height: 1, color: color));
    } else {
      center = _pipGrid(card.r, glyph, color, w, h);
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
          // the back); pips/corners render on top. Missing art (e.g.
          // the classic theme) falls back to the tinted gradient.
          if (themeItem != null)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(
                  'assets/cardfronts/$themeId.webp',
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          PositionedDirectional(
            top: h * 0.04,
            start: w * 0.08,
            child: corner(),
          ),
          PositionedDirectional(
            bottom: h * 0.04,
            end: w * 0.08,
            child: Transform.rotate(angle: 3.14159, child: corner()),
          ),
          Center(child: center),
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
    final cw = width * 0.62;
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
              errorBuilder: (_, __, ___) => Center(
                child: Text(item.emoji,
                    style: TextStyle(fontSize: size * 0.55, height: 1)),
              ),
            ),
          ),
        );
      case 'table':
        final f1 = parseHex(item.color1);
        final f2 = parseHex(item.color2);
        return Container(
          width: size * 1.4,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: RadialGradient(
              center: Alignment(0, -0.24),
              radius: 1.3,
              colors: [f1, f2],
            ),
            border: Border.all(color: Color(0xFF6B4727), width: 5),
            boxShadow: [
              BoxShadow(color: Color(0x59000000), blurRadius: 6),
            ],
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
