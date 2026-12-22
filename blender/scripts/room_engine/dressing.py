"""What the rebuild of the clubhouse as a building added indoors (2026-12-20, plan_stavba_klubovny): the brickwork of
the chimney and of the walls behind the stove, the hearth tools, the entry (door mat, shoe bench, boots, coat rack,
keys, breaker box, slatted screen), the tea corner (counter with a sink, tap and boiler, tiles, wall cabinet), the
attic hatch and the chair at the PC.

Everything here is static and built last. No builder takes a number from `Kit.rng` (the loose props built after the
room still use it): each has random numbers of its own, so nothing that was there before moves.
"""

import math
import random
from typing import List, Optional, Sequence, Tuple

import bmesh
from mathutils import Matrix

from . import builders as B
from . import layout as L
from . import meshkit as mk
from .meshkit import Kit, place

Color = Tuple[float, float, float]
IDENTITY = Matrix.Identity(4)

MASONRY: Color = (0.47, 0.29, 0.23)
MORTAR: Color = (0.50, 0.47, 0.42)
TILE_WHITE: Color = (0.82, 0.82, 0.78)
GROUT: Color = (0.55, 0.55, 0.53)
STONE: Color = (0.50, 0.48, 0.45)
IRON: Color = (0.07, 0.07, 0.08)
CHROME: Color = (0.66, 0.68, 0.71)
ENAMEL: Color = (0.88, 0.88, 0.84)
CREAM: Color = (0.74, 0.68, 0.54)
CREAM_DARK: Color = (0.52, 0.47, 0.37)
RUBBER: Color = (0.06, 0.06, 0.065)
BENCH_TINT: Color = (0.92, 0.80, 0.66)
WORKTOP_TINT: Color = (0.58, 0.50, 0.44)


def _tone(color: Color, k: float) -> Color:
    return (min(color[0] * k, 1.0), min(color[1] * k, 1.0), min(color[2] * k, 1.0))


def _fabric(kit: Kit, rng: random.Random, group: str, bm: bmesh.types.BMesh, matrix: Matrix, color: Color, tile_m: float = 0.25):
    """`Kit.fabric` with its own random numbers."""
    mk.uv_grain(bm, tile_m, 0, (rng.random(), rng.random()))
    return kit.add(group, bm, matrix, "M_Fabric", color)


def _ring(radius: float, thickness: float, sides: int = 12) -> bmesh.types.BMesh:
    """A ring in the local XZ plane, centred on the origin."""
    points = [(radius * math.cos(2.0 * math.pi * i / sides), 0.0, radius * math.sin(2.0 * math.pi * i / sides)) for i in range(sides)]
    return mk.tube(points, thickness, 6, closed=True)


def _ball(radius: float, segments: int = 10) -> bmesh.types.BMesh:
    profile = [(radius * math.sin(math.pi * i / 6.0), -radius * math.cos(math.pi * i / 6.0)) for i in range(7)]
    profile[0], profile[-1] = (0.0, -radius), (0.0, radius)
    return mk.lathe(profile, segments)


# ----------------------------------------------------------------------------------------------
# Masonry
# ----------------------------------------------------------------------------------------------

def masonry_sheet(kit: Kit, group: str, a: Sequence[float], b: Sequence[float], z0: float, z1: float, rng: random.Random,
                  unit: Tuple[float, float] = (0.24, 0.065), joint: float = 0.010, bond: float = 0.5, start: float = 0.0,
                  color: Color = MASONRY, joint_color: Color = MORTAR, spread: Tuple[float, float] = (0.82, 1.14), dark: float = 0.08) -> None:
    """Bricks (or tiles) on the upright rectangle over the floor line `a` -> `b`, from `z0` to `z1`; it faces the left
    of that line. One connected sheet of quads (so it is one lightmap island): every brick and every joint is a group
    of faces with its own colour. `unit`: a brick's length and height; `bond`: how far each course is shifted, in
    bricks; `start`: where along the bond the sheet begins (so the courses run on round a corner)."""
    length = math.hypot(b[0] - a[0], b[1] - a[1])
    ux, uy = (b[0] - a[0]) / length, (b[1] - a[1]) / length
    module, course = unit[0] + joint, unit[1] + joint
    shift = module * bond if bond > 0.0 else module
    us = {0.0, round(length, 5)}
    k = int(math.floor(start / shift)) - 1
    while k * shift - start - joint * 0.5 < length:
        for u in (k * shift - start - joint * 0.5, k * shift - start + joint * 0.5):
            if 0.006 < u < length - 0.006:
                us.add(round(u, 5))
        k += 1
    columns = sorted(us)
    rows = [z0]
    n = 0
    while True:
        top = z0 + n * course + unit[1]
        if top >= z1 - 0.004:
            break
        rows.append(top)
        if top + joint >= z1 - 0.004:
            break
        rows.append(top + joint)
        n += 1
    rows.append(z1)
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    grid = [[bm.verts.new((a[0] + ux * u, a[1] + uy * u, z)) for u in columns] for z in rows]
    tones = {}
    colors: List[Color] = []
    for j in range(len(rows) - 1):
        zm = (rows[j] + rows[j + 1]) * 0.5 - z0
        index = int(math.floor(zm / course))
        in_joint = zm - index * course > unit[1]
        offset = (index % 2) * module * bond
        for i in range(len(columns) - 1):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
            t = ((columns[i] + columns[i + 1]) * 0.5 + start - offset) / module
            if in_joint or abs(t - round(t)) * module < joint * 0.5 + 1e-4:
                colors.append(joint_color)
                continue
            key = (index, int(math.floor(t)))
            if key not in tones:
                tones[key] = rng.uniform(spread[0], spread[1]) * (0.66 if rng.random() < dark else 1.0)
            colors.append(_tone(color, tones[key]))
    obj = kit.add(group, bm, IDENTITY, "M_Paint", mk.WHITE, smooth=False)
    data = obj.data.color_attributes[mk.COLOR_NAME].data
    for poly, face_color in zip(obj.data.polygons, colors):
        linear = mk.linear_color(face_color)
        for loop_index in poly.loop_indices:
            data[loop_index].color = linear


def build_chimney(kit: Kit) -> None:
    """The masonry chimney in the south-east corner, floor to ceiling: the three brick faces the room sees, and the
    soot door at its foot. The stack goes on above the ceiling in `arena_engine`."""
    rng = random.Random(881)
    outline = L.chimney_outline()
    run = 0.0
    for a, b in zip(outline[:-1], outline[1:]):
        masonry_sheet(kit, "Shell", a, b, 0.0, L.HEIGHT, rng, start=run)
        run += math.hypot(b[0] - a[0], b[1] - a[1])
    # The soot door in the face towards the door (the last one, which looks west).
    a, b = outline[-2], outline[-1]
    frame = place(((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5, 0.42), rot_z_deg=90.0)          # local +Y: out of the face
    kit.paint("Detail", mk.box(0.20, 0.014, 0.24, 0.004), frame @ place((0.0, 0.007, 0.0)), IRON, "M_Iron")
    kit.paint("Detail", mk.box(0.16, 0.010, 0.20, 0.004), frame @ place((0.0, 0.017, 0.0)), _tone(IRON, 1.5), "M_Iron")
    kit.paint("Detail", mk.box(0.018, 0.016, 0.05, 0.003), frame @ place((0.055, 0.028, 0.0)), IRON, "M_Iron")
    for sz in (-1.0, 1.0):
        kit.paint("Detail", mk.box(0.03, 0.008, 0.016, 0.002), frame @ place((-0.085, 0.016, sz * 0.07)), IRON, "M_Iron")


def build_heat_shield(kit: Kit) -> None:
    """Brickwork on the two walls beside the chimney, as far as the hearth's tiles reach: no wood within reach of the
    stove. A stone ledge lies on each."""
    rng = random.Random(883)
    hx, hy = L.HALF_X, L.HALF_Y
    side = L.CHIMNEY["size"]
    reach = L.STOVE["hearth"] - side
    out, top = 0.045, 1.24
    # East wall, north of the chimney (faces west); south wall, west of the chimney (faces north).
    masonry_sheet(kit, "Shell", (hx - out, -hy + side + reach), (hx - out, -hy + side), 0.0, top, rng)
    masonry_sheet(kit, "Shell", (hx - side, -hy + out), (hx - side - reach, -hy + out), 0.0, top, rng, start=0.12)
    ledge = out + 0.02
    kit.paint("Shell", mk.box(ledge, reach + 0.02, 0.035, 0.006), place((hx - ledge * 0.5, -hy + side + reach * 0.5 + 0.01, top + 0.0175)), STONE)
    kit.paint("Shell", mk.box(reach + 0.02, ledge, 0.035, 0.006), place((hx - side - reach * 0.5 - 0.01, -hy + ledge * 0.5, top + 0.0175)), STONE)
    kit.paint("Shell", mk.box(out, 0.014, top, 0.0), place((hx - out * 0.5, -hy + side + reach + 0.007, top * 0.5)), _tone(MASONRY, 0.9))
    kit.paint("Shell", mk.box(0.014, out, top, 0.0), place((hx - side - reach - 0.007, -hy + out * 0.5, top * 0.5)), _tone(MASONRY, 0.9))


def build_hearth_tools(kit: Kit) -> None:
    """A stand with a poker, a shovel and a brush on the hearth's tiles, by the east wall."""
    frame = place((L.HALF_X - 0.21, -L.HALF_Y + 1.30, L.HEARTH_TOP_Z), rot_z_deg=90.0)      # local X along the wall, +Y into the room
    kit.paint("Detail", mk.cylinder(0.085, 0.014, 16, 0.003), frame @ place((0.0, 0.0, 0.007)), IRON, "M_Iron")
    kit.paint("Detail", mk.tube([(0.0, 0.0, 0.014), (0.0, 0.0, 0.66)], 0.007, 8), frame, IRON, "M_Iron")
    kit.paint("Detail", mk.tube([(-0.10, 0.0, 0.62), (0.10, 0.0, 0.62)], 0.006, 8), frame, IRON, "M_Iron")
    kit.paint("Detail", _ball(0.014, 8), frame @ place((0.0, 0.0, 0.672)), IRON, "M_Iron")
    y = 0.022
    kit.paint("Detail", mk.tube([(-0.08, y, 0.612), (-0.08, y, 0.13), (-0.08, y + 0.035, 0.10)], 0.005, 6), frame, IRON, "M_Iron")
    kit.paint("Detail", mk.tube([(0.0, y, 0.612), (0.0, y, 0.24)], 0.005, 6), frame, IRON, "M_Iron")
    kit.paint("Detail", mk.box(0.085, 0.010, 0.13, 0.003), frame @ place((0.0, y, 0.18)), IRON, "M_Iron")
    kit.paint("Detail", mk.tube([(0.08, y, 0.612), (0.08, y, 0.27)], 0.005, 6), frame, IRON, "M_Iron")
    kit.paint("Detail", mk.box(0.05, 0.028, 0.035, 0.004), frame @ place((0.08, y, 0.255)), (0.42, 0.28, 0.16), "M_Wood")
    kit.paint("Detail", mk.box(0.058, 0.032, 0.085, 0.006), frame @ place((0.08, y, 0.195)), (0.10, 0.08, 0.06))


# ----------------------------------------------------------------------------------------------
# The entry
# ----------------------------------------------------------------------------------------------

def _shoe(kit: Kit, matrix: Matrix, color: Color, sole: Color = RUBBER, length: float = 0.25, width: float = 0.09, shaft: float = 0.0,
          cuff: Optional[Color] = None) -> None:
    """A shoe with its heel at the local origin and its toe along +Y, standing on z = 0. `shaft`: the height of a
    boot's leg above the foot; `cuff`: the colour of a fur rim on it."""
    kit.paint("Detail", mk.box(width + 0.008, length + 0.008, 0.018, 0.005), matrix @ place((0.0, length * 0.5, 0.009)), sole)
    foot = 0.07 if shaft > 0.0 else 0.048
    kit.paint("Detail", mk.box(width, length, foot, 0.02), matrix @ place((0.0, length * 0.5, 0.018 + foot * 0.5)), color)
    if shaft > 0.0:
        kit.paint("Detail", mk.box(width * 0.96, length * 0.44, shaft, 0.014), matrix @ place((0.0, length * 0.22, 0.018 + foot + shaft * 0.5 - 0.012)), color)
        if cuff is not None:
            kit.paint("Detail", mk.box(width + 0.014, length * 0.44 + 0.014, 0.032, 0.012),
                      matrix @ place((0.0, length * 0.22, 0.018 + foot + shaft - 0.02)), cuff)


def _pair(kit: Kit, rng: random.Random, matrix: Matrix, color: Color, **shoe) -> None:
    for side in (-1.0, 1.0):
        _shoe(kit, matrix @ place((side * 0.056, rng.uniform(-0.012, 0.012), 0.0), rot_z_deg=rng.uniform(-5.0, 5.0)), color, **shoe)


def _coat(kit: Kit, rng: random.Random, matrix: Matrix, color: Color, length: float, hood: bool) -> None:
    """A coat on a peg: the peg's tip at the local origin, the wall behind (+Y), the room in front (-Y)."""
    outline = [(-0.05, 0.0), (0.05, 0.0), (0.20, -0.10), (0.225, -length), (-0.225, -length), (-0.20, -0.10)]
    _fabric(kit, rng, "Furniture", mk.prism(outline, 0.10, 0.012), matrix @ place((0.0, 0.0, 0.0), rot_z_deg=90.0), color)
    for side in (-1.0, 1.0):
        _fabric(kit, rng, "Furniture", mk.box(0.085, 0.085, length * 0.70, 0.03),
                matrix @ place((side * 0.235, -0.02, -0.13 - length * 0.35), rot_y_deg=side * 4.0), _tone(color, 0.92))
    if hood:
        _fabric(kit, rng, "Furniture", mk.box(0.25, 0.09, 0.20, 0.04), matrix @ place((0.0, -0.06, -0.16)), _tone(color, 0.85))
    kit.paint("Detail", mk.box(0.010, 0.004, length - 0.30, 0.0), matrix @ place((0.0, -0.052, -0.18 - (length - 0.30) * 0.5)), _tone(color, 0.45))


def build_entry(kit: Kit) -> None:
    """The entry beside the door: a mat, the shoe bench under the coat rack on the west wall, the boot tray and a broom
    by the south wall, the keys and the breaker box by the door, and the slatted screen that parts it from the room."""
    rng = random.Random(887)
    hx, hy = L.HALF_X, L.HALF_Y
    bench, rack, screen = L.BENCH, L.COAT_RACK, L.SCREEN

    # The mat inside the door (thinner than the gap under the leaf, which swings over it).
    _fabric(kit, rng, "Shell", mk.box(0.82, 0.50, 0.008, 0.003), place((L.DOOR["center_x"], -hy + 0.36, 0.004)), (0.30, 0.24, 0.17), 0.08)
    kit.paint("Shell", mk.box(0.86, 0.54, 0.004, 0.0), place((L.DOOR["center_x"], -hy + 0.36, 0.002)), (0.12, 0.10, 0.08))

    # A stop on the threshold, just outside the shut leaf, as a door frame has. (It does not cure the thin bright
    # line under the shut door: that is the threshold's top under the leaf, moonlit in the bake, where the leaf is
    # hidden.)
    doorway = B.wall_matrix("south", L.DOOR["center_x"])     # local: X along the wall, +Y outside
    stop_y = L.DOOR["inset"] + L.DOOR["leaf"] + 0.014
    B._board(kit, rng, (L.DOOR["width"], 0.022, 0.022), doorway @ place((0.0, stop_y, 0.012 + 0.011)), L.WOOD_TINT_DARK, 0.003, group="Shell")

    # The shoe bench: a slatted seat on four legs, a slatted shelf under it.
    frame = B.wall_matrix("west", bench["center_y"])          # local: X along the wall (north), -Y into the room
    w, d, h = bench["width"], bench["depth"], bench["height"]
    ym = -0.02 - d * 0.5
    for i in range(3):
        B._board(kit, rng, (w, d / 3.0 - 0.012, 0.028), frame @ place((0.0, ym + (i - 1) * d / 3.0, h - 0.014)), BENCH_TINT, 0.006, group="Furniture")
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            B._board(kit, rng, (0.045, 0.045, h - 0.028), frame @ place((sx * (w * 0.5 - 0.045), ym + sy * (d * 0.5 - 0.035), (h - 0.028) * 0.5)),
                     _tone(BENCH_TINT, 0.85), 0.005, group="Furniture")
        B._board(kit, rng, (0.022, d - 0.115, 0.05), frame @ place((sx * (w * 0.5 - 0.045), ym, h - 0.058)), _tone(BENCH_TINT, 0.85), 0.004,
                 group="Furniture")
    for sy in (-1.0, 1.0):
        B._board(kit, rng, (w - 0.135, 0.022, 0.05), frame @ place((0.0, ym + sy * (d * 0.5 - 0.035), h - 0.058)), _tone(BENCH_TINT, 0.85), 0.004,
                 group="Furniture")
        B._board(kit, rng, (w - 0.10, 0.125, 0.018), frame @ place((0.0, ym + sy * 0.072, 0.13)), BENCH_TINT, 0.004, group="Furniture")
    shelf_top = 0.139
    _pair(kit, rng, frame @ place((0.28, ym - 0.115, shelf_top)), (0.44, 0.42, 0.40), sole=(0.30, 0.28, 0.26), length=0.23)
    _pair(kit, rng, frame @ place((-0.02, ym - 0.115, shelf_top)), (0.50, 0.14, 0.12), sole=(0.24, 0.20, 0.16), length=0.22, width=0.085)
    # A backpack on the seat's south end, leaning on the wall.
    pack = frame @ place((-0.33, -0.035, h), rot_x_deg=7.0)
    _fabric(kit, rng, "Furniture", mk.box(0.30, 0.17, 0.38, 0.05), pack @ place((0.0, -0.085, 0.19)), (0.10, 0.34, 0.36))
    _fabric(kit, rng, "Detail", mk.box(0.22, 0.05, 0.17, 0.02), pack @ place((0.0, -0.185, 0.12)), (0.07, 0.25, 0.27))
    kit.paint("Detail", mk.tube([(-0.05, -0.085, 0.375), (-0.03, -0.085, 0.41), (0.03, -0.085, 0.41), (0.05, -0.085, 0.375)], 0.008, 6), pack,
              (0.05, 0.05, 0.05))

    # The coat rack: a board with six pegs, a shelf for hats on brackets above it.
    z = rack["z"]
    rw = rack["width"]
    B._board(kit, rng, (rw, 0.022, 0.11), frame @ place((0.0, -0.011, z)), _tone(BENCH_TINT, 0.85), 0.006, group="Furniture")
    pegs = [-0.55 + 0.22 * i for i in range(6)]
    for px in pegs:
        kit.paint("Detail", mk.cylinder(0.011, 0.075, 10), frame @ place((px, -0.022 - 0.0375, z - 0.005), rot_x_deg=90.0), _tone(BENCH_TINT, 0.6),
                  "M_Wood")
        kit.paint("Detail", mk.cylinder(0.017, 0.012, 10, 0.003), frame @ place((px, -0.022 - 0.075, z - 0.005), rot_x_deg=90.0),
                  _tone(BENCH_TINT, 0.6), "M_Wood")
    shelf_z = z + 0.17
    B._board(kit, rng, (rw, 0.20, 0.02), frame @ place((0.0, -0.10, shelf_z)), BENCH_TINT, 0.005, group="Furniture")
    for bx in (-rw * 0.5 + 0.12, 0.0, rw * 0.5 - 0.12):
        kit.paint("Detail", mk.prism([(0.0, 0.0), (-0.16, 0.0), (0.0, -0.10)], 0.02), frame @ place((bx, 0.0, shelf_z - 0.01)), _tone(BENCH_TINT, 0.6),
                  "M_Wood")
    # Three coats on every other peg (the pegs between stay free), each a little farther from the wall or turned,
    # so that their sleeves do not lie in one plane. The last peg, by the screen, carries only a scarf.
    hung = [(0, (0.10, 0.14, 0.27), 0.78, True, -0.100, 4.0), (2, (0.52, 0.11, 0.09), 0.70, True, -0.135, -5.0),
            (4, (0.25, 0.29, 0.17), 0.80, False, -0.105, 3.0)]
    for peg, color, length, hood, out, turn in hung:
        _coat(kit, rng, frame @ place((pegs[peg], out, z - 0.02), rot_z_deg=turn), color, length, hood)
    # A scarf over the last peg; on the shelf a knitted hat with a pompom, a folded scarf and a pair of gloves.
    _fabric(kit, rng, "Detail", mk.box(0.09, 0.02, 0.62, 0.008), frame @ place((pegs[5] - 0.035, -0.085, z - 0.33)), (0.70, 0.62, 0.46), 0.10)
    _fabric(kit, rng, "Detail", mk.box(0.09, 0.02, 0.50, 0.008), frame @ place((pegs[5] + 0.03, -0.108, z - 0.27)), (0.70, 0.62, 0.46), 0.10)
    top = frame @ place((0.0, -0.10, shelf_z + 0.01))
    hat = [(0.094, 0.0), (0.098, 0.035), (0.088, 0.075), (0.058, 0.11), (0.0, 0.122)]
    _fabric(kit, rng, "Detail", mk.lathe(hat, 12, cap_start=True), top @ place((-0.36, 0.0, 0.0)), (0.13, 0.26, 0.42), 0.08)
    _fabric(kit, rng, "Detail", _ball(0.032, 8), top @ place((-0.36, 0.0, 0.145)), (0.82, 0.80, 0.74), 0.05)
    _fabric(kit, rng, "Detail", mk.box(0.24, 0.13, 0.055, 0.02), top @ place((0.10, -0.005, 0.0275), rot_z_deg=6.0), (0.56, 0.16, 0.14), 0.10)
    for gx, turn in ((0.40, -14.0), (0.47, 10.0)):
        _fabric(kit, rng, "Detail", mk.box(0.085, 0.15, 0.03, 0.012), top @ place((gx, -0.01, 0.015), rot_z_deg=turn), (0.20, 0.20, 0.22), 0.06)

    # The boot tray by the south wall, in the corner behind the opened door: three pairs of winter boots, toes to the wall.
    south = B.wall_matrix("south", -hx + 0.64)                # local: X along the wall (west), -Y into the room
    tray_w, tray_d = 0.72, 0.34
    tray: Color = (0.09, 0.10, 0.11)
    kit.paint("Detail", mk.box(tray_w, tray_d, 0.010, 0.003), south @ place((0.0, -0.03 - tray_d * 0.5, 0.005)), tray, "M_Gloss")
    for sy in (-1.0, 1.0):
        kit.paint("Detail", mk.box(tray_w, 0.012, 0.028, 0.004), south @ place((0.0, -0.03 - tray_d * 0.5 + sy * (tray_d * 0.5 - 0.006), 0.014)), tray,
                  "M_Gloss")
    for sx in (-1.0, 1.0):
        kit.paint("Detail", mk.box(0.012, tray_d, 0.028, 0.004), south @ place((sx * (tray_w * 0.5 - 0.006), -0.03 - tray_d * 0.5, 0.014)), tray,
                  "M_Gloss")
    heel = -0.03 - tray_d + 0.035
    _pair(kit, rng, south @ place((-0.225, heel, 0.010)), (0.11, 0.15, 0.28), shaft=0.16, cuff=(0.80, 0.78, 0.72), length=0.26)
    _pair(kit, rng, south @ place((0.0, heel, 0.010)), (0.50, 0.12, 0.10), shaft=0.13, length=0.24, width=0.085)
    _pair(kit, rng, south @ place((0.225, heel, 0.010)), (0.32, 0.21, 0.13), shaft=0.19, cuff=(0.20, 0.14, 0.09), length=0.27, width=0.095)
    # A broom for the snow on the boots, leaning in the corner.
    kit.paint("Detail", mk.tube([(-hx + 0.13, -hy + 0.15, 0.08), (-hx + 0.045, -hy + 0.045, 1.34)], 0.012, 8), IDENTITY, (0.62, 0.48, 0.30), "M_Wood")
    head = place((-hx + 0.135, -hy + 0.155, 0.0), rot_z_deg=-40.0)
    kit.paint("Detail", mk.box(0.26, 0.045, 0.04, 0.008), head @ place((0.0, 0.0, 0.085)), (0.46, 0.32, 0.20), "M_Wood")
    kit.paint("Detail", mk.box(0.25, 0.04, 0.065, 0.006), head @ place((0.0, 0.0, 0.034)), (0.56, 0.44, 0.22))

    # The keys on their board above the light switch.
    switch = L.LIGHT_SWITCH
    keys = B.wall_matrix(switch["wall"], switch["along"], switch["z"] + 0.33)
    B._board(kit, rng, (0.20, 0.012, 0.06), keys @ place((0.0, -0.006, 0.0)), BENCH_TINT, 0.004, group="Detail")
    for index, kx in enumerate((-0.07, 0.0, 0.07)):
        kit.paint("Detail", mk.cylinder(0.004, 0.03, 6), keys @ place((kx, -0.012 - 0.015, -0.006), rot_x_deg=90.0), B.BRASS, "M_Gloss")
        if index == 1:
            continue
        kit.paint("Detail", _ring(0.013, 0.0016, 10), keys @ place((kx, -0.036, -0.019)), B.ALUMINIUM, "M_Gloss")
        kit.paint("Detail", mk.box(0.009, 0.002, 0.044, 0.0), keys @ place((kx - 0.004, -0.036, -0.052), rot_y_deg=8.0), B.ALUMINIUM, "M_Gloss")
        if index == 0:
            kit.paint("Detail", mk.box(0.022, 0.004, 0.034, 0.004), keys @ place((kx + 0.012, -0.038, -0.055), rot_y_deg=-10.0), (0.62, 0.10, 0.08),
                      "M_Gloss")

    # The breaker box west of the door, its conduit going up and into the wall under the fairy lights.
    box = B.wall_matrix("south", L.DOOR["center_x"] - 0.74, 1.72)
    grey: Color = (0.58, 0.59, 0.58)
    kit.paint("Detail", mk.box(0.26, 0.085, 0.34, 0.008), box @ place((0.0, -0.0425, 0.0)), grey, "M_Gloss")
    kit.paint("Detail", mk.box(0.225, 0.006, 0.30, 0.004), box @ place((0.0, -0.088, 0.0)), _tone(grey, 1.15), "M_Gloss")
    kit.paint("Detail", mk.box(0.17, 0.004, 0.052, 0.0), box @ place((0.0, -0.0915, 0.05)), (0.05, 0.05, 0.06), "M_Gloss")
    for i in range(6):
        kit.paint("Detail", mk.box(0.014, 0.008, 0.024, 0.002), box @ place((-0.06 + 0.024 * i, -0.094, 0.05 + (0.006 if i else -0.006))),
                  (0.62, 0.10, 0.08) if i == 0 else B.PLASTIC_WHITE, "M_Gloss")
    kit.paint("Detail", mk.box(0.016, 0.008, 0.03, 0.002), box @ place((0.095, -0.093, -0.02)), IRON, "M_Iron")
    kit.paint("Detail", mk.tube(mk.round_corners([(0.06, -0.035, 0.17), (0.06, -0.035, 0.44), (0.06, 0.0, 0.47)], 0.02), 0.011, 8), box, grey)

    # The slatted screen: a post on the wall, a post at its free end, two rails and upright slats between them.
    y, length, height = screen["y"], screen["length"], screen["height"]
    tint = _tone(BENCH_TINT, 0.80)
    B._board(kit, rng, (0.04, 0.05, height), place((-hx + 0.02, y, height * 0.5)), tint, 0.005, group="Furniture")
    B._board(kit, rng, (0.06, 0.06, height + 0.03), place((-hx + length - 0.03, y, (height + 0.03) * 0.5)), tint, 0.008, group="Furniture")
    x0, x1 = -hx + 0.04, -hx + length - 0.06
    for rail_z in (0.11, height - 0.06):
        B._board(kit, rng, (x1 - x0, 0.04, 0.05), place(((x0 + x1) * 0.5, y, rail_z)), tint, 0.005, group="Furniture")
    slats = 11
    for i in range(slats):
        sx = x0 + 0.045 + (x1 - x0 - 0.09) * i / (slats - 1)
        B._board(kit, rng, (0.05, 0.016, height - 0.06 - 0.11 - 0.05), place((sx, y, (height - 0.06 + 0.11) * 0.5)), BENCH_TINT, 0.004, group="Furniture")


# ----------------------------------------------------------------------------------------------
# The tea corner
# ----------------------------------------------------------------------------------------------

def _mug(kit: Kit, matrix: Matrix, color: Color, turn: float = 0.0) -> None:
    """A mug standing on the local origin, its handle towards local +X turned by `turn` degrees."""
    profile = [(0.0, 0.0), (0.034, 0.0), (0.038, 0.008), (0.040, 0.085), (0.035, 0.085), (0.033, 0.014), (0.0, 0.014)]
    at = matrix @ place((0.0, 0.0, 0.0), rot_z_deg=turn)
    kit.paint("Detail", mk.lathe(profile, 14), at, color, "M_Gloss")
    kit.paint("Detail", mk.tube([(0.038, 0.0, 0.068), (0.060, 0.0, 0.062), (0.066, 0.0, 0.044), (0.058, 0.0, 0.026), (0.038, 0.0, 0.022)], 0.005, 6),
              at, color, "M_Gloss")


def build_tea_corner(kit: Kit) -> None:
    """The tea corner on the west wall, in the north-west corner: a counter with a sink, a tap and a small boiler over
    it, white tiles behind, the tea cabinet on the wall, the tea things on the top, a towel and a bin."""
    rng = random.Random(889)
    hx, hy = L.HALF_X, L.HALF_Y
    c = L.COUNTER
    w, d, top = c["width"], c["depth"], c["top_z"]
    frame = B.wall_matrix("west", c["center_y"])              # local: X along the wall (north), -Y into the room
    out = 0.034                                               # the tiles stand off the wall, over the panelling's rail
    slab = 0.035
    kick = 0.09
    body_h = top - slab - kick
    depth = d - 0.02                                          # the carcass; the top overhangs it by 2 cm
    # Tiles behind the counter, from its top up; a wooden strip on them.
    y0, y1 = c["center_y"] - w * 0.5, c["center_y"] + w * 0.5
    tiles_top = top + 0.43
    masonry_sheet(kit, "Shell", (-hx + out, y0), (-hx + out, y1), top - 0.01, tiles_top, rng, unit=(0.10, 0.10), joint=0.006, bond=0.0,
                  color=TILE_WHITE, joint_color=GROUT, spread=(0.95, 1.04), dark=0.0)
    B._board(kit, rng, (w, out + 0.012, 0.022), frame @ place((0.0, -(out + 0.012) * 0.5, tiles_top + 0.011)), WORKTOP_TINT, 0.004, group="Shell")
    kit.paint("Shell", mk.box(0.012, out, tiles_top - top + 0.01, 0.0), frame @ place((-w * 0.5 - 0.006, -out * 0.5, (tiles_top + top - 0.01) * 0.5)),
              TILE_WHITE)

    # The carcass: a recessed kick board, two sides, three doors with a dark gap behind them. Open under the top,
    # so the sink can hang in it.
    kit.paint("Furniture", mk.box(w - 0.04, depth - 0.06, kick, 0.0), frame @ place((0.0, -(depth - 0.06) * 0.5, kick * 0.5)), (0.14, 0.12, 0.10))
    for sx in (-1.0, 1.0):
        kit.paint("Furniture", mk.box(0.018, depth, body_h, 0.003), frame @ place((sx * (w * 0.5 - 0.009), -depth * 0.5, kick + body_h * 0.5)), CREAM)
    kit.paint("Furniture", mk.box(w - 0.036, 0.004, body_h, 0.0), frame @ place((0.0, -depth + 0.024, kick + body_h * 0.5)), (0.10, 0.08, 0.07))
    door_w = (w - 0.036) / 3.0
    for i in range(3):
        dx = (i - 1) * door_w
        kit.paint("Furniture", mk.box(door_w - 0.006, 0.018, body_h - 0.008, 0.004), frame @ place((dx, -depth + 0.009, kick + body_h * 0.5)), CREAM)
        kit.paint("Detail", mk.box(door_w - 0.09, 0.006, body_h - 0.10, 0.003), frame @ place((dx, -depth - 0.002, kick + body_h * 0.5)),
                  _tone(CREAM, 1.08))
        knob_x = dx + (0.0 if i == 1 else (1 - i) * (door_w * 0.5 - 0.05))
        kit.paint("Detail", mk.cylinder(0.014, 0.022, 10, 0.003), frame @ place((knob_x, -depth - 0.014, kick + body_h - 0.07), rot_x_deg=90.0),
                  B.BRASS, "M_Gloss")

    # The top, in four boards round the sink's hole.
    sink_x, sink_y = 0.34, -0.30                              # the bowl's middle
    bowl_w, bowl_d, bowl_h = 0.42, 0.34, 0.15
    reach = d + 0.012
    z = top - slab * 0.5
    left0, left1 = -w * 0.5 - 0.006, sink_x - bowl_w * 0.5
    right0, right1 = sink_x + bowl_w * 0.5, w * 0.5 + 0.006
    B._board(kit, rng, (left1 - left0, reach, slab), frame @ place(((left0 + left1) * 0.5, -reach * 0.5, z)), WORKTOP_TINT, 0.003, group="Furniture")
    B._board(kit, rng, (right1 - right0, reach, slab), frame @ place(((right0 + right1) * 0.5, -reach * 0.5, z)), WORKTOP_TINT, 0.003, group="Furniture")
    front0 = sink_y - bowl_d * 0.5
    back1 = sink_y + bowl_d * 0.5
    B._board(kit, rng, (bowl_w, reach + front0, slab), frame @ place((sink_x, (front0 - reach) * 0.5, z)), WORKTOP_TINT, 0.003, group="Furniture")
    B._board(kit, rng, (bowl_w, -back1, slab), frame @ place((sink_x, back1 * 0.5, z)), WORKTOP_TINT, 0.003, group="Furniture")
    # The enamel bowl with its rim on the top and the drain in its floor.
    wall_t = 0.008
    kit.paint("Furniture", mk.box(bowl_w, bowl_d, wall_t, 0.0), frame @ place((sink_x, sink_y, top - bowl_h)), ENAMEL, "M_Gloss")
    for sx in (-1.0, 1.0):
        kit.paint("Furniture", mk.box(wall_t, bowl_d, bowl_h, 0.0), frame @ place((sink_x + sx * (bowl_w - wall_t) * 0.5, sink_y, top - bowl_h * 0.5)),
                  ENAMEL, "M_Gloss")
        kit.paint("Detail", mk.box(0.022, bowl_d + 0.03, 0.007, 0.003), frame @ place((sink_x + sx * (bowl_w * 0.5 + 0.004), sink_y, top + 0.0025)),
                  ENAMEL, "M_Gloss")
    for sy in (-1.0, 1.0):
        kit.paint("Furniture", mk.box(bowl_w, wall_t, bowl_h, 0.0), frame @ place((sink_x, sink_y + sy * (bowl_d - wall_t) * 0.5, top - bowl_h * 0.5)),
                  ENAMEL, "M_Gloss")
        kit.paint("Detail", mk.box(bowl_w + 0.03, 0.022, 0.007, 0.003), frame @ place((sink_x, sink_y + sy * (bowl_d * 0.5 + 0.004), top + 0.0025)),
                  ENAMEL, "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.024, 0.004, 12), frame @ place((sink_x, sink_y, top - bowl_h + 0.006)), _tone(CHROME, 0.5), "M_Gloss")

    # The tap behind the bowl: a swan neck and two handles (red, blue).
    tap_y = back1 * 0.5 - out * 0.5
    kit.paint("Detail", mk.cylinder(0.024, 0.018, 12, 0.003), frame @ place((sink_x, tap_y, top + 0.009)), CHROME, "M_Gloss")
    neck = mk.round_corners([(sink_x, tap_y, top), (sink_x, tap_y, top + 0.23), (sink_x, tap_y - 0.17, top + 0.23), (sink_x, tap_y - 0.17, top + 0.185)],
                            0.04)
    kit.paint("Detail", mk.tube(neck, 0.011, 10), frame, CHROME, "M_Gloss")
    for sx, cap in ((-1.0, (0.62, 0.10, 0.08)), (1.0, (0.10, 0.22, 0.52))):
        kit.paint("Detail", mk.cylinder(0.015, 0.034, 10, 0.003), frame @ place((sink_x + sx * 0.075, tap_y, top + 0.017)), CHROME, "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.016, 0.006, 10), frame @ place((sink_x + sx * 0.075, tap_y, top + 0.037)), cap, "M_Gloss")
    # The small boiler on the wall over the tap, its two pipes down to it.
    boiler_z, boiler_r, boiler_h = 1.53, 0.125, 0.34
    boiler_y = -out - 0.02 - boiler_r
    kit.paint("Furniture", mk.cylinder(boiler_r, boiler_h, 20, 0.03), frame @ place((sink_x, boiler_y, boiler_z)), ENAMEL, "M_Gloss")
    kit.paint("Detail", mk.box(0.20, out + 0.02, 0.05, 0.004), frame @ place((sink_x, -(out + 0.02) * 0.5, boiler_z + 0.08)), IRON, "M_Iron")
    kit.paint("Detail", mk.cylinder(0.017, 0.022, 10, 0.003), frame @ place((sink_x + 0.055, boiler_y - 0.05, boiler_z - boiler_h * 0.5 - 0.008)),
              (0.62, 0.10, 0.08), "M_Gloss")
    for sx in (-1.0, 1.0):
        px = sink_x + sx * 0.04
        pipe = mk.round_corners([(px, boiler_y + 0.04, boiler_z - boiler_h * 0.5 + 0.01), (px, boiler_y + 0.04, top + 0.34), (px, tap_y + 0.012, top + 0.27),
                                 (px, tap_y + 0.012, top + 0.005)], 0.03)
        kit.paint("Detail", mk.tube(pipe, 0.006, 8), frame, CHROME, "M_Gloss")

    # The tea cabinet on the wall over the counter's south half: a door on its left, open shelves on its right.
    cab_x, cab_w, cab_d, cab_z, cab_h = -0.36, 0.74, 0.25, top + 0.52, 0.56
    board = 0.016
    back = 0.0                                                # above the tiles: flat on the wall
    for bz in (cab_z + board * 0.5, cab_z + cab_h - board * 0.5):
        kit.paint("Furniture", mk.box(cab_w, cab_d, board, 0.003), frame @ place((cab_x, back - cab_d * 0.5, bz)), CREAM)
    for bx in (cab_x - cab_w * 0.5 + board * 0.5, cab_x, cab_x + cab_w * 0.5 - board * 0.5):
        kit.paint("Furniture", mk.box(board, cab_d - 0.004, cab_h - 2.0 * board, 0.002), frame @ place((bx, back - cab_d * 0.5, cab_z + cab_h * 0.5)),
                  CREAM)
    kit.paint("Furniture", mk.box(cab_w - 0.01, 0.006, cab_h - 0.01, 0.0), frame @ place((cab_x, back - 0.003, cab_z + cab_h * 0.5)), CREAM_DARK)
    mid_z = cab_z + cab_h * 0.5
    kit.paint("Furniture", mk.box(cab_w * 0.5 - board, cab_d - 0.02, 0.012, 0.002), frame @ place((cab_x + cab_w * 0.25, back - cab_d * 0.5 + 0.01, mid_z)),
              CREAM)
    # Behind the door (a moving part, `props.build_tea_things`): a shelf with jars and packets; the tea stands under it.
    left_mid = cab_x - cab_w * 0.25
    kit.paint("Furniture", mk.box(cab_w * 0.5 - board, cab_d - 0.03, 0.012, 0.002), frame @ place((left_mid, back - cab_d * 0.5 + 0.01, mid_z)), CREAM)
    for jar_x, jar_h, jar_color in ((-0.11, 0.12, (0.70, 0.62, 0.44)), (0.0, 0.09, (0.34, 0.20, 0.12)), (0.10, 0.13, (0.62, 0.66, 0.60))):
        kit.paint("Detail", mk.cylinder(0.038, jar_h, 14, 0.004), frame @ place((left_mid + jar_x, back - cab_d * 0.5, mid_z + 0.006 + jar_h * 0.5)), jar_color,
                  "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.040, 0.016, 14, 0.004), frame @ place((left_mid + jar_x, back - cab_d * 0.5, mid_z + 0.006 + jar_h + 0.006)),
                  (0.62, 0.10, 0.08), "M_Gloss")
    kit.paint("Detail", mk.box(0.07, 0.05, 0.15, 0.003), frame @ place((left_mid - 0.12, back - 0.09, cab_z + board + 0.075), rot_z_deg=6.0), (0.78, 0.74, 0.62))
    kit.paint("Detail", mk.box(0.06, 0.05, 0.11, 0.003), frame @ place((left_mid + 0.125, back - 0.08, cab_z + board + 0.055), rot_z_deg=-9.0), (0.22, 0.34, 0.50))
    shelf_y = back - cab_d * 0.5 - 0.01
    tins = [((0.56, 0.12, 0.10), 0.115), ((0.16, 0.34, 0.22), 0.10), ((0.72, 0.56, 0.16), 0.125)]
    for i, (color, height) in enumerate(tins):
        tx = cab_x + 0.085 + 0.105 * i
        kit.paint("Detail", mk.cylinder(0.042, height, 14, 0.003), frame @ place((tx, shelf_y, mid_z + 0.006 + height * 0.5)), color, "M_Gloss")
        kit.paint("Detail", mk.cylinder(0.044, 0.014, 14, 0.003), frame @ place((tx, shelf_y, mid_z + 0.006 + height + 0.005)), _tone(color, 0.6),
                  "M_Gloss")
    # The mugs on the lower shelf and on the tray are loose things (`props.build_tea_things`).

    # The tea things on the top: a pot and two mugs on a tray, a sugar jar, a cocoa tin, a folded cloth.
    on_top = frame @ place((0.0, 0.0, top))
    B._board(kit, rng, (0.34, 0.22, 0.012), on_top @ place((-0.42, -0.30, 0.006)), BENCH_TINT, 0.004, group="Detail")
    pot = on_top @ place((-0.50, -0.30, 0.012), rot_z_deg=-115.0)
    glaze: Color = (0.30, 0.15, 0.09)
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.058, 0.0), (0.084, 0.028), (0.090, 0.066), (0.074, 0.106), (0.048, 0.122), (0.0, 0.122)], 16), pot, glaze,
              "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.05, 0.012, 14, 0.003), pot @ place((0.0, 0.0, 0.126)), _tone(glaze, 0.85), "M_Gloss")
    kit.paint("Detail", _ball(0.013, 8), pot @ place((0.0, 0.0, 0.142)), _tone(glaze, 0.85), "M_Gloss")
    kit.paint("Detail", mk.tube([(0.078, 0.0, 0.045), (0.118, 0.0, 0.070), (0.140, 0.0, 0.108)], 0.011, 8), pot, glaze, "M_Gloss")
    kit.paint("Detail", mk.tube([(-0.070, 0.0, 0.100), (-0.112, 0.0, 0.094), (-0.122, 0.0, 0.062), (-0.108, 0.0, 0.034), (-0.078, 0.0, 0.030)], 0.007, 6),
              pot, glaze, "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.040, 0.10, 14, 0.004), on_top @ place((-0.66, -0.13, 0.05)), (0.70, 0.76, 0.74), "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.042, 0.016, 14, 0.004), on_top @ place((-0.66, -0.13, 0.106)), (0.62, 0.10, 0.08), "M_Gloss")
    kit.paint("Detail", mk.box(0.075, 0.075, 0.115, 0.006), on_top @ place((-0.56, -0.12, 0.0575), rot_z_deg=12.0), (0.74, 0.58, 0.14), "M_Gloss")
    _fabric(kit, rng, "Detail", mk.box(0.20, 0.14, 0.014, 0.005), on_top @ place((-0.63, -0.45, 0.007), rot_z_deg=-8.0), (0.74, 0.20, 0.15), 0.06)
    # A saucer beside the sink, for the bags that have done their work.
    kit.paint("Detail", mk.lathe([(0.0, 0.0), (0.034, 0.0), (0.058, 0.010), (0.056, 0.013), (0.033, 0.004), (0.0, 0.004)], 18),
              on_top @ place((L.TEA["saucer"][0], L.TEA["saucer"][1], 0.0)), (0.80, 0.78, 0.70), "M_Gloss")

    # A towel on a rail on the door under the sink.
    towel_x = door_w
    rail_y = -depth - 0.034
    rail_z = kick + body_h - 0.13
    kit.paint("Detail", mk.tube([(towel_x - 0.15, -depth - 0.006, rail_z), (towel_x - 0.15, rail_y, rail_z), (towel_x + 0.15, rail_y, rail_z),
                                 (towel_x + 0.15, -depth - 0.006, rail_z)], 0.006, 8), frame, CHROME, "M_Gloss")
    towel: Color = (0.80, 0.78, 0.70)
    _fabric(kit, rng, "Detail", mk.box(0.22, 0.016, 0.36, 0.006), frame @ place((towel_x, rail_y - 0.004, rail_z - 0.17)), towel, 0.06)
    for stripe in (0.06, 0.11):
        _fabric(kit, rng, "Detail", mk.box(0.222, 0.018, 0.022, 0.004), frame @ place((towel_x, rail_y - 0.004, rail_z - 0.35 + stripe)), (0.62, 0.14, 0.12),
                0.06)

    # The pedal bin on the west wall, immediately to the left (south) of the kitchen counter, pedal facing into the room.
    bin_at = place((-hx + 0.24, c["center_y"] - w * 0.5 - 0.22, 0.0), rot_z_deg=90.0)
    bin_color: Color = (0.34, 0.40, 0.36)
    kit.paint("Furniture", mk.cylinder(0.13, 0.36, 18, 0.01), bin_at @ place((0.0, 0.0, 0.18)), bin_color, "M_Gloss")
    kit.paint("Detail", mk.cylinder(0.136, 0.03, 18, 0.012), bin_at @ place((0.0, 0.0, 0.375)), _tone(bin_color, 0.7), "M_Gloss")
    kit.paint("Detail", mk.box(0.07, 0.05, 0.012, 0.003), bin_at @ place((0.0, -0.15, 0.012)), IRON, "M_Iron")


# ----------------------------------------------------------------------------------------------
# The attic hatch and the chair at the PC
# ----------------------------------------------------------------------------------------------

def build_attic_hatch(kit: Kit) -> None:
    """The hatch to the attic in the ceiling, between the middle and the north beam: a board door in a frame, with
    two hinges and a ring to pull it down by."""
    rng = random.Random(891)
    x, y = L.ATTIC_HATCH["position"]
    w, d = L.ATTIC_HATCH["size"]
    h = L.HEIGHT
    planks = 4
    for i in range(planks):
        B._board(kit, rng, (w / planks - 0.004, d, 0.02), place((x - w * 0.5 + w * (i + 0.5) / planks, y, h - 0.012)), L.WOOD_TINT_BEAM, 0.003)
    rim = 0.07
    for sy in (-1.0, 1.0):
        B._board(kit, rng, (w + 2.0 * rim, rim, 0.032), place((x, y + sy * (d + rim) * 0.5, h - 0.016)), L.WOOD_TINT_FRAME, 0.005)
    for sx in (-1.0, 1.0):
        B._board(kit, rng, (rim, d, 0.032), place((x + sx * (w + rim) * 0.5, y, h - 0.016)), L.WOOD_TINT_FRAME, 0.005)
    for sy in (-1.0, 1.0):
        kit.paint("Detail", mk.box(0.11, 0.035, 0.006, 0.002), place((x - w * 0.5 - 0.005, y + sy * d * 0.3, h - 0.035)), IRON, "M_Iron")
    kit.paint("Detail", mk.box(0.03, 0.03, 0.006, 0.002), place((x + w * 0.5 - 0.09, y, h - 0.025)), IRON, "M_Iron")
    kit.paint("Detail", _ring(0.032, 0.004, 12), place((x + w * 0.5 - 0.09, y, h - 0.06)), IRON, "M_Iron")


def build_pc_chair(kit: Kit) -> None:
    """A chair at the desk, pushed aside from the monitor (the player stands in front of it): `builders.build_chair`
    with random numbers of its own."""
    rng = random.Random(893)
    x, y, turn = L.PC_CHAIR["position"][0], L.PC_CHAIR["position"][1], L.PC_CHAIR["rot_z_deg"]
    matrix = place((x, y, 0.0), rot_z_deg=turn)
    tint: Color = (0.94, 0.90, 0.86)
    seat_z = L.SEAT_Z
    half = 0.19

    def board(size: Sequence[float], at: Sequence[float], bevel: float = 0.006) -> None:
        B._board(kit, rng, size, matrix @ place(at), tint, bevel, group="Furniture")

    board((0.44, 0.43, 0.035), (0.0, 0.0, seat_z - 0.0175), 0.012)
    for sx in (-1.0, 1.0):
        board((0.04, 0.04, seat_z - 0.035), (sx * half, -half, (seat_z - 0.035) * 0.5))
        board((0.04, 0.04, seat_z + 0.47), (sx * half, half, (seat_z + 0.47) * 0.5))
        board((0.022, 0.34, 0.04), (sx * half, 0.0, 0.17), 0.004)
        board((0.022, 0.34, 0.05), (sx * half, 0.0, seat_z - 0.06), 0.004)
    for sy in (-half, half):
        board((0.34, 0.022, 0.05), (0.0, sy, seat_z - 0.06), 0.004)
    for rise, height in ((0.20, 0.06), (0.32, 0.06), (0.435, 0.075)):
        board((0.36, 0.022, height), (0.0, half, seat_z + rise))


def build_dressing(kit: Kit) -> None:
    build_chimney(kit)
    build_heat_shield(kit)
    build_hearth_tools(kit)
    build_entry(kit)
    build_tea_corner(kit)
    build_attic_hatch(kit)
    build_pc_chair(kit)
