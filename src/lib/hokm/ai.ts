/**
 * Hokm AI. IMPORTANT: it only receives a PlayerView (what that seat legitimately knows):
 * own hand, public trick/history, trump, scores. It never sees other hands or the stock.
 * Difficulty changes decision quality only: easy plays randomly, medium and hard share
 * one strong heuristic and differ by blunder rate (medium ~7%, hard ~2%), with hard
 * also using master-card preferences in tight spots.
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
const honorSum = (cs: Card[]) => cs.reduce((a, c) => a + c.r, 0);

export function aiTrump(hand: Card[], level: Level, rng: Rng = secureInt): Suit {
  const score = (s: Suit) => {
    const cs = hand.filter((c) => c.s === s);
    const high = cs.reduce((a, c) => a + (c.r >= 14 ? 4 : c.r === 13 ? 3 : c.r === 12 ? 2 : c.r === 11 ? 1 : 0), 0);
    // Void/singleton side suits are ruffing power once trump is set.
    let shortage = 0;
    for (const o of SUITS) {
      if (o === s) continue;
      const n = hand.filter((c) => c.s === o).length;
      if (n === 0) shortage += 1.5;
      else if (n === 1) shortage += 0.75;
    }
    return cs.length * (level === "hard" ? 3 : 2.5) + high + shortage + (level === "hard" && cs.length >= 3 && cs.some((c) => c.r === 14) ? 2 : 0);
  };
  if (level === "easy" && rng(100) < 45) return pick(SUITS, rng);
  return SUITS.slice().sort((a, b) => score(b) - score(a) || rng(2) - 0.5)[0];
}

export function aiPlay(v: PlayerView, level: Level, rng: Rng = secureInt): Card {
  const legal = v.legal;
  if (!legal.length) throw new Error("no legal cards");
  if (legal.length === 1) return legal[0];
  if (level === "easy") return pick(legal, rng);
  // One shared brain; levels differ by blunder rate.
  if (rng(100) < (level === "medium" ? 7 : 2)) return pick(legal, rng);
  return v.trick.length === 0 ? lead(v, level) : follow(v, level);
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

function lead(v: PlayerView, level: Level): Card {
  const hand = v.hand;
  const trump = v.trump;
  const nonTrump = hand.filter((c) => c.s !== trump);
  const opp = [(v.seat + 1) % 4, (v.seat + 3) % 4];
  const trumpsOut = trump ? unseen(v, trump).length : 0;
  const oppVoid = (s: Suit) => opp.some((o) => knownVoid(v, o, s));

  // 1) Cash a safe master: a sure trick and the lead again. (It is only
  //    safe while no opponent is known void in its suit, else ruffed.)
  const masters = nonTrump.filter(
    (c) => isMaster(v, c) && (trumpsOut === 0 || !oppVoid(c.s))
  );
  if (masters.length) return highest(masters);

  const myTrumps = trump ? hand.filter((c) => c.s === trump) : [];
  if (trump && trumpsOut > 0 && myTrumps.length) {
    // 2) Ruling team with a long trump holding draws trump out.
    if (teamOf(v.seat) === teamOf(v.hakem) && myTrumps.length >= 4) {
      const top = highest(myTrumps);
      return isMaster(v, top) ? top : lowest(myTrumps);
    }
    // 3) Master trump with length, late or when trumps are nearly out:
    //    take control of the hand.
    const top = highest(myTrumps);
    if (
      myTrumps.length >= 3 &&
      isMaster(v, top) &&
      (v.tricksWon[teamOf(v.seat)] >= 4 || trumpsOut <= 3)
    ) {
      return top;
    }
  }

  if (nonTrump.length) {
    // 4) Establish our longest safe suit (no opponent void, so the
    //    trick cannot be ruffed for free): lead low from it to build
    //    winners. Prefer the strongest of the longest suits.
    const bySuit = SUITS.map((s) => nonTrump.filter((c) => c.s === s)).filter((a) => a.length);
    const safe = bySuit.filter((a) => !oppVoid(a[0].s));
    if (safe.length) {
      safe.sort((x, y) => y.length - x.length || honorSum(y) - honorSum(x));
      return lowest(safe[0]);
    }
    // Every non-trump suit is void in an opponent — cheapest concession.
    return lowest(nonTrump);
  }
  // Only trump cards left: cash the boss if we have it, else probe low.
  void level;
  return highest(hand);
}

function follow(v: PlayerView, level: Level): Card {
  const legal = v.legal;
  const leadSuit = v.trick[0].card.s;
  const winSeat = trickWinnerOf(v.trick, v.trump);
  const winCard = v.trick.find((p) => p.seat === winSeat)!.card;
  const myTeam = teamOf(v.seat);
  const partnerWinning = teamOf(winSeat) === myTeam;
  const last = v.trick.length === 3;
  const beats = (c: Card) => {
    const t = v.trick.concat([{ seat: v.seat, card: c }]);
    return trickWinnerOf(t, v.trump) === v.seat;
  };
  const winners = legal.filter(beats);
  const hasLead = legal[0].s === leadSuit;
  const trickNo = v.tricksWon[0] + v.tricksWon[1] + 1;
  const decisive =
    v.tricksWon[myTeam] === 6 || v.tricksWon[1 - myTeam] === 6 || trickNo >= 12;

  if (partnerWinning) {
    if (
      level === "hard" &&
      !last &&
      !isMaster(v, winCard) &&
      winCard.s !== v.trump &&
      winCard.r < 11 &&
      v.tricksWon[1 - myTeam] >= 4
    ) {
      // Partner's winner is fragile and opponents are scoring: secure
      // the trick with our master of the suit.
      const m = winners.filter((c) => isMaster(v, c));
      if (m.length) return lowest(m);
    }
    return discard(v, legal, hasLead);
  }
  if (winners.length) {
    if (level === "hard" && !last && hasLead && winners.length > 1) {
      // Third-hand-high: with opponents still to play, use a card
      // likely to hold the trick.
      const sure = winners.filter((c) => isMaster(v, c));
      if (sure.length) return lowest(sure);
    }
    if (!hasLead && !decisive) {
      // Ruffing in is the only way to win — but don't burn the trump
      // ace on a cheap early trick while plenty of trumps are out.
      const cheapest = lowest(winners);
      if (cheapest.r === 14 && trickNo <= 9 && v.trump && unseen(v, v.trump).length > 2) {
        return discard(v, legal, hasLead);
      }
    }
    return lowest(winners);
  }
  return discard(v, legal, hasLead);
}

function discard(v: PlayerView, legal: Card[], hasLead: boolean): Card {
  if (hasLead) return lowest(legal);
  const nonTrump = legal.filter((c) => c.s !== v.trump);
  if (!nonTrump.length) return lowest(legal);
  // Never throw a known winner away if anything else will do.
  const pool0 = nonTrump.filter((c) => !isMaster(v, c));
  const pool = pool0.length ? pool0 : nonTrump;
  // Shed from the longest remaining suit (building a void for ruffs).
  const bySuit = SUITS.map((s) => pool.filter((c) => c.s === s)).filter((a) => a.length);
  bySuit.sort((a, b) => b.length - a.length);
  return lowest(bySuit[0]);
}

export const inHand = (hand: Card[], c: Card) => hand.some((h) => sameCard(h, c));

// ---- house-ability decisions (AI only ever sees its own view) ----
export function aiRedealWants(hand: Card[], level: Level, used: number, rng: Rng = secureInt): boolean {
  if (!hand.every((c) => c.r < 10)) return false;
  if (level === "hard") return used < 3;
  if (level === "medium") return used < 2 && rng(100) < 70;
  return used < 1 && rng(100) < 35;
}

/** Tek-kart declaration: worth it when the lone trump is a real card.
 *  trumpRank is the rank (2..14) of the seat's only trump, if known. */
export function aiTekWants(level: Level, trumpRank?: number, rng: Rng = secureInt): boolean {
  if (level === "easy") return rng(100) < 30;
  if (trumpRank == null) return level === "hard" ? rng(100) < 85 : rng(100) < 65;
  const p =
    level === "hard"
      ? trumpRank >= 12 ? 95 : trumpRank === 11 ? 75 : trumpRank === 10 ? 50 : 25
      : trumpRank >= 12 ? 85 : trumpRank === 11 ? 55 : trumpRank === 10 ? 35 : 15;
  return rng(100) < p;
}

/** Partner's return card for a tek-kart exchange: shed the weakest
 *  non-trump card (never break up partner's trump holding). */
export function aiTekCard(v: PlayerView, level: Level, rng: Rng = secureInt): Card {
  if (level === "easy") return v.hand[rng(v.hand.length)];
  const nonTrump = v.hand.filter((c) => c.s !== v.trump);
  return lowest(nonTrump.length ? nonTrump : v.hand);
}
