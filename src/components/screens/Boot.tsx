"use client";
import { useEffect, useRef, useState } from "react";
import { useI18n } from "@/lib/i18n";
import { ApiError, api, cacheMe, setToken } from "@/lib/client";
import { CATALOG, FREE_ITEMS } from "@/lib/catalog";
import { sfx } from "@/lib/audio";
import { Avatar, Spinner } from "../ui";
import { SUIT_PATH } from "../SuitIcon";
import { ArtImage } from "../Scenes";
import { useApp } from "../ctx";

export function Logo({ size = 120 }: { size?: number }) {
  const star = "M60 14 L69 40 L96 31 L80 54 L106 60 L80 66 L96 89 L69 80 L60 106 L51 80 L24 89 L40 66 L14 60 L40 54 L24 31 L51 40 Z";
  return (
    <svg width={size} height={size} viewBox="0 0 120 120" style={{ animation: "logoIn .9s cubic-bezier(.2,.9,.3,1.1) both", filter: "drop-shadow(0 8px 16px rgba(0,0,0,.6))" }} aria-hidden="true">
      <defs>
        <linearGradient id="lgGold" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stopColor="#ffe9a8" /><stop offset=".5" stopColor="#e2a93d" /><stop offset="1" stopColor="#8a5a14" /></linearGradient>
        <radialGradient id="lgIn" cx=".5" cy=".4" r=".7"><stop offset="0" stopColor="#2b6f68" /><stop offset="1" stopColor="#0d2a2a" /></radialGradient>
      </defs>
      <circle cx="60" cy="60" r="58" fill="url(#lgGold)" />
      <circle cx="60" cy="60" r="52" fill="none" stroke="#5a3a0c" strokeWidth="1.5" strokeDasharray="2 5" />
      <circle cx="60" cy="60" r="47" fill="url(#lgIn)" stroke="#ffe9a8" strokeWidth="2" />
      <path d={star} fill="none" stroke="#e8c767" strokeWidth="1.2" opacity=".55" />
      <g transform="translate(36 38) scale(2)" fill="#fbf3dc"><path d={SUIT_PATH.S} /></g>
      <path d="M38 33 L44 18 L52 28 L60 12 L68 28 L76 18 L82 33 Z" fill="url(#lgGold)" stroke="#5a3a0c" strokeWidth="1.2" strokeLinejoin="round" />
      <circle cx="60" cy="12" r="2.6" fill="#d9534f" /><circle cx="44" cy="18" r="2" fill="#4fd1c5" /><circle cx="76" cy="18" r="2" fill="#4fd1c5" />
    </svg>
  );
}

export function GameLogo({ width = 280, className = "" }: { width?: number; className?: string }) {
  // eslint-disable-next-line @next/next/no-img-element
  return <img src="/art/logo.webp" alt="حکم سرا" width={width} height={Math.round(width * 0.674)} draggable={false} className={className} style={{ width, height: "auto", animation: "logoIn .9s cubic-bezier(.2,.9,.3,1.1) both", filter: "drop-shadow(0 8px 18px rgba(0,0,0,.65))" }} />;
}

export const SPLASH_MIN_MS = 5000;

export function Splash({ status }: { status: string }) {
  const { t } = useI18n();
  const [pct, setPct] = useState(0);
  const [tip, setTip] = useState(0);
  useEffect(() => {
    const t0 = performance.now();
    const id = setInterval(() => {
      const e = performance.now() - t0;
      setPct(Math.min(100, (e / SPLASH_MIN_MS) * 100));
      setTip(Math.min(2, Math.floor(e / (SPLASH_MIN_MS / 3))));
    }, 80);
    return () => clearInterval(id);
  }, []);
  const tips = [t("loadTip1"), t("loadTip2"), t("loadTip3")];
  return (
    <div className="relative h-dvh overflow-hidden">
      <ArtImage className="absolute inset-0 h-full w-full" />
      <div className="absolute inset-0 bg-gradient-to-b from-black/55 via-transparent to-black/75" />
      <div className="relative z-10 flex h-full flex-col items-center justify-between px-6 pb-12 pt-[8dvh] text-center">
        <div className="flex flex-col items-center gap-2">
          <GameLogo width={300} />
        </div>
        <div className="w-full max-w-xs">
          <div className="mb-2 text-sm font-bold text-[var(--gold)]" key={tip} style={{ animation: "fadeIn .5s both" }}>{status && pct >= 100 ? status : tips[tip]}</div>
          <div className="h-3.5 w-full overflow-hidden rounded-full border border-[var(--gold)]/70 bg-black/55 p-[2px]">
            <div className="h-full rounded-full" style={{ width: `${pct}%`, background: "linear-gradient(90deg,#b9812a,#f7d27c)", transition: "width .1s linear", boxShadow: "0 0 10px rgba(247,210,124,.7)" }} />
          </div>
          <div className="mt-1.5 text-xs text-white/60">{Math.floor(pct)}%</div>
        </div>
      </div>
    </div>
  );
}

export function NoInternet({ onOffline, canOffline }: { onOffline: () => void; canOffline: boolean }) {
  const { t } = useI18n();
  const [hint, setHint] = useState(false);
  return (
    <div className="grid h-dvh place-items-center p-6">
      <div className="panel anim-pop w-full max-w-sm p-6 text-center">
        <div className="mb-3 text-5xl">📡</div>
        <h2 className="text-xl font-extrabold">{t("noInternetTitle")}</h2>
        <p className="mt-2 text-sm text-white/70">{canOffline ? t("noInternetBody") : t("offlineNoAccount")}</p>
        <div className="mt-5 flex flex-col gap-3">
          <button className="btn btn-gold" disabled={!canOffline} onClick={onOffline}>{t("enterOffline")}</button>
          <button className="btn btn-ghost" onClick={() => { window.close(); setHint(true); }}>{t("exitGame")}</button>
          {hint && <div className="text-xs text-white/60">{t("exitHint")}</div>}
        </div>
      </div>
    </div>
  );
}

export function UpdateRequired({ urls, onOffline, canOffline }: { urls: { bazaar: string; myket: string }; onOffline: () => void; canOffline: boolean }) {
  const { t } = useI18n();
  return (
    <div className="grid h-dvh place-items-center p-6">
      <div className="panel anim-pop w-full max-w-sm p-6 text-center">
        <div className="mb-3 text-5xl">⬆️</div>
        <h2 className="text-xl font-extrabold">{t("updateTitle")}</h2>
        <p className="mt-2 text-sm text-white/70">{t("updateBody")}</p>
        <div className="mt-5 flex flex-col gap-3">
          <a className="btn btn-gold block" href={urls.bazaar} target="_blank" rel="noreferrer">{t("update")} — Bazaar</a>
          <a className="btn btn-green block" href={urls.myket} target="_blank" rel="noreferrer">{t("update")} — Myket</a>
          <button className="btn btn-ghost" disabled={!canOffline} onClick={onOffline}>{t("enterOffline")}</button>
        </div>
      </div>
    </div>
  );
}

export function Onboarding({ onDone }: { onDone: () => void }) {
  const { t, lang, setLang } = useI18n();
  const { err } = useApp();
  const [name, setName] = useState("");
  const [avatar, setAvatar] = useState("av_cyrus");
  const [state, setState] = useState<"idle" | "checking" | "ok" | string>("idle");
  const [busy, setBusy] = useState(false);
  const [login, setLogin] = useState(false);
  const [email, setEmail] = useState("");
  const [pw, setPw] = useState("");
  const [msg, setMsg] = useState("");
  const seq = useRef(0);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- reset of the debounced availability check
    if (name.trim().length < 3) { setState("idle"); return; }
    const my = ++seq.current;
    setState("checking");
    const id = setTimeout(async () => {
      try {
        const r = await api<{ available: boolean }>(`/api/auth/guest?name=${encodeURIComponent(name)}`);
        if (my === seq.current) setState(r.available ? "ok" : "name_taken");
      } catch (e) {
        if (my === seq.current) setState(e instanceof ApiError ? e.code : "idle");
      }
    }, 350);
    return () => clearTimeout(id);
  }, [name]);

  async function submit() {
    setBusy(true); setMsg("");
    try {
      const r = await api<{ token: string; me: { publicId: number; username: string; avatar: string; frame: string; cardBack: string; tableSkin: string; coins: number; level: number } }>("/api/auth/guest", { username: name, avatar, lang });
      setToken(r.token); cacheMe(r.me); sfx.coin(); onDone();
    } catch (e) { setMsg(err(e)); sfx.error(); }
    setBusy(false);
  }
  async function doLogin() {
    setBusy(true); setMsg("");
    try {
      const r = await api<{ token: string; me: { publicId: number; username: string; avatar: string; frame: string; cardBack: string; tableSkin: string; coins: number; level: number } }>("/api/auth/account", { action: "login", email, password: pw });
      setToken(r.token); cacheMe(r.me); onDone();
    } catch (e) { setMsg(err(e)); }
    setBusy(false);
  }
  const free = CATALOG.filter((i) => FREE_ITEMS.includes(i.id) && i.type === "avatar");
  const ok = state === "ok";
  return (
    <div className="mx-auto flex min-h-dvh max-w-md flex-col justify-center gap-5 p-5">
      <div className="flex items-center justify-between">
        <GameLogo width={120} />
        <button className="btn btn-ghost !py-1.5 text-sm" onClick={() => setLang(lang === "fa" ? "en" : "fa")}>{lang === "fa" ? "English" : "پارسی"}</button>
      </div>
      {!login ? (
        <div className="panel anim-up space-y-5 p-5">
          <div>
            <label className="mb-2 block text-sm font-bold text-white/80">{t("chooseName")}</label>
            <input value={name} onChange={(e) => setName(e.target.value)} maxLength={16} autoFocus className="w-full rounded-xl border border-[var(--line)] bg-black/30 px-4 py-3 text-lg outline-none focus:border-[var(--gold)]" placeholder={t("username")} />
            <div className="mt-1 h-5 text-xs" aria-live="polite">
              {state === "checking" && <span className="text-white/50">…</span>}
              {state === "ok" && <span className="text-[#7be0a8]">✓ {t("available")}</span>}
              {state !== "ok" && state !== "idle" && state !== "checking" && <span className="text-[#ff8f86]">{t(state)}</span>}
            </div>
          </div>
          <div>
            <label className="mb-2 block text-sm font-bold text-white/80">{t("chooseAvatar")}</label>
            <div className="grid grid-cols-2 gap-3">
              {free.map((a) => (
                <button key={a.id} type="button" aria-pressed={avatar === a.id} onClick={() => { sfx.click(); setAvatar(a.id); }} className={`relative flex flex-col items-center gap-2 rounded-2xl border-2 py-3 transition ${avatar === a.id ? "border-[var(--gold)] bg-[#5a341d]/70 shadow-[0_4px_0_#160b05]" : "border-[#b8893f]/25 bg-black/25 opacity-70"}`}>
                  <Avatar avatar={a.id} frame="fr_basic" size={84} />
                  <span className="text-sm font-bold">{lang === "fa" ? a.fa : a.en}</span>
                  {avatar === a.id && <span aria-hidden="true" className="absolute end-2 top-2 grid h-6 w-6 place-items-center rounded-full bg-[var(--gold)] text-xs font-black text-[#2a1d00]">✓</span>}
                </button>
              ))}
            </div>
          </div>
          <p className="text-xs leading-5 text-white/55">{t("guestNote")}</p>
          {msg && <div className="text-sm text-[#ff8f86]">{msg}</div>}
          <button disabled={!ok || busy} onClick={submit} className="btn btn-gold w-full text-lg">{busy ? <Spinner /> : t("start")}</button>
          <button className="w-full text-sm text-white/60 underline" onClick={() => setLogin(true)}>{t("loginExisting")}</button>
        </div>
      ) : (
        <div className="panel anim-up space-y-3 p-5">
          <input value={email} onChange={(e) => setEmail(e.target.value)} dir="ltr" placeholder={t("email")} className="w-full rounded-xl border border-[var(--line)] bg-black/30 px-4 py-3 outline-none focus:border-[var(--gold)]" />
          <input value={pw} onChange={(e) => setPw(e.target.value)} dir="ltr" type="password" placeholder={t("password")} className="w-full rounded-xl border border-[var(--line)] bg-black/30 px-4 py-3 outline-none focus:border-[var(--gold)]" />
          {msg && <div className="text-sm text-[#ff8f86]">{msg}</div>}
          <button disabled={busy} onClick={doLogin} className="btn btn-gold w-full">{t("login")}</button>
          <button className="w-full text-sm text-white/60 underline" onClick={() => setLogin(false)}>{t("back")}</button>
        </div>
      )}
    </div>
  );
}
