"""The arena of the zombie finale ("Konec večera"), built on the world outside of the room build.

Blender coordinates (metres) as in `room_engine.layout`; `layout.to_godot()` converts for `arena.json`. The door
is in the south wall of the clubhouse (y < 0), the gate and the lane lie south of it, the village ("home") far
south on its hill.

Groups (exported as `Arena_<Group>` objects of `arena.glb`):
    Exterior, ExteriorShadow, ExteriorGlow, ExteriorAdd   the room build's world outside, rebuilt here with the
                    same seed and order (so the same), without the gate leaf, plus the arena's own pines, lamp
                    glows, light pools and moon shadows; the finale hides the room's copy and shows this one
    Gate            the gate leaf (the finale swings it open on its hinge)
    House           the clubhouse from outside: log walls, roof under snow, chimney, window frame, porch sides
    PorchGlow, PorchAdd, WindowAdd   the clubhouse's own lights (the porch lantern's glass and pool, the pools under
                    the windows), apart so the game can switch them (`FinaleArena.set_porch_light`, `set_window_light`)
    Props           the road home, its lamp posts, bushes, spruces
    Wreck, WreckGlow, WreckAdd, WreckShadow   what only the finale shows: the cars, the blockade on the road home,
                    the burning house (`FinaleArena.set_aftermath`)
    GroundCollision the ground near the arena, exactly as drawn (the game builds its collision from it)
All drawn groups use the exterior's materials: unlit in the room, lit on top in the finale (`exterior_night`).

`build_items()` makes the hand-held things for `items.glb`: the pistol (frame, slide, magazine), a casing, the
hatchet and the torch, each around its grip (the hand's socket), forward along +Y (Godot -Z).
"""

import math
import random
from contextlib import contextmanager
from typing import Any, Dict, List, Optional, Sequence, Tuple

import bmesh
from mathutils import Matrix, Vector

from room_engine import exterior as ex
from room_engine import layout as L
from room_engine import meshkit as mk
from room_engine.meshkit import Kit, place

Color = Tuple[float, float, float]
IDENTITY = Matrix.Identity(4)
LIT, SHADOW, GLOW, ADD = ex.LIT, ex.SHADOW, ex.GLOW, ex.ADD
GATE, HOUSE, PROPS, GROUND = "Gate", "House", "Props", "GroundCollision"
# The clubhouse's own lights, apart from the rest so the game can switch them: the porch lantern's glass, its pool
# of light on the snow, and the pools under the two windows (the room's light falling out).
PORCH_GLOW, PORCH_ADD, WINDOW_ADD = "PorchGlow", "PorchAdd", "WindowAdd"
# What only the finale shows (the wrecks, the blockade, the burning house, the friends' car): groups of their own, so
# the title screen and the arrival can show the same yard on a quiet evening (`FinaleArena.set_aftermath`).
WRECK_GROUPS = {LIT: "Wreck", PROPS: "Wreck", GLOW: "WreckGlow", ADD: "WreckAdd", SHADOW: "WreckShadow"}
MAT, MAT_GLOW, MAT_ADD = ex.MAT, ex.MAT_GLOW, ex.MAT_ADD

SNOW = ex.SNOW
LOG: Color = (0.36, 0.25, 0.17)
LOG_DARK: Color = (0.27, 0.18, 0.12)
LOG_END: Color = (0.55, 0.42, 0.29)
ROOF: Color = (0.20, 0.15, 0.12)
SHUTTER: Color = (0.16, 0.27, 0.20)
STONE: Color = (0.36, 0.35, 0.34)
GLASS: Color = (0.035, 0.045, 0.06)
TYRE: Color = (0.035, 0.035, 0.04)
CHROME: Color = (0.42, 0.43, 0.46)
BUSH: Color = (0.10, 0.16, 0.10)
BUSH_DARK: Color = (0.07, 0.11, 0.08)
FIRE: Color = (1.0, 0.42, 0.10)
FIRE_HOT: Color = (1.0, 0.72, 0.30)
LANTERN: Color = (1.0, 0.74, 0.42)

# --- The house from outside -----------------------------------------------------------------------------------------
WALL = L.WALL_THICKNESS
OX, OY = L.HALF_X + WALL, L.HALF_Y + WALL     # outer faces of the walls
LOG_R = 0.125
# The logs lie inside the wall's thickness: their outer side stands LOG_OUT proud of the wall's outer face, so the
# room's reveal boards end behind it. LOG_AXIS: a log's middle line from that face (inwards).
LOG_OUT = 0.02
LOG_AXIS = LOG_OUT - LOG_R
LOG_STEP = 0.235
EAVE_Z = 2.95
PITCH = math.radians(36.0)
EAVE_OVER, GABLE_OVER = 0.45, 0.50
PORCH_X0 = L.DOOR["center_x"] - L.DOOR["porch"][0] * 0.5
PORCH_X1 = L.DOOR["center_x"] + L.DOOR["porch"][0] * 0.5
PORCH_Y1 = -OY - L.DOOR["porch"][1]           # the porch's open front
PORCH_H = L.DOOR["porch"][2]
CHIMNEY = L.CHIMNEY_CENTER                    # the stack stands on the room's chimney (`room_engine.builders.build_chimney`)
CHIMNEY_SIDE = L.CHIMNEY["size"]

# --- The road home and the arena's borders --------------------------------------------------------------------------
ROAD = [(-2.0, -18.7), (-2.2, -25.0), (-2.6, -31.0), (-3.2, -38.0), (-3.9, -46.0), (-4.6, -55.0), (-5.3, -65.0), (-6.0, -76.0)]
ROAD_WIDTH = 4.2
ROAD_LAMPS = [(-24.0, 1.0), (-36.0, -1.0), (-47.0, 1.0), (-58.0, -1.0), (-69.0, 1.0)]       # (y, side)
LAMP_HEIGHT = 4.3
BURNING_HOUSE = (1.5, -59.0)
# The play area: x from -BORDER_X to BORDER_X, y from the lane's far side to BORDER_NORTH; the road home is a funnel
# south of the lane, its sides FUNNEL_WEST and FUNNEL_EAST from the road's middle. The blockade cuts it at
# BLOCKADE_Y: north of it the party's, south of it where the dead come from, out to FUNNEL_END.
BORDER_X = 21.0
BORDER_NORTH = 16.5
BORDER_SOUTH = -20.6
FUNNEL_WEST, FUNNEL_EAST = 4.0, 4.6
FUNNEL_END = -40.5
BLOCKADE_Y = -31.0


def road_x(y: float) -> float:
    """The road's middle at `y` (between the polyline's points)."""
    for (xa, ya), (xb, yb) in zip(ROAD[:-1], ROAD[1:]):
        if ya >= y >= yb:
            t = (y - ya) / (yb - ya)
            return xa + (xb - xa) * t
    return ROAD[-1][0] if y < ROAD[-1][1] else ROAD[0][0]


def funnel(y: float) -> Tuple[float, float]:
    """The funnel's west and east side (x) at `y`."""
    cx = road_x(y)
    return cx - FUNNEL_WEST, cx + FUNNEL_EAST


# ----------------------------------------------------------------------------------------------
# What the game needs (Godot coordinates are made in `export_dict`)
# ----------------------------------------------------------------------------------------------

class Record:
    """Colliders, lights and points collected while building, in Blender coordinates."""

    def __init__(self) -> None:
        self.boxes: List[Dict[str, Any]] = []         # {center (x, y, z), size (sx, sy, sz), yaw_deg, who}
        self.wedges: List[List[Tuple[float, float, float]]] = []      # convex colliders by their corners (ramps)
        self.cylinders: List[Dict[str, Any]] = []     # {center (x, y), radius, z0, z1}
        self.lamps: List[Dict[str, Any]] = []
        self.fires: List[Dict[str, Any]] = []
        self.chimneys: List[Tuple[float, float, float]] = []
        self.spawns: List[Dict[str, Any]] = []
        self.points: Dict[str, Any] = {}

    def box(self, center: Sequence[float], size: Sequence[float], yaw_deg: float = 0.0, who: str = "all") -> None:
        self.boxes.append({"center": tuple(center), "size": tuple(size), "yaw_deg": yaw_deg, "who": who})

    def wedge(self, points: Sequence[Sequence[float]]) -> None:
        self.wedges.append([(p[0], p[1], p[2]) for p in points])

    def wall(self, a: Tuple[float, float], b: Tuple[float, float], who: str = "all", height: float = 4.0, thick: float = 0.6) -> None:
        """A wall from `a` to `b` standing on the ground (which may rise along it): `height` above its highest
        point, a metre below its lowest."""
        mx, my = (a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        yaw = math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))
        heights = [ex.ground_height(a[0] + (b[0] - a[0]) * t / 12.0, a[1] + (b[1] - a[1]) * t / 12.0) for t in range(13)]
        z0, z1 = min(heights) - 1.0, max(heights) + height
        self.box((mx, my, (z0 + z1) * 0.5), (length + thick, thick, z1 - z0), yaw, who)

    def cylinder(self, x: float, y: float, radius: float, height: float) -> None:
        z = ex.ground_height(x, y)
        self.cylinders.append({"center": (x, y), "radius": radius, "z0": z - 0.3, "z1": z + height})


# ----------------------------------------------------------------------------------------------
# The house
# ----------------------------------------------------------------------------------------------

def _log(kit: Kit, rng: random.Random, a: Vector, b: Vector, radius: float) -> None:
    """One log from `a` to `b` with its cut ends a lighter colour."""
    tint = LOG if rng.random() < 0.6 else LOG_DARK
    kit.add(HOUSE, mk.tube([a[:], b[:]], radius * rng.uniform(0.94, 1.04), 8), IDENTITY, MAT, tint, smooth=False)
    direction = (b - a).normalized()
    for end, sign in ((a, -1.0), (b, 1.0)):
        cap = mk.cylinder(radius * 0.92, 0.012, 8)
        rot = direction.to_track_quat("Z", "Y").to_matrix().to_4x4()
        kit.add(HOUSE, cap, Matrix.Translation(end + direction * sign * 0.004) @ rot, MAT, LOG_END, smooth=False)


def _wall_logs(kit: Kit, rng: random.Random, wall: str, gaps: Sequence[Tuple[float, float, float, float]]) -> None:
    """Logs of one wall up to the eave. `gaps` = (along0, along1, z0, z1) openings the logs stop at."""
    for a, b in _log_pieces(wall, gaps):
        _log(kit, rng, a, b, LOG_R)


def _log_pieces(wall: str, gaps: Sequence[Tuple[float, float, float, float]]) -> List[Tuple[Vector, Vector]]:
    """The ends of every log of one wall (`_wall_logs`), from the bottom up."""
    horizontal = wall in ("south", "north")
    offset = 0.0 if wall in ("east", "west") else LOG_STEP * 0.5
    sign = -1.0 if wall in ("south", "west") else 1.0
    face = (OY if horizontal else OX) + LOG_AXIS
    reach = (OX if horizontal else OY) + 0.28
    z = LOG_R * 0.85 + offset
    logs: List[Tuple[Vector, Vector]] = []
    while z < EAVE_Z - LOG_R * 0.5:
        pieces = [(-reach, reach)]
        for a0, a1, z0, z1 in gaps:
            if z + LOG_R * 0.8 > z0 and z - LOG_R * 0.8 < z1:
                cut = []
                for p0, p1 in pieces:
                    if a1 <= p0 or a0 >= p1:
                        cut.append((p0, p1))
                        continue
                    if a0 > p0 + 0.05:
                        cut.append((p0, a0))
                    if a1 < p1 - 0.05:
                        cut.append((a1, p1))
                pieces = cut
        for p0, p1 in pieces:
            if horizontal:
                logs.append((Vector((p0, sign * face, z)), Vector((p1, sign * face, z))))
            else:
                logs.append((Vector((sign * face, p0, z)), Vector((sign * face, p1, z))))
        z += LOG_STEP
    return logs


def _ridge_z() -> float:
    return EAVE_Z + OX * math.tan(PITCH) + 0.06


def _gable(kit: Kit, rng: random.Random, sign: float) -> None:
    """The triangle of boards above the eave on the north (sign +1) or the south (sign -1) wall."""
    rise = _ridge_z() - EAVE_Z
    half = OX + 0.05
    tri = mk.prism([(-half, 0.0), (half, 0.0), (0.0, rise)], 0.07)
    kit.add(HOUSE, tri, place((0.0, sign * (OY + 0.02), EAVE_Z - 0.06), rot_z_deg=90.0), MAT, LOG_DARK, smooth=False)
    # Battens over the boards.
    for i in range(-6, 7):
        x = i * half / 6.5
        top = rise * (1.0 - abs(x) / half)
        if top < 0.15:
            continue
        kit.add(HOUSE, mk.box(0.07, 0.035, top, 0.006), place((x, sign * (OY + 0.07), EAVE_Z - 0.06 + top * 0.5)), MAT,
                LOG if i % 2 else ROOF, smooth=False)


def _roof(kit: Kit, rng: random.Random) -> None:
    ridge = _ridge_z()
    span = OX + EAVE_OVER
    slab = span / math.cos(PITCH)
    length = 2.0 * (OY + GABLE_OVER)
    eave_edge = ridge - span * math.tan(PITCH)
    for side in (-1.0, 1.0):
        cx = side * span * 0.5
        cz = (ridge + eave_edge) * 0.5
        rot = math.degrees(PITCH) * side
        frame = place((cx, 0.0, cz), rot_y_deg=rot)
        kit.add(HOUSE, mk.box(slab + 0.05, length, 0.08, 0.01), frame, MAT, ROOF, smooth=False)
        kit.add(HOUSE, mk.box(slab - 0.02, length - 0.06, 0.22, 0.08), frame @ place((0.02 * side, 0.0, 0.15)), MAT, SNOW, smooth=False)
        # Snow hanging over the eave and icicles under it.
        edge_x = side * span
        kit.add(HOUSE, mk.cylinder(0.11, length - 0.1, 7), place((edge_x - side * 0.04, 0.0, eave_edge + 0.12), rot_x_deg=90.0), MAT, SNOW,
                smooth=False)
        y = -OY - GABLE_OVER + 0.2
        while y < OY + GABLE_OVER - 0.2:
            if rng.random() < 0.55:
                h = rng.uniform(0.08, 0.34)
                kit.add(HOUSE, mk.cylinder(0.002, h, 5, radius_top=0.022), place((edge_x - side * 0.02, y, eave_edge - h * 0.5 + 0.02)), MAT,
                        (0.78, 0.84, 0.95), smooth=False)
            y += rng.uniform(0.18, 0.42)
    # Ridge cap.
    kit.add(HOUSE, mk.cylinder(0.12, length + 0.04, 7), place((0.0, 0.0, ridge + 0.12), rot_x_deg=90.0), MAT, SNOW, smooth=False)


def _chimney(kit: Kit, rec: Record) -> None:
    """The chimney's stack from the room's ceiling up through the roof: the same square the room's chimney stands on,
    so the stove's flue, the pillar in the corner and the smoke are one thing. It stands near the eave, so it is tall:
    its top reaches a line falling 10 degrees from the ridge, the rule of thumb for a chimney to draw."""
    x, y = CHIMNEY
    side = CHIMNEY_SIDE
    # The stack must stand inside the walls and under the roof it comes out of.
    assert abs(x) + side * 0.5 <= L.HALF_X + 1e-6 and abs(y) + side * 0.5 <= L.HALF_Y + 1e-6, "the chimney stands outside the room"
    roof_here = _ridge_z() - (abs(x) - side * 0.5) * math.tan(PITCH)       # the roof at the stack's uphill side
    top = max(_ridge_z() - abs(x) * math.tan(math.radians(10.0)) + 0.15, roof_here + 1.0)
    bottom = L.HEIGHT
    assert bottom < roof_here < top, "the chimney does not come out of the roof"
    kit.add(HOUSE, mk.box(side, side, top - bottom, 0.02), place((x, y, (top + bottom) * 0.5)), MAT, STONE, smooth=False)
    kit.add(HOUSE, mk.box(side + 0.10, side + 0.10, 0.08, 0.02), place((x, y, top + 0.04)), MAT, (0.30, 0.29, 0.29), smooth=False)
    kit.add(HOUSE, mk.box(side + 0.04, side + 0.04, 0.06, 0.03), place((x, y, top + 0.10)), MAT, SNOW, smooth=False)
    rec.chimneys.append((x, y, top + 0.2))


def _window_outside(kit: Kit) -> None:
    """Frame, sill with snow and two open shutters round the east window (seen from the yard)."""
    win = L.WINDOW
    y0, y1 = win["center_y"] - win["width"] * 0.5, win["center_y"] + win["width"] * 0.5
    z0, z1 = win["sill_z"], win["top_z"]
    x = OX + LOG_OUT + 0.01
    trim = (0.30, 0.22, 0.15)
    for yy in (y0 - 0.06, y1 + 0.06):
        kit.add(HOUSE, mk.box(0.06, 0.12, z1 - z0 + 0.24, 0.006), place((x, yy, (z0 + z1) * 0.5)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(0.07, y1 - y0 + 0.36, 0.12, 0.008), place((x, win["center_y"], z1 + 0.10)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(0.14, y1 - y0 + 0.30, 0.06, 0.008), place((x + 0.03, win["center_y"], z0 - 0.05)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(0.12, y1 - y0 + 0.26, 0.05, 0.02), place((x + 0.04, win["center_y"], z0 - 0.005)), MAT, SNOW, smooth=False)
    # Shutters folded back against the wall, either side.
    leaf = (z1 - z0) + 0.1
    for side, yy in ((-1.0, y0 - 0.12 - (y1 - y0) * 0.25), (1.0, y1 + 0.12 + (y1 - y0) * 0.25)):
        width = (y1 - y0) * 0.5
        for i in range(4):
            kit.add(HOUSE, mk.box(0.03, width / 4.0 - 0.006, leaf, 0.004), place((x + 0.015, yy - width * 0.5 + width * (i + 0.5) / 4.0, (z0 + z1) * 0.5)),
                    MAT, SHUTTER, smooth=False)
        kit.add(HOUSE, mk.box(0.035, width, 0.06, 0.004), place((x + 0.04, yy, z0 + leaf * 0.25)), MAT, SHUTTER, smooth=False)
        kit.add(HOUSE, mk.box(0.035, width, 0.06, 0.004), place((x + 0.04, yy, z1 - leaf * 0.25)), MAT, SHUTTER, smooth=False)
    _window_casing(kit, place((OX, win["center_y"], 0.0), rot_z_deg=-90.0), win["width"], z0, z1)
    # The room's light falls out of the window onto the snow.
    ex._light_pool(kit, OX + 1.5, win["center_y"], 2.4, ex.WINDOW_LIGHT, 0.32, 0.6, 0.0, WINDOW_ADD)


def _window_casing(kit: Kit, frame: Matrix, width: float, sill_z: float, top_z: float) -> None:
    """The frame round a window's opening in the log wall (`frame`: x along the wall, +y outwards, local y 0 = the
    wall's outer face). The logs are left out in whole courses, so the hole in them is taller and rougher than the
    window, and the room's walls are one-sided: without this the room showed under the sill and the snow between the
    two sills (the user, 2026-12-10). Four dark boards round the room's reveal boards, from just behind the room's
    wall to just inside the logs' outer side, lapping over the logs' cut ends, and the sill board carried out under
    the outer sill."""
    half = width * 0.5
    inner = -WALL + 0.02                         # behind the room's wall, whose quads face the room only
    outer = LOG_OUT - 0.005                      # just inside the logs' outer side
    depth, mid_y = outer - inner, (outer + inner) * 0.5
    lap = 0.30                                   # more than a course of logs (LOG_STEP), so no gap is left
    wood = (0.20, 0.14, 0.10)
    span_z = (top_z + 0.03 + lap) - (sill_z - 0.035 - lap)
    mid_z = ((top_z + 0.03 + lap) + (sill_z - 0.035 - lap)) * 0.5
    for sx in (-1.0, 1.0):                       # the jambs, outside the room's reveal boards
        kit.add(HOUSE, mk.box(0.12, depth, span_z, 0.0), frame @ place((sx * (half + 0.03 + 0.06), mid_y, mid_z)), MAT, wood, smooth=False)
    kit.add(HOUSE, mk.box(width + 0.30, depth, lap, 0.0), frame @ place((0.0, mid_y, sill_z - 0.035 - lap * 0.5)), MAT, wood, smooth=False)
    kit.add(HOUSE, mk.box(width + 0.30, depth, lap, 0.0), frame @ place((0.0, mid_y, top_z + 0.03 + lap * 0.5)), MAT, wood, smooth=False)
    # The sill board from the room's sill out under the snow-capped outer sill.
    kit.add(HOUSE, mk.box(width + 0.06, outer + 0.06, 0.035, 0.0), frame @ place((0.0, (outer + 0.06) * 0.5, sill_z - 0.0175)), MAT,
            (0.30, 0.22, 0.15), smooth=False)


def _front_window_outside(kit: Kit) -> None:
    """Frame and a sill with snow round the front window (south wall, right of the porch), and its light on the snow.
    No shutters: folded back, the left one would reach into the porch."""
    fw = L.FRONT_WINDOW
    cx = fw["center_x"]
    x0, x1 = cx - fw["width"] * 0.5, cx + fw["width"] * 0.5
    z0, z1 = fw["sill_z"], fw["top_z"]
    y = -(OY + LOG_OUT + 0.01)
    trim = (0.30, 0.22, 0.15)
    for xx in (x0 - 0.06, x1 + 0.06):
        kit.add(HOUSE, mk.box(0.12, 0.06, z1 - z0 + 0.24, 0.006), place((xx, y, (z0 + z1) * 0.5)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(x1 - x0 + 0.36, 0.07, 0.12, 0.008), place((cx, y, z1 + 0.10)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(x1 - x0 + 0.30, 0.14, 0.06, 0.008), place((cx, y - 0.03, z0 - 0.05)), MAT, trim, smooth=False)
    kit.add(HOUSE, mk.box(x1 - x0 + 0.26, 0.12, 0.05, 0.02), place((cx, y - 0.04, z0 - 0.005)), MAT, SNOW, smooth=False)
    _window_casing(kit, place((cx, -OY, 0.0), rot_z_deg=180.0), fw["width"], z0, z1)
    # The room's light falls out onto the snow in front, the long way out from the wall.
    ex._light_pool(kit, cx, -OY - 1.7, 2.7, ex.WINDOW_LIGHT, 0.50, 0.78, math.pi * 0.5, WINDOW_ADD)


def _porch_outside(kit: Kit, rec: Record) -> None:
    """The open porch from outside: the boards round the deck's edge, the step down to the snow with its ramp for
    the feet, the railings' colliders, the roof from above and a lantern under its beam (the floor, the posts and the
    railing itself: `room_engine.builders.build_porch`)."""
    y0, y1 = -OY, PORCH_Y1
    ground = L.EXTERIOR["ground_z"]
    depth = abs(y1 - y0)
    skirt_top, skirt_bottom = -0.006, ground - 0.12
    skirt = (skirt_top - skirt_bottom, (skirt_top + skirt_bottom) * 0.5)
    for x, sign in ((PORCH_X0, 1.0), (PORCH_X1, -1.0)):
        # The railing's collider (the room's own is a mesh of thin boards), down to the snow beside the deck.
        rec.box((x + sign * 0.05, (y0 + y1) * 0.5, (1.0 + ground - 0.1) * 0.5), (0.10, depth, 1.0 - ground + 0.1))
        # Boards close the space under the deck; a fascia board closes the roof's side.
        kit.add(HOUSE, mk.box(0.035, depth, skirt[0], 0.004), place((x + sign * 0.018, (y0 + y1) * 0.5, skirt[1])), MAT, LOG_DARK, smooth=False)
        kit.add(HOUSE, mk.box(0.04, depth + 0.06, 0.20, 0.004), place((x + sign * 0.02, (y0 + y1) * 0.5 - 0.03, PORCH_H + 0.07)), MAT, LOG_DARK,
                smooth=False)
    kit.add(HOUSE, mk.box(PORCH_X1 - PORCH_X0, 0.035, skirt[0], 0.004), place(((PORCH_X0 + PORCH_X1) * 0.5, y1 + 0.018, skirt[1])), MAT, LOG_DARK,
            smooth=False)
    # The steps between the corner posts: each tread a board on a closed block, snow left lying at its ends.
    treads, run = L.DOOR["step_treads"], L.DOOR["step_run"]
    rise = -ground / (treads + 1)
    sx0, sx1 = PORCH_X0 + 0.12, PORCH_X1 - 0.12
    for k in range(1, treads + 1):
        top = -k * rise
        ym = y1 - (k - 0.5) * run
        kit.add(HOUSE, mk.box(sx1 - sx0, run + 0.02, 0.045, 0.006), place(((sx0 + sx1) * 0.5, ym, top - 0.0225)), MAT, ex.BOARDS, smooth=False)
        block = (top - 0.045) - (ground - 0.10)
        kit.add(HOUSE, mk.box(sx1 - sx0 - 0.08, run - 0.03, block, 0.004), place(((sx0 + sx1) * 0.5, ym + 0.005, ground - 0.10 + block * 0.5)), MAT,
                LOG_DARK, smooth=False)
        for side in (-1.0, 1.0):
            kit.add(HOUSE, mk.box((sx1 - sx0) * 0.20, run - 0.03, 0.035, 0.012), place(((sx0 + sx1) * 0.5 + side * (sx1 - sx0) * 0.39, ym, top + 0.012)),
                    MAT, SNOW, smooth=False)
    # The player has no step-up: a ramp from the deck's edge to the snow carries every pair of feet over the steps.
    reach = (treads + 1) * run
    rec.wedge([(x, y, z) for x in (PORCH_X0, PORCH_X1) for y, z in ((y1 + 0.04, 0.0), (y1 - reach - 0.06, ground - 0.012), (y1 + 0.04, ground - 0.12))])
    # Solid deck under the porch (up to the doorway): the title screen does not build the room's collision,
    # so without this the arrival's raycast drops through the porch floor to the snow underneath.
    deck_y0, deck_y1 = -L.HALF_Y, y1 + 0.04
    deck_h = 0.0 - (ground - 0.04)
    rec.box(((PORCH_X0 + PORCH_X1) * 0.5, (deck_y0 + deck_y1) * 0.5, -deck_h * 0.5),
            (PORCH_X1 - PORCH_X0, deck_y0 - deck_y1, deck_h))
    # The wall's outer face inside the porch, beside and above the doorway (the room build leaves it open: the
    # porch was only ever seen from inside). Upright boards; colliders through the wall's thickness.
    door = L.DOOR
    lining = door["width"] * 0.5 + 0.03
    cx = door["center_x"]
    face_y = -OY - 0.02
    for a, b in ((PORCH_X0, cx - lining), (cx + lining, PORCH_X1)):
        count = max(int(round((b - a) / 0.14)), 1)
        for i in range(count):
            bx = a + (b - a) * (i + 0.5) / count
            kit.add(HOUSE, mk.box((b - a) / count - 0.004, 0.04, PORCH_H, 0.003), place((bx, face_y, PORCH_H * 0.5)), MAT,
                    LOG if i % 2 else LOG_DARK, smooth=False)
        rec.box(((a + b) * 0.5, -OY + 0.06, PORCH_H * 0.5), (b - a, 0.24, PORCH_H))
    top = door["height"] + 0.03
    kit.add(HOUSE, mk.box(2.0 * lining, 0.04, PORCH_H - top, 0.003), place((cx, face_y, (top + PORCH_H) * 0.5)), MAT, LOG_DARK, smooth=False)
    # Solid dark-wood backing behind the porch boards and cut log ends so no seam or corner gap shows into the room.
    back_in, back_out = -L.HALF_Y - 0.02, -OY + 0.08
    back_depth, back_y = back_in - back_out, (back_in + back_out) * 0.5
    back_z0, back_z1 = ground - 0.05, PORCH_H + 0.18
    back_wood = (0.20, 0.14, 0.10)
    for bx0, bx1, bz0 in ((PORCH_X0 - 0.18, cx - lining + 0.01, back_z0),
                          (cx + lining - 0.01, PORCH_X1 + 0.18, back_z0),
                          (cx - lining, cx + lining, door["height"] + 0.02)):
        kit.add(HOUSE, mk.box(bx1 - bx0, back_depth, back_z1 - bz0, 0.0),
                place(((bx0 + bx1) * 0.5, back_y, (bz0 + back_z1) * 0.5)), MAT, back_wood, smooth=False)
    mid = ((PORCH_X0 + PORCH_X1) * 0.5, (y0 + y1) * 0.5)
    # The roof falls towards the open front (+6 degrees about X lifts the wall's side).
    kit.add(HOUSE, mk.box(PORCH_X1 - PORCH_X0 + 0.30, abs(y1 - y0) + 0.30, 0.08, 0.01), place((mid[0], mid[1] - 0.10, PORCH_H + 0.14),
            rot_x_deg=6.0), MAT, ROOF, smooth=False)
    kit.add(HOUSE, mk.box(PORCH_X1 - PORCH_X0 + 0.22, abs(y1 - y0) + 0.18, 0.18, 0.07), place((mid[0], mid[1] - 0.10, PORCH_H + 0.27),
            rot_x_deg=6.0), MAT, SNOW, smooth=False)
    # The lantern on the porch's front beam, right of the doorway.
    lx, ly, lz = PORCH_X1 - 0.22, y1 + 0.10, PORCH_H - 0.42
    iron = (0.06, 0.06, 0.07)
    kit.add(HOUSE, mk.box(0.03, 0.03, 0.30, 0.003), place((lx, ly, lz + 0.30)), MAT, iron, smooth=False)
    kit.add(HOUSE, mk.cylinder(0.075, 0.035, 6, radius_top=0.03), place((lx, ly, lz + 0.14)), MAT, iron, smooth=False)
    kit.add(PORCH_GLOW, mk.cylinder(0.055, 0.16, 6, radius_top=0.07), place((lx, ly, lz + 0.03)), MAT_GLOW, LANTERN, smooth=False)
    ex._light_pool(kit, lx, ly - 1.1, 2.6, LANTERN, 0.30, 0.9, 0.0, PORCH_ADD)
    rec.lamps.append({"id": "porch", "position": (lx, ly, lz + 0.03), "color": LANTERN, "energy": 1.6, "range": 6.5, "lights_world": True})


def _woodpile(kit: Kit, rng: random.Random, rec: Record) -> None:
    """Believable rustic firewood stack against the west wall under the eave: timber floor skids, braced end-stakes,
    gravity-packed varied logs with bark sides & pale cut ends, and organic snow drifts conforming to the top logs."""
    x = -OX - LOG_OUT - 0.36
    y0, y1 = -1.30, 1.65
    ground = L.EXTERIOR["ground_z"]
    pile_rng = random.Random(7331)
    # Two weathered wooden floor skids lifting the firewood stack cleanly out of the snow.
    skid_h = 0.065
    for sx in (x - 0.18, x + 0.18):
        kit.add(HOUSE, mk.box(0.08, y1 - y0 + 0.24, skid_h, 0.008), place((sx, (y0 + y1) * 0.5, ground + skid_h * 0.5)), MAT, LOG_DARK, smooth=False)
    # Braced vertical timber end-stakes at both ends of the stack so the logs look physically held in place.
    stake_h = 1.24
    for end_y, lean_y in ((y0 - 0.06, -1.8), (y1 + 0.06, 1.5)):
        for sx in (x - 0.20, x + 0.20):
            kit.add(HOUSE, mk.box(0.075, 0.075, stake_h, 0.008),
                    place((sx, end_y, ground + stake_h * 0.5 - 0.04), rot_x_deg=lean_y), MAT, LOG_DARK, smooth=False)
            # Small soft snow cap on top of each exposed stake.
            cap = ex._icosphere(1.0, 1)
            bmesh.ops.scale(cap, vec=Vector((0.055, 0.055, 0.028)), verts=cap.verts)
            kit.add(HOUSE, cap, place((sx, end_y, ground + stake_h - 0.025)), MAT, SNOW, smooth=False)
        for bar_z in (0.38, 0.92):
            kit.add(HOUSE, mk.box(0.46, 0.045, 0.07, 0.006), place((x, end_y, ground + bar_z)), MAT, ex.BOARDS_DARK, smooth=False)

    # Gravity-packed varied firewood logs (higher toward the north end, naturally dipped where wood was taken near south).
    z_base = ground + skid_h
    def _cap_z(ly: float) -> float:
        t = (ly - y0) / max(y1 - y0, 1e-4)
        # Organic uneven crown profile: slightly lower near the front/south end (used for stove), fuller mid/north.
        return z_base + 0.88 + 0.24 * math.sin(t * math.pi * 0.85 + 0.2) + 0.05 * math.sin(t * 7.5)

    logs = ex._pack_firewood_rank(pile_rng, y0 + 0.02, y1 - 0.02, z_base, _cap_z, eps=0.004)
    bark_cols = ((0.29, 0.20, 0.13), (0.23, 0.16, 0.11), (0.35, 0.24, 0.16), (0.31, 0.23, 0.16))
    cut_cols = ((0.70, 0.54, 0.35), (0.62, 0.47, 0.30), (0.76, 0.60, 0.40))
    split_cols = ((0.64, 0.48, 0.31), (0.58, 0.43, 0.27))
    for ly, lz, r in logs:
        length = pile_rng.uniform(0.54, 0.66)
        lx = x + pile_rng.uniform(-0.045, 0.035)
        segs = 7 if pile_rng.random() < 0.55 else 8
        spin = Matrix.Rotation(pile_rng.uniform(0.0, math.tau), 4, "Z")
        xform = place((lx, ly, lz), rot_y_deg=90.0) @ spin
        # Mix mostly bark-wrapped round logs with occasional split pale-faced pieces for realistic hand-split texture.
        body_col = pile_rng.choice(split_cols) if pile_rng.random() < 0.24 else pile_rng.choice(bark_cols)
        kit.add(HOUSE, mk.cylinder(r, length, segs), xform, MAT, body_col, smooth=False)
        cut_col = pile_rng.choice(cut_cols)
        for end_sign in (-1.0, 1.0):
            kit.add(HOUSE, mk.cylinder(r * 0.85, 0.010, segs), xform @ place((0.0, 0.0, end_sign * (length * 0.5 + 0.002))), MAT, cut_col, smooth=False)

    # Organic windblown snow pillows resting directly on the exposed top logs (no floating rectangular box!),
    # thicker on the exposed outer (-X) half away from the cabin's sheltering eave and nestling between log crowns.
    top_logs: List[Tuple[float, float, float]] = []
    for i, (ly, lz, r) in enumerate(logs):
        covered = False
        for j, (oy, oz, orad) in enumerate(logs):
            if i != j and oz > lz + 0.02 and abs(oy - ly) < (r + orad) * 0.85:
                covered = True
                break
        if not covered:
            top_logs.append((ly, lz, r))
    top_logs.sort(key=lambda item: item[0])
    # Per-log snow caps nestled directly on top of each exposed crown log.
    for idx, (ly, lz, r) in enumerate(top_logs):
        snow_thick = pile_rng.uniform(0.045, 0.075)
        # Outer half (exposed beyond eave drip line) collects deeper snow than inner wall-sheltered half.
        outer_x = x - 0.07 + pile_rng.uniform(-0.04, 0.03)
        pillow = ex._icosphere(1.0, 1)
        bmesh.ops.scale(pillow, vec=Vector((pile_rng.uniform(0.24, 0.32), r * pile_rng.uniform(1.15, 1.45), snow_thick)), verts=pillow.verts)
        kit.add(HOUSE, pillow, place((outer_x, ly, lz + r * 0.72), rot_z_deg=pile_rng.uniform(-8.0, 8.0), rot_y_deg=pile_rng.uniform(-5.0, 4.0)),
                MAT, SNOW, smooth=False)
        # Bridge snow saddle into the crevice between adjacent crown logs so the drift flows organically.
        if idx + 1 < len(top_logs):
            ny, nz, nr = top_logs[idx + 1]
            if ny - ly < 0.34:
                mid_y = (ly + ny) * 0.5
                mid_z = min(lz + r, nz + nr) - 0.015
                bridge = ex._icosphere(1.0, 1)
                bmesh.ops.scale(bridge, vec=Vector((0.26, (ny - ly) * 0.62, 0.055)), verts=bridge.verts)
                kit.add(HOUSE, bridge, place((x - 0.06, mid_y, mid_z)), MAT, SNOW, smooth=False)
    # Soft drifted snow bank banked lightly against the bottom outer skid & ground.
    for sy in (y0 + 0.35, (y0 + y1) * 0.5, y1 - 0.35):
        bank = ex._icosphere(1.0, 1)
        bmesh.ops.scale(bank, vec=Vector((0.22, 0.55, 0.11)), verts=bank.verts)
        kit.add(HOUSE, bank, place((x - 0.34, sy, ground + 0.03)), MAT, SNOW, smooth=False)

    rec.box((x, (y0 + y1) * 0.5, ground + 0.62), (0.82, y1 - y0 + 0.34, 1.32))


def _snow_against_walls(kit: Kit, rng: random.Random) -> None:
    """Snow piled against the foot of the walls, on the ground under the plinth; every third drift is left out, so the
    plinth's stones show between them (the random numbers are drawn all the same)."""
    for wall in ("north", "east", "west", "south"):
        horizontal = wall in ("north", "south")
        sign = -1.0 if wall in ("south", "west") else 1.0
        length = 2.0 * (OX if horizontal else OY) + 0.5
        steps = int(length / 0.9)
        for i in range(steps):
            a = -length * 0.5 + length * (i + 0.5) / steps
            if wall == "south" and PORCH_X0 - 0.2 < a < PORCH_X1 + 0.2:
                continue
            # The inner edge stays inside the logs (they fill the wall's outer 0.25 m): the drift must not show indoors.
            out = (OY if horizontal else OX) + 0.30
            px, py = (a, sign * out) if horizontal else (sign * out, a)
            scale = Vector((rng.uniform(0.45, 0.7), rng.uniform(0.28, 0.35), rng.uniform(0.16, 0.26) * 0.8))
            if i % 3 == 1:
                continue
            bm = ex._icosphere(1.0, 1)
            bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
            kit.add(HOUSE, bm, place((px, py, L.EXTERIOR["ground_z"] - 0.01), rot_z_deg=0.0 if horizontal else 90.0), MAT, SNOW, smooth=False)


def _plinth(kit: Kit) -> None:
    """The stone plinth the house stands on, from under the snow up to the floor's level, and a squared sill beam on
    it under the first log of the south and north walls (their logs start half a step higher than the others).
    Built last, with random numbers of its own."""
    rng = random.Random(5521)
    ground = L.EXTERIOR["ground_z"]
    out = LOG_OUT + 0.035                       # the stones stand proud of the logs
    thick = 0.16
    z0, z1 = ground - 0.20, 0.0
    for wall in ("south", "north", "east", "west"):
        horizontal = wall in ("south", "north")
        sign = -1.0 if wall in ("south", "west") else 1.0
        half = (OX + out) if horizontal else (OY + out - thick)          # the east and west rows end at the other two
        face = (OY if horizontal else OX) + out - thick * 0.5
        runs = [(-half, PORCH_X0 + 0.03), (PORCH_X1 - 0.03, half)] if wall == "south" else [(-half, half)]
        for start, end in runs:
            a = start
            while a < end - 0.01:
                length = min(rng.uniform(0.42, 0.85), end - a)
                if end - (a + length) < 0.25:
                    length = end - a
                mid = a + length * 0.5
                tone = rng.uniform(0.84, 1.12)
                color = (ex.STONE[0] * tone, ex.STONE[1] * tone, ex.STONE[2] * tone * 1.03)
                size = (length - 0.012, thick, z1 - z0) if horizontal else (thick, length - 0.012, z1 - z0)
                at = (mid, sign * face, (z0 + z1) * 0.5) if horizontal else (sign * face, mid, (z0 + z1) * 0.5)
                kit.add(HOUSE, mk.box(size[0], size[1], size[2], 0.012), place(at), MAT, color, smooth=False)
                a += length
    sill_h, sill_t = 0.105, 0.20
    for sign, runs in ((-1.0, [(-OX - 0.10, PORCH_X0), (PORCH_X1, OX + 0.10)]), (1.0, [(-OX - 0.10, OX + 0.10)])):
        for a, b in runs:
            kit.add(HOUSE, mk.box(b - a, sill_t, sill_h, 0.006), place(((a + b) * 0.5, sign * (OY + LOG_OUT - 0.005 - sill_t * 0.5), sill_h * 0.5)), MAT,
                    LOG_DARK, smooth=False)


def build_house(kit: Kit, rng: random.Random, rec: Record) -> None:
    win = L.WINDOW
    door_gap = (PORCH_X0 + 0.02, PORCH_X1 - 0.02, -1.0, PORCH_H + 0.12)
    window_gap = (win["center_y"] - win["width"] * 0.5 - 0.07, win["center_y"] + win["width"] * 0.5 + 0.07, win["sill_z"] - 0.04,
                  win["top_z"] + 0.06)
    fw = L.FRONT_WINDOW
    front_gap = (fw["center_x"] - fw["width"] * 0.5 - 0.07, fw["center_x"] + fw["width"] * 0.5 + 0.07, fw["sill_z"] - 0.04, fw["top_z"] + 0.06)
    # The front window came after the rest of the arena. The south wall's logs take random numbers of their own, and the
    # shared ones are drawn as the wall drew them before (two a log), so everything built after it stays as it was.
    _wall_logs(kit, random.Random(2742), "south", [door_gap, front_gap])
    for _ in range(2 * len(_log_pieces("south", [door_gap]))):
        rng.random()
    _wall_logs(kit, rng, "north", [])
    _wall_logs(kit, rng, "east", [window_gap])
    _wall_logs(kit, rng, "west", [])
    _gable(kit, rng, 1.0)
    _gable(kit, rng, -1.0)
    _roof(kit, rng)
    _chimney(kit, rec)
    _window_outside(kit)
    _front_window_outside(kit)
    _porch_outside(kit, rec)
    _woodpile(kit, rng, rec)
    _snow_against_walls(kit, rng)
    _plinth(kit)
    # Colliders of the walls from outside (the room's walls are one-sided quads facing in); the porch stays open.
    # Each reaches from inside the logs to 0.08 m outside them, and from under the snow up.
    t, top = 0.36, 3.2
    bottom = L.EXTERIOR["ground_z"] - 0.3
    h, zc = top - bottom, (top + bottom) * 0.5
    mid = LOG_OUT + 0.08 - t * 0.5              # the collider's middle from the wall's outer face
    rec.box((0.0, OY + mid, zc), (2.0 * OX + 0.5, t, h))
    rec.box((OX + mid, 0.0, zc), (t, 2.0 * OY + 0.5, h))
    rec.box((-OX - mid, 0.0, zc), (t, 2.0 * OY + 0.5, h))
    for a, b in ((-OX - 0.25, PORCH_X0 - 0.06), (PORCH_X1 + 0.06, OX + 0.25)):
        rec.box(((a + b) * 0.5, -OY - mid, zc), (b - a, t, h))
    # The moon's shadow of the house on the snow.
    ex._shadow_of(kit, ex._box_points(0.0, 0.0, 0.0, 2.0 * OX + 0.3, 2.0 * OY + 0.3, EAVE_Z) +
                  [(sx * (OX + EAVE_OVER), sy * (OY + GABLE_OVER), EAVE_Z - 0.3) for sx in (-1, 1) for sy in (-1, 1)] +
                  [(0.0, sy * (OY + GABLE_OVER), _ridge_z()) for sy in (-1, 1)])


# ----------------------------------------------------------------------------------------------
# Cars
# ----------------------------------------------------------------------------------------------

CAR_KINDS: Dict[str, Dict[str, float]] = {
    "hatch": {"length": 3.95, "width": 1.74, "body": 0.62, "cabin": 0.62, "hood": 0.95, "trunk": 0.30},
    "estate": {"length": 4.55, "width": 1.80, "body": 0.64, "cabin": 0.62, "hood": 1.05, "trunk": 0.25},
    "van": {"length": 5.05, "width": 1.98, "body": 0.95, "cabin": 1.05, "hood": 0.70, "trunk": 0.05},
}


def build_car(kit: Kit, rec: Record, x: float, y: float, heading_deg: float, kind: str, color: Color, roll_deg: float = 0.0,
              pitch_deg: float = 0.0, door_open: float = 0.0, snow: float = 1.0, police: bool = False, lift: float = 0.0,
              glow_lights: bool = False, group: str = PROPS, glow_group: str = GLOW, beacon_groups: Tuple[str, ...] = (),
              door_group: str = "", ground: Optional[float] = None) -> None:
    """A car along its local +Y (the nose), its middle on the ground at (x, y). `roll_deg` 90 lays it on its side.
    `group`, `glow_group`: where its body and its lit lamps go; `beacon_groups`: a group for each beacon lens (left,
    right); `door_group`: the driver's door, shut, as a group of its own; `ground`: the ground's height (else the
    exterior's at (x, y))."""
    spec = CAR_KINDS[kind]
    length, width = spec["length"], spec["width"]
    wheel_r = 0.33 if kind != "van" else 0.36
    clearance = 0.16
    body_z0 = clearance + 0.06
    body_h = spec["body"]
    cabin_h = spec["cabin"]
    z = (ex.ground_height(x, y) if ground is None else ground) + lift
    full_h = body_z0 + body_h + cabin_h + 0.05
    side_lift = width * 0.5 if abs(roll_deg) > 45.0 else 0.0
    frame = place((x, y, z + side_lift), rot_z_deg=heading_deg, rot_y_deg=roll_deg, rot_x_deg=pitch_deg)
    if side_lift:
        # On its side the car's height lies along the ground: centre it on (x, y).
        frame = frame @ Matrix.Translation((0.0, 0.0, -full_h * 0.5))
    # Body: the lower box, bumpers, the wheels.
    kit.add(group, mk.box(width, length, body_h, 0.09), frame @ place((0.0, 0.0, body_z0 + body_h * 0.5)), MAT, color, smooth=False)
    for sy in (-1.0, 1.0):
        kit.add(group, mk.box(width + 0.04, 0.14, 0.20, 0.05), frame @ place((0.0, sy * (length * 0.5 + 0.02), body_z0 + 0.14)), MAT,
                (0.06, 0.06, 0.07), smooth=False)
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            wy = sy * (length * 0.5 - 0.78 - (0.05 if kind == "van" else 0.0))
            wheel = frame @ place((sx * (width * 0.5 - 0.10), wy, wheel_r), rot_y_deg=90.0)
            kit.add(group, mk.cylinder(wheel_r, 0.22, 12, bevel=0.03), wheel, MAT, TYRE, smooth=False)
            kit.add(group, mk.cylinder(wheel_r * 0.55, 0.23, 10), wheel, MAT, CHROME, smooth=False)
    # The cabin: dark glass with the roof and the pillars in the body's colour.
    top = body_z0 + body_h
    hood, trunk = spec["hood"], spec["trunk"]
    front = length * 0.5 - hood
    back = -length * 0.5 + trunk
    lean = 0.48 if kind != "van" else 0.22
    profile = [(back, 0.0), (front, 0.0), (front - lean, cabin_h), (back + lean * 0.55, cabin_h)]
    glass = mk.prism(profile, width * 0.88)
    kit.add(group, glass, frame @ place((0.0, 0.0, top - 0.01), rot_z_deg=0.0), MAT, GLASS, smooth=False)
    roof_len = (front - lean) - (back + lean * 0.55)
    roof_mid = ((front - lean) + (back + lean * 0.55)) * 0.5
    kit.add(group, mk.box(width * 0.9, roof_len + 0.06, 0.05, 0.02), frame @ place((0.0, roof_mid, top + cabin_h)), MAT, color, smooth=False)
    for sx in (-1.0, 1.0):
        px = sx * width * 0.445
        for ya, yb in ((front, front - lean), (back, back + lean * 0.55)):
            a = Vector((px, ya, top))
            b = Vector((px, yb, top + cabin_h))
            kit.add(group, mk.tube([a[:], b[:]], 0.035, 4), frame, MAT, color, smooth=False)
        kit.add(group, mk.box(0.03, 0.08, cabin_h, 0.005), frame @ place((px, roof_mid + 0.15, top + cabin_h * 0.5)), MAT, color, smooth=False)
    # Lights.
    for sx in (-1.0, 1.0):
        lamp = frame @ place((sx * (width * 0.5 - 0.24), length * 0.5 + 0.005, body_z0 + body_h - 0.16))
        kit.add(glow_group if glow_lights else group, mk.box(0.30, 0.04, 0.12, 0.01), lamp, MAT_GLOW if glow_lights else MAT,
                (1.0, 0.92, 0.70) if glow_lights else (0.62, 0.62, 0.58), smooth=False)
        tail = frame @ place((sx * (width * 0.5 - 0.18), -length * 0.5 - 0.005, body_z0 + body_h - 0.16))
        kit.add(group, mk.box(0.22, 0.04, 0.14, 0.01), tail, MAT, (0.45, 0.04, 0.04), smooth=False)
    if police:
        for sx in (-1.0, 1.0):
            kit.add(group, mk.box(0.012, length - 0.6, 0.12, 0.002), frame @ place((sx * (width * 0.5 + 0.004), 0.0, body_z0 + body_h * 0.5)),
                    MAT, (0.08, 0.22, 0.62), smooth=False)
            kit.add(group, mk.box(0.012, length - 0.6, 0.05, 0.002), frame @ place((sx * (width * 0.5 + 0.005), 0.0, body_z0 + body_h * 0.5 - 0.10)),
                    MAT, (0.85, 0.75, 0.10), smooth=False)
        bar = frame @ place((0.0, roof_mid, top + cabin_h + 0.08))
        kit.add(group, mk.box(1.10, 0.24, 0.10, 0.03), bar, MAT, (0.12, 0.12, 0.14), smooth=False)
        for index, (sx, tint) in enumerate(((-1.0, (0.10, 0.20, 0.90)), (1.0, (0.10, 0.20, 0.90)))):
            lens_group = beacon_groups[index] if len(beacon_groups) > index else group
            kit.add(lens_group, mk.box(0.46, 0.22, 0.09, 0.03), bar @ place((sx * 0.27, 0.0, 0.03)), MAT, tint, smooth=False)
    if door_open > 0.0 or door_group:
        # The driver's door (left) swung open about its front edge.
        hinge = Vector((-width * 0.5, front - 0.05, 0.0))
        door_len = 1.05
        door = (frame @ Matrix.Translation(hinge) @ Matrix.Rotation(math.radians(-62.0 * door_open), 4, "Z")
                @ Matrix.Translation((0.0, -door_len * 0.5, 0.0)))
        kit.add(door_group or group, mk.box(0.07, door_len, body_h - 0.05, 0.03), door @ place((-0.03, 0.0, body_z0 + body_h * 0.5)), MAT, color, smooth=False)
        kit.add(door_group or group, mk.box(0.03, door_len - 0.15, cabin_h * 0.8, 0.01), door @ place((-0.03, -0.05, top + cabin_h * 0.4)), MAT, GLASS, smooth=False)
    if snow > 0.0:
        kit.add(group, mk.box(width * 0.84, roof_len - 0.05, 0.12 * snow, 0.05), frame @ place((0.0, roof_mid, top + cabin_h + 0.06 * snow)),
                MAT, SNOW, smooth=False)
        kit.add(group, mk.box(width * 0.90, hood - 0.25, 0.09 * snow, 0.04), frame @ place((0.0, length * 0.5 - hood * 0.5 - 0.05, top + 0.04)),
                MAT, SNOW, smooth=False)
        if trunk > 0.2:
            kit.add(group, mk.box(width * 0.86, trunk - 0.05, 0.08 * snow, 0.03), frame @ place((0.0, -length * 0.5 + trunk * 0.5 + 0.03, top + 0.04)),
                    MAT, SNOW, smooth=False)
    # Collider: the car's box (lying on its side: as wide as it is tall).
    centre = frame @ Vector((0.0, 0.0, full_h * 0.5))
    if rec is None:
        return          # a car built alone (the police car that drives): the game gives it its collider
    if side_lift:
        rec.box((centre.x, centre.y, z + width * 0.5), (full_h, length, width), heading_deg)
    else:
        rec.box((centre.x, centre.y, z + full_h * 0.5), (width + 0.1, length + 0.1, full_h), heading_deg)
    shadow_pts = [frame @ Vector(p) for p in ex._box_points(0.0, 0.0, 0.0, width, length, full_h)]
    ex._shadow_of(kit, [p[:] for p in shadow_pts])


# ----------------------------------------------------------------------------------------------
# Plants, drifts, the blockade
# ----------------------------------------------------------------------------------------------

def bush(kit: Kit, rng: random.Random, rec: Record, x: float, y: float, radius: float, collide: bool = True) -> None:
    """A snowy shrub: a few squashed balls of dark green with snow caps."""
    z = ex.ground_height(x, y)
    for _ in range(rng.randint(2, 4)):
        r = radius * rng.uniform(0.55, 0.9)
        ox, oy = rng.uniform(-0.4, 0.4) * radius, rng.uniform(-0.4, 0.4) * radius
        bm = ex._icosphere(1.0, 1)
        bmesh.ops.scale(bm, vec=Vector((r, r * rng.uniform(0.8, 1.2), r * rng.uniform(0.6, 0.85))), verts=bm.verts)
        kit.add(PROPS, bm, place((x + ox, y + oy, z + r * 0.45), rot_z_deg=rng.uniform(0.0, 180.0)), MAT, BUSH if rng.random() < 0.6 else BUSH_DARK,
                smooth=False)
        cap = ex._icosphere(1.0, 1)
        bmesh.ops.scale(cap, vec=Vector((r * 0.78, r * 0.72, r * 0.32)), verts=cap.verts)
        kit.add(PROPS, cap, place((x + ox, y + oy, z + r * 0.45 + r * 0.42), rot_z_deg=rng.uniform(0.0, 180.0)), MAT, SNOW, smooth=False)
    ex._shadow_of(kit, ex._sphere_points(x, y, z + radius * 0.4, radius))
    if collide:
        rec.cylinder(x, y, radius * 0.85, radius * 1.3)


def police_car_points(kind: str = "estate") -> Dict[str, Any]:
    """Where the game finds things on a police car built at the origin (Godot terms, the nose along -Z)."""
    spec = CAR_KINDS[kind]
    length, width = spec["length"], spec["width"]
    body_z0 = 0.16 + 0.06
    top = body_z0 + spec["body"]
    cabin_h = spec["cabin"]
    lean = 0.48 if kind != "van" else 0.22
    front = length * 0.5 - spec["hood"]
    back = -length * 0.5 + spec["trunk"]
    roof_mid = ((front - lean) + (back + lean * 0.55)) * 0.5
    g = L.to_godot
    return {
        "length": length, "width": width,
        "door_hinge": g((-width * 0.5, front - 0.05, 0.0)),
        "door_open_deg": 62.0,
        "driver_out": g((-width * 0.5 - 0.55, front - 0.75, 0.0)),
        "beacons": [g((-0.27, roof_mid, top + cabin_h + 0.13)), g((0.27, roof_mid, top + cabin_h + 0.13))],
        "headlights": [g((sx * (width * 0.5 - 0.24), length * 0.5 + 0.03, body_z0 + spec["body"] - 0.16)) for sx in (-1.0, 1.0)],
    }


def spruce(kit: Kit, rng: random.Random, rec: Record, x: float, y: float, height: float) -> None:
    ex._pine(kit, rng, x, y, height)
    rec.cylinder(x, y, max(0.35, height * 0.16), height)


def drift(kit: Kit, rng: random.Random, rec: Record, x: float, y: float, sx: float, sy: float, sz: float, turn: float) -> None:
    bm = ex._icosphere(1.0, 2)
    bmesh.ops.scale(bm, vec=Vector((sx, sy, sz)), verts=bm.verts)
    kit.add(PROPS, bm, place((x, y, ex.ground_height(x, y) - 0.08), rot_z_deg=turn), MAT, SNOW, smooth=False)
    rec.box((x, y, ex.ground_height(x, y) + sz * 0.4), (sx * 1.5, sy * 1.5, sz * 1.2), turn)


def fallen_tree(kit: Kit, rng: random.Random, rec: Record, a: Tuple[float, float], b: Tuple[float, float], radius: float) -> None:
    za, zb = ex.ground_height(*a) + radius * 0.9, ex.ground_height(*b) + radius * 0.9
    pa, pb = Vector((a[0], a[1], za)), Vector((b[0], b[1], zb))
    kit.add(PROPS, mk.tube([pa[:], pb[:]], radius, 8), IDENTITY, MAT, ex.BARK, smooth=False)
    kit.add(PROPS, mk.tube([(pa + Vector((0.0, 0.0, radius * 0.75)))[:], (pb + Vector((0.0, 0.0, radius * 0.75)))[:]], radius * 0.62, 6), IDENTITY,
            MAT, SNOW, smooth=False)
    direction = (pb - pa)
    length = direction.length
    direction.normalize()
    for i in range(7):
        t = rng.uniform(0.35, 0.95)
        base = pa + direction * length * t
        side = direction.cross(Vector((0.0, 0.0, 1.0))).normalized() * rng.choice((-1.0, 1.0))
        tip = base + (side * rng.uniform(0.5, 1.3) + Vector((0.0, 0.0, rng.uniform(0.2, 0.9))))
        kit.add(PROPS, mk.tube([base[:], tip[:]], radius * 0.22, 5), IDENTITY, MAT, ex.BARK, smooth=False)
    # A crown of needles at the top end, half sunk in the snow, white on top.
    crown = Matrix.Translation(pb + Vector((0.0, 0.0, 0.45))) @ direction.to_track_quat("Z", "Y").to_matrix().to_4x4()
    kit.add(PROPS, mk.lathe([(1.0, 0.0), (0.0, 2.6)], 7, cap_start=True), crown, MAT, ex.PINE, smooth=False)
    kit.add(PROPS, mk.lathe([(0.62, 0.0), (0.0, 1.7)], 7), crown @ Matrix.Translation((0.0, 0.42, 0.55)), MAT, SNOW, smooth=False)
    mid = (pa + pb) * 0.5
    yaw = math.degrees(math.atan2(pb.y - pa.y, pb.x - pa.x))
    rec.box((mid.x, mid.y, mid.z), (length, radius * 2.6, radius * 2.6), yaw)
    tip = pb + direction * 1.2
    rec.cylinder(tip.x, tip.y, 0.9, 1.4)
    ex._shadow_line(kit, pa[:], pb[:], radius * 2.0)


def sawhorse(kit: Kit, rec: Record, x: float, y: float, yaw: float, tipped: bool) -> None:
    """A police barrier: two A-frames and a red and white board, knocked over or standing."""
    z = ex.ground_height(x, y)
    frame = place((x, y, z + (0.14 if tipped else 0.0)), rot_z_deg=yaw, rot_x_deg=78.0 if tipped else 0.0)
    for sx in (-0.9, 0.9):
        for lean in (-14.0, 14.0):
            kit.add(PROPS, mk.box(0.05, 0.05, 1.0, 0.005), frame @ place((sx, 0.0, 0.48), rot_x_deg=lean), MAT, (0.55, 0.55, 0.55), smooth=False)
    for i in range(6):
        kit.add(PROPS, mk.box(0.33, 0.03, 0.20, 0.004), frame @ place((-0.825 + 0.33 * i, 0.0, 0.88)), MAT,
                (0.70, 0.08, 0.06) if i % 2 else (0.85, 0.85, 0.84), smooth=False)
    if not tipped:
        rec.box((x, y, z + 0.5), (2.0, 0.5, 1.0), yaw)


def lamp_post(kit: Kit, rec: Record, x: float, y: float, height: float, lit: bool, lamp_id: str) -> None:
    """A street lamp of the road home: as the room's lane lamp, with its light for the game."""
    z = ex.ground_height(x, y)
    iron = (0.06, 0.06, 0.07)
    kit.add(PROPS, mk.cylinder(0.09, 0.30, 8), place((x, y, z + 0.15)), MAT, iron, smooth=False)
    kit.add(PROPS, mk.tube([(x, y, z + 0.2), (x, y, z + height - 0.35)], 0.045, 7), IDENTITY, MAT, iron, smooth=False)
    kit.add(PROPS, mk.cylinder(0.13, 0.05, 8, radius_top=0.09), place((x, y, z + height - 0.33)), MAT, iron, smooth=False)
    if lit:
        kit.add(GLOW, mk.cylinder(0.12, 0.30, 6, radius_top=0.15), place((x, y, z + height - 0.15)), MAT_GLOW, ex.LAMP_LIGHT, smooth=False)
        ex._light_pool(kit, x, y, 4.2, ex.LAMP_LIGHT, 0.50)
    else:
        kit.add(PROPS, mk.cylinder(0.12, 0.30, 6, radius_top=0.15), place((x, y, z + height - 0.15)), MAT, (0.10, 0.10, 0.12), smooth=False)
    kit.add(PROPS, mk.cylinder(0.19, 0.10, 6, radius_top=0.02), place((x, y, z + height + 0.05)), MAT, iron, smooth=False)
    kit.add(PROPS, mk.cylinder(0.15, 0.05, 6, radius_top=0.02), place((x, y, z + height + 0.115)), MAT, SNOW, smooth=False)
    ex._shadow_line(kit, (x, y, z), (x, y, z + height), 0.09)
    rec.cylinder(x, y, 0.14, height)
    if lit:
        rec.lamps.append({"id": lamp_id, "position": (x, y, z + height - 0.15), "color": ex.LAMP_LIGHT, "energy": 2.2, "range": 9.0, "lights_world": False})


def build_road(kit: Kit, rng: random.Random, rec: Record) -> None:
    """The road from the lane up to the village: trodden snow with ruts, its lamp posts fading into the fog."""
    ys = [ROAD[0][1] - 1.5 * i for i in range(int((ROAD[0][1] - ROAD[-1][1]) / 1.5) + 1)]
    points = [(road_x(y), y) for y in ys]
    ex._strip(kit, PROPS, points, ROAD_WIDTH, 0.006, (SNOW[0] * 0.88, SNOW[1] * 0.88, SNOW[2] * 0.91))
    for side in (-1.0, 1.0):
        ex._strip(kit, PROPS, [(x + side * 0.72, y) for x, y in points], 0.34, 0.010, (SNOW[0] * 0.64, SNOW[1] * 0.66, SNOW[2] * 0.73))
    for index, (y, side) in enumerate(ROAD_LAMPS):
        x = road_x(y) + side * (ROAD_WIDTH * 0.5 + 0.5)
        lamp_post(kit, rec, x, y, LAMP_HEIGHT, True, "road_%d" % index)
    # Lamps along the lane, east and west of the gate (the room's lamp post stands by the gate).
    for index, x in enumerate((-12.0, 11.0)):
        lamp_post(kit, rec, x, L.EXTERIOR["lane_y"] + 2.6, 3.9, index == 0, "lane_%d" % index)
    rec.lamps.append({"id": "gate", "position": (L.EXTERIOR["lamp_post"][0], L.EXTERIOR["lamp_post"][1], L.EXTERIOR["lamp_post_height"] - 0.15),
                      "color": ex.LAMP_LIGHT, "energy": 2.2, "range": 9.0, "lights_world": False})
    rec.cylinder(L.EXTERIOR["lamp_post"][0], L.EXTERIOR["lamp_post"][1], 0.14, L.EXTERIOR["lamp_post_height"])


def build_blockade(kit: Kit, rng: random.Random, rec: Record) -> None:
    """The road home is shut by a car on its side and a van across the road, a fallen pine and police barriers.
    A slot of a metre between the two wrecks lets the dead through one by one; an invisible wall keeps the living
    from it (they can walk up to the wrecks and look over them)."""
    by = BLOCKADE_Y
    cx = road_x(by)
    west, east = funnel(by)
    slot = (cx + 0.55, cx + 1.75)                                   # x of the slot between the wrecks
    car_len, van_len = CAR_KINDS["estate"]["length"], CAR_KINDS["van"]["length"]
    build_car(kit, rec, slot[0] - car_len * 0.5, by - 0.3, 84.0, "estate", (0.50, 0.52, 0.55), roll_deg=90.0, snow=0.4)
    build_car(kit, rec, slot[1] + van_len * 0.5, by - 1.4, 97.0, "van", (0.62, 0.58, 0.48), pitch_deg=-3.0, snow=0.6)
    fallen_tree(kit, rng, rec, (west - 5.0, by + 2.4), (cx - 2.6, by + 1.2), 0.26)          # its crown clear of the slot
    sawhorse(kit, rec, cx - 1.6, by + 2.0, 12.0, True)
    sawhorse(kit, rec, slot[1] + 1.6, by + 1.9, -15.0, False)
    for dx, dy, sx, sy, sz, turn in ((west - cx + 0.6, -2.5, 2.0, 1.4, 0.9, 20.0), (east - cx - 0.4, -3.5, 1.8, 1.2, 0.8, -15.0),
                                     (2.6, -8.0, 2.4, 1.3, 0.7, 5.0)):
        drift(kit, rng, rec, cx + dx, by + dy, sx, sy, sz, turn)
    rec.wall((west, by + 1.0), (east, by + 1.0), who="party", height=3.0, thick=0.3)
    rec.points["blockade"] = (cx, by + 2.5)
    rec.points["blockade_slot"] = ((slot[0] + slot[1]) * 0.5, by - 0.3)


def build_lane_ends(kit: Kit, rng: random.Random, rec: Record) -> None:
    """The lane is shut both ways: a police car with its door open and a fallen tree to the west, a van in the
    ditch and a drift to the east. A parked car by the gate (the friends')."""
    ly = L.EXTERIOR["lane_y"]
    build_car(kit, rec, -15.2, ly + 0.4, 208.0, "estate", (0.80, 0.81, 0.82), door_open=1.0, snow=0.5, police=True)
    fallen_tree(kit, rng, rec, (-19.6, ly + 3.6), (-20.6, ly - 4.6), 0.30)
    drift(kit, rng, rec, -22.0, ly - 1.0, 2.2, 3.0, 1.0, 80.0)
    build_car(kit, rec, 15.6, ly - 1.1, -105.0, "van", (0.28, 0.33, 0.40), roll_deg=9.0, pitch_deg=-5.0, snow=0.7, lift=-0.12)
    drift(kit, rng, rec, 20.2, ly + 0.6, 2.4, 3.4, 1.1, 95.0)
    build_car(kit, rec, 3.6, ly + 1.9, -90.0, "hatch", (0.55, 0.10, 0.08), snow=1.0)
    rec.points["friends_car"] = (3.6, ly + 1.9)


def build_borders(kit: Kit, rng: random.Random, rec: Record) -> None:
    """Hedges, young spruces and snow round the play area; invisible walls behind them."""
    ly = L.EXTERIOR["lane_y"]
    # South of the lane: a hedge along the field, open where the road leaves.
    opening = funnel(BORDER_SOUTH)
    x = -BORDER_X + 0.6
    while x < BORDER_X - 0.6:
        if not (opening[0] - 0.8 < x < opening[1] + 0.8):
            bush(kit, rng, rec, x + rng.uniform(-0.3, 0.3), BORDER_SOUTH + 0.9 + rng.uniform(-0.3, 0.3), rng.uniform(0.75, 1.15))
        x += rng.uniform(1.1, 1.6)
    # The funnel's sides down to its end: bushes and spruces just inside its walls.
    y = BORDER_SOUTH - 0.6
    while y > FUNNEL_END + 0.8:
        if BLOCKADE_Y - 2.6 < y < BLOCKADE_Y + 1.6:            # the wrecks reach the walls there
            y -= 1.0
            continue
        for side, edge in zip((-1.0, 1.0), funnel(y)):
            px = edge - side * rng.uniform(0.5, 0.9)
            if rng.random() < 0.35:
                spruce(kit, rng, rec, px + side * 0.5, y, rng.uniform(2.6, 4.2))
            else:
                bush(kit, rng, rec, px, y, rng.uniform(0.8, 1.15))
        y -= rng.uniform(1.4, 2.0)
    # West and north: young spruces and bushes in front of the forest.
    for i in range(18):
        y = BORDER_NORTH - 1.5 - i * (BORDER_NORTH - ly + 2.0) / 17.0
        if abs(y - ly) < 3.0:
            continue
        if rng.random() < 0.5:
            spruce(kit, rng, rec, -BORDER_X + 1.0 + rng.uniform(-0.4, 0.6), y, rng.uniform(2.4, 4.6))
        else:
            bush(kit, rng, rec, -BORDER_X + 1.2, y, rng.uniform(0.8, 1.3))
    for i in range(22):
        x = -BORDER_X + 1.5 + i * (2.0 * BORDER_X - 3.0) / 21.0
        if rng.random() < 0.55:
            spruce(kit, rng, rec, x, BORDER_NORTH - 1.0 + rng.uniform(-0.5, 0.4), rng.uniform(2.6, 5.0))
        else:
            bush(kit, rng, rec, x, BORDER_NORTH - 1.2, rng.uniform(0.8, 1.3))
    # East: past the yard's fence the field, closed by a hedge.
    for i in range(16):
        y = BORDER_NORTH - 1.5 - i * (BORDER_NORTH - ly + 3.0) / 15.0
        if abs(y - ly) < 3.2:
            continue
        bush(kit, rng, rec, BORDER_X - 1.0, y, rng.uniform(0.8, 1.2))
    # Bushes in the yard and by the lane, cover to hide behind.
    for px, py, r in ((-7.5, 5.5, 1.0), (-8.6, 3.8, 0.8), (-12.0, -6.0, 1.1), (6.2, -8.8, 0.9), (-6.5, -12.6, 0.9), (13.5, 4.0, 1.0),
                      (12.8, -9.0, 1.0), (-14.5, 9.5, 1.1)):
        bush(kit, rng, rec, px, py, r)
    # The invisible walls.
    w = BORDER_X
    rec.wall((-w, BORDER_NORTH), (w, BORDER_NORTH))
    rec.wall((-w, BORDER_NORTH), (-w, BORDER_SOUTH))
    rec.wall((w, BORDER_NORTH), (w, BORDER_SOUTH))
    rec.wall((-w, BORDER_SOUTH), (opening[0], BORDER_SOUTH))
    rec.wall((opening[1], BORDER_SOUTH), (w, BORDER_SOUTH))
    # The funnel's sides follow the road's bends.
    ys = [BORDER_SOUTH] + [p[1] for p in ROAD if FUNNEL_END < p[1] < BORDER_SOUTH] + [FUNNEL_END]
    for side in (0, 1):
        for ya, yb in zip(ys[:-1], ys[1:]):
            rec.wall((funnel(ya)[side], ya), (funnel(yb)[side], yb))
    end = funnel(FUNNEL_END)
    rec.wall((end[0], FUNNEL_END), (end[1], FUNNEL_END))


def build_yard_colliders(rec: Record) -> None:
    """Colliders of the room build's things in the yard: fence, woodshed, snowman, trees."""
    e = L.EXTERIOR
    gx, gw = e["gate"]
    fx, fy = e["fence_x"], e["fence_y"]
    for (x0, y0), (x1, y1) in (((fx, e["fence_north"]), (fx, fy)), ((fx, fy), (gx + gw * 0.5, fy)), ((gx - gw * 0.5, fy), (e["fence_west"], fy))):
        rec.wall((x0, y0), (x1, y1), height=1.15, thick=0.16)
    wx, wy = e["woodshed"]
    ground = ex.ground_height(wx, wy)
    rec.box((wx + 0.1, wy, ground + 1.03), (1.9, 2.9, 2.2))
    rec.box((wx - 0.85 - 0.9, wy - 0.4, ground + 0.28), (0.55, 0.55, 0.5))
    ox, oy = e["outhouse"]
    ow, od, oh = e["outhouse_size"]
    rec.box((ox, oy, ex.ground_height(ox, oy) + oh * 0.5), (ow + 0.14, od + 0.10, oh + 0.3))
    sx, sy = e["snowman"]
    rec.cylinder(sx, sy, 0.45, 1.7)
    mx, my = e["meter_box"]
    rec.box((mx, my, ex.ground_height(mx, my) + 0.65), (0.54, 0.38, 1.4))
    for tx, ty in ((10.6, 8.4), (-6.4, -8.4), (12.5, -3.0), (4.6, -19.6)):
        rec.cylinder(tx, ty, 0.2, 5.0)


def build_burning_house(kit: Kit, rng: random.Random, rec: Record) -> None:
    """The first house of the village by the road, on fire: dark windows glowing orange, flames on the roof."""
    x, y = BURNING_HOUSE
    ex._house(kit, rng, x, y, 6.5, 5.0, 2.8, 180.0, ex.WALL_WHITE, 3, True, 1.0, ("bright",) * 3)        # its front (lit windows) north
    z = ex.ground_height(x, y)
    for i in range(9):
        fx = x + rng.uniform(-2.8, 2.8)
        fy = y + rng.uniform(-1.6, 1.6)
        h = rng.uniform(1.2, 3.2)
        kit.add(GLOW, mk.cylinder(rng.uniform(0.35, 0.7), h, 5, radius_top=0.02), place((fx, fy, z + 3.6 + h * 0.5)), MAT_GLOW,
                FIRE if rng.random() < 0.6 else FIRE_HOT, smooth=False)
    ex._light_pool(kit, x, y + 3.5, 9.0, FIRE, 0.55, 0.8, 0.0)
    rec.fires.append({"position": (x, y, z + 4.2), "radius": 3.0})
    rec.chimneys.append((x, y, z + 6.5))


def build_ground_collision(kit: Kit) -> None:
    """The ground's polar grid exactly as `exterior._ground` draws it, out to 49 m."""
    rings = [3.0, 4.6, 6.4, 8.4, 10.6, 13.0, 15.8, 19.0, 23.0, 28.0, 34.0, 41.0, 49.0]
    segments = 96
    bm = bmesh.new()
    bm.loops.layers.uv.new(mk.UV_NAME)
    grid = []
    for radius in rings:
        row = []
        for i in range(segments):
            a = 2.0 * math.pi * i / segments
            px, py = radius * math.cos(a), radius * math.sin(a)
            row.append(bm.verts.new((px, py, ex.ground_height(px, py))))
        grid.append(row)
    centre = bm.verts.new((0.0, 0.0, L.EXTERIOR["ground_z"]))
    for i in range(segments):
        bm.faces.new((centre, grid[0][i], grid[0][(i + 1) % segments]))
    for a, b in zip(grid[:-1], grid[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            bm.faces.new((a[i], b[i], b[j]))
            bm.faces.new((a[i], b[j], a[j]))
    kit.add(GROUND, bm, IDENTITY, MAT, SNOW, smooth=False)


def build_spawns(rec: Record) -> None:
    """Where the dead come from: behind the blockade, both ends of the lane, the field, the forest, the woodshed."""
    by = BLOCKADE_Y
    cx = road_x(by)
    ly = L.EXTERIOR["lane_y"]
    spots = [
        ("road", cx + 0.6, by - 4.0), ("road", cx - 2.2, by - 5.2), ("road", cx + 2.4, by - 6.0), ("road", road_x(by - 8.0) - 1.0, by - 8.6),
        ("lane_west", -18.4, ly - 1.4), ("lane_west", -19.0, ly + 1.9),
        ("lane_east", 18.6, ly + 1.8), ("lane_east", 18.0, ly - 1.6),
        ("field", 18.0, 3.0), ("field", 17.0, 10.5),
        ("forest_north", -6.0, BORDER_NORTH - 3.0), ("forest_north", 3.5, BORDER_NORTH - 3.2), ("forest_north", -13.5, BORDER_NORTH - 3.0),
        ("forest_west", -BORDER_X + 3.0, 6.0), ("forest_west", -BORDER_X + 3.0, -4.0),
        ("woodshed", L.EXTERIOR["woodshed"][0] + 1.0, L.EXTERIOR["woodshed"][1] + 2.3),
    ]
    for group, x, y in spots:
        rec.spawns.append({"group": group, "position": (x, y, ex.ground_height(x, y))})


# ----------------------------------------------------------------------------------------------
# The world outside, as the room build makes it, with the gate leaf split off
# ----------------------------------------------------------------------------------------------

def build_world(kit: Kit) -> Dict[str, Any]:
    """`exterior.build_exterior()` step by step with the same random numbers; the gate leaf (the last four pieces of
    `_fence`) goes to its own group. Raises when the pieces are not where the leaf should be."""
    rng = random.Random(1409)
    ex._check_flat_yard()
    ex._ground(kit, rng)
    ex._lane(kit, rng)
    ex._fence(kit, rng)
    e = L.EXTERIOR
    gx, fy = e["gate"][0], e["fence_y"]
    leaf = kit.groups[LIT][-4:]
    for obj in leaf:
        at = obj.matrix_world.translation
        if abs(at.x - gx) > 0.02 or abs(at.y - fy) > 0.05:
            raise ValueError("arena: the gate leaf is not the end of exterior._fence (piece at %.2f, %.2f)" % (at.x, at.y))
    kit.groups[LIT] = kit.groups[LIT][:-4]
    kit.groups.setdefault(GATE, []).extend(leaf)
    ex._snowman(kit)
    ex._woodshed(kit, rng)
    ex._sled(kit)
    ex._lamp_post(kit)
    ex._meter_box(kit)
    ex._drifts(kit, rng)
    cottage = ex._cottage(kit, rng)
    chimneys = ex._village(kit, rng)
    # The forest's pines are recorded on their way (same calls, same random numbers): those that stand in the play
    # area need colliders.
    pines: List[Tuple[float, float, float]] = []
    original = ex._pine

    def recording_pine(kit_: Kit, rng_: random.Random, x: float, y: float, height: float) -> None:
        pines.append((x, y, height))
        original(kit_, rng_, x, y, height)

    ex._pine = recording_pine
    try:
        ex._forest(kit, rng)
    finally:
        ex._pine = original
    ex._outhouse(kit)
    ex._yard_paths(kit)
    return {"chimneys": [cottage["chimney"]] + chimneys[:4], "pines": pines}


def pine_colliders(rec: Record, pines: Sequence[Tuple[float, float, float]]) -> int:
    """Cylinders for the forest's pines inside the play area (and a little beyond its walls)."""
    count = 0
    for x, y, height in pines:
        if -BORDER_X - 2.0 < x < BORDER_X + 2.0 and BORDER_SOUTH - 2.0 < y < BORDER_NORTH + 2.0:
            rec.cylinder(x, y, max(0.5, height * 0.12), height)
            count += 1
    return count


@contextmanager
def finale_only(kit: Kit, rec: Optional[Record] = None):
    """Everything built inside goes to the finale's own groups (`WRECK_GROUPS`) instead of the shared ones. The
    pieces and the random numbers are the same as without it."""
    before = {group: len(kit.groups.get(group, [])) for group in WRECK_GROUPS}
    boxes_before = len(rec.boxes) if rec is not None else 0
    yield
    for group, target in WRECK_GROUPS.items():
        new = kit.groups.get(group, [])[before[group]:]
        if new:
            kit.groups[group] = kit.groups[group][:before[group]]
            kit.groups.setdefault(target, []).extend(new)
    if rec is not None:
        for box in rec.boxes[boxes_before:]:
            if box["who"] == "all":
                box["who"] = "aftermath"


def build_arena(kit: Kit) -> Tuple[Record, Dict[str, Any]]:
    rec = Record()
    world = build_world(kit)
    world["pine_colliders"] = pine_colliders(rec, world.pop("pines"))
    rng = random.Random(2612)
    build_house(kit, rng, rec)
    build_road(kit, rng, rec)
    with finale_only(kit, rec):
        build_blockade(kit, rng, rec)
        build_lane_ends(kit, rng, rec)
    build_borders(kit, rng, rec)
    build_yard_colliders(rec)
    with finale_only(kit, rec):
        build_burning_house(kit, rng, rec)
    build_ground_collision(kit)
    build_spawns(rec)
    e = L.EXTERIOR
    gx, gw = e["gate"]
    rec.points["gate_hinge"] = (gx - gw * 0.5 + 0.06, e["fence_y"], 0.0)
    rec.points["gate_middle"] = (gx, e["fence_y"], 0.0)
    rec.points["porch"] = (L.DOOR["center_x"], PORCH_Y1 + 0.55, 0.0)
    rec.points["home"] = (ROAD[-1][0], ROAD[-1][1], ex.ground_height(*ROAD[-1]))
    rec.points["lane"] = (gx, e["lane_y"])
    rec.points["gate_outside"] = (gx, e["lane_y"] + 2.4)
    return rec, world


def export_dict(rec: Record, world: Dict[str, Any]) -> Dict[str, Any]:
    g = L.to_godot

    def size(s: Sequence[float]) -> List[float]:
        return [round(s[0], 4), round(s[2], 4), round(s[1], 4)]

    def point(p: Sequence[float]) -> List[float]:
        return g((p[0], p[1], p[2] if len(p) > 2 else ex.ground_height(p[0], p[1])))

    return {
        "boxes": [{"center": g(b["center"]), "size": size(b["size"]), "yaw_deg": round(b["yaw_deg"], 3), "who": b["who"]} for b in rec.boxes],
        "wedges": [[g(p) for p in wedge] for wedge in rec.wedges],
        "cylinders": [{"center": g((c["center"][0], c["center"][1], (c["z0"] + c["z1"]) * 0.5)), "radius": round(c["radius"], 3),
                       "height": round(c["z1"] - c["z0"], 3)} for c in rec.cylinders],
        "lamps": [{**lamp, "position": g(lamp["position"]), "color": list(lamp["color"])} for lamp in rec.lamps],
        "fires": [{"position": g(f["position"]), "radius": f["radius"]} for f in rec.fires],
        "chimneys": [g(c) for c in rec.chimneys],          # the world's own chimneys smoke through the room's `RoomExterior`
        "pine_colliders": world["pine_colliders"],
        "spawns": [{"group": s["group"], "position": g(s["position"])} for s in rec.spawns],
        "points": {name: (point(value) if isinstance(value, (tuple, list)) else value) for name, value in rec.points.items()},
        "border": {"min": g((-BORDER_X, BORDER_NORTH, -1.0)), "max": g((BORDER_X, FUNNEL_END, 12.0))},
        "moon_direction": g(L.MOON_LIGHT["direction"]),
    }


# ----------------------------------------------------------------------------------------------
# Hand-held things (items.glb)
# ----------------------------------------------------------------------------------------------

def build_items(kit: Kit) -> Dict[str, Any]:
    """The pistol (generic polymer service pistol), a 9 mm casing, a hatchet and a torch. Each one's origin is where
    the hand holds it; forward is +Y, up +Z. Returns the points the game needs (Godot terms)."""
    poly, steel, dark = "M_GunPolymer", "M_GunSteel", "M_GunDark"
    # Frame: dust cover under the slide, the grip leaning back 18 degrees, the trigger guard, the trigger.
    kit.add("GunFrame", mk.box(0.026, 0.150, 0.020, 0.004), place((0.0, 0.040, 0.026)), poly)
    kit.add("GunFrame", mk.box(0.030, 0.056, 0.112, 0.008), place((0.0, -0.022, -0.030), rot_x_deg=-18.0), poly)
    kit.add("GunFrame", mk.box(0.031, 0.020, 0.030, 0.006), place((0.0, -0.050, 0.020), rot_x_deg=-30.0), poly)            # beavertail
    guard = [(0.0, 0.004, 0.018), (0.0, 0.050, 0.014), (0.0, 0.056, -0.004), (0.0, 0.040, -0.016), (0.0, 0.010, -0.014)]
    kit.add("GunFrame", mk.tube(guard, 0.0035, 6), IDENTITY, poly)
    kit.add("GunFrame", mk.box(0.007, 0.006, 0.022, 0.002), place((0.0, 0.026, 0.004), rot_x_deg=15.0), steel)
    # Slide with its sights, ejection port and barrel.
    kit.add("GunSlide", mk.box(0.027, 0.182, 0.031, 0.004), place((0.0, 0.034, 0.051)), steel)
    for i in range(7):
        kit.add("GunSlide", mk.box(0.0285, 0.0025, 0.022, 0.0005), place((0.0, -0.046 + i * 0.0055, 0.051)), dark)
    kit.add("GunSlide", mk.box(0.002, 0.040, 0.014, 0.0005), place((0.0137, 0.032, 0.058)), dark)
    kit.add("GunSlide", mk.box(0.004, 0.006, 0.006, 0.001), place((0.0, 0.118, 0.0695)), steel)
    for sx in (-1.0, 1.0):
        kit.add("GunSlide", mk.box(0.006, 0.008, 0.006, 0.001), place((sx * 0.0055, -0.050, 0.0695)), steel)
    kit.add("GunSlide", mk.cylinder(0.0062, 0.010, 10), place((0.0, 0.124, 0.046), rot_x_deg=90.0), steel)
    kit.add("GunSlide", mk.cylinder(0.0045, 0.012, 10), place((0.0, 0.126, 0.046), rot_x_deg=90.0), dark)
    # Magazine: inside the grip, its base plate under it.
    kit.add("GunMag", mk.box(0.022, 0.034, 0.112, 0.003), place((0.0, -0.020, -0.030), rot_x_deg=-18.0), dark)
    kit.add("GunMag", mk.box(0.030, 0.050, 0.010, 0.003), place((0.0, -0.0375, -0.0835), rot_x_deg=-18.0), poly)
    # A casing.
    kit.add("Casing", mk.cylinder(0.0049, 0.019, 10, bevel=0.0008), place((0.0, 0.0, 0.0), rot_x_deg=90.0), "M_Brass")
    # Hatchet: the handle along +Z, the head at its top with the edge towards +Y.
    kit.add("Hatchet", mk.tube([(0.0, 0.0, -0.10), (0.0, 0.004, 0.10), (0.0, -0.004, 0.30)], 0.016, 8), IDENTITY, "M_HatchetWood")
    head = mk.prism([(-0.035, -0.032), (0.025, -0.040), (0.105, -0.055), (0.105, 0.035), (0.025, 0.026), (-0.035, 0.020)], 0.024, bevel=0.002)
    kit.add("Hatchet", head, place((0.0, 0.0, 0.285)), "M_HatchetSteel")
    # Torch: a tube along +Y, the head wider, the lens at the front.
    kit.add("Torch", mk.cylinder(0.017, 0.15, 14, bevel=0.002), place((0.0, -0.01, 0.0), rot_x_deg=90.0), "M_TorchBody")
    kit.add("Torch", mk.cylinder(0.026, 0.05, 14, radius_top=0.018, bevel=0.002), place((0.0, 0.085, 0.0), rot_x_deg=90.0), "M_TorchBody")    # wide end forward
    kit.add("Torch", mk.cylinder(0.022, 0.004, 14), place((0.0, 0.111, 0.0), rot_x_deg=90.0), "M_TorchLens")
    g = L.to_godot
    return {
        "pistol": {"muzzle": g((0.0, 0.130, 0.046)), "eject": g((0.016, 0.030, 0.060)), "sight": g((0.0, -0.050, 0.075)),
                   "slide_travel": 0.028, "mag_drop": 0.12},
        "torch": {"lens": g((0.0, 0.112, 0.0))},
        "hatchet": {"edge": g((0.0, 0.10, 0.285))},
    }
