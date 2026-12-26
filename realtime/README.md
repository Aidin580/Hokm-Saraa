# Hokm Saraa realtime server

WebSocket transport for online matches. It is a thin shell over the
authoritative engine in `src/server/match.ts`: the same rules,
deadlines, 20s disconnect grace, AI takeover and settlement apply —
this process only adds an independent 250ms tick, pushed views, and
socket actions with the same idempotency keys as HTTP.

State lives in Postgres, not in this process. If it dies, clients
fall back to the existing HTTP polling automatically; when it comes
back they reconnect and resync from a full snapshot.

## Protocol

Connect: `wss://<host>/ws?token=<session token>&matchId=<id>`

Client → server:

```json
{ "type": "ping" }
{ "type": "action", "actionId": "…", "body": { "type": "play", "card": "SA", "actionId": "…" } }
```

Server → client:

```json
{ "type": "view", "etag": "…", "view": { …the same JSON as GET /api/match/:id… } }
{ "type": "ack", "actionId": "…", "ok": true, "result": { … } }
{ "type": "error", "actionId": "…", "code": "not_your_turn", "status": 409 }
{ "type": "pong" }
{ "type": "closing" }
```

## Run locally

```bash
npm --prefix realtime install
DATABASE_URL=<postgres url> ./realtime/node_modules/.bin/tsx realtime/server.ts
# health: curl localhost:8080/health
```

## Deploy

Env vars: `DATABASE_URL` (same Neon string as the web app), `PORT`
(default 8080).

### Fly.io (~$2–3/mo, one machine)

```bash
cp realtime/fly.toml.example fly.toml   # set your app name inside
fly launch --no-deploy
fly secrets set DATABASE_URL=<neon url>
fly deploy
# -> wss://<app>.fly.dev/ws
```

### Any always-on VPS (Hetzner/Oracle/etc., Docker Compose)

```bash
DATABASE_URL=<neon url> docker compose -f realtime/docker-compose.yml up -d --build
# terminate TLS in front (Caddy/nginx) so clients can use wss://
```

## Point the app at it

Build the APK with the workspace URL baked in (the Android workflow
has a `ws_url` input; locally):

```bash
flutter build apk --release \
  --dart-define=API_URL=https://hokm-saraa.vercel.app \
  --dart-define=WS_URL=wss://<your-realtime-host>/ws
```

Empty `WS_URL` derives `wss://<api host>/ws` — only correct if the
realtime server shares the API host. If the socket can't connect,
the client silently uses HTTP polling (previous behavior).
