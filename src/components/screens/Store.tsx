"use client";
import { useEffect, useState } from "react";
import { CATALOG, COIN_PACKS, CatalogItem, ITEM_MAP } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n";
import { api } from "@/lib/client";
import { sfx } from "@/lib/audio";
import { AdBanner, Avatar, Coin, ItemPreview, Modal, Screen, Segmented, useToast } from "../ui";
import { useApp } from "../ctx";

type Tab = "items" | "packs" | "bundles";
const TYPES: { v: CatalogItem["type"]; l: string }[] = [
  { v: "avatar", l: "avatars" }, { v: "frame", l: "frames" }, { v: "cardback", l: "cardBacks" }, { v: "badge", l: "badges" }, { v: "table", l: "tables" },
];

export function Store() {
  const { t, n, lang } = useI18n();
  const { me, go, refresh, err } = useApp();
  const toast = useToast();
  const [tab, setTab] = useState<Tab>("items");
  const [type, setType] = useState<CatalogItem["type"]>("avatar");
  const [owned, setOwned] = useState<Set<string>>(new Set());
  const [sel, setSel] = useState<CatalogItem | null>(null);
  const load = () => api<{ owned: string[] }>("/api/store").then((r) => setOwned(new Set(r.owned))).catch(() => {});
  useEffect(() => { load(); }, []);
  if (!me) return null;
  const equippedIds = new Set([me.avatar, me.frame, me.cardBack, me.tableSkin, ...me.badges]);
  const name = (i: CatalogItem) => (lang === "fa" ? i.fa : i.en);

  async function doAct(action: string, item: CatalogItem) {
    try { await api("/api/store", { action, itemId: item.id }); if (action === "buy") sfx.coin(); else sfx.click(); await Promise.all([refresh(), load()]); if (action === "buy") toast(t("owned"), "ok"); }
    catch (e) { toast(err(e), "err"); sfx.error(); }
  }
  const price = (p: number) => <span className="inline-flex items-center gap-1 font-black text-[var(--gold)]">{n(p)} <Coin size={14} /></span>;

  const items = CATALOG.filter((i) => i.type === type);
  return (
    <Screen title={t("store")} onBack={() => go({ name: "home" })} right={<div className="chip flex items-center gap-1 font-bold text-[var(--gold)]"><Coin />{n(me.coins)}</div>}>
      <div className="store-heading mb-3">
        <div className="store-heading-copy"><span className="store-kicker">HOKM SARAA · BAZAAR</span><h2>{lang === "fa" ? "گنجینه‌ی حکم‌سرا" : "The Bazaar"}</h2><p>{lang === "fa" ? "ظاهر دلخواهت را برای دورهمی بعدی انتخاب کن." : "Make your next gathering your own."}</p></div>
        <div className="store-balance"><Coin size={19}/><strong>{n(me.coins)}</strong><small>{lang === "fa" ? "سکه" : "COINS"}</small></div>
      </div>
      <div className="store-tabs"><Segmented value={tab} onChange={setTab} options={[{ v: "items", label: t("items") }, { v: "packs", label: t("coinPacks") }, { v: "bundles", label: t("bundles") }]} /></div>
      {tab === "items" && (
        <>
          <div className="no-scrollbar my-3 flex gap-2 overflow-x-auto pb-1">
            {TYPES.map((x) => <button key={x.v} onClick={() => { sfx.click(); setType(x.v); }} className={`chip shrink-0 !px-3 !py-1.5 text-sm font-bold ${type === x.v ? "!bg-[var(--gold)] !text-[#2a1d00]" : ""}`}>{t(x.l)}</button>)}
          </div>
          <div className="store-section-label"><span>{lang === "fa" ? "مجموعه‌ی انتخاب‌شده" : "CURATED COLLECTION"}</span><i>{n(items.length)} {lang === "fa" ? "آیتم" : "ITEMS"}</i></div>
          <div className="grid grid-cols-2 gap-3">
            {items.map((i) => (
              <button key={i.id} onClick={() => { sfx.click(); setSel(i); }} className={`store-item-card anim-pop ${equippedIds.has(i.id) ? "is-equipped" : ""}`}>
                <div className={`store-item-stage stage-${i.type}`}><span className={`store-rarity rarity-${i.rarity}`}>{lang === "fa" ? ({common:"معمولی",rare:"کمیاب",epic:"حماسی",legendary:"افسانه‌ای"} as const)[i.rarity] : i.rarity}</span><div className="store-item-art"><ItemPreview item={i} size={i.type === "cardback" ? 132 : 80} /></div>{equippedIds.has(i.id) && <span className="store-equipped-mark">✓</span>}</div>
                <div className="store-item-meta"><strong>{name(i)}</strong><div className="store-item-price">{owned.has(i.id) ? <span className="text-[#8ce0a7]">{equippedIds.has(i.id) ? t("equipped") : t("owned")}</span> : i.bundleId ? <span className="text-[#d7c0ff]">{t("exclusive")}</span> : i.price === null ? <span className="text-white/55">{t("reward_only")}</span> : price(i.price)}</div></div>
              </button>
            ))}
          </div>
        </>
      )}
      {tab === "packs" && (
        <div className="mt-3 grid grid-cols-2 gap-3">
          {COIN_PACKS.map((p, i) => (
            <div key={p.id} className="panel anim-pop relative flex flex-col items-center gap-1.5 p-4 text-center">
              {p.discount > 0 && <span className="absolute end-2 top-2 rounded-full bg-[#e5484d] px-2 py-0.5 text-[10px] font-black">{t("off", { n: Math.round(p.discount * 100) })}</span>}
              <div className="text-4xl" style={{ filter: `hue-rotate(${i * 8}deg)` }}>{["🪙", "💰", "💰", "🏺", "🏦", "👑"][i]}</div>
              <div className="flex items-center gap-1 text-xl font-black text-[var(--gold)]">{n(p.coins)}<Coin size={18} /></div>
              {p.discount > 0 && <div className="text-[11px] text-white/40 line-through">{n(p.undiscounted)} {t("toman")}</div>}
              <button className="btn btn-gold mt-1 w-full !py-2 text-sm" onClick={() => api("/api/store", { action: "purchase", productId: p.id }).catch((e) => toast(err(e), "err"))}>{n(p.price)} {t("toman")}</button>
            </div>
          ))}
          <p className="col-span-2 text-center text-xs text-white/50">{t("paymentsOff")}</p>
        </div>
      )}
      {tab === "bundles" && (
        <div className="mt-3 space-y-3">
          {CATALOG.filter((i) => i.type === "bundle").map((b) => (
            <div key={b.id} className="panel anim-pop p-4">
              <div className="mb-3 text-lg font-black text-[var(--gold)]">{name(b)}</div>
              <div className="flex items-end justify-between gap-1">
                {(b.data.items as string[]).map((id) => <div key={id} className="grid place-items-center"><ItemPreview item={ITEM_MAP[id]} size={52} /></div>)}
              </div>
              <div className="mt-3 flex items-center justify-between">
                <span className="text-xs text-white/60">{t("exclusive")}</span>
                <button className="btn btn-gold !py-2 text-sm" onClick={() => api("/api/store", { action: "purchase", productId: b.id }).catch((e) => toast(err(e), "err"))}>{n(b.premiumPrice ?? 0)} {t("toman")}</button>
              </div>
            </div>
          ))}
          <p className="text-center text-xs text-white/50">{t("paymentsOff")}</p>
        </div>
      )}
      <AdBanner placement="store" />
      {sel && (
        <Modal title={name(sel)} onClose={() => setSel(null)}>
          <div className="mb-4 flex flex-col items-center gap-3">
            <div className="text-xs font-bold uppercase tracking-widest text-white/40">{t("preview")}</div>
            {sel.type === "avatar" ? <Avatar2 id={sel.id} frame={me.frame} /> : sel.type === "frame" ? <Avatar2 avatar={me.avatar} id={sel.id} /> : sel.type === "cardback" ? <div className="flex gap-2"><ItemPreview item={sel} size={120} /></div> : <ItemPreview item={sel} size={110} />}
          </div>
          {owned.has(sel.id) ? (
            equippedIds.has(sel.id) ? <button className="btn btn-ghost w-full" onClick={() => doAct("unequip", sel).then(() => setSel(null))}>{t("unequip")}</button>
              : <button className="btn btn-gold w-full" onClick={() => doAct("equip", sel).then(() => setSel(null))}>{t("equip")}</button>
          ) : sel.price !== null && !sel.bundleId ? (
            <button className="btn btn-gold w-full" disabled={me.coins < sel.price} onClick={() => doAct("buy", sel).then(() => setSel(null))}>{me.coins < sel.price ? t("insufficient") : <>{t("buy")} · {price(sel.price)}</>}</button>
          ) : <div className="text-center text-sm text-white/60">{sel.bundleId ? t("exclusive") : t("reward_only")}</div>}
        </Modal>
      )}
    </Screen>
  );
}

function Avatar2({ id, frame, avatar }: { id: string; frame?: string; avatar?: string }) {
  return <Avatar avatar={avatar ?? id} frame={frame ?? id} size={110} />;
}
