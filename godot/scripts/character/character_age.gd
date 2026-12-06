class_name CharacterAge
extends RefCounted
## The age of a character in five steps, from a teenager to a senior, and what each step changes at
## runtime (pure data). Nothing here needs part files of its own: the whole model is scaled at the feet
## (height), the Head bone is scaled on top (head size: the head and everything worn on it),
## `CharacterPosture` bends the back (stoop), the walk is slower, and the wrinkles are meshes in every head
## file, one set per level. The appearance stores one of STEPS; other numbers snap to the nearest step.

const STEPS: Array[int] = [15, 25, 40, 60, 80]
const DEFAULT_AGE: int = 25

## Per step: `height` (model scale), `head` (Head bone scale on top of it), `stoop` (degrees the back bends
## forward; the neck and head turn back by most of it, so the gaze stays nearly level), `walk` (share of the
## walking speed of a character that walks by itself), `wrinkles` (the level of WRINKLE_NODES shown, 0 = none)
## and `brows` (factor on the brow thickness).
const TABLE: Dictionary[int, Dictionary] = {
	15: {"height": 0.94, "head": 1.04, "stoop": 0.0, "walk": 1.0, "wrinkles": 0, "brows": 0.92},
	25: {"height": 1.0, "head": 1.0, "stoop": 0.0, "walk": 1.0, "wrinkles": 0, "brows": 1.0},
	40: {"height": 1.0, "head": 1.0, "stoop": 0.0, "walk": 1.0, "wrinkles": 1, "brows": 1.0},
	60: {"height": 0.985, "head": 1.0, "stoop": 7.0, "walk": 0.92, "wrinkles": 2, "brows": 1.06},
	80: {"height": 0.96, "head": 1.0, "stoop": 18.0, "walk": 0.8, "wrinkles": 3, "brows": 1.14},
}

## Wrinkle meshes of every head file, one full set per level: the first lines (40), more (60), the deepest (80).
const WRINKLE_NODES: Array[String] = ["Char_Wrinkles_1", "Char_Wrinkles_2", "Char_Wrinkles_3"]


## The step nearest to `age` (a tie goes to the younger step, an age between 20 and 30 to DEFAULT_AGE).
static func snap(age: int) -> int:
	var best: int = DEFAULT_AGE
	for step: int in STEPS:
		if absi(step - age) < absi(best - age):
			best = step
	return best


static func height_scale(age: int) -> float:
	return float(_entry(age)["height"])


static func head_scale(age: int) -> float:
	return float(_entry(age)["head"])


static func stoop_degrees(age: int) -> float:
	return float(_entry(age)["stoop"])


static func walk_share(age: int) -> float:
	return float(_entry(age)["walk"])


static func brow_scale(age: int) -> float:
	return float(_entry(age)["brows"])


static func wrinkle_level(age: int) -> int:
	return int(_entry(age)["wrinkles"])


## The wrinkle meshes that stay hidden at `age`: every set but the one of its level (none below 40).
static func hidden_wrinkle_nodes(age: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var level: int = wrinkle_level(age)
	for index: int in range(WRINKLE_NODES.size()):
		if index != level - 1:
			out.append(WRINKLE_NODES[index])
	return out


static func _entry(age: int) -> Dictionary:
	return TABLE[snap(age)]
