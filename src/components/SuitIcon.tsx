import type { CSSProperties } from "react";
import type { Suit } from "@/lib/hokm/engine";

/**
 * Card-suit icons: Material Design Icons "cards-spade / cards-heart / cards-diamond / cards-club"
 * (Pictogrammers, Apache-2.0 — see THIRD_PARTY_LICENSES.md). One icon family, one 24×24 grid,
 * so all four suits have consistent weight and optical size on every device (no font dependency).
 */
export const SUIT_PATH: Record<Suit, string> = {
  S: "M12,2C9,7 4,9 4,14C4,16 6,18 8,18C9,18 10,18 11,17C11,17 11.32,19 9,22H15C13,19 13,17 13,17C14,18 15,18 16,18C18,18 20,16 20,14C20,9 15,7 12,2Z",
  H: "M12,21.35L10.55,20.03C5.4,15.36 2,12.27 2,8.5C2,5.41 4.42,3 7.5,3C9.24,3 10.91,3.81 12,5.08C13.09,3.81 14.76,3 16.5,3C19.58,3 22,5.41 22,8.5C22,12.27 18.6,15.36 13.45,20.03L12,21.35Z",
  D: "M19,12L12,22L5,12L12,2",
  C: "M12,2C14.3,2 16.3,4 16.3,6.2C16.21,8.77 14.34,9.83 14.04,10C15.04,9.5 16.5,9.5 16.5,9.5C19,9.5 21,11.3 21,13.8C21,16.3 19,18 16.5,18C16.5,18 15,18 13,17C13,17 12.7,19 15,22H9C11.3,19 11,17 11,17C9,18 7.5,18 7.5,18C5,18 3,16.3 3,13.8C3,11.3 5,9.5 7.5,9.5C7.5,9.5 8.96,9.5 9.96,10C9.66,9.83 7.79,8.77 7.7,6.2C7.7,4 9.7,2 12,2Z",
};

export function SuitIcon({ suit, size = "1em", className, style }: { suit: Suit; size?: number | string; className?: string; style?: CSSProperties }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="currentColor" aria-hidden="true" focusable="false" className={className} style={{ display: "block", ...style }}>
      <path d={SUIT_PATH[suit]} />
    </svg>
  );
}

/** URL-encoded SVG data URI of a suit (for CSS mask-image). */
export const suitMaskUrl = (suit: Suit) =>
  `url("data:image/svg+xml,${encodeURIComponent(`<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path d='${SUIT_PATH[suit]}'/></svg>`)}")`;
