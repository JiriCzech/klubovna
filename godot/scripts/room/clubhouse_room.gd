class_name ClubhouseRoom
extends Node3D
## The clubhouse: the static room built from generated assets, its lights and its atmosphere.
##
## Lighting model
## - Moonlight and screens, the fairy lights, the floor lamp and the neon are baked into lightmaps of their own
##   (see `tools/build_room.py`); `set_light_level()` / `switch_light()` scale each switchable one.
## - The pendant lamp over the table is the only real-time shadowed light. Its bounced light is a
##   lightmap that follows `set_lamp_level()`.
## - The stove fire is a lightmap too; it flickers and follows `set_fire_level()`.
## - Outside the window and the door lies the winter night (exterior materials, the night sky, `RoomExterior`'s
##   snow and chimney smoke). The moving parts (drawers, switches, plugs, the turntable) are `RoomDevices`.
## - Things that are not lightmapped (characters, loose props) get a flat ambient plus a few cheap
##   fill lights. Mark them with `mark_dynamic()` so the fill lights reach them and nothing else.
## - Loose props (logs, vase, card game) and the curtains are separate meshes. By default the room
##   shows the props where they start; a game that moves them sets `spawn_static_props = false`
##   and builds its own bodies from `prop_definitions()` and `make_prop_visual()`.
##
## World state lives elsewhere; this node is presentation only.

const ASSET_DIR: String = "res://assets/room/"
const LIT_SHADER: Shader = preload("res://shaders/room_lit.gdshader")
const UNLIT_SHADER: Shader = preload("res://shaders/room_unlit.gdshader")
const FIRE_SHADER: Shader = preload("res://shaders/room_fire.gdshader")
const EXTERIOR_SHADERS: Dictionary[String, Shader] = {
	"exterior": preload("res://shaders/exterior.gdshader"),
	"exterior_glow": preload("res://shaders/exterior_glow.gdshader"),
	"exterior_add": preload("res://shaders/exterior_add.gdshader"),
}
const SKY_SHADER: Shader = preload("res://shaders/night_sky.gdshader")
const GLASS_SHADER: Shader = preload("res://shaders/window_glass.gdshader")
## The glass stands in the sash's plane, this far in from the wall's outer face (`glass_depth` counts from the
## inner face), and is this much smaller than the window's opening (it ends inside the sash's frame).
const GLASS_BEHIND_FACE: float = 0.045
const GLASS_INSET: float = 0.06
## The walls' thickness before the room build wrote it into `room.json`.
const WALL_DEFAULT: float = 0.16
## How a switchable light comes on and goes off (seconds); the neon flickers before it settles.
const SWITCH_ON_SEC: float = 0.08
const SWITCH_OFF_SEC: float = 0.15
const NEON_FLICKER: PackedFloat32Array = [0.0, 0.7, 0.05, 0.0, 0.9, 0.2, 1.0]
const NEON_FLICKER_STEP: float = 0.07
const LAYER_STATIC: int = 1
const LAYER_DYNAMIC: int = 2
## Physics layers shared by the room, the props and the player.
const PHYSICS_WORLD: int = 1
## A curtain pushed right aside is this share of its drawn-back width.
const CURTAIN_TUCKED: float = 0.42
const PHYSICS_PROPS: int = 2
const PHYSICS_PLAYER: int = 4
const PHYSICS_INTERACT: int = 8
## The doorway: it stops the player, the camera and thrown things, not the friends who come in.
const PHYSICS_DOORWAY: int = 16

## Parsed `room.json`: seats, spawn, lights, camera shots (Godot coordinates).
var data: Dictionary = {}
var environment: Environment = null
var _dark_eyes: float = 0.0
var _outside: float = 0.0
## Material names in the model that `RoomLook` does not know (should stay empty).
var missing_materials: PackedStringArray = PackedStringArray()

var _model: Node3D = null
var _key_light: SpotLight3D = null
var _key_bounce: OmniLight3D = null
var _fill_lights: Array[Light3D] = []
var _fill_by_id: Dictionary[String, Light3D] = {}
## Fill lights switched off one by one (the PC's monitor while the PC is off).
var _fills_off: Dictionary[String, bool] = {}
var _fills_enabled: bool = true
var _lit_materials: Array[ShaderMaterial] = []
var _key_emitters: Dictionary[ShaderMaterial, float] = {}
var _key_energy: float = 0.0
var _lamp_level: float = 1.0
var _fire_light: Light3D = null
var _fire_emitters: Dictionary[ShaderMaterial, float] = {}
## Materials that draw the flames themselves: they get the fire level and the fire's clock.
var _flame_materials: Array[ShaderMaterial] = []
var _fire_energy: float = 0.0
var _fire_level: float = 1.0
var _fire_time: float = 0.0
var _fire_tint: Color = Color.WHITE
var _fire_color: Color = Color.WHITE
var _fire_flicker: float = RoomLook.FIRE_FLICKER
var _fire_pace: float = 1.0
## The stove's door and the fire in its firebox (built when room.json has the stove's devices).
var stove: StoveView = null

## Off = the fire burns steadily (for screenshots that must be repeatable).
var fire_flicker_enabled: bool = true
## Show the loose props as fixed decoration. Set to false before the room enters the tree when the game spawns them itself.
var spawn_static_props: bool = true

var _prop_meshes: Dictionary[String, Mesh] = {}
var _fixtures: Dictionary[String, Node3D] = {}
var _curtain_tuck: Dictionary[String, float] = {}
var _door_leaf: MeshInstance3D = null
var _door_rest: Transform3D = Transform3D.IDENTITY
var _door_amount: float = 0.0
var _doorway: StaticBody3D = null
var _dynamic_materials: Dictionary[String, BaseMaterial3D] = {}
var _curtains: Array[MeshInstance3D] = []
var _curtain_rest: Array[Transform3D] = []
var _curtain_material: BaseMaterial3D = null
var _curtain_closed_scale: float = 1.0
var _curtain_amount: float = 0.0
var _front_curtains: Array[MeshInstance3D] = []
var _front_curtain_rest: Array[Transform3D] = []
var _front_curtain_material: BaseMaterial3D = null
var _front_curtain_closed_scale: float = 1.0
var _front_curtain_amount: float = 0.0

## The moving parts (built when room.json has "devices") and what moves outside (when it has "exterior").
var devices: RoomDevices = null
var exterior: RoomExterior = null
## Switchable lights besides the pendant lamp (`RoomLook.LIGHTS`): 0 = off, 1 = on.
var _light_levels: Dictionary[String, float] = {"fairy": 1.0, "floor_lamp": 1.0, "neon": 1.0, "arcade": 1.0}
## light id -> {material: Vector2(full energy, share left when off)}: the glowing parts of that light.
var _light_emitters: Dictionary[String, Dictionary] = {}
var _light_tweens: Dictionary[String, Tween] = {}
var _fill_energy: Dictionary[String, float] = {}
var _exterior_materials: Array[ShaderMaterial] = []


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
	_build_curtains()
	_build_glass()
	_build_door()
	if spawn_static_props:
		_build_static_props()
	_build_fixtures()
	_build_lights()
	_build_environment()
	_build_devices()
	_build_exterior()
	set_lamp_level(_lamp_level)
	set_fire_level(_fire_level)
	for light_id: String in _light_levels:
		set_light_level(light_id, _light_levels[light_id])


func _process(delta: float) -> void:
	if _fire_level <= 0.0 or not fire_flicker_enabled:
		return
	_fire_time += delta * _fire_pace
	for mat: ShaderMaterial in _flame_materials:
		mat.set_shader_parameter(&"fire_time", _fire_time)
	if stove != null:
		stove.set_clock(_fire_time)
	var wander: float = 0.55 * sin(_fire_time * 9.7) + 0.30 * sin(_fire_time * 23.3 + 1.7) + 0.15 * sin(_fire_time * 41.0 + 0.4)
	_apply_fire(_fire_level * (1.0 + _fire_flicker * wander))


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


## How thick the outer walls are (m): the door's and the windows' reveals run through that much.
func wall_thickness() -> float:
	return float(data.get("room", {}).get("wall", WALL_DEFAULT))


## How far out from a wall's inner face its window's glass stands.
func glass_depth() -> float:
	return wall_thickness() - GLASS_BEHIND_FACE


## The floor point `depth` metres inside the door, where somebody coming in stands first.
func door_inside(depth: float) -> Vector3:
	return _door_point(-depth)


## The floor point `depth` metres outside the door's wall, on the porch.
func door_outside(depth: float) -> Vector3:
	return _door_point(depth)


func door_width() -> float:
	return float(data.get("door", {}).get("width", 0.9))


func door_height() -> float:
	return float(data.get("door", {}).get("height", 2.0))


## The floor point of the leaf's hinge.
func door_hinge() -> Vector3:
	return Vector3(_door_rest.origin.x, 0.0, _door_rest.origin.z)


func get_door_open() -> float:
	return _door_amount


## 0 = the door is shut, 1 = open (`open_deg` into the room). The leaf turns on its hinge, eased at both ends.
func set_door_open(amount: float) -> void:
	_door_amount = clampf(amount, 0.0, 1.0)
	if _door_leaf != null:
		var angle: float = deg_to_rad(float(data.get("door", {}).get("open_deg", 90.0))) * smoothstep(0.0, 1.0, _door_amount)
		_door_leaf.transform = _door_rest.rotated_local(Vector3.UP, angle)


## How far the leaf stands turned from shut, in degrees.
func door_leaf_angle_deg() -> float:
	if _door_leaf == null:
		return 0.0
	return rad_to_deg(_door_rest.basis.x.angle_to(_door_leaf.transform.basis.x))


## Lets the player walk through the open doorway (false) or blocks it again (true).
func set_doorway_solid(solid: bool) -> void:
	if _doorway != null:
		_doorway.collision_layer = PHYSICS_DOORWAY if solid else 0


func is_doorway_solid() -> bool:
	return _doorway != null and _doorway.collision_layer != 0


## Current room transform of the door leaf relative to its shut pose (identity when shut).
func door_leaf_delta() -> Transform3D:
	if _door_leaf == null:
		return Transform3D.IDENTITY
	return _door_leaf.transform * _door_rest.affine_inverse()


## A floor point on the line through the door's middle, `outward` metres out from the wall (negative: inside).
## The door is in the south wall; without a door entry the spawn stands in front of it.
func _door_point(outward: float) -> Vector3:
	var door: Dictionary = data.get("door", {})
	if not door.has("center"):
		return Vector3(spawn_transform().origin.x, 0.0, float(data.get("room", {}).get("half_z", 3.0)) + outward)
	var center: Vector3 = _vec(door["center"])
	return Vector3(center.x, 0.0, center.z) - _vec(door["inward"]) * outward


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


## Transform3D from the 12 numbers the room build writes (basis x, y, z, then origin).
static func transform_from(values: Array) -> Transform3D:
	var v: PackedFloat64Array = PackedFloat64Array()
	for value: Variant in values:
		v.append(float(value))
	return Transform3D(Basis(Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5]), Vector3(v[6], v[7], v[8])).orthonormalized(),
			Vector3(v[9], v[10], v[11]))


## Loose props as the room build placed them: [{id, kind, mesh, transform, shape, shards?}].
func prop_definitions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for prop: Dictionary in data.get("props", []):
		out.append(prop)
	return out


## Mesh names of a prop: one mesh, or all its shards for a breakable one.
func prop_mesh_names(prop: Dictionary) -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	if prop.has("shards"):
		for index: int in range(int(prop["shards"])):
			names.append("%s%02d" % [prop["mesh"], index])
	else:
		names.append(String(prop["mesh"]))
	return names


func prop_mesh(mesh_name: String) -> Mesh:
	return _prop_meshes.get(mesh_name)


## A mesh instance of a loose prop with its materials, lit like the characters. Null when the mesh is unknown.
func make_prop_visual(mesh_name: String) -> MeshInstance3D:
	var mesh: Mesh = _prop_meshes.get(mesh_name)
	if mesh == null:
		push_warning("ClubhouseRoom: no prop mesh '%s'." % mesh_name)
		return null
	return make_visual(mesh, mesh_name.trim_prefix(RoomLook.PROP_PREFIX))


## A mesh instance of a loose thing whose mesh is not the room model's own (the pieces of a broken mug), with the
## room's materials by the names of the mesh's own.
func make_visual(mesh: Mesh, visual_name: String) -> MeshInstance3D:
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = visual_name
	visual.mesh = mesh
	visual.layers = LAYER_STATIC | LAYER_DYNAMIC
	for surface: int in range(mesh.get_surface_count()):
		var source: Material = mesh.surface_get_material(surface)
		visual.set_surface_override_material(surface, _dynamic_material(source.resource_name if source != null else ""))
	return visual


## Static collision for walking and throwing: the room's own meshes plus solid slabs behind the walls,
## floor and ceiling, so a fast object cannot slip through a wall.
func build_collision() -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = PHYSICS_WORLD
	body.collision_mask = 0
	add_child(body)
	for node_name: String in RoomLook.COLLIDERS:
		var mesh_instance: MeshInstance3D = _model.find_child(node_name, true, false) as MeshInstance3D if _model != null else null
		if mesh_instance == null:
			push_warning("ClubhouseRoom: no mesh '%s' for collision." % node_name)
			continue
		var trimesh: ConcavePolygonShape3D = mesh_instance.mesh.create_trimesh_shape()
		trimesh.backface_collision = true
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = node_name
		shape.shape = trimesh
		body.add_child(shape)
		shape.global_transform = mesh_instance.global_transform
	var room: Dictionary = data.get("room", {})
	var hx: float = float(room.get("half_x", 3.0))
	var hz: float = float(room.get("half_z", 3.0))
	var height: float = float(room.get("height", 2.7))
	var t: float = 0.5
	var slabs: Array[Array] = [
		[Vector3(0.0, -t * 0.5, 0.0), Vector3(2.0 * hx + 2.0 * t, t, 2.0 * hz + 2.0 * t)],
		[Vector3(0.0, height + t * 0.5, 0.0), Vector3(2.0 * hx + 2.0 * t, t, 2.0 * hz + 2.0 * t)],
		[Vector3(hx + t * 0.5, height * 0.5, 0.0), Vector3(t, height, 2.0 * hz + 2.0 * t)],
		[Vector3(-hx - t * 0.5, height * 0.5, 0.0), Vector3(t, height, 2.0 * hz + 2.0 * t)],
		[Vector3(0.0, height * 0.5, -hz - t * 0.5), Vector3(2.0 * hx, height, t)],
	]
	# The south wall's slab leaves the doorway open; the doorway gets a body of its own (PHYSICS_DOORWAY).
	var door: Dictionary = data.get("door", {})
	var x0: float = _vec(door["center"]).x - door_width() * 0.5 if door.has("center") else hx
	var x1: float = x0 + door_width() if door.has("center") else hx
	slabs.append([Vector3((-hx + x0) * 0.5, height * 0.5, hz + t * 0.5), Vector3(x0 + hx, height, t)])
	if door.has("center"):
		slabs.append([Vector3((x1 + hx) * 0.5, height * 0.5, hz + t * 0.5), Vector3(hx - x1, height, t)])
		slabs.append([Vector3((x0 + x1) * 0.5, (door_height() + height) * 0.5, hz + t * 0.5), Vector3(x1 - x0, height - door_height(), t)])
		var doorway: StaticBody3D = StaticBody3D.new()
		doorway.name = "Doorway"
		doorway.collision_layer = PHYSICS_DOORWAY
		doorway.collision_mask = 0
		body.add_child(doorway)
		_doorway = doorway
		var gap: BoxShape3D = BoxShape3D.new()
		gap.size = Vector3(x1 - x0, door_height(), t)
		var gap_shape: CollisionShape3D = CollisionShape3D.new()
		gap_shape.name = "Doorway"
		gap_shape.shape = gap
		gap_shape.position = Vector3((x0 + x1) * 0.5, door_height() * 0.5, hz + t * 0.5)
		doorway.add_child(gap_shape)
	for slab: Array in slabs:
		var box: BoxShape3D = BoxShape3D.new()
		box.size = slab[1]
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.shape = box
		shape.position = slab[0]
		body.add_child(shape)
	return body


func get_curtains_closed() -> float:
	return _curtain_amount


## 0 = curtains drawn back, 1 = closed. The cloth is stretched along the rod from its outer end.
func set_curtains_closed(amount: float) -> void:
	_curtain_amount = clampf(amount, 0.0, 1.0)
	var stretch: float = lerpf(1.0, _curtain_closed_scale, _curtain_amount) * lerpf(1.0, CURTAIN_TUCKED, float(_curtain_tuck.get("window", 0.0)))
	for index: int in range(_curtains.size()):
		_curtains[index].transform = _curtain_rest[index].scaled_local(Vector3(stretch, 1.0, 1.0))
	if _curtain_material != null:
		# The cloth is stretched along its width (U): repeat the weave instead of smearing it.
		_curtain_material.uv1_scale = Vector3(stretch, 1.0, 1.0)


func get_lamp_level() -> float:
	return _lamp_level


## 0 = lamp off, 1 = fully on. Scales the lamp, its bounced light and the glowing bulb together.
func set_lamp_level(level: float) -> void:
	_lamp_level = clampf(level, 0.0, 1.0)
	if _key_light != null:
		_key_light.light_energy = _key_energy * _lamp_level
		_key_light.visible = _lamp_level > 0.001
	if _key_bounce != null:
		_key_bounce.light_energy = RoomLook.PENDANT_BOUNCE_ENERGY * _lamp_level
		_key_bounce.visible = _fills_enabled and _lamp_level > 0.001
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"key_energy", RoomLook.KEY_LIGHTMAP_ENERGY * _lamp_level)
	for mat: ShaderMaterial in _key_emitters:
		mat.set_shader_parameter(&"energy", _key_emitters[mat] * maxf(_lamp_level, 0.03))
	_update_ambient()


## Level of a switchable light: "pendant" (the lamp over the table), "fairy", "floor_lamp" or "neon".
func get_light_level(light_id: String) -> float:
	if light_id == "pendant":
		return _lamp_level
	return float(_light_levels.get(light_id, 0.0))


## 0 = the light is off, 1 = on: its lightmap, its glowing parts, its fill light and its share of the ambient.
## "pendant" is `set_lamp_level`.
func set_light_level(light_id: String, level: float) -> void:
	if light_id == "pendant":
		set_lamp_level(level)
		return
	if not RoomLook.LIGHTS.has(light_id):
		push_warning("ClubhouseRoom: unknown light '%s'." % light_id)
		return
	_light_levels[light_id] = clampf(level, 0.0, 1.0)
	var cfg: Dictionary = RoomLook.LIGHTS[light_id]
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(StringName(cfg["uniform"]), RoomLook.LAMPS_LIGHTMAP_ENERGY * _light_levels[light_id])
	var emitters: Dictionary = _light_emitters.get(light_id, {})
	for mat: ShaderMaterial in emitters:
		var energy: Vector2 = emitters[mat]
		mat.set_shader_parameter(&"energy", energy.x * lerpf(energy.y, 1.0, _light_levels[light_id]))
	var fill: String = String(cfg["fill"])
	if not fill.is_empty():
		_apply_fill(fill)
	_update_ambient()


## Switches a light on or off the way a real one does: a bulb at once, the neon with a short flicker.
func switch_light(light_id: String, on: bool) -> void:
	if _light_tweens.has(light_id) and _light_tweens[light_id].is_valid():
		_light_tweens[light_id].kill()
	if not is_inside_tree():
		set_light_level(light_id, 1.0 if on else 0.0)
		return
	var tween: Tween = create_tween()
	var setter: Callable = func(level: float) -> void: set_light_level(light_id, level)
	var from: float = get_light_level(light_id)
	if on and light_id == "neon":
		for step: float in NEON_FLICKER:
			tween.tween_method(setter, from, step, NEON_FLICKER_STEP)
			from = step
	else:
		tween.tween_method(setter, from, 1.0 if on else 0.0, SWITCH_ON_SEC if on else SWITCH_OFF_SEC)
	_light_tweens[light_id] = tween


## The light that comes from everywhere: the flat ambient of characters and loose props (what always stays, moonlight and
## screens, plus each light's share), and the even light on the room itself (`even_light` of `room_lit`).
func _update_ambient() -> void:
	var lamps: float = 0.0
	for light_id: String in RoomLook.LAMPS_FILL_SHARE:
		lamps += get_light_level(light_id) * RoomLook.LAMPS_FILL_SHARE[light_id]
	var even: Color = RoomLook.LAMPS_FILL * lamps + RoomLook.DARK_EYES_FILL * _dark_eyes
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"even_light", Vector3(even.r, even.g, even.b))
	if environment == null:
		return
	var share: float = RoomLook.PENDANT_AMBIENT * _lamp_level
	for light_id: String in _light_levels:
		share += float(RoomLook.LIGHTS[light_id]["ambient"]) * _light_levels[light_id]
	environment.ambient_light_energy = (RoomLook.AMBIENT_STEADY_ENERGY + RoomLook.AMBIENT_ENERGY * share * lerpf(1.0, RoomLook.AMBIENT_OUTSIDE, _outside)) \
			* lerpf(1.0, RoomLook.DARK_EYES_AMBIENT, _dark_eyes)


## The player is out in the yard (0 = in the room, 1 = outside): less of the lamps' light is on people and things there.
func set_outside(amount: float) -> void:
	if is_equal_approx(amount, _outside):
		return
	_outside = amount
	_update_ambient()


## How dark the room is: 0 with the lamp over the table on, 1 when nothing gives light. The small lights count less.
func darkness() -> float:
	var brightest: float = 0.0
	for light_id: String in RoomLook.SHARE_AGAINST_DARK:
		brightest = maxf(brightest, get_light_level(light_id) * float(RoomLook.SHARE_AGAINST_DARK[light_id]))
	return 1.0 - minf(maxf(brightest, get_fire_level() * RoomLook.FIRE_AGAINST_DARK), 1.0)


## In the dark the eyes get used to it: the moonlight in the room shows more (0 = not, 1 = quite).
func set_dark_eyes(amount: float) -> void:
	if is_equal_approx(amount, _dark_eyes):
		return
	_dark_eyes = amount
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"base_energy", RoomLook.BASE_LIGHTMAP_ENERGY * lerpf(1.0, RoomLook.DARK_EYES_MOONLIGHT, amount))
	_update_ambient()


func outside_amount() -> float:
	return _outside


func dark_eyes() -> float:
	return _dark_eyes


## How much of its own energy a fill light gives: the level of the switchable light it follows, or 1.
func _fill_level(id: String) -> float:
	for light_id: String in RoomLook.LIGHTS:
		if String(RoomLook.LIGHTS[light_id]["fill"]) == id:
			return _light_levels[light_id]
	return 1.0


func _apply_fill(id: String) -> void:
	if not _fill_by_id.has(id):
		return
	var level: float = _fill_level(id)
	_fill_by_id[id].light_energy = _fill_energy.get(id, 0.0) * RoomLook.FILL_LIGHT_SCALE * level
	_fill_by_id[id].visible = _fills_enabled and not _fills_off.has(id) and level > 0.001


func get_fire_level() -> float:
	return _fire_level


## 0 = the stove is cold, 1 = a full fire. Scales the firelight in the room and the glow in the stove window.
func set_fire_level(level: float) -> void:
	_fire_level = clampf(level, 0.0, 1.0)
	_apply_fire(_fire_level)
	if stove != null and not stove.driven:
		stove.show_level(_fire_level)


## The fire's colour against the baked full fire (white = as baked), how much its light wanders and how fast.
## `StoveView.room_light()` gives the values for each stage of the fire.
func set_fire_tone(tint: Color, flicker: float = RoomLook.FIRE_FLICKER, pace: float = 1.0) -> void:
	_fire_tint = tint
	_fire_flicker = flicker
	_fire_pace = pace
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"fire_tint", Vector3(tint.r, tint.g, tint.b))
	if _fire_light != null:
		_fire_light.light_color = _fire_color * tint


## Sets the fire's own clock (seconds). The flames are a function of this time, so a test can step
## them with the flicker off.
func set_fire_clock(seconds: float) -> void:
	_fire_time = seconds
	for mat: ShaderMaterial in _flame_materials:
		mat.set_shader_parameter(&"fire_time", _fire_time)
	if stove != null:
		stove.set_clock(_fire_time)


## How bright the lamps make the room, 0..1 (for things that draw their own light, like the stove's inside).
func lamp_brightness() -> float:
	var total: float = 0.0
	for light_id: String in _light_levels:
		total += _light_levels[light_id]
	return clampf(total / 2.0, 0.0, 1.0)


func _apply_fire(brightness: float) -> void:
	if _fire_light != null:
		_fire_light.light_energy = _fire_energy * brightness * RoomLook.FILL_LIGHT_SCALE
		_fire_light.visible = brightness > 0.001
	for mat: ShaderMaterial in _lit_materials:
		mat.set_shader_parameter(&"fire_energy", RoomLook.FIRE_LIGHTMAP_ENERGY * brightness)
	for mat: ShaderMaterial in _fire_emitters:
		mat.set_shader_parameter(&"energy", _fire_emitters[mat] * brightness)
	for mat: ShaderMaterial in _flame_materials:
		mat.set_shader_parameter(&"level", _fire_level)


func set_fill_lights_enabled(enabled: bool) -> void:
	_fills_enabled = enabled
	if _fire_light != null:
		_fire_light.visible = enabled and _fire_level > 0.001
	if _key_bounce != null:
		_key_bounce.visible = enabled and _lamp_level > 0.001
	for id: String in _fill_by_id:
		_apply_fill(id)


## Switches one fill light (room.json id) on or off; `set_fill_lights_enabled(false)` and a switched-off light it
## follows still win.
func set_fill_light_on(id: String, on: bool) -> void:
	if on:
		_fills_off.erase(id)
	else:
		_fills_off[id] = true
	_apply_fill(id)


func is_fill_light_on(id: String) -> bool:
	return _fill_by_id.has(id) and _fill_by_id[id].visible


## A mesh of the room model by its name (e.g. a live screen, "Room_ScreenArcade"), or null.
func model_mesh(mesh_name: String) -> MeshInstance3D:
	if _model == null:
		return null
	return _model.find_child(mesh_name, true, false) as MeshInstance3D


func _build_model() -> void:
	var scene: PackedScene = load(ASSET_DIR + "clubhouse.glb")
	_model = scene.instantiate()
	_model.name = "Model"
	add_child(_model)
	var materials: Dictionary[String, ShaderMaterial] = {}
	for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance: MeshInstance3D = node
		if String(mesh_instance.name).begins_with(RoomLook.PROP_PREFIX):
			# A loose prop: keep its mesh for whoever spawns it, drop the node.
			_prop_meshes[String(mesh_instance.name)] = mesh_instance.mesh
			mesh_instance.get_parent().remove_child(mesh_instance)
			mesh_instance.queue_free()
			continue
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
		for kind: String in ["fire", "fairy", "floor", "neon", "arcade"]:
			if lightmap.has(kind):
				mat.set_shader_parameter(StringName("lightmap_" + kind), load(ASSET_DIR + String(lightmap[kind])))
		mat.set_shader_parameter(&"base_energy", RoomLook.BASE_LIGHTMAP_ENERGY)
		for light_id: String in RoomLook.LIGHTS:
			mat.set_shader_parameter(StringName(RoomLook.LIGHTS[light_id]["uniform"]), RoomLook.LAMPS_LIGHTMAP_ENERGY * _light_levels[light_id])
		_lit_materials.append(mat)
		return mat
	if RoomLook.EXTERIOR.has(mat_name):
		var cfg: Dictionary = RoomLook.EXTERIOR[mat_name]
		mat.shader = EXTERIOR_SHADERS[String(cfg["shader"])]
		mat.set_shader_parameter(&"energy", float(cfg["energy"]))
		if String(cfg["shader"]) == "exterior":
			mat.set_shader_parameter(&"haze_color", RoomLook.HAZE_COLOR)
		_exterior_materials.append(mat)
		return mat
	if RoomLook.UNLIT.has(mat_name):
		var cfg: Dictionary = RoomLook.UNLIT[mat_name]
		mat.shader = FIRE_SHADER if cfg.get("flames", false) else UNLIT_SHADER
		if cfg.get("flames", false):
			_flame_materials.append(mat)
		if cfg.has("texture"):
			mat.set_shader_parameter(&"tex", _texture(cfg["texture"]))
		mat.set_shader_parameter(&"energy", float(cfg["energy"]))
		if cfg.get("key", false):
			_key_emitters[mat] = float(cfg["energy"])
		if cfg.get("fire", false):
			_fire_emitters[mat] = float(cfg["energy"])
		if cfg.has("light"):
			var light_id: String = String(cfg["light"])
			if not _light_emitters.has(light_id):
				_light_emitters[light_id] = {}
			_light_emitters[light_id][mat] = Vector2(float(cfg["energy"]), float(cfg.get("off", 0.0)))
		return mat
	push_warning("ClubhouseRoom: material '%s' has no look entry." % mat_name)
	missing_materials.append(mat_name)
	return null


func _dynamic_material(mat_name: String) -> BaseMaterial3D:
	if _dynamic_materials.has(mat_name):
		return _dynamic_materials[mat_name]
	var cfg: Dictionary = RoomLook.DYNAMIC.get(mat_name, {})
	if cfg.is_empty():
		push_warning("ClubhouseRoom: prop material '%s' has no look entry." % mat_name)
	var mat: BaseMaterial3D = null
	if cfg.has("set"):
		var textured: ORMMaterial3D = ORMMaterial3D.new()
		textured.albedo_texture = _texture("%s_albedo.png" % cfg["set"])
		textured.normal_enabled = true
		textured.normal_texture = _texture("%s_normal.png" % cfg["set"])
		textured.normal_scale = float(cfg.get("normal_scale", 1.0))
		textured.orm_texture = _texture("%s_orm.png" % cfg["set"])
		textured.ao_light_affect = 0.5
		mat = textured
	else:
		var plain: StandardMaterial3D = StandardMaterial3D.new()
		plain.roughness = float(cfg.get("roughness", 0.8))
		mat = plain
	mat.resource_name = mat_name
	mat.vertex_color_use_as_albedo = true
	if cfg.has("specular"):
		mat.metallic_specular = float(cfg["specular"])
	if cfg.get("double_sided", false):
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if cfg.has("alpha"):
		# Glass (the turntable's lid): see-through, drawn after the solid things.
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = float(cfg["alpha"])
		mat.metallic_specular = 0.8
	_dynamic_materials[mat_name] = mat
	return mat


func _build_curtains() -> void:
	var info: Dictionary = data.get("curtains", {})
	_curtain_closed_scale = float(info.get("closed_scale", 1.0))
	for panel: Dictionary in info.get("panels", []):
		var visual: MeshInstance3D = make_prop_visual(String(panel["mesh"]))
		if visual == null:
			continue
		visual.name = String(panel["id"])
		# The curtains share one material of their own: its texture scale follows how far they are drawn.
		if _curtain_material == null:
			_curtain_material = visual.get_surface_override_material(0).duplicate() as BaseMaterial3D
		visual.set_surface_override_material(0, _curtain_material)
		visual.transform = transform_from(panel["transform"])
		add_child(visual)
		_curtains.append(visual)
		_curtain_rest.append(visual.transform)
	# The front window's pair: the same kind of cloth, a state of its own.
	var front: Dictionary = data.get("front_curtains", {})
	_front_curtain_closed_scale = float(front.get("closed_scale", 1.0))
	for panel: Dictionary in front.get("panels", []):
		var visual: MeshInstance3D = make_prop_visual(String(panel["mesh"]))
		if visual == null:
			continue
		visual.name = String(panel["id"])
		if _front_curtain_material == null:
			_front_curtain_material = visual.get_surface_override_material(0).duplicate() as BaseMaterial3D
		visual.set_surface_override_material(0, _front_curtain_material)
		visual.transform = transform_from(panel["transform"])
		add_child(visual)
		_front_curtains.append(visual)
		_front_curtain_rest.append(visual.transform)


## Pushes a window's curtains right to their outer ends (1) or lets them hang as usual (0): boards nailed over
## the window need the wall beside it bare. `key`: "window" (east) or "front_window".
func set_curtains_tucked(key: String, amount: float) -> void:
	_curtain_tuck[key] = clampf(amount, 0.0, 1.0)
	if key == "window":
		set_curtains_closed(_curtain_amount)
	else:
		set_front_curtains_closed(_front_curtain_amount)


func has_front_curtains() -> bool:
	return not _front_curtains.is_empty()


func get_front_curtains_closed() -> float:
	return _front_curtain_amount


## The front window's curtains: 0 = drawn back, 1 = closed (as `set_curtains_closed`).
func set_front_curtains_closed(amount: float) -> void:
	_front_curtain_amount = clampf(amount, 0.0, 1.0)
	var stretch: float = lerpf(1.0, _front_curtain_closed_scale, _front_curtain_amount) \
			* lerpf(1.0, CURTAIN_TUCKED, float(_curtain_tuck.get("front_window", 0.0)))
	for index: int in range(_front_curtains.size()):
		_front_curtains[index].transform = _front_curtain_rest[index].scaled_local(Vector3(stretch, 1.0, 1.0))
	if _front_curtain_material != null:
		_front_curtain_material.uv1_scale = Vector3(stretch, 1.0, 1.0)


## Glass in the two windows (a sheen and frost in the panes' corners), in the plane of each sash.
func _build_glass() -> void:
	for key: String in ["window", "front_window"]:
		var info: Dictionary = data.get(key, {})
		if not (info.has("center") and info.has("normal") and info.has("width") and info.has("height")):
			continue
		var inward: Vector3 = _vec(info["normal"]).normalized()
		var size: Vector2 = Vector2(float(info["width"]) - GLASS_INSET, float(info["height"]) - GLASS_INSET)
		var quad: QuadMesh = QuadMesh.new()
		quad.size = size
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = GLASS_SHADER
		material.set_shader_parameter(&"glass_size", size)
		quad.material = material
		var glass: MeshInstance3D = MeshInstance3D.new()
		glass.name = "Glass_" + key
		glass.mesh = quad
		glass.layers = LAYER_STATIC
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The quad faces +Z: turn that into the room, and set it out into the wall where the sash stands.
		glass.transform = Transform3D(Basis.looking_at(-inward, Vector3.UP), _vec(info["center"]) - inward * glass_depth())
		add_child(glass)


## The door leaf (a loose prop of the room build), shut on its hinge.
func _build_door() -> void:
	var door: Dictionary = data.get("door", {})
	if not door.has("mesh"):
		return
	_door_leaf = make_prop_visual(String(door["mesh"]))
	if _door_leaf == null:
		return
	_door_leaf.name = "DoorLeaf"
	_door_rest = transform_from(door["transform"])
	_door_leaf.transform = _door_rest
	add_child(_door_leaf)
	# Solid sub-threshold draft seal extending below y = 0 so the threshold bevel never exposes a hairline crack.
	if door.has("center"):
		var sill: MeshInstance3D = MeshInstance3D.new()
		sill.name = "DoorThresholdSeal"
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(door_width() + 0.06, 0.034, 0.14)
		sill.mesh = box
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.11, 0.075, 0.05)
		mat.roughness = 0.92
		mat.metallic_specular = 0.15
		sill.material_override = mat
		sill.layers = LAYER_STATIC | LAYER_DYNAMIC
		sill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var dc: Vector3 = _vec(door["center"])
		sill.position = Vector3(dc.x, -0.004, dc.z + 0.06)
		add_child(sill)


## Things that stand where they are (grandpa's crate and its lid, the boards by the games shelf): a mesh lit like the
## loose props, inside a solid body where the thing has a box. Empty for an unknown id.
func fixture(fixture_id: String) -> Node3D:
	return _fixtures.get(fixture_id)


## The box of a fixture in the room: its size and where its middle stands. Empty when it has none.
func fixture_box(fixture_id: String) -> Dictionary:
	for entry: Dictionary in data.get("fixtures", []):
		if String(entry["id"]) == fixture_id and entry.has("box"):
			var at: Transform3D = transform_from(entry["transform"])
			return {"size": _vec(entry["box"]["size"]), "transform": Transform3D(at.basis, at * _vec(entry["box"]["center"]))}
	return {}


func _build_fixtures() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "Fixtures"
	add_child(holder)
	for entry: Dictionary in data.get("fixtures", []):
		var visual: MeshInstance3D = make_prop_visual(String(entry["mesh"]))
		if visual == null:
			continue
		var node: Node3D = Node3D.new()
		if entry.has("box"):
			var body: StaticBody3D = StaticBody3D.new()
			body.collision_layer = PHYSICS_WORLD
			body.collision_mask = 0
			var box: BoxShape3D = BoxShape3D.new()
			box.size = _vec(entry["box"]["size"])
			var shape: CollisionShape3D = CollisionShape3D.new()
			shape.shape = box
			shape.position = _vec(entry["box"]["center"])
			body.add_child(shape)
			node = body
		node.name = String(entry["id"])
		node.transform = transform_from(entry["transform"])
		node.add_child(visual)
		holder.add_child(node)
		_fixtures[String(entry["id"])] = node


func _build_static_props() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "Props"
	add_child(holder)
	for prop: Dictionary in prop_definitions():
		for mesh_name: String in prop_mesh_names(prop):
			var visual: MeshInstance3D = make_prop_visual(mesh_name)
			if visual != null:
				visual.transform = transform_from(prop["transform"])
				holder.add_child(visual)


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
		_key_light.spot_attenuation = 1.75
		_key_light.spot_angle = float(key["angle_deg"])
		_key_light.spot_angle_attenuation = RoomLook.KEY_ANGLE_ATTENUATION
		_key_light.shadow_enabled = true
		_key_light.shadow_blur = RoomLook.KEY_SHADOW_BLUR
		_key_light.shadow_bias = 0.015
		_key_light.shadow_normal_bias = 0.75
		_key_light.light_cull_mask = LAYER_STATIC | LAYER_DYNAMIC
		lights.add_child(_key_light)
		# Soft ceiling bounce for characters and loose props, following the pendant lamp level.
		_key_bounce = OmniLight3D.new()
		_key_bounce.name = "PendantBounce"
		_key_bounce.position = Vector3(0.0, 2.25, 0.0)
		_key_bounce.light_color = _color(key["color"])
		_key_bounce.light_energy = RoomLook.PENDANT_BOUNCE_ENERGY
		_key_bounce.omni_range = 7.5
		_key_bounce.omni_attenuation = 1.2
		_key_bounce.shadow_enabled = false
		_key_bounce.light_specular = 0.15
		_key_bounce.light_cull_mask = LAYER_DYNAMIC
		lights.add_child(_key_bounce)
	var fire: Dictionary = data.get("fire_light", {})
	if not fire.is_empty():
		# The room gets the firelight from its lightmap; this shadowed spot lights characters and loose props
		# from the stove's front so furniture naturally blocks firelight instead of shining through walls/sofas.
		var fire_spot: SpotLight3D = SpotLight3D.new()
		fire_spot.name = "FireLight"
		var fire_pos: Vector3 = _vec(fire["position"])
		fire_spot.position = fire_pos
		fire_spot.basis = Basis.looking_at((Vector3(0.0, 0.72, 0.0) - fire_pos).normalized(), Vector3.UP)
		_fire_color = _color(fire["color"])
		fire_spot.light_color = _fire_color
		_fire_energy = float(fire["energy"])
		fire_spot.spot_range = float(fire["range"]) + 0.8
		fire_spot.spot_attenuation = 1.4
		fire_spot.spot_angle = 85.0
		fire_spot.spot_angle_attenuation = 1.35
		fire_spot.shadow_enabled = true
		fire_spot.shadow_blur = 2.6
		fire_spot.shadow_bias = 0.02
		fire_spot.shadow_normal_bias = 0.8
		fire_spot.light_specular = 0.22
		fire_spot.light_cull_mask = LAYER_DYNAMIC
		_fire_light = fire_spot
		lights.add_child(_fire_light)
	for fill: Dictionary in data.get("fill_lights", []):
		# A fill with a direction (a neon sign on a wall) lights only what is in front of it.
		var light: Light3D = null
		if fill.has("direction"):
			var spot: SpotLight3D = SpotLight3D.new()
			spot.spot_range = float(fill["range"])
			spot.spot_attenuation = 1.45
			spot.spot_angle = float(fill.get("spot_angle", 65.0))
			spot.spot_angle_attenuation = 1.15
			light = spot
		else:
			var omni: OmniLight3D = OmniLight3D.new()
			omni.omni_range = float(fill["range"])
			omni.omni_attenuation = 1.35
			light = omni
		light.name = "Fill_%s" % fill["id"]
		light.position = _vec(fill["position"])
		if fill.has("direction"):
			light.basis = Basis.looking_at(_vec(fill["direction"]), Vector3.UP)
		light.light_color = _color(fill["color"])
		_fill_energy[String(fill["id"])] = float(fill["energy"])
		light.light_energy = float(fill["energy"]) * RoomLook.FILL_LIGHT_SCALE
		light.shadow_enabled = false
		light.light_specular = 0.18
		light.light_cull_mask = LAYER_DYNAMIC
		light.visible = _fills_enabled and not _fills_off.has(String(fill["id"]))
		lights.add_child(light)
		_fill_lights.append(light)
		_fill_by_id[String(fill["id"])] = light


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = RoomLook.BACKGROUND_COLOR
	var outside: Dictionary = data.get("exterior", {})
	if outside.has("moon_direction"):
		# The night sky behind the window and the door. It only draws the background: the ambient stays a flat
		# colour and reflections stay off, so the sky does not light the room.
		var sky_material: ShaderMaterial = ShaderMaterial.new()
		sky_material.shader = SKY_SHADER
		sky_material.set_shader_parameter(&"horizon_color", RoomLook.HAZE_COLOR)
		sky_material.set_shader_parameter(&"zenith_color", RoomLook.SKY_ZENITH)
		sky_material.set_shader_parameter(&"moon_direction", -_vec(outside["moon_direction"]).normalized())
		sky_material.set_shader_parameter(&"sky_energy", RoomLook.SKY_ENERGY)
		var sky: Sky = Sky.new()
		sky.sky_material = sky_material
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		environment.sky = sky
		environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = RoomLook.AMBIENT_COLOR
	_update_ambient()
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = RoomLook.EXPOSURE
	environment.glow_enabled = true
	environment.glow_intensity = RoomLook.GLOW_INTENSITY
	environment.glow_bloom = RoomLook.GLOW_BLOOM
	environment.glow_hdr_threshold = RoomLook.GLOW_THRESHOLD
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.ssao_enabled = true
	environment.ssao_radius = 0.42
	environment.ssao_intensity = 1.25
	environment.ssao_power = 1.6
	environment.ssao_detail = 0.45
	environment.ssao_horizon = 0.08
	environment.ssao_light_affect = 0.35
	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.name = "Atmosphere"
	world_environment.environment = environment
	add_child(world_environment)


func _build_devices() -> void:
	if not data.has("devices"):
		return
	devices = RoomDevices.new()
	devices.name = "Devices"
	add_child(devices)
	devices.setup(self)
	if devices.has_part(StoveView.DOOR) and (data.get("anchors", {}) as Dictionary).has(StoveView.ANCHOR):
		stove = StoveView.new()
		stove.name = "Stove"
		add_child(stove)
		stove.setup(self)


func _build_exterior() -> void:
	if not data.has("exterior"):
		return
	exterior = RoomExterior.new()
	exterior.name = "Exterior"
	add_child(exterior)
	exterior.setup(data["exterior"])


func _texture(file_name: String) -> Texture2D:
	return load(RoomLook.TEXTURE_DIR + file_name)


static func _vec(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


static func _color(values: Array) -> Color:
	return Color(float(values[0]), float(values[1]), float(values[2]))   # sRGB, as Light3D expects


static func _facing_transform(origin: Vector3, facing: Vector3) -> Transform3D:
	# Characters look along +Z, so turn +Z onto the facing direction.
	return Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.z)), origin)
