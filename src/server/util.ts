export class HttpError extends Error {
  constructor(public status: number, public code: string, public extra?: Record<string, unknown>) {
    super(code);
  }
}

type Ctx = { params: Promise<Record<string, string>> };

export function handler(fn: (req: Request, ctx: Ctx) => Promise<unknown>) {
  return async (req: Request, ctx: Ctx) => {
    try {
      const r = await fn(req, ctx);
      if (r instanceof Response) return r;
      return Response.json(r ?? { ok: true }, { headers: { "Cache-Control": "no-store" } });
    } catch (e) {
      if (e instanceof HttpError) return Response.json({ error: e.code, ...e.extra }, { status: e.status });
      const code = (e as { code?: string })?.code;
      if (code === "23505") return Response.json({ error: "conflict" }, { status: 409 });
      console.error("API error", e);
      return Response.json({ error: "server_error" }, { status: 500 });
    }
  };
}

export async function readJson(req: Request): Promise<Record<string, unknown>> {
  try {
    const text = await req.text();
    if (text.length > 20000) throw new HttpError(413, "too_large");
    const v = text ? JSON.parse(text) : {};
    if (typeof v !== "object" || v === null || Array.isArray(v)) throw new HttpError(400, "bad_json");
    return v as Record<string, unknown>;
  } catch (e) {
    if (e instanceof HttpError) throw e;
    throw new HttpError(400, "bad_json");
  }
}

export const str = (v: unknown, max = 200): string => {
  if (typeof v !== "string") throw new HttpError(400, "bad_input");
  if (v.length > max) throw new HttpError(400, "bad_input");
  return v;
};
export const int = (v: unknown, min: number, max: number): number => {
  if (typeof v !== "number" || !Number.isInteger(v) || v < min || v > max) throw new HttpError(400, "bad_input");
  return v;
};

const buckets = new Map<string, number[]>();
/** Sliding-window in-memory limiter (single instance). Use Redis/PG for multi-instance deployments. */
export function rateLimit(key: string, max: number, windowMs: number) {
  const now = Date.now();
  const arr = (buckets.get(key) || []).filter((t) => now - t < windowMs);
  if (arr.length >= max) {
    buckets.set(key, arr);
    throw new HttpError(429, "rate_limited");
  }
  arr.push(now);
  buckets.set(key, arr);
  if (buckets.size > 20000) for (const k of buckets.keys()) { buckets.delete(k); if (buckets.size < 10000) break; }
}

export const clientIp = (req: Request) =>
  (req.headers.get("x-forwarded-for") || "local").split(",")[0].trim();
