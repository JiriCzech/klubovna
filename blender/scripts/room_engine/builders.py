"""Clubhouse geometry: shell, furniture and dressing. Everything is built from `layout.py` data.

Groups (one exported object each):
    Shell      walls, floor, ceiling, beams, trim, door frame, porch, window, rugs, hearth, posters  (lightmapped, casts no shadow)
    Furniture  table, chairs, shelves, desk, arcade, couch, stove, lamp shade       (lightmapped, casts shadows)
    Detail     games on the shelf, monitors, buttons and other small things (lightmapped at low density, casts shadows)
    Emissive   neon tubes, screens, lamp bulbs and shades, fire, cord     (unlit)
    Fairy      fairy light wire and bulbs                                 (unlit, hidden while baking)
    Backdrop   the night outside the window and the door, snow outside    (unlit, hidden while baking)
    Prop_*     loose things the game moves: see `props.py`                (not lightmapped, hidden while baking)

Wall-mounted things are built in a local frame that stands against the north wall: X to the right,
Z up, the wall at Y = 0 and the front facing -Y. `wall_matrix()` puts them on any wall.
"""

import math
import random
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


def _board(kit: Kit, rng: random.Random, size: Sequence[float], matrix: Matrix, color: Color, bevel: float = 0.006,
           material: str = "M_Wood", group: str = "Shell") -> bpy.types.Object:
    """`Kit.wood` with its own random numbers: a new board does not move the grain of everything built after it."""
    bm = mk.box(size[0], size[1], size[2], bevel)
    mk.uv_grain(bm, 1.0, max(range(3), key=lambda a: size[a]), (rng.random(), rng.random()))
    return kit.add(group, bm, matrix, material, color)


def shade(color: Color, factor: float) -> Color:
    return (min(color[0] * factor, 1.0), min(color[1] * factor, 1.0), min(color[2] * factor, 1.0))


# ----------------------------------------------------------------------------------------------
# Shell
# ----------------------------------------------------------------------------------------------

def _wall_rect(wall: str, a0: float, a1: float, z0: float, z1: float) -> List[Tuple[float, float, float]]:
    """Corners of a wall rectangle (`a` runs along the wall), wound to face into the room."""
    if wall in ("south", "east"):
        a0, a1 = a1, a0
    return [L.wall_point(wall, a0, z0, 0.0), L.wall_point(wall, a1, z0, 0.0), L.wall_point(wall, a1, z1, 0.0), L.wall_point(wall, a0, z1, 0.0)]


def _wall_piece(kit: Kit, wall: str, a0: float, a1: float, z0: float, z1: float, material: str, color: Color = mk.WHITE) -> None:
    corners = _wall_rect(wall, a0, a1, z0, z1)
    horizontal = 0 if wall in ("north", "south") else 1
    phase = 0.29 * ("north", "south", "east", "west").index(wall)
    if material == "M_Wallpaper":
        uvs = [(c[horizontal] / L.WALLPAPER_TILE, c[2] / L.WALLPAPER_TILE) for c in corners]
    else:       # panelling: the boards stand upright, so the plank texture is turned
        uvs = [(c[2] / L.PLANK_TILE + phase, c[horizontal] / L.PLANK_TILE + phase) for c in corners]
    kit.add("Shell", mk.quad(corners, uvs), IDENTITY, material, color, smooth=False)


def build_shell(kit: Kit) -> None:
    hx, hy, h, t = L.HALF_X, L.HALF_Y, L.HEIGHT, L.PLANK_TILE
    # Floor boards run north-south, ceiling boards too (across the beams).
    floor = [(-hx, -hy, 0.0), (hx, -hy, 0.0), (hx, hy, 0.0), (-hx, hy, 0.0)]
    kit.add("Shell", mk.quad(floor, [(c[1] / t, c[0] / t) for c in floor]), IDENTITY, "M_FloorPlanks", smooth=False)
    ceiling = [(-hx, hy, h), (hx, hy, h), (hx, -hy, h), (-hx, -hy, h)]
    kit.add("Shell", mk.quad(ceiling, [(c[1] / t + 0.37, c[0] / t + 0.21) for c in ceiling]), IDENTITY, "M_WallPlanks",
            L.CEILING_TINT, smooth=False)

    # Walls: wood panelling below, wallpaper above. Holes for the window (east) and the door (south).
    win = L.WINDOW
    w0, w1 = win["center_y"] - win["width"] * 0.5, win["center_y"] + win["width"] * 0.5
    door = L.DOOR
    d0, d1 = door["center_x"] - door["width"] * 0.5, door["center_x"] + door["width"] * 0.5
    own = random.Random(733)        # boards that came with the door opening
    for wall, half in (("north", hx), ("south", hx), ("east", hy), ("west", hy)):
        if wall == "south":
            for a0, a1 in ((-half, d0), (d1, half)):
                _wall_piece(kit, wall, a0, a1, 0.0, L.WAINSCOT_Z, "M_WallPlanks", L.WAINSCOT_TINT)
                _wall_piece(kit, wall, a0, a1, L.WAINSCOT_Z, h, "M_Wallpaper")
            _wall_piece(kit, wall, d0, d1, door["height"], h, "M_Wallpaper")
            continue
        _wall_piece(kit, wall, -half, half, 0.0, L.WAINSCOT_Z, "M_WallPlanks", L.WAINSCOT_TINT)
        if wall != "east":
            _wall_piece(kit, wall, -half, half, L.WAINSCOT_Z, h, "M_Wallpaper")
            continue
        _wall_piece(kit, wall, -half, w0, L.WAINSCOT_Z, h, "M_Wallpaper")
        _wall_piece(kit, wall, w1, half, L.WAINSCOT_Z, h, "M_Wallpaper")
        _wall_piece(kit, wall, w0, w1, L.WAINSCOT_Z, win["sill_z"], "M_Wallpaper")
        _wall_piece(kit, wall, w0, w1, win["top_z"], h, "M_Wallpaper")

    # Beams, corner posts and trim (skirting, panelling rail, cornice).
    for y in L.BEAM_Y:
        kit.wood("Shell", (2.0 * hx, L.BEAM_SIZE[0], L.BEAM_SIZE[1]), place((0.0, y, h - L.BEAM_SIZE[1] * 0.5)),
                 color=L.WOOD_TINT_BEAM, bevel=0.012)
    p = L.POST
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            kit.wood("Shell", (p, p, h), place((sx * (hx - p * 0.5), sy * (hy - p * 0.5), h * 0.5)), color=L.WOOD_TINT_BEAM, bevel=0.01)
    casing = door["width"] * 0.5 + 0.095        # outer edge of the door casing, from the door's centre
    for z, height, depth in ((0.045, 0.09, 0.018), (L.WAINSCOT_Z, 0.055, 0.03), (h - 0.035, 0.07, 0.018)):
        for sy in (-1.0, 1.0):
            if sy < 0.0 and z < door["height"]:
                # South wall: the skirting and the rail stop at the door casing.
                west, east = (-hx + p, door["center_x"] - casing), (door["center_x"] + casing, hx - p)
                kit.wood("Shell", (west[1] - west[0], depth, height), place(((west[0] + west[1]) * 0.5, sy * (hy - depth * 0.5), z)),
                         color=L.WOOD_TINT_TRIM, bevel=0.004)
                _board(kit, own, (east[1] - east[0], depth, height), place(((east[0] + east[1]) * 0.5, sy * (hy - depth * 0.5), z)),
                       L.WOOD_TINT_TRIM, 0.004)
                continue
            kit.wood("Shell", (2.0 * hx - 2.0 * p, depth, height), place((0.0, sy * (hy - depth * 0.5), z)), color=L.WOOD_TINT_TRIM, bevel=0.004)
        for sx in (-1.0, 1.0):
            kit.wood("Shell", (depth, 2.0 * hy - 2.0 * p, height), place((sx * (hx - depth * 0.5), 0.0, z)), color=L.WOOD_TINT_TRIM, bevel=0.004)

    # Door (south wall): casing, linings through the wall and a threshold. The leaf is a loose prop
    # (`props.py`) that the game opens. Outside: a porch of boards, open to the south.
    frame = wall_matrix("south", door["center_x"])     # local: X along the wall, -Y into the room, +Y outside
    dw, dh, reveal = door["width"], door["height"], door["reveal"]
    kit.rand_offset()       # the leaf used to be built here: everything after it keeps its random numbers
    for sx in (-1.0, 1.0):
        kit.wood("Shell", (0.09, 0.07, dh + 0.05), frame @ place((sx * (dw * 0.5 + 0.05), -0.035, (dh + 0.05) * 0.5)), color=L.WOOD_TINT_BEAM)
    kit.wood("Shell", (dw + 0.28, 0.07, 0.10), frame @ place((0.0, -0.035, dh + 0.05)), color=L.WOOD_TINT_BEAM)
    for sx in (-1.0, 1.0):
        _board(kit, own, (0.03, reveal, dh), frame @ place((sx * (dw * 0.5 + 0.015), reveal * 0.5, dh * 0.5)), L.WOOD_TINT_TRIM, 0.003)
    _board(kit, own, (dw + 0.06, reveal, 0.03), frame @ place((0.0, reveal * 0.5, dh + 0.015)), L.WOOD_TINT_TRIM, 0.003)
    _board(kit, own, (dw, reveal, 0.012), frame @ place((0.0, reveal * 0.5, 0.006)), L.WOOD_TINT_DARK, 0.002)
    build_porch(kit, frame)

    # Framed posters.
    for poster in L.POSTERS:
        w = poster["width"]
        ph = w * L.POSTER_ASPECT
        corners = [(-w * 0.5, 0.0, -ph * 0.5), (w * 0.5, 0.0, -ph * 0.5), (w * 0.5, 0.0, ph * 0.5), (-w * 0.5, 0.0, ph * 0.5)]
        kit.add("Shell", atlas_quad(poster["rect"], corners),
                wall_matrix(poster["wall"], poster["along"], poster["z"], 0.004, poster["tilt"]), "M_Poster", smooth=False)
        frame = wall_matrix(poster["wall"], poster["along"], poster["z"], 0.0, poster["tilt"])
        rim = 0.032
        for sz in (-1.0, 1.0):
            kit.wood("Shell", (w + 2.0 * rim, 0.02, rim), frame @ place((0.0, -0.01, sz * (ph + rim) * 0.5)), color=L.WOOD_TINT_FRAME, bevel=0.004)
        for sx in (-1.0, 1.0):
            kit.wood("Shell", (rim, 0.02, ph), frame @ place((sx * (w + rim) * 0.5, -0.01, 0.0)), color=L.WOOD_TINT_FRAME, bevel=0.004)


def build_porch(kit: Kit, frame: Matrix) -> None:
    """Outside the door (`frame`: the door's wall frame, +Y outside): floor, sides and roof of boards, open
    to the south; snow from there to the night picture. Seen only through the open door."""
    door = L.DOOR
    pw, pd, ph = door["porch"]
    t = L.PLANK_TILE
    x0, x1, y0, y1 = -pw * 0.5, pw * 0.5, door["reveal"], door["reveal"] + pd
    faces = [
        # floor (boards run outwards), roof (boards run across), the two sides (boards stand upright)
        ([(x0, y0, 0.0), (x1, y0, 0.0), (x1, y1, 0.0), (x0, y1, 0.0)], lambda c: (c[1] / t, c[0] / t), L.WOOD_TINT_DARK),
        ([(x0, y0, ph), (x0, y1, ph), (x1, y1, ph), (x1, y0, ph)], lambda c: (c[0] / t + 0.4, c[1] / t), L.WOOD_TINT_BEAM),
        ([(x1, y1, 0.0), (x1, y0, 0.0), (x1, y0, ph), (x1, y1, ph)], lambda c: (c[2] / t + 0.2, c[1] / t), L.WAINSCOT_TINT),
        ([(x0, y0, 0.0), (x0, y1, 0.0), (x0, y1, ph), (x0, y0, ph)], lambda c: (c[2] / t + 0.6, c[1] / t), L.WAINSCOT_TINT),
    ]
    for corners, uv, tint in faces:
        kit.add("Shell", mk.quad(corners, [uv(c) for c in corners]), frame, "M_WallPlanks", tint, smooth=False)
    # Snow blown onto the floor boards (which carry the walking): the bake leaves the porch dark, so without
    # it the floor is a black hole under the night picture. A little darker than the snow outside.
    u0, vt, u1, vb = atlas_uv("snow")
    dusting = [(x0, y0, 0.004), (x1, y0, 0.004), (x1, y1, 0.004), (x0, y1, 0.004)]
    kit.add("Backdrop", mk.quad(dusting, [(u0, vb), (u1, vb), (u1, vt), (u0, vt)]), frame, "M_Backdrop", (0.55, 0.55, 0.60), smooth=False)
    # A beam along the roof's open edge and a post at each front corner.
    rng = random.Random(737)
    _board(kit, rng, (pw, 0.10, 0.12), frame @ place((0.0, y1 - 0.05, ph - 0.06)), L.WOOD_TINT_BEAM, 0.008)
    for sx in (-1.0, 1.0):
        _board(kit, rng, (0.10, 0.10, ph - 0.12), frame @ place((sx * (pw * 0.5 - 0.05), y1 - 0.05, (ph - 0.12) * 0.5)), L.WOOD_TINT_BEAM, 0.008)
    # Snow up to the night picture.
    far = door["reveal"] + door["outside"]
    snow = [(-3.5, y1, -0.005), (3.5, y1, -0.005), (3.5, far, -0.005), (-3.5, far, -0.005)]
    kit.add("Backdrop", mk.quad(snow, [(u0, vb), (u1, vb), (u1, vt), (u0, vt)]), frame, "M_Backdrop", smooth=False)
    bw, bh = 6.4, 3.2
    night = [(-bw * 0.5, far, -0.5), (bw * 0.5, far, -0.5), (bw * 0.5, far, bh - 0.5), (-bw * 0.5, far, bh - 0.5)]
    kit.add("Backdrop", atlas_quad("night", night), frame, "M_Backdrop", smooth=False)


def build_window(kit: Kit) -> None:
    """Window in the east wall: reveal, sash with glazing bars, sill, curtains and the night outside."""
    win = L.WINDOW
    w, sill, top, reveal = win["width"], win["sill_z"], win["top_z"], win["reveal"]
    height = top - sill
    mid = (sill + top) * 0.5
    base = wall_matrix("east", win["center_y"])      # local: X along the wall, -Y into the room, +Y outside
    for sx in (-1.0, 1.0):
        kit.wood("Shell", (0.03, reveal, height), base @ place((sx * (w * 0.5 + 0.015), reveal * 0.5, mid)), color=L.WOOD_TINT_TRIM, bevel=0.003)
        kit.wood("Shell", (0.075, 0.022, height + 0.15), base @ place((sx * (w * 0.5 + 0.0375), -0.011, mid)), color=L.WOOD_TINT_BEAM, bevel=0.004)
    kit.wood("Shell", (w + 0.06, reveal, 0.03), base @ place((0.0, reveal * 0.5, top + 0.015)), color=L.WOOD_TINT_TRIM, bevel=0.003)
    kit.wood("Shell", (w + 0.15, 0.022, 0.075), base @ place((0.0, -0.011, top + 0.0375)), color=L.WOOD_TINT_BEAM, bevel=0.004)
    # The sill stands only a little proud of the casing, so the curtains hang clear in front of it.
    sill_out = win["sill_out"]
    kit.wood("Shell", (w + 0.20, reveal + sill_out, 0.035), base @ place((0.0, (reveal - sill_out) * 0.5, sill - 0.0175)), color=L.WOOD_TINT_FURNITURE, bevel=0.006)
    # Sash: outer frame and glazing bars (two columns, three rows).
    y = reveal - 0.045
    cream = (0.80, 0.74, 0.62)
    for sx in (-1.0, 1.0):
        kit.paint("Shell", mk.box(0.045, 0.035, height, 0.004), base @ place((sx * (w * 0.5 - 0.0225), y, mid)), cream)
    for sz in (-1.0, 1.0):
        kit.paint("Shell", mk.box(w - 0.09, 0.035, 0.045, 0.004), base @ place((0.0, y, mid + sz * (height * 0.5 - 0.0225))), cream)
    kit.paint("Shell", mk.box(0.03, 0.03, height - 0.09, 0.003), base @ place((0.0, y, mid)), cream)
    for fraction in (1.0 / 3.0, 2.0 / 3.0):
        kit.paint("Shell", mk.box(w - 0.09, 0.03, 0.03, 0.003), base @ place((0.0, y, sill + height * fraction)), cream)
    # The night outside: far enough for parallax when the player moves.
    bw, bh = 6.4, 3.2
    backdrop = [(-bw * 0.5, reveal + 2.0, -0.5), (bw * 0.5, reveal + 2.0, -0.5), (bw * 0.5, reveal + 2.0, bh - 0.5), (-bw * 0.5, reveal + 2.0, bh - 0.5)]
    kit.add("Backdrop", atlas_quad("night", backdrop), base, "M_Backdrop", smooth=False)

    # Curtain rod on two brackets. The curtains themselves are loose props (`props.py`): the game draws them.
    rod_z = top + win["rod_rise"]
    rod_y = -win["rod_out"]         # folds are 28 mm deep: the cloth stays 2 cm in front of the sill
    kit.paint("Detail", mk.tube([(-w * 0.5 - 0.30, rod_y, rod_z), (w * 0.5 + 0.30, rod_y, rod_z)], 0.011, 8), base, (0.42, 0.33, 0.16), "M_Gloss")
    for sx in (-1.0, 1.0):
        kit.paint("Detail", mk.tube([(sx * (w * 0.5 + 0.20), 0.0, rod_z), (sx * (w * 0.5 + 0.20), rod_y, rod_z)], 0.007, 6), base, (0.42, 0.33, 0.16), "M_Gloss")
        kit.paint("Detail", mk.lathe([(0.0, -0.022), (0.016, -0.016), (0.022, 0.0), (0.016, 0.016), (0.0, 0.022)], 10),
                  base @ place((sx * (w * 0.5 + 0.31), rod_y, rod_z)), (0.42, 0.33, 0.16), "M_Gloss")
    # A plant on the sill.
    pot = base @ place((0.36, 0.03, sill))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.045, 0.0), (0.062, 0.10), (0.066, 0.10), (0.066, 0.115), (0.052, 0.115), (0.0, 0.105)], 14), pot, (0.62, 0.33, 0.20))
    for i in range(7):
        angle = i * 360.0 / 7.0 + kit.rng.uniform(-14.0, 14.0)
        lean = kit.rng.uniform(18.0, 46.0)
        leaf = mk.lathe([(0.0, 0.0), (0.016, 0.05), (0.02, 0.11), (0.012, 0.17), (0.0, 0.21)], 6)
        bmesh.ops.scale(leaf, vec=Vector((1.0, 0.35, kit.rng.uniform(0.8, 1.25))), verts=leaf.verts)
        kit.paint("Detail", leaf, pot @ place((0.0, 0.0, 0.10), rot_z_deg=angle, rot_y_deg=lean), (0.20, kit.rng.uniform(0.40, 0.52), 0.22))


def build_rugs(kit: Kit) -> None:
    rug = L.RUG
    sx, sy = rug["size"]
    thick = rug["thickness"]
    base = place((rug["center"][0], rug["center"][1], 0.0), rot_z_deg=rug["rot_z_deg"])
    body = mk.box(sx, sy, thick, 0.003, 1)
    uv_layer = body.loops.layers.uv[mk.UV_NAME]
    for face in body.faces:
        for loop in face.loops:
            loop[uv_layer].uv = (0.5 + loop.vert.co.x / sx, 0.5 + loop.vert.co.y / sy)
    kit.add("Shell", body, base @ place((0.0, 0.0, thick * 0.5)), "M_Rug")
    # Fringe on the two short ends: the warp threads, knotted in small bundles. Own random numbers,
    # so the rest of the room does not change with the number of tassels.
    rng = random.Random(411)
    step = 0.03
    count = int(sy / step)
    for end in (-1.0, 1.0):
        for i in range(count):
            length = rng.uniform(0.05, 0.075)
            y = -sy * 0.5 + (sy - count * step) * 0.5 + step * (i + 0.5)
            kit.paint("Detail", mk.box(length, 0.013, 0.004, 0.0),
                      base @ place((end * (sx * 0.5 + length * 0.5 - 0.006), y, 0.0025), rot_z_deg=rng.uniform(-10.0, 10.0)),
                      shade(rug["fringe"], rng.uniform(0.9, 1.05)))

    small = L.RUG_SMALL
    small = L.RUG_SMALL
    sx, sy = small["size"]
    runner = mk.box(sx, sy, small["thickness"], 0.003, 1)
    uv_layer = runner.loops.layers.uv[mk.UV_NAME]
    for face in runner.faces:
        for loop in face.loops:
            loop[uv_layer].uv = (0.5 + loop.vert.co.y / sy, 0.5 + loop.vert.co.x / sx)
    kit.add("Shell", runner, place((small["center"][0], small["center"][1], small["thickness"] * 0.5), rot_z_deg=-3.0), "M_RugSmall")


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

def _print_uv(name: str, title_only: bool = False) -> Tuple[float, float, float, float]:
    """(u0, v_top, u1, v_bottom) of a printed cover in Blender UV space; `title_only` = just its title band."""
    x, y, w, h = L.ATLAS_RECTS[name]
    s = float(L.ATLAS_SIZE)
    top = y + h - L.GAME_TITLE_BAND if title_only else y
    return (x / s, 1.0 - top / s, (x + w) / s, 1.0 - (y + h) / s)


def _printed(kit: Kit, matrix: Matrix, corners: Sequence[Sequence[float]], uv: Tuple[float, float, float, float]) -> None:
    """A printed face; corners = bottom-left, bottom-right, top-right, top-left seen from the front."""
    u0, vt, u1, vb = uv
    kit.add("Detail", mk.quad(corners, [(u0, vb), (u1, vb), (u1, vt), (u0, vt)]), matrix, "M_Poster", smooth=False)


def _game_box(kit: Kit, matrix: Matrix, name: str, side: Color, size: Sequence[float] = L.GAME_BOX) -> None:
    """Board game box lying flat: local origin = centre of its underside, cover up, title side at -Y.

    A lid over a slightly smaller base (the base shows as a darker line under the lid), the printed
    cover on top and the title on the front side.
    """
    w, d, h = size
    lid = h * 0.85
    kit.paint("Detail", mk.box(w - 0.006, d - 0.006, h - 0.004, 0.002, 1), matrix @ place((0.0, 0.0, (h - 0.004) * 0.5)), shade(side, 0.6))
    kit.paint("Detail", mk.box(w, d, lid, 0.003, 1), matrix @ place((0.0, 0.0, h - lid * 0.5)), side)
    m, top, front = 0.004, h + 0.0008, -d * 0.5 - 0.0008
    _printed(kit, matrix, [(-w * 0.5 + m, -d * 0.5 + m, top), (w * 0.5 - m, -d * 0.5 + m, top),
                           (w * 0.5 - m, d * 0.5 - m, top), (-w * 0.5 + m, d * 0.5 - m, top)], _print_uv(name))
    _printed(kit, matrix, [(-w * 0.5 + m, front, h - lid + m), (w * 0.5 - m, front, h - lid + m),
                           (w * 0.5 - m, front, h - m), (-w * 0.5 + m, front, h - m)], _print_uv(name, True))


def _game(kit: Kit, matrix: Matrix, index: int) -> None:
    _game_box(kit, matrix, "game_%d" % index, L.GAME_SIDES[index])


def _games_lying(kit: Kit, cubby: Matrix, games: Sequence[int], turns: Sequence[float]) -> float:
    """A stack of games lying on each other, each turned a little. Returns the height of the stack."""
    z = 0.0
    for index, turn in zip(games, turns):
        _game(kit, cubby @ place((0.012 * turn, -0.03, z), rot_z_deg=turn), index)
        z += L.GAME_BOX[2]
    return z


def _games_upright(kit: Kit, cubby: Matrix, x0: float, games: Sequence[int], lean_last_deg: float = 0.0) -> float:
    """Games standing on their side like books, titles to the front, from `x0` to the right.
    The last one may lean on its neighbours. Returns the x where the row ends."""
    w, _d, h = L.GAME_BOX
    x = x0
    for i, index in enumerate(games):
        lean = lean_last_deg if i == len(games) - 1 else 0.0
        x += w * math.sin(math.radians(lean))                 # room for the top of a leaning box
        _game(kit, cubby @ place((x, -0.03, 0.0), rot_y_deg=-lean) @ place((h, 0.0, w * 0.5), rot_y_deg=-90.0), index)
        x += h + 0.002
    return x


def _game_displayed(kit: Kit, cubby: Matrix, x: float, index: int) -> None:
    """One game standing face out, leaning back on a small wooden block."""
    _w, d, h = L.GAME_BOX
    _game(kit, cubby @ place((x, -0.045, 0.0), rot_x_deg=-9.0) @ place((0.0, 0.0, d * 0.5), rot_x_deg=90.0), index)
    kit.wood("Detail", (0.12, 0.05, 0.12), cubby @ place((x, 0.012, 0.06)), color=L.WOOD_TINT_DARK, bevel=0.004)


def _chess_set(kit: Kit, cubby: Matrix) -> None:
    """A chess board with a game left half played."""
    side, thick = 0.30, 0.016
    board = cubby @ place((0.0, -0.02, 0.0), rot_z_deg=-4.0)
    kit.wood("Detail", (side, side, thick), board @ place((0.0, 0.0, thick * 0.5)), color=L.WOOD_TINT_DARK, bevel=0.003)
    half = side * 0.5 - 0.003
    _printed(kit, board, [(-half, -half, thick + 0.0008), (half, -half, thick + 0.0008), (half, half, thick + 0.0008), (-half, half, thick + 0.0008)],
             _print_uv("chess"))
    square = 2.0 * half * (224.0 / 256.0) / 8.0
    shapes = {
        "pawn": [(0.0, 0.0), (0.011, 0.0), (0.012, 0.004), (0.006, 0.012), (0.005, 0.022), (0.008, 0.026), (0.0085, 0.031), (0.006, 0.036), (0.0, 0.038)],
        "rook": [(0.0, 0.0), (0.013, 0.0), (0.013, 0.005), (0.008, 0.012), (0.008, 0.032), (0.011, 0.034), (0.011, 0.044), (0.0, 0.044)],
        "king": [(0.0, 0.0), (0.014, 0.0), (0.014, 0.005), (0.007, 0.014), (0.006, 0.040), (0.010, 0.044), (0.011, 0.052), (0.004, 0.056), (0.0, 0.062)],
    }
    light, dark = (0.88, 0.82, 0.68), (0.17, 0.11, 0.09)
    pieces = [("king", 4, 0, light), ("rook", 0, 0, light), ("pawn", 0, 1, light), ("pawn", 1, 2, light), ("pawn", 5, 1, light), ("pawn", 3, 3, light),
              ("king", 4, 7, dark), ("rook", 7, 7, dark), ("pawn", 7, 6, dark), ("pawn", 2, 5, dark), ("pawn", 4, 4, dark), ("rook", 3, 6, dark)]
    for shape, col, row, color in pieces:
        kit.paint("Detail", mk.lathe(shapes[shape], 12), board @ place(((col - 3.5) * square, (row - 3.5) * square, thick)), color, "M_Gloss")
    # Two taken pieces beside the board.
    kit.paint("Detail", mk.lathe(shapes["pawn"], 12), cubby @ place((0.185, -0.11, 0.0)), dark, "M_Gloss")
    kit.paint("Detail", mk.lathe(shapes["pawn"], 12), cubby @ place((0.193, -0.075, 0.012), rot_x_deg=90.0, rot_z_deg=30.0), light, "M_Gloss")


def _tin_robot(kit: Kit, cubby: Matrix) -> None:
    """A wind-up tin robot, the mascot of the poster on the wall."""
    base = cubby @ place((0.02, -0.06, 0.0), rot_z_deg=12.0)
    teal, cream, red, dark = (0.14, 0.50, 0.52), L.CREAM, (0.72, 0.20, 0.17), (0.10, 0.10, 0.11)
    for sx in (-1.0, 1.0):
        kit.paint("Detail", mk.box(0.034, 0.05, 0.02, 0.004, 2), base @ place((sx * 0.026, -0.006, 0.01)), dark, "M_Gloss")
        kit.paint("Detail", mk.box(0.026, 0.03, 0.05, 0.004, 2), base @ place((sx * 0.026, 0.0, 0.045)), teal, "M_Gloss")
        kit.paint("Detail", mk.box(0.02, 0.026, 0.085, 0.004, 2), base @ place((sx * 0.064, 0.0, 0.118), rot_x_deg=sx * 14.0), teal, "M_Gloss")
        kit.paint("Detail", mk.box(0.026, 0.03, 0.024, 0.004, 2), base @ place((sx * 0.064, -sx * 0.011, 0.072), rot_x_deg=sx * 14.0), red, "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.011, 0.006, 12), base @ place((sx * 0.02, -0.034, 0.215), rot_x_deg=90.0), L.MUSTARD, "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.005, 0.008, 8), base @ place((sx * 0.02, -0.035, 0.215), rot_x_deg=90.0), dark, "M_Gloss")
    kit.paint("Detail", mk.box(0.10, 0.07, 0.10, 0.008, 2), base @ place((0.0, 0.0, 0.118)), teal, "M_Gloss")
    kit.paint("Detail", mk.box(0.062, 0.006, 0.05, 0.002, 1), base @ place((0.0, -0.037, 0.122)), cream)
    for i, color in enumerate((red, L.MUSTARD, dark)):
        kit.paint("Detail", mk.cylinder(0.006, 0.006, 10), base @ place((-0.018 + 0.018 * i, -0.041, 0.132), rot_x_deg=90.0), color, "M_Gloss")
    kit.paint("Detail", mk.box(0.044, 0.004, 0.006, 0.0), base @ place((0.0, -0.041, 0.108)), dark)
    kit.paint("Detail", mk.box(0.03, 0.03, 0.014, 0.003, 1), base @ place((0.0, 0.0, 0.175)), dark, "M_Gloss")
    kit.paint("Detail", mk.box(0.084, 0.062, 0.066, 0.008, 2), base @ place((0.0, 0.0, 0.214)), cream, "M_Gloss")
    kit.paint("Detail", mk.box(0.04, 0.004, 0.008, 0.0), base @ place((0.0, -0.032, 0.194)), dark)
    kit.paint("Detail", mk.cylinder(0.003, 0.04, 6), base @ place((0.0, 0.0, 0.266)), dark, "M_Gloss")
    kit.paint("Detail", mk.lathe([(0.0, -0.009), (0.007, -0.006), (0.009, 0.0), (0.007, 0.006), (0.0, 0.009)], 10), base @ place((0.0, 0.0, 0.292)), red, "M_Gloss")


def _pot_plant(kit: Kit, cubby: Matrix) -> None:
    rng = random.Random(97)
    pot = cubby @ place((0.0, -0.03, 0.0))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.05, 0.0), (0.068, 0.10), (0.073, 0.10), (0.073, 0.118), (0.058, 0.118), (0.0, 0.108)], 14), pot, (0.62, 0.33, 0.20))
    kit.paint("Detail", mk.cylinder(0.085, 0.008, 16), pot @ place((0.0, 0.0, -0.004 + 0.008)), (0.50, 0.26, 0.16))
    for i in range(9):
        angle = i * 360.0 / 9.0 + rng.uniform(-14.0, 14.0)
        lean = rng.uniform(16.0, 58.0)
        leaf = mk.lathe([(0.0, 0.0), (0.016, 0.04), (0.02, 0.09), (0.012, 0.14), (0.0, 0.17)], 6)
        bmesh.ops.scale(leaf, vec=Vector((1.0, 0.35, rng.uniform(0.8, 1.15))), verts=leaf.verts)
        kit.paint("Detail", leaf, pot @ place((0.0, 0.0, 0.10), rot_z_deg=angle, rot_y_deg=lean), (0.20, rng.uniform(0.40, 0.52), 0.22))


def _hourglass_and_dice(kit: Kit, cubby: Matrix) -> None:
    wood, glass = (0.42, 0.26, 0.14), (0.78, 0.86, 0.86)
    glass_base = cubby @ place((-0.07, -0.02, 0.0))
    for z in (0.005, 0.135):
        kit.paint("Detail", mk.cylinder(0.04, 0.01, 16, 0.002), glass_base @ place((0.0, 0.0, z)), wood, "M_Gloss")
    kit.paint("Detail", mk.lathe([(0.0, 0.010), (0.028, 0.014), (0.030, 0.034), (0.006, 0.068), (0.004, 0.070), (0.006, 0.072),
                                  (0.030, 0.106), (0.028, 0.126), (0.0, 0.130)], 14), glass_base, glass, "M_Gloss")
    kit.paint("Detail", mk.lathe([(0.0, 0.011), (0.026, 0.014), (0.027, 0.03), (0.014, 0.046), (0.0, 0.052)], 12), glass_base, (0.86, 0.66, 0.34))
    for k in range(3):
        a = math.radians(90.0 + 120.0 * k)
        kit.paint("Detail", mk.cylinder(0.003, 0.13, 6), glass_base @ place((0.034 * math.cos(a), 0.034 * math.sin(a), 0.07)), wood, "M_Gloss")
    dice = [((0.06, -0.09, 0.011), 14.0, (0.90, 0.88, 0.80)), ((0.095, -0.06, 0.011), -31.0, (0.72, 0.20, 0.17)),
            ((0.075, -0.074, 0.033), 52.0, (0.90, 0.88, 0.80)), ((0.13, -0.10, 0.011), 5.0, (0.12, 0.30, 0.52))]
    for position, turn, color in dice:
        kit.paint("Detail", mk.box(0.022, 0.022, 0.022, 0.004, 2), cubby @ place(position, rot_z_deg=turn), color, "M_Gloss")


def _dominoes(kit: Kit, cubby: Matrix) -> None:
    """Dominoes: a wooden box with a row of tiles standing in it and three tiles laid out in front."""
    wood, ivory, pip = (0.42, 0.26, 0.14), (0.90, 0.87, 0.78), (0.10, 0.10, 0.11)
    case = cubby @ place((-0.02, 0.03, 0.0), rot_z_deg=5.0)
    kit.paint("Detail", mk.box(0.22, 0.075, 0.008, 0.002, 1), case @ place((0.0, 0.0, 0.004)), wood)
    for y in (-0.034, 0.034):
        kit.paint("Detail", mk.box(0.22, 0.007, 0.034, 0.002, 1), case @ place((0.0, y, 0.021)), wood)
    for x in (-0.1065, 0.1065):
        kit.paint("Detail", mk.box(0.007, 0.075, 0.034, 0.002, 1), case @ place((x, 0.0, 0.021)), wood)
    for i in range(14):
        tilt = -8.0 if i > 10 else 0.0
        tile = case @ place((-0.094 + i * 0.0125, 0.0, 0.008), rot_y_deg=tilt)
        kit.paint("Detail", mk.box(0.0095, 0.05, 0.026, 0.0015, 1), tile @ place((0.0, 0.0, 0.013)), ivory, "M_Gloss")
    spots = {1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
             5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], 6: [(-1, -1), (-1, 0), (-1, 1), (1, -1), (1, 0), (1, 1)]}
    laid = [((-0.10, -0.115), 0.0, (6, 4)), ((-0.046, -0.115), 0.0, (4, 2)), ((-0.006, -0.128), 90.0, (2, 2))]
    for (x, y), turn, halves in laid:
        tile = cubby @ place((x, y, 0.0), rot_z_deg=turn)
        kit.paint("Detail", mk.box(0.05, 0.026, 0.0095, 0.0015, 1), tile @ place((0.0, 0.0, 0.00475)), ivory, "M_Gloss")
        kit.paint("Detail", mk.box(0.0012, 0.022, 0.0008, 0.0), tile @ place((0.0, 0.0, 0.0098)), pip)
        for half, count in zip((-1.0, 1.0), halves):
            for px, py in spots[count]:
                kit.paint("Detail", mk.cylinder(0.0021, 0.0008, 8), tile @ place((half * 0.0125 + px * 0.0065, py * 0.0068, 0.0098)), pip)


def _pencils_and_pads(kit: Kit, cubby: Matrix) -> None:
    """What a card evening needs: a mug of pencils and spare score pads."""
    rng = random.Random(53)
    mug = cubby @ place((-0.09, -0.01, 0.0))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.036, 0.0), (0.04, 0.095), (0.035, 0.095), (0.033, 0.008), (0.0, 0.008)], 16), mug, L.PETROL, "M_Gloss")
    kit.paint("Detail", mk.tube([(0.038, 0.0, 0.075), (0.062, 0.0, 0.066), (0.064, 0.0, 0.036), (0.04, 0.0, 0.024)], 0.005, 6), mug, L.PETROL, "M_Gloss")
    for i, color in enumerate(((0.80, 0.22, 0.18), (0.93, 0.80, 0.25), (0.20, 0.55, 0.32), (0.18, 0.32, 0.62), (0.93, 0.80, 0.25))):
        angle, lean = i * 72.0 + rng.uniform(-20.0, 20.0), rng.uniform(7.0, 13.0)
        pencil = mug @ place((0.0, 0.0, 0.012), rot_z_deg=angle, rot_y_deg=lean)
        kit.paint("Detail", mk.cylinder(0.0036, 0.14, 6), pencil @ place((0.0, 0.0, 0.07)), color, "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.0036, 0.014, 6, radius_top=0.0006), pencil @ place((0.0, 0.0, 0.147)), (0.86, 0.72, 0.52))
    z = 0.0
    for turn, sheets in ((6.0, 0.016), (-9.0, 0.012)):
        pad = cubby @ place((0.075, -0.045, z), rot_z_deg=turn)
        kit.paint("Detail", mk.box(0.105, 0.148, sheets, 0.002, 1), pad @ place((0.0, 0.0, sheets * 0.5)), (0.93, 0.90, 0.82))
        kit.paint("Detail", mk.box(0.105, 0.016, sheets + 0.001, 0.002, 1), pad @ place((0.0, 0.066, sheets * 0.5)), (0.66, 0.12, 0.11))
        z += sheets
    kit.paint("Detail", mk.cylinder(0.0036, 0.15, 6), cubby @ place((0.07, -0.05, z + 0.0036), rot_x_deg=90.0, rot_z_deg=-38.0), (0.80, 0.22, 0.18), "M_Gloss")


def _meeples_and_tin(kit: Kit, cubby: Matrix) -> None:
    """A biscuit tin for game pieces, its lid beside it, and a few wooden figures that got out."""
    tin = cubby @ place((-0.05, 0.02, 0.0))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.09, 0.0), (0.09, 0.07), (0.084, 0.07), (0.084, 0.008), (0.0, 0.008)], 20), tin, (0.72, 0.20, 0.17), "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.0905, 0.016, 20), tin @ place((0.0, 0.0, 0.034)), L.CREAM, "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.093, 0.016, 20, 0.003), cubby @ place((0.13, 0.07, 0.03), rot_x_deg=74.0, rot_z_deg=-20.0), (0.72, 0.20, 0.17), "M_Gloss")
    outline = [(-0.012, 0.0), (-0.004, 0.0), (0.0, 0.007), (0.004, 0.0), (0.012, 0.0), (0.007, 0.013), (0.014, 0.016), (0.014, 0.021),
               (0.005, 0.021), (0.006, 0.027), (0.003, 0.031), (-0.003, 0.031), (-0.006, 0.027), (-0.005, 0.021), (-0.014, 0.021),
               (-0.014, 0.016), (-0.007, 0.013)]
    standing = [((0.05, -0.10), 80.0, (0.80, 0.22, 0.18)), ((0.09, -0.085), 105.0, (0.18, 0.32, 0.62)), ((0.125, -0.11), 62.0, (0.93, 0.80, 0.25)),
                ((0.01, -0.12), 96.0, (0.20, 0.55, 0.32))]
    for (x, y), turn, color in standing:
        kit.paint("Detail", mk.prism(outline, 0.011), cubby @ place((x, y, 0.0), rot_z_deg=turn), color)
    kit.paint("Detail", mk.prism(outline, 0.011), cubby @ place((0.16, -0.075, 0.0055), rot_y_deg=90.0, rot_z_deg=25.0), (0.80, 0.22, 0.18))
    for i, color in enumerate(((0.18, 0.32, 0.62), (0.93, 0.80, 0.25), (0.20, 0.55, 0.32))):
        kit.paint("Detail", mk.prism(outline, 0.011), tin @ place((-0.03 + 0.03 * i, 0.01 * (i - 1), 0.046), rot_z_deg=40.0 * i, rot_x_deg=20.0), color)


def _basket(kit: Kit, cubby: Matrix, color: Color, cloth: bool) -> None:
    """Storage basket that fills a bottom compartment: wicker with woven bands, or felt."""
    w, d, h = 0.40, 0.31, 0.25
    base = cubby @ place((0.0, -0.012, 0.0))
    body = mk.box(w, d, h, 0.02, 3)
    if cloth:
        kit.fabric("Detail", body, base @ place((0.0, 0.0, h * 0.5)), color)
        kit.fabric("Detail", mk.box(w + 0.006, d + 0.006, 0.05, 0.012, 2), base @ place((0.0, 0.0, h - 0.02)), shade(color, 1.18))
    else:
        kit.paint("Detail", body, base @ place((0.0, 0.0, h * 0.5)), color)
        for z in (0.05, 0.11, 0.17):
            kit.paint("Detail", mk.box(w + 0.006, d + 0.006, 0.014, 0.006, 2), base @ place((0.0, 0.0, z)), shade(color, 0.82))
        kit.paint("Detail", mk.box(w + 0.01, d + 0.01, 0.022, 0.008, 2), base @ place((0.0, 0.0, h - 0.011)), shade(color, 1.12))
    kit.paint("Detail", mk.box(0.11, 0.004, 0.032, 0.012, 3), base @ place((0.0, -d * 0.5 - 0.004, h - 0.06)), (0.07, 0.06, 0.05))


def _blankets(kit: Kit, cubby: Matrix, colors: Sequence[Color]) -> None:
    z = 0.0
    for i, color in enumerate(colors):
        thick = 0.062 - 0.006 * i
        kit.fabric("Detail", mk.box(0.37 - 0.02 * i, 0.29, thick, 0.022, 3), cubby @ place((0.006 * (i - 1), -0.015, z + thick * 0.5), rot_z_deg=2.5 * (i - 1)), color)
        z += thick - 0.004


def _spare_deck(kit: Kit, cubby: Matrix) -> None:
    # The clubhouse card game lies here flat, where the eye lands first.
    # The box itself is a loose prop (`props.py`); only the spare deck beside it is fixed.
    kit.paint("Detail", mk.box(0.066, 0.092, 0.022, 0.003, 1), cubby @ place((0.15, -0.06, 0.011), rot_z_deg=14.0), (0.14, 0.24, 0.42))
    kit.paint("Detail", mk.box(0.066, 0.092, 0.003, 0.0), cubby @ place((0.15, -0.06, 0.0235), rot_z_deg=14.0), L.CREAM)


def shelf_cubby_matrix(row: int, col: int) -> Matrix:
    """Centre of the floor of one compartment of the games shelf (front at local -Y)."""
    s = L.SHELF
    w, d, h = s["width"], s["depth"], s["height"]
    cols, rows = s["columns"], s["rows"]
    board, plinth = 0.03, 0.06
    inner_w = (w - board * (cols + 1)) / cols
    inner_h = (h - plinth - board * (rows + 1)) / rows
    x = -w * 0.5 + board + inner_w * 0.5 + col * (inner_w + board)
    z = plinth + board + row * (inner_h + board)
    return wall_matrix("north", s["center_x"]) @ place((x, -d * 0.5 - 0.008, z))


def build_shelf_unit(kit: Kit) -> None:
    """The games shelf on the north wall. Every compartment is set by hand: twelve games, each with its
    own cover, and the things a games corner collects. Rows count from the floor, columns from the left."""
    s = L.SHELF
    w, d, h = s["width"], s["depth"], s["height"]
    cols, rows = s["columns"], s["rows"]
    board, plinth = 0.03, 0.06
    base = wall_matrix("north", s["center_x"])
    inner_w = (w - board * (cols + 1)) / cols
    inner_h = (h - plinth - board * (rows + 1)) / rows
    kit.wood("Furniture", (w, 0.012, h), base @ place((0.0, -0.006, h * 0.5)), color=L.WOOD_TINT_DARK, bevel=0.002)
    kit.wood("Furniture", (w - 0.04, d - 0.05, plinth), base @ place((0.0, -d * 0.5, plinth * 0.5)), color=L.WOOD_TINT_DARK, bevel=0.004)
    for c in range(cols + 1):
        x = -w * 0.5 + board * 0.5 + c * (inner_w + board)
        kit.wood("Furniture", (board, d - 0.012, h - plinth), base @ place((x, -d * 0.5 - 0.006, plinth + (h - plinth) * 0.5)),
                 color=L.WOOD_TINT_FURNITURE, bevel=0.004, grain_axis=2)
    for r in range(rows + 1):
        z = plinth + board * 0.5 + r * (inner_h + board)
        kit.wood("Furniture", (w - 2.0 * board, d - 0.016, board), base @ place((0.0, -d * 0.5 - 0.008, z)), color=L.WOOD_TINT_FURNITURE, bevel=0.004)

    wicker, felt = (0.56, 0.40, 0.22), (0.42, 0.44, 0.45)
    left = -inner_w * 0.5 + 0.012
    contents = {
        # Top row, at eye level.
        (3, 0): lambda m: _games_lying(kit, m, (0, 6), (3.0, -4.0)),
        (3, 1): lambda m: _tin_robot(kit, m),
        (3, 2): lambda m: _game_displayed(kit, m, 0.0, 1),
        (3, 3): lambda m: _games_upright(kit, m, left, (8, 9)),
        (3, 4): lambda m: _pot_plant(kit, m),
        (2, 0): lambda m: _game_displayed(kit, m, -0.02, 2),
        (2, 1): lambda m: _chess_set(kit, m),
        (2, 2): lambda m: _spare_deck(kit, m),
        (2, 3): lambda m: _games_lying(kit, m, (4, 5), (-3.0, 5.0)),
        (2, 4): lambda m: _hourglass_and_dice(kit, m),
        (1, 0): lambda m: _games_upright(kit, m, left, (3, 10, 11), lean_last_deg=9.0),
        (1, 1): lambda m: _dominoes(kit, m),
        (1, 2): lambda m: _games_lying(kit, m, (7,), (-2.0,)),
        (1, 3): lambda m: _pencils_and_pads(kit, m),
        (1, 4): lambda m: _meeples_and_tin(kit, m),
        # Bottom row: storage.
        (0, 0): lambda m: _basket(kit, m, wicker, False),
        (0, 1): lambda m: _blankets(kit, m, (L.MUSTARD, L.PETROL, L.CREAM)),
        (0, 2): lambda m: _basket(kit, m, felt, True),
        (0, 3): lambda m: _basket(kit, m, wicker, False),
        (0, 4): lambda m: _blankets(kit, m, (L.COUCH_CUSHION, L.CREAM)),
    }
    assert tuple(s["card_game_cell"]) == (2, 2), "the card game's compartment moved: update the shelf contents"
    for (r, c), fill in contents.items():
        fill(shelf_cubby_matrix(r, c))
    # The upright games in the top row are held by a wooden bookend.
    end = shelf_cubby_matrix(3, 3) @ place((left + 2.0 * (L.GAME_BOX[2] + 0.002) + 0.02, -0.03, 0.0))
    kit.wood("Detail", (0.04, 0.12, 0.012), end @ place((0.04, 0.0, 0.006)), color=L.WOOD_TINT_DARK, bevel=0.002)
    kit.wood("Detail", (0.012, 0.12, 0.14), end @ place((0.0, 0.0, 0.07)), color=L.WOOD_TINT_DARK, bevel=0.002)

    # On top: the jigsaw nobody finished, the club's cup and a tower of three dice.
    top = base @ place((0.0, -d * 0.5, h))
    _game_box(kit, top @ place((-0.74, 0.0, 0.0), rot_z_deg=7.0), "puzzle", (0.86, 0.80, 0.66), (0.34, 0.30, 0.055))
    cup = mk.lathe([(0.0, 0.0), (0.045, 0.0), (0.05, 0.012), (0.018, 0.03), (0.016, 0.07), (0.05, 0.10), (0.065, 0.17), (0.058, 0.175), (0.0, 0.14)], 16)
    kit.paint("Detail", cup, top @ place((0.88, 0.0, 0.0)), (0.86, 0.66, 0.22), "M_Gloss")
    for i, color in enumerate(((0.90, 0.88, 0.80), (0.80, 0.22, 0.18), (0.18, 0.32, 0.62))):
        kit.paint("Detail", mk.box(0.055, 0.055, 0.055, 0.008, 2), top @ place((0.60, 0.02, 0.0275 + 0.055 * i), rot_z_deg=17.0 * i - 9.0), color, "M_Gloss")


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


def _desk_shelf_things(kit: Kit, top: Matrix) -> None:
    """What stands on the wall shelf above the computers (local origin = middle of the board's top, front at -Y)."""
    thick, depth, height = 0.062, 0.25, 0.30
    x = -0.52
    for i, color in enumerate((L.PETROL, L.MUSTARD, (0.62, 0.22, 0.17), (0.22, 0.23, 0.26))):
        lean = 10.0 if i == 3 else 0.0
        x += height * math.sin(math.radians(lean))
        binder = top @ place((x, 0.0, 0.0), rot_y_deg=-lean) @ place((thick * 0.5, 0.0, 0.0))
        kit.paint("Detail", mk.box(thick, depth, height, 0.004, 1), binder @ place((0.0, 0.0, height * 0.5)), color)
        front = -depth * 0.5 - 0.0008
        kit.paint("Detail", mk.box(thick * 0.62, 0.002, height * 0.26, 0.0), binder @ place((0.0, front, height * 0.66)), L.CREAM)
        kit.paint("Detail", mk.cylinder(0.011, 0.003, 12), binder @ place((0.0, front, height * 0.20), rot_x_deg=90.0), (0.07, 0.07, 0.08))
        x += thick + 0.003
    # A pile of floppy disks; the top one shows its label and shutter.
    disks = ((0.13, 0.14, 0.16), (0.16, 0.26, 0.48), (0.13, 0.14, 0.16), (0.60, 0.18, 0.15), (0.13, 0.14, 0.16))
    for i, color in enumerate(disks):
        disk = top @ place((0.10, -0.03, 0.0033 * i), rot_z_deg=(-7.0, 5.0, -2.0, 9.0, -4.0)[i])
        kit.paint("Detail", mk.box(0.090, 0.094, 0.0033, 0.0008, 1), disk @ place((0.0, 0.0, 0.00165)), color)
        if i == len(disks) - 1:
            kit.paint("Detail", mk.box(0.070, 0.050, 0.0006, 0.0), disk @ place((0.0, 0.019, 0.0036)), L.CREAM)
            kit.paint("Detail", mk.box(0.046, 0.030, 0.0008, 0.0), disk @ place((0.008, -0.031, 0.0037)), (0.62, 0.63, 0.66), "M_Gloss")
    # A cactus that survives the heat of two monitors.
    pot = top @ place((0.38, -0.02, 0.0))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.034, 0.0), (0.046, 0.065), (0.05, 0.065), (0.05, 0.078), (0.04, 0.078), (0.0, 0.07)], 12), pot, (0.62, 0.33, 0.20))
    kit.paint("Detail", mk.lathe([(0.0, 0.065), (0.03, 0.075), (0.036, 0.11), (0.033, 0.15), (0.02, 0.175), (0.0, 0.182)], 10), pot, (0.24, 0.44, 0.26))
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.014, 0.008), (0.016, 0.03), (0.01, 0.045), (0.0, 0.05)], 8),
              pot @ place((0.028, 0.0, 0.12), rot_y_deg=48.0), (0.26, 0.48, 0.28))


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

    # Wall shelf above the desk.
    shelf = wall_matrix("west", dsk["center_y"], 1.50)
    kit.wood("Furniture", (1.20, 0.30, 0.028), shelf @ place((0.0, -0.15, 0.0)), color=L.WOOD_TINT_FURNITURE, bevel=0.006)
    for sx in (-0.45, 0.45):
        kit.wood("Furniture", (0.028, 0.24, 0.14), shelf @ place((sx, -0.12, -0.084)), color=L.WOOD_TINT_DARK, bevel=0.004)
    _desk_shelf_things(kit, shelf @ place((0.0, -0.15, 0.014)))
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
    base = wall_matrix("east", c["center_y"], 0.0, 0.02)
    body, cushion = L.COUCH_BODY, L.COUCH_CUSHION
    for sx in (-1.0, 1.0):
        for y in (-0.08, -d + 0.08):
            kit.wood("Furniture", (0.06, 0.06, 0.07), base @ place((sx * (w * 0.5 - 0.08), y, 0.035)), color=L.WOOD_TINT_DARK)
        kit.fabric("Furniture", mk.box(0.18, d, 0.54, 0.06, 4), base @ place((sx * (w * 0.5 - 0.09), -d * 0.5, 0.06 + 0.27)), body)
    kit.fabric("Furniture", mk.box(w - 0.30, d, 0.22, 0.03, 3), base @ place((0.0, -d * 0.5, 0.06 + 0.11)), body)
    kit.fabric("Furniture", mk.box(w - 0.34, 0.24, 0.56, 0.07, 4), base @ place((0.0, -0.13, 0.28 + 0.26), rot_x_deg=6.0), body)
    inner = w - 0.36
    for sx in (-1.0, 1.0):
        kit.fabric("Furniture", mk.box(inner * 0.5 - 0.012, d - 0.27, 0.16, 0.05, 4), base @ place((sx * inner * 0.25, -0.26 - (d - 0.27) * 0.5, 0.28 + 0.07)), cushion)
        kit.fabric("Furniture", mk.box(inner * 0.5 - 0.012, 0.16, 0.36, 0.06, 4), base @ place((sx * inner * 0.25, -0.31, 0.28 + 0.14 + 0.19), rot_x_deg=12.0), cushion)
    kit.fabric("Furniture", mk.box(0.36, 0.12, 0.36, 0.05, 4), base @ place((-inner * 0.5 + 0.20, -0.45, 0.62), rot_x_deg=20.0, rot_z_deg=-18.0), L.MUSTARD)
    kit.fabric("Furniture", mk.box(0.32, 0.11, 0.32, 0.05, 4), base @ place((-inner * 0.5 + 0.50, -0.42, 0.60), rot_x_deg=24.0, rot_z_deg=9.0), L.PETROL)
    # A blanket thrown over the other armrest.
    arm_x = w * 0.5 - 0.09
    kit.fabric("Furniture", mk.box(0.23, 0.52, 0.035, 0.015, 3), base @ place((arm_x, -d * 0.5 - 0.04, 0.60 + 0.02)), L.CREAM)
    kit.fabric("Furniture", mk.box(0.035, 0.52, 0.30, 0.015, 3), base @ place((arm_x - 0.105, -d * 0.5 - 0.04, 0.60 - 0.12)), L.CREAM)
    kit.fabric("Furniture", mk.box(0.035, 0.50, 0.20, 0.015, 3), base @ place((arm_x + 0.105, -d * 0.5 - 0.04, 0.60 - 0.07)), L.CREAM)
    for stripe in (-0.17, 0.17):
        kit.fabric("Furniture", mk.box(0.236, 0.05, 0.038, 0.012, 2), base @ place((arm_x, -d * 0.5 - 0.04 + stripe, 0.60 + 0.02)), L.MUSTARD)


# ----------------------------------------------------------------------------------------------
# Stove corner and floor lamp
# ----------------------------------------------------------------------------------------------

def build_stove(kit: Kit) -> None:
    """Cast-iron wood stove on a stone hearth in the south-east corner, flue into the south wall, logs."""
    st = L.STOVE
    hx, hy = L.HALF_X, L.HALF_Y
    # Hearth: 3 x 3 stone tiles in the corner.
    tile = st["hearth"] / 3.0
    for ix in range(3):
        for iy in range(3):
            grey = kit.rng.uniform(0.36, 0.48)
            kit.paint("Shell", mk.box(tile - 0.012, tile - 0.012, 0.03, 0.006, 2),
                      place((hx - tile * (ix + 0.5), -hy + tile * (iy + 0.5), 0.015)), (grey, grey * 0.97, grey * 0.92))
    kit.paint("Shell", mk.box(st["hearth"], st["hearth"], 0.016, 0.0), place((hx - st["hearth"] * 0.5, -hy + st["hearth"] * 0.5, 0.008)), (0.16, 0.15, 0.14))

    floor_z = L.HEARTH_TOP_Z
    base = place((st["position"][0], st["position"][1], floor_z), rot_z_deg=st["rot_z_deg"])      # local -Y = stove front
    iron = L.IRON
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            kit.paint("Furniture", mk.cylinder(0.028, 0.12, 10, radius_top=0.036), base @ place((sx * 0.17, sy * 0.135, 0.06)), iron, "M_Iron")
    kit.paint("Furniture", mk.box(0.50, 0.44, 0.03, 0.008, 2), base @ place((0.0, 0.0, 0.135)), iron, "M_Iron")
    kit.paint("Furniture", mk.box(0.46, 0.40, 0.48, 0.03, 3), base @ place((0.0, 0.0, 0.39)), iron, "M_Iron")
    kit.paint("Furniture", mk.box(0.53, 0.47, 0.035, 0.012, 2), base @ place((0.0, 0.0, 0.6475)), iron, "M_Iron")
    # Door with a fire window, ash drawer, handle.
    front = -0.20
    kit.paint("Detail", mk.box(0.32, 0.022, 0.28, 0.008, 2), base @ place((0.0, front - 0.008, 0.43)), shade(iron, 1.5), "M_Iron")
    kit.paint("Detail", mk.box(0.30, 0.02, 0.07, 0.006, 2), base @ place((0.0, front - 0.007, 0.215)), shade(iron, 1.5), "M_Iron")
    kit.paint("Detail", mk.cylinder(0.014, 0.03, 10, 0.004), base @ place((0.0, front - 0.03, 0.215), rot_x_deg=90.0), (0.62, 0.50, 0.24), "M_Gloss")
    kit.paint("Detail", mk.box(0.022, 0.03, 0.11, 0.006, 2), base @ place((0.185, front - 0.03, 0.43)), (0.62, 0.50, 0.24), "M_Gloss")
    win_w, win_h, win_z, win_y = 0.23, 0.17, 0.435, front - 0.0195
    glow = [(-win_w * 0.5, win_y, win_z - win_h * 0.5), (win_w * 0.5, win_y, win_z - win_h * 0.5),
            (win_w * 0.5, win_y, win_z + win_h * 0.5), (-win_w * 0.5, win_y, win_z + win_h * 0.5)]
    # The fire is drawn by a shader in Godot (`room_fire.gdshader`): one quad, u across, v up.
    kit.add("Emissive", mk.quad(glow, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]), base, "M_EmitFire", smooth=False)
    for sx in (-0.04, 0.04):
        kit.paint("Detail", mk.box(0.008, 0.008, win_h, 0.0), base @ place((sx, win_y - 0.006, win_z)), iron, "M_Iron")
    # Kettle on the top plate.
    kettle = base @ place((-0.10, 0.02, 0.665))
    red = (0.66, 0.15, 0.13)
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.075, 0.0), (0.092, 0.03), (0.09, 0.085), (0.06, 0.125), (0.03, 0.135), (0.0, 0.135)], 18), kettle, red, "M_Gloss")
    kit.paint("Detail", mk.lathe([(0.0, 0.135), (0.014, 0.137), (0.016, 0.155), (0.0, 0.16)], 10), kettle, (0.10, 0.10, 0.10), "M_Gloss")
    kit.paint("Detail", mk.tube([(0.07, 0.0, 0.06), (0.115, 0.0, 0.085), (0.145, 0.0, 0.125)], 0.012, 8), kettle, red, "M_Gloss")
    arc = [(-0.07 * math.cos(math.radians(a)), 0.0, 0.115 + 0.075 * math.sin(math.radians(a))) for a in range(0, 181, 20)]
    kit.paint("Detail", mk.tube(arc, 0.006, 6), kettle, (0.10, 0.10, 0.10), "M_Gloss")

    # Flue: up from the back of the stove, then into the south wall.
    back = base @ Vector((0.0, 0.10, 0.0))
    px, py = back.x, back.y
    run_z = 2.06
    flue = [(px, py, floor_z + 0.66), (px, py, run_z - 0.10), (px, py - 0.03, run_z - 0.035), (px, py - 0.10, run_z), (px, -hy + 0.005, run_z)]
    kit.paint("Furniture", mk.tube(flue, 0.06, 14), IDENTITY, iron, "M_Iron")
    kit.paint("Furniture", mk.cylinder(0.075, 0.03, 14, 0.004), place((px, py, floor_z + 0.675)), shade(iron, 1.5), "M_Iron")
    kit.paint("Furniture", mk.cylinder(0.095, 0.02, 16, 0.004), place((px, -hy + 0.012, run_z), rot_x_deg=90.0), shade(iron, 1.5), "M_Iron")

    # Log basket beside the hearth. The logs in it and on the hearth are loose props (`props.py`).
    basket = place((L.LOG_BASKET["position"][0], L.LOG_BASKET["position"][1], 0.0))
    wicker = (0.56, 0.40, 0.22)
    kit.paint("Furniture", mk.lathe([(0.0, 0.0), (0.20, 0.0), (0.245, 0.30), (0.25, 0.32), (0.225, 0.32), (0.185, 0.025), (0.0, 0.025)], 20), basket, wicker)
    for band in (0.07, 0.15, 0.23):
        radius = 0.20 + 0.045 * band / 0.30 + 0.004
        kit.paint("Detail", mk.tube([(radius * math.cos(2.0 * math.pi * k / 20.0), radius * math.sin(2.0 * math.pi * k / 20.0), band) for k in range(20)],
                                    0.007, 5, closed=True), basket, shade(wicker, 0.8))



def build_floor_lamp(kit: Kit) -> None:
    lamp = L.FLOOR_LAMP
    x, y = lamp["position"]
    height = lamp["height"]
    brass = (0.50, 0.40, 0.20)
    kit.paint("Furniture", mk.cylinder(0.15, 0.022, 20, 0.006), place((x, y, 0.011)), brass, "M_Gloss")
    kit.paint("Furniture", mk.tube([(x, y, 0.02), (x, y, height - 0.13)], 0.013, 8), IDENTITY, brass, "M_Gloss")
    bottom, top = height - 0.27, height
    outer = mk.lathe([(0.20, bottom), (0.145, top)], 24)
    inner = mk.lathe([(0.143, top), (0.198, bottom)], 24)
    bmesh.ops.reverse_faces(inner, faces=inner.faces[:])
    kit.add("Emissive", outer, place((x, y, 0.0)), "M_EmitShade", (1.0, 0.80, 0.52))
    kit.add("Emissive", inner, place((x, y, 0.0)), "M_EmitShade", (1.0, 0.90, 0.68))
    r = 0.035
    bulb = mk.lathe([(r * math.sin(math.pi * i / 6.0), -r * math.cos(math.pi * i / 6.0)) for i in range(7)], 12)
    kit.add("Emissive", bulb, place((x, y, height - 0.14)), "M_EmitBulb", (1.0, 0.92, 0.74))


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
    """Neon signs; returns their centres and the way they face, for the fill lights."""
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
                     "facing": L.wall_normal(sign["wall"]), "color": sign["color"], "fill_energy": sign["fill_energy"]})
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
    build_window(kit)
    build_rugs(kit)
    build_table(kit)
    build_seating(kit)
    build_shelf_unit(kit)
    crt_screens = build_desk(kit)
    arcade_screens = build_arcade(kit)
    build_couch(kit)
    build_stove(kit)
    build_floor_lamp(kit)
    build_pendant(kit)
    neon = build_neon(kit)
    bulbs = build_fairy_lights(kit)
    return {"crt_screens": crt_screens, "arcade_screens": arcade_screens, "neon": neon, "bulbs": bulbs}
