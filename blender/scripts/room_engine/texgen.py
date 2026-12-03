"""Procedural wood textures (numpy only, no bpy): albedo, normal and ORM maps.

Everything is built from periodic spectral noise, so the plank textures tile in both directions.
Image arrays are indexed [row, column]; `u` runs along the grain (columns), `v` across it (rows).
Normal maps use the OpenGL convention (green = up in the image), which is what Godot expects.
ORM = ambient occlusion (R), roughness (G), metallic (B).
"""

import struct
import zlib
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple

import numpy as np

Color = Tuple[float, float, float]


# ----------------------------------------------------------------------------------------------
# Files
# ----------------------------------------------------------------------------------------------

def write_png(path: str, pixels: np.ndarray) -> None:
    """Write an 8-bit PNG (grey, RGB or RGBA) without any colour management."""
    if pixels.dtype != np.uint8:
        raise TypeError("write_png expects uint8 pixels")
    height, width = pixels.shape[:2]
    channels = 1 if pixels.ndim == 2 else pixels.shape[2]
    color_type = {1: 0, 3: 2, 4: 6}[channels]
    rows = np.zeros((height, width * channels + 1), np.uint8)
    rows[:, 1:] = pixels.reshape(height, -1)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)))
        handle.write(chunk(b"IDAT", zlib.compress(rows.tobytes(), 6)))
        handle.write(chunk(b"IEND", b""))


def to_u8(values: np.ndarray) -> np.ndarray:
    return (np.clip(values, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


# ----------------------------------------------------------------------------------------------
# Noise and small helpers
# ----------------------------------------------------------------------------------------------

def spectral_noise(rng: np.random.Generator, height: int, width: int, f_lo: float, f_hi: float,
                   beta: float = 1.0, stretch_u: float = 1.0) -> np.ndarray:
    """Periodic noise with zero mean and unit deviation.

    `f_lo`..`f_hi` is the band in cycles per tile. `stretch_u` > 1 makes features that many times
    longer along u than across it. `beta` is the spectral slope (0 = white inside the band).
    """
    fy = np.fft.fftfreq(height)[:, None] * height
    fx = np.fft.rfftfreq(width)[None, :] * width
    radius = np.sqrt((fx * stretch_u) ** 2 + fy ** 2)
    amplitude = np.where((radius >= f_lo) & (radius <= f_hi), np.maximum(radius, 1e-6) ** -beta, 0.0)
    phase = rng.uniform(0.0, 2.0 * np.pi, amplitude.shape)
    field_ = np.fft.irfft2(amplitude * np.exp(1j * phase), s=(height, width))
    field_ -= field_.mean()
    return field_ / max(float(field_.std()), 1e-9)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a: np.ndarray, b: np.ndarray, t: np.ndarray) -> np.ndarray:
    return a + (b - a) * t


def color_field(color: Color, shape: Tuple[int, int]) -> np.ndarray:
    return np.broadcast_to(np.asarray(color, np.float64), shape + (3,)).copy()


def normal_from_height(height_map: np.ndarray, strength: float, wrap: bool = True) -> np.ndarray:
    """Tangent-space normal map (0..1 RGB) from a height map; `strength` in texels of depth per unit."""
    if wrap:
        du = (np.roll(height_map, -1, axis=1) - np.roll(height_map, 1, axis=1)) * 0.5
        dv = (np.roll(height_map, -1, axis=0) - np.roll(height_map, 1, axis=0)) * 0.5
    else:
        dv, du = np.gradient(height_map)
    nx = -du * strength
    ny = dv * strength  # rows grow downwards, green points up
    nz = np.ones_like(height_map)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, nz * inv * 0.5 + 0.5], axis=-1)


# ----------------------------------------------------------------------------------------------
# Wood
# ----------------------------------------------------------------------------------------------

@dataclass
class WoodSpec:
    """One wood surface. Sizes in pixels unless stated."""
    size: int = 2048
    seed: int = 1
    planks: int = 16                      # plank rows across the tile (1 = one continuous board)
    joints_per_plank: Tuple[int, int] = (0, 0)   # butt joints along a plank (min, max)
    gap_px: float = 3.0                   # half width of the dark seam between planks
    bevel_px: float = 9.0                 # rounded plank edge
    ring_px: Tuple[float, float] = (9.0, 20.0)   # growth ring spacing range across a plank
    warp: float = 2.6                     # how far the rings wander (in rings)
    arch: float = 5.0                     # cathedral arches (in rings); 0 = straight grain
    knots: int = 5
    light: Color = (0.36, 0.22, 0.14)     # early wood (sRGB)
    dark: Color = (0.20, 0.11, 0.07)      # late wood (sRGB)
    plank_tint: float = 0.16              # brightness spread between planks
    hue_spread: float = 0.05              # red/yellow spread between planks
    ring_contrast: float = 0.62
    ring_sharpness: float = 2.4           # higher = thinner dark late-wood lines
    fibre: float = 0.10
    pores: float = 0.35
    roughness: Tuple[float, float] = (0.58, 0.80)  # late wood .. early wood
    normal_strength: float = 2.2
    seam_dirt: float = 0.35               # darkening next to the seams


@dataclass
class WoodMaps:
    albedo: np.ndarray          # float RGB 0..1 (sRGB values)
    height: np.ndarray          # float, arbitrary units (about -1..1)
    roughness: np.ndarray
    occlusion: np.ndarray
    plank_id: np.ndarray        # int per row
    seam: np.ndarray            # 0..1, 1 on a seam or joint
    extra: Dict[str, np.ndarray] = field(default_factory=dict)


def _wrap_delta(a: np.ndarray, b: float, period: float) -> np.ndarray:
    """Shortest signed distance from b to a on a circle of length `period`."""
    return (a - b + period * 0.5) % period - period * 0.5


def wood(spec: WoodSpec) -> WoodMaps:
    rng = np.random.default_rng(spec.seed)
    n = spec.size
    shape = (n, n)
    rows = np.arange(n, dtype=np.float64)[:, None]
    cols = np.arange(n, dtype=np.float64)[None, :]

    plank_h = n / spec.planks
    plank_of_row = np.minimum((rows / plank_h).astype(int), spec.planks - 1)        # (n, 1)
    v_local = rows / plank_h - plank_of_row                                          # 0..1 across the plank
    edge_px = np.minimum(v_local, 1.0 - v_local) * plank_h                           # distance to the seam

    # Butt joints: every plank is cut into boards with their own look.
    board_of = np.zeros(shape, dtype=np.int64)
    joint_px = np.full(shape, 1e6)
    board_count = 0
    for k in range(spec.planks):
        count = int(rng.integers(spec.joints_per_plank[0], spec.joints_per_plank[1] + 1))
        row_mask = (plank_of_row[:, 0] == k)
        if count == 0:
            board_of[row_mask, :] = board_count
            board_count += 1
            continue
        positions = np.sort((rng.uniform(0.0, 1.0) + (np.arange(count) + rng.uniform(-0.25, 0.25, count)) / count) % 1.0) * n
        segment = np.searchsorted(positions, cols[0], side="right") % count          # wraps around the tile
        board_of[row_mask, :] = board_count + segment[None, :]
        distance = np.abs((cols[0][:, None] - positions[None, :] + n * 0.5) % n - n * 0.5).min(axis=1)
        joint_px[row_mask, :] = distance[None, :]
        board_count += count

    def per_board(low: float, high: float) -> np.ndarray:
        return rng.uniform(low, high, board_count)[board_of]

    ring_px = per_board(*spec.ring_px)
    if spec.planks == 1:
        ring_px = n / np.round(n / ring_px)      # whole number of rings, so the tile also wraps across the grain
    ring_offset = per_board(0.0, 40.0)
    arch_amount = per_board(-1.0, 1.0) * spec.arch
    arch_center = per_board(0.0, 1.0)
    arch_cycles = rng.integers(1, 3, board_count)[board_of]
    tint = per_board(-1.0, 1.0)
    hue = per_board(-1.0, 1.0)
    cup = per_board(-1.0, 1.0)

    warp_slow = spectral_noise(rng, n, n, 1.0, 10.0, beta=1.2, stretch_u=7.0)
    warp_mid = spectral_noise(rng, n, n, 6.0, 40.0, beta=1.0, stretch_u=5.0)
    fibre = spectral_noise(rng, n, n, 60.0, n * 0.5, beta=0.3, stretch_u=40.0)
    pore_noise = spectral_noise(rng, n, n, 120.0, n * 0.5, beta=0.0, stretch_u=14.0)
    blotch = spectral_noise(rng, n, n, 1.0, 7.0, beta=1.5, stretch_u=2.5)
    micro = spectral_noise(rng, n, n, 200.0, n * 0.5, beta=0.0)

    ring_coord = (v_local * plank_h) / ring_px + ring_offset
    ring_coord = ring_coord + spec.warp * warp_slow + 0.45 * warp_mid
    ring_coord = ring_coord + arch_amount * 0.5 * (1.0 - np.cos(2.0 * np.pi * (cols / n - arch_center) * arch_cycles))

    # Knots: rings bend around them, the core is dark with its own rings.
    knot_weight = np.zeros(shape)
    knot_rings = np.zeros(shape)
    for _ in range(spec.knots):
        ku, kv = rng.uniform(0.0, n), rng.uniform(0.0, n)
        radius = rng.uniform(0.10, 0.22) * plank_h if spec.planks > 1 else rng.uniform(14.0, 34.0) * n / 2048.0
        kv = (np.floor(kv / plank_h) + rng.uniform(0.3, 0.7)) * plank_h              # keep it inside a plank
        du = _wrap_delta(cols, ku, n) / 1.9
        dv = _wrap_delta(rows, kv, n)
        rho = np.sqrt(du * du + dv * dv) / radius
        same_plank = (plank_of_row == int(kv // plank_h))
        ring_coord = ring_coord + np.where(same_plank, 3.2 * np.exp(-0.5 * (rho / 1.7) ** 2) * np.sign(dv + 1e-9), 0.0)
        core = smoothstep(1.25, 0.75, rho) * same_plank
        knot_weight = np.maximum(knot_weight, core)
        knot_rings = np.where(core > 0.0, rho * 3.5, knot_rings)

    t = ring_coord % 1.0
    late = t ** spec.ring_sharpness * (1.0 - smoothstep(0.90, 1.0, t))    # 0 early wood .. 1 late wood line
    late = late / max(float(late.max()), 1e-6)
    knot_late = (knot_rings % 1.0) ** 1.5
    late = mix(late, 0.55 + 0.45 * knot_late, knot_weight)

    light = color_field(spec.light, shape)
    dark = color_field(spec.dark, shape)
    albedo = mix(light, dark, (spec.ring_contrast * late)[..., None])
    albedo *= (1.0 + spec.plank_tint * tint + 0.07 * blotch + spec.fibre * 0.5 * fibre)[..., None]
    albedo[..., 0] *= 1.0 + spec.hue_spread * hue
    albedo[..., 2] *= 1.0 - spec.hue_spread * hue
    pores = smoothstep(1.1, 2.2, pore_noise) * spec.pores * (1.0 - 0.6 * late)
    albedo *= (1.0 - 0.45 * pores)[..., None]
    albedo *= (1.0 - 0.35 * knot_weight)[..., None]

    # Seams and joints.
    seam_px = joint_px if spec.planks == 1 else np.minimum(np.broadcast_to(edge_px, shape), joint_px)
    gap = 1.0 - smoothstep(spec.gap_px * 0.55, spec.gap_px * 1.35, seam_px)
    bevel = (1.0 - smoothstep(0.0, spec.bevel_px, seam_px)) ** 2
    dirt = (1.0 - smoothstep(0.0, spec.bevel_px * 2.6, seam_px)) * (0.6 + 0.4 * blotch.clip(-1, 1))
    albedo *= (1.0 - spec.seam_dirt * dirt.clip(0, 1))[..., None]
    albedo *= (1.0 - 0.86 * gap)[..., None]

    height = 0.22 * late + 0.10 * fibre - 0.35 * pores + 0.03 * micro
    height += 0.9 * cup * (v_local - 0.5) ** 2 * 4.0 * (spec.planks > 1)
    height -= 0.9 * bevel
    height -= 2.2 * gap

    rough = mix(np.full(shape, spec.roughness[1]), np.full(shape, spec.roughness[0]), late)
    rough = rough + 0.05 * blotch + 0.10 * pores + 0.25 * gap + 0.03 * micro
    occlusion = 1.0 - 0.75 * gap - 0.22 * bevel - 0.10 * pores

    return WoodMaps(albedo=np.clip(albedo, 0.0, 1.0), height=height, roughness=np.clip(rough, 0.05, 1.0),
                    occlusion=np.clip(occlusion, 0.0, 1.0), plank_id=plank_of_row[:, 0], seam=gap,
                    extra={"late": late, "blotch": blotch, "fibre": fibre})


# ----------------------------------------------------------------------------------------------
# Worn table top (one unique texture, not tileable)
# ----------------------------------------------------------------------------------------------

@dataclass
class TableTopSpec:
    size: int = 2048
    seed: int = 7
    world_size: float = 1.5               # metres covered by the texture
    radius: float = 0.70                  # table radius in metres
    planks: int = 8
    raw_light: Color = (0.62, 0.47, 0.31)     # bare wood where the finish is gone
    raw_dark: Color = (0.46, 0.33, 0.21)
    finish_light: Color = (0.50, 0.31, 0.17)  # stained, varnished wood
    finish_dark: Color = (0.27, 0.145, 0.075)
    scratches: int = 190
    cup_rings: int = 4
    normal_strength: float = 2.0


def table_top(spec: TableTopSpec) -> WoodMaps:
    rng = np.random.default_rng(spec.seed)
    n = spec.size
    shape = (n, n)
    px_per_m = n / spec.world_size
    base = wood(WoodSpec(size=n, seed=spec.seed, planks=spec.planks, joints_per_plank=(0, 0), gap_px=1.6,
                         bevel_px=5.0, ring_px=(8.0, 17.0), warp=1.5, arch=5.0, knots=4, ring_sharpness=3.4,
                         light=spec.finish_light, dark=spec.finish_dark, plank_tint=0.10, hue_spread=0.04,
                         ring_contrast=0.60, fibre=0.12, pores=0.40, roughness=(0.30, 0.42), seam_dirt=0.45))
    late = base.extra["late"]
    rows = np.arange(n, dtype=np.float64)[:, None]
    cols = np.arange(n, dtype=np.float64)[None, :]
    center = (n - 1) * 0.5
    dist = np.sqrt((cols - center) ** 2 + (rows - center) ** 2) / (spec.radius * px_per_m)   # 1 at the rim
    angle = np.arctan2(rows - center, cols - center)

    low = spectral_noise(rng, n, n, 1.0, 6.0, beta=1.4)
    mid = spectral_noise(rng, n, n, 6.0, 50.0, beta=1.1, stretch_u=2.2)
    fine = spectral_noise(rng, n, n, 40.0, 400.0, beta=0.6, stretch_u=3.0)

    # Where the finish is worn through: the rim (arms and elbows), four seats, seams, random chips.
    seats = 0.5 + 0.5 * np.cos(4.0 * (angle - 0.3))
    rim = smoothstep(0.86, 1.02, dist + 0.05 * low + 0.05 * seats)
    plank_h = n / spec.planks
    v_frac = (rows / plank_h) % 1.0
    seam_near = np.broadcast_to(1.0 - smoothstep(0.0, 26.0, np.minimum(v_frac, 1.0 - v_frac) * plank_h), shape)
    chips = smoothstep(0.63, 0.88, 0.33 * mid + 0.22 * fine + 0.55 * rim + 0.38 * seam_near * (0.5 + 0.5 * low) + 0.25 * low - 0.05)
    wear = np.clip(np.maximum(chips, 0.80 * smoothstep(0.55, 1.0, rim)), 0.0, 1.0)
    thin = np.clip(0.45 * smoothstep(-0.6, 1.4, low + 0.6 * mid) * smoothstep(0.25, 0.95, dist), 0.0, 1.0)  # finish rubbed thin

    raw = mix(color_field(spec.raw_light, shape), color_field(spec.raw_dark, shape), (0.75 * late)[..., None])
    raw *= (1.0 + 0.06 * base.extra["fibre"] + 0.05 * low)[..., None]
    albedo = mix(base.albedo, raw, np.clip(wear + 0.35 * thin, 0.0, 1.0)[..., None])
    # A dark edge of old finish around every chip.
    chip_edge = smoothstep(0.10, 0.50, wear) * (1.0 - smoothstep(0.50, 0.95, wear))
    albedo *= (1.0 - 0.22 * chip_edge)[..., None]

    height = base.height - 0.30 * wear
    rough = base.roughness + 0.36 * wear + 0.12 * thin
    occlusion = base.occlusion.copy()

    # Scratches: mostly short, a few long ones; lighter, slightly sunk, rougher.
    scratch = np.zeros(shape)
    for _ in range(spec.scratches):
        r = spec.radius * px_per_m * np.sqrt(rng.uniform(0.0, 1.0))
        a = rng.uniform(0.0, 2.0 * np.pi)
        x0, y0 = center + r * np.cos(a), center + r * np.sin(a)
        length = float(np.clip(rng.lognormal(3.9, 0.8), 14.0, 620.0))
        direction = rng.normal(0.0, 0.55) if rng.uniform() < 0.6 else rng.uniform(0.0, np.pi)
        dx, dy = np.cos(direction), np.sin(direction)
        bend = rng.normal(0.0, 0.0006)
        width = rng.uniform(0.55, 1.5)
        strength = rng.uniform(0.25, 1.0)
        pad = int(length * 0.5 + 6)
        c0, c1 = max(int(x0) - pad, 0), min(int(x0) + pad, n)
        r0, r1 = max(int(y0) - pad, 0), min(int(y0) + pad, n)
        if c1 <= c0 or r1 <= r0:
            continue
        xs = cols[:, c0:c1] - x0
        ys = rows[r0:r1, :] - y0
        along = xs * dx + ys * dy
        across = -xs * dy + ys * dx - bend * along * along
        taper = np.clip(1.0 - (np.abs(along) / (length * 0.5)) ** 3, 0.0, 1.0)
        line = np.clip(1.0 - np.abs(across) / width, 0.0, 1.0) * taper * strength
        scratch[r0:r1, c0:c1] = np.maximum(scratch[r0:r1, c0:c1], line)
    albedo = mix(albedo, np.clip(albedo * 1.55 + 0.06, 0.0, 1.0), (0.75 * scratch * (1.0 - 0.6 * wear))[..., None])
    height -= 0.45 * scratch
    rough += 0.22 * scratch

    # Cup rings and a few old stains.
    for _ in range(spec.cup_rings):
        r = spec.radius * px_per_m * rng.uniform(0.25, 0.80)
        a = rng.uniform(0.0, 2.0 * np.pi)
        cx, cy = center + r * np.cos(a), center + r * np.sin(a)
        ring_r = rng.uniform(0.031, 0.038) * px_per_m
        d = np.sqrt((cols - cx) ** 2 + (rows - cy) ** 2)
        arc = 0.45 + 0.55 * np.clip(np.sin(np.arctan2(rows - cy, cols - cx) * rng.integers(1, 3) + rng.uniform(0, 6.28)) + 0.5, 0.0, 1.0)
        ring = np.exp(-0.5 * ((d - ring_r) / (0.0022 * px_per_m)) ** 2) * arc
        inner = 0.25 * smoothstep(ring_r, ring_r * 0.6, d)
        albedo *= (1.0 - 0.20 * ring - 0.05 * inner)[..., None]
        rough += 0.16 * ring + 0.05 * inner
    for _ in range(5):
        r = spec.radius * px_per_m * rng.uniform(0.1, 0.9)
        a = rng.uniform(0.0, 2.0 * np.pi)
        cx, cy = center + r * np.cos(a), center + r * np.sin(a)
        size = rng.uniform(0.03, 0.09) * px_per_m
        d = np.sqrt((cols - cx) ** 2 + (rows - cy) ** 2) / size
        blob = smoothstep(1.0, 0.55, d + 0.25 * mid)
        albedo *= (1.0 - 0.13 * blob)[..., None]
        rough += 0.07 * blob

    # Grime settles toward the rim.
    albedo *= (1.0 - 0.10 * smoothstep(0.55, 1.0, dist) * (0.5 + 0.5 * low))[..., None]

    return WoodMaps(albedo=np.clip(albedo, 0.0, 1.0), height=height, roughness=np.clip(rough, 0.05, 1.0),
                    occlusion=np.clip(occlusion, 0.0, 1.0), plank_id=base.plank_id, seam=base.seam,
                    extra={"wear": wear, "scratch": scratch})


# ----------------------------------------------------------------------------------------------
# Wallpaper, rugs and cloth
# ----------------------------------------------------------------------------------------------

def _plain_maps(albedo: np.ndarray, height: np.ndarray, roughness: np.ndarray) -> WoodMaps:
    shape = albedo.shape[:2]
    return WoodMaps(albedo=np.clip(albedo, 0.0, 1.0), height=height, roughness=np.clip(roughness, 0.05, 1.0),
                    occlusion=np.ones(shape), plank_id=np.zeros(shape[0], np.int32), seam=np.zeros(shape))


def _unit_grid(size: int) -> Tuple[np.ndarray, np.ndarray]:
    """(u, v) of every texel centre in 0..1; v grows downwards with the image rows."""
    v, u = np.mgrid[0:size, 0:size]
    return (u + 0.5) / size, (v + 0.5) / size


@dataclass
class WallpaperSpec:
    size: int = 1024
    seed: int = 31
    motifs: int = 8                         # diamonds per tile in each direction (even, so the half-drop tiles)
    base: Color = (0.165, 0.325, 0.325)
    motif: Color = (0.47, 0.50, 0.37)
    normal_strength: float = 1.2


def wallpaper(spec: WallpaperSpec) -> WoodMaps:
    """Tiling wallpaper: a half-drop pattern of outlined diamonds on a plain ground, slightly embossed."""
    n = spec.size
    rng = np.random.default_rng(spec.seed)
    u, v = _unit_grid(n)
    cu, cv = u * spec.motifs, v * spec.motifs
    row = np.floor(cv)
    fu = (cu + 0.5 * (row % 2)) % 1.0 - 0.5
    fv = cv % 1.0 - 0.5
    d = np.abs(fu) / 0.34 + np.abs(fv) / 0.46
    outline = smoothstep(0.085, 0.035, np.abs(d - 0.80))
    inner = 0.55 * smoothstep(0.05, 0.02, np.abs(d - 0.50))
    dot = smoothstep(0.26, 0.17, d)
    mask = np.clip(outline + inner + dot, 0.0, 1.0)
    stripes = 0.5 + 0.5 * np.cos(2.0 * np.pi * u * spec.motifs * 8.0)
    fibre = spectral_noise(rng, n, n, 60.0, 400.0, 0.6)
    blotch = spectral_noise(rng, n, n, 1.0, 6.0, 1.5)
    albedo = color_field(spec.base, (n, n)) * (1.0 + 0.04 * fibre + 0.035 * blotch - 0.035 * stripes)[..., None]
    albedo = mix(albedo, color_field(spec.motif, (n, n)) * (1.0 + 0.04 * fibre)[..., None], (0.62 * mask)[..., None])
    return _plain_maps(albedo, 0.5 * mask + 0.07 * fibre, 0.88 - 0.16 * mask + 0.02 * fibre)


@dataclass
class RugSpec:
    size: int = 1024
    seed: int = 41
    red: Color = (0.47, 0.155, 0.13)
    cream: Color = (0.76, 0.68, 0.53)
    navy: Color = (0.125, 0.17, 0.27)
    mustard: Color = (0.70, 0.52, 0.21)
    normal_strength: float = 2.2


def _yarn(rng: np.random.Generator, size: int, pitch_px: float) -> np.ndarray:
    """Woven surface height 0..1: a grid of yarn bumps with some irregularity."""
    v, u = np.mgrid[0:size, 0:size].astype(np.float64)
    warp = spectral_noise(rng, size, size, 2.0, 12.0, 1.0) * 0.9
    bumps = np.sin(np.pi * (u + warp) / pitch_px) ** 2 * np.sin(np.pi * (v + warp) / pitch_px) ** 2
    return np.clip(0.75 * bumps + 0.25 + 0.08 * spectral_noise(rng, size, size, 40.0, 300.0, 0.5), 0.0, 1.0)


def rug_round(spec: RugSpec) -> WoodMaps:
    """Round woven rug that fills the image circle: medallion, diamond ring, toothed border."""
    n = spec.size
    rng = np.random.default_rng(spec.seed)
    u, v = _unit_grid(n)
    cx, cy = u - 0.5, v - 0.5
    r = np.sqrt(cx * cx + cy * cy) / 0.5
    theta = np.arctan2(cy, cx)
    edge = 1.5 / n * 2.0

    def band(r0: float, r1: float) -> np.ndarray:
        return smoothstep(r0 - edge, r0 + edge, r) * (1.0 - smoothstep(r1 - edge, r1 + edge, r))

    def paint(albedo: np.ndarray, color: Color, mask: np.ndarray) -> np.ndarray:
        return mix(albedo, color_field(color, (n, n)), np.clip(mask, 0.0, 1.0)[..., None])

    albedo = color_field(spec.red, (n, n))
    star = 1.0 - smoothstep(-edge, edge, r - 0.17 * (1.0 + 0.36 * np.cos(8.0 * theta)))
    albedo = paint(albedo, spec.cream, star)
    albedo = paint(albedo, spec.navy, band(0.0, 0.075))
    albedo = paint(albedo, spec.cream, band(0.305, 0.33))
    albedo = paint(albedo, spec.navy, band(0.33, 0.345))
    turn = (theta / (2.0 * np.pi) * 16.0) % 1.0 - 0.5
    dd = np.abs(turn) / 0.30 + np.abs(r - 0.535) / 0.105
    albedo = paint(albedo, spec.cream, 1.0 - smoothstep(0.94, 1.0, dd))
    albedo = paint(albedo, spec.navy, 1.0 - smoothstep(0.48, 0.54, dd))
    albedo = paint(albedo, spec.mustard, band(0.715, 0.755))
    albedo = paint(albedo, spec.cream, band(0.755, 0.90))
    tooth = np.abs((theta / (2.0 * np.pi) * 40.0) % 1.0 - 0.5) * 2.0
    albedo = paint(albedo, spec.red, band(0.755, 0.90) * smoothstep(-0.04, 0.04, tooth - (r - 0.765) / 0.125))
    albedo = paint(albedo, spec.navy, smoothstep(0.90 - edge, 0.90 + edge, r))
    albedo = paint(albedo, spec.mustard, band(0.955, 0.972))

    yarn = _yarn(rng, n, 4.0)
    shade_ = 0.86 + 0.14 * yarn + 0.05 * spectral_noise(rng, n, n, 2.0, 10.0, 1.2)
    return _plain_maps(albedo * shade_[..., None], yarn, np.full((n, n), 0.95))


def rug_runner(spec: RugSpec) -> WoodMaps:
    """Rectangular striped runner; the stripes cross the image columns (u = along the rug)."""
    n = spec.size
    rng = np.random.default_rng(spec.seed + 1)
    u, _v = _unit_grid(n)
    stripes = [(spec.navy, 0.05), (spec.cream, 0.035), (spec.red, 0.11), (spec.mustard, 0.025), (spec.cream, 0.07), (spec.navy, 0.03),
               (spec.red, 0.09), (spec.cream, 0.025), (spec.mustard, 0.065)]
    half: List[Tuple[Color, float]] = stripes + stripes[::-1]
    albedo = np.zeros((n, n, 3))
    position = 0.0
    for color, width in half:
        albedo = np.where(((u >= position) & (u < position + width))[..., None], np.asarray(color), albedo)
        position += width
    yarn = _yarn(rng, n, 4.0)
    shade_ = 0.86 + 0.14 * yarn + 0.05 * spectral_noise(rng, n, n, 2.0, 10.0, 1.2)
    return _plain_maps(albedo * shade_[..., None], yarn, np.full((n, n), 0.95))


def fabric(size: int = 512, seed: int = 53, threads: int = 56) -> WoodMaps:
    """Tiling cloth weave in near-white; the object colour multiplies it."""
    rng = np.random.default_rng(seed)
    u, v = _unit_grid(size)
    weave = 0.5 + 0.5 * np.sin(2.0 * np.pi * u * threads) * np.sin(2.0 * np.pi * v * threads)
    fuzz = spectral_noise(rng, size, size, 30.0, 200.0, 0.4)
    cloud = spectral_noise(rng, size, size, 1.0, 5.0, 1.5)
    value = 0.90 + 0.07 * weave + 0.02 * fuzz + 0.03 * cloud
    return _plain_maps(np.repeat(value[..., None], 3, axis=2), weave + 0.12 * fuzz, np.full((size, size), 0.93))


# ----------------------------------------------------------------------------------------------
# Output
# ----------------------------------------------------------------------------------------------

def save_maps(maps: WoodMaps, prefix: str, normal_strength: float, wrap: bool = True,
              size: Optional[int] = None) -> List[str]:
    """Write `<prefix>_albedo.png`, `_normal.png` and `_orm.png`; returns the paths."""
    normal = normal_from_height(maps.height, normal_strength, wrap)
    orm = np.stack([maps.occlusion, maps.roughness, np.zeros_like(maps.roughness)], axis=-1)
    paths = []
    for suffix, data in (("albedo", maps.albedo), ("normal", normal), ("orm", orm)):
        if size is not None and size != data.shape[0]:
            step = data.shape[0] // size
            data = data.reshape(size, step, size, step, -1).mean(axis=(1, 3))
        path = "%s_%s.png" % (prefix, suffix)
        write_png(path, to_u8(data))
        paths.append(path)
    return paths
