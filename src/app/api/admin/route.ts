import { db } from "@/db";
import { announcements, auditLog, coinTransactions, matches, moderationActions, notifications, reports, users } from "@/db/schema";
import { requireRole, requireUser } from "@/server/auth";
import { DEFAULT_CONFIG, getConfig, setConfig } from "@/server/config";
import { adjustCoins, audit } from "@/server/economy";
import { notify } from "@/server/notify";
import { HttpError, handler, int, readJson, str } from "@/server/util";
import { desc, eq, ilike, or, sql } from "drizzle-orm";
import { randomUUID } from "node:crypto";

export const dynamic = "force-dynamic";

/** Read endpoints. Moderator+ for reports/users/history; admin for config, audit, transactions, integrity. */
export const GET = handler(async (req) => {
  const me = await requireUser(req);
  const r = new URL(req.url).searchParams;
  const what = r.get("r");
  if (what === "me") return { role: me.role };
  requireRole(me, "moderator");
  switch (what) {
    case "reports": {
      const status = r.get("status") || "open";
      const rows = await db.execute(sql`
        select rp.id, rp.category, rp.note, rp.status, rp.match_id, rp.created_at,
               t.public_id target_pid, t.username target_name, t.status target_status, p.public_id reporter_pid, p.username reporter_name,
               (select count(*) from reports x where x.target_id = rp.target_id)::int target_total
        from reports rp join users t on t.id = rp.target_id join users p on p.id = rp.reporter_id
        where rp.status = ${status} order by rp.created_at desc limit 100`);
      return { rows: rows.rows };
    }
    case "users": {
      const q = (r.get("q") || "").trim().slice(0, 40);
      if (!q) return { rows: [] };
      const n = Number(q);
      const rows = await db.select().from(users).where(Number.isInteger(n) ? eq(users.publicId, n) : ilike(users.username, `%${q.replace(/[%_]/g, "")}%`)).limit(20);
      return { rows: rows.map((u) => ({ publicId: u.publicId, username: u.username, status: u.status, statusUntil: u.statusUntil, restrictedUntil: u.restrictedUntil, role: u.role, coins: u.coins, level: u.level, wins: u.wins, matches: u.matches, leaveViolations: u.leaveViolations, email: u.email ? "linked" : null })) };
    }
    case "history": {
      const [t] = await db.select().from(users).where(eq(users.publicId, Number(r.get("pid"))));
      if (!t) throw new HttpError(404, "no_user");
      return { rows: await db.select().from(moderationActions).where(eq(moderationActions.targetId, t.id)).orderBy(desc(moderationActions.createdAt)).limit(50) };
    }
    case "announcements":
      return { rows: await db.select().from(announcements).orderBy(desc(announcements.createdAt)).limit(30) };
  }
  requireRole(me, "admin");
  switch (what) {
    case "config":
      return { config: await getConfig(), defaults: DEFAULT_CONFIG };
    case "audit":
      return { rows: await db.select().from(auditLog).orderBy(desc(auditLog.at)).limit(100) };
    case "suspicious": {
      // Large single credits, heavy ad-reward users and users with many matches paid in 24h
      const big = await db.execute(sql`select c.id, u.public_id, u.username, c.delta, c.reason, c.created_at from coin_transactions c join users u on u.id=c.user_id
        where c.created_at > now() - interval '24 hours' and c.delta >= 1000 and c.reason not in ('starting_coins','daily_reward','leaderboard_reward') order by c.delta desc limit 30`);
      const ads = await db.execute(sql`select u.public_id, u.username, count(*)::int n from ad_sessions a join users u on u.id=a.user_id where a.status='credited' and a.credited_at > now() - interval '24 hours' group by 1,2 having count(*) >= 30 order by n desc limit 30`);
      const leavers = await db.execute(sql`select public_id, username, leave_violations from users where leave_violations >= 3 order by leave_violations desc limit 30`);
      return { bigCredits: big.rows, heavyAdUsers: ads.rows, repeatLeavers: leavers.rows };
    }
    case "integrity": {
      const impossible = await db.execute(sql`select public_id, username, wins, matches from users where wins > matches limit 50`);
      const outliers = await db.execute(sql`select public_id, username, wins, matches, round(wins*100.0/matches,1) pct from users where matches >= 30 and wins*1.0/matches > 0.85 order by matches desc limit 50`);
      const drift = await db.execute(sql`select u.public_id, u.username, u.coins, coalesce(s.sum,0)::int ledger from users u left join (select user_id, sum(delta) sum from coin_transactions group by user_id) s on s.user_id=u.id where u.coins <> coalesce(s.sum,0) limit 50`);
      const unsettled = await db.select({ id: matches.id }).from(matches).where(sql`${matches.status}='finished' and not ${matches.settled}`);
      return { impossibleStats: impossible.rows, winRateOutliers: outliers.rows, balanceVsLedgerMismatch: drift.rows, unsettledFinished: unsettled.length };
    }
  }
  throw new HttpError(400, "bad_resource");
});

export const POST = handler(async (req) => {
  const me = await requireUser(req);
  requireRole(me, "moderator");
  const b = await readJson(req);
  switch (b.action) {
    case "reviewReport": {
      const reportId = int(b.reportId, 1, 2e9);
      const act = str(b.decision, 20);
      if (!["dismiss", "warning", "restriction", "suspension", "ban"].includes(act)) throw new HttpError(400, "bad_decision");
      const reason = typeof b.reason === "string" ? b.reason.slice(0, 300) : null;
      const hours = act === "ban" ? 0 : int(b.hours ?? 24, 1, 24 * 365);
      return db.transaction(async (tx) => {
        const [rp] = await tx.select().from(reports).where(eq(reports.id, reportId)).for("update");
        if (!rp) throw new HttpError(404, "no_report");
        if (rp.status !== "open") throw new HttpError(409, "already_reviewed");
        await tx.update(reports).set({ status: act === "dismiss" ? "dismissed" : "actioned", reviewedBy: me.id, reviewedAt: new Date() }).where(eq(reports.id, reportId));
        if (act !== "dismiss") await applyAction(tx, me.id, rp.targetId, act, hours, reason, reportId);
        await audit(tx, me.id, `report_${act}`, String(rp.targetId), { reportId, reason, hours });
        return { ok: true };
      });
    }
    case "sanction": {
      const [t] = await db.select().from(users).where(eq(users.publicId, int(b.publicId, 1, 2e9)));
      if (!t) throw new HttpError(404, "no_user");
      if (t.role !== "player" && me.role !== "admin") throw new HttpError(403, "forbidden");
      const act = str(b.decision, 20);
      if (!["warning", "restriction", "suspension", "ban", "unban"].includes(act)) throw new HttpError(400, "bad_decision");
      return db.transaction(async (tx) => {
        await applyAction(tx, me.id, t.id, act, act === "ban" || act === "unban" ? 0 : int(b.hours ?? 24, 1, 24 * 365), typeof b.reason === "string" ? b.reason.slice(0, 300) : null, null);
        await audit(tx, me.id, `sanction_${act}`, String(t.publicId), { reason: b.reason });
        return { ok: true };
      });
    }
  }
  // admin-only below
  requireRole(me, "admin");
  switch (b.action) {
    case "setConfig": {
      const key = str(b.key, 40);
      await setConfig(key, b.value, me.id);
      await audit(db, me.id, "config_set", key, { value: b.value });
      return { ok: true };
    }
    case "announce": {
      const row = { titleFa: str(b.titleFa, 120), titleEn: str(b.titleEn, 120), bodyFa: str(b.bodyFa, 600), bodyEn: str(b.bodyEn, 600) };
      const [a] = await db.insert(announcements).values(row).returning({ id: announcements.id });
      await audit(db, me.id, "announcement_create", String(a.id), row);
      return { ok: true, id: a.id };
    }
    case "toggleAnnouncement": {
      await db.update(announcements).set({ active: b.active === true }).where(eq(announcements.id, int(b.id, 1, 2e9)));
      await audit(db, me.id, "announcement_toggle", String(b.id), { active: b.active });
      return { ok: true };
    }
    case "setRole": {
      const role = str(b.role, 12);
      if (!["player", "moderator", "admin"].includes(role)) throw new HttpError(400, "bad_role");
      const [t] = await db.update(users).set({ role }).where(eq(users.publicId, int(b.publicId, 1, 2e9))).returning({ id: users.id });
      if (!t) throw new HttpError(404, "no_user");
      await audit(db, me.id, "set_role", String(b.publicId), { role });
      return { ok: true };
    }
    case "grantCoins": {
      const [t] = await db.select().from(users).where(eq(users.publicId, int(b.publicId, 1, 2e9)));
      if (!t) throw new HttpError(404, "no_user");
      const amount = int(b.amount, -100000, 100000);
      await db.transaction(async (tx) => {
        await adjustCoins(tx, t.id, amount, "admin_adjust", `admin:${randomUUID()}`, String(me.id));
        await audit(tx, me.id, "grant_coins", String(t.publicId), { amount, reason: b.reason });
      });
      return { ok: true };
    }
  }
  throw new HttpError(400, "bad_action");
});

async function applyAction(tx: Parameters<Parameters<typeof db.transaction>[0]>[0], modId: number, targetId: number, act: string, hours: number, reason: string | null, reportId: number | null) {
  const until = hours ? new Date(Date.now() + hours * 3600000) : null;
  if (act === "warning") await notify(tx, targetId, "system", { warning: true, reason });
  else if (act === "restriction") await tx.update(users).set({ restrictedUntil: until }).where(eq(users.id, targetId));
  else if (act === "suspension") await tx.update(users).set({ status: "suspended", statusUntil: until }).where(eq(users.id, targetId));
  else if (act === "ban") await tx.update(users).set({ status: "banned", statusUntil: null }).where(eq(users.id, targetId));
  else if (act === "unban") await tx.update(users).set({ status: "active", statusUntil: null, restrictedUntil: null }).where(eq(users.id, targetId));
  await tx.insert(moderationActions).values({ targetId, moderatorId: modId, action: act, reason, expiresAt: until, reportId });
}

void or; void notifications; void coinTransactions;
