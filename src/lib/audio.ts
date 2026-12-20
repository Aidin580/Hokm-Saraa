"use client";
/** Original synthesized sound effects (WebAudio) — no third-party audio assets. */
let ctx: AudioContext | null = null;
let enabled = true;
let volume = 0.7;
export const setAudio = (on: boolean, vol: number) => { enabled = on; volume = vol; };

export function ac() {
  if (typeof window === "undefined") return null;
  if (!ctx) {
    const C = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!C) return null;
    ctx = new C();
  }
  if (ctx.state === "suspended") ctx.resume().catch(() => {});
  return ctx;
}

function tone(freq: number, dur: number, type: OscillatorType = "sine", gain = 0.2, delay = 0, slide = 0) {
  const c = ac();
  if (!c || !enabled || volume <= 0) return;
  const t0 = c.currentTime + delay;
  const o = c.createOscillator();
  const g = c.createGain();
  o.type = type;
  o.frequency.setValueAtTime(freq, t0);
  if (slide) o.frequency.exponentialRampToValueAtTime(Math.max(30, freq + slide), t0 + dur);
  g.gain.setValueAtTime(0.0001, t0);
  g.gain.exponentialRampToValueAtTime(gain * volume, t0 + 0.01);
  g.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
  o.connect(g).connect(c.destination);
  o.start(t0);
  o.stop(t0 + dur + 0.02);
}
function noise(dur: number, gain = 0.15, delay = 0, hp = 1500) {
  const c = ac();
  if (!c || !enabled || volume <= 0) return;
  const n = Math.floor(c.sampleRate * dur);
  const buf = c.createBuffer(1, n, c.sampleRate);
  const d = buf.getChannelData(0);
  for (let i = 0; i < n; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / n);
  const s = c.createBufferSource();
  s.buffer = buf;
  const f = c.createBiquadFilter();
  f.type = "highpass";
  f.frequency.value = hp;
  const g = c.createGain();
  g.gain.value = gain * volume;
  s.connect(f).connect(g).connect(c.destination);
  s.start(c.currentTime + delay);
}

export const sfx = {
  click: () => tone(520, 0.06, "triangle", 0.12),
  deal: () => { for (let i = 0; i < 5; i++) noise(0.05, 0.12, i * 0.07, 2500); },
  play: () => { noise(0.07, 0.2, 0, 1200); tone(180, 0.08, "sine", 0.12, 0, -60); },
  collect: () => { noise(0.18, 0.12, 0, 800); tone(330, 0.15, "triangle", 0.08, 0.02, 120); },
  trump: () => { tone(392, 0.14, "triangle", 0.18); tone(523, 0.2, "triangle", 0.18, 0.1); },
  turn: () => tone(740, 0.07, "sine", 0.08),
  hand: () => { tone(440, 0.12, "triangle", 0.15); tone(554, 0.12, "triangle", 0.15, 0.1); tone(659, 0.22, "triangle", 0.15, 0.2); },
  win: () => [523, 659, 784, 1047].forEach((f, i) => tone(f, 0.28, "triangle", 0.2, i * 0.13)),
  lose: () => [392, 349, 311, 262].forEach((f, i) => tone(f, 0.3, "sawtooth", 0.08, i * 0.16)),
  coin: () => { tone(988, 0.08, "square", 0.08); tone(1319, 0.22, "square", 0.08, 0.07); },
  error: () => tone(160, 0.18, "sawtooth", 0.12),
};
