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
# 7.8 x 8.4 m inside (the user, 2026-12-20: the clubhouse as a believable building; it was 6.8 x 7.4 m).
HALF_X = 3.9
HALF_Y = 4.2
HEIGHT = 2.7
# The outer walls are this thick: every reveal (door, windows) runs through it, and the log walls of the arena
# (`arena_engine`) end at its outer face.
WALL_THICKNESS = 0.30
PLANK_TILE = 2.4            # metres covered by one plank texture tile
WOOD_TILE = 1.0             # metres covered by the furniture grain texture
WALLPAPER_TILE = 1.0        # metres covered by one wallpaper tile
FABRIC_TILE = 0.25          # metres covered by one fabric weave tile
WAINSCOT_Z = 1.0            # wood panelling up to here, wallpaper above
SKIRTING = (0.09, 0.018)    # the skirting board along the floor: height, depth off the wall
RAIL = (0.055, 0.03)        # the rail on top of the panelling, its middle at WAINSCOT_Z: height, depth off the wall
BEAM_Y = (-2.8, 0.0, 2.8)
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
# Hung high enough that the neon sign is clear of the shade from the door (the first picture of the game; the user,
# 2026-12-10): from eyes at 1.4 m by the door the sight line to the sign's top passes the lamp at about 1.78 m.
LAMP_SHADE_BOTTOM_Z = 1.97
LAMP_SHADE_TOP_Z = 2.18
LAMP_SHADE_RADIUS = 0.27
KEY_LIGHT = {
    "position": (0.0, 0.0, LAMP_SHADE_BOTTOM_Z + 0.02),
    "color": (1.0, 0.85, 0.66),
    "energy": 1.32,             # Godot light energy (spot attenuation 2 = inverse square)
    "angle_deg": 75.0,
    "range": 9.0,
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
# The arcade's light on the room: a neon picture on a black screen reads violet-pink, not screen blue.
ARCADE_GLOW: Color = (0.62, 0.34, 1.0)
ARCADE_EDGE: Color = (1.0, 0.18, 0.80)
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
FAIRY_BAKE_POWER_W = 0.55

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
    "arcade_side": (640, 1408, 384, 512),          # the side art on both sides of the arcade's cabinet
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
    {"rect": "poster_2", "wall": "north", "along": -2.55, "z": 1.74, "width": 0.50, "tilt": 0.6},
    {"rect": "poster_0", "wall": "west", "along": -0.80, "z": 1.76, "width": 0.52, "tilt": -0.5},
    {"rect": "poster_1", "wall": "west", "along": -1.58, "z": 1.68, "width": 0.44, "tilt": 0.8},
    {"rect": "poster_5", "wall": "south", "along": -3.18, "z": 1.76, "width": 0.52, "tilt": -0.4},    # west of the door
    {"rect": "poster_7", "wall": "east", "along": -0.75, "z": 1.86, "width": 0.56, "tilt": 0.4},
]

# --- Neon sign ----------------------------------------------------------------------------------
NEON_TUBE_RADIUS = 0.011
NEON_SIGNS: List[Dict[str, Any]] = [
    {"id": "klubovna", "kind": "text", "text": "KLUBOVNA", "wall": "north", "along": 0.0, "z": 2.03, "height": 0.27,
     "color": NEON_SIGN, "fill_energy": 0.85},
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
ARCADE = {"center_x": HALF_X - 0.48, "width": 0.66}                                # north wall, east corner
# A small round side table at the south end of the couch; the vase stands on it.
SIDE_TABLE = {"position": (HALF_X - 0.38, -1.98), "radius": 0.24, "height": 0.56}
# A big plant in a terracotta pot beside the games shelf (clear of the kitchen walkway and the neon socket at -1.42).
PLANT = {"position": (-1.82, HALF_Y - 0.36), "pot_radius": 0.22, "pot_height": 0.44, "height": 1.40}
COUCH = {"center_y": -0.75, "width": 1.76, "depth": 0.84}                          # east wall
# South wall. The leaf (a loose prop) hangs on the west jamb, `gap` clear of the linings, its room side
# `inset` behind the wall, and opens into the room by `open_deg`. Outside: a porch of boards (width, depth,
# height), open at the sides behind a railing (`rail_z`: the top of its hand rail), with `step_treads` treads of
# `step_run` each down to the ground (`EXTERIOR["ground_z"]`); then snow up to the night picture, `outside` metres
# beyond the linings.
DOOR = {"center_x": -2.0, "width": 0.92, "height": 2.02, "reveal": WALL_THICKNESS, "leaf": 0.045, "gap": 0.003, "inset": 0.01,
        "open_deg": 90.0, "porch": (1.70, 1.30, 2.35), "rail_z": 0.92, "step_treads": 1, "step_run": 0.30, "outside": 2.6}
# East wall. The sill stands `sill_out` proud of the wall; the curtain rod hangs `rod_out` from the wall,
# `rod_rise` above the window. A curtain is `curtain_open` wide when drawn back and starts `curtain_side`
# beyond the window edge.
WINDOW = {"center_y": 1.45, "width": 1.30, "sill_z": 1.05, "top_z": 2.10, "reveal": WALL_THICKNESS,
          "sill_out": 0.045, "rod_out": 0.10, "rod_rise": 0.14, "curtain_side": 0.26, "curtain_open": 0.38}
# South wall, right of the porch: the front window, wider than the east one, so the view from the yard (the title
# screen) sees into the room. Its curtains are loose props the game draws, as the east window's. The rod hangs
# low enough to stay clear of the fairy lights, whose lowest bulbs hang at about 2.28 m.
FRONT_WINDOW = {"center_x": 0.45, "width": 1.70, "sill_z": 1.05, "top_z": 2.14, "reveal": WALL_THICKNESS,
                "sill_out": 0.045, "rod_out": 0.10, "rod_rise": 0.10, "curtain_side": 0.24, "curtain_open": 0.34}
# Under the table: a woven wool rug, laid a little askew. Long side east-west.
RUG = {"center": (0.04, -0.03), "size": (3.10, 2.70), "rot_z_deg": 2.5, "thickness": 0.012, "fringe": (0.70, 0.63, 0.50)}
RUG_SMALL = {"center": (HALF_X - 1.28, -0.75), "size": (0.80, 1.50), "thickness": 0.010}    # in front of the couch
FLOOR_LAMP = {"position": (HALF_X - 0.36, 0.40), "height": 1.52, "energy": 0.35}

# --- The entry and the tea corner (the rebuild of 2026-12-20; both on the west wall) --------------
# South end, beside the door: a shoe bench under the coat rack, and north of them a slatted screen standing off the
# wall (`y`: its middle line, `length` from the wall) between the entry and the room.
BENCH = {"center_y": -HALF_Y + 0.95, "width": 1.10, "depth": 0.36, "height": 0.44}
COAT_RACK = {"center_y": -HALF_Y + 0.95, "width": 1.30, "z": 1.66}
SCREEN = {"y": -HALF_Y + 1.75, "length": 1.10, "thickness": 0.05, "height": 1.90}
# North end, in the corner: the counter with the sink and the cabinet for the tea above it.
COUNTER = {"center_y": HALF_Y - 0.78, "width": 1.50, "depth": 0.60, "top_z": 0.88}
# The tea things, in the counter's frame (`wall_matrix("west", center_y)`: x to the north, -y into the room), from the
# worktop up unless said otherwise. The kettle under the tap stands a little nearer than the water falls, so the water
# goes past its handle.
TEA = {
    "tap": (0.34, -0.252, 0.185), "kettle_sink": (0.34, -0.280, -0.146), "kettle_counter": (-0.07, -0.24, 0.0),
    "box_counter": (-0.13, -0.475, 0.0), "saucer": (0.655, -0.27), "cabinet": (-0.36, 0.74, 0.25, 0.52, 0.56),
    "mugs": [(-0.36, -0.25, 0.012, 40.0), (-0.33, -0.355, 0.012, -60.0), (-0.275, -0.135, 0.536, -80.0), (-0.17, -0.135, 0.536, -100.0)],
}

# --- Chest of drawers with the gramophone (west wall, under the posters) -------------------------
# The chest's frame is `wall_matrix("west", center_y)`: x along the wall (towards north), -y into the room,
# z up from the floor, the wall at y = 0. The chest stands `wall_gap` off the wall: the turntable's cord runs down
# there, between the chest's back and the skirting (1.8 cm deep), so the gap is wider than the two together.
# Drawer fronts from the top (bottom z, top z); each drawer slides `drawer_travel` out.
KOMODA = {"center_y": -1.15, "width": 1.20, "depth": 0.46, "height": 0.80, "legs": 0.08, "wall_gap": 0.04,
          "drawer_travel": 0.30, "drawer_fronts": [(0.555, 0.770), (0.325, 0.540), (0.095, 0.310)],
          "drawer_box": (1.08, 0.38, 0.15)}                        # inner width, depth, side height of a drawer
# The turntable stands on the chest. Its frame: the chest's axes, origin under the middle of its plinth at the
# chest's top (`at` is that point in the chest's frame). Feet, then the plinth (w, d, h). Positions of the parts
# are in this frame; the tonearm's angle is measured in its XY plane from +x, `arm_rest_deg` on its rest.
# `arm_height`: the arm's axis above the plinth top. The lid is hinged on the plinth's back edge; open, its top
# edge swings 7.7 cm back towards the wall, so the plinth's back stands 10.5 cm off it (the wall's rail is 3 cm deep).
TURNTABLE = {"at": (0.10, -0.285), "plinth": (0.46, 0.36, 0.085), "feet": 0.012,
             "platter_center": (-0.06, 0.005), "platter_radius": 0.150, "platter_thickness": 0.022, "mat": 0.003,
             "pivot": (0.165, 0.095), "arm_length": 0.232, "arm_rest_deg": -90.0, "arm_height": 0.046, "arm_lift": 0.007,
             "stylus_drop": 0.012, "deck": 0.002, "lid": (0.452, 0.352, 0.08), "lid_open_deg": 75.0,
             "button": (-0.180, -0.150), "speed": (-0.085, -0.163), "cue": (0.212, -0.050)}
# A record and its sleeve (m). Groove radii: the music starts at `music_in` and ends at `music_out`; the locked
# run-out groove is at `lock`; the stylus lands on the record anywhere inside `radius`.
RECORD = {"radius": 0.1515, "thickness": 0.002, "label_radius": 0.050, "sleeve": 0.315, "sleeve_thickness": 0.004}
GROOVES = {"music_in": 0.146, "music_out": 0.064, "lock": 0.054}
# A crate for the sleeves and a speaker, on the chest's top (centres in the chest's frame). The sleeves stand in
# the crate's slots from the front (low wall, towards the room) backwards, leaning back a little; the game puts them
# there. `floor` is the top of the crate's bottom board.
RECORD_TRAY = {"at": (-0.37, -0.265), "size": (0.34, 0.17, 0.11), "front": 0.055, "floor": 0.008,
               "first_slot": 0.035, "slot_gap": 0.042, "lean_deg": 7.0}
SPEAKER = {"at": (0.47, -0.265), "size": (0.17, 0.23, 0.30)}

# --- Sockets, plugs and the light switch ---------------------------------------------------------
# A wall socket (wall, along, z). An interactive one holds the plug of the device `id`: the plug comes out and
# lies on the floor under it. A fixed one is decoration with its plug always in.
SOCKETS: List[Dict[str, Any]] = [
    {"id": "gramophone", "wall": "west", "along": -0.40, "z": 0.30},
    # between the couch's arm (y 0.13) and the lamp's foot; further north the drawn-back curtain hangs over it
    {"id": "floor_lamp", "wall": "east", "along": 0.24, "z": 0.30},
    {"id": "neon", "wall": "north", "along": -1.42, "z": 0.30},
    {"id": "pc", "wall": "west", "along": 0.42, "z": 0.24, "fixed": True},
    # The arcade's cable runs east from under it to the cabinet, so its pulled plug lies west of it (`lie_along`).
    {"id": "arcade", "wall": "north", "along": ARCADE["center_x"] - 0.50, "z": 0.30, "lie_along": -0.075},
]
# How far along the wall from its socket a pulled plug lies (default; a socket may set "lie_along").
PLUG_LIE_ALONG = 0.075
# Where the cable leaves a plug, in the plug's (= its socket's) frame: 2.5 cm off the wall, 3.5 cm under the
# socket's middle. The cable from the floor ends there, with the plug in its socket and with it lying on the floor.
PLUG_CABLE = (0.0, -0.025, -0.035)
# The double switch by the door, on the latch side: the left rocker is the pendant lamp, the right the fairy lights.
LIGHT_SWITCH = {"wall": "south", "along": -1.27, "z": 1.12}
# The floor lamp has a pull cord hanging from its shade.
PULL_CORD = {"length": 0.20, "pull": 0.035}

# --- The world outside (`exterior.py`): Blender coordinates, metres ------------------------------
# The ground is flat (at `ground_z`, just under the floor) inside `flat_radius` and around the cottage and the
# village. The fence runs north-south at `fence_x` and east-west at `fence_y`, with a gate in line with the door.
EXTERIOR = {
    # The house stands on a stone plinth: the snow lies `-ground_z` under the floor.
    "ground_radius": 160.0, "ground_z": -0.24, "flat_radius": 13.0,
    "fence_x": 9.0, "fence_y": -11.0, "fence_north": 12.0, "fence_west": -10.0, "gate": (-2.0, 1.8),
    "lane_y": -16.5, "lamp_post": (-0.4, -12.0), "lamp_post_height": 3.9, "meter_box": (-0.62, -11.22),
    "snowman": (6.0, 2.6), "woodshed": (7.2, 5.6), "sled": (-0.8, -6.9),
    # The outhouse stands in the yard's north-east corner, its door towards the house (west).
    "outhouse": (6.8, 8.8), "outhouse_size": (1.15, 1.25, 2.20),
    "cottage": (36.0, 9.0), "village": (-6.0, -82.0), "village_hill": 11.0,
}
# Snow falls in these boxes (min x, min y, max x, max y): east of the window and south of the door.
SNOWFALL = [(4.8, -4.0, 16.0, 9.0), (-8.0, -15.0, 4.0, -6.0)]

# The hatch to the attic in the ceiling, between the middle beam and the north one (its middle, its size along x and y).
ATTIC_HATCH = {"position": (-1.4, 1.45), "size": (0.72, 0.84)}
# A chair at the desk, pushed aside to its south end (the player stands in front of the monitor).
PC_CHAIR = {"position": (-HALF_X + 0.94, DESK["center_y"] - 0.62), "rot_z_deg": -118.0}

# The masonry chimney: a square pillar in the south-east corner from the floor through the ceiling and the roof
# (`arena_engine` builds the same stack above the ceiling). `size`: its side; `chamfer`: how much of each side the
# face towards the room cuts off (the stove's flue enters that face square on); `flue_z`: where the flue enters.
CHIMNEY = {"size": 0.64, "chamfer": 0.30, "flue_z": 1.86}
CHIMNEY_CENTER = (HALF_X - CHIMNEY["size"] * 0.5, -HALF_Y + CHIMNEY["size"] * 0.5)

# Wood stove in the south-east corner in front of the chimney, turned to face the middle of the room.
STOVE = {
    "position": (HALF_X - 0.92, -HALF_Y + 0.92), "rot_z_deg": -135.0, "hearth": 1.56, "hearth_tiles": 4,
    # The body in the stove's own frame (x across, -y = front, z up from the hearth): outer size, the heights of
    # its parts, the wall thickness, and the door opening (half width, bottom, top).
    # 0.82 m to the top plate: a stove you bend to, not kneel at (the user, 2026-12-10: the 0.64 m one was too low).
    "width": 0.68, "depth": 0.50, "legs": 0.14, "floor_top": 0.30, "body_top": 0.78, "top_plate": 0.035, "wall": 0.025,
    "opening": (0.21, 0.30, 0.66),
    # The door: a slab hinged on its left edge (seen from the front), with a window; how far it swings open.
    "door": {"width": 0.46, "height": 0.40, "thickness": 0.022, "window": (0.33, 0.27), "open_deg": 112.0},
    "grate_z": 0.317,           # top of the grate's bars: the floor of the fire
    # The slotted grate in the firebox's floor, in the fire's frame: half width, front edge, back edge. The ash
    # falls through it into the drawer and the air comes up through it.
    "grate": (0.175, -0.19, 0.13),
}
_STOVE_FRONT = (-math.sqrt(0.5), math.sqrt(0.5))
HEARTH_TOP_Z = 0.03
# Firewood: split pieces standing in a basket next to the hearth; the
# chopping block with the axe stands by the south wall beyond the basket.
# All the split wood stands in the basket (the user, 2026-12-10); the basket is low so the pieces stick out of it.
LOG_BASKET = {"position": (HALF_X - STOVE["hearth"] - 0.335, -HALF_Y + 0.41), "floor_z": 0.025, "radius": 0.265, "inner": 0.25,
              "height": 0.22}
CHOPPING_BLOCK = {"position": (HALF_X - STOVE["hearth"] - 0.86, -HALF_Y + 0.30), "radius": 0.17, "height": 0.36}
FIRE_LIGHT = {
    # Well in front of the stove: a light close to its front would light the stove itself brighter than the room.
    "position": (STOVE["position"][0] + 0.85 * _STOVE_FRONT[0], STOVE["position"][1] + 0.85 * _STOVE_FRONT[1], 0.32),
    "color": FIRE,
    "energy": 0.9,              # Godot light energy at full fire
    "range": 5.5,
}
MOON_LIGHT = {"strength": 0.22, "direction": (-0.80, -0.22, -0.56)}      # W/m2 on a facing surface; from outside the window

# --- Camera shots for the look check (Blender coordinates) --------------------------------------
SHOTS: List[Dict[str, Any]] = [
    {"name": "01_from_door", "eye": (-1.95, -HALF_Y + 0.40, 1.62), "target": (0.5, 0.5, 1.0), "fov": 74.0},
    {"name": "02_seat_south", "eye": (0.0, -0.93, 1.19), "target": (0.0, 1.0, 0.90), "fov": 72.0},
    {"name": "03_table_top", "eye": (0.32, -0.70, 1.34), "target": (0.0, 0.02, 0.70), "fov": 55.0},
    {"name": "04_games_shelf", "eye": (-0.75, -0.55, 1.50), "target": (0.35, HALF_Y, 1.15), "fov": 62.0},
    {"name": "05_desk_wall", "eye": (1.3, -0.6, 1.50), "target": (-HALF_X, 0.9, 1.1), "fov": 62.0},
    {"name": "06_stove_corner", "eye": (-0.5, 0.35, 1.50), "target": (HALF_X - 0.6, -HALF_Y + 0.7, 0.95), "fov": 62.0},
    {"name": "07_window_couch", "eye": (-0.2, 1.1, 1.50), "target": (HALF_X, 0.2, 1.10), "fov": 66.0},
    {"name": "08_overview", "eye": (-HALF_X + 1.45, -HALF_Y + 0.35, 2.30), "target": (0.9, 0.5, 0.8), "fov": 80.0},
    {"name": "09_shelf_close", "eye": (0.0, HALF_Y - 2.0, 1.20), "target": (0.0, HALF_Y - 0.2, 0.84), "fov": 55.0},
    {"name": "10_stove_close", "eye": (STOVE["position"][0] - 0.83, STOVE["position"][1] + 0.53, 0.62),
     "target": (STOVE["position"][0], STOVE["position"][1], 0.47), "fov": 40.0},
    {"name": "11_pc_desk", "eye": (-HALF_X + 1.85, 0.55, 1.45), "target": (-HALF_X + 0.15, 1.10, 0.80), "fov": 60.0},
    {"name": "12_plant_corner", "eye": (-HALF_X + 2.30, 1.30, 1.50), "target": (PLANT["position"][0], PLANT["position"][1], 0.85), "fov": 62.0},
    {"name": "13_side_table", "eye": (HALF_X - 1.80, -0.95, 1.30), "target": (HALF_X - 0.35, -2.00, 0.55), "fov": 60.0},
    {"name": "14_komoda", "eye": (-HALF_X + 1.95, -0.75, 1.40), "target": (-HALF_X + 0.20, -1.15, 0.72), "fov": 58.0},
    {"name": "15_window_view", "eye": (HALF_X - 1.85, 1.05, 1.55), "target": (HALF_X + 4.6, 3.0, 1.55), "fov": 70.0},
    {"name": "16_switch_door", "eye": (-0.6, -HALF_Y + 2.1, 1.45), "target": (-1.75, -HALF_Y, 0.80), "fov": 62.0},
    # The rebuild of 2026-12-20: the chimney with the flue, the entry, the tea corner.
    {"name": "17_chimney", "eye": (HALF_X - 2.6, -HALF_Y + 2.2, 1.55), "target": (HALF_X - 0.45, -HALF_Y + 0.45, 1.55), "fov": 62.0},
    {"name": "18_entry", "eye": (-HALF_X + 2.9, -HALF_Y + 2.6, 1.55), "target": (-HALF_X + 0.3, -HALF_Y + 0.9, 0.95), "fov": 66.0},
    {"name": "19_tea_corner", "eye": (-HALF_X + 2.6, HALF_Y - 2.6, 1.55), "target": (-HALF_X + 0.3, HALF_Y - 0.8, 1.10), "fov": 62.0},
    {"name": "20_hearth", "eye": (HALF_X - 2.5, -HALF_Y + 3.0, 1.35), "target": (HALF_X - 0.3, -HALF_Y + 1.0, 0.60), "fov": 62.0},
    {"name": "21_hatch", "eye": (-0.2, 0.2, 1.25), "target": (ATTIC_HATCH["position"][0], ATTIC_HATCH["position"][1], HEIGHT), "fov": 60.0},
    {"name": "22_coat_rack", "eye": (-HALF_X + 2.1, -HALF_Y + 1.0, 1.50), "target": (-HALF_X, -HALF_Y + 0.95, 1.15), "fov": 66.0},
    {"name": "23_tea_close", "eye": (-HALF_X + 2.0, HALF_Y - 0.85, 1.50), "target": (-HALF_X, HALF_Y - 0.78, 1.15), "fov": 62.0},
    {"name": "24_boots", "eye": (-HALF_X + 1.6, -HALF_Y + 1.5, 1.30), "target": (-HALF_X + 0.6, -HALF_Y + 0.1, 0.25), "fov": 60.0},
]

SPAWN = {"position": (DOOR["center_x"], -HALF_Y + 0.8, 0.0), "facing": (0.5, 1.0, 0.0)}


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


def chimney_outline() -> List[Tuple[float, float]]:
    """The chimney's faces towards the room as a line of (x, y) points, left to right as the room sees them: its
    north face from the east wall, the slanted face, its west face down to the south wall."""
    s, c = CHIMNEY["size"], CHIMNEY["chamfer"]
    return [(HALF_X, -HALF_Y + s), (HALF_X - s + c, -HALF_Y + s), (HALF_X - s, -HALF_Y + s - c), (HALF_X - s, -HALF_Y)]


def chimney_face() -> Tuple[float, float]:
    """The middle of the chimney's slanted face (x, y): the stove's flue enters there."""
    s, c = CHIMNEY["size"], CHIMNEY["chamfer"]
    return (HALF_X - s + c * 0.5, -HALF_Y + s - c * 0.5)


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


def export_devices(devices: Dict[str, Any], exterior: Dict[str, Any], plinth_top: float) -> Dict[str, Any]:
    """Devices (prop meshes with named poses), the sockets, the turntable's numbers and the world outside, for
    the game. Positions of the turntable's parts are in its own frame in Godot terms (x, z, -y of Blender's)."""
    t = TURNTABLE

    def local(x: float, y: float, z: float) -> List[float]:
        return to_godot((x, y, z))

    return {
        "devices": [{"id": d["id"], "mesh": d["mesh"], "states": {name: matrix_to_godot(m) for name, m in d["states"].items()}}
                    for d in devices["devices"]],
        "sockets": [{"id": s["id"], "plug": s["plug"], "riser": s["riser"], "riser_length": round(s["riser_length"], 4),
                     "center": to_godot(s["center"])} for s in devices["sockets"]],
        "plug_cable": to_godot(PLUG_CABLE),
        "anchors": {name: matrix_to_godot(m) for name, m in devices["anchors"].items()},
        "komoda": {"size": [KOMODA["width"], KOMODA["height"], KOMODA["depth"]], "drawer_fronts": KOMODA["drawer_fronts"],
                   "drawer_box": list(KOMODA["drawer_box"]), "wall_gap": KOMODA["wall_gap"]},
        "turntable": {
            "deck": round(plinth_top, 4), "plinth": list(t["plinth"]), "platter": local(t["platter_center"][0], t["platter_center"][1], plinth_top),
            "platter_radius": t["platter_radius"], "record_bottom": round(plinth_top + t["platter_thickness"] + t["mat"], 4),
            "pivot": local(t["pivot"][0], t["pivot"][1], plinth_top + t["arm_height"]), "arm_length": t["arm_length"],
            "arm_rest_deg": t["arm_rest_deg"], "arm_lift": t["arm_lift"], "stylus_drop": t["stylus_drop"], "lid": list(t["lid"]),
            "button": local(t["button"][0], t["button"][1], plinth_top), "speed": local(t["speed"][0], t["speed"][1], plinth_top),
            "cue": local(t["cue"][0], t["cue"][1], plinth_top), "record": RECORD, "grooves": GROOVES,
            "tray": {"size": list(RECORD_TRAY["size"]), "floor": RECORD_TRAY["floor"], "first_slot": RECORD_TRAY["first_slot"],
                     "slot_gap": RECORD_TRAY["slot_gap"], "lean_deg": RECORD_TRAY["lean_deg"], "front": RECORD_TRAY["front"]},
            # What stands round the turntable, in its frame (the record is carried past these): the speaker's box
            # (centre, size x, up, depth), the wall behind (its z) and the panelling's rail on it (how far it
            # stands off the wall, its lower and upper edge above the chest's top).
            "speaker_box": {"center": local(SPEAKER["at"][0] - t["at"][0], SPEAKER["at"][1] - t["at"][1], SPEAKER["size"][2] * 0.5),
                            "size": [SPEAKER["size"][0], SPEAKER["size"][2], SPEAKER["size"][1]]},
            "wall_z": round(t["at"][1], 4),
            "rail": {"depth": RAIL[1], "bottom": round(WAINSCOT_Z - RAIL[0] * 0.5 - KOMODA["height"], 4),
                     "top": round(WAINSCOT_Z + RAIL[0] * 0.5 - KOMODA["height"], 4)},
            "lid_open_deg": t["lid_open_deg"],
        },
        "speaker": to_godot(_speaker_point()),
        "light_switch": {"center": to_godot(wall_point(LIGHT_SWITCH["wall"], LIGHT_SWITCH["along"], LIGHT_SWITCH["z"], 0.01)),
                         "normal": to_godot(wall_normal(LIGHT_SWITCH["wall"]))},
        "floor_lamp": {"position": to_godot((FLOOR_LAMP["position"][0], FLOOR_LAMP["position"][1], 0.0)), "height": FLOOR_LAMP["height"]},
        "neon": {"center": to_godot(wall_point(NEON_SIGNS[0]["wall"], NEON_SIGNS[0]["along"], NEON_SIGNS[0]["z"], 0.06)),
                 "normal": to_godot(wall_normal(NEON_SIGNS[0]["wall"]))},
        "exterior": {**exterior, "snowfall": [[to_godot((a, b, 0.0)), to_godot((c, d, 0.0))] for a, b, c, d in SNOWFALL],
                     "moon_direction": to_godot(MOON_LIGHT["direction"])},
    }


def _speaker_point() -> Tuple[float, float, float]:
    """The middle of the speaker's cloth front (world, Blender)."""
    sp = SPEAKER
    along = KOMODA["center_y"] + sp["at"][0]
    return wall_point("west", along, KOMODA["height"] + sp["size"][2] * 0.5, -sp["at"][1] + sp["size"][1] * 0.5)


def export_dict(fill_lights: List[Dict[str, Any]], lightmap: Dict[str, Any], loose: Dict[str, Any],
                stations: Dict[str, Any] = None) -> Dict[str, Any]:
    """Everything the Godot scene needs besides the meshes and textures (Godot coordinates)."""
    seats = []
    for name in SEAT_ANGLES:
        pos = seat_position(name)
        seats.append({"id": name, "position": to_godot(pos), "facing": to_godot((-pos[0], -pos[1], 0.0))})
    return {
        "room": {"half_x": HALF_X, "half_z": HALF_Y, "height": HEIGHT, "wall": WALL_THICKNESS},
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
        "fixtures": [{**{k: v for k, v in fixture.items() if k != "matrix"}, "transform": matrix_to_godot(fixture["matrix"])}
                     for fixture in loose.get("fixtures", [])],
        "curtains": {
            "closed_scale": (WINDOW["width"] * 0.5 + WINDOW["curtain_side"] + 0.02) / WINDOW["curtain_open"],
            "panels": [{"id": c["id"], "mesh": c["mesh"], "transform": matrix_to_godot(c["matrix"])} for c in loose["curtains"]],
        },
        "front_curtains": {
            "closed_scale": (FRONT_WINDOW["width"] * 0.5 + FRONT_WINDOW["curtain_side"] + 0.02) / FRONT_WINDOW["curtain_open"],
            "panels": [{"id": c["id"], "mesh": c["mesh"], "transform": matrix_to_godot(c["matrix"])} for c in loose.get("front_curtains", [])],
        },
        "door": {
            "center": to_godot(wall_point("south", DOOR["center_x"], 0.0, 0.0)),
            "inward": to_godot(wall_normal("south")), "width": DOOR["width"], "height": DOOR["height"],
            "open_deg": DOOR["open_deg"], "porch_depth": DOOR["reveal"] + DOOR["porch"][1],
            "porch_width": DOOR["porch"][0], "steps_run": DOOR["step_run"] * (DOOR["step_treads"] + 1),
            "ground_y": EXTERIOR["ground_z"],
            "mesh": loose["door"]["mesh"], "transform": matrix_to_godot(loose["door"]["matrix"]),
        },
        "window": {
            "center": to_godot(wall_point("east", WINDOW["center_y"], (WINDOW["sill_z"] + WINDOW["top_z"]) * 0.5, 0.0)),
            "normal": to_godot(wall_normal("east")), "width": WINDOW["width"], "height": WINDOW["top_z"] - WINDOW["sill_z"],
        },
        "front_window": {
            "center": to_godot(wall_point("south", FRONT_WINDOW["center_x"], (FRONT_WINDOW["sill_z"] + FRONT_WINDOW["top_z"]) * 0.5, 0.0)),
            "normal": to_godot(wall_normal("south")), "width": FRONT_WINDOW["width"],
            "height": FRONT_WINDOW["top_z"] - FRONT_WINDOW["sill_z"],
        },
        "stove": {
            "position": to_godot((STOVE["position"][0], STOVE["position"][1], HEARTH_TOP_Z + 0.42)),
            "front": to_godot((_STOVE_FRONT[0], _STOVE_FRONT[1], 0.0)), "size": [0.78, 0.90, 0.60],
            # The door opening, in the firebox's frame (anchor "stove_firebox": x across, -y = front, z up from
            # the grate): half width, bottom, top, and how far in front of the frame's origin it lies.
            "opening": [STOVE["opening"][0], STOVE["opening"][1] - STOVE["grate_z"], STOVE["opening"][2] - STOVE["grate_z"],
                        STOVE["depth"] * 0.5],
            "inside": [STOVE["width"] * 0.5 - STOVE["wall"], STOVE["depth"] * 0.5 - STOVE["wall"], STOVE["body_top"] - STOVE["grate_z"]],
        },
        "shelf": {"center": to_godot(wall_point("north", SHELF["center_x"], SHELF["height"] * 0.5, SHELF["depth"] * 0.5))},
        "atlas_rects": {k: [v[0] / ATLAS_SIZE, v[1] / ATLAS_SIZE, v[2] / ATLAS_SIZE, v[3] / ATLAS_SIZE] for k, v in ATLAS_RECTS.items()},
        "shots": [{"name": s["name"], "eye": to_godot(s["eye"]), "target": to_godot(s["target"]), "fov": s["fov"]} for s in SHOTS],
        **(stations or {}),
    }
