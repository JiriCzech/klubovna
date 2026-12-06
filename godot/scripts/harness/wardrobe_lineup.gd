extends Node3D
## Wardrobe check: every top, pair of bottoms and pair of shoes of the part catalog on assembled
## characters, standing, walking and sitting, from several sides. One screenshot per view.
##
##   godot --path godot res://scenes/harness/wardrobe_lineup.tscn -- --out=<dir>
##
## Fails when a garment or a body type of the catalog is not worn in any outfit below, or a character was
## not assembled.

const SHOT_SIZE: Vector2i = Vector2i(1600, 900)
const SPACING: float = 0.86
const SETTLE_FRAMES: int = 24

## Outfits of the first row: each top once, with bottoms and shoes that suit it.
const OUTFITS_A: Array[Dictionary] = [
	{"top": "hoodie_basic", "bottoms": "sweatpants_relaxed", "shoes": "sneakers_chunky", "body": "hero",
		"main": Color(0.34, 0.37, 0.42), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.37, 0.38, 0.39), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "sweater_crew", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "stocky",
		"main": Color(0.16, 0.38, 0.27), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "tshirt_basic", "bottoms": "shorts_relaxed", "shoes": "slippers", "body": "slim",
		"main": Color(0.85, 0.48, 0.15), "accent": Color(0.21, 0.21, 0.22), "pants": Color(0.13, 0.45, 0.48),
		"shoe": Color(0.42, 0.28, 0.55), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "tee_long", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "hero",
		"main": Color(0.85, 0.84, 0.80), "accent": Color(0.70, 0.20, 0.18), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.85, 0.84, 0.80), "sole": Color(0.12, 0.12, 0.13)},
]
## Second row: the same garments in other pairs, to see every top against every kind of bottoms.
const OUTFITS_B: Array[Dictionary] = [
	{"top": "tshirt_basic", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "stocky",
		"main": Color(0.80, 0.65, 0.20), "accent": Color(0.20, 0.36, 0.62), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "sweater_crew", "bottoms": "shorts_relaxed", "shoes": "plimsolls", "body": "hero",
		"main": Color(0.42, 0.28, 0.55), "accent": Color(0.80, 0.65, 0.20), "pants": Color(0.64, 0.65, 0.66),
		"shoe": Color(0.13, 0.45, 0.48), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "hoodie_basic", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "slim",
		"main": Color(0.70, 0.20, 0.18), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "sweatpants_relaxed", "shoes": "plimsolls", "body": "stocky",
		"main": Color(0.20, 0.36, 0.62), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.64, 0.65, 0.66),
		"shoe": Color(0.21, 0.21, 0.22), "sole": Color(0.93, 0.93, 0.91)},
]
## Third row: the female bodies, every top once (fitted tops show the body shape best).
const OUTFITS_C: Array[Dictionary] = [
	{"top": "tshirt_basic", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "female",
		"main": Color(0.62, 0.22, 0.30), "accent": Color(0.93, 0.92, 0.88), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "female_slim",
		"main": Color(0.85, 0.84, 0.80), "accent": Color(0.13, 0.45, 0.48), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "female_stocky",
		"main": Color(0.80, 0.65, 0.20), "accent": Color(0.42, 0.28, 0.55), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "hoodie_basic", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "female",
		"main": Color(0.16, 0.38, 0.27), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.85, 0.84, 0.80), "sole": Color(0.12, 0.12, 0.13)},
]

## Views: file name, outfits, animation, turn of the characters (degrees), camera position and target.
var _views: Array[Dictionary] = [
	{"name": "a1_stand_front", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a2_stand_back", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a3_stand_side", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 78.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a4_walk", "set": OUTFITS_A, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a5_sit_front", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "a6_sit_side", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "a7_upper_close", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 22.0,
		"eye": Vector3(0.0, 1.22, 3.3), "at": Vector3(0.0, 1.06, 0.0)},
	{"name": "a8_feet_close", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 35.0,
		"eye": Vector3(0.0, 0.70, 3.6), "at": Vector3(0.0, 0.26, 0.0)},
	{"name": "a9_sit_back", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 150.0,
		"eye": Vector3(0.0, 1.25, 4.2), "at": Vector3(0.0, 0.86, 0.0)},
	{"name": "b1_stand_front", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b2_stand_back", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b3_walk", "set": OUTFITS_B, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": -62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b4_sit_front", "set": OUTFITS_B, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": -28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "b5_feet_close", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": -35.0,
		"eye": Vector3(0.0, 0.70, 3.6), "at": Vector3(0.0, 0.26, 0.0)},
	{"name": "c1_stand_front", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c2_stand_side", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 78.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c3_stand_back", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c4_walk", "set": OUTFITS_C, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c5_sit_front", "set": OUTFITS_C, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "c6_upper_close", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 22.0,
		"eye": Vector3(0.0, 1.22, 3.3), "at": Vector3(0.0, 1.06, 0.0)},
	{"name": "c7_sit_side", "set": OUTFITS_C, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
]

var _out_dir: String = ""


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	if _out_dir.is_empty():
		push_error("wardrobe_lineup: --out=<dir> is required.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var window: Window = get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	window.size = SHOT_SIZE
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		print("WARDROBE_FAIL no part catalog")
		get_tree().quit(1)
		return
	var camera: Camera3D = _build_stage()
	var problems: PackedStringArray = PackedStringArray()

	# Every garment of the catalog must be worn in one of the outfits.
	for slot_id: String in ["top", "bottoms", "shoes"]:
		for option: Dictionary in catalog.part_options(slot_id):
			var worn: bool = false
			for outfit: Dictionary in OUTFITS_A + OUTFITS_B + OUTFITS_C:
				if outfit[slot_id] == option["id"]:
					worn = true
			if not worn:
				problems.append("%s '%s' is not in any outfit" % [slot_id, option["id"]])
	for option: Dictionary in catalog.axis_options("body"):
		var shown: bool = false
		for outfit: Dictionary in OUTFITS_A + OUTFITS_B + OUTFITS_C:
			if outfit["body"] == option["id"]:
				shown = true
		if not shown:
			problems.append("body '%s' is not in any outfit" % option["id"])

	var rigs: Array[CharacterRig] = []
	for i: int in range(OUTFITS_A.size()):
		var rig: CharacterRig = CharacterRig.new()
		rig.appearance = _look(OUTFITS_A[i], i)
		rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
		rig.position.x = (float(i) - float(OUTFITS_A.size() - 1) * 0.5) * SPACING
		add_child(rig)
		rig.set_eye_tracking_enabled(false)
		rigs.append(rig)
		if not rig.is_modular() or rig.get_skeleton() == null:
			problems.append("character %d was not assembled" % i)

	DirAccess.make_dir_recursive_absolute(_out_dir)
	var current_set: Array = []
	for view: Dictionary in _views:
		var outfits: Array = view["set"]
		for i: int in range(rigs.size()):
			if outfits != current_set:
				rigs[i].apply_appearance(_look(outfits[i], i))
			rigs[i].rotation.y = deg_to_rad(float(view["yaw"]))
			rigs[i].play_anim(view["anim"], 0.0)
		current_set = outfits
		camera.position = view["eye"]
		camera.look_at(view["at"], Vector3.UP)
		for _i: int in range(SETTLE_FRAMES):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out_dir.path_join("%s.png" % view["name"]))

	print("WARDROBE_OK %d views" % _views.size() if problems.is_empty() else "WARDROBE_FAIL %s" % ", ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


func _look(outfit: Dictionary, index: int) -> CharacterAppearance:
	var look: CharacterAppearance = CharacterAppearance.new()
	look.body_type = outfit["body"]
	look.hoodie_id = outfit["top"]
	look.bottoms_id = outfit["bottoms"]
	look.shoes_id = outfit["shoes"]
	look.hoodie_color = outfit["main"]
	look.hoodie_accent_color = outfit["accent"]
	look.pants_color = outfit["pants"]
	look.shoe_primary_color = outfit["shoe"]
	look.shoe_sole_color = outfit["sole"]
	look.hat_id = "none"
	look.hair_id = String(outfit.get("hair", "hair_short"))
	look.skin_color = CharacterPalettes.SKIN[(index * 3) % CharacterPalettes.SKIN.size()]
	return look


func _build_stage() -> Camera3D:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.20, 0.19, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.60, 0.58)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-34.0, 24.0, 0.0)
	key.light_energy = 1.25
	key.shadow_enabled = true
	add_child(key)
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12.0, -140.0, 0.0)
	fill.light_energy = 0.45
	add_child(fill)
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.30, 0.29, 0.28)
	floor_mat.roughness = 0.9
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(30.0, 30.0)
	floor_mesh.material = floor_mat
	var floor_node: MeshInstance3D = MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	add_child(floor_node)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 30.0
	add_child(camera)
	camera.make_current()
	return camera
