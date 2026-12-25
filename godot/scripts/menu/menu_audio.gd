class_name MenuAudio
extends Node
## The sounds of the title scene (plan_flow_vecera, block 2, step 2f; the files are made by `tools/build_arrival_audio.py`).
##
## The menu waits in the yard at night: a quiet piano tune (it plays, pauses, plays again) under the wind, whose
## loudness and pitch follow the gusts of `YardNight`. "Nový večer" (`begin_arrival()`) fades the tune out; the arrival
## has only natural sounds, each played where it happens from the `cue(id, at)` of `ArrivalScene`: the steps in the
## snow, the gate's latch and creak, the key, the door, the wall switch, the neon (its start, then its hum). When the
## door shuts the wind turns muffled and quieter (its own bus with a low-pass filter); once the neon is on the wind dies
## away, as the walls would let little of it in (the game scene goes on with the neon's hum, `ClubhouseGame`). The
## room itself is silent (the user, 2026-12-10: no room tone; the stove will give the room its sound once it burns).
##
## Add it to the 3D world of the title scene (its SubViewport needs `audio_listener_enable_3d`, the camera is the
## listener), then call `setup()`. Nothing here depends on the times of the arrival: it only reacts to the cues.

const TUNE: AudioStream = preload("res://assets/music/menu_tune.ogg")
const WIND: AudioStream = preload("res://assets/sounds/arrival/wind_loop.ogg")
const NEON_HUM: AudioStream = preload("res://assets/sounds/arrival/neon_hum_loop.ogg")
## Three sets of snow steps (A: 613849, B: 432285, C: 378056), six single steps each, all at the same loudness. `step_set`
## chooses one.
const STEP_SETS: Dictionary[String, Array] = {
	"a": [
		preload("res://assets/sounds/arrival/snow_step_a_1.ogg"),
		preload("res://assets/sounds/arrival/snow_step_a_2.ogg"),
		preload("res://assets/sounds/arrival/snow_step_a_3.ogg"),
		preload("res://assets/sounds/arrival/snow_step_a_4.ogg"),
		preload("res://assets/sounds/arrival/snow_step_a_5.ogg"),
		preload("res://assets/sounds/arrival/snow_step_a_6.ogg"),
	],
	"b": [
		preload("res://assets/sounds/arrival/snow_step_b_1.ogg"),
		preload("res://assets/sounds/arrival/snow_step_b_2.ogg"),
		preload("res://assets/sounds/arrival/snow_step_b_3.ogg"),
		preload("res://assets/sounds/arrival/snow_step_b_4.ogg"),
		preload("res://assets/sounds/arrival/snow_step_b_5.ogg"),
		preload("res://assets/sounds/arrival/snow_step_b_6.ogg"),
	],
	"c": [
		preload("res://assets/sounds/arrival/snow_step_c_1.ogg"),
		preload("res://assets/sounds/arrival/snow_step_c_2.ogg"),
		preload("res://assets/sounds/arrival/snow_step_c_3.ogg"),
		preload("res://assets/sounds/arrival/snow_step_c_4.ogg"),
		preload("res://assets/sounds/arrival/snow_step_c_5.ogg"),
		preload("res://assets/sounds/arrival/snow_step_c_6.ogg"),
	],
}
const DEFAULT_STEP_SET: String = "a"      # the user's pick by ear from the three sets (2026-12-10)
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"gate_latch": preload("res://assets/sounds/arrival/gate_latch.ogg"),
	&"gate_creak": preload("res://assets/sounds/arrival/gate_creak.ogg"),
	&"key_unlock": preload("res://assets/sounds/arrival/key_unlock.ogg"),
	&"door_open": preload("res://assets/sounds/arrival/door_open.ogg"),
	&"door_shut": preload("res://assets/sounds/arrival/door_shut.ogg"),
	&"switch_click": preload("res://assets/sounds/arrival/switch_click.ogg"),
	&"neon_start": preload("res://assets/sounds/arrival/neon_start.ogg"),
}
## Names in `sounds_played` for what has no entry in SOUNDS.
const STEP_SOUND: StringName = &"snow_step"
const TUNE_SOUND: StringName = &"menu_tune"
const WIND_SOUND: StringName = &"wind_loop"
const HUM_SOUND: StringName = &"neon_hum_loop"

const WIND_BUS: StringName = &"MenuWind"
const SILENT_DB: float = -60.0
## The tune: how loud it plays (the file's RMS is -20 dBFS), how it comes and goes, how long it waits between plays.
const TUNE_DB: float = -17.0
const TUNE_FADE_IN_SEC: float = 4.0
const TUNE_FADE_OUT_SEC: float = 2.0
const TUNE_PAUSE_SEC: float = 14.0
## The wind (the file's RMS is -30 dBFS): calm level, what a full gust adds, how far a gust lifts the pitch, how the
## level follows the gust (1/s). Inside: quieter and muffled.
const WIND_CALM_DB: float = -4.0
const WIND_GUST_DB: float = 7.0
const WIND_GUST_PITCH: float = 0.05
const WIND_FOLLOW: float = 2.5
const WIND_INSIDE_DB: float = -14.0
const WIND_OPEN_HZ: float = 20500.0
const WIND_MUFFLED_HZ: float = 650.0
const WIND_MUFFLE_SEC: float = 0.9
const WIND_END_SEC: float = 3.5
## The neon's hum. The game scene starts its own at the same level (`ClubhouseGame`).
const NEON_HUM_DB: float = 0.0
const NEON_HUM_UNIT_SIZE: float = 2.5
const NEON_HUM_DELAY_SEC: float = 0.8
const NEON_HUM_FADE_SEC: float = 1.4
## The hum holds its level this long after it has faded in, then fades over `NEON_HUM_DIM_SEC` to the rest level (where
## it stays; the game scene has it only near the sign).
const NEON_HUM_HOLD_SEC: float = 3.0
const NEON_HUM_DIM_SEC: float = 2.0
const NEON_HUM_REST_DB: float = -26.0
## The steps: level (dB, before the 3D attenuation) and pitch are drawn anew for every step.
const STEP_DB_MIN: float = -10.5
const STEP_DB_MAX: float = -7.5
const STEP_PITCH_MIN: float = 0.94
const STEP_PITCH_MAX: float = 1.06
## The gate is far away and off screen: one soft hint. Levels in dB; the files are low-passed already.
## The creak starts this long after the latch lifts (opening); shutting is only the latch, at once.
const GATE_CREAK_DELAY_SEC: float = 0.3
const GATE_LATCH_DB: float = -14.0
const GATE_CREAK_DB: float = -18.0
const GATE_SHUT_LATCH_DB: float = -17.0
## The door (the files are 1.24 s and 1.95 s long).
const DOOR_OPEN_DB: float = -11.0
const DOOR_SHUT_DB: float = -6.0
## The door's shut sound is cut so that its thud is 1.05 s in (tools/build_arrival_audio.py); at this pitch it is 0.91 s,
## about when the door in `ArrivalScene` is shut.
const DOOR_SHUT_PITCH: float = 1.15

## Cues heard (id -> count) and sounds played (name -> count), for tests.
var played: Dictionary[StringName, int] = {}
var sounds_played: Dictionary[StringName, int] = {}
## The wind's level before the gust is added (it falls when the door shuts); tweened.
var wind_base_db: float = SILENT_DB
## The set the steps are taken from: "a", "b" or "c". A name that is not a set is ignored.
var step_set: String = DEFAULT_STEP_SET:
	set(value):
		if STEP_SETS.has(value) and value != step_set:
			step_set = value
			_last_step = -1
## The last step played, for tests and the pick scene: its stream's file, level in dB, pitch, and the order of the
## variants (the last 64).
var last_step_path: String = ""
var last_step_db: float = 0.0
var last_step_pitch: float = 1.0
var step_history: Array[int] = []

var _night: YardNight = null
var _wind: AudioStreamPlayer = null
var _tune: AudioStreamPlayer = null
var _hum: AudioStreamPlayer3D = null
var _hum_tween: Tween = null
var _tune_wanted: bool = true
var _tune_tween: Tween = null
var _inside: bool = false
var _own_bus: bool = false
var _last_step: int = -1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _enter_tree() -> void:
	# The wind has a bus of its own, to be muffled when the door shuts (removed again in `_exit_tree`).
	if AudioServer.get_bus_index(WIND_BUS) < 0:
		AudioServer.add_bus()
		var bus: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, WIND_BUS)
		AudioServer.set_bus_send(bus, GameAudio.BUS_SFX if AudioServer.get_bus_index(GameAudio.BUS_SFX) >= 0 else &"Master")
		var filter: AudioEffectLowPassFilter = AudioEffectLowPassFilter.new()
		filter.cutoff_hz = WIND_OPEN_HZ
		filter.db = AudioEffectFilter.FILTER_24DB
		AudioServer.add_bus_effect(bus, filter)
		_own_bus = true


func _exit_tree() -> void:
	if _own_bus:
		var bus: int = AudioServer.get_bus_index(WIND_BUS)
		if bus >= 0:
			AudioServer.remove_bus(bus)
		_own_bus = false


func _ready() -> void:
	_rng.randomize()
	_wind = _make_player("Wind", WIND, SILENT_DB, WIND_BUS)
	_tune = _make_player("Tune", TUNE, SILENT_DB, GameAudio.BUS_MUSIC if AudioServer.get_bus_index(GameAudio.BUS_MUSIC) >= 0 else &"Master")
	_tune.finished.connect(_on_tune_finished)
	_hum = AudioStreamPlayer3D.new()
	_hum.name = "NeonHum"
	_hum.stream = NEON_HUM
	_hum.unit_size = NEON_HUM_UNIT_SIZE
	_hum.volume_db = SILENT_DB
	add_child(_hum)


## Starts the wind and the tune. `arrival` and `night` may be null (no arena): then the wind is steady and no cue
## sounds.
func setup(arrival: ArrivalScene, night: YardNight) -> void:
	_night = night
	if arrival != null:
		arrival.cue.connect(_on_cue)
		arrival.finished.connect(_on_arrival_finished)
	wind_base_db = WIND_CALM_DB
	_wind.volume_db = SILENT_DB
	_wind.play()
	_count_sound(WIND_SOUND)
	_play_tune(TUNE_FADE_IN_SEC)


func _process(delta: float) -> void:
	if _wind == null or not _wind.playing:
		return
	var gust: float = _night.gust if is_instance_valid(_night) else 0.0
	var follow: float = 1.0 - exp(-delta * WIND_FOLLOW)
	_wind.volume_db = lerpf(_wind.volume_db, wind_base_db + gust * WIND_GUST_DB, follow)
	_wind.pitch_scale = lerpf(_wind.pitch_scale, 1.0 + gust * WIND_GUST_PITCH, follow)


## "Nový večer": the tune fades out and does not come back; the arrival has only natural sounds.
func begin_arrival() -> void:
	_tune_wanted = false
	if _tune_tween != null:
		_tune_tween.kill()
	_tune_tween = create_tween()
	_tune_tween.tween_property(_tune, "volume_db", SILENT_DB, TUNE_FADE_OUT_SEC)
	_tune_tween.tween_callback(_tune.stop)


## Everything fades out over `seconds` (the arrival was skipped: the game scene comes up in a moment).
func silence(seconds: float) -> void:
	begin_arrival()
	var fade: Tween = create_tween().set_parallel(true)
	fade.tween_property(self, "wind_base_db", SILENT_DB, seconds)
	if _hum_tween != null:
		_hum_tween.kill()
	fade.tween_property(_hum, "volume_db", SILENT_DB, seconds)


func tune_playing() -> bool:
	return _tune != null and _tune.playing


func tune_volume_db() -> float:
	return _tune.volume_db


func wind_volume_db() -> float:
	return _wind.volume_db


func wind_pitch() -> float:
	return _wind.pitch_scale


func wind_cutoff_hz() -> float:
	return _lowpass().cutoff_hz


func hum_playing() -> bool:
	return _hum != null and _hum.playing


func hum_volume_db() -> float:
	return _hum.volume_db


## The streams that loop (tests check that each has `loop` set).
static func looped_streams() -> Array[AudioStream]:
	return [WIND, NEON_HUM]


## Every stream the scene plays (tests load-check them).
static func all_streams() -> Array[AudioStream]:
	var out: Array[AudioStream] = [TUNE, WIND, NEON_HUM]
	for step_streams: Array in STEP_SETS.values():
		for stream: AudioStream in step_streams:
			out.append(stream)
	out.append_array(SOUNDS.values())
	return out


## One footstep in the snow at `at`: a variant of the current set (never the same as the last one), with a slightly
## different level and pitch each time.
func play_step(at: Vector3) -> void:
	var streams: Array = STEP_SETS[step_set]
	var index: int = _rng.randi() % streams.size()
	if index == _last_step:
		index = (index + 1) % streams.size()
	_last_step = index
	step_history.append(index)
	if step_history.size() > 64:
		step_history.remove_at(0)
	var stream: AudioStream = streams[index]
	last_step_path = stream.resource_path
	last_step_db = _rng.randf_range(STEP_DB_MIN, STEP_DB_MAX)
	last_step_pitch = _rng.randf_range(STEP_PITCH_MIN, STEP_PITCH_MAX)
	_one_shot(STEP_SOUND, stream, at, last_step_db, last_step_pitch, 6.0)


func _on_cue(id: StringName, at: Vector3) -> void:
	played[id] = int(played.get(id, 0)) + 1
	match id:
		&"step":
			play_step(at)
		&"gate_open":
			_one_shot(&"gate_latch", SOUNDS[&"gate_latch"], at, GATE_LATCH_DB, 1.0, 8.0)
			_later(GATE_CREAK_DELAY_SEC, _one_shot.bind(&"gate_creak", SOUNDS[&"gate_creak"], at, GATE_CREAK_DB, 1.0, 8.0))
		&"gate_shut":
			_one_shot(&"gate_latch", SOUNDS[&"gate_latch"], at, GATE_SHUT_LATCH_DB, 0.95, 8.0)
		&"door_unlock":
			_one_shot(&"key_unlock", SOUNDS[&"key_unlock"], at, -4.0, 1.0, 4.0)
		&"door_open":
			_one_shot(&"door_open", SOUNDS[&"door_open"], at, DOOR_OPEN_DB, 1.0, 5.0)
		&"door_shut":
			_one_shot(&"door_shut", SOUNDS[&"door_shut"], at, DOOR_SHUT_DB, DOOR_SHUT_PITCH, 5.0)
			_go_inside()
		&"lights_on":
			_one_shot(&"switch_click", SOUNDS[&"switch_click"], at, -3.0, 1.0, 3.0)
		&"neon_on":
			_one_shot(&"neon_start", SOUNDS[&"neon_start"], at, -4.0, 1.0, 3.0)
			_later(NEON_HUM_DELAY_SEC, _start_hum.bind(at))
			_end_wind()


## The door is shut: the wind is muffled and quieter.
func _go_inside() -> void:
	if _inside:
		return
	_inside = true
	create_tween().tween_method(_set_cutoff, wind_cutoff_hz(), WIND_MUFFLED_HZ, WIND_MUFFLE_SEC)
	create_tween().tween_property(self, "wind_base_db", WIND_INSIDE_DB, WIND_MUFFLE_SEC)


## The neon is on: what little wind got in dies away before the game scene (which has none) takes over.
func _end_wind() -> void:
	var fade: Tween = create_tween()
	fade.tween_property(self, "wind_base_db", SILENT_DB, WIND_END_SEC)
	fade.tween_callback(_wind.stop)


func _start_hum(at: Vector3) -> void:
	_hum.global_position = at
	_hum.volume_db = SILENT_DB
	_hum.play()
	_count_sound(HUM_SOUND)
	# It fades in, holds, then dims to the rest level and stays there.
	if _hum_tween != null:
		_hum_tween.kill()
	_hum_tween = create_tween()
	_hum_tween.tween_property(_hum, "volume_db", NEON_HUM_DB, NEON_HUM_FADE_SEC)
	_hum_tween.tween_interval(NEON_HUM_HOLD_SEC)
	_hum_tween.tween_property(_hum, "volume_db", NEON_HUM_REST_DB, NEON_HUM_DIM_SEC)


func _on_arrival_finished(skipped: bool) -> void:
	if skipped:
		silence(0.25)


## The tune plays from silence up to its level over `fade_in` seconds; when it ends, it pauses and plays again.
func _play_tune(fade_in: float) -> void:
	if not _tune_wanted or not is_inside_tree():
		return
	_tune.volume_db = SILENT_DB
	_tune.play()
	_count_sound(TUNE_SOUND)
	if _tune_tween != null:
		_tune_tween.kill()
	_tune_tween = create_tween()
	_tune_tween.tween_property(_tune, "volume_db", TUNE_DB, fade_in)


func _on_tune_finished() -> void:
	if _tune_wanted:
		_later(TUNE_PAUSE_SEC, _play_tune.bind(TUNE_FADE_IN_SEC * 0.5))


func _make_player(player_name: String, stream: AudioStream, volume_db: float, bus: StringName) -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.name = player_name
	player.stream = stream
	player.volume_db = volume_db
	player.bus = bus
	add_child(player)
	return player


## One sound at a place in the world (the camera of the title scene is the listener); the player frees itself.
func _one_shot(sound: StringName, stream: AudioStream, at: Vector3, volume_db: float, pitch: float, unit_size: float) -> void:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.name = "Cue_" + String(sound)
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = unit_size
	add_child(player)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()
	_count_sound(sound)


func _later(seconds: float, action: Callable) -> void:
	get_tree().create_timer(seconds).timeout.connect(action)


func _count_sound(sound: StringName) -> void:
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1


func _lowpass() -> AudioEffectLowPassFilter:
	return AudioServer.get_bus_effect(AudioServer.get_bus_index(WIND_BUS), 0) as AudioEffectLowPassFilter


func _set_cutoff(hz: float) -> void:
	_lowpass().cutoff_hz = hz
