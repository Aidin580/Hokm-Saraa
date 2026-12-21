import { db } from "@/db";
import { adSessions } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adsCreditedToday } from "@/server/ads";
import { adjustCoins } from "@/server/economy";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { and, eq, sql } from "drizzle-orm";
import { randomUUID } from "node:crypto";

export const dynamic = "force-dynamic";

/**
 * Rewarded ads. The client NEVER credits itself.
 *  - start: creates a one-time nonce (sent to the ad SDK as the server-side-verification user/custom data).
 *  - complete: only honoured when adMode === "sandbox" (development without an ad network) and after the
 *    minimum watch time. In production (adMode === "server_callback") coins are credited solely by /api/ads/callback.
 */
export const POST = handler(async (req) => {
  const user = await requireUser(req);
  const b = await readJson(req);
  const cfg = await getConfig();
  if (b.action === "start") {
    rateLimit(`adstart:${user.id}`, 12, 60000);
    if ((await adsCreditedToday(db, user.id)) >= cfg.adDailyCap) throw new HttpError(429, "ad_daily_limit");
    const placement = ["result", "lowcoins"].includes(String(b.placement)) ? String(b.placement) : "home";
    const nonce = randomUUID();
    await db.insert(adSessions).values({ nonce, userId: user.id, placement });
    return { nonce, mode: cfg.adMode, minSeconds: cfg.adMinSeconds, reward: cfg.adReward };
  }
  if (b.action === "complete") {
    if (cfg.adMode !== "sandbox") throw new HttpError(403, "server_verification_required");
    const nonce = str(b.nonce, 64);
    return db.transaction(async (tx) => {
      if ((await adsCreditedToday(tx, user.id)) >= cfg.adDailyCap) throw new HttpError(429, "ad_daily_limit");
      const upd = await tx
        .update(adSessions)
        .set({ status: "credited", creditedAt: new Date(), coins: cfg.adReward })
        .where(
          and(
            eq(adSessions.nonce, nonce), eq(adSessions.userId, user.id), eq(adSessions.status, "started"),
            sql`${adSessions.startedAt} <= now() - (${cfg.adMinSeconds} * interval '1 second')`
          )
        )
        .returning({ nonce: adSessions.nonce });
      if (!upd.length) throw new HttpError(409, "ad_not_completed");
      const r = await adjustCoins(tx, user.id, cfg.adReward, "ad_reward", `ad:${nonce}`);
      return { ok: true, coins: cfg.adReward, balance: r.balance };
    });
  }
  throw new HttpError(400, "bad_action");
});
