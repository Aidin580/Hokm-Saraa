"use client";
import { useEffect, useMemo, useRef, useState } from "react";
import { Card, PlayerView, SUITS, Suit, cid, teamOf } from "@/lib/hokm/engine";
import { SuitIcon } from "./SuitIcon";
import { ITEM_MAP, QUICK_CHAT } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n";
import { sfx } from "@/lib/audio";
import { Avatar, CardBack, PlayingCard } from "./ui";

export type GameView = Omit<PlayerView, "history">;
export interface SeatInfo { seat: number; name: string; avatar: string; frame: string; level: number; publicId: number | null; bot: boolean; ai: boolean; cardBack: string }
export interface TableModel {
  mode: "online" | "offline";
  you: number;
  game: GameView;
  seats: SeatInfo[];
  chat?: { id: number; seat: number; code: string }[];
  deadline: number | null; // epoch ms (server clock)
  skew: number; // serverNow - clientNow
  startsIn: number; // ms until the first turn (dealing animation window)
  canResume?: boolean;
  felt: [string, string];
  myBack: string;
  matchKey: string;
}
interface Props {
  model: TableModel;
  onPlay: (c: Card) => void;
  onTrump: (s: Suit) => void;
  onProfile: (seat: number) => void;
  onMenu: () => void;
  onChat?: (code: string) => void;
  onResume?: () => void;
}

const rel = (seat: number, you: number) => (seat - you + 4) % 4;
const DIR = [[0, 1], [1, 0], [0, -1], [-1, 0]]; // rel -> unit vector (screen)

function useWidth() {
  const ref = useRef<HTMLDivElement>(null);
  const [w, setW] = useState(390);
  useEffect(() => {
    if (!ref.current) return;
    const ro = new ResizeObserver((e) => setW(e[0].contentRect.width));
    ro.observe(ref.current);
    return () => ro.disconnect();
  }, []);
  return [ref, w] as const;
}

function useNow(active: boolean, ms = 100) {
  const [n, setN] = useState(() => Date.now());
  useEffect(() => {
    if (!active) return;
    const id = setInterval(() => setN(Date.now()), ms);
    return () => clearInterval(id);
  }, [active, ms]);
  return n;
}

function TimerRing({ size, frac }: { size: number; frac: number }) {
  const r = size / 2 + 3;
  const c = 2 * Math.PI * r;
  const danger = frac < 0.33;
  return (
    <svg className="pointer-events-none absolute" width={size + 12} height={size + 12} style={{ left: -6, top: -6, transform: "rotate(-90deg)" }}>
      <circle cx={(size + 12) / 2} cy={(size + 12) / 2} r={r} fill="none" stroke="rgba(0,0,0,.35)" strokeWidth={4} />
      <circle cx={(size + 12) / 2} cy={(size + 12) / 2} r={r} fill="none" stroke={danger ? "#ff6b5e" : "#e8c767"} strokeWidth={4} strokeLinecap="round" strokeDasharray={c} strokeDashoffset={c * (1 - Math.max(0, Math.min(1, frac)))} style={{ transition: "stroke-dashoffset .12s linear, stroke .3s" }} />
    </svg>
  );
}

function SeatView({ s, game, mine, active, frac, bubble, onClick, count, back, t }: {
  s: SeatInfo; game: GameView; mine: boolean; active: boolean; frac: number | null; bubble?: string; onClick: () => void; count: number; back: string; t: (k: string) => string;
}) {
  const size = 54;
  const isHakem = game.hakem === s.seat;
  return (
    <div className="flex w-[96px] flex-col items-center" style={{ zIndex: 5 }}>
      <div className="relative">
        {bubble && (
          <div className="absolute -top-9 left-1/2 z-20 -translate-x-1/2 whitespace-nowrap rounded-2xl bg-white px-3 py-1 text-xs font-bold text-[#1b2b22] shadow-lg" style={{ animation: "bubble 3.2s both" }}>
            {bubble}
          </div>
        )}
        <button onClick={onClick} className={`relative rounded-full ${active && frac === null ? "turnring" : ""}`} aria-label={s.name}>
          {active && frac !== null && <TimerRing size={size} frac={frac} />}
          <Avatar avatar={s.avatar} frame={s.frame} size={size} />
        </button>
        {isHakem && (
          <span className="absolute -right-1.5 -top-1.5 grid h-6 w-6 place-items-center rounded-full bg-[var(--gold)] text-[13px] shadow" title={t("hakem")}>👑</span>
        )}
        {s.ai && (
          <span className="absolute -bottom-1 left-1/2 -translate-x-1/2 rounded-md bg-[#1d2f27] px-1.5 text-[10px] font-extrabold leading-4 tracking-wide text-[#9fe0bd] ring-1 ring-[#5fbf8f]/60">AI</span>
        )}
      </div>
      <div className={`mt-1.5 max-w-full truncate rounded-full px-2 text-[12px] font-bold leading-5 ${mine ? "bg-[var(--gold)]/90 text-[#2a1d00]" : "bg-black/45 text-white"}`}>{s.name}</div>
      {count > 0 && (
        <div className="relative mt-1 flex items-center" dir="ltr" style={{ height: 24 }}>
          {[0, 1, 2].map((i) => (
            <CardBack key={i} w={16} back={back} style={{ marginInlineStart: i ? -11 : 0 }} />
          ))}
          <span className="ms-1 rounded-full bg-black/60 px-1.5 text-[11px] font-bold tabular-nums">{count}</span>
        </div>
      )}
    </div>
  );
}

function HakemReveal({ model, onDone }: { model: TableModel; onDone: () => void }) {
  const { t } = useI18n();
  const reveal = model.game.hakemReveal!;
  const [idx, setIdx] = useState(0);
  useEffect(() => {
    sfx.deal();
    const id = setInterval(() => setIdx((i) => { if (i + 1 >= reveal.length) { clearInterval(id); return reveal.length; } if (i % 2 === 0) sfx.play(); return i + 1; }), 150);
    return () => clearInterval(id);
  }, [reveal.length]);
  useEffect(() => {
    const id = setTimeout(onDone, reveal.length * 150 + 1700);
    return () => clearTimeout(id);
  }, [reveal.length, onDone]);
  const done = idx >= reveal.length;
  const hk = model.seats[model.game.hakem];
  const shown = reveal.slice(0, idx);
  return (
    <div className="absolute inset-0 z-30 bg-black/35 backdrop-blur-[1px]">
      <div className="absolute left-1/2 top-[18%] -translate-x-1/2 text-center text-sm font-bold text-[var(--gold)]">{done ? t("hakemIs", { name: hk.name }) : t("dealing")}</div>
      {[0, 1, 2, 3].map((r) => {
        const seat = (model.you + r) % 4;
        const cards = shown.filter((x) => x.seat === seat);
        const pos: Record<number, string> = { 0: "left-1/2 bottom-[16%] -translate-x-1/2", 1: "right-[12%] top-1/2 -translate-y-1/2", 2: "left-1/2 top-[26%] -translate-x-1/2", 3: "left-[12%] top-1/2 -translate-y-1/2" };
        return (
          <div key={r} className={`absolute flex ${pos[r]} ${r % 2 ? "flex-col" : ""}`} dir="ltr">
            {cards.slice(-6).map((c, i) => (
              <div key={`${c.card.s}${c.card.r}`} style={{ marginInlineStart: r % 2 || !i ? 0 : -26, marginTop: r % 2 && i ? -42 : 0, animation: "revealCard .22s both", ["--fx" as string]: "0px", ["--fy" as string]: "-60px" }}>
                <PlayingCard card={c.card} w={38} className={done && c.card.r === 14 && seat === model.game.hakem ? "legalglow" : ""} />
              </div>
            ))}
          </div>
        );
      })}
    </div>
  );
}

export default function Table({ model, onPlay, onTrump, onProfile, onMenu, onChat, onResume }: Props) {
  const { t, n, lang } = useI18n();
  const [boxRef, W] = useWidth();
  const g = model.game;
  const you = model.you;
  const myTeam = teamOf(you);
  const [revealDone, setRevealDone] = useState(false);
  const revealKey = useRef("");
  const showReveal = !!g.hakemReveal && g.handNo === 1 && g.phase === "trump" && !revealDone && model.startsIn > 1500;
  useEffect(() => {
    if (revealKey.current !== model.matchKey) { revealKey.current = model.matchKey; setRevealDone(false); }
  }, [model.matchKey]);
  const doneCb = useRef(() => setRevealDone(true));

  // ---- trick collection animation + sound cues ----
  const [collecting, setCollecting] = useState(false);
  const prev = useRef({ trick: 0, seq: -1, phase: "", handNo: 0, trump: "" as string | null });
  useEffect(() => {
    const p = prev.current;
    if (g.phase === "trickDone" && p.phase !== "trickDone") {
      setCollecting(false);
      const id = setTimeout(() => { setCollecting(true); sfx.collect(); }, 650);
      p.phase = g.phase;
      return () => clearTimeout(id);
    }
    // eslint-disable-next-line react-hooks/set-state-in-effect -- derived from the engine state transition detected here
    if (g.phase !== "trickDone") setCollecting(false);
    if (g.trick.length > p.trick) sfx.play();
    if (g.handNo !== p.handNo && p.handNo !== 0) sfx.deal();
    if (g.trump && g.trump !== p.trump) { sfx.trump(); sfx.deal(); }
    if (g.phase === "handDone" && p.phase !== "handDone") sfx.hand();
    if (g.phase === "play" && g.turn === you && (p.seq !== g.seq)) sfx.turn();
    p.trick = g.trick.length; p.seq = g.seq; p.phase = g.phase; p.handNo = g.handNo; p.trump = g.trump;
  }, [g, you]);

  // ---- timer ----
  const turnSeat = g.phase === "trump" ? g.hakem : g.turn;
  const now = useNow(model.deadline !== null);
  const remaining = model.deadline !== null ? model.deadline - (now + model.skew) : null;
  const frac = remaining !== null ? remaining / 15000 : null;

  // ---- chat bubbles ----
  const [bubbles, setBubbles] = useState<{ id: number; seat: number; text: string }[]>([]);
  const lastChat = useRef<number | null>(null);
  useEffect(() => {
    const ch = model.chat ?? [];
    if (lastChat.current === null) { lastChat.current = ch.length ? ch[ch.length - 1].id : 0; return; }
    const fresh = ch.filter((c) => c.id > (lastChat.current as number));
    if (!fresh.length) return;
    lastChat.current = fresh[fresh.length - 1].id;
    const add = fresh.map((c) => ({ id: c.id, seat: c.seat, text: QUICK_CHAT.find((q) => q.id === c.code)?.[lang] ?? "" }));
    setBubbles((b) => [...b, ...add]);
    const ids = add.map((a) => a.id);
    setTimeout(() => setBubbles((b) => b.filter((x) => !ids.includes(x.id))), 3300);
  }, [model.chat, lang]);
  const [chatOpen, setChatOpen] = useState(false);

  // ---- sizes ----
  const cw = Math.min(76, (W - 16) / 7.4);
  const step = Math.min(cw * 0.74, (W - 16 - cw) / Math.max(1, g.hand.length - 1));
  const tw = Math.min(62, W * 0.15);
  const tcards = g.trick;
  const winnerRel = g.trickWinner !== null ? rel(g.trickWinner, you) : null;
  const myTurn = !showReveal && g.phase === "play" && g.turn === you && !model.seats[you].ai;
  const legalSet = useMemo(() => new Set(g.legal.map(cid)), [g.legal]);
  const trumpPick = g.phase === "trump" && g.hakem === you && !showReveal && !model.seats[you].ai;
  const felt = model.felt;
  const tricksUs = g.tricksWon[myTeam], tricksThem = g.tricksWon[1 - myTeam];
  const teamName = (tm: number) => (tm === myTeam ? t("us") : t("them"));

  return (
    <div ref={boxRef} className="relative mx-auto flex h-dvh w-full max-w-lg flex-col overflow-hidden select-none">
      {/* top bar */}
      <div className="z-10 flex items-center justify-between gap-2 px-3 pt-3" dir="ltr">
        <button onClick={() => { sfx.click(); onMenu(); }} className="btn btn-ghost !px-3 !py-2 text-lg leading-none" aria-label={t("leaveMatch")}>☰</button>
        <div className="panel flex items-center gap-3 !rounded-2xl px-4 py-1.5 text-center">
          <div>
            <div className="text-[10px] text-white/60">{t("us")}</div>
            <div className="text-xl font-black text-[var(--gold)] tabular-nums">{n(g.handsWon[myTeam])}</div>
          </div>
          <div className="text-[11px] leading-tight text-white/70">
            <div>{t("toWin", { n: g.target })}</div>
            <div className="font-bold tabular-nums">{t("tricks")} {n(tricksUs)}–{n(tricksThem)}</div>
          </div>
          <div>
            <div className="text-[10px] text-white/60">{t("them")}</div>
            <div className="text-xl font-black tabular-nums">{n(g.handsWon[1 - myTeam])}</div>
          </div>
        </div>
        <div className="grid h-11 w-11 place-items-center rounded-2xl bg-white text-2xl font-black shadow" style={{ color: g.trump === "H" || g.trump === "D" ? "#c3202b" : "#111" }} title={t("trump")}>
          {g.trump ? <SuitIcon suit={g.trump} size={26} /> : "?"}
        </div>
      </div>

      {/* table */}
      <div className="relative mx-2 mb-1 mt-2 flex-1" style={{ ["--f1" as string]: felt[0], ["--f2" as string]: felt[1] }}>
        <div className="felt absolute inset-0 rounded-[36px]" />
        <div className="absolute inset-0 rounded-[36px]" style={{ boxShadow: "0 0 0 6px #3b2412, 0 0 0 8px #1a0f07, 0 12px 30px rgba(0,0,0,.5)" }} />
        {[0, 1, 2, 3].map((r) => {
          const seat = (you + r) % 4;
          const s = model.seats[seat];
          const pos: Record<number, React.CSSProperties> = {
            0: { left: 10, bottom: 8 },
            1: { right: 6, top: "30%" },
            2: { left: "50%", top: 10, transform: "translateX(-50%)" },
            3: { left: 6, top: "30%" },
          };
          return (
            <div key={r} className="absolute" style={pos[r]}>
              <SeatView s={s} game={g} mine={teamOf(seat) === myTeam} active={turnSeat === seat && (g.phase === "play" || g.phase === "trump")} frac={turnSeat === seat ? frac : null}
                bubble={bubbles.find((b) => b.seat === seat)?.text} onClick={() => onProfile(seat)} count={r === 0 ? 0 : g.handCounts[seat]} back={s.cardBack} t={t} />
            </div>
          );
        })}

        {/* trick */}
        <div className="absolute left-1/2 top-[46%] z-10" style={{ transform: "translate(-50%,-50%)" }}>
          {tcards.map((p) => {
            const r = rel(p.seat, you);
            const [dx, dy] = DIR[r];
            const off = { x: dx * tw * 0.62, y: dy * tw * 0.62 };
            const rot = [-3, 7, 4, -8][r];
            const cdir = winnerRel !== null ? DIR[winnerRel] : [0, 0];
            return (
              <div key={cid(p.card)} className="absolute" style={{ left: off.x - tw / 2, top: off.y - (tw * 1.42) / 2 }}>
                <div style={{
                  ["--px" as string]: `${dx * 150}px`, ["--py" as string]: `${dy * 150}px`, ["--rot" as string]: `${rot}deg`, ["--pr" as string]: `${rot * 3}deg`,
                  ["--cx" as string]: `${cdir[0] * 220}px`, ["--cy" as string]: `${cdir[1] * 220}px`,
                  animation: collecting ? "collect .5s ease-in forwards" : "playFrom .32s cubic-bezier(.2,.8,.3,1) both", transform: `rotate(${rot}deg)`,
                }}>
                  <PlayingCard card={p.card} w={tw} />
                </div>
              </div>
            );
          })}
        </div>

        {g.phase === "trump" && !trumpPick && !showReveal && (
          <div className="absolute left-1/2 top-[44%] z-10 -translate-x-1/2 -translate-y-1/2 rounded-2xl bg-black/55 px-4 py-2 text-center text-sm font-bold anim-fade">
            {t("hakemChoosing", { name: model.seats[g.hakem].name })}
          </div>
        )}
        {g.phase === "handDone" && g.handResult && (
          <div className="absolute left-1/2 top-[44%] z-20 w-[78%] -translate-x-1/2 -translate-y-1/2 panel anim-pop p-4 text-center">
            <div className="text-[var(--gold)] text-lg font-black">{t("handWon", { n: g.handResult.handNo, team: teamName(g.handResult.winnerTeam), a: g.handResult.tricks[g.handResult.winnerTeam], b: g.handResult.tricks[1 - g.handResult.winnerTeam] })}</div>
            <div className="mt-1 text-xs text-white/70">{g.handResult.hakemTeamWon ? t("hakemStays") : t("hakemPasses")}</div>
          </div>
        )}
        {/* eslint-disable-next-line react-hooks/refs -- doneCb always holds the latest callback */}
        {showReveal && <HakemReveal model={model} onDone={doneCb.current} />}
      </div>

      {/* AI takeover banner */}
      {model.seats[you].ai && g.phase !== "matchDone" && (
        <div className="mx-3 mb-1 flex items-center justify-between gap-2 rounded-xl bg-[#1d2f27] px-3 py-2 text-xs font-bold text-[#9fe0bd] ring-1 ring-[#5fbf8f]/50 anim-pop">
          <span>🤖 {t("aiControl")}</span>
          {model.canResume && onResume && <button className="btn btn-gold !px-3 !py-1 text-xs" onClick={onResume}>{t("takeBack")}</button>}
        </div>
      )}

      {/* hand */}
      <div className="relative z-10 pb-3 pt-1" style={{ minHeight: cw * 1.42 + 34 }}>
        <div className="mb-1 h-5 text-center text-xs font-bold text-[var(--gold)]">{myTurn && <span className="anim-pop inline-block">{t("yourTurn")} — {t("tapToPlay")}</span>}</div>
        <div className="flex justify-center" dir="ltr" key={`${g.handNo}`}>
          {g.hand.map((c, i) => {
            const legal = myTurn && legalSet.has(cid(c));
            return (
              <div key={cid(c)} style={{ marginInlineStart: i ? step - cw : 0, animation: `dealIn .45s cubic-bezier(.2,.8,.3,1) ${Math.min(i, 12) * 45}ms both`, ["--fy" as string]: "-260px", ["--fx" as string]: `${(6 - i) * 12}px`, transform: legal ? "translateY(-12px)" : undefined, transition: "transform .15s", zIndex: i }}>
                <PlayingCard card={c} w={cw} legal={legal} dim={myTurn && !legal} onClick={myTurn ? () => (legal ? onPlay(c) : sfx.error()) : undefined} />
              </div>
            );
          })}
        </div>
      </div>

      {/* chat */}
      {model.mode === "online" && onChat && (
        <div className="absolute bottom-[calc(1.42*var(--cwv)+44px)] end-3 z-20" style={{ ["--cwv" as string]: `${cw}px`, bottom: cw * 1.42 + 48 }}>
          <button className="btn btn-ghost !rounded-full !px-3 !py-2 text-lg" onClick={() => { sfx.click(); setChatOpen((o) => !o); }} aria-label={t("quickChat")}>💬</button>
          {chatOpen && (
            <div className="panel anim-pop absolute bottom-12 end-0 grid w-56 grid-cols-2 gap-1.5 p-2">
              {QUICK_CHAT.map((q) => (
                <button key={q.id} className="btn btn-ghost !px-2 !py-1.5 text-xs" onClick={() => { onChat(q.id); setChatOpen(false); }}>{q[lang]}</button>
              ))}
            </div>
          )}
        </div>
      )}

      {/* trump selection */}
      {trumpPick && (
        <div className="absolute inset-x-0 bottom-0 z-30 anim-up">
          <div className="panel mx-3 mb-[calc(1.42*var(--cwv)+22px)] p-4 text-center" style={{ ["--cwv" as string]: `${cw}px` }}>
            <div className="mb-3 text-base font-extrabold text-[var(--gold)]">{t("chooseTrump")}</div>
            <div className="grid grid-cols-4 gap-2">
              {SUITS.map((s) => (
                <button key={s} onClick={() => onTrump(s)} className="btn btn-ghost grid place-items-center !py-3 hover:!bg-white/15" aria-label={s} style={{ color: s === "H" || s === "D" ? "#ff6a6a" : "#fff" }}>
                  <SuitIcon suit={s} size={36} />
                </button>
              ))}
            </div>
          </div>
        </div>
      )}
      {void ITEM_MAP}
    </div>
  );
}
