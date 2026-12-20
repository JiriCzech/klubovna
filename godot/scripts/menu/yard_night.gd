class_name YardNight
extends Node3D
## The night in the yard as the title screen shows it: the clubhouse waiting dark for the first one to come, a light
## wind with gusts that blow snow dust off the roof, and snowfall that comes and goes. It drives the room's lights and
## the arena's (`FinaleArena`: the porch lantern, the light under the windows, the chimney's smoke, the snowfall).
##
## Add it under the same parent as the room and the arena, then call `setup()`.

## The snowfall swells and fades over about a minute and a half; now and then it stops altogether.
const SNOW_PERIOD: float = 95.0
const SNOW_RIPPLE_PERIOD: float = 37.0
## A gust comes every so many seconds and lasts this long.
const GUST_GAP: Vector2 = Vector2(9.0, 22.0)
const GUST_LENGTH: Vector2 = Vector2(2.6, 4.2)
## How much harder a full gust pushes the falling snow than the steady wind.
const GUST_PUSH: float = 3.2
const DUST_COLOR: Color = Color(0.58, 0.64, 0.78, 0.55)
## Where gusts lift snow dust (Godot coordinates): the roof's verge above the front wall (the west slope, which
## faces the title screen's view) and the porch roof's front edge. {center, half length along the edge, tilt of
## the edge in degrees about Z, flakes}
const DUST_EDGES: Array[Dictionary] = [
	{"center": Vector3(-2.15, 4.12, 4.30), "half": 2.3, "tilt": 36.0, "amount": 520},
	{"center": Vector3(-2.0, 2.62, 4.95), "half": 0.95, "tilt": 0.0, "amount": 200},
]

## 0..1, how hard the gust blows right now (for the sound of the wind later).
var gust: float = 0.0
## The weather's clock stands still when false (look checks compare pictures).
var running: bool = true
## Fixes the snowfall at this share (0..1) when not negative, for look checks.
var snowfall_override: float = -1.0
## Holds the gust at this strength (0..1) when not negative, for look checks.
var gust_override: float = -1.0

var _room: ClubhouseRoom = null
var _arena: FinaleArena = null
var _time: float = 0.0
var _gust_start: float = 6.0
var _gust_length: float = 3.2
var _dust: Array[GPUParticles3D] = []
var _ruined_boards: NightBoards = null
var _ruined_police: NightPolice = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(room: ClubhouseRoom, arena: FinaleArena) -> void:
	_room = room
	_arena = arena
	_rng.randomize()
	# The menu opens in a light snowfall, not at an empty or a full sky.
	_time = SNOW_PERIOD * 0.08
	_build_dust()
	_apply_weather()


## Nobody is here yet: every light and the neon off, the stove cold, the door shut, the lantern dark, no smoke.
func set_waiting() -> void:
	if _room != null:
		_room.set_lamp_level(0.0)
		for light_id: String in RoomLook.LIGHTS:
			_room.set_light_level(light_id, 0.0)
		_room.set_fire_level(0.0)
		_room.set_door_open(0.0)
	if _arena != null:
		_arena.set_porch_light(0.0)
		_arena.set_window_light(0.0)
		_arena.set_house_smoke(false)
		_arena.set_aftermath(false)


## After the evening fight ends in death: open door, dying embers, tucked front curtains, boarded front window,
## mains out, gate swung open, aftermath debris and the silent patrol car with its beacon turning.
func set_ruined(world: Node) -> void:
	if _room != null:
		_room.set_lamp_level(0.0)
		for light_id: String in RoomLook.LIGHTS:
			_room.set_light_level(light_id, 0.0)
		_room.set_fire_level(0.12)
		_room.set_door_open(0.82)
		_room.set_curtains_tucked("front_window", 1.0)
		if _ruined_boards == null and _room.data.has("front_window"):
			_ruined_boards = NightBoards.new()
			_ruined_boards.name = "RuinedBoards_front"
			add_child(_ruined_boards)
			_ruined_boards.setup(_room, "front_window", 4, 0.0)
			_ruined_boards.seal_instantly()
	if _arena != null:
		_arena.set_porch_light(0.0)
		_arena.set_window_light(0.05)
		_arena.set_street_power(0.0)
		_arena.set_house_smoke(false)
		_arena.set_gate_open(1.0)
		_arena.set_aftermath(true)
		if _ruined_police == null and world != null and NightPolice.assets_available():
			_ruined_police = NightPolice.new()
			_ruined_police.name = "RuinedPolice"
			_ruined_police.arena_override = _arena
			world.add_child(_ruined_police)
			_ruined_police.setup(_room, world, null)
			_ruined_police.place_aftermath_ready(true)


func clear_ruined() -> void:
	if _ruined_boards != null and is_instance_valid(_ruined_boards):
		_ruined_boards.queue_free()
		_ruined_boards = null
	if _ruined_police != null and is_instance_valid(_ruined_police):
		_ruined_police.queue_free()
		_ruined_police = null
	if _room != null:
		_room.set_curtains_tucked("front_window", 0.0)
	if _arena != null:
		_arena.set_street_power(1.0)
		_arena.set_gate_open(0.0)
		_arena.set_aftermath(false)


## The light under the windows follows the room's lights (call after changing them).
func sync_window_light() -> void:
	if _room == null or _arena == null:
		return
	_arena.set_window_light(clampf(0.70 * _room.get_light_level("pendant") + 0.22 * _room.get_light_level("fairy")
			+ 0.08 * _room.get_light_level("floor_lamp"), 0.0, 1.0))


func _process(delta: float) -> void:
	if not running:
		return
	_time += delta
	_apply_weather()


## How much snow falls at the weather's time `t` (0..1): a slow swell with a ripple, flat at zero for a while.
static func snowfall_at(t: float) -> float:
	var wave: float = sin(TAU * t / SNOW_PERIOD) + 0.35 * sin(TAU * t / SNOW_RIPPLE_PERIOD + 1.3)
	return smoothstep(-0.45, 0.75, wave)


func _apply_weather() -> void:
	if _time >= _gust_start + _gust_length:
		_gust_start = _time + _rng.randf_range(GUST_GAP.x, GUST_GAP.y)
		_gust_length = _rng.randf_range(GUST_LENGTH.x, GUST_LENGTH.y)
	var along: float = (_time - _gust_start) / _gust_length
	gust = pow(sin(PI * along), 1.5) if along > 0.0 and along < 1.0 else 0.0
	if gust_override >= 0.0:
		gust = gust_override
	if _arena != null:
		_arena.set_snowfall(snowfall_override if snowfall_override >= 0.0 else snowfall_at(_time))
		_arena.set_wind(1.0 + GUST_PUSH * gust)
	for dust: GPUParticles3D in _dust:
		dust.amount_ratio = gust
		dust.emitting = gust > 0.02


func _build_dust() -> void:
	var puff: QuadMesh = QuadMesh.new()
	puff.size = Vector2.ONE * 0.045
	var weather: RoomExterior = RoomExterior.new()
	var material: StandardMaterial3D = weather._soft_material(DUST_COLOR, BaseMaterial3D.BILLBOARD_PARTICLES)
	weather.free()
	material.disable_fog = false
	puff.material = material
	for edge: Dictionary in DUST_EDGES:
		var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(float(edge["half"]), 0.03, 0.06)
		# Lifted off the edge, then carried along the wind and sinking slowly.
		process.direction = Vector3(0.75, 0.45, 0.5)
		process.spread = 28.0
		process.initial_velocity_min = 0.5
		process.initial_velocity_max = 1.5
		process.gravity = RoomExterior.WIND * 9.0 + Vector3.DOWN * 0.55
		process.damping_min = 0.3
		process.damping_max = 0.7
		process.turbulence_enabled = true
		process.turbulence_noise_strength = 1.2
		process.turbulence_noise_scale = 1.6
		process.turbulence_influence_min = 0.05
		process.turbulence_influence_max = 0.14
		process.scale_min = 0.5
		process.scale_max = 1.6
		var grow: Curve = Curve.new()
		grow.add_point(Vector2(0.0, 0.7))
		grow.add_point(Vector2(1.0, 1.5))
		var grow_texture: CurveTexture = CurveTexture.new()
		grow_texture.curve = grow
		process.scale_curve = grow_texture
		var fade: Gradient = Gradient.new()
		fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
		fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		fade.add_point(0.12, Color(1.0, 1.0, 1.0, 1.0))
		var fade_texture: GradientTexture1D = GradientTexture1D.new()
		fade_texture.gradient = fade
		process.color_ramp = fade_texture
		var dust: GPUParticles3D = GPUParticles3D.new()
		dust.name = "RoofDust"
		dust.amount = int(edge["amount"])
		dust.lifetime = 2.6
		dust.randomness = 0.5
		dust.process_material = process
		dust.draw_pass_1 = puff
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dust.transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(float(edge["tilt"]))), edge["center"])
		dust.visibility_aabb = AABB(Vector3(-6.0, -5.0, -4.0), Vector3(14.0, 9.0, 9.0))
		dust.amount_ratio = 0.0
		dust.emitting = false
		add_child(dust)
		_dust.append(dust)
