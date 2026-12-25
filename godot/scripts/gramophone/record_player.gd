class_name RecordPlayer
extends Node3D
## The gramophone on the chest: the turntable (platter, tonearm with its cue lever, start button, speed switch,
## dust lid), the crate of records in their sleeves and the speaker. The player stands at it (station focus) and
## plays a record by hand with a pointer: press on a sleeve and drag up to pull the record out, lay it on the
## platter, start the motor, swing the arm over the record and lower the needle with the cue lever. The side plays
## to its end, then the arm returns on its own. [F] or the right button turns the record over. The wheel leafs through
## the crate: the front sleeve goes to the back and the next cover shows whole (`browse`).
##
## The rules are `TurntableState` (it lives in `ClubhouseState` and ticks there); this node shows the state, turns
## the pointer into requests and plays the sound. The music keeps playing when the player walks away.
##
## A record goes through nothing on its way (`RecordClipProbe` checks every frame of the devices autotest):
##   * it leaves its sleeve through the sleeve's open top, in the sleeve's own plane, and tips flat only above it;
##   * in the hand it lies flat at CARRY_HEIGHT, above the sleeves, and goes round the open lid (`_keep_clear`);
##     it comes down only straight over the spindle;
##   * it turns over lifted by its own radius; in the hand only where the lid is out of its reach;
##   * while the lid is shut or on its way it waits over the crate.
## The state changes at the click; the record then follows in steps (`_run_steps`), and until it is there the
## clicks that would cross its way are left out.

const FOCUS_FOV: float = 48.0
## While a record is handled the view steps back: a record pulled out stands 65 cm above the chest.
const HANDLING_FOV: float = 50.0
const VIEW_SEC: float = 0.45
## Pointer pixels per pixel of mouse motion.
const POINTER_SPEED: float = 1.0
## Dragging the pointer this share of the view's height up pulls a record all the way out of its sleeve.
const PULL_SHARE: float = 0.16
## The record follows the pulling hand at most this fast, and slides back or in this fast (whole ways per second).
const PULL_RATE: float = 5.0
const SLIDE_RATE: float = 3.2
## All the way out, the record's lowest point is this far above its sleeve's top edge.
const PULL_CLEAR: float = 0.016
## How far a sleeve rises out of the crate while its record is pulled out or slid back in.
const SLEEVE_RISE: float = 0.03
## The record in the hand lies flat this high above the chest's top: clear of the sleeves standing in the crate.
const CARRY_HEIGHT: float = 0.38
## Over the spindle the record comes down to this height above the platter's mat.
const HOVER_HEIGHT: float = 0.07
## With the pointer within this distance of the spindle the record in the hand goes over it.
const SNAP_RADIUS: float = 0.09
## Air kept between the carried record and what stands round its way.
const CLEARANCE: float = 0.008
## Thickness of the lid's acrylic (the room build's `props._lid`).
const LID_WALL: float = 0.003
## The hand: its lag behind the pointer (s), the least speeds of a motion that has to arrive (m/s), the length of
## one piece of the way (m; the record is kept clear after each) and how near counts as there (m).
const FOLLOW_SEC: float = 0.07
const FOLLOW_SPEED: float = 0.15
const GLIDE_SPEED: float = 0.9
const RISE_SPEED: float = 0.6
const HAND_STEP: float = 0.012
const ARRIVED: float = 0.0015
const GLIDE_TIMEOUT_SEC: float = 2.5
const TAKE_SEC: float = 0.34
const PLACE_SEC: float = 0.28
const FLIP_SEC: float = 0.55
## The turning record's lower edge stays this far above where the record lay.
const FLIP_CLEAR: float = 0.02
const BUTTON_PRESS_SEC: float = 0.12
## Leafing through the crate: how long a sleeve takes over the others, and how high it goes above them.
const BROWSE_SEC: float = 0.5
const BROWSE_CLEAR: float = 0.045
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
	&"motor_on": &"tt_button", &"motor_off": &"tt_button", &"speed": &"tt_button", &"volume": &"tt_button", &"lid_open": &"tt_lid",
	&"lid_close": &"tt_lid", &"record_out": &"sleeve_slide", &"record_in": &"sleeve_slide",
	&"record_placed": &"record_place", &"record_lifted": &"record_place", &"flipped": &"record_flip",
	&"runout_click": &"tt_runout_click", &"arm_return": &"tt_arm_return", &"arm_rest": &"tt_needle_lift",
}
const VOLUMES: Dictionary[StringName, float] = {&"tt_needle_drop": -4.0, &"tt_runout_click": -6.0, &"tt_arm_return": -2.0}
## The music's level by the volume knob's step (`TurntableState.volume_step`). The top step is the level the music
## had before there was a knob (play test with Eda: too loud); the gramophone starts in the middle. The record's
## crackle goes with it.
const VOLUME_DB: PackedFloat32Array = [-20.0, -14.0, -9.0, -4.0, 0.0]
## The volume knob, a part of this node's own (the room's model has none): where it sits on the deck, as a share
## of the way from the start button past the speed switch; its size; how far it turns from quiet to loud.
const KNOB_ALONG: float = 1.9
const KNOB_RADIUS: float = 0.011
const KNOB_HEIGHT: float = 0.012
const KNOB_TURN_DEG: float = 270.0
const KNOB_GRAB: float = 0.008              # the pointer takes it from this far round it
## The music is put back on the groove when it drifts further than this (a frame hitch: game time stops, sound
## plays on) ...
const MUSIC_DRIFT_SEC: float = 0.35
## ... and not again for this long: the playback position reads the new place only after the next mix.
const MUSIC_SETTLE_MSEC: int = 600
const CRACKLE_DB: float = -9.0
const MOTOR_DB: float = -12.0
const VINYL_SHADER: Shader = preload("res://shaders/vinyl.gdshader")

## The texts are `StationTexts`' (GRAMO_*).
const T = preload("res://scripts/world/station_texts.gd")
## The room part behind each name of `hover` (the sleeves are this node's own).
const OUTLINED: Dictionary[String, String] = {"lid": "lid", "arm": "tonearm", "cue": "tt_cue", "button": "tt_button",
		"speed": "tt_speed", "platter": "platter"}

signal hint_changed

var state: TurntableState = null
## The pointer in viewport pixels while the player stands at the gramophone.
var pointer: Vector2 = Vector2.ZERO
## What the pointer is over: "sleeve:<id>", "platter", "arm", "cue", "button", "speed", "lid" or "".
var hover: String = ""
## How often each sound has played (tests).
var sounds_played: Dictionary[StringName, int] = {}
## The game clears this while its own blend into the station runs: the view steps back only after it.
var camera_free: bool = true
## Tests hold the moving record where it is while a picture is saved (saving one spans several frames).
var hold: bool = false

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

var _discs: Dictionary[int, MeshInstance3D] = {}        # every record's disc: in its sleeve, in the hand, on the platter
var _sleeves: Dictionary[int, MeshInstance3D] = {}
var _sleeve_order: Array[int] = []                      # records with a sleeve in the crate, front to back
var _dusty_sleeve: MeshInstance3D = null
var _browsed: int = -1                                  # the record whose sleeve is on its way over the others, or -1
var _browse_time: float = 0.0
var _browse_from: Transform3D = Transform3D.IDENTITY

# What stands round the record's way, in the turntable's frame (`_read_surroundings`).
var _lid_hinge: Vector3 = Vector3(0.0, 0.099, -0.176)
var _lid_size: Vector3 = Vector3(0.452, 0.08, 0.352)    # width, height, depth
var _lid_angle: float = deg_to_rad(75.0)
var _lid_plan: Array[PackedVector2Array] = []           # the open lid cut at CARRY_HEIGHT: segments (x, z)
var _lid_open_now: bool = false                         # the lid stands open (it is not on its way)
var _x_min: float = -0.54                               # the chest's left end
var _crate_x_max: float = -0.39                         # left of the lid's swing up to here
var _z_min: float = -0.09                               # the wall behind
var _z_max: float = 0.16                                # a hand's reach in front of the chest
var _flip_z: float = 0.079                              # from here forwards a turning record clears the lid

var _drag: String = ""                                  # "" | "sleeve" | "arm"
var _drag_record: int = -1
var _drag_from: Vector2 = Vector2.ZERO
var _pull: float = 0.0                                  # how far the moving record is out of its sleeve (0..1)
var _pull_goal: float = 0.0                             # ... and how far the dragging hand asks for
var _hand_point: Vector3 = Vector3.ZERO                 # turntable-local, the middle of the record in the hand
var _hand_goal: Vector3 = Vector3.ZERO
var _hand_still: bool = true
var _moving: int = -1                                   # the record a drag or the steps move, or -1
var _side_angle: float = 0.0                            # the moving record's turn about its own x (0 = side A up)
var _pose: Transform3D = Transform3D.IDENTITY           # where the moving record is (room coordinates)
var _steps: Array[Dictionary] = []                      # what the moving record does next (`_run_steps`)
var _step_begun: bool = false
var _step_time: float = 0.0
var _step_from: Transform3D = Transform3D.IDENTITY
var _held_sound: StringName = &""                       # the state's sound that waits for the record to get there
var _view_mix: float = 0.0                              # 0 = the close view, 1 = the view while a record is handled

var _music: AudioStreamPlayer3D = null
var _music_key: Vector2i = Vector2i(-1, -1)
var _music_synced_ms: int = -MUSIC_SETTLE_MSEC          # when the music was last started or put on the groove
## How often the music had to be put back on the groove (tests).
var music_resyncs: int = 0
var _crackle: AudioStreamPlayer3D = null
var _motor: AudioStreamPlayer3D = null
var _knob: MeshInstance3D = null                        # the volume knob
var _knob_at: Vector3 = Vector3.ZERO                    # its centre, turntable-local
var _knob_turn: float = 0.0                             # how far it is turned now (radians)
var _layer: CanvasLayer = null
var _pointer_view: PointerView = null
var _outline: ThingOutline = null           # around the thing under the pointer
var _next_outline: ThingOutline = null      # around the thing the next step is about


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
	_read_surroundings(room, info)
	_build_discs()
	for record_id: int in state.tray:
		_add_sleeve(record_id)
	_build_dusty_sleeve(anchors.get("dusty_record", []))
	var speaker: Vector3 = ClubhouseRoom._vec(room.data.get("speaker", [0.0, 0.0, 0.0]))
	_music = _make_speaker("Music", speaker, 3.0)
	_crackle = _make_speaker("Crackle", speaker, 2.0)
	_crackle.stream = _looped(CRACKLE_SOUND)
	if AudioServer.get_bus_index(GameAudio.BUS_MUSIC) >= 0:
		_music.bus = GameAudio.BUS_MUSIC
		_crackle.bus = GameAudio.BUS_MUSIC
	_build_volume_knob()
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
	_outline = ThingOutline.new(T.HILITE, T.HILITE_PX, RoomLook.EXPOSURE)
	_next_outline = ThingOutline.new(T.NEXT_STEP, T.NEXT_STEP_PX, RoomLook.EXPOSURE, 1)
	_hand_point = _over_spindle()
	_sync_devices(0.0)
	_update_visuals(0.0)


## The lid, the wall behind and the chest's ends, as the record's way has to know them (turntable frame).
func _read_surroundings(room: ClubhouseRoom, info: Dictionary) -> void:
	var lid: Array = info["lid"]
	_lid_size = Vector3(float(lid[0]), float(lid[2]), float(lid[1]))
	_lid_angle = deg_to_rad(float(info.get("lid_open_deg", 75.0)))
	_lid_hinge = _from_world(_devices.pose("lid", "closed").origin)
	var half: float = _lid_size.x * 0.5
	_crate_x_max = _lid_hinge.x - half - _record_radius - CLEARANCE - 0.004
	# The open lid cut at the height the record is carried at. It leans forward over the deck: its rim edge (the
	# front of its side walls) is at `rim`, its top panel `deep` behind that.
	var rim: float = _lid_hinge.z + (CARRY_HEIGHT - _lid_hinge.y) / tan(_lid_angle)
	var deep: float = _lid_size.y / sin(_lid_angle)
	var wall: float = half - LID_WALL * 0.5
	var panel: float = rim - deep + LID_WALL * 0.5 / sin(_lid_angle)
	_lid_plan = [
		PackedVector2Array([Vector2(_lid_hinge.x - wall, rim - deep), Vector2(_lid_hinge.x - wall, rim)]),
		PackedVector2Array([Vector2(_lid_hinge.x + wall, rim - deep), Vector2(_lid_hinge.x + wall, rim)]),
		PackedVector2Array([Vector2(_lid_hinge.x - half, panel), Vector2(_lid_hinge.x + half, panel)])]
	# A record turning over reaches its own radius every way: in front of the open lid's front edge it is clear.
	_flip_z = _lid_hinge.z + _lid_size.z * cos(_lid_angle) + _record_radius + CLEARANCE + 0.004
	# The wall with the panelling's rail on it, the chest's left end, and a hand's reach in front of the chest.
	var wall_z: float = float(info.get("wall_z", -0.285))
	var rail: Dictionary = info.get("rail", {})
	_z_min = wall_z + float(rail.get("depth", 0.03)) + _record_radius + CLEARANCE + 0.004
	var chest: Dictionary = room.data.get("komoda", {})
	var chest_size: Array = chest.get("size", [1.2, 0.8, 0.46])
	if _devices.has_part("drawer_0"):
		var chest_middle: float = _from_world(_devices.pose("drawer_0", "closed").origin).x
		_x_min = chest_middle - float(chest_size[0]) * 0.5 + _record_radius + CLEARANCE
	_z_max = wall_z + float(chest.get("wall_gap", 0.04)) + float(chest_size[2]) + 0.10 - _record_radius


func _process(delta: float) -> void:
	if state == null:
		return
	_update_visuals(delta)
	_update_audio()
	if _focused:
		# The view moves while a record is handled: what is under the pointer changes with it.
		_update_hover()
		_pointer_view.at = pointer
		_pointer_view.holding = _drag != "" or state.in_hand >= 0
		_pointer_view.active = not hint().is_empty()
		_pointer_view.queue_redraw()
		_show_outlines()


# --------------------------------------------------------------------------------------------
# Station focus (the game calls these like the arcade's and the PC's)
# --------------------------------------------------------------------------------------------

## The camera at the gramophone. Close: above the front of the chest, looking down at the crate and the
## turntable. While a record is handled it steps back, so the record's whole way shows (the game follows it
## with `PlayerController.nudge_focus`).
func focus_view() -> Transform3D:
	var close: Transform3D = _view_from(Vector3(-0.20, 0.66, 0.56), Vector3(-0.17, 0.10, -0.03))
	if _view_mix <= 0.0:
		return close
	return close.interpolate_with(_view_from(Vector3(-0.22, 0.86, 0.95), Vector3(-0.22, 0.30, -0.02)), smoothstep(0.0, 1.0, _view_mix))


func focus_fov() -> float:
	return lerpf(FOCUS_FOV, HANDLING_FOV, smoothstep(0.0, 1.0, _view_mix))


func _view_from(eye: Vector3, target: Vector3) -> Transform3D:
	var from: Vector3 = _to_world(eye)
	return Transform3D(Basis.looking_at(_to_world(target) - from, Vector3.UP), from)


func enter() -> void:
	_focused = true
	_layer.visible = true
	_view_mix = 0.0
	pointer = get_viewport().get_visible_rect().size * 0.5
	_update_hover()


func leave() -> void:
	_focused = false
	_layer.visible = false
	_end_drag()
	_view_mix = 0.0
	hover = ""
	_outline.clear()
	_next_outline.clear()
	# A record still in the hand goes back into its sleeve rather than floating in the air (`_update_record`).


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
			_pull_goal = clampf((_drag_from.y - pointer.y) / pull_pixels(), 0.0, 1.0)
		"arm":
			var point: Variant = _pointer_on_plane(_pivot.y)
			if point != null:
				var local: Vector3 = point
				state.move_arm(Vector2(local.x - _platter_center.x, local.z - _platter_center.z).length())
	_update_hover()


## How far up the pointer drags to pull a record all the way out: a share of the view's height, less for a
## sleeve taken close under the view's top edge.
func pull_pixels() -> float:
	var whole: float = get_viewport().get_visible_rect().size.y * PULL_SHARE
	return clampf(_drag_from.y - 8.0, 40.0, whole) if _drag == "sleeve" else whole


func mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		flip_record()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press()
		else:
			release()
	elif (event.button_index == MOUSE_BUTTON_WHEEL_DOWN or event.button_index == MOUSE_BUTTON_WHEEL_UP) and event.pressed:
		var up: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
		_update_hover()
		if hover == "volume":
			# Over the knob the wheel turns it: up is louder.
			if state.set_volume(state.volume_step + (1 if up else -1)):
				hint_changed.emit()
		else:
			browse(-1 if up else 1)


## A key at the gramophone (not Esc, which leaves). Returns whether it was used.
func key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	match event.physical_keycode:
		KEY_F:
			flip_record()
		KEY_RIGHT, KEY_D:
			browse(1)
		KEY_LEFT, KEY_A:
			browse(-1)
		_:
			return false
	return true


## Whether the crate can be leafed through now.
func can_browse() -> bool:
	return _sleeve_order.size() > 1 and _browsed < 0 and state.in_hand < 0 and _drag.is_empty() and not record_busy()


## Leafs through the crate: `step` 1 puts the front sleeve behind the others, -1 brings the last one to the front.
func browse(step: int) -> bool:
	if not can_browse():
		return false
	if step > 0:
		_browsed = _sleeve_order.pop_front()
		_sleeve_order.append(_browsed)
	else:
		_browsed = _sleeve_order.pop_back()
		_sleeve_order.push_front(_browsed)
	_browse_time = 0.0
	_browse_from = _sleeves[_browsed].global_transform
	_play(&"sleeve_slide")
	hint_changed.emit()
	return true


## The records with a sleeve in the crate, the front one first.
func sleeve_order() -> Array[int]:
	return _sleeve_order.duplicate()


## The bottom line at the gramophone: what is playing, what a click does, the keys.
func prompt() -> String:
	var parts: PackedStringArray = PackedStringArray()
	if state.playing():
		parts.append(T.GRAMO_PLAYING % [VinylRecords.track(state.on_platter, state.platter_side()),
				VinylRecords.side_name(state.platter_side())])
	var action: String = hint()
	if not action.is_empty():
		parts.append(T.CLICK % action)
	if state.can_flip() and not record_busy():
		parts.append(T.GRAMO_FLIP)
	if _sleeve_order.size() > 1 and state.in_hand < 0 and _drag.is_empty():
		parts.append(T.GRAMO_BROWSE)
	parts.append(T.LEAVE)
	# What comes next stands above the keys, as at the tea corner; with the pointer on that thing the click's own
	# text says it all.
	var next: String = next_step()
	var above: String = "" if next.is_empty() or next == hover else String(T.GRAMO_NEXT[next.get_slice(":", 0)])
	return ("%s\n" % above if not above.is_empty() else "") + "    ".join(parts)


## The next thing to touch on the way to music: "lid", "sleeve:<id>", "platter", "button", "arm" or "cue"; "" while
## the music plays, while something is on its way, and when nothing leads on (the needle is down past the music,
## the gramophone is not plugged in, a record is in the hand over a full platter).
func next_step() -> String:
	if not _drag.is_empty() or record_busy() or state.playing() or state.returning:
		return ""
	if not state.lid_open:
		return "lid"
	if state.in_hand >= 0:
		return "platter" if state.can_place() else ""
	if state.on_platter < 0:
		for record_id: int in _sleeve_order:
			if state.tray.has(record_id):
				return "sleeve:%d" % record_id
		return ""
	if not state.motor_on:
		return "button" if state.powered else ""
	if state.cue_down:
		return ""
	return "arm" if state.arm_radius > state.record_radius else "cue"


## What a left click does where the pointer is (or why it cannot), "" when nothing.
func hint() -> String:
	if _drag == "sleeve":
		return T.GRAMO_PULL_UP
	if _drag == "arm":
		return T.GRAMO_DROP_ARM
	if record_busy():
		return ""
	if hover.begins_with("sleeve:"):
		var record_id: int = int(hover.trim_prefix("sleeve:"))
		if state.in_hand >= 0:
			return T.GRAMO_INTO_SLEEVE
		if state.tray.has(record_id):
			return T.GRAMO_TAKE_RECORD % VinylRecords.title(record_id)
		return T.GRAMO_SLEEVE_EMPTY
	match hover:
		"platter":
			if state.in_hand >= 0:
				if state.can_place():
					return T.GRAMO_PLACE
				if not state.lid_open:
					return T.GRAMO_OPEN_LID_FIRST
				if state.on_platter >= 0:
					return T.GRAMO_PLATTER_FULL
				return T.GRAMO_ARM_OFF_FIRST
			if state.on_platter >= 0:
				if state.can_lift():
					return T.GRAMO_LIFT
				return T.GRAMO_NEEDLE_UP_FIRST if state.lid_open else T.GRAMO_OPEN_LID_FIRST
		"arm":
			if state.returning:
				return ""
			return T.GRAMO_MOVE_ARM if state.can_move_arm() else T.GRAMO_OPEN_LID_FIRST
		"cue":
			return T.GRAMO_CUE_UP if state.cue_down else T.GRAMO_CUE_DOWN
		"button":
			var text: String = T.GRAMO_MOTOR_OFF if state.motor_on else T.GRAMO_MOTOR_ON
			return text if state.powered else T.GRAMO_UNPLUGGED % text
		"speed":
			return T.GRAMO_TO_33 if state.speed_45 else T.GRAMO_TO_45
		"volume":
			return T.GRAMO_VOLUME % [state.volume_step + 1, TurntableState.VOLUME_STEPS]
		"lid":
			return T.GRAMO_LID_SHUT if state.lid_open else T.GRAMO_LID_OPEN
	return ""


## The outlines: a strong one on the thing under the pointer, a faint one on the thing the next step is about.
func _show_outlines() -> void:
	var now: Array[Node3D] = _nodes_of(hover) if _drag.is_empty() and not hint().is_empty() else ([] as Array[Node3D])
	var next: Array[Node3D] = []
	for node: Node3D in _nodes_of(next_step()):
		if not now.has(node):
			next.append(node)
	_outline.show_on(now)
	_next_outline.show_on(next)


## The meshes of a part as `hover` names it.
func _nodes_of(part: String) -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	if part.begins_with("sleeve:"):
		var sleeve: MeshInstance3D = _sleeves.get(int(part.trim_prefix("sleeve:")))
		if sleeve != null:
			nodes.append(sleeve)
	elif part == "volume":
		if _knob != null:
			nodes.append(_knob)
	elif OUTLINED.has(part):
		var mesh: MeshInstance3D = _devices.part(OUTLINED[part])
		if mesh != null:
			nodes.append(mesh)
	return nodes


## A record is on its way (out of or into a sleeve, on or off the platter, turning over): until it is there the
## clicks that would cross its way are left out.
func record_busy() -> bool:
	return not _steps.is_empty() or _browsed >= 0


## Nothing is on its way: no record, not the hand, the lid or the view (tests wait for this before they aim).
func settled() -> bool:
	var lid_pose: Basis = _devices.pose("lid", "open" if state.lid_open else "closed").basis
	return not record_busy() and _drag.is_empty() and _hand_still and is_equal_approx(_view_mix, 1.0 if _handling() else 0.0) \
			and _devices.part_transform("lid").basis.is_equal_approx(lid_pose)


## Where the middle of the record in the hand is (turntable frame; tests).
func hand_point() -> Vector3:
	return _hand_point


# --------------------------------------------------------------------------------------------
# What the player does
# --------------------------------------------------------------------------------------------

func press() -> void:
	_update_hover()
	if hover.begins_with("sleeve:"):
		var record_id: int = int(hover.trim_prefix("sleeve:"))
		if record_busy():
			return
		if state.in_hand >= 0:
			_put_back()
		elif state.tray.has(record_id):
			_drag = "sleeve"
			_drag_record = record_id
			_drag_from = pointer
			_pull = 0.0
			_pull_goal = 0.0
			_moving = record_id
			_side_angle = 0.0
		hint_changed.emit()
		return
	match hover:
		"platter":
			# Only with the lid standing open: on its way it swings through where the record would go.
			if record_busy() or not _lid_open_now:
				pass
			elif state.in_hand >= 0:
				_place()
			else:
				_lift()
		"arm":
			if not record_busy() and state.can_move_arm():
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
		"volume":
			# A click turns it up a step, and from the top round to the quietest.
			state.set_volume((state.volume_step + 1) % TurntableState.VOLUME_STEPS)
		"lid":
			if not record_busy():
				_toggle_lid()
	hint_changed.emit()


func release() -> void:
	_end_drag()
	_update_hover()


## Turns the record over: on the platter where it lies, in the hand where the lid is out of its reach.
func flip_record() -> void:
	if record_busy() or not _drag.is_empty() or not state.can_flip():
		return
	var on_platter: bool = state.in_hand < 0
	if on_platter and not _lid_open_now:
		return
	var record_id: int = state.on_platter if on_platter else state.in_hand
	var from_angle: float = PI * state.side
	if not state.flip():
		return
	_moving = record_id
	_side_angle = from_angle
	var steps: Array[Dictionary] = []
	if not on_platter and not _flip_fits(_hand_point):
		steps.append({"kind": "glide", "to": Vector3(_hand_point.x, CARRY_HEIGHT, _flip_z)})
	steps.append({"kind": "flip", "from": from_angle, "to": PI * state.side, "platter": on_platter})
	_start(steps)
	hint_changed.emit()


func _end_drag() -> void:
	if _drag == "sleeve":
		# Let go: a record the hand got all the way out comes out, any other slides back into its sleeve.
		var steps: Array[Dictionary] = []
		if _pull_goal >= 1.0:
			steps.append({"kind": "pull", "to": 1.0})
			steps.append({"kind": "take"})
		else:
			steps.append({"kind": "pull", "to": 0.0})
		_start(steps)
	_drag = ""
	_drag_record = -1


## The moving record is all the way out of its sleeve: into the hand, and flat above the crate.
func _take_out() -> void:
	var record_id: int = _moving
	_drag = ""
	_drag_record = -1
	var steps: Array[Dictionary] = []
	if not state.take_out(record_id):
		steps.append({"kind": "pull", "to": 0.0})
		_start(steps)
		return
	_side_angle = 0.0
	_hand_point = _over_sleeve(record_id)
	_hand_goal = _hand_point
	_pull = 0.0
	steps.append({"kind": "blend", "pose": _moving_in_hand, "sec": TAKE_SEC})
	_start(steps)
	hint_changed.emit()


## The record in the hand goes back: over its sleeve, upright, and down into it.
func _put_back() -> void:
	var record_id: int = state.in_hand
	if record_id < 0:
		return
	_side_angle = PI * state.side
	# The state reports its sound at once; the record's step plays it when the record is at its sleeve.
	_held_sound = &"record_in"
	var went: bool = state.put_back()
	_held_sound = &""
	if not went:
		return
	if not _sleeves.has(record_id):
		_play(SOUND_OF[&"record_in"])
		return
	_moving = record_id
	_pull = 1.0
	var steps: Array[Dictionary] = [{"kind": "glide", "to": _over_sleeve(record_id)},
			{"kind": "blend", "pose": _pose_in_sleeve.bind(record_id, 1.0), "sec": TAKE_SEC}, {"kind": "sound", "of": &"record_in"},
			{"kind": "pull", "to": 0.0}]
	_start(steps)


## The record in the hand goes over the spindle and down onto the platter.
func _place() -> void:
	var record_id: int = state.in_hand
	_side_angle = PI * state.side
	_held_sound = &"record_placed"
	var laid: bool = state.place_on_platter()
	_held_sound = &""
	if not laid:
		return
	_moving = record_id
	var over: Vector3 = _over_spindle()
	if Vector2(_hand_point.x - over.x, _hand_point.z - over.z).length() <= ARRIVED:
		over.y = _hand_point.y          # already over the spindle: straight down from where it is
	else:
		over.y = CARRY_HEIGHT
	var way: float = clampf((over.y - _over_spindle().y) / (CARRY_HEIGHT - _over_spindle().y), 0.0, 1.0)
	var steps: Array[Dictionary] = [{"kind": "glide", "to": over},
			{"kind": "blend", "pose": _moving_on_platter, "sec": PLACE_SEC * lerpf(1.0, 1.7, way)}, {"kind": "sound", "of": &"record_placed"}]
	_start(steps)


## The record on the platter comes straight up into the hand.
func _lift() -> void:
	var record_id: int = state.on_platter
	_side_angle = PI * state.platter_side()
	if not state.lift_from_platter():
		return
	_moving = record_id
	_pose = _platter_pose(_side_angle)
	_hand_point = _over_spindle()
	_hand_goal = _hand_point
	var steps: Array[Dictionary] = [{"kind": "blend", "pose": _moving_in_hand, "sec": PLACE_SEC}]
	_start(steps)


## The lid swings through the air over the deck: a record in the hand steps aside over the crate first.
func _toggle_lid() -> void:
	if state.in_hand >= 0 and _hand_point.x > _crate_x_max + ARRIVED:
		_moving = state.in_hand
		_side_angle = PI * state.side
		var steps: Array[Dictionary] = [{"kind": "glide", "to": Vector3(_crate_x_max, CARRY_HEIGHT, _hand_point.z)}, {"kind": "lid"}]
		_start(steps)
	else:
		state.toggle_lid()


func _start(steps: Array[Dictionary]) -> void:
	_steps = steps
	_step_begun = false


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
# Where a record is
# --------------------------------------------------------------------------------------------

## Standing in its sleeve, side A towards the room, `pull` (0..1) of the way out of the sleeve's open top.
func _pose_in_sleeve(record_id: int, pull: float) -> Transform3D:
	var sleeve: Transform3D = _sleeves[record_id].global_transform
	var travel: float = _sleeve_size * 0.5 + _record_radius + PULL_CLEAR
	return sleeve * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, _sleeve_size * 0.5 + pull * travel, 0.0))


## Flat in the hand, turned `angle` about its own x.
func _hand_pose(angle: float) -> Transform3D:
	return _frame * Transform3D(Basis(Vector3.RIGHT, angle), _hand_point)


## Lying on the platter and turning with it.
func _platter_pose(angle: float) -> Transform3D:
	var centre: Vector3 = Vector3(_platter_center.x, _record_y + _record_thickness * 0.5, _platter_center.z)
	return _frame * Transform3D(Basis(Vector3.UP, state.platter_angle) * Basis(Vector3.RIGHT, angle), centre)


func _moving_in_hand() -> Transform3D:
	return _hand_pose(_side_angle)


func _moving_on_platter() -> Transform3D:
	return _platter_pose(_side_angle)


## Where a record's disc is (room coordinates); null while the record is not in the room.
func _disc_pose(record_id: int) -> Variant:
	if record_id == _moving:
		return _pose
	if state.on_platter == record_id:
		return _platter_pose(PI * state.platter_side())
	if state.in_hand == record_id:
		return _hand_pose(PI * state.side)
	if state.tray.has(record_id) and _sleeves.has(record_id):
		return _pose_in_sleeve(record_id, 0.0)
	return null


## The hand's place over the spindle (turntable frame): as low as the record comes before it is laid on.
func _over_spindle() -> Vector3:
	return Vector3(_platter_center.x, _record_y + _record_thickness * 0.5 + HOVER_HEIGHT, _platter_center.z)


## The hand's place over a sleeve (turntable frame): where the record tips flat after it came out.
func _over_sleeve(record_id: int) -> Vector3:
	var out: Vector3 = _from_world(_pose_in_sleeve(record_id, 1.0).origin)
	return Vector3(out.x, CARRY_HEIGHT, clampf(out.z, _z_min, _z_max))


## A record turning over at `point` reaches nothing: over the crate (left of the lid) or in front of the lid.
func _flip_fits(point: Vector3) -> bool:
	return absf(point.y - CARRY_HEIGHT) <= ARRIVED and (point.x <= _crate_x_max + ARRIVED or point.z >= _flip_z - ARRIVED)


## The nearest place to `at` (x, z in the turntable's frame, at CARRY_HEIGHT) where the flat record touches
## nothing: over the chest, off the wall, and round the open lid's side walls and top panel. While the lid is
## shut or on its way the record stays left of the lid's swing, over the crate.
func _keep_clear(at: Vector2) -> Vector2:
	var low: Vector2 = Vector2(_x_min, _z_min)
	var high: Vector2 = Vector2(_platter_center.x if _lid_open_now else _crate_x_max, _z_max)
	var point: Vector2 = at.clamp(low, high)
	if not _lid_open_now:
		return point
	var keep: float = _record_radius + CLEARANCE + LID_WALL * 0.5
	for _pass: int in range(3):
		for piece: PackedVector2Array in _lid_plan:
			var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(point, piece[0], piece[1])
			var off: Vector2 = point - nearest
			if off.length() < keep:
				point = nearest + (off.normalized() if off.length() > 0.00001 else Vector2(0.0, 1.0)) * keep
		point = point.clamp(low, high)
	return point


## Moves the hand towards `goal` (turntable frame) and tells whether it is there. The record travels flat at
## CARRY_HEIGHT, kept clear after every piece of the way; it leaves that height only straight above its goal
## (down to the spindle). `follow`: it trails the pointer softly; otherwise it goes at GLIDE_SPEED or faster.
func _move_hand(goal: Vector3, delta: float, follow: bool) -> bool:
	var at: Vector2 = Vector2(_hand_point.x, _hand_point.z)
	var to: Vector2 = Vector2(goal.x, goal.z)
	var height: float = _hand_point.y
	var away: float = at.distance_to(to)
	var share: float = 1.0 - exp(-delta / FOLLOW_SEC)
	if away > ARRIVED and height < CARRY_HEIGHT - ARRIVED:
		# Up from over the spindle first.
		height = move_toward(height, CARRY_HEIGHT, maxf((CARRY_HEIGHT - height) * share, RISE_SPEED * delta))
	elif away > ARRIVED:
		height = CARRY_HEIGHT
		var left: float = minf(maxf(away * share, (FOLLOW_SPEED if follow else GLIDE_SPEED) * delta), away)
		while left > 0.0:
			var piece: float = minf(left, HAND_STEP)
			left -= piece
			at = _keep_clear(at.move_toward(to, piece))
	else:
		at = to
		height = move_toward(height, goal.y, maxf(absf(goal.y - height) * share, RISE_SPEED * delta))
	_hand_point = Vector3(at.x, height, at.y)
	return at.distance_to(to) <= ARRIVED and absf(height - goal.y) <= ARRIVED


## Where the pointer asks the record in the hand to be: over the spindle when it points at the middle of the
## free platter, otherwise under the pointer at CARRY_HEIGHT.
func _pointer_goal() -> Vector3:
	if _lid_open_now and state.can_place():
		var deck: Variant = _pointer_on_plane(_record_y + _record_thickness)
		if deck != null:
			var pointed: Vector3 = deck
			if Vector2(pointed.x - _platter_center.x, pointed.z - _platter_center.z).length() <= SNAP_RADIUS:
				return _over_spindle()
	var carried: Variant = _pointer_on_plane(CARRY_HEIGHT)
	if carried == null:
		return Vector3(_hand_point.x, CARRY_HEIGHT, _hand_point.z)
	var held: Vector3 = carried
	return Vector3(held.x, CARRY_HEIGHT, held.z)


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
	_show_volume_knob(delta)
	_lid_open_now = state.lid_open and _devices.part_transform("lid").basis.is_equal_approx(_devices.pose("lid", "open").basis)
	if _focused and camera_free:
		_view_mix = move_toward(_view_mix, 1.0 if _handling() else 0.0, delta / VIEW_SEC)
	# The sleeves first: a record in the crate goes where its sleeve is now, not where it was in the last picture (while
	# leafing it stuck out through the cover).
	_update_sleeves(delta)
	_update_record(delta)


## A record is in the hand or on its way between the crate and the hand: the view steps back.
func _handling() -> bool:
	if _drag == "sleeve" or state.in_hand >= 0:
		return true
	return _moving >= 0 and state.on_platter != _moving


## The moving record: pulled by the dragging hand, on its steps, or following the pointer in the hand.
func _update_record(delta: float) -> void:
	_hand_still = true
	if hold:
		delta = 0.0
	if _drag == "sleeve":
		_pull = move_toward(_pull, _pull_goal, PULL_RATE * delta)
		_pose = _pose_in_sleeve(_drag_record, _pull)
		if _pull >= 1.0:
			_take_out()
	if not _steps.is_empty():
		_run_steps(delta)
	elif _drag != "sleeve":
		_moving = -1
		if state.in_hand >= 0:
			if state.mirror:
				_side_angle = PI * state.side
				_move_hand(_over_sleeve(state.in_hand), delta, true)       # another player holds it
			elif not _focused:
				_put_back()             # stepped back from the gramophone with a record in the hand
			else:
				if _drag.is_empty():
					_hand_goal = _pointer_goal()
				var before: Vector3 = _hand_point
				_move_hand(_hand_goal, delta, true)
				_hand_still = before.distance_to(_hand_point) < 0.0002
	for record_id: int in _discs:
		var disc: MeshInstance3D = _discs[record_id]
		var place: Variant = _disc_pose(record_id)
		disc.visible = place != null
		if place != null:
			disc.global_transform = place


## The moving record's way is a queue of steps, each a Dictionary with its `kind`:
##   pull   {to}                  slides in its sleeve's plane until it is `to` (0..1) of the way out
##   take                         is all the way out: into the hand (`_take_out`)
##   blend  {pose, sec}           eases from where it is to `pose` (a Callable: the place in room coordinates)
##   glide  {to}                  the hand carries it to `to` (turntable frame), kept clear on the way
##   flip   {from, to, platter}   turns over (angles about its own x), lifted by its radius
##   lid                          the lid opens or shuts
##   sound  {of}                  plays the state's sound that was held back until now
func _run_steps(delta: float) -> void:
	for _turn: int in range(8):
		if _steps.is_empty():
			return
		var step: Dictionary = _steps[0]
		if not _step_begun:
			_step_begun = true
			_step_time = 0.0
			_step_from = _pose
		_step_time += delta
		var done: bool = true
		match String(step["kind"]):
			"pull":
				_pull = move_toward(_pull, float(step["to"]), SLIDE_RATE * delta)
				_pose = _pose_in_sleeve(_moving, _pull)
				done = is_equal_approx(_pull, float(step["to"]))
			"take":
				_take_out()
				continue
			"blend":
				var share: float = clampf(_step_time / float(step["sec"]), 0.0, 1.0)
				var goal: Transform3D = (step["pose"] as Callable).call()
				_pose = _step_from.interpolate_with(goal, smoothstep(0.0, 1.0, share))
				done = share >= 1.0
			"glide":
				done = _move_hand(step["to"], delta, false) or _step_time > GLIDE_TIMEOUT_SEC
				_pose = _hand_pose(_side_angle)
			"flip":
				var turned: float = smoothstep(0.0, 1.0, clampf(_step_time / FLIP_SEC, 0.0, 1.0))
				_side_angle = lerpf(float(step["from"]), float(step["to"]), turned)
				var lying: Transform3D = _platter_pose(_side_angle) if bool(step["platter"]) else _hand_pose(_side_angle)
				_pose = lying.translated(_frame.basis.y.normalized() * (_record_radius + FLIP_CLEAR) * sin(PI * turned))
				done = _step_time >= FLIP_SEC
			"lid":
				state.toggle_lid()
			"sound":
				_play(SOUND_OF.get(step["of"], &""))
		if not done:
			return
		_steps.pop_front()
		_step_begun = false


func _update_sleeves(delta: float) -> void:
	for index: int in range(_sleeve_order.size()):
		var record_id: int = _sleeve_order[index]
		var rise: float = 0.0
		if _moving == record_id:
			# It comes up with its record and sinks back as the record leaves it or slides home.
			rise = SLEEVE_RISE * minf(_pull * 2.5, 1.0)
		elif _focused and _moving < 0 and _drag.is_empty() and state.in_hand < 0 and hover == "sleeve:%d" % record_id:
			rise = 0.015
		var sleeve: MeshInstance3D = _sleeves[record_id]
		if record_id == _browsed:
			_move_browsed(sleeve, _crate * _slot_transform(index), delta)
			continue
		sleeve.global_transform = sleeve.global_transform.interpolate_with(_crate * _slot_transform(index).translated_local(Vector3.UP * rise), 0.35)


## The sleeve on its way over the others: up in its own plane, across, and down into its new slot.
func _move_browsed(sleeve: MeshInstance3D, to: Transform3D, delta: float) -> void:
	_browse_time += delta
	var way: float = clampf(_browse_time / BROWSE_SEC, 0.0, 1.0)
	var up: float = smoothstep(0.0, 0.42, way) * (1.0 - smoothstep(0.58, 1.0, way))
	var place: Transform3D = _browse_from.interpolate_with(to, smoothstep(0.38, 0.62, way))
	sleeve.global_transform = place.translated_local(Vector3.UP * (_sleeve_size + BROWSE_CLEAR) * up)
	if way >= 1.0:
		sleeve.global_transform = to
		_browsed = -1
		hint_changed.emit()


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


## How far the playing music is from the groove under the needle, in seconds (0 when nothing plays).
func music_drift() -> float:
	if _music == null or not _music.playing:
		return 0.0
	return absf(_music.get_playback_position() - state.track_time())


func _update_audio() -> void:
	if state.playing():
		var playing_side: Vector2i = Vector2i(state.on_platter, state.platter_side())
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
		_music.volume_db = VOLUME_DB[state.volume_step]
	elif _music.playing:
		_music.stop()
	if state.sounding():
		if not _crackle.playing:
			_crackle.play()
		_crackle.pitch_scale = maxf(state.pitch(), 0.05)
		_crackle.volume_db = CRACKLE_DB + VOLUME_DB[state.volume_step] + linear_to_db(maxf(VinylRecords.crackle(state.on_platter) / 0.22, 0.01))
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
	if kind == _held_sound:
		# The record is still on its way there: its step plays the sound when it arrives.
		return
	_play(SOUND_OF.get(kind, &""))


func _play(sound: StringName) -> void:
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
	if _knob != null:
		var knob_distance: float = _ray_box(_knob, origin, direction, KNOB_GRAB)
		if knob_distance >= 0.0 and knob_distance < best_distance:
			best = "volume"
			best_distance = knob_distance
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
	if not state.lid_open and best in ["platter", "arm", "cue", "button", "speed", "volume"]:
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
		world = sleeve.global_transform * Vector3(0.0, _sleeve_size - 0.004, 0.0)
	else:
		match target:
			"platter":
				world = _to_world(Vector3(_platter_center.x - 0.10, _record_y + _record_thickness, _platter_center.z + 0.02))
			"spindle":
				world = _to_world(Vector3(_platter_center.x, _record_y + _record_thickness, _platter_center.z))
			"arm":
				var angle: float = _arm_rest if state.at_rest() else angle_of_radius(state.arm_radius)
				world = _to_world(_pivot + Vector3(cos(angle), 0.0, -sin(angle)) * (_arm_length - 0.02) + Vector3.UP * _arm_drop())
			"volume":
				world = _to_world(_knob_at + Vector3.UP * KNOB_HEIGHT * 0.5)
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


## Where on screen a point of the turntable's frame is (tests carry the record there).
func screen_point_at(local: Vector3) -> Vector2:
	return _camera().unproject_position(_to_world(local))


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

## A disc for every record, each with its own two labels.
func _build_discs() -> void:
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = _record_radius
	disc.bottom_radius = _record_radius
	disc.height = _record_thickness
	disc.radial_segments = 96
	disc.rings = 1
	var grooves: Dictionary = _room.data["turntable"]["grooves"]
	for record_id: int in range(VinylRecords.count()):
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = VINYL_SHADER
		material.set_shader_parameter(&"art", load(VinylRecords.art_path()))
		material.set_shader_parameter(&"label_radius", float(_room.data["turntable"]["record"]["label_radius"]))
		material.set_shader_parameter(&"record_radius", _record_radius)
		material.set_shader_parameter(&"music_in", float(grooves["music_in"]))
		material.set_shader_parameter(&"music_out", float(grooves["music_out"]))
		var front: Rect2 = VinylRecords.art_rect(record_id, "label", 0)
		var back: Rect2 = VinylRecords.art_rect(record_id, "label", 1)
		material.set_shader_parameter(&"label_a", Vector4(front.position.x, front.position.y, front.size.x, front.size.y))
		material.set_shader_parameter(&"label_b", Vector4(back.position.x, back.position.y, back.size.x, back.size.y))
		material.set_shader_parameter(&"dust", 1.0 if VinylRecords.is_dusty(record_id) else 0.0)
		var node: MeshInstance3D = MeshInstance3D.new()
		node.name = "Record%d" % record_id
		node.mesh = disc
		node.material_override = material
		node.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		node.visible = false
		add_child(node)
		_discs[record_id] = node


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


## A sleeve: an envelope standing on its bottom edge (origin there), the front art on +Z, the back art on -Z,
## open at the top (+Y): the record stands between its two walls and leaves through the opening. The walls show
## their dark inside through it. One material: the record art atlas, darkened by the vertex colour.
func _sleeve_mesh(record_id: int) -> ArrayMesh:
	var s: float = _sleeve_size
	var h: float = _sleeve_thickness * 0.5
	var inside: float = h - 0.0006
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
	_quad(tool, [Vector3(x0, 0.0, -h), Vector3(x1, 0.0, -h), Vector3(x1, 0.0, h), Vector3(x0, 0.0, h)], Vector3.DOWN, edge, true)
	_quad(tool, [Vector3(x0, 0.0, -h), Vector3(x0, 0.0, h), Vector3(x0, s, h), Vector3(x0, s, -h)], Vector3.LEFT, edge, true)
	_quad(tool, [Vector3(x1, 0.0, h), Vector3(x1, 0.0, -h), Vector3(x1, s, -h), Vector3(x1, s, h)], Vector3.RIGHT, edge, true)
	# The inside of the two walls and their top edges.
	_quad(tool, [Vector3(x1, 0.0, inside), Vector3(x0, 0.0, inside), Vector3(x0, s, inside), Vector3(x1, s, inside)], Vector3.FORWARD, edge, true, 0.22)
	_quad(tool, [Vector3(x0, 0.0, -inside), Vector3(x1, 0.0, -inside), Vector3(x1, s, -inside), Vector3(x0, s, -inside)], Vector3.BACK, edge, true, 0.22)
	_quad(tool, [Vector3(x0, s, h), Vector3(x1, s, h), Vector3(x1, s, inside), Vector3(x0, s, inside)], Vector3.UP, edge, true, 0.8)
	_quad(tool, [Vector3(x0, s, -inside), Vector3(x1, s, -inside), Vector3(x1, s, -h), Vector3(x0, s, -h)], Vector3.UP, edge, true, 0.8)
	tool.generate_tangents()
	var mesh: ArrayMesh = tool.commit()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = load(VinylRecords.art_path())
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(0, mat)
	return mesh


## Two triangles of a quad (corners given counter-clockwise seen from outside: bottom-left, bottom-right,
## top-right, top-left) with the picture `rect` of the atlas on it (`flat`: one colour of it), darkened to
## `shade`. Godot's front faces wind clockwise, so the triangles take the corners in the opposite order.
static func _quad(tool: SurfaceTool, corners: Array[Vector3], normal: Vector3, rect: Rect2, flat: bool, shade: float = 1.0) -> void:
	var uvs: Array[Vector2] = [
		Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.end.y),
		Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.position.y)]
	if flat:
		uvs = [rect.position, rect.position, rect.position, rect.position]
	for index: int in [0, 2, 1, 0, 3, 2]:
		tool.set_normal(normal)
		tool.set_color(Color(shade, shade, shade))
		tool.set_uv(uvs[index])
		tool.add_vertex(corners[index])


## The volume knob on the deck, in the row of the start button and the speed switch, in the button's own material;
## a dark mark on its top shows where it stands.
func _build_volume_knob() -> void:
	var button: MeshInstance3D = _devices.part("tt_button")
	var switch: MeshInstance3D = _devices.part("tt_speed")
	if button == null or switch == null:
		return
	var from: Vector3 = _from_world(_devices.part_center("tt_button"))
	var past: Vector3 = _from_world(_devices.part_center("tt_speed"))
	var at: Vector3 = from + (past - from) * KNOB_ALONG
	# The deck's top is where the switch stands: its lowest point.
	var deck: float = INF
	var box: AABB = switch.mesh.get_aabb()
	for corner: int in range(8):
		deck = minf(deck, _from_world(switch.global_transform * box.get_endpoint(corner)).y)
	at.y = deck + KNOB_HEIGHT * 0.5
	var body: CylinderMesh = CylinderMesh.new()
	body.top_radius = KNOB_RADIUS * 0.9
	body.bottom_radius = KNOB_RADIUS
	body.height = KNOB_HEIGHT
	body.radial_segments = 12
	body.rings = 1
	_knob = MeshInstance3D.new()
	_knob.name = "VolumeKnob"
	_knob.mesh = body
	_knob.material_override = button.get_active_material(0)
	add_child(_knob)
	_knob_at = at
	var mark: MeshInstance3D = MeshInstance3D.new()
	var line: BoxMesh = BoxMesh.new()
	line.size = Vector3(0.003, 0.0012, KNOB_RADIUS * 0.75)
	mark.mesh = line
	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color(0.07, 0.06, 0.05)
	dark.roughness = 0.9
	mark.material_override = dark
	mark.position = Vector3(0.0, KNOB_HEIGHT * 0.5 + 0.0004, -KNOB_RADIUS * 0.45)
	_knob.add_child(mark)
	_show_volume_knob(0.0)


## The knob turned to where the volume stands: over `delta` seconds of travel, at once with 0.
func _show_volume_knob(delta: float) -> void:
	if _knob == null:
		return
	var share: float = float(state.volume_step) / float(TurntableState.VOLUME_STEPS - 1)
	var goal: float = deg_to_rad(KNOB_TURN_DEG) * (0.5 - share)
	_knob_turn = goal if delta <= 0.0 else lerp_angle(_knob_turn, goal, clampf(delta * 14.0, 0.0, 1.0))
	_knob.global_transform = Transform3D(_frame.basis * Basis(Vector3.UP, _knob_turn), _to_world(_knob_at))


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
