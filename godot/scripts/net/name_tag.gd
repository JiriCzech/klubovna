class_name NameTag
extends Label3D
## Another real player's name over their head, or in the solo game a friend's once they have said it. It comes up
## only while the local player looks at them.

const ABOVE_EYES: float = 0.36
const LOOK_ANGLE_DEG: float = 9.0
const FAR: float = 16.0
const FADE_PER_SEC: float = 5.0

var _holder: PlayerController = null


func setup(holder: PlayerController, player_name: String) -> void:
	_holder = holder
	text = player_name
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fixed_size = true
	pixel_size = 0.0014
	font_size = 34
	outline_size = 10
	modulate = Color(UiKit.COL_TEXT, 0.0)
	outline_modulate = Color(0.0, 0.0, 0.0, 0.0)
	visible = false


## `eye`, `direction`: how the local player looks. `gone`: this player has no name to show now (dead, driven away).
func seen_from(eye: Vector3, direction: Vector3, gone: bool, delta: float) -> void:
	if _holder == null or not is_instance_valid(_holder):
		return
	var head: Vector3 = _holder.eye_position()
	var way: Vector3 = head - Vector3.UP * 0.25 - eye
	var looked_at: bool = not gone and _holder.visible and way.length() < FAR \
			and (way.length() < 0.6 or direction.angle_to(way) < deg_to_rad(LOOK_ANGLE_DEG) + atan(0.35 / way.length()))
	var shown: float = move_toward(modulate.a, 1.0 if looked_at else 0.0, delta * FADE_PER_SEC)
	modulate.a = shown
	outline_modulate.a = shown * 0.8
	visible = shown > 0.0
	global_position = head + Vector3.UP * ABOVE_EYES
