"use client";
import { ac } from "./audio";
/** Original generative background music (WebAudio): slow Persian "Shur"-flavoured plucked melody over a drone
 *  with a soft frame-drum pulse and reverb. No third-party audio, nothing downloaded. */
const CENTS = [0, 150, 300, 500, 700, 800, 1000, 1200, 1400];
const ROOT = 146.83; // D3
const f = (deg: number) => ROOT * Math.pow(2, CENTS[Math.max(0, Math.min(CENTS.length - 1, deg))] / 1200);

let master: GainNode | null = null;
let verb: ConvolverNode | null = null;
let timer: ReturnType<typeof setInterval> | null = null;
let playing = false;
let want = false;
let vol = 0.7;
let nextT = 0;
let beat = 0;
let deg = 4;
const BEAT = 0.72;

function impulse(c: AudioContext) {
  const len = c.sampleRate * 2.6;
  const b = c.createBuffer(2, len, c.sampleRate);
  for (let ch = 0; ch < 2; ch++) { const d = b.getChannelData(ch); for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3); }
  return b;
}

function pluck(c: AudioContext, freq: number, t: number, dur: number, gain: number) {
  const g = c.createGain();
  const lp = c.createBiquadFilter(); lp.type = "lowpass"; lp.frequency.setValueAtTime(3200, t); lp.frequency.exponentialRampToValueAtTime(500, t + dur);
  g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(gain, t + 0.008); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  for (const [type, det, m] of [["triangle", 0, 1], ["sawtooth", 6, 0.35]] as const) {
    const o = c.createOscillator(); o.type = type; o.frequency.value = freq; o.detune.value = det;
    const og = c.createGain(); og.gain.value = m; o.connect(og); og.connect(lp); o.start(t); o.stop(t + dur + 0.05);
  }
  lp.connect(g); g.connect(master!); g.connect(verb!);
}

function thump(c: AudioContext, t: number, gain: number, high = false) {
  const o = c.createOscillator(); const g = c.createGain();
  o.type = "sine"; o.frequency.setValueAtTime(high ? 190 : 120, t); o.frequency.exponentialRampToValueAtTime(high ? 110 : 55, t + 0.12);
  g.gain.setValueAtTime(gain, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.22);
  o.connect(g); g.connect(master!); o.start(t); o.stop(t + 0.25);
}

function drone(c: AudioContext) {
  for (const [fr, gn] of [[ROOT / 2, 0.05], [ROOT / 2 * 1.5, 0.03]] as const) {
    const o = c.createOscillator(); o.type = "triangle"; o.frequency.value = fr;
    const lp = c.createBiquadFilter(); lp.type = "lowpass"; lp.frequency.value = 420;
    const g = c.createGain(); g.gain.value = gn;
    const lfo = c.createOscillator(); lfo.frequency.value = 0.12; const lg = c.createGain(); lg.gain.value = gn * 0.5; lfo.connect(lg); lg.connect(g.gain);
    o.connect(lp); lp.connect(g); g.connect(master!); g.connect(verb!); o.start(); lfo.start();
  }
}

function schedule() {
  const c = ac(); if (!c || !master) return;
  while (nextT < c.currentTime + 1.2) {
    const t = nextT; const bi = beat % 16;
    if (bi % 4 === 0) thump(c, t, 0.16);
    if (bi % 4 === 2) thump(c, t, 0.06, true);
    // melodic phrase: play on most beats, rests at phrase ends
    if (bi < 12 && Math.random() < 0.72) {
      const step = [-2, -1, -1, 0, 1, 1, 2][Math.floor(Math.random() * 7)];
      deg = Math.max(1, Math.min(7, deg + step));
      if (bi === 0) deg = [4, 3, 5][Math.floor(Math.random() * 3)];
      if (Math.random() < 0.3) pluck(c, f(deg + 1), t - 0.09, 0.3, 0.05); // grace note
      pluck(c, f(deg), t, 1.1 + Math.random() * 0.8, 0.1);
    } else if (bi === 15) { pluck(c, f(0) * 2, t, 2.2, 0.08); }
    beat++; nextT += BEAT / 2 * (Math.random() < 0.15 ? 1.5 : 1);
  }
}

function start() {
  const c = ac(); if (!c || playing) return;
  playing = true;
  master = c.createGain(); master.gain.value = 0.0001; master.gain.linearRampToValueAtTime(0.5 * vol, c.currentTime + 3);
  const comp = c.createDynamicsCompressor(); master.connect(comp); comp.connect(c.destination);
  verb = c.createConvolver(); verb.buffer = impulse(c); const vg = c.createGain(); vg.gain.value = 0.55; verb.connect(vg); vg.connect(comp);
  drone(c); nextT = c.currentTime + 0.3; beat = 0;
  timer = setInterval(schedule, 300);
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
  if (playing && master) { const c = ac(); if (c) master.gain.linearRampToValueAtTime(0.5 * vol, c.currentTime + 0.2); return; }
  if (typeof window === "undefined") return;
  start(); // begin immediately (works where autoplay is allowed, e.g. the Android app WebView)
  // Plain browsers block audio until the first touch: resume the already-scheduled music on any gesture.
  const go = () => { for (const e of ["pointerdown", "touchstart", "keydown"]) window.removeEventListener(e, go); if (want) { if (!playing) start(); else ac(); } };
  for (const e of ["pointerdown", "touchstart", "keydown"]) window.addEventListener(e, go, { once: false });
}
if (typeof document !== "undefined") document.addEventListener("visibilitychange", () => { if (document.hidden) { if (playing) stop(); } else if (want && !playing) start(); });
