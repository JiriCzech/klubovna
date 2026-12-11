class_name ArrivalIntro
extends RefCounted
## The arrival at the clubhouse as a state machine, logic only (plan_flow_vecera, block 2): no camera, no nodes, no
## visuals. Whoever shows the intro (the title screen) calls `advance(delta)` every frame, moves the camera and the
## character by `state` and `state_progress()`, and reacts to the signals.
##
##   MENU -> FADE_ITEMS -> WALK -> DOOR -> INSIDE -> LIGHT -> FIRST_PERSON -> CONTROL
##
## - MENU: idle, the menu waits. `start()` leaves it.
## - FADE_ITEMS: the menu items fade out, a moment of quiet.
## - WALK: through the gate and along the path to the porch (the camera follows).
## - DOOR: the key, the door unlocks and opens.
## - INSIDE: third person through the doorway, the door shuts behind.
## - LIGHT: the character presses the wall switch, the light comes up slowly, the neon flickers on.
## - FIRST_PERSON: the camera glides into the character's eyes.
## - CONTROL: the player has control. The intro is over.
##
## One-shot events (`event_fired`) fire when the intro has run far enough into their state, each once. `skip()` jumps to
## CONTROL; the events that leave a lasting change in the room (`on_skip` below) still fire then, at once, so the room
## is as if the intro had played: light on, neon on, door shut.

enum State { MENU, FADE_ITEMS, WALK, DOOR, INSIDE, LIGHT, FIRST_PERSON, CONTROL }

## The states in the order they run.
const ORDER: Array[State] = [State.MENU, State.FADE_ITEMS, State.WALK, State.DOOR, State.INSIDE, State.LIGHT, State.FIRST_PERSON, State.CONTROL]

## The events, in the order they fire. `at`: how far into `state` (0..1) the event fires. `on_skip`: still fires when the
## intro is skipped before it (the others are one-time effects of the walk that a skip may drop).
const EVENTS: Array[Dictionary] = [
	{"id": &"gate_open", "state": State.WALK, "at": 0.0, "on_skip": false},
	# Right after the character has passed the gate, not at the door (plan_prichod_ladeni, 2026-12-10).
	{"id": &"gate_shut", "state": State.WALK, "at": 0.25, "on_skip": false},
	{"id": &"door_unlock", "state": State.DOOR, "at": 0.15, "on_skip": false},
	{"id": &"door_open", "state": State.DOOR, "at": 0.40, "on_skip": false},
	{"id": &"door_shut", "state": State.INSIDE, "at": 0.60, "on_skip": true},
	{"id": &"lights_on", "state": State.LIGHT, "at": 0.25, "on_skip": true},
	{"id": &"neon_on", "state": State.LIGHT, "at": 0.65, "on_skip": true},
]

## The state changed. Every change is reported, also the jump of `skip()` (then `to` is CONTROL).
signal state_changed(from: State, to: State)
## A one-shot event fired. `skipped`: it fired because of `skip()`, all at once, instead of at its moment.
signal event_fired(event: StringName, skipped: bool)

## Seconds each state lasts (tunable). MENU and CONTROL have no length. The total is about 18 s.
var durations: Dictionary[State, float] = {
	State.FADE_ITEMS: 1.5,
	State.WALK: 6.0,
	State.DOOR: 2.5,
	State.INSIDE: 2.5,
	State.LIGHT: 4.0,
	State.FIRST_PERSON: 2.0,
}
## Set when the intro ended by `skip()`.
var was_skipped: bool = false

var _state: State = State.MENU
var _time: float = 0.0              # seconds into the current state
var _elapsed: float = 0.0           # seconds since `start()`, not counting what a skip jumped over
var _fired: Dictionary[StringName, bool] = {}


## The current state.
func state() -> State:
	return _state


## Whether the intro runs: started and not yet in CONTROL.
func is_running() -> bool:
	return _state != State.MENU and _state != State.CONTROL


func is_done() -> bool:
	return _state == State.CONTROL


## Seconds the whole intro takes when nobody skips it.
func total_duration() -> float:
	var total: float = 0.0
	for state_id: State in ORDER:
		total += duration_of(state_id)
	return total


func duration_of(state_id: State) -> float:
	return float(durations.get(state_id, 0.0))


## Seconds since `start()` (a skip does not add the time it jumped over).
func elapsed() -> float:
	return _elapsed


## How far the current state has run, 0 to 1 (for the camera). MENU is 0, CONTROL is 1, a state with no length is 1.
func state_progress() -> float:
	if _state == State.MENU:
		return 0.0
	if _state == State.CONTROL:
		return 1.0
	var length: float = duration_of(_state)
	return 1.0 if length <= 0.0 else clampf(_time / length, 0.0, 1.0)


## Whether the event has fired (or was dropped by a skip).
func has_fired(event: StringName) -> bool:
	return _fired.get(event, false)


## Leaves MENU: the menu items start to fade. Does nothing anywhere else. Returns whether it started.
func start() -> bool:
	if _state != State.MENU:
		return false
	_elapsed = 0.0
	_enter(State.FADE_ITEMS)
	return true


## Back to MENU for a new run: states, time and events are cleared.
func reset() -> void:
	_state = State.MENU
	_time = 0.0
	_elapsed = 0.0
	was_skipped = false
	_fired.clear()


## Runs the intro on by `delta` seconds, over as many states as that covers. Does nothing in MENU and CONTROL.
func advance(delta: float) -> void:
	if not is_running() or delta <= 0.0:
		return
	var left: float = delta
	while left > 0.0 and is_running():
		var remaining: float = duration_of(_state) - _time
		if left < remaining:
			_time += left
			_elapsed += left
			_fire_due()
			return
		left -= remaining
		_elapsed += remaining
		_time = duration_of(_state)
		_fire_due()
		_enter(ORDER[ORDER.find(_state) + 1])


## Jumps to the end: CONTROL. Events with `on_skip` that have not fired yet fire now, in order (`event_fired` with
## `skipped` true); the others are dropped. Only while the intro runs; returns whether it skipped.
func skip() -> bool:
	if not is_running():
		return false
	was_skipped = true
	for event: Dictionary in EVENTS:
		var id: StringName = event["id"]
		if _fired.get(id, false):
			continue
		_fired[id] = true
		if bool(event["on_skip"]):
			event_fired.emit(id, true)
	_enter(State.CONTROL)
	return true


## The events a skip from here would still fire, in order.
func events_on_skip() -> Array[StringName]:
	var out: Array[StringName] = []
	if not is_running():
		return out
	for event: Dictionary in EVENTS:
		if bool(event["on_skip"]) and not _fired.get(event["id"], false):
			out.append(event["id"])
	return out


static func state_name(state_id: State) -> String:
	return State.keys()[state_id]


func _enter(next: State) -> void:
	var from: State = _state
	_state = next
	_time = 0.0
	state_changed.emit(from, next)
	if is_running():
		_fire_due()


## Fires the events of the current state that are due and have not fired yet.
func _fire_due() -> void:
	var progress: float = state_progress()
	for event: Dictionary in EVENTS:
		var id: StringName = event["id"]
		if event["state"] == _state and not _fired.get(id, false) and float(event["at"]) <= progress:
			_fired[id] = true
			event_fired.emit(id, false)
