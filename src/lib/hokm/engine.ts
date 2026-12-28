/**
 * Hokm Sara — pure rules engine (no I/O). Used by BOTH the offline client and the
 * authoritative online server. Seats 0..3, play order is seat -> seat+1 (counter-clockwise,
 * i.e. to the right). Teams: seat % 2 (partners sit opposite: 0&2, 1&3).
 */
export type Suit = "S" | "H" | "D" | "C";
export interface Card {
  s: Suit;
  r: number; // 2..14 (14 = Ace)
}
export const SUITS: Suit[] = ["S", "H", "D", "C"];
export const SUIT_SYMBOL: Record<Suit, string> = { S: "♠", H: "♥", D: "♦", C: "♣" };
export const cid = (c: Card) => `${c.s}${c.r}`;
export const parseCard = (id: string): Card | null => {
  const m = /^([SHDC])(\d{1,2})$/.exec(id);
  if (!m) return null;
  const r = Number(m[2]);
  if (r < 2 || r > 14) return null;
  return { s: m[1] as Suit, r };
};
export const sameCard = (a: Card, b: Card) => a.s === b.s && a.r === b.r;
export const teamOf = (seat: number) => seat % 2;
export const nextSeat = (seat: number) => (seat + 1) % 4;

export type Rng = (n: number) => number; // uniform integer in [0, n)

/** Cryptographically secure unbiased integer (rejection sampling over getRandomValues). */
export function secureInt(n: number): number {
  const max = 0x100000000;
  const limit = max - (max % n);
  const buf = new Uint32Array(1);
  let x: number;
  do {
    globalThis.crypto.getRandomValues(buf);
    x = buf[0];
  } while (x >= limit);
  return x % n;
}

export function newDeck(): Card[] {
  const d: Card[] = [];
  for (const s of SUITS) for (let r = 2; r <= 14; r++) d.push({ s, r });
  return d;
}

export function shuffle<T>(arr: T[], rng: Rng = secureInt): T[] {
  const a = arr.slice();
  for (let i = a.length - 1; i > 0; i--) {
    const j = rng(i + 1);
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

export type Phase = "trump" | "play" | "trickDone" | "handDone" | "matchDone";

export interface PlayedCard {
  seat: number;
  card: Card;
}
export interface HistoryEntry extends PlayedCard {
  lead: Suit;
}
export interface HandResult {
  handNo: number;
  winnerTeam: 0 | 1;
  tricks: [number, number];
  hakemTeamWon: boolean;
  points: number; // points the winner scored this hand: 1, or 2/3 on a kot shutout
  kot: number; // 0 = no kot, 2 = kot, 3 = hakem kot (the hakem's team was shut out)
}

export interface GameState {
  handsLength: 3 | 5 | 7;
  target: number; // hands needed to win the match
  phase: Phase;
  hakem: number;
  trump: Suit | null;
  hands: Card[][]; // SERVER/OWNER ONLY
  stock: Card[]; // SERVER ONLY
  trick: PlayedCard[];
  leader: number;
  turn: number; // -1 when nobody can act
  tricksWon: [number, number];
  handsWon: [number, number];
  handNo: number;
  history: HistoryEntry[];
  lastTrick: { cards: PlayedCard[]; winner: number } | null;
  trickWinner: number | null;
  hakemReveal: PlayedCard[] | null;
  handResult: HandResult | null;
  winnerTeam: 0 | 1 | null;
  seq: number;
  // --- house abilities (this hand only, reset in startHand) ---
  redealDiscard: PlayedCard[] | null; // public: last 5 thrown by hakem
  redealsUsed: number;
  tekUsed: boolean[]; // per seat: single-trump exchange already declared
  pendingExchange: { from: number; card: Card } | null;
  lastExchange: { from: number; to: number; trumpCard: Card; givenCard: Card } | null;
  tekStage: "decide" | "exchange" | "announce" | null; // single-trump window at play start
  tekEligible: boolean[]; // frozen at chooseTrump: exactly 1 trump (hakem included)
  tekDecisions: ("declare" | "pass" | null)[]; // per seat, private until declared
  tekDeclared: number[]; // PUBLIC: seats who declared tek-kart (all 4 see this)
  tekQueue: number[]; // declared seats still awaiting their exchange, in order
  tekOutcome: "none" | "declared" | null; // closing announce flavour
}

export const partnerOf = (seat: number) => (seat + 2) % 4;

export class GameError extends Error {}

export const targetFor = (len: 3 | 5 | 7) => Math.ceil(len / 2);

const sortHand = (h: Card[]) =>
  h.sort((a, b) => SUITS.indexOf(a.s) - SUITS.indexOf(b.s) || b.r - a.r);

export function createGame(handsLength: 3 | 5 | 7, rng: Rng = secureInt): GameState {
  // Hakem determination: deal face-up one at a time until someone gets an Ace.
  const deck = shuffle(newDeck(), rng);
  const reveal: PlayedCard[] = [];
  let seat = rng(4);
  let hakem = seat;
  for (const card of deck) {
    reveal.push({ seat, card });
    if (card.r === 14) {
      hakem = seat;
      break;
    }
    seat = nextSeat(seat);
  }
  const st: GameState = {
    handsLength,
    target: targetFor(handsLength),
    phase: "trump",
    hakem,
    trump: null,
    hands: [[], [], [], []],
    stock: [],
    trick: [],
    leader: hakem,
    turn: hakem,
    tricksWon: [0, 0],
    handsWon: [0, 0],
    handNo: 1,
    history: [],
    lastTrick: null,
    trickWinner: null,
    hakemReveal: reveal,
    handResult: null,
    winnerTeam: null,
    seq: 0,
    redealDiscard: null,
    redealsUsed: 0,
    tekUsed: [false, false, false, false],
    pendingExchange: null,
    lastExchange: null,
    tekStage: null,
    tekEligible: [false, false, false, false],
    tekDecisions: [null, null, null, null],
    tekDeclared: [],
    tekQueue: [],
    tekOutcome: null,
  };
  startHand(st, rng);
  return st;
}

/** Collect all cards, reshuffle, deal first five to Hakem. */
export function startHand(st: GameState, rng: Rng = secureInt) {
  const deck = shuffle(newDeck(), rng);
  st.hands = [[], [], [], []];
  st.hands[st.hakem] = sortHand(deck.slice(0, 5));
  st.stock = deck.slice(5);
  st.trump = null;
  st.trick = [];
  st.tricksWon = [0, 0];
  st.history = [];
  st.phase = "trump";
  st.handResult = null;
  st.lastTrick = null;
  st.trickWinner = null;
  st.leader = st.hakem;
  st.turn = st.hakem;
  st.redealDiscard = null;
  st.redealsUsed = 0;
  st.tekUsed = [false, false, false, false];
  st.pendingExchange = null;
  st.lastExchange = null;
  st.tekStage = null;
  st.tekEligible = [false, false, false, false];
  st.tekDecisions = [null, null, null, null];
  st.tekDeclared = [];
  st.tekQueue = [];
  st.tekOutcome = null;
  st.seq++;
}

// ---------------------------------------------------------------------------
// House abilities
// 1) Hakem redeal ("بریز"): during trump selection, a hakem whose 5
//    cards are all under 10 (ranks 2-9 only) may throw all 5 face-up
//    draw 5 fresh ones (thrown cards are reshuffled into the stock).
//    Repeatable while the fresh five are still all under 10.
// 2) Tek-kart (single-trump exchange): when the full hand is dealt
//    (trump just chosen) a decision window opens. Every seat
//    (hakem included) holding exactly one trump privately decides
//    DECLARE or PASS (window has a 10s driver deadline; expiry =
//    pass). A DECLARE
//    is PUBLIC — all four seats see who is tek. Afterwards each
//    declarer's partner gives back one card of their choosing
//    (10s each, weakest card auto-given on expiry), then a closing
//    announce shows before the first trick. Play is gated until
//    the window finishes.
// ---------------------------------------------------------------------------
// Redeal condition ("under ten"): EVERY card is worth less
// than 10 — ranks 2-9 only, no 10/J/Q/K/A anywhere in the five.
export const allUnderTen = (hand: Card[]) => hand.every((c) => c.r < 10);

export function canRedeal(st: GameState, seat: number): boolean {
  return (
    st.phase === "trump" &&
    seat === st.hakem &&
    st.hands?.[seat]?.length === 5 &&
    allUnderTen(st.hands[seat])
  );
}

export function redeal(st: GameState, seat: number, rng: Rng = secureInt): Card[] {
  if (!canRedeal(st, seat)) throw new GameError("cannot_redeal");
  const thrown = st.hands[seat].slice();
  st.redealDiscard = thrown.map((card) => ({ seat, card }));
  const pool = shuffle([...thrown, ...st.stock], rng);
  st.hands[seat] = sortHand(pool.slice(0, 5));
  st.stock = pool.slice(5);
  st.redealsUsed++;
  st.seq++;
  return thrown;
}

/** Decision prompt is live for this seat right now: the window is
 *  in its decide stage, the seat was eligible when the hand was
 *  dealt (exactly one trump, hakem included) and has not yet
 *  decided. */
export function canTek(st: GameState, seat: number): boolean {
  return (
    st.tekStage === "decide" &&
    !!st.tekEligible?.[seat] &&
    st.tekDecisions?.[seat] == null
  );
}

/** Open the single-trump window (called by chooseTrump once the
 *  full hands are dealt). With nobody eligible the window skips
 *  straight to the closing announce. */
function openTekWindow(st: GameState) {
  st.tekDecisions = [null, null, null, null];
  st.tekDeclared = [];
  st.tekQueue = [];
  st.tekOutcome = null;
  // TEMPORARY BOOST (Dec 28, owner screenshot session — REVERT
  // to `=== 1` as soon as the Bazaar screenshots are taken):
  // eligibility widened from exactly-one-trump to 1-or-2 so the
  // tek window opens in most hands and both tek screenshots are
  // a few deals away. Hakem included (device report Dec 28:
  // hakem could not tek). Server-only; offline (Dart mirror)
  // keeps the true rule (exactly 1, hakem included).
  st.tekEligible = [0, 1, 2, 3].map(
    (seat) =>
      st.trump !== null &&
      st.hands[seat].filter((c) => c.s === st.trump).length <= 2,
  );
  if (st.tekEligible.some(Boolean)) {
    st.tekStage = "decide";
  } else {
    st.tekStage = "announce";
    st.tekOutcome = "none";
  }
}

/** Close the decision window: no declarations -> announce;
 *  otherwise exchanges run in declaration order. */
function closeTekDecide(st: GameState) {
  if (!st.tekQueue.length) {
    st.tekStage = "announce";
    st.tekOutcome = "none";
    return;
  }
  st.tekStage = "exchange";
  startNextExchange(st);
}

/** Put the queue head's sole trump into pendingExchange, skipping
 *  declarers whose trump has meanwhile moved (defensive — play is
 *  gated during the window, so this should not happen). */
function startNextExchange(st: GameState) {
  while (st.tekQueue.length) {
    const from = st.tekQueue[0];
    const card = st.hands[from].find((c) => c.s === st.trump);
    if (card) {
      st.pendingExchange = { from, card };
      return;
    }
    st.tekQueue.shift();
  }
  st.pendingExchange = null;
  st.tekStage = "announce";
  st.tekOutcome = "declared";
}

/** Record one eligible seat's window decision. The last decision
 *  auto-closes the window into exchanges / announce. */
export function tekDecide(st: GameState, seat: number, declare: boolean) {
  if (!canTek(st, seat)) throw new GameError("cannot_tek");
  st.tekDecisions[seat] = declare ? "declare" : "pass";
  if (declare) {
    st.tekDeclared.push(seat);
    st.tekQueue.push(seat);
  }
  st.seq++;
  const allDecided = [0, 1, 2, 3].every(
    (s) => !st.tekEligible[s] || st.tekDecisions[s] !== null,
  );
  if (allDecided) closeTekDecide(st);
}

/** Declare tek-kart (a window decision to declare). */
export function requestTek(st: GameState, seat: number) {
  tekDecide(st, seat, true);
}

export function respondTek(st: GameState, seat: number, give: Card) {
  if (!st.pendingExchange || st.phase !== "play") throw new GameError("no_exchange");
  const from = st.pendingExchange.from;
  const to = partnerOf(from);
  if (seat !== to) throw new GameError("not_exchange_partner");
  const tIdx = st.hands[from].findIndex((c) => sameCard(c, st.pendingExchange!.card));
  if (tIdx < 0) throw new GameError("trump_card_gone");
  const gIdx = st.hands[to].findIndex((c) => sameCard(c, give));
  if (gIdx < 0) throw new GameError("card_not_in_hand");
  const [trumpCard] = st.hands[from].splice(tIdx, 1);
  const [givenCard] = st.hands[to].splice(gIdx, 1);
  st.hands[from].push(givenCard);
  st.hands[to].push(trumpCard);
  sortHand(st.hands[from]);
  sortHand(st.hands[to]);
  st.tekUsed[from] = true;
  st.lastExchange = { from, to, trumpCard, givenCard };
  st.pendingExchange = null;
  st.tekQueue = st.tekQueue.filter((s) => s !== from);
  if (st.tekQueue.length) {
    startNextExchange(st);
  } else {
    st.tekStage = "announce";
    st.tekOutcome = "declared";
  }
  st.seq++;
}

/** Drop the pending exchange without moving any cards and move
 *  the window on (next queued exchange, or the announce). */
export function cancelTek(st: GameState) {
  if (!st.pendingExchange) return;
  const from = st.pendingExchange.from;
  st.pendingExchange = null;
  st.tekQueue = st.tekQueue.filter((s) => s !== from);
  if (st.tekStage === "exchange") {
    if (st.tekQueue.length) {
      startNextExchange(st);
    } else {
      st.tekStage = "announce";
      st.tekOutcome = "declared";
    }
  }
  st.seq++;
}

/** End the closing announce banner; first-trick play may begin. */
export function finishTekAnnounce(st: GameState) {
  if (st.tekStage !== "announce") return;
  st.tekStage = null;
  st.tekOutcome = null;
  st.tekEligible = [false, false, false, false];
  st.tekDecisions = [null, null, null, null];
  st.tekDeclared = [];
  st.tekQueue = [];
  st.seq++;
}

export function chooseTrump(st: GameState, seat: number, suit: Suit) {
  if (st.phase !== "trump") throw new GameError("not_trump_phase");
  if (seat !== st.hakem) throw new GameError("not_hakem");
  if (!SUITS.includes(suit)) throw new GameError("bad_suit");
  st.trump = suit;
  const stock = st.stock.slice();
  st.hands[st.hakem].push(...stock.splice(0, 8));
  for (let i = 1; i < 4; i++) st.hands[(st.hakem + i) % 4] = stock.splice(0, 13);
  st.stock = [];
  st.hands.forEach(sortHand);
  st.redealDiscard = null;
  st.phase = "play";
  st.leader = st.hakem;
  st.turn = st.hakem;
  openTekWindow(st);
  st.seq++;
}

export function legalCards(st: GameState, seat: number): Card[] {
  const hand = st.hands?.[seat] ?? [];
  if (st.tekStage) return [];
  if (st.phase !== "play" || st.turn !== seat) return [];
  if (st.trick.length === 0) return hand.slice();
  const lead = st.trick[0].card.s;
  const follow = hand.filter((c) => c.s === lead);
  return follow.length ? follow : hand.slice();
}

export function trickWinnerOf(trick: PlayedCard[], trump: Suit | null): number {
  const lead = trick[0].card.s;
  let best = trick[0];
  for (const p of trick.slice(1)) {
    const bt = best.card.s === trump;
    const pt = p.card.s === trump;
    if (pt && !bt) best = p;
    else if (pt && bt) {
      if (p.card.r > best.card.r) best = p;
    } else if (!pt && !bt && p.card.s === lead && best.card.s === lead && p.card.r > best.card.r) best = p;
  }
  return best.seat;
}

export function playCard(st: GameState, seat: number, card: Card) {
  if (st.phase !== "play") throw new GameError("not_play_phase");
  if (st.tekStage) throw new GameError("tek_window_open");
  if (st.turn !== seat) throw new GameError("not_your_turn");
  const idx = st.hands[seat].findIndex((c) => sameCard(c, card));
  if (idx < 0) throw new GameError("card_not_in_hand");
  if (!legalCards(st, seat).some((c) => sameCard(c, card))) throw new GameError("must_follow_suit");
  const [c] = st.hands[seat].splice(idx, 1);
  const lead = st.trick.length ? st.trick[0].card.s : c.s;
  st.trick.push({ seat, card: c });
  st.history.push({ seat, card: c, lead });
  if (st.trick.length === 4) {
    st.trickWinner = trickWinnerOf(st.trick, st.trump);
    st.phase = "trickDone";
    st.turn = -1;
  } else {
    st.turn = nextSeat(seat);
  }
  st.seq++;
}

/** Called after the trick has been displayed; collects it and advances the game. */
export function resolveTrick(st: GameState) {
  if (st.phase !== "trickDone" || st.trickWinner === null) throw new GameError("no_trick");
  const w = st.trickWinner;
  st.tricksWon[teamOf(w)]++;
  st.lastTrick = { cards: st.trick, winner: w };
  st.trick = [];
  st.trickWinner = null;
  st.seq++;
  if (st.tricksWon[0] >= 7 || st.tricksWon[1] >= 7) {
    const winnerTeam: 0 | 1 = st.tricksWon[0] >= 7 ? 0 : 1;
    // Kot scoring: a 7-0 shutout pays double — 3 points when the
    // shut-out team holds the hakem, otherwise 2. Points past the
    // target are subtracted back (bounce), so the match is won
    // only by landing exactly on the target.
    const loserTeam = (1 - winnerTeam) as 0 | 1;
    const shutout = st.tricksWon[loserTeam] === 0;
    const pts = shutout ? (loserTeam === teamOf(st.hakem) ? 3 : 2) : 1;
    let total = st.handsWon[winnerTeam] + pts;
    if (total > st.target) total = 2 * st.target - total;
    st.handsWon[winnerTeam] = total;
    st.handResult = {
      handNo: st.handNo,
      winnerTeam,
      tricks: [st.tricksWon[0], st.tricksWon[1]],
      hakemTeamWon: winnerTeam === teamOf(st.hakem),
      points: pts,
      kot: shutout ? pts : 0,
    };
    st.turn = -1;
    if (st.handsWon[winnerTeam] >= st.target) {
      st.phase = "matchDone";
      st.winnerTeam = winnerTeam;
    } else st.phase = "handDone";
  } else {
    st.phase = "play";
    st.leader = w;
    st.turn = w;
  }
}

/** Hakem stays if his team won; otherwise passes to the player on his right (next seat). */
export function nextHand(st: GameState, rng: Rng = secureInt) {
  if (st.phase !== "handDone" || !st.handResult) throw new GameError("hand_not_done");
  if (!st.handResult.hakemTeamWon) st.hakem = nextSeat(st.hakem);
  st.hakemReveal = null;
  st.handNo++;
  startHand(st, rng);
}

// ---------------------------------------------------------------------------
// Per-player view: the ONLY thing ever sent to a client or given to an AI.
// ---------------------------------------------------------------------------
export interface PlayerView {
  seat: number;
  handsLength: 3 | 5 | 7;
  target: number;
  phase: Phase;
  hakem: number;
  trump: Suit | null;
  hand: Card[];
  handCounts: number[];
  legal: Card[];
  trick: PlayedCard[];
  turn: number;
  leader: number;
  tricksWon: [number, number];
  handsWon: [number, number];
  handNo: number;
  history: HistoryEntry[];
  lastTrick: { cards: PlayedCard[]; winner: number } | null;
  trickWinner: number | null;
  hakemReveal: PlayedCard[] | null;
  handResult: HandResult | null;
  winnerTeam: 0 | 1 | null;
  seq: number;
  redealDiscard?: PlayedCard[] | null;
  tekUsed?: boolean[];
  pendingExchange?: { from: number; card: Card | null } | null;
  lastExchange?: { from: number; to: number; trumpCard: Card | null; givenCard: Card | null } | null;
  canRedeal?: boolean;
  canTek?: boolean;
  tekStage?: "decide" | "exchange" | "announce" | null;
  tekDeclared?: number[]; // public declarations, in order
  tekOutcome?: "none" | "declared" | null;
}

export function viewFor(st: GameState, seat: number): PlayerView {
  const inPair = (s: number) => seat === s || seat === partnerOf(s);
  return {
    seat,
    handsLength: st.handsLength,
    target: st.target,
    phase: st.phase,
    hakem: st.hakem,
    trump: st.trump,
    hand: (st.hands?.[seat] ?? []).slice(),
    handCounts: (st.hands ?? []).map((h) => h.length),
    legal: legalCards(st, seat),
    trick: st.trick.slice(),
    turn: st.turn,
    leader: st.leader,
    tricksWon: [...st.tricksWon] as [number, number],
    handsWon: [...st.handsWon] as [number, number],
    handNo: st.handNo,
    history: st.history.slice(),
    lastTrick: st.lastTrick,
    trickWinner: st.trickWinner,
    hakemReveal: st.hakemReveal,
    handResult: st.handResult,
    winnerTeam: st.winnerTeam,
    seq: st.seq,
    redealDiscard: st.redealDiscard ? st.redealDiscard.map((p) => ({ seat: p.seat, card: { ...p.card } })) : null,
    tekUsed: st.tekUsed ? [...st.tekUsed] : [false, false, false, false],
    pendingExchange: st.pendingExchange
      ? {
          from: st.pendingExchange.from,
          card: inPair(st.pendingExchange.from) ? { ...st.pendingExchange.card } : null,
        }
      : null,
    lastExchange: st.lastExchange
      ? {
          from: st.lastExchange.from,
          to: st.lastExchange.to,
          trumpCard: inPair(st.lastExchange.from) ? { ...st.lastExchange.trumpCard } : null,
          givenCard: inPair(st.lastExchange.from) ? { ...st.lastExchange.givenCard } : null,
        }
      : null,
    canRedeal: canRedeal(st, seat),
    canTek: canTek(st, seat),
    tekStage: st.tekStage ?? null,
    tekDeclared: st.tekDeclared ? [...st.tekDeclared] : [],
    tekOutcome: st.tekStage === "announce" ? (st.tekOutcome ?? null) : null,
  };
}
