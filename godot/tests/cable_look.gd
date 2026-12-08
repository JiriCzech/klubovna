extends SceneTree
## Look-check of the room's cables, sockets, drawers and the gramophone's corner: close-up pictures of every place
## where a cable meets a wall, a skirting, a piece of furniture or its device (c01-c24), and of the records in
## their crate, one of them held half way out of its sleeve (g01-g04). Judged by eye; the numbers are the room
## build's clip check (`blender/scripts/audit_room.py`) and the devices test's `RecordClipProbe`. Needs a window,
## so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/cable_look.gd -- --out=<dir>
##
## Prints CABLE_LOOK_OK <pictures> or CABLE_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## The pictures are brighter than the game, so a dark cable shows against dark wood.
const EXPOSURE: float = 3.2
## Views in the room build's coordinates (x east, y north, z up): name, eye, target, field of view; `open` lists
## the room parts put into another pose for the picture ("part:pose").
const VIEWS: Array[Dictionary] = [
	{"name": "c01_gramophone_socket", "eye": Vector3(-2.55, -0.10, 0.55), "target": Vector3(-3.39, -0.50, 0.20), "fov": 42.0},
	{"name": "c02_chest_gap_from_above", "eye": Vector3(-3.33, -0.60, 1.30), "target": Vector3(-3.38, -1.15, 0.40), "fov": 40.0},
	{"name": "c03_chest_gap_floor", "eye": Vector3(-3.05, -0.25, 0.22), "target": Vector3(-3.38, -0.80, 0.02), "fov": 46.0},
	{"name": "c04_turntable_back", "eye": Vector3(-3.15, -1.05, 1.70), "target": Vector3(-3.345, -1.17, 0.80), "fov": 36.0},
	{"name": "c05_turntable_lid_rail", "eye": Vector3(-3.22, -1.95, 1.12), "target": Vector3(-3.37, -1.05, 0.98), "fov": 36.0, "open": ["lid:open"]},
	{"name": "c06_speaker_cable", "eye": Vector3(-3.05, -0.80, 1.50), "target": Vector3(-3.31, -0.82, 0.80), "fov": 40.0},
	{"name": "c07_neon_cable", "eye": Vector3(-2.05, 2.45, 1.25), "target": Vector3(-1.47, 3.70, 1.00), "fov": 60.0},
	{"name": "c08_neon_rail", "eye": Vector3(-1.82, 3.38, 1.12), "target": Vector3(-1.48, 3.69, 1.00), "fov": 40.0},
	{"name": "c09_neon_socket_skirting", "eye": Vector3(-1.85, 3.15, 0.38), "target": Vector3(-1.44, 3.69, 0.10), "fov": 44.0},
	{"name": "c10_neon_plug_out", "eye": Vector3(-1.75, 3.25, 0.30), "target": Vector3(-1.38, 3.68, 0.03), "fov": 44.0, "plug_out": "neon"},
	{"name": "c11_lamp_socket", "eye": Vector3(2.62, 0.80, 0.50), "target": Vector3(3.37, 0.27, 0.10), "fov": 46.0},
	{"name": "c12_lamp_foot", "eye": Vector3(2.55, 0.62, 0.38), "target": Vector3(3.12, 0.36, 0.0), "fov": 46.0},
	{"name": "c13_arcade_cable", "eye": Vector3(1.95, 2.95, 0.48), "target": Vector3(2.52, 3.66, 0.08), "fov": 46.0},
	{"name": "c14_pc_strip", "eye": Vector3(-2.55, 0.95, 0.40), "target": Vector3(-3.30, 1.20, 0.04), "fov": 46.0},
	{"name": "c15_pc_tower_back", "eye": Vector3(-3.20, 1.70, 0.62), "target": Vector3(-3.33, 1.45, 0.25), "fov": 50.0},
	{"name": "c16_pc_socket", "eye": Vector3(-2.60, 0.10, 0.45), "target": Vector3(-3.39, 0.45, 0.15), "fov": 44.0},
	{"name": "c17_desk_top", "eye": Vector3(-2.72, 1.05, 1.38), "target": Vector3(-3.30, 1.05, 0.76), "fov": 50.0},
	{"name": "c18_desk_behind_monitor", "eye": Vector3(-3.25, 0.18, 1.02), "target": Vector3(-3.35, 1.05, 0.78), "fov": 44.0},
	{"name": "c19_desk_cables_down", "eye": Vector3(-3.28, 2.10, 0.95), "target": Vector3(-3.385, 1.30, 0.45), "fov": 44.0},
	{"name": "c20_drawer_top", "eye": Vector3(-2.55, -1.15, 1.30), "target": Vector3(-3.02, -1.15, 0.60), "fov": 52.0, "open": ["drawer_0:open"]},
	{"name": "c21_drawer_middle", "eye": Vector3(-2.55, -1.15, 1.10), "target": Vector3(-3.02, -1.15, 0.36), "fov": 52.0, "open": ["drawer_1:open"]},
	{"name": "c22_drawer_bottom", "eye": Vector3(-2.50, -1.15, 0.95), "target": Vector3(-3.02, -1.15, 0.13), "fov": 52.0, "open": ["drawer_2:open"]},
	{"name": "c23_switch", "eye": Vector3(-1.05, -3.10, 1.22), "target": Vector3(-1.27, -3.70, 1.12), "fov": 40.0},
	{"name": "c24_lamp_cord", "eye": Vector3(2.45, 0.62, 1.22), "target": Vector3(2.93, 0.40, 1.18), "fov": 40.0},
	# The records in their crate: the sleeves' open tops from above, the crate from its end, and a record held
	# half way out of the middle sleeve (`pull`: record, share of the way).
	{"name": "g01_sleeves_from_above", "eye": Vector3(-2.98, -1.52, 1.78), "target": Vector3(-3.15, -1.52, 1.10), "fov": 40.0},
	{"name": "g02_crate_from_its_end", "eye": Vector3(-3.06, -2.02, 1.22), "target": Vector3(-3.14, -1.52, 1.02), "fov": 40.0},
	{"name": "g03_record_half_out", "eye": Vector3(-2.62, -1.34, 1.50), "target": Vector3(-3.16, -1.52, 1.24), "fov": 46.0, "pull": [1, 0.55]},
	{"name": "g04_record_half_out_from_above", "eye": Vector3(-2.98, -1.52, 1.95), "target": Vector3(-3.16, -1.52, 1.15), "fov": 44.0, "pull": [1, 0.55]},
]

var _out: String = ""
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _player: RecordPlayer = null


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	_room = ClubhouseRoom.new()
	root.add_child(_room)
	if _out.is_empty() or _room.data.is_empty() or _room.devices == null:
		print("CABLE_LOOK_FAIL no --out folder, or the room assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	_camera = Camera3D.new()
	_camera.near = 0.02
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()
	_room.environment.tonemap_exposure *= EXPOSURE
	# The gramophone's records: all three in the crate, as after the dusty one was found.
	var deck: TurntableState = TurntableState.new()
	for record_id: int in range(VinylRecords.count()):
		deck.add_record(record_id)
	_player = RecordPlayer.new()
	_player.name = "RecordPlayer"
	root.add_child(_player)
	_player.setup(_room, deck)
	_player.add_dusty_record()
	_player.set_camera_override(_camera)
	await _frames(20)
	var saved: int = 0
	for view: Dictionary in VIEWS:
		var poses: Array = view.get("open", [])
		var before: Dictionary[String, String] = {}
		for pose: String in poses:
			var part: String = pose.get_slice(":", 0)
			before[part] = _room.devices.state_of(part)
			_room.devices.set_state(part, pose.get_slice(":", 1), 0.0)
		var socket: String = String(view.get("plug_out", ""))
		if not socket.is_empty():
			_room.devices.set_plug(socket, false, 0.0)
		_camera.fov = float(view["fov"])
		_camera.position = _godot(view["eye"])
		_camera.look_at(_godot(view["target"]), Vector3.UP)
		await _frames(4)
		var pull: Array = view.get("pull", [])
		if not pull.is_empty():
			# The way a player does it: press on the sleeve's top edge and drag up, the button held.
			_player.enter()
			var from: Vector2 = _player.screen_point_of("sleeve:%d" % int(pull[0]))
			_player.move_pointer_to(from)
			_player.press()
			_player.move_pointer_to(from - Vector2(0.0, _player.pull_pixels() * float(pull[1])))
			await _frames(40)
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		if image.save_png(_out.path_join("%s.png" % view["name"])) == OK:
			saved += 1
		if not pull.is_empty():
			_player.release()
			await _frames(50)
			_player.leave()
		for part: String in before:
			_room.devices.set_state(part, before[part], 0.0)
		if not socket.is_empty():
			_room.devices.set_plug(socket, true, 0.0)
	print("CABLE_LOOK_OK %d pictures" % saved if saved == VIEWS.size() else "CABLE_LOOK_FAIL %d of %d pictures saved" % [saved, VIEWS.size()])
	quit(0 if saved == VIEWS.size() else 1)


## Room build coordinates (x east, y north, z up) -> Godot's (x, up, -north).
static func _godot(point: Vector3) -> Vector3:
	return Vector3(point.x, point.z, -point.y)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await process_frame
