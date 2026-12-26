import 'package:flutter/material.dart';

import '../core/avatar_catalog.dart';

/// Effective hole radius of each 512px frame artwork, used to size
/// the frame so its inner edge lands exactly on the portrait circle.
/// Decorative frames use the 85th-percentile radius of their inner
/// alpha edge (radial scan, 2-degree steps): the wreath body then
/// sits right on the portrait rim with no visible gap at nearly
/// every angle (only sparse inward leaf/flame tips overlap the
/// rim), and the outer diameter is ~1.44-1.71x the portrait so
/// frames fit their containers with margin around them. (Earlier
/// median/center-row sizing left a visible gap — frames looked
/// loose and oversized around the avatar.) 13_sword_banner (Shah's Court frame) is
/// fitted the same way — its crown, crossed swords, banners and
/// wings all stay outside the portrait circle. The simple metal rings (thin band, inner r100 /
/// outer r132) use their exact inner radius.
const _frameHole = <String, int>{
  '02_arcane_purple.webp': 105,
  '03_celestial.webp': 96,
  '04_woodland.webp': 105,
  '05_royal_blue.webp': 100,
  '06_infernal.webp': 113,
  '07_laurel.webp': 116,
  '08_ice_crystal.webp': 107,
  '09_arcane_energy.webp': 105,
  '10_dragon.webp': 103,
  '12_blossom.webp': 117,
  '13_sword_banner.webp': 106,
  '14_mage_royal.webp': 106,
  '15_emerald.webp': 102,
  '16_champion.webp': 96,
  'ring_bronze.webp': 100,
  'ring_silver.webp': 100,
  'ring_gold.webp': 100,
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
          cacheWidth: (size * MediaQuery.of(context).devicePixelRatio).round(),
          gaplessPlayback: true,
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
    final hole = _frameHole[file] ?? 77;
    final w = (size * 512) / (2 * hole);
    return OverflowBox(
      maxWidth: w,
      maxHeight: w,
      child: Image.asset(
        path,
        width: w,
        height: w,
        fit: BoxFit.contain,
        cacheWidth: (w * MediaQuery.of(context).devicePixelRatio).round(),
        gaplessPlayback: true,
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

  /// Painted over the portrait (clipped to its circle) but UNDER
  /// the frame artwork — e.g. the turn-timer drain layer.
  final Widget? overlay;

  const AvatarWidget({
    super.key,
    required this.avatar,
    this.frame,
    required this.size,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AvatarPortrait(avatar: avatar, size: size),
          if (overlay != null) ClipOval(child: overlay!),
          if (frame != null) _FrameImage(frame: frame!, size: size),
        ],
      ),
      ),
    );
  }
}
