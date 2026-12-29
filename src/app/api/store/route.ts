import { db } from "@/db";
import { inventory, users } from "@/db/schema";
import { COIN_PACKS, FREE_ITEMS, ITEM_MAP } from "@/lib/catalog";
import { grantItem, requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins } from "@/server/economy";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => {
  const u = await requireUser(req);
  const cfg = await getConfig();
  // free items added to the catalog after the account was created are granted here (idempotent)
  await db.insert(inventory).values(FREE_ITEMS.map((itemId) => ({ userId: u.id, itemId, source: "free" }))).onConflictDoNothing();
  const owned = await db.select({ id: inventory.itemId }).from(inventory).where(eq(inventory.userId, u.id));
  return { owned: owned.map((o) => o.id), packs: COIN_PACKS, paymentsEnabled: cfg.paymentsEnabled, coins: u.coins };
});

const FIELD = { avatar: "avatar", frame: "frame", cardback: "cardBack", table: "tableSkin" } as const;
const DEFAULTS = { avatar: "av_cyrus", frame: "fr_basic", cardback: "cb_classic", table: "tb_classic" } as const;

export const POST = handler(async (req) => {
  const user = await requireUser(req);
  rateLimit(`store:${user.id}`, 30, 60000);
  const b = await readJson(req);
  const action = b.action;
  if (action === "purchase") {
    // Real-money packs no longer go through here: the client must run the marketplace
    // purchase and post the signed receipt to POST /api/store/bazaar, which is the only
    // place coins are credited. Bundles stay coin-only until Bazaar products exist for them.
    const cfg = await getConfig();
    if (!cfg.paymentsEnabled) throw new HttpError(403, "payments_disabled");
    throw new HttpError(409, "bazaar_flow_required");
  }
  const itemId = str(b.itemId, 40);
  const item = ITEM_MAP[itemId];
  if (!item) throw new HttpError(404, "no_item");
  if (action === "buy") {
    if (item.type === "bundle") throw new HttpError(403, "payments_disabled");
    if (item.price === null || item.bundleId) throw new HttpError(403, "not_for_sale");
    return db.transaction(async (tx) => {
      const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
      const has = await tx.select().from(inventory).where(eq(inventory.userId, u.id));
      if (has.some((h) => h.itemId === itemId)) throw new HttpError(409, "already_owned");
      if (item.price! > 0) await adjustCoins(tx, u.id, -item.price!, "store_purchase", `buy:${u.id}:${itemId}`, itemId);
      await grantItem(tx, u.id, itemId, "store");
      return { ok: true };
    });
  }
  if (action === "equip" || action === "unequip") {
    return db.transaction(async (tx) => {
      const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
      const has = await tx.select().from(inventory).where(eq(inventory.userId, u.id));
      if (!has.some((h) => h.itemId === itemId)) throw new HttpError(403, "not_owned");
      if (item.type === "bundle") throw new HttpError(400, "bad_item");
      if (item.type === "badge") {
        let badges = u.badges.filter((x) => x !== itemId);
        if (action === "equip") {
          badges = [...badges, itemId];
          if (badges.length > 3) badges = badges.slice(-3);
        }
        await tx.update(users).set({ badges }).where(eq(users.id, u.id));
      } else {
        const f = FIELD[item.type as keyof typeof FIELD];
        await tx.update(users).set({ [f]: action === "equip" ? itemId : DEFAULTS[item.type as keyof typeof DEFAULTS] }).where(eq(users.id, u.id));
      }
      return { ok: true };
    });
  }
  throw new HttpError(400, "bad_action");
});
