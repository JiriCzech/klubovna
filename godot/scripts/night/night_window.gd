class_name NightWindow
extends Node3D
## The east window breaking in, as a scene of its own (plan_venku_strelba, "the window"). In the quiet after the
## front window is boarded one of the dead comes to the glass and hits it twice: cracks run over the pane. Then
## the pane comes in (shards, a shriek, the view jolts) and the arms grope through the hole for whoever is in the
## room, lunging at anyone who comes near, less and less far as the boards go up, until they shut it out.
## `NightTurn` gives the timing, `NightYard` the body, `NightBoards` the window and its boards.
##
## In a network game the host's window decides; a mirror shows the same cracks, break and lunges when it is told, and
## the body itself comes with the yard's packed bodies.

## Something the other computers must show (multiplayer contract).
signal net_out(what: StringName, args: Array, except: int)

const THUMP_FILES: PackedStringArray = ["res://assets/sounds/police/door_bang_1.ogg", "res://assets/sounds/police/door_bang_2.ogg",
		"res://assets/sounds/police/door_bang_3.ogg"]
const BREAK_FILE: String = "res://assets/sounds/police/glass_break.ogg"
const RATTLE_FILE: String = "res://assets/sounds/night/board_rattle.wav"
## Distances at the window are counted outwards from the glass (`ClubhouseRoom.glass_depth`), so they hold for any
## thickness of the wall. The cracks lie just inside the glass: this far on the room's side of it.
const CRACK_INSIDE_GLASS: float = 0.01
const CRACK_WIDTH: float = 0.004
const CRACK_COLOR: Color = Color(0.86, 0.93, 1.0)
## Where each blow lands on the pane (right, up from its middle), and how many cracks of what reach it leaves.
const BLOWS: Array[Dictionary] = [
	{"at": Vector2(-0.14, -0.05), "cracks": 7, "reach": 0.24},
	{"at": Vector2(0.11, 0.07), "cracks": 12, "reach": 0.5},
]
## The hands before the break: waiting this far outside the glass, on the glass at a blow.
const HANDS_BACK: float = 0.185
const HANDS_ON_GLASS: float = 0.035
const BLOW_SECONDS: float = 0.28
## The arms inside: how deep they grope and lunge (m into the room), how far to the sides they follow, how near
## somebody must come for a lunge, how long one takes and the pauses between lunges and between rattles (s).
const GROPE_DEPTH: float = 0.34
const LUNGE_DEPTH: float = 0.64
const REACH_SIDE: float = 0.30
const LUNGE_NEAR: float = 1.45
const LUNGE_SECONDS: float = 0.7
const LUNGE_GAP: Vector2 = Vector2(2.6, 4.4)
const RATTLE_GAP: Vector2 = Vector2(2.8, 5.5)
## Where the body stands once the pane is gone (m outside the glass's plane): leaning in, and at a lunge. The hands'
## goal stays within ARM_REACH of the body, counted from the glass too (see `_grope`).
const ARM_REACH: float = 0.325
const LEAN_STAND: float = 0.245
const LUNGE_STAND: float = 0.105
## How much of their depth the arms keep when every board is up but the last.
const BOARDED_DEPTH: float = 0.3
## The view's jolt (the camera's offset, m) at a blow, at the break and at a lunge.
const SHAKE_BLOW: float = 0.004
const SHAKE_BREAK: float = 0.022
const SHAKE_LUNGE: float = 0.012

## Blows on the glass so far, the pane is in, the boards hold, lunges made (for the test).
var blows: int = 0
var broken: bool = false
var sealed: bool = false
var lunges: int = 0
var shake: float = 0.0
## True on a joined player's computer.
var mirror: bool = false
## Everybody the arms may go for: a function that gives their bodies (an Array of Node3D). Without one there is only
## this computer's own player, whose view the scene also shakes.
var everybody: Callable = Callable()

var _yard: NightYard = null
var _boards: NightBoards = null
var _player: PlayerController = null
var _audio: FinaleAudio = null
var _speaker: AudioStreamPlayer3D = null
var _figure: ZombieActor = null
var _cracks: MeshInstance3D = null
var _crack_points: PackedVector3Array = PackedVector3Array()
var _chunks: CPUParticles3D = null
var _centre: Vector3 = Vector3.ZERO
var _inward: Vector3 = Vector3.FORWARD
var _right: Vector3 = Vector3.RIGHT
var _half: Vector2 = Vector2(0.45, 0.45)
var _clock: float = 0.0
var _blow_left: float = 0.0
var _stand_y: float = 0.0
var _stand_at: Vector3 = Vector3.ZERO
var _lunge_t: float = -1.0
var _lunge_strength: float = 1.0
var _lunge_wait: float = 0.0
var _rattle_wait: float = 3.0
var _shook: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(yard: NightYard, boards: NightBoards, player: PlayerController) -> void:
	_yard = yard
	_boards = boards
	_player = player
	_centre = boards.centre()
	_inward = boards.inward().normalized()
	_right = Vector3.UP.cross(_inward).normalized()
	_half = boards.opening() * 0.5
	_rng.seed = 7411
	_audio = FinaleAudio.new()
	_audio.name = "WindowAudio"
	add_child(_audio)
	_speaker = AudioStreamPlayer3D.new()
	_speaker.name = "Speaker"
	_speaker.unit_size = 4.0
	_speaker.max_distance = 24.0
	_speaker.max_polyphony = 4
	add_child(_speaker)
	_speaker.global_position = _centre
	_build_chunks()


## A blow on the glass from outside: the figure is there (it comes with the first one), the pane cracks.
func blow() -> void:
	if broken or mirror:
		return
	net_out.emit(&"blow", [blows, _rng.state], 0)
	_show_blow()


func _show_blow() -> void:
	_come()
	var spec: Dictionary = BLOWS[mini(blows, BLOWS.size() - 1)]
	blows += 1
	_blow_left = BLOW_SECONDS
	_play_file(THUMP_FILES[_rng.randi_range(0, THUMP_FILES.size() - 1)], 2.0, _rng.randf_range(1.15, 1.3))
	if blows >= 2:
		_audio.play_at(&"hit_glass", _centre, -1.0, _rng.randf_range(0.95, 1.05), 4.0)
	_add_cracks(spec["at"], int(spec["cracks"]), float(spec["reach"]))
	shake = maxf(shake, SHAKE_BLOW * float(blows))


## The pane comes in and the arms with it.
func break_in() -> void:
	if broken or mirror:
		return
	net_out.emit(&"break", [_rng.state], 0)
	_show_break()


func _show_break() -> void:
	broken = true
	_come()
	_boards.break_glass()
	if _cracks != null:
		_cracks.queue_free()
		_cracks = null
	_chunks.restart()
	_chunks.emitting = true
	_play_file(BREAK_FILE, 3.0, _rng.randf_range(0.95, 1.03))
	_audio.play_at(&"z_screech_1" if _rng.randf() < 0.5 else &"z_screech_2", _centre, 1.0, _rng.randf_range(0.92, 1.02), 5.0)
	shake = maxf(shake, SHAKE_BREAK)
	_yard.reach_through_window(_centre, _inward)
	if mirror:
		return
	# From now on the scene moves the body itself (it leans into the wall's opening, where its own steps would
	# not let it).
	if _figure != null:
		_stand_y = _figure.global_position.y
		_stand_at = _figure.global_position
		_figure.collision_mask = 0          # the wall and the step no longer hold it: `_physics_process` does
		process_physics_priority = 100      # after the body's own step, so that its place is this scene's
	# The arms shoot in at once.
	_lunge_t = 0.0
	_lunge_strength = 1.0
	_lunge_wait = _rng.randf_range(LUNGE_GAP.x, LUNGE_GAP.y)


## Every board holds: the arms are shut out (the game leaves the hands on the boards from outside).
func seal() -> void:
	if mirror:
		return
	sealed = true
	net_out.emit(&"seal", [], 0)
	if _figure != null and broken:
		var back: Vector3 = _centre - _inward * _yard.window_stand()
		_figure.global_position = Vector3(back.x, _stand_y, back.z)
		_figure.velocity = Vector3.ZERO
		_figure.collision_mask = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PLAYER


## What the host says (multiplayer contract). `_rng.state` comes along, so the cracks and the sounds are the same.
func net_in(what: StringName, args: Array, _from: int) -> void:
	if not mirror:
		return
	match what:
		&"blow":
			blows = int(args[0])
			_rng.state = int(args[1])
			_show_blow()
		&"break":
			if not broken:
				_rng.state = int(args[0])
				_show_break()
		&"seal":
			sealed = true
		&"lunge":
			_rng.state = int(args[1])
			_show_lunge(float(args[0]) >= 1.0)


## The body at the window, null before the first blow.
func figure() -> ZombieActor:
	return _figure


func _come() -> void:
	if _figure == null and _yard != null:
		_figure = _yard.stand_at_window(_centre, _inward)


func _process(delta: float) -> void:
	_clock += delta
	_tick_shake(delta)
	if mirror or sealed or _figure == null or not _figure.is_active() or _figure.action == null:
		return
	if not broken:
		# Waiting at the glass; the hands land on it with each blow.
		_blow_left = maxf(_blow_left - delta, 0.0)
		var out: float = _yard.glass_depth() + (HANDS_ON_GLASS if _blow_left > 0.0 else HANDS_BACK)
		var spec: Dictionary = BLOWS[clampi(blows - 1, 0, BLOWS.size() - 1)]
		var at: Vector2 = spec["at"]
		_figure.action.reach = 1.0 if _blow_left > 0.0 else 0.7
		_figure.action.reach_point = _centre + _right * at.x + Vector3.UP * at.y - _inward * out
		return
	_grope(delta)


## The arms go for whoever is in the room: after their chest as far as the hole lets them, never still, and all
## the way in when somebody comes near.
func _grope(delta: float) -> void:
	var to: Vector3 = nearest_player().global_position + Vector3.UP * 1.25 - _centre
	var near: bool = _is_near(to)
	_lunge_wait -= delta
	_rattle_wait -= delta
	if _lunge_t < 0.0 and near and _lunge_wait <= 0.0:
		_lunge_t = 0.0
		_lunge_strength = 1.0
		_lunge_wait = _rng.randf_range(LUNGE_GAP.x, LUNGE_GAP.y)
		net_out.emit(&"lunge", [_lunge_strength, _rng.state], 0)
		_show_lunge(true)
	elif _lunge_t < 0.0 and _rattle_wait <= 0.0:
		# Nobody near: it throws itself at the frame now and then all the same.
		_rattle_wait = _rng.randf_range(RATTLE_GAP.x, RATTLE_GAP.y)
		_lunge_t = 0.0
		_lunge_strength = 0.45
		net_out.emit(&"lunge", [_lunge_strength, _rng.state], 0)
		_show_lunge(false)
	var lunge: float = 0.0
	if _lunge_t >= 0.0:
		_lunge_t += delta / LUNGE_SECONDS
		# Out fast, back slowly.
		lunge = (smoothstep(0.0, 0.18, _lunge_t) * (1.0 - smoothstep(0.45, 1.0, _lunge_t))) * _lunge_strength
		if _lunge_t >= 1.0:
			_lunge_t = -1.0
	var open: float = lerpf(1.0, BOARDED_DEPTH, float(_boards.boards_up) / float(maxi(_boards.slots - 1, 1)))
	var depth: float = maxf(lerpf(GROPE_DEPTH, LUNGE_DEPTH, lunge) * open, 0.06)
	var side: float = clampf(to.dot(_right), -REACH_SIDE, REACH_SIDE) + sin(_clock * 2.3) * 0.07 + sin(_clock * 5.1) * 0.03
	# For the face, not the chest: arms that go level are seen in the window, arms that go down hang at the hips.
	var up: float = clampf(to.y + 0.3, -0.02, 0.16) + sin(_clock * 3.1 + 1.0) * 0.06
	# The body leans into the hole (the pane is gone) and throws itself in with a lunge; less as the boards go up.
	var glass: float = _yard.glass_depth()
	var out: float = lerpf(_yard.window_stand(), glass + lerpf(LEAN_STAND, LUNGE_STAND, lunge), open)
	# The hands' goal stays within an arm's length of the body (an assumption that a goal far out of reach poses
	# the arms worse; not measured).
	depth = minf(depth, glass + ARM_REACH - out)
	_figure.action.reach = 1.0
	_figure.action.reach_point = _centre + _right * side + Vector3.UP * up + _inward * depth
	var stand: Vector3 = _centre - _inward * out + _right * side * 0.35
	_stand_at = Vector3(stand.x, _stand_y, stand.z)


## The one of `everybody` nearest to the window.
func nearest_player() -> Node3D:
	var best: Node3D = _player
	if not everybody.is_valid():
		return best
	var best_gap: float = INF
	for body: Node3D in everybody.call():
		if not is_instance_valid(body) or not body.is_inside_tree():
			continue
		var gap: float = body.global_position.distance_squared_to(_centre)
		if gap < best_gap:
			best_gap = gap
			best = body
	return best


## `to`: from the window's middle to somebody's chest.
func _is_near(to: Vector3) -> bool:
	return to.dot(_inward) < LUNGE_NEAR and absf(to.dot(_right)) < 1.0


## The sound of a lunge, at somebody (`at_player`) or at the frame; the view jolts for the one who stands there.
func _show_lunge(at_player: bool) -> void:
	if at_player:
		lunges += 1
		if _is_near(_player.global_position + Vector3.UP * 1.25 - _centre):
			shake = maxf(shake, SHAKE_LUNGE)
		_audio.play_at(StringName("z_attack_%d" % _rng.randi_range(1, 5)), _centre, 0.0, _rng.randf_range(0.92, 1.05), 4.0)
		_play_file(RATTLE_FILE, -2.0, _rng.randf_range(0.9, 1.1))
	else:
		_audio.play_at(StringName("z_snarl_%d" % _rng.randi_range(1, 4)), _centre, -2.0, _rng.randf_range(0.92, 1.05), 4.0)
		_play_file(RATTLE_FILE, -6.0, _rng.randf_range(0.95, 1.15))


## Once the pane is gone the body is held where the scene wants it, after its own physics step.
func _physics_process(_delta: float) -> void:
	if broken and not sealed and not mirror and _figure != null and _figure.is_active():
		_figure.global_position = _stand_at
		_figure.velocity = Vector3.ZERO


func _tick_shake(delta: float) -> void:
	var camera: Camera3D = _player.active_camera() if _player != null else null
	if camera == null:
		return
	if shake > 0.0005:
		camera.h_offset = _rng.randf_range(-1.0, 1.0) * shake
		camera.v_offset = _rng.randf_range(-1.0, 1.0) * shake
		shake *= exp(-9.0 * delta)
		_shook = true
	elif _shook:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		shake = 0.0
		_shook = false


func _play_file(path: String, volume_db: float, pitch: float) -> void:
	if not ResourceLoader.exists(path):
		return
	_speaker.stream = load(path) as AudioStream
	_speaker.volume_db = volume_db
	_speaker.pitch_scale = pitch
	_speaker.play()


## Cracks from a blow at `at` (the pane's own right and up, from its middle): thin bright lines that wander and
## fork, kept inside the pane.
func _add_cracks(at: Vector2, count: int, reach: float) -> void:
	var limit: Vector2 = _half - Vector2(0.03, 0.03)
	for index: int in range(count):
		var heading: float = TAU * (float(index) + _rng.randf_range(-0.3, 0.3)) / float(count)
		var here: Vector2 = at
		var step: float = reach * _rng.randf_range(0.5, 1.0) / 5.0
		for _part: int in range(5):
			heading += _rng.randf_range(-0.45, 0.45)
			var next: Vector2 = (here + Vector2(cos(heading), sin(heading)) * step * _rng.randf_range(0.7, 1.3)).clamp(-limit, limit)
			_crack_segment(here, next)
			if _rng.randf() < 0.3:
				var fork: float = heading + (0.9 if _rng.randf() < 0.5 else -0.9)
				_crack_segment(next, (next + Vector2(cos(fork), sin(fork)) * step * 0.7).clamp(-limit, limit))
			here = next
	if _cracks == null:
		_cracks = MeshInstance3D.new()
		_cracks.name = "Cracks"
		_cracks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_cracks)
		_cracks.global_transform = Transform3D(Basis(_right, Vector3.UP, _inward), _centre - _inward * (_yard.glass_depth() - CRACK_INSIDE_GLASS))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _crack_points
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.albedo_color = CRACK_COLOR
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, look)
	_cracks.mesh = mesh


func _crack_segment(from: Vector2, to: Vector2) -> void:
	var along: Vector2 = to - from
	if along.length() < 0.004:
		return
	var across: Vector2 = Vector2(-along.y, along.x).normalized() * CRACK_WIDTH * 0.5
	var a: Vector3 = Vector3(from.x + across.x, from.y + across.y, 0.0)
	var b: Vector3 = Vector3(from.x - across.x, from.y - across.y, 0.0)
	var c: Vector3 = Vector3(to.x, to.y, 0.0)          # a crack ends in a point
	_crack_points.append_array([a, b, c])


## The big pieces of the pane that fly into the room (the fine glitter is `NightBoards.break_glass`).
func _build_chunks() -> void:
	_chunks = CPUParticles3D.new()
	_chunks.name = "Chunks"
	_chunks.amount = 26
	_chunks.lifetime = 1.6
	_chunks.one_shot = true
	_chunks.explosiveness = 1.0
	_chunks.emitting = false
	_chunks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_chunks.emission_box_extents = Vector3(_half.x * 0.8, _half.y * 0.8, 0.01)
	_chunks.direction = Vector3(0.0, 0.15, 1.0)
	_chunks.spread = 32.0
	_chunks.initial_velocity_min = 1.6
	_chunks.initial_velocity_max = 4.8
	_chunks.gravity = Vector3(0.0, -9.0, 0.0)
	_chunks.scale_amount_min = 0.5
	_chunks.scale_amount_max = 1.7
	_chunks.particle_flag_align_y = true
	var piece: PrismMesh = PrismMesh.new()
	piece.size = Vector3(0.055, 0.085, 0.003)
	var look: StandardMaterial3D = StandardMaterial3D.new()
	look.albedo_color = Color(0.78, 0.88, 1.0)
	look.metallic = 0.3
	look.roughness = 0.15
	look.emission_enabled = true
	look.emission = Color(0.6, 0.75, 1.0)
	look.emission_energy_multiplier = 0.12
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	piece.material = look
	_chunks.mesh = piece
	add_child(_chunks)
	_chunks.global_transform = Transform3D(Basis(_right, Vector3.UP, _inward), _centre + _inward * 0.04)
