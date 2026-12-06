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
## `fire` = follows the stove fire, `flames` = drawn by the fire shader (`room_fire`).
const UNLIT: Dictionary[String, Dictionary] = {
	"M_EmitNeon": {"energy": 3.4},
	"M_EmitBulb": {"energy": 5.0},
	"M_EmitKey": {"energy": 1.5, "key": true},
	"M_Screen": {"energy": 1.5, "texture": "atlas.png"},
	## The live screens of the arcade and the PC (UV 0..1): the game puts their pictures on them; until then
	## they show their vertex colour (a dim screen).
	"M_ScreenLive": {"energy": 1.0},
	"M_EmitShade": {"energy": 1.25},
	"M_EmitFire": {"energy": 0.95, "fire": true, "flames": true},
	"M_Backdrop": {"energy": 0.6, "texture": "atlas.png"},
	"M_Wire": {"energy": 1.0},
}

## Materials of loose props (not lightmapped, lit like the characters): texture set and roughness.
const DYNAMIC: Dictionary[String, Dictionary] = {
	"M_Wood": {"set": "wood"},
	"M_WallPlanks": {"set": "wall"},
	"M_Fabric": {"set": "fabric", "double_sided": true},
	"M_Paint": {"roughness": 0.82},
	"M_Gloss": {"roughness": 0.30},
}

## Nodes of `clubhouse.glb` that the player and thrown things collide with.
const COLLIDERS: PackedStringArray = ["Room_Shell", "Room_Furniture", "Room_Detail"]
## Loose props are separate nodes of the model with this prefix (see `blender/scripts/room_engine/props.py`).
const PROP_PREFIX: String = "Room_Prop_"

## Nodes of `clubhouse.glb` that cast shadows from the pendant lamp.
const SHADOW_CASTERS: PackedStringArray = ["Room_Furniture", "Room_Detail"]

const EXPOSURE: float = 2.2
const BASE_LIGHTMAP_ENERGY: float = 0.75
const KEY_LIGHTMAP_ENERGY: float = 1.0
const FIRE_LIGHTMAP_ENERGY: float = 1.3
## The fire's brightness wanders by this fraction around its level.
const FIRE_FLICKER: float = 0.22
## Flat fill for things that are not lightmapped (characters, loose props).
const AMBIENT_COLOR: Color = Color(1.0, 0.76, 0.52)
const AMBIENT_ENERGY: float = 0.14
const FILL_LIGHT_SCALE: float = 0.6
const BACKGROUND_COLOR: Color = Color(0.01, 0.008, 0.006)
const GLOW_INTENSITY: float = 0.40
const GLOW_BLOOM: float = 0.0
const GLOW_THRESHOLD: float = 1.5
const KEY_SHADOW_BLUR: float = 1.2
const KEY_ANGLE_ATTENUATION: float = 0.7
