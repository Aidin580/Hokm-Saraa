/**
 * Hokm Saraa realtime match server (WebSocket transport).
 *
 * A deliberately THIN shell around the existing authoritative
 * engine in src/server/match.ts — rules, deadlines, settle, the
 * 20s disconnect grace and AI takeover all stay exactly as they
 * are. This process only adds what serverless HTTP polling could
 * not give a live match:
 *
 *   - an independent tick (250ms): due transitions are swept even
 *     when every client is momentarily gone (bots never freeze
 *     because nobody polished), and state changes are PUSHED to
 *     connected seats within a tick instead of waiting for the
 *     client's next 1s poll;
 *   - instant resume: a reconnecting client re-authenticates with
 *     its session token and gets a full snapshot view (the same
 *     JSON the HTTP poll returns) — seat, turn and control are
 *     restored by the engine's existing beats/stable logic;
 *   - actions over the socket ({type:"action"}) with the same
 *     actionId idempotency the HTTP path uses.
 *
 * State lives in Postgres (Neon), never in this process: restart
 * the server and every match resyncs from the database. Clients
 * keep HTTP polling as a fallback whenever the socket is down, so
 * this server being absent/dead changes nothing.
 *
 * Deploy: see realtime/README.md (Dockerfile, Fly/Hetzner).
 * Env: PORT (default 8080), HOST (default 0.0.0.0), DATABASE_URL.
 */
import http from "node:http";
import { WebSocketServer, WebSocket } from "ws";
import { eq } from "drizzle-orm";
import { db } from "@/db";
import { matches } from "@/db/schema";
import { currentUser, effectiveStatus, type User } from "@/server/auth";
import { getMatchView, matchAction, sweepMatch } from "@/server/match";
import { HttpError } from "@/server/util";

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || "0.0.0.0";
const TICK_MS = 250;
const HEARTBEAT_MS = 5000;
const PING_MS = 10000;
const ACTION_TYPES = new Set([
  "play",
  "trump",
  "redeal",
  "tek",
  "tek_pass",
  "tek_give",
  "resume",
  "leave",
  "chat",
]);

interface Conn {
  ws: WebSocket;
  user: User;
  matchId: number;
  etag: string | null;
  alive: boolean;
  // token bucket (per-socket action rate limit)
  tokens: number;
  lastRefill: number;
}

const rooms = new Map<number, Set<Conn>>();
const allConns = new Set<Conn>();
const lastFp = new Map<number, string>();
const processing = new Set<number>();
const failRetryAt = new Map<number, number>();

function log(...args: unknown[]) {
  console.log(new Date().toISOString(), ...args);
}

function send(conn: Conn, obj: unknown) {
  if (conn.ws.readyState !== WebSocket.OPEN) return;
  try {
    conn.ws.send(JSON.stringify(obj));
  } catch (e) {
    console.error("ws send failed", e);
  }
}

/** Cheap change fingerprint over the persisted match state. */
function fingerprint(state: unknown, settled: boolean): string {
  const s = JSON.stringify(state ?? {});
  let h = 5381;
  for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) >>> 0;
  return `${s.length}-${h.toString(36)}-${settled ? 1 : 0}`;
}

/** Sends the current per-seat view when it changed (or forced). */
async function pushView(conn: Conn, force = false): Promise<void> {
  const { out, etag } = await getMatchView(conn.matchId, conn.user);
  if (force || etag !== conn.etag) {
    conn.etag = etag;
    send(conn, { type: "view", etag, view: out });
  }
}

function closeConn(conn: Conn, code = 1000, reason = "") {
  try {
    conn.ws.close(code, reason);
  } catch {
    /* already gone */
  }
  unregister(conn);
}

function unregister(conn: Conn) {
  allConns.delete(conn);
  const set = rooms.get(conn.matchId);
  if (set) {
    set.delete(conn);
    if (set.size === 0) {
      rooms.delete(conn.matchId);
      lastFp.delete(conn.matchId);
      failRetryAt.delete(conn.matchId);
    }
  }
}

async function broadcastViews(matchId: number): Promise<void> {
  const set = rooms.get(matchId);
  if (!set || set.size === 0) return;
  await Promise.all(
    [...set].map(async (conn) => {
      try {
        await pushView(conn);
      } catch (e) {
        if (e instanceof HttpError && (e.status === 403 || e.status === 404)) {
          send(conn, { type: "error", code: e.code, status: e.status });
          closeConn(conn, 4403, e.code);
        } else {
          console.error("ws push failed match", matchId, e);
        }
      }
    })
  );
}

/**
 * One match's maintenance pass: sweep when due, then push views
 * if the persisted state changed since the last broadcast.
 * Cheap when idle (one light select), active only on change.
 */
async function processMatch(matchId: number): Promise<void> {
  if (processing.has(matchId)) return;
  const set = rooms.get(matchId);
  if (!set || set.size === 0) return;
  processing.add(matchId);
  try {
    // After a failure, don't hammer a poisoned match every tick:
    // retry at most every 3s. Other matches are unaffected.
    const retryAt = failRetryAt.get(matchId);
    if (retryAt && retryAt > Date.now()) return;
    failRetryAt.delete(matchId);
    const [row] = await db
      .select({
        state: matches.state,
        settled: matches.settled,
        status: matches.status,
        nextWake: matches.nextWake,
      })
      .from(matches)
      .where(eq(matches.id, matchId))
      .limit(1);
    if (!row) {
      for (const conn of [...set]) {
        send(conn, { type: "error", code: "no_match", status: 404 });
        closeConn(conn, 4404, "no_match");
      }
      return;
    }
    if (row.status === "running" && (row.nextWake ?? 0) <= Date.now()) {
      await sweepMatch(matchId);
      const [row2] = await db
        .select({
          state: matches.state,
          settled: matches.settled,
        })
        .from(matches)
        .where(eq(matches.id, matchId))
        .limit(1);
      if (row2) {
        const fp2 = fingerprint(row2.state, row2.settled);
        if (fp2 !== lastFp.get(matchId)) {
          lastFp.set(matchId, fp2);
          await broadcastViews(matchId);
        }
        return;
      }
      return;
    }
    const fp = fingerprint(row.state, row.settled);
    if (fp !== lastFp.get(matchId)) {
      lastFp.set(matchId, fp);
      await broadcastViews(matchId);
    }
  } catch (e) {
    console.error("ws processMatch failed match", matchId, e);
    failRetryAt.set(matchId, Date.now() + 3000);
  } finally {
    processing.delete(matchId);
  }
}

function takeToken(conn: Conn): boolean {
  const now = Date.now();
  const refill = ((now - conn.lastRefill) / 1000) * 10;
  conn.tokens = Math.min(20, conn.tokens + refill);
  conn.lastRefill = now;
  if (conn.tokens < 1) return false;
  conn.tokens -= 1;
  return true;
}

async function handleMessage(conn: Conn, raw: unknown): Promise<void> {
  let msg: { type?: unknown; actionId?: unknown; body?: unknown };
  try {
    msg = JSON.parse(String(raw));
  } catch {
    send(conn, { type: "error", code: "bad_message", status: 400 });
    return;
  }
  if (msg?.type === "ping") {
    send(conn, { type: "pong" });
    return;
  }
  if (msg?.type !== "action") {
    send(conn, { type: "error", code: "bad_message", status: 400 });
    return;
  }
  const body = msg.body as Record<string, unknown> | null;
  if (!body || typeof body !== "object" || typeof body.type !== "string") {
    send(conn, { type: "error", code: "bad_input", status: 400 });
    return;
  }
  if (!ACTION_TYPES.has(body.type)) {
    send(conn, { type: "error", code: "bad_action", status: 400 });
    return;
  }
  if (!takeToken(conn)) {
    send(conn, { type: "error", code: "rate_limited", status: 429 });
    return;
  }
  const actionId =
    typeof msg.actionId === "string"
      ? msg.actionId.slice(0, 40)
      : typeof body.actionId === "string"
        ? body.actionId.slice(0, 40)
        : null;
  try {
    const result = await matchAction(
      conn.matchId,
      conn.user,
      actionId ? { ...body, actionId } : body
    );
    send(conn, { type: "ack", actionId, ok: true, result });
  } catch (e) {
    if (e instanceof HttpError) {
      send(conn, {
        type: "error",
        actionId,
        code: e.code,
        status: e.status,
      });
    } else {
      console.error("ws action failed match", conn.matchId, e);
      send(conn, { type: "error", actionId, code: "server_error", status: 500 });
    }
  }
  // Whatever the outcome, seats converge on the freshest state now.
  void processMatch(conn.matchId).catch((e) =>
    console.error("ws post-action process failed", e)
  );
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url || "/", "http://localhost");
  if (url.pathname === "/health" && req.method === "GET") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(
      JSON.stringify({
        ok: true,
        connections: allConns.size,
        matches: rooms.size,
      })
    );
    return;
  }
  res.writeHead(404, { "Content-Type": "application/json" });
  res.end(JSON.stringify({ error: "not_found" }));
});

const wss = new WebSocketServer({ noServer: true, maxPayload: 65536 });

function rejectUpgrade(socket: import("node:net").Socket, status: number, code: string) {
  try {
    socket.write(
      `HTTP/1.1 ${status} ${code}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`
    );
  } catch {
    /* socket already gone */
  }
  socket.destroy();
}

server.on("upgrade", (req, socket, head) => {
  void (async () => {
    const url = new URL(req.url || "/", "http://localhost");
    if (url.pathname !== "/ws") {
      rejectUpgrade(socket, 404, "not_found");
      return;
    }
    const token = url.searchParams.get("token") ?? "";
    const matchId = Number(url.searchParams.get("matchId"));
    if (!token || token.length > 100 || !Number.isInteger(matchId) || matchId <= 0) {
      rejectUpgrade(socket, 400, "bad_request");
      return;
    }
    let user: User | null = null;
    try {
      const fakeReq = new Request(url, {
        headers: { authorization: `Bearer ${token}` },
      });
      user = await currentUser(fakeReq);
    } catch (e) {
      console.error("ws auth lookup failed", e);
    }
    if (!user) {
      rejectUpgrade(socket, 401, "unauthorized");
      return;
    }
    if (effectiveStatus(user) !== "active") {
      rejectUpgrade(socket, 403, "account_not_active");
      return;
    }
    const authedUser = user;
    wss.handleUpgrade(req, socket, head, (ws) => {
      const conn: Conn = {
        ws,
        user: authedUser,
        matchId,
        etag: null,
        alive: true,
        tokens: 20,
        lastRefill: Date.now(),
      };
      allConns.add(conn);
      let set = rooms.get(matchId);
      if (!set) {
        set = new Set();
        rooms.set(matchId, set);
      }
      set.add(conn);
      log("ws connect user", authedUser.id, "match", matchId, "conns", set.size);

      ws.on("pong", () => {
        conn.alive = true;
      });
      ws.on("message", (data) => {
        void handleMessage(conn, data).catch((e) =>
          console.error("ws handleMessage failed", e)
        );
      });
      ws.on("close", () => {
        unregister(conn);
        log("ws disconnect user", authedUser.id, "match", matchId);
      });
      ws.on("error", (e) => {
        console.error("ws socket error user", authedUser.id, "match", matchId, e);
        unregister(conn);
      });

      // Initial snapshot — resume semantics: the reconnecting
      // client rebuilds its table from this (and from the beats
      // heartbeat that getMatchView performs).
      void (async () => {
        try {
          // Sweep failure must not kill the connection: the client
          // still needs its snapshot to render the table.
          try {
            await sweepMatch(matchId);
          } catch (e) {
            console.error("ws connect sweep failed match", matchId, e);
          }
          await processMatch(matchId);
          await pushView(conn, true);
        } catch (e) {
          if (e instanceof HttpError) {
            send(conn, { type: "error", code: e.code, status: e.status });
            closeConn(conn, e.status === 404 ? 4404 : 4403, e.code);
          } else {
            console.error("ws initial snapshot failed match", matchId, e);
            send(conn, { type: "error", code: "server_error", status: 500 });
            closeConn(conn, 4500, "server_error");
          }
        }
      })();
    });
  })().catch((e) => {
    console.error("ws upgrade failed", e);
    rejectUpgrade(socket, 500, "server_error");
  });
});

// Independent tick: matches with connected seats advance and push
// even if every client is momentarily silent.
const tickTimer = setInterval(() => {
  for (const matchId of rooms.keys()) {
    void processMatch(matchId);
  }
}, TICK_MS);

// Liveness heartbeat over the existing view path: getMatchView
// refreshes the seat's beats (deadline grace + stable-restore),
// so connected seats stay "seen" without client polling.
const heartbeatTimer = setInterval(() => {
  for (const conn of [...allConns]) {
    void pushView(conn).catch((e) => {
      if (e instanceof HttpError && (e.status === 403 || e.status === 404)) {
        send(conn, { type: "error", code: e.code, status: e.status });
        closeConn(conn, e.status === 404 ? 4404 : 4403, e.code);
      } else {
        console.error("ws heartbeat failed", e);
      }
    });
  }
}, HEARTBEAT_MS);

// Protocol-level ping/pong: silently dead sockets (half-open TCP
// after NAT drops) are terminated instead of haunting the room.
const pingTimer = setInterval(() => {
  for (const conn of [...allConns]) {
    if (conn.ws.readyState !== WebSocket.OPEN) continue;
    if (!conn.alive) {
      log("ws ping timeout, terminating user", conn.user.id, "match", conn.matchId);
      try {
        conn.ws.terminate();
      } catch {
        /* gone */
      }
      unregister(conn);
      continue;
    }
    conn.alive = false;
    try {
      conn.ws.ping();
    } catch {
      /* gone */
    }
  }
}, PING_MS);

process.on("unhandledRejection", (e) => {
  console.error("unhandledRejection", e);
});

let shuttingDown = false;
function shutdown(code = 0) {
  if (shuttingDown) return;
  shuttingDown = true;
  log("shutting down…");
  clearInterval(tickTimer);
  clearInterval(heartbeatTimer);
  clearInterval(pingTimer);
  for (const conn of [...allConns]) {
    send(conn, { type: "closing" });
    closeConn(conn, 1001, "server_restart");
  }
  wss.close();
  server.close(() => process.exit(code));
  setTimeout(() => process.exit(code), 3000).unref();
}
process.on("SIGTERM", () => shutdown(0));
process.on("SIGINT", () => shutdown(0));
process.on("uncaughtException", (e) => {
  console.error("uncaughtException", e);
  shutdown(1);
});

server.listen(PORT, HOST, () => {
  log(`hokm realtime listening on ${HOST}:${PORT} (ws path /ws, health /health)`);
});
