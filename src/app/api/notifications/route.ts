import { db } from "@/db";
import { notifications } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { HttpError, handler, readJson } from "@/server/util";
import { and, desc, eq, isNull } from "drizzle-orm";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => {
  const u = await requireUser(req);
  const rows = await db.select().from(notifications).where(eq(notifications.userId, u.id)).orderBy(desc(notifications.createdAt)).limit(50);
  return { items: rows.map((r) => ({ id: r.id, category: r.category, data: r.data, read: !!r.readAt, at: r.createdAt.toISOString() })) };
});

export const POST = handler(async (req) => {
  const u = await requireUser(req);
  const b = await readJson(req);
  if (b.action === "readAll") {
    await db.update(notifications).set({ readAt: new Date() }).where(and(eq(notifications.userId, u.id), isNull(notifications.readAt)));
    return { ok: true };
  }
  if (b.action === "read" && Number.isInteger(b.id)) {
    await db.update(notifications).set({ readAt: new Date() }).where(and(eq(notifications.userId, u.id), eq(notifications.id, b.id as number)));
    return { ok: true };
  }
  throw new HttpError(400, "bad_action");
});
