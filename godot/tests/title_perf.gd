extends SceneTree
## Load time and frame rate of the title screen as the player gets it (window, not headless):
##
##   godot --path godot --resolution 1920x1080 --script res://tests/title_perf.gd -- --out=<any> [--seconds=10] [--novsync]
##
## `--out=` only puts the `App` autoload into test mode (the window and the player's settings stay untouched).
## Prints TITLE_PERF_LOAD (scene load, instantiate, build, first frame) and TITLE_PERF_FPS (average and 1 % low
## over the measured seconds, taken from real frame times). Exit code 0 or 1.

var _seconds: float = 10.0
var _no_vsync: bool = false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			_seconds = float(arg.trim_prefix("--seconds="))
		elif arg == "--novsync":
			_no_vsync = true
	_run.call_deferred()


func _run() -> void:
	if not ClubhouseRoom.assets_available() or not FinaleArena.assets_available():
		print("TITLE_PERF_FAIL the room or arena assets are missing")
		quit(1)
		return
	if _no_vsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var window: Window = root
	print("TITLE_PERF_ENV window %s, screen %s, refresh %.1f Hz, vsync mode %d, adapter %s" % [
			window.size, DisplayServer.screen_get_size(), DisplayServer.screen_get_refresh_rate(),
			DisplayServer.window_get_vsync_mode(), RenderingServer.get_video_adapter_name()])
	var t0: int = Time.get_ticks_usec()
	var scene: PackedScene = load("res://scenes/menu/title_screen.tscn")
	var t_loaded: int = Time.get_ticks_usec()
	var title: Node = scene.instantiate()
	var t_instantiated: int = Time.get_ticks_usec()
	root.add_child(title)
	var t_built: int = Time.get_ticks_usec()
	await process_frame
	await RenderingServer.frame_post_draw
	var t_first: int = Time.get_ticks_usec()
	print("TITLE_PERF_LOAD load %.0f ms, instantiate %.0f ms, add_child/_ready %.0f ms, first frame %.0f ms after add_child; scene start to first frame %.0f ms; process start to first frame %d ms" % [
			(t_loaded - t0) / 1000.0, (t_instantiated - t_loaded) / 1000.0, (t_built - t_instantiated) / 1000.0, (t_first - t_built) / 1000.0,
			(t_first - t0) / 1000.0, Time.get_ticks_msec()])
	# Settle for a second (the first frames compile shaders), then measure.
	var settle_until: int = Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < settle_until:
		await process_frame
	var times: PackedFloat64Array = PackedFloat64Array()
	var last: int = Time.get_ticks_usec()
	var end: int = last + int(_seconds * 1000000.0)
	while last < end:
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append((now - last) / 1000000.0)
		last = now
	var total: float = 0.0
	for dt: float in times:
		total += dt
	var sorted: PackedFloat64Array = times.duplicate()
	sorted.sort()
	var worst_count: int = maxi(1, int(ceil(sorted.size() * 0.01)))
	var worst_sum: float = 0.0
	for i: int in range(sorted.size() - worst_count, sorted.size()):
		worst_sum += sorted[i]
	var p99: float = sorted[mini(sorted.size() - 1, int(floor(sorted.size() * 0.99)))]
	print("TITLE_PERF_FPS frames %d in %.2f s: average %.1f fps, 1%% low %.1f fps (mean of the worst %d frames), 99th percentile frame %.1f ms (%.1f fps), worst frame %.1f ms, best frame %.1f ms" % [
			times.size(), total, float(times.size()) / total, float(worst_count) / worst_sum, worst_count, p99 * 1000.0, 1.0 / p99,
			sorted[sorted.size() - 1] * 1000.0, sorted[0] * 1000.0])
	quit(0)
