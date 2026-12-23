"use client";
import { CSSProperties, ReactNode, createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Card } from "@/lib/hokm/engine";
import { SuitIcon } from "./SuitIcon";
import { CatalogItem, ITEM_MAP } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n";
import { sfx } from "@/lib/audio";

export const ToastCtx = createContext<(msg: string, kind?: "ok" | "err" | "ad") => void>(() => {});
export const useToast = () => useContext(ToastCtx);

/** Bump when an avatar/frame image is replaced under the same file name, so browsers drop their cached copy. */
const ASSET_VERSION = 8;
const AVATAR_IMAGES: Record<string, string> = {
  av_fox: "01.webp", av_cat: "02.webp", av_owl: "03.webp", av_bear: "04.webp",
  av_wolf: "05.webp", av_lion: "06.webp", av_eagle: "07.webp", av_tiger: "08.webp",
  av_ninja: "09.webp", av_dragon: "10.webp", av_shah: "04.webp", av_pari: "11.webp",
  av_cyrus: "13.webp", av_nader: "14.webp", av_ayyar: "15.webp", av_khanom2: "16.webp", av_artemis: "17.webp",
};
const FRAME_IMAGES: Record<string, string> = {
  fr_basic: "ring_bronze.webp", fr_silver: "ring_silver.webp", fr_gold: "ring_gold.webp",
  fr_emerald: "15_emerald.webp", fr_ruby: "06_infernal.webp", fr_weekly: "09_arcane_energy.webp",
  fr_champion: "16_champion.webp", fr_shah: "13_sword_banner.webp", fr_pari: "12_blossom.webp",
  fr_arcane: "02_arcane_purple.webp", fr_woodland: "04_woodland.webp", fr_celestial: "03_celestial.webp",
  fr_royal_blue: "05_royal_blue.webp", fr_laurel: "07_laurel.webp", fr_ice: "08_ice_crystal.webp",
  fr_dragon: "10_dragon.webp", fr_mage: "14_mage_royal.webp",
};

export function AvatarPortrait({ avatar, size = 56, className = "", style }: { avatar: string; size?: number; className?: string; style?: CSSProperties }) {
  const src = AVATAR_IMAGES[avatar] ?? AVATAR_IMAGES.av_cyrus;
  return <div className={`grid shrink-0 place-items-center overflow-hidden rounded-full ${className}`} style={{ width: size, height: size, background: "#21170f", boxShadow: "inset 0 0 0 1px rgba(255,230,190,.18)", ...style }}>
    {/* eslint-disable-next-line @next/next/no-img-element -- small static WebP assets with cache-busting query and custom sizing */}
    <img src={`/avatars/${src}?v=${ASSET_VERSION}`} alt="" draggable={false} className="h-full w-full rounded-full object-cover" />
  </div>;
}
// Inner (transparent) hole radius of each 512px frame artwork, measured from its alpha channel.
const FRAME_HOLE: Record<string, number> = {
  // Fitted inner-edge radius (85th percentile of a 2-degree radial alpha scan) / 0.95, matching native _frameHole so web and native render frames identically: wreath body on the portrait rim (no gap), outer diameter ~1.44-1.71x portrait.
  "02_arcane_purple.webp": 111, "03_celestial.webp": 101, "04_woodland.webp": 111, "05_royal_blue.webp": 105,
  "06_infernal.webp": 119, "07_laurel.webp": 122, "08_ice_crystal.webp": 113, "09_arcane_energy.webp": 111, "10_dragon.webp": 108,
  "12_blossom.webp": 123, "13_sword_banner.webp": 112, "14_mage_royal.webp": 112, "15_emerald.webp": 107, "16_champion.webp": 101,
  // Plain metal rings: same verified artwork as native (inner r=100, outer r=132 (thin band) on the 512 canvas). 105*0.95=99.75 lands the inner edge right on the portrait rim.
  "ring_bronze.webp": 105, "ring_silver.webp": 105, "ring_gold.webp": 105,
};
/** The portrait fills the complete avatar circle; every frame is rendered around its outer edge. */
const PORTRAIT_RATIO = 1;
export function AvatarFrame({ frame, size = 56, className = "", style }: { frame: string; size?: number; className?: string; style?: CSSProperties }) {
  const src = FRAME_IMAGES[frame];
  if (!src) return <div aria-hidden="true" className={`pointer-events-none absolute rounded-full border-[3px] border-[#d6b66e] ${className}`} style={{ width: size * 1.08, height: size * 1.08, left: "50%", top: "50%", transform: "translate(-50%,-50%)", ...style }} />;
  const hole = (FRAME_HOLE[src] ?? 98) * 0.95; // slight overlap so no gap shows between portrait and frame
  const w = (size * 512) / (2 * hole);
  // eslint-disable-next-line @next/next/no-img-element -- small static WebP assets with cache-busting query and custom sizing
  return <img aria-hidden="true" src={`/frames/${src}?v=${ASSET_VERSION}`} alt="" draggable={false} className={`pointer-events-none absolute max-w-none ${frame === "fr_weekly" || frame === "fr_champion" ? "vision-frame" : ""} ${className}`} style={{ width: w, height: w, left: "50%", top: "50%", transform: "translate(-50%,-50%)", filter: "drop-shadow(0 2px 5px #000b)", ...style }} />;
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

export function Modal({ children, onClose, title, wide, sheet }: { children: ReactNode; onClose?: () => void; title?: string; wide?: boolean; sheet?: boolean }) {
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
  // Portal to <body>: a modal opened from inside another modal must not be trapped in its scrolling panel.
  const node = (
    <div className={`${closing ? "modal-out" : "anim-fade"} fixed inset-0 z-50 grid place-items-center bg-black/70 p-4`} onClick={close}>
      <div className={`panel ${closing ? "modal-out-panel" : "anim-pop"} w-full ${sheet ? "modal-sheet" : "max-h-[88dvh] overflow-y-auto p-5"} ${wide ? "max-w-md" : "max-w-sm"}`} onClick={(e) => e.stopPropagation()}>
        <div className="mb-3 flex shrink-0 items-start justify-between gap-3">
          {title ? <h2 className="text-lg font-extrabold text-[var(--gold)]">{title}</h2> : <span />}
          {onClose && (
            <button type="button" onClick={close} aria-label="×" className="grid h-8 w-8 shrink-0 place-items-center rounded-full bg-white/10 text-base leading-none hover:bg-white/20">✕</button>
          )}
        </div>
        {children}
      </div>
    </div>
  );
  return typeof document === "undefined" ? node : createPortal(node, document.body);
}

export function BackButton({ onClick }: { onClick: () => void }) {
  const { t, rtl } = useI18n();
  return (
    <button onClick={() => { sfx.click(); onClick(); }} className="btn-back" aria-label={t("back")}>
      {/* fa (RTL): chevron points RIGHT, toward the top-right corner the button sits in; en: LEFT toward its corner. Explicit mirrored path (no transform flip). */}
      <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true">
        <path d={rtl ? "M9 4l8 8-8 8" : "M15 4l8 8-8 8"} fill="none" stroke="currentColor" strokeWidth="3.2" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </button>
  );
}

export function Screen({ title, onBack, right, children }: { title: string; onBack?: () => void; right?: ReactNode; children: ReactNode }) {
  const { t, rtl } = useI18n();
  return (
    <div className="anim-fade mx-auto flex h-dvh w-full max-w-lg flex-col">
      <header className="flex items-center gap-3 px-4 pb-2 pt-4">
        {onBack && (
          <BackButton onClick={onBack} />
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
