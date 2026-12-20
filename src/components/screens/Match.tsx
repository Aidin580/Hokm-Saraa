
"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Card, Suit, cid } from "@/lib/hokm/engine";
import { ITEM_MAP } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n";
import { ApiError, api } from "@/lib/client";
import { MatchResult, useOfflineMatch } from "@/lib/offlineGame";
import { sfx } from "@/lib/audio";
import Table, { GameView, SeatInfo, TableModel } from "../Table";
import { Avatar, Coin, Modal, Spinner, useToast } from "../ui";
import { useApp } from "../ctx";
import { RewardedAd } from "./Home";

const feltOf = (id: string): [string, string] =>
  (ITEM_MAP[id]?.data.felt as [string, string]) ?? ["#1c7a52", "#0d4a30"];

function LeaveConfirm({
  online,
  onStay,
  onLeave,
}: {
  online: boolean;
  onStay: () => void;
  onLeave: () => void;
}) {
  const { t } = useI18n();

  return (
    <Modal title={t("leaveTitle")}>
      <p className="text-sm leading-6 text-white/80">
        {online ? t("leaveBodyOnline") : t("leaveBodyOffline")}
      </p>

      <div className="mt-5 grid grid-cols-2 gap-3">
        <button className="btn btn-gold" onClick={onStay}>
          {t("continuePlaying")}
        </button>

        <button className="btn btn-red" onClick={onLeave}>
          {t("leave")}
        </button>
      </div>
    </Modal>
  );
}

interface OnlineView {
  id: number;
  status: string;
  length: number;
  entryFee: number;
  you: number;
  serverNow: number;
  turnStart: number;
  deadline: number | null;
  game: GameView;
  seats: SeatInfo[];
  chat: { id: number; seat: number; code: string }[];
  result: MatchResult | null;
  canResume: boolean;
}

export function OnlineMatch({ id }: { id: number }) {
  const { me, go, profile, refresh, err } = useApp();
  const toast = useToast();

  const [v, setV] = useState<OnlineView | null>(null);
  const [skew, setSkew] = useState(0);
  const [leave, setLeave] = useState(false);
  const [now, setNow] = useState(0);

  const alive = useRef(true);
  const finishing = useRef(false);
  const fetching = useRef(false);
  const finishTimeout = useRef<ReturnType<typeof setTimeout> | null>(null);

  const fetchView = useCallback(async () => {
    if (fetching.current) return;

    fetching.current = true;

    try {
      const t0 = Date.now();
      const r = await api<OnlineView>(`/api/match/${id}`);
      const t1 = Date.now();

      if (!alive.current) return;

      setSkew(r.serverNow - (t0 + t1) / 2);
      setV(r);

      if (r.result && !finishing.current) {
        finishing.current = true;

        finishTimeout.current = setTimeout(() => {
          if (alive.current) {
            refresh();
            go({
              name: "result",
              result: r.result!,
              offline: false,
              you: r.you,
            });
          }
        }, 2200);
      }
    } catch (e) {
      if (
        e instanceof ApiError &&
        (e.status === 403 || e.status === 404)
      ) {
        toast(err(e), "err");
        go({ name: "home" });
      }
    } finally {
      fetching.current = false;
    }
  }, [id, go, refresh, toast, err]);

  useEffect(() => {
    alive.current = true;

    const initialTimeout = setTimeout(() => {
      fetchView();
    }, 0);

    const iv = setInterval(fetchView, 1000);

    return () => {
      alive.current = false;
      clearTimeout(initialTimeout);
      clearInterval(iv);

      if (finishTimeout.current) {
        clearTimeout(finishTimeout.current);
      }
    };
  }, [fetchView]);

  useEffect(() => {
    const initialTimeout = setTimeout(() => {
      setNow(Date.now());
    }, 0);

    const iv = setInterval(() => {
      setNow(Date.now());
    }, 100);

    return () => {
      clearTimeout(initialTimeout);
      clearInterval(iv);
    };
  }, []);

  async function act(body: Record<string, unknown>) {
    try {
      await api(`/api/match/${id}`, {
        ...body,
        actionId: `${Date.now()}${Math.random().toString(36).slice(2, 6)}`,
      });

      await fetchView();
    } catch (e) {
      if (!(e instanceof ApiError && e.status === 0)) {
        sfx.error();
      }

      await fetchView();
    }
  }

  const model: TableModel | null = useMemo(() => {
    if (!v) return null;

    return {
      mode: "online",
      you: v.you,
      game: v.game,
      seats: v.seats,
      chat: v.chat,
      deadline: v.deadline,
      skew,
      startsIn: Math.max(0, v.turnStart - (now + skew)),
      canResume: v.canResume,
      felt: feltOf(me?.tableSkin ?? "tb_classic"),
      myBack: me?.cardBack ?? "cb_classic",
      matchKey: String(v.id),
    };
  }, [v, skew, now, me?.tableSkin, me?.cardBack]);

  if (!v || !model) {
    return (
      <div className="grid h-dvh place-items-center">
        <Spinner />
      </div>
    );
  }

  return (
    <>
      <Table
        model={model}
        onPlay={(c: Card) => act({ type: "play", card: cid(c) })}
        onTrump={(s: Suit) => act({ type: "trump", suit: s })}
        onProfile={(seat) => {
          const p = v.seats[seat].publicId;
          if (p) profile(p);
        }}
        onMenu={() => setLeave(true)}
        onChat={(code) => act({ type: "chat", code })}
        onResume={() => act({ type: "resume" })}
      />

      {leave && (
        <LeaveConfirm
          online
          onStay={() => setLeave(false)}
          onLeave={async () => {
            try {
              await api(`/api/match/${id}`, { type: "leave" });
            } catch {}

            await refresh();
            go({ name: "home" });
          }}
        />
      )}

      {v.game.phase === "matchDone" && !v.result && (
        <div className="fixed inset-x-0 bottom-24 z-40 grid place-items-center">
          <div className="chip anim-pop bg-black/70 px-4 py-2 text-sm font-bold">
            <Spinner />
          </div>
        </div>
      )}
    </>
  );
}

export function OfflineMatch({
  length,
  level,
}: {
  length: 3 | 5 | 7;
  level: "easy" | "medium" | "hard";
}) {
  const { me, go, profile } = useApp();
  const { lang } = useI18n();

  const [leave, setLeave] = useState(false);
  const cached = me!;

  const onFinish = useCallback(
    (r: MatchResult) =>
      go({ name: "result", result: r, offline: true, you: 0 }),
    [go]
  );

  const m = useOfflineMatch(length, level, cached, lang, onFinish);

  const model: TableModel | null = m.view
    ? {
        mode: "offline",
        you: 0,
        game: m.view,
        seats: m.seats,
        deadline: null,
        skew: 0,
        startsIn: m.startsIn,
        felt: feltOf(cached.tableSkin),
        myBack: cached.cardBack,
        matchKey: "offline",
      }
    : null;

  if (!model) {
    return (
      <div className="grid h-dvh place-items-center">
        <Spinner />
      </div>
    );
  }

  return (
    <>
      <Table
        model={model}
        onPlay={m.play}
        onTrump={m.trump}
        onProfile={(seat) => {
          if (seat === 0) profile(cached.publicId);
        }}
        onMenu={() => setLeave(true)}
      />

      {leave && (
        <LeaveConfirm
          online={false}
          onStay={() => setLeave(false)}
          onLeave={() => go({ name: "home" })}
        />
      )}
    </>
  );
}

export function ResultScreen({
  result,
  offline,
  you,
}: {
  result: MatchResult;
  offline: boolean;
  you: number;
}) {
  const { t, n } = useI18n();
  const { go, me } = useApp();

  const myTeam = you % 2;
  const won = result.winnerTeam === myTeam;

  useEffect(() => {
    (won ? sfx.win : sfx.lose)();
  }, [won]);

  const mine = result.players.find((p) => p.seat === you);

  const confetti = useMemo(
    () =>
      Array.from({ length: 26 }, (_, i) => ({
        l: (i * 37) % 100,
        d: (i % 9) * 0.25,
        c: ["#e8c767", "#5fe39b", "#ff6a6a", "#7cc4ff"][i % 4],
        s: 6 + (i % 4) * 3,
      })),
    []
  );

  const order = [...result.players].sort(
    (a, b) => Number(b.won) - Number(a.won) || a.seat - b.seat
  );

  return (
    <div className="anim-fade relative mx-auto flex h-dvh w-full max-w-lg flex-col items-center overflow-y-auto p-5">
      {won &&
        confetti.map((c, i) => (
          <span
            key={i}
            className="pointer-events-none fixed top-0 z-0 rounded-sm"
            style={{
              left: `${c.l}%`,
              width: c.s,
              height: c.s * 1.6,
              background: c.c,
              animation: `confetti ${3 + (i % 3)}s linear ${c.d}s infinite`,
            }}
          />
        ))}

      <div className="z-10 mt-6 text-center">
        <div className="text-6xl" style={{ animation: "floaty 2.5s infinite" }}>
          {won ? "🏆" : "🎴"}
        </div>

        <h1
          className={`mt-2 text-4xl font-black ${
            won ? "text-[var(--gold)]" : "text-white/80"
          }`}
        >
          {won ? t("victory") : t("defeat")}
        </h1>
      </div>

      <div className="panel z-10 mt-5 w-full p-4 anim-up">
        <div className="mb-3 text-center text-xs text-white/60">
          {t("finalScore")}
        </div>

        <div
          className="flex items-center justify-center gap-6 text-center"
          dir="ltr"
        >
          <div>
            <div className="text-xs text-white/60">{t("us")}</div>
            <div className="text-5xl font-black text-[var(--gold)] tabular-nums">
              {n(result.handsWon[myTeam])}
            </div>
          </div>

          <div className="text-2xl text-white/40">–</div>

          <div>
            <div className="text-xs text-white/60">{t("them")}</div>
            <div className="text-5xl font-black tabular-nums">
              {n(result.handsWon[1 - myTeam])}
            </div>
          </div>
        </div>

        <div className="mt-4 space-y-2">
          {order.map((p) => (
            <div
              key={p.seat}
              className={`flex items-center gap-3 rounded-2xl px-3 py-2 ${
                p.won
                  ? "bg-[var(--gold)]/15 ring-1 ring-[var(--gold)]/50"
                  : "bg-black/25"
              }`}
            >
              <Avatar avatar={p.avatar} frame={p.frame} size={42} />

              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-1.5 truncate text-sm font-bold">
                  {p.name}

                  {p.bot && (
                    <span className="rounded bg-[#1d2f27] px-1 text-[9px] font-extrabold text-[#9fe0bd]">
                      AI
                    </span>
                  )}

                  {p.seat === you && (
                    <span className="text-xs text-[var(--gold)]">
                      ({t("you")})
                    </span>
                  )}
                </div>

                <div className="text-[11px] text-white/55">
                  {t("level")} {n(p.levelAfter)}

                  {p.levelAfter > p.levelBefore && (
                    <span className="ms-1 font-bold text-[#7be0a8]">
                      ⬆ {t("levelUp")}
                    </span>
                  )}
                </div>
              </div>

              {!offline && !p.bot && (
                <div className="text-end text-xs">
                  {p.won && !p.left ? (
                    <>
                      <div className="flex items-center justify-end gap-1 font-black text-[var(--gold)]">
                        +{n(p.coins)} <Coin size={14} />
                      </div>

                      <div className="text-[#7be0a8]">
                        +{n(p.xp)} {t("xp")}
                      </div>
                    </>
                  ) : (
                    <span className="text-white/40">—</span>
                  )}
                </div>
              )}

              <span className="text-lg">{p.won ? "👑" : ""}</span>
            </div>
          ))}
        </div>

        {offline && (
          <p className="mt-3 text-center text-xs text-white/55">
            {t("practiceNote")}
          </p>
        )}

        {!offline && mine && mine.levelAfter > mine.levelBefore && (
          <div className="mt-3 text-center text-sm font-black text-[#7be0a8] anim-pop">
            {t("levelUp")} {n(mine.levelAfter)}
          </div>
        )}
      </div>

      <div className="z-10 mt-5 grid w-full gap-3 pb-4">
        <RewardedAd placement="result" className="w-full" />

        <button
          className="btn btn-gold w-full py-3.5 text-lg"
          onClick={() => {
            sfx.click();
            go({ name: "home" });
          }}
        >
          {t("backHome")}
        </button>
      </div>

      {void me}
    </div>
  );
}
