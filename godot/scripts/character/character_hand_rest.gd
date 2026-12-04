class_name CharacterHandRest
extends SkeletonModifier3D
## Rests both hands on a horizontal surface such as a table top.
##
## A small two-bone IK correction on top of the animation: the wrist moves straight up or down until
## the lowest bone of the hand and fingers lies just above the surface. The sitting clip was made for
## one body and one table height, so without this the hands sink into the table on some bodies and
## hover above it on others.

## Height of a bone centre above the surface: about half the thickness of a finger.
const CLEARANCE: float = 0.016
## How far a reaching hand goes towards its goal (1 = all the way, as far as the arm allows).
const REACH_AMOUNT: float = 0.85
## A reaching hand stays this high above the surface.
const REACH_LIFT: float = 0.06
## Largest correction; beyond this the hand is not at the surface at all.
const MAX_SHIFT: float = 0.14
const SIDES: PackedStringArray = ["Left", "Right"]

## World height (Y) of the surface.
var surface_height: float = 0.0

var _arms: Array[Dictionary] = []
var _reach_point: Vector3 = Vector3.ZERO
var _reach_total: float = 0.0
var _reach_left: float = 0.0
var _reach_arm: int = -1


## One hand (the nearer one) moves towards a point in the world and comes back, in `seconds`.
func reach(world_point: Vector3, seconds: float) -> void:
	_reach_point = Vector3(world_point.x, maxf(world_point.y, surface_height) + REACH_LIFT, world_point.z)
	_reach_total = maxf(seconds, 0.05)
	_reach_left = _reach_total
	_reach_arm = -1


func _skeleton_changed(_old_skeleton: Skeleton3D, _new_skeleton: Skeleton3D) -> void:
	_arms.clear()


func _process_modification_with_delta(delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if _arms.is_empty():
		_find_bones(skel)
	var to_world: Transform3D = skel.global_transform
	var up: Vector3 = to_world.basis.inverse() * Vector3.UP      # world up in skeleton space, scaled to skeleton units
	var reach_weight: float = 0.0
	if _reach_left > 0.0 and not _arms.is_empty():
		_reach_left = maxf(_reach_left - delta, 0.0)
		reach_weight = sin(PI * (1.0 - _reach_left / _reach_total)) * REACH_AMOUNT
		if _reach_arm == -1:
			var nearest: float = INF
			for index: int in range(_arms.size()):
				var gap: float = (to_world * skel.get_bone_global_pose(_arms[index]["hand"]).origin).distance_to(_reach_point)
				if gap < nearest:
					nearest = gap
					_reach_arm = index
	for arm_index: int in range(_arms.size()):
		var arm: Dictionary = _arms[arm_index]
		var lowest: float = INF
		for bone: int in arm["hand_bones"]:
			lowest = minf(lowest, (to_world * skel.get_bone_global_pose(bone).origin).y)
		var shift: float = clampf(surface_height + CLEARANCE - lowest, -MAX_SHIFT, MAX_SHIFT)
		var hand: Transform3D = skel.get_bone_global_pose(arm["hand"])
		var target: Vector3 = hand.origin + up * shift
		if arm_index == _reach_arm and reach_weight > 0.001:
			target = target.lerp(to_world.affine_inverse() * _reach_point, reach_weight)
		elif absf(shift) < 0.0005:
			continue
		solve_arm(skel, arm["upper"], arm["lower"], arm["hand"], target)


func _find_bones(skel: Skeleton3D) -> void:
	for side: String in SIDES:
		var upper: int = skel.find_bone(side + "UpperArm")
		var lower: int = skel.find_bone(side + "LowerArm")
		var hand: int = skel.find_bone(side + "Hand")
		if upper < 0 or lower < 0 or hand < 0:
			continue
		var hand_bones: PackedInt32Array = PackedInt32Array([hand])
		var queue: PackedInt32Array = skel.get_bone_children(hand)
		while not queue.is_empty():
			var bone: int = queue[queue.size() - 1]
			queue.remove_at(queue.size() - 1)
			hand_bones.append(bone)
			queue.append_array(skel.get_bone_children(bone))
		_arms.append({"upper": upper, "lower": lower, "hand": hand, "hand_bones": hand_bones})


## Two-bone IK in skeleton space: bend shoulder and elbow so the wrist lands on `target` (or as near
## as the arm reaches). The hand keeps its orientation. For use inside a skeleton modifier.
static func solve_arm(skel: Skeleton3D, upper_bone: int, lower_bone: int, hand_bone: int, target: Vector3) -> void:
	var upper: Transform3D = skel.get_bone_global_pose(upper_bone)
	var lower: Transform3D = skel.get_bone_global_pose(lower_bone)
	var hand: Transform3D = skel.get_bone_global_pose(hand_bone)
	var a: Vector3 = upper.origin
	var b: Vector3 = lower.origin
	var c: Vector3 = hand.origin
	var upper_length: float = (b - a).length()
	var lower_length: float = (c - b).length()
	var bend_axis: Vector3 = (c - a).cross(b - a)
	if upper_length < 0.001 or lower_length < 0.001 or bend_axis.length() < 0.000001:
		return
	bend_axis = bend_axis.normalized()
	var span: float = clampf((target - a).length(), absf(upper_length - lower_length) + 0.001, upper_length + lower_length - 0.001)
	var to_hand: Vector3 = (c - a).normalized()
	var to_target: Vector3 = (target - a).normalized()
	var shoulder_now: float = acos(clampf(to_hand.dot((b - a).normalized()), -1.0, 1.0))
	var elbow_now: float = acos(clampf((a - b).normalized().dot((c - b).normalized()), -1.0, 1.0))
	var shoulder_new: float = acos(clampf((upper_length * upper_length + span * span - lower_length * lower_length) / (2.0 * upper_length * span), -1.0, 1.0))
	var elbow_new: float = acos(clampf((upper_length * upper_length + lower_length * lower_length - span * span) / (2.0 * upper_length * lower_length), -1.0, 1.0))
	# Bend inside the arm's own plane first, then swing the whole arm onto the target direction.
	var bend_shoulder: Basis = Basis(bend_axis, shoulder_new - shoulder_now)
	var bend_elbow: Basis = Basis(bend_axis, elbow_new - elbow_now)
	var swing: Basis = Basis.IDENTITY
	var swing_axis: Vector3 = to_hand.cross(to_target)
	if swing_axis.length() > 0.000001:
		swing = Basis(swing_axis.normalized(), acos(clampf(to_hand.dot(to_target), -1.0, 1.0)))
	var upper_turn: Basis = swing * bend_shoulder
	var lower_turn: Basis = swing * bend_elbow * bend_shoulder
	var elbow: Vector3 = a + upper_turn * (b - a)
	var wrist: Vector3 = elbow + lower_turn * (c - b)
	skel.set_bone_global_pose(upper_bone, Transform3D(upper_turn * upper.basis, a))
	skel.set_bone_global_pose(lower_bone, Transform3D(lower_turn * lower.basis, elbow))
	skel.set_bone_global_pose(hand_bone, Transform3D(hand.basis, wrist))
