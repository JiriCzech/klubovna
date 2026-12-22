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

var body: PlayerController = null
var path: PackedVector3Array = PackedVector3Array()
## How often the body had to be put on its next point.
var rescues: int = 0
## Seconds spent walking so far.
var seconds: float = 0.0

var _next: int = 0
var _stuck_left: float = STUCK_SEC
var _nearest: float = INF
var _pace: float = 1.0                 # older friends walk slower (`CharacterAge.walk_share`)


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
	body.set_move(Vector2(0.0, forward))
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


func _advance() -> void:
	_next += 1
	_nearest = INF
	_stuck_left = STUCK_SEC
