extends SceneTree
## Look-check of the arcade "Vesmírná hlídka": the cabinet in its corner (lit, and with the plug out), the
## screen's pages (title, a game, the table, the boot test), the socket with the plug in and out, and the room
## in the dark with only the moon and the arcade. Judged by eye. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/arcade_look.gd -- --out=<dir>
##
## Prints ARCADE_LOOK_OK <pictures> or ARCADE_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
const STEP: float = 1.0 / 60.0

var _out: String = ""
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _arcade: ArcadeMachine = null
var _saved: int = 0
var _wanted: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	_room = ClubhouseRoom.new()
	root.add_child(_room)
	var screens: Dictionary = _room.data.get("screens", {})
	if _out.is_empty() or _room.data.is_empty() or _room.devices == null or not screens.has("arcade"):
		print("ARCADE_LOOK_FAIL no --out folder, or the room assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	_camera = Camera3D.new()
	_camera.near = 0.02
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()
	_arcade = ArcadeMachine.new()
	root.add_child(_arcade)
	var corners: PackedVector3Array = PackedVector3Array()
	for corner: Variant in screens["arcade"]["corners"]:
		corners.append(ClubhouseRoom._vec(corner as Array))
	var scores: ArcadeScores = ArcadeScores.new("user://arcade_look_scores.json")
	for entry: Array in [["MAX", 4210, 7], ["EVA", 3180, 6], ["JZL", 2450, 5], ["TOM", 1320, 3], ["LEA", 640, 2]]:
		scores.insert(String(entry[0]), int(entry[1]), int(entry[2]))
	_arcade.setup(_room.model_mesh(String(screens["arcade"]["mesh"])), corners, scores)
	await _tick(1.0)

	var corner_eye: Vector3 = Vector3(2.05, 1.55, 1.60)
	var corner_at: Vector3 = Vector3(2.85, 3.30, 1.00)
	var socket_eye: Vector3 = Vector3(2.00, 3.05, 0.55)
	var socket_at: Vector3 = Vector3(2.45, 3.66, 0.15)
	# The screen's pages, seen as the player at the arcade sees them.
	_camera.fov = ArcadeMachine.FOCUS_FOV
	_camera.global_transform = _arcade.focus_view()
	await _shot("a01_screen_title")
	_arcade.screen.autoplay = true
	_arcade.screen.start_game(11)
	await _tick(9.0)
	await _shot("a02_screen_game")
	_arcade.screen.game.over = true
	await _tick(ArcadeScreen.OVER_SEC + 0.3)
	await _shot("a03_screen_table")
	# The cabinet in the room, lit as in the game.
	await _view(corner_eye, corner_at, 55.0)
	await _shot("a04_corner_on")
	await _view(socket_eye, socket_at, 46.0)
	await _shot("a05_socket_plug_in")
	# The plug out: the screen, the marquee, the edge and its light on the room go out.
	_unplug(true)
	await _tick(1.0)
	await _shot("a06_socket_plug_out")
	await _view(corner_eye, corner_at, 55.0)
	await _shot("a07_corner_off")
	# The room dark but for the moon: with the arcade off, then on.
	_room.set_lamp_level(0.0)
	_room.set_fire_level(0.0)
	for light_id: String in ["fairy", "floor_lamp", "neon"]:
		_room.set_light_level(light_id, 0.0)
	await _view(Vector3(0.3, -0.6, 1.65), Vector3(2.6, 3.2, 0.95), 62.0)
	await _tick(0.3)
	await _shot("a08_dark_room_arcade_off")
	_unplug(false)
	await _tick(1.1)
	await _shot("a09_dark_room_arcade_booting")
	await _tick(3.0)
	await _shot("a10_dark_room_arcade_on")
	# The boot test on the screen.
	_unplug(true)
	await _tick(0.6)
	_unplug(false)
	_camera.fov = ArcadeMachine.FOCUS_FOV
	_camera.global_transform = _arcade.focus_view()
	await _tick(1.3)
	await _shot("a11_screen_boot_lines")
	await _tick(0.75)
	await _shot("a12_screen_boot_bars")
	DirAccess.remove_absolute("user://arcade_look_scores.json")
	print("ARCADE_LOOK_OK %d pictures" % _saved if _saved == _wanted else "ARCADE_LOOK_FAIL %d of %d pictures saved" % [_saved, _wanted])
	quit(0 if _saved == _wanted else 1)


## The plug out (`out`) or back in: what `RoomControls` and the game do on `ClubhouseState.plug_changed`.
func _unplug(out: bool) -> void:
	_room.devices.set_plug("arcade", not out, 0.0)
	_room.switch_light("arcade", not out)
	_arcade.set_powered(not out)


func _view(eye: Vector3, target: Vector3, fov: float) -> void:
	_camera.fov = fov
	_camera.position = _godot(eye)
	_camera.look_at(_godot(target), Vector3.UP)
	await _tick(0.1)


func _shot(shot_name: String) -> void:
	_wanted += 1
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if image.save_png(_out.path_join("%s.png" % shot_name)) == OK:
		_saved += 1


## Runs the arcade for `seconds` of frames at a fixed step.
func _tick(seconds: float) -> void:
	for _i: int in range(ceili(seconds / STEP)):
		_arcade.tick(STEP)
		await process_frame


## Room build coordinates (x east, y north, z up) -> Godot's (x, up, -north).
static func _godot(point: Vector3) -> Vector3:
	return Vector3(point.x, point.z, -point.y)
