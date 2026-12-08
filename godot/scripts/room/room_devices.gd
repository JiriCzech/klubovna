class_name RoomDevices
extends Node3D
## The room's moving parts: the chest's drawers, the turntable's platter, arm, lid and buttons, the wall switch's
## rockers, the plugs with their cables and the floor lamp's pull cord. Each is a prop mesh of the room build with
## named poses (room.json "devices": {id, mesh, states {name: 12 numbers}}). `set_state` moves a part to a pose
## (eased); `set_part_transform` places it freely (the arm's swing, the platter's turn).
##
## A plug's cable (the riser, a tube 1 m long) runs from the floor under its socket to the plug: straight up while
## the plug is in, a short piece along the floor to the plug lying there, and it stays on the plug in between.

const DEFAULT_SECONDS: float = 0.22

var _room: ClubhouseRoom = null
var _parts: Dictionary[String, MeshInstance3D] = {}
var _poses: Dictionary[String, Dictionary] = {}       # id -> {state: Transform3D}
var _current: Dictionary[String, String] = {}
var _tweens: Dictionary[String, Tween] = {}
var _risers: Dictionary[String, Dictionary] = {}      # socket id -> {riser, plug, floor: Vector3, end: Vector3}
## Where the cable leaves a plug, in the plug's own space (room.json "plug_cable").
var _plug_cable: Vector3 = Vector3(0.0, -0.035, 0.025)


func setup(room: ClubhouseRoom) -> void:
	_room = room
	for device: Dictionary in room.data.get("devices", []):
		var id: String = String(device["id"])
		var visual: MeshInstance3D = room.make_prop_visual(String(device["mesh"]))
		if visual == null:
			continue
		visual.name = id
		add_child(visual)
		_parts[id] = visual
		var states: Dictionary = {}
		var first: String = ""
		for state: String in (device["states"] as Dictionary):
			states[state] = ClubhouseRoom.transform_from(device["states"][state])
			if first.is_empty():
				first = state
		_poses[id] = states
		_current[id] = first
		visual.transform = states[first]
	if room.data.has("plug_cable"):
		_plug_cable = ClubhouseRoom._vec(room.data["plug_cable"])
	for socket: Dictionary in room.data.get("sockets", []):
		var riser: String = String(socket.get("riser", ""))
		var plug: String = String(socket.get("plug", ""))
		if _parts.has(riser) and _parts.has(plug):
			_risers[String(socket["id"])] = {"riser": riser, "plug": plug, "floor": pose(riser, "rest").origin, "end": Vector3.INF}
	_update_risers()


func _process(_delta: float) -> void:
	_update_risers()


## Each plug's cable from its floor point to the plug, wherever the plug is now.
func _update_risers() -> void:
	for info: Dictionary in _risers.values():
		var end: Vector3 = plug_cable_end(String(info["plug"]))
		var last: Vector3 = info["end"]
		if end.is_equal_approx(last):
			continue
		var floor_point: Vector3 = info["floor"]
		info["end"] = end
		_parts[String(info["riser"])].transform = _cable_between(floor_point, end)


## Where the cable leaves the plug `id` (room coordinates).
func plug_cable_end(id: String) -> Vector3:
	return _parts[id].transform * _plug_cable if _parts.has(id) else Vector3.ZERO


## The top end of a plug's cable (room coordinates): the riser's mesh is 1 m long along its own +y.
func riser_end(id: String) -> Vector3:
	return _parts[id].transform * Vector3.UP if _parts.has(id) else Vector3.ZERO


func has_part(id: String) -> bool:
	return _parts.has(id)


func part(id: String) -> MeshInstance3D:
	return _parts.get(id)


func part_ids() -> PackedStringArray:
	return PackedStringArray(_parts.keys())


func states_of(id: String) -> PackedStringArray:
	return PackedStringArray((_poses.get(id, {}) as Dictionary).keys())


func pose(id: String, state: String) -> Transform3D:
	return (_poses.get(id, {}) as Dictionary).get(state, Transform3D.IDENTITY)


func state_of(id: String) -> String:
	return _current.get(id, "")


## Moves the part to its pose `state` over `seconds` (0 = at once).
func set_state(id: String, state: String, seconds: float = DEFAULT_SECONDS) -> void:
	if not _parts.has(id) or not (_poses[id] as Dictionary).has(state):
		push_warning("RoomDevices: no pose '%s' of '%s'." % [state, id])
		return
	_current[id] = state
	var visual: MeshInstance3D = _parts[id]
	var goal: Transform3D = _poses[id][state]
	if _tweens.has(id) and _tweens[id].is_valid():
		_tweens[id].kill()
	if seconds <= 0.0 or not is_inside_tree():
		visual.transform = goal
		return
	var start: Transform3D = visual.transform
	var tween: Tween = create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(func(t: float) -> void: visual.transform = start.interpolate_with(goal, t), 0.0, 1.0, seconds)
	_tweens[id] = tween


## Places the part freely (in room coordinates); its named state stays as it was.
func set_part_transform(id: String, xf: Transform3D) -> void:
	if _parts.has(id):
		if _tweens.has(id) and _tweens[id].is_valid():
			_tweens[id].kill()
		_parts[id].transform = xf


func part_transform(id: String) -> Transform3D:
	return _parts[id].transform if _parts.has(id) else Transform3D.IDENTITY


## A plug in its socket (`plugged`) or lying on the floor below it; its cable follows it.
func set_plug(socket_id: String, plugged: bool, seconds: float = DEFAULT_SECONDS) -> void:
	if not _risers.has(socket_id):
		return
	set_state(String(_risers[socket_id]["plug"]), "in" if plugged else "out", seconds)
	_update_risers()


## The point in the part's local space at the middle of its mesh (where a zone or a hit test should aim).
func part_center(id: String) -> Vector3:
	if not _parts.has(id):
		return Vector3.ZERO
	var visual: MeshInstance3D = _parts[id]
	return visual.transform * visual.mesh.get_aabb().get_center()


## Whether the ray (room coordinates) hits the part's mesh box; returns the distance along the ray or -1.
func ray_hit(id: String, origin: Vector3, direction: Vector3, grow: float = 0.0) -> float:
	if not _parts.has(id) or not _parts[id].visible:
		return -1.0
	var visual: MeshInstance3D = _parts[id]
	var inverse: Transform3D = visual.global_transform.affine_inverse()
	var local_origin: Vector3 = inverse * origin
	var local_direction: Vector3 = inverse.basis * direction
	var box: AABB = visual.mesh.get_aabb().grow(grow)
	var hit: Variant = box.intersects_ray(local_origin, local_direction)
	if hit == null:
		return -1.0
	return (visual.global_transform * (hit as Vector3)).distance_to(origin)


## The frame that lays a tube 1 m long along its own +y from `from` to `to`.
static func _cable_between(from: Vector3, to: Vector3) -> Transform3D:
	var along: Vector3 = to - from
	if along.length() < 0.001:
		along = Vector3.UP * 0.001
	var up: Vector3 = along.normalized()
	var side: Vector3 = up.cross(Vector3.RIGHT)
	if side.length() < 0.1:
		side = up.cross(Vector3.FORWARD)
	side = side.normalized()
	return Transform3D(Basis(side, along, side.cross(up)), from)
