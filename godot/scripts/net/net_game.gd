class_name NetGame
extends Node
## The post office of a running network game: it carries what the parts of the game say (`net_out`) to the same parts
## on the other computers (`net_in`), and sends the positions about 20 times a second.
##
## The parts know nothing about the network (`multiplayer_contract.md`). The game scene makes this node only when
## `Net` is on; a solo game never has it.

## A player's pose came: [position, yaw, pitch, look at the table, flags].
signal pose_came(participant: int, pose: Array, at_once: bool)

const SEND_SEC: float = 0.05
const KIND_PART: StringName = &"part"
const KIND_POSE: StringName = &"pose"
const KIND_POSES: StringName = &"poses"
const KIND_STREAM: StringName = &"stream"
const POSE_BYTES: int = 20

## Makes this computer's own pose: () -> [position, yaw, pitch, look at the table, flags].
var own_pose: Callable = Callable()

var _parts: Dictionary[StringName, Object] = {}
var _over: Dictionary[StringName, bool] = {}            # parts that were put away: what still comes for them is late
var _waiting: Dictionary[StringName, Array] = {}         # part -> messages that came before the part was made
var _streams: Dictionary[StringName, Dictionary] = {}    # name -> {pack, show}
var _poses: Dictionary[int, PackedByteArray] = {}
var _left: float = 0.0


func _ready() -> void:
	Net.received.connect(_on_received)


func _exit_tree() -> void:
	close()


## This scene says and hears nothing more: it is going away, or another round is loading.
func close() -> void:
	Net.detach()
	set_process(false)
	for part_name: StringName in _parts.keys():
		remove_part(part_name)
	_streams.clear()


## Connects a part of the game with the same part on the other computers. `mirror` is set on a joined player's
## computer. Messages that came before the part existed reach it now.
func add_part(part_name: StringName, part: Object) -> void:
	_parts[part_name] = part
	_over.erase(part_name)
	part.set(&"mirror", Net.is_client())
	part.connect(&"net_out", _on_part_says.bind(part_name))
	for message: Array in _waiting.get(part_name, []):
		part.call(&"net_in", message[0], message[1], message[2])
	_waiting.erase(part_name)


## The part is over (a card game was put away); the next one of its name starts clean.
func remove_part(part_name: StringName) -> void:
	var part: Object = _parts.get(part_name)
	if part != null and is_instance_valid(part):
		part.disconnect(&"net_out", _on_part_says.bind(part_name))
	_parts.erase(part_name)
	_waiting.erase(part_name)
	_over[part_name] = true


## A stream from the host: `pack` () -> PackedByteArray (empty = nothing to send), `show` (PackedByteArray).
func add_stream(stream_name: StringName, pack: Callable, show: Callable) -> void:
	_streams[stream_name] = {"pack": pack, "show": show}


func _on_part_says(what: StringName, args: Array, except: int, part_name: StringName) -> void:
	if Net.is_host():
		Net.to_all(KIND_PART, [part_name, what, args], except)
	else:
		# The host must see the player where they are when it does what they ask for.
		if own_pose.is_valid():
			Net.to_host(KIND_POSE, [pack_pose(own_pose.call())])
		Net.to_host(KIND_PART, [part_name, what, args])


## Something for one player only.
func tell_player(participant: int, part_name: StringName, what: StringName, args: Array) -> void:
	Net.to_player(participant, KIND_PART, [part_name, what, args])


func _on_received(kind: StringName, from: int, data: Array) -> void:
	match kind:
		KIND_PART:
			var part_name: StringName = data[0]
			var part: Object = _parts.get(part_name)
			if _over.has(part_name):
				return
			if part == null or not is_instance_valid(part):
				if not _waiting.has(part_name):
					_waiting[part_name] = []
				_waiting[part_name].append([data[1], data[2], from])
				return
			part.call(&"net_in", data[1], data[2], from)
		KIND_POSE:
			_poses[from] = data[0]
			pose_came.emit(from, unpack_pose(data[0]), true)
		KIND_POSES:
			if Net.is_host():
				_poses[from] = data[0]
				pose_came.emit(from, unpack_pose(data[0]), false)
			else:
				var all: Dictionary = data[0]
				for participant: int in all:
					if participant != Net.my_id():
						pose_came.emit(participant, unpack_pose(all[participant]), false)
		KIND_STREAM:
			var stream: Dictionary = _streams.get(data[0], {})
			if not stream.is_empty() and Net.is_client():
				(stream["show"] as Callable).call(data[1])


func _physics_process(delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	_left = maxf(_left + SEND_SEC, 0.0)
	if own_pose.is_valid():
		var mine: PackedByteArray = pack_pose(own_pose.call())
		if Net.is_client():
			Net.to_host_fast(KIND_POSES, [mine])
		else:
			_poses[Net.my_id()] = mine
	if not Net.is_host():
		return
	Net.to_all_fast(KIND_POSES, [_poses])
	for stream_name: StringName in _streams:
		var bytes: PackedByteArray = (_streams[stream_name]["pack"] as Callable).call()
		if not bytes.is_empty():
			Net.to_all_fast(KIND_STREAM, [stream_name, bytes])


## A player is gone: their pose is not sent on any more.
func forget(participant: int) -> void:
	_poses.erase(participant)


static func pack_pose(pose: Array) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(POSE_BYTES)
	var at: Vector3 = pose[0]
	out.encode_float(0, at.x)
	out.encode_float(4, at.y)
	out.encode_float(8, at.z)
	out.encode_half(12, float(pose[1]))
	out.encode_half(14, float(pose[2]))
	out.encode_half(16, float(pose[3]))
	out.encode_u16(18, int(pose[4]))
	return out


static func unpack_pose(bytes: PackedByteArray) -> Array:
	return [Vector3(bytes.decode_float(0), bytes.decode_float(4), bytes.decode_float(8)), bytes.decode_half(12),
			bytes.decode_half(14), bytes.decode_half(16), bytes.decode_u16(18)]
