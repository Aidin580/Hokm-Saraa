import { drizzle } from "drizzle-orm/node-postgres";
import { Pool } from "pg";

const databaseUrl = process.env.DATABASE_URL;

if (!databaseUrl) {
  throw new Error("DATABASE_URL is required");
}

const globalForDb = globalThis as typeof globalThis & {
  __arenaNextJsPostgresqlPool?: Pool;
};

export const pool =
  globalForDb.__arenaNextJsPostgresqlPool ??
  new Pool({
    connectionString: databaseUrl,
    max: 20,
    // Bound connection setup so a saturated pool fails fast
    // instead of queueing requests into minutes-long stalls.
    // Generous enough for a cold Neon compute wake; still bounds
    // pool saturation queueing.
    connectionTimeoutMillis: 15000,
    idleTimeoutMillis: 10000,
    // NOTE: no session-level `options` startup params here — Neon's
    // transaction-mode pooler rejects/discards unknown startup
    // parameters, which surfaced as intermittent connection
    // failures (500s on /api/config). The wait bounds live in
    // withLockTimeout (SET LOCAL inside each transaction), which
    // is pooler-safe.
  });

if (process.env.NODE_ENV !== "production") {
  globalForDb.__arenaNextJsPostgresqlPool = pool;
}

export const db = drizzle(pool);
