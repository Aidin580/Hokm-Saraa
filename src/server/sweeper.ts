import { ensureSeed } from "./auth";
import { settleLeaderboards } from "./leaderboard";
import { sweepLobbies } from "./lobby";
import { sweepDueMatches } from "./match";

const g = globalThis as typeof globalThis & { __hokmSweeper?: boolean };

/** Background loop: advances due matches (AI takeover/timeouts), expires lobbies, settles leaderboards. */
export function startSweeper() {
  if (g.__hokmSweeper) return;
  g.__hokmSweeper = true;
  let busy = false;
  let lastLb = 0;
  setInterval(async () => {
    if (busy) return;
    busy = true;
    try {
      try { await ensureSeed(); } catch (e) { console.error("seed error", (e as Error).message); }
      try { await sweepDueMatches(); } catch (e) { console.error("match sweep error", (e as Error).message); }
      try { await sweepLobbies(); } catch (e) { console.error("lobby sweep error", (e as Error).message); }
      if (Date.now() - lastLb > 60000) {
        lastLb = Date.now();
        await settleLeaderboards();
      }
    } catch (e) {
      console.error("sweeper error", (e as Error).message);
    } finally {
      busy = false;
    }
  }, 1000);
}

let lastLazySweep = 0;
let lastLazySettle = 0;

/**
 * Lazy sweep for serverless deploys (Vercel): there is no long-lived
 * interval, so hot read paths (match/lobby polls, leaderboard) call this
 * to advance due matches, expire lobbies and settle rewards on demand.
 * Throttled per instance; the underlying sweeps are idempotent and
 * row-locked, so concurrent instances are safe.
 */
export async function maybeSweep() {
  const now = Date.now();
  if (now - lastLazySweep < 1500) return;
  lastLazySweep = now;
  // Each step isolated: a throwing match sweep (e.g. one poisoned
  // match row) must never starve lobby starts, and vice versa.
  try { await ensureSeed(); } catch (e) { console.error("seed error", (e as Error).message); }
  try { await sweepDueMatches(); } catch (e) { console.error("lazy match sweep error", (e as Error).message); }
  try { await sweepLobbies(); } catch (e) { console.error("lazy lobby sweep error", (e as Error).message); }
  // Leaderboard settlement is idempotent and stamp-guarded, so it
  // runs unawaited: awaited, it used to tax the first poll of every
  // fresh serverless instance before the response could go out.
  if (now - lastLazySettle > 60000) {
    lastLazySettle = now;
    void settleLeaderboards().catch((e) =>
      console.error("leaderboard settle error", (e as Error).message));
  }
}
