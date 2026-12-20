class_name NightRange
extends Node
## The shooting range (plan_venku_strelba, step V1): a tester's tool, started from the phone's "Test" app or with
## `-- --range`. The player stands on the lane outside the gate in the dark with the pistol, magazines that never
## run out, and the dead coming in a steady stream from both ends of the lane and down the road. They walk up and
## reach for the player but cannot grab: this is for judging the gun, not the fight.

## Where the stream sets off is the yard's to say (`NightYard.pick_entry`): a place out of the player's sight with a
## way to the player. The arena's `lane_east` spawn points (x 18) have no such way: they lie on a bank beside the
## walkable part of the lane (faillog 2026-12-11, 2026-12-13).
## Bodies kept for the range and how many of them are up at once.
const BODIES: int = 34
const UP_AT_ONCE: int = 14
## Seconds between two that set off.
const SEND_GAP: float = 0.9
const RUNNER_SHARE: float = 0.3
## Where the player stands, from the middle of the gate (south of it, on the lane), and which way they face.
const STAND_FROM_GATE: Vector3 = Vector3(0.0, 0.0, 3.6)
const FACING: Vector3 = Vector3(0.0, 0.0, 1.0)
## The first ones already stand around when the range starts (from where the player stands).
const FIRST_RING: Array[Vector3] = [Vector3(-7.5, 0.0, 2.0), Vector3(7.0, 0.0, 2.5), Vector3(-3.0, 0.0, 9.5), Vector3(1.0, 0.0, 8.0)]
## From this near they stop and reach for the player.
const REACH_DISTANCE: float = 1.9
## How far from the player the dead stop (m).
const STAND_OFF: float = 1.3
const LURE_GAP: float = 0.4
## Physics steps the first ring waits for the navigation map at most (see `start()`), and how near the map's
## answer for the player's own place must be to count as ready.
const RING_WAIT_STEPS: int = 180
const MAP_READY_WITHIN: float = 1.5

var running: bool = false
## The numbers above, changeable before `start()` (the crowd measurement asks for more).
var bodies: int = BODIES
var up_at_once: int = UP_AT_ONCE
var send_gap: float = SEND_GAP
## Bodies sent since the start (the first ring included).
var sent: int = 0

var _yard: NightYard = null
var _player: PlayerController = null
var _send_left: float = 0.0
var _lure_left: float = 0.0
var _ring_due: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(yard: NightYard, player: PlayerController) -> void:
	_yard = yard
	_player = player
	_rng.seed = 5381


## Where the player stands on the range (a floor point), INF without the arena.
func stand_point() -> Vector3:
	if _yard == null or _yard.arena == null:
		return Vector3.INF
	var at: Vector3 = _yard.arena.point("gate_middle") + STAND_FROM_GATE
	return Vector3(at.x, _yard.arena.ground_height(at.x, at.z, at.y), at.z)


## Starts the stream. The yard must be dark (the arena in) and the player already standing at `stand_point()`.
func start() -> bool:
	if running or _yard == null or not _yard.is_dark():
		return false
	running = true
	sent = 0
	_yard.prepare_horde(bodies)
	# The arena's navigation was baked this very frame, perhaps: until the map has taken the region in, it answers
	# every question with the origin, and a body put "on the mesh" would land on the clubhouse roof.
	_ring_due = RING_WAIT_STEPS
	_send_left = send_gap
	return true


## The first ring has been placed (the stream runs).
func ring_out() -> bool:
	return running and _ring_due == 0


func _physics_process(_delta: float) -> void:
	if not running or _ring_due == 0:
		return
	_ring_due -= 1
	var here: Vector3 = stand_point()
	if _ring_due > 0:
		# Asking a map before its first synchronisation is an engine error: look at its iteration first.
		if NavigationServer3D.map_get_iteration_id(_yard.arena.get_world_3d().navigation_map) == 0:
			return
		if _yard.arena.on_navigation(here).distance_to(here) > MAP_READY_WITHIN:
			return
	_ring_due = 0
	for offset: Vector3 in FIRST_RING:
		if _yard.send_body(here + offset, here, false) != null:
			sent += 1


## The dead of the range that are up now.
func up() -> Array[ZombieActor]:
	var out: Array[ZombieActor] = []
	if _yard == null:
		return out
	for actor: ZombieActor in _yard.horde:
		if actor.visible and actor.is_active():
			out.append(actor)
	return out


## How many of the stream set off from a place the player could see at that moment (they must not: no popping in).
var seen_starts: int = 0


func _process(delta: float) -> void:
	if not running or _player == null or _ring_due > 0:
		return
	var here: Vector3 = _player.global_position
	_lure_left -= delta
	var lure_now: bool = _lure_left <= 0.0
	if lure_now:
		_lure_left = LURE_GAP
	var standing: Array[ZombieActor] = up()
	for actor: ZombieActor in standing:
		var away: Vector3 = Vector3(actor.global_position.x - here.x, 0.0, actor.global_position.z - here.z)
		var near: bool = away.length() < REACH_DISTANCE
		if actor.action != null:
			actor.action.reach = 1.0 if near else 0.0
			actor.action.reach_point = here + Vector3.UP * 1.3
		# They walk up to an arm's length and stop there, not into the player's face.
		if lure_now and away.length() > STAND_OFF + 0.1:
			actor.hear(here + away.normalized() * STAND_OFF)
	_send_left -= delta
	if _send_left > 0.0 or standing.size() >= up_at_once:
		return
	_send_left = send_gap
	# From a place the player does not see just now (the yard's rule), so nobody pops in before their eyes.
	var from: Vector3 = _yard.pick_entry(_player.active_camera(), here)
	if from == Vector3.INF:
		return
	var seen: bool = _yard.entry_seen(_player.active_camera(), _yard.arena.on_navigation(from))
	if _yard.send_body(from, here, _rng.randf() < RUNNER_SHARE, _player.active_camera()) != null:
		sent += 1
		if seen:
			seen_starts += 1
