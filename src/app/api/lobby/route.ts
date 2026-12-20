import { requireOnlineAccess, requireUser } from "@/server/auth";
import { lobbyAction, lobbyState } from "@/server/lobby";
import { handler, readJson } from "@/server/util";

export const dynamic = "force-dynamic";

export const GET = handler(async (req) => lobbyState(await requireUser(req)));

export const POST = handler(async (req) => {
  const u = await requireUser(req);
  const b = await readJson(req);
  if (b.action !== "leave") await requireOnlineAccess(req, u);
  return lobbyAction(u, b);
});
