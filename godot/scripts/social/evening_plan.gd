class_name EveningPlan
extends RefCounted
## The start of the evening (G3 slice B): the friends write that they are on the way, then knock one by
## one; a friend who comes in greets by how warm the room is; once everybody sits, somebody says so.
## The objective line names the first thing still to do. Logic without UI or nodes: the game feeds it
## time and facts, shows what it says and walks the friends in; the logic test drives it alone.
##
## Content is plain data (`data/social/evening.json`):
##   {"messages": [{"at": s, "from": role, "text": "..."}],
##    "arrival": {"first": s, "gap": s, "soon": s, "soon_gap": s},
##    "greet_warm": [...], "greet_cold": [...], "all_seated": [...],
##    "objectives": {"stove": "...", "box": "...", "wait": "...", "open": "..."}}
## Roles a, b, c are the friends in the order they come (the phone's roles); times are seconds from
## the start of the evening. Nobody waits for the player: the friends come at their times anyway, and
## sooner once the stove burns and the game lies on the table.

## A friend's message for the phone's group thread.
signal message_due(role: String, text: String)
## Friend `friend` (0, 1, 2: the order they come in) knocks on the door.
signal knocked(friend: int)

const DEFAULT_FILE: String = "res://data/social/evening.json"
const ROLES: PackedStringArray = ["a", "b", "c"]
const OBJECTIVE_KEYS: PackedStringArray = ["stove", "box", "wait", "open"]
const ARRIVAL_KEYS: PackedStringArray = ["first", "gap", "soon", "soon_gap"]
## From this fire level a friend coming in finds the room warm.
const WARM_AT: float = 0.5
const MAX_MESSAGE_CHARS: int = 90
const MAX_LINE_CHARS: int = 70
const MAX_OBJECTIVE_CHARS: int = 32

## Seconds since the start of the evening (in the plan's own time: see `setup`'s `speed`).
var clock: float = 0.0

var _speed: float = 1.0
var _friends: int = 0
var _messages: Array[Dictionary] = []          # {at, from, text}, by time
var _sent: int = 0
var _knock_at: PackedFloat64Array = PackedFloat64Array()
var _knocks: int = 0
var _soon: bool = false
var _arrival: Dictionary[String, float] = {}
var _greet_warm: PackedStringArray = PackedStringArray()
var _greet_cold: PackedStringArray = PackedStringArray()
var _all_seated: PackedStringArray = PackedStringArray()
var _objectives: Dictionary[String, String] = {}
var _last_line: String = ""
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## The JSON content as a dictionary, or {} when the file is missing or broken.
static func read_file(path: String = DEFAULT_FILE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Takes the content, how many friends come (at most 3) and a seed for the choice of lines. `speed`
## above 1 makes every time of the content come that many times sooner (the autotest). Returns the
## problems found in the content (empty when it is fine).
func setup(data: Dictionary, friends: int, seed_value: int, speed: float = 1.0) -> PackedStringArray:
	var problems: PackedStringArray = _read(data)
	_friends = clampi(friends, 0, ROLES.size())
	_speed = maxf(speed, 0.001)
	_rng.seed = seed_value
	clock = 0.0
	_sent = 0
	_knocks = 0
	_soon = false
	_last_line = ""
	_knock_at.resize(_friends)
	for friend: int in range(_friends):
		_knock_at[friend] = (_arrival.get("first", 40.0) + _arrival.get("gap", 25.0) * friend) / _speed
	return problems


## Advances the evening. `tasks_done`: the stove burns and the game lies on the table; from the first
## frame it is true, the friends who have not knocked yet come sooner.
func tick(delta: float, tasks_done: bool) -> void:
	clock += delta
	if tasks_done and not _soon:
		_soon = true
		for friend: int in range(_knocks, _friends):
			var soon_at: float = clock + (_arrival.get("soon", 5.0) + _arrival.get("soon_gap", 12.0) * (friend - _knocks)) / _speed
			_knock_at[friend] = minf(_knock_at[friend], soon_at)
	while _sent < _messages.size() and float(_messages[_sent]["at"]) / _speed <= clock:
		var due: Dictionary = _messages[_sent]
		_sent += 1
		message_due.emit(String(due["from"]), String(due["text"]))
	while _knocks < _friends and _knock_at[_knocks] <= clock:
		_knocks += 1
		knocked.emit(_knocks - 1)


## How many friends have knocked so far.
func knocks() -> int:
	return _knocks


## When friend `friend` knocks (or knocked), in seconds of `clock`.
func knock_time(friend: int) -> float:
	return _knock_at[friend] if friend >= 0 and friend < _friends else INF


## How many of the messages have been sent.
func messages_sent() -> int:
	return _sent


func message_count() -> int:
	return _messages.size()


## What a friend says on coming in, by the fire level (0..1) of the stove.
func greeting(fire_level: float) -> String:
	return _pick(_greet_warm if fire_level >= WARM_AT else _greet_cold)


## What somebody says when the last friend has sat down.
func all_seated_line() -> String:
	return _pick(_all_seated)


## The first thing still to do, or "" when there is nothing (the game is out).
func objective(stove_burning: bool, box_on_table: bool, all_seated: bool, game_out: bool) -> String:
	if game_out:
		return ""
	if not stove_burning:
		return _objectives.get("stove", "")
	if not box_on_table:
		return _objectives.get("box", "")
	if not all_seated:
		return _objectives.get("wait", "")
	return _objectives.get("open", "")


## A line from `list`, not the one said last when there is another.
func _pick(list: PackedStringArray) -> String:
	if list.is_empty():
		return ""
	var line: String = list[_rng.randi_range(0, list.size() - 1)]
	if line == _last_line and list.size() > 1:
		line = list[(list.find(line) + 1 + _rng.randi_range(0, list.size() - 2)) % list.size()]
	_last_line = line
	return line


func _read(data: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_messages.clear()
	var raw_messages: Variant = data.get("messages", [])
	if not raw_messages is Array:
		problems.append("messages is not a list")
		raw_messages = []
	for entry: Variant in raw_messages:
		if not entry is Dictionary:
			problems.append("a message is not an object")
			continue
		var at: Variant = (entry as Dictionary).get("at", null)
		var role: String = String((entry as Dictionary).get("from", ""))
		var text: String = String((entry as Dictionary).get("text", "")).strip_edges()
		if not (at is float or at is int) or float(at) < 0.0:
			problems.append("message '%s' has no time" % text)
		elif not ROLES.has(role):
			problems.append("message '%s' is from an unknown role '%s'" % [text, role])
		elif text.is_empty() or text.length() > MAX_MESSAGE_CHARS:
			problems.append("message from %s is empty or longer than %d characters: '%s'" % [role, MAX_MESSAGE_CHARS, text])
		else:
			_messages.append({"at": float(at), "from": role, "text": text})
	_messages.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["at"]) < float(b["at"]))

	_arrival.clear()
	var arrival: Variant = data.get("arrival", {})
	for key: String in ARRIVAL_KEYS:
		var value: Variant = (arrival as Dictionary).get(key, null) if arrival is Dictionary else null
		if not (value is float or value is int) or float(value) <= 0.0:
			problems.append("arrival.%s is not a time above 0" % key)
		else:
			_arrival[key] = float(value)

	_greet_warm = _read_lines(data, "greet_warm", problems)
	_greet_cold = _read_lines(data, "greet_cold", problems)
	_all_seated = _read_lines(data, "all_seated", problems)

	_objectives.clear()
	var objectives: Variant = data.get("objectives", {})
	for key: String in OBJECTIVE_KEYS:
		var text: String = String((objectives as Dictionary).get(key, "")).strip_edges() if objectives is Dictionary else ""
		if text.is_empty() or text.length() > MAX_OBJECTIVE_CHARS:
			problems.append("objective '%s' is missing or longer than %d characters" % [key, MAX_OBJECTIVE_CHARS])
		else:
			_objectives[key] = text
	return problems


func _read_lines(data: Dictionary, key: String, problems: PackedStringArray) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var raw: Variant = data.get(key, null)
	if not raw is Array or (raw as Array).is_empty():
		problems.append("%s is missing or empty" % key)
		return lines
	for entry: Variant in raw:
		var line: String = String(entry).strip_edges() if entry is String else ""
		if line.is_empty() or line.length() > MAX_LINE_CHARS:
			problems.append("%s has an empty line or one longer than %d characters: '%s'" % [key, MAX_LINE_CHARS, line])
		else:
			lines.append(line)
	return lines
