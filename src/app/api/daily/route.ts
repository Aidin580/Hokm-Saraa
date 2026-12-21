import { db } from "@/db";
import { dailyClaims, users } from "@/db/schema";
import { grantItem, requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins } from "@/server/economy";
import { tehranDateKey, tehranDayStart } from "@/server/time";
import { HttpError, handler } from "@/server/util";
import { eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

/** Streak stage the user is on today: continues only if the last claim was today or yesterday, otherwise restarts at day 1. */
function currentStage(u: { dailyStage: number; lastDailyDate: string | null }, today: string): number {
  if (!u.lastDailyDate) return 0;
  const yesterday = tehranDateKey(new Date(tehranDayStart().getTime() - 12 * 3600000));
  return u.lastDailyDate === today || u.lastDailyDate === yesterday ? u.dailyStage % 7 : 0;
}

export const GET = handler(async (req) => {
  const u = await requireUser(req);
  const cfg = await getConfig();
  const today = tehranDateKey();
  return { stage: currentStage(u, today), available: u.lastDailyDate !== today, rewards: cfg.daily, today };
});

/**
 * 7-day consecutive progression. Missing a whole Tehran day resets the streak to day 1.
 * One claim per Tehran calendar day: enforced by row lock + unique(user_id,date_key) + idempotent coin key.
 */
export const POST = handler(async (req) => {
  const user = await requireUser(req);
  const cfg = await getConfig();
  const today = tehranDateKey();
  return db.transaction(async (tx) => {
    const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
    if (u.lastDailyDate === today) throw new HttpError(409, "already_claimed");
    const stage = currentStage(u, today);
    const reward = cfg.daily[stage];
    await tx.insert(dailyClaims).values({ userId: u.id, dateKey: today, stage, coins: reward.coins, itemId: reward.item ?? null });
    await adjustCoins(tx, u.id, reward.coins, "daily_reward", `daily:${u.id}:${today}`);
    let itemNew = false;
    if (reward.item) itemNew = await grantItem(tx, u.id, reward.item, "daily");
    await tx.update(users).set({ dailyStage: (stage + 1) % 7, lastDailyDate: today }).where(eq(users.id, u.id));
    return { ok: true, stage, coins: reward.coins, item: reward.item ?? null, itemNew };
  });
});
