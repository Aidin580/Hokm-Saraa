import { db } from "@/db";
import { purchases, users } from "@/db/schema";
import { verifyBazaarReceipt } from "@/server/bazaar";
import { requireUser } from "@/server/auth";
import { getConfig } from "@/server/config";
import { adjustCoins, audit, withLockTimeout } from "@/server/economy";
import { HttpError, handler, rateLimit, readJson, str } from "@/server/util";
import { and, eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

/**
 * Cafe Bazaar in-app billing: credit (or claw back) coins for a signed receipt.
 *
 * Body: { data, signature } — exactly the `originalJson` / `dataSignature` the
 * flutter_poolakey plugin returns after a purchase or a `getAllPurchasedProducts`
 * sync. The receipt decides the direction: `Purchased` credits the pack,
 * `Refunded` takes it back once.
 *
 * Idempotent on the purchase token, which is also the coin-transaction key, so a
 * client that retries after a dropped response can never double-credit a pack.
 */
export const POST = handler(async (req) => {
  const u = await requireUser(req);
  rateLimit(`bazaar:${u.id}`, 20, 60000);

  const cfg = await getConfig();
  const key = (process.env.BAZAAR_BILLING_PUBLIC_KEY ?? "").trim();
  if (!cfg.paymentsEnabled || !key) throw new HttpError(403, "payments_disabled");

  const b = await readJson(req);
  const r = verifyBazaarReceipt(
    str(b.data, 4000),
    str(b.signature, 1200),
    key,
    cfg.bazaarPackageName
  );

  // The client passes the buyer's public id as the developer payload; Bazaar
  // echoes it back inside the signed blob, so it cannot be edited on device.
  // A receipt minted for another account is not ours to credit.
  if (r.developerPayload && r.developerPayload !== String(u.publicId)) {
    throw new HttpError(403, "foreign_payload");
  }

  return db.transaction(async (tx) => {
    await withLockTimeout(tx);
    const [existing] = await tx
      .select()
      .from(purchases)
      .where(and(eq(purchases.provider, "bazaar"), eq(purchases.receiptToken, r.purchaseToken)));
    if (existing && existing.userId !== u.id) throw new HttpError(403, "foreign_receipt");

    if (r.purchaseState === "refunded") {
      if (!existing || existing.status === "refunded") {
        return { ok: true, status: existing?.status ?? "unknown", credited: false };
      }
      const amount = cfg.bazaarProducts[r.productId] ?? 0;
      const [row] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, existing.userId));
      // Never push a balance negative: an unspent-but-refunded pack takes back
      // what is still there, and the ledger records exactly that.
      const back = Math.min(amount, row?.coins ?? 0);
      if (back > 0) {
        await adjustCoins(tx, existing.userId, -back, "bazaar_refund", `bazaar-refund:${r.purchaseToken}`, r.productId);
      }
      await tx.update(purchases).set({ status: "refunded" }).where(eq(purchases.id, existing.id));
      await audit(tx, u.id, "bazaar_refund", `bazaar:${r.purchaseToken}`, { productId: r.productId, back });
      return { ok: true, status: "refunded", credited: false };
    }

    const coins = cfg.bazaarProducts[r.productId];
    if (!coins) throw new HttpError(404, "unknown_product");

    if (existing) {
      const [row] = await tx.select({ coins: users.coins }).from(users).where(eq(users.id, u.id));
      return { ok: true, status: existing.status, credited: false, duplicate: true, balance: row?.coins ?? 0 };
    }

    await tx
      .insert(purchases)
      .values({ userId: u.id, provider: "bazaar", productId: r.productId, receiptToken: r.purchaseToken, status: "credited" });
    const res = await adjustCoins(tx, u.id, coins, "bazaar_purchase", `bazaar:${r.purchaseToken}`, r.productId);
    await audit(tx, u.id, "bazaar_purchase", `bazaar:${r.purchaseToken}`, { productId: r.productId, coins });
    return { ok: true, status: "credited", credited: !res.duplicate, balance: res.balance ?? 0 };
  });
});
