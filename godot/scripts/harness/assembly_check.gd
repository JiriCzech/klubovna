extends Node3D
## Runtime assembly check (Godot side of `tools/harness/check_parts.py`).
##
## For every baked harness variant (`<baked>/glb/<tag>.glb`, already validated) it builds the same character
## twice: once from the baked GLB and once from part files through CharacterRig's modular mode. Both are put
## in the same frozen poses and photographed with the same camera; the pictures must match.
## That covers what the file comparison cannot: part meshes bound to the body's skeleton by bone name, bone
## rests taken from two files, per-body animations, hidden skin regions, materials and colours.
##
## Needs a window (screenshots):
##   godot --path godot res://scenes/harness/assembly_check.tscn --fixed-fps 60 -- --baked=<build/harness> --out=<dir> [--only=a,b]

const APPEARANCE_PATH: String = "res://resources/characters/preset_grey_hoodie.tres"
const SHOT_SIZE: Vector2i = Vector2i(480, 640)
const LOOK_SEP: String = "__"
const HERO: String = "hero"

## A pixel differs when one colour channel is off by more than this (0..1) from the same pixel AND from
## its 8 neighbours in the other picture. The neighbour test ignores one-pixel silhouette shifts: the baked
## GLB is loaded at runtime while the parts go through the importer, whose animation optimizer moves poses
## by a fraction of a millimetre.
const PIXEL_TOLERANCE: float = 0.06
## Share of differing pixels allowed per picture (a missing hand is about 0.3 % of the standing picture).
const MAX_DIFF_SHARE: float = 0.0005
## Largest distance between the same bone of the two characters in a frozen pose (metres). Each bone is
## compared at its origin and at a point BONE_PROBE away along each of its axes, so a rotated end bone
## (toes, fingers) counts too.
const MAX_BONE_OFFSET: float = 0.002
const BONE_PROBE: float = 0.05

## Frozen poses: animation, time in the clip (s), camera yaw / pitch (deg), look-at height factor, distance factor.
const POSES: Array[Dictionary] = [
	{"name": "stand", "anim": &"Idle_Stand", "time": 0.0, "yaw": 0.0, "pitch": 4.0, "target": 0.50, "dist": 2.35},
	{"name": "walk", "anim": &"Walk_Loop", "time": 0.0, "yaw": 55.0, "pitch": 8.0, "target": 0.50, "dist": 2.35},
	{"name": "sit", "anim": &"Sit_Table", "time": 0.0, "yaw": -70.0, "pitch": 6.0, "target": 0.42, "dist": 2.2},
	{"name": "face", "anim": &"Idle_Stand", "time": 0.0, "yaw": 18.0, "pitch": 2.0, "target": 0.86, "dist": 0.75},
]

var _baked_dir: String = ""
var _out_dir: String = ""
var _only: PackedStringArray = PackedStringArray()
var _camera: Camera3D = null
var _bone_names: PackedStringArray = PackedStringArray()
var _worst_bone: String = ""
var _watch_skeleton: Skeleton3D = null
var _watch_probes: PackedVector3Array = PackedVector3Array()


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--baked="):
			_baked_dir = arg.trim_prefix("--baked=")
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=").split(",", false)
	if _baked_dir.is_empty() or _out_dir.is_empty():
		push_error("assembly_check: --baked=<dir> and --out=<dir> are required.")
		get_tree().quit(2)
		return
	_build_stage()
	_run.call_deferred()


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

	_camera = Camera3D.new()
	_camera.fov = 30.0
	add_child(_camera)
	_camera.make_current()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	if CharacterCatalog.load_default() == null:
		push_error("assembly_check: no part catalog (run tools/build_parts.py).")
		get_tree().quit(2)
		return
	var tags: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open(_baked_dir.path_join("glb"))
	if dir != null:
		for file_name: String in dir.get_files():
			if file_name.get_extension().to_lower() == "glb":
				var tag: String = file_name.get_basename()
				if _only.is_empty() or _only.has(tag):
					tags.append(tag)
	tags.sort()

	var results: Array[Dictionary] = []
	var failed: int = 0
	for tag: String in tags:
		var res: Dictionary = await _check(tag)
		results.append(res)
		var ok: bool = bool(res.get("ok", false))
		if not ok:
			failed += 1
		print("ASSEMBLY_VARIANT %s %s pixels %.5f bones %.2f mm %s" % [
			tag, "OK" if ok else "FAIL", float(res.get("worst_share", 1.0)), float(res.get("worst_bone_offset_mm", -1.0)),
			str(res.get("problems", "")) if not ok else "",
		])

	var file: FileAccess = FileAccess.open(_out_dir.path_join("assembly_report.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"count": results.size(), "failed": failed, "pixel_tolerance": PIXEL_TOLERANCE,
			"max_diff_share": MAX_DIFF_SHARE, "variants": results,
		}, "  "))
		file.close()
	print("ASSEMBLY_DONE count=%d failed=%d" % [results.size(), failed])
	get_tree().quit(0 if failed == 0 and not results.is_empty() else 1)


func _check(tag: String) -> Dictionary:
	var res: Dictionary = {"tag": tag, "ok": false}
	var problems: PackedStringArray = PackedStringArray()
	var look: CharacterAppearance = _appearance_for(tag)
	if look == null:
		res["problems"] = PackedStringArray(["no variant json for the baked GLB"])
		return res

	var baked_rig: CharacterRig = _make_rig(look)
	var doc: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var err: Error = doc.append_from_file(_baked_dir.path_join("glb/%s.glb" % tag), state)
	var baked_model: Node3D = doc.generate_scene(state) as Node3D if err == OK else null
	if baked_model == null:
		baked_rig.free()
		res["problems"] = PackedStringArray(["baked GLB load failed (error %d)" % err])
		return res
	baked_model.name = "Model"
	baked_rig.add_child(baked_model)
	var baked_bones: Dictionary[String, PackedVector3Array] = {}
	var baked_shots: Dictionary[String, Image] = await _photograph(baked_rig, baked_bones)

	var modular_rig: CharacterRig = _make_rig(look)
	var modular_bones: Dictionary[String, PackedVector3Array] = {}
	var modular_shots: Dictionary[String, Image] = await _photograph(modular_rig, modular_bones, true)
	if modular_shots.is_empty():
		res["problems"] = PackedStringArray(["modular character was not assembled"])
		return res

	var shares: Dictionary[String, float] = {}
	var worst: float = 0.0
	var worst_offset: float = 0.0
	for pose: Dictionary in POSES:
		var pose_name: String = pose["name"]
		var offset: float = _bone_offset(baked_bones[pose_name], modular_bones[pose_name])
		worst_offset = maxf(worst_offset, offset)
		if offset > MAX_BONE_OFFSET:
			problems.append("%s: bones up to %.1f mm apart (%s)" % [pose_name, offset * 1000.0, _worst_bone])
		var share: float = _diff_share(baked_shots[pose_name], modular_shots[pose_name])
		shares[pose_name] = share
		worst = maxf(worst, share)
		if share > MAX_DIFF_SHARE:
			problems.append("%s: %.2f %% of pixels differ" % [pose_name, share * 100.0])
			baked_shots[pose_name].save_png(_out_dir.path_join("%s_%s_baked.png" % [tag, pose_name]))
			modular_shots[pose_name].save_png(_out_dir.path_join("%s_%s_parts.png" % [tag, pose_name]))
	# One picture pair per variant is kept for the human eye.
	_side_by_side(baked_shots["walk"], modular_shots["walk"]).save_png(_out_dir.path_join("%s_walk.png" % tag))

	res["diff_share"] = shares
	res["worst_share"] = worst
	res["worst_bone_offset_mm"] = worst_offset * 1000.0
	res["problems"] = problems
	res["ok"] = problems.is_empty()
	return res


func _make_rig(look: CharacterAppearance) -> CharacterRig:
	var rig: CharacterRig = CharacterRig.new()
	rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
	rig.auto_blink_enabled = false
	rig.eye_tracking_enabled = false
	rig.appearance = look
	return rig


## Put the rig on stage, take one picture per pose, remove it. Empty when `need_modular` and it was not assembled.
func _photograph(rig: CharacterRig, bones: Dictionary[String, PackedVector3Array], need_modular: bool = false) -> Dictionary[String, Image]:
	var shots: Dictionary[String, Image] = {}
	add_child(rig)
	var skeleton: Skeleton3D = rig.get_skeleton()
	_watch_skeleton = skeleton
	if skeleton != null:
		skeleton.skeleton_updated.connect(_on_skeleton_updated)
	var player: AnimationPlayer = rig.get_node_or_null("Model/AnimationPlayer") as AnimationPlayer
	if skeleton != null and player != null and (rig.is_modular() or not need_modular):
		for pose: Dictionary in POSES:
			var anim: StringName = pose["anim"]
			rig.play_anim(anim, 0.0)
			player.seek(float(pose["time"]), true)
			player.pause()
			# Spring bones settle on the frozen pose; both rigs get the same number of fixed frames.
			for _i: int in range(45):
				await get_tree().process_frame
			bones[String(pose["name"])] = _watch_probes.duplicate()
			if _bone_names.is_empty():
				for bone_idx: int in range(skeleton.get_bone_count()):
					_bone_names.append(skeleton.get_bone_name(bone_idx))
			var head: Vector3 = skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
			var height: float = head.y + 0.30
			var yaw: float = deg_to_rad(float(pose["yaw"]))
			var pitch: float = deg_to_rad(float(pose["pitch"]))
			var target: Vector3 = Vector3(head.x * 0.5, height * float(pose["target"]), head.z * 0.5)
			var dir: Vector3 = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
			_camera.position = target + dir * height * float(pose["dist"])
			_camera.look_at(target, Vector3.UP)
			await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			shots[String(pose["name"])] = img
	_watch_skeleton = null
	remove_child(rig)
	rig.queue_free()
	await get_tree().process_frame
	return shots


func _on_skeleton_updated() -> void:
	# After animation and SkeletonModifier3D (face, spring bones): the pose the skin really gets.
	if _watch_skeleton == null:
		return
	_watch_probes.clear()
	for bone_idx: int in range(_watch_skeleton.get_bone_count()):
		var bone_pose: Transform3D = _watch_skeleton.get_bone_global_pose(bone_idx)
		_watch_probes.append(bone_pose.origin)
		_watch_probes.append(bone_pose * Vector3(BONE_PROBE, 0.0, 0.0))
		_watch_probes.append(bone_pose * Vector3(0.0, BONE_PROBE, 0.0))
		_watch_probes.append(bone_pose * Vector3(0.0, 0.0, BONE_PROBE))


func _bone_offset(a: PackedVector3Array, b: PackedVector3Array) -> float:
	if a.size() != b.size():
		return INF
	var worst: float = 0.0
	for i: int in range(a.size()):
		var dist: float = a[i].distance_to(b[i])
		if dist > worst:
			worst = dist
			@warning_ignore("integer_division")
			_worst_bone = _bone_names[i / 4] if i / 4 < _bone_names.size() else ""
	return worst


func _diff_share(a: Image, b: Image) -> float:
	if a.get_size() != b.get_size():
		return 1.0
	var data_a: PackedByteArray = a.get_data()
	var data_b: PackedByteArray = b.get_data()
	var width: int = a.get_width()
	var height: int = a.get_height()
	var limit: int = int(PIXEL_TOLERANCE * 255.0)
	var differing: int = 0
	for i: int in range(0, data_a.size(), 3):
		if absi(data_a[i] - data_b[i]) <= limit and absi(data_a[i + 1] - data_b[i + 1]) <= limit \
				and absi(data_a[i + 2] - data_b[i + 2]) <= limit:
			continue
		@warning_ignore("integer_division")
		var px: int = (i / 3) % width
		@warning_ignore("integer_division")
		var py: int = (i / 3) / width
		if not _near_match(data_a, i, data_b, px, py, width, height, limit) \
				or not _near_match(data_b, i, data_a, px, py, width, height, limit):
			differing += 1
	@warning_ignore("integer_division")
	return float(differing) / float(data_a.size() / 3)


## True when the colour at byte offset `at` of `src` appears in the 3x3 neighbourhood of (px, py) in `other`.
func _near_match(src: PackedByteArray, at: int, other: PackedByteArray, px: int, py: int, width: int, height: int, limit: int) -> bool:
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var qx: int = px + dx
			var qy: int = py + dy
			if qx < 0 or qy < 0 or qx >= width or qy >= height:
				continue
			var j: int = (qy * width + qx) * 3
			if absi(src[at] - other[j]) <= limit and absi(src[at + 1] - other[j + 1]) <= limit \
					and absi(src[at + 2] - other[j + 2]) <= limit:
				return true
	return false


func _side_by_side(left: Image, right: Image) -> Image:
	var sheet: Image = Image.create(left.get_width() + right.get_width(), left.get_height(), false, Image.FORMAT_RGB8)
	sheet.blit_rect(left, Rect2i(Vector2i.ZERO, left.get_size()), Vector2i.ZERO)
	sheet.blit_rect(right, Rect2i(Vector2i.ZERO, right.get_size()), Vector2i(left.get_width(), 0))
	return sheet


## The preset appearance with the archetype of `tag` and the head items its baked build used.
func _appearance_for(tag: String) -> CharacterAppearance:
	var json_path: String = _baked_dir.path_join("variants/%s.json" % tag)
	if not FileAccess.file_exists(json_path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not parsed is Dictionary:
		return null
	var items: Dictionary = (parsed as Dictionary).get("head_items", {})
	var look: CharacterAppearance = (load(APPEARANCE_PATH) as CharacterAppearance).duplicate() as CharacterAppearance
	look.hair_id = String(items.get("hair_id", look.hair_id))
	look.hat_id = String(items.get("hat_id", look.hat_id))
	look.glasses_id = String(items.get("glasses_id", look.glasses_id))
	var base: String = tag.get_slice(LOOK_SEP, 0)
	if base != HERO:
		var bits: PackedStringArray = base.split("-")
		look.body_type = bits[0]
		look.head_shape = bits[1]
		look.face_id = bits[2] if bits.size() > 2 else HERO
	return look
