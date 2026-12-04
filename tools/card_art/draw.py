"""Drawing kit for the card art (Pillow): a supersampled canvas, round-ended strokes and our own
numerals and letters built from strokes, so the art needs no font file and no outside source.

Coordinates are in pixels of the finished picture, y pointing down. Angles are in degrees,
0 = right, 90 = down.
"""

from __future__ import annotations

import contextlib
import math
from typing import Any, Dict, Iterator, List, Sequence, Tuple

from PIL import Image, ImageDraw

Color = Tuple[int, int, int]
Point = Tuple[float, float]


def lerp_color(a: Color, b: Color, t: float) -> Color:
    return (round(a[0] + (b[0] - a[0]) * t), round(a[1] + (b[1] - a[1]) * t), round(a[2] + (b[2] - a[2]) * t))


def arc(cx: float, cy: float, rx: float, ry: float, a0: float, a1: float, steps: int = 0) -> List[Point]:
    """Points on an ellipse from angle a0 to a1 (a1 may be smaller than a0 to go the other way)."""
    count = steps if steps > 0 else max(6, int(abs(a1 - a0) / 6.0))
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / count)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / count))) for i in range(count + 1)]


def polar(cx: float, cy: float, r: float, degrees: float) -> Point:
    return (cx + r * math.cos(math.radians(degrees)), cy + r * math.sin(math.radians(degrees)))


def spiral(cx: float, cy: float, r0: float, r1: float, a0: float, turns: float, steps: int = 56) -> List[Point]:
    """A curl from radius r0 at angle a0 to radius r1 after `turns` turns."""
    return [polar(cx, cy, r0 + (r1 - r0) * i / steps, a0 + 360.0 * turns * i / steps) for i in range(steps + 1)]


def quad(p0: Point, p1: Point, p2: Point, steps: int = 14) -> List[Point]:
    """Quadratic Bezier curve."""
    out: List[Point] = []
    for i in range(steps + 1):
        t = i / steps
        u = 1.0 - t
        out.append((u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0], u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1]))
    return out


class Canvas:
    """A picture drawn at `ss` times its size and scaled down at the end (smooth edges).

    `width` and `height` are the logical size all coordinates refer to; `scale` makes the finished
    picture larger or smaller without touching the drawing code. `mode` "L" gives a mask (fill = 0..255).
    """

    def __init__(self, width: int, height: int, background: Any, ss: int = 4, mode: str = "RGB",
                 scale: float = 1.0) -> None:
        self.width = width
        self.height = height
        self.scale = scale
        self.ss = ss * scale
        self.size = (round(width * scale), round(height * scale))
        self.image = Image.new(mode, (round(width * self.ss), round(height * self.ss)), background)
        self._draw = ImageDraw.Draw(self.image)
        self._flip = False

    @contextlib.contextmanager
    def flipped(self) -> Iterator[None]:
        """Everything drawn inside is turned by 180 degrees about the middle of the picture."""
        self._flip = True
        try:
            yield
        finally:
            self._flip = False

    def _p(self, point: Point) -> Point:
        x, y = point
        if self._flip:
            x, y = self.width - x, self.height - y
        return (x * self.ss, y * self.ss)

    def circle(self, cx: float, cy: float, r: float, fill: Any) -> None:
        self.ellipse(cx, cy, r, r, fill)

    def ellipse(self, cx: float, cy: float, rx: float, ry: float, fill: Any) -> None:
        x, y = self._p((cx, cy))
        self._draw.ellipse((x - rx * self.ss, y - ry * self.ss, x + rx * self.ss, y + ry * self.ss), fill=fill)

    def poly(self, points: Sequence[Point], fill: Any) -> None:
        self._draw.polygon([self._p(p) for p in points], fill=fill)

    def line(self, points: Sequence[Point], width: float, fill: Any, round_caps: bool = True) -> None:
        pts = [self._p(p) for p in points]
        w = max(1, round(width * self.ss))
        self._draw.line(pts, fill=fill, width=w, joint="curve")
        if round_caps:
            for x, y in (pts[0], pts[-1]):
                self._draw.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=fill)

    def rrect(self, x0: float, y0: float, x1: float, y1: float, r: float, fill: Any = None,
              outline: Any = None, width: float = 0.0) -> None:
        ax, ay = self._p((x0, y0))
        bx, by = self._p((x1, y1))
        box = (min(ax, bx), min(ay, by), max(ax, bx), max(ay, by))
        self._draw.rounded_rectangle(box, radius=max(0.0, r) * self.ss, fill=fill, outline=outline,
                                     width=round(width * self.ss))

    def result(self) -> Image.Image:
        return self.image.resize(self.size, Image.LANCZOS)


# ------------------------------------------------------------------------------------------------
# Numerals and letters: strokes in a box 1 high, y down, the given width wide.
# ------------------------------------------------------------------------------------------------

def _turned(strokes: List[List[Point]], width: float) -> List[List[Point]]:
    return [[(width - x, 1.0 - y) for x, y in stroke] for stroke in strokes]


_S_STROKE: List[Point] = arc(0.30, 0.27, 0.22, 0.23, 325, 90) + arc(0.30, 0.73, 0.23, 0.23, 270, 500)
_SIX: List[List[Point]] = [quad((0.48, 0.04), (0.10, 0.22), (0.06, 0.67)) + arc(0.30, 0.67, 0.24, 0.29, 180, 540)]
_CARON: List[Point] = [(0.14, -0.36), (0.30, -0.20), (0.46, -0.36)]
_E: List[List[Point]] = [[(0.50, 0.04), (0.08, 0.04), (0.08, 0.96), (0.50, 0.96)], [(0.08, 0.50), (0.42, 0.50)]]
_Y: List[List[Point]] = [[(0.04, 0.04), (0.30, 0.50), (0.56, 0.04)], [(0.30, 0.50), (0.30, 0.96)]]

GLYPHS: Dict[str, Tuple[float, List[List[Point]]]] = {
    "0": (0.60, [arc(0.30, 0.50, 0.24, 0.46, 0, 360)]),
    "1": (0.40, [[(0.06, 0.27), (0.27, 0.04), (0.27, 0.96)]]),
    "2": (0.60, [arc(0.30, 0.28, 0.24, 0.24, 185, 405) + [(0.06, 0.96), (0.56, 0.96)]]),
    "3": (0.58, [arc(0.28, 0.27, 0.22, 0.23, 205, 450) + arc(0.28, 0.73, 0.25, 0.23, 270, 520)]),
    "4": (0.62, [[(0.46, 0.96), (0.46, 0.04), (0.04, 0.68), (0.58, 0.68)]]),
    "5": (0.60, [[(0.52, 0.04), (0.15, 0.04), (0.115, 0.45)] + arc(0.29, 0.67, 0.27, 0.27, 235, 510)]),
    "6": (0.60, _SIX),
    "7": (0.60, [[(0.06, 0.04), (0.56, 0.04), (0.24, 0.96)]]),
    "8": (0.60, [arc(0.30, 0.27, 0.19, 0.23, 0, 360), arc(0.30, 0.73, 0.24, 0.23, 0, 360)]),
    "9": (0.60, _turned(_SIX, 0.60)),
    "S": (0.60, [_S_STROKE]),
    "Š": (0.60, [_S_STROKE, _CARON]),
    "L": (0.56, [[(0.08, 0.04), (0.08, 0.96), (0.52, 0.96)]]),
    "U": (0.60, [[(0.06, 0.04), (0.06, 0.66)] + arc(0.30, 0.66, 0.24, 0.30, 180, 0) + [(0.54, 0.04)]]),
    "O": (0.64, [arc(0.32, 0.50, 0.27, 0.46, 0, 360)]),
    "Z": (0.60, [[(0.06, 0.04), (0.54, 0.04), (0.06, 0.96), (0.54, 0.96)]]),
    "Ž": (0.60, [[(0.06, 0.04), (0.54, 0.04), (0.06, 0.96), (0.54, 0.96)], _CARON]),
    "I": (0.20, [[(0.10, 0.04), (0.10, 0.96)]]),
    "Í": (0.20, [[(0.10, 0.04), (0.10, 0.96)], [(0.08, -0.20), (0.24, -0.36)]]),
    "K": (0.60, [[(0.08, 0.04), (0.08, 0.96)], [(0.52, 0.04), (0.08, 0.58)], [(0.24, 0.42), (0.54, 0.96)]]),
    "P": (0.58, [[(0.08, 0.96), (0.08, 0.04), (0.30, 0.04)] + arc(0.30, 0.27, 0.22, 0.23, 270, 450) + [(0.08, 0.50)]]),
    "E": (0.54, _E),
    "Ě": (0.54, _E + [_CARON]),
    "H": (0.62, [[(0.08, 0.04), (0.08, 0.96)], [(0.54, 0.04), (0.54, 0.96)], [(0.08, 0.50), (0.54, 0.50)]]),
    "V": (0.62, [[(0.04, 0.04), (0.31, 0.96), (0.58, 0.04)]]),
    "Y": (0.60, _Y),
    "Ý": (0.60, _Y + [[(0.28, -0.20), (0.44, -0.36)]]),
    "M": (0.74, [[(0.08, 0.96), (0.08, 0.04), (0.37, 0.62), (0.66, 0.04), (0.66, 0.96)]]),
    "N": (0.64, [[(0.08, 0.96), (0.08, 0.04), (0.56, 0.96), (0.56, 0.04)]]),
    "A": (0.64, [[(0.04, 0.96), (0.32, 0.04), (0.60, 0.96)], [(0.15, 0.64), (0.49, 0.64)]]),
    " ": (0.30, []),
}


def text_width(text: str, height: float, gap: float = 0.16) -> float:
    return sum(GLYPHS[ch][0] for ch in text) * height + gap * height * (len(text) - 1)


def draw_text(canvas: Canvas, text: str, x: float, y: float, height: float, fill: Any, weight: float = 0.15,
              gap: float = 0.16, anchor: str = "l") -> float:
    """Draws `text` with its top at y. `anchor`: l, c or r for what x means. Returns the width."""
    total = text_width(text, height, gap)
    left = x if anchor == "l" else (x - total * 0.5 if anchor == "c" else x - total)
    for ch in text:
        width, strokes = GLYPHS[ch]
        for stroke in strokes:
            canvas.line([(left + px * height, y + py * height) for px, py in stroke], weight * height, fill)
        left += (width + gap) * height
    return total
