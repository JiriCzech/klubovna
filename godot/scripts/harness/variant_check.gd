extends Node3D
## Character validation harness (Godot side).
##
## Loads every `<glb-dir>/<tag>.glb` at runtime, wraps it in a CharacterRig the same way `hero_character.tscn`
## does, and checks the runtime contract: rig nodes, animations that really move the skeleton, mouth blend
## shapes, facial bones, spring bones and finite poses. Saves two screenshots per variant plus one overview
## sheet, writes `<out>/godot_report.json` and quits with exit code 0 (all OK) or 1.
##
## Needs a window (screenshots):
##   godot --path godot res://scenes/harness/variant_check.tscn --fixed-fps 60 -- --glb-dir=<dir> --out=<dir> [--only=a,b]

const REQUIRED_ANIMS: Array[StringName] = [&"Idle_Stand", &"Sit_Table", &"Walk_Loop"]
const REQUIRED_BLEND_SHAPES: Array[String] = ["Mouth_Smile", "Mouth_Shock", "Mouth_Frown"]
const SPRING_BONES: Array[String] = [
	"Hood_Back", "Drawstring_L_01", "Drawstring_L_02", "Drawstring_R_01", "Drawstring_R_02",
]
const FACE_BONES: Array[String] = [
	"LeftEye", "RightEye", "LeftEyelidUpper", "LeftEyelidLower", "RightEyelidUpper", "RightEyelidLower",
	"LeftEyebrow", "RightEyebrow",
]
const BODY_BONES: Array[String] = ["Hips", "Head", "LeftFoot", "RightFoot"]
const APPEARANCE_PATH: String = "res://resources/characters/preset_grey_hoodie.tres"
const SHOT_SIZE: Vector2i = Vector2i(480, 640)
const TILE_SIZE: Vector2i = Vector2i(240, 320)
const SHEET_COLUMNS: int = 5

const SIT_HIPS_DROP_MIN: float = 0.10
const SPRING_MOVE_MIN: float = 0.0005
const SPRING_MOVE_MAX: float = 0.20
const LID_MOVE_MIN: float = 0.002

var _glb_dir: String = ""
var _out_dir: String = ""
var _only: PackedStringArray = PackedStringArray()

var _camera: Camera3D = null
var _label: Label = null

var _watch_skeleton: Skeleton3D = null
var _watch: Dictionary[String, Transform3D] = {}
var _pose_finite: bool = true


func _ready() -> void:
	_parse_args()
	if _glb_dir.is_empty() or _out_dir.is_empty():
		push_error("variant_check: --glb-dir=<dir> and --out=<dir> are required.")
		get_tree().quit(2)
		return
	_build_stage()
	_run.call_deferred()


func _parse_args() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--glb-dir="):
			_glb_dir = arg.trim_prefix("--glb-dir=")
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=").split(",", false)


func _build_stage() -> void:
	var window: Window = get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	window.size = SHOT_SIZE

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.085, 0.065, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.30, 0.26)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-28.0, 24.0, 0.0)
	key.light_energy = 1.25
	key.light_color = Color(1.0, 0.94, 0.86)
	key.shadow_enabled = true
	add_child(key)
	var rim: DirectionalLight3D = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20.0, -150.0, 0.0)
	rim.light_energy = 0.55
	rim.light_color = Color(0.72, 0.82, 1.0)
	add_child(rim)

	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(60.0, 60.0)
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.11, 0.095, 0.085)
	floor_mat.roughness = 0.9
	floor_mesh.material = floor_mat
	var floor_node: MeshInstance3D = MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	add_child(floor_node)

	_camera = Camera3D.new()
	_camera.fov = 30.0
	add_child(_camera)
	_camera.make_current()

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(10.0, 6.0)
	_label.add_theme_font_size_override("font_size", 22)
	layer.add_child(_label)


func _aim_camera(target: Vector3, yaw_deg: float, pitch_deg: float, distance: float) -> void:
	# The character faces +Z in Godot (Blender -Y). Yaw 0 = straight in front of it.
	var yaw: float = deg_to_rad(yaw_deg)
	var pitch: float = deg_to_rad(pitch_deg)
	var dir: Vector3 = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_camera.position = target + dir * distance
	_camera.look_at(target, Vector3.UP)


func _list_tags() -> PackedStringArray:
	var tags: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open(_glb_dir)
	if dir == null:
		push_error("variant_check: cannot open GLB dir '%s'." % _glb_dir)
		return tags
	for file_name: String in dir.get_files():
		if file_name.get_extension().to_lower() != "glb":
			continue
		var tag: String = file_name.get_basename()
		if _only.is_empty() or _only.has(tag):
			tags.append(tag)
	tags.sort()
	# The hero is the baseline: always first.
	var hero_idx: int = tags.find("hero")
	if hero_idx > 0:
		tags.remove_at(hero_idx)
		tags.insert(0, "hero")
	return tags


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().process_frame


func _shot() -> Image:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


func _on_skeleton_updated() -> void:
	# Called after animation + SkeletonModifier3D (face, spring bones) for this frame: the pose the skin gets.
	if _watch_skeleton == null:
		return
	for bone_idx: int in range(_watch_skeleton.get_bone_count()):
		var pose: Transform3D = _watch_skeleton.get_bone_global_pose(bone_idx)
		if not pose.is_finite():
			_pose_finite = false
	for bone_name: String in _watch.keys():
		var idx: int = _watch_skeleton.find_bone(bone_name)
		if idx >= 0:
			_watch[bone_name] = _watch_skeleton.get_bone_global_pose(idx)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir.path_join("godot"))
	var tags: PackedStringArray = _list_tags()
	var results: Array[Dictionary] = []
	var tiles: Array[Image] = []
	var failed: int = 0
	for tag: String in tags:
		var res: Dictionary = await _check_variant(tag, tiles)
		results.append(res)
		if not bool(res.get("ok", false)):
			failed += 1
		print("HARNESS_GODOT_VARIANT %s %s" % [tag, "OK" if bool(res.get("ok", false)) else "FAIL " + str(res.get("problems"))])

	if not tiles.is_empty():
		_save_overview(tiles)

	var report: Dictionary = {"variants": results, "failed": failed, "count": results.size()}
	var file: FileAccess = FileAccess.open(_out_dir.path_join("godot_report.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("HARNESS_GODOT_DONE count=%d failed=%d" % [results.size(), failed])
	get_tree().quit(0 if failed == 0 and not results.is_empty() else 1)


func _check_variant(tag: String, tiles: Array[Image]) -> Dictionary:
	var problems: PackedStringArray = PackedStringArray()
	var res: Dictionary = {"tag": tag, "ok": false}

	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var err: Error = doc.append_from_file(_glb_dir.path_join(tag + ".glb"), state)
	var model: Node3D = null
	if err == OK:
		model = doc.generate_scene(state) as Node3D
	if model == null:
		res["problems"] = PackedStringArray(["GLB load failed (error %d)" % err])
		return res

	model.name = "Model"
	var rig: CharacterRig = CharacterRig.new()
	rig.name = "Rig"
	rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
	rig.auto_blink_enabled = false
	rig.appearance = _appearance_for(model)
	rig.add_child(model)
	add_child(rig)
	_label.text = tag

	var skeleton: Skeleton3D = rig.get_skeleton()
	var player: AnimationPlayer = model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if skeleton == null or player == null:
		model.print_tree_pretty()
		res["problems"] = PackedStringArray(["CharacterRig did not find Skeleton3D / AnimationPlayer"])
		rig.queue_free()
		await _frames(2)
		return res

	# --- static contract --------------------------------------------------------------------------------------
	res["bone_count"] = skeleton.get_bone_count()
	for bone_name: String in SPRING_BONES + FACE_BONES + BODY_BONES:
		if skeleton.find_bone(bone_name) < 0:
			problems.append("missing bone %s" % bone_name)

	var mesh_count: int = 0
	var unskinned: PackedStringArray = PackedStringArray()
	for child: Node in skeleton.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi == null:
			continue
		mesh_count += 1
		if mi.skin == null:
			unskinned.append(String(mi.name))
	res["mesh_count"] = mesh_count
	if not unskinned.is_empty():
		problems.append("meshes without skin: %s" % ", ".join(unskinned))

	var anim_names: PackedStringArray = PackedStringArray()
	for anim_name: StringName in player.get_animation_list():
		anim_names.append(String(anim_name))
	res["animations"] = anim_names

	var head: MeshInstance3D = skeleton.get_node_or_null("Char_Head") as MeshInstance3D
	var shape_names: PackedStringArray = PackedStringArray()
	if head != null and head.mesh != null:
		for shape_idx: int in range(head.get_blend_shape_count()):
			shape_names.append(String((head.mesh as ArrayMesh).get_blend_shape_name(shape_idx)))
	res["blend_shapes"] = shape_names
	for shape_name: String in REQUIRED_BLEND_SHAPES:
		if not shape_names.has(shape_name):
			problems.append("missing blend shape %s" % shape_name)
	if rig.get_spring_simulator() == null:
		problems.append("no SpringBoneSimulator3D")

	# --- runtime ----------------------------------------------------------------------------------------------
	_watch_skeleton = skeleton
	_watch.clear()
	_pose_finite = true
	for bone_name: String in SPRING_BONES + FACE_BONES + BODY_BONES:
		_watch[bone_name] = Transform3D.IDENTITY
	skeleton.skeleton_updated.connect(_on_skeleton_updated)

	var hips_y: Dictionary[String, float] = {}
	var feet_y: Dictionary[String, float] = {}
	var stand_img: Image = null
	for anim: StringName in REQUIRED_ANIMS:
		if not player.has_animation(anim):
			problems.append("missing animation %s" % anim)
			continue
		rig.play_anim(anim, 0.0)
		await _frames(30)
		if not player.is_playing() or player.current_animation != anim:
			problems.append("animation %s does not play" % anim)
		hips_y[String(anim)] = _watch["Hips"].origin.y
		feet_y[String(anim)] = minf(_watch["LeftFoot"].origin.y, _watch["RightFoot"].origin.y)
		if anim == CharacterRig.ANIM_IDLE_STAND:
			var height: float = _watch["Head"].origin.y + 0.30
			_aim_camera(Vector3(0.0, height * 0.5, 0.0), 0.0, 4.0, height * 2.35)
			stand_img = await _shot()
			stand_img.save_png(_out_dir.path_join("godot/%s_stand.png" % tag))
	res["hips_y"] = hips_y
	res["feet_y"] = feet_y
	if hips_y.has("Idle_Stand") and hips_y.has("Sit_Table"):
		if hips_y["Idle_Stand"] - hips_y["Sit_Table"] < SIT_HIPS_DROP_MIN:
			problems.append("Sit_Table does not lower the hips (animation tracks not bound?)")

	# Spring bones: settle in idle, kick, measure how far the chain tips travel (skeleton space).
	rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.0)
	await _frames(40)
	var settled: Dictionary[String, Vector3] = {}
	for bone_name: String in SPRING_BONES:
		settled[bone_name] = _watch[bone_name].origin
	rig.trigger_spring_impulse(1.5)
	var spring_travel: Dictionary[String, float] = {}
	for _i: int in range(45):
		await get_tree().process_frame
		for bone_name: String in SPRING_BONES:
			var dist: float = _watch[bone_name].origin.distance_to(settled[bone_name])
			spring_travel[bone_name] = maxf(float(spring_travel.get(bone_name, 0.0)), dist)
	res["spring_travel"] = spring_travel
	for tip: String in ["Drawstring_L_02", "Drawstring_R_02"]:
		var travel: float = float(spring_travel.get(tip, 0.0))
		if travel < SPRING_MOVE_MIN:
			problems.append("spring bone %s does not move (%.5f m)" % [tip, travel])
		elif travel > SPRING_MOVE_MAX:
			problems.append("spring bone %s travels %.3f m (unstable)" % [tip, travel])

	# Expressions: mouth blend shapes and eyelid bones must react.
	rig.play_anim(CharacterRig.ANIM_SIT_TABLE, 0.0)
	rig.set_expression(CharacterRig.ExpressionState.NEUTRAL)
	await _frames(36)
	var lid_neutral: Basis = _watch["LeftEyelidUpper"].basis
	var head_neutral: Basis = _watch["Head"].basis
	var expressions: Dictionary[String, float] = {}
	var expected: Dictionary[int, String] = {
		CharacterRig.ExpressionState.SHOCK: "Mouth_Shock",
		CharacterRig.ExpressionState.SUSPICIOUS: "Mouth_Frown",
		CharacterRig.ExpressionState.SMILE: "Mouth_Smile",
	}
	var sit_img: Image = null
	for expr: int in expected.keys():
		rig.set_expression(expr as CharacterRig.ExpressionState)
		await _frames(36)
		var shape_name: String = expected[expr]
		var value: float = 0.0
		if head != null and head.find_blend_shape_by_name(shape_name) >= 0:
			value = head.get_blend_shape_value(head.find_blend_shape_by_name(shape_name))
		expressions[shape_name] = value
		if value < 0.9:
			problems.append("expression %s: blend shape at %.2f" % [shape_name, value])
		if expr == CharacterRig.ExpressionState.SUSPICIOUS:
			# Compare the lid relative to the head so the body animation does not count as lid motion.
			var lid_rel_now: Basis = _watch["Head"].basis.inverse() * _watch["LeftEyelidUpper"].basis
			var lid_rel_neutral: Basis = head_neutral.inverse() * lid_neutral
			var lid_delta: float = (lid_rel_now.z - lid_rel_neutral.z).length()
			res["lid_delta_suspicious"] = lid_delta
			if lid_delta < LID_MOVE_MIN:
				problems.append("eyelid bone does not react to SUSPICIOUS (%.4f)" % lid_delta)
		if expr == CharacterRig.ExpressionState.SMILE:
			var head_pos: Vector3 = _watch["Head"].origin
			_aim_camera(Vector3(0.0, head_pos.y - 0.36, head_pos.z * 0.5), 24.0, 8.0, 3.0)
			sit_img = await _shot()
			sit_img.save_png(_out_dir.path_join("godot/%s_sit.png" % tag))
	res["expressions"] = expressions

	if not _pose_finite:
		problems.append("non-finite bone pose during playback")

	skeleton.skeleton_updated.disconnect(_on_skeleton_updated)
	_watch_skeleton = null
	rig.queue_free()
	await _frames(2)

	for img: Image in [stand_img, sit_img]:
		if img != null:
			var tile: Image = img.duplicate() as Image
			tile.resize(TILE_SIZE.x, TILE_SIZE.y, Image.INTERPOLATE_LANCZOS)
			tiles.append(tile)

	res["problems"] = problems
	res["ok"] = problems.is_empty()
	return res


func _save_overview(tiles: Array[Image]) -> void:
	# Two tiles (stand, sit) per variant, SHEET_COLUMNS variants per row.
	var per_row: int = mini(SHEET_COLUMNS * 2, tiles.size())
	var rows: int = ceili(float(tiles.size()) / float(per_row))
	var sheet: Image = Image.create(per_row * TILE_SIZE.x, rows * TILE_SIZE.y, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.085, 0.065, 0.055))
	for i: int in range(tiles.size()):
		@warning_ignore("integer_division")
		var dst: Vector2i = Vector2i((i % per_row) * TILE_SIZE.x, (i / per_row) * TILE_SIZE.y)
		sheet.blit_rect(tiles[i], Rect2i(Vector2i.ZERO, TILE_SIZE), dst)
	sheet.save_png(_out_dir.path_join("godot_overview.png"))


## The preset appearance with the head item ids switched to what this GLB carries, so nothing baked is hidden.
func _appearance_for(model: Node3D) -> CharacterAppearance:
	var look: CharacterAppearance = (load(APPEARANCE_PATH) as CharacterAppearance).duplicate() as CharacterAppearance
	var skeleton: Node = model.get_node_or_null("Char_Armature/Skeleton3D")
	if skeleton == null:
		return look
	if skeleton.has_node("Outfit_Beanie"):
		look.hat_id = "beanie"
	elif not skeleton.has_node("Outfit_Cap"):
		look.hat_id = "none"
	if not skeleton.has_node("Outfit_Hair"):
		look.hair_id = "bald"
	if skeleton.has_node("Outfit_Glasses"):
		look.glasses_id = "glasses_round"
	return look
