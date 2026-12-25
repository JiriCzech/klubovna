class_name GameSettings
extends RefCounted
## The player's own settings besides the graphics preset: window, v-sync, fps counter, mouse.
## Local to this machine (`user://settings.json`, the file `QualitySettings` uses too), never world state.

const SETTINGS_PATH: String = QualitySettings.SETTINGS_PATH
const KEY_FULLSCREEN: String = "fullscreen"
const KEY_VSYNC: String = "vsync"
const KEY_SHOW_FPS: String = "show_fps"
const KEY_MOUSE: String = "mouse_sensitivity"
const KEY_SHAKE: String = "screen_shake"
const KEY_HIT_STOP: String = "hit_stop"
## The three volumes (0..1), one per audio bus of `GameAudio`.
const KEY_VOLUME_MASTER: String = "volume_master"
const KEY_VOLUME_MUSIC: String = "volume_music"
const KEY_VOLUME_SFX: String = "volume_sfx"
const MOUSE_MIN: float = 0.2
const MOUSE_MAX: float = 3.0
const WINDOWED_SIZE: Vector2i = Vector2i(1600, 900)

## False under tests: nothing is written to the player's settings file.
static var save_enabled: bool = true
static var _values: Dictionary = {}
static var _loaded: bool = false


## An exported game starts on the whole screen; a run from the editor stays in its window.
static func defaults() -> Dictionary:
	return {
		KEY_FULLSCREEN: not OS.has_feature("editor"),
		KEY_VSYNC: true,
		KEY_SHOW_FPS: false,
		KEY_MOUSE: 1.0,
		KEY_SHAKE: 1.0,
		KEY_HIT_STOP: 1.0,
		KEY_VOLUME_MASTER: 1.0,
		KEY_VOLUME_MUSIC: 1.0,
		KEY_VOLUME_SFX: 1.0,
	}


static func fullscreen() -> bool:
	return bool(_value(KEY_FULLSCREEN))


static func vsync() -> bool:
	return bool(_value(KEY_VSYNC))


static func show_fps() -> bool:
	return bool(_value(KEY_SHOW_FPS))


static func mouse_sensitivity() -> float:
	return clampf(float(_value(KEY_MOUSE)), MOUSE_MIN, MOUSE_MAX)


static func screen_shake() -> float:
	return clampf(float(_value(KEY_SHAKE)), 0.0, 1.0)


static func hit_stop() -> float:
	return clampf(float(_value(KEY_HIT_STOP)), 0.0, 1.0)


## One of the three volumes (`KEY_VOLUME_*`), 0..1.
static func volume(key: String) -> float:
	return clampf(float(_value(key)), 0.0, 1.0)


static func set_value(key: String, value: Variant) -> void:
	_ensure_loaded()
	if not _values.has(key) or _values[key] == value:
		return
	_values[key] = value
	_save()


## Puts the window into the chosen mode and sets v-sync. `first` is the call at start-up.
static func apply_window(window: Window, first: bool = false) -> void:
	var want_full: bool = fullscreen()
	var is_full: bool = window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
	if want_full and not is_full:
		window.mode = Window.MODE_FULLSCREEN
	elif not want_full and (is_full or (first and not OS.has_feature("editor"))):
		window.mode = Window.MODE_WINDOWED
		var screen: Rect2i = DisplayServer.screen_get_usable_rect(window.current_screen)
		var size: Vector2i = Vector2i(mini(WINDOWED_SIZE.x, screen.size.x - 80), mini(WINDOWED_SIZE.y, screen.size.y - 80))
		window.size = size
		window.position = screen.position + Vector2i(Vector2(screen.size - size) * 0.5)
	apply_vsync()


static func apply_vsync() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync() else DisplayServer.VSYNC_DISABLED)


static func _value(key: String) -> Variant:
	_ensure_loaded()
	return _values[key]


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_values = defaults()
	var stored: Dictionary = _read_file()
	for key: String in _values:
		# JSON knows one number type, so a stored 1 and a default 1.0 are the same kind.
		if stored.has(key) and typeof(stored[key]) == typeof(_values[key]):
			_values[key] = stored[key]


static func _read_file() -> Dictionary:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	return parsed if parsed is Dictionary else {}


static func _save() -> void:
	if not save_enabled:
		return
	# Merged into the file, so the graphics preset stored by `QualitySettings` stays.
	var settings: Dictionary = _read_file()
	for key: String in _values:
		settings[key] = _values[key]
	var file: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(settings, "\t"))
		file.close()
