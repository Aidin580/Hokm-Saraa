import crypto from "node:crypto";
import { db } from "@/db";
import { inventory, matches, notifications, sessions, storeItems, users } from "@/db/schema";
import { and, eq, gt } from "drizzle-orm";
import { CATALOG, FREE_ITEMS } from "@/lib/catalog";
import { cmpVersion, getConfig } from "./config";
import { DbOrTx, levelFromXp } from "./economy";
import { HttpError } from "./util";

export type User = typeof users.$inferSelect;

const sha = (s: string) => crypto.createHash("sha256").update(s).digest("hex");

let seeded: Promise<void> | null = null;
export function ensureSeed() {
  seeded ??= (async () => {
    await db
      .insert(storeItems)
      .values(
        CATALOG.map((c, i) => ({
          id: c.id, type: c.type, nameFa: c.fa, nameEn: c.en, price: c.price, bundleId: c.bundleId ?? null,
          premiumPrice: c.premiumPrice ?? null, rarity: c.rarity, data: c.data, sortOrder: i,
        }))
      )
      .onConflictDoNothing();
  })().catch((e) => {
    seeded = null;
    throw e;
  });
  return seeded;
}

export async function createSession(userId: number) {
  const token = crypto.randomBytes(32).toString("base64url");
  await db.insert(sessions).values({ userId, tokenHash: sha(token), expiresAt: new Date(Date.now() + 90 * 86400000) });
  return token;
}

export async function grantItem(tx: DbOrTx, userId: number, itemId: string, source: string) {
  const r = await tx.insert(inventory).values({ userId, itemId, source }).onConflictDoNothing().returning({ id: inventory.itemId });
  return r.length > 0;
}

export async function grantFreeItems(tx: DbOrTx, userId: number) {
  await tx.insert(inventory).values(FREE_ITEMS.map((itemId) => ({ userId, itemId, source: "free" }))).onConflictDoNothing();
}

export async function currentUser(req: Request): Promise<User | null> {
  const h = req.headers.get("authorization") || "";
  const token = h.startsWith("Bearer ") ? h.slice(7).trim() : "";
  if (!token || token.length > 100) return null;
  const rows = await db
    .select({ u: users })
    .from(sessions)
    .innerJoin(users, eq(users.id, sessions.userId))
    .where(and(eq(sessions.tokenHash, sha(token)), gt(sessions.expiresAt, new Date())))
    .limit(1);
  return rows[0]?.u ?? null;
}

export function effectiveStatus(u: User): "active" | "suspended" | "banned" {
  if (u.status === "active") return "active";
  if (u.statusUntil && u.statusUntil.getTime() < Date.now()) return "active";
  return u.status as "suspended" | "banned";
}

export async function requireUser(req: Request, opts: { allowSuspended?: boolean } = {}): Promise<User> {
  await ensureSeed();
  const u = await currentUser(req);
  if (!u) throw new HttpError(401, "unauthorized");
  const st = effectiveStatus(u);
  if (st !== "active" && !opts.allowSuspended)
    throw new HttpError(403, "account_" + st, { until: u.statusUntil?.toISOString() ?? null });
  return u;
}

export function requireRole(u: User, role: "moderator" | "admin") {
  const ok = role === "moderator" ? u.role === "moderator" || u.role === "admin" : u.role === "admin";
  if (!ok) throw new HttpError(403, "forbidden");
}

/** Gate for any online-play operation. */
export async function requireOnlineAccess(req: Request, u: User) {
  const cfg = await getConfig();
  if (cfg.maintenance) throw new HttpError(503, "maintenance");
  const v = req.headers.get("x-app-version") || "0.0.0";
  if (cmpVersion(v, cfg.minVersion) < 0) throw new HttpError(426, "update_required", { minVersion: cfg.minVersion });
  const now = Date.now();
  if (u.onlineBanUntil && u.onlineBanUntil.getTime() > now)
    throw new HttpError(403, "online_restricted", { until: u.onlineBanUntil.toISOString(), reason: "leave" });
  if (u.restrictedUntil && u.restrictedUntil.getTime() > now)
    throw new HttpError(403, "online_restricted", { until: u.restrictedUntil.toISOString(), reason: "moderation" });
}

export function hashPassword(pw: string) {
  const salt = crypto.randomBytes(16);
  const h = crypto.scryptSync(pw, salt, 64);
  return `${salt.toString("hex")}:${h.toString("hex")}`;
}
export function verifyPassword(pw: string, stored: string) {
  const [s, h] = stored.split(":");
  if (!s || !h) return false;
  const x = crypto.scryptSync(pw, Buffer.from(s, "hex"), 64);
  return crypto.timingSafeEqual(x, Buffer.from(h, "hex"));
}

/** Self-healing activeMatchId: the stored pointer can outlive its
 *  match when a settle seat rolls back (per-seat savepoint), which
 *  strands the player in_match forever — resume banner stuck and
 *  lobby entry blocked long after the match finished in DB.
 *  Validate against the matches table on read: a missing or
 *  non-running pointer is cleared and reported as null. */
export async function liveActiveMatchId(
  userId: number,
  activeMatchId: number | null,
): Promise<number | null> {
  if (activeMatchId == null) return null;
  const [m] = await db
    .select({ status: matches.status })
    .from(matches)
    .where(eq(matches.id, activeMatchId))
    .limit(1);
  if (m && m.status === "running") return activeMatchId;
  await db
    .update(users)
    .set({ activeMatchId: null })
    .where(eq(users.id, userId))
    .catch(() => {});
  return null;
}

export async function meJson(u: User) {
  const cfg = await getConfig();
  const lv = levelFromXp(u.xp);
  const now = Date.now();
  const freeAvail =
    u.freeNameChanges === 0 ||
    (!!u.lastFreeNameChangeAt && now - u.lastFreeNameChangeAt.getTime() >= cfg.usernameChangeFreeDays * 86400000);
  const nextFreeAt =
    freeAvail || !u.lastFreeNameChangeAt ? null : u.lastFreeNameChangeAt.getTime() + cfg.usernameChangeFreeDays * 86400000;
  return {
    id: u.id,
    publicId: u.publicId,
    username: u.username,
    avatar: u.avatar,
    frame: u.frame,
    cardBack: u.cardBack,
    tableSkin: u.tableSkin,
    badges: u.badges,
    coins: u.coins,
    xp: u.xp,
    level: u.level,
    levelProgress: { into: lv.into, need: lv.need },
    wins: u.wins,
    matches: u.matches,
    role: u.role,
    lang: u.lang,
    notifPrefs: u.notifPrefs,
    activeMatchId: await liveActiveMatchId(u.id, u.activeMatchId),
    onlineBanUntil: u.onlineBanUntil && u.onlineBanUntil.getTime() > now ? u.onlineBanUntil.toISOString() : null,
    restrictedUntil: u.restrictedUntil && u.restrictedUntil.getTime() > now ? u.restrictedUntil.toISOString() : null,
    linked: !!u.email,
    email: u.email,
    nameChange: { free: freeAvail, nextFreeAt, cost: cfg.usernameChangeCost },
    createdAt: u.createdAt.toISOString(),
  };
}

export function publicProfile(u: User) {
  return {
    publicId: u.publicId,
    username: u.username,
    avatar: u.avatar,
    frame: u.frame,
    level: u.level,
    wins: u.wins,
    matches: u.matches,
    winPct: u.matches > 0 ? Math.round((u.wins * 1000) / u.matches) / 10 : 0,
    badges: u.badges,
  };
}

export { notifications };
