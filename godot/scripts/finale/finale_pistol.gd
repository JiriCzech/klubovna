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
const CASING_LIFETIME: float = 9.0

static var _meshes: Dictionary[String, Mesh] = {}
static var _info: Dictionary = {}

## Recoil now (0..1, decays): the holder adds `kick_transform()` to where it holds the gun.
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
var _flash_left: float = 0.0
var _slide_tween: Tween = null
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
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	quad.material = _flash_material()
	_flash_sprite.mesh = quad
	_flash_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_sprite.position = Vector3(0.0, 0.0, -0.06)
	_flash_sprite.visible = false
	muzzle.add_child(_flash_sprite)


func _process(delta: float) -> void:
	kick = maxf(kick - KICK_DECAY * delta * maxf(kick, 0.15), 0.0)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash_light.visible = false
			_flash_sprite.visible = false


## Where the holder should move the gun now: back and up by the recoil (in the item's own space).
func kick_transform() -> Transform3D:
	var amount: float = kick * kick
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(14.0) * amount), Vector3(0.0, 0.012 * amount, 0.05 * amount))


func muzzle_world() -> Vector3:
	return muzzle.global_position if muzzle != null else global_position


## A round goes: the flash, the slide, the casing, the kick. `last` locks the slide back.
func fire(last: bool) -> void:
	kick = 1.0
	_flash_left = FLASH_SECONDS
	_flash_light.visible = true
	_flash_sprite.visible = true
	_flash_sprite.rotation = Vector3(0.0, 0.0, randf() * TAU)
	_flash_sprite.scale = Vector3.ONE * randf_range(0.8, 1.25)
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
	kick = maxf(kick, 0.12)


## The magazine out and a new one in over `seconds`; the slide goes forward at the end if it was locked.
func reload(seconds: float) -> void:
	var out_time: float = seconds * 0.3
	var tween: Tween = create_tween()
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


func _play(sound: StringName) -> void:
	if audio != null:
		audio.play_at(sound, global_position, -4.0, randf_range(0.95, 1.05), 2.0)


func _throw_casing() -> void:
	var parent: Node = _world_parent()
	if parent == null:
		return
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
	body.add_child(visual)
	parent.add_child(body)
	body.global_transform = Transform3D(global_basis.orthonormalized(), to_global(_eject))
	body.linear_velocity = (global_basis.x * randf_range(1.6, 2.4) + global_basis.y * randf_range(1.2, 1.8) + global_basis.z * 0.4)
	body.angular_velocity = Vector3(randf_range(-30.0, 30.0), randf_range(-30.0, 30.0), randf_range(-30.0, 30.0))
	var landed: Array[bool] = [false]
	body.body_entered.connect(func(_other: Node) -> void:
		if not landed[0]:
			landed[0] = true
			if audio != null:
				var sound: StringName = (&"casing_soft_1" if randf() < 0.5 else &"casing_soft_2") if outside else &"casing_wood"
				audio.play_at(sound, body.global_position, -6.0, randf_range(0.9, 1.2), 1.5))
	var timer: SceneTreeTimer = get_tree().create_timer(CASING_LIFETIME)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(body):
			body.queue_free())


## The node the 3D world is built under (the casing must not ride along with the gun).
func _world_parent() -> Node:
	var node: Node = get_parent()
	while node != null and not (node is SubViewport):
		node = node.get_parent()
	return node


static func _flash_material() -> StandardMaterial3D:
	var star: Gradient = Gradient.new()
	star.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	star.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	star.add_point(0.25, Color(1.0, 0.85, 0.6, 0.85))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = star
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(2.2, 1.5, 0.75)
	mat.albedo_texture = texture
	mat.disable_fog = true
	mat.no_depth_test = false
	return mat
