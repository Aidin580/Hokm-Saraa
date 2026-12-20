/**
 * Economy simulation for Hokm Sara. Run: npx tsx scripts/economy-sim.ts
 * Uses the real game engine + AI to measure win rates, then Monte-Carlo simulates player cohorts.
 * All fixed values from the spec are used unchanged: entry fees 100/200/300, prize = 2x fee per winner,
 * offline fee 50, rewarded ad 150 (uncapped). Other values come from DEFAULT_CONFIG.
 */
import { DEFAULT_CONFIG as C } from "../src/server/config";
import { COIN_PACKS } from "../src/lib/catalog";
import { chooseTrump, createGame, nextHand, playCard, resolveTrick, viewFor } from "../src/lib/hokm/engine";
import { aiPlay, aiTrump, Level } from "../src/lib/hokm/ai";
import { levelFromXp, totalXpForLevel } from "../src/server/economy";

function match(levels: Level[]): number {
  const g = createGame(3);
  while (g.phase !== "matchDone") {
    if (g.phase === "trump") chooseTrump(g, g.hakem, aiTrump(g.hands[g.hakem], levels[g.hakem]));
    else if (g.phase === "play") playCard(g, g.turn, aiPlay(viewFor(g, g.turn), levels[g.turn]));
    else if (g.phase === "trickDone") resolveTrick(g);
    else if (g.phase === "handDone") nextHand(g);
  }
  return g.winnerTeam!;
}
function winRate(a: Level, b: Level, n = 400) {
  let w = 0;
  for (let i = 0; i < n; i++) if (match([a, b, a, b]) === 0) w++;
  return w / n;
}
console.log("== Measured AI strength (team of seats 0&2 vs 1&3, 400 matches each, 3-hand) ==");
for (const [a, b] of [["medium", "easy"], ["hard", "medium"], ["hard", "easy"], ["hard", "hard"]] as [Level, Level][])
  console.log(`${a} vs ${b}: ${(winRate(a, b) * 100).toFixed(1)}% wins for ${a}`);

console.log("\n== Cohort simulation: 30 days, per-day averages ==");
const lens = [3, 5, 7] as const;
const fee = (l: number) => C.entryFee[String(l)];
const prize = (l: number) => fee(l) * 2;
const dailyWeekAvg = C.daily.reduce((a, d) => a + d.coins, 0) / 7;
interface Cohort { name: string; matchesPerDay: number; skill: number; adsPerDay: number; dailyLogin: number; offlinePerDay: number; len: (typeof lens)[number] }
const cohorts: Cohort[] = [
  { name: "casual (skill 50%)", matchesPerDay: 3, skill: 0.5, adsPerDay: 1, dailyLogin: 0.7, offlinePerDay: 2, len: 3 },
  { name: "regular (skill 55%)", matchesPerDay: 8, skill: 0.55, adsPerDay: 3, dailyLogin: 0.95, offlinePerDay: 2, len: 5 },
  { name: "grinder (skill 50%)", matchesPerDay: 25, skill: 0.5, adsPerDay: 10, dailyLogin: 1, offlinePerDay: 0, len: 5 },
  { name: "shark (skill 65%)", matchesPerDay: 15, skill: 0.65, adsPerDay: 4, dailyLogin: 1, offlinePerDay: 0, len: 7 },
];
for (const c of cohorts) {
  let coins = C.startingCoins, xp = 0, minCoins = coins, broke = 0;
  const days = 30;
  let adIncome = 0, dailyIncome = 0, matchNet = 0, offlineCost = 0;
  for (let d = 0; d < days; d++) {
    if (Math.random() < c.dailyLogin) { coins += dailyWeekAvg; dailyIncome += dailyWeekAvg; }
    for (let a = 0; a < c.adsPerDay; a++) { coins += C.adReward; adIncome += C.adReward; }
    for (let o = 0; o < c.offlinePerDay; o++) if (coins >= C.offlineFee) { coins -= C.offlineFee; offlineCost += C.offlineFee; }
    for (let m = 0; m < c.matchesPerDay; m++) {
      if (coins < fee(c.len)) { broke++; break; }
      coins -= fee(c.len);
      // human-vs-human (4 humans): winner share is zero-sum
      if (Math.random() < c.skill) { coins += prize(c.len); xp += C.xpWin[String(c.len)]; matchNet += prize(c.len) - fee(c.len); } else matchNet -= fee(c.len);
    }
    minCoins = Math.min(minCoins, coins);
  }
  console.log(`${c.name.padEnd(22)} end=${Math.round(coins).toString().padStart(6)} min=${Math.round(minCoins).toString().padStart(5)} ads/day=${(adIncome / days).toFixed(0).padStart(5)} daily/day=${(dailyIncome / days).toFixed(0).padStart(4)} offlineSink/day=${(offlineCost / days).toFixed(0).padStart(4)} matchNet/day=${(matchNet / days).toFixed(0).padStart(5)} level=${levelFromXp(xp).level} brokeDays=${broke}`);
}

console.log("\n== Faucets & sinks (per active player-day, design view) ==");
console.log(`Daily login average: ${dailyWeekAvg.toFixed(0)} coins/day`);
console.log(`Rewarded ad: ${C.adReward} coins each, uncapped (approved value). 10 ads/day = ${10 * C.adReward} coins/day`);
console.log(`PvP matches are zero-sum between humans (4*fee in, 2*fee*2 winners out): no net creation.`);
console.log(`Net faucet per match when 3 AI seats fill a lobby: human winner receives 2x fee, bot share unpaid => EV for skill s vs AI: ${[0.5, 0.6, 0.75].map((s) => `${s * 100}% -> ${((s * prize(3)) - fee(3)).toFixed(0)}`).join(", ")} coins per 3-hand match`);
console.log(`Offline fee sink: ${C.offlineFee} coins/match (burned).`);
console.log("\n== XP curve ==");
for (const lv of [2, 10, 25, 50, 75, 100]) console.log(`level ${lv}: total XP ${totalXpForLevel(lv)}`);
const w3 = C.xpWin["3"], w5 = C.xpWin["5"], w7 = C.xpWin["7"];
console.log(`wins to reach level 100 at 5-hand: ${Math.ceil(totalXpForLevel(100) / w5)}  (3-hand: ${Math.ceil(totalXpForLevel(100) / w3)}, 7-hand: ${Math.ceil(totalXpForLevel(100) / w7)})`);
console.log("\n== Coin packs ==");
for (const p of COIN_PACKS) console.log(`${p.id}: ${p.coins} coins, price ${p.price} IRT (regular ${p.undiscounted}, discount ${(p.discount * 100).toFixed(0)}%)`);
