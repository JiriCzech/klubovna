class_name CharacterItemHold
extends CharacterCardHold
## Holds a hand-held thing of the zombie finale in the right hand (`assets/arena/items.glb`): a pistol, a hatchet or a
## torch, in a fist. The pistol is held with both hands: the left hand closes over the right.
##
## As `CharacterCardHold`: the caller says where the thing should be (`goal`, a world transform of the item) and how
## much the hand takes part (`weight`); `attach` 1 puts the item (`card`) in the hand.
## Item axes (as `arena.py` `build_items` makes them): forward -Z (the barrel, the edge, the beam), up +Y, origin at the
## grip. Hand bone axes: +Y from the wrist to the fingers, -X to the thumb, -Z out of the palm.

enum Kind { PISTOL, HATCHET, TORCH }

## The pistol and the hatchet: forward along the forearm (hand +Y), the grip down through the fist (hand +X).
const SOCKET_GRIP: Transform3D = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0)),
		Vector3(-0.018, 0.082, -0.036))
const SOCKET_HATCHET: Transform3D = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, -1.0, 0.0)),
		Vector3(0.02, 0.080, -0.034))
## The torch lies in the fist, its beam out past the thumb.
const SOCKET_TORCH: Transform3D = Transform3D(Basis(Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0)),
		Vector3(-0.03, 0.078, -0.034))
const CURL_PISTOL: Dictionary[String, float] = {
	"IndexProximal": -28.0, "IndexIntermediate": -42.0,
	"MiddleProximal": -78.0, "MiddleIntermediate": -84.0,
	"RingProximal": -80.0, "RingIntermediate": -86.0,
	"LittleProximal": -82.0, "LittleIntermediate": -86.0,
	"ThumbDistal": -10.0,
}
const CURL_FIST: Dictionary[String, float] = {
	"IndexProximal": -74.0, "IndexIntermediate": -80.0,
	"MiddleProximal": -78.0, "MiddleIntermediate": -84.0,
	"RingProximal": -80.0, "RingIntermediate": -86.0,
	"LittleProximal": -82.0, "LittleIntermediate": -86.0,
	"ThumbDistal": -20.0,
}
## Where the left hand closes over the pistol, in the item's space.
const SUPPORT_POINT: Vector3 = Vector3(-0.045, -0.035, 0.012)

var kind: Kind = Kind.PISTOL
## 0..1: how much the left hand helps (the pistol only).
var support: float = 1.0

var _left_upper: int = -1
var _left_lower: int = -1
var _left_hand: int = -1


func _socket() -> Transform3D:
	match kind:
		Kind.HATCHET:
			return SOCKET_HATCHET
		Kind.TORCH:
			return SOCKET_TORCH
	return SOCKET_GRIP


func _curl() -> Dictionary[String, float]:
	return CURL_PISTOL if kind == Kind.PISTOL else CURL_FIST


func _thumb_aim() -> Vector3:
	return Vector3(-0.45, 0.85, -0.25) if kind == Kind.PISTOL else Vector3.ZERO


## Changes what is held; the grip is measured again on the next frame.
func set_kind(new_kind: Kind) -> void:
	kind = new_kind
	_hand = -1


func _skeleton_changed(old_skeleton: Skeleton3D, new_skeleton: Skeleton3D) -> void:
	super._skeleton_changed(old_skeleton, new_skeleton)
	_left_hand = -1


func _process_modification_with_delta(delta: float) -> void:
	super._process_modification_with_delta(delta)
	if kind != Kind.PISTOL or weight <= 0.001 or support <= 0.001 or card == null or not is_instance_valid(card):
		return
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if _left_hand < 0:
		_left_upper = skel.find_bone("LeftUpperArm")
		_left_lower = skel.find_bone("LeftLowerArm")
		_left_hand = skel.find_bone("LeftHand")
		if _left_upper < 0 or _left_lower < 0 or _left_hand < 0:
			_left_hand = -1
			return
	var amount: float = smoothstep(0.0, 1.0, weight) * clampf(support, 0.0, 1.0)
	var to_skel: Transform3D = skel.global_transform.affine_inverse()
	var item: Transform3D = card.global_transform
	var now: Vector3 = skel.get_bone_global_pose(_left_hand).origin
	CharacterHandRest.solve_arm(skel, _left_upper, _left_lower, _left_hand, now.lerp(to_skel * (item * SUPPORT_POINT), amount))
	# The left palm against the right fist's side, the fingers round the front of the grip.
	var fingers: Vector3 = (to_skel.basis * (item.basis * Vector3(0.0, -0.75, -0.65))).normalized()
	var palm_out: Vector3 = (to_skel.basis * (item.basis * Vector3(-1.0, 0.0, 0.0))).normalized()
	var x_axis: Vector3 = fingers.cross(palm_out).normalized()
	var wanted: Basis = Basis(x_axis, fingers, x_axis.cross(fingers).normalized())
	var pose: Transform3D = skel.get_bone_global_pose(_left_hand)
	var bone_scale: Vector3 = pose.basis.get_scale()
	skel.set_bone_global_pose(_left_hand, Transform3D(pose.basis.orthonormalized().slerp(wanted, amount).scaled_local(bone_scale), pose.origin))
