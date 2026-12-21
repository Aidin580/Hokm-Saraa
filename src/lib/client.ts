"use client";
export const APP_VERSION = "1.0.0";
/**
 * Base URL of the online server. Empty on the web (same origin).
 * In the Capacitor app the UI is bundled inside the APK, so the API base
 * (e.g. https://hokm-saraa.onrender.com) is baked in at mobile-build time
 * via NEXT_PUBLIC_API_URL — see scripts/mobile-build.mjs and docs/ANDROID.md.
 */
export const API_BASE = (process.env.NEXT_PUBLIC_API_URL || "").replace(/\/+$/, "");
const TOKEN_KEY = "hs_token";
const ME_KEY = "hs_me";
const PENDING_KEY = "hs_pending_offline";

export const getToken = () => (typeof window === "undefined" ? null : localStorage.getItem(TOKEN_KEY));
export const setToken = (t: string | null) => (t ? localStorage.setItem(TOKEN_KEY, t) : localStorage.removeItem(TOKEN_KEY));

export class ApiError extends Error {
  constructor(public status: number, public code: string, public body: Record<string, unknown>) {
    super(code);
  }
}

export async function api<T = any>(path: string, body?: unknown, method?: string): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`${API_BASE}${path}`, {
      method: method || (body === undefined ? "GET" : "POST"),
      headers: { "content-type": "application/json", "x-app-version": APP_VERSION, ...(getToken() ? { authorization: `Bearer ${getToken()}` } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
      cache: "no-store",
    });
  } catch {
    throw new ApiError(0, "network", {});
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new ApiError(res.status, data.error || "server_error", data);
  return data as T;
}

// ---- offline account cache (offline mode works when the backend is unreachable) ----
export interface CachedMe { publicId: number; username: string; avatar: string; frame: string; cardBack: string; tableSkin: string; coins: number; level: number; lang?: string }
export const cacheMe = (m: CachedMe) => localStorage.setItem(ME_KEY, JSON.stringify(m));
export const readCachedMe = (): CachedMe | null => {
  try { return JSON.parse(localStorage.getItem(ME_KEY) || "null"); } catch { return null; }
};
export const readPending = (): string[] => {
  try { return JSON.parse(localStorage.getItem(PENDING_KEY) || "[]"); } catch { return []; }
};
export const writePending = (a: string[]) => localStorage.setItem(PENDING_KEY, JSON.stringify(a));
export const newId = () => (crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(36).slice(2));

/** Sync queued offline fees (idempotent ids). */
export async function syncPending(): Promise<number | null> {
  const q = readPending();
  let balance: number | null = null;
  const rest: string[] = [];
  for (const id of q) {
    try {
      const r = await api<{ balance: number }>("/api/offline", { id, queued: true });
      balance = r.balance;
    } catch (e) {
      if (e instanceof ApiError && e.status === 0) rest.push(id);
    }
  }
  writePending(rest);
  return balance;
}

export const loadSettings = () => {
  try { return { sfx: true, music: true, volume: 0.7, ...JSON.parse(localStorage.getItem("hs_settings") || "{}") }; } catch { return { sfx: true, music: true, volume: 0.7 }; }
};
export const saveSettings = (s: { sfx: boolean; music: boolean; volume: number }) => localStorage.setItem("hs_settings", JSON.stringify(s));
