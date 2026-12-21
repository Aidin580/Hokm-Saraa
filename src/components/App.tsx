"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ApiError, APP_VERSION, CachedMe, api, cacheMe, getToken, loadSettings, readCachedMe, readPending, syncPending } from "@/lib/client";
import { I18nCtx, Lang, makeI18n } from "@/lib/i18n";
import { hideNativeSplash, initNativeChrome, onBackButton } from "@/lib/native";
import { setAudio } from "@/lib/audio";
import { setMusic } from "@/lib/music";
import { AppCtx, AppCtxT, Cfg, Me, Screen } from "./ctx";
import { ToastCtx } from "./ui";
import { SceneBg } from "./Scenes";
import { NoInternet, Onboarding, SPLASH_MIN_MS, Splash, UpdateRequired } from "./screens/Boot";
import { Home, OfflineSetup, OnlineSetup } from "./screens/Home";
import { OfflineMatch, OnlineMatch, ResultScreen } from "./screens/Match";
import { Lobby } from "./screens/Lobby";
import { Store } from "./screens/Store";
import { Friends, Leaderboard, Notifications, ProfileModal } from "./screens/Social";
import { Settings } from "./screens/Settings";

type Boot = "splash" | "noInternet" | "update" | "onboarding" | "ready";

const fromCache = (c: CachedMe): Me => ({
  id: 0, publicId: c.publicId, username: c.username, avatar: c.avatar, frame: c.frame, cardBack: c.cardBack, tableSkin: c.tableSkin, badges: [], coins: c.coins, xp: 0,
  level: c.level, levelProgress: { into: 0, need: 0 }, wins: 0, matches: 0, role: "player", lang: c.lang ?? "fa", notifPrefs: {}, activeMatchId: null, onlineBanUntil: null,
  restrictedUntil: null, linked: false, email: null, nameChange: { free: false, nextFreeAt: null, cost: 0 },
});

export default function App() {
  const [lang, setLangState] = useState<Lang>("fa");
  const [boot, setBootRaw] = useState<Boot>("splash");
  const t0 = useRef(0); // set on mount (keeps render pure)
  const setBoot = useCallback((b: Boot) => { const left = SPLASH_MIN_MS - (performance.now() - t0.current); if (left > 0) setTimeout(() => setBootRaw(b), left); else setBootRaw(b); }, []);
  const [status, setStatus] = useState("");
  const [me, setMe] = useState<Me | null>(null);
  const [cfg, setCfg] = useState<Cfg | null>(null);
  const [online, setOnline] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [unread, setUnread] = useState(0);
  const [screen, setScreen] = useState<Screen>({ name: "home" });
  const [profPid, setProfPid] = useState<number | null>(null);
  const [toasts, setToasts] = useState<{ id: number; msg: string; kind: string }[]>([]);
  const fails = useRef(0);
  const urls = useRef({ bazaar: "#", myket: "#" });

  const i18n = useMemo(() => makeI18n(lang, (l) => { setLangState(l); localStorage.setItem("hs_lang", l); }), [lang]);
  const { t } = i18n;
  useEffect(() => { document.documentElement.lang = lang; document.documentElement.dir = lang === "fa" ? "rtl" : "ltr"; }, [lang]);
  useEffect(() => { t0.current = performance.now(); }, []);
  // One-time hydration of persisted settings (browser-only storage, cannot be read during SSR).
  useEffect(() => {
    const l = localStorage.getItem("hs_lang");
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (l === "fa" || l === "en") setLangState(l);
    const s = loadSettings();
    setAudio(s.sfx, s.volume); setMusic(s.music, s.volume);
  }, []);

  const toast = useCallback((msg: string, kind: "ok" | "err" | "ad" = "ok") => {
    const id = Date.now() + Math.random();
    setToasts((x) => [...x.slice(-2), { id, msg, kind }]);
    setTimeout(() => setToasts((x) => x.filter((y) => y.id !== id)), kind === "ad" ? 4200 : 2800);
  }, []);

  const err = useCallback((e: unknown) => {
    if (e instanceof ApiError) {
      if (e.code === "network" || e.status === 0) return t("noInternetTitle");
      if (e.code === "online_restricted" && e.body.until) return t("restricted", { d: i18n.date(String(e.body.until)) });
      const m = t(e.code);
      return m === e.code ? t("errors") : m;
    }
    return t("errors");
  }, [t, i18n]);

  const refresh = useCallback(async () => {
    try {
      const r = await api<{ me: Me & { lang: string }; unread: number }>("/api/me");
      fails.current = 0;
      setMe(r.me);
      setUnread(r.unread);
      setOnline(true);
      cacheMe({ publicId: r.me.publicId, username: r.me.username, avatar: r.me.avatar, frame: r.me.frame, cardBack: r.me.cardBack, tableSkin: r.me.tableSkin, coins: r.me.coins, level: r.me.level, lang: r.me.lang });
    } catch (e) {
      if (e instanceof ApiError && e.status === 0) { if (++fails.current >= 2) setOnline(false); }
      else if (e instanceof ApiError && e.status === 401) { localStorage.removeItem("hs_token"); setBoot("onboarding"); }
    }
  }, [setBoot]);

  // ---- startup sequence ----
  useEffect(() => {
    let dead = false;
    (async () => {
      const minDelay = new Promise((r) => setTimeout(r, 1800));
      setStatus(t("connecting"));
      let conf: (Cfg & { updateRequired: boolean; maintenance: boolean }) | null = null;
      try { conf = await api("/api/config"); } catch { conf = null; }
      await minDelay;
      if (dead) return;
      const cached = readCachedMe();
      if (!conf) {
        if (cached) setMe(fromCache(cached));
        return setBoot("noInternet");
      }
      setCfg(conf);
      urls.current = conf.storeUrls;
      setStatus(t("checkingVersion"));
      if (conf.updateRequired) {
        if (cached) setMe(fromCache(cached));
        setBlocked(true);
        return setBoot("update");
      }
      setStatus(t("readyMsg"));
      if (!getToken()) return setBoot("onboarding");
      await refresh();
      const bal = readPending().length ? await syncPending() : null;
      if (bal !== null) await refresh();
      if (!dead) setBoot("ready");
    })();
    return () => { dead = true; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // ---- native app shell (Capacitor): status bar, splash handover, back button ----
  // All no-ops in the browser, so web and app share this code path.
  // Hide the native splash as soon as the in-app splash has painted
  // (first render already shows it): the native screen only covers
  // WebView cold-start, then the in-game loading screen with its
  // progress bar owns the full load sequence.
  useEffect(() => { void initNativeChrome(); void hideNativeSplash(); }, []);

  useEffect(() => {
    let cleanup: (() => void) | undefined;
    let dead = false;
    void onBackButton((confirmExit) => {
      if (profPid !== null) { setProfPid(null); return true; }
      if (boot !== "ready") return true; // splash / onboarding / update-required: swallow
      if (screen.name === "match" || screen.name === "offlineMatch") {
        toast(t("backInMatchHint"), "err");
        return true;
      }
      if (screen.name !== "home") { setScreen({ name: "home" }); return true; }
      if (confirmExit()) return false; // second press within 2s: exit the app
      toast(t("pressBackAgain"));
      return true;
    }).then((c) => { if (dead) c(); else cleanup = c; });
    return () => { dead = true; cleanup?.(); };
  }, [boot, screen, profPid, t, toast]);

  // presence heartbeat + reconnect detection
  useEffect(() => {
    if (boot !== "ready" || blocked) return;
    const id = setInterval(() => { refresh(); if (readPending().length) syncPending().then(() => refresh()); }, 20000);
    return () => clearInterval(id);
  }, [boot, blocked, refresh]);

  const go = useCallback((s: Screen) => setScreen(s), []);
  const ctx: AppCtxT = useMemo(() => ({
    me, cfg, online: online && !blocked, unread, refresh, go, profile: setProfPid, err,
    patchCoins: (b: number) => setMe((m) => { if (!m) return m; const x = { ...m, coins: b }; return x; }),
  }), [me, cfg, online, blocked, unread, refresh, go, err]);

  const enterOffline = () => { setOnline(false); setBoot("ready"); setScreen({ name: "home" }); };
  const canOffline = !!readCachedMe();

  let body: React.ReactNode;
  if (boot === "splash") body = <Splash status={status} />;
  else if (boot === "noInternet") body = <NoInternet canOffline={canOffline} onOffline={enterOffline} />;
  // eslint-disable-next-line react-hooks/refs -- urls is only written in effects/handlers; render just reads the latest value
  else if (boot === "update") body = <UpdateRequired urls={urls.current} canOffline={canOffline} onOffline={enterOffline} />;
  else if (boot === "onboarding") body = <Onboarding onDone={async () => { await refresh(); setBoot("ready"); }} />;
  else {
    switch (screen.name) {
      case "home": body = <Home />; break;
      case "online": body = <OnlineSetup />; break;
      case "lobby": body = <Lobby />; break;
      case "match": body = <OnlineMatch key={screen.id} id={screen.id} />; break;
      case "offlineSetup": body = <OfflineSetup />; break;
      case "offlineMatch": body = <OfflineMatch length={screen.length} level={screen.level} />; break;
      case "result": body = <ResultScreen result={screen.result} offline={screen.offline} you={screen.you} />; break;
      case "store": body = <Store />; break;
      case "friends": body = <Friends />; break;
      case "leaderboard": body = <Leaderboard />; break;
      case "settings": body = <Settings />; break;
      case "notifications": body = <Notifications />; break;
    }
  }
  void APP_VERSION;
  return (
    <I18nCtx.Provider value={i18n}>
      <ToastCtx.Provider value={toast}>
        <AppCtx.Provider value={ctx}>
          <div dir={i18n.rtl ? "rtl" : "ltr"}>
            {boot !== "splash" && !(boot === "ready" && ["match", "offlineMatch"].includes(screen.name)) && <SceneBg />}
            <div className="relative z-[1]">{body}</div>
            {profPid !== null && boot === "ready" && online && <ProfileModal pid={profPid} onClose={() => setProfPid(null)} />}
            <div className="pointer-events-none fixed inset-x-0 top-[92px] z-[100] flex flex-col items-center gap-2 px-3" aria-live="polite">
              {toasts.map((x) => (
                <div key={x.id} className={`anim-pop rounded-2xl px-4 py-2 text-sm font-bold shadow-xl ${x.kind === "err" ? "bg-[#7a1f1f] text-white" : x.kind === "ad" ? "bg-black/70 text-xs font-medium text-white/85 ring-1 ring-white/15" : "bg-[#1b5e3f] text-white ring-1 ring-[#5fe39b]/40"}`}>{x.msg}</div>
              ))}
            </div>
          </div>
        </AppCtx.Provider>
      </ToastCtx.Provider>
    </I18nCtx.Provider>
  );
}
