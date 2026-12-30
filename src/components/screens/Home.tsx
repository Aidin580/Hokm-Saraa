"use client";
import { useEffect, useRef, useState } from "react";
import { useI18n } from "@/lib/i18n";
import { ITEM_MAP } from "@/lib/catalog";
import { ApiError, api, newId, readPending, writePending } from "@/lib/client";
import { sfx } from "@/lib/audio";
import { Avatar, AdBanner, Coin, ItemPreview, Modal, Screen, Segmented, useToast } from "../ui";
import { useApp } from "../ctx";
import { GameLogo } from "./Boot";

function RulesModal({ onClose }: { onClose: () => void }) {
  const { t } = useI18n();
  return (
    <Modal onClose={onClose} title={t("rulesTitle")} wide>
      <div className="space-y-2.5 text-sm leading-7 text-white/85">
        {t("rulesBody").split("\n").map((l, i) => <p key={i}>{l}</p>)}
      </div>
    </Modal>
  );
}

export function RewardedAd({ placement, className = "", compact = false }: { placement: "home" | "result" | "lowcoins"; className?: string; compact?: boolean }) {
  const { t } = useI18n();
  const { cfg, refresh, err, online } = useApp();
  const toast = useToast();
  const [phase, setPhase] = useState<"idle" | "playing" | "wait">("idle");
  const [left, setLeft] = useState(0);
  const reward = cfg?.adReward ?? 150;

  async function start() {
    if (!online) return toast(t("adUnavailable"), "err");
    try {
      const s = await api<{ nonce: string; mode: string; minSeconds: number }>("/api/ads", { action: "start", placement });
      if (s.mode !== "sandbox") {
        toast(t("adUnavailable"), "ad");
        return;
      }
      setPhase("playing");
      setLeft(s.minSeconds + 1);
      let sec = s.minSeconds + 1;
      const id = setInterval(async () => {
        sec -= 1;
        setLeft(sec);
        if (sec <= 0) {
          clearInterval(id);
          try {
            await api("/api/ads", { action: "complete", nonce: s.nonce });
            sfx.coin();
            toast(t("adDone", { n: reward }), "ok");
            await refresh();
          } catch (e) {
            toast(err(e), "err");
          }
          setPhase("idle");
        }
      }, 1000);
    } catch (e) {
      toast(err(e), "err");
    }
  }

  return (
    <>
      {compact ? (
        <button onClick={start} disabled={phase !== "idle"} aria-label={t("watchAd", { n: reward })} title={t("watchAd", { n: reward })} className={`btn btn-ghost grid h-11 w-11 place-items-center !min-h-0 !rounded-full !p-0 text-xl ${className}`}>
          🎬
        </button>
      ) : (
        <button onClick={start} disabled={phase !== "idle"} className={`btn ${className.includes("btn-gold") ? "" : "btn-ghost"} flex items-center justify-center gap-2 ${className}`}>
          <span>🎬</span> {t("watchAd", { n: reward })} <Coin size={16} />
        </button>
      )}
      {phase === "playing" && (
        <div className="fixed inset-0 z-[60] grid place-items-center bg-black/90 anim-fade">
          <div className="text-center">
            <div className="mb-4 text-6xl" style={{ animation: "floaty 1.6s infinite" }}>📺</div>
            <div className="text-lg font-bold">{t("adLoading", { s: left })}</div>
            <div className="mt-2 text-xs text-white/50">Sandbox ad (no ad network connected)</div>
          </div>
        </div>
      )}
    </>
  );
}

export function DailyModal({ onClose }: { onClose: () => void }) {
  const { t, n } = useI18n();
  const { cfg, refresh, err } = useApp();
  const toast = useToast();
  const [st, setSt] = useState<{ stage: number; available: boolean; rewards: { coins: number; item?: string }[] } | null>(null);
  const [busy, setBusy] = useState(false);

  const closeRef = useRef(onClose);
  useEffect(() => { closeRef.current = onClose; });
  useEffect(() => {
    api("/api/daily").then(setSt).catch(() => closeRef.current());
  }, []);

  async function claim() {
    setBusy(true);
    try {
      await api("/api/daily", {});
      sfx.coin();
      toast(t("claimed"), "ok");
      await refresh();
      setSt(await api("/api/daily"));
      setTimeout(() => closeRef.current(), 900); // reward claimed: remove the modal completely
    } catch (e) {
      toast(err(e), "err");
    }
    setBusy(false);
  }

  const rewards = st?.rewards ?? cfg?.daily ?? [];

  return (
    <Modal onClose={onClose} title={t("dailyTitle")} wide>
      <div className="grid grid-cols-4 gap-2">
        {rewards.map((r, i) => {
          const done = st ? i < st.stage || (!st.available && i === st.stage - 1) : false;
          const cur = st && st.available && i === st.stage;
          return (
            <div key={i} className={`relative rounded-2xl p-2 text-center ${i === 6 ? "col-span-2" : ""} ${cur ? "bg-[var(--gold)]/25 ring-2 ring-[var(--gold)] turnring" : "bg-black/30"} ${done ? "opacity-55" : ""}`}>
              <div className="text-[11px] text-white/70">{t("dailyDay", { n: i + 1 })}</div>
              <div className="my-1 grid h-9 place-items-center">{r.item ? <ItemPreview item={ITEM_MAP[r.item]} size={34} /> : <span className="text-2xl">🪙</span>}</div>
              <div className="text-sm font-black text-[var(--gold)]">{n(r.coins)}</div>
              {r.item && <div className="text-[10px] text-[#c4b5fd]">{t("dayItem")}</div>}
              {done && <div className="absolute end-1 top-1 text-[#7be0a8]">✓</div>}
            </div>
          );
        })}
      </div>
      <button className="btn btn-gold mt-4 w-full" disabled={!st?.available || busy} onClick={claim}>
        {st?.available === false ? t("claimed") : t("claim")}
      </button>
    </Modal>
  );
}

function PlayLabel({ title, sub }: { title: string; sub: string }) {
  return (
    <span className="relative flex flex-col items-center gap-1.5">
      <span className="flex items-center gap-2.5">
        <i className="h-px w-4 bg-[var(--gold)]/60" />
        <i className="h-1.5 w-1.5 rotate-45 bg-[var(--gold)]" />
        <span className="play-title">{title}</span>
        <i className="h-1.5 w-1.5 rotate-45 bg-[var(--gold)]" />
        <i className="h-px w-4 bg-[var(--gold)]/60" />
      </span>
      <span className="text-[11px] font-medium tracking-wide text-[#ffe9b8]/75">{sub}</span>
    </span>
  );
}

export function Home() {
  const { t, n, lang } = useI18n();
  const { me, cfg, go, unread, online, profile } = useApp();

  const [daily, setDaily] = useState(false);
  const [rules, setRules] = useState(false);
  const [dailyAvail, setDailyAvail] = useState(false);
  const [onlineCount, setOnlineCount] = useState<number | null>(null);

  // دریافت تعداد بازیکنان آنلاین
  useEffect(() => {
    if (!online) return;

    let active = true;

    const fetchOnlineCount = async () => {
      try {
        const result = await api<{ count: number }>("/api/online-count");
        if (active) setOnlineCount(result.count);
      } catch {
        // در صورت خطا، مقدار قبلی حفظ می‌شود.
      }
    };

    fetchOnlineCount();

    const interval = setInterval(fetchOnlineCount, 15000);

    return () => {
      active = false;
      clearInterval(interval);
    };
  }, [online]);

  // بررسی جایزه روزانه
  useEffect(() => {
    if (!online) return;

    api<{ available: boolean }>("/api/daily")
      .then((d) => {
        setDailyAvail(d.available);
        if (d.available && !sessionStorage.getItem("hs_daily_shown")) {
          sessionStorage.setItem("hs_daily_shown", "1");
          setDaily(true);
        }
      })
      .catch(() => {});
  }, [online]);

  if (!me) return null;

  const pct = me.levelProgress.need
    ? Math.min(100, (me.levelProgress.into / me.levelProgress.need) * 100)
    : 100;

  const ann = cfg?.announcements?.[0];

  return (
    <div className="anim-fade mx-auto flex h-dvh w-full max-w-lg flex-col p-4">
      <header className="grid grid-cols-[104px_1fr] items-start gap-x-4 gap-y-3">
        <button onClick={() => profile(me.publicId)} aria-label={me.username} className="mt-2 block justify-self-center rounded-full">
          <Avatar avatar={me.avatar} frame={me.frame} size={88} />
        </button>

        <div className="min-w-0 space-y-1.5 self-center">
          <div className="flex items-center gap-2">
            <button onClick={() => profile(me.publicId)} className="min-w-0 flex-1 truncate text-start text-sm font-extrabold">{me.username}</button>
            <div className="chip flex shrink-0 items-center gap-1.5 !py-1 text-sm font-black text-[var(--gold)]">
              <Coin size={18} />{n(me.coins)}
            </div>
          </div>

          {online && onlineCount !== null && (
            <div className="flex items-center gap-1.5 text-[11px] font-medium text-white/55">
              <span className="h-1.5 w-1.5 rounded-full bg-green-400 shadow-[0_0_6px_#4ade80]" />
              {lang === "fa"
                ? `${n(onlineCount)} بازیکن آنلاین`
                : `${onlineCount.toLocaleString("en-US")} players online`}
            </div>
          )}

          <div className="flex items-center gap-2">
            <span className="chip !py-0 font-bold text-[var(--gold)]">
              {t("level")} {n(me.level)}
            </span>
            <div className="h-2 w-28 overflow-hidden rounded-full bg-white/20 ring-1 ring-inset ring-white/25">
              <div
                className="h-full rounded-full bg-gradient-to-r from-[#e8c767] to-[#f3d77c]"
                style={{ width: `${pct}%`, transition: "width .6s" }}
              />
            </div>
          </div>
        </div>

        <div className="flex flex-col items-center gap-2 justify-self-center">
          <button className="btn btn-ghost relative grid h-11 w-11 place-items-center !min-h-0 !rounded-full !p-0 text-xl" disabled={!online} onClick={() => setDaily(true)} aria-label={t("dailyTitle")} title={t("dailyTitle")}>
            🎁
            {dailyAvail && <span className="absolute -end-0.5 -top-0.5 h-3 w-3 animate-ping rounded-full bg-[#e5484d]" />}
          </button>
          <RewardedAd placement="home" compact />
        </div>

        <div className="flex flex-col items-center gap-2 justify-self-end">
          <button className="btn btn-ghost relative grid h-11 w-11 place-items-center !min-h-0 !rounded-full !p-0 text-xl" onClick={() => go({ name: "notifications" })} aria-label={t("notifications")} title={t("notifications")}>
            🔔
            {unread > 0 && (
              <span className="absolute -end-1 -top-1 grid h-5 min-w-5 place-items-center rounded-full bg-[#e5484d] px-1 text-[10px] font-black">
                {n(unread)}
              </span>
            )}
          </button>
          <button className="btn btn-ghost grid h-11 w-11 place-items-center !min-h-0 !rounded-full !p-0 text-xl" onClick={() => go({ name: "settings" })} aria-label={t("settings")} title={t("settings")}>
            ⚙️
          </button>
        </div>
      </header>

      <main className="flex flex-1 flex-col items-center justify-start gap-4 -mt-3">
        <div style={{ animation: "floaty 4s ease-in-out infinite" }}>
          <GameLogo width={270} />
        </div>

        {me.activeMatchId && (
          <button onClick={() => go({ name: "match", id: me.activeMatchId! })} className="panel anim-pop flex w-full items-center justify-between gap-3 border-[var(--gold)] px-4 py-3 text-start turnring">
            <span className="flex items-center gap-2 text-sm font-bold">
              <span className="h-2.5 w-2.5 animate-pulse rounded-full bg-[#5fe39b]" />
              {t("activeMatch")}
            </span>
            <span className="btn btn-gold !px-4 !py-1.5 text-sm">{t("rejoin")}</span>
          </button>
        )}

        <div className="grid w-[258px] max-w-full gap-3.5">
          <button className="btn btn-play btn-play-online" disabled={!online} onClick={() => { sfx.click(); go({ name: "online" }); }}>
            <PlayLabel title={t("playOnline")} sub={t("playOnlineSub")} />
          </button>
          <button className="btn btn-play btn-play-offline" onClick={() => { sfx.click(); go({ name: "offlineSetup" }); }}>
            <PlayLabel title={t("playOffline")} sub={t("playOfflineSub")} />
          </button>
        </div>

        {ann && (
          <div className="w-full rounded-2xl bg-black/30 px-4 py-2 text-xs text-white/80">
            <b className="text-[var(--gold)]">{lang === "fa" ? ann.titleFa : ann.titleEn}</b> — {lang === "fa" ? ann.bodyFa : ann.bodyEn}
          </div>
        )}
      </main>

      <nav className="grid grid-cols-3 gap-2 pb-1">
        {([["store", "🛍️", "store"], ["friends", "👥", "friends"], ["leaderboard", "🏆", "leaderboard"]] as const).map(([k, ic, l]) => (
          <button key={k} className="tab-btn" disabled={!online} onClick={() => { sfx.click(); go({ name: k }); }}>
            <span className="tab-ico">{ic}</span>
            <span className="tab-label">{t(l)}</span>
          </button>
        ))}
      </nav>

      <AdBanner placement="home" />

      <button
        type="button"
        onClick={() => { sfx.click(); setRules(true); }}
        aria-label={t("rules")}
        title={t("rules")}
        className="fixed bottom-28 end-4 z-20 grid h-10 w-10 place-items-center rounded-full border-2 border-[var(--gold)] bg-black/60 text-base font-black text-[var(--gold)]"
      >
        ?
      </button>
      {rules && <RulesModal onClose={() => setRules(false)} />}

      {daily && (
        <DailyModal onClose={() => {
          setDaily(false);
          api<{ available: boolean }>("/api/daily")
            .then((d) => setDailyAvail(d.available))
            .catch(() => {});
        }} />
      )}
    </div>
  );
}

export function OnlineSetup() {
  const { t, n, date } = useI18n();
  const { me, cfg, go, err, refresh } = useApp();
  const toast = useToast();
  const [idx, setIdx] = useState(0);
  const [busy, setBusy] = useState(false);

  if (!me || !cfg) return null;

  const leagues = [
    { len: 3 as const, nameKey: "league_3", img: "/art/league_ghahvechi.webp", defFee: 100, defReward: 150, defXp: 50 },
    { len: 5 as const, nameKey: "league_5", img: "/art/league_louti.webp", defFee: 200, defReward: 350, defXp: 90 },
    { len: 7 as const, nameKey: "league_7", img: "/art/league_pahlevoon.webp", defFee: 300, defReward: 550, defXp: 130 },
  ];

  const lg = leagues[idx];
  const fee = cfg.entryFee[String(lg.len)] ?? lg.defFee;
  const reward = cfg.winReward?.[String(lg.len)] ?? lg.defReward;
  const xp = cfg.xpWin?.[String(lg.len)] ?? lg.defXp;
  const restricted = me.onlineBanUntil || me.restrictedUntil;
  const can = me.coins >= fee && !restricted;

  async function join(action: "quick" | "create", length: 3 | 5 | 7) {
    setBusy(true);
    try {
      const r = await api<{ matchId?: number | null }>("/api/lobby", { action, length });
      await refresh();
      go(r.matchId ? { name: "match", id: r.matchId } : { name: "lobby" });
    } catch (e) {
      if (e instanceof ApiError && e.code === "in_lobby") go({ name: "lobby" });
      else if (e instanceof ApiError && e.code === "in_match") go({ name: "match", id: e.body.matchId as number });
      else toast(err(e), "err");
      sfx.error();
    }
    setBusy(false);
  }

  function step(delta: number) {
    const next = Math.max(0, Math.min(leagues.length - 1, idx + delta));
    if (next !== idx) {
      sfx.tap();
      setIdx(next);
    }
  }

  return (
    <Screen title={t("onlineTables")} onBack={() => go({ name: "home" })} right={<div className="chip flex items-center gap-1 font-bold text-[var(--gold)]"><Coin />{n(me.coins)}</div>}>
      {restricted && <div className="mb-3 rounded-xl bg-[#5b1d1d] px-3 py-2 text-sm">⛔ {t("restricted", { d: date(restricted) })}</div>}

      {/* Floating coffeehouse league card carousel */}
      <div className="relative flex items-center justify-center py-2">
        {idx > 0 && (
          <button
            type="button"
            aria-label="Previous league"
            onClick={() => step(-1)}
            className="absolute start-0 z-10 flex h-10 w-10 items-center justify-center rounded-full border border-[var(--gold)]/60 bg-[#21120a]/80 text-xl font-bold text-[var(--gold)] shadow-lg"
          >
            ‹
          </button>
        )}

        <div className="relative w-[248px] max-w-[74vw] aspect-[640/1000] select-none drop-shadow-[0_12px_26px_rgba(212,155,56,0.35)]">
          <img src={lg.img} alt={t(lg.nameKey)} className="h-full w-full object-contain" />
          {/* Top wooden plaque: League title */}
          <div className="absolute inset-x-[14%] top-[4%] flex h-[7.8%] items-center justify-center">
            <span className="text-lg font-black text-[#fde68a] drop-shadow-[0_2px_4px_rgba(0,0,0,0.9)]">
              {t(lg.nameKey)}
            </span>
          </div>
          {/* Bottom damask panel: Win target + Rewards */}
          <div className="absolute inset-x-[9.5%] top-[74.5%] flex h-[20.5%] flex-col items-center justify-center gap-2">
            <span className="rounded-full border border-[var(--gold)]/50 bg-black/45 px-3 py-0.5 text-xs font-bold text-[#fdf3d0]">
              {t("winTarget", { n: lg.len })}
            </span>
            <div className="flex w-full items-center justify-evenly">
              <span className="flex items-center gap-1 rounded-lg border border-white/10 bg-black/40 px-2.5 py-1 text-xs font-extrabold text-[#facc15]">
                <Coin />+{n(reward)}
              </span>
              <span className="flex items-center gap-1 rounded-lg border border-white/10 bg-black/40 px-2.5 py-1 text-xs font-extrabold text-[#fde68a]">
                ★ +{n(xp)} XP
              </span>
            </div>
          </div>
        </div>

        {idx < leagues.length - 1 && (
          <button
            type="button"
            aria-label="Next league"
            onClick={() => step(1)}
            className="absolute end-0 z-10 flex h-10 w-10 items-center justify-center rounded-full border border-[var(--gold)]/60 bg-[#21120a]/80 text-xl font-bold text-[var(--gold)] shadow-lg"
          >
            ›
          </button>
        )}
      </div>

      {/* Dot indicators */}
      <div className="mt-1 flex items-center justify-center gap-2">
        {leagues.map((item, i) => (
          <button
            key={item.len}
            type="button"
            onClick={() => { sfx.tap(); setIdx(i); }}
            className={`h-2 rounded-full transition-all ${i === idx ? "w-6 bg-[var(--gold)]" : "w-2 bg-white/35"}`}
          />
        ))}
      </div>

      {/* Primary & Secondary CTAs */}
      <div className="mt-4 space-y-2.5 px-3">
        <button
          disabled={!can || busy}
          className="btn btn-gold flex w-full items-center justify-center gap-1.5 py-3.5 text-base font-extrabold"
          onClick={() => join("quick", lg.len)}
        >
          <span>{can ? t("startWithFee", { n: fee }) : t("insufficient")}</span>
          {can && <Coin />}
        </button>
        <button
          disabled={!can || busy}
          className="btn btn-ghost flex w-full items-center justify-center gap-2 py-2.5 text-sm"
          onClick={() => join("create", lg.len)}
        >
          <span>👥</span>
          <span>{t("playWithFriends")}</span>
        </button>
      </div>

      {me.coins < fee && (
        <div className="anim-pop mt-4 space-y-2 rounded-2xl border border-[var(--gold)]/40 bg-black/25 p-3 text-center">
          <p className="text-xs text-white/75">{t("lowCoinsHint", { n: cfg.adReward })}</p>
          <RewardedAd placement="lowcoins" className="w-full !text-sm btn-gold" />
        </div>
      )}

      <p className="mt-4 text-center text-xs text-white/50">{t("fillAI")}</p>
    </Screen>
  );
}

export function OfflineSetup() {
  const { t, n } = useI18n();
  const { me, go } = useApp();
  const [len, setLen] = useState<3 | 5 | 7>(3);
  const [level, setLevel] = useState<"easy" | "medium" | "hard">("medium");
  const [busy, setBusy] = useState(false);

  if (!me) return null;

  function start() {
    if (busy) return;
    setBusy(true);
    sfx.tap();
    go({ name: "offlineMatch", length: len, level });
  }

  return (
    <Screen title={t("offlineMode")} onBack={() => go({ name: "home" })} right={<div className="chip flex items-center gap-1 font-bold text-[var(--gold)]"><Coin />{n(me.coins)}</div>}>
      <div className="panel anim-up space-y-5 p-5">
        <p className="text-sm text-white/70">{t("offlineSub", { fee: 0 })}</p>

        <div>
          <div className="mb-2 text-sm font-bold">{t("matchLength")}</div>
          <Segmented value={len} onChange={setLen} options={[3, 5, 7].map((l) => ({ v: l as 3 | 5 | 7, label: t("hands", { n: l }) }))} />
        </div>

        <div>
          <div className="mb-2 text-sm font-bold">{t("difficulty")}</div>
          <Segmented value={level} onChange={setLevel} options={[{ v: "easy", label: t("easy") }, { v: "medium", label: t("medium") }, { v: "hard", label: t("hard") }]} />
        </div>

        <button className="btn btn-green w-full py-4 text-lg" disabled={busy} onClick={start}>
          {t("startFree")}
        </button>
      </div>
    </Screen>
  );
}