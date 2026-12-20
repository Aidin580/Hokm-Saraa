import { db } from "@/db";
import { users } from "@/db/schema";
import { FREE_ITEMS, ITEM_MAP } from "@/lib/catalog";
import { createSession, ensureSeed, grantFreeItems, meJson } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins } from "@/server/economy";
import { usernameTaken, validateUsername } from "@/server/names";
import { eq } from "drizzle-orm";
import { HttpError, clientIp, handler, rateLimit, readJson } from "@/server/util";

export const dynamic = "force-dynamic";

/** Username availability check (also validates the offensive-word filter). */
export const GET = handler(async (req) => {
  rateLimit(`namecheck:${clientIp(req)}`, 60, 60000);
  const name = new URL(req.url).searchParams.get("name");
  const v = validateUsername(name);
  return { available: !(await usernameTaken(v.lower)) };
});

/** Creates an anonymous guest account (no phone/SMS). Returns a bearer token. */
export const POST = handler(async (req) => {
  rateLimit(`guest:${clientIp(req)}`, Number(process.env.GUEST_RATE_LIMIT) || 10, 3600000);
  await ensureSeed();
  const b = await readJson(req);
  const v = validateUsername(b.username);
  const avatar = String(b.avatar || "");
  if (!FREE_ITEMS.includes(avatar) || ITEM_MAP[avatar]?.type !== "avatar") throw new HttpError(400, "bad_avatar");
  const cfg = await getConfig();
  const lang = b.lang === "en" ? "en" : "fa";
  if (await usernameTaken(v.lower)) throw new HttpError(409, "name_taken");
  const out = await db.transaction(async (tx) => {
    const [u] = await tx.insert(users).values({ username: v.name, usernameLower: v.lower, avatar, lang }).returning();
    await grantFreeItems(tx, u.id);
    await adjustCoins(tx, u.id, cfg.startingCoins, "starting_coins", `start:${u.id}`);
    return u.id;
  }).catch((e) => {
    if ((e as { code?: string }).code === "23505") throw new HttpError(409, "name_taken");
    throw e;
  });
  const token = await createSession(out);
  const [fresh] = await db.select().from(users).where(eq(users.id, out));
  return { token, me: await meJson(fresh) };
});
