"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useI18n } from "@/lib/i18n";
import { api } from "@/lib/client";
import { sfx } from "@/lib/audio";
import { Avatar, CardBack, Coin, Modal, PlayingCard, Screen, Spinner, useToast } from "../ui";
import { useApp } from "../ctx";

interface LobbyState {
  activeMatchId: number | null;
  lobby: null | {
    id: number; length: number; isPublic: boolean; isHost: boolean; fee: number; hostPublicId: number | null; searchUntil: number | null; serverNow: number; mySeat: number;
    members: { seat: number; ready: boolean; publicId: number; username: string; avatar: string; frame: string; level: number }[];
  };
}
interface Friend { publicId: number; username: string; avatar: string; frame: string; level: number; online: boolean; inMatch: boolean }

export function Lobby() {
  const { t, n } = useI18n();
  const { go, err, refresh, me } = useApp();
  const toast = useToast();
  const [s, setS] = useState<LobbyState | null>(null);
  const [skew, setSkew] = useState(0);
  const [, tick] = useState(0);
  const [invite, setInvite] = useState(false);
  const [friends, setFriends] = useState<Friend[]>([]);
  const alive = useRef(true);

  const load = useCallback(async () => {
    try {
      const r = await api<LobbyState>("/api/lobby");
      if (!alive.current) return;
      if (r.lobby) setSkew(r.lobby.serverNow - Date.now());
      setS(r);
      if (r.activeMatchId) { await refresh(); go({ name: "match", id: r.activeMatchId }); }
      else if (!r.lobby) go({ name: "online" });
    } catch { /* retry */ }
  }, [go, refresh]);
  useEffect(() => {
    alive.current = true;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- initial fetch; state is set after the awaited request
    load();
    const a = setInterval(load, 1200);
    const b = setInterval(() => tick((x) => x + 1), 500);
    return () => { alive.current = false; clearInterval(a); clearInterval(b); };
  }, [load]);

  async function act(body: Record<string, unknown>) {
    try { const r = await api<{ matchId?: number | null }>("/api/lobby", body); if (r.matchId) { await refresh(); go({ name: "match", id: r.matchId }); } else await load(); }
    catch (e) { toast(err(e), "err"); sfx.error(); }
  }
  if (!s?.lobby) return <div className="grid h-dvh place-items-center"><Spinner /></div>;
  const lb = s.lobby;
  const mine = lb.members.find((m) => m.seat === lb.mySeat);
  // eslint-disable-next-line react-hooks/purity -- countdown is re-rendered every 500 ms by tick()
  const secs = lb.searchUntil ? Math.max(0, Math.ceil((lb.searchUntil - (Date.now() + skew)) / 1000)) : null;
  const allReady = lb.members.every((m) => m.ready);
  return (
    <Screen title={`${t("lobby")} · ${t("hands", { n: lb.length })}`} onBack={() => act({ action: "leave" }).then(() => go({ name: "online" }))}
      right={<div className="chip flex items-center gap-1 font-bold text-[var(--gold)]"><Coin />{n(lb.fee)}</div>}>
      {secs !== null ? (
        <div className="flex h-full flex-col items-center justify-center gap-6">
          <SearchingCardFlip back={me?.cardBack ?? "cb_classic"} w={168} />
          <div className="flex items-center justify-center gap-3 rounded-2xl bg-black/30 px-7 py-4 text-2xl font-extrabold text-[var(--gold)]">{t("searching")} {n(secs)}s</div>
        </div>
      ) : (
        <>
          <p className="mb-3 text-center text-xs text-white/60">{t("activeSeatsHint")}</p>
          <div className="grid grid-cols-2 gap-3">
            {[0, 1, 2, 3].map((seat) => {
              const m = lb.members.find((x) => x.seat === seat);
              const team = seat % 2 === (lb.mySeat % 2) ? t("yourTeam") : t("theirTeam");
              return (
                <button key={seat} disabled={!!m} onClick={() => !m && act({ action: "seat", seat })}
                  className={`panel anim-pop relative flex min-h-[132px] flex-col items-center justify-center gap-2 p-3 ${m ? "" : "border-dashed opacity-80 hover:opacity-100"} ${m && m.seat === lb.mySeat ? "ring-2 ring-[var(--gold)]" : ""}`}>
                  <span className={`absolute start-2 top-2 rounded-full px-2 text-[10px] font-bold ${seat % 2 === lb.mySeat % 2 ? "bg-[var(--gold)] text-[#2a1d00]" : "bg-white/15"}`}>{team}</span>
                  {m ? (
                    <>
                      <Avatar avatar={m.avatar} frame={m.frame} size={56} />
                      <div className="max-w-full truncate text-sm font-bold">{m.publicId === lb.hostPublicId && "👑 "}{m.username}</div>
                      <div className={`text-xs font-bold ${m.ready ? "text-[#7be0a8]" : "text-white/50"}`}>{m.ready ? `✓ ${t("ready")}` : t("notReady")}</div>
                    </>
                  ) : (
                    <><div className="grid h-14 w-14 place-items-center rounded-full border-2 border-dashed border-white/30 text-2xl text-white/40">+</div><div className="text-xs text-white/60">{t("empty")}</div></>
                  )}
                </button>
              );
            })}
          </div>
          <div className="mt-4 grid gap-3">
            {!lb.isPublic && mine && <button className={`btn ${mine.ready ? "btn-ghost" : "btn-green"}`} onClick={() => act({ action: "ready", ready: !mine.ready })}>{mine.ready ? t("notReady") : t("ready")}</button>}
            {lb.isHost && !lb.searchUntil && <button className="btn btn-gold" disabled={!allReady} onClick={() => act({ action: "start" })}>{lb.members.length === 4 ? t("startMatch") : `${t("startMatch")} (${t("fillAI")})`}</button>}
            {!lb.isPublic && <button className="btn btn-ghost" onClick={async () => { try { setFriends((await api<{ friends: Friend[] }>("/api/friends")).friends); setInvite(true); } catch (e) { toast(err(e), "err"); } }}>✉️ {t("inviteById")}</button>}
          </div>
        </>
      )}
      {invite && (
        <Modal title={t("inviteById")} onClose={() => setInvite(false)}>
          {friends.length === 0 && <div className="text-sm text-white/60">{t("noFriends")}</div>}
          <div className="space-y-2">
            {friends.map((f) => (
              <div key={f.publicId} className="flex items-center gap-3 rounded-xl bg-black/25 p-2">
                <Avatar avatar={f.avatar} frame={f.frame} size={40} />
                <div className="min-w-0 flex-1"><div className="truncate text-sm font-bold">{f.username}</div><div className={`text-[11px] ${f.online ? "text-[#7be0a8]" : "text-white/40"}`}>{f.inMatch ? t("inMatch") : f.online ? t("onlineNow") : t("offlineNow")}</div></div>
                <button className="btn btn-gold !px-3 !py-1.5 text-xs" disabled={!f.online || f.inMatch} onClick={async () => { await api("/api/lobby", { action: "invite", publicId: f.publicId }).then(() => toast(t("invited"), "ok")).catch((e) => toast(err(e), "err")); }}>{t("invite")}</button>
              </div>
            ))}
          </div>
        </Modal>
      )}
    </Screen>
  );
}

/** Quick-search loader: the trump ace flips to the player's cardback and back every 1.6s (mirrors the Flutter _SearchingCardFlip). Shows a static cardback when the OS asks for reduced motion (see globals.css). */
function SearchingCardFlip({ back, w = 168 }: { back: string; w?: number }) {
  return (
    <div className="search-flip-scene" style={{ width: w, height: Math.round(w * 1.42) }} aria-hidden="true">
      <div className="search-flip">
        <div className="search-flip-face"><PlayingCard card={{ s: "S", r: 14 }} w={w} legal /></div>
        <div className="search-flip-face search-flip-back"><CardBack w={w} back={back} /></div>
      </div>
    </div>
  );
}
