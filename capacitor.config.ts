import type { CapacitorConfig } from "@capacitor/cli";

/**
 * Capacitor wraps the static export in out/ (see scripts/mobile-build.mjs)
 * into a real native Android app: its own icon/splash, no Chrome, no
 * address bar. The online server (API + accounts + matches) stays hosted;
 * its URL is baked in at build time via NEXT_PUBLIC_API_URL.
 *
 * appId is permanent once published — it is the identity in Google Play,
 * Bazaar and Myket. It matches storeUrls in src/server/config.ts.
 */
const config: CapacitorConfig = {
  appId: "ir.hokmsara.game",
  appName: "حکم سرا",
  webDir: "out",
  backgroundColor: "#120a06",
  server: {
    // WebView origin https://localhost — must match the CORS allow-list
    // in src/proxy.ts.
    androidScheme: "https",
  },
  android: {
    allowMixedContent: false,
  },
  plugins: {
    SplashScreen: {
      // The in-app splash (Boot screen) owns the experience; the native
      // splash only covers the cold-start gap and is hidden from App.tsx.
      launchAutoHide: false,
      backgroundColor: "#120a06",
      androidSplashResourceName: "splash",
      androidScaleType: "CENTER_CROP",
      showSpinner: false,
      splashFullScreen: true,
      splashImmersive: true,
    },
    StatusBar: {
      backgroundColor: "#120a06",
      style: "DARK",
      overlaysWebView: false,
    },
  },
};

export default config;
