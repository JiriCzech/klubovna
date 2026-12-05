class_name PhoneUi
extends RefCounted
## The look of the phone's screen: sizes, colours and small builders shared by the phone system and
## its apps. The screen is a 432 × 900 px SubViewport (see `PhoneDevice`).

const SCREEN: Vector2 = Vector2(432.0, 900.0)
const STATUS_H: float = 34.0        # the status bar at the top
const NAV_H: float = 30.0           # the home bar at the bottom
const HEADER_H: float = 60.0        # an app's title bar

const COL_TEXT: Color = Color(0.13, 0.14, 0.16)
const COL_TEXT_DIM: Color = Color(0.45, 0.47, 0.51)
const COL_TEXT_LIGHT: Color = Color(0.97, 0.97, 0.98)
const COL_PAGE: Color = Color(0.96, 0.95, 0.93)
const COL_LINE: Color = Color(0.86, 0.85, 0.82)
const COL_ACCENT: Color = Color(0.13, 0.55, 0.47)
const COL_BUBBLE_MINE: Color = Color(0.16, 0.56, 0.48)
const COL_BUBBLE_THEIRS: Color = Color(1.0, 1.0, 1.0)
## Avatar colours, picked by the role.
const AVATAR_COLORS: Array[Color] = [Color(0.85, 0.42, 0.25), Color(0.30, 0.48, 0.80), Color(0.62, 0.38, 0.72),
		Color(0.25, 0.62, 0.42), Color(0.80, 0.62, 0.20)]


static func box(color: Color, radius: float, pad_x: float = 0.0, pad_y: float = 0.0, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	if border.a > 0.0:
		style.border_color = border
		style.set_border_width_all(2)
	style.anti_aliasing = true
	return style


static func label(words: String, font_size: int, color: Color = COL_TEXT, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var made: Label = Label.new()
	made.text = words
	made.add_theme_font_size_override("font_size", font_size)
	made.add_theme_color_override("font_color", color)
	made.horizontal_alignment = align
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## A button drawn as a filled rounded box; `pressed` gets no arguments.
static func button(words: String, font_size: int, fg: Color, bg: Color, radius: float, pressed: Callable) -> Button:
	var made: Button = Button.new()
	made.text = words
	made.focus_mode = Control.FOCUS_NONE
	made.add_theme_font_size_override("font_size", font_size)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		made.add_theme_color_override(state, fg)
	made.add_theme_stylebox_override("normal", box(bg, radius, 14.0, 8.0))
	made.add_theme_stylebox_override("hover", box(bg.lightened(0.08), radius, 14.0, 8.0))
	made.add_theme_stylebox_override("pressed", box(bg.darkened(0.12), radius, 14.0, 8.0))
	made.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	made.pressed.connect(pressed)
	return made


## An app's title bar: a back chevron (drawn) and the title. `back` gets no arguments.
static func header(title: String, back: Callable, dark: bool = false) -> Control:
	var bar: Panel = Panel.new()
	bar.custom_minimum_size = Vector2(SCREEN.x, HEADER_H)
	bar.size = Vector2(SCREEN.x, HEADER_H)
	bar.add_theme_stylebox_override("panel", box(Color(0.08, 0.09, 0.10) if dark else Color(1.0, 1.0, 1.0), 0.0))
	var text_color: Color = COL_TEXT_LIGHT if dark else COL_TEXT
	var back_button: Button = Button.new()
	back_button.name = "Back"
	back_button.flat = true
	back_button.focus_mode = Control.FOCUS_NONE
	back_button.position = Vector2(4.0, 6.0)
	back_button.size = Vector2(52.0, HEADER_H - 12.0)
	back_button.pressed.connect(back)
	back_button.draw.connect(func() -> void:
		var middle: Vector2 = back_button.size * 0.5
		back_button.draw_polyline(PackedVector2Array([middle + Vector2(6.0, -12.0), middle + Vector2(-6.0, 0.0), middle + Vector2(6.0, 12.0)]),
				text_color, 3.5, true))
	bar.add_child(back_button)
	var caption: Label = label(title, 24, text_color)
	caption.name = "Title"
	caption.position = Vector2(60.0, 0.0)
	caption.size = Vector2(SCREEN.x - 120.0, HEADER_H)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.clip_text = true
	bar.add_child(caption)
	var line: ColorRect = ColorRect.new()
	line.color = Color(1.0, 1.0, 1.0, 0.08) if dark else COL_LINE
	line.position = Vector2(0.0, HEADER_H - 1.0)
	line.size = Vector2(SCREEN.x, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(line)
	return bar


## A round avatar with the first letter of a name.
static func avatar(person: String, role: String, diameter: float) -> Control:
	var circle: Control = Control.new()
	circle.custom_minimum_size = Vector2(diameter, diameter)
	circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var color: Color = AVATAR_COLORS[absi(hash(role)) % AVATAR_COLORS.size()]
	var letter: String = person.substr(0, 1).to_upper() if not person.is_empty() else "?"
	circle.draw.connect(func() -> void:
		circle.draw_circle(Vector2(diameter, diameter) * 0.5, diameter * 0.5, color, true, -1.0, true)
		var font: Font = circle.get_theme_default_font()
		var font_size: int = int(diameter * 0.46)
		var width: float = font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		circle.draw_string(font, Vector2((diameter - width) * 0.5, diameter * 0.5 + font_size * 0.36), letter,
				HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, COL_TEXT_LIGHT))
	return circle


## The avatar colour of a role (for sender names in a group thread).
static func role_color(role: String) -> Color:
	return AVATAR_COLORS[absi(hash(role)) % AVATAR_COLORS.size()]


## The middle of a control in the screen's pixels (for the tests, which click through the 3D screen).
static func center_of(control: Control) -> Vector2:
	return control.get_global_rect().get_center()
