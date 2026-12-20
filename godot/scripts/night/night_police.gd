class_name NightPolice
extends Node3D
## The policeman of the night the evening turns (plan_konec_vecera, step K5): a patrol car drives up the lane with its
## siren and beacon, the dead leave the door for it, the policeman gets out and shoots them down one by one, calls
## for help on the radio, and is run down from the dark by more of them. Then it is quiet, the beacon still turns.
##
## Everything is seen from inside the house (through the gaps between the boards), so the lights that reach the
## room are made here too: blue flashes thrown in through the front window.

signal finished
## Somebody outside says something (the policeman): the name for the subtitle and the line.
signal said(speaker: String, text: String)

enum Phase { IDLE, DRIVE, ARRIVED, SHOOT, RADIO, HORDE, DOWN, SILENCE, DONE }

const CAR_SCENE: String = "res://assets/arena/police_car.glb"
const CAR_JSON: String = "res://assets/arena/police_car.json"
const SOUND_DIR: String = "res://assets/sounds/police/"
const SPEAKER: String = "Policista"
const LINE_HALT: String = "Policie! Zůstaňte stát!"
const LINE_RADIO: String = "Centrálo, je jich tu víc! Pošlete…"
const LINE_HELP: String = "Pomozte mi…"
## The lane: where the car comes out of the dark and where it stops, across from the gate.
const CAR_FROM: Vector3 = Vector3(-44.0, 0.0, 16.6)
const CAR_STOP: Vector3 = Vector3(-4.9, 0.0, 15.7)
## Its nose turns a little towards the house as it stops.
const STOP_TURN_DEG: float = 16.0
const DRIVE_SEC: float = 8.5
const NOTICED_AT: float = 7.4
const DOOR_AT: float = 0.6
const DOOR_SEC: float = 0.45
const OUT_AT: float = 1.1
const SIREN_OFF_AT: float = 1.4
const HALT_AT: float = 1.6
const SHOOT_AT: float = 2.4
## More of them come up the lane while he shoots: walkers, from both ends.
const WAVE_FROM: Array[Vector3] = [Vector3(9.5, 0.0, 17.2), Vector3(-17.5, 0.0, 17.4), Vector3(11.5, 0.0, 15.4)]
const WAVE_AT: float = 2.0
const SHOOT_MOST_SEC: float = 34.0
const SHOT_GAP: Vector2 = Vector2(0.42, 0.78)
const MISS_SHARE: float = 0.22
## He fires only at what has come out into the yard (south of the porch's front, `_yard_z`) or stands close.
const YARD_PAST_PORCH: float = 0.04
const NEAR_M: float = 12.0
const MAGAZINE: int = 9
const RELOAD_SEC: float = 1.9
const RADIO_SAY_AT: float = 0.9
const HORDE_AT: float = 3.4
## The runners come along the lane out of the dark, from both ends. The arena can be walked only between about
## x -20 and 12 on the lane: further out a body lands on a tree or a lamp and stays there.
const HORDE_FROM: Array[Vector3] = [Vector3(-18.6, 0.0, 17.3), Vector3(11.8, 0.0, 17.0), Vector3(-17.0, 0.0, 16.0), Vector3(10.4, 0.0, 15.6)]
## A lure is dropped 1.5 m short of its point, so the grab reaches a little further.
const GRAB_M: float = 1.75
## How many of the runners he still drops; after that his rounds go wide.
const HORDE_KILLS: int = 1
const HORDE_MOST_SEC: float = 14.0
const FALL_AT: float = 1.3
const FALL_SEC: float = 0.75
const SILENCE_AT: float = 2.6
const LEAVE_AT: float = 4.5
const DONE_AT: float = 8.0
const LEAVE_TO: Vector3 = Vector3(-18.5, 0.0, 17.2)
const TURN_RATE: float = 5.0
const BEACON_PERIOD: float = 0.84
const BEACON_ON: Color = Color(0.35, 0.55, 3.2)
const BEACON_OFF: Color = Color(0.02, 0.04, 0.16)
const BEACON_LIGHT: Color = Color(0.25, 0.42, 1.0)
const BEACON_ENERGY: float = 7.0
const BEACON_RANGE: float = 24.0
const ROOM_FLASH_ENERGY: float = 2.4
const HEAD_LIGHT: Color = Color(1.0, 0.93, 0.76)
const CAR_SHADE: float = 0.42
const SIREN_DB: float = 4.0
const POLICEMAN_ID: int = 90

var phase: Phase = Phase.IDLE
var shots_fired: int = 0
var kills: int = 0
## One of the runners got hold of him.
var grabbed: bool = false
var policeman: PlayerController = null
## How often each sound was started (for the test).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _world: Node = null
var _yard: NightYard = null
## Optional arena when used outside `NightYard` (for the ruined title screen).
var arena_override: FinaleArena = null
var _info: Dictionary = {}
var _car: Node3D = null
var _door: Node3D = null
var _lens: Array[StandardMaterial3D] = []
var _beacon: OmniLight3D = null
var _pool: MeshInstance3D = null
var _pool_mat: StandardMaterial3D = null
var _room_flash: SpotLight3D = null
var _siren: AudioStreamPlayer3D = null
var _engine: AudioStreamPlayer3D = null
var _voice: AudioStreamPlayer3D = null
var _shot_players: Array[AudioStreamPlayer3D] = []
var _pistol: FinalePistol = null
var _time: float = 0.0
var _clock: float = 0.0
var _done: Dictionary[String, bool] = {}
var _shot_left: float = 0.0
var _reload_left: float = 0.0
var _in_magazine: int = MAGAZINE
var _hits: Dictionary[int, int] = {}
var _aim: Vector3 = Vector3.FORWARD
var _aiming: bool = false
var _fall: float = -1.0
var _fall_direction: Vector3 = Vector3.BACK
var _dropped: bool = false
var _horde_kills: int = 0
var _prepared: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(room: ClubhouseRoom, world: Node, yard: NightYard) -> void:
	_room = room
	_world = world
	_yard = yard
	_rng.seed = 158


static func assets_available() -> bool:
	return ResourceLoader.exists(CAR_SCENE) and FileAccess.file_exists(CAR_JSON)


func _arena_ref() -> FinaleArena:
	if _yard != null and _yard.arena != null:
		return _yard.arena
	return arena_override


## Builds the car and the policeman ahead of time, out of sight. Safe to call twice.
func prepare() -> void:
	if _prepared or not assets_available() or _arena_ref() == null:
		return
	_prepared = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAR_JSON))
	_info = parsed if parsed is Dictionary else {}
	_build_car()
	if _yard != null:
		_build_policeman()
	_build_sounds()
	_car.visible = false


func is_running() -> bool:
	return phase != Phase.IDLE and phase != Phase.DONE


## The car sets off up the lane.
func start() -> void:
	if phase != Phase.IDLE:
		return
	prepare()
	if not _prepared:
		phase = Phase.DONE
		finished.emit()
		return
	_set_phase(Phase.DRIVE)
	_car.visible = true
	_place_car(0.0)
	_play_loop(_siren, &"siren")
	_yard.prepare_horde(WAVE_FROM.size() + HORDE_FROM.size())


## The call from outside, when it has gone quiet.
func call_out() -> void:
	said.emit(SPEAKER, LINE_HELP)
	if _voice != null and policeman != null:
		_voice.global_position = policeman.global_position + Vector3.UP * 0.4
		_say_sound("man_groan", -2.0)


## Where the car stands when it has stopped (on the ground).
func car_stop() -> Vector3:
	return _ground(CAR_STOP)


## World point at the patrol car's driver door (used by the evening fight).
func driver_door_point() -> Vector3:
	if _car != null:
		return _ground(_car.global_transform * ClubhouseRoom._vec(_info.get("driver_out", [-1.45, 0.0, -0.475])))
	return car_stop() + Vector3(-1.45, 0.0, -0.48)


## Places the patrol car stopped with its door open, siren silent, and beacon flashing (`for_menu` omits the policeman).
func place_aftermath_ready(for_menu: bool = false) -> void:
	prepare()
	if not _prepared or _car == null:
		return
	_car.visible = true
	_place_car(1.0)
	if _door != null:
		_door.rotation.y = deg_to_rad(-float(_info.get("door_open_deg", 62.0)))
	if _siren != null:
		_siren.stop()
	if for_menu:
		if policeman != null:
			policeman.visible = false
			policeman.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		_step_out()
		_aiming = false
		_fall = 1.0
		policeman.collision_layer = 0
		policeman.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), Vector3.BACK, 1.0)
		if not _dropped and _pistol != null:
			_dropped = true
			var hold: CharacterItemHold = policeman.rig.item_hold()
			if hold != null:
				hold.drop()
			var where: Vector3 = policeman.global_position + Vector3(0.45, 0.0, 0.35)
			_pistol.top_level = false
			_pistol.reparent(self, true)
			_pistol.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.BACK, PI * 0.5), _ground(where) + Vector3.UP * 0.02)
	phase = Phase.DONE
	_tick_beacon()


## Hands the fallen policeman over to rise as one of the dead; keeps his dropped pistol on the snow.
func take_policeman_for_rise() -> Dictionary:
	if policeman == null:
		return {}
	var data: Dictionary = {
		"position": policeman.global_position,
		"facing": -policeman.global_basis.z,
		"appearance": policeman.appearance,
	}
	policeman.visible = false
	policeman.process_mode = Node.PROCESS_MODE_DISABLED
	policeman.collision_layer = 0
	return data


func policeman_down() -> bool:
	return _fall >= 1.0


func _set_phase(new_phase: Phase) -> void:
	phase = new_phase
	_time = 0.0
	_done.clear()


func _once(key: String, at: float) -> bool:
	if _time < at or _done.has(key):
		return false
	_done[key] = true
	return true


func _process(delta: float) -> void:
	if phase == Phase.IDLE or not _prepared:
		return
	_time += delta
	_clock += delta
	_tick_beacon()
	match phase:
		Phase.DRIVE:
			_place_car(clampf(_time / DRIVE_SEC, 0.0, 1.0))
			if _once("engine", maxf(DRIVE_SEC - _stream_length(_engine), 0.0)):
				_engine.play()
				sounds_played[&"engine"] = 1
			if _once("noticed", NOTICED_AT):
				_yard.release_to(car_stop())
			if _time >= DRIVE_SEC:
				_set_phase(Phase.ARRIVED)
		Phase.ARRIVED:
			if _once("door", DOOR_AT):
				_say_sound("car_door", 2.0, _car.global_position)
				var tween: Tween = create_tween()
				tween.tween_property(_door, "rotation:y", deg_to_rad(-float(_info.get("door_open_deg", 62.0))), DOOR_SEC) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			if _once("out", OUT_AT):
				_step_out()
			if _once("siren_off", SIREN_OFF_AT):
				_siren.stop()
			if _once("halt", HALT_AT):
				said.emit(SPEAKER, LINE_HALT)
			if _time >= SHOOT_AT:
				_set_phase(Phase.SHOOT)
		Phase.SHOOT:
			_drive_gun(delta)
			if _once("wave", WAVE_AT):
				_yard.send_horde(WAVE_FROM, policeman.global_position, false)
			for walker: ZombieActor in _yard.living_horde():
				if walker.lure == Vector3.INF and _flat_distance(walker.global_position, policeman.global_position) > 2.0:
					walker.hear(policeman.global_position)
			if (_done.has("wave") and _yard.living_figures().is_empty() and _yard.living_horde().is_empty()) or _time >= SHOOT_MOST_SEC:
				_aiming = false
				_set_phase(Phase.RADIO)
		Phase.RADIO:
			if _once("say", RADIO_SAY_AT):
				said.emit(SPEAKER, LINE_RADIO)
				_say_sound("radio_chatter", -3.0)
			if _time >= HORDE_AT:
				_yard.send_horde(HORDE_FROM, policeman.global_position, true)
				_set_phase(Phase.HORDE)
		Phase.HORDE:
			_drive_gun(delta)
			var caught: bool = false
			for actor: ZombieActor in _yard.living_horde():
				if _flat_distance(actor.global_position, policeman.global_position) < GRAB_M:
					actor.hold(policeman, 0.55)
					_fall_direction = policeman.global_position - actor.global_position
					caught = true
				elif actor.lure == Vector3.INF and not actor.is_holding():
					actor.hear(policeman.global_position)
			if caught or _time >= HORDE_MOST_SEC:
				grabbed = caught
				_aiming = false
				_say_sound("man_scream", 4.0)
				_set_phase(Phase.DOWN)
		Phase.DOWN:
			# Two wild shots into the air, then he goes down under them.
			for index: int in range(2):
				if _once("wild_%d" % index, 0.25 + 0.4 * float(index)):
					_aim = (-policeman.global_basis.z + Vector3.UP * (0.5 + 0.5 * float(index))).normalized()
					_aiming = true
					_fire(null, false)
			if _once("fall", FALL_AT):
				_aiming = false
				_fall = 0.0
				policeman.collision_layer = 0
				for actor: ZombieActor in _yard.horde:
					if actor.is_holding():
						actor.feed()
			if _time >= SILENCE_AT:
				_set_phase(Phase.SILENCE)
		Phase.SILENCE:
			if _once("leave", LEAVE_AT):
				_yard.release_to(_ground(LEAVE_TO))
			if _time >= DONE_AT:
				_set_phase(Phase.DONE)
				finished.emit()
	_tick_policeman(delta)


# --------------------------------------------------------------------------------------------
# The car
# --------------------------------------------------------------------------------------------

func _build_car() -> void:
	_car = Node3D.new()
	_car.name = "PoliceCar"
	add_child(_car)
	var model: Node3D = (load(CAR_SCENE) as PackedScene).instantiate() as Node3D
	_car.add_child(model)
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.albedo_color = Color(CAR_SHADE, CAR_SHADE, CAR_SHADE * 1.12)
	paint.roughness = 0.55
	var lamps: StandardMaterial3D = StandardMaterial3D.new()
	lamps.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamps.albedo_color = Color(2.4, 2.2, 1.7)
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		mesh.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material: Material = paint
		if mesh.name == &"Car_Lamps":
			material = lamps
		elif String(mesh.name).begins_with("Car_Beacon"):
			var lens: StandardMaterial3D = StandardMaterial3D.new()
			lens.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lens.albedo_color = BEACON_OFF
			_lens.append(lens)
			material = lens
		for surface: int in range(mesh.mesh.get_surface_count()):
			mesh.set_surface_override_material(surface, material)
		if mesh.name == &"Car_Door":
			# The door turns about its front edge.
			var hinge: Vector3 = ClubhouseRoom._vec(_info.get("door_hinge", [-0.9, 0.0, -1.175]))
			_door = Node3D.new()
			_door.name = "DoorHinge"
			_car.add_child(_door)
			_door.position = hinge
			mesh.reparent(_door, false)
			mesh.position = -hinge
	# The lettering on both flanks (behind the front doors) and across the bonnet.
	var half_width: float = float(_info.get("width", 1.8)) * 0.5 + 0.012
	for side: float in [-1.0, 1.0]:
		var flank: Label3D = _car_label(46)
		_car.add_child(flank)
		flank.transform = Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * half_width, 0.66, 0.62))
	var beacons: Array = _info.get("beacons", [[-0.27, 1.61, 0.5], [0.27, 1.61, 0.5]])
	_beacon = OmniLight3D.new()
	_beacon.name = "Beacon"
	_beacon.light_color = BEACON_LIGHT
	_beacon.light_energy = 0.0
	_beacon.omni_range = BEACON_RANGE
	_beacon.omni_attenuation = 0.9
	_beacon.shadow_enabled = false
	_beacon.light_cull_mask = NightYard.LAYER_YARD
	_car.add_child(_beacon)
	_beacon.position = (ClubhouseRoom._vec(beacons[0]) + ClubhouseRoom._vec(beacons[1])) * 0.5 + Vector3.UP * 0.25
	# The headlights: a beam for the bodies in front of the car and a pool of light on the snow.
	var beam: SpotLight3D = SpotLight3D.new()
	beam.name = "Headlights"
	beam.light_color = HEAD_LIGHT
	beam.light_energy = 5.0
	beam.spot_range = 26.0
	beam.spot_angle = 30.0
	beam.spot_attenuation = 0.8
	beam.shadow_enabled = false
	beam.light_cull_mask = NightYard.LAYER_YARD
	_car.add_child(beam)
	beam.position = Vector3(0.0, 0.72, -float(_info.get("length", 4.55)) * 0.5)
	_car.add_child(_light_pool(Vector2(4.6, 9.0), Vector3(0.0, 0.05, -float(_info.get("length", 4.55)) * 0.5 - 4.6),
			Color(HEAD_LIGHT.r, HEAD_LIGHT.g, HEAD_LIGHT.b, 0.30), false))
	_pool = _light_pool(Vector2(15.0, 15.0), Vector3(0.0, 0.06, 0.0), Color(BEACON_LIGHT.r, BEACON_LIGHT.g, BEACON_LIGHT.b, 0.0), true)
	_pool_mat = _pool.get_surface_override_material(0) as StandardMaterial3D
	_car.add_child(_pool)
	# What the beacon throws into the room through the front window.
	var window: Dictionary = _room.data.get("front_window", {})
	if not window.is_empty():
		var centre: Vector3 = ClubhouseRoom._vec(window["center"])
		var inward: Vector3 = ClubhouseRoom._vec(window["normal"])
		var from_car: Vector3 = centre - (car_stop() + Vector3.UP * 1.7)
		var way: Vector3 = (from_car.normalized() + inward * 0.6 + Vector3.DOWN * 0.12).normalized()
		_room_flash = SpotLight3D.new()
		_room_flash.name = "RoomFlash"
		_room_flash.light_color = BEACON_LIGHT
		_room_flash.light_energy = 0.0
		_room_flash.spot_range = 7.5
		_room_flash.spot_angle = 38.0
		_room_flash.spot_attenuation = 0.9
		_room_flash.shadow_enabled = false
		_room_flash.light_cull_mask = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		add_child(_room_flash)
		var at: Vector3 = centre - way * 0.45
		_room_flash.look_at_from_position(at, at + way, Vector3.UP)


func _car_label(font_size: int) -> Label3D:
	var label: Label3D = Label3D.new()
	label.text = "POLICIE"
	label.font_size = font_size
	label.pixel_size = 0.0036
	label.outline_size = 0
	label.modulate = Color(0.50, 0.55, 0.66)
	label.double_sided = false
	label.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD
	return label


## A soft patch of light lying on the snow (the arena's ground takes no lamps).
func _light_pool(size: Vector2, at: Vector3, color: Color, round_pool: bool) -> MeshInstance3D:
	var gradient: Gradient = Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5 if round_pool else 0.95)
	texture.fill_to = Vector2(1.0, 0.5) if round_pool else Vector2(0.5, 0.0)
	texture.width = 64
	texture.height = 64
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = color
	mat.albedo_texture = texture
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = size
	var pool: MeshInstance3D = MeshInstance3D.new()
	pool.mesh = plane
	pool.set_surface_override_material(0, mat)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.position = at
	return pool


## The car on its way: `share` 0 far up the lane, 1 stopped.
func _place_car(share: float) -> void:
	var eased: float = 1.0 - pow(1.0 - share, 2.6)
	var at: Vector3 = _ground(CAR_FROM.lerp(CAR_STOP, eased))
	var way: Vector3 = CAR_STOP - CAR_FROM
	var yaw: float = atan2(-way.x, -way.z) + deg_to_rad(STOP_TURN_DEG) * smoothstep(0.82, 1.0, share)
	# It dips on its nose as it brakes.
	var dip: float = sin(clampf((share - 0.9) / 0.1, 0.0, 1.0) * PI) * deg_to_rad(1.6)
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -dip), at)


## Two quick flashes left, two right.
func _tick_beacon() -> void:
	if _lens.size() < 2:
		return
	var t: float = fmod(_clock, BEACON_PERIOD) / BEACON_PERIOD
	var half: float = fmod(t, 0.5) / 0.5
	var lit: bool = half < 0.22 or (half > 0.38 and half < 0.60)
	var left: bool = lit and t < 0.5
	var right: bool = lit and t >= 0.5
	_lens[0].albedo_color = BEACON_ON if left else BEACON_OFF
	_lens[1].albedo_color = BEACON_ON if right else BEACON_OFF
	var level: float = 1.0 if lit else 0.06
	_beacon.light_energy = BEACON_ENERGY * level
	if _pool_mat != null:
		_pool_mat.albedo_color.a = 0.20 * level
	if _room_flash != null:
		# Nearer is brighter: the flashes grow as the car comes.
		var near: float = clampf(1.0 - _flat_distance(_car.global_position, car_stop()) / 40.0, 0.0, 1.0)
		_room_flash.light_energy = ROOM_FLASH_ENERGY * level * near * near


# --------------------------------------------------------------------------------------------
# The policeman
# --------------------------------------------------------------------------------------------

## A patrolman: the hi-vis jacket, dark trousers and boots, the cap.
static func appearance() -> CharacterAppearance:
	var look: CharacterAppearance = CharacterAppearance.new()
	look.display_name = SPEAKER
	look.age = 40
	look.hoodie_id = "jacket_police"
	look.bottoms_id = "jeans_straight"
	look.pants_color = Color(0.07, 0.09, 0.16)
	look.shoes_id = "sneakers_chunky"
	look.shoe_primary_color = Color(0.05, 0.05, 0.06)
	look.shoe_sole_color = Color(0.09, 0.09, 0.10)
	look.hat_id = "cap_classic"
	look.hat_color_primary = Color(0.08, 0.11, 0.21)
	look.hat_color_secondary = Color(0.06, 0.08, 0.15)
	look.hair_id = "hair_short_cap"
	look.hair_color = Color(0.20, 0.15, 0.11)
	return look


func _build_policeman() -> void:
	policeman = PlayerController.new()
	policeman.name = "Policeman"
	policeman.participant_id = POLICEMAN_ID
	policeman.has_view = false
	policeman.appearance = appearance()
	policeman.world_mask = ClubhouseRoom.PHYSICS_WORLD
	_world.add_child(policeman)
	NightYard.mark_yard(policeman)
	_add_lettering()
	_pistol = FinalePistol.new()
	_pistol.name = "Pistol"
	_pistol.top_level = true
	policeman.add_child(_pistol)
	NightYard.mark_yard(_pistol)
	for light: Node in _pistol.find_children("*", "OmniLight3D", true, false):
		(light as OmniLight3D).light_cull_mask |= NightYard.LAYER_YARD
	var hold: CharacterItemHold = policeman.rig.item_hold() if policeman.rig != null else null
	if hold != null:
		hold.set_kind(CharacterItemHold.Kind.PISTOL)
		hold.card = _pistol
		hold.weight = 1.0
		hold.attach = 1.0
		hold.support = 1.0
	policeman.global_position = NightYard.HIDDEN_AT + Vector3(-6.0, 0.0, 0.0)
	policeman.visible = false
	policeman.process_mode = Node.PROCESS_MODE_DISABLED


## "POLICIE" across the back and small on the chest, riding on the chest bone.
func _add_lettering() -> void:
	var skeleton: Skeleton3D = null
	for node: Node in policeman.find_children("*", "Skeleton3D", true, false):
		skeleton = node as Skeleton3D
		break
	if skeleton == null or skeleton.find_bone("Chest") < 0:
		return
	var bone: BoneAttachment3D = BoneAttachment3D.new()
	bone.name = "Lettering"
	skeleton.add_child(bone)
	bone.bone_name = "Chest"
	# The bone's own axes are not the body's: place the words by the body's axes at the rest pose.
	var to_bone: Transform3D = (skeleton.global_transform * skeleton.get_bone_global_rest(skeleton.find_bone("Chest"))).affine_inverse()
	var body: Transform3D = policeman.rig.global_transform if policeman.rig != null else policeman.global_transform
	var chest: Vector3 = skeleton.global_transform * skeleton.get_bone_global_rest(skeleton.find_bone("Chest")).origin
	for side: Dictionary in [{"front": false, "size": 30, "out": 0.158, "up": 0.03, "across": 0.0},
			{"front": true, "size": 13, "out": 0.165, "up": 0.045, "across": 0.075}]:
		var label: Label3D = Label3D.new()
		label.text = "POLICIE"
		label.font_size = int(side["size"])
		label.pixel_size = 0.0022
		label.outline_size = 0
		label.modulate = Color(0.07, 0.10, 0.20) if not bool(side["front"]) else Color(0.92, 0.94, 0.96)
		label.shaded = true
		label.double_sided = false
		label.layers = ClubhouseRoom.LAYER_DYNAMIC | NightYard.LAYER_YARD
		bone.add_child(label)
		# The rig faces its own +Z (it is turned half round inside the controller).
		var facing: Vector3 = body.basis.z.normalized() * (1.0 if bool(side["front"]) else -1.0)
		var at: Vector3 = Vector3(chest.x, chest.y, chest.z) + facing * float(side["out"]) + Vector3.UP * float(side["up"]) \
				+ body.basis.x.normalized() * float(side["across"])
		var world: Transform3D = Transform3D(Basis.looking_at(-facing, Vector3.UP), at)
		label.transform = to_bone * world


func _step_out() -> void:
	policeman.process_mode = Node.PROCESS_MODE_INHERIT
	policeman.visible = true
	var out: Vector3 = _car.global_transform * ClubhouseRoom._vec(_info.get("driver_out", [-1.45, 0.0, -0.475]))
	var gate: Vector3 = _arena_ref().point("gate_middle")
	policeman.place_at(_ground(out), Vector3(gate.x - out.x, 0.0, gate.z - out.z))
	_voice.global_position = policeman.global_position + Vector3.UP * 1.5
	_say_sound("radio_chatter", -8.0)


## Picks the nearest of the dead that he can see, turns to it and fires: the first round into the body, the next
## into the head.
func _drive_gun(delta: float) -> void:
	_reload_left = maxf(_reload_left - delta, 0.0)
	_shot_left -= delta
	var target: ZombieActor = _nearest_target()
	if target == null:
		_aiming = false
		return
	var head: bool = int(_hits.get(target.get_instance_id(), 0)) >= 1
	var point: Vector3 = target.head_point() if head else target.chest_point()
	_turn_to(point, delta)
	var shoulder: Vector3 = policeman.global_position + Vector3.UP * 1.38
	_aim = (point - shoulder).normalized()
	_aiming = _reload_left <= 0.0
	if _shot_left > 0.0 or _reload_left > 0.0 or not _facing(point, 0.14):
		return
	if _in_magazine <= 0:
		_in_magazine = MAGAZINE
		_reload_left = RELOAD_SEC
		_pistol.reload(RELOAD_SEC)
		return
	_shot_left = _rng.randf_range(SHOT_GAP.x, SHOT_GAP.y)
	_fire(target, head)


func _nearest_target() -> ZombieActor:
	var best: ZombieActor = null
	var best_gap: float = INF
	var pool: Array[ZombieActor] = _yard.living_figures()
	pool.append_array(_yard.living_horde())
	var yard_z: float = _room.door_outside(float(_room.data.get("door", {}).get("porch_depth", 1.46))).z + YARD_PAST_PORCH
	for actor: ZombieActor in pool:
		if not actor.is_active() or not actor.visible:
			continue
		var gap: float = _flat_distance(actor.global_position, policeman.global_position)
		if actor.global_position.z < yard_z and gap > NEAR_M:
			continue
		if gap < best_gap:
			best_gap = gap
			best = actor
	return best


## A round: the flash, the report, and what it does to `target` (null = into the air).
func _fire(target: ZombieActor, head: bool) -> void:
	shots_fired += 1
	_in_magazine -= 1
	_pistol.fire(false)
	var player: AudioStreamPlayer3D = _shot_players[shots_fired % _shot_players.size()]
	player.global_position = policeman.global_position + Vector3.UP * 1.4
	player.pitch_scale = _rng.randf_range(0.95, 1.05)
	player.play()
	sounds_played[&"shot"] = int(sounds_played.get(&"shot", 0)) + 1
	var wide: bool = phase == Phase.HORDE and _horde_kills >= HORDE_KILLS
	if target == null or wide or _rng.randf() < MISS_SHARE:
		return
	var key: int = target.get_instance_id()
	_hits[key] = int(_hits.get(key, 0)) + 1
	var point: Vector3 = target.head_point() if head else target.chest_point()
	var from: Vector3 = _pistol.muzzle_world()
	var way: Vector3 = (point - from).normalized()
	if _yard.hit_figure(target, FinaleState.PART_HEAD if head else FinaleState.PART_BODY, point - way * 0.1, -way, way):
		kills += 1
		if phase == Phase.HORDE:
			_horde_kills += 1


func _tick_policeman(delta: float) -> void:
	if policeman == null or not policeman.visible:
		return
	policeman.set_move(Vector2.ZERO)
	if _fall >= 0.0:
		if _fall < 1.0:
			_fall = minf(_fall + delta / FALL_SEC, 1.0)
			var local: Vector3 = policeman.global_basis.inverse() * _fall_direction
			policeman.rig.transform = CharacterAction.fall_transform(Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), local, _fall)
		if not _dropped:
			_dropped = true
			var hold: CharacterItemHold = policeman.rig.item_hold()
			if hold != null:
				hold.drop()
			var where: Vector3 = _pistol.global_position
			_pistol.top_level = false
			_pistol.reparent(self, true)
			_pistol.global_transform = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.BACK, PI * 0.5), _ground(where) + Vector3.UP * 0.02)
		return
	var hold_now: CharacterItemHold = policeman.rig.item_hold() if policeman.rig != null else null
	if hold_now == null or hold_now.card == null:
		return
	var shoulder: Vector3 = hold_now.shoulder_world()
	var forward: Vector3 = -policeman.global_basis.z
	var right: Vector3 = policeman.global_basis.x
	if _aiming:
		hold_now.goal = Transform3D(Basis.looking_at(_aim, Vector3.UP), shoulder + _aim * 0.5 - right * 0.08 + Vector3.DOWN * 0.04) * _pistol.kick_transform()
	else:
		var low: Vector3 = (forward + Vector3.DOWN * 0.8).normalized()
		hold_now.goal = Transform3D(Basis.looking_at(low, Vector3.UP), shoulder + forward * 0.28 + Vector3.DOWN * 0.3 - right * 0.06)


func _turn_to(point: Vector3, delta: float) -> void:
	var to_point: Vector3 = point - policeman.global_position
	if Vector2(to_point.x, to_point.z).length() < 0.05:
		return
	var wanted: float = atan2(-to_point.x, -to_point.z)
	var off: float = wrapf(wanted - policeman.rotation.y, -PI, PI)
	policeman.add_look(clampf(off, -TURN_RATE * delta, TURN_RATE * delta), 0.0)


func _facing(point: Vector3, tolerance: float) -> bool:
	var to_point: Vector3 = point - policeman.global_position
	var wanted: float = atan2(-to_point.x, -to_point.z)
	return absf(wrapf(wanted - policeman.rotation.y, -PI, PI)) < tolerance


# --------------------------------------------------------------------------------------------
# Sounds and small helpers
# --------------------------------------------------------------------------------------------

func _build_sounds() -> void:
	_siren = _speaker("siren_loop", 14.0, 140.0, SIREN_DB)
	_car.add_child(_siren)
	_siren.position = Vector3.UP * 1.6
	if _siren.stream is AudioStreamOggVorbis:
		(_siren.stream as AudioStreamOggVorbis).loop = true
	_engine = _speaker("car_arrive", 9.0, 90.0, 2.0)
	_car.add_child(_engine)
	_voice = _speaker("", 6.0, 60.0, 0.0)
	add_child(_voice)
	for index: int in range(3):
		var shot: AudioStreamPlayer3D = _speaker("pistol_far_%d" % (index + 1), 18.0, 160.0, 5.0)
		add_child(shot)
		_shot_players.append(shot)


## A speaker out in the yard: heard in the house a little dull, as through the wall.
func _speaker(sound: String, unit_size: float, max_distance: float, volume_db: float) -> AudioStreamPlayer3D:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player.name = "Sound_" + sound
	if not sound.is_empty():
		player.stream = _stream(sound)
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.volume_db = volume_db
	player.attenuation_filter_cutoff_hz = 3200.0
	player.attenuation_filter_db = -14.0
	return player


func _stream(sound: String) -> AudioStream:
	var path: String = SOUND_DIR + sound + ".ogg"
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	push_warning("NightPolice: no sound '%s'." % sound)
	return null


func _stream_length(player: AudioStreamPlayer3D) -> float:
	return player.stream.get_length() if player != null and player.stream != null else 0.0


func _play_loop(player: AudioStreamPlayer3D, key: StringName) -> void:
	if player.stream != null:
		player.play()
		sounds_played[key] = int(sounds_played.get(key, 0)) + 1


## One of the policeman's own sounds (the radio, the scream, the groan) or one at `at`.
func _say_sound(sound: String, volume_db: float, at: Vector3 = Vector3.INF) -> void:
	var stream: AudioStream = _stream(sound)
	if stream == null:
		return
	if at != Vector3.INF:
		_voice.global_position = at
	elif policeman != null and policeman.visible:
		_voice.global_position = policeman.global_position + Vector3.UP * 1.5
	_voice.stream = stream
	_voice.volume_db = volume_db
	_voice.play()
	sounds_played[StringName(sound)] = int(sounds_played.get(StringName(sound), 0)) + 1


func _ground(p: Vector3) -> Vector3:
	var a: FinaleArena = _arena_ref()
	return Vector3(p.x, a.ground_height(p.x, p.z, p.y) + 0.02, p.z) if a != null else p


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
