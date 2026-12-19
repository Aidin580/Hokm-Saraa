import { db } from "@/db";
import { users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins, audit } from "@/server/economy";
import { validateUsername } from "@/server/names";
import { HttpError, handler, rateLimit, readJson } from "@/server/util";
import { eq } from "drizzle-orm";
import { randomUUID } from "node:crypto";

export const dynamic = "force-dynamic";

/**
 * Username change policy: first change free; afterwards one free change every 7 days;
 * earlier changes cost coins and do NOT reset the free-change schedule. Old name is released immediately.
 */
export const POST = handler(async (req) => {
  const user = await requireUser(req);
  rateLimit(`uname:${user.id}`, 5, 3600000);
  const v = validateUsername((await readJson(req)).name);
  const cfg = await getConfig();
  return db
    .transaction(async (tx) => {
      const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
      if (v.lower === u.usernameLower) {
        await tx.update(users).set({ username: v.name }).where(eq(users.id, u.id)); // case-only change is free
        return { ok: true, paid: false };
      }
      const now = Date.now();
      const free =
        u.freeNameChanges === 0 ||
        (!!u.lastFreeNameChangeAt && now - u.lastFreeNameChangeAt.getTime() >= cfg.usernameChangeFreeDays * 86400000);
      const patch: Partial<typeof users.$inferInsert> = { username: v.name, usernameLower: v.lower, lastNameChangeAt: new Date() };
      if (free) {
        patch.freeNameChanges = u.freeNameChanges + 1;
        patch.lastFreeNameChangeAt = new Date();
      } else {
        await adjustCoins(tx, u.id, -cfg.usernameChangeCost, "username_change", `uname:${u.id}:${randomUUID()}`);
      }
      await tx.update(users).set(patch).where(eq(users.id, u.id));
      await audit(tx, u.id, "username_change", String(u.publicId), { from: u.username, to: v.name, paid: !free });
      return { ok: true, paid: !free };
    })
    .catch((e) => {
      if ((e as { code?: string }).code === "23505") throw new HttpError(409, "name_taken");
      throw e;
    });
});
