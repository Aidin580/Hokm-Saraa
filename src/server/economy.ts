import { db } from "@/db";
import { auditLog, coinTransactions, users, xpTransactions } from "@/db/schema";
import { and, eq, gte, sql } from "drizzle-orm";
import { HttpError } from "./util";

export type Tx = Parameters<Parameters<typeof db.transaction>[0]>[0];
export type DbOrTx = typeof db | Tx;

/**
 * Bounds row-lock and statement waits inside a transaction. A
 * holder frozen mid-transaction (throttled realtime process,
 * descheduled serverless invocation) must never park waiters
 * indefinitely: after 3s a lock wait fails with 55P03 and the
 * caller degrades (serve the stale view, retry the sweep on the
 * next poll) instead of hanging until the platform timeout.
 * SET LOCAL is transaction-scoped, so this is safe under
 * transaction-mode connection poolers too.
 */
export async function withLockTimeout(tx: Tx): Promise<void> {
  await tx.execute(sql`SET LOCAL lock_timeout = '3s'`);
  await tx.execute(sql`SET LOCAL statement_timeout = '20s'`);
}

/**
 * Atomically change a coin balance. Idempotent on `key`: a repeated key is a no-op (returns duplicate=true).
 * Must be called inside a transaction; throws 402 (rolling the transaction back) on insufficient funds.
 */
export async function adjustCoins(
  tx: DbOrTx,
  userId: number,
  delta: number,
  reason: string,
  key: string,
  ref?: string
): Promise<{ duplicate: boolean; balance?: number }> {
  if (!Number.isInteger(delta) || delta === 0) throw new HttpError(400, "bad_amount");
  const ins = await tx
    .insert(coinTransactions)
    .values({ userId, delta, reason, ref, idempotencyKey: key })
    .onConflictDoNothing({ target: coinTransactions.idempotencyKey })
    .returning({ id: coinTransactions.id });
  if (!ins.length) return { duplicate: true };
  const upd = await tx
    .update(users)
    .set({ coins: sql`${users.coins} + ${delta}` })
    .where(delta < 0 ? and(eq(users.id, userId), gte(users.coins, -delta)) : eq(users.id, userId))
    .returning({ coins: users.coins });
  if (!upd.length) throw new HttpError(402, "insufficient_coins");
  await tx.update(coinTransactions).set({ balanceAfter: upd[0].coins }).where(eq(coinTransactions.id, ins[0].id));
  return { duplicate: false, balance: upd[0].coins };
}

// ---- XP / levels (max level 100) ----
export const MAX_LEVEL = 100;
export const xpToNext = (level: number) => Math.round(60 + 12 * level + 0.35 * level * level);
export function levelFromXp(total: number): { level: number; into: number; need: number } {
  let level = 1;
  let rem = total;
  while (level < MAX_LEVEL && rem >= xpToNext(level)) {
    rem -= xpToNext(level);
    level++;
  }
  return { level, into: level >= MAX_LEVEL ? 0 : rem, need: level >= MAX_LEVEL ? 0 : xpToNext(level) };
}
export const totalXpForLevel = (lv: number) => {
  let t = 0;
  for (let l = 1; l < lv; l++) t += xpToNext(l);
  return t;
};

export async function grantXp(tx: DbOrTx, userId: number, amount: number, reason: string, key: string) {
  const [u] = await tx.select({ xp: users.xp, level: users.level }).from(users).where(eq(users.id, userId)).for("update");
  if (!u) throw new HttpError(404, "no_user");
  if (u.level >= MAX_LEVEL) return { gained: 0, level: u.level, before: u.level };
  const ins = await tx
    .insert(xpTransactions)
    .values({ userId, delta: amount, reason, idempotencyKey: key })
    .onConflictDoNothing({ target: xpTransactions.idempotencyKey })
    .returning({ id: xpTransactions.id });
  if (!ins.length) return { gained: 0, level: u.level, before: u.level };
  const total = u.xp + amount;
  const { level } = levelFromXp(total);
  await tx.update(users).set({ xp: level >= MAX_LEVEL ? totalXpForLevel(MAX_LEVEL) : total, level }).where(eq(users.id, userId));
  return { gained: amount, level, before: u.level };
}

export async function audit(tx: DbOrTx, actorId: number | null, action: string, target: string | null, detail?: unknown) {
  await tx.insert(auditLog).values({ actorId, action, target, detail: detail as never });
}
