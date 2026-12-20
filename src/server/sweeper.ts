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
      await ensureSeed();
      await sweepDueMatches();
      await sweepLobbies();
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
