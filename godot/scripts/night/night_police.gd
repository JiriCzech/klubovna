class_name NightPolice
extends Node3D
## The policeman of the night the evening turns (plan_konec_vecera, step K5): a patrol car drives up the lane with its
## siren and beacon, the dead leave the door for it, the policeman gets out and shoots them down one by one, calls
## for help on the radio, and is run down from the dark by more of them. Then it is quiet, the beacon still turns.
##
## Everything is seen from inside the house (through the gaps between the boards), so the lights that reach the
## room are made here too: blue flashes thrown in through the front window.
##
## In a network game the host plays it and tells when each part begins, each round and the policeman's fall; a mirror
## plays the same parts from there and waits at the end of each. The car's later moves (the hood, the door, the drive:
## `open_hood()` to `set_car_pose()`, `take_policeman_for_rise()`) are not sent from here: `NightFight` calls them
## on every computer.

signal finished
## Somebody outside says something (the policeman): the name for the subtitle and the line.
signal said(speaker: String, text: String)
## Something the other computers must show (multiplayer contract).
signal net_out(what: StringName, args: Array, except: int)

enum Phase { IDLE, APPROACH, DRIVE, ARRIVED, SHOOT, RADIO, HORDE, DOWN, SILENCE, DONE }

const CAR_SCENE: String = "res://assets/arena/police_car.glb"
const CAR_JSON: String = "res://assets/arena/police_car.json"
const SOUND_DIR: String = "res://assets/sounds/police/"
const SPEAKER: String = "Policista"
const LINE_HALT: String = "Policie! Zůstaňte stát!"
const LINE_RADIO: String = "Centrálo, je jich tu víc! Pošlete…"
const LINE_HELP: String = "Pomozte mi…"
## The lane: distant approach start, close drive-in start, and stop point across from the gate.
const CAR_FAR: Vector3 = Vector3(-118.0, 0.0, 16.6)
const CAR_FROM: Vector3 = Vector3(-44.0, 0.0, 16.6)
const CAR_STOP: Vector3 = Vector3(-4.9, 0.0, 15.7)
## Its nose turns a little towards the house as it stops.
const STOP_TURN_DEG: float = 16.0
const APPROACH_SEC: float = 7.0
const APPROACH_SIREN_DB_START: float = -18.0
const DRIVE_SEC: float = 4.2
const NOTICED_AT: float = 2.0
const DOOR_AT: float = 0.18
const DOOR_SEC: float = 0.30
const OUT_AT: float = 0.58
const SIREN_OFF_AT: float = 0.82
const HALT_AT: float = 0.88
const SHOOT_AT: float = 1.38
## Local standing point outside the open driver door, cleanly behind the 62-deg open door blade (hinge at z=-1.175).
const DRIVER_STAND_LOCAL: Vector3 = Vector3(-1.58, 0.0, 0.10)
## More of them come up the lane while he shoots: walkers, from both ends.
const WAVE_FROM: Array[Vector3] = [Vector3(-15.5, 0.0, 16.8), Vector3(8.5, 0.0, 17.0)]
const WAVE_AT: float = 0.35
const SHOOT_MOST_SEC: float = 6.5
const SHOT_GAP: Vector2 = Vector2(0.18, 0.32)
const MISS_SHARE: float = 0.08
## He fires only at what has come out into the yard (south of the porch's front, `_yard_z`) or stands close.
const YARD_PAST_PORCH: float = 0.04
const NEAR_M: float = 12.0
const MAGAZINE: int = 9
const RELOAD_SEC: float = 0.85
const RADIO_SAY_AT: float = 0.30
const HORDE_AT: float = 1.65
## The runners come along the lane out of the dark, from both ends. The arena can be walked only between about
## x -20 and 12 on the lane: further out a body lands on a tree or a lamp and stays there.
const HORDE_FROM: Array[Vector3] = [Vector3(-13.5, 0.0, 17.0), Vector3(7.2, 0.0, 16.8), Vector3(-12.2, 0.0, 15.8), Vector3(6.4, 0.0, 15.8)]
## A lure is dropped 1.5 m short of its point, so the grab reaches a little further.
const GRAB_M: float = 1.75
## How many of the runners he still drops; after that his rounds go wide.
const HORDE_KILLS: int = 1
const HORDE_MOST_SEC: float = 4.5
const FALL_AT: float = 0.70
const FALL_SEC: float = 0.55
const SILENCE_AT: float = 1.45
const LEAVE_AT: float = 1.25
const DONE_AT: float = 2.6
const LEAVE_TO: Vector3 = Vector3(-18.5, 0.0, 17.2)
const TURN_RATE: float = 8.0
const BEACON_PERIOD: float = 0.84
const BEACON_ON: Color = Color(0.35, 0.55, 3.2)
const BEACON_OFF: Color = Color(0.02, 0.04, 0.16)
const BEACON_LIGHT: Color = Color(0.25, 0.42, 1.0)
const BEACON_ENERGY: float = 7.0
const BEACON_RANGE: float = 24.0
const ROOM_FLASH_ENERGY: float = 2.4
const HEAD_LIGHT: Color = Color(1.0, 0.93, 0.76)
const CAR_SHADE: float = 0.42
const SIREN_DB: float = 4.0
const POLICEMAN_ID: int = 90

var phase: Phase = Phase.IDLE
## True on a joined player's computer: the parts begin when the host says so.
var mirror: bool = false
var shots_fired: int = 0
var kills: int = 0
## One of the runners got hold of him.
var grabbed: bool = false
var policeman: PlayerController = null
## How often each sound was started (for the test).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _world: Node = null
var _yard: NightYard = null
## Optional arena when used outside `NightYard` (for the ruined title screen).
var arena_override: FinaleArena = null
var _info: Dictionary = {}
var _car: Node3D = null
var _car_body: StaticBody3D = null
var _door: Node3D = null
var _hood_hinge: Node3D = null
var _hood_bay: MeshInstance3D = null
var _hood_light: OmniLight3D = null
var _hood_sparks: GPUParticles3D = null
var _hood_open: bool = false
var _hood_working: bool = false
var _headlights: SpotLight3D = null
var _lens: Array[StandardMaterial3D] = []
var _beacon: OmniLight3D = null
var _pool: MeshInstance3D = null
var _pool_mat: StandardMaterial3D = null
var _room_flash: SpotLight3D = null
var _siren: AudioStreamPlayer3D = null
var _engine: AudioStreamPlayer3D = null
var _voice: AudioStreamPlayer3D = null
var _shot_players: Array[AudioStreamPlayer3D] = []
var _pistol: FinalePistol = null
var _time: float = 0.0
var _clock: float = 0.0
var _done: Dictionary[String, bool] = {}
var _shot_left: float = 0.0
var _reload_left: float = 0.0
var _in_magazine: int = MAGAZINE
var _hits: Dictionary[int, int] = {}
var _aim: Vector3 = Vector3.FORWARD
var _aiming: bool = false
var _fall: float = -1.0
var _fall_direction: Vector3 = Vector3.BACK
var _dropped: bool = false
var _horde_kills: int = 0
var _prepared: bool = false
var _told_drop: Transform3D = Transform3D.IDENTITY          # mirror: where the host's pistol fell
var _drop_told: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(room: ClubhouseRoom, world: Node, yard: NightYard) -> void:
	_room = room
	_world = world
	_yard = yard
	_rng.seed = 158


static func assets_available() -> bool:
	return ResourceLoader.exists(CAR_SCENE) and FileAccess.file_exists(CAR_JSON)


func _arena_ref() -> FinaleArena:
	if _yard != null and _yard.arena != null:
		return _yard.arena
	return arena_override


## Builds the car and the policeman ahead of time, out of sight. Safe to call twice.
func prepare() -> void:
	if _prepared or not assets_available() or _arena_ref() == null:
		return
	_prepared = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAR_JSON))
	_info = parsed if parsed is Dictionary else {}
	_build_car()
	if _yard != null:
		_build_policeman()
	_build_sounds()
	_car.visible = false


func is_running() -> bool:
	return phase != Phase.IDLE and phase != Phase.DONE


## Starts the distant approach down the lane: muffled far-away siren swelling closer before the patrol car rolls in.
func start_distant_approach() -> void:
	if mirror or phase != Phase.IDLE:
		return
	prepare()
	if not _prepared:
		phase = Phase.DONE
		finished.emit()
		return
	_set_phase(Phase.APPROACH)
	_car.visible = true
	set_car_solid(false)
	_place_car_approach(0.0)
	_play_loop(_siren, &"siren")
	if _siren != null:
		_siren.volume_db = APPROACH_SIREN_DB_START
	_yard.prepare_horde(WAVE_FROM.size() + HORDE_FROM.size())


## The car sets off up the lane (or gently finishes a distant approach already underway).
func start() -> void:
	if mirror:
		return
	if phase == Phase.APPROACH:
		# Already approaching from afar: let it smoothly finish the last stretch without jumping.
		_time = maxf(_time, APPROACH_SEC - 1.6)
		net_out.emit(&"hurry", [], 0)
		return
	if phase != Phase.IDLE:
		return
	prepare()
	if not _prepared:
		phase = Phase.DONE
		finished.emit()
		return
	_set_phase(Phase.DRIVE)
	_car.visible = true
	set_car_solid(false)
	_place_car(0.0)
	_play_loop(_siren, &"siren")
	if _siren != null:
		_siren.volume_db = SIREN_DB
	_yard.prepare_horde(WAVE_FROM.size() + HORDE_FROM.size())


## Enables or disables solid physics collision on the patrol car body.
func set_car_solid(solid: bool) -> void:
	if _car_body != null:
		_car_body.collision_layer = ClubhouseRoom.PHYSICS_WORLD if solid else 0


func is_car_solid() -> bool:
	return _car_body != null and _car_body.collision_layer != 0


func car_node() -> Node3D:
	return _car


## Standing position in front of the patrol car's hood.
func hood_point() -> Vector3:
	var half_len: float = float(_info.get("length", 4.55)) * 0.5
	if _car != null:
		return _ground(_car.global_transform * Vector3(0.0, 0.0, -half_len - 0.58))
	return car_stop() + Vector3(0.0, 0.0, -half_len - 0.58)


## World center for the hood interact zone (bonnet front edge).
func hood_interact_point() -> Vector3:
	var half_len: float = float(_info.get("length", 4.55)) * 0.5
	if _car != null:
		return _car.global_transform * Vector3(0.0, 0.88, -half_len + 0.35)
	return car_stop() + Vector3(0.0, 0.88, -half_len + 0.35)


## Swings the patrol car's front hood open with a latch clunk and reveals the smoking engine bay.
func open_hood() -> void:
	if _hood_open or _hood_hinge == null:
		return
	_hood_open = true
	_hood_hinge.visible = true
	if _hood_bay != null:
		_hood_bay.visible = true
	if _hood_light != null:
		_hood_light.light_energy = 1.6
	_say_sound("car_door", 1.5, hood_interact_point())
	var tween: Tween = create_tween()
	tween.tween_property(_hood_hinge, "rotation:x", deg_to_rad(52.0), 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_hood_working(working: bool) -> void:
	_hood_working = working and _hood_open
	if _hood_sparks != null:
		_hood_sparks.emitting = _hood_working
	if _hood_light != null and _hood_open:
		_hood_light.light_energy = 3.8 if _hood_working else 1.6


## Slams the hood shut, flares headlights, and fires up the engine.
func close_hood_and_start_engine() -> void:
	_hood_working = false
	if _hood_sparks != null:
		_hood_sparks.emitting = false
	if _hood_light != null:
		_hood_light.light_energy = 0.0
	if _hood_hinge != null and _hood_open:
		_hood_open = false
		var tween: Tween = create_tween()
		tween.tween_property(_hood_hinge, "rotation:x", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(_hide_hood_parts)
	if _headlights != null:
		_headlights.light_energy = 8.0
		_headlights.spot_range = 36.0
	_say_sound("car_door", 2.0, hood_interact_point())
	if _engine != null and _engine.stream != null:
		_engine.pitch_scale = 1.08
		_engine.volume_db = 4.5
		_engine.play()


func _hide_hood_parts() -> void:
	if _hood_hinge != null and not _hood_open:
		_hood_hinge.visible = false
	if _hood_bay != null and not _hood_open:
		_hood_bay.visible = false


## Swings the open driver door shut as the party piles inside.
func close_driver_door() -> void:
	if _door != null:
		var tween: Tween = create_tween()
		tween.tween_property(_door, "rotation:y", 0.0, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _car != null:
		_say_sound("car_door", 3.0, _car.global_position)


## Fires the siren and engine rev for the getaway drive.
func start_escape_siren() -> void:
	if _siren != null and _siren.stream != null:
		_siren.volume_db = SIREN_DB + 1.5
		_siren.play()
	if _engine != null and _engine.stream != null:
		_engine.pitch_scale = 1.24
		_engine.volume_db = 6.0
		_engine.play()


## Moves the patrol car freely during the escape cutscene.
func set_car_pose(pos: Vector3, yaw: float, pitch_dip: float = 0.0) -> void:
	if _car == null:
		return
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch_dip), _ground(pos))


## The call from outside, when it has gone quiet.
func call_out() -> void:
	if mirror:
		return
	net_out.emit(&"call", [], 0)
	_call_out()


func _call_out() -> void:
	said.emit(SPEAKER, LINE_HELP)
	if _voice != null and policeman != null:
		_voice.global_position = policeman.global_position + Vector3.UP * 0.4
		_say_sound("man_groan", -2.0)


## Where the car stands when it has stopped (on the ground).
func car_stop() -> Vector3:
	return _ground(CAR_STOP)


## World point at the patrol car's open driver doorway (clear behind the open door blade).
func driver_door_point() -> Vector3:
	if _car != null:
		return _ground(_car.global_transform * DRIVER_STAND_LOCAL)
	return car_stop() + DRIVER_STAND_LOCAL


## Places the patrol car stopped with its door open, siren silent, and beacon flashing (`for_menu` omits the policeman).
func place_aftermath_ready(for_menu: bool = false) -> void:
	prepare()
	if not _prepared or _car == null:
		return
	_car.visible = true
	_place_car(1.0)
	set_car_solid(true)
	if _door != null:
		_door.rotation.y = deg_to_rad(-float(_info.get("door_open_deg", 62.0)))
	if _siren != null:
		_siren.stop()
	if for_menu:
		if policeman != null:
			policeman.visible = false
			policeman.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		_step_out()
		_aiming = false
		_fall = 1.0
		policeman.collision_layer = 0
		policeman.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), Vector3.BACK, 1.0)
		if not _dropped and _pistol != null:
			_dropped = true
			var hold: CharacterItemHold = policeman.rig.item_hold()
			if hold != null:
				hold.drop()
			var where: Vector3 = policeman.global_position + Vector3(0.45, 0.0, 0.35)
			_pistol.top_level = false
			_pistol.reparent(self, true)
			_pistol.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.BACK, PI * 0.5), _ground(where) + Vector3.UP * 0.02)
	phase = Phase.DONE
	_tick_beacon()


## Hands the fallen policeman over to rise as one of the dead; keeps his dropped pistol on the snow.
func take_policeman_for_rise() -> Dictionary:
	if policeman == null:
		return {}
	var data: Dictionary = {
		"position": policeman.global_position,
		"facing": -policeman.global_basis.z,
		"appearance": policeman.appearance,
	}
	policeman.visible = false
	policeman.process_mode = Node.PROCESS_MODE_DISABLED
	policeman.collision_layer = 0
	return data


func policeman_down() -> bool:
	return _fall >= 1.0


func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	_time = 0.0
	_done.clear()
	if not mirror:
		net_out.emit(&"phase", [int(new_phase), _clock, grabbed, _fall_direction], 0)


# --------------------------------------------------------------------------------------------
# The same scene on every computer
# --------------------------------------------------------------------------------------------

## What the host says (multiplayer contract).
func net_in(what: StringName, args: Array, _from: int) -> void:
	if not mirror:
		return
	match what:
		&"phase":
			_begin_phase(int(args[0]) as Phase, float(args[1]), bool(args[2]), args[3])
		&"hurry":
			if phase == Phase.APPROACH:
				_time = maxf(_time, APPROACH_SEC - 1.6)
		&"shot":
			_show_round(_yard.actor_of(int(args[0])), args[1], float(args[2]), float(args[3]))
		&"reload":
			if _pistol != null:
				_pistol.reload(RELOAD_SEC)
		&"dropped":
			_told_drop = args[0]
			_drop_told = true
			if _dropped and _pistol != null:
				_pistol.global_transform = _told_drop
		&"call":
			_call_out()


## On a mirror: the next part begins; what the last one still had to show is shown now.
func _begin_phase(new_phase: Phase, clock: float, caught: bool, fall_direction: Vector3) -> void:
	prepare()
	if not _prepared:
		return
	if phase != Phase.IDLE:
		_time = 1000.0
		_show_phase(0.0)
	_set_phase(new_phase)
	_clock = clock
	grabbed = caught
	_fall_direction = fall_direction
	match new_phase:
		Phase.APPROACH, Phase.DRIVE:
			_car.visible = true
			set_car_solid(false)
			if not _siren.playing:
				_play_loop(_siren, &"siren")
			_siren.volume_db = APPROACH_SIREN_DB_START if new_phase == Phase.APPROACH else SIREN_DB
			_show_phase(0.0)
		Phase.DOWN:
			_aiming = false
			_say_sound("man_scream", 4.0)
		Phase.DONE:
			finished.emit()


## On a mirror: this part as far as its time has come. It never goes on to the next one by itself.
func _show_phase(delta: float) -> void:
	match phase:
		Phase.APPROACH:
			var share: float = clampf(_time / APPROACH_SEC, 0.0, 1.0)
			_place_car_approach(share)
			_siren.volume_db = lerpf(APPROACH_SIREN_DB_START, SIREN_DB, smoothstep(0.0, 1.0, share))
		Phase.DRIVE:
			_place_car(clampf(_time / DRIVE_SEC, 0.0, 1.0))
			if _once("engine", maxf(DRIVE_SEC - _stream_length(_engine), 0.0)):
				_engine.play()
				sounds_played[&"engine"] = 1
			if _once("solid", DRIVE_SEC):
				set_car_solid(true)
		Phase.ARRIVED:
			_show_arrival()
		Phase.SHOOT, Phase.HORDE:
			if policeman != null and delta > 0.0:
				_drive_gun(delta)
		Phase.RADIO:
			_aiming = false
			_show_radio()
		Phase.DOWN:
			if _once("fall", FALL_AT):
				_fall_down()


func _once(key: String, at: float) -> bool:
	if _time < at or _done.has(key):
		return false
	_done[key] = true
	return true


func _process(delta: float) -> void:
	if phase == Phase.IDLE or not _prepared:
		return
	_time += delta
	_clock += delta
	_tick_beacon()
	if _hood_light != null and _hood_working:
		_hood_light.light_energy = 2.4 + 2.6 * absf(sin(_clock * 28.0))
	if mirror:
		_show_phase(delta)
		_tick_policeman(delta)
		return
	match phase:
		Phase.APPROACH:
			var share: float = clampf(_time / APPROACH_SEC, 0.0, 1.0)
			_place_car_approach(share)
			if _siren != null:
				_siren.volume_db = lerpf(APPROACH_SIREN_DB_START, SIREN_DB, smoothstep(0.0, 1.0, share))
			if _time >= APPROACH_SEC:
				if _siren != null:
					_siren.volume_db = SIREN_DB
				_set_phase(Phase.DRIVE)
		Phase.DRIVE:
			_place_car(clampf(_time / DRIVE_SEC, 0.0, 1.0))
			if _once("engine", maxf(DRIVE_SEC - _stream_length(_engine), 0.0)):
				_engine.play()
				sounds_played[&"engine"] = 1
			if _once("noticed", NOTICED_AT):
				_yard.release_to(car_stop())
			if _time >= DRIVE_SEC:
				set_car_solid(true)
				_set_phase(Phase.ARRIVED)
		Phase.ARRIVED:
			_show_arrival()
			if _time >= SHOOT_AT:
				_set_phase(Phase.SHOOT)
		Phase.SHOOT:
			_drive_gun(delta)
			if _once("wave", WAVE_AT):
				_yard.send_horde(WAVE_FROM, policeman.global_position, false)
			for walker: ZombieActor in _yard.living_horde():
				if walker.lure == Vector3.INF and _flat_distance(walker.global_position, policeman.global_position) > 2.0:
					walker.hear(policeman.global_position)
			if (_done.has("wave") and _yard.living_figures().is_empty() and _yard.living_horde().is_empty()) or _time >= SHOOT_MOST_SEC:
				_aiming = false
				_set_phase(Phase.RADIO)
		Phase.RADIO:
			_show_radio()
			if _time >= HORDE_AT:
				_yard.send_horde(HORDE_FROM, policeman.global_position, true)
				_set_phase(Phase.HORDE)
		Phase.HORDE:
			_drive_gun(delta)
			var caught: bool = false
			for actor: ZombieActor in _yard.living_horde():
				if _flat_distance(actor.global_position, policeman.global_position) < GRAB_M:
					actor.hold(policeman, 0.55)
					_fall_direction = policeman.global_position - actor.global_position
					caught = true
				elif actor.lure == Vector3.INF and not actor.is_holding():
					actor.hear(policeman.global_position)
			if caught or _time >= HORDE_MOST_SEC:
				grabbed = caught
				_aiming = false
				_say_sound("man_scream", 4.0)
				_set_phase(Phase.DOWN)
		Phase.DOWN:
			# Two wild shots into the air, then he goes down under them.
			for index: int in range(2):
				if _once("wild_%d" % index, 0.20 + 0.35 * float(index)):
					_aim = (-policeman.global_basis.z + Vector3.UP * (0.5 + 0.5 * float(index))).normalized()
					_aiming = true
					_fire(null, false)
			if _once("fall", FALL_AT):
				_fall_down()
				for actor: ZombieActor in _yard.horde:
					if actor.is_holding():
						actor.feed()
			if _time >= SILENCE_AT:
				_set_phase(Phase.SILENCE)
		Phase.SILENCE:
			if _once("leave", LEAVE_AT):
				_yard.release_to(_ground(LEAVE_TO))
			if _time >= DONE_AT:
				_set_phase(Phase.DONE)
				finished.emit()
	_tick_policeman(delta)


func _show_arrival() -> void:
	if _once("door", DOOR_AT):
		_say_sound("car_door", 2.0, _car.global_position)
		var tween: Tween = create_tween()
		tween.tween_property(_door, "rotation:y", deg_to_rad(-float(_info.get("door_open_deg", 62.0))), DOOR_SEC) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _once("out", OUT_AT):
		_step_out()
	if _once("siren_off", SIREN_OFF_AT):
		_siren.stop()
	if _once("halt", HALT_AT):
		said.emit(SPEAKER, LINE_HALT)


func _show_radio() -> void:
	if _once("say", RADIO_SAY_AT):
		said.emit(SPEAKER, LINE_RADIO)
		_say_sound("radio_chatter", -3.0)


func _fall_down() -> void:
	_aiming = false
	_fall = 0.0
	policeman.collision_layer = 0


# --------------------------------------------------------------------------------------------
# The car
# --------------------------------------------------------------------------------------------

func _build_car() -> void:
	_car = Node3D.new()
	_car.name = "PoliceCar"
	add_child(_car)
	var model: Node3D = (load(CAR_SCENE) as PackedScene).instantiate() as Node3D
	_car.add_child(model)
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.albedo_color = Color(CAR_SHADE, CAR_SHADE, CAR_SHADE * 1.12)
	paint.roughness = 0.55
	var lamps: StandardMaterial3D = StandardMaterial3D.new()
	lamps.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamps.albedo_color = Color(2.4, 2.2, 1.7)
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		mesh.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material: Material = paint
		if mesh.name == &"Car_Lamps":
			material = lamps
		elif String(mesh.name).begins_with("Car_Beacon"):
			var lens: StandardMaterial3D = StandardMaterial3D.new()
			lens.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lens.albedo_color = BEACON_OFF
			_lens.append(lens)
			material = lens
		for surface: int in range(mesh.mesh.get_surface_count()):
			mesh.set_surface_override_material(surface, material)
		if mesh.name == &"Car_Door":
			# The door turns about its front edge.
			var hinge: Vector3 = ClubhouseRoom._vec(_info.get("door_hinge", [-0.9, 0.0, -1.175]))
			_door = Node3D.new()
			_door.name = "DoorHinge"
			_car.add_child(_door)
			_door.position = hinge
			mesh.reparent(_door, false)
			mesh.position = -hinge
	# The lettering on both flanks (behind the front doors) and across the bonnet.
	var half_width: float = float(_info.get("width", 1.8)) * 0.5 + 0.012
	for side: float in [-1.0, 1.0]:
		var flank: Label3D = _car_label(46)
		_car.add_child(flank)
		flank.transform = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * half_width, 0.66, 0.62))
	var beacons: Array = _info.get("beacons", [[-0.27, 1.61, 0.5], [0.27, 1.61, 0.5]])
	_beacon = OmniLight3D.new()
	_beacon.name = "Beacon"
	_beacon.light_color = BEACON_LIGHT
	_beacon.light_energy = 0.0
	_beacon.omni_range = BEACON_RANGE
	_beacon.omni_attenuation = 0.9
	_beacon.shadow_enabled = false
	_beacon.light_cull_mask = NightYard.LAYER_YARD
	_car.add_child(_beacon)
	_beacon.position = (ClubhouseRoom._vec(beacons[0]) + ClubhouseRoom._vec(beacons[1])) * 0.5 + Vector3.UP * 0.25
	# Solid collision hull so players and zombies cannot walk through the patrol car.
	var car_w: float = float(_info.get("width", 1.8))
	var car_l: float = float(_info.get("length", 4.55))
	_car_body = StaticBody3D.new()
	_car_body.name = "CarCollision"
	_car_body.collision_layer = 0
	_car_body.collision_mask = 0
	var hull_box: BoxShape3D = BoxShape3D.new()
	hull_box.size = Vector3(car_w + 0.06, 1.58, car_l - 0.05)
	var hull_shape: CollisionShape3D = CollisionShape3D.new()
	hull_shape.name = "Hull"
	hull_shape.shape = hull_box
	hull_shape.position = Vector3(0.0, 0.79, 0.0)
	_car_body.add_child(hull_shape)
	_car.add_child(_car_body)

	# Openable visual hood flap, engine bay block, work light, and electrical spark burst.
	_hood_hinge = Node3D.new()
	_hood_hinge.name = "HoodHinge"
	_hood_hinge.position = Vector3(0.0, 0.94, -0.92)
	_hood_hinge.visible = false
	_car.add_child(_hood_hinge)
	var hood_panel: MeshInstance3D = MeshInstance3D.new()
	var hood_box: BoxMesh = BoxMesh.new()
	hood_box.size = Vector3(car_w - 0.24, 0.055, 1.28)
	hood_panel.mesh = hood_box
	var hood_mat: StandardMaterial3D = StandardMaterial3D.new()
	hood_mat.albedo_color = Color(0.11, 0.14, 0.22)
	hood_mat.roughness = 0.52
	hood_panel.material_override = hood_mat
	hood_panel.position = Vector3(0.0, 0.02, -0.64)
	hood_panel.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
	hood_panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hood_hinge.add_child(hood_panel)

	_hood_bay = MeshInstance3D.new()
	_hood_bay.name = "EngineBay"
	var bay_mesh: BoxMesh = BoxMesh.new()
	bay_mesh.size = Vector3(1.18, 0.34, 0.96)
	_hood_bay.mesh = bay_mesh
	var bay_mat: StandardMaterial3D = StandardMaterial3D.new()
	bay_mat.albedo_color = Color(0.08, 0.08, 0.09)
	bay_mat.roughness = 0.85
	_hood_bay.material_override = bay_mat
	_hood_bay.position = Vector3(0.0, 0.78, -1.62)
	_hood_bay.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
	_hood_bay.visible = false
	_car.add_child(_hood_bay)

	_hood_light = OmniLight3D.new()
	_hood_light.name = "HoodLight"
	_hood_light.light_color = Color(0.82, 0.90, 1.0)
	_hood_light.light_energy = 0.0
	_hood_light.omni_range = 4.2
	_hood_light.shadow_enabled = false
	_hood_light.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC | NightYard.LAYER_YARD
	_hood_light.position = Vector3(0.0, 1.06, -1.78)
	_car.add_child(_hood_light)

	_hood_sparks = GPUParticles3D.new()
	_hood_sparks.name = "HoodSparks"
	_hood_sparks.amount = 24
	_hood_sparks.lifetime = 0.42
	_hood_sparks.explosiveness = 0.35
	_hood_sparks.emitting = false
	var spark_proc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	spark_proc.direction = Vector3(0.0, 1.0, -0.35).normalized()
	spark_proc.spread = 65.0
	spark_proc.initial_velocity_min = 1.4
	spark_proc.initial_velocity_max = 3.4
	spark_proc.gravity = Vector3(0.0, -8.5, 0.0)
	spark_proc.scale_min = 0.5
	spark_proc.scale_max = 1.15
	_hood_sparks.process_material = spark_proc
	var spark_quad: QuadMesh = QuadMesh.new()
	spark_quad.size = Vector2(0.032, 0.032)
	var spark_mat: StandardMaterial3D = StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.albedo_color = Color(1.5, 1.85, 2.6)
	spark_quad.material = spark_mat
	_hood_sparks.draw_pass_1 = spark_quad
	_hood_sparks.layers = ClubhouseRoom.LAYER_DYNAMIC | NightYard.LAYER_YARD
	_hood_sparks.position = Vector3(0.0, 0.96, -1.74)
	_car.add_child(_hood_sparks)

	# The headlights: a beam for the bodies in front of the car and a pool of light on the snow.
	var beam: SpotLight3D = SpotLight3D.new()
	beam.name = "Headlights"
	beam.light_color = HEAD_LIGHT
	beam.light_energy = 5.0
	beam.spot_range = 26.0
	beam.spot_angle = 30.0
	beam.spot_attenuation = 0.8
	beam.shadow_enabled = false
	beam.light_cull_mask = NightYard.LAYER_YARD
	_car.add_child(beam)
	beam.position = Vector3(0.0, 0.72, -float(_info.get("length", 4.55)) * 0.5)
	_headlights = beam
	_car.add_child(_light_pool(Vector2(4.6, 9.0), Vector3(0.0, 0.05, -float(_info.get("length", 4.55)) * 0.5 - 4.6),
			Color(HEAD_LIGHT.r, HEAD_LIGHT.g, HEAD_LIGHT.b, 0.30), false))
	_pool = _light_pool(Vector2(15.0, 15.0), Vector3(0.0, 0.06, 0.0), Color(BEACON_LIGHT.r, BEACON_LIGHT.g, BEACON_LIGHT.b, 0.0), true)
	_pool_mat = _pool.get_surface_override_material(0) as StandardMaterial3D
	_car.add_child(_pool)
	# What the beacon throws into the room through the front window.
	var window: Dictionary = _room.data.get("front_window", {})
	if not window.is_empty():
		var centre: Vector3 = ClubhouseRoom._vec(window["center"])
		var inward: Vector3 = ClubhouseRoom._vec(window["normal"])
		var from_car: Vector3 = centre - (car_stop() + Vector3.UP * 1.7)
		var way: Vector3 = (from_car.normalized() + inward * 0.6 + Vector3.DOWN * 0.12).normalized()
		_room_flash = SpotLight3D.new()
		_room_flash.name = "RoomFlash"
		_room_flash.light_color = BEACON_LIGHT
		_room_flash.light_energy = 0.0
		_room_flash.spot_range = 7.5
		_room_flash.spot_angle = 38.0
		_room_flash.spot_attenuation = 0.9
		_room_flash.shadow_enabled = false
		_room_flash.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		add_child(_room_flash)
		var at: Vector3 = centre - way * 0.45
		_room_flash.look_at_from_position(at, at + way, Vector3.UP)


func _car_label(font_size: int) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = "POLICIE"
	label.font_size = font_size
	label.pixel_size = 0.0036
	label.outline_size = 0
	label.modulate = Color(0.50, 0.55, 0.66)
	label.double_sided = false
	label.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
	return label


## A soft patch of light lying on the snow (the arena's ground takes no lamps).
func _light_pool(size: Vector2, at: Vector3, color: Color, round_pool: bool) -> MeshInstance3D:
	var gradient: Gradient = Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5 if round_pool else 0.95)
	texture.fill_to = Vector2(1.0, 0.5) if round_pool else Vector2(0.5, 0.0)
	texture.width = 64
	texture.height = 64
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color
	mat.albedo_texture = texture
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = size
	var pool: MeshInstance3D = MeshInstance3D.new()
	pool.mesh = plane
	pool.set_surface_override_material(0, mat)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.position = at
	return pool


## The car far down the lane before the close drive-in (`share` 0 = far away, 1 = CAR_FROM).
func _place_car_approach(share: float) -> void:
	var at: Vector3 = _ground(CAR_FAR.lerp(CAR_FROM, share))
	var way: Vector3 = CAR_STOP - CAR_FAR
	var yaw: float = atan2(-way.x, -way.z)
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)


## The car on its way: `share` 0 far up the lane, 1 stopped.
func _place_car(share: float) -> void:
	var eased: float = 1.0 - pow(1.0 - share, 2.6)
	var at: Vector3 = _ground(CAR_FROM.lerp(CAR_STOP, eased))
	var way: Vector3 = CAR_STOP - CAR_FROM
	var yaw: float = atan2(-way.x, -way.z) + deg_to_rad(STOP_TURN_DEG) * smoothstep(0.82, 1.0, share)
	# It dips on its nose as it brakes.
	var dip: float = sin(clampf((share - 0.9) / 0.1, 0.0, 1.0) * PI) * deg_to_rad(1.6)
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -dip), at)


## Two quick flashes left, two right.
func _tick_beacon() -> void:
	if _lens.size() < 2:
		return
	var t: float = fmod(_clock, BEACON_PERIOD) / BEACON_PERIOD
	var half: float = fmod(t, 0.5) / 0.5
	var lit: bool = half < 0.22 or (half > 0.38 and half < 0.60)
	var left: bool = lit and t < 0.5
	var right: bool = lit and t >= 0.5
	_lens[0].albedo_color = BEACON_ON if left else BEACON_OFF
	_lens[1].albedo_color = BEACON_ON if right else BEACON_OFF
	var level: float = 1.0 if lit else 0.06
	_beacon.light_energy = BEACON_ENERGY * level
	if _pool_mat != null:
		_pool_mat.albedo_color.a = 0.20 * level
	if _room_flash != null:
		# Nearer is brighter: the flashes grow as the car comes.
		var near: float = clampf(1.0 - _flat_distance(_car.global_position, car_stop()) / 40.0, 0.0, 1.0)
		_room_flash.light_energy = ROOM_FLASH_ENERGY * level * near * near


# --------------------------------------------------------------------------------------------
# The policeman
# --------------------------------------------------------------------------------------------

## A patrolman: the hi-vis jacket, dark trousers and boots, the cap.
static func appearance() -> CharacterAppearance:
	var look: CharacterAppearance = CharacterAppearance.new()
	look.display_name = SPEAKER
	look.age = 40
	look.hoodie_id = "jacket_police"
	look.bottoms_id = "jeans_straight"
	look.pants_color = Color(0.07, 0.09, 0.16)
	look.shoes_id = "sneakers_chunky"
	look.shoe_primary_color = Color(0.05, 0.05, 0.06)
	look.shoe_sole_color = Color(0.09, 0.09, 0.10)
	look.hat_id = "cap_classic"
	look.hat_color_primary = Color(0.08, 0.11, 0.21)
	look.hat_color_secondary = Color(0.06, 0.08, 0.15)
	look.hair_id = "hair_short_cap"
	look.hair_color = Color(0.20, 0.15, 0.11)
	return look


func _build_policeman() -> void:
	policeman = PlayerController.new()
	policeman.name = "Policeman"
	policeman.participant_id = POLICEMAN_ID
	policeman.has_view = false
	policeman.appearance = appearance()
	policeman.world_mask = ClubhouseRoom.PHYSICS_WORLD
	_world.add_child(policeman)
	NightYard.mark_yard(policeman)
	_add_lettering()
	_pistol = FinalePistol.new()
	_pistol.name = "Pistol"
	_pistol.top_level = true
	policeman.add_child(_pistol)
	NightYard.mark_yard(_pistol)
	for light: Node in _pistol.find_children("*", "OmniLight3D", true, false):
		(light as OmniLight3D).light_cull_mask |= NightYard.LAYER_YARD
	var hold: CharacterItemHold = policeman.rig.item_hold() if policeman.rig != null else null
	if hold != null:
		hold.set_kind(CharacterItemHold.Kind.PISTOL)
		hold.card = _pistol
		hold.weight = 1.0
		hold.attach = 1.0
		hold.support = 1.0
	policeman.global_position = NightYard.HIDDEN_AT + Vector3(-6.0, 0.0, 0.0)
	policeman.visible = false
	policeman.process_mode = Node.PROCESS_MODE_DISABLED


## "POLICIE" across the back and small on the chest, riding on the chest bone.
func _add_lettering() -> void:
	var skeleton: Skeleton3D = null
	for node: Node in policeman.find_children("*", "Skeleton3D", true, false):
		skeleton = node as Skeleton3D
		break
	if skeleton == null or skeleton.find_bone("Chest") < 0:
		return
	var bone: BoneAttachment3D = BoneAttachment3D.new()
	bone.name = "Lettering"
	skeleton.add_child(bone)
	bone.bone_name = "Chest"
	# The bone's own axes are not the body's: place the words by the body's axes at the rest pose.
	var to_bone: Transform3D = (skeleton.global_transform * skeleton.get_bone_global_rest(skeleton.find_bone("Chest"))).affine_inverse()
	var body: Transform3D = policeman.rig.global_transform if policeman.rig != null else policeman.global_transform
	var chest: Vector3 = skeleton.global_transform * skeleton.get_bone_global_rest(skeleton.find_bone("Chest")).origin
	for side: Dictionary in [{"front": false, "size": 30, "out": 0.158, "up": 0.03, "across": 0.0},
			{"front": true, "size": 13, "out": 0.165, "up": 0.045, "across": 0.075}]:
		var label: Label3D = Label3D.new()
		label.text = "POLICIE"
		label.font_size = int(side["size"])
		label.pixel_size = 0.0022
		label.outline_size = 0
		label.modulate = Color(0.07, 0.10, 0.20) if not bool(side["front"]) else Color(0.92, 0.94, 0.96)
		label.shaded = true
		label.double_sided = false
		label.layers = ClubhouseRoom.LAYER_DYNAMIC | NightYard.LAYER_YARD
		bone.add_child(label)
		# The rig faces its own +Z (it is turned half round inside the controller).
		var facing: Vector3 = body.basis.z.normalized() * (1.0 if bool(side["front"]) else -1.0)
		var at: Vector3 = Vector3(chest.x, chest.y, chest.z) + facing * float(side["out"]) + Vector3.UP * float(side["up"]) \
				+ body.basis.x.normalized() * float(side["across"])
		var world: Transform3D = Transform3D(Basis.looking_at(-facing, Vector3.UP), at)
		label.transform = to_bone * world


func _step_out() -> void:
	policeman.process_mode = Node.PROCESS_MODE_INHERIT
	policeman.visible = true
	# Step out cleanly behind the open driver door blade so the policeman never clips through the door leaf.
	var out: Vector3 = _car.global_transform * DRIVER_STAND_LOCAL
	var gate: Vector3 = _arena_ref().point("gate_middle")
	policeman.place_at(_ground(out), Vector3(gate.x - out.x, 0.0, gate.z - out.z))
	_voice.global_position = policeman.global_position + Vector3.UP * 1.5
	_say_sound("radio_chatter", -8.0)


## Picks the nearest of the dead that he can see, turns to it and fires: the first round into the body, the next
## into the head.
func _drive_gun(delta: float) -> void:
	_reload_left = maxf(_reload_left - delta, 0.0)
	_shot_left -= delta
	var target: ZombieActor = _nearest_target()
	if target == null:
		_aiming = false
		return
	var head: bool = int(_hits.get(target.get_instance_id(), 0)) >= 1
	var point: Vector3 = target.head_point() if head else target.chest_point()
	_turn_to(point, delta)
	var shoulder: Vector3 = policeman.global_position + Vector3.UP * 1.38
	_aim = (point - shoulder).normalized()
	_aiming = _reload_left <= 0.0
	if mirror:
		return          # his rounds come from the host
	if _shot_left > 0.0 or _reload_left > 0.0 or not _facing(point, 0.14):
		return
	if _in_magazine <= 0:
		_in_magazine = MAGAZINE
		_reload_left = RELOAD_SEC
		_pistol.reload(RELOAD_SEC)
		net_out.emit(&"reload", [], 0)
		return
	_shot_left = _rng.randf_range(SHOT_GAP.x, SHOT_GAP.y)
	_fire(target, head)


func _nearest_target() -> ZombieActor:
	var best: ZombieActor = null
	var best_gap: float = INF
	var pool: Array[ZombieActor] = _yard.living_figures()
	pool.append_array(_yard.living_horde())
	var yard_z: float = _room.door_outside(float(_room.data.get("door", {}).get("porch_depth", 1.46))).z + YARD_PAST_PORCH
	for actor: ZombieActor in pool:
		if not actor.is_active() or not actor.visible:
			continue
		var gap: float = _flat_distance(actor.global_position, policeman.global_position)
		if actor.global_position.z < yard_z and gap > NEAR_M:
			continue
		if gap < best_gap:
			best_gap = gap
			best = actor
	return best


## A round: the flash, the report, and what it does to `target` (null = into the air).
func _fire(target: ZombieActor, head: bool) -> void:
	_in_magazine -= 1
	var pitch: float = _rng.randf_range(0.95, 1.05)
	_flash(pitch)
	net_out.emit(&"shot", [_yard.code_of(target), _aim, policeman.rotation.y, pitch], 0)
	var wide: bool = phase == Phase.HORDE and _horde_kills >= HORDE_KILLS
	if target == null or wide or _rng.randf() < MISS_SHARE:
		return
	var key: int = target.get_instance_id()
	_hits[key] = int(_hits.get(key, 0)) + 1
	var point: Vector3 = target.head_point() if head else target.chest_point()
	var from: Vector3 = _pistol.muzzle_world()
	var way: Vector3 = (point - from).normalized()
	if _yard.hit_figure(target, FinaleState.PART_HEAD if head else FinaleState.PART_BODY, point - way * 0.1, -way, way):
		kills += 1
		if phase == Phase.HORDE:
			_horde_kills += 1


func _flash(pitch: float) -> void:
	shots_fired += 1
	_pistol.fire(false)
	var player: AudioStreamPlayer3D = _shot_players[shots_fired % _shot_players.size()]
	player.global_position = policeman.global_position + Vector3.UP * 1.4
	player.pitch_scale = pitch
	player.play()
	sounds_played[&"shot"] = int(sounds_played.get(&"shot", 0)) + 1


## On a mirror: a round of the host's policeman. What it does to `target` comes with the yard's hits.
func _show_round(target: ZombieActor, aim: Vector3, yaw: float, pitch: float) -> void:
	if policeman == null or not policeman.visible:
		return
	_aim = aim
	_aiming = true
	policeman.add_look(wrapf(yaw - policeman.rotation.y, -PI, PI), 0.0)
	if target != null:
		_hits[target.get_instance_id()] = 1
	_flash(pitch)


func _tick_policeman(delta: float) -> void:
	if policeman == null or not policeman.visible:
		return
	policeman.set_move(Vector2.ZERO)
	if _fall >= 0.0:
		if _fall < 1.0:
			_fall = minf(_fall + delta / FALL_SEC, 1.0)
			var local: Vector3 = policeman.global_basis.inverse() * _fall_direction
			policeman.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), local, _fall)
		if not _dropped:
			_dropped = true
			var hold: CharacterItemHold = policeman.rig.item_hold()
			if hold != null:
				hold.drop()
			var where: Vector3 = _pistol.global_position
			_pistol.top_level = false
			_pistol.reparent(self, true)
			_pistol.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.BACK, PI * 0.5), _ground(where) + Vector3.UP * 0.02)
			if _drop_told:
				_pistol.global_transform = _told_drop
			if not mirror:
				net_out.emit(&"dropped", [_pistol.global_transform], 0)
		return
	var hold_now: CharacterItemHold = policeman.rig.item_hold() if policeman.rig != null else null
	if hold_now == null or hold_now.card == null:
		return
	var shoulder: Vector3 = hold_now.shoulder_world()
	var forward: Vector3 = -policeman.global_basis.z
	var right: Vector3 = policeman.global_basis.x
	if _aiming:
		hold_now.goal = Transform3D(Basis.looking_at(_aim, Vector3.UP), shoulder + _aim * 0.5 - right * 0.08 + Vector3.DOWN * 0.04) * _pistol.kick_transform()
	else:
		var low: Vector3 = (forward + Vector3.DOWN * 0.8).normalized()
		hold_now.goal = Transform3D(Basis.looking_at(low, Vector3.UP), shoulder + forward * 0.28 + Vector3.DOWN * 0.3 - right * 0.06)


func _turn_to(point: Vector3, delta: float) -> void:
	var to_point: Vector3 = point - policeman.global_position
	if Vector2(to_point.x, to_point.z).length() < 0.05:
		return
	var wanted: float = atan2(-to_point.x, -to_point.z)
	var off: float = wrapf(wanted - policeman.rotation.y, -PI, PI)
	policeman.add_look(clampf(off, -TURN_RATE * delta, TURN_RATE * delta), 0.0)


func _facing(point: Vector3, tolerance: float) -> bool:
	var to_point: Vector3 = point - policeman.global_position
	var wanted: float = atan2(-to_point.x, -to_point.z)
	return absf(wrapf(wanted - policeman.rotation.y, -PI, PI)) < tolerance


# --------------------------------------------------------------------------------------------
# Sounds and small helpers
# --------------------------------------------------------------------------------------------

func _build_sounds() -> void:
	_siren = _speaker("siren_loop", 14.0, 140.0, SIREN_DB)
	_car.add_child(_siren)
	_siren.position = Vector3.UP * 1.6
	if _siren.stream is AudioStreamOggVorbis:
		(_siren.stream as AudioStreamOggVorbis).loop = true
	_engine = _speaker("car_arrive", 9.0, 90.0, 2.0)
	_car.add_child(_engine)
	_voice = _speaker("", 6.0, 60.0, 0.0)
	add_child(_voice)
	for index: int in range(3):
		var shot: AudioStreamPlayer3D = _speaker("pistol_far_%d" % (index + 1), 18.0, 160.0, 5.0)
		add_child(shot)
		_shot_players.append(shot)


## A speaker out in the yard: heard in the house a little dull, as through the wall.
func _speaker(sound: String, unit_size: float, max_distance: float, volume_db: float) -> AudioStreamPlayer3D:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.name = "Sound_" + sound
	if not sound.is_empty():
		player.stream = _stream(sound)
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.volume_db = volume_db
	player.attenuation_filter_cutoff_hz = 3200.0
	player.attenuation_filter_db = -14.0
	return player


func _stream(sound: String) -> AudioStream:
	var path: String = SOUND_DIR + sound + ".ogg"
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	push_warning("NightPolice: no sound '%s'." % sound)
	return null


func _stream_length(player: AudioStreamPlayer3D) -> float:
	return player.stream.get_length() if player != null and player.stream != null else 0.0


func _play_loop(player: AudioStreamPlayer3D, key: StringName) -> void:
	if player.stream != null:
		player.play()
		sounds_played[key] = int(sounds_played.get(key, 0)) + 1


## One of the policeman's own sounds (the radio, the scream, the groan) or one at `at`.
func _say_sound(sound: String, volume_db: float, at: Vector3 = Vector3.INF) -> void:
	var stream: AudioStream = _stream(sound)
	if stream == null:
		return
	if at != Vector3.INF:
		_voice.global_position = at
	elif policeman != null and policeman.visible:
		_voice.global_position = policeman.global_position + Vector3.UP * 1.5
	_voice.stream = stream
	_voice.volume_db = volume_db
	_voice.play()
	sounds_played[StringName(sound)] = int(sounds_played.get(StringName(sound), 0)) + 1


func _ground(p: Vector3) -> Vector3:
	var a: FinaleArena = _arena_ref()
	if a == null:
		return p
	if _car_body != null and _car_body.is_inside_tree():
		var space: PhysicsDirectSpaceState3D = a.get_world_3d().direct_space_state
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(p.x, 30.0, p.z), Vector3(p.x, -10.0, p.z))
		query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
		query.exclude = [_car_body.get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			return Vector3(p.x, (hit["position"] as Vector3).y + 0.02, p.z)
	return Vector3(p.x, a.ground_height(p.x, p.z, p.y) + 0.02, p.z)


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
