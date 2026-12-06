"""Clubhouse layout (pure data, no bpy). Blender coordinates: X east, Y north, Z up, metres.

The table stands at the origin, in the middle of the room. The door is in the south wall.
Zones: games shelf and sign on the north wall, desk on the west wall, arcade in the north-east
corner, window and couch on the east wall, stove in the south-east corner.
Godot coordinates are (x, z, -y); `to_godot()` converts, and `export_dict()` is what `room.json`
carries to the Godot side.
"""

import math
from typing import Any, Dict, List, Sequence, Tuple

Color = Tuple[float, float, float]

# --- Room -------------------------------------------------------------------------------------
HALF_X = 3.4
HALF_Y = 3.7
HEIGHT = 2.7
PLANK_TILE = 2.4            # metres covered by one plank texture tile
WOOD_TILE = 1.0             # metres covered by the furniture grain texture
WALLPAPER_TILE = 1.0        # metres covered by one wallpaper tile
FABRIC_TILE = 0.25          # metres covered by one fabric weave tile
WAINSCOT_Z = 1.0            # wood panelling up to here, wallpaper above
BEAM_Y = (-2.4, 0.0, 2.4)
BEAM_SIZE = (0.16, 0.20)    # width (Y), height (Z)
POST = 0.12

# --- Table and seats --------------------------------------------------------------------------
TABLE_RADIUS = 0.75
TABLE_TOP_Z = 0.70          # the sitting pose rests its hands at about 0.69 m (0.75 m on tall bodies)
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
# light of 4 * pi^2 * e watts. The bake uses this, so every lightmap is in Godot's light units.
GODOT_ENERGY_TO_WATTS = 4.0 * math.pi ** 2

# --- Colours (sRGB) ---------------------------------------------------------------------------
WARM_BULB: Color = (1.0, 0.78, 0.48)
NEON_SIGN: Color = (1.0, 0.36, 0.50)
NEON_PINK: Color = (1.0, 0.22, 0.62)
NEON_CYAN: Color = (0.20, 0.90, 1.0)
SCREEN_BLUE: Color = (0.45, 0.70, 1.0)
FIRE: Color = (1.0, 0.50, 0.18)
MOON: Color = (0.55, 0.70, 1.0)

WOOD_TINT_BEAM: Color = (0.50, 0.42, 0.38)
WOOD_TINT_TRIM: Color = (0.62, 0.52, 0.46)
WOOD_TINT_FURNITURE: Color = (1.0, 1.0, 1.0)
WOOD_TINT_DARK: Color = (0.66, 0.58, 0.52)
WOOD_TINT_FRAME: Color = (0.40, 0.33, 0.29)
CEILING_TINT: Color = (0.72, 0.68, 0.64)
WAINSCOT_TINT: Color = (1.0, 0.95, 0.90)

COUCH_BODY: Color = (0.47, 0.24, 0.16)
COUCH_CUSHION: Color = (0.56, 0.30, 0.19)
MUSTARD: Color = (0.80, 0.58, 0.18)
PETROL: Color = (0.16, 0.36, 0.38)
CREAM: Color = (0.86, 0.80, 0.66)
CURTAIN: Color = (0.74, 0.50, 0.17)
IRON: Color = (0.075, 0.075, 0.085)

# --- Fairy lights -----------------------------------------------------------------------------
FAIRY_Z = 2.42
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
    **{"poster_%d" % i: ((i % 4) * 512, (i // 4) * 704, 512, 704) for i in (0, 1, 2, 4, 5, 7)},
    # Board game covers fill the cells of the two posters nobody hangs up (3 and 6): 2 x 3 covers each.
    **{"game_%d" % i: (1536 + (i % 2) * 256, (i // 2) * 232, 256, 232) for i in range(6)},
    **{"game_%d" % i: (1024 + (i % 2) * 256, 704 + ((i - 6) // 2) * 232, 256, 232) for i in range(6, 12)},
    "chess": (0, 1648, 256, 256),
    "puzzle": (256, 1648, 256, 232),
    "crt_a": (0, 1408, 320, 240),
    "crt_b": (320, 1408, 320, 240),
    "arcade_screen": (640, 1408, 384, 512),
    "arcade_marquee": (1024, 1408, 512, 128),
    "night": (1024, 1536, 1024, 512),
    "snow": (1124, 1960, 800, 64),          # plain snow at the bottom of the night picture
}

# Board game boxes: cover cell (w, h) in pixels, the rows at its bottom that hold the title, and the box in metres.
GAME_TITLE_BAND = 48
GAME_BOX = (0.30, 0.272, 0.066)
GAME_SIDES: List[Color] = [                 # colour of the box sides, one per cover
    (0.10, 0.13, 0.27), (0.23, 0.17, 0.35), (0.14, 0.52, 0.53), (0.80, 0.58, 0.18), (0.72, 0.20, 0.17), (0.22, 0.50, 0.30),
    (0.10, 0.13, 0.27), (0.14, 0.52, 0.53), (0.14, 0.50, 0.52), (0.80, 0.58, 0.18), (0.86, 0.80, 0.66), (0.86, 0.36, 0.52),
]

# Framed posters: wall, position along the wall (x for north/south, y for east/west), centre height, width, tilt.
POSTER_ASPECT = POSTER_CELL[1] / POSTER_CELL[0]
POSTERS: List[Dict[str, Any]] = [
    {"rect": "poster_2", "wall": "north", "along": -2.45, "z": 1.74, "width": 0.50, "tilt": 0.6},
    {"rect": "poster_0", "wall": "west", "along": -0.80, "z": 1.76, "width": 0.52, "tilt": -0.5},
    {"rect": "poster_1", "wall": "west", "along": -1.58, "z": 1.68, "width": 0.44, "tilt": 0.8},
    {"rect": "poster_5", "wall": "south", "along": 0.35, "z": 1.76, "width": 0.52, "tilt": -0.4},
    {"rect": "poster_7", "wall": "east", "along": -0.75, "z": 1.86, "width": 0.56, "tilt": 0.4},
]

# --- Neon sign ----------------------------------------------------------------------------------
NEON_TUBE_RADIUS = 0.011
NEON_SIGNS: List[Dict[str, Any]] = [
    {"id": "klubovna", "kind": "text", "text": "KLUBOVNA", "wall": "north", "along": 0.0, "z": 2.03, "height": 0.27,
     "color": NEON_SIGN, "fill_energy": 1.2},
]

# --- Furniture placement ------------------------------------------------------------------------
SHELF = {"center_x": 0.0, "width": 2.40, "depth": 0.38, "height": 1.62, "columns": 5, "rows": 4,
         "card_game_cell": (2, 2)}                                                 # north wall, the games shelf; (row, column) of the card game
# West wall: one PC. Positions are in the desk's wall frame (x along the wall towards north, -y into the room):
# the monitor and keyboard in the middle, the mouse to the right, the tower on the floor under the right end.
DESK = {"center_y": 1.05, "width": 1.50, "depth": 0.62, "top_z": 0.74,
        "monitor": (0.0, -0.32), "keyboard": (-0.02, -0.52), "mouse": (0.34, -0.50),
        "tower": (0.48, -0.36), "tower_size": (0.19, 0.44, 0.42)}                 # tower: width, depth, height
# The PC's monitor: a 4:3 CRT. The screen (`screen` w x h, its middle `screen_z` above the desk top) shows
# the game's live picture; the bezel is `bezel` (w, depth, h) with its middle `bezel_z` above the desk top.
PC_MONITOR = {"screen": (0.36, 0.27), "screen_z": 0.30, "bezel": (0.46, 0.10, 0.40), "bezel_z": 0.29}
ARCADE = {"center_x": 2.92, "width": 0.66}                                         # north wall, east corner
# A small round side table at the south end of the couch; the vase stands on it.
SIDE_TABLE = {"position": (3.02, -1.98), "radius": 0.24, "height": 0.56}
# A big plant in a terracotta pot in the north-west corner.
PLANT = {"position": (-2.92, 3.22), "pot_radius": 0.25, "pot_height": 0.46, "height": 1.62}
COUCH = {"center_y": -0.75, "width": 1.76, "depth": 0.84}                          # east wall
# South wall. The leaf (a loose prop) hangs on the west jamb, `gap` clear of the linings, its room side
# `inset` behind the wall, and opens into the room by `open_deg`. Outside: a porch of boards (width, depth,
# height), then snow up to the night picture, `outside` metres beyond the linings.
DOOR = {"center_x": -2.0, "width": 0.92, "height": 2.02, "reveal": 0.16, "leaf": 0.045, "gap": 0.003, "inset": 0.01,
        "open_deg": 90.0, "porch": (1.70, 1.30, 2.35), "outside": 2.6}
# East wall. The sill stands `sill_out` proud of the wall; the curtain rod hangs `rod_out` from the wall,
# `rod_rise` above the window. A curtain is `curtain_open` wide when drawn back and starts `curtain_side`
# beyond the window edge.
WINDOW = {"center_y": 1.45, "width": 1.30, "sill_z": 1.05, "top_z": 2.10, "reveal": 0.16,
          "sill_out": 0.045, "rod_out": 0.10, "rod_rise": 0.14, "curtain_side": 0.26, "curtain_open": 0.38}
# Under the table: a woven wool rug, laid a little askew. Long side east-west.
RUG = {"center": (0.04, -0.03), "size": (3.10, 2.70), "rot_z_deg": 2.5, "thickness": 0.012, "fringe": (0.70, 0.63, 0.50)}
RUG_SMALL = {"center": (2.12, -0.75), "size": (0.80, 1.50), "thickness": 0.010}    # in front of the couch
FLOOR_LAMP = {"position": (3.04, 0.40), "height": 1.52, "energy": 0.35}

# Wood stove in the south-east corner, turned to face the middle of the room.
STOVE = {"position": (2.78, -3.08), "rot_z_deg": -135.0, "hearth": 1.14}
_STOVE_FRONT = (-math.sqrt(0.5), math.sqrt(0.5))
HEARTH_TOP_Z = 0.03
# Firewood: a stack on the hearth beside the stove and a basket next to the hearth.
LOG_STACK = {"position": (HALF_X - 0.20, -HALF_Y + STOVE["hearth"] - 0.22, HEARTH_TOP_Z)}
LOG_BASKET = {"position": (HALF_X - STOVE["hearth"] - 0.30, -HALF_Y + 0.36), "floor_z": 0.025}
FIRE_LIGHT = {
    "position": (STOVE["position"][0] + 0.36 * _STOVE_FRONT[0], STOVE["position"][1] + 0.36 * _STOVE_FRONT[1], 0.36),
    "color": FIRE,
    "energy": 0.9,              # Godot light energy at full fire
    "range": 5.5,
}
MOON_LIGHT = {"strength": 0.22, "direction": (-0.80, -0.22, -0.56)}      # W/m2 on a facing surface; from outside the window

# --- Camera shots for the look check (Blender coordinates) --------------------------------------
SHOTS: List[Dict[str, Any]] = [
    {"name": "01_from_door", "eye": (-1.95, -3.30, 1.62), "target": (0.5, 0.5, 1.0), "fov": 74.0},
    {"name": "02_seat_south", "eye": (0.0, -0.93, 1.19), "target": (0.0, 1.0, 0.90), "fov": 72.0},
    {"name": "03_table_top", "eye": (0.32, -0.70, 1.34), "target": (0.0, 0.02, 0.70), "fov": 55.0},
    {"name": "04_games_shelf", "eye": (-0.75, -0.55, 1.50), "target": (0.35, 3.7, 1.15), "fov": 62.0},
    {"name": "05_desk_wall", "eye": (1.3, -0.6, 1.50), "target": (-3.4, 0.9, 1.1), "fov": 62.0},
    {"name": "06_stove_corner", "eye": (-0.5, 0.35, 1.50), "target": (3.0, -3.0, 0.75), "fov": 62.0},
    {"name": "07_window_couch", "eye": (-0.2, 1.1, 1.50), "target": (3.4, 0.2, 1.10), "fov": 66.0},
    {"name": "08_overview", "eye": (-3.05, -3.35, 2.30), "target": (0.9, 0.5, 0.8), "fov": 80.0},
    {"name": "09_shelf_close", "eye": (0.0, 1.70, 1.20), "target": (0.0, 3.5, 0.84), "fov": 55.0},
    {"name": "10_stove_close", "eye": (1.95, -2.55, 0.62), "target": (2.78, -3.08, 0.47), "fov": 40.0},
    {"name": "11_pc_desk", "eye": (-1.55, 0.55, 1.45), "target": (-3.25, 1.10, 0.80), "fov": 60.0},
    {"name": "12_plant_corner", "eye": (-1.10, 1.20, 1.50), "target": (-3.00, 3.20, 0.85), "fov": 62.0},
    {"name": "13_side_table", "eye": (1.60, -0.95, 1.30), "target": (3.05, -2.00, 0.55), "fov": 60.0},
]

SPAWN = {"position": (-2.0, -2.9, 0.0), "facing": (0.5, 1.0, 0.0)}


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


def matrix_to_godot(matrix) -> List[float]:
    """A Blender world matrix as a Godot Transform3D: basis x, y, z axis vectors, then the origin (12 numbers)."""
    cols = [(matrix[0][c], matrix[1][c], matrix[2][c]) for c in range(4)]
    # Godot axes in Blender terms: X = X, Y = Z, Z = -Y.
    gx, gy, gz = cols[0], cols[2], (-cols[1][0], -cols[1][1], -cols[1][2])
    out: List[float] = []
    for axis in (gx, gy, gz, cols[3]):
        out += to_godot(axis)
    return out


def export_stations(arcade: Dict[str, Any], pc: Dict[str, Any]) -> Dict[str, Any]:
    """The arcade and the PC for the game: live screens (corners bottom-left, bottom-right, top-right, top-left),
    the frames of the arcade, the monitor and the tower (12-number transforms, X across, Y up, Z out of the
    front) with their sizes, the tower's power button and lights; where the plant stands and the side table's top."""
    def corners(points: Sequence[Sequence[float]]) -> List[List[float]]:
        return [to_godot(p) for p in points]

    return {
        "screens": {"arcade": {"mesh": "Room_ScreenArcade", "corners": corners(arcade["screen_corners"])},
                    "pc": {"mesh": "Room_ScreenPc", "corners": corners(pc["screen_corners"])}},
        "arcade": {"transform": matrix_to_godot(arcade["matrix"]), "size": list(arcade["size"])},
        "pc": {"monitor": {"transform": matrix_to_godot(pc["monitor_matrix"]), "size": list(pc["monitor_size"])},
               "tower": {"transform": matrix_to_godot(pc["tower_matrix"]), "size": list(pc["tower_size"])},
               "button": to_godot(pc["button"]), "power_led": to_godot(pc["power_led"]), "hdd_led": to_godot(pc["hdd_led"]),
               "monitor_led": to_godot(pc["monitor_led"])},
        "plant": {"position": to_godot((PLANT["position"][0], PLANT["position"][1], 0.0)), "height": PLANT["height"]},
        "side_table": {"top": to_godot((SIDE_TABLE["position"][0], SIDE_TABLE["position"][1], SIDE_TABLE["height"]))},
    }


def export_dict(fill_lights: List[Dict[str, Any]], lightmap: Dict[str, Any], loose: Dict[str, Any],
                stations: Dict[str, Any] = None) -> Dict[str, Any]:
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
        "fire_light": {
            "position": to_godot(FIRE_LIGHT["position"]), "color": list(FIRE_LIGHT["color"]),
            "energy": FIRE_LIGHT["energy"], "range": FIRE_LIGHT["range"],
        },
        "fill_lights": fill_lights,
        "lightmap": lightmap,
        "props": [{**{k: v for k, v in prop.items() if k != "matrix"}, "transform": matrix_to_godot(prop["matrix"])} for prop in loose["props"]],
        "curtains": {
            "closed_scale": (WINDOW["width"] * 0.5 + WINDOW["curtain_side"] + 0.02) / WINDOW["curtain_open"],
            "panels": [{"id": c["id"], "mesh": c["mesh"], "transform": matrix_to_godot(c["matrix"])} for c in loose["curtains"]],
        },
        "door": {
            "center": to_godot(wall_point("south", DOOR["center_x"], 0.0, 0.0)),
            "inward": to_godot(wall_normal("south")), "width": DOOR["width"], "height": DOOR["height"],
            "open_deg": DOOR["open_deg"], "porch_depth": DOOR["reveal"] + DOOR["porch"][1],
            "mesh": loose["door"]["mesh"], "transform": matrix_to_godot(loose["door"]["matrix"]),
        },
        "window": {
            "center": to_godot(wall_point("east", WINDOW["center_y"], (WINDOW["sill_z"] + WINDOW["top_z"]) * 0.5, 0.0)),
            "normal": to_godot(wall_normal("east")), "width": WINDOW["width"], "height": WINDOW["top_z"] - WINDOW["sill_z"],
        },
        "stove": {
            "position": to_godot((STOVE["position"][0], STOVE["position"][1], HEARTH_TOP_Z + 0.39)),
            "front": to_godot((_STOVE_FRONT[0], _STOVE_FRONT[1], 0.0)), "size": [0.56, 0.74, 0.50],
        },
        "shelf": {"center": to_godot(wall_point("north", SHELF["center_x"], SHELF["height"] * 0.5, SHELF["depth"] * 0.5))},
        "atlas_rects": {k: [v[0] / ATLAS_SIZE, v[1] / ATLAS_SIZE, v[2] / ATLAS_SIZE, v[3] / ATLAS_SIZE] for k, v in ATLAS_RECTS.items()},
        "shots": [{"name": s["name"], "eye": to_godot(s["eye"]), "target": to_godot(s["target"]), "fov": s["fov"]} for s in SHOTS],
        **(stations or {}),
    }
