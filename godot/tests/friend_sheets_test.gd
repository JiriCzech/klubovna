extends SceneTree
## Logic test of the friends' sheets (plan_playtest_eda.md, D1): the file of the game reads without a problem and
## keeps the three friends as they were (seat, look seed, the temperament and play of their chair), a broken file is
## reported and falls back to the built-in sheets, likes decide who speaks about the room and how tea tastes, own
## lines take the place of the shared ones in the table's talk and in the room's reactions.
##
##   godot --headless --path godot --script res://tests/friend_sheets_test.gd      -> FRIEND_SHEETS_OK n checks

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	_test_file()
	_test_broken()
	_test_likes()
	_test_tea()
	_test_intro()
	_test_own_lines_in_talk()
	_test_own_lines_in_reactions()
	if _failures.is_empty():
		print("FRIEND_SHEETS_OK %d checks" % _checks)
		quit(0)
	else:
		for failure: String in _failures:
			print("FRIEND_SHEETS_FAIL %s" % failure)
		quit(1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _sheet(id: String, seat: String, more: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"id": id, "name": "", "seat": seat, "look_seed": 5, "temperament": "klidny", "play": "careful"}
	out.merge(more, true)
	return out


func _test_file() -> void:
	var sheets: FriendSheets = FriendSheets.new()
	var problems: PackedStringArray = sheets.setup(FriendSheets.read_file())
	_check(problems.is_empty(), "the game's file has problems: %s" % ", ".join(problems))
	_check(sheets.count() == FriendSheets.BUILT_IN.size(), "the game's file has %d friends" % sheets.count())
	for index: int in range(mini(sheets.count(), FriendSheets.BUILT_IN.size())):
		var was: Dictionary = FriendSheets.BUILT_IN[index]
		var now: Dictionary = sheets.sheet(index)
		for key: String in ["id", "seat", "look_seed", "temperament", "play"]:
			_check(now[key] == was[key], "friend %d: %s is %s, was %s" % [index, key, now[key], was[key]])
		_check(not String(now["name"]).is_empty(), "friend %d has a name in the file" % index)
		_check(CardTable.NPC_PROFILES.size() > sheets.play_profile(index), "friend %d plays by an existing profile" % index)
	# Talk and play still match: the careful one is calm, the risk-taker eggs on, the forgetful one is cheerful.
	for index: int in range(sheets.count()):
		_check(TableTalk.character_for(sheets.play_profile(index)) == sheets.temperament(index),
				"friend %d talks as '%s' and plays by profile %d" % [index, sheets.temperament(index), sheets.play_profile(index)])
	_check(FriendSheets.PLAY.size() == CardTable.NPC_PROFILES.size(), "every card profile has a name")
	_check(sheets.sheet(7).is_empty() and sheets.liking(7, "heat") == "any", "a friend past the last one is nobody")


func _test_broken() -> void:
	var sheets: FriendSheets = FriendSheets.new()
	var problems: PackedStringArray = sheets.setup(FriendSheets.read_file("res://data/social/no_such_file.json"))
	_check(not problems.is_empty() and sheets.count() == FriendSheets.BUILT_IN.size(), "a missing file is reported and the built-in friends come")
	_check(sheets.temperament(0) == "hecir" and sheets.play_profile(0) == 1, "the built-in west friend is the risk-taker")
	problems = sheets.setup({"intro": {"any": ["Já jsem {name}."], "kdosi": ["x"]}, "friends": [
		_sheet("a", "west"),
		_sheet("a", "north"),                                      # the id again
		_sheet("b", "west"),                                       # the seat again
		_sheet("c", "east", {"temperament": "zly"}),
		_sheet("d", "south", {"play": "cheater"}),
		_sheet("e", "north", {"likes": {"heat": "boiling"}}),      # kept, the liking is not
		{"id": "f", "seat": "east"},
		"somebody",
	]})
	_check(problems.size() == 8, "the broken file has %d problems: %s" % [problems.size(), " | ".join(problems)])
	_check(sheets.count() == 2 and sheets.sheet(1)["id"] == "e" and sheets.liking(1, "heat") == "any", "the good sheets of a broken file stay (%d)" % sheets.count())
	problems = sheets.setup({"intro": {}, "friends": [_sheet("a", "west", {"lines": {"deal": ["x".repeat(71), ""]}})]})
	_check(problems.size() == 2 and sheets.own_lines(0, "deal").is_empty(), "a line too long and an empty one are reported and left out")


func _test_likes() -> void:
	var sheets: FriendSheets = FriendSheets.new()
	var problems: PackedStringArray = sheets.setup({"intro": {}, "friends": [
		_sheet("a", "west", {"likes": {"heat": "cool", "music": "loud"}}),
		_sheet("b", "north", {"likes": {"heat": "warm", "music": "quiet"}}),
		_sheet("c", "east"),
	]})
	_check(problems.is_empty(), "the likes read: %s" % ", ".join(problems))
	var everybody: PackedInt32Array = PackedInt32Array([0, 1, 2])
	_check(sheets.speakers(everybody, "too_hot") == PackedInt32Array([0]), "who likes it cool speaks about the heat first")
	_check(sheets.speakers(PackedInt32Array([1, 2]), "too_hot") == PackedInt32Array([2]), "who likes it warm never complains about the heat")
	_check(sheets.speakers(everybody, "too_cold") == PackedInt32Array([1]) and sheets.speakers(everybody, "door_draught") == PackedInt32Array([1]),
			"who likes it warm speaks about the cold and the draught first")
	_check(sheets.speakers(everybody, "music_loud") == PackedInt32Array([1]), "who likes it quiet speaks about loud music first")
	_check(sheets.speakers(PackedInt32Array([0, 2]), "music_loud") == PackedInt32Array([2]), "who likes it loud never complains about the music")
	_check(sheets.speakers(PackedInt32Array([0]), "music_loud").is_empty(), "alone with loud music, who likes it says nothing")
	_check(sheets.speakers(everybody, "mug_broke") == everybody, "an event nobody has a liking for is everybody's")
	_check(sheets.takes(0, "too_hot") == 1 and sheets.takes(1, "too_hot") == -1 and sheets.takes(2, "too_hot") == 0, "minds, enjoys, as everybody")


func _test_tea() -> void:
	# Without a taste the limits are the player's own first sip (the cases of `tests/serve_side.gd`).
	for case: Array in [[0.0, 1.0, "tea_water"], [1.0, 0.0, "tea_cold"], [0.5, 1.0, "tea_weak"], [1.0, 0.8, "tea_good"], [1.8, 0.8, "tea_bitter"]]:
		_check(FriendSheets.tea_verdict(case[0], case[1]) == case[2], "tea %.1f/%.1f is %s" % [case[0], case[1], case[2]])
	_check(FriendSheets.tea_verdict(0.9, 1.0, "strong") == "tea_weak" and FriendSheets.tea_verdict(1.8, 1.0, "strong") == "tea_good",
			"who likes it strong finds good tea weak and bitter tea good")
	_check(FriendSheets.tea_verdict(0.5, 1.0, "weak") == "tea_good" and FriendSheets.tea_verdict(1.2, 1.0, "weak") == "tea_bitter",
			"who likes it weak finds weak tea good and good tea bitter")
	_check(FriendSheets.tea_verdict(0.05, 1.0, "weak") == "tea_water" and FriendSheets.tea_verdict(1.0, 0.0, "strong") == "tea_cold",
			"water and cold tea are that for everybody")


func _test_intro() -> void:
	var sheets: FriendSheets = FriendSheets.new()
	sheets.setup({"intro": {"any": ["Já jsem {name}."], "hecir": ["{name}. Pamatuj si to."]}, "friends": [
		_sheet("a", "west", {"intro": ["Říkej mi {name}."]}),
		_sheet("b", "north", {"temperament": "hecir"}),
		_sheet("c", "east"),
	]})
	_check(sheets.intro_line(0, "Ola", 0.0) == "Říkej mi Ola." and sheets.intro_line(0, "Ola", 0.99) == "Říkej mi Ola.", "own intro lines come before the shared ones")
	_check(sheets.intro_line(1, "Ben", 0.0) == "Ben. Pamatuj si to." and sheets.intro_line(1, "Ben", 0.99) == "Ben. Pamatuj si to.", "a temperament's intro lines come before everybody's")
	_check(sheets.intro_line(2, "Iva", 0.5) == "Já jsem Iva.", "everybody's intro line carries the name")
	var none: FriendSheets = FriendSheets.new()
	none.setup({"intro": {}, "friends": [_sheet("a", "west")]})
	_check(none.intro_line(0, "Ola", 0.3).is_empty(), "no intro lines: nothing is said")
	var game: FriendSheets = FriendSheets.new()
	game.setup(FriendSheets.read_file())
	for index: int in range(game.count()):
		var line: String = game.intro_line(index, "Jméno", 0.5)
		_check(line.contains("Jméno") and line.length() <= FriendSheets.MAX_LINE_CHARS, "the game's intro of friend %d names them ('%s')" % [index, line])


func _test_own_lines_in_talk() -> void:
	var data: Dictionary = TableTalk.read_file()
	var own: Dictionary = {"own_call": ["Moje vlastní věta."]}
	var talk: TableTalk = TableTalk.new()
	var problems: PackedStringArray = talk.setup(data, [{"npc": false, "character": "klidny"},
			{"npc": true, "character": "vesely", "lines": own}, {"npc": true, "character": "klidny"}], 5)
	_check(problems.is_empty(), "the talk takes seats with own lines: %s" % ", ".join(problems))
	for attempt: int in range(6):
		_check(talk.line_for("own_call", 1) == "Moje vlastní věta.", "the friend with an own line says it (try %d)" % attempt)
	var shared: String = talk.line_for("own_call", 2)
	_check(not shared.is_empty() and shared != "Moje vlastní věta.", "the friend without one says a shared line ('%s')" % shared)
	_check(not talk.line_for("game_won", 1).is_empty() and talk.line_for("game_won", 1) != "Moje vlastní věta.", "a situation without an own line keeps the shared ones")


func _test_own_lines_in_reactions() -> void:
	var reactions: RoomReactions = RoomReactions.new()
	var problems: PackedStringArray = reactions.setup(RoomReactions.read_file(), 3)
	_check(problems.is_empty(), "the reactions read: %s" % ", ".join(problems))
	var got: Dictionary = reactions.fire("mug_broke", [{"id": 4, "character": "klidny", "lines": ["Můj hrnek!"]}])
	_check(String(got.get("text", "")) == "Můj hrnek!", "a friend's own line answers the event ('%s')" % String(got.get("text", "")))
	reactions.setup(RoomReactions.read_file(), 3)
	got = reactions.fire("mug_broke", [{"id": 4, "character": "klidny", "lines": []}])
	_check(not String(got.get("text", "")).is_empty() and String(got.get("text", "")) != "Můj hrnek!", "no own line: a shared one")
