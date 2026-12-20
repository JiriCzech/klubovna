class_name FinaleHud
extends Control
## What the finale draws over the view, and nothing more: the crosshair dot, the one line of what to do, the E prompt,
## the friends' words as subtitles, the fear over the edges of the view (`finale_overlay.gdshader`), the black end card
## and the Esc menu. No health, no rounds, no counters.

signal resume_pressed
signal again_pressed
signal restart_pressed
signal menu_pressed

const OVERLAY_SHADER: Shader = preload("res://shaders/finale_overlay.gdshader")
const PROMPT_BOTTOM: float = -150.0
const SUBTITLE_BOTTOM: float = -96.0
const OBJECTIVE_FADE_SECONDS: float = 1.2
const FLASH_DECAY: float = 2.6
const END_TITLE: String = "Konec večera"

var _crosshair: Panel = null
var _prompt: Label = null
var _subtitle: HBoxContainer = null
var _subtitle_left: float = 0.0
var _objective: Label = null
var _objective_left: float = -1.0
var _overlay: ColorRect = null
var _overlay_material: ShaderMaterial = null
var _flash: float = 0.0
var _grab: float = 0.0
var _fade: float = 0.0
var _end: Control = null
var _end_names: Label = null
var _end_first: Button = null
var _menu: Control = null
var _menu_first: Button = null


func _ready() -> void:
	# With offsets: `set_anchors_preset` alone keeps the rect a Control has when it is already in the tree (none).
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

	_crosshair = Panel.new()
	_crosshair.name = "Crosshair"
	var dot: StyleBoxFlat = StyleBoxFlat.new()
	dot.bg_color = Color(1.0, 1.0, 1.0, 0.7)
	dot.set_corner_radius_all(2)
	_crosshair.add_theme_stylebox_override("panel", dot)
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.size = Vector2(4.0, 4.0)
	_crosshair.position = -_crosshair.size * 0.5
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)

	_prompt = _label(20)
	_prompt.name = "Prompt"
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = PROMPT_BOTTOM
	_prompt.offset_top = PROMPT_BOTTOM
	add_child(_prompt)

	_subtitle = HBoxContainer.new()
	_subtitle.name = "Subtitle"
	_subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_subtitle.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_subtitle.offset_bottom = SUBTITLE_BOTTOM
	_subtitle.offset_top = SUBTITLE_BOTTOM
	_subtitle.add_theme_constant_override("separation", 10)
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.visible = false
	_subtitle.add_child(_label(22))
	_subtitle.add_child(_label(22))
	add_child(_subtitle)

	_objective = _label(18)
	_objective.name = "Objective"
	_objective.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_objective.offset_left = 28.0
	_objective.offset_top = 22.0
	_objective.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	_objective.visible = false
	add_child(_objective)

	_build_end()
	_build_menu()


func _process(delta: float) -> void:
	if _subtitle_left > 0.0:
		_subtitle_left -= delta
		if _subtitle_left <= 0.0:
			_subtitle.visible = false
	if _objective_left > 0.0:
		_objective_left -= delta
		_objective.modulate.a = clampf(_objective_left / OBJECTIVE_FADE_SECONDS, 0.0, 1.0)
		if _objective_left <= 0.0:
			_objective.visible = false
	if _flash > 0.0:
		_flash = maxf(_flash - FLASH_DECAY * delta, 0.0)
		_overlay_material.set_shader_parameter(&"flash", _flash)
		_sync_overlay()
	if _overlay != null and _overlay.visible:
		var view: Vector2 = size
		if view.y > 0.0:
			_overlay_material.set_shader_parameter(&"aspect", view.x / view.y)


func _sync_overlay() -> void:
	if _overlay != null:
		_overlay.visible = _grab > 0.001 or _flash > 0.001 or _fade > 0.001


func _label(font_size: int) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## A friend's (or the player's) words for `seconds`; `who` empty shows the words alone.
func say(who: String, color: Color, text: String, seconds: float = 3.5) -> void:
	var name_label: Label = _subtitle.get_child(0) as Label
	name_label.text = "%s:" % who if not who.is_empty() else ""
	name_label.visible = not who.is_empty()
	name_label.add_theme_color_override("font_color", color)
	(_subtitle.get_child(1) as Label).text = text
	_subtitle.visible = true
	_subtitle_left = seconds


func subtitle_text() -> String:
	if not _subtitle.visible:
		return ""
	return "%s %s" % [(_subtitle.get_child(0) as Label).text, (_subtitle.get_child(1) as Label).text]


## The one line of what to do (empty hides it). `linger` > 0 fades it out after so many seconds.
func set_objective(text: String, linger: float = 0.0) -> void:
	_objective.text = text
	_objective.visible = not text.is_empty()
	_objective.modulate.a = 1.0
	_objective_left = linger + OBJECTIVE_FADE_SECONDS if linger > 0.0 else -1.0


func objective_text() -> String:
	return _objective.text if _objective.visible else ""


func set_prompt(text: String) -> void:
	if _prompt.text != text:
		_prompt.text = text
	_prompt.visible = not text.is_empty()


func prompt_text() -> String:
	return _prompt.text if _prompt.visible else ""


func set_crosshair(shown: bool) -> void:
	_crosshair.visible = shown


## The red edge while held (0..1) and the heartbeat's pulse.
func set_fear(grab: float, pulse: float) -> void:
	_grab = clampf(grab, 0.0, 1.0)
	_overlay_material.set_shader_parameter(&"grab", _grab)
	_overlay_material.set_shader_parameter(&"pulse", clampf(pulse, 0.0, 1.0))
	_sync_overlay()


func bite_flash(strength: float = 1.0) -> void:
	_flash = maxf(_flash, strength)
	_overlay_material.set_shader_parameter(&"flash", _flash)
	_sync_overlay()


## Black over the view (0..1).
func set_fade(amount: float) -> void:
	_fade = clampf(amount, 0.0, 1.0)
	_overlay_material.set_shader_parameter(&"fade", _fade)
	_sync_overlay()


func _build_end() -> void:
	_end = Control.new()
	_end.name = "EndCard"
	_end.theme = UiKit.theme()
	_end.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end.visible = false
	add_child(_end)
	var black: ColorRect = ColorRect.new()
	black.color = Color(0.0, 0.0, 0.0, 1.0)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end.add_child(black)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_end.add_child(center)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(column)
	var title: Label = Label.new()
	title.text = END_TITLE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", UiKit.title_font(6))
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.86, 0.82, 0.78))
	column.add_child(title)
	_end_names = Label.new()
	_end_names.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_names.add_theme_font_size_override("font_size", 20)
	_end_names.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	column.add_child(_end_names)
	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 36.0
	column.add_child(gap)
	_end_first = UiKit.button("Znovu ven", func() -> void: again_pressed.emit(), true)
	_end_first.custom_minimum_size.x = 320.0
	column.add_child(_end_first)
	column.add_child(UiKit.button("Od začátku", func() -> void: restart_pressed.emit()))
	column.add_child(UiKit.button("Do menu", func() -> void: menu_pressed.emit()))


## The black card with the names of the party.
func show_end(names: PackedStringArray) -> void:
	_end_names.text = "  ·  ".join(names)
	_end.visible = true
	_end.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(_end, "modulate:a", 1.0, 1.6)
	_end_first.grab_focus.call_deferred()


func hide_end() -> void:
	_end.visible = false


func is_end_shown() -> bool:
	return _end.visible


func _build_menu() -> void:
	_menu = Control.new()
	_menu.name = "Menu"
	_menu.theme = UiKit.theme()
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	add_child(_menu)
	_menu.add_child(UiKit.blur_backdrop(0.5))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style())
	center.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size.x = 380.0
	panel.add_child(column)
	var title: Label = Label.new()
	title.text = END_TITLE
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)
	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 6.0
	column.add_child(gap)
	_menu_first = UiKit.button("Pokračovat", func() -> void: resume_pressed.emit(), true)
	column.add_child(_menu_first)
	column.add_child(UiKit.button("Znovu ven", func() -> void: again_pressed.emit()))
	column.add_child(UiKit.button("Od začátku", func() -> void: restart_pressed.emit()))
	column.add_child(UiKit.button("Do menu", func() -> void: menu_pressed.emit()))


func set_menu_open(open: bool) -> void:
	_menu.visible = open
	if open:
		_menu_first.grab_focus.call_deferred()


func is_menu_open() -> bool:
	return _menu.visible
