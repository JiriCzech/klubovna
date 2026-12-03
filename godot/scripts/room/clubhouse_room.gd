class_name ClubhouseRoom
extends Node3D
## The clubhouse: the static room built from generated assets, its lights and its atmosphere.
##
## Lighting model
## - Fairy lights, neon and screens are baked into lightmaps (see `tools/build_room.py`).
## - The pendant lamp over the table is the only real-time shadowed light. Its bounced light is a
##   second lightmap that follows `set_lamp_level()`.
## - The stove fire is a third lightmap that flickers and follows `set_fire_level()`.
## - Things that are not lightmapped (characters, loose props) get a flat ambient plus a few cheap
##   fill lights. Mark them with `mark_dynamic()` so the fill lights reach them and nothing else.
##
## World state lives elsewhere; this node is presentation only.

const ASSET_DIR: String = "res://assets/room/"
const LIT_SHADER: Shader = preload("res://shaders/room_lit.gdshader")
const UNLIT_SHADER: Shader = preload("res://shaders/room_unlit.gdshader")
const LAYER_STATIC: int = 1
const LAYER_DYNAMIC: int = 2

## Parsed `room.json`: seats, spawn, lights, camera shots (Godot coordinates).
var data: Dictionary = {}
var environment: Environment = null
## Material names in the model that `RoomLook` does not know (should stay empty).
var missing_materials: PackedStringArray = PackedStringArray()

var _model: Node3D = null
var _key_light: SpotLight3D = null
var _fill_lights: Array[OmniLight3D] = []
var _lit_materials: Array[ShaderMaterial] = []
var _key_emitters: Dictionary[ShaderMaterial, float] = {}
var _key_energy: float = 0.0
var _lamp_level: float = 1.0
var _fire_light: OmniLight3D = null
var _fire_emitters: Dictionary[ShaderMaterial, float] = {}
var _fire_energy: float = 0.0
var _fire_level: float = 1.0
var _fire_time: float = 0.0

## Off = the fire burns steadily (for screenshots that must be repeatable).
var fire_flicker_enabled: bool = true


## False until `python tools/build_room.py` and a Godot import have produced the room assets.
static func assets_available() -> bool:
	return FileAccess.file_exists(ASSET_DIR + "room.json") and ResourceLoader.exists(ASSET_DIR + "clubhouse.glb")


## Puts a node tree on the dynamic layer as well, so the fill lights light it.
static func mark_dynamic(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= LAYER_DYNAMIC
	for child: Node in node.get_children():
		mark_dynamic(child)


func _ready() -> void:
	if not assets_available():
		push_error("ClubhouseRoom: room assets are missing. Run `python tools/build_room.py`, then the Godot import.")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSET_DIR + "room.json"))
	if not (parsed is Dictionary):
		push_error("ClubhouseRoom: room.json is not valid.")
		return
	data = parsed
	_build_model()
	_build_lights()
	_build_environment()
	set_lamp_level(_lamp_level)
	set_fire_level(_fire_level)


func _process(delta: float) -> void:
	if _fire_level <= 0.0 or not fire_flicker_enabled:
		return
	_fire_time += delta
	var wander: float = 0.55 * sin(_fire_time * 9.7) + 0.30 * sin(_fire_time * 23.3 + 1.7) + 0.15 * sin(_fire_time * 41.0 + 0.4)
	_apply_fire(_fire_level * (1.0 + RoomLook.FIRE_FLICKER * wander))


## Floor point of a seat with the sitter facing the table ("south", "east", "north", "west").
func seat_transform(seat_id: String) -> Transform3D:
	for seat: Dictionary in data.get("seats", []):
		if seat["id"] == seat_id:
			var pos: Vector3 = _vec(seat["position"])
			return _facing_transform(Vector3(pos.x, 0.0, pos.z), _vec(seat["facing"]))
	push_warning("ClubhouseRoom: unknown seat '%s'." % seat_id)
	return Transform3D.IDENTITY


func seat_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for seat: Dictionary in data.get("seats", []):
		ids.append(seat["id"])
	return ids


func spawn_transform() -> Transform3D:
	var spawn: Dictionary = data.get("spawn", {})
	if spawn.is_empty():
		return Transform3D.IDENTITY
	return _facing_transform(_vec(spawn["position"]), _vec(spawn["facing"]))


## Camera views for the look check: [{name, eye, target, fov}].
func shots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for shot: Dictionary in data.get("shots", []):
		out.append({"name": shot["name"], "eye": _vec(shot["eye"]), "target": _vec(shot["target"]), "fov": float(shot["fov"])})
	return out


func table_center() -> Vector3:
	return _vec(data.get("table", {}).get("center", [0.0, 0.76, 0.0]))


func get_lamp_level() -> float:
	return _lamp_level


## 0 = lamp off, 1 = fully on. Scales the lamp, its bounced light and the glowing bulb together.
func set_lamp_level(level: float) -> void:
	_lamp_level = clampf(level, 0.0, 1.0)
	if _key_light != null:
		_key_light.light_energy = _key_energy * _lamp_level
		_key_light.visible = _lamp_level > 0.001
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"key_energy", RoomLook.KEY_LIGHTMAP_ENERGY * _lamp_level)
	for mat: ShaderMaterial in _key_emitters:
		mat.set_shader_parameter(&"energy", _key_emitters[mat] * maxf(_lamp_level, 0.03))


func get_fire_level() -> float:
	return _fire_level


## 0 = the stove is cold, 1 = a full fire. Scales the firelight in the room and the glow in the stove window.
func set_fire_level(level: float) -> void:
	_fire_level = clampf(level, 0.0, 1.0)
	_apply_fire(_fire_level)


func _apply_fire(brightness: float) -> void:
	if _fire_light != null:
		_fire_light.light_energy = _fire_energy * brightness * RoomLook.FILL_LIGHT_SCALE
		_fire_light.visible = brightness > 0.001
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"fire_energy", RoomLook.FIRE_LIGHTMAP_ENERGY * brightness)
	for mat: ShaderMaterial in _fire_emitters:
		mat.set_shader_parameter(&"energy", _fire_emitters[mat] * brightness)


func set_fill_lights_enabled(enabled: bool) -> void:
	if _fire_light != null:
		_fire_light.visible = enabled and _fire_level > 0.001
	for light: OmniLight3D in _fill_lights:
		light.visible = enabled


func _build_model() -> void:
	var scene: PackedScene = load(ASSET_DIR + "clubhouse.glb")
	_model = scene.instantiate()
	_model.name = "Model"
	add_child(_model)
	var materials: Dictionary[String, ShaderMaterial] = {}
	for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance: MeshInstance3D = node
		mesh_instance.layers = LAYER_STATIC
		mesh_instance.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON if RoomLook.SHADOW_CASTERS.has(String(mesh_instance.name))
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
		for surface: int in range(mesh_instance.mesh.get_surface_count()):
			var source: Material = mesh_instance.mesh.surface_get_material(surface)
			var mat_name: String = source.resource_name if source != null else ""
			if not materials.has(mat_name):
				materials[mat_name] = _make_material(mat_name)
			if materials[mat_name] != null:
				mesh_instance.set_surface_override_material(surface, materials[mat_name])


func _make_material(mat_name: String) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.resource_name = mat_name
	if RoomLook.LIT.has(mat_name):
		var cfg: Dictionary = RoomLook.LIT[mat_name]
		mat.shader = LIT_SHADER
		if cfg.has("set"):
			mat.set_shader_parameter(&"albedo_tex", _texture("%s_albedo.png" % cfg["set"]))
			mat.set_shader_parameter(&"normal_tex", _texture("%s_normal.png" % cfg["set"]))
			mat.set_shader_parameter(&"orm_tex", _texture("%s_orm.png" % cfg["set"]))
		elif cfg.has("albedo"):
			mat.set_shader_parameter(&"albedo_tex", _texture(cfg["albedo"]))
		mat.set_shader_parameter(&"normal_scale", float(cfg.get("normal_scale", 1.0)))
		mat.set_shader_parameter(&"roughness_scale", float(cfg.get("roughness_scale", 1.0)))
		mat.set_shader_parameter(&"specular", float(cfg.get("specular", 0.5)))
		var lightmap: Dictionary = data.get("lightmap", {})
		mat.set_shader_parameter(&"lightmap_base", load(ASSET_DIR + String(lightmap.get("base", ""))))
		mat.set_shader_parameter(&"lightmap_key", load(ASSET_DIR + String(lightmap.get("key", ""))))
		if lightmap.has("fire"):
			mat.set_shader_parameter(&"lightmap_fire", load(ASSET_DIR + String(lightmap["fire"])))
		mat.set_shader_parameter(&"base_energy", RoomLook.BASE_LIGHTMAP_ENERGY)
		_lit_materials.append(mat)
		return mat
	if RoomLook.UNLIT.has(mat_name):
		var cfg: Dictionary = RoomLook.UNLIT[mat_name]
		mat.shader = UNLIT_SHADER
		if cfg.has("texture"):
			mat.set_shader_parameter(&"tex", _texture(cfg["texture"]))
		mat.set_shader_parameter(&"energy", float(cfg["energy"]))
		if cfg.get("key", false):
			_key_emitters[mat] = float(cfg["energy"])
		if cfg.get("fire", false):
			_fire_emitters[mat] = float(cfg["energy"])
		return mat
	push_warning("ClubhouseRoom: material '%s' has no look entry." % mat_name)
	missing_materials.append(mat_name)
	return null


func _build_lights() -> void:
	var lights: Node3D = Node3D.new()
	lights.name = "Lights"
	add_child(lights)
	var key: Dictionary = data.get("key_light", {})
	if not key.is_empty():
		_key_light = SpotLight3D.new()
		_key_light.name = "PendantLamp"
		_key_light.position = _vec(key["position"])
		_key_light.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		_key_light.light_color = _color(key["color"])
		_key_energy = float(key["energy"])
		_key_light.spot_range = float(key["range"])
		_key_light.spot_attenuation = 2.0
		_key_light.spot_angle = float(key["angle_deg"])
		_key_light.spot_angle_attenuation = RoomLook.KEY_ANGLE_ATTENUATION
		_key_light.shadow_enabled = true
		_key_light.shadow_blur = RoomLook.KEY_SHADOW_BLUR
		_key_light.shadow_bias = 0.03
		_key_light.light_cull_mask = LAYER_STATIC | LAYER_DYNAMIC
		lights.add_child(_key_light)
	var fire: Dictionary = data.get("fire_light", {})
	if not fire.is_empty():
		# The room gets the firelight from its lightmap; this light is for characters and loose things.
		_fire_light = OmniLight3D.new()
		_fire_light.name = "FireLight"
		_fire_light.position = _vec(fire["position"])
		_fire_light.light_color = _color(fire["color"])
		_fire_energy = float(fire["energy"])
		_fire_light.omni_range = float(fire["range"])
		_fire_light.omni_attenuation = 2.0
		_fire_light.shadow_enabled = false
		_fire_light.light_specular = 0.3
		_fire_light.light_cull_mask = LAYER_DYNAMIC
		lights.add_child(_fire_light)
	for fill: Dictionary in data.get("fill_lights", []):
		var light: OmniLight3D = OmniLight3D.new()
		light.name = "Fill_%s" % fill["id"]
		light.position = _vec(fill["position"])
		light.light_color = _color(fill["color"])
		light.light_energy = float(fill["energy"]) * RoomLook.FILL_LIGHT_SCALE
		light.omni_range = float(fill["range"])
		light.omni_attenuation = 2.0
		light.shadow_enabled = false
		light.light_specular = 0.3
		light.light_cull_mask = LAYER_DYNAMIC
		lights.add_child(light)
		_fill_lights.append(light)


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = RoomLook.BACKGROUND_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = RoomLook.AMBIENT_COLOR
	environment.ambient_light_energy = RoomLook.AMBIENT_ENERGY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = RoomLook.EXPOSURE
	environment.glow_enabled = true
	environment.glow_intensity = RoomLook.GLOW_INTENSITY
	environment.glow_bloom = RoomLook.GLOW_BLOOM
	environment.glow_hdr_threshold = RoomLook.GLOW_THRESHOLD
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.ssao_radius = 0.6
	environment.ssao_intensity = 1.6
	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.name = "Atmosphere"
	world_environment.environment = environment
	add_child(world_environment)


func _texture(file_name: String) -> Texture2D:
	return load(RoomLook.TEXTURE_DIR + file_name)


static func _vec(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


static func _color(values: Array) -> Color:
	return Color(float(values[0]), float(values[1]), float(values[2]))   # sRGB, as Light3D expects


static func _facing_transform(origin: Vector3, facing: Vector3) -> Transform3D:
	# Characters look along +Z, so turn +Z onto the facing direction.
	return Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.z)), origin)
