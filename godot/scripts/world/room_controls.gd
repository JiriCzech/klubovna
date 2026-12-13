class_name RoomControls
extends Node3D
## The room's controls as the game shows them: the wall switch's two rockers (the pendant lamp, the fairy lights),
## the floor lamp's pull cord, the three sockets with their plugs (gramophone, floor lamp, neon), the chest's
## drawers with the dusty record in the bottom one, and the gramophone (a station, `RecordPlayer`).
##
## It builds the zones a participant aims at, offers what using them means (`options`) and follows
## `ClubhouseState`'s signals: the lights, the moving parts and their sounds. The rules stay in the state.

## Verbs, the same names as the game's VERB_* (the game shows and runs them).
const VERB_INTERACT: StringName = &"interact"
const VERB_INFO: StringName = &"info"
const DRAWER_SEC: float = 0.45
const PULL_SEC: float = 0.12
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"light_switch": preload("res://assets/sounds/light_switch.wav"),
	&"pull_cord": preload("res://assets/sounds/pull_cord.wav"),
	&"plug_in": preload("res://assets/sounds/plug_in.wav"),
	&"plug_out": preload("res://assets/sounds/plug_out.wav"),
	&"drawer_open": preload("res://assets/sounds/drawer_open.wav"),
	&"drawer_close": preload("res://assets/sounds/drawer_close.wav"),
	&"neon_on": preload("res://assets/sounds/neon_on.wav"),
	&"sleeve_slide": preload("res://assets/sounds/sleeve_slide.wav"),
}
## What a socket feeds, in the accusative ("Zapojit gramofon").
const DEVICE_NAMES: Dictionary[String, String] = {"gramophone": "gramofon", "floor_lamp": "stojací lampu", "neon": "neon", "arcade": "automat"}
const DRAWER_NAMES: PackedStringArray = ["horní", "prostřední", "spodní"]
const LIGHT_NAMES: Dictionary[String, String] = {"pendant": "lampu nad stolem", "fairy": "světýlka"}

var record_player: RecordPlayer = null
## How often each sound has played (tests).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _state: ClubhouseState = null
var _devices: RoomDevices = null
var _drawer_zones: Array[InteractZone] = []
var _drawer_heights: Array[float] = []
var _dusty_zone: InteractZone = null
var _zone_points: Dictionary[String, Array] = {}      # "kind:id" -> [aim point, direction to stand]
var _enter_gramophone: Callable = Callable()
var _neon_target: bool = true        # whether the neon is meant to be lit (what its last flicker or fade went to)


## `enter_gramophone` steps the local player up to the gramophone (the game's station focus).
func setup(room: ClubhouseRoom, state: ClubhouseState, zones: Node3D, enter_gramophone: Callable) -> void:
	_room = room
	_state = state
	_devices = room.devices
	_enter_gramophone = enter_gramophone
	_neon_target = state.light_on("neon")
	if _devices == null:
		return
	_build_switch_zones(zones)
	_build_lamp_zone(zones)
	_build_socket_zones(zones)
	_build_drawer_zones(zones)
	if room.data.has("turntable"):
		record_player = RecordPlayer.new()
		record_player.name = "RecordPlayer"
		add_child(record_player)
		record_player.setup(room, state.turntable)
		var frame: Transform3D = ClubhouseRoom.transform_from(room.data["anchors"]["turntable"])
		var box: Vector3 = Vector3(0.95, 0.36, 0.44)
		var centre: Transform3D = frame * Transform3D(Basis.IDENTITY, Vector3(-0.20, 0.18, 0.0))
		zones.add_child(InteractZone.create(InteractZone.KIND_GRAMOPHONE, "", box, centre))
		_zone_points["gramophone:"] = [frame * Vector3(-0.05, 0.12, 0.0), frame.basis.z]
	state.switch_changed.connect(_on_switch_changed)
	state.plug_changed.connect(_on_plug_changed)
	state.power_changed.connect(_on_power_changed)
	state.drawer_changed.connect(_on_drawer_changed)
	state.dusty_record_taken.connect(_on_dusty_record_taken)


## What using a zone of these kinds means for participant `who` (empty for other kinds). `local`: the participant
## is the player at this machine (only they can step up to the gramophone).
func options(zone: InteractZone, who: int, local: bool) -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = {}
	match zone.kind:
		InteractZone.KIND_LIGHT_SWITCH:
			var on: bool = _state.switches[zone.id]
			out[VERB_INTERACT] = {"text": ("Zhasnout %s" if on else "Rozsvítit %s") % LIGHT_NAMES[zone.id],
					"run": func() -> void: _state.request_toggle_switch(who, zone.id)}
		InteractZone.KIND_FLOOR_LAMP:
			if _state.plugs["floor_lamp"]:
				out[VERB_INTERACT] = {"text": "Zhasnout stojací lampu" if _state.switches["floor_lamp"] else "Rozsvítit stojací lampu",
						"run": func() -> void: _state.request_toggle_switch(who, "floor_lamp")}
			else:
				out[VERB_INTERACT] = {"text": "Zatáhnout za šňůrku", "run": func() -> void: _state.request_toggle_switch(who, "floor_lamp")}
				out[VERB_INFO] = {"text": "Lampa není zapojená"}
		InteractZone.KIND_SOCKET:
			out[VERB_INTERACT] = {"text": ("Odpojit %s" if _state.plugs[zone.id] else "Zapojit %s") % DEVICE_NAMES[zone.id],
					"run": func() -> void: _state.request_toggle_plug(who, zone.id)}
		InteractZone.KIND_DRAWER:
			var index: int = int(zone.id)
			out[VERB_INTERACT] = {"text": ("Zavřít %s šuplík" if _state.drawers[index] else "Otevřít %s šuplík") % DRAWER_NAMES[index],
					"run": func() -> void: _state.request_toggle_drawer(who, index)}
		InteractZone.KIND_DUSTY_RECORD:
			if _state.can_take_dusty_record():
				out[VERB_INTERACT] = {"text": "Vzít starou desku", "run": func() -> void: _state.request_take_dusty_record(who)}
		InteractZone.KIND_GRAMOPHONE:
			if local and record_player != null:
				out[VERB_INTERACT] = {"text": "Ke gramofonu", "run": _enter_gramophone}
				if _state.turntable.playing():
					out[VERB_INFO] = {"text": "Hraje: %s" % VinylRecords.track(_state.turntable.on_platter, _state.turntable.platter_side())}
	return out


## Where to aim at a zone and from which side to stand (tests): [point, direction from the point to the viewer].
func zone_aim(kind: StringName, id: String = "") -> Array:
	if kind == InteractZone.KIND_DUSTY_RECORD and _dusty_zone != null:
		return [_dusty_zone.global_position, _devices.pose("drawer_%d" % ClubhouseState.DUSTY_DRAWER, "closed").basis.z]
	if kind == InteractZone.KIND_DRAWER:
		var drawer: InteractZone = _drawer_zones[int(id)]
		return [drawer.global_position, drawer.global_transform.basis.z]
	return _zone_points.get("%s:%s" % [kind, id], [])


func _build_switch_zones(zones: Node3D) -> void:
	var info: Dictionary = _room.data.get("light_switch", {})
	if info.is_empty():
		return
	var normal: Vector3 = ClubhouseRoom._vec(info["normal"])
	var facing: Basis = Basis(Vector3.UP, atan2(normal.x, normal.z))
	for light_id: String in ["pendant", "fairy"]:
		var part_id: String = "switch_" + light_id
		if not _devices.has_part(part_id):
			continue
		var centre: Vector3 = _devices.part_center(part_id)
		zones.add_child(InteractZone.create(InteractZone.KIND_LIGHT_SWITCH, light_id, Vector3(0.05, 0.11, 0.10),
				Transform3D(facing, centre + normal * 0.04)))
		_zone_points["light_switch:" + light_id] = [centre, normal]
		_devices.set_state(part_id, "on" if _state.switches[light_id] else "off", 0.0)


func _build_lamp_zone(zones: Node3D) -> void:
	var info: Dictionary = _room.data.get("floor_lamp", {})
	if info.is_empty() or not _devices.has_part("pull_cord"):
		return
	var base: Vector3 = ClubhouseRoom._vec(info["position"])
	var height: float = float(info["height"])
	# The shade (radius 0.20, 0.27 tall) and the cord hanging from its rim: aiming at either pulls the cord. Each
	# zone stays tight round its part, so neither covers the lamp's socket on the wall behind and below.
	zones.add_child(InteractZone.create(InteractZone.KIND_FLOOR_LAMP, "shade", Vector3(0.42, 0.29, 0.42),
			Transform3D(Basis.IDENTITY, base + Vector3.UP * (height - 0.135))))
	var cord: Vector3 = _devices.part_center("pull_cord")
	zones.add_child(InteractZone.create(InteractZone.KIND_FLOOR_LAMP, "cord", Vector3(0.08, 0.26, 0.08), Transform3D(Basis.IDENTITY, cord)))
	var to_room: Vector3 = Vector3(-base.x, 0.0, -base.z).normalized()
	_zone_points["floor_lamp:"] = [cord, to_room]


func _build_socket_zones(zones: Node3D) -> void:
	for socket: Dictionary in _room.data.get("sockets", []):
		var socket_id: String = String(socket["id"])
		if not _state.plugs.has(socket_id):
			continue
		var plug_in: Transform3D = _devices.pose(String(socket["plug"]), "in")
		var normal: Vector3 = plug_in.basis.z.normalized()
		var centre: Vector3 = ClubhouseRoom._vec(socket["center"])
		zones.add_child(InteractZone.create(InteractZone.KIND_SOCKET, socket_id, Vector3(0.13, 0.13, 0.12),
				Transform3D(Basis(Vector3.UP, atan2(normal.x, normal.z)), centre + normal * 0.04)))
		_zone_points["socket:" + socket_id] = [centre, normal]
		_devices.set_plug(socket_id, _state.plugs[socket_id], 0.0)


func _build_drawer_zones(zones: Node3D) -> void:
	var komoda: Dictionary = _room.data.get("komoda", {})
	var fronts: Array = komoda.get("drawer_fronts", [])
	for index: int in range(fronts.size()):
		var part_id: String = "drawer_%d" % index
		if not _devices.has_part(part_id):
			continue
		var height: float = float(fronts[index][1]) - float(fronts[index][0])
		var zone: InteractZone = InteractZone.create(InteractZone.KIND_DRAWER, str(index), Vector3(1.12, height * 0.92, 0.10),
				_drawer_zone_transform(index, false, height))
		zones.add_child(zone)
		_drawer_zones.append(zone)
		_drawer_heights.append(height)
	var anchor: Array = _room.data.get("anchors", {}).get("dusty_record", [])
	if not anchor.is_empty() and _devices.has_part("drawer_%d" % ClubhouseState.DUSTY_DRAWER):
		_dusty_zone = InteractZone.create(InteractZone.KIND_DUSTY_RECORD, "", Vector3(0.34, 0.08, 0.34), Transform3D.IDENTITY)
		zones.add_child(_dusty_zone)
		_update_dusty_zone()


## A drawer's zone over its front (the drawer's frame: origin at the front's lower edge, +z out of the chest).
func _drawer_zone_transform(index: int, open: bool, height: float) -> Transform3D:
	var pose: Transform3D = _devices.pose("drawer_%d" % index, "open" if open else "closed")
	return pose * Transform3D(Basis.IDENTITY, Vector3(0.0, height * 0.5, 0.03))


## The dusty record's zone lies over it in the open bottom drawer; with the drawer shut or the record taken it
## takes no aim.
func _update_dusty_zone() -> void:
	if _dusty_zone == null:
		return
	var drawer_id: String = "drawer_%d" % ClubhouseState.DUSTY_DRAWER
	var anchor: Transform3D = ClubhouseRoom.transform_from(_room.data["anchors"]["dusty_record"])
	var in_drawer: Transform3D = _devices.pose(drawer_id, "closed").affine_inverse() * anchor
	_dusty_zone.transform = Transform3D(Basis.IDENTITY, (_devices.pose(drawer_id, "open") * in_drawer).origin + Vector3.UP * 0.03)
	var active: bool = _state.can_take_dusty_record()
	_dusty_zone.collision_layer = ClubhouseRoom.PHYSICS_INTERACT if active else 0


func _on_switch_changed(switch_id: String, on: bool) -> void:
	if switch_id == "floor_lamp":
		_devices.set_state("pull_cord", "pulled", PULL_SEC)
		get_tree().create_timer(PULL_SEC * 1.5).timeout.connect(func() -> void: _devices.set_state("pull_cord", "rest", PULL_SEC))
		_play(&"pull_cord", _devices.part_center("pull_cord"))
	else:
		_devices.set_state("switch_" + switch_id, "on" if on else "off", 0.06)
		_play(&"light_switch", _devices.part_center("switch_" + switch_id))
	_room.switch_light(switch_id, _state.light_on(switch_id))
	if switch_id == ClubhouseState.NEON_SWITCH:
		_follow_neon()


## The mains went off or came back: every light follows at once (the rockers and the plugs stay as they are).
func _on_power_changed(_on: bool) -> void:
	for light_id: String in ["pendant", "fairy", "floor_lamp", "arcade"]:
		_room.switch_light(light_id, _state.light_on(light_id))
	_follow_neon()


func _on_plug_changed(socket_id: String, plugged: bool) -> void:
	_devices.set_plug(socket_id, plugged)
	var aim: Array = _zone_points.get("socket:" + socket_id, [])
	if not aim.is_empty():
		_play(&"plug_in" if plugged else &"plug_out", aim[0])
	if socket_id == "neon":
		_follow_neon()
	elif socket_id == "floor_lamp" or socket_id == "arcade":
		_room.switch_light(socket_id, _state.light_on(socket_id))


## The neon follows its plug and its wall-switch rocker: it flickers on (with its sound) or goes out, once per change.
func _follow_neon() -> void:
	var on: bool = _state.light_on("neon")
	if on == _neon_target:
		return
	_neon_target = on
	_room.switch_light("neon", on)
	if on:
		var aim: Array = _zone_points.get("socket:neon", [])
		var neon: Dictionary = _room.data.get("neon", {})
		_play(&"neon_on", ClubhouseRoom._vec(neon.get("center", aim[0] if not aim.is_empty() else [0.0, 2.0, 0.0])))


func _on_drawer_changed(index: int, open: bool) -> void:
	_devices.set_state("drawer_%d" % index, "open" if open else "closed", DRAWER_SEC)
	if index < _drawer_zones.size():
		_drawer_zones[index].transform = _drawer_zone_transform(index, open, _drawer_heights[index])
	_play(&"drawer_open" if open else &"drawer_close", _devices.part_center("drawer_%d" % index))
	_update_dusty_zone()


func _on_dusty_record_taken(_participant: int) -> void:
	if record_player != null:
		record_player.add_dusty_record()
	_update_dusty_zone()
	if _dusty_zone != null:
		_play(&"sleeve_slide", _dusty_zone.global_position)


func _play(sound: StringName, at: Vector3) -> void:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.name = "Sound"
	player.unit_size = 1.5
	player.stream = SOUNDS[sound]
	add_child(player)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1
