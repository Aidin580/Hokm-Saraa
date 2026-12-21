import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Full-screen coffeehouse backdrop with the same dark gradient dimming
/// as web SceneBg (static image — the looping video is boot-screen only).
class GameBackground extends StatelessWidget {
  final Widget child;
  const GameBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/art/bg-coffeehouse.jpg',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ColoredBox(color: GameColors.bg),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x73120A06),
                Color(0x00120A06),
                Color(0xBF120A06),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}
