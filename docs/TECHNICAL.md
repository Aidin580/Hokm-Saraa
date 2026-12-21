# Hokm Sara — Technical documentation

## 0. Status matrix (read this first)

| Status | Items |
|---|---|
| **Completed and tested (automated)** | Hokm rules engine; AI (3 levels) legality + full-match completion; hidden-information-safe views; guest accounts, unique case-insensitive usernames + filter + change policy; daily reward (once/day, concurrency-safe); coin ledger idempotency; store buy/equip; offline fee; friends; reports + RBAC; 4-player online match end-to-end (fees, payout once, XP); AI takeover with no client; voluntary-leave penalty; 12-player concurrent matchmaking |
| **Implemented, not fully tested** | Turn deadlines & 10 s disconnect rule, stable-reconnect restoration (5 beats) and AFK takeover/"take back control"; lobby seat selection / friend invites / ready flow; leaderboards (daily/weekly/lifetime, Tehran periods, rank movement) and top-3 reward settlement; notifications; quick chat; version gate / update screen; offline-fee queue sync; admin API + `/admin` page; i18n FA/EN with RTL |
| **Implemented but UNVERIFIED visually** | The whole React UI (table, animations, audio, Persian/English layouts). It compiles and SSR returns 200, but it was never rendered in a browser here |
| **Partially implemented** | Ads (server-side nonce/credit pipeline + HMAC callback exist; **no ad network SDK**; banner slot only shows the required "no ad" notice); notifications (in-game only, no FCM); coin packs/bundles (catalog, prices, UI exist; purchase endpoint intentionally returns `payments_disabled`) |
| **Deferred** | Android packaging (APK), WebSocket/SSE transport (currently 700 ms polling), Bazaar/Myket billing + receipt validation, Tapsell integration, FCM push, backups/restore drill, GitHub repo, security scanning, device/performance profiling, per-category leaderboard movement for lifetime/wealth |
| **Blocked on you / external** | Any paid hosting; Firebase project + service account; Tapsell/ad-network account & SSV secret; Bazaar/Myket developer accounts + signing key; GitHub authorization; real-money enablement approval |

**There is no APK.** An Android build needs the Android SDK/signing credentials and a wrapper (Capacitor / TWA) that were not available or authorized here. Nothing is claimed about on-device behaviour.

## 1. Technology decision
Requirement set: Android-first, polished animation, server-authoritative multiplayer, one shared rules engine for offline+online, fast delivery. Options considered: native Kotlin (best perf, doubles the engine: Kotlin client + server rules), Flutter (good rendering, still needs a second implementation of the rules for the Node/other backend), React Native, a game engine (overkill for a 2D card game). **Chosen: TypeScript everywhere** — the *same* `src/lib/hokm/engine.ts` + `ai.ts` runs in the browser/WebView (offline) and on the server (online), which removes rule-divergence risk. Client = mobile-first React (Next.js App Router) with CSS animations (GPU-composited transforms) + WebAudio synthesized SFX; it can be wrapped with Capacitor/TWA for Bazaar/Myket. Trade-off: WebView animation headroom is lower than native/Flutter; needs profiling on low-end devices (not done).
Backend: Next.js route handlers + PostgreSQL (Drizzle). I did **not** verify current hosting prices/regional latency (no research done in this session) — see §9 for estimates marked as such.

## 2. Architecture
```
Client (React, mobile-first)  ──HTTPS+Bearer──►  Next.js API (route handlers)
   offline: engine+AI local                         ├─ auth/session (hashed tokens)
   online : renders PlayerView only                 ├─ lobby/matchmaking (row locks + advisory lock + unique seat index)
                                                    ├─ match service (authoritative state in matches.state, FOR UPDATE)
Sweeper (instrumentation.ts, 1 s) ─────────────►    ├─ economy (coin/xp ledgers, idempotency keys)
   advances due matches (AI/timeouts), lobbies,     ├─ store/inventory, daily, ads, leaderboard
   leaderboard reward settlement                    ├─ social (friends, reports, notifications)
                                                    └─ admin/moderation (RBAC + audit_log)
PostgreSQL (24 tables, see src/db/schema.ts)
```
Time-driven transitions are evaluated lazily by `advance()` on every poll **and** by the sweeper, so a match continues with nobody connected. Heartbeats are small targeted JSONB writes; state mutation happens only inside a row-locked transaction. Single-instance assumptions: in-memory rate limiter and one sweeper (run one instance, or move limiter to Postgres/Redis and use `FOR UPDATE SKIP LOCKED` leader election before scaling out).

## 3. Game engine (`src/lib/hokm/`)
Seats 0..3, play order seat→seat+1 (to the right), teams `seat % 2`. Phases: `trump → play → trickDone → (handDone) → matchDone`.
- `createGame`: secure shuffle (`crypto.getRandomValues`, rejection sampling), deal face-up one at a time from a random seat until an Ace; that seat is Hakem (reveal sequence exposed for animation).
- `startHand`: fresh shuffle; first 5 cards to Hakem only (per spec); `chooseTrump` deals the rest (Hakem +8, others 13).
- `playCard` validates phase, turn, ownership, follow-suit. `trickWinnerOf`: highest trump else highest led suit. A hand ends as soon as one team reaches 7 tricks (see §11). Match ends at ⌈N/2⌉ hands.
- `nextHand`: Hakem stays if his team won, else passes to seat+1 (his right).
- `viewFor(state, seat)` is the only data exposed to clients/AI: own hand, others' **counts**, public trick/history/score. `stock` and other hands never leave the server.
- AI (`ai.ts`): easy = random legal; medium = lead aces/low, win cheaply, trump when void, dump low; hard adds card counting (master cards), void inference from history, trump drawing, smarter discards. Measured strength is in `docs/TEST_REPORT.md`.

## 4. Online match rules implemented on the server
15 s turn timer (`deadlineFor`); offline at turn start ⇒ wait full 15 s, then AI; disconnected *during* turn ⇒ `min(15 s, lastSeen+10 s)`. Disconnect takeover (`aiReason=disconnect`) is released after 5 consecutive stable heartbeats (gaps ≤ 4.5 s); two consecutive timeouts ⇒ AFK takeover released only by explicit "take back control" (needs ≥3 stable beats). Voluntary `leave` ⇒ seat permanently AI, no prize/XP, penalty ladder from config (`3, 10, 30, 60, 180, 720, 1440` min). Normal disconnects never count as leave. Double submissions: state validation + per-seat `actionId` dedupe. Settlement happens inside the same transaction that finishes the match and is idempotent (`settled` flag + unique ledger keys).

## 5. Economy (all values in `app_config`, defaults in `src/server/config.ts`)
Fixed by the brief: fees 100/200/300; pool split equally between the two winners (200/400/600 each); offline fee 75 (burned, no rewards); ad reward 150, capped at 10 credited ads per user per Tehran day (`adDailyCap`); largest coin pack −15 %. Chosen by me: start 1000 coins; XP per win 50/90/130; level cost `60+12L+0.35L²` (L100 needs 180,255 XP ≈ 2,003 five-hand wins); daily 100/150/200+silver frame/250/300/400/600+gold frame (missing a whole Tehran day restarts the streak at day 1); leaderboard top-3 daily 300/200/100, weekly 3000/2000/1000 (+champion frame for #1), lifetime top-3 badge only; username change 400 coins; packs 1k/2.5k/5.5k/12k/26k/60k coins at 10 IRT/coin base with discounts 0/0/5/8/10/15 %.
Wealth board pays **no coins** (rich-get-richer loop); weekly #1 wealth gets only the frame.

**Simulation findings (30 days, `scripts/economy-sim.ts`):** casual ends ≈10.9k, regular ≈23k, grinder (10 ads/day) ≈51.8k, shark ≈67k coins from a 1k start. PvP between humans is zero-sum, so coin creation comes from **ads (150 each, uncapped), daily rewards (~286/day) and AI-filled tables**.
**Problem (not silently changed, as instructed):** the approved *uncapped* 150-coin ad reward is a large faucet (1,500 coins/day at 10 ads) while the only real sinks are the 50-coin offline fee, cosmetics and username changes ⇒ long-term inflation and cosmetics becoming trivially cheap. Also, tables filled with AI pay the winner 2×fee while the AI seat's share is unpaid ⇒ a skill-50 % player breaks even, a 60 % player gains +20 coins/match vs AI (farmable). **Proposed fixes (need your approval):** (a) per-hour ad cooldown or network-side frequency cap, or reduce reward after N ads; (b) scale cosmetic prices ×3–5 or add a recurring sink; (c) for AI-filled tables pay 2×fee only if both seats were human, otherwise refund-less zero payout or a reduced multiplier. All are one-line config/code changes.

## 6. Security model (implemented)
Bearer tokens (32 random bytes, stored SHA-256 hashed, 90-day expiry); scrypt password hashes for linked accounts; RBAC checked server-side on every admin route; input validation helpers + body-size cap; rate limits (guest, login, lobby, store, reports, ads, match endpoints); coin/XP ledgers with unique idempotency keys and `balance >= amount` guarded updates; row locks (`FOR UPDATE`) on users/lobbies/matches; unique indexes for seats, one-lobby-per-user, one-claim-per-day, one-reward-per-period; hidden-card safety by construction (`viewFor`); version gate (`x-app-version`, 426 `update_required`); suspended/banned accounts blocked; audit log for moderation/admin actions; announcements/config admin-only. Ads: client can never credit itself outside `adMode=sandbox`; production uses HMAC-signed server callback (`AD_CALLBACK_SECRET`) — **switch `adMode` to `server_callback` before release**.
Known gaps: token in `localStorage` (XSS risk; use Android Keystore/EncryptedSharedPreferences when wrapped); no password-reset flow; no CAPTCHA/device attestation for guest farming (IP rate limit only); offline fee deducted locally when there is no network can be bypassed by clearing storage (offline is non-competitive and awards nothing); `npm audit --omit=dev` reported 0 advisories at v0.2.21; no automated security scanning; moderation word lists are small and need curation.

## 7. API (all JSON, `Authorization: Bearer <token>`, header `x-app-version`)
| Endpoint | Purpose |
|---|---|
| `GET /api/config` | public: version gate, fees, daily table, announcements |
| `GET/POST /api/auth/guest` | check name / create guest account |
| `POST /api/auth/account` | `link` e-mail, `login`, `logout` |
| `GET/PATCH /api/me`, `POST /api/me/username` | snapshot+heartbeat, settings, rename |
| `GET/POST /api/daily` | status / claim |
| `POST /api/ads` | `start` nonce / `complete` (sandbox only); `POST /api/ads/callback` signed S2S credit |
| `GET/POST /api/store` | owned+packs / `buy` `equip` `unequip` `purchase`(disabled) |
| `POST /api/offline` | idempotent offline fee |
| `GET/POST /api/friends`, `GET /api/profile/:publicId`, `POST /api/report` | social |
| `GET/POST /api/notifications`, `GET /api/leaderboard?cat=&kind=` | |
| `GET/POST /api/lobby` | `quick create join invite seat ready leave start` |
| `GET/POST /api/match/:id` | own view / `play trump resume chat leave` |
| `GET/POST /api/admin` | moderator/admin console API |

## 8. Database
`src/db/schema.ts` (Drizzle). Apply with `npx drizzle-kit push` (no migration files were generated; generate with `drizzle-kit generate` before production). Tables: users, sessions, app_config, coin_transactions, xp_transactions, store_items, inventory, purchases, friend_requests, friendships, lobbies, lobby_members, matches (+beats), match_players, game_events, reports, moderation_actions, audit_log, notifications, announcements, daily_claims, ad_sessions, leaderboard_rewards, offline_fees.

## 9. Deployment, backups, costs, release
- **Deploy:** any Node 22 host + managed/own PostgreSQL; set `DATABASE_URL`, `AD_CALLBACK_SECRET`; run one app instance; put it behind HTTPS. `/api/health` is the health check.
- **Backups: NOT configured or tested.** Plan: nightly `pg_dump` + weekly full copy retained 4 weeks (provider snapshots if included), and a quarterly restore drill. Do not consider data protected until a restore has been proven.
- **Estimated running cost (unverified estimates, no pricing research done):** one small VM (1–2 vCPU/2 GB) + managed Postgres starter ≈ US$15–40/month at launch; polling transport costs ≈ 1.4 req/s per active player in a match, so ~1,000 concurrent players ≈ 1.4k req/s — plan for WebSocket/SSE before scaling.
- **Bazaar/Myket release checklist:** wrap web build (Capacitor/TWA), package `ir.hokmsara.game` (placeholder — set the real id and store URLs in `app_config.storeUrls`), sign with your own keystore (never commit), implement the stores' billing SDK + server receipt validation **before** setting `paymentsEnabled=true`, set `adMode=server_callback` and configure the ad network SSV, set `minVersion/latestVersion`, prepare Persian/English listing text and screenshots, test update-required flow. Nothing has been published or paid for.

## 10. Known limitations
Matches with empty seats are filled by AI after the matchmaking wait (default 20 s) rather than only by queued humans; matchmaking waits only inside lobbies of the same length. No match history / rematch (per brief). Offline quick chat absent. Rank movement only for daily/weekly wins and win-rate. Friend "online" is derived from `/api/me` heartbeat (≤45 s). Frame `fr_gold` (day 7) repeats give coins only when already owned. Hard AI is only slightly stronger than medium. Admin bootstrap is via SQL.

## 11. Product decisions (2026-12-20)
- A hand ends as soon as one team reaches 7 tricks (engine behaviour; supersedes §3's "always 13 tricks").
- Offline fee: 75 coins (`app_config.offlineFee`).
- Daily reward and rewarded ads are kept.
- No quick chat in offline mode.
- Daily streak resets to day 1 when a Tehran calendar day is missed (v0.2.22).
- Rewarded ads are capped at `adDailyCap` (10) credited per user per day (v0.2.22).
