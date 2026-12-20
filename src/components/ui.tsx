"use client";
import { CSSProperties, ReactNode, createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { Card } from "@/lib/hokm/engine";
import { SuitIcon } from "./SuitIcon";
import { CatalogItem, ITEM_MAP } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n";
import { sfx } from "@/lib/audio";

export const ToastCtx = createContext<(msg: string, kind?: "ok" | "err" | "ad") => void>(() => {});
export const useToast = () => useContext(ToastCtx);

const AVATAR_IMAGES: Record<string, string> = {
  av_fox: "01.webp", av_cat: "02.webp", av_owl: "03.webp", av_bear: "04.webp",
  av_wolf: "05.webp", av_lion: "06.webp", av_eagle: "07.webp", av_tiger: "08.webp",
  av_ninja: "09.webp", av_dragon: "10.webp", av_shah: "11.webp", av_pari: "12.webp",
  av_cyrus: "13.webp", av_nader: "14.webp", av_luti: "15.webp",
};
const FRAME_IMAGES: Record<string, string> = {
  fr_basic: "01_royal_gold.webp", fr_silver: "11_steel_knight.webp", fr_gold: "01_royal_gold.webp",
  fr_emerald: "15_emerald.webp", fr_ruby: "06_infernal.webp", fr_weekly: "09_arcane_energy.webp",
  fr_champion: "03_celestial.webp", fr_shah: "13_sword_banner.webp", fr_pari: "12_blossom.webp",
  fr_arcane: "02_arcane_purple.webp", fr_woodland: "04_woodland.webp", fr_celestial: "03_celestial.webp",
  fr_royal_blue: "05_royal_blue.webp", fr_laurel: "07_laurel.webp", fr_ice: "08_ice_crystal.webp",
  fr_dragon: "10_dragon.webp", fr_mage: "14_mage_royal.webp",
};

export function AvatarPortrait({ avatar, size = 56, className = "", style }: { avatar: string; size?: number; className?: string; style?: CSSProperties }) {
  const src = AVATAR_IMAGES[avatar] ?? AVATAR_IMAGES.av_fox;
  return <div className={`grid shrink-0 place-items-center overflow-hidden rounded-full ${className}`} style={{ width: size, height: size, background: "#21170f", boxShadow: "inset 0 0 0 1px rgba(255,230,190,.18)", ...style }}>
    <img src={`/avatars/${src}`} alt="" draggable={false} className="h-full w-full rounded-full object-cover" />
  </div>;
}
// Inner (transparent) hole radius of each 512px frame artwork, measured from its alpha channel.
const FRAME_HOLE: Record<string, number> = {
  "01_royal_gold.webp": 95, "02_arcane_purple.webp": 98, "03_celestial.webp": 96, "04_woodland.webp": 99, "05_royal_blue.webp": 99,
  "06_infernal.webp": 105, "07_laurel.webp": 104, "08_ice_crystal.webp": 97, "09_arcane_energy.webp": 101, "10_dragon.webp": 97,
  "11_steel_knight.webp": 99, "12_blossom.webp": 97, "13_sword_banner.webp": 95, "14_mage_royal.webp": 101, "15_emerald.webp": 98,
};
/** Portrait fills the whole inner circle (slightly tucked under the frame); the frame artwork wraps around it and may overflow the box. */
const PORTRAIT_RATIO = 0.7;
export function AvatarFrame({ frame, size = 56, className = "", style }: { frame: string; size?: number; className?: string; style?: CSSProperties }) {
  if (frame === "fr_basic" || frame === "fr_silver" || frame === "fr_gold") {
    const metal = frame === "fr_basic" ? ["#f0c18a", "#a65f32", "#63351f"] : frame === "fr_silver" ? ["#ffffff", "#aeb8c2", "#65717c"] : ["#fff0a5", "#d5a12d", "#80520e"];
    const thickness = Math.max(3, size * 0.105);
    return <div aria-hidden="true" className={`pointer-events-none absolute rounded-full ${className}`} style={{ width: size * PORTRAIT_RATIO, height: size * PORTRAIT_RATIO, left: "50%", top: "50%", transform: "translate(-50%,-50%)", border: `${thickness}px solid ${metal[1]}`, background: "transparent", boxShadow: `0 1px 3px #000b, inset 0 1px 2px ${metal[0]}88, 0 0 0 1px ${metal[2]}88`, ...style }}>
      <span className="absolute inset-[-2px] rounded-full" style={{ background: `conic-gradient(from 220deg, transparent 0deg, ${metal[0]}cc 24deg, transparent 52deg, transparent 180deg, ${metal[2]}66 230deg, transparent 270deg)`, mask: "radial-gradient(farthest-side, transparent calc(100% - 2px), #000 calc(100% - 1px))", opacity: .8 }} />
    </div>;
  }
  const src = FRAME_IMAGES[frame];
  if (!src) return <div aria-hidden="true" className={`pointer-events-none absolute rounded-full border-[3px] border-[#d6b66e] ${className}`} style={{ width: size * PORTRAIT_RATIO, height: size * PORTRAIT_RATIO, left: "50%", top: "50%", transform: "translate(-50%,-50%)", ...style }} />;
  const hole = (FRAME_HOLE[src] ?? 98) * 0.95; // slight overlap so no gap shows between portrait and frame
  const w = (size * PORTRAIT_RATIO * 512) / (2 * hole);
  return <img aria-hidden="true" src={`/frames/${src}`} alt="" draggable={false} className={`pointer-events-none absolute max-w-none ${frame === "fr_weekly" || frame === "fr_champion" ? "vision-frame" : ""} ${className}`} style={{ width: w, height: w, left: "50%", top: "50%", transform: "translate(-50%,-50%)", filter: "drop-shadow(0 2px 5px #000b)", ...style }} />;
}
export function Avatar({ avatar, frame, size = 56, className = "", style }: { avatar: string; frame: string; size?: number; className?: string; style?: CSSProperties }) {
  return <div className={`relative inline-grid shrink-0 place-items-center rounded-full ${className}`} style={{ width: size, height: size, ...style }}><AvatarPortrait avatar={avatar} size={size * PORTRAIT_RATIO} /><AvatarFrame frame={frame} size={size} /></div>;
}

const RANK: Record<number, string> = { 11: "J", 12: "Q", 13: "K", 14: "A" };
export const rankLabel = (r: number) => RANK[r] ?? String(r);
const isRed = (s: string) => s === "H" || s === "D";

export function PlayingCard({ card, w = 56, legal, dim, onClick, className = "", style }: { card: Card; w?: number; legal?: boolean; dim?: boolean; onClick?: () => void; className?: string; style?: CSSProperties }) {
  const h = Math.round(w * 1.42);
  const r = rankLabel(card.r);
  const face = card.r >= 11 && card.r <= 13;
  return (
    <div
      onClick={onClick}
      className={`pcard ${isRed(card.s) ? "red" : ""} ${legal ? "legalglow" : ""} ${className}`}
      style={{ width: w, height: h, filter: dim ? "brightness(.62) saturate(.7)" : undefined, cursor: onClick ? "pointer" : undefined, ...style }}
    >
      <div style={{ position: "absolute", top: h * 0.04, left: w * 0.08, lineHeight: 1, textAlign: "center", fontWeight: 800, fontSize: w * 0.3, fontFamily: "Georgia, 'Times New Roman', serif" }}>
        <div>{r}</div>
        <SuitIcon suit={card.s} size={w * 0.26} style={{ margin: "1px auto 0" }} />
      </div>
      <div style={{ position: "absolute", bottom: h * 0.04, right: w * 0.08, lineHeight: 1, textAlign: "center", fontWeight: 800, fontSize: w * 0.3, transform: "rotate(180deg)", fontFamily: "Georgia, serif" }}>
        <div>{r}</div>
        <SuitIcon suit={card.s} size={w * 0.26} style={{ margin: "1px auto 0" }} />
      </div>
      <div style={{ position: "absolute", inset: 0, display: "grid", placeItems: "center", fontSize: card.r === 14 ? w * 0.78 : face ? w * 0.34 : w * 0.5 }}>
        {face ? (
          <div style={{ width: w * 0.5, height: h * 0.5, border: `1.5px solid currentColor`, borderRadius: 5, display: "grid", placeItems: "center", background: "rgba(232,199,103,.18)", fontFamily: "Georgia, serif", fontWeight: 800, fontSize: w * 0.34, lineHeight: 1 }}>
            <div>{r}<SuitIcon suit={card.s} size={w * 0.26} style={{ margin: "1px auto 0" }} /></div>
          </div>
        ) : (
          <SuitIcon suit={card.s} size={card.r === 14 ? w * 0.62 : w * 0.42} />
        )}
      </div>
    </div>
  );
}

export function CardBack({ w = 40, back = "cb_classic", className = "", style }: { w?: number; back?: string; className?: string; style?: CSSProperties }) {
  const it = ITEM_MAP[back] ?? ITEM_MAP.cb_classic;
  const c = (it.data.c as [string, string]) ?? ["#0f4c3a", "#062a20"];
  const acc = (it.data.accent as string) ?? "#e8c767";
  return (
    <div
      className={`cardback ${back === "cb_shah" || back === "cb_pari" ? "cardback-royal" : ""} ${className}`}
      style={{ width: w, height: Math.round(w * 1.42), ["--cw" as string]: `${w}px`, ["--acc" as string]: acc, background: `radial-gradient(ellipse at 50% 50%, ${acc}22 0 12%, transparent 13%), repeating-linear-gradient(45deg, rgba(255,255,255,.055) 0 2px, transparent 2px 7px), linear-gradient(145deg, ${c[0]}, ${c[1]})`, ...style }}
    />
  );
}

export function Coin({ size = 16 }: { size?: number }) {
  return (
    <span className="inline-grid place-items-center rounded-full align-middle" style={{ width: size, height: size, background: "radial-gradient(circle at 30% 30%, #fff1a8, #e0a92c 60%, #9a6b12)", boxShadow: "inset 0 0 0 1.5px rgba(120,80,0,.6)", color: "#6b4600" }}>
      <SuitIcon suit="S" size={size * 0.62} />
    </span>
  );
}

export function Modal({ children, onClose, title, wide }: { children: ReactNode; onClose?: () => void; title?: string; wide?: boolean }) {
  // Closing plays a short fade, then the parent unmounts the modal completely (no hidden layer is left behind).
  const [closing, setClosing] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const close = useCallback(() => {
    if (!onClose || timer.current) return;
    setClosing(true);
    timer.current = setTimeout(onClose, 160);
  }, [onClose]);
  useEffect(() => () => { if (timer.current) clearTimeout(timer.current); }, []);
  useEffect(() => {
    const k = (e: KeyboardEvent) => e.key === "Escape" && close();
    window.addEventListener("keydown", k);
    return () => window.removeEventListener("keydown", k);
  }, [close]);
  return (
    <div className={`${closing ? "modal-out" : "anim-fade"} fixed inset-0 z-50 grid place-items-center bg-black/70 p-4`} onClick={close}>
      <div className={`panel ${closing ? "modal-out-panel" : "anim-pop"} max-h-[88dvh] w-full overflow-y-auto p-5 ${wide ? "max-w-md" : "max-w-sm"}`} onClick={(e) => e.stopPropagation()}>
        <div className="mb-3 flex items-start justify-between gap-3">
          {title ? <h2 className="text-lg font-extrabold text-[var(--gold)]">{title}</h2> : <span />}
          {onClose && (
            <button type="button" onClick={close} aria-label="×" className="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-white/10 text-base leading-none hover:bg-white/20">✕</button>
          )}
        </div>
        {children}
      </div>
    </div>
  );
}

export function Screen({ title, onBack, right, children }: { title: string; onBack?: () => void; right?: ReactNode; children: ReactNode }) {
  const { t, rtl } = useI18n();
  return (
    <div className="anim-fade mx-auto flex h-dvh w-full max-w-lg flex-col">
      <header className="flex items-center gap-3 px-4 pb-2 pt-4">
        {onBack && (
          <button onClick={() => { sfx.click(); onBack(); }} className="btn btn-ghost !px-3 !py-2" aria-label={t("back")}>
            <span style={{ display: "inline-block", transform: rtl ? "scaleX(-1)" : undefined }}>←</span>
          </button>
        )}
        <h1 className="flex-1 truncate text-xl font-extrabold">{title}</h1>
        {right}
      </header>
      <div className="min-h-0 flex-1 overflow-y-auto px-4 pb-6">{children}</div>
    </div>
  );
}

export function ItemPreview({ item, size = 64 }: { item: CatalogItem; size?: number }) {
  switch (item.type) {
    case "avatar":
      return <AvatarPortrait avatar={item.id} size={size} />;
    case "frame":
      return <Avatar avatar="av_fox" frame={item.id} size={size} />;
    case "cardback":
      return <CardBack w={size * 0.7} back={item.id} />;
    case "badge":
      return <div className="grid place-items-center rounded-full bg-black/30" style={{ width: size, height: size, fontSize: size * 0.55, border: "2px solid var(--gold-2)" }}>{item.data.emoji as string}</div>;
    case "table": {
      const f = item.data.felt as [string, string];
      return <div className="rounded-2xl" style={{ width: size * 1.4, height: size, background: `radial-gradient(ellipse at 50% 38%, ${f[0]}, ${f[1]}), repeating-linear-gradient(0deg,rgba(255,255,255,.035) 0 1px,transparent 1px 4px)`, border: "5px solid #6b4727", outline: "1px solid rgba(231,190,112,.35)", boxShadow: "inset 0 0 20px rgba(0,0,0,.6)" }} />;
    }
    default:
      return <div className="grid place-items-center" style={{ width: size, height: size, fontSize: size * 0.6 }}>🎁</div>;
  }
}

export function Segmented<T extends string | number>({ value, options, onChange }: { value: T; options: { v: T; label: string }[]; onChange: (v: T) => void }) {
  return (
    <div className="flex gap-1 rounded-2xl bg-black/30 p-1">
      {options.map((o) => (
        <button key={String(o.v)} onClick={() => { sfx.click(); onChange(o.v); }} className={`flex-1 rounded-xl px-2 py-2 text-sm font-bold transition ${o.v === value ? "bg-[var(--gold)] text-[#2a1d00] shadow" : "text-white/80"}`}>
          {o.label}
        </button>
      ))}
    </div>
  );
}

export const Spinner = () => <div className="mx-auto my-6 h-8 w-8 animate-spin rounded-full border-4 border-white/20 border-t-[var(--gold)]" />;

/** Small unobtrusive banner slot. No ad network SDK is integrated yet: when no ad can be shown, the required notice is displayed once as a top notification. */
export function AdBanner({ placement }: { placement: string }) {
  const toast = useToast();
  const { t } = useI18n();
  useEffect(() => {
    const k = `hs_noad_${placement}`;
    if (sessionStorage.getItem(k)) return;
    sessionStorage.setItem(k, "1");
    const id = setTimeout(() => toast(t("noAd"), "ad"), 1200);
    return () => clearTimeout(id);
  }, [placement, toast, t]);
  return null;
}
