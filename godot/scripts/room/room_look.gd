class_name RoomLook
extends RefCounted
## Look of the clubhouse on the Godot side (pure data): materials by name, light and atmosphere levels.
## Geometry, light positions and the lightmaps come from the Blender build (`assets/room/`).

const TEXTURE_DIR: String = "res://assets/room/textures/"

## Lit materials (shader `room_lit`): texture set name or single albedo file, plus scalar tweaks.
const LIT: Dictionary[String, Dictionary] = {
	"M_WallPlanks": {"set": "wall", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.4},
	"M_FloorPlanks": {"set": "floor", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.5},
	"M_Wood": {"set": "wood", "normal_scale": 0.8, "roughness_scale": 1.0, "specular": 0.45},
	"M_TableTop": {"set": "table", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.5},
	"M_Poster": {"albedo": "atlas.png", "roughness_scale": 0.85, "specular": 0.3},
	"M_Wallpaper": {"set": "wallpaper", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.25},
	"M_Rug": {"set": "rug", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.12},
	"M_RugSmall": {"set": "runner", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.12},
	"M_Fabric": {"set": "fabric", "normal_scale": 1.0, "roughness_scale": 1.0, "specular": 0.18},
	"M_Iron": {"roughness_scale": 0.55, "specular": 0.5},
	"M_Paint": {"roughness_scale": 0.82, "specular": 0.35},
	"M_Gloss": {"roughness_scale": 0.30, "specular": 0.5},
}

## Unlit materials (shader `room_unlit`): energy, optional texture, `key` = follows the pendant lamp,
## `fire` = follows the stove fire, `flames` = drawn by the fire shader (`room_fire`), `light` = follows that
## switchable light (`ClubhouseRoom.set_light_level`), `off` = its share of the energy when that light is off.
const UNLIT: Dictionary[String, Dictionary] = {
	"M_EmitNeon": {"energy": 3.4, "light": "neon", "off": 0.035},
	"M_EmitBulb": {"energy": 5.0},
	"M_EmitFairy": {"energy": 5.0, "light": "fairy", "off": 0.02},
	"M_EmitKey": {"energy": 1.5, "key": true},
	"M_Screen": {"energy": 1.5, "texture": "atlas.png"},
	## The arcade's marquee (atlas) and its neon edge, coin slot and button rings (vertex colour): out when unplugged.
	"M_EmitArcade": {"energy": 1.9, "texture": "atlas.png", "light": "arcade", "off": 0.0},
	"M_EmitArcadeEdge": {"energy": 1.5, "light": "arcade", "off": 0.06},
	## The live screens of the arcade and the PC (UV 0..1): the game puts their pictures on them; until then
	## they show their vertex colour (a dim screen).
	"M_ScreenLive": {"energy": 1.0},
	# off: an unlit fabric shade; at 0.05 it still read as a lit lamp in the dark room (lookdev 2026-12-06)
	"M_EmitShade": {"energy": 1.25, "light": "floor_lamp", "off": 0.015},
	"M_EmitFire": {"energy": 0.95, "fire": true, "flames": true},
	"M_Backdrop": {"energy": 0.6, "texture": "atlas.png"},
	"M_Wire": {"energy": 1.0},
}

## The world outside (shaders `exterior`, `exterior_glow`, `exterior_add`): its moonlight is in the vertex colours.
const EXTERIOR: Dictionary[String, Dictionary] = {
	"M_Exterior": {"shader": "exterior", "energy": 0.62},
	"M_ExteriorGlow": {"shader": "exterior_glow", "energy": 3.2},
	"M_ExteriorAdd": {"shader": "exterior_add", "energy": 1.0},
}
## Night haze: the exterior fades into it with distance; it is also the sky's colour at the horizon.
const HAZE_COLOR: Color = Color(0.050, 0.068, 0.115)
const SKY_ZENITH: Color = Color(0.006, 0.010, 0.026)
const SKY_ENERGY: float = 0.75

## Switchable lights besides the pendant lamp (`ClubhouseRoom.set_light_level`): their lightmap (shader uniform),
## the fill light that follows them (room.json id) and their share of the flat ambient for characters and props.
const LIGHTS: Dictionary[String, Dictionary] = {
	"fairy": {"uniform": "fairy_energy", "fill": "", "ambient": 0.30},
	"floor_lamp": {"uniform": "floor_energy", "fill": "floor_lamp", "ambient": 0.10},
	"neon": {"uniform": "neon_energy", "fill": "klubovna", "ambient": 0.05},
	"arcade": {"uniform": "arcade_energy", "fill": "arcade", "ambient": 0.02},
}
## The pendant lamp's share of the flat ambient.
const PENDANT_AMBIENT: float = 0.40

## Materials of loose props (not lightmapped, lit like the characters): texture set and roughness.
const DYNAMIC: Dictionary[String, Dictionary] = {
	"M_Wood": {"set": "wood", "normal_scale": 0.8, "specular": 0.35},
	"M_WallPlanks": {"set": "wall", "normal_scale": 0.9, "specular": 0.32},
	"M_Fabric": {"set": "fabric", "double_sided": true, "normal_scale": 0.40, "specular": 0.08},
	"M_Paint": {"roughness": 0.84, "specular": 0.25},
	"M_Gloss": {"roughness": 0.30, "specular": 0.45},
	"M_Iron": {"roughness": 0.55, "specular": 0.42},
	"M_Glass": {"roughness": 0.12, "alpha": 0.42, "double_sided": true},
}

## Nodes of `clubhouse.glb` that the player and thrown things collide with.
const COLLIDERS: PackedStringArray = ["Room_Shell", "Room_Furniture", "Room_Detail"]
## Loose props are separate nodes of the model with this prefix (see `blender/scripts/room_engine/props.py`).
const PROP_PREFIX: String = "Room_Prop_"

## Nodes of `clubhouse.glb` that cast shadows from the pendant lamp.
const SHADOW_CASTERS: PackedStringArray = ["Room_Furniture", "Room_Detail"]

const EXPOSURE: float = 2.2
## The baked light: of the moon, of the lamps that can be switched (`LIGHTS`), of the lamp over the table, of the fire.
const BASE_LIGHTMAP_ENERGY: float = 0.75
const LAMPS_LIGHTMAP_ENERGY: float = 1.2
const KEY_LIGHTMAP_ENERGY: float = 2.3
const FIRE_LIGHTMAP_ENERGY: float = 1.6
## The lamps' light bounced about the whole room: an even light in the corners the bake leaves nearly black (linear,
## before albedo), and how much of it comes with each lamp.
const LAMPS_FILL: Color = Color(0.090, 0.072, 0.052)
const LAMPS_FILL_SHARE: Dictionary[String, float] = {"pendant": 0.5, "fairy": 0.3, "floor_lamp": 0.2}
## The fire's brightness wanders by this fraction around its level.
const FIRE_FLICKER: float = 0.22
## Flat fill for things that are not lightmapped (characters, loose props): with all lamps on, what of it reaches out into
## the yard, and what always stays (moonlight, screens).
const AMBIENT_COLOR: Color = Color(1.0, 0.76, 0.52)
const AMBIENT_ENERGY: float = 0.155
const AMBIENT_OUTSIDE: float = 0.6
const AMBIENT_STEADY_ENERGY: float = 0.014
## How much a light keeps the eyes from getting used to the dark (`ClubhouseRoom.darkness`).
const SHARE_AGAINST_DARK: Dictionary[String, float] = {"pendant": 1.0, "floor_lamp": 0.9, "fairy": 0.7, "neon": 0.35}
const FIRE_AGAINST_DARK: float = 0.35
## With the eyes used to the dark (`ClubhouseRoom.set_dark_eyes`): so much more of the moonlight and of the flat fill.
const DARK_EYES_MOONLIGHT: float = 2.6
const DARK_EYES_AMBIENT: float = 2.2
## ... and this much light on walls and floor where the baked moonlight does not reach at all (linear, before albedo).
const DARK_EYES_FILL: Color = Color(0.034, 0.042, 0.062)
const FILL_LIGHT_SCALE: float = 0.45
const PENDANT_BOUNCE_ENERGY: float = 0.30
const BACKGROUND_COLOR: Color = Color(0.01, 0.008, 0.006)
const GLOW_INTENSITY: float = 0.40
const GLOW_BLOOM: float = 0.0
const GLOW_THRESHOLD: float = 1.5
const KEY_SHADOW_BLUR: float = 3.0
const KEY_ANGLE_ATTENUATION: float = 1.55
