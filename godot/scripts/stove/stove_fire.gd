class_name StoveFire
extends RefCounted
## The rules of the fire in the stove (plan_kamna.md, part B). No nodes: `ClubhouseState` owns one and ticks it,
## `StoveView` shows it, `StoveAudio` sounds it.
##
## The fire goes through stages:
##   LAID      paper, kindling and wood lie ready; cold
##   CATCHING  a match lit the paper: paper and kindling burn and light the wood (faster with the door shut)
##   BURNING   the wood burns; each piece gives PIECE_BURN_SEC of fire, the pieces share the burning
##   EMBERS    the wood is gone, the coals glow for EMBERS_SEC; a piece laid on them catches by itself
##   COLD      only ash; wood laid in does not burn until the fire is laid again (`prepare()`) and lit
##
## Up to five pieces lie in the firebox: in the slots A (back), B (front), C (across the two), and D and E on top
## of those (above A and above B). More burning pieces make a hotter fire that eats its wood faster (`POWER`).

## The stage or what lies in the firebox changed.
signal changed
## Something happened that is seen and heard: &"lit", &"caught", &"piece_added", &"piece_caught", &"embers",
## &"cold", &"prepared", &"door_open", &"door_shut".
signal event(id: StringName)

enum Stage { LAID, CATCHING, BURNING, EMBERS, COLD }

const SLOTS: int = 5
## One piece of wood burns this long (alone; two pieces burning together share the time, so they last twice as long).
const PIECE_BURN_SEC: float = 240.0
## How hard the fire burns by the number of burning pieces (index): up to two pieces it is the fire as laid; every
## further piece makes it hotter and eats the wood faster by the same factor (`power`). Three pieces lie under the
## heat a room stands for long (`RoomClimate.HOT_AT`), four and five go over it.
const POWER: PackedFloat32Array = [0.0, 1.0, 1.0, 1.3, 1.6, 2.0]
## Paper and kindling need this long to light the wood with the door shut.
const CATCH_SEC: float = 12.0
## With the door open the fire does not draw: catching goes at this share of the pace.
const CATCH_OPEN_DOOR: float = 0.6
## The coals glow this long after the last wood is gone; after paper and kindling alone only this long.
const EMBERS_SEC: float = 180.0
const EMBERS_KINDLING_SEC: float = 40.0
## A piece laid on the coals smokes this long before it burns; on a burning fire this long.
const PIECE_CATCH_EMBERS_SEC: float = 6.0
const PIECE_CATCH_FIRE_SEC: float = 3.0
## The fire rises to its full height over RISE_SEC and sinks over the last FADE_SEC of its wood.
const RISE_SEC: float = 4.0
const FADE_SEC: float = 45.0
## How high the young fire of paper and kindling stands (share of a full fire).
const CATCHING_LEVEL: float = 0.35
## The coals are fully built after this much burning.
const COALS_BUILD_SEC: float = 90.0
## Warmth of glowing coals, as a share of a full fire's.
const EMBER_HEAT: float = 0.4
## A burning match has to be held at the paper this long before the paper burns by itself; taken away sooner,
## the paper's small flame dies again in PAPER_FORGET_SEC.
const PAPER_TAKE_SEC: float = 2.4
const PAPER_FORGET_SEC: float = 1.2

var stage: Stage = Stage.LAID
var door_open: bool = false
## How far the paper has caught from a match held at it: 0 = untouched, 1 = it burns by itself (the fire is lit).
var paper_catch: float = 0.0
## 0..1 while the paper and the kindling burn; stays at 1 afterwards, 0 when the fire is laid.
var catch_progress: float = 0.0
## Coals lie on the grate (after a fire; they stay, dead, when the stove is cold, until the fire is laid again).
var coals: bool = false

var _pieces: Array[Dictionary] = []      # per slot: {present, burnt 0..1, lit, catching (seconds left)}
var _ember_left: float = 0.0
var _ember_span: float = EMBERS_SEC
var _burning_sec: float = 0.0            # since the wood caught (for the rise)
var _burnt_sec: float = 0.0              # wood burnt in this fire (builds the coals)
var _rise_from: float = 0.0
var _match_at_paper: bool = false        # a match was held at the paper since the last tick


func _init(laid: bool = true) -> void:
	for slot: int in range(SLOTS):
		_pieces.append({"present": false, "burnt": 0.0, "lit": false, "catching": 0.0})
	if laid:
		_pieces[0]["present"] = true
		_pieces[1]["present"] = true
	else:
		stage = Stage.COLD
		catch_progress = 1.0


## Advances time.
func tick(delta: float) -> void:
	if stage == Stage.LAID and not _match_at_paper:
		paper_catch = maxf(paper_catch - delta / PAPER_FORGET_SEC, 0.0)
	_match_at_paper = false
	match stage:
		Stage.CATCHING:
			catch_progress = minf(catch_progress + delta / CATCH_SEC * (CATCH_OPEN_DOOR if door_open else 1.0), 1.0)
			if catch_progress >= 1.0:
				_wood_catches()
		Stage.BURNING:
			_burn(delta)
		Stage.EMBERS:
			_ember_left = maxf(_ember_left - delta, 0.0)
			if _catch_waiting(delta):
				_rise_from = 0.0
				_burning_sec = 0.0
				stage = Stage.BURNING
				event.emit(&"piece_caught")
				changed.emit()
			elif _ember_left <= 0.0:
				stage = Stage.COLD
				event.emit(&"cold")
				changed.emit()


## The paper and the kindling have burnt: the wood that lies there burns now; without wood only coals are left.
func _wood_catches() -> void:
	coals = true
	var any: bool = false
	for wood: Dictionary in _pieces:
		if wood["present"]:
			wood["lit"] = true
			wood["catching"] = 0.0
			any = true
	_rise_from = CATCHING_LEVEL
	_burning_sec = 0.0
	if any:
		stage = Stage.BURNING
		event.emit(&"caught")
	else:
		_to_embers(EMBERS_KINDLING_SEC)
	changed.emit()


func _burn(delta: float) -> void:
	_burning_sec += delta
	if _catch_waiting(delta):
		event.emit(&"piece_caught")
		changed.emit()
	var lit: int = 0
	for wood: Dictionary in _pieces:
		if wood["present"] and wood["lit"]:
			lit += 1
	if lit > 0:
		_burnt_sec += delta
		var share: float = delta * POWER[mini(lit, POWER.size() - 1)] / float(lit) / PIECE_BURN_SEC
		for wood: Dictionary in _pieces:
			if wood["present"] and wood["lit"]:
				wood["burnt"] = float(wood["burnt"]) + share
				if float(wood["burnt"]) >= 1.0:
					wood["present"] = false
					wood["lit"] = false
					wood["burnt"] = 0.0
					changed.emit()
	if _lit_count() == 0 and _waiting_count() == 0:
		_to_embers(EMBERS_SEC)
		changed.emit()


## Pieces laid on the fire or the coals count down to catching. True when one caught in this step.
func _catch_waiting(delta: float) -> bool:
	var caught: bool = false
	for wood: Dictionary in _pieces:
		if wood["present"] and not wood["lit"]:
			wood["catching"] = float(wood["catching"]) - delta
			if float(wood["catching"]) <= 0.0:
				wood["lit"] = true
				caught = true
	return caught


func _to_embers(seconds: float) -> void:
	stage = Stage.EMBERS
	_ember_span = seconds
	_ember_left = seconds
	event.emit(&"embers")


func _lit_count() -> int:
	var count: int = 0
	for wood: Dictionary in _pieces:
		if wood["present"] and wood["lit"]:
			count += 1
	return count


func _waiting_count() -> int:
	var count: int = 0
	for wood: Dictionary in _pieces:
		if wood["present"] and not wood["lit"]:
			count += 1
	return count


## Pieces of wood in the firebox.
func piece_count() -> int:
	var count: int = 0
	for wood: Dictionary in _pieces:
		if wood["present"]:
			count += 1
	return count


## Seconds of fire the lit and the waiting wood still holds.
func fuel_sec() -> float:
	var total: float = 0.0
	for wood: Dictionary in _pieces:
		if wood["present"]:
			total += (1.0 - float(wood["burnt"])) * PIECE_BURN_SEC
	return total


## Flames: 0 = none, 1 = a full fire.
func fire_level() -> float:
	match stage:
		Stage.CATCHING:
			return CATCHING_LEVEL * smoothstep(0.0, 1.0, catch_progress * 1.6)
		Stage.BURNING:
			if _lit_count() == 0:
				return 0.0
			var lit_fuel: float = 0.0
			for wood: Dictionary in _pieces:
				if wood["present"] and wood["lit"]:
					lit_fuel += (1.0 - float(wood["burnt"])) * PIECE_BURN_SEC
			var rise: float = lerpf(_rise_from, 1.0, smoothstep(0.0, 1.0, _burning_sec / RISE_SEC))
			return rise * smoothstep(0.0, 1.0, (lit_fuel + (FADE_SEC if _waiting_count() > 0 else 0.0)) / FADE_SEC)
	return 0.0


## Glow of the coals: 0 = dead, 1 = a full glowing bed.
func ember_level() -> float:
	match stage:
		Stage.BURNING:
			return clampf(_burnt_sec / COALS_BUILD_SEC, 0.25, 1.0)
		Stage.EMBERS:
			return pow(clampf(_ember_left / _ember_span, 0.0, 1.0), 0.6) * clampf(_burnt_sec / COALS_BUILD_SEC, 0.4, 1.0)
	return 0.0


## Warmth the stove gives to the room: a full fire 1, glowing coals up to EMBER_HEAT, a cold stove 0.
func heat() -> float:
	return maxf(fire_level(), EMBER_HEAT * ember_level())


## How hard the fire burns: 1 = the fire as laid (one or two pieces), up to 2 with the firebox full (`POWER`).
func power() -> float:
	return POWER[mini(_lit_count(), POWER.size() - 1)]


## Heat the stove puts into the room, where 1 is the fire as laid: `heat()` times how hard the fire burns.
func output() -> float:
	return heat() * maxf(power(), 1.0)


## The fire burns (flames, not only coals).
func is_lit() -> bool:
	return stage == Stage.CATCHING or stage == Stage.BURNING


## Share of the paper (and of the kindling) that has burnt: 0 = fresh, 1 = gone.
func paper_burnt() -> float:
	return clampf(catch_progress * 2.2, 0.0, 1.0)


func kindling_burnt() -> float:
	return clampf(catch_progress * 1.15, 0.0, 1.0)


## Paper and kindling lie in the firebox (fresh or burning).
func has_kindling() -> bool:
	return stage == Stage.LAID or stage == Stage.CATCHING


## What lies in slot `slot` (0 = A, 1 = B, 2 = C): {present, burnt 0..1, lit, catching: 0..1 share of the wait left}.
func piece(slot: int) -> Dictionary:
	var info: Dictionary = _pieces[slot].duplicate()
	var wait: float = PIECE_CATCH_EMBERS_SEC if stage == Stage.EMBERS else PIECE_CATCH_FIRE_SEC
	info["catching"] = clampf(float(info["catching"]) / wait, 0.0, 1.0) if info["present"] and not info["lit"] else 0.0
	return info


func can_light() -> bool:
	return stage == Stage.LAID


## A burning match is held at the paper for `delta` seconds: the paper catches little by little. Returns true at
## the moment it burns by itself (the fire is lit).
func hold_match(delta: float) -> bool:
	if not can_light():
		return false
	_match_at_paper = true
	paper_catch = minf(paper_catch + delta / PAPER_TAKE_SEC, 1.0)
	return paper_catch >= 1.0 and light()


## The paper burns by itself (a match was held at it long enough).
func light() -> bool:
	if not can_light():
		return false
	paper_catch = 1.0
	stage = Stage.CATCHING
	catch_progress = 0.0
	_burnt_sec = 0.0
	event.emit(&"lit")
	changed.emit()
	return true


func can_add_piece() -> bool:
	return piece_count() < SLOTS


## The slot a new piece would go to, or -1 when the firebox is full: A and B first, C across them only when both lie there.
func free_slot() -> int:
	for slot: int in range(SLOTS):
		if not _pieces[slot]["present"]:
			return slot
	return -1


## Lay a piece of wood in. Returns its slot, or -1. On a fire or on coals it catches by itself after a while.
func add_piece() -> int:
	var slot: int = free_slot()
	if slot < 0:
		return -1
	var piece_info: Dictionary = _pieces[slot]
	piece_info["present"] = true
	piece_info["burnt"] = 0.0
	piece_info["lit"] = false
	piece_info["catching"] = PIECE_CATCH_EMBERS_SEC if stage == Stage.EMBERS else PIECE_CATCH_FIRE_SEC
	event.emit(&"piece_added")
	changed.emit()
	return slot


func can_prepare() -> bool:
	return stage == Stage.COLD


## Lay a new fire in a cold stove: fresh paper and kindling (the wood that lies there stays).
func prepare() -> bool:
	if not can_prepare():
		return false
	stage = Stage.LAID
	catch_progress = 0.0
	paper_catch = 0.0
	coals = false
	for piece_info: Dictionary in _pieces:
		piece_info["lit"] = false
		piece_info["catching"] = 0.0
	event.emit(&"prepared")
	changed.emit()
	return true


func set_door(open: bool) -> void:
	if open == door_open:
		return
	door_open = open
	event.emit(&"door_open" if open else &"door_shut")
	changed.emit()


## Everything about the fire, for a test that changes it and puts it back.
func snapshot() -> Dictionary:
	return {"stage": stage, "door_open": door_open, "catch_progress": catch_progress, "coals": coals, "pieces": _pieces.duplicate(true),
			"ember_left": _ember_left, "ember_span": _ember_span, "burning_sec": _burning_sec, "burnt_sec": _burnt_sec, "rise_from": _rise_from,
			"paper_catch": paper_catch}


func restore(saved: Dictionary) -> void:
	stage = saved["stage"]
	door_open = saved["door_open"]
	catch_progress = saved["catch_progress"]
	coals = saved["coals"]
	_pieces.assign((saved["pieces"] as Array).duplicate(true))
	_ember_left = saved["ember_left"]
	_ember_span = saved["ember_span"]
	_burning_sec = saved["burning_sec"]
	_burnt_sec = saved["burnt_sec"]
	_rise_from = saved["rise_from"]
	paper_catch = saved.get("paper_catch", 0.0)
	changed.emit()


## The stove as it stands well into an evening: two pieces burning at full height on a bed of coals.
func make_burning() -> void:
	stage = Stage.BURNING
	paper_catch = 1.0
	catch_progress = 1.0
	coals = true
	for slot: int in range(_pieces.size()):
		var lies: bool = slot < 2
		_pieces[slot]["present"] = lies
		_pieces[slot]["lit"] = lies
		_pieces[slot]["burnt"] = 0.15 if lies else 0.0
		_pieces[slot]["catching"] = 0.0
	_rise_from = 1.0
	_burning_sec = RISE_SEC
	_burnt_sec = COALS_BUILD_SEC
	changed.emit()


## Test helper: the stove as it stands after a fire that went out long ago.
func make_cold() -> void:
	stage = Stage.COLD
	catch_progress = 1.0
	coals = true
	_ember_left = 0.0
	for piece_info: Dictionary in _pieces:
		piece_info["present"] = false
		piece_info["lit"] = false
		piece_info["burnt"] = 0.0
	changed.emit()
