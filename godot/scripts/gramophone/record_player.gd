class_name RecordPlayer
extends Node3D
## The gramophone on the chest: the turntable (platter, tonearm with its cue lever, start button, speed switch,
## dust lid), the crate of records in their sleeves and the speaker. The player stands at it (station focus) and
## plays a record by hand with a pointer: press on a sleeve and drag up to pull the record out, lay it on the
## platter, start the motor, swing the arm over the record and lower the needle with the cue lever. The side plays
## to its end, then the arm returns on its own. [F] or the right button turns the record over.
##
## The rules are `TurntableState` (it lives in `ClubhouseState` and ticks there); this node shows the state, turns
## the pointer into requests and plays the sound. The music keeps playing when the player walks away.

const FOCUS_FOV: float = 48.0
## Pointer pixels per pixel of mouse motion.
const POINTER_SPEED: float = 1.0
## Dragging the pointer this far up pulls a record all the way out of its sleeve.
const PULL_PIXELS: float = 170.0
## The record in the hand floats this high above the platter.
const HOVER_HEIGHT: float = 0.07
## Within this distance of the spindle the record in the hand snaps over it.
const SNAP_RADIUS: float = 0.045
const PLACE_SEC: float = 0.28
const FLIP_SEC: float = 0.42
const BUTTON_PRESS_SEC: float = 0.12
## How far a pulled sleeve rises out of the crate before the record slides out of it.
const SLEEVE_RISE: float = 0.09
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"tt_button": preload("res://assets/sounds/tt_button.wav"),
	&"tt_needle_drop": preload("res://assets/sounds/tt_needle_drop.wav"),
	&"tt_needle_lift": preload("res://assets/sounds/tt_needle_lift.wav"),
	&"tt_scratch": preload("res://assets/sounds/tt_scratch.wav"),
	&"tt_runout_click": preload("res://assets/sounds/tt_runout_click.wav"),
	&"tt_arm_return": preload("res://assets/sounds/tt_arm_return.wav"),
	&"tt_lid": preload("res://assets/sounds/tt_lid.wav"),
	&"sleeve_slide": preload("res://assets/sounds/sleeve_slide.wav"),
	&"record_place": preload("res://assets/sounds/record_place.wav"),
	&"record_flip": preload("res://assets/sounds/record_flip.wav"),
}
const MOTOR_SOUND: AudioStream = preload("res://assets/sounds/tt_motor.wav")
const CRACKLE_SOUND: AudioStream = preload("res://assets/sounds/tt_crackle.wav")
## What the turntable's state reports -> the sound it makes.
const SOUND_OF: Dictionary[StringName, StringName] = {
	&"needle_down": &"tt_needle_drop", &"needle_up": &"tt_needle_lift", &"scratch": &"tt_scratch",
	&"motor_on": &"tt_button", &"motor_off": &"tt_button", &"speed": &"tt_button", &"lid_open": &"tt_lid",
	&"lid_close": &"tt_lid", &"record_out": &"sleeve_slide", &"record_in": &"sleeve_slide",
	&"record_placed": &"record_place", &"record_lifted": &"record_place", &"flipped": &"record_flip",
	&"runout_click": &"tt_runout_click", &"arm_return": &"tt_arm_return", &"arm_rest": &"tt_needle_lift",
}
const VOLUMES: Dictionary[StringName, float] = {&"tt_needle_drop": -4.0, &"tt_runout_click": -6.0, &"tt_arm_return": -2.0}
const MUSIC_DB: float = -3.0
## The music is put back on the groove when it drifts further than this (a frame hitch: game time stops, sound
## plays on) ...
const MUSIC_DRIFT_SEC: float = 0.35
## ... and not again for this long: the playback position reads the new place only after the next mix.
const MUSIC_SETTLE_MSEC: int = 600
const CRACKLE_DB: float = -9.0
const MOTOR_DB: float = -12.0
const VINYL_SHADER: Shader = preload("res://shaders/vinyl.gdshader")

signal hint_changed

var state: TurntableState = null
## The pointer in viewport pixels while the player stands at the gramophone.
var pointer: Vector2 = Vector2.ZERO
## What the pointer is over: "sleeve:<id>", "platter", "arm", "cue", "button", "speed", "lid" or "".
var hover: String = ""
## How often each sound has played (tests).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _devices: RoomDevices = null
var _frame: Transform3D = Transform3D.IDENTITY          # the turntable's frame (room coordinates)
var _crate: Transform3D = Transform3D.IDENTITY          # the record crate's frame
var _crate_info: Dictionary = {}
var _platter_center: Vector3 = Vector3.ZERO             # turntable-local, on the deck
var _record_y: float = 0.124                            # turntable-local height of a record's underside
var _record_radius: float = 0.1515
var _record_thickness: float = 0.002
var _sleeve_size: float = 0.315
var _sleeve_thickness: float = 0.004
var _pivot: Vector3 = Vector3.ZERO
var _arm_length: float = 0.232
var _arm_rest: float = -PI * 0.5
var _arm_lift: float = 0.007
var _platter_rest: Transform3D = Transform3D.IDENTITY
var _focused: bool = false
var _camera_override: Camera3D = null

var _record: MeshInstance3D = null
var _record_material: ShaderMaterial = null
var _record_shown: int = -1                             # which record the disc shows
var _sleeves: Dictionary[int, MeshInstance3D] = {}
var _sleeve_order: Array[int] = []                      # records with a sleeve in the crate, front to back
var _dusty_sleeve: MeshInstance3D = null

var _drag: String = ""                                  # "" | "sleeve" | "arm"
var _drag_record: int = -1
var _drag_from: Vector2 = Vector2.ZERO
var _pull: float = 0.0
var _hand_point: Vector3 = Vector3.ZERO                 # turntable-local, where the record in the hand floats
var _side_angle: float = 0.0                            # the disc's turn about its own x (0 = side A up)
var _blend_from: Transform3D = Transform3D.IDENTITY
var _blend_left: float = 0.0
var _blend_sec: float = PLACE_SEC
var _putting_back: int = -1                             # the record sliding back into its sleeve, or -1
var _put_back_left: float = 0.0

var _music: AudioStreamPlayer3D = null
var _music_key: Vector2i = Vector2i(-1, -1)
var _music_synced_ms: int = -MUSIC_SETTLE_MSEC          # when the music was last started or put on the groove
## How often the music had to be put back on the groove (tests).
var music_resyncs: int = 0
var _crackle: AudioStreamPlayer3D = null
var _motor: AudioStreamPlayer3D = null
var _layer: CanvasLayer = null
var _pointer_view: PointerView = null


## The pointer drawn over the 3D view while the player stands at the gramophone.
class PointerView:
	extends Control
	var at: Vector2 = Vector2.ZERO
	var active: bool = false
	var holding: bool = false

	func _draw() -> void:
		var ring: Color = Color(0.72, 0.94, 0.53) if active else Color(0.96, 0.94, 0.88, 0.9)
		draw_circle(at, 9.0 if holding else 7.0, Color(0.06, 0.07, 0.08, 0.45))
		draw_arc(at, 9.0 if holding else 7.0, 0.0, TAU, 28, ring, 2.0, true)
		draw_circle(at, 2.2, ring)


func setup(room: ClubhouseRoom, turntable: TurntableState) -> void:
	_room = room
	_devices = room.devices
	state = turntable
	var info: Dictionary = room.data.get("turntable", {})
	var anchors: Dictionary = room.data.get("anchors", {})
	_frame = ClubhouseRoom.transform_from(anchors["turntable"])
	_crate = ClubhouseRoom.transform_from(anchors["tray"])
	_crate_info = info.get("tray", {})
	_platter_center = ClubhouseRoom._vec(info["platter"])
	_record_y = float(info["record_bottom"])
	var record: Dictionary = info["record"]
	_record_radius = float(record["radius"])
	_record_thickness = float(record["thickness"])
	_sleeve_size = float(record["sleeve"])
	_sleeve_thickness = float(record["sleeve_thickness"])
	_pivot = ClubhouseRoom._vec(info["pivot"])
	_arm_length = float(info["arm_length"])
	_arm_rest = deg_to_rad(float(info["arm_rest_deg"]))
	_arm_lift = float(info["arm_lift"])
	_platter_rest = _devices.pose("platter", "rest")
	state.configure(info["grooves"], record, radius_of_angle(_arm_rest))
	for record_id: int in range(VinylRecords.count()):
		var stream: AudioStream = load(VinylRecords.file(record_id, 0))
		var stream_b: AudioStream = load(VinylRecords.file(record_id, 1))
		state.set_lengths(record_id, stream.get_length(), stream_b.get_length())
	state.sounded.connect(_on_sounded)
	_build_record()
	for record_id: int in state.tray:
		_add_sleeve(record_id)
	_build_dusty_sleeve(anchors.get("dusty_record", []))
	var speaker: Vector3 = ClubhouseRoom._vec(room.data.get("speaker", [0.0, 0.0, 0.0]))
	_music = _make_speaker("Music", speaker, 3.0)
	_crackle = _make_speaker("Crackle", speaker, 2.0)
	_crackle.stream = _looped(CRACKLE_SOUND)
	_motor = _make_speaker("Motor", _to_world(_platter_center), 1.0)
	_motor.stream = _looped(MOTOR_SOUND)
	_layer = CanvasLayer.new()
	_layer.name = "Pointer"
	_layer.layer = 4
	_layer.visible = false
	add_child(_layer)
	_pointer_view = PointerView.new()
	_pointer_view.name = "PointerView"
	_pointer_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pointer_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_pointer_view)
	_sync_devices(0.0)
	_update_visuals(0.0)


func _process(delta: float) -> void:
	if state == null:
		return
	_update_visuals(delta)
	_update_audio()
	if _focused:
		_pointer_view.at = pointer
		_pointer_view.holding = _drag != "" or state.in_hand >= 0
		_pointer_view.active = not hint().is_empty()
		_pointer_view.queue_redraw()


# --------------------------------------------------------------------------------------------
# Station focus (the game calls these like the arcade's and the PC's)
# --------------------------------------------------------------------------------------------

## The camera at the gramophone: above the front of the chest, looking down at the crate and the turntable.
func focus_view() -> Transform3D:
	var eye: Vector3 = _to_world(Vector3(-0.20, 0.66, 0.56))
	var target: Vector3 = _to_world(Vector3(-0.17, 0.10, -0.03))
	return Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)


func enter() -> void:
	_focused = true
	_layer.visible = true
	pointer = get_viewport().get_visible_rect().size * 0.5
	_update_hover()


func leave() -> void:
	_focused = false
	_layer.visible = false
	_end_drag()
	# A record still in the hand goes back into its sleeve rather than floating in the air.
	if state.in_hand >= 0:
		_put_back()
	hover = ""


func is_focused() -> bool:
	return _focused


## Tests point the pointer through this camera instead of the viewport's.
func set_camera_override(camera: Camera3D) -> void:
	_camera_override = camera


func mouse_motion(relative: Vector2) -> void:
	move_pointer_to(pointer + relative * POINTER_SPEED)


func move_pointer_to(at: Vector2) -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	pointer = at.clamp(Vector2.ZERO, size - Vector2.ONE)
	match _drag:
		"sleeve":
			_set_pull(clampf((_drag_from.y - pointer.y) / PULL_PIXELS, 0.0, 1.0))
		"arm":
			var point: Variant = _pointer_on_plane(_pivot.y)
			if point != null:
				var local: Vector3 = point
				state.move_arm(Vector2(local.x - _platter_center.x, local.z - _platter_center.z).length())
	_update_hover()


func mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		flip_record()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press()
		else:
			release()


## A key at the gramophone (not Esc, which leaves). Returns whether it was used.
func key(event: InputEventKey) -> bool:
	if event.pressed and not event.echo and event.physical_keycode == KEY_F:
		flip_record()
		return true
	return false


## The bottom line at the gramophone: what is playing, what a click does, the keys.
func prompt() -> String:
	var parts: PackedStringArray = PackedStringArray()
	if state.playing():
		parts.append("Hraje: %s (strana %s)" % [VinylRecords.track(state.on_platter, state.side), VinylRecords.side_name(state.side)])
	var action: String = hint()
	if not action.is_empty():
		parts.append("[LMB] " + action)
	if state.can_flip():
		parts.append("[F] Otočit desku")
	parts.append("[Esc] Odejít")
	return "    ".join(parts)


## What a left click does where the pointer is (or why it cannot), "" when nothing.
func hint() -> String:
	if _drag == "sleeve":
		return "Táhni nahoru"
	if _drag == "arm":
		return "Pusť raménko"
	if hover.begins_with("sleeve:"):
		var record_id: int = int(hover.trim_prefix("sleeve:"))
		if state.in_hand >= 0:
			return "Zasunout desku do obalu"
		if state.tray.has(record_id):
			return "Vytáhnout desku „%s“ (táhni nahoru)" % VinylRecords.title(record_id)
		return "Obal je prázdný"
	match hover:
		"platter":
			if state.in_hand >= 0:
				if state.can_place():
					return "Položit desku na talíř"
				if not state.lid_open:
					return "Nejdřív otevři víko"
				if state.on_platter >= 0:
					return "Na talíři už deska je"
				return "Nejdřív odsuň raménko z desky"
			if state.on_platter >= 0:
				if state.can_lift():
					return "Vzít desku z talíře"
				return "Nejdřív zvedni jehlu a odsuň raménko" if state.lid_open else "Nejdřív otevři víko"
		"arm":
			if state.returning:
				return ""
			return "Posunout raménko (táhni)" if state.can_move_arm() else "Nejdřív otevři víko"
		"cue":
			return "Zvednout jehlu" if state.cue_down else "Spustit jehlu"
		"button":
			var text: String = "Zastavit talíř" if state.motor_on else "Roztočit talíř"
			return text if state.powered else text + " (gramofon není zapojený)"
		"speed":
			return "Přepnout na 33 ot./min" if state.speed_45 else "Přepnout na 45 ot./min"
		"lid":
			return "Zavřít víko" if state.lid_open else "Otevřít víko"
	return ""


# --------------------------------------------------------------------------------------------
# What the player does
# --------------------------------------------------------------------------------------------

func press() -> void:
	_update_hover()
	if hover.begins_with("sleeve:"):
		var record_id: int = int(hover.trim_prefix("sleeve:"))
		if state.in_hand >= 0:
			_put_back()
		elif state.tray.has(record_id):
			_drag = "sleeve"
			_drag_record = record_id
			_drag_from = pointer
			_set_pull(0.0)
		return
	match hover:
		"platter":
			if state.in_hand >= 0:
				if state.place_on_platter():
					_start_blend(PLACE_SEC)
			elif state.lift_from_platter():
				_hand_point = _platter_center + Vector3.UP * (_record_y - _platter_center.y + HOVER_HEIGHT)
				_start_blend(PLACE_SEC)
		"arm":
			if state.can_move_arm():
				_drag = "arm"
				state.move_arm(state.arm_radius)
		"cue":
			state.toggle_cue()
		"button":
			state.toggle_motor()
			_devices.set_state("tt_button", "down", BUTTON_PRESS_SEC * 0.5)
			get_tree().create_timer(BUTTON_PRESS_SEC).timeout.connect(func() -> void: _devices.set_state("tt_button", "up", BUTTON_PRESS_SEC * 0.5))
		"speed":
			state.toggle_speed()
		"lid":
			state.toggle_lid()
	hint_changed.emit()


func release() -> void:
	_end_drag()
	_update_hover()


func flip_record() -> void:
	if state.flip():
		hint_changed.emit()


func _end_drag() -> void:
	if _drag == "sleeve" and state.in_hand < 0:
		# Let go before the record was out: it slides back into its sleeve.
		_set_pull(0.0)
	_drag = ""
	_drag_record = -1


func _set_pull(amount: float) -> void:
	_pull = amount
	if _drag != "sleeve" or _drag_record < 0:
		return
	if _pull >= 1.0 and state.take_out(_drag_record):
		# Out of the sleeve: the record is in the hand where it came out; the sleeve sinks back into the crate.
		_hand_point = _from_world(_record.global_position)
		_blend_from = _record.global_transform
		_drag = ""
		_drag_record = -1
		_pull = 0.0
		_start_blend(PLACE_SEC)


func _put_back() -> void:
	var record_id: int = state.in_hand
	if record_id < 0 or not state.put_back():
		return
	_putting_back = record_id
	_put_back_left = PLACE_SEC
	_start_blend(PLACE_SEC)


func _start_blend(seconds: float) -> void:
	_blend_from = _record.global_transform
	_blend_left = seconds
	_blend_sec = seconds


# --------------------------------------------------------------------------------------------
# The arm's geometry
# --------------------------------------------------------------------------------------------

## The needle's distance from the spindle with the arm turned `angle` (radians about the pivot, the room build's
## convention: 0 along the turntable's x, positive towards its back).
func radius_of_angle(angle: float) -> float:
	var needle: Vector3 = _pivot + Vector3(cos(angle), 0.0, -sin(angle)) * _arm_length
	return Vector2(needle.x - _platter_center.x, needle.z - _platter_center.z).length()


## The arm's angle that puts the needle `radius` from the spindle (the branch that swings in over the record).
func angle_of_radius(radius: float) -> float:
	var to_centre: Vector2 = Vector2(_platter_center.x - _pivot.x, -(_platter_center.z - _pivot.z))
	var d: float = to_centre.length()
	var cos_offset: float = clampf((_arm_length * _arm_length + d * d - radius * radius) / (2.0 * _arm_length * d), -1.0, 1.0)
	return atan2(to_centre.y, to_centre.x) + acos(cos_offset)


## Where the stylus tip is (room coordinates).
func needle_position() -> Vector3:
	var angle: float = angle_of_radius(state.arm_radius) if not state.at_rest() else _arm_rest
	var tip: Vector3 = _pivot + Vector3(cos(angle), 0.0, -sin(angle)) * _arm_length
	return _to_world(tip + Vector3.UP * (_arm_drop() - float(_room.data["turntable"]["stylus_drop"])))


## How far the arm sits below its raised height: lowered onto the record by the cue lever (not on its rest).
func _arm_drop() -> float:
	if state.at_rest():
		return 0.0
	return -_arm_lift * (1.0 - state.needle_height)


# --------------------------------------------------------------------------------------------
# Showing the state
# --------------------------------------------------------------------------------------------

## The lid, the speed switch and the cue lever follow the state (`seconds` 0 = at once).
func _sync_devices(seconds: float) -> void:
	var poses: Dictionary[String, String] = {"lid": "open" if state.lid_open else "closed", "tt_speed": "45" if state.speed_45 else "33",
			"tt_cue": "down" if state.cue_down else "up"}
	for part_id: String in poses:
		if _devices.state_of(part_id) != poses[part_id] or seconds <= 0.0:
			_devices.set_state(part_id, poses[part_id], seconds * (2.5 if part_id == "lid" else 1.0))


func _update_visuals(delta: float) -> void:
	# The platter turns, the arm follows the needle.
	_devices.set_part_transform("platter", _platter_rest.rotated_local(Vector3.UP, state.platter_angle))
	var angle: float = _arm_rest if state.at_rest() else angle_of_radius(state.arm_radius)
	_devices.set_part_transform("tonearm", _frame * Transform3D(Basis(Vector3.UP, angle), _pivot + Vector3.UP * _arm_drop()))
	_sync_devices(0.2)
	# The disc: turning over smoothly, on the platter, in the hand, coming out of its sleeve or going back in.
	_side_angle = move_toward(_side_angle, PI * state.side, PI / FLIP_SEC * delta)
	var shown: int = _shown_record()
	_record.visible = shown >= 0
	if shown >= 0 and shown != _record_shown:
		_show_record(shown)
	var goal: Transform3D = _record_goal()
	if _blend_left > 0.0:
		_blend_left = maxf(_blend_left - delta, 0.0)
		var t: float = smoothstep(0.0, 1.0, 1.0 - _blend_left / _blend_sec)
		goal = _blend_from.interpolate_with(goal, t)
	_record.global_transform = goal
	if _putting_back >= 0:
		_put_back_left -= delta
		if _put_back_left <= 0.0:
			_putting_back = -1
	_update_sleeves()


## The record the disc shows: on the platter, in the hand, being pulled out or going back in.
func _shown_record() -> int:
	if state.on_platter >= 0:
		return state.on_platter
	if state.in_hand >= 0:
		return state.in_hand
	if _drag == "sleeve" and _pull > 0.0:
		return _drag_record
	return _putting_back


func _record_goal() -> Transform3D:
	var flip: Basis = Basis(Vector3.RIGHT, _side_angle)
	if state.on_platter >= 0:
		var lift: float = sin(PI * fmod(_side_angle, PI) / PI) * 0.05 if not is_equal_approx(_side_angle, PI * state.side) else 0.0
		var centre: Vector3 = Vector3(_platter_center.x, _record_y + _record_thickness * 0.5 + lift, _platter_center.z)
		return _frame * Transform3D(Basis(Vector3.UP, state.platter_angle) * flip, centre)
	if state.in_hand >= 0:
		_update_hand_point()
		var lift_hand: float = sin(PI * fmod(_side_angle, PI) / PI) * 0.03 if not is_equal_approx(_side_angle, PI * state.side) else 0.0
		return _frame * Transform3D(flip, _hand_point + Vector3.UP * lift_hand)
	var record_id: int = _drag_record if _drag == "sleeve" else _putting_back
	if record_id < 0 or not _sleeves.has(record_id):
		return _record.global_transform
	# In the sleeve, side A towards the room; pulled up out of its open top.
	var amount: float = _pull if _drag == "sleeve" else 0.0
	var sleeve: Transform3D = _sleeves[record_id].global_transform
	return sleeve * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, _sleeve_size * 0.5 + amount * (_sleeve_size + 0.01), 0.0))


func _update_hand_point() -> void:
	if not _focused:
		return
	var point: Variant = _pointer_on_plane(_record_y + HOVER_HEIGHT)
	if point == null:
		return
	var local: Vector3 = point
	local.x = clampf(local.x, -0.72, 0.30)
	local.z = clampf(local.z, -0.20, 0.30)
	if Vector2(local.x - _platter_center.x, local.z - _platter_center.z).length() < SNAP_RADIUS:
		local = Vector3(_platter_center.x, local.y, _platter_center.z)
	_hand_point = local


func _update_sleeves() -> void:
	for index: int in range(_sleeve_order.size()):
		var record_id: int = _sleeve_order[index]
		var xf: Transform3D = _slot_transform(index)
		var rise: float = 0.0
		if _drag == "sleeve" and _drag_record == record_id:
			rise = SLEEVE_RISE * minf(_pull * 2.5, 1.0)
		elif hover == "sleeve:%d" % record_id and _focused and _drag.is_empty():
			rise = 0.015
		var sleeve: MeshInstance3D = _sleeves[record_id]
		sleeve.global_transform = sleeve.global_transform.interpolate_with(_crate * xf.translated_local(Vector3.UP * rise), 0.35)


## A slot of the crate (index 0 at the front): the sleeve stands on the crate's floor, leaning back.
func _slot_transform(index: int) -> Transform3D:
	var size: Array = _crate_info.get("size", [0.34, 0.17, 0.11])
	var depth: float = float(size[1])
	var z: float = depth * 0.5 - float(_crate_info.get("first_slot", 0.035)) - index * float(_crate_info.get("slot_gap", 0.042))
	var lean: float = deg_to_rad(float(_crate_info.get("lean_deg", 7.0)))
	return Transform3D(Basis(Vector3.RIGHT, -lean), Vector3(0.0, float(_crate_info.get("floor", 0.008)), z))


## The dusty record was taken out of the drawer: its sleeve stands at the back of the crate.
func add_dusty_record() -> void:
	if _dusty_sleeve != null:
		_dusty_sleeve.visible = false
	if not _sleeves.has(VinylRecords.DUSTY):
		_add_sleeve(VinylRecords.DUSTY)


func _show_record(record_id: int) -> void:
	_record_shown = record_id
	var front: Rect2 = VinylRecords.art_rect(record_id, "label", 0)
	var back: Rect2 = VinylRecords.art_rect(record_id, "label", 1)
	_record_material.set_shader_parameter(&"label_a", Vector4(front.position.x, front.position.y, front.size.x, front.size.y))
	_record_material.set_shader_parameter(&"label_b", Vector4(back.position.x, back.position.y, back.size.x, back.size.y))
	_record_material.set_shader_parameter(&"dust", 1.0 if VinylRecords.is_dusty(record_id) else 0.0)


## How far the playing music is from the groove under the needle, in seconds (0 when nothing plays).
func music_drift() -> float:
	if _music == null or not _music.playing:
		return 0.0
	return absf(_music.get_playback_position() - state.track_time())


func _update_audio() -> void:
	if state.playing():
		var playing_side: Vector2i = Vector2i(state.on_platter, state.side)
		var now: int = Time.get_ticks_msec()
		if playing_side != _music_key:
			_music_key = playing_side
			_music.stream = load(VinylRecords.file(playing_side.x, playing_side.y))
			_music.play(state.track_time())
			_music_synced_ms = now
		elif not _music.playing:
			_music.play(state.track_time())
			_music_synced_ms = now
		elif now - _music_synced_ms > MUSIC_SETTLE_MSEC and music_drift() > MUSIC_DRIFT_SEC:
			_music.seek(state.track_time())
			_music_synced_ms = now
			music_resyncs += 1
		_music.pitch_scale = maxf(state.pitch(), 0.05)
	elif _music.playing:
		_music.stop()
	if state.sounding():
		if not _crackle.playing:
			_crackle.play()
		_crackle.pitch_scale = maxf(state.pitch(), 0.05)
		_crackle.volume_db = CRACKLE_DB + linear_to_db(maxf(VinylRecords.crackle(state.on_platter) / 0.22, 0.01))
	elif _crackle.playing:
		_crackle.stop()
	if state.platter_speed > 0.02:
		if not _motor.playing:
			_motor.play()
		_motor.volume_db = MOTOR_DB + linear_to_db(clampf(state.platter_speed, 0.05, 1.35))
		_motor.pitch_scale = clampf(0.6 + 0.4 * state.platter_speed, 0.3, 1.2)
	elif _motor.playing:
		_motor.stop()


func _on_sounded(kind: StringName) -> void:
	var sound: StringName = SOUND_OF.get(kind, &"")
	if sound.is_empty() or not SOUNDS.has(sound):
		return
	var at: Vector3 = _to_world(_platter_center + Vector3.UP * 0.12)
	if sound == &"tt_needle_drop" or sound == &"tt_runout_click":
		at = _music.global_position if _music != null else at
	var one_shot: AudioStreamPlayer3D = _make_speaker("Sound", at, 1.2)
	one_shot.stream = SOUNDS[sound]
	one_shot.volume_db = float(VOLUMES.get(sound, 0.0))
	one_shot.finished.connect(one_shot.queue_free)
	one_shot.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1


# --------------------------------------------------------------------------------------------
# Pointing
# --------------------------------------------------------------------------------------------

func _camera() -> Camera3D:
	return _camera_override if _camera_override != null else get_viewport().get_camera_3d()


## The point (turntable-local) where the pointer's ray meets the horizontal plane at local height `height`, or null.
func _pointer_on_plane(height: float) -> Variant:
	var camera: Camera3D = _camera()
	if camera == null:
		return null
	var inverse: Transform3D = _frame.affine_inverse()
	var origin: Vector3 = inverse * camera.project_ray_origin(pointer)
	var direction: Vector3 = inverse.basis * camera.project_ray_normal(pointer)
	if absf(direction.y) < 0.0001:
		return null
	var t: float = (height - origin.y) / direction.y
	if t <= 0.0:
		return null
	return origin + direction * t


func _update_hover() -> void:
	var before: String = hover
	hover = _pick() if _focused and _drag.is_empty() else hover
	if hover != before:
		hint_changed.emit()


## The nearest thing under the pointer.
func _pick() -> String:
	var camera: Camera3D = _camera()
	if camera == null:
		return ""
	var origin: Vector3 = camera.project_ray_origin(pointer)
	var direction: Vector3 = camera.project_ray_normal(pointer)
	var best: String = ""
	var best_distance: float = INF
	for pair: Array in [["lid", "lid", 0.002], ["arm", "tonearm", 0.010], ["cue", "tt_cue", 0.010], ["button", "tt_button", 0.008],
			["speed", "tt_speed", 0.010]]:
		var distance: float = _devices.ray_hit(String(pair[1]), origin, direction, float(pair[2]))
		if distance >= 0.0 and distance < best_distance:
			best = String(pair[0])
			best_distance = distance
	for record_id: int in _sleeves:
		var sleeve: MeshInstance3D = _sleeves[record_id]
		var distance: float = _ray_box(sleeve, origin, direction, 0.004)
		if distance >= 0.0 and distance < best_distance:
			best = "sleeve:%d" % record_id
			best_distance = distance
	var on_deck: Variant = _pointer_on_plane(_record_y + _record_thickness)
	if on_deck != null:
		var local: Vector3 = on_deck
		if Vector2(local.x - _platter_center.x, local.z - _platter_center.z).length() <= _record_radius + 0.004:
			var distance: float = (_to_world(local) - origin).length()
			# The arm lies over the record: when both are hit, the arm wins only if it is nearer.
			if distance < best_distance - 0.002:
				best = "platter"
				best_distance = distance
	# A shut lid covers the whole deck.
	if not state.lid_open and best in ["platter", "arm", "cue", "button", "speed"]:
		best = "lid"
	return best


static func _ray_box(node: MeshInstance3D, origin: Vector3, direction: Vector3, grow: float) -> float:
	if not node.visible:
		return -1.0
	var inverse: Transform3D = node.global_transform.affine_inverse()
	var hit: Variant = node.mesh.get_aabb().grow(grow).intersects_ray(inverse * origin, inverse.basis * direction)
	if hit == null:
		return -1.0
	return (node.global_transform * (hit as Vector3)).distance_to(origin)


## Where on screen a part of the gramophone is (tests aim the pointer with this): "sleeve:<id>" aims at the
## sleeve's top edge, "platter" at the record's edge region, "arm" at the headshell.
func screen_point_of(target: String) -> Vector2:
	var world: Vector3 = Vector3.ZERO
	if target.begins_with("sleeve:"):
		var sleeve: MeshInstance3D = _sleeves.get(int(target.trim_prefix("sleeve:")))
		world = sleeve.global_transform * Vector3(0.0, _sleeve_size - 0.012, 0.0)
	else:
		match target:
			"platter":
				world = _to_world(Vector3(_platter_center.x - 0.10, _record_y + _record_thickness, _platter_center.z + 0.02))
			"spindle":
				world = _to_world(Vector3(_platter_center.x, _record_y + _record_thickness, _platter_center.z))
			"arm":
				var angle: float = _arm_rest if state.at_rest() else angle_of_radius(state.arm_radius)
				world = _to_world(_pivot + Vector3(cos(angle), 0.0, -sin(angle)) * (_arm_length - 0.02) + Vector3.UP * _arm_drop())
			"cue", "button", "speed", "lid":
				var part_id: String = {"cue": "tt_cue", "button": "tt_button", "speed": "tt_speed", "lid": "lid"}[target]
				world = _devices.part_center(part_id)
				if target == "lid":
					# The lid reaches from its hinge at the back towards the front (+z of its own frame).
					var lid: MeshInstance3D = _devices.part("lid")
					world = lid.global_transform * Vector3(0.0, 0.07, 0.26)
	return _camera().unproject_position(world)


## The point on screen over the record at `radius` from the spindle, towards the front (tests drag the arm there).
func screen_point_at_radius(radius: float) -> Vector2:
	var angle: float = angle_of_radius(radius)
	var tip: Vector3 = _pivot + Vector3(cos(angle), 0.0, -sin(angle)) * _arm_length
	return _camera().unproject_position(_to_world(Vector3(tip.x, _pivot.y, tip.z)))


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

func _build_record() -> void:
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = _record_radius
	disc.bottom_radius = _record_radius
	disc.height = _record_thickness
	disc.radial_segments = 96
	disc.rings = 1
	_record_material = ShaderMaterial.new()
	_record_material.shader = VINYL_SHADER
	_record_material.set_shader_parameter(&"art", load(VinylRecords.art_path()))
	_record_material.set_shader_parameter(&"label_radius", float(_room.data["turntable"]["record"]["label_radius"]))
	_record_material.set_shader_parameter(&"record_radius", _record_radius)
	var grooves: Dictionary = _room.data["turntable"]["grooves"]
	_record_material.set_shader_parameter(&"music_in", float(grooves["music_in"]))
	_record_material.set_shader_parameter(&"music_out", float(grooves["music_out"]))
	_record = MeshInstance3D.new()
	_record.name = "Record"
	_record.mesh = disc
	_record.material_override = _record_material
	_record.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	_record.visible = false
	add_child(_record)


func _add_sleeve(record_id: int) -> void:
	var sleeve: MeshInstance3D = MeshInstance3D.new()
	sleeve.name = "Sleeve%d" % record_id
	sleeve.mesh = _sleeve_mesh(record_id)
	sleeve.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	add_child(sleeve)
	_sleeves[record_id] = sleeve
	_sleeve_order.append(record_id)
	sleeve.global_transform = _crate * _slot_transform(_sleeve_order.find(record_id))


## The dusty record's sleeve lying in the bottom drawer: it moves with the drawer until it is taken.
func _build_dusty_sleeve(anchor: Array) -> void:
	var drawer: MeshInstance3D = _devices.part("drawer_%d" % ClubhouseState.DUSTY_DRAWER)
	if anchor.is_empty() or drawer == null:
		return
	_dusty_sleeve = MeshInstance3D.new()
	_dusty_sleeve.name = "DustySleeve"
	_dusty_sleeve.mesh = _sleeve_mesh(VinylRecords.DUSTY)
	_dusty_sleeve.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	drawer.add_child(_dusty_sleeve)
	var lying: Transform3D = ClubhouseRoom.transform_from(anchor) * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5),
			Vector3(0.0, _sleeve_thickness * 0.5, _sleeve_size * 0.5))
	var closed: Transform3D = _devices.pose("drawer_%d" % ClubhouseState.DUSTY_DRAWER, "closed")
	_dusty_sleeve.transform = closed.affine_inverse() * lying


## A sleeve: a thin box standing on its bottom edge (origin there), the front art on +Z, the back art on -Z, the
## open top at +Y. One material: the record art atlas.
func _sleeve_mesh(record_id: int) -> ArrayMesh:
	var s: float = _sleeve_size
	var h: float = _sleeve_thickness * 0.5
	var front: Rect2 = VinylRecords.art_rect(record_id, "front")
	var back: Rect2 = VinylRecords.art_rect(record_id, "back")
	# The edges take a strip just inside the front picture's border (the sleeve's own colour).
	var edge: Rect2 = Rect2(front.position + front.size * 0.01, front.size * 0.02)
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0: float = -s * 0.5
	var x1: float = s * 0.5
	_quad(tool, [Vector3(x0, 0.0, h), Vector3(x1, 0.0, h), Vector3(x1, s, h), Vector3(x0, s, h)], Vector3.BACK, front, false)
	_quad(tool, [Vector3(x1, 0.0, -h), Vector3(x0, 0.0, -h), Vector3(x0, s, -h), Vector3(x1, s, -h)], Vector3.FORWARD, back, false)
	_quad(tool, [Vector3(x0, s, h), Vector3(x1, s, h), Vector3(x1, s, -h), Vector3(x0, s, -h)], Vector3.UP, edge, true)
	_quad(tool, [Vector3(x0, 0.0, -h), Vector3(x1, 0.0, -h), Vector3(x1, 0.0, h), Vector3(x0, 0.0, h)], Vector3.DOWN, edge, true)
	_quad(tool, [Vector3(x0, 0.0, -h), Vector3(x0, 0.0, h), Vector3(x0, s, h), Vector3(x0, s, -h)], Vector3.LEFT, edge, true)
	_quad(tool, [Vector3(x1, 0.0, h), Vector3(x1, 0.0, -h), Vector3(x1, s, -h), Vector3(x1, s, h)], Vector3.RIGHT, edge, true)
	tool.generate_tangents()
	var mesh: ArrayMesh = tool.commit()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = load(VinylRecords.art_path())
	mat.roughness = 0.82
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(0, mat)
	return mesh


## Two triangles of a quad (corners given counter-clockwise seen from outside: bottom-left, bottom-right,
## top-right, top-left) with the picture `rect` of the atlas on it. Godot's front faces wind clockwise, so the
## triangles take the corners in the opposite order.
static func _quad(tool: SurfaceTool, corners: Array[Vector3], normal: Vector3, rect: Rect2, flat: bool) -> void:
	var uvs: Array[Vector2] = [
		Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y),
		Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.position.y)]
	if flat:
		uvs = [rect.position, rect.position, rect.position, rect.position]
	for index: int in [0, 2, 1, 0, 3, 2]:
		tool.set_normal(normal)
		tool.set_uv(uvs[index])
		tool.add_vertex(corners[index])


func _make_speaker(speaker_name: String, at: Vector3, unit: float) -> AudioStreamPlayer3D:
	var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	speaker.name = speaker_name
	speaker.unit_size = unit
	add_child(speaker)
	speaker.global_position = at
	return speaker


## A loop of whole cycles (see `tools/build_sounds.py`): its end meets its start.
static func _looped(sound: AudioStream) -> AudioStream:
	var wav: AudioStreamWAV = sound.duplicate() as AudioStreamWAV
	if wav == null:
		return sound
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	return wav


func _to_world(local: Vector3) -> Vector3:
	return _frame * local


func _from_world(point: Vector3) -> Vector3:
	return _frame.affine_inverse() * point
