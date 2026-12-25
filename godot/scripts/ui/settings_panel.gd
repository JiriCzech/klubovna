class_name SettingsPanel
extends PanelContainer
## The settings sheet, shared by the title screen and the pause menu.
## It writes the player's settings itself; whoever owns a 3D view listens to `quality_changed`.

signal closed
signal quality_changed(preset: int)

const LABEL_WIDTH: float = 220.0
const LEVEL_STEPS: PackedFloat32Array = [0.0, 0.5, 1.0]
## The three volumes: the row's label and the setting it changes.
const VOLUMES: Array[Array] = [["Hlasitost", GameSettings.KEY_VOLUME_MASTER], ["Hudba", GameSettings.KEY_VOLUME_MUSIC],
		["Zvuky", GameSettings.KEY_VOLUME_SFX]]

var _display_row: HBoxContainer = null
var _fps_row: HBoxContainer = null
var _quality_row: HBoxContainer = null
var _shake_row: HBoxContainer = null
var _hit_stop_row: HBoxContainer = null
var _back: Button = null


func _init() -> void:
	theme = UiKit.theme()
	add_theme_stylebox_override("panel", UiKit.panel_style())
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 13)
	add_child(column)

	var title: Label = Label.new()
	title.text = "Nastavení"
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)

	_display_row = UiKit.segmented(
			PackedStringArray(["V okně", "Celá obrazovka"]), int(GameSettings.fullscreen()),
			func(index: int) -> void: _change(GameSettings.KEY_FULLSCREEN, index == 1))
	column.add_child(_row("Zobrazení", _display_row))

	var quality_labels: PackedStringArray = PackedStringArray()
	for preset: int in QualitySettings.Preset.values():
		quality_labels.append(QualitySettings.label(preset as QualitySettings.Preset))
	_quality_row = UiKit.segmented(quality_labels, int(QualitySettings.load_preset()), _set_quality)
	column.add_child(_row("Kvalita obrazu", _quality_row))

	column.add_child(_row("V-Sync", UiKit.segmented(
			PackedStringArray(["Vypnuto", "Zapnuto"]), int(GameSettings.vsync()),
			func(index: int) -> void: _change(GameSettings.KEY_VSYNC, index == 1))))

	_fps_row = UiKit.segmented(
			PackedStringArray(["Vypnuto", "Zapnuto"]), int(GameSettings.show_fps()),
			func(index: int) -> void: _change(GameSettings.KEY_SHOW_FPS, index == 1))
	column.add_child(_row("Ukazatel FPS", _fps_row))

	var mouse: HBoxContainer = HBoxContainer.new()
	mouse.add_theme_constant_override("separation", 14)
	var slider: HSlider = HSlider.new()
	slider.min_value = GameSettings.MOUSE_MIN
	slider.max_value = GameSettings.MOUSE_MAX
	slider.step = 0.05
	slider.value = GameSettings.mouse_sensitivity()
	slider.custom_minimum_size = Vector2(360.0, 46.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse.add_child(slider)
	var amount: Label = Label.new()
	amount.custom_minimum_size.x = 64.0
	amount.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	amount.text = _mouse_text(slider.value)
	mouse.add_child(amount)
	slider.value_changed.connect(func(value: float) -> void:
		amount.text = _mouse_text(value)
		GameSettings.set_value(GameSettings.KEY_MOUSE, value))
	column.add_child(_row("Citlivost myši", mouse))

	for volume: Array in VOLUMES:
		column.add_child(_row(String(volume[0]), _volume_slider(String(volume[1]))))

	_shake_row = UiKit.segmented(
			PackedStringArray(["Vypnuto", "Jemné", "Plné"]), _level_index(GameSettings.screen_shake()),
			func(index: int) -> void: _change(GameSettings.KEY_SHAKE, LEVEL_STEPS[index]))
	column.add_child(_row("Otřesy kamery", _shake_row))

	_hit_stop_row = UiKit.segmented(
			PackedStringArray(["Vypnuto", "Jemné", "Plné"]), _level_index(GameSettings.hit_stop()),
			func(index: int) -> void: _change(GameSettings.KEY_HIT_STOP, LEVEL_STEPS[index]))
	column.add_child(_row("Zastavení při zásahu", _hit_stop_row))

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)
	_back = UiKit.button("Zpět", func() -> void: closed.emit(), true)
	_back.custom_minimum_size.x = 190.0
	footer.add_child(_back)


func _ready() -> void:
	# F11 changes the window from anywhere; the sheet shows it.
	App.settings_changed.connect(_refresh)
	visibility_changed.connect(_refresh)


func focus_back() -> void:
	_back.grab_focus()


func _row(text: String, control: Control) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	var label: Label = Label.new()
	label.text = text
	label.custom_minimum_size.x = LABEL_WIDTH
	label.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	row.add_child(label)
	row.add_child(control)
	return row


## A slider from silence to full for one of the three volumes, with its per cent beside it. It is heard at once.
func _volume_slider(key: String) -> HBoxContainer:
	var box: HBoxContainer = HBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	var slider: HSlider = HSlider.new()
	slider.name = "Slider"
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = GameSettings.volume(key)
	slider.custom_minimum_size = Vector2(360.0, 46.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(slider)
	var amount: Label = Label.new()
	amount.custom_minimum_size.x = 64.0
	amount.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	amount.text = "%d %%" % roundi(slider.value * 100.0)
	box.add_child(amount)
	slider.value_changed.connect(func(value: float) -> void:
		amount.text = "%d %%" % roundi(value * 100.0)
		GameSettings.set_value(key, value)
		GameAudio.apply(App.testing or App.taking_shots))
	return box


func _change(key: String, value: Variant) -> void:
	GameSettings.set_value(key, value)
	App.apply_settings()


func _set_quality(index: int) -> void:
	var preset: QualitySettings.Preset = index as QualitySettings.Preset
	if not App.testing and not App.taking_shots:
		QualitySettings.save_preset(preset)
	quality_changed.emit(index)


func _refresh() -> void:
	UiKit.select_segment(_display_row, int(GameSettings.fullscreen()))
	UiKit.select_segment(_fps_row, int(GameSettings.show_fps()))
	UiKit.select_segment(_shake_row, _level_index(GameSettings.screen_shake()))
	UiKit.select_segment(_hit_stop_row, _level_index(GameSettings.hit_stop()))
	if is_visible_in_tree():
		UiKit.select_segment(_quality_row, int(QualitySettings.load_preset()))


static func _level_index(value: float) -> int:
	if value <= 0.01:
		return 0
	if value < 0.75:
		return 1
	return 2


static func _mouse_text(value: float) -> String:
	return "%d %%" % roundi(value * 100.0)
