class_name StoveAudio
extends Node3D
## The sound of the fire in the stove (plan_kamna.md, part E): three loops crossfaded by the fire's stage (the young
## fire's crackle, the full fire, the glowing coals), single pops of the burning wood, ticks of the iron as it
## warms up and cools down, and a piece of wood landing in the firebox. All of it sounds from the stove, in 3D.
##
## Behind the shut door the fire is quieter and pops less. The sounds of the hands (door, matches) are the hand
## game's own (`StoveStation`). Files: `tools/build_stove_audio.py` (CC0 sources, see dokumentace.md).

const LOOPS: Dictionary[StringName, AudioStream] = {
	&"catching": preload("res://assets/sounds/stove/fire_catching_loop.ogg"),
	&"burning": preload("res://assets/sounds/stove/fire_burning_loop.ogg"),
	&"embers": preload("res://assets/sounds/stove/embers_loop.ogg"),
}
const POPS: Array[AudioStream] = [preload("res://assets/sounds/stove/fire_pop_1.ogg"), preload("res://assets/sounds/stove/fire_pop_2.ogg"),
		preload("res://assets/sounds/stove/fire_pop_3.ogg"), preload("res://assets/sounds/stove/fire_pop_4.ogg")]
const TICKS: Array[AudioStream] = [preload("res://assets/sounds/stove/iron_tick_1.ogg"), preload("res://assets/sounds/stove/iron_tick_2.ogg")]
const WOOD: Array[AudioStream] = [preload("res://assets/sounds/stove/wood_place_1.ogg"), preload("res://assets/sounds/stove/wood_place_2.ogg"),
		preload("res://assets/sounds/stove/wood_place_3.ogg")]
## Each loop at its full share, in dB, and how much of everything the shut door takes away.
const LOOP_DB: Dictionary[StringName, float] = {&"catching": -7.0, &"burning": -5.0, &"embers": -11.0}
const SHUT_DOOR_DB: float = -6.0
const SILENT_DB: float = -60.0
## A loop's share moves this fast (per second), so stages blend and a door does not click.
const BLEND_RATE: float = 0.8
## Seconds between pops of a full fire (random in the range), longer for a weak one; between ticks of the iron.
const POP_GAP: Vector2 = Vector2(2.5, 7.0)
const TICK_GAP: Vector2 = Vector2(5.0, 14.0)
## The iron ticks while the stove's warmth changes by at least this much per second.
const TICK_HEAT_RATE: float = 0.0015
const ONE_SHOT_DB: float = -4.0
const UNIT_SIZE: float = 2.2

## How many times each kind of single sound was started: &"pop", &"tick", &"wood" (tests read these).
var sounds_played: Dictionary[StringName, int] = {}

var _state: ClubhouseState = null
var _loops: Dictionary[StringName, AudioStreamPlayer3D] = {}
var _shares: Dictionary[StringName, float] = {&"catching": 0.0, &"burning": 0.0, &"embers": 0.0}
var _door: float = 0.0                       # 0 = shut, 1 = open, eased
var _shots: AudioStreamPlayer3D = null
var _pop_left: float = 4.0
var _tick_left: float = 8.0
var _heat_before: float = 0.0
var _heat_rate: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(room: ClubhouseRoom, state: ClubhouseState) -> void:
	_state = state
	_rng.randomize()
	position = ClubhouseRoom.transform_from(room.data["anchors"][StoveView.ANCHOR]) * Vector3(0.0, 0.12, 0.10)
	for id: StringName in LOOPS:
		var stream: AudioStreamOggVorbis = LOOPS[id].duplicate() as AudioStreamOggVorbis
		stream.loop = true
		var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player.name = "Loop_%s" % id
		player.stream = stream
		player.unit_size = UNIT_SIZE
		player.volume_db = SILENT_DB
		add_child(player)
		_loops[id] = player
	_shots = AudioStreamPlayer3D.new()
	_shots.name = "Shots"
	_shots.unit_size = UNIT_SIZE
	_shots.max_polyphony = 4
	add_child(_shots)
	_heat_before = state.stove.heat()
	state.stove_event.connect(_on_event)


func _process(delta: float) -> void:
	if _state == null or delta <= 0.0:
		return
	var fire: StoveFire = _state.stove
	_door = move_toward(_door, 1.0 if fire.door_open else 0.0, delta * 3.0)
	var wanted: Dictionary[StringName, float] = wanted_shares(fire)
	for id: StringName in _loops:
		_shares[id] = move_toward(_shares[id], wanted[id], delta * BLEND_RATE)
		var player: AudioStreamPlayer3D = _loops[id]
		var amount: float = _shares[id]
		if amount <= 0.001:
			if player.playing:
				player.stop()
			continue
		player.volume_db = LOOP_DB[id] + linear_to_db(amount) + SHUT_DOOR_DB * (1.0 - _door)
		if not player.playing:
			player.play(_rng.randf() * player.stream.get_length())
	# Pops of the burning wood: the bigger the fire, the more often.
	var level: float = fire.fire_level()
	if level > 0.15:
		_pop_left -= delta * level
		if _pop_left <= 0.0:
			_pop_left = _rng.randf_range(POP_GAP.x, POP_GAP.y)
			_shot(&"pop", POPS, ONE_SHOT_DB - 3.0 + SHUT_DOOR_DB * (1.0 - _door))
	# The iron works while it warms up or cools down.
	var heat: float = fire.heat()
	_heat_rate = lerpf(_heat_rate, absf(heat - _heat_before) / delta, clampf(delta * 0.5, 0.0, 1.0))
	_heat_before = heat
	if _heat_rate > TICK_HEAT_RATE:
		_tick_left -= delta
		if _tick_left <= 0.0:
			_tick_left = _rng.randf_range(TICK_GAP.x, TICK_GAP.y)
			_shot(&"tick", TICKS, ONE_SHOT_DB - 6.0)


## How much of each loop the fire asks for now (0..1): the young fire's crackle while it catches, the full fire by
## the height of its flames, the coals by their glow where no flames cover them.
static func wanted_shares(fire: StoveFire) -> Dictionary[StringName, float]:
	var level: float = fire.fire_level()
	var catching: bool = fire.stage == StoveFire.Stage.CATCHING
	return {
		&"catching": clampf(0.35 + level * 1.5, 0.0, 1.0) if catching else 0.0,
		&"burning": 0.0 if catching else clampf(level, 0.0, 1.0),
		&"embers": clampf(fire.ember_level() * (1.0 - level), 0.0, 1.0),
	}


## The share each loop plays at now (tests read it).
func share(id: StringName) -> float:
	return _shares.get(id, 0.0)


func _on_event(id: StringName) -> void:
	match id:
		&"piece_added":
			_shot(&"wood", WOOD, ONE_SHOT_DB)
		&"piece_caught", &"caught":
			_shot(&"pop", POPS, ONE_SHOT_DB - 1.0)


func _shot(kind: StringName, streams: Array[AudioStream], volume_db: float) -> void:
	sounds_played[kind] = int(sounds_played.get(kind, 0)) + 1
	_shots.stream = streams[_rng.randi() % streams.size()]
	_shots.volume_db = volume_db
	_shots.pitch_scale = _rng.randf_range(0.94, 1.06)
	_shots.play()
