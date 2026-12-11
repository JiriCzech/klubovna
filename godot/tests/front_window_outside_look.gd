extends SceneTree
## Look-check of the front window with the house round it (the room and the arena together, as the title screen
## builds them): the sill, the reveal and the glass from the yard and from inside, with the room lit and dark, the
## curtains drawn back and closed. Judged by eye (plan_flow_vecera, block 2, step 2d). Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/front_window_outside_look.gd -- --out=<dir>
##
## Prints FRONT_WINDOW_OUTSIDE_LOOK_OK <pictures> or FRONT_WINDOW_OUTSIDE_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## Godot coordinates: the south wall's outer face is at z 3.86, the window's middle at x 0.45, its sill at y 1.05.
## {name, eye, target, fov, lit (the room's lights), curtains (0 drawn back, 1 closed)}
const VIEWS: Array[Dictionary] = [
	{"name": "o1_sill_left_above", "eye": Vector3(-0.55, 1.55, 4.75), "target": Vector3(0.35, 1.05, 3.9), "fov": 45.0, "lit": true, "curtains": 0.0},
	{"name": "o2_sill_right_low", "eye": Vector3(1.6, 0.85, 4.7), "target": Vector3(0.75, 1.08, 3.9), "fov": 45.0, "lit": true, "curtains": 0.0},
	{"name": "o3_front", "eye": Vector3(0.45, 1.6, 6.4), "target": Vector3(0.45, 1.6, 3.8), "fov": 45.0, "lit": true, "curtains": 0.0},
	{"name": "o4_reveal_left", "eye": Vector3(1.1, 1.7, 4.6), "target": Vector3(-0.35, 1.5, 3.85), "fov": 40.0, "lit": true, "curtains": 0.0},
	{"name": "o5_top_corner", "eye": Vector3(0.0, 1.3, 4.6), "target": Vector3(1.2, 2.15, 3.85), "fov": 40.0, "lit": true, "curtains": 0.0},
	{"name": "i1_inside_sill_down", "eye": Vector3(0.45, 1.55, 3.42), "target": Vector3(0.45, 1.02, 3.86), "fov": 60.0, "lit": true, "curtains": 0.0},
	{"name": "i2_inside_corner", "eye": Vector3(0.1, 1.35, 3.2), "target": Vector3(1.3, 1.05, 3.9), "fov": 50.0, "lit": true, "curtains": 0.0},
	{"name": "i3_inside_whole", "eye": Vector3(0.45, 1.5, 1.2), "target": Vector3(0.45, 1.6, 3.8), "fov": 60.0, "lit": true, "curtains": 0.0},
	{"name": "c1_front_closed", "eye": Vector3(0.45, 1.6, 6.4), "target": Vector3(0.45, 1.6, 3.8), "fov": 45.0, "lit": true, "curtains": 1.0},
	{"name": "c2_inside_closed", "eye": Vector3(0.45, 1.5, 1.2), "target": Vector3(0.45, 1.6, 3.8), "fov": 60.0, "lit": true, "curtains": 1.0},
	{"name": "c3_inside_half", "eye": Vector3(0.45, 1.5, 1.2), "target": Vector3(0.45, 1.6, 3.8), "fov": 60.0, "lit": true, "curtains": 0.5},
	{"name": "d1_front_dark", "eye": Vector3(0.45, 1.6, 6.4), "target": Vector3(0.45, 1.6, 3.8), "fov": 45.0, "lit": false, "curtains": 0.0},
	{"name": "d2_glass_glancing", "eye": Vector3(-1.0, 1.5, 5.0), "target": Vector3(0.6, 1.6, 3.86), "fov": 45.0, "lit": false, "curtains": 0.0},
]

var _out: String = ""


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	if _out.is_empty() or not ClubhouseRoom.assets_available() or not FinaleArena.assets_available():
		print("FRONT_WINDOW_OUTSIDE_LOOK_FAIL no --out folder, or the room or arena assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	var scene: PackedScene = load("res://scenes/menu/title_screen.tscn")
	var title: Node = scene.instantiate()
	root.add_child(title)
	await process_frame
	var night: YardNight = title.get("night") as YardNight
	var room: ClubhouseRoom = title.get("_room") as ClubhouseRoom
	var arena: FinaleArena = title.get("_arena") as FinaleArena
	if night == null or room == null or arena == null:
		print("FRONT_WINDOW_OUTSIDE_LOOK_FAIL the title screen has no room, arena or night")
		quit(1)
		return
	title.set("drift", false)
	night.snowfall_override = 0.0
	night.gust_override = 0.0
	(title.get("_menu") as Control).visible = false
	await _seconds(9.0)
	var saved: int = 0
	for view: Dictionary in VIEWS:
		var level: float = 1.0 if bool(view["lit"]) else 0.0
		room.set_lamp_level(level)
		room.set_light_level("fairy", level)
		room.set_light_level("floor_lamp", level)
		room.set_light_level("neon", level)
		arena.set_porch_light(level)
		night.sync_window_light()
		if room.has_method("set_front_curtains_closed"):
			room.call("set_front_curtains_closed", float(view["curtains"]))
		title.call("set_view", view["eye"], view["target"], view["fov"])
		for _i: int in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(_out.path_join(String(view["name"]) + ".png"))
		saved += 1
	print("FRONT_WINDOW_OUTSIDE_LOOK_OK %d pictures" % saved)
	quit(0)


func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
