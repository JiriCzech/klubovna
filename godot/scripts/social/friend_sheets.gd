class_name FriendSheets
extends RefCounted
## The friends as people (play test with Eda, F14): one sheet of data for each, in `res://data/social/friends.json`.
## A sheet says who the friend is whatever chair they take: the name, the look (a seed of the character generator),
## the temperament (which lines and moods, `TableTalk.CHARACTERS`), how they play cards (`CardTable.NPC_PROFILES`),
## what they like (heat, music, tea), how they introduce themselves and lines of their own that take the place of
## the shared ones.
##
## The file:
##   {"intro": {"any": [...], "<temperament>": [...]},         shared ways to say one's name, "{name}" in the text
##    "friends": [{"id": "a", "name": "", "seat": "west", "look_seed": 11, "temperament": "hecir", "play": "risky",
##                 "likes": {"heat": "any", "music": "any", "tea": "any"}, "intro": [], "lines": {}}]}
## "id" is the friend's role in the phone's messages (`evening.json`: a, b, c). An empty "name" is the generator's
## name for the seed. "lines": situation of `lines.json` or event of `reactions.json` -> the friend's own lines.
##
## Pure data and rules, no nodes: the game asks, the logic test checks the file.

const DEFAULT_FILE: String = "res://data/social/friends.json"
const MAX_LINE_CHARS: int = 70
## How a friend plays cards: the index is the profile in `CardTable.NPC_PROFILES`.
const PLAY: PackedStringArray = ["careful", "risky", "forgetful"]
## (Plain arrays: a constant `Dictionary[String, PackedStringArray]` written with array literals crashes Godot 4.7.2
## when a value is read, see the faillog of 2026-12-25.)
const LIKES: Dictionary[String, Array] = {
	"heat": ["any", "warm", "cool"],
	"music": ["any", "loud", "quiet"],
	"tea": ["any", "strong", "weak"],
}
## Who speaks up first about what happens in the room: event -> [what it is about, the liking that minds it].
const MINDS: Dictionary[String, Array] = {
	"too_hot": ["heat", "cool"],
	"too_cold": ["heat", "warm"],
	"door_draught": ["heat", "warm"],
	"music_loud": ["music", "quiet"],
}
## Who never complains about it: event -> [what it is about, the liking that enjoys it].
const ENJOYS: Dictionary[String, Array] = {
	"music_loud": ["music", "loud"],
	"too_hot": ["heat", "warm"],
}
## The sheets the game falls back on when the file is missing or broken: the three friends as they were before the
## file (seat, look seed, and the temperament and play their chair gave them at the card table).
const BUILT_IN: Array[Dictionary] = [
	{"id": "a", "name": "", "seat": "west", "look_seed": 11, "temperament": "hecir", "play": "risky"},
	{"id": "b", "name": "", "seat": "north", "look_seed": 23, "temperament": "vesely", "play": "forgetful"},
	{"id": "c", "name": "", "seat": "east", "look_seed": 37, "temperament": "klidny", "play": "careful"},
]

var _sheets: Array[Dictionary] = []
var _intro: Dictionary[String, Array] = {}


## The JSON content as a dictionary, or {} when the file is missing or broken.
static func read_file(path: String = DEFAULT_FILE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Takes the sheets. Returns the problems found (empty when the file is fine). A sheet with a problem is left out;
## with no good sheet at all the built-in ones are used.
func setup(data: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_sheets.clear()
	_intro.clear()
	var intro: Variant = data.get("intro", {})
	if intro is Dictionary:
		for key: Variant in intro as Dictionary:
			if String(key) != "any" and not TableTalk.CHARACTERS.has(String(key)):
				problems.append("intro has an unknown key '%s'" % key)
				continue
			_intro[String(key)] = _read_lines((intro as Dictionary)[key], "intro '%s'" % key, problems)
	else:
		problems.append("intro is not an object")
	var raw: Variant = data.get("friends", null)
	if not raw is Array:
		problems.append("friends is missing or not a list")
		raw = []
	var ids: PackedStringArray = PackedStringArray()
	var seats: PackedStringArray = PackedStringArray()
	for entry: Variant in raw as Array:
		var read: Dictionary = _read_sheet(entry, problems)
		if read.is_empty():
			continue
		if ids.has(String(read["id"])) or seats.has(String(read["seat"])):
			problems.append("the friend '%s' repeats an id or a seat" % read["id"])
			continue
		ids.append(String(read["id"]))
		seats.append(String(read["seat"]))
		_sheets.append(read)
	if _sheets.is_empty():
		for entry: Dictionary in BUILT_IN:
			_sheets.append(_read_sheet(entry, PackedStringArray()))
	return problems


func count() -> int:
	return _sheets.size()


## The sheet of friend `index` (the order of the file): id, name, seat, look_seed, temperament, play, likes, intro,
## lines. {} past the last one.
func sheet(index: int) -> Dictionary:
	return _sheets[index] if index >= 0 and index < _sheets.size() else {}


func temperament(index: int) -> String:
	return String(sheet(index).get("temperament", TableTalk.CHARACTER_ORDER[posmod(index, TableTalk.CHARACTER_ORDER.size())]))


## The card profile of friend `index`: an index into `CardTable.NPC_PROFILES`.
func play_profile(index: int) -> int:
	var at: int = PLAY.find(String(sheet(index).get("play", "")))
	return at if at >= 0 else posmod(index, PLAY.size())


func liking(index: int, about: String) -> String:
	return String((sheet(index).get("likes", {}) as Dictionary).get(about, "any"))


## The friend's own lines for a situation of the table talk or an event of the room; empty when they have none and
## the shared lines are used.
func own_lines(index: int, key: String) -> Array:
	return (sheet(index).get("lines", {}) as Dictionary).get(key, [])


## How friend `index` takes the room's event: 1 minds it (speaks up first), -1 enjoys it (never complains), 0 as
## everybody.
func takes(index: int, event: String) -> int:
	if MINDS.has(event) and liking(index, String(MINDS[event][0])) == String(MINDS[event][1]):
		return 1
	if ENJOYS.has(event) and liking(index, String(ENJOYS[event][0])) == String(ENJOYS[event][1]):
		return -1
	return 0


## Of the friends `present` (indices), those who may speak about the event: the ones who mind it when there are any,
## otherwise everybody who does not enjoy it.
func speakers(present: PackedInt32Array, event: String) -> PackedInt32Array:
	var minding: PackedInt32Array = PackedInt32Array()
	var others: PackedInt32Array = PackedInt32Array()
	for index: int in present:
		match takes(index, event):
			1:
				minding.append(index)
			0:
				others.append(index)
	return minding if not minding.is_empty() else others


## How friend `index` says their name on arrival: one of their own "intro" lines, else a shared one for their
## temperament, else one for anybody. `pick` is a random number (0..1). "" when there is no line at all.
func intro_line(index: int, shown_name: String, pick: float) -> String:
	var choices: Array = sheet(index).get("intro", [])
	if choices.is_empty():
		choices = _intro.get(temperament(index), [])
	if choices.is_empty():
		choices = _intro.get("any", [])
	if choices.is_empty():
		return ""
	return String(choices[clampi(int(pick * float(choices.size())), 0, choices.size() - 1)]).replace("{name}", shown_name)


## What a friend who likes their tea `taste` ("any", "strong", "weak") says about tea of this strength (0..2) and
## steam (0..1): the event of `reactions.json`.
static func tea_verdict(strength: float, steam: float, taste: String = "any") -> String:
	if strength < 0.12:
		return "tea_water"
	if steam <= 0.0:
		return "tea_cold"
	var weak_under: float = 0.75
	var bitter_from: float = 1.45
	if taste == "strong":
		weak_under = 1.0
		bitter_from = 1.9
	elif taste == "weak":
		weak_under = 0.4
		bitter_from = 1.15
	if strength < weak_under:
		return "tea_weak"
	return "tea_good" if strength < bitter_from else "tea_bitter"


func _read_sheet(entry: Variant, problems: PackedStringArray) -> Dictionary:
	if not entry is Dictionary:
		problems.append("a friend is not an object")
		return {}
	var raw: Dictionary = entry
	var id: String = String(raw.get("id", ""))
	var seat: String = String(raw.get("seat", ""))
	if id.is_empty() or seat.is_empty() or not (raw.get("look_seed") is float or raw.get("look_seed") is int):
		problems.append("the friend '%s' lacks an id, a seat or a look_seed" % id)
		return {}
	var out: Dictionary = {"id": id, "seat": seat, "look_seed": int(raw["look_seed"]), "name": String(raw.get("name", "")).strip_edges()}
	var temper: String = String(raw.get("temperament", ""))
	if not TableTalk.CHARACTERS.has(temper):
		problems.append("the friend '%s' has an unknown temperament '%s'" % [id, temper])
		return {}
	out["temperament"] = temper
	var play: String = String(raw.get("play", ""))
	if not PLAY.has(play):
		problems.append("the friend '%s' has an unknown play '%s'" % [id, play])
		return {}
	out["play"] = play
	var likes: Dictionary = {}
	var given: Variant = raw.get("likes", {})
	for about: String in LIKES:
		var liked: String = String((given as Dictionary).get(about, "any")) if given is Dictionary else "any"
		if not LIKES[about].has(liked):
			problems.append("the friend '%s' likes '%s' of %s, which is none of %s" % [id, liked, about, ", ".join(PackedStringArray(LIKES[about]))])
			liked = "any"
		likes[about] = liked
	out["likes"] = likes
	out["intro"] = _read_lines(raw.get("intro", []), "the intro of '%s'" % id, problems)
	var lines: Dictionary = {}
	var own: Variant = raw.get("lines", {})
	if own is Dictionary:
		for key: Variant in own as Dictionary:
			lines[String(key)] = _read_lines((own as Dictionary)[key], "the lines '%s' of '%s'" % [key, id], problems)
	else:
		problems.append("the lines of '%s' are not an object" % id)
	out["lines"] = lines
	return out


func _read_lines(list: Variant, where: String, problems: PackedStringArray) -> Array:
	var out: Array = []
	if not list is Array:
		problems.append("%s is not a list" % where)
		return out
	for text: Variant in list as Array:
		var line: String = String(text).strip_edges() if text is String else ""
		if line.is_empty():
			problems.append("%s has an empty or non-text line" % where)
		elif line.length() > MAX_LINE_CHARS:
			problems.append("%s: '%s' is longer than %d characters" % [where, line, MAX_LINE_CHARS])
		else:
			out.append(line)
	return out
