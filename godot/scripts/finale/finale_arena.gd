class_name FinaleArena
extends Node3D
## The world outside the clubhouse in the zombie finale (`tools/build_arena.py` builds it into `assets/arena/`): the
## house from outside, the yard, the lane and the road home with its wrecks, lit for the night, with walls, a navigation
## mesh, lamps, snow and the burning house in the distance. It replaces the room's own exterior (the same yard, drawn
## unlit for the view from the window), which `setup()` hides.
##
## Lights: the lamps and the moon light only the characters (the arena's moonlight and lamp light are baked into its
## vertex colours); the porch lantern, the fire, the muzzle flash and the torch light everything.

const ASSET_DIR: String = "res://assets/arena/"
## Physics layers of the finale, besides `ClubhouseRoom`'s: walls only the living bump into (the road's blockade),
## the zombies' hit boxes and the zombies' bodies.
const PHYSICS_PARTY: int = 32
const PHYSICS_HITBOX: int = 64
const PHYSICS_ZOMBIE: int = 128
const NIGHT_SHADER: Shader = preload("res://shaders/exterior_night.gdshader")
const ADD_SHADER: Shader = preload("res://shaders/night_add.gdshader")
const GLOW_SHADER: Shader = preload("res://shaders/exterior_glow.gdshader")
const ROOM_EXTERIOR_MESHES: PackedStringArray = ["Room_Exterior", "Room_ExteriorAdd", "Room_ExteriorGlow", "Room_ExteriorShadow"]
const GROUND_MESH: String = "Arena_GroundCollision"
const GATE_MESH: String = "Arena_Gate"
## The gate stands open towards the house (degrees about its hinge).
const GATE_OPEN_DEG: float = 100.0
## Depth fog: clear near by, thick far off; the lamps on the road home fade into it.
const FOG_BEGIN: float = 3.0
const FOG_END: float = 42.0
const FOG_DENSITY: float = 0.96
const FOG_CURVE: float = 0.75
const FOG_SKY_AFFECT: float = 0.55
## Moonlit fog: a little lighter than the sky at the horizon, so far things fade into grey, not into black.
const FOG_COLOR: Color = Color(0.085, 0.10, 0.15)
## The moonlight in the vertex colours is drawn darker than from the window: the night outside is darker.
const NIGHT_ENERGY: float = 0.40
## Light for the characters outside: the moon (from the arena's moon direction) and a cold ambient.
const MOON_COLOR: Color = Color(0.62, 0.72, 1.0)
const MOON_ENERGY: float = 0.32
const OUTSIDE_AMBIENT_COLOR: Color = Color(0.50, 0.60, 0.86)
const OUTSIDE_AMBIENT_ENERGY: float = 0.09
const LAMP_SCALE: float = 1.0
## The lamp on the road home that flickers.
const FLICKER_LAMP: String = "road_2"
const FIRE_COLOR: Color = Color(1.0, 0.52, 0.18)
const FIRE_ENERGY: float = 7.0
const FIRE_RANGE: float = 16.0
## Snow around the camera: a box this big, this many flakes a square metre.
const SNOW_BOX: Vector3 = Vector3(34.0, 8.0, 34.0)
const SNOW_PER_M2: float = 3.2
const SNOW_FALL_SPEED: float = 0.8
const SNOW_SIZE: float = 0.03
const SNOW_COLOR: Color = Color(0.55, 0.60, 0.72)
## The house (and its roof) that the snow does not fall through, Godot coordinates.
const HOUSE_BOX_CENTER: Vector3 = Vector3(0.0, 3.0, 0.4)
const HOUSE_BOX_SIZE: Vector3 = Vector3(7.6, 6.2, 9.2)
const NAV_CELL_SIZE: float = 0.15
const NAV_CELL_HEIGHT: float = 0.1

## The gate leaf stands open (the finale); the title screen sets this false before `setup()` to keep it shut.
var gate_open: bool = true
## Parsed `arena.json` (Godot coordinates).
var data: Dictionary = {}
var collision: StaticBody3D = null
var party_walls: StaticBody3D = null
var navigation: NavigationRegion3D = null
var moon: DirectionalLight3D = null
var fire_light: OmniLight3D = null
var lamps: Dictionary[String, OmniLight3D] = {}
## Material names of the arena model that have no look here (should stay empty).
var missing_materials: PackedStringArray = PackedStringArray()

var _model: Node3D = null
var _snow: GPUParticles3D = null
var _weather: RoomExterior = null
var _lamp_energy: Dictionary[String, float] = {}
var _time: float = 0.0
var _flicker_next: float = 0.0
var _flicker_off_left: float = 0.0


static func assets_available() -> bool:
	return FileAccess.file_exists(ASSET_DIR + "arena.json") and ResourceLoader.exists(ASSET_DIR + "arena.glb")


## Builds everything over `room`: call once, after the room is in the tree.
func setup(room: ClubhouseRoom) -> bool:
	if not assets_available():
		push_error("FinaleArena: arena assets are missing. Run `python tools/build_arena.py`, then the Godot import.")
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ASSET_DIR + "arena.json"))
	if not parsed is Dictionary:
		push_error("FinaleArena: arena.json is not valid.")
		return false
	data = parsed
	for mesh_name: String in ROOM_EXTERIOR_MESHES:
		var mesh: MeshInstance3D = room.model_mesh(mesh_name)
		if mesh != null:
			mesh.visible = false
	if room.exterior != null:
		for snow: GPUParticles3D in room.exterior.snow_systems:
			snow.visible = false
			snow.emitting = false
	_build_model()
	_build_collision()
	_build_weather()
	_build_lights()
	if room.environment != null:
		apply_fog(room.environment)
	return true


## The depth fog of the night outside (the room's environment is shared with the arena).
func apply_fog(environment: Environment) -> void:
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = FOG_COLOR
	environment.fog_light_energy = 1.0
	environment.fog_density = FOG_DENSITY
	environment.fog_depth_begin = FOG_BEGIN
	environment.fog_depth_end = FOG_END
	environment.fog_depth_curve = FOG_CURVE
	environment.fog_sky_affect = FOG_SKY_AFFECT


func _process(delta: float) -> void:
	_time += delta
	var camera: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if camera != null and _snow != null:
		var eye: Vector3 = camera.global_position
		_snow.global_position = Vector3(eye.x, maxf(eye.y + 5.5, 6.5), eye.z)
	if fire_light != null:
		var wander: float = 0.5 * sin(_time * 7.3) + 0.3 * sin(_time * 17.9 + 1.1) + 0.2 * sin(_time * 31.0 + 0.3)
		fire_light.light_energy = FIRE_ENERGY * (1.0 + 0.22 * wander)
	var lamp: OmniLight3D = lamps.get(FLICKER_LAMP, null)
	if lamp != null:
		if _flicker_off_left > 0.0:
			_flicker_off_left -= delta
			lamp.visible = _flicker_off_left <= 0.0
		elif _time >= _flicker_next:
			_flicker_off_left = randf_range(0.04, 0.18)
			_flicker_next = _time + randf_range(0.2, 3.5)
			lamp.visible = false


# --------------------------------------------------------------------------------------------
# What the game asks
# --------------------------------------------------------------------------------------------

## A named point of the arena (`arena.json` "points"), Vector3.ZERO when unknown.
func point(point_name: String) -> Vector3:
	var points: Dictionary = data.get("points", {})
	if not points.has(point_name):
		push_warning("FinaleArena: no point '%s'." % point_name)
		return Vector3.ZERO
	return ClubhouseRoom._vec(points[point_name])


## The spawn points of a group ("road", "lane_west", "lane_east", "field", "forest_north", "forest_west", "woodshed").
func spawn_points(group: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for spawn: Dictionary in data.get("spawns", []):
		if String(spawn["group"]) == group:
			out.append(ClubhouseRoom._vec(spawn["position"]))
	return out


func spawn_groups() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for spawn: Dictionary in data.get("spawns", []):
		if not out.has(String(spawn["group"])):
			out.append(String(spawn["group"]))
	return out


## Is the point inside the arena's invisible walls (in plan)?
func inside_border(p: Vector3) -> bool:
	var border: Dictionary = data.get("border", {})
	if border.is_empty():
		return true
	var low: Vector3 = ClubhouseRoom._vec(border["min"])
	var high: Vector3 = ClubhouseRoom._vec(border["max"])
	return p.x >= low.x and p.x <= high.x and p.z >= low.z and p.z <= high.z


## The ground (or whatever solid is under) below a point; `fallback` when nothing is.
func ground_height(x: float, z: float, fallback: float = 0.0) -> float:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(x, 30.0, z), Vector3(x, -10.0, z))
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
	var hit: Dictionary = space.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else fallback


## A point on the navigation mesh nearest to `p` (p itself before the mesh is baked).
func on_navigation(p: Vector3) -> Vector3:
	if navigation == null or navigation.navigation_mesh == null or navigation.navigation_mesh.get_polygon_count() == 0:
		return p
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

func _build_model() -> void:
	var scene: PackedScene = load(ASSET_DIR + "arena.glb")
	_model = scene.instantiate()
	_model.name = "Model"
	add_child(_model)
	var materials: Dictionary[String, ShaderMaterial] = {}
	for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance: MeshInstance3D = node
		if String(mesh_instance.name) == GROUND_MESH:
			mesh_instance.visible = false
			continue
		mesh_instance.layers = ClubhouseRoom.LAYER_STATIC
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for surface: int in range(mesh_instance.mesh.get_surface_count()):
			var source: Material = mesh_instance.mesh.surface_get_material(surface)
			var mat_name: String = source.resource_name if source != null else ""
			if not materials.has(mat_name):
				materials[mat_name] = _make_material(mat_name)
			if materials[mat_name] != null:
				mesh_instance.set_surface_override_material(surface, materials[mat_name])
	var gate: MeshInstance3D = _model.find_child(GATE_MESH, true, false) as MeshInstance3D
	if gate != null and gate_open:
		var hinge: Vector3 = point("gate_hinge")
		gate.transform = Transform3D(Basis.IDENTITY, hinge) * Transform3D(Basis(Vector3.UP, deg_to_rad(GATE_OPEN_DEG)), Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -hinge) * gate.transform


func _make_material(mat_name: String) -> ShaderMaterial:
	if not RoomLook.EXTERIOR.has(mat_name):
		push_warning("FinaleArena: material '%s' has no look entry." % mat_name)
		missing_materials.append(mat_name)
		return null
	var cfg: Dictionary = RoomLook.EXTERIOR[mat_name]
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.resource_name = mat_name
	match String(cfg["shader"]):
		"exterior":
			mat.shader = NIGHT_SHADER
		"exterior_add":
			mat.shader = ADD_SHADER
		_:
			mat.shader = GLOW_SHADER
	mat.set_shader_parameter(&"energy", NIGHT_ENERGY if String(cfg["shader"]) == "exterior" else float(cfg["energy"]))
	return mat


func _build_collision() -> void:
	collision = StaticBody3D.new()
	collision.name = "Collision"
	collision.collision_layer = ClubhouseRoom.PHYSICS_WORLD
	collision.collision_mask = 0
	add_child(collision)
	party_walls = StaticBody3D.new()
	party_walls.name = "PartyWalls"
	party_walls.collision_layer = PHYSICS_PARTY
	party_walls.collision_mask = 0
	add_child(party_walls)
	var ground: MeshInstance3D = _model.find_child(GROUND_MESH, true, false) as MeshInstance3D
	if ground != null:
		var trimesh: ConcavePolygonShape3D = ground.mesh.create_trimesh_shape()
		trimesh.backface_collision = true
		var ground_shape: CollisionShape3D = CollisionShape3D.new()
		ground_shape.name = "Ground"
		ground_shape.shape = trimesh
		collision.add_child(ground_shape)
		ground_shape.global_transform = ground.global_transform
	else:
		push_warning("FinaleArena: no ground mesh '%s'." % GROUND_MESH)
	for box: Dictionary in data.get("boxes", []):
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = ClubhouseRoom._vec(box["size"])
		var node: CollisionShape3D = CollisionShape3D.new()
		node.shape = shape
		node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(box["yaw_deg"]))), ClubhouseRoom._vec(box["center"]))
		(party_walls if String(box["who"]) == "party" else collision).add_child(node)
	var round_things: Array = []
	round_things.append_array(data.get("cylinders", []))
	var pines: Variant = data.get("pine_colliders", [])
	if pines is Array:
		round_things.append_array(pines)
	for cylinder: Dictionary in round_things:
		var shape: CylinderShape3D = CylinderShape3D.new()
		shape.radius = float(cylinder["radius"])
		shape.height = float(cylinder["height"])
		var node: CollisionShape3D = CollisionShape3D.new()
		node.shape = shape
		node.position = ClubhouseRoom._vec(cylinder["center"])
		collision.add_child(node)


## Bakes the walkable area of the arena and of `room` (its collision must exist) for the zombies. A second or so.
func bake_navigation() -> void:
	var mesh: NavigationMesh = NavigationMesh.new()
	mesh.cell_size = NAV_CELL_SIZE
	mesh.cell_height = NAV_CELL_HEIGHT
	mesh.agent_radius = 0.3
	mesh.agent_height = 1.6
	mesh.agent_max_climb = 0.4
	mesh.agent_max_slope = 40.0
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = ClubhouseRoom.PHYSICS_WORLD
	mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	var border: Dictionary = data.get("border", {})
	if not border.is_empty():
		var low: Vector3 = ClubhouseRoom._vec(border["min"])
		var high: Vector3 = ClubhouseRoom._vec(border["max"])
		mesh.filter_baking_aabb = AABB(low - Vector3(1.0, 2.0, 1.0), high - low + Vector3(2.0, 6.0, 2.0))
	var source: NavigationMeshSourceGeometryData3D = NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, get_parent())
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	var map: RID = get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map, NAV_CELL_SIZE)
	NavigationServer3D.map_set_cell_height(map, NAV_CELL_HEIGHT)
	navigation = NavigationRegion3D.new()
	navigation.name = "Navigation"
	navigation.navigation_mesh = mesh
	add_child(navigation)


func _build_lights() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "Lights"
	add_child(holder)
	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	var direction: Vector3 = ClubhouseRoom._vec(data.get("moon_direction", [-0.8, -0.56, 0.22])).normalized()
	moon.basis = Basis.looking_at(direction, Vector3.UP if absf(direction.y) < 0.99 else Vector3.FORWARD)
	moon.light_color = MOON_COLOR
	moon.light_energy = MOON_ENERGY
	moon.light_cull_mask = ClubhouseRoom.LAYER_DYNAMIC
	moon.shadow_enabled = false
	moon.light_specular = 0.2
	holder.add_child(moon)
	for lamp: Dictionary in data.get("lamps", []):
		var light: OmniLight3D = OmniLight3D.new()
		var id: String = String(lamp["id"])
		light.name = "Lamp_%s" % id
		light.position = ClubhouseRoom._vec(lamp["position"])
		light.light_color = ClubhouseRoom._color(lamp["color"])
		light.light_energy = float(lamp["energy"]) * LAMP_SCALE
		light.omni_range = float(lamp["range"])
		light.omni_attenuation = 1.6
		light.light_specular = 0.25
		light.shadow_enabled = false
		light.light_cull_mask = ClubhouseRoom.LAYER_DYNAMIC | (ClubhouseRoom.LAYER_STATIC if bool(lamp.get("lights_world", false)) else 0)
		holder.add_child(light)
		lamps[id] = light
		_lamp_energy[id] = light.light_energy
	var fires: Array = data.get("fires", [])
	if not fires.is_empty():
		var fire: Dictionary = fires[0]
		fire_light = OmniLight3D.new()
		fire_light.name = "Fire"
		fire_light.position = ClubhouseRoom._vec(fire["position"]) + Vector3.UP * 1.5
		fire_light.light_color = FIRE_COLOR
		fire_light.light_energy = FIRE_ENERGY
		fire_light.omni_range = FIRE_RANGE
		fire_light.omni_attenuation = 1.4
		fire_light.shadow_enabled = false
		fire_light.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		holder.add_child(fire_light)
		add_child(_embers(ClubhouseRoom._vec(fire["position"]), float(fire.get("radius", 3.0))))


func _build_weather() -> void:
	_weather = RoomExterior.new()
	_weather.name = "Weather"
	add_child(_weather)
	_weather.setup({"chimneys": data.get("chimneys", [])})
	var flake: QuadMesh = QuadMesh.new()
	flake.size = Vector2.ONE * SNOW_SIZE
	var flake_material: StandardMaterial3D = _weather._soft_material(SNOW_COLOR, BaseMaterial3D.BILLBOARD_PARTICLES)
	flake_material.disable_fog = false
	flake.material = flake_material
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(SNOW_BOX.x * 0.5, 0.3, SNOW_BOX.z * 0.5)
	process.direction = Vector3.DOWN
	process.spread = 10.0
	process.initial_velocity_min = SNOW_FALL_SPEED * 0.8
	process.initial_velocity_max = SNOW_FALL_SPEED * 1.25
	process.gravity = RoomExterior.WIND * 1.4
	process.damping_min = 0.1
	process.damping_max = 0.25
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.7
	process.turbulence_noise_scale = 2.5
	process.turbulence_influence_min = 0.02
	process.turbulence_influence_max = 0.07
	process.scale_min = 0.6
	process.scale_max = 1.5
	process.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	_snow = GPUParticles3D.new()
	_snow.name = "Snowfall"
	var lifetime: float = SNOW_BOX.y / SNOW_FALL_SPEED
	_snow.amount = int(SNOW_BOX.x * SNOW_BOX.z * SNOW_PER_M2)
	_snow.lifetime = lifetime
	_snow.preprocess = lifetime
	_snow.process_material = process
	_snow.draw_pass_1 = flake
	_snow.collision_base_size = 0.02
	_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snow.visibility_aabb = AABB(Vector3(-SNOW_BOX.x * 0.5 - 3.0, -SNOW_BOX.y - 6.0, -SNOW_BOX.z * 0.5 - 3.0), SNOW_BOX + Vector3(6.0, 8.0, 6.0))
	_snow.position = Vector3(0.0, 6.5, 6.0)
	add_child(_snow)
	var roof: GPUParticlesCollisionBox3D = GPUParticlesCollisionBox3D.new()
	roof.name = "HouseSnowCover"
	roof.size = HOUSE_BOX_SIZE
	roof.position = HOUSE_BOX_CENTER
	add_child(roof)


## Sparks rising from the burning house.
func _embers(base: Vector3, radius: float) -> GPUParticles3D:
	var spark: QuadMesh = QuadMesh.new()
	spark.size = Vector2.ONE * 0.09
	var spark_material: StandardMaterial3D = _weather_material(Color(1.0, 0.55, 0.2))
	spark.material = spark_material
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(radius, 1.0, radius * 0.8)
	process.direction = Vector3.UP
	process.spread = 25.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 2.8
	process.gravity = RoomExterior.WIND * 4.0 + Vector3.UP * 0.4
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 1.5
	process.scale_min = 0.5
	process.scale_max = 1.3
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(4.0, 2.2, 0.8, 1.0))
	fade.set_color(1, Color(1.0, 0.3, 0.1, 0.0))
	var fade_texture: GradientTexture1D = GradientTexture1D.new()
	fade_texture.gradient = fade
	fade_texture.use_hdr = true
	process.color_ramp = fade_texture
	var embers: GPUParticles3D = GPUParticles3D.new()
	embers.name = "Embers"
	embers.amount = 70
	embers.lifetime = 3.5
	embers.preprocess = 3.5
	embers.process_material = process
	embers.draw_pass_1 = spark
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	embers.position = base + Vector3.UP * 1.5
	embers.visibility_aabb = AABB(Vector3(-8.0, -2.0, -8.0), Vector3(16.0, 16.0, 16.0))
	return embers


func _weather_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = _weather._soft_material(color, BaseMaterial3D.BILLBOARD_PARTICLES)
	mat.disable_fog = true
	return mat
