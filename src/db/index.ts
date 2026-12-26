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
    connectionTimeoutMillis: 8000,
    idleTimeoutMillis: 10000,
    // Bound every DB wait at the session level: a lock waiter fails
    // after 3s (55P03) instead of parking until the platform kills
    // the invocation, statements cap at 20s, and a transaction left
    // idle by a frozen/throttled process is rolled back after 60s
    // so its row locks release. Transaction-level SET LOCAL (see
    // withLockTimeout) repeats the first two bounds so they also
    // hold under transaction-mode pooling.
    options:
      "-c lock_timeout=3000 -c statement_timeout=20000 -c idle_in_transaction_session_timeout=60000",
  });

if (process.env.NODE_ENV !== "production") {
  globalForDb.__arenaNextJsPostgresqlPool = pool;
}

export const db = drizzle(pool);
