"""Tiling cloth textures for the characters (numpy only, no bpy): an albedo multiplier, a normal map and an ORM map
per kind of cloth.

Every map tiles in both directions. The albedo is a near-white multiplier stored in sRGB: the character's colour
multiplies it in Godot, so its mean stays close to white (`ALBEDO_MEAN`, linear) and a garment keeps its colour
level. `tile_m` is the real width of one tile: the part UVs are metric (`exporter._scale_uvs_to_metres`: one UV unit
is one metre of the canonical surface), and Godot sets `uv1_scale` to 1 / tile_m (`CharacterMaterials`). Features
under about 2 mm vanish at the table's distance (1 px is about 1.3 mm at 1.2 m in Full HD), so every kind has a
coarse layer (heather, slubs, pills, stitches) besides its fine weave. Smart UV islands are turned every which way,
so the patterns are kept nearly isotropic, except the stitches of knits.

ORM = ambient occlusion (R, darkens only the ambient light), roughness (G), metallic (B, always 0).

    write_all(out_dir) -> paths    # cloth_<kind>_albedo.png, _normal.png, _orm.png and cloth_textures.json
"""

import json
import os
from typing import Callable, Dict, List, Tuple

import numpy as np

from room_engine.texgen import normal_from_height, spectral_noise, to_u8, write_png

SIZE = 512
ALBEDO_MEAN = 0.95      # mean of the linear albedo multiplier


def _grid(n: int) -> Tuple[np.ndarray, np.ndarray]:
    """(u, v) of every texel centre in 0..1; v grows downwards with the image rows."""
    v, u = np.mgrid[0:n, 0:n].astype(np.float64)
    return (u + 0.5) / n, (v + 0.5) / n


def _smooth(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _lin_to_srgb(x: np.ndarray) -> np.ndarray:
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(x, 1.0 / 2.4) - 0.055)


def _normalise_albedo(lin: np.ndarray) -> np.ndarray:
    """Scale a linear multiplier to the mean `ALBEDO_MEAN` (clipped at white)."""
    return np.clip(lin * (ALBEDO_MEAN / float(lin.mean())), 0.0, 1.0)


def _leg(x: np.ndarray, y: np.ndarray, cx: np.ndarray, cy: np.ndarray, angle: float, half_len: float,
         half_wid: float) -> np.ndarray:
    """A rounded yarn leg (0..1) centred at (cx, cy), its axis `angle` radians off the vertical."""
    dx, dy = x - cx, y - cy
    along = dx * np.sin(angle) + dy * np.cos(angle)
    across = dx * np.cos(angle) - dy * np.sin(angle)
    r2 = (along / half_len) ** 2 + (across / half_wid) ** 2
    return np.clip(1.0 - r2, 0.0, None) ** 0.6


def _stitches(rng: np.random.Generator, n: int, cols: int, rows: int, purl_every: int = 0) -> Tuple[np.ndarray, np.ndarray]:
    """Stockinette: columns of V stitches (two slanted legs per stitch, the V pointing down the image).

    Returns (height 0..1, per-stitch tone about 0). With `purl_every` = 2 every other column lies low (1x1 rib)."""
    u, v = _grid(n)
    cx, cy = u * cols, v * rows
    col = np.floor(cx).astype(np.int64) % cols
    fx = cx - np.floor(cx) - 0.5
    jitter = rng.normal(0.0, 0.03, (rows, cols, 2))
    tone_of = rng.normal(0.0, 1.0, (rows, cols))
    height = np.zeros((n, n))
    tone = np.zeros((n, n))
    for dy in (-1, 0, 1):
        row = (np.floor(cy).astype(np.int64) + dy) % rows
        fy = cy - np.floor(cy) - dy
        jx = jitter[row, col, 0]
        jy = jitter[row, col, 1]
        for side in (-1.0, 1.0):
            bump = _leg(fx, fy, side * 0.21 + jx, 0.5 + jy, -side * 0.42, 0.58, 0.21)
            top = bump > height
            height = np.where(top, bump, height)
            tone = np.where(top, tone_of[row, col], tone)
    if purl_every:
        height = np.where(col % purl_every == 0, height, 0.35 * height)
    return height, tone


def _pills(rng: np.random.Generator, n: int, count: int, radius_px: Tuple[float, float]) -> np.ndarray:
    """Small round bumps (fleece pills), wrapped at the tile edges."""
    out = np.zeros((n, n))
    for _ in range(count):
        r = rng.uniform(*radius_px)
        x0, y0 = rng.uniform(0.0, n, 2)
        reach = int(np.ceil(r * 2.5))
        xs = np.arange(int(x0) - reach, int(x0) + reach + 1)
        ys = np.arange(int(y0) - reach, int(y0) + reach + 1)
        d2 = (xs[None, :] + 0.5 - x0) ** 2 + (ys[:, None] + 0.5 - y0) ** 2
        out[np.ix_(ys % n, xs % n)] += np.exp(-d2 / (r * r)) * rng.uniform(0.6, 1.0)
    return np.clip(out, 0.0, 1.0)


def _maps(albedo_lin: np.ndarray, height: np.ndarray, roughness: np.ndarray, occlusion: np.ndarray,
          normal_strength: float) -> Dict[str, np.ndarray]:
    return {
        "albedo": _lin_to_srgb(_normalise_albedo(albedo_lin)),
        "normal": normal_from_height(height, normal_strength, True),
        "orm": np.stack([np.clip(occlusion, 0.0, 1.0), np.clip(roughness, 0.05, 1.0), np.zeros_like(height)], axis=-1),
    }


def fleece(n: int, seed: int) -> Dict[str, np.ndarray]:
    """Brushed fleece: a soft fuzz, small pills, a gentle heather."""
    rng = np.random.default_rng(seed)
    fuzz = spectral_noise(rng, n, n, 60.0, 240.0, 0.3)
    soft = spectral_noise(rng, n, n, 8.0, 40.0, 1.0)
    pills = _pills(rng, n, 650, (3.0, 7.0))
    heather = spectral_noise(rng, n, n, 3.0, 16.0, 1.2)
    specks = spectral_noise(rng, n, n, 120.0, 256.0, 0.0)
    height = 0.30 * soft + 0.22 * fuzz + 1.0 * pills
    albedo = 1.0 + 0.024 * heather + 0.014 * specks + 0.02 * pills - 0.012 * np.clip(-fuzz, 0.0, None)
    rough = 0.94 + 0.02 * fuzz - 0.03 * pills
    occl = 0.93 + 0.05 * _smooth(-1.0, 1.0, soft) + 0.02 * pills
    return _maps(albedo, height, rough, occl, 3.0)


def knit(n: int, seed: int, cols: int, rows: int, purl_every: int = 0) -> Dict[str, np.ndarray]:
    """Chunky stockinette (or 1x1 rib with `purl_every` = 2): V stitches with a yarn fuzz and a heather."""
    rng = np.random.default_rng(seed)
    stitch, tone = _stitches(rng, n, cols, rows, purl_every)
    fuzz = spectral_noise(rng, n, n, 90.0, 256.0, 0.4)
    heather = spectral_noise(rng, n, n, 2.0, 12.0, 1.2)
    height = stitch + 0.06 * fuzz * (stitch > 0.05)
    albedo = 0.90 + 0.10 * stitch + 0.02 * tone + 0.025 * heather + 0.01 * fuzz
    rough = 0.93 - 0.04 * stitch + 0.02 * fuzz
    occl = 0.68 + 0.32 * _smooth(0.0, 0.55, stitch)
    return _maps(albedo, height, rough, occl, 2.6)


def jersey(n: int, seed: int) -> Dict[str, np.ndarray]:
    """Fine single jersey (T-shirts): tiny stitches, flat, with slubs along the rows and a light heather."""
    rng = np.random.default_rng(seed)
    stitch, tone = _stitches(rng, n, 32, 40)
    slub = spectral_noise(rng, n, n, 3.0, 40.0, 1.0, stretch_u=6.0)
    heather = spectral_noise(rng, n, n, 2.0, 10.0, 1.2)
    height = 0.55 * stitch + 0.10 * slub
    albedo = 0.95 + 0.05 * stitch + 0.012 * tone + 0.02 * slub + 0.02 * heather
    rough = 0.86 - 0.03 * stitch + 0.02 * slub
    occl = 0.88 + 0.12 * _smooth(0.0, 0.5, stitch)
    return _maps(albedo, height, rough, occl, 1.6)


def denim(n: int, seed: int) -> Dict[str, np.ndarray]:
    """Denim: a twill diagonal, warp streaks of uneven dye (slubs) and a faint heather."""
    rng = np.random.default_rng(seed)
    u, v = _grid(n)
    twill = 0.5 + 0.5 * np.sin(2.0 * np.pi * (u + v) * 24.0)
    threads = 0.5 + 0.5 * np.cos(2.0 * np.pi * u * 48.0)
    slub = spectral_noise(rng, n, n, 2.0, 48.0, 1.0, stretch_u=10.0)
    heather = spectral_noise(rng, n, n, 2.0, 10.0, 1.2)
    fuzz = spectral_noise(rng, n, n, 100.0, 256.0, 0.3)
    height = 0.65 * twill + 0.15 * threads + 0.10 * slub + 0.05 * fuzz
    albedo = 0.92 + 0.06 * twill + 0.045 * slub + 0.02 * heather + 0.01 * fuzz
    rough = 0.86 + 0.03 * slub - 0.03 * twill
    occl = 0.90 + 0.10 * twill
    return _maps(albedo, height, rough, occl, 1.8)


def canvas(n: int, seed: int, threads: int = 30) -> Dict[str, np.ndarray]:
    """Plain-weave cotton canvas or twill (shorts, caps, shoe uppers): yarn bumps, slubs, specks."""
    rng = np.random.default_rng(seed)
    u, v = _grid(n)
    warp = spectral_noise(rng, n, n, 2.0, 12.0, 1.0) * 0.06
    weave = (np.sin(np.pi * (u * threads + warp)) ** 2) * (np.sin(np.pi * (v * threads + warp)) ** 2)
    slub = spectral_noise(rng, n, n, 2.0, 30.0, 1.0, stretch_u=4.0)
    specks = spectral_noise(rng, n, n, 120.0, 256.0, 0.0)
    height = 0.7 * weave + 0.12 * slub + 0.04 * specks
    albedo = 0.94 + 0.06 * weave + 0.03 * slub + 0.012 * specks
    rough = 0.90 - 0.03 * weave + 0.02 * slub
    occl = 0.88 + 0.12 * weave
    return _maps(albedo, height, rough, occl, 1.6)


def felt(n: int, seed: int) -> Dict[str, np.ndarray]:
    """Felted wool (slippers): a matted fuzz without any weave."""
    rng = np.random.default_rng(seed)
    coarse = spectral_noise(rng, n, n, 6.0, 40.0, 1.0)
    fine = spectral_noise(rng, n, n, 60.0, 256.0, 0.3)
    height = 0.5 * coarse + 0.3 * fine
    albedo = 1.0 + 0.03 * coarse + 0.015 * fine
    rough = 0.96 + 0.02 * fine
    occl = 0.92 + 0.06 * _smooth(-1.0, 1.0, coarse)
    return _maps(albedo, height, rough, occl, 2.0)


## kind -> (builder, real tile width in metres): knit stitches 5 x 4 mm, rib columns 3 mm, jersey stitches
## 1.25 x 1.0 mm, denim twill 0.9 mm, canvas threads 1 mm.
KINDS: Dict[str, Tuple[Callable[[], Dict[str, np.ndarray]], float]] = {
    "fleece": (lambda: fleece(SIZE, 71), 0.10),
    "knit": (lambda: knit(SIZE, 72, 16, 20), 0.08),
    "rib": (lambda: knit(SIZE, 73, 16, 24, purl_every=2), 0.048),
    "jersey": (lambda: jersey(SIZE, 74), 0.04),
    "denim": (lambda: denim(SIZE, 75), 0.03),
    "canvas": (lambda: canvas(SIZE, 76), 0.03),
    "felt": (lambda: felt(SIZE, 77), 0.06),
}
MANIFEST = "cloth_textures.json"


def write_all(out_dir: str) -> List[str]:
    """Write every kind's three maps and the manifest (`kind -> tile_m`) into `out_dir`."""
    os.makedirs(out_dir, exist_ok=True)
    paths: List[str] = []
    manifest: Dict[str, Dict[str, float]] = {}
    for kind, (build, tile_m) in KINDS.items():
        maps = build()
        for suffix in ("albedo", "normal", "orm"):
            path = os.path.join(out_dir, "cloth_%s_%s.png" % (kind, suffix))
            write_png(path, to_u8(maps[suffix]))
            paths.append(path)
        manifest[kind] = {"tile_m": tile_m}
    path = os.path.join(out_dir, MANIFEST)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        json.dump({"version": 1, "kinds": manifest}, handle, indent=2)
        handle.write("\n")
    paths.append(path)
    return paths
