import { sweepLobbies } from "@/server/lobby";
import { sweepDueMatches } from "@/server/match";
import { HttpError, handler } from "@/server/util";

export const dynamic = "force-dynamic";

/**
 * External-cron sweep for serverless deploys: on Vercel there is no
 * long-lived interval, so bot-filled matches only advance while a
 * client polls — a dropped connection freezes them. Ping this
 * endpoint every minute (Vercel Cron on Pro, or any external cron
 * service) with the CRON_SECRET env var set:
 *   GET /api/cron/sweep   Authorization: Bearer <CRON_SECRET>
 * With CRON_SECRET unset the endpoint is inert (always 401).
 */
export const GET = handler(async (req) => {
  const secret = process.env.CRON_SECRET;
  if (!secret || req.headers.get("authorization") !== `Bearer ${secret}`) {
    throw new HttpError(401, "bad_cron_secret");
  }
  await sweepDueMatches();
  await sweepLobbies();
  return { ok: true, now: Date.now() };
});
