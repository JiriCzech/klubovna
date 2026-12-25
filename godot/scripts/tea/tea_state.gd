class_name TeaState
extends RefCounted
## The rules of making tea: the kettle's water and its heat, the tap, the cabinet with the box of tea bags, and what is in
## every mug. Nothing here knows about nodes or input (as `StoveFire`); `ClubhouseState` owns it, runs the requests of
## all players on the host and sends a snapshot to the others.

## What happened, for the sounds and the hints: &"full", &"boils".
signal event(id: StringName)

## Where the kettle stands: in a hand or anywhere (&""), or at one of its places.
const LOOSE: StringName = &""
const SPOT_COUNTER: StringName = &"counter"
const SPOT_SINK: StringName = &"sink"
const SPOT_STOVE: StringName = &"stove"
const FILL_SEC: float = 4.5
## A full kettle over a full fire boils in this time; it keeps its heat for a while off the stove.
const BOIL_SEC: float = 26.0
const COOL_SEC: float = 260.0
## A little water boils sooner: down to this share of the time.
const LITTLE_WATER: float = 0.45
## A kettle left to boil: a full one is empty after this time.
const BOIL_AWAY_SEC: float = 300.0
const WATER_MIN: float = 0.12
## So hot the water has to be for tea.
const HOT: float = 0.80
const POUR_SEC: float = 2.8
## A mug takes this share of the full kettle.
const MUG_SHARE: float = 0.20
## A bag gives good tea after this time in the water, and from `BITTER_SEC` on it is bitter.
const STEEP_SEC: float = 12.0
const BITTER_SEC: float = 50.0
const SIPS: int = 6
const EMPTY: float = 0.02
## What is in a mug cools from boiling to the room's warmth in this time, and steams while it is warmer than `STEAMS`.
const MUG_COOL_SEC: float = 360.0
const STEAMS: float = 0.30
## In cold water a bag gives its tea at this share of the speed in water hot enough for tea (`HOT`).
const COLD_STEEP: float = 0.2

var kettle_spot: StringName = SPOT_COUNTER
var water: float = 0.0
var heat: float = 0.0
var tap_on: bool = false
var door_open: bool = false
var box_out: bool = false
var box_open: bool = false
var bags_used: int = 0
var mugs: Dictionary[String, Dictionary] = {}        # prop id -> {level, bag, steep, heat}


func add_mug(mug: String) -> void:
	mugs[mug] = {"level": 0.0, "bag": false, "steep": 0.0, "heat": 0.0}


## `fire`: how much the stove heats (0..1).
func tick(delta: float, fire: float) -> void:
	if tap_on and kettle_spot == SPOT_SINK:
		var more: float = minf(delta / FILL_SEC, 1.0 - water)
		if more > 0.0:
			heat *= water / (water + more)
			water += more
		if water >= 1.0:
			tap_on = false
			event.emit(&"full")
	if kettle_spot == SPOT_STOVE and water > 0.0 and fire > 0.05:
		var before: float = heat
		heat = minf(heat + delta * fire / (BOIL_SEC * lerpf(LITTLE_WATER, 1.0, water)), 1.0)
		if heat >= 1.0:
			water = maxf(water - delta / BOIL_AWAY_SEC, 0.0)
			if before < 1.0:
				event.emit(&"boils")
	else:
		heat = maxf(heat - delta / COOL_SEC, 0.0)
	for mug: String in mugs:
		var cup: Dictionary = mugs[mug]
		if cup["bag"] and cup["level"] > EMPTY:
			cup["steep"] += delta * lerpf(COLD_STEEP, 1.0, clampf(float(cup.get("heat", 0.0)) / HOT, 0.0, 1.0))
		cup["heat"] = maxf(float(cup.get("heat", 0.0)) - delta / MUG_COOL_SEC, 0.0)


## How warm the mug's drink is (0 = as the room, 1 = boiling); an empty mug has none.
func mug_heat(mug: String) -> float:
	return float(mugs[mug].get("heat", 0.0)) if level(mug) > EMPTY else 0.0


## How strongly the mug steams (0..1): nothing below `STEAMS`, fully from just poured tea.
func mug_steam(mug: String) -> float:
	return clampf((mug_heat(mug) - STEAMS) / (HOT - STEAMS), 0.0, 1.0)


func whistles() -> bool:
	return kettle_spot == SPOT_STOVE and heat >= 0.995 and water > 0.0


func is_hot() -> bool:
	return heat >= HOT and water > EMPTY


## 0 = plain hot water, 1 = good tea, up to 2 = bitter.
func strength(mug: String) -> float:
	var steep: float = float(mugs[mug]["steep"])
	return minf(steep / STEEP_SEC, 1.0) + clampf((steep - STEEP_SEC) / (BITTER_SEC - STEEP_SEC), 0.0, 1.0)


func level(mug: String) -> float:
	return float(mugs[mug]["level"]) if mugs.has(mug) else 0.0


func has_bag(mug: String) -> bool:
	return mugs.has(mug) and bool(mugs[mug]["bag"])


## Water of any heat can be poured (play test with Eda, F8a: the kettle refused under `HOT`); cold water makes cold
## tea that steeps slowly.
func can_pour(mug: String) -> bool:
	return mugs.has(mug) and kettle_spot == LOOSE and water > EMPTY and level(mug) < 1.0


## Hot water runs into the mug for `delta` seconds. Returns whether any did.
func pour(mug: String, delta: float) -> bool:
	if not can_pour(mug):
		return false
	var more: float = minf(minf(delta / POUR_SEC, 1.0 - level(mug)), water / MUG_SHARE)
	var cup: Dictionary = mugs[mug]
	# Tea that was left in the mug gets thinner, and the new water warms it.
	cup["steep"] *= cup["level"] / (cup["level"] + more)
	if more > 0.0:
		cup["heat"] = (float(cup.get("heat", 0.0)) * float(cup["level"]) + heat * more) / (float(cup["level"]) + more)
	cup["level"] += more
	water = maxf(water - more * MUG_SHARE, 0.0)
	return true


func can_add_bag(mug: String) -> bool:
	return mugs.has(mug) and not has_bag(mug) and box_out and box_open


func add_bag(mug: String) -> bool:
	if not can_add_bag(mug):
		return false
	mugs[mug]["bag"] = true
	return true


func take_bag(mug: String) -> bool:
	if not has_bag(mug):
		return false
	mugs[mug]["bag"] = false
	if level(mug) > EMPTY:
		bags_used += 1
	return true


func can_sip(mug: String) -> bool:
	return level(mug) > EMPTY and not has_bag(mug)


func sip(mug: String) -> bool:
	if not can_sip(mug):
		return false
	var left: float = level(mug) - 1.0 / SIPS
	mugs[mug]["level"] = left if left > EMPTY else 0.0
	if left <= EMPTY:
		mugs[mug]["steep"] = 0.0
		mugs[mug]["heat"] = 0.0
	return true


## The mug broke: nothing is in it any more, the bag neither.
func lose_mug(mug: String) -> void:
	if mugs.has(mug):
		mugs[mug] = {"level": 0.0, "bag": false, "steep": 0.0, "heat": 0.0}


## What was in it is on the floor (a kettle or a mug that fell over).
func spill(thing: String) -> bool:
	if mugs.has(thing):
		if level(thing) <= 0.0:
			return false
		mugs[thing]["level"] = 0.0
		mugs[thing]["steep"] = 0.0
		mugs[thing]["heat"] = 0.0
		return true
	if water <= 0.0:
		return false
	water = 0.0
	heat = 0.0
	return true


func snapshot() -> Dictionary:
	return {"spot": kettle_spot, "water": water, "heat": heat, "tap": tap_on, "door": door_open, "box_out": box_out, "box_open": box_open,
			"used": bags_used, "mugs": mugs.duplicate(true)}


func restore(saved: Dictionary) -> void:
	kettle_spot = saved["spot"]
	water = saved["water"]
	heat = saved["heat"]
	tap_on = saved["tap"]
	door_open = saved["door"]
	box_out = saved["box_out"]
	box_open = saved["box_open"]
	bags_used = saved["used"]
	mugs.assign((saved["mugs"] as Dictionary).duplicate(true))
