import { adSessions } from "@/db/schema";
import { and, eq, gte, sql } from "drizzle-orm";
import { tehranDayStart } from "@/server/time";
import type { db } from "@/db";

type Tx = Pick<typeof db, "select">;

/** Number of ad rewards already credited to the user today (Tehran day). */
export async function adsCreditedToday(tx: Tx, userId: number): Promise<number> {
  const [r] = await tx
    .select({ n: sql<number>`count(*)::int` })
    .from(adSessions)
    .where(and(eq(adSessions.userId, userId), eq(adSessions.status, "credited"), gte(adSessions.creditedAt, tehranDayStart())));
  return r?.n ?? 0;
}
