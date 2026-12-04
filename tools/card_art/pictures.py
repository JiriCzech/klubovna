"""Pictures for the cards, all built from plain shapes.

Suit symbols and power icons are solid shapes drawn on one canvas (a colour layer or a foil mask).
The rank pictures are line art on a Plate: gold outlines, rainbow-foil accents. Every function
draws around (cx, cy); `s` is half the picture's size.
"""

from __future__ import annotations

import math
from typing import Any, Callable, Dict, List, Sequence

from .draw import Canvas, Color, Point, arc, lerp_color, polar, quad, spiral
from .plate import Plate

WHITE: Color = (250, 248, 240)
LW = 0.027          # width of a main outline as a part of `s`


def _at(cx: float, cy: float, s: float, points: Sequence[Point]) -> List[Point]:
    return [(cx + x * s, cy + y * s) for x, y in points]


# ------------------------------------------------------------------------------------------------
# Suit symbols (solid, in the suit's colour)
# ------------------------------------------------------------------------------------------------

def suit_flame(c: Canvas, cx: float, cy: float, s: float, color: Color) -> None:
    outer = (quad((0.08, -1.0), (-0.85, -0.05), (-0.58, 0.45), 12) + arc(0.0, 0.42, 0.58, 0.58, 177, 3)
             + quad((0.58, 0.45), (0.72, -0.25), (0.08, -1.0), 12))
    c.poly(_at(cx, cy, s, outer), color)
    # A second, smaller tongue on the left so it reads as a flame, not as a drop.
    side = (quad((-0.46, -0.66), (-0.92, -0.05), (-0.62, 0.40), 10) + [(0.0, 0.40)]
            + quad((0.0, 0.40), (-0.30, -0.15), (-0.46, -0.66), 10))
    c.poly(_at(cx, cy, s, side), color)
    inner = (quad((0.02, -0.25), (-0.42, 0.25), (-0.28, 0.55), 10) + arc(0.0, 0.55, 0.28, 0.30, 177, 3)
             + quad((0.28, 0.55), (0.36, 0.15), (0.02, -0.25), 10))
    c.poly(_at(cx, cy, s, inner), lerp_color(color, WHITE, 0.55))


def suit_star(c: Canvas, cx: float, cy: float, s: float, color: Color) -> None:
    points: List[Point] = []
    for k in range(10):
        r = 1.0 if k % 2 == 0 else 0.46
        a = math.radians(-90.0 + k * 36.0)
        points.append((math.cos(a) * r, math.sin(a) * r))
    scaled = _at(cx, cy + 0.06 * s, s * 0.92, points)
    c.poly(scaled, color)
    c.line(scaled + [scaled[0]], 0.14 * s, color, round_caps=False)


def suit_leaf(c: Canvas, cx: float, cy: float, s: float, color: Color) -> None:
    a: Point = (-0.62, 0.72)
    b: Point = (0.74, -0.86)
    body = quad(a, (-0.86, -0.70), b, 14) + quad(b, (0.86, 0.66), a, 14)
    c.poly(_at(cx, cy, s, body), color)
    c.line(_at(cx, cy, s, [(-0.92, 1.0), a, (0.36, -0.42)]), 0.11 * s, lerp_color(color, (20, 40, 40), 0.35))


def _crescent(cx: float, cy: float, s: float, turn_degrees: float = -28.0) -> List[Point]:
    big, small, shift = 0.92, 0.74, 0.42
    x_cut = (big * big - small * small + shift * shift) / (2.0 * shift)
    alpha = math.degrees(math.acos(x_cut / big))
    beta = math.degrees(math.acos((x_cut - shift) / small))
    points = arc(0.0, 0.0, big, big, alpha, 360.0 - alpha, 40) + arc(shift, 0.0, small, small, 360.0 - beta, beta, 30)
    turn = math.radians(turn_degrees)
    turned = [(x * math.cos(turn) - y * math.sin(turn), x * math.sin(turn) + y * math.cos(turn)) for x, y in points]
    return _at(cx + 0.1 * s, cy, s, turned)


def suit_moon(c: Canvas, cx: float, cy: float, s: float, color: Color) -> None:
    c.poly(_crescent(cx, cy, s), color)


SUIT_SYMBOLS: Dict[str, Callable[[Canvas, float, float, float, Color], None]] = {
    "flame": suit_flame, "star": suit_star, "leaf": suit_leaf, "moon": suit_moon,
}


# ------------------------------------------------------------------------------------------------
# Power icons (solid, drawn in `color` on a badge of colour `badge`)
# ------------------------------------------------------------------------------------------------

def icon_eye(c: Canvas, cx: float, cy: float, s: float, color: Any, badge: Any) -> None:
    lid = arc(cx, cy + 0.62 * s, 1.0 * s, 1.0 * s, 218, 322, 20) + arc(cx, cy - 0.62 * s, 1.0 * s, 1.0 * s, 38, 142, 20)
    c.poly(lid, color)
    c.circle(cx, cy, 0.30 * s, badge)


def icon_keyhole(c: Canvas, cx: float, cy: float, s: float, color: Any, badge: Any) -> None:
    c.circle(cx, cy - 0.28 * s, 0.42 * s, color)
    c.poly(_at(cx, cy, s, [(-0.20, -0.1), (0.20, -0.1), (0.36, 0.78), (-0.36, 0.78)]), color)


def icon_swap(c: Canvas, cx: float, cy: float, s: float, color: Any, badge: Any) -> None:
    for sign in (-1.0, 1.0):
        y = cy + sign * 0.36 * s
        c.line([(cx - sign * 0.62 * s, y), (cx + sign * 0.30 * s, y)], 0.20 * s, color)
        c.poly([(cx + sign * 0.78 * s, y), (cx + sign * 0.22 * s, y - 0.36 * s), (cx + sign * 0.22 * s, y + 0.36 * s)], color)


POWER_ICONS: Dict[str, Callable[[Canvas, float, float, float, Any, Any], None]] = {
    "eye": icon_eye, "keyhole": icon_keyhole, "swap": icon_swap,
}


# ------------------------------------------------------------------------------------------------
# Line-art building blocks
# ------------------------------------------------------------------------------------------------

def sparkle(p: Plate, cx: float, cy: float, r: float, layer: str = "gold", waist: float = 0.24) -> None:
    """A four-pointed star."""
    p.poly([polar(cx, cy, r if k % 2 == 0 else r * waist, k * 45.0 - 90.0) for k in range(8)], layer)


def crescent(p: Plate, cx: float, cy: float, s: float, layer: str = "gold") -> None:
    p.poly(_crescent(cx, cy, s), layer)


def sun(p: Plate, cx: float, cy: float, s: float) -> None:
    w = LW * s
    for k in range(16):
        a = k * 22.5 - 90.0
        if k % 2 == 0:
            p.line([polar(cx, cy, 0.61 * s, a - 7.5), polar(cx, cy, 0.99 * s, a), polar(cx, cy, 0.61 * s, a + 7.5)], w * 0.8)
        else:
            p.line([polar(cx, cy, 0.63 * s, a), polar(cx, cy, 0.77 * s, a)], w * 0.7)
            x, y = polar(cx, cy, 0.86 * s, a)
            p.dot(x, y, 0.026 * s, "foil")
    p.disc(cx, cy, 0.53 * s, w, wash=190)
    p.ring(cx, cy, 0.45 * s, w * 0.5)
    p.line(spiral(cx, cy, 0.31 * s, 0.035 * s, -90.0, 2.25), w * 0.9, "foil")


def cloud(p: Plate, cx: float, cy: float, s: float, heavy: int = 0) -> None:
    """`heavy` 0..2: a heavier cloud is darker inside and hatched along its belly."""
    w = LW * s
    thin = w * 0.5
    p.blob([("r", cx - 0.72 * s, cy + 0.05 * s, cx + 0.73 * s, cy + 0.40 * s, 0.175 * s),
            ("c", cx - 0.42 * s, cy + 0.08 * s, 0.30 * s),
            ("c", cx - 0.05 * s, cy - 0.12 * s, 0.42 * s),
            ("c", cx + 0.40 * s, cy + 0.05 * s, 0.33 * s)], w, wash=(170, 120, 78)[heavy])
    # A second line inside each bump, and a curl in each: the engraved look.
    p.line(arc(cx - 0.05 * s, cy - 0.12 * s, 0.33 * s, 0.33 * s, 200, 330), thin)
    p.line(arc(cx - 0.42 * s, cy + 0.08 * s, 0.215 * s, 0.215 * s, 158, 250), thin)
    p.line(arc(cx + 0.40 * s, cy + 0.05 * s, 0.245 * s, 0.245 * s, 292, 372), thin)
    p.line(spiral(cx - 0.05 * s, cy - 0.06 * s, 0.185 * s, 0.03 * s, 205.0, 1.45), thin)
    p.line(spiral(cx + 0.40 * s, cy + 0.11 * s, 0.115 * s, 0.02 * s, 300.0, 1.25), thin)
    p.line(spiral(cx - 0.42 * s, cy + 0.15 * s, 0.095 * s, 0.02 * s, 170.0, 1.2), thin)
    if heavy >= 1:
        p.line([(cx - 0.58 * s, cy + 0.315 * s), (cx + 0.60 * s, cy + 0.315 * s)], thin)
    if heavy >= 2:
        p.line([(cx - 0.50 * s, cy + 0.265 * s), (cx - 0.20 * s, cy + 0.265 * s)], thin)
        p.line([(cx + 0.02 * s, cy + 0.265 * s), (cx + 0.24 * s, cy + 0.265 * s)], thin)
        p.line([(cx - 0.46 * s, cy + 0.355 * s), (cx + 0.48 * s, cy + 0.355 * s)], thin)


def _drop_points(cx: float, cy: float, s: float) -> List[Point]:
    """A drop with its tip up; s is half its height."""
    return (quad((cx, cy - s), (cx - 0.62 * s, cy - 0.1 * s), (cx - 0.52 * s, cy + 0.45 * s), 8)
            + arc(cx, cy + 0.45 * s, 0.52 * s, 0.55 * s, 180, 0)
            + quad((cx + 0.52 * s, cy + 0.45 * s), (cx + 0.62 * s, cy - 0.1 * s), (cx, cy - s), 8))


def rainbow(p: Plate, cx: float, cy: float, r_outer: float, band: float, colors: Sequence[Color], line: float,
            a0: float = 180.0, a1: float = 360.0) -> None:
    """Bands in colour print from the outside in, a gold line along every edge."""
    for index, color in enumerate(colors):
        r = r_outer - band * (index + 0.5)
        p.ink.line(arc(cx, cy, r, r, a0, a1, 96), band + 0.6, color, round_caps=False)
    for index in range(len(colors) + 1):
        r = r_outer - band * index
        p.line(arc(cx, cy, r, r, a0, a1, 96), line, "gold", round_caps=False)


def _rain(p: Plate, cx: float, cy: float, s: float, xs: Sequence[float], lengths: Sequence[float], top: float,
          slant: float, width: float) -> None:
    for x, length in zip(xs, lengths):
        end = (cx + (x - slant * length) * s, cy + (top + length) * s)
        p.line([(cx + x * s, cy + top * s), end], width * s, "foil")
        p.dot(end[0], end[1] + 0.07 * s, width * s * 0.9, "foil")


def _flake(p: Plate, cx: float, cy: float, r: float) -> None:
    w = r * 0.17
    for k in range(6):
        a = k * 60.0 + 30.0
        p.line([(cx, cy), polar(cx, cy, r, a)], w, "foil")
        mx, my = polar(cx, cy, r * 0.58, a)
        p.line([polar(mx, my, r * 0.30, a - 52.0), (mx, my), polar(mx, my, r * 0.30, a + 52.0)], w * 0.8, "foil")


# ------------------------------------------------------------------------------------------------
# Rank pictures: the weather ladder of the rainbow edition, from a clear sky to a tornado
# ------------------------------------------------------------------------------------------------

def weather_clear(p: Plate, cx: float, cy: float, s: float) -> None:
    sun(p, cx, cy, s)


def weather_fair(p: Plate, cx: float, cy: float, s: float) -> None:
    sun(p, cx - 0.20 * s, cy - 0.16 * s, 0.84 * s)
    cloud(p, cx + 0.50 * s, cy + 0.54 * s, 0.58 * s)


def weather_partly(p: Plate, cx: float, cy: float, s: float) -> None:
    sun(p, cx - 0.46 * s, cy - 0.38 * s, 0.68 * s)
    cloud(p, cx + 0.12 * s, cy + 0.22 * s, 1.0 * s)


def weather_cloud(p: Plate, cx: float, cy: float, s: float) -> None:
    cloud(p, cx, cy + 0.02 * s, 1.28 * s)


def weather_overcast(p: Plate, cx: float, cy: float, s: float) -> None:
    cloud(p, cx + 0.34 * s, cy - 0.34 * s, 0.95 * s, 1)
    cloud(p, cx - 0.18 * s, cy + 0.26 * s, 1.12 * s)


def weather_drizzle(p: Plate, cx: float, cy: float, s: float) -> None:
    cloud(p, cx, cy - 0.30 * s, 1.16 * s)
    for x, y in ((-0.46, 0.56), (0.0, 0.74), (0.46, 0.56)):
        p.loop(_drop_points(cx + x * s, cy + y * s, 0.17 * s), LW * s * 0.8, "foil")
    for x, y in ((-0.23, 0.36), (0.23, 0.36), (-0.23, 0.92), (0.23, 0.92)):
        p.dot(cx + x * s, cy + y * s, 0.022 * s, "foil")


def weather_rain(p: Plate, cx: float, cy: float, s: float) -> None:
    _rain(p, cx, cy, s, (-0.60, -0.40, -0.20, 0.0, 0.20, 0.40, 0.60), (0.40, 0.62, 0.48, 0.72, 0.44, 0.64, 0.38),
          0.20, 0.0, 0.026)
    cloud(p, cx, cy - 0.34 * s, 1.18 * s, 1)


def weather_downpour(p: Plate, cx: float, cy: float, s: float) -> None:
    _rain(p, cx, cy, s, (-0.58, -0.44, -0.30, -0.16, -0.02, 0.12, 0.26, 0.40, 0.54, 0.68, 0.82),
          (0.70, 0.86, 0.74, 0.92, 0.78, 0.94, 0.72, 0.90, 0.76, 0.84, 0.66), 0.12, 0.26, 0.032)
    cloud(p, cx, cy - 0.42 * s, 1.24 * s, 2)


def weather_wind(p: Plate, cx: float, cy: float, s: float) -> None:
    w = LW * s
    p.line(_at(cx, cy, s, [(-1.00, -0.35), (0.42, -0.35)] + arc(0.42, -0.60, 0.25, 0.25, 90, -150)), w)
    p.line(_at(cx, cy, s, [(-0.62, -0.47), (0.10, -0.47)]), w * 0.5)
    p.line(_at(cx, cy, s, [(-0.76, 0.10), (0.80, 0.10)] + arc(0.80, -0.12, 0.22, 0.22, 90, -130)), w)
    p.line(_at(cx, cy, s, [(-0.30, 0.22), (0.56, 0.22)]), w * 0.5)
    p.line(_at(cx, cy, s, [(-0.96, 0.55), (0.20, 0.55)] + arc(0.20, 0.78, 0.23, 0.23, 270, 510)), w)
    p.line(_at(cx, cy, s, [(-0.70, 0.67), (-0.16, 0.67)]), w * 0.5)
    for x, y, r, turn in ((0.70, 0.56, 0.17, 20.0), (-0.52, -0.72, 0.14, -35.0), (0.86, -0.50, 0.11, 60.0)):
        tip, tail = polar(cx + x * s, cy + y * s, r * s, turn), polar(cx + x * s, cy + y * s, r * s, turn + 180.0)
        side = polar(cx + x * s, cy + y * s, r * s * 0.62, turn + 90.0)
        other = polar(cx + x * s, cy + y * s, r * s * 0.62, turn - 90.0)
        p.loop(quad(tail, side, tip, 10) + quad(tip, other, tail, 10), w * 0.7, "foil")
        p.line([tail, tip], w * 0.45, "foil")


def weather_snow(p: Plate, cx: float, cy: float, s: float) -> None:
    cloud(p, cx, cy - 0.38 * s, 1.18 * s, 1)
    for x, y, r in ((-0.52, 0.42, 0.20), (0.0, 0.70, 0.22), (0.52, 0.42, 0.20)):
        _flake(p, cx + x * s, cy + y * s, r * s)
    for x, y in ((-0.26, 0.86), (0.28, 0.90), (-0.74, 0.80), (0.76, 0.78), (-0.24, 0.28), (0.26, 0.28)):
        p.dot(cx + x * s, cy + y * s, 0.024 * s, "gold")


def weather_hail(p: Plate, cx: float, cy: float, s: float) -> None:
    w = LW * s
    for x, y in ((-0.58, 0.34), (-0.18, 0.62), (0.24, 0.36), (0.62, 0.66), (-0.54, 0.90), (0.18, 0.92)):
        p.line([(cx + (x + 0.07) * s, cy + (y - 0.30) * s), (cx + (x + 0.035) * s, cy + (y - 0.17) * s)], w * 0.5)
        p.ring(cx + x * s, cy + y * s, 0.105 * s, w * 0.9, "foil")
        p.dot(cx + (x - 0.03) * s, cy + (y - 0.03) * s, 0.026 * s, "foil")
    cloud(p, cx, cy - 0.42 * s, 1.22 * s, 2)


def weather_storm(p: Plate, cx: float, cy: float, s: float) -> None:
    w = LW * s
    bolt = _at(cx, cy, s, [(0.14, -0.05), (-0.32, 0.54), (-0.03, 0.54), (-0.24, 1.04), (0.42, 0.36), (0.13, 0.36), (0.36, -0.05)])
    p.poly(bolt, "foil")
    for x, top, length in ((-0.62, 0.20, 0.36), (-0.44, 0.20, 0.22), (0.62, 0.20, 0.40), (0.80, 0.20, 0.24)):
        p.line([(cx + x * s, cy + top * s), (cx + (x - 0.10) * s, cy + (top + length) * s)], w * 0.6)
    cloud(p, cx, cy - 0.38 * s, 1.26 * s, 2)


def weather_tornado(p: Plate, cx: float, cy: float, s: float) -> None:
    w = LW * s
    rings = 8
    for k in range(rings):
        t = k / (rings - 1)
        rx, ry = (0.96 - 0.83 * t) * s, (0.165 - 0.075 * t) * s
        x = cx + math.sin(t * 3.4) * 0.22 * s
        y = cy + (-0.80 + 1.60 * t) * s
        p.oval(x, y, rx, ry, w, wash=150 if k % 2 == 0 else 80)
        p.line(arc(x, y, rx * 0.66, ry * 0.52, 18, 162), w * 0.5)
    for x, y, r in ((-0.82, 0.66, 0.040), (0.72, 0.46, 0.032), (0.56, 0.90, 0.046), (-0.52, 0.96, 0.032), (0.92, 0.04, 0.028),
                    (-0.94, 0.20, 0.030)):
        p.dot(cx + x * s, cy + y * s, r * s, "foil")
    p.line([(cx - 0.50 * s, cy + 1.0 * s), (cx - 0.22 * s, cy + 1.0 * s)], w * 0.5)
    p.line([(cx + 0.30 * s, cy + 1.0 * s), (cx + 0.70 * s, cy + 1.0 * s)], w * 0.5)


def weather_rainbow(p: Plate, cx: float, cy: float, s: float, colors: Sequence[Color], night: bool = False) -> None:
    """The joker (0): a rainbow standing on two clouds, a star under it by day, the moon by night."""
    w = LW * s
    foot = cy + 0.40 * s
    for k in range(13):
        a = 198.0 + k * 12.0
        long = k % 2 == 0
        p.line([polar(cx, foot, 1.03 * s, a), polar(cx, foot, (1.20 if long else 1.11) * s, a)], w * (0.7 if long else 0.5))
    rainbow(p, cx, foot, 0.96 * s, 0.085 * s, colors, w * 0.45)
    cloud(p, cx - 0.70 * s, foot - 0.02 * s, 0.52 * s)
    cloud(p, cx + 0.70 * s, foot - 0.02 * s, 0.52 * s)
    if night:
        crescent(p, cx - 0.03 * s, foot - 0.14 * s, 0.20 * s, "foil")
        for x, y, r in ((0.20, -0.30, 0.05), (-0.22, -0.32, 0.035), (0.24, -0.04, 0.03)):
            sparkle(p, cx + x * s, foot + y * s, r * s)
    else:
        sparkle(p, cx, foot - 0.16 * s, 0.22 * s, "foil", 0.20)
        for k in range(4):
            x, y = polar(cx, foot - 0.16 * s, 0.15 * s, k * 90.0 + 45.0)
            p.dot(x, y, 0.018 * s)


RANK_PICTURES: Dict[str, Callable[[Plate, float, float, float], None]] = {
    "clear": weather_clear, "fair": weather_fair, "partly": weather_partly, "cloud": weather_cloud,
    "overcast": weather_overcast, "drizzle": weather_drizzle, "rain": weather_rain, "downpour": weather_downpour,
    "wind": weather_wind, "snow": weather_snow, "hail": weather_hail, "storm": weather_storm, "tornado": weather_tornado,
}
