"use client";
import { Capacitor } from "@capacitor/core";

/**
 * Native (Capacitor) bridge helpers. Every function is a no-op in the
 * browser / PWA, so the same code ships as web and as the Android app.
 * Plugins are imported lazily so a missing native runtime can never
 * break the web build.
 */

export const isNative = () => Capacitor.isNativePlatform();

const THEME_BG = "#120a06"; // matches manifest theme_color

/** Color the Android status bar to match the game theme. */
export async function initNativeChrome(): Promise<void> {
  if (!isNative()) return;
  try {
    const { StatusBar, Style } = await import("@capacitor/status-bar");
    await StatusBar.setStyle({ style: Style.Dark });
    await StatusBar.setBackgroundColor({ color: THEME_BG });
  } catch {
    /* plugin unavailable — web fallback is already themed via CSS */
  }
}

/** Hide the native launch splash (shown once the in-app splash takes over). */
export async function hideNativeSplash(): Promise<void> {
  if (!isNative()) return;
  try {
    const { SplashScreen } = await import("@capacitor/splash-screen");
    await SplashScreen.hide({ fadeOutDuration: 300 });
  } catch {
    /* ignore */
  }
}

let lastExitWarn = 0;

/**
 * Android hardware/software back button.
 * `onBack` decides what back means per screen and returns true when it
 * handled the press; returning false falls through to exit-the-app.
 * Handler receives a `confirmExit` helper: double-press on home to exit.
 */
export async function onBackButton(
  onBack: (confirmExit: () => boolean) => boolean,
): Promise<() => void> {
  if (!isNative()) return () => {};
  try {
    const { App } = await import("@capacitor/app");
    const handle = await App.addListener("backButton", () => {
      const confirmExit = () => {
        const now = Date.now();
        if (now - lastExitWarn > 2000) {
          lastExitWarn = now;
          return false; // first press: caller shows "press again to exit"
        }
        return true; // second press within 2s: really exit
      };
      if (!onBack(confirmExit)) void App.exitApp();
    });
    return () => void handle.remove();
  } catch {
    return () => {};
  }
}
