/// Shop catalog — Dart port of src/lib/catalog.ts (fa names only).
/// Prices mirror the server catalog exactly (null = not sold for coins).

class ShopItem {
  final String id;
  final String type; // avatar | frame | cardback | badge | table | bundle
  final String fa;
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
}

const _av = 'avatar';
const _fr = 'frame';
const _cb = 'cardback';
const _bd = 'badge';
const _tb = 'table';

const catalog = <ShopItem>[
  ShopItem(id: 'av_cyrus', type: _av, fa: 'آقا', price: 0, free: true, emoji: '🧔'),
  ShopItem(id: 'av_tiger', type: _av, fa: 'خانم', price: 0, free: true, emoji: '🌹'),
  ShopItem(id: 'av_ninja', type: _av, fa: 'آقا ۲', price: 500, rarity: 'rare', emoji: '🧔'),
  ShopItem(id: 'av_khanom2', type: _av, fa: 'خانم ۲', price: 500, rarity: 'rare', emoji: '🌸'),
  ShopItem(id: 'av_eagle', type: _av, fa: 'لوتی', price: 1500, rarity: 'rare', emoji: '🧔'),
  ShopItem(id: 'av_dragon', type: _av, fa: 'داش‌مشتی', price: 4000, rarity: 'epic', emoji: '🕶️'),
  ShopItem(id: 'av_fox', type: _av, fa: 'جنگجو', price: 800, rarity: 'rare', emoji: '⚔️'),
  ShopItem(id: 'av_cat', type: _av, fa: 'نینجا', price: 800, rarity: 'rare', emoji: '🥷'),
  ShopItem(id: 'av_owl', type: _av, fa: 'جادوگر', price: 1000, rarity: 'rare', emoji: '🧙'),
  ShopItem(id: 'av_wolf', type: _av, fa: 'وزیر جنگ', price: 1200, rarity: 'rare', emoji: '⚔️'),
  ShopItem(id: 'av_lion', type: _av, fa: 'شاه داریوش', price: 2000, rarity: 'rare', emoji: '👑'),
  ShopItem(id: 'av_ayyar', type: _av, fa: 'عیار', price: 2500, rarity: 'rare', emoji: '🗡️'),
  ShopItem(id: 'av_nader', type: _av, fa: 'نادرشاه', price: 3500, rarity: 'epic', emoji: '⚔️'),
  ShopItem(id: 'av_artemis', type: _av, fa: 'آرتمیس', price: 3500, rarity: 'epic', emoji: '⚓'),
  ShopItem(id: 'av_shah', type: _av, fa: 'کورش بزرگ', bundleId: 'bundle_shah', rarity: 'legendary', emoji: '👑'),
  ShopItem(id: 'av_pari', type: _av, fa: 'پری', bundleId: 'bundle_pari', rarity: 'legendary', emoji: '🧚'),
  ShopItem(id: 'fr_basic', type: _fr, fa: 'برنزی', price: 0, free: true),
  ShopItem(id: 'fr_silver', type: _fr, fa: 'نقره‌ای', rarity: 'common'),
  ShopItem(id: 'fr_gold', type: _fr, fa: 'طلایی', rarity: 'common'),
  ShopItem(id: 'fr_emerald', type: _fr, fa: 'زمردی', price: 2500, rarity: 'rare'),
  ShopItem(id: 'fr_ruby', type: _fr, fa: 'یاقوتی', price: 4000, rarity: 'epic'),
  ShopItem(id: 'fr_weekly', type: _fr, fa: 'شعله‌ی بنفش', price: 3500, rarity: 'epic'),
  ShopItem(id: 'fr_champion', type: _fr, fa: 'قهرمان هفته', rarity: 'epic'),
  ShopItem(id: 'fr_shah', type: _fr, fa: 'شمشیر و پرچم', bundleId: 'bundle_shah', rarity: 'legendary'),
  ShopItem(id: 'fr_pari', type: _fr, fa: 'شکوفه‌ی پری', bundleId: 'bundle_pari', rarity: 'legendary'),
  ShopItem(id: 'fr_arcane', type: _fr, fa: 'رازآلود', price: 1800, rarity: 'rare'),
  ShopItem(id: 'fr_woodland', type: _fr, fa: 'جنگلی', price: 1800, rarity: 'rare'),
  ShopItem(id: 'fr_celestial', type: _fr, fa: 'آسمانی', price: 2800, rarity: 'rare'),
  ShopItem(id: 'fr_royal_blue', type: _fr, fa: 'آبی سلطنتی', price: 2200, rarity: 'rare'),
  ShopItem(id: 'fr_laurel', type: _fr, fa: 'برگ‌بو', price: 1600, rarity: 'rare'),
  ShopItem(id: 'fr_ice', type: _fr, fa: 'کریستال یخی', price: 2800, rarity: 'rare'),
  ShopItem(id: 'fr_dragon', type: _fr, fa: 'اژدها', price: 3500, rarity: 'epic'),
  ShopItem(id: 'fr_mage', type: _fr, fa: 'جادوگر', price: 3000, rarity: 'rare'),
  ShopItem(id: 'cb_classic', type: _cb, fa: 'کلاسیک حکم‌سرا', price: 0, free: true, color1: '#0f4c3a', color2: '#062a20', accent: '#e8c767'),
  ShopItem(id: 'cb_royal', type: _cb, fa: 'سلطنتی', price: 800, rarity: 'rare', color1: '#7f1d1d', color2: '#2a0a0a', accent: '#fcd34d'),
  ShopItem(id: 'cb_persian', type: _cb, fa: 'نگارگری', price: 1200, rarity: 'rare', color1: '#1e3a8a', color2: '#0b1739', accent: '#67e8f9'),
  ShopItem(id: 'cb_midnight', type: _cb, fa: 'نیمه‌شب', price: 1500, rarity: 'rare', color1: '#1e1b4b', color2: '#020617', accent: '#c4b5fd'),
  ShopItem(id: 'cb_sunset', type: _cb, fa: 'غروب', price: 2000, rarity: 'rare', color1: '#c2410c', color2: '#4c0519', accent: '#fde68a'),
  ShopItem(id: 'cb_shah', type: _cb, fa: 'دربار شاهی', bundleId: 'bundle_shah', rarity: 'legendary', color1: '#78350f', color2: '#1c0a00', accent: '#fde047'),
  ShopItem(id: 'cb_pari', type: _cb, fa: 'باغ پریان', bundleId: 'bundle_pari', rarity: 'legendary', color1: '#581c87', color2: '#1e0636', accent: '#f5d0fe'),
  ShopItem(id: 'bd_rookie', type: _bd, fa: 'تازه‌کار', price: 0, free: true, emoji: '🌱'),
  ShopItem(id: 'bd_star', type: _bd, fa: 'ستاره', price: 600, rarity: 'rare', emoji: '⭐'),
  ShopItem(id: 'bd_spade', type: _bd, fa: 'پیک', price: 1000, rarity: 'rare', emoji: '♠️'),
  ShopItem(id: 'bd_crown', type: _bd, fa: 'تاج', price: 2500, rarity: 'rare', emoji: '👑'),
  ShopItem(id: 'bd_legend', type: _bd, fa: 'اسطوره', rarity: 'legendary', emoji: '🏆'),
  ShopItem(id: 'bd_shah', type: _bd, fa: 'شاهی', bundleId: 'bundle_shah', rarity: 'legendary', emoji: '🔱'),
  ShopItem(id: 'bd_pari', type: _bd, fa: 'پری', bundleId: 'bundle_pari', rarity: 'legendary', emoji: '🦋'),
  ShopItem(id: 'tb_classic', type: _tb, fa: 'نمد سبز کلاسیک', price: 0, free: true, color1: '#1c7a52', color2: '#0d4a30'),
  ShopItem(id: 'tb_blue', type: _tb, fa: 'نمد آبی', price: 0, free: true, color1: '#1f5f9c', color2: '#0c2f55'),
  ShopItem(id: 'tb_slate', type: _tb, fa: 'نمد خاکستری', price: 0, free: true, color1: '#4b5563', color2: '#1f2937'),
  ShopItem(id: 'tb_wine', type: _tb, fa: 'نمد زرشکی', price: 0, free: true, color1: '#8c2f46', color2: '#3d0f1c'),
  ShopItem(id: 'tb_emerald', type: _tb, fa: 'نمد زمردی', price: 1200, rarity: 'rare', color1: '#0f9d73', color2: '#055040'),
  ShopItem(id: 'tb_sand', type: _tb, fa: 'نمد ماسه‌ای', price: 1800, rarity: 'rare', color1: '#b8893f', color2: '#5e3d12'),
  ShopItem(id: 'tb_night', type: _tb, fa: 'نمد شب', price: 2500, rarity: 'rare', color1: '#27306b', color2: '#0a0f2e'),
  ShopItem(id: 'tb_shah', type: _tb, fa: 'نمد شاهی', bundleId: 'bundle_shah', rarity: 'legendary', color1: '#6d1a2a', color2: '#2d0710'),
  ShopItem(id: 'tb_pari', type: _tb, fa: 'نمد شبانه', bundleId: 'bundle_pari', rarity: 'legendary', color1: '#3b1a63', color2: '#150629'),
  ShopItem(
      id: 'bundle_shah',
      type: 'bundle',
      fa: 'بسته دربار شاهی',
      rarity: 'legendary',
      premiumPrice: 290000,
      emoji: '🎁',
      bundleItems: ['av_shah', 'fr_shah', 'cb_shah', 'tb_shah', 'bd_shah']),
  ShopItem(
      id: 'bundle_pari',
      type: 'bundle',
      fa: 'بسته باغ پریان',
      rarity: 'legendary',
      premiumPrice: 290000,
      emoji: '🎁',
      bundleItems: ['av_pari', 'fr_pari', 'cb_pari', 'tb_pari', 'bd_pari']),
];

final shopItemById = <String, ShopItem>{for (final i in catalog) i.id: i};

String rarityFa(String rarity) => switch (rarity) {
      'common' => 'معمولی',
      'rare' => 'کمیاب',
      'epic' => 'حماسی',
      'legendary' => 'افسانه‌ای',
      _ => rarity,
    };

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
