class_name PlayerController
extends CharacterBody3D
## One participant on foot in the clubhouse: body, the character model, both cameras, what they aim at.
##
## It does not read the keyboard or the mouse and it changes no world state. Whoever drives it (the
## local player's input in `ClubhouseGame`, a test, later the network) calls `set_move()`,
## `add_look()` and friends; the game asks it what it aims at and tells it to sit, stand or hold.

signal view_changed(first_person: bool)

enum Mode { ROAM, SEATED }

const WALK_SPEED: float = 2.2
const RUN_SPEED: float = 3.6
const ACCELERATION: float = 16.0
const GRAVITY: float = 9.8
## Upward speed at the take-off of a jump: about 0.40 m high (v² / 2g).
const JUMP_SPEED: float = 2.8
## How far the hands reach from the eyes.
const REACH: float = 2.3
const BODY_RADIUS: float = 0.26
const BODY_HEIGHT: float = 1.60
## The first-person camera sits this far in front of the head centre at level gaze, clear of the chest and hood.
const EYE_FORWARD: float = 0.11
## Forward lean of the first-person camera when looking steeply down (inside `BODY_RADIUS - near`, so wall-flush stays clear).
const EYE_FORWARD_DOWN: float = 0.18
## Subtle downward nod of the camera when looking all the way down (replaces pitching about the neck below the eyes).
const EYE_NOD_DOWN: float = 0.02
## Where the head node sits below the eyes (`_hold_point`, `_arm`, and `Torch` stay on `_head`).
const NECK_DROP: float = 0.10
## Where a carried thing is held, from the head: right, down, ahead.
const HOLD_POINT: Vector3 = Vector3(0.22, NECK_DROP - 0.24, -0.72)
## Nearest the hands come to the eyes when furniture is in the way (see `set_hold_clearance`).
const HOLD_NEAREST: float = 0.25
## A mug is held nearer than other things, and this is where its bottom is with the rim at the mouth (the head's frame).
const HOLD_MUG: Vector3 = Vector3(0.17, NECK_DROP - 0.23, -0.50)
const HOLD_DRINK: Vector3 = Vector3(0.0, NECK_DROP - 0.125, -0.315)
## A kettle hangs from the hand by its handle.
const HOLD_KETTLE: Vector3 = Vector3(0.24, NECK_DROP - 0.42, -0.60)
const PITCH_LIMIT: float = 1.45
## Downward pitch limits in first person: deep enough for floor/shards while keeping torso behind the frustum.
const DOWN_PITCH_LIMIT: float = 1.32
const SEATED_DOWN_PITCH_LIMIT: float = 0.78
const SEATED_FORWARD_MAX: float = 0.27
## Clearance behind the bottom camera frustum plane and caps for sliding the body back when looking steeply down.
const BODY_CLEARANCE: float = 0.025
const BODY_BACK_MAX: float = 0.30
const BODY_BACK_HOLD_MAX: float = 0.22
const SEATED_LOOK_LIMIT: float = 2.0
## The sitting clip keeps the hips this high and this far in front of the seat centre.
const SEATED_HIPS_HEIGHT: float = 0.444
const SEAT_FORWARD: float = 0.04
## The walk clip is authored for about this speed.
const WALK_CLIP_SPEED: float = 1.5
const THIRD_PERSON_DISTANCE: float = 2.6
## Another player's body: how fast it follows the poses that come (per second), and the gap it jumps over (m).
const REMOTE_FOLLOW: float = 16.0
const REMOTE_JUMP: float = 2.0

## Identity of this participant for the world state (never 0).
var participant_id: int = 1
var appearance: CharacterAppearance = null
var mode: Mode = Mode.ROAM
## False for NPC participants: their cameras never become the current view.
var has_view: bool = true
var rig: CharacterRig = null

## The body of a player at another computer: it glides to where `show_pose()` says instead of walking by itself.
var remote: bool = false

var _pose_at: Vector3 = Vector3.INF
var _pose_yaw: float = 0.0
var _head: Node3D = null
var _camera_first: Camera3D = null
var _camera_third: Camera3D = null
var _camera_focus: Camera3D = null
var _focused: bool = false
var _focus_tween: Tween = null
var _arm: SpringArm3D = null
var _hold_point: Node3D = null
var _first_person: bool = true
var _move: Vector2 = Vector2.ZERO
var _running: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _seat_look: float = 0.0
var _eye_height: float = 1.45
var _hips_height: float = 0.85
var _return_transform: Transform3D = Transform3D.IDENTITY
var _aim_exclude: Array[RID] = []
var _hold_probe: SphereShape3D = null
var _hold_clearance: float = 0.0
var _jump_wanted: bool = false


## What the body bumps into while it walks: the room and the doorway. A friend who comes in through the
## door walks with `PHYSICS_WORLD` alone.
var world_mask: int = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY


func _ready() -> void:
	collision_layer = ClubhouseRoom.PHYSICS_PLAYER
	collision_mask = world_mask
	floor_snap_length = 0.12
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
	rig.rotation = Vector3(0.0, PI, 0.0)        # the model faces +Z, the body walks towards -Z
	add_child(rig)
	ClubhouseRoom.mark_dynamic(rig)
	_eye_height = (rig.rest_height("LeftEye", 1.45) + rig.rest_height("RightEye", 1.45)) * 0.5
	_hips_height = rig.rest_height("Hips", 0.85)

	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, _eye_height - NECK_DROP, 0.0)
	add_child(_head)
	_camera_first = Camera3D.new()
	_camera_first.name = "FirstPerson"
	_camera_first.near = 0.04
	_camera_first.far = 180.0
	_camera_first.fov = 78.0
	add_child(_camera_first)
	_hold_point = Node3D.new()
	_hold_point.name = "Hands"
	_hold_point.position = HOLD_POINT
	_head.add_child(_hold_point)
	_arm = SpringArm3D.new()
	_arm.name = "ThirdPersonArm"
	_arm.position = Vector3(0.48, NECK_DROP + 0.22, 0.0)
	_arm.spring_length = THIRD_PERSON_DISTANCE
	_arm.margin = 0.12
	_arm.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY
	_arm.add_excluded_object(get_rid())
	_head.add_child(_arm)
	_camera_third = Camera3D.new()
	_camera_third.name = "ThirdPerson"
	_camera_third.near = 0.05
	_camera_third.far = 180.0
	_camera_third.fov = 70.0
	_arm.add_child(_camera_third)
	_camera_focus = Camera3D.new()
	_camera_focus.name = "Focus"
	_camera_focus.top_level = true
	_camera_focus.near = 0.04
	_camera_focus.far = 40.0
	add_child(_camera_focus)
	_aim_exclude = [get_rid()]
	if has_view:
		set_first_person(true)
	_update_view_pose()


func _physics_process(delta: float) -> void:
	if remote and mode == Mode.ROAM:
		_follow_pose(delta)
		return
	if mode == Mode.SEATED:
		velocity = Vector3.ZERO
		_head.rotation = Vector3(_pitch, _seat_look, 0.0)
		_update_view_pose()
		return
	rotation = Vector3(0.0, _yaw, 0.0)
	_head.rotation = Vector3(_pitch, 0.0, 0.0)
	_update_view_pose()
	_place_hands()
	var wish: Vector3 = (global_basis.x * _move.x - global_basis.z * _move.y)
	wish.y = 0.0
	wish = wish.limit_length(1.0) * (RUN_SPEED if _running else WALK_SPEED)
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z).move_toward(wish, ACCELERATION * delta)
	var vertical: float = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	if _jump_wanted:
		_jump_wanted = false
		if is_on_floor():
			vertical = JUMP_SPEED
	velocity = Vector3(horizontal.x, vertical, horizontal.z)
	move_and_slide()
	_show_walking()


## The walk or the standing clip, by the speed the body really has.
func _show_walking() -> void:
	var speed: float = Vector3(velocity.x, 0.0, velocity.z).length()
	if speed > 0.25:
		if rig.get_current_anim() != CharacterRig.ANIM_WALK_LOOP:
			rig.play_anim(CharacterRig.ANIM_WALK_LOOP, 0.15)
		rig.set_animation_speed(clampf(speed / (WALK_CLIP_SPEED * rig.stride_scale()), 0.6, 2.4))
	elif rig.get_current_anim() != CharacterRig.ANIM_IDLE_STAND:
		rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.2)
		rig.set_animation_speed(1.0)


## Another player's body follows the last pose that came: smooth between two of them, at once over a bigger gap.
func _follow_pose(delta: float) -> void:
	if _pose_at == Vector3.INF:
		return
	var before: Vector3 = global_position
	var share: float = 1.0 - exp(-REMOTE_FOLLOW * delta)
	if before.distance_to(_pose_at) > REMOTE_JUMP:
		global_position = _pose_at
		velocity = Vector3.ZERO
	else:
		global_position = before.lerp(_pose_at, share)
		if delta > 0.0:
			velocity = velocity.lerp((global_position - before) / delta, share)
	_yaw = lerp_angle(_yaw, _pose_yaw, share)
	rotation = Vector3(0.0, _yaw, 0.0)
	_head.rotation = Vector3(_pitch, 0.0, 0.0)
	_update_view_pose()
	_place_hands()
	_show_walking()


## Where a player at another computer is and looks. `at_once`: before something they do there is done here, so
## that a thing is put down or thrown exactly where they looked.
func show_pose(at: Vector3, yaw: float, pitch: float, seat_look: float, at_once: bool = false) -> void:
	_pitch = clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_pose_at = at
	_pose_yaw = yaw
	if mode == Mode.SEATED:
		_seat_look = clampf(seat_look, -SEATED_LOOK_LIMIT, SEATED_LOOK_LIMIT)
		return
	if at_once:
		global_position = at
		_yaw = yaw
		rotation = Vector3(0.0, _yaw, 0.0)
		_head.rotation = Vector3(_pitch, 0.0, 0.0)
		_update_view_pose()


## What `show_pose()` needs on the other computers: [position, yaw, pitch, look at the table].
func pose() -> Array:
	return [global_position, _yaw, _pitch, _seat_look]


## The view another player aims with (their third-person camera aims a little differently); no camera changes.
func set_remote_view(first_person: bool) -> void:
	_first_person = first_person


## The hands at `HOLD_POINT`, or nearer to the eyes when furniture is in the way (play test v03: a box
## taken from close by stayed pressed into the shelf).
func _place_hands() -> void:
	_hold_point.position = hold_at
	_hold_point.rotation = Vector3(hold_tilt - _pitch * hold_upright, 0.0, 0.0)
	var from: Vector3 = eye_position()
	var to: Vector3 = _hold_point.global_position
	var reach: float = from.distance_to(to)
	if reach < 0.001:
		return
	if _hold_clearance <= 0.0:
		return
	if _hold_probe == null:
		_hold_probe = SphereShape3D.new()
	_hold_probe.radius = _hold_clearance
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _hold_probe
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.motion = to - from
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_DOORWAY
	query.exclude = _aim_exclude
	var safe: float = get_world_3d().direct_space_state.cast_motion(query)[0]
	if safe < 1.0:
		_hold_point.global_position = from + (to - from) * maxf(safe, HOLD_NEAREST / reach)


## Walking intent: x = right, y = forward (each -1..1), relative to where the participant looks.
func set_move(direction: Vector2, running: bool = false) -> void:
	_move = direction.limit_length(1.0)
	_running = running


## Jumping intent: a small hop at the next physics step. Only on foot, standing on the floor and not
## looking at a focus view; returns whether the jump will happen.
func jump() -> bool:
	if mode != Mode.ROAM or _focused or not is_on_floor():
		return false
	_jump_wanted = true
	return true


## Turn the view by these angles (radians): positive yaw turns left, positive pitch looks up.
func add_look(yaw: float, pitch: float) -> void:
	_pitch = clampf(_pitch + pitch, -_down_pitch_limit(), PITCH_LIMIT)
	if mode == Mode.SEATED:
		_seat_look = clampf(_seat_look + yaw, -SEATED_LOOK_LIMIT, SEATED_LOOK_LIMIT)
		_head.rotation = Vector3(_pitch, _seat_look, 0.0)
	else:
		_yaw = wrapf(_yaw + yaw, -PI, PI)
		_head.rotation = Vector3(_pitch, 0.0, 0.0)
	_update_view_pose()


## Turn the view straight at a point in the world.
func look_at_point(point: Vector3) -> void:
	# The eyes move as the head pitches, so aim twice: the second pass starts from the turned head.
	for _pass: int in 2:
		_aim_head_at(point)


func _aim_head_at(point: Vector3) -> void:
	var to_point: Vector3 = point - eye_position()
	var yaw: float = atan2(-to_point.x, -to_point.z)
	_pitch = clampf(atan2(to_point.y, Vector2(to_point.x, to_point.z).length()), -_down_pitch_limit(), PITCH_LIMIT)
	if mode == Mode.SEATED:
		_seat_look = clampf(wrapf(yaw - rotation.y, -PI, PI), -SEATED_LOOK_LIMIT, SEATED_LOOK_LIMIT)
		_head.rotation = Vector3(_pitch, _seat_look, 0.0)
	else:
		_yaw = yaw
		rotation = Vector3(0.0, _yaw, 0.0)
		_head.rotation = Vector3(_pitch, 0.0, 0.0)
	_update_view_pose()


## Put the participant on a floor point, looking along `facing` (for spawning and tests).
func place_at(floor_point: Vector3, facing: Vector3) -> void:
	global_position = floor_point
	velocity = Vector3.ZERO
	_yaw = atan2(-facing.x, -facing.z)
	_pitch = 0.0
	rotation = Vector3(0.0, _yaw, 0.0)
	_head.rotation = Vector3.ZERO
	_update_view_pose()


func is_first_person() -> bool:
	return _first_person


func set_first_person(enabled: bool) -> void:
	_first_person = enabled
	if _focused:
		return
	if not focus_blending():
		rig.set_body_hidden(false)
	(_camera_first if enabled else _camera_third).make_current()
	rig.set_head_hidden(enabled)
	_update_view_pose()
	view_changed.emit(enabled)


## Places the character model back on the body's origin (before a focus view measures the shoulder).
func reset_body_offset() -> void:
	if rig != null:
		rig.position.z = 0.0


func active_camera() -> Camera3D:
	if _camera_focus.current:
		return _camera_focus
	return _camera_first if _first_person else _camera_third


## The node at the neck that carries the eyes (something for others to look at).
func head() -> Node3D:
	return _head


func is_focused() -> bool:
	return _focused


## Focus mode: the view blends to a fixed place (the table, a station, the phone) and stays there.
## The body does not move; the world keeps running. Pass `hide_body = true` when the station view
## can step behind where the player stands (gramophone, stove, arcade, PC).
func enter_focus(view: Transform3D, fov: float = 64.0, seconds: float = 0.45, hide_body: bool = false) -> void:
	if _focused:
		return
	var from: Camera3D = _camera_first if _first_person else _camera_third
	_focused = true
	_update_view_pose()
	_camera_focus.global_transform = from.global_transform
	_camera_focus.fov = from.fov
	_camera_focus.make_current()
	rig.set_body_hidden(hide_body)
	rig.set_head_hidden(true)
	_blend_focus(view, fov, seconds, Callable())


## While in focus mode: sets the view at once (a zoom that the caller animates). Ignored while a blend runs.
func nudge_focus(view: Transform3D, fov: float) -> void:
	if _focused and not focus_blending():
		_camera_focus.global_transform = view
		_camera_focus.fov = fov


## True while the view is on its way into or out of focus mode.
func focus_blending() -> bool:
	return _focus_tween != null and _focus_tween.is_running()


## Back to the participant's own eyes.
func leave_focus(seconds: float = 0.35) -> void:
	if not _focused:
		return
	_focused = false
	_update_view_pose()
	var back: Camera3D = _camera_first if _first_person else _camera_third
	_blend_focus(back.global_transform, back.fov, seconds, func() -> void:
		rig.set_body_hidden(false)
		set_first_person(_first_person))


func _blend_focus(view: Transform3D, fov: float, seconds: float, then: Callable) -> void:
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	if seconds <= 0.0:
		_camera_focus.global_transform = view
		_camera_focus.fov = fov
		if then.is_valid():
			then.call()
		return
	_focus_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_focus_tween.tween_property(_camera_focus, "global_transform", view, seconds)
	_focus_tween.tween_property(_camera_focus, "fov", fov, seconds)
	if then.is_valid():
		_focus_tween.chain().tween_callback(then)


## Where the hands hold what they carry (the head's frame), how far it leans towards the face (radians), and how much it
## stays upright when the view looks up or down (0: it turns with the view, 1: upright).
var hold_at: Vector3 = HOLD_POINT
var hold_tilt: float = 0.0
var hold_upright: float = 0.0


## The node in front of the eyes that a carried thing follows.
func hands() -> Node3D:
	return _hold_point


func eye_position() -> Vector3:
	return _camera_first.global_position


func view_direction() -> Vector3:
	return -_head.global_basis.z


## Radius of what the participant carries (0: nothing). With furniture between the eyes and the hands,
## the hands come back until a ball of this radius fits, so the thing is not pressed into a shelf.
func set_hold_clearance(radius: float) -> void:
	_hold_clearance = radius


## Bodies the aim ray ignores besides the participant (the thing they carry).
func set_aim_exclusions(extra: Array[RID]) -> void:
	_aim_exclude = [get_rid()]
	_aim_exclude.append_array(extra)


## What the middle of the view points at within reach: {} or {collider, position, normal}.
## Without `include_zones` only solid things count (for putting something down).
func aim_hit(include_zones: bool = true) -> Dictionary:
	var camera: Camera3D = active_camera()
	var direction: Vector3 = -camera.global_basis.z
	var origin: Vector3 = camera.global_position
	if not _first_person:
		origin += direction * _arm.get_hit_length()
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + direction * REACH)
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS
	if include_zones:
		query.collision_mask |= ClubhouseRoom.PHYSICS_INTERACT
	query.collide_with_areas = include_zones
	query.exclude = _aim_exclude
	return get_world_3d().direct_space_state.intersect_ray(query)


## The prop or interact zone aimed at, or null when the view points at nothing usable.
func aim_target() -> Node:
	var hit: Dictionary = aim_hit()
	if hit.is_empty():
		return null
	var collider: Object = hit["collider"]
	if collider is PropBody or collider is InteractZone:
		return collider as Node
	return null


## Sit on a seat: `seat` is its floor point with +Z towards the table; hands rest at `table_height`.
func sit(seat: Transform3D, table_height: float) -> void:
	_return_transform = global_transform
	mode = Mode.SEATED
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	global_transform = Transform3D(seat.basis * Basis(Vector3.UP, PI), seat.origin + seat.basis.z * SEAT_FORWARD)
	_head.position = Vector3(0.0, _eye_height - NECK_DROP - (_hips_height - SEATED_HIPS_HEIGHT), 0.0)
	_seat_look = 0.0
	_pitch = -0.30
	_head.rotation = Vector3(_pitch, 0.0, 0.0)
	rig.set_animation_speed(1.0)
	rig.play_anim(CharacterRig.ANIM_SIT_TABLE, 0.2)
	rig.set_hand_rest_height(table_height)
	_update_view_pose()


## Get up and step back to where the participant stood before sitting down.
func stand() -> void:
	mode = Mode.ROAM
	rig.clear_hand_rest()
	rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.2)
	global_transform = _return_transform
	_yaw = rotation.y
	_pitch = 0.0
	_head.position = Vector3(0.0, _eye_height - NECK_DROP, 0.0)
	_head.rotation = Vector3.ZERO
	collision_layer = ClubhouseRoom.PHYSICS_PLAYER
	collision_mask = world_mask
	_update_view_pose()


func _down_pitch_limit() -> float:
	return SEATED_DOWN_PITCH_LIMIT if mode == Mode.SEATED else DOWN_PITCH_LIMIT


func _is_holding_in_rig() -> bool:
	return rig != null and rig.has_active_item_or_phone_hold()


func _update_view_pose() -> void:
	if _camera_first == null or rig == null:
		return
	var model_scale: float = rig.age_scale()
	var stoop: float = rig.stoop_forward()
	var torso_front: float = rig.torso_front_depth()
	if mode == Mode.SEATED:
		var base_y: float = _eye_height - (_hips_height - SEATED_HIPS_HEIGHT)
		var down_t: float = clampf(-_pitch / SEATED_DOWN_PITCH_LIMIT, 0.0, 1.0)
		var base_fwd: float = clampf(EYE_FORWARD + stoop * 0.65, EYE_FORWARD, 0.19)
		var down_fwd: float = clampf(maxf(EYE_FORWARD_DOWN, torso_front + 0.015), EYE_FORWARD_DOWN, SEATED_FORWARD_MAX)
		var fwd: float = lerpf(base_fwd, down_fwd, smoothstep(0.0, 1.0, down_t))
		var eye_y: float = base_y - EYE_NOD_DOWN * down_t
		_camera_first.position = Vector3(0.0, eye_y, 0.0) + Basis(Vector3.UP, _seat_look) * Vector3(0.0, 0.0, -fwd)
		_camera_first.rotation = Vector3(_pitch, _seat_look, 0.0)
		rig.position.z = 0.0
		return

	var roam_t: float = clampf(-_pitch / DOWN_PITCH_LIMIT, 0.0, 1.0)
	var eye_fwd: float = lerpf(EYE_FORWARD, EYE_FORWARD_DOWN, smoothstep(0.0, 1.0, roam_t))
	var roam_y: float = _eye_height - EYE_NOD_DOWN * roam_t
	_camera_first.position = Vector3(0.0, roam_y, -eye_fwd)
	_camera_first.rotation = Vector3(_pitch, 0.0, 0.0)
	if has_view and _first_person and not _focused and _pitch < 0.0:
		var half_fov: float = deg_to_rad(_camera_first.fov * 0.5)
		var slope: float = tan(-_pitch + half_fov - PI * 0.5)
		var dy_collar: float = 0.18 * model_scale
		var dy_torso: float = 0.54 * model_scale
		var need: float = maxf(torso_front - eye_fwd + dy_collar * slope, torso_front - eye_fwd + dy_torso * slope) + BODY_CLEARANCE
		var cap: float = BODY_BACK_HOLD_MAX if _is_holding_in_rig() else BODY_BACK_MAX
		rig.position.z = clampf(need, 0.0, cap)
	else:
		rig.position.z = 0.0
