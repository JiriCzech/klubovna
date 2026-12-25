class_name RoomReactions
extends RefCounted
## One reaction layer for the room: something happened (too hot, too cold, a lost card box, a broken vase, cold
## tea …) and a friend notices it, with a face and a line. What happened is named by the game (or, later, by a
## scripted evening); who notices, how and with which words is plain data (`data/social/reactions.json`):
##
##   {"events": {id: {"who": "any" | "first" | "target", "face": "" | "neutral" | "smile" | "shock" | "suspicious",
##                    "cooldown": seconds, "priority": 0..4, "nalada": n, "pohoda": n, "mood_all": bool,
##                    "lines": {"any": [...], "<character>": [...]}}}}
##
## "who": "any" picks a present friend by talkativeness, "first" the first present one, "target" the friend the
## caller names (the one who was handed the mug, say). A friend picks from the lines under "any" and under its own
## character (`TableTalk.CHARACTERS`), so a character's own words can be added without touching the code.
## "nalada" / "pohoda" move the mood of the friend who speaks, or of every present friend with "mood_all".
## No drawing and no nodes: the game says the line and shows the face; the logic test drives it alone.

const DEFAULT_FILE: String = "res://data/social/reactions.json"
const WHO: PackedStringArray = ["any", "first", "target"]
const FACES: Dictionary[String, int] = {
	"": -1,
	"neutral": CharacterRig.ExpressionState.NEUTRAL,
	"smile": CharacterRig.ExpressionState.SMILE,
	"shock": CharacterRig.ExpressionState.SHOCK,
	"suspicious": CharacterRig.ExpressionState.SUSPICIOUS,
}
const DEFAULT_PRIORITY: int = 2
const RECENT_LINES: int = 4

## Reactions given so far: {event, friend, text}.
var history: Array[Dictionary] = []

var _events: Dictionary[String, Dictionary] = {}
var _cooldowns: Dictionary[String, float] = {}
var _recent: Array[String] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## The JSON content as a dictionary, or {} when the file is missing or broken.
static func read_file(path: String = DEFAULT_FILE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Takes the events. Returns the problems found in them (empty when they are fine).
func setup(data: Dictionary, rng_seed: int) -> PackedStringArray:
	_rng.seed = rng_seed
	_events.clear()
	_cooldowns.clear()
	_recent.clear()
	history.clear()
	var problems: PackedStringArray = PackedStringArray()
	var raw: Variant = data.get("events", null)
	if not raw is Dictionary:
		problems.append("events is not an object")
		return problems
	for id: Variant in raw:
		var entry: Variant = (raw as Dictionary)[id]
		if not entry is Dictionary:
			problems.append("event '%s' is not an object" % id)
			continue
		var event: Dictionary = entry
		var who: String = String(event.get("who", "any"))
		if not WHO.has(who):
			problems.append("event '%s': unknown who '%s'" % [id, who])
			continue
		var face: String = String(event.get("face", ""))
		if not FACES.has(face):
			problems.append("event '%s': unknown face '%s'" % [id, face])
			continue
		var lines: Dictionary[String, Array] = {}
		var raw_lines: Variant = event.get("lines", null)
		if not raw_lines is Dictionary:
			problems.append("event '%s' has no lines" % id)
			continue
		for key: Variant in raw_lines:
			if String(key) != "any" and not TableTalk.CHARACTERS.has(String(key)):
				problems.append("event '%s' has an unknown key '%s'" % [id, key])
				continue
			var list: Variant = (raw_lines as Dictionary)[key]
			var texts: Array[String] = []
			for text: Variant in (list if list is Array else []):
				var line: String = String(text).strip_edges() if text is String else ""
				if line.is_empty():
					problems.append("event '%s', key '%s' has an empty or non-text line" % [id, key])
				elif line.length() > TableTalk.MAX_LINE_CHARS:
					problems.append("event '%s': '%s' is longer than %d characters" % [id, line, TableTalk.MAX_LINE_CHARS])
				else:
					texts.append(line)
			lines[String(key)] = texts
		for character_id: String in TableTalk.CHARACTER_ORDER:
			if (lines.get("any", []) as Array).is_empty() and (lines.get(character_id, []) as Array).is_empty():
				problems.append("event '%s' has no line for the character %s" % [id, character_id])
		_events[String(id)] = {
			"who": who, "face": FACES[face], "cooldown": maxf(float(event.get("cooldown", 0.0)), 0.0),
			"priority": clampi(int(event.get("priority", DEFAULT_PRIORITY)), 0, TableTalk.INTERRUPT_PRIORITY),
			"nalada": float(event.get("nalada", 0.0)), "pohoda": float(event.get("pohoda", 0.0)),
			"mood_all": bool(event.get("mood_all", false)), "lines": lines,
		}
	return problems


func known(event: String) -> bool:
	return _events.has(event)


func events() -> PackedStringArray:
	return PackedStringArray(_events.keys())


func cooldown_left(event: String) -> float:
	return float(_cooldowns.get(event, 0.0))


func tick(delta: float) -> void:
	for event: String in _cooldowns.keys():
		_cooldowns[event] -= delta
		if _cooldowns[event] <= 0.0:
			_cooldowns.erase(event)


## Something happened. `present` are the friends who can notice it, in the order they came: {"id": any int the
## caller knows the friend by, "character": id, "lines": the friend's own lines for this event, may be left out}.
## `target` is the id of the friend it was done to (for "who":
## "target"). Returns {} when nobody reacts (unknown event, nobody there, the event answered lately), else
## {"event", "friend" (id), "text", "face" (-1: none), "priority", "nalada", "pohoda", "mood_all"}.
func fire(event: String, present: Array[Dictionary], target: int = -1) -> Dictionary:
	if not _events.has(event) or present.is_empty() or _cooldowns.has(event):
		return {}
	var entry: Dictionary = _events[event]
	var speaker: Dictionary = {}
	match String(entry["who"]):
		"first":
			speaker = present[0]
		"target":
			for friend: Dictionary in present:
				if int(friend["id"]) == target:
					speaker = friend
		_:
			speaker = _pick_by_talk(present)
	if speaker.is_empty():
		return {}
	var text: String = _pick_line(entry["lines"], String(speaker.get("character", "")), speaker.get("lines", []))
	if text.is_empty():
		return {}
	if float(entry["cooldown"]) > 0.0:
		_cooldowns[event] = float(entry["cooldown"])
	_recent.append(text)
	if _recent.size() > RECENT_LINES:
		_recent.remove_at(0)
	history.append({"event": event, "friend": int(speaker["id"]), "text": text})
	return {"event": event, "friend": int(speaker["id"]), "text": text, "face": int(entry["face"]),
			"priority": int(entry["priority"]), "nalada": float(entry["nalada"]), "pohoda": float(entry["pohoda"]),
			"mood_all": bool(entry["mood_all"])}


func _pick_by_talk(present: Array[Dictionary]) -> Dictionary:
	var total: float = 0.0
	for friend: Dictionary in present:
		total += _talk_of(friend)
	var roll: float = _rng.randf() * total
	for friend: Dictionary in present:
		roll -= _talk_of(friend)
		if roll <= 0.0:
			return friend
	return present[present.size() - 1]


static func _talk_of(friend: Dictionary) -> float:
	var character_id: String = String(friend.get("character", ""))
	return float(TableTalk.CHARACTERS[character_id]["talk"]) if TableTalk.CHARACTERS.has(character_id) else 1.0


## A line under "any" or the friend's character, not one said lately while another is left. The friend's own lines
## for the event (`own`, from their sheet) take the place of those.
func _pick_line(lines: Dictionary, character_id: String, own: Variant = []) -> String:
	var choices: Array[String] = []
	for text: Variant in (own as Array) if own is Array else []:
		if not choices.has(String(text)):
			choices.append(String(text))
	for key: String in ["any", character_id] if choices.is_empty() else []:
		for text: String in lines.get(key, []):
			if not choices.has(text):
				choices.append(text)
	if choices.is_empty():
		return ""
	var fresh: Array[String] = choices.filter(func(text: String) -> bool: return not _recent.has(text))
	if not fresh.is_empty():
		choices = fresh
	return choices[_rng.randi_range(0, choices.size() - 1)]
