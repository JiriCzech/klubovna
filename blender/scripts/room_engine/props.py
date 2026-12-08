"""Loose things in the clubhouse: logs, the card game box, the vase, the curtains and the door leaf.

Every prop is built around its own origin in its own group (`Prop_<Name>`), so the room build exports
it as a separate object (`Room_Prop_<Name>`) in the same GLB. Where each one stands goes to room.json.
Props are not lightmapped and are hidden during the light bake: the game moves them.
"""

from __future__ import annotations

import math
import random
from typing import Any, Dict, List, Sequence, Tuple

import bmesh
from mathutils import Matrix, Vector

from . import layout as L
from . import meshkit as mk
from .builders import (ALUMINIUM, BRASS, CABLE_WHITE, KOMODA_TINT, PLASTIC_WHITE, komoda_frame, plinth_top, plug_mesh, shade,
                       shelf_cubby_matrix, socket_floor_point, socket_frame, tray_frame, turntable_frame, wall_matrix)
from .meshkit import Color, Kit, place

IDENTITY = Matrix.Identity(4)

LOG_RADIUS = 0.05
LOG_LENGTH = 0.36
LOG_SIDES = 10
# A log is a prism, not a round cylinder: it rests on a flat side and does not roll away.
LOG_FLAT_RADIUS = LOG_RADIUS * math.cos(math.pi / LOG_SIDES)
# The card game's box: width, depth (lid height), length of the cover, built standing (cover towards -Y)
# and laid flat, cover up, in the shelf. In Godot the edition's look (`CardBox`) replaces this block.
CARD_BOX_SIZE = (0.20, 0.065, 0.24)
CARD_BOX_SPOT = (-0.04, -0.06)                                     # in the compartment: x, y of the centre

# Vase: outer profile (radius, height), wall thickness, glaze colour per profile segment.
VASE_PROFILE: List[Tuple[float, float]] = [(0.050, 0.0), (0.064, 0.035), (0.078, 0.095), (0.070, 0.150), (0.044, 0.200), (0.037, 0.232), (0.050, 0.262)]
VASE_WALL = 0.007
VASE_GLAZE: List[Color] = [L.PETROL, L.CREAM, L.CREAM, L.PETROL, L.CREAM, L.MUSTARD]
VASE_BANDS: List[Tuple[int, int]] = [(0, 2), (2, 4), (4, 6)]      # profile segments per ring of shards
VASE_SECTORS = 5
VASE_SECTOR_STEPS = 4


def _log(kit: Kit) -> None:
    """One log lying along its local X axis, centred on the origin, with a flat side down."""
    turn = place((0.0, 0.0, 0.0), rot_y_deg=90.0) @ Matrix.Rotation(math.pi / LOG_SIDES, 4, "Z")
    bm = mk.cylinder(LOG_RADIUS, LOG_LENGTH, LOG_SIDES, bevel=0.004)
    mk.uv_grain(bm, L.WOOD_TILE, 2, kit.rand_offset())
    kit.add("Prop_Log", bm, turn, "M_Wood", (0.80, 0.70, 0.62))
    for end in (-1.0, 1.0):
        cap = mk.cylinder(LOG_RADIUS * 0.86, 0.004, LOG_SIDES)
        mk.uv_grain(cap, 0.18, 0, kit.rand_offset())
        kit.add("Prop_Log", cap, turn @ place((0.0, 0.0, end * (LOG_LENGTH * 0.5 + 0.001))), "M_Wood", (1.0, 0.93, 0.80))


def _log_placements(kit: Kit) -> List[Matrix]:
    """Three logs stacked on the hearth and four standing in the basket, none touching another."""
    out: List[Matrix] = []
    gap = 0.002
    half = LOG_RADIUS + gap
    rise = math.sqrt((2.0 * LOG_RADIUS + gap) ** 2 - half ** 2)
    sx, sy, sz = L.LOG_STACK["position"]
    side = 2.0 * math.pi / LOG_SIDES
    for dy, dz in ((-half, LOG_FLAT_RADIUS), (half, LOG_FLAT_RADIUS), (0.0, LOG_FLAT_RADIUS + rise + gap)):
        out.append(place((sx, sy + dy, sz + dz + 0.001)) @ Matrix.Rotation(side * kit.rng.randrange(LOG_SIDES), 4, "X"))
    bx, by = L.LOG_BASKET["position"]
    spread = LOG_RADIUS + 0.006
    for dx, dy in ((-spread, -spread), (spread, -spread), (spread, spread), (-spread, spread)):
        out.append(place((bx + dx, by + dy, L.LOG_BASKET["floor_z"] + LOG_LENGTH * 0.5 + 0.006), rot_y_deg=90.0)
                   @ Matrix.Rotation(side * kit.rng.randrange(LOG_SIDES), 4, "X"))
    return out


def _card_box(kit: Kit) -> None:
    """The clubhouse card game: a dark box built standing, cover towards local -Y, origin in its centre."""
    w, d, h = CARD_BOX_SIZE
    dark = (0.165, 0.137, 0.129)                                    # the edition's card colour
    kit.paint("Prop_CardBox", mk.box(w, d, h, 0.003, 2), IDENTITY, dark)
    kit.paint("Prop_CardBox", mk.box(w - 0.03, 0.003, h * 0.42, 0.0), place((0.0, -d * 0.5 - 0.001, -h * 0.2)), L.CREAM)


def _shard(profile: Sequence[Tuple[float, float]], glaze: Sequence[Color], angle0: float, angle1: float, steps: int
           ) -> Tuple[bmesh.types.BMesh, List[Color]]:
    """A piece of the vase wall between two angles, closed on all sides. Returns the mesh and a colour per face."""
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    angles = [angle0 + (angle1 - angle0) * j / steps for j in range(steps + 1)]
    outer = [[bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in angles] for r, z in profile]
    inner = [[bm.verts.new((max(r - VASE_WALL, 0.004) * math.cos(a), max(r - VASE_WALL, 0.004) * math.sin(a), z)) for a in angles] for r, z in profile]
    colors: List[Color] = []
    inside = (0.30, 0.27, 0.23)
    edge = (0.74, 0.70, 0.62)        # the raw ceramic of a broken edge
    rows = len(profile) - 1
    for i in range(rows):
        for j in range(steps):
            bm.faces.new((outer[i][j], outer[i][j + 1], outer[i + 1][j + 1], outer[i + 1][j]))
            colors.append(glaze[i])
            bm.faces.new((inner[i][j], inner[i + 1][j], inner[i + 1][j + 1], inner[i][j + 1]))
            colors.append(inside)
        bm.faces.new((outer[i][0], outer[i + 1][0], inner[i + 1][0], inner[i][0]))
        colors.append(edge)
        bm.faces.new((outer[i][steps], inner[i][steps], inner[i + 1][steps], outer[i + 1][steps]))
        colors.append(edge)
    for j in range(steps):
        bm.faces.new((outer[0][j], inner[0][j], inner[0][j + 1], outer[0][j + 1]))
        colors.append(edge)
        bm.faces.new((outer[rows][j], outer[rows][j + 1], inner[rows][j + 1], inner[rows][j]))
        colors.append(edge)
    return bm, colors


def _paint_faces(obj, colors: Sequence[Color]) -> None:
    mesh = obj.data
    data = mesh.color_attributes[mk.COLOR_NAME].data
    for poly, color in zip(mesh.polygons, colors):
        linear = mk.linear_color(color)
        for loop_index in poly.loop_indices:
            data[loop_index].color = linear


def _vase(kit: Kit) -> int:
    """The vase as shards that fit together: rings of wall pieces plus the bottom. Returns the shard count.

    Local origin = centre of the base. The game shows all shards as one vase and lets them fly apart
    when it breaks."""
    count = 0
    for band, (seg0, seg1) in enumerate(VASE_BANDS):
        cuts = [2.0 * math.pi * (k + 0.37 * band) / VASE_SECTORS + kit.rng.uniform(-0.16, 0.16) for k in range(VASE_SECTORS)]
        cuts.append(cuts[0] + 2.0 * math.pi)
        for k in range(VASE_SECTORS):
            bm, colors = _shard(VASE_PROFILE[seg0:seg1 + 1], VASE_GLAZE[seg0:seg1], cuts[k], cuts[k + 1], VASE_SECTOR_STEPS)
            obj = kit.add("Prop_VaseShard_%02d" % count, bm, IDENTITY, "M_Gloss", L.CREAM, smooth=False)
            _paint_faces(obj, colors)
            count += 1
    # Bottom: a disc inside the lowest ring.
    radius = VASE_PROFILE[0][0] - VASE_WALL
    bottom = mk.cylinder(radius, 0.008, VASE_SECTORS * VASE_SECTOR_STEPS)
    kit.add("Prop_VaseShard_%02d" % count, bottom, place((0.0, 0.0, 0.006)), "M_Gloss", (0.30, 0.27, 0.23), smooth=False)
    return count + 1


def _curtain(kit: Kit) -> None:
    """One curtain hanging from local origin (the rod, at its outer end) and reaching towards +X.

    Drawn back it is `curtain_open` wide; the game stretches it along X to close it."""
    win = L.WINDOW
    width = win["curtain_open"]
    steps = 40
    points = []
    for i in range(steps + 1):
        f = i / steps
        points.append((width * f, 0.028 * math.sin(f * math.pi * 9.0) + 0.006 * math.sin(f * 23.0)))
    bm = mk.ribbon(points, win["sill_z"] - 0.24, win["top_z"] + win["rod_rise"] - 0.012, L.FABRIC_TILE)
    kit.add("Prop_Curtain", bm, IDENTITY, "M_Fabric", L.CURTAIN)


DOOR_TINT: Color = (0.92, 0.84, 0.78)
DOOR_LEDGE_TINT: Color = (0.78, 0.70, 0.64)
DOOR_LEDGES = (0.22, 0.80, 1.78)            # heights of the ledges on the room side
DOOR_HANDLE_Z = 1.02
DOOR_BOTTOM = 0.015                          # clear of the threshold


def _door(kit: Kit) -> None:
    """The door leaf, hanging from its hinge at the local origin: it reaches towards -X, its room side at
    Y = 0 facing -Y, its outside towards +Y. Ledges and braces on the room side, a knob on both sides.
    Turned about +Z it opens into the room."""
    d = L.DOOR
    w, t = d["width"] - 2.0 * d["gap"], d["leaf"]
    h = d["height"] - d["gap"] - DOOR_BOTTOM
    rng = random.Random(907)
    slab = mk.box(w, t, h, 0.004)
    mk.uv_grain(slab, L.PLANK_TILE, 2, (rng.random(), rng.random()))
    kit.add("Prop_Door", slab, place((-w * 0.5, t * 0.5, DOOR_BOTTOM + h * 0.5)), "M_WallPlanks", DOOR_TINT)
    ledge = 0.13
    for z in DOOR_LEDGES:
        board = mk.box(w - 0.08, 0.025, ledge, 0.004)
        mk.uv_grain(board, 1.0, 0, (rng.random(), rng.random()))
        kit.add("Prop_Door", board, place((-w * 0.5, -0.0125, z)), "M_Wood", DOOR_LEDGE_TINT)
    # Braces climb from the hinge side to the free side, between the ledges.
    for low, high in zip(DOOR_LEDGES, DOOR_LEDGES[1:]):
        x0, x1, z0, z1 = -0.07, -w + 0.07, low + ledge * 0.5, high - ledge * 0.5
        board = mk.box(math.hypot(x1 - x0, z1 - z0), 0.022, 0.11, 0.004)
        mk.uv_grain(board, 1.0, 0, (rng.random(), rng.random()))
        kit.add("Prop_Door", board, place(((x0 + x1) * 0.5, -0.011, (z0 + z1) * 0.5), rot_y_deg=math.degrees(math.atan2(z1 - z0, x0 - x1))),
                "M_Wood", DOOR_LEDGE_TINT)
    for y_plate, y_knob in ((-0.005, -0.035), (t + 0.005, t + 0.035)):
        kit.paint("Prop_Door", mk.box(0.045, 0.01, 0.16, 0.003), place((-w + 0.075, y_plate, DOOR_HANDLE_Z)), (0.50, 0.40, 0.20), "M_Gloss")
        kit.paint("Prop_Door", mk.cylinder(0.022, 0.05, 12, 0.006), place((-w + 0.075, y_knob, DOOR_HANDLE_Z), rot_x_deg=90.0),
                  (0.62, 0.50, 0.24), "M_Gloss")
    for z in (0.32, 1.70):
        kit.paint("Prop_Door", mk.cylinder(0.012, 0.11, 8, 0.002), place((0.0, 0.0, z)), (0.18, 0.17, 0.16), "M_Gloss")


def build_props(kit: Kit) -> Dict[str, Any]:
    """Build the prop meshes. Returns `props` (things with physics), `curtains` and the `door` leaf, each with
    its world matrix."""
    props: List[Dict[str, Any]] = []

    _log(kit)
    for index, matrix in enumerate(_log_placements(kit)):
        props.append({"id": "log_%d" % (index + 1), "kind": "log", "mesh": "Room_Prop_Log", "matrix": matrix,
                      "shape": {"type": "convex", "rest_offset": LOG_FLAT_RADIUS}})

    _card_box(kit)
    shelf = L.SHELF
    cubby = shelf_cubby_matrix(shelf["card_game_cell"][0], shelf["card_game_cell"][1])
    props.append({"id": "card_game", "kind": "card_box", "mesh": "Room_Prop_CardBox",
                  "matrix": cubby @ place((CARD_BOX_SPOT[0], CARD_BOX_SPOT[1], CARD_BOX_SIZE[1] * 0.5 + 0.001), rot_x_deg=-90.0),
                  "shape": {"type": "box", "size": [CARD_BOX_SIZE[0], CARD_BOX_SIZE[2], CARD_BOX_SIZE[1]], "rest_axis": "z"}})

    shard_count = _vase(kit)
    side_table = L.SIDE_TABLE
    vase_at = place((side_table["position"][0], side_table["position"][1], side_table["height"] + 0.001), rot_z_deg=-25.0)
    height = VASE_PROFILE[-1][1]
    props.append({"id": "vase", "kind": "vase", "mesh": "Room_Prop_VaseShard_", "shards": shard_count, "matrix": vase_at,
                  "shape": {"type": "cylinder_y", "radius": 0.072, "length": height, "center_y": height * 0.5}})

    _curtain(kit)
    win = L.WINDOW
    base = wall_matrix("east", win["center_y"])
    outer = win["width"] * 0.5 + win["curtain_side"]
    curtains = [
        {"id": "curtain_left", "mesh": "Room_Prop_Curtain", "matrix": base @ place((-outer, -win["rod_out"], 0.0))},
        {"id": "curtain_right", "mesh": "Room_Prop_Curtain", "matrix": base @ place((outer, -win["rod_out"], 0.0), rot_z_deg=180.0)},
    ]
    _door(kit)
    d = L.DOOR
    hinge = wall_matrix("south", d["center_x"]) @ place((d["width"] * 0.5 - d["gap"], d["inset"], 0.0))
    return {"props": props, "curtains": curtains, "door": {"mesh": "Room_Prop_Door", "matrix": hinge}}


# ----------------------------------------------------------------------------------------------
# Devices: things with fixed states the game moves between (drawers, turntable parts, switches, plugs)
# ----------------------------------------------------------------------------------------------

FRONT_W = 1.15          # a drawer front's width
DRAWER_FLOOR = 0.028    # top of a drawer's bottom board above the front's lower edge
WOOL = [(0.62, 0.12, 0.10), L.MUSTARD, L.PETROL, L.CREAM]


def _sphere(radius: float, rings: int = 5, segments: int = 8) -> bmesh.types.BMesh:
    return mk.lathe([(radius * math.sin(math.pi * i / rings), -radius * math.cos(math.pi * i / rings)) for i in range(rings + 1)], segments)


def _drawer(kit: Kit, group: str, index: int, rng: random.Random) -> None:
    """One drawer around its own origin: the middle of the front's lower edge on its outer face. Same axes as the
    chest: x along the wall, -y out of the chest, z up. The box runs back towards +y. Contents per drawer."""
    k = L.KOMODA
    bottom, top = k["drawer_fronts"][index]
    fh = top - bottom
    bw, bd, bh = k["drawer_box"]
    front = mk.box(FRONT_W, 0.02, fh, 0.004)
    mk.uv_grain(front, 1.0, 0, (rng.random(), rng.random()))
    kit.add(group, front, place((0.0, 0.01, fh * 0.5)), "M_Wood", KOMODA_TINT)
    # A raised field on the front and two brass knobs.
    field = mk.box(FRONT_W - 0.07, 0.006, fh - 0.06, 0.003)
    mk.uv_grain(field, 1.0, 0, (rng.random(), rng.random()))
    kit.add(group, field, place((0.0, -0.002, fh * 0.5)), "M_Wood", shade(KOMODA_TINT, 1.08))
    for sx in (-1.0, 1.0):
        kit.paint(group, mk.lathe([(0.0, 0.0), (0.008, 0.0), (0.006, -0.012), (0.013, -0.022), (0.011, -0.028), (0.0, -0.029)], 12),
                  place((sx * 0.30, -0.004, fh * 0.5), rot_x_deg=-90.0), BRASS, "M_Gloss")
    depth = 0.02 + bd
    kit.paint(group, mk.box(bw + 0.024, bd, 0.008, 0.001), place((0.0, 0.02 + bd * 0.5, 0.024)), shade(KOMODA_TINT, 0.75), "M_Wood")
    for sx in (-1.0, 1.0):
        side = mk.box(0.012, bd, bh, 0.002)
        mk.uv_grain(side, 1.0, 1, (rng.random(), rng.random()))
        kit.add(group, side, place((sx * (bw + 0.012) * 0.5, 0.02 + bd * 0.5, 0.02 + bh * 0.5)), "M_Wood", shade(KOMODA_TINT, 0.9))
    back = mk.box(bw, 0.012, bh, 0.002)
    mk.uv_grain(back, 1.0, 0, (rng.random(), rng.random()))
    kit.add(group, back, place((0.0, depth - 0.006, 0.02 + bh * 0.5)), "M_Wood", shade(KOMODA_TINT, 0.9))
    floor = DRAWER_FLOOR
    if index == 0:
        # Odds and ends: candles, matches, a torch with batteries, a ball of string, a deck of cards, a notebook and a pencil.
        for i in range(2):          # 3 cm apart: the second lies a little askew and still clears the first
            kit.paint(group, mk.cylinder(0.011, 0.20, 10), place((-0.38, 0.10 + 0.030 * i, floor + 0.011), rot_y_deg=90.0, rot_z_deg=3.0 * i), (0.93, 0.90, 0.82))
        kit.paint(group, mk.box(0.052, 0.036, 0.016, 0.002), place((-0.20, 0.30, floor + 0.008), rot_z_deg=-14.0), (0.82, 0.22, 0.12))
        kit.paint(group, mk.box(0.040, 0.030, 0.0165, 0.001), place((-0.20, 0.30, floor + 0.0085), rot_z_deg=-14.0), (0.94, 0.80, 0.30))
        kit.paint(group, mk.cylinder(0.017, 0.15, 12, 0.003), place((-0.02, 0.14, floor + 0.017), rot_y_deg=90.0, rot_z_deg=22.0), (0.70, 0.12, 0.10), "M_Gloss")
        kit.paint(group, mk.cylinder(0.023, 0.04, 14, 0.004), place((0.05, 0.17, floor + 0.023), rot_y_deg=90.0, rot_z_deg=22.0), (0.20, 0.20, 0.22), "M_Gloss")
        for i in range(4):
            kit.paint(group, mk.cylinder(0.0072, 0.05, 10), place((0.02 + 0.016 * i, 0.30, floor + 0.0072), rot_x_deg=90.0, rot_z_deg=8.0), (0.15, 0.15, 0.16), "M_Gloss")
        kit.paint(group, _sphere(0.036, 5, 9), place((0.20, 0.25, floor + 0.036)), (0.80, 0.70, 0.52))
        # The deck of cards lies clear of the notebook; the pencil lies on the notebook, no longer than it.
        kit.paint(group, mk.box(0.066, 0.092, 0.021, 0.003), place((0.29, 0.10, floor + 0.0105), rot_z_deg=9.0), (0.16, 0.30, 0.56))
        kit.paint(group, mk.box(0.15, 0.21, 0.012, 0.002), place((0.43, 0.25, floor + 0.006), rot_z_deg=-6.0), (0.22, 0.42, 0.30))
        kit.paint(group, mk.cylinder(0.004, 0.15, 6), place((0.43, 0.25, floor + 0.0162), rot_y_deg=90.0, rot_z_deg=-50.0), (0.92, 0.72, 0.18))
    elif index == 1:
        # Winter things: a folded striped scarf, a knitted hat with a pompom and a pair of mittens.
        for i in range(4):
            kit.add(group, mk.box(0.30, 0.22, 0.016, 0.006), place((-0.30, 0.20, floor + 0.008 + 0.016 * i), rot_z_deg=3.0), "M_Fabric", WOOL[i % 2])
        # The hat lies on its side, pressed flat as an empty knitted hat is (9.5 cm of radius would reach through
        # the drawer's bottom): its top points along +x, the pompom at the tip.
        hat = mk.lathe([(0.0, 0.10), (0.04, 0.095), (0.075, 0.07), (0.092, 0.03), (0.095, 0.0), (0.095, -0.025)], 14)
        mk.uv_grain(hat, L.FABRIC_TILE, 2, (rng.random(), rng.random()))
        bmesh.ops.rotate(hat, verts=hat.verts, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(math.radians(90.0), 3, "Y"))
        flat = 0.30
        bmesh.ops.scale(hat, vec=(1.0, 1.0, flat), verts=hat.verts)
        kit.add(group, hat, place((0.08, 0.20, floor + 0.095 * flat + 0.0005)), "M_Fabric", L.MUSTARD)
        kit.add(group, _sphere(0.030, 4, 8), place((0.20, 0.20, floor + 0.030)), "M_Fabric", L.CREAM)
        for i in range(2):          # the second mitten lies across the first, not in it
            kit.add(group, mk.box(0.11, 0.16, 0.03, 0.012), place((0.33 + 0.10 * i, 0.18 + 0.03 * i, floor + 0.015 + 0.0302 * i), rot_z_deg=-18.0 + 25.0 * i),
                    "M_Fabric", L.PETROL)
    else:
        # The bottom drawer: an old photo album, a coiled extension cord and a few magazines. The dusty record lies on
        # the right (the game puts it there).
        kit.paint(group, mk.box(0.30, 0.24, 0.045, 0.004), place((-0.33, 0.20, floor + 0.0225), rot_z_deg=-4.0), (0.40, 0.10, 0.09))
        kit.paint(group, mk.box(0.12, 0.05, 0.002, 0.0005), place((-0.33, 0.14, floor + 0.046), rot_z_deg=-4.0), (0.80, 0.64, 0.28), "M_Gloss")
        for i, color in enumerate(((0.75, 0.30, 0.25), (0.25, 0.45, 0.62), (0.85, 0.78, 0.40))):
            kit.paint(group, mk.box(0.21, 0.28, 0.006, 0.001), place((-0.04 + 0.01 * i, 0.20, floor + 0.003 + 0.006 * i), rot_z_deg=10.0 - 9.0 * i), color)
        # The cord lies on top of the magazines (1.8 cm high), wound flat: each turn 1.1 cm outside the last, so
        # the cord (1 cm thick) touches neither itself nor the paper under it.
        turns, steps = 2.6, 16
        coil = [((0.040 + 0.011 * k / steps) * math.cos(2.0 * math.pi * k / steps), (0.040 + 0.011 * k / steps) * math.sin(2.0 * math.pi * k / steps), 0.0)
                for k in range(int(turns * steps) + 1)]
        kit.paint(group, mk.tube(coil, 0.005, 6), place((-0.02, 0.20, floor + 0.018 + 0.0055), rot_z_deg=-8.0), CABLE_WHITE)


def _platter(kit: Kit, group: str) -> None:
    """The platter around its own origin (its axis on the deck): aluminium with strobe dots on the rim, a rubber
    mat and the spindle. The game turns it about +Z."""
    t = L.TURNTABLE
    r, h, mat = t["platter_radius"], t["platter_thickness"], t["mat"]
    kit.paint(group, mk.cylinder(r, h, 96, 0.002), place((0.0, 0.0, h * 0.5)), ALUMINIUM, "M_Gloss")
    # Strobe dots: a ring of alternating light and dark faces round the rim, so the turning shows.
    ring = kit.paint(group, mk.cylinder(r + 0.0006, h * 0.45, 120), place((0.0, 0.0, h * 0.30)), ALUMINIUM, "M_Gloss")
    data = ring.data.color_attributes[mk.COLOR_NAME].data
    dark, light = mk.linear_color((0.16, 0.16, 0.18)), mk.linear_color((0.82, 0.83, 0.86))
    for poly in ring.data.polygons:
        if abs(poly.normal.z) > 0.3:
            continue
        angle = math.atan2(poly.center.y, poly.center.x) % (2.0 * math.pi)
        color = dark if int(angle / (2.0 * math.pi) * 120.0 + 0.5) % 2 else light
        for loop_index in poly.loop_indices:
            data[loop_index].color = color
    kit.paint(group, mk.cylinder(r - 0.004, mat, 72), place((0.0, 0.0, h + mat * 0.5)), (0.045, 0.045, 0.05), "M_Paint")
    # The spindle's hub lies in the mat, half a millimetre proud of it: a record covers it (its hole fits the spindle).
    kit.paint(group, mk.cylinder(0.012, 0.0008, 16), place((0.0, 0.0, h + mat + 0.0001)), ALUMINIUM, "M_Gloss")
    kit.paint(group, mk.cylinder(0.0036, 0.017, 10, 0.0012), place((0.0, 0.0, h + mat + 0.0085)), ALUMINIUM, "M_Gloss")


def _tonearm(kit: Kit, group: str) -> None:
    """The tonearm around its pivot (origin, on the arm's axis), pointing along +x; the stylus tip is at
    (arm_length, 0, -stylus_drop). The game turns it about +Z and lifts it along +Z."""
    t = L.TURNTABLE
    length, drop = t["arm_length"], t["stylus_drop"]
    kit.paint(group, mk.cylinder(0.014, 0.018, 16, 0.003), IDENTITY, ALUMINIUM, "M_Gloss")
    kit.paint(group, mk.tube([(-0.040, 0.0, 0.0), (0.205, 0.0, 0.0)], 0.0042, 10), IDENTITY, (0.78, 0.79, 0.82), "M_Gloss")
    kit.paint(group, mk.cylinder(0.017, 0.030, 16, 0.003), place((-0.058, 0.0, 0.0), rot_y_deg=90.0), (0.12, 0.12, 0.13), "M_Gloss")
    kit.paint(group, mk.box(0.046, 0.019, 0.005, 0.0015), place((length - 0.010, 0.0, -0.003)), (0.07, 0.07, 0.08), "M_Gloss")
    kit.paint(group, mk.tube([(length + 0.004, -0.009, -0.003), (length + 0.010, -0.020, 0.003)], 0.0018, 6), IDENTITY, (0.07, 0.07, 0.08), "M_Gloss")
    kit.paint(group, mk.box(0.018, 0.012, 0.0075, 0.001), place((length - 0.003, 0.0, -0.0090)), (0.62, 0.14, 0.10), "M_Gloss")
    kit.paint(group, mk.cylinder(0.0012, 0.0024, 6, radius_top=0.0002), place((length, 0.0, -drop + 0.0012)), (0.85, 0.85, 0.88), "M_Gloss")


def _lid(kit: Kit, group: str) -> None:
    """The dust lid of smoked acrylic, hinged at its back lower edge (origin): it reaches towards -y. Turned by
    -lid_open_deg about +x it stands open."""
    w, d, h = L.TURNTABLE["lid"]
    tint = (0.30, 0.27, 0.26)
    s = 0.003
    kit.add(group, mk.box(w, d, s, 0.001), place((0.0, -d * 0.5, h - s * 0.5)), "M_Glass", tint)
    for sx in (-1.0, 1.0):
        kit.add(group, mk.box(s, d, h - s, 0.0008), place((sx * (w - s) * 0.5, -d * 0.5, (h - s) * 0.5)), "M_Glass", tint)
    for y in (-s * 0.5, -d + s * 0.5):
        kit.add(group, mk.box(w - 2.0 * s, s, h - s, 0.0008), place((0.0, y, (h - s) * 0.5)), "M_Glass", tint)
    for sx in (-1.0, 1.0):
        kit.paint(group, mk.box(0.03, 0.012, 0.018, 0.002), place((sx * 0.15, 0.002, 0.012)), (0.08, 0.08, 0.09), "M_Gloss")


def build_devices(kit: Kit) -> Dict[str, Any]:
    """Drawers, turntable parts, switch rockers, plugs and the lamp's pull cord. Each part is a prop mesh with named
    poses (world matrices) the game moves between; `anchors` are frames the game builds its own things in."""
    rng = random.Random(1301)
    k, t = L.KOMODA, L.TURNTABLE
    devices: List[Dict[str, Any]] = []
    kf = komoda_frame()
    # In the chest's own frame -y points into the room: the slide is applied on the drawer's side of the matrix.
    out_of_chest = place((0.0, -k["drawer_travel"], 0.0))
    for index, (bottom, _top) in enumerate(k["drawer_fronts"]):
        mesh = "Prop_Drawer%d" % index
        _drawer(kit, mesh, index, rng)
        closed = kf @ place((0.0, -k["wall_gap"] - k["depth"], bottom))
        devices.append({"id": "drawer_%d" % index, "mesh": "Room_" + mesh, "states": {"closed": closed, "open": closed @ out_of_chest}})
    tf = turntable_frame()
    top = plinth_top()
    cx, cy = t["platter_center"]
    _platter(kit, "Prop_Platter")
    devices.append({"id": "platter", "mesh": "Room_Prop_Platter", "states": {"rest": tf @ place((cx, cy, top))}})
    _tonearm(kit, "Prop_Tonearm")
    px, py = t["pivot"]
    devices.append({"id": "tonearm", "mesh": "Room_Prop_Tonearm",
                    "states": {"rest": tf @ place((px, py, top + t["arm_height"]), rot_z_deg=t["arm_rest_deg"])}})
    _lid(kit, "Prop_Lid")
    hinge = tf @ place((0.0, t["plinth"][1] * 0.5 - 0.004, top))
    devices.append({"id": "lid", "mesh": "Room_Prop_Lid", "states": {"closed": hinge, "open": hinge @ place((0.0, 0.0, 0.0), rot_x_deg=-t["lid_open_deg"])}})
    kit.paint("Prop_TtButton", mk.box(0.030, 0.022, 0.010, 0.002), IDENTITY, (0.72, 0.72, 0.75), "M_Gloss")
    kit.paint("Prop_TtButton", mk.box(0.024, 0.016, 0.0015, 0.0005), place((0.0, 0.0, 0.0055)), (0.10, 0.10, 0.11), "M_Paint")
    bx, by = t["button"]
    devices.append({"id": "tt_button", "mesh": "Room_Prop_TtButton",
                    "states": {"up": tf @ place((bx, by, top + 0.004)), "down": tf @ place((bx, by, top + 0.0015))}})
    kit.paint("Prop_TtSpeed", mk.box(0.010, 0.010, 0.008, 0.002), IDENTITY, (0.72, 0.72, 0.75), "M_Gloss")
    sx, sy = t["speed"]
    devices.append({"id": "tt_speed", "mesh": "Room_Prop_TtSpeed",
                    "states": {"33": tf @ place((sx - 0.010, sy, top + 0.006)), "45": tf @ place((sx + 0.010, sy, top + 0.006))}})
    kit.paint("Prop_TtCue", mk.tube([(0.0, 0.0, 0.0), (0.0, -0.032, 0.003)], 0.0022, 6), IDENTITY, ALUMINIUM, "M_Gloss")
    kit.paint("Prop_TtCue", mk.box(0.010, 0.012, 0.006, 0.002), place((0.0, -0.034, 0.003)), (0.10, 0.10, 0.11), "M_Paint")
    qx, qy = t["cue"]
    cue = tf @ place((qx, qy, top + 0.012))
    devices.append({"id": "tt_cue", "mesh": "Room_Prop_TtCue", "states": {"down": cue, "up": cue @ place((0.0, 0.0, 0.0), rot_x_deg=-24.0)}})
    # The light switch's two rockers: on = the top pressed in.
    kit.paint("Prop_Rocker", mk.box(0.031, 0.008, 0.062, 0.003), place((0.0, -0.004, 0.0)), PLASTIC_WHITE)
    s = L.LIGHT_SWITCH
    plate = wall_matrix(s["wall"], s["along"], s["z"]) @ place((0.0, -0.0125, 0.0))
    for name, x in (("switch_pendant", -0.0175), ("switch_fairy", 0.0175)):
        at = plate @ place((x, 0.0, 0.0))
        devices.append({"id": name, "mesh": "Room_Prop_Rocker", "states": {"on": at @ place((0.0, 0.0, 0.0), rot_x_deg=-7.0),
                                                                            "off": at @ place((0.0, 0.0, 0.0), rot_x_deg=7.0)}})
    # Plugs of the interactive sockets: in the socket, or lying on the floor under it. The riser is the cable from
    # the floor to the plug, a tube 1 m long that the game stretches from the floor point to where the cable
    # leaves the plug (`layout.PLUG_CABLE`), wherever the plug is.
    kit.paint("Prop_Plug", plug_mesh(), IDENTITY, PLASTIC_WHITE)
    kit.paint("Prop_PlugRiser", mk.tube([(0.0, 0.0, 0.0), (0.0, 0.0, 1.0)], 0.0032, 6), IDENTITY, CABLE_WHITE)
    sockets: List[Dict[str, Any]] = []
    for socket in L.SOCKETS:
        if socket.get("fixed", False):
            continue
        sid = socket["id"]
        # On its side, the cable's end towards the socket: mirrored when the plug lies on the socket's other side.
        lie = socket.get("lie_along", L.PLUG_LIE_ALONG)
        side = 1.0 if lie >= 0.0 else -1.0
        lying = wall_matrix(socket["wall"], socket["along"] + lie, 0.0205, 0.03) @ place((0.0, 0.0, 0.0), rot_y_deg=90.0 * side,
                                                                                         rot_z_deg=12.0 * side)
        devices.append({"id": "plug_" + sid, "mesh": "Room_Prop_Plug", "states": {"in": socket_frame(socket), "out": lying}})
        floor = socket_floor_point(socket)
        devices.append({"id": "riser_" + sid, "mesh": "Room_Prop_PlugRiser", "states": {"rest": Matrix.Translation(floor)}})
        sockets.append({"id": sid, "plug": "plug_" + sid, "riser": "riser_" + sid, "riser_length": socket["z"] + L.PLUG_CABLE[2] - floor.z,
                        "riser_radius": 0.0032, "floor": floor[:], "cable_in": (socket_frame(socket) @ Vector(L.PLUG_CABLE))[:],
                        "cable_out": (lying @ Vector(L.PLUG_CABLE))[:], "center": (socket_frame(socket) @ Vector((0.0, -0.02, 0.0)))[:]})
    # The floor lamp's pull cord, hanging from inside the shade's rim on the side towards the room.
    lamp, cord = L.FLOOR_LAMP, L.PULL_CORD
    kit.paint("Prop_PullCord", mk.tube([(0.0, 0.0, 0.0), (0.0, 0.0, -cord["length"])], 0.0012, 5), IDENTITY, (0.85, 0.80, 0.66))
    kit.paint("Prop_PullCord", _sphere(0.008, 4, 8), place((0.0, 0.0, -cord["length"] - 0.006)), BRASS, "M_Gloss")
    hang = place((lamp["position"][0] - 0.12, lamp["position"][1], lamp["height"] - 0.25))
    devices.append({"id": "pull_cord", "mesh": "Room_Prop_PullCord", "states": {"rest": hang, "pulled": place((0.0, 0.0, -cord["pull"])) @ hang}})
    # Where the dusty record lies in the bottom drawer (with the drawer shut), and the frames of the turntable and the tray.
    bottom_closed = devices[2]["states"]["closed"]
    anchors = {"turntable": tf, "tray": tray_frame(), "komoda": kf,
               "dusty_record": bottom_closed @ place((0.36, 0.21, DRAWER_FLOOR + 0.003), rot_z_deg=-7.0)}
    return {"devices": devices, "sockets": sockets, "anchors": anchors}
