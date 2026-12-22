import 'package:flutter/material.dart';

import '../core/shop_catalog.dart';
import '../core/theme.dart';
import 'avatar_widget.dart';
import 'game_background.dart';

Color parseHex(String hex, [Color fallback = const Color(0xFF3E2414)]) {
  final h = hex.startsWith('#') ? hex.substring(1) : hex;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

void showGameToast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Standard full-screen layout used by every ported screen:
/// coffeehouse background + back/title header + optional right slot.
class GameScreenScaffold extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onBack;
  final Widget? right;
  final bool scrollable;

  const GameScreenScaffold({
    super.key,
    required this.title,
    required this.child,
    this.onBack,
    this.right,
    this.scrollable = false,
  });

  @override
  Widget build(BuildContext context) {
    return GameBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed:
                        onBack ?? () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back, color: Colors.white70),
                    tooltip: 'بازگشت',
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  if (right != null) right!,
                ],
              ),
            ),
            Expanded(
              child: scrollable
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: child,
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: child,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small gold coin-balance chip used in screen headers.
class CoinsChip extends StatelessWidget {
  final int coins;
  const CoinsChip({super.key, required this.coins});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0x4D000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: GameColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🪙', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 4),
          Text(faNum(coins),
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: GameColors.gold)),
        ],
      ),
    );
  }
}

/// Preview rendering for a catalog item (mirrors web ItemPreview).
class ItemPreview extends StatelessWidget {
  final ShopItem item;
  final double size;

  const ItemPreview({super.key, required this.item, required this.size});

  @override
  Widget build(BuildContext context) {
    switch (item.type) {
      case 'avatar':
        return AvatarWidget(avatar: item.id, frame: 'fr_basic', size: size * 0.82);
      case 'frame':
        return AvatarWidget(avatar: 'av_cyrus', frame: item.id, size: size * 0.62);
      case 'cardback':
        final accent = parseHex(item.accent, GameColors.gold);
        return Container(
          width: size * 0.62,
          height: size * 0.9,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [parseHex(item.color1), parseHex(item.color2)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accent, width: 1.5),
          ),
          child: Text('♠',
              style: TextStyle(
                  fontSize: size * 0.36, color: accent, height: 1)),
        );
      case 'badge':
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0x59000000),
            shape: BoxShape.circle,
          ),
          child: Text(item.emoji.isEmpty ? '✦' : item.emoji,
              style: TextStyle(fontSize: size * 0.5, height: 1)),
        );
      case 'table':
        return Container(
          width: size,
          height: size * 0.68,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [parseHex(item.color1), parseHex(item.color2)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x40FFFFFF)),
          ),
          child: Text('▱',
              style: TextStyle(
                  fontSize: size * 0.34, color: Colors.white60, height: 1)),
        );
      case 'bundle':
        return Text(item.emoji.isEmpty ? '🎁' : item.emoji,
            style: TextStyle(fontSize: size * 0.6, height: 1));
      default:
        return Text(item.emoji.isEmpty ? '✦' : item.emoji,
            style: TextStyle(fontSize: size * 0.5, height: 1));
    }
  }
}
