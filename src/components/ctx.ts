"use client";
import { createContext, useContext } from "react";
import type { MatchResult } from "@/lib/offlineGame";

export interface Me {
  id: number; publicId: number; username: string; avatar: string; frame: string; cardBack: string; tableSkin: string; badges: string[];
  coins: number; xp: number; level: number; levelProgress: { into: number; need: number }; wins: number; matches: number; role: string; lang: string;
  notifPrefs: Record<string, boolean>; activeMatchId: number | null; onlineBanUntil: string | null; restrictedUntil: string | null;
  linked: boolean; email: string | null; nameChange: { free: boolean; nextFreeAt: number | null; cost: number };
}
export type Screen =
  | { name: "home" } | { name: "online" } | { name: "lobby" } | { name: "match"; id: number }
  | { name: "offlineSetup" } | { name: "offlineMatch"; length: 3 | 5 | 7; level: "easy" | "medium" | "hard" }
  | { name: "result"; result: MatchResult; offline: boolean; you: number }
  | { name: "store" } | { name: "friends" } | { name: "leaderboard" } | { name: "settings" } | { name: "notifications" };

export interface Cfg { entryFee: Record<string, number>; winReward?: Record<string, number>; offlineFee: number; adReward: number; adMode: string; daily: { coins: number; item?: string }[]; storeUrls: { bazaar: string; myket: string }; xpWin: Record<string, number>; announcements: { id: number; titleFa: string; titleEn: string; bodyFa: string; bodyEn: string }[] }

export interface AppCtxT {
  me: Me | null;
  cfg: Cfg | null;
  online: boolean;
  unread: number;
  refresh: () => Promise<void>;
  go: (s: Screen) => void;
  profile: (pid: number) => void;
  err: (e: unknown) => string;
  patchCoins: (balance: number) => void;
}
export const AppCtx = createContext<AppCtxT>(null as unknown as AppCtxT);
export const useApp = () => useContext(AppCtx);
