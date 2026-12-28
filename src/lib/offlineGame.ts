"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { Card, GameState, Suit, chooseTrump, createGame, nextHand, playCard, resolveTrick, teamOf, viewFor } from "@/lib/hokm/engine";
import { Level, aiPlay, aiTrump } from "@/lib/hokm/ai";
import type { GameView, SeatInfo } from "@/components/Table";
import type { CachedMe } from "./client";

export interface MatchResult {
  winnerTeam: number;
  handsWon: [number, number];
  length: number;
  players: { seat: number; name: string; avatar: string; frame: string; bot: boolean; team: number; won: boolean; coins: number; xp: number; levelBefore: number; levelAfter: number; left?: boolean }[];
}

// Gender-matched name/portrait pairs (see native match_screen):
// female names get female portraits — av_owl/av_eagle are men.
const BOTS = [
  { fa: "بهرام", en: "Bahram", avatar: "av_wolf" },
  { fa: "شیرین", en: "Shirin", avatar: "av_tiger" },
  { fa: "آرش", en: "Arash", avatar: "av_bear" },
  { fa: "نیلوفر", en: "Niloufar", avatar: "av_cat" },
  { fa: "کاوه", en: "Kaveh", avatar: "av_lion" },
  { fa: "مهرناز", en: "Mehrnaz", avatar: "av_khanom2" },
];

/** Offline match: one human (seat 0) + 3 AI. Same rules engine as the server; AI only sees its own PlayerView. */
export function useOfflineMatch(length: 3 | 5 | 7, level: Level, me: CachedMe, lang: "fa" | "en", onFinish: (r: MatchResult) => void) {
  const gs = useRef<GameState | null>(null);
  const pause = useRef(0);
  const finished = useRef(false);
  const startedAt = useRef(0);
  const [view, setView] = useState<GameView | null>(null);
  const [seats] = useState<SeatInfo[]>(() => {
    const pool = BOTS.slice().sort(() => Math.random() - 0.5).slice(0, 3);
    return [
      { seat: 0, name: me.username, avatar: me.avatar, frame: me.frame, level: me.level, publicId: me.publicId, bot: false, ai: false, cardBack: me.cardBack },
      ...pool.map((b, i) => ({ seat: i + 1, name: b[lang], avatar: b.avatar, frame: "fr_basic", level: 1, publicId: null, bot: true, ai: true, cardBack: "cb_classic" })),
    ];
  });
  const finishRef = useRef(onFinish);
  useEffect(() => { finishRef.current = onFinish; });

  const push = () => {
    const { history: _h, ...v } = viewFor(gs.current!, 0);
    void _h;
    setView(v);
  };

  useEffect(() => {
    const st = createGame(length);
    gs.current = st;
    startedAt.current = Date.now();
    pause.current = Date.now() + (st.hakemReveal?.length ?? 4) * 150 + 3000;
    push();
    const id = setInterval(() => {
      const s = gs.current;
      if (!s || finished.current) return;
      const now = Date.now();
      if (now < pause.current) return;
      const ph = () => s.phase as string;
      if (ph() === "trickDone") {
        resolveTrick(s);
        if (ph() === "handDone") pause.current = now + 4500;
        else if (ph() === "matchDone") pause.current = now + 2200;
      } else if (ph() === "handDone") {
        nextHand(s);
        pause.current = now + 2600;
      } else if (ph() === "matchDone") {
        finished.current = true;
        const w = s.winnerTeam!;
        finishRef.current({
          winnerTeam: w, handsWon: s.handsWon, length,
          players: seats.map((x) => ({ seat: x.seat, name: x.name, avatar: x.avatar, frame: x.frame, bot: x.bot, team: teamOf(x.seat), won: teamOf(x.seat) === w, coins: 0, xp: 0, levelBefore: x.level, levelAfter: x.level })),
        });
        return;
      } else if (ph() === "trump" && s.hakem !== 0) {
        chooseTrump(s, s.hakem, aiTrump(s.hands[s.hakem], level));
        pause.current = now + 1800;
      } else if (ph() === "play" && s.turn !== 0) {
        playCard(s, s.turn, aiPlay(viewFor(s, s.turn), level));
        pause.current = now + (ph() === "trickDone" ? 1500 : 650);
      } else return;
      push();
    }, 120);
    return () => clearInterval(id);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const play = useCallback((c: Card) => {
    const s = gs.current;
    if (!s || s.phase !== "play" || s.turn !== 0 || Date.now() < pause.current - 400) return;
    try {
      playCard(s, 0, c);
    } catch {
      return;
    }
    pause.current = Date.now() + ((s.phase as string) === "trickDone" ? 1500 : 650);
    push();
  }, []);
  const trump = useCallback((suit: Suit) => {
    const s = gs.current;
    if (!s || s.phase !== "trump" || s.hakem !== 0) return;
    chooseTrump(s, 0, suit);
    pause.current = Date.now() + 1800;
    push();
  }, []);

  // eslint-disable-next-line react-hooks/refs, react-hooks/purity -- read-only countdown from refs/clock; consumers re-render on every game update
  const startsIn = Math.max(0, startedAt.current + (gs.current?.hakemReveal?.length ?? 4) * 150 + 3000 - Date.now());
  return { view, seats, play, trump, startsIn };
}
