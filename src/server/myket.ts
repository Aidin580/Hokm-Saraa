import { HttpError } from "./util";

/**
 * Myket in-app billing. Unlike Bazaar (where we check an RSA signature that the
 * client hands us), Myket's documented way to confirm a purchase is a
 * server-to-server call: we ask Myket about the purchase token with our app
 * access token. That answer is authoritative, so nothing from the client is
 * trusted except the SKU and the token.
 *
 * `MYKET_ACCESS_TOKEN` is the app's X-Access-Token from the Myket developer
 * panel. It is a secret: it lives only in this server's environment.
 */

export const MYKET_PACKAGE_NAME = "ir.hokmsara.game";

/**
 * Myket SKU -> coins. SKUs are case-sensitive and must match the products
 * created in the Myket developer panel exactly. Keep in step with the Bazaar
 * list in src/server/config.ts and native/lib/core/shop_catalog.dart.
 */
export const MYKET_PRODUCTS: Record<string, number> = {
  pack_1: 1000,
  pack_2: 2500,
  pack_3: 5500,
  pack_4: 12000,
  pack_5: 26000,
  pack_6: 50000,
};

export function myketAccessToken(): string {
  return (process.env.MYKET_ACCESS_TOKEN ?? "").trim();
}

export type MyketPurchase = {
  /** 0 = purchased; anything else is cancelled / refunded / failed. */
  purchaseState: number;
  /** 0 = not consumed yet, 1 = consumed. */
  consumptionState: number;
  developerPayload: string;
  purchaseTime: number;
};

const API_BASE = "https://developer.myket.ir/api/partners/applications";

/**
 * POST …/applications/{package}/purchases/products/{sku}/verify with
 * { tokenId }. Throws HttpError on any problem so the route can answer cleanly.
 */
export async function verifyMyketPurchase(opts: {
  sku: string;
  token: string;
  accessToken: string;
  packageName?: string;
  fetchImpl?: typeof fetch;
}): Promise<MyketPurchase> {
  if (!opts.accessToken) throw new HttpError(503, "payments_disabled");
  const pkg = opts.packageName ?? MYKET_PACKAGE_NAME;
  const url =
    `${API_BASE}/${encodeURIComponent(pkg)}` +
    `/purchases/products/${encodeURIComponent(opts.sku)}/verify`;

  let res: Response;
  try {
    res = await (opts.fetchImpl ?? fetch)(url, {
      method: "POST",
      headers: {
        "X-Access-Token": opts.accessToken,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ tokenId: opts.token }),
      signal: AbortSignal.timeout(10_000),
    });
  } catch {
    throw new HttpError(502, "myket_unreachable");
  }

  // Myket answers 400/404 for a token or SKU it does not know: that is a bad
  // receipt, not an outage. Anything else non-2xx is treated as an outage so
  // the client keeps the purchase and retries later.
  if (res.status === 400 || res.status === 404) throw new HttpError(400, "bad_receipt");
  if (!res.ok) throw new HttpError(502, "myket_unreachable");

  let raw: unknown;
  try {
    raw = await res.json();
  } catch {
    throw new HttpError(502, "myket_unreachable");
  }
  if (!raw || typeof raw !== "object") throw new HttpError(502, "myket_unreachable");
  const o = raw as Record<string, unknown>;

  const num = (v: unknown, d: number) => (typeof v === "number" && Number.isFinite(v) ? v : d);
  const txt = (v: unknown, max: number) => (typeof v === "string" && v.length <= max ? v : "");

  return {
    purchaseState: num(o.purchaseState, -1),
    consumptionState: num(o.consumptionState, 0),
    developerPayload: txt(o.developerPayload, 800),
    purchaseTime: num(o.purchaseTime, 0),
  };
}
