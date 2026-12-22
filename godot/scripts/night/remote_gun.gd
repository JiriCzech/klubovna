class_name RemoteGun
extends Node3D
## The pistol in the hands of another real player's character, as everybody else sees it (multiplayer_contract.md, D):
## held in both hands along that player's look, a shot with its flash, sound and tracer, the reload. It decides
## nothing: `NightGun.net_in()` calls it with what the player's own gun did.

const PITCH_LIMIT: float = 1.05
## How fast the hands come up and go down (1/s), and how long the pistol-whip takes (s).
const RAISE_SPEED: float = 5.0
const SHOVE_SECONDS: float = 0.28
const SHOT_SOUNDS: Array[StringName] = [&"shot_var_1", &"shot_var_2", &"shot_var_3", &"shot_var_4", &"shot_var_5"]
const SHOT_DB: float = 1.0
const SHOT_UNIT_SIZE: float = 14.0

## Set by `NightGun.set_others()`: the shared sounds (null = silent) and the yard (for snow and the light outside).
var audio: FinaleAudio = null
var yard: NightYard = null
var controller: PlayerController = null
## Counted for tests.
var shots: int = 0
var reloads: int = 0

var _pistol: FinalePistol = null
var _out: bool = false
var _low: bool = false
var _held: bool = false
var _watched: bool = false
var _dropped: bool = false
var _raised: float = 0.0
var _pitch: float = 0.0
var _own_pitch: bool = false
var _shove_t: float = -1.0
var _lit_outside: bool = false
var _reload_seconds: float = 1.7


## Whose hands hold it.
func show_for(p_controller: PlayerController) -> void:
	controller = p_controller
	_reload_seconds = FinaleConfig.load_default().reload_seconds


## The player has the pistol out (true), or has none in the hand (false).
func set_out(out: bool) -> void:
	if out == _out or _dropped or not is_instance_valid(controller) or controller.rig == null:
		return
	_out = out
	var hold: CharacterItemHold = controller.rig.item_hold()
	if not out:
		if hold != null and hold.card == _pistol:
			hold.drop()
		if _pistol != null:
			_pistol.visible = false
		return
	if _pistol == null:
		_pistol = FinalePistol.new()
		_pistol.name = "Pistol"
		_pistol.audio = audio
		_pistol.top_level = true
		add_child(_pistol)
		for light: Node in _pistol.find_children("*", "OmniLight3D", true, false):
			(light as OmniLight3D).light_cull_mask |= NightYard.LAYER_YARD
	_pistol.visible = true
	_raised = 0.0
	if hold != null:
		hold.set_kind(CharacterItemHold.Kind.PISTOL)
		hold.card = _pistol
		hold.weight = 1.0
		hold.attach = 1.0
		hold.support = 1.0
		_update_hold(hold)


func is_out() -> bool:
	return _out


## Aims this far up (radians, negative = down). Without a call it follows the player's own look.
func set_aim(pitch: float) -> void:
	_pitch = pitch
	_own_pitch = true


## The hands are busy (the phone, a machine) or pinned: the pistol hangs low.
func set_low(low: bool) -> void:
	_low = low


## One of the dead has hold of the player.
func set_held(held: bool) -> void:
	_held = held


## Somebody watches through this player's eyes: the pistol is held before the eyes as the player sees it.
func set_watched(watched: bool) -> void:
	_watched = watched


## A round went: from the eyes `origin` along `direction`, ended at `end`. `last`: the magazine is empty now.
func shoot(_origin: Vector3, direction: Vector3, end: Vector3, last: bool = false) -> void:
	shots += 1
	if _pistol == null or not _out:
		return
	var out: bool = outside()
	_pistol.outside = out
	_pistol.fire(last)
	var muzzle: Vector3 = _pistol.muzzle_world()
	if audio != null:
		audio.play_at(SHOT_SOUNDS[randi() % SHOT_SOUNDS.size()], muzzle, SHOT_DB, randf_range(0.94, 1.04), SHOT_UNIT_SIZE)
	NightGun.draw_tracer(self, muzzle, end)
	# What of the world it hit (the dead answer a hit themselves, `NightYard.hit_figure`).
	var way: Vector3 = direction.normalized()
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(end - way * 0.3, end + way * 0.3)
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var normal: Vector3 = hit["normal"]
		NightGun.draw_puff(self, hit["position"], normal, out and normal.y > NightGun.SNOW_NORMAL_Y)


func reload() -> void:
	reloads += 1
	if _pistol != null and _out:
		_pistol.reload(_reload_seconds)


func cancel_reload() -> void:
	if _pistol != null:
		_pistol.cancel_reload()


## The pistol-whip.
func shove() -> void:
	_shove_t = 0.0


## The player is dead: the pistol falls to the ground at `floor_y` and stays there.
func drop(floor_y: float) -> void:
	if _dropped:
		return
	var had: bool = _out and _pistol != null
	if controller != null and is_instance_valid(controller) and controller.rig != null:
		var hold: CharacterItemHold = controller.rig.item_hold()
		if hold != null and hold.card == _pistol:
			hold.drop()
	_out = false
	_dropped = true
	if had:
		var at: Vector3 = _pistol.global_position
		_pistol.global_transform = Transform3D(Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.BACK, PI * 0.5), Vector3(at.x, floor_y + 0.03, at.z))


func outside() -> bool:
	return yard != null and yard.is_dark() and controller != null and controller.global_position.z > yard.door_face().z + 0.3


func _process(delta: float) -> void:
	if not _out or _pistol == null:
		return
	if controller == null or not is_instance_valid(controller) or controller.rig == null:
		_pistol.visible = false
		return
	_pistol.visible = controller.is_visible_in_tree()
	_raised = move_toward(_raised, 0.0 if _low or _held else 1.0, delta * RAISE_SPEED)
	if _shove_t >= 0.0:
		_shove_t += delta / SHOVE_SECONDS
		if _shove_t >= 1.0:
			_shove_t = -1.0
	var out: bool = outside()
	if out != _lit_outside:
		_lit_outside = out
		NightYard.set_yard_lit(_pistol, out)
	var hold: CharacterItemHold = controller.rig.item_hold()
	if hold != null and hold.card == _pistol:
		_update_hold(hold)


## Where the hands hold it: along the look, or low; before the eyes for somebody who watches through them.
func _update_hold(hold: CharacterItemHold) -> void:
	hold.weight = 0.35 if _held else 1.0
	var pitch: float = clampf(_pitch if _own_pitch else asin(clampf(controller.view_direction().y, -1.0, 1.0)), -PITCH_LIMIT, PITCH_LIMIT)
	var right: Vector3 = controller.global_basis.x
	var forward: Vector3 = -controller.global_basis.z
	var up: float = smoothstep(0.0, 1.0, _raised)
	var pulse: float = sin(clampf(_shove_t, 0.0, 1.0) * PI) if _shove_t >= 0.0 else 0.0
	var swing: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(52.0) * pulse), Vector3(-0.16, 0.04, -0.14) * pulse)
	if _watched:
		var eyes: Transform3D = Transform3D(Basis.looking_at(controller.view_direction(), Vector3.UP), controller.eye_position())
		hold.goal = eyes * Transform3D(Basis(Vector3.RIGHT, -0.5 * (1.0 - up)), NightGun.VIEW_LOWERED.lerp(NightGun.VIEW_HOLD, up)) \
				* swing * _pistol.kick_transform()
		return
	var shoulder: Vector3 = hold.shoulder_world()
	var aim: Vector3 = (forward * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
	var aimed: Transform3D = Transform3D(Basis.looking_at(aim, Vector3.UP), shoulder + aim * 0.5 - right * 0.08 + Vector3.DOWN * 0.04)
	var low: Vector3 = (forward + Vector3.DOWN * 0.8).normalized()
	var lowered: Transform3D = Transform3D(Basis.looking_at(low, Vector3.UP), shoulder + forward * 0.28 + Vector3.DOWN * 0.3 - right * 0.06)
	hold.goal = lowered.interpolate_with(aimed, up) * swing * _pistol.kick_transform()
