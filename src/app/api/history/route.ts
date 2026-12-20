import { db } from "@/db";
import { matchPlayers, matches } from "@/db/schema";
import { requireUser } from "@/server/auth";
import { handler, rateLimit } from "@/server/util";
import { and, desc, eq, isNotNull } from "drizzle-orm";

export const dynamic = "force-dynamic";

interface Result { winnerTeam: number; handsWon: [number, number]; length: number }

/**
 * The caller's finished ONLINE matches (newest first) taken from stored server results only.
 * Offline matches are practice, are not recorded on the server and therefore never appear here.
 * `bestStreak` / `netCoins` are computed from the same rows (last 200 finished matches), nothing is estimated.
 */
export const GET = handler(async (req) => {
  const user = await requireUser(req);
  rateLimit(`history:${user.id}`, 30, 60000);
  const rows = await db
    .select({
      matchId: matchPlayers.matchId, seat: matchPlayers.seat, won: matchPlayers.won, coinsDelta: matchPlayers.coinsDelta,
      xp: matchPlayers.xpGained, left: matchPlayers.leftVoluntarily, finishedAt: matchPlayers.finishedAt,
      length: matches.length, fee: matches.entryFee, result: matches.result,
    })
    .from(matchPlayers)
    .innerJoin(matches, eq(matches.id, matchPlayers.matchId))
    .where(and(eq(matchPlayers.userId, user.id), eq(matchPlayers.isBot, false), eq(matches.status, "finished"), eq(matches.settled, true), isNotNull(matchPlayers.finishedAt)))
    .orderBy(desc(matchPlayers.finishedAt))
    .limit(200);

  const items = rows.map((r) => {
    const res = r.result as Result | null;
    const my = r.seat % 2;
    return {
      matchId: r.matchId, at: r.finishedAt, length: r.length, fee: r.fee, won: r.won, left: r.left,
      coins: r.coinsDelta, xp: r.xp,
      mine: res?.handsWon ? res.handsWon[my] : null, theirs: res?.handsWon ? res.handsWon[1 - my] : null,
    };
  });

  // best win streak (chronological order = reverse of the newest-first list)
  let best = 0, cur = 0;
  for (const it of [...items].reverse()) { cur = it.won ? cur + 1 : 0; best = Math.max(best, cur); }
  const net = items.reduce((a, it) => a + it.coins, 0);
  return { items: items.slice(0, 30), bestStreak: best, netCoins: net, counted: items.length };
});
