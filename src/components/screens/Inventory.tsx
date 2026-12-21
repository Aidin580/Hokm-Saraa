"use client";
import { useEffect, useMemo, useRef, useState } from "react";
import { CATALOG, CatalogItem } from "@/lib/catalog";
import { api } from "@/lib/client";
import { useI18n } from "@/lib/i18n";
import { sfx } from "@/lib/audio";
import { useApp } from "../ctx";
import { Avatar, Coin, ItemPreview, Modal, Spinner, useToast } from "../ui";

/** The five customisable parts of a profile, in display order. Labels reuse the store's tab names. */
const SLOTS = [
  { type: "avatar", label: "avatars", icon: "♟" },
  { type: "frame", label: "frames", icon: "◉" },
  { type: "cardback", label: "cardBacks", icon: "▤" },
  { type: "badge", label: "badges", icon: "✦" },
  { type: "table", label: "tables", icon: "▱" },
] as const;
type SlotType = (typeof SLOTS)[number]["type"];

/** Frames are drawn much larger than their avatar, so their preview avatar is smaller to fit the tile. */
const PREVIEW_SIZE: Record<SlotType, number> = { avatar: 58, frame: 40, cardback: 58, badge: 58, table: 58 };

type TileState = "active" | "owned" | "locked";

/** Ids of the items the player owns (null while loading) and a function to refresh them. */
function useOwnedItems(onError: (e: unknown) => void) {
  const [owned, setOwned] = useState<Set<string> | null>(null);
  const [version, setVersion] = useState(0);
  const onErrorRef = useRef(onError);
  useEffect(() => { onErrorRef.current = onError; });
  useEffect(() => {
    let live = true;
    api<{ owned: string[] }>("/api/store")
      .then((r) => { if (live) setOwned(new Set(r.owned)); })
      .catch((e) => { if (live) { onErrorRef.current(e); setOwned((prev) => prev ?? new Set()); } });
    return () => { live = false; };
  }, [version]);
  return [owned, () => setVersion((v) => v + 1)] as const;
}

const tileState = (id: string, equipped: Set<string>, owned: Set<string> | null): TileState =>
  equipped.has(id) ? "active" : owned?.has(id) ? "owned" : "locked";

export function InventoryModal({ onClose }: { onClose: () => void }) {
  const { t, lang } = useI18n();
  const { me, refresh, err } = useApp();
  const toast = useToast();
  const [slot, setSlot] = useState<SlotType>("avatar");
  const [busy, setBusy] = useState<string | null>(null);
  const [owned, reload] = useOwnedItems((e) => toast(err(e), "err"));

  const equipped = useMemo(
    () => new Set<string>(me ? [me.avatar, me.frame, me.cardBack, me.tableSkin, ...me.badges] : []),
    [me],
  );
  // Equipped first, then owned, then locked; the catalog order is kept inside each group.
  const items = useMemo(() => {
    const rank: Record<TileState, number> = { active: 0, owned: 1, locked: 2 };
    return CATALOG.filter((i) => i.type === slot)
      .map((item) => ({ item, state: tileState(item.id, equipped, owned) }))
      .sort((a, b) => rank[a.state] - rank[b.state]);
  }, [slot, equipped, owned]);

  /** Selecting equips an item; selecting a worn badge takes it off again (badges are the only multi-select slot). */
  async function pick(item: CatalogItem, state: TileState) {
    if (busy || state === "locked") return;
    if (state === "active" && item.type !== "badge") return;
    setBusy(item.id);
    try {
      await api("/api/store", { action: state === "active" ? "unequip" : "equip", itemId: item.id });
      sfx.click();
      await refresh();
      reload();
      toast(t("loadoutUpdated"), "ok");
    } catch (e) {
      toast(err(e), "err");
      sfx.error();
    } finally {
      setBusy(null);
    }
  }

  if (!me) return null;
  const itemName = (i: CatalogItem) => (lang === "fa" ? i.fa : i.en);
  const statusText = (i: CatalogItem, s: TileState) => (s === "active" ? t("equipped") : s === "owned" ? t("equip") : i.price ? null : t("locked"));

  return (
    <Modal title={t("collection")} onClose={onClose} wide sheet>
      <div className="coll-owner">
        <Avatar avatar={me.avatar} frame={me.frame} size={48} />
        <div className="min-w-0 text-start">
          <div className="truncate text-sm font-extrabold">{me.username}</div>
          <div className="coll-hint">{t("loadoutHint")}</div>
        </div>
      </div>

      {/* Each tab is also a loadout slot: it shows what is currently worn there. */}
      <nav className="coll-slots" aria-label={t("loadout")}>
        {SLOTS.map((s) => {
          const worn = CATALOG.find((i) => i.type === s.type && equipped.has(i.id));
          return (
            <button key={s.type} type="button" aria-pressed={slot === s.type} data-on={slot === s.type} onClick={() => { sfx.click(); setSlot(s.type); }}>
              <span className="coll-worn" aria-hidden="true">
                {worn ? <span><ItemPreview item={worn} size={PREVIEW_SIZE[s.type]} /></span> : s.icon}
              </span>
              <span className="coll-slot-name">{t(s.label)}</span>
            </button>
          );
        })}
      </nav>

      <div key={slot} className="coll-scroll">
      {!owned ? <Spinner /> : (
        <div className="coll-grid">
          {items.map(({ item, state }) => (
            <button key={item.id} type="button" className="coll-tile" data-state={state} disabled={state === "locked" || busy !== null} aria-pressed={state === "active"} onClick={() => pick(item, state)}>
              <span className="coll-mark" aria-hidden="true">{state === "active" ? "✓" : state === "locked" ? "🔒" : ""}</span>
              <span className="coll-stage"><ItemPreview item={item} size={PREVIEW_SIZE[slot]} /></span>
              <span className="coll-name">{itemName(item)}</span>
              <span className="coll-status">{statusText(item, state) ?? <span className="inline-flex items-center gap-1">{item.price} <Coin size={11} /></span>}</span>
              {busy === item.id && <span className="coll-busy">…</span>}
            </button>
          ))}
        </div>
      )}

      <p className="coll-note">{slot === "badge" ? `${t("badgeSlots")} ` : ""}{t("collectionNote")}</p>
      </div>
    </Modal>
  );
}
