class_name SurvivorAI
extends Node
## A friend in the finale: drives one `PlayerController` (no view of its own) and the thing in its hand. A friend
## stays near the player, watches the dark, shoots or strikes what comes near, runs to help whoever is held, backs off
## when it is too much, struggles when held, and dies. The pistol friend has few rounds; the hatchet friend must get
## close; the torch friend can only light the dead and shove them off someone.
## Everything that changes the world goes through `ZombieFinale` (shots, blows, shoves) and `FinaleState`.

signal spoke(ai: SurvivorAI, line: String)

enum Role { PISTOL, HATCHET, TORCH }

const THINK_SECONDS: float = 0.2
const TURN_RATE: float = 5.5
const FOLLOW_NEAR: float = 2.4
const FOLLOW_FAR: float = 4.2
const FRIEND_SEPARATION_DIST: float = 1.20
const PLAYER_CLEAR_DIST: float = 1.30
const THREAT_DISTANCE: float = 11.0
const BACK_OFF_DISTANCE: float = 3.2
const HATCHET_REACH: float = 1.35
const SHOVE_REACH: float = 1.15
const SWING_SECONDS: float = 0.42
const SWING_HIT_AT: float = 0.2
const STRUGGLE_SECONDS: float = 0.45
const LINE_GAP_SECONDS: float = 5.0
const TORCH_RANGE: float = 20.0
const TORCH_ANGLE: float = 24.0
const TORCH_ENERGY: float = 7.0
const FALL_SECONDS: float = 0.8
const LINES: Dictionary[String, Array] = {
	"first": ["Ty vole… to je soused?", "Co je to s ním?", "Stůjte! Nehýbejte se!"],
	"rescue": ["Drž se!", "Pusť ho!", "Už jdu!"],
	"held": ["Pomoc! Sundejte ho ze mě!", "Ne… ne, ne!", "Pomozte mi!"],
	"empty": ["Nemám náboje!", "Už nemám čím!"],
	"many": ["Je jich čím dál víc!", "Odkud se berou?!", "Musíme pryč!"],
	"friend_down": ["Ne! %s!", "%s!"],
	"freed": ["Díky… díky.", "To bylo o fous."],
}

var controller: PlayerController = null
var survivor_id: int = 0
var role: Role = Role.PISTOL
var display_name: String = ""
var finale: Node = null
var state: FinaleState = null
var config: FinaleConfig = null
## The thing in the hand (a `FinalePistol`, the hatchet or the torch).
var item: Node3D = null
var torch_light: SpotLight3D = null
## The dead one it faces or goes for now.
var focus: ZombieActor = null
## False while the scene drives the friend itself (the intro inside): it only holds its thing.
var active: bool = false
## Optional rally destination (e.g. patrol car door when the engine starts and everyone boards).
var rally_point: Vector3 = Vector3.INF

var _think_left: float = 0.0
var _react_left: float = 0.0
var _fire_left: float = 0.0
var _swing_left: float = -1.0
var _swing_target: ZombieActor = null
var _swing_hit: bool = false
var _struggle_left: float = 0.0
var _line_left: float = 0.0
var _said_first: bool = false
var _goal: Vector3 = Vector3.INF
var _back_off: bool = false
var _running: bool = false
## Catching up with the player: starts beyond FOLLOW_FAR, stops inside FOLLOW_NEAR, so it does not stall in between.
var _following: bool = false
var _path: PackedVector3Array = PackedVector3Array()
var _path_left: float = 0.0
var _fall: float = 0.0
var _fall_direction: Vector3 = Vector3.FORWARD
var _aim: Vector3 = Vector3.FORWARD
var _aiming: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(p_finale: Node, p_controller: PlayerController, p_id: int, p_role: Role, p_name: String) -> void:
	finale = p_finale
	controller = p_controller
	survivor_id = p_id
	role = p_role
	display_name = p_name
	state = finale.state
	config = finale.config
	_rng.seed = p_id * 977 + 13
	_line_left = _rng.randf_range(0.0, 2.0)
	_build_item()


func _build_item() -> void:
	var hold: CharacterItemHold = controller.rig.item_hold()
	if hold == null:
		return
	match role:
		Role.PISTOL:
			var pistol: FinalePistol = FinalePistol.new()
			pistol.name = "Pistol"
			pistol.audio = finale.audio
			item = pistol
			hold.set_kind(CharacterItemHold.Kind.PISTOL)
		Role.HATCHET:
			item = FinalePistol.make_item("Item_Hatchet")
			hold.set_kind(CharacterItemHold.Kind.HATCHET)
		Role.TORCH:
			item = FinalePistol.make_item("Item_Torch")
			hold.set_kind(CharacterItemHold.Kind.TORCH)
			torch_light = SpotLight3D.new()
			torch_light.name = "Beam"
			torch_light.light_color = Color(1.0, 0.95, 0.84)
			torch_light.light_energy = TORCH_ENERGY
			torch_light.spot_range = TORCH_RANGE
			torch_light.spot_angle = TORCH_ANGLE
			torch_light.spot_angle_attenuation = 0.8
			torch_light.spot_attenuation = 1.2
			torch_light.shadow_enabled = true
			torch_light.shadow_bias = 0.05
			torch_light.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
			var lens: Vector3 = ClubhouseRoom._vec(FinalePistol.item_info("torch").get("lens", [0.0, 0.0, -0.112]))
			torch_light.position = lens
			item.add_child(torch_light)
	item.top_level = true
	controller.add_child(item)
	hold.card = item
	hold.weight = 1.0
	hold.attach = 1.0
	hold.support = 1.0 if role == Role.PISTOL else 0.0
	_update_hold()


func is_dead() -> bool:
	return not state.is_alive(survivor_id)


func _physics_process(delta: float) -> void:
	if controller == null or not is_instance_valid(controller):
		return
	_line_left -= delta
	var life: FinaleState.Life = state.life_of(survivor_id)
	var action: CharacterAction = controller.rig.action()
	if life == FinaleState.Life.DEAD:
		_dead(delta, action)
		return
	if life == FinaleState.Life.GRABBED:
		_held(delta, action)
		_update_hold()
		return
	if action != null:
		action.brace = 0.0
		action.cower = 0.0
	if not active:
		_update_hold()
		return
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = THINK_SECONDS
		_think()
	_act(delta)
	_walk(delta)
	_update_hold()


func _think() -> void:
	var me: Vector3 = controller.global_position
	_back_off = false
	_running = false
	focus = null
	_goal = Vector3.INF
	# 1. Somebody is held: help, if near enough.
	var victim_zombie: ZombieActor = null
	var victim_gap: float = INF
	for id: int in state.survivors:
		if id == survivor_id or state.life_of(id) != FinaleState.Life.GRABBED:
			continue
		var holder: ZombieActor = finale.zombie_by_id(state.held_by(id))
		if holder == null:
			continue
		var gap: float = me.distance_to(holder.global_position)
		if gap < config.rescue_distance and gap < victim_gap:
			victim_gap = gap
			victim_zombie = holder
	if victim_zombie != null:
		if focus != victim_zombie:
			_say("rescue", true)
		focus = victim_zombie
		if role == Role.PISTOL and state.rounds_in_magazine(survivor_id) > 0:
			_goal = Vector3.INF if victim_gap < 9.0 else victim_zombie.global_position
		else:
			_goal = victim_zombie.global_position
			_running = true
		return
	# 1b. Evacuation rally (engine is running — sprint to the car!).
	if rally_point != Vector3.INF:
		var slot: int = posmod(survivor_id, 3)
		var rally_off: Vector3 = Vector3(-0.6 + float(slot) * 0.6, 0.0, -0.5 + float(slot % 2) * 0.8)
		_goal = rally_point + rally_off
		_running = me.distance_to(_goal) > 1.8
		return
	# 2. The nearest of the dead coming.
	var nearest: ZombieActor = null
	var nearest_gap: float = INF
	var near_count: int = 0
	for zombie: ZombieActor in finale.active_zombies():
		var gap: float = me.distance_to(zombie.global_position)
		if gap < THREAT_DISTANCE:
			near_count += 1
		if gap < nearest_gap:
			nearest_gap = gap
			nearest = zombie
	if near_count >= 4:
		_say("many")
	if nearest != null and nearest_gap < THREAT_DISTANCE:
		if not _said_first:
			_said_first = true
			_say("first", true)
		focus = nearest
		match role:
			Role.PISTOL:
				if state.rounds_in_magazine(survivor_id) <= 0:
					_back_off = nearest_gap < BACK_OFF_DISTANCE * 1.5
					if state.rounds_spare(survivor_id) <= 0:
						_say("empty")
				else:
					_back_off = nearest_gap < BACK_OFF_DISTANCE * 0.7
			Role.HATCHET:
				if nearest_gap > HATCHET_REACH and nearest_gap < BACK_OFF_DISTANCE and nearest.mode == ZombieActor.Mode.CHASE:
					_back_off = nearest_gap < 2.0
			Role.TORCH:
				_back_off = nearest_gap < BACK_OFF_DISTANCE
		if not _back_off:
			_follow_goal(me)
		return
	# 3. Nobody near: stay with the player.
	_follow_goal(me)


func _follow_goal(me: Vector3) -> void:
	var leader: PlayerController = finale.player
	if leader == null or not state.is_alive(finale.player_id):
		_following = false
		return
	var there: Vector3 = leader.global_position
	var gap: float = me.distance_to(there)
	# Still inside while the player is out: go out after them, however near the doorway they stand.
	if finale.in_room(me) and not finale.in_room(there):
		_following = true
		_goal = there
		_running = gap > FOLLOW_FAR
		return
	if gap > FOLLOW_FAR:
		_following = true
	elif gap < FOLLOW_NEAR:
		_following = false
	if _following:
		var slot: int = posmod(survivor_id, 3)
		var side_sign: float = -1.0 if slot == 0 else (1.0 if slot == 1 else -0.45)
		var back_dist: float = 1.15 if slot < 2 else 2.05
		var side: Vector3 = leader.global_basis.x * side_sign
		_goal = there + side * 1.55 + leader.global_basis.z * back_dist
		if finale.in_room(_goal) != finale.in_room(there):
			_goal = there
		_running = gap > FOLLOW_FAR * 2.0
	elif gap < PLAYER_CLEAR_DIST:
		var away: Vector3 = Vector3(me.x - there.x, 0.0, me.z - there.z)
		var away_dir: Vector3 = away.normalized() if away.length() > 0.05 else leader.global_basis.z
		_goal = me + away_dir * 1.1


func _act(delta: float) -> void:
	_fire_left -= delta
	_react_left -= delta
	_aiming = false
	if focus != null and (not is_instance_valid(focus) or not focus.is_active()):
		focus = null
	if _swing_left >= 0.0:
		_swing(delta)
		return
	if focus == null:
		_react_left = _rng.randf_range(config.friend_reaction_min, config.friend_reaction_max)
		return
	var me: Vector3 = controller.global_position
	var gap: float = me.distance_to(focus.global_position)
	_aim = (focus.chest_point() - controller.eye_position()).normalized()
	_aiming = role != Role.HATCHET or gap < 3.0
	match role:
		Role.PISTOL:
			if _react_left > 0.0 or _fire_left > 0.0 or not _facing(focus.global_position, 0.3):
				return
			if state.rounds_in_magazine(survivor_id) <= 0:
				if state.rounds_spare(survivor_id) > 0 and state.reload(survivor_id):
					(item as FinalePistol).reload(config.reload_seconds)
					_fire_left = config.reload_seconds
				return
			_shoot(gap)
		Role.HATCHET:
			if gap <= HATCHET_REACH and _facing(focus.global_position, 0.5) and _react_left <= 0.0:
				_swing_left = 0.0
				_swing_target = focus
				_swing_hit = false
				if finale.audio != null:
					finale.audio.play_at(&"hatchet_swing", controller.eye_position(), -2.0, _rng.randf_range(0.9, 1.1))
		Role.TORCH:
			var held: int = state.holding(focus.zombie_id)
			if held != 0 and gap <= SHOVE_REACH and _react_left <= 0.0:
				finale.shove(focus, controller.global_position)
				_react_left = 1.2


func _shoot(gap: float) -> void:
	var pistol: FinalePistol = item as FinalePistol
	if not state.shoot(survivor_id):
		return
	_fire_left = config.friend_fire_interval * _rng.randf_range(0.8, 1.3)
	var chance: float = lerpf(config.friend_hit_near, config.friend_hit_far, clampf((gap - 5.0) / 15.0, 0.0, 1.0))
	var head: bool = _rng.randf() < config.friend_head_share
	var aim_point: Vector3 = focus.head_point() if head else focus.chest_point()
	if _rng.randf() > chance:
		aim_point += Vector3(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.5, 0.6), _rng.randf_range(-0.7, 0.7))
	var origin: Vector3 = pistol.muzzle_world() if pistol != null else controller.eye_position()
	pistol.fire(state.rounds_in_magazine(survivor_id) == 0)
	finale.fire_shot(survivor_id, origin, (aim_point - origin).normalized(), 0.0)


func _swing(delta: float) -> void:
	_swing_left += delta
	_aiming = true
	if not _swing_hit and _swing_left >= SWING_HIT_AT:
		_swing_hit = true
		if _swing_target != null and is_instance_valid(_swing_target) and _swing_target.is_active() \
				and controller.global_position.distance_to(_swing_target.global_position) <= HATCHET_REACH + 0.4:
			finale.hatchet_blow(survivor_id, _swing_target, controller.global_position)
	if _swing_left >= SWING_SECONDS:
		_swing_left = -1.0
		_react_left = _rng.randf_range(0.25, 0.5)


func _held(delta: float, action: CharacterAction) -> void:
	controller.set_move(Vector2.ZERO)
	var holder: ZombieActor = finale.zombie_by_id(state.held_by(survivor_id))
	if holder != null:
		_turn_to(holder.global_position, delta)
		if action != null:
			action.brace = 1.0
			action.brace_point = holder.chest_point()
	_struggle_left -= delta
	if _struggle_left <= 0.0:
		_struggle_left = STRUGGLE_SECONDS * _rng.randf_range(0.7, 1.3)
		state.struggle(survivor_id)
		controller.rig.trigger_spring_impulse(0.8)
	if _line_left <= 0.0:
		_say("held", true)
		if finale.audio != null:
			finale.audio.play_at(&"cry", controller.eye_position(), -1.0, _rng.randf_range(0.85, 1.1))


func _dead(delta: float, action: CharacterAction) -> void:
	controller.set_move(Vector2.ZERO)
	if action != null:
		action.brace = 0.0
		action.slack = 1.0
	if _fall < 1.0:
		if _fall == 0.0:
			controller.collision_layer = 0
			controller.collision_mask = ClubhouseRoom.PHYSICS_WORLD
			var hold: CharacterItemHold = controller.rig.item_hold()
			if hold != null:
				hold.drop()
			if item != null:
				_drop_item()
		_fall = minf(_fall + delta / FALL_SECONDS, 1.0)
		var local: Vector3 = controller.global_basis.inverse() * _fall_direction
		controller.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), local, _fall)


## Where the body falls (the way the zombie pushed it).
func fall_towards(direction: Vector3) -> void:
	_fall_direction = direction


func fall_direction() -> Vector3:
	return _fall_direction


## The thing drops into the snow and stays there; the torch keeps shining.
func _drop_item() -> void:
	var where: Transform3D = item.global_transform
	# Into the world, so it stays when the body is gone (a friend who rises leaves the torch in the snow).
	item.reparent(finale.world_node(), true)
	item.top_level = false
	item.global_transform =Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, PI * 0.5),
			Vector3(where.origin.x, finale.arena.ground_height(where.origin.x, where.origin.z, controller.global_position.y) + 0.03, where.origin.z))
	if torch_light != null:
		torch_light.light_energy = TORCH_ENERGY * 0.6


func _walk(delta: float) -> void:
	if _back_off and focus != null:
		_turn_to(focus.global_position, delta)
		controller.set_move(Vector2(0.0, -0.75))
		return
	if _goal == Vector3.INF:
		var sep_idle: Vector3 = _companion_separation()
		if sep_idle.length() > 0.15:
			var local_idle: Vector3 = controller.global_basis.inverse() * sep_idle
			controller.set_move(Vector2(local_idle.x, -local_idle.z).limit_length(0.65), false)
		else:
			controller.set_move(Vector2.ZERO)
		if focus != null:
			_turn_to(focus.global_position, delta)
		elif finale.player != null:
			# Watch the dark beside the player, away from the house.
			var out: Vector3 = controller.global_position + (controller.global_position - Vector3(0.0, 0.0, 2.0)).normalized() * 5.0
			_turn_to(out, delta * 0.3)
		return
	_path_left -= delta
	if _path_left <= 0.0 or _path.is_empty():
		_path_left = 0.5
		_path = finale.navigation_path(controller.global_position, _goal)
	var next: Vector3 = _goal
	while _path.size() > 1 and Vector2(_path[0].x - controller.global_position.x, _path[0].z - controller.global_position.z).length() < 0.6:
		_path.remove_at(0)
	if _path.size() > 0:
		next = _path[0]
	var flat: Vector3 = Vector3(_goal.x - controller.global_position.x, 0.0, _goal.z - controller.global_position.z)
	if flat.length() < 0.6:
		var sep_stop: Vector3 = _companion_separation()
		if sep_stop.length() > 0.15:
			var local_stop: Vector3 = controller.global_basis.inverse() * sep_stop
			controller.set_move(Vector2(local_stop.x, -local_stop.z).limit_length(0.65), false)
		else:
			controller.set_move(Vector2.ZERO)
		return
	if focus != null and _aiming and role != Role.HATCHET:
		_turn_to(focus.global_position, delta)
	else:
		_turn_to(next, delta)
	var ahead: float = 1.0 if _facing(next, 0.8) else 0.3
	var sep_move: Vector3 = _companion_separation()
	var local_sep: Vector3 = controller.global_basis.inverse() * sep_move
	controller.set_move(Vector2(local_sep.x * 0.7, ahead - local_sep.z * 0.45).limit_length(1.0), _running)


## Keeps companions fanned out from each other and clear of the player's personal space / muzzle.
func _companion_separation() -> Vector3:
	if finale == null or controller == null:
		return Vector3.ZERO
	var push: Vector3 = Vector3.ZERO
	var me: Vector3 = controller.global_position
	var rescuing: bool = focus != null and state != null and state.holding(focus.zombie_id) != 0
	if not rescuing and finale.player != null and is_instance_valid(finale.player) and state != null and state.is_alive(finale.player_id):
		var dp: Vector3 = Vector3(me.x - finale.player.global_position.x, 0.0, me.z - finale.player.global_position.z)
		var dist_p: float = dp.length()
		if dist_p < PLAYER_CLEAR_DIST and dist_p > 0.01:
			push += (dp / dist_p) * ((PLAYER_CLEAR_DIST - dist_p) / PLAYER_CLEAR_DIST)
	for other: SurvivorAI in finale.friends:
		if other == self or not is_instance_valid(other) or other.is_dead() or other.controller == null:
			continue
		var df: Vector3 = Vector3(me.x - other.controller.global_position.x, 0.0, me.z - other.controller.global_position.z)
		var dist_f: float = df.length()
		if dist_f < FRIEND_SEPARATION_DIST and dist_f > 0.01:
			push += (df / dist_f) * ((FRIEND_SEPARATION_DIST - dist_f) / FRIEND_SEPARATION_DIST)
	return push.limit_length(1.0)


func _turn_to(point: Vector3, delta: float) -> void:
	var to_point: Vector3 = point - controller.global_position
	if Vector2(to_point.x, to_point.z).length() < 0.05:
		return
	var wanted: float = atan2(-to_point.x, -to_point.z)
	var off: float = wrapf(wanted - controller.rotation.y, -PI, PI)
	controller.add_look(clampf(off, -TURN_RATE * delta, TURN_RATE * delta), 0.0)


func _facing(point: Vector3, tolerance: float) -> bool:
	var to_point: Vector3 = point - controller.global_position
	var wanted: float = atan2(-to_point.x, -to_point.z)
	return absf(wrapf(wanted - controller.rotation.y, -PI, PI)) < tolerance


## Where the thing in the hand should be: aimed at what it faces, raised to strike, or lowered.
func _update_hold() -> void:
	var hold: CharacterItemHold = controller.rig.item_hold()
	if hold == null or item == null or hold.card == null:
		return
	var life: FinaleState.Life = state.life_of(survivor_id)
	var shoulder: Vector3 = hold.shoulder_world()
	var forward: Vector3 = -controller.global_basis.z
	var right: Vector3 = controller.global_basis.x
	if life == FinaleState.Life.GRABBED:
		hold.weight = 0.35
		hold.goal = Transform3D(Basis.looking_at(forward + Vector3.DOWN, Vector3.UP), shoulder + forward * 0.25 + Vector3.DOWN * 0.35)
		return
	hold.weight = 1.0
	if role == Role.HATCHET:
		var swing: float = 0.0
		if _swing_left >= 0.0:
			swing = clampf(_swing_left / SWING_SECONDS, 0.0, 1.0)
		var angle: float = lerpf(deg_to_rad(65.0), deg_to_rad(-75.0), smoothstep(0.0, 0.55, swing)) if _swing_left >= 0.0 else (deg_to_rad(30.0) if _aiming else deg_to_rad(-40.0))
		var basis: Basis = Basis(right, angle) * Basis.looking_at(forward, Vector3.UP)
		hold.goal = Transform3D(basis, shoulder + forward * 0.32 + Vector3.UP * (0.05 if _aiming or _swing_left >= 0.0 else -0.32) - right * 0.04)
		return
	var kick: Transform3D = (item as FinalePistol).kick_transform() if item is FinalePistol else Transform3D.IDENTITY
	if _aiming:
		var aim: Vector3 = _aim
		hold.goal = Transform3D(Basis.looking_at(aim, Vector3.UP), shoulder + aim * 0.5 - right * 0.08 + Vector3.DOWN * 0.04) * kick
	else:
		var low: Vector3 = (forward + Vector3.DOWN * 0.8).normalized()
		hold.goal = Transform3D(Basis.looking_at(low, Vector3.UP), shoulder + forward * 0.28 + Vector3.DOWN * 0.3 - right * 0.06)


func _say(kind: String, force: bool = false) -> void:
	if _line_left > 0.0 and not force:
		return
	var options: Array = LINES.get(kind, [])
	if options.is_empty():
		return
	_line_left = LINE_GAP_SECONDS * _rng.randf_range(0.8, 1.6)
	spoke.emit(self, String(options[_rng.randi_range(0, options.size() - 1)]))


## A friend has fallen: the others cry out their name.
func mourn(friend_name: String) -> void:
	var options: Array = LINES["friend_down"]
	_line_left = LINE_GAP_SECONDS
	spoke.emit(self, String(options[_rng.randi_range(0, options.size() - 1)]) % friend_name)


## The friend was freed.
func thank() -> void:
	_say("freed", true)
