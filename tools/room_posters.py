"""Poster and screen atlas for the clubhouse (Pillow). All art is drawn here from shapes and our own
5x7 pixel font, so the atlas has no external source.

The rectangles must match `ATLAS_RECTS` in `blender/scripts/room_engine/layout.py`; the runner passes
them in, so this file holds no layout numbers of its own.
"""

import math
import random
from typing import Dict, List, Sequence, Tuple

from PIL import Image, ImageDraw, ImageFilter

Color = Tuple[int, int, int]

CREAM: Color = (236, 224, 196)
ORANGE: Color = (226, 120, 44)
MUSTARD: Color = (224, 170, 52)
RED: Color = (196, 58, 48)
PINK: Color = (226, 96, 142)
TEAL: Color = (36, 132, 136)
NAVY: Color = (26, 34, 68)
GREEN: Color = (64, 142, 84)
DARK: Color = (28, 24, 26)
WHITE: Color = (246, 242, 232)

_FONT_ROWS = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110",
    "C": "01110 10001 10000 10000 10000 10001 01110", "D": "11110 10001 10001 10001 10001 10001 11110",
    "E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
    "G": "01110 10001 10000 10111 10001 10001 01110", "H": "10001 10001 10001 11111 10001 10001 10001",
    "I": "11111 00100 00100 00100 00100 00100 11111", "J": "00111 00010 00010 00010 00010 10010 01100",
    "K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 10101 10011 10001 10001 10001",
    "O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
    "Q": "01110 10001 10001 10001 10101 10010 01101", "R": "11110 10001 10001 11110 10100 10010 10001",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "U": "10001 10001 10001 10001 10001 10001 01110", "V": "10001 10001 10001 10001 10001 01010 00100",
    "W": "10001 10001 10001 10101 10101 11011 10001", "X": "10001 10001 01010 00100 01010 10001 10001",
    "Y": "10001 10001 01010 00100 00100 00100 00100", "Z": "11111 00001 00010 00100 01000 10000 11111",
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
    ":": "00000 00100 00100 00000 00100 00100 00000", "-": "00000 00000 00000 11111 00000 00000 00000",
    "!": "00100 00100 00100 00100 00100 00000 00100", ".": "00000 00000 00000 00000 00000 00000 00100",
    ">": "10000 01000 00100 00010 00100 01000 10000", " ": "00000 00000 00000 00000 00000 00000 00000",
}
_ACCENTS = {"acute": ("00010", "00100"), "caron": ("01010", "00100"), "ring": ("00100", "01010")}
_ACCENTED = {
    "Á": ("A", "acute"), "É": ("E", "acute"), "Í": ("I", "acute"), "Ó": ("O", "acute"), "Ú": ("U", "acute"), "Ý": ("Y", "acute"),
    "Č": ("C", "caron"), "Ě": ("E", "caron"), "Ř": ("R", "caron"), "Š": ("S", "caron"), "Ž": ("Z", "caron"), "Ň": ("N", "caron"),
    "Ď": ("D", "caron"), "Ť": ("T", "caron"), "Ů": ("U", "ring"),
}


def _glyph(char: str) -> List[str]:
    """Nine rows of five cells: two accent rows and seven letter rows."""
    if char in _ACCENTED:
        base, accent = _ACCENTED[char]
        return list(_ACCENTS[accent]) + _FONT_ROWS[base].split()
    return ["00000", "00000"] + _FONT_ROWS.get(char, _FONT_ROWS[" "]).split()


def text_width(text: str, cell: int) -> int:
    return len(text) * 6 * cell - cell


def pixel_text(draw: ImageDraw.ImageDraw, text: str, x: float, y: float, cell: int, color: Color, shadow: Color = None) -> None:
    """Draw `text` with its top-left corner at (x, y); a letter is 5 x 9 cells of `cell` pixels."""
    for offset, fill in (((cell, cell), shadow), ((0, 0), color)):
        if fill is None:
            continue
        cx = x + offset[0]
        for char in text:
            for row, bits in enumerate(_glyph(char)):
                for col, bit in enumerate(bits):
                    if bit == "1":
                        draw.rectangle((cx + col * cell, y + offset[1] + row * cell, cx + (col + 1) * cell - 1, y + offset[1] + (row + 1) * cell - 1), fill=fill)
            cx += 6 * cell


def centered_text(draw: ImageDraw.ImageDraw, text: str, width: int, y: float, cell: int, color: Color, shadow: Color = None) -> None:
    pixel_text(draw, text, (width - text_width(text, cell)) * 0.5, y, cell, color, shadow)


def _regular_polygon(cx: float, cy: float, radius: float, sides: int, rotation: float = 0.0) -> List[Tuple[float, float]]:
    return [(cx + radius * math.cos(rotation + 2 * math.pi * i / sides), cy + radius * math.sin(rotation + 2 * math.pi * i / sides)) for i in range(sides)]


def _heart(cx: float, cy: float, size: float) -> List[Tuple[float, float]]:
    pts = []
    for i in range(60):
        t = 2 * math.pi * i / 60
        pts.append((cx + size * 16 * math.sin(t) ** 3 / 17.0,
                    cy - size * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) / 17.0))
    return pts


# ----------------------------------------------------------------------------------------------
# Posters (each draws on a `w` x `h` canvas)
# ----------------------------------------------------------------------------------------------

def poster_game_night(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=CREAM)
    cx, cy = w * 0.5, h * 0.40
    for i in range(24):
        a0, a1 = 2 * math.pi * i / 24, 2 * math.pi * (i + 0.5) / 24
        d.polygon([(cx, cy), (cx + 900 * math.cos(a0), cy + 900 * math.sin(a0)), (cx + 900 * math.cos(a1), cy + 900 * math.sin(a1))], fill=ORANGE)
    d.ellipse((cx - 150, cy - 150, cx + 150, cy + 150), fill=CREAM)
    d.rounded_rectangle((cx - 86, cy - 86, cx + 86, cy + 86), 22, fill=RED)
    for px, py in ((-44, -44), (44, 44), (0, 0), (-44, 44), (44, -44)):
        d.ellipse((cx + px - 15, cy + py - 15, cx + px + 15, cy + py + 15), fill=WHITE)
    d.rectangle((0, h * 0.70, w, h), fill=NAVY)
    centered_text(d, "HERNÍ", w, h * 0.715, 10, CREAM)
    centered_text(d, "VEČER", w, h * 0.845, 10, MUSTARD)


def poster_rocket(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    rng = random.Random(3)
    d.rectangle((0, 0, w, h), fill=NAVY)
    for _ in range(90):
        x, y, r = rng.uniform(0, w), rng.uniform(0, h * 0.78), rng.choice((2, 2, 3, 4))
        d.rectangle((x, y, x + r, y + r), fill=CREAM)
    d.ellipse((w * 0.60, h * 0.07, w * 0.86, h * 0.07 + w * 0.26), fill=MUSTARD)
    d.ellipse((w * 0.66, h * 0.05, w * 0.92, h * 0.05 + w * 0.26), fill=NAVY)
    cx = w * 0.42
    d.polygon([(cx - 60, h * 0.60), (cx - 120, h * 0.70), (cx - 60, h * 0.66)], fill=RED)
    d.polygon([(cx + 60, h * 0.60), (cx + 120, h * 0.70), (cx + 60, h * 0.66)], fill=RED)
    d.polygon([(cx, h * 0.14), (cx + 62, h * 0.30), (cx - 62, h * 0.30)], fill=RED)
    d.rectangle((cx - 62, h * 0.30, cx + 62, h * 0.66), fill=CREAM)
    d.ellipse((cx - 30, h * 0.36, cx + 30, h * 0.36 + 60), fill=TEAL, outline=DARK, width=6)
    d.polygon([(cx - 44, h * 0.66), (cx + 44, h * 0.66), (cx, h * 0.80)], fill=ORANGE)
    d.polygon([(cx - 22, h * 0.66), (cx + 22, h * 0.66), (cx, h * 0.745)], fill=MUSTARD)
    centered_text(d, "RAKETA", w, h * 0.83, 10, CREAM, RED)


def poster_robot(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=MUSTARD)
    for i in range(0, h, 44):
        d.rectangle((0, i, w, i + 14), fill=(214, 158, 44))
    cx, cy = w * 0.5, h * 0.40
    d.rectangle((cx - 8, cy - 205, cx + 8, cy - 150), fill=DARK)
    d.ellipse((cx - 22, cy - 235, cx + 22, cy - 191), fill=RED)
    d.rounded_rectangle((cx - 165, cy - 150, cx + 165, cy + 130), 34, fill=TEAL, outline=DARK, width=10)
    for sx in (-1, 1):
        d.rectangle((cx + sx * 165 - (0 if sx > 0 else 30), cy - 40, cx + sx * 165 + (30 if sx > 0 else 0), cy + 30), fill=DARK)
        d.ellipse((cx + sx * 74 - 48, cy - 92, cx + sx * 74 + 48, cy + 4), fill=CREAM, outline=DARK, width=8)
        d.ellipse((cx + sx * 74 - 18, cy - 62, cx + sx * 74 + 18, cy - 26), fill=DARK)
    for i in range(6):
        d.rectangle((cx - 96 + i * 33, cy + 50, cx - 96 + i * 33 + 24, cy + 92), fill=CREAM if i % 2 == 0 else DARK)
    d.rectangle((0, h * 0.72, w, h), fill=DARK)
    centered_text(d, "ROBOT", w, h * 0.735, 11, MUSTARD)
    centered_text(d, "KLUB", w, h * 0.865, 9, CREAM)


def poster_arcade(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=(52, 28, 72))
    cx, cy = w * 0.5, h * 0.36
    d.ellipse((cx - 170, cy - 170, cx + 170, cy + 170), fill=MUSTARD)
    for i in range(5):                                   # the classic sliced sunset
        y = cy + 10 + i * 34
        d.rectangle((cx - 180, y, cx + 180, y + 8 + i * 4), fill=(52, 28, 72))
    d.rectangle((0, cy + 172, w, h), fill=(52, 28, 72))
    for i in range(9):
        y = cy + 190 + i * i * 3.2
        d.line((0, y, w, y), fill=PINK, width=3)
    for i in range(-8, 9):
        d.line((cx + i * 26, cy + 190, cx + i * 120, h * 0.80), fill=PINK, width=3)
    d.rectangle((0, h * 0.80, w, h), fill=DARK)
    centered_text(d, "ARKÁDA", w, h * 0.80, 10, (90, 230, 240), PINK)


def poster_pizza(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=RED)
    for row in range(0, h, 64):
        for col in range(0, w, 64):
            if (row // 64 + col // 64) % 2 == 0:
                d.rectangle((col, row, col + 63, row + 63), fill=(178, 46, 40))
    cx = w * 0.5
    d.polygon([(cx - 190, h * 0.16), (cx + 190, h * 0.16), (cx, h * 0.70)], fill=(206, 150, 74))
    d.polygon([(cx - 160, h * 0.20), (cx + 160, h * 0.20), (cx, h * 0.64)], fill=MUSTARD)
    for px, py, r in ((-70, 0.27, 34), (60, 0.30, 30), (-10, 0.40, 32), (20, 0.52, 22), (-60, 0.36, 14), (90, 0.24, 14)):
        d.ellipse((cx + px - r, h * py - r, cx + px + r, h * py + r), fill=RED if r > 20 else GREEN)
    d.rectangle((0, h * 0.76, w, h), fill=CREAM)
    centered_text(d, "PIZZA", w, h * 0.765, 10, RED)
    centered_text(d, "KE HRÁM", w, h * 0.915, 5, DARK)


def poster_tournament(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=CREAM)
    d.rectangle((24, 24, w - 24, h - 24), outline=DARK, width=8)
    size = 74
    positions = [(w * 0.30, h * 0.20), (w * 0.70, h * 0.20), (w * 0.30, h * 0.47), (w * 0.70, h * 0.47)]
    d.polygon(_heart(positions[0][0], positions[0][1], size), fill=RED)
    x, y = positions[1]
    d.polygon([(x, y - size), (x + size * 0.72, y), (x, y + size), (x - size * 0.72, y)], fill=RED)
    x, y = positions[2]
    d.polygon([(px, 2 * y - py - size * 0.2) for px, py in _heart(x, y, size)], fill=DARK)
    d.polygon([(x - 26, y + size * 0.95), (x + 26, y + size * 0.95), (x, y + size * 0.3)], fill=DARK)
    x, y = positions[3]
    for ox, oy in ((0, -38), (-40, 20), (40, 20)):
        d.ellipse((x + ox - 36, y + oy - 36, x + ox + 36, y + oy + 36), fill=DARK)
    d.polygon([(x - 24, y + size * 0.95), (x + 24, y + size * 0.95), (x, y + 10)], fill=DARK)
    centered_text(d, "TURNAJ", w, h * 0.68, 10, DARK)
    centered_text(d, "SOBOTA 18:00", w, h * 0.835, 5, RED)


def poster_score(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=TEAL)
    cx, cy = w * 0.5, h * 0.40
    for i, color in enumerate((CREAM, RED, CREAM, RED, CREAM)):
        r = 220 - i * 42
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=color)
    centered_text(d, "12", w, cy - 62, 14, DARK)
    d.rectangle((0, h * 0.74, w, h), fill=DARK)
    centered_text(d, "SKÓRE", w, h * 0.755, 11, MUSTARD)
    centered_text(d, "KDO DÁ VÍC", w, h * 0.895, 5, CREAM)


def poster_expedition(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    for i in range(12):
        t = i / 11.0
        d.rectangle((0, h * 0.70 * i / 12, w, h * 0.70 * (i + 1) / 12 + 1),
                    fill=(int(26 + 150 * t), int(34 + 60 * t), int(68 + 40 * t)))
    d.ellipse((w * 0.58, h * 0.08, w * 0.58 + 120, h * 0.08 + 120), fill=CREAM)
    d.polygon([(0, h * 0.70), (w * 0.22, h * 0.34), (w * 0.44, h * 0.70)], fill=(70, 50, 96))
    d.polygon([(w * 0.22, h * 0.34), (w * 0.27, h * 0.42), (w * 0.22, h * 0.45), (w * 0.17, h * 0.42)], fill=CREAM)
    d.polygon([(w * 0.26, h * 0.70), (w * 0.60, h * 0.26), (w * 0.98, h * 0.70)], fill=(48, 36, 78))
    d.polygon([(w * 0.60, h * 0.26), (w * 0.67, h * 0.35), (w * 0.60, h * 0.385), (w * 0.53, h * 0.35)], fill=CREAM)
    for x in range(0, w, 46):
        d.polygon([(x, h * 0.72), (x + 23, h * 0.60), (x + 46, h * 0.72)], fill=(22, 60, 52))
    d.rectangle((0, h * 0.70, w, h), fill=(22, 60, 52))
    centered_text(d, "VÝPRAVA", w, h * 0.745, 9, CREAM)
    centered_text(d, "DESKOVÁ HRA", w, h * 0.885, 5, MUSTARD)


POSTERS = [poster_game_night, poster_rocket, poster_robot, poster_arcade, poster_pizza, poster_tournament, poster_score, poster_expedition]


# ----------------------------------------------------------------------------------------------
# Board game covers (each draws on a `w` x `h` canvas; the bottom `TITLE_BAND` rows are the title,
# which is also what the side of the box shows)
# ----------------------------------------------------------------------------------------------

TITLE_BAND = 48
ICE: Color = (206, 226, 232)
STONE: Color = (150, 146, 138)
PLUM: Color = (58, 44, 88)


def _title(d: ImageDraw.ImageDraw, w: int, h: int, text: str, band: Color, ink: Color) -> None:
    d.rectangle((0, h - TITLE_BAND, w, h), fill=band)
    centered_text(d, text, w, h - TITLE_BAND + 6, 4, ink)


def _stars(d: ImageDraw.ImageDraw, w: int, h: int, seed: int, count: int, color: Color) -> None:
    rng = random.Random(seed)
    for _ in range(count):
        x, y, r = rng.uniform(4, w - 6), rng.uniform(4, h - 6), rng.choice((2, 2, 3))
        d.rectangle((x, y, x + r, y + r), fill=color)


def cover_lighthouse(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=NAVY)
    _stars(d, w, ph * 0.6, 5, 26, CREAM)
    d.polygon([(118, 44), (w, 6), (w, 96)], fill=MUSTARD)
    d.polygon([(92, 150), (148, 150), (136, 62), (104, 62)], fill=CREAM)
    for y0 in (84, 118):
        d.rectangle((99, y0, 141, y0 + 15), fill=RED)
    d.rectangle((100, 34, 140, 62), fill=DARK)
    d.rectangle((108, 40, 132, 56), fill=MUSTARD)
    d.polygon([(96, 34), (144, 34), (120, 14)], fill=RED)
    d.rectangle((0, 150, w, ph), fill=TEAL)
    for i in range(7):
        d.polygon([(i * 40 - 8, 162), (i * 40 + 12, 152), (i * 40 + 32, 162)], fill=CREAM)
    _title(d, w, h, "MAJÁK", RED, CREAM)


def cover_night_train(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=PLUM)
    _stars(d, w, ph * 0.5, 9, 30, CREAM)
    d.ellipse((176, 16, 226, 66), fill=CREAM)
    d.polygon([(0, 132), (70, 84), (150, 128), (210, 96), (w, 124), (w, ph), (0, ph)], fill=NAVY)
    d.rectangle((0, 158, w, 164), fill=DARK)
    for i in range(3):
        x = 14 + i * 80
        d.rounded_rectangle((x, 112, x + 72, 152), 6, fill=RED)
        for j in range(3):
            d.rectangle((x + 8 + j * 20, 120, x + 22 + j * 20, 134), fill=MUSTARD)
        for wx in (x + 14, x + 58):
            d.ellipse((wx - 8, 146, wx + 8, 162), fill=DARK)
    _title(d, w, h, "NOČNÍ VLAK", MUSTARD, DARK)


def cover_fox(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=TEAL)
    d.ellipse((38, 118, 218, 250), fill=GREEN)
    cx = w * 0.5
    d.polygon([(cx - 70, 30), (cx - 30, 78), (cx - 78, 96)], fill=ORANGE)
    d.polygon([(cx + 70, 30), (cx + 30, 78), (cx + 78, 96)], fill=ORANGE)
    d.polygon([(cx - 84, 74), (cx + 84, 74), (cx, 168)], fill=ORANGE)
    d.polygon([(cx - 84, 74), (cx - 20, 110), (cx, 168)], fill=WHITE)
    d.polygon([(cx + 84, 74), (cx + 20, 110), (cx, 168)], fill=WHITE)
    d.polygon([(cx - 26, 74), (cx + 26, 74), (cx, 150)], fill=ORANGE)
    for sx in (-1, 1):
        d.ellipse((cx + sx * 34 - 8, 92, cx + sx * 34 + 8, 108), fill=DARK)
    d.ellipse((cx - 12, 150, cx + 12, 172), fill=DARK)
    _title(d, w, h, "LIŠČÍ NORA", ORANGE, DARK)


def cover_well(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=MUSTARD)
    d.rectangle((0, 146, w, ph), fill=GREEN)
    cx = w * 0.5
    for sx in (-1, 1):
        d.rectangle((cx + sx * 56 - 6, 52, cx + sx * 56 + 6, 130), fill=DARK)
    d.polygon([(cx - 82, 58), (cx + 82, 58), (cx, 12)], fill=RED)
    d.line((cx, 58, cx, 96), fill=DARK, width=3)
    d.rectangle((cx - 12, 96, cx + 12, 116), fill=NAVY)
    d.rounded_rectangle((cx - 70, 118, cx + 70, 172), 10, fill=STONE)
    for row in range(3):
        for col in range(5):
            x = cx - 70 + col * 28 + (14 if row % 2 else 0)
            d.rectangle((x, 122 + row * 16, x + 24, 134 + row * 16), outline=DARK, width=2)
    d.ellipse((cx - 62, 108, cx + 62, 132), fill=DARK)
    _title(d, w, h, "STUDNĚ", NAVY, CREAM)


def cover_cheese(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=RED)
    d.polygon([(34, 140), (206, 140), (222, 96), (96, 60)], fill=MUSTARD)
    d.polygon([(34, 140), (96, 60), (96, 100)], fill=ORANGE)
    d.polygon([(34, 140), (206, 140), (206, 160), (34, 160)], fill=ORANGE)
    for x, y, r in ((120, 104, 12), (164, 118, 9), (92, 126, 7), (188, 102, 6), (70, 150, 5), (150, 150, 6)):
        d.ellipse((x - r, y - r, x + r, y + r), fill=(150, 96, 30))
    # The dragon: only its tail curls round the cheese.
    for i in range(7):
        x, y = 30 + i * 30, 34 - 16 * math.sin(i * 0.9)
        d.polygon([(x - 16, y + 14), (x + 16, y + 14), (x, y - 14)], fill=GREEN)
    d.polygon([(214, 28), (250, 12), (238, 52)], fill=GREEN)
    _title(d, w, h, "DRAČÍ SÝR", DARK, MUSTARD)


def cover_maze(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    rng = random.Random(21)
    d.rectangle((0, 0, w, ph), fill=GREEN)
    cell, x0, y0 = 24, 20, 14
    cols, rows = 9, 6
    d.rectangle((x0, y0, x0 + cols * cell, y0 + rows * cell), outline=CREAM, width=5)
    for row in range(rows):
        for col in range(cols):
            x, y = x0 + col * cell, y0 + row * cell
            if rng.random() < 0.5 and col < cols - 1:
                d.line((x + cell, y, x + cell, y + cell), fill=CREAM, width=4)
            elif row < rows - 1:
                d.line((x, y + cell, x + cell, y + cell), fill=CREAM, width=4)
    d.ellipse((x0 + 6, y0 + 6, x0 + 18, y0 + 18), fill=RED)
    d.rectangle((x0 + cols * cell - 18, y0 + rows * cell - 18, x0 + cols * cell - 6, y0 + rows * cell - 6), fill=MUSTARD)
    _title(d, w, h, "BLUDIŠTĚ", CREAM, (30, 84, 48))


def cover_comet(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=NAVY)
    _stars(d, w, ph, 13, 46, CREAM)
    d.polygon([(168, 104), (10, 20), (30, 58), (4, 70), (40, 96), (16, 122)], fill=ORANGE)
    d.polygon([(168, 104), (50, 50), (70, 82), (52, 100)], fill=MUSTARD)
    d.ellipse((140, 76, 196, 132), fill=CREAM)
    d.ellipse((196, 140, 236, 180), fill=TEAL)
    d.line((186, 166, 246, 152), fill=CREAM, width=3)
    _title(d, w, h, "KOMETA", PINK, NAVY)


def cover_ice(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=TEAL)
    d.rectangle((0, 0, w, 60), fill=ICE)
    d.polygon([(0, 60), (40, 74), (86, 58), (130, 76), (176, 60), (220, 74), (w, 60)], fill=ICE)
    d.ellipse((96, 16, 160, 44), fill=NAVY)
    d.line((128, 30, 128, 118), fill=CREAM, width=2)
    for x, y, s in ((128, 132, 1.0), (56, 150, 0.7), (204, 108, 0.8)):
        d.ellipse((x - 26 * s, y - 13 * s, x + 26 * s, y + 13 * s), fill=ORANGE)
        d.polygon([(x + 22 * s, y), (x + 44 * s, y - 14 * s), (x + 44 * s, y + 14 * s)], fill=ORANGE)
        d.ellipse((x - 18 * s, y - 5 * s, x - 10 * s, y + 3 * s), fill=DARK)
    _title(d, w, h, "POD LEDEM", ICE, NAVY)


def cover_walls(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=TEAL)
    d.ellipse((24, 18, 70, 64), fill=MUSTARD)
    d.rectangle((0, 96, w, ph), fill=STONE)
    for i in range(7):
        d.rectangle((i * 40 - 4, 80, i * 40 + 20, 98), fill=STONE)
    for tx in (58, 170):
        d.rectangle((tx, 44, tx + 44, ph), fill=CREAM)
        for i in range(3):
            d.rectangle((tx - 4 + i * 20, 32, tx + 8 + i * 20, 46), fill=CREAM)
        d.rectangle((tx + 16, 70, tx + 28, 96), fill=DARK)
        d.line((tx + 22, 32, tx + 22, 6), fill=DARK, width=3)
        d.polygon([(tx + 22, 6), (tx + 46, 13), (tx + 22, 20)], fill=RED)
    for row in range(4):
        for col in range(9):
            x = col * 32 - (16 if row % 2 else 0)
            d.rectangle((x, 104 + row * 20, x + 30, 122 + row * 20), outline=DARK, width=2)
    d.rounded_rectangle((104, 124, 150, ph + 20), 20, fill=DARK)
    _title(d, w, h, "HRADBY", DARK, CREAM)


def cover_hive(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=MUSTARD)
    r = 26
    for row in range(5):
        for col in range(7):
            cx = col * r * 1.74 + (r * 0.87 if row % 2 else 0)
            cy = row * r * 1.5 + 14
            filled = (row * 7 + col) % 5 == 0
            d.polygon(_regular_polygon(cx, cy, r - 3, 6, math.pi / 6), fill=ORANGE if filled else (236, 190, 70))
    bx, by = 150, 100
    d.ellipse((bx - 30, by - 20, bx + 30, by + 20), fill=DARK)
    for sx in (-10, 10):
        d.rectangle((bx + sx - 4, by - 19, bx + sx + 4, by + 19), fill=MUSTARD)
    d.ellipse((bx - 26, by - 46, bx + 2, by - 14), fill=WHITE)
    d.ellipse((bx - 2, by - 46, bx + 26, by - 14), fill=WHITE)
    _title(d, w, h, "ÚL", DARK, MUSTARD)


def cover_five_in_row(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=CREAM)
    cell = 30
    for i in range(1, 9):
        d.line((i * cell - 8, 0, i * cell - 8, ph), fill=(150, 170, 190), width=2)
    for i in range(1, 7):
        d.line((0, i * cell - 6, w, i * cell - 6), fill=(150, 170, 190), width=2)
    marks = {(1, 4): "x", (2, 3): "x", (3, 2): "x", (4, 1): "x", (5, 0): "x", (2, 2): "o", (3, 3): "o", (4, 3): "o", (1, 1): "o", (5, 2): "o", (6, 4): "o"}
    for (col, row), mark in marks.items():
        cx, cy = col * cell + 7, row * cell + 9
        if mark == "x":
            d.line((cx - 9, cy - 9, cx + 9, cy + 9), fill=RED, width=5)
            d.line((cx - 9, cy + 9, cx + 9, cy - 9), fill=RED, width=5)
        else:
            d.ellipse((cx - 10, cy - 10, cx + 10, cy + 10), outline=NAVY, width=5)
    d.line((5 * cell + 20, -4, 1 * cell - 6, 4 * cell + 22), fill=RED, width=3)
    _title(d, w, h, "PIŠKVORKY", NAVY, CREAM)


def cover_post(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=PINK)
    for i in range(12):
        d.polygon([(i * 24 - 12, 0), (i * 24, 0), (i * 24 - 12, 12)], fill=NAVY if i % 2 else RED)
        d.polygon([(i * 24 - 12, ph), (i * 24, ph), (i * 24, ph - 12)], fill=NAVY if i % 2 else RED)
    d.rectangle((40, 44, 216, 150), fill=CREAM)
    d.polygon([(40, 44), (216, 44), (128, 108)], fill=WHITE)
    d.line((40, 44, 128, 108), fill=STONE, width=3)
    d.line((216, 44, 128, 108), fill=STONE, width=3)
    d.ellipse((112, 92, 144, 124), fill=RED)
    d.rectangle((176, 54, 206, 84), fill=TEAL)
    _title(d, w, h, "POŠTA", TEAL, CREAM)


GAME_COVERS = [cover_lighthouse, cover_night_train, cover_fox, cover_well, cover_cheese, cover_maze,
               cover_comet, cover_ice, cover_walls, cover_hive, cover_five_in_row, cover_post]


def board_chess(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=(86, 54, 34))
    cell = (w - 32) / 8.0
    for row in range(8):
        for col in range(8):
            d.rectangle((16 + col * cell, 16 + row * cell, 16 + (col + 1) * cell, 16 + (row + 1) * cell),
                        fill=(226, 204, 160) if (row + col) % 2 == 0 else (110, 70, 44))


def cover_puzzle(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    ph = h - TITLE_BAND
    d.rectangle((0, 0, w, ph), fill=(150, 196, 214))
    d.ellipse((184, 18, 224, 58), fill=WHITE)
    d.polygon([(0, 150), (70, 54), (120, 120), (170, 40), (w, 140), (w, ph), (0, ph)], fill=STONE)
    d.polygon([(70, 54), (52, 80), (88, 80)], fill=WHITE)
    d.polygon([(170, 40), (150, 72), (192, 72)], fill=WHITE)
    d.polygon([(0, 150), (60, 128), (130, 150), (200, 132), (w, 150), (w, ph), (0, ph)], fill=GREEN)
    for i in range(1, 5):
        d.line((i * 51, 0, i * 51, ph), fill=DARK, width=1)
    for i in range(1, 4):
        d.line((0, i * 46, w, i * 46), fill=DARK, width=1)
    _title(d, w, h, "PUZZLE 500", CREAM, DARK)


# ----------------------------------------------------------------------------------------------
# Screens
# ----------------------------------------------------------------------------------------------

def screen_terminal(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=(6, 20, 10))
    green = (90, 240, 120)
    for row, line in enumerate(("> KLUBOVNA", "> HRÁČI: 4", "> KOLO 07", "> SKÓRE 12", "> START-")):
        pixel_text(d, line, 18, 12 + row * 44, 4, green)


def screen_pixel_scene(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    d.rectangle((0, 0, w, h), fill=(20, 22, 60))
    rng = random.Random(8)
    for _ in range(40):
        x, y = rng.randrange(0, w, 8), rng.randrange(0, int(h * 0.6), 8)
        d.rectangle((x, y, x + 7, y + 7), fill=(200, 200, 240))
    for x in range(0, w, 16):
        top = h * 0.62 + 16 * round(2 * math.sin(x * 0.03) + 1.5 * math.sin(x * 0.011))
        d.rectangle((x, top, x + 15, h), fill=(60, 170, 100))
        d.rectangle((x, top + 16, x + 15, h), fill=(40, 120, 80))
    d.polygon(_heart(w * 0.5, h * 0.36, 44), fill=(240, 80, 120))
    pixel_text(d, "1UP", 12, 10, 4, (250, 220, 90))


def arcade_side(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    """The side art printed on both sides of the arcade's wooden cabinet: the game's name, the patrol ship
    climbing past a ringed planet, crystals and stars, in a thin neon frame."""
    for y in range(h):
        t = y / (h - 1)
        d.line((0, y, w, y), fill=(int(10 + 26 * t), int(6 + 4 * t), int(28 + 34 * t)))
    rng = random.Random(21)
    for _ in range(90):
        x, y = rng.randrange(8, w - 8, 2), rng.randrange(8, h - 8, 2)
        level = rng.choice((110, 160, 220))
        size = rng.choice((1, 1, 2))
        d.rectangle((x, y, x + size, y + size), fill=(level, level, min(level + 35, 255)))
    # A ringed planet low on the left.
    px, py, pr = w * 0.30, h * 0.80, 70
    for i in range(8):
        r = pr - i * 7
        d.ellipse((px - r, py - r, px + r, py + r), fill=(int(120 + 14 * i), int(30 + 6 * i), int(140 + 10 * i)))
    d.ellipse((px - pr * 1.7, py - 14, px + pr * 1.7, py + 14), outline=(90, 230, 255), width=3)
    d.ellipse((px - pr, py - pr, px + pr, py - 6), outline=(255, 120, 230), width=2)
    # The ship climbing, its engine trail below.
    sx, sy = w * 0.62, h * 0.50
    for i in range(6):
        d.rectangle((sx - 6 + i, sy + 64 + i * 14, sx + 6 - i, sy + 74 + i * 14), fill=(255, max(200 - i * 30, 60), 40))
    _neon_ship(d, sx, sy, 8.0, (60, 240, 255))
    for cx, cy, r, sides, color in ((w * 0.20, h * 0.42, 22, 6, (255, 60, 220)), (w * 0.84, h * 0.30, 12, 5, (255, 150, 40)),
                                    (w * 0.80, h * 0.70, 9, 4, (255, 230, 60))):
        poly = _regular_polygon(cx, cy, r, sides, 0.4)
        d.polygon(poly, fill=(40, 8, 44))
        d.line(poly + [poly[0]], fill=color, width=3)
    _neon_text(d, "VESMÍRNÁ", w, 26, 5, (255, 255, 255), (40, 170, 230))
    _neon_text(d, "HLÍDKA", w, 82, 7, (255, 255, 255), (230, 40, 200))
    # The printed panel's frame.
    d.rectangle((4, 4, w - 5, h - 5), outline=(230, 40, 200), width=3)
    d.rectangle((11, 11, w - 12, h - 12), outline=(70, 200, 240), width=1)


def _neon_text(d: ImageDraw.ImageDraw, text: str, width: int, y: float, cell: int, color: Color, glow: Color) -> None:
    """Pixel text with a neon fringe: the glow colour a cell to each side, then the text itself."""
    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
        pixel_text(d, text, (width - text_width(text, cell)) * 0.5 + dx * cell * 0.5, y + dy * cell * 0.5, cell, glow)
    centered_text(d, text, width, y, cell, color)


def _neon_ship(d: ImageDraw.ImageDraw, cx: float, cy: float, k: float, color: Color) -> None:
    """The patrol ship of the arcade's game, nose up, as an outline."""
    hull = [(0.0, -8.0), (2.5, -3.0), (3.0, 1.0), (6.5, 4.0), (6.5, 7.0), (2.0, 5.0), (-2.0, 5.0), (-6.5, 7.0), (-6.5, 4.0), (-3.0, 1.0), (-2.5, -3.0)]
    points = [(cx + x * k, cy + y * k) for x, y in hull]
    d.polygon(points, fill=(10, 40, 50))
    d.line(points + [points[0]], fill=color, width=max(int(k * 0.6), 2))
    d.rectangle((cx - k * 1.0, cy + 5.0 * k, cx + k * 1.0, cy + 9.0 * k), fill=(255, 140, 40))


def screen_marquee(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    """The arcade's marquee: the name of its game, VESMÍRNÁ HLÍDKA, in neon on black with the patrol ship and
    two crystals, under a neon grid running towards the viewer."""
    d.rectangle((0, 0, w, h), fill=(4, 2, 10))
    rng = random.Random(5)
    for _ in range(60):
        x, y = rng.randrange(0, w, 2), rng.randrange(0, int(h * 0.7), 2)
        level = rng.choice((120, 170, 230))
        d.rectangle((x, y, x + 1, y + 1), fill=(level, level, min(level + 30, 255)))
    horizon = int(h * 0.74)
    for i in range(6):
        t = (i + 0.5) / 6.0
        y = horizon + (h - horizon) * t * t
        d.line((0, y, w, y), fill=(150, 20, 160), width=1)
    for lane in range(-10, 11):
        d.line((w * 0.5 + lane * 6, horizon, w * 0.5 + lane * 60, h), fill=(150, 20, 160), width=1)
    d.line((0, horizon, w, horizon), fill=(255, 60, 220), width=2)
    _neon_ship(d, 40, h * 0.5 + 4, 4.0, (60, 240, 255))
    for cx, cy, r, sides, color in ((w - 46, h * 0.42, 18, 6, (255, 60, 220)), (w - 18, h * 0.22, 9, 4, (255, 230, 60))):
        poly = _regular_polygon(cx, cy, r, sides, 0.3)
        d.polygon(poly, fill=(40, 8, 44))
        d.line(poly + [poly[0]], fill=color, width=3)
    _neon_text(d, "VESMÍRNÁ HLÍDKA", w, h * 0.5 - 22, 4, (255, 255, 255), (230, 40, 200))


def backdrop_night(d: ImageDraw.ImageDraw, w: int, h: int) -> None:
    """What the window looks out on: a clear winter night, snow, a few spruces, the moon."""
    rng = random.Random(77)
    horizon = int(h * 0.50)
    for y in range(0, horizon, 4):
        t = y / float(horizon)
        d.rectangle((0, y, w, y + 4), fill=(int(8 + 22 * t), int(14 + 34 * t), int(34 + 52 * t)))
    for _ in range(170):
        x, y = rng.uniform(0, w), rng.uniform(0, horizon * 0.92)
        r = rng.choice((0.8, 0.8, 1.1, 1.5))
        level = rng.randint(120, 230)
        d.ellipse((x - r, y - r, x + r, y + r), fill=(level, level, min(level + 20, 255)))
    mx, my = w * 0.60, h * 0.17
    for radius, color in ((46, (26, 42, 78)), (34, (40, 58, 98)), (22, (226, 226, 204))):
        d.ellipse((mx - radius, my - radius, mx + radius, my + radius), fill=color)
    d.ellipse((mx - 9, my - 6, mx + 1, my + 4), fill=(200, 200, 182))
    hills = [(0, horizon + 6)] + [(x, horizon - 16 - 14 * math.sin(x / 90.0) - 9 * math.sin(x / 37.0 + 1.3)) for x in range(0, w + 1, 16)] + [(w, h), (0, h)]
    d.polygon(hills, fill=(16, 26, 46))
    d.rectangle((0, horizon + 22, w, h), fill=(58, 78, 118))
    for y in range(horizon + 22, h, 6):
        t = (y - horizon - 22) / float(h - horizon - 22)
        d.rectangle((0, y, w, y + 6), fill=(int(58 + 26 * t), int(78 + 30 * t), int(118 + 34 * t)))
    snow_line = [(0, horizon + 30)] + [(x, horizon + 24 + 7 * math.sin(x / 120.0 + 0.6)) for x in range(0, w + 1, 16)] + [(w, horizon + 60), (0, horizon + 60)]
    d.polygon(snow_line, fill=(64, 84, 124))
    for _ in range(15):
        x = rng.uniform(0, w)
        base_y = horizon + rng.uniform(26, 120)
        size = 0.55 + (base_y - horizon) / 150.0
        height, half = 150 * size, 34 * size
        dark = (7, 13, 22)
        d.rectangle((x - 3 * size, base_y - 12 * size, x + 3 * size, base_y), fill=(10, 9, 9))
        for tier in range(4):
            top_y = base_y - height + tier * height * 0.2
            bottom_y = base_y - 10 * size - (3 - tier) * height * 0.19
            reach = half * (0.45 + 0.18 * tier)
            d.polygon([(x, top_y), (x + reach, bottom_y), (x - reach, bottom_y)], fill=dark)
            d.polygon([(x, top_y), (x + reach * 0.5, top_y + (bottom_y - top_y) * 0.5), (x + reach * 0.2, top_y + (bottom_y - top_y) * 0.45)],
                      fill=(52, 70, 108))


SCREENS = {"crt_a": screen_terminal, "crt_b": screen_pixel_scene, "arcade_side": arcade_side, "arcade_marquee": screen_marquee,
           "night": backdrop_night}


def _age_paper(image: Image.Image, seed: int) -> Image.Image:
    """Slightly faded print with darker edges and a couple of fold lines."""
    rng = random.Random(seed)
    w, h = image.size
    noise = Image.effect_noise((w // 4, h // 4), 26).resize((w, h), Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.2))
    shade = Image.new("L", (w, h), 0)
    sd = ImageDraw.Draw(shade)
    sd.rectangle((0, 0, w, h), fill=70)
    sd.rectangle((14, 14, w - 14, h - 14), fill=0)
    for _ in range(2):
        y = rng.uniform(0.25, 0.75) * h
        sd.line((0, y, w, y + rng.uniform(-6, 6)), fill=34, width=3)
    shade = shade.filter(ImageFilter.GaussianBlur(9))
    out = Image.blend(image, Image.merge("RGB", (noise, noise, noise)), 0.07)
    out = Image.composite(Image.new("RGB", (w, h), (40, 30, 24)), out, shade)
    return Image.blend(out, Image.new("RGB", (w, h), (214, 196, 160)), 0.10)


def build_atlas(path: str, size: int, rects: Dict[str, Sequence[int]]) -> None:
    """Draw every poster and screen into its rectangle (x, y, w, h) and save the atlas as PNG."""
    atlas = Image.new("RGB", (size, size), (20, 18, 18))
    scale = 2
    for index, painter in enumerate(POSTERS):
        if "poster_%d" % index not in rects:        # a poster nobody hangs up: its cell is used for something else
            continue
        x, y, w, h = rects["poster_%d" % index]
        canvas = Image.new("RGB", (w * scale, h * scale), CREAM)
        painter(_ScaledDraw(canvas, scale), w, h)
        atlas.paste(_age_paper(canvas.resize((w, h), Image.LANCZOS), index), (x, y))
    for name, painter in SCREENS.items():
        x, y, w, h = rects[name]
        canvas = Image.new("RGB", (w * scale, h * scale), DARK)
        painter(_ScaledDraw(canvas, scale), w, h)
        atlas.paste(canvas.resize((w, h), Image.LANCZOS), (x, y))
    # Printed cardboard: board game covers, the chess board and the jigsaw box.
    boards = {"game_%d" % index: painter for index, painter in enumerate(GAME_COVERS)}
    boards.update({"chess": board_chess, "puzzle": cover_puzzle})
    for name, painter in boards.items():
        x, y, w, h = rects[name]
        canvas = Image.new("RGB", (w * scale, h * scale), CREAM)
        painter(_ScaledDraw(canvas, scale), w, h)
        atlas.paste(canvas.resize((w, h), Image.LANCZOS), (x, y))
    atlas.save(path)


class _ScaledDraw:
    """ImageDraw wrapper that multiplies coordinates and widths (2x supersampling)."""

    def __init__(self, image: Image.Image, scale: int):
        self._draw = ImageDraw.Draw(image)
        self._scale = scale

    def _pts(self, xy):
        if isinstance(xy[0], (tuple, list)):
            return [(p[0] * self._scale, p[1] * self._scale) for p in xy]
        return [v * self._scale for v in xy]

    def rectangle(self, xy, fill=None, outline=None, width=1):
        x0, y0, x1, y1 = self._pts(xy)
        self._draw.rectangle((min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)), fill=fill, outline=outline, width=width * self._scale)

    def rounded_rectangle(self, xy, radius, fill=None, outline=None, width=1):
        self._draw.rounded_rectangle(self._pts(xy), radius * self._scale, fill=fill, outline=outline, width=width * self._scale)

    def ellipse(self, xy, fill=None, outline=None, width=1):
        self._draw.ellipse(self._pts(xy), fill=fill, outline=outline, width=width * self._scale)

    def polygon(self, xy, fill=None):
        self._draw.polygon(self._pts(xy), fill=fill)

    def line(self, xy, fill=None, width=1):
        self._draw.line(self._pts(xy), fill=fill, width=width * self._scale)
