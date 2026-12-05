"""Puts the pieces together: a card face, the back, the box cover, the atlas and the sample sheet.

A plain card has only a border, a big number in two opposite corners and the picture of its rank.
A card with a power also has a band of foil with one word cut out of it in the bottom left corner
(repeated turned in the top right, so it reads from both sides of the table). The four cards of a
rank look the same: the game has no use for suits.
"""

from __future__ import annotations

import math
import random
from types import ModuleType
from typing import List, Optional, Tuple

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from . import pictures as P
from .draw import Color, draw_text, text_width
from .plate import Plate, render

CELL: Tuple[int, int] = (320, 448)
ATLAS_COLUMNS = 8
ATLAS_ROWS = 7
CARD_COUNT = 54
BACK = 54
BLANK = 55
CORNER = 18.0                    # corner radius of the card in cell pixels
PICTURE = 84.0                   # half the size of the picture in the middle of a face

INDEX = (52.0, 26.0, 60.0)       # corner number: middle, top and height of a single numeral
BAND = (22.0, 378.0, 48.0)       # power band: left edge, top, height
BAND_PAD = 20.0                  # from the end of the band to the word
WORD = 27.0                      # height of the word in the band


# ------------------------------------------------------------------------------------------------
# Cards
# ------------------------------------------------------------------------------------------------

def _frame(p: Plate, w: float, h: float) -> None:
    p.gold.rrect(11.0, 11.0, w - 11.0, h - 11.0, 13.0, outline=255, width=2.2)


def _index(p: Plate, label: str) -> None:
    cx, top, full = INDEX
    single = len(label) == 1
    height = full if single else 48.0
    y = top + (full - height) * 0.5
    p.text(label, cx, y, height, weight=0.17 if single else 0.18, gap=0.13, inline=0.0)
    if label in ("6", "9"):
        # 6 and 9 look alike when the card lies the other way round: a bar marks the foot of the numeral.
        p.line([(cx - 11.0, y + height + 7.0), (cx + 11.0, y + height + 7.0)], 2.6)


def _band(p: Plate, word: str) -> None:
    """A solid plate of foil with the word cut out of it: it shows from across the table."""
    left, top, height = BAND
    right = left + BAND_PAD + text_width(word, WORD, 0.15) + BAND_PAD
    p.blob([("r", left, top, right, top + height, height * 0.5)], 1.6)
    p.gold.rrect(left, top, right, top + height, height * 0.5, fill=255)
    # A little below the middle: the accents of Š, Ý and Ě stand above the letters.
    draw_text(p.gold, word, left + BAND_PAD, top + (height - WORD) * 0.5 + 2.5, WORD, 0, 0.17, 0.15, "l")


class _no_flip:
    def __enter__(self) -> None:
        return None

    def __exit__(self, *args: object) -> None:
        return None


def face_plate(ed: ModuleType, card: int, scale: float = 1.0) -> Plate:
    """Card id 0..51: rank = id % 13 + 1 (four cards of every rank). 52 and 53 are the jokers (day and night)."""
    w, h = CELL
    p = Plate(w, h, scale)
    joker = card >= 52
    rank = 0 if joker else card % 13 + 1
    word = ed.POWERS.get(rank, "")
    if joker:
        P.weather_rainbow(p, w * 0.5, h * 0.5 + 4.0, PICTURE, ed.RAINBOW, night=card == 53)
    else:
        P.RANK_PICTURES[ed.RANKS[rank][0]](p, w * 0.5, h * 0.5, PICTURE)
    for turned in (False, True):
        with (p.flipped() if turned else _no_flip()):
            _index(p, str(rank))
            if word:
                _band(p, word)
    _frame(p, w, h)
    return p


def face(ed: ModuleType, card: int, scale: float = 1.0) -> Image.Image:
    return render(face_plate(ed, card, scale), ed)


def blank_plate(ed: ModuleType, scale: float = 1.0) -> Plate:
    """The face side of a card whose face nobody may see yet: the border only."""
    w, h = CELL
    p = Plate(w, h, scale)
    _frame(p, w, h)
    return p


def blank(ed: ModuleType, scale: float = 1.0) -> Image.Image:
    return render(blank_plate(ed, scale), ed)


def back_plate(ed: ModuleType, scale: float = 1.0) -> Plate:
    """A quiet lattice of dots inside the border. The same either way up, so a card's direction gives nothing away."""
    w, h = CELL
    p = Plate(w, h, scale)
    cx, cy = w * 0.5, h * 0.5
    step_x, step_y = 18.0, 15.6
    for row in range(-14, 15):
        shift = step_x * 0.5 if row % 2 else 0.0
        for col in range(-9, 9):
            x, y = cx + col * step_x + shift, cy + row * step_y
            if 32.0 <= x <= w - 32.0 and 32.0 <= y <= h - 32.0:
                p.dot(x, y, 1.15)
    p.gold.rrect(21.0, 21.0, w - 21.0, h - 21.0, 5.0, outline=255, width=0.9)
    _frame(p, w, h)
    return p


def back(ed: ModuleType, scale: float = 1.0) -> Image.Image:
    return render(back_plate(ed, scale), ed)


BOX_COVER_SIZE: Tuple[int, int] = (420, 504)     # the lid of the box, 0.20 x 0.24 m
BOX_SIDE_SIZE: Tuple[int, int] = (960, 260)      # a long side of the lid, 0.24 x 0.065 m


def box_cover(ed: ModuleType, size: Tuple[int, int] = BOX_COVER_SIZE, scale: float = 1.0) -> Image.Image:
    """The edition's picture (a rainbow between two clouds) over the name of the game.

    Drawn for a cover 360 px wide and placed in the middle of a cover of any size."""
    w, h = size
    p = Plate(w, h, scale)
    k = w / 360.0
    cx, foot = w * 0.5, h * 0.45
    P.rainbow(p, cx, foot, 113.0 * k, 11.0 * k, ed.RAINBOW, 0.9 * k)
    P.cloud(p, cx - 80.0 * k, foot - 2.0 * k, 62.0 * k)
    P.cloud(p, cx + 80.0 * k, foot - 2.0 * k, 62.0 * k)
    p.text(ed.GAME, cx, foot + 82.0 * k, 62.0 * k, weight=0.18, gap=0.17)
    p.line([(cx - 74.0 * k, foot + 168.0 * k), (cx + 74.0 * k, foot + 168.0 * k)], 1.4 * k)
    _frame(p, w, h)
    return render(p, ed)


def box_side(ed: ModuleType, size: Tuple[int, int] = BOX_SIDE_SIZE, scale: float = 1.0) -> Image.Image:
    """A side of the lid: the name of the game between two short gold lines, so the box reads from
    the shelf, where it lies flat. No frame: the game crops the middle of it for the short sides and
    a little of its top and bottom for the long ones."""
    w, h = size
    p = Plate(w, h, scale)
    cx, mid = w * 0.5, h * 0.5
    height = h * 0.42
    half = text_width(ed.GAME, height, 0.17) * 0.5
    top = mid - height * 0.36             # a little low: the caron of Š rises above the letters
    p.text(ed.GAME, cx, top, height, weight=0.18, gap=0.17)
    for side in (-1.0, 1.0):
        p.line([(cx + side * (half + 30.0), top + height * 0.5), (cx + side * (half + 110.0), top + height * 0.5)], 2.6)
    return render(p, ed)


def atlas(ed: ModuleType) -> Tuple[Image.Image, Image.Image]:
    """All faces by card id, then the back and the blank face, 8 x 7 cells.

    Returns the colour atlas and the foil atlas of the same layout: red = gold foil, green = rainbow
    foil, blue = the lighter areas. The game gives the foil its shine from the second one.
    """
    size = (CELL[0] * ATLAS_COLUMNS, CELL[1] * ATLAS_ROWS)
    sheet = Image.new("RGB", size, ed.PAPER)
    foil = Image.new("RGB", size, (0, 0, 0))
    plates: List[Plate] = [face_plate(ed, card) for card in range(CARD_COUNT)] + [back_plate(ed), blank_plate(ed)]
    for index, plate in enumerate(plates):
        at = ((index % ATLAS_COLUMNS) * CELL[0], (index // ATLAS_COLUMNS) * CELL[1])
        sheet.paste(render(plate, ed), at)
        foil.paste(Image.merge("RGB", (plate.gold.result(), plate.foil.result(), plate.wash.result())), at)
    return sheet, foil


def linen(size: int = 128, threads: int = 8) -> Image.Image:
    """A tiling normal map of a fine linen finish, the embossing of a playing card."""
    def height(x: int, y: int) -> float:
        u, v = 2.0 * math.pi * threads * x / size, 2.0 * math.pi * threads * y / size
        return 0.5 * math.sin(u) * math.sin(v) + 0.18 * math.sin(u * 2.0 + 1.3) + 0.18 * math.sin(v * 2.0 + 0.4)

    pixels: List[Tuple[int, int, int]] = []
    for y in range(size):
        for x in range(size):
            dx = (height(x + 1, y) - height(x - 1, y)) * 0.9
            dy = (height(x, y + 1) - height(x, y - 1)) * 0.9
            length = math.sqrt(dx * dx + dy * dy + 1.0)
            pixels.append((round(127.5 - 127.5 * dx / length), round(127.5 - 127.5 * dy / length), round(127.5 + 127.5 / length)))
    image = Image.new("RGB", (size, size))
    image.putdata(pixels)
    return image


PAPER_TONE: Color = (238, 232, 217)     # plain paper of the score pad and the rules leaflet


def _tiling_noise(rng: random.Random, size: int, cells: int) -> Image.Image:
    """Smooth random values (L, around 128), `cells` blobs across, that tile without a seam."""
    small = Image.new("L", (cells, cells))
    small.putdata([rng.randint(0, 255) for _ in range(cells * cells)])
    tiled = Image.new("L", (cells * 3, cells * 3))
    for i in range(3):
        for j in range(3):
            tiled.paste(small, (i * cells, j * cells))
    return tiled.resize((size * 3, size * 3), Image.BICUBIC).crop((size, size, size * 2, size * 2))


def paper(size: int = 256, seed: int = 7) -> Image.Image:
    """A tiling picture of plain paper: warm off-white, a little cloudy, with fine fibres and grain.
    In full light; the game dims it where the lamp hangs right above."""
    rng = random.Random(seed)
    cloud = _tiling_noise(rng, size, 5)
    mottle = _tiling_noise(rng, size, 22)
    fibres = Image.new("L", (size, size), 128)
    d = ImageDraw.Draw(fibres)
    for _ in range(700):
        x, y = rng.uniform(0, size), rng.uniform(0, size)
        angle = rng.uniform(0.0, math.pi)
        step = rng.uniform(1.5, 5.5)
        bend = rng.uniform(-0.35, 0.35)
        tone = 128 + rng.choice((-1, 1)) * rng.randint(18, 40)
        points = [(x, y)]
        for _k in range(3):
            angle += bend
            x, y = x + math.cos(angle) * step, y + math.sin(angle) * step
            points.append((x, y))
        for ox in (-size, 0, size):          # drawn once per neighbouring tile, so it tiles
            for oy in (-size, 0, size):
                d.line([(px + ox, py + oy) for px, py in points], fill=tone, width=1)
    fibres = fibres.filter(ImageFilter.GaussianBlur(0.45))
    pixels: List[Tuple[int, int, int]] = []
    for c, m, f in zip(cloud.getdata(), mottle.getdata(), fibres.getdata()):
        grain = rng.uniform(-1.0, 1.0) * 0.012
        light = 1.0 + (c - 128) / 128.0 * 0.035 + (m - 128) / 128.0 * 0.02 + (f - 128) / 128.0 * 0.10 + grain
        pixels.append(tuple(max(0, min(255, round(v * light))) for v in PAPER_TONE))
    image = Image.new("RGB", (size, size))
    image.putdata(pixels)
    return image


# ------------------------------------------------------------------------------------------------
# Sample sheet (for looking at the art outside the game; not used by the game)
# ------------------------------------------------------------------------------------------------

TABLE: Color = (150, 92, 52)
CAPTION: Color = (255, 246, 226)
SHADE: Color = (40, 22, 10)


def _rounded(card: Image.Image, radius: float) -> Image.Image:
    mask = Image.new("L", (card.width * 4, card.height * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), radius=radius * 4, fill=255)
    out = card.convert("RGBA")
    out.putalpha(mask.resize(card.size, Image.LANCZOS))
    return out


def _place(sheet: Image.Image, card: Image.Image, x: int, y: int, width: int, corner: float = CORNER) -> None:
    """Pastes a card `width` pixels wide with round corners and a soft shadow."""
    scale = width / card.width
    small = card if width == card.width else card.resize((width, round(card.height * scale)), Image.LANCZOS)
    piece = _rounded(small, corner * scale)
    shadow = Image.new("RGBA", (piece.width + 40, piece.height + 40), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 130), (20, 24), piece.split()[3])
    blurred = shadow.filter(ImageFilter.GaussianBlur(7))
    sheet.paste(blurred, (x - 20, y - 20), blurred)
    sheet.paste(piece, (x, y), piece)


def _tiled(picture: Image.Image, size: Tuple[int, int]) -> Image.Image:
    """Fills `size` with the picture, every other tile mirrored so the joins do not show as steps."""
    out = Image.new("RGB", size)
    flip_x = picture.transpose(Image.FLIP_LEFT_RIGHT)
    for row in range(size[1] // picture.height + 1):
        for col in range(size[0] // picture.width + 1):
            tile = flip_x if col % 2 else picture
            if row % 2:
                tile = tile.transpose(Image.FLIP_TOP_BOTTOM)
            out.paste(tile, (col * picture.width, row * picture.height))
    return out


def _caption(d: ImageDraw.ImageDraw, at: Tuple[int, int], text: str, font: ImageFont.FreeTypeFont) -> None:
    d.text((at[0] + 2, at[1] + 2), text, font=font, fill=SHADE)
    d.text(at, text, font=font, fill=CAPTION)


def sample_sheet(ed: ModuleType, table: Optional[Image.Image] = None) -> Image.Image:
    """A few faces, the back and the box cover, laid on a photo of the table (or on a plain brown)."""
    # Captions of the sheet only (never in the game art): a system font, because they need Czech letters.
    font = ImageFont.truetype("segoeuib.ttf", 28)
    small_font = ImageFont.truetype("segoeui.ttf", 19)
    big, seat, far = 250, 134, 73
    big_height = round(big * CELL[1] / CELL[0])
    size = (30 + 8 * (big + 18) + 12, 70 + big_height + 80 + round(seat * CELL[1] / CELL[0]) + 40)
    sheet = _tiled(table.convert("RGB"), size) if table is not None else Image.new("RGB", size, TABLE)
    d = ImageDraw.Draw(sheet)
    _caption(d, (30, 16), "%s – edice %s – vzorový arch v04" % (ed.GAME, ed.NAME), font)
    picks = [0, 13 + 4, 26 + 7, 39 + 9, 11, 52]       # 1, 5, 8 (KUK), 10 (ŠPEH), 12 (VÝMĚNA), joker
    cards = [face(ed, card) for card in picks] + [back(ed)]
    for col, card in enumerate(cards):
        _place(sheet, card, 30 + col * (big + 18), 70, big)
    cover = box_cover(ed)
    _place(sheet, cover, 30 + len(cards) * (big + 18), 70, round(big_height * cover.width / cover.height), 12.0)
    y = 70 + big_height + 34
    _caption(d, (30, y), "ze židle v klidu", small_font)
    for col, card in enumerate(cards):
        _place(sheet, card, 30 + col * (seat + 14), y + 36, seat)
    x = 30 + len(cards) * (seat + 14) + 40
    _caption(d, (x, y), "karty naproti", small_font)
    for col, card in enumerate(cards):
        _place(sheet, card, x + col * (far + 10), y + 36, far)
    return sheet
