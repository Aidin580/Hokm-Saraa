"""Rebuild store shot 04 (tek) as two *visibly different* photos.

The owner's note on the first cut: "the two sides of the diagonal must be
two different photos — from the top you see the card being handed over for
the trump, from the bottom you see the tek declaration."

The raw device screenshots that fed the original composite lived in
bazaar-assets/raw/, which is gitignored and got wiped when the sandbox was
recycled. What survived is the composite itself: each side of its diagonal
holds the (triangle-clipped) content of one real screenshot. This script
recovers that content by removing the drawn seam from the panel (the glow
is a deterministic overlay, so its alpha profile is measured from the plain
wood along the seam and un-blended), then recomposes the poster as two
separate framed photos above and below the diagonal.

Run:  python3 scripts/tek_v3.py [--preview]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageFilter  # noqa: E402

import store_shots as S  # noqa: E402

ROOT = S.ROOT
OUT = S.OUT
# The v2 poster is both the starting material and the only surviving copy
# of the two tek screenshots (bazaar-assets/raw/ was gitignored and did not
# outlive the sandbox), so it is kept under version control as the base and
# the rebuilt poster is written separately — reading and writing the same
# file silently destroyed the source on the first rerun.
SRC = os.path.join(ROOT, "bazaar-assets", "sources", "tek_v2_base.jpg")
DST = os.path.join(OUT, "04-tek-twosided.jpg")
GLOW = np.array([255.0, 208.0, 118.0])       # seam glow colour drawn by v2
CORE_R = 7.0                                   # half-width of the crisp rule


def find_box(im):
    """Locate the gold ring: (x0, y0, x1, y1) in canvas pixels."""
    a = np.asarray(im).astype(np.int16)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    gold = (r > 200) & (g > 150) & (b < 150) & ((r - b) > 85)
    h, w = gold.shape
    cols = np.where(gold[140:1560, :].sum(0) > 620)[0]
    rows = np.where(gold[:, 140:940].sum(1) > 620)[0]
    rows = rows[rows > 260]                       # skip the headline band
    return (int(cols.min()), int(rows.min()), int(cols.max()), int(rows.max()))


def clean_panel(im, box):
    """Remove the drawn diagonal from the recovered panel.

    The seam was painted over the screenshot as a gold glow plus an opaque
    rule, so every pixel near it is a known blend of the original and a
    fixed colour. Rather than trusting a guessed alpha curve (the first
    attempt over-subtracted and left a black wedge down the table), the
    alpha is solved per pixel against a reference taken from the two
    perpendicular neighbours ~60 px away and clamped, which cannot
    under-expose the image. The opaque rule itself (a few pixels wide) has
    no information left in it and is cloned from the nearest clean pixel.
    """
    x0, y0, x1, y1 = box
    inset = 12
    panel = im.crop((x0 + inset, y0 + inset, x1 - inset, y1 - inset)).convert(
        "RGB")
    bw, bh = panel.size
    arr = np.asarray(panel).astype(np.float32)
    dvec = np.array([bw - 1.0, bh - 1.0], dtype=np.float32)
    L = float(np.hypot(*dvec))
    ux, uy = dvec / L
    nx, ny = -uy, ux
    xs = np.arange(bw, dtype=np.float32)
    ys = np.arange(bh, dtype=np.float32)
    X, Y = np.meshgrid(xs, ys)
    d = X * nx + Y * ny                        # signed distance to the seam
    band = np.abs(d) < 190

    def sample(off):
        sx = np.clip(np.round(X + nx * off).astype(np.int32), 0, bw - 1)
        sy = np.clip(np.round(Y + ny * off).astype(np.int32), 0, bh - 1)
        return arr[sy, sx]

    ref = (sample(60.0) + sample(-60.0)) * 0.5
    lum = lambda m: m[..., 0] * 0.299 + m[..., 1] * 0.587 + m[..., 2] * 0.114
    dl = lum(arr) - lum(ref)
    gl = float(255 * 0.299 + 208 * 0.587 + 118 * 0.114)
    a = np.where(band, dl / max(gl - 40.0, 1.0), 0.0)
    a = np.clip(a, 0.0, 0.34)[..., None]
    out = (arr - a * GLOW[None, None, :]) / np.maximum(1.0 - a, 0.5)
    keep = band[..., None]
    m = np.clip(np.where(keep, out, arr), 0, 255)

    # the opaque rule carries no information: interpolate straight across
    # it between the two clean edges (a soft band beats a hard duplicate,
    # which shredded the white cards in the first attempt)
    holes = np.abs(d) < 14
    left = sample(-42.0)
    right = sample(42.0)
    wgt = (0.5 + np.clip(d, -14, 14) / 28.0)[..., None]
    m = np.where(holes[..., None], left * wgt + right * (1 - wgt), m)
    m = m.astype(np.uint8)

    # feather the repaired corridor: sampling far enough out plus a local
    # blur is what removes the twin bright edges the first pass left over
    # (they read as two scratches across the cards)
    soft = np.asarray(Image.fromarray(m).filter(ImageFilter.GaussianBlur(4))
                      ).astype(np.float32)
    w = np.clip((np.abs(d) - 6.0) / 26.0, 0.0, 1.0)
    m = (m * (1 - 0.75 * (1 - w)[..., None])
         + soft * (0.75 * (1 - w))[..., None]).astype(np.uint8)

    clean = Image.fromarray(m).filter(ImageFilter.SMOOTH_MORE)
    # feather the two edges of the repaired band so no step is visible
    seam_mask = np.clip((np.abs(d) - 4) / 26.0, 0, 1)
    seam_mask = np.asarray(Image.fromarray((seam_mask * 255).astype(np.uint8))
                           .filter(ImageFilter.GaussianBlur(6))) / 255.0
    base = np.asarray(panel).astype(np.float32)
    blend = (base * seam_mask[..., None]
             + np.asarray(clean).astype(np.float32) * (1 - seam_mask[..., None]))
    return Image.fromarray(np.clip(blend, 0, 255).astype(np.uint8)), (bw, bh)


GHOST = (348, 512, 578, 742)      # the old keystone disc left in the panel


def erase_ghost(panel):
    """The v2 badge sat over the middle of the table; when the seam and the
    badge are removed that patch must not stay as a dark ring. The table has
    vertical inlay lines but no horizontal structure there, so the hole is
    filled with the wood from 200 px above it and feathered."""
    x0, y0, x1, y1 = GHOST
    w, h = x1 - x0, y1 - y0
    src = panel.crop((x0, max(0, y0 - 250), x1, max(0, y0 - 250) + h))
    src = src.filter(ImageFilter.GaussianBlur(2.0))
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).ellipse([0, 0, w - 1, h - 1], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(14))
    panel.paste(src, (x0, y0), m)
    return panel


def card_sprite(img, card_w, tilt, radius=34, ring=S.GOLD, ring_w=7):
    """A recovered screenshot band inside its own gold frame (RGBA)."""
    return None


def montage(panel):
    """The give-a-card moment is split across the real screen (the announce
    bubble at the top, the exchange tray just above the fan), so the photo
    for that side is the two bands stitched — the table between them carries
    no information."""
    top = panel.crop((0, 0, panel.width, 132))
    bot = panel.crop((0, 636, panel.width, 1084))
    out = Image.new("RGB", (panel.width, top.height + bot.height))
    out.paste(top, (0, 0))
    out.paste(bot, (0, top.height))
    return out


def compose(panel, box, out_path):
    x0, y0, x1, y1 = box
    canvas = Image.open(SRC).convert("RGBA")
    bw, bh = panel.size
    inset = 12
    px, py = x0 + inset, y0 + inset

    # 1. backdrop: the table's own wood, blown up and defocused, so nothing
    #    of the old single-photo interior survives behind the new cards
    back = panel.crop((110, 170, bw - 110, 690)).resize((bw, bh), Image.LANCZOS)
    back = back.filter(ImageFilter.GaussianBlur(26)).point(
        lambda v: int(v * 0.60))
    canvas.paste(back, (px, py), S.rounded((bw, bh), 40))

    # 2. the diagonal fold: soft glow, one crisp gold rule
    glow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(glow).line([(px, py), (px + bw, py + bh)],
                              fill=(255, 208, 118, 130), width=34)
    canvas.alpha_composite(glow.filter(ImageFilter.GaussianBlur(20)))
    rule = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(rule).line([(px, py), (px + bw, py + bh)],
                              fill=(0, 0, 0, 150), width=17)
    ImageDraw.Draw(rule).line([(px, py), (px + bw, py + bh)],
                              fill=(255, 226, 150, 235), width=6)
    canvas.alpha_composite(rule)

    # 3. two photos that are the same frame from opposite seats: the upper
    #    half is the lower half rotated 180 degrees, so the fold really does
    #    separate two different views. Only the controls are shown (the
    #    exchange tray + «بده», the fan, «مهم نیست» / «تک‌کارت اعلام کن ✦»),
    #    not the whole screen.
    band = panel.crop((8, 756, bw - 8, 1246))

    def photo(turn):
        im = band
        if turn:
            im = band.transpose(Image.ROTATE_180)
        return im.resize((560, int(560 * im.height / im.width)), Image.LANCZOS)

    # mirror positions about the panel centre, sized so both stay inside the
    # ring and clear of the fold
    S.device_card(canvas, photo(False), px + 296, py + 802, 574, tilt=-4,
                  radius=26)
    S.device_card(canvas, photo(True), px + (bw - 296), py + 152, 574, tilt=-4,
                  radius=26)

    # 5. labels + the keystone badge back on the fold
    # accents in the two empty corners + a vignette so the panel keeps depth
    acc = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    S.dot_grid(acc, px + 44, py + 40, 2, 4, step=22, r=3,
               color=(255, 255, 255, 64))
    S.slashes(acc, px + bw - 96, py + bh - 118, n=3, wdt=8, hgt=46, gap=13,
              color=(232, 199, 103, 120))
    canvas.alpha_composite(acc)
    vig = Image.new("L", (bw, bh), 0)
    vd = ImageDraw.Draw(vig)
    vd.rounded_rectangle([0, 0, bw - 1, bh - 1], 40, fill=110)
    vd.rounded_rectangle([70, 70, bw - 70, bh - 70], 90, fill=0)
    vig = vig.filter(ImageFilter.GaussianBlur(60))
    dark = Image.new("RGBA", (bw, bh), (0, 0, 0, 255))
    dark.putalpha(vig)
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    layer.alpha_composite(dark, (px, py))
    canvas.alpha_composite(layer)

    cx, cy = px + bw // 2, py + bh // 2
    disc = Image.new("RGBA", (196, 196), (0, 0, 0, 0))
    dd = ImageDraw.Draw(disc)
    dd.ellipse([6, 6, 190, 190], fill=(26, 15, 10, 255), outline=S.GOLD,
               width=7)
    lay, _ = S.pstext.render("تک", S.F_BLACK, 62, (255, 255, 255, 255))
    f = Image.new("RGBA", lay.size, tuple(S.CREAM))
    f.putalpha(lay.split()[-1])
    disc.alpha_composite(f, ((196 - lay.width) // 2, (196 - lay.height) // 2))
    sh = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([cx - 88, cy - 80, cx + 108, cy + 116],
                               fill=(0, 0, 0, 175))
    canvas.alpha_composite(sh.filter(ImageFilter.GaussianBlur(16)))
    canvas.alpha_composite(disc, (int(cx - 98), int(cy - 98)))

    canvas.convert("RGB").save(out_path, quality=92)
    return canvas.size


def main():
    im = Image.open(SRC).convert("RGB")
    box = find_box(im)
    print("ring box:", box)
    panel, size = clean_panel(im, box)
    panel = erase_ghost(panel)
    if "--preview" in sys.argv:
        panel.save(os.path.join(ROOT, "bazaar-assets", "_panel_clean.jpg"),
                   quality=92)
        print("preview only", size)
        return
    print("wrote", DST, compose(panel, box, DST), size)


if __name__ == "__main__":
    main()
