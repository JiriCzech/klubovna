class_name SparkGame
extends RefCounted
## The rules of "Vesmírná hlídka", the clubhouse arcade's game (our own design in the vertical shooter genre).
## The code keeps the words of the game's first look: `ArcadeScreen` draws the spark as the patrol ship, the
## flakes as crystals, the icicles as plasma bolts, the log as a capsule and the frost as the shield.
##
## You are a spark at the bottom of the screen. Snowflakes fall in waves; a spark shot breaks a big flake
## into two middle ones, a middle one into two small ones, and melts a small one. Icicles (from wave 2)
## fall straight and fast. A flake or an icicle that touches the spark costs one of three flames; flakes
## that reach the ground pile up as frost, and a full frost bar costs a flame too. Now and then a log
## falls: caught, it gives a triple shot for a while.
##
## Pure logic: no drawing and no input devices. The screen calls `set_input()` and `update()` and reads
## the state and the events; the autopilot (`autopilot()`) plays the demo and the tests. Everything random
## comes from the seeded generator, and the game moves in fixed steps, so a seed and the same inputs give
## the same game.

const WIDTH: float = 200.0
const HEIGHT: float = 240.0
const STEP: float = 1.0 / 60.0
const GROUND_Y: float = 230.0          # where flakes land
const PLAYER_Y: float = 216.0          # middle of the spark
const PLAYER_HALF: Vector2 = Vector2(5.0, 7.0)
const PLAYER_SPEED: float = 112.0
const PLAYER_MARGIN: float = 8.0
const SHOT_SPEED: float = 270.0
const SHOT_COOLDOWN: float = 0.24
const TRIPLE_COOLDOWN: float = 0.20
const TRIPLE_SEC: float = 8.0
const MAX_SHOTS: int = 7
const START_FLAMES: int = 3
const SAFE_SEC: float = 1.6            # after losing a flame the spark cannot be hit for this long
const FROST_FULL: int = 12
const FLAKE_RADIUS: Dictionary[int, float] = {3: 9.0, 2: 6.0, 1: 4.0}
const FLAKE_POINTS: Dictionary[int, int] = {3: 10, 2: 20, 1: 40}
const FLAKE_FROST: Dictionary[int, int] = {3: 3, 2: 2, 1: 1}
const ICICLE_HALF: Vector2 = Vector2(2.0, 7.0)
const ICICLE_POINTS: int = 15
const LOG_HALF: Vector2 = Vector2(8.0, 4.0)
const LOG_POINTS: int = 50
const LOG_EVERY_SEC: Vector2 = Vector2(16.0, 26.0)
const WAVE_BANNER_SEC: float = 1.6
const WAVE_BONUS: int = 25             # × the wave's number, for a cleared wave

## Something that falls: a flake (size 1–3), an icicle or a log.
class Faller:
	var kind: StringName = &"flake"
	var size: int = 3
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var phase: float = 0.0              # the flake's own sway and spin

	func _init(faller_kind: StringName, at: Vector2, velocity: Vector2, faller_size: int = 1, sway_phase: float = 0.0) -> void:
		kind = faller_kind
		pos = at
		vel = velocity
		size = faller_size
		phase = sway_phase


var score: int = 0
var flames: int = START_FLAMES
var frost: int = 0
var wave: int = 0
var over: bool = false
## Seconds played (in steps).
var time: float = 0.0
var player_x: float = WIDTH * 0.5
var shots: Array[Vector2] = []
var fallers: Array[Faller] = []
## Seconds left of the triple shot.
var triple_left: float = 0.0
## Seconds left in which the spark cannot be hit.
var safe_left: float = 0.0
## Seconds left of the "VLNA n" banner.
var banner_left: float = 0.0
## What happened in the last update: [{type, pos?, size?}] with type shot, hit, split, melt, icicle,
## log, flame_lost, frost, wave, over.
var events: Array[Dictionary] = []
## How many of each the game has seen (for the tests and statistics).
var counts: Dictionary[String, int] = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _left: bool = false
var _right: bool = false
var _fire: bool = false
var _cooldown: float = 0.0
var _carry: float = 0.0
var _wave_flakes_left: int = 0
var _wave_icicles_left: int = 0
var _spawn_left: float = 0.0
var _log_left: float = 0.0


func _init(seed_value: int = 1) -> void:
	_rng.seed = seed_value
	_log_left = _rng.randf_range(LOG_EVERY_SEC.x, LOG_EVERY_SEC.y)
	_start_wave()


func set_input(left: bool, right: bool, fire: bool) -> void:
	_left = left
	_right = right
	_fire = fire


## Moves the game on by `delta` seconds in fixed steps. Returns the events of these steps.
func update(delta: float) -> Array[Dictionary]:
	events = []
	_carry = minf(_carry + delta, 0.25)          # a long hitch does not run away
	while _carry >= STEP:
		_carry -= STEP
		step()
	return events


## One fixed step of 1/60 s.
func step() -> void:
	if over:
		return
	time += STEP
	triple_left = maxf(triple_left - STEP, 0.0)
	safe_left = maxf(safe_left - STEP, 0.0)
	banner_left = maxf(banner_left - STEP, 0.0)
	var move: float = float(_right) - float(_left)
	player_x = clampf(player_x + move * PLAYER_SPEED * STEP, PLAYER_MARGIN, WIDTH - PLAYER_MARGIN)
	_cooldown = maxf(_cooldown - STEP, 0.0)
	if _fire and _cooldown <= 0.0:
		_shoot()
	_move_shots()
	_spawn(STEP)
	_move_fallers()
	_hit_fallers()
	_touch_player()
	if not over and _wave_flakes_left <= 0 and _wave_icicles_left <= 0 and not _threats_left():
		score += WAVE_BONUS * wave
		_start_wave()


func speed_factor() -> float:
	return 1.0 + 0.11 * float(wave - 1)


func is_triple() -> bool:
	return triple_left > 0.0


## What a simple player would press now: under the lowest threat, away from what falls on the spark,
## towards a falling log; fire when something is above. Used by the demo and the tests.
func autopilot() -> Dictionary:
	var goal: float = player_x
	var best: float = -INF
	var danger: float = INF
	for faller: Faller in fallers:
		if faller.kind == &"log":
			if faller.pos.y > 120.0:
				best = 1000.0
				goal = faller.pos.x
			continue
		var reach: float = (FLAKE_RADIUS[faller.size] if faller.kind == &"flake" else ICICLE_HALF.x) + PLAYER_HALF.x
		# Something about to fall on the spark: step aside.
		if faller.pos.y > PLAYER_Y - 60.0 and absf(faller.pos.x - player_x) < reach + 6.0:
			var away: float = player_x + (reach + 14.0) * (1.0 if player_x >= faller.pos.x else -1.0)
			if away < PLAYER_MARGIN or away > WIDTH - PLAYER_MARGIN:
				away = player_x + (reach + 14.0) * (-1.0 if player_x >= faller.pos.x else 1.0)
			danger = away
		var urgency: float = faller.pos.y + (40.0 if faller.kind == &"icicle" else 0.0)
		if urgency > best and best < 1000.0:
			best = urgency
			goal = faller.pos.x
	if danger != INF:
		goal = danger
	var left: bool = goal < player_x - 2.0
	var right: bool = goal > player_x + 2.0
	var above: bool = false
	for faller: Faller in fallers:
		if faller.kind != &"log" and absf(faller.pos.x - player_x) < (FLAKE_RADIUS.get(faller.size, 3.0) as float) + (12.0 if is_triple() else 2.0):
			above = true
	return {"left": left, "right": right, "fire": above}


# --------------------------------------------------------------------------------------------

func _start_wave() -> void:
	wave += 1
	_wave_flakes_left = 3 + 2 * wave
	_wave_icicles_left = maxi(wave - 1, 0) * 2
	_spawn_left = 1.0 if wave == 1 else WAVE_BANNER_SEC
	banner_left = WAVE_BANNER_SEC
	_event({"type": "wave"})


func _spawn_interval() -> float:
	return maxf(0.75, 2.3 - 0.16 * float(wave))


func _spawn(delta: float) -> void:
	_spawn_left -= delta
	if _spawn_left <= 0.0 and (_wave_flakes_left > 0 or _wave_icicles_left > 0):
		_spawn_left = _spawn_interval() * _rng.randf_range(0.7, 1.2)
		var icicle: bool = _wave_icicles_left > 0 and (_wave_flakes_left == 0 or _rng.randf() < 0.35)
		if icicle:
			_wave_icicles_left -= 1
			var x: float = _rng.randf_range(12.0, WIDTH - 12.0)
			fallers.append(Faller.new(&"icicle", Vector2(x, -10.0), Vector2(0.0, (68.0 + 7.0 * wave) * _rng.randf_range(0.9, 1.1))))
		else:
			_wave_flakes_left -= 1
			var x2: float = _rng.randf_range(16.0, WIDTH - 16.0)
			var drift: float = _rng.randf_range(-14.0, 14.0)
			fallers.append(Faller.new(&"flake", Vector2(x2, -12.0), Vector2(drift, 16.0 * speed_factor()), 3, _rng.randf_range(0.0, TAU)))
	_log_left -= delta
	if _log_left <= 0.0:
		_log_left = _rng.randf_range(LOG_EVERY_SEC.x, LOG_EVERY_SEC.y)
		fallers.append(Faller.new(&"log", Vector2(_rng.randf_range(20.0, WIDTH - 20.0), -8.0), Vector2(0.0, 30.0), 1, _rng.randf_range(0.0, TAU)))


func _shoot() -> void:
	var muzzle: Vector2 = Vector2(player_x, PLAYER_Y - PLAYER_HALF.y)
	var spread: Array[float] = [0.0]
	if is_triple():
		spread = [-7.0, 0.0, 7.0]
	if shots.size() + spread.size() > MAX_SHOTS + 2:
		return
	for offset: float in spread:
		shots.append(muzzle + Vector2(offset, absf(offset) * 0.4))
	_cooldown = TRIPLE_COOLDOWN if is_triple() else SHOT_COOLDOWN
	_event({"type": "shot", "pos": muzzle})


func _move_shots() -> void:
	var kept: Array[Vector2] = []
	for shot: Vector2 in shots:
		var moved: Vector2 = shot + Vector2(0.0, -SHOT_SPEED * STEP)
		if moved.y > -6.0:
			kept.append(moved)
	shots = kept


func _move_fallers() -> void:
	var kept: Array[Faller] = []
	for faller: Faller in fallers:
		faller.phase += STEP * 2.2
		var sway: float = sin(faller.phase) * 10.0 if faller.kind == &"flake" else 0.0
		faller.pos += (faller.vel + Vector2(sway, 0.0)) * STEP
		if faller.kind == &"flake":
			# Flakes bounce off the side walls; a split flake's upward kick fades.
			if faller.pos.x < FLAKE_RADIUS[faller.size] or faller.pos.x > WIDTH - FLAKE_RADIUS[faller.size]:
				faller.vel.x = absf(faller.vel.x) * (1.0 if faller.pos.x < WIDTH * 0.5 else -1.0)
				faller.pos.x = clampf(faller.pos.x, FLAKE_RADIUS[faller.size], WIDTH - FLAKE_RADIUS[faller.size])
			faller.vel.y = move_toward(faller.vel.y, (16.0 + 5.0 * (3 - faller.size)) * speed_factor(), 60.0 * STEP)
			if faller.pos.y + FLAKE_RADIUS[faller.size] >= GROUND_Y:
				_land(faller)
				continue
		elif faller.pos.y - 10.0 > HEIGHT:
			continue
		kept.append(faller)
	fallers = kept


func _land(flake: Faller) -> void:
	frost += FLAKE_FROST[flake.size]
	_event({"type": "frost", "pos": flake.pos, "size": flake.size})
	if frost >= FROST_FULL:
		frost = 0
		_lose_flame()


func _hit_fallers() -> void:
	var kept_shots: Array[Vector2] = []
	var born: Array[Faller] = []
	for shot: Vector2 in shots:
		var used: bool = false
		for faller: Faller in fallers:
			if faller.kind == &"log" or faller.size <= 0:
				continue
			if faller.kind == &"flake" and shot.distance_to(faller.pos) <= FLAKE_RADIUS[faller.size] + 1.5:
				used = true
				score += FLAKE_POINTS[faller.size]
				if faller.size > 1:
					for side: float in [-1.0, 1.0]:
						born.append(Faller.new(&"flake", faller.pos + Vector2(side * 3.0, 0.0), Vector2(side * 34.0, -26.0), faller.size - 1,
								faller.phase + side))
					_event({"type": "split", "pos": faller.pos, "size": faller.size})
				else:
					_event({"type": "melt", "pos": faller.pos, "size": 1})
				faller.size = 0
				break
			if faller.kind == &"icicle" and absf(shot.x - faller.pos.x) <= ICICLE_HALF.x + 1.5 and absf(shot.y - faller.pos.y) <= ICICLE_HALF.y + 2.0:
				used = true
				score += ICICLE_POINTS
				_event({"type": "icicle", "pos": faller.pos})
				faller.size = 0
				break
		if not used:
			kept_shots.append(shot)
		else:
			_event({"type": "hit", "pos": shot})
	shots = kept_shots
	var kept: Array[Faller] = []
	for faller: Faller in fallers:
		if faller.size > 0:
			kept.append(faller)
	kept.append_array(born)
	fallers = kept


func _touch_player() -> void:
	var kept: Array[Faller] = []
	var center: Vector2 = Vector2(player_x, PLAYER_Y)
	for faller: Faller in fallers:
		var touching: bool = false
		match faller.kind:
			&"flake":
				var nearest: Vector2 = Vector2(clampf(faller.pos.x, center.x - PLAYER_HALF.x, center.x + PLAYER_HALF.x),
						clampf(faller.pos.y, center.y - PLAYER_HALF.y, center.y + PLAYER_HALF.y))
				touching = nearest.distance_to(faller.pos) < FLAKE_RADIUS[faller.size] - 1.0
			&"icicle":
				touching = absf(faller.pos.x - center.x) < ICICLE_HALF.x + PLAYER_HALF.x - 1.0 and absf(faller.pos.y - center.y) < ICICLE_HALF.y + PLAYER_HALF.y - 1.0
			&"log":
				touching = absf(faller.pos.x - center.x) < LOG_HALF.x + PLAYER_HALF.x and absf(faller.pos.y - center.y) < LOG_HALF.y + PLAYER_HALF.y
		if not touching:
			kept.append(faller)
			continue
		if faller.kind == &"log":
			triple_left = TRIPLE_SEC
			score += LOG_POINTS
			_event({"type": "log", "pos": faller.pos})
		elif safe_left > 0.0:
			kept.append(faller)             # it passes through the blinking spark
		else:
			_event({"type": "touched", "pos": faller.pos})
			_lose_flame()
	fallers = kept


func _lose_flame() -> void:
	if over:
		return
	flames -= 1
	safe_left = SAFE_SEC
	triple_left = 0.0
	_event({"type": "flame_lost", "pos": Vector2(player_x, PLAYER_Y)})
	if flames <= 0:
		over = true
		_event({"type": "over"})


func _threats_left() -> bool:
	for faller: Faller in fallers:
		if faller.kind != &"log":
			return true
	return false


func _event(event: Dictionary) -> void:
	events.append(event)
	var key: String = String(event["type"])
	counts[key] = int(counts.get(key, 0)) + 1
