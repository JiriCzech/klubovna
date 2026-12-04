"""A card under construction, kept as separate layers instead of one painted picture:

    gold   mask of everything printed in gold foil (lines, numerals, frames)
    foil   mask of the rainbow (iridescent) foil accents
    wash   mask of the areas that are a little lighter than the card (the inside of a cloud, a medallion)
    ink    ordinary colour print (suit symbols, the bands of the rainbow)

`render` lays them over the card colour through foil textures. Keeping the masks apart is what lets
line art overlap cleanly (a shape knocks out what lies behind it) and lets the game later give the
foil its own shiny material from the very same masks.
"""

from __future__ import annotations

import colorsys
import contextlib
import math
import random
from types import ModuleType
from typing import Dict, Iterator, List, Sequence, Tuple

from PIL import Image, ImageChops, ImageFilter

from .draw import Canvas, Color, Point, arc, draw_text

CLEAR = (0, 0, 0, 0)
Part = Tuple  # ("c", cx, cy, r) or ("r", x0, y0, x1, y1, radius)


class Plate:
    def __init__(self, width: int, height: int, scale: float = 1.0, ss: int = 4) -> None:
        self.width = width
        self.height = height
        self.gold = Canvas(width, height, 0, ss, "L", scale)
        self.foil = Canvas(width, height, 0, ss, "L", scale)
        self.wash = Canvas(width, height, 0, ss, "L", scale)
        self.ink = Canvas(width, height, CLEAR, ss, "RGBA", scale)
        self._metal: Dict[str, Canvas] = {"gold": self.gold, "foil": self.foil}

    @contextlib.contextmanager
    def flipped(self) -> Iterator[None]:
        """Everything drawn inside is turned by 180 degrees about the middle of the card."""
        layers = (self.gold, self.foil, self.wash, self.ink)
        for layer in layers:
            layer._flip = True
        try:
            yield
        finally:
            for layer in layers:
                layer._flip = False

    # -- knocking out what lies behind ----------------------------------------------------------

    def knock_poly(self, points: Sequence[Point], wash: int = 0) -> None:
        self.gold.poly(points, 0)
        self.foil.poly(points, 0)
        self.wash.poly(points, wash)
        self.ink.poly(points, CLEAR)

    def knock_ellipse(self, cx: float, cy: float, rx: float, ry: float, wash: int = 0) -> None:
        self.gold.ellipse(cx, cy, rx, ry, 0)
        self.foil.ellipse(cx, cy, rx, ry, 0)
        self.wash.ellipse(cx, cy, rx, ry, wash)
        self.ink.ellipse(cx, cy, rx, ry, CLEAR)

    # -- foil print -----------------------------------------------------------------------------

    def line(self, points: Sequence[Point], width: float, layer: str = "gold", round_caps: bool = True) -> None:
        self._metal[layer].line(points, width, 255, round_caps)

    def loop(self, points: Sequence[Point], width: float, layer: str = "gold") -> None:
        self._metal[layer].line(list(points) + [points[0]], width, 255, True)

    def ring(self, cx: float, cy: float, r: float, width: float, layer: str = "gold") -> None:
        self.oval_line(cx, cy, r, r, width, layer)

    def oval_line(self, cx: float, cy: float, rx: float, ry: float, width: float, layer: str = "gold") -> None:
        steps = max(48, int(max(rx, ry) * 1.5))
        self._metal[layer].line(arc(cx, cy, rx, ry, 0.0, 360.0, steps), width, 255, False)

    def dot(self, cx: float, cy: float, r: float, layer: str = "gold") -> None:
        self._metal[layer].circle(cx, cy, r, 255)

    def poly(self, points: Sequence[Point], layer: str = "gold") -> None:
        self._metal[layer].poly(points, 255)

    def text(self, text: str, x: float, y: float, height: float, weight: float = 0.17, gap: float = 0.16,
             anchor: str = "c", layer: str = "gold", inline: float = 0.24) -> None:
        """Our stroke numerals and letters; `inline` engraves a thin line down the middle of each stroke."""
        canvas = self._metal[layer]
        draw_text(canvas, text, x, y, height, 255, weight, gap, anchor)
        if inline > 0.0:
            draw_text(canvas, text, x, y, height, 0, weight * inline, gap, anchor)

    # -- outlined shapes that cover what is behind them -----------------------------------------

    def shape(self, points: Sequence[Point], width: float, layer: str = "gold", wash: int = 0) -> None:
        self.knock_poly(points, wash)
        self.loop(points, width, layer)

    def disc(self, cx: float, cy: float, r: float, width: float, layer: str = "gold", wash: int = 0) -> None:
        self.oval(cx, cy, r, r, width, layer, wash)

    def oval(self, cx: float, cy: float, rx: float, ry: float, width: float, layer: str = "gold", wash: int = 0) -> None:
        self.knock_ellipse(cx, cy, rx, ry, wash)
        self.oval_line(cx, cy, rx, ry, width, layer)

    def blob(self, parts: Sequence[Part], width: float, layer: str = "gold", wash: int = 0) -> None:
        """One outline around circles and round boxes that overlap (a cloud)."""
        half = width * 0.5

        def put(canvas: Canvas, grow: float, fill: object) -> None:
            for part in parts:
                if part[0] == "c":
                    canvas.circle(part[1], part[2], part[3] + grow, fill)
                else:
                    canvas.rrect(part[1] - grow, part[2] - grow, part[3] + grow, part[4] + grow, part[5] + grow, fill=fill)

        for name, canvas in self._metal.items():
            put(canvas, half, 255 if name == layer else 0)
        put(self.ink, half, CLEAR)
        for canvas in self._metal.values():
            put(canvas, -half, 0)
        put(self.wash, -half, wash)


# ------------------------------------------------------------------------------------------------
# Printing the layers
# ------------------------------------------------------------------------------------------------

_TEXTURES: Dict[Tuple[str, str, Tuple[int, int]], Image.Image] = {}


def _mix(a: Color, b: Color, t: float) -> Tuple[float, float, float]:
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def _texture(kind: str, size: Tuple[int, int], ed: ModuleType) -> Image.Image:
    key = (ed.ID, kind, size)
    if key in _TEXTURES:
        return _TEXTURES[key]
    w, h = size
    rnd = random.Random({"base": 11, "gold": 23}.get(kind, 37))
    pixels: List[Tuple[int, int, int]] = []
    for y in range(h):
        for x in range(w):
            if kind == "base":
                dx, dy = (x / w - 0.5) * 2.0, (y / h - 0.5) * 2.0
                t = min(1.0, dx * dx * 0.75 + dy * dy * 0.85) ** 1.25
                r, g, b = _mix(ed.NAVY_CORE, ed.NAVY_EDGE, t)
                n = rnd.gauss(0.0, 1.8)
                r, g, b = r + n, g + n, b + n * 1.3
            elif kind == "gold":
                t = (x * 0.9 + y * 0.6) / w
                m = 0.5 + 0.36 * math.sin(t * 6.9 + 0.6) + 0.14 * math.sin(t * 23.0 + 1.9)
                r, g, b = _mix(ed.GOLD_DARK, ed.GOLD, m * 2.0) if m < 0.5 else _mix(ed.GOLD, ed.GOLD_LIGHT, m * 2.0 - 1.0)
                n = rnd.gauss(0.0, 3.0)
                r, g, b = r + n, g + n, b + n
            else:  # "foil": pastel rainbow that drifts across the card
                t = (x * 0.8 + y * 0.45) / w
                hue = (t * 1.35 + 0.02 * math.sin(t * 31.0)) % 1.0
                # `FOIL` in the edition's data = (saturation, brightness): pastel on a dark card, deeper on a light one.
                depth, light = getattr(ed, "FOIL", (0.50, 1.0))
                fr, fg, fb = colorsys.hsv_to_rgb(hue, depth, 1.0)
                shine = 0.16 + 0.16 * math.sin(t * 17.0 + 0.8)
                r, g, b = (255.0 * light * (fr + (1.0 - fr) * shine), 255.0 * light * (fg + (1.0 - fg) * shine),
                           255.0 * light * (fb + (1.0 - fb) * shine))
            pixels.append((max(0, min(255, round(r))), max(0, min(255, round(g))), max(0, min(255, round(b)))))
    image = Image.new("RGB", size)
    image.putdata(pixels)
    _TEXTURES[key] = image
    return image


def _scaled(mask: Image.Image, factor: float) -> Image.Image:
    return mask.point([min(255, int(v * factor)) for v in range(256)])


def render(plate: Plate, ed: ModuleType) -> Image.Image:
    gold = plate.gold.result()
    foil = plate.foil.result()
    wash = plate.wash.result()
    ink = plate.ink.result()
    size = gold.size
    blur = max(1.0, 2.6 * size[0] / plate.width)
    gold_tex = _texture("gold", size, ed)
    foil_tex = _texture("foil", size, ed)

    image = _texture("base", size, ed).copy()
    image = Image.composite(Image.new("RGB", size, ed.WASH), image, _scaled(wash, 0.5))
    # Colour print, with a breath of the foil in it so it belongs to the same card.
    image.paste(Image.blend(ink.convert("RGB"), foil_tex, 0.16), (0, 0), ink.split()[3])
    # The foil catches light: a faint warm halo around the gold, a coloured one around the rainbow foil.
    # (`HALO` in the edition's data turns it down or off, for a light card printed in dark ink.)
    glow = float(getattr(ed, "HALO", 1.0))
    halo = gold.filter(ImageFilter.GaussianBlur(blur))
    image = ImageChops.add(image, Image.merge("RGB", (_scaled(halo, 0.24 * glow), _scaled(halo, 0.17 * glow), _scaled(halo, 0.06 * glow))))
    halo = _scaled(foil.filter(ImageFilter.GaussianBlur(blur)), 0.45 * glow)
    image = ImageChops.add(image, ImageChops.multiply(foil_tex, Image.merge("RGB", (halo, halo, halo))))
    image = Image.composite(gold_tex, image, gold)
    image = Image.composite(foil_tex, image, foil)
    return image
