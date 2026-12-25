class_name PropBody
extends RigidBody3D
## A loose thing in the clubhouse: it lies around, can be carried, put down and thrown, and some break.
##
## Physics and looks only. Who may pick it up, and what happens when it breaks, is decided by the
## world state (`ClubhouseState`); this body follows.

## The body hit something hard enough to break (only when `breakable`). Emitted once.
signal broke(prop: PropBody, impact_speed: float)
## The body hit something hard and stays whole (only kinds in `KNOCK_KINDS`): for its sound. Not more often than
## `KNOCK_GAP_MSEC`.
signal knocked(prop: PropBody, impact_speed: float)
## The carried body got stuck too far from the hands of its carrier.
signal pulled_away(prop: PropBody)

## Speed along the contact normal at which a breakable prop breaks (a fall of about 45 cm).
const BREAK_SPEED: float = 3.0
## Kinds that break without shards of their own in the room's model, and the speed at which they do: a mug stands a
## little more than the vase (a fall of about 60 cm), so one knocked over on a shelf stays whole and one that falls
## off the table or is thrown breaks.
const BREAK_SPEED_OF: Dictionary[String, float] = {"mug": 3.4}
## Kinds that stay whole and say when they hit something this fast (the kettle clangs).
const KNOCK_KINDS: PackedStringArray = ["kettle"]
const KNOCK_SPEED: float = 2.0
const KNOCK_GAP_MSEC: int = 300
const CARRY_GAIN: float = 18.0
const CARRY_MAX_SPEED: float = 8.0
const CARRY_TURN_GAIN: float = 12.0
const CARRY_MAX_STRETCH: float = 1.1
## A thing just picked up turns to the angle of the hands only slowly at first, so it slides out of a
## shelf before it turns (seconds until it turns at full speed).
const CARRY_TURN_DELAY: float = 0.3
## Fastest turn of a carried thing (rad/s); faster turns knock it against shelves and tables.
const CARRY_MAX_TURN_SPEED: float = 8.0
## Friction of a thing lying around, and of a carried one: dragged out of a shelf with friction, a box
## catches on the shelf with its bottom and tips over.
const FRICTION: float = 0.9
const CARRY_FRICTION: float = 0.0
## A mirrored thing glides to where the host has it this fast (per second); a gap this wide it jumps over (m).
const FOLLOW_RATE: float = 18.0
const FOLLOW_JUMP: float = 1.5

## Labels for the prompt: "Vzít <label>".
const LABELS: Dictionary[String, String] = {"log": "polínko", "vase": "vázu", "card_box": "karty", "axe": "sekeru",
		"kettle": "konev", "mug": "hrnek"}
## Props that start stuck in something (the axe with its edge in the chopping block): they do not move, whatever
## bumps into them, until somebody takes them in the hands.
const STUCK_KINDS: PackedStringArray = ["axe", "kettle", "mug"]
## Things that hold water: in the hands they push nothing and catch on nothing, and set down they stand fast. (A kettle
## pressed against the worktop tipped over and fell behind the counter.)
const VESSEL_KINDS: PackedStringArray = ["kettle", "mug"]
const COLLIDES_WITH: int = ClubhouseRoom.PHYSICS_WORLD | ClubhouseRoom.PHYSICS_PROPS | ClubhouseRoom.PHYSICS_PLAYER | ClubhouseRoom.PHYSICS_DOORWAY
const MASSES: Dictionary[String, float] = {"log": 0.9, "vase": 0.8, "card_box": 0.25, "axe": 1.4, "kettle": 1.2, "mug": 0.3}

var prop_id: String = ""
var kind: String = ""
var breakable: bool = false
var break_speed: float = BREAK_SPEED
## Distance from the origin down to the surface the prop stands on when put down upright.
var rest_offset: float = 0.0
## Turn from "upright" (local Y up) to how the prop rests: a flat game box rests on its local -Z face.
var rest_tilt: Basis = Basis.IDENTITY
## Half the size of the prop's bounds: how much room it needs in the hands.
var hold_radius: float = 0.1
## Mesh names of the pieces (one for a plain prop, all shards for a breakable one).
var mesh_names: PackedStringArray = PackedStringArray()

## On a joined player's computer: the host moves the thing, here it follows (`follow`). Only what the own player
## carries moves by itself, so it does not lag behind the view.
var mirror: bool = false

var _follow_to: Transform3D = Transform3D.IDENTITY
var _following: bool = false
## Where the thing was just put (`_just_set`). A key press comes right before the physics reports its last step, and that
## report puts the thing back where the hands held it; so the place is given once more after it.
var _set_at: Transform3D = Transform3D.IDENTITY
var _just_set: bool = false
var _hold_point: Node3D = null
var _carrier: PhysicsBody3D = null
var _previous_velocity: Vector3 = Vector3.ZERO
var _carry_time: float = 0.0
var _broken: bool = false
var _knocks: bool = false
var _knocked_at: int = -KNOCK_GAP_MSEC


## Builds the body from a prop definition of the room (`ClubhouseRoom.prop_definitions()`).
static func create(definition: Dictionary, room: ClubhouseRoom) -> PropBody:
	var body: PropBody = PropBody.new()
	body.prop_id = String(definition["id"])
	body.kind = String(definition["kind"])
	body.name = body.prop_id
	body.breakable = definition.has("shards") or BREAK_SPEED_OF.has(body.kind)
	body.break_speed = BREAK_SPEED_OF.get(body.kind, BREAK_SPEED)
	body._knocks = body.kind in KNOCK_KINDS
	body.mesh_names = room.prop_mesh_names(definition)
	body.mass = MASSES.get(body.kind, 0.5)
	body.collision_layer = ClubhouseRoom.PHYSICS_PROPS
	body.collision_mask = COLLIDES_WITH
	body.continuous_cd = true
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.angular_damp = 1.2
	var surface: PhysicsMaterial = PhysicsMaterial.new()
	surface.friction = FRICTION
	surface.bounce = 0.08
	body.physics_material_override = surface

	var shape_info: Dictionary = definition["shape"]
	var shape: CollisionShape3D = CollisionShape3D.new()
	match String(shape_info["type"]):
		"convex":
			# The hull of the prop's own mesh (a log is a prism, so it lies still on a flat side).
			var mesh: Mesh = room.prop_mesh(body.mesh_names[0])
			var hull: Shape3D = SphereShape3D.new()
			if mesh != null:
				hull = mesh.create_convex_shape(true, false)
			shape.shape = hull
			body.rest_offset = float(shape_info["rest_offset"])
			if mesh != null:
				body.hold_radius = mesh.get_aabb().size.length() * 0.5
		"cylinder_y":
			var upright: CylinderShape3D = CylinderShape3D.new()
			upright.radius = float(shape_info["radius"])
			upright.height = float(shape_info["length"])
			shape.shape = upright
			shape.position = Vector3(0.0, float(shape_info["center_y"]), 0.0)
			body.rest_offset = upright.height * 0.5 - float(shape_info["center_y"])
			body.hold_radius = Vector2(upright.radius * 2.0, upright.height).length() * 0.5
		_:
			var box: BoxShape3D = BoxShape3D.new()
			var size: Array = shape_info["size"]
			box.size = Vector3(float(size[0]), float(size[1]), float(size[2]))
			shape.shape = box
			body.rest_offset = box.size.y * 0.5
			body.hold_radius = box.size.length() * 0.5
			if String(shape_info.get("rest_axis", "y")) == "z":
				body.rest_offset = box.size.z * 0.5
				body.rest_tilt = Basis(Vector3.RIGHT, -PI * 0.5)
	body.add_child(shape)
	for mesh_name: String in body.mesh_names:
		var visual: MeshInstance3D = room.make_prop_visual(mesh_name)
		if visual != null:
			body.add_child(visual)
	body.transform = ClubhouseRoom.transform_from(definition["transform"])
	# Props start exactly where they rest, asleep, so nothing settles or rolls before somebody touches it.
	body.sleeping = true
	if body.kind in STUCK_KINDS:
		body.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		body.freeze = true
	return body


## A kettle or a mug (`VESSEL_KINDS`).
func is_vessel() -> bool:
	return kind in VESSEL_KINDS


func label() -> String:
	return LABELS.get(kind, "věc")


func is_carried() -> bool:
	return _hold_point != null


## Follow `hold_point` (a node in front of the carrier's eyes) until `stop_carry()`.
func start_carry(hold_point: Node3D, carrier: PhysicsBody3D) -> void:
	_hold_point = hold_point
	_carrier = carrier
	_carry_time = 0.0
	_just_set = false
	if is_vessel():
		collision_layer = 0
		collision_mask = 0
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		return
	physics_material_override.friction = CARRY_FRICTION
	freeze = false
	sleeping = false
	gravity_scale = 0.0
	if mirror:
		collision_mask &= ~ClubhouseRoom.PHYSICS_PROPS       # the other things stand still here; the host's copy pushes them
	if _carrier != null:
		add_collision_exception_with(_carrier)


## Let go with this velocity (zero = dropped).
func stop_carry(velocity: Vector3) -> void:
	if _carrier != null and not is_vessel():
		remove_collision_exception_with(_carrier)
	_hold_point = null
	_carrier = null
	if is_vessel():
		collision_layer = ClubhouseRoom.PHYSICS_PROPS
		collision_mask = COLLIDES_WITH
		freeze = mirror
	if mirror:
		collision_mask |= ClubhouseRoom.PHYSICS_PROPS
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		_previous_velocity = Vector3.ZERO
		return
	physics_material_override.friction = FRICTION
	gravity_scale = 1.0
	sleeping = false
	linear_velocity = velocity
	angular_velocity = Vector3.ZERO
	_previous_velocity = velocity


## Stand the prop on a surface point the way it rests, turned by `yaw`, at rest. `stay`: it stands fast there.
func put_on(surface_point: Vector3, yaw: float, stay: bool = false) -> void:
	set_down(Transform3D(Basis(Vector3.UP, yaw) * rest_tilt, surface_point + Vector3.UP * (rest_offset + (0.001 if stay else 0.004))), stay)


## Set the thing down exactly here. `stay`: it stands fast, nothing pushes it from there until somebody takes it.
func set_down(at: Transform3D, stay: bool) -> void:
	stop_carry(Vector3.ZERO)
	if stay and not mirror:
		freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		freeze = true
	global_transform = at
	_set_at = at
	_just_set = true


## The carrier was put somewhere else at once: the thing in the hands comes along instead of being torn from them.
func bring_along() -> void:
	if _hold_point == null:
		return
	_set_at = Transform3D(global_basis, _hold_point.global_position)
	_just_set = true
	global_transform = _set_at
	linear_velocity = Vector3.ZERO


## The prop's own axis that points up when it rests the way it should (`rest_tilt`).
func rest_up() -> Vector3:
	return (global_basis.orthonormalized() * rest_tilt.inverse()).y


## 1 when the prop rests the way it should, less the more it leans, below 0 upside down.
func uprightness() -> float:
	return rest_up().y


## A joined player's computer: nothing moves here by itself.
func set_mirror() -> void:
	mirror = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true


## The host says the thing is here now.
func follow(to: Transform3D) -> void:
	_follow_to = to
	_following = true


func _glide(delta: float) -> void:
	var share: float = 1.0 - exp(-FOLLOW_RATE * delta)
	if global_position.distance_to(_follow_to.origin) > FOLLOW_JUMP:
		share = 1.0
	global_transform = global_transform.interpolate_with(_follow_to, share)
	if share >= 1.0 or global_transform.is_equal_approx(_follow_to):
		_following = false


func _physics_process(delta: float) -> void:
	if _just_set:
		_just_set = false
		global_transform = _set_at
	if _hold_point == null:
		if mirror and _following:
			_glide(delta)
		return
	_carry_time += delta
	if is_vessel():
		var share: float = 1.0 - exp(-CARRY_GAIN * delta)
		var turned: Basis = global_basis.orthonormalized().slerp(_hold_point.global_basis.orthonormalized() * rest_tilt, share)
		global_transform = Transform3D(turned, global_position.lerp(_hold_point.global_position, share))
		return
	var to_hands: Vector3 = _hold_point.global_position - global_position
	if to_hands.length() > CARRY_MAX_STRETCH:
		pulled_away.emit(self)
		return
	linear_velocity = (to_hands * CARRY_GAIN).limit_length(CARRY_MAX_SPEED)
	# Carried the way it rests (a flat box flat, cover up), turned with the hands.
	var held: Basis = _hold_point.global_basis.orthonormalized() * rest_tilt
	var turn: Quaternion = held.get_rotation_quaternion() * global_basis.get_rotation_quaternion().inverse()
	var angle: float = turn.get_angle()
	if angle > PI:
		angle -= TAU
	var gain: float = CARRY_TURN_GAIN * smoothstep(0.0, CARRY_TURN_DELAY, _carry_time)
	angular_velocity = (turn.get_axis() * angle * gain).limit_length(CARRY_MAX_TURN_SPEED) if absf(angle) > 0.001 else Vector3.ZERO


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var velocity: Vector3 = state.linear_velocity
	if (breakable or _knocks) and not _broken and _hold_point == null and not mirror:
		# How fast the body ran into what it now touches: its speed before the step, along the contact
		# normal. (The change of its own velocity is no measure: a vase landing on its rim mostly starts
		# to spin.) Resting, rolling and sliding have no speed along the normal.
		var impact: float = 0.0
		for index: int in state.get_contact_count():
			impact = maxf(impact, absf(_previous_velocity.dot(state.get_contact_local_normal(index))))
		if breakable and impact > break_speed:
			_broken = true
			broke.emit.call_deferred(self, impact)
		elif _knocks and impact > KNOCK_SPEED and Time.get_ticks_msec() - _knocked_at >= KNOCK_GAP_MSEC:
			_knocked_at = Time.get_ticks_msec()
			knocked.emit.call_deferred(self, impact)
	_previous_velocity = velocity
