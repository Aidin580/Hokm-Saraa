import { notifications, users } from "@/db/schema";
import { eq } from "drizzle-orm";
import type { DbOrTx } from "./economy";

export type NotifCategory = "friend_request" | "friend_online" | "invite" | "result" | "leaderboard" | "announcement" | "system";

/**
 * Stores an in-game notification (respecting per-category preferences).
 * Push delivery (FCM) is intentionally an adapter hook: it stays disabled until Firebase credentials
 * are supplied via FCM_SERVICE_ACCOUNT_JSON (never committed).
 */
export async function notify(tx: DbOrTx, userId: number, category: NotifCategory, data: Record<string, unknown> = {}) {
  const [u] = await tx.select({ p: users.notifPrefs }).from(users).where(eq(users.id, userId)).limit(1);
  if (!u) return;
  if (category !== "system" && u.p && u.p[category] === false) return;
  await tx.insert(notifications).values({ userId, category, data });
}
