class_name CharacterCreator
extends Node3D
## Character creator: the first screen of the game.
##
## Left: the live character (drag to turn it). Right: tabs with every choice from the part catalog and the
## colour palettes. Each click writes one property of a CharacterAppearance and the rig rebuilds only what
## changed. "Náhodně" asks CharacterGenerator for a character, "Hotovo" saves it through CharacterStore
## and emits `finished`.
##
## Autotest (plays the creator from code and saves screenshots):
##   godot --path godot res://scenes/creator/character_creator.tscn -- --autotest=<dir>

signal finished(appearance: CharacterAppearance)

const UI_SIZE: Vector2i = Vector2i(1280, 720)
const PANEL_WIDTH: float = 500.0
const PANEL_MARGIN: float = 20.0
const SWATCH_SIZE: Vector2 = Vector2(30.0, 30.0)
const TAB_FONT_SIZE: int = 15
const NAME_MAX_LENGTH: int = 16

const CAMERA_FOV: float = 30.0
const FOCUS_BODY: Dictionary = {"height": 0.80, "distance": 3.95, "pitch": 5.0}
const FOCUS_FACE: Dictionary = {"height": 1.27, "distance": 1.75, "pitch": 3.0}
const BACKDROP: Color = Color(0.085, 0.065, 0.055)
const TURN_PER_PIXEL: float = 0.011
const START_YAW: float = deg_to_rad(-16.0)
## The face framing's centre lies this far below the eyes (1.27 m for the 25-year-old's eyes at 1.345 m).
const FACE_BELOW_EYES: float = 0.075
## Autotest: every age's eyes within this share of the view's height of the 25-year-old's place.
const FRAMING_TOLERANCE: float = 0.03

const COL_PANEL: Color = Color(0.075, 0.062, 0.054, 0.90)
const COL_PANEL_EDGE: Color = Color(0.45, 0.36, 0.26, 0.55)
const COL_TEXT: Color = Color(0.93, 0.89, 0.82)
const COL_TEXT_DIM: Color = Color(0.70, 0.64, 0.56)
const COL_BUTTON: Color = Color(0.17, 0.145, 0.125)
const COL_BUTTON_HOVER: Color = Color(0.25, 0.21, 0.17)
const COL_ACCENT: Color = Color(0.91, 0.63, 0.24)
const COL_ACCENT_TEXT: Color = Color(0.11, 0.08, 0.05)

var _catalog: CharacterCatalog = null
var _look: CharacterAppearance = null
var _rig: CharacterRig = null
var _turntable: Node3D = null
var _camera: Camera3D = null

var _yaw: float = START_YAW
var _yaw_shown: float = START_YAW
var _dragging: bool = false
var _focus: Dictionary = FOCUS_BODY
var _cam_height: float = 0.80
var _cam_distance: float = 3.95
var _cam_pitch: float = 5.0

var _tab_buttons: Dictionary[String, Button] = {}
var _tab_pages: Dictionary[String, Control] = {}
var _active_tab: String = ""
var _row_refresh: Array[Callable] = []
var _name_edit: LineEdit = null
var _name_typed: bool = false
var _hair_hint: Label = null
var _toast: Label = null
var _toast_time: float = 0.0

var _autotest_dir: String = ""
## `-- --name-probe`: prints every key event and every change of the name field, to find out why a letter typed with
## a dead key ("ň" on a Czech keyboard) does not arrive (play test with Eda, F12c). Off in a normal run.
var _name_probe: bool = false
const NAME_PROBE_LOG: String = "user://name_probe.log"


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest="):
			_autotest_dir = arg.trim_prefix("--autotest=")
		elif arg == "--name-probe":
			_name_probe = true

	var window: Window = get_window()
	window.content_scale_size = UI_SIZE
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	# Only the self-test sizes the window; in the game the window is the player's.
	if window.mode == Window.MODE_WINDOWED and not _autotest_dir.is_empty():
		window.size = UI_SIZE

	_build_stage()
	_catalog = CharacterCatalog.load_default()
	if _catalog == null:
		_show_missing_parts()
		return

	_look = _starting_look()
	_rig = CharacterRig.new()
	_rig.name = "Character"
	_rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
	_rig.appearance = _look
	_turntable.add_child(_rig)
	_rig.set_eye_target(_camera)

	_build_ui()
	_select_tab(String(CreatorLayout.TABS[0]["id"]))
	_snap_camera()
	if not _autotest_dir.is_empty():
		_run_autotest.call_deferred()


func _process(delta: float) -> void:
	var blend: float = 1.0 - exp(-9.0 * delta)
	_yaw_shown = lerp_angle(_yaw_shown, _yaw, 1.0 - exp(-14.0 * delta))
	_turntable.rotation.y = _yaw_shown
	_cam_height = lerpf(_cam_height, _focus_height(), blend)
	_cam_distance = lerpf(_cam_distance, float(_focus["distance"]), blend)
	_cam_pitch = lerpf(_cam_pitch, float(_focus["pitch"]), blend)
	_place_camera()
	if _toast != null and _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time / 0.4, 0.0, 1.0)


func _input(event: InputEvent) -> void:
	if _name_probe and event is InputEventKey:
		var key: InputEventKey = event
		_probe_say("key pressed=%s echo=%s keycode=%d physical=%d label=%d unicode=%d location=%d" % [
				key.pressed, key.echo, key.keycode, key.physical_keycode, key.key_label, key.unicode, key.location])


## The name probe's line goes to the console and to `user://name_probe.log`, so that nothing has to be copied
## from a window.
func _probe_say(text: String) -> void:
	print("NAME_PROBE %s" % text)
	var file: FileAccess = FileAccess.open(NAME_PROBE_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(NAME_PROBE_LOG) else FileAccess.WRITE)
	if file != null:
		file.seek_end()
		file.store_line(text)
		file.close()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _autotest_dir.is_empty() and get_tree().current_scene == self:
		App.go_to(App.TITLE_SCENE)
		return
	# Mouse events reach this point only outside the panel: the free area turns the character.
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
	elif event is InputEventMouseMotion and _dragging:
		var motion: InputEventMouseMotion = event
		_yaw += motion.relative.x * TURN_PER_PIXEL


## The appearance being edited (a copy is handed out with `finished`).
func get_appearance() -> CharacterAppearance:
	return _look


# ----------------------------------------------------------------------------------------------------------------
# Stage
# ----------------------------------------------------------------------------------------------------------------

func _build_stage() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BACKDROP
	# The floor fades into the backdrop instead of ending in a horizon line.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = BACKDROP
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.0
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 1.0
	env.fog_density = 1.0
	env.fog_depth_begin = 4.6
	env.fog_depth_end = 8.5
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.29, 0.24)
	env.ambient_light_energy = 0.62
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 0.55
	env.ssao_intensity = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_strength = 0.65
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.25
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var key: SpotLight3D = SpotLight3D.new()
	key.position = Vector3(0.9, 2.75, 2.2)
	key.light_color = Color(1.0, 0.94, 0.86)     # near white: the chosen colours must read true
	key.light_energy = 5.2
	key.light_size = 0.3
	key.shadow_enabled = true
	key.shadow_bias = 0.045
	key.shadow_normal_bias = 2.6
	key.shadow_blur = 2.2
	key.spot_range = 7.0
	key.spot_attenuation = 1.1
	key.spot_angle = 42.0
	key.spot_angle_attenuation = 1.4
	add_child(key)
	key.look_at(Vector3(0.0, 0.85, 0.0), Vector3.UP)

	var rim: OmniLight3D = OmniLight3D.new()
	rim.position = Vector3(-1.65, 1.75, -1.4)
	rim.light_color = Color(0.62, 0.44, 0.98)
	rim.light_energy = 1.45
	rim.omni_range = 5.5
	rim.omni_attenuation = 1.5
	add_child(rim)

	var fill: OmniLight3D = OmniLight3D.new()
	fill.position = Vector3(-1.1, 1.0, 1.7)
	fill.light_color = Color(1.0, 0.78, 0.56)
	fill.light_energy = 0.75
	fill.light_specular = 0.08
	fill.omni_range = 4.5
	fill.omni_attenuation = 1.15
	add_child(fill)

	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.11, 0.095, 0.085)
	floor_mat.roughness = 0.88
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(14.0, 14.0)
	floor_mesh.material = floor_mat
	var floor_node: MeshInstance3D = MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.position.y = -0.05
	add_child(floor_node)

	_turntable = Node3D.new()
	_turntable.name = "Turntable"
	add_child(_turntable)
	var disc_mat: StandardMaterial3D = StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.36, 0.22, 0.13)
	disc_mat.roughness = 0.62
	var disc_mesh: CylinderMesh = CylinderMesh.new()
	disc_mesh.top_radius = 0.62
	disc_mesh.bottom_radius = 0.66
	disc_mesh.height = 0.05
	disc_mesh.radial_segments = 48
	disc_mesh.material = disc_mat
	var disc: MeshInstance3D = MeshInstance3D.new()
	disc.mesh = disc_mesh
	disc.position.y = -0.025
	_turntable.add_child(disc)

	_camera = Camera3D.new()
	_camera.fov = CAMERA_FOV
	add_child(_camera)
	_camera.make_current()


func _snap_camera() -> void:
	_cam_height = _focus_height()
	_cam_distance = float(_focus["distance"])
	_cam_pitch = float(_focus["pitch"])
	_yaw_shown = _yaw
	_turntable.rotation.y = _yaw
	_place_camera()


func _place_camera() -> void:
	var pitch: float = deg_to_rad(_cam_pitch)
	var target: Vector3 = Vector3(0.0, _cam_height, 0.0)
	_camera.position = target + Vector3(0.0, sin(pitch), cos(pitch)) * _cam_distance
	_camera.look_at(target, Vector3.UP)
	# Slide the view sideways so the character sits in the middle of the area left of the panel.
	var view: Vector2 = get_viewport().get_visible_rect().size
	var covered: float = (PANEL_WIDTH + PANEL_MARGIN) / maxf(view.x, 1.0)
	var visible_width: float = 2.0 * _cam_distance * tan(deg_to_rad(CAMERA_FOV) * 0.5) * view.x / maxf(view.y, 1.0)
	_camera.h_offset = visible_width * covered * 0.5


## The framing's height. For the face it follows the eyes, so a teenager and a stooped senior are framed alike.
func _focus_height() -> float:
	var base: float = float(_focus["height"])
	if _focus != FOCUS_FACE:
		return base
	var eyes: float = _eye_height()
	return eyes - FACE_BELOW_EYES if eyes > 0.0 else base


## Height of the eyes' midpoint above the turntable in the animated pose (-1 without a skeleton).
func _eye_height() -> float:
	var skel: Skeleton3D = _rig.get_skeleton() if _rig != null else null
	if skel == null:
		return -1.0
	var left: int = skel.find_bone("LeftEye")
	var right: int = skel.find_bone("RightEye")
	if left < 0 or right < 0:
		return -1.0
	var to_world: Transform3D = skel.global_transform
	return ((to_world * skel.get_bone_global_pose(left).origin).y + (to_world * skel.get_bone_global_pose(right).origin).y) * 0.5


func _starting_look() -> CharacterAppearance:
	var saved: CharacterAppearance = CharacterStore.load_character() if _autotest_dir.is_empty() else null
	if saved != null:
		return saved
	var look: CharacterAppearance = CharacterAppearance.new()
	look.display_name = CreatorLayout.START_NAME
	look.hair_id = CreatorLayout.START_HAIR
	look.hat_id = CreatorLayout.START_HAT
	return look


# ----------------------------------------------------------------------------------------------------------------
# UI
# ----------------------------------------------------------------------------------------------------------------

func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)

	var panel: PanelContainer = PanelContainer.new()
	panel.theme = _make_theme()
	panel.add_theme_stylebox_override("panel", _box(COL_PANEL, 14, COL_PANEL_EDGE, 0.0))
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -(PANEL_WIDTH + PANEL_MARGIN)
	panel.offset_right = -PANEL_MARGIN
	panel.offset_top = PANEL_MARGIN
	panel.offset_bottom = -PANEL_MARGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	layer.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	column.add_child(tabs)
	var tab_group: ButtonGroup = ButtonGroup.new()

	var pages: MarginContainer = MarginContainer.new()
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(pages)

	for tab: Dictionary in CreatorLayout.TABS:
		var tab_id: String = tab["id"]
		var tab_button: Button = _toggle_button(String(tab["label"]), tab_group)
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.add_theme_font_size_override("font_size", TAB_FONT_SIZE)
		tab_button.add_theme_stylebox_override("normal", _box(COL_BUTTON, 8, Color.TRANSPARENT, 5.0))
		tab_button.add_theme_stylebox_override("hover", _box(COL_BUTTON_HOVER, 8, Color.TRANSPARENT, 5.0))
		tab_button.add_theme_stylebox_override("pressed", _box(COL_ACCENT, 8, Color.TRANSPARENT, 5.0))
		tab_button.add_theme_stylebox_override("hover_pressed", _box(COL_ACCENT.lightened(0.10), 8, Color.TRANSPARENT, 5.0))
		tab_button.pressed.connect(_select_tab.bind(tab_id))
		tabs.add_child(tab_button)
		_tab_buttons[tab_id] = tab_button

		var scroll: ScrollContainer = ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.visible = false
		pages.add_child(scroll)
		var rows: VBoxContainer = VBoxContainer.new()
		rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("separation", 14)
		scroll.add_child(rows)
		for row: Dictionary in tab["rows"]:
			rows.add_child(_build_row(row))
		if tab_id == "hair":
			_hair_hint = Label.new()
			_hair_hint.text = "Pod čepicí je vidět jen lem vlasů."
			_hair_hint.add_theme_color_override("font_color", COL_TEXT_DIM)
			_hair_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rows.add_child(_hair_hint)
		_tab_pages[tab_id] = scroll

	var footer: VBoxContainer = VBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Jméno"
	_name_edit.max_length = NAME_MAX_LENGTH
	_name_edit.text = _look.display_name
	_name_edit.custom_minimum_size.y = 42.0
	_name_typed = not _look.display_name.is_empty()
	_name_edit.text_changed.connect(_on_name_typed)
	footer.add_child(_name_edit)

	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	footer.add_child(actions)
	var random_button: Button = Button.new()
	random_button.text = "Náhodně"
	random_button.focus_mode = Control.FOCUS_NONE
	random_button.custom_minimum_size.y = 46.0
	random_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	random_button.pressed.connect(func() -> void: randomize_look(randi()))
	actions.add_child(random_button)
	var done_button: Button = Button.new()
	done_button.text = "Hotovo"
	done_button.focus_mode = Control.FOCUS_NONE
	done_button.custom_minimum_size.y = 46.0
	done_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done_button.add_theme_stylebox_override("normal", _box(COL_ACCENT, 8))
	done_button.add_theme_stylebox_override("hover", _box(COL_ACCENT.lightened(0.12), 8))
	done_button.add_theme_stylebox_override("pressed", _box(COL_ACCENT.darkened(0.12), 8))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		done_button.add_theme_color_override(state, COL_ACCENT_TEXT)
	done_button.pressed.connect(confirm)
	actions.add_child(done_button)

	_toast = Label.new()
	_toast.theme = panel.theme
	_toast.add_theme_font_size_override("font_size", 20)
	_toast.add_theme_stylebox_override("normal", _box(COL_PANEL, 10, COL_PANEL_EDGE, 16.0))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_toast.offset_left = PANEL_MARGIN
	_toast.offset_bottom = -PANEL_MARGIN
	_toast.offset_top = -PANEL_MARGIN - 54.0
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.modulate.a = 0.0
	layer.add_child(_toast)

	# Run as a screen of the game (not embedded, not under test), the creator has a way back.
	if _autotest_dir.is_empty() and get_tree().current_scene == self:
		var back_button: Button = Button.new()
		back_button.theme = panel.theme
		back_button.text = "Zpět"
		back_button.focus_mode = Control.FOCUS_NONE
		back_button.custom_minimum_size = Vector2(110.0, 44.0)
		back_button.position = Vector2(PANEL_MARGIN, PANEL_MARGIN)
		back_button.pressed.connect(func() -> void: App.go_to(App.TITLE_SCENE))
		layer.add_child(back_button)

	_refresh_rows()


func _build_row(row: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var title: Label = Label.new()
	title.text = String(row["label"])
	title.add_theme_color_override("font_color", COL_TEXT_DIM)
	box.add_child(title)

	var prop: String = row["prop"]
	var flow: HFlowContainer = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 7)
	flow.add_theme_constant_override("v_separation", 7)
	box.add_child(flow)

	if String(row["kind"]) == "color":
		var palette: String = row["palette"]
		var swatches: Array[Button] = []
		var colors: Array[Color] = CharacterPalettes.colors(palette)
		for i: int in range(colors.size()):
			var swatch: Button = _swatch_button(colors[i])
			swatch.pressed.connect(_set_prop.bind(prop, colors[i]))
			flow.add_child(swatch)
			swatches.append(swatch)
		_row_refresh.append(func() -> void:
			var current: int = CharacterPalettes.nearest(palette, _look.get(prop) as Color)
			for i: int in range(swatches.size()):
				_mark_swatch(swatches[i], colors[i], i == current)
		)
	elif String(row["kind"]) == "choice":
		var choice_group: ButtonGroup = ButtonGroup.new()
		var choice_buttons: Array[Button] = []
		var choice_ids: Array = []
		for option: Dictionary in row["options"]:
			var choice_button: Button = _toggle_button(String(option["label"]), choice_group)
			choice_button.pressed.connect(_set_choice.bind(prop, option["id"]))
			flow.add_child(choice_button)
			choice_buttons.append(choice_button)
			choice_ids.append(option["id"])
		_row_refresh.append(func() -> void:
			var current: Variant = _choice_value(prop)
			for i: int in range(choice_buttons.size()):
				choice_buttons[i].set_pressed_no_signal(choice_ids[i] == current)
		)
	else:
		var options: Array[Dictionary] = _catalog.axis_options(String(row["axis"])) if String(row["kind"]) == "axis" \
				else _catalog.part_options(String(row["slot"]))
		var group: ButtonGroup = ButtonGroup.new()
		var buttons: Dictionary[String, Button] = {}
		for option: Dictionary in options:
			var option_id: String = option["id"]
			var button: Button = _toggle_button(String(option["label"]), group)
			button.pressed.connect(_set_prop.bind(prop, option_id))
			flow.add_child(button)
			buttons[option_id] = button
		_row_refresh.append(func() -> void:
			var current: String = String(_look.get(prop))
			for option_id: String in buttons:
				buttons[option_id].set_pressed_no_signal(option_id == current)
		)

	if row.has("needs"):
		var needs: String = row["needs"]
		_row_refresh.append(func() -> void:
			box.visible = String(_look.get(CreatorLayout.SLOT_PROPS[needs])) != _catalog.slot_none_id(needs)
		)
	return box


func _refresh_rows() -> void:
	for refresh: Callable in _row_refresh:
		refresh.call()
	if _hair_hint != null:
		_hair_hint.visible = _look.hat_id != _catalog.slot_none_id("hat") and _look.hair_id != _catalog.slot_none_id("hair")
	if _name_edit != null and _name_edit.text.strip_edges() != _look.display_name:
		_name_edit.text = _look.display_name


func _select_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for other: String in _tab_pages:
		_tab_pages[other].visible = (other == tab_id)
		_tab_buttons[other].set_pressed_no_signal(other == tab_id)
	for tab: Dictionary in CreatorLayout.TABS:
		if String(tab["id"]) == tab_id:
			_focus = FOCUS_FACE if String(tab["focus"]) == "face" else FOCUS_BODY


func _set_prop(prop: String, value: Variant) -> void:
	_look.set(prop, value)
	_rig.apply_appearance(_look)
	_refresh_rows()


## The value a choice row shows: "sex" and "build" are read from the body id, the rest are properties.
func _choice_value(prop: String) -> Variant:
	if prop == "sex":
		return CharacterBody.sex_of(_look.body_type)
	if prop == "build":
		return CharacterBody.build_of(_look.body_type)
	return _look.get(prop)


## A choice row's click. A new sex keeps the build and brings its face (lashes, brows); a new build keeps the sex.
func _set_choice(prop: String, value: Variant) -> void:
	if prop == "sex":
		var sex: String = String(value)
		if sex != CharacterBody.sex_of(_look.body_type):
			CharacterBody.apply_face(_look, sex)
		_set_prop("body_type", CharacterBody.body_id(sex, CharacterBody.build_of(_look.body_type)))
	elif prop == "build":
		_set_prop("body_type", CharacterBody.body_id(CharacterBody.sex_of(_look.body_type), String(value)))
	else:
		_set_prop(prop, value)


func _on_name_typed(text: String) -> void:
	if _name_probe:
		_probe_say("text '%s' codes %s" % [text, text.to_utf32_buffer().to_int32_array()])
	_look.display_name = text.strip_edges()
	_name_typed = not _look.display_name.is_empty()


## Replace the whole look with the character of `seed_value`. A name the player typed is kept; otherwise
## the generated character brings its own.
func randomize_look(seed_value: int) -> void:
	var typed_name: String = _look.display_name
	_look = CharacterGenerator.random_appearance(seed_value, _catalog)
	if _name_typed:
		_look.display_name = typed_name
	_rig.apply_appearance(_look)
	_refresh_rows()


## Save the character and tell whoever opened the creator.
func confirm() -> void:
	var err: Error = CharacterStore.save(_look) if _autotest_dir.is_empty() \
			else CharacterStore.save(_look, _autotest_dir.path_join("player.json"))
	_show_toast("Uloženo" if err == OK else "Uložení se nepovedlo")
	if err == OK:
		finished.emit(_look.duplicate() as CharacterAppearance)
		# Run on its own (not embedded and not under test), the creator leads back to the menu, where "Nový večer"
		# plays the arrival with this character (plan_flow_vecera, block 2).
		if _autotest_dir.is_empty() and get_tree().current_scene == self:
			App.go_to(App.TITLE_SCENE)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast_time = 2.2


func _show_missing_parts() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var label: Label = Label.new()
	label.text = "Chybí díly postav. Spusť: python tools/build_parts.py"
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", COL_TEXT)
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(label)
	if not _autotest_dir.is_empty():
		print("CREATOR_AUTOTEST_FAIL no part catalog")
		get_tree().quit(1)


# ----------------------------------------------------------------------------------------------------------------
# Look of the controls
# ----------------------------------------------------------------------------------------------------------------

func _box(color: Color, radius: int, border: Color = Color.TRANSPARENT, pad: float = 10.0) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.content_margin_left = maxf(pad + 4.0, 0.0) if pad > 0.0 else 0.0
	box.content_margin_right = box.content_margin_left
	box.content_margin_top = maxf(pad - 2.0, 0.0)
	box.content_margin_bottom = box.content_margin_top
	if border.a > 0.0:
		box.set_border_width_all(1)
		box.border_color = border
	return box


func _make_theme() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 17
	theme.set_color("font_color", "Label", COL_TEXT)
	theme.set_color("font_color", "Button", COL_TEXT)
	theme.set_color("font_hover_color", "Button", COL_TEXT)
	theme.set_color("font_pressed_color", "Button", COL_ACCENT_TEXT)
	theme.set_color("font_hover_pressed_color", "Button", COL_ACCENT_TEXT)
	theme.set_stylebox("normal", "Button", _box(COL_BUTTON, 8))
	theme.set_stylebox("hover", "Button", _box(COL_BUTTON_HOVER, 8))
	theme.set_stylebox("pressed", "Button", _box(COL_ACCENT, 8))
	theme.set_stylebox("hover_pressed", "Button", _box(COL_ACCENT.lightened(0.10), 8))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("normal", "LineEdit", _box(COL_BUTTON, 8, COL_PANEL_EDGE))
	theme.set_stylebox("focus", "LineEdit", _box(COL_BUTTON, 8, COL_ACCENT))
	theme.set_color("font_color", "LineEdit", COL_TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", COL_TEXT_DIM)
	theme.set_color("caret_color", "LineEdit", COL_ACCENT)
	return theme


func _toggle_button(text: String, group: ButtonGroup) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 40.0
	return button


func _swatch_button(color: Color) -> Button:
	var swatch: Button = Button.new()
	swatch.custom_minimum_size = SWATCH_SIZE
	swatch.focus_mode = Control.FOCUS_NONE
	_mark_swatch(swatch, color, false)
	return swatch


func _mark_swatch(swatch: Button, color: Color, chosen: bool) -> void:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(15)
	box.set_border_width_all(3 if chosen else 1)
	box.border_color = COL_ACCENT if chosen else Color(0.0, 0.0, 0.0, 0.45)
	for state: String in ["normal", "hover", "pressed"]:
		swatch.add_theme_stylebox_override(state, box)


# ----------------------------------------------------------------------------------------------------------------
# Autotest
# ----------------------------------------------------------------------------------------------------------------

func _shot(file_name: String) -> void:
	for _i: int in range(24):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(_autotest_dir.path_join(file_name))


## The eyes' midpoint as drawn (after the posture), read in `skeleton_updated` before the skeleton restores it.
func _drawn_eyes() -> Vector3:
	var skel: Skeleton3D = _rig.get_skeleton()
	var got: Array[Vector3] = []
	var grab: Callable = func() -> void:
		var to_world: Transform3D = skel.global_transform
		got.append((to_world * skel.get_bone_global_pose(skel.find_bone("LeftEye")).origin
				+ to_world * skel.get_bone_global_pose(skel.find_bone("RightEye")).origin) * 0.5)
	skel.skeleton_updated.connect(grab, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if not got.is_empty():
			break
		await get_tree().process_frame
	return got[0] if not got.is_empty() else Vector3.ZERO


func _run_autotest() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	if not _rig.is_modular() or _rig.get_skeleton() == null:
		problems.append("the character was not assembled from parts")
	await _shot("01_start.png")

	# Every tab, with a change made through the same handlers the buttons call.
	_select_tab("body")
	_set_prop("body_type", "stocky")
	_set_prop("skin_color", CharacterPalettes.SKIN[4])
	await _shot("02_body_stocky.png")

	_select_tab("head")
	_set_prop("head_shape", "round")
	_set_prop("face_id", "big_eyes")
	await _shot("03_head_round_big_eyes.png")

	_select_tab("hair")
	_set_prop("hair_id", "hair_curly")
	_set_prop("hair_color", CharacterPalettes.HAIR[6])
	await _shot("04_hair_curly.png")

	_select_tab("extras")
	_set_prop("hat_id", "beanie")
	_set_prop("hat_color_primary", CharacterPalettes.CLOTH[8])
	_set_prop("glasses_id", "glasses_round")
	await _shot("05_extras_beanie_glasses.png")

	_select_tab("clothes")
	_set_prop("hoodie_id", "tshirt_basic")
	_set_prop("bottoms_id", "shorts_relaxed")
	_set_prop("shoes_id", "slippers")
	_set_prop("hoodie_color", CharacterPalettes.CLOTH[5])
	_set_prop("pants_color", CharacterPalettes.CLOTH[9])
	_set_prop("shoe_primary_color", CharacterPalettes.CLOTH[3])
	_yaw = deg_to_rad(150.0)
	await _shot("06_clothes_back.png")
	_yaw = START_YAW

	# Sex and build through the Postava rows: each pair picks its body file, a woman brings lashes and calm brows.
	_select_tab("body")
	for sex: String in CharacterBody.SEXES:
		for build: String in CharacterBody.BUILDS:
			_set_choice("sex", sex)
			_set_choice("build", build)
			await get_tree().process_frame
			if _look.body_type != CharacterBody.body_id(sex, build) or _rig.get_skeleton() == null:
				problems.append("Pohlaví %s with Stavba těla %s gave body '%s'" % [sex, build, _look.body_type])
			if _look.lashes != (sex == CharacterBody.FEMALE) or (_look.brow_relax > 0.0) != (sex == CharacterBody.FEMALE):
				problems.append("Pohlaví %s: lashes %s, brow relax %.2f" % [sex, _look.lashes, _look.brow_relax])
	_set_choice("lashes", true)
	if not _look.lashes:
		problems.append("the Řasy row did not turn the lashes on")
	# Every age: the face framing follows the eyes as drawn (the stoop included).
	_set_choice("sex", CharacterBody.FEMALE)
	_set_choice("build", "average")
	_select_tab("hair")
	var eye_place: Dictionary[int, float] = {}
	for age: int in CharacterAge.STEPS:
		_set_choice("age", age)
		for _i: int in range(3):
			await get_tree().process_frame
		_snap_camera()
		var eyes: Vector3 = await _drawn_eyes()
		eye_place[age] = _camera.unproject_position(eyes).y / get_viewport().get_visible_rect().size.y
		if _look.age != age:
			problems.append("the Věk row set %d, not %d" % [_look.age, age])
		if age == 15 or age == 80:
			await _shot("09_woman_%d_face.png" % age)
	for age: int in eye_place:
		if absf(eye_place[age] - eye_place[CharacterAge.DEFAULT_AGE]) > FRAMING_TOLERANCE:
			problems.append("the face framing misses the eyes at %d: %.3f of the view, %.3f at 25" % [
				age, eye_place[age], eye_place[CharacterAge.DEFAULT_AGE]])
	_select_tab("body")
	_set_choice("sex", CharacterBody.MALE)
	_set_choice("build", "stocky")
	await _shot("10_man_80_stocky.png")
	_set_choice("sex", CharacterBody.FEMALE)
	_set_choice("build", "slim")
	_set_choice("age", 15)
	await _shot("11_woman_15_slim.png")
	_set_choice("age", CharacterAge.DEFAULT_AGE)

	# Every archetype and part once: all of them must attach without an error.
	for body: Dictionary in _catalog.axis_options("body"):
		_set_prop("body_type", String(body["id"]))
		for head: Dictionary in _catalog.axis_options("head"):
			_set_prop("head_shape", String(head["id"]))
			await get_tree().process_frame
	for face: Dictionary in _catalog.axis_options("face"):
		_set_prop("face_id", String(face["id"]))
		for slot_id: String in ["hair", "hat", "glasses", "top", "bottoms", "shoes"]:
			for option: Dictionary in _catalog.part_options(slot_id):
				_set_prop(CreatorLayout.SLOT_PROPS[slot_id], String(option["id"]))
				await get_tree().process_frame
	var mesh_count: int = 0
	for child: Node in _rig.get_skeleton().get_children():
		if child is MeshInstance3D:
			mesh_count += 1
	if mesh_count < 18:
		problems.append("only %d meshes on the skeleton after cycling all parts" % mesh_count)

	# The generator: same seed, same character.
	_select_tab("body")
	var first: Dictionary = CharacterGenerator.random_appearance(7, _catalog).to_dict()
	if first != CharacterGenerator.random_appearance(7, _catalog).to_dict():
		problems.append("the generator is not deterministic")
	for seed_value: int in [11, 23, 42, 77]:
		randomize_look(seed_value)
		await _shot("07_random_%d.png" % seed_value)

	# Name and save: what is written must load back as the same character.
	if _look.display_name != CharacterGenerator.random_appearance(77, _catalog).display_name:
		problems.append("a generated character did not bring its own name")
	_name_edit.text = "Tester"
	_name_edit.text_changed.emit("Tester")
	randomize_look(5)
	if _look.display_name != "Tester":
		problems.append("the typed name was lost on Náhodně")
	confirm()
	await _shot("08_saved.png")
	var loaded: CharacterAppearance = CharacterStore.load_character(_autotest_dir.path_join("player.json"))
	if loaded == null:
		problems.append("the saved character does not load")
	elif loaded.to_dict() != _look.to_dict():
		problems.append("the saved character differs from the edited one")
	elif loaded.display_name != "Tester":
		problems.append("the name was not saved")

	if problems.is_empty():
		print("CREATOR_AUTOTEST_OK")
	else:
		print("CREATOR_AUTOTEST_FAIL %s" % ", ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)
