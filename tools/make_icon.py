"""Draws the game's icon: a pink neon K on the clubhouse's green wallpaper.

    python tools/make_icon.py

Writes godot/assets/ui/icon.png (window icon) and icon.ico (icon of the exported exe). Needs Pillow.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = Path(__file__).resolve().parent.parent / "godot" / "assets" / "ui"
SIZE = 1024  # drawn large, scaled down for smooth edges
WALL_TOP = (40, 78, 66)
WALL_BOTTOM = (17, 36, 31)
NEON = (255, 150, 200)
NEON_CORE = (255, 236, 244)
# The K as three strokes, in units of the icon size.
STROKES = [
    ((0.36, 0.24), (0.36, 0.76)),
    ((0.36, 0.52), (0.66, 0.24)),
    ((0.47, 0.44), (0.68, 0.76)),
]


def stroke_layer(width: int, color: tuple) -> Image.Image:
    layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    for start, end in STROKES:
        a = (start[0] * SIZE, start[1] * SIZE)
        b = (end[0] * SIZE, end[1] * SIZE)
        draw.line([a, b], fill=color + (255,), width=width)
        for x, y in (a, b):  # round caps
            draw.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2], fill=color + (255,))
    return layer


def build() -> Image.Image:
    wall = Image.new("RGBA", (SIZE, SIZE))
    draw = ImageDraw.Draw(wall)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        draw.line([(0, y), (SIZE, y)], fill=tuple(round(WALL_TOP[i] + (WALL_BOTTOM[i] - WALL_TOP[i]) * t) for i in range(3)) + (255,))
    # The wallpaper's small diamonds, faint.
    step = SIZE // 8
    for row in range(-1, 10):
        for col in range(-1, 10):
            cx = col * step + (step // 2 if row % 2 else 0)
            cy = row * step
            r = step * 0.16
            draw.polygon([(cx, cy - r), (cx + r * 0.7, cy), (cx, cy + r), (cx - r * 0.7, cy)], outline=(120, 170, 140, 70), width=4)

    glow_wide = stroke_layer(int(SIZE * 0.15), NEON).filter(ImageFilter.GaussianBlur(SIZE * 0.07))
    glow_wide.putalpha(glow_wide.getchannel("A").point(lambda v: int(v * 0.55)))
    glow_near = stroke_layer(int(SIZE * 0.085), NEON).filter(ImageFilter.GaussianBlur(SIZE * 0.018))
    tube = stroke_layer(int(SIZE * 0.062), NEON)
    core = stroke_layer(int(SIZE * 0.026), NEON_CORE).filter(ImageFilter.GaussianBlur(SIZE * 0.004))
    for layer in (glow_wide, glow_near, tube, core):
        wall = Image.alpha_composite(wall, layer)

    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=int(SIZE * 0.21), fill=255)
    wall.putalpha(mask)
    return wall


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    icon = build()
    icon.resize((256, 256), Image.LANCZOS).save(OUT_DIR / "icon.png")
    icon.resize((256, 256), Image.LANCZOS).save(
        OUT_DIR / "icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    )
    print("ICON_OK", OUT_DIR)


if __name__ == "__main__":
    main()
