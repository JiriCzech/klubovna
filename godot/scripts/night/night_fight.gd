class_name NightFight
extends Node
## Owner of outdoor zombie combat (`plan_finale_arkada`, F2–F5): wraps `FinaleState` as the single
## authority for zombie health, grabs, bites, and survival, drives hunting waves for "Střelnice" and
## the escalated evening fight outside (`start_evening()`): policeman rising, ammo pickups, friend
## magazine throws, directional side calls, patrol car last stand, risen friends, end card and tune.

signal spoke(speaker: String, text: String)
## Multiplayer hooks (multiplayer_contract.md). On the host: what the others must show; on a mirror: a wish. `except`:
## a participant who already knows it, 0 = nobody.
signal net_out(what: StringName, args: Array, except: int)
## On a mirror: the host's fight has begun and this one has not yet; what came is kept until `start_evening()`.
signal start_asked

enum EveningStage { NONE, YARD, TO_POLICE, KILL_POLICE, TO_CAR, OPEN_HOOD, FIX_HOOD, BOARD_CAR, ESCAPING, ESCAPED, LAST_STAND }

const BEST_PATH: String = "user://range_best.json"
const END_TUNE: AudioStream = preload("res://assets/music/end_tune.ogg")
const END_TUNE_DB: float = -12.0
const END_TUNE_FADE_IN_SEC: float = 4.0
const END_TUNE_FADE_OUT_SEC: float = 0.6
const DEFAULT_BODIES: int = 34
const DEFAULT_UP_AT_ONCE: int = 14
const RING_WAIT_STEPS: int = 180
const MAP_READY_WITHIN: float = 1.5
const PLAYER_HOLD_DISTANCE: float = 0.86
const STRUGGLE_BASE_GAIN: float = 0.165
const STRUGGLE_BITE_PENALTY: float = 0.025
const STRUGGLE_MIN_GAIN: float = 0.075
const STRUGGLE_DECAY_RATE: float = 0.22
const BREAK_FREE_PUSH_RADIUS: float = 2.0
const SHOVE_COOLDOWN: float = 1.05
const SHOVE_RANGE: float = 2.05
const SHOVE_MIN_DOT: float = 0.35
const DEATH_VIEW_SECONDS: float = 2.2
const DEATH_CAMERA_FAR: float = 90.0
const LOWPASS_NORMAL_HZ: float = 20500.0
const LOWPASS_GRAB_HZ: float = 850.0
const CUT_OFF_Z: float = 23.5
const CAR_TRY_DISTANCE: float = 3.4
const POLICEMAN_RISE_DISTANCE: float = 5.2
const POLICEMAN_CALL_GAP: float = 5.5
const HOOD_REPAIR_SEC: float = 5.5
const HOOD_DECAY_RATE: float = 0.30
const HOOD_WORK_DISTANCE: float = 3.2
## The patrol car offers its next step to whoever stands this near the right place (m on the ground), and tells whoever
## is only somewhere at the car where that place is.
const CAR_DOOR_REACH: float = 2.4
const CAR_HOOD_REACH: float = 2.6
const CAR_NEAR: float = 4.2
const CAR_DOOR_MARK_HEIGHT: float = 1.45
const CAR_HOOD_MARK_HEIGHT: float = 0.75
const HOOD_CRANK_GAP: float = 1.35
const ESCAPE_DURATION: float = 8.2
const ESCAPE_FADE_START: float = 5.6
const ESCAPE_FADE_SEC: float = 2.3
## The engine and the siren die away under the end of the drive.
const ESCAPE_SOUND_FADE_AT: float = 6.7
const ESCAPE_SOUND_FADE_SEC: float = 1.5
const ESCAPE_ACCEL: float = 5.4
const ESCAPE_MAX_SPEED: float = 19.0
const AMMO_PICKUP_ROUNDS: int = 30
const FRIEND_MAG_ROUNDS: int = 12
const MAX_FRIEND_THROWS: int = 3
const SIDE_CALL_COOLDOWN: float = 7.5
const FRIEND_ROLES: Array[SurvivorAI.Role] = [SurvivorAI.Role.PISTOL, SurvivorAI.Role.HATCHET, SurvivorAI.Role.TORCH]
const WAVE_CUES: Array[StringName] = [&"z_growl_long", &"z_moan_long"]
const BEHIND_STEPS: Array[StringName] = [&"step_snow_1", &"step_snow_2", &"step_snow_3"]
const WAVE_SIDES: Array[Vector3] = [Vector3(-1.0, 0.0, 0.35), Vector3(1.0, 0.0, 0.35), Vector3(0.0, 0.0, 1.0)]

## Several real players: each more brings this much more of the dead (within `FinaleConfig.max_zombies`).
const CROWD_PER_PLAYER: float = 0.35
## The dead look for a nearer player this often (s), and go for one who is this much nearer (share and metres); somebody
## who is already held counts this much farther (m).
const RETARGET_GAP: float = 0.3
const RETARGET_SHARE: float = 0.6
const RETARGET_GAIN: float = 2.0
const HELD_COUNTS_FARTHER: float = 4.0
## The car leaves when every living player stands this near to it (m).
const BOARD_DISTANCE: float = 5.0
const HOOD_SEND_GAP: float = 0.25
## The host tells how far the drive is this often (s).
const DRIVE_SEND_GAP: float = 0.4
## Of a joined player's shove: how much farther than on their own screen the dead may stand here (m).
const SHOVE_LAG_ROOM: float = 1.6
## From the dead player's own view into a teammate's (s, out and in again).
const SPECTATE_CUT_SEC: float = 0.5

## True on a joined player's computer: it shows what the host says and decides nothing.
var mirror: bool = false:
	set(value):
		mirror = value
		if gun != null:
			gun.mirror = value
## Several real players: no hit-stop, no friends' names, the world runs on when the local player is dead.
var networked: bool = false:
	set(value):
		networked = value
		_apply_networked()
var running: bool = false
var evening_mode: bool = false
var evening_stage: EveningStage = EveningStage.NONE
var evening_sabotage: bool = false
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
var director: FinaleDirector = null
var yard: NightYard = null
var arena: FinaleArena = null
var police: NightPolice = null
var room: ClubhouseRoom = null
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
## All kills of the party; in a network game `kills` are only the local player's own.
var team_kills: int = 0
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
var policeman_zombie: ZombieActor = null
var risen_friends: int = 0
var side_calls: int = 0
var friend_throws: int = 0
var break_frees: int = 0
var melee_shoves: int = 0
var starter_tried: bool = false
var hood_open: bool = false
var hood_progress: float = 0.0
var hood_working: bool = false
## Who works under the hood in a network game (0 = nobody).
var hood_worker: int = 0
var engine_running: bool = false
var escape_kills: int = 0
var cut_off_triggered: bool = false
var ammo_taken: Dictionary[String, bool] = {}

var _send_left: float = 0.0
var _rest_left: float = 0.0
var _cue_left: float = 0.0
var _cue_pending: bool = false
var _wave_side: Vector3 = Vector3.BACK
var _ring_due: int = 0
var _use_first_ring: bool = false
var _behind_left: float = 0.0
var _side_call_left: float = 0.0
var _policeman_risen: bool = false
var _policeman_call_left: float = 0.0
var _hood_hold_input: bool = false
var _hood_crank_left: float = 0.0
var _evening_objective: String = ""
var _escape_time: float = 0.0
var _escape_speed: float = 0.0
var _escape_pos: Vector3 = Vector3.ZERO
var _escape_yaw: float = 0.0
var _escape_shake: float = 0.0
var _escape_camera: Camera3D = null
var _escape_zombies: Array[ZombieActor] = []
var _throw_cooldown: float = 0.0
var _last_part_by_zombie: Dictionary[int, StringName] = {}
var _fear: float = 0.0
var _last_fear_sent: float = -1.0
var _struggle_meter: float = 0.0
var _shove_cooldown: float = 0.0
var _wounds_shown: float = 0.0
var _last_hud_key: String = ""
var _dying: bool = false
var _dying_time: float = 0.0
var _end_shown: bool = false
var _lowpass: AudioEffectLowPassFilter = null
var _lowpass_hz: float = LOWPASS_NORMAL_HZ
var _lowpass_target: float = LOWPASS_NORMAL_HZ
var _lowpass_active: bool = false
var _ring_player: AudioStreamPlayer = null
var _end_tune: AudioStreamPlayer = null
var _end_tune_tween: Tween = null
var _ai_by_id: Dictionary[int, SurvivorAI] = {}
var _adopted_friends: Dictionary[int, bool] = {}
var _risen_actors: Array[ZombieActor] = []
var _ammo_nodes: Dictionary[String, Dictionary] = {}
var _car_mark: PlaceMark = null         # shows where to stand at the patrol car (`car_task`)
var _flying_mags: Array[Dictionary] = []
var _next_friend_id: int = 2
var _next_extra_zombie_id: int = 900
var _catalog: CharacterCatalog = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Network game: every real player by participant id, the local one too.
var _players: Dictionary[int, PlayerController] = {}
var _early: Array[Array] = []
## Whose shove or tearing loose is being counted just now (0 = nobody's).
var _deed_by: int = 0
var _breaking: int = 0
var _break_wait: float = 0.0
## When a body of the horde fell (ms), by instance id.
var _down_at: Dictionary[int, int] = {}
var _retarget_left: float = 0.0
var _hood_holders: Dictionary[int, bool] = {}
var _hood_send_left: float = 0.0
var _hood_sent_worker: int = 0
var _hood_sent_progress: float = 0.0
var _hood_locked: bool = false
var _hood_shown: bool = false
## The last hint for the local player only ("Počkej na ostatní").
var last_hint: String = ""
## Players on the ground: participant id -> [how far fallen 0..1, which way].
var _fallen: Dictionary[int, Array] = {}
var _braced: Dictionary[int, bool] = {}
var _spectated: int = 0
var _spectate_camera: Camera3D = null
var _view_fade: float = 0.0
var _party_over: float = 0.0
var _drive_sounds_faded: bool = false
var _drive_send_left: float = 0.0
var _drive_behind: float = 0.0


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
	if gun != null and not gun.penetrated_hit.is_connected(_on_penetrated_hit):
		gun.penetrated_hit.connect(_on_penetrated_hit)
		gun.mirror = mirror
	if yard != null and not yard.body_hit.is_connected(_on_body_hit):
		yard.body_hit.connect(_on_body_hit)
	_apply_networked()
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
	stop_end_tune(true)
	var idx: int = _lowpass_index()
	if idx >= 0:
		AudioServer.remove_bus_effect(0, idx)
	_lowpass = null
	if _ring_player != null and is_instance_valid(_ring_player):
		_ring_player.stop()
		_ring_player.stream = null


func _reset_common_state(p_grab_enabled: bool) -> void:
	config = FinaleConfig.load_default()
	arena = yard.arena if yard != null else null
	grab_enabled = p_grab_enabled
	running = true
	state = FinaleState.new(config)
	state.mirror = mirror
	if networked:
		for id: int in _players:
			state.add_survivor(id, _name_of(id), true)
	else:
		state.add_survivor(player_id, "Hráč", true)
	state.give_gun(player_id, config.magazine_size, 999)
	yard.set_state(state)
	_connect_state()
	sent = 0
	seen_starts = 0
	kills = 0
	team_kills = 0
	head_kills = 0
	streak = 0
	best_streak = 0
	streak_left = 0.0
	wave_index = 0
	wave_remaining = 0
	wave_resting = false
	elapsed = 0.0
	behind_alerts = 0
	risen_friends = 0
	side_calls = 0
	friend_throws = 0
	break_frees = 0
	melee_shoves = 0
	starter_tried = false
	hood_open = false
	hood_progress = 0.0
	hood_working = false
	engine_running = false
	escape_kills = 0
	cut_off_triggered = false
	policeman_zombie = null
	_policeman_risen = false
	_policeman_call_left = 0.0
	_hood_hold_input = false
	_hood_crank_left = 0.0
	_evening_objective = ""
	_escape_time = 0.0
	_escape_speed = 0.0
	_escape_shake = 0.0
	ammo_taken.clear()
	_behind_left = 0.0
	_side_call_left = 0.0
	_throw_cooldown = 0.0
	_last_part_by_zombie.clear()
	_cue_pending = false
	_cue_left = 0.0
	_fear = 0.0
	_last_fear_sent = -1.0
	_struggle_meter = 0.0
	_shove_cooldown = 0.0
	_wounds_shown = 0.0
	_last_hud_key = ""
	if gun != null:
		gun.streak_level = 0
	if hud != null:
		hud.set_struggle(false, 0.0, 0.0)
		hud.set_wounds(0.0)
	_dying = false
	_dying_time = 0.0
	_end_shown = false
	_reset_team_state()
	_set_lowpass(LOWPASS_NORMAL_HZ, false, true)
	stop_end_tune(true)
	if audio != null:
		audio.heart_interval = 0.0
	clear_friends()
	_clear_evening_extras()
	if gun != null:
		gun.set_locked(false)
		gun.set_rig_visible(true)


## Starts the shooting range on the lane outside the gate (`grab_enabled` off keeps the gun-tuning mode).
func start_range(p_grab_enabled: bool = true, p_wave_mode: bool = true, p_crowd_target: int = 0,
		p_use_first_ring: bool = false) -> bool:
	if running or yard == null or not yard.is_dark():
		return false
	evening_mode = false
	evening_stage = EveningStage.NONE
	director = null
	police = null
	room = null
	wave_mode = p_wave_mode and p_crowd_target <= 0
	crowd_benchmark = p_crowd_target > 0
	crowd_target = p_crowd_target
	_use_first_ring = p_use_first_ring
	_reset_common_state(p_grab_enabled)

	var wanted_bodies: int = (crowd_target + 2) if crowd_benchmark else maxi(bodies, DEFAULT_BODIES)
	yard.prepare_horde(wanted_bodies)
	_ring_due = RING_WAIT_STEPS
	_send_left = 0.25
	if wave_mode:
		_prepare_wave(0)
	if hud != null:
		hud.hide_end_card()
		hud.set_evening_objective("")
		hud.set_active(true)
		_refresh_hud()
	return true


## Starts the escalated evening fight once the front door unlocks (`plan_finale_arkada`, F4).
func start_evening(friend_controllers: Array[PlayerController], p_police: NightPolice, p_room: ClubhouseRoom) -> bool:
	if evening_sabotage:
		return false
	if running or yard == null or not yard.is_dark():
		return false
	evening_mode = true
	evening_stage = EveningStage.YARD
	wave_mode = false
	crowd_benchmark = false
	crowd_target = 0
	_use_first_ring = false
	police = p_police
	room = p_room
	_reset_common_state(true)
	director = null if mirror else FinaleDirector.new(config)
	_update_crowd_factor()
	if networked and not mirror:
		net_out.emit(&"start", [], 0)
	_ring_due = 0
	yard.prepare_horde(config.max_zombies)
	yard.set_gate_open(1.0)
	# Hide any still-standing cutscene horde zombies that wandered into the fog so the approach starts eerily quiet.
	for actor: ZombieActor in yard.living_horde():
		if mirror:
			break                    # the host's packets say who is in sight
		actor.visible = false
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	# Register any still-living yard figures with the combat state so they can be shot and fight cleanly.
	for fig: ZombieActor in yard.living_figures():
		fig.allow_lunge = true
		fig.stop_distance = 0.0
		_hunt(fig)
	if networked:
		for id: int in _players:
			if id != player_id:
				NightYard.mark_yard(_players[id])
	# Adopt the evening's friends as armed AI companions.
	for idx: int in range(friend_controllers.size()):
		var ctrl: PlayerController = friend_controllers[idx]
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		var role: SurvivorAI.Role = FRIEND_ROLES[idx % FRIEND_ROLES.size()]
		var f_name: String = ctrl.appearance.display_name if ctrl.appearance != null else ("Kamarád %d" % (idx + 1))
		_attach_friend_ai(ctrl, f_name, role, -1, true)
	# Place spare magazine pickups and the patrol car interact zones.
	_build_evening_pickups()
	_set_evening_objective("Vyjdi ven")
	if hud != null:
		hud.hide_end_card()
		hud.set_active(true)
		_refresh_hud()
	if mirror:
		var waiting: Array[Array] = _early
		_early = []
		for message: Array in waiting:
			_show_from_host(message[0], message[1])
	return true


func current_objective() -> String:
	if not running or not evening_mode or is_escaping() or is_player_dead():
		return ""
	return _evening_objective


func is_escaping() -> bool:
	return evening_stage == EveningStage.ESCAPING or evening_stage == EveningStage.ESCAPED


## The local player has the hands under the hood (they do not walk or shoot meanwhile).
func is_hood_working() -> bool:
	return hood_working and (not networked or hood_worker == player_id)


func can_try_car() -> bool:
	return running and evening_mode and not starter_tried and evening_stage == EveningStage.TO_CAR


func can_open_hood() -> bool:
	return running and evening_mode and not hood_open and evening_stage == EveningStage.OPEN_HOOD


func can_fix_hood() -> bool:
	return running and evening_mode and hood_open and not engine_running and evening_stage == EveningStage.FIX_HOOD


func can_board_car() -> bool:
	return running and evening_mode and engine_running and evening_stage == EveningStage.BOARD_CAR


func set_hood_hold(held: bool) -> void:
	if mirror and held != _hood_hold_input:
		net_out.emit(&"hood_hold", [held], 0)
	_hood_hold_input = held


func _set_evening_objective(text: String) -> void:
	_evening_objective = text
	if hud != null:
		hud.set_evening_objective(text)
	if networked and not mirror and not is_escaping():
		net_out.emit(&"stage", [int(evening_stage), text], 0)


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


func is_evening_death_finished() -> bool:
	return evening_mode and _dying and _end_shown


func fear_level() -> float:
	return _fear


func _connect_state() -> void:
	state.zombie_hit.connect(_on_zombie_hit)
	state.zombie_died.connect(_on_zombie_died)
	state.survivor_grabbed.connect(_on_grabbed)
	state.survivor_bitten.connect(_on_bitten)
	state.survivor_freed.connect(_on_freed)
	state.survivor_died.connect(_on_died)
	state.survivor_rose.connect(_on_rose)


func _on_zombie_hit(zombie_id: int, part: StringName, _damage: int, _killed: bool) -> void:
	_last_part_by_zombie[zombie_id] = part


func _on_zombie_died(zombie_id: int) -> void:
	if mirror:
		_last_part_by_zombie.erase(zombie_id)
		return                   # the host's word counts (`dead`)
	team_kills += 1
	if is_escaping():
		if not networked:
			kills += 1
		_last_part_by_zombie.erase(zombie_id)
		return
	var was_head: bool = _last_part_by_zombie.get(zombie_id, &"") == FinaleState.PART_HEAD
	_last_part_by_zombie.erase(zombie_id)
	var by: int = player_id
	if networked:
		var actor: ZombieActor = zombie_by_id(zombie_id)
		if actor != null:
			_down_at[actor.get_instance_id()] = Time.get_ticks_msec()
		net_out.emit(&"dead", [team_kills], 0)
		# A round fired on another computer is counted in `_on_body_hit()`.
		by = _deed_by if _deed_by != 0 else (player_id if gun != null and gun.in_shot else 0)
		if by != 0 and by != player_id:
			net_out.emit(&"kill", [by, was_head], 0)
	if by == player_id:
		_count_kill(was_head)
	if evening_mode and evening_stage == EveningStage.KILL_POLICE and policeman_zombie != null and policeman_zombie.zombie_id == zombie_id:
		_on_policeman_killed()
	_refresh_hud()


## A round fired on another computer killed one of the dead: the kill is that player's.
func _on_body_hit(_actor: ZombieActor, part: StringName, killed: bool, by: int) -> void:
	if running and networked and not mirror and killed and by != 0 and not is_escaping():
		net_out.emit(&"kill", [by, part == FinaleState.PART_HEAD], 0)


## One more for the local player: the count, the streak and the callout.
func _count_kill(was_head: bool) -> void:
	kills += 1
	if was_head:
		head_kills += 1
	streak += 1
	streak_left = config.streak_window_seconds
	best_streak = maxi(best_streak, streak)
	if gun != null:
		gun.streak_level = streak
	if hud != null:
		if was_head:
			if streak >= 5 and streak % 2 == 1:
				hud.show_callout("MASAKR ×%d!" % streak, NightFightHud.STREAK_BRUTAL_COLOR)
			elif streak >= 3:
				hud.show_callout("HLAVA ×%d!" % streak, NightFightHud.STREAK_HOT_COLOR)
			else:
				hud.show_callout("HLAVA!", NightFightHud.STREAK_COLOR)
		elif streak == 3:
			hud.show_callout("SÉRIE ×3!", NightFightHud.STREAK_COLOR)
		elif streak >= 5 and streak % 2 == 1:
			hud.show_callout("MASAKR ×%d!" % streak, NightFightHud.STREAK_BRUTAL_COLOR)


func _on_penetrated_hit(killed_second: bool) -> void:
	if hud != null:
		hud.show_callout("DVOJITÝ PRŮSTŘEL!" if killed_second else "PRŮSTŘEL!", NightFightHud.STREAK_HOT_COLOR)


func _survivor_node(survivor_id: int) -> PlayerController:
	if survivor_id == player_id:
		return player
	if _players.has(survivor_id):
		return _players[survivor_id] if is_instance_valid(_players[survivor_id]) else null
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
	if networked:
		return
	var app_ref: Node = _app_node()
	if app_ref != null and app_ref.has_method("hit_stop"):
		app_ref.call("hit_stop", duration, scale)


func _on_grabbed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = _zombie(zombie_id)
	var node: PlayerController = _survivor_node(survivor_id)
	if actor != null and node != null and not mirror:
		actor.hold(node, PLAYER_HOLD_DISTANCE if survivor_id == player_id or _players.has(survivor_id) else ZombieActor.HOLD_DISTANCE)
	if networked and not mirror:
		net_out.emit(&"grab", [survivor_id, _code_of(actor), state.grab_left(survivor_id),
				float(state.survivors[survivor_id]["grab_total"]), state.bites_of(survivor_id)], 0)
	if survivor_id == player_id:
		_struggle_meter = 0.0
		_break_wait = 0.0
		if evening_mode and evening_stage == EveningStage.FIX_HOOD and (hood_working or hood_progress > 0.01) \
				and (not networked or hood_worker == player_id):
			hood_working = false
			hood_worker = 0
			_hood_locked = false
			_hood_shown = false
			hood_progress = 0.0
			_hood_crank_left = 0.0
			if police != null:
				police.set_hood_working(false)
			if hud != null:
				hud.set_hood_repair(false, 0.0)
				hud.show_callout("PŘERUŠENO!", NightFightHud.STREAK_BRUTAL_COLOR)
		if gun != null and not grab_sabotage:
			gun.set_locked(true)
		if player != null:
			player.set_move(Vector2.ZERO)
		if hud != null:
			hud.set_struggle(true, 0.0, 0.0)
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
	if networked and not mirror and survivor_id == hood_worker:
		hood_worker = 0
		hood_progress = 0.0
	if networked and survivor_id != player_id and hud != null and not is_player_dead():
		hud.show_callout("%s volá o pomoc!" % _name_of(survivor_id), NightFightHud.STREAK_BRUTAL_COLOR)


func _on_bitten(survivor_id: int, zombie_id: int, _bites: int) -> void:
	var actor: ZombieActor = _zombie(zombie_id)
	var node: PlayerController = _survivor_node(survivor_id)
	if actor != null and not mirror:
		actor.bite_now()
	if networked and not mirror:
		net_out.emit(&"bite", [survivor_id, _code_of(actor), _bites, state.grab_left(survivor_id)], 0)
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
			hud.bite_flash(0.95)
			_wounds_shown = maxf(_wounds_shown, clampf(float(state.bites_of(player_id)) * 0.34, 0.30, 0.92))
			hud.set_wounds(_wounds_shown)
		if gun != null and gun.feedback != null:
			gun.feedback.fire(FightFeedback.Tier.BITE)
		if audio != null:
			audio.play(&"cry", -4.0, _rng.randf_range(0.95, 1.08))


func struggle() -> void:
	if not is_player_grabbed():
		return
	state.struggle(player_id)
	var bites: int = state.bites_of(player_id)
	var gain: float = maxf(STRUGGLE_BASE_GAIN - float(bites) * STRUGGLE_BITE_PENALTY, STRUGGLE_MIN_GAIN)
	_struggle_meter = minf(_struggle_meter + gain, 1.0)
	var holder: ZombieActor = _zombie(state.held_by(player_id))
	if mirror:
		net_out.emit(&"struggle", [], 0)
	elif holder != null:
		holder.shove_jolt()
	if gun != null and gun.feedback != null:
		gun.feedback.add_trauma(0.18)
	if audio != null:
		audio.play(StringName("breath_%d" % _rng.randi_range(1, 2)), -4.0, _rng.randf_range(0.95, 1.15))
		audio.play(&"body_fall", -12.0, _rng.randf_range(1.25, 1.45))
	if hud != null:
		hud.set_struggle(true, _struggle_meter, state.grab_progress(player_id))
		hud.pulse_struggle()
	if _struggle_meter >= 1.0:
		_break_free_from_grab()


func _break_free_from_grab() -> void:
	if not is_player_grabbed() or state == null:
		return
	if mirror:
		if _break_wait <= 0.0:
			_break_wait = 0.5        # asked again when no answer comes
			net_out.emit(&"break_free", [], 0)
		return
	_struggle_meter = 0.0
	break_frees += 1
	_deed_by = player_id
	_tear_loose(player_id)
	_deed_by = 0
	_show_break_free()


## The one who is held tears loose: the holder is thrown back, the others near give way.
func _tear_loose(survivor_id: int) -> void:
	var holder_id: int = state.held_by(survivor_id)
	var holder: ZombieActor = zombie_by_id(holder_id)
	var body: PlayerController = _survivor_node(survivor_id)
	_breaking = survivor_id
	state.release(holder_id)
	_breaking = 0
	if body == null:
		return
	if holder != null and holder.is_active():
		var away: Vector3 = Vector3(holder.global_position.x - body.global_position.x, 0.0, holder.global_position.z - body.global_position.z)
		away = away.normalized() if away.length() > 0.01 else -body.global_basis.z
		var hit_pt: Vector3 = holder.chest_point()
		CharacterWounds.spray(world_node(), hit_pt, (away + Vector3.UP * 0.25).normalized(), 18, false)
		if yard != null:
			# Somebody else's deed does not shake the local player's view.
			var own_feedback: FightFeedback = yard.feedback
			if survivor_id != player_id:
				yard.feedback = null
			yard.hit_figure(holder, FinaleState.PART_LIMB, hit_pt, -away, away, 0.8)
			yard.feedback = own_feedback
		if holder.is_active():
			holder.knockback_shove(body.global_position, 1.75, 1.15)
	# Knock back nearby crowding zombies so breaking free creates real breathing room.
	for other: ZombieActor in active_zombies():
		if other == holder or not other.is_active():
			continue
		var d: float = Vector2(other.global_position.x - body.global_position.x, other.global_position.z - body.global_position.z).length()
		if d <= BREAK_FREE_PUSH_RADIUS:
			other.knockback_shove(body.global_position, 1.15, 0.70)


func _show_break_free() -> void:
	if gun != null and gun.feedback != null:
		gun.feedback.add_trauma(0.55)
	_hit_stop(0.06, 0.22)
	if audio != null:
		audio.play(&"body_fall", -1.0, 0.78)
		audio.play(&"hatchet_swing", -2.5, 0.85)
	if hud != null:
		hud.show_callout("VYTRŽENÍ!", Color(0.95, 0.92, 0.62))


## Close-range pistol-whip / emergency shove (`[F]`/`[Q]`): interrupts lunges, frees grabbed friends, and shoves back crowds.
func melee_shove() -> bool:
	if not running or player == null or is_player_dead() or is_player_grabbed() or _shove_cooldown > 0.0:
		return false
	_shove_cooldown = SHOVE_COOLDOWN
	melee_shoves += 1
	if gun != null:
		gun.trigger_shove()
		if gun.feedback != null:
			gun.feedback.add_trauma(0.22)
	if audio != null:
		audio.play(&"hatchet_swing", -2.5, _rng.randf_range(0.80, 0.92))
	var eye: Camera3D = player.active_camera()
	var fwd: Vector3 = Vector3(-eye.global_basis.z.x, 0.0, -eye.global_basis.z.z).normalized()
	var hit: Array[ZombieActor] = _shove_targets(player.global_position, fwd)
	var broke_any_lunge: bool = false
	if mirror:
		var codes: Array = []
		for actor: ZombieActor in hit:
			codes.append(_code_of(actor))
			broke_any_lunge = actor.knockback_shove(player.global_position) or broke_any_lunge
			CharacterWounds.spray(world_node(), actor.chest_point(), (fwd + Vector3.UP * 0.2).normalized(), 12, false)
		net_out.emit(&"shove", [player.global_position, fwd, codes], 0)
	else:
		_deed_by = player_id
		broke_any_lunge = _apply_shove(player_id, hit, player.global_position, fwd)
		_deed_by = 0
	var hit_count: int = hit.size()
	if hit_count > 0:
		if gun != null and gun.feedback != null:
			gun.feedback.add_trauma(0.30)
		_hit_stop(0.035, 0.28)
		if audio != null:
			audio.play(&"hit_flesh_1", -1.0, _rng.randf_range(0.84, 0.96))
			audio.play(&"body_fall", -4.0, _rng.randf_range(0.95, 1.10))
		if broke_any_lunge and hud != null:
			hud.show_callout("ZASTAVEN!", NightFightHud.STREAK_COLOR)
	return true


## Who a shove from `from` towards `fwd` reaches (three at most).
func _shove_targets(from: Vector3, fwd: Vector3) -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	for actor: ZombieActor in active_zombies():
		if out.size() >= 3:
			break
		var to_z: Vector3 = Vector3(actor.global_position.x - from.x, 0.0, actor.global_position.z - from.z)
		var dist: float = to_z.length()
		if dist > SHOVE_RANGE:
			continue
		if dist > 0.25 and (to_z / dist).dot(fwd) < SHOVE_MIN_DOT:
			continue
		out.append(actor)
	return out


## What a shove does to the dead: they let go, stumble back and bleed. True when it broke a lunge.
func _apply_shove(who: int, actors: Array[ZombieActor], from: Vector3, fwd: Vector3) -> bool:
	var broke_any_lunge: bool = false
	var points: PackedVector3Array = PackedVector3Array()
	for actor: ZombieActor in actors:
		var to_z: Vector3 = Vector3(actor.global_position.x - from.x, 0.0, actor.global_position.z - from.z)
		var dist: float = to_z.length()
		if state != null and state.holding(actor.zombie_id) != 0:
			state.release(actor.zombie_id)
		var broke: bool = actor.knockback_shove(from, 1.55, 0.90)
		broke_any_lunge = broke_any_lunge or broke
		var away: Vector3 = (to_z / dist) if dist > 0.05 else fwd
		var hit_pt: Vector3 = actor.chest_point()
		points.append(hit_pt)
		CharacterWounds.spray(world_node(), hit_pt, (away + Vector3.UP * 0.2).normalized(), 12, false)
		if state != null and actor.zombie_id > 0:
			var res: Dictionary = state.hit_zombie(actor.zombie_id, FinaleState.PART_LIMB, 0.6)
			if bool(res.get("killed", false)):
				actor.die(away, false)
	if networked and not points.is_empty():
		net_out.emit(&"shoved", [points], who)
		if who != player_id:
			_play_shoved(points)
	return broke_any_lunge


## Somebody else's shove landed: only the sound (the bodies stagger by themselves).
func _play_shoved(points: PackedVector3Array) -> void:
	if audio != null and not points.is_empty():
		audio.play_at(&"hit_flesh_1", points[0], -1.0, _rng.randf_range(0.84, 0.96), 4.0)


func _on_freed(survivor_id: int, zombie_id: int) -> void:
	var actor: ZombieActor = _zombie(zombie_id)
	if actor != null and actor.is_active() and not mirror:
		actor.let_go(true)
	if networked and not mirror:
		net_out.emit(&"freed", [survivor_id, _code_of(actor), _breaking == survivor_id], 0)
	if survivor_id == player_id:
		_struggle_meter = 0.0
		if hud != null:
			hud.set_struggle(false, 0.0, 0.0)
			hud.bite_flash(0.85)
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
	var actor: ZombieActor = _zombie(zombie_id)
	if actor != null and not mirror:
		actor.feed()
	if networked and not mirror:
		net_out.emit(&"died", [survivor_id, _code_of(actor)], 0)
	if survivor_id == player_id:
		_player_died(actor)
		return
	if _players.has(survivor_id):
		_teammate_died(survivor_id, actor)
		return
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	if ai == null:
		return
	var away: Vector3 = ai.controller.global_position - actor.global_position if actor != null else ai.controller.global_basis.z
	away.y = 0.0
	ai.fall_towards(away.normalized() if away.length() > 0.01 else Vector3.FORWARD)
	if audio != null:
		audio.play_at(&"cry", ai.controller.eye_position(), 0.0, _rng.randf_range(0.8, 0.95), 6.0)
	for other: SurvivorAI in friends:
		if other != ai and is_instance_valid(other) and not other.is_dead():
			other.mourn(ai.display_name)
			break


func _on_rose(survivor_id: int) -> void:
	var ai: SurvivorAI = _ai_by_id.get(survivor_id, null)
	if ai == null or ai.controller == null or not is_instance_valid(ai.controller):
		return
	var body: PlayerController = ai.controller
	var actor: ZombieActor = _spawn_extra_zombie(body.appearance, body.global_position, -body.global_basis.z, &"common", survivor_id * 131)
	if actor == null:
		return
	actor.rise(ai.fall_direction())
	var neck: Vector3 = _bone_world(actor.rig, "Neck", body.global_position + Vector3.UP * 0.3)
	for _bite: int in range(clampi(state.bites_of(survivor_id), 1, 3)):
		var offset: Vector3 = Vector3(_rng.randf_range(-0.05, 0.05), 0.04, _rng.randf_range(-0.05, 0.05))
		CharacterWounds.add(actor.rig, neck + offset, Vector3.UP, CharacterWounds.Kind.BITE, "Neck")
	body.visible = false
	body.process_mode = Node.PROCESS_MODE_DISABLED
	body.collision_layer = 0
	risen_friends += 1
	if player != null:
		actor.hunt(player, player_id)


func _player_died(killer: ZombieActor) -> void:
	_dying = true
	_dying_time = 0.0
	_end_shown = false
	if evening_mode:
		EveningStart.ruined = true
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
		_struggle_meter = maxf(_struggle_meter - STRUGGLE_DECAY_RATE * delta, 0.0)
		_fear = move_toward(_fear, 0.38 + 0.62 * progress, delta * 4.5)
		if audio != null:
			audio.heart_interval = lerpf(0.78, 0.34, progress)
			audio.heart_volume_db = lerpf(-8.0, 0.5, progress)
		var holder: ZombieActor = _zombie(state.held_by(player_id))
		if holder != null and player != null:
			_turn_view_towards(holder.head_point(), 1.0 - exp(-8.5 * delta))
			if GameSettings.screen_shake() > 0.0:
				var wrestle: float = sin(Time.get_ticks_msec() * 0.011) * (0.25 + 0.45 * progress) * GameSettings.screen_shake()
				player.add_look(wrestle * delta * 0.65, cos(Time.get_ticks_msec() * 0.014) * 0.16 * delta * GameSettings.screen_shake())
		if hud != null:
			hud.set_struggle(true, _struggle_meter, progress)
	else:
		_struggle_meter = 0.0
		_fear = move_toward(_fear, 0.0, delta * 0.6)
		if audio != null and not _dying:
			audio.heart_interval = 0.9 if (_fear > 0.08 or _wounds_shown > 0.35) else 0.0
			audio.heart_volume_db = lerpf(-16.0, -8.0, clampf(_fear * 2.0, 0.0, 1.0))
		if hud != null and hud.is_struggle_shown():
			hud.set_struggle(false, 0.0, 0.0)
	var bite_floor: float = clampf(float(state.bites_of(player_id)) * 0.25, 0.0, 0.78) if state != null else 0.0
	if not is_equal_approx(_wounds_shown, bite_floor):
		_wounds_shown = move_toward(_wounds_shown, bite_floor, delta * 0.12)
		if hud != null:
			hud.set_wounds(_wounds_shown)
	if hud != null:
		if not held and _fear <= 0.001 and _last_fear_sent <= 0.001 and _wounds_shown <= 0.001:
			return
		var interval: float = audio.heart_interval if audio != null and audio.heart_interval > 0.0 else 0.82
		var beat: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU / maxf(interval, 0.3))
		_last_fear_sent = _fear
		hud.set_fear(_fear, beat if (held or _wounds_shown > 0.05) else 0.0)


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


const EVENING_DEATH_FADE_SEC: float = 2.4
const EVENING_DEATH_HOLD_BLACK_SEC: float = 0.45


func _tick_death(delta: float) -> void:
	_dying_time += delta
	if _dying_time >= DEATH_VIEW_SECONDS and audio != null:
		audio.heart_interval = 0.0
	var fade_dur: float = EVENING_DEATH_FADE_SEC if evening_mode else maxf(config.death_fade_seconds, 0.1)
	var fade: float = clampf((_dying_time - DEATH_VIEW_SECONDS) / fade_dur, 0.0, 1.0)
	if hud != null:
		hud.set_fade(fade)
	if evening_mode:
		if _dying_time >= DEATH_VIEW_SECONDS + fade_dur + EVENING_DEATH_HOLD_BLACK_SEC and not _end_shown:
			_end_shown = true
			EveningStart.ruined = true
			if hud != null:
				hud.set_fear(0.0, 0.0)
			if audio != null:
				audio.loop(&"drone_loop", -80.0, 0.6)
			var app_ref: Node = _app_node()
			var is_testing: bool = app_ref != null and app_ref.get("testing") == true
			if not is_testing and app_ref != null and app_ref.has_method("go_to"):
				app_ref.call("go_to", App.TITLE_SCENE)
		return
	if fade >= 1.0 and not _end_shown:
		_end_shown = true
		if hud != null:
			hud.set_fear(0.0, 0.0)
			var is_new: bool = save_best()
			hud.show_range_end(range_stats(), is_new)
		if audio != null:
			audio.loop(&"drone_loop", -80.0, 3.0)
		var app_ref: Node = _app_node()
		var is_testing: bool = app_ref != null and app_ref.get("testing") == true
		if not is_testing:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _party_names() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	if networked:
		for id: int in _players:
			names.append(_name_of(id))
		return names
	if player != null and player.appearance != null and not player.appearance.display_name.is_empty():
		names.append(player.appearance.display_name)
	else:
		names.append("Hráč")
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.display_name.is_empty():
			names.append(ai.display_name)
	return names


func _start_end_tune() -> void:
	if END_TUNE == null:
		return
	if _end_tune == null:
		_end_tune = AudioStreamPlayer.new()
		_end_tune.name = "EndTune"
		_end_tune.stream = END_TUNE
		_end_tune.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
		add_child(_end_tune)
	if _end_tune_tween != null:
		_end_tune_tween.kill()
	_end_tune.volume_db = -60.0
	_end_tune.play()
	_end_tune_tween = create_tween()
	_end_tune_tween.tween_property(_end_tune, "volume_db", END_TUNE_DB, END_TUNE_FADE_IN_SEC)


func end_tune_playing() -> bool:
	return _end_tune != null and is_instance_valid(_end_tune) and _end_tune.playing


func stop_end_tune(immediate: bool = false) -> void:
	if _end_tune == null or not is_instance_valid(_end_tune):
		return
	if _end_tune_tween != null:
		_end_tune_tween.kill()
		_end_tune_tween = null
	if immediate or not _end_tune.playing:
		_end_tune.stop()
		return
	_end_tune_tween = create_tween()
	_end_tune_tween.tween_property(_end_tune, "volume_db", -60.0, END_TUNE_FADE_OUT_SEC)
	_end_tune_tween.finished.connect(_end_tune.stop)


func spawn_friend(role: SurvivorAI.Role, display_name: String, at: Vector3, rounds: int = -1) -> SurvivorAI:
	if yard == null or arena == null or state == null:
		return null
	if _catalog == null:
		_catalog = CharacterCatalog.load_default()
	var friend_ages: Array[int] = [CharacterAge.DEFAULT_AGE]
	var look: CharacterAppearance = CharacterGenerator.random_appearance(1811 + _next_friend_id * 307, _catalog, friend_ages)
	look.display_name = display_name
	var friend: PlayerController = PlayerController.new()
	friend.name = "FightFriend_%d" % _next_friend_id
	friend.participant_id = _next_friend_id
	friend.has_view = false
	friend.world_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	friend.appearance = look
	world_node().add_child(friend)
	var ground_y: float = arena.ground_height(at.x, at.z, at.y)
	var start: Vector3 = Vector3(at.x, ground_y + 0.02, at.z)
	var face_to: Vector3 = player.global_position if player != null else start + Vector3.BACK
	friend.place_at(start, face_to - start)
	return _attach_friend_ai(friend, display_name, role, rounds, false)


func _attach_friend_ai(friend: PlayerController, display_name: String, role: SurvivorAI.Role, rounds: int, adopted: bool) -> SurvivorAI:
	var friend_id: int = _next_friend_id
	_next_friend_id += 1
	friend.world_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_PARTY | FinaleArena.PHYSICS_ZOMBIE
	friend.collision_layer = ClubhouseRoom.PHYSICS_PLAYER
	friend.collision_mask = friend.world_mask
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
	_adopted_friends[friend_id] = adopted
	return ai


func clear_friends() -> void:
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai):
			var sid: int = ai.survivor_id
			var adopted: bool = bool(_adopted_friends.get(sid, false))
			if state != null:
				state.survivors.erase(sid)
				state.ammo.erase(sid)
			if not adopted and ai.controller != null and is_instance_valid(ai.controller):
				ai.controller.queue_free()
			else:
				ai.queue_free()
	friends.clear()
	_ai_by_id.clear()
	_adopted_friends.clear()


func _clear_evening_extras() -> void:
	for actor: ZombieActor in _risen_actors:
		if is_instance_valid(actor):
			actor.queue_free()
	_risen_actors.clear()
	for key: String in _ammo_nodes:
		var entry: Dictionary = _ammo_nodes[key]
		for obj_key: String in ["mesh", "zone"]:
			var obj: Node = entry.get(obj_key) as Node
			if obj != null and is_instance_valid(obj):
				obj.queue_free()
	_ammo_nodes.clear()
	for actor: ZombieActor in _escape_zombies:
		if is_instance_valid(actor):
			actor.queue_free()
	_escape_zombies.clear()
	if _escape_camera != null and is_instance_valid(_escape_camera):
		_escape_camera.queue_free()
	_escape_camera = null
	if _car_mark != null and is_instance_valid(_car_mark):
		_car_mark.queue_free()
	_car_mark = null
	for fm: Dictionary in _flying_mags:
		var m: Node3D = fm.get("node") as Node3D
		if m != null and is_instance_valid(m):
			m.queue_free()
	_flying_mags.clear()
	_stop_spectating()


func _physics_process(delta: float) -> void:
	if not running:
		return
	_tick_lowpass(delta)
	_tick_flying_mags(delta)
	if state != null:
		state.step(delta)
	if networked:
		_tick_bodies(delta)
	if _ring_due > 0:
		_tick_wait_nav()
		return
	if is_escaping():
		_tick_escape(delta)
		return
	if is_player_dead():
		if not networked:
			_tick_death(delta)
			return
		# The others fight on: only the view changes here, the world runs while anybody lives.
		_tick_dead_view(delta)
	if networked and state.living_count() == 0:
		return
	elapsed += delta
	_break_wait = maxf(_break_wait - delta, 0.0)
	_shove_cooldown = maxf(_shove_cooldown - delta, 0.0)
	if streak_left > 0.0:
		streak_left = maxf(streak_left - delta, 0.0)
		if streak_left <= 0.0:
			streak = 0
			if gun != null:
				gun.streak_level = 0
	if evening_mode:
		_tick_evening(delta)
		_tick_car_mark(delta)
	elif crowd_benchmark:
		_tick_crowd(delta)
	elif wave_mode:
		_tick_waves(delta)
	else:
		_tick_stream(delta)
	if networked and not mirror:
		_tick_targets(delta)
	_tick_grabs()
	if networked and is_player_dead():
		return
	_tick_fear(delta)
	_tick_behind_alert(delta)
	_refresh_hud()


# --------------------------------------------------------------------------------------------
# Evening fight outside (Stage F4)
# --------------------------------------------------------------------------------------------

func _build_evening_pickups() -> void:
	var zones: Node = world_node().get_node_or_null("Zones") if world_node() != null else null
	var parent: Node = zones if zones != null else world_node()
	var police_pos: Vector3 = police.policeman.global_position + Vector3(0.55, 0.0, 0.45) if (police != null and police.policeman != null) else Vector3(-6.0, 0.0, 15.6)
	var car_pos: Vector3 = police.driver_door_point() + Vector3(0.35, 0.0, -0.55) if police != null else Vector3(-5.8, 0.0, 14.8)
	_spawn_ammo_pickup("policeman", police_pos, parent)
	_spawn_ammo_pickup("car", car_pos, parent)
	_car_mark = PlaceMark.new()
	_car_mark.name = "CarMark"
	world_node().add_child(_car_mark)


## What the patrol car needs now: `at` (where to stand), `reach` (m from there), `mark` (what to touch), `text` (the
## words over the mark) and `run` (what [E] does; missing while it is held down). Empty while the car is not the task.
func car_task() -> Dictionary:
	if police == null or not running or not evening_mode:
		return {}
	if can_try_car():
		return {"at": police.driver_door_point(), "reach": CAR_DOOR_REACH, "mark": police.driver_door_point() + Vector3.UP * CAR_DOOR_MARK_HEIGHT,
				"text": "Zkusit nastartovat", "run": try_start_car, "elsewhere": "Nastartovat jde od dveří řidiče"}
	if can_open_hood():
		return {"at": police.hood_point(), "reach": CAR_HOOD_REACH, "mark": police.hood_interact_point() + Vector3.UP * CAR_HOOD_MARK_HEIGHT,
				"text": "Otevřít kapotu", "run": open_car_hood, "elsewhere": "Kapota je vpředu na autě"}
	if can_fix_hood():
		return {"at": police.hood_point(), "reach": HOOD_WORK_DISTANCE, "mark": police.hood_interact_point() + Vector3.UP * CAR_HOOD_MARK_HEIGHT,
				"text": "Drž a nahazuj motor", "elsewhere": "Motor se nahazuje vpředu u kapoty"}
	if can_board_car():
		return {"at": police.driver_door_point(), "reach": CAR_DOOR_REACH, "mark": police.driver_door_point() + Vector3.UP * CAR_DOOR_MARK_HEIGHT,
				"text": "Nastoupit a odjet", "run": board_and_escape, "elsewhere": "Nastupuje se dveřmi řidiče"}
	return {}


## What a player who stands at `at` can do with the patrol car: {text, run} when they are at the right place, {info}
## when they are at the car but not there, empty away from it. Where they look does not matter.
func car_offer(at: Vector3) -> Dictionary:
	if police == null or not running or not evening_mode or is_escaping():
		return {}
	var task: Dictionary = car_task()
	if not task.is_empty() and _flat_gap(at, task["at"]) <= float(task["reach"]):
		return task          # the hood is held, not pressed: the bar over the prompt says so
	if police.car_node() == null or _flat_gap(at, police.car_node().global_position) > CAR_NEAR:
		return {}
	if not task.is_empty():
		return {"info": task["elsewhere"]}
	if evening_stage == EveningStage.KILL_POLICE:
		return {"info": "Nejdřív zastřel policistu"}
	return {}


func _tick_car_mark(delta: float) -> void:
	if _car_mark == null:
		return
	var task: Dictionary = car_task() if not is_player_dead() else {}
	if task.is_empty():
		_car_mark.put_away(delta)
	else:
		_car_mark.show_at(task["at"], task["mark"], String(task["text"]), player.eye_position() if player != null else Vector3.ZERO, delta)


func _spawn_ammo_pickup(pickup_id: String, approx_pos: Vector3, parent: Node) -> void:
	var gy: float = arena.ground_height(approx_pos.x, approx_pos.z, approx_pos.y) if arena != null else approx_pos.y
	var at: Vector3 = Vector3(approx_pos.x, gy + 0.03, approx_pos.z)
	var mesh: MeshInstance3D = FinalePistol.make_item("Item_GunMag")
	mesh.name = "AmmoPickup_" + pickup_id
	mesh.transform = Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.BACK, PI * 0.5), at)
	world_node().add_child(mesh)
	NightYard.mark_yard(mesh)
	var zone: InteractZone = InteractZone.create(InteractZone.KIND_AMMO, pickup_id, Vector3(0.95, 0.95, 0.95), Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.25))
	parent.add_child(zone)
	_ammo_nodes[pickup_id] = {"mesh": mesh, "zone": zone}


func take_ammo(pickup_id: String) -> bool:
	if bool(ammo_taken.get(pickup_id, false)) or not _ammo_nodes.has(pickup_id):
		return false
	ammo_taken[pickup_id] = true
	var entry: Dictionary = _ammo_nodes[pickup_id]
	var mesh: Node3D = entry.get("mesh") as Node3D
	if mesh != null and is_instance_valid(mesh):
		mesh.visible = false
	var zone: InteractZone = entry.get("zone") as InteractZone
	if zone != null and is_instance_valid(zone):
		zone.collision_layer = 0
	if gun != null:
		gun.spare += AMMO_PICKUP_ROUNDS
	if state != null and state.ammo.has(player_id):
		var cur: Vector2i = state.ammo[player_id]
		state.ammo[player_id] = Vector2i(cur.x, cur.y + AMMO_PICKUP_ROUNDS)
	if audio != null:
		audio.play(&"mag_in", -3.0, 1.0)
	say("" if networked else "Hráč", "+%d nábojů" % AMMO_PICKUP_ROUNDS)
	return true


func try_start_car() -> bool:
	if not evening_mode or starter_tried or police == null:
		return false
	if mirror:
		net_out.emit(&"starter", [], 0)
		return true
	if not _policeman_risen:
		_trigger_policeman_rise()
	_show_starter()
	if networked:
		net_out.emit(&"starter", [], 0)
	_tell("Nechytá… Otevři kapotu a nahoď baterku!", "Nechytá. Otevřete kapotu.")
	_spawn_wave_surge(4, 1)
	if director != null and not cut_off_triggered:
		director.cut_off()
		cut_off_triggered = true
	return true


func _show_starter() -> void:
	starter_tried = true
	evening_stage = EveningStage.OPEN_HOOD
	if audio != null:
		audio.play_at(&"car_starter", police.car_stop() + Vector3.UP * 0.7, 1.0, 1.0, 12.0)
	_set_evening_objective("Otevři kapotu")


## Opens the patrol car's front hood to start the emergency engine repair under pressure.
func open_car_hood() -> bool:
	if not evening_mode or hood_open or police == null or evening_stage != EveningStage.OPEN_HOOD:
		return false
	if mirror:
		net_out.emit(&"hood_open", [], 0)
		return true
	_show_hood_open()
	if networked:
		net_out.emit(&"hood_open", [], 0)
	_tell("Kryju tě! Vyčisti je a nahoď to pod kapotou!", "Nahoďte motor. Jeden pracuje, ostatní hlídají.")
	_spawn_wave_surge(5, 2)
	return true


func _show_hood_open() -> void:
	hood_open = true
	hood_progress = 0.0
	_hood_sent_progress = 0.0
	hood_working = false
	hood_worker = 0
	evening_stage = EveningStage.FIX_HOOD
	police.open_hood()
	_set_evening_objective("Nahoď auto pod kapotou")


## Boards the running patrol car with all living friends and launches the zombie-ramming escape cutscene. In a network
## game every living player must stand at the car.
func board_and_escape() -> bool:
	if not evening_mode or not engine_running or police == null or evening_stage != EveningStage.BOARD_CAR:
		return false
	if mirror:
		net_out.emit(&"board", [], 0)
		return true
	return _board(player_id)


func _board(who: int) -> bool:
	if networked and not _all_at_car():
		if who == player_id:
			_show_hint("Počkej na ostatní")
		else:
			net_out.emit(&"hint", [who, "Počkej na ostatní"], 0)
		return false
	var codes: Array = _begin_escape([])
	if networked:
		net_out.emit(&"escape", [codes], 0)
	return true


## The drive begins (every computer plays it by itself from here). `codes`: on a mirror the codes of the bodies on the
## lane, as the host gave them; returns them on the host.
func _begin_escape(codes: Array) -> Array:
	evening_stage = EveningStage.ESCAPING
	_escape_time = 0.0
	_drive_sounds_faded = false
	_drive_send_left = 0.0
	_drive_behind = 0.0
	_escape_speed = 0.0
	escape_kills = 0
	_escape_shake = 0.0
	hood_working = false
	hood_worker = 0
	_set_evening_objective("")
	_stop_spectating()
	# Free any grabs and silence combat HUD.
	if state != null and not mirror:
		for actor: ZombieActor in active_zombies():
			if state.holding(actor.zombie_id) != 0:
				state.release(actor.zombie_id)
	if gun != null:
		gun.set_locked(true)
		gun.set_rig_visible(false)
	if hud != null:
		hud.set_active(false)
		hud.set_hood_repair(false, 0.0)
	_set_lowpass(LOWPASS_NORMAL_HZ, false, true)
	if audio != null:
		audio.heart_interval = 0.0
	# Tuck player and living friends inside the patrol car.
	if player != null:
		player.set_move(Vector2.ZERO)
		if player.rig != null:
			player.rig.visible = false
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.is_dead():
			ai.active = false
			ai.rally_point = Vector3.INF
			if ai.controller != null and is_instance_valid(ai.controller):
				ai.controller.set_move(Vector2.ZERO)
				ai.controller.visible = false
				ai.controller.collision_layer = 0
				ai.controller.process_mode = Node.PROCESS_MODE_DISABLED
	for id: int in _living_ids():
		if id != player_id and is_instance_valid(_players[id]):
			_players[id].visible = false
			_players[id].collision_layer = 0
	if _car_mark != null and is_instance_valid(_car_mark):
		_car_mark.visible = false
	police.set_car_solid(false)
	police.close_driver_door()
	police.start_escape_siren()
	var car_node: Node3D = police.car_node()
	_escape_pos = car_node.global_position if car_node != null else police.car_stop()
	var car_fwd: Vector3 = -car_node.global_basis.z if car_node != null else Vector3.RIGHT
	_escape_yaw = atan2(-car_fwd.x, -car_fwd.z)
	# Slightly push fog end out so headlights vividly reveal the zombie gauntlet ahead.
	if room != null and room.environment != null:
		room.environment.fog_depth_begin = 3.0
		room.environment.fog_depth_end = 34.0
	var lane_codes: Array = _spawn_escape_gauntlet(codes)
	if world_node() != null:
		_escape_camera = Camera3D.new()
		_escape_camera.name = "EscapeCamera"
		_escape_camera.fov = 62.0
		_escape_camera.far = 140.0
		world_node().add_child(_escape_camera)
		_escape_camera.current = true
		_update_escape_camera(0.0)
	_tell("Šlápni na to! Přejedem je!", "")
	return lane_codes


func _on_policeman_killed() -> void:
	if evening_stage != EveningStage.KILL_POLICE:
		return
	evening_stage = EveningStage.TO_CAR
	_set_evening_objective("Zkus nastartovat")
	_tell("Je po něm! Zkus nastartovat auto!", "Je po něm. Zkuste nastartovat auto.")


func _spawn_wave_surge(count: int, runners: int) -> void:
	if arena == null or player == null:
		return
	var groups: PackedStringArray = ["lane_west", "lane_east", "road", "field"]
	var party: Array[Vector3] = _party_positions()
	var living_pos: Array[Vector3] = _living_positions()
	if party.is_empty():
		return
	if networked:
		count = mini(roundi(float(count) * _crowd_factor()), config.max_zombies - active_zombies().size())
	var spawned: int = 0
	for i: int in range(count):
		var group: String = groups[i % groups.size()]
		var pts: Array[Vector3] = _unseen_points(arena.spawn_points(group))
		var pt: Vector3 = Vector3.INF
		if director != null and not pts.is_empty():
			var idx: int = director.choose_point(pts, living_pos)
			if idx >= 0:
				pt = pts[idx]
		if pt == Vector3.INF:
			var angle: float = (float(i) / maxf(float(count), 1.0)) * TAU + 0.4
			pt = arena.on_navigation(party[i % party.size()] + Vector3(cos(angle) * 15.5, 0.0, sin(angle) * 15.5))
		var kind: StringName = &"runner" if i < runners else (&"tough" if i == count - 1 and count >= 5 else &"common")
		var actor: ZombieActor = _spawn_hunting(pt, _nearest_party(pt), kind)
		if actor != null:
			spawned += 1
	if spawned > 0:
		_play_surge_cue()
		if networked:
			net_out.emit(&"cue", [], 0)


func _play_surge_cue() -> void:
	if audio != null and player != null:
		audio.play_at(WAVE_CUES[_rng.randi_range(0, WAVE_CUES.size() - 1)],
				player.global_position + Vector3(0.0, 1.4, 14.0), -1.0, _rng.randf_range(0.90, 1.04), 16.0)


## The bodies on the lane in the car's way. They look the same on every computer (the same seeds); returns their codes.
func _spawn_escape_gauntlet(codes: Array = []) -> Array:
	var out: Array = []
	if arena == null:
		return out
	if _catalog == null:
		_catalog = CharacterCatalog.load_default()
	var lane_spots: Array[Vector3] = [
		Vector3(1.8, 0.0, 16.0),
		Vector3(4.5, 0.0, 16.9),
		Vector3(7.4, 0.0, 15.7),
		Vector3(10.4, 0.0, 16.6),
		Vector3(13.2, 0.0, 16.1),
		Vector3(16.5, 0.0, 17.0),
		Vector3(19.8, 0.0, 15.9),
		Vector3(23.6, 0.0, 16.5),
	]
	var ages: Array[int] = [25, 40, 60]
	for idx: int in range(lane_spots.size()):
		var seed_val: int = 7200 + idx * 419
		var look: CharacterAppearance = CharacterGenerator.random_appearance(seed_val, _catalog, ages) if _catalog != null else CharacterAppearance.new()
		var pos: Vector3 = lane_spots[idx]
		var actor: ZombieActor = _spawn_extra_zombie(look, pos, Vector3.LEFT, &"common", seed_val)
		if actor != null:
			actor.allow_lunge = false
			actor.speed = 1.2
			if mirror:
				if idx < codes.size():
					yard.add_extra_as(int(codes[idx]), actor)
			else:
				actor.hear(pos + Vector3(-5.0, 0.0, 0.0))
				if networked:
					out.append(yard.add_extra(actor))
			_escape_zombies.append(actor)
	return out


func _tick_escape(delta: float) -> void:
	if networked and evening_stage == EveningStage.ESCAPING:
		delta = _keep_together(delta)
	_escape_time += delta
	_escape_shake = maxf(_escape_shake - delta * 3.2, 0.0)
	if evening_stage == EveningStage.ESCAPED:
		return
	# Straighten smoothly onto East (+X, yaw = -PI/2) and accelerate down the foggy lane.
	var target_yaw: float = -PI * 0.5
	_escape_yaw = lerp_angle(_escape_yaw, target_yaw, 1.0 - exp(-2.4 * delta))
	var launch_share: float = clampf((_escape_time - 0.35) / 0.5, 0.0, 1.0)
	_escape_speed = minf(_escape_speed + ESCAPE_ACCEL * launch_share * delta, ESCAPE_MAX_SPEED)
	var fwd: Vector3 = Vector3(-sin(_escape_yaw), 0.0, -cos(_escape_yaw)).normalized()
	_escape_pos += fwd * _escape_speed * delta
	# Keep gently centered on the snowy lane Z (~16.35) once rolling east.
	if _escape_time > 0.6:
		_escape_pos.z = lerpf(_escape_pos.z, 16.35, 1.0 - exp(-1.8 * delta))
	var squat: float = -0.025 * launch_share * clampf(1.0 - _escape_speed / ESCAPE_MAX_SPEED, 0.0, 1.0)
	if police != null:
		police.set_car_pose(_escape_pos, _escape_yaw, squat)
	_check_escape_ramming(fwd)
	_update_escape_camera(delta)
	if _escape_time >= ESCAPE_FADE_START and hud != null:
		var fade: float = clampf((_escape_time - ESCAPE_FADE_START) / ESCAPE_FADE_SEC, 0.0, 1.0)
		hud.set_fade(fade)
	if _escape_time >= ESCAPE_SOUND_FADE_AT and not _drive_sounds_faded:
		_drive_sounds_faded = true
		_fade_drive_sounds()
	if _escape_time >= ESCAPE_DURATION and not _end_shown:
		evening_stage = EveningStage.ESCAPED
		_end_shown = true
		EveningStart.ruined = false
		if hud != null:
			hud.set_fear(0.0, 0.0)
			hud.show_evening_escape(range_stats(), _surviving_party_names(), _dead_party_names())
		_start_end_tune()
		var app_ref: Node = _app_node()
		var is_testing: bool = app_ref != null and app_ref.get("testing") == true
		if not is_testing:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Every computer plays the drive by itself; one that began later (it made the bodies on the lane first) plays a little
## faster until its car is where the host's is. Returns the time to play now.
func _keep_together(delta: float) -> float:
	if mirror:
		var extra: float = clampf(_drive_behind, -delta * 0.3, delta * 0.6)
		_drive_behind -= extra
		return delta + extra
	_drive_send_left -= delta
	if _drive_send_left <= 0.0:
		_drive_send_left = DRIVE_SEND_GAP
		net_out.emit(&"drive", [_escape_time], 0)
	return delta


## The engine and the siren (the speakers on the car) die away under the darkening picture.
func _fade_drive_sounds() -> void:
	var car: Node3D = police.car_node() if police != null else null
	if car == null:
		return
	for node: Node in car.find_children("*", "AudioStreamPlayer3D", true, false):
		var speaker: AudioStreamPlayer3D = node as AudioStreamPlayer3D
		if speaker.playing:
			var tween: Tween = create_tween()
			tween.tween_property(speaker, "volume_linear", 0.0, ESCAPE_SOUND_FADE_SEC)
			tween.tween_callback(speaker.stop)


func _check_escape_ramming(fwd: Vector3) -> void:
	if _escape_speed < 2.0 or mirror:
		return
	var right: Vector3 = Vector3(-fwd.z, 0.0, fwd.x)
	var pool: Array[ZombieActor] = active_zombies()
	for z: ZombieActor in _escape_zombies:
		if is_instance_valid(z) and not z.is_down() and not pool.has(z):
			pool.append(z)
	for actor: ZombieActor in pool:
		if not is_instance_valid(actor) or actor.is_down() or not actor.visible:
			continue
		var rel: Vector3 = Vector3(actor.global_position.x - _escape_pos.x, 0.0, actor.global_position.z - _escape_pos.z)
		var along: float = rel.dot(fwd)
		var across: float = rel.dot(right)
		if along >= -1.2 and along <= 2.65 and absf(across) <= 1.45:
			var side_sign: float = 1.0 if across >= 0.0 else -1.0
			var launch_dir: Vector3 = (fwd * 1.15 + right * side_sign * 0.85).normalized()
			actor.launch_by_car(launch_dir, maxf(_escape_speed * 1.15, 11.5))
			if state != null and actor.zombie_id > 0 and state.zombie_alive(actor.zombie_id):
				state.hit_zombie(actor.zombie_id, FinaleState.PART_HEAD)
			else:
				team_kills += 1
				if not networked:
					kills += 1
			if networked:
				net_out.emit(&"rammed", [_code_of(actor), launch_dir, team_kills], 0)
			_show_rammed(actor, launch_dir)


## The car hits one of the dead: blood, the jolt and the blow.
func _show_rammed(actor: ZombieActor, launch_dir: Vector3) -> void:
	if actor != null:
		CharacterWounds.spray(world_node(), actor.chest_point(), (launch_dir + Vector3.UP * 0.45).normalized(), 26, true)
	escape_kills += 1
	_escape_shake = 1.0
	if audio != null:
		audio.play(&"hit_flesh_1", 1.5, _rng.randf_range(0.76, 0.92))
		audio.play(&"body_fall", 2.0, _rng.randf_range(0.72, 0.88))


func _update_escape_camera(delta: float) -> void:
	if _escape_camera == null or not is_instance_valid(_escape_camera):
		return
	var fwd: Vector3 = Vector3(-sin(_escape_yaw), 0.0, -cos(_escape_yaw)).normalized()
	var gy: float = arena.ground_height(_escape_pos.x, _escape_pos.z, _escape_pos.y) if arena != null else _escape_pos.y
	var car_pt: Vector3 = Vector3(_escape_pos.x, gy, _escape_pos.z)
	var desired_pos: Vector3
	var look_at_pt: Vector3
	if _escape_time < 1.15:
		desired_pos = car_pt + Vector3(5.6, 1.85, -3.7)
		look_at_pt = car_pt + Vector3(1.2, 0.95, 0.0)
	else:
		desired_pos = car_pt - fwd * 6.5 + Vector3(0.0, 2.35, -1.65)
		look_at_pt = car_pt + fwd * 8.5 + Vector3(0.0, 0.95, 0.0)
	var shake_amp: float = _escape_shake * 0.16 * GameSettings.screen_shake()
	var jitter: Vector3 = Vector3(
		sin(Time.get_ticks_msec() * 0.053) * shake_amp,
		cos(Time.get_ticks_msec() * 0.067) * shake_amp * 0.8,
		0.0
	)
	if delta <= 0.0:
		_escape_camera.global_position = desired_pos
	else:
		_escape_camera.global_position = _escape_camera.global_position.lerp(desired_pos, 1.0 - exp(-5.5 * delta)) + jitter
	_escape_camera.look_at(look_at_pt, Vector3.UP)


func _surviving_party_names() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	if networked:
		for id: int in _living_ids():
			names.append(_name_of(id))
		return names
	if player != null and player.appearance != null and not player.appearance.display_name.is_empty():
		names.append(player.appearance.display_name)
	else:
		names.append("Hráč")
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.is_dead() and not ai.display_name.is_empty():
			names.append(ai.display_name)
	return names


## Only in a network game: with friends of the computer the card names those who lived, as before.
func _dead_party_names() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	if networked:
		for id: int in _players:
			if state.survivors.has(id) and not state.is_alive(id):
				names.append(_name_of(id))
	return names


## Who speaks for the party; "" in a network game, where nobody of them is the computer's.
func _first_living_friend_name() -> String:
	if networked:
		return ""
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.is_dead():
			return ai.display_name
	return "Kamarád"


func _tick_evening(delta: float) -> void:
	if mirror:
		if evening_stage == EveningStage.FIX_HOOD:
			_show_hood(delta)
		_tick_side_calls(delta)
		return
	var party: Array[Vector3] = _party_positions()
	if evening_stage == EveningStage.YARD:
		if party.any(func(at: Vector3) -> bool: return not in_room(at)):
			evening_stage = EveningStage.TO_POLICE
			if police != null and police.policeman != null:
				_policeman_risen = false
				_policeman_call_left = 0.8
				_set_evening_objective("Zachraň policistu")
				_tell("Slyšíte? Žije! Pojď za ním!", "Policista ještě žije. Pojďte za ním.")
			else:
				_trigger_policeman_rise()
		return
	if evening_stage == EveningStage.TO_POLICE and not _policeman_risen:
		if police != null and police.policeman != null and player != null:
			_policeman_call_left -= delta
			if _policeman_call_left <= 0.0:
				police.call_out()
				_policeman_call_left = POLICEMAN_CALL_GAP
			var lies: Vector3 = police.policeman.global_position
			if party.any(func(at: Vector3) -> bool: return _flat_gap(at, lies) <= POLICEMAN_RISE_DISTANCE):
				_trigger_policeman_rise()
		else:
			_trigger_policeman_rise()
		return
	if evening_stage == EveningStage.KILL_POLICE:
		if policeman_zombie == null or not is_instance_valid(policeman_zombie) or policeman_zombie.is_down():
			_on_policeman_killed()
	if evening_stage == EveningStage.FIX_HOOD:
		if networked:
			_tick_hood_team(delta)
		else:
			_tick_hood_repair(delta)
	if (evening_stage == EveningStage.OPEN_HOOD or evening_stage == EveningStage.FIX_HOOD) and not cut_off_triggered \
			and party.any(func(at: Vector3) -> bool: return at.z >= CUT_OFF_Z):
		cut_off_triggered = true
		if director != null:
			director.cut_off()
	_tick_director(delta)
	_tick_friend_mag_throw(delta)
	_tick_side_calls(delta)


func _tick_hood_repair(delta: float) -> void:
	if police == null or player == null or is_player_grabbed() or is_player_dead():
		if hood_working:
			hood_working = false
			if police != null:
				police.set_hood_working(false)
		return
	var hood_pos: Vector3 = police.hood_point()
	var dist: float = Vector2(player.global_position.x - hood_pos.x, player.global_position.z - hood_pos.z).length()
	var near_hood: bool = dist <= HOOD_WORK_DISTANCE
	if _hood_hold_input and near_hood:
		if not hood_working:
			hood_working = true
			_hood_crank_left = 0.0
			police.set_hood_working(true)
			if gun != null:
				gun.set_locked(true)
		hood_progress = minf(hood_progress + delta / HOOD_REPAIR_SEC, 1.0)
		_hood_crank_left -= delta
		if _hood_crank_left <= 0.0:
			_hood_crank_left = HOOD_CRANK_GAP
			if audio != null:
				audio.play_at(&"car_starter", police.hood_interact_point(), -1.5, _rng.randf_range(0.95, 1.12), 10.0)
		if hud != null:
			hud.set_hood_repair(true, hood_progress, true)
		if hood_progress >= 1.0:
			_complete_hood_repair()
	else:
		if hood_working:
			hood_working = false
			police.set_hood_working(false)
			if gun != null and not is_player_grabbed():
				gun.set_locked(false)
		if dist > HOOD_WORK_DISTANCE + 0.6:
			hood_progress = 0.0
		elif hood_progress > 0.0:
			hood_progress = maxf(hood_progress - HOOD_DECAY_RATE * delta, 0.0)
		if hud != null:
			hud.set_hood_repair(near_hood or hood_progress > 0.01, hood_progress, false)


func _complete_hood_repair() -> void:
	if networked and not mirror:
		net_out.emit(&"engine", [], 0)
	engine_running = true
	hood_working = false
	hood_worker = 0
	_hood_locked = false
	hood_progress = 1.0
	evening_stage = EveningStage.BOARD_CAR
	if gun != null and not is_player_grabbed():
		gun.set_locked(false)
	if hud != null:
		hud.set_hood_repair(false, 0.0)
		hud.show_callout("MOTOR BĚŽÍ!", Color(0.56, 0.96, 0.54))
	if police != null:
		police.close_hood_and_start_engine()
		var rally: Vector3 = police.driver_door_point()
		for ai: SurvivorAI in friends:
			if is_instance_valid(ai) and not ai.is_dead():
				ai.rally_point = rally
	_set_evening_objective("Nastup do auta")
	_tell("Běží to! Všichni do auta, rychle!", "Motor běží. Všichni do auta!")


func _trigger_policeman_rise() -> void:
	if _policeman_risen:
		return
	_policeman_risen = true
	_spawn_policeman_rise()
	if director != null:
		director.start()
	if arena != null and player != null:
		var lane_w: Vector3 = arena.on_navigation(Vector3(-17.0, 0.0, 16.8))
		var lane_e: Vector3 = arena.on_navigation(Vector3(11.0, 0.0, 16.4))
		var road_s: Vector3 = arena.on_navigation(Vector3(-2.0, 0.0, 26.0))
		for pt: Vector3 in [lane_w, lane_e, road_s]:
			var s: ZombieActor = _spawn_hunting(pt, _nearest_party(pt), &"common")
			if s != null:
				s.speed = config.shamble_speed_min * 0.95
	if policeman_zombie != null:
		evening_stage = EveningStage.KILL_POLICE
		_set_evening_objective("Zabij policistu")
		_tell("Je to jeden z nich! Zastřel ho!", "Je to jeden z nich. Zastřelte ho!")
	else:
		evening_stage = EveningStage.TO_CAR
		_set_evening_objective("Zkus nastartovat")
		_tell("Zkus nastartovat to policejní auto!", "Zkuste nastartovat policejní auto.")


func _spawn_policeman_rise() -> void:
	if police == null:
		return
	var data: Dictionary = police.take_policeman_for_rise()
	if data.is_empty():
		return
	var pos: Vector3 = data["position"]
	var facing: Vector3 = data["facing"]
	var look: CharacterAppearance = data["appearance"] as CharacterAppearance
	var to_whom: Vector3 = _nearest_party(pos)
	var toward_player: Vector3 = Vector3(to_whom.x - pos.x, 0.0, to_whom.z - pos.z) if player != null else Vector3.ZERO
	var face: Vector3 = toward_player if toward_player.length() > 0.05 else facing
	policeman_zombie = _spawn_extra_zombie(look, pos, face, &"common", 9090)
	if policeman_zombie != null:
		policeman_zombie.rise(face)
		if audio != null:
			audio.play_at(&"z_snarl_1", pos + Vector3.UP * 1.1, 1.5, 0.92, 6.0)
		if player != null:
			_hunt(policeman_zombie)
		if networked:
			net_out.emit(&"rise", [yard.add_extra(policeman_zombie), pos, face], 0)


func _spawn_extra_zombie(look: CharacterAppearance, pos: Vector3, facing: Vector3, kind: StringName, seed_id: int) -> ZombieActor:
	if arena == null or state == null:
		return null
	var actor: ZombieActor = ZombieActor.new()
	actor.name = "Risen_%d" % _next_extra_zombie_id
	actor.appearance = look
	actor.config = config
	actor.decay = 0.9
	actor.look_seed = seed_id
	actor.audio = audio
	actor.mirror = mirror
	world_node().add_child(actor)
	NightYard.mark_yard(actor)
	var gy: float = arena.ground_height(pos.x, pos.z, pos.y)
	actor.place(Vector3(pos.x, gy + 0.02, pos.z), facing)
	actor.apply_kind(kind)
	actor.zombie_id = _next_extra_zombie_id
	_next_extra_zombie_id += 1
	state.add_zombie(actor.zombie_id, kind)
	actor.allow_lunge = true
	actor.stop_distance = 0.0
	_risen_actors.append(actor)
	return actor


func _tick_director(delta: float) -> void:
	if director == null or arena == null or player == null:
		return
	var alive: Array[ZombieActor] = active_zombies()
	var requests: Array[Dictionary] = director.step(delta, alive.size(), team_kills)
	var living_pos: Array[Vector3] = _living_positions()
	for req: Dictionary in requests:
		var group: String = String(req.get("group", "road"))
		var pts: Array[Vector3] = _unseen_points(arena.spawn_points(group))
		var idx: int = director.choose_point(pts, living_pos)
		if idx < 0:
			continue
		var is_runner: bool = bool(req.get("runner", false))
		var kind: StringName = &"runner" if is_runner else (&"tough" if director.phase() >= 2 and _rng.randf() < 0.2 else &"common")
		var actor: ZombieActor = _spawn_hunting(pts[idx], _nearest_party(pts[idx]), kind)
		if actor != null:
			if networked:
				net_out.emit(&"side", [pts[idx], group], 0)
			_maybe_side_call(pts[idx], group)


func _maybe_side_call(spawn_pos: Vector3, group: String) -> void:
	if _side_call_left > 0.0 or player == null or (networked and is_player_dead()):
		return
	var speaker: String = _first_living_friend_name()
	var call_text: String = ""
	if group == "road":
		call_text = "Od silnice!"
	elif group == "forest_north" or group == "forest_west":
		call_text = "Od lesa!"
	else:
		var right: Vector3 = player.active_camera().global_basis.x
		var to_s: Vector3 = (spawn_pos - player.global_position).normalized()
		call_text = "Zprava!" if to_s.dot(right) >= 0.0 else "Zleva!"
	_side_call_left = SIDE_CALL_COOLDOWN
	side_calls += 1
	say(speaker, call_text)


func _tick_side_calls(delta: float) -> void:
	_side_call_left = maxf(_side_call_left - delta, 0.0)


func _tick_friend_mag_throw(delta: float) -> void:
	_throw_cooldown = maxf(_throw_cooldown - delta, 0.0)
	if _throw_cooldown > 0.0 or gun == null or player == null or friend_throws >= MAX_FRIEND_THROWS:
		return
	if gun.rounds + gun.spare > config.magazine_size:
		return
	var thrower: SurvivorAI = null
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.is_dead() and ai.controller.global_position.distance_to(player.global_position) <= 16.0:
			thrower = ai
			break
	if thrower == null:
		return
	friend_throws += 1
	_throw_cooldown = 8.0
	var mag: MeshInstance3D = FinalePistol.make_item("Item_GunMag")
	mag.name = "ThrownMag_%d" % friend_throws
	world_node().add_child(mag)
	NightYard.mark_yard(mag)
	var from: Vector3 = thrower.controller.eye_position() + Vector3.DOWN * 0.25
	mag.global_position = from
	_flying_mags.append({"node": mag, "from": from, "t": 0.0})
	gun.spare += FRIEND_MAG_ROUNDS
	if state != null and state.ammo.has(player_id):
		var cur: Vector2i = state.ammo[player_id]
		state.ammo[player_id] = Vector2i(cur.x, cur.y + FRIEND_MAG_ROUNDS)
	say(thrower.display_name, "Tady, zásobník!")


func _tick_flying_mags(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for fm: Dictionary in _flying_mags:
		var node: Node3D = fm.get("node") as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var t: float = float(fm["t"]) + delta / 0.45
		fm["t"] = t
		if t >= 1.0 or player == null:
			node.queue_free()
			continue
		var start: Vector3 = fm["from"]
		var dest: Vector3 = player.eye_position() + Vector3.DOWN * 0.25
		var pos: Vector3 = start.lerp(dest, t) + Vector3.UP * sin(t * PI) * 0.85
		node.global_position = pos
		node.rotate_y(delta * 10.0)
		keep.append(fm)
	_flying_mags = keep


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
	if networked:
		_clear_unseen_corpse()
	var actor: ZombieActor = yard.send_body(from, toward, kind == &"runner",
			player.active_camera() if player != null else null, kind, false)
	if actor == null:
		return null
	actor.allow_lunge = grab_enabled and not crowd_benchmark
	actor.stop_distance = 0.0 if actor.allow_lunge else NightRange.STAND_OFF
	_hunt(actor)
	sent += 1
	return actor


## Test / helper spawn at an exact yard position (used by `--threat-test`, `--grab-test`, `--evening-fight-test`).
func spawn_at(pos: Vector3, kind: StringName = &"common") -> ZombieActor:
	if yard == null or not yard.is_dark():
		return null
	var actor: ZombieActor = _spawn_hunting(pos, player.global_position if player != null else pos, kind)
	if actor != null:
		actor.place(pos, (player.global_position - pos) if player != null else Vector3.BACK)
	return actor


func _tick_grabs() -> void:
	if not grab_enabled or state == null or player == null or mirror:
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
		if evening_mode and _side_call_left <= 0.0:
			_side_call_left = SIDE_CALL_COOLDOWN
			side_calls += 1
			say(_first_living_friend_name(), "Za tebou!")


func _refresh_hud() -> void:
	if hud == null or is_player_dead():
		return
	var alpha_step: int = int(round(clampf(streak_left, 0.0, 1.0) * 20.0)) if streak >= 2 else 0
	var key: String = "%d|%d|%d|%d|%d|%d|%d|%d" % [wave_index, kills, streak, alpha_step, best_kills, int(grab_enabled), int(wave_mode), int(evening_mode)]
	if key == _last_hud_key:
		return
	_last_hud_key = key
	hud.update_stats(wave_index + 1, kills, streak, streak_left, best_kills, grab_enabled, wave_mode and not evening_mode)


func range_stats() -> Dictionary:
	var stats: Dictionary = {
		"kills": kills,
		"head_kills": head_kills,
		"best_streak": best_streak,
		"wave": wave_index + 1,
		"time": elapsed,
		"best_kills": best_kills,
	}
	if networked:
		stats["team_kills"] = team_kills
	return stats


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
# `SurvivorAI` host interface
# --------------------------------------------------------------------------------------------

func zombie_by_id(zombie_id: int) -> ZombieActor:
	if yard != null:
		for actor: ZombieActor in yard.horde:
			if actor.zombie_id == zombie_id:
				return actor
		for actor: ZombieActor in yard.figures:
			if actor.zombie_id == zombie_id:
				return actor
	for actor: ZombieActor in _risen_actors:
		if is_instance_valid(actor) and actor.zombie_id == zombie_id:
			return actor
	return null


func active_zombies() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	if yard != null:
		for actor: ZombieActor in yard.horde:
			if actor.visible and actor.is_active():
				out.append(actor)
		if evening_mode:
			for actor: ZombieActor in yard.figures:
				if actor.visible and actor.is_active():
					out.append(actor)
	for actor: ZombieActor in _risen_actors:
		if is_instance_valid(actor) and actor.visible and actor.is_active():
			out.append(actor)
	return out


func in_room(pos: Vector3) -> bool:
	if not evening_mode or room == null:
		return false
	var outward: Vector3 = room.door_outside(1.0) - room.door_outside(0.0)
	var dist_out: float = (pos - room.door_outside(0.0)).dot(outward)
	return dist_out < room.wall_thickness() * 0.75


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


# --------------------------------------------------------------------------------------------
# Several real players (multiplayer_contract.md, D)
# --------------------------------------------------------------------------------------------

## The real players of a network game by participant id, the local one too. Call it on every computer after `setup()`
## and before `start_evening()`; in a solo game it is not called at all.
func set_players(players: Dictionary[int, PlayerController], my_id: int) -> void:
	_players.clear()
	var ids: Array[int] = players.keys()
	ids.sort()
	for id: int in ids:
		_players[id] = players[id]
	player_id = my_id
	if players.has(my_id):
		player = players[my_id]
	networked = networked or players.size() > 1
	if gun != null:
		gun.set_others(_players, my_id)


## A player is gone from the game. The host calls it before their body is freed, the mirrors hear of it.
func drop_player(id: int) -> void:
	if id == player_id or not _players.has(id):
		return
	if running and state != null and state.survivors.has(id):
		if not mirror and state.held_by(id) != 0:
			state.release(state.held_by(id))
		state.remove_survivor(id)
	if _spectated == id:
		_stop_watching()
	_players.erase(id)
	_hood_holders.erase(id)
	_fallen.erase(id)
	_braced.erase(id)
	if gun != null:
		gun.set_others(_players, player_id)
	_update_crowd_factor()
	if not mirror:
		net_out.emit(&"left", [id], 0)


## Whose eyes the dead local player watches through (0 = nobody's).
func spectated() -> int:
	return _spectated


## From the other side: on a mirror what the host shows, on the host a joined player's wish.
func net_in(what: StringName, args: Array, from: int) -> void:
	if not mirror:
		_do_wish(what, args, from)
	elif running:
		_show_from_host(what, args)
	elif what == &"start":
		_early.clear()
		start_asked.emit()
	else:
		_early.append([what, args])


func _do_wish(what: StringName, args: Array, from: int) -> void:
	if not running or not evening_mode or state == null or not state.is_alive(from) or is_escaping():
		return
	var held: bool = state.life_of(from) == FinaleState.Life.GRABBED
	match what:
		&"struggle":
			if held:
				state.struggle(from)
				var holder: ZombieActor = zombie_by_id(state.held_by(from))
				if holder != null:
					holder.shove_jolt()
		&"break_free":
			if held:
				_deed_by = from
				_tear_loose(from)
				_deed_by = 0
		&"shove":
			if held:
				return
			var at: Vector3 = args[0]
			var hit: Array[ZombieActor] = []
			for code: int in args[2]:
				var actor: ZombieActor = yard.actor_of(code)
				if actor != null and actor.visible and actor.is_active() \
						and _flat_gap(actor.global_position, at) <= SHOVE_RANGE + SHOVE_LAG_ROOM:
					hit.append(actor)
			_deed_by = from
			_apply_shove(from, hit, at, args[1])
			_deed_by = 0
		&"starter":
			if can_try_car():
				try_start_car()
		&"hood_open":
			open_car_hood()
		&"hood_hold":
			_hood_holders[from] = bool(args[0])
		&"board":
			if can_board_car():
				_board(from)


func _show_from_host(what: StringName, args: Array) -> void:
	match what:
		&"stage":
			evening_stage = int(args[0]) as EveningStage
			_set_evening_objective(String(args[1]))
		&"say":
			say("", String(args[0]))
		&"hint":
			if int(args[0]) == player_id:
				_show_hint(String(args[1]))
		&"grab":
			state.show_grab(int(args[0]), int(args[1]), float(args[2]), float(args[3]), int(args[4]))
		&"bite":
			state.show_bite(int(args[0]), int(args[1]), int(args[2]), float(args[3]))
		&"freed":
			var tore_loose: bool = int(args[0]) == player_id and bool(args[2])
			state.show_freed(int(args[0]), int(args[1]))
			if tore_loose:
				break_frees += 1
				_show_break_free()
		&"died":
			state.show_death(int(args[0]), int(args[1]))
		&"dead":
			team_kills = int(args[0])
		&"kill":
			if int(args[0]) == player_id and not is_player_dead():
				_count_kill(bool(args[1]))
		&"shoved":
			_play_shoved(args[0])
		&"cue":
			_play_surge_cue()
		&"side":
			_maybe_side_call(args[0], String(args[1]))
		&"rise":
			_show_policeman_rise(int(args[0]), args[1], args[2])
		&"starter":
			_show_starter()
		&"hood_open":
			_show_hood_open()
		&"hood":
			hood_progress = float(args[0])
			hood_worker = int(args[1])
			hood_working = hood_worker != 0
		&"engine":
			_complete_hood_repair()
		&"escape":
			_begin_escape(args[0])
		&"drive":
			_drive_behind = float(args[0]) - _escape_time
		&"rammed":
			team_kills = int(args[2])
			_show_rammed(yard.actor_of(int(args[0])), args[1])
		&"left":
			drop_player(int(args[0]))


func _apply_networked() -> void:
	if gun != null and gun.feedback != null:
		gun.feedback.networked = networked
	if hud != null:
		hud.networked = networked
		hud.menu_only = networked and mirror
		hud.again_by = _name_of(1) if networked and mirror else ""


func _reset_team_state() -> void:
	hood_worker = 0
	_deed_by = 0
	_breaking = 0
	_break_wait = 0.0
	_down_at.clear()
	_retarget_left = 0.0
	_hood_holders.clear()
	_hood_send_left = 0.0
	_hood_sent_worker = 0
	_hood_sent_progress = 0.0
	_hood_locked = false
	_hood_shown = false
	_fallen.clear()
	_braced.clear()
	_party_over = 0.0
	_drive_sounds_faded = false
	last_hint = ""
	_stop_spectating()


## What everybody should know: in a solo game a friend says it, in a network game it is a short line without a name.
func _tell(line: String, neutral: String) -> void:
	if not networked:
		say(_first_living_friend_name(), line)
	elif not mirror and not neutral.is_empty():
		say("", neutral)
		net_out.emit(&"say", [neutral], 0)


func _show_hint(text: String) -> void:
	last_hint = text
	if hud != null and not is_player_dead():
		hud.show_callout(text, NightFightHud.STREAK_COLOR)


func _name_of(id: int) -> String:
	var body: PlayerController = _survivor_node(id)
	if body != null and body.appearance != null and not body.appearance.display_name.is_empty():
		return body.appearance.display_name
	return "Hráč %d" % id


func _code_of(actor: ZombieActor) -> int:
	return yard.code_of(actor) if yard != null and actor != null else 0


## The body the state speaks of: a mirror's state knows the holders by their code.
func _zombie(id: int) -> ZombieActor:
	if mirror:
		return yard.actor_of(id) if yard != null else null
	return zombie_by_id(id)


static func _flat_gap(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _living_ids() -> Array[int]:
	var out: Array[int] = []
	for id: int in _players:
		if state != null and state.is_alive(id) and is_instance_valid(_players[id]):
			out.append(id)
	return out


## Where the real players who live are (in a solo game the one player).
func _party_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not networked:
		if player != null:
			out.append(player.global_position)
		return out
	for id: int in _living_ids():
		out.append(_players[id].global_position)
	return out


## The same with the friends of the computer: nobody comes out of the dark right beside them.
func _living_positions() -> Array[Vector3]:
	var out: Array[Vector3] = _party_positions()
	for ai: SurvivorAI in friends:
		if is_instance_valid(ai) and not ai.is_dead() and ai.controller != null:
			out.append(ai.controller.global_position)
	return out


func _nearest_party(point: Vector3) -> Vector3:
	var best: Vector3 = player.global_position if player != null else point
	var best_gap: float = INF
	for at: Vector3 in _party_positions():
		if _flat_gap(at, point) < best_gap:
			best_gap = _flat_gap(at, point)
			best = at
	return best


func _seen_by_party(point: Vector3) -> bool:
	for id: int in _living_ids():
		if yard.entry_seen(_players[id].active_camera(), point):
			return true
	return false


## With several players looking round, the places none of them sees; all of them when every place is seen.
func _unseen_points(points: Array[Vector3]) -> Array[Vector3]:
	if not networked:
		return points
	var out: Array[Vector3] = []
	for point: Vector3 in points:
		if not _seen_by_party(point):
			out.append(point)
	return points if out.is_empty() else out


## The yard uses the fallen again and knows only the host's view: one that none of the players sees is put away first.
func _clear_unseen_corpse() -> void:
	if yard.horde.size() < config.max_zombies:
		return
	var pick: ZombieActor = null
	var pick_at: int = 0
	for actor: ZombieActor in yard.horde:
		if not actor.visible:
			return
		var fell_at: int = int(_down_at.get(actor.get_instance_id(), 0))
		if actor.is_down() and Time.get_ticks_msec() - fell_at >= NightYard.CORPSE_MSEC and (pick == null or fell_at < pick_at) \
				and not _seen_by_party(actor.global_position):
			pick = actor
			pick_at = fell_at
	if pick != null:
		CharacterWounds.clear(pick.rig)
		pick.visible = false


func _crowd_factor() -> float:
	return 1.0 + CROWD_PER_PLAYER * float(maxi(_living_ids().size() - 1, 0)) if networked else 1.0


func _update_crowd_factor() -> void:
	if director != null:
		director.crowd_factor = _crowd_factor()


## Sends one of the dead after the player (in a network game after the nearest one who lives).
func _hunt(actor: ZombieActor) -> void:
	if mirror:
		return
	if not networked:
		actor.hunt(player, player_id)
		return
	var prey: int = _nearest_prey(actor)
	if prey != 0:
		actor.hunt(_players[prey], prey)


func _nearest_prey(actor: ZombieActor) -> int:
	var best: int = 0
	for id: int in _living_ids():
		if best == 0 or _prey_gap(actor, id) < _prey_gap(actor, best):
			best = id
	return best


func _prey_gap(actor: ZombieActor, id: int) -> float:
	return _flat_gap(actor.global_position, _players[id].global_position) + (0.0 if state.is_free(id) else HELD_COUNTS_FARTHER)


## Host: whoever hunts somebody dead takes the nearest who lives, and turns to one who is much nearer than its own.
func _tick_targets(delta: float) -> void:
	_retarget_left -= delta
	if _retarget_left > 0.0:
		return
	_retarget_left = RETARGET_GAP
	for actor: ZombieActor in active_zombies():
		if actor.mode != ZombieActor.Mode.IDLE and actor.mode != ZombieActor.Mode.CHASE and actor.mode != ZombieActor.Mode.RECOVER \
				and actor.mode != ZombieActor.Mode.STAGGER:
			continue
		var prey: int = _nearest_prey(actor)
		if prey == 0:
			return
		if actor.target == null or not is_instance_valid(actor.target) or not _players.has(actor.target_id) \
				or not state.is_alive(actor.target_id):
			actor.hunt(_players[prey], prey)
		elif prey != actor.target_id:
			var now: float = _prey_gap(actor, actor.target_id)
			var other: float = _prey_gap(actor, prey)
			if other < now * RETARGET_SHARE and now - other > RETARGET_GAIN:
				actor.hunt(_players[prey], prey)


## The bodies of the other real players: one who is held braces, one who died falls and stays lying.
func _tick_bodies(delta: float) -> void:
	for id: int in _players:
		if id == player_id:
			continue
		var body: PlayerController = _survivor_node(id)
		if body == null or body.rig == null:
			continue
		var action: CharacterAction = body.rig.action()
		var held: bool = state.life_of(id) == FinaleState.Life.GRABBED
		if gun != null and gun.remote_guns.has(id):
			gun.remote_guns[id].set_held(held)
		if action != null and held:
			var holder: ZombieActor = _zombie(state.held_by(id))
			action.brace = 1.0
			if holder != null:
				action.brace_point = holder.chest_point()
			_braced[id] = true
		elif action != null and _braced.has(id):
			action.brace = 0.0
			_braced.erase(id)
		if _fallen.has(id):
			var share: float = float(_fallen[id][0])
			if action != null:
				action.slack = 1.0
			if share < 1.0:
				share = minf(share + delta / SurvivorAI.FALL_SECONDS, 1.0)
				_fallen[id][0] = share
				var way: Vector3 = _fallen[id][1]
				body.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO),
						body.global_basis.inverse() * way, share)


func _teammate_died(id: int, killer: ZombieActor) -> void:
	_update_crowd_factor()
	_hood_holders.erase(id)
	var body: PlayerController = _survivor_node(id)
	if body == null:
		return
	var away: Vector3 = body.global_position - killer.global_position if killer != null else body.global_basis.z
	away.y = 0.0
	_fallen[id] = [0.0, away.normalized() if away.length() > 0.01 else Vector3.FORWARD]
	# The body stays where it fell; their player only watches from now on.
	body.collision_layer = 0
	body.set_physics_process(false)
	body.rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.2)
	if gun != null and gun.remote_guns.has(id):
		var at: Vector3 = body.global_position
		gun.remote_guns[id].drop(arena.ground_height(at.x, at.z, at.y) if arena != null else at.y)
	if audio != null:
		audio.play_at(&"cry", body.eye_position(), 0.0, _rng.randf_range(0.8, 0.95), 6.0)
	if hud != null and not is_player_dead():
		hud.show_callout("%s už nevstane!" % _name_of(id), NightFightHud.STREAK_BRUTAL_COLOR)


## The local player is dead and the others are not (yet): first their own last look, then a teammate's eyes; when
## nobody lives any more the picture goes dark and the end card comes.
func _tick_dead_view(delta: float) -> void:
	_dying_time += delta
	var living: Array[int] = _living_ids()
	if living.is_empty():
		_tick_party_over(delta)
		return
	if _dying_time < DEATH_VIEW_SECONDS:
		return
	var wanted: int = _spectated
	if not living.has(wanted):
		wanted = living[0]
		for id: int in living:
			if _flat_gap(_players[id].global_position, player.global_position) < _flat_gap(_players[wanted].global_position, player.global_position):
				wanted = id
	if wanted != _spectated:
		_view_fade = minf(_view_fade + delta / SPECTATE_CUT_SEC, 1.0)
		if _view_fade >= 1.0:
			_watch(wanted)
	else:
		_view_fade = maxf(_view_fade - delta / SPECTATE_CUT_SEC, 0.0)
	if hud != null:
		hud.set_fade(_view_fade)
	_follow_eyes(1.0 - exp(-20.0 * delta))


func _watch(id: int) -> void:
	_stop_watching()
	_spectated = id
	_set_lowpass(LOWPASS_NORMAL_HZ, true)
	if audio != null:
		audio.heart_interval = 0.0
		audio.loop(&"drone_loop", -80.0, 1.5)
	if _spectate_camera == null:
		_spectate_camera = Camera3D.new()
		_spectate_camera.name = "SpectateCamera"
		_spectate_camera.near = 0.04
		_spectate_camera.far = 180.0
		_spectate_camera.fov = 78.0
		world_node().add_child(_spectate_camera)
	_players[id].rig.set_head_hidden(true)
	if gun != null and gun.remote_guns.has(id):
		gun.remote_guns[id].set_watched(true)
	_follow_eyes(1.0)
	_spectate_camera.current = true
	if hud != null:
		hud.set_spectated(_name_of(id))


func _follow_eyes(share: float) -> void:
	var body: PlayerController = _survivor_node(_spectated) if _spectated != 0 else null
	if body == null or _spectate_camera == null:
		return
	var eyes: Transform3D = Transform3D(Basis.looking_at(body.view_direction(), Vector3.UP), body.eye_position())
	_spectate_camera.global_transform = _spectate_camera.global_transform.interpolate_with(eyes, share)


## The one who was watched is seen from outside again.
func _stop_watching() -> void:
	var body: PlayerController = _survivor_node(_spectated) if _spectated != 0 else null
	if body != null and body.rig != null:
		body.rig.set_head_hidden(false)
	if gun != null and gun.remote_guns.has(_spectated):
		gun.remote_guns[_spectated].set_watched(false)
	_spectated = 0


func _stop_spectating() -> void:
	_stop_watching()
	_view_fade = 0.0
	if _spectate_camera != null and is_instance_valid(_spectate_camera):
		_spectate_camera.queue_free()
	_spectate_camera = null
	if hud != null:
		hud.set_spectated("")


## Nobody lives: the picture goes dark, then the end card for all of them.
func _tick_party_over(delta: float) -> void:
	_party_over += delta
	if hud != null:
		hud.set_fade(maxf(_view_fade, clampf((_party_over - DEATH_VIEW_SECONDS) / EVENING_DEATH_FADE_SEC, 0.0, 1.0)))
	if _end_shown or _party_over < DEATH_VIEW_SECONDS + EVENING_DEATH_FADE_SEC + EVENING_DEATH_HOLD_BLACK_SEC:
		return
	_end_shown = true
	EveningStart.ruined = true
	if hud != null:
		hud.set_fear(0.0, 0.0)
		hud.show_evening_end(range_stats(), _party_names())
	if audio != null:
		audio.heart_interval = 0.0
		audio.loop(&"drone_loop", -80.0, 0.6)
	var app_ref: Node = _app_node()
	var is_testing: bool = app_ref != null and app_ref.get("testing") == true
	if not is_testing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _all_at_car() -> bool:
	var car: Node3D = police.car_node()
	var at: Vector3 = car.global_position if car != null else police.car_stop()
	return _party_positions().all(func(where: Vector3) -> bool: return _flat_gap(where, at) <= BOARD_DISTANCE)


## Host: whoever holds the key at the hood works (the first one keeps it), the others see how far it is.
func _tick_hood_team(delta: float) -> void:
	if police == null:
		return
	var hood_at: Vector3 = police.hood_point()
	var worker: int = 0
	var somebody_near: bool = false
	for id: int in _living_ids():
		var gap: float = _flat_gap(_players[id].global_position, hood_at)
		somebody_near = somebody_near or gap <= HOOD_WORK_DISTANCE + 0.6
		var holds: bool = _hood_hold_input if id == player_id else bool(_hood_holders.get(id, false))
		if holds and gap <= HOOD_WORK_DISTANCE and state.is_free(id) and (worker == 0 or id == hood_worker):
			worker = id
	hood_worker = worker
	hood_working = worker != 0
	if hood_working:
		hood_progress = minf(hood_progress + delta / HOOD_REPAIR_SEC, 1.0)
	else:
		hood_progress = maxf(hood_progress - HOOD_DECAY_RATE * delta, 0.0) if somebody_near else 0.0
	if hood_progress >= 1.0:
		_complete_hood_repair()
		return
	_hood_send_left -= delta
	if worker != _hood_sent_worker or (_hood_send_left <= 0.0 and not is_equal_approx(hood_progress, _hood_sent_progress)):
		net_out.emit(&"hood", [hood_progress, worker], 0)
		_hood_sent_worker = worker
		_hood_sent_progress = hood_progress
		_hood_send_left = HOOD_SEND_GAP
	_show_hood_work(delta)


## Mirror: the work under the hood goes on between the host's words.
func _show_hood(delta: float) -> void:
	hood_progress = clampf(hood_progress + (delta / HOOD_REPAIR_SEC if hood_working else -HOOD_DECAY_RATE * delta), 0.0, 0.99)
	_show_hood_work(delta)


## The sparks, the cranking and the bar on every computer; only the one who works has their hands full.
func _show_hood_work(delta: float) -> void:
	var mine: bool = hood_working and hood_worker == player_id
	if hood_working != _hood_shown:
		_hood_shown = hood_working
		_hood_crank_left = 0.0
		if police != null:
			police.set_hood_working(hood_working)
	if mine != _hood_locked:
		_hood_locked = mine
		if gun != null and not is_player_grabbed() and not is_player_dead():
			gun.set_locked(mine)
	if hood_working:
		_hood_crank_left -= delta
		if _hood_crank_left <= 0.0:
			_hood_crank_left = HOOD_CRANK_GAP
			if audio != null and police != null:
				audio.play_at(&"car_starter", police.hood_interact_point(), -1.5, _rng.randf_range(0.95, 1.12), 10.0)
	if hud != null and not is_player_dead() and police != null:
		var near: bool = _flat_gap(player.global_position, police.hood_point()) <= HOOD_WORK_DISTANCE
		hud.set_hood_repair(near or hood_working or hood_progress > 0.01, hood_progress, hood_working, mine)


## Mirror: the policeman turns, the same body as on the host (`code` names it).
func _show_policeman_rise(code: int, pos: Vector3, face: Vector3) -> void:
	_policeman_risen = true
	var data: Dictionary = police.take_policeman_for_rise() if police != null else {}
	var look: CharacterAppearance = data["appearance"] as CharacterAppearance if data.has("appearance") else NightPolice.appearance()
	policeman_zombie = _spawn_extra_zombie(look, pos, face, &"common", 9090)
	if policeman_zombie == null:
		return
	yard.add_extra_as(code, policeman_zombie)
	policeman_zombie.rise(face)
	if audio != null:
		audio.play_at(&"z_snarl_1", pos + Vector3.UP * 1.1, 1.5, 0.92, 6.0)
