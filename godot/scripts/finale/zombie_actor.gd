class_name ZombieActor
extends CharacterBody3D
## One of the dead in the finale: a generated character drawn dead (`CharacterZombie`), with hit boxes on its bones,
## a navigation agent and the moves of `CharacterAction`. It stands, shambles after the living, lunges, holds and bites,
## staggers when hit and falls dead. The rules (health, grabs, bites) are `FinaleState`'s; this is the body.
## `ZombieFinale` picks its target and tells it what the state decided.
##
## In a network game a joined player's computer has the same bodies as mirrors (`mirror`): the host packs what each one
## does (`pack_into`), the mirror glides after it and plays the same moves (`show_packed`).

signal fell(actor: ZombieActor)

enum Mode { IDLE, CHASE, LUNGE, RECOVER, HOLD, FEED, STAGGER, DOWN, RISE, WARN }

const BODY_RADIUS: float = 0.26
const BODY_HEIGHT: float = 1.62
const TURN_RATE: float = 4.0
const GRAVITY: float = 9.8
## How far in front of the one it holds the zombie stands (clear of combined capsule diameter 0.52 m + arms).
const HOLD_DISTANCE: float = 0.68
const SEPARATION_RADIUS: float = 0.78
const SEPARATION_STRENGTH: float = 2.6
const FALL_SECONDS: float = 0.75
const RISE_SECONDS: float = 2.6
const REPATH_SECONDS: float = 0.35
## The voices (recordings cut by `tools/build_fight_audio.py` into `assets/sounds/fight/`).
const VOICE_IDLE: Array[StringName] = [
	&"z_groan_01", &"z_groan_02", &"z_groan_03", &"z_groan_04", &"z_groan_05", &"z_groan_06", &"z_groan_07", &"z_groan_08",
	&"z_groan_09", &"z_growl_01", &"z_growl_02", &"z_growl_03", &"z_growl_04", &"z_growl_05", &"z_growl_06", &"z_growl_07",
	&"z_growl_08", &"z_gargle_1", &"z_gargle_2",
]
const VOICE_ATTACK: Array[StringName] = [&"z_attack_1", &"z_attack_2", &"z_attack_3", &"z_attack_4", &"z_attack_5"]
const VOICE_SNARL: Array[StringName] = [&"z_snarl_1", &"z_snarl_2", &"z_snarl_3", &"z_snarl_4"]
const VOICE_HIT: Array[StringName] = [&"z_hit_1", &"z_hit_2", &"z_hit_3", &"z_hit_4", &"z_hit_5", &"z_hit_6", &"z_hit_7"]
const VOICE_DEATH: Array[StringName] = [&"z_death_1", &"z_death_2"]
## How often a hit that does not kill, and a death that is not a head shot, is answered with a cry.
const HIT_CRY_CHANCE: float = 0.75
const DEATH_CRY_CHANCE: float = 0.6
## Each body has a voice of its own: its pitch, from its seed.
const VOICE_PITCH_MIN: float = 0.86
const VOICE_PITCH_MAX: float = 1.10
## Hit boxes: bone -> [part, shape radius, share of the bone's length (0 = a ball on the joint)].
const HIT_BOXES: Dictionary[String, Array] = {
	"Head": [FinaleState.PART_HEAD, 0.115, 0.0, &"head", 0.0],
	"Chest": [FinaleState.PART_BODY, 0.17, 1.0, &"chest", 0.0],
	"Spine": [FinaleState.PART_BODY, 0.16, 1.0, &"chest", 0.0],
	"Hips": [FinaleState.PART_BODY, 0.165, 1.0, &"chest", 0.0],
	"LeftShoulder": [FinaleState.PART_BODY, 0.085, 1.0, &"shoulder", 1.0],
	"RightShoulder": [FinaleState.PART_BODY, 0.085, 1.0, &"shoulder", -1.0],
	"LeftUpperArm": [FinaleState.PART_LIMB, 0.065, 1.0, &"shoulder", 1.0],
	"RightUpperArm": [FinaleState.PART_LIMB, 0.065, 1.0, &"shoulder", -1.0],
	"LeftLowerArm": [FinaleState.PART_LIMB, 0.055, 1.0, &"shoulder", 1.0],
	"RightLowerArm": [FinaleState.PART_LIMB, 0.055, 1.0, &"shoulder", -1.0],
	"LeftUpperLeg": [FinaleState.PART_LIMB, 0.085, 1.0, &"leg", 1.0],
	"RightUpperLeg": [FinaleState.PART_LIMB, 0.085, 1.0, &"leg", -1.0],
	"LeftLowerLeg": [FinaleState.PART_LIMB, 0.07, 1.0, &"leg", 1.0],
	"RightLowerLeg": [FinaleState.PART_LIMB, 0.07, 1.0, &"leg", -1.0],
}

## A body packed for the others (`pack_into`): bytes, the step of a place and of a reach (m), and from what height above
## the feet the reach is counted.
const PACKED_SIZE: int = 24
const PLACE_STEP: float = 0.005
const REACH_STEP: float = 0.02
const REACH_FROM: float = 1.2
const KINDS: Array[StringName] = [&"common", &"runner", &"tough"]
## A mirror body takes this many packets' time to come to a new place, so the next packet finds it still on its way;
## farther than `JUMP_DISTANCE` it is put there at once.
const GLIDE_PACKETS: float = 1.6
const JUMP_DISTANCE: float = 2.5
## A body felled by this computer's own shot stands up again when the host still has it standing after this long.
const DOUBT_SECONDS: float = 0.6
## After a jump the body is not solid for a moment, so it cannot throw a player it lands on.
const JUMP_SOFT_SECONDS: float = 0.3

## The id of this zombie in `FinaleState`.
var zombie_id: int = 0
var kind: StringName = &"common"
var appearance: CharacterAppearance = null
var config: FinaleConfig = null
var rig: CharacterRig = null
var action: CharacterAction = null
var mode: Mode = Mode.IDLE
## Who it goes for (a `PlayerController`) and that one's survivor id.
var target: Node3D = null
var target_id: int = 0
var speed: float = 0.8
var runner: bool = false
## Decay of the look (0..1) and the seed of its patterns.
var decay: float = 1.0
var look_seed: int = 0
## Where it heard something (a shot) when it has nobody to go for.
var lure: Vector3 = Vector3.INF
var audio: FinaleAudio = null
## Count of warnings/lunges interrupted by a chest or head hit (for tests).
var lunges_broken: int = 0
## When false (e.g. gun-tuning no-grab mode), chases up to `stop_distance` without lunging.
var allow_lunge: bool = true
var stop_distance: float = 0.0
## True on a joined player's computer: no way of its own, no target, no decision; it shows what the host packed.
var mirror: bool = false:
	set(value):
		mirror = value
		if value and _agent != null:
			_make_mirror_body()
## Which of the dead this body is by now (it is used again and again): `NightYard` counts it up.
var life: int = 0
## On a mirror: the health the host last told, less this computer's own hits since.
var shown_health: int = 1

static var _active_zombies: Array = []

var _agent: NavigationAgent3D = null
var _hitboxes: Array[Area3D] = []
var _mode_left: float = 0.0
var _push: Vector3 = Vector3.ZERO
var _push_decel: float = 3.5
var _yaw: float = 0.0
var _yaw_kick_left: float = 0.0
var _yaw_kick_rate: float = 0.0
var _repath_left: float = 0.0
var _fall_direction: Vector3 = Vector3.FORWARD
var _fall: float = 0.0
var _fall_duration: float = FALL_SECONDS
var _fall_style: int = CharacterAction.FallStyle.BACK
var _settle_left: float = 0.0
var _hold_offset: Vector3 = Vector3.ZERO
var _victim: Node3D = null
var _groan_left: float = 0.0
var _voice_pitch: float = 1.0
var _pitch_mult: float = 1.0
var _last_voice: StringName = &""
var _voice_player: AudioStreamPlayer3D = null
var _voice_stream: AudioStream = null
var _safe_velocity: Vector3 = Vector3.ZERO
var _has_safe: bool = false
var _avoid_on: bool = true
var _stuck_timer: float = 0.0
var _stuck_origin: Vector3 = Vector3.ZERO
var _sidestep_left: float = 0.0
var _sidestep_dir: Vector3 = Vector3.ZERO
var _crippled: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
# The mirror's part: where the body glides to and what it was last told.
var _glide_to: Vector3 = Vector3.ZERO
var _glide_yaw: float = 0.0
var _glide_left: float = 0.0
var _packet_gap: float = 0.05
var _since_packet: float = 0.0
var _reach_to: Vector3 = Vector3.ZERO
var _shown_speed: float = 0.0
var _doubt_left: float = 0.0
var _flinch_left: float = 0.0
var _soft_left: float = 0.0
var _fall_blend: float = 0.0


func _enter_tree() -> void:
	if not mirror and is_active() and not _active_zombies.has(self):
		_active_zombies.append(self)


func _exit_tree() -> void:
	_active_zombies.erase(self)


func _ready() -> void:
	_rng.seed = look_seed + 17
	# From the seed itself, not from `_rng`: the body's other random choices stay what they were.
	_voice_pitch = lerpf(VOICE_PITCH_MIN, VOICE_PITCH_MAX, float(posmod(look_seed * 7919, 1000)) / 999.0)
	collision_layer = FinaleArena.PHYSICS_ZOMBIE
	collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_ZOMBIE
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.name = "Body"
	shape.shape = capsule
	shape.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
	add_child(shape)
	rig = CharacterRig.new()
	rig.name = "Character"
	rig.appearance = appearance if appearance != null else CharacterAppearance.new()
	rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
	rig.auto_blink_enabled = false
	add_child(rig)
	ClubhouseRoom.mark_dynamic(rig)
	CharacterZombie.apply(rig, decay, look_seed)
	action = rig.action()
	if action != null:
		action.quirk = 1.0 if _rng.randf() < 0.5 else -1.0
		action.shamble = 0.65
	rig.set_expression(CharacterRig.ExpressionState.SHOCK)
	rig.set_eye_tracking_enabled(false)
	# Disable drawstring/hood spring physics on zombie crowds to preserve CPU headroom.
	if rig.get_spring_simulator() != null:
		rig.get_spring_simulator().active = false
	_build_hitboxes()
	_agent = NavigationAgent3D.new()
	_agent.name = "Agent"
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.5
	_agent.radius = 0.34
	_agent.height = BODY_HEIGHT
	_agent.avoidance_enabled = true
	_agent.neighbor_distance = 2.2
	_agent.max_neighbors = 4
	_agent.time_horizon_agents = 0.5
	_agent.max_speed = 5.5
	_agent.velocity_computed.connect(_on_velocity_computed)
	add_child(_agent)
	_groan_left = _rng.randf_range(1.0, 6.0)
	if mirror:
		_make_mirror_body()


## Puts the zombie on a floor point, looking along `facing`.
func place(point: Vector3, facing: Vector3) -> void:
	global_position = point
	velocity = Vector3.ZERO
	_yaw = atan2(facing.x, facing.z)
	rotation = Vector3(0.0, _yaw, 0.0)
	_stuck_origin = point
	_stuck_timer = 0.0


## Configures kind visuals, voice pitch, and speed (`&"common"`, `&"runner"`, or `&"tough"`).
func apply_kind(new_kind: StringName) -> void:
	var cfg: FinaleConfig = config if config != null else FinaleConfig.new()
	kind = &"common" if new_kind == &"shambler" else new_kind
	runner = kind == &"runner"
	match kind:
		&"runner":
			if rig != null:
				rig.scale = Vector3.ONE * 0.96
			_pitch_mult = 1.16
			speed = cfg.runner_speed * _rng.randf_range(0.96, 1.04)
		&"tough":
			if rig != null:
				rig.scale = Vector3.ONE * 1.13
			_pitch_mult = 0.78
			speed = _rng.randf_range(cfg.tough_speed_min, cfg.tough_speed_max)
		_:
			kind = &"common"
			if rig != null:
				rig.scale = Vector3.ONE
			_pitch_mult = 1.0
			speed = _rng.randf_range(cfg.shamble_speed_min, cfg.shamble_speed_max)


func is_down() -> bool:
	return mode == Mode.DOWN


func is_active() -> bool:
	return mode != Mode.DOWN and mode != Mode.RISE


func is_holding() -> bool:
	return mode == Mode.HOLD


## Goes after a survivor (a `PlayerController`). Records the target even while rising so it chases as soon as it stands.
func hunt(target_node: Node3D, survivor_id: int) -> void:
	if mirror or mode == Mode.DOWN or mode == Mode.HOLD or mode == Mode.FEED:
		return
	target = target_node
	target_id = survivor_id
	if mode == Mode.IDLE:
		_set_mode(Mode.CHASE)


## Goes where it heard something, when it has nobody.
func hear(point: Vector3) -> void:
	if not mirror and is_active() and target == null:
		lure = point
		if mode == Mode.IDLE:
			_set_mode(Mode.CHASE)


## The middle of the chest and the head in the world (where the friends aim).
func chest_point() -> Vector3:
	return _bone_world("Chest", Vector3.UP * 1.25)


func head_point() -> Vector3:
	return _bone_world("Head", Vector3.UP * 1.55) + Vector3.UP * 0.07


func fall_progress() -> float:
	return _fall


func fall_style() -> int:
	return _fall_style


func hitbox_rids() -> Array[RID]:
	var rids: Array[RID] = []
	for area: Area3D in _hitboxes:
		if is_instance_valid(area):
			rids.append(area.get_rid())
	return rids


## Cuts off this zombie's voice immediately if its pooled player is still playing its clip.
func stop_voice() -> void:
	if _voice_player != null and is_instance_valid(_voice_player) and _voice_player.playing and _voice_player.stream == _voice_stream:
		_voice_player.stop()
	_voice_player = null
	_voice_stream = null


## A hit that `FinaleState` or `NightYard` has already counted: the body's answer. `direction` is the way the bullet travelled.
func take_hit(part: StringName, point: Vector3, normal: Vector3, direction: Vector3, killed: bool, bone_name: String = "", point_blank: bool = false) -> void:
	if not is_active():
		return
	if mirror:
		_mirror_hit(part, point, normal, direction, killed, bone_name, point_blank)
		return
	var cfg: FinaleConfig = config if config != null else FinaleConfig.new()
	var head: bool = part == FinaleState.PART_HEAD
	var resolved: Dictionary = _resolve_zone(part, bone_name, point)
	var zone: StringName = resolved["zone"]
	var side_sign: float = float(resolved["side"])
	var table: Dictionary[StringName, Dictionary] = cfg.reaction_table()
	var entry: Dictionary = table.get(zone, table[&"chest"])
	if rig != null and not (killed and head):
		CharacterWounds.add(rig, point, normal, CharacterWounds.Kind.CUT if part == FinaleState.PART_HATCHET else CharacterWounds.Kind.BULLET)
	if action != null:
		action.react_part(zone, direction, side_sign, 1.25 if point_blank else 1.0)
	if killed:
		stop_voice()
		if head and rig != null:
			rig.set_head_gone(true)
		elif not head and _rng.randf() < DEATH_CRY_CHANCE:
			_voice(VOICE_DEATH, -2.0)
		die(direction, head)
		return
	# Non-lethal hit: blood spray is fired here for legacy callers; `FightFeedback` fires its own richer burst when wired.
	if _rng.randf() < HIT_CRY_CHANCE:
		_voice(VOICE_HIT, -1.0)
		_groan_left = maxf(_groan_left, 1.5)
	var flat_dir: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat_dir.length() < 0.001:
		flat_dir = -global_basis.z
	flat_dir = flat_dir.normalized()
	var dist: float = float(entry["distance_m"]) * (1.22 if point_blank else 1.0)
	var duration: float = maxf(float(entry["duration_s"]), 0.08)
	_push = flat_dir * (2.0 * dist / duration)
	_push_decel = 2.0 * dist / (duration * duration)
	if zone == &"shoulder":
		var yaw_rad: float = deg_to_rad(float(entry["yaw_deg"])) * side_sign
		_yaw_kick_left = 0.22
		_yaw_kick_rate = yaw_rad / 0.22
	elif zone == &"leg" and not _crippled:
		_crippled = true
		runner = false
		speed = maxf(speed * 0.60, 0.55)
	if part == FinaleState.PART_LIMB:
		# A limb hit does NOT interrupt a lunge warning, active lunge, or hold (plan_finale_arkada, F2).
		if mode == Mode.HOLD or mode == Mode.WARN or mode == Mode.LUNGE:
			return
		_set_mode(Mode.STAGGER, duration)
		return
	if mode == Mode.WARN or mode == Mode.LUNGE:
		lunges_broken += 1
	_set_mode(Mode.STAGGER, duration)


func _resolve_zone(part: StringName, bone_name: String, world_point: Vector3) -> Dictionary:
	if part == FinaleState.PART_HEAD:
		return {"zone": &"head", "side": 0.0}
	if not bone_name.is_empty() and HIT_BOXES.has(bone_name):
		var cfg_row: Array = HIT_BOXES[bone_name]
		var z: StringName = cfg_row[3]
		var s: float = float(cfg_row[4])
		if bone_name == "Chest":
			var local_x: float = (global_transform.affine_inverse() * world_point).x
			if absf(local_x) > 0.115:
				return {"zone": &"shoulder", "side": signf(local_x)}
		return {"zone": z, "side": s}
	if part == FinaleState.PART_LIMB:
		var local_pt: Vector3 = global_transform.affine_inverse() * world_point
		return {"zone": &"leg" if local_pt.y < 0.85 else &"shoulder", "side": 1.0 if local_pt.x >= 0.0 else -1.0}
	return {"zone": &"chest", "side": 0.0}


## Takes hold of `victim` (the state said yes): stands in front of them, `distance` away, and bites.
func hold(victim: Node3D, distance: float = HOLD_DISTANCE) -> void:
	if mirror:
		return
	_victim = victim
	var away: Vector3 = global_position - victim.global_position
	away.y = 0.0
	_hold_offset = (away.normalized() if away.length() > 0.05 else -victim.global_basis.z) * distance
	_set_mode(Mode.HOLD)


## The one it held is free (shoved off, or the zombie was hit): it stumbles back.
func let_go(shoved: bool) -> void:
	_victim = null
	if mirror or (mode != Mode.HOLD and mode != Mode.FEED):
		return
	if shoved:
		_push = _hold_offset.normalized() * 2.2
		_push_decel = 3.6
		_set_mode(Mode.STAGGER, 0.85)
	else:
		_set_mode(Mode.RECOVER, 0.5)


## Brief physical jolt back while holding a struggling victim so every mash feels tactile.
func shove_jolt() -> void:
	if mirror:
		if mode == Mode.HOLD and action != null:
			action.impulse(-global_basis.z, 0.85, false)
		return
	if mode != Mode.HOLD or _victim == null or not is_instance_valid(_victim):
		return
	var away: Vector3 = _hold_offset.normalized() if _hold_offset.length() > 0.05 else -global_basis.z
	var old_mask: int = collision_mask
	collision_mask = ClubhouseRoom.PHYSICS_WORLD
	move_and_collide(away * 0.07)
	collision_mask = old_mask
	if action != null:
		action.impulse(away, 0.85, false)


## Heavy shove / pistol-whip impact from `from_pos`: interrupts lunges/holds and blasts the zombie backward.
func knockback_shove(from_pos: Vector3, push_distance: float = 1.55, stagger_seconds: float = 0.90) -> bool:
	if not is_active():
		return false
	var broke_lunge: bool = mode == Mode.WARN or mode == Mode.LUNGE
	if mirror:
		# The look of it at once; how far it flies is the host's to say.
		var from_me: Vector3 = Vector3(global_position.x - from_pos.x, 0.0, global_position.z - from_pos.z)
		_flinch(&"chest", from_me.normalized() if from_me.length() > 0.01 else -global_basis.z, 0.0, 1.35)
		_voice(VOICE_HIT, 0.5)
		return broke_lunge
	if broke_lunge:
		lunges_broken += 1
	_victim = null
	var away: Vector3 = Vector3(global_position.x - from_pos.x, 0.0, global_position.z - from_pos.z)
	away = away.normalized() if away.length() > 0.01 else -global_basis.z
	var duration: float = maxf(stagger_seconds, 0.2)
	_push = away * (2.0 * push_distance / duration)
	_push_decel = 2.0 * push_distance / (duration * duration)
	if action != null:
		action.react_part(&"chest", away, 0.0, 1.35)
	_voice(VOICE_HIT, 0.5)
	_set_mode(Mode.STAGGER, duration)
	return broke_lunge


## The one it held died: it stays over them a while, then goes for someone else.
func feed() -> void:
	if not mirror and mode == Mode.HOLD:
		_set_mode(Mode.FEED, _rng.randf_range(3.0, 6.0))


## Falls dead towards `direction` (world). `head_kill` picks the fast drop and short throw.
func die(direction: Vector3, head_kill: bool = false, spawn_stain: bool = true) -> void:
	if mode == Mode.DOWN:
		return
	stop_voice()
	var cfg: FinaleConfig = config if config != null else FinaleConfig.new()
	_victim = null
	var flat_dir: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat_dir.length() < 0.001:
		flat_dir = -global_basis.z
	flat_dir = flat_dir.normalized()
	_fall_direction = flat_dir
	_fall = 0.0
	_settle_left = 0.25
	_yaw_kick_left = 0.0
	var local_dir: Vector3 = global_basis.inverse() * flat_dir
	var throw_m: float = cfg.kill_throw_body_m
	if head_kill:
		_fall_style = CharacterAction.FallStyle.DROP
		_fall_duration = maxf(cfg.fall_head_seconds, 0.08)
		throw_m = cfg.kill_throw_head_m
	else:
		_fall_duration = maxf(cfg.fall_body_seconds, 0.08)
		if local_dir.z < -0.35:
			_fall_style = CharacterAction.FallStyle.BACK
		elif local_dir.z > 0.35:
			_fall_style = CharacterAction.FallStyle.FACE
		elif local_dir.x >= 0.0:
			_fall_style = CharacterAction.FallStyle.SIDE_LEFT
		else:
			_fall_style = CharacterAction.FallStyle.SIDE_RIGHT
	_push = flat_dir * (2.0 * throw_m / _fall_duration)
	_push_decel = 2.0 * throw_m / (_fall_duration * _fall_duration)
	_set_mode(Mode.DOWN)
	_doubt_left = DOUBT_SECONDS
	_active_zombies.erase(self)
	collision_layer = 0
	collision_mask = ClubhouseRoom.PHYSICS_WORLD
	for area: Area3D in _hitboxes:
		area.collision_layer = 0
	_agent.avoidance_enabled = false
	if action != null:
		action.shamble = 0.0
		action.reach = 0.0
		action.warn = 0.0
		action.bite = 0.0
		action.slack = 1.0
	if audio != null:
		audio.play_at(&"body_fall", global_position, -4.0, _rng.randf_range(0.9, 1.1))
	rig.set_animation_speed(1.0)
	rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.25)
	if spawn_stain:
		CharacterWounds.stain(get_parent(), global_position + flat_dir * (throw_m * 0.75 + 0.25), _rng.randf_range(0.75, 1.15), cfg.max_blood_stains)
	fell.emit(self)


## Sends a zombie flying off the bumper of a speeding car (used in the escape cutscene).
func launch_by_car(direction: Vector3, launch_speed: float = 13.5) -> void:
	if mirror or mode == Mode.DOWN:
		return
	var flat_dir: Vector3 = Vector3(direction.x, 0.0, direction.z)
	flat_dir = flat_dir.normalized() if flat_dir.length() > 0.01 else Vector3.RIGHT
	die(flat_dir, false)
	_fall_duration = 0.28
	_push = flat_dir * launch_speed
	_push_decel = launch_speed * 1.45
	velocity.y = 3.8
	_yaw_kick_left = 0.45
	_yaw_kick_rate = 9.0 if (_rng.randf() < 0.5) else -9.0


## Starts lying where a friend fell and gets up as one of the dead, turning over `RISE_SECONDS`.
func rise(fall_direction: Vector3) -> void:
	set_physics_process(true)
	_fall_direction = fall_direction
	_fall_style = CharacterAction.FallStyle.BACK
	_fall_duration = FALL_SECONDS
	_fall = 1.0
	_push = Vector3.ZERO
	decay = 0.0
	if rig != null:
		rig.set_head_gone(false)
		rig.set_animation_speed(1.0)
		CharacterZombie.apply(rig, 0.0, look_seed)
	if action != null:
		action.active = true
		action.slack = 1.0
		action.shamble = 0.0
		action.snap()
	_apply_fall()
	_set_mode(Mode.RISE, RISE_SECONDS)


## Ready to be used again for a new zombie (the director's pool).
func recycle() -> void:
	set_physics_process(true)
	stop_voice()
	mode = Mode.IDLE
	target = null
	target_id = 0
	_victim = null
	lure = Vector3.INF
	_fall = 0.0
	_fall_style = CharacterAction.FallStyle.BACK
	_fall_duration = FALL_SECONDS
	_push = Vector3.ZERO
	_push_decel = 3.5
	_yaw_kick_left = 0.0
	_settle_left = 0.0
	_repath_left = float(zombie_id % 7) * 0.06
	_stuck_timer = 0.0
	_sidestep_left = 0.0
	_crippled = false
	_has_safe = false
	if not mirror and is_inside_tree() and not _active_zombies.has(self):
		_active_zombies.append(self)
	kind = &"common"
	runner = false
	allow_lunge = true
	stop_distance = 0.0
	_pitch_mult = 1.0
	if rig != null:
		rig.scale = Vector3.ONE
		rig.set_head_gone(false)
		rig.set_animation_speed(1.0)
	_apply_fall()
	collision_layer = FinaleArena.PHYSICS_ZOMBIE
	collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY | ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_ZOMBIE
	for area: Area3D in _hitboxes:
		area.collision_layer = FinaleArena.PHYSICS_HITBOX
	_agent.avoidance_enabled = true
	_avoid_on = true
	if action != null:
		action.active = true
		action.slack = 0.0
		action.warn = 0.0
		action.reach = 0.0
		action.bite = 0.0
		action.shamble = 0.65
		action.snap()
	if mirror:
		_make_mirror_body()


func _set_mode(new_mode: Mode, seconds: float = 0.0) -> void:
	mode = new_mode
	_mode_left = seconds
	if action == null:
		return
	action.reach = 1.0 if new_mode == Mode.LUNGE or new_mode == Mode.HOLD else 0.0
	action.warn = 1.0 if new_mode == Mode.WARN else 0.0
	action.bite = 0.0
	action.shamble = 0.0 if new_mode == Mode.DOWN or new_mode == Mode.RISE else (0.35 if new_mode == Mode.HOLD else 0.85)


func _physics_process(delta: float) -> void:
	_mode_left -= delta
	if mirror:
		_mirror_step(delta)
		return
	var wish: Vector3 = Vector3.ZERO
	if _yaw_kick_left > 0.0:
		var step: float = minf(delta, _yaw_kick_left)
		_yaw_kick_left -= step
		_yaw += _yaw_kick_rate * step
		rotation = Vector3(0.0, _yaw, 0.0)
	match mode:
		Mode.IDLE:
			pass
		Mode.CHASE:
			wish = _chase(delta)
		Mode.WARN:
			wish = _warn()
		Mode.LUNGE:
			wish = _lunge()
		Mode.RECOVER:
			if _mode_left <= 0.0:
				_set_mode(Mode.CHASE)
		Mode.STAGGER:
			wish = _push
			_push = _push.move_toward(Vector3.ZERO, _push_decel * delta)
			if _mode_left <= 0.0:
				_set_mode(Mode.CHASE)
		Mode.HOLD:
			_holding(delta)
			return
		Mode.FEED:
			if action != null:
				action.bite = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
				action.bite_point = global_position + global_basis.z * 0.6 + Vector3.UP * 0.4
			if _mode_left <= 0.0:
				target = null
				_set_mode(Mode.CHASE)
		Mode.DOWN:
			if _fall < 1.0:
				_fall = minf(_fall + delta / maxf(_fall_duration, 0.08), 1.0)
				_apply_fall()
			wish = _push
			_push = _push.move_toward(Vector3.ZERO, _push_decel * delta)
			if _fall >= 1.0 and _push.length_squared() <= 0.0004 and is_on_floor():
				_settle_left -= delta
				if _settle_left <= 0.0:
					if rig != null:
						rig.set_animation_speed(0.0)
					if action != null:
						action.active = false
					set_physics_process(false)
					return
		Mode.RISE:
			_rise_look()
			if _mode_left <= 0.0:
				var saved_target: Node3D = target
				var saved_target_id: int = target_id
				var saved_lunge: bool = allow_lunge
				var saved_stop: float = stop_distance
				var saved_kind: StringName = kind
				var saved_speed: float = speed
				decay = 1.0
				recycle()
				apply_kind(saved_kind)
				if saved_speed > 0.1:
					speed = saved_speed
				allow_lunge = saved_lunge
				stop_distance = saved_stop
				target = saved_target
				target_id = saved_target_id
				_set_mode(Mode.CHASE)
	_move(wish, delta)
	_groan(delta)


## How far the body has risen and turned by now.
func _rise_look() -> void:
	var progress: float = clampf(1.0 - _mode_left / RISE_SECONDS, 0.0, 1.0)
	_fall = 1.0 - smoothstep(0.35, 1.0, progress)
	_apply_fall()
	CharacterZombie.apply(rig, smoothstep(0.0, 0.7, progress), look_seed)
	if action != null:
		action.slack = 1.0 - smoothstep(0.3, 0.8, progress)
		action.shamble = smoothstep(0.6, 1.0, progress) * 0.85


func _chase(delta: float) -> Vector3:
	var goal: Vector3 = Vector3.INF
	if target != null and is_instance_valid(target):
		goal = target.global_position
	elif lure != Vector3.INF:
		goal = lure
		if Vector2(goal.x - global_position.x, goal.z - global_position.z).length() < 1.5:
			lure = Vector3.INF
	if goal == Vector3.INF:
		return Vector3.ZERO
	var flat: Vector3 = Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
	var dist: float = flat.length()
	var want_avoid: bool = dist < 16.0
	if want_avoid != _avoid_on:
		_avoid_on = want_avoid
		_agent.avoidance_enabled = want_avoid
		_has_safe = false
	if target != null and stop_distance > 0.0 and dist <= stop_distance:
		if action != null:
			action.reach = 1.0
			action.reach_point = goal + Vector3.UP * 1.3
		return Vector3.ZERO
	if target != null and allow_lunge and dist < config.lunge_distance and absf(goal.y - global_position.y) < 1.1:
		var warn_s: float = maxf(config.lunge_warning_seconds, 0.0)
		if warn_s > 0.01:
			_set_mode(Mode.WARN, warn_s)
			_voice(VOICE_SNARL, 1.0)
			_groan_left = maxf(_groan_left, 1.6)
			return flat.normalized() * (speed * 0.2) if dist > 0.01 else Vector3.ZERO
		_set_mode(Mode.LUNGE, config.lunge_seconds)
		_voice(VOICE_ATTACK, 0.0)
		_groan_left = maxf(_groan_left, 1.5)
		return flat.normalized() * config.lunge_speed if dist > 0.01 else Vector3.ZERO
	if action != null and stop_distance > 0.0:
		action.reach = 1.0 if dist < stop_distance + 0.6 else 0.0
		action.reach_point = goal + Vector3.UP * 1.3
	_repath_left -= delta
	if _repath_left <= 0.0:
		_repath_left = 0.25 if dist < 8.0 else (0.50 if dist < 18.0 else 0.90)
		_agent.target_position = goal
	# Anti-stuck recovery: if little flat progress over 1.2 s, repath and sidestep slightly around obstacles.
	if dist > maxf(stop_distance + 0.2, 1.2):
		_stuck_timer += delta
		if _stuck_timer >= 1.2:
			var moved: float = Vector2(global_position.x - _stuck_origin.x, global_position.z - _stuck_origin.z).length()
			if moved < 0.35:
				_repath_left = 0.0
				_sidestep_left = 0.45
				var perp: Vector3 = Vector3(-flat.z, 0.0, flat.x)
				_sidestep_dir = perp.normalized() * (1.0 if (zombie_id % 2 == 0) else -1.0) if perp.length() > 0.01 else Vector3.RIGHT
			_stuck_timer = 0.0
			_stuck_origin = global_position
	else:
		_stuck_timer = 0.0
		_stuck_origin = global_position
	var step: Vector3 = flat
	if dist >= 3.2:
		var next: Vector3 = _agent.get_next_path_position() if not _agent.is_navigation_finished() else goal
		step = Vector3(next.x - global_position.x, 0.0, next.z - global_position.z)
		if step.length() < 0.05:
			step = flat
	var dir: Vector3 = step.normalized() if step.length() > 0.01 else Vector3.ZERO
	if _sidestep_left > 0.0:
		_sidestep_left = maxf(_sidestep_left - delta, 0.0)
		dir = (dir * 0.5 + _sidestep_dir * 0.85).normalized()
	return dir * speed


func _warn() -> Vector3:
	if target == null or not is_instance_valid(target):
		_set_mode(Mode.RECOVER, 0.3)
		return Vector3.ZERO
	var flat: Vector3 = Vector3(target.global_position.x - global_position.x, 0.0, target.global_position.z - global_position.z)
	if action != null:
		action.warn = 1.0
		action.reach_point = target.global_position + Vector3.UP * 1.4
	if _mode_left <= 0.0:
		_set_mode(Mode.LUNGE, config.lunge_seconds)
		_voice(VOICE_ATTACK, 0.5)
		_groan_left = maxf(_groan_left, 1.5)
		return flat.normalized() * config.lunge_speed if flat.length() > 0.01 else Vector3.ZERO
	return flat.normalized() * (speed * 0.25) if flat.length() > 0.5 else Vector3.ZERO


func _lunge() -> Vector3:
	if target == null or not is_instance_valid(target):
		_set_mode(Mode.RECOVER, 0.4)
		return Vector3.ZERO
	var flat: Vector3 = Vector3(target.global_position.x - global_position.x, 0.0, target.global_position.z - global_position.z)
	if action != null:
		action.reach_point = target.global_position + Vector3.UP * 1.3
	if _mode_left <= 0.0:
		_set_mode(Mode.RECOVER, 0.7)
		return Vector3.ZERO
	return flat.normalized() * config.lunge_speed if flat.length() > 0.4 else Vector3.ZERO


## Where the lunge stands now: near enough to take hold of its target?
func in_grab_reach() -> bool:
	if mode != Mode.LUNGE or target == null or not is_instance_valid(target):
		return false
	var flat: Vector3 = Vector3(target.global_position.x - global_position.x, 0.0, target.global_position.z - global_position.z)
	return flat.length() <= config.grab_reach


func _holding(_delta: float) -> void:
	if _victim == null or not is_instance_valid(_victim):
		_set_mode(Mode.RECOVER, 0.5)
		return
	var desired: Vector3 = _victim.global_position + _hold_offset
	var step: Vector3 = (desired - global_position) * 0.25
	step.y = desired.y - global_position.y
	var old_mask: int = collision_mask
	collision_mask = ClubhouseRoom.PHYSICS_WORLD
	move_and_collide(step)
	collision_mask = old_mask
	# Enforce minimum horizontal standoff so the grabbing body never clips into the victim's torso or camera.
	var rel: Vector3 = Vector3(global_position.x - _victim.global_position.x, 0.0, global_position.z - _victim.global_position.z)
	var min_dist: float = maxf(_hold_offset.length() - 0.05, 0.62)
	if rel.length() < min_dist:
		var push_dir: Vector3 = rel.normalized() if rel.length() > 0.01 else (_hold_offset.normalized() if _hold_offset.length() > 0.01 else Vector3.BACK)
		collision_mask = ClubhouseRoom.PHYSICS_WORLD
		move_and_collide(push_dir * (min_dist - rel.length()))
		collision_mask = old_mask
	var look: Vector3 = _victim.global_position - global_position
	_yaw = lerp_angle(_yaw, atan2(look.x, look.z), 0.3)
	rotation = Vector3(0.0, _yaw, 0.0)
	velocity = Vector3.ZERO
	if action != null:
		var neck: Vector3 = _victim.global_position + Vector3.UP * 1.42
		action.reach_point = _victim.global_position + Vector3.UP * 1.28
		action.bite_point = neck
	_groan(get_physics_process_delta_time())


## A bite lands now: the head goes in.
func bite_now() -> void:
	if action == null:
		return
	action.bite = 1.0
	var tween: Tween = create_tween()
	tween.tween_interval(0.35)
	tween.tween_callback(_relax_bite)


func _relax_bite() -> void:
	if action != null and mode == Mode.HOLD:
		action.bite = 0.25


func _move(wish: Vector3, delta: float) -> void:
	if mode == Mode.DOWN or mode == Mode.RISE:
		var vert_down: float = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		velocity = Vector3(wish.x, vert_down, wish.z)
		move_and_slide()
		return
	var horizontal: Vector3 = wish
	if _agent.avoidance_enabled and mode == Mode.CHASE:
		_agent.velocity = wish
		if _has_safe:
			horizontal = _safe_velocity
	if mode == Mode.CHASE or mode == Mode.WARN or mode == Mode.LUNGE or mode == Mode.RECOVER:
		var sep: Vector3 = _crowd_separation()
		if sep.length_squared() > 0.0001:
			horizontal += sep * (0.5 if mode == Mode.LUNGE else 1.0)
	var vertical: float = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	velocity = Vector3(horizontal.x, vertical, horizontal.z)
	move_and_slide()
	var flat_speed: float = Vector2(velocity.x, velocity.z).length()
	var facing: Vector3 = wish if wish.length() > 0.05 else Vector3.ZERO
	if mode == Mode.STAGGER:
		facing = Vector3.ZERO
	elif target != null and is_instance_valid(target) and (mode == Mode.LUNGE or mode == Mode.WARN or flat_speed < 0.2):
		facing = target.global_position - global_position
	if facing.length() > 0.05:
		_yaw = lerp_angle(_yaw, atan2(facing.x, facing.z), 1.0 - exp(-TURN_RATE * delta))
		rotation = Vector3(0.0, _yaw, 0.0)
	_walk_look(flat_speed)


## The walk or the standing clip for the speed over the ground.
func _walk_look(flat_speed: float) -> void:
	if flat_speed > 0.2:
		if rig.get_current_anim() != CharacterRig.ANIM_WALK_LOOP:
			rig.play_anim(CharacterRig.ANIM_WALK_LOOP, 0.25)
		rig.set_animation_speed(clampf(flat_speed / (PlayerController.WALK_CLIP_SPEED * rig.stride_scale()), 0.4, 2.2))
	elif rig.get_current_anim() != CharacterRig.ANIM_IDLE_STAND:
		rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.3)
		rig.set_animation_speed(0.7)


func _on_velocity_computed(safe: Vector3) -> void:
	_safe_velocity = safe
	_has_safe = true


## Soft personal-space push away from other active zombies so crowds fan out instead of stacking into one silhouette.
func _crowd_separation() -> Vector3:
	var push: Vector3 = Vector3.ZERO
	var me: Vector3 = global_position
	var r2: float = SEPARATION_RADIUS * SEPARATION_RADIUS
	for i: int in range(_active_zombies.size() - 1, -1, -1):
		var entry: Variant = _active_zombies[i]
		if not is_instance_valid(entry):
			_active_zombies.remove_at(i)
			continue
		var other: ZombieActor = entry as ZombieActor
		if other == null or not other.is_inside_tree():
			_active_zombies.remove_at(i)
			continue
		if other == self or not other.visible or not other.is_active():
			continue
		var dx: float = me.x - other.global_position.x
		var dz: float = me.z - other.global_position.z
		var d2: float = dx * dx + dz * dz
		if d2 >= r2:
			continue
		var dist: float = sqrt(d2)
		var weight: float = 1.0 - dist / SEPARATION_RADIUS
		if dist > 0.01:
			push.x += (dx / dist) * weight
			push.z += (dz / dist) * weight
		else:
			var angle: float = float(posmod(zombie_id * 137, 360)) * PI / 180.0
			push.x += cos(angle)
			push.z += sin(angle)
	return push.limit_length(1.0) * SEPARATION_STRENGTH


func _groan(delta: float) -> void:
	_groan_left -= delta
	if _groan_left > 0.0 or audio == null:
		return
	_groan_left = _rng.randf_range(3.0, 8.0) if mode != Mode.HOLD else _rng.randf_range(1.2, 2.2)
	_voice(VOICE_ATTACK if mode == Mode.HOLD else VOICE_IDLE, -2.0)


## One of `sounds` from this body's mouth, in its own pitch; never the same one twice in a row.
func _voice(sounds: Array[StringName], volume_db: float) -> void:
	if audio == null or sounds.is_empty():
		return
	var index: int = _rng.randi_range(0, sounds.size() - 1)
	if sounds[index] == _last_voice:
		index = (index + 1) % sounds.size()
	_last_voice = sounds[index]
	var player: AudioStreamPlayer3D = audio.play_at(_last_voice, global_position + Vector3.UP * 1.5, volume_db, _voice_pitch * _pitch_mult * _rng.randf_range(0.96, 1.04))
	if player != null:
		_voice_player = player
		_voice_stream = player.stream


func _apply_fall() -> void:
	if rig == null:
		return
	var local_direction: Vector3 = global_basis.inverse() * _fall_direction
	var lying: Transform3D = CharacterAction.fall_transform(Transform3D.IDENTITY, local_direction, _fall, _fall_style)
	rig.transform = lying if _fall_blend <= 0.0 else rig.transform.interpolate_with(lying, 1.0 - _fall_blend)


# --------------------------------------------------------------------------------------------
# The same body on another player's computer
# --------------------------------------------------------------------------------------------

## The body as `PACKED_SIZE` bytes at `at`. `code` names it (`NightYard`), `health` is what the state gives it.
func pack_into(data: PackedByteArray, at: int, code: int, health: int) -> void:
	var fall_angle: float = atan2(_fall_direction.x, _fall_direction.z)
	var progress: float = clampf(1.0 - _mode_left / RISE_SECONDS, 0.0, 1.0) if mode == Mode.RISE else _fall
	data.encode_u16(at, code)
	data.encode_u16(at + 2, zombie_id & 0xffff)
	data.encode_u8(at + 4, life & 0xff)
	data.encode_u8(at + 5, int(mode) | (maxi(KINDS.find(kind), 0) << 4) | (0x40 if rig != null and rig.is_head_gone() else 0))
	data.encode_s16(at + 6, _packed(global_position.x / PLACE_STEP, 32767))
	data.encode_s16(at + 8, _packed(global_position.y / PLACE_STEP, 32767))
	data.encode_s16(at + 10, _packed(global_position.z / PLACE_STEP, 32767))
	data.encode_u16(at + 12, roundi(fposmod(_yaw, TAU) / TAU * 65536.0) & 0xffff)
	data.encode_u8(at + 14, roundi(fposmod(fall_angle, TAU) / TAU * 256.0) & 0xff)
	data.encode_u8(at + 15, roundi(progress * 255.0))
	data.encode_u8(at + 16, _fall_style)
	data.encode_u8(at + 22, clampi(health, 0, 255))
	if action == null:
		return
	data.encode_u8(at + 17, roundi(clampf(action.reach, 0.0, 1.0) * 255.0))
	data.encode_u8(at + 18, roundi(clampf(action.warn, 0.0, 1.0) * 15.0) | (roundi(clampf(action.bite, 0.0, 1.0) * 15.0) << 4))
	data.encode_u8(at + 23, roundi(clampf(action.shamble, 0.0, 1.0) * 255.0))
	var reached: Vector3 = (action.reach_point - global_position - Vector3.UP * REACH_FROM) / REACH_STEP
	var longest: float = maxf(absf(reached.x), maxf(absf(reached.y), absf(reached.z)))
	if longest > 127.0:
		reached *= 127.0 / longest          # out of an arm's reach anyway: the way to it is what counts
	data.encode_s8(at + 19, _packed(reached.x, 127))
	data.encode_s8(at + 20, _packed(reached.y, 127))
	data.encode_s8(at + 21, _packed(reached.z, 127))


static func _packed(value: float, limit: int) -> int:
	return clampi(roundi(value), -limit, limit)


## On a mirror: what the host packed at `at`. `fresh`: the body was not in sight until now.
func show_packed(data: PackedByteArray, at: int, fresh: bool) -> void:
	var bits: int = data.decode_u8(at + 5)
	var told: Mode = (bits & 0x0f) as Mode
	var told_kind: StringName = KINDS[mini((bits >> 4) & 3, KINDS.size() - 1)]
	var headless: bool = (bits & 0x40) != 0
	var told_life: int = data.decode_u8(at + 4)
	var place_at: Vector3 = Vector3(float(data.decode_s16(at + 6)), float(data.decode_s16(at + 8)), float(data.decode_s16(at + 10))) * PLACE_STEP
	var facing: float = float(data.decode_u16(at + 12)) / 65536.0 * TAU
	var fall_angle: float = float(data.decode_u8(at + 14)) / 256.0 * TAU
	var falls_to: Vector3 = Vector3(sin(fall_angle), 0.0, cos(fall_angle))
	var progress: float = float(data.decode_u8(at + 15)) / 255.0
	zombie_id = data.decode_u16(at + 2)
	_packet_gap = lerpf(_packet_gap, clampf(_since_packet, 0.02, 0.25), 0.2)
	_since_packet = 0.0
	var as_new: bool = fresh or told_life != (life & 0xff)
	if as_new:
		if told_life != (life & 0xff):
			CharacterWounds.clear(rig)          # it comes again as somebody new
		life = told_life
		recycle()
		apply_kind(told_kind)
		_jump(place_at, facing)
	elif mode == Mode.DOWN and told != Mode.DOWN:
		if _doubt_left > 0.0:
			return          # felled by a shot of this computer the host has not heard of yet
		recycle()
		apply_kind(told_kind)
	elif told_kind != kind:
		apply_kind(told_kind)
	shown_health = data.decode_u8(at + 22)
	if told == Mode.DOWN:
		_show_down(falls_to, data.decode_u8(at + 16), progress, headless, as_new)
	else:
		_show_standing(told, falls_to, progress)
		_show_weights(data, at, place_at)
	if as_new:
		return
	var gap: float = global_position.distance_to(place_at)
	if gap > JUMP_DISTANCE:
		_jump(place_at, facing)
	elif is_physics_processing() or gap > 0.02:
		set_physics_process(true)
		_glide_to = place_at
		_glide_yaw = facing
		_glide_left = _packet_gap * GLIDE_PACKETS


## A world point and direction given on a bone, so they fit this body wherever another computer has it.
func to_bone(part: StringName, bone_name: String, point: Vector3, normal: Vector3) -> Array[Vector3]:
	var back: Transform3D = _bone_transform(part, bone_name).affine_inverse()
	return [back * point, back.basis * normal]


func from_bone(part: StringName, bone_name: String, point: Vector3, normal: Vector3) -> Array[Vector3]:
	var bone: Transform3D = _bone_transform(part, bone_name)
	return [bone * point, (bone.basis * normal).normalized()]


func _bone_transform(part: StringName, bone_name: String) -> Transform3D:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	var wanted: String = bone_name if not bone_name.is_empty() else ("Head" if part == FinaleState.PART_HEAD else "Chest")
	var bone: int = skel.find_bone(wanted) if skel != null else -1
	return (skel.global_transform * skel.get_bone_global_pose(bone)).orthonormalized() if bone >= 0 else global_transform


## What a mirror's body lacks: a way of its own and anything to bump into but a player.
func _make_mirror_body() -> void:
	_active_zombies.erase(self)
	_agent.avoidance_enabled = false
	collision_mask = ClubhouseRoom.PHYSICS_PLAYER
	_doubt_left = 0.0
	_fall_blend = 0.0


func _jump(point: Vector3, facing: float) -> void:
	place(point, Vector3(sin(facing), 0.0, cos(facing)))
	_glide_to = point
	_glide_yaw = facing
	_glide_left = 0.0
	_shown_speed = 0.0
	if mode != Mode.DOWN:
		_soft_left = JUMP_SOFT_SECONDS
		collision_layer = 0


func _show_down(direction: Vector3, style: int, progress: float, headless: bool, as_new: bool) -> void:
	if mode != Mode.DOWN:
		if headless:
			stop_voice()
		elif not as_new and _rng.randf() < DEATH_CRY_CHANCE:
			_voice(VOICE_DEATH, -2.0)
		var sound: FinaleAudio = audio
		if as_new:
			audio = null          # it fell long ago: no thud, no new stain
		die(direction, style == CharacterAction.FallStyle.DROP, not as_new)
		audio = sound
	elif style != _fall_style and _fall > 0.02:
		_fall_blend = 1.0          # it fell another way than this computer thought: turn over to it
	if headless and rig != null:
		rig.set_head_gone(true)
	_doubt_left = 0.0
	_fall_style = style
	_fall_direction = direction
	_fall = maxf(_fall, progress)
	_apply_fall()


func _show_standing(told: Mode, falls_to: Vector3, progress: float) -> void:
	if told == Mode.RISE:
		if mode != Mode.RISE:
			rise(falls_to)
		var left: float = RISE_SECONDS * (1.0 - progress)
		if absf(left - _mode_left) > 0.2:
			_mode_left = left
		return
	if mode == Mode.RISE:
		var was: StringName = kind
		decay = 1.0
		CharacterZombie.apply(rig, 1.0, look_seed)
		recycle()
		apply_kind(was)
	if told == mode:
		return
	if told == Mode.WARN:
		_voice(VOICE_SNARL, 1.0)
		_groan_left = maxf(_groan_left, 1.6)
	elif told == Mode.LUNGE:
		_voice(VOICE_ATTACK, 0.5)
		_groan_left = maxf(_groan_left, 1.5)
	elif told == Mode.STAGGER and _flinch_left <= 0.0:
		_flinch(&"chest", -global_basis.z, 0.0, 1.2)          # shoved by somebody else
	_set_mode(told)


func _show_weights(data: PackedByteArray, at: int, place_at: Vector3) -> void:
	if action == null or mode == Mode.RISE:
		return
	var reached: Vector3 = Vector3(float(data.decode_s8(at + 19)), float(data.decode_s8(at + 20)), float(data.decode_s8(at + 21))) * REACH_STEP
	_reach_to = place_at + Vector3.UP * REACH_FROM + reached
	if action.reach <= 0.01 and action.warn <= 0.01:
		action.reach_point = _reach_to
	action.reach = float(data.decode_u8(at + 17)) / 255.0
	action.warn = float(data.decode_u8(at + 18) & 0x0f) / 15.0
	action.bite = float(data.decode_u8(at + 18) >> 4) / 15.0
	action.shamble = float(data.decode_u8(at + 23)) / 255.0


## A hit on a mirror, this computer's own or one the host passed on: everything one sees of it but the way it goes.
func _mirror_hit(part: StringName, point: Vector3, normal: Vector3, direction: Vector3, killed: bool, bone_name: String, point_blank: bool) -> void:
	var head: bool = part == FinaleState.PART_HEAD
	var resolved: Dictionary = _resolve_zone(part, bone_name, point)
	if rig != null and not (killed and head):
		CharacterWounds.add(rig, point, normal, CharacterWounds.Kind.CUT if part == FinaleState.PART_HATCHET else CharacterWounds.Kind.BULLET)
	_flinch(resolved["zone"], direction, float(resolved["side"]), 1.25 if point_blank else 1.0)
	if killed:
		stop_voice()
		if head and rig != null:
			rig.set_head_gone(true)
		elif _rng.randf() < DEATH_CRY_CHANCE:
			_voice(VOICE_DEATH, -2.0)
		die(direction, head)
	elif _rng.randf() < HIT_CRY_CHANCE:
		_voice(VOICE_HIT, -1.0)
		_groan_left = maxf(_groan_left, 1.5)


func _flinch(zone: StringName, direction: Vector3, side: float, strength: float) -> void:
	_flinch_left = 0.35
	if action != null:
		action.react_part(zone, direction, side, strength)


## A mirror's own step: on towards the last shown place, and the moves that go with it.
func _mirror_step(delta: float) -> void:
	_since_packet += delta
	_doubt_left = maxf(_doubt_left - delta, 0.0)
	_flinch_left = maxf(_flinch_left - delta, 0.0)
	if _soft_left > 0.0:
		_soft_left -= delta
		if _soft_left <= 0.0 and mode != Mode.DOWN:
			collision_layer = FinaleArena.PHYSICS_ZOMBIE
	var before: Vector3 = global_position
	if _glide_left > 0.0:
		var share: float = minf(delta / _glide_left, 1.0)
		_glide_left -= delta
		_yaw = lerp_angle(_yaw, _glide_yaw, share)
		rotation = Vector3(0.0, _yaw, 0.0)
		_glide((_glide_to - global_position) * share)
	match mode:
		Mode.DOWN:
			_fall = minf(_fall + delta / maxf(_fall_duration, 0.08), 1.0)
			_fall_blend = maxf(_fall_blend - delta * 5.0, 0.0)
			_apply_fall()
			if _fall >= 1.0 and _fall_blend <= 0.0 and global_position.distance_to(_glide_to) < 0.02:
				_settle_left -= delta
				if _settle_left <= 0.0:
					rig.set_animation_speed(0.0)
					if action != null:
						action.active = false
					set_physics_process(false)
			return
		Mode.RISE:
			_rise_look()
			return
		Mode.FEED:
			if action != null:
				action.bite_point = global_position + global_basis.z * 0.6 + Vector3.UP * 0.4
	var way: Vector3 = global_position - before
	_shown_speed = lerpf(_shown_speed, Vector2(way.x, way.z).length() / maxf(delta, 0.001), 1.0 - exp(-14.0 * delta))
	if mode != Mode.HOLD:
		_walk_look(_shown_speed)
	if action != null:
		action.reach_point = action.reach_point.lerp(_reach_to, 1.0 - exp(-22.0 * delta))
		if mode == Mode.HOLD:
			action.bite_point = action.reach_point + Vector3.UP * 0.14
	_groan(delta)


## One step of the glide. A standing body stops at a player and slides round them, so it never throws them about.
func _glide(step: Vector3) -> void:
	if mode == Mode.HOLD or mode == Mode.DOWN or mode == Mode.RISE:
		global_position += step
		return
	var hit: KinematicCollision3D = move_and_collide(step)
	if hit != null:
		var wall: Vector3 = Vector3(hit.get_normal().x, 0.0, hit.get_normal().z)
		if wall.length() > 0.01:
			move_and_collide(hit.get_remainder().slide(wall.normalized()))


func _bone_world(bone_name: String, fallback: Vector3) -> Vector3:
	var skel: Skeleton3D = rig.get_skeleton() if rig != null else null
	if skel == null:
		return global_position + fallback
	var bone: int = skel.find_bone(bone_name)
	if bone < 0:
		return global_position + fallback
	return skel.global_transform * skel.get_bone_global_pose(bone).origin


func _build_hitboxes() -> void:
	var skel: Skeleton3D = rig.get_skeleton()
	if skel == null:
		return
	for bone_name: String in HIT_BOXES:
		var bone: int = skel.find_bone(bone_name)
		if bone < 0:
			continue
		var cfg: Array = HIT_BOXES[bone_name]
		var holder: BoneAttachment3D = BoneAttachment3D.new()
		holder.name = "Hit_" + bone_name
		holder.bone_idx = bone
		skel.add_child(holder)
		var area: Area3D = Area3D.new()
		area.name = "HitBox"
		area.collision_layer = FinaleArena.PHYSICS_HITBOX
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.set_meta(&"actor", self)
		area.set_meta(&"part", cfg[0])
		area.set_meta(&"bone", bone_name)
		area.set_meta(&"zone", cfg[3])
		area.set_meta(&"side", cfg[4])
		holder.add_child(area)
		var shape: CollisionShape3D = CollisionShape3D.new()
		var radius: float = float(cfg[1])
		var children: PackedInt32Array = skel.get_bone_children(bone)
		var length: float = 0.0
		if float(cfg[2]) > 0.0 and not children.is_empty():
			length = skel.get_bone_global_rest(bone).origin.distance_to(skel.get_bone_global_rest(children[0]).origin) * float(cfg[2])
		if length > radius * 2.0:
			var capsule: CapsuleShape3D = CapsuleShape3D.new()
			capsule.radius = radius
			capsule.height = length + radius
			shape.shape = capsule
			shape.position = Vector3(0.0, length * 0.5, 0.0)
		else:
			var ball: SphereShape3D = SphereShape3D.new()
			ball.radius = radius
			shape.shape = ball
			shape.position = Vector3(0.0, 0.08 if bone_name == "Head" else 0.0, 0.0)
		area.add_child(shape)
		_hitboxes.append(area)
