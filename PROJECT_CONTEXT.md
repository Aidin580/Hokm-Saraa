# PROJECT_CONTEXT — Hokm Sara (AZHDRA Studio)

Supporting reference for development sessions. Verify important assumptions against the source. Last verified: 2026-12-20 (branch `stage1-housekeeping`, base commit `43c6f79`).

## 1. Stack and architecture
- **One TypeScript codebase**: Next.js 16 (App Router) + React 19 + Tailwind 4 client; route handlers as the API; PostgreSQL via Drizzle ORM (`src/db/schema.ts`, 24 tables).
- The **same rules engine** (`src/lib/hokm/engine.ts`) and AI (`ai.ts`) run in the browser (offline mode) and on the server (online mode).
- Online is **server-authoritative**: clients get only `viewFor(state, seat)` (own hand, others' card counts, public trick/history/score). Transport is **700 ms polling** (no WebSocket/SSE yet). A 1 s sweeper (`src/instrumentation.ts` → `src/server/sweeper.ts`) advances timers, AI takeovers, lobby fill and leaderboard settlement even with nobody connected.
- Auth: guest accounts, bearer token (SHA-256 hashed server-side, 90 days), optional e-mail link (scrypt). Token lives in `localStorage` on the client.
- No Android wrapper exists yet (planned Capacitor/TWA). No APK has been built.

## 2. Directories
| Path | Content |
|---|---|
| `src/lib/hokm/` | `engine.ts` (rules, `viewFor`), `ai.ts` (easy/medium/hard) |
| `src/lib/` | `i18n.tsx` (fa/en dictionaries, RTL/LTR), `catalog.ts` (cosmetics), `offlineGame.ts` (local match driver), `client.ts` (API client, pending offline-fee queue), `audio.ts` (WebAudio SFX) |
| `src/components/` | `App.tsx` (boot sequence, screens), `Table.tsx` (match UI), `ui.tsx` (Modal, Avatar, Card, toasts, AdBanner), `screens/*` (Boot, Home, Store, Social, Lobby, Settings, Match) |
| `src/server/` | `auth, config (defaults for app_config), economy (coin/xp ledgers), lobby, match, leaderboard, sweeper, notify, names, time, util` |
| `src/app/api/*` | REST endpoints (see `docs/TECHNICAL.md` §7); `src/app/admin` admin page |
| `tests/` | `engine.test.ts` (unit), `api.integration.test.ts` (needs running server + Postgres) |
| `scripts/economy-sim.ts` | 30-day economy simulation |
| `docs/` | `TECHNICAL.md`, `TEST_REPORT.md` (written by the original build session — partly stale, see §6) |

## 3. Existing gameplay systems (verified in source)
- Seats 0–3, play order seat → seat+1, teams = `seat % 2`. Hakem = first Ace in the one-by-one deal; first 5 cards to Hakem, then trump choice, then 13 each.
- **A hand ends as soon as a team has 7 tricks** (engine.ts ~L228). `docs/TECHNICAL.md` says "always plays 13 tricks" — the doc is wrong, or the engine changed. Needs owner confirmation (see §7 Q1).
- Match length 3/5/7 hands → first to ⌈N/2⌉ hands (2/3/4). Hakem stays if his team wins the hand, otherwise passes to his right.
- AI: easy / medium / hard, all consume only `PlayerView`. Hard = card counting + void inference.
- Online: lobbies (≤4), quick match, friend invites, ready flow, seat selection, fee 100/200/300 charged once at start, prize split to winners once, 15 s turns, disconnect/AFK AI takeover, leave penalty ladder, reconnect.
- Offline: local engine + AI, fee `cfg.offlineFee` (currently **75**, server config) charged through idempotent `/api/offline`; fee queued locally if no internet and synced later.
- Economy: coin/XP ledgers with unique idempotency keys, daily 7-day reward, rewarded-ad pipeline (sandbox mode only; no ad SDK), store/inventory/bundles (real-money purchase endpoint returns `payments_disabled`), leaderboards (daily/weekly/lifetime, Tehran time), friends (by numeric ID), quick chat (online), reports + admin/moderator console.

## 4. Verified status (this session)
| Check | Result |
|---|---|
| `tsc --noEmit` | passes |
| `eslint` | 24 errors (react-hooks purity/set-state-in-effect rules) — pre-existing, unchanged by stage 1 |
| `tests/engine.test.ts` | 12/12 after fixing a stale assertion (13-trick assumption) |
| `tests/api.integration.test.ts` | 12/12 after making the offline-fee test read the fee from `/api/config` (was hardcoded 50, config is 75) |
| Production build + server start | OK against local PostgreSQL 16 |
| UI rendered in real Chrome (390×844 mobile) | Onboarding, home, daily-reward modal, store (avatars), offline setup, offline match table all render; no page errors. **Full match play-through, English/LTR layouts, online lobby/match screens not yet visually verified.** |
| Android build / on-device behaviour / performance profiling | **Not done** (no SDK here; no device) |

## 5. Completed in stage 1 (`stage1-housekeeping`)
- "فارسی" → "پارسی" in the language selectors (Boot, Settings) per spec §14.
- Rules: small round "?" button (bottom corner of Home) + localized rules modal (fa/en). Spec §16.
- Modals now have a visible ✕ close button (previously only backdrop-tap/Escape — unusable with a phone keyboard-less flow).
- English dictionary had a Persian string for `noAd`; fixed.
- `drizzle.config.json` (hardcoded `postgres:postgres`) replaced by `drizzle.config.ts` reading `DATABASE_URL`.
- Stale tests fixed (see §4).

## 6. Known issues / gaps versus the master spec
| # | Spec § | Gap | Status |
|---|---|---|---|
| 1 | 15 | Suit icons are text glyphs (♠♥♣♦) — rendering depends on the device font; clubs particularly. Need a licensed consistent SVG set | not started |
| 2 | 9 | No match history (docs say "per brief"; spec wants history under Profile) and stats beyond wins/matches | not started |
| 3 | 12 | Only 1 free table theme (`tb_classic`); spec wants several free + coin-based ones | not started |
| 4 | 13 | Quick chat exists online only; none offline | decision needed |
| 5 | 4 | Offline/online selected-length semantics: UI says "3 hands/5/7"; spec says "wins required". Engine target is ⌈N/2⌉ | check wording |
| 6 | 19 | No profiling/measurements; polling transport (≈1.4 req/s per active player) | not started |
| 7 | 17 | Hosting/DB comparison not yet researched (docs contain unverified estimates) | not started |
| 8 | 22 | `docs/TEST_REPORT.md` untested items: reconnect stability, lobby invites, leaderboard, notifications, admin UI | not started |
| 9 | sec | `npm audit`: 4 moderate (dev tooling: drizzle-kit → esbuild); token in `localStorage`; no password reset; no CAPTCHA for guest farming | known |
| 10 | econ | Documented inflation risks (uncapped 150-coin ads; AI-filled tables pay 2×fee) — fixes proposed in `docs/TECHNICAL.md` §5, awaiting approval | needs approval |
| 11 | 20 | Daily reward + rewarded ads: owner wants to KEEP them (an earlier misunderstanding removed them; reverted). Modal now fades out and is fully unmounted on close; daily modal auto-closes after claim; backdrop blur removed (lighter on GPU) | done |

## 7. Product decisions
1. Hand ends at 7 tricks (engine as is). 2. Offline fee 75. 3. Daily reward and rewarded ads are KEPT; only the UI behaviour of the daily modal / "no ad" notice is to be refined (owner wants less device load). 4. No offline quick chat.

## 8. Local dev setup (verified)
```bash
npm ci
cp .env.example .env     # DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/app_db ; HOKM_TEST_SPEED=10 ; GUEST_RATE_LIMIT=1000 (tests only)
npx drizzle-kit push
npm run build && npm run start -- -p 3100
npx tsx --test tests/engine.test.ts
npx tsx --test tests/api.integration.test.ts   # needs the server on :3100 and the DB URL above
```

## Stage 2 (v0.1.0 candidate) changes
- Rewarded ad is offered when coins are below the entry fee (offline & online setup); placement `lowcoins` accepted by `/api/ads`.
- Toast container moved below the header (`top-[92px]`).
- Suit icons are now inline SVG (Material Design Icons, Apache-2.0; see THIRD_PARTY_LICENSES.md).
- `GET /api/history` + match history in own profile (real stored online matches only; offline matches are not recorded).
- New table themes: free tb_blue/tb_slate/tb_wine; paid tb_emerald 1200, tb_sand 1800, tb_night 2500. Store GET backfills free items for existing accounts.
- Performance measurement and hosting comparison: docs/HOSTING.md.
- Tests: API integration 13/13, typecheck clean.
