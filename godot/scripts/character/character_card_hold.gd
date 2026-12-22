class_name CharacterCardHold
extends SkeletonModifier3D
## Holds a playing card in the right hand: the hand closes to a loose fist and the card stands above
## it, pinched between the thumb and the side of the index finger, its face to the holder.
##
## Works on top of the animation and of `CharacterHandRest`. The caller says where the card should
## be (`goal`, a world transform of the card) and how much the hand takes part (`weight`). The arm
## reaches as far as it can; the card itself is placed here, between `goal` and the hand (`attach`),
## so a card on its way to or from the hand never jumps and a held card never leaves the fingers.
##
## Card axes (as `CardArt` builds it): X along the width, +Y out of the face, -Z to the top edge.
## Hand bone axes: +Y from the wrist to the fingers, -X to the thumb, -Z out of the palm.
##
## The sockets are measured on the hero's hand; `socket()` scales them to the hand of the skeleton (a woman's hand
## is 0.88 to 0.95 of it), so every hand pinches the card the same way.

## The card in the space of the hero's hand bone: face to the thumb side, top edge beyond the knuckles.
const SOCKET: Transform3D = Transform3D(
		Basis(Vector3(0.0, 0.0, 1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0)), Vector3(-0.062, 0.128, -0.014))
## The fist: bone (without "Right") -> turn about the bone's own X axis in degrees; negative closes the finger.
const CURL: Dictionary[String, float] = {
	"IndexProximal": -62.0, "IndexIntermediate": -74.0,
	"MiddleProximal": -66.0, "MiddleIntermediate": -78.0,
	"RingProximal": -70.0, "RingIntermediate": -80.0,
	"LittleProximal": -74.0, "LittleIntermediate": -82.0,
	"ThumbDistal": -8.0,
}
## Where the first bone of the thumb points, in the space of the hand bone: up along the face of the card.
const THUMB_AIM: Vector3 = Vector3(-0.30, 0.94, 0.14)
## Part of the hand's turn about the forearm that the forearm takes over, so the wrist is not wrung.
const FOREARM_TWIST: float = 0.5
## The hero's palm the sockets are measured on: RightHand to RightMiddleProximal at rest, in metres.
const SOCKET_PALM: float = 0.08562

## Where the card should be, in the world (no scale).
var goal: Transform3D = Transform3D.IDENTITY
## 0 = the hand is left as animated, 1 = the hand holds the card at `goal` (as far as the arm reaches).
var weight: float = 0.0
## 0 = the card is at `goal`, 1 = the card is in the hand.
var attach: float = 0.0
## The card that is placed every frame, or null.
var card: Node3D = null

var _upper: int = -1
var _lower: int = -1
var _hand: int = -1
var _fingers: Dictionary[int, Quaternion] = {}       # bone -> its local rotation in the grip
var _hand_scale: float = 0.0                          # 0 = not measured on this skeleton yet


## Where the held thing sits in the space of the hand bone, scaled to this skeleton's hand.
func socket() -> Transform3D:
	var place: Transform3D = _socket()
	return Transform3D(place.basis, place.origin * hand_scale())


## The held thing's place on the hero's hand (a subclass holds something else).
func _socket() -> Transform3D:
	return SOCKET


## This skeleton's hand against the hero's (the palm's length), 1 without a skeleton or its bones.
func hand_scale() -> float:
	if _hand_scale > 0.0:
		return _hand_scale
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return 1.0
	var hand: int = skel.find_bone("RightHand")
	var knuckle: int = skel.find_bone("RightMiddleProximal")
	if hand < 0 or knuckle < 0:
		return 1.0
	_hand_scale = skel.get_bone_global_rest(hand).origin.distance_to(skel.get_bone_global_rest(knuckle).origin) / SOCKET_PALM
	return _hand_scale


## The grip's finger turns, bone (without "Right") -> degrees about the bone's X axis.
func _curl() -> Dictionary[String, float]:
	return CURL


## Where the first bone of the thumb points, in the space of the hand bone.
func _thumb_aim() -> Vector3:
	return THUMB_AIM


## Lets go of the card at once and leaves the hand to the animation.
func drop() -> void:
	card = null
	weight = 0.0
	attach = 0.0


## The right shoulder joint in the world, as animated (for choosing a `goal` the arm can reach).
func shoulder_world() -> Vector3:
	return _bone_world("RightUpperArm")


## The right arm's length in the world from the shoulder joint to the wrist (rest pose), 0 without a skeleton.
func arm_length() -> float:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return 0.0
	var joints: Array[Vector3] = []
	for bone_name: String in ["RightUpperArm", "RightLowerArm", "RightHand"]:
		var bone: int = skel.find_bone(bone_name)
		if bone < 0:
			return 0.0
		joints.append(skel.global_transform * skel.get_bone_global_rest(bone).origin)
	return joints[0].distance_to(joints[1]) + joints[1].distance_to(joints[2])


## A point between the eyes in the world, as animated.
func eye_world() -> Vector3:
	return _bone_world("Head") + Vector3.UP * 0.07


func _bone_world(bone_name: String) -> Vector3:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return global_position
	var bone: int = skel.find_bone(bone_name)
	if bone < 0:
		return skel.global_position
	return skel.global_transform * skel.get_bone_global_pose(bone).origin


func _skeleton_changed(_old_skeleton: Skeleton3D, _new_skeleton: Skeleton3D) -> void:
	_hand = -1
	_hand_scale = 0.0
	_fingers.clear()


func _process_modification_with_delta(_delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if _hand < 0:
		_find_bones(skel)
		if _hand < 0:
			return
	var to_world: Transform3D = skel.global_transform
	if weight > 0.001:
		var amount: float = smoothstep(0.0, 1.0, weight)
		var now: Transform3D = skel.get_bone_global_pose(_hand)
		# The goal in the skeleton's space without the model's scale (an age's height), then the socket in the hand's
		# own units: the hand goes where the card below is drawn.
		var goal_local: Transform3D = to_world.affine_inverse() * goal
		var wanted: Transform3D = Transform3D(goal_local.basis.orthonormalized(), goal_local.origin) * socket().affine_inverse()
		var target: Transform3D = now.orthonormalized().interpolate_with(wanted, amount)
		_reach(skel, target.origin)
		_turn_hand(skel, target.basis)
		for bone: int in _fingers:
			skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone).slerp(_fingers[bone], amount))
	if card != null and is_instance_valid(card):
		var in_hand: Transform3D = (to_world * skel.get_bone_global_pose(_hand) * socket()).orthonormalized()
		card.global_transform = goal.interpolate_with(in_hand, clampf(attach, 0.0, 1.0))


## Brings the wrist to `target` (skeleton space), as far as the arm goes.
func _reach(skel: Skeleton3D, target: Vector3) -> void:
	CharacterHandRest.solve_arm(skel, _upper, _lower, _hand, target)


## Gives the hand its orientation; the forearm takes a part of the turn about its own length.
func _turn_hand(skel: Skeleton3D, hand_basis: Basis) -> void:
	var lower: Transform3D = skel.get_bone_global_pose(_lower)
	var wrist: Vector3 = skel.get_bone_global_pose(_hand).origin
	var rest_relation: Basis = skel.get_bone_rest(_hand).basis.orthonormalized()
	var turn: Quaternion = (lower.basis.orthonormalized().inverse() * hand_basis * rest_relation.inverse()).get_rotation_quaternion()
	var twist: float = 2.0 * atan2(turn.y, turn.w)       # the part of the turn about the forearm's Y axis
	if twist > PI:
		twist -= TAU
	elif twist < -PI:
		twist += TAU
	skel.set_bone_global_pose(_lower, Transform3D(lower.basis * Basis(Vector3.UP, twist * FOREARM_TWIST), lower.origin))
	skel.set_bone_global_pose(_hand, Transform3D(hand_basis, wrist))


func _find_bones(skel: Skeleton3D) -> void:
	_upper = skel.find_bone("RightUpperArm")
	_lower = skel.find_bone("RightLowerArm")
	var hand: int = skel.find_bone("RightHand")
	if _upper < 0 or _lower < 0 or hand < 0:
		return
	_fingers.clear()
	var curl: Dictionary[String, float] = _curl()
	for bone_name: String in curl:
		var bone: int = skel.find_bone("Right" + bone_name)
		if bone >= 0:
			_fingers[bone] = skel.get_bone_rest(bone).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, deg_to_rad(curl[bone_name]))
	var thumb: int = skel.find_bone("RightThumbProximal")
	if thumb >= 0 and _thumb_aim() != Vector3.ZERO:      # zero: the thumb keeps its curl from `_curl()`
		var rest: Basis = skel.get_bone_rest(thumb).basis.orthonormalized()
		_fingers[thumb] = (Basis(Quaternion(rest.y, _thumb_aim().normalized())) * rest).get_rotation_quaternion()
	_hand = hand
