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
const WAVE_CUES: Array[StringName] = [&"z_growl_long", &"z_moan_long"]
const BEHIND_STEPS: Array[StringName] = [&"step_snow_1", &"step_snow_2", &"step_snow_3"]
const WAVE_SIDES: Array[Vector3] = [Vector3(-1.0, 0.0, 0.35), Vector3(1.0, 0.0, 0.35), Vector3(0.0, 0.0, 1.0)]

var running: bool = false
var grab_enabled: bool = true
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
	load_best()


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


func _connect_state() -> void:
	state.zombie_hit.connect(_on_zombie_hit)
	state.zombie_died.connect(_on_zombie_died)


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


func _physics_process(delta: float) -> void:
	if not running:
		return
	if state != null:
		state.step(delta)
	if _ring_due > 0:
		_tick_wait_nav()
		return
	if is_player_dead():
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
		if actor.mode == ZombieActor.Mode.LUNGE and actor.target_id == player_id and actor.in_grab_reach():
			state.grab(actor.zombie_id, player_id)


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
	if hud == null:
		return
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
	var is_new: bool = kills > best_kills or (kills == best_kills and wave_index + 1 > best_wave)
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
