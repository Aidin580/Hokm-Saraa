import App from "@/components/App";

// No `dynamic` export: the page is a pure client component with no
// server data, so it prerenders statically — which is also what the
// Capacitor static export (scripts/mobile-build.mjs) requires.
export default function HomePage() {
  return <App />;
}
