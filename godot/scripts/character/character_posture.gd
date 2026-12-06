class_name CharacterPosture
extends SkeletonModifier3D
## Posture of an age on top of the animation (`CharacterAge`): the back bends forward by `stoop_degrees`
## (Spine and Chest share it), the neck and the head turn back by most of it so the gaze stays nearly level,
## and the shoulders round forward. The upper arms keep their direction in skeleton space, so the arms hang or reach
## as the animation has them and only move with the shoulders (an arm turned with the chest would swing the hands
## forward and down: at 80 a seated character's fingers fell below what the hand rest can lift onto the table).
## `head_scale` scales the Head bone, so the head and everything worn on it.
## The rig adds it before its other modifiers: the hand rest, the card and the phone hold then work on the
## stooped pose. The turns are about the skeleton's own axes (X across the body, Y up, the face towards +Z),
## through each bone's origin, so the roll of a bone does not matter.

const SPINE_SHARE: float = 0.4
const CHEST_SHARE: float = 0.6
const NECK_SHARE: float = 0.45
const HEAD_SHARE: float = 0.4
const SHOULDER_SHARE: float = 0.5
const ARM_BONES: Array[String] = ["LeftUpperArm", "RightUpperArm"]

var stoop_degrees: float = 0.0
var head_scale: float = 1.0


func _process_modification_with_delta(_delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if stoop_degrees != 0.0:
		var bend: float = deg_to_rad(stoop_degrees)
		var arm_rots: Array[Quaternion] = []
		for arm_name: String in ARM_BONES:
			arm_rots.append(_global_rotation(skel, arm_name))
		_turn(skel, "Spine", Vector3.RIGHT, bend * SPINE_SHARE)
		_turn(skel, "Chest", Vector3.RIGHT, bend * CHEST_SHARE)
		_turn(skel, "Neck", Vector3.RIGHT, -bend * NECK_SHARE)
		_turn(skel, "Head", Vector3.RIGHT, -bend * HEAD_SHARE)
		_turn(skel, "LeftShoulder", Vector3.UP, -bend * SHOULDER_SHARE)
		_turn(skel, "RightShoulder", Vector3.UP, bend * SHOULDER_SHARE)
		for i: int in range(ARM_BONES.size()):
			_hold(skel, ARM_BONES[i], arm_rots[i])
	var head: int = skel.find_bone("Head")
	if head >= 0:
		skel.set_bone_pose_scale(head, Vector3.ONE * head_scale)


## The bone's rotation in skeleton space (identity when the skeleton has no such bone).
func _global_rotation(skel: Skeleton3D, bone_name: String) -> Quaternion:
	var bone: int = skel.find_bone(bone_name)
	if bone < 0:
		return Quaternion.IDENTITY
	return skel.get_bone_global_pose(bone).basis.get_rotation_quaternion()


## Gives `bone_name` the rotation `global_rot` in skeleton space again, whatever its parents turned.
func _hold(skel: Skeleton3D, bone_name: String, global_rot: Quaternion) -> void:
	var bone: int = skel.find_bone(bone_name)
	if bone < 0:
		return
	var parent: int = skel.get_bone_parent(bone)
	var parent_rot: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		parent_rot = skel.get_bone_global_pose(parent).basis.get_rotation_quaternion()
	skel.set_bone_pose_rotation(bone, (parent_rot.inverse() * global_rot).normalized())


## Turns `bone_name` about `axis` of the skeleton, through the bone's own origin, by `angle` radians.
func _turn(skel: Skeleton3D, bone_name: String, axis: Vector3, angle: float) -> void:
	var bone: int = skel.find_bone(bone_name)
	if bone < 0:
		return
	var parent: int = skel.get_bone_parent(bone)
	var parent_rot: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		parent_rot = skel.get_bone_global_pose(parent).basis.get_rotation_quaternion()
	var local_turn: Quaternion = parent_rot.inverse() * Quaternion(axis, angle) * parent_rot
	skel.set_bone_pose_rotation(bone, (local_turn * skel.get_bone_pose_rotation(bone)).normalized())
