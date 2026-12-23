import 'package:flutter/material.dart';

import '../core/avatar_catalog.dart';

/// Inner (transparent) hole radius of each 512px frame artwork, measured
/// from its alpha channel (web ui.tsx FRAME_HOLE).
// Hole radii measured from the artwork (transparent run through the
// center row, scaled to the 512 canvas). Overestimating shrinks the
// rendered frame so its ring overlaps the portrait's face.
const _frameHole = <String, int>{
  '02_arcane_purple.webp': 94,
  '03_celestial.webp': 94,
  '04_woodland.webp': 96,
  '05_royal_blue.webp': 88,
  '06_infernal.webp': 96,
  '07_laurel.webp': 92,
  '08_ice_crystal.webp': 90,
  '09_arcane_energy.webp': 94,
  '10_dragon.webp': 93,
  '12_blossom.webp': 86,
  '13_sword_banner.webp': 92,
  '14_mage_royal.webp': 95,
  '15_emerald.webp': 94,
  '16_champion.webp': 94,
  'ring_bronze.webp': 160,
  'ring_silver.webp': 160,
  'ring_gold.webp': 160,
};

/// Circular portrait only (web AvatarPortrait).
class AvatarPortrait extends StatelessWidget {
  final String avatar;
  final double size;

  const AvatarPortrait({super.key, required this.avatar, required this.size});

  @override
  Widget build(BuildContext context) {
    final file = avatarAsset(avatar).split('/').last;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF21170F),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x2EFFBEBA)),
      ),
      child: ClipOval(
        child: Image.asset(
          avatarAsset(avatar),
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          key: ValueKey(file),
          errorBuilder: (_, __, ___) => const Icon(Icons.person,
              color: Color(0xFFECBF62)),
        ),
      ),
    );
  }
}

/// Frame artwork sized so its transparent hole matches the portrait
/// circle (web AvatarFrame): w = size*512 / (2*hole), rendered
/// unclamped via OverflowBox so the artwork truly overflows the
/// portrait box and its hole lands exactly on the portrait circle.
class _FrameImage extends StatelessWidget {
  final String frame;
  final double size;

  const _FrameImage({required this.frame, required this.size});

  @override
  Widget build(BuildContext context) {
    final path = frameAsset(frame);
    if (path == null) {
      // OverflowBox: Stack children are clamped to the stack's size,
      // which would shrink the frame into the portrait instead of
      // around it (the on-device bug: ring rendered inside the photo).
      return OverflowBox(
        maxWidth: size * 1.08,
        maxHeight: size * 1.08,
        child: Container(
          width: size * 1.08,
          height: size * 1.08,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFD6B66E), width: 3),
          ),
        ),
      );
    }
    final file = path.split('/').last;
    final hole = _frameHole[file] ?? 98;
    final w = (size * 512) / (2 * hole);
    return OverflowBox(
      maxWidth: w,
      maxHeight: w,
      child: Image.asset(
        path,
        width: w,
        height: w,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => Container(
          width: size * 1.08,
          height: size * 1.08,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFD6B66E), width: 3),
          ),
        ),
      ),
    );
  }
}

/// Avatar with frame overlay (web Avatar): the widget box is exactly
/// [size]×[size]; the frame artwork overflows around it (Stack with
/// clipping disabled), never over the portrait's face.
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
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AvatarPortrait(avatar: avatar, size: size),
          if (frame != null) _FrameImage(frame: frame!, size: size),
        ],
      ),
    );
  }
}
