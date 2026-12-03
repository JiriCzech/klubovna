extends Control
## The clubhouse as a place to walk around in: the room, the loose props, one local player.
##
##   godot --path godot res://scenes/game/clubhouse.tscn
##   ... -- --autotest=<dir>   plays through walking, carrying, the stove, the vase, the curtains and
##                             sitting from code, saves screenshots, prints GAME_OK / GAME_FAIL
##
## Who decides what:
## - `ClubhouseState` holds the world state and the rules (the authority).
## - This scene turns the local player's keys and mouse into intents, and shows what the state says.
## - `PlayerController` and `PropBody` are bodies; they follow.
##
## The 3D world renders into a SubViewport, so the test always renders 1920 x 1080.

const TEST_SIZE: Vector2i = Vector2i(1920, 1080)
const CREATOR_SCENE: String = "res://scenes/creator/character_creator.tscn"
const LOCAL_PARTICIPANT: int = 1
const LOOK_SPEED: float = 0.0024
const THROW_SPEED: float = 6.5
const CURTAIN_SEC: float = 0.9
const HINT_SEC: float = 12.0
const VERB_INTERACT: StringName = &"interact"
const VERB_PRIMARY: StringName = &"primary"
const VERB_SECONDARY: StringName = &"secondary"
const VERB_INFO: StringName = &"info"
const VERB_KEYS: Dictionary[StringName, String] = {VERB_INTERACT: "E", VERB_PRIMARY: "LTM", VERB_SECONDARY: "PTM"}
const RELEASE_DROP: StringName = &"drop"
const SHARD_MASS: float = 0.05

var _container: SubViewportContainer = null
var _world: SubViewport = null
var _room: ClubhouseRoom = null
var _state: ClubhouseState = null
var _player: PlayerController = null
var _participants: Dictionary[int, PlayerController] = {}
var _props: Dictionary[String, PropBody] = {}
var _prop_holder: Node3D = null
var _shards: Array[RigidBody3D] = []
var _curtain_amount: float = 0.0
var _quality: QualitySettings.Preset = QualitySettings.DEFAULT_PRESET

var _crosshair: Control = null
var _prompt: Label = null
var _hint: Label = null
var _menu: Control = null
var _quality_button: Button = null
var _hint_left: float = HINT_SEC
var _autotest_dir: String = ""


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--autotest="):
			_autotest_dir = arg.trim_prefix("--autotest=")
	_build_world()
	if _room.data.is_empty():
		print("GAME_FAIL room assets are missing")
		get_tree().quit(1)
		return
	_build_play()
	_build_hud()
	var testing: bool = not _autotest_dir.is_empty()
	_quality = QualitySettings.Preset.HIGH if testing else QualitySettings.load_preset()
	QualitySettings.apply(_quality, _world, _room.environment)
	if testing:
		_container.stretch = false
		_world.size = TEST_SIZE
		_fit_test_view()
		_hint.visible = false
		_room.fire_flicker_enabled = false
		_run_autotest.call_deferred()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# --------------------------------------------------------------------------------------------
# Building the scene
# --------------------------------------------------------------------------------------------

func _build_world() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_container)
	_world = SubViewport.new()
	_world.own_world_3d = true
	_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_container.add_child(_world)
	_room = ClubhouseRoom.new()
	_room.name = "Room"
	_room.spawn_static_props = false
	_world.add_child(_room)


func _build_play() -> void:
	_room.build_collision()
	_room.set_fire_level(0.0)
	_state = ClubhouseState.new()
	_state.prop_picked.connect(_on_prop_picked)
	_state.prop_released.connect(_on_prop_released)
	_state.prop_broke.connect(_on_prop_broke)
	_state.seat_taken.connect(_on_seat_taken)
	_state.seat_left.connect(_on_seat_left)

	_prop_holder = Node3D.new()
	_prop_holder.name = "Props"
	_world.add_child(_prop_holder)
	for definition: Dictionary in _room.prop_definitions():
		var body: PropBody = PropBody.create(definition, _room)
		_prop_holder.add_child(body)
		body.broke.connect(_on_body_broke)
		body.pulled_away.connect(_on_body_pulled_away)
		_props[body.prop_id] = body
		_state.register_prop(body.prop_id, body.kind)

	var zones: Node3D = Node3D.new()
	zones.name = "Zones"
	_world.add_child(zones)
	var stove: Dictionary = _room.data.get("stove", {})
	if not stove.is_empty():
		var front: Vector3 = ClubhouseRoom._vec(stove["front"])
		var box: Array = stove["size"]
		zones.add_child(InteractZone.create(InteractZone.KIND_STOVE, "", Vector3(float(box[0]), float(box[1]), float(box[2])),
				Transform3D(Basis(Vector3.UP, atan2(front.x, front.z)), ClubhouseRoom._vec(stove["position"]))))
	var window: Dictionary = _room.data.get("window", {})
	if not window.is_empty():
		var normal: Vector3 = ClubhouseRoom._vec(window["normal"])
		zones.add_child(InteractZone.create(InteractZone.KIND_CURTAINS, "", Vector3(float(window["width"]) + 1.0, float(window["height"]) + 0.7, 0.36),
				Transform3D(Basis(Vector3.UP, atan2(normal.x, normal.z)), ClubhouseRoom._vec(window["center"]) + normal * 0.14)))
	for seat_id: String in _room.seat_ids():
		var seat: Transform3D = _room.seat_transform(seat_id)
		zones.add_child(InteractZone.create(InteractZone.KIND_SEAT, seat_id, Vector3(0.5, 0.95, 0.5),
				Transform3D(seat.basis, seat.origin + Vector3.UP * 0.475)))
		_state.register_seat(seat_id)

	_player = PlayerController.new()
	_player.name = "Player"
	_player.participant_id = LOCAL_PARTICIPANT
	var saved: CharacterAppearance = CharacterStore.load_character() if _autotest_dir.is_empty() else null
	_player.appearance = saved if saved != null else CharacterAppearance.new()
	_world.add_child(_player)
	var spawn: Transform3D = _room.spawn_transform()
	_player.place_at(spawn.origin, spawn.basis.z)
	_participants[_player.participant_id] = _player


func _build_hud() -> void:
	_crosshair = Panel.new()
	var dot: StyleBoxFlat = StyleBoxFlat.new()
	dot.bg_color = Color(1.0, 1.0, 1.0, 0.85)
	dot.set_corner_radius_all(3)
	_crosshair.add_theme_stylebox_override("panel", dot)
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.size = Vector2(6.0, 6.0)
	_crosshair.position = -_crosshair.size * 0.5
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair)

	_prompt = _make_label(20)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt.offset_bottom = -150.0
	add_child(_prompt)

	_hint = _make_label(15)
	_hint.text = "WASD chůze · Shift běh · V pohled · Esc nabídka"
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -24.0
	add_child(_hint)

	_menu = ColorRect.new()
	(_menu as ColorRect).color = Color(0.0, 0.0, 0.0, 0.45)
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.visible = false
	add_child(_menu)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.11, 0.09, 0.08, 0.96)
	panel_style.set_corner_radius_all(12)
	panel_style.set_content_margin_all(22.0)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size.x = 300.0
	panel.add_child(column)
	var title: Label = Label.new()
	title.text = "Klubovna"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	column.add_child(title)
	column.add_child(_make_button("Pokračovat", func() -> void: _set_menu_open(false)))
	_quality_button = _make_button("", _cycle_quality)
	column.add_child(_quality_button)
	column.add_child(_make_button("Upravit postavu", func() -> void: get_tree().change_scene_to_file(CREATOR_SCENE)))
	column.add_child(_make_button("Ukončit hru", func() -> void: get_tree().quit()))


func _make_label(font_size: int) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(text: String, pressed: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 44.0
	button.pressed.connect(pressed)
	return button


# --------------------------------------------------------------------------------------------
# Local input and the frame loop
# --------------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _player == null or not _autotest_dir.is_empty():
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key: Key = (event as InputEventKey).physical_keycode
		if key == KEY_ESCAPE:
			_set_menu_open(not _menu.visible)
		elif _menu.visible:
			return
		elif key == KEY_E:
			_act(_player, VERB_INTERACT)
		elif key == KEY_V:
			_player.set_first_person(not _player.is_first_person())
		return
	if _menu.visible:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event
		_player.add_look(-motion.relative.x * LOOK_SPEED, -motion.relative.y * LOOK_SPEED)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		var button: MouseButton = (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_LEFT:
			_act(_player, VERB_PRIMARY)
		elif button == MOUSE_BUTTON_RIGHT:
			_act(_player, VERB_SECONDARY)


func _process(delta: float) -> void:
	if _state == null:
		return
	_state.tick(delta)
	var fire: float = _state.fire_level()
	if absf(fire - _room.get_fire_level()) > 0.002:
		_room.set_fire_level(fire)
	var curtain_target: float = 1.0 if _state.curtains_closed else 0.0
	if not is_equal_approx(_curtain_amount, curtain_target):
		_curtain_amount = move_toward(_curtain_amount, curtain_target, delta / CURTAIN_SEC)
		_room.set_curtains_closed(smoothstep(0.0, 1.0, _curtain_amount))

	if _autotest_dir.is_empty():
		var direction: Vector2 = Vector2.ZERO
		if not _menu.visible:
			direction.x = float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) \
					- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
			direction.y = float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)) \
					- float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
		_player.set_move(direction, Input.is_physical_key_pressed(KEY_SHIFT))
		if _hint.visible:
			_hint_left -= delta
			_hint.modulate.a = clampf(_hint_left, 0.0, 1.0)
			_hint.visible = _hint_left > 0.0
	_prompt.text = _prompt_text(_options(_player))


func _set_menu_open(open: bool) -> void:
	_menu.visible = open
	_crosshair.visible = not open
	_prompt.visible = not open
	_quality_button.text = "Kvalita: %s" % QualitySettings.label(_quality)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _cycle_quality() -> void:
	_quality = ((_quality + 1) % QualitySettings.Preset.size()) as QualitySettings.Preset
	QualitySettings.apply(_quality, _world, _room.environment)
	QualitySettings.save_preset(_quality)
	_quality_button.text = "Kvalita: %s" % QualitySettings.label(_quality)


# --------------------------------------------------------------------------------------------
# What a participant can do right now
# --------------------------------------------------------------------------------------------

## The actions open to a participant: verb -> {text, run}. `info` has a text only.
func _options(player: PlayerController) -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = {}
	var who: int = player.participant_id
	if not _state.seat_of(who).is_empty():
		out[VERB_INTERACT] = {"text": "Vstát", "run": func() -> void: _state.request_stand(who)}
		return out
	var target: Node = player.aim_target()
	var zone: InteractZone = target as InteractZone
	var held: String = _state.held_prop(who)
	if not held.is_empty():
		out[VERB_PRIMARY] = {"text": "Hodit", "run": func() -> void: _state.request_release(who, ClubhouseState.RELEASE_THROW)}
		out[VERB_SECONDARY] = {"text": "Položit", "run": func() -> void: _state.request_release(who, ClubhouseState.RELEASE_PUT)}
		if zone != null and zone.kind == InteractZone.KIND_STOVE and _state.prop_kind(held) == ClubhouseState.KIND_LOG:
			if _state.can_add_log(who):
				out[VERB_INTERACT] = {"text": "Přiložit", "run": func() -> void: _state.request_add_log(who)}
			else:
				out[VERB_INFO] = {"text": "Kamna jsou plná"}
		return out
	if target is PropBody:
		var prop: PropBody = target
		if _state.can_pick_up(who, prop.prop_id):
			out[VERB_PRIMARY] = {"text": "Vzít %s" % prop.label(), "run": func() -> void: _state.request_pick_up(who, prop.prop_id)}
	elif zone != null:
		match zone.kind:
			InteractZone.KIND_STOVE:
				if _state.stove_lit:
					out[VERB_INFO] = {"text": "Kamna hoří"}
				elif _state.can_light_stove():
					out[VERB_INTERACT] = {"text": "Zatopit", "run": func() -> void: _state.request_light_stove(who)}
				else:
					out[VERB_INFO] = {"text": "Do kamen chybí poleno"}
			InteractZone.KIND_CURTAINS:
				out[VERB_INTERACT] = {"text": "Roztáhnout závěsy" if _state.curtains_closed else "Zatáhnout závěsy",
						"run": func() -> void: _state.request_toggle_curtains(who)}
			InteractZone.KIND_SEAT:
				if _state.can_sit(who, zone.id):
					out[VERB_INTERACT] = {"text": "Sednout si", "run": func() -> void: _state.request_sit(who, zone.id)}
	return out


func _act(player: PlayerController, verb: StringName) -> bool:
	var option: Dictionary = _options(player).get(verb, {})
	if not option.has("run"):
		return false
	(option["run"] as Callable).call()
	return true


static func _prompt_text(options: Dictionary[StringName, Dictionary]) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for verb: StringName in [VERB_INTERACT, VERB_PRIMARY, VERB_SECONDARY]:
		if options.has(verb):
			parts.append("[%s] %s" % [VERB_KEYS[verb], options[verb]["text"]])
	if options.has(VERB_INFO):
		parts.append(String(options[VERB_INFO]["text"]))
	return "    ".join(parts)


# --------------------------------------------------------------------------------------------
# Showing what the state decided
# --------------------------------------------------------------------------------------------

func _on_prop_picked(prop_id: String, participant: int) -> void:
	var body: PropBody = _props.get(prop_id)
	var player: PlayerController = _participants.get(participant)
	if body == null or player == null:
		return
	body.start_carry(player.hands(), player)
	player.set_aim_exclusions([body.get_rid()])


func _on_prop_released(prop_id: String, participant: int, how: StringName) -> void:
	var body: PropBody = _props.get(prop_id)
	var player: PlayerController = _participants.get(participant)
	if body == null or player == null:
		return
	match how:
		ClubhouseState.RELEASE_THROW:
			body.stop_carry(player.view_direction() * THROW_SPEED + player.velocity)
		ClubhouseState.RELEASE_PUT:
			# Stand it on the surface the participant looks at; with no surface in reach it just drops.
			var hit: Dictionary = player.aim_hit(false)
			if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.7:
				var towards_player: Vector3 = -player.view_direction()
				body.put_on(hit["position"], atan2(towards_player.x, towards_player.z))
			else:
				body.stop_carry(player.velocity * 0.5)
		ClubhouseState.RELEASE_BURN:
			body.stop_carry(Vector3.ZERO)
			_props.erase(prop_id)
			body.queue_free()
		_:
			body.stop_carry(player.velocity * 0.5)
	player.set_aim_exclusions([])


func _on_body_broke(body: PropBody, _impact_speed: float) -> void:
	_state.report_broken(body.prop_id)


func _on_body_pulled_away(body: PropBody) -> void:
	for participant: int in _participants:
		if _state.held_prop(participant) == body.prop_id:
			_state.request_release(participant, RELEASE_DROP)


func _on_prop_broke(prop_id: String) -> void:
	var body: PropBody = _props.get(prop_id)
	if body == null:
		return
	_props.erase(prop_id)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(prop_id)
	for mesh_name: String in body.mesh_names:
		var visual: MeshInstance3D = _room.make_prop_visual(mesh_name)
		if visual == null:
			continue
		var shard: RigidBody3D = RigidBody3D.new()
		shard.name = "%s_shard_%d" % [prop_id, _shards.size()]
		shard.mass = SHARD_MASS
		shard.collision_layer = ClubhouseRoom.PHYSICS_PROPS
		shard.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS | ClubhouseRoom.PHYSICS_PLAYER
		shard.angular_damp = 0.8
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.shape = visual.mesh.create_convex_shape(true, false)
		shard.add_child(shape)
		shard.add_child(visual)
		_prop_holder.add_child(shard)
		shard.global_transform = body.global_transform
		# Pieces fly apart from the middle of the vase.
		var local_center: Vector3 = visual.mesh.get_aabb().get_center()
		shard.set_meta(&"center", local_center)
		var outward: Vector3 = body.global_basis * Vector3(local_center.x, 0.0, local_center.z)
		outward = outward.normalized() if outward.length() > 0.001 else Vector3.UP
		shard.linear_velocity = body.linear_velocity * 0.5 + outward * rng.randf_range(0.6, 1.8) + Vector3.UP * rng.randf_range(0.2, 1.2)
		shard.angular_velocity = Vector3(rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0))
		_shards.append(shard)
	body.queue_free()


func _on_seat_taken(seat_id: String, participant: int) -> void:
	var player: PlayerController = _participants.get(participant)
	if player != null:
		player.sit(_room.seat_transform(seat_id), _room.table_center().y)


func _on_seat_left(_seat_id: String, participant: int) -> void:
	var player: PlayerController = _participants.get(participant)
	if player != null:
		player.stand()


# --------------------------------------------------------------------------------------------
# Autotest
# --------------------------------------------------------------------------------------------

func _fit_test_view() -> void:
	var window_size: Vector2 = Vector2(get_window().size)
	var factor: float = minf(window_size.x / float(TEST_SIZE.x), window_size.y / float(TEST_SIZE.y))
	_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_container.size = Vector2(TEST_SIZE)
	_container.scale = Vector2(factor, factor)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().process_frame


func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout


func _physics_frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


## Saves the 3D view in Full HD and, with `with_hud`, the whole window (crosshair and prompt) as `<name>_hud.png`.
func _shot(shot_name: String, with_hud: bool = false) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	_world.get_texture().get_image().save_png(_autotest_dir.path_join("%s.png" % shot_name))
	if with_hud:
		get_viewport().get_texture().get_image().save_png(_autotest_dir.path_join("%s_hud.png" % shot_name))


## Stand the player at `distance` from `target` on the side of `from_direction` and look at the target.
func _stand_and_look(target: Vector3, from_direction: Vector3, distance: float) -> void:
	var flat: Vector3 = Vector3(from_direction.x, 0.0, from_direction.z).normalized()
	_move_player(Vector3(target.x, 0.0, target.z) + flat * distance, -flat)
	await _physics_frames(3)
	_player.look_at_point(target)
	_bring_carried()
	await _physics_frames(3)


## Test helper: put the player somewhere else; what they carry comes along instead of being torn from their hands.
func _move_player(floor_point: Vector3, facing: Vector3) -> void:
	_player.place_at(floor_point, facing)
	_bring_carried()


func _bring_carried() -> void:
	var held: PropBody = _props.get(_state.held_prop(_player.participant_id))
	if held != null:
		held.global_position = _player.hands().global_position
		held.linear_velocity = Vector3.ZERO


func _lowest_hand_bone(rig: CharacterRig) -> float:
	var skeleton: Skeleton3D = rig.get_skeleton()
	var measured: Array[float] = []
	var measure: Callable = func() -> void:
		var lowest: float = INF
		for bone: int in range(skeleton.get_bone_count()):
			var bone_name: String = skeleton.get_bone_name(bone)
			var is_hand: bool = false
			for part: String in ["Hand", "Thumb", "Index", "Middle", "Ring", "Little"]:
				is_hand = is_hand or bone_name.contains(part)
			if is_hand:
				lowest = minf(lowest, (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin.y)
		measured.append(lowest)
	skeleton.skeleton_updated.connect(measure, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if not measured.is_empty():
			break
		await get_tree().process_frame
	if skeleton.skeleton_updated.is_connected(measure):
		skeleton.skeleton_updated.disconnect(measure)
	return measured[0] if not measured.is_empty() else INF


func _run_autotest() -> void:
	DirAccess.make_dir_recursive_absolute(_autotest_dir)
	var problems: PackedStringArray = PackedStringArray()
	var report: Dictionary = {}
	var who: int = _player.participant_id
	var room_size: Dictionary = _room.data["room"]
	var half_x: float = float(room_size["half_x"])
	var half_z: float = float(room_size["half_z"])
	if _room.missing_materials.size() > 0:
		problems.append("room materials without a look entry: %s" % ", ".join(_room.missing_materials))
	if not _player.rig.is_modular() or _player.rig.get_skeleton() == null:
		problems.append("the player character was not assembled")
	var rest: Dictionary[String, Vector3] = {}
	for prop_id: String in _props:
		rest[prop_id] = _props[prop_id].global_position
	await _seconds(1.0)

	# 1. Spawn, first person.
	if absf(_player.global_position.y) > 0.05:
		problems.append("the player does not stand on the floor (y = %.3f)" % _player.global_position.y)
	await _shot("01_spawn_first_person", true)

	# 2. Walk forward, then into a wall: the player moves and stays inside the room.
	var start: Vector3 = _player.global_position
	_player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.0)
	_player.set_move(Vector2.ZERO)
	await _physics_frames(10)
	var walked: float = (_player.global_position - start).length()
	report["walked_m"] = snappedf(walked, 0.01)
	if walked < 1.2 or walked > 3.0:
		problems.append("walking 1 s moved the player %.2f m" % walked)
	await _shot("02_walking_view")
	_player.place_at(Vector3(-half_x + 1.0, 0.0, 2.6), Vector3(-1.0, 0.0, 0.0))
	_player.set_move(Vector2(0.0, 1.0), true)
	await _seconds(1.5)
	_player.set_move(Vector2.ZERO)
	var at_wall: Vector3 = _player.global_position
	report["at_wall_x"] = snappedf(at_wall.x, 0.01)
	if at_wall.x < -half_x + PlayerController.BODY_RADIUS - 0.03 or absf(at_wall.y) > 0.05:
		problems.append("the player got through the west wall (%.2f, %.2f)" % [at_wall.x, at_wall.y])

	# 3. Third person.
	var spawn: Transform3D = _room.spawn_transform()
	_player.place_at(spawn.origin + spawn.basis.z * 1.2, spawn.basis.z)
	_player.set_first_person(false)
	await _physics_frames(6)
	await _shot("03_third_person")
	_player.set_first_person(true)

	# 4. Take a log, put it into the stove, light the stove.
	var stove_position: Vector3 = ClubhouseRoom._vec(_room.data["stove"]["position"])
	var stove_front: Vector3 = ClubhouseRoom._vec(_room.data["stove"]["front"])
	var log_body: PropBody = _props.get("log_3")
	if log_body == null:
		problems.append("no log to pick up")
	else:
		await _stand_and_look(log_body.global_position, stove_front + Vector3(-0.4, 0.0, 0.0), 1.1)
		var aimed: Node = _player.aim_target()
		if aimed != log_body:
			problems.append("aiming at the top log hits %s" % (String(aimed.name) if aimed != null else "nothing"))
		await _shot("04_aim_at_log", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "log_3":
			problems.append("the log was not picked up")
		await _seconds(0.6)
		report["carry_gap_m"] = snappedf((log_body.global_position - _player.hands().global_position).length(), 0.001)
		if (log_body.global_position - _player.hands().global_position).length() > 0.12:
			problems.append("the carried log does not follow the hands")
		await _stand_and_look(stove_position, stove_front, 1.25)
		await _seconds(0.4)
		await _shot("05_log_at_stove", true)
		if not _act(_player, VERB_INTERACT) or _state.stove_logs() != 1 or _props.has("log_3"):
			problems.append("the log did not go into the stove")
		if _state.fire_level() > 0.0:
			problems.append("the stove burns before it was lit")
		if not _act(_player, VERB_INTERACT) or not _state.stove_lit:
			problems.append("the stove was not lit")
		await _seconds(ClubhouseState.FIRE_KINDLE_SEC + 0.5)
		report["fire_level"] = snappedf(_room.get_fire_level(), 0.01)
		if _room.get_fire_level() < 0.9:
			problems.append("the fire did not catch (level %.2f)" % _room.get_fire_level())
		await _shot("06_stove_lit", true)

	# 5. Take the vase and throw it at the floor: it breaks into shards.
	var vase: PropBody = _props.get("vase")
	if vase == null:
		problems.append("no vase")
	else:
		var shard_count: int = vase.mesh_names.size()
		await _stand_and_look(vase.global_position + Vector3.UP * 0.13, Vector3(1.0, 0.0, 0.0), 1.0)
		await _shot("07_aim_at_vase", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "vase":
			problems.append("the vase was not picked up")
		await _seconds(0.5)
		_move_player(Vector3(-1.2, 0.0, 2.3), Vector3(0.6, 0.0, -1.0))
		await _seconds(0.5)
		if not _state.prop_exists("vase"):
			problems.append("the vase broke while it was carried")
		_player.look_at_point(_player.eye_position() + Vector3(0.6, -0.55, -1.0))
		await _physics_frames(3)
		_act(_player, VERB_PRIMARY)
		await _seconds(1.6)
		report["shards"] = _shards.size()
		if _state.prop_exists("vase") or _shards.size() != shard_count:
			problems.append("the thrown vase did not break into %d shards (%d)" % [shard_count, _shards.size()])
		var escaped: int = 0
		for shard: RigidBody3D in _shards:
			var p: Vector3 = shard.global_transform * (shard.get_meta(&"center", Vector3.ZERO) as Vector3)
			if absf(p.x) > half_x or absf(p.z) > half_z or p.y < -0.05:
				escaped += 1
		if escaped > 0:
			problems.append("%d shards left the room" % escaped)
		if not _shards.is_empty():
			_player.look_at_point(_shards[0].global_transform * (_shards[0].get_meta(&"center", Vector3.ZERO) as Vector3))
		await _shot("08_vase_broken")

	# 6. Draw the curtains.
	var window: Dictionary = _room.data["window"]
	await _stand_and_look(ClubhouseRoom._vec(window["center"]), ClubhouseRoom._vec(window["normal"]), 1.7)
	await _shot("09_window_open", true)
	if not _act(_player, VERB_INTERACT) or not _state.curtains_closed:
		problems.append("the curtains were not drawn")
	await _seconds(CURTAIN_SEC + 0.3)
	report["curtains"] = snappedf(_room.get_curtains_closed(), 0.01)
	if _room.get_curtains_closed() < 0.99:
		problems.append("the curtains did not close (%.2f)" % _room.get_curtains_closed())
	await _shot("10_curtains_closed")

	# 7. Take the card game from the shelf and put it on the table.
	var cards: PropBody = _props.get("card_game")
	if cards == null:
		problems.append("no card game")
	else:
		await _stand_and_look(cards.global_position, Vector3(0.0, 0.0, 1.0), 1.0)
		await _shot("11_aim_at_cards", true)
		if not _act(_player, VERB_PRIMARY) or _state.held_prop(who) != "card_game":
			problems.append("the card game was not picked up")
		await _seconds(0.5)
		var table: Vector3 = _room.table_center()
		await _stand_and_look(table + Vector3(0.0, 0.0, 0.25), Vector3(0.0, 0.0, 1.0), 1.25)
		await _seconds(0.3)
		if not _act(_player, VERB_SECONDARY):
			problems.append("the card game could not be put down")
		await _seconds(1.0)
		var on_table: Vector3 = cards.global_position
		report["cards_height"] = snappedf(on_table.y - table.y, 0.001)
		if absf(on_table.y - table.y - cards.rest_offset) > 0.03 or Vector2(on_table.x - table.x, on_table.z - table.z).length() > 0.75:
			problems.append("the card game is not on the table (%.2f, %.2f, %.2f)" % [on_table.x, on_table.y, on_table.z])
		if cards.global_basis.y.y < 0.95:
			problems.append("the card game fell over on the table")
		await _shot("12_cards_on_table")

	# 8. Sit down at the table, look around, stand up.
	var seat: Transform3D = _room.seat_transform("south")
	await _stand_and_look(seat.origin + Vector3.UP * 0.5, -seat.basis.z, 1.2)
	await _shot("13_aim_at_chair", true)
	if not _act(_player, VERB_INTERACT) or _state.seat_of(who) != "south":
		problems.append("the player did not sit down")
	await _seconds(0.8)
	var hands: float = await _lowest_hand_bone(_player.rig) - _room.table_center().y
	report["seated_hands_above_table"] = snappedf(hands, 0.001)
	if hands < 0.006 or hands > 0.04:
		problems.append("seated hands are %.3f m above the table" % hands)
	await _shot("14_seated_first_person", true)
	_player.set_first_person(false)
	await _physics_frames(6)
	await _shot("15_seated_third_person")
	_player.set_first_person(true)
	if not _act(_player, VERB_INTERACT) or not _state.seat_of(who).is_empty() or _player.mode != PlayerController.Mode.ROAM:
		problems.append("the player did not stand up")
	await _physics_frames(10)
	if absf(_player.global_position.y) > 0.05:
		problems.append("after standing up the player is at y = %.3f" % _player.global_position.y)

	# 9. Props nobody touched are still where they started.
	var drift: float = 0.0
	var drifted: PackedStringArray = PackedStringArray()
	for prop_id: String in _props:
		if prop_id in ["log_3", "vase", "card_game"]:
			continue
		var moved: float = (_props[prop_id].global_position - rest[prop_id]).length()
		drift = maxf(drift, moved)
		if moved > 0.02:
			drifted.append("%s %.2f" % [prop_id, moved])
	report["untouched_prop_drift_m"] = snappedf(drift, 0.001)
	if drift > 0.02:
		problems.append("untouched props moved: %s" % ", ".join(drifted))

	# 10. Frame rate while walking around as the own character (each preset, Full HD).
	_player.place_at(spawn.origin + spawn.basis.z * 0.6, spawn.basis.z)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var fps: Dictionary = {}
	for preset: QualitySettings.Preset in [QualitySettings.Preset.SAVER, QualitySettings.Preset.LOW, QualitySettings.Preset.MEDIUM, QualitySettings.Preset.HIGH]:
		QualitySettings.apply(preset, _world, _room.environment)
		await _seconds(1.5)
		var frames_before: int = Engine.get_frames_drawn()
		var time_before: int = Time.get_ticks_usec()
		await _seconds(2.5)
		fps[QualitySettings.label(preset)] = snappedf(float(Engine.get_frames_drawn() - frames_before) * 1000000.0 / float(Time.get_ticks_usec() - time_before), 0.1)
	report["fps"] = fps

	print("GAME_REPORT %s" % JSON.stringify(report))
	print("GAME_OK" if problems.is_empty() else "GAME_FAIL %s" % "; ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)
