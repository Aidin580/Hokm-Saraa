import { db } from "@/db";
import { appConfig } from "@/db/schema";
import { eq } from "drizzle-orm";

/** All critical economic/operational parameters. Overridable at runtime via app_config (admin API). */
export const DEFAULT_CONFIG = {
  // Keep marketplace update enforcement disabled until the app is actually published.
  updateEnforcementEnabled: false,
  minVersion: "1.0.0",
  latestVersion: "1.0.0",
  maintenance: false,
  storeUrls: {
    bazaar: "https://cafebazaar.ir/app/ir.hokmsara.game",
    myket: "https://myket.ir/app/ir.hokmsara.game",
  },
  startingCoins: 1000,
  entryFee: { "3": 100, "5": 200, "7": 300 } as Record<string, number>,
  offlineFee: 75,
  xpWin: { "3": 50, "5": 90, "7": 130 } as Record<string, number>,
  matchmakingWaitSec: 5,
  botLevel: "medium",
  leavePenaltyMinutes: [3, 10, 30, 60, 180, 720, 1440],
  usernameChangeCost: 400,
  usernameChangeFreeDays: 7,
  adReward: 150,
  adMode: "sandbox" as "sandbox" | "server_callback", // sandbox = dev only; production must use server_callback
  adMinSeconds: 12,
  adDailyCap: 10, // max credited rewarded ads per user per Tehran day
  paymentsEnabled: false,
  daily: [
    { coins: 100 },
    { coins: 150 },
    { coins: 200, item: "fr_silver" },
    { coins: 250 },
    { coins: 300 },
    { coins: 400 },
    { coins: 600, item: "fr_gold" },
  ] as { coins: number; item?: string }[],
  leaderboardRewards: {
    daily: [300, 200, 100],
    weekly: [3000, 2000, 1000],
  },
  weeklyRewardItem: "fr_champion",
  lifetimeBadge: "bd_legend",
};
export type AppConfig = typeof DEFAULT_CONFIG;

let cache: { at: number; value: AppConfig } | null = null;

export async function getConfig(): Promise<AppConfig> {
  if (cache && Date.now() - cache.at < 5000) return cache.value;
  const rows = await db.select().from(appConfig);
  const value: Record<string, unknown> = { ...DEFAULT_CONFIG };
  for (const r of rows) if (r.key in DEFAULT_CONFIG) value[r.key] = r.value;
  cache = { at: Date.now(), value: value as AppConfig };
  return cache.value;
}

export async function setConfig(key: string, value: unknown, by: number) {
  if (!(key in DEFAULT_CONFIG)) throw new Error("unknown_key");
  await db
    .insert(appConfig)
    .values({ key, value: value as never, updatedBy: by })
    .onConflictDoUpdate({ target: appConfig.key, set: { value: value as never, updatedAt: new Date(), updatedBy: by } });
  cache = null;
}

export function cmpVersion(a: string, b: string): number {
  const pa = a.split(".").map(Number);
  const pb = b.split(".").map(Number);
  for (let i = 0; i < 3; i++) {
    const d = (pa[i] || 0) - (pb[i] || 0);
    if (d) return d;
  }
  return 0;
}
