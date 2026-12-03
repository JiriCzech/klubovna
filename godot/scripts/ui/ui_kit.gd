class_name UiKit
extends RefCounted
## Shared look of the menus (title, pause, settings): palette, theme and a few builders.
## The palette is the character creator's, so the whole game reads as one thing.

const COL_PANEL: Color = Color(0.075, 0.062, 0.054, 0.94)
const COL_PANEL_EDGE: Color = Color(0.45, 0.36, 0.26, 0.55)
const COL_TEXT: Color = Color(0.93, 0.89, 0.82)
const COL_TEXT_DIM: Color = Color(0.70, 0.64, 0.56)
const COL_BUTTON: Color = Color(0.17, 0.145, 0.125)
const COL_BUTTON_HOVER: Color = Color(0.25, 0.21, 0.17)
const COL_ACCENT: Color = Color(0.91, 0.63, 0.24)
const COL_ACCENT_TEXT: Color = Color(0.11, 0.08, 0.05)
## The pink of the neon sign on the clubhouse wall.
const COL_NEON: Color = Color(1.0, 0.62, 0.80)

const BLUR_SHADER: Shader = preload("res://shaders/ui_backdrop_blur.gdshader")

static var _theme: Theme = null


static func box(color: Color, radius: int, border: Color = Color.TRANSPARENT, pad_x: float = 18.0, pad_y: float = 9.0) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	if border.a > 0.0:
		style.set_border_width_all(2)
		style.border_color = border
	return style


static func theme() -> Theme:
	if _theme != null:
		return _theme
	_theme = Theme.new()
	_theme.default_font_size = 20
	_theme.set_color("font_color", "Label", COL_TEXT)
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		_theme.set_color(state, "Button", COL_TEXT)
	_theme.set_color("font_pressed_color", "Button", COL_ACCENT_TEXT)
	_theme.set_color("font_hover_pressed_color", "Button", COL_ACCENT_TEXT)
	_theme.set_color("font_disabled_color", "Button", COL_TEXT_DIM)
	_theme.set_stylebox("normal", "Button", box(COL_BUTTON, 8))
	_theme.set_stylebox("hover", "Button", box(COL_BUTTON_HOVER, 8))
	_theme.set_stylebox("pressed", "Button", box(COL_ACCENT, 8))
	_theme.set_stylebox("hover_pressed", "Button", box(COL_ACCENT.lightened(0.10), 8))
	_theme.set_stylebox("disabled", "Button", box(COL_BUTTON.darkened(0.25), 8))
	# Keyboard focus: an outline around the button, drawn over its own box.
	var focus: StyleBoxFlat = box(Color.TRANSPARENT, 8, COL_ACCENT)
	focus.draw_center = false
	_theme.set_stylebox("focus", "Button", focus)

	var track: StyleBoxFlat = box(COL_BUTTON, 4, Color.TRANSPARENT, 0.0, 4.0)
	var filled: StyleBoxFlat = box(COL_ACCENT, 4, Color.TRANSPARENT, 0.0, 4.0)
	_theme.set_stylebox("slider", "HSlider", track)
	_theme.set_stylebox("grabber_area", "HSlider", filled)
	_theme.set_stylebox("grabber_area_highlight", "HSlider", filled)
	return _theme


static func panel_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = box(COL_PANEL, 16, COL_PANEL_EDGE, 34.0, 28.0)
	style.set_border_width_all(1)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	style.shadow_size = 28
	return style


## A plain button. `accent` paints it as the one main action of its menu.
static func button(text: String, pressed: Callable, accent: bool = false) -> Button:
	var item: Button = Button.new()
	item.text = text
	item.custom_minimum_size.y = 52.0
	item.pressed.connect(pressed)
	if accent:
		item.add_theme_stylebox_override("normal", box(COL_ACCENT, 8))
		item.add_theme_stylebox_override("hover", box(COL_ACCENT.lightened(0.12), 8))
		item.add_theme_stylebox_override("pressed", box(COL_ACCENT.darkened(0.12), 8))
		var focus: StyleBoxFlat = box(Color.TRANSPARENT, 8, COL_TEXT)
		focus.draw_center = false
		item.add_theme_stylebox_override("focus", focus)
		for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			item.add_theme_color_override(state, COL_ACCENT_TEXT)
	return item


## A line of a title-style menu: text only, with a bar that lights up under the mouse or the keyboard.
static func menu_item(text: String, pressed: Callable) -> Button:
	var item: Button = Button.new()
	item.text = text
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.custom_minimum_size = Vector2(380.0, 62.0)
	item.add_theme_font_size_override("font_size", 30)
	item.add_theme_color_override("font_color", COL_TEXT_DIM)
	for state: String in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		item.add_theme_color_override(state, COL_TEXT)
	item.add_theme_stylebox_override("normal", _menu_item_box(Color.TRANSPARENT, Color.TRANSPARENT))
	item.add_theme_stylebox_override("hover", _menu_item_box(Color(1.0, 1.0, 1.0, 0.07), COL_ACCENT))
	item.add_theme_stylebox_override("pressed", _menu_item_box(Color(1.0, 1.0, 1.0, 0.13), COL_ACCENT))
	item.add_theme_stylebox_override("hover_pressed", _menu_item_box(Color(1.0, 1.0, 1.0, 0.13), COL_ACCENT))
	item.add_theme_stylebox_override("focus", _menu_item_box(Color(1.0, 1.0, 1.0, 0.07), COL_ACCENT))
	item.pressed.connect(pressed)
	# The mouse and the keyboard light the same line: a line under the mouse takes the focus.
	item.mouse_entered.connect(item.grab_focus)
	return item


## A row of exclusive choices. `changed` gets the index of the new choice.
static func segmented(labels: PackedStringArray, selected: int, changed: Callable) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var group: ButtonGroup = ButtonGroup.new()
	for index: int in labels.size():
		var choice: Button = Button.new()
		choice.text = labels[index]
		choice.toggle_mode = true
		choice.button_group = group
		choice.custom_minimum_size = Vector2(118.0, 46.0)
		choice.set_pressed_no_signal(index == selected)
		choice.pressed.connect(changed.bind(index))
		row.add_child(choice)
	return row


## Marks choice `selected` of a `segmented` row without telling its listener.
static func select_segment(row: HBoxContainer, selected: int) -> void:
	for index: int in row.get_child_count():
		(row.get_child(index) as Button).set_pressed_no_signal(index == selected)


## The default font with wide letter spacing, for titles.
static func title_font(spacing: int) -> FontVariation:
	var font: FontVariation = FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.spacing_glyph = spacing
	font.variation_embolden = 0.6
	return font


## A full-rect layer that blurs and darkens whatever was drawn before it (the world behind a menu).
static func blur_backdrop(darken: float = 0.45, strength: float = 2.6) -> ColorRect:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = BLUR_SHADER
	material.set_shader_parameter(&"darken", darken)
	material.set_shader_parameter(&"strength", strength)
	backdrop.material = material
	return backdrop


## Keeps a 3D view at the window's own pixels. With the 2D scaled to the window, a stretched
## SubViewportContainer would size its viewport in layout units and the 3D would be scaled up, blurred.
static func fit_native(container: SubViewportContainer, world: SubViewport) -> void:
	var window: Window = container.get_window()
	var pixels: Vector2i = Vector2i(maxi(window.size.x, 2), maxi(window.size.y, 2))
	var layout: Vector2 = container.get_viewport_rect().size
	container.stretch = false
	world.size = pixels
	container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	container.position = Vector2.ZERO
	container.size = Vector2(pixels)
	container.scale = layout / Vector2(pixels)


static func _menu_item_box(fill: Color, bar: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = bar
	style.border_width_left = 4
	style.content_margin_left = 22.0
	style.content_margin_right = 18.0
	return style
