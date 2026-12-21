"use client";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { ApiError, api } from "@/lib/client";

/** Minimal moderation/admin console. All authorization is enforced by /api/admin (role checks server-side). */
type Row = Record<string, unknown>;
const TABS = ["reports", "users", "announcements", "config", "audit", "suspicious", "integrity"] as const;

const cell = "border-b border-white/10 px-2 py-1.5 text-xs align-top";
const Table = ({ rows, actions }: { rows: Row[]; actions?: (r: Row) => React.ReactNode }) => (
  <div className="overflow-x-auto"><table className="w-full min-w-[640px] text-start" dir="ltr"><thead><tr>{rows[0] && Object.keys(rows[0]).map((k) => <th key={k} className={`${cell} text-[var(--gold)]`}>{k}</th>)}{actions && <th className={cell}>actions</th>}</tr></thead>
    <tbody>{rows.map((r, i) => <tr key={i}>{Object.values(r).map((v, j) => <td key={j} className={cell}>{typeof v === "object" ? JSON.stringify(v) : String(v ?? "")}</td>)}{actions && <td className={cell}>{actions(r)}</td>}</tr>)}</tbody></table></div>
);
export default function AdminPage() {
  const [role, setRole] = useState<string | null>(null);
  const [tab, setTab] = useState<(typeof TABS)[number]>("reports");
  const [data, setData] = useState<unknown>(null);
  const [q, setQ] = useState("");
  const [msg, setMsg] = useState("");
  const [cfgKey, setCfgKey] = useState("minVersion");
  const [cfgVal, setCfgVal] = useState("");
  const [ann, setAnn] = useState({ titleFa: "", titleEn: "", bodyFa: "", bodyEn: "" });

  const load = useCallback(async (t = tab, query = q) => {
    try { setData(await api(`/api/admin?r=${t}${t === "users" ? `&q=${encodeURIComponent(query)}` : ""}`)); }
    catch (e) { setData(null); setMsg(e instanceof ApiError ? e.code : "error"); }
  }, [tab, q]);
  useEffect(() => { api<{ role: string }>("/api/admin?r=me").then((r) => setRole(r.role)).catch(() => setRole("none")); }, []);
  // load() only sets state after an awaited request (async), so this is a safe data-fetch effect.
  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => { if (role === "moderator" || role === "admin") load(tab); }, [tab, role]); // eslint-disable-line react-hooks/exhaustive-deps

  const post = async (body: Record<string, unknown>) => {
    try { await api("/api/admin", body); setMsg("OK"); load(); } catch (e) { setMsg(e instanceof ApiError ? e.code : "error"); }
  };
  if (role === null) return <div className="p-8">…</div>;
  if (role !== "moderator" && role !== "admin") return <div className="p-8 text-center">403 — moderator or administrator role required.<br /><Link className="underline" href="/">Back</Link></div>;
  const rows = ((data as { rows?: Row[] } | null)?.rows ?? []) as Row[];
  const btn = "btn btn-ghost !px-2 !py-1 text-xs";
  return (
    <div className="mx-auto max-w-5xl p-4" dir="ltr">
      <div className="mb-4 flex flex-wrap items-center gap-2"><h1 className="me-4 text-xl font-black text-[var(--gold)]">Hokm Sara · Admin ({role})</h1>
        {TABS.filter((t) => role === "admin" || ["reports", "users", "announcements"].includes(t)).map((t) => <button key={t} onClick={() => { setMsg(""); setTab(t); }} className={`chip !px-3 !py-1.5 text-sm ${tab === t ? "!bg-[var(--gold)] !text-black" : ""}`}>{t}</button>)}
        <Link href="/" className="ms-auto text-xs underline">game</Link></div>
      {msg && <div className="mb-3 rounded bg-black/40 px-3 py-1 text-sm">{msg}</div>}
      <div className="panel p-4">
        {tab === "reports" && <Table rows={rows} actions={(r) => <div className="flex flex-wrap gap-1">{["dismiss", "warning", "restriction", "suspension", "ban"].map((d) => <button key={d} className={btn} onClick={() => post({ action: "reviewReport", reportId: r.id, decision: d, hours: 24, reason: "moderator review" })}>{d}</button>)}</div>} />}
        {tab === "users" && <><div className="mb-3 flex gap-2"><input value={q} onChange={(e) => setQ(e.target.value)} placeholder="public ID or username" className="rounded border border-white/20 bg-black/30 px-2 py-1 text-sm" /><button className={btn} onClick={() => load("users", q)}>search</button></div>
          <Table rows={rows} actions={(r) => <div className="flex flex-wrap gap-1">{["warning", "restriction", "suspension", "ban", "unban"].map((d) => <button key={d} className={btn} onClick={() => post({ action: "sanction", publicId: r.publicId, decision: d, hours: 24, reason: "manual" })}>{d}</button>)}</div>} /></>}
        {tab === "announcements" && <>
          {role === "admin" && <div className="mb-4 grid gap-2 sm:grid-cols-2">{(Object.keys(ann) as (keyof typeof ann)[]).map((k) => <input key={k} placeholder={k} value={ann[k]} onChange={(e) => setAnn({ ...ann, [k]: e.target.value })} className="rounded border border-white/20 bg-black/30 px-2 py-1 text-sm" />)}<button className={btn} onClick={() => post({ action: "announce", ...ann })}>publish</button></div>}
          <Table rows={rows} actions={role === "admin" ? (r) => <button className={btn} onClick={() => post({ action: "toggleAnnouncement", id: r.id, active: !r.active })}>toggle</button> : undefined} /></>}
        {tab === "config" && <><div className="mb-3 flex flex-wrap gap-2"><input value={cfgKey} onChange={(e) => setCfgKey(e.target.value)} className="rounded border border-white/20 bg-black/30 px-2 py-1 text-sm" /><input value={cfgVal} onChange={(e) => setCfgVal(e.target.value)} placeholder='JSON value, e.g. "1.2.0" or 150' className="min-w-64 flex-1 rounded border border-white/20 bg-black/30 px-2 py-1 text-sm" />
          <button className={btn} onClick={() => { try { post({ action: "setConfig", key: cfgKey, value: JSON.parse(cfgVal) }); } catch { setMsg("invalid JSON"); } }}>set</button></div>
          <pre className="max-h-[60vh] overflow-auto text-xs">{JSON.stringify((data as { config?: unknown })?.config, null, 2)}</pre></>}
        {["audit"].includes(tab) && <Table rows={rows} />}
        {(tab === "suspicious" || tab === "integrity") && <pre className="max-h-[70vh] overflow-auto text-xs">{JSON.stringify(data, null, 2)}</pre>}
      </div>
    </div>
  );
}
