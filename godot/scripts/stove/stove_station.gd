class_name StoveStation
extends Node3D
## The hand game at the stove: lighting the laid fire with a match (plan_kamna.md, part C, point 13).
##
## The game puts the player's view to the stove's door (`focus_view`) and passes the mouse on, as at the gramophone.
## The player takes the door with the mouse and pulls it open: the door follows the hand, its hinge creaks as fast
## as it moves, it can be left ajar, and let go near the frame it falls shut. The matchbox comes from the side
## table into the hand; a press on the box takes a match, and a short fast stroke along the box's striking side
## lights it (a slow one only scratches; three scratches break the match and the next one is taken). The burning
## match follows the pointer and burns down; held at the paper the paper catches little by little
## (`ClubhouseState.request_hold_match`), and taken away too soon the paper goes out again. The door is pulled
## shut, and the station says it is done (`done`).
##
## The rules of the fire are `StoveFire`'s, its look is `StoveView`'s; this node only moves the door, the matchbox
## and the match (prop parts of the room build, `RoomDevices`), draws the match's flame, its light and the sparks,
## and plays the hand game's own sounds.

signal done

enum MatchState { NONE, STRIKING, BURNING }

const FOCUS_FOV: float = 50.0
## The view at the stove in the firebox's frame (x across, y up from the grate, +z out of the door).
const EYE: Vector3 = Vector3(0.0, 0.30, 0.86)
const LOOK_AT: Vector3 = Vector3(0.0, 0.11, 0.10)
## Where the matchbox is held, in the view's own frame, and how it is turned there (its top and its near striking
## side both show).
const BOX_IN_VIEW: Vector3 = Vector3(0.15, -0.085, -0.30)
const BOX_TILT_DEG: float = 40.0
const BOX_TURN_DEG: float = -8.0
const BOX_SEC: float = 0.55
## The matchbox's striking side in the box's own frame: its half length, and where a match's head runs on it.
const STRIP_HALF: float = 0.024
const STRIP_Z: float = 0.0183 + 0.0026
const MATCH_LENGTH: float = StoveMatches.MATCH_HEAD
## A stroke lights the match when its head runs this far along the strip within `STRIKE_SEC`; slower, it scratches.
## A stroke that takes longer than `STROKE_FORGET_SEC` is no stroke at all.
const STROKE_LENGTH: float = 0.030
const STRIKE_SEC: float = 0.22
const STROKE_FORGET_SEC: float = 0.9
const TRIES_PER_MATCH: int = 3
const MATCH_BURN_SEC: float = 7.5
## The flame eats this share of the match in its first half second (the head) and this much more over its life.
const MATCH_HEAD_SHARE: float = 0.13
const MATCH_BURNS: float = 0.58
## The door: the whole swing is a pull across this share of the view's width; pulled further than `DOOR_LATCH`
## it is open (unlatched); let go nearer than `DOOR_FALLS_SHUT` it falls shut, further than `DOOR_FALLS_OPEN` it
## swings wide; from `DOOR_REACH` on a hand gets into the firebox. The held door follows the hand at `DOOR_FOLLOW`.
const DOOR_PULL_SHARE: float = 0.26
## A pull down opens the door and a pull up shuts it as well, at this share of a pull sideways.
const DOOR_PULL_DOWN: float = 1.0
## Let go while it moves, the door swings on by itself: at most this fast (swings per second), losing its speed at
## `DOOR_FRICTION` (1/s), until it is slower than `DOOR_REST`.
const DOOR_COAST_MAX: float = 3.0
const DOOR_FRICTION: float = 3.2
const DOOR_REST: float = 0.12
const DOOR_LATCH: float = 0.04
const DOOR_FALLS_SHUT: float = 0.12
const DOOR_FALLS_OPEN: float = 0.90
const DOOR_REACH: float = 0.6
const DOOR_FOLLOW: float = 16.0
## The hinge creaks while the door moves faster than `HINGE_QUIET` (whole swings per second), loudest and highest
## at `HINGE_FAST`.
const HINGE_QUIET: float = 0.05
const HINGE_FAST: float = 1.8
const HINGE_DB: Vector2 = Vector2(-26.0, -7.0)
const HINGE_PITCH: Vector2 = Vector2(0.82, 1.30)
## The plane the match's head moves on inside the door's opening (firebox frame z), and the part of it that is
## "at the paper": |x| up to, y up to.
const REACH_Z: float = 0.235
const PAPER_HALF_WIDTH: float = 0.12
const PAPER_TOP: float = 0.13
const PAPER_POINT: Vector3 = Vector3(0.0, 0.07, 0.10)
## The front of the crumpled paper (firebox frame z) and the part of it a match can light: |x| up to, y from, to.
const PAPER_FRONT: float = 0.07
const PAPER_HALF_REACH: float = 0.08
const PAPER_LOW: float = 0.05
const PAPER_HIGH: float = 0.10
## Away from the firebox the match is carried this far in front of the eyes.
const CARRY_DISTANCE: float = 0.30
const FOLLOW_RATE: float = 14.0
## A piece of wood is carried this far in front of the eyes, lying this way (firebox frame); in the open door it
## points into the firebox; laid, it takes this long to get to its place.
const PIECE_CARRY: float = 0.46
const PIECE_CARRIED_ALONG: Vector3 = Vector3(0.55, -0.10, -1.0)
const PIECE_POKED_ALONG: Vector3 = Vector3(0.10, -0.18, -1.0)
const LAY_SEC: float = 0.35
const DONE_SEC: float = 0.8
const FEED_DOOR_SEC: float = 0.45       # the door's swing by itself, open for a piece of wood and shut after it
const NOTICE_SEC: float = 1.6
const POINTER_SPEED: float = 1.0
## The texts are `StationTexts`' (STOVE_*).
const T = preload("res://scripts/world/station_texts.gd")
## The room part behind each name of `hover` and `next_thing`.
const OUTLINED: Dictionary[String, String] = {"door": StoveView.DOOR, "box": StoveView.MATCHBOX, "paper": StoveView.PAPER}
const FLAME_COLOR: Color = Color(1.0, 0.52, 0.12)
const FLAME_CORE: Color = Color(1.0, 0.90, 0.58)
const LIGHT_COLOR: Color = Color(1.0, 0.70, 0.36)
const SOUNDS: Dictionary[StringName, Array] = {
	&"door_open": [preload("res://assets/sounds/stove/stove_door_open.ogg")],
	&"door_shut": [preload("res://assets/sounds/stove/stove_door_shut.ogg")],
	&"rattle": [preload("res://assets/sounds/stove/matchbox_rattle.ogg")],
	&"scratch": [preload("res://assets/sounds/stove/match_scratch_1.ogg"), preload("res://assets/sounds/stove/match_scratch_2.ogg")],
	&"strike": [preload("res://assets/sounds/stove/match_strike_1.ogg"), preload("res://assets/sounds/stove/match_strike_2.ogg"),
			preload("res://assets/sounds/stove/match_strike_3.ogg")],
	&"match_out": [preload("res://assets/sounds/stove/match_out.ogg")],
	&"paper_catch": [preload("res://assets/sounds/stove/paper_catch.ogg")],
}
const HINGE_LOOP: AudioStream = preload("res://assets/sounds/stove/stove_hinge_loop.ogg")

## Where the pointer is (viewport pixels) and what is under it: "" | "door" | "box".
var pointer: Vector2 = Vector2.ZERO
var hover: String = ""
## The match: not in the hand, on the box's striking side, or burning in the hand.
var match_state: MatchState = MatchState.NONE
## Scratches made with the match in the hand, matches broken, matches lit (tests read these).
var tries: int = 0
var matches_broken: int = 0
var matches_lit: int = 0
var pieces_laid: int = 0
## How many times each sound was started (tests read it).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _devices: RoomDevices = null
var _state: ClubhouseState = null
var _view: StoveView = null
var _frame: Transform3D = Transform3D.IDENTITY
var _opening: Array = [0.21, -0.017, 0.343, 0.25]       # half width, bottom, top, z of the door's opening
var _who: int = 0
var _focused: bool = false
var _camera_override: Camera3D = null
var _clock: float = 0.0
var _box_rest: Transform3D = Transform3D.IDENTITY
var _box_mix: float = 0.0                               # 0 = on the side table, 1 = in the hand
var _strip_at: float = 0.0                              # where on the strip the match's head is (box x)
var _stroke_from: float = 0.0
var _stroke_since: float = 0.0
var _stroke_dir: float = 0.0
var _head: Vector3 = Vector3.ZERO                       # the burning match's head (room coordinates)
var _match_left: float = 0.0
var _match_mat: ShaderMaterial = null                    # the match's own material: it chars as it burns
var _door_held: bool = false                            # the door is in the hand
var _door_auto: float = -1.0                            # where the door swings by itself (0 shut, 1 open), -1 = it does not
var _door_want: float = 0.0                             # where the hand pulls it (0 = shut, 1 = wide open)
var _door_way: float = -1.0                             # which way across the screen the door opens (-1 = to the left)
var _door_grip: Vector3 = Vector3.ZERO                  # the door's free edge in its own frame (the pointer holds it)
var _door_hinge: Vector3 = Vector3.ZERO                 # the door's hinged edge in its own frame
var _door_speed: float = 0.0                            # the held door's speed, eased (swings per second, + = opening)
var _door_coast: float = 0.0                            # the speed the let-go door still has
var _door_was: float = 0.0                              # the door's swing a frame ago
var _hinge_speed: float = 0.0                           # how fast the door moves, eased (swings per second)
var _hinge: AudioStreamPlayer3D = null
var _flare: float = 0.0                                 # the head's flash right after the strike, fading
var _match_held: bool = false                           # the burning match is (or was just now) held at the paper
var _lit_here: bool = false                             # the fire was lit or fed in this visit: shut the door and go
var _piece: MeshInstance3D = null                       # the piece of wood in the hand (feeding)
var _piece_box: AABB = AABB()
var _piece_axis: int = 0                                # the piece's long side: 0 x, 1 y, 2 z of its mesh
var _piece_centre: Vector3 = Vector3.ZERO
var _piece_along: Vector3 = Vector3.FORWARD
var _lay_left: float = -1.0                             # seconds left of the piece's way into the fire, -1 = in the hand
var _lay_from: Transform3D = Transform3D.IDENTITY
var _lay_to: Transform3D = Transform3D.IDENTITY
var _done_left: float = 0.0
var _notice: String = ""
var _notice_left: float = 0.0
var _flame: Node3D = null
var _flame_outer: MeshInstance3D = null
var _flame_core: MeshInstance3D = null
var _light: OmniLight3D = null
var _strike_sparks: CPUParticles3D = null
var _scratch_sparks: CPUParticles3D = null
var _catch_sparks: CPUParticles3D = null
var _speaker: AudioStreamPlayer3D = null
var _layer: CanvasLayer = null
var _pointer_view: RecordPlayer.PointerView = null
var _outline: ThingOutline = null                       # around the thing under the pointer
var _next_outline: ThingOutline = null                  # around the thing the next step is about


func setup(room: ClubhouseRoom, state: ClubhouseState) -> void:
	_room = room
	_devices = room.devices
	_state = state
	_state.stove_event.connect(_on_stove_event)
	_view = room.stove
	_frame = _view.firebox()
	_opening = room.data["stove"].get("opening", _opening)
	_box_rest = _devices.pose(StoveView.MATCHBOX, "rest")
	_match_mat = StoveMatches.dress(_devices)
	_find_door_grip()
	_door_was = _view.door_amount()
	_build_flame()
	_strike_sparks = _make_burst("StrikeSparks", 22, 0.32, Vector2(0.25, 0.9), 0.0026, 75.0)
	_scratch_sparks = _make_burst("ScratchSparks", 5, 0.2, Vector2(0.15, 0.5), 0.002, 60.0)
	_catch_sparks = _make_burst("CatchSparks", 26, 0.9, Vector2(0.15, 0.55), 0.004, 40.0)
	_catch_sparks.gravity = Vector3(0.0, -0.25, 0.0)
	_catch_sparks.transform = _frame * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), PAPER_POINT)   # its +z points up
	_speaker = AudioStreamPlayer3D.new()
	_speaker.name = "Hands"
	_speaker.unit_size = 1.5
	_speaker.max_polyphony = 4
	_speaker.position = _frame * Vector3(0.0, 0.15, 0.45)
	add_child(_speaker)
	var creak: AudioStreamOggVorbis = HINGE_LOOP.duplicate() as AudioStreamOggVorbis
	creak.loop = true
	_hinge = AudioStreamPlayer3D.new()
	_hinge.name = "Hinge"
	_hinge.stream = creak
	_hinge.unit_size = 1.5
	_hinge.position = _frame * Vector3(-0.22, 0.16, 0.26)
	add_child(_hinge)
	_layer = CanvasLayer.new()
	_layer.name = "Pointer"
	_layer.layer = 4
	_layer.visible = false
	add_child(_layer)
	_pointer_view = RecordPlayer.PointerView.new()
	_pointer_view.name = "PointerView"
	_pointer_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pointer_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_pointer_view)
	_outline = ThingOutline.new(T.HILITE, T.HILITE_PX, RoomLook.EXPOSURE)
	_next_outline = ThingOutline.new(T.NEXT_STEP, T.NEXT_STEP_PX, RoomLook.EXPOSURE, 1)
	_devices.part(StoveView.MATCH).visible = false


# --------------------------------------------------------------------------------------------
# Station focus (the game calls these like the gramophone's)
# --------------------------------------------------------------------------------------------

func focus_view() -> Transform3D:
	var from: Vector3 = _frame * EYE
	return Transform3D(Basis.looking_at(_frame * LOOK_AT - from, Vector3.UP), from)


func focus_fov() -> float:
	return FOCUS_FOV


## `piece_mesh`: the prop mesh of the piece of wood the participant carries to the stove ("" = empty hands). With
## a piece the visit is feeding, with no clicks: the door swings open, the piece goes in, and on a live fire the door
## shuts again and the visit ends (`done`). A fire that is only laid keeps the door open for the matches.
func enter(who: int, piece_mesh: String = "") -> void:
	_who = who
	_focused = true
	_lit_here = false
	_drop_piece()
	_door_auto = -1.0
	if not piece_mesh.is_empty():
		_piece = _room.make_prop_visual(piece_mesh)
	if _piece != null:
		# The hands are full: the door opens by itself and the piece goes in (play test with Eda, F7a).
		_door_auto = 1.0
		add_child(_piece)
		_piece_box = _piece.mesh.get_aabb()
		_piece_axis = _piece_box.size.max_axis_index()
		_piece_centre = focus_view() * Vector3(0.10, -0.10, -PIECE_CARRY)
		_piece_along = _frame.basis * PIECE_CARRIED_ALONG
		_piece.global_transform = _piece_pose(_piece_centre, _piece_along)
	_layer.visible = true
	pointer = get_viewport().get_visible_rect().size * 0.5
	_update_hover()


func leave() -> void:
	_focused = false
	_layer.visible = false
	hover = ""
	_outline.clear()
	_next_outline.clear()
	_let_door_go()
	_door_auto = -1.0
	_drop_piece()
	if match_state != MatchState.NONE:
		_put_out(match_state == MatchState.BURNING)


## A piece of wood is in the hand at the stove.
func feeding() -> bool:
	return _piece != null


func _drop_piece() -> void:
	if _piece != null:
		_piece.queue_free()
	_piece = null
	_lay_left = -1.0


func is_focused() -> bool:
	return _focused


## Tests point the pointer through this camera instead of the viewport's.
func set_camera_override(camera: Camera3D) -> void:
	_camera_override = camera


func mouse_motion(relative: Vector2) -> void:
	move_pointer_to(pointer + relative * POINTER_SPEED)


func move_pointer_to(at: Vector2) -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	if _door_held:
		# The pull is measured before the pointer stops at the view's edge: the hand can go on.
		var pull: float = _door_way * (at.x - pointer.x) + DOOR_PULL_DOWN * (at.y - pointer.y)
		_door_want = clampf(_door_want + pull / (DOOR_PULL_SHARE * size.x), 0.0, 1.0)
	pointer = at.clamp(Vector2.ZERO, size - Vector2.ONE)
	if match_state == MatchState.STRIKING:
		_stroke_to(_strip_under_pointer())
	_update_hover()


func mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		press()
	else:
		release()


## A key at the stove (not Esc, which leaves). Returns whether it was used.
func key(_event: InputEventKey) -> bool:
	return false


## The bottom line at the stove.
func prompt() -> String:
	var parts: PackedStringArray = PackedStringArray()
	var action: String = hint()
	if not action.is_empty():
		parts.append(action)
	parts.append(T.LEAVE)
	return "    ".join(parts)


## What to do now, "" when nothing.
func hint() -> String:
	if _notice_left > 0.0:
		return _notice
	var fire: StoveFire = _state.stove
	if _piece != null or _door_auto >= 0.0:
		return ""
	match match_state:
		MatchState.STRIKING:
			return T.STOVE_STROKE
		MatchState.BURNING:
			if not fire.can_light():
				return T.STOVE_DOOR_SHUT
			return T.STOVE_HOLD_MATCH if fire.paper_catch > 0.0 and at_paper() else T.STOVE_MATCH_TO_PAPER
	if fire.can_light():
		if not door_within_reach():
			return T.STOVE_DOOR_OPEN
		return T.STOVE_STRIKE if box_ready() else ""
	if fire.door_open:
		return T.STOVE_DOOR_SHUT
	return T.STOVE_DOOR_OPEN if hover == "door" or _door_held else ""


## The thing the next step (`hint`) is about: "door", "box", "paper" or "".
func next_thing() -> String:
	var fire: StoveFire = _state.stove
	if _piece != null or _door_auto >= 0.0 or _door_held or match_state == MatchState.STRIKING:
		return ""
	if match_state == MatchState.BURNING:
		return "paper" if fire.can_light() else "door"
	if fire.can_light():
		if not door_within_reach():
			return "door"
		return "box" if box_ready() else ""
	return "door" if fire.door_open else ""


## The outlines: a strong one on the thing under the pointer, a faint one on the thing the next step is about.
func _show_outlines() -> void:
	var now: Array[Node3D] = _nodes_of("" if _door_held else hover)
	var next: Array[Node3D] = []
	for node: Node3D in _nodes_of(next_thing()):
		if not now.has(node):
			next.append(node)
	_outline.show_on(now)
	_next_outline.show_on(next)


func _nodes_of(thing: String) -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	if OUTLINED.has(thing):
		var mesh: MeshInstance3D = _devices.part(OUTLINED[thing])
		if mesh != null and mesh.visible:
			nodes.append(mesh)
	return nodes


## The door is open far enough for a hand to get into the firebox.
func door_within_reach() -> bool:
	return _view.door_amount() >= DOOR_REACH


## The matchbox is in the hand.
func box_ready() -> bool:
	return _box_mix >= 0.999


func press() -> void:
	# With a piece of wood the hands are full, and a door that moves by itself is not taken.
	if match_state == MatchState.STRIKING or _piece != null or _door_auto >= 0.0 or _door_held:
		return
	var under: String = _pick()
	if match_state == MatchState.BURNING:
		# The hand with the match can only take the door: the match is shaken out first.
		if under != "door":
			return
		_put_out(true)
	if under == "box" and box_ready():
		match_state = MatchState.STRIKING
		_strip_at = _strip_under_pointer()
		_stroke_from = _strip_at
		_stroke_since = _clock
		_stroke_dir = 0.0
	elif under == "door":
		_door_held = true
		_door_want = _view.door_amount()
		_door_way = _door_screen_way()
		_door_speed = 0.0
		_door_coast = 0.0


func release() -> void:
	if match_state == MatchState.STRIKING:
		match_state = MatchState.NONE
	_let_door_go()


# --------------------------------------------------------------------------------------------
# The door
# --------------------------------------------------------------------------------------------

## The door is in the hand.
func door_held() -> bool:
	return _door_held


## The pull across the screen (pixels) that swings the door from shut to wide open: sideways, towards the door's
## hinges.
func door_pull() -> Vector2:
	return Vector2(_door_screen_way() * DOOR_PULL_SHARE * get_viewport().get_visible_rect().size.x, 0.0)


## The same swing as a pull straight down (pixels).
func door_pull_down() -> Vector2:
	return Vector2(0.0, DOOR_PULL_SHARE * get_viewport().get_visible_rect().size.x / DOOR_PULL_DOWN)


## The hand lets the door go: a moving door swings on by itself, a still one comes to rest where it is.
func _let_door_go() -> void:
	if not _door_held:
		return
	_door_held = false
	_door_coast = clampf(_door_speed, -DOOR_COAST_MAX, DOOR_COAST_MAX)
	if absf(_door_coast) < DOOR_REST:
		_rest_door()


## The door has no hand and no speed left: nearly shut it falls shut, nearly open it swings wide, elsewhere it
## stays ajar.
func _rest_door() -> void:
	_door_coast = 0.0
	var amount: float = _view.door_amount()
	if amount < DOOR_FALLS_SHUT:
		_state.request_stove_door(_who, false)
		_view.release_door(0.0)
	elif amount > DOOR_FALLS_OPEN:
		_view.release_door(1.0)


## The held door follows the hand; past the latch it counts as open.
func _pull_door(delta: float) -> void:
	var before: float = _view.door_amount()
	var amount: float = lerpf(before, _door_want, 1.0 - exp(-delta * DOOR_FOLLOW))
	if absf(amount - _door_want) < 0.002:
		amount = _door_want
	if delta > 0.0:
		_door_speed = lerpf(_door_speed, (amount - before) / delta, 1.0 - exp(-delta * 18.0))
	_put_door(amount)


## The let-go door swings on with the speed it had, slowing down; at its stops and when it is slow it rests.
func _coast_door(delta: float) -> void:
	var amount: float = _view.door_amount() + _door_coast * delta
	_door_coast *= exp(-delta * DOOR_FRICTION)
	_put_door(clampf(amount, 0.0, 1.0))
	if amount <= 0.0 or amount >= 1.0 or absf(_door_coast) < DOOR_REST:
		_rest_door()


## The door moves by itself for a piece of wood: open before the piece, shut after it.
func _swing_door(delta: float) -> void:
	var amount: float = move_toward(_view.door_amount(), _door_auto, delta / FEED_DOOR_SEC)
	_door_coast = 0.0
	_put_door(amount)
	if is_equal_approx(amount, _door_auto):
		_door_auto = -1.0


func _put_door(amount: float) -> void:
	var open: bool = amount > DOOR_LATCH
	if open != _state.stove.door_open:
		_state.request_stove_door(_who, open)
	_view.hold_door(amount, open)


## The door's sounds follow its swing, whoever moves it: the latch as it leaves the frame, the hinge's creak as
## loud and as high as the door is fast, the clank as it meets the frame.
func _sound_door(delta: float) -> void:
	var amount: float = _view.door_amount()
	if _door_was <= DOOR_LATCH and amount > DOOR_LATCH:
		_play(&"door_open")
	elif _door_was > 0.004 and amount <= 0.004:
		_play(&"door_shut")
	_hinge_speed = lerpf(_hinge_speed, absf(amount - _door_was) / delta, 1.0 - exp(-delta * 16.0))
	_door_was = amount
	if _hinge_speed <= HINGE_QUIET:
		if _hinge.playing:
			_hinge.stop()
		return
	var pace: float = clampf((_hinge_speed - HINGE_QUIET) / (HINGE_FAST - HINGE_QUIET), 0.0, 1.0)
	_hinge.volume_db = lerpf(HINGE_DB.x, HINGE_DB.y, sqrt(pace))
	_hinge.pitch_scale = lerpf(HINGE_PITCH.x, HINGE_PITCH.y, pace)
	if not _hinge.playing:
		sounds_played[&"hinge"] = int(sounds_played.get(&"hinge", 0)) + 1
		_hinge.play(randf() * _hinge.stream.get_length())


## The door's free edge (the side face of its box that swings furthest), in the door's own frame.
func _find_door_grip() -> void:
	var door: MeshInstance3D = _devices.part(StoveView.DOOR)
	var box: AABB = door.mesh.get_aabb()
	var shut: Transform3D = _devices.pose(StoveView.DOOR, "closed")
	var open: Transform3D = _devices.pose(StoveView.DOOR, "open")
	var furthest: float = -1.0
	for axis: int in range(3):
		for side: float in [-0.5, 0.5]:
			var point: Vector3 = box.get_center()
			point[axis] += box.size[axis] * side
			var travel: float = (open * point).distance_to(shut * point)
			if travel > furthest:
				furthest = travel
				_door_grip = point
	_door_hinge = box.get_center() * 2.0 - _door_grip
	_door_way = -1.0


## Which way across the screen a pull opens the door: towards its hinges (-1 = to the left, 1 = to the right), the
## way a hand swings a door round. Not the way the free edge moves on screen: swinging towards the eye, it first
## drifts away from the hinges in the picture (perspective), which had the pull the wrong way round.
func _door_screen_way() -> float:
	var camera: Camera3D = _camera()
	if camera == null:
		return _door_way
	var shut: Transform3D = _devices.pose(StoveView.DOOR, "closed")
	var step: float = camera.unproject_position(shut * _door_hinge).x - camera.unproject_position(shut * _door_grip).x
	return -1.0 if step < 0.0 else 1.0


# --------------------------------------------------------------------------------------------
# The match
# --------------------------------------------------------------------------------------------

## The match's head moved along the strip to `at` (box x).
func _stroke_to(at: float) -> void:
	var step: float = at - _strip_at
	if absf(step) < 0.00005:
		return
	if signf(step) != _stroke_dir or _clock - _stroke_since > STROKE_FORGET_SEC:
		_stroke_dir = signf(step)
		_stroke_from = _strip_at
		_stroke_since = _clock
	_strip_at = at
	if absf(_strip_at - _stroke_from) < STROKE_LENGTH:
		return
	if _clock - _stroke_since <= STRIKE_SEC:
		_ignite()
	else:
		_scratch()
		_stroke_from = _strip_at
		_stroke_since = _clock


func _scratch() -> void:
	tries += 1
	_play(&"scratch")
	_burst(_scratch_sparks, _box_pose() * Vector3(_strip_at, 0.0, STRIP_Z))
	if tries >= TRIES_PER_MATCH:
		tries = 0
		matches_broken += 1
		match_state = MatchState.NONE
		_say(T.STOVE_MATCH_BROKE)


func _ignite() -> void:
	tries = 0
	matches_lit += 1
	match_state = MatchState.BURNING
	_match_left = MATCH_BURN_SEC
	_flare = 1.0
	_head = _box_pose() * Vector3(_strip_at, 0.0, STRIP_Z)
	_play(&"strike")
	_burst(_strike_sparks, _head)


## The match is gone from the hand (`burning`: it was alight, so it goes out with its little sound).
func _put_out(burning: bool) -> void:
	match_state = MatchState.NONE
	_match_left = 0.0
	if burning:
		_play(&"match_out")


func _say(text: String) -> void:
	_notice = text
	_notice_left = NOTICE_SEC


func _process(delta: float) -> void:
	if _state == null:
		return
	_clock += delta
	_notice_left = maxf(_notice_left - delta, 0.0)
	_flare = maxf(_flare - delta * 3.0, 0.0)
	var fire: StoveFire = _state.stove
	if _door_held:
		_pull_door(delta)
	elif _door_auto >= 0.0:
		_swing_door(delta)
	elif _door_coast != 0.0:
		_coast_door(delta)
	if delta > 0.0:
		_sound_door(delta)
	# The matchbox: in the hand while the laid fire waits behind the open door.
	var wanted: bool = _focused and fire.door_open and door_within_reach() and fire.can_light() and _piece == null
	var before: float = _box_mix
	_box_mix = move_toward(_box_mix, 1.0 if wanted else 0.0, delta / BOX_SEC)
	if _box_mix != before:
		if _box_mix >= 1.0:
			_play(&"rattle")
		_devices.set_part_transform(StoveView.MATCHBOX, _box_rest.interpolate_with(_box_in_hand(), smoothstep(0.0, 1.0, _box_mix)))
	if not wanted and match_state == MatchState.STRIKING:
		match_state = MatchState.NONE
	# A burning match stays in the hand after the box has gone back (the fire is lit), but not behind a shut door.
	if match_state == MatchState.BURNING and not fire.door_open:
		_put_out(true)
	if match_state == MatchState.BURNING:
		_burn(delta)
	_show_match()
	if _piece != null:
		_carry_piece(delta)
	if _lit_here and _focused and not fire.door_open and not _door_held and _view.door_amount() <= 0.01:
		_done_left -= delta
		if _done_left <= 0.0:
			_lit_here = false
			done.emit()
	if _focused:
		_update_hover()
		_pointer_view.at = _door_grip_on_screen() if _door_held else pointer
		_pointer_view.holding = match_state != MatchState.NONE or _door_held
		_pointer_view.active = not hover.is_empty() or match_state != MatchState.NONE or _door_held
		_pointer_view.queue_redraw()
		_show_outlines()


## The burning match follows the pointer and burns down; held at the paper, the paper catches from it little by
## little; after its time the match goes out.
func _burn(delta: float) -> void:
	_match_left -= delta
	if _match_left <= 0.0:
		_put_out(true)
		if _state.stove.can_light():
			_say(T.STOVE_MATCH_OUT)
		return
	var goal: Variant = _match_goal()
	if goal != null:
		_head = _head.lerp(goal as Vector3, 1.0 - exp(-delta * FOLLOW_RATE))
	if at_paper() and _state.stove.can_light():
		# The paper chars and its first flame stands where the match is held: on the paper behind the flame, as
		# the eye sees it.
		var local: Vector3 = _frame.affine_inverse() * _head
		var eye_ray: Vector3 = (local - EYE) * ((EYE.z - PAPER_FRONT) / (EYE.z - local.z))
		_view.paper_spot = Vector3(clampf(EYE.x + eye_ray.x, -PAPER_HALF_REACH, PAPER_HALF_REACH),
				clampf(EYE.y + eye_ray.y, PAPER_LOW, PAPER_HIGH), PAPER_FRONT)
		_match_held = true
		if _state.request_hold_match(_who, delta):
			_paper_lit()


## The paper caught from the match in this hand.
func _paper_lit() -> void:
	_lit_here = true
	_done_left = DONE_SEC
	_play(&"paper_catch")


## A joined player's match: the host lights the paper and says so.
func _on_stove_event(id: StringName) -> void:
	if id == &"lit" and _state.mirror and _focused and _match_held:
		_match_held = false
		_paper_lit()


## The share of the match the flame has eaten, from the head: 0 = fresh.
func match_burnt() -> float:
	if match_state != MatchState.BURNING:
		return 0.0
	var age: float = MATCH_BURN_SEC - _match_left
	return MATCH_HEAD_SHARE * minf(age / 0.5, 1.0) + MATCH_BURNS * clampf(age / MATCH_BURN_SEC, 0.0, 1.0)


## The burning match's head is at the paper.
func at_paper() -> bool:
	if match_state != MatchState.BURNING:
		return false
	var local: Vector3 = _frame.affine_inverse() * _head
	return absf(local.z - REACH_Z) < 0.02 and absf(local.x) <= PAPER_HALF_WIDTH and local.y <= PAPER_TOP


## Where the pointer asks the burning match's head to be: inside the door's opening on the plane just behind it,
## elsewhere a little in front of the eyes. Null without a camera.
func _match_goal() -> Variant:
	var camera: Camera3D = _camera()
	if camera == null:
		return null
	var inside: Variant = _point_in_opening()
	if inside != null:
		return _frame * (inside as Vector3)
	return camera.project_ray_origin(pointer) + camera.project_ray_normal(pointer) * CARRY_DISTANCE


## The point (firebox frame) where the pointer's ray meets the plane just behind the open door, when that is
## inside the door's opening; null otherwise, or while the door is not open.
func _point_in_opening() -> Variant:
	var camera: Camera3D = _camera()
	if camera == null or not door_within_reach():
		return null
	var inverse: Transform3D = _frame.affine_inverse()
	var local_origin: Vector3 = inverse * camera.project_ray_origin(pointer)
	var local_direction: Vector3 = inverse.basis * camera.project_ray_normal(pointer)
	if local_direction.z >= -0.0001:
		return null
	var point: Vector3 = local_origin + local_direction * ((REACH_Z - local_origin.z) / local_direction.z)
	if absf(point.x) < float(_opening[0]) - 0.02 and point.y > float(_opening[1]) + 0.02 and point.y < float(_opening[2]) - 0.02:
		return point
	return null


# --------------------------------------------------------------------------------------------
# The piece of wood
# --------------------------------------------------------------------------------------------

## The piece follows the pointer, end first into the open door; a piece on its way into the fire flies there.
func _carry_piece(delta: float) -> void:
	if _lay_left >= 0.0:
		_lay_left -= delta
		_piece.global_transform = _lay_from.interpolate_with(_lay_to, smoothstep(0.0, 1.0, 1.0 - maxf(_lay_left, 0.0) / LAY_SEC))
		if _lay_left <= 0.0:
			_piece_landed()
		return
	if _door_auto < 0.0 and door_within_reach():
		_lay_piece()
		return
	var camera: Camera3D = _camera()
	if camera == null:
		return
	var centre: Vector3 = camera.project_ray_origin(pointer) + camera.project_ray_normal(pointer) * PIECE_CARRY + Vector3.DOWN * 0.05
	var along: Vector3 = _frame.basis * PIECE_CARRIED_ALONG
	var inside: Variant = _point_in_opening()
	if inside != null:
		centre = _frame * ((inside as Vector3) + Vector3(0.0, 0.03, 0.13))
		along = _frame.basis * PIECE_POKED_ALONG
	var weight: float = 1.0 - exp(-delta * FOLLOW_RATE)
	_piece_centre = _piece_centre.lerp(centre, weight)
	_piece_along = _piece_along.lerp(along, weight)
	_piece.global_transform = _piece_pose(_piece_centre, _piece_along)


## The piece's frame with its middle at `centre` and its long side along `along` (room coordinates).
func _piece_pose(centre: Vector3, along: Vector3) -> Transform3D:
	var x: Vector3 = along.normalized()
	var z: Vector3 = x.cross(Vector3.UP)
	z = Vector3.RIGHT if z.length() < 0.01 else z.normalized()
	var y: Vector3 = z.cross(x)
	var turn: Basis = Basis(x, y, z)
	if _piece_axis == 1:
		turn = Basis(z, x, y)
	elif _piece_axis == 2:
		turn = Basis(y, z, x)
	return Transform3D(turn, centre - turn * _piece_box.get_center())


## The door is open: the piece goes in, to the place the fire has free for it. When the stove was filled meanwhile
## (another player), the piece stays in the hands and the visit ends.
func _lay_piece() -> void:
	var fire: StoveFire = _state.stove
	if not _state.can_add_log(_who):
		_drop_piece()
		done.emit()
		return
	var slot: int = fire.free_slot()
	var place: MeshInstance3D = _view.piece_node(slot)
	# Pieces D and E have no place of their own in the room: the view says where on the pile they come to lie.
	var place_at: Transform3D = place.global_transform if slot < StoveView.PIECES.size() \
			else _view.extra_place(fire, slot - StoveView.PIECES.size())
	var box: AABB = place.mesh.get_aabb()
	var long_side: Vector3 = Vector3.ZERO
	long_side[box.size.max_axis_index()] = 1.0
	_lay_from = _piece.global_transform
	_lay_to = _piece_pose(place_at * box.get_center(), place_at.basis * long_side)
	_lay_left = LAY_SEC


## The piece reached its place: it is the fire's now. On a live fire sparks fly, and the door is to be shut.
func _piece_landed() -> void:
	var fire: StoveFire = _state.stove
	var at: Vector3 = _piece.global_transform * _piece_box.get_center()
	var live: bool = fire.is_lit() or fire.ember_level() > 0.05
	_drop_piece()
	if not _state.request_add_log(_who):
		return
	pieces_laid += 1
	if live:
		_burst(_catch_sparks, at)
	if not fire.can_light():
		# Nothing is left to do here by hand (a laid fire waits for the matches instead): the door shuts by itself
		# and the visit ends.
		_door_auto = 0.0
		_lit_here = true
		_done_left = DONE_SEC


## Places the match, its flame and its light.
func _show_match() -> void:
	var stick: MeshInstance3D = _devices.part(StoveView.MATCH)
	stick.visible = match_state != MatchState.NONE
	var burning: bool = match_state == MatchState.BURNING
	_flame.visible = burning
	_light.visible = burning
	_view.match_glow = 0.0
	if match_state == MatchState.NONE:
		return
	var head: Vector3 = _head
	var back: Vector3 = _frame.basis * Vector3(0.35, -0.75, 0.55)      # from the head towards the fingers
	if match_state == MatchState.STRIKING:
		var box: Transform3D = _box_pose()
		head = box * Vector3(_strip_at, 0.0, STRIP_Z)
		back = box.basis * Vector3(0.2, 0.45, 0.87)
	back = back.normalized()
	var side: Vector3 = back.cross(Vector3.UP).normalized()
	# The flame stays where the hand holds it (`head`) and eats the stick towards the fingers: the unburnt stick
	# gets shorter, the charred end curls on beyond the flame.
	var burnt: float = match_burnt()
	var left: float = minf(MATCH_LENGTH, StoveMatches.MATCH_TIP * (1.0 - burnt))
	_devices.set_part_transform(StoveView.MATCH, Transform3D(Basis(-back, side, (-back).cross(side)), head + back * left))
	if _match_mat != null:
		_match_mat.set_shader_parameter(&"burnt", burnt)
		_match_mat.set_shader_parameter(&"glow", 1.0 if burning else 0.0)
	if not burning:
		return
	# The flame stands up from the head; it flashes at the strike and shrinks as the match burns down.
	var flicker: float = 0.86 + 0.14 * sin(_clock * 31.0) * sin(_clock * 17.3 + 1.1)
	var size: float = flicker * (1.0 + 0.7 * _flare) * clampf(_match_left / 1.2, 0.25, 1.0)
	_flame.global_position = head + Vector3.UP * 0.003
	_flame_outer.scale = Vector3(0.007, 0.022, 0.007) * size
	_flame_outer.position = Vector3(0.0, 0.010 * size, 0.0)
	_flame_core.scale = Vector3(0.0035, 0.011, 0.0035) * size
	_flame_core.position = Vector3(0.0, 0.006 * size, 0.0)
	_light.light_energy = 0.30 * size
	# The firebox's own parts draw their own light: the nearer the match, the more of it they get.
	var local: Vector3 = _frame.affine_inverse() * head
	_view.match_glow = 0.75 * size * clampf(1.0 - (local - PAPER_POINT).length() / 0.6, 0.0, 1.0)


# --------------------------------------------------------------------------------------------
# Pointing
# --------------------------------------------------------------------------------------------

func _camera() -> Camera3D:
	return _camera_override if _camera_override != null else get_viewport().get_camera_3d()


func _update_hover() -> void:
	if _door_held:
		hover = "door"
	else:
		hover = _pick() if _focused and match_state == MatchState.NONE else ""


## Where on screen the held door's free edge is (the pointer is drawn there: the hand is on the door).
func _door_grip_on_screen() -> Vector2:
	var camera: Camera3D = _camera()
	var at: Vector3 = _devices.part_transform(StoveView.DOOR) * _door_grip
	if camera == null or camera.is_position_behind(at):
		return pointer
	var size: Vector2 = get_viewport().get_visible_rect().size
	return camera.unproject_position(at).clamp(Vector2(12.0, 12.0), size - Vector2(12.0, 12.0))


func _pick() -> String:
	var camera: Camera3D = _camera()
	if camera == null:
		return ""
	var origin: Vector3 = camera.project_ray_origin(pointer)
	var direction: Vector3 = camera.project_ray_normal(pointer)
	if box_ready() and _devices.ray_hit(StoveView.MATCHBOX, origin, direction, 0.008) >= 0.0:
		return "box"
	if _devices.ray_hit(StoveView.DOOR, origin, direction, 0.004) >= 0.0:
		return "door"
	return ""


## The matchbox where it is now (room coordinates), and in the hand.
func _box_pose() -> Transform3D:
	return _devices.part_transform(StoveView.MATCHBOX)


func _box_in_hand() -> Transform3D:
	var view: Transform3D = focus_view()
	return Transform3D(view.basis * Basis(Vector3.RIGHT, deg_to_rad(BOX_TILT_DEG)) * Basis(Vector3.UP, deg_to_rad(BOX_TURN_DEG)),
			view * BOX_IN_VIEW)


## Where along the strip (box x) the pointer is.
func _strip_under_pointer() -> float:
	var from: Vector2 = strip_point(-STRIP_HALF)
	var to: Vector2 = strip_point(STRIP_HALF)
	var along: Vector2 = to - from
	if along.length_squared() < 1.0:
		return 0.0
	return lerpf(-STRIP_HALF, STRIP_HALF, clampf((pointer - from).dot(along) / along.length_squared(), 0.0, 1.0))


## Where on screen the point of the strip at `at` (box x) is.
func strip_point(at: float) -> Vector2:
	return _camera().unproject_position(_box_pose() * Vector3(at, 0.0, STRIP_Z))


## Where on screen a thing is (tests aim the pointer with this): "door", "box" (the strip's left end), "box_end"
## (its right end), "paper", "aside" (a point of the opening away from the paper).
func screen_point_of(target: String) -> Vector2:
	match target:
		"door":
			var door: MeshInstance3D = _devices.part(StoveView.DOOR)
			return _camera().unproject_position(door.global_transform * door.mesh.get_aabb().get_center())
		"box":
			return strip_point(-STRIP_HALF * 0.8)
		"box_end":
			return strip_point(STRIP_HALF * 0.8)
		"paper":
			return _camera().unproject_position(_frame * Vector3(0.0, 0.05, REACH_Z))
		"inside":
			return _camera().unproject_position(_frame * Vector3(0.0, 0.14, REACH_Z))
		"aside":
			return _camera().unproject_position(_frame * Vector3(0.14, 0.26, REACH_Z))
	return Vector2.ZERO


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

func _build_flame() -> void:
	_flame = Node3D.new()
	_flame.name = "MatchFlame"
	_flame.visible = false
	add_child(_flame)
	_flame_outer = _flame_drop(FLAME_COLOR)
	_flame_core = _flame_drop(FLAME_CORE)
	_light = OmniLight3D.new()
	_light.name = "MatchLight"
	_light.light_color = LIGHT_COLOR
	_light.omni_range = 1.1
	_light.omni_attenuation = 0.3            # flat: the box a finger away must not burn out white
	_light.shadow_enabled = false
	_light.light_cull_mask = ClubhouseRoom.LAYER_DYNAMIC
	_light.position = Vector3(0.0, 0.02, 0.0)
	_light.visible = false
	_flame.add_child(_light)


func _flame_drop(color: Color) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 5
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.add_child(node)
	return node


## A one-shot burst of bright specks flying off along the node's own +z.
func _make_burst(burst_name: String, amount: int, lifetime: float, speed: Vector2, size: float, spread: float) -> CPUParticles3D:
	var speck: QuadMesh = QuadMesh.new()
	speck.size = Vector2(size, size)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.66, 0.24)
	speck.material = mat
	var burst: CPUParticles3D = CPUParticles3D.new()
	burst.name = burst_name
	burst.mesh = speck
	burst.amount = amount
	burst.lifetime = lifetime
	burst.one_shot = true
	burst.explosiveness = 0.92
	burst.randomness = 0.7
	burst.local_coords = false
	burst.direction = Vector3(0.0, 0.0, 1.0)
	burst.spread = spread
	burst.initial_velocity_min = speed.x
	burst.initial_velocity_max = speed.y
	burst.gravity = Vector3(0.0, -0.9, 0.0)
	burst.scale_amount_min = 0.5
	burst.scale_amount_max = 1.5
	burst.emitting = false
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(burst)
	return burst


## Fires a burst at `at` (room coordinates). The strike's bursts fly off the box's striking side.
func _burst(burst: CPUParticles3D, at: Vector3) -> void:
	if burst == _catch_sparks:
		burst.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at)      # its +z points up
	else:
		burst.global_transform = Transform3D(_box_pose().basis.orthonormalized(), at)
	burst.restart()
	burst.emitting = true


func _play(sound: StringName) -> void:
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1
	var streams: Array = SOUNDS[sound]
	_speaker.stream = streams[randi() % streams.size()]
	_speaker.play()
