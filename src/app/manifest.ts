import type { MetadataRoute } from "next";

// Required for the Capacitor static export; harmless for the web build.
export const dynamic = "force-static";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "حکم سرا",
    short_name: "حکم سرا",
    lang: "fa",
    dir: "rtl",
    start_url: "/",
    display: "standalone",
    orientation: "portrait",
    background_color: "#120a06",
    theme_color: "#120a06",
    icons: [
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png" },
    ],
  };
}
