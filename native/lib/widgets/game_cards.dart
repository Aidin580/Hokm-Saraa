import 'package:flutter/material.dart' hide Card;

import '../core/shop_catalog.dart';
import '../core/theme.dart';
import '../game/hokm_engine.dart';
import 'avatar_widget.dart';
import 'ui_kit.dart';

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
      color: isRedSuit(suit) ? const Color(0xFFC3202B) : const Color(0xFF111111),
    ),
  );
}

/// Trump tile icon in the top bar (SuitIcon 26; '?' when none).
Widget trumpTileIcon(Suit? trump) {
  if (trump == null) {
    return const Text('؟',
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

  const CardBack({super.key, required this.w, required this.backId});

  @override
  Widget build(BuildContext context) {
    final item = shopItemById[backId];
    final c1 = parseHex(item?.color1 ?? '#0f4c3a');
    final c2 = parseHex(item?.color2 ?? '#062a20');
    final acc = parseHex(item?.accent ?? '#e8c767');
    final royal = backId == 'cb_shah' || backId == 'cb_pari';
    final h = w * 1.42;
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
          const BoxShadow(
              color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 2)),
          BoxShadow(
              color: Colors.white.withAlpha(217),
              blurRadius: 0,
              spreadRadius: -0.5),
        ],
      ),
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
                  stops: const [0, 0.13],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _DiagonalSheenPainter(),
              child: const SizedBox.expand(),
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
      ..color = const Color(0x0FFFFFFF) // rgba(255,255,255,.055)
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

  const CardFace({
    super.key,
    required this.card,
    required this.w,
    this.legal = false,
    this.dim = false,
  });

  String _rankLabel(int r) => switch (r) {
        14 => 'A',
        13 => 'K',
        12 => 'Q',
        11 => 'J',
        _ => '$r',
      };

  @override
  Widget build(BuildContext context) {
    final h = w * 1.42;
    final red = isRedSuit(card.suit);
    final color = red ? const Color(0xFFC3202B) : const Color(0xFF111111);
    final rank = _rankLabel(card.rank);
    final glyph = suitGlyph(card.suit);
    final face = card.rank >= 11 && card.rank <= 13;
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
          color: const Color(0x2EE8C767), // rgba(232,199,103,.18)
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
    } else {
      center = Text(glyph,
          style: TextStyle(
              fontSize: card.rank == 14 ? w * 0.62 : w * 0.42,
              height: 1,
              color: color));
    }

    Widget body = Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFF2EFE6)],
        ),
        boxShadow: legal
            ? const [
                BoxShadow(color: GameColors.gold, blurRadius: 0, spreadRadius: 1),
                BoxShadow(
                    color: Color(0xB3E8C767),
                    blurRadius: 12,
                    spreadRadius: 1),
                BoxShadow(
                    color: Color(0x80000000),
                    blurRadius: 8,
                    offset: Offset(0, 6)),
              ]
            : const [
                BoxShadow(
                    color: Color(0x73000000),
                    blurRadius: 5,
                    offset: Offset(0, 2)),
                BoxShadow(color: Color(0x1F000000), blurRadius: 0, spreadRadius: 0.5),
              ],
      ),
      child: Stack(
        children: [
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
class ItemPreview extends StatelessWidget {
  final ShopItem item;
  final double size;

  const ItemPreview({super.key, required this.item, required this.size});

  @override
  Widget build(BuildContext context) {
    switch (item.type) {
      case 'avatar':
        return AvatarPortrait(avatar: item.id, size: size);
      case 'frame':
        return AvatarWidget(avatar: 'av_fox', frame: item.id, size: size);
      case 'cardback':
        return CardBack(w: size * 0.7, backId: item.id);
      case 'badge':
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0x4D000000),
            shape: BoxShape.circle,
            border: Border.all(color: GameColors.gold2, width: 2),
          ),
          child: Text(item.emoji,
              style: TextStyle(fontSize: size * 0.55, height: 1)),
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
              center: const Alignment(0, -0.24),
              radius: 1.3,
              colors: [f1, f2],
            ),
            border: Border.all(color: const Color(0xFF6B4727), width: 5),
            boxShadow: const [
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
