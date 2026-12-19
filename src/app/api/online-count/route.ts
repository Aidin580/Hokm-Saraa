
import { db } from "@/db";
import { users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { handler } from "@/server/util";
import { gt, sql } from "drizzle-orm";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => {
  await requireUser(req);

  const [{ count }] = await db
    .select({ count: sql<number>`count(*)::int` })
    .from(users)
    .where(gt(users.lastSeenAt, new Date(Date.now() - 45000)));

  return { count };
});
