extends SceneTree
## Unit tests of the friends' moods and table talk (`FriendMood`, `TableTalk`, `data/social/lines.json`).
## No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/social_logic_test.gd
##
## Prints SOCIAL_LOGIC_OK <checks> or SOCIAL_LOGIC_FAIL with the failed checks; exit code 0 or 1.

## The player sits at 0; the friends at 1..3 get the characters of their card profiles.
const PLAYER: int = 0
## Czech past tense and a few words that give away the speaker's or the listener's gender.
## Words are runs of anything but spaces and punctuation (the regex's \w may know no Czech letters).
const GENDERED: String = "(?i)([^\\s.,!?…]+(l|la|lo|li|ly)\\s+(jsem|jsi|jsme|jste)(?![^\\s.,!?…])|(^|\\s)(jsem|jsi|jsme|jste)\\s+[^\\s.,!?…]+(l|la|lo|li|ly)(?![^\\s.,!?…])|(^|\\s)(rád|ráda|sám|sama)(?![^\\s.,!?…]))"

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	_test_mood_axes()
	_test_mood_comfort()
	_test_tags()
	_test_lines_file()
	_test_lines_bad_content()
	_test_characters_match_card_profiles()
	_test_events_change_moods()
	_test_round_and_game()
	_test_one_line_at_a_time()
	_test_no_repeats()
	_test_speakers_vary()
	_test_talkativeness()
	_test_seed()
	_test_cold_and_warm()
	_test_idle()
	_test_reactions()
	_test_faces()
	_test_say_from_outside()
	_test_room_reactions_file()
	_test_room_reactions_rules()
	_test_room_reactions_bad_content()
	if _failures.is_empty():
		print("SOCIAL_LOGIC_OK %d checks" % _checks)
	else:
		print("SOCIAL_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


## A talk at a table of four: the player at 0, friends at 1..3. Fails the test when the lines have problems.
func _talk(rng_seed: int = 5, chance_scale: float = 1.0) -> TableTalk:
	var talk: TableTalk = TableTalk.new()
	var seats: Array[Dictionary] = [{"npc": false}]
	for index: int in range(1, 4):
		seats.append({"npc": true, "character": TableTalk.character_for(index)})
	var problems: PackedStringArray = talk.setup(TableTalk.read_file(), seats, rng_seed)
	_check(problems.is_empty(), "the real lines have problems: %s" % "; ".join(problems))
	talk.chance_scale = chance_scale
	# A room warm enough that nobody gets cold unless a test lets the stove go out.
	talk.set_warmth(0.6)
	return talk


## Cuts the test's listeners off a talk: a listener that holds the talk itself would keep it alive for ever.
func _release(talk: TableTalk) -> void:
	for connection: Dictionary in talk.spoke.get_connections():
		talk.spoke.disconnect(connection["callable"])


## The seat of the friend with this character.
func _seat_of(talk: TableTalk, character_id: String) -> int:
	for seat: int in range(talk.seat_count()):
		if talk.is_friend(seat) and talk.character(seat) == character_id:
			return seat
	return -1


## Advances the talk in small steps.
func _run(talk: TableTalk, seconds: float, step: float = 0.1) -> void:
	var left: float = seconds
	while left > 0.0:
		talk.tick(minf(step, left))
		left -= step


## Waits (in steps) until the talk is silent and GAP_SEC has passed and no friend rests.
func _settle(talk: TableTalk) -> void:
	_run(talk, TableTalk.LINE_MOST_SEC + TableTalk.SPEAKER_REST_SEC + 0.5)


# --------------------------------------------------------------------------------------------
# FriendMood
# --------------------------------------------------------------------------------------------

func _test_mood_axes() -> void:
	var mood: FriendMood = FriendMood.new(0.3)
	_check(is_equal_approx(mood.nalada, 0.3), "a mood starts at its resting spirits")
	mood.nudge(5.0, 5.0)
	_check(mood.nalada == FriendMood.LIMIT and mood.pohoda == FriendMood.LIMIT, "nudges stop at +2 (got %.2f, %.2f)" % [mood.nalada, mood.pohoda])
	mood.nudge(-9.0, -9.0)
	_check(mood.nalada == -FriendMood.LIMIT and mood.pohoda == -FriendMood.LIMIT, "nudges stop at -2 (got %.2f, %.2f)" % [mood.nalada, mood.pohoda])
	var drifting: FriendMood = FriendMood.new(0.0)
	drifting.nudge(2.0)
	drifting.tick(10.0)
	_check(is_equal_approx(drifting.nalada, 2.0 - FriendMood.NALADA_BACK_PER_SEC * 10.0), "spirits drift back by %.2f a second (got %.3f after 10 s)" % [FriendMood.NALADA_BACK_PER_SEC, drifting.nalada])
	drifting.tick(1000.0)
	_check(is_equal_approx(drifting.nalada, 0.0), "spirits end at the resting value, not past it (got %.3f)" % drifting.nalada)
	var low: FriendMood = FriendMood.new(0.6)
	low.nudge(-2.6)
	low.tick(1000.0)
	_check(is_equal_approx(low.nalada, 0.6), "low spirits come back up to the resting value (got %.3f)" % low.nalada)


func _test_mood_comfort() -> void:
	var mood: FriendMood = FriendMood.new()
	_check(is_equal_approx(mood.pohoda, FriendMood.POHODA_START), "comfort starts at %.1f" % FriendMood.POHODA_START)
	mood.warmth = 0.0
	var cold_after: float = -1.0
	for second: int in range(1, 600):
		mood.tick(1.0)
		if cold_after < 0.0 and mood.tag() == FriendMood.TAG_ZMRZLY:
			cold_after = float(second)
	_check(cold_after >= 120.0 and cold_after <= 240.0, "by a cold stove a friend gets cold after 2 to 4 minutes (got %.0f s)" % cold_after)
	_check(is_equal_approx(mood.pohoda, FriendMood.POHODA_COLD), "comfort settles at the cold value (got %.2f)" % mood.pohoda)
	mood.warmth = 1.0
	var warm_after: float = -1.0
	for second: int in range(1, 900):
		mood.tick(1.0)
		if warm_after < 0.0 and mood.tag() != FriendMood.TAG_ZMRZLY:
			warm_after = float(second)
	_check(warm_after > 0.0 and warm_after <= 120.0, "by a full fire the cold is gone within 2 minutes (got %.0f s)" % warm_after)
	_check(is_equal_approx(mood.pohoda, FriendMood.POHODA_WARM), "comfort settles at the warm value (got %.2f)" % mood.pohoda)
	mood.warmth = 7.0
	_check(is_equal_approx(mood.comfort_goal(), FriendMood.POHODA_WARM), "warmth above 1 counts as a full fire")


func _test_tags() -> void:
	var mood: FriendMood = FriendMood.new()
	var cases: Array = [[0.0, 0.0, FriendMood.TAG_SOUSTREDENY], [0.99, 0.0, FriendMood.TAG_SOUSTREDENY],
			[1.0, 0.0, FriendMood.TAG_NADSENY], [-1.0, 0.0, FriendMood.TAG_OTRAVENY], [-0.99, 0.0, FriendMood.TAG_SOUSTREDENY],
			[2.0, -1.0, FriendMood.TAG_ZMRZLY], [-2.0, -1.5, FriendMood.TAG_ZMRZLY], [0.0, -0.99, FriendMood.TAG_SOUSTREDENY]]
	for case: Array in cases:
		mood.nalada = case[0]
		mood.pohoda = case[1]
		_check(mood.tag() == case[2], "nálada %.2f, pohoda %.2f gives the tag %s (got %s)" % [case[0], case[1], case[2], mood.tag()])


# --------------------------------------------------------------------------------------------
# The lines
# --------------------------------------------------------------------------------------------

func _test_lines_file() -> void:
	var data: Dictionary = TableTalk.read_file()
	_check(not data.is_empty(), "lines.json is read and is an object")
	var lines: Dictionary = data.get("lines", {})
	var gendered: RegEx = RegEx.create_from_string(GENDERED)
	var count: int = 0
	var seen: Dictionary[String, String] = {}
	for situation: String in lines:
		for key: String in lines[situation]:
			for text: String in lines[situation][key]:
				count += 1
				var found: RegExMatch = gendered.search(text)
				_check(found == null, "'%s' (%s) gives away a gender: '%s'" % [text, situation, found.get_string() if found != null else ""])
				_check(text == text.strip_edges(), "'%s' has spaces at an end" % text)
				_check(not seen.has(text) or seen[text] == situation, "'%s' is in %s and %s" % [text, seen.get(text, ""), situation])
				seen[text] = situation
	_check(count >= 120, "at least 120 lines (got %d)" % count)
	for situation: String in TableTalk.SITUATIONS:
		_check(lines.has(situation), "lines.json has lines for %s" % situation)
	# The check itself catches what it is meant to catch.
	for bad: String in ["Vyhrál jsem!", "Jsem ráda.", "To jsi zahrála dobře.", "Sám nevím."]:
		_check(gendered.search(bad) != null, "the gender check catches '%s'" % bad)
	for fine: String in ["Dneska mi to jde!", "Jsem tu.", "Mysl je jinde."]:
		_check(gendered.search(fine) == null, "the gender check lets '%s' through" % fine)


func _test_lines_bad_content() -> void:
	var talk: TableTalk = TableTalk.new()
	var seats: Array[Dictionary] = [{"npc": false}, {"npc": true, "character": "klidny"}]
	var data: Dictionary = TableTalk.read_file().duplicate(true)
	var lines: Dictionary = data["lines"]
	lines.erase("idle")
	lines["nonsense"] = {"any": ["x"]}
	lines["own_call"]["mood"] = ["x"]
	lines["own_set_good"]["any"] = "not a list"
	lines["peeked_at"]["any"].append("")
	lines["peeked_at"]["any"].append(7)
	lines["swapped_with"]["any"].append("x".repeat(TableTalk.MAX_LINE_CHARS + 1))
	lines["dropped"] = {"zmrzly": ["Brr."]}
	var problems: PackedStringArray = talk.setup(data, seats, 1)
	var joined: String = " | ".join(problems)
	for expected: String in ["situation 'idle' is missing", "unknown situation 'nonsense'", "'own_call' has an unknown key 'mood'",
			"'own_set_good', key 'any' is not a list", "'peeked_at', key 'any' has an empty or non-text line",
			"is longer than %d characters" % TableTalk.MAX_LINE_CHARS, "'dropped' has no line for tag nadseny and character klidny"]:
		_check(joined.contains(expected), "bad lines are reported: '%s' (got %s)" % [expected, joined])
	_check(joined.count("'peeked_at', key 'any' has an empty or non-text line") == 2, "both the empty and the number line are reported")
	_check(not joined.contains("'dropped' has no line for tag zmrzly"), "a tag with a line is not reported")
	_check(TableTalk.new().setup({}, seats, 1) == PackedStringArray(["lines is not an object"]), "no lines at all is one problem")


func _test_characters_match_card_profiles() -> void:
	# The order of characters follows the card players' profiles: careful, risk-taker, forgetful.
	var profiles: Array[Dictionary] = CardTable.NPC_PROFILES
	_check(profiles.size() == TableTalk.CHARACTER_ORDER.size(), "one character per card profile")
	var careful: int = 0
	var risky: int = 0
	var forgetful: int = 0
	for index: int in range(profiles.size()):
		if float(profiles[index]["forget"]) < float(profiles[careful]["forget"]):
			careful = index
		if int(profiles[index]["max_unknown"]) > int(profiles[risky]["max_unknown"]):
			risky = index
		if float(profiles[index]["forget"]) > float(profiles[forgetful]["forget"]):
			forgetful = index
	_check(TableTalk.character_for(careful) == "klidny", "the careful player (profile %d) is klidný" % careful)
	_check(TableTalk.character_for(risky) == "hecir", "the risk-taker (profile %d) is hecíř" % risky)
	_check(TableTalk.character_for(forgetful) == "vesely", "the forgetful player (profile %d) is veselý" % forgetful)
	_check(TableTalk.character_for(4) == TableTalk.character_for(1), "seats past the profiles wrap like the profiles")


# --------------------------------------------------------------------------------------------
# Events
# --------------------------------------------------------------------------------------------

func _test_events_change_moods() -> void:
	var talk: TableTalk = _talk()
	var start: Array[float] = [0.0, talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	_check(talk.mood(PLAYER) == null and talk.tag(PLAYER) == &"", "the player has no mood")
	talk.on_event({"type": "set_matched", "seat": 1, "slots": [0, 1]})
	_check(is_equal_approx(talk.mood(1).nalada, start[1] + TableTalk.MOOD_SET_GOOD), "a good set lifts the friend's spirits")
	talk.on_event({"type": "set_failed", "seat": 2, "slots": [0, 1], "penalty": false})
	_check(is_equal_approx(talk.mood(2).nalada, start[2] + TableTalk.MOOD_SET_BAD), "a failed set drops the friend's spirits")
	talk.on_event({"type": "set_failed", "seat": 3, "slots": [0, 1, 2], "penalty": true})
	_check(is_equal_approx(talk.mood(3).nalada, start[3] + TableTalk.MOOD_SET_PENALTY), "a failed set with a penalty card drops them more")
	var before: float = talk.mood(2).nalada
	talk.on_event({"type": "power_peek", "seat": PLAYER, "target": 2, "slot": 0})
	_check(is_equal_approx(talk.mood(2).nalada, before + TableTalk.MOOD_PEEKED_AT), "a friend whose card is peeked at minds it")
	before = talk.mood(2).nalada
	talk.on_event({"type": "power_peek", "seat": 2, "target": 2, "slot": 1})
	_check(is_equal_approx(talk.mood(2).nalada, before), "peeking at the own card changes nothing")
	var swapper: float = talk.mood(1).nalada
	before = talk.mood(3).nalada
	talk.on_event({"type": "power_swap", "seat": 1, "slot": 0, "target": 3, "target_slot": 2})
	_check(is_equal_approx(talk.mood(3).nalada, before + TableTalk.MOOD_SWAPPED_WITH), "a friend robbed by a swap minds it")
	_check(is_equal_approx(talk.mood(1).nalada, swapper + TableTalk.MOOD_SWAPPER), "the friend who swaps enjoys it")
	before = talk.mood(1).nalada
	talk.on_event({"type": "call", "seat": 1})
	_check(is_equal_approx(talk.mood(1).nalada, before + TableTalk.MOOD_OWN_CALL), "ringing the bell lifts the friend's spirits")
	var all_before: Array[float] = [talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	talk.on_event({"type": "set_matched", "seat": PLAYER, "slots": [0, 1]})
	talk.on_event({"type": "draw", "seat": 2})
	talk.on_event({"type": "nonsense"})
	talk.on_event({})
	var all_after: Array[float] = [talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	_check(all_after == all_before, "the player's set and other events leave the friends' spirits")


func _test_round_and_game() -> void:
	var talk: TableTalk = _talk()
	var before: Array[float] = [0.0, talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	# Friend 2 called and was not lowest; friend 1 is lowest; friend 3 is highest.
	talk.on_event({"type": "round_result", "sums": PackedInt32Array([9, 4, 8, 20]), "scores": PackedInt32Array([9, 4, 18, 20]),
			"caller": 2, "penalised": 2, "storm": -1})
	_check(is_equal_approx(talk.mood(1).nalada, before[1] + TableTalk.MOOD_ROUND_BEST), "the lowest sum lifts spirits")
	_check(is_equal_approx(talk.mood(2).nalada, before[2] + TableTalk.MOOD_ROUND_PENALTY), "a caller's penalty drops spirits")
	_check(is_equal_approx(talk.mood(3).nalada, before[3] + TableTalk.MOOD_ROUND_WORST), "the highest sum drops spirits a little")
	_check(talk.current().get("situation", "") == "round_penalty" and int(talk.current().get("seat", -1)) == 2,
			"after a round the penalised caller speaks (got %s)" % talk.current())
	# A storm by friend 3: it rejoices, the others are shocked.
	talk = _talk()
	before = [0.0, talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	talk.on_event({"type": "round_result", "sums": PackedInt32Array([9, 4, 8, 50]), "scores": PackedInt32Array([50, 50, 50, 0]),
			"caller": 1, "penalised": -1, "storm": 3})
	_check(is_equal_approx(talk.mood(3).nalada, before[3] + TableTalk.MOOD_STORM_OWN), "an own storm lifts spirits")
	_check(is_equal_approx(talk.mood(1).nalada, before[1] + TableTalk.MOOD_STORM_OTHER), "somebody else's storm drops spirits")
	_check(talk.current().get("situation", "") == "storm_own", "the storm's owner speaks (got %s)" % talk.current())
	# The player's storm: a friend comments.
	talk = _talk()
	talk.on_event({"type": "round_result", "sums": PackedInt32Array([50, 4, 8, 9]), "scores": PackedInt32Array([0, 50, 50, 50]),
			"caller": 1, "penalised": -1, "storm": PLAYER})
	_check(talk.current().get("situation", "") == "storm_other" and talk.is_friend(int(talk.current().get("seat", -1))),
			"a friend comments on the player's storm (got %s)" % talk.current())
	# Exactly 100 drops to 50.
	talk = _talk()
	before = [0.0, talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	talk.on_event({"type": "score_written", "seat": 0, "scores": PackedInt32Array([5, 5, 5, 5]), "totals": PackedInt32Array([40, 50, 60, 70]),
			"dropped": PackedInt32Array([1])})
	_check(is_equal_approx(talk.mood(1).nalada, before[1] + TableTalk.MOOD_DROPPED), "dropping from 100 to 50 lifts spirits")
	_check(talk.current().get("situation", "") == "dropped" and int(talk.current().get("seat", -1)) == 1, "the lucky friend speaks")
	# The end of the game.
	talk = _talk()
	before = [0.0, talk.mood(1).nalada, talk.mood(2).nalada, talk.mood(3).nalada]
	var calm_winner: int = _seat_of(talk, "klidny")
	var loser: int = _seat_of(talk, "hecir")
	talk.on_event({"type": "game_over", "winners": PackedInt32Array([calm_winner])})
	_check(is_equal_approx(talk.mood(calm_winner).nalada, before[calm_winner] + TableTalk.MOOD_GAME_WON), "winning the game lifts spirits")
	_check(is_equal_approx(talk.mood(loser).nalada, before[loser] + TableTalk.MOOD_GAME_LOST), "losing the game drops spirits")
	_check(talk.current().get("situation", "") == "game_won" and int(talk.current().get("seat", -1)) == calm_winner, "the winner speaks")
	var lost: int = 0
	for attempt: int in range(40):
		talk = _talk(100 + attempt)
		talk.on_event({"type": "game_over", "winners": PackedInt32Array([PLAYER])})
		if talk.current().get("situation", "") == "game_lost":
			lost += 1
	_check(lost >= 18 and lost <= 38, "when the player wins, a friend speaks about 70 %% of the time (got %d of 40)" % lost)


# --------------------------------------------------------------------------------------------
# Talking
# --------------------------------------------------------------------------------------------

func _test_one_line_at_a_time() -> void:
	var talk: TableTalk = _talk(7, 1000.0)
	var said: Array[Dictionary] = []
	talk.spoke.connect(func(seat: int, text: String, face: int) -> void: said.append({"seat": seat, "text": text, "face": face}))
	talk.on_event({"type": "set_matched", "seat": 1, "slots": [0, 1]})
	_check(said.size() == 1 and int(said[0]["seat"]) == 1, "a forced line is said at once by the friend")
	_check(int(said[0]["face"]) == -1, "an event line brings no face of its own (the table shows faces)")
	var first: Dictionary = talk.current().duplicate()
	var length: float = float(first["left"])
	_check(length >= TableTalk.LINE_LEAST_SEC and length <= TableTalk.LINE_MOST_SEC, "a line lasts %.1f to %.1f s (got %.2f)" % [TableTalk.LINE_LEAST_SEC, TableTalk.LINE_MOST_SEC, length])
	talk.on_event({"type": "set_matched", "seat": 2, "slots": [0, 1]})
	_check(said.size() == 1 and talk.current()["text"] == first["text"], "a low line during another line is dropped")
	# A round result waits for the current line.
	talk.on_event({"type": "round_result", "sums": PackedInt32Array([9, 4, 8, 20]), "scores": PackedInt32Array([9, 4, 8, 20]),
			"caller": 1, "penalised": -1, "storm": -1})
	_check(said.size() == 1, "a round line does not cut in")
	_run(talk, length + 0.05, 0.05)
	_check(said.size() == 2 and said[1]["text"] != first["text"] and talk.current().get("situation", "") == "round_best",
			"the round line follows when the current one ends (got %s)" % talk.current())
	# Right after a line: silence for GAP_SEC before a low line.
	_run(talk, float(talk.current()["left"]) + 0.05, 0.05)
	_check(talk.current().is_empty(), "the talk is silent after the line")
	talk.on_event({"type": "set_failed", "seat": 3, "slots": [0, 1], "penalty": false})
	_check(said.size() == 2, "a low line in the gap after a line is dropped")
	_run(talk, TableTalk.GAP_SEC + 0.1)
	talk.on_event({"type": "set_failed", "seat": 3, "slots": [0, 1], "penalty": false})
	_check(said.size() == 3 and int(said[2]["seat"]) == 3, "after the gap a low line is said")
	# A friend who just spoke rests.
	_settle(talk)
	talk.on_event({"type": "set_failed", "seat": 3, "slots": [0, 1], "penalty": false})
	var count: int = said.size()
	_run(talk, 12.0)
	talk.on_event({"type": "set_failed", "seat": 3, "slots": [0, 1], "penalty": false})
	_check(said.size() == count, "a friend does not speak again within %.0f s" % TableTalk.SPEAKER_REST_SEC)
	talk.on_event({"type": "set_failed", "seat": 2, "slots": [0, 1], "penalty": false})
	_check(said.size() == count + 1 and int(said[said.size() - 1]["seat"]) == 2, "at that moment another friend may speak (it is the rest, not the gap)")
	# A waiting line goes stale.
	_settle(talk)
	talk.on_event({"type": "set_matched", "seat": 1, "slots": [0, 1]})
	count = said.size()
	talk.on_event({"type": "score_written", "seat": 0, "scores": PackedInt32Array([5, 5, 5, 5]), "totals": PackedInt32Array([40, 50, 60, 70]),
			"dropped": PackedInt32Array([2])})
	talk.current()["left"] = TableTalk.PENDING_SEC + 1.0     # held artificially long (an answer to a reaction can do that)
	_run(talk, TableTalk.PENDING_SEC + 1.5)
	_check(said.size() == count, "a line that waited longer than %.0f s is dropped" % TableTalk.PENDING_SEC)
	# A long, busy run: a low line only after GAP_SEC of silence, one line at a time.
	var busy: TableTalk = _talk(11, 1000.0)
	var clock: Dictionary = {"now": 0.0, "end": -1000.0, "short_gaps": 0, "cut": 0}
	busy.spoke.connect(func(_seat: int, _text: String, _face: int) -> void:
		var now: float = clock["now"]
		if now < float(clock["end"]) - 0.001:
			clock["cut"] = int(clock["cut"]) + 1
		elif now - float(clock["end"]) < TableTalk.GAP_SEC - 0.15 and int(busy.current()["priority"]) < TableTalk.QUEUE_PRIORITY:
			clock["short_gaps"] = int(clock["short_gaps"]) + 1
		clock["end"] = now + float(busy.current()["left"]))
	var kinds: Array[String] = ["set_matched", "set_failed", "call", "power_peek"]
	for step: int in range(3000):
		busy.on_event({"type": kinds[step % kinds.size()], "seat": 1 + step % 3, "target": 1 + (step + 1) % 3, "slots": [0, 1]})
		busy.tick(0.1)
		clock["now"] = float(clock["now"]) + 0.1
	_check(int(clock["cut"]) == 0, "no line starts while another is said (got %d)" % int(clock["cut"]))
	_check(int(clock["short_gaps"]) == 0, "a low line comes only after %.0f s of silence (got %d too soon)" % [TableTalk.GAP_SEC, int(clock["short_gaps"])])
	_check(busy.lines_said >= 15 and busy.lines_said <= 60, "a busy 5 minutes has between 15 and 60 lines (got %d)" % busy.lines_said)
	_release(busy)
	_release(talk)


func _test_no_repeats() -> void:
	var talk: TableTalk = _talk(3, 1000.0)
	var last_by_situation: Dictionary[String, String] = {}
	var repeats: int = 0
	var recent_repeats: int = 0
	var window: Array[String] = []
	for round_index: int in range(300):
		_settle(talk)
		talk.on_event({"type": "set_matched", "seat": 1 + round_index % 3, "slots": [0, 1]})
		if talk.current().is_empty():
			continue
		var situation: String = talk.current()["situation"]
		var text: String = talk.current()["text"]
		if last_by_situation.get(situation, "") == text:
			repeats += 1
		if window.has(text):
			recent_repeats += 1
		last_by_situation[situation] = text
		window.append(text)
		if window.size() > 3:
			window.remove_at(0)
	_check(repeats == 0, "no line twice in a row (got %d repeats)" % repeats)
	_check(recent_repeats == 0, "no line again among the last three (got %d)" % recent_repeats)


func _test_speakers_vary() -> void:
	var talk: TableTalk = _talk(9, 1000.0)
	var counts: Dictionary[int, int] = {1: 0, 2: 0, 3: 0}
	var same_in_row: int = 0
	var last: int = -1
	for index: int in range(240):
		_settle(talk)
		talk.on_event({"type": "set_failed", "seat": PLAYER, "slots": [0, 1], "penalty": false})
		if talk.current().is_empty():
			continue
		var seat: int = talk.current()["seat"]
		_check(seat != PLAYER, "the player is never made to speak")
		counts[seat] = counts.get(seat, 0) + 1
		if seat == last:
			same_in_row += 1
		last = seat
	var total: int = counts[1] + counts[2] + counts[3]
	for seat: int in [1, 2, 3]:
		_check(counts[seat] >= total * 0.15, "friend %d comments on the player at least 15 %% of the time (got %d of %d)" % [seat, counts[seat], total])
	_check(same_in_row == 0, "the same friend never comments twice in a row (got %d)" % same_in_row)
	var cheerful: int = _seat_of(talk, "vesely")
	var calm: int = _seat_of(talk, "klidny")
	_check(counts[cheerful] > counts[calm], "the cheerful friend talks more than the calm one (got %d and %d)" % [counts[cheerful], counts[calm]])


func _test_talkativeness() -> void:
	# The same moment, many times: how often the calm and the cheerful friend say something about it.
	var talk: TableTalk = _talk(23)
	var calm: int = _seat_of(talk, "klidny")
	var cheerful: int = _seat_of(talk, "vesely")
	var tries: int = 150
	var spoke_count: Dictionary[int, int] = {calm: 0, cheerful: 0}
	for attempt: int in range(tries):
		for seat: int in [calm, cheerful]:
			_settle(talk)
			var before: int = talk.lines_said
			talk.on_event({"type": "set_failed", "seat": seat, "slots": [0, 1], "penalty": false})
			if talk.lines_said > before:
				spoke_count[seat] += 1
	var base: float = float(TableTalk.SITUATIONS["own_set_bad"]["chance"])
	var calm_rate: float = float(spoke_count[calm]) / tries
	var cheerful_rate: float = float(spoke_count[cheerful]) / tries
	var calm_expected: float = base * float(TableTalk.CHARACTERS["klidny"]["talk"])
	var cheerful_expected: float = minf(base * float(TableTalk.CHARACTERS["vesely"]["talk"]), 1.0)
	_check(absf(calm_rate - calm_expected) <= 0.12, "the calm friend speaks about %.0f %% of the time (got %.0f %%)" % [calm_expected * 100.0, calm_rate * 100.0])
	_check(absf(cheerful_rate - cheerful_expected) <= 0.12, "the cheerful friend speaks about %.0f %% of the time (got %.0f %%)" % [cheerful_expected * 100.0, cheerful_rate * 100.0])


func _test_seed() -> void:
	var texts: Array = []
	for attempt: int in range(3):
		var talk: TableTalk = _talk(42 if attempt < 2 else 43)
		for step: int in range(2000):
			if step % 37 == 0:
				talk.on_event({"type": ["set_matched", "set_failed", "call"][step % 3], "seat": step % 4, "slots": [0, 1]})
			talk.tick(0.25)
		var said: Array[String] = []
		for line: Dictionary in talk.history:
			said.append("%d %s" % [int(line["seat"]), line["text"]])
		texts.append(said)
	_check((texts[0] as Array).size() >= 5, "a long run says some lines (got %d)" % (texts[0] as Array).size())
	_check(texts[0] == texts[1], "the same seed says the same lines")
	_check(texts[0] != texts[2], "another seed says other lines")


func _test_cold_and_warm() -> void:
	var talk: TableTalk = _talk(13)
	var situations: Array[String] = []
	var cold_idle: Array[int] = [0]
	var comfort: Array[String] = []
	talk.comfort_changed.connect(func(seat: int, cold: bool) -> void: comfort.append("%s %d" % ["cold" if cold else "warm", seat]))
	talk.spoke.connect(func(seat: int, _text: String, _face: int) -> void:
		situations.append(String(talk.current()["situation"]))
		if talk.current()["situation"] == "idle" and talk.tag(seat) == FriendMood.TAG_ZMRZLY:
			cold_idle[0] += 1)
	talk.set_warmth(0.0)
	_run(talk, 300.0, 0.5)
	for seat: int in [1, 2, 3]:
		_check(talk.tag(seat) == FriendMood.TAG_ZMRZLY, "friend %d is cold after 5 minutes by a cold stove (got %s)" % [seat, talk.tag(seat)])
	_check(comfort == ["cold 1", "cold 2", "cold 3"], "the talk reports each friend getting cold (got %s)" % [comfort])
	_check(not situations.has("got_cold"), "the talk itself says nothing about the cold: that is a room event")
	comfort.clear()
	talk.set_warmth(1.0)
	_run(talk, 240.0, 0.5)
	for seat: int in [1, 2, 3]:
		_check(talk.tag(seat) != FriendMood.TAG_ZMRZLY, "friend %d is warm again after 4 minutes by a fire (got %s)" % [seat, talk.tag(seat)])
		_check(talk.mood(seat).pohoda > 0.0, "friend %d's comfort is above 0 by a fire (got %.2f)" % [seat, talk.mood(seat).pohoda])
	_check(comfort == ["warm 1", "warm 2", "warm 3"], "the talk reports each friend getting warm again (got %s)" % [comfort])
	_release(talk)
	for connection: Dictionary in talk.comfort_changed.get_connections():
		talk.comfort_changed.disconnect(connection["callable"])
	_check(cold_idle[0] >= 1, "a cold friend talks about it in the quiet (got %d idle lines while cold)" % cold_idle[0])


func _test_idle() -> void:
	var talk: TableTalk = _talk(17)
	talk.set_warmth(0.6)
	_run(talk, TableTalk.IDLE_MOST_SEC * 2.0, 0.5)
	_check(talk.lines_said >= 1, "in %.0f s of quiet somebody says something (got %d lines)" % [TableTalk.IDLE_MOST_SEC * 2.0, talk.lines_said])
	var calm: TableTalk = _talk(17)
	calm.set_warmth(0.6)
	_run(calm, 600.0, 0.5)
	_check(calm.lines_said >= 6 and calm.lines_said <= 16, "10 quiet minutes have 6 to 16 lines (got %d)" % calm.lines_said)


func _test_reactions() -> void:
	var talk: TableTalk = _talk(19)
	var said: Array[Dictionary] = []
	talk.spoke.connect(func(seat: int, text: String, face: int) -> void: said.append({"seat": seat, "text": text, "face": face}))
	_check(talk.reaction_target() == -1 and not talk.can_react(), "before any turn there is nobody to react to")
	_check(not talk.react(&"laugh"), "a reaction without a target is refused")
	talk.on_event({"type": "turn", "seat": PLAYER})
	_check(talk.reaction_target() == -1, "on the player's own turn there is nobody to react to")
	talk.on_event({"type": "turn", "seat": 1})
	_check(talk.reaction_target() == 1 and talk.can_react(), "the friend on turn is the target")
	talk.on_event({"type": "turn", "seat": PLAYER})
	_check(talk.reaction_target() == 1, "right after the friend's turn it is still the target")
	_run(talk, TableTalk.REACT_AFTER_TURN_SEC + 0.2)
	_check(talk.reaction_target() == -1, "%.0f s after its turn the friend is no target" % TableTalk.REACT_AFTER_TURN_SEC)
	# Tease the calm friend: spirits down, an answer at once with a suspicious face.
	var calm: int = _seat_of(talk, "klidny")
	var risky: int = _seat_of(talk, "hecir")
	talk.on_event({"type": "turn", "seat": calm})
	var before: float = talk.mood(calm).nalada
	talk.on_event({"type": "set_matched", "seat": risky, "slots": [0, 1]})   # maybe a line is showing; the answer cuts in
	_check(talk.react(&"tease"), "a reaction to the friend on turn is taken")
	_check(is_equal_approx(talk.mood(calm).nalada, before + float(TableTalk.REACTIONS[&"tease"]["nalada"]["klidny"])), "teasing the calm friend drops its spirits")
	_check(not said.is_empty() and int(said[said.size() - 1]["seat"]) == calm and talk.current().get("situation", "") == "react_tease",
			"the teased friend answers at once (got %s)" % talk.current())
	_check(int(said[said.size() - 1]["face"]) == CharacterRig.ExpressionState.SUSPICIOUS, "a friend who minds a reaction looks suspicious")
	_check(not talk.can_react() and not talk.react(&"praise"), "a second reaction within the cooldown is refused")
	_check(talk.reactions_made == 1, "one reaction counted")
	_run(talk, TableTalk.REACT_COOLDOWN_SEC + 0.1)
	# Tease the risk-taker: it enjoys it.
	talk.on_event({"type": "turn", "seat": risky})
	before = talk.mood(risky).nalada
	_check(talk.react(&"tease"), "after the cooldown a reaction is taken again")
	_check(is_equal_approx(talk.mood(risky).nalada, before + float(TableTalk.REACTIONS[&"tease"]["nalada"]["hecir"])), "teasing the risk-taker lifts its spirits")
	_check(int(said[said.size() - 1]["face"]) == CharacterRig.ExpressionState.SMILE and int(said[said.size() - 1]["seat"]) == risky, "a friend who enjoys a reaction smiles")
	_run(talk, TableTalk.REACT_COOLDOWN_SEC + 0.1)
	_check(not talk.react(&"wink"), "an unknown reaction is refused")
	_check(not talk.react(&"laugh", PLAYER), "the player cannot react to the own seat")
	for kind: StringName in TableTalk.REACTION_ORDER:
		_check(TableTalk.REACTIONS.has(kind) and TableTalk.SITUATIONS.has("react_%s" % kind), "the reaction %s has its answers" % kind)
		for character_id: String in TableTalk.CHARACTER_ORDER:
			_check((TableTalk.REACTIONS[kind]["nalada"] as Dictionary).has(character_id), "the reaction %s works on %s" % [kind, character_id])
	_check(TableTalk.REACTION_ORDER.size() == 4, "four quick reactions")
	_release(talk)
	# Praise pleases everybody.
	for character_id: String in TableTalk.CHARACTER_ORDER:
		_check(float(TableTalk.REACTIONS[&"praise"]["nalada"][character_id]) > 0.0, "praise pleases %s" % character_id)


func _test_faces() -> void:
	_check(TableTalk.face_for_tag(FriendMood.TAG_NADSENY) == CharacterRig.ExpressionState.SMILE, "an elated friend smiles between events")
	_check(TableTalk.face_for_tag(FriendMood.TAG_OTRAVENY) == CharacterRig.ExpressionState.SUSPICIOUS, "an annoyed friend frowns between events")
	_check(TableTalk.face_for_tag(FriendMood.TAG_SOUSTREDENY) == CharacterRig.ExpressionState.NEUTRAL, "a focused friend looks neutral")
	_check(TableTalk.face_for_tag(FriendMood.TAG_ZMRZLY) == CharacterRig.ExpressionState.NEUTRAL, "a cold friend looks neutral")
	var talk: TableTalk = _talk()
	talk.mood(3).nudge(3.0)
	_check(talk.resting_face(3) == CharacterRig.ExpressionState.SMILE, "the resting face follows the mood")
	_check(talk.resting_face(PLAYER) == CharacterRig.ExpressionState.NEUTRAL, "the player's seat has no mood face")


# --------------------------------------------------------------------------------------------
# Words from outside the card game, and the room's reactions (`RoomReactions`)
# --------------------------------------------------------------------------------------------

func _test_say_from_outside() -> void:
	var talk: TableTalk = _talk(21, 0.0)        # chance 0: the talk says nothing by itself
	var said: Array[Dictionary] = []
	talk.spoke.connect(func(seat: int, text: String, face: int) -> void: said.append({"seat": seat, "text": text, "face": face}))
	_check(talk.say(1, "Je tu horko.", CharacterRig.ExpressionState.SUSPICIOUS, "too_hot", 2), "a line from outside is taken in silence")
	_check(said.size() == 1 and said[0]["text"] == "Je tu horko." and int(said[0]["face"]) == CharacterRig.ExpressionState.SUSPICIOUS,
			"it is said at once with its face (got %s)" % [said])
	_check(String(talk.current().get("situation", "")) == "too_hot" and String(talk.history[talk.history.size() - 1]["situation"]) == "too_hot",
			"the history names the event")
	_check(not talk.say(2, "Slabé.", -1, "idle_remark", 1), "a line of low priority is dropped while another is said")
	_check(talk.say(2, "Počkám si.", -1, "waits", 2) and said.size() == 1, "a line of priority 2 waits for the current one")
	_check(talk.say(3, "Teď já!", -1, "cuts", TableTalk.INTERRUPT_PRIORITY) and said.size() == 2 and int(said[1]["seat"]) == 3,
			"a line of the highest priority cuts in")
	_run(talk, TableTalk.line_seconds("Teď já!") + 0.2)
	_check(said.size() == 3 and said[2]["text"] == "Počkám si.", "the waiting line follows (got %s)" % [said])
	_check(not talk.say(PLAYER, "Já?", -1, "x", 4) and not talk.say(1, "", -1, "x", 4), "the player's seat and empty words say nothing")
	var before: float = talk.mood(1).nalada
	talk.nudge(1, -0.5, 0.25)
	_check(is_equal_approx(talk.mood(1).nalada, before - 0.5), "a mood can be moved from outside")
	_check(is_equal_approx(TableTalk.line_seconds(""), TableTalk.LINE_LEAST_SEC) and is_equal_approx(TableTalk.line_seconds("x".repeat(200)), TableTalk.LINE_MOST_SEC),
			"a line stays up between the least and the most time")
	_release(talk)


## The three friends as the game names them to the reactions.
func _present() -> Array[Dictionary]:
	return [{"id": 11, "character": "klidny"}, {"id": 12, "character": "hecir"}, {"id": 13, "character": "vesely"}]


func _test_room_reactions_file() -> void:
	var data: Dictionary = RoomReactions.read_file()
	_check(not data.is_empty(), "reactions.json is read and is an object")
	var reactions: RoomReactions = RoomReactions.new()
	var problems: PackedStringArray = reactions.setup(data, 3)
	_check(problems.is_empty(), "the real reactions have problems: %s" % "; ".join(problems))
	for event: String in ["box_lost", "too_cold", "warm_again", "vase_broke"]:
		_check(reactions.known(event), "the event %s is in the file" % event)
	var gendered: RegEx = RegEx.create_from_string(GENDERED)
	var talk_lines: Dictionary = TableTalk.read_file().get("lines", {})
	var talk_texts: Array[String] = []
	for situation: String in talk_lines:
		for key: String in talk_lines[situation]:
			for text: String in talk_lines[situation][key]:
				talk_texts.append(text)
	for event: String in reactions.events():
		var lines: Dictionary = data["events"][event]["lines"]
		for key: String in lines:
			for text: String in lines[key]:
				_check(gendered.search(text) == null, "'%s' (%s) gives away a gender" % [text, event])
				_check(text == text.strip_edges(), "'%s' has spaces at an end" % text)
		# Every event answers for every friend, alone in the room or not.
		for friend: Dictionary in _present():
			var fresh: RoomReactions = RoomReactions.new()
			fresh.setup(data, 5)
			var got: Dictionary = fresh.fire(event, [friend], int(friend["id"]))
			_check(not got.is_empty() and not String(got["text"]).is_empty(), "%s has a line for %s" % [event, friend["character"]])


func _test_room_reactions_rules() -> void:
	var data: Dictionary = {"events": {
		"first_one": {"who": "first", "face": "smile", "lines": {"any": ["A."]}},
		"to_target": {"who": "target", "face": "shock", "priority": 4, "nalada": -0.5, "lines": {"any": ["B."], "hecir": ["Jen moje."]}},
		"anybody": {"who": "any", "cooldown": 30, "pohoda": 0.2, "mood_all": true, "lines": {"any": ["C.", "D.", "E."]}},
	}}
	var reactions: RoomReactions = RoomReactions.new()
	_check(reactions.setup(data, 9).is_empty(), "plain test events have no problems")
	var got: Dictionary = reactions.fire("first_one", _present())
	_check(int(got.get("friend", -1)) == 11 and int(got["face"]) == CharacterRig.ExpressionState.SMILE and int(got["priority"]) == RoomReactions.DEFAULT_PRIORITY,
			"'first' is the first friend present, with the face and the default priority (got %s)" % got)
	got = reactions.fire("to_target", _present(), 13)
	_check(int(got.get("friend", -1)) == 13 and String(got["text"]) == "B." and int(got["face"]) == CharacterRig.ExpressionState.SHOCK
			and is_equal_approx(float(got["nalada"]), -0.5) and int(got["priority"]) == 4, "'target' is the friend named (got %s)" % got)
	_check(reactions.fire("to_target", _present()).is_empty() and reactions.fire("to_target", _present(), 99).is_empty(),
			"'target' with nobody named, or somebody who is not there, says nothing")
	var own: int = 0
	for attempt: int in range(40):
		own += int(String(reactions.fire("to_target", _present(), 12).get("text", "")) == "Jen moje.")
	_check(own > 5 and own < 35, "a character's own line is said beside the shared one (%d of 40)" % own)
	got = reactions.fire("anybody", _present())
	_check(not got.is_empty() and bool(got["mood_all"]) and int(got["face"]) == -1, "'any' picks somebody, no face named means none (got %s)" % got)
	_check(reactions.fire("anybody", _present()).is_empty() and reactions.cooldown_left("anybody") > 29.0, "the same event is not answered again within its cooldown")
	reactions.tick(29.0)
	_check(reactions.fire("anybody", _present()).is_empty(), "... not a second before it ends")
	reactions.tick(1.5)
	_check(not reactions.fire("anybody", _present()).is_empty(), "... and again after it")
	_check(reactions.fire("nothing_like_it", _present()).is_empty() and reactions.fire("first_one", []).is_empty(),
			"an unknown event, or nobody in the room, says nothing")
	_check(reactions.history.size() >= 4 and String(reactions.history[0]["event"]) == "first_one", "the history keeps what was said")
	# Who speaks: everybody over many events, the talkative one most; the same seed gives the same choices.
	var counts: Dictionary[int, int] = {11: 0, 12: 0, 13: 0}
	var runs: Array = []
	for attempt: int in range(2):
		var picker: RoomReactions = RoomReactions.new()
		picker.setup({"events": {"e": {"who": "any", "lines": {"any": ["x", "y", "z"]}}}}, 77)
		var picked: Array[int] = []
		for step: int in range(300):
			var friend: int = int(picker.fire("e", _present())["friend"])
			picked.append(friend)
			if attempt == 0:
				counts[friend] += 1
		runs.append(picked)
	_check(counts[11] > 0 and counts[12] > 0 and counts[13] > 0 and counts[13] > counts[11], "everybody notices, the talkative friend most (got %s)" % counts)
	_check(runs[0] == runs[1], "the same seed picks the same friends")
	# Lines do not repeat while others are left.
	var no_repeat: RoomReactions = RoomReactions.new()
	no_repeat.setup({"events": {"e": {"who": "first", "lines": {"any": ["x", "y", "z"]}}}}, 5)
	var texts: Array[String] = []
	for step: int in range(3):
		texts.append(String(no_repeat.fire("e", _present())["text"]))
	texts.sort()
	_check(texts == ["x", "y", "z"], "three answers to one event are three different lines (got %s)" % [texts])


func _test_room_reactions_bad_content() -> void:
	var reactions: RoomReactions = RoomReactions.new()
	_check(" ".join(reactions.setup({}, 1)).contains("events is not an object"), "a file without events is reported")
	var problems: PackedStringArray = reactions.setup({"events": {
		"a": "text", "b": {"who": "nobody", "lines": {"any": ["x"]}}, "c": {"face": "grin", "lines": {"any": ["x"]}},
		"d": {"who": "any"}, "e": {"lines": {"stranger": ["x"], "any": ["x"]}}, "f": {"lines": {"any": ["", 7, "x".repeat(TableTalk.MAX_LINE_CHARS + 1)]}},
		"g": {"lines": {"klidny": ["jen klidný"]}}, "ok": {"lines": {"any": ["x"]}},
	}}, 1)
	var joined: String = " | ".join(problems)
	for expected: String in ["event 'a' is not an object", "event 'b': unknown who 'nobody'", "event 'c': unknown face 'grin'", "event 'd' has no lines",
			"event 'e' has an unknown key 'stranger'", "event 'f', key 'any' has an empty or non-text line",
			"is longer than %d characters" % TableTalk.MAX_LINE_CHARS, "event 'g' has no line for the character hecir"]:
		_check(joined.contains(expected), "bad reactions are reported: '%s' (got %s)" % [expected, joined])
	_check(reactions.known("ok") and not reactions.known("b") and not joined.contains("event 'ok'"), "a good event beside bad ones still works")
