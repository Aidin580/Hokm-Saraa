"use client";
import { useCallback, useEffect, useState } from "react";
import { ITEM_MAP } from "@/lib/catalog";
import { InventoryModal } from "./Inventory";
import { useI18n } from "@/lib/i18n";
import { api } from "@/lib/client";
import { sfx } from "@/lib/audio";
import { Avatar, Coin, Modal, Screen, Segmented, Spinner, useToast } from "../ui";
import { useApp } from "../ctx";

interface Prof { publicId: number; username: string; avatar: string; frame: string; level: number; wins: number; matches: number; winPct: number; badges: string[] }
const REPORT_CATS = [["cheating", "reportCheating"], ["malicious", "reportMalicious"], ["username", "reportUsername"], ["bug_exploit", "reportBug"], ["other", "reportOther"]] as const;

export function CopyId({ id }: { id: number }) {
  const { t } = useI18n();
  const toast = useToast();
  return (
    <button className="chip inline-flex items-center gap-2 !py-1 text-xs" onClick={() => { navigator.clipboard?.writeText(String(id)).then(() => toast(t("copied"), "ok")).catch(() => {}); sfx.click(); }}>
      {t("id")}: <b dir="ltr">{id}</b> <span className="text-[var(--gold)]">⧉ {t("copy")}</span>
    </button>
  );
}

interface HistItem { matchId: number; at: string; length: number; fee: number; won: boolean; left: boolean; coins: number; xp: number; mine: number | null; theirs: number | null }
function MatchHistory() {
  const { t, n, date } = useI18n();
  const [h, setH] = useState<{ items: HistItem[]; bestStreak: number; netCoins: number; counted: number } | null | "err">(null);
  useEffect(() => { api<{ items: HistItem[]; bestStreak: number; netCoins: number; counted: number }>("/api/history").then(setH).catch(() => setH("err")); }, []);
  if (h === null) return <Spinner />;
  if (h === "err") return <div className="text-xs text-white/50">{t("errors")}</div>;
  return (
    <div className="w-full text-start">
      <div className="mb-2 text-sm font-extrabold text-[var(--gold)]">{t("history")}</div>
      {h.items.length === 0 ? (
        <div className="rounded-xl bg-black/25 p-3 text-center text-xs text-white/55">{t("historyEmpty")}</div>
      ) : (
        <>
          <div className="mb-2 grid grid-cols-2 gap-2 text-center">
            <div className="rounded-xl bg-black/30 p-2"><div className="text-[10px] text-white/55">{t("bestStreak")}</div><div className="text-sm font-black text-[var(--gold)]">{n(h.bestStreak)}</div></div>
            <div className="rounded-xl bg-black/30 p-2"><div className="text-[10px] text-white/55">{t("netCoins")}</div><div className="text-sm font-black text-[var(--gold)]" dir="ltr">{h.netCoins > 0 ? "+" : ""}{n(h.netCoins)}</div></div>
          </div>
          <ul className="max-h-56 space-y-1.5 overflow-y-auto pe-1">
            {h.items.map((it) => (
              <li key={it.matchId} className="flex items-center justify-between gap-2 rounded-xl bg-black/25 px-3 py-2 text-xs">
                <span className={`grid h-6 min-w-6 place-items-center rounded-full px-2 font-black ${it.won ? "bg-[#1b5e3f] text-[#7be0a8]" : "bg-[#5b1d1d] text-[#ff9c9c]"}`}>{it.won ? t("won") : t("lost")}</span>
                <span className="flex-1 text-white/80">{t("hands", { n: it.length })}{it.mine !== null && it.theirs !== null ? ` · ${n(it.mine)}–${n(it.theirs)}` : ""}{it.left ? ` · ${t("leftMatch")}` : ""}</span>
                <span className="text-white/45">{date(String(it.at))}</span>
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

export function ProfileModal({ pid, onClose }: { pid: number; onClose: () => void }) {
  const { t, n } = useI18n();
  const { err } = useApp();
  const toast = useToast();
  const [d, setD] = useState<{ profile: Prof; relation: string } | null>(null);
  const [rep, setRep] = useState(false);
  const [inventoryOpen, setInventoryOpen] = useState(false);
  const [cat, setCat] = useState("cheating");
  const [note, setNote] = useState("");
  const load = useCallback(() => api<{ profile: Prof; relation: string }>(`/api/profile/${pid}`).then(setD).catch((e) => { toast(err(e), "err"); onClose(); }), [pid, toast, err, onClose]);
  useEffect(() => { load(); }, [load]);
  return (
    <Modal onClose={onClose}>
      {!d ? <Spinner /> : (
        <div className="flex flex-col items-center gap-3 text-center">
          <button type="button" onClick={() => d.relation === "self" && setInventoryOpen(true)} disabled={d.relation !== "self"} aria-label={t("items")} className={d.relation === "self" ? "rounded-full transition hover:scale-105" : "cursor-default"}><Avatar avatar={d.profile.avatar} frame={d.profile.frame} size={96} /></button>
          {d.relation === "self" && <button className="btn btn-ghost !py-1.5 text-xs" onClick={() => setInventoryOpen(true)}>✦ {t("items")}</button>}
          <div className="text-xl font-black">{d.profile.username}</div>
          <CopyId id={d.profile.publicId} />
          <div className="flex gap-1.5">{d.profile.badges.map((b) => <span key={b} className="grid h-9 w-9 place-items-center rounded-full bg-black/35 text-lg ring-1 ring-[var(--gold-2)]">{ITEM_MAP[b]?.data.emoji as string}</span>)}</div>
          <div className="grid w-full grid-cols-4 gap-2 text-center">
            {[[t("level"), n(d.profile.level)], [t("wins"), n(d.profile.wins)], [t("matches"), n(d.profile.matches)], [t("winPct"), `${n(d.profile.winPct)}%`]].map(([l, v]) => (
              <div key={l} className="rounded-xl bg-black/30 p-2"><div className="text-[10px] text-white/55">{l}</div><div className="text-sm font-black text-[var(--gold)]">{v}</div></div>
            ))}
          </div>
          {d.relation === "self" && <MatchHistory />}
          {d.relation !== "self" && (
            <div className="grid w-full grid-cols-2 gap-2">
              {d.relation === "none" && <button className="btn btn-gold text-sm" onClick={() => api("/api/friends", { action: "request", publicId: pid }).then(() => { toast(t("friendSent"), "ok"); load(); }).catch((e) => toast(err(e), "err"))}>{t("addFriend")}</button>}
              {d.relation === "friend" && <div className="btn btn-ghost text-sm">✓ {t("relation_friend")}</div>}
              {(d.relation === "pending_out" || d.relation === "pending_in") && <div className="btn btn-ghost text-sm">{t("pending")}</div>}
              <button className="btn btn-ghost text-sm" onClick={() => setRep(true)}>🚩 {t("report")}</button>
            </div>
          )}
        </div>
      )}
      {inventoryOpen && <InventoryModal onClose={() => setInventoryOpen(false)} />}
      {rep && (
        <Modal title={t("reportTitle")} onClose={() => setRep(false)}>
          <div className="space-y-1.5">
            {REPORT_CATS.map(([v, l]) => (
              <label key={v} className={`flex items-center gap-3 rounded-xl px-3 py-2 text-sm ${cat === v ? "bg-[var(--gold)]/20 ring-1 ring-[var(--gold)]" : "bg-black/25"}`}>
                <input type="radio" checked={cat === v} onChange={() => setCat(v)} /> {t(l)}
              </label>
            ))}
          </div>
          <textarea value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} rows={2} placeholder={t("reportNote")} className="mt-3 w-full rounded-xl border border-[var(--line)] bg-black/30 p-3 text-sm outline-none" />
          <button className="btn btn-gold mt-3 w-full" onClick={() => api("/api/report", { publicId: pid, category: cat, note }).then(() => { toast(t("reportSent"), "ok"); setRep(false); }).catch((e) => toast(err(e), "err"))}>{t("report")}</button>
        </Modal>
      )}
    </Modal>
  );
}

interface FriendRow { publicId: number; username: string; avatar: string; frame: string; level: number; online: boolean; inMatch: boolean }
export function Friends() {
  const { t } = useI18n();
  const { go, profile, err, refresh } = useApp();
  const toast = useToast();
  const [d, setD] = useState<{ friends: FriendRow[]; incoming: FriendRow[]; outgoing: FriendRow[] } | null>(null);
  const [pid, setPid] = useState("");
  const load = useCallback(() => api<typeof d>("/api/friends").then(setD).catch(() => {}), []);
  useEffect(() => { load(); const i = setInterval(load, 8000); return () => clearInterval(i); }, [load]);
  const act = (action: string, publicId: number) => api("/api/friends", { action, publicId }).then(() => { sfx.click(); load(); refresh(); }).catch((e) => toast(err(e), "err"));
  const Row = ({ f, children }: { f: FriendRow; children: React.ReactNode }) => (
    <div className="flex items-center gap-3 rounded-2xl bg-black/25 p-2.5">
      <button onClick={() => profile(f.publicId)} className="flex min-w-0 flex-1 items-center gap-3 text-start">
        <div className="relative"><Avatar avatar={f.avatar} frame={f.frame} size={44} /><span className={`absolute -bottom-0.5 -end-0.5 h-3.5 w-3.5 rounded-full ring-2 ring-[#0e2a1f] ${f.online ? "bg-[#5fe39b]" : "bg-white/25"}`} /></div>
        <div className="min-w-0"><div className="truncate text-sm font-bold">{f.username}</div><div className="text-[11px] text-white/55">{f.inMatch ? t("inMatch") : f.online ? t("onlineNow") : t("offlineNow")} · {t("level")} {f.level}</div></div>
      </button>
      {children}
    </div>
  );
  return (
    <Screen title={t("friends")} onBack={() => go({ name: "home" })}>
      <div className="panel mb-4 flex gap-2 p-3">
        <input value={pid} onChange={(e) => setPid(e.target.value.replace(/\D/g, ""))} inputMode="numeric" dir="ltr" placeholder={t("friendId")} className="min-w-0 flex-1 rounded-xl border border-[var(--line)] bg-black/30 px-3 py-2 outline-none focus:border-[var(--gold)]" />
        <button className="btn btn-gold !px-4" disabled={pid.length < 4} onClick={() => api("/api/friends", { action: "request", publicId: Number(pid) }).then(() => { toast(t("friendSent"), "ok"); setPid(""); load(); }).catch((e) => toast(err(e), "err"))}>{t("sendRequest")}</button>
      </div>
      {!d ? <Spinner /> : (
        <div className="space-y-5">
          {d.incoming.length > 0 && <section><h3 className="mb-2 text-sm font-bold text-[var(--gold)]">{t("requests")}</h3><div className="space-y-2">{d.incoming.map((f) => <Row key={f.publicId} f={f}><button className="btn btn-green !px-3 !py-1.5 text-xs" onClick={() => act("accept", f.publicId)}>{t("accept")}</button><button className="btn btn-ghost !px-3 !py-1.5 text-xs" onClick={() => act("reject", f.publicId)}>{t("reject")}</button></Row>)}</div></section>}
          <section><h3 className="mb-2 text-sm font-bold text-[var(--gold)]">{t("friends")}</h3>
            {d.friends.length === 0 ? <div className="rounded-2xl bg-black/20 p-5 text-center text-sm text-white/55">{t("noFriends")}</div> : <div className="space-y-2">{d.friends.map((f) => <Row key={f.publicId} f={f}><button className="btn btn-ghost !px-2.5 !py-1.5 text-xs" onClick={() => act("remove", f.publicId)}>✕</button></Row>)}</div>}
          </section>
          {d.outgoing.length > 0 && <section><h3 className="mb-2 text-sm font-bold text-white/70">{t("sent")}</h3><div className="space-y-2">{d.outgoing.map((f) => <Row key={f.publicId} f={f}><button className="btn btn-ghost !px-3 !py-1.5 text-xs" onClick={() => act("cancel", f.publicId)}>{t("cancelRequest")}</button></Row>)}</div></section>}
        </div>
      )}
    </Screen>
  );
}

interface Notif { id: number; category: string; data: Record<string, unknown>; read: boolean; at: string }
export function Notifications() {
  const { t, date } = useI18n();
  const { go, refresh, err } = useApp();
  const toast = useToast();
  const [items, setItems] = useState<Notif[] | null>(null);
  const load = useCallback(() => api<{ items: Notif[] }>("/api/notifications").then((r) => setItems(r.items)).catch(() => setItems([])), []);
  useEffect(() => { load(); }, [load]);
  const text = (x: Notif) => {
    const d = x.data as Record<string, string | number | boolean>;
    return t(`n_${x.category}`, { username: String(d.username ?? ""), from: String(d.from ?? ""), length: Number(d.length ?? 0), res: d.won ? t("won") : t("lost"), period: String(d.period ?? ""), rank: Number(d.rank ?? 0) });
  };
  return (
    <Screen title={t("notifications")} onBack={() => go({ name: "home" })} right={<button className="btn btn-ghost !py-1.5 text-xs" onClick={() => api("/api/notifications", { action: "readAll" }).then(() => { load(); refresh(); })}>{t("markAll")}</button>}>
      {!items ? <Spinner /> : items.length === 0 ? <div className="mt-10 text-center text-white/50">{t("noNotifs")}</div> : (
        <div className="space-y-2">
          {items.map((x) => (
            <div key={x.id} className={`anim-fade flex items-center gap-3 rounded-2xl p-3 ${x.read ? "bg-black/20" : "bg-[var(--gold)]/12 ring-1 ring-[var(--gold)]/40"}`} onClick={() => api("/api/notifications", { action: "read", id: x.id }).then(() => { load(); refresh(); })}>
              <div className="text-2xl">{({ friend_request: "👋", friend_online: "🟢", invite: "🎴", result: "🏁", leaderboard: "🏆", system: "⚠️", announcement: "📣" } as Record<string, string>)[x.category] ?? "🔔"}</div>
              <div className="min-w-0 flex-1"><div className="text-sm font-bold">{text(x)}</div><div className="text-[11px] text-white/45">{date(x.at)}</div></div>
              {x.category === "invite" && !x.read && <button className="btn btn-gold !px-3 !py-1.5 text-xs" onClick={(e) => { e.stopPropagation(); api("/api/lobby", { action: "join", lobbyId: x.data.lobbyId }).then(() => { refresh(); go({ name: "lobby" }); }).catch((er) => toast(err(er), "err")); }}>{t("join")}</button>}
            </div>
          ))}
        </div>
      )}
    </Screen>
  );
}

interface BoardRow { rank: number; score: number; publicId: number; username: string; avatar: string; frame: string; level: number; isMe: boolean; move: number | null; isNew: boolean }
function BoardRowButton({ r, pinned, val, showCoin }: { r: BoardRow; pinned?: boolean; val: string; showCoin: boolean }) {
  const { t, n } = useI18n();
  const { profile } = useApp();
  return (
  <button onClick={() => profile(r.publicId)} className={`flex w-full items-center gap-3 rounded-2xl p-2.5 text-start ${r.isMe ? "bg-[var(--gold)]/20 ring-1 ring-[var(--gold)]" : "bg-black/25"} ${pinned ? "shadow-2xl" : ""}`}>
    <div className={`grid h-8 w-8 shrink-0 place-items-center rounded-full text-sm font-black ${r.rank <= 3 ? "bg-[var(--gold)] text-[#2a1d00]" : "bg-white/10"}`}>{r.rank <= 3 ? ["🥇", "🥈", "🥉"][r.rank - 1] : n(r.rank)}</div>
    <Avatar avatar={r.avatar} frame={r.frame} size={40} />
    <div className="min-w-0 flex-1"><div className="truncate text-sm font-bold">{r.username}</div><div className="text-[11px] text-white/50">{t("level")} {n(r.level)}</div></div>
    {r.move !== null && r.move !== 0 && <span className={`text-xs font-bold ${r.move > 0 ? "text-[#7be0a8]" : "text-[#ff8f86]"}`}>{r.move > 0 ? "▲" : "▼"}{n(Math.abs(r.move))}</span>}
    {r.isNew && <span className="text-[10px] font-bold text-[#7cc4ff]">NEW</span>}
    <div className="flex items-center gap-1 text-sm font-black text-[var(--gold)]">{val}{showCoin && <Coin size={14} />}</div>
  </button>
);
}

export function Leaderboard() {
  const { t, n } = useI18n();
  const { go } = useApp();
  const [cat, setCat] = useState<"wins" | "winpct" | "wealth">("wins");
  const [kind, setKind] = useState<"daily" | "weekly" | "lifetime">("daily");
  type Board = { top: BoardRow[]; me: BoardRow | null; minMatches: number };
  const key = `${cat}:${kind}`;
  const [res, setRes] = useState<{ key: string; data: Board } | null>(null);
  const d = res?.key === key ? res.data : null; // stale results of another tab show the spinner
  useEffect(() => {
    let live = true;
    api<Board>(`/api/leaderboard?cat=${cat}&kind=${kind}`)
      .then((data) => live && setRes({ key, data }))
      .catch(() => live && setRes({ key, data: { top: [], me: null, minMatches: 0 } }));
    return () => { live = false; };
  }, [cat, kind, key]);
  const val = (r: BoardRow) => (cat === "winpct" ? `${n(r.score)}%` : n(r.score));
  return (
    <div className="mx-auto flex h-dvh w-full max-w-lg flex-col">
      <div className="px-4 pt-4"><div className="mb-3 flex items-center gap-3"><button className="btn btn-ghost !px-3 !py-2" onClick={() => go({ name: "home" })}>←</button><h1 className="text-xl font-extrabold">{t("leaderboard")}</h1></div>
        <Segmented value={cat} onChange={setCat} options={[{ v: "wins", label: t("mostWins") }, { v: "winpct", label: t("winRate") }, { v: "wealth", label: t("wealth") }]} />
        <div className="mt-2"><Segmented value={kind} onChange={setKind} options={[{ v: "daily", label: t("daily") }, { v: "weekly", label: t("weekly") }, { v: "lifetime", label: t("lifetime") }]} /></div>
        <p className="mt-2 text-center text-[11px] text-white/50">{cat === "winpct" ? t("minMatches", { n: 10 }) : t("rewardsInfo")}</p>
      </div>
      <div className="min-h-0 flex-1 space-y-2 overflow-y-auto px-4 py-3">
        {!d ? <Spinner /> : d.top.length === 0 ? <div className="mt-8 text-center text-white/50">{t("noEntries")}</div> : d.top.map((r) => <BoardRowButton key={r.rank} r={r} val={val(r)} showCoin={cat === "wealth"} />)}
      </div>
      {d?.me && <div className="px-4 pb-4 pt-1"><div className="mb-1 text-[11px] font-bold text-white/60">{t("yourRank")}</div><BoardRowButton r={d.me} pinned val={val(d.me)} showCoin={cat === "wealth"} /></div>}
    </div>
  );
}
