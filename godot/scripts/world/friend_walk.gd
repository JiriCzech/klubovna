class_name FriendWalk
extends RefCounted
## A friend walks from just inside the door to a chair at the card table (G3 slice B); the game puts it on
## the porch first, with the point inside the door as its first point. The path is fixed geometry
## (`path_to_seat`, a pure function the logic test checks against the furniture): to a ring around the
## table, along the ring the shorter way, then behind the chair. `step` turns the friend's
## body towards the next point and walks it there through its own walking intent, like a player.
## Bodies of friends do not collide with the player or the loose props, so nothing blocks them; a body
## that makes no progress for STUCK_SEC is put on its next point, and that is counted (`rescues`).

## A friend comes in to this far from the door's wall (`ClubhouseRoom.door_inside`).
const DOOR_DEPTH: float = 0.45
## A friend waits this far out on the porch (`ClubhouseRoom.door_outside`) until the door opens.
const PORCH_WAIT: float = 0.9
## Around the table centre, clear of the chairs: their backs end about 1.3 m from the centre.
const RING_RADIUS: float = 1.82
const TABLE_CLEAR_RADIUS: float = 1.52
const RING_STEP: float = PI / 10.0
## The friend stops this far behind the chair's centre (away from the table), then sits.
const STAND_BACK: float = 0.62
## A point counts as reached this near (m).
const REACH: float = 0.2
## Share of the walking speed: about the speed the walk clip is made for.
const WALK_SHARE: float = 0.68
const TURN_SPEED: float = 6.0          # rad/s
## Facing more than this far off the next point, the friend turns on the spot before walking on.
const TURN_IN_PLACE: float = 1.2
const STUCK_SEC: float = 3.0
const PROGRESS: float = 0.15           # metres nearer to the next point that count as progress
## Giving way (play test with Eda, F12b: friends walked through each other). Bodies still do not collide; a friend
## keeps clear by itself. Behind a body that goes first and walks the same way it slows down from QUEUE_GAP and stops
## at KEEP_CLEAR; round any body nearer than KEEP_CLEAR it steps aside (fully at SIDE_FULL), to its right when the
## body is dead ahead, as people do. A friend that has waited WAIT_MAX_SEC walks on for PUSH_ON_SEC regardless, so two
## of them can never wait for each other for good.
const QUEUE_GAP: float = 1.05
const KEEP_CLEAR: float = 0.72
const SIDE_FULL: float = 0.46
const SIDE_STEP: float = 0.85          # share of the walking intent that goes sideways
const AHEAD: float = 0.3               # a body counts as ahead when this share of its distance lies in the way
const MOVING: float = 0.25             # m/s: a body slower than this stands, and is only walked round
const WAIT_MAX_SEC: float = 2.5
const PUSH_ON_SEC: float = 1.5

var body: PlayerController = null
var path: PackedVector3Array = PackedVector3Array()
## Everybody else on foot in the room, and those of them who go first (the player, friends earlier in the order).
## The game sets both before each step.
var others: Array[PlayerController] = []
var goes_first: Array[PlayerController] = []
## Seconds spent slowed down or stepping aside, and the nearest any other body came (tests read them).
var gave_way: float = 0.0
var nearest_other: float = INF
## How often the body had to be put on its next point.
var rescues: int = 0
## Seconds spent walking so far.
var seconds: float = 0.0

var _next: int = 0
var _stuck_left: float = STUCK_SEC
var _nearest: float = INF
var _pace: float = 1.0                 # older friends walk slower (`CharacterAge.walk_share`)
var _waited: float = 0.0               # seconds waited in a row behind somebody
var _push_on_left: float = 0.0         # walking on regardless for this long


## The floor points from `door_inside` to the place behind the chair `seat` (its floor point, +Z
## towards the table), going round the table at `ring_radius` the shorter way. The door point itself
## is not in the path: the body starts there.
static func path_to_seat(door_inside: Vector3, table_center: Vector3, seat: Transform3D, ring_radius: float = RING_RADIUS) -> PackedVector3Array:
	var center: Vector3 = Vector3(table_center.x, 0.0, table_center.z)
	var from_angle: float = _angle_of(door_inside - center)
	var to_angle: float = _angle_of(seat.origin - center)
	var turn: float = wrapf(to_angle - from_angle, -PI, PI)
	var points: PackedVector3Array = PackedVector3Array()
	points.append(center + _ring_dir(from_angle) * ring_radius)
	var steps: int = int(ceil(absf(turn) / RING_STEP - 0.001))
	for index: int in range(1, steps):
		points.append(center + _ring_dir(from_angle + signf(turn) * RING_STEP * index) * ring_radius)
	var behind: Vector3 = seat.origin - Vector3(seat.basis.z.x, 0.0, seat.basis.z.z).normalized() * STAND_BACK
	points.append(Vector3(behind.x, 0.0, behind.z))
	return points


## Safe indoor path from any floor point `from` to any floor destination `dest`, strictly routing around
## the table + chairs exclusion circle so NPCs never clip through the table or any chair.
static func path_to_point(from: Vector3, table_center: Vector3, dest: Vector3, ring_radius: float = RING_RADIUS) -> PackedVector3Array:
	var center: Vector3 = Vector3(table_center.x, 0.0, table_center.z)
	var start_flat: Vector3 = Vector3(from.x, 0.0, from.z)
	var dest_flat: Vector3 = Vector3(dest.x, 0.0, dest.z)
	var points: PackedVector3Array = PackedVector3Array()
	var start_r: float = start_flat.distance_to(center)
	var dest_r: float = dest_flat.distance_to(center)
	var needs_ring: bool = start_r < TABLE_CLEAR_RADIUS + 0.08 or dest_r < TABLE_CLEAR_RADIUS + 0.08 \
			or _segment_hits_circle(start_flat, dest_flat, center, TABLE_CLEAR_RADIUS)
	if not needs_ring:
		points.append(dest_flat)
		return points
	var from_angle: float = _angle_of(start_flat - center)
	var to_angle: float = _angle_of(dest_flat - center)
	var turn: float = wrapf(to_angle - from_angle, -PI, PI)
	var entry: Vector3 = center + _ring_dir(from_angle) * ring_radius
	if start_flat.distance_to(entry) > 0.14:
		points.append(entry)
	var steps: int = int(ceil(absf(turn) / RING_STEP - 0.001))
	for index: int in range(1, steps):
		points.append(center + _ring_dir(from_angle + signf(turn) * RING_STEP * index) * ring_radius)
	var exit_pt: Vector3 = center + _ring_dir(to_angle) * ring_radius
	if exit_pt.distance_to(dest_flat) > 0.18 and (points.is_empty() or points[points.size() - 1].distance_to(exit_pt) > 0.14):
		points.append(exit_pt)
	points.append(dest_flat)
	return points


static func _segment_hits_circle(a: Vector3, b: Vector3, center: Vector3, radius: float) -> bool:
	var ab: Vector2 = Vector2(b.x - a.x, b.z - a.z)
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return Vector2(a.x - center.x, a.z - center.z).length() < radius
	var t: float = clampf(Vector2(center.x - a.x, center.z - a.z).dot(ab) / len_sq, 0.0, 1.0)
	var closest: Vector2 = Vector2(a.x, a.z) + ab * t
	return closest.distance_to(Vector2(center.x, center.z)) < radius


static func _angle_of(offset: Vector3) -> float:
	return atan2(offset.z, offset.x)


static func _ring_dir(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


func _init(walker: PlayerController, points: PackedVector3Array) -> void:
	body = walker
	path = points
	if walker != null and walker.appearance != null:
		_pace = CharacterAge.walk_share(walker.appearance.age)


## True once the last point is reached (the body then stands still).
func done() -> bool:
	return _next >= path.size()


## One physics step: turn towards the next point and walk. Returns true when the walk is over.
func step(delta: float) -> bool:
	if done():
		body.set_move(Vector2.ZERO)
		return true
	seconds += delta
	var to: Vector3 = path[_next] - body.global_position
	to.y = 0.0
	var distance: float = to.length()
	if distance <= REACH:
		_advance()
		if done():
			body.set_move(Vector2.ZERO)
			return true
		return false
	var off: float = wrapf(atan2(-to.x, -to.z) - body.rotation.y, -PI, PI)
	body.add_look(clampf(off, -TURN_SPEED * delta, TURN_SPEED * delta), 0.0)
	var forward: float = 0.0 if absf(off) > TURN_IN_PLACE else WALK_SHARE * _pace * (1.0 - 0.5 * absf(off) / TURN_IN_PLACE)
	var way: Vector2 = _give_way(delta)
	body.set_move(Vector2(way.x * WALK_SHARE * _pace, forward * way.y))
	if way.y < 0.5:
		# Waiting behind somebody is no reason to be put on the next point.
		_stuck_left = maxf(_stuck_left, STUCK_SEC * 0.5)
	if distance < _nearest - PROGRESS:
		_nearest = distance
		_stuck_left = STUCK_SEC
	else:
		_stuck_left -= delta
		if _stuck_left <= 0.0:
			rescues += 1
			body.place_at(path[_next], to.normalized())
			_advance()
	return false


## How the other bodies change this step: x = share of a step to the side (right positive), y = share of the walk
## forward that is left (1 = nobody in the way).
func _give_way(delta: float) -> Vector2:
	var forward_dir: Vector3 = -body.global_transform.basis.z
	var right_dir: Vector3 = body.global_transform.basis.x
	var side: float = 0.0
	var keep: float = 1.0
	_push_on_left = maxf(_push_on_left - delta, 0.0)
	for other: PlayerController in others:
		if other == body or not is_instance_valid(other):
			continue
		var to_other: Vector3 = other.global_position - body.global_position
		to_other.y = 0.0
		var gap: float = to_other.length()
		nearest_other = minf(nearest_other, gap)
		if gap >= QUEUE_GAP or gap < 0.001:
			continue
		var ahead: float = to_other.dot(forward_dir) / gap
		if ahead < -AHEAD:
			continue
		var moving: bool = Vector2(other.velocity.x, other.velocity.z).length() > MOVING
		if ahead > AHEAD and moving and goes_first.has(other) and _push_on_left <= 0.0:
			keep = minf(keep, clampf((gap - KEEP_CLEAR) / (QUEUE_GAP - KEEP_CLEAR), 0.0, 1.0))
		if gap < KEEP_CLEAR:
			var on_right: float = to_other.dot(right_dir)
			var strength: float = clampf((KEEP_CLEAR - gap) / (KEEP_CLEAR - SIDE_FULL), 0.0, 1.0)
			# Dead ahead (within a hand's width): to the right, so two who meet pass each other.
			side += (-1.0 if on_right > 0.05 else 1.0) * SIDE_STEP * strength
			if ahead > AHEAD:
				keep = minf(keep, lerpf(1.0, 0.35, strength))
	if keep < 0.5:
		_waited += delta
		if _waited >= WAIT_MAX_SEC:
			_waited = 0.0
			_push_on_left = PUSH_ON_SEC
	else:
		_waited = maxf(_waited - delta, 0.0)
	if keep < 0.99 or absf(side) > 0.01:
		gave_way += delta
	return Vector2(clampf(side, -SIDE_STEP, SIDE_STEP), keep)


func _advance() -> void:
	_next += 1
	_nearest = INF
	_stuck_left = STUCK_SEC
