#!/usr/bin/env node
/**
 * Builds the static web bundle that Capacitor wraps into the Android app.
 *
 * The same codebase ships in two flavors:
 *  - hosted web: Next server (API routes + Postgres)  -> `npm run build`
 *  - Android app: static export of the UI only        -> this script
 *
 * For the static export, the server-only parts (src/app/api,
 * src/app/admin, src/instrumentation.ts, src/proxy.ts) are moved aside
 * into node_modules/.hokm-excluded (outside tsconfig's include and
 * outside the export graph), `next build` runs with NEXT_STATIC_EXPORT=1,
 * and everything is restored afterwards — even on failure.
 *
 * The online server URL is baked into the bundle at build time:
 *   NEXT_PUBLIC_API_URL=https://your-server.example npm run mobile:build
 * Without it the app talks to its own origin (useful for local testing
 * against a dev server, useless inside a released APK).
 */
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, renameSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const stash = join(root, "node_modules", ".hokm-excluded");

const MOVES = [
  ["src/app/api", "api"],
  ["src/app/admin", "admin"],
  ["src/instrumentation.ts", "instrumentation.ts"],
  ["src/proxy.ts", "proxy.ts"],
  ["src/middleware.ts", "middleware.ts"],
];

function restore() {
  for (const [rel, name] of MOVES) {
    const from = join(stash, name);
    const to = join(root, rel);
    if (existsSync(from)) {
      mkdirSync(dirname(to), { recursive: true });
      renameSync(from, to);
    }
  }
  rmSync(stash, { recursive: true, force: true });
}

// Recover from a previously interrupted run before doing anything else.
restore();

mkdirSync(stash, { recursive: true });
for (const [rel, name] of MOVES) {
  const from = join(root, rel);
  if (existsSync(from)) renameSync(from, join(stash, name));
}

let exitCode = 1;
try {
  const nextBin = join(root, "node_modules", ".bin", process.platform === "win32" ? "next.cmd" : "next");
  const result = spawnSync(nextBin, ["build"], {
    cwd: root,
    stdio: "inherit",
    env: { ...process.env, NEXT_STATIC_EXPORT: "1" },
    shell: process.platform === "win32",
  });
  exitCode = result.status ?? 1;
} finally {
  restore();
}

if (exitCode === 0) {
  console.log("\n[mobile-build] Static app bundle is ready in ./out — run `npx cap sync android` next.");
} else {
  console.error("\n[mobile-build] Build failed (server files were restored).");
}
process.exit(exitCode);
