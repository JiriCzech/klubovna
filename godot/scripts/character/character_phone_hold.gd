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


func _socket() -> Transform3D:
	return PHONE_SOCKET


func _curl() -> Dictionary[String, float]:
	return PHONE_CURL


func _thumb_aim() -> Vector3:
	return PHONE_THUMB_AIM
