class_name NightBoards
extends Node3D
## Boarding up one window by hand (plan_konec_vecera, step K3), in the ordinary first-person view: the crosshair
## stays, nothing locks the camera, the player can turn round at any moment.
##
## The next board shows half-transparent where it will go. A click puts it there; it hangs loose and askew. Two big
## nail heads show on it; a click with the crosshair on a head is a hammer blow, and one blow drives a nail home
## (`BLOWS_PER_NAIL`). With both nails home the board holds and the next one shows. A loose board is pushed from
## outside now and then (it rattles), harder each time; left alone for `TEAR_AT_PUSH` pushes it is torn off, falls
## and has to go up again. Nothing can come in.
##
## The game asks `offer()` what a click would do where the player looks and calls `act()` on the click.
##
## In a network game the host's boards are the true ones: a click elsewhere is a wish (`act` on a mirror), and with
## everything the host tells goes how many boards are up and how deep the last one's nails are, so all end up alike.

## A board went up (`index` counted from the sill).
signal board_placed(index: int)
## The hammer hit a nail; `home`: that blow drove it in.
signal blow(home: bool)
## A board that hung loose too long was torn off (`index` counted from the sill); it has to go up again.
signal board_torn(index: int)
## Every board holds.
signal finished
## Something the other computers must show; on a mirror: a wish for the host (multiplayer contract).
signal net_out(what: StringName, args: Array, except: int)

const TEXT_PLACE: String = "Přilož prkno"
const TEXT_NAIL: String = "Zatluč hřebík"
const INFO_AIM: String = "Miř na hřebík"
const BOARD_MESH: String = "Room_Prop_Board"
const HAMMER_MESH: String = "Room_Prop_Hammer"
## The board mesh as built: length, height, thickness.
const BOARD_SIZE: Vector3 = Vector3(2.0, 0.15, 0.024)
## How far a board reaches past the window's edge on each side, and where its nails sit from its ends.
const BOARD_OVER: float = 0.085
const NAIL_FROM_END: float = 0.035
## The board's middle off the wall (the window's casing lies under it).
const BOARD_OFF_WALL: float = 0.045
## One heavy blow drives a nail home (play test with Eda, F11b: two light blows a nail were 35 clicks for the two
## windows; now a board is three clicks, 21 in all).
const BLOWS_PER_NAIL: int = 1
## A nail's head above the board: fresh, then after each blow.
const NAIL_OUT: PackedFloat32Array = [0.036, 0.0]
## The crosshair counts as on a nail within this distance of its head (a loose board has only its two nails, so the
## target can be generous), and the head itself is a big one.
const AIM_RADIUS: float = 0.14
const NAIL_HEAD_RADIUS: float = 0.017
const NAIL_HEAD_HEIGHT: float = 0.006
const NAIL_SHANK_RADIUS: float = 0.004
## A loose board is pushed from outside now and then. Each push since it went up or since its last blow is harder,
## and this one tears it off the window: it falls, and has to be put up again (pressure from outside, F11b).
const TEAR_AT_PUSH: int = 4
## The torn board's fall: how fast it tips over and how far into the room it lands (m).
const FALL_TIP_DEG_PER_SEC: float = 150.0
const FALL_INTO_ROOM: float = 0.35
const FALL_GRAVITY: float = 7.0
const FALL_TO_HEIGHT: float = 0.08           # above the room's floor (y = 0)
## A loose board hangs this much askew and settles as its nails go in; a board that holds keeps a small tilt.
const LOOSE_TILT_DEG: float = 5.5
const HELD_TILT_DEG: float = 2.2
const PLACE_SEC: float = 0.14
## The hammer's swing: seconds to the blow, then back; no new blow before it is over.
const SWING_SEC: float = 0.075
const SWING_BACK_SEC: float = 0.16
const SWING_DEG: float = 62.0
const HAMMER_LENGTH: float = 0.262
const HAMMER_FACE: float = 0.065
## The board's kick after a blow (metres off the wall, fading) and after a push from outside.
const KICK: float = 0.012
const PUSH_KICK: float = 0.020
const PUSH_GAP: Vector2 = Vector2(1.3, 2.6)
## A click made while somebody else's hammer swings waits for it this long.
const WISH_SEC: float = 0.6
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"place": preload("res://assets/sounds/night/board_place.wav"),
	&"blow_1": preload("res://assets/sounds/night/hammer_blow_1.wav"),
	&"blow_2": preload("res://assets/sounds/night/hammer_blow_2.wav"),
	&"home": preload("res://assets/sounds/night/nail_home.wav"),
	&"rattle": preload("res://assets/sounds/night/board_rattle.wav"),
	&"glass": preload("res://assets/sounds/night/glass_break.wav"),
}

## "window" (east) or "front_window": the window's key in room.json.
var key: String = ""
var slots: int = 4
var active: bool = false
var boards_up: int = 0
var blows_total: int = 0
var boards_torn: int = 0
var sounds_played: Dictionary[StringName, int] = {}
## Test hook: nothing pushes the loose board (a test that takes pictures between its clicks is slower than a player).
var no_pushes: bool = false
## True on a joined player's computer: the host says what holds.
var mirror: bool = false
## Test hook: the hammer stops at the blow, so a picture can show it.
var hold_swing: bool = false

var _room: ClubhouseRoom = null
var _centre: Vector3 = Vector3.ZERO
var _inward: Vector3 = Vector3.FORWARD
var _right: Vector3 = Vector3.RIGHT
var _width: float = 1.0
var _height: float = 1.0
var _bottom_clear: float = 0.0
var _length: float = 1.0
var _boards: Array[Node3D] = []              # one pivot per board put up
var _tilts: PackedFloat32Array = []          # the tilt each board keeps when it holds (degrees)
var _nails: Array[Node3D] = []               # the loose board's two nails
var _nail_blows: PackedInt32Array = [0, 0]
var _loose: int = -1                         # index of the board that hangs loose, -1 = none
var _ghost: MeshInstance3D = null
var _nail_glow: StandardMaterial3D = null
var _hot_nail: int = -1                      # the nail the crosshair is on this frame
var _hot_for: int = 0
var _hammer: Node3D = null
var _swing: float = -1.0                     # seconds into the swing, -1 = the hammer rests
var _swing_nail: int = -1
var _struck: bool = false
var _kick: float = 0.0
var _place_left: float = 0.0
var _push_left: float = 2.0
var _pushes: int = 0                         # pushes on the loose board since it went up or since its last blow
var _falling: Array[Dictionary] = []         # torn boards on their way down: {node, speed, floor}
var _dust: CPUParticles3D = null
var _shards: CPUParticles3D = null
var _speaker: AudioStreamPlayer3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _clock: float = 0.0
var _busy_by: int = 0                        # whose click runs now: 0 = this computer's player
var _wishes: Dictionary[int, Array] = {}     # by participant: [origin, direction, seconds left]


## `bottom_clear`: the boards start this high above the sill (something stands on it).
func setup(room: ClubhouseRoom, window_key: String, board_count: int, bottom_clear: float = 0.0) -> void:
	_bottom_clear = bottom_clear
	_room = room
	key = window_key
	slots = board_count
	var info: Dictionary = room.data.get(window_key, {})
	_centre = ClubhouseRoom._vec(info["center"])
	_inward = ClubhouseRoom._vec(info["normal"]).normalized()
	_right = Vector3.UP.cross(_inward).normalized()
	_width = float(info["width"])
	_height = float(info["height"])
	_length = _width + 2.0 * BOARD_OVER
	_rng.seed = hash(window_key)
	for index: int in range(slots):
		_tilts.append(_rng.randf_range(-HELD_TILT_DEG, HELD_TILT_DEG))
	_ghost = _board_visual()
	if _ghost != null:
		var see_through: StandardMaterial3D = StandardMaterial3D.new()
		see_through.albedo_color = Color(1.0, 0.86, 0.60, 0.34)
		see_through.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		see_through.emission_enabled = true
		see_through.emission = Color(1.0, 0.80, 0.50)
		see_through.emission_energy_multiplier = 0.22
		see_through.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ghost.material_override = see_through
		_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.visible = false
		add_child(_ghost)
	_nail_glow = StandardMaterial3D.new()
	_nail_glow.albedo_color = Color(0.72, 0.74, 0.78)
	_nail_glow.metallic = 0.2
	_nail_glow.roughness = 0.45
	_nail_glow.emission_enabled = true
	_nail_glow.emission = Color(1.0, 0.92, 0.75)
	_nail_glow.emission_energy_multiplier = 0.25
	_hammer = Node3D.new()
	_hammer.name = "Hammer"
	var hammer_look: MeshInstance3D = room.make_prop_visual(HAMMER_MESH)
	if hammer_look != null:
		_hammer.add_child(hammer_look)
	_hammer.visible = false
	add_child(_hammer)
	_dust = _burst("Dust", 10, 0.5, Vector2(0.25, 0.9), 0.012, Color(0.80, 0.70, 0.55))
	_shards = _burst("Shards", 46, 0.9, Vector2(1.2, 3.6), 0.022, Color(0.80, 0.90, 1.0))
	_speaker = AudioStreamPlayer3D.new()
	_speaker.name = "Speaker"
	_speaker.unit_size = 3.0
	_speaker.max_distance = 20.0
	_speaker.max_polyphony = 4
	add_child(_speaker)
	_speaker.global_position = _centre + _inward * 0.1


## The window's middle on the wall and the direction into the room.
func centre() -> Vector3:
	return _centre


## The window's opening: width and height (m).
func opening() -> Vector2:
	return Vector2(_width, _height)


func inward() -> Vector3:
	return _inward


## Seals every remaining board instantly with plain nails driven home (used by the ruined menu state).
func seal_instantly() -> void:
	_loose = -1
	_nails.clear()
	_hot_nail = -1
	_swing = -1.0
	active = false
	if _ghost != null:
		_ghost.visible = false
	if _hammer != null:
		_hammer.visible = false
	while boards_up < slots:
		var index: int = boards_up
		var pivot: Node3D = Node3D.new()
		pivot.name = "Board_%d" % index
		add_child(pivot)
		var look: MeshInstance3D = _board_visual()
		if look != null:
			pivot.add_child(look)
		_boards.append(pivot)
		pivot.global_transform = _board_pose(index, _tilts[index], 0.0)
		var plain: StandardMaterial3D = _nail_plain()
		for side: int in range(2):
			var nail: Node3D = _make_nail()
			pivot.add_child(nail)
			var x: float = (_length * 0.5 - NAIL_FROM_END) * (-1.0 if side == 0 else 1.0)
			var out: float = NAIL_OUT[BLOWS_PER_NAIL] + BOARD_SIZE.z * 0.5 + 0.002
			nail.position = Vector3(x, 0.0, out)
			(nail.get_child(1) as MeshInstance3D).material_override = plain
		boards_up += 1


## Boarding starts: the first board shows.
func begin() -> void:
	if active or is_done():
		return
	active = true
	_push_left = _rng.randf_range(PUSH_GAP.x, PUSH_GAP.y)


func is_done() -> bool:
	return boards_up >= slots and _loose < 0


## A board hangs loose (its nails are not home yet).
func has_loose_board() -> bool:
	return _loose >= 0


## The pane breaks in: glass flies into the room, the window's glass is gone.
func break_glass() -> void:
	var glass: Node3D = _room.get_node_or_null("Glass_" + key) as Node3D
	if glass != null:
		glass.visible = false
	_shards.global_position = _centre + _inward * 0.05
	_shards.direction = _inward + Vector3.UP * 0.25
	_shards.restart()
	_shards.emitting = true
	_play(&"glass")


## What a click would do for a view from `origin` along `direction`: {"text": ...} for a doing, {"info": ...} for a
## hint only, {} for nothing. Also remembers the nail under the crosshair, which lights up.
func offer(origin: Vector3, direction: Vector3) -> Dictionary:
	if not active:
		return {}
	var at: Variant = _on_plane(origin, direction)
	if at == null:
		return {}
	var point: Vector3 = at
	if _loose >= 0:
		var nail: int = _nail_near(point)
		if nail < 0:
			return {"info": INFO_AIM}
		_hot_nail = nail
		_hot_for = 2
		return {"text": TEXT_NAIL}
	if boards_up < slots and _in_window(point):
		return {"text": TEXT_PLACE}
	return {}


## The click: puts the next board up, or hits the nail under the crosshair. False when there was nothing to do.
func act(origin: Vector3, direction: Vector3) -> bool:
	var what: Dictionary = offer(origin, direction)
	if not what.has("text"):
		return false
	if mirror:
		net_out.emit(&"act", [origin, direction], 0)
		return true
	if _is_busy():
		if _busy_by == 0:
			return false
		_wishes[0] = [origin, direction, WISH_SEC]
		return true
	return _do(origin, direction, 0)


func _is_busy() -> bool:
	return _swing >= 0.0 or _place_left > 0.0


## Does what the click asks for. `by`: whose click it is (0 = this computer's player).
func _do(origin: Vector3, direction: Vector3, by: int) -> bool:
	var at: Variant = _on_plane(origin, direction) if active else null
	if at == null:
		return false
	var point: Vector3 = at
	if _loose < 0:
		if boards_up >= slots or not _in_window(point):
			return false
		_busy_by = by
		_place_board()
		net_out.emit(&"place", _state(), 0)
		return true
	var nail: int = _nail_near(point)
	if nail < 0:
		return false
	_busy_by = by
	_start_swing(nail)
	net_out.emit(&"swing", _state() + [nail], 0)
	return true


func _start_swing(nail: int) -> void:
	_swing = 0.0
	_swing_nail = nail
	_struck = false
	_hammer.visible = true


## The clicks that waited for somebody else's blow.
func _tick_wishes(delta: float) -> void:
	for who: int in _wishes.keys():
		var wish: Array = _wishes[who]
		wish[2] = float(wish[2]) - delta
		if float(wish[2]) <= 0.0:
			_wishes.erase(who)
		elif not _is_busy():
			_wishes.erase(who)
			_do(wish[0], wish[1], who)


# --------------------------------------------------------------------------------------------
# The same window on every computer
# --------------------------------------------------------------------------------------------

## Boards up, and the blows on the last one's two nails.
func _state() -> Array:
	return [boards_up, _nail_blows[0], _nail_blows[1]]


## What came from the other side (multiplayer contract).
func net_in(what: StringName, args: Array, from: int) -> void:
	if not mirror:
		if what == &"act":
			if _is_busy():
				_wishes[from] = [args[0], args[1], WISH_SEC]
			else:
				_do(args[0], args[1], from)
		return
	match what:
		&"place":
			_follow(args)
		&"swing":
			_follow(args)
			if _loose >= 0:
				_start_swing(int(args[3]))
		&"strike":
			var nail: int = int(args[3])
			var home: bool = int(args[1 + nail]) >= BLOWS_PER_NAIL
			if _loose >= 0 and boards_up == int(args[0]):
				_show_blow(nail, home)
			_follow(args)
		&"push":
			if _loose >= 0:
				_pushes = int(args[0]) if not args.is_empty() else _pushes + 1
				_push()
		&"tear":
			_follow(args)


## On a mirror: makes this window what the host's is.
func _follow(told: Array) -> void:
	active = active or not is_done()
	# The host's loose board was torn off: this one's goes too.
	while boards_up > int(told[0]) and _loose >= 0:
		_tear()
	while boards_up < int(told[0]):
		if _loose >= 0:
			_drive_nails(BLOWS_PER_NAIL, BLOWS_PER_NAIL)
		_place_board()
	if _loose >= 0 and boards_up == int(told[0]):
		_drive_nails(int(told[1]), int(told[2]))


func _drive_nails(first: int, second: int) -> void:
	_nail_blows = PackedInt32Array([maxi(first, _nail_blows[0]), maxi(second, _nail_blows[1])])
	for side: int in range(2):
		_set_nail(side)
	if _nail_blows[0] >= BLOWS_PER_NAIL and _nail_blows[1] >= BLOWS_PER_NAIL:
		_hold_board()


## Where to look to do the next thing (the next board's place, or the next nail's head): for tests and hints.
func next_point() -> Vector3:
	if _loose >= 0:
		for index: int in range(2):
			if _nail_blows[index] < BLOWS_PER_NAIL:
				return _nails[index].global_position
	return _slot_centre(mini(boards_up, slots - 1)) + _inward * BOARD_OFF_WALL


func _process(delta: float) -> void:
	_clock += delta
	if _ghost != null:
		_ghost.visible = active and _loose < 0 and boards_up < slots and _place_left <= 0.0
		if _ghost.visible:
			_ghost.global_transform = _board_pose(boards_up, 0.0, 0.0)
			(_ghost.material_override as StandardMaterial3D).albedo_color.a = 0.28 + 0.10 * sin(_clock * 3.4)
	if _hot_for > 0:
		_hot_for -= 1
		if _hot_for == 0:
			_hot_nail = -1
	_nail_glow.emission_energy_multiplier = 0.22 + 0.10 * sin(_clock * 5.0)
	for index: int in range(_nails.size()):
		var head: MeshInstance3D = _nails[index].get_child(1) as MeshInstance3D
		head.scale = Vector3.ONE * (1.5 if index == _hot_nail and _nail_blows[index] < BLOWS_PER_NAIL else 1.0)
	_kick = move_toward(_kick, 0.0, delta * 0.12)
	if _place_left > 0.0:
		_place_left = maxf(_place_left - delta, 0.0)
	if _loose >= 0:
		_pose_loose()
		_push_left -= delta
		if _push_left <= 0.0 and _swing < 0.0 and not mirror and not no_pushes:
			_push_left = _rng.randf_range(PUSH_GAP.x, PUSH_GAP.y)
			_pushes += 1
			if _pushes >= TEAR_AT_PUSH:
				_tear()
				net_out.emit(&"tear", _state(), 0)
			else:
				_push()
				net_out.emit(&"push", [_pushes], 0)
	if _swing >= 0.0:
		_tick_swing(delta)
	if not _wishes.is_empty():
		_tick_wishes(delta)
	if not _falling.is_empty():
		_tick_falling(delta)


## Something pushes the loose board from outside, harder each time nobody answers with the hammer.
func _push() -> void:
	_kick = PUSH_KICK * (1.0 + 0.7 * float(maxi(_pushes - 1, 0)))
	_play(&"rattle")


## The loose board is torn off the window: it tips into the room and falls, the window has one board less.
func _tear() -> void:
	if _loose < 0:
		return
	var index: int = _loose
	var board: Node3D = _boards[index]
	_boards.remove_at(index)
	_loose = -1
	_nails.clear()
	_hot_nail = -1
	_swing = -1.0
	if _hammer != null:
		_hammer.visible = false
	_pushes = 0
	boards_up -= 1
	boards_torn += 1
	_falling.append({"node": board, "speed": 0.0, "floor": FALL_TO_HEIGHT, "into": 0.0})
	_play(&"rattle")
	board_torn.emit(index)


## Torn boards fall: tipping over their lower edge into the room, down to about the floor, where they are gone in
## a puff of dust (the board is back on the pile to be put up again).
func _tick_falling(delta: float) -> void:
	for index: int in range(_falling.size() - 1, -1, -1):
		var fall: Dictionary = _falling[index]
		var board: Node3D = fall["node"]
		fall["speed"] = float(fall["speed"]) + FALL_GRAVITY * delta
		var step_in: float = minf(FALL_INTO_ROOM - float(fall["into"]), delta * 0.9)
		fall["into"] = float(fall["into"]) + step_in
		board.global_position += Vector3.DOWN * float(fall["speed"]) * delta + _inward * step_in
		board.global_basis = Basis(_right, deg_to_rad(FALL_TIP_DEG_PER_SEC) * delta) * board.global_basis
		if board.global_position.y <= float(fall["floor"]):
			_dust.global_position = board.global_position
			_dust.direction = Vector3.UP
			_dust.restart()
			_dust.emitting = true
			_play(&"place")
			board.queue_free()
			_falling.remove_at(index)


func _tick_swing(delta: float) -> void:
	_swing += delta
	if hold_swing and _struck:
		_swing = SWING_SEC
	if not _struck and _swing >= SWING_SEC:
		_struck = true
		if not mirror:
			_strike(_swing_nail)          # a mirror's blow lands when the host says so
	if _swing >= SWING_SEC + SWING_BACK_SEC:
		_swing = -1.0
		_hammer.visible = false
		return
	if _swing_nail < 0 or _swing_nail >= _nails.size():
		return
	# Cocked back off the wall, down onto the head, and back.
	var back: float = 1.0 - _swing / SWING_SEC if _swing < SWING_SEC else smoothstep(0.0, 1.0, (_swing - SWING_SEC) / SWING_BACK_SEC) * 0.8
	var head: Vector3 = _nails[_swing_nail].global_position
	# The handle runs from the grip, low and to the side of the nail (away from the board's end), up to the head.
	var side: float = -1.0 if _swing_nail == 0 else 1.0
	var along: Vector3 = (_right * side * 0.62 + Vector3.UP * 0.78).normalized()
	var grip: Vector3 = head + _inward * HAMMER_FACE - along * HAMMER_LENGTH
	# The mesh: handle along +x, the striking face towards +z (Godot); the swing turns round the grip.
	var rest: Basis = Basis(along, along.cross(_inward).normalized(), -_inward).orthonormalized()
	var turned: Basis = Basis(rest.y, deg_to_rad(SWING_DEG) * back) * rest
	_hammer.global_transform = Transform3D(turned, grip)


func _strike(nail: int) -> void:
	if _loose < 0 or nail < 0 or nail >= _nails.size() or _nail_blows[nail] >= BLOWS_PER_NAIL:
		return
	_nail_blows[nail] += 1
	_pushes = 0
	net_out.emit(&"strike", _state() + [nail], 0)
	_set_nail(nail)
	_show_blow(nail, _nail_blows[nail] >= BLOWS_PER_NAIL)
	if _nail_blows[0] >= BLOWS_PER_NAIL and _nail_blows[1] >= BLOWS_PER_NAIL:
		_hold_board()


## What one sees and hears of a blow.
func _show_blow(nail: int, home: bool) -> void:
	blows_total += 1
	_kick = KICK
	_dust.global_position = _nails[nail].global_position
	_dust.direction = _inward + Vector3.DOWN * 0.3
	_dust.restart()
	_dust.emitting = true
	_play(&"home" if home else (&"blow_1" if blows_total % 2 == 1 else &"blow_2"))
	blow.emit(home)


func _place_board() -> void:
	var index: int = boards_up
	var pivot: Node3D = Node3D.new()
	pivot.name = "Board_%d" % index
	add_child(pivot)
	var look: MeshInstance3D = _board_visual()
	if look != null:
		pivot.add_child(look)
	_boards.append(pivot)
	boards_up += 1
	_loose = index
	_nail_blows = PackedInt32Array([0, 0])
	_nails.clear()
	for side: int in range(2):
		var nail: Node3D = _make_nail()
		pivot.add_child(nail)
		_nails.append(nail)
		_set_nail(side)
	_place_left = PLACE_SEC
	_pushes = 0
	_push_left = maxf(_push_left, PUSH_GAP.x)        # a fresh board gets a moment before the first push
	_kick = KICK * 1.5
	_pose_loose()
	_play(&"place")
	board_placed.emit(index)


func _hold_board() -> void:
	var index: int = _loose
	_loose = -1
	_boards[index].global_transform = _board_pose(index, _tilts[index], 0.0)
	for nail: Node3D in _nails:
		(nail.get_child(1) as MeshInstance3D).scale = Vector3.ONE
		(nail.get_child(1) as MeshInstance3D).material_override = _nail_plain()
	_nails.clear()
	_hot_nail = -1
	if boards_up >= slots:
		active = false
		finished.emit()


## The loose board: askew by what its nails still lack, kicked off the wall by the last blow or push, and flying
## in from the room right after it was put up.
func _pose_loose() -> void:
	var lack: float = 1.0 - float(_nail_blows[0] + _nail_blows[1]) / float(2 * BLOWS_PER_NAIL)
	var tilt: float = _tilts[_loose] + LOOSE_TILT_DEG * lack * (1.0 if _loose % 2 == 0 else -1.0)
	var off: float = _kick * (0.5 + 0.5 * sin(_clock * 70.0)) + 0.012 * lack + 0.22 * _place_left / PLACE_SEC
	_boards[_loose].global_transform = _board_pose(_loose, tilt, off)


func _board_pose(index: int, tilt_deg: float, off_wall: float) -> Transform3D:
	var pose: Basis = Basis(_right, Vector3.UP, _right.cross(Vector3.UP)).rotated(_inward, deg_to_rad(tilt_deg))
	return Transform3D(pose,_slot_centre(index) + _inward * (BOARD_OFF_WALL + off_wall))


func _slot_centre(index: int) -> Vector3:
	var pitch: float = (_height - _bottom_clear) / float(slots)
	return _centre + Vector3.UP * (-_height * 0.5 + _bottom_clear + pitch * (float(index) + 0.5))


func _board_visual() -> MeshInstance3D:
	var look: MeshInstance3D = _room.make_prop_visual(BOARD_MESH)
	if look != null:
		look.scale = Vector3(_length / BOARD_SIZE.x, 1.0, 1.0)
	return look


## A nail in the board's own frame: the shank, then the head (child 1), which the crosshair aims at.
func _make_nail() -> Node3D:
	var nail: Node3D = Node3D.new()
	var shank_mesh: CylinderMesh = CylinderMesh.new()
	shank_mesh.top_radius = NAIL_SHANK_RADIUS
	shank_mesh.bottom_radius = NAIL_SHANK_RADIUS
	shank_mesh.height = 0.05
	shank_mesh.radial_segments = 6
	var shank: MeshInstance3D = MeshInstance3D.new()
	shank.mesh = shank_mesh
	shank.material_override = _nail_plain()
	shank.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	shank.position = Vector3(0.0, 0.0, -0.025)
	nail.add_child(shank)
	var head_mesh: CylinderMesh = CylinderMesh.new()
	head_mesh.top_radius = NAIL_HEAD_RADIUS
	head_mesh.bottom_radius = NAIL_HEAD_RADIUS
	head_mesh.height = NAIL_HEAD_HEIGHT
	head_mesh.radial_segments = 10
	var head: MeshInstance3D = MeshInstance3D.new()
	head.mesh = head_mesh
	head.material_override = _nail_glow
	head.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	nail.add_child(head)
	return nail


func _nail_plain() -> StandardMaterial3D:
	var plain: StandardMaterial3D = StandardMaterial3D.new()
	plain.albedo_color = Color(0.55, 0.56, 0.60)
	plain.metallic = 0.2
	plain.roughness = 0.5
	return plain


## Puts a nail where its blows left it: in the board's frame, its head `NAIL_OUT` above the board's room side.
## The board's local +z looks into the room.
func _set_nail(side: int) -> void:
	var x: float = (_length * 0.5 - NAIL_FROM_END) * (-1.0 if side == 0 else 1.0)
	var out: float = NAIL_OUT[_nail_blows[side]] + BOARD_SIZE.z * 0.5 + 0.002
	_nails[side].position = Vector3(x, 0.0, out)


## Where the view meets the plane the nail heads lie in, or null when it looks away from the wall.
func _on_plane(origin: Vector3, direction: Vector3) -> Variant:
	var plane_point: Vector3 = _centre + _inward * (BOARD_OFF_WALL + BOARD_SIZE.z * 0.5 + 0.01)
	var towards: float = direction.dot(-_inward)
	if towards < 0.05:
		return null
	var distance: float = (origin - plane_point).dot(_inward) / towards
	if distance < 0.0 or distance > 2.6:
		return null
	return origin + direction * distance


func _nail_near(point: Vector3) -> int:
	var best: int = -1
	var best_far: float = AIM_RADIUS
	for index: int in range(_nails.size()):
		if _nail_blows[index] >= BLOWS_PER_NAIL:
			continue
		var gap: Vector3 = _nails[index].global_position - point
		gap -= _inward * gap.dot(_inward)
		if gap.length() < best_far:
			best_far = gap.length()
			best = index
	return best


func _in_window(point: Vector3) -> bool:
	var from_centre: Vector3 = point - _centre
	return absf(from_centre.dot(_right)) < _length * 0.5 + 0.1 and absf(from_centre.y) < _height * 0.5 + 0.2


func _burst(burst_name: String, amount: int, lifetime: float, speed: Vector2, size: float, color: Color) -> CPUParticles3D:
	var burst: CPUParticles3D = CPUParticles3D.new()
	burst.name = burst_name
	burst.amount = amount
	burst.lifetime = lifetime
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.emitting = false
	burst.spread = 55.0
	burst.initial_velocity_min = speed.x
	burst.initial_velocity_max = speed.y
	burst.gravity = Vector3(0.0, -6.0, 0.0)
	burst.scale_amount_min = 0.5
	burst.scale_amount_max = 1.3
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(size, size)
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.albedo_color = color
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	quad.material = look
	burst.mesh = quad
	add_child(burst)
	return burst


func _play(sound: StringName) -> void:
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1
	if _speaker != null:
		_speaker.stream = SOUNDS[sound]
		_speaker.pitch_scale = _rng.randf_range(0.95, 1.06)
		_speaker.play()
