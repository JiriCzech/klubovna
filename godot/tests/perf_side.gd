extends RefCounted
## Side test that measures, not checks: the frame rate of three scenes on each quality preset
## (plan_playtest_eda.md, block F): the room with the three friends at the table, the yard at night, and the fight
## with its crowd. Run it in a Full HD window, several times (the scatter between runs is large):
##
##   godot --path godot res://scenes/game/clubhouse.tscn --resolution 1920x1080 -- --side-test=res://tests/perf_side.gd --side-out=<dir>
##
## Prints one line per scene and preset: PERF <scene> | <preset> | fps | frame ms | worst ms | process ms | physics ms |
## render cpu ms | gpu ms (3D view) | draw calls | objects | thousand primitives.

const SETTLE_SEC: float = 1.2
const MEASURE_SEC: float = 3.0
const CROWD_WAIT_SEC: float = 90.0
const PRESETS: Array[QualitySettings.Preset] = [QualitySettings.Preset.SAVER, QualitySettings.Preset.LOW,
		QualitySettings.Preset.MEDIUM, QualitySettings.Preset.HIGH]


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for index: int in range(240):
		if game._all_friends_seated():
			break
		await game._seconds(0.5)
	if not game._all_friends_seated():
		problems.append("the friends did not sit down")
		return problems
	# `--perf-vsync` keeps the frames tied to the screen, as the game is played; without it they run free.
	var vsync: bool = OS.get_cmdline_user_args().has("--perf-vsync")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	print("PERF vsync %s, screen %.0f Hz" % [vsync, DisplayServer.screen_get_refresh_rate()])
	var world: Viewport = game._world
	RenderingServer.viewport_set_measure_render_time(world.get_viewport_rid(), true)
	print("PERF adapter %s, window %s, 3D view %s" % [RenderingServer.get_video_adapter_name(), game.get_window().size, world.size])

	var only: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--perf-only="):
			only = arg.trim_prefix("--perf-only=")

	# 0. At the table: seated, looking round from the chair (no cards dealt), the friends close around.
	if only.is_empty() or only == "table" or only == "parts":
		var seat: String = ""
		for id: String in game._room.seat_ids():
			if game._state.seat_is_free(id):
				seat = id
		var box: PropBody = game._props["card_game"]
		box.put_on(game._room.table_center() + Vector3(0.0, 0.01, 0.0), 0.0)
		await game._seconds(1.0)
		game._state.request_sit(1, seat)
		await game._seconds(1.5)
		if game._state.seat_of(1).is_empty():
			problems.append("the player did not sit down")
		if only == "parts":
			await _parts(game, "table")
		else:
			await _measure(game, "table")
		QualitySettings.apply(QualitySettings.Preset.LOW, world, game._room.environment)
		await game._shot("perf_table", true)
		game._state.request_stand(1)
		await game._seconds(1.5)
	if only == "table":
		return problems

	# 1. The room: standing south of the table, the three friends and the lamp in view.
	if only != "parts":
		var table: Vector3 = game._card_table.global_position
		await game._stand_and_look(table + Vector3.UP * 0.75, Vector3(0.0, 0.0, 1.0), 2.3)
		await game._seconds(1.0)
		await _measure(game, "room")
		QualitySettings.apply(QualitySettings.Preset.LOW, world, game._room.environment)
		await game._shot("perf_room", true)

	# 2. The yard at night, from the place the fight is fought from, before anybody comes.
	game._yard.go_dark(game._state.stove_lit)       # the night builds the yard's arena
	var stand: Vector3 = game._fight.stand_point()
	if stand == Vector3.INF:
		problems.append("no place to stand in the yard")
		return problems
	game._player.place_at(stand, NightRange.FACING)
	game._player_outside = true
	NightYard.mark_yard(game._player)
	game._room.environment.fog_depth_begin = NightYard.DARK_FOG_OUTSIDE_BEGIN
	await game._seconds(2.0)
	if only == "parts":
		await _parts(game, "yard")
		return problems
	await _measure(game, "yard")
	QualitySettings.apply(QualitySettings.Preset.LOW, world, game._room.environment)
	await game._shot("perf_yard", true)

	# 3. The fight as the evening has it: the crowd as many as stand up at once.
	if not game.start_range(false, false, 0, false):
		problems.append("the fight did not start")
		return problems
	var waited: float = 0.0
	while game._range.up().size() < NightRange.UP_AT_ONCE - 2 and waited < CROWD_WAIT_SEC:
		await game._seconds(0.5)
		waited += 0.5
	print("PERF fight: %d up after %.1f s" % [game._range.up().size(), waited])
	await _measure(game, "fight")
	QualitySettings.apply(QualitySettings.Preset.LOW, world, game._room.environment)
	await game._shot("perf_fight", true)
	print("PERF fight: %d up at the end" % game._range.up().size())
	return problems


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _measure(game: Control, scene: String) -> void:
	var world: Viewport = game._world
	for preset: QualitySettings.Preset in PRESETS:
		QualitySettings.apply(preset, world, game._room.environment)
		await game._seconds(SETTLE_SEC)
		var got: Array[float] = await _time(game, MEASURE_SEC)
		print("PERF %s | %s | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f | %d | %d | %d" % [scene, QualitySettings.label(preset),
				got[0], got[1], got[2], got[3], got[4], got[5], got[6],
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0)])


## Frames a second, frame ms, worst ms, process ms, physics ms, render cpu ms and gpu ms over `seconds`.
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _time(game: Control, seconds: float) -> Array[float]:
	var view: RID = (game._world as Viewport).get_viewport_rid()
	var frames: int = 0
	var worst: int = 0
	var process_ms: float = 0.0
	var physics_ms: float = 0.0
	var cpu_ms: float = 0.0
	var gpu_ms: float = 0.0
	var began: int = Time.get_ticks_usec()
	var last: int = began
	while Time.get_ticks_usec() - began < int(seconds * 1000000.0):
		await game.get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		frames += 1
		process_ms += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		physics_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()
		gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(view)
	var count: float = maxf(float(frames), 1.0)
	var span_ms: float = float(last - began) / 1000.0
	return [count * 1000.0 / span_ms, span_ms / count, float(worst) / 1000.0, process_ms / count, physics_ms / count,
			cpu_ms / count, gpu_ms / count]


## `--perf-only=parts`: what each part of the picture costs. Starts from the preset Nízká, takes one thing away,
## measures, and puts it back. Prints PERF_PART <scene> | <what is off> | fps | frame ms | gpu ms.
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _parts(game: Control, scene: String) -> void:
	var world: Viewport = game._world
	var env: Environment = game._room.environment
	var shadowed: Array[Light3D] = []
	var lit: int = 0
	for node: Node in world.find_children("*", "Light3D", true, false):
		var light: Light3D = node as Light3D
		if not light.is_visible_in_tree():
			continue
		lit += 1
		if light.shadow_enabled:
			shadowed.append(light)
			print("PERF_PART %s shadow light: %s %s" % [scene, light.get_class(), light.name])
	print("PERF_PART %s lights on: %d, of them with shadows: %d; fog %s, volumetric fog %s, ssao %s, glow %s" % [scene, lit,
			shadowed.size(), env.fog_enabled, env.volumetric_fog_enabled, env.ssao_enabled, env.glow_enabled])
	var fog_was: bool = env.fog_enabled
	for step: String in ["nothing (Nízká)", "ssao", "glow", "fxaa", "shadows", "fog", "ssao + glow + fxaa + shadows + fog",
			"scale 0.75", "scale 0.5", "nothing (Nízká) again"]:
		QualitySettings.apply(QualitySettings.Preset.LOW, world, env)
		env.fog_enabled = fog_was
		for light: Light3D in shadowed:
			light.shadow_enabled = true
		if step.contains("ssao"):
			env.ssao_enabled = false
		if step.contains("glow"):
			env.glow_enabled = false
		if step.contains("fxaa"):
			world.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		if step.contains("shadows"):
			for light: Light3D in shadowed:
				light.shadow_enabled = false
		if step.contains("fog"):
			env.fog_enabled = false
		if step.begins_with("scale"):
			world.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			world.scaling_3d_scale = float(step.get_slice(" ", 1))
		await game._seconds(SETTLE_SEC)
		var got: Array[float] = await _time(game, 2.5)
		print("PERF_PART %s | %s | %.1f | %.1f | %.1f" % [scene, step, got[0], got[1], got[6]])
	QualitySettings.apply(QualitySettings.Preset.LOW, world, env)
	env.fog_enabled = fog_was
	for light: Light3D in shadowed:
		light.shadow_enabled = true
