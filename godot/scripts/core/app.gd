extends Node
## Autoload `App`: what lives across scenes. It applies the player's settings, draws the fps counter and
## the fade between scenes, and owns the scene changes.
##
## Under a test (`--autotest=`, `--phone-test=`, `--arrival-test=`, `--out=`, `--baked=`, `--evening-fight-test=`) it does nothing: tests size their
## own windows and must not touch the player's settings. `--shots=<dir>` (menu screenshots) keeps the
## window as started. Under both, a window that stays minimized ends the run with TEST_FAIL: Godot draws
## nothing while minimized, so a test waiting for a frame would wait for ever.

signal settings_changed

const TITLE_SCENE: String = "res://scenes/menu/title_screen.tscn"
const CREATOR_SCENE: String = "res://scenes/creator/character_creator.tscn"
const CLUBHOUSE_SCENE: String = "res://scenes/game/clubhouse.tscn"
## Menus and the HUD are laid out for this size and scale with the window.
const UI_BASE: Vector2i = Vector2i(1920, 1080)
const FADE_SEC: float = 0.28
const FPS_WINDOW_SEC: float = 0.5
## A test fails when its window has been minimized this long without a break.
const MINIMIZED_FAIL_MSEC: int = 10000

var testing: bool = false
var taking_shots: bool = false

var _fade: ColorRect = null
var _loading: Label = null
var _fps: Label = null
var _changing: bool = false
var _fps_time: float = 0.0
var _fps_frames: int = 0
var _minimized_since_msec: int = -1     # -1: the window is not minimized
var _minimized_failed: bool = false
## True in a network game (set by `Net`): slow motion here would slow the world down for everybody.
var shared_time: bool = false
var _hit_stop_until_usec: int = 0
var _pre_hit_stop_scale: float = 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest=") or arg.begins_with("--phone-test=") or arg.begins_with("--arrival-test=") \
				or arg.begins_with("--out=") or arg.begins_with("--baked=") or arg.begins_with("--evening-fight-test=") \
				or arg.begins_with("--range-test=") or arg.begins_with("--turn-test=") \
				or arg.begins_with("--police-test=") or arg.begins_with("--night-props-test=") or arg.begins_with("--station-test=") \
				or arg.begins_with("--net-test=") or arg.begins_with("--devices-test=") or arg.begins_with("--threat-test=") or arg.begins_with("--grab-test="):
			testing = true
		elif arg.begins_with("--shots="):
			taking_shots = true
	GameSettings.save_enabled = not testing and not taking_shots
	# The buses and the routing are there under tests too (at full volume, whatever the player has set).
	GameAudio.setup()
	GameAudio.apply(testing or taking_shots)
	get_tree().node_added.connect(GameAudio.route)
	_build_overlay()
	if testing:
		return
	if taking_shots:
		GameSettings.apply_vsync()
	else:
		GameSettings.apply_window(get_window(), true)
	_fps.visible = GameSettings.show_fps()
	# The first scene fades in from black instead of popping up.
	_fade.color.a = 1.0
	_fade_to(0.0, FADE_SEC * 2.0)


func _process(delta: float) -> void:
	if _hit_stop_until_usec > 0 and Time.get_ticks_usec() >= _hit_stop_until_usec:
		clear_hit_stop()
	if testing or taking_shots:
		_watch_test_window()
	if not _fps.visible:
		return
	_fps_time += delta
	_fps_frames += 1
	if _fps_time >= FPS_WINDOW_SEC:
		_fps.text = "%d FPS" % roundi(float(_fps_frames) / _fps_time)
		_fps_time = 0.0
		_fps_frames = 0


## Single owner of `Engine.time_scale` for impact hit-stops: keeps the slowest scale until the latest
## real-time deadline and restores the pre-hit scale on expiry or scene change.
func hit_stop(duration_sec: float, slow_scale: float = 0.05) -> void:
	if shared_time:
		return
	var scaled: float = duration_sec * GameSettings.hit_stop()
	if scaled <= 0.001 or not is_inside_tree():
		return
	if _hit_stop_until_usec == 0:
		_pre_hit_stop_scale = Engine.time_scale
	_hit_stop_until_usec = maxi(_hit_stop_until_usec, Time.get_ticks_usec() + ceili(scaled * 1000000.0))
	Engine.time_scale = minf(Engine.time_scale, clampf(slow_scale, 0.0, 1.0))


func clear_hit_stop() -> void:
	if _hit_stop_until_usec > 0:
		Engine.time_scale = _pre_hit_stop_scale
		_hit_stop_until_usec = 0


func hit_stop_active() -> bool:
	return _hit_stop_until_usec > 0


func _exit_tree() -> void:
	clear_hit_stop()


## Ends a test whose window has stayed minimized for MINIMIZED_FAIL_MSEC, with the reason, instead of
## letting it hang until an outside timeout. Real time, so a test that changes the time scale is timed alike.
func _watch_test_window() -> void:
	if _minimized_failed or DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_MINIMIZED:
		_minimized_since_msec = -1
		return
	var now: int = Time.get_ticks_msec()
	if _minimized_since_msec < 0:
		_minimized_since_msec = now
	elif now - _minimized_since_msec >= MINIMIZED_FAIL_MSEC:
		_minimized_failed = true
		print("TEST_FAIL the window was minimized for %.0f s: Godot draws nothing while minimized, so the test cannot go on. Run it again and leave its window open (other windows may cover it)." % (MINIMIZED_FAIL_MSEC / 1000.0))
		get_tree().quit(1)


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if testing or key == null or not key.pressed or key.echo or key.physical_keycode != KEY_F11:
		return
	GameSettings.set_value(GameSettings.KEY_FULLSCREEN, not GameSettings.fullscreen())
	apply_settings()
	get_viewport().set_input_as_handled()


## Call after a setting changed: the window, v-sync and the fps counter follow, listeners are told.
func apply_settings() -> void:
	if not testing:
		if not taking_shots:
			GameSettings.apply_window(get_window())
		_fps.visible = GameSettings.show_fps()
	GameAudio.apply(testing or taking_shots)
	settings_changed.emit()


## Scales 2D (menus, HUD) with the window, laid out for `base`. 3D keeps the window's own resolution.
func set_ui_base(base: Vector2i = UI_BASE) -> void:
	if testing:
		return
	var window: Window = get_window()
	window.content_scale_size = base
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


## Changes the scene behind a fade to black, with a loading note while the next scene builds.
func go_to(scene_path: String) -> void:
	clear_hit_stop()
	if _changing:
		return
	if testing:
		get_tree().change_scene_to_file(scene_path)
		return
	_changing = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _fade_to(1.0, FADE_SEC).finished
	_loading.visible = true
	# Two frames, so the note is on screen before loading blocks the main thread.
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame
	await get_tree().process_frame
	_loading.visible = false
	await _fade_to(0.0, FADE_SEC * 1.6).finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_changing = false


func quit_game() -> void:
	clear_hit_stop()
	if _changing or testing:
		get_tree().quit()
		return
	_changing = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _fade_to(1.0, FADE_SEC).finished
	get_tree().quit()


func _fade_to(alpha: float, seconds: float) -> Tween:
	var tween: Tween = create_tween()
	tween.tween_property(_fade, "color:a", alpha, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return tween


func _build_overlay() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)

	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fade)

	_loading = Label.new()
	_loading.text = "Načítání…"
	_loading.add_theme_font_size_override("font_size", 22)
	_loading.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_loading.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_loading.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_loading.offset_right = -48.0
	_loading.offset_bottom = -40.0
	_loading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading.visible = false
	layer.add_child(_loading)

	_fps = Label.new()
	_fps.text = "– FPS"
	_fps.add_theme_font_size_override("font_size", 18)
	_fps.add_theme_color_override("font_color", Color(0.80, 1.0, 0.62))
	_fps.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_fps.add_theme_constant_override("outline_size", 5)
	_fps.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_fps.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps.offset_right = -18.0
	_fps.offset_top = 12.0
	_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fps.visible = false
	layer.add_child(_fps)
