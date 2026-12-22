/// Shop catalog — Dart port of src/lib/catalog.ts (fa names only).
/// Prices mirror the server catalog exactly (null = not sold for coins).

import 'strings.dart';

class ShopItem {
  final String id;
  final String type; // avatar | frame | cardback | badge | table | bundle
  final String fa;
  final String en;
  /// Optional subtitle under the name (e.g. reward provenance).
  final String? subFa;
  final String? subEn;
  final int? price;
  final String? bundleId;
  final String rarity;
  final bool free;
  final String emoji;
  final String color1;
  final String color2;
  final String accent;
  final List<String> bundleItems;
  final int? premiumPrice;

  const ShopItem({
    required this.id,
    required this.type,
    required this.fa,
    required this.en,
    this.subFa,
    this.subEn,
    this.price,
    this.bundleId,
    this.rarity = 'common',
    this.free = false,
    this.emoji = '',
    this.color1 = '',
    this.color2 = '',
    this.accent = '',
    this.bundleItems = const [],
    this.premiumPrice,
  });

  /// Localized display name (web catalog fa/en pair).
  String get name => AppLang.isFa ? fa : en;

  /// Localized subtitle, if any.
  String? get sub => AppLang.isFa ? subFa : subEn;
}

const _av = 'avatar';
const _fr = 'frame';
const _cb = 'cardback';
const _bd = 'badge';
const _tb = 'table';

const catalog = <ShopItem>[
  ShopItem(id: 'av_cyrus', type: _av, fa: 'آقا',  en: 'Man',price: 0, free: true, emoji: '🧔'),
  ShopItem(id: 'av_tiger', type: _av, fa: 'خانم',  en: 'Lady',price: 0, free: true, emoji: '🌹'),
  ShopItem(id: 'av_ninja', type: _av, fa: 'آقا ۲',  en: 'Man 2',price: 500, rarity: 'rare', emoji: '🧔'),
  ShopItem(id: 'av_khanom2', type: _av, fa: 'خانم ۲',  en: 'Lady 2',price: 500, rarity: 'rare', emoji: '🌸'),
  ShopItem(id: 'av_eagle', type: _av, fa: 'لوتی',  en: 'Luti',price: 1500, rarity: 'rare', emoji: '🧔'),
  ShopItem(id: 'av_dragon', type: _av, fa: 'داش‌مشتی',  en: 'Dash Mashti',price: 4000, rarity: 'epic', emoji: '🕶️'),
  ShopItem(id: 'av_fox', type: _av, fa: 'جنگجو',  en: 'Warrior',price: 800, rarity: 'rare', emoji: '⚔️'),
  ShopItem(id: 'av_cat', type: _av, fa: 'نینجا',  en: 'Ninja',price: 800, rarity: 'rare', emoji: '🥷'),
  ShopItem(id: 'av_owl', type: _av, fa: 'جادوگر',  en: 'Wizard',price: 1000, rarity: 'rare', emoji: '🧙'),
  ShopItem(id: 'av_wolf', type: _av, fa: 'وزیر جنگ',  en: 'War Minister',price: 1200, rarity: 'rare', emoji: '⚔️'),
  ShopItem(id: 'av_lion', type: _av, fa: 'شاه داریوش',  en: 'King Darius',price: 2000, rarity: 'rare', emoji: '👑'),
  ShopItem(id: 'av_ayyar', type: _av, fa: 'عیار',  en: 'Ayyar',price: 2500, rarity: 'rare', emoji: '🗡️'),
  ShopItem(id: 'av_nader', type: _av, fa: 'نادرشاه',  en: 'Nader Shah',price: 3500, rarity: 'epic', emoji: '⚔️'),
  ShopItem(id: 'av_artemis', type: _av, fa: 'آرتمیس',  en: 'Artemisia',price: 3500, rarity: 'epic', emoji: '⚓'),
  ShopItem(id: 'av_shah', type: _av, fa: 'کورش بزرگ',  en: 'Cyrus the Great',bundleId: 'bundle_shah', rarity: 'legendary', emoji: '👑'),
  ShopItem(id: 'av_pari', type: _av, fa: 'پری',  en: 'Fairy',bundleId: 'bundle_pari', rarity: 'legendary', emoji: '🧚'),
  ShopItem(id: 'fr_basic', type: _fr, fa: 'برنزی',  en: 'Bronze',price: 0, free: true),
  ShopItem(id: 'fr_silver', type: _fr, fa: 'نقره‌ای',  en: 'Silver',rarity: 'common'),
  ShopItem(id: 'fr_gold', type: _fr, fa: 'طلایی',  en: 'Gold',rarity: 'common'),
  ShopItem(id: 'fr_emerald', type: _fr, fa: 'زمردی',  en: 'Emerald',price: 2500, rarity: 'rare'),
  ShopItem(id: 'fr_ruby', type: _fr, fa: 'یاقوتی',  en: 'Ruby',price: 4000, rarity: 'epic'),
  ShopItem(id: 'fr_weekly', type: _fr, fa: 'شعله‌ی بنفش',  en: 'Violet Flame',price: 3500, rarity: 'epic'),
  ShopItem(id: 'fr_champion', type: _fr, fa: 'آسمانی',  en: 'Celestial', subFa: 'جایزه قهرمان هفته', subEn: 'Weekly champion reward', rarity: 'epic'),
  ShopItem(id: 'fr_shah', type: _fr, fa: 'شمشیر و پرچم',  en: 'Royal Banner',bundleId: 'bundle_shah', rarity: 'legendary'),
  ShopItem(id: 'fr_pari', type: _fr, fa: 'شکوفه‌ی پری',  en: 'Pari Blossom',bundleId: 'bundle_pari', rarity: 'legendary'),
  ShopItem(id: 'fr_arcane', type: _fr, fa: 'رازآلود',  en: 'Arcane',price: 1800, rarity: 'rare'),
  ShopItem(id: 'fr_woodland', type: _fr, fa: 'جنگلی',  en: 'Woodland',price: 1800, rarity: 'rare'),
  ShopItem(id: 'fr_royal_blue', type: _fr, fa: 'آبی سلطنتی',  en: 'Royal Blue',price: 2200, rarity: 'rare'),
  ShopItem(id: 'fr_laurel', type: _fr, fa: 'برگ‌بو',  en: 'Laurel',price: 1600, rarity: 'rare'),
  ShopItem(id: 'fr_ice', type: _fr, fa: 'کریستال یخی',  en: 'Ice Crystal',price: 2800, rarity: 'rare'),
  ShopItem(id: 'fr_dragon', type: _fr, fa: 'اژدها',  en: 'Dragon',price: 3500, rarity: 'epic'),
  ShopItem(id: 'fr_mage', type: _fr, fa: 'جادوگر',  en: 'Mage',price: 3000, rarity: 'rare'),
  ShopItem(id: 'cb_classic', type: _cb, fa: 'زمرد سلطنتی',  en: 'Emerald Royal',price: 0, free: true, color1: '#0f4c3a', color2: '#062a20', accent: '#e8c767'),
  ShopItem(id: 'cb_royal', type: _cb, fa: 'سرخ شاهی',  en: 'Royal Crimson',price: 800, rarity: 'rare', color1: '#7f1d1d', color2: '#2a0a0a', accent: '#fcd34d'),
  ShopItem(id: 'cb_persian', type: _cb, fa: 'نگارستان',  en: 'Persian Miniature',price: 1200, rarity: 'rare', color1: '#1e3a8a', color2: '#0b1739', accent: '#67e8f9'),
  ShopItem(id: 'cb_midnight', type: _cb, fa: 'کهکشان',  en: 'Nebula',price: 1500, rarity: 'rare', color1: '#1e1b4b', color2: '#020617', accent: '#c4b5fd'),
  ShopItem(id: 'cb_sunset', type: _cb, fa: 'شفق',  en: 'Aurora Dusk',price: 2000, rarity: 'rare', color1: '#c2410c', color2: '#4c0519', accent: '#fde68a'),
  ShopItem(id: 'cb_shah', type: _cb, fa: 'تخت جمشید',  en: 'Persepolis',bundleId: 'bundle_shah', rarity: 'legendary', color1: '#78350f', color2: '#1c0a00', accent: '#fde047'),
  ShopItem(id: 'cb_pari', type: _cb, fa: 'باغ بلورین',  en: 'Crystal Garden',bundleId: 'bundle_pari', rarity: 'legendary', color1: '#581c87', color2: '#1e0636', accent: '#f5d0fe'),
  ShopItem(id: 'bd_rookie', type: _bd, fa: 'جوانه',  en: 'Sprout',price: 0, free: true, emoji: '🌱'),
  ShopItem(id: 'bd_star', type: _bd, fa: 'ستاره زرین',  en: 'Golden Star',price: 600, rarity: 'rare', emoji: '⭐'),
  ShopItem(id: 'bd_spade', type: _bd, fa: 'پیک طلایی',  en: 'Golden Spade',price: 1000, rarity: 'rare', emoji: '♠️'),
  ShopItem(id: 'bd_crown', type: _bd, fa: 'تاج زرین',  en: 'Golden Crown',price: 2500, rarity: 'rare', emoji: '👑'),
  ShopItem(id: 'bd_legend', type: _bd, fa: 'قهرمان',  en: 'Champion',rarity: 'legendary', emoji: '🏆'),
  ShopItem(id: 'bd_shah', type: _bd, fa: 'عقاب شاهی',  en: 'Royal Eagle',bundleId: 'bundle_shah', rarity: 'legendary', emoji: '🔱'),
  ShopItem(id: 'bd_pari', type: _bd, fa: 'پروانه پری',  en: 'Fairy Butterfly',bundleId: 'bundle_pari', rarity: 'legendary', emoji: '🦋'),
  ShopItem(id: 'tb_classic', type: _tb, fa: 'نمد سبز کلاسیک',  en: 'Classic Green Felt',price: 0, free: true, color1: '#1c7a52', color2: '#0d4a30'),
  ShopItem(id: 'tb_blue', type: _tb, fa: 'نمد آبی',  en: 'Blue Felt',price: 0, free: true, color1: '#1f5f9c', color2: '#0c2f55'),
  ShopItem(id: 'tb_slate', type: _tb, fa: 'نمد خاکستری',  en: 'Slate Felt',price: 0, free: true, color1: '#4b5563', color2: '#1f2937'),
  ShopItem(id: 'tb_wine', type: _tb, fa: 'نمد زرشکی',  en: 'Wine Felt',price: 0, free: true, color1: '#8c2f46', color2: '#3d0f1c'),
  ShopItem(id: 'tb_emerald', type: _tb, fa: 'نمد زمردی',  en: 'Emerald Felt',price: 1200, rarity: 'rare', color1: '#0f9d73', color2: '#055040'),
  ShopItem(id: 'tb_sand', type: _tb, fa: 'نمد ماسه‌ای',  en: 'Desert Felt',price: 1800, rarity: 'rare', color1: '#b8893f', color2: '#5e3d12'),
  ShopItem(id: 'tb_night', type: _tb, fa: 'نمد شب',  en: 'Midnight Felt',price: 2500, rarity: 'rare', color1: '#27306b', color2: '#0a0f2e'),
  ShopItem(id: 'tb_shah', type: _tb, fa: 'نمد شاهی',  en: 'Royal Felt',bundleId: 'bundle_shah', rarity: 'legendary', color1: '#6d1a2a', color2: '#2d0710'),
  ShopItem(id: 'tb_pari', type: _tb, fa: 'نمد شبانه',  en: 'Twilight Felt',bundleId: 'bundle_pari', rarity: 'legendary', color1: '#3b1a63', color2: '#150629'),
  ShopItem(
      id: 'bundle_shah',
      type: 'bundle',
      fa: 'بسته دربار شاهی',
      en: 'Shah\'s Court Bundle',
      rarity: 'legendary',
      premiumPrice: 290000,
      emoji: '🎁',
      bundleItems: ['av_shah', 'fr_shah', 'cb_shah', 'tb_shah', 'bd_shah']),
  ShopItem(
      id: 'bundle_pari',
      type: 'bundle',
      fa: 'بسته باغ پریان',
      en: 'Pari Garden Bundle',
      rarity: 'legendary',
      premiumPrice: 290000,
      emoji: '🎁',
      bundleItems: ['av_pari', 'fr_pari', 'cb_pari', 'tb_pari', 'bd_pari']),
];

final shopItemById = <String, ShopItem>{for (final i in catalog) i.id: i};

String rarityFa(String rarity) {
  if (!AppLang.isFa) {
    return switch (rarity) {
      'common' => 'Common',
      'rare' => 'Rare',
      'epic' => 'Epic',
      'legendary' => 'Legendary',
      _ => rarity,
    };
  }
  return switch (rarity) {
    'common' => 'معمولی',
    'rare' => 'کمیاب',
    'epic' => 'حماسی',
    'legendary' => 'افسانه‌ای',
    _ => rarity,
  };
}

class CoinPack {
  final String id;
  final int coins;
  final int price;
  final int undiscounted;
  final double discount;
  const CoinPack(this.id, this.coins, this.price, this.undiscounted, this.discount);
}

const coinPacks = <CoinPack>[
  CoinPack('pack_1', 1000, 10000, 10000, 0),
  CoinPack('pack_2', 2500, 25000, 25000, 0),
  CoinPack('pack_3', 5500, 52250, 55000, 0.05),
  CoinPack('pack_4', 12000, 110400, 120000, 0.08),
  CoinPack('pack_5', 26000, 234000, 260000, 0.1),
  CoinPack('pack_6', 60000, 510000, 600000, 0.15),
];

const quickChat = <(String, String)>[
  ('q1', 'آفرین! 👏'),
  ('q2', 'بازی خوبی بود'),
  ('q3', 'عجله نکن 😅'),
  ('q4', 'حکم رو خوب انتخاب کردی'),
  ('q5', 'شانس آوردی 😎'),
  ('q6', 'ببخشید 🙏'),
  ('q7', '😂'),
  ('q8', '🔥'),
  ('q9', '😮'),
  ('q10', '👍'),
];

String quickChatText(String code) {
  for (final (id, fa) in quickChat) {
    if (id == code) return fa;
  }
  return code;
}
