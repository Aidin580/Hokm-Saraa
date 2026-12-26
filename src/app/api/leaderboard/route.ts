import { requireUser } from "@/server/auth";
import { Category, getBoard } from "@/server/leaderboard";
import { maybeSweep } from "@/server/sweeper";
import { HttpError, handler, rateLimit } from "@/server/util";
import type { PeriodKind } from "@/server/time";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => {
  const u = await requireUser(req);
  rateLimit(`lb:${u.id}`, 30, 60000);
  void maybeSweep().catch(() => {});
  const sp = new URL(req.url).searchParams;
  const cat = sp.get("cat") as Category;
  const kind = sp.get("kind") as PeriodKind;
  if (!["wins", "winpct", "wealth"].includes(cat) || !["daily", "weekly", "lifetime"].includes(kind)) throw new HttpError(400, "bad_input");
  return getBoard(cat, kind, u.id);
});
