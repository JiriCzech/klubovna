class_name ObjectiveHud
extends Control
## Subtle, game-like objective card in the top-right corner: shows the active task with a short
## 1-line hint, shifts accent when the evening turns urgent, and plays a light completion flash
## whenever a task finishes or advances.

const COL_BG_ACTIVE: Color = Color(0.06, 0.05, 0.045, 0.74)
const COL_URGENT: Color = Color(0.92, 0.38, 0.28)
const COL_BG_DONE: Color = Color(0.06, 0.10, 0.07, 0.80)
const COL_DONE: Color = Color(0.46, 0.84, 0.50)
const COL_DONE_TEXT: Color = Color(0.84, 0.94, 0.86)
const COL_DONE_EYEBROW: Color = Color(0.56, 0.90, 0.60)
const COL_OUTLINE: Color = Color(0.0, 0.0, 0.0, 0.78)

const OFFSET_RIGHT: float = -24.0
const OFFSET_TOP_DEFAULT: float = 22.0
const OFFSET_TOP_BELOW_FPS: float = 46.0
const CARD_MIN_WIDTH: float = 230.0
const ICON_SIZE: float = 18.0
const ENTER_SEC: float = 0.24
const DONE_IN_SEC: float = 0.16
const DONE_HOLD_SEC: float = 0.70
const DONE_OUT_SEC: float = 0.35

const HINTS: Dictionary[String, String] = {
	"Zatop v kamnech": "Dřevo a sirky jsou u kamen",
	"Přines Šlus na stůl": "Krabice leží v polici her",
	"Počkej na kamarády": "Každou chvíli dorazí — otevřou si sami",
	"Sedni si a sundej víko": "Posaď se ke stolu a rozdej karty",
	"Podívej se z okna": "Koukni předním oknem na dvůr",
	"Zamkni dveře": "Otoč zámkem u vchodových dveří",
	"Zabedni okno": "Prkna vpravo u skříně, kladivo v komodě",
	"Zabedni i to druhé": "Další prkna na boční okno",
	"Otevři dědovu bednu": "Odemkni zámek klíčem ze staré vázy",
	"Vezmi si pistoli": "Seber zbraň z otevřené bedny",
	"Odemkni a jdi ven": "Policista venku volá o pomoc",
	"Vyjdi ven": "Vyjdi před klubovnu za policistou",
	"Zachraň policistu": "Dojdi k postřelenému policistovi u auta",
	"Zabij policistu": "Zastřel ho dřív, než tě dostane!",
	"Zkus nastartovat": "U dveří řidiče stiskni [E]",
	"Otevři kapotu": "U přední kapoty auta stiskni [E]",
	"Nahoď auto pod kapotou": "Drž [E] u kapoty — vyčisti zombíky, chycení tě přeruší!",
	"Nastup do auta": "Motor běží! Běž ke dveřím řidiče [E]",
}

var _stack: VBoxContainer = null
var _active_card: PanelContainer = null
var _active_eyebrow: Label = null
var _active_marker: Control = null
var _title: Label = null
var _hint: Label = null
var _active_style: StyleBoxFlat = null

var _done_card: PanelContainer = null
var _done_marker: Control = null
var _done_label: Label = null

var _current_raw: String = ""
var _urgent: bool = false
var _accent: Color = UiKit.COL_ACCENT
var _enter_tween: Tween = null
var _done_tween: Tween = null
var _done_showing: bool = false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_right = OFFSET_RIGHT
	offset_top = OFFSET_TOP_DEFAULT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


func _ready() -> void:
	_update_top_offset()


## The active objective title label (kept directly readable by existing autotests).
func title_label() -> Label:
	return _title


## Updates the active task, visibility, urgency styling, and plays completion feedback on change.
func sync(raw_text: String, hud_hidden: bool, urgent: bool = false, allow_done: bool = true) -> void:
	_update_top_offset()
	if urgent != _urgent:
		_urgent = urgent
		_accent = COL_URGENT if _urgent else UiKit.COL_ACCENT
		_apply_accent()

	if raw_text != _current_raw:
		var previous: String = _current_raw
		_current_raw = raw_text
		if allow_done and not previous.is_empty():
			_play_done(previous)
		if not raw_text.is_empty() and not hud_hidden:
			_play_enter()

	var show_active: bool = not hud_hidden and not raw_text.is_empty()
	_title.text = "" if hud_hidden else raw_text
	_title.visible = show_active
	var hint_text: String = HINTS.get(raw_text, "")
	_hint.text = hint_text
	_hint.visible = show_active and not hint_text.is_empty()
	_active_card.visible = show_active
	if hud_hidden:
		_done_card.visible = false
	elif _done_showing:
		_done_card.visible = true


func _build() -> void:
	_stack = VBoxContainer.new()
	_stack.name = "Stack"
	_stack.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_stack.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_stack.alignment = BoxContainer.ALIGNMENT_BEGIN
	_stack.add_theme_constant_override("separation", 8)
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stack)

	_active_style = _card_style(COL_BG_ACTIVE, _accent, 14.0, 10.0)
	_active_card = PanelContainer.new()
	_active_card.name = "ActiveCard"
	_active_card.custom_minimum_size.x = CARD_MIN_WIDTH
	_active_card.size_flags_horizontal = Control.SIZE_SHRINK_END
	_active_card.add_theme_stylebox_override("panel", _active_style)
	_active_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_card.visible = false
	_stack.add_child(_active_card)

	var active_col: VBoxContainer = VBoxContainer.new()
	active_col.add_theme_constant_override("separation", 3)
	active_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_card.add_child(active_col)

	_active_eyebrow = _make_label("ÚKOL", 11, _accent)
	_active_eyebrow.add_theme_font_override("font", UiKit.title_font(2))
	_active_eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	active_col.add_child(_active_eyebrow)

	var main_row: HBoxContainer = HBoxContainer.new()
	main_row.add_theme_constant_override("separation", 10)
	main_row.alignment = BoxContainer.ALIGNMENT_END
	main_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	active_col.add_child(main_row)

	_active_marker = Control.new()
	_active_marker.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_active_marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_active_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_active_marker.draw.connect(_draw_active_marker)
	main_row.add_child(_active_marker)

	_title = _make_label("", 19, UiKit.COL_TEXT)
	_title.name = "Title"
	_title.visible = false
	main_row.add_child(_title)

	_hint = _make_label("", 13, UiKit.COL_TEXT_DIM)
	_hint.name = "Hint"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.visible = false
	active_col.add_child(_hint)

	_done_card = PanelContainer.new()
	_done_card.name = "DoneCard"
	_done_card.custom_minimum_size.x = CARD_MIN_WIDTH
	_done_card.size_flags_horizontal = Control.SIZE_SHRINK_END
	_done_card.add_theme_stylebox_override("panel", _card_style(COL_BG_DONE, COL_DONE, 14.0, 9.0))
	_done_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_done_card.visible = false
	_stack.add_child(_done_card)

	var done_col: VBoxContainer = VBoxContainer.new()
	done_col.add_theme_constant_override("separation", 2)
	done_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_done_card.add_child(done_col)

	var done_eyebrow: Label = _make_label("HOTOVO", 11, COL_DONE_EYEBROW)
	done_eyebrow.add_theme_font_override("font", UiKit.title_font(2))
	done_eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	done_col.add_child(done_eyebrow)

	var done_row: HBoxContainer = HBoxContainer.new()
	done_row.add_theme_constant_override("separation", 10)
	done_row.alignment = BoxContainer.ALIGNMENT_END
	done_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	done_col.add_child(done_row)

	_done_marker = Control.new()
	_done_marker.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_done_marker.pivot_offset = Vector2(ICON_SIZE * 0.5, ICON_SIZE * 0.5)
	_done_marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_done_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_done_marker.draw.connect(_draw_done_marker)
	done_row.add_child(_done_marker)

	_done_label = _make_label("", 17, COL_DONE_TEXT)
	_done_label.name = "DoneTitle"
	done_row.add_child(_done_label)


func _card_style(bg: Color, bar: Color, pad_x: float, pad_y: float) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(10)
	style.set_border_width_all(1)
	style.border_width_right = 3
	style.border_color = Color(bar.r, bar.g, bar.b, 0.58)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	style.shadow_size = 10
	return style


func _make_label(words: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = words
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", COL_OUTLINE)
	label.add_theme_constant_override("outline_size", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _apply_accent() -> void:
	_active_eyebrow.add_theme_color_override("font_color", _accent)
	_active_style.border_color = Color(_accent.r, _accent.g, _accent.b, 0.65)
	_active_marker.queue_redraw()


func _update_top_offset() -> void:
	offset_top = OFFSET_TOP_BELOW_FPS if GameSettings.show_fps() else OFFSET_TOP_DEFAULT


func _play_enter() -> void:
	if _enter_tween != null and _enter_tween.is_valid():
		_enter_tween.kill()
	if not is_inside_tree():
		_active_card.modulate.a = 1.0
		return
	_active_card.modulate.a = 0.0
	_enter_tween = create_tween()
	_enter_tween.tween_property(_active_card, "modulate:a", 1.0, ENTER_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _play_done(completed_text: String) -> void:
	if _done_tween != null and _done_tween.is_valid():
		_done_tween.kill()
	_done_label.text = completed_text
	_done_showing = true
	_done_card.visible = true
	if not is_inside_tree():
		_done_card.modulate.a = 1.0
		_done_marker.scale = Vector2.ONE
		return
	_done_card.modulate.a = 0.0
	_done_marker.scale = Vector2.ONE * 0.65
	_done_tween = create_tween()
	_done_tween.tween_property(_done_card, "modulate:a", 1.0, DONE_IN_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_done_tween.parallel().tween_property(_done_marker, "scale", Vector2.ONE * 1.15, DONE_IN_SEC * 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_done_tween.tween_property(_done_marker, "scale", Vector2.ONE, 0.10).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_done_tween.tween_interval(DONE_HOLD_SEC)
	_done_tween.tween_property(_done_card, "modulate:a", 0.0, DONE_OUT_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_done_tween.tween_callback(func() -> void:
		_done_showing = false
		_done_card.visible = false)


func _draw_active_marker() -> void:
	var box_style: StyleBoxFlat = StyleBoxFlat.new()
	box_style.draw_center = false
	box_style.border_color = _accent
	box_style.set_border_width_all(2)
	box_style.set_corner_radius_all(4)
	_active_marker.draw_style_box(box_style, Rect2(1.0, 1.0, ICON_SIZE - 2.0, ICON_SIZE - 2.0))
	_active_marker.draw_circle(Vector2(ICON_SIZE * 0.5, ICON_SIZE * 0.5), 2.5, _accent, true, -1.0, true)


func _draw_done_marker() -> void:
	var box_style: StyleBoxFlat = StyleBoxFlat.new()
	box_style.bg_color = COL_DONE
	box_style.set_corner_radius_all(4)
	_done_marker.draw_style_box(box_style, Rect2(1.0, 1.0, ICON_SIZE - 2.0, ICON_SIZE - 2.0))
	var tick: PackedVector2Array = PackedVector2Array([
		Vector2(4.5, 9.5),
		Vector2(7.8, 12.8),
		Vector2(13.6, 5.6),
	])
	_done_marker.draw_polyline(tick, Color(0.05, 0.11, 0.06), 2.4, true)
