class_name ArrivalScene
extends Node3D
## The arrival at the clubhouse as the title screen shows it (plan_flow_vecera, block 2, step 2e; the camera by
## plan_prichod_ladeni, 2026-12-10): the player's character walks in from the lane through the gate to the door, the
## key, the door opens. The camera does not follow the character: once the character is in the frame, the camera
## leaves the menu's view on one rail of its own, comes up behind the character, drifts past its shoulder through the
## open door and stops in the dark room; from the doorway on the picture is the player's own eyes. The look turns
## once, slowly, and ends on the neon as it comes on. `ArrivalIntro` keeps the states, the times and the one-shot
## events; this node moves the character, the camera, the gate, the door and the lights by them.
##
## Everything is a function of the intro's clock, so the scene can be skipped (`skip()`) and stepped by a test
## (`auto = false`, then `advance()`). It ends with `finished`; the title screen then hands the evening over to the
## game scene, with the player at `stand_point()` looking at `look_point()`.
##
## Add it under the same parent as the room and the arena, then call `setup()`.

## The intro reached its end: the player stands in the lit room, the view is in the character's eyes.
signal finished(skipped: bool)
## Something to hear happened at a place in the world (the events of `ArrivalIntro` and each step in the snow).
signal cue(id: StringName, at: Vector3)

const STEP_CUE: StringName = &"step"
## Seconds each state lasts; about 21 s in all.
const DURATIONS: Dictionary[ArrivalIntro.State, float] = {
	ArrivalIntro.State.FADE_ITEMS: 1.5,
	ArrivalIntro.State.WALK: 6.6,
	ArrivalIntro.State.DOOR: 3.0,
	ArrivalIntro.State.INSIDE: 3.6,
	ArrivalIntro.State.LIGHT: 5.0,
	ArrivalIntro.State.FIRST_PERSON: 1.2,
}
## The walk starts this far down the lane side of the gate's outside point, out of the menu's frame.
const START_BEYOND_GATE: float = 0.5
## Where the character stops on the porch: metres outside the door's wall, and aside from the door's middle, away
## from the lock, which leaves the camera room to pass on the lock's side.
const DOOR_STAND_DEPTH: float = 0.72
const DOOR_STAND_ASIDE: float = 0.10
## The walk slows down over this last share of its way.
const WALK_TAIL: float = 0.14
const TURN_SPEED: float = 3.8             # rad/s
const GATE_SEC: float = 1.4
const DOOR_OPEN_SEC: float = 1.1
const DOOR_SHUT_SEC: float = 0.9
## The pendant's old bulb: a dim glow at the click, then it warms up over this long.
const BULB_FIRST_GLOW: float = 0.10
const BULB_WARM_SEC: float = 2.4
## The fairy lights and the arcade come on a little after the pendant.
const FAIRY_DELAY: float = 0.45
const FAIRY_SEC: float = 1.5
const ARCADE_DELAY: float = 0.9
const ARCADE_SEC: float = 1.2
const LIT_LIGHTS: PackedStringArray = ["pendant", "fairy", "arcade"]

## The camera's rail. It leaves the menu's view when the character is this far inside the gate.
const RAIL_FROM_Z_AHEAD: float = 1.8
## The rail's points after the menu's view, as offsets from the door's centre on the floor (x along the wall towards
## the lock and the switch, y up, z into the room). A y of 0 means the height of the eyes.
## Behind the character on the path, above the snow there:
const RAIL_PATH: Vector3 = Vector3(0.50, 1.55, -4.10)
## Nearer, coming down to the eyes' height:
const RAIL_NEAR: Vector3 = Vector3(0.42, 0.12, -2.20)
## Beside the character at the door, on the lock's side:
const RAIL_BESIDE: Vector3 = Vector3(0.28, 0.0, -0.72)
## Where the player stands inside at the end (a floor point); the rail ends in the eyes there.
const STAND: Vector3 = Vector3(0.40, 0.0, 1.34)
## The camera stops this long before the click's state (LIGHT) starts.
const ARRIVE_BEFORE_LIGHT: float = 0.4
## What the camera looks at, one slow turn: the door, the middle of the dark room, the neon. It rests on the neon at
## this share of LIGHT.
const LOOK_DOOR: Vector3 = Vector3(0.0, 1.35, 0.0)
const LOOK_DARK: Vector3 = Vector3(0.9, 1.25, 3.6)
const LOOK_SETTLED: float = 0.66
## How fast the camera settles on the rail's point and on what it looks at (1/s).
const EYE_SETTLE: float = 6.0
const AIM_SETTLE: float = 3.0
const FOV_MENU: float = 52.0
const FOV_EYES: float = 78.0              # the first-person camera's (`PlayerController`)
## The character is hidden once the camera is this far past it (it is out of the frame then).
const HIDDEN_WHEN_PASSED: float = 0.15
const RAIL_SAMPLES: int = 64              # per piece of a rail, for measuring its length
## Fresh footprints from the gate to the porch, one for every step.
const STEP_LENGTH: float = 0.62
const STEP_ASIDE: float = 0.085
const PRINT_SIZE: Vector2 = Vector2(0.12, 0.28)
const PRINT_COLOR: Color = Color(0.05, 0.07, 0.13, 0.62)
const PRINT_MOST: int = 64

## The intro's states, times and events.
var intro: ArrivalIntro = ArrivalIntro.new()
## Runs by itself every frame; a test turns this off and calls `advance()`.
var auto: bool = true
## The menu's own view this frame (the title screen sets it): the camera starts from it.
var menu_eye: Vector3 = Vector3.ZERO
var menu_target: Vector3 = Vector3.FORWARD
## The character (hidden until the walk starts).
var body: PlayerController = null

var _room: ClubhouseRoom = null
var _arena: FinaleArena = null
var _night: YardNight = null
var _camera: Camera3D = null
var _reach: CharacterArmReach = null
var _prints: MultiMesh = null
var _print_count: int = 0
var _last_print: Vector3 = Vector3.ZERO
var _start: Vector3 = Vector3.ZERO
var _door_stand: Vector3 = Vector3.ZERO
var _door_floor: Vector3 = Vector3.ZERO     # the door's centre on the floor
var _lock: Vector3 = Vector3.ZERO
var _switch: Vector3 = Vector3.ZERO
var _stand: Vector3 = Vector3.ZERO          # where the player stands inside at the end (floor)
var _stand_eyes: Vector3 = Vector3.ZERO     # the eyes there, looking at the neon
var _neon: Vector3 = Vector3.ZERO
var _yaw: float = 0.0
var _gate: float = 0.0
var _gate_goal: float = 0.0
var _door: float = 0.0
var _door_goal: float = 0.0
var _lit_since: float = -1.0                # the intro's clock at the click; negative: not yet
var _rail_since: float = -1.0               # the intro's clock when the camera left the menu's view
var _eye_rail: Rail = null
var _aim_rail: Rail = null
var _eye: Vector3 = Vector3.ZERO
var _aim: Vector3 = Vector3.ZERO
var _camera_live: bool = false
var _passed: bool = false                  # the camera is past the character, which is hidden from then on
var _done: bool = false


func setup(room: ClubhouseRoom, arena: FinaleArena, night: YardNight, camera: Camera3D, look: CharacterAppearance) -> void:
	_room = room
	_arena = arena
	_night = night
	_camera = camera
	intro.durations = DURATIONS.duplicate()
	intro.event_fired.connect(_on_event)
	intro.state_changed.connect(_on_state_changed)
	_measure()

	body = PlayerController.new()
	body.name = "Arriver"
	body.has_view = false
	body.appearance = look if look != null else CharacterAppearance.new()
	add_child(body)
	# Moved by this scene, not by physics.
	body.set_physics_process(false)
	body.collision_layer = 0
	body.collision_mask = 0
	body.visible = false
	# The eyes at the end: the rail stops exactly where the game's first-person view starts.
	body.place_at(_stand, _neon - _stand)
	body.look_at_point(_neon)
	_stand_eyes = body.eye_position()
	body.place_at(_start, Vector3.FORWARD)
	var skeleton: Skeleton3D = body.rig.get_skeleton()
	if skeleton != null:
		_reach = CharacterArmReach.new()
		_reach.name = "ArmReach"
		skeleton.add_child(_reach)
	_build_prints()


func is_running() -> bool:
	return intro.is_running()


## "Nový večer": the intro leaves the menu. Returns whether it started.
func start() -> bool:
	return intro.start()


## Jumps to the end: the room lit, the door shut, the view in the character's eyes.
func skip() -> bool:
	return intro.skip()


## Where the player stands when the intro ends (a floor point), and what the eyes look at.
func stand_point() -> Vector3:
	return _stand


func look_point() -> Vector3:
	return _neon


## Whether the camera has left the menu's view and rides its rail (for the look test's smoothness numbers).
func on_rail() -> bool:
	return _rail_since >= 0.0


func _process(delta: float) -> void:
	if auto:
		advance(delta)


## Runs the scene on by `delta` seconds.
func advance(delta: float) -> void:
	if _done or not intro.is_running():
		return
	intro.advance(delta)
	if _done:
		return
	_update_levels(delta)
	_update_body(delta)
	_update_camera(delta)


# --------------------------------------------------------------------------------------------
# The places
# --------------------------------------------------------------------------------------------

func _measure() -> void:
	var gate_outside: Vector3 = _arena.point("gate_outside")
	_start = gate_outside + Vector3(0.0, 0.0, START_BEYOND_GATE)
	_door_floor = _room.door_outside(0.0)
	var door: Dictionary = _room.data.get("door", {})
	var leaf: Array = door.get("transform", [])
	# The lock is on the side away from the hinge, on the door's outer face.
	var hinge_x: float = float(leaf[9]) if leaf.size() >= 12 else _door_floor.x - _room.door_width() * 0.5
	_lock = Vector3(_door_floor.x - (hinge_x - _door_floor.x) * 0.80, 1.0, _room.door_outside(0.18).z)
	_switch = ClubhouseRoom._vec(_room.data.get("light_switch", {}).get("center", [-1.27, 1.12, 3.69]))
	_neon = ClubhouseRoom._vec(_room.data.get("neon", {}).get("center", [0.0, 2.03, -3.64]))
	_door_stand = _from_door(Vector3(-DOOR_STAND_ASIDE, 0.0, -DOOR_STAND_DEPTH))
	_stand = _from_door(STAND)


## A point given as an offset from the door's centre on the floor: x along the wall towards the switch, z into the room.
func _from_door(offset: Vector3) -> Vector3:
	var inward: Vector3 = (_room.door_inside(1.0) - _door_floor).normalized()
	var along: Vector3 = Vector3(signf(_switch.x - _door_floor.x), 0.0, 0.0)
	return _door_floor + along * offset.x + Vector3.UP * offset.y + inward * offset.z


# --------------------------------------------------------------------------------------------
# The events, the gate, the door and the lights
# --------------------------------------------------------------------------------------------

func _on_event(event: StringName, skipped: bool) -> void:
	var at: Vector3 = _door_floor + Vector3.UP
	match event:
		&"gate_open":
			_gate_goal = 1.0
			at = _arena.point("gate_middle") + Vector3.UP
		&"gate_shut":
			_gate_goal = 0.0
			at = _arena.point("gate_middle") + Vector3.UP
		&"door_unlock":
			at = _lock
		&"door_open":
			_door_goal = 1.0
		&"door_shut":
			_door_goal = 0.0
		&"lights_on":
			_lit_since = intro.elapsed()
			at = _switch
		&"neon_on":
			at = _neon
			if skipped:
				_room.set_light_level("neon", 1.0)
			else:
				_room.switch_light("neon", true)
	if not skipped:
		cue.emit(event, at)


func _on_state_changed(_from: ArrivalIntro.State, to: ArrivalIntro.State) -> void:
	if to == ArrivalIntro.State.WALK:
		body.visible = true
		_last_print = _start
	elif to == ArrivalIntro.State.CONTROL:
		_finish()


func _update_levels(delta: float) -> void:
	_gate = move_toward(_gate, _gate_goal, delta / GATE_SEC)
	_arena.set_gate_open(smoothstep(0.0, 1.0, _gate))
	_door = move_toward(_door, _door_goal, delta / (DOOR_OPEN_SEC if _door_goal > _door else DOOR_SHUT_SEC))
	_room.set_door_open(_door)
	if _lit_since >= 0.0:
		_apply_light(intro.elapsed() - _lit_since)


## The room's light `since` seconds after the click of the wall switch.
func _apply_light(since: float) -> void:
	_room.set_lamp_level(BULB_FIRST_GLOW + (1.0 - BULB_FIRST_GLOW) * smoothstep(0.0, 1.0, since / BULB_WARM_SEC))
	_room.set_light_level("fairy", smoothstep(0.0, 1.0, (since - FAIRY_DELAY) / FAIRY_SEC))
	_room.set_light_level("arcade", smoothstep(0.0, 1.0, (since - ARCADE_DELAY) / ARCADE_SEC))
	_night.sync_window_light()


## The end: everything as if the whole intro had played, the view exactly in the character's eyes.
func _finish() -> void:
	_done = true
	_gate = 0.0
	_door = 0.0
	_arena.set_gate_open(0.0)
	_room.set_door_open(0.0)
	_apply_light(1000.0)
	if _room.get_light_level("neon") < 1.0 and intro.was_skipped:
		_room.set_light_level("neon", 1.0)
	body.visible = true
	if _reach != null:
		_reach.weight = 0.0
	body.place_at(_stand, _neon - _stand)
	body.look_at_point(_neon)
	body.rig.set_head_hidden(true)
	_camera.fov = FOV_EYES
	_camera.look_at_from_position(body.eye_position(), _neon)
	finished.emit(intro.was_skipped)


# --------------------------------------------------------------------------------------------
# The character
# --------------------------------------------------------------------------------------------

func _update_body(delta: float) -> void:
	if _done:
		return
	var state: ArrivalIntro.State = intro.state()
	var progress: float = intro.state_progress()
	if state == ArrivalIntro.State.FADE_ITEMS:
		return
	var before: Vector3 = body.global_position
	# From the door on the character stays where it stood: the camera has left it behind, out of the frame.
	var place: Vector3 = _door_stand
	var facing: Vector3 = _door_floor - _door_stand
	var reach: float = 0.0
	match state:
		ArrivalIntro.State.WALK:
			place = _start.lerp(_door_stand, _glide(progress, WALK_TAIL))
			facing = _door_stand - _start
		ArrivalIntro.State.DOOR:
			# The key goes into the lock, then the hand pushes the door.
			reach = _bump(progress, 0.03, 0.16, 0.34, 0.50)
	facing.y = 0.0
	place.y = _ground(place, before.y)
	var goal_yaw: float = atan2(-facing.x, -facing.z)
	_yaw = goal_yaw if delta > 0.2 else rotate_toward(_yaw, goal_yaw, TURN_SPEED * delta)
	body.place_at(place, Vector3(-sin(_yaw), 0.0, -cos(_yaw)))
	body.visible = not _passed
	if _reach != null:
		_reach.target = _lock
		_reach.weight = reach

	# The legs follow the way really made.
	var rig: CharacterRig = body.rig
	var speed: float = Vector2(place.x - before.x, place.z - before.z).length() / delta if delta > 0.0 and delta <= 0.2 else 0.0
	if speed > 0.25:
		if rig.get_current_anim() != CharacterRig.ANIM_WALK_LOOP:
			rig.play_anim(CharacterRig.ANIM_WALK_LOOP, 0.15)
		rig.set_animation_speed(clampf(speed / (PlayerController.WALK_CLIP_SPEED * rig.stride_scale()), 0.6, 2.4))
	elif rig.get_current_anim() != CharacterRig.ANIM_IDLE_STAND:
		rig.play_anim(CharacterRig.ANIM_IDLE_STAND, 0.25)
		rig.set_animation_speed(1.0)
	if state == ArrivalIntro.State.WALK:
		_leave_prints(place)


## 0..1 along a way at an even pace that slows to a stop over the last `tail` share of the time.
static func _glide(progress: float, tail: float) -> float:
	var pace: float = 1.0 / (1.0 - tail * 0.5)
	if progress <= 1.0 - tail:
		return pace * progress
	var into: float = (progress - (1.0 - tail)) / tail
	return pace * (1.0 - tail) + pace * tail * (into - into * into * 0.5)


## Rises over a..b, holds, falls over c..d.
static func _bump(progress: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a, b, progress) * (1.0 - smoothstep(c, d, progress))


## The height of the snow or the porch under a point near the height `near`.
func _ground(place: Vector3, near: float) -> float:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			Vector3(place.x, near + 0.9, place.z), Vector3(place.x, near - 1.2, place.z))
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else near


# --------------------------------------------------------------------------------------------
# Footprints
# --------------------------------------------------------------------------------------------

func _build_prints() -> void:
	var gradient: Gradient = Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	gradient.add_point(0.55, Color(1.0, 1.0, 1.0, 0.9))
	var soft: GradientTexture2D = GradientTexture2D.new()
	soft.gradient = gradient
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.width = 32
	soft.height = 32
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = PRINT_COLOR
	material.albedo_texture = soft
	var sole: PlaneMesh = PlaneMesh.new()
	sole.size = PRINT_SIZE
	sole.material = material
	_prints = MultiMesh.new()
	_prints.transform_format = MultiMesh.TRANSFORM_3D
	_prints.mesh = sole
	_prints.instance_count = PRINT_MOST
	_prints.visible_instance_count = 0
	var holder: MultiMeshInstance3D = MultiMeshInstance3D.new()
	holder.name = "Footprints"
	holder.multimesh = _prints
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.custom_aabb = AABB(Vector3(-6.0, -1.0, 2.0), Vector3(8.0, 2.0, 16.0))
	add_child(holder)


## A print, and a step to hear, for every step between the gate and the porch's edge.
func _leave_prints(place: Vector3) -> void:
	var gate_z: float = _arena.point("gate_middle").z
	var porch_z: float = _room.door_outside(float(_room.data.get("door", {}).get("porch_depth", 1.46))).z
	while _last_print.distance_to(place) >= STEP_LENGTH:
		_last_print = _last_print.move_toward(place, STEP_LENGTH)
		if _last_print.z > gate_z + 1.0 or _last_print.z < porch_z + 0.1 or _print_count >= PRINT_MOST:
			continue
		var side: float = STEP_ASIDE if _print_count % 2 == 0 else -STEP_ASIDE
		var spot: Vector3 = _last_print + Vector3(side, 0.0, 0.0)
		spot.y = _ground(spot, place.y) + 0.014
		_prints.set_instance_transform(_print_count, Transform3D(Basis(Vector3.UP, _yaw), spot))
		_print_count += 1
		_prints.visible_instance_count = _print_count
		cue.emit(STEP_CUE, spot)


# --------------------------------------------------------------------------------------------
# The camera
# --------------------------------------------------------------------------------------------

func _update_camera(delta: float) -> void:
	if _done:
		return
	var state: ArrivalIntro.State = intro.state()
	if _rail_since < 0.0:
		var in_frame: bool = state == ArrivalIntro.State.WALK \
				and body.global_position.z < _arena.point("gate_middle").z - RAIL_FROM_Z_AHEAD
		if in_frame or (state != ArrivalIntro.State.FADE_ITEMS and state != ArrivalIntro.State.WALK):
			_rail_since = intro.elapsed()
			_lay_rails()
	if _rail_since < 0.0:
		# Still the menu's own view.
		_camera.fov = FOV_MENU
		_camera.look_at_from_position(menu_eye, menu_target)
		return
	# One eased move along the rail, one eased turn of the look: no stops on the way, no steps in speed.
	var clock: float = intro.elapsed()
	var light_from: float = _state_start(ArrivalIntro.State.LIGHT)
	var arrive_at: float = light_from - ARRIVE_BEFORE_LIGHT
	var settled_at: float = light_from + intro.duration_of(ArrivalIntro.State.LIGHT) * LOOK_SETTLED
	var move: float = _ease((clock - _rail_since) / maxf(arrive_at - _rail_since, 0.001))
	var turn: float = _ease((clock - _rail_since) / maxf(settled_at - _rail_since, 0.001))
	var eye: Vector3 = _eye_rail.along(move)
	var aim: Vector3 = _aim_rail.along(turn)
	# A soft follow of the rail's point rounds off what the rail's bends leave in the turn of the look.
	if _camera_live and delta <= 0.2:
		_eye = _eye.lerp(eye, 1.0 - exp(-delta * EYE_SETTLE))
		_aim = _aim.lerp(aim, 1.0 - exp(-delta * AIM_SETTLE))
	else:
		_eye = eye
		_aim = aim
		_camera_live = true
	if not _passed:
		var ahead: Vector3 = (_door_floor - _door_stand)
		ahead.y = 0.0
		_passed = (_eye - body.global_position).dot(ahead.normalized()) > HIDDEN_WHEN_PASSED
	_camera.fov = lerpf(FOV_MENU, FOV_EYES, move)
	_camera.look_at_from_position(_eye, _aim)


## The rails, laid from the menu's view of this moment: where the camera goes and what it looks at.
func _lay_rails() -> void:
	var eyes_up: float = _stand_eyes.y - _stand.y
	var on_path: Vector3 = _from_door(Vector3(RAIL_PATH.x, 0.0, RAIL_PATH.z))
	on_path.y = _ground(on_path, _door_stand.y) + RAIL_PATH.y
	_eye_rail = Rail.new(PackedVector3Array([
		menu_eye,
		on_path,
		_from_door(Vector3(RAIL_NEAR.x, eyes_up + RAIL_NEAR.y, RAIL_NEAR.z)),
		_from_door(Vector3(RAIL_BESIDE.x, eyes_up + RAIL_BESIDE.y, RAIL_BESIDE.z)),
		_stand_eyes,
	]), RAIL_SAMPLES)
	_aim_rail = Rail.new(PackedVector3Array([menu_target, _from_door(LOOK_DOOR), _from_door(LOOK_DARK), _neon]), RAIL_SAMPLES)


## The intro's clock when a state starts.
func _state_start(state: ArrivalIntro.State) -> float:
	var total: float = 0.0
	for each: ArrivalIntro.State in ArrivalIntro.ORDER:
		if each == state:
			break
		total += intro.duration_of(each)
	return total


## 0..1 with no speed and no acceleration at either end.
static func _ease(share: float) -> float:
	var x: float = clampf(share, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


## A smooth curve through points, walked by the share of its length. The tangent at a point follows its two
## neighbours and is scaled by each piece's length, so unevenly spaced points make no loops or overshoots. The curve
## itself is evaluated (not a chain of straight samples), so the direction along it has no kinks.
class Rail:
	extends RefCounted

	var _points: PackedVector3Array = PackedVector3Array()
	var _tangents: PackedVector3Array = PackedVector3Array()
	var _lengths: PackedFloat32Array = PackedFloat32Array()    # the length up to each sample; samples are even in the parameter

	func _init(points: PackedVector3Array, samples_per_piece: int) -> void:
		_points = points
		var last: int = points.size() - 1
		for index: int in range(points.size()):
			var from: Vector3 = points[maxi(index - 1, 0)]
			var to: Vector3 = points[mini(index + 1, last)]
			var span: float = points[index].distance_to(from) + points[index].distance_to(to)
			_tangents.append((to - from) / maxf(span, 0.0001))
		var before: Vector3 = points[0]
		var total: float = 0.0
		_lengths.append(0.0)
		for sample: int in range(1, last * samples_per_piece + 1):
			var here: Vector3 = at(float(sample) / float(samples_per_piece))
			total += before.distance_to(here)
			_lengths.append(total)
			before = here

	## The point at the parameter `param`: 0 is the first point, 1 the second, and so on.
	func at(param: float) -> Vector3:
		var last: int = _points.size() - 1
		var index: int = clampi(int(floor(param)), 0, last - 1)
		var s: float = clampf(param - float(index), 0.0, 1.0)
		var a: Vector3 = _points[index]
		var b: Vector3 = _points[index + 1]
		var length: float = a.distance_to(b)
		var s2: float = s * s
		var s3: float = s2 * s
		return a * (2.0 * s3 - 3.0 * s2 + 1.0) + _tangents[index] * length * (s3 - 2.0 * s2 + s) \
				+ b * (-2.0 * s3 + 3.0 * s2) + _tangents[index + 1] * length * (s3 - s2)

	## The point at the share `share` (0..1) of the rail's length.
	func along(share: float) -> Vector3:
		var count: int = _lengths.size()
		var want: float = _lengths[count - 1] * clampf(share, 0.0, 1.0)
		var per_piece: float = float(count - 1) / float(_points.size() - 1)
		for sample: int in range(1, count):
			if want <= _lengths[sample]:
				var piece: float = _lengths[sample] - _lengths[sample - 1]
				var into: float = (want - _lengths[sample - 1]) / maxf(piece, 0.000001)
				return at((float(sample - 1) + into) / per_piece)
		return _points[_points.size() - 1]
