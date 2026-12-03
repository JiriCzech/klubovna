"""Clubhouse layout (pure data, no bpy). Blender coordinates: X east, Y north, Z up, metres.

The table stands at the origin. The door is in the south wall. Godot coordinates are (x, z, -y);
`to_godot()` converts, and `export_dict()` is what `room.json` carries to the Godot side.
"""

import math
from typing import Any, Dict, List, Sequence, Tuple

Color = Tuple[float, float, float]

# --- Room -------------------------------------------------------------------------------------
HALF_X = 2.9
HALF_Y = 3.2
HEIGHT = 2.7
PLANK_TILE = 2.4            # metres covered by one plank texture tile
WOOD_TILE = 1.0             # metres covered by the furniture grain texture
BEAM_Y = (-2.0, 0.0, 2.0)
BEAM_SIZE = (0.16, 0.20)    # width (Y), height (Z)
POST = 0.12
MID_POST_Y = (-1.07, 1.07)

# --- Table and seats --------------------------------------------------------------------------
TABLE_RADIUS = 0.75
TABLE_TOP_Z = 0.76
TABLE_THICKNESS = 0.045
TABLE_TEX_WORLD = 1.6       # metres covered by the table top texture
SEAT_Z = 0.405              # the sitting pose keeps the hips at 0.44 m
SEAT_RADIUS = 1.03          # chair centre distance from the table centre
SEAT_ANGLES = {"south": 270.0, "east": 0.0, "north": 90.0, "west": 180.0}

# --- Pendant lamp (the only real-time shadowed light) -------------------------------------------
LAMP_SHADE_BOTTOM_Z = 1.72
LAMP_SHADE_TOP_Z = 1.93
LAMP_SHADE_RADIUS = 0.27
KEY_LIGHT = {
    "position": (0.0, 0.0, LAMP_SHADE_BOTTOM_Z + 0.05),
    "color": (1.0, 0.84, 0.64),
    "energy": 1.6,              # Godot light energy (spot attenuation 2 = inverse square)
    "angle_deg": 64.0,
    "range": 8.0,
}
# A Godot light of energy e (inverse-square falloff) lights a surface like a Blender point or spot
# light of 4 * pi^2 * e watts. The bake uses this, so both lightmaps are in Godot's light units.
GODOT_ENERGY_TO_WATTS = 4.0 * math.pi ** 2

# --- Colours (sRGB) ---------------------------------------------------------------------------
WARM_BULB: Color = (1.0, 0.78, 0.48)
NEON_PINK: Color = (1.0, 0.22, 0.62)
NEON_CYAN: Color = (0.20, 0.90, 1.0)
NEON_GREEN: Color = (0.45, 1.0, 0.35)
NEON_RED: Color = (1.0, 0.25, 0.22)
SCREEN_BLUE: Color = (0.45, 0.70, 1.0)

WOOD_TINT_BEAM: Color = (0.50, 0.42, 0.38)
WOOD_TINT_TRIM: Color = (0.62, 0.52, 0.46)
WOOD_TINT_FURNITURE: Color = (1.0, 1.0, 1.0)
WOOD_TINT_DARK: Color = (0.66, 0.58, 0.52)
CEILING_TINT: Color = (0.72, 0.68, 0.64)

BOX_PALETTE: List[Color] = [
    (0.80, 0.22, 0.18), (0.92, 0.60, 0.12), (0.93, 0.80, 0.25), (0.20, 0.55, 0.32), (0.12, 0.50, 0.58),
    (0.18, 0.32, 0.62), (0.48, 0.28, 0.60), (0.85, 0.42, 0.58), (0.90, 0.88, 0.80), (0.16, 0.17, 0.20),
]

# --- Fairy lights -----------------------------------------------------------------------------
FAIRY_Z = 2.34
FAIRY_INSET = 0.11
FAIRY_HOOK_SPACING = 0.85
FAIRY_SAG = 0.10
FAIRY_BULB_SPACING = 0.115
FAIRY_BAKE_EVERY = 2            # one baked point light per this many bulbs
FAIRY_BAKE_POWER_W = 1.3

# --- Poster / screen atlas (pixels in a 2048 x 2048 image) --------------------------------------
ATLAS_SIZE = 2048
POSTER_CELL = (512, 704)
ATLAS_RECTS: Dict[str, Tuple[int, int, int, int]] = {     # x, y, w, h
    **{"poster_%d" % i: ((i % 4) * 512, (i // 4) * 704, 512, 704) for i in range(8)},
    "crt_a": (0, 1408, 320, 240),
    "crt_b": (320, 1408, 320, 240),
    "arcade_screen": (640, 1408, 384, 512),
    "arcade_marquee": (1024, 1408, 512, 128),
}

# Posters: wall, position along the wall (x for north/south, y for east/west), centre height, width, tilt.
POSTER_ASPECT = POSTER_CELL[1] / POSTER_CELL[0]
POSTERS: List[Dict[str, Any]] = [
    {"rect": "poster_0", "wall": "north", "along": 0.62, "z": 1.52, "width": 0.52, "tilt": -1.5},
    {"rect": "poster_1", "wall": "north", "along": 1.36, "z": 1.66, "width": 0.46, "tilt": 2.0},
    {"rect": "poster_2", "wall": "north", "along": -2.25, "z": 1.50, "width": 0.50, "tilt": 1.0},
    {"rect": "poster_3", "wall": "west", "along": -1.72, "z": 1.58, "width": 0.50, "tilt": -2.0},
    {"rect": "poster_4", "wall": "west", "along": -2.42, "z": 1.44, "width": 0.42, "tilt": 3.0},
    {"rect": "poster_5", "wall": "east", "along": 1.72, "z": 1.56, "width": 0.52, "tilt": 1.5},
    {"rect": "poster_6", "wall": "south", "along": 0.10, "z": 1.60, "width": 0.48, "tilt": -1.0},
    {"rect": "poster_7", "wall": "south", "along": 1.52, "z": 1.72, "width": 0.52, "tilt": 2.5},
]

# --- Neon signs -------------------------------------------------------------------------------
NEON_TUBE_RADIUS = 0.011
NEON_SIGNS: List[Dict[str, Any]] = [
    {"id": "klub", "kind": "text", "text": "KLUB", "wall": "north", "along": -0.95, "z": 1.98, "height": 0.40,
     "color": NEON_PINK, "bake_power_w": 34.0, "fill_energy": 1.5},
    {"id": "underline", "kind": "line", "wall": "north", "along": -0.95, "z": 1.70, "width": 1.25,
     "color": NEON_CYAN, "bake_power_w": 16.0, "fill_energy": 0.0},
    {"id": "heart", "kind": "heart", "wall": "west", "along": 2.25, "z": 1.80, "height": 0.42,
     "color": NEON_RED, "bake_power_w": 16.0, "fill_energy": 0.9},
    {"id": "spade", "kind": "spade", "wall": "west", "along": 1.72, "z": 1.66, "height": 0.42,
     "color": NEON_CYAN, "bake_power_w": 16.0, "fill_energy": 0.0},
    {"id": "star", "kind": "star", "wall": "east", "along": -2.10, "z": 1.82, "height": 0.50,
     "color": NEON_GREEN, "bake_power_w": 22.0, "fill_energy": 1.0},
]

# --- Furniture placement ------------------------------------------------------------------------
SHELF = {"center_y": 0.0, "width": 1.60, "depth": 0.36, "height": 1.90}            # east wall
DESK = {"center_y": 0.10, "width": 1.50, "depth": 0.62, "top_z": 0.74}             # west wall
ARCADE = {"center_x": 2.42, "width": 0.66}                                         # north wall, east corner
COUCH = {"center_x": 1.50, "width": 1.76, "depth": 0.84}                           # south wall
DOOR = {"center_x": -1.35, "width": 0.92, "height": 2.02}                          # south wall

# --- Camera shots for the look check (Blender coordinates) --------------------------------------
SHOTS: List[Dict[str, Any]] = [
    {"name": "01_from_door", "eye": (-1.25, -2.85, 1.62), "target": (0.25, 0.4, 1.0), "fov": 72.0},
    {"name": "02_seat_south", "eye": (0.0, -0.93, 1.19), "target": (0.0, 1.0, 0.93), "fov": 72.0},
    {"name": "03_table_top", "eye": (0.32, -0.70, 1.40), "target": (0.0, 0.02, 0.76), "fov": 55.0},
    {"name": "04_arcade_corner", "eye": (-0.9, -0.3, 1.50), "target": (2.3, 3.0, 1.15), "fov": 62.0},
    {"name": "05_desk_wall", "eye": (1.3, -0.9, 1.50), "target": (-2.9, 0.6, 1.1), "fov": 62.0},
    {"name": "06_couch_corner", "eye": (-1.4, 1.2, 1.55), "target": (1.7, -3.0, 0.8), "fov": 62.0},
    {"name": "07_overview", "eye": (2.55, -2.9, 2.25), "target": (-0.6, 0.7, 0.8), "fov": 78.0},
]

SPAWN = {"position": (-1.35, -2.45, 0.0), "facing": (0.3, 1.0, 0.0)}


def to_godot(p: Sequence[float]) -> List[float]:
    return [round(p[0], 4), round(p[2], 4), round(-p[1], 4)]


def wall_point(wall: str, along: float, z: float, offset: float) -> Tuple[float, float, float]:
    """Point on a wall, `offset` metres into the room."""
    if wall == "north":
        return (along, HALF_Y - offset, z)
    if wall == "south":
        return (along, -HALF_Y + offset, z)
    if wall == "east":
        return (HALF_X - offset, along, z)
    return (-HALF_X + offset, along, z)


def wall_rot_z(wall: str) -> float:
    """Rotation about Z that turns a sign built in the XZ plane (facing -Y) to face into the room."""
    return {"north": 0.0, "south": 180.0, "east": -90.0, "west": 90.0}[wall]


def wall_normal(wall: str) -> Tuple[float, float, float]:
    return {"north": (0.0, -1.0, 0.0), "south": (0.0, 1.0, 0.0), "east": (-1.0, 0.0, 0.0), "west": (1.0, 0.0, 0.0)}[wall]


def seat_position(name: str) -> Tuple[float, float, float]:
    a = math.radians(SEAT_ANGLES[name])
    return (SEAT_RADIUS * math.cos(a), SEAT_RADIUS * math.sin(a), SEAT_Z)


def export_dict(fill_lights: List[Dict[str, Any]], lightmap: Dict[str, Any]) -> Dict[str, Any]:
    """Everything the Godot scene needs besides the meshes and textures (Godot coordinates)."""
    seats = []
    for name in SEAT_ANGLES:
        pos = seat_position(name)
        seats.append({"id": name, "position": to_godot(pos), "facing": to_godot((-pos[0], -pos[1], 0.0))})
    return {
        "room": {"half_x": HALF_X, "half_z": HALF_Y, "height": HEIGHT},
        "table": {"center": to_godot((0.0, 0.0, TABLE_TOP_Z)), "radius": TABLE_RADIUS},
        "seats": seats,
        "spawn": {"position": to_godot(SPAWN["position"]), "facing": to_godot(SPAWN["facing"])},
        "key_light": {
            "position": to_godot(KEY_LIGHT["position"]), "color": list(KEY_LIGHT["color"]),
            "energy": KEY_LIGHT["energy"], "angle_deg": KEY_LIGHT["angle_deg"], "range": KEY_LIGHT["range"],
        },
        "fill_lights": fill_lights,
        "lightmap": lightmap,
        "atlas_rects": {k: [v[0] / ATLAS_SIZE, v[1] / ATLAS_SIZE, v[2] / ATLAS_SIZE, v[3] / ATLAS_SIZE] for k, v in ATLAS_RECTS.items()},
        "shots": [{"name": s["name"], "eye": to_godot(s["eye"]), "target": to_godot(s["target"]), "fov": s["fov"]} for s in SHOTS],
    }
