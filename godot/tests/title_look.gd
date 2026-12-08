extends SceneTree
## Look-check of the title screen's view from the yard: the real title screen (the menu and its shades included) with
## its camera put on each candidate view in turn, the drift off. Judged by eye. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/title_look.gd -- --out=<dir>
##
## Prints TITLE_LOOK_OK <pictures> or TITLE_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## Candidate views (Godot coordinates: the house's south wall faces +Z at z 3.86, the gate is at z 11). The first one
## is the title screen's own.
const VIEWS: Array[Dictionary] = [
	{"name": "f1_low_yard", "eye": Vector3(-5.6, 1.1, 10.3), "target": Vector3(-2.3, 2.6, 2.0), "fov": 52.0},
	{"name": "f2_low_tree", "eye": Vector3(-6.2, 1.15, 10.4), "target": Vector3(-2.5, 2.6, 2.0), "fov": 50.0},
	{"name": "f3_yard_wide", "eye": Vector3(-5.0, 1.3, 10.2), "target": Vector3(-2.3, 2.5, 1.8), "fov": 54.0},
	{"name": "f4_lane_west", "eye": Vector3(-6.0, 1.5, 12.0), "target": Vector3(-2.6, 2.4, 2.6), "fov": 50.0},
]

var _out: String = ""


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	if _out.is_empty() or not ClubhouseRoom.assets_available() or not FinaleArena.assets_available():
		print("TITLE_LOOK_FAIL no --out folder, or the room or arena assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	var started: int = Time.get_ticks_msec()
	var scene: PackedScene = load("res://scenes/menu/title_screen.tscn")
	var title: Node = scene.instantiate()
	root.add_child(title)
	await process_frame
	print("TITLE_LOOK built in %d ms" % (Time.get_ticks_msec() - started))
	await _seconds(2.5)
	title.set("drift", false)
	var saved: int = 0
	for view: Dictionary in VIEWS:
		title.call("set_view", view["eye"], view["target"], view["fov"])
		for _i: int in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_out.path_join(String(view["name"]) + ".png"))
		saved += 1
	print("TITLE_LOOK_OK %d pictures" % saved)
	quit(0)


func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
