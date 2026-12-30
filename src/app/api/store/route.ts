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
    const cfg = await getConfig();
    if (!cfg.paymentsEnabled) throw new HttpError(403, "payments_disabled");
    const market = str(b.market || "myket", 20);
    if (market !== "myket") throw new HttpError(400, "unsupported_market");
    const sku = str(b.sku, 64);
    const purchaseToken = str(b.purchaseToken, 256);
    if (!sku || !purchaseToken) throw new HttpError(400, "bad_purchase_payload");

    const pack = COIN_PACKS.find((p) => p.id === sku);
    const bundle = ITEM_MAP[sku]?.type === "bundle" ? ITEM_MAP[sku] : null;
    if (!pack && !bundle) throw new HttpError(404, "unknown_sku");

    const accessToken = process.env.MYKET_ACCESS_TOKEN?.trim();
    if (!accessToken) throw new HttpError(501, "myket_token_not_configured");

    const pkg = process.env.ANDROID_PACKAGE_NAME?.trim() || "ir.hokmsara.game";
    const verifyUrl = `https://developer.myket.ir/api/applications/${encodeURIComponent(pkg)}/purchases/products/${encodeURIComponent(sku)}/tokens/${encodeURIComponent(purchaseToken)}`;
    let verifyRes: Response;
    try {
      verifyRes = await fetch(verifyUrl, {
        method: "GET",
        headers: { "X-Access-Token": accessToken },
        cache: "no-store",
      });
    } catch {
      throw new HttpError(502, "myket_verify_unreachable");
    }
    if (!verifyRes.ok) {
      throw new HttpError(402, "invalid_purchase_receipt");
    }
    const receipt = (await verifyRes.json()) as { purchaseState?: number };
    // Myket API: purchaseState === 0 means purchased (1 = canceled/refunded)
    if (receipt.purchaseState !== 0) {
      throw new HttpError(402, "purchase_not_completed");
    }

    const idemKey = `myket:${sku}:${purchaseToken}`;
    return db.transaction(async (tx) => {
      const [u] = await tx.select().from(users).where(eq(users.id, user.id)).for("update");
      if (pack) {
        const r = await adjustCoins(tx, u.id, pack.coins, "iap_myket", idemKey, sku);
        const [f] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, u.id));
        return { ok: true, duplicate: r.duplicate, coins: f.coins, grantedCoins: r.duplicate ? 0 : pack.coins };
      }
      // Bundle purchase
      const items = (bundle!.data.items as string[] | undefined) ?? [];
      await grantItem(tx, u.id, bundle!.id, "iap_myket");
      for (const subId of items) {
        await grantItem(tx, u.id, subId, "iap_myket");
      }
      return { ok: true, coins: u.coins, grantedBundle: bundle!.id };
    });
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
