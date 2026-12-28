import { db } from "@/db";
import { adSessions } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins } from "@/server/economy";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { and, eq, sql } from "drizzle-orm";
import { randomUUID } from "node:crypto";

export const dynamic = "force-dynamic";

/**
 * Rewarded ads. The client NEVER credits itself.
 *  - start: creates a one-time nonce (sent to the ad SDK as the server-side-verification user/custom data).
 *  - complete: only honoured when adMode === "sandbox" and after the
 *    minimum watch time. Tapsell has no S2S/callback product
 *    (support confirmed), so sandbox mode is the production mode;
 *    "server_callback" would credit solely via /api/ads/callback.
 * There is no daily cap on credited rewards (owner request); the
 * per-minute start rate-limit still brakes automated farming.
 */
export const POST = handler(async (req) => {
  const user = await requireUser(req);
  const b = await readJson(req);
  const cfg = await getConfig();
  if (b.action === "start") {
    rateLimit(`adstart:${user.id}`, 12, 60000);
    const placement = ["result", "lowcoins"].includes(String(b.placement)) ? String(b.placement) : "home";
    const nonce = randomUUID();
    await db.insert(adSessions).values({ nonce, userId: user.id, placement });
    return { nonce, mode: cfg.adMode, minSeconds: cfg.adMinSeconds, reward: cfg.adReward };
  }
  if (b.action === "complete") {
    if (cfg.adMode !== "sandbox") throw new HttpError(403, "server_verification_required");
    const nonce = str(b.nonce, 64);
    return db.transaction(async (tx) => {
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
