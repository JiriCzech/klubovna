extends SceneTree
## Diagnostic and regression look-check for first-person downward viewing in Klubovna:
## - Sweeps standing (roam) downward pitch, wall-flush downward view, seated downward views,
##   and NightGun pistol held/ADS downward views across multiple bodies, ages, and tops
##   (including age 80 stocky tee_long matching the player's saved character, and worst-case hoodie).
## - Measures camera height continuity, wall clearance, FP head/hood/neck hiding + 3P restore,
##   and pixel-probe share (no chest/torso/collar interior blocking the screen, legs/shoes visible).
##
## Usage:
##   godot --path godot --resolution 1280x720 --script res://tests/fp_look_down_look.gd -- --out=<dir>
##
## Prints FP_LOOK_DOWN_OK or FP_LOOK_DOWN_FAIL <reasons>; exit code 0 or 1.

var _out: String = ""
var _room: ClubhouseRoom = null
var _catalog: CharacterCatalog = null
var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0
var _shots: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	if not _out.is_empty():
		DirAccess.make_dir_recursive_absolute(_out)
	_catalog = CharacterCatalog.load_default()
	_room = ClubhouseRoom.new()
	_room.fire_flicker_enabled = false
	root.add_child(_room)
	_check(_catalog != null and not _room.data.is_empty(), "catalog and room load")
	if not _failures.is_empty():
		_finish()
		return
	_room.build_collision()
	await _physics_frames(4)

	var specs: Array[Dictionary] = [
		{
			"tag": "hero_25_hoodie",
			"probe": true,
			"gun": true,
			"wall": false,
			"appearance": _make_look("hero", 25, "hoodie_basic", "sweatpants_relaxed", "sneakers_chunky", "hero", "hero", "none", "none"),
		},
		{
			"tag": "stocky_80_teelong",
			"probe": true,
			"gun": true,
			"wall": false,
			"appearance": _make_look("stocky", 80, "tee_long", "sweatpants_relaxed", "slippers", "round", "big_eyes", "beanie", "glasses_round"),
		},
		{
			"tag": "stocky_80_hoodie",
			"probe": true,
			"gun": false,
			"wall": true,
			"appearance": _make_look("stocky", 80, "hoodie_basic", "jeans_straight", "slippers", "round", "hero", "beanie", "none"),
		},
		{
			"tag": "female_stocky_60_tshirt",
			"probe": false,
			"gun": false,
			"wall": false,
			"appearance": _make_look("female_stocky", 60, "tshirt_basic", "shorts_relaxed", "plimsolls", "egg", "hero", "none", "none"),
		},
	]

	for spec: Dictionary in specs:
		await _test_character(spec)

	_finish()


func _test_character(spec: Dictionary) -> void:
	var tag: String = String(spec["tag"])
	var look: CharacterAppearance = spec["appearance"] as CharacterAppearance
	var saved_look: CharacterAppearance = look.duplicate() as CharacterAppearance

	var player: PlayerController = PlayerController.new()
	player.name = "TestPlayer_" + tag
	player.appearance = look
	root.add_child(player)
	await _physics_frames(6)

	var floor_pos: Vector3 = Vector3(1.1, 0.0, 2.0)
	var face_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
	player.place_at(floor_pos, face_dir)
	player.set_first_person(true)
	await _physics_frames(4)

	var level_cam_y: float = player.active_camera().global_position.y
	# Sweep down to -45 deg (~-0.785 rad) then max down.
	player.add_look(0.0, -0.785)
	await _physics_frames(4)
	await _shot(tag + "_roam_45")

	player.add_look(0.0, -2.0)
	await _physics_frames(4)
	await _shot(tag + "_roam_max")
	var max_cam_y: float = player.active_camera().global_position.y
	_check(max_cam_y >= level_cam_y - 0.04, "%s roam max-down camera did not plunge (level %.3f -> max %.3f)" % [tag, level_cam_y, max_cam_y])

	# FP hiding & 3P restore check.
	var fp_head_nodes: Array[MeshInstance3D] = _hidden_in_fp_targets(player.rig)
	for node: MeshInstance3D in fp_head_nodes:
		_check(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
				"%s FP %s shadow-only" % [tag, node.name])
	var fp_body_indices: int = _body_index_count(player.rig)

	player.set_first_person(false)
	await _physics_frames(4)
	for node: MeshInstance3D in fp_head_nodes:
		_check(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
				"%s 3P %s visible" % [tag, node.name])
	_check(absf(player.rig.position.z) <= 0.001, "%s 3P rig.position.z reset (%.4f)" % [tag, player.rig.position.z])
	var tp_body_indices: int = _body_index_count(player.rig)
	_check(fp_body_indices > 0 and tp_body_indices > fp_body_indices,
			"%s Char_Body neck region hidden in FP (%d < %d)" % [tag, fp_body_indices, tp_body_indices])
	if tag == "stocky_80_hoodie":
		await _shot(tag + "_third_person")

	player.set_first_person(true)
	await _physics_frames(4)

	# Color-probe framebuffer verification in Roam + Seated.
	if bool(spec["probe"]):
		_apply_probe_colors(player.rig)
		player.place_at(floor_pos, face_dir)
		player.add_look(0.0, -2.0)
		await _physics_frames(4)
		var roam_img: Image = await _capture(tag + "_probe_roam_max")
		var roam_stats: Dictionary = _measure_probe(roam_img)
		print("PROBE %s roam_max: top=%.4f skin_upper=%.4f lower_presence=%.4f" % [
			tag, roam_stats["magenta_all"], roam_stats["green_upper85"], roam_stats["lower_legs_shoes"],
		])
		_check(float(roam_stats["magenta_all"]) < 0.01,
				"%s roam max-down top/chest/hollow share %.4f < 0.01" % [tag, roam_stats["magenta_all"]])
		_check(float(roam_stats["green_upper85"]) < 0.001,
				"%s roam max-down neck stump upper85 share %.4f < 0.001" % [tag, roam_stats["green_upper85"]])
		_check(float(roam_stats["lower_legs_shoes"]) > 0.004,
				"%s roam max-down legs/shoes lower45 share %.4f > 0.004" % [tag, roam_stats["lower_legs_shoes"]])

		var seat: Transform3D = _room.seat_transform("south")
		player.sit(seat, _room.table_center().y)
		player.add_look(0.0, -2.0)
		await _physics_frames(8)
		var seat_img: Image = await _capture(tag + "_probe_seated_max")
		var seat_stats: Dictionary = _measure_probe(seat_img)
		print("PROBE %s seated_max: top_upper75=%.4f" % [tag, seat_stats["magenta_upper75"]])
		_check(float(seat_stats["magenta_upper75"]) < 0.01,
				"%s seated max-down top/chest upper75 share %.4f < 0.01" % [tag, seat_stats["magenta_upper75"]])
		player.stand()
		player.rig.apply_appearance(saved_look)
		await _physics_frames(4)

	# Wall clearance check (west wall flush + steep downward look).
	if bool(spec["wall"]):
		var half_x: float = float(_room.data["room"]["half_x"])
		player.place_at(Vector3(-half_x + 0.6, 0.0, 2.2), Vector3(-1.0, 0.0, 0.0))
		player.set_move(Vector2(0.0, 1.0), true)
		await _seconds(1.0)
		player.set_move(Vector2.ZERO)
		player.add_look(0.0, -2.0)
		await _physics_frames(4)
		var cam: Camera3D = player.active_camera()
		var wall_clearance: float = cam.global_position.x - (-half_x + cam.near)
		print("WALL %s cam.x=%.3f clearance_past_near=%.3f" % [tag, cam.global_position.x, wall_clearance])
		_check(wall_clearance > 0.01, "%s flush at west wall max-down clearance %.3f > 0.01" % [tag, wall_clearance])
		await _shot(tag + "_wall_down")

	# Seated views (normal colors).
	var seat_tx: Transform3D = _room.seat_transform("south")
	player.place_at(floor_pos, face_dir)
	player.sit(seat_tx, _room.table_center().y)
	await _physics_frames(10)
	await _shot(tag + "_seated_default")
	player.add_look(0.0, -2.0)
	await _physics_frames(6)
	await _shot(tag + "_seated_down")
	player.add_look(1.2, 0.0)
	await _physics_frames(6)
	await _shot(tag + "_seated_side_down")
	player.stand()
	await _physics_frames(4)

	# NightGun pistol held + aiming downward checks.
	if bool(spec["gun"]):
		var gun: NightGun = NightGun.new()
		gun.name = "TestGun_" + tag
		root.add_child(gun)
		gun.setup(player, null)
		player.place_at(floor_pos, face_dir)
		gun.take(Transform3D(Basis.IDENTITY, floor_pos + Vector3(0.0, 0.9, 0.6)))
		await _seconds(0.75)
		await _shot(tag + "_gun_level")
		player.add_look(0.0, -2.0)
		await _physics_frames(6)
		await _shot(tag + "_gun_down")
		var hold: CharacterItemHold = player.rig.item_hold()
		_check(hold != null and hold.card != null, "%s pistol hold ready" % tag)
		if hold != null and hold.card != null:
			var gap: float = await _wrist_gap(player.rig, hold)
			print("GUN %s max_down wrist_gap=%.4f" % [tag, gap])
			_check(gap <= 0.04, "%s pistol max-down wrist gap %.4f <= 0.04 m" % [tag, gap])
		gun.aiming = true
		await _seconds(0.35)
		await _shot(tag + "_gun_aim_down")
		if hold != null and hold.card != null:
			var aim_gap: float = await _wrist_gap(player.rig, hold)
			print("GUN %s aim_down wrist_gap=%.4f" % [tag, aim_gap])
			_check(aim_gap <= 0.04, "%s pistol aim-down wrist gap %.4f <= 0.04 m" % [tag, aim_gap])
		gun.queue_free()

	player.queue_free()
	await _physics_frames(2)


func _make_look(
		body: String,
		age: int,
		top_id: String,
		bottoms_id: String,
		shoes_id: String,
		head_shape: String,
		face_id: String,
		hat_id: String,
		glasses_id: String,
) -> CharacterAppearance:
	var look: CharacterAppearance = CharacterGenerator.random_appearance(41, _catalog, [age])
	look.body_type = body
	look.age = age
	look.hoodie_id = top_id
	look.bottoms_id = bottoms_id
	look.shoes_id = shoes_id
	look.head_shape = head_shape
	look.face_id = face_id
	look.hat_id = hat_id
	look.glasses_id = glasses_id
	return look


func _apply_probe_colors(rig: CharacterRig) -> void:
	var probe: CharacterAppearance = rig.appearance.duplicate() as CharacterAppearance
	probe.hoodie_color = Color(1.0, 0.0, 1.0)
	probe.hoodie_accent_color = Color(1.0, 0.0, 1.0)
	probe.skin_color = Color(0.0, 1.0, 0.0)
	probe.pants_color = Color(0.0, 1.0, 1.0)
	probe.shoe_primary_color = Color(1.0, 1.0, 0.0)
	probe.shoe_sole_color = Color(1.0, 1.0, 0.0)
	rig.apply_appearance(probe)


func _measure_probe(img: Image) -> Dictionary:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var total: int = w * h
	var upper85_h: int = int(floorf(float(h) * 0.85))
	var upper75_h: int = int(floorf(float(h) * 0.75))
	var lower45_y0: int = int(floorf(float(h) * 0.55))
	var mag_all: int = 0
	var mag_upper75: int = 0
	var green_upper85: int = 0
	var legs_lower45: int = 0
	for y: int in range(h):
		for x: int in range(w):
			var c: Color = img.get_pixel(x, y)
			var is_magenta: bool = c.r > 0.22 and c.b > 0.16 and c.r > c.g * 1.65 and c.b > c.g * 1.30
			var is_green: bool = c.g > 0.25 and c.g > c.r * 1.8 and c.g > c.b * 1.8
			var is_cyan: bool = c.g > 0.18 and c.b > 0.16 and c.g > c.r * 1.55 and c.b > c.r * 1.50
			var is_yellow: bool = c.r > 0.22 and c.g > 0.20 and c.r > c.b * 1.9 and c.g > c.b * 1.8
			if is_magenta:
				mag_all += 1
				if y < upper75_h:
					mag_upper75 += 1
			if is_green and y < upper85_h:
				green_upper85 += 1
			if (is_cyan or is_yellow) and y >= lower45_y0:
				legs_lower45 += 1
	return {
		"magenta_all": float(mag_all) / float(maxi(total, 1)),
		"magenta_upper75": float(mag_upper75) / float(maxi(w * upper75_h, 1)),
		"green_upper85": float(green_upper85) / float(maxi(w * upper85_h, 1)),
		"lower_legs_shoes": float(legs_lower45) / float(maxi(w * (h - lower45_y0), 1)),
	}


func _hidden_in_fp_targets(rig: CharacterRig) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var skel: Skeleton3D = rig.get_skeleton()
	if skel == null:
		return out
	for child: Node in skel.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi == null:
			continue
		var n: String = String(mi.name)
		if n == "Char_Head" or n == "Outfit_Hoodie_Hood" or n.begins_with("Outfit_Beanie") or n.begins_with("Outfit_Glasses"):
			out.append(mi)
	return out


func _body_index_count(rig: CharacterRig) -> int:
	var skel: Skeleton3D = rig.get_skeleton()
	if skel == null:
		return 0
	var body_node: MeshInstance3D = skel.get_node_or_null("Char_Body") as MeshInstance3D
	if body_node == null or body_node.mesh == null:
		return 0
	var count: int = 0
	for s: int in range(body_node.mesh.get_surface_count()):
		var arrays: Array = body_node.mesh.surface_get_arrays(s)
		var idx: Variant = arrays[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array:
			count += (idx as PackedInt32Array).size()
	return count


func _wrist_gap(rig: CharacterRig, hold: CharacterItemHold) -> float:
	var skel: Skeleton3D = rig.get_skeleton()
	var pistol: Node3D = hold.card
	if skel == null or pistol == null:
		return 999.0
	var bone_idx: int = skel.find_bone("RightHand")
	if bone_idx < 0:
		return 999.0
	var probe: BoneAttachment3D = BoneAttachment3D.new()
	skel.add_child(probe)
	probe.bone_idx = bone_idx
	await _physics_frames(2)
	await RenderingServer.frame_post_draw
	var hand_world: Vector3 = probe.global_position
	probe.queue_free()
	var to_skel: Transform3D = skel.global_transform.affine_inverse()
	var expected_wrist_skel: Vector3 = ((to_skel * pistol.global_transform).orthonormalized() * hold.socket().affine_inverse()).origin
	var expected_wrist_world: Vector3 = skel.global_transform * expected_wrist_skel
	return hand_world.distance_to(expected_wrist_world)


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(what)


func _physics_frames(count: int) -> void:
	for _i: int in range(count):
		await physics_frame


func _seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _capture(shot_name: String) -> Image:
	await _physics_frames(2)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	_shots += 1
	if not _out.is_empty():
		img.save_png(_out.path_join("%s.png" % shot_name))
	return img


func _shot(shot_name: String) -> void:
	await _capture(shot_name)


func _finish() -> void:
	if _failures.is_empty():
		print("FP_LOOK_DOWN_OK %d checks %d shots" % [_checks, _shots])
		quit(0)
	else:
		print("FP_LOOK_DOWN_FAIL %s" % "; ".join(_failures))
		quit(1)
