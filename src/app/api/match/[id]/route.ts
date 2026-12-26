import { requireUser } from "@/server/auth";
import { getMatchView, matchAction } from "@/server/match";
import { maybeSweep } from "@/server/sweeper";
import { HttpError, handler, rateLimit, readJson } from "@/server/util";

export const dynamic = "force-dynamic";

const matchId = async (ctx: { params: Promise<Record<string, string>> }) => {
  const n = Number((await ctx.params).id);
  if (!Number.isInteger(n)) throw new HttpError(400, "bad_input");
  return n;
};

/** Returns ONLY this player's view: own hand, hand counts of others, public trick state. */
export const GET = handler(async (req, ctx) => {
  const u = await requireUser(req);
  rateLimit(`mget:${u.id}`, 240, 60000);
  // Best-effort only: a lazy sweep must never delay (or, under lock
  // contention, stall) this poll. getMatchView still runs a bounded
  // sweep for THIS match when due; the cron covers the rest.
  void maybeSweep().catch(() => {});
  // getMatchView runs the heartbeat/sweep first, so a 304 here
  // never skips presence updates — it only saves the payload.
  const { out, etag } = await getMatchView(await matchId(ctx), u);
  if (req.headers.get("if-none-match") === etag) {
    return new Response(null, {
      status: 304,
      headers: { ETag: etag, "Cache-Control": "no-store" },
    });
  }
  return Response.json(out, {
    headers: { ETag: etag, "Cache-Control": "no-store" },
  });
});

export const POST = handler(async (req, ctx) => {
  const u = await requireUser(req);
  rateLimit(`mact:${u.id}`, 120, 60000);
  return matchAction(await matchId(ctx), u, await readJson(req));
});
