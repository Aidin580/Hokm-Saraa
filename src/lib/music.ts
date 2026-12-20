"use client";
import { ac } from "./audio";
/** Original generative background music (WebAudio): slow Persian "Shur"-flavoured plucked melody over a drone
 *  with a soft frame-drum pulse and reverb. No third-party audio, nothing downloaded. */
const CENTS = [0, 150, 300, 500, 700, 800, 1000, 1200, 1400];
const ROOT = 146.83 * 2; // D4 melody register (drone sits two octaves lower)
const f = (deg: number) => ROOT * Math.pow(2, CENTS[Math.max(0, Math.min(CENTS.length - 1, deg))] / 1200);

let master: GainNode | null = null;
let verb: ConvolverNode | null = null;
let timer: ReturnType<typeof setInterval> | null = null;
let playing = false;
let want = false;
let vol = 0.7;
let nextT = 0;
let phraseIdx = 0;
const BEAT = 1.16; // ~55 bpm: slow and calm
// Shur-style phrases: [scale degree, beats]; they answer each other and fall back to the tonic.
const PHRASES: [number, number][][] = [
  [[4, 1], [5, .5], [4, .5], [3, 1], [2, 1], [1, 1], [0, 3]],
  [[3, 1], [4, 1], [5, 1.5], [4, .5], [3, 1], [2, 1], [3, .5], [2, .5], [1, 1], [0, 3]],
  [[4, 1.5], [6, .5], [5, 1], [4, 1], [3, 1.5], [2, .5], [1, 1], [0, 3.5]],
  [[0, 1], [1, 1], [2, 1], [3, 2], [2, 1], [1, 1], [0, 3]],
];
const ORDER = [0, 1, 0, 3, 2, 1, 0, 2, 3, 1, 2, 0];
const cache = new Map<number, AudioBuffer>();

function impulse(c: AudioContext) {
  const len = Math.floor(c.sampleRate * 3.2);
  const b = c.createBuffer(2, len, c.sampleRate);
  for (let ch = 0; ch < 2; ch++) { const d = b.getChannelData(ch); let lp = 0; for (let i = 0; i < len; i++) { lp += ((Math.random() * 2 - 1) - lp) * 0.35; d[i] = lp * Math.pow(1 - i / len, 2.4); } }
  return b;
}

/** Karplus–Strong plucked string (tar/setar-like), rendered once per pitch. */
function string(c: AudioContext, freq: number) {
  const key = Math.round(freq * 10);
  const hit = cache.get(key); if (hit) return hit;
  const sr = c.sampleRate, len = Math.floor(sr * 3.6), n = Math.max(2, Math.round(sr / freq));
  const buf = c.createBuffer(1, len, sr), d = buf.getChannelData(0), line = new Float32Array(n);
  for (let i = 0; i < n; i++) line[i] = (Math.random() * 2 - 1) * (1 - i / n * 0.3);
  let p = 0, prev = 0;
  for (let i = 0; i < len; i++) { const cur = line[p]; d[i] = cur; line[p] = (cur + prev) * 0.5 * 0.9985; prev = cur; p = (p + 1) % n; }
  cache.set(key, buf); return buf;
}

function pluck(c: AudioContext, freq: number, t: number, gain: number) {
  const src = c.createBufferSource(); src.buffer = string(c, freq);
  const lp = c.createBiquadFilter(); lp.type = "lowpass"; lp.frequency.value = 2600;
  const g = c.createGain(); g.gain.setValueAtTime(gain, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 3.3);
  src.connect(lp); lp.connect(g); g.connect(master!); g.connect(verb!); src.start(t);
}

function pad(c: AudioContext) {
  // drone (D + A) and a soft breathy ney-like tone that slowly swells
  for (const [fr, gn] of [[ROOT / 4, 0.05], [ROOT / 4 * 1.5, 0.03]] as const) {
    const o = c.createOscillator(); o.type = "sine"; o.frequency.value = fr;
    const g = c.createGain(); g.gain.value = gn; o.connect(g); g.connect(master!); g.connect(verb!); o.start();
  }
  const o = c.createOscillator(); o.type = "sine"; o.frequency.value = ROOT * 1.5; // A5-ish ney drone
  const vib = c.createOscillator(); vib.frequency.value = 4.6; const vg = c.createGain(); vg.gain.value = 3; vib.connect(vg); vg.connect(o.detune);
  const g = c.createGain(); g.gain.value = 0.0001;
  const sw = c.createOscillator(); sw.frequency.value = 0.045; const sg = c.createGain(); sg.gain.value = 0.012; sw.connect(sg); sg.connect(g.gain);
  const bp = c.createBiquadFilter(); bp.type = "bandpass"; bp.frequency.value = ROOT * 1.5; bp.Q.value = 3;
  o.connect(bp); bp.connect(g); g.connect(master!); g.connect(verb!); o.start(); vib.start(); sw.start();
}

function schedule() {
  const c = ac(); if (!c || !master) return;
  if (nextT < c.currentTime - 0.3) nextT = c.currentTime + 0.3; // after the context was suspended
  while (nextT < c.currentTime + 1.5) {
    const ph = PHRASES[ORDER[phraseIdx % ORDER.length]];
    let t = nextT;
    for (const [deg, beats] of ph) {
      if (Math.random() < 0.35 && deg < 6) pluck(c, f(deg + 1), t - 0.13, 0.05); // grace note
      pluck(c, f(deg), t + (Math.random() - 0.5) * 0.03, 0.2);
      t += beats * BEAT;
    }
    phraseIdx++;
    nextT = t + BEAT * (1.5 + Math.random() * 2.5); // varied breathing room
  }
}

function start() {
  const c = ac(); if (!c || playing) return;
  playing = true;
  master = c.createGain(); master.gain.value = 0.0001; master.gain.linearRampToValueAtTime(0.9 * vol, c.currentTime + 4);
  const comp = c.createDynamicsCompressor(); master.connect(comp); comp.connect(c.destination);
  verb = c.createConvolver(); verb.buffer = impulse(c); const vg = c.createGain(); vg.gain.value = 0.55; verb.connect(vg); vg.connect(comp);
  pad(c); nextT = c.currentTime + 0.8;
  timer = setInterval(schedule, 400);
}

function stop() {
  const c = ac(); if (timer) clearInterval(timer); timer = null;
  if (c && master) { master.gain.cancelScheduledValues(c.currentTime); master.gain.linearRampToValueAtTime(0.0001, c.currentTime + 0.6); const m = master; setTimeout(() => m.disconnect(), 800); }
  master = null; playing = false;
}

/** Call whenever settings change. Music starts after the first user gesture (browser autoplay policy). */
export function setMusic(on: boolean, volume: number) {
  want = on && volume > 0; vol = volume;
  if (!want) { stop(); return; }
  if (playing && master) { const c = ac(); if (c) master.gain.linearRampToValueAtTime(0.9 * vol, c.currentTime + 0.2); return; }
  if (typeof window === "undefined") return;
  start(); // begin immediately (works where autoplay is allowed, e.g. the Android app WebView)
  // Plain browsers block audio until the first touch: resume the already-scheduled music on any gesture.
  const go = () => { for (const e of ["pointerdown", "touchstart", "keydown"]) window.removeEventListener(e, go); if (want) { if (!playing) start(); else ac(); } };
  for (const e of ["pointerdown", "touchstart", "keydown"]) window.addEventListener(e, go, { once: false });
}
if (typeof document !== "undefined") document.addEventListener("visibilitychange", () => { if (document.hidden) { if (playing) stop(); } else if (want && !playing) start(); });
