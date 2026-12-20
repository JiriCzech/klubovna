class_name CharacterAction
extends SkeletonModifier3D
## Fighting and dying on top of the clips (`Idle_Stand`, `Walk_Loop`), for the zombie finale: the shamble of the dead
## (arms forward, a lean, a tilted head), reaching for someone and biting, bracing against an attacker, cowering,
## being hit (springs that throw the torso and the head by the hit's direction) and lying dead (`slack`).
##
## The caller sets the weights (0..1) and the world points; the modifier eases towards them. `CharacterRig.action()`
## puts it right after the posture, so the spring bones, the hand rest and the item hold work on its pose.
## Turns are about the skeleton's own axes (X to the character's left, Y up, the face towards +Z).

enum FallStyle { BACK, FACE, SIDE_LEFT, SIDE_RIGHT, DROP }

const EASE_RATE: float = 9.0
const SPRING_STIFFNESS: float = 150.0
const SPRING_DAMPING: float = 7.0
const SPRING_LIMIT: float = 0.9
const ARM_SIDES: Array[String] = ["Left", "Right"]

## The dead walk: arms forward, a forward lean, the head hanging to one side.
var shamble: float = 0.0
## Both hands go for `reach_point` (world), the torso leans to it.
var reach: float = 0.0
var reach_point: Vector3 = Vector3.ZERO
## Telegraph before a lunge: both hands raised high, torso tensed back.
var warn: float = 0.0
## The head goes for `bite_point` (world).
var bite: float = 0.0
var bite_point: Vector3 = Vector3.ZERO
## Both hands push against `brace_point` (world), the torso leans back and the head turns away.
var brace: float = 0.0
var brace_point: Vector3 = Vector3.ZERO
## Arms up before the face.
var cower: float = 0.0
## Dead on the ground: arms thrown out, knees bent, head to the side.
var slack: float = 0.0
## Which side the head hangs to and how the shamble sways (set once per character).
var quirk: float = 1.0

var _eased: Dictionary[StringName, float] = {&"shamble": 0.0, &"reach": 0.0, &"warn": 0.0, &"bite": 0.0, &"brace": 0.0, &"cower": 0.0, &"slack": 0.0}
var _torso: Vector3 = Vector3.ZERO
var _torso_speed: Vector3 = Vector3.ZERO
var _head: Vector3 = Vector3.ZERO
var _head_speed: Vector3 = Vector3.ZERO
var _fold: float = 0.0
var _twist: float = 0.0
var _stumble: float = 0.0
var _stumble_side: float = 1.0
var _time: float = 0.0
var _bones: Dictionary[String, int] = {}


## A hit from `world_direction` (the way the bullet or the blow travels): the torso (and with `on_head` the head) is
## thrown along it by `strength` (about 1 for a pistol round in the body).
func impulse(world_direction: Vector3, strength: float, on_head: bool = false) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	var local: Vector3 = skel.global_transform.basis.inverse() * world_direction
	local.y = 0.0
	if local.length() < 0.0001:
		local = Vector3(0.0, 0.0, -1.0)
	var axis: Vector3 = Vector3.UP.cross(local.normalized())
	_torso_speed += axis * strength * 6.5
	if on_head:
		_head_speed += axis * strength * 14.0
	else:
		_head_speed += axis * strength * 4.0


## Zone-specific hit pose on top of the spring impulse (`&"head"`, `&"chest"`, `&"shoulder"`, `&"leg"`).
func react_part(zone: StringName, world_direction: Vector3, side_sign: float = 1.0, strength: float = 1.0) -> void:
	match zone:
		&"head":
			impulse(world_direction, 2.2 * strength, true)
		&"chest":
			_fold = 1.0
			impulse(world_direction, 1.15 * strength, false)
		&"shoulder":
			_twist = clampf(side_sign, -1.0, 1.0)
			impulse(world_direction, 0.9 * strength, false)
		&"leg":
			_stumble = 1.0
			_stumble_side = -1.0 if side_sign < 0.0 else 1.0
			impulse(world_direction, 0.55 * strength, false)
		_:
			impulse(world_direction, strength, false)


## Puts every weight at its value at once (a character placed already lying, a test).
func snap() -> void:
	_eased[&"shamble"] = shamble
	_eased[&"reach"] = reach
	_eased[&"warn"] = warn
	_eased[&"bite"] = bite
	_eased[&"brace"] = brace
	_eased[&"cower"] = cower
	_eased[&"slack"] = slack
	_torso = Vector3.ZERO
	_torso_speed = Vector3.ZERO
	_head = Vector3.ZERO
	_head_speed = Vector3.ZERO
	_fold = 0.0
	_twist = 0.0
	_stumble = 0.0


func _skeleton_changed(_old_skeleton: Skeleton3D, _new_skeleton: Skeleton3D) -> void:
	_bones.clear()


func _bone(skel: Skeleton3D, bone_name: String) -> int:
	if not _bones.has(bone_name):
		_bones[bone_name] = skel.find_bone(bone_name)
	return _bones[bone_name]


func _process_modification_with_delta(delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	_time += delta
	var blend: float = 1.0 - exp(-EASE_RATE * delta)
	_eased[&"shamble"] = lerpf(_eased[&"shamble"], shamble, blend)
	_eased[&"reach"] = lerpf(_eased[&"reach"], reach, blend * 1.6)
	_eased[&"warn"] = lerpf(_eased[&"warn"], warn, blend * 2.4)
	_eased[&"bite"] = lerpf(_eased[&"bite"], bite, blend * 1.4)
	_eased[&"brace"] = lerpf(_eased[&"brace"], brace, blend * 1.6)
	_eased[&"cower"] = lerpf(_eased[&"cower"], cower, blend)
	_eased[&"slack"] = lerpf(_eased[&"slack"], slack, blend * 0.7)
	_step_springs(delta)
	_fold = maxf(_fold - 4.2 * delta, 0.0)
	_twist = move_toward(_twist, 0.0, 4.6 * delta)
	_stumble = maxf(_stumble - 3.8 * delta, 0.0)
	var w_shamble: float = _eased[&"shamble"]
	var w_reach: float = _eased[&"reach"]
	var w_warn: float = _eased[&"warn"]
	var w_bite: float = _eased[&"bite"]
	var w_brace: float = _eased[&"brace"]
	var w_cower: float = _eased[&"cower"]
	var w_slack: float = _eased[&"slack"]
	var idle: bool = w_shamble + w_reach + w_warn + w_bite + w_brace + w_cower + w_slack < 0.002
	if idle and _torso.length() < 0.001 and _head.length() < 0.001 \
			and _fold < 0.002 and absf(_twist) < 0.002 and _stumble < 0.002:
		return
	var to_skel: Transform3D = skel.global_transform.affine_inverse()

	# The torso: a lean forward (the dead, reaching, biting, gut fold) or back (bracing, warning wind-up), twist, and hit springs.
	var sway: float = sin(_time * 1.7 + quirk * 2.0)
	var lean: float = w_shamble * (0.20 + 0.04 * sway) + w_reach * 0.22 - w_warn * 0.16 + w_bite * 0.18 - w_brace * 0.22 - w_slack * 0.1 + _fold * 0.42
	_turn(skel, "Spine", Vector3.RIGHT, lean * 0.4)
	_turn(skel, "Chest", Vector3.RIGHT, lean * 0.6)
	if absf(_twist) > 0.002:
		_turn(skel, "Spine", Vector3.UP, _twist * 0.20)
		_turn(skel, "Chest", Vector3.UP, _twist * 0.30)
	if w_shamble > 0.001:
		_turn(skel, "Chest", Vector3.BACK, w_shamble * 0.10 * quirk * sway)
	if _torso.length() > 0.0001:
		_turn(skel, "Spine", _torso.normalized(), _torso.length() * 0.45)
		_turn(skel, "Chest", _torso.normalized(), _torso.length() * 0.55)

	# The arms: from the clip's hands towards each target by its weight.
	for side_index: int in range(ARM_SIDES.size()):
		var side: String = ARM_SIDES[side_index]
		var upper: int = _bone(skel, side + "UpperArm")
		var lower: int = _bone(skel, side + "LowerArm")
		var hand: int = _bone(skel, side + "Hand")
		if upper < 0 or lower < 0 or hand < 0:
			continue
		var outward: float = 1.0 if side == "Left" else -1.0        # +X is the character's left
		var shoulder: Vector3 = skel.get_bone_global_pose(upper).origin
		var length: float = skel.get_bone_global_rest(upper).origin.distance_to(skel.get_bone_global_rest(lower).origin) \
				+ skel.get_bone_global_rest(lower).origin.distance_to(skel.get_bone_global_rest(hand).origin)
		var target: Vector3 = skel.get_bone_global_pose(hand).origin
		var weight: float = 0.0
		if w_shamble > 0.001:
			var lift: float = 0.05 * sin(_time * 2.3 + side_index * 1.9 + quirk)
			var ahead: Vector3 = shoulder + Vector3(-outward * 0.07, -0.10 + lift - 0.06 * float(side_index == 0) * quirk, length * 0.82)
			target = target.lerp(ahead, w_shamble)
			weight = maxf(weight, w_shamble)
		if w_cower > 0.001:
			var face: Vector3 = skel.get_bone_global_pose(_bone(skel, "Head")).origin if _bone(skel, "Head") >= 0 else shoulder
			target = target.lerp(face + Vector3(outward * 0.10, 0.02, 0.24), w_cower)
			weight = maxf(weight, w_cower)
		if w_reach > 0.001:
			var grip: Vector3 = to_skel * reach_point + Vector3(outward * 0.15, -0.04, 0.0)
			target = target.lerp(grip, w_reach)
			weight = maxf(weight, w_reach)
		if w_warn > 0.001:
			var raised: Vector3 = shoulder + Vector3(outward * 0.16, 0.36, length * 0.62)
			target = target.lerp(raised, w_warn)
			weight = maxf(weight, w_warn)
		if w_brace > 0.001:
			var push: Vector3 = to_skel * brace_point + Vector3(outward * 0.13, 0.0, 0.0)
			target = target.lerp(push, w_brace)
			weight = maxf(weight, w_brace)
		if w_slack > 0.001:
			target = target.lerp(shoulder + Vector3(outward * length * 0.85, -length * 0.25, length * 0.25), w_slack)
			weight = maxf(weight, w_slack)
		if weight > 0.001:
			CharacterHandRest.solve_arm(skel, upper, lower, hand, target)

	# The head: hanging to one side, turned to the bite, away from the attacker, and the hit spring.
	var head_bone: int = _bone(skel, "Head")
	if head_bone >= 0:
		var roll: float = w_shamble * (0.30 * quirk + 0.08 * sin(_time * 1.1)) + w_slack * 0.6 * quirk
		if absf(roll) > 0.0001:
			_turn(skel, "Neck", Vector3.BACK, roll * 0.5)
			_turn(skel, "Head", Vector3.BACK, roll * 0.5)
		if w_bite > 0.001:
			_aim_head(skel, head_bone, to_skel * bite_point, w_bite * 0.85)
		if w_brace > 0.001:
			_turn(skel, "Head", Vector3.UP, w_brace * 0.6 * quirk)
			_turn(skel, "Head", Vector3.RIGHT, -w_brace * 0.25)
		if _head.length() > 0.0001:
			_turn(skel, "Neck", _head.normalized(), _head.length() * 0.4)
			_turn(skel, "Head", _head.normalized(), _head.length() * 0.6)

	# Leg stumble: knee buckle on the hit side and pelvis dip.
	if _stumble > 0.002:
		var leg_side: String = "Left" if _stumble_side >= 0.0 else "Right"
		_turn(skel, leg_side + "UpperLeg", Vector3.RIGHT, -0.52 * _stumble)
		_turn(skel, leg_side + "LowerLeg", Vector3.RIGHT, 0.78 * _stumble)
		var hips_bone: int = _bone(skel, "Hips")
		if hips_bone >= 0:
			skel.set_bone_pose_position(hips_bone, skel.get_bone_pose_position(hips_bone) + Vector3.DOWN * 0.11 * _stumble)

	# Dead: the legs give way.
	if w_slack > 0.001:
		for side: String in ["Left", "Right"]:
			var spread: float = 0.16 if side == "Left" else -0.16
			_turn(skel, side + "UpperLeg", Vector3.BACK, spread * w_slack)
			_turn(skel, side + "UpperLeg", Vector3.RIGHT, -0.35 * w_slack)
			_turn(skel, side + "LowerLeg", Vector3.RIGHT, 0.7 * w_slack)


func _step_springs(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_torso_speed += (-SPRING_STIFFNESS * _torso - SPRING_DAMPING * _torso_speed) * dt
	_torso = (_torso + _torso_speed * dt).limit_length(SPRING_LIMIT)
	_head_speed += (-SPRING_STIFFNESS * 1.3 * _head - SPRING_DAMPING * 1.2 * _head_speed) * dt
	_head = (_head + _head_speed * dt).limit_length(SPRING_LIMIT * 1.2)


## Turns the head (with a share for the neck) so its face (+Z) points at `target` (skeleton space), by `amount`.
func _aim_head(skel: Skeleton3D, head_bone: int, target: Vector3, amount: float) -> void:
	var head_pose: Transform3D = skel.get_bone_global_pose(head_bone)
	var face: Vector3 = (head_pose.basis * skel.get_bone_global_rest(head_bone).basis.inverse() * Vector3.BACK).normalized()
	var wanted: Vector3 = (target - head_pose.origin).normalized()
	var axis: Vector3 = face.cross(wanted)
	if axis.length() < 0.0001:
		return
	var angle: float = minf(acos(clampf(face.dot(wanted), -1.0, 1.0)), 1.1) * amount
	_turn(skel, "Neck", axis.normalized(), angle * 0.4)
	_turn(skel, "Head", axis.normalized(), angle * 0.6)


## Turns `bone_name` about `axis` of the skeleton, through the bone's own origin, by `angle` radians (as
## `CharacterPosture._turn`).
func _turn(skel: Skeleton3D, bone_name: String, axis: Vector3, angle: float) -> void:
	var bone: int = _bone(skel, bone_name)
	if bone < 0 or absf(angle) < 0.00001:
		return
	var parent: int = skel.get_bone_parent(bone)
	var parent_rot: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		parent_rot = skel.get_bone_global_pose(parent).basis.get_rotation_quaternion()
	var local_turn: Quaternion = parent_rot.inverse() * Quaternion(axis.normalized(), angle) * parent_rot
	skel.set_bone_pose_rotation(bone, (local_turn * skel.get_bone_pose_rotation(bone)).normalized())


## The rig's transform while falling dead: turned about the feet by `amount` (0 standing, 1 lying) according to
## `style` (`FallStyle.BACK`, `FACE`, `SIDE_LEFT`, `SIDE_RIGHT`, or fast-drop `DROP` for head kills).
static func fall_transform(standing: Transform3D, fall_direction: Vector3, amount: float, style: int = 0) -> Transform3D:
	var t: float = clampf(amount, 0.0, 1.0)
	var eased: float = (1.0 - pow(1.0 - t, 2.2)) if style == FallStyle.DROP else (t * t * (3.0 - 2.0 * t))
	var turn: Basis = Basis.IDENTITY
	var lift: float = 0.10
	match style:
		FallStyle.FACE:
			turn = Basis(Vector3.UP, deg_to_rad(10.0) * eased) * Basis(Vector3.RIGHT, eased * deg_to_rad(85.0))
			lift = 0.11
		FallStyle.SIDE_LEFT:
			turn = Basis(Vector3.UP, deg_to_rad(28.0) * eased) * Basis(Vector3.BACK, eased * deg_to_rad(86.0))
			lift = 0.11
		FallStyle.SIDE_RIGHT:
			turn = Basis(Vector3.UP, deg_to_rad(-28.0) * eased) * Basis(Vector3.BACK, -eased * deg_to_rad(86.0))
			lift = 0.11
		FallStyle.DROP:
			turn = Basis(Vector3.RIGHT, -eased * deg_to_rad(84.0))
			lift = 0.09
		_:
			var flat: Vector3 = Vector3(fall_direction.x, 0.0, fall_direction.z)
			if flat.length() < 0.001:
				flat = -standing.basis.z
			var axis: Vector3 = Vector3.UP.cross(flat.normalized()).normalized()
			turn = Basis(axis, eased * deg_to_rad(86.0))
			lift = 0.10
	return Transform3D(turn * standing.basis, standing.origin + Vector3.UP * lift * eased)
