import { db } from "@/db";
import { friendRequests, friendships, users } from "@/db/schema";
import { publicProfile, requireUser } from "@/server/auth";
import { HttpError, handler } from "@/server/util";
import { and, eq, or } from "drizzle-orm";

export const dynamic = "force-dynamic";

/** Public profile: never exposes coins, e-mail, role or any private data. */
export const GET = handler(async (req, ctx) => {
  const me = await requireUser(req);
  const { id } = await ctx.params;
  const pid = Number(id);
  if (!Number.isInteger(pid)) throw new HttpError(400, "bad_input");
  const [u] = await db.select().from(users).where(eq(users.publicId, pid));
  if (!u) throw new HttpError(404, "no_user");
  let relation: "self" | "friend" | "pending_out" | "pending_in" | "none" = "none";
  if (u.id === me.id) relation = "self";
  else {
    const lo = Math.min(me.id, u.id), hi = Math.max(me.id, u.id);
    if ((await db.select().from(friendships).where(and(eq(friendships.userLow, lo), eq(friendships.userHigh, hi)))).length) relation = "friend";
    else {
      const rq = await db.select().from(friendRequests).where(and(eq(friendRequests.status, "pending"), or(and(eq(friendRequests.fromId, me.id), eq(friendRequests.toId, u.id)), and(eq(friendRequests.fromId, u.id), eq(friendRequests.toId, me.id)))));
      if (rq.length) relation = rq[0].fromId === me.id ? "pending_out" : "pending_in";
    }
  }
  return { profile: publicProfile(u), relation };
});
