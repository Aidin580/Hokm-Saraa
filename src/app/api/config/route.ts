import { db } from "@/db";
import { announcements } from "@/db/schema";
import { getConfig, cmpVersion } from "@/server/config";
import { handler } from "@/server/util";
import { desc, eq } from "drizzle-orm";

export const dynamic = "force-dynamic";

/** Public, unauthenticated: version gate, economy constants shown in the UI, announcements. */
export const GET = handler(async (req) => {
  const cfg = await getConfig();
  const v = req.headers.get("x-app-version") || new URL(req.url).searchParams.get("v") || "0.0.0";
  const ann = await db.select().from(announcements).where(eq(announcements.active, true)).orderBy(desc(announcements.createdAt)).limit(5);
  return {
    serverNow: Date.now(),
    minVersion: cfg.minVersion,
    latestVersion: cfg.latestVersion,
    updateEnforcementEnabled: cfg.updateEnforcementEnabled,
    updateRequired: cfg.updateEnforcementEnabled && cmpVersion(v, cfg.minVersion) < 0,
    updateAvailable: cmpVersion(v, cfg.latestVersion) < 0,
    maintenance: cfg.maintenance,
    storeUrls: cfg.storeUrls,
    entryFee: cfg.entryFee,
    winReward: cfg.winReward,
    offlineFee: cfg.offlineFee,
    adReward: cfg.adReward,
    adMode: cfg.adMode,
    daily: cfg.daily,
    xpWin: cfg.xpWin,
    paymentsEnabled: cfg.paymentsEnabled,
    announcements: ann,
  };
});
