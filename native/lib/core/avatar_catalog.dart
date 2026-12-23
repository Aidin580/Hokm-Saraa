/// Avatar/frame asset mapping, copied from web src/components/ui.tsx.

import 'strings.dart';

const avatarFiles = <String, String>{
  'av_fox': '01.webp',
  'av_cat': '02.webp',
  'av_owl': '03.webp',
  'av_bear': '04.webp',
  'av_wolf': '05.webp',
  'av_lion': '06.webp',
  'av_eagle': '07.webp',
  'av_tiger': '08.webp',
  'av_ninja': '09.webp',
  'av_dragon': '10.webp',
  'av_shah': '04.webp',
  'av_pari': '11.webp',
  'av_cyrus': '13.webp',
  'av_nader': '14.webp',
  'av_ayyar': '15.webp',
  'av_khanom2': '16.webp',
  'av_artemis': '17.webp',
};

const frameFiles = <String, String>{
  'fr_basic': 'ring_bronze.webp',
  'fr_silver': 'ring_silver.webp',
  'fr_gold': 'ring_gold.webp',
  'fr_emerald': '15_emerald.webp',
  'fr_ruby': '06_infernal.webp',
  'fr_weekly': '09_arcane_energy.webp',
  'fr_champion': '16_champion.webp',
  'fr_shah': '13_sword_banner.webp',
  'fr_pari': '12_blossom.webp',
  'fr_arcane': '02_arcane_purple.webp',
  'fr_woodland': '04_woodland.webp',
  'fr_celestial': '03_celestial.webp',
  'fr_royal_blue': '05_royal_blue.webp',
  'fr_laurel': '07_laurel.webp',
  'fr_ice': '08_ice_crystal.webp',
  'fr_dragon': '10_dragon.webp',
  'fr_mage': '14_mage_royal.webp',
};

String avatarAsset(String avatarId) =>
    'assets/avatars/${avatarFiles[avatarId] ?? avatarFiles['av_cyrus']}';

String? frameAsset(String frameId) {
  final f = frameFiles[frameId];
  return f == null ? null : 'assets/frames/$f';
}


class FreeAvatar {
  final String id;
  final String faName;
  final String enName;
  const FreeAvatar(this.id, this.faName, this.enName);

  /// Localized display name (web catalog fa/en pair).
  String get name => AppLang.isFa ? faName : enName;
}

/// Free avatars offered at onboarding (web FREE_ITEMS with type avatar).
const freeAvatars = <FreeAvatar>[
  FreeAvatar('av_cyrus', 'آقا', 'Man'),
  FreeAvatar('av_tiger', 'خانم', 'Lady'),
];
