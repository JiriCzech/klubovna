class_name TeaView
extends Node3D
## Shows the tea things as `TeaState` has them, on every player's computer: the cabinet's door, the box of tea and its
## lid, the water from the tap, the kettle with its lid, steam and whistle, and the tea, the bag and the steam in every
## mug. It also makes their sounds. What a hand does at the worktop is `TeaStation`'s.

const DOOR: String = "tea_door"
const BOX: String = "tea_box"
const BOX_LID: String = "tea_box_lid"
const DOOR_SEC: float = 0.4
const BOX_SEC: float = 0.55
const BOX_FORWARD: float = 0.20
const LID_SEC: float = 0.3
const FLIGHT_SEC: float = 0.55
const FLIGHT_HEIGHT: float = 0.16
const BAGS_SHOWN: int = 4

## The kettle's inside in its own frame, its lid's place, and the tip of its spout.
const KETTLE_FLOOR: float = 0.012
const KETTLE_FULL: float = 0.088
const KETTLE_RADIUS: Vector2 = Vector2(0.074, 0.081)
const LID_AT: Vector3 = Vector3(0.0, 0.131, 0.0)
const LID_ASIDE: Vector3 = Vector3(0.655, 0.003, 0.42)         # beside the sink while the kettle is under the tap
const SPOUT: Vector3 = Vector3(0.150, 0.133, 0.0)
## A mug's inside in its own frame; the handle is on its +X, the tea bag's label hangs over the rim on +Z.
const MUG_FLOOR: float = 0.014
const MUG_RIM: float = 0.085
const MUG_FULL: float = 0.074
const MUG_RADIUS: Vector2 = Vector2(0.0325, 0.0345)
const BAG_IN_MUG: Vector3 = Vector3(0.0, 0.080, 0.030)
const BAG_LEAN: float = 0.76
const TAG_AT: Vector3 = Vector3(0.0, 0.085, 0.0375)
const WATER_COLOR: Color = Color(0.70, 0.80, 0.84)
const TEA_WEAK: Color = Color(0.80, 0.56, 0.26)
const TEA_GOOD: Color = Color(0.48, 0.19, 0.05)
const TEA_BITTER: Color = Color(0.17, 0.06, 0.02)
## The whistle calls loudly at first; left alone it sinks this much between these times (seconds of whistling).
const WHISTLE_CALLS: Vector2 = Vector2(18.0, 34.0)
const WHISTLE_SINKS_DB: float = 17.0
const LEVEL_UP: float = 1.6                                     # how fast the shown level follows (mugs per second)
const LEVEL_DOWN: float = 0.35
const LYING: float = 0.35                                       # less upright than this, what is in it runs out

const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"tap_turn": preload("res://assets/sounds/tea/tap_turn.wav"),
	&"kettle_put": preload("res://assets/sounds/tea/kettle_put.wav"),
	&"kettle_take": preload("res://assets/sounds/tea/kettle_take.wav"),
	&"mug_put": preload("res://assets/sounds/tea/mug_put.wav"),
	&"mug_break": preload("res://assets/sounds/tea/mug_break.wav"),
	&"kettle_clang": preload("res://assets/sounds/tea/kettle_clang.wav"),
	&"bag_in": preload("res://assets/sounds/tea/bag_in.wav"),
	&"bag_out": preload("res://assets/sounds/tea/bag_out.wav"),
	&"box_open": preload("res://assets/sounds/tea/box_open.wav"),
	&"box_put": preload("res://assets/sounds/tea/box_put.wav"),
	&"sip": preload("res://assets/sounds/tea/sip.wav"),
	&"spill": preload("res://assets/sounds/tea/spill.wav"),
	&"door_open": preload("res://assets/sounds/drawer_open.wav"),
	&"door_shut": preload("res://assets/sounds/drawer_close.wav"),
}
const TAP_LOOP: AudioStream = preload("res://assets/sounds/tea/tap_loop.wav")
const FILL_LOOP: AudioStream = preload("res://assets/sounds/tea/fill_loop.wav")
const SIMMER_LOOP: AudioStream = preload("res://assets/sounds/tea/simmer_loop.wav")
const WHISTLE_LOOP: AudioStream = preload("res://assets/sounds/tea/whistle_loop.wav")
## Steam: its white and its thickest alpha in the room's light, how faint a mug's steam is just before it stops, and
## over which distance it fades out before a surface.
const STEAM_WHITE: float = 1.0
const STEAM_ALPHA: float = 0.16
const STEAM_FAINT: float = 0.35
const STEAM_SOFT_EDGE: float = 0.035

## How often each sound was started (tests read it).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _devices: RoomDevices = null
var _state: ClubhouseState = null
var _tea: TeaState = null
var _frame: Transform3D = Transform3D.IDENTITY
var _bodies: Dictionary[String, PropBody] = {}
var _looks: Dictionary[String, Node3D] = {}
var _kettle: String = ""
var _kettle_water: MeshInstance3D = null
var _kettle_lid: MeshInstance3D = null
var _lid_aside: float = 0.0
var _kettle_steam: CPUParticles3D = null
var _cups: Dictionary[String, Dictionary] = {}                  # mug -> {tea, look, bag, tag, steam, level, hold}
var _stream: MeshInstance3D = null
var _tap_at: Vector3 = Vector3.ZERO
var _sink_floor: float = 0.0
var _saucer: Transform3D = Transform3D.IDENTITY
var _used: Array[MeshInstance3D] = []
var _flights: Array[Dictionary] = []
var _box_mix: float = 0.0
var _box_lid_mix: float = 0.0
var _was: Dictionary = {}
var _tap_sound: AudioStreamPlayer3D = null
var _fill_sound: AudioStreamPlayer3D = null
var _simmer: AudioStreamPlayer3D = null
var _whistle: AudioStreamPlayer3D = null
var _clock: float = 0.0
var _whistled: float = 0.0


func setup(room: ClubhouseRoom, state: ClubhouseState, props: Dictionary[String, PropBody]) -> void:
	_room = room
	_devices = room.devices
	_state = state
	_tea = state.tea
	var anchors: Dictionary = room.data["anchors"]
	_frame = ClubhouseRoom.transform_from(anchors["tea_counter"])
	_tap_at = ClubhouseRoom.transform_from(anchors["tea_tap"]).origin
	_sink_floor = ClubhouseRoom.transform_from(anchors["kettle_sink"]).origin.y
	_saucer = ClubhouseRoom.transform_from(anchors["tea_saucer"])
	TeaBoxLook.dress(_devices)
	for prop_id: String in props:
		var body: PropBody = props[prop_id]
		if body.kind == ClubhouseState.KIND_KETTLE or body.kind == ClubhouseState.KIND_MUG:
			_take_look(body)
			if body.kind == ClubhouseState.KIND_KETTLE:
				_kettle = prop_id
				_dress_kettle()
			else:
				_dress_mug(prop_id)
	_stream = MeshInstance3D.new()
	_stream.name = "TapWater"
	var jet: CylinderMesh = CylinderMesh.new()
	jet.top_radius = 0.0055
	jet.bottom_radius = 0.0040
	jet.height = 1.0
	jet.radial_segments = 8
	jet.rings = 0
	_stream.mesh = jet
	_stream.material_override = water_look()
	_stream.layers = ClubhouseRoom.LAYER_DYNAMIC
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stream.visible = false
	add_child(_stream)
	_tap_sound = _make_loop("TapSound", TAP_LOOP, 1.2)
	_tap_sound.position = Vector3(_tap_at.x, _sink_floor, _tap_at.z)
	_fill_sound = _make_loop("FillSound", FILL_LOOP, 1.2)
	_fill_sound.position = _tap_sound.position
	_simmer = _make_loop("Simmer", SIMMER_LOOP, 1.0)
	_whistle = _make_loop("Whistle", WHISTLE_LOOP, 3.5)
	_was = {"tap": _tea.tap_on, "door": _tea.door_open, "box": _tea.box_out, "lid": _tea.box_open, "used": _tea.bags_used}
	_box_mix = 1.0 if _tea.box_out else 0.0
	_box_lid_mix = 1.0 if _tea.box_open else 0.0
	_place_box()
	_state.tea_spilled.connect(func(prop_id: String) -> void:
		if _bodies.has(prop_id) and is_instance_valid(_bodies[prop_id]):
			play(&"spill", _bodies[prop_id].global_position))


## The node that carries what a tea thing looks like (its mesh, the water, the bag): the station moves it with the
## pointer while the thing is in the hand there.
func look_of(prop_id: String) -> Node3D:
	return _looks.get(prop_id)


func kettle_id() -> String:
	return _kettle


func mug_ids() -> Array[String]:
	return _cups.keys()


## The mug broke: its steam goes, and it is no mug of the worktop any more (its look goes with its body).
func forget(prop_id: String) -> void:
	if _cups.has(prop_id):
		(_cups[prop_id]["steam"] as CPUParticles3D).queue_free()
		_cups.erase(prop_id)
	_looks.erase(prop_id)
	_bodies.erase(prop_id)


## The tea in this mug goes down only after `seconds` (the sip gets to the mouth first).
func hold_level(mug: String, seconds: float) -> void:
	if _cups.has(mug):
		_cups[mug]["hold"] = seconds


func shown_level(mug: String) -> float:
	return float(_cups[mug]["level"]) if _cups.has(mug) else 0.0


static func water_look() -> StandardMaterial3D:
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.albedo_color = Color(0.80, 0.90, 0.96, 0.55)
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.roughness = 0.12
	look.emission_enabled = true
	look.emission = Color(0.30, 0.36, 0.40)
	look.emission_energy_multiplier = 0.12
	return look


static func tea_color(strength: float) -> Color:
	if strength < 0.35:
		return WATER_COLOR.lerp(TEA_WEAK, strength / 0.35)
	if strength < 1.0:
		return TEA_WEAK.lerp(TEA_GOOD, (strength - 0.35) / 0.65)
	return TEA_GOOD.lerp(TEA_BITTER, clampf(strength - 1.0, 0.0, 1.0))


func play(sound: StringName, at: Vector3, volume_db: float = 0.0) -> void:
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1
	var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	speaker.stream = SOUNDS[sound]
	speaker.unit_size = 1.6
	speaker.volume_db = volume_db
	speaker.pitch_scale = randf_range(0.96, 1.05)
	add_child(speaker)
	speaker.global_position = at
	speaker.finished.connect(speaker.queue_free)
	speaker.play()


func _process(delta: float) -> void:
	if _tea == null:
		return
	_clock += delta
	_follow_cabinet(delta)
	_follow_tap()
	_follow_kettle(delta)
	for mug: String in _cups:
		_follow_mug(mug, delta)
	_follow_used(delta)


func _physics_process(_delta: float) -> void:
	if _state == null or _state.mirror:
		return
	for prop_id: String in _bodies:
		var body: PropBody = _bodies[prop_id]
		if is_instance_valid(body) and not body.is_carried() and body.uprightness() < LYING:
			_state.report_spilled(prop_id)


# --------------------------------------------------------------------------------------------
# The cabinet and the box
# --------------------------------------------------------------------------------------------

func _follow_cabinet(delta: float) -> void:
	if _changed("door", _tea.door_open):
		_devices.set_state(DOOR, "open" if _tea.door_open else "closed", DOOR_SEC)
		play(&"door_open" if _tea.door_open else &"door_shut", _devices.part_center(DOOR), -6.0)
	if _changed("lid", _tea.box_open):
		play(&"box_open", _devices.part_center(BOX))
	if _changed("box", _tea.box_out):
		play(&"box_put", _devices.part_center(BOX), -4.0)
	var box_to: float = 1.0 if _tea.box_out else 0.0
	var lid_to: float = 1.0 if _tea.box_open else 0.0
	if _box_mix != box_to or _box_lid_mix != lid_to:
		_box_mix = move_toward(_box_mix, box_to, delta / BOX_SEC)
		_box_lid_mix = move_toward(_box_lid_mix, lid_to, delta / LID_SEC)
		_place_box()


func _place_box() -> void:
	var share: float = smoothstep(0.0, 1.0, _box_mix)
	var box: Transform3D = _devices.pose(BOX, "cabinet").interpolate_with(_devices.pose(BOX, "counter"), share)
	box.origin += _frame.basis.z * BOX_FORWARD * sin(PI * share)
	_devices.set_part_transform(BOX, box)
	_devices.set_part_transform(BOX_LID, box * _devices.pose(BOX_LID, "closed").interpolate_with(_devices.pose(BOX_LID, "open"),
			smoothstep(0.0, 1.0, _box_lid_mix)))


func _changed(what: String, now: Variant) -> bool:
	if _was[what] == now:
		return false
	_was[what] = now
	return true


# --------------------------------------------------------------------------------------------
# The tap and the kettle
# --------------------------------------------------------------------------------------------

func _follow_tap() -> void:
	if _changed("tap", _tea.tap_on):
		play(&"tap_turn", _tap_at)
	var into_kettle: bool = _tea.kettle_spot == TeaState.SPOT_SINK
	_stream.visible = _tea.tap_on
	_run_loop(_tap_sound, _tea.tap_on, -4.0 if not into_kettle else -14.0)
	_run_loop(_fill_sound, _tea.tap_on and into_kettle, -2.0, lerpf(0.75, 1.5, _tea.water * _tea.water))
	if not _tea.tap_on:
		return
	var bottom: float = _sink_floor + 0.004
	if into_kettle and _looks.has(_kettle):
		bottom = _looks[_kettle].global_position.y + lerpf(KETTLE_FLOOR, KETTLE_FULL, _tea.water)
	var length: float = maxf(_tap_at.y - bottom, 0.01)
	var shiver: float = 1.0 + 0.08 * sin(_clock * 31.0) + 0.05 * sin(_clock * 47.0)
	_stream.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3(shiver, length, shiver)), Vector3(_tap_at.x, bottom + length * 0.5, _tap_at.z))


func _follow_kettle(delta: float) -> void:
	if _kettle.is_empty() or not is_instance_valid(_looks[_kettle]):
		return
	var look: Node3D = _looks[_kettle]
	_kettle_water.visible = _tea.water > TeaState.EMPTY
	if _kettle_water.visible:
		_lay_surface(_kettle_water, look, lerpf(KETTLE_FLOOR, KETTLE_FULL, _tea.water), lerpf(KETTLE_RADIUS.x, KETTLE_RADIUS.y, _tea.water), KETTLE_FULL + 0.012)
	_lid_aside = move_toward(_lid_aside, 1.0 if _tea.kettle_spot == TeaState.SPOT_SINK else 0.0, delta / 0.35)
	var on: Transform3D = look.global_transform * Transform3D(Basis.IDENTITY, LID_AT)
	var boiling: float = smoothstep(0.93, 1.0, _tea.heat) if _tea.kettle_spot == TeaState.SPOT_STOVE and _tea.water > 0.0 else 0.0
	if boiling > 0.0:
		on = on.translated_local(Vector3.UP * 0.003 * boiling * absf(sin(_clock * 39.0) * sin(_clock * 11.0)))
		on = on.rotated_local(Vector3.RIGHT, 0.05 * boiling * sin(_clock * 43.0) * sin(_clock * 7.0))
	var share: float = smoothstep(0.0, 1.0, _lid_aside)
	var lid: Transform3D = on.interpolate_with(_frame * Transform3D(Basis.IDENTITY, LID_ASIDE), share) if share > 0.0 else on
	lid.origin += Vector3.UP * 0.10 * sin(PI * share)
	_kettle_lid.global_transform = lid
	_kettle_steam.global_position = look.global_transform * SPOUT
	_kettle_steam.emitting = _tea.heat > 0.72 and _tea.water > TeaState.EMPTY
	_kettle_steam.speed_scale = lerpf(0.6, 1.5, smoothstep(0.75, 1.0, _tea.heat))
	var warming: float = smoothstep(0.35, 0.95, _tea.heat) if _tea.kettle_spot == TeaState.SPOT_STOVE and _tea.water > 0.0 else 0.0
	_simmer.global_position = look.global_position
	_whistle.global_position = look.global_position
	_run_loop(_simmer, warming > 0.0, linear_to_db(maxf(warming, 0.001)) - 2.0, lerpf(0.8, 1.25, warming))
	_whistled = _whistled + delta if boiling > 0.02 else 0.0
	_run_loop(_whistle, boiling > 0.02, linear_to_db(maxf(boiling, 0.001)) - 7.0
			- WHISTLE_SINKS_DB * smoothstep(WHISTLE_CALLS.x, WHISTLE_CALLS.y, _whistled), lerpf(0.86, 1.0, boiling))


## Whether the kettle whistles now, as it is heard.
func is_whistling() -> bool:
	return _whistle != null and _whistle.playing


# --------------------------------------------------------------------------------------------
# The mugs
# --------------------------------------------------------------------------------------------

func _follow_mug(mug: String, delta: float) -> void:
	var cup: Dictionary = _cups[mug]
	var look: Node3D = _looks[mug]
	if not is_instance_valid(look):
		return
	var level: float = _tea.level(mug)
	cup["hold"] = maxf(float(cup["hold"]) - delta, 0.0)
	if level > float(cup["level"]) or float(cup["hold"]) <= 0.0:
		cup["level"] = move_toward(float(cup["level"]), level, delta * (LEVEL_UP if level > float(cup["level"]) else LEVEL_DOWN))
	var shown: float = cup["level"]
	var tea: MeshInstance3D = cup["tea"]
	tea.visible = shown > 0.01
	if tea.visible:
		_lay_surface(tea, look, lerpf(MUG_FLOOR, MUG_FULL, shown), lerpf(MUG_RADIUS.x, MUG_RADIUS.y, shown), MUG_RIM - 0.002)
		var wanted: Color = tea_color(_tea.strength(mug)) if level > 0.0 else (cup["look"] as StandardMaterial3D).albedo_color
		(cup["look"] as StandardMaterial3D).albedo_color = (cup["look"] as StandardMaterial3D).albedo_color.lerp(wanted, minf(delta * 4.0, 1.0))
	var bag: bool = _tea.has_bag(mug)
	if bag != (cup["bag"] as MeshInstance3D).visible:
		(cup["bag"] as MeshInstance3D).visible = bag
		(cup["tag"] as MeshInstance3D).visible = bag
		if bag:
			play(&"bag_in", look.global_position)
		elif _tea.bags_used > int(_was["used"]):
			_fly_bag(look.global_transform * BAG_IN_MUG)
	# Steam follows the drink's heat, not its level: cold tea gives none (play test with Eda, F10b).
	var steam: CPUParticles3D = cup["steam"]
	var steams: float = _tea.mug_steam(mug)
	steam.emitting = shown > 0.08 and steams > 0.02
	steam.color = Color(1.0, 1.0, 1.0, lerpf(STEAM_FAINT, 1.0, steams))
	steam.global_position = look.global_transform * Vector3(0.0, lerpf(MUG_FLOOR, MUG_FULL, shown) + 0.01, 0.0)


## A flat surface of water in a round vessel stays level when the vessel leans, as far as its rim lets it.
func _lay_surface(surface: MeshInstance3D, vessel: Node3D, height: float, radius: float, rim: float) -> void:
	var up: Vector3 = vessel.global_basis.orthonormalized().inverse() * Vector3.UP
	var side: Vector3 = Vector3(up.x, 0.0, up.z)
	var lean: float = 0.0
	if side.length() > 0.001:
		side = side.normalized()
		lean = minf(acos(clampf(up.y, -1.0, 1.0)), atan(maxf(rim - height, 0.0) / radius))
	var turn: Basis = Basis.IDENTITY
	if lean > 0.001:
		var stretch: float = 1.0 / cos(lean) - 1.0
		turn = Basis(Vector3.UP.cross(side), lean) * Basis(Vector3.RIGHT + side * side.x * stretch, Vector3.UP, Vector3.BACK + side * side.z * stretch)
	surface.transform = Transform3D(turn * Basis.from_scale(Vector3(radius, 1.0, radius)), Vector3(0.0, height, 0.0))


## The wet bag goes over to the saucer by the sink.
func _fly_bag(from: Vector3) -> void:
	play(&"bag_out", from)
	var bag: MeshInstance3D = _room.make_prop_visual("Room_Prop_TeaBag")
	add_child(bag)
	bag.global_position = from
	_flights.append({"node": bag, "from": bag.global_transform, "to": _used_place(_used.size() + _flights.size()), "time": 0.0})


func _used_place(index: int) -> Transform3D:
	var turn: Basis = Basis(Vector3.UP, 0.6 + 1.9 * index)
	return _saucer * Transform3D(turn * Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.010 + 0.007 * index, 0.0) + turn * Vector3(0.0, 0.0, 0.066))


func _follow_used(delta: float) -> void:
	_was["used"] = _tea.bags_used
	for flight: Dictionary in _flights.duplicate():
		flight["time"] = float(flight["time"]) + delta / FLIGHT_SEC
		var share: float = smoothstep(0.0, 1.0, minf(float(flight["time"]), 1.0))
		var at: Transform3D = (flight["from"] as Transform3D).interpolate_with(flight["to"], share)
		at.origin += Vector3.UP * FLIGHT_HEIGHT * sin(PI * share)
		(flight["node"] as MeshInstance3D).global_transform = at
		if float(flight["time"]) >= 1.0:
			_flights.erase(flight)
			_used.append(flight["node"])
	# Bags that came without a flight (a player who has just joined), and never more than fit on the saucer.
	while _used.size() + _flights.size() < mini(_tea.bags_used, BAGS_SHOWN):
		var bag: MeshInstance3D = _room.make_prop_visual("Room_Prop_TeaBag")
		add_child(bag)
		bag.global_transform = _used_place(_used.size())
		_used.append(bag)
	while _used.size() > BAGS_SHOWN:
		(_used.pop_back() as MeshInstance3D).queue_free()


# --------------------------------------------------------------------------------------------
# Building
# --------------------------------------------------------------------------------------------

func _take_look(body: PropBody) -> void:
	var look: Node3D = Node3D.new()
	look.name = "Look"
	body.add_child(look)
	for child: Node in body.get_children():
		if child is MeshInstance3D:
			child.reparent(look, false)
	_bodies[body.prop_id] = body
	_looks[body.prop_id] = look


func _dress_kettle() -> void:
	var look: Node3D = _looks[_kettle]
	_kettle_water = _make_surface(WATER_COLOR)
	look.add_child(_kettle_water)
	_kettle_lid = _room.make_prop_visual("Room_Prop_KettleLid")
	add_child(_kettle_lid)
	_kettle_steam = _make_steam(18, 0.9, 0.030, 0.34)
	add_child(_kettle_steam)


func _dress_mug(mug: String) -> void:
	var look: Node3D = _looks[mug]
	var tea: MeshInstance3D = _make_surface(WATER_COLOR)
	look.add_child(tea)
	var bag: MeshInstance3D = _room.make_prop_visual("Room_Prop_TeaBag")
	bag.transform = Transform3D(Basis(Vector3.RIGHT, BAG_LEAN), BAG_IN_MUG)
	bag.visible = false
	look.add_child(bag)
	var tag: MeshInstance3D = _room.make_prop_visual("Room_Prop_TeaTag")
	tag.position = TAG_AT
	tag.visible = false
	look.add_child(tag)
	var steam: CPUParticles3D = _make_steam(7, 1.4, 0.022, 0.10)
	add_child(steam)
	_cups[mug] = {"tea": tea, "look": tea.material_override, "bag": bag, "tag": tag, "steam": steam, "level": 0.0, "hold": 0.0}


func _make_surface(color: Color) -> MeshInstance3D:
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.0006
	disc.radial_segments = 28
	disc.rings = 0
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.albedo_color = color
	look.roughness = 0.08
	look.metallic_specular = 0.6
	var surface: MeshInstance3D = MeshInstance3D.new()
	surface.name = "Surface"
	surface.mesh = disc
	surface.material_override = look
	surface.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.visible = false
	return surface


func _make_steam(amount: int, life: float, size: float, speed: float) -> CPUParticles3D:
	var puff: GradientTexture2D = GradientTexture2D.new()
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.width = 32
	puff.height = 32
	var soft: Gradient = Gradient.new()
	soft.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	soft.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	puff.gradient = soft
	# The steam takes the room's light (unshaded, it glowed in the dark room) and fades out where it meets a card,
	# a hand or the table instead of being cut by it (play test with Eda, F10b).
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	look.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	look.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	look.roughness = 1.0
	look.disable_receive_shadows = true
	look.proximity_fade_enabled = true
	look.proximity_fade_distance = STEAM_SOFT_EDGE
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.vertex_color_use_as_albedo = true
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.albedo_texture = puff
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2.ONE * size * 2.0
	quad.material = look
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(STEAM_WHITE, STEAM_WHITE, STEAM_WHITE, 0.0))
	fade.set_color(1, Color(STEAM_WHITE, STEAM_WHITE, STEAM_WHITE, 0.0))
	fade.add_point(0.25, Color(STEAM_WHITE, STEAM_WHITE, STEAM_WHITE, STEAM_ALPHA))
	var grow: Curve = Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	grow.max_value = 1.0
	var steam: CPUParticles3D = CPUParticles3D.new()
	steam.mesh = quad
	steam.amount = amount
	steam.lifetime = life
	steam.local_coords = false
	steam.direction = Vector3.UP
	steam.spread = 14.0
	steam.gravity = Vector3.ZERO
	steam.initial_velocity_min = speed * 0.6
	steam.initial_velocity_max = speed
	steam.damping_min = speed * 0.4
	steam.damping_max = speed * 0.5
	steam.color_ramp = fade
	steam.scale_amount_curve = grow
	steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steam.emitting = false
	return steam


func _make_loop(loop_name: String, sound: AudioStream, unit: float) -> AudioStreamPlayer3D:
	var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	speaker.name = loop_name
	speaker.stream = looped(sound)
	speaker.unit_size = unit
	add_child(speaker)
	return speaker


static func looped(sound: AudioStream) -> AudioStream:
	var wav: AudioStreamWAV = sound.duplicate() as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
	return wav


static func _run_loop(speaker: AudioStreamPlayer3D, on: bool, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if on:
		speaker.volume_db = volume_db
		speaker.pitch_scale = pitch
		if not speaker.playing:
			speaker.play()
	elif speaker.playing:
		speaker.stop()
