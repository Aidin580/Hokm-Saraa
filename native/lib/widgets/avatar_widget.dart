import 'package:flutter/material.dart';

import '../core/avatar_catalog.dart';

/// Inner (transparent) hole radius of each 512px frame artwork, measured
/// from its alpha channel (web ui.tsx FRAME_HOLE).
const _frameHole = <String, int>{
  '02_arcane_purple.webp': 98,
  '03_celestial.webp': 96,
  '04_woodland.webp': 99,
  '05_royal_blue.webp': 99,
  '06_infernal.webp': 105,
  '07_laurel.webp': 104,
  '08_ice_crystal.webp': 97,
  '09_arcane_energy.webp': 101,
  '10_dragon.webp': 97,
  '12_blossom.webp': 97,
  '13_sword_banner.webp': 95,
  '14_mage_royal.webp': 101,
  '15_emerald.webp': 98,
  '16_champion.webp': 96,
  'ring_bronze.webp': 182,
  'ring_silver.webp': 182,
  'ring_gold.webp': 182,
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
/// circle (web AvatarFrame): w = size*512 / (2*hole*0.95).
class _FrameImage extends StatelessWidget {
  final String frame;
  final double size;

  const _FrameImage({required this.frame, required this.size});

  @override
  Widget build(BuildContext context) {
    final path = frameAsset(frame);
    if (path == null) {
      return Container(
        width: size * 1.08,
        height: size * 1.08,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFD6B66E), width: 3),
        ),
      );
    }
    final file = path.split('/').last;
    final hole = (_frameHole[file] ?? 98) * 0.95;
    final w = (size * 512) / (2 * hole);
    return Image.asset(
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
