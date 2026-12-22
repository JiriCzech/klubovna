"""Draws the print of the box of tea in the cabinet: `godot/assets/tea/teabox.png` (Pillow).

Our own label in the manner of old Czech tea boxes (green, cream, gold and red print): the words CHATAŘSKÝ ČAJ, a
steaming mug in front of hills in a round picture, and on the sides how to make it. One picture holds all prints;
`TeaBoxLook` (godot/scripts/tea/tea_box_look.gd) sticks them on the box's walls and lid, so the rectangles below and the
ones there must agree:

    TOP     the lid                           LIP     the lid's front edge, over the top of the front when shut
    FRONT   the front and the back            SIDE    both ends: how to make the tea
    INNER   the inside of the lid

Usage:  python tools/teabox_art.py        (then: godot --headless --path godot --import)
"""
from __future__ import annotations

import math
import os
import random
import sys

from PIL import Image, ImageDraw

from matchbox_art import ROOT, SCALE, box, finish, font, spaced, star, worn

OUT = os.path.join(ROOT, "godot", "assets", "tea", "teabox.png")

SIZE = (1328, 808)
# x0, y0, x1, y1 in pixels of the finished picture (48 px = 1 cm of the box)
TOP = (0, 0, 658, 355)
FRONT = (0, 359, 648, 733)
LIP = (0, 737, 658, 804)
SIDE = (662, 0, 1008, 374)
INNER = (662, 378, 1320, 733)
LIP_COVERS = 67                            # this much of the front's top is under the lid's edge when the box is shut

GREEN = (28, 78, 50)
GREEN_DEEP = (18, 54, 36)
GREEN_HILL = (62, 118, 74)
CREAM = (242, 228, 190)
SKY = (246, 214, 142)
GOLD = (222, 176, 76)
RED = (188, 46, 32)
BROWN = (70, 40, 26)
WHITE = (252, 246, 228)


def panel(rect: tuple[int, int, int, int], ground) -> tuple[Image.Image, ImageDraw.ImageDraw, int, int]:
    width, height = rect[2] - rect[0], rect[3] - rect[1]
    image = Image.new("RGB", (width * SCALE, height * SCALE), ground)
    return image, ImageDraw.Draw(image), width, height


def shape(draw: ImageDraw.ImageDraw, points, fill) -> None:
    draw.polygon([(x * SCALE, y * SCALE) for x, y in points], fill=fill)


def disc(draw: ImageDraw.ImageDraw, centre: tuple[float, float], radius: float, **style) -> None:
    if "width" in style:
        style["width"] *= SCALE
    draw.ellipse([(centre[0] - radius) * SCALE, (centre[1] - radius) * SCALE, (centre[0] + radius) * SCALE, (centre[1] + radius) * SCALE], **style)


def spruce(draw: ImageDraw.ImageDraw, foot: tuple[float, float], height: float, fill) -> None:
    for low, high, half in ((0.10, 0.52, 0.27), (0.34, 0.76, 0.21), (0.58, 1.0, 0.15)):
        shape(draw, [(foot[0] - half * height, foot[1] - low * height), (foot[0], foot[1] - high * height), (foot[0] + half * height, foot[1] - low * height)], fill)
    shape(draw, [(foot[0] - 0.035 * height, foot[1]), (foot[0] - 0.035 * height, foot[1] - 0.12 * height), (foot[0] + 0.035 * height, foot[1] - 0.12 * height), (foot[0] + 0.035 * height, foot[1])], fill)


def emblem(image: Image.Image, centre: tuple[float, float], radius: float) -> None:
    """The round picture: evening sun over hills with spruces, a steaming mug in front of them."""
    side = int(radius * 2) * SCALE
    picture = Image.new("RGB", (side, side), SKY)
    pen = ImageDraw.Draw(picture)
    u = radius / 100.0                                       # the picture is laid out for a radius of 100
    disc(pen, (100 * u, 66 * u), 34 * u, fill=(238, 136, 60))
    shape(pen, [(0, 112 * u), (34 * u, 68 * u), (58 * u, 96 * u), (92 * u, 54 * u), (134 * u, 98 * u), (160 * u, 70 * u), (200 * u, 116 * u), (200 * u, 200 * u), (0, 200 * u)], GREEN_HILL)
    shape(pen, [(0, 132 * u), (46 * u, 112 * u), (100 * u, 126 * u), (156 * u, 108 * u), (200 * u, 130 * u), (200 * u, 200 * u), (0, 200 * u)], GREEN)
    for x, y, tall in ((26, 140, 46), (46, 146, 36), (158, 142, 50), (178, 146, 38)):
        spruce(pen, (x * u, y * u), tall * u, GREEN_DEEP)
    # The mug: a white one with a red stripe, on a saucer.
    pen.ellipse([44 * u * SCALE, 158 * u * SCALE, 150 * u * SCALE, 180 * u * SCALE], fill=GOLD)
    pen.arc([118 * u * SCALE, 104 * u * SCALE, 160 * u * SCALE, 150 * u * SCALE], -100, 110, fill=WHITE, width=int(9 * u * SCALE))
    shape(pen, [(60 * u, 94 * u), (134 * u, 94 * u), (129 * u, 156 * u), (118 * u, 166 * u), (76 * u, 166 * u), (65 * u, 156 * u)], WHITE)
    shape(pen, [(62 * u, 118 * u), (132 * u, 118 * u), (131 * u, 136 * u), (63.5 * u, 136 * u)], RED)
    pen.ellipse([60 * u * SCALE, 86 * u * SCALE, 134 * u * SCALE, 102 * u * SCALE], fill=WHITE)
    pen.ellipse([66 * u * SCALE, 89 * u * SCALE, 128 * u * SCALE, 100 * u * SCALE], fill=(150, 74, 30))
    for index, x in enumerate((80, 97, 114)):                # steam
        line = []
        for step in range(25):
            t = step / 24.0
            line.append(((x + math.sin(t * math.tau * 1.1 + index) * 6.0) * u * SCALE, (82 - t * (44 + 8 * (index == 1))) * u * SCALE))
        pen.line(line, fill=WHITE, width=int(5.5 * u * SCALE), joint="curve")
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).ellipse([0, 0, side - 1, side - 1], fill=255)
    image.paste(picture, (int((centre[0] - radius) * SCALE), int((centre[1] - radius) * SCALE)), mask)
    draw = ImageDraw.Draw(image)
    disc(draw, centre, radius + 9, outline=GOLD, width=6)
    disc(draw, centre, radius + 3, outline=RED, width=4)


def leaf(draw: ImageDraw.ImageDraw, foot: tuple[float, float], length: float, angle: float, fill) -> None:
    """A tea leaf growing from `foot` in the direction `angle`."""
    along = (math.cos(angle), math.sin(angle))
    points = []
    for index in range(21):
        t = index / 20.0
        points.append((t, math.sin(t * math.pi) ** 0.8 * 0.20))
    outline = [(t, w) for t, w in points] + [(t, -w) for t, w in reversed(points)]
    shape(draw, [(foot[0] + (along[0] * t - along[1] * w) * length, foot[1] + (along[1] * t + along[0] * w) * length) for t, w in outline], fill)


def sprig(draw: ImageDraw.ImageDraw, at: tuple[float, float], side: float, size: float) -> None:
    """Two leaves and a bud, leaning to `side` (-1 left, 1 right)."""
    for turn, length in ((-0.5, 1.0), (-1.05, 0.82), (-1.62, 0.95)):
        leaf(draw, at, size * length, turn if side > 0.0 else math.pi - turn, GOLD)


def frame(draw: ImageDraw.ImageDraw, width: int, height: int, top: int = 0) -> None:
    box(draw, (11, top + 11, width - 11, height - 11), outline=GOLD, width=6)
    box(draw, (22, top + 22, width - 22, height - 22), outline=CREAM, width=2)


def label(rect: tuple[int, int, int, int], top: int, radius: float) -> Image.Image:
    """The label with the picture in the middle: on the lid, and on the front below the lid's edge (`top`)."""
    image, draw, width, height = panel(rect, GREEN)
    middle = width * 0.5
    frame(draw, width, height, top)
    room = height - top
    band = (height - 11 - room * 0.20, height - 11 - room * 0.055)
    name = top + room * 0.190
    spaced(draw, (middle, name), "CHATAŘSKÝ ČAJ", font(int(room * 0.158)), CREAM, 8)
    centre = (middle, top + room * 0.615)
    emblem(image, centre, radius)
    draw = ImageDraw.Draw(image)
    for side, first, second in ((-1.0, "PRAVÝ", "ČERNÝ"), (1.0, "20", "PYTLÍKŮ")):
        x = middle + side * width * 0.295
        spaced(draw, (x, centre[1] - room * 0.10), first, font(int(room * 0.105), "SemiBold"), GOLD, 4)
        spaced(draw, (x, centre[1] + room * 0.045), second, font(int(room * 0.105), "SemiBold"), GOLD, 4)
    for side in (-1.0, 1.0):                                 # the red band runs behind the picture
        near, far = middle + side * (radius + 13), middle + side * (width * 0.5 - 30)
        box(draw, (min(near, far), band[0], max(near, far), band[1]), fill=RED)
        for y in (band[0], band[1] - 3):
            box(draw, (min(near, far), y, max(near, far), y + 3), fill=GOLD)
        spaced(draw, ((near + far) * 0.5, (band[0] + band[1]) * 0.5), "SILNÝ" if side < 0.0 else "VOŇAVÝ", font(int(room * 0.072), "SemiBold"), CREAM, 5)
        sprig(draw, (middle + side * (width * 0.5 - 56), name + room * 0.050), -side, room * 0.10)
    return finish(image, rect)


def draw_lip() -> Image.Image:
    image, draw, width, height = panel(LIP, GREEN)
    box(draw, (11, 0, width - 11, height - 9), outline=GOLD, width=5)
    spaced(draw, (width * 0.5, height * 0.5 - 4), "KE KAMNŮM I NA CESTU", font(25, "SemiBold"), CREAM, 5)
    for side in (-1.0, 1.0):
        star(draw, (width * 0.5 + side * 190, height * 0.5 - 4), 10, RED)
        star(draw, (width * 0.5 + side * 232, height * 0.5 - 4), 7, GOLD)
    return finish(image, LIP)


def draw_side() -> Image.Image:
    """How to make it, as every box of tea says."""
    image, draw, width, height = panel(SIDE, GREEN)
    frame(draw, width, height)
    box(draw, (36, 78, width - 36, height - 36), fill=CREAM)
    spaced(draw, (width * 0.5, 52), "PŘÍPRAVA", font(30), CREAM, 5)
    lines = ("PYTLÍK DO HRNKU", "ZALÍT VAŘÍCÍ VODOU", "CHVÍLI LOUHOVAT", "PYTLÍK VYNDAT")
    for index, text in enumerate(lines):
        y = 114 + index * 60
        disc(draw, (68, y), 19, fill=RED)
        spaced(draw, (68, y - 1), str(index + 1), font(24), CREAM, 0)
        face = font(20, "SemiBold")
        draw.text((98 * SCALE, y * SCALE), text, font=face, fill=BROWN, anchor="lm")
    return finish(image, SIDE)


def draw_inner() -> Image.Image:
    """The inside of the lid: plain paper with a small greeting."""
    image, draw, width, height = panel(INNER, (214, 192, 146))
    box(draw, (24, 24, width - 24, height - 24), outline=GREEN, width=3)
    spaced(draw, (width * 0.5, height * 0.42), "JEŠTĚ JEDEN HRNEK?", font(44, "SemiBold"), GREEN, 5)
    box(draw, (width * 0.5 - 120, height * 0.57, width * 0.5 + 120, height * 0.57 + 3), fill=RED)
    spaced(draw, (width * 0.5, height * 0.69), "PO POUŽITÍ ZAVŘÍT, AŤ NEVYČICHNE", font(20, "Regular"), BROWN, 3)
    return finish(image, INNER)


def main() -> int:
    rng = random.Random(1974)
    sheet = Image.new("RGB", SIZE, GREEN)
    for rect, picture, scuffs in ((TOP, label(TOP, 0, 88.0), 16), (FRONT, label(FRONT, LIP_COVERS - 8, 77.0), 12), (LIP, draw_lip(), 6), (SIDE, draw_side(), 8), (INNER, draw_inner(), 0)):
        sheet.paste(worn(picture, rng, 8.0, scuffs), (rect[0], rect[1]))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    sheet.save(OUT)
    print("TEABOX_ART_OK %s %dx%d" % (os.path.relpath(OUT, ROOT).replace(os.sep, "/"), SIZE[0], SIZE[1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
