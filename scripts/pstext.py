"""Persian/Arabic text rendering for the store-shot compositor.

Pillow's manylinux wheels are built without Raqm/HarfBuzz, so
`ImageDraw.text` renders Persian as disconnected letters. This module
shapes a string with uharfbuzz and blits the resulting glyphs with
freetype-py, which gives correct joining, RTL order, ZWJ handling and
kerning — the same text stack the Flutter app uses for its UI.

Kept inside the repo (scripts/) so the marketing shots can be rebuilt
from source instead of hand-tweaked in an image editor.
"""
import freetype as ft
import uharfbuzz as hb
from PIL import Image

_FONT_CACHE = {}


def _face(path, px):
    key = (path, px)
    if key not in _FONT_CACHE:
        face = ft.Face(path, 0)
        face.set_pixel_sizes(0, px)
        _FONT_CACHE[key] = face
    return _FONT_CACHE[key]


_HBF_CACHE = {}


def _hb_font(path, px):
    key = (path, px)
    if key not in _HBF_CACHE:
        blob = hb.Blob.from_file_path(path)
        font = hb.Font(hb.Face(blob))
        font.scale = (px, px)
        _HBF_CACHE[key] = font
    return _HBF_CACHE[key]


def shape(text, path, px):
    """Return (glyphs, total_advance) for `text` at `px` pixels.

    `glyphs` zips uharfbuzz's split info/position arrays into objects
    that keep the familiar .codepoint / .x_advance / .x_offset names.
    """
    font = _hb_font(path, px)
    buf = hb.Buffer()
    buf.add_str(text)
    buf.guess_segment_properties()
    hb.shape(font, buf)
    out = []
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        g = _Glyph()
        g.codepoint = info.codepoint
        g.x_advance = pos.x_advance
        g.x_offset = pos.x_offset
        g.y_offset = pos.y_advance and 0 or pos.y_offset
        out.append(g)
    adv = sum(p.x_advance for p in buf.glyph_positions)
    return out, adv


class _Glyph:
    __slots__ = ("codepoint", "x_advance", "x_offset", "y_offset")


def render(text, path, px, color=(255, 255, 255, 255), line_spacing=1.35):
    """Render (multi-line supported) into an RGBA image, tight-cropped.

    Coordinates use the font's own ascent/descent, so the caller can
    paste the result with its bottom line sitting on a baseline it
    chose — which is what keeps descenders (ژ ز ق) from being clipped.
    """
    face = _face(path, px)
    lines = text.split("\n")
    asc = face.size.ascender / 64.0
    desc = -face.size.descender / 64.0
    line_h = (asc + desc) * line_spacing / 1.25
    sheets = []
    for ln in lines:
        glyphs, adv = shape(ln, path, px)
        W = max(4, int(adv + px))
        H = max(4, int(line_h * len(lines) + px * 1.2))
        im = Image.new("L", (W, H), 0)
        x = px * 0.5
        y = int(px * 0.6 + asc)
        for g in glyphs:
            face.load_glyph(g.codepoint, ft.FT_LOAD_RENDER)
            bm = face.glyph.bitmap
            if bm.width and bm.rows:
                raw = bytes(bm.buffer)
                if bm.pixel_mode == 0:  # FT_PIXEL_MODE_MONO
                    tile = Image.frombytes(
                        "1", (bm.width, bm.rows), raw, "raw", "1")
                    tile = tile.convert("L").point(lambda v: 255 if v else 0)
                else:  # GRAY / GRAY2 / GRAY4 -> 8-bit ramp
                    tile = Image.frombytes(
                        "L", (bm.width, bm.rows), raw, "raw", "L", bm.pitch)
                    if bm.num_grays and bm.num_grays != 256:
                        k = 255 // max(1, bm.num_grays - 1)
                        tile = tile.point(lambda v: min(255, v * k))
                m = face.glyph.metrics
                gx = int(x + g.x_offset + m.horiBearingX / 64.0)
                gy = int(y - g.y_offset - m.horiBearingY / 64.0)
                im.paste(255, (gx, gy), tile)
            x += g.x_advance
        # tight bbox
        bbox = im.getbbox()
        if bbox:
            im = im.crop(bbox)
        out = Image.new("RGBA", im.size, tuple(color))
        out.putalpha(im)
        sheets.append(out)
    if not sheets:
        return Image.new("RGBA", (1, 1), (0, 0, 0, 0)), 0
    w = max(s.width for s in sheets)
    h = sum(s.height for s in sheets) + int(line_h * (len(sheets) - 1)) * 0
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ty = 0
    for s in sheets:
        canvas.alpha_composite(s, ((w - s.width) // 2, ty))
        ty += s.height
    return canvas, int(max(shape(t, path, px)[1] for t in lines))
