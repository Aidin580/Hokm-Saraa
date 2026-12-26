import { db } from "@/db";
import { leaderboardRewards } from "@/db/schema";
import { SQL, sql } from "drizzle-orm";
import { getConfig } from "./config";
import { adjustCoins, withLockTimeout } from "./economy";
import { grantItem } from "./auth";
import { notify } from "./notify";
import { PeriodKind, period } from "./time";

export type Category = "wins" | "winpct" | "wealth";
export const MIN_MATCHES_WINPCT = 10;

interface RankRow { uid: number; pos: number; score: number; n: number; public_id: number; username: string; avatar: string; frame: string; level: number }

async function rankings(cat: Category, kind: PeriodKind, back: number, limitTop: number, extraUid: number | null, onlyUids: number[] | null): Promise<RankRow[]> {
  const p = period(kind, back);
  let base: SQL;
  if (cat === "wealth") {
    base = sql`select u.id uid, u.coins::float8 score, 0 n from users u where u.status <> 'banned'`;
  } else if (kind === "lifetime") {
    base =
      cat === "wins"
        ? sql`select u.id uid, u.wins::float8 score, u.matches n from users u where u.status <> 'banned' and u.wins > 0`
        : sql`select u.id uid, round(u.wins * 1000.0 / u.matches) / 10 score, u.matches n from users u where u.status <> 'banned' and u.matches >= ${MIN_MATCHES_WINPCT}`;
  } else {
    const agg = sql`select mp.user_id uid, count(*) filter (where mp.won) w, count(*) n from match_players mp
        where mp.user_id is not null and mp.finished_at >= ${p.start!.toISOString()}::timestamptz and mp.finished_at < ${p.end!.toISOString()}::timestamptz
        group by mp.user_id`;
    base =
      cat === "wins"
        ? sql`select s.uid, s.w::float8 score, s.n from (${agg}) s join users u on u.id = s.uid where u.status <> 'banned' and s.w > 0`
        : sql`select s.uid, round(s.w * 1000.0 / s.n) / 10 score, s.n from (${agg}) s join users u on u.id = s.uid where u.status <> 'banned' and s.n >= ${MIN_MATCHES_WINPCT}`;
  }
  const filter = onlyUids
    ? sql`where r.uid = any(${sql.raw(`array[${onlyUids.map(Number).join(",") || "0"}]::int[]`)})`
    : sql`where r.pos <= ${limitTop} or r.uid = ${extraUid ?? -1}`;
  const res = await db.execute(sql`
    with base as (${base}),
    r as (select base.*, row_number() over (order by score desc, n desc, uid) pos from base)
    select r.uid, r.pos::int pos, r.score, r.n::int n, u.public_id, u.username, u.avatar, u.frame, u.level
    from r join users u on u.id = r.uid ${filter} order by r.pos`);
  return res.rows as unknown as RankRow[];
}

export async function getBoard(cat: Category, kind: PeriodKind, meId: number) {
  const rows = await rankings(cat, kind, 0, 100, meId, null);
  const canMove = kind !== "lifetime" && cat !== "wealth";
  const prev = canMove ? new Map((await rankings(cat, kind, 1, 0, null, rows.map((r) => r.uid))).map((r) => [r.uid, r.pos])) : null;
  const map = (r: RankRow) => ({
    rank: r.pos, score: Number(r.score), matches: r.n, publicId: r.public_id, username: r.username, avatar: r.avatar,
    frame: r.frame, level: r.level, isMe: r.uid === meId,
    move: prev ? (prev.has(r.uid) ? prev.get(r.uid)! - r.pos : null) : null,
    isNew: prev ? !prev.has(r.uid) : false,
  });
  const top = rows.filter((r) => r.pos <= 100).map(map);
  const me = rows.find((r) => r.uid === meId);
  const p = period(kind);
  return {
    category: cat, kind, top, me: me && me.pos > 100 ? map(me) : null,
    minMatches: cat === "winpct" ? MIN_MATCHES_WINPCT : 0,
    periodEnd: p.end?.toISOString() ?? null,
  };
}

let lastSettleKey = "";
/** Pays daily/weekly top-3 rewards for the most recently completed period — exactly once (unique constraint + idempotency keys). */
export async function settleLeaderboards() {
  const cfg = await getConfig();
  const stamp = `${period("daily").key}|${period("weekly").key}`;
  if (stamp === lastSettleKey) return;
  for (const kind of ["daily", "weekly"] as const) {
    const key = period(kind, 1).key;
    for (const cat of ["wins", "winpct", "wealth"] as Category[]) {
      if (cat === "wealth" && kind === "daily") continue; // wealth: no coin reward (avoids rich-get-richer loop)
      const top = await rankings(cat, kind, 1, 3, null, null);
      for (const r of top) {
        if (r.pos > 3) continue;
        const coins = cat === "wealth" ? 0 : cfg.leaderboardRewards[kind][r.pos - 1] ?? 0;
        const item = kind === "weekly" && r.pos === 1 ? cfg.weeklyRewardItem : null;
        await db.transaction(async (tx) => {
          await withLockTimeout(tx);
          const ins = await tx
            .insert(leaderboardRewards)
            .values({ periodKey: key, category: cat, rank: r.pos, userId: r.uid, coins, itemId: item })
            .onConflictDoNothing()
            .returning({ id: leaderboardRewards.id });
          if (!ins.length) return;
          if (coins > 0) await adjustCoins(tx, r.uid, coins, "leaderboard_reward", `lb:${key}:${cat}:${r.pos}`);
          if (item) await grantItem(tx, r.uid, item, "leaderboard");
          await notify(tx, r.uid, "leaderboard", { period: key, category: cat, rank: r.pos, coins, item });
        });
      }
    }
  }
  // lifetime: permanent honorary badge for the top 3 lifetime winners (no recurring payout)
  for (const cat of ["wins", "winpct"] as Category[]) {
    for (const r of await rankings(cat, "lifetime", 0, 3, null, null)) {
      if (r.pos > 3) continue;
      await db.transaction(async (tx) => {
        await withLockTimeout(tx);
        if (await grantItem(tx, r.uid, cfg.lifetimeBadge, "leaderboard")) await notify(tx, r.uid, "leaderboard", { period: "lifetime", category: cat, rank: r.pos, item: cfg.lifetimeBadge });
      });
    }
  }
  lastSettleKey = stamp;
}
