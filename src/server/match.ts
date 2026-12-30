/**
 * Authoritative online match service.
 * - All state lives in matches.state (jsonb) and is only mutated inside a row-locked transaction.
 * - Time-driven transitions (bot moves, turn timeouts, trick collection) are evaluated lazily by `advance`,
 *   triggered by player polls AND by the background sweeper, so matches progress even if every client is gone.
 */
import { db } from "@/db";
import { gameEvents, matchPlayers, matches, users } from "@/db/schema";
import { and, eq, lte, sql } from "drizzle-orm";
import {
  GameState, PlayerView, cancelTek, canRedeal, canTek, chooseTrump, cid, finishTekAnnounce, nextHand, parseCard, partnerOf,
  playCard, redeal, resolveTrick, respondTek, sameCard, tekDecide, teamOf, viewFor, Suit, SUITS,
} from "@/lib/hokm/engine";
import { Level, aiPlay, aiRedealWants, aiTekCard, aiTekWants, aiTrump } from "@/lib/hokm/ai";
import { QUICK_CHAT } from "@/lib/catalog";
import { AppConfig, getConfig } from "./config";
import { DbOrTx, Tx, adjustCoins, grantXp, withLockTimeout } from "./economy";
import { notify } from "./notify";
import { HttpError } from "./util";
import type { User } from "./auth";

// HOKM_TEST_SPEED only exists so automated tests can run whole matches quickly. Production = 1.
const SPEED = Math.max(1, Number(process.env.HOKM_TEST_SPEED) || 1);
const T = (ms: number) => Math.round(ms / SPEED);
// 20s turn cap (was 15s): on flaky mobile networks a play POST
// routinely lands seconds after the tap; combined with the
// playerFirst race guard in mutate(), the tap wins instead of
// the timeout AI. The 20s DISCONNECT grace below is unchanged.
export const TURN_MS = T(20000);
// Grace for a vanished heartbeat before the AI takes the seat
// over: 20s, so brief mobile-network dips (Wi-Fi↔4G switch,
// elevator, tunnel) don't hand the player's cards to a bot.
export const DISCONNECT_MS = T(20000);
const STEP_MS = T(1300); // calm pacing between automated steps: bots must not insta-play after a human card (the 320ms enter + landing FX need ~1s of table time to read)
const jit = (ms: number) => Math.round(ms * (0.7 + Math.random() * 0.6)); // human-like bot pacing variance
const TRICK_MS = T(1500);
const HAND_MS = T(4500);
const DEAL_MS = T(2600);
const TRUMP_MS = T(1800);
const TEK_DECIDE_MS = T(10000); // single-trump decision window
const TEK_EXCHANGE_MS = T(10000); // partner's give-a-card deadline
const TEK_ANNOUNCE_MS = T(3000); // closing banner before first trick
// Presence gate (owner ruling Dec 28): finishing a match you barely
// attended used to pay a full prize — rejoining for the last seconds
// was enough. A seat now has to have controlled its own cards for at
// least this share of the match clock to collect prize + XP.
const MIN_PRESENT_SHARE = 0.6;
// Never gate until this much play has been on the clock, so old
// match rows (created before presence tracking) and matches that
// ended almost instantly are paid exactly as before.
const PRESENCE_MIN_SAMPLE_MS = T(90000);
// One accumulate pass can never credit more than this: a row that
// sat unswept (deploy, restart, external-cron gap) must not hand a
// seat minutes of free presence.
const PRESENCE_MAX_STEP_MS = T(45000);
// Regain control after 3 consecutive heartbeats; a gap of up
// to 15s between beats doesn't reset the counter (flaky links
// often gap 5-12s right when they come back, and the realtime
// heartbeat runs every 5s — an 8s window was reset by ordinary
// DB latency, so returning players never accumulated 3).
const STABLE_BEATS = 3;
const BEAT_GAP_MS = T(15000);

export type Beats = Record<string, { seen: number; beat: number; stable: number }>;
export interface SeatMeta {
  userId: number | null;
  bot: boolean;
  name: string;
  avatar: string;
  frame: string;
  cardBack: string;
  level: number;
  publicId: number | null;
  aiReason: "disconnect" | "afk" | "left" | null;
  timeouts: number;
  /** Wall-clock ms this seat was played by its own human (AI cover
   * time excluded) — the numerator of the settlement presence gate. */
  presentMs: number;
}
export interface MatchData {
  game: GameState;
  seats: SeatMeta[];
  turnStart: number;
  actAt: number;
  chat: { id: number; seat: number; code: string }[];
  chatSeq: number;
  lastChat: number[];
  done: string[]; // recent action ids per match (idempotency)
  exchangeAt: number; // tek-kart partner-response deadline (epoch ms)
  tekAt: number; // tek window deadline: decide expiry / announce end (epoch ms)
  presenceAt: number; // last presence checkpoint (epoch ms)
  playedMs: number; // match clock accumulated across checkpoints
}
type Row = typeof matches.$inferSelect;

/** Fill house-ability fields on states persisted before they existed. */
function normalizeGame(m: MatchData) {
  const g = m.game;
  g.redealDiscard ??= null;
  g.redealsUsed ??= 0;
  if (!Array.isArray(g.tekUsed) || g.tekUsed.length < 4) g.tekUsed = [false, false, false, false];
  g.pendingExchange ??= null;
  g.lastExchange ??= null;
  g.tekStage ??= null;
  if (!Array.isArray(g.tekEligible) || g.tekEligible.length < 4) g.tekEligible = [false, false, false, false];
  if (!Array.isArray(g.tekDecisions) || g.tekDecisions.length < 4) g.tekDecisions = [null, null, null, null];
  g.tekDeclared ??= [];
  g.tekQueue ??= [];
  g.tekOutcome ??= null;
  m.exchangeAt ??= 0;
  m.tekAt ??= 0;
}
/** View-only padding for malformed persisted state: guarantees the
 * collections buildView/viewFor dereference exist, so a damaged
 * match row degrades to a sparse view instead of throwing. */
function sanitizeForView(m: MatchData) {
  const g = m.game as unknown as { hands?: unknown; trick?: unknown; history?: unknown };
  if (!Array.isArray(g.hands)) g.hands = [[], [], [], []];
  while ((g.hands as unknown[]).length < 4) (g.hands as unknown[]).push([]);
  if (!Array.isArray(g.trick)) g.trick = [];
  if (!Array.isArray(g.history)) g.history = [];
  if (!Array.isArray(m.seats)) m.seats = [];
  while (m.seats.length < 4)
    m.seats.push({
      userId: null, bot: true, name: "?", avatar: "av_cyrus", frame: "fr_basic",
      cardBack: "cb_classic", level: 1, publicId: null, aiReason: null, timeouts: 0, presentMs: 0,
    });
}

interface Ev { seq: number; type: string; data: unknown }

export function newMatchData(game: GameState, seats: SeatMeta[], now: number): MatchData {
  const reveal = game.hakemReveal?.length ?? 0;
  const actAt = now + T(reveal * 160 + 3200);
  return { game, seats, turnStart: actAt, actAt, chat: [], chatSeq: 0, lastChat: [0, 0, 0, 0], done: [], exchangeAt: 0, tekAt: 0, presenceAt: now, playedMs: 0 };
}

/** Real expiry of an open tek window for THIS seat: the 20s turn cap
 * does not apply there — the tek stage runs its own 10s decide and
 * 10s exchange timers (and the 3s announce needs no clock because
 * nobody acts in it). Published so the client can show the window it
 * is actually inside instead of guessing. */
function tekDeadlineFor(m: MatchData, g: GameState, seat: number): number | null {
  const meta = m.seats[seat];
  if (!meta || meta.bot || controlled(meta)) return null;
  if (g.tekStage === "decide") return canTek(g, seat) ? m.tekAt || null : null;
  if (g.tekStage === "exchange") {
    const p = g.pendingExchange;
    return p && partnerOf(p.from) === seat ? m.exchangeAt || null : null;
  }
  return null;
}

function deadlineFor(m: MatchData, beats: Beats, seat: number, now: number): number {
  const base = m.turnStart + TURN_MS;
  const seen = beats[String(seat)]?.seen ?? 0;

  // Present and polling: the plain 15s turn cap applies.
  // Unseen for >3s (network dip): the turn waits until
  // last-seen + grace instead of the bare cap, so a brief dip
  // never burns the player's card. Returning before the grace
  // deadline restores the normal cap (and control — the seat is
  // only marked disconnected if still gone at the deadline).
  if (now - seen > 3000) {
    return Math.max(base, seen + DISCONNECT_MS);
  }

  return base;
}
const controlled = (s: SeatMeta) => s.bot || s.aiReason !== null;
// AI strength for a controlled seat: bots play the table level;
// a substitute AI covering a HUMAN seat plays at that player's
// own level (was flat "medium" for every human, so when a strong
// player dropped, their partner was dragged by a mid AI — the
// exact harm substitute AIs are meant to prevent).
const seatAiLevel = (meta: SeatMeta, tableLevel: Level): Level =>
  meta.bot
    ? tableLevel
    : meta.level >= 20
      ? "hard"
      : meta.level >= 5
        ? "medium"
        : "easy";
const actor = (g: GameState) => (g.phase === "trump" ? g.hakem : g.turn);

export function computeWake(m: MatchData, beats: Beats, now: number = Date.now()): number {
  const g = m.game;
  if (g.phase === "matchDone") return 9e15;
  let wake: number;
  if (g.phase === "trickDone" || g.phase === "handDone") {
    wake = m.actAt;
  } else {
    const s = m.seats[actor(g)];
    if (controlled(s)) {
      wake = m.actAt;
    } else {
      // Wake exactly when this actor's deadline fires (which may
      // be the extended reconnect grace, past turnStart+TURN_MS).
      wake = Math.max(m.actAt, deadlineFor(m, beats, actor(g), now) + 50);
    }
  }
  // The tek window drives its own wake-ups (AI decision pacing,
  // the 10s decision/exchange deadlines, the announce end) so the
  // match progresses even if every client has gone.
  if (g.tekStage) {
    if (g.tekStage === "decide") wake = Math.min(m.actAt, m.tekAt || m.actAt);
    else if (g.tekStage === "exchange") wake = Math.min(m.actAt, m.exchangeAt || m.actAt);
    else wake = m.tekAt || m.actAt;
  }
  return wake;
}

/** Timers after the window transitions into exchange/announce. */
function tekTimers(m: MatchData, now: number) {
  const g = m.game;
  if (g.tekStage === "exchange") {
    m.exchangeAt = now + TEK_EXCHANGE_MS;
    m.actAt = now + T(1500);
  } else if (g.tekStage === "announce") {
    m.tekAt = now + TEK_ANNOUNCE_MS;
    m.actAt = m.tekAt;
  }
}

/** Timers right after trump choice opens the tek window. */
function afterTrump(m: MatchData, now: number) {
  const g = m.game;
  if (g.tekStage === "decide") {
    m.tekAt = now + TEK_DECIDE_MS;
    m.actAt = now + TRUMP_MS;
  } else if (g.tekStage === "announce") {
    m.tekAt = now + TEK_ANNOUNCE_MS;
    m.actAt = m.tekAt;
  } else {
    m.actAt = now + TRUMP_MS;
  }
}

/** One step of the single-trump window. Returns "continue" when it
 *  changed something (loop again), "break" when merely waiting. */
function advanceTek(m: MatchData, now: number, level: Level, ev: Ev[]): "continue" | "break" {
  const g = m.game;
  if (g.tekStage === "decide") {
    if (!m.tekAt) { m.tekAt = now + TEK_DECIDE_MS; return "continue"; }
    for (let seat = 0; seat < 4; seat++) {
      if (!canTek(g, seat) || !controlled(m.seats[seat])) continue;
      if (now < m.actAt) return "break";
      const lvl = (m.seats[seat].bot ? level : "medium") as Level;
      const declare = aiTekWants(lvl, g.hands[seat].find((c) => c.s === g.trump)?.r);
      tekDecide(g, seat, declare);
      ev.push({ seq: g.seq, type: declare ? "tek_request" : "tek_pass", data: { seat, ai: true } });
      if (g.tekStage === "decide") m.actAt = now + jit(STEP_MS);
      else tekTimers(m, now);
      return "continue";
    }
    if (now >= (m.tekAt || now + TEK_DECIDE_MS)) {
      for (let seat = 0; seat < 4; seat++) {
        if (!canTek(g, seat)) continue;
        tekDecide(g, seat, false);
        ev.push({ seq: g.seq, type: "tek_pass", data: { seat, auto: true } });
      }
      tekTimers(m, now);
      return "continue";
    }
    return "break";
  }
  if (g.tekStage === "exchange") {
    if (!g.pendingExchange) {
      // Defensive: queue drained without a pending exchange.
      g.tekStage = "announce";
      g.tekOutcome = "declared";
      tekTimers(m, now);
      return "continue";
    }
    if (!m.exchangeAt) { m.exchangeAt = now + TEK_EXCHANGE_MS; return "continue"; }
    const fromSeat = g.pendingExchange.from;
    const pSeat = partnerOf(fromSeat);
    const pMeta = m.seats[pSeat];
    const stillValid = g.hands[fromSeat].some((c) => sameCard(c, g.pendingExchange!.card));
    if (!stillValid) {
      cancelTek(g);
      ev.push({ seq: g.seq, type: "tek_cancel", data: { seat: fromSeat } });
      if (g.tekStage === "exchange") { m.exchangeAt = now + TEK_EXCHANGE_MS; m.actAt = now + jit(STEP_MS); }
      else tekTimers(m, now);
      return "continue";
    }
    const finishExchange = () => {
      if (g.tekStage === "exchange") { m.exchangeAt = now + TEK_EXCHANGE_MS; m.actAt = now + jit(STEP_MS); }
      else tekTimers(m, now);
    };
    if (controlled(pMeta)) {
      if (now < m.actAt) return "break";
      const give = aiTekCard(viewFor(g, pSeat), seatAiLevel(pMeta, level));
      respondTek(g, pSeat, give);
      ev.push({ seq: g.seq, type: "tek_done", data: { seat: pSeat, card: cid(give), ai: true } });
      finishExchange();
      return "continue";
    }
    if (now >= (m.exchangeAt || now + TEK_EXCHANGE_MS)) {
      const give = aiTekCard(viewFor(g, pSeat), "medium");
      respondTek(g, pSeat, give);
      ev.push({ seq: g.seq, type: "tek_done", data: { seat: pSeat, card: cid(give), auto: true } });
      finishExchange();
      return "continue";
    }
    return "break";
  }
  // announce: hold the closing banner, then release the first trick
  if (now < (m.tekAt || m.actAt)) return "break";
  const outcome = g.tekOutcome;
  finishTekAnnounce(g);
  ev.push({ seq: g.seq, type: "tek_close", data: { outcome } });
  m.actAt = now + jit(STEP_MS);
  m.turnStart = m.actAt;
  return "continue";
}

function aiMove(m: MatchData, seat: number, level: Level, ev: Ev[]) {
  const g = m.game;
  if (g.phase === "trump") {
    if (canRedeal(g, seat) && aiRedealWants(g.hands[seat], level, g.redealsUsed ?? 0)) {
      const thrown = redeal(g, seat);
      ev.push({ seq: g.seq, type: "redeal", data: { seat, cards: thrown.map(cid), ai: true } });
      return;
    }
    const suit = aiTrump(g.hands[seat], level);
    chooseTrump(g, seat, suit);
    ev.push({ seq: g.seq, type: "trump", data: { seat, suit, ai: true } });
  } else {
    const card = aiPlay(viewFor(g, seat), level);
    playCard(g, seat, card);
    ev.push({ seq: g.seq, type: "play", data: { seat, card, ai: true } });
  }
}

/** Process every time-driven transition that is due at `now`. */
export function advance(m: MatchData, beats: Beats, now: number, level: Level, ev: Ev[]): boolean {
  let changed = false;
  for (let i = 0; i < 600; i++) {
    const g = m.game;
    if (g.phase === "matchDone") break;
    // --- single-trump (tek-kart) window: decide -> exchange -> announce ---
    if (g.tekStage) {
      if (advanceTek(m, now, level, ev) === "continue") {
        changed = true;
        continue;
      }
      break;
    }
    if (g.phase === "trickDone") {
      if (now < m.actAt) break;
      resolveTrick(g);
      ev.push({ seq: g.seq, type: "trick", data: { lastTrick: g.lastTrick } });
      if ((g.phase as string) === "handDone") m.actAt += HAND_MS;
      else if ((g.phase as string) === "matchDone") ev.push({ seq: g.seq, type: "match_done", data: { winner: g.winnerTeam } });
      m.turnStart = m.actAt;
      changed = true;
      continue;
    }
    if (g.phase === "handDone") {
      if (now < m.actAt) break;
      ev.push({ seq: g.seq, type: "hand_done", data: g.handResult });
      nextHand(g);
      m.actAt += DEAL_MS;
      m.turnStart = m.actAt;
      changed = true;
      continue;
    }
    const seat = actor(g);
    const meta = m.seats[seat];
    let when: number;
    if (controlled(meta)) when = m.actAt;
    else when = Math.max(m.actAt, deadlineFor(m, beats, seat, now));
    if (now < when) break;
    if (!controlled(meta)) {
      const gone = now - (beats[String(seat)]?.seen ?? 0) > DISCONNECT_MS;
      if (gone) {
        meta.aiReason = "disconnect";
        if (beats[String(seat)]) beats[String(seat)].stable = 0;
      } else if (++meta.timeouts >= 2) meta.aiReason = "afk";
    }
    const wasTrump = g.phase === "trump";
    aiMove(m, seat, seatAiLevel(meta, level), ev);
    if (wasTrump) {
      afterTrump(m, now);
    } else {
      // Substitute AIs play at normal pace too (the old 1.6x
      // slowdown went away with the flat-medium strength cap).
      m.actAt = when + jit((g.phase as string) === "trickDone" ? TRICK_MS : STEP_MS);
      m.turnStart = m.actAt;
    }
    changed = true;
  }
  return changed;
}

/** Credit the wall time since the previous checkpoint: to the match
 * clock always, and to every seat whose human was actually in
 * control of it (a seat under AI cover — left, disconnected, AFK —
 * earns nothing). Numerator and denominator grow in the same pass,
 * so a match that goes unswept for a while stays ratio-neutral. */
function accumulatePresence(m: MatchData, now: number) {
  if (typeof m.presenceAt !== "number") m.presenceAt = now;
  if (typeof m.playedMs !== "number") m.playedMs = 0;
  const prev = m.presenceAt;
  m.presenceAt = now;
  if (!prev) return;
  const dt = Math.max(0, Math.min(now - prev, PRESENCE_MAX_STEP_MS));
  if (!dt) return;
  m.playedMs += dt;
  for (const s of m.seats) {
    if (typeof s.presentMs !== "number") s.presentMs = 0;
    if (s.bot || !s.userId || s.aiReason !== null) continue;
    s.presentMs += dt;
  }
}

function restoreControl(m: MatchData, beats: Beats) {
  m.seats.forEach((s, i) => {
    if (s.aiReason === "disconnect" && (beats[String(i)]?.stable ?? 0) >= STABLE_BEATS) {
      s.aiReason = null;
      s.timeouts = 0;
    }
  });
}

// ---------------------------------------------------------------------------
async function mutate<T>(
  matchId: number,
  fn: (ctx: { m: MatchData; row: Row; beats: Beats; now: number; tx: Tx; cfg: AppConfig; ev: Ev[] }) => Promise<T> | T,
  opts?: {
    // Player-action race guard: when true for the loaded state,
    // fn runs BEFORE the timeout advance, so the current actor's
    // own play — delivered seconds late by a slow network — is
    // honored instead of this same transaction first letting the
    // timeout AI move for them.
    playerFirst?: (ctx: { m: MatchData; row: Row; beats: Beats; now: number }) => boolean;
  }
): Promise<T> {
  const cfg = await getConfig();
  const pending = await db.transaction(async (tx) => {
    await withLockTimeout(tx);
    const [row] = await tx.select().from(matches).where(eq(matches.id, matchId)).for("update");
    if (!row) throw new HttpError(404, "no_match");
    const m = row.state as unknown as MatchData;
    normalizeGame(m);
    const beats = row.beats as Beats;
    const ev: Ev[] = [];
    let out!: T;
    let settleDue = false;
    if (row.status === "running") {
      const now = Date.now();
      accumulatePresence(m, now);
      const level = cfg.botLevel as Level;
      const playerFirst = opts?.playerFirst?.({ m, row, beats, now }) ?? false;
      if (!playerFirst) advance(m, beats, now, level, ev);
      restoreControl(m, beats);
      out = await fn({ m, row, beats, now, tx, cfg, ev });
      advance(m, beats, now, level, ev);
      settleDue = m.game.phase === "matchDone" && !row.settled;
      await tx
        .update(matches)
        .set({
          state: m as never,
          // An unsettled finish retries settlement in 30s (below)
          // instead of sleeping forever at computeWake's matchDone
          // horizon (9e15).
          nextWake: settleDue ? now + 30000 : computeWake(m, beats, now),
        })
        .where(eq(matches.id, matchId));
      if (ev.length)
        await tx
          .insert(gameEvents)
          .values(ev.map((e) => ({ matchId, seq: e.seq, type: e.type, data: e.data as never })))
          .onConflictDoNothing();
    } else {
      out = await fn({ m, row, beats, now: Date.now(), tx, cfg, ev });
    }
    return { out, settleDue };
  });
  if (pending.settleDue) {
    // Settlement runs in its OWN transaction after the endgame
    // state is safely persisted: a settle-side failure (constraint,
    // schema drift, transient DB error) must never roll the match
    // back into a frozen trickDone state. The 30s nextWake above
    // makes the sweep retry until it lands; coin/xp idempotency
    // keys make retries safe against double payment.
    try {
      await db.transaction(async (tx) => {
        await withLockTimeout(tx);
        const [row] = await tx.select().from(matches).where(eq(matches.id, matchId)).for("update");
        if (!row || row.settled) return;
        const m = row.state as unknown as MatchData;
        if (m.game.phase !== "matchDone") return;
        await settle(tx, row, m, cfg);
      });
    } catch (e) {
      console.error("settle failed match", matchId, e);
    }
  }
  return pending.out;
}

export const sweepMatch = (id: number) => mutate(id, () => null);

export async function sweepDueMatches() {
  // Oldest-due first: without an order the LIMIT can starve the
  // same tail of matches behind a backlog of due rows. The cap
  // comfortably exceeds what one sweep pass can owe at the
  // external cron's cadence, so a single pass drains the queue.
  const due = await db
    .select({ id: matches.id })
    .from(matches)
    .where(and(eq(matches.status, "running"), lte(matches.nextWake, Date.now())))
    .orderBy(matches.nextWake)
    .limit(30);
  for (const d of due) {
    try {
      await sweepMatch(d.id);
    } catch (e) {
      console.error("sweep match failed", d.id, e);
    }
  }
}

// ---------------------------------------------------------------------------
async function settle(tx: Tx, row: Row, m: MatchData, cfg: AppConfig) {
  const g = m.game;
  const win = g.winnerTeam!;
  const prize = cfg.winReward[String(row.length)] ?? (row.entryFee * 2); // fixed league reward per winner
  const xpWin = cfg.xpWin[String(row.length)] ?? 50;
  const players: Record<string, unknown>[] = [];
  for (let seat = 0; seat < 4; seat++) {
    const meta = m.seats[seat];
    const teamWon = teamOf(seat) === win;
    const left = meta.aiReason === "left";
    // Away at settlement (AI still covering the seat: voluntary
    // leave, disconnect or AFK takeover never reclaimed) earns
    // nothing even if the team won — a substitute AI played the
    // seat, not the player (device report Dec 28: a player who
    // was never in the match collected prize + XP). Reclaimed
    // seats have aiReason cleared, so brief dips still pay —
    // UNLESS they spent most of the match away: reclaiming the
    // seat for the last few seconds is not having played (the
    // presence gate below, owner ruling Dec 28).
    const played = typeof m.playedMs === "number" ? m.playedMs : 0;
    const present = typeof meta.presentMs === "number" ? meta.presentMs : null;
    const share = played >= PRESENCE_MIN_SAMPLE_MS && present !== null ? present / played : 1;
    const away = meta.aiReason !== null || share < MIN_PRESENT_SHARE;
    const paid = teamWon && !away && !!meta.userId;
    let coins = 0, xp = 0, levelBefore = meta.level, levelAfter = meta.level;
    if (meta.userId) {
      const uid = meta.userId;
      // Seat payments run inside a savepoint: one seat's data
      // problem (deleted user mid-match, prod schema drift such
      // as a missing ledger unique index) must roll back only
      // that seat — never the whole settlement, which would
      // freeze the finished match for every player forever.
      // Idempotency keys keep the outer 30s retry safe.
      await tx.execute(sql.raw(`savepoint settle_seat_${seat}`));
      try {
        const [u0] = await tx.select({ id: users.id }).from(users).where(eq(users.id, uid)).for("update");
        if (!u0) throw new Error(`settle seat user missing match=${row.id} seat=${seat} uid=${uid}`);
        // No abandonment ban (removed Dec 28): a seat still away
        // at settlement simply forfeits its entry fee below
        // (paid=false). Disconnects are mostly network accidents
        // on mobile — punishing them never helped the opponents,
        // and the substitute AI now plays at the player's level.
        if (paid) {
          await adjustCoins(tx, uid, prize, "match_prize", `prize:${row.id}:${uid}`, `match:${row.id}`);
          coins = prize;
          const r = await grantXp(tx, uid, xpWin, "match_win", `xp:${row.id}:${uid}`);
          xp = r.gained;
          levelBefore = r.before;
        }
        const [u] = await tx
          .update(users)
          .set({ matches: sql`${users.matches} + 1`, wins: sql`${users.wins} + ${paid ? 1 : 0}`, activeMatchId: null })
          .where(eq(users.id, uid))
          .returning({ level: users.level });
        if (!paid) levelBefore = u.level;
        levelAfter = u.level;
        await tx
          .update(matchPlayers)
          .set({ won: paid, coinsDelta: paid ? prize - row.entryFee : -row.entryFee, xpGained: xp, finishedAt: new Date() })
          .where(and(eq(matchPlayers.matchId, row.id), eq(matchPlayers.seat, seat)));
        await notify(tx, uid, "result", { matchId: row.id, won: paid, coins, xp });
        await tx.execute(sql.raw(`release savepoint settle_seat_${seat}`));
      } catch (e) {
        await tx.execute(sql.raw(`rollback to savepoint settle_seat_${seat}`));
        console.error("settle seat failed match", row.id, "seat", seat, e);
        coins = 0;
        xp = 0;
        levelBefore = meta.level;
        levelAfter = meta.level;
      }
    }
    players.push({
      seat, name: meta.name, avatar: meta.avatar, frame: meta.frame, bot: meta.bot, publicId: meta.publicId,
      team: teamOf(seat), won: teamWon, left, away, coins, xp, levelBefore, levelAfter,
      // Presence diagnostics (support/debug): share of the match clock
      // this seat actually played, and the gate result.
      presentShare: Math.round(share * 100) / 100, minPresentShare: MIN_PRESENT_SHARE,
      entryFee: meta.userId ? row.entryFee : 0,
    });
  }
  const result = { winnerTeam: win, handsWon: g.handsWon, length: row.length, players };
  // Sweep: a seat whose payment block rolled back above (per-seat
  // savepoint) still points activeMatchId at this finished match.
  // Clear every human seat unconditionally (same tx) so nobody is
  // stranded in_match — stuck resume banner, blocked lobby entry —
  // by one seat's settlement failure.
  for (let seat = 0; seat < 4; seat++) {
    const uid = m.seats[seat]?.userId;
    if (uid) {
      await tx
        .update(users)
        .set({ activeMatchId: null })
        .where(and(eq(users.id, uid), eq(users.activeMatchId, row.id)));
    }
  }
  await tx.update(matches).set({ status: "finished", settled: true, result: result as never, finishedAt: new Date() }).where(eq(matches.id, row.id));
  row.settled = true;
}

// ---------------------------------------------------------------------------
export interface MatchViewOut {
  id: number;
  status: string;
  length: number;
  entryFee: number;
  you: number;
  serverNow: number;
  turnStart: number;
  actAt: number;
  deadline: number | null;
  tekDeadline: number | null;
  game: Omit<PlayerView, "history">;
  seats: { seat: number; name: string; avatar: string; frame: string; level: number; publicId: number | null; bot: boolean; ai: boolean; cardBack: string }[];
  chat: { id: number; seat: number; code: string }[];
  result: unknown;
  canResume: boolean;
}

function buildView(row: Row, seat: number, now: number): MatchViewOut {
  const m = row.state as unknown as MatchData;
  normalizeGame(m);
  const beats = row.beats as Beats;
  const g = m.game;
  const { history: _h, ...pv } = viewFor(g, seat);
  void _h;
  const a = actor(g);
  const human = (g.phase === "play" || g.phase === "trump") && m.seats[a] !== undefined && !controlled(m.seats[a]);
  return {
    id: row.id,
    status: row.status,
    length: row.length,
    entryFee: row.entryFee,
    you: seat,
    serverNow: now,
    turnStart: m.turnStart,
    actAt: m.actAt,
    deadline: human ? deadlineFor(m, beats, a, now) : null,
    tekDeadline: tekDeadlineFor(m, g, seat),
    game: pv,
    seats: m.seats.map((s, i) => ({
      seat: i, name: s.name, avatar: s.avatar, frame: s.frame, level: s.level, publicId: s.publicId, bot: s.bot,
      ai: controlled(s), cardBack: s.cardBack,
    })),
    chat: m.chat,
    result: row.settled ? row.result : null,
    // A voluntary-leave seat can be taken back immediately (the
    // resume POST itself is the proof of return); afk/disconnect
    // seats still need 3 stable beats first.
    canResume:
      m.seats[seat].aiReason === "left" ||
      ((m.seats[seat].aiReason === "afk" ||
        m.seats[seat].aiReason === "disconnect") &&
        (beats[String(seat)]?.stable ?? 0) >= 3),
  };
}

function seatOf(row: Row, userId: number): number {
  const m = row.state as unknown as MatchData;
  const seat = m.seats.findIndex((s) => s.userId === userId);
  if (seat < 0) throw new HttpError(403, "not_in_match");
  return seat;
}

/** Weak ETag over everything in the per-user view EXCEPT the
 * volatile bits (serverNow; beats.seen). Includes the state hash
 * plus the few column/beat-derived fields that flip rarely
 * (settled/result, own-stable flag, computed deadline), so an
 * unchanged view polls as a cheap 304 AFTER the heartbeat ran. */
export function viewEtag(id: number, row: Row, deadline: number | null, stableOk: boolean): string {
  const s = JSON.stringify(row.state ?? {});
  let h = 5381;
  for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) >>> 0;
  return `W/"m${id}-${s.length}-${h.toString(36)}-${row.settled ? 1 : 0}${stableOk ? 1 : 0}-${deadline ?? 0}"`;
}

export async function getMatchView(matchId: number, user: User): Promise<{ out: MatchViewOut; etag: string }> {
  const now = Date.now();
  let [row] = await db.select().from(matches).where(eq(matches.id, matchId)).limit(1);
  if (!row) throw new HttpError(404, "no_match");
  const seat = seatOf(row, user.id);
  if (row.status === "running") {
    // heartbeat (small targeted write; no state lock)
    const b = (row.beats as Beats)[String(seat)] ?? { seen: 0, beat: 0, stable: 0 };
    const nb = { seen: now, beat: now, stable: now - b.beat <= BEAT_GAP_MS ? b.stable + 1 : 1 };
    (row.beats as Beats)[String(seat)] = nb;
    try {
      await db.transaction(async (tx) => {
        await withLockTimeout(tx);
        await tx.execute(
          sql`update matches set beats = jsonb_set(beats, ${`{${seat}}`}::text[], ${JSON.stringify(nb)}::jsonb, true) where id = ${matchId}`
        );
      });
    } catch (e) {
      // A row lock held by a stuck writer must not stall the view:
      // presence just turns stale for this poll; the next retries.
      console.error("getMatchView heartbeat failed match", matchId, e);
    }
    const meta = (row.state as unknown as MatchData).seats[seat];
    if (now >= row.nextWake || (meta.aiReason === "disconnect" && nb.stable >= STABLE_BEATS)) {
      try {
        await sweepMatch(matchId);
        [row] = await db.select().from(matches).where(eq(matches.id, matchId)).limit(1);
      } catch (e) {
        // A failing sweep must not take the view down with it: log
        // and serve the current (pre-sweep) state. The transaction
        // rolled back, so `row` is still coherent.
        console.error("getMatchView sweep failed match", matchId, e);
      }
    }
  }
  let out: MatchViewOut;
  try {
    out = buildView(row, seat, now);
  } catch (e) {
    // A view-build failure must never freeze a player out of a live
    // match: advance() keeps working, so without this the match
    // plays on behind a wall of 500s / silent socket. Log loudly,
    // pad malformed collections, retry once.
    console.error("buildView failed match", matchId, "user", user.id, e);
    sanitizeForView(row.state as unknown as MatchData);
    out = buildView(row, seat, now);
  }
  const stableOk = ((row.beats as Beats)[String(seat)]?.stable ?? 0) >= 3;
  return { out, etag: viewEtag(matchId, row, out.deadline, stableOk) };
}

export async function matchAction(matchId: number, user: User, body: Record<string, unknown>) {
  const type = body.type;
  const actionId = typeof body.actionId === "string" ? body.actionId.slice(0, 40) : null;
  return mutate(matchId, async ({ m, row, beats, now, tx, cfg, ev }) => {
    const seat = seatOf(row, user.id);
    const meta = m.seats[seat];
    const g = m.game;
    if (row.status !== "running") return { ok: true, finished: true };
    if (actionId) {
      if (m.done.includes(`${seat}:${actionId}`)) return { ok: true, duplicate: true };
      m.done.push(`${seat}:${actionId}`);
      if (m.done.length > 40) m.done.shift();
    }
    switch (type) {
      case "play":
      case "trump": {
        if (meta.aiReason) throw new HttpError(409, "ai_control");
        if (actor(g) !== seat) throw new HttpError(409, "not_your_turn");
        if (now < m.turnStart - 400) throw new HttpError(409, "too_early");
        try {
          if (type === "trump") {
            const suit = body.suit as Suit;
            if (!SUITS.includes(suit)) throw new HttpError(400, "bad_suit");
            chooseTrump(g, seat, suit);
            ev.push({ seq: g.seq, type: "trump", data: { seat, suit } });
            afterTrump(m, now);
          } else {
            const card = typeof body.card === "string" ? parseCard(body.card) : null;
            if (!card) throw new HttpError(400, "bad_card");
            playCard(g, seat, card);
            ev.push({ seq: g.seq, type: "play", data: { seat, card } });
            m.actAt = now + jit(g.phase === "trickDone" ? TRICK_MS : STEP_MS);
          }
        } catch (e) {
          if (e instanceof HttpError) throw e;
          throw new HttpError(409, (e as Error).message || "invalid_move");
        }
        meta.timeouts = 0;
        m.turnStart = m.actAt;
        return { ok: true };
      }
      case "redeal": {
        if (meta.aiReason) throw new HttpError(409, "ai_control");
        if (actor(g) !== seat) throw new HttpError(409, "not_your_turn");
        try {
          const thrown = redeal(g, seat);
          ev.push({ seq: g.seq, type: "redeal", data: { seat, cards: thrown.map(cid) } });
        } catch (e) {
          if (e instanceof HttpError) throw e;
          throw new HttpError(409, (e as Error).message || "cannot_redeal");
        }
        meta.timeouts = 0;
        // Brief beat so everyone sees the thrown cards before the
        // fresh five land; the trump deadline itself is unchanged.
        m.actAt = now + 1200;
        return { ok: true };
      }
      case "tek": {
        if (meta.aiReason) throw new HttpError(409, "ai_control");
        try {
          tekDecide(g, seat, true);
          ev.push({ seq: g.seq, type: "tek_request", data: { seat } });
        } catch (e) {
          if (e instanceof HttpError) throw e;
          throw new HttpError(409, (e as Error).message || "cannot_tek");
        }
        if (g.tekStage === "exchange" || g.tekStage === "announce") tekTimers(m, now);
        else m.actAt = now + jit(STEP_MS);
        return { ok: true };
      }
      case "tek_pass": {
        if (meta.aiReason) throw new HttpError(409, "ai_control");
        try {
          tekDecide(g, seat, false);
          ev.push({ seq: g.seq, type: "tek_pass", data: { seat } });
        } catch (e) {
          if (e instanceof HttpError) throw e;
          throw new HttpError(409, (e as Error).message || "cannot_tek");
        }
        if (g.tekStage === "exchange" || g.tekStage === "announce") tekTimers(m, now);
        else m.actAt = now + jit(STEP_MS);
        return { ok: true };
      }
      case "tek_give": {
        if (meta.aiReason) throw new HttpError(409, "ai_control");
        const card = typeof body.card === "string" ? parseCard(body.card) : null;
        if (!card) throw new HttpError(400, "bad_card");
        try {
          respondTek(g, seat, card);
          ev.push({ seq: g.seq, type: "tek_done", data: { seat, card: cid(card) } });
        } catch (e) {
          if (e instanceof HttpError) throw e;
          throw new HttpError(409, (e as Error).message || "cannot_tek_give");
        }
        meta.timeouts = 0;
        if (g.tekStage === "announce") tekTimers(m, now);
        else {
          if (g.tekStage === "exchange") m.exchangeAt = now + TEK_EXCHANGE_MS;
          m.actAt = now + jit(STEP_MS);
        }
        return { ok: true };
      }
      case "resume": {
        if (meta.aiReason !== "afk" && meta.aiReason !== "disconnect" && meta.aiReason !== "left") throw new HttpError(409, "cannot_resume");
        // Voluntary-leave returns need no stability proof (the
        // take-back button must show the moment they rejoin —
        // device report Dec 28: it never appeared while WS-live
        // poll suppression starved the beat counter).
        if (meta.aiReason !== "left" && (beats[String(seat)]?.stable ?? 0) < 3) throw new HttpError(409, "unstable_connection");
        meta.aiReason = null;
        meta.timeouts = 0;
        return { ok: true };
      }
      case "chat": {
        const code = body.code;
        if (!QUICK_CHAT.some((q) => q.id === code)) throw new HttpError(400, "bad_chat");
        if (now - m.lastChat[seat] < 1500) throw new HttpError(429, "rate_limited");
        m.lastChat[seat] = now;
        m.chat.push({ id: ++m.chatSeq, seat, code: code as string });
        if (m.chat.length > 8) m.chat.shift();
        return { ok: true };
      }
      case "leave": {
        if (meta.aiReason === "left") return { ok: true };
        meta.aiReason = "left";
        // Leaving carries no ban: the seat stays reserved
        // (activeMatchId kept — lobby can rejoin it, resume can
        // reclaim it) exactly like a disconnect, and a substitute
        // AI covers the seat (at the player's own level). At
        // settlement a seat still away forfeits its entry fee —
        // that economic consequence is the whole punishment.
        await tx
          .update(matchPlayers)
          .set({ leftVoluntarily: true })
          .where(and(eq(matchPlayers.matchId, row.id), eq(matchPlayers.seat, seat)));
        ev.push({ seq: g.seq, type: "leave", data: { seat } });
        return { ok: true };
      }
      default:
        throw new HttpError(400, "bad_action");
    }
  }, (type === "play" || type === "trump") ? {
    playerFirst: ({ m, row, beats, now }) => {
      const g = m.game;
      if (g.phase !== "play" && g.phase !== "trump") return false;
      if (g.tekStage) return false;
      const seat = seatOf(row, user.id);
      if (actor(g) !== seat) return false;
      if (controlled(m.seats[seat])) return false;
      // The actor's own move, delivered up to 5s past the deadline
      // (slow network), beats the timeout AI inside this tx.
      return now <= deadlineFor(m, beats, seat, now) + 5000;
    },
  } : undefined);
}

export type { DbOrTx };
