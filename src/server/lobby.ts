import { db } from "@/db";
import { friendships, lobbies, lobbyMembers, matchPlayers, matches, notifications, users } from "@/db/schema";
import { and, eq, inArray, isNull, lte, sql } from "drizzle-orm";
import { createGame, secureInt } from "@/lib/hokm/engine";
import { FREE_ITEMS, ITEM_MAP, SERVER_BOT_NAMES } from "@/lib/catalog";
import { AppConfig, getConfig } from "./config";
import { Tx, adjustCoins, withLockTimeout } from "./economy";
import { SeatMeta, newMatchData, computeWake, Beats } from "./match";
import { effectiveStatus, liveActiveMatchId, type User } from "./auth";
import { notify } from "./notify";
import { HttpError, rateLimit } from "./util";

const LENGTHS = [3, 5, 7];

async function lockLobby(tx: Tx, id: number) {
  await withLockTimeout(tx);
  const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, id)).for("update");
  if (!lb || lb.status !== "open") throw new HttpError(404, "no_lobby");
  return lb;
}

async function assertCanEnter(tx: Tx, userId: number, fee: number) {
  const [u] = await tx.select().from(users).where(eq(users.id, userId)).for("update");
  if (!u) throw new HttpError(404, "no_user");
  if (u.activeMatchId) {
    // A pointer to a finished/missing match (settle seat rolled
    // back) must not block entry forever: reconcile in-tx first.
    const [m] = await tx
      .select({ status: matches.status })
      .from(matches)
      .where(eq(matches.id, u.activeMatchId))
      .limit(1);
    if (m?.status === "running") {
      throw new HttpError(409, "in_match", { matchId: u.activeMatchId });
    }
    await tx.update(users).set({ activeMatchId: null }).where(eq(users.id, userId));
  }
  const m = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, userId)).limit(1);
  if (m.length) {
    // Stale membership (lobby already started/closed, or gone):
    // clean it up and let the user in instead of trapping them in
    // a 409 loop against a dead lobby.
    const [lb] = await tx
      .select({ status: lobbies.status })
      .from(lobbies)
      .where(eq(lobbies.id, m[0].lobbyId));
    if (!lb || lb.status !== "open") {
      await tx.delete(lobbyMembers).where(eq(lobbyMembers.userId, userId));
    } else {
      throw new HttpError(409, "in_lobby");
    }
  }
  if (u.coins < fee) throw new HttpError(402, "insufficient_coins", { fee });
  await tx.update(users).set({ lastSeenAt: new Date() }).where(eq(users.id, userId));
}

async function members(tx: Tx, lobbyId: number) {
  return tx.select().from(lobbyMembers).where(eq(lobbyMembers.lobbyId, lobbyId)).orderBy(lobbyMembers.seat);
}

function freeSeat(taken: number[], prefer: number[] = []) {
  for (const s of [...prefer, 0, 1, 2, 3]) if (!taken.includes(s)) return s;
  throw new HttpError(409, "lobby_full");
}

async function closeIfEmpty(tx: Tx, lobbyId: number) {
  const mem = await members(tx, lobbyId);
  if (!mem.length) await tx.update(lobbies).set({ status: "closed" }).where(eq(lobbies.id, lobbyId));
  return mem;
}

/** Start a match from a lobby. Entry fees are deducted here, atomically with match creation, never earlier. */
async function startLobby(tx: Tx, lobbyId: number, cfg: AppConfig) {
  const lb = await lockLobby(tx, lobbyId);
  const mem = await members(tx, lobbyId);
  const fee = cfg.entryFee[String(lb.length)];
  const ids = mem.map((x) => x.userId).sort((a, b) => a - b);
  const us = ids.length ? await tx.select().from(users).where(inArray(users.id, ids)).orderBy(users.id).for("update") : [];
  const now = Date.now();
  const ok = new Map(
    us
      .filter(
        (u) =>
          effectiveStatus(u) === "active" && u.coins >= fee && !u.activeMatchId &&
          !(u.onlineBanUntil && u.onlineBanUntil.getTime() > now) && !(u.restrictedUntil && u.restrictedUntil.getTime() > now)
      )
      .map((u) => [u.id, u])
  );
  const usedNames = new Set<string>();
  const seats: SeatMeta[] = [];
  for (let seat = 0; seat < 4; seat++) {
    const mm = mem.find((x) => x.seat === seat);
    const u = mm ? ok.get(mm.userId) : undefined;
    if (u) {
      seats.push({
        userId: u.id, bot: false, name: u.username, avatar: u.avatar, frame: u.frame, cardBack: u.cardBack,
        level: u.level, publicId: u.publicId, aiReason: null, timeouts: 0,
      });
    } else {
      let name = SERVER_BOT_NAMES[secureInt(SERVER_BOT_NAMES.length)];
      while (usedNames.has(name)) name = SERVER_BOT_NAMES[secureInt(SERVER_BOT_NAMES.length)];
      usedNames.add(name);
      seats.push({
        userId: null, bot: true, name, avatar: FREE_ITEMS.filter((i) => ITEM_MAP[i].type === "avatar")[secureInt(FREE_ITEMS.filter((i) => ITEM_MAP[i].type === "avatar").length)],
        frame: "fr_basic", cardBack: "cb_classic", level: 1, publicId: null, aiReason: null, timeouts: 0,
      });
    }
  }
  const humans = seats.filter((s) => s.userId);
  await tx.delete(lobbyMembers).where(eq(lobbyMembers.lobbyId, lobbyId));
  if (!humans.length) {
    await tx.update(lobbies).set({ status: "closed" }).where(eq(lobbies.id, lobbyId));
    return null;
  }
  const game = createGame(lb.length as 3 | 5 | 7);
  const data = newMatchData(game, seats, now);
  const beats: Beats = {};
  seats.forEach((s, i) => {
    if (s.userId) beats[String(i)] = { seen: now, beat: now, stable: 1 };
  });
  const [row] = await tx
    .insert(matches)
    .values({ length: lb.length, entryFee: fee, state: data as never, beats, nextWake: computeWake(data, beats) })
    .returning({ id: matches.id });
  for (let seat = 0; seat < 4; seat++) {
    const s = seats[seat];
    if (s.userId) {
      await adjustCoins(tx, s.userId, -fee, "entry_fee", `entry:${row.id}:${s.userId}`, `match:${row.id}`);
      await tx.update(users).set({ activeMatchId: row.id }).where(eq(users.id, s.userId));
    }
    await tx.insert(matchPlayers).values({ matchId: row.id, seat, userId: s.userId, isBot: s.bot });
  }
  await tx.update(lobbies).set({ status: "started", matchId: row.id }).where(eq(lobbies.id, lobbyId));
  return row.id;
}

async function maybeAutoStart(tx: Tx, lobbyId: number, cfg: AppConfig) {
  const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, lobbyId));
  if (!lb || lb.status !== "open" || !lb.isPublic || !lb.searchUntil) return null;
  const mem = await members(tx, lobbyId);
  if (mem.length === 4 && mem.every((x) => x.ready)) return startLobby(tx, lobbyId, cfg);
  return null;
}

export async function lobbyState(user: User) {
  const [mem] = await db.select().from(lobbyMembers).where(eq(lobbyMembers.userId, user.id)).limit(1);
  await db.update(users).set({ lastSeenAt: new Date() }).where(eq(users.id, user.id));
  // Reconciled read: a pointer to a finished match reports null
  // (and is cleared) instead of trapping the player in_match.
  const readActive = async () => {
    const [f] = await db.select({ a: users.activeMatchId }).from(users).where(eq(users.id, user.id));
    return liveActiveMatchId(user.id, f?.a ?? null);
  };
  if (!mem) return { lobby: null, activeMatchId: await readActive() };
  const [lb] = await db.select().from(lobbies).where(eq(lobbies.id, mem.lobbyId));
  const cfg = await getConfig();
  if (lb && lb.status === "open" && lb.isPublic && lb.searchUntil && lb.searchUntil <= Date.now()) {
    // Matchmaking window elapsed: bot-fill and start right here on
    // the poll path instead of depending on the lazy/cron sweep
    // chain — a throwing match sweep upstream must never starve
    // lobbies. startLobby row-locks the lobby (FOR UPDATE), so
    // concurrent polls/cron sweeps racing this are safe: the loser
    // gets no_lobby or an empty member set and creates nothing.
    await db
      .transaction((tx) => startLobby(tx, lb.id, cfg))
      .catch((e) => console.error("lazy lobby start failed", (e as Error).message));
    const started2 = await readActive();
    if (started2) return { activeMatchId: started2, lobby: null };
  } else if (lb && lb.status !== "open") {
    // Started (by a concurrent poll/cron) between our member read
    // and now: surface the match instead of an empty lobby frame.
    const started3 = await readActive();
    if (started3) return { activeMatchId: started3, lobby: null };
  }
  const rows = await db
    .select({ m: lobbyMembers, u: users })
    .from(lobbyMembers)
    .innerJoin(users, eq(users.id, lobbyMembers.userId))
    .where(eq(lobbyMembers.lobbyId, mem.lobbyId))
    .orderBy(lobbyMembers.seat);
  const host = rows.find((r) => r.u.id === lb.hostId);
  return {
    activeMatchId: await readActive(),
    lobby: {
      id: lb.id, length: lb.length, isPublic: lb.isPublic, isHost: lb.hostId === user.id, fee: cfg.entryFee[String(lb.length)],
      hostPublicId: host?.u.publicId ?? null, searchUntil: lb.searchUntil, serverNow: Date.now(), mySeat: mem.seat,
      members: rows.map((r) => ({
        seat: r.m.seat, ready: r.m.ready, publicId: r.u.publicId, username: r.u.username, avatar: r.u.avatar,
        frame: r.u.frame, level: r.u.level,
      })),
    },
  };
}

export async function lobbyAction(user: User, body: Record<string, unknown>) {
  const cfg = await getConfig();
  const action = body.action;
  rateLimit(`lobby:${user.id}`, 40, 30000);
  const len = Number(body.length);
  switch (action) {
    case "quick": {
      if (!LENGTHS.includes(len)) throw new HttpError(400, "bad_length");
      return db.transaction(async (tx) => {
        await withLockTimeout(tx);
        await assertCanEnter(tx, user.id, cfg.entryFee[String(len)]);
        // serialize quick-match joins per table type so concurrent players fill one lobby instead of fragmenting
        await tx.execute(sql`select pg_advisory_xact_lock(hashtext(${"mm:" + len}))`);
        const cand = await tx.execute(
          sql`select l.id from lobbies l where l.status='open' and l.is_public and l.search_until is not null and l.length=${len}
              and (select count(*) from lobby_members m where m.lobby_id=l.id) < 4
              order by (l.search_until <= ${Date.now()}), l.created_at limit 1 for update of l`
        );
        let lobbyId: number;
        if (cand.rows.length) lobbyId = (cand.rows[0] as { id: number }).id;
        else {
          const [nl] = await tx
            .insert(lobbies)
            .values({ length: len, isPublic: true, hostId: user.id, searchUntil: Date.now() + cfg.matchmakingWaitSec * 1000 })
            .returning({ id: lobbies.id });
          lobbyId = nl.id;
        }
        const mem = await members(tx, lobbyId);
        await tx.insert(lobbyMembers).values({ lobbyId, userId: user.id, seat: freeSeat(mem.map((x) => x.seat)), ready: true });
        const matchId = await maybeAutoStart(tx, lobbyId, cfg);
        return { ok: true, lobbyId, matchId };
      });
    }
    case "create": {
      if (!LENGTHS.includes(len)) throw new HttpError(400, "bad_length");
      return db.transaction(async (tx) => {
        await withLockTimeout(tx);
        await assertCanEnter(tx, user.id, cfg.entryFee[String(len)]);
        const [nl] = await tx.insert(lobbies).values({ length: len, isPublic: false, hostId: user.id }).returning({ id: lobbies.id });
        await tx.insert(lobbyMembers).values({ lobbyId: nl.id, userId: user.id, seat: 0, ready: true });
        return { ok: true, lobbyId: nl.id };
      });
    }
    case "join": {
      const lobbyId = Number(body.lobbyId);
      if (!Number.isInteger(lobbyId)) throw new HttpError(400, "bad_input");
      return db.transaction(async (tx) => {
        const lb = await lockLobby(tx, lobbyId);
        await assertCanEnter(tx, user.id, cfg.entryFee[String(lb.length)]);
        const lo = Math.min(user.id, lb.hostId), hi = Math.max(user.id, lb.hostId);
        const fr = await tx.select().from(friendships).where(and(eq(friendships.userLow, lo), eq(friendships.userHigh, hi)));
        const inv = await tx.select({ id: notifications.id }).from(notifications).where(
          and(eq(notifications.userId, user.id), eq(notifications.category, "invite"), sql`${notifications.data}->>'lobbyId' = ${String(lobbyId)}`)
        ).limit(1);
        if (!fr.length && !inv.length && !lb.isPublic) throw new HttpError(403, "not_invited");
        const mem = await members(tx, lobbyId);
        if (mem.length >= 4) throw new HttpError(409, "lobby_full");
        const hostSeat = mem.find((x) => x.userId === lb.hostId)?.seat ?? 0;
        // invited friends are preferably placed on the host's team (partner first)
        const seat = freeSeat(mem.map((x) => x.seat), [(hostSeat + 2) % 4, (hostSeat + 1) % 4, (hostSeat + 3) % 4]);
        await tx.insert(lobbyMembers).values({ lobbyId, userId: user.id, seat, ready: lb.isPublic && !!lb.searchUntil });
        const matchId = await maybeAutoStart(tx, lobbyId, cfg);
        return { ok: true, lobbyId, matchId };
      });
    }
    case "invite": {
      rateLimit(`invite:${user.id}`, 12, 60000);
      const pid = Number(body.publicId);
      return db.transaction(async (tx) => {
        const [mem] = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, user.id));
        if (!mem) throw new HttpError(409, "not_in_lobby");
        const [t] = await tx.select().from(users).where(eq(users.publicId, pid));
        if (!t) throw new HttpError(404, "no_user");
        const lo = Math.min(user.id, t.id), hi = Math.max(user.id, t.id);
        const fr = await tx.select().from(friendships).where(and(eq(friendships.userLow, lo), eq(friendships.userHigh, hi)));
        if (!fr.length) throw new HttpError(403, "not_friends");
        const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, mem.lobbyId));
        // Dedupe: mashing the invite button used to stack identical
        // notifications. One unread invite per (target, lobby) is
        // enough; once it's read, a fresh invite notifies again.
        const pending = await tx.select({ id: notifications.id }).from(notifications).where(
          and(eq(notifications.userId, t.id), eq(notifications.category, "invite"), isNull(notifications.readAt), sql`${notifications.data}->>'lobbyId' = ${String(mem.lobbyId)}`)
        ).limit(1);
        if (!pending.length)
          await notify(tx, t.id, "invite", { lobbyId: mem.lobbyId, from: user.username, fromPublicId: user.publicId, length: lb.length });
        return { ok: true };
      });
    }
    case "seat": {
      const seat = Number(body.seat);
      if (![0, 1, 2, 3].includes(seat)) throw new HttpError(400, "bad_seat");
      return db.transaction(async (tx) => {
        const [mem] = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, user.id));
        if (!mem) throw new HttpError(409, "not_in_lobby");
        await lockLobby(tx, mem.lobbyId);
        const all = await members(tx, mem.lobbyId);
        if (all.some((x) => x.seat === seat)) throw new HttpError(409, "seat_taken");
        const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, mem.lobbyId));
        await tx.update(lobbyMembers).set({ seat, ready: lb.isPublic && !!lb.searchUntil ? true : mem.userId === lb.hostId })
          .where(and(eq(lobbyMembers.lobbyId, mem.lobbyId), eq(lobbyMembers.userId, user.id)));
        return { ok: true };
      });
    }
    case "ready": {
      return db.transaction(async (tx) => {
        const [mem] = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, user.id));
        if (!mem) throw new HttpError(409, "not_in_lobby");
        await lockLobby(tx, mem.lobbyId);
        await tx.update(lobbyMembers).set({ ready: body.ready !== false }).where(and(eq(lobbyMembers.lobbyId, mem.lobbyId), eq(lobbyMembers.userId, user.id)));
        const matchId = await maybeAutoStart(tx, mem.lobbyId, cfg);
        return { ok: true, matchId };
      });
    }
    case "leave":
      return db.transaction(async (tx) => leaveLobby(tx, user.id));
    case "start": {
      return db.transaction(async (tx) => {
        const [mem] = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, user.id));
        if (!mem) throw new HttpError(409, "not_in_lobby");
        const lb = await lockLobby(tx, mem.lobbyId);
        if (lb.hostId !== user.id) throw new HttpError(403, "not_host");
        const all = await members(tx, lb.id);
        if (!all.every((x) => x.ready)) throw new HttpError(409, "not_ready");
        if (all.length === 4) return { ok: true, matchId: await startLobby(tx, lb.id, cfg) };
        // fewer than four: matchmaking fills the remaining seats (humans from the queue, then AI after the wait)
        await tx.update(lobbies).set({ isPublic: true, searchUntil: lb.searchUntil ?? Date.now() + cfg.matchmakingWaitSec * 1000 }).where(eq(lobbies.id, lb.id));
        return { ok: true, searching: true };
      });
    }
    default:
      throw new HttpError(400, "bad_action");
  }
}

async function leaveLobby(tx: Tx, userId: number) {
  await withLockTimeout(tx);
  const [mem] = await tx.select().from(lobbyMembers).where(eq(lobbyMembers.userId, userId));
  if (!mem) return { ok: true };
  const [lb] = await tx.select().from(lobbies).where(eq(lobbies.id, mem.lobbyId)).for("update");
  await tx.delete(lobbyMembers).where(and(eq(lobbyMembers.lobbyId, mem.lobbyId), eq(lobbyMembers.userId, userId)));
  if (lb && lb.status === "open") {
    const rest = await closeIfEmpty(tx, lb.id);
    if (rest.length && lb.hostId === userId) await tx.update(lobbies).set({ hostId: rest[0].userId }).where(eq(lobbies.id, lb.id));
  }
  return { ok: true };
}

export async function sweepLobbies() {
  const cfg = await getConfig();
  // 1) drop members that stopped polling
  const stale = await db
    .select({ id: lobbyMembers.userId })
    .from(lobbyMembers)
    .innerJoin(users, eq(users.id, lobbyMembers.userId))
    .where(sql`${users.lastSeenAt} < now() - interval '30 seconds'`);
  for (const s of stale) await db.transaction((tx) => leaveLobby(tx, s.id)).catch(() => null);
  // 2) lobbies whose matchmaking wait elapsed get filled with AI seats and start
  const due = await db.select({ id: lobbies.id }).from(lobbies).where(and(eq(lobbies.status, "open"), lte(lobbies.searchUntil, Date.now())));
  for (const d of due) await db.transaction((tx) => startLobby(tx, d.id, cfg)).catch((e) => console.error("lobby start failed", e));
}
