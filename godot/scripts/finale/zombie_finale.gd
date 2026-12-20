class_name ZombieFinale
extends Control
## The zombie finale ("Konec večera"): the end of the evening in the clubhouse, the pistol, the door, and the night
## outside that nobody survives. A scene of its own (`scenes/finale/zombie_finale.tscn`); the ordinary game is not
## touched.
##
## The rules are `FinaleState`'s (grabs, bites, deaths, rounds) and `FinaleDirector`'s (when and where the dead come);
## this scene builds the world, reads the player's input, moves the gun and the camera, aims the dead at the living
## and turns the state's news into bodies, blood, sound and the view.
##
## Command line (after `--`):
##   --finale-look=<dir>  screenshots of the arena from fixed views, then FINALE_LOOK_OK
##   --finale-test=<dir>  plays the finale from code (intro, pistol, door, hits, grabs, rescue, deaths, end card,
##                        a line-up of the dead), saves screenshots, then FINALE_OK or FINALE_FAIL

enum Stage { INTRO, OUTSIDE, DYING, END }

const TEST_SIZE: Vector2i = Vector2i(1920, 1080)
const CAMERA_FAR: float = 160.0
const LOOK_VIEWS: Array[Dictionary] = [
	{"name": "01_porch_out", "eye": Vector3(-2.0, 1.55, 6.85), "target": Vector3(-2.0, 1.2, 16.0)},
	{"name": "02_house", "eye": Vector3(1.5, 1.7, 13.5), "target": Vector3(-0.5, 1.8, 2.0)},
	{"name": "03_lane_west", "eye": Vector3(-3.0, 1.6, 16.2), "target": Vector3(-16.0, 1.0, 16.5)},
	{"name": "04_lane_east", "eye": Vector3(-1.0, 1.6, 16.2), "target": Vector3(14.0, 1.0, 15.5)},
	{"name": "05_road_home", "eye": Vector3(-2.0, 1.7, 18.5), "target": Vector3(-2.8, 1.5, 32.0)},
	{"name": "06_blockade", "eye": Vector3(-2.2, 3.6, 26.0), "target": Vector3(-2.6, 2.4, 31.5)},
	{"name": "07_yard_north", "eye": Vector3(3.0, 1.6, 9.0), "target": Vector3(4.0, 1.4, -10.0)},
	{"name": "08_door_inside", "eye": Vector3(-1.2, 1.55, 0.6), "target": Vector3(-2.0, 1.3, 6.0)},
]

## The ordinary game, for its friends' seeds, ages and subtitle colours (the same people as at the card table).
const FriendsOfTheEvening := preload("res://scripts/world/clubhouse_game.gd")
const PLAYER_ID: int = 1
const FRIEND_ROLES: Array[SurvivorAI.Role] = [SurvivorAI.Role.PISTOL, SurvivorAI.Role.HATCHET, SurvivorAI.Role.TORCH]
## Where the friends stand round the table at the end of the evening (west, north, east, as in the card game).
const FRIEND_STANDS: Array[Vector3] = [Vector3(-1.35, 0.0, 0.35), Vector3(0.25, 0.0, -1.35), Vector3(1.35, 0.0, 0.4)]
## Where everybody stands at the porch when the night starts again ("Znovu ven"): x = to the side of the door's
## middle, y = out from the wall's outer face (`_porch_point`).
const PORCH_PLAYER: Vector2 = Vector2(0.0, 1.14)
const PORCH_FRIENDS: Array[Vector2] = [Vector2(-1.1, 1.84), Vector2(1.1, 1.94), Vector2(-0.2, 2.74)]
const ZOMBIE_AGES: Array[int] = [25, 40, 60, 80]
const ZOMBIE_LOOK_SEED: int = 4100
const NEIGHBOUR_POINT: Vector3 = Vector3(-7.5, 0.0, 17.3)
const HIDDEN_AT: Vector3 = Vector3(0.0, -60.0, 0.0)
const LOOK_SPEED: float = 0.0024
const GRABBED_LOOK_SHARE: float = 0.3
const INTERACT_REACH: float = 2.2
const CAR_REACH: float = 2.8
## The player is outside once this far past the wall's outer face (`_outside_z`).
const OUTSIDE_PAST_WALL: float = 0.44
## Going down the road home past this line brings the crowd down it.
const CUT_OFF_Z: float = 23.5
## Where the gun is held in front of the eyes (camera space), and lowered while held by the dead.
## A zombie holding the player stands this far off, so its face does not fill the whole view.
const PLAYER_HOLD_DISTANCE: float = 0.78
## Near the chest: the friends' short arms reach no further (left shoulder to the support point within 0.38 m).
const VIEW_HOLD: Vector3 = Vector3(0.05, -0.19, -0.25)
const VIEW_LOWERED: Vector3 = Vector3(0.20, -0.40, -0.28)
const TAKE_SECONDS: float = 0.5
const DOOR_SECONDS: float = 1.5
const TARGET_SECONDS: float = 0.3
const DEATH_VIEW_SECONDS: float = 2.2
const ROOM_LEVELS: Dictionary[String, float] = {"pendant": 0.35, "fairy": 0.4, "floor_lamp": 0.0, "neon": 0.0}
const ROOM_FIRE: float = 0.3
## The tune of the end card (CC BY 4.0, credited in "Autoři"; `tools/build_arrival_audio.py`): it fades in with the card
## and out when the card is left.
const END_TUNE: AudioStream = preload("res://assets/music/end_tune.ogg")
const END_TUNE_DB: float = -12.0
const END_TUNE_FADE_IN_SEC: float = 4.0
const END_TUNE_FADE_OUT_SEC: float = 0.6
const INSIDE_FOG_BEGIN: float = 9.0
const PROMPTS: Dictionary[StringName, String] = {
	&"pistol": "[E] Vzít pistoli",
	&"door": "[E] Otevřít dveře",
	&"car": "[E] Nastartovat auto",
}
## Lines of the evening: "at" seconds after the step starts, "who" the friend (FRIEND_ROLES order), "objective"
## the line of what to do that comes with it.
const INTRO_LINES: Array[Dictionary] = [
	{"at": 1.4, "who": 0, "text": "Tak jo. Asi je čas."},
	{"at": 4.8, "who": 2, "text": "Venku je tma jak v pytli. Ani ve vsi nic nesvítí."},
	{"at": 8.6, "who": 1, "text": "Hm. Snad to bude dobrý…"},
	{"at": 12.2, "who": 0, "text": "Vezmi si tu pistoli na stole. Pro jistotu.", "objective": "Vezmi pistoli"},
]
const PISTOL_LINES: Array[Dictionary] = [
	{"at": 0.9, "who": 0, "text": "Je nabitá. Moc nábojů ale nemá."},
	{"at": 4.4, "who": 1, "text": "Držte se u sebe. Až k autu.", "objective": "Otevři dveře"},
]
const DOOR_LINES: Array[Dictionary] = [
	{"at": 1.1, "who": 2, "text": "Brr. To je zima."},
]
const CAR_LINES: Array[Dictionary] = [
	{"at": 2.6, "who": 0, "text": "Nechytá… Baterka je mrtvá."},
	{"at": 5.4, "who": 1, "text": "Tak pěšky. Po silnici domů.", "objective": "Domů po silnici"},
]
const CUT_OFF_LINES: Array[Dictionary] = [
	{"at": 0.3, "who": 2, "text": "Tudy ne! Jdou proti nám!"},
]
const STEP_WALK_SECONDS: float = 0.56
const STEP_RUN_SECONDS: float = 0.36

## Set before the scene is loaded again: true starts on the porch ("Znovu ven"), false with the evening inside.
static var start_outside: bool = false

var config: FinaleConfig = null
var state: FinaleState = null
var director: FinaleDirector = null
var audio: FinaleAudio = null
var arena: FinaleArena = null
var player: PlayerController = null
var player_id: int = PLAYER_ID
var hud: FinaleHud = null

var _container: SubViewportContainer = null
var _world: SubViewport = null
var _room: ClubhouseRoom = null
var _catalog: CharacterCatalog = null
var _stage: Stage = Stage.INTRO
var _end_tune: AudioStreamPlayer = null
var _friends: Array[SurvivorAI] = []
var _ai_by_id: Dictionary[int, SurvivorAI] = {}
var _actors: Array[ZombieActor] = []
var _pool: Array[ZombieActor] = []
var _by_id: Dictionary[int, ZombieActor] = {}
var _corpses: Array[ZombieActor] = []
var _neighbour: ZombieActor = null
var _next_zombie_id: int = 1
var _looks_made: int = 0
var _pool_usec: int = 0
var _pistol: FinalePistol = null
var _pistol_rest: Transform3D = Transform3D.IDENTITY
var _has_pistol: bool = false
var _take_t: float = -1.0
var _door_open: bool = false
var _car_tried: bool = false
var _cut_off: bool = false
var _prompt_action: StringName = &""
var _lines: Array[Dictionary] = []
var _lines_time: float = 0.0
var _fire_left: float = 0.0
var _reload_left: float = 0.0
var _recoil_return: float = 0.0
var _shake: float = 0.0
var _fear: float = 0.0
var _lowered: float = 0.0
var _bob_time: float = 0.0
var _step_left: float = 0.0
var _target_left: float = 0.0
var _dying_time: float = 0.0
var _shoving: bool = false
var _risen: int = 0
var _dry_clicks: int = 0
var _party_dead_seen: bool = false
var _inside_ambient_color: Color = Color.WHITE
var _inside_ambient_energy: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _look_dir: String = ""
var _test_dir: String = ""
var _testing: bool = false
var _hold_targets: bool = false
var _problems: PackedStringArray = PackedStringArray()


## Catches the engine's errors during the test: a script error must fail it.
class ErrorCatcher extends Logger:
	var messages: PackedStringArray = PackedStringArray()
	var _lock: Mutex = Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		_lock.lock()
		messages.append("%s:%d %s %s" % [file, line, code, rationale])
		_lock.unlock()


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--finale-look="):
			_look_dir = arg.trim_prefix("--finale-look=")
		elif arg.begins_with("--finale-test="):
			_test_dir = arg.trim_prefix("--finale-test=")
	_testing = not _test_dir.is_empty()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_world()
	if _room.data.is_empty() or arena.data.is_empty():
		print("FINALE_FAIL room or arena assets are missing")
		get_tree().quit(1)
		return
	var test_view: bool = _testing or not _look_dir.is_empty()
	QualitySettings.apply(QualitySettings.Preset.HIGH if test_view else QualitySettings.load_preset(), _world, _room.environment)
	if not _look_dir.is_empty():
		_container.stretch = false
		_world.size = TEST_SIZE
		_run_look.call_deferred()
		return
	_rng.seed = 2026
	config = FinaleConfig.load_default()
	state = FinaleState.new(config)
	director = FinaleDirector.new(config)
	_connect_state()
	audio = FinaleAudio.new()
	audio.name = "Audio"
	_world.add_child(audio)
	_catalog = CharacterCatalog.load_default()
	_build_room_mood()
	_build_party()
	_build_pistol()
	hud = FinaleHud.new()
	hud.name = "Hud"
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(hud)
	hud.resume_pressed.connect(func() -> void: _set_menu_open(false))
	hud.again_pressed.connect(func() -> void: _restart(true))
	hud.restart_pressed.connect(func() -> void: _restart(false))
	hud.menu_pressed.connect(_to_menu)
	hud.set_crosshair(false)
	arena.bake_navigation()
	_neighbour = _make_actor(CharacterGenerator.random_appearance(ZOMBIE_LOOK_SEED - 1, _catalog, [60]), 0.5, 11)
	_stow(_neighbour)
	_pool.erase(_neighbour)
	# All bodies now, while the scene loads (about 65 ms each), not one per frame of the evening.
	_fill_pool(config.max_zombies + 1)
	if start_outside and not _testing:
		_start_on_porch()
	else:
		_play_lines(INTRO_LINES)
	if _testing:
		_container.stretch = false
		_world.size = TEST_SIZE
		_run_test.call_deferred()
	else:
		App.set_ui_base()
		get_window().size_changed.connect(_fit_view)
		_fit_view.call_deferred()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if get_tree() != null:
		get_tree().paused = false


func _fit_view() -> void:
	UiKit.fit_native(_container, _world)


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

func _build_world() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_container)
	_world = SubViewport.new()
	_world.own_world_3d = true
	_world.audio_listener_enable_3d = true
	_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_container.add_child(_world)
	_room = ClubhouseRoom.new()
	_room.name = "Room"
	_room.spawn_static_props = false
	_world.add_child(_room)
	if _room.data.is_empty():
		return
	_room.build_collision()
	arena = FinaleArena.new()
	arena.name = "Arena"
	_world.add_child(arena)
	arena.setup(_room)


## The end of the evening inside: the lamp low, the fire down to embers, no neon.
func _build_room_mood() -> void:
	for light_id: String in ROOM_LEVELS:
		_room.set_light_level(light_id, ROOM_LEVELS[light_id])
	_room.set_fire_level(ROOM_FIRE)
	if _room.environment != null:
		_inside_ambient_color = _room.environment.ambient_light_color
		_inside_ambient_energy = _room.environment.ambient_light_energy


## The player and the three friends of the card game (the same seeds, so the same people).
func _build_party() -> void:
	player = PlayerController.new()
	player.name = "Player"
	player.participant_id = PLAYER_ID
	var saved: CharacterAppearance = CharacterStore.load_character() if not _testing else null
	player.appearance = saved if saved != null else CharacterAppearance.new()
	player.world_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	_world.add_child(player)
	var spawn: Transform3D = _room.spawn_transform()
	player.place_at(spawn.origin, spawn.basis.z)
	player.active_camera().far = CAMERA_FAR
	state.add_survivor(PLAYER_ID, _player_name(), true)
	state.give_gun(PLAYER_ID, config.magazine_size, config.spare_rounds)
	if _catalog == null:
		return
	var taken: PackedStringArray = PackedStringArray([player.appearance.display_name])
	var looks: Array[CharacterAppearance] = []
	for seat_id: String in FriendsOfTheEvening.FRIEND_SEATS:
		var look: CharacterAppearance = null
		for attempt: int in range(8):
			look = CharacterGenerator.random_appearance(FriendsOfTheEvening.FRIEND_SEATS[seat_id] + attempt * 101, _catalog, FriendsOfTheEvening.FRIEND_AGES)
			if not taken.has(look.display_name):
				break
		taken.append(look.display_name)
		looks.append(look)
	CharacterGenerator.spread_outfits(looks, player.appearance, _catalog, FriendsOfTheEvening.FRIEND_OUTFIT_SEED)
	for index: int in range(looks.size()):
		var friend: PlayerController = PlayerController.new()
		friend.name = "Friend_%d" % index
		friend.participant_id = PLAYER_ID + 1 + index
		friend.has_view = false
		friend.world_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
		friend.appearance = looks[index]
		_world.add_child(friend)
		friend.place_at(FRIEND_STANDS[index % FRIEND_STANDS.size()], spawn.origin - FRIEND_STANDS[index % FRIEND_STANDS.size()])
		var ai: SurvivorAI = SurvivorAI.new()
		ai.name = "AI_%d" % index
		friend.add_child(ai)
		ai.setup(self, friend, friend.participant_id, FRIEND_ROLES[index % FRIEND_ROLES.size()], looks[index].display_name)
		ai.spoke.connect(_on_spoke)
		_friends.append(ai)
		_ai_by_id[friend.participant_id] = ai
		state.add_survivor(friend.participant_id, looks[index].display_name, false)
		if ai.role == SurvivorAI.Role.PISTOL:
			state.give_gun(friend.participant_id, config.friend_rounds, 0)


func _player_name() -> String:
	var own: String = player.appearance.display_name if player != null and player.appearance != null else ""
	return own if not own.is_empty() else "Ty"


## The police pistol lies on the table.
func _build_pistol() -> void:
	_pistol = FinalePistol.new()
	_pistol.name = "Pistol"
	_pistol.audio = audio
	_world.add_child(_pistol)
	var top: Vector3 = _room.table_center()
	_pistol_rest = Transform3D(Basis(Vector3.UP, deg_to_rad(-35.0)) * Basis(Vector3.BACK, deg_to_rad(90.0)),
			Vector3(top.x - 0.28, top.y + 0.035, top.z + 0.3))
	_pistol.global_transform = _pistol_rest


# --------------------------------------------------------------------------------------------
# What SurvivorAI and the tests ask
# --------------------------------------------------------------------------------------------

func zombie_by_id(zombie_id: int) -> ZombieActor:
	return _by_id.get(zombie_id, null)


## The dead that are up and about.
func active_zombies() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	for zombie_id: int in _by_id:
		var actor: ZombieActor = _by_id[zombie_id]
		if actor.is_active() and state.zombie_alive(zombie_id):
			out.append(actor)
	return out


func world_node() -> Node:
	return _world


## A walking path; between the room and the yard it always goes through the door.
func navigation_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var from_in: bool = in_room(from)
	var to_in: bool = in_room(to)
	if from_in != to_in:
		var out: PackedVector3Array = PackedVector3Array()
		if from_in:
			out.append(_room.door_inside(0.7))
			out.append(_room.door_outside(1.0))
		else:
			out.append(_room.door_outside(1.0))
			out.append(_room.door_inside(0.7))
		out.append(to)
		return out
	return NavigationServer3D.map_get_path(arena.get_world_3d().navigation_map, from, to, true)


## Inside the clubhouse (the doorway counts as outside).
func in_room(p: Vector3) -> bool:
	var room: Dictionary = _room.data.get("room", {})
	return absf(p.x) < float(room.get("half_x", 3.4)) and p.z < float(room.get("half_z", 3.7)) and p.z > -float(room.get("half_z", 3.7))


func _survivor_node(survivor_id: int) -> PlayerController:
	if survivor_id == PLAYER_ID:
		return player
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	return ai.controller if ai != null else null


# --------------------------------------------------------------------------------------------
# The frame loop
# --------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state == null or get_tree().paused:
		return
	_drive_player()
	if _stage == Stage.INTRO:
		if _door_open and player.global_position.z > _outside_z():
			_begin_outside()
		return
	state.step(delta)
	if _stage == Stage.OUTSIDE:
		for wanted: Dictionary in director.step(delta, state.living_zombies(), state.kills):
			_spawn(String(wanted["group"]), bool(wanted["runner"]))
		if not _cut_off and player.global_position.z > CUT_OFF_Z and state.is_alive(PLAYER_ID):
			_cut_off = true
			if director.cut_off():
				_play_lines(CUT_OFF_LINES)
	_target_left -= delta
	if _target_left <= 0.0:
		_target_left = TARGET_SECONDS
		_update_targets()
	for actor: ZombieActor in active_zombies():
		if actor.in_grab_reach() and state.is_free(actor.target_id):
			state.grab(actor.zombie_id, actor.target_id)


func _process(delta: float) -> void:
	if state == null or get_tree().paused:
		return
	_advance_lines(delta)
	_fire_left -= delta
	_reload_left -= delta
	_update_take(delta)
	_update_recoil(delta)
	_update_fear(delta)
	_update_view_gun(delta)
	_update_outside_light()
	_update_steps(delta)
	if _stage == Stage.INTRO:
		for ai: SurvivorAI in _friends:
			if not ai.active:
				ai.controller.look_at_point(player.eye_position())
	if _stage == Stage.DYING:
		_dying_time += delta
		var fade: float = clampf((_dying_time - DEATH_VIEW_SECONDS) / maxf(config.death_fade_seconds, 0.1), 0.0, 1.0)
		hud.set_fade(fade)
		if fade >= 1.0:
			_show_end()
	_update_prompt()
	hud.set_crosshair(_has_pistol and _take_t < 0.0 and state.is_free(PLAYER_ID) and (_stage == Stage.INTRO or _stage == Stage.OUTSIDE))


## WASD on foot while free; nothing while held, dying or in the menu.
func _drive_player() -> void:
	if _testing:
		return
	if (_stage != Stage.INTRO and _stage != Stage.OUTSIDE) or not state.is_free(PLAYER_ID) or hud.is_menu_open():
		player.set_move(Vector2.ZERO)
		return
	var move: Vector2 = Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		move.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		move.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		move.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		move.x -= 1.0
	player.set_move(move, Input.is_physical_key_pressed(KEY_SHIFT))


func _unhandled_input(event: InputEvent) -> void:
	if state == null or _testing:
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.physical_keycode == KEY_ESCAPE:
			if _stage != Stage.END:
				_set_menu_open(not hud.is_menu_open())
			get_viewport().set_input_as_handled()
			return
		if hud.is_menu_open() or _stage == Stage.END:
			return
		match key.physical_keycode:
			KEY_E:
				_interact()
			KEY_R:
				_reload()
		return
	if hud.is_menu_open() or _stage == Stage.END:
		return
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event as InputEventMouseButton
		if not button.pressed:
			return
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if button.button_index == MOUSE_BUTTON_LEFT:
			if state.life_of(PLAYER_ID) == FinaleState.Life.GRABBED:
				_struggle()
			else:
				_player_fire()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if _stage != Stage.INTRO and _stage != Stage.OUTSIDE:
			return
		var turn: Vector2 = (event as InputEventMouseMotion).screen_relative * LOOK_SPEED * GameSettings.mouse_sensitivity()
		if state.life_of(PLAYER_ID) == FinaleState.Life.GRABBED:
			turn *= GRABBED_LOOK_SHARE
		player.add_look(-turn.x, -turn.y)


func _set_menu_open(open: bool) -> void:
	hud.set_menu_open(open)
	get_tree().paused = open
	if not _testing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


# --------------------------------------------------------------------------------------------
# The evening inside
# --------------------------------------------------------------------------------------------

func _play_lines(lines: Array[Dictionary]) -> void:
	_lines = lines.duplicate()
	_lines_time = 0.0


func _advance_lines(delta: float) -> void:
	if _lines.is_empty():
		return
	_lines_time += delta
	while not _lines.is_empty() and float(_lines[0]["at"]) <= _lines_time:
		var line: Dictionary = _lines.pop_front()
		var who: int = int(line["who"])
		if who < _friends.size() and not _friends[who].is_dead() and state.is_alive(PLAYER_ID):
			_say(who, String(line["text"]))
		if line.has("objective"):
			hud.set_objective(String(line["objective"]), 0.0 if _stage == Stage.INTRO else 8.0)


func _say(friend_index: int, text: String) -> void:
	if friend_index < 0 or friend_index >= _friends.size():
		return
	var colors: Array[Color] = FriendsOfTheEvening.FRIEND_COLORS
	hud.say(_friends[friend_index].display_name, colors[friend_index % colors.size()], text, 3.6)


func _on_spoke(ai: SurvivorAI, line: String) -> void:
	if _stage == Stage.END:
		return
	_say(_friends.find(ai), line)


## What E would do now, shown as the prompt.
func _update_prompt() -> void:
	var action: StringName = &""
	if _stage == Stage.INTRO and _take_t < 0.0:
		if not _has_pistol and _looking_at(_pistol.global_position, INTERACT_REACH, 0.95):
			action = &"pistol"
		elif _has_pistol and not _door_open and _looking_at(_door_point(), INTERACT_REACH + 0.3, 0.86):
			action = &"door"
	elif _stage == Stage.OUTSIDE and not _car_tried and state.is_free(PLAYER_ID):
		var car: Vector3 = arena.point("friends_car")
		if Vector2(car.x - player.global_position.x, car.z - player.global_position.z).length() < CAR_REACH:
			action = &"car"
	_prompt_action = action
	hud.set_prompt(PROMPTS.get(action, ""))


func _looking_at(point: Vector3, reach: float, cos_min: float) -> bool:
	var to_point: Vector3 = point - player.eye_position()
	if to_point.length() > reach:
		return false
	return player.view_direction().dot(to_point.normalized()) >= cos_min


func _door_point() -> Vector3:
	return _room.door_outside(0.0) + Vector3.UP * 1.05


func _interact() -> void:
	if state.life_of(PLAYER_ID) == FinaleState.Life.GRABBED:
		_struggle()
		return
	match _prompt_action:
		&"pistol":
			_take_pistol()
		&"door":
			_open_door()
		&"car":
			_try_car()


func _take_pistol() -> void:
	if _has_pistol:
		return
	_has_pistol = true
	_take_t = 0.0
	var hold: CharacterItemHold = player.rig.item_hold()
	hold.set_kind(CharacterItemHold.Kind.PISTOL)
	hold.card = _pistol
	hold.attach = 0.0
	hold.support = 1.0
	hold.weight = 0.0
	hold.goal = _pistol_rest
	audio.play(&"slide_rack", -7.0)
	hud.set_objective("")
	_play_lines(PISTOL_LINES)


## The pistol comes from the table to the hand over TAKE_SECONDS.
func _update_take(delta: float) -> void:
	if _take_t < 0.0:
		return
	_take_t += delta / TAKE_SECONDS
	if _take_t >= 1.0:
		_take_t = -1.0


func _open_door() -> void:
	if _door_open:
		return
	_door_open = true
	var tween: Tween = create_tween()
	tween.tween_method(_room.set_door_open, 0.0, 1.0, DOOR_SECONDS).set_trans(Tween.TRANS_SINE)
	audio.play_at(&"door_open", _door_point(), -2.0)
	audio.play_at(&"door_gust", _door_point(), -3.0)
	audio.loop(&"wind_loop", -14.0, 2.0)
	_let_party_out()
	hud.set_objective("")
	_play_lines(DOOR_LINES)


## The doorway no longer holds anybody in; the friends start to keep up with the player.
func _let_party_out() -> void:
	var mask: int = ClubhouseRoom.PHYSICS_WORLD | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	player.world_mask = mask
	player.collision_mask = mask
	for ai: SurvivorAI in _friends:
		ai.controller.world_mask = mask
		ai.controller.collision_mask = mask
		ai.active = true


func _begin_outside() -> void:
	_stage = Stage.OUTSIDE
	director.start()
	var ground: float = arena.ground_height(NEIGHBOUR_POINT.x, NEIGHBOUR_POINT.z, 0.0)
	_activate(_neighbour, Vector3(NEIGHBOUR_POINT.x, ground, NEIGHBOUR_POINT.z), arena.point("gate_middle") - NEIGHBOUR_POINT, false)
	_neighbour.speed = 0.6
	if _lines.is_empty():
		hud.set_objective("Dojdi k autu", 8.0)
	else:
		_lines.append({"at": _lines_time + 2.5, "who": 1, "text": "K autu. Rychle.", "objective": "Dojdi k autu"})
	audio.loop(&"wind_loop", -7.0, 2.5)
	audio.loop(&"drone_loop", -22.0, 6.0)


## "Znovu ven": the gun in the hand, the door open, everybody on the porch, the night begins.
func _start_on_porch() -> void:
	_has_pistol = true
	var hold: CharacterItemHold = player.rig.item_hold()
	hold.set_kind(CharacterItemHold.Kind.PISTOL)
	hold.card = _pistol
	hold.attach = 0.0
	hold.support = 1.0
	hold.weight = 1.0
	_door_open = true
	_room.set_door_open(1.0)
	player.place_at(_ground(_porch_point(PORCH_PLAYER)), Vector3.BACK)
	for index: int in range(_friends.size()):
		_friends[index].controller.place_at(_ground(_porch_point(PORCH_FRIENDS[index % PORCH_FRIENDS.size()])), Vector3.BACK)
	_let_party_out()
	_begin_outside()


## A floor point in front of the door: `at.x` to the side of its middle, `at.y` out from the wall's outer face.
func _porch_point(at: Vector2) -> Vector3:
	return _room.door_outside(_room.wall_thickness() + at.y) + Vector3(at.x, 0.0, 0.0)


## The line past which somebody is outside the house (the door is in the south wall, which faces +Z).
func _outside_z() -> float:
	return _room.door_outside(_room.wall_thickness() + OUTSIDE_PAST_WALL).z


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, arena.ground_height(p.x, p.z, p.y) + 0.02, p.z)


func _try_car() -> void:
	_car_tried = true
	audio.play_at(&"car_starter", arena.point("friends_car") + Vector3.UP * 0.6, 0.0, 1.0, 6.0)
	_play_lines(CAR_LINES)


# --------------------------------------------------------------------------------------------
# The gun
# --------------------------------------------------------------------------------------------

func _player_fire() -> void:
	if not _has_pistol or _take_t >= 0.0 or _reload_left > 0.0 or _fire_left > 0.0:
		return
	if (_stage != Stage.INTRO and _stage != Stage.OUTSIDE) or not state.is_free(PLAYER_ID):
		return
	if not state.shoot(PLAYER_ID):
		_fire_left = 0.25
		_dry_clicks += 1
		_pistol.click()
		audio.play(&"dry_click", -3.0, _rng.randf_range(0.95, 1.05))
		return
	_fire_left = config.fire_interval
	_pistol.fire(state.rounds_in_magazine(PLAYER_ID) == 0)
	audio.play(&"pistol_shot", 0.0, _rng.randf_range(0.97, 1.03))
	var camera: Camera3D = player.active_camera()
	var moving: bool = Vector2(player.velocity.x, player.velocity.z).length() > 0.5
	fire_shot(PLAYER_ID, camera.global_position, -camera.global_basis.z, config.spread_moving_deg if moving else config.spread_deg)
	var kick: float = deg_to_rad(config.recoil_pitch_deg) * _rng.randf_range(0.85, 1.15)
	player.add_look(deg_to_rad(_rng.randf_range(-config.recoil_yaw_deg, config.recoil_yaw_deg)), kick)
	_recoil_return += kick * config.recoil_recovery
	_shake = maxf(_shake, config.shake_shot)


func _reload() -> void:
	if not _has_pistol or _reload_left > 0.0 or not state.is_free(PLAYER_ID):
		return
	if state.reload(PLAYER_ID):
		_reload_left = config.reload_seconds
		_pistol.reload(config.reload_seconds)


## A round from `origin` along `direction` with `spread_deg` of scatter: what it hits takes it. Shared by the player
## and the friends; every shot is heard by the dead around.
func fire_shot(shooter_id: int, origin: Vector3, direction: Vector3, spread_deg: float) -> Dictionary:
	var aim: Vector3 = _scatter(direction.normalized(), spread_deg)
	if shooter_id != PLAYER_ID:
		audio.play_at(&"pistol_shot", origin, 1.0, _rng.randf_range(0.94, 1.04), 14.0)
	for actor: ZombieActor in active_zombies():
		if actor.global_position.distance_to(origin) < config.shot_heard_distance:
			actor.hear(origin)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + aim * config.range_m)
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | FinaleArena.PHYSICS_HITBOX
	query.collide_with_areas = true
	var shooter: PlayerController = _survivor_node(shooter_id)
	if shooter != null:
		query.exclude = [shooter.get_rid()]
	var hit: Dictionary = arena.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit["collider"]
	if collider is Area3D and (collider as Area3D).has_meta(&"actor"):
		var actor: ZombieActor = (collider as Area3D).get_meta(&"actor") as ZombieActor
		var part: StringName = (collider as Area3D).get_meta(&"part")
		var killed: bool = _hit_zombie(actor, part, hit["position"], hit["normal"], aim)
		return {"actor": actor, "part": part, "killed": killed}
	return {"world": hit["position"]}


func _scatter(direction: Vector3, spread_deg: float) -> Vector3:
	if spread_deg <= 0.0:
		return direction
	var side: Vector3 = direction.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up: Vector3 = side.cross(direction).normalized()
	var angle: float = deg_to_rad(spread_deg) * sqrt(_rng.randf())
	var turn: float = _rng.randf() * TAU
	return (direction + (side * cos(turn) + up * sin(turn)) * tan(angle)).normalized()


## A hit on one of the dead: the state counts it, the body answers. A hit that does not kill still makes it let go
## of whoever it holds (unless it only grazed a limb). Returns whether it died.
func _hit_zombie(actor: ZombieActor, part: StringName, point: Vector3, normal: Vector3, direction: Vector3) -> bool:
	var zombie_id: int = actor.zombie_id
	if not state.zombie_alive(zombie_id):
		return false
	var result: Dictionary = state.hit_zombie(zombie_id, part)
	var killed: bool = bool(result["killed"])
	if not killed and part != FinaleState.PART_LIMB and state.holding(zombie_id) != 0:
		state.release(zombie_id)
	actor.take_hit(part, point, normal, direction, killed)
	var sound: StringName = &"hit_flesh"
	if part == FinaleState.PART_HEAD:
		sound = &"hit_head"
	elif part == FinaleState.PART_HATCHET:
		sound = &"hatchet_hit"
	audio.play_at(sound, point, -1.0, _rng.randf_range(0.9, 1.1), 3.0)
	return killed


## The hatchet friend's blow lands.
func hatchet_blow(_survivor_id: int, actor: ZombieActor, from: Vector3) -> void:
	var point: Vector3 = actor.chest_point()
	var direction: Vector3 = (point - (from + Vector3.UP * 1.3)).normalized()
	_hit_zombie(actor, FinaleState.PART_HATCHET, point - direction * 0.12, -direction, direction)


## A friend shoves one of the dead off whoever it holds.
func shove(actor: ZombieActor, _from: Vector3) -> void:
	if state.holding(actor.zombie_id) == 0:
		return
	_shoving = true
	state.release(actor.zombie_id)
	_shoving = false
	audio.play_at(&"body_fall", actor.global_position, -10.0, 1.3, 3.0)


func _update_recoil(delta: float) -> void:
	if _recoil_return > 0.0001:
		var back: float = minf(_recoil_return, _recoil_return * 9.0 * delta + 0.0004)
		player.add_look(0.0, -back)
		_recoil_return -= back
	var camera: Camera3D = player.active_camera()
	if _shake > 0.0005:
		camera.h_offset = _rng.randf_range(-1.0, 1.0) * _shake
		camera.v_offset = _rng.randf_range(-1.0, 1.0) * _shake
		_shake *= exp(-11.0 * delta)
	elif camera.h_offset != 0.0 or camera.v_offset != 0.0:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		_shake = 0.0


## The gun in the player's own hands, in front of the eyes: kicked by the recoil, swaying with the steps, lowered while
## held by the dead.
func _update_view_gun(delta: float) -> void:
	if not _has_pistol or _stage == Stage.DYING or _stage == Stage.END:
		return
	var hold: CharacterItemHold = player.rig.item_hold()
	if hold == null or hold.card == null:
		return
	var held: bool = state.life_of(PLAYER_ID) == FinaleState.Life.GRABBED
	_lowered = move_toward(_lowered, 1.0 if held else 0.0, delta * 3.0)
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	_bob_time += delta * (4.0 + speed * 2.6)
	var sway: float = clampf(speed / PlayerController.RUN_SPEED, 0.0, 1.0)
	var bob: Vector3 = Vector3(sin(_bob_time) * 0.008, -absf(cos(_bob_time)) * 0.010, 0.0) * sway
	var place: Vector3 = VIEW_HOLD.lerp(VIEW_LOWERED, smoothstep(0.0, 1.0, _lowered)) + bob
	var camera: Camera3D = player.active_camera()
	var view: Transform3D = camera.global_transform * Transform3D(Basis(Vector3.UP, 0.03) * Basis(Vector3.RIGHT, -0.5 * _lowered), place) * _pistol.kick_transform()
	if _take_t >= 0.0:
		var t: float = smoothstep(0.0, 1.0, _take_t)
		hold.weight = t
		hold.goal = _pistol_rest.interpolate_with(view, t)
	else:
		hold.weight = 1.0
		hold.goal = view


# --------------------------------------------------------------------------------------------
# The night outside
# --------------------------------------------------------------------------------------------

## How far the player is out of the house (0 inside, 1 in the yard): the ambient, the moon and the fog follow.
func _update_outside_light() -> void:
	var env: Environment = _room.environment
	if env == null:
		return
	var k: float = smoothstep(3.2, 5.2, player.global_position.z) if _stage != Stage.END else 1.0
	env.ambient_light_color = _inside_ambient_color.lerp(FinaleArena.OUTSIDE_AMBIENT_COLOR, k)
	env.ambient_light_energy = lerpf(_inside_ambient_energy, FinaleArena.OUTSIDE_AMBIENT_ENERGY, k)
	env.fog_depth_begin = lerpf(INSIDE_FOG_BEGIN, FinaleArena.FOG_BEGIN, k)
	if arena.moon != null:
		arena.moon.light_energy = FinaleArena.MOON_ENERGY * k


func _update_steps(delta: float) -> void:
	if (_stage != Stage.INTRO and _stage != Stage.OUTSIDE) or player.global_position.z < _outside_z() - 0.4:
		return
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	if speed < 0.4 or not player.is_on_floor():
		_step_left = 0.1
		return
	_step_left -= delta
	if _step_left <= 0.0:
		_step_left = STEP_RUN_SECONDS if speed > PlayerController.WALK_SPEED + 0.3 else STEP_WALK_SECONDS
		audio.play(StringName("step_snow_%d" % _rng.randi_range(1, 3)), -15.0, _rng.randf_range(0.92, 1.08))


## The dead go for the nearest of the living they notice (the held count as farther); those who notice nobody go where
## the party is, as if they heard it.
func _update_targets() -> void:
	if _hold_targets:
		return
	var centre: Vector3 = _party_centre()
	for actor: ZombieActor in active_zombies():
		if actor.is_holding() or actor.mode == ZombieActor.Mode.FEED:
			continue
		var best: int = _nearest_survivor(actor.global_position)
		if best == 0:
			actor.target = null
			continue
		var best_node: PlayerController = _survivor_node(best)
		var gap: float = actor.global_position.distance_to(best_node.global_position)
		var current_ok: bool = actor.target != null and state.is_alive(actor.target_id)
		if not current_ok:
			actor.target = null
		if gap < config.notice_distance or (actor.mode != ZombieActor.Mode.IDLE and actor != _neighbour):
			if not current_ok or best != actor.target_id:
				actor.hunt(best_node, best)
		elif actor.mode == ZombieActor.Mode.CHASE and actor.target == null and actor.lure == Vector3.INF:
			actor.hear(centre + Vector3(_rng.randf_range(-3.0, 3.0), 0.0, _rng.randf_range(-3.0, 3.0)))


func _nearest_survivor(from: Vector3) -> int:
	var best: int = 0
	var best_score: float = INF
	for survivor_id: int in state.survivors:
		if not state.is_alive(survivor_id):
			continue
		var node: PlayerController = _survivor_node(survivor_id)
		if node == null:
			continue
		var score: float = from.distance_to(node.global_position) + (6.0 if not state.is_free(survivor_id) else 0.0)
		if score < best_score:
			best_score = score
			best = survivor_id
	return best


func _party_centre() -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0
	for survivor_id: int in state.survivors:
		var node: PlayerController = _survivor_node(survivor_id)
		if node != null and state.is_alive(survivor_id):
			sum += node.global_position
			count += 1
	return sum / float(count) if count > 0 else player.global_position


func _living_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for survivor_id: int in state.survivors:
		var node: PlayerController = _survivor_node(survivor_id)
		if node != null and state.is_alive(survivor_id):
			out.append(node.global_position)
	return out


# --------------------------------------------------------------------------------------------
# The dead: a pool of bodies
# --------------------------------------------------------------------------------------------

func _make_actor(look: CharacterAppearance, decay: float, seed_value: int) -> ZombieActor:
	var actor: ZombieActor = ZombieActor.new()
	actor.name = "Zombie_%02d" % _actors.size()
	actor.appearance = look
	actor.config = config
	actor.decay = decay
	actor.look_seed = seed_value
	actor.audio = audio
	actor.position = HIDDEN_AT + Vector3(float(_actors.size()) * 2.0, 0.0, 0.0)
	_world.add_child(actor)
	actor.fell.connect(_on_zombie_fell)
	_actors.append(actor)
	return actor


## Makes pool bodies until there are `count` of them (a few per frame during the evening inside).
func _fill_pool(count: int) -> void:
	if _catalog == null:
		return
	while _actors.size() < count:
		var started: int = Time.get_ticks_usec()
		var look: CharacterAppearance = CharacterGenerator.random_appearance(ZOMBIE_LOOK_SEED + _looks_made * 31, _catalog, ZOMBIE_AGES)
		var actor: ZombieActor = _make_actor(look, _rng.randf_range(0.72, 1.0), 1000 + _looks_made * 7919)
		_looks_made += 1
		_stow(actor)
		_pool_usec += Time.get_ticks_usec() - started


## Out of sight and still, ready to be used.
func _stow(actor: ZombieActor) -> void:
	actor.target = null
	actor.visible = false
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.global_position = HIDDEN_AT + Vector3(float(_actors.find(actor)) * 2.0, 0.0, 0.0)
	if not _pool.has(actor):
		_pool.append(actor)


func _take_actor() -> ZombieActor:
	if not _pool.is_empty():
		return _pool.pop_back()
	if _catalog != null and _actors.size() < config.max_zombies + config.max_corpses:
		_fill_pool(_actors.size() + 1)
		return _pool.pop_back()
	if not _corpses.is_empty():
		_retire(_corpses.pop_front())
		return _pool.pop_back()
	return null


## A body comes into the night at `point`, facing `facing`, as a zombie of the state.
func _activate(actor: ZombieActor, point: Vector3, facing: Vector3, runner: bool) -> void:
	var zombie_id: int = _next_zombie_id
	_next_zombie_id += 1
	actor.zombie_id = zombie_id
	state.add_zombie(zombie_id)
	_by_id[zombie_id] = actor
	_pool.erase(actor)
	actor.runner = runner
	actor.speed = config.runner_speed if runner else _rng.randf_range(config.shamble_speed_min, config.shamble_speed_max)
	actor.process_mode = Node.PROCESS_MODE_INHERIT
	actor.visible = true
	actor.recycle()
	actor.place(point, Vector3(facing.x, 0.0, facing.z) if Vector2(facing.x, facing.z).length() > 0.01 else Vector3.BACK)


## The director wants one more from `group`.
func _spawn(group: String, runner: bool) -> ZombieActor:
	var points: Array[Vector3] = arena.spawn_points(group)
	var index: int = director.choose_point(points, _living_positions())
	if index < 0:
		return null
	var actor: ZombieActor = _take_actor()
	if actor == null:
		return null
	var p: Vector3 = points[index] + Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
	p.y = arena.ground_height(p.x, p.z, points[index].y)
	var centre: Vector3 = _party_centre()
	_activate(actor, p, centre - p, runner)
	actor.hear(centre)
	return actor


## A body that lay too long goes back to the pool.
func _retire(actor: ZombieActor) -> void:
	if _by_id.has(actor.zombie_id) and _by_id[actor.zombie_id] == actor:
		_by_id.erase(actor.zombie_id)
		state.remove_zombie(actor.zombie_id)
	_corpses.erase(actor)
	_stow(actor)


func _on_zombie_fell(actor: ZombieActor) -> void:
	if not actor.visible:
		return
	_corpses.append(actor)
	while _corpses.size() > config.max_corpses:
		_retire(_corpses.pop_front())


# --------------------------------------------------------------------------------------------
# The state's news
# --------------------------------------------------------------------------------------------

func _connect_state() -> void:
	state.survivor_grabbed.connect(_on_grabbed)
	state.survivor_bitten.connect(_on_bitten)
	state.survivor_freed.connect(_on_freed)
	state.survivor_died.connect(_on_died)
	state.survivor_rose.connect(_on_rose)
	state.party_dead.connect(func() -> void: _party_dead_seen = true)


func _on_grabbed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	var node: PlayerController = _survivor_node(survivor_id)
	if actor != null and node != null:
		actor.hold(node, PLAYER_HOLD_DISTANCE if survivor_id == PLAYER_ID else ZombieActor.HOLD_DISTANCE)
	if survivor_id == PLAYER_ID:
		audio.play(&"gasp_1", -2.0)
		_shake = maxf(_shake, config.shake_bite * 0.6)
	elif node != null:
		audio.play_at(StringName("gasp_%d" % _rng.randi_range(1, 2)), node.eye_position(), -2.0, _rng.randf_range(0.9, 1.1))


func _on_bitten(survivor_id: int, zombie_id: int, _bites: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	var node: PlayerController = _survivor_node(survivor_id)
	if actor != null:
		actor.bite_now()
	if node == null:
		return
	var neck: Vector3 = _bone_world(node.rig, "Neck", node.global_position + Vector3.UP * 1.42)
	var toward: Vector3 = (actor.global_position - node.global_position) if actor != null else -node.global_basis.z
	toward.y = 0.0
	toward = toward.normalized() if toward.length() > 0.01 else Vector3.FORWARD
	var side: Vector3 = toward.cross(Vector3.UP).normalized() * _rng.randf_range(-0.05, 0.05)
	var skin: Vector3 = neck + toward * 0.055 + side + Vector3.UP * _rng.randf_range(-0.06, 0.0)
	CharacterWounds.add(node.rig, skin, toward, CharacterWounds.Kind.BITE)
	CharacterWounds.spray(_world, skin, (toward + Vector3.UP * 0.4).normalized(), 14, false)
	audio.play_at(&"bite", skin, 0.0, _rng.randf_range(0.9, 1.1), 3.0)
	if survivor_id == PLAYER_ID:
		hud.bite_flash()
		_shake = maxf(_shake, config.shake_bite)
		audio.play(&"cry", -4.0, _rng.randf_range(0.95, 1.08))


func _on_freed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	if actor != null:
		actor.let_go(_shoving)
	if survivor_id == PLAYER_ID:
		audio.play(StringName("breath_%d" % _rng.randi_range(1, 2)), -4.0)
	else:
		var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
		if ai != null:
			ai.thank()


func _on_died(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	if actor != null:
		actor.feed()
	if survivor_id == PLAYER_ID:
		_player_died(actor)
		return
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	if ai == null:
		return
	var away: Vector3 = ai.controller.global_position - actor.global_position if actor != null else ai.controller.global_basis.z
	away.y = 0.0
	ai.fall_towards(away.normalized() if away.length() > 0.01 else Vector3.FORWARD)
	audio.play_at(&"cry", ai.controller.eye_position(), 0.0, _rng.randf_range(0.8, 0.95), 6.0)
	var mourners: Array[SurvivorAI] = []
	for other: SurvivorAI in _friends:
		if other != ai and not other.is_dead():
			mourners.append(other)
	if not mourners.is_empty():
		mourners[_rng.randi_range(0, mourners.size() - 1)].mourn(ai.display_name)


## A dead friend gets up as one of them: a new body with the same face lies where they fell and rises.
func _on_rose(survivor_id: int) -> void:
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	if ai == null:
		return
	var body: PlayerController = ai.controller
	var actor: ZombieActor = _make_actor(body.appearance, 0.0, survivor_id * 131)
	_activate(actor, body.global_position, -body.global_basis.z, false)
	actor.rise(ai.fall_direction())
	# The bites they died of stay on the neck.
	var neck: Vector3 = _bone_world(actor.rig, "Neck", body.global_position + Vector3.UP * 0.3)
	for _bite: int in range(clampi(state.bites_of(survivor_id), 1, 3)):
		var offset: Vector3 = Vector3(_rng.randf_range(-0.05, 0.05), 0.04, _rng.randf_range(-0.05, 0.05))
		CharacterWounds.add(actor.rig, neck + offset, Vector3.UP, CharacterWounds.Kind.BITE, "Neck")
	body.visible = false
	body.process_mode = Node.PROCESS_MODE_DISABLED
	body.collision_layer = 0
	_risen += 1


func _bone_world(rig: CharacterRig, bone_name: String, fallback: Vector3) -> Vector3:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return fallback
	var bone: int = skel.find_bone(bone_name)
	return skel.global_transform * skel.get_bone_global_pose(bone).origin if bone >= 0 else fallback


# --------------------------------------------------------------------------------------------
# Held, struggling, dying
# --------------------------------------------------------------------------------------------

func _struggle() -> void:
	if state.life_of(PLAYER_ID) != FinaleState.Life.GRABBED:
		return
	state.struggle(PLAYER_ID)
	_shake = maxf(_shake, 0.02)
	audio.play(StringName("breath_%d" % _rng.randi_range(1, 2)), -6.0, _rng.randf_range(0.95, 1.15))


## The red closing in while held, the heartbeat, the view pulled to the face of the one that holds.
func _update_fear(delta: float) -> void:
	var held: bool = state.life_of(PLAYER_ID) == FinaleState.Life.GRABBED
	var progress: float = state.grab_progress(PLAYER_ID)
	if held:
		_fear = move_toward(_fear, 0.35 + 0.65 * progress, delta * 4.0)
		audio.heart_interval = lerpf(0.78, 0.38, progress)
		audio.heart_volume_db = lerpf(-8.0, -1.0, progress)
		var holder: ZombieActor = zombie_by_id(state.held_by(PLAYER_ID))
		if holder != null:
			_turn_view_towards(holder.head_point(), 1.0 - exp(-7.0 * delta))
	else:
		_fear = move_toward(_fear, 0.0, delta * 0.6)
		# After a grab the heart slows down with the fear; dying and the end card keep their own beat.
		if _stage == Stage.INTRO or _stage == Stage.OUTSIDE:
			audio.heart_interval = 0.9 if _fear > 0.08 else 0.0
			audio.heart_volume_db = lerpf(-16.0, -8.0, clampf(_fear * 2.0, 0.0, 1.0))
	var beat: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU / maxf(audio.heart_interval, 0.3))
	hud.set_fear(_fear, beat if held else 0.0)


func _turn_view_towards(point: Vector3, share: float) -> void:
	var to_point: Vector3 = point - player.eye_position()
	if to_point.length() < 0.05:
		return
	var view: Vector3 = player.view_direction()
	var yaw_now: float = atan2(-view.x, -view.z)
	var yaw_wanted: float = atan2(-to_point.x, -to_point.z)
	var pitch_now: float = asin(clampf(view.y, -1.0, 1.0))
	var pitch_wanted: float = atan2(to_point.y, Vector2(to_point.x, to_point.z).length())
	player.add_look(wrapf(yaw_wanted - yaw_now, -PI, PI) * share, (pitch_wanted - pitch_now) * share)


## The player is dead: the gun falls, the view goes down into the snow, looking up at the one who did it; then black.
func _player_died(killer: ZombieActor) -> void:
	_stage = Stage.DYING
	_dying_time = 0.0
	_lines.clear()
	hud.set_prompt("")
	hud.set_objective("")
	var hold: CharacterItemHold = player.rig.item_hold()
	if hold != null:
		hold.drop()
	if _has_pistol:
		var at: Vector3 = player.global_position + player.global_basis.x * 0.4 - player.global_basis.z * 0.3
		_pistol.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.BACK, deg_to_rad(90.0)),
				Vector3(at.x, arena.ground_height(at.x, at.z, player.global_position.y) + 0.02, at.z))
	var up_at: Vector3 = killer.head_point() if killer != null else player.eye_position() + Vector3.UP
	var away: Vector3 = player.global_position - (killer.global_position if killer != null else player.global_position + player.global_basis.z)
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else player.global_basis.z
	var lie: Vector3 = player.global_position + away * 0.35 + Vector3.UP * 0.22
	var look: Vector3 = (up_at - lie)
	var view: Transform3D = Transform3D(Basis.looking_at(look.normalized(), away.cross(Vector3.UP).normalized() if absf(look.normalized().y) > 0.95 else Vector3.UP), lie)
	player.rig.visible = false
	player.set_move(Vector2.ZERO)
	player.enter_focus(view, 72.0, 0.7)
	player.active_camera().far = CAMERA_FAR
	audio.play(&"gasp_2", -1.0, 0.85)
	audio.heart_interval = 1.4
	audio.loop(&"drone_loop", -12.0, 3.0)
	var tween: Tween = create_tween()
	tween.tween_interval(DEATH_VIEW_SECONDS)
	tween.tween_callback(func() -> void: audio.heart_interval = 0.0)


func _show_end() -> void:
	if _stage == Stage.END:
		return
	_stage = Stage.END
	director.running = false
	var names: PackedStringArray = PackedStringArray([_player_name()])
	for ai: SurvivorAI in _friends:
		names.append(ai.display_name)
	hud.show_end(names)
	hud.set_fear(0.0, 0.0)
	audio.loop(&"wind_loop", -16.0, 3.0)
	audio.loop(&"drone_loop", -80.0, 4.0)
	_end_tune = AudioStreamPlayer.new()
	_end_tune.name = "EndTune"
	_end_tune.stream = END_TUNE
	_end_tune.volume_db = -60.0
	add_child(_end_tune)
	_end_tune.play()
	create_tween().tween_property(_end_tune, "volume_db", END_TUNE_DB, END_TUNE_FADE_IN_SEC)
	if not _testing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Whether the end card's tune plays (tests).
func end_tune_playing() -> bool:
	return _end_tune != null and _end_tune.playing


## The card is left: the tune fades out.
func _stop_end_tune() -> void:
	if _end_tune == null or not _end_tune.playing:
		return
	var fade: Tween = create_tween()
	fade.tween_property(_end_tune, "volume_db", -60.0, END_TUNE_FADE_OUT_SEC)
	fade.tween_callback(_end_tune.stop)


func _restart(outside: bool) -> void:
	if _testing:
		return
	start_outside = outside
	get_tree().paused = false
	_stop_end_tune()
	App.go_to(App.FINALE_SCENE)


func _to_menu() -> void:
	if _testing:
		return
	start_outside = false
	get_tree().paused = false
	_stop_end_tune()
	App.go_to(App.TITLE_SCENE)


# --------------------------------------------------------------------------------------------
# --finale-look: the arena from fixed views
# --------------------------------------------------------------------------------------------

func _run_look() -> void:
	_fit_test_view()
	_room.fire_flicker_enabled = false
	var started: int = Time.get_ticks_msec()
	arena.bake_navigation()
	var polygons: int = arena.navigation.navigation_mesh.get_polygon_count()
	print("FINALE_LOOK navigation %d polygons in %d ms" % [polygons, Time.get_ticks_msec() - started])
	var camera: Camera3D = Camera3D.new()
	camera.fov = 78.0
	camera.near = 0.04
	camera.far = CAMERA_FAR
	_world.add_child(camera)
	camera.make_current()
	DirAccess.make_dir_recursive_absolute(_look_dir)
	for view: Dictionary in LOOK_VIEWS:
		camera.global_position = view["eye"]
		camera.look_at(view["target"], Vector3.UP)
		for _frame: int in range(12):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_world.get_texture().get_image().save_png(_look_dir.path_join(String(view["name"]) + ".png"))
	# The same road without fog, to see what the fog does.
	_room.environment.fog_enabled = false
	camera.global_position = LOOK_VIEWS[4]["eye"]
	camera.look_at(LOOK_VIEWS[4]["target"], Vector3.UP)
	for _frame: int in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_world.get_texture().get_image().save_png(_look_dir.path_join("09_road_no_fog.png"))
	_room.environment.fog_enabled = true
	var ok: bool = polygons > 50 and arena.missing_materials.is_empty()
	print("FINALE_LOOK_OK" if ok else "FINALE_LOOK_FAIL polygons %d missing %s" % [polygons, arena.missing_materials])
	get_tree().quit(0 if ok else 1)


# --------------------------------------------------------------------------------------------
# --finale-test: the finale played from code
# --------------------------------------------------------------------------------------------

func _run_test() -> void:
	_fit_test_view()
	var catcher: ErrorCatcher = ErrorCatcher.new()
	OS.add_logger(catcher)
	_room.fire_flicker_enabled = false
	DirAccess.make_dir_recursive_absolute(_test_dir)
	var started: int = Time.get_ticks_msec()
	await _frames(10)
	print("FINALE_TEST pool of %d bodies ready after %d ms, %d ms per body built" % [_actors.size(), Time.get_ticks_msec() - started,
			int(_pool_usec / 1000.0 / maxf(float(_looks_made), 1.0))])
	var view_size: Vector2 = get_viewport_rect().size
	_expect(hud.size.distance_to(view_size) < 1.0, "the HUD does not cover the view (%s of %s)" % [hud.size, view_size])
	await _shot("01_intro")
	# The evening's first words.
	await _seconds(1.8)
	var first_line: String = hud.subtitle_text()
	_expect(not first_line.is_empty(), "no friend spoke in the intro")
	await _shot("02_intro_line", true)

	# To the table and the pistol on it.
	var to_table: float = 4.0
	while player.eye_position().distance_to(_pistol.global_position) > INTERACT_REACH - 0.5 and to_table > 0.0:
		player.look_at_point(_pistol.global_position)
		player.set_move(Vector2(0.0, 1.0))
		await get_tree().physics_frame
		to_table -= get_physics_process_delta_time()
	player.set_move(Vector2.ZERO)
	player.look_at_point(_pistol.global_position)
	await _physics_frames(3)
	_update_prompt()
	_expect(_prompt_action == &"pistol", "no pistol prompt when looking at the pistol (prompt '%s')" % hud.prompt_text())
	_interact()
	await _seconds(TAKE_SECONDS + 0.3)
	_expect(_has_pistol and state.rounds_in_magazine(PLAYER_ID) == config.magazine_size, "the pistol was not taken")
	player.look_at_point(_friends[0].controller.global_position + Vector3.UP * 1.3 if not _friends.is_empty() else _door_point())
	await _physics_frames(3)
	await _shot("03_pistol_in_hand", true)
	var support_gap: float = await _test_support_gap()
	_expect(support_gap < 0.03, "the left hand does not reach the pistol in the hand (%.2f m off)" % support_gap)

	# To the door.
	var to_door: float = 5.0
	while player.eye_position().distance_to(_door_point()) > INTERACT_REACH - 0.4 and to_door > 0.0:
		player.look_at_point(_door_point())
		player.set_move(Vector2(0.0, 1.0))
		await get_tree().physics_frame
		to_door -= get_physics_process_delta_time()
	player.set_move(Vector2.ZERO)
	player.look_at_point(_door_point())
	await _physics_frames(3)
	_update_prompt()
	_expect(_prompt_action == &"door", "no door prompt when looking at the door (prompt '%s')" % hud.prompt_text())
	_interact()
	await _seconds(DOOR_SECONDS + 0.3)
	_expect(_room.get_door_open() > 0.95, "the door did not open (%.2f)" % _room.get_door_open())
	await _shot("04_door_open")

	# Out through the door on foot: in line with it first, then straight out.
	await _test_walk_to(_room.door_inside(0.55), 0.12, 3.0)
	await _test_walk_to(_room.door_outside(3.4), 0.3, 5.0)
	_expect(_stage == Stage.OUTSIDE, "the player could not walk out of the door (at %s)" % player.global_position)
	if _stage == Stage.INTRO:
		player.place_at(_ground(_porch_point(PORCH_PLAYER)), Vector3.BACK)
		await _physics_frames(2)
	_hold_targets = true
	director.running = false
	player.look_at_point(arena.point("lane") + Vector3(-3.0, 1.2, 0.0))
	await _seconds(1.0)
	await _shot("05_outside")
	await _seconds(4.0)
	var out_count: int = 0
	for ai: SurvivorAI in _friends:
		if ai.controller.global_position.z > _outside_z() - 0.2:
			out_count += 1
	_expect(out_count == _friends.size(), "only %d of %d friends followed out of the door" % [out_count, _friends.size()])
	player.look_at_point(Vector3(-2.0, 1.3, 3.0))
	await _physics_frames(3)
	await _shot("06_party_outside")

	# A body hit, then a head shot.
	for ai: SurvivorAI in _friends:
		ai.active = false
	player.look_at_point(player.eye_position() + Vector3.BACK * 5.0 + Vector3.DOWN * 0.3)
	await _physics_frames(2)
	var ahead: Vector3 = player.global_position + Vector3.BACK * 3.6
	var target: ZombieActor = _test_zombie(ahead)
	target.speed = 0.0
	await _seconds(0.8)
	var health_before: int = int(state.zombies[target.zombie_id]["health"])
	var shot: Dictionary = await _test_fire_at(target.chest_point() + Vector3.DOWN * 0.05)
	var health_after: int = int(state.zombies[target.zombie_id]["health"]) if state.zombies.has(target.zombie_id) else -999
	_expect(shot.get("actor", null) == target and health_after < health_before and state.zombie_alive(target.zombie_id),
			"the body shot did not wound the zombie (hit %s, health %d -> %d)" % [shot, health_before, health_after])
	_expect(CharacterWounds.count(target.rig) >= 1, "the body shot left no wound")
	await _shot("07_body_hit", false, true)
	await _seconds(1.2)
	shot = await _test_fire_at(target.head_point())
	_expect(shot.get("part", &"") == FinaleState.PART_HEAD and not state.zombie_alive(target.zombie_id),
			"the head shot did not kill (hit %s)" % [shot])
	await _shot("08_head_shot", false, true)
	await _seconds(1.1)
	_expect(target.is_down(), "the zombie shot in the head did not fall")
	await _shot("09_fallen")

	# Out of rounds: the slide stays back, the trigger only clicks, then a reload.
	player.look_at_point(player.eye_position() + Vector3(0.6, 2.5, 4.0))
	await _physics_frames(2)
	var guard: int = 0
	while state.rounds_in_magazine(PLAYER_ID) > 0 and guard < 20:
		guard += 1
		_fire_left = 0.0
		_player_fire()
		await _seconds(0.06)
	_fire_left = 0.0
	_player_fire()
	_expect(_pistol.locked_back and _dry_clicks == 1, "an empty pistol did not lock back and click (locked %s, clicks %d)" % [_pistol.locked_back, _dry_clicks])
	player.look_at_point(player.eye_position() + Vector3.BACK * 4.0 + Vector3.DOWN * 0.8)
	await _seconds(0.6)
	await _shot("10_slide_locked")
	_reload()
	await _seconds(config.reload_seconds * 0.4)
	await _shot("11_reload")
	await _seconds(config.reload_seconds * 0.6 + 0.3)
	var expected_rounds: int = mini(config.magazine_size, config.spare_rounds)
	_expect(state.rounds_in_magazine(PLAYER_ID) == expected_rounds and not _pistol.locked_back,
			"the reload gave %d rounds, expected %d" % [state.rounds_in_magazine(PLAYER_ID), expected_rounds])

	# A friend is grabbed; the others must save them.
	var victim: SurvivorAI = _friends[1] if _friends.size() > 1 else null
	for actor: ZombieActor in _actors.duplicate():
		if actor.visible:
			_retire(actor)
	if victim != null:
		for index: int in range(_friends.size()):
			_friends[index].controller.place_at(_ground(player.global_position + Vector3(-2.0 + 2.0 * index, 0.0, 2.0)), Vector3.BACK)
			_friends[index].active = true
		await _physics_frames(2)
		var grabber: ZombieActor = _test_zombie(victim.controller.global_position + Vector3.BACK * 0.7)
		await _physics_frames(2)
		_expect(state.grab(grabber.zombie_id, victim.survivor_id), "the test zombie could not grab a friend")
		player.look_at_point(victim.controller.global_position + Vector3.UP * 1.2)
		await _seconds(0.9)
		await _shot("12_friend_grabbed")
		var wait_left: float = config.grab_seconds + 1.0
		while state.life_of(victim.survivor_id) == FinaleState.Life.GRABBED and wait_left > 0.0:
			await get_tree().physics_frame
			wait_left -= get_physics_process_delta_time()
		_expect(state.is_alive(victim.survivor_id), "nobody saved the grabbed friend in time")
		await _seconds(0.5)
		await _shot("13_friend_saved")

	# The player is grabbed: the red, the bites, struggling; a friend shoves it off.
	for ai: SurvivorAI in _friends:
		ai.active = false
	var biter: ZombieActor = _test_zombie(player.global_position - player.global_basis.z * 0.8)
	await _physics_frames(2)
	_expect(state.grab(biter.zombie_id, PLAYER_ID), "the test zombie could not grab the player")
	await _seconds(1.4)
	_expect(state.bites_of(PLAYER_ID) >= 1, "the zombie holding the player did not bite")
	_expect(_fear > 0.3, "no fear on screen while held (%.2f)" % _fear)
	await _shot("14_player_grabbed", true)
	for _press: int in range(4):
		_struggle()
		await _seconds(0.12)
	shove(biter, player.global_position)
	_expect(state.is_free(PLAYER_ID), "the shove did not free the player")
	await _seconds(1.0)

	# The night grows; nobody gets home. The player is kept free here, so the test decides when they die.
	state.survivors[PLAYER_ID]["immune"] = 999.0
	for ai: SurvivorAI in _friends:
		ai.active = true
	_hold_targets = false
	director.running = true
	director.time = config.phase_starts[config.phase_starts.size() - 1] + 20.0
	await _seconds(7.0)
	_expect(state.living_zombies() >= 6, "the director brought only %d zombies at the end" % state.living_zombies())
	player.look_at_point(Vector3(-2.0, 1.2, 22.0))
	await _physics_frames(3)
	await _shot("15_crowd")
	config.rise_seconds = 2.0
	for ai: SurvivorAI in _friends:
		state.kill_survivor(ai.survivor_id)
	await _seconds(1.0)
	var down_point: Vector3 = _friends[0].controller.global_position if not _friends.is_empty() else player.global_position
	player.look_at_point(down_point + Vector3.UP * 0.3)
	await _physics_frames(3)
	await _shot("16_friends_down")
	await _seconds(config.rise_seconds + ZombieActor.RISE_SECONDS * 0.5)
	await _shot("17_friend_rising")
	await _seconds(ZombieActor.RISE_SECONDS * 0.5 + 0.4)
	_expect(_risen == _friends.size(), "%d of %d dead friends rose" % [_risen, _friends.size()])
	state.kill_survivor(PLAYER_ID)
	_expect(_stage == Stage.DYING and _party_dead_seen, "the player's death did not end the party (stage %d)" % _stage)
	await _seconds(1.2)
	await _shot("18_death_view", true)
	var end_left: float = DEATH_VIEW_SECONDS + config.death_fade_seconds + 2.0
	while not hud.is_end_shown() and end_left > 0.0:
		await get_tree().process_frame
		end_left -= get_process_delta_time()
	await _seconds(1.8)
	_expect(hud.is_end_shown(), "no end card after the death")
	await _shot("19_end_card", true)
	_expect(end_tune_playing(), "the end card's tune does not play")
	_stop_end_tune()
	await _seconds(END_TUNE_FADE_OUT_SEC + 0.3)
	_expect(not end_tune_playing(), "the end card's tune goes on after the card was left")

	await _run_lineup()
	OS.remove_logger(catcher)
	for message: String in catcher.messages:
		_problems.append("engine error: " + message)
	if not audio.missing.is_empty():
		_problems.append("missing sounds: %s" % [audio.missing])
	if _problems.is_empty():
		print("FINALE_OK in %d s" % int((Time.get_ticks_msec() - started) / 1000.0))
		get_tree().quit(0)
	else:
		print("FINALE_FAIL %d problems" % _problems.size())
		for problem: String in _problems:
			print("  ", problem)
		get_tree().quit(1)


## Walks the player on foot to a floor point (looking at it), until within `near` metres or `seconds` run out.
func _test_walk_to(point: Vector3, near: float, seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		var flat: Vector2 = Vector2(point.x - player.global_position.x, point.z - player.global_position.z)
		if flat.length() <= near:
			break
		player.look_at_point(Vector3(point.x, player.eye_position().y, point.z))
		player.set_move(Vector2(0.0, clampf(flat.length() / 0.6, 0.3, 1.0)))
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()
	player.set_move(Vector2.ZERO)


## A still zombie from the pool at `point`, facing the player.
func _test_zombie(point: Vector3) -> ZombieActor:
	var actor: ZombieActor = _take_actor()
	var p: Vector3 = _ground(point)
	_activate(actor, p, player.global_position - p, false)
	actor.speed = 0.0
	return actor


## Aims at `point` and fires at once (the test does not wait for the gun's rhythm).
func _test_fire_at(point: Vector3) -> Dictionary:
	player.look_at_point(point)
	await get_tree().physics_frame
	player.look_at_point(point)
	_fire_left = 0.0
	var camera: Camera3D = player.active_camera()
	if not state.shoot(PLAYER_ID):
		return {}
	_pistol.fire(state.rounds_in_magazine(PLAYER_ID) == 0)
	audio.play(&"pistol_shot")
	return fire_shot(PLAYER_ID, camera.global_position, -camera.global_basis.z, 0.0)


## Living and dead side by side: one face from alive to long dead, then faces of the pool.
func _run_lineup() -> void:
	hud.hide_end()
	hud.set_fade(0.0)
	hud.set_fear(0.0, 0.0)
	for actor: ZombieActor in _actors.duplicate():
		if actor.visible:
			_retire(actor)
	for ai: SurvivorAI in _friends:
		ai.controller.visible = false
	var camera: Camera3D = Camera3D.new()
	camera.fov = 50.0
	camera.far = CAMERA_FAR
	_world.add_child(camera)
	var light: OmniLight3D = OmniLight3D.new()
	light.light_energy = 1.6
	light.omni_range = 9.0
	light.light_cull_mask = ClubhouseRoom.LAYER_DYNAMIC
	_world.add_child(light)
	var base: Vector3 = _ground(Vector3(-2.0, 0.0, 8.0))
	camera.global_position = base + Vector3(0.0, 1.35, 4.6)
	camera.look_at(base + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	camera.make_current()
	light.global_position = base + Vector3(0.6, 2.4, 2.6)
	var look: CharacterAppearance = _friends[0].controller.appearance if not _friends.is_empty() else CharacterAppearance.new()
	var decays: Array[float] = [0.0, 0.35, 0.7, 1.0]
	var row: Array[ZombieActor] = []
	for index: int in range(decays.size()):
		var actor: ZombieActor = _make_actor(look, decays[index], 501)
		row.append(actor)
		actor.place(_ground(base + Vector3(-1.65 + 1.1 * index, 0.0, 0.0)), Vector3.BACK)
	await _physics_frames(3)
	for actor: ZombieActor in row:
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	var last: ZombieActor = row[row.size() - 1]
	CharacterWounds.add(last.rig, last.chest_point() + Vector3.BACK * 0.14, Vector3.BACK, CharacterWounds.Kind.BULLET)
	CharacterWounds.add(last.rig, last.head_point() + Vector3(0.05, 0.0, 0.1), Vector3.BACK, CharacterWounds.Kind.BULLET)
	await _frames(6)
	await _shot("20_lineup_decay")
	for actor: ZombieActor in row:
		actor.visible = false
	var crowd: Array[ZombieActor] = []
	for index: int in range(5):
		var actor: ZombieActor = _pool[index] if index < _pool.size() else null
		if actor == null:
			break
		crowd.append(actor)
	for index: int in range(crowd.size()):
		var actor: ZombieActor = crowd[index]
		actor.recycle()
		actor.visible = true
		actor.process_mode = Node.PROCESS_MODE_INHERIT
		actor.place(_ground(base + Vector3(-2.2 + 1.1 * index, 0.0, 0.0)), Vector3.BACK)
	await _physics_frames(3)
	for actor: ZombieActor in crowd:
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(6)
	await _shot("21_lineup_crowd")


## How far the player's left hand is from the pistol's support point, in metres (the two-handed grip). Read inside
## `skeleton_updated`: outside it the skeleton holds its poses from before the modifiers (the arm's reach).
func _test_support_gap() -> float:
	var hold: CharacterItemHold = player.rig.item_hold()
	var skel: Skeleton3D = hold.get_skeleton() if hold != null else null
	if skel == null:
		return INF
	await skel.skeleton_updated
	var to_view: Transform3D = player.active_camera().global_transform.affine_inverse()
	var shoulder: Vector3 = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("LeftUpperArm")).origin
	var elbow: Vector3 = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("LeftLowerArm")).origin
	var hand: Vector3 = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("LeftHand")).origin
	var right: Vector3 = skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightUpperArm")).origin
	var target: Vector3 = _pistol.global_transform * CharacterItemHold.SUPPORT_POINT
	print("FINALE_TEST grip: shoulder to support %.3f m, arm %.3f m, hand off by %.3f m; in view space left shoulder %s, right shoulder %s, support %s, gun %s" % [
			shoulder.distance_to(target), shoulder.distance_to(elbow) + elbow.distance_to(hand), hand.distance_to(target),
			to_view * shoulder, to_view * right, to_view * target, to_view * _pistol.global_position])
	return hand.distance_to(target)


func _expect(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		print("FINALE_TEST problem: ", problem)


func _fit_test_view() -> void:
	var window_size: Vector2 = Vector2(get_window().size)
	var factor: float = minf(window_size.x / float(TEST_SIZE.x), window_size.y / float(TEST_SIZE.y))
	_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_container.size = Vector2(TEST_SIZE)
	_container.scale = Vector2(factor, factor)


## Saves the 3D view (Full HD) or, with `window`, the whole window with the HUD. `freeze` stops the world while the
## picture is taken (a muzzle flash lasts less than the frames a picture takes).
func _shot(shot_name: String, window: bool = false, freeze: bool = false) -> void:
	if freeze:
		get_tree().paused = true
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image() if window else _world.get_texture().get_image()
	image.save_png(_test_dir.path_join(shot_name + ".png"))
	if freeze:
		get_tree().paused = false


func _frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().process_frame


func _physics_frames(count: int) -> void:
	for _i: int in range(count):
		await get_tree().physics_frame


func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout
