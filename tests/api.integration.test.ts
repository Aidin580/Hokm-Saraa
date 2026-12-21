/**
 * Integration tests against a running server (BASE_URL, default http://localhost:3100) started with HOKM_TEST_SPEED=10.
 * Run: HOKM_TEST_SPEED=10 npx next dev -p 3100 &  then  npx tsx --test tests/api.integration.test.ts
 */
import test from "node:test";
import assert from "node:assert/strict";
import { Pool } from "pg";

const BASE = process.env.BASE_URL || "http://localhost:3100";
const pool = new Pool({ connectionString: process.env.DATABASE_URL || "postgresql://postgres:postgres@127.0.0.1:5432/app_db" });
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const run = Date.now().toString(36).slice(-5);

interface Client { token: string; name: string; pid: number }
async function api(c: Client | null, path: string, body?: unknown, method?: string) {
  const res = await fetch(BASE + path, {
    method: method || (body === undefined ? "GET" : "POST"),
    headers: { "content-type": "application/json", "x-app-version": "1.0.0", ...(c ? { authorization: `Bearer ${c.token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: (await res.json().catch(() => ({}))) as Record<string, any> };
}
async function guest(name: string): Promise<Client> {
  const r = await api(null, "/api/auth/guest", { username: name, avatar: "av_cyrus" });
  assert.equal(r.status, 200, JSON.stringify(r.body));
  return { token: r.body.token, name, pid: r.body.me.publicId };
}
const me = async (c: Client) => (await api(c, "/api/me")).body.me;
const cfgSet = (k: string, v: unknown) =>
  pool.query(`insert into app_config(key,value) values($1,$2::jsonb) on conflict(key) do update set value=excluded.value`, [k, JSON.stringify(v)]);

test.before(async () => {
  await cfgSet("matchmakingWaitSec", 2);
  await cfgSet("adMinSeconds", 1);
  await new Promise((r) => setTimeout(r, 5200)); // config cache TTL
});
test.after(() => pool.end());

test("guest accounts: unique case-insensitive usernames, filter, immutable numeric id", async () => {
  const a = await guest(`Ali_${run}`);
  assert.ok(Number.isInteger(a.pid));
  const dup = await api(null, "/api/auth/guest", { username: `ALI_${run}`, avatar: "av_cyrus" });
  assert.equal(dup.status, 409);
  const bad = await api(null, "/api/auth/guest", { username: "f_u_c_k", avatar: "av_cyrus" });
  assert.equal(bad.status, 400);
  const paid = await api(null, "/api/auth/guest", { username: `Pro_${run}`, avatar: "av_dragon" });
  assert.equal(paid.status, 400); // cannot pick a non-free avatar
  assert.equal((await me(a)).coins, 1000);
  assert.equal((await api(null, "/api/me")).status, 401);
});

test("username change policy: first free, then paid; old name released", async () => {
  const a = await guest(`Cha_${run}`);
  assert.equal((await api(a, "/api/me/username", { name: `Cha2_${run}` })).body.paid, false);
  const second = await api(a, "/api/me/username", { name: `Cha3_${run}` });
  assert.equal(second.body.paid, true);
  assert.equal((await me(a)).coins, 600);
  const reuse = await api(null, "/api/auth/guest", { username: `Cha_${run}`, avatar: "av_cat" });
  assert.equal(reuse.status, 200); // released immediately
});

test("daily reward can be claimed once per day and advances stage", async () => {
  const a = await guest(`Dly_${run}`);
  const c1 = await api(a, "/api/daily", {});
  assert.equal(c1.status, 200);
  assert.equal(c1.body.coins, 100);
  assert.equal((await api(a, "/api/daily", {})).status, 409);
  assert.equal((await me(a)).coins, 1100);
  // concurrent claims on a new account: only one succeeds
  const b = await guest(`Dl2_${run}`);
  const rs = await Promise.all([1, 2, 3, 4, 5].map(() => api(b, "/api/daily", {})));
  assert.equal(rs.filter((r) => r.status === 200).length, 1);
  assert.equal((await me(b)).coins, 1100);
});

test("rewarded ads: cannot be credited early or twice; unknown nonce rejected", async () => {
  const a = await guest(`Ad_${run}`);
  const s = await api(a, "/api/ads", { action: "start" });
  assert.equal((await api(a, "/api/ads", { action: "complete", nonce: s.body.nonce })).status, 409);
  await sleep(1300);
  const ok = await api(a, "/api/ads", { action: "complete", nonce: s.body.nonce });
  assert.equal(ok.status, 200);
  assert.equal((await api(a, "/api/ads", { action: "complete", nonce: s.body.nonce })).status, 409);
  assert.equal((await api(a, "/api/ads", { action: "complete", nonce: "nope" })).status, 409);
  assert.equal((await me(a)).coins, 1150);
  const cb = await api(null, "/api/ads/callback", { nonce: s.body.nonce, signature: "00" });
  assert.ok([401, 503].includes(cb.status));
});

test("store: buy once, no double spend, equip requires ownership, bundles/payments locked", async () => {
  const a = await guest(`Sto_${run}`);
  assert.equal((await api(a, "/api/store", { action: "equip", itemId: "fr_gold" })).status, 403);
  const rs = await Promise.all([1, 2, 3].map(() => api(a, "/api/store", { action: "buy", itemId: "av_wolf" })));
  assert.equal(rs.filter((r) => r.status === 200).length, 1);
  assert.equal((await me(a)).coins, 200);
  assert.equal((await api(a, "/api/store", { action: "equip", itemId: "av_wolf" })).status, 200);
  assert.equal((await me(a)).avatar, "av_wolf");
  assert.equal((await api(a, "/api/store", { action: "buy", itemId: "fr_ruby" })).status, 402);
  assert.equal((await api(a, "/api/store", { action: "buy", itemId: "av_shah" })).status, 403);
  assert.equal((await api(a, "/api/store", { action: "buy", itemId: "bundle_shah" })).status, 403);
  assert.equal((await api(a, "/api/store", { action: "purchase", productId: "pack_1" })).status, 403);
});

test("store: free table themes are granted to everyone and can be equipped", async () => {
  const a = await guest(`Tb_${run}`);
  const st = (await api(a, "/api/store")).body;
  for (const id of ["tb_classic", "tb_blue", "tb_slate", "tb_wine"]) assert.ok(st.owned.includes(id), id);
  assert.equal((await api(a, "/api/store", { action: "equip", itemId: "tb_blue" })).status, 200);
  assert.equal((await me(a)).tableSkin, "tb_blue");
  assert.equal((await api(a, "/api/store", { action: "equip", itemId: "tb_night" })).status, 403);
});

test("offline fee: configured amount, idempotent per id, never grants rewards", async () => {
  const a = await guest(`Off_${run}`);
  const id = `off-${run}-abcdefgh`;
  const cfg = (await (await fetch(BASE + "/api/config")).json()) as { offlineFee: number };
  const start = (await me(a)).coins as number;
  const after = start - cfg.offlineFee;
  assert.ok(cfg.offlineFee > 0);
  assert.equal((await api(a, "/api/offline", { id })).body.balance, after);
  assert.equal((await api(a, "/api/offline", { id })).body.balance, after);
  const m = await me(a);
  assert.equal(m.xp, 0);
});

test("friends: request by numeric id, accept, remove", async () => {
  const a = await guest(`Fa_${run}`);
  const b = await guest(`Fb_${run}`);
  assert.equal((await api(a, "/api/friends", { action: "request", publicId: b.pid })).status, 200);
  assert.equal((await api(b, "/api/friends")).body.incoming.length, 1);
  assert.equal((await api(a, "/api/friends", { action: "accept", publicId: b.pid })).status, 404);
  assert.equal((await api(b, "/api/friends", { action: "accept", publicId: a.pid })).status, 200);
  assert.equal((await api(a, "/api/friends")).body.friends.length, 1);
  const prof = await api(a, `/api/profile/${b.pid}`);
  assert.equal(prof.body.relation, "friend");
  assert.ok(!("coins" in prof.body.profile));
});

test("reports go to a moderation queue; role checks are server-side", async () => {
  const a = await guest(`Ra_${run}`);
  const b = await guest(`Rb_${run}`);
  assert.equal((await api(a, "/api/report", { publicId: b.pid, category: "cheating", note: "x" })).status, 200);
  assert.equal((await api(a, "/api/admin?r=reports")).status, 403);
  assert.equal((await api(a, "/api/admin", { action: "setRole", publicId: a.pid, role: "admin" })).status, 403);
  await pool.query(`update users set role='moderator' where public_id=$1`, [a.pid]);
  const q = await api(a, "/api/admin?r=reports");
  assert.equal(q.status, 200);
  const rep = q.body.rows.find((r: any) => r.target_pid === b.pid);
  assert.ok(rep);
  assert.equal((await api(a, "/api/admin?r=config")).status, 403); // moderator is not admin
  const rv = await api(a, "/api/admin", { action: "reviewReport", reportId: rep.id, decision: "restriction", hours: 1, reason: "test" });
  assert.equal(rv.status, 200);
  assert.equal((await api(a, "/api/admin", { action: "reviewReport", reportId: rep.id, decision: "ban" })).status, 409);
  const lock = await api(b, "/api/lobby", { action: "quick", length: 3 });
  assert.equal(lock.status, 403); // restricted from online play
});

/** Drives one human seat like a real client would. */
async function playLoop(c: Client, matchId: number, stopAt?: () => boolean) {
  let last = "";
  for (let i = 0; i < 6000; i++) {
    if (stopAt?.()) return;
    const r = await api(c, `/api/match/${matchId}`);
    if (r.status !== 200) throw new Error("view " + r.status + JSON.stringify(r.body));
    const v = r.body;
    if (v.status === "finished" && v.result) return v;
    const g = v.game;
    const mine = (g.phase === "trump" && g.hakem === v.you) || (g.phase === "play" && g.turn === v.you);
    if (mine && v.serverNow >= v.turnStart - 50) {
      const key = `${g.seq}:${v.you}`;
      if (key !== last) {
        last = key;
        const body = g.phase === "trump" ? { type: "trump", suit: ["S", "H", "D", "C"].sort((a, b) => g.hand.filter((x: any) => x.s === b).length - g.hand.filter((x: any) => x.s === a).length)[0] } : { type: "play", card: `${g.legal[0].s}${g.legal[0].r}`, actionId: `${g.seq}` };
        await api(c, `/api/match/${matchId}`, body);
      }
    }
    await sleep(80);
  }
  throw new Error("loop timeout");
}

test("online 4-human match: fees, server authority, no hidden-card leak, payout exactly once", async () => {
  const cs = await Promise.all([0, 1, 2, 3].map((i) => guest(`M4_${i}_${run}`)));
  let matchId = 0;
  const res = [];
  for (const c of cs) res.push(await api(c, "/api/lobby", { action: "quick", length: 3 }));
  matchId = res[3].body.matchId;
  assert.ok(matchId, JSON.stringify(res.map((r) => r.body)));
  for (const c of cs) {
    const m = await me(c);
    assert.equal(m.coins, 900);
    assert.equal(m.activeMatchId, matchId);
  }
  // double join while in match is refused (no double fee)
  assert.equal((await api(cs[0], "/api/lobby", { action: "quick", length: 3 })).status, 409);
  // hidden-card check
  const views = await Promise.all(cs.map((c) => api(c, `/api/match/${matchId}`)));
  views.forEach((v, i) => {
    const s = JSON.stringify(v.body);
    assert.ok(!s.includes('"stock"') && !s.includes('"hands"'));
    assert.equal(v.body.you >= 0, true);
    assert.equal(v.body.game.hand.length, v.body.game.handCounts[v.body.you]);
  });
  const outsider = await guest(`Out_${run}`);
  assert.equal((await api(outsider, `/api/match/${matchId}`)).status, 403);
  // out-of-turn / forged moves are rejected
  const forged = await api(cs[0], `/api/match/${matchId}`, { type: "play", card: "S14" });
  assert.ok([409, 400].includes(forged.status));
  const results = await Promise.all(cs.map((c) => playLoop(c, matchId)));
  const first: any = results[0];
  const r = first.result;
  assert.ok(r && [0, 1].includes(r.winnerTeam));
  const winners = r.players.filter((p: any) => p.won);
  assert.equal(winners.length, 2);
  for (const c of cs) {
    const i = first.seats.findIndex((s: any) => s.publicId === c.pid);
    const won = (i % 2) === r.winnerTeam;
    const m = await me(c);
    assert.equal(m.coins, won ? 1100 : 900, "coins for " + c.name);
    assert.equal(m.xp, won ? 50 : 0);
    assert.equal(m.matches, 1);
    assert.equal(m.wins, won ? 1 : 0);
    assert.equal(m.activeMatchId, null);
  }
  // settlement is idempotent: polling again does not pay again
  await api(cs[0], `/api/match/${matchId}`);
  await sleep(1200);
  const ledger = await pool.query(`select count(*)::int n from coin_transactions where reason='match_prize' and ref=$1`, [`match:${matchId}`]);
  assert.equal(ledger.rows[0].n, 2);
  // history: exactly this match, consistent with stored result, never leaks other users' rows
  for (const c of cs) {
    const i = first.seats.findIndex((s: any) => s.publicId === c.pid);
    const won = (i % 2) === r.winnerTeam;
    const h = (await api(c, "/api/history")).body;
    assert.equal(h.items.length, 1);
    assert.equal(h.items[0].matchId, matchId);
    assert.equal(h.items[0].won, won);
    assert.equal(h.items[0].coins, won ? 200 - 100 : -100);
    assert.equal(h.items[0].mine, r.handsWon[i % 2]);
    assert.equal(h.items[0].theirs, r.handsWon[1 - (i % 2)]);
    assert.equal(h.bestStreak, won ? 1 : 0);
    assert.equal(h.netCoins, won ? 100 : -100);
  }
  const none = (await api(await guest(`Hist_${run}`), "/api/history")).body;
  assert.deepEqual(none.items, []);
});

test("matchmaking fills with AI, AI takes over absent player, match settles with nobody connected", async () => {
  const a = await guest(`Solo_${run}`);
  const q = await api(a, "/api/lobby", { action: "quick", length: 3 });
  assert.equal(q.status, 200);
  // keep lobby alive by polling until the match starts
  let matchId = 0;
  for (let i = 0; i < 100 && !matchId; i++) {
    const s = await api(a, "/api/lobby");
    matchId = s.body.activeMatchId || 0;
    await sleep(200);
  }
  assert.ok(matchId, "match should start with AI fill");
  assert.equal((await me(a)).coins, 900);
  // never poll/act again: the server must finish the match on its own (AI takeover after timeouts)
  let row: any;
  for (let i = 0; i < 300; i++) {
    row = (await pool.query(`select status, settled, result from matches where id=$1`, [matchId])).rows[0];
    if (row.settled) break;
    await sleep(500);
  }
  assert.ok(row.settled, "match settled by server without client");
  const m = await me(a);
  assert.ok(m.coins === 900 || m.coins === 1100);
  assert.equal(m.matches, 1);
  assert.equal(m.activeMatchId, null);
  // ledger integrity: balance equals sum of transactions for every user in this run
  const drift = await pool.query(`select u.id from users u left join (select user_id, sum(delta) s from coin_transactions group by user_id) t on t.user_id=u.id where u.coins <> coalesce(t.s,0)`);
  assert.equal(drift.rows.length, 0);
});

test("voluntary leave: penalty restricts online play; fee is not refunded", async () => {
  const a = await guest(`Lv_${run}`);
  await api(a, "/api/lobby", { action: "quick", length: 3 });
  let matchId = 0;
  for (let i = 0; i < 100 && !matchId; i++) {
    matchId = (await api(a, "/api/lobby")).body.activeMatchId || 0;
    await sleep(200);
  }
  assert.ok(matchId);
  const l = await api(a, `/api/match/${matchId}`, { type: "leave" });
  assert.equal(l.body.penaltyMinutes, 3);
  assert.equal((await me(a)).coins, 900);
  const again = await api(a, "/api/lobby", { action: "quick", length: 3 });
  assert.equal(again.status, 403);
  assert.equal(again.body.error, "online_restricted");
});

test("concurrent matchmaking: 12 players form exactly 3 tables, no seat collisions", async () => {
  const cs = await Promise.all(Array.from({ length: 12 }, (_, i) => guest(`C12_${i}_${run}`)));
  const rs = await Promise.all(cs.map((c) => api(c, "/api/lobby", { action: "quick", length: 5 })));
  assert.ok(rs.every((r) => r.status === 200), JSON.stringify(rs.map((r) => r.body)));
  await sleep(500);
  const ms = await pool.query(`select distinct active_match_id id from users where public_id = any($1) and active_match_id is not null`, [cs.map((c) => c.pid)]);
  assert.equal(ms.rows.length, 3);
  for (const m of ms.rows) {
    const mp = await pool.query(`select count(distinct seat)::int n, count(*) filter (where is_bot)::int bots from match_players where match_id=$1`, [m.id]);
    assert.equal(mp.rows[0].n, 4);
    assert.equal(mp.rows[0].bots, 0);
  }
  for (const c of cs) assert.equal((await me(c)).coins, 800);
});
