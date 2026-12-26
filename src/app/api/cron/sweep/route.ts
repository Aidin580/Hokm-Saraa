import { sweepLobbies } from "@/server/lobby";
import { sweepDueMatches } from "@/server/match";
import { HttpError, handler } from "@/server/util";

export const dynamic = "force-dynamic";

/**
 * External-cron sweep for serverless deploys: on Vercel there is no
 * long-lived interval, so bot-filled matches only advance while a
 * client polls — a dropped connection freezes them. Ping this
 * endpoint with the CRON_SECRET env var set:
 *   GET /api/cron/sweep   Authorization: Bearer <CRON_SECRET>
 * With CRON_SECRET unset the endpoint is inert (always 401).
 *
 * External crons bottom out at a 1-minute cadence (cron-job.org
 * free tier included) and abandon requests after 30s, so each hit
 * sweeps twice, 20s apart: ticks at ~0s and ~20s of every minute
 * from a single minute-granular ping, well inside the 30s budget.
 */
export const maxDuration = 60;

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export const GET = handler(async (req) => {
  const secret = process.env.CRON_SECRET;
  if (!secret || req.headers.get("authorization") !== `Bearer ${secret}`) {
    throw new HttpError(401, "bad_cron_secret");
  }
  // Isolated steps: one sweep throwing must not skip the other.
  const step = async (name: string, fn: () => Promise<unknown>) => {
    try { await fn(); } catch (e) { console.error(`cron ${name} failed`, (e as Error).message); }
  };
  await step("sweepDueMatches", sweepDueMatches);
  await step("sweepLobbies", sweepLobbies);
  await sleep(20_000);
  await step("sweepDueMatches", sweepDueMatches);
  await step("sweepLobbies", sweepLobbies);
  return { ok: true, now: Date.now() };
});
