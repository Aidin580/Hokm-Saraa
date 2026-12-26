import { requireOnlineAccess, requireUser } from "@/server/auth";
import { lobbyAction, lobbyState } from "@/server/lobby";
import { maybeSweep } from "@/server/sweeper";
import { handler, readJson } from "@/server/util";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => {
  const u = await requireUser(req);
  void maybeSweep().catch(() => {});
  return lobbyState(u);
});

export const POST = handler(async (req) => {
  const u = await requireUser(req);
  const b = await readJson(req);
  if (b.action !== "leave") await requireOnlineAccess(req, u);
  return lobbyAction(u, b);
});
