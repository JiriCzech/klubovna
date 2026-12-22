class_name NetProps
extends RefCounted
## Where the loose things are, from the host to the others: only those that move, and a moment longer, so that the
## place where a thing came to rest gets through even when a packet is lost.

const ENTRY_BYTES: int = 21
## Things sent in one packet at most, so that it fits into one datagram.
const MAX_ENTRIES: int = 55
const LINGER_SEC: float = 0.7

var _names: PackedStringArray = PackedStringArray()
var _bodies: Dictionary[String, RigidBody3D] = {}
var _until: Dictionary[String, int] = {}          # name -> msec until which it is sent
var _last: Dictionary[String, Transform3D] = {}


## The same things in the same order on every computer; a thing's place in the order is its number.
func add(thing: String, body: RigidBody3D) -> void:
	if not _names.has(thing):
		_names.append(thing)
	_bodies[thing] = body


## The body of a thing, or null when it is gone (broken, burnt).
func _body(thing: String) -> RigidBody3D:
	if not _bodies.has(thing):
		return null
	if not is_instance_valid(_bodies[thing]):
		_bodies.erase(thing)
		return null
	return _bodies[thing] if _bodies[thing].is_inside_tree() else null


## Everything goes out once more (somebody has just come).
func send_all() -> void:
	for thing: String in _bodies:
		_until[thing] = Time.get_ticks_msec() + int(LINGER_SEC * 1000.0)


func pack() -> PackedByteArray:
	var now: int = Time.get_ticks_msec()
	var out: PackedByteArray = PackedByteArray()
	var count: int = 0
	for index: int in _names.size():
		var thing: String = _names[index]
		var body: RigidBody3D = _body(thing)
		if body == null:
			continue
		var at: Transform3D = body.global_transform
		if not _last.has(thing) or not (_last[thing] as Transform3D).is_equal_approx(at):
			_until[thing] = now + int(LINGER_SEC * 1000.0)
			_last[thing] = at
		if int(_until.get(thing, 0)) < now or count >= MAX_ENTRIES:
			continue
		count += 1
		var from: int = out.size()
		out.resize(from + ENTRY_BYTES)
		out.encode_u8(from, index)
		out.encode_float(from + 1, at.origin.x)
		out.encode_float(from + 5, at.origin.y)
		out.encode_float(from + 9, at.origin.z)
		var turn: Quaternion = at.basis.get_rotation_quaternion()
		out.encode_half(from + 13, turn.x)
		out.encode_half(from + 15, turn.y)
		out.encode_half(from + 17, turn.z)
		out.encode_half(from + 19, turn.w)
	return out


## On a joined player's computer. What the own player carries (`PropBody.is_carried`) stays in their hands.
func show(data: PackedByteArray) -> void:
	for entry: int in floori(float(data.size()) / ENTRY_BYTES):
		var from: int = entry * ENTRY_BYTES
		var index: int = data.decode_u8(from)
		if index >= _names.size():
			continue
		var body: RigidBody3D = _body(_names[index])
		if body == null:
			continue
		var turn: Quaternion = Quaternion(data.decode_half(from + 13), data.decode_half(from + 15), data.decode_half(from + 17),
				data.decode_half(from + 19)).normalized()
		var to: Transform3D = Transform3D(Basis(turn), Vector3(data.decode_float(from + 1), data.decode_float(from + 5), data.decode_float(from + 9)))
		var prop: PropBody = body as PropBody
		if prop == null:
			body.global_transform = body.global_transform.interpolate_with(to, 0.5)
		elif not prop.is_carried():
			prop.follow(to)
