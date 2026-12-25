extends Control
## The title screen: the clubhouse seen from its yard on a winter night, waiting dark for the first one to come (the
## lights off, the stove cold, the door shut; a light wind and snow that comes and goes: `YardNight`), behind a short
## menu. The yard is the finale's arena with its gate shut (`FinaleArena`); without the arena assets the view falls
## back to the lit room from inside. "Nový večer" plays the arrival here (`ArrivalScene`: the player's character walks
## in through the gate, unlocks, switches the light on, and the view glides into its eyes); the game scene, loaded in
## the background meanwhile, then takes over from exactly that view (`EveningStart.Mode.ARRIVED`).
##
##   godot --path godot res://scenes/menu/title_screen.tscn
##   ... -- --shots=<dir>   saves title.png, title_settings.png and title_credits.png, prints TITLE_OK, quits
##   ... -- --autotest=<dir>  goes straight into the clubhouse, which then runs its own test

const VERSION_TEXT: String = "verze 0.1"
## From the yard's west side, low, inside the fence (Godot coordinates: the house's south wall faces +Z at z 4.5, the
## fence runs along z 11): the house, its porch and the lit front window right of the middle, the menu over the dark
## forest on the left.
const VIEW_EYE: Vector3 = Vector3(-5.6, 1.1, 10.3)
const VIEW_TARGET: Vector3 = Vector3(-2.3, 2.6, 2.0)
const VIEW_FOV: float = 52.0
const VIEW_FAR: float = 160.0
## The slow drift round the view: how far the eye wanders (metres) and how far the aim swings sideways.
const DRIFT_EYE: Vector3 = Vector3(0.20, 0.05, 0.12)
const DRIFT_AIM: float = 0.25
## Without the arena: the room from inside.
const INSIDE_EYE: Vector3 = Vector3(1.8, 1.55, 3.3)
const INSIDE_TARGET: Vector3 = Vector3(0.0, 1.05, -0.6)
const INSIDE_FOV: float = 70.0
const FIRE_LEVEL: float = 0.85
const MENU_LEFT: float = 132.0
## At "Nový večer" the menu and the darkness behind it fade out together.
const MENU_FADE_SEC: float = 1.4
const SHADE_FADE_SEC: float = 1.4

## The view the camera drifts round; a look check sets it with `set_view()`.
var view_eye: Vector3 = VIEW_EYE
var view_target: Vector3 = VIEW_TARGET
## The camera's slow drift; a look check turns it off to compare views.
var drift: bool = true
## The yard's night (the waiting clubhouse, the wind, the snow); null without the arena assets.
var night: YardNight = null
## The arrival that "Nový večer" plays (the walk from the gate into the room); null without the arena assets.
var arrival: ArrivalScene = null

var _arriving: bool = false
var _game_requested: bool = false
var _menu_shades: Array[CanvasItem] = []
var _container: SubViewportContainer = null
var _world: SubViewport = null
var _room: ClubhouseRoom = null
var _arena: FinaleArena = null
var _audio: MenuAudio = null
var _camera: Camera3D = null
var _menu: VBoxContainer = null
var _first_item: Button = null
var _settings_layer: Control = null
var _settings: SettingsPanel = null
var _credits_layer: Control = null
var _credits: CreditsPanel = null
var _lobby_layer: Control = null
var _lobby: NetLobby = null
var _offer_layer: Control = null
var _offer_take: Button = null
var _time: float = 0.0
var _shots_dir: String = ""
var _force_ruined: bool = false
var _dev_items: Array[Button] = []
var _dev_shown: bool = false


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots_dir = arg.trim_prefix("--shots=")
		elif arg == "--ruined":
			_force_ruined = true
		elif arg.begins_with("--autotest=") or arg.begins_with("--evening-fight-test="):
			# The exported game cannot be started on another scene; this is how its game tests run.
			get_tree().change_scene_to_file.call_deferred(App.CLUBHOUSE_SCENE)
			return
		elif arg.begins_with("--net-test="):
			# Two or more copies of the game play together from code (`NetAutotest`).
			# With --net-mode=menu they go through this menu and the arrival, as people do.
			if get_tree().root.has_node("NetAutotest"):
				continue
			NetAutotest.begin.call_deferred(get_tree())
			if not OS.get_cmdline_user_args().has("--net-mode=menu"):
				return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	App.set_ui_base()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_backdrop()
	_build_menu()
	_build_settings()
	_build_credits()
	_build_lobby()
	_build_quality_offer()
	if _shots_dir.is_empty() and not App.testing and QualitySettings.offer_due():
		_show_quality_offer.call_deferred(true)
	get_window().size_changed.connect(_fit_view)
	_fit_view.call_deferred()
	_first_item.grab_focus.call_deferred()
	if not _shots_dir.is_empty():
		_take_shots.call_deferred()
	elif arrival != null:
		# The game scene loads in the background while the menu waits.
		_game_requested = ResourceLoader.load_threaded_request(App.CLUBHOUSE_SCENE) == OK


func _process(delta: float) -> void:
	if _camera == null:
		return
	# A slow drift, so the night breathes behind the menu.
	if drift:
		_time += delta
	var eye: Vector3 = view_eye + Vector3(sin(_time * 0.11) * DRIFT_EYE.x, sin(_time * 0.07 + 1.0) * DRIFT_EYE.y, cos(_time * 0.09) * DRIFT_EYE.z)
	var target: Vector3 = view_target + Vector3(sin(_time * 0.05) * DRIFT_AIM, 0.0, 0.0)
	if _arriving:
		# The arrival moves the camera now; it starts from this view.
		arrival.menu_eye = eye
		arrival.menu_target = target
		return
	_camera.look_at_from_position(eye, target)


## Puts the camera on another view (for a look check of candidate views).
func set_view(eye: Vector3, target: Vector3, fov: float) -> void:
	view_eye = eye
	view_target = target
	if _camera != null:
		_camera.fov = fov


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_TAB:
			if not _arriving and _menu != null and _menu.visible and not _settings_layer.visible and not _credits_layer.visible \
					and not _lobby_layer.visible and not _offer_layer.visible:
				toggle_dev_menu()
				get_viewport().set_input_as_handled()


func toggle_dev_menu() -> void:
	_dev_shown = not _dev_shown
	for item: Button in _dev_items:
		if is_instance_valid(item):
			item.visible = _dev_shown


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _offer_layer.visible:
		_answer_quality_offer(false)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and _settings_layer.visible:
		_show_settings(false)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and _lobby_layer.visible:
		_lobby.back()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and _credits_layer.visible:
		_show_credits(false)
		get_viewport().set_input_as_handled()


func _build_backdrop() -> void:
	var black: ColorRect = ColorRect.new()
	black.color = Color(0.03, 0.025, 0.02)
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	if ClubhouseRoom.assets_available():
		_container = SubViewportContainer.new()
		_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_container)
		_world = SubViewport.new()
		_world.own_world_3d = true
		_world.audio_listener_enable_3d = true      # off by default in a SubViewport: the arrival's 3D sounds would be silent
		_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_container.add_child(_world)
		_room = ClubhouseRoom.new()
		_room.name = "Room"
		_world.add_child(_room)
		_camera = Camera3D.new()
		_camera.near = 0.05
		_world.add_child(_camera)
		if FinaleArena.assets_available():
			_arena = FinaleArena.new()
			_arena.name = "Arena"
			_arena.gate_open = false
			_world.add_child(_arena)
			_arena.setup(_room)
			# Nobody is here yet: the clubhouse waits dark in the wind and the snow.
			night = YardNight.new()
			night.name = "Night"
			_world.add_child(night)
			night.setup(_room, _arena)
			if EveningStart.ruined or _force_ruined:
				night.set_ruined(_world)
			else:
				night.set_waiting()
			# The one who comes: the player's character, as dressed in Šatní skříň.
			arrival = ArrivalScene.new()
			arrival.name = "Arrival"
			_world.add_child(arrival)
			arrival.setup(_room, _arena, night, _camera, CharacterStore.load_character())
			arrival.finished.connect(_on_arrived)
			_camera.fov = VIEW_FOV
			_camera.far = VIEW_FAR
		else:
			_room.set_fire_level(FIRE_LEVEL)
			view_eye = INSIDE_EYE
			view_target = INSIDE_TARGET
			_camera.fov = INSIDE_FOV
			_camera.far = 40.0
		_audio = MenuAudio.new()
		_audio.name = "Audio"
		_world.add_child(_audio)
		_audio.setup(arrival, night)
		_camera.look_at_from_position(view_eye, view_target)
		_camera.current = true
		QualitySettings.apply(QualitySettings.load_preset(), _world, _room.environment)

	# Darkness on the menu's side and along the bottom edge keeps the text readable over any view.
	_menu_shades.append(_shade(Vector2(0.0, 0.5), Vector2(0.62, 0.5), 0.86))
	_menu_shades.append(_shade(Vector2(0.5, 1.0), Vector2(0.5, 0.55), 0.55))
	for shade: CanvasItem in _menu_shades:
		add_child(shade)


func _shade(from: Vector2, to: Vector2, strength: float) -> TextureRect:
	var gradient: Gradient = Gradient.new()
	gradient.set_color(0, Color(0.02, 0.015, 0.012, strength))
	gradient.set_color(1, Color(0.02, 0.015, 0.012, 0.0))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = from
	texture.fill_to = to
	texture.width = 256
	texture.height = 256
	var rect: TextureRect = TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _build_menu() -> void:
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 4)
	_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_menu.offset_left = MENU_LEFT
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_menu)

	var title: Label = Label.new()
	title.text = "KLUBOVNA"
	title.add_theme_font_override("font", UiKit.title_font(10))
	title.add_theme_font_size_override("font_size", 104)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.95))
	title.add_theme_color_override("font_outline_color", Color(UiKit.COL_NEON, 0.45))
	title.add_theme_constant_override("outline_size", 7)
	title.add_theme_color_override("font_shadow_color", Color(UiKit.COL_NEON, 0.16))
	title.add_theme_constant_override("shadow_outline_size", 44)
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	_menu.add_child(title)

	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 44.0
	_menu.add_child(gap)

	_first_item = UiKit.menu_item("Nový večer", _play)
	_menu.add_child(_first_item)
	_menu.add_child(UiKit.menu_item("Hra po síti", func() -> void: _show_lobby(true)))
	# Secret test shortcuts: hidden by default, toggled silently with Tab.
	_dev_items.clear()
	_dev_shown = false
	var turn_btn: Button = UiKit.menu_item("Konec večera", func() -> void:
		EveningStart.ruined = false
		if night != null:
			night.clear_ruined()
		EveningStart.mode = EveningStart.Mode.TURN
		App.go_to(App.CLUBHOUSE_SCENE))
	turn_btn.visible = false
	_menu.add_child(turn_btn)
	_dev_items.append(turn_btn)
	var range_btn: Button = UiKit.menu_item("Střelnice", func() -> void:
		EveningStart.ruined = false
		if night != null:
			night.clear_ruined()
		EveningStart.mode = EveningStart.Mode.RANGE
		EveningStart.range_no_grab = false
		App.go_to(App.CLUBHOUSE_SCENE))
	range_btn.visible = false
	_menu.add_child(range_btn)
	_dev_items.append(range_btn)
	_menu.add_child(UiKit.menu_item("Šatní skříň", func() -> void: App.go_to(App.CREATOR_SCENE)))
	_menu.add_child(UiKit.menu_item("Nastavení", func() -> void: _show_settings(true)))
	_menu.add_child(UiKit.menu_item("Autoři", func() -> void: _show_credits(true)))
	_menu.add_child(UiKit.menu_item("Ukončit hru", App.quit_game))

	var version: Label = Label.new()
	version.text = VERSION_TEXT
	version.add_theme_font_size_override("font_size", 16)
	version.add_theme_color_override("font_color", Color(UiKit.COL_TEXT_DIM, 0.7))
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version.offset_left = MENU_LEFT + 26.0
	version.offset_bottom = -44.0
	version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(version)
	_menu_shades.append(version)


func _build_settings() -> void:
	_settings_layer = Control.new()
	_settings_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_layer.visible = false
	add_child(_settings_layer)
	_settings_layer.add_child(UiKit.blur_backdrop(0.5))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_layer.add_child(center)
	_settings = SettingsPanel.new()
	_settings.closed.connect(func() -> void: _show_settings(false))
	_settings.quality_changed.connect(_on_quality_changed)
	center.add_child(_settings)


## The one-time offer of the lighter picture on a machine without a dedicated graphics card (`QualitySettings.offer_due`).
func _build_quality_offer() -> void:
	_offer_layer = Control.new()
	_offer_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_offer_layer.visible = false
	add_child(_offer_layer)
	_offer_layer.add_child(UiKit.blur_backdrop(0.5))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_offer_layer.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.panel_style())
	center.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	panel.add_child(column)
	var text: Label = Label.new()
	text.text = QualitySettings.OFFER_TEXT
	text.add_theme_font_size_override("font_size", 24)
	column.add_child(text)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 16)
	column.add_child(buttons)
	var keep: Button = UiKit.button(QualitySettings.OFFER_KEEP, func() -> void: _answer_quality_offer(false))
	keep.custom_minimum_size.x = 210.0
	buttons.add_child(keep)
	_offer_take = UiKit.button(QualitySettings.OFFER_TAKE, func() -> void: _answer_quality_offer(true), true)
	_offer_take.custom_minimum_size.x = 260.0
	buttons.add_child(_offer_take)


func _show_quality_offer(open: bool) -> void:
	_offer_layer.visible = open
	_menu.visible = not open
	if open:
		_offer_take.grab_focus()
	else:
		_first_item.grab_focus()


## Either answer ends the offer for good; "take" also saves and shows the lighter preset.
func _answer_quality_offer(take: bool) -> void:
	if _shots_dir.is_empty():
		QualitySettings.mark_offered()
		if take:
			QualitySettings.save_preset(QualitySettings.OFFERED_PRESET)
	if take:
		_on_quality_changed(int(QualitySettings.OFFERED_PRESET))
	_show_quality_offer(false)


func _build_credits() -> void:
	_credits_layer = Control.new()
	_credits_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_credits_layer.visible = false
	add_child(_credits_layer)
	_credits_layer.add_child(UiKit.blur_backdrop(0.5))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_credits_layer.add_child(center)
	_credits = CreditsPanel.new()
	_credits.closed.connect(func() -> void: _show_credits(false))
	center.add_child(_credits)


## "Hra po síti": the players meet here, then everybody goes into the same evening.
func _build_lobby() -> void:
	_lobby_layer = Control.new()
	_lobby_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lobby_layer.visible = false
	add_child(_lobby_layer)
	_lobby_layer.add_child(UiKit.blur_backdrop(0.5))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lobby_layer.add_child(center)
	_lobby = NetLobby.new()
	_lobby.closed.connect(func() -> void: _show_lobby(false))
	center.add_child(_lobby)
	Net.game_starting.connect(_on_net_game_starting)
	if not NetLobby.last_words.is_empty():
		_show_lobby.call_deferred(true)


func _show_lobby(open: bool) -> void:
	if open and _shots_dir.is_empty() and CharacterStore.load_character() == null and CharacterCatalog.load_default() != null:
		App.go_to(App.CREATOR_SCENE)        # a new player makes a character first, as before "Nový večer"
		return
	_lobby_layer.visible = open
	_menu.visible = not open
	if open:
		_lobby.focus_first()
	else:
		_first_item.grab_focus()


## The one who created the game started it: the arrival plays on every computer, or the end of the evening loads.
func _on_net_game_starting(mode: int) -> void:
	_lobby_layer.visible = false
	_menu.visible = true
	EveningStart.ruined = false
	_force_ruined = false
	if night != null:
		night.clear_ruined()
		night.set_waiting()
	if mode == EveningStart.Mode.ARRIVED and arrival != null:
		_start_arrival()
		return
	EveningStart.mode = mode as EveningStart.Mode
	App.go_to(App.CLUBHOUSE_SCENE)


func _show_credits(open: bool) -> void:
	_credits_layer.visible = open
	_menu.visible = not open
	if open:
		_credits.focus_back()
	else:
		_first_item.grab_focus()


## "Nový večer". A new player makes a character first (the creator leads back here); then the character arrives at the
## clubhouse (`ArrivalScene`) and the evening starts where the arrival ends.
func _play() -> void:
	if _arriving:
		return
	if EveningStart.ruined or _force_ruined:
		EveningStart.ruined = false
		_force_ruined = false
		if night != null:
			night.clear_ruined()
			night.set_waiting()
	var has_character: bool = CharacterStore.load_character() != null
	if not has_character and CharacterCatalog.load_default() != null:
		App.go_to(App.CREATOR_SCENE)
	elif arrival != null:
		_start_arrival()
	else:
		App.go_to(App.CLUBHOUSE_SCENE)


func _start_arrival() -> void:
	_arriving = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	for item: Node in _menu.get_children():
		var button: Button = item as Button
		if button != null:
			# Out of use, but looking as it did: a disabled, hovered or pressed button would change colour for a
			# moment before the fade (the brown flash the user saw).
			button.release_focus()
			button.focus_mode = Control.FOCUS_NONE
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var plain: StyleBox = button.get_theme_stylebox("normal")
			for look: String in ["hover", "pressed", "focus", "hover_pressed"]:
				button.add_theme_stylebox_override(look, plain)
			var ink: Color = button.get_theme_color("font_color")
			for look: String in ["font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				button.add_theme_color_override(look, ink)
	# The menu and the darkness behind it fade in one move, so the yard opens up for the walk.
	var fade: Tween = create_tween().set_parallel(true)
	fade.tween_property(_menu, "modulate:a", 0.0, MENU_FADE_SEC).set_trans(Tween.TRANS_SINE)
	for shade: CanvasItem in _menu_shades:
		fade.tween_property(shade, "modulate:a", 0.0, SHADE_FADE_SEC).set_trans(Tween.TRANS_SINE)
	_audio.begin_arrival()
	var hold: HoldSkip = HoldSkip.new()
	hold.name = "HoldSkip"
	hold.skipped.connect(arrival.skip)
	add_child(hold)
	arrival.start()


## The arrival is over: the evening starts in the game scene, with the player where the arrival left the view.
func _on_arrived(skipped: bool) -> void:
	EveningStart.mode = EveningStart.Mode.ARRIVED
	EveningStart.stand_at = arrival.stand_point()
	EveningStart.look_at = arrival.look_point()
	if skipped:
		# The view jumps, so the change goes behind the usual fade.
		App.go_to(App.CLUBHOUSE_SCENE)
		return
	# Both scenes show the same room from the same eye, so the change is a cut with nothing to see.
	var next: PackedScene = null
	if _game_requested:
		next = ResourceLoader.load_threaded_get(App.CLUBHOUSE_SCENE) as PackedScene
	if next == null:
		next = load(App.CLUBHOUSE_SCENE) as PackedScene
	_hand_over.call_deferred(next)


## Puts the game scene in this one's place. This scene stays until the game has built itself, so the room's model and
## lightmaps are not dropped and loaded again in between (the change would stand still for seconds).
func _hand_over(next: PackedScene) -> void:
	var tree: SceneTree = get_tree()
	var game: Node = next.instantiate()
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()


func _show_settings(open: bool) -> void:
	_settings_layer.visible = open
	_menu.visible = not open
	if open:
		_settings.focus_back()
	else:
		_first_item.grab_focus()


func _on_quality_changed(preset: int) -> void:
	if _room != null:
		QualitySettings.apply(preset as QualitySettings.Preset, _world, _room.environment)


func _fit_view() -> void:
	if _container != null:
		UiKit.fit_native(_container, _world)


func _take_shots() -> void:
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	await get_tree().create_timer(1.6).timeout
	await _save_shot("title.png")
	# The menu sounds: the camera's viewport hears 3D sounds, the tune plays and the wind has come up.
	if _audio != null and not (_world.audio_listener_enable_3d and _audio.tune_playing() and _audio.wind_volume_db() > MenuAudio.SILENT_DB + 10.0):
		print("TITLE_FAIL the menu sounds: listener %s, tune %s, wind %.1f dB" % [_world.audio_listener_enable_3d, _audio.tune_playing(), _audio.wind_volume_db()])
		get_tree().quit(1)
		return
	_show_settings(true)
	await _save_shot("title_settings.png")
	_show_settings(false)
	# The one-time offer of the lighter picture: when it is due, how it looks, and that taking it shows that preset
	# (nothing is saved in this mode).
	var offer_problems: PackedStringArray = PackedStringArray()
	for case: Array in [
			[false, {"quality": "MEDIUM"}, true], [false, {"quality": "HIGH"}, true], [false, {"quality": "LOW"}, false],
			[false, {"quality": "SAVER"}, false], [false, {}, false], [true, {"quality": "HIGH"}, false],
			[false, {"quality": "MEDIUM", QualitySettings.KEY_OFFERED: true}, false]]:
		if QualitySettings.offer_due_for(case[0], case[1]) != bool(case[2]):
			offer_problems.append("card %s, settings %s: the offer is %s" % [case[0], case[1], not bool(case[2])])
	_show_quality_offer(true)
	await _save_shot("title_quality_offer.png")
	if _menu.visible or not _offer_take.has_focus():
		offer_problems.append("the offer does not take the menu's place and the focus")
	QualitySettings.apply(QualitySettings.Preset.HIGH, _world, _room.environment)
	_answer_quality_offer(true)
	if _offer_layer.visible or not _menu.visible or _world.msaa_3d != Viewport.MSAA_DISABLED:
		offer_problems.append("taking the offer does not close it and show the preset Nízká (msaa %d)" % _world.msaa_3d)
	QualitySettings.apply(QualitySettings.load_preset(), _world, _room.environment)
	if offer_problems.size() > 0:
		print("TITLE_FAIL the quality offer: %s" % "; ".join(offer_problems))
		get_tree().quit(1)
		return
	_show_lobby(true)
	await _save_shot("title_net.png")
	_lobby.host_game()
	await _save_shot("title_net_room.png")
	Net.leave()
	_show_lobby(false)
	# The credits name every piece on the records and its licence (CC BY asks for it).
	_show_credits(true)
	await _save_shot("title_credits.png")
	var shown: String = _credits.text()
	_show_credits(false)
	var missing: PackedStringArray = PackedStringArray()
	for line: String in VinylRecords.credits():
		if not shown.contains(line):
			missing.append(line)
	if missing.size() > 0 or VinylRecords.credits().size() != 7:
		print("TITLE_FAIL the credits sheet lacks: %s" % "; ".join(missing))
		get_tree().quit(1)
		return
	# To the whole screen and back, the way the settings sheet does it (nothing is saved in this mode).
	var window: Window = get_window()
	var windowed_size: Vector2i = window.size
	GameSettings.set_value(GameSettings.KEY_FULLSCREEN, true)
	GameSettings.apply_window(window)
	await get_tree().create_timer(1.0).timeout
	await _save_shot("title_fullscreen.png")
	var went_full: bool = window.mode == Window.MODE_FULLSCREEN and _world != null and _world.size == window.size
	print("TITLE_FULLSCREEN window %s, 3D view %s" % [window.size, _world.size if _world != null else Vector2i.ZERO])
	GameSettings.set_value(GameSettings.KEY_FULLSCREEN, false)
	GameSettings.apply_window(window)
	await get_tree().create_timer(0.6).timeout
	if not went_full or window.mode != Window.MODE_WINDOWED:
		print("TITLE_FAIL full screen and back: mode %d, window %s (was %s)" % [window.mode, window.size, windowed_size])
		get_tree().quit(1)
		return
	print("TITLE_OK")
	get_tree().quit(0)


func _save_shot(file_name: String) -> void:
	for _i: int in range(4):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots_dir.path_join(file_name))
