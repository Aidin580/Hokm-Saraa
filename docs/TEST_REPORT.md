# Test report (actual results)

Environment: Node 22, PostgreSQL local, Next.js 16 production build. Date of runs: this build session.

## 1. Game-engine unit tests — `tests/engine.test.ts` — **12/12 passed**
Deck integrity (52 unique), secure shuffle permutation, Hakem = first Ace in the dealt sequence (200 random games), first 5 cards to Hakem only → 13 each after trump, trump-phase/seat authorization, follow-suit enforcement, out-of-turn and not-in-hand rejection, trick winner (lead suit, trump over non-trump, highest trump), match lengths 3/5/7 → 2/3/4 hands, **full AI matches for every length × difficulty (15 each) complete with consistent scores and Hakem rotation**, no hidden-card/stock leakage in `PlayerView`.
AI strength measured with the real engine (400 matches each, team vs team): medium beats easy 89.8 %, hard beats easy 93.5 %, hard beats medium 53.3 % (hard-vs-medium margin is modest; hard-vs-hard 46.8 % ≈ symmetric). *Known: hard is only slightly stronger than medium.*

## 2. API / online integration — `tests/api.integration.test.ts` — **12/12 passed** (against the production build, `HOKM_TEST_SPEED=10`)
1. Guest creation, case-insensitive unique username, offensive-name filter, non-free avatar refused, auth required.
2. Username change policy (first change free, then paid; old name released immediately).
3. Daily reward: one claim/day; 5 concurrent claims → exactly one succeeds, balance correct.
4. Rewarded ads (sandbox mode): early completion refused, double credit refused, unknown nonce refused, forged callback refused.
5. Store: 3 concurrent buys → one charge; equip requires ownership; bundle/real-money/exclusive items locked.
6. Offline fee: 50 coins, idempotent per id, no XP.
7. Friends by numeric ID: request/accept; public profile has no coin field.
8. Reports → moderation queue; privilege escalation refused (player → admin API 403; moderator → config 403); report review is once-only; restriction blocks online matchmaking.
9. **Four human players**: fees deducted once (900), double-join refused, other players' hands/stock never present in views, non-member 403, forged out-of-turn move refused, full match played to the end, winners got exactly +200 and 50 XP, losers nothing, `activeMatchId` cleared, prize ledger has exactly 2 entries.
10. **Matchmaking fills with AI; the only human never polls again** → server finishes the match via AI takeover and settles it; coin ledger == balance for every user.
11. Voluntary leave: 3-minute online restriction, fee not refunded, immediate re-queue refused.
12. **12 concurrent players → exactly 3 tables**, 4 distinct seats each, no bots, every player charged once.
A real bug found and fixed by these tests: DB-pool exhaustion deadlock in guest creation (nested non-transaction query inside a transaction) and lobby fragmentation under concurrency (`SKIP LOCKED`) → advisory lock per table type.

## 3. Economy simulation — `scripts/economy-sim.ts`
See `docs/TECHNICAL.md` §Economy for the numbers and the documented inflation risk.

## 4. NOT tested (be aware)
- No Android build exists; nothing was run on a device. No performance profiling (CPU/GPU/memory/battery/startup) was done.
- The UI was **not rendered in a browser** in this environment (headless Chromium could not start: missing system libraries). It type-checks, builds and the server-rendered HTML returns 200, but animations, audio, RTL/LTR visuals, text overflow and small-screen layouts are **unverified**.
- Reconnect *stability* logic (5 consecutive heartbeats) and the 10 s disconnect grace are implemented but only the AI-takeover-with-absent-player path was exercised end-to-end.
- Leaderboard queries/rewards, notifications, lobby invitations (friend → lobby join), admin UI, push, real ads, payments, backups/restore: not tested automatically.
- Load/concurrency beyond 12 simultaneous players not measured.
