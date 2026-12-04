"""Puts the pieces together: a card face, the back, the box cover, the atlas and the sample sheet."""

from __future__ import annotations

import math
import random
from types import ModuleType
from typing import List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from . import pictures as P
from .draw import Color, arc, polar
from .plate import Plate, render

CELL: Tuple[int, int] = (320, 448)
ATLAS_COLUMNS = 8
ATLAS_ROWS = 7
CARD_COUNT = 54
BACK = 54
BLANK = 55
CORNER = 18.0          # corner radius of the card in cell pixels (3.5 mm of 63 mm)
PICTURE = 90.0         # half the size of the picture in the middle of a face

NUMBER = (66.0, 68.0, 44.0)      # number medallion: centre and radius (top left; bottom right when flipped)
SUIT = (276.0, 44.0, 20.0)       # suit medallion (top right; bottom left when flipped)
POWER = (160.0, 394.0, 15.0)     # power badge (bottom middle; top middle when flipped)


# ------------------------------------------------------------------------------------------------
# Frame
# ------------------------------------------------------------------------------------------------

def _edge(p: Plate, w: float, h: float) -> None:
    """Two lines along the edge of the card. Drawn last: nothing may break them."""
    p.gold.rrect(9.0, 9.0, w - 9.0, h - 9.0, 15.0, outline=255, width=1.8)
    p.gold.rrect(14.5, 14.5, w - 14.5, h - 14.5, 10.5, outline=255, width=0.8)


def _borders(p: Plate, w: float, h: float) -> None:
    """The edge lines and a double line further in."""
    _edge(p, w, h)
    p.gold.rrect(24.0, 24.0, w - 24.0, h - 24.0, 3.0, outline=255, width=1.1)
    p.gold.rrect(28.5, 28.5, w - 28.5, h - 28.5, 1.5, outline=255, width=0.6)


def _gem(p: Plate, points: Sequence[Tuple[float, float]], color: Optional[Color]) -> None:
    if color is None:
        p.poly(points, "foil")
    else:
        p.ink.poly(points, color)


def _ornaments(p: Plate, w: float, h: float, color: Optional[Color]) -> None:
    """A diamond with a gem on the left side and on the top of the frame, beads along the double line."""
    x, y = 26.25, h * 0.5
    p.shape([(x, y - 17.0), (x + 8.5, y), (x, y + 17.0), (x - 8.5, y)], 1.1)
    _gem(p, [(x, y - 9.5), (x + 4.4, y), (x, y + 9.5), (x - 4.4, y)], color)
    for step, r in ((25.0, 1.5), (32.0, 1.15), (38.0, 0.85)):
        p.dot(x, y - step, r)
        p.dot(x, y + step, r)
    x, y = w * 0.5, 26.25
    p.shape([(x - 17.0, y), (x, y - 8.5), (x + 17.0, y), (x, y + 8.5)], 1.1)
    _gem(p, [(x - 9.5, y), (x, y - 4.4), (x + 9.5, y), (x, y + 4.4)], color)
    for step, r in ((25.0, 1.5), (32.0, 1.15), (38.0, 0.85)):
        p.dot(x - step, y, r)
        p.dot(x + step, y, r)


def _number(p: Plate, label: str) -> None:
    cx, cy, r = NUMBER
    p.knock_ellipse(cx, cy, r + 9.0, r + 9.0)
    p.line(arc(cx, cy, r + 6.0, r + 6.0, -14, 104), 0.8)
    for a in (-14.0, 104.0):
        x, y = polar(cx, cy, r + 6.0, a)
        p.dot(x, y, 1.6)
    p.line(arc(cx, cy, r + 10.5, r + 10.5, 20, 70), 0.6)
    x, y = polar(cx, cy, r + 17.0, 45.0)
    P.sparkle(p, x, y, 4.2, "foil")
    p.disc(cx, cy, r, 2.0, wash=130)
    p.ring(cx, cy, r - 5.0, 0.8)
    single = len(label) == 1
    height = 52.0 if single else 41.0
    lift = 3.0 if label in ("6", "9") else 0.0
    p.text(label, cx, cy - height * 0.5 - lift, height, weight=0.185 if single else 0.195, gap=0.15, inline=0.2)
    if lift:
        # 6 and 9 look alike when the card lies the other way round: a bar marks the foot of the numeral.
        p.line([(cx - 9.0, cy + height * 0.5 + 3.5), (cx + 9.0, cy + height * 0.5 + 3.5)], 2.4)


def _suit(p: Plate, symbol: str, color: Optional[Color]) -> None:
    cx, cy, r = SUIT
    p.knock_ellipse(cx, cy, r + 9.5, r + 9.5)
    for k in range(16):
        a = k * 22.5
        p.line([polar(cx, cy, r + 3.4, a), polar(cx, cy, r + (7.2 if k % 2 == 0 else 5.4), a)], 0.7)
    p.disc(cx, cy, r, 1.5, wash=130)
    p.ring(cx, cy, r - 3.6, 0.6)
    if color is None:
        P.sparkle(p, cx, cy, 12.0, "foil", 0.22)
    else:
        P.SUIT_SYMBOLS[symbol](p.ink, cx, cy - 0.5, 11.0, color)


def _power(p: Plate, power: str) -> None:
    cx, cy, r = POWER
    for step, size in ((22.0, 1.4), (28.5, 1.0)):
        p.dot(cx - step, cy, size)
        p.dot(cx + step, cy, size)
    p.disc(cx, cy, r, 1.3, wash=110)
    P.POWER_ICONS[power](p.foil, cx, cy, 8.4, 255, 0)


def _stars(p: Plate, w: float, h: float, seed: int, count: int, clear: float) -> None:
    """Small stars and dots scattered around the picture: many on a good card, almost none on a bad one."""
    rnd = random.Random(seed)
    cx, cy = w * 0.5, h * 0.5
    keep_out = [(NUMBER[0], NUMBER[1], NUMBER[2] + 26.0), (SUIT[0], SUIT[1], SUIT[2] + 18.0), (POWER[0], POWER[1], POWER[2] + 14.0)]
    keep_out += [(w - x, h - y, r) for x, y, r in keep_out]
    placed: List[Tuple[float, float]] = []
    tries = 0
    while len(placed) < count and tries < 600:
        tries += 1
        x, y = rnd.uniform(42.0, w - 42.0), rnd.uniform(74.0, h - 74.0)
        if math.hypot(x - cx, y - cy) < clear:
            continue
        if any(math.hypot(x - ax, y - ay) < ar for ax, ay, ar in keep_out):
            continue
        if any(math.hypot(x - px, y - py) < 19.0 for px, py in placed):
            continue
        placed.append((x, y))
    for index, (x, y) in enumerate(placed):
        kind = index % 5
        if kind == 0:
            P.sparkle(p, x, y, rnd.uniform(4.6, 6.6))
        elif kind == 1:
            P.sparkle(p, x, y, rnd.uniform(3.2, 4.4), "foil")
        else:
            p.dot(x, y, rnd.uniform(0.8, 1.5))


# ------------------------------------------------------------------------------------------------
# Cards
# ------------------------------------------------------------------------------------------------

def face(ed: ModuleType, card: int, scale: float = 1.0) -> Image.Image:
    return render(face_plate(ed, card, scale), ed)


def face_plate(ed: ModuleType, card: int, scale: float = 1.0) -> Plate:
    """Card id 0..51: suit = id // 13, rank = id % 13 + 1. 52 and 53 are the jokers (day and night)."""
    w, h = CELL
    p = Plate(w, h, scale)
    joker = card >= 52
    rank = 0 if joker else card % 13 + 1
    suit = None if joker else ed.SUITS[card // 13]
    color: Optional[Color] = None if suit is None else suit["color"]
    symbol = "" if suit is None else str(suit["symbol"])
    power = ed.POWERS.get(rank, "")

    _borders(p, w, h)
    for turned in (False, True):
        with (p.flipped() if turned else _no_flip()):
            _ornaments(p, w, h, color)
            _number(p, str(rank))
            _suit(p, symbol, color)
            if power:
                _power(p, power)
    _edge(p, w, h)
    _stars(p, w, h, 100 + rank * 7 + (card == 53), max(3, 17 - rank), PICTURE * 1.24)
    if joker:
        P.weather_rainbow(p, w * 0.5, h * 0.5 + 4.0, PICTURE, ed.RAINBOW, night=card == 53)
    else:
        P.RANK_PICTURES[ed.RANKS[rank][0]](p, w * 0.5, h * 0.5, PICTURE)
    return p


class _no_flip:
    def __enter__(self) -> None:
        return None

    def __exit__(self, *args: object) -> None:
        return None


def blank(ed: ModuleType, scale: float = 1.0) -> Image.Image:
    return render(blank_plate(ed, scale), ed)


def blank_plate(ed: ModuleType, scale: float = 1.0) -> Plate:
    """The face side of a card whose face nobody may see yet: the frame only."""
    w, h = CELL
    p = Plate(w, h, scale)
    _borders(p, w, h)
    return p


def _fan(p: Plate, cx: float, cy: float, a0: float, a1: float, radii: Sequence[float]) -> None:
    """Concentric arcs (an art-deco fan) that cover what is behind them."""
    p.knock_ellipse(cx, cy, radii[0], radii[0])
    for index, r in enumerate(radii):
        p.line(arc(cx, cy, r, r, a0, a1, 40), 1.1 if index % 2 == 0 else 0.6, round_caps=False)


def back(ed: ModuleType, scale: float = 1.0) -> Image.Image:
    return render(back_plate(ed, scale), ed)


def back_plate(ed: ModuleType, scale: float = 1.0) -> Plate:
    """The same either way up, so a card's direction gives nothing away."""
    w, h = CELL
    p = Plate(w, h, scale)
    cx, cy = w * 0.5, h * 0.5
    half_w, half_h = cx - 30.0, cy - 30.0
    for k in range(48):
        a = math.radians(k * 7.5)
        ca, sa = math.cos(a), math.sin(a)
        reach = min(half_w / max(abs(ca), 1e-6), half_h / max(abs(sa), 1e-6))
        long = k % 2 == 0
        r1 = reach if long else 60.0 + (reach - 60.0) * 0.60
        p.line([(cx + ca * 60.0, cy + sa * 60.0), (cx + ca * r1, cy + sa * r1)], 0.85 if long else 0.6)
        if not long:
            p.dot(cx + ca * (r1 + 4.0), cy + sa * (r1 + 4.0), 1.2)
    for turned in (False, True):
        with (p.flipped() if turned else _no_flip()):
            _fan(p, 28.5, 28.5, 0, 90, (52.0, 43.0, 34.0, 25.0, 16.0))
            _fan(p, w - 28.5, 28.5, 90, 180, (52.0, 43.0, 34.0, 25.0, 16.0))
            _fan(p, cx, 28.5, 0, 180, (30.0, 22.0, 14.0))
            _fan(p, 28.5, cy, -90, 90, (30.0, 22.0, 14.0))
    p.knock_ellipse(cx, cy, 58.0, 58.0, 120)
    p.ring(cx, cy, 58.0, 1.8)
    p.ring(cx, cy, 52.5, 0.7)
    P.rainbow(p, cx, cy, 46.0, 4.4, ed.RAINBOW, 0.5, 0.0, 360.0)
    P.sparkle(p, cx, cy, 14.5, "gold", 0.22)
    for k in range(4):
        x, y = polar(cx, cy, 9.5, k * 90.0 + 45.0)
        p.dot(x, y, 1.0)
    _borders(p, w, h)
    return p


def box_cover(ed: ModuleType, size: Tuple[int, int] = (360, 510), scale: float = 1.0) -> Image.Image:
    w, h = size
    p = Plate(w, h, scale)
    cx, foot = w * 0.5, 250.0
    for k in range(25):
        a = 180.0 + k * 7.5
        long = k % 2 == 0
        p.line([polar(cx, foot, 121.0, a), polar(cx, foot, 148.0 if long else 134.0, a)], 0.9 if long else 0.6)
    P.rainbow(p, cx, foot, 113.0, 11.0, ed.RAINBOW, 0.9)
    P.cloud(p, cx - 80.0, foot - 2.0, 62.0)
    P.cloud(p, cx + 80.0, foot - 2.0, 62.0)
    P.sparkle(p, cx, foot - 20.0, 19.0, "foil", 0.20)
    for k in range(4):
        x, y = polar(cx, foot - 20.0, 13.0, k * 90.0 + 45.0)
        p.dot(x, y, 1.3)
    for x, y, r, layer in ((62, 74, 5.5, "gold"), (300, 88, 6.5, "gold"), (112, 58, 3.6, "foil"), (252, 56, 4.0, "foil"),
                           (180, 62, 4.6, "gold"), (48, 168, 3.6, "foil"), (318, 176, 4.0, "gold")):
        P.sparkle(p, float(x), float(y), r, layer)
    for x, y, r in ((84, 112, 1.3), (276, 124, 1.1), (150, 46, 1.0), (214, 44, 1.2), (44, 122, 1.0), (322, 128, 1.2),
                    (60, 214, 1.1), (304, 222, 1.0)):
        p.dot(float(x), float(y), r)

    p.text(ed.GAME, cx, 332.0, 62.0, weight=0.18, gap=0.17)
    for sign in (-1.0, 1.0):
        x0, x1 = cx + sign * 106.0, cx + sign * 138.0
        p.line([(x0, 363.0), (x1, 363.0)], 0.9)
        p.poly([(x1, 358.0), (x1 + sign * 5.0, 363.0), (x1, 368.0), (x1 - sign * 5.0, 363.0)], "foil")
    p.line([(70.0, 414.0), (cx - 10.0, 414.0)], 0.7)
    p.line([(cx + 10.0, 414.0), (w - 70.0, 414.0)], 0.7)
    p.poly([(cx, 409.5), (cx + 5.5, 414.0), (cx, 418.5), (cx - 5.5, 414.0)])
    for index, suit in enumerate(ed.SUITS):
        x = cx + (index - 1.5) * 46.0
        p.disc(x, 450.0, 16.0, 0.9, wash=120)
        P.SUIT_SYMBOLS[str(suit["symbol"])](p.ink, x, 449.5, 9.0, suit["color"])
    for turned in (False, True):
        with (p.flipped() if turned else _no_flip()):
            _fan(p, 28.5, 28.5, 0, 90, (34.0, 26.0, 18.0, 10.0))
            _fan(p, w - 28.5, 28.5, 90, 180, (34.0, 26.0, 18.0, 10.0))
    _borders(p, w, h)
    return render(p, ed)


def atlas(ed: ModuleType) -> Tuple[Image.Image, Image.Image]:
    """All faces by card id, then the back and the blank face, 8 x 7 cells.

    Returns the colour atlas and the foil atlas of the same layout: red = gold foil, green = rainbow
    foil, blue = the lighter areas. The game gives the foil its shine from the second one.
    """
    size = (CELL[0] * ATLAS_COLUMNS, CELL[1] * ATLAS_ROWS)
    sheet = Image.new("RGB", size, ed.NAVY)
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


# ------------------------------------------------------------------------------------------------
# Sample sheet (for choosing the look; not used by the game)
# ------------------------------------------------------------------------------------------------

TABLE: Color = (92, 66, 46)
CAPTION: Color = (240, 230, 210)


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


def sample_sheet(ed: ModuleType) -> Image.Image:
    # Captions of the sheet only (never in the game art): a system font, because they need Czech letters.
    font = ImageFont.truetype("segoeui.ttf", 26)
    small_font = ImageFont.truetype("segoeui.ttf", 18)
    cw, ch = CELL
    sheet = Image.new("RGB", (2140, 1250), TABLE)
    d = ImageDraw.Draw(sheet)
    d.text((30, 16), "%s – edice %s – vzorový arch v02 (styl A, kresleno kódem)" % (ed.GAME, ed.NAME), font=font, fill=CAPTION)

    picks = [0, 13 + 3, 13 + 5, 39 + 8, 26 + 11, 39 + 12]      # 1, 4, 6, 9, 12, 13
    faces = [face(ed, card) for card in picks]
    for index, picture in enumerate(faces):
        _place(sheet, picture, 30 + index * 350, 64, cw)

    y2 = 64 + ch + 54
    joker, night, reverse = face(ed, 52), face(ed, 53), back(ed)
    _place(sheet, joker, 30, y2, cw)
    _place(sheet, reverse, 380, y2, cw)
    cover = box_cover(ed)
    _place(sheet, cover, 730, y2, round(ch * cover.width / cover.height), 12.0)

    # The weather ladder: the picture of every rank.
    x0, pw, ph = 1080, 134, 100
    for rank in range(0, 14):
        col, row = rank % 7, rank // 7
        p = Plate(pw, ph)
        if rank == 0:
            P.weather_rainbow(p, pw * 0.5, ph * 0.5 + 2.0, 40.0, ed.RAINBOW)
        else:
            P.RANK_PICTURES[ed.RANKS[rank][0]](p, pw * 0.5, ph * 0.5, 40.0)
        px, py = x0 + col * (pw + 12), y2 + row * (ph + 36)
        chip = _rounded(render(p, ed), 10.0)
        sheet.paste(chip, (px, py), chip)
        d.text((px + 2, py + ph + 4), "%d %s" % (rank, "duha (žolík)" if rank == 0 else ed.RANKS[rank][1]), font=small_font, fill=CAPTION)

    # Suits and power icons.
    ys = y2 + 2 * (ph + 36) + 16
    for index, suit in enumerate(ed.SUITS):
        p = Plate(60, 60)
        p.disc(30.0, 30.0, 26.0, 1.5, wash=130)
        P.SUIT_SYMBOLS[str(suit["symbol"])](p.ink, 30.0, 29.5, 15.0, suit["color"])
        chip = _rounded(render(p, ed), 10.0)
        sheet.paste(chip, (x0 + index * 180, ys), chip)
        d.text((x0 + index * 180 + 70, ys + 18), str(suit["name"]), font=small_font, fill=CAPTION)
    for index, (name, label) in enumerate((("eye", "7–8 svoje karta"), ("keyhole", "9–10 cizí karta"), ("swap", "11–12 výměna"))):
        p = Plate(60, 60)
        p.disc(30.0, 30.0, 26.0, 1.5, wash=110)
        P.POWER_ICONS[name](p.foil, 30.0, 30.0, 15.0, 255, 0)
        chip = _rounded(render(p, ed), 10.0)
        tx, ty = x0 + index * 240, ys + 78
        sheet.paste(chip, (tx, ty), chip)
        d.text((tx + 70, ty + 18), label, font=small_font, fill=CAPTION)

    # How the cards read from the seat: about 90 px and 50 px wide.
    y3 = y2 + ch + 46
    d.text((30, y3), "Ze židle (šířka 90 px a 50 px):", font=small_font, fill=CAPTION)
    for index, picture in enumerate(faces + [joker, night, reverse]):
        _place(sheet, picture, 30 + index * 112, y3 + 34, 90)
        _place(sheet, picture, 1080 + index * 68, y3 + 60, 50)
    return sheet
