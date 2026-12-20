class_name NightRange
extends Node
## Shooting range constants and thin compatibility wrapper over `NightFight` (`plan_finale_arkada`, F2).
## Keeps `-- --range`, the phone Test app, and `--range-test` running on the single `NightFight` owner.

const BODIES: int = 34
const UP_AT_ONCE: int = 14
const SEND_GAP: float = 0.9
const RUNNER_SHARE: float = 0.3
const STAND_FROM_GATE: Vector3 = Vector3(0.0, 0.0, 3.6)
const FACING: Vector3 = Vector3(0.0, 0.0, 1.0)
const FIRST_RING: Array[Vector3] = [Vector3(-7.5, 0.0, 2.0), Vector3(7.0, 0.0, 2.5), Vector3(-3.0, 0.0, 9.5), Vector3(1.0, 0.0, 8.0)]
const REACH_DISTANCE: float = 1.9
const STAND_OFF: float = 1.3
const LURE_GAP: float = 0.4
const RING_WAIT_STEPS: int = 180
const MAP_READY_WITHIN: float = 1.5

var running: bool:
	get:
		return _fight != null and _fight.running
var bodies: int = BODIES:
	set(value):
		bodies = value
		if _fight != null:
			_fight.bodies = value
var up_at_once: int = UP_AT_ONCE:
	set(value):
		up_at_once = value
		if _fight != null:
			_fight.up_at_once = value
var send_gap: float = SEND_GAP:
	set(value):
		send_gap = value
		if _fight != null:
			_fight.send_gap = value
var sent: int:
	get:
		return _fight.sent if _fight != null else 0
var seen_starts: int:
	get:
		return _fight.seen_starts if _fight != null else 0

var _yard: NightYard = null
var _player: PlayerController = null
var _fight: NightFight = null


func setup(yard: NightYard, player: PlayerController, fight: NightFight = null) -> void:
	_yard = yard
	_player = player
	_fight = fight


func stand_point() -> Vector3:
	if _fight != null:
		return _fight.stand_point()
	if _yard == null or _yard.arena == null:
		return Vector3.INF
	var at: Vector3 = _yard.arena.point("gate_middle") + STAND_FROM_GATE
	return Vector3(at.x, _yard.arena.ground_height(at.x, at.z, at.y), at.z)


func start(grab_on: bool = false, wave_mode: bool = false, crowd_target: int = 0, use_first_ring: bool = true) -> bool:
	if _fight == null:
		return false
	_fight.bodies = bodies
	_fight.up_at_once = up_at_once
	_fight.send_gap = send_gap
	return _fight.start_range(grab_on, wave_mode, crowd_target, use_first_ring)


func ring_out() -> bool:
	return _fight != null and _fight.ring_out()


func up() -> Array[ZombieActor]:
	return _fight.active_zombies() if _fight != null else ([] as Array[ZombieActor])
