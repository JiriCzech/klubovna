class_name CharacterArmReach
extends SkeletonModifier3D
## One arm reaches for a point in the world (a key in a lock, a wall switch): two-bone IK on top of the animation,
## blended in by `weight`. Add it under the character's skeleton, set `target`, then move `weight` between 0 and 1.

## "Right" or "Left".
var side: String = "Right"
## The point the wrist goes to, in world space.
var target: Vector3 = Vector3.ZERO
## 0 = the animation's own arm, 1 = the wrist on `target` (or as near as the arm reaches).
var weight: float = 0.0

var _upper: int = -1
var _lower: int = -1
var _hand: int = -1


func _skeleton_changed(_old_skeleton: Skeleton3D, _new_skeleton: Skeleton3D) -> void:
	_upper = -1


func _process_modification_with_delta(_delta: float) -> void:
	if weight <= 0.001:
		return
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if _upper < 0:
		_upper = skel.find_bone(side + "UpperArm")
		_lower = skel.find_bone(side + "LowerArm")
		_hand = skel.find_bone(side + "Hand")
	if _upper < 0 or _lower < 0 or _hand < 0:
		return
	var wrist: Vector3 = skel.get_bone_global_pose(_hand).origin
	var goal: Vector3 = skel.global_transform.affine_inverse() * target
	CharacterHandRest.solve_arm(skel, _upper, _lower, _hand, wrist.lerp(goal, clampf(weight, 0.0, 1.0)))
