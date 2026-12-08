extends SceneTree
## Look-check of the front window in the south wall, from inside: the window and the door seen from the table, the
## curtain rod under the fairy lights, the door with the poster west of it, and the view out to the gate, the lamp
## and the meter box. Judged by eye. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/front_window_look.gd -- --out=<dir>
##
## Prints FRONT_WINDOW_LOOK_OK <pictures> or FRONT_WINDOW_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## Views in room build coordinates (x east, y north, z up): name, eye, target, vertical field of view.
const VIEWS: Array[Array] = [
	["w1_from_table", Vector3(0.8, 0.6, 1.3), Vector3(-0.6, -3.7, 1.5), 66.0],
	["w2_rod_and_lights", Vector3(0.45, -2.5, 1.85), Vector3(0.45, -3.7, 2.2), 52.0],
	["w3_view_out", Vector3(0.45, -2.9, 1.5), Vector3(-0.3, -12.0, 1.0), 55.0],
	["w4_door_and_poster", Vector3(-0.9, -1.3, 1.5), Vector3(-2.5, -3.7, 1.45), 62.0],
]

var _out: String = ""
var _saved: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	var room: ClubhouseRoom = ClubhouseRoom.new()
	root.add_child(room)
	if _out.is_empty() or room.data.is_empty():
		print("FRONT_WINDOW_LOOK_FAIL no --out folder, or the room assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	var camera: Camera3D = Camera3D.new()
	camera.near = 0.02
	camera.far = 160.0
	root.add_child(camera)
	camera.make_current()
	for view: Array in VIEWS:
		camera.fov = float(view[3])
		camera.position = _godot(view[1] as Vector3)
		camera.look_at(_godot(view[2] as Vector3), Vector3.UP)
		for _i: int in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(_out.path_join(String(view[0]) + ".png")) == OK:
			_saved += 1
	var ok: bool = _saved == VIEWS.size()
	print("FRONT_WINDOW_LOOK_OK %d pictures" % _saved if ok else "FRONT_WINDOW_LOOK_FAIL %d of %d pictures saved" % [_saved, VIEWS.size()])
	quit(0 if ok else 1)


## Room build coordinates (x east, y north, z up) -> Godot's (x, up, -north).
static func _godot(point: Vector3) -> Vector3:
	return Vector3(point.x, point.z, -point.y)
