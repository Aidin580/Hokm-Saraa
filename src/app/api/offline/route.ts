import { db } from "@/db";
import { offlineFees, users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins } from "@/server/economy";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

/**
 * Offline-match entry fee (flat, burned: not paid to anybody). Idempotent per client-generated id.
 * `queued: true` is used when a fee was incurred while the device had no connection: it is settled on the next
 * sync, clamped to the available balance (the match already happened offline). No XP/coins are ever awarded for offline play.
 */
export const POST = handler(async (req) => {
  const user = await requireUser(req);
  rateLimit(`offline:${user.id}`, 60, 60000);
  const b = await readJson(req);
  const id = str(b.id, 64);
  if (!/^[A-Za-z0-9_-]{8,64}$/.test(id)) throw new HttpError(400, "bad_id");
  const cfg = await getConfig();
  return db.transaction(async (tx) => {
    const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
    const key = `offline:${u.id}:${id}`;
    let fee = cfg.offlineFee;
    if (b.queued === true) fee = Math.min(fee, u.coins);
    else if (u.coins < fee) throw new HttpError(402, "insufficient_coins", { fee });
    if (fee > 0) {
      const r = await adjustCoins(tx, u.id, -fee, "offline_fee", key);
      if (!r.duplicate) await tx.insert(offlineFees).values({ id: `${u.id}:${id}`, userId: u.id, coins: fee }).onConflictDoNothing();
    }
    const [f] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, u.id));
    return { ok: true, balance: f.coins, fee };
  });
});
