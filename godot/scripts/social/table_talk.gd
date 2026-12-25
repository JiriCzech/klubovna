class_name TableTalk
extends RefCounted
## The friends at the card table come alive: their moods (`FriendMood`) follow the card game and the
## warmth of the room, and now and then a friend says a short line that fits the moment, the mood and
## the friend's character. The player's quick reactions change a friend's mood and get an answer.
## No drawing: the game shows the line as a subtitle and the faces; the logic test drives it alone.
## Its own random numbers (seeded), so the card game's are untouched.
##
## Lines are plain data (`data/social/lines.json`): {"lines": {situation: {key: ["text", ...]}}}.
## A key is "any", a tag (`FriendMood.TAGS`) or a character (`CHARACTERS`); a friend picks from the
## lists under "any", its tag and its character. Every situation needs a line for every tag and character.
## One line at a time: a line waits for silence; a line about the round or the game may wait a moment
## for the current one to end; an answer to the player's reaction cuts in.

## A friend says a line. `face` is the expression to show with it (`CharacterRig.ExpressionState`) or -1.
signal spoke(seat: int, text: String, face: int)
## A friend got cold, or warm again. What is said about it belongs to the room's reactions (`RoomReactions`).
signal comfort_changed(seat: int, cold: bool)

const DEFAULT_FILE: String = "res://data/social/lines.json"
const MAX_LINE_CHARS: int = 70
## How often each situation gets a line, and how much it matters (see `_offer`).
const SITUATIONS: Dictionary[String, Dictionary] = {
	"own_call": {"chance": 0.8, "priority": 1},
	"own_set_good": {"chance": 0.7, "priority": 1},
	"own_set_bad": {"chance": 0.8, "priority": 1},
	"peeked_at": {"chance": 0.5, "priority": 1},
	"swapped_with": {"chance": 0.8, "priority": 1},
	"player_set_good": {"chance": 0.5, "priority": 1},
	"player_set_bad": {"chance": 0.6, "priority": 1},
	"player_call": {"chance": 0.4, "priority": 1},
	"idle": {"chance": 1.0, "priority": 0},
	"round_best": {"chance": 0.9, "priority": 2},
	"round_penalty": {"chance": 1.0, "priority": 2},
	"dropped": {"chance": 1.0, "priority": 2},
	"storm_own": {"chance": 1.0, "priority": 3},
	"storm_other": {"chance": 1.0, "priority": 3},
	"game_won": {"chance": 1.0, "priority": 3},
	"game_lost": {"chance": 0.7, "priority": 3},
	"react_squint": {"chance": 1.0, "priority": 4},
	"react_laugh": {"chance": 1.0, "priority": 4},
	"react_praise": {"chance": 1.0, "priority": 4},
	"react_tease": {"chance": 1.0, "priority": 4},
}
## From this priority a line may wait for the current one; from INTERRUPT_PRIORITY it cuts in.
const QUEUE_PRIORITY: int = 2
const INTERRUPT_PRIORITY: int = 4
## The friends' characters: resting spirits and how talkative they are. Same order as the card players'
## profiles in `CardTable.NPC_PROFILES` (careful, risk-taker, forgetful), so talk and play match.
const CHARACTER_ORDER: PackedStringArray = ["klidny", "hecir", "vesely"]
const CHARACTERS: Dictionary[String, Dictionary] = {
	"klidny": {"rest": 0.0, "talk": 0.7},
	"hecir": {"rest": 0.3, "talk": 1.0},
	"vesely": {"rest": 0.6, "talk": 1.2},
}
## The player's quick reactions: what each does to the friend's spirits, by character.
const REACTIONS: Dictionary[StringName, Dictionary] = {
	&"squint": {"label": "Přimhouřit oči", "nalada": {"klidny": -0.2, "hecir": 0.3, "vesely": -0.4}},
	&"laugh": {"label": "Zasmát se", "nalada": {"klidny": 0.4, "hecir": 0.5, "vesely": 0.8}},
	&"praise": {"label": "Pochválit", "nalada": {"klidny": 0.8, "hecir": 0.6, "vesely": 0.7}},
	&"tease": {"label": "Rýpnout si", "nalada": {"klidny": -0.6, "hecir": 0.4, "vesely": -0.3}},
}
const REACTION_ORDER: Array[StringName] = [&"squint", &"laugh", &"praise", &"tease"]
## Mood changes by the card game (spirits).
const MOOD_OWN_CALL: float = 0.2
const MOOD_SET_GOOD: float = 0.6
const MOOD_SET_BAD: float = -0.7
const MOOD_SET_PENALTY: float = -1.0
const MOOD_PEEKED_AT: float = -0.2
const MOOD_SWAPPED_WITH: float = -0.5
const MOOD_SWAPPER: float = 0.2
const MOOD_ROUND_BEST: float = 0.8
const MOOD_ROUND_WORST: float = -0.4
const MOOD_ROUND_PENALTY: float = -1.0
const MOOD_STORM_OWN: float = 1.5
const MOOD_STORM_OTHER: float = -0.8
const MOOD_DROPPED: float = 1.0
const MOOD_GAME_WON: float = 1.5
const MOOD_GAME_LOST: float = -0.5
## Timing (seconds).
const LINE_LEAST_SEC: float = 2.5
const LINE_PER_CHAR_SEC: float = 0.055
const LINE_MOST_SEC: float = 5.5
const GAP_SEC: float = 5.0              # silence before a line of low priority
const SPEAKER_REST_SEC: float = 14.0    # a friend's next line of low priority comes no sooner
## A waiting line is dropped when it has waited this long: longer than the longest line, so it follows the
## current line unless an answer to a reaction cuts in between.
const PENDING_SEC: float = 6.0
const IDLE_LEAST_SEC: float = 40.0      # after this long in silence somebody says something by the mood
const IDLE_MOST_SEC: float = 75.0
const REACT_COOLDOWN_SEC: float = 6.0
const REACT_AFTER_TURN_SEC: float = 8.0 # a friend can still be reacted to this long after its turn (4 s was too short to read the keys)
const RECENT_LINES: int = 6             # a line said lately is not picked again while others are left
const HISTORY_SIZE: int = 60

## Scales every chance of a line (1 = as designed). Tests set it high to force lines.
var chance_scale: float = 1.0
## Lines said so far (the last HISTORY_SIZE): {seat, text, situation}.
var history: Array[Dictionary] = []
var lines_said: int = 0
var reactions_made: int = 0

var _lines: Dictionary[String, Dictionary] = {}     # situation -> {key -> Array[String]}
var _npc: Array[bool] = []
var _characters: PackedStringArray = PackedStringArray()
var _own: Array[Dictionary] = []                    # by seat: the friend's own lines, situation -> Array of texts
var _moods: Array[FriendMood] = []                  # null for the player's seat
var _tags: Array[StringName] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _current: Dictionary = {}                       # the line being said: {seat, text, face, priority, situation, left}
var _pending: Dictionary = {}                       # one line waiting for the current one to end
var _since_end: float = 1000.0
var _idle_left: float = IDLE_MOST_SEC
var _speaker_rest: Dictionary[int, float] = {}
var _recent: Array[String] = []
var _last_speaker: int = -1
var _react_cooldown: float = 0.0
var _turn_seat: int = -1
var _prev_turn_seat: int = -1
var _since_turn_change: float = 1000.0


## The JSON content as a dictionary, or {} when the file is missing or broken.
static func read_file(path: String = DEFAULT_FILE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## The character of the friend at a seat of the card table, matched to the card player's profile there
## (`CardTable.open` gives seat `index` the profile `NPC_PROFILES[index % size]`).
static func character_for(seat_index: int) -> String:
	return CHARACTER_ORDER[seat_index % CHARACTER_ORDER.size()]


## The face between events by the tag (`CharacterRig.ExpressionState`).
static func face_for_tag(tag_id: StringName) -> CharacterRig.ExpressionState:
	if tag_id == FriendMood.TAG_NADSENY:
		return CharacterRig.ExpressionState.SMILE
	if tag_id == FriendMood.TAG_OTRAVENY:
		return CharacterRig.ExpressionState.SUSPICIOUS
	return CharacterRig.ExpressionState.NEUTRAL


## Takes the lines and the seats of the table in playing order ({"npc": bool, "character": id}; the
## player's seat has npc false). Returns the problems found in the lines (empty when they are fine).
func setup(data: Dictionary, seats: Array[Dictionary], rng_seed: int) -> PackedStringArray:
	_rng.seed = rng_seed
	_npc.clear()
	_characters = PackedStringArray()
	_moods.clear()
	_tags.clear()
	_own.clear()
	for seat: Dictionary in seats:
		var npc: bool = bool(seat.get("npc", false))
		var own: Variant = seat.get("lines", {})
		_own.append(own as Dictionary if own is Dictionary else {})
		var character_id: String = String(seat.get("character", CHARACTER_ORDER[0]))
		if not CHARACTERS.has(character_id):
			character_id = CHARACTER_ORDER[0]
		_npc.append(npc)
		_characters.append(character_id)
		var friend_mood: FriendMood = FriendMood.new(float(CHARACTERS[character_id]["rest"])) if npc else null
		_moods.append(friend_mood)
		_tags.append(friend_mood.tag() if friend_mood != null else &"")
	history.clear()
	lines_said = 0
	reactions_made = 0
	_current = {}
	_pending = {}
	_since_end = 1000.0
	_speaker_rest.clear()
	_recent.clear()
	_last_speaker = -1
	_react_cooldown = 0.0
	_turn_seat = -1
	_prev_turn_seat = -1
	_since_turn_change = 1000.0
	_idle_left = _rng.randf_range(IDLE_LEAST_SEC, IDLE_MOST_SEC)
	return _read_lines(data)


func seat_count() -> int:
	return _npc.size()


func is_friend(seat: int) -> bool:
	return seat >= 0 and seat < _npc.size() and _npc[seat]


func mood(seat: int) -> FriendMood:
	return _moods[seat] if is_friend(seat) else null


func tag(seat: int) -> StringName:
	return _moods[seat].tag() if is_friend(seat) else &""


func character(seat: int) -> String:
	return _characters[seat] if seat >= 0 and seat < _characters.size() else ""


## The face a friend shows between events.
func resting_face(seat: int) -> CharacterRig.ExpressionState:
	return face_for_tag(tag(seat))


## The line being said, {} in silence: {seat, text, face, priority, situation, left (seconds)}.
func current() -> Dictionary:
	return _current


## 0 = cold room, 1 = full fire. Comfort follows it over minutes.
func set_warmth(level: float) -> void:
	for mood_of: FriendMood in _moods:
		if mood_of != null:
			mood_of.warmth = clampf(level, 0.0, 1.0)


func tick(delta: float) -> void:
	for seat: int in range(_moods.size()):
		if _moods[seat] == null:
			continue
		_moods[seat].tick(delta)
		var now: StringName = _moods[seat].tag()
		if now != _tags[seat]:
			var was: StringName = _tags[seat]
			_tags[seat] = now
			if now == FriendMood.TAG_ZMRZLY or was == FriendMood.TAG_ZMRZLY:
				comfort_changed.emit(seat, now == FriendMood.TAG_ZMRZLY)
	for seat: int in _speaker_rest.keys():
		_speaker_rest[seat] -= delta
		if _speaker_rest[seat] <= 0.0:
			_speaker_rest.erase(seat)
	_react_cooldown = maxf(_react_cooldown - delta, 0.0)
	_since_turn_change += delta
	if not _pending.is_empty():
		_pending["wait"] = float(_pending["wait"]) - delta
		if float(_pending["wait"]) <= 0.0:
			_pending = {}
	if not _current.is_empty():
		_current["left"] = float(_current["left"]) - delta
		if float(_current["left"]) <= 0.0:
			_current = {}
			_since_end = 0.0
			if not _pending.is_empty():
				var next: Dictionary = _pending
				_pending = {}
				_say(next)
		return
	_since_end += delta
	_idle_left -= delta
	if _idle_left <= 0.0:
		_idle_left = _rng.randf_range(IDLE_LEAST_SEC, IDLE_MOST_SEC)
		var speaker: int = _pick_speaker(-1)
		if speaker >= 0:
			_offer(speaker, "idle")


## A card game event (`CardGameRules.happened`): moods change, and maybe somebody says something.
func on_event(event: Dictionary) -> void:
	var kind: String = String(event.get("type", ""))
	var seat: int = int(event.get("seat", -1))
	match kind:
		"turn":
			if seat != _turn_seat:
				_prev_turn_seat = _turn_seat
				_turn_seat = seat
				_since_turn_change = 0.0
		"reveal_start", "round_result", "game_over":
			if _turn_seat != -1:
				_prev_turn_seat = _turn_seat
				_turn_seat = -1
				_since_turn_change = 0.0
	match kind:
		"call":
			if is_friend(seat):
				_nudge(seat, MOOD_OWN_CALL)
				_offer(seat, "own_call")
			else:
				_offer(_pick_speaker(seat), "player_call")
		"set_matched":
			if is_friend(seat):
				_nudge(seat, MOOD_SET_GOOD)
				_offer(seat, "own_set_good")
			else:
				_offer(_pick_speaker(seat), "player_set_good")
		"set_failed":
			if is_friend(seat):
				_nudge(seat, MOOD_SET_PENALTY if bool(event.get("penalty", false)) else MOOD_SET_BAD)
				_offer(seat, "own_set_bad")
			else:
				_offer(_pick_speaker(seat), "player_set_bad")
		"power_peek":
			var target: int = int(event.get("target", -1))
			if target != seat and is_friend(target):
				_nudge(target, MOOD_PEEKED_AT)
				_offer(target, "peeked_at")
		"power_swap":
			var victim: int = int(event.get("target", -1))
			_nudge(seat, MOOD_SWAPPER)
			if victim != seat and is_friend(victim):
				_nudge(victim, MOOD_SWAPPED_WITH)
				_offer(victim, "swapped_with")
		"round_result":
			_on_round_result(event)
		"score_written":
			var lucky: Array[int] = []
			for dropped: Variant in event.get("dropped", []):
				if is_friend(int(dropped)):
					lucky.append(int(dropped))
					_nudge(int(dropped), MOOD_DROPPED)
			if not lucky.is_empty():
				_offer(lucky[_rng.randi_range(0, lucky.size() - 1)], "dropped")
		"game_over":
			var winners: Array[int] = []
			for winner: Variant in event.get("winners", []):
				winners.append(int(winner))
			var won: Array[int] = []
			for index: int in range(_npc.size()):
				if not is_friend(index):
					continue
				if winners.has(index):
					won.append(index)
					_nudge(index, MOOD_GAME_WON)
				else:
					_nudge(index, MOOD_GAME_LOST)
			if not won.is_empty():
				_offer(won[_rng.randi_range(0, won.size() - 1)], "game_won")
			else:
				_offer(_pick_speaker(-1), "game_lost")


## The friend the player's quick reaction goes to: the friend on turn, or the friend whose turn has just
## ended (REACT_AFTER_TURN_SEC). -1: nobody.
func reaction_target() -> int:
	if is_friend(_turn_seat):
		return _turn_seat
	if is_friend(_prev_turn_seat) and _since_turn_change <= REACT_AFTER_TURN_SEC:
		return _prev_turn_seat
	return -1


func can_react() -> bool:
	return _react_cooldown <= 0.0 and reaction_target() != -1


## The player reacts to a friend (`REACTIONS`; `seat` -1: `reaction_target`). The friend's spirits change
## by its character and it answers at once. False when not possible now (cooldown, nobody to react to).
func react(kind: StringName, seat: int = -1) -> bool:
	var target: int = reaction_target() if seat < 0 else seat
	if not REACTIONS.has(kind) or not is_friend(target) or _react_cooldown > 0.0:
		return false
	var change: float = float((REACTIONS[kind]["nalada"] as Dictionary)[_characters[target]])
	_nudge(target, change)
	_react_cooldown = REACT_COOLDOWN_SEC
	reactions_made += 1
	var face: int = CharacterRig.ExpressionState.SMILE if change > 0.0 else CharacterRig.ExpressionState.SUSPICIOUS
	_offer(target, "react_%s" % kind, face)
	return true


func react_cooldown_left() -> float:
	return _react_cooldown


## A friend says words that come from outside the card game (the room's reactions), by the same rules as its own
## lines: one line at a time, `priority` decides whether it waits, cuts in or is dropped. `situation` names it in
## `history`. False when the line was dropped.
func say(seat: int, text: String, face: int, situation: String, priority: int) -> bool:
	if not is_friend(seat) or text.is_empty():
		return false
	var line: Dictionary = {"seat": seat, "text": text, "face": face, "priority": priority, "situation": situation,
			"wait": PENDING_SEC}
	if _current.is_empty() or priority >= INTERRUPT_PRIORITY:
		_say(line)
		return true
	if priority >= QUEUE_PRIORITY and (_pending.is_empty() or priority > int(_pending["priority"])):
		_pending = line
		return true
	return false


## Moves a friend's mood from outside the card game (a room reaction).
func nudge(seat: int, by_nalada: float, by_pohoda: float = 0.0) -> void:
	if is_friend(seat):
		_moods[seat].nudge(by_nalada, by_pohoda)


## How long a line stays up.
static func line_seconds(text: String) -> float:
	return clampf(LINE_LEAST_SEC + LINE_PER_CHAR_SEC * text.length(), LINE_LEAST_SEC, LINE_MOST_SEC)


# --------------------------------------------------------------------------------------------

func _on_round_result(event: Dictionary) -> void:
	var sums: Array = Array(event.get("sums", []))
	if sums.is_empty():
		return
	var lowest: int = int(sums[0])
	var highest: int = int(sums[0])
	for sum: Variant in sums:
		lowest = mini(lowest, int(sum))
		highest = maxi(highest, int(sum))
	var storm: int = int(event.get("storm", -1))
	var penalised: int = int(event.get("penalised", -1))
	var best: Array[int] = []
	var penalty_seat: int = -1
	for index: int in range(mini(sums.size(), _npc.size())):
		if not is_friend(index):
			continue
		if storm != -1:
			_nudge(index, MOOD_STORM_OWN if index == storm else MOOD_STORM_OTHER)
		elif index == penalised:
			_nudge(index, MOOD_ROUND_PENALTY)
			penalty_seat = index
		elif int(sums[index]) == lowest:
			_nudge(index, MOOD_ROUND_BEST)
			best.append(index)
		elif int(sums[index]) == highest:
			_nudge(index, MOOD_ROUND_WORST)
	if storm != -1:
		if is_friend(storm):
			_offer(storm, "storm_own")
		else:
			_offer(_pick_speaker(storm), "storm_other")
	elif penalty_seat != -1:
		_offer(penalty_seat, "round_penalty")
	elif not best.is_empty():
		_offer(best[_rng.randi_range(0, best.size() - 1)], "round_best")


func _nudge(seat: int, by: float) -> void:
	if is_friend(seat):
		_moods[seat].nudge(by)


## A friend to speak about somebody else's move: not `about`, by talkativeness; while another friend is
## there, not one who rests (spoke lately) and not the last speaker. -1 when there is no friend.
func _pick_speaker(about: int) -> int:
	var choices: Array[int] = []
	for index: int in range(_npc.size()):
		if is_friend(index) and index != about:
			choices.append(index)
	var rested: Array[int] = choices.filter(func(index: int) -> bool: return not _speaker_rest.has(index))
	if not rested.is_empty():
		choices = rested
	if choices.size() > 1 and choices.has(_last_speaker):
		choices.erase(_last_speaker)
	if choices.is_empty():
		return -1
	var total: float = 0.0
	for index: int in choices:
		total += float(CHARACTERS[_characters[index]]["talk"])
	var roll: float = _rng.randf() * total
	for index: int in choices:
		roll -= float(CHARACTERS[_characters[index]]["talk"])
		if roll <= 0.0:
			return index
	return choices[choices.size() - 1]


## A friend may say a line about `situation`. Low priority: only after GAP_SEC of silence, not from a
## friend who spoke lately, by chance and the friend's talkativeness. QUEUE_PRIORITY and up: always by
## its chance, and it may wait (PENDING_SEC) for the current line. INTERRUPT_PRIORITY: at once.
func _offer(seat: int, situation: String, face: int = -1) -> void:
	if not is_friend(seat) or not SITUATIONS.has(situation):
		return
	var priority: int = int(SITUATIONS[situation]["priority"])
	var chance: float = float(SITUATIONS[situation]["chance"]) * chance_scale
	if priority < QUEUE_PRIORITY:
		if not _current.is_empty() or _since_end < GAP_SEC or _speaker_rest.has(seat):
			return
		chance *= float(CHARACTERS[_characters[seat]]["talk"])
	if _rng.randf() >= chance:
		return
	var text: String = _pick_line(situation, seat)
	if text.is_empty():
		return
	var line: Dictionary = {"seat": seat, "text": text, "face": face, "priority": priority, "situation": situation,
			"wait": PENDING_SEC}
	if _current.is_empty() or priority >= INTERRUPT_PRIORITY:
		_say(line)
	elif _pending.is_empty() or priority > int(_pending["priority"]):
		_pending = line


func _say(line: Dictionary) -> void:
	var seat: int = line["seat"]
	var text: String = line["text"]
	_current = line.duplicate()
	_current.erase("wait")
	_current["left"] = line_seconds(text)
	_since_end = 0.0
	_speaker_rest[seat] = SPEAKER_REST_SEC
	_last_speaker = seat
	_idle_left = _rng.randf_range(IDLE_LEAST_SEC, IDLE_MOST_SEC)
	_recent.append(text)
	if _recent.size() > RECENT_LINES:
		_recent.remove_at(0)
	lines_said += 1
	history.append({"seat": seat, "text": text, "situation": String(line["situation"])})
	if history.size() > HISTORY_SIZE:
		history.remove_at(0)
	spoke.emit(seat, text, int(line["face"]))


## A line for the situation that fits the friend's tag and character, not one said lately.
## The line the friend at `seat` would say in `situation` now ("" when there is none).
func line_for(situation: String, seat: int) -> String:
	return _pick_line(situation, seat) if seat >= 0 and seat < _characters.size() else ""


func _pick_line(situation: String, seat: int) -> String:
	var lists: Dictionary = _lines.get(situation, {})
	var choices: Array[String] = []
	# A friend's own lines for the situation (their sheet, `FriendSheets`) take the place of the shared ones.
	for text: Variant in (_own[seat].get(situation, []) as Array) if seat < _own.size() else []:
		if not choices.has(String(text)):
			choices.append(String(text))
	for key: String in ["any", String(tag(seat)), _characters[seat]] if choices.is_empty() else []:
		for text: String in lists.get(key, []):
			if not choices.has(text):
				choices.append(text)
	if choices.is_empty():
		return ""
	var fresh: Array[String] = choices.filter(func(text: String) -> bool: return not _recent.has(text))
	if not fresh.is_empty():
		return fresh[_rng.randi_range(0, fresh.size() - 1)]
	# Every one was said lately: the one said longest ago.
	var oldest: String = choices[0]
	for text: String in choices:
		if _recent.find(text) < _recent.find(oldest):
			oldest = text
	return oldest


func _read_lines(data: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_lines.clear()
	var raw: Variant = data.get("lines", null)
	if not raw is Dictionary:
		problems.append("lines is not an object")
		return problems
	var keys: Array[String] = ["any"]
	for tag_id: StringName in FriendMood.TAGS:
		keys.append(String(tag_id))
	for character_id: String in CHARACTER_ORDER:
		keys.append(character_id)
	for situation: Variant in raw:
		if not SITUATIONS.has(String(situation)):
			problems.append("unknown situation '%s'" % situation)
	for situation: String in SITUATIONS:
		var entry: Variant = (raw as Dictionary).get(situation, null)
		if not entry is Dictionary:
			problems.append("situation '%s' is missing or not an object" % situation)
			continue
		var lists: Dictionary = {}
		for key: Variant in entry:
			if not keys.has(String(key)):
				problems.append("situation '%s' has an unknown key '%s'" % [situation, key])
				continue
			var list: Variant = (entry as Dictionary)[key]
			if not list is Array:
				problems.append("situation '%s', key '%s' is not a list" % [situation, key])
				continue
			var texts: Array[String] = []
			for text: Variant in list:
				var line: String = String(text).strip_edges() if text is String else ""
				if line.is_empty():
					problems.append("situation '%s', key '%s' has an empty or non-text line" % [situation, key])
				elif line.length() > MAX_LINE_CHARS:
					problems.append("situation '%s': '%s' is longer than %d characters" % [situation, line, MAX_LINE_CHARS])
				else:
					texts.append(line)
			lists[String(key)] = texts
		for tag_id: StringName in FriendMood.TAGS:
			for character_id: String in CHARACTER_ORDER:
				var count: int = 0
				for key: String in ["any", String(tag_id), character_id]:
					count += (lists.get(key, []) as Array).size()
				if count == 0:
					problems.append("situation '%s' has no line for tag %s and character %s" % [situation, tag_id, character_id])
		_lines[situation] = lists
	return problems
