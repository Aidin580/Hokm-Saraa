# Card theme artwork prompts (for ChatGPT)

Regenerate the artwork of every card theme (7 designed themes + the plain
default) with ChatGPT. The game draws pips, corner indices and face letters
in code (exact vector shapes), so AI only makes the decorative artwork:

- **back** = full card-back design
- **front plate** = decorative border frame with a completely blank cream
  center (pips/letters are drawn by the app on top)

## How to use

1. Start a new ChatGPT chat.
2. Paste the **master prompt** below.
3. Add the **theme parameters** line for one theme (from the table).
4. ChatGPT writes/runs Python (Pillow), produces the two PNGs and gives
   you a zip. Repeat per theme (one chat per theme is fine).
5. Send the zips back — they get converted to WebP and placed at
   `native/assets/cardbacks/<id>.webp` and `native/assets/cardfronts/<id>.webp`.

## Master prompt (paste this, then add one theme line)

```
You are generating card artwork for a mobile card game. Use Python
(Pillow) in the code interpreter — draw/composite everything with code
so the dimensions are exact. Do NOT use an image-generation model for
text, letters or pips (the game draws those itself in code).

For the theme I specify, create exactly 2 PNG files at 512x727 px,
put them in a zip named <id>.zip and give me the download link.

1) back_<id>.png — full card back:
- Base: smooth diagonal gradient, color1 (top-left) -> color2 (bottom-right).
- Pattern: subtle repeating motif (per theme) in the accent color at
  ~12% opacity over the whole back.
- Border: ornate double inset frame (24px and 40px from the edge) in
  the accent color, with corner ornaments in the theme motif.
- Center: one large motif emblem (per theme) in the accent color,
  ~45% of card width, vertically centered.
- No text, no letters, no numbers anywhere.

2) front_<id>.png — front plate, BORDER FRAME ONLY:
- Cream background #FCFAF4.
- Decorative border band ~46px wide on all edges: same gradient,
  motif and corner ornaments as the back.
- The center (middle ~65% of the card) must be COMPLETELY blank
  cream: no pips, no letters, no numbers, no symbols. A very faint
  watermark of the emblem at 6-8% opacity is allowed.
- Thin accent hairline where the border meets the blank center.

Before zipping, verify both files are exactly 512x727 px.
Theme parameters: <PASTE ONE LINE FROM THE TABLE BELOW>
```

## Theme parameters (one line each)

| # | id | Theme | color1 | color2 | accent | Motif / pattern | Center emblem |
|---|----|-------|--------|--------|--------|-----------------|---------------|
| 0 | `plain` (default, already built-in) | Plain ساده | `#0F4C3A` | `#062A20` | `#E8C767` | none — flat solid gradient, no pattern | simple spade |
| 1 | `cb_classic` | Emerald Royal زمرد سلطنتی | `#0F4C3A` | `#062A20` | `#E8C767` | interlocking arabesque vines, gold filigree | eight-point star / diamond lattice |
| 2 | `cb_royal` | Royal Crimson سرخ شاهی | `#7F1D1D` | `#2A0A0A` | `#FCD34D` | baroque gold filigree, crowned corners | royal crown |
| 3 | `cb_persian` | Persian Miniature نگارستان | `#1E3A8A` | `#0B1739` | `#67E8F9` | Persian miniature florals (gol-o-morgh arabesque) | mandala medallion |
| 4 | `cb_midnight` | Nebula کهکشان | `#1E1B4B` | `#020617` | `#C4B5FD` | starfield with soft nebula clouds | crescent moon |
| 5 | `cb_sunset` | Aurora Dusk شفق | `#C2410C` | `#4C0519` | `#FDE68A` | flowing aurora waves and stars | sun with rays |
| 6 | `cb_shah` | Persepolis تخت جمشید | `#78350F` | `#1C0A00` | `#FDE047` | Persepolis column capitals and relief geometry | winged disk (Faravahar) |
| 7 | `cb_pari` | Crystal Garden باغ بلورین | `#581C87` | `#1E0636` | `#F5D0FE` | crystal blossoms and petals | crystal flower / snowflake |

Example theme line to append to the master prompt:

```
Theme parameters: id=cb_royal, color1=#7F1D1D, color2=#2A0A0A,
accent=#FCD34D, motif=baroque gold filigree with crowned corners,
emblem=royal crown.
```

## Notes

- The plain default (row 0) is already built into the app — generate it
  only if you want a different plain look.
- Front plates must stay blank in the center: the app draws the exact
  pip layouts, corner indices and J/Q/K art on top.
- Backs are shown at small sizes in fans/piles, so bold borders and a
  clear center emblem read best.
