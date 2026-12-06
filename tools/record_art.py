"""Sleeve and label art for the clubhouse's three records (Pillow).

Reads `godot/data/records/records.json` (titles, pieces, colours) and writes one atlas,
`godot/assets/records/record_art.png` (2048 x 2048):
  row 0  sleeve fronts, 512 px each, in record order
  row 1  sleeve backs (pieces and the CC BY credit lines), 512 px each
  row 2  labels, 256 px each, one per record side (cell = record * 2 + side)
The cells must match `VinylRecords.art_rect`. Everything is drawn here from shapes; the lettering uses two
SIL OFL fonts kept in `tools/fonts/` (Lobster, Oswald; licences next to them). Each picture is drawn at twice
its size and scaled down, which smooths the edges.

Usage:  python tools/record_art.py
"""

import json
import math
import os
import random
from typing import Dict, List, Sequence, Tuple

from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(REPO, "godot", "data", "records", "records.json")
OUT = os.path.join(REPO, "godot", "assets", "records", "record_art.png")
FONT_TITLE = os.path.join(REPO, "tools", "fonts", "lobster", "Lobster-Regular.ttf")
FONT_TEXT = os.path.join(REPO, "tools", "fonts", "oswald", "Oswald.ttf")

ATLAS = 2048
SLEEVE = 512
LABEL = 256
SS = 2          # supersampling factor

Color = Tuple[int, int, int]
CREAM: Color = (238, 226, 198)
INK: Color = (34, 26, 22)
VINYL: Color = (16, 15, 17)

# Import settings for the atlas (albedo: VRAM compressed, mipmaps), written once like the room's textures.
IMPORT_PARAMS = {
    "compress/mode": "2", "compress/high_quality": "true", "compress/lossy_quality": "0.7", "compress/hdr_compression": "1",
    "compress/normal_map": "0", "compress/channel_pack": "0", "mipmaps/generate": "true", "mipmaps/limit": "-1",
    "roughness/mode": "0", "roughness/src_normal": '""', "process/fix_alpha_border": "true", "process/premult_alpha": "false",
    "process/normal_map_invert_y": "false", "process/hdr_as_srgb": "false", "process/hdr_clamp_exposure": "false",
    "process/size_limit": "0", "detect_3d/compress_to": "0",
}


def rgb(values: Sequence[float]) -> Color:
    return tuple(int(round(max(0.0, min(1.0, v)) * 255)) for v in values[:3])


def shade(c: Color, k: float) -> Color:
    return tuple(int(max(0, min(255, round(v * k)))) for v in c)


def mix(a: Color, b: Color, t: float) -> Color:
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def title_font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT_TITLE, size)


def text_font(size: int, weight: str = "Regular") -> ImageFont.FreeTypeFont:
    font = ImageFont.truetype(FONT_TEXT, size)
    font.set_variation_by_name(weight)
    return font


def centered(d: ImageDraw.ImageDraw, text: str, cx: float, y: float, font: ImageFont.FreeTypeFont, fill: Color,
             shadow: Color = None, offset: int = 4) -> None:
    w = d.textlength(text, font=font)
    if shadow is not None:
        d.text((cx - w / 2 + offset, y + offset), text, font=font, fill=shadow)
    d.text((cx - w / 2, y), text, font=font, fill=fill)


def fit_font(d: ImageDraw.ImageDraw, text: str, maker, size: int, width: float):
    """The largest font from `maker` (down from `size`) in which `text` fits into `width`."""
    while size > 8:
        font = maker(size)
        if d.textlength(text, font=font) <= width:
            return font
        size -= 2
    return maker(size)


def radial_glow(img: Image.Image, cx: float, cy: float, radius: float, color: Color, strength: float) -> None:
    glow = Image.new("L", img.size, 0)
    gd = ImageDraw.Draw(glow)
    steps = 40
    for i in range(steps):
        t = i / steps
        r = radius * (1.0 - t)
        gd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=int(255 * strength * t * t))
    glow = glow.filter(ImageFilter.GaussianBlur(radius * 0.08))
    img.paste(Image.new("RGB", img.size, color), (0, 0), glow)


def paper_grain(img: Image.Image, seed: int, amount: int) -> None:
    rng = random.Random(seed)
    px = img.load()
    w, h = img.size
    for _ in range(w * h // 9):
        x, y = rng.randrange(w), rng.randrange(h)
        k = rng.randint(-amount, amount)
        r, g, b = px[x, y]
        px[x, y] = (max(0, min(255, r + k)), max(0, min(255, g + k)), max(0, min(255, b + k)))


def wear(img: Image.Image, seed: int, heavy: bool) -> None:
    """Ring wear from the record inside, scuffed corners and, for a dusty sleeve, specks and scratches."""
    w, h = img.size
    over = Image.new("RGBA", img.size, (0, 0, 0, 0))
    od = ImageDraw.Draw(over)
    r = w * 0.455
    for i in range(6):
        rr = r - i * w * 0.003
        od.ellipse((w / 2 - rr, h / 2 - rr, w / 2 + rr, h / 2 + rr), outline=(255, 250, 235, 10 if not heavy else 22), width=max(1, w // 300))
    rng = random.Random(seed)
    for corner in ((0, 0), (w, 0), (0, h), (w, h)):
        for _ in range(40 if heavy else 14):
            ang = rng.uniform(0, math.tau)
            dist = rng.uniform(0, w * (0.06 if heavy else 0.03))
            x, y = corner[0] + math.cos(ang) * dist, corner[1] + math.sin(ang) * dist
            s = rng.uniform(1, w * 0.008)
            od.ellipse((x - s, y - s, x + s, y + s), fill=(255, 245, 225, rng.randint(20, 60)))
    if heavy:
        for _ in range(900):
            x, y = rng.uniform(0, w), rng.uniform(0, h)
            s = rng.uniform(0.6, w * 0.0035)
            od.ellipse((x - s, y - s, x + s, y + s), fill=(205, 196, 176, rng.randint(40, 120)))
        for _ in range(26):
            x, y = rng.uniform(0, w), rng.uniform(0, h)
            ang = rng.uniform(0, math.pi)
            length = rng.uniform(w * 0.05, w * 0.3)
            od.line((x, y, x + math.cos(ang) * length, y + math.sin(ang) * length), fill=(220, 210, 190, rng.randint(25, 60)), width=max(1, w // 500))
        # A greyish film of dust over everything.
        od.rectangle((0, 0, w, h), fill=(150, 145, 135, 34))
    img.paste(over, (0, 0), over)


# ----------------------------------------------------------------------------------------------
# Fronts (each on an `s` x `s` canvas, `s` = SLEEVE * SS)
# ----------------------------------------------------------------------------------------------

def front_evening(img: Image.Image, rec: Dict) -> None:
    s = img.size[0]
    d = ImageDraw.Draw(img)
    base = rgb(rec["sleeve"])
    d.rectangle((0, 0, s, s), fill=base)
    # Wallpaper stripes behind the stove.
    for i in range(0, s, s // 16):
        d.rectangle((i, 0, i + s // 32, s), fill=shade(base, 0.9))
    radial_glow(img, s * 0.5, s * 0.66, s * 0.62, (250, 150, 60), 0.75)
    d = ImageDraw.Draw(img)
    # Floor boards.
    d.rectangle((0, s * 0.86, s, s), fill=shade(base, 0.55))
    for i in range(5):
        d.line((0, s * (0.86 + i * 0.03), s, s * (0.86 + i * 0.03)), fill=shade(base, 0.45), width=SS * 2)
    # The stove: body, legs, door with its window, flue pipe.
    sx0, sx1, sy0, sy1 = s * 0.33, s * 0.67, s * 0.46, s * 0.84
    stove = (38, 30, 30)
    d.rectangle((s * 0.47, s * 0.20, s * 0.53, sy0), fill=stove)
    d.rectangle((s * 0.455, s * 0.30, s * 0.545, s * 0.32), fill=shade(stove, 1.4))
    d.rounded_rectangle((sx0, sy0, sx1, sy1), radius=s * 0.03, fill=stove)
    d.rectangle((sx0 - s * 0.02, sy0 - s * 0.01, sx1 + s * 0.02, sy0 + s * 0.035), fill=shade(stove, 1.3))
    for lx in (sx0 + s * 0.03, sx1 - s * 0.05):
        d.rectangle((lx, sy1, lx + s * 0.02, s * 0.88), fill=stove)
    wx0, wx1, wy0, wy1 = s * 0.40, s * 0.60, s * 0.56, s * 0.77
    d.rounded_rectangle((wx0, wy0, wx1, wy1), radius=s * 0.02, fill=(255, 196, 92))
    rng = random.Random(7)
    for i in range(9):
        cx = wx0 + (wx1 - wx0) * (0.12 + 0.76 * i / 8)
        hgt = (wy1 - wy0) * rng.uniform(0.45, 0.9)
        wid = (wx1 - wx0) * 0.11
        d.polygon([(cx - wid, wy1), (cx, wy1 - hgt), (cx + wid, wy1)], fill=(232, 92, 32))
        d.polygon([(cx - wid * 0.5, wy1), (cx, wy1 - hgt * 0.6), (cx + wid * 0.5, wy1)], fill=(255, 220, 120))
    d.rectangle((wx0, wy1 - s * 0.03, wx1, wy1), fill=(120, 40, 20))
    d.rounded_rectangle((wx0, wy0, wx1, wy1), radius=s * 0.02, outline=shade(stove, 1.8), width=SS * 4)
    # Sparks rising.
    for _ in range(26):
        x = rng.uniform(s * 0.36, s * 0.64)
        y = rng.uniform(s * 0.30, s * 0.55)
        r = rng.uniform(1.5, 4.0) * SS
        d.ellipse((x - r, y - r, x + r, y + r), fill=(255, rng.randint(170, 230), 90))
    # A mug of tea on the left, a sleeping cat's curl on the right.
    d.rounded_rectangle((s * 0.13, s * 0.75, s * 0.22, s * 0.86), radius=s * 0.01, fill=CREAM)
    d.arc((s * 0.195, s * 0.77, s * 0.25, s * 0.83), -90, 90, fill=CREAM, width=SS * 5)
    for k in range(3):
        x = s * (0.155 + k * 0.02)
        d.arc((x - s * 0.01, s * 0.66, x + s * 0.01, s * 0.73), 100, 260, fill=shade(CREAM, 0.85), width=SS * 2)
    d.ellipse((s * 0.72, s * 0.79, s * 0.90, s * 0.88), fill=(54, 40, 36))
    d.ellipse((s * 0.84, s * 0.76, s * 0.91, s * 0.83), fill=(54, 40, 36))
    d.polygon([(s * 0.85, s * 0.775), (s * 0.86, s * 0.745), (s * 0.87, s * 0.77)], fill=(54, 40, 36))
    d.polygon([(s * 0.88, s * 0.77), (s * 0.895, s * 0.745), (s * 0.902, s * 0.775)], fill=(54, 40, 36))
    # Lettering.
    centered(d, rec["title"], s / 2, s * 0.045, fit_font(d, rec["title"], title_font, int(s * 0.135), s * 0.86), CREAM, shade(base, 0.45), SS * 4)
    centered(d, rec["subtitle"].upper(), s / 2, s * 0.215, text_font(int(s * 0.034), "Medium"), shade(CREAM, 0.92))
    small = text_font(int(s * 0.026), "SemiBold")
    d.text((s * 0.04, s * 0.945), "STEREO", font=small, fill=CREAM)
    w = d.textlength(rec["catalog"], font=small)
    d.text((s * 0.96 - w, s * 0.945), rec["catalog"], font=small, fill=CREAM)


def _note(d: ImageDraw.ImageDraw, x: float, y: float, size: float, color: Color, double: bool) -> None:
    d.ellipse((x - size, y - size * 0.72, x + size, y + size * 0.72), fill=color)
    d.line((x + size * 0.85, y, x + size * 0.85, y - size * 3.6), fill=color, width=max(2, int(size * 0.3)))
    if double:
        d.ellipse((x + size * 2.6, y - size * 0.6 - size * 0.72, x + size * 4.6, y - size * 0.6 + size * 0.72), fill=color)
        d.line((x + size * 4.45, y - size * 0.6, x + size * 4.45, y - size * 4.2), fill=color, width=max(2, int(size * 0.3)))
        d.polygon([(x + size * 0.7, y - size * 3.6), (x + size * 4.6, y - size * 4.2), (x + size * 4.6, y - size * 3.4), (x + size * 0.7, y - size * 2.8)], fill=color)
    else:
        d.line((x + size * 0.85, y - size * 3.6, x + size * 2.2, y - size * 2.4), fill=color, width=max(2, int(size * 0.35)))


def front_rock(img: Image.Image, rec: Dict) -> None:
    s = img.size[0]
    d = ImageDraw.Draw(img)
    base = rgb(rec["sleeve"])
    gold = rgb(rec["label"])
    d.rectangle((0, 0, s, s), fill=base)
    # Sunburst from below the rink.
    cx, cy = s * 0.5, s * 1.05
    for i in range(24):
        a0 = math.pi + math.pi * i / 24
        a1 = math.pi + math.pi * (i + 0.5) / 24
        d.polygon([(cx, cy), (cx + math.cos(a0) * s * 1.6, cy + math.sin(a0) * s * 1.6), (cx + math.cos(a1) * s * 1.6, cy + math.sin(a1) * s * 1.6)], fill=shade(base, 1.18))
    # The ice rink and the skate tracks.
    d.ellipse((-s * 0.25, s * 0.70, s * 1.25, s * 1.30), fill=(214, 236, 242))
    d.ellipse((-s * 0.25, s * 0.70, s * 1.25, s * 1.30), outline=(250, 252, 255), width=SS * 6)
    for k in range(4):
        d.arc((s * (0.05 + k * 0.08), s * (0.78 + k * 0.025), s * (0.95 - k * 0.05), s * (1.15 - k * 0.02)), 200, 340, fill=(160, 200, 214), width=SS * 3)
    # A pair of skates jumping: boots and blades.
    for bx, by, tilt in ((s * 0.36, s * 0.60, -0.25), (s * 0.60, s * 0.55, 0.2)):
        boot = [(-0.06, -0.12), (0.01, -0.12), (0.02, -0.03), (0.09, -0.01), (0.10, 0.03), (-0.06, 0.03)]
        pts = [(bx + (px * math.cos(tilt) - py * math.sin(tilt)) * s, by + (px * math.sin(tilt) + py * math.cos(tilt)) * s) for px, py in boot]
        d.polygon(pts, fill=CREAM)
        blade = [(-0.07, 0.055), (0.11, 0.055), (0.125, 0.045), (0.11, 0.065), (-0.07, 0.065)]
        pts = [(bx + (px * math.cos(tilt) - py * math.sin(tilt)) * s, by + (px * math.sin(tilt) + py * math.cos(tilt)) * s) for px, py in blade]
        d.polygon(pts, fill=(200, 210, 220))
        for lace in range(3):
            ly = -0.10 + lace * 0.03
            p0 = (bx + (-0.035 * math.cos(tilt) - ly * math.sin(tilt)) * s, by + (-0.035 * math.sin(tilt) + ly * math.cos(tilt)) * s)
            p1 = (bx + (0.0 * math.cos(tilt) - ly * math.sin(tilt)) * s, by + (0.0 * math.sin(tilt) + ly * math.cos(tilt)) * s)
            d.line((p0, p1), fill=shade(base, 0.8), width=SS * 3)
    # Notes and stars.
    rng = random.Random(21)
    for x, y, size, dbl in ((0.14, 0.42, 0.022, True), (0.80, 0.36, 0.02, False), (0.86, 0.62, 0.018, True), (0.10, 0.66, 0.016, False)):
        _note(d, s * x, s * y, s * size, gold, dbl)
    for _ in range(18):
        x, y = rng.uniform(0.04, 0.96) * s, rng.uniform(0.36, 0.70) * s
        r = rng.uniform(0.006, 0.014) * s
        d.polygon([(x + math.cos(a) * (r if k % 2 == 0 else r * 0.4), y + math.sin(a) * (r if k % 2 == 0 else r * 0.4))
                   for k, a in enumerate(math.pi / 2 + math.pi * j / 4 for j in range(8))], fill=(250, 248, 236))
    # Lettering: the title tilted, with a drop shadow.
    title = rec["title"]
    layer = Image.new("RGBA", (s, int(s * 0.34)), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    font = fit_font(ld, title, title_font, int(s * 0.15), s * 0.86)
    centered(ld, title, s / 2, s * 0.05, font, gold, (20, 30, 34), SS * 5)
    layer = layer.rotate(5, resample=Image.BICUBIC)
    img.paste(layer, (0, int(s * 0.02)), layer)
    d = ImageDraw.Draw(img)
    centered(d, rec["subtitle"].upper(), s / 2, s * 0.27, text_font(int(s * 0.036), "SemiBold"), (250, 248, 236))
    small = text_font(int(s * 0.026), "SemiBold")
    d.text((s * 0.04, s * 0.945), "STEREO", font=small, fill=shade(base, 0.6))
    w = d.textlength(rec["catalog"], font=small)
    d.text((s * 0.96 - w, s * 0.945), rec["catalog"], font=small, fill=shade(base, 0.6))


def front_dusty(img: Image.Image, rec: Dict) -> None:
    s = img.size[0]
    d = ImageDraw.Draw(img)
    base = rgb(rec["sleeve"])
    red = (196, 38, 34)
    d.rectangle((0, 0, s, s), fill=base)
    # Moon, a bare tree and a ghost peeking from behind it.
    radial_glow(img, s * 0.72, s * 0.32, s * 0.30, (120, 130, 150), 0.5)
    d = ImageDraw.Draw(img)
    d.ellipse((s * 0.62, s * 0.22, s * 0.82, s * 0.42), fill=(226, 222, 200))
    d.ellipse((s * 0.66, s * 0.27, s * 0.70, s * 0.31), fill=(200, 196, 176))
    d.ellipse((s * 0.73, s * 0.33, s * 0.78, s * 0.38), fill=(205, 200, 180))
    trunk = (14, 12, 14)
    d.polygon([(s * 0.18, s), (s * 0.24, s * 0.55), (s * 0.27, s * 0.55), (s * 0.31, s)], fill=trunk)

    def branch(x: float, y: float, ang: float, length: float, width: float, depth: int) -> None:
        if depth == 0 or width < 1:
            return
        x1, y1 = x + math.cos(ang) * length, y + math.sin(ang) * length
        d.line((x, y, x1, y1), fill=trunk, width=int(width))
        branch(x1, y1, ang - 0.45, length * 0.72, width * 0.62, depth - 1)
        branch(x1, y1, ang + 0.38, length * 0.68, width * 0.62, depth - 1)

    branch(s * 0.255, s * 0.58, -math.pi / 2 - 0.35, s * 0.16, s * 0.035, 6)
    branch(s * 0.255, s * 0.62, -math.pi / 2 + 0.55, s * 0.14, s * 0.028, 5)
    gx, gy = s * 0.43, s * 0.70
    ghost = (232, 232, 226)
    d.ellipse((gx - s * 0.11, gy - s * 0.15, gx + s * 0.11, gy + s * 0.07), fill=ghost)
    d.rectangle((gx - s * 0.11, gy - s * 0.04, gx + s * 0.11, gy + s * 0.14), fill=ghost)
    for k in range(4):
        x0 = gx - s * 0.11 + k * s * 0.055
        d.ellipse((x0, gy + s * 0.11, x0 + s * 0.055, gy + s * 0.17), fill=base if k % 2 else ghost)
    for ex in (-0.045, 0.035):
        d.ellipse((gx + ex * s - s * 0.018, gy - s * 0.07, gx + ex * s + s * 0.018, gy - s * 0.02), fill=(20, 18, 22))
    d.ellipse((gx - s * 0.015, gy + s * 0.0, gx + s * 0.02, gy + s * 0.04), fill=(20, 18, 22))
    # The ground and two bats.
    d.rectangle((0, s * 0.86, s, s), fill=(26, 24, 28))
    for bx, by, k in ((0.56, 0.12, 1.0), (0.88, 0.52, 0.7)):
        x, y, r = s * bx, s * by, s * 0.03 * k
        d.polygon([(x - r * 2, y - r * 0.4), (x - r, y + r * 0.2), (x - r * 0.5, y - r * 0.1), (x, y + r * 0.4),
                   (x + r * 0.5, y - r * 0.1), (x + r, y + r * 0.2), (x + r * 2, y - r * 0.4), (x, y - r * 0.1)], fill=(10, 9, 11))
    # Lettering stamped askew, and a strip of tape with a scribbled warning.
    title = rec["title"]
    layer = Image.new("RGBA", (s, int(s * 0.30)), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    font = fit_font(ld, title, lambda size: text_font(size, "Bold"), int(s * 0.17), s * 0.80)
    centered(ld, title, s / 2, s * 0.02, font, red)
    w = ld.textlength(title, font=font)
    ld.rectangle((s / 2 - w / 2 - s * 0.03, s * 0.015, s / 2 + w / 2 + s * 0.03, s * 0.27), outline=red, width=SS * 6)
    layer = layer.rotate(-6, resample=Image.BICUBIC)
    img.paste(layer, (0, int(s * 0.04)), layer)
    d = ImageDraw.Draw(img)
    tape = Image.new("RGBA", (int(s * 0.46), int(s * 0.09)), (226, 214, 170, 225))
    td = ImageDraw.Draw(tape)
    note = rec["subtitle"].lower()
    td.text((s * 0.02, s * 0.005), note, font=fit_font(td, note, title_font, int(s * 0.06), s * 0.42), fill=(40, 34, 60))
    tape = tape.rotate(8, resample=Image.BICUBIC, expand=True)
    img.paste(tape, (int(s * 0.50), int(s * 0.80)), tape)
    small = text_font(int(s * 0.026), "SemiBold")
    d.text((s * 0.04, s * 0.945), "MONO", font=small, fill=(120, 116, 112))
    w = d.textlength(rec["catalog"], font=small)
    d.text((s * 0.96 - w, s * 0.945), rec["catalog"], font=small, fill=(120, 116, 112))


FRONTS = [front_evening, front_rock, front_dusty]


# ----------------------------------------------------------------------------------------------
# Backs and labels
# ----------------------------------------------------------------------------------------------

def credit_lines(data: Dict, track: str) -> List[str]:
    """The attribution the licence asks for, word for word."""
    return ['"%s" %s (%s)' % (track, data["artist"], data["source"]), data["license"], data["license_url"]]


def back(img: Image.Image, data: Dict, rec: Dict) -> None:
    s = img.size[0]
    d = ImageDraw.Draw(img)
    base = rgb(rec["sleeve"])
    d.rectangle((0, 0, s, s), fill=shade(base, 0.8))
    m = s * 0.06
    d.rectangle((m, m, s - m, s - m), fill=CREAM)
    d.rectangle((m, m, s - m, m + s * 0.16), fill=base)
    centered(d, rec["title"], s / 2, m + s * 0.015, fit_font(d, rec["title"], title_font, int(s * 0.095), s * 0.80), CREAM)
    y = m + s * 0.20
    head = text_font(int(s * 0.034), "Bold")
    body = text_font(int(s * 0.046), "Medium")
    for side, entry in enumerate(rec["sides"]):
        d.text((m + s * 0.04, y), "STRANA %s" % ("A" if side == 0 else "B"), font=head, fill=base)
        d.text((m + s * 0.04, y + s * 0.045), entry["track"], font=body, fill=INK)
        y += s * 0.13
    d.text((m + s * 0.04, y), "HUDBA: %s" % data["artist"].upper(), font=head, fill=INK)
    y += s * 0.075
    d.line((m + s * 0.04, y, s - m - s * 0.04, y), fill=shade(CREAM, 0.7), width=SS * 2)
    y += s * 0.025
    credit = text_font(int(s * 0.024))
    for entry in rec["sides"]:
        for line in credit_lines(data, entry["track"]):
            d.text((m + s * 0.04, y), line, font=credit, fill=shade(INK, 1.6))
            y += s * 0.032
        y += s * 0.018
    small = text_font(int(s * 0.026), "SemiBold")
    foot = "33 1/3 OT./MIN · %s" % ("MONO" if rec["dusty"] else "STEREO")
    d.text((m + s * 0.04, s - m - s * 0.05), foot, font=small, fill=base)
    w = d.textlength(rec["catalog"], font=small)
    d.text((s - m - s * 0.04 - w, s - m - s * 0.05), rec["catalog"], font=small, fill=base)


def label(img: Image.Image, data: Dict, rec: Dict, side: int, seed: int) -> None:
    s = img.size[0]
    d = ImageDraw.Draw(img)
    color = rgb(rec["label"])
    ink = rgb(rec["ink"])
    d.rectangle((0, 0, s, s), fill=VINYL)
    d.ellipse((0, 0, s - 1, s - 1), fill=color)
    d.ellipse((s * 0.04, s * 0.04, s * 0.96, s * 0.96), outline=shade(color, 0.8), width=SS * 2)
    # The title along the top, the side and speed either side of the hole, the piece below.
    centered(d, rec["title"], s / 2, s * 0.13, fit_font(d, rec["title"], title_font, int(s * 0.13), s * 0.62), ink)
    big = text_font(int(s * 0.16), "Bold")
    letter = "A" if side == 0 else "B"
    d.text((s * 0.20, s * 0.40), letter, font=big, fill=ink)
    speed = text_font(int(s * 0.065), "SemiBold")
    d.text((s * 0.64, s * 0.455), "33 1/3", font=speed, fill=ink)
    track = rec["sides"][side]["track"]
    centered(d, track.upper(), s / 2, s * 0.62, fit_font(d, track.upper(), lambda size: text_font(size, "SemiBold"), int(s * 0.085), s * 0.66), ink)
    centered(d, data["artist"], s / 2, s * 0.74, text_font(int(s * 0.06)), ink)
    centered(d, rec["catalog"], s / 2, s * 0.83, text_font(int(s * 0.045)), shade(ink, 1.0) if not rec["dusty"] else ink)
    # The spindle hole (7.2 mm across on a 100 mm label).
    hole = s * 0.036
    d.ellipse((s / 2 - hole, s / 2 - hole, s / 2 + hole, s / 2 + hole), fill=(8, 8, 8))
    if rec["dusty"]:
        rng = random.Random(seed)
        over = Image.new("RGBA", img.size, (0, 0, 0, 0))
        od = ImageDraw.Draw(over)
        for _ in range(3):
            x, y, r = rng.uniform(0.25, 0.75) * s, rng.uniform(0.25, 0.75) * s, rng.uniform(0.06, 0.14) * s
            od.ellipse((x - r, y - r, x + r, y + r), outline=(90, 60, 30, 70), width=SS * 3)
            od.ellipse((x - r, y - r, x + r, y + r), fill=(120, 90, 50, 26))
        for _ in range(300):
            x, y = rng.uniform(0, s), rng.uniform(0, s)
            r = rng.uniform(0.5, 2.5) * SS
            od.ellipse((x - r, y - r, x + r, y + r), fill=(210, 200, 180, rng.randint(40, 110)))
        mask = Image.new("L", img.size, 0)
        ImageDraw.Draw(mask).ellipse((0, 0, s - 1, s - 1), fill=255)
        over.putalpha(Image.composite(over.getchannel("A"), Image.new("L", img.size, 0), mask))
        img.paste(over, (0, 0), over)


def write_import(path: str) -> bool:
    target = path + ".import"
    if os.path.exists(target):
        return False
    res = "res://" + os.path.relpath(path, os.path.join(REPO, "godot")).replace(os.sep, "/")
    lines = ["[remap]", "", 'importer="texture"', 'type="CompressedTexture2D"', "", "[deps]", "", 'source_file="%s"' % res, "", "[params]", ""]
    lines += ["%s=%s" % item for item in IMPORT_PARAMS.items()]
    with open(target, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")
    return True


def main() -> int:
    with open(DATA, encoding="utf-8") as handle:
        data = json.load(handle)
    records = data["records"]
    assert len(records) == len(FRONTS), "one front design per record"
    atlas = Image.new("RGB", (ATLAS, ATLAS), VINYL)
    for i, rec in enumerate(records):
        big = Image.new("RGB", (SLEEVE * SS, SLEEVE * SS))
        FRONTS[i](big, rec)
        paper_grain(big, 100 + i, 6)
        wear(big, 200 + i, rec["dusty"])
        atlas.paste(big.resize((SLEEVE, SLEEVE), Image.LANCZOS), (i * SLEEVE, 0))
        big = Image.new("RGB", (SLEEVE * SS, SLEEVE * SS))
        back(big, data, rec)
        paper_grain(big, 300 + i, 5)
        wear(big, 400 + i, rec["dusty"])
        atlas.paste(big.resize((SLEEVE, SLEEVE), Image.LANCZOS), (i * SLEEVE, SLEEVE))
        for side in range(2):
            big = Image.new("RGB", (LABEL * SS, LABEL * SS))
            label(big, data, rec, side, 500 + i * 2 + side)
            atlas.paste(big.resize((LABEL, LABEL), Image.LANCZOS), ((i * 2 + side) * LABEL, 2 * SLEEVE))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    atlas.save(OUT)
    print("record art written: %s%s" % (os.path.relpath(OUT, REPO), " (+ .import)" if write_import(OUT) else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
