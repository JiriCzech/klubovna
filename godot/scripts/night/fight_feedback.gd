class_name FightFeedback
extends Node
## Single place that fires combat feedback by tier (plan_finale_arkada, F1): trauma-based camera shake decaying on
## real time, hit-stop routed through `App`, 2D kill confirmation layers (low thump, wet head crack), and blood bursts
## / persistent snow stains. Every tunable lives in `FinaleConfig`.

enum Tier { SHOT, HIT, KILL, HEAD_KILL, GRAB, BITE }

const FIGHT_DIR: String = "res://assets/sounds/fight/"

var config: FinaleConfig = null
## Skips playing audio streams in headless runs so dummy audio does not hold OGG playbacks across quit().
var headless_silent: bool = DisplayServer.get_name() == "headless"
## A network game: no hit-stop, it would slow the host's world for everybody.
var networked: bool = false
## Current trauma (0..1), decays on real time even while `Engine.time_scale` is 0.
var trauma: float = 0.0
## Counts of fired tiers (for tests).
var tier_counts: Dictionary[int, int] = {
	Tier.SHOT: 0,
	Tier.HIT: 0,
	Tier.KILL: 0,
	Tier.HEAD_KILL: 0,
	Tier.GRAB: 0,
	Tier.BITE: 0,
}

var _player: PlayerController = null
var _audio: FinaleAudio = null
var _world: Node = null
var _thump_player: AudioStreamPlayer = null
var _crack_player: AudioStreamPlayer = null
var _wet_player: AudioStreamPlayer = null
var _noise_t: float = 0.0
var _last_usec: int = 0
var _roll_applied: float = 0.0
var _camera_driven: Camera3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(player: PlayerController, audio: FinaleAudio, cfg: FinaleConfig = null, world: Node = null) -> void:
	_player = player
	_audio = audio
	config = cfg if cfg != null else FinaleConfig.load_default()
	_world = world if world != null else get_parent()
	_rng.seed = 4247
	_build_players()


func _build_players() -> void:
	if _thump_player != null:
		return
	_thump_player = AudioStreamPlayer.new()
	_thump_player.name = "KillThump"
	_thump_player.stream = _load_sound("shot_body.ogg")
	_thump_player.volume_db = config.kill_thump_db
	_thump_player.max_polyphony = 4
	add_child(_thump_player)

	var cracks: AudioStreamRandomizer = AudioStreamRandomizer.new()
	for file_name: String in ["hit_head_1.ogg", "hit_head_2.ogg"]:
		var stream: AudioStream = _load_sound(file_name)
		if stream != null:
			cracks.add_stream(-1, stream)
	_crack_player = AudioStreamPlayer.new()
	_crack_player.name = "HeadCrack"
	_crack_player.stream = cracks if cracks.streams_count > 0 else null
	_crack_player.volume_db = config.head_crack_db
	_crack_player.max_polyphony = 4
	add_child(_crack_player)

	var wet: AudioStreamRandomizer = AudioStreamRandomizer.new()
	for file_name: String in ["bite_1.ogg", "bite_3.ogg"]:
		var stream: AudioStream = _load_sound(file_name)
		if stream != null:
			wet.add_stream(-1, stream)
	_wet_player = AudioStreamPlayer.new()
	_wet_player.name = "HeadWet"
	_wet_player.stream = wet if wet.streams_count > 0 else null
	_wet_player.volume_db = -2.5
	_wet_player.max_polyphony = 4
	add_child(_wet_player)


func _load_sound(file_name: String) -> AudioStream:
	var path: String = FIGHT_DIR + file_name
	return load(path) as AudioStream if ResourceLoader.exists(path) else null


## True when all three kill feedback audio streams are loaded.
func has_kill_streams() -> bool:
	return (_thump_player != null and _thump_player.stream != null
			and _crack_player != null and _crack_player.stream != null
			and _wet_player != null and _wet_player.stream != null)


## Adds trauma clamped to [0, 1].
func add_trauma(amount: float) -> void:
	if amount <= 0.0:
		return
	if trauma <= 0.0:
		_last_usec = Time.get_ticks_usec()
	trauma = minf(trauma + amount, 1.0)


## Fires one feedback tier bundle: particles, stains, sound layers, camera trauma, and head-kill hit-stop.
func fire(tier: Tier, point: Vector3 = Vector3.ZERO, normal: Vector3 = Vector3.UP,
		direction: Vector3 = Vector3.FORWARD, head_hit: bool = false, streak_level: int = 0) -> void:
	if config == null:
		config = FinaleConfig.load_default()
	tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
	var spray_dir: Vector3 = (direction * 0.7 + normal * 0.3).normalized()
	var flat_dir: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat_dir.length() > 0.001:
		flat_dir = flat_dir.normalized()
	else:
		flat_dir = Vector3.FORWARD
	var target_world: Node = _world if _world != null and is_instance_valid(_world) else get_parent()
	var streak_pitch: float = 1.0 + clampf(float(maxi(streak_level - 1, 0)) * 0.035, 0.0, 0.24)

	match tier:
		Tier.SHOT:
			add_trauma(config.trauma_shot)
		Tier.GRAB:
			add_trauma(config.trauma_grab)
		Tier.BITE:
			add_trauma(config.trauma_bite)
		Tier.HIT:
			add_trauma(config.trauma_hit)
			if _audio != null and not headless_silent:
				var hit_snd: StringName = StringName("hit_head_%d" % _rng.randi_range(1, 2)) if head_hit \
						else StringName("hit_flesh_%d" % _rng.randi_range(1, 5))
				_audio.play_at(hit_snd, point, -0.5, _rng.randf_range(0.92, 1.08), 3.0)
			if target_world != null:
				CharacterWounds.spray(target_world, point, spray_dir, 26 if head_hit else 20, head_hit)
				if _rng.randf() < 0.55:
					CharacterWounds.stain(target_world, point + flat_dir * 0.55, 0.42, config.max_blood_stains)
		Tier.KILL:
			add_trauma(config.trauma_kill)
			if _audio != null and not headless_silent:
				var kill_snd: StringName = StringName("hit_flesh_%d" % _rng.randi_range(1, 5))
				_audio.play_at(kill_snd, point, 0.5, _rng.randf_range(0.88, 1.02), 3.5)
			if _thump_player != null and _thump_player.stream != null and not headless_silent:
				_thump_player.volume_db = config.kill_thump_db + 0.8
				_thump_player.pitch_scale = _rng.randf_range(0.56, 0.62) * streak_pitch
				_thump_player.play()
			if target_world != null:
				CharacterWounds.spray(target_world, point, spray_dir, 36, true)
				CharacterWounds.stain(target_world, point + flat_dir * 0.50, 0.68, config.max_blood_stains)
		Tier.HEAD_KILL:
			add_trauma(config.trauma_head_kill)
			if _audio != null and not headless_silent:
				var head_snd: StringName = StringName("hit_head_%d" % _rng.randi_range(1, 2))
				_audio.play_at(head_snd, point, 1.2, _rng.randf_range(0.92, 1.06), 4.0)
			if _thump_player != null and _thump_player.stream != null and not headless_silent:
				_thump_player.volume_db = config.kill_thump_db + 1.6
				_thump_player.pitch_scale = _rng.randf_range(0.52, 0.58) * streak_pitch
				_thump_player.play()
			if _crack_player != null and _crack_player.stream != null and not headless_silent:
				_crack_player.volume_db = config.head_crack_db + 1.0
				_crack_player.pitch_scale = _rng.randf_range(0.94, 1.06) * streak_pitch
				_crack_player.play()
			if _wet_player != null and _wet_player.stream != null and not headless_silent:
				_wet_player.volume_db = -1.2
				_wet_player.pitch_scale = _rng.randf_range(1.18, 1.32)
				_wet_player.play()
			if target_world != null:
				CharacterWounds.head_burst(target_world, point, direction)
				CharacterWounds.stain(target_world, point + flat_dir * 0.45, 0.95, config.max_blood_stains)
				CharacterWounds.stain(target_world, point + flat_dir * 1.10, 0.62, config.max_blood_stains)
			var app_node: Node = get_tree().root.get_node_or_null("App") if is_inside_tree() and not networked else null
			if app_node != null and app_node.has_method("hit_stop"):
				app_node.call("hit_stop", config.hit_stop_head_seconds, config.hit_stop_time_scale)


## Real-time trauma decay (called by `_process` and also usable directly from headless tests).
func step_real_time(camera_override: Camera3D = null) -> void:
	var camera: Camera3D = camera_override
	if camera == null and _player != null and is_instance_valid(_player):
		camera = _player.active_camera()
	if _camera_driven != null and _camera_driven != camera:
		_reset_camera(_camera_driven)
	if trauma <= 0.0:
		if _camera_driven != null:
			_reset_camera(_camera_driven)
		return
	var now: int = Time.get_ticks_usec()
	var dt: float = clampf(float(now - _last_usec) / 1000000.0, 0.0, 0.1)
	_last_usec = now
	var decay: float = config.trauma_decay if config != null else 2.4
	trauma = maxf(trauma - decay * dt, 0.0)
	if camera == null:
		return
	_camera_driven = camera
	if trauma <= 0.0:
		_reset_camera(camera)
		return
	var shake: float = trauma * trauma * GameSettings.screen_shake()
	_noise_t += dt * 32.0
	var max_off: Vector2 = config.shake_max_offset if config != null else Vector2(0.026, 0.020)
	var max_roll: float = deg_to_rad(config.shake_max_roll_deg if config != null else 1.5)
	camera.h_offset = max_off.x * sin(_noise_t * 1.7) * shake
	camera.v_offset = max_off.y * sin(_noise_t * 2.3) * shake
	var target_roll: float = max_roll * sin(_noise_t * 1.1) * shake
	camera.rotation.z += target_roll - _roll_applied
	_roll_applied = target_roll


func _process(_delta: float) -> void:
	step_real_time()


func _reset_camera(camera: Camera3D) -> void:
	if is_instance_valid(camera):
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		camera.rotation.z -= _roll_applied
	_roll_applied = 0.0
	_camera_driven = null


func _exit_tree() -> void:
	trauma = 0.0
	if _camera_driven != null:
		_reset_camera(_camera_driven)
	for player: AudioStreamPlayer in [_thump_player, _crack_player, _wet_player]:
		if player != null and is_instance_valid(player):
			player.stop()
			if player.stream is AudioStreamRandomizer:
				var rnd: AudioStreamRandomizer = player.stream as AudioStreamRandomizer
				while rnd.streams_count > 0:
					rnd.remove_stream(rnd.streams_count - 1)
			player.stream = null
