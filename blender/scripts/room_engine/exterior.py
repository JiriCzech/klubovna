"""The world outside the clubhouse, seen through the east window and the south door: a moonlit winter night.

Groups (one exported object each, none lightmapped, all hidden while baking):
    Exterior        snowy ground and hills, fence, woodshed, snowman, sled, trees, the cottage and the village
    ExteriorShadow  moon shadows on the snow (dark flat shapes just above the ground)
    ExteriorGlow    lit windows and lamps (bright, unlit: they bloom)
    ExteriorAdd     soft light on the snow (added on top: lamp and window light pools)

The game draws them unlit: `shade_exterior()` writes the moonlight and the sky's light into the vertex colours
(the albedo times the light of each face), once, after the groups are joined. Its own random numbers keep the
room's as they were.
"""

import math
import random
from typing import Any, Dict, List, Sequence, Tuple

import bmesh
from mathutils import Matrix, Vector

from . import layout as L
from . import meshkit as mk
from .meshkit import Kit, place

Color = Tuple[float, float, float]
IDENTITY = Matrix.Identity(4)

LIT, SHADOW, GLOW, ADD = "Exterior", "ExteriorShadow", "ExteriorGlow", "ExteriorAdd"
MAT, MAT_GLOW, MAT_ADD = "M_Exterior", "M_ExteriorGlow", "M_ExteriorAdd"

SNOW: Color = (0.86, 0.90, 0.97)
BARK: Color = (0.19, 0.15, 0.12)
BOARDS: Color = (0.33, 0.24, 0.17)
BOARDS_DARK: Color = (0.22, 0.16, 0.12)
PINE: Color = (0.07, 0.16, 0.11)
WALL_RED: Color = (0.46, 0.17, 0.12)
WALL_OCHRE: Color = (0.62, 0.48, 0.28)
WALL_WHITE: Color = (0.72, 0.70, 0.66)
STONE: Color = (0.40, 0.39, 0.38)
WINDOW_LIGHT: Color = (1.0, 0.66, 0.32)
LAMP_LIGHT: Color = (1.0, 0.78, 0.48)
# Windows of the other houses (the cottage, the village): warmer than the clubhouse's and far dimmer, so nothing
# outside the clubhouse pulls the eye. The share of the light by the window's state (the glow material's energy is 3.2).
HOUSE_WINDOW: Color = (1.0, 0.58, 0.26)
HOUSE_WINDOW_SHARE: Dict[str, float] = {"lit": 0.30, "curtain": 0.13}
# "bright": a window of the old, full brightness (the burning house of the finale).

# Light written into the vertex colours (linear): the sky from above, the moon from its direction.
SKY_LIGHT: Color = (0.15, 0.18, 0.30)
MOON_COLOR: Color = (0.70, 0.80, 1.0)
MOON_STRENGTH = 0.95


# ----------------------------------------------------------------------------------------------
# Ground
# ----------------------------------------------------------------------------------------------

def _smooth(e0: float, e1: float, x: float) -> float:
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def ground_height(x: float, y: float) -> float:
    """Height of the snow at (x, y): flat round the clubhouse, along the lane and round the cottage; low hills
    beyond, the village's hill to the south and a ring of mountains at the horizon."""
    e = L.EXTERIOR
    r = math.hypot(x, y)
    hills = 2.2 * math.sin(x * 0.045 + 1.3) * math.cos(y * 0.038 - 0.4) + 1.3 * math.sin(x * 0.11 - y * 0.07 + 2.0) + 0.6 * math.sin(y * 0.19 + x * 0.05)
    weight = _smooth(e["flat_radius"], 46.0, r) * _smooth(2.5, 10.0, abs(y - e["lane_y"]))
    cx, cy = e["cottage"]
    weight *= _smooth(7.0, 16.0, math.hypot(x - cx, y - cy))
    h = e["ground_z"] + weight * (hills + 2.4)
    vx, vy = e["village"]
    # The hill's tail must not reach the clubhouse: there the snow lies just under the floor.
    h += (e["village_hill"] * math.exp(-((x - vx) ** 2 + (y - vy) ** 2) / (2.0 * 26.0 ** 2)) * _smooth(4.0, 12.0, abs(y - e["lane_y"]))
          * _smooth(e["flat_radius"], 30.0, r))
    angle = math.atan2(y, x)
    ridge = 22.0 + 9.0 * math.sin(angle * 3.0 + 0.8) + 5.0 * math.sin(angle * 7.0 + 2.1) + 2.5 * math.sin(angle * 13.0)
    h += _smooth(95.0, 150.0, r) * ridge
    return h


def _check_flat_yard() -> None:
    """The snow round the clubhouse must stay below its floor (z = 0), or it shows through the floor boards."""
    e = L.EXTERIOR
    for i in range(72):
        for radius in (0.0, 2.0, 4.0, 6.0, 8.0, e["flat_radius"] * 0.9):
            a = 2.0 * math.pi * i / 72
            h = ground_height(radius * math.cos(a), radius * math.sin(a))
            if h > -0.01:
                raise ValueError("exterior: the snow rises to z=%.3f at radius %.1f m (must stay under the floor)" % (h, radius))


def _ground(kit: Kit, rng: random.Random) -> None:
    """A polar grid round the clubhouse with a small random tint per face (the snow is not one flat colour)."""
    rings = [3.0, 4.6, 6.4, 8.4, 10.6, 13.0, 15.8, 19.0, 23.0, 28.0, 34.0, 41.0, 49.0, 58.0, 69.0, 82.0, 97.0, 114.0, 135.0, L.EXTERIOR["ground_radius"]]
    segments = 96
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    grid = []
    for radius in rings:
        row = []
        for i in range(segments):
            a = 2.0 * math.pi * i / segments
            x, y = radius * math.cos(a), radius * math.sin(a)
            row.append(bm.verts.new((x, y, ground_height(x, y))))
        grid.append(row)
    centre = bm.verts.new((0.0, 0.0, L.EXTERIOR["ground_z"]))
    for i in range(segments):
        bm.faces.new((centre, grid[0][i], grid[0][(i + 1) % segments]))
    for a, b in zip(grid[:-1], grid[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            # Split each quad along the diagonal that follows the slope better (no folded quads on the hills).
            bm.faces.new((a[i], b[i], b[j]))
            bm.faces.new((a[i], b[j], a[j]))
    obj = kit.add(LIT, bm, IDENTITY, MAT, SNOW, smooth=False)
    data = obj.data.color_attributes[mk.COLOR_NAME].data
    for poly in obj.data.polygons:
        k = 1.0 + rng.uniform(-0.035, 0.035)
        color = mk.linear_color((SNOW[0] * k, SNOW[1] * k, SNOW[2] * k))
        for loop_index in poly.loop_indices:
            data[loop_index].color = color


def _flat(kit: Kit, group: str, outline: Sequence[Tuple[float, float]], lift: float, color: Color) -> None:
    """A flat polygon lying on the (flat) ground, `lift` above it."""
    if len(outline) < 3:
        return
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    verts = [bm.verts.new((x, y, ground_height(x, y) + lift)) for x, y in outline]
    face = bm.faces.new(verts)
    bm.normal_update()
    if face.normal.z < 0.0:
        bmesh.ops.reverse_faces(bm, faces=[face])
    kit.add(group, bm, IDENTITY, MAT if group != ADD else MAT_ADD, color, smooth=False)


def _strip(kit: Kit, group: str, points: Sequence[Tuple[float, float]], width: float, lift: float, color: Color) -> None:
    """A band of `width` along a polyline on the ground (paths, the lane, its ruts)."""
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    left, right = [], []
    for i, (x, y) in enumerate(points):
        a = points[max(i - 1, 0)]
        b = points[min(i + 1, len(points) - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        n = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / n * width * 0.5, dx / n * width * 0.5
        left.append(bm.verts.new((x + nx, y + ny, ground_height(x + nx, y + ny) + lift)))
        right.append(bm.verts.new((x - nx, y - ny, ground_height(x - nx, y - ny) + lift)))
    for i in range(len(points) - 1):
        bm.faces.new((right[i], right[i + 1], left[i + 1], left[i]))
    kit.add(group, bm, IDENTITY, MAT, color, smooth=False)


def _ellipse(cx: float, cy: float, rx: float, ry: float, angle: float, count: int = 8) -> List[Tuple[float, float]]:
    ca, sa = math.cos(angle), math.sin(angle)
    out = []
    for i in range(count):
        t = 2.0 * math.pi * i / count
        x, y = rx * math.cos(t), ry * math.sin(t)
        out.append((cx + x * ca - y * sa, cy + x * sa + y * ca))
    return out


# ----------------------------------------------------------------------------------------------
# Moon shadows
# ----------------------------------------------------------------------------------------------

def _moon() -> Vector:
    return Vector(L.MOON_LIGHT["direction"]).normalized()


def _project(p: Sequence[float]) -> Tuple[float, float]:
    """Where the moon's ray through `p` meets the (flat) ground."""
    d = _moon()
    z0 = L.EXTERIOR["ground_z"]
    t = (p[2] - z0) / -d.z
    return (p[0] + d.x * t, p[1] + d.y * t)


def _hull(points: Sequence[Tuple[float, float]]) -> List[Tuple[float, float]]:
    """2D convex hull (monotone chain), counter-clockwise."""
    pts = sorted(set((round(x, 5), round(y, 5)) for x, y in points))
    if len(pts) < 3:
        return pts

    def cross(o, a, b) -> float:
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower: List[Tuple[float, float]] = []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0.0:
            lower.pop()
        lower.append(p)
    upper: List[Tuple[float, float]] = []
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0.0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def _shadow_of(kit: Kit, points: Sequence[Sequence[float]], lift: float = 0.012) -> None:
    """The moon shadow of a convex shape given by `points` (its hull projected onto the snow)."""
    _flat(kit, SHADOW, _hull([_project(p) for p in points]), lift, SNOW)


def _shadow_line(kit: Kit, a: Sequence[float], b: Sequence[float], width: float, lift: float = 0.012) -> None:
    """The shadow of a thin straight thing (a branch, a rail) from `a` to `b`."""
    pa, pb = _project(a), _project(b)
    dx, dy = pb[0] - pa[0], pb[1] - pa[1]
    n = math.hypot(dx, dy)
    if n < 1e-4:
        _flat(kit, SHADOW, _ellipse(pa[0], pa[1], width, width, 0.0, 6), lift, SNOW)
        return
    nx, ny = -dy / n * width * 0.5, dx / n * width * 0.5
    _flat(kit, SHADOW, [(pa[0] + nx, pa[1] + ny), (pa[0] - nx, pa[1] - ny), (pb[0] - nx, pb[1] - ny), (pb[0] + nx, pb[1] + ny)], lift, SNOW)


def _box_points(cx: float, cy: float, z0: float, sx: float, sy: float, sz: float, angle: float = 0.0) -> List[Tuple[float, float, float]]:
    ca, sa = math.cos(angle), math.sin(angle)
    out = []
    for dx in (-sx * 0.5, sx * 0.5):
        for dy in (-sy * 0.5, sy * 0.5):
            for z in (z0, z0 + sz):
                out.append((cx + dx * ca - dy * sa, cy + dx * sa + dy * ca, z))
    return out


def _sphere_points(cx: float, cy: float, cz: float, r: float) -> List[Tuple[float, float, float]]:
    return [(cx + r * math.cos(a) * math.cos(b), cy + r * math.sin(a) * math.cos(b), cz + r * math.sin(b))
            for a in [2.0 * math.pi * i / 12 for i in range(12)] for b in (-1.2, -0.6, 0.0, 0.6, 1.2)]


# ----------------------------------------------------------------------------------------------
# Things in the garden
# ----------------------------------------------------------------------------------------------

def _icosphere(radius: float, subdivisions: int = 2) -> bmesh.types.BMesh:
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=radius)
    return bm


def _fence(kit: Kit, rng: random.Random) -> None:
    """Post-and-rail fence with snow on the posts and the top rails; a gate in line with the door."""
    e = L.EXTERIOR
    gx, gw = e["gate"]
    fx, fy = e["fence_x"], e["fence_y"]
    lines = [((fx, e["fence_north"]), (fx, fy)), ((fx, fy), (gx + gw * 0.5, fy)), ((gx - gw * 0.5, fy), (e["fence_west"], fy))]
    near = e["flat_radius"] + 2.0
    for (x0, y0), (x1, y1) in lines:
        length = math.hypot(x1 - x0, y1 - y0)
        spans = max(int(round(length / 2.2)), 1)
        angle = math.atan2(y1 - y0, x1 - x0)
        posts = [(x0 + (x1 - x0) * i / spans, y0 + (y1 - y0) * i / spans) for i in range(spans + 1)]
        for i, (px, py) in enumerate(posts):
            lean = rng.uniform(-2.5, 2.5)
            h = 1.10 + rng.uniform(-0.05, 0.05)
            z = ground_height(px, py)
            kit.add(LIT, mk.box(0.10, 0.10, h + 0.25, 0.01), place((px, py, z + (h - 0.25) * 0.5), rot_z_deg=math.degrees(angle), rot_y_deg=lean), MAT, BOARDS_DARK, smooth=False)
            kit.add(LIT, mk.box(0.13, 0.13, 0.05, 0.02), place((px, py, z + h + 0.02), rot_z_deg=math.degrees(angle)), MAT, SNOW, smooth=False)
            if math.hypot(px, py) < near:
                _shadow_line(kit, (px, py, z), (px, py, z + h), 0.10)
        for (ax, ay), (bx, by) in zip(posts[:-1], posts[1:]):
            mx, my = (ax + bx) * 0.5, (ay + by) * 0.5
            span = math.hypot(bx - ax, by - ay)
            z = ground_height(mx, my)
            for rail_z in (0.45, 0.95):
                kit.add(LIT, mk.box(span + 0.06, 0.05, 0.07, 0.008), place((mx, my, z + rail_z), rot_z_deg=math.degrees(angle) + rng.uniform(-1.0, 1.0)),
                        MAT, BOARDS, smooth=False)
                if math.hypot(mx, my) < near:
                    _shadow_line(kit, (ax, ay, z + rail_z), (bx, by, z + rail_z), 0.06)
            kit.add(LIT, mk.box(span, 0.07, 0.035, 0.012), place((mx, my, z + 0.95 + 0.05), rot_z_deg=math.degrees(angle)), MAT, SNOW, smooth=False)
    # The gate: two posts and a closed leaf of three boards with a brace.
    z = ground_height(gx, fy)
    for sx in (-1.0, 1.0):
        kit.add(LIT, mk.box(0.12, 0.12, 1.40, 0.01), place((gx + sx * gw * 0.5, fy, z + 0.45)), MAT, BOARDS_DARK, smooth=False)
        kit.add(LIT, mk.box(0.15, 0.15, 0.06, 0.02), place((gx + sx * gw * 0.5, fy, z + 1.18)), MAT, SNOW, smooth=False)
    for board_z in (0.30, 0.62, 0.94):
        kit.add(LIT, mk.box(gw - 0.16, 0.04, 0.11, 0.008), place((gx, fy, z + board_z)), MAT, BOARDS, smooth=False)
    kit.add(LIT, mk.box(math.hypot(gw - 0.2, 0.62), 0.035, 0.09, 0.008), place((gx, fy - 0.03, z + 0.62), rot_y_deg=-math.degrees(math.atan2(0.62, gw - 0.2))),
            MAT, BOARDS, smooth=False)


def _snowman(kit: Kit) -> None:
    """A snowman looking at the window: three balls, coal eyes and buttons, a carrot, stick arms and a scarf."""
    x, y = L.EXTERIOR["snowman"]
    z = ground_height(x, y)
    face = math.atan2(L.WINDOW["center_y"] - y, L.HALF_X - x)       # towards the window
    balls = [(0.42, 0.34), (0.31, 0.95), (0.21, 1.40)]
    for r, cz in balls:
        kit.add(LIT, _icosphere(r, 2), place((x, y, z + cz)), MAT, SNOW, smooth=False)
    fx, fy = math.cos(face), math.sin(face)
    head_r, head_z = balls[2]
    for side in (-1.0, 1.0):
        ex = x + fx * head_r * 0.88 - fy * side * 0.075
        ey = y + fy * head_r * 0.88 + fx * side * 0.075
        kit.add(LIT, _icosphere(0.022, 1), place((ex, ey, z + head_z + 0.06)), MAT, (0.03, 0.03, 0.03), smooth=False)
    nose = mk.cylinder(0.026, 0.17, 8, radius_top=0.003)
    kit.add(LIT, nose, place((x + fx * (head_r + 0.06), y + fy * (head_r + 0.06), z + head_z), rot_z_deg=math.degrees(face) - 90.0, rot_x_deg=-90.0),
            MAT, (0.95, 0.42, 0.10), smooth=False)
    for i in range(3):
        bz = balls[1][1] + 0.16 - 0.15 * i
        r = balls[1][0]
        reach = math.sqrt(max(r * r - (bz - balls[1][1]) ** 2, 0.0))
        kit.add(LIT, _icosphere(0.025, 1), place((x + fx * reach, y + fy * reach, z + bz)), MAT, (0.03, 0.03, 0.03), smooth=False)
    for side in (-1.0, 1.0):
        sx, sy = -fy * side, fx * side
        base = (x + sx * 0.26, y + sy * 0.26, z + 1.02)
        tip = (x + sx * 0.80, y + sy * 0.80, z + 1.32)
        kit.add(LIT, mk.tube([base, tip], 0.014, 5), IDENTITY, MAT, BARK, smooth=False)
        fork = (tip[0] - sx * 0.10 + fx * 0.06, tip[1] - sy * 0.10 + fy * 0.06, tip[2] + 0.13)
        kit.add(LIT, mk.tube([(tip[0] - sx * 0.14, tip[1] - sy * 0.14, tip[2] - 0.05), fork], 0.009, 5), IDENTITY, MAT, BARK, smooth=False)
        _shadow_line(kit, base, tip, 0.03)
    scarf = [(x + 0.235 * math.cos(2.0 * math.pi * k / 12.0), y + 0.235 * math.sin(2.0 * math.pi * k / 12.0), z + 1.21) for k in range(12)]
    kit.add(LIT, mk.tube(scarf, 0.045, 6, closed=True), IDENTITY, MAT, (0.70, 0.10, 0.10), smooth=False)
    end = (x + fx * 0.20 - fy * 0.10, y + fy * 0.20 + fx * 0.10)
    kit.add(LIT, mk.tube([(end[0], end[1], z + 1.20), (end[0] + fx * 0.07, end[1] + fy * 0.07, z + 0.90)], 0.035, 5), IDENTITY, MAT, (0.70, 0.10, 0.10),
            smooth=False)
    points = []
    for r, cz in balls:
        points += _sphere_points(x, y, z + cz, r)
    _shadow_of(kit, points)


def _pack_firewood_rank(rng: random.Random, y_min: float, y_max: float, z_base: float, z_cap_fn,
                        eps: float = 0.005) -> List[Tuple[float, float, float]]:
    """Packs horizontal circular firewood cross-sections in (y, z) with zero clipping via 2D gravity saddles."""
    logs: List[Tuple[float, float, float]] = []
    # Bottom row across [y_min, y_max], then centred so both sides meet the shed walls evenly.
    cursor = y_min
    bottom: List[Tuple[float, float, float]] = []
    while True:
        r = rng.uniform(0.068, 0.090)
        ly = cursor + r
        if ly + r > y_max - 1e-6:
            break
        bottom.append((ly, z_base + r, r))
        cursor = ly + r + rng.uniform(0.006, 0.018)
    if bottom:
        slack = (y_max - (bottom[-1][0] + bottom[-1][2])) * 0.5
        for ly, lz, r in bottom:
            logs.append((ly + slack, lz, r))

    def _valid(ly: float, lz: float, r: float) -> bool:
        if ly - r < y_min - 1e-6 or ly + r > y_max + 1e-6:
            return False
        if lz - r < z_base - 1e-6 or lz + r > z_cap_fn(ly) + 1e-6:
            return False
        for yk, zk, rk in logs:
            if math.hypot(ly - yk, lz - zk) < r + rk + eps - 1e-5:
                return False
        return True

    # Upper rows: place each log into the lowest valid saddle between two logs or a side wall + log.
    for _ in range(220):
        placed = False
        for r in (rng.uniform(0.064, 0.088), 0.062):
            best = None
            candidates: List[Tuple[float, float]] = []
            n = len(logs)
            for i in range(n):
                yi, zi, ri = logs[i]
                ra = ri + r + eps
                for j in range(i + 1, n):
                    yj, zj, rj = logs[j]
                    if abs(yi - yj) > ri + rj + 2.0 * r + 2.0 * eps + 0.02:
                        continue
                    rb = rj + r + eps
                    d_ij = math.hypot(yj - yi, zj - zi)
                    if d_ij < 1e-6 or d_ij >= ra + rb - 1e-6 or d_ij <= abs(ra - rb) + 1e-6:
                        continue
                    a = (ra * ra - rb * rb + d_ij * d_ij) / (2.0 * d_ij)
                    h_sq = ra * ra - a * a
                    if h_sq <= 0.0:
                        continue
                    h = math.sqrt(h_sq)
                    uy, uz = (yj - yi) / d_ij, (zj - zi) / d_ij
                    my, mz = yi + a * uy, zi + a * uz
                    for sign in (-1.0, 1.0):
                        py = my - sign * h * uz
                        pz = mz + sign * h * uy
                        if pz > max(zi, zj) - 0.03 and min(yi, yj) + 0.01 < py < max(yi, yj) - 0.01:
                            candidates.append((py, pz))
                for wall_y in (y_min + r, y_max - r):
                    dy = abs(wall_y - yi)
                    if dy < ra - 1e-6:
                        lz = zi + math.sqrt(ra * ra - dy * dy)
                        if lz > zi + 0.02:
                            candidates.append((wall_y, lz))
            for ly, lz in candidates:
                if _valid(ly, lz, r):
                    if best is None or lz < best[1] - 1e-4:
                        best = (ly, lz, r)
            if best is not None:
                logs.append(best)
                placed = True
                break
        if not placed:
            break
    return logs


def _add_firewood_log(kit: Kit, lx: float, ly: float, lz: float, radius: float, length: float, segs: int,
                      spin_rad: float, bark_col: Color, cut_col: Color) -> None:
    """Adds one horizontal firewood log along X with bark sides and freshly cut ends."""
    spin = Matrix.Rotation(spin_rad, 4, "Z")
    xform = place((lx, ly, lz), rot_y_deg=90.0) @ spin
    kit.add(LIT, mk.cylinder(radius, length, segs), xform, MAT, bark_col, smooth=False)
    # Thin cut-wood end discs at -X (open front) and +X (back) so grain ends contrast with bark.
    for end_sign in (-1.0, 1.0):
        cap_xform = xform @ place((0.0, 0.0, end_sign * (length * 0.5 + 0.002)))
        kit.add(LIT, mk.cylinder(radius * 0.86, 0.008, segs), cap_xform, MAT, cut_col, smooth=False)


def _woodshed(kit: Kit, rng: random.Random) -> None:
    """A small woodshed open towards the clubhouse: board walls, a sloping roof with snow, stacked logs, a chopping block."""
    x, y = L.EXTERIOR["woodshed"]
    z = ground_height(x, y)
    w, d = 1.7, 2.6           # depth along x (away from the house), width along y
    front_h, back_h = 2.15, 1.75
    for side in (-1.0, 1.0):
        for i in range(9):
            t = (i + 0.5) / 9.0
            h = front_h + (back_h - front_h) * t
            kit.add(LIT, mk.box(w / 9.0 - 0.01, 0.03, h, 0.004), place((x - w * 0.5 + w * t, y + side * d * 0.5, z + h * 0.5)), MAT,
                    BOARDS if i % 2 else BOARDS_DARK, smooth=False)
    for i in range(12):
        t = (i + 0.5) / 12.0
        kit.add(LIT, mk.box(0.03, d / 12.0 - 0.01, back_h, 0.004), place((x + w * 0.5, y - d * 0.5 + d * t, z + back_h * 0.5)), MAT,
                BOARDS if i % 3 else BOARDS_DARK, smooth=False)
    slope = math.degrees(math.atan2(front_h - back_h, w))
    roof_len = math.hypot(w, front_h - back_h) + 0.35
    kit.add(LIT, mk.box(roof_len, d + 0.35, 0.06, 0.01), place((x, y, z + (front_h + back_h) * 0.5 + 0.05), rot_y_deg=slope), MAT, BOARDS_DARK, smooth=False)
    kit.add(LIT, mk.box(roof_len - 0.05, d + 0.30, 0.13, 0.05), place((x, y, z + (front_h + back_h) * 0.5 + 0.14), rot_y_deg=slope), MAT, SNOW, smooth=False)
    # Preserve downstream rng state for _drifts, _cottage, _village and _forest (old 7x9 loop drew 63 times).
    for _ in range(63):
        rng.uniform(0.0, 50.0)
    shed_rng = random.Random(4711)
    # Two wooden floor skids per rank lift the bottom firewood cleanly off the snow.
    x_back, x_front = x + 0.48, x - 0.15
    skid_h = 0.055
    for sx in (x_back - 0.16, x_back + 0.16, x_front - 0.16, x_front + 0.16):
        kit.add(LIT, mk.box(0.07, d - 0.14, skid_h, 0.004), place((sx, y, z + skid_h * 0.5)), MAT, BOARDS_DARK, smooth=False)
    y_min = y - d * 0.5 + 0.045
    y_max = y + d * 0.5 - 0.045
    z_base = z + skid_h
    back_rank = _pack_firewood_rank(shed_rng, y_min, y_max, z_base, lambda _ly: z + 1.46)
    front_rank = _pack_firewood_rank(shed_rng, y_min, y_max, z_base,
                                     lambda ly: z + 0.96 + 0.44 * _smooth(0.15, 0.85, (ly - y_min) / (y_max - y_min)))
    bark_cols = ((0.30, 0.21, 0.14), (0.24, 0.17, 0.11), (0.36, 0.25, 0.16))
    cut_cols = ((0.68, 0.52, 0.34), (0.60, 0.45, 0.28), (0.74, 0.58, 0.39))
    rank_x_bounds: List[Tuple[float, float]] = []
    for rank_cx, logs, x_jit in ((x_back, back_rank, (-0.02, 0.02)), (x_front, front_rank, (-0.03, 0.025))):
        for i, a in enumerate(logs):
            for b in logs[i + 1:]:
                if math.hypot(a[0] - b[0], a[1] - b[1]) < a[2] + b[2] + 0.002:
                    raise ValueError("woodshed: clipping logs in rank")
        min_x, max_x = 999.0, -999.0
        for ly, lz, r in logs:
            if not (y - d * 0.5 + 0.03 <= ly - r and ly + r <= y + d * 0.5 - 0.03):
                raise ValueError("woodshed: log exceeds side walls")
            if not (z + 0.05 <= lz - r and lz + r <= z + back_h - 0.10):
                raise ValueError("woodshed: log exceeds vertical shed bounds")
            length = shed_rng.uniform(0.50, 0.56)
            lx = rank_cx + shed_rng.uniform(x_jit[0], x_jit[1])
            min_x = min(min_x, lx - length * 0.5 - 0.006)
            max_x = max(max_x, lx + length * 0.5 + 0.006)
            if not (x - w * 0.5 + 0.05 <= min_x and max_x <= x + w * 0.5 - 0.03):
                raise ValueError("woodshed: log protrudes outside shed X bounds")
            segs = 7 if shed_rng.random() < 0.5 else 8
            spin_rad = shed_rng.uniform(0.0, math.tau)
            _add_firewood_log(kit, lx, ly, lz, r, length, segs, spin_rad,
                              shed_rng.choice(bark_cols), shed_rng.choice(cut_cols))
        rank_x_bounds.append((min_x, max_x))
    if rank_x_bounds[1][1] >= rank_x_bounds[0][0] - 0.005:
        raise ValueError("woodshed: front rank clips back rank")
    if len(back_rank) + len(front_rank) < 70:
        raise ValueError("woodshed: expected >= 70 logs, got %d" % (len(back_rank) + len(front_rank)))
    # Chopping block with a sculpted wood-splitting axe embedded in its cut top, in front of the shed.
    bx, by = x - w * 0.5 - 0.9, y - 0.4
    bz = ground_height(bx, by)
    stump_h = 0.44
    # Bark-covered stump + pale split heartwood top face + off-center snow drift resting on the far rim.
    kit.add(LIT, mk.cylinder(0.25, stump_h, 11, bevel=0.012, radius_top=0.235), place((bx, by, bz + stump_h * 0.5)), MAT, (0.26, 0.19, 0.13), smooth=False)
    kit.add(LIT, mk.cylinder(0.215, 0.010, 11), place((bx, by, bz + stump_h + 0.002)), MAT, (0.64, 0.48, 0.31), smooth=False)
    for ox, oy, sx, sy, sz in ((0.09, 0.10, 0.12, 0.10, 0.032), (0.14, 0.01, 0.08, 0.09, 0.025)):
        cap = _icosphere(1.0, 1)
        bmesh.ops.scale(cap, vec=Vector((sx, sy, sz)), verts=cap.verts)
        kit.add(LIT, cap, place((bx + ox, by + oy, bz + stump_h + 0.008)), MAT, SNOW, smooth=False)
    # Sculpted outdoor axe: curved ash handle (+X toward head), forged wedge steel head (+Z toward cutting edge),
    # bitten ~3 cm into the chopping block with handle rising cleanly at 34 deg toward the yard.
    axe_len = 0.66
    half_len = axe_len * 0.5
    head_at = 0.275
    edge_z = 0.132
    bite = 0.030
    axe_rot = Matrix.Rotation(math.radians(145.0), 4, "Z") @ Matrix.Rotation(math.radians(180.0 - 34.0), 4, "Y")
    edge_tip = axe_rot @ Vector((head_at, 0.0, edge_z))
    axe_origin = Vector((bx - 0.02, by - 0.02, bz + stump_h - bite)) - edge_tip
    axe_frame = Matrix.Translation(axe_origin) @ axe_rot
    handle_pts = [(-half_len, 0.0, -0.014), (-half_len * 0.45, 0.0, 0.004), (0.05, 0.0, 0.008), (half_len, 0.0, -0.004)]
    kit.add(LIT, mk.tube(handle_pts, 0.018, 8), axe_frame, MAT, (0.62, 0.45, 0.27), smooth=False)
    # Flared handle grip knob at the butt end.
    kit.add(LIT, mk.box(0.045, 0.036, 0.048, 0.010), axe_frame @ place((-half_len + 0.018, 0.0, -0.016)), MAT, (0.56, 0.40, 0.23), smooth=False)
    # Forged dark steel axe head (poll + cheek taper + flared bit).
    s = 1.25
    head_outline = [(-0.034 * s, -0.040 * s), (-0.042 * s, 0.026 * s), (-0.058 * s, 0.106 * s),
                    (0.038 * s, 0.106 * s), (0.028 * s, 0.026 * s), (0.022 * s, -0.040 * s)]
    head_bm = mk.prism(head_outline, 0.032, bevel=0.003)
    bmesh.ops.rotate(head_bm, verts=head_bm.verts, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(math.radians(-90.0), 3, "Z"))
    kit.add(LIT, head_bm, axe_frame @ place((head_at, 0.0, 0.0)), MAT, (0.27, 0.28, 0.31), smooth=False)
    # Sharpened bright steel cutting bevel along the bit.
    bit_outline = [(-0.055 * s, 0.084 * s), (-0.059 * s, 0.109 * s), (0.039 * s, 0.109 * s), (0.035 * s, 0.084 * s)]
    bit_bm = mk.prism(bit_outline, 0.016, bevel=0.002)
    bmesh.ops.rotate(bit_bm, verts=bit_bm.verts, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(math.radians(-90.0), 3, "Z"))
    kit.add(LIT, bit_bm, axe_frame @ place((head_at, 0.0, 0.0)), MAT, (0.58, 0.60, 0.64), smooth=False)
    # Two freshly split pieces resting in the snow next to the chopping block.
    for lx, ly, yaw in ((bx - 0.34, by - 0.18, 22.0), (bx - 0.26, by + 0.24, -48.0)):
        kit.add(LIT, mk.cylinder(0.062, 0.34, 6), place((lx, ly, ground_height(lx, ly) + 0.052), rot_y_deg=90.0, rot_z_deg=yaw), MAT, (0.64, 0.48, 0.30), smooth=False)
    _shadow_of(kit, _box_points(x, y, z, w, d, front_h))
    _shadow_of(kit, _box_points(bx, by, bz, 0.48, 0.48, 0.46))


def _sled(kit: Kit) -> None:
    x, y = L.EXTERIOR["sled"]
    z = ground_height(x, y)
    turn = 28.0
    frame = place((x, y, z), rot_z_deg=turn)
    for sx in (-1.0, 1.0):
        runner = [(-0.50, sx * 0.17, 0.02), (0.40, sx * 0.17, 0.02), (0.52, sx * 0.17, 0.12), (0.46, sx * 0.17, 0.20)]
        kit.add(LIT, mk.tube(runner, 0.012, 5), frame, MAT, (0.62, 0.12, 0.10), smooth=False)
        for px in (-0.35, 0.0, 0.32):
            kit.add(LIT, mk.box(0.03, 0.03, 0.16, 0.004), frame @ place((px, sx * 0.17, 0.10)), MAT, BOARDS, smooth=False)
    for i in range(5):
        kit.add(LIT, mk.box(0.12, 0.42, 0.025, 0.004), frame @ place((-0.40 + 0.19 * i, 0.0, 0.19)), MAT, (0.58, 0.40, 0.24), smooth=False)
    kit.add(LIT, mk.box(0.80, 0.36, 0.03, 0.012), frame @ place((-0.02, 0.0, 0.215)), MAT, SNOW, smooth=False)
    pts = [frame @ Vector(p) for p in _box_points(0.0, 0.0, 0.0, 1.05, 0.40, 0.23)]
    _shadow_of(kit, pts)


def _lamp_post(kit: Kit) -> None:
    """A street lamp by the gate: an iron post, a lantern with glowing panes and a pool of warm light on the snow."""
    e = L.EXTERIOR
    x, y = e["lamp_post"]
    h = e["lamp_post_height"]
    z = ground_height(x, y)
    iron = (0.06, 0.06, 0.07)
    kit.add(LIT, mk.cylinder(0.09, 0.30, 8), place((x, y, z + 0.15)), MAT, iron, smooth=False)
    kit.add(LIT, mk.tube([(x, y, z + 0.2), (x, y, z + h - 0.35)], 0.045, 7), IDENTITY, MAT, iron, smooth=False)
    kit.add(LIT, mk.cylinder(0.13, 0.05, 8, radius_top=0.09), place((x, y, z + h - 0.33)), MAT, iron, smooth=False)
    kit.add(GLOW, mk.cylinder(0.12, 0.30, 6, radius_top=0.15), place((x, y, z + h - 0.15)), MAT_GLOW, LAMP_LIGHT, smooth=False)
    kit.add(LIT, mk.cylinder(0.19, 0.10, 6, radius_top=0.02), place((x, y, z + h + 0.05)), MAT, iron, smooth=False)
    kit.add(LIT, mk.cylinder(0.15, 0.05, 6, radius_top=0.02), place((x, y, z + h + 0.115)), MAT, SNOW, smooth=False)
    _light_pool(kit, x, y, 4.2, LAMP_LIGHT, 0.55)
    _shadow_line(kit, (x, y, z), (x, y, z + h), 0.09)


def _meter_box(kit: Kit) -> None:
    """The electricity meter box on its concrete foot, in the fence line just east of the gate and under the gate lamp:
    grey plastic, its door (the meter's little window, a lock, a yellow warning sign) towards the lane, snow on the lid.
    From the table it is in line with the front window, the lamp and the village on the hill. No random numbers."""
    e = L.EXTERIOR
    x, y = e["meter_box"]
    z = ground_height(x, y)
    w, d = 0.46, 0.30
    grey = (0.52, 0.53, 0.51)
    door_grey = (0.60, 0.61, 0.58)
    dark = (0.05, 0.05, 0.06)
    face = y - d * 0.5          # the door's side, towards the lane (-y)
    kit.add(LIT, mk.box(w + 0.08, d + 0.08, 0.26, 0.015), place((x, y, z + 0.08)), MAT, STONE, smooth=False)
    kit.add(LIT, mk.box(w, d, 1.02, 0.02), place((x, y, z + 0.21 + 0.51)), MAT, grey, smooth=False)
    top = z + 0.21 + 1.02
    kit.add(LIT, mk.box(w + 0.05, d + 0.05, 0.04, 0.012), place((x, y, top + 0.02)), MAT, (0.42, 0.43, 0.42), smooth=False)
    kit.add(LIT, mk.box(w + 0.01, d + 0.01, 0.07, 0.03), place((x, y, top + 0.075)), MAT, SNOW, smooth=False)
    # The door: a raised panel, the meter's window, a lock and the warning sign (a black triangle with a yellow one on it
    # and a black bolt).
    door_z = z + 0.21 + 0.52
    kit.add(LIT, mk.box(w - 0.06, 0.016, 0.90, 0.006), place((x, face - 0.008, door_z)), MAT, door_grey, smooth=False)
    kit.add(LIT, mk.box(0.15, 0.010, 0.10, 0.003), place((x, face - 0.019, door_z + 0.25)), MAT, dark, smooth=False)
    kit.add(LIT, mk.box(0.11, 0.006, 0.05, 0.002), place((x, face - 0.024, door_z + 0.25)), MAT, (0.16, 0.18, 0.17), smooth=False)
    kit.add(LIT, mk.cylinder(0.014, 0.012, 8), place((x + w * 0.5 - 0.08, face - 0.020, door_z + 0.02), rot_x_deg=90.0), MAT, dark, smooth=False)
    for size, color, out in ((0.15, dark, 0.017), (0.125, (0.95, 0.74, 0.06), 0.019)):
        h = size * math.sqrt(3.0) * 0.5
        triangle = mk.prism([(-size * 0.5, 0.0), (size * 0.5, 0.0), (0.0, h)], 0.003)
        kit.add(LIT, triangle, place((x, face - out, door_z - 0.20 - h * 0.35), rot_z_deg=90.0), MAT, color, smooth=False)
    for i, (bx, bz) in enumerate(((0.008, 0.018), (-0.006, -0.002), (0.004, -0.022))):
        kit.add(LIT, mk.box(0.010, 0.004, 0.026, 0.0), place((x + bx, face - 0.022, door_z - 0.20 + bz), rot_y_deg=28.0 if i != 1 else -28.0),
                MAT, dark, smooth=False)
    # A conduit from the box's back down into the ground.
    kit.add(LIT, mk.tube([(x + 0.12, y + d * 0.5 + 0.03, z + 0.45), (x + 0.12, y + d * 0.5 + 0.03, z - 0.05)], 0.022, 7), IDENTITY, MAT,
            (0.18, 0.18, 0.19), smooth=False)
    _shadow_of(kit, _box_points(x, y, z, w + 0.05, d + 0.05, 1.33))


def _dim(color: Color, share: float) -> Color:
    """`color` at `share` of its light (colours here are sRGB, the light is linear)."""
    k = share ** (1.0 / 2.2)
    return (color[0] * k, color[1] * k, color[2] * k)


def _light_pool(kit: Kit, x: float, y: float, radius: float, color: Color, strength: float, squash: float = 1.0, angle: float = 0.0,
                group: str = ADD) -> None:
    """Soft light on the snow: a disc whose colour falls from `color * strength` in the middle to black (added).
    `group` lets the arena keep the clubhouse's own pools apart, so the game can switch them with their lights."""
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    segments, rings = 20, 5
    centre = bm.verts.new((x, y, ground_height(x, y) + 0.02))
    ca, sa = math.cos(angle), math.sin(angle)
    grid = []
    for k in range(1, rings + 1):
        rr = radius * k / rings
        row = []
        for i in range(segments):
            a = 2.0 * math.pi * i / segments
            px, py = rr * math.cos(a), rr * math.sin(a) * squash
            gx, gy = x + px * ca - py * sa, y + px * sa + py * ca
            row.append(bm.verts.new((gx, gy, ground_height(gx, gy) + 0.02)))
        grid.append(row)
    for i in range(segments):
        bm.faces.new((centre, grid[0][i], grid[0][(i + 1) % segments]))
    for a, b in zip(grid[:-1], grid[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((a[i], b[i], b[j], a[j]))
    obj = kit.add(group, bm, IDENTITY, MAT_ADD, color, smooth=False)
    mesh = obj.data
    data = mesh.color_attributes[mk.COLOR_NAME].data
    base = mk.linear_color(color)
    for loop in mesh.loops:
        co = mesh.vertices[loop.vertex_index].co
        dx, dy = co.x - x, co.y - y
        rx, ry = dx * ca + dy * sa, (-dx * sa + dy * ca) / squash
        t = min(math.hypot(rx, ry) / radius, 1.0)
        fall = strength * (1.0 - t) ** 2.2
        data[loop.index].color = (base[0] * fall, base[1] * fall, base[2] * fall, 1.0)


# ----------------------------------------------------------------------------------------------
# Trees
# ----------------------------------------------------------------------------------------------

def _pine(kit: Kit, rng: random.Random, x: float, y: float, height: float) -> None:
    """A snow-laden pine: a trunk and three tiers of cones, the upper part of each tier white."""
    z = ground_height(x, y) - 0.2
    kit.add(LIT, mk.cylinder(0.05 * height ** 0.6, height * 0.25, 5), place((x, y, z + height * 0.125)), MAT, BARK, smooth=False)
    tiers = 3
    for i in range(tiers):
        base = height * (0.16 + 0.25 * i)
        top = height * (0.55 + 0.22 * i) if i < tiers - 1 else height
        radius = height * (0.30 - 0.07 * i) * rng.uniform(0.9, 1.1)
        sides = 7
        turn = rng.uniform(0.0, 60.0)
        kit.add(LIT, mk.lathe([(radius, 0.0), (0.0, top - base)], sides, cap_start=True), place((x, y, z + base), rot_z_deg=turn), MAT, PINE, smooth=False)
        cap = 0.45
        kit.add(LIT, mk.lathe([(radius * (1.0 - cap) + 0.02, 0.0), (0.0, (top - base) * (1.0 - cap) + 0.05)], sides),
                place((x, y, z + base + (top - base) * cap - 0.01), rot_z_deg=turn), MAT, SNOW, smooth=False)


def _bare_tree(kit: Kit, rng: random.Random, x: float, y: float, height: float, shadows: bool) -> None:
    """A leafless tree: a trunk splitting into branches, a little snow on the thick ones."""
    z = ground_height(x, y)
    segments: List[Tuple[Vector, Vector, float]] = []

    def grow(start: Vector, direction: Vector, length: float, radius: float, depth: int) -> None:
        end = start + direction * length
        segments.append((start, end, radius))
        if depth == 0:
            return
        count = 2 if depth > 1 else rng.choice((2, 3))
        for k in range(count):
            spin = rng.uniform(0.0, 2.0 * math.pi) + k * 2.0 * math.pi / count
            tilt = math.radians(rng.uniform(24.0, 44.0))
            axis = direction.orthogonal().normalized()
            new = Matrix.Rotation(spin, 3, direction) @ (Matrix.Rotation(tilt, 3, axis) @ direction)
            new = (new + Vector((0.0, 0.0, 0.25))).normalized()
            grow(end, new, length * rng.uniform(0.62, 0.74), radius * 0.62, depth - 1)

    grow(Vector((x, y, z - 0.1)), Vector((rng.uniform(-0.05, 0.05), rng.uniform(-0.05, 0.05), 1.0)).normalized(), height * 0.38, height * 0.024, 4)
    for start, end, radius in segments:
        kit.add(LIT, mk.tube([start[:], end[:]], radius, 5), IDENTITY, MAT, BARK, smooth=False)
        if radius > 0.03 and (end - start).normalized().z < 0.85:
            kit.add(LIT, mk.tube([(start + Vector((0.0, 0.0, radius * 0.9)))[:], (end + Vector((0.0, 0.0, radius * 0.9)))[:]], radius * 0.55, 4), IDENTITY,
                    MAT, SNOW, smooth=False)
        if shadows:
            _shadow_line(kit, start[:], end[:], radius * 2.0)


def _forest(kit: Kit, rng: random.Random) -> None:
    """Pines on the hills round the clearing, never in the field between the window and the cottage or in front of the
    village; a few bare trees close by."""
    e = L.EXTERIOR
    cx, cy = e["cottage"]
    vx, vy = e["village"]
    placed = 0
    tries = 0
    while placed < 300 and tries < 6000:
        tries += 1
        r = rng.uniform(26.0, 128.0)
        a = rng.uniform(0.0, 2.0 * math.pi)
        x, y = r * math.cos(a), r * math.sin(a)
        if abs(y - e["lane_y"]) < 7.0:
            continue
        if math.hypot(x - cx, y - cy) < 13.0:
            continue
        if -0.15 < a < 0.75 and r < 52.0:                       # the field in front of the window
            continue
        if -40.0 < x < 30.0 and -112.0 < y < -20.0:             # the field and the village south of the door
            continue
        if math.hypot(x - vx, y - vy) < 34.0:
            continue
        _pine(kit, rng, x, y, rng.uniform(6.0, 13.5) * (1.0 + 0.3 * _smooth(80.0, 128.0, r)))
        placed += 1
    # A pine row behind the cottage and on both sides of the village's hill (they frame the views).
    for i in range(9):
        _pine(kit, rng, cx + 14.0 + rng.uniform(-2.0, 3.0), cy - 14.0 + 3.6 * i, rng.uniform(8.0, 12.0))
    for side in (-1.0, 1.0):
        for i in range(7):
            _pine(kit, rng, vx + side * (36.0 + rng.uniform(0.0, 9.0)), vy + 18.0 - 5.0 * i, rng.uniform(7.0, 11.0))
    _bare_tree(kit, rng, 10.6, 8.4, 6.2, True)
    _bare_tree(kit, rng, 4.6, -19.6, 7.0, False)
    _bare_tree(kit, rng, -6.4, -8.4, 6.6, True)
    _bare_tree(kit, rng, 12.5, -3.0, 5.4, False)


# ----------------------------------------------------------------------------------------------
# Houses
# ----------------------------------------------------------------------------------------------

def _house(kit: Kit, rng: random.Random, x: float, y: float, w: float, d: float, wall_h: float, facing: float, wall: Color,
           windows: int, chimney: bool, lit_share: float = 0.8, states: Sequence[str] = ()) -> Tuple[float, float, float]:
    """A house with a gable roof under snow; `facing` turns its front (local -y) towards the viewer. A few small lit
    windows on the front, dim and warm so they do not pull the eye from the clubhouse: "lit" (a lamp behind the
    glass), "curtain" (light through a drawn curtain, fainter) or "dark". `states` names each window; without it a
    window is lit with the chance `lit_share` and every other lit one is curtained. One random number is drawn per
    window either way, so the numbers that follow stay the same. Returns the chimney's top (or the ridge's middle)."""
    z = min(ground_height(x + dx, y + dy) for dx in (-w * 0.5, w * 0.5) for dy in (-d * 0.5, d * 0.5)) - 0.3
    frame = place((x, y, z), rot_z_deg=facing)
    kit.add(LIT, mk.box(w, d, wall_h + 0.3, 0.02), frame @ place((0.0, 0.0, (wall_h + 0.3) * 0.5)), MAT, wall, smooth=False)
    roof_h = d * 0.42
    gable = mk.prism([(-d * 0.5, 0.0), (d * 0.5, 0.0), (0.0, roof_h)], w)       # the ridge runs along the house's width (x)
    kit.add(LIT, gable, frame @ place((0.0, 0.0, wall_h + 0.3)), MAT, wall, smooth=False)
    slope = math.atan2(roof_h, d * 0.5)
    slab = math.hypot(d * 0.5, roof_h) + 0.35
    for side in (-1.0, 1.0):
        mid_y = side * d * 0.25
        kit.add(LIT, mk.box(w + 0.5, slab, 0.18, 0.06),
                frame @ place((0.0, mid_y + side * 0.06, wall_h + 0.3 + roof_h * 0.5 + 0.08), rot_x_deg=-side * math.degrees(slope)), MAT, SNOW, smooth=False)
    top = frame @ Vector((0.0, 0.0, wall_h + 0.3 + roof_h))
    if chimney:
        cx = w * 0.28
        kit.add(LIT, mk.box(0.55, 0.55, roof_h + 0.9, 0.02), frame @ place((cx, d * 0.12, wall_h + 0.3 + (roof_h + 0.9) * 0.5)), MAT, STONE, smooth=False)
        kit.add(LIT, mk.box(0.62, 0.62, 0.10, 0.03), frame @ place((cx, d * 0.12, wall_h + 0.3 + roof_h + 0.95)), MAT, SNOW, smooth=False)
        top = frame @ Vector((cx, d * 0.12, wall_h + 0.3 + roof_h + 1.0))
    for i in range(windows):
        wx = -w * 0.5 + w * (i + 0.5) / windows
        drawn = rng.random() < lit_share
        if states:
            state = states[i]
        else:
            state = ("curtain" if i % 2 else "lit") if drawn else "dark"
        lit = state != "dark"
        if state == "bright":
            color = WINDOW_LIGHT
        else:
            color = _dim(HOUSE_WINDOW, HOUSE_WINDOW_SHARE[state]) if lit else (0.05, 0.06, 0.09)
        glass = mk.box(0.60, 0.04, 0.78, 0.0)
        kit.add(GLOW if lit else LIT, glass, frame @ place((wx, -d * 0.5 - 0.01, wall_h * 0.55 + 0.3)), MAT_GLOW if lit else MAT, color, smooth=False)
        for sx in (-1.0, 1.0):
            kit.add(LIT, mk.box(0.06, 0.05, 0.88, 0.0), frame @ place((wx + sx * 0.325, -d * 0.5 - 0.02, wall_h * 0.55 + 0.3)), MAT, WALL_WHITE, smooth=False)
        kit.add(LIT, mk.box(0.70, 0.08, 0.06, 0.0), frame @ place((wx, -d * 0.5 - 0.04, wall_h * 0.55 + 0.3 - 0.42)), MAT, SNOW, smooth=False)
        if state == "lit":
            # The window's light falls on the snow in front of the house, faintly.
            spot = frame @ Vector((wx, -d * 0.5 - 1.6, 0.0))
            _light_pool(kit, spot.x, spot.y, 1.5, HOUSE_WINDOW, 0.07, 0.55, math.radians(facing))
        elif state == "bright":
            spot = frame @ Vector((wx, -d * 0.5 - 1.6, 0.0))
            _light_pool(kit, spot.x, spot.y, 1.7, WINDOW_LIGHT, 0.20, 0.55, math.radians(facing))
    return top[:]


def _cottage(kit: Kit, rng: random.Random) -> Dict[str, Any]:
    """The neighbours' cottage across the field, its front towards the clubhouse: one window with a lamp behind it,
    one behind a curtain, one dark, and a faint lamp over the door (the user, 2026-12-10: the windows were far too
    bright)."""
    x, y = L.EXTERIOR["cottage"]
    facing = math.degrees(math.atan2(-x, y))                  # local -y (the front) towards the clubhouse
    chimney = _house(kit, rng, x, y, 7.0, 5.5, 2.8, facing, WALL_RED, 3, True, 1.0, ("curtain", "dark", "lit"))
    # A lamp over the door: a small, faint glow.
    front = place((x, y, 0.0), rot_z_deg=facing) @ Vector((2.6, -2.9, 0.0))
    kit.add(GLOW, mk.cylinder(0.07, 0.13, 6), place((front.x, front.y, ground_height(front.x, front.y) + 2.25)), MAT_GLOW,
            _dim(LAMP_LIGHT, 0.22), smooth=False)
    _light_pool(kit, front.x, front.y, 2.2, LAMP_LIGHT, 0.09)
    return {"chimney": chimney}


def _village(kit: Kit, rng: random.Random) -> List[List[float]]:
    """A few houses and a church on the hill south of the door, their lit windows towards the clubhouse."""
    vx, vy = L.EXTERIOR["village"]
    chimneys: List[List[float]] = []
    spots = [(-22.0, 6.0), (-13.0, -2.0), (-4.0, 4.0), (5.0, -1.0), (14.0, 5.0), (22.0, -3.0), (-17.0, -12.0), (10.0, -11.0), (-1.0, -14.0)]
    walls = [WALL_OCHRE, WALL_WHITE, WALL_RED, WALL_WHITE, WALL_OCHRE, WALL_RED, WALL_WHITE, WALL_OCHRE, WALL_RED]
    for (dx, dy), wall in zip(spots, walls):
        x, y = vx + dx, vy + dy
        facing = math.degrees(math.atan2(-x, y)) + rng.uniform(-14.0, 14.0)
        top = _house(kit, rng, x, y, rng.uniform(5.0, 7.5), rng.uniform(4.5, 6.0), rng.uniform(2.6, 3.4), facing, wall, rng.choice((2, 3)), True, 0.45)
        chimneys.append(list(top))
    # The church: a nave, a tower with a spire and a lit round window.
    cx, cy = vx + 3.0, vy - 6.0
    z = ground_height(cx, cy) - 0.3
    kit.add(LIT, mk.box(6.0, 13.0, 6.0, 0.02), place((cx, cy - 4.0, z + 3.0)), MAT, WALL_WHITE, smooth=False)
    nave_roof = mk.prism([(-3.0, 0.0), (3.0, 0.0), (0.0, 3.2)], 13.4)
    kit.add(LIT, nave_roof, place((cx, cy - 4.0, z + 6.0), rot_z_deg=90.0), MAT, SNOW, smooth=False)      # ridge along the nave (y)
    kit.add(LIT, mk.box(3.4, 3.4, 13.0, 0.02), place((cx, cy + 3.6, z + 6.5)), MAT, WALL_WHITE, smooth=False)
    kit.add(LIT, mk.cylinder(2.4, 6.5, 8, radius_top=0.05), place((cx, cy + 3.6, z + 16.25), rot_z_deg=22.5), MAT, (0.16, 0.22, 0.20), smooth=False)
    kit.add(LIT, mk.cylinder(2.3, 2.2, 8, radius_top=1.3), place((cx, cy + 3.6, z + 14.0), rot_z_deg=22.5), MAT, SNOW, smooth=False)
    kit.add(GLOW, mk.cylinder(0.65, 0.05, 12), place((cx, cy + 5.32, z + 10.0), rot_x_deg=90.0), MAT_GLOW, _dim((1.0, 0.86, 0.55), 0.40), smooth=False)
    # Two faintly lit windows on the nave's north end, one each side of the tower.
    for sx in (-1.0, 1.0):
        kit.add(GLOW, mk.box(0.6, 0.05, 1.6, 0.0), place((cx + sx * 2.35, cy + 2.52, z + 3.2)), MAT_GLOW, _dim(HOUSE_WINDOW, 0.16), smooth=False)
    return chimneys


def _lane(kit: Kit, rng: random.Random) -> None:
    """The lane past the gate with two ruts, the trodden path from the porch to the gate, and footprints on it."""
    e = L.EXTERIOR
    ly = e["lane_y"]
    xs = [-150.0 + 6.0 * i for i in range(51)]
    _strip(kit, LIT, [(x, ly) for x in xs], 4.2, 0.004, (SNOW[0] * 0.90, SNOW[1] * 0.90, SNOW[2] * 0.92))
    for side in (-1.0, 1.0):
        _strip(kit, LIT, [(x, ly + side * 0.75) for x in xs], 0.36, 0.008, (SNOW[0] * 0.66, SNOW[1] * 0.68, SNOW[2] * 0.74))
    gx = e["gate"][0]
    porch_end = -L.HALF_Y - L.DOOR["reveal"] - L.DOOR["porch"][1]
    path = [(gx + 0.15 * math.sin(i * 0.9), porch_end - 0.05 - (ly + 2.0 - porch_end + 0.05) * -i / 10.0) for i in range(11)]
    _strip(kit, LIT, path, 0.95, 0.005, (SNOW[0] * 0.92, SNOW[1] * 0.92, SNOW[2] * 0.94))
    y = porch_end - 0.45
    step = 0
    while y > ly + 2.2:
        side = 1.0 if step % 2 else -1.0
        x = gx + 0.15 * math.sin((porch_end - y) * 0.9) + side * 0.11
        _flat(kit, LIT, _ellipse(x, y, 0.055, 0.13, rng.uniform(-0.15, 0.15), 8), 0.009, (SNOW[0] * 0.70, SNOW[1] * 0.72, SNOW[2] * 0.80))
        y -= 0.62
        step += 1


def _drifts(kit: Kit, rng: random.Random) -> None:
    """Low drifts of snow along the fence and by the shed (flattened balls, half under the ground)."""
    e = L.EXTERIOR
    spots = [(e["fence_x"] - 0.4, y) for y in (-8.0, -3.5, 2.0, 7.5)] + [(x, e["fence_y"] + 0.4) for x in (5.0, -6.0)]
    spots += [(e["woodshed"][0] + 1.2, e["woodshed"][1] + 1.9), (2.5, 6.5), (-4.5, -6.0)]
    for x, y in spots:
        bm = _icosphere(1.0, 2)
        bmesh.ops.scale(bm, vec=Vector((rng.uniform(1.0, 2.2), rng.uniform(0.7, 1.2), rng.uniform(0.22, 0.38))), verts=bm.verts)
        kit.add(LIT, bm, place((x, y, ground_height(x, y) - 0.05), rot_z_deg=rng.uniform(0.0, 180.0)), MAT, SNOW, smooth=False)


def _outhouse(kit: Kit) -> None:
    """The outhouse in the yard's north-east corner: board walls, a roof that falls to the back under snow, a board
    door with a Z brace and a little window cut in it, towards the house. Built last, with no random numbers."""
    x, y = L.EXTERIOR["outhouse"]
    w, d, front_h = L.EXTERIOR["outhouse_size"]          # along x (front to back), along y, the height of the front
    back_h = front_h - 0.25
    z = ground_height(x, y) - 0.03
    for side in (-1.0, 1.0):
        for i in range(6):
            t = (i + 0.5) / 6.0
            h = front_h + (back_h - front_h) * t
            kit.add(LIT, mk.box(w / 6.0 - 0.008, 0.03, h, 0.004), place((x - w * 0.5 + w * t, y + side * d * 0.5, z + h * 0.5)), MAT,
                    BOARDS if i % 2 else BOARDS_DARK, smooth=False)
    for i in range(7):
        t = (i + 0.5) / 7.0
        kit.add(LIT, mk.box(0.03, d / 7.0 - 0.008, back_h, 0.004), place((x + w * 0.5, y - d * 0.5 + d * t, z + back_h * 0.5)), MAT,
                BOARDS if i % 3 else BOARDS_DARK, smooth=False)
    # The front: two boards at each side of the door, a board over it, the door itself a little proud.
    door_w, door_h = 0.72, 1.86
    face = x - w * 0.5
    rest = (d - door_w) * 0.5
    for side in (-1.0, 1.0):
        for i in range(2):
            yy = y + side * (door_w * 0.5 + rest * (i + 0.5) / 2.0)
            kit.add(LIT, mk.box(0.03, rest / 2.0 - 0.006, front_h, 0.004), place((face, yy, z + front_h * 0.5)), MAT,
                    BOARDS_DARK if i else BOARDS, smooth=False)
    kit.add(LIT, mk.box(0.03, door_w + 0.01, front_h - door_h - 0.03, 0.004), place((face, y, z + (front_h + door_h + 0.03) * 0.5)), MAT, BOARDS_DARK,
            smooth=False)
    door: Color = (0.40, 0.29, 0.20)
    for i in range(5):
        yy = y - door_w * 0.5 + door_w * (i + 0.5) / 5.0
        kit.add(LIT, mk.box(0.03, door_w / 5.0 - 0.006, door_h - 0.03, 0.004), place((face - 0.02, yy, z + 0.04 + (door_h - 0.03) * 0.5)), MAT,
                door if i % 2 else (door[0] * 0.88, door[1] * 0.88, door[2] * 0.88), smooth=False)
    brace: Color = (0.27, 0.19, 0.13)
    for bz in (0.36, door_h - 0.30):
        kit.add(LIT, mk.box(0.025, door_w - 0.04, 0.09, 0.004), place((face - 0.045, y, z + bz)), MAT, brace, smooth=False)
    rise = door_h - 0.66
    kit.add(LIT, mk.box(0.025, math.hypot(door_w - 0.10, rise), 0.08, 0.004),
            place((face - 0.045, y, z + 0.36 + rise * 0.5), rot_x_deg=math.degrees(math.atan2(rise, door_w - 0.10))), MAT, brace, smooth=False)
    # The heart cut in the door: two discs and a square on its corner, dark.
    hole: Color = (0.03, 0.03, 0.04)
    # The dark inside, just under the boards (its top slopes with the roof): the gaps between them show it, not the snow.
    half = w * 0.5 - 0.022
    kit.add(LIT, mk.prism([(half, -0.02), (-half, -0.02), (-half, back_h - 0.01), (half, front_h - 0.01)], d - 0.044),
            place((x, y, z), rot_z_deg=90.0), MAT, hole, smooth=False)
    heart_z = z + door_h - 0.36
    for side in (-1.0, 1.0):
        kit.add(LIT, mk.cylinder(0.036, 0.012, 12), place((face - 0.040, y + side * 0.034, heart_z + 0.028), rot_y_deg=90.0), MAT, hole, smooth=False)
    kit.add(LIT, mk.box(0.012, 0.092, 0.092, 0.0), place((face - 0.040, y, heart_z - 0.012), rot_x_deg=45.0), MAT, hole, smooth=False)
    kit.add(LIT, mk.box(0.05, 0.03, 0.11, 0.006), place((face - 0.06, y + door_w * 0.5 - 0.08, z + 1.02)), MAT, (0.07, 0.07, 0.08), smooth=False)
    # A board to step on in front of the door, snow blown against the walls.
    kit.add(LIT, mk.box(0.34, door_w + 0.16, 0.05, 0.008), place((face - 0.22, y, z + 0.045)), MAT, BOARDS, smooth=False)
    kit.add(LIT, mk.box(0.24, door_w + 0.10, 0.03, 0.012), place((face - 0.27, y + 0.10, z + 0.08), rot_z_deg=4.0), MAT, SNOW, smooth=False)
    slope = math.degrees(math.atan2(front_h - back_h, w))
    roof_len = math.hypot(w, front_h - back_h) + 0.36
    kit.add(LIT, mk.box(roof_len, d + 0.30, 0.06, 0.01), place((x - 0.03, y, z + (front_h + back_h) * 0.5 + 0.05), rot_y_deg=slope), MAT, BOARDS_DARK,
            smooth=False)
    kit.add(LIT, mk.box(roof_len - 0.05, d + 0.26, 0.12, 0.05), place((x - 0.03, y, z + (front_h + back_h) * 0.5 + 0.135), rot_y_deg=slope), MAT, SNOW,
            smooth=False)
    for dx, dy, sx, sy in ((w * 0.5 + 0.10, 0.1, 0.5, 0.9), (0.0, d * 0.5 + 0.12, 0.9, 0.45), (0.1, -d * 0.5 - 0.12, 0.8, 0.4)):
        bm = _icosphere(1.0, 1)
        bmesh.ops.scale(bm, vec=Vector((sx, sy, 0.20)), verts=bm.verts)
        kit.add(LIT, bm, place((x + dx, y + dy, z - 0.02)), MAT, SNOW, smooth=False)
    _shadow_of(kit, _box_points(x, y, z, w, d, front_h))


# The trodden paths of the yard besides the one from the porch to the gate: round the house's east side to the
# woodshed, and on to the outhouse.
YARD_PATHS: List[List[Tuple[float, float]]] = [
    [(-1.7, -6.5), (-0.5, -6.15), (1.6, -6.05), (3.6, -5.9), (4.9, -5.2), (5.3, -3.2), (5.15, 0.4), (5.3, 3.4), (5.85, 5.2), (6.15, 5.5)],
    [(5.85, 5.2), (5.72, 7.0), (5.85, 8.4), (6.05, 8.8)],
]


def _yard_paths(kit: Kit) -> None:
    """The paths of `YARD_PATHS` with footprints along them. Built last, with random numbers of their own."""
    rng = random.Random(6113)
    for path in YARD_PATHS:
        _strip(kit, LIT, path, 0.62, 0.0065, (SNOW[0] * 0.92, SNOW[1] * 0.92, SNOW[2] * 0.94))
        step = 0
        for a, b in zip(path[:-1], path[1:]):
            length = math.hypot(b[0] - a[0], b[1] - a[1])
            turn = math.atan2(b[1] - a[1], b[0] - a[0])
            nx, ny = -(b[1] - a[1]) / length, (b[0] - a[0]) / length
            along = 0.3
            while along < length:
                side = 1.0 if step % 2 else -1.0
                fx = a[0] + (b[0] - a[0]) * along / length + nx * side * 0.11
                fy = a[1] + (b[1] - a[1]) * along / length + ny * side * 0.11
                _flat(kit, LIT, _ellipse(fx, fy, 0.13, 0.055, turn + rng.uniform(-0.15, 0.15), 8), 0.0105,
                      (SNOW[0] * 0.70, SNOW[1] * 0.72, SNOW[2] * 0.80))
                along += 0.62
                step += 1


def build_exterior(kit: Kit) -> Dict[str, Any]:
    """Build the world outside. Returns what the game needs for it (chimney tops for smoke, in Godot terms)."""
    rng = random.Random(1409)
    _check_flat_yard()
    _ground(kit, rng)
    _lane(kit, rng)
    _fence(kit, rng)
    _snowman(kit)
    _woodshed(kit, rng)
    _sled(kit)
    _lamp_post(kit)
    _meter_box(kit)
    _drifts(kit, rng)
    cottage = _cottage(kit, rng)
    chimneys = _village(kit, rng)
    _forest(kit, rng)
    _outhouse(kit)
    _yard_paths(kit)
    return {"chimneys": [L.to_godot(cottage["chimney"])] + [L.to_godot(c) for c in chimneys[:4]]}


def shade_exterior(obj, moonlit: bool) -> None:
    """Multiplies every face's colour (its albedo) by the light it gets: the sky from above and, unless `moonlit` is
    False (the shadows), the moon from its direction."""
    to_moon = -_moon()
    sky = SKY_LIGHT
    moon = MOON_COLOR
    mesh = obj.data
    data = mesh.color_attributes[mk.COLOR_NAME].data
    for poly in mesh.polygons:
        n = poly.normal
        up = 0.62 + 0.38 * n.z
        direct = max(n.dot(to_moon), 0.0) * MOON_STRENGTH if moonlit else 0.0
        if not moonlit:
            up = 1.0          # a shadow lies flat on the snow
        light = [sky[c] * up + moon[c] * direct for c in range(3)]
        for loop_index in poly.loop_indices:
            col = data[loop_index].color
            data[loop_index].color = (col[0] * light[0], col[1] * light[1], col[2] * light[2], 1.0)
