/** Tehran-time helpers. Timestamps are stored in UTC; daily/weekly periods are computed in Asia/Tehran. */
const TZ = "Asia/Tehran";
const fmt = new Intl.DateTimeFormat("en-CA", {
  timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit",
  hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
});

function parts(d: Date) {
  const o: Record<string, number> = {};
  for (const p of fmt.formatToParts(d)) if (p.type !== "literal") o[p.type] = Number(p.value);
  return o;
}
const offsetMs = (d: Date) => {
  const p = parts(d);
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(d.getTime() / 1000) * 1000;
};

export function tehranDateKey(d = new Date()): string {
  const p = parts(d);
  return `${p.year}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
}
export function tehranDayStart(d = new Date()): Date {
  const p = parts(d);
  return new Date(Date.UTC(p.year, p.month - 1, p.day) - offsetMs(d));
}
/** Iranian week starts on Saturday. */
export function tehranWeekStart(d = new Date()): Date {
  const p = parts(d);
  const dow = new Date(Date.UTC(p.year, p.month - 1, p.day)).getUTCDay(); // 0=Sun
  const sinceSat = (dow + 1) % 7;
  return new Date(tehranDayStart(d).getTime() - sinceSat * 86400000);
}

export type PeriodKind = "daily" | "weekly" | "lifetime";
export function period(kind: PeriodKind, back = 0, now = new Date()) {
  if (kind === "lifetime") return { start: null as Date | null, end: null as Date | null, key: "lifetime" };
  if (kind === "daily") {
    const s = new Date(tehranDayStart(now).getTime() - back * 86400000);
    return { start: s, end: new Date(s.getTime() + 86400000), key: `daily:${tehranDateKey(new Date(s.getTime() + 3600000 * 12))}` };
  }
  const s = new Date(tehranWeekStart(now).getTime() - back * 7 * 86400000);
  return { start: s, end: new Date(s.getTime() + 7 * 86400000), key: `weekly:${tehranDateKey(new Date(s.getTime() + 3600000 * 12))}` };
}
