import { db } from "@/db";
import { friendRequests, friendships, users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { notify } from "@/server/notify";
import { HttpError, handler, rateLimit, readJson } from "@/server/util";
import { and, eq, inArray, or } from "drizzle-orm";

export const dynamic = "force-dynamic";
const ONLINE_MS = 45000;

const card = (u: typeof users.$inferSelect) => ({
  publicId: u.publicId, username: u.username, avatar: u.avatar, frame: u.frame, level: u.level,
  online: Date.now() - u.lastSeenAt.getTime() < ONLINE_MS, inMatch: !!u.activeMatchId,
});

export const GET = handler(async (req) => {
  const me = await requireUser(req);
  const fs = await db.select().from(friendships).where(or(eq(friendships.userLow, me.id), eq(friendships.userHigh, me.id)));
  const ids = fs.map((f) => (f.userLow === me.id ? f.userHigh : f.userLow));
  const reqs = await db
    .select()
    .from(friendRequests)
    .where(and(eq(friendRequests.status, "pending"), or(eq(friendRequests.fromId, me.id), eq(friendRequests.toId, me.id))));
  const all = [...new Set([...ids, ...reqs.flatMap((r) => [r.fromId, r.toId])])].filter((i) => i !== me.id);
  const us = all.length ? await db.select().from(users).where(inArray(users.id, all)) : [];
  const byId = new Map(us.map((u) => [u.id, u]));
  return {
    friends: ids.map((i) => byId.get(i)!).filter(Boolean).map(card).sort((a, b) => Number(b.online) - Number(a.online)),
    incoming: reqs.filter((r) => r.toId === me.id).map((r) => card(byId.get(r.fromId)!)),
    outgoing: reqs.filter((r) => r.fromId === me.id).map((r) => card(byId.get(r.toId)!)),
  };
});

export const POST = handler(async (req) => {
  const me = await requireUser(req);
  const b = await readJson(req);
  const pid = Number(b.publicId);
  if (!Number.isInteger(pid)) throw new HttpError(400, "bad_input");
  const action = b.action;
  const [t] = await db.select().from(users).where(eq(users.publicId, pid));
  if (!t) throw new HttpError(404, "no_user");
  if (t.id === me.id) throw new HttpError(400, "self");
  const lo = Math.min(me.id, t.id), hi = Math.max(me.id, t.id);
  return db.transaction(async (tx) => {
    const isFriend = async () => (await tx.select().from(friendships).where(and(eq(friendships.userLow, lo), eq(friendships.userHigh, hi)))).length > 0;
    const makeFriends = async () => {
      await tx.insert(friendships).values({ userLow: lo, userHigh: hi }).onConflictDoNothing();
      await tx.delete(friendRequests).where(or(and(eq(friendRequests.fromId, me.id), eq(friendRequests.toId, t.id)), and(eq(friendRequests.fromId, t.id), eq(friendRequests.toId, me.id))));
    };
    switch (action) {
      case "request": {
        rateLimit(`freq:${me.id}`, 20, 3600000);
        if (await isFriend()) throw new HttpError(409, "already_friends");
        const rev = await tx.select().from(friendRequests).where(and(eq(friendRequests.fromId, t.id), eq(friendRequests.toId, me.id), eq(friendRequests.status, "pending")));
        if (rev.length) { await makeFriends(); return { ok: true, accepted: true }; }
        await tx.insert(friendRequests).values({ fromId: me.id, toId: t.id }).onConflictDoUpdate({
          target: [friendRequests.fromId, friendRequests.toId], set: { status: "pending", createdAt: new Date() },
        });
        await notify(tx, t.id, "friend_request", { username: me.username, publicId: me.publicId });
        return { ok: true };
      }
      case "accept": {
        const r = await tx.select().from(friendRequests).where(and(eq(friendRequests.fromId, t.id), eq(friendRequests.toId, me.id), eq(friendRequests.status, "pending")));
        if (!r.length) throw new HttpError(404, "no_request");
        await makeFriends();
        return { ok: true };
      }
      case "reject":
        await tx.delete(friendRequests).where(and(eq(friendRequests.fromId, t.id), eq(friendRequests.toId, me.id)));
        return { ok: true };
      case "cancel":
        await tx.delete(friendRequests).where(and(eq(friendRequests.fromId, me.id), eq(friendRequests.toId, t.id), eq(friendRequests.status, "pending")));
        return { ok: true };
      case "remove":
        await tx.delete(friendships).where(and(eq(friendships.userLow, lo), eq(friendships.userHigh, hi)));
        return { ok: true };
      default:
        throw new HttpError(400, "bad_action");
    }
  });
});
