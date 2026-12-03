"""Clubhouse geometry: shell, furniture and dressing. Everything is built from `layout.py` data.

Groups (one exported object each):
    Shell      walls, floor, ceiling, beams, posts, trim, door, posters   (lightmapped, casts no shadow)
    Furniture  table, chairs, shelves, desk, arcade, couch, lamp shade    (lightmapped, casts shadows)
    Detail     game boxes, monitors, buttons and other small props       (lightmapped at low density, casts shadows)
    Emissive   neon tubes, screens, lamp bulb and inner shade, cord       (unlit)
    Fairy      fairy light wire and bulbs                                 (unlit, hidden while baking)

Wall-mounted things are built in a local frame that stands against the north wall: X to the right,
Z up, the wall at Y = 0 and the front facing -Y. `wall_matrix()` puts them on any wall.
"""

import math
from typing import Any, Dict, List, Sequence, Tuple

import bmesh
import bpy
from mathutils import Matrix, Vector

from . import layout as L
from . import meshkit as mk
from .meshkit import Kit, place

Color = Tuple[float, float, float]
IDENTITY = Matrix.Identity(4)


def wall_matrix(wall: str, along: float, z: float = 0.0, offset: float = 0.0, tilt_deg: float = 0.0) -> Matrix:
    return (Matrix.Translation(Vector(L.wall_point(wall, along, z, offset)))
            @ Matrix.Rotation(math.radians(L.wall_rot_z(wall)), 4, "Z")
            @ Matrix.Rotation(math.radians(tilt_deg), 4, "Y"))


def atlas_uv(name: str) -> Tuple[float, float, float, float]:
    """(u0, v_top, u1, v_bottom) of an atlas rectangle in Blender UV space (v grows upwards)."""
    x, y, w, h = L.ATLAS_RECTS[name]
    s = float(L.ATLAS_SIZE)
    return (x / s, 1.0 - y / s, (x + w) / s, 1.0 - (y + h) / s)


def atlas_quad(name: str, corners: Sequence[Sequence[float]]) -> bmesh.types.BMesh:
    """Quad showing an atlas rectangle; corners = bottom-left, bottom-right, top-right, top-left."""
    u0, vt, u1, vb = atlas_uv(name)
    return mk.quad(corners, [(u0, vb), (u1, vb), (u1, vt), (u0, vt)])


def shade(color: Color, factor: float) -> Color:
    return (min(color[0] * factor, 1.0), min(color[1] * factor, 1.0), min(color[2] * factor, 1.0))


# ----------------------------------------------------------------------------------------------
# Shell
# ----------------------------------------------------------------------------------------------

def build_shell(kit: Kit) -> None:
    hx, hy, h, t = L.HALF_X, L.HALF_Y, L.HEIGHT, L.PLANK_TILE
    # Floor boards run north-south, ceiling boards too (across the beams).
    floor = [(-hx, -hy, 0.0), (hx, -hy, 0.0), (hx, hy, 0.0), (-hx, hy, 0.0)]
    kit.add("Shell", mk.quad(floor, [(c[1] / t, c[0] / t) for c in floor]), IDENTITY, "M_FloorPlanks", smooth=False)
    ceiling = [(-hx, hy, h), (hx, hy, h), (hx, -hy, h), (-hx, -hy, h)]
    kit.add("Shell", mk.quad(ceiling, [(c[1] / t + 0.37, c[0] / t + 0.21) for c in ceiling]), IDENTITY, "M_WallPlanks",
            L.CEILING_TINT, smooth=False)
    walls = {
        "north": [(-hx, hy, 0.0), (hx, hy, 0.0), (hx, hy, h), (-hx, hy, h)],
        "south": [(hx, -hy, 0.0), (-hx, -hy, 0.0), (-hx, -hy, h), (hx, -hy, h)],
        "east": [(hx, hy, 0.0), (hx, -hy, 0.0), (hx, -hy, h), (hx, hy, h)],
        "west": [(-hx, -hy, 0.0), (-hx, hy, 0.0), (-hx, hy, h), (-hx, -hy, h)],
    }
    for index, (name, corners) in enumerate(walls.items()):
        horizontal = 0 if name in ("north", "south") else 1
        uvs = [(c[horizontal] / t + 0.29 * index, c[2] / t + 0.13 * index) for c in corners]
        kit.add("Shell", mk.quad(corners, uvs), IDENTITY, "M_WallPlanks", smooth=False)

    # Beams, posts and trim.
    for y in L.BEAM_Y:
        kit.wood("Shell", (2.0 * hx, L.BEAM_SIZE[0], L.BEAM_SIZE[1]), place((0.0, y, h - L.BEAM_SIZE[1] * 0.5)),
                 color=L.WOOD_TINT_BEAM, bevel=0.012)
    p = L.POST
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            kit.wood("Shell", (p, p, h), place((sx * (hx - p * 0.5), sy * (hy - p * 0.5), h * 0.5)), color=L.WOOD_TINT_BEAM, bevel=0.01)
        for y in L.MID_POST_Y:
            kit.wood("Shell", (0.07, p, h), place((sx * (hx - 0.035), y, h * 0.5)), color=L.WOOD_TINT_BEAM, bevel=0.01)
    for z, height in ((0.045, 0.09), (h - 0.035, 0.07)):
        for sy in (-1.0, 1.0):
            kit.wood("Shell", (2.0 * hx - 2.0 * p, 0.018, height), place((0.0, sy * (hy - 0.009), z)), color=L.WOOD_TINT_TRIM, bevel=0.004)
        for sx in (-1.0, 1.0):
            kit.wood("Shell", (0.018, 2.0 * hy - 2.0 * p, height), place((sx * (hx - 0.009), 0.0, z)), color=L.WOOD_TINT_TRIM, bevel=0.004)

    # Door (south wall): vertical planks, frame and handle.
    door = wall_matrix("south", L.DOOR["center_x"])
    dw, dh = L.DOOR["width"], L.DOOR["height"]
    slab = mk.box(dw, 0.045, dh, 0.006)
    mk.uv_grain(slab, L.PLANK_TILE, 2, kit.rand_offset())
    kit.add("Shell", slab, door @ place((0.0, -0.03, dh * 0.5)), "M_WallPlanks", (0.92, 0.84, 0.78))
    for sx in (-1.0, 1.0):
        kit.wood("Shell", (0.09, 0.07, dh + 0.05), door @ place((sx * (dw * 0.5 + 0.05), -0.035, (dh + 0.05) * 0.5)), color=L.WOOD_TINT_BEAM)
    kit.wood("Shell", (dw + 0.28, 0.07, 0.10), door @ place((0.0, -0.035, dh + 0.05)), color=L.WOOD_TINT_BEAM)
    kit.paint("Shell", mk.box(0.045, 0.012, 0.16, 0.004), door @ place((dw * 0.5 - 0.09, -0.058, 1.02)), (0.50, 0.40, 0.20), "M_Gloss")
    kit.paint("Shell", mk.cylinder(0.022, 0.05, 12, 0.006), door @ place((dw * 0.5 - 0.09, -0.085, 1.02), rot_x_deg=90.0),
              (0.62, 0.50, 0.24), "M_Gloss")

    # Posters.
    for poster in L.POSTERS:
        w = poster["width"]
        ph = w * L.POSTER_ASPECT
        corners = [(-w * 0.5, 0.0, -ph * 0.5), (w * 0.5, 0.0, -ph * 0.5), (w * 0.5, 0.0, ph * 0.5), (-w * 0.5, 0.0, ph * 0.5)]
        kit.add("Shell", atlas_quad(poster["rect"], corners),
                wall_matrix(poster["wall"], poster["along"], poster["z"], 0.004, poster["tilt"]), "M_Poster", smooth=False)


# ----------------------------------------------------------------------------------------------
# Table and chairs
# ----------------------------------------------------------------------------------------------

def build_table(kit: Kit) -> None:
    r, top_z, thick = L.TABLE_RADIUS, L.TABLE_TOP_Z, L.TABLE_THICKNESS
    top = mk.cylinder(r, thick, 72, bevel=0.007, bevel_segments=3)
    uv_layer = top.loops.layers.uv[mk.UV_NAME]
    world = L.TABLE_TEX_WORLD
    for face in top.faces:
        for loop in face.loops:
            co = loop.vert.co
            # The rim and the underside continue the top texture inwards, so the edge wear wraps around.
            depth = thick * 0.5 - co.z
            radial = max(math.hypot(co.x, co.y), 1e-6)
            pull = max(1.0 - 1.4 * depth / radial, 0.0) if face.normal.z < 0.5 else 1.0
            loop[uv_layer].uv = (0.5 + co.x * pull / world, 0.5 + co.y * pull / world)
    kit.add("Furniture", top, place((0.0, 0.0, top_z - thick * 0.5)), "M_TableTop")

    apron = mk.cylinder(r - 0.11, 0.075, 48, bevel=0.005)
    mk.uv_grain(apron, L.WOOD_TILE, 0, kit.rand_offset())
    kit.add("Furniture", apron, place((0.0, 0.0, top_z - thick - 0.0375)), "M_Wood", L.WOOD_TINT_DARK)
    column = mk.cylinder(0.075, top_z - thick - 0.075 - 0.07, 16, bevel=0.006)
    mk.uv_grain(column, L.WOOD_TILE, 2, kit.rand_offset())
    kit.add("Furniture", column, place((0.0, 0.0, 0.07 + (top_z - thick - 0.075 - 0.07) * 0.5)), "M_Wood", L.WOOD_TINT_DARK)
    collar = mk.cylinder(0.12, 0.05, 16, bevel=0.012)
    mk.uv_grain(collar, L.WOOD_TILE, 0, kit.rand_offset())
    kit.add("Furniture", collar, place((0.0, 0.0, 0.095)), "M_Wood", L.WOOD_TINT_DARK)
    for angle in (45.0, 135.0):
        kit.wood("Furniture", (1.04, 0.10, 0.07), place((0.0, 0.0, 0.035), rot_z_deg=angle), color=L.WOOD_TINT_DARK, bevel=0.012)


def build_chair(kit: Kit, matrix: Matrix, tint: Color) -> None:
    """Chair with its seat centre at the local origin (floor at z = 0); the sitter faces local -Y."""
    seat_z = L.SEAT_Z
    half = 0.19
    kit.wood("Furniture", (0.44, 0.43, 0.035), matrix @ place((0.0, 0.0, seat_z - 0.0175)), color=tint, bevel=0.012)
    for sx in (-1.0, 1.0):
        kit.wood("Furniture", (0.04, 0.04, seat_z - 0.035), matrix @ place((sx * half, -half, (seat_z - 0.035) * 0.5)), color=tint)
        kit.wood("Furniture", (0.04, 0.04, seat_z + 0.47), matrix @ place((sx * half, half, (seat_z + 0.47) * 0.5)), color=tint)
        kit.wood("Furniture", (0.022, 0.34, 0.04), matrix @ place((sx * half, 0.0, 0.17)), color=tint, bevel=0.004)
        kit.wood("Furniture", (0.022, 0.34, 0.05), matrix @ place((sx * half, 0.0, seat_z - 0.06)), color=tint, bevel=0.004)
    for y in (-half, half):
        kit.wood("Furniture", (0.34, 0.022, 0.05), matrix @ place((0.0, y, seat_z - 0.06)), color=tint, bevel=0.004)
    for rise, height in ((0.20, 0.06), (0.32, 0.06), (0.435, 0.075)):
        kit.wood("Furniture", (0.36, 0.022, height), matrix @ place((0.0, half, seat_z + rise)), color=tint, bevel=0.006)


def build_seating(kit: Kit) -> None:
    tints = [(1.0, 0.96, 0.92), (0.90, 0.86, 0.84), (1.0, 1.0, 0.96), (0.86, 0.84, 0.80)]
    for index, (name, angle) in enumerate(L.SEAT_ANGLES.items()):
        x, y, _z = L.seat_position(name)
        build_chair(kit, place((x, y, 0.0), rot_z_deg=angle - 90.0 + kit.rng.uniform(-4.0, 4.0)), tints[index])


# ----------------------------------------------------------------------------------------------
# Wall furniture
# ----------------------------------------------------------------------------------------------

def _game_box(kit: Kit, matrix: Matrix, size: Sequence[float], color: Color) -> None:
    kit.paint("Detail", mk.box(size[0], size[1], size[2], 0.004, 1), matrix, color)
    label = shade(color, 1.45) if sum(color) < 1.6 else shade(color, 0.55)
    kit.paint("Detail", mk.box(size[0] * 0.56, 0.003, size[2] * 0.46, 0.0), matrix @ place((0.0, -size[1] * 0.5 - 0.0005, 0.0)), label)


def _fill_shelf(kit: Kit, matrix: Matrix, width: float, depth: float, clear: float) -> None:
    """Fill one shelf board (local origin = centre of its top surface, front at -Y) with boxes."""
    rng = kit.rng
    x = -width * 0.5 + 0.03
    while x < width * 0.5 - 0.12:
        if rng.random() < 0.55:
            bw = rng.uniform(0.24, 0.33)
            if x + bw > width * 0.5 - 0.02:
                break
            z = 0.0
            for _ in range(rng.randint(1, 4)):
                bh = rng.uniform(0.045, 0.078)
                if z + bh > clear - 0.02:
                    break
                w2 = bw * rng.uniform(0.88, 1.0)
                d2 = min(rng.uniform(0.20, 0.28), depth - 0.04)
                _game_box(kit, matrix @ place((x + bw * 0.5 + rng.uniform(-0.008, 0.008), -(depth - d2) * 0.5 * rng.random(), z + bh * 0.5),
                                               rot_z_deg=rng.uniform(-4.0, 4.0)), (w2, d2, bh), rng.choice(L.BOX_PALETTE))
                z += bh
            x += bw + rng.uniform(0.015, 0.05)
        else:
            count = rng.randint(2, 5)
            lean = rng.uniform(-3.0, 3.0)
            for _ in range(count):
                th = rng.uniform(0.035, 0.065)
                if x + th > width * 0.5 - 0.02:
                    break
                bh = min(rng.uniform(0.22, 0.30), clear - 0.02)
                d2 = min(rng.uniform(0.19, 0.27), depth - 0.04)
                color = rng.choice(L.BOX_PALETTE)
                kit.paint("Detail", mk.box(th, d2, bh, 0.003, 1), matrix @ place((x + th * 0.5, -0.01, bh * 0.5), rot_y_deg=lean), color)
                kit.paint("Detail", mk.box(th * 0.6, 0.003, bh * 0.3, 0.0),
                          matrix @ place((x + th * 0.5, -0.01 - d2 * 0.5 - 0.0005, bh * 0.62), rot_y_deg=lean), shade(color, 1.4) if sum(color) < 1.6 else shade(color, 0.6))
                x += th + 0.002
            x += rng.uniform(0.02, 0.06)


def build_shelf_unit(kit: Kit) -> None:
    s = L.SHELF
    w, d, h = s["width"], s["depth"], s["height"]
    base = wall_matrix("east", s["center_y"])
    for sx in (-1.0, 1.0):
        kit.wood("Furniture", (0.03, d, h), base @ place((sx * (w * 0.5 - 0.015), -d * 0.5, h * 0.5)), color=L.WOOD_TINT_FURNITURE)
    kit.wood("Furniture", (w, 0.012, h), base @ place((0.0, -0.006, h * 0.5)), color=L.WOOD_TINT_DARK, bevel=0.002)
    boards = 6
    spacing = (h - 0.06 - 0.03) / (boards - 1)
    for i in range(boards):
        z = 0.06 + i * spacing
        kit.wood("Furniture", (w - 0.06, d - 0.014, 0.028), base @ place((0.0, -d * 0.5 - 0.007, z)), color=L.WOOD_TINT_FURNITURE, bevel=0.004)
        clear = spacing - 0.028 if i < boards - 1 else 0.34
        _fill_shelf(kit, base @ place((0.0, -d * 0.5 - 0.007, z + 0.014)), w - 0.08, d - 0.014, clear)


def _crt(kit: Kit, matrix: Matrix, scale: float, rect: str, color: Color) -> Dict[str, Any]:
    """CRT monitor standing on the local origin, screen facing -Y. Returns the screen centre (world)."""
    s = scale
    kit.paint("Detail", mk.box(0.26 * s, 0.26 * s, 0.03, 0.008), matrix @ place((0.0, 0.02, 0.015)), shade(color, 0.85), "M_Gloss")
    kit.paint("Detail", mk.box(0.42 * s, 0.30 * s, 0.36 * s, 0.035 * s, 3), matrix @ place((0.0, 0.0, 0.03 + 0.18 * s)), color, "M_Gloss")
    kit.paint("Detail", mk.box(0.30 * s, 0.24 * s, 0.27 * s, 0.035 * s, 3), matrix @ place((0.0, 0.22 * s, 0.03 + 0.17 * s)), shade(color, 0.92), "M_Gloss")
    kit.paint("Detail", mk.box(0.355 * s, 0.012, 0.275 * s, 0.004), matrix @ place((0.0, -0.15 * s - 0.003, 0.03 + 0.195 * s)), (0.07, 0.07, 0.08), "M_Gloss")
    sw, sh = 0.32 * s, 0.24 * s
    y = -0.15 * s - 0.0105
    zc = 0.03 + 0.195 * s
    corners = [(-sw * 0.5, y, zc - sh * 0.5), (sw * 0.5, y, zc - sh * 0.5), (sw * 0.5, y, zc + sh * 0.5), (-sw * 0.5, y, zc + sh * 0.5)]
    kit.add("Emissive", atlas_quad(rect, corners), matrix, "M_Screen", smooth=False)
    return {"position": tuple(matrix @ Vector((0.0, y - 0.25, zc)))}


def build_desk(kit: Kit) -> List[Dict[str, Any]]:
    dsk = L.DESK
    w, d, top_z = dsk["width"], dsk["depth"], dsk["top_z"]
    base = wall_matrix("west", dsk["center_y"])
    kit.wood("Furniture", (w, d, 0.035), base @ place((0.0, -d * 0.5 - 0.02, top_z - 0.0175)), color=L.WOOD_TINT_FURNITURE, bevel=0.008)
    for sx in (-1.0, 1.0):
        for y in (-0.07, -d + 0.03):
            kit.wood("Furniture", (0.05, 0.05, top_z - 0.035), base @ place((sx * (w * 0.5 - 0.05), y, (top_z - 0.035) * 0.5)), color=L.WOOD_TINT_DARK)
        kit.wood("Furniture", (0.025, d - 0.16, 0.07), base @ place((sx * (w * 0.5 - 0.05), -d * 0.5 - 0.02, top_z - 0.08)), color=L.WOOD_TINT_DARK, bevel=0.004)
    kit.wood("Furniture", (w - 0.14, 0.025, 0.09), base @ place((0.0, -0.07, top_z - 0.09)), color=L.WOOD_TINT_DARK, bevel=0.004)
    top = base @ place((0.0, 0.0, top_z))
    beige = (0.78, 0.74, 0.64)
    screens = [
        _crt(kit, top @ place((-0.36, -0.30, 0.0), rot_z_deg=-8.0), 1.0, "crt_a", beige),
        _crt(kit, top @ place((0.38, -0.27, 0.0), rot_z_deg=10.0), 0.82, "crt_b", (0.30, 0.30, 0.33)),
    ]
    kit.paint("Detail", mk.box(0.40, 0.15, 0.022, 0.006), top @ place((-0.34, -0.53, 0.013), rot_z_deg=-6.0), beige, "M_Gloss")
    kit.paint("Detail", mk.box(0.36, 0.105, 0.008, 0.002), top @ place((-0.34, -0.525, 0.027), rot_z_deg=-6.0), (0.30, 0.29, 0.27), "M_Gloss")
    kit.paint("Detail", mk.box(0.27, 0.20, 0.055, 0.012), top @ place((0.36, -0.50, 0.03), rot_z_deg=4.0), (0.16, 0.16, 0.18), "M_Gloss")
    kit.paint("Detail", mk.box(0.11, 0.07, 0.012, 0.003), top @ place((0.36, -0.50, 0.061), rot_z_deg=4.0), (0.62, 0.16, 0.14), "M_Gloss")

    # Wall shelf above the desk with a few boxes and a small cup.
    shelf = wall_matrix("west", dsk["center_y"], 1.50)
    kit.wood("Furniture", (1.20, 0.22, 0.028), shelf @ place((0.0, -0.11, 0.0)), color=L.WOOD_TINT_FURNITURE, bevel=0.006)
    for sx in (-0.45, 0.45):
        kit.wood("Furniture", (0.028, 0.18, 0.12), shelf @ place((sx, -0.09, -0.074)), color=L.WOOD_TINT_DARK, bevel=0.004)
    _fill_shelf(kit, shelf @ place((-0.12, -0.11, 0.014)), 0.80, 0.21, 0.30)
    cup = mk.lathe([(0.0, 0.0), (0.045, 0.0), (0.05, 0.012), (0.018, 0.03), (0.016, 0.07), (0.05, 0.10), (0.065, 0.17), (0.058, 0.175), (0.0, 0.14)], 16)
    kit.paint("Detail", cup, shelf @ place((0.47, -0.11, 0.014)), (0.86, 0.66, 0.22), "M_Gloss")
    return screens


def build_arcade(kit: Kit) -> List[Dict[str, Any]]:
    a = L.ARCADE
    w = a["width"]
    base = wall_matrix("north", a["center_x"], 0.0, 0.03)
    outline = [(0.0, 0.0), (0.0, 1.80), (-0.56, 1.80), (-0.60, 1.58), (-0.46, 1.52), (-0.56, 1.06), (-0.78, 0.99),
               (-0.78, 0.90), (-0.66, 0.86), (-0.66, 0.0)]
    navy = (0.10, 0.12, 0.24)
    kit.paint("Furniture", mk.prism(outline, w, 0.008), base, navy)
    for sx in (-1.0, 1.0):
        for z, color in ((0.52, L.NEON_PINK), (0.63, L.NEON_CYAN), (0.74, (0.98, 0.80, 0.20))):
            kit.paint("Detail", mk.box(0.004, 0.60, 0.075, 0.0), base @ place((sx * (w * 0.5 + 0.0015), -0.33, z)), shade(color, 0.8))
    kit.paint("Detail", mk.box(0.22, 0.012, 0.28, 0.004), base @ place((0.0, -0.664, 0.46)), (0.06, 0.06, 0.08), "M_Gloss")
    for sx in (-0.05, 0.05):
        kit.paint("Detail", mk.box(0.035, 0.006, 0.07, 0.002), base @ place((sx, -0.672, 0.50)), (0.95, 0.55, 0.12), "M_Gloss")

    def panel_quad(rect: str, top: Tuple[float, float], bottom: Tuple[float, float], width: float, inset: Tuple[float, float]) -> Vector:
        ty = bottom[0] + (top[0] - bottom[0]) * inset[1]
        tz = bottom[1] + (top[1] - bottom[1]) * inset[1]
        by = bottom[0] + (top[0] - bottom[0]) * inset[0]
        bz = bottom[1] + (top[1] - bottom[1]) * inset[0]
        slope = Vector((0.0, ty - by, tz - bz)).normalized()
        out = Vector((1.0, 0.0, 0.0)).cross(slope) * 0.004      # towards the player
        corners = [Vector((-width * 0.5, by, bz)) + out, Vector((width * 0.5, by, bz)) + out,
                   Vector((width * 0.5, ty, tz)) + out, Vector((-width * 0.5, ty, tz)) + out]
        kit.add("Emissive", atlas_quad(rect, corners), base, "M_Screen", smooth=False)
        return base @ ((corners[0] + corners[2]) * 0.5)

    screen_center = panel_quad("arcade_screen", (-0.46, 1.52), (-0.56, 1.06), 0.36, (0.04, 0.96))
    marquee_center = panel_quad("arcade_marquee", (-0.56, 1.80), (-0.60, 1.58), 0.60, (0.08, 0.92))

    # Controls on the sloped panel.
    def on_panel(x: float, y: float, lift: float) -> Matrix:
        z = 1.06 + (y + 0.56) / (-0.22) * (-0.07)
        return base @ place((x, y, z + lift), rot_x_deg=-17.6)

    kit.paint("Detail", mk.cylinder(0.008, 0.07, 8), on_panel(-0.15, -0.67, 0.035), (0.75, 0.75, 0.78), "M_Gloss")
    kit.paint("Detail", mk.lathe([(0.0, -0.024), (0.017, -0.017), (0.024, 0.0), (0.017, 0.017), (0.0, 0.024)], 12), on_panel(-0.15, -0.67, 0.085),
              (0.85, 0.12, 0.12), "M_Gloss")
    for i, color in enumerate(((0.95, 0.80, 0.15), (0.20, 0.75, 0.90), (0.90, 0.25, 0.55), (0.35, 0.85, 0.35))):
        kit.paint("Detail", mk.cylinder(0.019, 0.014, 12, 0.004), on_panel(0.02 + 0.062 * i, -0.66 - 0.02 * (i % 2), 0.006), color, "M_Gloss")
    return [{"position": tuple(screen_center + Vector((0.0, -0.3, 0.0)))}, {"position": tuple(marquee_center)}]


def build_couch(kit: Kit) -> None:
    c = L.COUCH
    w, d = c["width"], c["depth"]
    base = wall_matrix("south", c["center_x"], 0.0, 0.02)
    body, cushion, pillow = (0.11, 0.29, 0.31), (0.14, 0.36, 0.38), (0.86, 0.62, 0.16)
    for sx in (-1.0, 1.0):
        for y in (-0.08, -d + 0.08):
            kit.wood("Furniture", (0.06, 0.06, 0.07), base @ place((sx * (w * 0.5 - 0.08), y, 0.035)), color=L.WOOD_TINT_DARK)
        kit.paint("Furniture", mk.box(0.18, d, 0.54, 0.06, 4), base @ place((sx * (w * 0.5 - 0.09), -d * 0.5, 0.06 + 0.27)), body)
    kit.paint("Furniture", mk.box(w - 0.30, d, 0.22, 0.03, 3), base @ place((0.0, -d * 0.5, 0.06 + 0.11)), body)
    kit.paint("Furniture", mk.box(w - 0.34, 0.24, 0.56, 0.07, 4), base @ place((0.0, -0.13, 0.28 + 0.26), rot_x_deg=6.0), body)
    inner = w - 0.36
    for sx in (-1.0, 1.0):
        kit.paint("Furniture", mk.box(inner * 0.5 - 0.012, d - 0.27, 0.16, 0.05, 4), base @ place((sx * inner * 0.25, -0.26 - (d - 0.27) * 0.5, 0.28 + 0.07)), cushion)
        kit.paint("Furniture", mk.box(inner * 0.5 - 0.012, 0.16, 0.36, 0.06, 4), base @ place((sx * inner * 0.25, -0.31, 0.28 + 0.14 + 0.19), rot_x_deg=12.0), cushion)
    kit.paint("Furniture", mk.box(0.36, 0.12, 0.36, 0.05, 4), base @ place((-inner * 0.5 + 0.20, -0.45, 0.62), rot_x_deg=20.0, rot_z_deg=-18.0), pillow)


# ----------------------------------------------------------------------------------------------
# Lamp, neon, fairy lights
# ----------------------------------------------------------------------------------------------

def build_pendant(kit: Kit) -> None:
    top, bottom, radius = L.LAMP_SHADE_TOP_Z, L.LAMP_SHADE_BOTTOM_Z, L.LAMP_SHADE_RADIUS
    beam_bottom = L.HEIGHT - L.BEAM_SIZE[1]
    kit.paint("Detail", mk.cylinder(0.045, 0.02, 16, 0.004), place((0.0, 0.0, beam_bottom - 0.01)), (0.10, 0.10, 0.11), "M_Gloss")
    kit.add("Emissive", mk.tube([(0.0, 0.0, beam_bottom - 0.02), (0.0, 0.0, top + 0.03)], 0.006, 6), IDENTITY, "M_Wire", (0.05, 0.05, 0.05))
    outer = mk.lathe([(0.0, top + 0.045), (0.035, top + 0.04), (0.055, top + 0.005), (radius - 0.01, bottom + 0.016), (radius, bottom + 0.004),
                      (radius + 0.004, bottom)], 36)
    kit.paint("Furniture", outer, IDENTITY, (0.09, 0.27, 0.20), "M_Gloss")
    inner = mk.lathe([(radius + 0.003, bottom), (radius - 0.008, bottom + 0.012), (0.05, top - 0.004), (0.0, top - 0.002)], 36)
    bmesh.ops.reverse_faces(inner, faces=inner.faces[:])
    lining = kit.add("Emissive", inner, IDENTITY, "M_EmitKey", (0.62, 0.45, 0.26)).data
    # brightest next to the bulb and darker towards the rim, so the lining does not read as a flat disc
    rim, crown = mk.linear_color((0.30, 0.20, 0.11)), mk.linear_color((0.68, 0.52, 0.32))
    colors = lining.color_attributes[mk.COLOR_NAME].data
    for loop in lining.loops:
        t = min(max((lining.vertices[loop.vertex_index].co.z - bottom) / (top - bottom), 0.0), 1.0)
        colors[loop.index].color = [a + (b - a) * t for a, b in zip(rim, crown)]
    r = 0.042
    bulb = mk.lathe([(r * math.sin(math.pi * i / 8.0), -r * math.cos(math.pi * i / 8.0)) for i in range(9)], 16)
    kit.add("Emissive", bulb, place((0.0, 0.0, bottom + 0.075)), "M_EmitKey", (1.0, 0.92, 0.74))
    kit.paint("Detail", mk.cylinder(0.02, 0.05, 10), place((0.0, 0.0, bottom + 0.14)), (0.12, 0.12, 0.12), "M_Gloss")


def _shape_points(kind: str, height: float) -> List[List[Tuple[float, float]]]:
    """Closed outlines (x, z) of a neon shape, centred, `height` tall."""
    if kind == "heart":
        pts = []
        for i in range(48):
            t = 2.0 * math.pi * i / 48.0
            pts.append((16.0 * math.sin(t) ** 3, 13.0 * math.cos(t) - 5.0 * math.cos(2 * t) - 2.0 * math.cos(3 * t) - math.cos(4 * t)))
        outlines = [pts]
    elif kind == "spade":
        pts = []
        for i in range(48):
            t = 2.0 * math.pi * i / 48.0
            pts.append((16.0 * math.sin(t) ** 3, -(13.0 * math.cos(t) - 5.0 * math.cos(2 * t) - 2.0 * math.cos(3 * t) - math.cos(4 * t)) + 5.0))
        outlines = [pts, [(-6.0, -18.0), (0.0, -8.5), (6.0, -18.0)]]
    elif kind == "star":
        pts = []
        for i in range(10):
            radius = 1.0 if i % 2 == 0 else 0.42
            a = math.pi * 0.5 + math.pi * i / 5.0
            pts.append((radius * math.cos(a), radius * math.sin(a)))
        outlines = [pts]
    else:
        raise ValueError(kind)
    zs = [p[1] for o in outlines for p in o]
    xs = [p[0] for o in outlines for p in o]
    scale = height / (max(zs) - min(zs))
    cx, cz = (max(xs) + min(xs)) * 0.5, (max(zs) + min(zs)) * 0.5
    return [[((x - cx) * scale, (z - cz) * scale) for x, z in o] for o in outlines]


def _text_outline_bm(text: str, height: float, radius: float) -> bmesh.types.BMesh:
    """Letter outlines as tubes, in the local XZ plane facing -Y, centred, `height` tall."""
    curve = bpy.data.curves.new("NeonText", "FONT")
    curve.body = text
    curve.align_x = "CENTER"
    curve.fill_mode = "NONE"
    curve.resolution_u = 3
    curve.space_character = 1.18
    obj = bpy.data.objects.new("NeonText", curve)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    outline_mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
    # The evaluated text without fill is a set of edge loops: walk them and sweep tubes.
    source = bmesh.new()
    source.from_mesh(outline_mesh)
    zs = [v.co.y for v in source.verts]
    xs = [v.co.x for v in source.verts]
    scale = height / (max(zs) - min(zs))
    cx, cz = (max(xs) + min(xs)) * 0.5, (max(zs) + min(zs)) * 0.5
    result = bmesh.new()
    result.loops.layers.uv.new(mk.UV_NAME)
    visited = set()
    for start in source.verts:
        if start.index in visited or len(start.link_edges) != 2:
            continue
        loop_pts = []
        vert, previous = start, None
        while vert.index not in visited:
            visited.add(vert.index)
            loop_pts.append(((vert.co.x - cx) * scale, 0.0, (vert.co.y - cz) * scale))
            options = [e.other_vert(vert) for e in vert.link_edges if e.other_vert(vert) is not previous]
            previous, vert = vert, options[0]
        if len(loop_pts) >= 3:
            piece = mk.tube(loop_pts, radius, 6, closed=True)
            temp = bpy.data.meshes.new("tmp")
            piece.to_mesh(temp)
            piece.free()
            result.from_mesh(temp)
            bpy.data.meshes.remove(temp)
    source.free()
    bpy.data.objects.remove(obj)
    bpy.data.meshes.remove(outline_mesh)
    bpy.data.curves.remove(curve)
    return result


def build_neon(kit: Kit) -> List[Dict[str, Any]]:
    """Neon signs; returns their centres for the fill lights."""
    info = []
    r = L.NEON_TUBE_RADIUS
    for sign in L.NEON_SIGNS:
        matrix = wall_matrix(sign["wall"], sign["along"], sign["z"], 0.045)
        if sign["kind"] == "text":
            bm = _text_outline_bm(sign["text"], sign["height"], r)
            kit.add("Emissive", bm, matrix, "M_EmitNeon", sign["color"])
        elif sign["kind"] == "line":
            half = sign["width"] * 0.5
            kit.add("Emissive", mk.tube([(-half, 0.0, 0.0), (half, 0.0, 0.0)], r, 6), matrix, "M_EmitNeon", sign["color"])
        else:
            for outline in _shape_points(sign["kind"], sign["height"]):
                kit.add("Emissive", mk.tube([(x, 0.0, z) for x, z in outline], r, 6, closed=True), matrix, "M_EmitNeon", sign["color"])
        info.append({"id": sign["id"], "position": L.wall_point(sign["wall"], sign["along"], sign["z"], 0.30),
                     "color": sign["color"], "fill_energy": sign["fill_energy"]})
    return info


def fairy_path() -> List[Vector]:
    """Closed polyline around the room: hooks at regular spacing, the wire sags between them."""
    x, y = L.HALF_X - L.FAIRY_INSET, L.HALF_Y - L.FAIRY_INSET
    corners = [Vector((-x, -y, L.FAIRY_Z)), Vector((x, -y, L.FAIRY_Z)), Vector((x, y, L.FAIRY_Z)), Vector((-x, y, L.FAIRY_Z))]
    points: List[Vector] = []
    for i in range(4):
        a, b = corners[i], corners[(i + 1) % 4]
        spans = max(int(round((b - a).length / L.FAIRY_HOOK_SPACING)), 1)
        for s in range(spans):
            p0 = a.lerp(b, s / spans)
            p1 = a.lerp(b, (s + 1) / spans)
            for k in range(8):
                t = k / 8.0
                p = p0.lerp(p1, t)
                p.z -= L.FAIRY_SAG * 4.0 * t * (1.0 - t)
                points.append(p)
    return points


def build_fairy_lights(kit: Kit) -> List[Vector]:
    """Wire and bulbs; returns the bulb positions."""
    path = fairy_path()
    kit.add("Fairy", mk.tube(path, 0.0035, 4, closed=True), IDENTITY, "M_Wire", (0.04, 0.035, 0.03))
    # Bulbs at regular arc length.
    bulbs: List[Vector] = []
    carried = 0.0
    for i in range(len(path)):
        a, b = path[i], path[(i + 1) % len(path)]
        length = (b - a).length
        while carried < length:
            bulbs.append(a.lerp(b, carried / length))
            carried += L.FAIRY_BULB_SPACING
        carried -= length
    profile = [(0.0, -0.004), (0.007, -0.008), (0.0125, -0.022), (0.009, -0.036), (0.0, -0.042)]
    segments = 6
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    for center in bulbs:
        rings = []
        for radius, z in profile:
            if radius == 0.0:
                rings.append([bm.verts.new(center + Vector((0.0, 0.0, z)))])
            else:
                rings.append([bm.verts.new(center + Vector((radius * math.cos(2 * math.pi * k / segments),
                                                             radius * math.sin(2 * math.pi * k / segments), z))) for k in range(segments)])
        for ra, rb in zip(rings[:-1], rings[1:]):
            for k in range(segments):
                j = (k + 1) % segments
                if len(ra) == 1:
                    bm.faces.new((ra[0], rb[k], rb[j]))
                elif len(rb) == 1:
                    bm.faces.new((ra[j], ra[k], rb[0]))
                else:
                    bm.faces.new((ra[j], ra[k], rb[k], rb[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    kit.add("Fairy", bm, IDENTITY, "M_EmitBulb", L.WARM_BULB)
    return bulbs


def build_all(kit: Kit) -> Dict[str, Any]:
    """Build every piece. Returns what the lighting and export steps need."""
    build_shell(kit)
    build_table(kit)
    build_seating(kit)
    build_shelf_unit(kit)
    crt_screens = build_desk(kit)
    arcade_screens = build_arcade(kit)
    build_couch(kit)
    build_pendant(kit)
    neon = build_neon(kit)
    bulbs = build_fairy_lights(kit)
    return {"crt_screens": crt_screens, "arcade_screens": arcade_screens, "neon": neon, "bulbs": bulbs}
