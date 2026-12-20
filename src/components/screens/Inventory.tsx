"use client";
import { useEffect, useMemo, useState } from "react";
import { CATALOG, CatalogItem } from "@/lib/catalog";
import { api } from "@/lib/client";
import { useI18n } from "@/lib/i18n";
import { sfx } from "@/lib/audio";
import { useApp } from "../ctx";
import { Avatar, ItemPreview, Modal, Spinner, useToast } from "../ui";

type InventoryTab = "avatar" | "frame" | "cardback" | "badge" | "table";
const TABS: { id: InventoryTab; fa: string; en: string; icon: string }[] = [
  { id: "avatar", fa: "آواتار", en: "Avatars", icon: "♟" },
  { id: "frame", fa: "قاب", en: "Frames", icon: "◉" },
  { id: "cardback", fa: "پشت کارت", en: "Card backs", icon: "▤" },
  { id: "badge", fa: "نشان‌ها", en: "Badges", icon: "✦" },
  { id: "table", fa: "میز", en: "Tables", icon: "▱" },
];

export function InventoryModal({ onClose }: { onClose: () => void }) {
  const { t, lang } = useI18n();
  const { me, refresh, err } = useApp();
  const toast = useToast();
  const [tab, setTab] = useState<InventoryTab>("avatar");
  const [owned, setOwned] = useState<Set<string> | null>(null);
  const [busy, setBusy] = useState("");
  const load = () => api<{ owned: string[] }>("/api/store").then((r) => setOwned(new Set(r.owned))).catch((e) => { toast(err(e), "err"); setOwned(new Set()); });
  useEffect(() => { load(); }, []);
  const equipped = useMemo(() => new Set([me?.avatar, me?.frame, me?.cardBack, me?.tableSkin, ...(me?.badges ?? [])]), [me]);
  const items = CATALOG.filter((item) => item.type === tab);
  const label = (item: CatalogItem) => lang === "fa" ? item.fa : item.en;

  async function equip(item: CatalogItem) {
    if (!owned?.has(item.id) || busy) return;
    setBusy(item.id);
    try {
      await api("/api/store", { action: "equip", itemId: item.id });
      sfx.click();
      await Promise.all([refresh(), load()]);
      toast(lang === "fa" ? "تجهیزات به‌روزرسانی شد" : "Loadout updated", "ok");
    } catch (e) {
      toast(err(e), "err");
      sfx.error();
    } finally { setBusy(""); }
  }

  return (
    <Modal title={lang === "fa" ? "کلکسیون من" : "My Collection"} onClose={onClose} wide>
      <div className="mb-3 rounded-2xl border border-[var(--gold)]/25 bg-black/25 p-3">
        <div className="mb-2 text-center text-[10px] font-bold tracking-[.18em] text-white/45">{lang === "fa" ? "ترکیب فعلی" : "CURRENT LOADOUT"}</div>
        <div className="flex items-center justify-center gap-4">
          <Avatar avatar={me?.avatar ?? "av_fox"} frame={me?.frame ?? "fr_basic"} size={76} />
          <div className="min-w-0 text-start">
            <div className="text-sm font-extrabold">{me?.username}</div>
            <div className="mt-1 text-[11px] text-white/55">{lang === "fa" ? "ظاهر انتخابی تو در بازی" : "Your in-game appearance"}</div>
          </div>
        </div>
      </div>
      <div className="no-scrollbar mb-3 flex gap-1 overflow-x-auto rounded-xl bg-black/25 p-1">
        {TABS.map((item) => (
          <button key={item.id} onClick={() => { sfx.click(); setTab(item.id); }} className={"min-w-0 flex-1 rounded-lg px-2 py-2 text-[11px] font-bold transition " + (tab === item.id ? "bg-[var(--gold)] text-[#2a1d00] shadow" : "text-white/65 hover:bg-white/5")}>
            <span className="mb-0.5 block text-base">{item.icon}</span>{lang === "fa" ? item.fa : item.en}
          </button>
        ))}
      </div>
      {!owned ? <Spinner /> : (
        <div className="grid max-h-[42dvh] grid-cols-3 gap-2 overflow-y-auto pe-1">
          {items.map((item) => {
            const has = owned.has(item.id);
            const active = equipped.has(item.id);
            return (
              <button key={item.id} disabled={!has || busy !== ""} onClick={() => equip(item)} className={"relative flex min-h-28 flex-col items-center justify-between gap-2 rounded-xl border p-2 text-center transition " + (active ? "border-[var(--gold)] bg-[var(--gold)]/12 shadow-[0_0_16px_rgba(232,199,103,.12)]" : has ? "border-white/10 bg-black/25 hover:border-[var(--gold)]/50" : "border-white/5 bg-black/15 opacity-45")}>
                <div className="absolute end-1 top-1 text-[10px]">{active ? "✓" : !has ? "🔒" : ""}</div>
                <div className="mt-2 grid h-16 w-full place-items-center"><ItemPreview item={item} size={58} /></div>
                <span className="w-full truncate text-[11px] font-bold">{label(item)}</span>
                <span className={"text-[10px] font-bold " + (active ? "text-[#8ce0a7]" : has ? "text-white/45" : "text-white/35")}>
                  {active ? (lang === "fa" ? "مجهز" : "Equipped") : has ? (lang === "fa" ? "انتخاب" : "Select") : (lang === "fa" ? "قفل" : "Locked")}
                </span>
                {busy === item.id && <span className="absolute inset-0 grid place-items-center rounded-xl bg-black/65 text-xs">...</span>}
              </button>
            );
          })}
        </div>
      )}
      <p className="mt-3 text-center text-[10px] leading-5 text-white/40">
        {lang === "fa" ? "آیتم‌های قفل‌شده پس از دریافت از فروشگاه، جوایز یا بسته‌ها در اینجا قابل انتخاب می‌شوند." : "Locked items become selectable after you earn or purchase them."}
      </p>
    </Modal>
  );
}
