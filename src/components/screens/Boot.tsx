"use client";
import { useEffect, useRef, useState } from "react";
import { useI18n } from "@/lib/i18n";
import { ApiError, api, cacheMe, setToken } from "@/lib/client";
import { CATALOG, FREE_ITEMS } from "@/lib/catalog";
import { sfx } from "@/lib/audio";
import { Avatar, Spinner } from "../ui";
import { SuitIcon } from "../SuitIcon";
import { ArtImage } from "../Scenes";
import { useApp } from "../ctx";

export function Logo({ size = 120 }: { size?: number }) {
  return (
    <div className="relative grid place-items-center" style={{ width: size, height: size, animation: "logoIn .9s cubic-bezier(.2,.9,.3,1.1) both" }}>
      <div className="absolute inset-0 rotate-6 rounded-[26%] bg-gradient-to-br from-[#2f9a68] to-[#0e422b] shadow-[0_12px_30px_rgba(0,0,0,.55)] ring-2 ring-[var(--gold)]/70" />
      <div className="absolute inset-[7%] -rotate-3 rounded-[24%] bg-[#f6f0de] shadow-inner" />
      <div className="relative text-center leading-none" style={{ color: "#0f4c3a", filter: "drop-shadow(0 2px 0 rgba(0,0,0,.15))" }}><SuitIcon suit="S" size={size * 0.52} style={{ margin: "0 auto" }} /></div>
      <div className="absolute -top-[8%] start-[12%] rotate-[-14deg]" style={{ fontSize: size * 0.3, filter: "drop-shadow(0 3px 3px rgba(0,0,0,.5))" }}>👑</div>
    </div>
  );
}

export function Splash({ status }: { status: string }) {
  const { t } = useI18n();
  return (
    <div className="relative h-dvh overflow-hidden">
      <ArtImage className="absolute inset-0 h-full w-full" />
      <div className="absolute inset-0 bg-gradient-to-b from-black/55 via-transparent to-black/70" />
      <div className="relative z-10 flex h-full flex-col items-center justify-between px-6 pb-10 pt-[9dvh] text-center">
        <div className="flex flex-col items-center gap-3">
          <Logo size={104} />
          <div className="anim-up" style={{ animationDelay: ".3s" }}>
            <div className="text-5xl font-black tracking-wide text-[var(--gold)]" style={{ textShadow: "0 3px 0 #6b4a10, 0 8px 24px rgba(0,0,0,.7)" }}>{t("appName")}</div>
            <div className="mt-1 text-sm text-white/85">{t("tagline")}</div>
          </div>
        </div>
        <div className="w-full max-w-xs">
          <div className="h-3 w-full overflow-hidden rounded-full border border-[var(--gold)]/60 bg-black/50 p-[2px]"><div className="shine h-full w-full rounded-full" style={{ backgroundColor: "#c9a24a" }} /></div>
          <div className="mt-2 text-xs text-white/80" aria-live="polite">{status}</div>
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
  const [avatar, setAvatar] = useState("av_fox");
  const [state, setState] = useState<"idle" | "checking" | "ok" | string>("idle");
  const [busy, setBusy] = useState(false);
  const [login, setLogin] = useState(false);
  const [email, setEmail] = useState("");
  const [pw, setPw] = useState("");
  const [msg, setMsg] = useState("");
  const seq = useRef(0);

  useEffect(() => {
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
        <div className="flex items-center gap-3"><Logo size={52} /><div className="text-2xl font-black text-[var(--gold)]">{t("appName")}</div></div>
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
            <div className="flex justify-between gap-2">
              {free.map((a) => (
                <button key={a.id} onClick={() => { sfx.click(); setAvatar(a.id); }} className={`rounded-full p-1 transition ${avatar === a.id ? "scale-110 bg-[var(--gold)]/30 ring-2 ring-[var(--gold)]" : "opacity-70"}`}>
                  <Avatar avatar={a.id} frame="fr_basic" size={58} />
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
