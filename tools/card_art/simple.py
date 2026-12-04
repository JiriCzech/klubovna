"""A simpler look of the cards, and a sheet that shows it in several palettes on a photo of the table.

A plain card has only a border, a big number with the suit symbol under it in two opposite corners,
and the picture of its rank. A card with a power also has a band with an icon and one word in the
bottom left corner (repeated turned in the top right, so it reads from both sides of the table).
"""

from __future__ import annotations

from types import ModuleType, SimpleNamespace
from typing import Any, Dict, List, Optional, Tuple

from PIL import Image, ImageDraw, ImageFont

from . import pictures as P
from .compose import CELL, _no_flip, _place
from .draw import Color, draw_text, text_width
from .plate import Plate, render

INDEX = (52.0, 26.0, 60.0)       # corner number: middle, top and height of a single numeral
SUIT_Y = 122.0                   # middle of the suit symbol under the number
SUIT_SIZE = 19.0
PICTURE = 84.0                   # half the size of the picture in the middle
BAND = (22.0, 372.0, 54.0)       # power band: left edge, top, height
WORD = 27.0                      # height of the word in the band

# The word on the band of a power card, by its icon.
POWER_WORDS: Dict[str, str] = {"eye": "KUK", "keyhole": "ŠPEH", "swap": "VÝMĚNA"}


def _frame(p: Plate, w: float, h: float) -> None:
    p.gold.rrect(11.0, 11.0, w - 11.0, h - 11.0, 13.0, outline=255, width=2.2)


def _index(p: Plate, label: str, symbol: str, color: Optional[Color]) -> None:
    cx, top, full = INDEX
    single = len(label) == 1
    height = full if single else 48.0
    y = top + (full - height) * 0.5
    p.text(label, cx, y, height, weight=0.17 if single else 0.18, gap=0.13, inline=0.0)
    if label in ("6", "9"):
        # 6 and 9 look alike when the card lies the other way round: a bar marks the foot of the numeral.
        p.line([(cx - 11.0, y + height + 7.0), (cx + 11.0, y + height + 7.0)], 2.6)
    if color is None:
        P.sparkle(p, cx, SUIT_Y, SUIT_SIZE, "foil", 0.22)
    else:
        P.SUIT_SYMBOLS[symbol](p.ink, cx, SUIT_Y, SUIT_SIZE, color)


def _band(p: Plate, icon: str) -> None:
    """A solid plate of foil with the icon and the word cut out of it: it shows from across the table."""
    left, top, height = BAND
    word = POWER_WORDS[icon]
    right = left + 58.0 + text_width(word, WORD, 0.15) + 19.0
    p.blob([("r", left, top, right, top + height, height * 0.5)], 1.6)
    p.gold.rrect(left, top, right, top + height, height * 0.5, fill=255)
    P.POWER_ICONS[icon](p.gold, left + 31.0, top + height * 0.5, 14.5, 0, 255)
    draw_text(p.gold, word, left + 58.0, top + (height - WORD) * 0.5 + 2.5, WORD, 0, 0.17, 0.15, "l")


def face_plate(ed: Any, card: int, scale: float = 1.0) -> Plate:
    """Card id 0..51: suit = id // 13, rank = id % 13 + 1. 52 and 53 are the jokers (day and night)."""
    w, h = CELL
    p = Plate(w, h, scale)
    joker = card >= 52
    rank = 0 if joker else card % 13 + 1
    suit = None if joker else ed.SUITS[card // 13]
    color: Optional[Color] = None if suit is None else suit["color"]
    symbol = "" if suit is None else str(suit["symbol"])
    power = ed.POWERS.get(rank, "")
    if joker:
        P.weather_rainbow(p, w * 0.5, h * 0.5 + 4.0, PICTURE, ed.RAINBOW, night=card == 53)
    else:
        P.RANK_PICTURES[ed.RANKS[rank][0]](p, w * 0.5, h * 0.5, PICTURE)
    for turned in (False, True):
        with (p.flipped() if turned else _no_flip()):
            _index(p, str(rank), symbol, color)
            if power:
                _band(p, power)
    _frame(p, w, h)
    return p


def blank_plate(ed: Any, scale: float = 1.0) -> Plate:
    """The face side of a card whose face nobody may see yet: the border only."""
    w, h = CELL
    p = Plate(w, h, scale)
    _frame(p, w, h)
    return p


def back_plate(ed: Any, scale: float = 1.0) -> Plate:
    """A quiet lattice of dots with the rainbow ring in the middle. The same either way up."""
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
    p.knock_ellipse(cx, cy, 62.0, 62.0, 120)
    p.ring(cx, cy, 62.0, 2.0)
    P.rainbow(p, cx, cy, 49.0, 5.0, ed.RAINBOW, 0.5, 0.0, 360.0)
    P.sparkle(p, cx, cy, 15.0, "gold", 0.22)
    p.gold.rrect(21.0, 21.0, w - 21.0, h - 21.0, 5.0, outline=255, width=0.9)
    _frame(p, w, h)
    return p


# ------------------------------------------------------------------------------------------------
# Palettes to choose from
# ------------------------------------------------------------------------------------------------

def _palette(ed: ModuleType, key: str, title: str, **changes: Any) -> SimpleNamespace:
    """The edition's data with other colours. The drawing code reads it like the edition itself."""
    data = {name: getattr(ed, name) for name in dir(ed) if name.isupper()}
    data.update(changes)
    data["ID"] = "%s_%s" % (ed.ID, key)
    data["TITLE"] = title
    return SimpleNamespace(**data)


def _suits(ed: ModuleType, colors: List[Color]) -> List[Dict[str, object]]:
    return [dict(suit, color=color) for suit, color in zip(ed.SUITS, colors)]


def palettes(ed: ModuleType) -> List[SimpleNamespace]:
    return [
        _palette(ed, "les", "1  Lesní zelená, mosazná linka",
                 NAVY_CORE=(32, 74, 58), NAVY_EDGE=(17, 42, 34), NAVY=(24, 58, 46), WASH=(84, 140, 112)),
        _palette(ed, "uhel", "2  Teplá uhlová, mosazná linka",
                 NAVY_CORE=(56, 47, 44), NAVY_EDGE=(28, 23, 23), NAVY=(42, 35, 33), WASH=(112, 97, 90)),
        _palette(ed, "krem", "3  Krémová, tmavá linka",
                 NAVY_CORE=(246, 237, 214), NAVY_EDGE=(233, 220, 190), NAVY=(240, 229, 202), WASH=(255, 252, 240),
                 GOLD_DARK=(48, 38, 34), GOLD=(62, 50, 44), GOLD_LIGHT=(82, 68, 60), HALO=0.0, FOIL=(0.78, 0.80),
                 RAINBOW=[(214, 78, 66), (232, 138, 56), (226, 186, 62), (84, 168, 108), (72, 132, 206), (132, 98, 190)],
                 SUITS=_suits(ed, [(204, 76, 52), (206, 148, 30), (56, 142, 98), (98, 90, 176)])),
        _palette(ed, "noc", "4  Půlnoční modrá jako dosud, jen zjednodušená"),
    ]


# ------------------------------------------------------------------------------------------------
# The sheet
# ------------------------------------------------------------------------------------------------

CAPTION: Color = (255, 246, 226)
SHADE: Color = (40, 22, 10)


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


def look_sheet(ed: ModuleType, table: Optional[Image.Image]) -> Image.Image:
    """Sample sheet v03: the simple look in every palette, laid on the table of the game."""
    # Captions of the sheet only (never in the game art): a system font, because they need Czech letters.
    font = ImageFont.truetype("segoeuib.ttf", 28)
    small_font = ImageFont.truetype("segoeui.ttf", 19)
    big, seat, far = 190, 134, 73
    row_height = round(big * CELL[1] / CELL[0]) + 86
    looks = palettes(ed)
    size = (2250, 70 + row_height * len(looks))
    sheet = _tiled(table.convert("RGB"), size) if table is not None else Image.new("RGB", size, (150, 92, 52))
    d = ImageDraw.Draw(sheet)
    _caption(d, (30, 14), "%s – edice %s – vzorový arch v03: jednodušší karta ve čtyřech paletách na stole ze hry" % (ed.GAME, ed.NAME), font)
    picks = [0, 13 + 4, 26 + 7, 39 + 9, 11, 52]       # 1, 5, 8 (KUK), 10 (ŠPEH), 12 (VÝMĚNA), joker
    for index, look in enumerate(looks):
        y = 70 + index * row_height
        _caption(d, (30, y), look.TITLE, font)
        cards = [render(face_plate(look, card), look) for card in picks] + [render(back_plate(look), look)]
        for col, card in enumerate(cards):
            _place(sheet, card, 30 + col * (big + 16), y + 46, big)
        x = 30 + len(cards) * (big + 16) + 30
        _caption(d, (x, y + 8), "ze židle v klidu (po zvětšení 2×)", small_font)
        for col, card in enumerate((cards[2], cards[4], cards[6])):
            _place(sheet, card, x + col * (seat + 14), y + 46, seat)
        x += 3 * (seat + 14) + 24
        _caption(d, (x, y + 8), "karty naproti", small_font)
        for col, card in enumerate((cards[2], cards[4], cards[6])):
            _place(sheet, card, x + col * (far + 10), y + 46, far)
    return sheet
