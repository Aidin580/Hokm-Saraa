import { db } from "@/db";
import { friendships, notifications, users } from "@/db/schema";
import { meJson, requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { notify } from "@/server/notify";
import { handler, readJson } from "@/server/util";
import { tehranDateKey } from "@/server/time";
import { and, eq, isNull, or, sql } from "drizzle-orm";

export const dynamic = "force-dynamic";

/** Heartbeat + account snapshot. Also flips presence and notifies friends when the player comes online. */
export const GET = handler(async (req) => {
  const u = await requireUser(req, { allowSuspended: true });
  const wasAway = Date.now() - u.lastSeenAt.getTime() > 120000;
  await db.update(users).set({ lastSeenAt: new Date() }).where(eq(users.id, u.id));
  if (wasAway) {
    const fr = await db
      .select({ lo: friendships.userLow, hi: friendships.userHigh })
      .from(friendships)
      .where(or(eq(friendships.userLow, u.id), eq(friendships.userHigh, u.id)))
      .limit(50);
    for (const f of fr) await notify(db, f.lo === u.id ? f.hi : f.lo, "friend_online", { username: u.username, publicId: u.publicId });
  }
  const [{ n }] = await db
    .select({ n: sql<number>`count(*)::int` })
    .from(notifications)
    .where(and(eq(notifications.userId, u.id), isNull(notifications.readAt)));
  const cfg = await getConfig();
  return {
    me: await meJson(u),
    unread: n,
    dailyAvailable: u.lastDailyDate !== tehranDateKey(),
    serverNow: Date.now(),
    adReward: cfg.adReward,
    offlineFee: cfg.offlineFee,
    status: u.status,
  };
});

export const PATCH = handler(async (req) => {
  const u = await requireUser(req);
  const b = await readJson(req);
  const set: Partial<typeof users.$inferInsert> = {};
  if (b.lang === "fa" || b.lang === "en") set.lang = b.lang;
  if (b.notifPrefs && typeof b.notifPrefs === "object") {
    const allowed = ["friend_request", "friend_online", "invite", "result", "leaderboard", "announcement"];
    const next = { ...u.notifPrefs };
    for (const k of allowed) if (typeof (b.notifPrefs as Record<string, unknown>)[k] === "boolean") next[k] = (b.notifPrefs as Record<string, boolean>)[k];
    set.notifPrefs = next;
  }
  if (Object.keys(set).length) await db.update(users).set(set).where(eq(users.id, u.id));
  return { ok: true };
});


