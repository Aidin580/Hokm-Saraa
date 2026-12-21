"use client";
import { useState } from "react";
import { useI18n } from "@/lib/i18n";
import { APP_VERSION, api, loadSettings, saveSettings, setToken } from "@/lib/client";
import { setAudio, sfx } from "@/lib/audio";
import { setMusic } from "@/lib/music";
import { Screen, Segmented, useToast } from "../ui";
import { useApp } from "../ctx";
import { CopyId } from "./Social";

const CATS = ["friend_request", "friend_online", "invite", "result", "leaderboard", "announcement"];

function Toggle({ on, onChange }: { on: boolean; onChange: (v: boolean) => void }) {
  return (
    <button role="switch" aria-checked={on} onClick={() => { sfx.click(); onChange(!on); }} className={`relative h-7 w-12 rounded-full transition ${on ? "bg-[#2f9a68]" : "bg-white/20"}`}>
      <span className="absolute top-0.5 h-6 w-6 rounded-full bg-white shadow transition-all" style={{ insetInlineStart: on ? 22 : 2 }} />
    </button>
  );
}

export function Settings() {
  const { t, lang, setLang, date, n } = useI18n();
  const { me, go, refresh, err, online } = useApp();
  const toast = useToast();
  const [s, setS] = useState(loadSettings);
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [pw, setPw] = useState("");
  if (!me) return null;
  const upd = (p: Partial<typeof s>) => { const x = { ...s, ...p }; setS(x); saveSettings(x); setAudio(x.sfx, x.volume); setMusic(x.music, x.volume); };
  const inp = "w-full rounded-xl border border-[var(--line)] bg-black/30 px-3 py-2.5 text-sm outline-none focus:border-[var(--gold)]";
  return (
    <Screen title={t("settings")} onBack={() => go({ name: "home" })}>
      <div className="space-y-4">
        <section className="panel space-y-3 p-4">
          <div className="text-sm font-bold text-[var(--gold)]">{t("language")}</div>
          <Segmented value={lang} onChange={(l) => { setLang(l); if (online) api("/api/me", { lang: l }, "PATCH").catch(() => {}); }} options={[{ v: "fa", label: "پارسی" }, { v: "en", label: "English" }]} />
        </section>
        <section className="panel space-y-3 p-4">
          <div className="flex items-center justify-between"><span className="text-sm font-bold">{t("sound")}</span><Toggle on={s.sfx} onChange={(v) => upd({ sfx: v })} /></div>
          <div className="flex items-center justify-between"><span className="text-sm font-bold">{t("music")}</span><Toggle on={s.music} onChange={(v) => upd({ music: v })} /></div>
          <div><div className="mb-1 text-xs text-white/60">{t("volume")}</div><input type="range" min={0} max={1} step={0.05} value={s.volume} onChange={(e) => upd({ volume: Number(e.target.value) })} onPointerUp={() => sfx.play()} className="w-full accent-[#e8c767]" /></div>
        </section>
        {online && (
          <>
            <section className="panel space-y-2 p-4">
              <div className="mb-1 text-sm font-bold text-[var(--gold)]">{t("notifPrefs")}</div>
              {CATS.map((c) => (
                <div key={c} className="flex items-center justify-between py-1"><span className="text-sm">{t(`cat_${c}`)}</span>
                  <Toggle on={me.notifPrefs[c] !== false} onChange={(v) => api("/api/me", { notifPrefs: { [c]: v } }, "PATCH").then(refresh).catch((e) => toast(err(e), "err"))} /></div>
              ))}
            </section>
            <section className="panel space-y-3 p-4">
              <div className="text-sm font-bold text-[var(--gold)]">{t("account")}</div>
              <CopyId id={me.publicId} />
              <div className="text-xs text-white/60">{me.nameChange.free ? `✓ ${t("freeChange")}` : `${t("paidChange", { n: me.nameChange.cost })}${me.nameChange.nextFreeAt ? ` · ${t("nextFree", { d: date(me.nameChange.nextFreeAt) })}` : ""}`}</div>
              <div className="flex gap-2"><input className={inp} value={name} onChange={(e) => setName(e.target.value)} maxLength={16} placeholder={me.username} />
                <button className="btn btn-gold !px-4 text-sm" disabled={name.trim().length < 3} onClick={() => api("/api/me/username", { name }).then(() => { setName(""); toast(t("save"), "ok"); refresh(); }).catch((e) => toast(err(e), "err"))}>{t("changeName")}</button></div>
              {me.linked ? <div className="text-sm text-[#7be0a8]">✓ {t("linked")} ({me.email})</div> : (
                <div className="space-y-2 border-t border-white/10 pt-3"><div className="text-sm font-bold">{t("linkAccount")}</div><p className="text-xs text-white/55">{t("logoutNote")}</p>
                  <input className={inp} dir="ltr" value={email} onChange={(e) => setEmail(e.target.value)} placeholder={t("email")} />
                  <input className={inp} dir="ltr" type="password" value={pw} onChange={(e) => setPw(e.target.value)} placeholder={t("password")} />
                  <button className="btn btn-green w-full text-sm" onClick={() => api("/api/auth/account", { action: "link", email, password: pw }).then(() => { toast(t("linked"), "ok"); refresh(); }).catch((e) => toast(err(e), "err"))}>{t("linkAccount")}</button></div>
              )}
              <button className="btn btn-ghost w-full text-sm" onClick={async () => { await api("/api/auth/account", { action: "logout" }).catch(() => {}); setToken(null); localStorage.removeItem("hs_me"); location.reload(); }}>{t("logout")}</button>
            </section>
          </>
        )}
        <div className="text-center text-xs text-white/40">{t("version")} {APP_VERSION} · {n(me.level)}</div>
      </div>
    </Screen>
  );
}
