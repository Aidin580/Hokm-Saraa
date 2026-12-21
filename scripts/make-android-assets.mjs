#!/usr/bin/env node
/**
 * Regenerates Android launcher icons + splash screens from game art:
 *   source icon : public/icons/app-icon-1024.png
 *   source splash: public/art/bg-coffeehouse.jpg
 *   output      : android/.../res/mipmap-<bucket>/ icons + splash buckets
 *
 * Run after `npx cap add android` (or whenever the art changes):
 *   node scripts/make-android-assets.mjs
 * Uses jimp (pure JS, dev-only) — no native binaries required.
 */
import { Jimp } from "jimp";
import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const res = join(root, "android/app/src/main/res");
const iconSrc = join(root, "public/icons/app-icon-1024.png");
const splashSrc = join(root, "public/art/bg-coffeehouse.jpg");

// Legacy launcher icons (dp sizes per density bucket).
const LEGACY = { mdpi: 48, hdpi: 72, xhdpi: 96, xxhdpi: 144, xxxhdpi: 192 };
// Adaptive-icon foregrounds are 108dp; artwork must fit the center ~66%
// safe zone, so the icon is scaled to 72% on a transparent canvas.
const FOREGROUND = { mdpi: 108, hdpi: 162, xhdpi: 216, xxhdpi: 324, xxxhdpi: 432 };

async function resized(src, w, h) {
  const img = await Jimp.read(src);
  img.resize({ w, h });
  return img;
}

async function cover(src, w, h) {
  const img = await Jimp.read(src);
  img.cover({ w, h });
  return img;
}

const icon = await Jimp.read(iconSrc);
console.log(`[assets] icon source ${icon.bitmap.width}x${icon.bitmap.height}`);

for (const [bucket, size] of Object.entries(LEGACY)) {
  for (const name of ["ic_launcher.png", "ic_launcher_round.png"]) {
    const out = join(res, `mipmap-${bucket}`, name);
    if (!existsSync(dirname(out))) continue;
    (await resized(iconSrc, size, size)).write(out);
  }
  const fgSize = FOREGROUND[bucket];
  const fgOut = join(res, `mipmap-${bucket}`, "ic_launcher_foreground.png");
  if (existsSync(dirname(fgOut))) {
    const inner = fgSize * 0.72;
    const canvas = new Jimp({ width: fgSize, height: fgSize, color: 0x00000000 });
    const art = await resized(iconSrc, inner, inner);
    canvas.composite(art, Math.round((fgSize - inner) / 2), Math.round((fgSize - inner) / 2));
    canvas.write(fgOut);
  }
  console.log(`[assets] mipmap-${bucket} done`);
}

// Splash buckets: keep the template's exact dimensions, cover-crop the art.
const splash = await Jimp.read(splashSrc);
console.log(`[assets] splash source ${splash.bitmap.width}x${splash.bitmap.height}`);
const { readdirSync } = await import("node:fs");
for (const entry of readdirSync(res)) {
  if (!entry.startsWith("drawable")) continue;
  const current = join(res, entry, "splash.png");
  if (!existsSync(current)) continue;
  const existing = await Jimp.read(current);
  const { width: w, height: h } = existing.bitmap;
  (await cover(splashSrc, w, h)).write(current);
  console.log(`[assets] ${entry}/splash.png (${w}x${h})`);
}

console.log("[assets] done.");
