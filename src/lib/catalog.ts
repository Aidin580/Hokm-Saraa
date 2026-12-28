/** Static, pre-approved cosmetics catalog. Shared by the server (seed/validation) and the client (rendering, offline). */
export type ItemType = "avatar" | "frame" | "cardback" | "badge" | "table" | "bundle";
export interface CatalogItem {
  id: string;
  type: ItemType;
  fa: string;
  en: string;
  price: number | null; // coins; null = not sold for coins
  bundleId?: string; // exclusive to a bundle
  premiumPrice?: number; // IRT, future real-money (bundles only)
  rarity: "common" | "rare" | "epic" | "legendary";
  free?: boolean; // owned by everyone
  source?: string; // non-store source description
  data: Record<string, unknown>;
}

const av = (id: string, emoji: string, fa: string, en: string, g: [string, string], price: number | null, extra: Partial<CatalogItem> = {}): CatalogItem => ({
  id, type: "avatar", fa, en, price, rarity: price === 0 ? "common" : price && price >= 3000 ? "epic" : "rare", data: { emoji, g }, ...extra,
});
const fr = (id: string, fa: string, en: string, c: [string, string], glow: string, price: number | null, extra: Partial<CatalogItem> = {}): CatalogItem => ({
  id, type: "frame", fa, en, price, rarity: price === 0 ? "common" : price && price >= 3000 ? "epic" : "rare", data: { c, glow }, ...extra,
});
const cb = (id: string, fa: string, en: string, c: [string, string], accent: string, price: number | null, extra: Partial<CatalogItem> = {}): CatalogItem => ({
  id, type: "cardback", fa, en, price, rarity: price === 0 ? "common" : "rare", data: { c, accent }, ...extra,
});
const tb = (id: string, fa: string, en: string, felt: [string, string], price: number | null, extra: Partial<CatalogItem> = {}): CatalogItem => ({
  id, type: "table", fa, en, price, rarity: price === 0 ? "common" : "rare", data: { felt }, ...extra,
});
const bd = (id: string, emoji: string, fa: string, en: string, price: number | null, extra: Partial<CatalogItem> = {}): CatalogItem => ({
  id, type: "badge", fa, en, price, rarity: price === 0 ? "common" : "rare", data: { emoji }, ...extra,
});

export const CATALOG: CatalogItem[] = [
  av("av_cyrus", "🧔", "آقا", "Man", ["#c99a45", "#573a1c"], 0, { free: true }),
  av("av_tiger", "🌹", "خانم", "Lady", ["#fb923c", "#9a3412"], 0, { free: true }),
  av("av_ninja", "🧔", "آقا ۲", "Man 2", ["#475569", "#020617"], 500),
  av("av_khanom2", "🌸", "خانم ۲", "Lady 2", ["#c99a45", "#573a1c"], 500),
  av("av_eagle", "🧔", "لوتی", "Luti", ["#38bdf8", "#075985"], 1500),
  av("av_dragon", "🕶️", "داش‌مشتی", "Dash Mashti", ["#34d399", "#065f46"], 4000),
  av("av_fox", "⚔️", "جنگجو", "Warrior", ["#f59e0b", "#b45309"], 800),
  av("av_cat", "🥷", "نینجا", "Ninja", ["#60a5fa", "#1d4ed8"], 800),
  av("av_owl", "🧙", "جادوگر", "Wizard", ["#a78bfa", "#5b21b6"], 1000),
  av("av_wolf", "⚔️", "وزیر جنگ", "War Minister", ["#94a3b8", "#334155"], 1200),
  av("av_lion", "👑", "شاه داریوش", "King Darius", ["#fbbf24", "#b45309"], 2000),
  av("av_ayyar", "🗡️", "عیار", "Ayyar", ["#c99a45", "#573a1c"], 2500),
  av("av_nader", "⚔️", "نادرشاه", "Nader Shah", ["#9c7652", "#34251c"], 3500),
  av("av_artemis", "⚓", "آرتمیس", "Artemisia", ["#c99a45", "#573a1c"], 3500),
  av("av_shah", "👑", "کورش بزرگ", "Cyrus the Great", ["#fde047", "#a16207"], null, { bundleId: "bundle_shah", rarity: "legendary" }),
  av("av_pari", "🧚", "پری", "Fairy", ["#f0abfc", "#86198f"], null, { bundleId: "bundle_pari", rarity: "legendary" }),

  fr("fr_basic", "برنزی", "Bronze", ["#b87942", "#63351f"], "transparent", 0, { free: true }),
  fr("fr_silver", "نقره‌ای", "Silver", ["#f8fafc", "#65717c"], "#cbd5e1", null, { source: "daily3" }),
  fr("fr_gold", "طلایی", "Gold", ["#fff0a5", "#80520e"], "#fbbf24", null, { source: "daily7" }),
  fr("fr_emerald", "زمردی", "Emerald", ["#6ee7b7", "#047857"], "#34d399", 2500),
  fr("fr_ruby", "یاقوتی", "Ruby", ["#fda4af", "#be123c"], "#fb7185", 4000),
  fr("fr_weekly", "شعله‌ی بنفش", "Violet Flame", ["#67e8f9", "#7c3aed"], "#a78bfa", 3500, { rarity: "epic" }),
  fr("fr_champion", "قهرمان هفته", "Weekly Champion", ["#fef08a", "#dc2626"], "#f97316", null, { source: "weekly", rarity: "epic" }),
  fr("fr_shah", "شمشیر و پرچم", "Royal Banner", ["#fef08a", "#92400e"], "#fde047", null, { bundleId: "bundle_shah", rarity: "legendary" }),
  fr("fr_pari", "شکوفه‌ی پری", "Pari Blossom", ["#fbcfe8", "#7e22ce"], "#e879f9", null, { bundleId: "bundle_pari", rarity: "legendary" }),
  fr("fr_arcane", "رازآلود", "Arcane", ["#a78bfa", "#5b21b6"], "#a78bfa", 1800),
  fr("fr_woodland", "جنگلی", "Woodland", ["#86a96b", "#315b36"], "#86a96b", 1800),
  fr("fr_celestial", "آسمانی", "Celestial", ["#f8df9b", "#8ba6e8"], "#f8df9b", 2800),
  fr("fr_royal_blue", "آبی سلطنتی", "Royal Blue", ["#8cb9ed", "#253d79"], "#8cb9ed", 2200),
  fr("fr_laurel", "برگ‌بو", "Laurel", ["#c9ad68", "#536b3b"], "#c9ad68", 1600),
  fr("fr_ice", "کریستال یخی", "Ice Crystal", ["#b8efff", "#568db8"], "#b8efff", 2800),
  fr("fr_dragon", "اژدها", "Dragon", ["#e2a35c", "#782b23"], "#e2a35c", 3500),
  fr("fr_mage", "جادوگر", "Mage", ["#c2a1ed", "#49316d"], "#c2a1ed", 3000),

  cb("cb_classic", "کلاسیک حکم‌سرا", "Hokm Sara Classic", ["#0f4c3a", "#062a20"], "#e8c767", 0, { free: true }),
  cb("cb_royal", "سلطنتی", "Royal", ["#7f1d1d", "#2a0a0a"], "#fcd34d", 800),
  cb("cb_persian", "نگارگری", "Persian Tile", ["#1e3a8a", "#0b1739"], "#67e8f9", 1200),
  cb("cb_midnight", "نیمه‌شب", "Midnight", ["#1e1b4b", "#020617"], "#c4b5fd", 1500),
  cb("cb_sunset", "غروب", "Sunset", ["#c2410c", "#4c0519"], "#fde68a", 2000),
  cb("cb_shah", "دربار شاهی", "Shah's Court", ["#78350f", "#1c0a00"], "#fde047", null, { bundleId: "bundle_shah", rarity: "legendary" }),
  cb("cb_pari", "باغ پریان", "Pari Garden", ["#581c87", "#1e0636"], "#f5d0fe", null, { bundleId: "bundle_pari", rarity: "legendary" }),

  bd("bd_rookie", "🌱", "تازه‌کار", "Rookie", 0, { free: true }),
  bd("bd_star", "⭐", "ستاره", "Star", 600),
  bd("bd_spade", "♠️", "پیک", "Spade", 1000),
  bd("bd_crown", "👑", "تاج", "Crown", 2500),
  bd("bd_legend", "🏆", "اسطوره", "Legend", null, { source: "lifetime", rarity: "legendary" }),
  bd("bd_shah", "🔱", "شاهی", "Royal", null, { bundleId: "bundle_shah", rarity: "legendary" }),
  bd("bd_pari", "🦋", "پری", "Pari", null, { bundleId: "bundle_pari", rarity: "legendary" }),

  { id: "tb_classic", type: "table", fa: "نمد سبز کلاسیک", en: "Classic Green Felt", price: 0, rarity: "common", free: true, data: { felt: ["#1c7a52", "#0d4a30"] } },
  tb("tb_blue", "نمد آبی", "Blue Felt", ["#1f5f9c", "#0c2f55"], 0, { free: true }),
  tb("tb_slate", "نمد خاکستری", "Slate Felt", ["#4b5563", "#1f2937"], 0, { free: true }),
  tb("tb_wine", "نمد زرشکی", "Wine Felt", ["#8c2f46", "#3d0f1c"], 0, { free: true }),
  tb("tb_emerald", "نمد زمردی", "Emerald Felt", ["#0f9d73", "#055040"], 1200),
  tb("tb_sand", "نمد ماسه‌ای", "Desert Felt", ["#b8893f", "#5e3d12"], 1800),
  tb("tb_night", "نمد شب", "Midnight Felt", ["#27306b", "#0a0f2e"], 2500),
  { id: "bundle_shah", type: "bundle", fa: "بسته دربار شاهی", en: "Shah's Court Bundle", price: null, premiumPrice: 69000, rarity: "legendary", data: { items: ["av_shah", "fr_shah", "cb_shah", "bd_shah"] } },
  { id: "bundle_pari", type: "bundle", fa: "بسته باغ پریان", en: "Pari Garden Bundle", price: null, premiumPrice: 69000, rarity: "legendary", data: { items: ["av_pari", "fr_pari", "cb_pari", "bd_pari"] } },
];

export const ITEM_MAP: Record<string, CatalogItem> = Object.fromEntries(CATALOG.map((i) => [i.id, i]));
export const FREE_ITEMS = CATALOG.filter((i) => i.free).map((i) => i.id);

export const COIN_PACK_BASE_RATE = 10; // IRT per coin (undiscounted)
export const COIN_PACKS = [
  { id: "pack_1", coins: 1000, discount: 0 },
  { id: "pack_2", coins: 2500, discount: 0 },
  { id: "pack_3", coins: 5500, discount: 0.1 },
  { id: "pack_4", coins: 12000, discount: 0.15 },
  { id: "pack_5", coins: 26000, discount: 0.2 },
  { id: "pack_6", coins: 50000, discount: 0.25 }, // largest pack: 50k coins, always 25% off
].map((p) => ({ ...p, undiscounted: p.coins * COIN_PACK_BASE_RATE, price: Math.round(p.coins * COIN_PACK_BASE_RATE * (1 - p.discount)) }));

// Trendy Iranian community slang (owner request), mirrored in
// native/lib/core/shop_catalog.dart. Ids unchanged (protocol).
export const QUICK_CHAT = [
  { id: "q1", fa: "دمت گرم 🔥", en: "Nice play! 🔥" },
  { id: "q2", fa: "دست مریزاد 👏", en: "Well done 👏" },
  { id: "q3", fa: "چاییت یخ کرد 🍵", en: "Your tea went cold 🍵" },
  { id: "q4", fa: "چه حکمی کردی 👑", en: "What a trump choice 👑" },
  { id: "q5", fa: "ورق باهات یار بود 😎", en: "Cards were with you 😎" },
  { id: "q6", fa: "چاکریم 🙏", en: "Pardon me 🙏" },
  { id: "q7", fa: "قهوه‌خونه ترکید 😂", en: "Cafe's cracking up 😂" },
  { id: "q8", fa: "صفا داره ☕", en: "Cozy vibes ☕" },
  { id: "q9", fa: "مرام داری 🌹", en: "Pure class 🌹" },
  { id: "q10", fa: "رو چشمه 👌", en: "Gladly 👌" },
];

// Server filler bots: name + portrait pairs, gender-matched
// (male names ↔ male portraits, female names ↔ female ones).
// Previously the lobby picked a random name and a random free
// avatar independently, so e.g. "Shirin" could wear the male
// portrait and "Dariush" the female one (device report).
export const SERVER_BOTS: { name: string; avatar: string }[] = [
  { name: "Bahram", avatar: "av_wolf" },
  { name: "Arash", avatar: "av_bear" },
  { name: "Kaveh", avatar: "av_lion" },
  { name: "Dariush", avatar: "av_dragon" },
  { name: "Babak", avatar: "av_fox" },
  { name: "Shirin", avatar: "av_tiger" },
  { name: "Mehrnoosh", avatar: "av_khanom2" },
  { name: "Roxana", avatar: "av_artemis" },
  { name: "Niloufar", avatar: "av_cat" },
  { name: "Parvaneh", avatar: "av_pari" },
];
export const SERVER_BOT_NAMES = SERVER_BOTS.map((b) => b.name);
