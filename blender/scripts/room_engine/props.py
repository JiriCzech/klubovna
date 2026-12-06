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
from mathutils import Matrix

from . import layout as L
from . import meshkit as mk
from .builders import shelf_cubby_matrix, wall_matrix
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
