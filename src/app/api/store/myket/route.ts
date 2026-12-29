import { db } from "@/db";
import { purchases, users } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { adjustCoins, audit, withLockTimeout } from "@/server/economy";
import {
  MYKET_PACKAGE_NAME,
  MYKET_PRODUCTS,
  myketAccessToken,
  verifyMyketPurchase,
} from "@/server/myket";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { and, eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

/**
 * Myket in-app billing: credit (or claw back) coins for a purchase token.
 *
 * Body: { sku, token } — the product id and purchase token the myket_iap plugin
 * returned to the app. The server asks Myket about that token itself
 * (server-to-server, with the secret access token), so nothing the client says
 * about the purchase is trusted beyond the token and the SKU.
 *
 * Idempotent on the purchase token (the coin-transaction key). The app consumes
 * the purchase only after this answers ok, so a retry after a dropped response
 * or a crash can never double-credit a pack.
 */
export const POST = handler(async (req) => {
  const u = await requireUser(req);
  rateLimit(`myket:${u.id}`, 20, 60000);

  const accessToken = myketAccessToken();
  if (!accessToken) throw new HttpError(403, "payments_disabled");

  const b = await readJson(req);
  const sku = str(b.sku, 60);
  const purchaseToken = str(b.token, 255);
  if (!sku || !purchaseToken) throw new HttpError(400, "bad_input");

  const coins = MYKET_PRODUCTS[sku];
  if (!coins) throw new HttpError(404, "unknown_product");

  const r = await verifyMyketPurchase({
    sku,
    token: purchaseToken,
    accessToken,
    packageName: MYKET_PACKAGE_NAME,
  });

  // The app sends the buyer's public id as the developer payload when the
  // purchase starts. Myket echoes it back from its own record, so a token bought
  // on another account (or with no payload) is not ours to credit.
  if (r.developerPayload !== String(u.publicId)) throw new HttpError(403, "foreign_payload");

  return db.transaction(async (tx) => {
    await withLockTimeout(tx);
    const [existing] = await tx
      .select()
      .from(purchases)
      .where(and(eq(purchases.provider, "myket"), eq(purchases.receiptToken, purchaseToken)));
    if (existing && existing.userId !== u.id) throw new HttpError(403, "foreign_receipt");

    if (r.purchaseState !== 0) {
      // Cancelled or refunded after we credited it: take the pack back once,
      // never below zero (same rule as the Bazaar refund path).
      if (!existing || existing.status === "refunded") {
        return { ok: true, status: existing?.status ?? "unknown", credited: false };
      }
      const [row] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, existing.userId));
      const back = Math.min(coins, row?.coins ?? 0);
      if (back > 0) {
        await adjustCoins(tx, existing.userId, -back, "myket_refund", `myket-refund:${purchaseToken}`, sku);
      }
      await tx.update(purchases).set({ status: "refunded" }).where(eq(purchases.id, existing.id));
      await audit(tx, u.id, "myket_refund", `myket:${purchaseToken}`, { productId: sku, back });
      return { ok: true, status: "refunded", credited: false };
    }

    if (existing) {
      // Already credited (a retry or a recovery sync): no second credit.
      const [row] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, u.id));
      return { ok: true, status: existing.status, credited: false, duplicate: true, balance: row?.coins ?? 0 };
    }

    // Consumed on Myket but never credited by us: the app only consumes after a
    // successful credit, so this means it was settled outside the app. Do not
    // credit it a second time.
    if (r.consumptionState === 1) throw new HttpError(409, "already_consumed");

    await tx
      .insert(purchases)
      .values({ userId: u.id, provider: "myket", productId: sku, receiptToken: purchaseToken, status: "credited" });
    const res = await adjustCoins(tx, u.id, coins, "myket_purchase", `myket:${purchaseToken}`, sku);
    await audit(tx, u.id, "myket_purchase", `myket:${purchaseToken}`, { productId: sku, coins });
    return { ok: true, status: "credited", credited: !res.duplicate, balance: res.balance ?? 0 };
  });
});
