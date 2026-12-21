import 'package:flutter/material.dart';

import '../core/avatar_catalog.dart';
import '../core/theme.dart';

/// Circular avatar with optional frame overlay (web Avatar/AvatarPortrait).
class AvatarWidget extends StatelessWidget {
  final String avatar;
  final String? frame;
  final double size;

  const AvatarWidget({
    super.key,
    required this.avatar,
    this.frame,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final framePath = frame == null ? null : frameAsset(frame!);
    return SizedBox(
      width: size * 1.18,
      height: size * 1.18,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipOval(
            child: Image.asset(
              avatarAsset(avatar),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                width: size,
                height: size,
                color: GameColors.panel,
                alignment: Alignment.center,
                child:
                    Icon(Icons.person, size: size * 0.55, color: GameColors.gold),
              ),
            ),
          ),
          if (framePath != null)
            Image.asset(
              framePath,
              width: size * 1.18,
              height: size * 1.18,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }
}
