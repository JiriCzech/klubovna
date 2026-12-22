class_name NightYard
extends Node3D
## The yard on the night the evening turns: the finale's arena put over the room in the running evening, the mains
## of the lane and the village dead, a figure tearing at the fuse box by the gate (sparks), and the figures that come
## through the gate to the door and bang on it.
##
## The heavy parts are spread out: `prepare()` asks for the arena's model on a loader thread and makes the bodies
## one per frame while the evening still runs; `go_dark()` puts the arena in at the frame the light dies.

## A render layer of its own for bodies out in the yard: the moon lights them, and not the people in the room.
const LAYER_YARD: int = 4
## A render layer for outdoor arena meshes so the porch lantern lights the outside world without bleeding indoors.
const LAYER_YARD_WORLD: int = 8
const FIGURE_SEEDS: Array[int] = [4069, 4131, 4193, 4255]
const FIGURE_AGES: Array[int] = [25, 40, 60]
const HIDDEN_AT: Vector3 = Vector3(0.0, -60.0, 0.0)
## The fuse box (`exterior.py` `_meter_box`): its top front, where the hands tear and the sparks fly.
const FUSE_BOX: Vector3 = Vector3(-0.62, 0.91, 11.30)
## The figure at the fuse box stands beside it, just behind the fence, so the window sees it from the side.
const FUSE_STAND: Vector3 = Vector3(-0.02, 0.0, 11.42)
## The figures that come: where each starts on the lane and where it stops at the door (`stop`: x = to the side of
## the door's middle, y = out from the wall's inner face, see `_walker_stop`).
const WALKERS: Array[Dictionary] = [
	{"from": Vector3(-8.5, 0.0, 16.8), "stop": Vector2(-0.18, 1.08), "speed": 2.10, "wait": 0.0},
	{"from": Vector3(9.5, 0.0, 16.8), "stop": Vector2(0.28, 1.32), "speed": 1.80, "wait": 0.6},
	{"from": Vector3(-11.5, 0.0, 16.4), "stop": Vector2(-0.05, 1.92), "speed": 1.65, "wait": 1.2},
]
## `ZombieActor` drops its lure 1.5 m before it, so a lure lies this far behind the stop along the walk.
const LURE_PAST: float = 1.5
## Outer face of the front wall / closed door leaf where hands beat from outside (`door_face`).
const DOOR_FACE_OUT: float = 0.36
const DOOR_FACE_HEIGHT: float = 1.25
## Minimum distance out from the room's inner wall plane for banging walkers so they never clip through the door.
const DOOR_MIN_OUT: float = 0.98
const GATE_OPEN_SEC: float = 1.0
const SPARK_GAP: Vector2 = Vector2(0.7, 2.6)
const SPARK_LIGHT_SEC: float = 0.14
const SPARK_ENERGY: float = 5.5
const SPARK_COLOR: Color = Color(0.72, 0.84, 1.0)
const BANG_GAP: Vector2 = Vector2(0.35, 1.5)
const BANG_SOUND: AudioStream = preload("res://assets/sounds/door_knock.wav")
## Heavier bangs (Freesound, CC0), used when they are there.
const BANG_FILES: PackedStringArray = ["res://assets/sounds/police/door_bang_1.ogg", "res://assets/sounds/police/door_bang_2.ogg",
		"res://assets/sounds/police/door_bang_3.ogg"]
const SPARK_SOUND: AudioStream = preload("res://assets/sounds/neon_on.wav")
const INSIDE_FOG_BEGIN: float = 9.0
const DARK_FOG_INSIDE_BEGIN: float = 7.0
const DARK_FOG_OUTSIDE_BEGIN: float = 2.0
const DARK_FOG_END: float = 19.0
const DARK_FOG_DENSITY: float = 1.0
const DARK_FOG_CURVE: float = 0.85
const DARK_FOG_SKY_AFFECT: float = 0.82
const DARK_FOG_COLOR: Color = Color(0.115, 0.14, 0.195)


## Applies the thicker outdoor horror-night fog so figures emerge out of the mist instead of popping in.
static func apply_dark_fog(environment: Environment, outside: bool) -> void:
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = DARK_FOG_COLOR
	environment.fog_light_energy = 1.0
	environment.fog_density = DARK_FOG_DENSITY
	environment.fog_depth_begin = DARK_FOG_OUTSIDE_BEGIN if outside else DARK_FOG_INSIDE_BEGIN
	environment.fog_depth_end = DARK_FOG_END
	environment.fog_depth_curve = DARK_FOG_CURVE
	environment.fog_sky_affect = DARK_FOG_SKY_AFFECT

var arena: FinaleArena = null
## The bodies: [0] tears at the fuse box, the rest come to the door.
var figures: Array[ZombieActor] = []
## Milliseconds the arena took to come in at `go_dark()` (the model, the collision, the navigation).
var dark_msec: int = 0
## The same by part, for the test's report.
var dark_parts: String = ""
var banging: bool = false
## Optional shared combat feedback bundle (wired by `NightGun`).
var feedback: FightFeedback = null
## Single authoritative combat state (health, grabs, bites, kills). Injected by `NightFight` or defaulted in `prepare()`.
var state: FinaleState = null

var _room: ClubhouseRoom = null
var _config: FinaleConfig = null
var _catalog: CharacterCatalog = null
var _audio: FinaleAudio = null
var _arena_requested: bool = false
var _preparing: bool = false
var _dark: bool = false
var _gate_body: StaticBody3D = null
var _gate_zone: InteractZone = null
var _gate_zone_rest: Transform3D = Transform3D.IDENTITY
var _gate_hinge: Vector3 = Vector3.ZERO
var _sent: bool = false
var _sent_for: float = 0.0
var _started: Array[bool] = []
var _arrived: Array[bool] = []
var _gate_amount: float = 0.0
var _sparks: GPUParticles3D = null
var _spark_light: OmniLight3D = null
var _spark_left: float = 1.0
var _spark_light_left: float = 0.0
var _spark_sound: AudioStreamPlayer3D = null
var _bang_sound: AudioStreamPlayer3D = null
var _bang_left: float = 0.0
var _bangs: Array[AudioStream] = []
## The figure reaching in through a window, null before.
var window_figure: ZombieActor = null
## How far it was lifted to stand in the window (m), and the step it stands on.
var window_lift: float = 0.0
var _window_step: StaticBody3D = null
var _window_rim_light: OmniLight3D = null
## The bodies that come running later (the ones that run the policeman down).
var horde: Array[ZombieActor] = []
var _horde_wanted: int = 0
var _horde_sent: int = 0
var _next_zombie_id: int = 100
## When each body was shot down (ticks, ms), and how many were in all.
var _fell_at: Dictionary[int, int] = {}
var kills: int = 0
## Entries: places dropped because they lie off the walkable ground, and times a place in plain view had to be used.
var entries_off: int = 0
var entries_seen: int = 0
var _entries: Array[Vector3] = []
## Where every figure is drawn to (the police car), INF while they keep to the house.
var _drawn_to: Vector3 = Vector3.INF
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## How long a body shot down lies before `send_body()` may take it again (ms).
const CORPSE_MSEC: int = 9000
## Entries (see `pick_entry`): more places than the arena's own (the lane's ends, the road, the yard's corners and
## the lane's far sides), how far a place may lie from the walkable ground (m), how near to the goal it may be,
## how near to it a way must end, and how much room a body needs on it.
const EXTRA_ENTRIES: Array[Vector3] = [Vector3(-18.5, 0.0, 16.5), Vector3(11.5, 0.0, 16.5), Vector3(-2.0, 0.0, 34.0),
		Vector3(-4.5, 0.0, 36.0), Vector3(-12.0, 0.0, 19.5), Vector3(6.0, 0.0, 19.5), Vector3(-10.0, 0.0, 12.5),
		Vector3(8.0, 0.0, 12.5)]
const ENTRY_SNAP: float = 1.0
const ENTRY_MIN_DISTANCE: float = 9.0
const ENTRY_REACH: float = 2.0
const ENTRY_CLEAR: float = 1.6
## How far outside the window's glass the figure at a window stands (`window_stand` counts from the wall's inner face).
const WINDOW_STAND_PAST_GLASS: float = 0.505
## The chest of the one at the window is this far under the window's middle.
const WINDOW_CHEST_BELOW: float = 0.22


func setup(room: ClubhouseRoom) -> void:
	_room = room
	_rng.seed = 2611


## Asks for the arena's model on a loader thread ahead of time, without making any zombies. Safe to call twice.
func preload_arena() -> void:
	if _arena_requested or not FinaleArena.assets_available():
		return
	_arena_requested = true
	ResourceLoader.load_threaded_request(FinaleArena.ASSET_DIR + "arena.glb")


## Starts getting ready while the evening still runs. Safe to call twice.
func prepare() -> void:
	if _preparing or not FinaleArena.assets_available():
		return
	_preparing = true
	preload_arena()
	_config = FinaleConfig.load_default()
	if state == null:
		state = FinaleState.new(_config)
	_catalog = CharacterCatalog.load_default()
	_audio = FinaleAudio.new()
	_audio.name = "Audio"
	add_child(_audio)


## Replaces the authoritative `FinaleState` used for zombie health and grabs (called by `NightFight`).
func set_state(new_state: FinaleState) -> void:
	state = new_state
	for actor: ZombieActor in figures:
		if actor.visible and actor.is_active():
			_register_actor(actor)
	for actor: ZombieActor in horde:
		if actor.visible and actor.is_active():
			_register_actor(actor)


func _register_actor(actor: ZombieActor) -> void:
	if state == null or actor == null:
		return
	if actor.zombie_id > 0:
		state.remove_zombie(actor.zombie_id)
	actor.zombie_id = _next_zombie_id
	_next_zombie_id += 1
	state.add_zombie(actor.zombie_id, actor.kind)


func has_arena() -> bool:
	return arena != null


func gate_position() -> Vector3:
	return arena.point("gate_middle") if arena != null else Vector3.ZERO


## Builds the outdoor yard for a quiet evening walk outside (lit village, porch light, closed gate, no wrecks).
func ensure_evening_yard(stove_lit: bool, window_light: float, power_on: bool = true) -> bool:
	if arena != null:
		return true
	if not FinaleArena.assets_available():
		return false
	preload_arena()
	arena = FinaleArena.new()
	arena.name = "Arena"
	arena.gate_open = false
	add_child(arena)
	if not arena.setup(_room):
		arena.queue_free()
		arena = null
		return false
	arena.add_world_layer_bit(LAYER_YARD_WORLD)
	arena.set_aftermath(false)
	if arena.moon != null:
		arena.moon.light_cull_mask = LAYER_YARD
		arena.moon.light_energy = FinaleArena.MOON_ENERGY
	for lamp_id: String in arena.lamps:
		arena.lamps[lamp_id].light_cull_mask = (LAYER_YARD | LAYER_YARD_WORLD) if lamp_id == "porch" else LAYER_YARD
	if _room.environment != null:
		apply_dark_fog(_room.environment, false)
	_build_gate_controls()
	sync_evening(stove_lit, window_light, power_on)
	return true


## Updates the quiet evening lights and chimney smoke in the already-loaded yard.
func sync_evening(stove_lit: bool, window_light: float, power_on: bool) -> void:
	if arena == null or _dark:
		return
	arena.set_house_smoke(stove_lit)
	arena.set_window_light(window_light if power_on else 0.0)
	arena.set_porch_light(1.0 if power_on else 0.0)
	arena.set_street_power(1.0 if power_on else 0.0)


## Turns the fence gate leaf and updates its interact zone and doorway-layer collider.
func set_gate_open(amount: float, allow_solid: bool = true) -> void:
	if arena == null:
		return
	arena.set_gate_open(amount)
	var actual: float = arena.get_gate_open()
	if _gate_zone != null:
		var turned: Transform3D = Transform3D(Basis.IDENTITY, _gate_hinge) \
				* Transform3D(Basis(Vector3.UP, deg_to_rad(FinaleArena.GATE_OPEN_DEG * actual)), Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -_gate_hinge)
		_gate_zone.transform = turned * _gate_zone_rest
	if _gate_body != null:
		_gate_body.collision_layer = 0 if (actual >= 0.55 or not allow_solid) else ClubhouseRoom.PHYSICS_DOORWAY


func _build_gate_controls() -> void:
	var mid: Vector3 = arena.point("gate_middle")
	_gate_hinge = arena.point("gate_hinge")
	_gate_body = StaticBody3D.new()
	_gate_body.name = "GateLeafBody"
	_gate_body.collision_layer = ClubhouseRoom.PHYSICS_DOORWAY
	_gate_body.collision_mask = 0
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.72, 1.20, 0.16)
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3(mid.x, mid.y + 0.60, mid.z)
	_gate_body.add_child(shape)
	arena.add_child(_gate_body)
	_gate_zone_rest = Transform3D(Basis.IDENTITY, Vector3(mid.x, mid.y + 0.62, mid.z))
	_gate_zone = InteractZone.create(InteractZone.KIND_GATE, "", Vector3(1.72, 1.25, 0.46), _gate_zone_rest)
	arena.add_child(_gate_zone)


func is_ready() -> bool:
	return _preparing and figures.size() >= WALKERS.size() + 1


func is_dark() -> bool:
	return _dark


## The mains die: the arena comes in over the room with every lamp, window and light pool dead, and the figure
## stands at the fuse box. `stove_lit`: smoke rises from the chimney.
func go_dark(stove_lit: bool) -> void:
	if _dark or not FinaleArena.assets_available():
		return
	prepare()
	while figures.size() < WALKERS.size() + 1:
		_make_figure()
	var began: int = Time.get_ticks_msec()
	var setup_msec: int = 0
	if arena == null:
		if not ensure_evening_yard(stove_lit, 0.0, false):
			return
		setup_msec = Time.get_ticks_msec() - began
	_dark = true
	arena.set_street_power(0.0)
	arena.set_porch_light(0.0)
	arena.set_window_light(0.0)
	arena.set_aftermath(false)
	arena.set_house_smoke(stove_lit)
	_gate_amount = arena.get_gate_open()
	if _gate_zone != null:
		_gate_zone.collision_layer = 0
	if _room.environment != null:
		apply_dark_fog(_room.environment, false)
	var before_bake: int = Time.get_ticks_msec()
	arena.bake_navigation()
	dark_parts = "model and collision %d ms, navigation %d ms" % [setup_msec, Time.get_ticks_msec() - before_bake]
	_build_sparks()
	_build_sounds()
	var tearer: ZombieActor = figures[0]
	_wake(tearer, FUSE_STAND, Vector3(FUSE_BOX.x - FUSE_STAND.x, 0.0, FUSE_BOX.z - FUSE_STAND.z))
	if tearer.action != null:
		tearer.action.reach = 1.0
		tearer.action.reach_point = FUSE_BOX
	dark_msec = Time.get_ticks_msec() - began


## The figures set off from the lane, through the gate, to the door.
func send_figures() -> void:
	if _sent or not _dark:
		return
	_sent = true
	_sent_for = 0.0
	_started.resize(WALKERS.size())
	_arrived.resize(WALKERS.size())
	_started.fill(false)
	_arrived.fill(false)


## A figure stands at the door.
func at_door() -> bool:
	return _arrived.has(true)


## A blow of the hammer inside is answered from outside: the next bang comes at once.
func answer_blow() -> void:
	if banging:
		_bang_left = minf(_bang_left, _rng.randf_range(0.12, 0.3))


## The middle of the door's leaf from outside, where the ones at the door beat on it.
func door_face() -> Vector3:
	return _room.door_outside(DOOR_FACE_OUT) + Vector3.UP * DOOR_FACE_HEIGHT


## How far out from a wall's inner face its window's glass stands, and how far out the figure at it.
func glass_depth() -> float:
	return _room.glass_depth()


func window_stand() -> float:
	return _room.glass_depth() + WINDOW_STAND_PAST_GLASS


## A figure comes to a window from outside and reaches in through it: `centre` is the window's middle on the
## wall, `inward` points into the room. It is the last walker, taken from the door (nobody sees it go).
func reach_through_window(centre: Vector3, inward: Vector3) -> void:
	if window_figure == null:
		stand_at_window(centre, inward)
	if window_figure == null or window_figure.action == null:
		return
	window_figure.action.reach = 1.0
	window_figure.action.reach_point = centre + inward * 0.30 + Vector3.DOWN * 0.12


## The figure comes to the window and stands at the glass, its hands up to the pane. The ground outside lies
## lower than the room's floor: it stands on a step nobody sees, so that its chest is `WINDOW_CHEST_BELOW` under
## the window's middle and the head and the arms fill the window. Null when there is nobody to send.
func stand_at_window(centre: Vector3, inward: Vector3) -> ZombieActor:
	if not _dark or figures.is_empty():
		return null
	var index: int = WALKERS.size() - 1
	var actor: ZombieActor = figures[index + 1]
	if _started.size() > index:
		_started[index] = true
		_arrived[index] = true
	actor.lure = Vector3.INF
	_wake(actor, centre - inward * window_stand(), inward)
	window_lift = clampf(centre.y - WINDOW_CHEST_BELOW - actor.chest_point().y, 0.0, 1.0)
	if window_lift > 0.02:
		if _window_step == null:
			_window_step = StaticBody3D.new()
			_window_step.name = "WindowStep"
			_window_step.collision_layer = ClubhouseRoom.PHYSICS_WORLD
			_window_step.collision_mask = 0
			var shape: CollisionShape3D = CollisionShape3D.new()
			var box: BoxShape3D = BoxShape3D.new()
			box.size = Vector3(1.0, 0.2, 0.7)
			shape.shape = box
			_window_step.add_child(shape)
			add_child(_window_step)
		_window_step.global_transform = Transform3D(Basis.looking_at(inward, Vector3.UP),
				actor.global_position + Vector3.UP * (window_lift - 0.1))
		actor.global_position += Vector3.UP * (window_lift + 0.01)
	if actor.action != null:
		actor.action.reach = 0.7
		actor.action.reach_point = centre - inward * 0.30
	if _window_rim_light == null:
		_window_rim_light = OmniLight3D.new()
		_window_rim_light.name = "WindowRimLight"
		_window_rim_light.light_color = Color(0.58, 0.74, 1.0)
		_window_rim_light.light_energy = 1.6
		_window_rim_light.omni_range = 3.4
		_window_rim_light.shadow_enabled = false
		_window_rim_light.light_cull_mask = LAYER_YARD
		add_child(_window_rim_light)
	_window_rim_light.global_position = centre - inward * 0.85 + Vector3.UP * 0.45
	_window_rim_light.visible = true
	window_figure = actor
	return actor


## A round (or a blow) lands on one of the dead out here: `FinaleState` owns the health, the body answers.
## True when it died.
func hit_figure(actor: ZombieActor, part: StringName, point: Vector3, normal: Vector3, direction: Vector3,
		damage_scale: float = 1.0, bone_name: String = "", point_blank: bool = false, streak_level: int = 0) -> bool:
	if actor == null or not actor.is_active() or _config == null:
		return false
	if state == null:
		state = FinaleState.new(_config)
	if actor.zombie_id <= 0 or not state.zombies.has(actor.zombie_id):
		_register_actor(actor)
	var result: Dictionary = state.hit_zombie(actor.zombie_id, part, damage_scale)
	var killed: bool = bool(result["killed"])
	if not killed and part != FinaleState.PART_LIMB and state.holding(actor.zombie_id) != 0:
		state.release(actor.zombie_id)
	var head: bool = part == FinaleState.PART_HEAD
	actor.take_hit(part, point, normal, direction, killed, bone_name, point_blank)
	if killed:
		_fell_at[actor.get_instance_id()] = Time.get_ticks_msec()
		kills += 1
	if feedback != null:
		var tier: FightFeedback.Tier = FightFeedback.Tier.HEAD_KILL if (killed and head) \
				else (FightFeedback.Tier.KILL if killed else FightFeedback.Tier.HIT)
		feedback.fire(tier, point, normal, direction, head, streak_level)
	else:
		CharacterWounds.spray(get_parent(), point, (direction * 0.7 + normal * 0.3).normalized(), 26 if head else 16, head)
		if _audio != null:
			var sound: StringName = StringName("hit_head_%d" % _rng.randi_range(1, 2)) if head \
					else StringName("hit_flesh_%d" % _rng.randi_range(1, 5))
			_audio.play_at(sound, point, -1.0, _rng.randf_range(0.9, 1.1), 3.0)
	return killed


## The figures that came to the house and still stand (the one at the fuse box, the ones at the door and the window).
func living_figures() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	for index: int in range(mini(figures.size(), WALKERS.size() + 1)):
		var actor: ZombieActor = figures[index]
		if actor.visible and actor.is_active():
			out.append(actor)
	return out


## Something out there draws every one of the dead away (the police car): they leave the door, the window and the
## fuse box and go to `point`. The banging and the sparks stop.
func release_to(point: Vector3) -> void:
	if not _dark:
		return
	_drawn_to = point
	set_banging(false)
	_spark_left = INF
	window_figure = null
	if _window_rim_light != null:
		_window_rim_light.visible = false
	var all: Array[ZombieActor] = living_figures()
	all.append_array(living_horde())
	for actor: ZombieActor in all:
		if not actor.is_active() or actor.is_holding():
			continue
		if actor.action != null:
			actor.action.reach = 0.0
		actor.lure = Vector3.INF
		actor.speed = maxf(actor.speed, 1.55)
		actor.hear(point)


## More bodies for later (the ones that run the policeman down), made one a frame.
func prepare_horde(count: int) -> void:
	_horde_wanted = maxi(_horde_wanted, count)


## The next bodies of the horde come out of the dark from `starts` to `point`, walking or running.
func send_horde(starts: Array[Vector3], point: Vector3, running: bool) -> void:
	if not _dark:
		return
	var first: int = _horde_sent
	while horde.size() < mini(_horde_wanted, first + starts.size()):
		_make_horde_body()
	for index: int in range(starts.size()):
		if first + index >= horde.size():
			break
		var actor: ZombieActor = horde[first + index]
		var from: Vector3 = arena.on_navigation(_ground(starts[index]))
		_wake(actor, from, point - from)
		if running:
			actor.runner = true
			actor.speed = _config.runner_speed * _rng.randf_range(0.85, 1.05)
		else:
			actor.speed = maxf(actor.speed, 1.65)
		actor.hear(point)
		_horde_sent += 1


## One body of the horde comes from `from` and goes for `point` (range stream or waves). Keeps up to `max_corpses`
## lying when possible, preferring corpses out of the camera's view. When `use_lure` is false, the caller calls `hunt()`.
func send_body(from: Vector3, point: Vector3, running: bool, camera: Camera3D = null,
		kind: StringName = &"common", use_lure: bool = true) -> ZombieActor:
	if not _dark:
		return null
	if horde.size() < _horde_wanted:
		_make_horde_body()
	var pick: ZombieActor = null
	var oldest_unseen: ZombieActor = null
	var oldest_unseen_at: int = 0
	var oldest_any: ZombieActor = null
	var oldest_any_at: int = 0
	var down_count: int = 0
	for actor: ZombieActor in horde:
		if not actor.visible:
			pick = actor
			break
		if actor.is_down():
			down_count += 1
			var at: int = int(_fell_at.get(actor.get_instance_id(), 0))
			if oldest_any == null or at < oldest_any_at:
				oldest_any = actor
				oldest_any_at = at
			if camera == null or not camera.is_position_in_frustum(actor.global_position + Vector3.UP * 0.25):
				if oldest_unseen == null or at < oldest_unseen_at:
					oldest_unseen = actor
					oldest_unseen_at = at
	if pick == null:
		var max_corpses: int = _config.max_corpses if _config != null else 20
		var chosen: ZombieActor = oldest_unseen if oldest_unseen != null else oldest_any
		var chosen_at: int = oldest_unseen_at if oldest_unseen != null else oldest_any_at
		if chosen == null:
			return null
		if down_count <= max_corpses and Time.get_ticks_msec() - chosen_at < CORPSE_MSEC:
			return null
		pick = chosen
	var start: Vector3 = arena.on_navigation(_ground(from))
	if pick.visible:
		CharacterWounds.clear(pick.rig)          # it comes again as somebody new
	var resolved_kind: StringName = &"runner" if (running and kind == &"common") else kind
	_wake(pick, start, point - start, resolved_kind)
	if use_lure:
		pick.hear(point)
	return pick


## Picks an unseen entry point biased toward `side_dir` from `toward` (falls back to any unseen entry).
func pick_entry_side(camera: Camera3D, toward: Vector3, side_dir: Vector3) -> Vector3:
	var flat_side: Vector3 = Vector3(side_dir.x, 0.0, side_dir.z)
	if flat_side.length() < 0.01:
		return pick_entry(camera, toward)
	flat_side = flat_side.normalized()
	var map: RID = arena.get_world_3d().navigation_map
	var goal: Vector3 = arena.on_navigation(toward)
	var preferred: Array[Vector3] = []
	for point: Vector3 in entry_points():
		var delta: Vector3 = Vector3(point.x - toward.x, 0.0, point.z - toward.z)
		var distance: float = delta.length()
		if distance < ENTRY_MIN_DISTANCE or _entry_taken(point):
			continue
		if (delta / distance).dot(flat_side) < 0.25:
			continue
		var path: PackedVector3Array = NavigationServer3D.map_get_path(map, point, goal, true)
		if path.is_empty() or path[path.size() - 1].distance_to(goal) > ENTRY_REACH:
			continue
		if not entry_seen(camera, point):
			preferred.append(point)
	if not preferred.is_empty():
		return preferred[_rng.randi_range(0, preferred.size() - 1)]
	return pick_entry(camera, toward)


## The places the dead may set off from: the arena's spawn points and `EXTRA_ENTRIES` that lie on the walkable
## ground (some of the arena's do not: faillog 2026-12-11 and 2026-12-13). Empty until the navigation map is ready.
func entry_points() -> Array[Vector3]:
	if not _entries.is_empty() or arena == null \
			or NavigationServer3D.map_get_iteration_id(arena.get_world_3d().navigation_map) == 0:
		return _entries
	var wanted: Array[Vector3] = []
	for group: String in arena.spawn_groups():
		wanted.append_array(arena.spawn_points(group))
	wanted.append_array(EXTRA_ENTRIES)
	for point: Vector3 in wanted:
		var ground: Vector3 = _ground(point)
		var on_mesh: Vector3 = arena.on_navigation(ground)
		if Vector2(on_mesh.x - ground.x, on_mesh.z - ground.z).length() <= ENTRY_SNAP and absf(on_mesh.y - ground.y) <= 0.6:
			_entries.append(on_mesh)
		else:
			entries_off += 1
	return _entries


## Somebody standing at `point` would be seen by `camera`: a part of them is in the picture with nothing of the
## world in the way. (Fog does not count: the arena is smaller than the fog is deep.)
func entry_seen(camera: Camera3D, point: Vector3) -> bool:
	var side: Vector3 = camera.global_basis.x * 0.5
	for probe: Vector3 in [Vector3.UP * 0.2, Vector3.UP * 1.0, Vector3.UP * 1.7, Vector3.UP * 1.0 + side, Vector3.UP * 1.0 - side]:
		var at: Vector3 = point + probe
		if not camera.is_position_in_frustum(at):
			continue
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(camera.global_position, at)
		query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
		if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			return true
	return false


## Where the next one of the dead sets off from to reach `toward`: a place the camera does not see, at least
## `ENTRY_MIN_DISTANCE` away, with a way to `toward` and nobody standing on it. When every such place is in view,
## the farthest one (counted in `entries_seen`). `Vector3.INF` when there is none at all.
func pick_entry(camera: Camera3D, toward: Vector3) -> Vector3:
	var map: RID = arena.get_world_3d().navigation_map
	var goal: Vector3 = arena.on_navigation(toward)
	var unseen: Array[Vector3] = []
	var farthest: Vector3 = Vector3.INF
	var farthest_at: float = -1.0
	for point: Vector3 in entry_points():
		var distance: float = Vector2(point.x - toward.x, point.z - toward.z).length()
		if distance < ENTRY_MIN_DISTANCE or _entry_taken(point):
			continue
		var path: PackedVector3Array = NavigationServer3D.map_get_path(map, point, goal, true)
		if path.is_empty() or path[path.size() - 1].distance_to(goal) > ENTRY_REACH:
			continue
		if not entry_seen(camera, point):
			unseen.append(point)
		elif distance > farthest_at:
			farthest_at = distance
			farthest = point
	if not unseen.is_empty():
		return unseen[_rng.randi_range(0, unseen.size() - 1)]
	if farthest != Vector3.INF:
		entries_seen += 1
	return farthest


func _entry_taken(point: Vector3) -> bool:
	for actor: ZombieActor in horde:
		if actor.visible and actor.is_active() and actor.global_position.distance_to(point) < ENTRY_CLEAR:
			return true
	return false


## The bodies of the horde that are out and still stand.
func living_horde() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	for index: int in range(mini(_horde_sent, horde.size())):
		if horde[index].visible and horde[index].is_active():
			out.append(horde[index])
	return out


func _make_horde_body() -> void:
	var before: int = figures.size()
	_make_figure()
	if figures.size() > before:
		horde.append(figures.pop_back())


## Marks a body (and what it holds) as out in the yard: the moon and the yard's lamps light it.
static func mark_yard(node: Node) -> void:
	_mark_yard(node)


## Switches a body (or carried prop) between the room's dynamic lights and the moon/yard lamps.
static func set_yard_lit(node: Node, outside: bool) -> void:
	if node is VisualInstance3D:
		var visual: VisualInstance3D = node
		var next_layers: int = (visual.layers & ~ClubhouseRoom.LAYER_DYNAMIC) | LAYER_YARD if outside \
				else (visual.layers & ~LAYER_YARD) | ClubhouseRoom.LAYER_DYNAMIC
		if visual.layers != next_layers:
			var was_visible: bool = visual.visible and visual.is_inside_tree()
			if was_visible:
				visual.visible = false
			visual.layers = next_layers
			if was_visible:
				visual.visible = true
	for child: Node in node.get_children():
		set_yard_lit(child, outside)


## The figures at the door bang on it (or stop).
func set_banging(on: bool) -> void:
	banging = on
	_bang_left = 0.2


func _process(delta: float) -> void:
	if _preparing and not _dark and figures.size() < WALKERS.size() + 1:
		_make_figure()          # one body a frame (about 65 ms each)
	if not _dark:
		return
	if horde.size() < _horde_wanted:
		_make_horde_body()          # one body a frame
	if _drawn_to != Vector3.INF:
		# A lure is dropped a little before its point: the ones still far from it are sent on.
		for actor: ZombieActor in living_figures():
			if actor.lure == Vector3.INF and Vector2(actor.global_position.x - _drawn_to.x, actor.global_position.z - _drawn_to.z).length() > 2.2:
				actor.hear(_drawn_to)
		return
	_tick_sparks(delta)
	if _sent:
		_tick_walkers(delta)
	if banging:
		_tick_banging(delta)


func _make_figure() -> void:
	if _catalog == null:
		return
	# The horde's bodies are taken out of `figures` once made: counted in, so that each gets its own looks.
	var index: int = figures.size() + horde.size()
	var actor: ZombieActor = ZombieActor.new()
	actor.name = "Figure_%d" % index
	actor.appearance = CharacterGenerator.random_appearance(FIGURE_SEEDS[index % FIGURE_SEEDS.size()] + floori(float(index) / float(FIGURE_SEEDS.size())) * 311,
			_catalog, FIGURE_AGES)
	actor.config = _config
	actor.decay = 0.9
	actor.look_seed = 700 + index * 7919
	actor.audio = _audio
	actor.position = HIDDEN_AT + Vector3(float(index) * 2.0, 0.0, 0.0)
	add_child(actor)
	_mark_yard(actor)
	actor.visible = false
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	figures.append(actor)


static func _mark_yard(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= LAYER_YARD
	for child: Node in node.get_children():
		_mark_yard(child)


func _wake(actor: ZombieActor, point: Vector3, facing: Vector3, kind: StringName = &"common") -> void:
	actor.process_mode = Node.PROCESS_MODE_INHERIT
	actor.visible = true
	actor.recycle()
	actor.apply_kind(kind)
	_register_actor(actor)
	actor.place(_ground(point), facing)


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, arena.ground_height(p.x, p.z, p.y) + 0.02, p.z)


func _tick_walkers(delta: float) -> void:
	_sent_for += delta
	if _gate_amount < 1.0:
		_gate_amount = minf(_gate_amount + delta / GATE_OPEN_SEC, 1.0)
		set_gate_open(smoothstep(0.0, 1.0, _gate_amount))
	for index: int in range(WALKERS.size()):
		var walker: Dictionary = WALKERS[index]
		var actor: ZombieActor = figures[index + 1]
		if actor == window_figure:
			continue
		var stop: Vector3 = _walker_stop(walker)
		if not _started[index]:
			if _sent_for < float(walker["wait"]):
				continue
			_started[index] = true
			var from: Vector3 = arena.on_navigation(_ground(walker["from"]))
			_wake(actor, from, stop - from)
			actor.speed = float(walker["speed"])
			# Through the gate first, then on to the door.
			actor.hear(_past(from, arena.point("gate_middle")))
			continue
		var min_z: float = _room.door_outside(DOOR_MIN_OUT).z
		if _arrived[index]:
			if actor.global_position.z < min_z:
				actor.global_position.z = min_z
			continue
		var flat: Vector2 = Vector2(actor.global_position.x - stop.x, actor.global_position.z - stop.z)
		var reached_porch: bool = flat.length() < 0.6 or (absf(actor.global_position.x - stop.x) < 1.15 and actor.global_position.z <= stop.z + 0.16)
		if reached_porch:
			_arrived[index] = true
			actor.lure = Vector3.INF
			var clamped: Vector3 = actor.global_position
			clamped.z = maxf(clamped.z, min_z)
			actor.place(clamped, door_face() - clamped)
			actor._set_mode(ZombieActor.Mode.IDLE)
			if actor.action != null:
				actor.action.reach = 1.0
				actor.action.reach_point = door_face() + Vector3(float(index) * 0.22 - 0.22, 0.1 * float(index), 0.0)
		elif actor.lure == Vector3.INF:
			actor.hear(_past(actor.global_position, stop))


## Where a walker stops at the door, on the floor's level.
func _walker_stop(walker: Dictionary) -> Vector3:
	var at: Vector2 = walker["stop"]
	return _room.door_outside(at.y) + Vector3(at.x, 0.0, 0.0)


## A lure for a walk from `from` that ends at `stop` (see LURE_PAST).
func _past(from: Vector3, stop: Vector3) -> Vector3:
	var way: Vector3 = Vector3(stop.x - from.x, 0.0, stop.z - from.z)
	if way.length() < 0.01:
		return stop
	return stop + way.normalized() * (LURE_PAST - 0.05)


func _build_sparks() -> void:
	_sparks = GPUParticles3D.new()
	_sparks.name = "Sparks"
	_sparks.amount = 26
	_sparks.lifetime = 0.55
	_sparks.one_shot = true
	_sparks.explosiveness = 0.92
	_sparks.emitting = false
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 1.0, 0.25)
	process.spread = 70.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 3.6
	process.gravity = Vector3(0.0, -7.5, 0.0)
	process.scale_min = 0.5
	process.scale_max = 1.2
	_sparks.process_material = process
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.035, 0.035)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.6, 1.9, 2.6)
	quad.material = mat
	_sparks.draw_pass_1 = quad
	add_child(_sparks)
	_sparks.global_position = FUSE_BOX
	_spark_light = OmniLight3D.new()
	_spark_light.name = "SparkLight"
	_spark_light.light_color = SPARK_COLOR
	_spark_light.light_energy = 0.0
	_spark_light.omni_range = 7.0
	_spark_light.omni_attenuation = 1.3
	_spark_light.shadow_enabled = false
	_spark_light.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC | LAYER_YARD
	add_child(_spark_light)
	_spark_light.global_position = FUSE_BOX + Vector3(0.0, 0.25, 0.2)


func _build_sounds() -> void:
	_spark_sound = AudioStreamPlayer3D.new()
	_spark_sound.name = "SparkSound"
	_spark_sound.stream = SPARK_SOUND
	_spark_sound.unit_size = 3.0
	_spark_sound.max_distance = 40.0
	_spark_sound.volume_db = -10.0
	add_child(_spark_sound)
	_spark_sound.global_position = FUSE_BOX
	_bang_sound = AudioStreamPlayer3D.new()
	_bang_sound.name = "BangSound"
	_bang_sound.stream = BANG_SOUND
	_bang_sound.unit_size = 5.0
	_bang_sound.max_distance = 30.0
	_bang_sound.volume_db = 5.0
	add_child(_bang_sound)
	_bang_sound.global_position = door_face()
	for path: String in BANG_FILES:
		if ResourceLoader.exists(path):
			_bangs.append(load(path) as AudioStream)


## The fuse box spits sparks at uneven moments: a burst, a flash of cold light on the figure, a crackle.
func _tick_sparks(delta: float) -> void:
	if _spark_light_left > 0.0:
		_spark_light_left -= delta
		_spark_light.light_energy = SPARK_ENERGY * clampf(_spark_light_left / SPARK_LIGHT_SEC, 0.0, 1.0)
	_spark_left -= delta
	if _spark_left > 0.0:
		return
	_spark_left = _rng.randf_range(SPARK_GAP.x, SPARK_GAP.y)
	_sparks.restart()
	_sparks.emitting = true
	_spark_light_left = SPARK_LIGHT_SEC * _rng.randf_range(0.8, 1.6)
	_spark_sound.pitch_scale = _rng.randf_range(1.3, 1.9)
	_spark_sound.play()
	if figures[0].action != null:
		figures[0].action.impulse(Vector3.BACK, 0.5)


func _tick_banging(delta: float) -> void:
	_bang_left -= delta
	if _bang_left > 0.0:
		return
	_bang_left = _rng.randf_range(BANG_GAP.x, BANG_GAP.y)
	if not _bangs.is_empty():
		_bang_sound.stream = _bangs[_rng.randi_range(0, _bangs.size() - 1)]
		_bang_sound.pitch_scale = _rng.randf_range(0.88, 1.06)
	else:
		_bang_sound.pitch_scale = _rng.randf_range(0.5, 0.68)
	_bang_sound.volume_db = _rng.randf_range(2.0, 7.0)
	_bang_sound.play()
