import test from "node:test";
import assert from "node:assert/strict";
import {
  Card, GameState, chooseTrump, cid, createGame, legalCards, nextHand, newDeck, playCard,
  resolveTrick, secureInt, shuffle, trickWinnerOf, viewFor, teamOf, targetFor,
} from "../src/lib/hokm/engine";
import { aiPlay, aiTrump, Level } from "../src/lib/hokm/ai";

const c = (s: "S" | "H" | "D" | "C", r: number): Card => ({ s, r });

test("deck has 52 unique cards", () => {
  const d = newDeck();
  assert.equal(d.length, 52);
  assert.equal(new Set(d.map(cid)).size, 52);
});

test("secure shuffle is a permutation and not identity", () => {
  const d = shuffle(newDeck());
  assert.equal(new Set(d.map(cid)).size, 52);
  assert.notDeepEqual(d.map(cid), newDeck().map(cid));
  for (let i = 0; i < 1000; i++) assert.ok(secureInt(7) < 7);
});

test("hakem is the first seat that receives an Ace; deal sequence is consistent", () => {
  for (let i = 0; i < 200; i++) {
    const st = createGame(3);
    const rev = st.hakemReveal!;
    const last = rev[rev.length - 1];
    assert.equal(last.card.r, 14);
    assert.equal(last.seat, st.hakem);
    assert.ok(rev.slice(0, -1).every((p) => p.card.r !== 14));
    for (let k = 1; k < rev.length; k++) assert.equal(rev[k].seat, (rev[k - 1].seat + 1) % 4);
  }
});

test("first five cards go to hakem, then trump deals remaining so everyone has 13", () => {
  const st = createGame(5);
  assert.equal(st.hands[st.hakem].length, 5);
  assert.ok(st.hands.filter((_, i) => i !== st.hakem).every((h) => h.length === 0));
  chooseTrump(st, st.hakem, "H");
  assert.ok(st.hands.every((h) => h.length === 13));
  const all = st.hands.flat().map(cid);
  assert.equal(new Set(all).size, 52);
});

test("only hakem may choose trump, only in trump phase", () => {
  const st = createGame(3);
  assert.throws(() => chooseTrump(st, (st.hakem + 1) % 4, "S"));
  chooseTrump(st, st.hakem, "S");
  assert.throws(() => chooseTrump(st, st.hakem, "H"));
});

test("must follow suit; cannot play out of turn or a card not held", () => {
  const st = createGame(3);
  chooseTrump(st, st.hakem, "S");
  const h = st.hakem;
  assert.throws(() => playCard(st, (h + 1) % 4, st.hands[(h + 1) % 4][0]), /not_your_turn/);
  const lead = st.hands[h][0];
  playCard(st, h, lead);
  const s2 = (h + 1) % 4;
  const hasLead = st.hands[s2].some((x) => x.s === lead.s);
  const off = st.hands[s2].find((x) => x.s !== lead.s);
  if (hasLead && off) assert.throws(() => playCard(st, s2, off), /must_follow_suit/);
  assert.throws(() => playCard(st, s2, c("S", 99)), /card_not_in_hand/);
});

test("trick winner: highest lead suit wins, trump beats, highest trump wins", () => {
  const T = (cards: [number, Card][], trump: any) => trickWinnerOf(cards.map(([seat, card]) => ({ seat, card })), trump);
  assert.equal(T([[0, c("H", 5)], [1, c("H", 12)], [2, c("D", 14)], [3, c("H", 9)]], "S"), 1);
  assert.equal(T([[0, c("H", 5)], [1, c("H", 12)], [2, c("S", 2)], [3, c("H", 14)]], "S"), 2);
  assert.equal(T([[0, c("H", 5)], [1, c("S", 3)], [2, c("S", 9)], [3, c("D", 14)]], "S"), 2);
  assert.equal(T([[0, c("S", 5)], [1, c("S", 3)], [2, c("S", 9)], [3, c("D", 14)]], "S"), 2);
  assert.equal(T([[0, c("H", 5)], [1, c("D", 13)], [2, c("C", 9)], [3, c("D", 14)]], "S"), 0);
});

test("match lengths map to hands needed", () => {
  assert.deepEqual([3, 5, 7].map((n) => targetFor(n as 3)), [2, 3, 4]);
});

function playMatch(len: 3 | 5 | 7, levels: Level[]) {
  const st = createGame(len);
  let hakemHist: number[] = [st.hakem];
  let guard = 0;
  while (st.phase !== "matchDone" && guard++ < 5000) {
    if (st.phase === "trump") {
      chooseTrump(st, st.hakem, aiTrump(st.hands[st.hakem], levels[st.hakem]));
    } else if (st.phase === "play") {
      const v = viewFor(st, st.turn);
      playCard(st, st.turn, aiPlay(v, levels[st.turn]));
    } else if (st.phase === "trickDone") resolveTrick(st);
    else if (st.phase === "handDone") {
      const r = st.handResult!;
      const prev = st.hakem;
      nextHand(st);
      assert.equal(st.hakem, r.hakemTeamWon ? prev : (prev + 1) % 4, "hakem rotation");
      hakemHist.push(st.hakem);
    }
  }
  return st;
}

test("full AI matches complete correctly for all lengths/levels", () => {
  for (const len of [3, 5, 7] as const)
    for (const lv of ["easy", "medium", "hard"] as Level[]) {
      for (let i = 0; i < 15; i++) {
        const st = playMatch(len, [lv, lv, lv, lv]);
        assert.equal(st.phase, "matchDone");
        const w = st.winnerTeam!;
        assert.equal(st.handsWon[w], st.target);
        assert.ok(st.handsWon[1 - w] < st.target);
        assert.ok(st.handResult!.tricks[st.handResult!.winnerTeam] >= 7);
        // a hand ends as soon as one team reaches 7 tricks (engine behaviour), so at most 13 tricks were played
        assert.ok(st.handResult!.tricks[0] + st.handResult!.tricks[1] <= 13);
      }
    }
});

test("hard AI beats easy AI over many matches (sanity)", () => {
  let hardWins = 0;
  const N = 120;
  for (let i = 0; i < N; i++) {
    const st = playMatch(3, ["hard", "easy", "hard", "easy"]);
    if (st.winnerTeam === 0) hardWins++;
  }
  console.log(`hard team won ${hardWins}/${N} vs easy`);
  assert.ok(hardWins / N > 0.6);
});

test("view never leaks other hands or stock", () => {
  const st = createGame(3);
  chooseTrump(st, st.hakem, "D");
  const v = viewFor(st, 1);
  const json = JSON.stringify(v);
  for (const seat of [0, 2, 3]) for (const card of st.hands[seat]) {
    if (st.hands[1].some((x) => cid(x) === cid(card))) continue;
    assert.ok(!(v.hand.some((x) => cid(x) === cid(card))));
  }
  assert.ok(!("hands" in v) && !("stock" in v));
  assert.ok(!json.includes('"stock"'));
  assert.deepEqual(v.handCounts, [13, 13, 13, 13]);
});

test("legalCards is empty when not your turn", () => {
  const st = createGame(3);
  chooseTrump(st, st.hakem, "D");
  assert.equal(legalCards(st, (st.hakem + 1) % 4).length, 0);
  assert.equal(legalCards(st, st.hakem).length, 13);
  assert.equal(teamOf(0), teamOf(2));
});
