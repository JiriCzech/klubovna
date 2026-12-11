"""Draws the print of the matchbox on the side table: `godot/assets/stove/matchbox.png` (Pillow).

Our own label in the manner of old Czech safety matches (yellow paper, black and red print): the word ZÁPALKY, a
flame in a red oval, a red band BEZPEČNOSTNÍ. One picture holds the four prints of the box; `StoveMatches`
(godot/scripts/stove/stove_matches.gd) maps the box's sides onto them, so the rectangles below and the ones there
must agree:

    TOP     the label                         BOTTOM  the plain underside with small print
    SIDE    the brown striking surface        END     the drawer's end inside the sleeve

Usage:  python tools/matchbox_art.py        (then: godot --headless --path godot --import)
"""
from __future__ import annotations

import math
import os
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "godot", "assets", "stove", "matchbox.png")
OSWALD = os.path.join(ROOT, "tools", "fonts", "oswald", "Oswald.ttf")

SIZE = (1024, 512)
# x0, y0, x1, y1 in pixels of the finished picture
TOP = (0, 0, 530, 360)
SIDE = (0, 362, 530, 512)
END = (532, 362, 892, 512)
BOTTOM = (532, 0, 1024, 334)
SCALE = 3                                  # everything is drawn this much bigger and scaled down (smooth edges)

YELLOW = (238, 190, 44)
YELLOW_PALE = (246, 214, 96)
BLACK = (30, 24, 22)
RED = (196, 44, 30)
STRIKER = (64, 42, 34)
KRAFT = (178, 152, 114)


def font(size: int, weight: str = "Bold") -> ImageFont.FreeTypeFont:
    face = ImageFont.truetype(OSWALD, size * SCALE)
    try:
        face.set_variation_by_name(weight)
    except (OSError, ValueError):          # not a variable font, or no such style: the regular face will do
        pass
    return face


def spaced(draw: ImageDraw.ImageDraw, centre: tuple[float, float], text: str, face: ImageFont.FreeTypeFont, fill, gap: float) -> None:
    """`text` with `gap` pixels (finished size) between its letters, its middle at `centre` (finished size)."""
    widths = [draw.textlength(letter, font=face) for letter in text]
    total = sum(widths) + gap * SCALE * (len(text) - 1)
    x = centre[0] * SCALE - total * 0.5
    for letter, width in zip(text, widths):
        draw.text((x, centre[1] * SCALE), letter, font=face, fill=fill, anchor="lm")
        x += width + gap * SCALE


def box(draw: ImageDraw.ImageDraw, rect: tuple[float, float, float, float], **style) -> None:
    draw.rectangle([value * SCALE for value in rect], **{key: (value * SCALE if key == "width" else value) for key, value in style.items()})


def flame(draw: ImageDraw.ImageDraw, centre: tuple[float, float], width: float, height: float, fill) -> None:
    """A flame leaning a little to the left, its foot at the bottom of the `width` x `height` rectangle round `centre`."""
    shape = [(0.46, 0.0), (0.60, 0.20), (0.80, 0.42), (0.90, 0.64), (0.82, 0.84), (0.64, 0.97), (0.50, 1.0), (0.36, 0.97),
             (0.18, 0.84), (0.10, 0.64), (0.18, 0.46), (0.30, 0.34), (0.34, 0.50), (0.44, 0.34), (0.42, 0.16)]
    draw.polygon([((centre[0] + (u - 0.5) * width) * SCALE, (centre[1] + (v - 0.5) * height) * SCALE) for u, v in shape], fill=fill)


def star(draw: ImageDraw.ImageDraw, centre: tuple[float, float], radius: float, fill) -> None:
    points = []
    for index in range(10):
        angle = -math.pi * 0.5 + index * math.pi / 5.0
        reach = radius if index % 2 == 0 else radius * 0.42
        points.append(((centre[0] + math.cos(angle) * reach) * SCALE, (centre[1] + math.sin(angle) * reach) * SCALE))
    draw.polygon(points, fill=fill)


def worn(image: Image.Image, rng: random.Random, grain: float, scuffs: int) -> Image.Image:
    """Paper grain, and a few pale scuffs along the edges where a box rubs in a pocket."""
    noise = Image.effect_noise(image.size, grain).convert("RGB")
    out = ImageChops.soft_light(image, noise)
    draw = ImageDraw.Draw(out, "RGBA")
    width, height = out.size
    for _ in range(scuffs):
        along = rng.random()
        length = rng.uniform(0.03, 0.12)
        edge = rng.randrange(4)
        if edge < 2:
            y = 1 if edge == 0 else height - 3
            draw.line([(along * width, y), ((along + length) * width, y)], fill=(255, 244, 214, 110), width=rng.randrange(2, 4))
        else:
            x = 1 if edge == 2 else width - 3
            draw.line([(x, along * height), (x, (along + length) * height)], fill=(255, 244, 214, 110), width=rng.randrange(2, 4))
    return out


def panel(rect: tuple[int, int, int, int]) -> tuple[Image.Image, ImageDraw.ImageDraw, int, int]:
    width, height = rect[2] - rect[0], rect[3] - rect[1]
    image = Image.new("RGB", (width * SCALE, height * SCALE), YELLOW)
    return image, ImageDraw.Draw(image), width, height


def finish(image: Image.Image, rect: tuple[int, int, int, int]) -> Image.Image:
    return image.resize((rect[2] - rect[0], rect[3] - rect[1]), Image.LANCZOS)


def draw_top(rng: random.Random) -> Image.Image:
    image, draw, width, height = panel(TOP)
    box(draw, (12, 12, width - 12, height - 12), outline=BLACK, width=9)
    box(draw, (27, 27, width - 27, height - 27), outline=RED, width=3)
    field = (38, 38, width - 38, height - 38)
    box(draw, field, fill=BLACK)
    # The word on top, the flame in its oval in the middle, the red band below.
    spaced(draw, (width * 0.5, 80), "ZÁPALKY", font(56), YELLOW, 7)
    middle = (width * 0.5, 186)
    reach = (132, 66)
    for index in range(40):                                  # short rays round the oval
        angle = index * math.tau / 40.0
        inner = (middle[0] + math.cos(angle) * (reach[0] + 9), middle[1] + math.sin(angle) * (reach[1] + 9))
        outer = (middle[0] + math.cos(angle) * (reach[0] + 26), middle[1] + math.sin(angle) * (reach[1] + 20))
        if field[0] + 6 < outer[0] < field[2] - 6:
            draw.line([(inner[0] * SCALE, inner[1] * SCALE), (outer[0] * SCALE, outer[1] * SCALE)], fill=YELLOW, width=3 * SCALE)
    draw.ellipse([(middle[0] - reach[0]) * SCALE, (middle[1] - reach[1]) * SCALE, (middle[0] + reach[0]) * SCALE, (middle[1] + reach[1]) * SCALE],
                 fill=RED, outline=YELLOW, width=5 * SCALE)
    flame(draw, (middle[0], middle[1] - 2), 74, 108, YELLOW)
    flame(draw, (middle[0] + 1, middle[1] + 18), 34, 56, RED)
    for side in (-1.0, 1.0):
        star(draw, (middle[0] + side * 96, middle[1]), 13, YELLOW)
    box(draw, (field[0], 268, field[2], 314), fill=RED)
    box(draw, (field[0], 268, field[2], 271), fill=YELLOW)
    box(draw, (field[0], 311, field[2], 314), fill=YELLOW)
    spaced(draw, (width * 0.5, 290), "BEZPEČNOSTNÍ", font(31, "SemiBold"), YELLOW_PALE, 5)
    return worn(finish(image, TOP), rng, 9.0, 14)


def draw_bottom(rng: random.Random) -> Image.Image:
    image, draw, width, height = panel(BOTTOM)
    box(draw, (14, 14, width - 14, height - 14), outline=BLACK, width=4)
    spaced(draw, (width * 0.5, 96), "BEZPEČNOSTNÍ ZÁPALKY", font(30), BLACK, 3)
    box(draw, (width * 0.5 - 150, 128, width * 0.5 + 150, 132), fill=RED)
    spaced(draw, (width * 0.5, 172), "40 KS", font(40), RED, 4)
    spaced(draw, (width * 0.5, 240), "CHRAŇTE PŘED DĚTMI", font(21, "Regular"), BLACK, 3)
    spaced(draw, (width * 0.5, 276), "ŠKRTEJTE SMĚREM OD SEBE", font(17, "Regular"), BLACK, 2)
    return worn(finish(image, BOTTOM), rng, 9.0, 10)


def draw_side(rng: random.Random) -> Image.Image:
    """The striking surface: dark brown and gritty, with the pale tracks matches have left along it."""
    image, draw, width, height = panel(SIDE)
    box(draw, (0, 15, width, height - 15), fill=STRIKER)
    small = finish(image, SIDE)
    grit = Image.effect_noise(small.size, 46.0).convert("RGB")
    strip = ImageChops.soft_light(small, grit)
    strip.paste(small.crop((0, 0, width, 15)), (0, 0))
    strip.paste(small.crop((0, height - 15, width, height)), (0, height - 15))
    tracks = Image.new("RGBA", strip.size, (0, 0, 0, 0))
    pen = ImageDraw.Draw(tracks)
    for _ in range(26):
        y = rng.uniform(30, height - 30)
        x = rng.uniform(-20, width * 0.7)
        length = rng.uniform(70, 260)
        pen.line([(x, y), (x + length, y + rng.uniform(-5, 5))], fill=(178, 150, 128, rng.randrange(40, 100)), width=rng.randrange(1, 4))
    for _ in range(5):                                       # where a head went off: a short pale burn
        x, y = rng.uniform(40, width - 80), rng.uniform(36, height - 36)
        pen.ellipse([x, y - 3, x + rng.uniform(18, 40), y + 3], fill=(214, 196, 176, 90))
    strip.paste(tracks.filter(ImageFilter.GaussianBlur(0.7)), (0, 0), tracks.filter(ImageFilter.GaussianBlur(0.7)))
    return worn(strip, rng, 4.0, 6)


def draw_end(rng: random.Random) -> Image.Image:
    """The sleeve's cut edge round the drawer's cardboard end."""
    image, draw, width, height = panel(END)
    box(draw, (9, 9, width - 9, height - 9), fill=(52, 40, 30))
    box(draw, (13, 13, width - 13, height - 13), fill=KRAFT)
    box(draw, (13, 13, width - 13, 19), fill=(150, 126, 92))
    return worn(finish(image, END), rng, 14.0, 4)


def main() -> int:
    rng = random.Random(1961)
    sheet = Image.new("RGB", SIZE, YELLOW)
    for rect, picture in ((TOP, draw_top(rng)), (BOTTOM, draw_bottom(rng)), (SIDE, draw_side(rng)), (END, draw_end(rng))):
        sheet.paste(picture, (rect[0], rect[1]))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    sheet.save(OUT)
    print("MATCHBOX_ART_OK %s %dx%d" % (os.path.relpath(OUT, ROOT).replace(os.sep, "/"), SIZE[0], SIZE[1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
