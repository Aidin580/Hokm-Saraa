/**
 * Hokm AI. IMPORTANT: it only receives a PlayerView (what that seat legitimately knows):
 * own hand, public trick/history, trump, scores. It never sees other hands or the stock.
 * Difficulty changes decision quality only.
 */
import {
  Card,
  PlayerView,
  Rng,
  SUITS,
  Suit,
  newDeck,
  secureInt,
  sameCard,
  teamOf,
  trickWinnerOf,
} from "./engine";

export type Level = "easy" | "medium" | "hard";

const pick = <T,>(a: T[], rng: Rng) => a[rng(a.length)];
const lowest = (a: Card[]) => a.reduce((m, c) => (c.r < m.r ? c : m));
const highest = (a: Card[]) => a.reduce((m, c) => (c.r > m.r ? c : m));

export function aiTrump(hand: Card[], level: Level, rng: Rng = secureInt): Suit {
  const score = (s: Suit) => {
    const cs = hand.filter((c) => c.s === s);
    const high = cs.reduce((a, c) => a + (c.r >= 14 ? 4 : c.r === 13 ? 3 : c.r === 12 ? 2 : c.r === 11 ? 1 : 0), 0);
    return cs.length * (level === "hard" ? 3 : 2.5) + high + (level === "hard" && cs.length >= 3 && cs.some((c) => c.r === 14) ? 2 : 0);
  };
  if (level === "easy" && rng(100) < 45) return pick(SUITS, rng);
  return SUITS.slice().sort((a, b) => score(b) - score(a) || rng(2) - 0.5)[0];
}

export function aiPlay(v: PlayerView, level: Level, rng: Rng = secureInt): Card {
  const legal = v.legal;
  if (!legal.length) throw new Error("no legal cards");
  if (legal.length === 1) return legal[0];
  if (level === "easy") return pick(legal, rng);
  return v.trick.length === 0 ? lead(v, level, rng) : follow(v, level, rng);
}

// ---- knowledge helpers (public info only) ----
function unseen(v: PlayerView, s: Suit): Card[] {
  const seen = new Set<string>();
  v.history.forEach((h) => seen.add(h.card.s + h.card.r));
  v.hand.forEach((c) => seen.add(c.s + c.r));
  return newDeck().filter((c) => c.s === s && !seen.has(c.s + c.r));
}
const isMaster = (v: PlayerView, c: Card) => unseen(v, c.s).every((u) => u.r < c.r);
/** Seats known to be void in suit s (they failed to follow it earlier this hand). */
function knownVoid(v: PlayerView, seat: number, s: Suit): boolean {
  return v.history.some((h) => h.seat === seat && h.lead === s && h.card.s !== s);
}

function lead(v: PlayerView, level: Level, rng: Rng): Card {
  const hand = v.hand;
  const trump = v.trump;
  const nonTrump = hand.filter((c) => c.s !== trump);
  if (level === "medium") {
    const aces = nonTrump.filter((c) => c.r === 14);
    if (aces.length) return pick(aces, rng);
    if (nonTrump.length) return rng(100) < 30 ? highest(nonTrump) : lowest(nonTrump);
    return highest(hand);
  }
  // hard
  const opp = [(v.seat + 1) % 4, (v.seat + 3) % 4];
  const trumpsOut = trump ? unseen(v, trump).length : 0;
  const masters = nonTrump.filter(
    (c) => isMaster(v, c) && (trumpsOut === 0 || !opp.some((o) => knownVoid(v, o, c.s)))
  );
  if (masters.length) return highest(masters);
  const myTrumps = hand.filter((c) => c.s === trump);
  if (trump && teamOf(v.seat) === teamOf(v.hakem) && myTrumps.length >= 4 && trumpsOut > 0) {
    return isMaster(v, highest(myTrumps)) ? highest(myTrumps) : lowest(myTrumps);
  }
  if (trump && myTrumps.length && isMaster(v, highest(myTrumps)) && myTrumps.length >= 3) return highest(myTrumps);
  if (nonTrump.length) {
    // lead low from our shortest non-trump suit (aims to create a void for ruffing) but avoid suits opp are void in
    const bySuit = SUITS.map((s) => nonTrump.filter((c) => c.s === s)).filter((a) => a.length);
    const safe = bySuit.filter((a) => !opp.some((o) => knownVoid(v, o, a[0].s)));
    const pool = safe.length ? safe : bySuit;
    pool.sort((a, b) => a.length - b.length);
    return lowest(pool[0]);
  }
  return lowest(hand);
}

function follow(v: PlayerView, level: Level, rng: Rng): Card {
  const legal = v.legal;
  const leadSuit = v.trick[0].card.s;
  const winSeat = trickWinnerOf(v.trick, v.trump);
  const winCard = v.trick.find((p) => p.seat === winSeat)!.card;
  const partnerWinning = teamOf(winSeat) === teamOf(v.seat);
  const last = v.trick.length === 3;
  const beats = (c: Card) => {
    const t = v.trick.concat([{ seat: v.seat, card: c }]);
    return trickWinnerOf(t, v.trump) === v.seat;
  };
  const winners = legal.filter(beats);
  const hasLead = legal[0].s === leadSuit;

  if (partnerWinning) {
    if (level === "hard" && !last && !isMaster(v, winCard) && winCard.s !== v.trump) {
      // partner may be beaten by someone behind us; overtake cheaply only with a master
      const m = winners.filter((c) => isMaster(v, c));
      if (m.length && winCard.r < 11) return lowest(m);
    }
    return discard(v, legal, hasLead, level);
  }
  if (winners.length) {
    if (level === "hard" && !last && hasLead && winners.length > 1) {
      // third-hand-high: with opponents still to play, use a card likely to hold
      const sure = winners.filter((c) => isMaster(v, c));
      if (sure.length) return lowest(sure);
    }
    return lowest(winners);
  }
  return discard(v, legal, hasLead, level);
}

function discard(v: PlayerView, legal: Card[], hasLead: boolean, level: Level): Card {
  if (hasLead) return lowest(legal);
  const nonTrump = legal.filter((c) => c.s !== v.trump);
  if (!nonTrump.length) return lowest(legal);
  if (level === "hard") {
    // throw away from our longest weak suit, never break an Ace/King holding unnecessarily
    const bySuit = SUITS.map((s) => nonTrump.filter((c) => c.s === s)).filter((a) => a.length);
    const weak = bySuit.filter((a) => highest(a).r < 13);
    const pool = weak.length ? weak : bySuit;
    pool.sort((a, b) => b.length - a.length);
    return lowest(pool[0]);
  }
  return lowest(nonTrump);
}

export const inHand = (hand: Card[], c: Card) => hand.some((h) => sameCard(h, c));

// ---- house-ability decisions (AI only ever sees its own view) ----
export function aiRedealWants(hand: Card[], level: Level, used: number, rng: Rng = secureInt): boolean {
  if (hand.some((c) => c.r === 10)) return false;
  if (level === "hard") return used < 3;
  if (level === "medium") return used < 2 && rng(100) < 70;
  return used < 1 && rng(100) < 35;
}

export function aiTekWants(level: Level, rng: Rng = secureInt): boolean {
  if (level === "hard") return rng(100) < 85;
  if (level === "medium") return rng(100) < 65;
  return rng(100) < 30;
}

/** Partner's return card for a tek-kart exchange: shed the weakest
 *  non-trump card (never break up partner's trump holding). */
export function aiTekCard(v: PlayerView, level: Level, rng: Rng = secureInt): Card {
  if (level === "easy") return v.hand[rng(v.hand.length)];
  const nonTrump = v.hand.filter((c) => c.s !== v.trump);
  return lowest(nonTrump.length ? nonTrump : v.hand);
}
