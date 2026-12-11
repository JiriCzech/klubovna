extends SceneTree
## Look-check of the stove (plan_kamna.md, parts A and D): the stove with its split wood, axe and matches, and the
## fire in every stage with the door shut and open, with the lamps on and in the dark. Judged by eye. Needs a
## window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/stove_look.gd -- --out=<dir>
##
## Prints STOVE_LOOK_OK <pictures> or STOVE_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
const STEP: float = 1.0 / 60.0
# Views in room build coordinates (x east, y north, z up).
const CLOSE_EYE: Vector3 = Vector3(2.10, -2.40, 0.72)
const CLOSE_AT: Vector3 = Vector3(2.78, -3.08, 0.47)
const INSIDE_EYE: Vector3 = Vector3(2.33, -2.55, 0.80)
const INSIDE_AT: Vector3 = Vector3(2.78, -3.08, 0.39)
# The player standing a few steps away.
const STAND_EYE: Vector3 = Vector3(1.55, -1.85, 1.60)
const STAND_AT: Vector3 = Vector3(2.78, -3.08, 0.50)
const CORNER_EYE: Vector3 = Vector3(0.75, -1.25, 1.45)
const CORNER_AT: Vector3 = Vector3(2.75, -3.05, 0.45)
const ROOM_EYE: Vector3 = Vector3(-1.9, 1.3, 1.55)
const ROOM_AT: Vector3 = Vector3(2.6, -2.9, 0.7)

var _out: String = ""
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _fire: StoveFire = null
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
	if _out.is_empty() or _room.data.is_empty() or _room.stove == null:
		print("STOVE_LOOK_FAIL no --out folder, or the room has no stove parts")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	_camera = Camera3D.new()
	_camera.near = 0.02
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()
	_fire = StoveFire.new()
	await _tick(0.5)

	# The laid fire, lamps on.
	await _view(CORNER_EYE, CORNER_AT, 55.0)
	await _shot("s01_corner_laid")
	await _view(STAND_EYE, STAND_AT, 70.0)
	await _shot("s01b_standing_player")
	await _view(Vector3(1.40, -2.55, 1.05), Vector3(1.93, -3.32, 0.22), 50.0)
	await _shot("s01c_basket")
	await _view(Vector3(2.50, -1.50, 0.95), Vector3(3.00, -2.00, 0.58), 45.0)
	await _shot("s01d_table_matches")
	await _view(CLOSE_EYE, CLOSE_AT, 50.0)
	await _shot("s02_laid_door_shut")
	_fire.set_door(true)
	await _tick(0.8)
	await _shot("s03_laid_door_open")
	await _view(INSIDE_EYE, INSIDE_AT, 42.0)
	await _shot("s04_laid_inside")
	# In the dark: the match has lit the paper.
	_lamps(false)
	_fire.light()
	await _tick(2.5)
	await _shot("s05_catching_paper_inside")
	await _view(CLOSE_EYE, CLOSE_AT, 50.0)
	await _tick(3.5)
	await _shot("s06_catching_door_open")
	_fire.set_door(false)
	await _tick(4.0)
	await _shot("s07_catching_door_shut")
	await _tick(StoveFire.CATCH_SEC / StoveFire.CATCH_OPEN_DOOR)
	await _tick(StoveFire.RISE_SEC + 1.0)
	await _shot("s08_burning_door_shut")
	await _view(CORNER_EYE, CORNER_AT, 55.0)
	await _shot("s09_burning_corner_dark")
	await _view(ROOM_EYE, ROOM_AT, 60.0)
	await _shot("s10_burning_room_dark")
	_fire.set_door(true)
	await _view(INSIDE_EYE, INSIDE_AT, 42.0)
	await _tick(0.8)
	await _shot("s11_burning_inside")
	_lamps(true)
	await _tick(0.3)
	await _shot("s12_burning_inside_lamps_on")
	_lamps(false)
	# Half burnt, then the last flames.
	_advance(StoveFire.PIECE_BURN_SEC)
	await _tick(0.5)
	await _shot("s13_half_burnt_inside")
	_advance(_fire.fuel_sec() - 22.0)
	await _tick(0.5)
	await _shot("s14_last_flames_inside")
	# Coals.
	_advance(30.0)
	await _tick(0.5)
	await _shot("s15_embers_inside")
	await _view(CLOSE_EYE, CLOSE_AT, 50.0)
	_fire.set_door(false)
	await _tick(0.8)
	await _shot("s16_embers_door_shut")
	await _view(ROOM_EYE, ROOM_AT, 60.0)
	await _shot("s17_embers_room_dark")
	# Feeding the coals: the piece smokes, catches, the fire rises again.
	_fire.set_door(true)
	await _view(INSIDE_EYE, INSIDE_AT, 42.0)
	_fire.add_piece()
	await _tick(3.0)
	await _shot("s18_piece_on_embers")
	await _tick(StoveFire.PIECE_CATCH_EMBERS_SEC)
	await _shot("s19_piece_caught")
	_fire.add_piece()
	_fire.add_piece()
	await _tick(StoveFire.PIECE_CATCH_FIRE_SEC + 3.0)
	await _shot("s20_three_pieces")
	# Late coals, then cold, then laid again.
	_advance(_fire.fuel_sec() + 5.0)
	_advance(StoveFire.EMBERS_SEC * 0.75)
	await _tick(0.5)
	await _shot("s21_embers_late_inside")
	_advance(StoveFire.EMBERS_SEC)
	_lamps(true)
	await _tick(0.5)
	await _shot("s22_cold_inside")
	_fire.prepare()
	await _tick(0.3)
	await _shot("s23_laid_again_inside")
	var cold_ok: bool = _fire.stage == StoveFire.Stage.LAID
	var ok: bool = _saved == _wanted and cold_ok
	print("STOVE_LOOK_OK %d pictures" % _saved if ok else "STOVE_LOOK_FAIL %d of %d pictures saved, laid again: %s" % [_saved, _wanted, cold_ok])
	quit(0 if ok else 1)


func _lamps(on: bool) -> void:
	_room.set_lamp_level(1.0 if on else 0.0)
	for light_id: String in ["fairy", "floor_lamp", "neon", "arcade"]:
		_room.set_light_level(light_id, 1.0 if on else 0.0)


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


## Shows the fire as the game does: the firebox and the room's light.
func _show() -> void:
	_room.stove.show_fire(_fire)
	var light: Dictionary = StoveView.room_light(_fire)
	_room.set_fire_tone(light["tint"], float(light["flicker"]), float(light["pace"]))
	_room.set_fire_level(float(light["level"]))


## Runs the fire for `seconds` of frames at a fixed step.
func _tick(seconds: float) -> void:
	for _i: int in range(ceili(seconds / STEP)):
		_fire.tick(STEP)
		_show()
		await process_frame


## Runs the fire for `seconds` without drawing.
func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_fire.tick(minf(0.25, left))
		left -= 0.25
	_show()


## Room build coordinates (x east, y north, z up) -> Godot's (x, up, -north).
static func _godot(point: Vector3) -> Vector3:
	return Vector3(point.x, point.z, -point.y)
