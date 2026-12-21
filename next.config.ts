import type { NextConfig } from "next";

/**
 * Two build flavors from one codebase:
 * - default: the hosted web app (Next server + API routes + Postgres).
 * - NEXT_STATIC_EXPORT=1 (used by scripts/mobile-build.mjs): a static
 *   export in `out/` that Capacitor bundles into the Android app. The
 *   server-only parts (api routes, admin, sweeper, proxy) are moved
 *   aside for this build — see the script.
 */
const isStaticExport = process.env.NEXT_STATIC_EXPORT === "1";

const nextConfig: NextConfig = isStaticExport
  ? { output: "export", images: { unoptimized: true } }
  : {};

export default nextConfig;
