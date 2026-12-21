import { db } from "@/db";
import { adSessions } from "@/db/schema";
import { getConfig } from "@/server/config";
import { adsCreditedToday } from "@/server/ads";
import { adjustCoins } from "@/server/economy";
import { HttpError, handler, readJson, str } from "@/server/util";
import { and, eq } from "drizzle-orm";
import { createHmac, timingSafeEqual } from "node:crypto";

export const dynamic = "force-dynamic";

/**
 * Server-to-server reward verification endpoint for the ad network.
 * Body: { nonce, signature } where signature = hex(HMAC_SHA256(AD_CALLBACK_SECRET, nonce)).
 * The exact payload/signing scheme must be adapted to the chosen network (e.g. Tapsell SSV) once an account exists.
 */
export const POST = handler(async (req) => {
  const secret = process.env.AD_CALLBACK_SECRET;
  if (!secret) throw new HttpError(503, "not_configured");
  const b = await readJson(req);
  const nonce = str(b.nonce, 64);
  const sig = Buffer.from(str(b.signature, 128), "hex");
  const expect = createHmac("sha256", secret).update(nonce).digest();
  if (sig.length !== expect.length || !timingSafeEqual(sig, expect)) throw new HttpError(401, "bad_signature");
  const cfg = await getConfig();
  return db.transaction(async (tx) => {
    const [s] = await tx.select({ userId: adSessions.userId }).from(adSessions).where(and(eq(adSessions.nonce, nonce), eq(adSessions.status, "started")));
    if (s && (await adsCreditedToday(tx, s.userId)) >= cfg.adDailyCap) return { ok: true, capped: true };
    const upd = await tx
      .update(adSessions)
      .set({ status: "credited", creditedAt: new Date(), coins: cfg.adReward })
      .where(and(eq(adSessions.nonce, nonce), eq(adSessions.status, "started")))
      .returning({ userId: adSessions.userId });
    if (!upd.length) return { ok: true, duplicate: true };
    await adjustCoins(tx, upd[0].userId, cfg.adReward, "ad_reward", `ad:${nonce}`);
    return { ok: true };
  });
});
