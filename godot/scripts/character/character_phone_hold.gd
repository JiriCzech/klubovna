class_name CharacterPhoneHold
extends CharacterCardHold
## Holds the phone in the right hand, a cradle grip: the phone's back lies on the palm, the fingers go
## across its back and come round its left edge, the thumb runs up along its right edge.
##
## The arm solve, `goal`, `weight` and `attach` work as in `CharacterCardHold`; `card` is the phone.
## Phone axes (as `PhoneDevice` builds it): X along the width, Y up along the phone, +Z out of the screen.
## The right hand bone of the character, measured (2026-12-05): the fingers point along +Y (knuckles at
## y 0.085 m, middle joints at 0.118 m), the thumb is on the -X side, the palm faces -Z (the fingers curl
## towards -Z). So the phone's -X runs along the fingers, its +Y towards the thumb, its screen along -Z.

## The phone in the space of the hand bone: its left edge at the fingers' middle joints, the hand
## on its lower half (the little finger under its bottom edge), its back 2.15 cm in front of the bones
## (clear of the thick ball of the thumb).
const PHONE_SOCKET: Transform3D = Transform3D(
		Basis(Vector3(0.0, -1.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0)), Vector3(-0.05, 0.080, -0.026))
## The cradle: finger turns about each bone's X axis (negative closes the finger): the knuckles nearly
## flat on the back, the last bones bent forwards beside the left edge, not over the glass.
const PHONE_CURL: Dictionary[String, float] = {
	"IndexProximal": -12.0, "IndexIntermediate": -40.0,
	"MiddleProximal": -14.0, "MiddleIntermediate": -42.0,
	"RingProximal": -16.0, "RingIntermediate": -44.0,
	"LittleProximal": -20.0, "LittleIntermediate": -50.0,
	"ThumbDistal": -6.0,
}
## The thumb's first bone points up the phone (hand -X), away from its edge and back behind the glass.
const PHONE_THUMB_AIM: Vector3 = Vector3(-0.85, -0.25, 0.45)
## Riding with the view, the arm stays this much bent, and its elbow hangs this way (body frame: right, up, ahead).
const RIDE_REACH: float = 0.93
const RIDE_ELBOW: Vector3 = Vector3(0.55, -1.0, 0.0)

## The camera mode: the phone stands before the eyes wherever they look, and the arm turns with the view as one piece
## (the shoulder goes along), so the hand never lets go of the phone and the wrist is never wrung. 0 = the arm as
## animated, 1 = all the way.
var ride: float = 0.0
## Turns the body's directions into the view's (world), and where the eyes are.
var ride_turn: Basis = Basis.IDENTITY
var ride_eye: Vector3 = Vector3.ZERO


func drop() -> void:
	super()
	ride = 0.0


func _reach(skel: Skeleton3D, target: Vector3) -> void:
	super(skel, target)
	if ride <= 0.001:
		return
	var to_world: Transform3D = skel.global_transform
	var turn: Basis = (to_world.basis.inverse() * ride_turn * to_world.basis).orthonormalized()      # in skeleton space
	var eye: Vector3 = to_world.affine_inverse() * ride_eye
	var rest_upper: Transform3D = skel.get_bone_global_rest(_upper)
	var rest_lower: Transform3D = skel.get_bone_global_rest(_lower)
	var rest_hand: Transform3D = skel.get_bone_global_rest(_hand)
	var upper_length: float = rest_upper.origin.distance_to(rest_lower.origin)
	var lower_length: float = rest_lower.origin.distance_to(rest_hand.origin)
	var shoulder: Vector3 = eye + turn * (rest_upper.origin - eye)
	var reach: float = (upper_length + lower_length) * RIDE_REACH
	var way: Vector3 = target - shoulder
	if way.length() > reach:
		shoulder += way.normalized() * (way.length() - reach)
		way = target - shoulder
	var along: Vector3 = way.normalized()
	var span: float = way.length()
	# The body looks along +Z in the skeleton's space, its right side is -X.
	var pole: Vector3 = turn * Vector3(-RIDE_ELBOW.x, RIDE_ELBOW.y, RIDE_ELBOW.z)
	pole = (pole - along * pole.dot(along)).normalized()
	var ahead: float = (upper_length * upper_length - lower_length * lower_length + span * span) / (2.0 * span)
	var elbow: Vector3 = shoulder + along * ahead + pole * sqrt(maxf(upper_length * upper_length - ahead * ahead, 0.0))
	_ride_bone(skel, _upper, _aimed(turn, rest_upper, rest_lower.origin - rest_upper.origin, elbow - shoulder), shoulder)
	_ride_bone(skel, _lower, _aimed(turn, rest_lower, rest_hand.origin - rest_lower.origin, target - elbow), elbow)
	skel.set_bone_global_pose(_hand, Transform3D(skel.get_bone_global_pose(_hand).basis, skel.get_bone_global_pose(_hand).origin.lerp(target, ride)))


## A bone turned from its rest (turned with the view) the shortest way so that it points along `to`.
static func _aimed(turn: Basis, rest: Transform3D, from: Vector3, to: Vector3) -> Basis:
	return Basis(Quaternion((turn * from).normalized(), to.normalized())) * turn * rest.basis


func _ride_bone(skel: Skeleton3D, bone: int, basis_goal: Basis, origin_goal: Vector3) -> void:
	skel.set_bone_global_pose(bone, skel.get_bone_global_pose(bone).interpolate_with(Transform3D(basis_goal, origin_goal), ride))


func _socket() -> Transform3D:
	return PHONE_SOCKET


func _curl() -> Dictionary[String, float]:
	return PHONE_CURL


func _thumb_aim() -> Vector3:
	return PHONE_THUMB_AIM
