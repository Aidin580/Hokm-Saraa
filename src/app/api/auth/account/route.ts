import { db } from "@/db";
import { sessions, users } from "@/db/schema";
import { createSession, hashPassword, meJson, requireUser, verifyPassword } from "@/server/auth";
import { HttpError, clientIp, handler, rateLimit, readJson, str } from "@/server/util";
import { eq } from "drizzle-orm";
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
  throw new HttpError(400, "bad_action");
});
