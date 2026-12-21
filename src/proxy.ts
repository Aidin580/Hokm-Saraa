import { NextRequest, NextResponse } from "next/server";

/**
 * CORS for the JSON API.
 *
 * The web app is same-origin and needs none of this. The Capacitor app
 * loads its UI from inside the APK (origin https://localhost on Android,
 * capacitor://localhost on iOS) and calls this server cross-origin with
 * an Authorization header, which triggers a preflight. Only the native
 * app origins (plus any CORS_EXTRA_ORIGINS) are echoed back — never "*".
 */
const BASE_ALLOWED = new Set([
  "https://localhost",
  "http://localhost",
  "capacitor://localhost",
]);

function allowedOrigins(): Set<string> {
  const extra = (process.env.CORS_EXTRA_ORIGINS || "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  return new Set([...BASE_ALLOWED, ...extra]);
}

function withCors(req: NextRequest, res: NextResponse): NextResponse {
  const origin = req.headers.get("origin");
  if (!origin || !allowedOrigins().has(origin)) return res;
  res.headers.set("Access-Control-Allow-Origin", origin);
  res.headers.set("Access-Control-Allow-Methods", "GET, POST, PATCH, OPTIONS");
  res.headers.set(
    "Access-Control-Allow-Headers",
    "Authorization, Content-Type, x-app-version",
  );
  res.headers.set("Access-Control-Max-Age", "86400");
  res.headers.append("Vary", "Origin");
  return res;
}

export default function proxy(req: NextRequest) {
  if (req.method === "OPTIONS") {
    return withCors(req, new NextResponse(null, { status: 204 }));
  }
  return withCors(req, NextResponse.next());
}

export const config = {
  matcher: "/api/:path*",
};
