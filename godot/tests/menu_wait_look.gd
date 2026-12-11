extends SceneTree
## Look-check of the waiting menu (plan_flow_vecera, block 2, step 2c): the real title screen with the dark clubhouse,
## from its own view and from views that show every light outside (the cottage, the village, the gate lamp), with the
## snowfall and a gust held. Judged by eye. It also measures the brightest spot of each picture's 3D view, by region.
## Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/menu_wait_look.gd -- --out=<dir>
##
## Prints MENU_WAIT_LOOK_OK <pictures> or MENU_WAIT_LOOK_FAIL; exit code 0 or 1.

const SIZE: Vector2i = Vector2i(1280, 720)
## {name, eye, target, fov, snow (0..1), gust (0..1), menu (shown or hidden)}
const VIEWS: Array[Dictionary] = [
	{"name": "w1_menu_light_snow", "eye": Vector3(-5.6, 1.1, 10.3), "target": Vector3(-2.3, 2.6, 2.0), "fov": 52.0, "snow": 0.45, "gust": 0.0, "menu": true},
	{"name": "w2_menu_no_snow", "eye": Vector3(-5.6, 1.1, 10.3), "target": Vector3(-2.3, 2.6, 2.0), "fov": 52.0, "snow": 0.0, "gust": 0.0, "menu": false},
	{"name": "w3_menu_gust", "eye": Vector3(-5.6, 1.1, 10.3), "target": Vector3(-2.3, 2.6, 2.0), "fov": 52.0, "snow": 1.0, "gust": 1.0, "menu": false},
	{"name": "w4_house_front", "eye": Vector3(-1.2, 1.5, 9.6), "target": Vector3(-0.8, 1.7, 3.8), "fov": 50.0, "snow": 0.0, "gust": 0.0, "menu": false},
	{"name": "w5_cottage", "eye": Vector3(4.5, 1.6, 6.0), "target": Vector3(30.0, 2.0, -2.0), "fov": 40.0, "snow": 0.0, "gust": 0.0, "menu": false},
	{"name": "w6_village_gate", "eye": Vector3(-2.0, 1.6, 6.0), "target": Vector3(-2.5, 6.0, 60.0), "fov": 55.0, "snow": 0.0, "gust": 0.0, "menu": false},
	{"name": "w7_window_close", "eye": Vector3(0.6, 1.5, 6.3), "target": Vector3(0.45, 1.6, 3.8), "fov": 50.0, "snow": 0.0, "gust": 0.0, "menu": false},
]

var _out: String = ""


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	if _out.is_empty() or not ClubhouseRoom.assets_available() or not FinaleArena.assets_available():
		print("MENU_WAIT_LOOK_FAIL no --out folder, or the room or arena assets are missing")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	var scene: PackedScene = load("res://scenes/menu/title_screen.tscn")
	var title: Node = scene.instantiate()
	root.add_child(title)
	await process_frame
	var night: YardNight = title.get("night") as YardNight
	if night == null:
		print("MENU_WAIT_LOOK_FAIL the title screen has no YardNight")
		quit(1)
		return
	title.set("drift", false)
	var menu: Control = title.get("_menu") as Control
	var saved: int = 0
	for view: Dictionary in VIEWS:
		title.call("set_view", view["eye"], view["target"], view["fov"])
		night.snowfall_override = float(view["snow"])
		night.gust_override = float(view["gust"])
		menu.visible = bool(view["menu"])
		# The snowfall needs its fall time to thin out or fill up; a gust a couple of seconds to carry its dust.
		await _seconds(11.0 if saved < 3 else 2.5)
		for _i: int in range(4):
			await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		image.save_png(_out.path_join(String(view["name"]) + ".png"))
		print("MENU_WAIT_LOOK %s brightest %s" % [view["name"], _brightest(image)])
		saved += 1
	print("MENU_WAIT_LOOK_OK %d pictures" % saved)
	quit(0)


## The brightest 8x8 block of the picture: its mean luminance (0..1) and where it is (share of width, height).
func _brightest(image: Image) -> String:
	var small: Image = image.duplicate() as Image
	small.resize(image.get_width() >> 3, image.get_height() >> 3, Image.INTERPOLATE_BILINEAR)
	var best: float = 0.0
	var at: Vector2 = Vector2.ZERO
	for y: int in range(small.get_height()):
		for x: int in range(small.get_width()):
			var luminance: float = small.get_pixel(x, y).get_luminance()
			if luminance > best:
				best = luminance
				at = Vector2(float(x) / small.get_width(), float(y) / small.get_height())
	return "%.2f at (%.2f, %.2f)" % [best, at.x, at.y]


func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame
