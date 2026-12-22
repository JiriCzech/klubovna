class_name TeaStation
extends Node3D
## The hand game at the kitchen worktop: the sink, the kettle's place, the mugs and the tea cabinet in one view. The
## pointer takes a thing with a click and puts it down with another; the kettle held over a mug pours while the button is
## held. The rules are `TeaState`'s and go through `ClubhouseState.request_*`; the looks and most sounds are `TeaView`'s.
## The game calls this node like the gramophone's and the stove's.

const FOCUS_FOV: float = 56.0
## The view in the worktop's frame (x along it, y up from it, +z into the room).
const EYE: Vector3 = Vector3(-0.02, 0.66, 1.18)
const LOOK_AT: Vector3 = Vector3(-0.02, 0.33, 0.20)
const FOLLOW_RATE: float = 15.0
const HAND_Z: float = 0.46                                  # a thing in the hand is carried on this upright plane
## The worktop where things can be put, and the sink in it (x, z).
const WORKTOP: Rect2 = Rect2(-0.70, 0.08, 1.42, 0.47)
const SINK: Rect2 = Rect2(0.12, 0.06, 0.44, 0.42)
const TAP_BOX: AABB = AABB(Vector3(0.25, 0.08, 0.02), Vector3(0.18, 0.27, 0.28))
const REACH_BOX: AABB = AABB(Vector3(-0.80, -0.20, -0.02), Vector3(1.60, 1.20, 0.66))
const KETTLE_ROOM: float = 0.135                            # nothing else stands this near the kettle or the box
const MUG_ROOM: float = 0.088
const MUG_LIFT: float = 0.016
const KETTLE_BEFORE_SINK: Vector3 = Vector3(0.34, 0.04, 0.44)
## The spout over a mug: how high above its rim, how far the kettle leans to pour, and how fast.
const SPOUT_ABOVE: float = 0.055
const POUR_LEAN: float = 0.62
const LEAN_SEC: float = 0.35
const POUR_STEP: float = 0.1
const STREAM_POINTS: int = 7
const NOTICE_SEC: float = 1.6
const HILITE: Color = Color(1.0, 0.86, 0.48, 0.9)
const LAMP_AT: Vector3 = Vector3(-0.15, 0.62, 0.95)
const LAMP_TO: Vector3 = Vector3(0.0, 0.12, 0.15)
const LAMP_COLOR: Color = Color(1.0, 0.87, 0.68)
const LAMP_ENERGY: float = 1.1
const LAMP_NO_POWER: float = 0.35
const LAMP_SEC: float = 0.5
const POUR_LOOP: AudioStream = preload("res://assets/sounds/tea/pour_loop.wav")

## Where the pointer is (viewport pixels) and what is under it: "" | "tap" | "sink" | "kettle" | "mug" | "door" | "box" |
## "worktop"; `hover_mug`: which mug.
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
var _who: int = 0
var _focused: bool = false
var _camera_override: Camera3D = null
var _held: String = ""                                     # the prop in the hand
var _bag: MeshInstance3D = null                            # a dry tea bag in the hand
var _hand: Transform3D = Transform3D.IDENTITY              # where the thing in the hand is (worktop's frame)
var _worktop_at: Vector3 = Vector3.INF                     # what the pointer means on the worktop
var _button: bool = false
var _pour_into: String = ""
var _lean: float = 0.0
var _pour_time: float = 0.0
var _notice: String = ""
var _notice_left: float = 0.0
var _outline: ThingOutline = null
var _stream: MeshInstance3D = null
var _stream_mesh: ImmediateMesh = null
var _pour_sound: AudioStreamPlayer3D = null
var _lamp: SpotLight3D = null
var _lamp_level: float = 0.0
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
	_outline = ThingOutline.new(HILITE, 2.0, RoomLook.EXPOSURE)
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
	_lamp = SpotLight3D.new()
	_lamp.name = "WorktopLight"
	_lamp.light_color = LAMP_COLOR
	_lamp.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	_lamp.spot_range = 2.2
	_lamp.spot_angle = 58.0
	_lamp.spot_angle_attenuation = 0.7
	_lamp.visible = false
	add_child(_lamp)
	_lamp.global_transform = Transform3D(Basis.looking_at(_frame * LAMP_TO - _frame * LAMP_AT, Vector3.UP), _frame * LAMP_AT)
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
	_drop_bag()
	_give_look_back()
	_outline.clear()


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
		put_box_away()


func key(_event: InputEventKey) -> bool:
	return false


## A kettle or a mug is in the hand: leaving takes it along.
func carries() -> bool:
	return not _held.is_empty()


func prompt() -> String:
	var parts: PackedStringArray = PackedStringArray()
	var action: String = hint()
	if not action.is_empty():
		parts.append(action)
	parts.append("[E] Odnést %s" % ("konev" if _held == _view.kettle_id() else "hrnek") if carries() else "[E] Odejít")
	return "    ".join(parts)


# --------------------------------------------------------------------------------------------
# What a click does
# --------------------------------------------------------------------------------------------

func press() -> void:
	_button = true
	if _held == _view.kettle_id() and not _held.is_empty():
		_press_with_kettle()
	elif not _held.is_empty():
		_press_with_mug()
	elif _bag != null:
		_press_with_bag()
	else:
		_press_empty()


func release() -> void:
	_button = false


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
		"sink", "tap":
			_set_kettle(_sink_place, TeaState.SPOT_SINK)
		"worktop":
			if _is_free(_to_frame * _counter_place.origin, KETTLE_ROOM, ""):
				_set_kettle(_counter_place, TeaState.SPOT_COUNTER)
			else:
				_say("Na místě konve něco stojí")


func _set_kettle(at: Transform3D, spot: StringName) -> void:
	_give_look_back()
	_state.request_set_down(_who, at, spot)
	_view.play(&"kettle_put", at.origin, -3.0)


func _press_with_mug() -> void:
	if hover != "worktop":
		return
	if not _is_free(_worktop_at, MUG_ROOM, _held):
		_say("Tady není místo")
		return
	# The handle to the right of whoever stands here.
	var at: Transform3D = _frame * Transform3D(Basis(Vector3.UP, 0.5), Vector3(_worktop_at.x, MUG_LIFT, _worktop_at.z))
	_give_look_back()
	_state.request_set_down(_who, at)
	_view.play(&"mug_put", at.origin, -4.0)


func _press_with_bag() -> void:
	match hover:
		"mug":
			if _state.request_tea_bag(_who, hover_mug, true):
				_drop_bag()
			else:
				_say("V hrnku už pytlík je")
		"box":
			_drop_bag()


## The box goes back into the cabinet.
func put_box_away() -> void:
	if _tea.box_out and hover == "box" and _bag == null and _held.is_empty():
		_state.request_tea_box(_who, false)


func _take_bag() -> void:
	_drop_bag()
	_bag = _room.make_prop_visual("Room_Prop_TeaBag")
	add_child(_bag)
	_view.play(&"bag_in", _devices.part_center(TeaView.BOX), -4.0)


func _drop_bag() -> void:
	if _bag != null:
		_bag.queue_free()
	_bag = null


func has_bag_in_hand() -> bool:
	return _bag != null


# --------------------------------------------------------------------------------------------
# What to do
# --------------------------------------------------------------------------------------------

func hint() -> String:
	if _notice_left > 0.0:
		return _notice
	if not _held.is_empty():
		return _hint_with_kettle() if _held == _view.kettle_id() else ("[LTM] Postavit hrnek" if hover == "worktop" else "")
	if _bag != null:
		match hover:
			"mug":
				return "[LTM] Dát pytlík do hrnku" if not _tea.has_bag(hover_mug) else "V hrnku už pytlík je"
			"box":
				return "[LTM] Vrátit pytlík"
		return "Dej pytlík do hrnku"
	match hover:
		"tap":
			return "[LTM] Zastavit vodu" if _tea.tap_on else "[LTM] Pustit vodu"
		"kettle":
			return "[LTM] Vzít konev"
		"door":
			return "[LTM] Zavřít skříňku" if _tea.door_open else "[LTM] Otevřít skříňku"
		"box":
			if not _tea.box_out:
				return "[LTM] Vyndat čaj"
			return "[LTM] Vzít pytlík    [PTM] Uklidit čaj" if _tea.box_open else "[LTM] Otevřít krabičku    [PTM] Uklidit čaj"
		"mug":
			return _hint_at_mug(hover_mug)
	return _next_step()


func _hint_with_kettle() -> String:
	match hover:
		"mug":
			if not _pour_into.is_empty():
				return ""
			if _tea.water <= TeaState.EMPTY:
				return "Konev je prázdná"
			if not _tea.is_hot():
				return "Voda není horká: postav konev na kamna"
			return "[LTM] Drž: nalít vodu" if _tea.level(hover_mug) < 1.0 else "Hrnek je plný"
		"sink", "tap":
			return "[LTM] Postavit pod kohoutek"
		"worktop":
			return "[LTM] Postavit na linku"
	if _tea.water < TeaState.WATER_MIN:
		return "Postav konev pod kohoutek"
	return "Zalij čaj v hrnku" if _tea.is_hot() else "Odnes konev na kamna"


func _hint_at_mug(mug: String) -> String:
	if not _tea.has_bag(mug):
		return "[LTM] Vzít hrnek"
	if _tea.level(mug) <= TeaState.EMPTY:
		return "[LTM] Vyndat pytlík"
	return "[LTM] Vytáhnout pytlík    %s" % _steeping(mug)


func _steeping(mug: String) -> String:
	var strength: float = _tea.strength(mug)
	if strength < 1.0:
		return "Louhuje se: %d %%" % floori(strength * 100.0)
	return "Čaj je akorát" if strength < 1.35 else "Čaj hořkne"


## With nothing under the pointer: the next thing to do.
func _next_step() -> String:
	for mug: String in _view.mug_ids():
		if _tea.has_bag(mug) and _tea.level(mug) > TeaState.EMPTY and _within_reach(mug):
			return "Vytáhni pytlík z hrnku" if _tea.strength(mug) >= 1.0 else _steeping(mug)
	var here: bool = _within_reach(_view.kettle_id())
	if here and _tea.water < TeaState.WATER_MIN:
		if _tea.kettle_spot == TeaState.SPOT_SINK:
			return "Konev se plní…" if _tea.tap_on else "Pusť vodu"
		return "Vezmi konev a napusť do ní vodu"
	if _tea.tap_on and _tea.kettle_spot == TeaState.SPOT_SINK:
		return "Konev se plní…"
	if here and not _tea.is_hot():
		return "Odnes konev na kamna"
	if not _view.mug_ids().any(func(mug: String) -> bool: return _tea.has_bag(mug)):
		if not _tea.door_open and not _tea.box_out:
			return "Čaj je ve skříňce"
		return "Dej pytlík do hrnku" if _tea.box_out else "Vyndej čaj ze skříňky"
	return "Zalij čaj horkou vodou" if here else "Dones z kamen horkou vodu"


func _say(text: String) -> void:
	_notice = text
	_notice_left = NOTICE_SEC


# --------------------------------------------------------------------------------------------
# Every frame
# --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _state == null:
		return
	_lamp_level = move_toward(_lamp_level, 1.0 if _focused else 0.0, delta / LAMP_SEC)
	_lamp.visible = _lamp_level > 0.0
	_lamp.light_energy = LAMP_ENERGY * smoothstep(0.0, 1.0, _lamp_level) * (1.0 if _state.power else LAMP_NO_POWER)
	if not _focused:
		return
	_notice_left = maxf(_notice_left - delta, 0.0)
	var held: String = _state.held_prop(_who)
	if held != _held:
		_give_look_back()
		if _view.look_of(held) != null:
			_held = held
			_hand = _to_frame * _view.look_of(held).global_transform
			_view.look_of(held).top_level = true
	_update_hover()
	_tick_pouring(delta)
	_move_hand(delta)
	_draw_stream()
	_show_hover()
	_pointer_view.at = pointer
	_pointer_view.active = not hover.is_empty() and hover != "worktop"
	_pointer_view.holding = carries() or _bag != null
	_pointer_view.queue_redraw()


func _give_look_back() -> void:
	var look: Node3D = _view.look_of(_held)
	if look != null and is_instance_valid(look):
		look.top_level = false
		look.transform = Transform3D.IDENTITY
	_held = ""
	_stop_pouring()


func _move_hand(delta: float) -> void:
	if _held.is_empty() and _bag == null:
		return
	var goal: Transform3D = _hand_goal()
	_hand = _hand.interpolate_with(goal, 1.0 - exp(-FOLLOW_RATE * delta))
	if not _held.is_empty():
		_view.look_of(_held).global_transform = _frame * _hand
	else:
		_bag.global_transform = _frame * _hand


## Where the thing in the hand belongs for the pointer (worktop's frame).
func _hand_goal() -> Transform3D:
	var over: Vector3 = _on_plane(Vector3.BACK, HAND_Z)
	over.x = clampf(over.x, -0.75, 0.75)
	over.y = clampf(over.y, 0.05, 0.95)
	if _bag != null:
		if hover == "mug":
			return Transform3D(Basis.IDENTITY, _local_of(hover_mug) + Vector3.UP * (TeaView.MUG_RIM + 0.10))
		return Transform3D(Basis.IDENTITY, over + Vector3.UP * 0.04)
	if _held != _view.kettle_id():
		if hover == "worktop":
			return Transform3D(Basis(Vector3.UP, 0.5), Vector3(_worktop_at.x, MUG_LIFT + 0.02, _worktop_at.z))
		return Transform3D(Basis(Vector3.UP, 0.5), over - Vector3.UP * 0.04)
	# The kettle's spout points to the left, towards the mugs.
	var turn: Basis = Basis(Vector3.UP, PI) * Basis(Vector3.BACK, -_lean)
	var mug: String = _pour_into if not _pour_into.is_empty() else (hover_mug if hover == "mug" else "")
	if not mug.is_empty():
		var tip: Vector3 = _local_of(mug) + Vector3.UP * (TeaView.MUG_RIM + SPOUT_ABOVE)
		return Transform3D(turn, tip - turn * TeaView.SPOUT)
	if hover == "sink" or hover == "tap":
		return Transform3D(turn, KETTLE_BEFORE_SINK)
	if hover == "worktop":
		return Transform3D(turn, (_to_frame * _counter_place.origin) + Vector3(0.0, 0.05, 0.03))
	return Transform3D(turn, over - Vector3.UP * 0.09)


# --------------------------------------------------------------------------------------------
# Pouring
# --------------------------------------------------------------------------------------------

func _tick_pouring(delta: float) -> void:
	if not _pour_into.is_empty() and (not _button or not _tea.can_pour(_pour_into) or _held != _view.kettle_id()):
		_flush_poured()
		if _lean <= 0.05:
			_pour_into = ""
	var wanted: float = POUR_LEAN if _button and not _pour_into.is_empty() and _tea.can_pour(_pour_into) else 0.0
	_lean = move_toward(_lean, wanted, delta * POUR_LEAN / LEAN_SEC)
	if is_pouring():
		_pour_time += delta
		if _pour_time >= POUR_STEP:
			_flush_poured()
	elif _pour_into.is_empty():
		_lean = 0.0 if _held.is_empty() else _lean


## Water runs out of the spout now.
func is_pouring() -> bool:
	return _button and not _pour_into.is_empty() and _lean > POUR_LEAN * 0.8 and _tea.can_pour(_pour_into)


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
	var across: Vector3 = _frame.basis.z
	_stream_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var last: Array[Vector3] = []
	for index: int in range(STREAM_POINTS):
		var share: float = float(index) / float(STREAM_POINTS - 1)
		var at: Vector3 = from.lerp(to, share * share) + ahead * sin(PI * share)
		at.x = lerpf(at.x, to.x, share)
		at.z = lerpf(at.z, to.z, share)
		var radius: float = lerpf(0.0048, 0.0032, share) * (1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.03 + index * 1.7))
		var ring: Array[Vector3] = [at + across * radius, at + _frame.basis.x * radius, at - across * radius, at - _frame.basis.x * radius]
		if not last.is_empty():
			for side: int in range(4):
				var next: int = (side + 1) % 4
				for corner: Vector3 in [last[side], ring[side], ring[next], last[side], ring[next], last[next]]:
					_stream_mesh.surface_set_normal((ring[side] + ring[next] - at * 2.0).normalized())
					_stream_mesh.surface_add_vertex(corner)
		last = ring
	_stream_mesh.surface_end()


# --------------------------------------------------------------------------------------------
# What the pointer is on
# --------------------------------------------------------------------------------------------

func _camera() -> Camera3D:
	return _camera_override if _camera_override != null else get_viewport().get_camera_3d()


func _update_hover() -> void:
	if not _pour_into.is_empty():
		hover = "mug"
		hover_mug = _pour_into
		return
	hover = ""
	hover_mug = ""
	var camera: Camera3D = _camera()
	if camera == null:
		return
	var origin: Vector3 = camera.project_ray_origin(pointer)
	var way: Vector3 = camera.project_ray_normal(pointer)
	var kettle_in_hand: bool = _held == _view.kettle_id() and not _held.is_empty()
	var best: float = INF
	var mug_in_hand: bool = not _held.is_empty() and not kettle_in_hand
	if not mug_in_hand:
		# Of mugs one behind the other, the one whose middle the pointer is nearest to.
		var nearest: float = INF
		for mug: String in _view.mug_ids():
			var local: Vector3 = _local_of(mug)
			if not _within_reach(mug) or (local.y > 0.25 and not _hands_empty()):
				continue            # nothing goes into the mugs up on the shelf
			var away: float = _ray_to(_view.look_of(mug), _bounds(_view.look_of(mug)), origin, way, 0.012 if _hands_empty() else 0.03)
			var middle: Vector3 = _view.look_of(mug).global_position + Vector3.UP * TeaView.MUG_RIM * 0.5 - origin
			var beside: float = (middle - way * middle.dot(way)).length()
			if away < INF and beside < nearest:
				nearest = beside
				best = away
				hover = "mug"
				hover_mug = mug
	if _hands_empty():
		if _within_reach(_view.kettle_id()):
			var kettle: Node3D = _view.look_of(_view.kettle_id())
			best = _offer("kettle", _ray_to(kettle, _bounds(kettle), origin, way, 0.004), best)
		best = _offer("door", _part_hit(TeaView.DOOR, origin, way), best)
	if _hands_empty() or kettle_in_hand:
		best = _offer("tap", _box_hit(TAP_BOX, origin, way), best)
	if _held.is_empty() and (_tea.box_out or _tea.door_open):
		best = _offer("box", minf(_part_hit(TeaView.BOX, origin, way), _part_hit(TeaView.BOX_LID, origin, way)), best)
	_worktop_at = _on_plane(Vector3.UP, 0.0)
	if hover.is_empty() and not _held.is_empty():
		var point: Vector2 = Vector2(_worktop_at.x, _worktop_at.z)
		if SINK.has_point(point):
			hover = "sink" if kettle_in_hand else ""
		elif WORKTOP.has_point(point):
			hover = "worktop"


func _offer(what: String, away: float, best: float) -> float:
	if away >= best:
		return best
	hover = what
	hover_mug = ""
	return away


func _hands_empty() -> bool:
	return _held.is_empty() and _bag == null


func _show_hover() -> void:
	var nodes: Array[Node3D] = []
	if _hands_empty() or _bag != null:
		match hover:
			"mug":
				nodes.append(_view.look_of(hover_mug))
			"kettle":
				nodes.append(_view.look_of(_view.kettle_id()))
			"door":
				nodes.append(_devices.part(TeaView.DOOR))
			"box":
				nodes.append(_devices.part(TeaView.BOX))
				nodes.append(_devices.part(TeaView.BOX_LID))
	elif hover == "mug" and _pour_into.is_empty():
		nodes.append(_view.look_of(hover_mug))
	_outline.show_on(nodes)


func _local_of(prop_id: String) -> Vector3:
	return _to_frame * _view.look_of(prop_id).global_position


func _within_reach(prop_id: String) -> bool:
	return _view.look_of(prop_id) != null and is_instance_valid(_view.look_of(prop_id)) and REACH_BOX.has_point(_local_of(prop_id))


## Whether a thing with `room` around it can stand at `at` (worktop's frame).
func _is_free(at: Vector3, room: float, besides: String) -> bool:
	for mug: String in _view.mug_ids():
		if mug != besides and _within_reach(mug) and _local_of(mug).y < 0.25 and _flat(_local_of(mug), at) < room:
			return false
	if _held != _view.kettle_id() and _within_reach(_view.kettle_id()) and _flat(_local_of(_view.kettle_id()), at) < maxf(room, KETTLE_ROOM):
		return false
	return not _tea.box_out or _flat(_to_frame * _devices.part_center(TeaView.BOX), at) > maxf(room, 0.10)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The pointer's ray on a plane of the worktop's frame.
func _on_plane(normal: Vector3, distance: float) -> Vector3:
	var camera: Camera3D = _camera()
	if camera == null:
		return Vector3.ZERO
	var hit: Variant = Plane(normal, distance).intersects_ray(_to_frame * camera.project_ray_origin(pointer), _to_frame.basis * camera.project_ray_normal(pointer))
	return hit if hit != null else Vector3.INF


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
