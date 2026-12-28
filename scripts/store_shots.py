"""Bazaar / Google-Play store-shot compositor for حکم‌سرا.

Design language (owner references, Dec 28): designed canvas instead of a
raw phone grab — big Persian display type with a gold gradient, the
screenshot inside a rounded "device card" with a gold ring and shadow,
overlapping brand decorations (logo, avatars, suits), dot grids and
slash accents. Every layout is generated from the raw screenshots in
bazaar-assets/raw/ so the set can be rebuilt when the UI changes.

Run:  python3 scripts/store_shots.py [--only home,online,tek,zir,Trump]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from PIL import Image, ImageDraw, ImageFilter, ImageOps  # noqa: E402

import pstext  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "bazaar-assets", "raw")
OUT = os.path.join(ROOT, "bazaar-assets", "screenshots")
ART = os.path.join(ROOT, "native", "assets", "art")
AV = os.path.join(ROOT, "native", "assets", "avatars")
SUITS = os.path.join(ROOT, "native", "assets", "suits")

W, H = 1080, 1920
BLACK = (10, 7, 6, 255)
CREAM = (255, 246, 227, 255)
GOLD = (232, 199, 103, 255)
GOLD_DEEP = (176, 128, 44, 255)
BURGUNDY = (96, 26, 34, 255)

F_BLACK = os.path.join(ROOT, "native/fonts/Vazirmatn-Black.ttf")
F_BOLD = os.path.join(ROOT, "native/fonts/Vazirmatn-Bold.ttf")
F_MED = os.path.join(ROOT, "native/fonts/Vazirmatn-Medium.ttf")


# --------------------------------------------------------------------------
def shot(name, crop_top=100, crop_bottom=46):
    """A raw device screenshot, status/gesture bars trimmed."""
    im = Image.open(os.path.join(RAW, name)).convert("RGB")
    im = im.crop((0, crop_top, im.width, im.height - crop_bottom))
    return im


def rounded(size, radius, aa=3):
    w, h = size
    m = Image.new("L", (w * aa, h * aa), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle([0, 0, w * aa - 1, h * aa - 1], radius * aa, fill=255)
    return m.resize(size, Image.LANCZOS)


def bg_canvas(tint=None):
    """The generated coffeehouse backdrop, fitted to the canvas."""
    bg = Image.open(os.path.join(RAW, "bg_store.jpg")).convert("RGB")
    bg = ImageOps.fit(bg, (W, H), Image.LANCZOS, centering=(0.5, 0.4))
    bg = bg.point(lambda v: int(v * 0.92))
    canvas = bg.convert("RGBA")
    if tint:
        layer = Image.new("RGBA", (W, H), tint)
        canvas.alpha_composite(layer)
    return canvas


def gold_gradient(size, top=CREAM, mid=GOLD, bottom=GOLD_DEEP):
    w, h = size
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        if t < 0.55:
            k = t / 0.55
            c = tuple(int(a + (b - a) * k) for a, b in zip(top[:3], mid[:3]))
        else:
            k = (t - 0.55) / 0.45
            c = tuple(int(a + (b - a) * k) for a, b in zip(mid[:3], bottom[:3]))
        g.putpixel((0, y), c)
    return g.resize((w, h), Image.BILINEAR)


def txt(text, font, px, color=GOLD, shadow=0, gradient=False, align="center"):
    """Render one text block as RGBA (optionally gold-filled)."""
    lay, adv = pstext.render(text, font, px, (255, 255, 255, 255))
    if gradient:
        fill = gold_gradient(lay.size).convert("RGBA")
        fill.putalpha(lay.split()[-1])
        out = fill
    else:
        out = Image.new("RGBA", lay.size, tuple(color))
        out.putalpha(lay.split()[-1])
    if shadow:
        # Soft dark key-light shadow under the type: keeps big gold
        # headlines readable wherever they cross the artwork.
        pad = int(px * 0.40)
        canvas = Image.new("RGBA", (out.width + pad * 2, out.height + pad * 2),
                           (0, 0, 0, 0))
        drop = Image.new("RGBA", out.size, (0, 0, 0, 255))
        drop.putalpha(out.split()[-1].point(lambda v: int(v * 0.75)))
        blurred = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        blurred.alpha_composite(drop, (pad + 5, pad + int(px * 0.12)))
        blurred = blurred.filter(ImageFilter.GaussianBlur(max(2.0, px * 0.07)))
        canvas.alpha_composite(blurred)
        canvas.alpha_composite(out, (pad, pad))
        return canvas, pad
    return out, 0


def place_center(canvas, im, cx, top=0):
    canvas.alpha_composite(im, (int(cx - im.width / 2), int(top)))


def device_card(canvas, img, cx, top, card_w, ring=GOLD, ring_w=8,
                radius=42, shadow=True, tilt=0):
    """Screenshot inside a rounded device card with a gold ring."""
    inner_w = card_w - ring_w * 2
    scale = inner_w / img.width
    inner_h = int(img.height * scale)
    im = img.resize((inner_w, inner_h), Image.LANCZOS)
    card = Image.new("RGBA", (card_w, inner_h + ring_w * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(card)
    d.rounded_rectangle([0, 0, card_w - 1, card.height - 1], radius,
                        fill=(18, 12, 9, 255), outline=ring, width=ring_w)
    m = rounded((inner_w, inner_h), radius - ring_w)
    card.paste(im, (ring_w, ring_w), m)
    if tilt:
        card = card.rotate(tilt, resample=Image.BICUBIC, expand=True)
    x, y = int(cx - card.width / 2), int(top)
    if shadow:
        sh = Image.new("RGBA", (canvas.width, canvas.height), (0, 0, 0, 0))
        sd = ImageDraw.Draw(sh)
        sd.rounded_rectangle(
            [x + 10, y + 22, x + 10 + card.width, y + 22 + card.height],
            radius + 10, fill=(0, 0, 0, 190))
        sh = sh.filter(ImageFilter.GaussianBlur(26))
        canvas.alpha_composite(sh)
    canvas.alpha_composite(card, (x, y))
    return card.height


def device_card_fit(canvas, img, cx, top, bottom, max_w=None, **kw):
    """Device card sized to fill the vertical band top..bottom exactly.

    The old fixed-width cards overflowed the canvas (the home shot ran
    off the bottom and the feature ribbon landed on top of it), so every
    layout now computes the card from the space it is allowed to use.
    """
    a = img.width / img.height
    h = bottom - top
    w = h * a
    if max_w and w > max_w:
        w = max_w
        h = w / a
    return device_card(canvas, img, cx, top + int((bottom - top - h) / 2),
                       int(w), **kw)


def chip(canvas, text, cx, top, font=F_BOLD, px=34, fg=CREAM,
         bgc=(0, 0, 0, 150), ring=GOLD, pad_x=26, pad_y=14):
    lay, _ = pstext.render(text, font, px, (255, 255, 255, 255))
    w = lay.width + pad_x * 2
    h = lay.height + pad_y * 2
    box = Image.new("RGBA", (w, h), bgc)
    d = ImageDraw.Draw(box)
    d.rounded_rectangle([0, 0, w - 1, h - 1], h // 2, outline=ring, width=3)
    white = Image.new("RGBA", lay.size, tuple(fg))
    white.putalpha(lay.split()[-1])
    box.alpha_composite(white, (pad_x, pad_y))
    canvas.alpha_composite(box, (int(cx - w / 2), int(top)))
    return h


def dot_grid(canvas, x, y, cols, rows, step=26, r=4, color=(255, 255, 255, 90)):
    d = ImageDraw.Draw(canvas)
    for i in range(cols):
        for j in range(rows):
            cx = x + i * step
            cy = y + j * step
            d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)


def slashes(canvas, x, y, n=3, wdt=10, hgt=64, gap=16, color=GOLD, angle=18):
    strip = Image.new("RGBA", (n * (wdt + gap), hgt), (0, 0, 0, 0))
    sd = ImageDraw.Draw(strip)
    for i in range(n):
        sd.polygon([(i * (wdt + gap), hgt),
                    (i * (wdt + gap) + wdt, hgt),
                    (i * (wdt + gap) + wdt + hgt * 0.35, 0),
                    (i * (wdt + gap) + hgt * 0.35, 0)], fill=color)
    strip = strip.rotate(angle, resample=Image.BICUBIC, expand=True)
    canvas.alpha_composite(strip, (int(x), int(y)))


# The bundled suit art is a single-colour mask (ivory), so store shots
# tint it per suit: red suits get the table's crimson, black suits a
# warm ivory, and gold is available for accent pieces.
SUIT_TINT = {
    "hearts": (226, 84, 96),
    "diamonds": (226, 84, 96),
    "spades": (245, 236, 216),
    "clubs": (245, 236, 216),
}


def suit(canvas, name, cx, cy, size, alpha=255, rot=0, tint=None):
    p = os.path.join(SUITS, f"{name}.png")
    im = Image.open(p).convert("RGBA").resize((size, size), Image.LANCZOS)
    col = tint or SUIT_TINT.get(name, (245, 236, 216))
    mask = im.split()[-1]
    solid = Image.new("RGBA", im.size, (*col, 255))
    solid.putalpha(mask)
    # thin gold keyline so light suits never melt into the artwork
    edge = Image.new("RGBA", im.size, (0, 0, 0, 0))
    e = ImageDraw.Draw(edge)
    e.line([(0, 0), (0, 0)], fill=(0, 0, 0, 0))
    im = solid
    if rot:
        im = im.rotate(rot, resample=Image.BICUBIC, expand=True)
    if alpha != 255:
        a = im.split()[-1].point(lambda v: int(v * alpha / 255))
        im.putalpha(a)
    canvas.alpha_composite(im, (int(cx - im.width / 2), int(cy - im.height / 2)))


def avatar(canvas, num, cx, cy, size, ring=GOLD):
    p = os.path.join(AV, f"{num}.webp")
    im = Image.open(p).convert("RGBA").resize((size, size), Image.LANCZOS)
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).ellipse([0, 0, size - 1, size - 1], fill=255)
    out = Image.new("RGBA", (size + 12, size + 12), (0, 0, 0, 0))
    d = ImageDraw.Draw(out)
    d.ellipse([0, 0, size + 11, size + 11], fill=(0, 0, 0, 200), outline=ring,
              width=6)
    out.paste(im, (6, 6), m)
    out = out.filter(ImageFilter.GaussianBlur(0.2))
    canvas.alpha_composite(out, (int(cx - out.width / 2), int(cy - out.height / 2)))


def headline(canvas, text, cx, top, px=104, font=F_BLACK, glow=True):
    lay, pad = txt(text, font, px, shadow=1, gradient=True)
    if glow:
        g = Image.new("RGBA", lay.size, (255, 196, 90, 255))
        g.putalpha(lay.split()[-1].point(lambda v: int(v * 0.20)))
        g = g.filter(ImageFilter.GaussianBlur(px * 0.22))
        canvas.alpha_composite(g, (cx - lay.width // 2, top - pad))
    canvas.alpha_composite(lay, (cx - lay.width // 2, top - pad))
    return top - pad + lay.height


# --------------------------------------------------------------------------
def home_shot():
    """The money shot (owner: first and most important)."""
    c = bg_canvas(tint=(0, 0, 0, 26))
    # warm halo behind the headline so the gold never dies into the art
    halo = Image.new("RGBA", (W, 520), (0, 0, 0, 0))
    ImageDraw.Draw(halo).ellipse([W // 2 - 520, 40, W // 2 + 520, 500],
                                 fill=(255, 178, 70, 46))
    c.alpha_composite(halo.filter(ImageFilter.GaussianBlur(90)), (0, 0))

    y = headline(c, "قهوه‌خونه‌ی حکم", W // 2, 150, px=116)
    lay, _ = pstext.render("دستِ خوب، رفیقِ خوب، چایِ داغ", F_BOLD, 44, CREAM)
    fill = Image.new("RGBA", lay.size, tuple(CREAM))
    fill.putalpha(lay.split()[-1])
    c.alpha_composite(fill, (W // 2 - lay.width // 2, y + 22))
    y2 = y + 22 + lay.height

    home = shot("صفحه اصلی.jpg", crop_top=104, crop_bottom=44)
    card_bottom = H - 236
    device_card_fit(c, home, W // 2, y2 + 46, card_bottom, max_w=660)

    dot_grid(c, 58, y2 + 120, 4, 6)
    slashes(c, W - 200, y2 + 108, n=3, color=(232, 199, 103, 235))
    suit(c, "spades", 118, y2 + 470, 96, alpha=235, rot=-14)
    suit(c, "hearts", 966, y2 + 560, 92, alpha=235, rot=13)
    suit(c, "diamonds", 1006, y2 + 250, 70, alpha=190, rot=-8)
    avatar(c, "16", 132, H - 300, 168)
    avatar(c, "11", 956, H - 380, 150)

    # feature ribbon: three chips, no overlap with the device card
    labels = ["تک حکم", "زیر ده", "حاکم هوشمند"]
    widths = []
    for t in labels:
        lay, _ = pstext.render(t, F_BOLD, 38, (255, 255, 255, 255))
        widths.append(lay.width + 56)
    gap = 22
    total = sum(widths) + gap * (len(labels) - 1)
    x = (W - total) // 2
    top = H - 178
    box = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(box)
    for wdt, t in zip(widths, labels):
        bd.rounded_rectangle([x, top, x + wdt, top + 92], 46,
                             fill=(24, 15, 10, 226), outline=GOLD, width=3)
        lay, _ = pstext.render(t, F_BOLD, 38, (255, 246, 227, 255))
        f = Image.new("RGBA", lay.size, tuple(CREAM))
        f.putalpha(lay.split()[-1])
        box.alpha_composite(f, (x + (wdt - lay.width) // 2,
                                top + (92 - lay.height) // 2))
        x += wdt + gap
    c.alpha_composite(box)
    return c


def online_offline_shot():
    c = bg_canvas()
    y = headline(c, "دو میز، یک عشق", W // 2, 96, px=104)
    lay, _ = pstext.render("با بچه‌ها آنلاین، تنهایی آفلاین", F_BOLD, 42, CREAM)
    fill = Image.new("RGBA", lay.size, tuple(CREAM))
    fill.putalpha(lay.split()[-1])
    c.alpha_composite(fill, (W // 2 - lay.width // 2, y + 26))
    top = y + 96
    # the two table arts are the point: keep them upright, side by side,
    # and name each one right under its own card (labels used to float
    # at the bottom of the canvas, far from the frame they belonged to)
    a = shot("بازی آنلاین.jpg", crop_top=104, crop_bottom=120)
    b = shot("بازی آفلاین.jpg", crop_top=104, crop_bottom=120)
    ha = device_card_fit(c, a, 268, top, H - 176, max_w=500, tilt=2.0)
    device_card_fit(c, b, 812, top + 52, H - 122, max_w=500, tilt=-2.0)
    chip(c, "بازی آنلاین", 268, H - 118, px=32, bgc=(64, 20, 28, 240))
    chip(c, "بازی آفلاین", 812, H - 118, px=32, bgc=(18, 54, 40, 240))
    dot_grid(c, 60, 182, 3, 4, color=(255, 255, 255, 80))
    suit(c, "clubs", 1010, 200, 62, alpha=200, rot=10)
    return c


def tek_shot():
    """Owner template: a diagonal border corner-to-corner, one tek view
    on each side. Tek is two-sided — the declarer taps declare, the
    partner hands a card — so each triangle carries that side's own
    screenshot, cropped to its cards and its tek buttons."""
    c = bg_canvas()
    y = headline(c, "تک حکم، دوطرفه", W // 2, 130, px=110)
    lay, _ = pstext.render("یکی اعلام می‌کنه، هم‌تیمی کارت می‌ده", F_BOLD, 42,
                           CREAM)
    fill = Image.new("RGBA", lay.size, tuple(CREAM))
    fill.putalpha(lay.split()[-1])
    c.alpha_composite(fill, (W // 2 - lay.width // 2, y + 22))

    box = (66, y + 112, W - 66, H - 230)
    bw, bh = box[2] - box[0], box[3] - box[1]

    def crop(name, t, b):
        im = shot(name)
        return im.crop((0, int(im.height * t), im.width, int(im.height * b)))

    # declarer side (lower-left triangle): fan + declare/pass buttons
    A = crop("خودم تک حکمم.jpg", 0.52, 1.0)
    # partner side (upper-right triangle): the ask + the give-a-card row
    B = crop("یار تک حکمه.jpg", 0.22, 0.74)
    A = A.resize((bw, int(bw * A.height / A.width)), Image.LANCZOS)
    B = B.resize((bw, int(bw * B.height / B.width)), Image.LANCZOS)

    tri_left = Image.new("L", (bw, bh), 0)
    ImageDraw.Draw(tri_left).polygon([(0, 0), (0, bh - 1), (bw - 1, bh - 1)],
                                     fill=255)
    tri_right = Image.new("L", (bw, bh), 0)
    ImageDraw.Draw(tri_right).polygon([(0, 0), (bw - 1, 0), (bw - 1, bh - 1)],
                                      fill=255)

    panel = Image.new("RGBA", (bw, bh), (14, 9, 7, 255))

    def side(im, off, mask):
        lay = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
        lay.paste(im, off)
        a = Image.new("L", (bw, bh), 0)
        a.paste(im.split()[-1] if im.mode == "RGBA" else
                Image.new("L", im.size, 255), off)
        lay.putalpha(Image.composite(mask, a, Image.new("L", (bw, bh), 0)))
        return lay

    panel.alpha_composite(side(A, (0, bh - A.height), tri_left))
    panel.alpha_composite(side(B, (0, 0), tri_right))

    # depth: darken each side near the seam so the cut reads as a fold
    fold = Image.new("L", (bw, bh), 0)
    fd = ImageDraw.Draw(fold)
    for k in range(0, 150, 6):
        fd.line([(k * 0.42, k), (bw - (bw - k * 0.42), bh)],
                fill=min(80, k // 2))
    fold = fold.filter(ImageFilter.GaussianBlur(26))
    shade = Image.new("RGBA", (bw, bh), (0, 0, 0, 150))
    shade.putalpha(fold)
    panel.alpha_composite(shade)

    # the diagonal border itself: glow under a crisp gold rule
    glow = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    ImageDraw.Draw(glow).line([(0, 0), (bw, bh)], fill=(255, 208, 118, 210),
                              width=30)
    panel.alpha_composite(glow.filter(ImageFilter.GaussianBlur(16)))
    ImageDraw.Draw(panel).line([(0, 0), (bw, bh)], fill=GOLD, width=9)

    rounded_panel = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    rounded_panel.paste(panel, (0, 0), rounded((bw, bh), 46))
    ring = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    ImageDraw.Draw(ring).rounded_rectangle([0, 0, bw - 1, bh - 1], 46,
                                          outline=GOLD, width=8)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [box[0] + 10, box[1] + 24, box[0] + 10 + bw, box[1] + 24 + bh], 52,
        fill=(0, 0, 0, 175))
    c.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(26)))
    c.alpha_composite(rounded_panel, (box[0], box[1]))
    c.alpha_composite(ring, (box[0], box[1]))

    # keystone badge on the seam
    cx, cy = box[0] + bw // 2, box[1] + bh // 2
    disc = Image.new("RGBA", (196, 196), (0, 0, 0, 0))
    dd = ImageDraw.Draw(disc)
    dd.ellipse([6, 6, 190, 190], fill=(26, 15, 10, 255), outline=GOLD,
               width=7)
    lay, _ = pstext.render("تک", F_BLACK, 62, (255, 246, 227, 255))
    f = Image.new("RGBA", lay.size, tuple(CREAM))
    f.putalpha(lay.split()[-1])
    disc.alpha_composite(f, ((196 - lay.width) // 2, (196 - lay.height) // 2))
    c.alpha_composite(disc, (int(cx - 98), int(cy - 98)))

    chip(c, "✦ اعلام می‌کنم", 300, H - 180, px=34, bgc=(26, 15, 10, 235))
    chip(c, "هم‌تیمی می‌ده ✦", 790, H - 180, px=34, bgc=(26, 15, 10, 235))
    suit(c, "diamonds", 96, H - 92, 74, alpha=210, rot=-10)
    suit(c, "spades", W - 96, H - 92, 74, alpha=210, rot=10)
    return c


def zirdah_shot():
    c = bg_canvas()
    y = headline(c, "زیر ده؟ بریز!", W // 2, 100, px=104)
    lay, _ = pstext.render("اگه همه‌ی کارتات زیر ده بود، حق داری", F_BOLD, 40,
                           CREAM)
    fill = Image.new("RGBA", lay.size, tuple(CREAM))
    fill.putalpha(lay.split()[-1])
    c.alpha_composite(fill, (W // 2 - lay.width // 2, y + 26))
    top = y + 92
    def low(name, t):
        im = shot(name, crop_top=104, crop_bottom=90)
        return im.crop((0, int(im.height * t), im.width, im.height))

    a = low("دسته کارت زیر ده.jpg", 0.34)
    b = low("دسته کارت زیر ۱۰ ریخته شده.jpg", 0.545)
    # ask first (the hand under ten + the pour button), then the payoff
    device_card_fit(c, a, 716, top, H - 138, max_w=610, tilt=0)
    device_card_fit(c, b, 300, top + 344, H - 92, max_w=500, tilt=-4.0)
    chip(c, "۵ کارت تازه", 210, top + 268, px=32, bgc=(24, 14, 10, 238))
    dot_grid(c, 58, 214, 3, 3, color=(255, 255, 255, 74))
    return c


def trump_shot():
    c = bg_canvas()
    y = headline(c, "خال حکم دست توئه", W // 2, 104, px=100)
    lay, _ = pstext.render("مهلت انتخاب روی میز دیده می‌شه", F_BOLD, 40, CREAM)
    fill = Image.new("RGBA", lay.size, tuple(CREAM))
    fill.putalpha(lay.split()[-1])
    c.alpha_composite(fill, (W // 2 - lay.width // 2, y + 26))
    top = y + 92
    pick = shot("انتخاب حکم.jpg", crop_top=104, crop_bottom=120)
    # the blurred score badge at the very top of that overlay reads as a
    # white blob in a store shot, so the crop starts below it
    pick = pick.crop((0, int(pick.height * 0.235), pick.width,
                      int(pick.height * 0.995)))
    bh = device_card_fit(c, pick, W // 2, top, H - 190, max_w=700)
    chip(c, "مهلت انتخاب روی میز", W // 2, H - 162, px=33,
         bgc=(26, 15, 10, 235))
    for i, sn in enumerate(["diamonds", "spades", "clubs", "hearts"]):
        suit(c, sn, 190 + i * 234, H - 56, 62, alpha=235,
             rot=(-10, -4, 4, 10)[i])
    dot_grid(c, 62, top + 180, 3, 6, color=(255, 255, 255, 70))
    return c


SHOTS = {
    "home": home_shot,
    "online": online_offline_shot,
    "tek": tek_shot,
    "zirdah": zirdah_shot,
    "trump": trump_shot,
}


def main():
    only = None
    if len(sys.argv) > 2 and sys.argv[1] == "--only":
        only = set(sys.argv[2].split(","))
    os.makedirs(OUT, exist_ok=True)
    names = {"home": "01-home.jpg", "online": "02-online-offline.jpg",
             "trump": "03-trump-pick.jpg", "tek": "04-tek-twosided.jpg",
             "zirdah": "05-redeal-zir-dah.jpg"}
    for key, fn in SHOTS.items():
        if only and key not in only:
            continue
        im = fn().convert("RGB")
        p = os.path.join(OUT, names[key])
        im.save(p, quality=90)
        print("wrote", p, im.size)


if __name__ == "__main__":
    main()
