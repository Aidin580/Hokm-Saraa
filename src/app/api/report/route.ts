import { db } from "@/db";
import { reports, users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { HttpError, handler, rateLimit, readJson } from "@/server/util";
import { and, eq, gt, sql } from "drizzle-orm";

export const dynamic = "force-dynamic";
const REPORT_CATEGORIES = ["cheating", "malicious", "username", "bug_exploit", "other"];

/** Reports only enter a moderation queue. Nobody is auto-punished; a moderator must review. */
export const POST = handler(async (req) => {
  const me = await requireUser(req);
  rateLimit(`report:${me.id}`, 10, 3600000);
  const b = await readJson(req);
  const cat = String(b.category);
  if (!REPORT_CATEGORIES.includes(cat)) throw new HttpError(400, "bad_category");
  const note = typeof b.note === "string" ? b.note.slice(0, 300) : null;
  const [t] = await db.select().from(users).where(eq(users.publicId, Number(b.publicId)));
  if (!t) throw new HttpError(404, "no_user");
  if (t.id === me.id) throw new HttpError(400, "self");
  const dup = await db
    .select({ id: reports.id })
    .from(reports)
    .where(and(eq(reports.reporterId, me.id), eq(reports.targetId, t.id), eq(reports.category, cat), gt(reports.createdAt, sql`now() - interval '1 hour'`)));
  if (!dup.length)
    await db.insert(reports).values({ reporterId: me.id, targetId: t.id, category: cat, note, matchId: Number.isInteger(b.matchId) ? (b.matchId as number) : null });
  return { ok: true };
});
