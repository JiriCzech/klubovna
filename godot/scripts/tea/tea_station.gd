class_name TeaStation
extends Node3D
## The hand game at the kitchen worktop: the sink, the kettle's place, the mugs and the tea cabinet in one view. The
## pointer takes a thing with a click and puts it down with another, the right button puts it back where it belongs; the
## kettle held over a mug pours while the button is held.
##
## Things go to fixed places only (`_places` for the mugs, the kettle's two), so nothing ends up inside the teapot, falls
## into the sink or stands on another thing. The place where the thing in the hand goes has an outline; what the next
## step is about has a faint one.
##
## People on foot see the same things with the crosshair (`foot_options`). The rules are `TeaState`'s and go through
## `ClubhouseState.request_*`; the looks and most sounds are `TeaView`'s. The game calls this node like the
## gramophone's and the stove's.

const FOCUS_FOV: float = 56.0
## The view in the worktop's frame (x along it, y up from it, +z into the room).
const EYE: Vector3 = Vector3(-0.02, 0.66, 1.18)
const LOOK_AT: Vector3 = Vector3(-0.02, 0.33, 0.20)
const FOLLOW_RATE: float = 15.0
const SETTLE_SEC: float = 0.35                              # a thing let go glides to its place this long
const HAND_Z: float = 0.46                                  # a thing in the hand is carried on this upright plane
const SNAP: float = 0.15                                    # the pointer this near to a place draws the thing over it
## What the hand holds, for `find`.
const NOTHING: StringName = &""
const KETTLE: StringName = &"kettle"
const MUG: StringName = &"mug"
const BAG: StringName = &"bag"
const OTHER: StringName = &"other"
## The tap and its two handles, and the inside of the cabinet behind the door.
const TAP_BOXES: Array[AABB] = [AABB(Vector3(0.25, 0.06, 0.02), Vector3(0.18, 0.29, 0.28)), AABB(Vector3(0.235, 0.0, 0.03), Vector3(0.21, 0.06, 0.10))]
const TAP_PATH: Array[Vector3] = [Vector3(0.34, 0.0, 0.082), Vector3(0.34, 0.19, 0.082), Vector3(0.34, 0.218, 0.094), Vector3(0.34, 0.23, 0.122),
		Vector3(0.34, 0.23, 0.212), Vector3(0.34, 0.218, 0.240), Vector3(0.34, 0.185, 0.252)]
const CABINET_INSIDE: AABB = AABB(Vector3(-0.73, 0.52, 0.0), Vector3(0.37, 0.56, 0.25))
const REACH_BOX: AABB = AABB(Vector3(-0.80, -0.20, -0.02), Vector3(1.60, 1.20, 0.66))
const SHELF: float = 0.25                                   # higher than this above the worktop is the cabinet's shelf
## Places for mugs on the worktop besides those they stand on at the start: free of the teapot, the kettle and the box.
const MORE_PLACES: Array[Vector3] = [Vector3(-0.085, 0.001, 0.465), Vector3(0.03, 0.001, 0.465), Vector3(-0.285, 0.001, 0.465)]
const MUG_ROOM: float = 0.088                               # nothing else stands this near a mug's middle
const KETTLE_ROOM: float = 0.132
const MUG_TURN: float = 0.35                                # the handle to the right of whoever stands here
const KETTLE_BEFORE_SINK: Vector3 = Vector3(0.34, 0.05, 0.44)
## The spout over a mug: how high above its rim, how far the kettle leans to pour, and how fast.
const SPOUT_ABOVE: float = 0.055
const POUR_LEAN: float = 0.62
const LEAN_SEC: float = 0.35
const POUR_STEP: float = 0.1
const STREAM_POINTS: int = 7
## A tea bag in the hand is nearer to the eyes than the mugs, and has its label at the string's end.
const BAG_Z: float = 0.52
const BAG_SIZE: float = 1.35
const BAG_LENGTH: float = 0.088 * BAG_SIZE
const BAG_LABEL: Color = Color(0.93, 0.80, 0.30)
const NOTICE_SEC: float = 1.6
const HILITE: Color = Color(1.0, 0.86, 0.48, 0.9)
const NEXT_STEP: Color = Color(1.0, 0.95, 0.80, 0.34)
const POUR_LOOP: AudioStream = preload("res://assets/sounds/tea/pour_loop.wav")

## Where the pointer is (viewport pixels) and what is under it: "" | "tap" | "kettle" | "mug" | "door" | "box", and with
## a thing in the hand the place it goes to: "sink" | "counter" | "place"; `hover_mug`: which mug.
var pointer: Vector2 = Vector2.ZERO
var hover: String = ""
var hover_mug: String = ""

var _room: ClubhouseRoom = null
var _devices: RoomDevices = null
var _state: ClubhouseState = null
var _tea: TeaState = null
var _view: TeaView = null
var _frame: Transform3D = Transform3D.IDENTITY
var _to_frame: Transform3D = Transform3D.IDENTITY
var _sink_place: Transform3D = Transform3D.IDENTITY
var _counter_place: Transform3D = Transform3D.IDENTITY
var _places: Array[Transform3D] = []                       # where mugs can stand (the worktop's frame)
var _home: Dictionary[String, int] = {}                    # mug -> its place at the start
var _hover_place: int = -1
var _who: int = 0
var _focused: bool = false
var _camera_override: Camera3D = null
var _held: String = ""                                     # the prop in the hand
var _bag: Node3D = null                                    # a dry tea bag in the hand
var _hand: Transform3D = Transform3D.IDENTITY              # where the thing in the hand is (worktop's frame)
var _settling: Dictionary[String, float] = {}              # thing on its way from the hand to its place -> seconds left
var _button: bool = false
var _pour_into: String = ""
var _lean: float = 0.0
var _pour_time: float = 0.0
var _notice: String = ""
var _notice_left: float = 0.0
var _outline: ThingOutline = null
var _next_outline: ThingOutline = null
var _shapes: Dictionary[String, Node3D] = {}               # unseen shapes that only carry an outline: tap, sink, counter, place
var _stream: MeshInstance3D = null
var _stream_mesh: ImmediateMesh = null
var _pour_sound: AudioStreamPlayer3D = null
var _layer: CanvasLayer = null
var _pointer_view: RecordPlayer.PointerView = null


func setup(room: ClubhouseRoom, state: ClubhouseState, view: TeaView) -> void:
	_room = room
	_devices = room.devices
	_state = state
	_tea = state.tea
	_view = view
	var anchors: Dictionary = room.data["anchors"]
	_frame = ClubhouseRoom.transform_from(anchors["tea_counter"])
	_to_frame = _frame.affine_inverse()
	_sink_place = ClubhouseRoom.transform_from(anchors["kettle_sink"])
	_counter_place = ClubhouseRoom.transform_from(anchors["kettle_counter"])
	for mug: String in view.mug_ids():
		_home[mug] = _places.size()
		_places.append(_to_frame * view.look_of(mug).global_transform)
	for at: Vector3 in MORE_PLACES:
		_places.append(Transform3D(Basis(Vector3.UP, -MUG_TURN), at))
	_build_shapes()
	_outline = ThingOutline.new(HILITE, 2.0, RoomLook.EXPOSURE)
	_next_outline = ThingOutline.new(NEXT_STEP, 1.5, RoomLook.EXPOSURE, 1)
	_stream_mesh = ImmediateMesh.new()
	_stream = MeshInstance3D.new()
	_stream.name = "PouredWater"
	_stream.mesh = _stream_mesh
	_stream.material_override = TeaView.water_look()
	_stream.layers = ClubhouseRoom.LAYER_DYNAMIC
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_stream)
	_pour_sound = AudioStreamPlayer3D.new()
	_pour_sound.name = "Pouring"
	_pour_sound.stream = TeaView.looped(POUR_LOOP)
	_pour_sound.unit_size = 1.2
	add_child(_pour_sound)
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


# --------------------------------------------------------------------------------------------
# Station focus
# --------------------------------------------------------------------------------------------

func focus_view() -> Transform3D:
	var from: Vector3 = _frame * EYE
	return Transform3D(Basis.looking_at(_frame * LOOK_AT - from, Vector3.UP), from)


func focus_fov() -> float:
	return FOCUS_FOV


func enter(who: int) -> void:
	_who = who
	_focused = true
	_button = false
	_layer.visible = true
	_hand = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, HAND_Z + 0.2))
	pointer = get_viewport().get_visible_rect().size * 0.5
	_update_hover()


func leave() -> void:
	_focused = false
	_layer.visible = false
	hover = ""
	_button = false
	_stop_pouring()
	_return_bag()
	_let_look_go()
	_outline.clear()
	_next_outline.clear()


func is_focused() -> bool:
	return _focused


## Tests point the pointer through this camera instead of the viewport's.
func set_camera_override(camera: Camera3D) -> void:
	_camera_override = camera


func mouse_motion(relative: Vector2) -> void:
	move_pointer_to(pointer + relative)


func move_pointer_to(at: Vector2) -> void:
	pointer = at.clamp(Vector2.ZERO, get_viewport().get_visible_rect().size - Vector2.ONE)
	_update_hover()


func mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press()
		else:
			release()
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		put_back()


func key(_event: InputEventKey) -> bool:
	return false


## A kettle or a mug is in the hand: leaving takes it along.
func carries() -> bool:
	return not _held.is_empty()


## Two lines at most: what comes next (or why something does not go), and the keys.
func prompt() -> String:
	var said: Array = _said()
	var keys: PackedStringArray = said[1]
	keys.append("[E] Odnést %s" % ("konev" if _held == _view.kettle_id() else "hrnek") if carries() else "[E] Odejít")
	var above: String = _notice if _notice_left > 0.0 else String(said[0])
	return ("%s\n" % above if not above.is_empty() else "") + "    ".join(keys)


# --------------------------------------------------------------------------------------------
# What a click does
# --------------------------------------------------------------------------------------------

func press() -> void:
	_button = true
	match _hand_kind():
		KETTLE:
			_press_with_kettle()
		MUG:
			if _hover_place >= 0:
				_set_mug(_hover_place)
		BAG:
			_press_with_bag()
		_:
			_press_empty()


func release() -> void:
	_button = false


## The right button: what is in the hand goes back where it belongs; with empty hands the box goes into the cabinet.
func put_back() -> void:
	if _button and not _pour_into.is_empty():
		return
	match _hand_kind():
		KETTLE:
			_set_kettle(_counter_place, TeaState.SPOT_COUNTER)
		MUG:
			var place: int = _home[_held] if _is_free(_home[_held], _held) else _free_place_near(_places[_home[_held]].origin, _held)
			if place >= 0:
				_set_mug(place)
		BAG:
			_return_bag()
		_:
			if hover == "box" and _tea.box_out:
				if not _tea.door_open:
					_state.request_tea_door(_who, true)
				_state.request_tea_box(_who, false)


func _press_empty() -> void:
	match hover:
		"tap":
			_state.request_tea_tap(_who, not _tea.tap_on)
		"kettle":
			if _state.request_pick_up(_who, _view.kettle_id()):
				_view.play(&"kettle_take", _view.look_of(_view.kettle_id()).global_position)
		"door":
			_state.request_tea_door(_who, not _tea.door_open)
		"box":
			if not _tea.box_out:
				_state.request_tea_box(_who, true)
			elif not _tea.box_open:
				_state.request_tea_lid(_who, true)
			else:
				_take_bag()
		"mug":
			if not _tea.has_bag(hover_mug):
				_state.request_pick_up(_who, hover_mug)
			elif _tea.level(hover_mug) <= TeaState.EMPTY:
				_state.request_tea_bag(_who, hover_mug, false)
				_take_bag()
			else:
				_state.request_tea_bag(_who, hover_mug, false)


func _press_with_kettle() -> void:
	match hover:
		"mug":
			if _tea.can_pour(hover_mug):
				_pour_into = hover_mug
		"sink":
			_set_kettle(_sink_place, TeaState.SPOT_SINK)
		"counter":
			_set_kettle(_counter_place, TeaState.SPOT_COUNTER)


func _set_kettle(at: Transform3D, spot: StringName) -> void:
	_let_look_go()
	_state.request_set_down(_who, at, spot)
	_view.play(&"kettle_put", at.origin, -3.0)


func _set_mug(place: int) -> void:
	var at: Transform3D = _frame * _places[place]
	_let_look_go()
	_state.request_set_down(_who, at)
	_view.play(&"mug_put", at.origin, -4.0)


func _press_with_bag() -> void:
	match hover:
		"mug":
			if _on_shelf(hover_mug):
				return
			if _state.request_tea_bag(_who, hover_mug, true):
				_drop_bag()
			else:
				_say("V hrnku už pytlík je" if _tea.has_bag(hover_mug) else "Krabička s čajem je zavřená")
		"box":
			_return_bag()


func _take_bag() -> void:
	_drop_bag()
	_bag = Node3D.new()
	_bag.name = "BagInHand"
	_bag.scale = Vector3.ONE * BAG_SIZE
	_bag.add_child(_room.make_prop_visual("Room_Prop_TeaBag"))
	var label: MeshInstance3D = MeshInstance3D.new()
	var card: BoxMesh = BoxMesh.new()
	card.size = Vector3(0.020, 0.024, 0.0012)
	label.mesh = card
	var paper: StandardMaterial3D = StandardMaterial3D.new()
	paper.albedo_color = BAG_LABEL
	paper.roughness = 0.85
	label.material_override = paper
	label.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	label.position = Vector3(0.0, 0.010, 0.0)
	_bag.add_child(label)
	add_child(_bag)
	_hand = Transform3D(Basis.IDENTITY, _to_frame * _devices.part_center(TeaView.BOX) + Vector3.UP * 0.10)
	_view.play(&"bag_in", _devices.part_center(TeaView.BOX), -4.0)


## The bag goes back into the box.
func _return_bag() -> void:
	if _bag == null:
		return
	var bag: Node3D = _bag
	_bag = null
	_view.play(&"bag_in", _devices.part_center(TeaView.BOX), -6.0)
	var back: Tween = create_tween()
	back.tween_property(bag, ^"global_position", _devices.part_center(TeaView.BOX) + Vector3.UP * 0.07, 0.18).set_trans(Tween.TRANS_SINE)
	back.tween_property(bag, ^"scale", Vector3.ONE * 0.6, 0.08)
	back.tween_callback(bag.queue_free)


func _drop_bag() -> void:
	if _bag != null:
		_bag.queue_free()
	_bag = null


func has_bag_in_hand() -> bool:
	return _bag != null


# --------------------------------------------------------------------------------------------
# What to do
# --------------------------------------------------------------------------------------------

## [what comes next, or why the thing in the hand does not go here; the keys (`PackedStringArray`)].
func _said() -> Array:
	var keys: PackedStringArray = PackedStringArray()
	var above: String = ""
	match _hand_kind():
		KETTLE:
			if hover == "mug":
				above = _why_not_pour(hover_mug)
				if above.is_empty():
					keys.append("[LTM] Drž: nalít vodu")
				keys.append("[PTM] Postavit konev")
			else:
				keys.append("[LTM] Postavit pod kohoutek" if hover == "sink" else "[LTM] Postavit na linku")
		MUG:
			if _hover_place >= 0:
				keys.append("[LTM] Postavit hrnek" if _places[_hover_place].origin.y < SHELF else "[LTM] Postavit do police")
		BAG:
			if hover == "mug" and _on_shelf(hover_mug):
				above = "Nejdřív postav hrnek na linku"
			elif hover == "mug" and _tea.has_bag(hover_mug):
				above = "V hrnku už pytlík je"
			elif hover == "mug":
				keys.append("[LTM] Dát pytlík do hrnku")
			keys.append("[LTM] Vrátit pytlík" if hover == "box" else "[PTM] Vrátit pytlík")
		_:
			var click: String = _click_text(hover, hover_mug)
			if not click.is_empty():
				keys.append("[LTM] %s" % click)
			if hover == "box" and _tea.box_out:
				keys.append("[PTM] Uklidit čaj")
			if hover == "mug" and _steeps(hover_mug):
				above = _steeping(hover_mug)
	if above.is_empty():
		var step: Array = _next_step()
		if not _is_about(step[1]):
			above = step[0]
	return [above, keys]


## What a click of an empty hand does with this thing ("" for nothing).
func _click_text(what: String, mug: String) -> String:
	match what:
		"tap":
			return "Zastavit vodu" if _tea.tap_on else "Pustit vodu"
		"kettle":
			return "Vzít konev"
		"door":
			return "Zavřít skříňku" if _tea.door_open else "Otevřít skříňku"
		"box":
			if not _tea.box_out:
				return "Vyndat čaj"
			return "Vzít pytlík" if _tea.box_open else "Otevřít krabičku"
		"mug":
			if not _tea.has_bag(mug):
				return "Vzít hrnek"
			return "Vytáhnout pytlík" if _tea.level(mug) > TeaState.EMPTY else "Vyndat pytlík"
	return ""


func _why_not_pour(mug: String) -> String:
	if _tea.water <= TeaState.EMPTY:
		return "Konev je prázdná"
	if not _tea.is_hot():
		return "Voda není horká, odnes konev na kamna"
	return "" if _tea.level(mug) < 1.0 else "Hrnek je plný"


func _steeps(mug: String) -> bool:
	return _tea.has_bag(mug) and _tea.level(mug) > TeaState.EMPTY


func _steeping(mug: String) -> String:
	var strength: float = _tea.strength(mug)
	if strength < 1.0:
		return "Louhuje se: %d %%" % floori(strength * 100.0)
	return "Čaj je akorát" if strength < 1.35 else "Čaj hořkne"


## Whether the pointer is on one of these already: what the click does says it all then.
func _is_about(things: Array) -> bool:
	return things.has(hover_mug if hover == "mug" else hover)


## The next step: [text, the things it is about (a mug's id, or a name as in `hover`)].
func _next_step() -> Array:
	var here: Array[String] = []
	for mug: String in _view.mug_ids():
		if _is_here(mug) and not _on_shelf(mug):
			here.append(mug)
	var kettle_here: bool = _is_here(_view.kettle_id())
	var to_fill: Array = here.filter(func(mug: String) -> bool: return _tea.has_bag(mug) and _tea.level(mug) <= TeaState.EMPTY)
	match _hand_kind():
		BAG:
			var empty: Array = here.filter(func(mug: String) -> bool: return not _tea.has_bag(mug))
			return ["Dej pytlík do hrnku", empty] if not empty.is_empty() else ["Na lince není volný hrnek", []]
		KETTLE:
			if _tea.water < TeaState.WATER_MIN:
				return ["Postav konev pod kohoutek", ["sink"]]
			if not _tea.is_hot():
				return ["Odnes konev na kamna", []]
			return ["Zalij čaj v hrnku", to_fill] if not to_fill.is_empty() else ["Postav konev na linku", ["counter"]]
		MUG:
			return ["Čaj je hotový, odnes si ho" if _tea.can_sip(_held) else "", []]
	for mug: String in here:
		if _steeps(mug):
			return ["Vytáhni pytlík z hrnku", [mug]] if _tea.strength(mug) >= 1.0 else [_steeping(mug), []]
	var spot: StringName = _tea.kettle_spot
	if spot == TeaState.SPOT_SINK and _tea.tap_on:
		return ["Konev se plní…", []]
	if spot == TeaState.SPOT_SINK and _tea.water < TeaState.WATER_MIN:
		return ["Pusť vodu", ["tap"]]
	if kettle_here and _tea.water < TeaState.WATER_MIN:
		return ["Vezmi konev a napusť do ní vodu", ["kettle"]]
	if kettle_here and not _tea.is_hot():
		return ["Odnes konev na kamna", ["kettle"]]
	if to_fill.is_empty():
		for mug: String in here:
			if _tea.can_sip(mug):
				return ["Čaj je hotový, vezmi si hrnek", [mug]]
		if not _tea.box_out:
			return ["Vyndej čaj ze skříňky", ["box"]] if _tea.door_open else ["Čaj je ve skříňce", ["door"]]
		return ["Vezmi pytlík čaje", ["box"]] if _tea.box_open else ["Otevři krabičku s čajem", ["box"]]
	if kettle_here:
		return ["Zalij čaj horkou vodou", ["kettle"]]
	if spot != TeaState.SPOT_STOVE:
		return ["Přines konev", []]
	if _tea.is_hot():
		return ["Voda se vaří, přines konev z kamen", []]
	return ["Voda se hřeje na kamnech" if _state.stove_heat() > 0.05 else "V kamnech se netopí, voda se neohřeje", []]


func _say(text: String) -> void:
	_notice = text
	_notice_left = NOTICE_SEC


# --------------------------------------------------------------------------------------------
# On foot
# --------------------------------------------------------------------------------------------

## What somebody standing at the worktop can do with what they look at: verb -> {text, run}, as in the game's options
## (`primary`: the left button, `interact`: [E]). `held`: the prop in their hand.
func foot_options(who: int, held: String, origin: Vector3, way: Vector3) -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = {}
	var hand: StringName = _kind_of(held)
	var seen: Dictionary = find(origin, way, hand, held)
	var what: String = seen["what"]
	var mug: String = seen["mug"]
	match what:
		"door":
			out[&"interact"] = {"text": _click_text(what, ""), "run": func() -> void: _state.request_tea_door(who, not _tea.door_open)}
		"tap":
			out[&"primary"] = {"text": _click_text(what, ""), "run": func() -> void: _state.request_tea_tap(who, not _tea.tap_on)}
		"box":
			if not _tea.box_out:
				out[&"primary"] = {"text": _click_text(what, ""), "run": func() -> void: _state.request_tea_box(who, true)}
		"kettle":
			out[&"primary"] = {"text": _click_text(what, ""), "run": func() -> void: _state.request_pick_up(who, _view.kettle_id())}
		"mug":
			if _tea.has_bag(mug):
				out[&"primary"] = {"text": _click_text(what, mug), "run": func() -> void: _state.request_tea_bag(who, mug, false)}
				if _steeps(mug):
					out[&"info"] = {"text": _steeping(mug)}
			else:
				out[&"primary"] = {"text": _click_text(what, mug), "run": func() -> void: _state.request_pick_up(who, mug)}
		"sink":
			out[&"primary"] = {"text": "Postavit pod kohoutek", "run": func() -> void: _put_on_foot(who, _sink_place, TeaState.SPOT_SINK)}
		"counter":
			out[&"primary"] = {"text": "Postavit na linku", "run": func() -> void: _put_on_foot(who, _counter_place, TeaState.SPOT_COUNTER)}
		"place":
			var at: Transform3D = _frame * _places[int(seen["place"])]
			out[&"primary"] = {"text": "Postavit na linku" if _places[int(seen["place"])].origin.y < SHELF else "Postavit do police",
					"run": func() -> void: _put_on_foot(who, at, &"")}
	return out


func _put_on_foot(who: int, at: Transform3D, spot: StringName) -> void:
	_view.play(&"mug_put" if spot.is_empty() else &"kettle_put", at.origin, -4.0)
	_state.request_set_down(who, at, spot)


# --------------------------------------------------------------------------------------------
# Places
# --------------------------------------------------------------------------------------------

## Whether a mug other than `besides` can stand on the place.
func _is_free(place: int, besides: String) -> bool:
	var at: Vector3 = _places[place].origin
	for mug: String in _view.mug_ids():
		if mug != besides and _is_here(mug) and _apart(_local_of(mug), at) < MUG_ROOM:
			return false
	return not _is_here(_view.kettle_id()) or _apart(_local_of(_view.kettle_id()), at) >= KETTLE_ROOM


## How far apart two things stand; one on the shelf and one on the worktop are not in each other's way.
static func _apart(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length() if absf(a.y - b.y) < 0.2 else INF


func _free_place_near(at: Vector3, besides: String) -> int:
	return _best_place(besides, func(place: Vector3) -> float: return place.distance_to(at))


func _best_place(besides: String, how_far: Callable) -> int:
	var best: int = -1
	var least: float = INF
	for place: int in range(_places.size()):
		var away: float = how_far.call(_places[place].origin)
		if away < least and _is_free(place, besides):
			least = away
			best = place
	return best


## The place where a thing set down at `at` really stands (whoever simulates the things asks): somebody else may have
## put a mug there meanwhile.
func settled(prop_id: String, at: Transform3D) -> Transform3D:
	if not _home.has(prop_id):
		return at
	var wanted: int = _free_place_near(_to_frame * at.origin, prop_id)
	return _frame * _places[wanted] if wanted >= 0 else at


## Where the thing belongs: the kettle's place on the worktop, a mug's own place or a free one near it.
func home_of(prop_id: String) -> Transform3D:
	return settled(prop_id, _frame * _places[_home[prop_id]]) if _home.has(prop_id) else _counter_place


## Fell over, lies on the floor or in the sink: nobody would find it there.
func is_lost(body: PropBody) -> bool:
	if body.uprightness() < 0.9 or body.global_position.y < 0.25:
		return true
	var at: Vector3 = _to_frame * body.global_position
	return REACH_BOX.has_point(at) and at.y < -0.03 and not (body.prop_id == _view.kettle_id() and _tea.kettle_spot == TeaState.SPOT_SINK)


# --------------------------------------------------------------------------------------------
# Every frame
# --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _state == null:
		return
	_settle_looks(delta)
	if not _focused:
		return
	_notice_left = maxf(_notice_left - delta, 0.0)
	var held: String = _state.held_prop(_who)
	if held != _held:
		_let_look_go()
		if _view.look_of(held) != null:
			_held = held
			_settling.erase(held)
			_view.look_of(held).top_level = true
			_hand = _to_frame * _view.look_of(held).global_transform
	_update_hover()
	_tick_pouring(delta)
	_move_hand(delta)
	_draw_stream()
	_show_outlines()
	_pointer_view.at = pointer
	_pointer_view.active = not hover.is_empty()
	_pointer_view.holding = _hand_kind() != NOTHING
	_pointer_view.queue_redraw()


## The thing leaves the hand: its look glides to where its body is by then.
func _let_look_go() -> void:
	var look: Node3D = _view.look_of(_held)
	if look != null and is_instance_valid(look):
		_settling[_held] = SETTLE_SEC
	_held = ""
	_stop_pouring()


func _settle_looks(delta: float) -> void:
	for prop_id: String in _settling.keys():
		var look: Node3D = _view.look_of(prop_id)
		if look == null or not is_instance_valid(look):
			_settling.erase(prop_id)
			continue
		_settling[prop_id] -= delta
		if _settling[prop_id] <= 0.0:
			_settling.erase(prop_id)
			look.top_level = false
			look.transform = Transform3D.IDENTITY
		else:
			var body: Node3D = look.get_parent() as Node3D
			look.global_transform = look.global_transform.interpolate_with(body.global_transform, 1.0 - exp(-FOLLOW_RATE * 1.4 * delta))


func _move_hand(delta: float) -> void:
	if _hand_kind() == NOTHING:
		return
	var goal: Transform3D = _hand_goal()
	_hand = _hand.interpolate_with(goal, 1.0 - exp(-FOLLOW_RATE * delta))
	if not _held.is_empty():
		_view.look_of(_held).global_transform = _frame * _hand
	else:
		_bag.global_transform = _frame * _hand * Transform3D(Basis.from_scale(Vector3.ONE * BAG_SIZE), Vector3.ZERO)


## Where the thing in the hand belongs for the pointer (worktop's frame).
func _hand_goal() -> Transform3D:
	var over: Vector3 = _on_plane(HAND_Z if _bag == null else BAG_Z)
	over.x = clampf(over.x, -0.72, 0.72)
	over.y = clampf(over.y, 0.05, 0.95)
	match _hand_kind():
		BAG:
			if hover == "mug":
				return Transform3D(Basis.IDENTITY, _local_of(hover_mug) + Vector3.UP * (TeaView.MUG_RIM + 0.015 + BAG_LENGTH))
			return Transform3D(Basis.IDENTITY, over + Vector3.UP * 0.05)
		MUG:
			var turn: Basis = Basis(Vector3.UP, -MUG_TURN)
			if _hover_place >= 0 and _beside(_places[_hover_place].origin + Vector3.UP * 0.04) < SNAP * 0.6:
				return Transform3D(turn, _places[_hover_place].origin + Vector3(0.0, 0.03, 0.02))
			return Transform3D(turn, over - Vector3.UP * 0.04)
	# The kettle's spout points to the left, towards the mugs.
	var lean: Basis = Basis(Vector3.UP, PI) * Basis(Vector3.BACK, -_lean)
	var mug: String = _pour_into if not _pour_into.is_empty() else (hover_mug if hover == "mug" else "")
	if not mug.is_empty():
		var tip: Vector3 = _local_of(mug) + Vector3.UP * (TeaView.MUG_RIM + SPOUT_ABOVE)
		return Transform3D(lean, tip - lean * TeaView.SPOUT)
	var place: Vector3 = KETTLE_BEFORE_SINK if hover == "sink" else _to_frame * _counter_place.origin + Vector3(0.0, 0.05, 0.03)
	if _beside(place + Vector3.UP * 0.08) < SNAP:
		return Transform3D(lean, place)
	return Transform3D(lean, over - Vector3.UP * 0.09)


# --------------------------------------------------------------------------------------------
# Pouring
# --------------------------------------------------------------------------------------------

func _tick_pouring(delta: float) -> void:
	if not _pour_into.is_empty() and (not _button or not _can_pour_here() or _held != _view.kettle_id()):
		_flush_poured()
		if _lean <= 0.05:
			_pour_into = ""
	var wanted: float = POUR_LEAN if _button and not _pour_into.is_empty() and _can_pour_here() else 0.0
	_lean = move_toward(_lean, wanted, delta * POUR_LEAN / LEAN_SEC)
	if is_pouring():
		_pour_time += delta
		if _pour_time >= POUR_STEP:
			_flush_poured()
	elif _pour_into.is_empty():
		_lean = 0.0 if _held.is_empty() else _lean


## The mug being filled still stands here (somebody else may have taken it) and takes more.
func _can_pour_here() -> bool:
	return _tea.can_pour(_pour_into) and _is_here(_pour_into)


## Water runs out of the spout now.
func is_pouring() -> bool:
	return _button and not _pour_into.is_empty() and _lean > POUR_LEAN * 0.8 and _can_pour_here()


func _flush_poured() -> void:
	if _pour_time > 0.0 and not _pour_into.is_empty():
		_state.request_tea_pour(_who, _pour_into, _pour_time)
	_pour_time = 0.0


func _stop_pouring() -> void:
	_flush_poured()
	_pour_into = ""
	_lean = 0.0
	if _stream_mesh != null:
		_stream_mesh.clear_surfaces()
	if _pour_sound != null and _pour_sound.playing:
		_pour_sound.stop()


## The water from the spout down into the mug: a bent thin tube.
func _draw_stream() -> void:
	_stream_mesh.clear_surfaces()
	var on: bool = is_pouring()
	if on != _pour_sound.playing:
		if on:
			_pour_sound.play()
		else:
			_pour_sound.stop()
	if not on:
		return
	var level: float = _view.shown_level(_pour_into)
	_pour_sound.pitch_scale = lerpf(0.8, 1.35, level)
	var from: Vector3 = _frame * (_hand * TeaView.SPOUT)
	var to: Vector3 = _view.look_of(_pour_into).global_position + Vector3.UP * lerpf(TeaView.MUG_FLOOR, TeaView.MUG_FULL, level)
	_pour_sound.global_position = to
	var ahead: Vector3 = -_frame.basis.x * 0.012
	var points: Array[Vector3] = []
	var radii: Array[float] = []
	for index: int in range(STREAM_POINTS):
		var share: float = float(index) / float(STREAM_POINTS - 1)
		var at: Vector3 = from.lerp(to, share * share) + ahead * sin(PI * share)
		at.x = lerpf(at.x, to.x, share)
		at.z = lerpf(at.z, to.z, share)
		points.append(at)
		radii.append(lerpf(0.0048, 0.0032, share) * (1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.03 + index * 1.7)))
	_stream_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_tube(_stream_mesh, points, radii, _frame.basis.z, _frame.basis.x)
	_stream_mesh.surface_end()


## A tube with four sides along `points`, into the open surface of `mesh`.
static func _add_tube(mesh: ImmediateMesh, points: Array[Vector3], radii: Array[float], across: Vector3, along: Vector3) -> void:
	var last: Array[Vector3] = []
	for index: int in range(points.size()):
		var at: Vector3 = points[index]
		var radius: float = radii[index]
		var ring: Array[Vector3] = [at + across * radius, at + along * radius, at - across * radius, at - along * radius]
		if not last.is_empty():
			for side: int in range(4):
				var next: int = (side + 1) % 4
				for corner: Vector3 in [last[side], ring[side], ring[next], last[side], ring[next], last[next]]:
					mesh.surface_set_normal((ring[side] + ring[next] - at * 2.0).normalized())
					mesh.surface_add_vertex(corner)
		last = ring


# --------------------------------------------------------------------------------------------
# What the pointer is on
# --------------------------------------------------------------------------------------------

func _camera() -> Camera3D:
	return _camera_override if _camera_override != null else get_viewport().get_camera_3d()


func _kind_of(prop_id: String) -> StringName:
	if prop_id.is_empty():
		return NOTHING
	if prop_id == _view.kettle_id():
		return KETTLE
	return MUG if _home.has(prop_id) else OTHER


func _hand_kind() -> StringName:
	return BAG if _bag != null else _kind_of(_held)


func _update_hover() -> void:
	if not _pour_into.is_empty():
		hover = "mug"
		hover_mug = _pour_into
		return
	var camera: Camera3D = _camera()
	if camera == null:
		return
	var seen: Dictionary = find(camera.project_ray_origin(pointer), camera.project_ray_normal(pointer), _hand_kind(), _held)
	hover = seen["what"]
	hover_mug = seen["mug"]
	_hover_place = seen["place"]


## What a look along `way` means for a hand that holds `hand` (`held`: the prop in it): {what, mug, place}, see `hover`.
## With a kettle or a mug in the hand there is always a place for it.
func find(origin: Vector3, way: Vector3, hand: StringName, held: String = "") -> Dictionary:
	var out: Dictionary = {"what": "", "mug": "", "place": -1}
	var best: float = INF
	var tap: float = minf(_box_hit(TAP_BOXES[0], origin, way), _box_hit(TAP_BOXES[1], origin, way))
	if hand == NOTHING or hand == BAG or (hand == KETTLE and _focused):
		# Of mugs one behind the other, the one whose middle the look goes nearest to.
		var nearest: float = INF
		for mug: String in _view.mug_ids():
			if not _is_here(mug) or (hand == KETTLE and _on_shelf(mug)):
				continue
			var away: float = _ray_to(_view.look_of(mug), _bounds(_view.look_of(mug)), origin, way, 0.012 if hand == NOTHING else 0.03)
			var beside: float = _ray_beside(origin, way, _view.look_of(mug).global_position + Vector3.UP * TeaView.MUG_RIM * 0.5)
			if away < INF and beside < nearest:
				nearest = beside
				best = away
				out["what"] = "mug"
				out["mug"] = mug
	match hand:
		NOTHING:
			if _is_here(_view.kettle_id()):
				var kettle: Node3D = _view.look_of(_view.kettle_id())
				best = _offer(out, "kettle", _ray_to(kettle, _bounds(kettle), origin, way, 0.004), best)
			best = _offer(out, "door", _part_hit(TeaView.DOOR, origin, way), best)
			best = _offer(out, "tap", tap, best)
			best = _offer(out, "box", _box_part_hit(origin, way), best)
		OTHER:
			best = _offer(out, "door", _part_hit(TeaView.DOOR, origin, way), best)
		BAG:
			best = _offer(out, "box", _box_part_hit(origin, way), best)
		KETTLE:
			if String(out["what"]).is_empty():
				var to_sink: float = minf(_ray_beside(origin, way, _sink_place.origin + Vector3.UP * 0.12), _ray_beside(origin, way, _frame * TAP_PATH[4]))
				out["what"] = "sink" if tap < INF or to_sink < _ray_beside(origin, way, _counter_place.origin + Vector3.UP * 0.10) else "counter"
		MUG:
			var to: Transform3D = _frame
			out["place"] = _best_place(held, func(place: Vector3) -> float: return _ray_beside(origin, way, to * (place + Vector3.UP * 0.04)))
			if int(out["place"]) >= 0:
				out["what"] = "place"
	if String(out["what"]).is_empty() and (hand == NOTHING or hand == OTHER) and _tea.door_open and _box_hit(CABINET_INSIDE, origin, way) < INF:
		out["what"] = "door"
	return out


static func _offer(out: Dictionary, what: String, away: float, best: float) -> float:
	if away >= best:
		return best
	out["what"] = what
	out["mug"] = ""
	return away


## The box can be seen: it stands on the worktop, or in the open cabinet.
func _box_part_hit(origin: Vector3, way: Vector3) -> float:
	if not _tea.box_out and not _tea.door_open:
		return INF
	return minf(_part_hit(TeaView.BOX, origin, way), _part_hit(TeaView.BOX_LID, origin, way))


func _local_of(prop_id: String) -> Vector3:
	return _to_frame * _view.look_of(prop_id).global_position


func _on_shelf(mug: String) -> bool:
	return _local_of(mug).y > SHELF


## The thing stands here and nobody has it in the hand.
func _is_here(prop_id: String) -> bool:
	var look: Node3D = _view.look_of(prop_id)
	return look != null and is_instance_valid(look) and _state.holder_of(prop_id) == 0 and REACH_BOX.has_point(_to_frame * look.global_position)


## The pointer's ray on the upright plane this far from the wall.
func _on_plane(distance: float) -> Vector3:
	var camera: Camera3D = _camera()
	if camera == null:
		return Vector3.ZERO
	var hit: Variant = Plane(Vector3.BACK, distance).intersects_ray(_to_frame * camera.project_ray_origin(pointer), _to_frame.basis * camera.project_ray_normal(pointer))
	return hit if hit != null else Vector3(0.0, 0.2, distance)


## How far the pointer's ray passes beside a point of the worktop's frame.
func _beside(at: Vector3) -> float:
	var camera: Camera3D = _camera()
	return _ray_beside(camera.project_ray_origin(pointer), camera.project_ray_normal(pointer), _frame * at) if camera != null else INF


static func _ray_beside(origin: Vector3, way: Vector3, at: Vector3) -> float:
	var to: Vector3 = at - origin
	return (to - way * to.dot(way)).length()


func _part_hit(part: String, origin: Vector3, way: Vector3) -> float:
	var away: float = _devices.ray_hit(part, origin, way, 0.004)
	return away if away >= 0.0 else INF


func _box_hit(box: AABB, origin: Vector3, way: Vector3) -> float:
	var hit: Variant = box.intersects_ray(_to_frame * origin, _to_frame.basis * way)
	return (_frame * (hit as Vector3)).distance_to(origin) if hit != null else INF


static func _ray_to(node: Node3D, box: AABB, origin: Vector3, way: Vector3, grow: float) -> float:
	var into: Transform3D = node.global_transform.affine_inverse()
	var hit: Variant = box.grow(grow).intersects_ray(into * origin, into.basis * way)
	return (node.global_transform * (hit as Vector3)).distance_to(origin) if hit != null else INF


## The bounds of a thing's own mesh (without the tea in it and the label on it).
static func _bounds(look: Node3D) -> AABB:
	for child: Node in look.get_children():
		if child is MeshInstance3D:
			return (child as MeshInstance3D).mesh.get_aabb()
	return AABB(Vector3.ZERO, Vector3.ZERO)


# --------------------------------------------------------------------------------------------
# Outlines
# --------------------------------------------------------------------------------------------

func _show_outlines() -> void:
	var now: Array[Node3D] = []
	var next: Array[Node3D] = []
	if _pour_into.is_empty():
		now = _nodes_of(hover_mug if hover == "mug" else hover)
		for thing: String in _next_step()[1]:
			for node: Node3D in _nodes_of(thing):
				if not now.has(node):
					next.append(node)
	_outline.show_on(now)
	_next_outline.show_on(next)


func _nodes_of(thing: String) -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	match thing:
		"":
			pass
		"kettle":
			nodes.append(_view.look_of(_view.kettle_id()))
		"door":
			nodes.append(_devices.part(TeaView.DOOR))
		"box":
			nodes.append(_devices.part(TeaView.BOX))
			nodes.append(_devices.part(TeaView.BOX_LID))
		"tap", "sink", "counter":
			nodes.append(_shapes[thing])
		"place":
			_shapes[thing].global_transform = _frame * _places[_hover_place]
			nodes.append(_shapes[thing])
		_:
			nodes.append(_view.look_of(thing))
	return nodes


## Shapes nobody sees, for the outlines of what has no mesh of its own: the tap (it is one piece with the room), the
## kettle standing under it and on its place, a mug on a free place.
func _build_shapes() -> void:
	var tube: ImmediateMesh = ImmediateMesh.new()
	var radii: Array[float] = []
	for _point: Vector3 in TAP_PATH:
		radii.append(0.013)
	tube.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_tube(tube, TAP_PATH, radii, Vector3.BACK, Vector3.RIGHT)
	tube.surface_end()
	var tap: MeshInstance3D = MeshInstance3D.new()
	tap.mesh = tube
	_add_shape("tap", tap, _frame)
	_add_shape("sink", _room.make_prop_visual("Room_Prop_Kettle"), _sink_place)
	_add_shape("counter", _room.make_prop_visual("Room_Prop_Kettle"), _counter_place)
	_add_shape("place", _room.make_prop_visual("Room_Prop_TeaMug0"), _counter_place)


func _add_shape(shape_name: String, shape: MeshInstance3D, at: Transform3D) -> void:
	var clear: StandardMaterial3D = StandardMaterial3D.new()
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	clear.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	shape.name = "Shape_%s" % shape_name
	shape.material_override = clear
	shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shape.layers = ClubhouseRoom.LAYER_DYNAMIC
	add_child(shape)
	shape.global_transform = at
	_shapes[shape_name] = shape
