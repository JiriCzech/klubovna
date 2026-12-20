class_name NightFightHud
extends Control
## Compact arcade HUD for the shooting range and evening fight (`plan_finale_arkada`, F2–F5):
## wave/kill count, best score, kill-streak badge, evening objective, wave banner, end card,
## and an inlined fear/flash/fade shader overlay (`finale_overlay.gdshader`).

signal restart_requested
signal menu_requested

const OVERLAY_SHADER: Shader = preload("res://shaders/finale_overlay.gdshader")
const STREAK_COLOR: Color = Color(1.0, 0.79, 0.36)
const FLASH_DECAY: float = 2.6

var _overlay: ColorRect = null
var _overlay_material: ShaderMaterial = null
var _flash: float = 0.0
var _grab: float = 0.0
var _fade: float = 0.0

var _stats_box: VBoxContainer = null
var _line_objective: Label = null
var _line_main: Label = null
var _line_best: Label = null
var _line_streak: Label = null
var _wave_banner: Label = null
var _wave_banner_left: float = 0.0
var _end_overlay: Control = null
var _end_title: Label = null
var _end_names: Label = null
var _end_record: Label = null
var _end_stats: Label = null
var _end_restart: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_overlay = ColorRect.new()
	_overlay.name = "Fear"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_material = ShaderMaterial.new()
	_overlay_material.shader = OVERLAY_SHADER
	_overlay.material = _overlay_material
	_overlay.visible = false
	add_child(_overlay)

	_stats_box = VBoxContainer.new()
	_stats_box.name = "StatsBox"
	_stats_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_stats_box.offset_left = 28.0
	_stats_box.offset_top = 22.0
	_stats_box.add_theme_constant_override("separation", 2)
	_stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_box.visible = false
	add_child(_stats_box)

	_line_objective = _label(20, UiKit.COL_TEXT_DIM)
	_line_objective.visible = false
	_stats_box.add_child(_line_objective)
	_line_main = _label(22, Color(0.95, 0.94, 0.90))
	_stats_box.add_child(_line_main)
	_line_best = _label(16, Color(0.76, 0.74, 0.70, 0.85))
	_stats_box.add_child(_line_best)
	_line_streak = _label(24, STREAK_COLOR)
	_line_streak.visible = false
	_stats_box.add_child(_line_streak)

	_wave_banner = _label(38, Color(0.96, 0.91, 0.82))
	_wave_banner.name = "WaveBanner"
	_wave_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_wave_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_wave_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_banner.offset_top = 74.0
	_wave_banner.visible = false
	add_child(_wave_banner)

	_build_end_card()


func _process(delta: float) -> void:
	if _wave_banner_left > 0.0:
		_wave_banner_left -= delta
		var alpha: float = clampf(_wave_banner_left / 0.7, 0.0, 1.0)
		_wave_banner.modulate.a = alpha
		if _wave_banner_left <= 0.0:
			_wave_banner.visible = false
	if _flash > 0.0:
		_flash = maxf(_flash - FLASH_DECAY * delta, 0.0)
		_overlay_material.set_shader_parameter(&"flash", _flash)
		_sync_overlay()
	if _overlay != null and _overlay.visible and size.y > 0.0:
		_overlay_material.set_shader_parameter(&"aspect", size.x / size.y)


func _sync_overlay() -> void:
	if _overlay != null:
		_overlay.visible = _grab > 0.001 or _flash > 0.001 or _fade > 0.001


func _label(font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func set_active(active: bool) -> void:
	if _stats_box != null:
		_stats_box.visible = active
	if not active:
		_wave_banner_left = 0.0
		if _wave_banner != null:
			_wave_banner.visible = false
		if _line_objective != null:
			_line_objective.visible = false
		set_fear(0.0, 0.0)
		set_fade(0.0)


func set_evening_objective(text: String) -> void:
	if _line_objective == null:
		return
	_line_objective.text = text
	_line_objective.visible = not text.is_empty()


func evening_objective_text() -> String:
	return _line_objective.text if _line_objective != null and _line_objective.visible else ""


func update_stats(wave_number: int, kills: int, streak: int, streak_left: float,
		best_kills: int, grab_enabled: bool, wave_mode: bool) -> void:
	if _line_main == null:
		return
	var prefix: String = ("Vlna %d · " % wave_number) if wave_mode else ""
	var suffix: String = "" if grab_enabled else " · Bez chycení"
	_line_main.text = "%sZabití: %d%s" % [prefix, kills, suffix]
	_line_best.visible = best_kills > 0 and wave_mode
	if _line_best.visible:
		_line_best.text = "Rekord: %d" % best_kills
	_line_streak.visible = streak >= 2 and streak_left > 0.0
	if _line_streak.visible:
		_line_streak.text = "Série ×%d" % streak
		_line_streak.modulate.a = clampf(streak_left, 0.0, 1.0)


func show_wave_banner(wave_number: int) -> void:
	if _wave_banner == null:
		return
	_wave_banner.text = "Vlna %d" % wave_number
	_wave_banner.modulate.a = 1.0
	_wave_banner.visible = true
	_wave_banner_left = 2.0


func set_fear(grab: float, pulse: float) -> void:
	_grab = clampf(grab, 0.0, 1.0)
	if _overlay_material != null:
		_overlay_material.set_shader_parameter(&"grab", _grab)
		_overlay_material.set_shader_parameter(&"pulse", clampf(pulse, 0.0, 1.0))
	_sync_overlay()


func bite_flash(strength: float = 1.0) -> void:
	_flash = maxf(_flash, strength)
	if _overlay_material != null:
		_overlay_material.set_shader_parameter(&"flash", _flash)
	_sync_overlay()


func set_fade(amount: float) -> void:
	_fade = clampf(amount, 0.0, 1.0)
	if _overlay_material != null:
		_overlay_material.set_shader_parameter(&"fade", _fade)
	_sync_overlay()


func show_range_end(stats: Dictionary, is_new_record: bool) -> void:
	if _end_overlay == null:
		return
	_stats_box.visible = false
	_wave_banner.visible = false
	_end_title.text = "Konec střelnice"
	_end_names.visible = false
	_end_record.visible = is_new_record
	_end_restart.text = "Hrát znovu"
	var secs: int = maxi(int(round(float(stats.get("time", 0.0)))), 0)
	@warning_ignore("integer_division")
	var mins: int = secs / 60
	var rem_s: int = secs % 60
	_end_stats.text = "Zabití: %d    Do hlavy: %d\nNejdelší série: ×%d    Vlna: %d\nČas: %d:%02d    Rekord: %d" % [
		int(stats.get("kills", 0)),
		int(stats.get("head_kills", 0)),
		int(stats.get("best_streak", 0)),
		int(stats.get("wave", 1)),
		mins, rem_s,
		int(stats.get("best_kills", 0)),
	]
	_show_end_overlay(0.8)


func show_evening_end(stats: Dictionary, party_names: PackedStringArray) -> void:
	if _end_overlay == null:
		return
	_stats_box.visible = false
	_wave_banner.visible = false
	_end_title.text = "Konec večera"
	_end_names.text = "  ·  ".join(party_names)
	_end_names.visible = not party_names.is_empty()
	_end_record.visible = false
	_end_restart.text = "Znovu ven"
	var secs: int = maxi(int(round(float(stats.get("time", 0.0)))), 0)
	@warning_ignore("integer_division")
	var mins: int = secs / 60
	var rem_s: int = secs % 60
	_end_stats.text = "Zabití: %d    Do hlavy: %d\nNejdelší série: ×%d    Čas: %d:%02d" % [
		int(stats.get("kills", 0)),
		int(stats.get("head_kills", 0)),
		int(stats.get("best_streak", 0)),
		mins, rem_s,
	]
	_show_end_overlay(1.4)


func _show_end_overlay(fade_sec: float) -> void:
	_end_overlay.visible = true
	_end_overlay.modulate.a = 0.0
	create_tween().tween_property(_end_overlay, "modulate:a", 1.0, fade_sec)
	_end_restart.grab_focus.call_deferred()


func hide_end_card() -> void:
	if _end_overlay != null:
		_end_overlay.visible = false


func is_end_shown() -> bool:
	return _end_overlay != null and _end_overlay.visible


func end_title_text() -> String:
	return _end_title.text if _end_title != null and is_end_shown() else ""


func main_text() -> String:
	return _line_main.text if _line_main != null and _line_main.visible else ""


func streak_text() -> String:
	return _line_streak.text if _line_streak != null and _line_streak.visible else ""


func _build_end_card() -> void:
	_end_overlay = Control.new()
	_end_overlay.name = "RangeEndCard"
	_end_overlay.theme = UiKit.theme()
	_end_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.visible = false
	add_child(_end_overlay)

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.03, 0.02, 0.02, 0.90)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(center)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(column)

	_end_title = Label.new()
	_end_title.text = "Konec střelnice"
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_title.add_theme_font_override("font", UiKit.title_font(6))
	_end_title.add_theme_font_size_override("font_size", 58)
	_end_title.add_theme_color_override("font_color", Color(0.92, 0.87, 0.82))
	column.add_child(_end_title)

	_end_names = Label.new()
	_end_names.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_names.add_theme_font_size_override("font_size", 20)
	_end_names.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	_end_names.visible = false
	column.add_child(_end_names)

	_end_record = Label.new()
	_end_record.text = "Nový rekord!"
	_end_record.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_record.add_theme_font_size_override("font_size", 24)
	_end_record.add_theme_color_override("font_color", STREAK_COLOR)
	_end_record.visible = false
	column.add_child(_end_record)

	_end_stats = Label.new()
	_end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_stats.add_theme_font_size_override("font_size", 22)
	_end_stats.add_theme_color_override("font_color", Color(0.86, 0.84, 0.80))
	column.add_child(_end_stats)

	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 22.0
	column.add_child(gap)

	_end_restart = UiKit.button("Hrát znovu", func() -> void: restart_requested.emit(), true)
	_end_restart.custom_minimum_size.x = 320.0
	column.add_child(_end_restart)
	column.add_child(UiKit.button("Hlavní nabídka", func() -> void: menu_requested.emit()))
