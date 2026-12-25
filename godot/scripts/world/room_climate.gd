class_name RoomClimate
extends RefCounted
## How warm the room is. It follows what the stove gives (`StoveFire.output`: 1 = the fire as laid, up to 2 with
## the firebox full) with a delay, and the open door lets the heat out. 0 = a cold room in winter, 1 = comfortable,
## from HOT_AT up it is too hot to sit in: three burning pieces stay under it (1.3), four and five go over.
## No nodes; the game ticks it and turns its signals into what the friends say (`RoomReactions`).

## The room got too hot / it is fine again after that.
signal got_hot
signal cooled_down

const HOT_AT: float = 1.35
const COOLED_AT: float = 1.15
## Share of the way to where the temperature is heading that it goes each second: warming up, cooling down with
## the door shut, and with the door wide open.
const WARM_PER_SEC: float = 0.03
const COOL_PER_SEC: float = 0.012
const DOOR_COOL_PER_SEC: float = 0.06
## Share of the stove's heat that stays in the room with the door wide open.
const DOOR_KEEPS: float = 0.5
## The door left open this long with the room under DRAUGHT_AT is a draught somebody minds.
const DRAUGHT_AFTER_SEC: float = 20.0
const DRAUGHT_AT: float = 0.75

var temp: float = 0.0
var hot: bool = false

var _door_left_for: float = 0.0


## Where the temperature is heading: the stove's output, less what the open door (0 shut .. 1 wide open) lets out.
static func goal(stove_output: float, door_open: float) -> float:
	return maxf(stove_output, 0.0) * lerpf(1.0, DOOR_KEEPS, clampf(door_open, 0.0, 1.0))


## Advances time. `door_left_open`: somebody opened the door and left it so (a door that swings for a friend who
## walks in does not count as a draught).
func tick(delta: float, stove_output: float, door_open: float, door_left_open: bool = false) -> void:
	var to: float = goal(stove_output, door_open)
	var pace: float = WARM_PER_SEC if to > temp else lerpf(COOL_PER_SEC, DOOR_COOL_PER_SEC, clampf(door_open, 0.0, 1.0))
	temp = lerpf(to, temp, exp(-pace * delta))
	_door_left_for = _door_left_for + delta if door_left_open else 0.0
	_mark_hot(true)


## The temperature the room would settle at, at once (the start of an evening that begins warm, and tests).
func settle(stove_output: float, door_open: float = 0.0) -> void:
	temp = goal(stove_output, door_open)
	_mark_hot(false)


## The friends' warmth: 0 = cold, 1 = warm enough (more than that is no warmer for them, only too hot).
func warmth() -> float:
	return clampf(temp, 0.0, 1.0)


## The door stands open and the room is chilly.
func is_draughty() -> bool:
	return _door_left_for >= DRAUGHT_AFTER_SEC and temp < DRAUGHT_AT


func _mark_hot(tell: bool) -> void:
	if not hot and temp >= HOT_AT:
		hot = true
		if tell:
			got_hot.emit()
	elif hot and temp <= COOLED_AT:
		hot = false
		if tell:
			cooled_down.emit()
