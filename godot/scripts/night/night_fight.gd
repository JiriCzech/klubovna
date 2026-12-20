class_name NightFight
extends Node
## Owner of outdoor zombie combat (`plan_finale_arkada`, F2–F3): wraps `FinaleState` as the single
## authority for zombie health, grabs, bites, and survival, drives hunting waves, directional cues,
## behind-player audio warnings, kill streaks, and best-score persistence for "Střelnice".
## Also implements the host interface expected by `SurvivorAI` for Stage F3.

signal spoke(speaker: String, text: String)

const BEST_PATH: String = "user://range_best.json"
const DEFAULT_BODIES: int = 34
const DEFAULT_UP_AT_ONCE: int = 14
const RING_WAIT_STEPS: int = 180
const MAP_READY_WITHIN: float = 1.5
const PLAYER_HOLD_DISTANCE: float = 0.78
const DEATH_VIEW_SECONDS: float = 2.2
const DEATH_CAMERA_FAR: float = 90.0
const LOWPASS_NORMAL_HZ: float = 20500.0
const LOWPASS_GRAB_HZ: float = 850.0
const WAVE_CUES: Array[StringName] = [&"z_growl_long", &"z_moan_long"]
const BEHIND_STEPS: Array[StringName] = [&"step_snow_1", &"step_snow_2", &"step_snow_3"]
const WAVE_SIDES: Array[Vector3] = [Vector3(-1.0, 0.0, 0.35), Vector3(1.0, 0.0, 0.35), Vector3(0.0, 0.0, 1.0)]

var running: bool = false
var grab_enabled: bool = true
var grab_sabotage: bool = false
var wave_mode: bool = true
var crowd_benchmark: bool = false
var crowd_target: int = 0
var bodies: int = DEFAULT_BODIES
var up_at_once: int = DEFAULT_UP_AT_ONCE
var send_gap: float = 0.25

var config: FinaleConfig = null
var state: FinaleState = null
var yard: NightYard = null
var arena: FinaleArena = null
var gun: NightGun = null
var audio: FinaleAudio = null
var player: PlayerController = null
var player_id: int = 1
var hud: NightFightHud = null
var friends: Array[SurvivorAI] = []

## Counters & arcade stats (read by HUD and tests).
var sent: int = 0
var seen_starts: int = 0
var kills: int = 0
var head_kills: int = 0
var streak: int = 0
var best_streak: int = 0
var streak_left: float = 0.0
var wave_index: int = 0
var wave_remaining: int = 0
var wave_resting: bool = false
var elapsed: float = 0.0
var behind_alerts: int = 0
var best_kills: int = 0
var best_wave: int = 0
var best_streak_saved: int = 0
var best_path: String = BEST_PATH

var _send_left: float = 0.0
var _rest_left: float = 0.0
var _cue_left: float = 0.0
var _cue_pending: bool = false
var _wave_side: Vector3 = Vector3.BACK
var _ring_due: int = 0
var _use_first_ring: bool = false
var _behind_left: float = 0.0
var _last_part_by_zombie: Dictionary[int, StringName] = {}
var _fear: float = 0.0
var _last_fear_sent: float = -1.0
var _last_hud_key: String = ""
var _dying: bool = false
var _dying_time: float = 0.0
var _end_shown: bool = false
var _lowpass: AudioEffectLowPassFilter = null
var _lowpass_hz: float = LOWPASS_NORMAL_HZ
var _lowpass_target: float = LOWPASS_NORMAL_HZ
var _lowpass_active: bool = false
var _ring_player: AudioStreamPlayer = null
var _ai_by_id: Dictionary[int, SurvivorAI] = {}
var _next_friend_id: int = 2
var _catalog: CharacterCatalog = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(p_yard: NightYard, p_player: PlayerController, p_gun: NightGun, p_hud: NightFightHud = null) -> void:
	yard = p_yard
	player = p_player
	gun = p_gun
	hud = p_hud
	config = FinaleConfig.load_default()
	_rng.seed = 5381
	if audio == null:
		audio = FinaleAudio.new()
		audio.name = "FightAudio"
		add_child(audio)
	_build_lowpass_and_ring()
	load_best()


func _build_lowpass_and_ring() -> void:
	if _lowpass == null:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = LOWPASS_NORMAL_HZ
		_lowpass.resonance = 0.5
	if _ring_player == null:
		_ring_player = AudioStreamPlayer.new()
		_ring_player.name = "RescueRing"
		_ring_player.volume_db = -14.0
		_ring_player.stream = _make_ring_stream()
		add_child(_ring_player)


func _lowpass_index() -> int:
	if _lowpass == null:
		return -1
	var count: int = AudioServer.get_bus_effect_count(0)
	for i: int in range(count):
		if AudioServer.get_bus_effect(0, i) == _lowpass:
			return i
	return -1


func _set_lowpass(target_hz: float, enabled: bool, instant: bool = false) -> void:
	_lowpass_target = target_hz
	_lowpass_active = enabled
	if _lowpass == null:
		return
	if instant:
		_lowpass_hz = target_hz
		_lowpass.cutoff_hz = target_hz
	var idx: int = _lowpass_index()
	if enabled:
		if idx < 0:
			AudioServer.add_bus_effect(0, _lowpass)
			idx = _lowpass_index()
		if idx >= 0:
			AudioServer.set_bus_effect_enabled(0, idx, true)
	elif idx >= 0:
		AudioServer.remove_bus_effect(0, idx)


func _make_ring_stream() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 1.2
	var samples: int = int(duration * float(mix_rate))
	var data: PackedByteArray = PackedByteArray()
	data.resize(samples * 2)
	var freq: float = 3200.0
	for i: int in range(samples):
		var t: float = float(i) / float(mix_rate)
		var env: float = minf(t / 0.02, 1.0) * exp(-t * 2.8)
		var sample: int = clampi(int(round(sin(t * TAU * freq) * env * 0.45 * 32767.0)), -32768, 32767)
		data.encode_s16(i * 2, sample)
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = data
	return wav


func _exit_tree() -> void:
	var idx: int = _lowpass_index()
	if idx >= 0:
		AudioServer.remove_bus_effect(0, idx)
	_lowpass = null
	if _ring_player != null and is_instance_valid(_ring_player):
		_ring_player.stop()
		_ring_player.stream = null


## Starts the shooting range on the lane outside the gate (`grab_enabled` off keeps the gun-tuning mode).
func start_range(p_grab_enabled: bool = true, p_wave_mode: bool = true, p_crowd_target: int = 0,
		p_use_first_ring: bool = false) -> bool:
	if running or yard == null or not yard.is_dark():
		return false
	config = FinaleConfig.load_default()
	arena = yard.arena
	grab_enabled = p_grab_enabled
	wave_mode = p_wave_mode and p_crowd_target <= 0
	crowd_benchmark = p_crowd_target > 0
	crowd_target = p_crowd_target
	_use_first_ring = p_use_first_ring
	running = true

	state = FinaleState.new(config)
	state.add_survivor(player_id, "Hráč", true)
	state.give_gun(player_id, config.magazine_size, 999)
	yard.set_state(state)
	_connect_state()

	sent = 0
	seen_starts = 0
	kills = 0
	head_kills = 0
	streak = 0
	best_streak = 0
	streak_left = 0.0
	wave_index = 0
	wave_remaining = 0
	wave_resting = false
	elapsed = 0.0
	behind_alerts = 0
	_behind_left = 0.0
	_last_part_by_zombie.clear()
	_cue_pending = false
	_cue_left = 0.0
	_fear = 0.0
	_last_fear_sent = -1.0
	_last_hud_key = ""
	_dying = false
	_dying_time = 0.0
	_end_shown = false
	_set_lowpass(LOWPASS_NORMAL_HZ, false, true)
	if audio != null:
		audio.heart_interval = 0.0
	clear_friends()
	if gun != null:
		gun.set_locked(false)
		gun.set_rig_visible(true)

	var wanted_bodies: int = (crowd_target + 2) if crowd_benchmark else maxi(bodies, DEFAULT_BODIES)
	yard.prepare_horde(wanted_bodies)
	_ring_due = RING_WAIT_STEPS
	_send_left = 0.25
	if wave_mode:
		_prepare_wave(0)
	if hud != null:
		hud.hide_end_card()
		hud.set_active(true)
		_refresh_hud()
	return true


func set_grab_enabled(enabled: bool) -> void:
	grab_enabled = enabled
	if not enabled and state != null:
		var holder_id: int = state.held_by(player_id)
		if holder_id != 0:
			state.release(holder_id)
	for actor: ZombieActor in active_zombies():
		actor.allow_lunge = enabled
		actor.stop_distance = 0.0 if enabled else NightRange.STAND_OFF
	_refresh_hud()


func ring_out() -> bool:
	return running and _ring_due == 0


func stand_point() -> Vector3:
	if yard == null or yard.arena == null:
		return Vector3.INF
	var at: Vector3 = yard.arena.point("gate_middle") + NightRange.STAND_FROM_GATE
	return Vector3(at.x, yard.arena.ground_height(at.x, at.z, at.y), at.z)


func is_player_grabbed() -> bool:
	return running and state != null and state.life_of(player_id) == FinaleState.Life.GRABBED


func is_player_dead() -> bool:
	return running and state != null and state.life_of(player_id) == FinaleState.Life.DEAD


func fear_level() -> float:
	return _fear


func _connect_state() -> void:
	state.zombie_hit.connect(_on_zombie_hit)
	state.zombie_died.connect(_on_zombie_died)
	state.survivor_grabbed.connect(_on_grabbed)
	state.survivor_bitten.connect(_on_bitten)
	state.survivor_freed.connect(_on_freed)
	state.survivor_died.connect(_on_died)


func _on_zombie_hit(zombie_id: int, part: StringName, _damage: int, _killed: bool) -> void:
	_last_part_by_zombie[zombie_id] = part


func _on_zombie_died(zombie_id: int) -> void:
	kills += 1
	if _last_part_by_zombie.get(zombie_id, &"") == FinaleState.PART_HEAD:
		head_kills += 1
	_last_part_by_zombie.erase(zombie_id)
	streak += 1
	streak_left = config.streak_window_seconds
	best_streak = maxi(best_streak, streak)
	_refresh_hud()


func _survivor_node(survivor_id: int) -> PlayerController:
	if survivor_id == player_id:
		return player
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	return ai.controller if ai != null else null


func _bone_world(rig: CharacterRig, bone_name: String, fallback: Vector3) -> Vector3:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return fallback
	var bone: int = skel.find_bone(bone_name)
	return skel.global_transform * skel.get_bone_global_pose(bone).origin if bone >= 0 else fallback


func _app_node() -> Node:
	return get_tree().root.get_node_or_null("App") if is_inside_tree() else null


func _hit_stop(duration: float, scale: float) -> void:
	var app_ref: Node = _app_node()
	if app_ref != null and app_ref.has_method("hit_stop"):
		app_ref.call("hit_stop", duration, scale)


func _on_grabbed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	var node: PlayerController = _survivor_node(survivor_id)
	if actor != null and node != null:
		actor.hold(node, PLAYER_HOLD_DISTANCE if survivor_id == player_id else ZombieActor.HOLD_DISTANCE)
	if survivor_id == player_id:
		if gun != null and not grab_sabotage:
			gun.set_locked(true)
		if player != null:
			player.set_move(Vector2.ZERO)
		_hit_stop(config.hit_stop_grab_seconds, config.hit_stop_grab_scale)
		if gun != null and gun.feedback != null:
			gun.feedback.fire(FightFeedback.Tier.GRAB)
		if audio != null:
			audio.play(&"gasp_1", -1.0)
			if actor != null:
				audio.play_at(ZombieActor.VOICE_SNARL[_rng.randi_range(0, ZombieActor.VOICE_SNARL.size() - 1)],
						actor.head_point(), 2.0, _rng.randf_range(0.92, 1.06), 4.0)
		_set_lowpass(LOWPASS_GRAB_HZ, true)
	elif node != null and audio != null:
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
	CharacterWounds.spray(world_node(), skin, (toward + Vector3.UP * 0.4).normalized(), 14, false)
	if audio != null:
		audio.play_at(&"bite", skin, 0.0, _rng.randf_range(0.9, 1.1), 3.0)
	if survivor_id == player_id:
		if hud != null:
			hud.bite_flash(0.9)
		if gun != null and gun.feedback != null:
			gun.feedback.fire(FightFeedback.Tier.BITE)
		if audio != null:
			audio.play(&"cry", -4.0, _rng.randf_range(0.95, 1.08))


func struggle() -> void:
	if not is_player_grabbed():
		return
	state.struggle(player_id)
	if gun != null and gun.feedback != null:
		gun.feedback.add_trauma(0.14)
	if audio != null:
		audio.play(StringName("breath_%d" % _rng.randi_range(1, 2)), -5.0, _rng.randf_range(0.95, 1.15))


func _on_freed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	if actor != null and actor.is_active():
		actor.let_go(true)
	if survivor_id == player_id:
		if hud != null:
			hud.bite_flash(1.0)
		_hit_stop(config.hit_stop_rescue_seconds, config.hit_stop_rescue_scale)
		if _ring_player != null and DisplayServer.get_name() != "headless":
			_ring_player.play()
		if audio != null:
			audio.play(StringName("breath_%d" % _rng.randi_range(1, 2)), -3.0)
		_set_lowpass(LOWPASS_NORMAL_HZ, true)
		if gun != null:
			gun.set_locked(false)
	else:
		var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
		if ai != null:
			ai.thank()


func _on_died(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = zombie_by_id(zombie_id)
	if actor != null:
		actor.feed()
	if survivor_id == player_id:
		_player_died(actor)
		return
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	if ai == null:
		return
	var away: Vector3 = ai.controller.global_position - actor.global_position if actor != null else ai.controller.global_basis.z
	away.y = 0.0
	ai.fall_towards(away.normalized() if away.length() > 0.01 else Vector3.FORWARD)
	if audio != null:
		audio.play_at(&"cry", ai.controller.eye_position(), 0.0, _rng.randf_range(0.8, 0.95), 6.0)


func _player_died(killer: ZombieActor) -> void:
	_dying = true
	_dying_time = 0.0
	_end_shown = false
	if gun != null:
		gun.set_locked(true)
		gun.set_rig_visible(false)
	if player != null:
		player.rig.visible = false
		player.set_move(Vector2.ZERO)
		var up_at: Vector3 = killer.head_point() if killer != null else player.eye_position() + Vector3.UP
		var away: Vector3 = player.global_position - (killer.global_position if killer != null else player.global_position + player.global_basis.z)
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else player.global_basis.z
		var lie: Vector3 = player.global_position + away * 0.35 + Vector3.UP * 0.22
		var look: Vector3 = up_at - lie
		var up_vec: Vector3 = away.cross(Vector3.UP).normalized() if absf(look.normalized().y) > 0.95 else Vector3.UP
		var view: Transform3D = Transform3D(Basis.looking_at(look.normalized(), up_vec), lie)
		player.enter_focus(view, 72.0, 0.7)
		player.active_camera().far = DEATH_CAMERA_FAR
	if hud != null:
		hud.set_active(false)
	if audio != null:
		audio.play(&"gasp_2", -1.0, 0.85)
		audio.heart_interval = 1.4
		audio.heart_volume_db = -6.0
		audio.loop(&"drone_loop", -12.0, 3.0)


func _tick_fear(delta: float) -> void:
	var held: bool = is_player_grabbed()
	var progress: float = state.grab_progress(player_id) if state != null else 0.0
	if held:
		_fear = move_toward(_fear, 0.38 + 0.62 * progress, delta * 4.5)
		if audio != null:
			audio.heart_interval = lerpf(0.78, 0.34, progress)
			audio.heart_volume_db = lerpf(-8.0, 0.5, progress)
		var holder: ZombieActor = zombie_by_id(state.held_by(player_id))
		if holder != null and player != null:
			_turn_view_towards(holder.head_point(), 1.0 - exp(-8.5 * delta))
	else:
		_fear = move_toward(_fear, 0.0, delta * 0.6)
		if audio != null and not _dying:
			audio.heart_interval = 0.9 if _fear > 0.08 else 0.0
			audio.heart_volume_db = lerpf(-16.0, -8.0, clampf(_fear * 2.0, 0.0, 1.0))
	if hud != null:
		if not held and _fear <= 0.001 and _last_fear_sent <= 0.001:
			return
		var interval: float = audio.heart_interval if audio != null else 0.78
		var beat: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU / maxf(interval, 0.3))
		_last_fear_sent = _fear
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


func _tick_lowpass(delta: float) -> void:
	if _lowpass == null or not _lowpass_active:
		return
	var rate: float = (LOWPASS_NORMAL_HZ - LOWPASS_GRAB_HZ) / (0.28 if _lowpass_target < LOWPASS_NORMAL_HZ * 0.5 else 1.1)
	_lowpass_hz = move_toward(_lowpass_hz, _lowpass_target, rate * delta)
	_lowpass.cutoff_hz = _lowpass_hz
	if _lowpass_target >= LOWPASS_NORMAL_HZ - 1.0 and _lowpass_hz >= LOWPASS_NORMAL_HZ - 1.0:
		_set_lowpass(LOWPASS_NORMAL_HZ, false, true)


func _tick_death(delta: float) -> void:
	_dying_time += delta
	if _dying_time >= DEATH_VIEW_SECONDS and audio != null:
		audio.heart_interval = 0.0
	var fade: float = clampf((_dying_time - DEATH_VIEW_SECONDS) / maxf(config.death_fade_seconds, 0.1), 0.0, 1.0)
	if hud != null:
		hud.set_fade(fade)
	if fade >= 1.0 and not _end_shown:
		_end_shown = true
		var is_new: bool = save_best()
		if hud != null:
			hud.set_fear(0.0, 0.0)
			hud.show_range_end(range_stats(), is_new)
		if audio != null:
			audio.loop(&"drone_loop", -80.0, 3.0)
		var app_ref: Node = _app_node()
		var is_testing: bool = bool(app_ref.get("testing")) if app_ref != null else false
		if not is_testing:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func spawn_friend(role: SurvivorAI.Role, display_name: String, at: Vector3, rounds: int = -1) -> SurvivorAI:
	if yard == null or arena == null or state == null:
		return null
	if _catalog == null:
		_catalog = CharacterCatalog.load_default()
	var friend_id: int = _next_friend_id
	_next_friend_id += 1
	var friend_ages: Array[int] = [CharacterAge.DEFAULT_AGE]
	var look: CharacterAppearance = CharacterGenerator.random_appearance(1811 + friend_id * 307, _catalog, friend_ages)
	look.display_name = display_name
	var friend: PlayerController = PlayerController.new()
	friend.name = "FightFriend_%d" % friend_id
	friend.participant_id = friend_id
	friend.has_view = false
	friend.world_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	friend.appearance = look
	world_node().add_child(friend)
	var ground_y: float = arena.ground_height(at.x, at.z, at.y)
	var start: Vector3 = Vector3(at.x, ground_y + 0.02, at.z)
	var face_to: Vector3 = player.global_position if player != null else start + Vector3.BACK
	friend.place_at(start, face_to - start)
	state.add_survivor(friend_id, display_name, false)
	if role == SurvivorAI.Role.PISTOL:
		var count: int = config.friend_rounds if rounds < 0 else rounds
		state.give_gun(friend_id, count, 0)

	var ai: SurvivorAI = SurvivorAI.new()
	ai.name = "AI_%d" % friend_id
	friend.add_child(ai)
	ai.setup(self, friend, friend_id, role, display_name)
	NightYard.mark_yard(friend)
	if ai.torch_light != null:
		ai.torch_light.light_cull_mask |= NightYard.LAYER_YARD | NightYard.LAYER_YARD_WORLD
	ai.spoke.connect(func(speaker_ai: SurvivorAI, line: String) -> void: say(speaker_ai.display_name, line))
	ai.active = true
	friends.append(ai)
	_ai_by_id[friend_id] = ai
	return ai


func clear_friends() -> void:
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai):
			if state != null:
				state.survivors.erase(ai.survivor_id)
				state.ammo.erase(ai.survivor_id)
			if ai.controller != null and is_instance_valid(ai.controller):
				ai.controller.queue_free()
			else:
				ai.queue_free()
	friends.clear()
	_ai_by_id.clear()


func _physics_process(delta: float) -> void:
	if not running:
		return
	_tick_lowpass(delta)
	if state != null:
		state.step(delta)
	if _ring_due > 0:
		_tick_wait_nav()
		return
	if is_player_dead():
		_tick_death(delta)
		return
	elapsed += delta
	if streak_left > 0.0:
		streak_left = maxf(streak_left - delta, 0.0)
		if streak_left <= 0.0:
			streak = 0
	if crowd_benchmark:
		_tick_crowd(delta)
	elif wave_mode:
		_tick_waves(delta)
	else:
		_tick_stream(delta)
	_tick_grabs()
	_tick_fear(delta)
	_tick_behind_alert(delta)
	_refresh_hud()


func _tick_wait_nav() -> void:
	_ring_due -= 1
	var here: Vector3 = stand_point()
	if _ring_due > 0:
		if NavigationServer3D.map_get_iteration_id(yard.arena.get_world_3d().navigation_map) == 0:
			return
		if yard.arena.on_navigation(here).distance_to(here) > MAP_READY_WITHIN:
			return
	_ring_due = 0
	if _use_first_ring:
		for offset: Vector3 in NightRange.FIRST_RING:
			_spawn_hunting(here + offset, here, &"common")
	elif wave_mode:
		_cue_pending = true
		_cue_left = 0.05


func _prepare_wave(index: int) -> void:
	wave_index = index
	var beat: Dictionary = config.wave_beat(index)
	wave_remaining = int(beat["count"])
	wave_resting = false
	_wave_side = WAVE_SIDES[index % WAVE_SIDES.size()]
	_cue_pending = true
	_cue_left = config.wave_cue_lead_seconds
	_send_left = 0.1
	if hud != null:
		hud.show_wave_banner(index + 1)
	if audio != null and player != null:
		var cue_pos: Vector3 = player.global_position + _wave_side * 14.0 + Vector3.UP * 1.4
		audio.play_at(WAVE_CUES[index % WAVE_CUES.size()], cue_pos, -1.5, _rng.randf_range(0.92, 1.05), 14.0)


func _tick_waves(delta: float) -> void:
	var alive: Array[ZombieActor] = active_zombies()
	if wave_resting:
		_rest_left -= delta
		if _rest_left <= 0.0:
			_prepare_wave(wave_index + 1)
		return
	if _cue_pending:
		_cue_left -= delta
		if _cue_left <= 0.0:
			_cue_pending = false
		return
	var beat: Dictionary = config.wave_beat(wave_index)
	if wave_remaining > 0 and alive.size() < int(beat["max_up"]):
		_send_left -= delta
		if _send_left <= 0.0:
			_send_left = maxf(float(beat["spawn_gap"]), 0.15)
			var kind: StringName = _pick_wave_kind(beat)
			var from: Vector3 = yard.pick_entry_side(player.active_camera(), player.global_position, _wave_side)
			if from != Vector3.INF:
				var seen: bool = yard.entry_seen(player.active_camera(), yard.arena.on_navigation(from))
				if _spawn_hunting(from, player.global_position, kind) != null:
					wave_remaining -= 1
					if seen:
						seen_starts += 1
	elif wave_remaining == 0 and alive.is_empty():
		wave_resting = true
		_rest_left = float(beat["rest_after"])


func _tick_stream(delta: float) -> void:
	var alive: Array[ZombieActor] = active_zombies()
	_send_left -= delta
	if _send_left > 0.0 or alive.size() >= up_at_once:
		return
	_send_left = NightRange.SEND_GAP
	var from: Vector3 = yard.pick_entry(player.active_camera(), player.global_position)
	if from == Vector3.INF:
		return
	var seen: bool = yard.entry_seen(player.active_camera(), yard.arena.on_navigation(from))
	var kind: StringName = &"runner" if _rng.randf() < NightRange.RUNNER_SHARE else &"common"
	if _spawn_hunting(from, player.global_position, kind) != null and seen:
		seen_starts += 1


func _tick_crowd(delta: float) -> void:
	var alive: Array[ZombieActor] = active_zombies()
	_send_left -= delta
	if _send_left > 0.0 or alive.size() >= crowd_target:
		return
	_send_left = send_gap
	var from: Vector3 = yard.pick_entry(player.active_camera(), player.global_position)
	if from == Vector3.INF:
		return
	var kind: StringName = &"runner" if _rng.randf() < 0.25 else &"common"
	_spawn_hunting(from, player.global_position, kind)


func _pick_wave_kind(beat: Dictionary) -> StringName:
	var roll: float = _rng.randf()
	var tough_share: float = float(beat.get("tough_share", 0.0))
	var runner_share: float = float(beat.get("runner_share", 0.0))
	if roll < tough_share:
		return &"tough"
	if roll < tough_share + runner_share:
		return &"runner"
	return &"common"


func _spawn_hunting(from: Vector3, toward: Vector3, kind: StringName) -> ZombieActor:
	var actor: ZombieActor = yard.send_body(from, toward, kind == &"runner",
			player.active_camera() if player != null else null, kind, false)
	if actor == null:
		return null
	actor.allow_lunge = grab_enabled and not crowd_benchmark
	actor.stop_distance = 0.0 if actor.allow_lunge else NightRange.STAND_OFF
	actor.hunt(player, player_id)
	sent += 1
	return actor


## Test / helper spawn at an exact yard position (used by `--threat-test` and `--grab-test`).
func spawn_at(pos: Vector3, kind: StringName = &"common") -> ZombieActor:
	if yard == null or not yard.is_dark():
		return null
	var actor: ZombieActor = _spawn_hunting(pos, player.global_position if player != null else pos, kind)
	if actor != null:
		actor.place(pos, (player.global_position - pos) if player != null else Vector3.BACK)
	return actor


func _tick_grabs() -> void:
	if not grab_enabled or state == null or player == null:
		return
	for actor: ZombieActor in active_zombies():
		if actor.mode == ZombieActor.Mode.LUNGE and actor.target_id > 0 and actor.in_grab_reach():
			state.grab(actor.zombie_id, actor.target_id)


func _tick_behind_alert(delta: float) -> void:
	if player == null or audio == null or is_player_grabbed():
		return
	_behind_left = maxf(_behind_left - delta, 0.0)
	if _behind_left > 0.0:
		return
	var eye: Camera3D = player.active_camera()
	var fwd: Vector3 = Vector3(-eye.global_basis.z.x, 0.0, -eye.global_basis.z.z).normalized()
	var nearest: ZombieActor = null
	var nearest_dist: float = config.behind_alert_distance
	for actor: ZombieActor in active_zombies():
		var to_z: Vector3 = Vector3(actor.global_position.x - player.global_position.x, 0.0, actor.global_position.z - player.global_position.z)
		var dist: float = to_z.length()
		if dist > 0.1 and dist <= nearest_dist and (to_z / dist).dot(fwd) < 0.25:
			nearest_dist = dist
			nearest = actor
	if nearest != null:
		_behind_left = config.behind_alert_cooldown
		behind_alerts += 1
		var pos: Vector3 = nearest.global_position + Vector3.UP * 1.1
		audio.play_at(BEHIND_STEPS[_rng.randi_range(0, BEHIND_STEPS.size() - 1)], nearest.global_position, config.behind_step_db, _rng.randf_range(0.92, 1.08), 5.0)
		audio.play_at(ZombieActor.VOICE_SNARL[_rng.randi_range(0, ZombieActor.VOICE_SNARL.size() - 1)], pos, config.behind_snarl_db, _rng.randf_range(0.9, 1.1), 5.5)


func _refresh_hud() -> void:
	if hud == null or is_player_dead():
		return
	var alpha_step: int = int(round(clampf(streak_left, 0.0, 1.0) * 20.0)) if streak >= 2 else 0
	var key: String = "%d|%d|%d|%d|%d|%d|%d" % [wave_index, kills, streak, alpha_step, best_kills, int(grab_enabled), int(wave_mode)]
	if key == _last_hud_key:
		return
	_last_hud_key = key
	hud.update_stats(wave_index + 1, kills, streak, streak_left, best_kills, grab_enabled, wave_mode)


func range_stats() -> Dictionary:
	return {
		"kills": kills,
		"head_kills": head_kills,
		"best_streak": best_streak,
		"wave": wave_index + 1,
		"time": elapsed,
		"best_kills": best_kills,
	}


func load_best() -> void:
	if not FileAccess.file_exists(best_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(best_path))
	if parsed is Dictionary:
		var d: Dictionary = parsed
		best_kills = int(d.get("kills", 0))
		best_wave = int(d.get("wave", 0))
		best_streak_saved = int(d.get("best_streak", 0))


func save_best() -> bool:
	var is_new: bool = kills > 0 and (kills > best_kills or (kills == best_kills and wave_index + 1 > best_wave))
	if not is_new:
		return false
	best_kills = maxi(best_kills, kills)
	best_wave = maxi(best_wave, wave_index + 1)
	best_streak_saved = maxi(best_streak_saved, best_streak)
	if not GameSettings.save_enabled and best_path == BEST_PATH:
		return true
	var file: FileAccess = FileAccess.open(best_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"kills": best_kills, "wave": best_wave, "best_streak": best_streak_saved}, "\t"))
		file.close()
	return true


# --------------------------------------------------------------------------------------------
# `SurvivorAI` host interface (used in Stage F3+)
# --------------------------------------------------------------------------------------------

func zombie_by_id(zombie_id: int) -> ZombieActor:
	if yard == null:
		return null
	for actor: ZombieActor in yard.horde:
		if actor.zombie_id == zombie_id:
			return actor
	for actor: ZombieActor in yard.figures:
		if actor.zombie_id == zombie_id:
			return actor
	return null


func active_zombies() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	if yard == null:
		return out
	for actor: ZombieActor in yard.horde:
		if actor.visible and actor.is_active():
			out.append(actor)
	return out


func in_room(_pos: Vector3) -> bool:
	return false


func world_node() -> Node:
	return yard.get_parent() if yard != null else get_parent()


func navigation_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if yard == null or yard.arena == null:
		return PackedVector3Array([to])
	return NavigationServer3D.map_get_path(yard.arena.get_world_3d().navigation_map, from, to, true)


func fire_shot(shooter_id: int, origin: Vector3, direction: Vector3, _spread_deg: float) -> Dictionary:
	if audio != null and shooter_id != player_id:
		audio.play_at(&"shot_var_1", origin, 1.0, _rng.randf_range(0.94, 1.04), 14.0)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + direction.normalized() * config.range_m)
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | FinaleArena.PHYSICS_HITBOX
	query.collide_with_areas = true
	var space: PhysicsDirectSpaceState3D = yard.get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit["collider"]
	if collider is Area3D and (collider as Area3D).has_meta(&"actor"):
		var actor: ZombieActor = (collider as Area3D).get_meta(&"actor") as ZombieActor
		var part: StringName = (collider as Area3D).get_meta(&"part")
		var bone_name: String = String((collider as Area3D).get_meta(&"bone", ""))
		var killed: bool = yard.hit_figure(actor, part, hit["position"], hit["normal"], direction.normalized(), 1.0, bone_name)
		return {"actor": actor, "part": part, "killed": killed}
	return {"world": hit["position"]}


func hatchet_blow(_survivor_id: int, actor: ZombieActor, from: Vector3) -> void:
	if actor == null or not actor.is_active():
		return
	var point: Vector3 = actor.chest_point()
	var direction: Vector3 = (point - (from + Vector3.UP * 1.3)).normalized()
	yard.hit_figure(actor, FinaleState.PART_HATCHET, point - direction * 0.12, -direction, direction)


func shove(actor: ZombieActor, _from: Vector3) -> void:
	if state == null or actor == null or state.holding(actor.zombie_id) == 0:
		return
	state.release(actor.zombie_id)
	if audio != null:
		audio.play_at(&"body_fall", actor.global_position, -10.0, 1.3, 3.0)


func say(speaker: String, text: String) -> void:
	if not text.is_empty():
		spoke.emit(speaker, text)
