# Hosting & database comparison (free tiers)

Researched 2026-12-20 from official docs/pricing pages. Limits change often — re-verify before deciding. Nothing was purchased or activated.

## What the game needs
- One long-running Node process (Next.js route handlers + 1 s sweeper in `instrumentation.ts`, in-process game state per match is DB-backed).
- PostgreSQL (Drizzle). 4 players × ~1.4 req/s polling ≈ light load, but the server must stay awake (sweeper handles timeouts/bots).
- Target: ~1-month closed test with a few players.

## App hosting
| Option | Free? | Sleep / limits | Fit |
|---|---|---|---|
| Render (Free web service) | Yes, no card | Spins down after 15 min without inbound traffic (HTTP or WebSocket messages); ~1 min cold start; 750 instance-hours/month; 512 MB RAM, 0.1 CPU; ephemeral disk | Works for tests, but the sweeper stops while asleep and the first player waits ~1 min. Active matches (polling) keep it awake. |
| Railway | Free plan: $1–5 credit/month (docs differ), services sleep when idle; 30-day trial with a one-time $5 grant, no sleep during trial; Hobby $5/mo | Credit can run out → services stop; egress billed | Good for the 1-month trial period; afterwards ~$5/mo for always-on. |
| Cloudflare Workers (Free) | Yes | 100k requests/day, 10 ms CPU/request; Node/Next + Postgres needs adapter work; 700 ms polling × several players can approach 100k/day | Not a drop-in fit; would need re-architecture (Durable Objects/WebSockets). Not recommended now. |

## PostgreSQL
| Option | Free tier | Caveats |
|---|---|---|
| Neon | No expiry; 1 GB storage/project, 100 CU-hours/month, scale-to-zero after 5 min (resume ~hundreds of ms), 5 GB egress | Constant polling keeps compute awake → 100 CU-hours ≈ 400 h at 0.25 CU, enough for ~16 days 24/7 at 0.25 CU; fine if traffic is intermittent. Compute suspends when quota is hit. |
| Supabase | 500 MB DB, 2 active projects, 5 GB egress | Pauses after 1 week of inactivity (manual restore) — fine if used weekly. |
| Render Postgres (Free) | 256 MB–1 GB (sources differ), ~97 connections | Expires (30–90 days per sources) — acceptable only for a one-month test. |
| MongoDB Atlas | Free M0 | Not usable without rewriting the data layer (schema is relational/Drizzle). Not recommended. |

## Recommendation (for a 1-month test)
1. App: Render Free *or* Railway trial; Render is simplest (no card) and acceptable with the cold-start caveat.
2. DB: Neon Free (permanent, scale-to-zero) — keep `DATABASE_URL` pooled connection string.
3. Before public release: move to an always-on paid instance (~$5–7/mo) — free tiers sleep and would pause the sweeper.
4. Set `adMode=server_callback`, keep secrets only in host env vars.

## Known risk
Polling at 700 ms keeps free instances awake and burns Neon compute hours; consider SSE/WebSocket or longer polling when idle (future stage).

## Measured client performance (headless Chrome, 390x844 @2x, desktop CPU — NOT a real phone)
One offline match, ~60 s, 19 card plays: median frame 16.7 ms (60 fps), p99 16.8 ms, worst 50 ms; 22 of 3706 frames >33 ms (0.6%); 0 long tasks; JS heap ≈ 7 MB; no page errors. Real low-end Android devices must be tested separately.
