extends SceneTree
## Look-check of the arrival (plan_flow_vecera, block 2, step 2e): the real title screen plays the arrival in real
## time; pictures are saved at chosen moments, then the frame just before the change to the game scene and the first
## frames after it. Judged by eye. It also prints the longest frame while the arrival ran, how long the change of
## scene took and how much the picture changed across it. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/arrival_look.gd -- --out=<dir> [--skip-at=<seconds>]
##
## With --skip-at the arrival is skipped at that moment (the hold-Space path) instead of played to its end.
## Prints ARRIVAL_LOOK_OK <pictures> or ARRIVAL_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## Seconds since "Nový večer" -> picture name; "eye" and "target" take the picture from another view.
const SHOTS: Array[Dictionary] = [
	{"at": 0.12, "name": "a00_just_clicked"},
	{"at": 0.7, "name": "a01_menu_fades"},
	{"at": 4.4, "name": "a02_before_frame"},
	{"at": 5.6, "name": "a03_in_frame"},
	{"at": 6.8, "name": "a04_rail_starts"},
	{"at": 7.9, "name": "a05_rail"},
	{"at": 8.3, "name": "a05b_footprints", "eye": Vector3(-0.4, 2.4, 9.2), "target": Vector3(-2.0, 0.0, 7.6)},
	{"at": 8.8, "name": "a06_at_door_key"},
	{"at": 9.6, "name": "a07_door_opens"},
	{"at": 10.2, "name": "a08_coming_up"},
	{"at": 10.7, "name": "a08b_nearer"},
	{"at": 11.1, "name": "a08c_at_shoulder"},
	{"at": 11.4, "name": "a08d_passing"},
	{"at": 11.7, "name": "a08e_past"},
	{"at": 12.1, "name": "a09_doorway"},
	{"at": 12.8, "name": "a10_inside_dark"},
	{"at": 13.6, "name": "a11_slowing"},
	{"at": 14.4, "name": "a12_stands_in_dark"},
	{"at": 15.8, "name": "a13_dark_before_click"},
	{"at": 16.2, "name": "a14_bulb_first_glow"},
	{"at": 17.2, "name": "a15_bulb_warms"},
	{"at": 18.1, "name": "a16_look_settles"},
	{"at": 19.3, "name": "a17_neon"},
	{"at": 20.82, "name": "a18_eyes_before_swap"},
]
## Smoothness limits of the camera, checked on every frame that follows a normal frame (no picture taken between):
## how fast the speed may change (m/s²) and how fast the turn rate may change (degrees/s²).
## Guards against a step back, set a little above what the rail camera measures (1.2 m/s² and 43 deg/s² on
## 2026-12-10); the rail made of straight samples measured 175 deg/s² and failed. Not thresholds of what the eye sees.
const MOST_ACCELERATION: float = 2.0
const MOST_TURN_CHANGE: float = 60.0
const SAMPLE_SEC: float = 0.05

var _out: String = ""
var _skip_at: float = -1.0
var _finished: bool = false
var _has_place: bool = false
var _has_rate: bool = false
var _sampled_at: float = 0.0
var _place: Vector3 = Vector3.ZERO
var _forward: Vector3 = Vector3.FORWARD
var _speed: float = 0.0
var _turn: float = 0.0
var _top_speed: float = 0.0
var _top_turn: float = 0.0
var _top_acceleration: float = 0.0
var _top_acceleration_at: float = 0.0
var _top_turn_change: float = 0.0
var _top_turn_change_at: float = 0.0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--skip-at="):
			_skip_at = float(arg.trim_prefix("--skip-at="))
	_run.call_deferred()


func _run() -> void:
	if _out.is_empty() or not ClubhouseRoom.assets_available() or not FinaleArena.assets_available():
		print("ARRIVAL_LOOK_FAIL no --out folder, or the room or arena assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	var scene: PackedScene = load("res://scenes/menu/title_screen.tscn")
	var title: Node = scene.instantiate()
	root.add_child(title)
	current_scene = title
	await _seconds(2.0)
	var arrival: ArrivalScene = title.get("arrival") as ArrivalScene
	if arrival == null:
		print("ARRIVAL_LOOK_FAIL the title screen has no ArrivalScene")
		quit(1)
		return
	arrival.finished.connect(func(_skipped: bool) -> void: _finished = true)
	arrival.auto = false
	var camera: Camera3D = title.get("_camera") as Camera3D
	title.call("_start_arrival")

	var saved: int = 0
	var next: int = 0
	var longest: float = 0.0
	var last: int = Time.get_ticks_usec()
	var last_image: Image = null
	while not _finished:
		await process_frame
		var now: int = Time.get_ticks_usec()
		var delta: float = minf(float(now - last) / 1000000.0, 0.1)
		longest = maxf(longest, float(now - last) / 1000000.0)
		last = now
		arrival.advance(delta)
		var elapsed: float = arrival.intro.elapsed()
		# The camera's smoothness: the change of its speed and of its turn rate, sampled every SAMPLE_SEC of the
		# intro's clock (single frames are too uneven to divide by).
		# Only on the rail: before it the menu's own drift moves the camera by another clock.
		if not _finished and arrival.on_rail() and (not _has_place or elapsed - _sampled_at >= SAMPLE_SEC):
			var place: Vector3 = camera.global_position
			var forward: Vector3 = -camera.global_basis.z
			var span: float = elapsed - _sampled_at
			_sampled_at = elapsed
			if _has_place:
				var speed: float = place.distance_to(_place) / span
				var turn: float = rad_to_deg(asin(clampf(_forward.cross(forward).length(), 0.0, 1.0))) / span
				_top_speed = maxf(_top_speed, speed)
				_top_turn = maxf(_top_turn, turn)
				if _has_rate:
					var acceleration: float = absf(speed - _speed) / span
					var turn_change: float = absf(turn - _turn) / span
					if acceleration > MOST_ACCELERATION or turn_change > MOST_TURN_CHANGE:
						print("ARRIVAL_LOOK rough at %.3f s: span %.3f s, frame %.3f s, speed %.3f -> %.3f m/s, turn %.2f -> %.2f deg/s"
								% [elapsed, span, delta, _speed, speed, _turn, turn])
					if acceleration > _top_acceleration:
						_top_acceleration = acceleration
						_top_acceleration_at = elapsed
					if turn_change > _top_turn_change:
						_top_turn_change = turn_change
						_top_turn_change_at = elapsed
				_speed = speed
				_turn = turn
				_has_rate = true
			_place = place
			_forward = forward
			_has_place = true
		if _skip_at >= 0.0 and elapsed >= _skip_at and not _finished:
			arrival.skip()
			break
		if next < SHOTS.size() and elapsed >= float(SHOTS[next]["at"]) and not _finished:
			# The arrival stands still while the picture is taken. A shot with its own view moves only the camera
			# node; the arrival puts it back on its next step.
			if SHOTS[next].has("eye"):
				(title.get("_camera") as Camera3D).look_at_from_position(SHOTS[next]["eye"], SHOTS[next]["target"])
			last_image = await _shot(String(SHOTS[next]["name"]))
			print("ARRIVAL_LOOK %s at %.2f s, state %s, eye %s" % [SHOTS[next]["name"], elapsed,
					ArrivalIntro.state_name(arrival.intro.state()), (title.get("_camera") as Camera3D).global_position.snappedf(0.01)])
			saved += 1
			next += 1
			last = Time.get_ticks_usec()
			# A picture stops the clock (and may move the camera): the smoothness count starts again.
			_has_place = false
			_has_rate = false
	print("ARRIVAL_LOOK camera: top speed %.2f m/s, top turn %.1f deg/s, top change of speed %.2f m/s2 at %.2f s, top change of turn %.1f deg/s2 at %.2f s"
			% [_top_speed, _top_turn, _top_acceleration, _top_acceleration_at, _top_turn_change, _top_turn_change_at])
	var rough: bool = _skip_at < 0.0 and (_top_acceleration > MOST_ACCELERATION or _top_turn_change > MOST_TURN_CHANGE)
	# The title screen (and the arrival with it) is freed by the change of scene: keep what is needed.
	var skipped: bool = arrival.intro.was_skipped
	print("ARRIVAL_LOOK longest frame %.0f ms, ended at %.2f s, skipped %s" % [longest * 1000.0, arrival.intro.elapsed(), skipped])

	# The change to the game scene: the player stands where the arrival left the view.
	var change_from: int = Time.get_ticks_msec()
	var game: Node = null
	for _i: int in range(900):
		await process_frame
		if current_scene != null and current_scene != title and current_scene.has_method("start_mode"):
			game = current_scene
			break
	if game == null:
		print("ARRIVAL_LOOK_FAIL the game scene did not start")
		quit(1)
		return
	var change_ms: int = Time.get_ticks_msec() - change_from
	if skipped:
		await _seconds(1.5)     # the fade back in
	var after: Image = await _shot("a19_game_first_frames")
	saved += 1
	var mode: int = int(game.call("start_mode"))
	var difference: String = "-"
	if last_image != null and not skipped:
		difference = "%.4f" % _difference(last_image, after)
	print("ARRIVAL_LOOK change of scene %d ms, start mode %d, picture difference %s" % [change_ms, mode, difference])
	await _seconds(1.5)
	await _shot("a20_game_settled")
	saved += 1
	if mode != EveningStart.Mode.ARRIVED:
		print("ARRIVAL_LOOK_FAIL the game did not start in the ARRIVED mode")
		quit(1)
		return
	if rough:
		print("ARRIVAL_LOOK_FAIL the camera is not smooth: limits %.1f m/s2 and %.0f deg/s2" % [MOST_ACCELERATION, MOST_TURN_CHANGE])
		quit(1)
		return
	print("ARRIVAL_LOOK_OK %d pictures" % saved)
	quit(0)


func _shot(shot_name: String) -> Image:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	image.save_png(_out.path_join(shot_name + ".png"))
	return image


## Mean difference of two pictures' luminance (0..1), on a small copy.
func _difference(a: Image, b: Image) -> float:
	var small_a: Image = a.duplicate() as Image
	var small_b: Image = b.duplicate() as Image
	small_a.resize(160, 90, Image.INTERPOLATE_BILINEAR)
	small_b.resize(160, 90, Image.INTERPOLATE_BILINEAR)
	var total: float = 0.0
	for y: int in range(90):
		for x: int in range(160):
			total += absf(small_a.get_pixel(x, y).get_luminance() - small_b.get_pixel(x, y).get_luminance())
	return total / (160.0 * 90.0)


func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
