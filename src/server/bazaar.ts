import { createVerify } from "node:crypto";
import { HttpError } from "./util";

/**
 * Cafe Bazaar in-app billing receipts.
 *
 * The client (flutter_poolakey) hands us the signed purchase record Bazaar gave
 * it: `originalJson` (the receipt) and `dataSignature` (an RSA signature over
 * exactly that string). Nothing is credited before this module says the
 * signature is genuine — a client-only "I bought it" claim is trivially forged.
 */
export type BazaarReceipt = {
  packageName: string;
  productId: string;
  purchaseState: "purchased" | "refunded";
  purchaseToken: string;
  orderId: string;
  developerPayload: string;
  purchaseTime: number;
};

/**
 * The panel hands out the key as one long base64 line (DER). Node's crypto wants
 * PEM, and depending on how the key was generated the inner type is either
 * SubjectPublicKeyInfo ("PUBLIC KEY") or PKCS#1 ("RSA PUBLIC KEY"), so both are
 * tried. A key already wrapped in PEM is passed through untouched.
 */
function toPemCandidates(key: string): string[] {
  const oneLine = key.replace(/\s+/g, "");
  if (oneLine.includes("-----BEGIN")) return [key.trim()];
  const body = oneLine.match(/.{1,64}/g)?.join("\n") ?? oneLine;
  return [
    `-----BEGIN PUBLIC KEY-----\n${body}\n-----END PUBLIC KEY-----`,
    `-----BEGIN RSA PUBLIC KEY-----\n${body}\n-----END RSA PUBLIC KEY-----`,
  ];
}

export function verifyBazaarReceipt(
  data: string,
  signature: string,
  publicKey: string,
  expectedPackage: string
): BazaarReceipt {
  if (!publicKey) throw new HttpError(503, "payments_disabled");
  if (!data || !signature) throw new HttpError(400, "bad_input");

  // Bazaar signs with RSA-SHA1 (the Google Play billing convention); SHA-256 is
  // attempted as well so a future key rotation does not silently break purchases.
  // Only a real verification opens the door — trying twice is harmless.
  let verified = false;
  for (const pem of toPemCandidates(publicKey)) {
    for (const algo of ["RSA-SHA1", "RSA-SHA256"]) {
      try {
        const v = createVerify(algo);
        v.update(data, "utf8");
        if (v.verify(pem, signature, "base64")) verified = true;
      } catch {
        /* wrong PEM shape for this candidate — try the next one */
      }
      if (verified) break;
    }
    if (verified) break;
  }
  if (!verified) throw new HttpError(400, "bad_signature");

  let raw: Record<string, unknown>;
  try {
    raw = JSON.parse(data) as Record<string, unknown>;
  } catch {
    throw new HttpError(400, "bad_receipt");
  }
  if (!raw || typeof raw !== "object") throw new HttpError(400, "bad_receipt");

  const text = (v: unknown, max: number) =>
    typeof v === "string" && v.length <= max ? v : "";
  const packageName = text(raw.packageName, 120);
  const productId = text(raw.productId, 60);
  const purchaseToken = text(raw.purchaseToken, 255);
  const state = text(raw.purchaseState, 40).toLowerCase();

  if (packageName !== expectedPackage) throw new HttpError(403, "foreign_package");
  if (!productId || !purchaseToken) throw new HttpError(400, "bad_receipt");
  if (state !== "purchased" && state !== "refunded") throw new HttpError(400, "bad_state");

  return {
    packageName,
    productId,
    purchaseState: state,
    purchaseToken,
    orderId: text(raw.orderId, 120),
    developerPayload: text(raw.developerPayload, 200),
    purchaseTime: typeof raw.purchaseTime === "number" ? raw.purchaseTime : 0,
  };
}
