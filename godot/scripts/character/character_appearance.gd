class_name CharacterAppearance
extends Resource
## Datový model pro modulární vzhled postavy v projektu Klubovna.
## Čistě datová vrstva (Resource) bez vazby na 3D uzly, připravená na ukládání
## i budoucí síťovou synchronizaci v multiplayeru.

const DEFAULT_DISPLAY_NAME: String = "Nováček"
const DEFAULT_SKIN_COLOR: Color = Color(0.89, 0.69, 0.56, 1.0)
const DEFAULT_ARCHETYPE_ID: String = "hero"
const DEFAULT_BOTTOMS_ID: String = "sweatpants_relaxed"
const DEFAULT_SHOES_ID: String = "sneakers_chunky"
const DEFAULT_HOODIE_ID: String = "hoodie_basic"
const DEFAULT_HOODIE_COLOR: Color = Color(0.34, 0.37, 0.42, 1.0)
const DEFAULT_HOODIE_ACCENT_COLOR: Color = Color(0.64, 0.65, 0.66, 1.0)
const DEFAULT_PANTS_COLOR: Color = Color(0.21, 0.21, 0.22, 1.0)
const DEFAULT_SHOE_PRIMARY_COLOR: Color = Color(0.37, 0.38, 0.39, 1.0)
const DEFAULT_SHOE_SOLE_COLOR: Color = Color(0.84, 0.82, 0.76, 1.0)
const DEFAULT_HAT_ID: String = "cap_classic"
const DEFAULT_HAT_COLOR_PRIMARY: Color = Color(0.85, 0.84, 0.80, 1.0)
const DEFAULT_HAT_COLOR_SECONDARY: Color = Color(0.27, 0.29, 0.33, 1.0)
const DEFAULT_HAIR_ID: String = "hair_short_cap"
const DEFAULT_HAIR_COLOR: Color = Color(0.35, 0.22, 0.14, 1.0)
const DEFAULT_GLASSES_ID: String = "none"
const DEFAULT_GLASSES_COLOR: Color = Color(0.10, 0.10, 0.11, 1.0)
const DEFAULT_EYE_SCALE: float = 1.0
const DEFAULT_BROW_THICKNESS: float = 1.0

const MIN_FEATURE_SCALE: float = 0.5
const MAX_FEATURE_SCALE: float = 1.5

@export var display_name: String = DEFAULT_DISPLAY_NAME
@export var skin_color: Color = DEFAULT_SKIN_COLOR

## Archetype of a modular character (ids from the part catalog): body type, head shape, facial features.
@export_group("Archetype")
@export var body_type: String = DEFAULT_ARCHETYPE_ID
@export var head_shape: String = DEFAULT_ARCHETYPE_ID
@export var face_id: String = DEFAULT_ARCHETYPE_ID
## Age in years, one of CharacterAge.STEPS: height, head size, posture, pace, wrinkles and brows follow it.
@export_enum("15:15", "25:25", "40:40", "60:60", "80:80") var age: int = CharacterAge.DEFAULT_AGE

## Part ids of the catalog slots "top", "bottoms" and "shoes". The top keeps its first name, `hoodie_id`
## (and `hoodie_color` / `hoodie_accent_color`), so saved characters stay readable.
@export_group("Clothing")
@export var hoodie_id: String = DEFAULT_HOODIE_ID
@export var bottoms_id: String = DEFAULT_BOTTOMS_ID
@export var shoes_id: String = DEFAULT_SHOES_ID
@export var hoodie_color: Color = DEFAULT_HOODIE_COLOR
@export var hoodie_accent_color: Color = DEFAULT_HOODIE_ACCENT_COLOR
@export var pants_color: Color = DEFAULT_PANTS_COLOR
@export var shoe_primary_color: Color = DEFAULT_SHOE_PRIMARY_COLOR
@export var shoe_sole_color: Color = DEFAULT_SHOE_SOLE_COLOR

@export_group("Headwear & Accessories")
@export_enum("none", "cap_classic", "beanie") var hat_id: String = DEFAULT_HAT_ID
@export var hat_color_primary: Color = DEFAULT_HAT_COLOR_PRIMARY
@export var hat_color_secondary: Color = DEFAULT_HAT_COLOR_SECONDARY
@export_enum("bald", "hair_short_cap", "hair_short", "hair_fringe", "hair_curly", "hair_bob", "hair_ponytail",
		"hair_bun", "hair_receding", "hair_horseshoe") var hair_id: String = DEFAULT_HAIR_ID
@export var hair_color: Color = DEFAULT_HAIR_COLOR
@export_enum("none", "glasses_round") var glasses_id: String = DEFAULT_GLASSES_ID
@export var glasses_color: Color = DEFAULT_GLASSES_COLOR

@export_group("Face Proportions")
@export_range(0.5, 1.5, 0.01) var eye_scale: float = DEFAULT_EYE_SCALE
@export_range(0.5, 1.5, 0.01) var brow_thickness: float = DEFAULT_BROW_THICKNESS
## Calmer brows: 0 = the brows as modelled (slanting into a frown), 1 = nearly level and a little higher.
@export_range(0.0, 1.0, 0.01) var brow_relax: float = 0.0
## Upper eyelashes: a dark line on the upper edge of each eye.
@export var lashes: bool = false


func to_dict() -> Dictionary:
	return {
		"display_name": display_name,
		"skin_color": _color_to_array(skin_color),
		"body_type": body_type,
		"head_shape": head_shape,
		"face_id": face_id,
		"age": age,
		"hoodie_id": hoodie_id,
		"bottoms_id": bottoms_id,
		"shoes_id": shoes_id,
		"hoodie_color": _color_to_array(hoodie_color),
		"hoodie_accent_color": _color_to_array(hoodie_accent_color),
		"pants_color": _color_to_array(pants_color),
		"shoe_primary_color": _color_to_array(shoe_primary_color),
		"shoe_sole_color": _color_to_array(shoe_sole_color),
		"hat_id": hat_id,
		"hat_color_primary": _color_to_array(hat_color_primary),
		"hat_color_secondary": _color_to_array(hat_color_secondary),
		"hair_id": hair_id,
		"hair_color": _color_to_array(hair_color),
		"glasses_id": glasses_id,
		"glasses_color": _color_to_array(glasses_color),
		"eye_scale": eye_scale,
		"brow_thickness": brow_thickness,
		"brow_relax": brow_relax,
		"lashes": lashes,
	}


static func from_dict(data: Dictionary) -> CharacterAppearance:
	var appearance: CharacterAppearance = new()
	appearance.display_name = _parse_string(data.get("display_name", DEFAULT_DISPLAY_NAME), DEFAULT_DISPLAY_NAME)
	appearance.skin_color = _parse_color(data.get("skin_color", DEFAULT_SKIN_COLOR), DEFAULT_SKIN_COLOR)
	appearance.body_type = _parse_string(data.get("body_type", DEFAULT_ARCHETYPE_ID), DEFAULT_ARCHETYPE_ID)
	appearance.head_shape = _parse_string(data.get("head_shape", DEFAULT_ARCHETYPE_ID), DEFAULT_ARCHETYPE_ID)
	appearance.face_id = _parse_string(data.get("face_id", DEFAULT_ARCHETYPE_ID), DEFAULT_ARCHETYPE_ID)
	appearance.age = CharacterAge.snap(roundi(_parse_float(data.get("age", CharacterAge.DEFAULT_AGE), CharacterAge.DEFAULT_AGE)))
	appearance.hoodie_id = _parse_string(data.get("hoodie_id", DEFAULT_HOODIE_ID), DEFAULT_HOODIE_ID)
	appearance.bottoms_id = _parse_string(data.get("bottoms_id", DEFAULT_BOTTOMS_ID), DEFAULT_BOTTOMS_ID)
	appearance.shoes_id = _parse_string(data.get("shoes_id", DEFAULT_SHOES_ID), DEFAULT_SHOES_ID)
	appearance.hoodie_color = _parse_color(data.get("hoodie_color", DEFAULT_HOODIE_COLOR), DEFAULT_HOODIE_COLOR)
	appearance.hoodie_accent_color = _parse_color(
		data.get("hoodie_accent_color", DEFAULT_HOODIE_ACCENT_COLOR),
		DEFAULT_HOODIE_ACCENT_COLOR
	)
	appearance.pants_color = _parse_color(data.get("pants_color", DEFAULT_PANTS_COLOR), DEFAULT_PANTS_COLOR)
	appearance.shoe_primary_color = _parse_color(
		data.get("shoe_primary_color", DEFAULT_SHOE_PRIMARY_COLOR),
		DEFAULT_SHOE_PRIMARY_COLOR
	)
	appearance.shoe_sole_color = _parse_color(
		data.get("shoe_sole_color", DEFAULT_SHOE_SOLE_COLOR),
		DEFAULT_SHOE_SOLE_COLOR
	)
	appearance.hat_id = _parse_string(data.get("hat_id", DEFAULT_HAT_ID), DEFAULT_HAT_ID)
	appearance.hat_color_primary = _parse_color(
		data.get("hat_color_primary", DEFAULT_HAT_COLOR_PRIMARY),
		DEFAULT_HAT_COLOR_PRIMARY
	)
	appearance.hat_color_secondary = _parse_color(
		data.get("hat_color_secondary", DEFAULT_HAT_COLOR_SECONDARY),
		DEFAULT_HAT_COLOR_SECONDARY
	)
	appearance.hair_id = _parse_string(data.get("hair_id", DEFAULT_HAIR_ID), DEFAULT_HAIR_ID)
	appearance.hair_color = _parse_color(data.get("hair_color", DEFAULT_HAIR_COLOR), DEFAULT_HAIR_COLOR)
	appearance.glasses_id = _parse_string(data.get("glasses_id", DEFAULT_GLASSES_ID), DEFAULT_GLASSES_ID)
	appearance.glasses_color = _parse_color(
		data.get("glasses_color", DEFAULT_GLASSES_COLOR),
		DEFAULT_GLASSES_COLOR
	)
	appearance.eye_scale = clampf(
		_parse_float(data.get("eye_scale", DEFAULT_EYE_SCALE), DEFAULT_EYE_SCALE),
		MIN_FEATURE_SCALE,
		MAX_FEATURE_SCALE
	)
	appearance.brow_thickness = clampf(
		_parse_float(data.get("brow_thickness", DEFAULT_BROW_THICKNESS), DEFAULT_BROW_THICKNESS),
		MIN_FEATURE_SCALE,
		MAX_FEATURE_SCALE
	)
	appearance.brow_relax = clampf(_parse_float(data.get("brow_relax", 0.0), 0.0), 0.0, 1.0)
	appearance.lashes = _parse_bool(data.get("lashes", false), false)
	return appearance


static func _color_to_array(color: Color) -> Array[float]:
	var values: Array[float] = [color.r, color.g, color.b, color.a]
	return values


static func _parse_string(value: Variant, fallback: String) -> String:
	if value is String:
		return value
	if value is StringName:
		return String(value)
	return fallback


static func _parse_bool(value: Variant, fallback: bool) -> bool:
	if value is bool:
		var bool_val: bool = value
		return bool_val
	if value is int:
		var int_val: int = value
		return int_val != 0
	return fallback


static func _parse_float(value: Variant, fallback: float) -> float:
	if value is float:
		var float_val: float = value
		return float_val if is_finite(float_val) else fallback
	if value is int:
		return float(value)
	return fallback


static func _parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String:
		var html_str: String = value
		if Color.html_is_valid(html_str):
			return Color.html(html_str)
		return fallback
	if value is Array:
		var arr: Array = value
		if arr.size() >= 3:
			var r: float = _parse_float(arr[0], fallback.r)
			var g: float = _parse_float(arr[1], fallback.g)
			var b: float = _parse_float(arr[2], fallback.b)
			var a: float = _parse_float(arr[3], 1.0) if arr.size() >= 4 else 1.0
			return Color(r, g, b, a)
	if value is PackedFloat32Array:
		var packed: PackedFloat32Array = value
		if packed.size() >= 3:
			var a_val: float = packed[3] if packed.size() >= 4 else 1.0
			return Color(packed[0], packed[1], packed[2], a_val)
	return fallback
