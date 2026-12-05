class_name FriendMood
extends RefCounted
## One friend's mood at the card table, on two axes of -2..+2 (vision section 7):
##   Nálada (spirits): a good set or a won round lifts it, a failed set or a penalty drops it; it drifts
##     slowly back to the friend's resting value.
##   Pohoda (comfort): follows the warmth of the room over minutes (a cold stove: down, a fire: up).
## The tag sums both up for the face between events and for the choice of lines.

const LIMIT: float = 2.0
## Spirits drift back to the resting value: from +2 to 0 in 100 s.
const NALADA_BACK_PER_SEC: float = 0.02
## Comfort follows the warmth: from the start value down to "cold" (-1) in about 3 minutes by a cold stove.
const POHODA_PER_SEC: float = 0.008
const POHODA_START: float = 0.4
const POHODA_COLD: float = -1.6         # where comfort goes in a cold room
const POHODA_WARM: float = 1.5          # ... and by a full fire
## From this far out on an axis the tag changes.
const TAG_AT: float = 1.0

const TAG_NADSENY: StringName = &"nadseny"
const TAG_SOUSTREDENY: StringName = &"soustredeny"
const TAG_OTRAVENY: StringName = &"otraveny"
const TAG_ZMRZLY: StringName = &"zmrzly"
const TAGS: Array[StringName] = [TAG_NADSENY, TAG_SOUSTREDENY, TAG_OTRAVENY, TAG_ZMRZLY]

var nalada: float = 0.0
var pohoda: float = POHODA_START
var rest_nalada: float = 0.0
## 0 = cold room, 1 = full fire (`ClubhouseState.fire_level`).
var warmth: float = 0.0


func _init(resting_nalada: float = 0.0) -> void:
	rest_nalada = clampf(resting_nalada, -LIMIT, LIMIT)
	nalada = rest_nalada


func nudge(by_nalada: float, by_pohoda: float = 0.0) -> void:
	nalada = clampf(nalada + by_nalada, -LIMIT, LIMIT)
	pohoda = clampf(pohoda + by_pohoda, -LIMIT, LIMIT)


func tick(delta: float) -> void:
	nalada = move_toward(nalada, rest_nalada, NALADA_BACK_PER_SEC * delta)
	pohoda = move_toward(pohoda, comfort_goal(), POHODA_PER_SEC * delta)


## Where comfort is heading at the current warmth.
func comfort_goal() -> float:
	return lerpf(POHODA_COLD, POHODA_WARM, clampf(warmth, 0.0, 1.0))


## Cold beats the rest: a friend who is freezing talks about the cold whatever the cards do.
func tag() -> StringName:
	if pohoda <= -TAG_AT:
		return TAG_ZMRZLY
	if nalada >= TAG_AT:
		return TAG_NADSENY
	if nalada <= -TAG_AT:
		return TAG_OTRAVENY
	return TAG_SOUSTREDENY
