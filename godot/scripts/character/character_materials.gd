class_name CharacterMaterials
extends RefCounted
## How the character materials take light: matte skin with a soft terminator and the face's warm tint, cloth by
## kind with a tiling weave (albedo multiplier, normal, roughness and occlusion maps), matte hair, rubber soles,
## glossy eyes. `CharacterRig` calls `tune` once for every material instance it makes. No rim light anywhere: on
## rough cloth it lit the whole garment and turned the fleece's pills into white speckles (E6 line-up).
##
## The tint is the head's, nose's and ears' vertex colour (`blender/scripts/character_engine/skin_tint.py`: blush
## on the cheeks, a warmer nose tip and ears, a shade round the eyes), a multiplier of the skin colour; meshes
## without vertex colours (the body) count as white.
##
## The cloth maps come from the parts build (`blender/scripts/character_engine/cloth_textures.py` writes them to
## `parts/textures/` with `cloth_textures.json`, the real width of each kind's tile). Part UVs are metric (one UV
## unit is one metre of the canonical surface, `exporter._scale_uvs_to_metres`), so `uv1_scale` = 1 / tile gives
## every garment its weave at the real size. Without the maps (an older parts build) cloth keeps its matte values.

const TEXTURE_DIR: String = "res://assets/characters/parts/textures/"
const MANIFEST: String = "cloth_textures.json"

## Material name -> kind of cloth (maps `cloth_<kind>_albedo/normal/orm.png`).
const CLOTH: Dictionary[StringName, StringName] = {
	&"Mat_Hoodie": &"fleece", &"Mat_HoodiePocketInner": &"fleece", &"Mat_Sweatpants": &"fleece",
	&"Mat_Sweater": &"knit", &"Mat_BeanieMain": &"knit", &"Mat_Socks": &"knit",
	&"Mat_SweaterRib": &"rib", &"Mat_BeanieCuff": &"rib", &"Mat_TshirtTrim": &"rib",
	&"Mat_Tshirt": &"jersey", &"Mat_TeeLong": &"jersey", &"Mat_TeeLongSleeve": &"jersey",
	&"Mat_Jeans": &"denim", &"Mat_JeansCuff": &"denim",
	&"Mat_Shorts": &"canvas", &"Mat_CapFront": &"canvas", &"Mat_CapDark": &"canvas",
	&"Mat_PlimsollUpper": &"canvas", &"Mat_SneakerUpper": &"canvas",
	&"Mat_SlipperUpper": &"felt", &"Mat_SlipperTrim": &"felt",
}
## Kind of cloth -> strength of its normal map and its specular level.
const CLOTH_LOOK: Dictionary[StringName, Dictionary] = {
	&"fleece": {"normal": 0.55, "specular": 0.22},
	&"knit": {"normal": 1.0, "specular": 0.22},
	&"rib": {"normal": 1.0, "specular": 0.22},
	&"jersey": {"normal": 0.7, "specular": 0.25},
	&"denim": {"normal": 0.8, "specular": 0.25},
	&"canvas": {"normal": 0.8, "specular": 0.25},
	&"felt": {"normal": 0.8, "specular": 0.20},
}
const CLOTH_ROUGHNESS: float = 0.92          # cloth without its maps
const SKIN_ROUGHNESS: float = 0.66
const SKIN_SPECULAR: float = 0.32
const SKIN_SCATTER: float = 0.18
const HAIR: Array[StringName] = [&"Mat_Hair", &"Mat_Brow", &"Mat_Lash", &"Mat_HairTie"]
const RUBBER: Array[StringName] = [&"Mat_SneakerSole", &"Mat_PlimsollSole", &"Mat_SlipperSole"]
const CORD: Array[StringName] = [&"Mat_HoodieDrawstring", &"Mat_PlimsollLace"]

static var _maps: Dictionary[StringName, Dictionary] = {}
static var _tiles: Dictionary[StringName, float] = {}
static var _manifest_read: bool = false


## Sets how `mat` (an instance of the material named `mat_name`) takes light.
static func tune(mat_name: StringName, mat: StandardMaterial3D) -> void:
	mat.metallic = 0.0
	if mat_name == &"Mat_Skin" or mat_name == &"Mat_Wrinkle":
		mat.roughness = SKIN_ROUGHNESS
		mat.metallic_specular = SKIN_SPECULAR
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP     # a soft terminator, also where SSS is off
		if mat_name == &"Mat_Skin":
			mat.vertex_color_use_as_albedo = true
			mat.subsurf_scatter_enabled = true
			mat.subsurf_scatter_skin_mode = true
			mat.subsurf_scatter_strength = SKIN_SCATTER
	elif mat_name == &"Mat_EyeWhite" or mat_name == &"Mat_EyePupil":
		mat.roughness = clampf(mat.roughness, 0.08, 0.16)
		mat.metallic_specular = 0.50
	elif HAIR.has(mat_name):
		mat.roughness = 0.74
		mat.metallic_specular = 0.30
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	elif RUBBER.has(mat_name):
		mat.roughness = 0.72
		mat.metallic_specular = 0.32
	elif CORD.has(mat_name):
		mat.roughness = 0.88
		mat.metallic_specular = 0.22
	elif CLOTH.has(mat_name):
		_tune_cloth(CLOTH[mat_name], mat)
	elif mat_name == &"Mat_GlassesFrame":
		mat.roughness = clampf(mat.roughness, 0.25, 0.40)
		mat.metallic_specular = 0.50
	else:
		mat.roughness = clampf(mat.roughness, 0.60, 0.90)
		mat.metallic_specular = 0.30


## The real width of one tile of a kind's maps in metres (0 without the parts build's manifest).
static func tile_size(kind: StringName) -> float:
	_read_manifest()
	return _tiles.get(kind, 0.0)


static func _tune_cloth(kind: StringName, mat: StandardMaterial3D) -> void:
	var look: Dictionary = CLOTH_LOOK[kind]
	mat.roughness = CLOTH_ROUGHNESS
	mat.metallic_specular = look["specular"]
	var maps: Dictionary = _cloth_maps(kind)
	if maps.is_empty():
		return
	mat.albedo_texture = maps["albedo"]
	mat.normal_enabled = true
	mat.normal_texture = maps["normal"]
	mat.normal_scale = look["normal"]
	mat.roughness = 1.0                          # the map's green channel is the roughness
	mat.roughness_texture = maps["orm"]
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.ao_enabled = true
	mat.ao_texture = maps["orm"]
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.ao_light_affect = 0.0
	var repeat: float = 1.0 / tile_size(kind)
	mat.uv1_scale = Vector3(repeat, repeat, 1.0)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## The three maps of a kind, loaded once; empty when the parts build wrote none.
static func _cloth_maps(kind: StringName) -> Dictionary:
	if _maps.has(kind):
		return _maps[kind]
	var maps: Dictionary = {}
	if tile_size(kind) > 0.0:
		for map_name: String in ["albedo", "normal", "orm"]:
			var path: String = TEXTURE_DIR + "cloth_%s_%s.png" % [kind, map_name]
			if not ResourceLoader.exists(path):
				maps.clear()
				break
			maps[map_name] = load(path) as Texture2D
	_maps[kind] = maps
	return maps


static func _read_manifest() -> void:
	if _manifest_read:
		return
	_manifest_read = true
	var path: String = TEXTURE_DIR + MANIFEST
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return
	var kinds: Variant = (parsed as Dictionary).get("kinds", {})
	if not kinds is Dictionary:
		return
	for kind: Variant in kinds:
		var entry: Variant = kinds[kind]
		if entry is Dictionary and float((entry as Dictionary).get("tile_m", 0.0)) > 0.0:
			_tiles[StringName(str(kind))] = float((entry as Dictionary)["tile_m"])
