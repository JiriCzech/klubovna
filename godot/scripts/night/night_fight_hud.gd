class_name NightFightHud
extends Control
## Compact arcade HUD for the shooting range and evening fight (`plan_finale_arkada`, F2–F5):
## wave/kill count, best score, kill-streak badge, evening objective, wave banner, end card,
## and an inlined fear/flash/fade shader overlay (`finale_overlay.gdshader`).

signal restart_requested
signal menu_requested

const OVERLAY_SHADER: Shader = preload("res://shaders/finale_overlay.gdshader")
const STREAK_COLOR: Color = Color(1.0, 0.79, 0.36)
const STREAK_HOT_COLOR: Color = Color(1.0, 0.50, 0.22)
const STREAK_BRUTAL_COLOR: Color = Color(1.0, 0.26, 0.22)
const FLASH_DECAY: float = 2.6
const CALLOUT_SECONDS: float = 0.95
const STRUGGLE_BAR_WIDTH: float = 280.0
const STRUGGLE_BAR_HEIGHT: float = 14.0
const REPAIR_BAR_WIDTH: float = 310.0
const REPAIR_BAR_HEIGHT: float = 16.0
const END_WIN_COLOR: Color = Color(0.98, 0.90, 0.66)
const END_LOSS_COLOR: Color = Color(0.92, 0.87, 0.82)

var _overlay: ColorRect = null
var _overlay_material: ShaderMaterial = null
var _flash: float = 0.0
var _grab: float = 0.0
var _wounds: float = 0.0
var _fade: float = 0.0

var _stats_box: VBoxContainer = null
var _line_objective: Label = null
var _evening_objective: String = ""
var _line_main: Label = null
var _line_best: Label = null
var _line_streak: Label = null
var _last_streak_shown: int = 0
var _streak_tween: Tween = null
var _callout: Label = null
var _callout_left: float = 0.0
var _callout_tween: Tween = null
var _struggle_box: VBoxContainer = null
var _struggle_title: Label = null
var _struggle_keys: Label = null
var _struggle_fill: ColorRect = null
var _struggle_fill_bg: Panel = null
var _struggle_pop: float = 0.0
var _struggle_visible: bool = false
var _repair_box: VBoxContainer = null
var _repair_title: Label = null
var _repair_hint: Label = null
var _repair_fill: ColorRect = null
var _repair_visible: bool = false
var _wave_banner: Label = null
var _wave_banner_left: float = 0.0
var _end_overlay: Control = null
var _end_title: Label = null
var _end_names: Label = null
var _end_record: Label = null
var _end_stats: Label = null
var _end_restart: Button = null
var _end_menu: Button = null
var _spectate: Label = null
## A network game: nobody can start it again for everybody, the end card leads only to the menu.
var menu_only: bool = false
## In a network game: who can start another round ("" = the local player can).
var again_by: String = ""
var networked: bool = false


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

	_callout = _label(26, STREAK_COLOR)
	_callout.name = "CombatCallout"
	_callout.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_callout.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_callout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout.offset_top = 68.0
	_callout.visible = false
	add_child(_callout)

	_spectate = _label(20, Color(0.86, 0.84, 0.80))
	_spectate.name = "Spectate"
	_spectate.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_spectate.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_spectate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_spectate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spectate.offset_bottom = -48.0
	_spectate.visible = false
	add_child(_spectate)

	_build_struggle_ui()
	_build_repair_ui()
	_build_end_card()


func _process(delta: float) -> void:
	if _wave_banner_left > 0.0:
		_wave_banner_left -= delta
		var alpha: float = clampf(_wave_banner_left / 0.7, 0.0, 1.0)
		_wave_banner.modulate.a = alpha
		if _wave_banner_left <= 0.0:
			_wave_banner.visible = false
	if _callout_left > 0.0:
		_callout_left -= delta
		_callout.modulate.a = clampf(_callout_left / 0.35, 0.0, 1.0)
		if _callout_left <= 0.0:
			_callout.visible = false
	if _struggle_pop > 0.0:
		_struggle_pop = maxf(_struggle_pop - delta * 6.5, 0.0)
		if _struggle_box != null and _struggle_box.visible:
			var sc: float = 1.0 + _struggle_pop * 0.14
			_struggle_box.scale = Vector2(sc, sc)
	if _flash > 0.0:
		_flash = maxf(_flash - FLASH_DECAY * delta, 0.0)
		_overlay_material.set_shader_parameter(&"flash", _flash)
		_sync_overlay()
	if _overlay != null and _overlay.visible and size.y > 0.0:
		_overlay_material.set_shader_parameter(&"aspect", size.x / size.y)


func _sync_overlay() -> void:
	if _overlay != null:
		_overlay.visible = _grab > 0.001 or _flash > 0.001 or _wounds > 0.001 or _fade > 0.001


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
		_last_streak_shown = 0
		_callout_left = 0.0
		if _callout != null:
			_callout.visible = false
		set_struggle(false, 0.0, 0.0)
		set_hood_repair(false, 0.0)
		set_wounds(0.0)
		set_fear(0.0, 0.0)
		set_fade(0.0)


## Whose eyes a dead player watches through ("" = nobody's).
func set_spectated(player_name: String) -> void:
	if _spectate != null:
		_spectate.text = "Díváš se očima: %s" % player_name
		_spectate.visible = not player_name.is_empty()


func set_evening_objective(text: String) -> void:
	_evening_objective = text
	if _line_objective != null:
		_line_objective.text = text
		# Evening objectives now render in the top-right ObjectiveHud card.
		_line_objective.visible = false


func evening_objective_text() -> String:
	return _evening_objective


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
		var col: Color = STREAK_BRUTAL_COLOR if streak >= 6 else (STREAK_HOT_COLOR if streak >= 4 else STREAK_COLOR)
		_line_streak.add_theme_color_override("font_color", col)
		_line_streak.modulate.a = clampf(streak_left, 0.0, 1.0)
		if streak > _last_streak_shown:
			_last_streak_shown = streak
			_pop_streak()
	else:
		_last_streak_shown = 0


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


func set_wounds(amount: float) -> void:
	_wounds = clampf(amount, 0.0, 1.0)
	if _overlay_material != null:
		_overlay_material.set_shader_parameter(&"wounds", _wounds)
	_sync_overlay()


## Shows or updates the interactive grab struggle bar (0..1 fill, `danger` 0..1 grab progress).
func set_struggle(active: bool, meter: float, danger: float = 0.0) -> void:
	_struggle_visible = active
	if _struggle_box == null:
		return
	_struggle_box.visible = active
	if not active:
		_struggle_pop = 0.0
		_struggle_box.scale = Vector2.ONE
		return
	var fill: float = clampf(meter, 0.0, 1.0)
	if _struggle_fill != null:
		_struggle_fill.size.x = STRUGGLE_BAR_WIDTH * fill
		_struggle_fill.color = Color(0.95, 0.28, 0.18).lerp(Color(1.0, 0.88, 0.42), fill)
	if _struggle_title != null:
		var pulse: float = 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.018)
		_struggle_title.modulate = Color(1.0, lerpf(0.92, 0.45, danger), lerpf(0.86, 0.35, danger), pulse)


func pulse_struggle() -> void:
	_struggle_pop = 1.0


func is_struggle_shown() -> bool:
	return _struggle_visible


## Shows or updates the patrol-car hood engine jump-start progress bar (`progress`: 0..1). `mine`: this player does the
## work, not another one.
func set_hood_repair(active: bool, progress: float, working: bool = true, mine: bool = true) -> void:
	_repair_visible = active
	if _repair_box == null:
		return
	_repair_box.visible = active
	if not active:
		return
	var fill: float = clampf(progress, 0.0, 1.0)
	if _repair_fill != null:
		_repair_fill.size.x = (REPAIR_BAR_WIDTH - 4.0) * fill
		_repair_fill.color = Color(0.95, 0.68, 0.24).lerp(Color(0.46, 0.88, 0.44), fill)
	if _repair_title != null:
		var pct: int = clampi(int(round(fill * 100.0)), 0, 100)
		_repair_title.text = ("Startuji motor… %d %%" % pct) if working else ("Kapota otevřená (%d %%)" % pct)
	if _repair_hint != null:
		_repair_hint.text = "Drž [E] — pozor na zombíky!" if working else "Drž [E] u kapoty pro nastartování"
		if working and not mine:
			_repair_hint.text = "Hlídej okolí!"


func is_hood_repair_shown() -> bool:
	return _repair_visible


## Shows a short visceral callout below center crosshair (`HLAVA!`, `VYTRŽENÍ!`, `MASAKR ×5!`, etc.).
func show_callout(text: String, color: Color = STREAK_COLOR) -> void:
	if _callout == null or text.is_empty():
		return
	_callout.text = text
	_callout.add_theme_color_override("font_color", color)
	_callout.visible = true
	_callout.modulate.a = 1.0
	_callout.pivot_offset = _callout.size * 0.5
	_callout.scale = Vector2(1.26, 1.26)
	_callout_left = CALLOUT_SECONDS
	if _callout_tween != null and _callout_tween.is_valid():
		_callout_tween.kill()
	_callout_tween = create_tween()
	_callout_tween.set_ignore_time_scale(true)
	_callout_tween.tween_property(_callout, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _pop_streak() -> void:
	if _line_streak == null:
		return
	_line_streak.pivot_offset = _line_streak.size * 0.5
	_line_streak.scale = Vector2(1.28, 1.28)
	if _streak_tween != null and _streak_tween.is_valid():
		_streak_tween.kill()
	_streak_tween = create_tween()
	_streak_tween.set_ignore_time_scale(true)
	_streak_tween.tween_property(_line_streak, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _build_struggle_ui() -> void:
	_struggle_box = VBoxContainer.new()
	_struggle_box.name = "StruggleBox"
	_struggle_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_struggle_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_struggle_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_struggle_box.offset_bottom = -118.0
	_struggle_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_struggle_box.add_theme_constant_override("separation", 6)
	_struggle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_struggle_box.pivot_offset = Vector2(STRUGGLE_BAR_WIDTH * 0.5, 36.0)
	_struggle_box.visible = false
	add_child(_struggle_box)

	_struggle_title = _label(28, Color(1.0, 0.90, 0.84))
	_struggle_title.text = "VYTRHNI SE!"
	_struggle_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_struggle_box.add_child(_struggle_title)

	_struggle_fill_bg = Panel.new()
	_struggle_fill_bg.custom_minimum_size = Vector2(STRUGGLE_BAR_WIDTH, STRUGGLE_BAR_HEIGHT)
	_struggle_fill_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.02, 0.02, 0.86)
	bg_style.border_color = Color(0.88, 0.26, 0.22, 0.88)
	bg_style.set_border_width_all(2)
	bg_style.set_corner_radius_all(4)
	_struggle_fill_bg.add_theme_stylebox_override("panel", bg_style)
	_struggle_box.add_child(_struggle_fill_bg)

	_struggle_fill = ColorRect.new()
	_struggle_fill.position = Vector2(2.0, 2.0)
	_struggle_fill.size = Vector2(0.0, STRUGGLE_BAR_HEIGHT - 4.0)
	_struggle_fill.color = Color(0.95, 0.30, 0.20)
	_struggle_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_struggle_fill_bg.add_child(_struggle_fill)

	_struggle_keys = _label(16, Color(0.96, 0.88, 0.78, 0.92))
	_struggle_keys.text = "[LTM]  /  [E]  /  [MEZERNÍK]"
	_struggle_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_struggle_box.add_child(_struggle_keys)


func _build_repair_ui() -> void:
	_repair_box = VBoxContainer.new()
	_repair_box.name = "RepairBox"
	_repair_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_repair_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_repair_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_repair_box.offset_bottom = -262.0          # above the subtitles
	_repair_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_repair_box.add_theme_constant_override("separation", 6)
	_repair_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_repair_box.visible = false
	add_child(_repair_box)

	_repair_title = _label(22, Color(0.98, 0.92, 0.78))
	_repair_title.text = "Startuji motor… 0 %"
	_repair_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_repair_box.add_child(_repair_title)

	var bg_panel: Panel = Panel.new()
	bg_panel.custom_minimum_size = Vector2(REPAIR_BAR_WIDTH, REPAIR_BAR_HEIGHT)
	bg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(0.05, 0.05, 0.06, 0.86)
	bg_style.border_color = Color(0.95, 0.74, 0.34, 0.88)
	bg_style.set_border_width_all(2)
	bg_style.set_corner_radius_all(5)
	bg_panel.add_theme_stylebox_override("panel", bg_style)
	_repair_box.add_child(bg_panel)

	_repair_fill = ColorRect.new()
	_repair_fill.position = Vector2(2.0, 2.0)
	_repair_fill.size = Vector2(0.0, REPAIR_BAR_HEIGHT - 4.0)
	_repair_fill.color = Color(0.95, 0.68, 0.24)
	_repair_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_panel.add_child(_repair_fill)

	_repair_hint = _label(15, Color(0.86, 0.84, 0.78, 0.92))
	_repair_hint.text = "Drž [E] — pozor na zombíky!"
	_repair_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_repair_box.add_child(_repair_hint)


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
	set_hood_repair(false, 0.0)
	_end_title.text = "Konec střelnice"
	_end_title.add_theme_color_override("font_color", END_LOSS_COLOR)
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
	set_hood_repair(false, 0.0)
	_end_title.text = "Konec večera"
	_end_title.add_theme_color_override("font_color", END_LOSS_COLOR)
	_end_names.text = "  ·  ".join(party_names)
	_end_names.visible = not party_names.is_empty()
	_end_record.visible = false
	_end_restart.text = "Znovu ven"
	set_spectated("")
	var secs: int = maxi(int(round(float(stats.get("time", 0.0)))), 0)
	@warning_ignore("integer_division")
	var mins: int = secs / 60
	var rem_s: int = secs % 60
	_end_stats.text = "Zabití: %s    Do hlavy: %d\nNejdelší série: ×%d    Čas: %d:%02d" % [
		_kills_text(stats),
		int(stats.get("head_kills", 0)),
		int(stats.get("best_streak", 0)),
		mins, rem_s,
	]
	_show_end_overlay(1.4)


func show_evening_escape(stats: Dictionary, surviving_names: PackedStringArray, dead_names: PackedStringArray = PackedStringArray()) -> void:
	if _end_overlay == null:
		return
	_stats_box.visible = false
	_wave_banner.visible = false
	set_struggle(false, 0.0, 0.0)
	set_hood_repair(false, 0.0)
	_end_title.text = "Unikli jste!"
	_end_title.add_theme_color_override("font_color", END_WIN_COLOR)
	_end_names.text = ("Přežili: " + "  ·  ".join(surviving_names)) if not surviving_names.is_empty() else ""
	if not dead_names.is_empty():
		_end_names.text += "\nNepřežili: " + "  ·  ".join(dead_names)
	_end_names.visible = not surviving_names.is_empty()
	set_spectated("")
	_end_record.visible = false
	_end_restart.text = "Znovu ven"
	var secs: int = maxi(int(round(float(stats.get("time", 0.0)))), 0)
	@warning_ignore("integer_division")
	var mins: int = secs / 60
	var rem_s: int = secs % 60
	_end_stats.text = "Zabití: %s    Do hlavy: %d\nNejdelší série: ×%d    Čas: %d:%02d" % [
		_kills_text(stats),
		int(stats.get("head_kills", 0)),
		int(stats.get("best_streak", 0)),
		mins, rem_s,
	]
	_show_end_overlay(1.2)


## The player's own count, in a network game with the whole party's behind it.
func _kills_text(stats: Dictionary) -> String:
	var own: int = int(stats.get("kills", 0))
	return "%d (celkem %d)" % [own, int(stats["team_kills"])] if stats.has("team_kills") else str(own)


func _show_end_overlay(fade_sec: float) -> void:
	_end_overlay.visible = true
	_end_overlay.modulate.a = 0.0
	create_tween().tween_property(_end_overlay, "modulate:a", 1.0, fade_sec)
	_end_restart.visible = not menu_only or not again_by.is_empty()
	_end_restart.disabled = menu_only
	if not again_by.is_empty():
		_end_restart.text = "Další kolo spustí %s" % again_by
	elif networked:
		_end_restart.text = "Znovu od setmění"
	(_end_menu if menu_only else _end_restart).grab_focus.call_deferred()


func hide_end_card() -> void:
	if _end_overlay != null:
		_end_overlay.visible = false


func is_end_shown() -> bool:
	return _end_overlay != null and _end_overlay.visible


func end_title_text() -> String:
	return _end_title.text if _end_title != null and is_end_shown() else ""


func end_names_text() -> String:
	return _end_names.text if _end_names != null and is_end_shown() else ""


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
	_end_menu = UiKit.button("Hlavní nabídka", func() -> void: menu_requested.emit())
	column.add_child(_end_menu)
