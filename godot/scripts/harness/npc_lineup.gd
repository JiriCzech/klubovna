extends Node3D
## NPC generator check: one modular character per seed, side by side, in one screenshot.
## Proves that several assembled characters live together (shared part files and body meshes, own
## materials) and that a seed reproduces its character.
##
##   godot --path godot res://scenes/harness/npc_lineup.tscn -- --out=<dir> [--seeds=11,23,42,77]

const SHOT_SIZE: Vector2i = Vector2i(1280, 720)
const SPACING: float = 0.82
const DEFAULT_SEEDS: Array[int] = [11, 23, 42, 77]

var _out_dir: String = ""
var _seeds: Array[int] = []


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--seeds="):
			for bit: String in arg.trim_prefix("--seeds=").split(",", false):
				_seeds.append(int(bit))
	if _seeds.is_empty():
		_seeds.assign(DEFAULT_SEEDS)
	if _out_dir.is_empty():
		push_error("npc_lineup: --out=<dir> is required.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var window: Window = get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	window.size = SHOT_SIZE
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		print("NPC_LINEUP_FAIL no part catalog")
		get_tree().quit(1)
		return

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.085, 0.065, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.30, 0.26)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-32.0, 22.0, 0.0)
	key.light_energy = 1.3
	key.light_color = Color(1.0, 0.94, 0.86)
	key.shadow_enabled = true
	add_child(key)
	var rim: DirectionalLight3D = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20.0, -150.0, 0.0)
	rim.light_energy = 0.5
	rim.light_color = Color(0.72, 0.82, 1.0)
	add_child(rim)
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.16, 0.13, 0.11)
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
	camera.position = Vector3(0.0, 1.0, 5.4)
	camera.look_at(Vector3(0.0, 0.76, 0.0), Vector3.UP)
	camera.make_current()

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var problems: PackedStringArray = PackedStringArray()
	var rigs: Array[CharacterRig] = []
	var animations: Array[StringName] = [CharacterRig.ANIM_IDLE_STAND, CharacterRig.ANIM_WALK_LOOP]
	for i: int in range(_seeds.size()):
		var look: CharacterAppearance = CharacterGenerator.random_appearance(_seeds[i], catalog)
		if look.to_dict() != CharacterGenerator.random_appearance(_seeds[i], catalog).to_dict():
			problems.append("seed %d is not reproducible" % _seeds[i])
		var rig: CharacterRig = CharacterRig.new()
		rig.appearance = look
		rig.initial_animation = animations[i % animations.size()]
		rig.position.x = (float(i) - float(_seeds.size() - 1) * 0.5) * SPACING
		rig.rotation.y = deg_to_rad(-12.0 + 8.0 * float(i))
		add_child(rig)
		rig.set_eye_target(camera)
		rigs.append(rig)
		if not rig.is_modular() or rig.get_skeleton() == null:
			problems.append("seed %d was not assembled" % _seeds[i])
		var label: Label = Label.new()
		label.text = "%s  (%d)" % [look.display_name, _seeds[i]]
		label.add_theme_font_size_override("font_size", 20)
		label.position = Vector2(camera.unproject_position(rig.position + Vector3(0.0, -0.02, 0.0)).x - 50.0, 664.0)
		layer.add_child(label)

	for _i: int in range(50):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_out_dir)
	get_viewport().get_texture().get_image().save_png(_out_dir.path_join("npc_lineup.png"))
	print("NPC_LINEUP_OK" if problems.is_empty() else "NPC_LINEUP_FAIL %s" % ", ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)
