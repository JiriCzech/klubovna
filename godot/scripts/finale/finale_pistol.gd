class_name FinalePistol
extends Node3D
## The 9 mm police pistol as a thing in the hand (`assets/arena/items.glb`): frame, slide and magazine, the muzzle
## flash and its light, the casing thrown out, the slide locked back when the magazine is empty, the magazine dropped
## and pushed in on a reload. The rounds and the hits are `FinaleState`'s and the scene's; this is how a shot looks.
## Item axes: forward -Z, up +Y, origin at the grip. Also hands out the other items' meshes (`item_mesh`).

const ITEMS_SCENE: String = "res://assets/arena/items.glb"
const ITEMS_JSON: String = "res://assets/arena/arena.json"
const FLASH_SECONDS: float = 0.05
const FLASH_ENERGY: float = 4.0
const FLASH_RANGE: float = 7.0
const FLASH_COLOR: Color = Color(1.0, 0.78, 0.45)
const SLIDE_BACK_SECONDS: float = 0.035
const SLIDE_RETURN_SECONDS: float = 0.07
const KICK_DECAY: float = 11.0
const KICK_SPRING_STIFFNESS: float = 280.0
const KICK_SPRING_DAMPING: float = 22.0
const MAX_CASINGS: int = 16
const CASING_LIFETIME: float = 9.0

static var _meshes: Dictionary[String, Mesh] = {}
static var _info: Dictionary = {}
static var _flash_mat_cache: StandardMaterial3D = null
static var _flash_mesh_cache: ArrayMesh = null
static var _casing_mat_cache: StandardMaterial3D = null


static func clear_caches() -> void:
	_meshes.clear()
	_flash_mat_cache = null
	_flash_mesh_cache = null
	_casing_mat_cache = null

## Recoil now (0..1.4, synced from the gun spring): the holder adds `kick_transform()` to where it holds the gun.
var kick: float = 0.0
var muzzle: Node3D = null
var locked_back: bool = false
var audio: FinaleAudio = null
## Fired out in the open: the casing falls into snow, not onto the room's boards (the holder sets it).
var outside: bool = false

var _slide: MeshInstance3D = null
var _mag: MeshInstance3D = null
var _flash_light: OmniLight3D = null
var _flash_sprite: MeshInstance3D = null
var _smoke: GPUParticles3D = null
var _flash_left: float = 0.0
var _kick_pos: float = 0.0
var _kick_vel: float = 0.0
var _roll_pos: float = 0.0
var _roll_vel: float = 0.0
var _casings: Array = []
var _slide_tween: Tween = null
var _reload_tween: Tween = null
var _eject: Vector3 = Vector3(0.016, 0.06, -0.03)
var _slide_travel: float = 0.028
var _mag_drop: float = 0.12


## A mesh of `items.glb` by its object name ("Item_GunFrame", "Item_Hatchet", "Item_Torch", ...), null without it.
static func item_mesh(object_name: String) -> Mesh:
	if _meshes.is_empty():
		if not ResourceLoader.exists(ITEMS_SCENE):
			push_error("FinalePistol: %s is missing (run tools/build_arena.py)." % ITEMS_SCENE)
			return null
		var scene: Node = (load(ITEMS_SCENE) as PackedScene).instantiate()
		for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
			_meshes[String(node.name)] = (node as MeshInstance3D).mesh
		scene.free()
	return _meshes.get(object_name, null)


## What `arena.json` says about the items (the pistol's muzzle, the torch's lens, the hatchet's edge).
static func item_info(item: String) -> Dictionary:
	if _info.is_empty() and FileAccess.file_exists(ITEMS_JSON):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ITEMS_JSON))
		if parsed is Dictionary:
			_info = (parsed as Dictionary).get("items", {})
	return _info.get(item, {})


## A mesh instance of an item, lit like the characters.
static func make_item(object_name: String) -> MeshInstance3D:
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = object_name.trim_prefix("Item_")
	visual.mesh = item_mesh(object_name)
	visual.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	return visual


func _ready() -> void:
	var info: Dictionary = item_info("pistol")
	var muzzle_point: Vector3 = ClubhouseRoom._vec(info.get("muzzle", [0.0, 0.046, -0.13]))
	_eject = ClubhouseRoom._vec(info.get("eject", [0.016, 0.06, -0.03]))
	_slide_travel = float(info.get("slide_travel", 0.028))
	_mag_drop = float(info.get("mag_drop", 0.12))
	add_child(make_item("Item_GunFrame"))
	_slide = make_item("Item_GunSlide")
	add_child(_slide)
	_mag = make_item("Item_GunMag")
	add_child(_mag)
	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = muzzle_point
	add_child(muzzle)
	_flash_light = OmniLight3D.new()
	_flash_light.name = "FlashLight"
	_flash_light.light_color = FLASH_COLOR
	_flash_light.light_energy = FLASH_ENERGY
	_flash_light.omni_range = FLASH_RANGE
	_flash_light.omni_attenuation = 1.2
	_flash_light.shadow_enabled = false
	_flash_light.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	_flash_light.visible = false
	_flash_light.position = Vector3(0.0, 0.0, -0.05)
	muzzle.add_child(_flash_light)
	_flash_sprite = MeshInstance3D.new()
	_flash_sprite.name = "Flash"
	_flash_sprite.mesh = _build_flash_mesh()
	_flash_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_sprite.position = Vector3(0.0, 0.0, -0.015)
	_flash_sprite.visible = false
	muzzle.add_child(_flash_sprite)
	_smoke = _build_smoke()
	muzzle.add_child(_smoke)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	_kick_vel += (-KICK_SPRING_STIFFNESS * _kick_pos - KICK_SPRING_DAMPING * _kick_vel) * dt
	_kick_pos = clampf(_kick_pos + _kick_vel * dt, -0.25, 1.4)
	_roll_vel += (-KICK_SPRING_STIFFNESS * 0.85 * _roll_pos - KICK_SPRING_DAMPING * 0.9 * _roll_vel) * dt
	_roll_pos = clampf(_roll_pos + _roll_vel * dt, -0.8, 0.8)
	if absf(_kick_pos) < 0.001 and absf(_kick_vel) < 0.01:
		_kick_pos = 0.0
		_kick_vel = 0.0
	if absf(_roll_pos) < 0.001 and absf(_roll_vel) < 0.01:
		_roll_pos = 0.0
		_roll_vel = 0.0
	kick = clampf(_kick_pos, 0.0, 1.4)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash_light.visible = false
			_flash_sprite.visible = false


## Where the holder should move the gun now: back, up, and rolled by the damped gun spring.
func kick_transform() -> Transform3D:
	var kick_basis: Basis = Basis(Vector3.RIGHT, deg_to_rad(18.0) * _kick_pos) * Basis(Vector3.BACK, deg_to_rad(5.0) * _roll_pos)
	return Transform3D(kick_basis, Vector3(0.0, 0.018 * maxf(_kick_pos, -0.1), 0.062 * maxf(_kick_pos, -0.12)))


func muzzle_world() -> Vector3:
	return muzzle.global_position if muzzle != null else global_position


## A round goes: the flash, the smoke wisp, the slide, the casing, the spring kick. `last` locks the slide back.
func fire(last: bool) -> void:
	_kick_vel = clampf(_kick_vel + 21.0, -28.0, 28.0)
	_roll_vel = clampf(_roll_vel + randf_range(-11.0, 11.0), -22.0, 22.0)
	kick = clampf(_kick_pos, 0.0, 1.4)
	_flash_left = FLASH_SECONDS
	_flash_light.visible = true
	_flash_sprite.visible = true
	_flash_sprite.rotation = Vector3(0.0, 0.0, randf() * TAU)
	_flash_sprite.scale = Vector3.ONE * randf_range(0.85, 1.25)
	if _smoke != null:
		_smoke.restart()
		_smoke.emitting = true
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = create_tween()
	_slide_tween.tween_property(_slide, "position:z", _slide_travel, SLIDE_BACK_SECONDS)
	if not last:
		_slide_tween.tween_property(_slide, "position:z", 0.0, SLIDE_RETURN_SECONDS)
	locked_back = last
	_throw_casing()


## The trigger on an empty magazine: only the click and a small twitch.
func click() -> void:
	_kick_vel = clampf(_kick_vel + 2.5, -10.0, 10.0)


## The magazine out and a new one in over `seconds`; the slide goes forward at the end if it was locked.
func reload(seconds: float) -> void:
	var out_time: float = seconds * 0.3
	var tween: Tween = create_tween()
	_reload_tween = tween
	tween.tween_callback(func() -> void: _play(&"clip_out"))
	tween.tween_property(_mag, "position", Vector3(0.0, -_mag_drop * 3.0, 0.02), out_time).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void: _mag.visible = false)
	tween.tween_interval(seconds * 0.25)
	tween.tween_callback(func() -> void:
		_mag.visible = true
		_mag.position = Vector3(0.0, -_mag_drop, 0.0))
	tween.tween_property(_mag, "position", Vector3.ZERO, seconds * 0.2).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _play(&"mag_in_1" if randf() < 0.5 else &"mag_in_2"))
	tween.tween_interval(seconds * 0.1)
	if locked_back:
		tween.tween_callback(func() -> void: _play(&"slide_release"))
		tween.tween_property(_slide, "position:z", 0.0, 0.06)
	tween.tween_callback(func() -> void: locked_back = false)


## The reload is broken off: the magazine sits in the gun again, the slide stays as it was.
func cancel_reload() -> void:
	if _reload_tween != null and _reload_tween.is_valid():
		_reload_tween.kill()
	_reload_tween = null
	_mag.visible = true
	_mag.position = Vector3.ZERO
	_slide.position.z = _slide_travel if locked_back else 0.0


func _play(sound: StringName) -> void:
	if audio != null:
		audio.play_at(sound, global_position, -4.0, randf_range(0.95, 1.05), 2.0)


func _throw_casing() -> void:
	var parent: Node = _world_parent()
	if parent == null:
		return
	var live_casings: Array = []
	for entry: Variant in _casings:
		if is_instance_valid(entry):
			live_casings.append(entry)
	_casings = live_casings
	while _casings.size() >= MAX_CASINGS:
		var old: Variant = _casings.pop_front()
		if is_instance_valid(old):
			(old as RigidBody3D).queue_free()
	var body: RigidBody3D = RigidBody3D.new()
	body.name = "Casing"
	body.collision_layer = ClubhouseRoom.PHYSICS_PROPS
	body.collision_mask = ClubhouseRoom.PHYSICS_WORLD
	body.mass = 0.012
	body.continuous_cd = true
	body.contact_monitor = true
	body.max_contacts_reported = 1
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CylinderShape3D = CylinderShape3D.new()
	capsule.radius = 0.006
	capsule.height = 0.02
	shape.shape = capsule
	body.add_child(shape)
	var visual: MeshInstance3D = make_item("Item_Casing")
	visual.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC | 4
	visual.material_override = _casing_material()
	visual.scale = Vector3.ONE * 1.45
	body.add_child(visual)
	parent.add_child(body)
	body.global_transform = Transform3D(global_basis.orthonormalized(), to_global(_eject))
	body.linear_velocity = (global_basis.x * randf_range(1.15, 1.55) + global_basis.y * randf_range(1.45, 1.85) - global_basis.z * randf_range(0.65, 1.05))
	body.angular_velocity = Vector3(randf_range(-30.0, 30.0), randf_range(-30.0, 30.0), randf_range(-30.0, 30.0))
	_casings.append(body)
	var landed: Array[bool] = [false]
	var body_ref: WeakRef = weakref(body)
	var self_ref: WeakRef = weakref(self)
	body.body_entered.connect(func(_other: Node) -> void:
		if landed[0]:
			return
		landed[0] = true
		var b: RigidBody3D = body_ref.get_ref() as RigidBody3D
		var p: FinalePistol = self_ref.get_ref() as FinalePistol
		if b != null and p != null and p.audio != null:
			var sound: StringName = (&"casing_soft_1" if randf() < 0.5 else &"casing_soft_2") if p.outside else &"casing_wood"
			p.audio.play_at(sound, b.global_position, -6.0, randf_range(0.9, 1.2), 1.5))
	var life_timer: Timer = Timer.new()
	life_timer.one_shot = true
	life_timer.wait_time = CASING_LIFETIME
	life_timer.autostart = true
	life_timer.timeout.connect(body.queue_free)
	body.add_child(life_timer)


## The node the 3D world is built under (the casing must not ride along with the gun).
func _world_parent() -> Node:
	var node: Node = get_parent()
	while node != null and not (node is SubViewport):
		node = node.get_parent()
	return node


func _build_smoke() -> GPUParticles3D:
	var smoke: GPUParticles3D = GPUParticles3D.new()
	smoke.name = "MuzzleSmoke"
	smoke.amount = 5
	smoke.lifetime = 0.55
	smoke.one_shot = true
	smoke.explosiveness = 0.90
	smoke.emitting = false
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 0.4, -1.0).normalized()
	process.spread = 28.0
	process.initial_velocity_min = 0.25
	process.initial_velocity_max = 0.70
	process.gravity = Vector3(0.0, 0.9, 0.0)
	process.damping_min = 0.8
	process.damping_max = 1.4
	process.scale_min = 0.7
	process.scale_max = 1.5
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.9))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var fade_tex: GradientTexture1D = GradientTexture1D.new()
	fade_tex.gradient = fade
	process.color_ramp = fade_tex
	smoke.process_material = process
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.11, 0.11)
	var puff: Gradient = Gradient.new()
	puff.set_color(0, Color(1.0, 1.0, 1.0, 0.9))
	puff.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	puff.add_point(0.45, Color(1.0, 1.0, 1.0, 0.45))
	var puff_tex: GradientTexture2D = GradientTexture2D.new()
	puff_tex.gradient = puff
	puff_tex.fill = GradientTexture2D.FILL_RADIAL
	puff_tex.fill_from = Vector2(0.5, 0.5)
	puff_tex.fill_to = Vector2(1.0, 0.5)
	puff_tex.width = 32
	puff_tex.height = 32
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.62, 0.66, 0.74, 0.24)
	mat.albedo_texture = puff_tex
	quad.material = mat
	smoke.draw_pass_1 = quad
	return smoke


static func _casing_material() -> StandardMaterial3D:
	if _casing_mat_cache == null:
		_casing_mat_cache = StandardMaterial3D.new()
		_casing_mat_cache.albedo_color = Color(0.92, 0.72, 0.30)
		_casing_mat_cache.metallic = 0.35
		_casing_mat_cache.roughness = 0.32
		_casing_mat_cache.emission_enabled = true
		_casing_mat_cache.emission = Color(0.85, 0.58, 0.18)
		_casing_mat_cache.emission_energy_multiplier = 0.35
	return _casing_mat_cache


static func _build_flash_mesh() -> ArrayMesh:
	if _flash_mesh_cache != null:
		return _flash_mesh_cache
	var mat: StandardMaterial3D = _flash_material()
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	# Front four-spike cross star plane (at z = -0.025).
	_add_flash_quad(st, Vector3(-0.075, -0.075, -0.025), Vector3(0.075, -0.075, -0.025),
			Vector3(0.075, 0.075, -0.025), Vector3(-0.075, 0.075, -0.025))
	# Two crossed axial flame jets reaching forward (-Z) from the barrel mouth.
	_add_flash_quad(st, Vector3(-0.038, 0.0, 0.0), Vector3(0.038, 0.0, 0.0),
			Vector3(0.016, 0.0, -0.115), Vector3(-0.016, 0.0, -0.115))
	_add_flash_quad(st, Vector3(0.0, -0.038, 0.0), Vector3(0.0, 0.038, 0.0),
			Vector3(0.0, 0.016, -0.115), Vector3(0.0, -0.016, -0.115))
	_flash_mesh_cache = st.commit()
	return _flash_mesh_cache


static func _add_flash_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(a)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(c)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(a)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(c)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(d)


static func _flash_material() -> StandardMaterial3D:
	if _flash_mat_cache != null:
		return _flash_mat_cache
	var size: int = 64
	var image: Image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size) * 0.5
	for y: int in range(size):
		for x: int in range(size):
			var u: float = (float(x) + 0.5 - half) / half
			var v: float = (float(y) + 0.5 - half) / half
			var r: float = Vector2(u, v).length()
			var angle: float = atan2(v, u)
			var spikes: float = pow(absf(cos(angle * 2.0)), 4.0) * 0.65 + pow(absf(sin(angle * 4.0)), 6.0) * 0.32
			var reach: float = 0.28 + spikes * 0.68
			var alpha: float = clampf(1.0 - r / maxf(reach, 0.05), 0.0, 1.0)
			alpha = alpha * alpha
			var hot: float = clampf(1.0 - r / 0.32, 0.0, 1.0)
			var col: Color = Color(1.0, lerpf(0.55, 0.98, hot), lerpf(0.18, 0.85, hot), alpha)
			image.set_pixel(x, y, col)
	image.generate_mipmaps()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(2.4, 1.65, 0.85)
	mat.albedo_texture = ImageTexture.create_from_image(image)
	mat.disable_fog = true
	_flash_mat_cache = mat
	return mat
