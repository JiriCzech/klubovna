extends Control
## Look check of the clubhouse: fixed camera shots, free camera, quality presets, lamp switch.
##
##   godot --path godot res://scenes/room/clubhouse_lookdev.tscn
##   ... -- --autotest=<dir>   saves every shot in Full HD plus variants, prints LOOKDEV_OK / LOOKDEV_FAIL
##   ... -- --bench=<dir>      measures every quality preset in Full HD and writes bench.json
##
## The 3D world renders into a SubViewport, so the tests always render 1920 x 1080 whatever the
## window or screen size is.

const TEST_SIZE: Vector2i = Vector2i(1920, 1080)
const SEATED: Dictionary[String, int] = {"north": 11, "east": 23, "west": 42}   # seat -> generator seed
const SEATED_AGES: Array[int] = [CharacterAge.DEFAULT_AGE]                        # young adults, as the game's friends
const SEAT_FORWARD: float = 0.04        # the sitting pose keeps the hips this far in front of the seat centre
const MOVE_SPEED: float = 2.2
const LOOK_SPEED: float = 0.0032
const BENCH_SHOT: String = "02_seat_south"
const FIRE_SHOT: String = "06_stove_corner"
const FLAMES_SHOT: String = "10_stove_close"
## Each switchable light and the shot it lights most; going off it must darken that shot below this share.
const LIGHT_SHOTS: Dictionary[String, String] = {"fairy": "16_switch_door", "floor_lamp": "07_window_couch", "neon": "04_games_shelf"}
const LIGHT_OFF_FACTOR: float = 0.97
const ALL_LIGHTS: PackedStringArray = ["pendant", "fairy", "floor_lamp", "neon"]
const ALL_LIGHTS_SHOT: String = "08_overview"
## With every light off the burning stove keeps at least this share of its corner's brightness (measured 2026-12-06:
## 0.11 with the fire's lightmap, 0.04 without it).
const FIRE_KEEPS_SHARE: float = 0.07
const WINDOW_SHOT: String = "15_window_view"
const HAND_BONE_PARTS: PackedStringArray = ["Hand", "Thumb", "Index", "Middle", "Ring", "Little"]
const BENCH_COOLDOWN_SEC: float = 4.0
const BENCH_MEASURE_SEC: float = 3.0

var _container: SubViewportContainer = null
var _world: SubViewport = null
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _hud: Label = null
var _characters: Array[CharacterRig] = []
var _quality: QualitySettings.Preset = QualitySettings.DEFAULT_PRESET
var _shot_index: int = 0
var _yaw: float = 0.0
var _pitch: float = 0.0
var _looking: bool = false
var _autotest_dir: String = ""
var _bench_dir: String = ""
var _fps_smooth: float = 0.0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest="):
			_autotest_dir = arg.trim_prefix("--autotest=")
		elif arg.begins_with("--bench="):
			_bench_dir = arg.trim_prefix("--bench=")
	_build()
	if _room.data.is_empty():
		print("LOOKDEV_FAIL room assets are missing")
		get_tree().quit(1)
		return
	var testing: bool = not _autotest_dir.is_empty() or not _bench_dir.is_empty()
	_quality = QualitySettings.Preset.HIGH if testing else QualitySettings.load_preset()
	QualitySettings.apply(_quality, _world, _room.environment)
	_go_to_shot(0)
	if testing:
		_container.stretch = false
		_world.size = TEST_SIZE
		_fit_test_view()
		_hud.visible = false
		if not _autotest_dir.is_empty():
			_run_autotest.call_deferred()
		else:
			_run_bench.call_deferred()
	else:
		_update_hud()


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_world = SubViewport.new()
	_world.own_world_3d = true
	_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_container.add_child(_world)

	_room = ClubhouseRoom.new()
	_room.name = "Room"
	_world.add_child(_room)
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.far = 40.0
	_world.add_child(_camera)
	_camera.make_current()

	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog != null and not _room.data.is_empty():
		for seat: String in SEATED:
			var rig: CharacterRig = CharacterRig.new()
			rig.appearance = CharacterGenerator.random_appearance(SEATED[seat], catalog, SEATED_AGES)
			rig.initial_animation = CharacterRig.ANIM_SIT_TABLE
			var seat_xform: Transform3D = _room.seat_transform(seat)
			rig.transform = seat_xform.translated_local(Vector3(0.0, 0.0, SEAT_FORWARD))
			_world.add_child(rig)
			ClubhouseRoom.mark_dynamic(rig)
			rig.set_hand_rest_height(_room.table_center().y)
			rig.set_eye_target(_camera)
			_characters.append(rig)

	_hud = Label.new()
	_hud.position = Vector2(16.0, 12.0)
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	_hud.add_theme_constant_override("shadow_offset_x", 1)
	_hud.add_theme_constant_override("shadow_offset_y", 1)
	add_child(_hud)


func _process(delta: float) -> void:
	if _hud == null or not _hud.visible:
		return
	_fps_smooth = lerpf(_fps_smooth, Engine.get_frames_per_second(), 0.05)
	var move: Vector3 = Vector3.ZERO
	if _looking:
		move.x = Input.get_axis(&"ui_left", &"ui_right") + float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.z = Input.get_axis(&"ui_up", &"ui_down") + float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
		move.y = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_C))
	if move != Vector3.ZERO:
		_camera.position += _camera.global_basis * move.limit_length(1.0) * MOVE_SPEED * delta
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if _hud == null or not _hud.visible:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		_looking = (event as InputEventMouseButton).pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _looking else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _looking:
		var motion: InputEventMouseMotion = event
		_yaw -= motion.relative.x * LOOK_SPEED
		_pitch = clampf(_pitch - motion.relative.y * LOOK_SPEED, -1.45, 1.45)
		_camera.rotation = Vector3(_pitch, _yaw, 0.0)
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key: Key = (event as InputEventKey).physical_keycode
		var shot_count: int = _room.shots().size()
		if key >= KEY_1 and key < KEY_1 + shot_count:
			_go_to_shot(key - KEY_1)
		elif key == KEY_Q:
			_quality = ((_quality + 1) % QualitySettings.Preset.size()) as QualitySettings.Preset
			QualitySettings.apply(_quality, _world, _room.environment)
			QualitySettings.save_preset(_quality)
		elif key == KEY_L:
			_room.set_lamp_level(0.0 if _room.get_lamp_level() > 0.5 else 1.0)
		elif key == KEY_K:
			_room.set_fire_level(0.0 if _room.get_fire_level() > 0.5 else 1.0)
		elif key == KEY_P:
			for rig: CharacterRig in _characters:
				rig.visible = not rig.visible
		elif key == KEY_ESCAPE:
			get_tree().quit()


func _go_to_shot(index: int) -> void:
	var all_shots: Array[Dictionary] = _room.shots()
	if all_shots.is_empty():
		return
	_shot_index = clampi(index, 0, all_shots.size() - 1)
	var shot: Dictionary = all_shots[_shot_index]
	_camera.fov = shot["fov"]
	_camera.position = shot["eye"]
	_camera.look_at(shot["target"], Vector3.UP)
	_yaw = _camera.rotation.y
	_pitch = _camera.rotation.x


func _shot_named(shot_name: String) -> int:
	var all_shots: Array[Dictionary] = _room.shots()
	for i: int in range(all_shots.size()):
		if all_shots[i]["name"] == shot_name:
			return i
	return 0


func _update_hud() -> void:
	_hud.text = "1–%d pohled · Q kvalita: %s · L lampa · K kamna · P postavy · pravé tlačítko myši + WASD volný pohyb · %d fps" % [
		_room.shots().size(), QualitySettings.label(_quality), int(round(_fps_smooth))]


func _fit_test_view() -> void:
	var window_size: Vector2 = Vector2(get_window().size)
	var factor: float = minf(window_size.x / float(TEST_SIZE.x), window_size.y / float(TEST_SIZE.y))
	_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_container.size = Vector2(TEST_SIZE)
	_container.scale = Vector2(factor, factor)


func _settle(frames: int) -> void:
	for _i: int in range(frames):
		await get_tree().process_frame


func _capture() -> Image:
	await RenderingServer.frame_post_draw
	return _world.get_texture().get_image()


static func _mean_luminance(image: Image) -> float:
	var small: Image = image.duplicate()
	small.resize(96, 54, Image.INTERPOLATE_BILINEAR)
	var total: float = 0.0
	for y: int in range(small.get_height()):
		for x: int in range(small.get_width()):
			total += small.get_pixel(x, y).get_luminance()
	return total / float(small.get_width() * small.get_height())


static func _mean_difference(a: Image, b: Image) -> float:
	var small_a: Image = a.duplicate()
	var small_b: Image = b.duplicate()
	small_a.resize(192, 108, Image.INTERPOLATE_BILINEAR)
	small_b.resize(192, 108, Image.INTERPOLATE_BILINEAR)
	var total: float = 0.0
	for y: int in range(small_a.get_height()):
		for x: int in range(small_a.get_width()):
			var ca: Color = small_a.get_pixel(x, y)
			var cb: Color = small_b.get_pixel(x, y)
			total += absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
	return total / float(3 * small_a.get_width() * small_a.get_height())


func _run_autotest() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	if _characters.size() != SEATED.size():
		problems.append("characters missing (%d of %d)" % [_characters.size(), SEATED.size()])
	for rig: CharacterRig in _characters:
		if not rig.is_modular() or rig.get_skeleton() == null:
			problems.append("a character was not assembled")
	_room.fire_flicker_enabled = false
	_room.set_fire_level(1.0)
	await _settle(50)
	var report: Dictionary = {}
	var all_shots: Array[Dictionary] = _room.shots()
	for i: int in range(all_shots.size()):
		_go_to_shot(i)
		await _settle(12)
		var image: Image = await _capture()
		image.save_png(_autotest_dir.path_join("%s.png" % all_shots[i]["name"]))
		var luminance: float = _mean_luminance(image)
		report[all_shots[i]["name"]] = snappedf(luminance, 0.001)
		if luminance < 0.03 or luminance > 0.60:
			problems.append("%s: mean luminance %.3f is out of range" % [all_shots[i]["name"], luminance])

	# Variants on the seated view: every quality preset, lamp off, no characters.
	_go_to_shot(_shot_named(BENCH_SHOT))
	for preset: QualitySettings.Preset in [QualitySettings.Preset.SAVER, QualitySettings.Preset.LOW, QualitySettings.Preset.MEDIUM]:
		QualitySettings.apply(preset, _world, _room.environment)
		await _settle(12)
		(await _capture()).save_png(_autotest_dir.path_join("quality_%s.png" % QualitySettings.Preset.find_key(preset).to_lower()))
	QualitySettings.apply(QualitySettings.Preset.HIGH, _world, _room.environment)
	await _settle(12)
	var lamp_on: float = _mean_luminance(await _capture())
	_room.set_lamp_level(0.0)
	await _settle(12)
	var lamp_off_image: Image = await _capture()
	lamp_off_image.save_png(_autotest_dir.path_join("lamp_off.png"))
	var lamp_off: float = _mean_luminance(lamp_off_image)
	report["lamp_on"] = snappedf(lamp_on, 0.001)
	report["lamp_off"] = snappedf(lamp_off, 0.001)
	if lamp_off > lamp_on * 0.8:
		problems.append("switching the lamp off barely changes the picture (%.3f -> %.3f)" % [lamp_on, lamp_off])
	if lamp_off < 0.008:
		problems.append("the room is black without the lamp (%.3f): baked light is missing" % lamp_off)
	_room.set_lamp_level(1.0)

	# The stove: putting the fire out must darken its corner, and only a little of the rest.
	_go_to_shot(_shot_named(FIRE_SHOT))
	await _settle(12)
	var fire_on: float = _mean_luminance(await _capture())
	_room.set_fire_level(0.0)
	await _settle(12)
	var fire_off_image: Image = await _capture()
	fire_off_image.save_png(_autotest_dir.path_join("fire_off.png"))
	var fire_off: float = _mean_luminance(fire_off_image)
	_room.set_fire_level(1.0)
	report["fire_on"] = snappedf(fire_on, 0.001)
	report["fire_off"] = snappedf(fire_off, 0.001)
	if fire_off > fire_on * 0.97:
		problems.append("putting the fire out barely changes the stove corner (%.3f -> %.3f)" % [fire_on, fire_off])
	# The flames move: two moments of the fire, close up, must differ (the brightness is held steady).
	_go_to_shot(_shot_named(FLAMES_SHOT))
	_room.set_fire_clock(2.0)
	await _settle(12)
	var flames_a: Image = await _capture()
	_room.set_fire_clock(2.4)
	await _settle(6)
	var flames_b: Image = await _capture()
	flames_b.save_png(_autotest_dir.path_join("flames_later.png"))
	_room.set_fire_clock(0.0)
	var flames_diff: float = _mean_difference(flames_a, flames_b)
	report["flames_move"] = snappedf(flames_diff, 0.0001)
	if flames_diff < 0.0015:
		problems.append("the flames in the stove stand still (mean difference %.4f)" % flames_diff)
	problems.append_array(await _check_lights(report))
	problems.append_array(await _check_window(report))
	_go_to_shot(_shot_named(BENCH_SHOT))
	await _settle(6)
	if not _room.missing_materials.is_empty():
		problems.append("materials without a look: %s" % ", ".join(_room.missing_materials))

	# The fill lights are for characters and loose props only: the lightmapped room must not change.
	for rig: CharacterRig in _characters:
		rig.visible = false
	await _settle(6)
	var with_fill: Image = await _capture()
	_room.set_fill_lights_enabled(false)
	await _settle(6)
	var without_fill: Image = await _capture()
	_room.set_fill_lights_enabled(true)
	var fill_diff: float = _mean_difference(with_fill, without_fill)
	report["fill_on_static"] = snappedf(fill_diff, 0.0001)
	if fill_diff > 0.002:
		problems.append("fill lights change the static room (mean difference %.4f)" % fill_diff)
	for rig: CharacterRig in _characters:
		rig.visible = true
	for rig: CharacterRig in _characters:
		var hips: int = rig.get_skeleton().find_bone("Hips")
		if hips >= 0:
			report["hips_height"] = snappedf((rig.get_skeleton().global_transform * rig.get_skeleton().get_bone_global_pose(hips)).origin.y, 0.001)
			break

	# Hands lie on the table: no hand or finger bone under the top, none hovering high above it.
	var table_top: float = _room.table_center().y
	var lowest: float = INF
	var highest: float = -INF
	for rig: CharacterRig in _characters:
		var gap: float = await _lowest_hand_bone(rig) - table_top
		lowest = minf(lowest, gap)
		highest = maxf(highest, gap)
	report["hands_above_table"] = [snappedf(lowest, 0.001), snappedf(highest, 0.001)]
	if lowest < 0.006:
		problems.append("a hand sinks into the table (lowest bone %.3f m above the top)" % lowest)
	if highest > 0.04:
		problems.append("a hand hovers above the table (lowest bone %.3f m above the top)" % highest)

	print("LOOKDEV_REPORT %s" % JSON.stringify(report))
	print("LOOKDEV_OK" if problems.is_empty() else "LOOKDEV_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## Each switchable light darkens the view it lights when it goes off; with every light off the room is much darker,
## and the burning stove still keeps its corner in sight.
func _check_lights(report: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var levels: Dictionary = {}
	for light_id: String in LIGHT_SHOTS:
		_go_to_shot(_shot_named(LIGHT_SHOTS[light_id]))
		await _settle(12)
		var lit: float = _mean_luminance(await _capture())
		_room.set_light_level(light_id, 0.0)
		await _settle(12)
		var dark_image: Image = await _capture()
		dark_image.save_png(_autotest_dir.path_join("%s_off.png" % light_id))
		var dark: float = _mean_luminance(dark_image)
		_room.set_light_level(light_id, 1.0)
		levels[light_id] = [snappedf(lit, 0.001), snappedf(dark, 0.001)]
		if dark > lit * LIGHT_OFF_FACTOR:
			problems.append("switching %s off barely changes %s (%.3f -> %.3f)" % [light_id, LIGHT_SHOTS[light_id], lit, dark])
	report["lights_off"] = levels
	_go_to_shot(_shot_named(ALL_LIGHTS_SHOT))
	await _settle(12)
	var all_on: float = _mean_luminance(await _capture())
	_go_to_shot(_shot_named(FIRE_SHOT))
	await _settle(12)
	var corner_on: float = _mean_luminance(await _capture())
	for light_id: String in ALL_LIGHTS:
		_room.set_light_level(light_id, 0.0)
	await _settle(12)
	var corner_off_image: Image = await _capture()
	corner_off_image.save_png(_autotest_dir.path_join("all_lights_off_stove.png"))
	var corner_off: float = _mean_luminance(corner_off_image)
	_go_to_shot(_shot_named(ALL_LIGHTS_SHOT))
	await _settle(12)
	var all_off_image: Image = await _capture()
	all_off_image.save_png(_autotest_dir.path_join("all_lights_off.png"))
	var all_off: float = _mean_luminance(all_off_image)
	for light_id: String in ALL_LIGHTS:
		_room.set_light_level(light_id, 1.0)
	report["all_lights"] = [snappedf(all_on, 0.001), snappedf(all_off, 0.001)]
	report["all_lights_stove_corner"] = [snappedf(corner_on, 0.001), snappedf(corner_off, 0.001)]
	if all_off > all_on * 0.6:
		problems.append("with every light off the room is barely darker (%.3f -> %.3f)" % [all_on, all_off])
	if corner_off < corner_on * FIRE_KEEPS_SHARE:
		problems.append("with every light off the stove's corner goes dark (%.3f -> %.3f)" % [corner_on, corner_off])
	return problems


## The window shows the winter night: the bluest of its six panes is bluish and not black.
func _check_window(report: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var window: Dictionary = _room.data.get("window", {})
	if window.is_empty():
		return PackedStringArray(["room.json has no window"])
	_go_to_shot(_shot_named(WINDOW_SHOT))
	await _settle(12)
	var image: Image = await _capture()
	var center: Vector3 = ClubhouseRoom._vec(window["center"])
	var normal: Vector3 = ClubhouseRoom._vec(window["normal"])
	var side: Vector3 = normal.cross(Vector3.UP).normalized()
	var best: float = -INF
	var outside: Color = Color.BLACK
	for column: float in [-0.25, 0.25]:
		for row: float in [-0.33, 0.0, 0.33]:
			var pane: Vector3 = center + side * column * float(window["width"]) + Vector3.UP * row * float(window["height"]) - normal * 0.02
			var seen: Color = _patch(image, Vector2i(_camera.unproject_position(pane)), 20)
			if seen.b - seen.r + seen.get_luminance() > best:
				best = seen.b - seen.r + seen.get_luminance()
				outside = seen
	report["window_rgb"] = [snappedf(outside.r, 0.01), snappedf(outside.g, 0.01), snappedf(outside.b, 0.01)]
	if outside.b < outside.r or outside.get_luminance() < 0.04:
		problems.append("the window does not show the snowy night (rgb %.2f %.2f %.2f)" % [outside.r, outside.g, outside.b])
	return problems


## The average colour of a square of 2 × `half` px around `center` (pixels outside the image are left out).
static func _patch(image: Image, center: Vector2i, half: int) -> Color:
	var sum: Color = Color(0.0, 0.0, 0.0, 0.0)
	var count: int = 0
	for y: int in range(center.y - half, center.y + half, 4):
		for x: int in range(center.x - half, center.x + half, 4):
			if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
				sum += image.get_pixel(x, y)
				count += 1
	return sum / float(maxi(count, 1))


## World height of the lowest hand or finger bone, read after the skeleton modifiers have run.
## Modifier results exist only while `skeleton_updated` is being emitted, so the poses are read in a
## callback connected to it. Reading after `await skeleton.skeleton_updated` returns the animation pose.
func _lowest_hand_bone(rig: CharacterRig) -> float:
	var skeleton: Skeleton3D = rig.get_skeleton()
	var measured: Array[float] = []
	var measure: Callable = func() -> void:
		var lowest: float = INF
		for bone: int in range(skeleton.get_bone_count()):
			var bone_name: String = skeleton.get_bone_name(bone)
			var is_hand: bool = false
			for part: String in HAND_BONE_PARTS:
				is_hand = is_hand or bone_name.contains(part)
			if is_hand:
				lowest = minf(lowest, (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin.y)
		measured.append(lowest)
	skeleton.skeleton_updated.connect(measure, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if not measured.is_empty():
			break
		await get_tree().process_frame
	if skeleton.skeleton_updated.is_connected(measure):
		skeleton.skeleton_updated.disconnect(measure)
	return measured[0] if not measured.is_empty() else INF


static func _bench_config(run: Dictionary) -> Dictionary:
	var cfg: Dictionary = QualitySettings.PRESETS[run["preset"]].duplicate()
	cfg.merge(run.get("override", {}), true)
	return cfg


func _run_bench() -> void:
	DirAccess.make_dir_recursive_absolute(_bench_dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(_world.get_viewport_rid(), true)
	_go_to_shot(_shot_named(BENCH_SHOT))
	await _settle(40)
	var runs: Array[Dictionary] = [
		{"label": "Úsporná", "preset": QualitySettings.Preset.SAVER, "characters": true},
		{"label": "Nízká", "preset": QualitySettings.Preset.LOW, "characters": true},
		{"label": "Střední", "preset": QualitySettings.Preset.MEDIUM, "characters": true},
		{"label": "Vysoká", "preset": QualitySettings.Preset.HIGH, "characters": true},
		{"label": "Nízká, bez postav", "preset": QualitySettings.Preset.LOW, "characters": false},
		{"label": "Úsporná (opakování)", "preset": QualitySettings.Preset.SAVER, "characters": true},
	]
	if OS.get_cmdline_user_args().has("--bench-variants"):
		# What each ingredient of a preset costs (for tuning the presets).
		runs.append_array([
			{"label": "Nízká, MSAA 2x místo FXAA", "preset": QualitySettings.Preset.LOW, "characters": true, "override": {"msaa": Viewport.MSAA_2X, "fxaa": false}},
			{"label": "Nízká, hrubší filtr stínů", "preset": QualitySettings.Preset.LOW, "characters": true, "override": {"shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW}},
			{"label": "Nízká, bez záře", "preset": QualitySettings.Preset.LOW, "characters": true, "override": {"glow": false}},
			{"label": "Nízká + SSS kůže", "preset": QualitySettings.Preset.LOW, "characters": true, "override": {"skin_sss": true}},
			{"label": "Střední + SSS kůže", "preset": QualitySettings.Preset.MEDIUM, "characters": true, "override": {"skin_sss": true}},
			{"label": "Vysoká bez SSAO", "preset": QualitySettings.Preset.HIGH, "characters": true, "override": {"ssao": false}},
			{"label": "Úsporná (opakování 2)", "preset": QualitySettings.Preset.SAVER, "characters": true},
		])
	# Compile every pipeline once before measuring.
	for run: Dictionary in runs:
		QualitySettings.apply_config(_bench_config(run), _world, _room.environment)
		await _settle(8)
	var rows: Array[Dictionary] = []
	for run: Dictionary in runs:
		_world.render_target_update_mode = SubViewport.UPDATE_DISABLED
		Engine.max_fps = 5
		var wait_until: int = Time.get_ticks_usec() + int(BENCH_COOLDOWN_SEC * 1.0e6)
		while Time.get_ticks_usec() < wait_until:
			await get_tree().process_frame
		Engine.max_fps = 0
		QualitySettings.apply_config(_bench_config(run), _world, _room.environment)
		for rig: CharacterRig in _characters:
			rig.visible = run["characters"]
		_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		await _settle(30)
		var frames: int = 0
		var gpu_ms: float = 0.0
		var start: int = Time.get_ticks_usec()
		while Time.get_ticks_usec() - start < int(BENCH_MEASURE_SEC * 1.0e6):
			await get_tree().process_frame
			frames += 1
			gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(_world.get_viewport_rid())
		var seconds: float = float(Time.get_ticks_usec() - start) / 1.0e6
		var row: Dictionary = {
			"config": run["label"],
			"fps": snappedf(float(frames) / seconds, 0.1),
			"gpu_ms": snappedf(gpu_ms / float(frames), 0.01),
			"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		}
		rows.append(row)
		print("LOOKDEV_BENCH %s" % JSON.stringify(row))
	var file: FileAccess = FileAccess.open(_bench_dir.path_join("bench.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"adapter": RenderingServer.get_video_adapter_name(), "size": [TEST_SIZE.x, TEST_SIZE.y], "rows": rows}, "\t"))
	file.close()
	print("LOOKDEV_BENCH_OK")
	get_tree().quit(0)
