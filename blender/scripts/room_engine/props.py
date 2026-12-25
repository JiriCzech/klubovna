"""Loose things in the clubhouse: split firewood, the axe, the card game box, the vase, the curtains and the door
leaf; and the devices (parts with named poses), among them the stove's door and what lies in its firebox.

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
from .builders import (ALUMINIUM, BRASS, CABLE_WHITE, KOMODA_TINT, PLASTIC_WHITE, firebox_frame, komoda_frame, plinth_top, plug_mesh, shade,
                       shelf_cubby_matrix, socket_floor_point, socket_frame, stove_frame, tray_frame, turntable_frame, wall_matrix)
from .meshkit import Color, Kit, place

IDENTITY = Matrix.Identity(4)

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


BARK: Color = (0.62, 0.54, 0.46)                 # greyish, so a piece reads as bark and split wood, not as a dark block
SPLIT_FACE: Color = (1.0, 0.90, 0.72)
SPLIT_END: Color = (0.92, 0.80, 0.62)


def _half_outline(radius: float, rng: random.Random, steps: int = 7) -> List[Tuple[float, float]]:
    """Cross-section of a log split in two, flat side down: (y, z) points, the flat side on z = 0 round y = 0.
    The bark side is a little uneven."""
    out = [(radius, 0.0)]
    for i in range(1, steps):
        a = math.pi * i / steps
        r = radius * rng.uniform(0.93, 1.0)
        out.append((r * math.cos(a), r * math.sin(a)))
    out.append((-radius, 0.0))
    return out


def _quarter_outline(radius: float, rng: random.Random, steps: int = 5) -> List[Tuple[float, float]]:
    """Cross-section of a log split in four: (y, z) points, the split faces on z = 0 and y = 0, the bark between
    (radius, 0) and (0, radius)."""
    out = [(0.0, 0.0), (radius, 0.0)]
    for i in range(1, steps):
        a = 0.5 * math.pi * i / steps
        r = radius * rng.uniform(0.93, 1.0)
        out.append((r * math.cos(a), r * math.sin(a)))
    out.append((0.0, radius))
    return out


def _split_piece(kit: Kit, group: str, outline: Sequence[Tuple[float, float]], length: float, shift: Tuple[float, float] = (0.0, 0.0)) -> None:
    """A piece of split wood lying along its local X axis: `outline` (y, z) moved by `shift`, extruded over
    `length`. The split faces and the ends are pale, the round side is bark."""
    bm = mk.prism([(y + shift[0], z + shift[1]) for y, z in outline], length)
    mk.uv_grain(bm, L.WOOD_TILE, 0, kit.rand_offset())
    obj = kit.add(group, bm, IDENTITY, "M_Wood", BARK, smooth=False)
    colors: List[Color] = []
    for poly in obj.data.polygons:
        n = poly.normal
        if abs(n.x) > 0.9:
            colors.append(SPLIT_END)
        elif n.z < -0.9 or n.y < -0.9:
            colors.append(SPLIT_FACE)
        else:
            colors.append(BARK)
    _paint_faces(obj, colors)


# Split firewood: halves (flat side down, stacked on the hearth) and quarters (standing in the basket). Each is
# built round its own origin; `rest` is how far under the origin its flat side lies.
SPLIT_HALF = {"radius": 0.055, "length": 0.28, "rest": 0.022}
SPLIT_QUARTER = {"radius": 0.075, "length": 0.30, "rest": 0.030}
SPLIT_VARIANTS = 2


def _split_wood(kit: Kit) -> List[Dict[str, Any]]:
    """The loose firewood, thrown into the basket: a pile lying in the middle (two halves on the bottom, two
    quarters across them, a half on top) and five pieces standing on end against the rim on two sides, leaning
    out by different amounts. Halves are `log_1`..`log_6` (`log_6` is the one on top of the pile), quarters
    `log_7`..`log_10`. None touches another or the basket, so nothing moves until somebody takes a piece.

    A standing piece's cross-section (the outline's y, z) lies in the floor plane turned by 90 degrees plus its
    turn about Z: `away` is the direction in which its round side looks."""
    rng = random.Random(5150)
    half, quarter = SPLIT_HALF, SPLIT_QUARTER
    for variant in range(SPLIT_VARIANTS):
        _split_piece(kit, "Prop_SplitHalf%d" % variant, _half_outline(half["radius"], rng), half["length"], (0.0, -half["rest"]))
        _split_piece(kit, "Prop_SplitQuarter%d" % variant, _quarter_outline(quarter["radius"], rng), quarter["length"],
                     (-quarter["rest"], -quarter["rest"]))
    out: List[Dict[str, Any]] = []
    bx, by = L.LOG_BASKET["position"]
    floor = L.LOG_BASKET["floor_z"] + 0.004

    def add(index: int, kind: Dict[str, float], matrix: Matrix) -> None:
        name = "Half" if kind is half else "Quarter"
        out.append({"id": "log_%d" % index, "kind": "log", "mesh": "Room_Prop_Split%s%d" % (name, index % SPLIT_VARIANTS),
                    "matrix": Matrix.Translation((bx, by, 0.0)) @ matrix, "shape": {"type": "convex", "rest_offset": kind["rest"]}})

    def lie(index: int, kind: Dict[str, float], at: Tuple[float, float], under: float, turn_deg: float) -> None:
        """Lying with its flat side down on the level `under`."""
        add(index, kind, place((at[0], at[1], under + kind["rest"]), rot_z_deg=turn_deg))

    def stand(index: int, kind: Dict[str, float], point: Tuple[float, float], away_deg: float, lean_deg: float, lean_y: float) -> None:
        """On end. `point`: the middle of a half's flat side or a quarter's split corner; the round side looks
        `away_deg`; the top leans `lean_deg` towards +y or -y (`lean_y`)."""
        away = math.radians(away_deg)
        reach = kind["rest"] * (1.0 if kind is half else math.sqrt(2.0))
        turn = away_deg - (180.0 if kind is half else 135.0)
        on_end = Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Rotation(math.radians(-90.0), 4, "Y")
        lean = Matrix.Rotation(math.radians(lean_deg), 4, Vector((-lean_y, 0.0, 0.0)))
        # Lifted a little, so the low edge of the leaning end stays above the basket's floor.
        add(index, kind, Matrix.Translation((point[0] + reach * math.cos(away), point[1] + reach * math.sin(away), floor + 0.014))
            @ lean @ on_end @ Matrix.Translation((kind["length"] * 0.5, 0.0, 0.0)))

    # The pile: two halves on the floor, two quarters across them, a half across those.
    on_halves = floor + half["radius"] + 0.002
    on_quarters = on_halves + quarter["radius"] + 0.002
    lie(1, half, (-0.010, -0.068), floor, 6.0)
    lie(2, half, (0.012, 0.062), floor, 3.0)
    lie(7, quarter, (-0.075, 0.0), on_halves, 84.0)
    lie(8, quarter, (0.070, 0.004), on_halves, 97.0)
    lie(6, half, (0.0, 0.010), on_quarters, 38.0)
    # Standing against the rim: two on the north side, three on the south side.
    stand(3, half, (0.058, 0.165), 90.0, 12.0, 1.0)
    stand(9, quarter, (-0.012, 0.165), 135.0, 5.0, 1.0)
    stand(4, half, (-0.105, -0.168), 270.0, 10.0, -1.0)
    stand(10, quarter, (-0.040, -0.168), 315.0, 5.0, -1.0)
    stand(5, half, (0.105, -0.168), 270.0, 8.0, -1.0)
    out.sort(key=lambda prop: int(prop["id"].split("_")[1]))
    return out


AXE = {"length": 0.50, "head_at": 0.215, "edge": 0.121, "bite": 0.025, "lift_deg": 30.0, "turn_deg": 20.0}


def _axe(kit: Kit) -> Dict[str, Any]:
    """The axe: the handle along local X (the head at +X), the edge towards +Z, flat sides towards +-Y, origin in
    the middle of the handle. It stands with its edge in the chopping block, the handle rising into the room."""
    a = AXE
    half = a["length"] * 0.5
    kit.paint("Prop_Axe", mk.tube([(-half, 0.0, 0.0), (0.0, 0.0, 0.005), (half, 0.0, -0.004)], 0.016, 8), IDENTITY, (0.70, 0.52, 0.33))
    s = 1.15
    outline = [(-0.032 * s, -0.035 * s), (-0.040 * s, 0.025 * s), (-0.055 * s, 0.105 * s), (0.035 * s, 0.105 * s), (0.026 * s, 0.025 * s),
               (0.020 * s, -0.035 * s)]
    head = mk.prism(outline, 0.026, bevel=0.002)             # (y, z) = (along the handle, towards the edge), extruded along x
    bmesh.ops.rotate(head, verts=head.verts, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(math.radians(-90.0), 3, "Z"))
    kit.paint("Prop_Axe", head, place((a["head_at"], 0.0, 0.0)), (0.40, 0.41, 0.44), "M_Gloss")
    # Edge down into the block, the handle rising by `lift_deg`, turned by `turn_deg` from the wall into the room.
    block = L.CHOPPING_BLOCK
    turn = Matrix.Rotation(math.radians(180.0 - a["turn_deg"]), 4, "Z") @ Matrix.Rotation(math.radians(180.0 - a["lift_deg"]), 4, "Y")
    tip = turn @ Vector((a["head_at"], 0.0, a["edge"]))
    origin = Vector((block["position"][0], block["position"][1], block["height"] - a["bite"])) - tip
    return {"id": "axe", "kind": "axe", "mesh": "Room_Prop_Axe", "matrix": Matrix.Translation(origin) @ turn,
            "shape": {"type": "box", "size": [a["length"] + 0.04, 0.17, 0.034], "rest_axis": "z"}}


def _card_box(kit: Kit) -> None:
    """The clubhouse card game: a dark box built standing, cover towards local -Y, origin in its centre."""
    w, d, h = CARD_BOX_SIZE
    dark = (0.165, 0.137, 0.129)                                    # the edition's card colour
    kit.paint("Prop_CardBox", mk.box(w, d, h, 0.003, 2), IDENTITY, dark)
    kit.paint("Prop_CardBox", mk.box(w - 0.03, 0.003, h * 0.42, 0.0), place((0.0, -d * 0.5 - 0.001, -h * 0.2)), L.CREAM)


def _shard(profile: Sequence[Tuple[float, float]], glaze: Sequence[Color], angle0: float, angle1: float, steps: int,
           wall: float = VASE_WALL, inside: Color = (0.30, 0.27, 0.23)) -> Tuple[bmesh.types.BMesh, List[Color]]:
    """A piece of a round wall (the vase's, a mug's) between two angles, closed on all sides. Returns the mesh and a
    colour per face."""
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    angles = [angle0 + (angle1 - angle0) * j / steps for j in range(steps + 1)]
    outer = [[bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in angles] for r, z in profile]
    inner = [[bm.verts.new((max(r - wall, 0.004) * math.cos(a), max(r - wall, 0.004) * math.sin(a), z)) for a in angles] for r, z in profile]
    colors: List[Color] = []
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


def _front_curtain(kit: Kit) -> None:
    """One curtain of the front window, as `_curtain` but of that window's size. `M_Fabric` is already
    double-sided in Godot (`RoomLook.DYNAMIC`), so a single ribbon with gentle folds avoids both Z-fighting
    and grazing backface-flip aliasing from the yard."""
    fw = L.FRONT_WINDOW
    width = fw["curtain_open"]
    steps = 36
    folds = [(width * i / steps, 0.010 * math.sin(i / steps * math.pi * 5.0)) for i in range(steps + 1)]
    low, high = fw["sill_z"] - 0.24, fw["top_z"] + fw["rod_rise"] - 0.012
    kit.add("Prop_CurtainFront", mk.ribbon(folds, low, high, L.FABRIC_TILE), IDENTITY, "M_Fabric", L.CURTAIN)


DOOR_TINT: Color = (0.92, 0.84, 0.78)
DOOR_LEDGE_TINT: Color = (0.78, 0.70, 0.64)
DOOR_LEDGES = (0.22, 0.80, 1.78)            # heights of the ledges on the room side
DOOR_HANDLE_Z = 1.02
DOOR_BOTTOM = 0.011                          # sits right above the 12 mm threshold; outer stop seals the seam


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


# ----------------------------------------------------------------------------------------------
# The end of the evening: grandpa's crate right of the games shelf, blocked by the window boards
# ----------------------------------------------------------------------------------------------

# The crate stands by the north wall right next to the games shelf (`along` = its middle, `gap` off the wall).
# `size`: width and depth of the body; `skid`: the runners under it; `walls`: height of the plank walls; the lid is
# a skirt (`lid_skirt`) under a top of planks (`lid_top`), `lid_over` wider than the body all round.
CRATE = {"wall": "north", "along": 1.82, "gap": 0.03, "size": (0.92, 0.48), "skid": 0.025, "walls": 0.33,
         "lid_skirt": 0.055, "lid_top": 0.022, "lid_over": 0.012, "strap": 0.004}
CRATE_GREEN: Color = (0.40, 0.46, 0.25)          # old army paint, flat: the wood's grain is too dark in that corner
STEEL: Color = (0.55, 0.56, 0.58)
ROPE: Color = (0.72, 0.62, 0.44)
# Boards lean on the north wall directly in front of grandpa's crate, blocking access until all seven go on the
# windows: (x along the wall, the foot's horizontal run from the wall, length, offset off the wall). Seven in four
# clean layers clearing the crate's 0.534 m front lip by >4 cm.
BOARDS = {"wall": "north", "along": 1.82,
          "boards": [(-0.26, 0.76, 1.94, 0.004), (0.22, 0.76, 1.98, 0.004),
                     (-0.10, 0.77, 1.91, 0.036), (0.32, 0.77, 1.96, 0.036),
                     (-0.32, 0.78, 1.93, 0.068), (0.08, 0.78, 1.97, 0.068),
                     (-0.02, 0.79, 1.92, 0.100)]}
# One straight board for the windows (the game stretches it to the window's width) and the hammer for the hand.
BOARD_SIZE = (2.0, 0.024, 0.15)
RAW_BOARD: Color = (1.0, 0.90, 0.72)


def _plank(kit: Kit, group: str, rng: random.Random, size: Sequence[float], matrix: Matrix, grain_axis: int, tint: Color,
           material: str = "M_Paint") -> None:
    """A board, each a little lighter or darker than the next; with `M_Wood` the grain runs along `grain_axis`.
    Its own random numbers: the kit's stay as they were."""
    bm = mk.box(size[0], size[1], size[2], 0.003)
    mk.uv_grain(bm, 1.0, grain_axis, (rng.random(), rng.random()))
    kit.add(group, bm, matrix, material, shade(tint, rng.uniform(0.88, 1.08)))


def crate_top() -> float:
    """Height of the closed crate's top (the iron straps on its lid) above the floor."""
    c = CRATE
    return c["skid"] + c["walls"] + c["lid_skirt"] + c["lid_top"] + c["strap"]


def _crate(kit: Kit) -> List[Dict[str, Any]]:
    """Grandpa's crate: the body (`Prop_Crate`, origin on the floor under its middle, front towards -y) and the lid
    (`Prop_CrateLid`, origin on its hinges: the top of the body's back wall), which the game lifts."""
    c = CRATE
    w, d = c["size"]
    skid, wall_h, t = c["skid"], c["walls"], 0.02
    top = skid + wall_h
    rng = random.Random(1947)
    body = "Prop_Crate"
    for sx in (-1.0, 1.0):
        _plank(kit, body, rng, (0.07, d - 0.04, skid), place((sx * (w * 0.5 - 0.12), 0.0, skid * 0.5)), 1, shade(CRATE_GREEN, 0.7))
    _plank(kit, body, rng, (w - 0.01, d - 0.01, 0.018), place((0.0, 0.0, skid + 0.009)), 0, shade(CRATE_GREEN, 0.8))
    rows = 3
    row_h = wall_h / rows
    for i in range(rows):
        z = skid + row_h * (i + 0.5)
        for sy in (-1.0, 1.0):
            _plank(kit, body, rng, (w, t, row_h - 0.004), place((0.0, sy * (d - t) * 0.5, z)), 0, CRATE_GREEN)
        for sx in (-1.0, 1.0):
            _plank(kit, body, rng, (t, d - 2.0 * t, row_h - 0.004), place((sx * (w - t) * 0.5, 0.0, z)), 1, CRATE_GREEN)
    strap_x = w * 0.5 - 0.13
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            kit.paint(body, mk.box(0.04, 0.004, wall_h, 0.001), place((sx * strap_x, sy * (d * 0.5 + 0.002), skid + wall_h * 0.5)), L.IRON)
            kit.paint(body, mk.box(0.05, 0.05, 0.05, 0.003), place((sx * (w * 0.5 - 0.022), sy * (d * 0.5 - 0.022), skid + 0.027)), L.IRON)
        # A rope handle under a wooden cleat on each end.
        z0 = skid + wall_h * 0.62
        _plank(kit, body, rng, (0.02, 0.22, 0.035), place((sx * (w * 0.5 + 0.01), 0.0, z0 + 0.012)), 1, shade(CRATE_GREEN, 0.85))
        x0 = sx * (w * 0.5 + 0.012)
        rope = [(x0, -0.075, z0), (x0 + sx * 0.022, -0.055, z0 - 0.035), (x0 + sx * 0.028, 0.0, z0 - 0.058),
                (x0 + sx * 0.022, 0.055, z0 - 0.035), (x0, 0.075, z0)]
        kit.paint(body, mk.tube(rope, 0.008, 6), IDENTITY, ROPE)
    # The staple on the body and the padlock hanging in it.
    front = -(d * 0.5)
    kit.paint(body, mk.box(0.03, 0.008, 0.05, 0.002), place((0.0, front - 0.004, top - 0.035)), L.IRON)
    kit.paint(body, mk.box(0.042, 0.016, 0.036, 0.004), place((0.0, front - 0.020, top - 0.082)), BRASS, "M_Gloss")
    y = front - 0.020
    shackle = [(-0.012, y, top - 0.066), (-0.012, y, top - 0.046), (0.0, y, top - 0.036), (0.012, y, top - 0.046), (0.012, y, top - 0.066)]
    kit.paint(body, mk.tube(shackle, 0.003, 6), IDENTITY, STEEL, "M_Gloss")

    # The lid, round its hinge line: y runs from the hinges (0) to the front (-d).
    lid = "Prop_CrateLid"
    over, skirt, lid_t = c["lid_over"], c["lid_skirt"], c["lid_top"]
    lw, ld = w + 2.0 * over, d + 2.0 * over
    mid_y = -d * 0.5
    for sy in (-1.0, 1.0):
        _plank(kit, lid, rng, (lw, t, skirt - 0.002), place((0.0, mid_y + sy * (ld - t) * 0.5, skirt * 0.5)), 0, CRATE_GREEN)
    for sx in (-1.0, 1.0):
        _plank(kit, lid, rng, (t, ld - 2.0 * t, skirt - 0.002), place((sx * (lw - t) * 0.5, mid_y, skirt * 0.5)), 1, CRATE_GREEN)
    planks = 4
    plank_d = ld / planks
    for i in range(planks):
        _plank(kit, lid, rng, (lw, plank_d - 0.003, lid_t), place((0.0, mid_y + (i - (planks - 1) * 0.5) * plank_d, skirt + lid_t * 0.5)), 0, CRATE_GREEN)
    for sx in (-1.0, 1.0):
        kit.paint(lid, mk.box(0.04, ld + 0.004, c["strap"], 0.001), place((sx * strap_x, mid_y, skirt + lid_t + c["strap"] * 0.5)), L.IRON)
        kit.paint(lid, mk.box(0.04, 0.004, skirt + lid_t, 0.001), place((sx * strap_x, mid_y - ld * 0.5 - 0.002, (skirt + lid_t) * 0.5)), L.IRON)
        kit.paint(lid, mk.cylinder(0.008, 0.07, 8), place((sx * 0.25, over + 0.006, 0.0), rot_y_deg=90.0), L.IRON)
    kit.paint(lid, mk.box(0.03, 0.006, 0.07, 0.002), place((0.0, mid_y - ld * 0.5 - 0.003, 0.020)), L.IRON)

    at = wall_matrix(c["wall"], c["along"]) @ place((0.0, -(c["gap"] + over + d * 0.5), 0.0))
    height = crate_top()
    return [
        {"id": "crate", "mesh": "Room_Prop_Crate", "matrix": at,
         "box": {"size": [round(lw, 4), round(height, 4), round(ld, 4)], "center": L.to_godot((0.0, 0.0, height * 0.5))}},
        {"id": "crate_lid", "mesh": "Room_Prop_CrateLid", "matrix": at @ place((0.0, d * 0.5, top))},
    ]


def _boards(kit: Kit) -> List[Dict[str, Any]]:
    """Raw boards leaning on the wall in front of the crate, in the wall's frame: x along it, -y into the room,
    the wall at y = 0. Each is a mesh of its own (`Prop_BoardLean<n>`); the first carries the pile's solid box."""
    rng = random.Random(311)
    thick = BOARD_SIZE[1]
    out: List[Dict[str, Any]] = []
    at = wall_matrix(BOARDS["wall"], BOARDS["along"])
    for index, (x, foot, length, off) in enumerate(BOARDS["boards"]):
        lean = math.asin(foot / length)
        mid_y = -foot * 0.5 - thick * 0.5 * math.cos(lean) - off
        mid_z = length * 0.5 * math.cos(lean) + thick * 0.5 * math.sin(lean) + 0.003
        _plank(kit, "Prop_BoardLean%d" % index, rng, (BOARD_SIZE[2], thick, length), place((x, mid_y, mid_z), rot_x_deg=-math.degrees(lean)),
               2, RAW_BOARD, "M_Wood")
        entry: Dict[str, Any] = {"id": "board_%d" % index, "mesh": "Room_Prop_BoardLean%d" % index, "matrix": at}
        if index == 0:
            entry["box"] = {"size": [0.88, 1.0, 0.42], "center": L.to_godot((0.0, -0.75, 0.5))}
        out.append(entry)
    return out


def _boarding_kit(kit: Kit) -> None:
    """Meshes the game shows itself: a straight board (`Prop_Board`), the hammer (`Prop_Hammer`), and grandpa's
    antique brass key hidden inside the vase (`Prop_Key`, lying flat along local x, origin at its middle)."""
    rng = random.Random(733)
    _plank(kit, "Prop_Board", rng, BOARD_SIZE, IDENTITY, 0, RAW_BOARD, "M_Wood")
    kit.paint("Prop_Hammer", mk.cylinder(0.013, 0.27, 8), place((0.135, 0.0, 0.0), rot_y_deg=90.0), (0.74, 0.56, 0.36))
    kit.paint("Prop_Hammer", mk.box(0.032, 0.11, 0.032, 0.004), place((0.262, -0.010, 0.0)), STEEL, "M_Gloss")
    # Antique brass key: oval bow ring (-x), cylindrical stem, collar ring, and notched bit (+x).
    key_brass: Color = (0.86, 0.67, 0.26)
    bow_pts = [(-0.048 + 0.020 * math.cos(a), 0.016 * math.sin(a), 0.0) for a in (i * 2.0 * math.pi / 12.0 for i in range(13))]
    kit.paint("Prop_Key", mk.tube(bow_pts, 0.0042, 6), IDENTITY, key_brass, "M_Gloss")
    kit.paint("Prop_Key", mk.cylinder(0.0046, 0.092, 8), place((0.018, 0.0, 0.0), rot_y_deg=90.0), key_brass, "M_Gloss")
    kit.paint("Prop_Key", mk.cylinder(0.0072, 0.009, 8), place((-0.022, 0.0, 0.0), rot_y_deg=90.0), key_brass, "M_Gloss")
    kit.paint("Prop_Key", mk.box(0.026, 0.022, 0.006, 0.001), place((0.047, -0.013, 0.0)), key_brass, "M_Gloss")
    kit.paint("Prop_Key", mk.box(0.008, 0.010, 0.007, 0.001), place((0.047, -0.022, 0.0)), key_brass, "M_Gloss")


MUG_COLORS = [(0.80, 0.78, 0.70), (0.80, 0.78, 0.70), (0.14, 0.26, 0.48), (0.78, 0.42, 0.12)]
# A mug: its outline turned round its axis (radius, height; origin in the middle of its base) and its handle on +X.
# The shards of a broken mug are cut from the same shape (`build_mug_shards`, their own small model).
MUG_PROFILE = [(0.0, 0.0), (0.034, 0.0), (0.038, 0.008), (0.040, 0.085), (0.035, 0.085), (0.033, 0.014), (0.0, 0.014)]
MUG_HANDLE = [(0.038, 0.0, 0.068), (0.060, 0.0, 0.062), (0.066, 0.0, 0.044), (0.058, 0.0, 0.026), (0.038, 0.0, 0.022)]
MUG_HANDLE_RADIUS = 0.005
MUG_WALL = 0.005
MUG_SHARD_BANDS = [[(0.0382, 0.014), (0.0391, 0.050)], [(0.0391, 0.050), (0.040, 0.085)]]       # wall rings, bottom up
MUG_SHARD_SECTORS = 3
MUG_SHARD_STEPS = 6


def build_mug_shards(kit: Kit, index: int) -> int:
    """Mug `index` as pieces that fit together: two rings of wall pieces, the base and the handle, each an object of
    its own (`MugShard<index>_<nn>`). Local origin = middle of the base, as the mug's. Returns the piece count."""
    color = MUG_COLORS[index]
    count = 0
    for ring, profile in enumerate(MUG_SHARD_BANDS):
        cuts = [2.0 * math.pi * (k + 0.41 * ring) / MUG_SHARD_SECTORS + kit.rng.uniform(-0.25, 0.25) for k in range(MUG_SHARD_SECTORS)]
        cuts.append(cuts[0] + 2.0 * math.pi)
        for k in range(MUG_SHARD_SECTORS):
            bm, colors = _shard(profile, [color], cuts[k], cuts[k + 1], MUG_SHARD_STEPS, MUG_WALL, color)
            obj = kit.add("MugShard%d_%02d" % (index, count), bm, IDENTITY, "M_Gloss", color, smooth=False)
            _paint_faces(obj, colors)
            count += 1
    base = [(0.0, 0.0), (0.034, 0.0), (0.038, 0.008), (0.0382, 0.014), (0.0, 0.014)]
    kit.add("MugShard%d_%02d" % (index, count), mk.lathe(base, 18), IDENTITY, "M_Gloss", color, smooth=False)
    kit.add("MugShard%d_%02d" % (index, count + 1), mk.tube(MUG_HANDLE, MUG_HANDLE_RADIUS, 6), IDENTITY, "M_Gloss", color, smooth=False)
    return count + 2
TEA_BOX = (0.135, 0.072, 0.078)          # width, depth, height


def tea_frame() -> Matrix:
    """The worktop of the tea corner: x along the wall (north), -y into the room, z up from the top."""
    return wall_matrix("west", L.COUNTER["center_y"]) @ place((0.0, 0.0, L.COUNTER["top_z"]))


def kettle_stove_matrix() -> Matrix:
    """The kettle's place on the stove's top plate, beside the flue."""
    st = L.STOVE
    return stove_frame() @ place((-0.17, 0.02, st["body_top"] + st["top_plate"]))


def build_tea_things(kit: Kit) -> List[Dict[str, Any]]:
    """The kettle and the mugs (loose things), and the meshes the game moves with them: the kettle's lid, a tea bag, the
    bag's string with its label over a mug's rim. Returns the loose things."""
    red, black = (0.66, 0.15, 0.13), (0.10, 0.10, 0.10)
    body = [(0.0, 0.0), (0.075, 0.0), (0.092, 0.03), (0.09, 0.085), (0.066, 0.122), (0.050, 0.131), (0.045, 0.128), (0.060, 0.115), (0.083, 0.083),
            (0.085, 0.031), (0.070, 0.008), (0.0, 0.008)]
    kit.paint("Prop_Kettle", mk.lathe(body, 20), IDENTITY, red, "M_Gloss")
    kit.paint("Prop_Kettle", mk.tube([(0.07, 0.0, 0.06), (0.115, 0.0, 0.085), (0.145, 0.0, 0.125)], 0.012, 8), IDENTITY, red, "M_Gloss")
    arc = [(-0.07 * math.cos(math.radians(a)), 0.0, 0.115 + 0.090 * math.sin(math.radians(a))) for a in range(0, 181, 18)]
    kit.paint("Prop_Kettle", mk.tube(arc, 0.007, 8), IDENTITY, black, "M_Gloss")
    kit.paint("Prop_KettleLid", mk.lathe([(0.0, -0.002), (0.049, -0.002), (0.050, 0.004), (0.030, 0.012), (0.0, 0.014)], 18), IDENTITY, red, "M_Gloss")
    kit.paint("Prop_KettleLid", mk.lathe([(0.0, 0.012), (0.012, 0.014), (0.015, 0.028), (0.0, 0.034)], 10), IDENTITY, black, "M_Gloss")
    top = tea_frame()
    x, y, z = L.TEA["kettle_counter"]
    things: List[Dict[str, Any]] = [
        {"id": "kettle", "kind": "kettle", "mesh": "Room_Prop_Kettle", "matrix": top @ place((x, y, z + 0.001), rot_z_deg=180.0),
         "shape": {"type": "cylinder_y", "radius": 0.090, "length": 0.150, "center_y": 0.075}}]
    for index, color in enumerate(MUG_COLORS):
        group = "Prop_TeaMug%d" % index
        kit.paint(group, mk.lathe(MUG_PROFILE, 18), IDENTITY, color, "M_Gloss")
        kit.paint(group, mk.tube(MUG_HANDLE, MUG_HANDLE_RADIUS, 6), IDENTITY, color, "M_Gloss")
        mx, my, mz, turn = L.TEA["mugs"][index]
        things.append({"id": "mug_%d" % index, "kind": "mug", "mesh": "Room_" + group, "matrix": top @ place((mx, my, mz + 0.001), rot_z_deg=turn),
                       "shape": {"type": "cylinder_y", "radius": 0.040, "length": 0.085, "center_y": 0.0425}})
    # A bag hangs from its string's upper end; over a rim only the string and the label show outside.
    paper, string, label = (0.72, 0.62, 0.44), (0.86, 0.84, 0.78), (0.86, 0.68, 0.16)
    kit.paint("Prop_TeaBag", mk.tube([(0.0, 0.0, 0.0), (0.0, 0.0, -0.045)], 0.0008, 5), IDENTITY, string)
    kit.paint("Prop_TeaBag", mk.box(0.036, 0.009, 0.044, 0.004), place((0.0, 0.0, -0.066)), paper)
    kit.paint("Prop_TeaTag", mk.tube([(0.0, 0.006, -0.012), (0.0, 0.0, 0.0015), (0.0, -0.005, -0.004), (0.0, -0.006, -0.032)], 0.0008, 5), IDENTITY, string)
    kit.paint("Prop_TeaTag", mk.box(0.018, 0.0012, 0.022, 0.0), place((0.0, -0.0065, -0.042), rot_y_deg=6.0), label)
    return things


def _tea_devices(kit: Kit) -> List[Dict[str, Any]]:
    """The tea cabinet's door and the box of tea with its lid."""
    top = tea_frame()
    cab_x, cab_w, cab_d, cab_z, cab_h = L.TEA["cabinet"]
    cream = (0.74, 0.68, 0.54)
    width = cab_w * 0.5 - 0.006
    kit.paint("Prop_TeaDoor", mk.box(width, 0.016, cab_h - 0.006, 0.004), place((width * 0.5, -0.008, cab_h * 0.5)), cream)
    kit.paint("Prop_TeaDoor", mk.box(width - 0.084, 0.006, cab_h - 0.10, 0.003), place((width * 0.5, -0.018, cab_h * 0.5)), shade(cream, 1.08))
    kit.paint("Prop_TeaDoor", mk.cylinder(0.013, 0.02, 10, 0.003), place((width - 0.036, -0.028, 0.10), rot_x_deg=90.0), BRASS, "M_Gloss")
    hinge = top @ place((cab_x - cab_w * 0.5 + 0.003, -cab_d, cab_z))
    w, d, h = TEA_BOX
    green, dark, wall = (0.10, 0.30, 0.18), (0.06, 0.19, 0.11), 0.002
    for sx in (-1.0, 1.0):
        kit.paint("Prop_TeaBox", mk.box(wall, d, h, 0.0), place((sx * (w - wall) * 0.5, 0.0, h * 0.5)), dark)
    for sy in (-1.0, 1.0):
        kit.paint("Prop_TeaBox", mk.box(w, wall, h, 0.0), place((0.0, sy * (d - wall) * 0.5, h * 0.5)), green)
    kit.paint("Prop_TeaBox", mk.box(w, d, wall, 0.0), place((0.0, 0.0, wall * 0.5)), dark)
    kit.paint("Prop_TeaBox", mk.box(w * 0.62, 0.001, h * 0.52, 0.0), place((0.0, -d * 0.5 - 0.0004, h * 0.5)), (0.86, 0.80, 0.60))
    for i in range(9):                    # the bags stand in a row, their labels up
        bx = -w * 0.5 + 0.014 + i * (w - 0.028) / 8.0
        kit.paint("Prop_TeaBox", mk.box(0.007, d - 0.012, h - 0.022, 0.002), place((bx, 0.0, (h - 0.022) * 0.5 + 0.002), rot_y_deg=3.0), (0.74, 0.65, 0.48))
        kit.paint("Prop_TeaBox", mk.box(0.0012, 0.018, 0.018, 0.0), place((bx, -0.012 + 0.008 * (i % 3), h - 0.016)), (0.86, 0.68, 0.16))
    kit.paint("Prop_TeaBoxLid", mk.box(w + 0.002, d + 0.002, wall, 0.0), place((0.0, -d * 0.5, wall * 0.5)), green)
    kit.paint("Prop_TeaBoxLid", mk.box(w + 0.002, wall, 0.014, 0.0), place((0.0, -d - 0.001, -0.006)), green)
    bx, by, bz = L.TEA["box_counter"]
    inside = top @ place((cab_x - cab_w * 0.25 + 0.005, -cab_d * 0.5 - 0.035, cab_z + 0.0165), rot_z_deg=4.0)
    return [{"id": "tea_door", "mesh": "Room_Prop_TeaDoor", "states": {"closed": hinge, "open": hinge @ place((0.0, 0.0, 0.0), rot_z_deg=-112.0)}},
            {"id": "tea_box", "mesh": "Room_Prop_TeaBox", "states": {"cabinet": inside, "counter": top @ place((bx, by, bz + 0.001), rot_z_deg=-6.0)}},
            {"id": "tea_box_lid", "mesh": "Room_Prop_TeaBoxLid",
             "states": {"closed": place((0.0, d * 0.5, h + 0.0005)), "open": place((0.0, d * 0.5, h + 0.0005), rot_x_deg=-118.0)}}]


def _tea_anchors() -> Dict[str, Matrix]:
    """Frames of the tea game: the worktop, the water's outlet, and where the kettle can stand."""
    top = tea_frame()
    out = {"tea_counter": top, "kettle_stove": kettle_stove_matrix()}
    out["tea_tap"] = top @ place(L.TEA["tap"])
    out["kettle_sink"] = top @ place(L.TEA["kettle_sink"], rot_z_deg=180.0)
    out["kettle_counter"] = top @ place(L.TEA["kettle_counter"], rot_z_deg=180.0)
    out["tea_saucer"] = top @ place((L.TEA["saucer"][0], L.TEA["saucer"][1], 0.004))
    return out


def build_props(kit: Kit) -> Dict[str, Any]:
    """Build the prop meshes. Returns `props` (things with physics), `fixtures` (things that stand where they are:
    a mesh, and a solid box where they have one), `curtains` and the `door` leaf, each with its world matrix."""
    props: List[Dict[str, Any]] = []

    props.extend(_split_wood(kit))
    props.append(_axe(kit))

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
    _front_curtain(kit)
    fw = L.FRONT_WINDOW
    front_base = wall_matrix("south", fw["center_x"])
    front_outer = fw["width"] * 0.5 + fw["curtain_side"]
    front_curtains = [
        {"id": "front_curtain_left", "mesh": "Room_Prop_CurtainFront", "matrix": front_base @ place((-front_outer, -fw["rod_out"], 0.0))},
        {"id": "front_curtain_right", "mesh": "Room_Prop_CurtainFront",
         "matrix": front_base @ place((front_outer, -fw["rod_out"], 0.0), rot_z_deg=180.0)},
    ]
    _door(kit)
    d = L.DOOR
    hinge = wall_matrix("south", d["center_x"]) @ place((d["width"] * 0.5 - d["gap"], d["inset"], 0.0))
    # Built last: every prop above keeps its place in the list and its random numbers.
    fixtures = _crate(kit)
    fixtures.extend(_boards(kit))
    _boarding_kit(kit)
    props.extend(build_tea_things(kit))
    return {"props": props, "fixtures": fixtures, "curtains": curtains, "front_curtains": front_curtains,
            "door": {"mesh": "Room_Prop_Door", "matrix": hinge}}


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
        # A hammer behind the candles (its head at the drawer's left side) and a carton of nails behind it, with a
        # few nails lying loose: what boards up a window.
        kit.paint(group, mk.cylinder(0.012, 0.24, 8), place((-0.365, 0.235, floor + 0.014), rot_y_deg=90.0), (0.74, 0.56, 0.36))
        kit.paint(group, mk.box(0.030, 0.100, 0.028, 0.004), place((-0.488, 0.235, floor + 0.0142)), STEEL, "M_Gloss")
        kit.paint(group, mk.box(0.085, 0.048, 0.026, 0.002), place((-0.415, 0.338, floor + 0.013)), (0.62, 0.50, 0.34))
        kit.paint(group, mk.box(0.073, 0.036, 0.002, 0.0), place((-0.415, 0.338, floor + 0.0272)), STEEL, "M_Gloss")
        for i, (nx, ny, turn) in enumerate(((-0.325, 0.318, 20.0), (-0.300, 0.345, -35.0), (-0.335, 0.352, 70.0))):
            kit.paint(group, mk.cylinder(0.0018, 0.06, 6), place((nx, ny, floor + 0.0019), rot_y_deg=90.0, rot_z_deg=turn), STEEL, "M_Gloss")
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


ASH_DEPTH = 0.003           # the dust on the grate; everything in the fire lies on it


def _segment_gap(p1: Vector, q1: Vector, p2: Vector, q2: Vector) -> float:
    """The shortest distance between two segments."""
    d1, d2, r = q1 - p1, q2 - p2, p1 - p2
    a, e, f, c, b = d1.dot(d1), d2.dot(d2), d2.dot(r), d1.dot(r), d1.dot(d2)
    denom = a * e - b * b
    s = min(max((b * f - c * e) / denom, 0.0), 1.0) if denom > 1e-12 else 0.0
    t = (b * s + f) / e
    if t < 0.0:
        t, s = 0.0, min(max(-c / a, 0.0), 1.0)
    elif t > 1.0:
        t, s = 1.0, min(max((b - c) / a, 0.0), 1.0)
    return ((p1 + d1 * s) - (p2 + d2 * t)).length


def _leaning(low: Vector, high: Vector, outward: Vector, length: float) -> Matrix:
    """A split piece (lying along its X, flat side on z = 0, bark towards +Z) leaning from `low` up towards
    `high` with the middle line of its flat side, the bark looking `outward`."""
    along = (high - low).normalized()
    out = (outward - along * outward.dot(along)).normalized()
    side = out.cross(along)
    turn = Matrix((along, side, out)).transposed().to_4x4()
    return Matrix.Translation(low + along * (length * 0.5)) @ turn


def _lump(radius: float, rng: random.Random, rough: float, rings: int = 4, segments: int = 7) -> bmesh.types.BMesh:
    """An uneven ball: a coal, or a crumpled sheet of paper."""
    bm = _sphere(radius, rings, segments)
    for vert in bm.verts:
        vert.co *= rng.uniform(1.0 - rough, 1.0 + rough * 0.4)
    return bm


def _stove_parts(kit: Kit) -> List[Dict[str, Any]]:
    """The stove's door and what lies in the firebox, as devices. The door hangs on its hinge (origin, the slab
    reaching towards +X, its front towards -Y) and swings open into the room. The fire's parts are all built in
    the firebox's frame (`firebox_frame`: origin on the grate, x across, -y = front): ash, a bed of coals, crumpled
    paper, kindling, and three pieces of wood (A at the back, B in front of it, C across the two). The game shows,
    hides and chars them (`StoveView`). The matchbox lies on the hearth; one match is a part of its own."""
    st = L.STOVE
    rng = random.Random(7717)
    out: List[Dict[str, Any]] = []
    iron = shade(L.IRON, 3.0)

    door = st["door"]
    dw, dh, dt = door["width"], door["height"], door["thickness"]
    ww, wh = door["window"]
    group = "Prop_StoveDoor"
    side = (dw - ww) * 0.5
    for x in (side * 0.5, dw - side * 0.5):
        kit.paint(group, mk.box(side, dt, dh, 0.005, 2), place((x, -dt * 0.5, 0.0)), iron, "M_Iron")
    rail = (dh - wh) * 0.5
    for z in (-(dh - rail) * 0.5, (dh - rail) * 0.5):
        kit.paint(group, mk.box(ww + 0.004, dt, rail, 0.005, 2), place((dw * 0.5, -dt * 0.5, z)), iron, "M_Iron")
    kit.add(group, mk.box(ww + 0.01, 0.004, wh + 0.01, 0.0), place((dw * 0.5, -dt * 0.5, 0.0)), "M_Glass", (0.62, 0.55, 0.48))
    for z in (-0.13, 0.13):
        kit.paint(group, mk.cylinder(0.009, 0.05, 8, 0.002), place((0.0, -dt * 0.5, z)), L.IRON, "M_Iron")
    # The latch: a brass lever on the free edge, standing off the door on a short stem.
    brass = (0.62, 0.50, 0.24)
    kit.paint(group, mk.cylinder(0.008, 0.03, 8), place((dw - 0.022, -dt - 0.013, 0.0), rot_x_deg=90.0), brass, "M_Gloss")
    kit.paint(group, mk.box(0.022, 0.014, 0.12, 0.005, 2), place((dw - 0.022, -dt - 0.030, -0.02)), brass, "M_Gloss")
    half_open, open_low, open_high = st["opening"]
    hinge = stove_frame() @ place((-dw * 0.5, -st["depth"] * 0.5 - 0.003, (open_low + open_high) * 0.5))
    out.append({"id": "stove_door", "mesh": "Room_" + group,
                "states": {"closed": hinge, "open": hinge @ Matrix.Rotation(math.radians(-door["open_deg"]), 4, "Z")}})

    fire = firebox_frame()
    in_w, in_d = st["width"] - 2.0 * st["wall"], st["depth"] - 2.0 * st["wall"]

    def part(name: str, states: Dict[str, Matrix] = None) -> None:
        out.append({"id": "stove_" + name.lower(), "mesh": "Room_Prop_Stove" + name, "states": states or {"rest": fire}})

    # Ash: uneven banks along the sides and the back of the firebox's floor, thinning out towards the grate in the
    # middle, which stays bare (`STOVE["grate"]`: its slots let the ash fall and the air in).
    gx, gy0, gy1 = st["grate"]
    ash = mk.box(in_w - 0.006, in_d - 0.006, 0.002, 0.0)
    bmesh.ops.subdivide_edges(ash, edges=ash.edges[:], cuts=11, use_grid_fill=True)

    def off_grate(x: float, y: float) -> float:
        return max(abs(x) - gx, gy0 - y, y - gy1)

    bare = [face for face in ash.faces if all(off_grate(v.co.x, v.co.y) < 0.004 for v in face.verts)]
    bmesh.ops.delete(ash, geom=bare, context="FACES")
    for vert in ash.verts:
        if vert.co.z > 0.0:
            rise = min(max(off_grate(vert.co.x, vert.co.y) / 0.06, 0.0), 1.0)
            vert.co.z = 0.001 + 0.024 * rise * rng.uniform(0.55, 1.0)
    kit.paint("Prop_StoveAsh", ash, place((0.0, 0.0, 0.001)), (0.23, 0.215, 0.20))
    part("Ash")
    # Coals: lumps scattered over the ash, denser in the middle.
    for _ in range(30):
        r = rng.uniform(0.016, 0.032)
        x = rng.gauss(0.0, 0.11)
        y = rng.gauss(0.0, 0.075)
        if abs(x) > in_w * 0.5 - 0.05 or abs(y) > in_d * 0.5 - 0.05:
            continue
        lump = _lump(r, rng, 0.35)
        bmesh.ops.scale(lump, vec=(1.0, 1.0, 0.62), verts=lump.verts)
        kit.add("Prop_StoveEmbers", lump, place((x, y, ASH_DEPTH + r * 0.45), rot_z_deg=rng.uniform(0.0, 360.0)), "M_Paint", (0.10, 0.085, 0.08),
                smooth=False)
    part("Embers")
    # The laid fire, as the user lays their own stove (second photo, 2026-12-10). Laid by hand, piece by piece, so
    # that everything rests on something (1 mm apart) and nothing runs through anything:
    #  - pieces A (left) and B (right), halves, lean towards each other and meet with the top edges of their flat
    #    sides, bark outside ("laid"); when the kindling has burnt they lie on the coals ("rest");
    #  - a ball of crumpled newspaper on the grate under them, in front of the middle;
    #  - kindling: each stick stands on the grate and lies with its top on the flat side of A or of B.
    # The build checks the numbers below and stops when anything clashes.
    quarter = SPLIT_QUARTER["radius"]
    half_r = SPLIT_HALF["radius"]
    gap = 0.008                                       # half the channel between A and B at rest
    floor_z = ASH_DEPTH
    paper = (0.80, 0.78, 0.71)
    # Paper: three crumpled sheets pushed together into one loose mass under the kindling (they may run into each
    # other: paper on paper). Each is given by its centre and by how far it reaches along x, y, z.
    papers = [(Vector((0.0, -0.075, floor_z + 0.045)), (0.095, 0.066, 0.050), 0.040),
              (Vector((0.062, -0.050, floor_z + 0.032)), (0.040, 0.040, 0.036), 0.030),
              (Vector((-0.080, -0.100, floor_z + 0.030)), (0.042, 0.042, 0.036), 0.030)]
    for centre, reach, radius in papers:
        sheet = _lump(radius, rng, 0.5, 7, 12)        # reaches 1.2 x its radius
        bmesh.ops.scale(sheet, vec=tuple(axis / (1.2 * radius) for axis in reach), verts=sheet.verts)
        kit.add("Prop_StovePaper", sheet, place(tuple(centre)), "M_Paint", paper, smooth=False)
    part("Paper")

    # The pieces: each leans on the middle line of its flat side, from its foot on the grate to the top edge.
    # A and B meet at the top (2 mm apart), A a little further back than B; C, when the player adds it to the
    # laid fire, leans on the pair from behind.
    len_a, len_b, len_c = 0.31, 0.30, 0.28
    # Not a neat A: piece A lies flatter, B stands steeper and reaches a little over A's top edge.
    feet = {"a": (Vector((-0.215, 0.018, floor_z)), Vector((-0.021, 0.018, floor_z + 0.2418)), Vector((-1.0, 0.0, 0.3)), len_a),
            "b": (Vector((0.150, -0.014, floor_z)), Vector((-0.019, -0.014, floor_z + 0.2479)), Vector((1.0, 0.0, 0.3)), len_b),
            "c": (Vector((-0.020, 0.170, floor_z)), Vector((-0.020, 0.078, floor_z + 0.2645)), Vector((0.0, 1.0, 0.3)), len_c)}
    leans = {name: _leaning(*spec) for name, spec in feet.items()}
    lean_a, lean_b, lean_c = leans["a"], leans["b"], leans["c"]

    def on_face(name: str, along: float, across: float, radius: float) -> Vector:
        """The point where a stick's axis ends when it lies on a piece's flat side: `along` from the piece's
        foot, `across` from the middle line (in the piece's own side direction)."""
        return leans[name] @ Vector((along - feet[name][3] * 0.5, across, -(radius + 0.001)))

    foot_z = floor_z + 0.010
    # Kindling of mixed thickness (`radius`: the tube a stick fits in): its foot on the grate, its top.
    sticks: List[Tuple[float, Vector, Vector]] = [
        # On A's flat side: two from the left, and a long one from the front right, across the paper.
        (0.008, Vector((-0.135, -0.175, foot_z)), on_face("a", 0.200, -0.020, 0.008)),
        (0.007, Vector((-0.180, -0.100, foot_z)), on_face("a", 0.135, 0.010, 0.007)),
        (0.009, Vector((0.105, -0.205, foot_z)), on_face("a", 0.262, -0.036, 0.009)),
        # On B's flat side: two from the right, and a long one from the front left, crossing the one above.
        (0.008, Vector((0.130, -0.150, foot_z)), on_face("b", 0.190, 0.010, 0.008)),
        (0.006, Vector((0.128, -0.105, foot_z)), on_face("b", 0.115, 0.000, 0.006)),
        (0.009, Vector((-0.090, -0.208, foot_z)), on_face("b", 0.255, 0.040, 0.009)),
        # Two long ones leaning on the front edges of the pieces, their tops sticking out above them.
        (0.010, Vector((-0.030, -0.212, foot_z)), Vector((0.012, -0.081, floor_z + 0.288))),
        (0.008, Vector((0.050, -0.214, foot_z)), Vector((-0.048, -0.049, floor_z + 0.262))),
        # Two from behind.
        (0.008, Vector((-0.065, 0.130, foot_z)), on_face("a", 0.190, 0.040, 0.008)),
        (0.007, Vector((0.070, 0.125, foot_z)), on_face("b", 0.180, -0.040, 0.007)),
        # Filling the gaps (the user, 2026-12-10: the ten above stood too far apart). Places found by the scratch
        # search `lay_dense.py`: each within 12 mm of a stick already standing; eleven in front, three behind.
        (0.010, Vector((-0.104, -0.058, foot_z)), on_face("a", 0.181, -0.007, 0.010)),
        (0.008, Vector((-0.134, -0.099, foot_z)), on_face("a", 0.129, 0.041, 0.008)),
        (0.008, Vector((-0.114, -0.148, foot_z)), Vector((-0.021, -0.102, floor_z + 0.293))),
        (0.008, Vector((0.102, -0.170, foot_z)), on_face("b", 0.279, -0.020, 0.008)),
        (0.009, Vector((0.020, -0.172, foot_z)), Vector((0.025, -0.080, floor_z + 0.234))),
        (0.007, Vector((-0.143, -0.071, foot_z)), on_face("a", 0.112, 0.043, 0.007)),
        (0.007, Vector((-0.034, -0.190, foot_z)), Vector((-0.012, -0.076, floor_z + 0.293))),
        (0.008, Vector((0.132, -0.066, foot_z)), on_face("b", 0.142, -0.046, 0.008)),
        (0.007, Vector((0.001, -0.207, foot_z)), on_face("a", 0.239, -0.046, 0.007)),
        (0.008, Vector((-0.133, -0.127, foot_z)), on_face("a", 0.121, -0.045, 0.008)),
        (0.007, Vector((0.133, -0.127, foot_z)), on_face("b", 0.168, -0.029, 0.007)),
        (0.010, Vector((-0.076, 0.085, foot_z)), on_face("a", 0.214, 0.017, 0.010)),
        (0.007, Vector((-0.051, 0.102, foot_z)), on_face("a", 0.217, 0.047, 0.007)),
        (0.011, Vector((0.053, 0.059, foot_z)), on_face("a", 0.274, -0.013, 0.011)),
    ]
    # The check: sticks against each other, the paper and the three pieces (sampled along each stick).
    clashes: List[str] = []
    for index, (radius, low, high) in enumerate(sticks):
        for other_index, (other_radius, other_low, other_high) in enumerate(sticks[index + 1:]):
            if _segment_gap(low, high, other_low, other_high) < radius + other_radius:
                clashes.append("sticks %d and %d" % (index, index + 1 + other_index))
        for step in range(61):
            p = low.lerp(high, step / 60.0)
            for paper_index, (centre, reach, _radius) in enumerate(papers):
                if sum(((p[axis] - centre[axis]) / (reach[axis] + radius)) ** 2 for axis in range(3)) < 1.0:
                    clashes.append("stick %d in paper %d" % (index, paper_index))
            for name, lean in leans.items():
                q = lean.inverted() @ p
                if abs(q.x) < feet[name][3] * 0.5 + radius and abs(q.y) < half_r + radius and -radius < q.z < half_r + radius:
                    clashes.append("stick %d in piece %s" % (index, name))
    if clashes:
        raise RuntimeError("The laid fire runs through itself: %s." % ", ".join(sorted(set(clashes))))
    for radius, low, high in sticks:
        # A split stick: flat sides, the top narrower and off to one side; it fits in the tube of `radius`.
        width = radius * 1.55
        thick = radius * 1.15
        lean = rng.uniform(0.001, 0.003)
        top = width * rng.uniform(0.5, 0.8)
        bm = mk.prism([(width * 0.5, -thick * 0.5), (width * 0.5 - lean, thick * 0.5), (width * 0.5 - lean - top, thick * 0.5),
                       (-width * 0.5, -thick * 0.5)], (high - low).length)
        mk.uv_grain(bm, L.WOOD_TILE, 0, (rng.random(), rng.random()))
        tone = rng.uniform(0.84, 1.0)
        turn = (high - low).to_track_quat("X", "Z").to_matrix().to_4x4() @ Matrix.Rotation(rng.uniform(-0.6, 0.6), 4, "X")
        kit.add("Prop_StoveKindling", bm, Matrix.Translation((low + high) * 0.5) @ turn, "M_Wood",
                (SPLIT_FACE[0] * tone, SPLIT_FACE[1] * tone * 0.97, SPLIT_FACE[2] * tone * 0.92), smooth=False)
    part("Kindling")
    # The three pieces, all halves. At rest A lies at the back and B in front, flat sides down; C leans on the
    # leaning pair from behind ("high"), on the two at rest ("top"), in the place of one that has burnt away ("back" for A,
    # "front" for B), or alone ("low").
    _split_piece(kit, "Prop_StovePieceA", _half_outline(half_r, rng), len_a)
    _split_piece(kit, "Prop_StovePieceB", _half_outline(half_r, rng), len_b)
    _split_piece(kit, "Prop_StovePieceC", _half_outline(half_r, rng), len_c)
    part("PieceA", {"laid": fire @ lean_a, "rest": fire @ place((-0.008, gap + half_r, floor_z), rot_z_deg=-2.0)})
    part("PieceB", {"laid": fire @ lean_b, "rest": fire @ place((0.010, -gap - half_r, floor_z), rot_z_deg=182.0)})
    on_pair = floor_z + half_r + 0.002
    part("PieceC", {"top": fire @ place((0.0, 0.0, on_pair), rot_z_deg=3.0),
                    "high": fire @ lean_c,
                    "back": fire @ place((0.0, gap + half_r, floor_z), rot_z_deg=-4.0),
                    "front": fire @ place((0.0, -gap - half_r, floor_z), rot_z_deg=5.0),
                    "low": fire @ place((0.0, 0.0, floor_z), rot_z_deg=8.0)})

    # The matchbox on the side table next to the vase, and one match (origin at its bare end, the
    # head at +X); the game takes both into the hand.
    kit.paint("Prop_Matchbox", mk.box(0.053, 0.036, 0.015, 0.0015), IDENTITY, (0.80, 0.20, 0.12))
    for sy in (-1.0, 1.0):
        kit.paint("Prop_Matchbox", mk.box(0.050, 0.0006, 0.011, 0.0), place((0.0, sy * 0.0183, 0.0)), (0.30, 0.20, 0.16))
    kit.paint("Prop_Matchbox", mk.box(0.034, 0.020, 0.0006, 0.0), place((0.0, 0.0, 0.0078)), (0.95, 0.82, 0.34))
    table = L.SIDE_TABLE
    box_at = place((table["position"][0] - 0.13, table["position"][1] - 0.07, table["height"] + 0.0085), rot_z_deg=28.0)
    out.append({"id": "matchbox", "mesh": "Room_Prop_Matchbox", "states": {"rest": box_at}})
    kit.paint("Prop_Match", mk.box(0.044, 0.0022, 0.0022, 0.0), place((0.022, 0.0, 0.0)), (0.90, 0.80, 0.58))
    kit.paint("Prop_Match", _lump(0.0026, rng, 0.1, 3, 6), place((0.045, 0.0, 0.0)), (0.45, 0.14, 0.10))
    out.append({"id": "match", "mesh": "Room_Prop_Match", "states": {"rest": box_at @ place((0.0, 0.0, 0.012))}})
    return out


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
    devices.extend(_stove_parts(kit))
    devices.extend(_tea_devices(kit))
    # Where the dusty record lies in the bottom drawer (with the drawer shut), and the frames of the turntable and the tray.
    bottom_closed = devices[2]["states"]["closed"]
    anchors = {"turntable": tf, "tray": tray_frame(), "komoda": kf, "stove": stove_frame(), "stove_firebox": firebox_frame(),
               "dusty_record": bottom_closed @ place((0.36, 0.21, DRAWER_FLOOR + 0.003), rot_z_deg=-7.0), **_tea_anchors()}
    return {"devices": devices, "sockets": sockets, "anchors": anchors}
