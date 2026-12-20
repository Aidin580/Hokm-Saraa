"use client";
import { useState, type CSSProperties } from "react";

/** Original vector artwork: a traditional Persian coffeehouse where four players sit around a Hokm table.
 *  Pure SVG + CSS animation (no external assets). `lite` = fewer animated parts for in-app screens. */
function Player({ x, y, hat, robe, skin = "#e2b48c", flip = false, mustache = true }: { x: number; y: number; hat: string; robe: string; skin?: string; flip?: boolean; mustache?: boolean }) {
  return (
    <g transform={`translate(${x} ${y}) scale(${flip ? -1 : 1} 1)`}>
      <path d="M-34 60 Q-36 8 0 6 Q36 8 34 60 Z" fill={robe} />
      <path d="M-34 60 Q-36 8 0 6 Q36 8 34 60 Z" fill="url(#shade)" />
      <rect x="-5" y="-2" width="10" height="12" rx="4" fill={skin} />
      <circle cx="0" cy="-16" r="17" fill={skin} />
      <path d={hat} fill="#3a2418" />
      {mustache && <path d="M-10 -8 Q0 -2 10 -8 Q4 -12 0 -9 Q-4 -12 -10 -8Z" fill="#241510" />}
      <circle cx="-6" cy="-17" r="1.6" fill="#1a0f0a" /><circle cx="6" cy="-17" r="1.6" fill="#1a0f0a" />
      <g className="sc-cards" style={{ transformOrigin: "0px 34px" }}>
        {[-18, -9, 0, 9, 18].map((r, i) => <rect key={i} x="-7" y="18" width="14" height="20" rx="2" fill="#fbf7ea" stroke="#b89a5a" strokeWidth=".6" transform={`rotate(${r} 0 40)`} />)}
      </g>
      <circle cx="-22" cy="40" r="5" fill={skin} /><circle cx="22" cy="40" r="5" fill={skin} />
    </g>
  );
}

function Lantern({ x, len, delay }: { x: number; len: number; delay: number }) {
  return (
    <g className="sc-swing" style={{ transformOrigin: `${x}px 0px`, animationDelay: `${delay}s` }}>
      <line x1={x} y1="0" x2={x} y2={len} stroke="#c9a24a" strokeWidth="1.5" />
      <path d={`M${x - 14} ${len + 6} L${x + 14} ${len + 6} L${x + 10} ${len} L${x - 10} ${len} Z`} fill="#b8862b" />
      <path d={`M${x - 14} ${len + 6} Q${x - 22} ${len + 34} ${x} ${len + 48} Q${x + 22} ${len + 34} ${x + 14} ${len + 6} Z`} fill="#ffcf6b" className="sc-flicker" style={{ animationDelay: `${delay}s` }} />
      <path d={`M${x - 14} ${len + 6} Q${x - 22} ${len + 34} ${x} ${len + 48} Q${x + 22} ${len + 34} ${x + 14} ${len + 6} Z`} fill="none" stroke="#7a4f12" strokeWidth="2" />
      <circle cx={x} cy={len + 28} r="34" fill="url(#glow)" className="sc-flicker" style={{ animationDelay: `${delay}s` }} />
    </g>
  );
}

export function CoffeehouseScene({ lite = false, className = "", style }: { lite?: boolean; className?: string; style?: CSSProperties }) {
  const stars = [[130, 150], [160, 190], [205, 140], [240, 175], [265, 135], [150, 240], [225, 230], [185, 280], [255, 270], [120, 300]];
  return (
    <svg viewBox="0 0 390 844" preserveAspectRatio="xMidYMid slice" className={className} style={style} aria-hidden="true">
      <defs>
        <linearGradient id="wall" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#1d2358" /><stop offset=".6" stopColor="#141a42" /><stop offset="1" stopColor="#0b0f2a" /></linearGradient>
        <linearGradient id="night" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#0a1445" /><stop offset="1" stopColor="#3a4aa8" /></linearGradient>
        <linearGradient id="carpet" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#7d1f2d" /><stop offset="1" stopColor="#4a0f1a" /></linearGradient>
        <linearGradient id="shade" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor="#fff" stopOpacity=".12" /><stop offset="1" stopColor="#000" stopOpacity=".35" /></linearGradient>
        <radialGradient id="glow"><stop offset="0" stopColor="#ffd778" stopOpacity=".55" /><stop offset="1" stopColor="#ffd778" stopOpacity="0" /></radialGradient>
        <radialGradient id="vig" cx=".5" cy=".5" r=".75"><stop offset=".55" stopColor="#000" stopOpacity="0" /><stop offset="1" stopColor="#000" stopOpacity=".6" /></radialGradient>
        <pattern id="tile" width="40" height="40" patternUnits="userSpaceOnUse">
          <path d="M20 2 L25 15 L38 20 L25 25 L20 38 L15 25 2 20 L15 15 Z" fill="none" stroke="#e8c767" strokeWidth=".8" opacity=".35" />
          <circle cx="20" cy="20" r="3" fill="#e8c767" opacity=".18" />
        </pattern>
        <pattern id="rug" width="24" height="24" patternUnits="userSpaceOnUse"><path d="M12 2 L22 12 L12 22 L2 12 Z" fill="none" stroke="#e8c767" strokeWidth="1" opacity=".35" /></pattern>
      </defs>

      <rect width="390" height="844" fill="url(#wall)" />
      <rect width="390" height="560" fill="url(#tile)" />
      {/* window niche */}
      <path d="M95 430 V210 Q95 110 195 110 Q295 110 295 210 V430 Z" fill="#6b4a1e" />
      <path d="M105 430 V212 Q105 122 195 122 Q285 122 285 212 V430 Z" fill="url(#night)" />
      {stars.map(([sx, sy], i) => <circle key={i} cx={sx} cy={sy} r={i % 3 ? 1.2 : 1.8} fill="#fff" className="sc-twinkle" style={{ animationDelay: `${(i * 0.37).toFixed(2)}s` }} />)}
      <path d="M232 160 a22 22 0 1 0 14 38 a17 17 0 1 1 -14 -38z" fill="#fff2b8" />
      <path d="M105 430 V372 Q125 352 140 372 Q150 330 165 372 L165 430Z M215 430 V380 Q235 340 255 380 V430 Z M258 430 V366 Q270 350 285 366 V430Z" fill="#0b1236" />
      <rect x="146" y="318" width="6" height="56" fill="#0b1236" /><path d="M143 318 L149 300 L155 318Z" fill="#0b1236" />
      <path d="M195 122 V430 M105 276 H285" stroke="#6b4a1e" strokeWidth="3" />
      <path d="M95 430 V210 Q95 110 195 110 Q295 110 295 210 V430" fill="none" stroke="#e8c767" strokeWidth="3" opacity=".8" />
      {/* beam */}
      <rect width="390" height="16" fill="#3a2410" /><rect y="16" width="390" height="3" fill="#e8c767" opacity=".7" />
      <Lantern x={46} len={60} delay={0} /><Lantern x={195} len={30} delay={.8} /><Lantern x={344} len={74} delay={1.6} />
      {/* shelf + samovar */}
      <rect x="296" y="470" width="94" height="8" fill="#3a2410" /><rect x="296" y="478" width="94" height="3" fill="#e8c767" opacity=".5" />
      <g transform="translate(338 410)">
        <ellipse cx="0" cy="40" rx="22" ry="5" fill="#000" opacity=".25" />
        <path d="M-18 40 Q-26 10 -10 -8 L10 -8 Q26 10 18 40Z" fill="#c9962f" /><path d="M-18 40 Q-26 10 -10 -8 L10 -8 Q26 10 18 40Z" fill="url(#shade)" />
        <rect x="-8" y="-14" width="16" height="7" rx="2" fill="#e8c767" /><circle cx="0" cy="-18" r="4" fill="#e8c767" />
        <rect x="18" y="14" width="10" height="4" rx="2" fill="#c9962f" />
        {!lite && [0, 1, 2].map((i) => <path key={i} d={`M${-4 + i * 4} -22 q-6 -12 0 -22 q6 -10 0 -20`} stroke="#fff" strokeWidth="2.2" fill="none" strokeLinecap="round" opacity=".35" className="sc-steam" style={{ animationDelay: `${i * .7}s` }} />)}
      </g>
      <g><rect x="312" y="456" width="14" height="14" rx="3" fill="#f3efe0" /><rect x="352" y="456" width="14" height="14" rx="3" fill="#f3efe0" /></g>
      {/* floor / rug */}
      <path d="M0 560 H390 V844 H0 Z" fill="url(#carpet)" />
      <path d="M0 560 H390 V844 H0 Z" fill="url(#rug)" />
      <path d="M0 560 H390" stroke="#e8c767" strokeWidth="3" opacity=".6" />
      <path d="M-30 844 L50 580 H340 L420 844" fill="none" stroke="#e8c767" strokeWidth="2.5" opacity=".45" />
      {/* players */}
      <Player x={195} y={590} hat="M-17 -22 Q0 -46 17 -22 Q0 -30 -17 -22Z" robe="#2f6f78" />
      <Player x={70} y={668} hat="M-17 -22 Q0 -34 17 -22 L17 -30 Q0 -44 -17 -30Z" robe="#8a3b2e" skin="#d9a679" />
      <Player x={320} y={668} hat="M-17 -22 Q0 -50 17 -22 Q0 -32 -17 -22Z" robe="#4b3a7a" skin="#c99468" flip />
      {/* table */}
      <ellipse cx="195" cy="700" rx="122" ry="48" fill="#2a170a" />
      <ellipse cx="195" cy="694" rx="118" ry="44" fill="#5e3a1a" />
      <ellipse cx="195" cy="692" rx="104" ry="37" fill="#1c6b4b" />
      <ellipse cx="195" cy="692" rx="104" ry="37" fill="none" stroke="#e8c767" strokeWidth="1.5" opacity=".6" />
      {[[168, 686, -12], [195, 680, 4], [222, 688, 14], [196, 698, -4]].map(([cx, cy, r], i) => (
        <rect key={i} x={cx - 9} y={cy - 13} width="18" height="26" rx="2.5" fill="#fbf7ea" stroke="#b89a5a" strokeWidth=".7" transform={`rotate(${r} ${cx} ${cy})`} className={lite ? "" : "sc-card"} style={{ animationDelay: `${i * .6}s`, transformOrigin: `${cx}px ${cy}px` }} />
      ))}
      <Player x={195} y={760} hat="M-17 -22 Q0 -40 17 -22 Q0 -29 -17 -22Z" robe="#9a7b2a" skin="#dcb089" />
      {/* tea glass + dates */}
      <g transform="translate(262 704)"><path d="M-6 -8 H6 L4 8 H-4Z" fill="#c96a1e" opacity=".85" /><path d="M-6 -8 H6" stroke="#f3efe0" strokeWidth="1.5" /></g>
      {!lite && Array.from({ length: 10 }).map((_, i) => <circle key={i} cx={30 + i * 36} cy={820} r={1.6 + (i % 3)} fill="#ffd778" className="sc-rise" style={{ animationDelay: `${(i * .8) % 6}s`, animationDuration: `${6 + (i % 4)}s` }} />)}
      <rect width="390" height="844" fill="url(#vig)" />
    </svg>
  );
}

/** Photo backdrop: if /art/<name> exists it covers the vector fallback; warm flicker + steam + dust are layered on top. */
export function ArtImage({ name = "bg-coffeehouse", lite = false, className = "" }: { name?: string; lite?: boolean; className?: string }) {
  const [ok, setOk] = useState(true);
  const [vid, setVid] = useState(!lite);
  return (
    <div className={`${className.includes("absolute") ? "" : "relative"} overflow-hidden ${className}`}>
      <CoffeehouseScene lite className="absolute inset-0 h-full w-full" />
      {ok && (
        // eslint-disable-next-line @next/next/no-img-element
        <img src={`/art/${name}.jpg`} alt="" onError={() => setOk(false)} className="absolute inset-0 h-full w-full object-cover" draggable={false} />
      )}
      {ok && vid && (
        <video src={`/art/${name}.mp4`} poster={`/art/${name}.jpg`} autoPlay muted loop playsInline preload="auto" onError={() => setVid(false)} className="absolute inset-0 h-full w-full object-cover" />
      )}
    </div>
  );
}

/** Fixed full-screen backdrop for non-match screens. */
export function SceneBg({ dim = 0.55 }: { dim?: number }) {
  return (
    <div className="pointer-events-none fixed inset-0 z-0 overflow-hidden" aria-hidden="true">
      <ArtImage lite className="h-full w-full" />
      <div className="absolute inset-0" style={{ background: `linear-gradient(180deg, rgba(18,9,4,${dim - 0.2}) 0%, rgba(18,9,4,${dim - 0.05}) 55%, rgba(18,9,4,${dim + 0.2}) 100%)` }} />
    </div>
  );
}
