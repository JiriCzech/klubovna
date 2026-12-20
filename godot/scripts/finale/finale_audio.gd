class_name FinaleAudio
extends Node3D
## The finale's sounds (`tools/build_finale_sounds.py` writes them to `assets/sounds/finale/`; the room's own, such as
## the door, come from `assets/sounds/`): pools of players for sounds in the world and for the player's own, and the
## loops of the night (wind, a low drone) and of fear (the heartbeat).

const FINALE_DIR: String = "res://assets/sounds/finale/"
const ROOM_DIR: String = "res://assets/sounds/"
## Recordings cut by `tools/build_fight_audio.py` (the voices of the dead, the pistol's layers, impacts).
const FIGHT_DIR: String = "res://assets/sounds/fight/"
## Where a sound is looked for, in this order: [folder, extension]. A name found in an earlier folder keeps that file.
const SOURCES: Array[Array] = [[FINALE_DIR, ".wav"], [ROOM_DIR, ".wav"], [FIGHT_DIR, ".ogg"]]
const LOOPED: Array[StringName] = [&"wind_loop", &"drone_loop"]
const POOL_3D: int = 20
const POOL_2D: int = 8

## Seconds between heartbeats (0 = none) and its loudness.
var heart_interval: float = 0.0
var heart_volume_db: float = -8.0

var _streams: Dictionary[StringName, AudioStream] = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _next_3d: int = 0
var _next_2d: int = 0
var _loops: Dictionary[StringName, AudioStreamPlayer] = {}
var _heart_left: float = 0.0
var missing: PackedStringArray = PackedStringArray()


func stop_all() -> void:
	for player: AudioStreamPlayer3D in _pool_3d:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	for player: AudioStreamPlayer in _pool_2d:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	for sound_key: StringName in _loops:
		var loop_player: AudioStreamPlayer = _loops[sound_key]
		if is_instance_valid(loop_player):
			loop_player.stop()
			loop_player.stream = null
	_streams.clear()


func _exit_tree() -> void:
	stop_all()


func _ready() -> void:
	for index: int in range(POOL_3D):
		var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player.name = "World%02d" % index
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.max_distance = 70.0
		player.panning_strength = 1.0
		add_child(player)
		_pool_3d.append(player)
	for index: int in range(POOL_2D):
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "Own%02d" % index
		add_child(player)
		_pool_2d.append(player)


func _process(delta: float) -> void:
	if heart_interval <= 0.0:
		_heart_left = 0.0
		return
	_heart_left -= delta
	if _heart_left <= 0.0:
		_heart_left = heart_interval
		play(&"heartbeat", heart_volume_db)


## The stream of a sound by its name (finale sounds first, then the room's, then the fight's), null when there is none.
func stream(sound: StringName) -> AudioStream:
	if _streams.has(sound):
		return _streams[sound]
	var res: AudioStream = null
	for source: Array in SOURCES:
		var path: String = String(source[0]) + String(sound) + String(source[1])
		if ResourceLoader.exists(path):
			res = load(path) as AudioStream
			break
	if res == null:
		if not missing.has(String(sound)):
			missing.append(String(sound))
			push_warning("FinaleAudio: no sound '%s'." % sound)
	elif LOOPED.has(sound) and res is AudioStreamWAV:
		var wav: AudioStreamWAV = (res as AudioStreamWAV).duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
		res = wav
	_streams[sound] = res
	return res


## A sound at a point in the world. `unit_size` is how far it stays at full loudness (a shot carries far).
func play_at(sound: StringName, point: Vector3, volume_db: float = 0.0, pitch: float = 1.0, unit_size: float = 4.0) -> AudioStreamPlayer3D:
	var res: AudioStream = stream(sound)
	if res == null or _pool_3d.is_empty():
		return null
	var player: AudioStreamPlayer3D = _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	player.stream = res
	player.global_position = point
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = unit_size
	player.play()
	return player


## A sound of the player's own (their shot, their breath), not in the world.
func play(sound: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> AudioStreamPlayer:
	var res: AudioStream = stream(sound)
	if res == null or _pool_2d.is_empty():
		return null
	var player: AudioStreamPlayer = _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _pool_2d.size()
	player.stream = res
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()
	return player


## Starts or fades a loop of the night to `volume_db` over `seconds` (-80 silences it).
func loop(sound: StringName, volume_db: float, seconds: float = 1.0) -> void:
	var player: AudioStreamPlayer = _loops.get(sound, null)
	if player == null:
		var res: AudioStream = stream(sound)
		if res == null:
			return
		player = AudioStreamPlayer.new()
		player.name = "Loop_" + String(sound)
		player.stream = res
		player.volume_db = -80.0
		add_child(player)
		_loops[sound] = player
	if not player.playing and volume_db > -79.0:
		player.play()
	var tween: Tween = create_tween()
	tween.tween_property(player, "volume_db", volume_db, maxf(seconds, 0.01))
