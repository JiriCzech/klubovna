class_name CharacterZombie
extends RefCounted
## Any character as one of the dead: grey-green mottled skin with bruises and veins, dull yellowed eyes, darkened
## hair, clothes dirty, bloody and torn (painted holes that show grey flesh, `shaders/zombie_overlay.gdshader`).
## Works on the rig's own material instances, so the appearance (body, face, outfit, colours) stays the character's:
## the friend who falls and rises is still recognisable.
##
## `apply(rig, decay, seed)`: decay 0 = alive (nothing changes), 1 = long dead. Calling it again with another decay
## (a friend turning) starts from the living colours each time.

const OVERLAY_SHADER: Shader = preload("res://shaders/zombie_overlay.gdshader")
const DEAD_SKIN: Color = Color(0.56, 0.60, 0.50)
const DEAD_SKIN_SHARE: float = 0.78
const DEAD_SKIN_DARKEN: float = 0.18
const DEAD_EYE_WHITE: Color = Color(0.70, 0.66, 0.48)
const DEAD_PUPIL: Color = Color(0.62, 0.64, 0.60)
const CLOTH_DIRT: Color = Color(0.30, 0.27, 0.22)
const CLOTH_DIRT_SHARE: float = 0.30
const CLOTH_DARKEN: float = 0.22
const HAIR_DARKEN: float = 0.25
const META_BASE: StringName = &"zombie_living_color"
const META_OVERLAY: StringName = &"zombie_overlay"
const SKIN_NAMES: Array[StringName] = [&"Mat_Skin", &"Mat_Wrinkle", &"Mat_MouthInner"]
const EYE_WHITE: StringName = &"Mat_EyeWhite"
const PUPIL: StringName = &"Mat_EyePupil"


## Turns the rig's look towards the dead by `decay` (0..1). `seed_value` moves the patterns, so no two are alike.
static func apply(rig: CharacterRig, decay: float, seed_value: int) -> void:
	if rig == null:
		return
	var amount: float = clampf(decay, 0.0, 1.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var offset: Vector2 = Vector2(rng.randf_range(0.0, 50.0), rng.randf_range(0.0, 50.0))
	var materials: Dictionary[StringName, StandardMaterial3D] = rig.instance_materials()
	for mat_name: StringName in materials:
		var mat: StandardMaterial3D = materials[mat_name]
		if not mat.has_meta(META_BASE):
			mat.set_meta(META_BASE, mat.albedo_color)
		var living: Color = mat.get_meta(META_BASE)
		var kind: String = _kind_of(mat_name)
		match kind:
			"skin":
				mat.albedo_color = living.lerp(DEAD_SKIN, DEAD_SKIN_SHARE * amount).darkened(DEAD_SKIN_DARKEN * amount)
				mat.subsurf_scatter_strength = CharacterMaterials.SKIN_SCATTER * (1.0 - amount)
			"eye":
				mat.albedo_color = living.lerp(DEAD_EYE_WHITE, amount)
			"pupil":
				mat.albedo_color = living.lerp(DEAD_PUPIL, amount * 0.8)
			"hair":
				mat.albedo_color = living.darkened(HAIR_DARKEN * amount)
			_:
				mat.albedo_color = living.lerp(CLOTH_DIRT, CLOTH_DIRT_SHARE * amount).darkened(CLOTH_DARKEN * amount)
		if kind == "eye" or kind == "pupil":
			continue
		var overlay: ShaderMaterial = mat.get_meta(META_OVERLAY) if mat.has_meta(META_OVERLAY) else null
		if amount <= 0.001:
			if overlay != null:
				mat.next_pass = null
			continue
		if overlay == null:
			overlay = ShaderMaterial.new()
			overlay.shader = OVERLAY_SHADER
			mat.set_meta(META_OVERLAY, overlay)
		overlay.set_shader_parameter(&"decay", amount)
		overlay.set_shader_parameter(&"cloth", 0.0 if kind == "skin" else (0.4 if kind == "hair" else 1.0))
		overlay.set_shader_parameter(&"offset", offset + Vector2(float(hash(mat_name) % 97), float(hash(mat_name) % 53)) * 0.37)
		overlay.set_shader_parameter(&"flesh_color", DEAD_SKIN.darkened(0.25))
		mat.next_pass = overlay


## Is this rig drawn as one of the dead (any decay above 0)?
static func is_dead_look(rig: CharacterRig) -> bool:
	for mat: StandardMaterial3D in rig.instance_materials().values():
		if mat.next_pass is ShaderMaterial and mat.has_meta(META_OVERLAY):
			return true
	return false


static func _kind_of(mat_name: StringName) -> String:
	if SKIN_NAMES.has(mat_name):
		return "skin"
	if mat_name == EYE_WHITE:
		return "eye"
	if mat_name == PUPIL:
		return "pupil"
	if CharacterMaterials.HAIR.has(mat_name):
		return "hair"
	return "cloth"
