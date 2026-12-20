class_name NightFightHud
extends Control
## Compact arcade HUD for the shooting range and evening fight (`plan_finale_arkada`, F2–F3):
## wave/kill count, best score, kill-streak badge, wave banner, end card, and an embedded `FinaleHud`
## carrying the fear edge, bite flash, and death fade. No floating damage numbers or health bars.

signal restart_requested
signal menu_requested

const STREAK_COLOR: Color = Color(1.0, 0.79, 0.36)

var finale_hud: FinaleHud = null

var _stats_box: VBoxContainer = null
var _line_main: Label = null
var _line_best: Label = null
var _line_streak: Label = null
var _wave_banner: Label = null
var _wave_banner_left: float = 0.0
var _end_overlay: Control = null
var _end_record: Label = null
var _end_stats: Label = null
var _end_restart: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	finale_hud = FinaleHud.new()
	finale_hud.name = "FearHud"
	add_child(finale_hud)
	finale_hud.set_crosshair(false)

	_stats_box = VBoxContainer.new()
	_stats_box.name = "StatsBox"
	_stats_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_stats_box.offset_left = 28.0
	_stats_box.offset_top = 22.0
	_stats_box.add_theme_constant_override("separation", 2)
	_stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_box.visible = false
	add_child(_stats_box)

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
		set_fear(0.0, 0.0)
		set_fade(0.0)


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
	if finale_hud != null:
		finale_hud.set_fear(grab, pulse)


func bite_flash(strength: float = 1.0) -> void:
	if finale_hud != null:
		finale_hud.bite_flash(strength)


func set_fade(amount: float) -> void:
	if finale_hud != null:
		finale_hud.set_fade(amount)


func show_range_end(stats: Dictionary, is_new_record: bool) -> void:
	if _end_overlay == null:
		return
	_stats_box.visible = false
	_wave_banner.visible = false
	_end_record.visible = is_new_record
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
	_end_overlay.visible = true
	_end_overlay.modulate.a = 0.0
	create_tween().tween_property(_end_overlay, "modulate:a", 1.0, 0.8)
	_end_restart.grab_focus.call_deferred()


func hide_end_card() -> void:
	if _end_overlay != null:
		_end_overlay.visible = false


func is_end_shown() -> bool:
	return _end_overlay != null and _end_overlay.visible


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
	bg.color = Color(0.03, 0.02, 0.02, 0.88)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end_overlay.add_child(center)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(column)

	var title: Label = Label.new()
	title.text = "Konec střelnice"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UiKit.title_font(6))
	title.add_theme_font_size_override("font_size", 58)
	title.add_theme_color_override("font_color", Color(0.92, 0.87, 0.82))
	column.add_child(title)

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
