import { db } from "@/db";
import {
  auditLog, coinTransactions, dailyClaims, friendRequests, friendships, inventory,
  leaderboardRewards, lobbyMembers, lobbies, matchPlayers, notifications, reports,
  sessions, users, xpTransactions,
} from "@/db/schema";
import { createSession, hashPassword, meJson, requireUser, verifyPassword } from "@/server/auth";
import { HttpError, clientIp, handler, rateLimit, readJson, str } from "@/server/util";
import { and, eq, or } from "drizzle-orm";
import { createHash } from "node:crypto";

export const dynamic = "force-dynamic";
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/;

/** action: link (upgrade guest to permanent account) | login | logout */
export const POST = handler(async (req) => {
  const b = await readJson(req);
  const action = b.action;
  if (action === "login") {
    rateLimit(`login:${clientIp(req)}`, 10, 600000);
    const email = str(b.email, 254).toLowerCase();
    const [u] = await db.select().from(users).where(eq(users.email, email));
    if (!u || !u.passwordHash || !verifyPassword(str(b.password, 200), u.passwordHash)) throw new HttpError(401, "bad_credentials");
    return { token: await createSession(u.id), me: await meJson(u) };
  }
  const user = await requireUser(req);
  if (action === "link") {
    rateLimit(`link:${user.id}`, 5, 3600000);
    const email = str(b.email, 254).toLowerCase();
    const pw = str(b.password, 200);
    if (!EMAIL.test(email)) throw new HttpError(400, "bad_email");
    if (pw.length < 8) throw new HttpError(400, "weak_password");
    if (user.email) throw new HttpError(409, "already_linked");
    try {
      await db.update(users).set({ email, passwordHash: hashPassword(pw) }).where(eq(users.id, user.id));
    } catch (e) {
      if ((e as { code?: string }).code === "23505") throw new HttpError(409, "email_taken");
      throw e;
    }
    return { ok: true };
  }
  if (action === "logout") {
    const token = (req.headers.get("authorization") || "").slice(7).trim();
    await db.delete(sessions).where(eq(sessions.tokenHash, createHash("sha256").update(token).digest("hex")));
    return { ok: true };
  }
  if (action === "delete") {
    rateLimit(`delete:${user.id}`, 5, 3600000);
    // Email-linked accounts confirm with their password. Guests
    // confirm with the session itself (their only credential).
    if (user.email && user.passwordHash) {
      if (!verifyPassword(str(b.password, 200), user.passwordHash))
        throw new HttpError(401, "bad_credentials");
    }
    if (user.activeMatchId) throw new HttpError(409, "in_match");
    const uid = user.id;
    await db.transaction(async (tx) => {
      await tx.delete(sessions).where(eq(sessions.userId, uid));
      await tx.delete(notifications).where(eq(notifications.userId, uid));
      await tx.delete(friendships).where(or(eq(friendships.userLow, uid), eq(friendships.userHigh, uid)));
      await tx.delete(friendRequests).where(or(eq(friendRequests.fromId, uid), eq(friendRequests.toId, uid)));
      await tx.delete(inventory).where(eq(inventory.userId, uid));
      await tx.delete(dailyClaims).where(eq(dailyClaims.userId, uid));
      await tx.delete(leaderboardRewards).where(eq(leaderboardRewards.userId, uid));
      await tx.delete(coinTransactions).where(eq(coinTransactions.userId, uid));
      await tx.delete(xpTransactions).where(eq(xpTransactions.userId, uid));
      await tx.delete(reports).where(or(eq(reports.reporterId, uid), eq(reports.targetId, uid)));
      await tx.update(reports).set({ reviewedBy: null }).where(eq(reports.reviewedBy, uid));
      await tx.update(auditLog).set({ actorId: null }).where(eq(auditLog.actorId, uid));
      await tx.update(matchPlayers).set({ userId: null }).where(eq(matchPlayers.userId, uid));
      // Leave any lobbies: close empty ones, hand host to next member.
      const mem = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, uid));
      for (const m of mem) {
        await tx.delete(lobbyMembers).where(and(eq(lobbyMembers.lobbyId, m.lobbyId), eq(lobbyMembers.userId, uid)));
        const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, m.lobbyId));
        if (lb && lb.status === "open") {
          const rest = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.lobbyId, m.lobbyId)).orderBy(lobbyMembers.seat);
          if (!rest.length) await tx.update(lobbies).set({ status: "closed" }).where(eq(lobbies.id, m.lobbyId));
          else if (lb.hostId === uid) await tx.update(lobbies).set({ hostId: rest[0].userId }).where(eq(lobbies.id, m.lobbyId));
        }
      }
      await tx.delete(users).where(eq(users.id, uid));
    });
    return { ok: true };
  }
  throw new HttpError(400, "bad_action");
});
