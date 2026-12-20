import { db } from "@/db";
import { users } from "@/db/schema";
import { eq } from "drizzle-orm";
import { HttpError } from "./util";

// Moderation word lists (extend from the admin side / config in future). Short terms are matched as whole tokens.
const BAD_SUBSTR = [
  "fuck", "shit", "bitch", "nigg", "cunt", "rape", "nazi", "hitler", "isis", "whore", "slut", "asshole", "bastard",
  "porn", "pussy", "dickhead", "faggot", "terror", "killyou", "bomb",
  "مادرجنده", "حرامزاده", "جنده", "کیرم", "کصکش", "کسکش", "گاییدم", "پفیوز", "کثافت", "تروریست", "داعش", "نژادپرست", "بکشمت", "میکشمت", "ننه", "عنتر",
];
const BAD_TOKENS = ["kos", "kir", "kon", "sex", "dick", "fag", "کس", "کیر", "کون", "سکس"];

const LEET: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", $: "s", "!": "i" };

export function normalizeName(n: string) {
  return n.normalize("NFKC").trim().replace(/\s+/g, "_");
}

export function isOffensive(name: string): boolean {
  const lower = name.toLowerCase();
  const leeted = lower.replace(/[0-9@$!]/g, (c) => LEET[c] || c);
  const collapsed = leeted.replace(/[^\p{L}]/gu, "").replace(/(.)\1+/gu, "$1");
  const collapsedNoDedupe = leeted.replace(/[^\p{L}]/gu, "");
  for (const w of BAD_SUBSTR) if (collapsed.includes(w) || collapsedNoDedupe.includes(w)) return true;
  const tokens = lower.split(/[^\p{L}]+/u).filter(Boolean);
  const tokens2 = leeted.split(/[^\p{L}]+/u).filter(Boolean);
  return [...tokens, ...tokens2].some((t) => BAD_TOKENS.includes(t));
}

export function validateUsername(raw: unknown): { name: string; lower: string } {
  if (typeof raw !== "string") throw new HttpError(400, "name_invalid");
  const name = normalizeName(raw);
  if (name.length < 3 || name.length > 16) throw new HttpError(400, "name_length");
  if (!/^[\p{L}\p{N}_\u200c]+$/u.test(name)) throw new HttpError(400, "name_chars");
  if (/^[\d_]+$/.test(name)) throw new HttpError(400, "name_chars");
  if (isOffensive(name)) throw new HttpError(400, "name_offensive");
  return { name, lower: name.toLowerCase() };
}

export async function usernameTaken(lower: string) {
  const r = await db.select({ id: users.id }).from(users).where(eq(users.usernameLower, lower)).limit(1);
  return r.length > 0;
}
