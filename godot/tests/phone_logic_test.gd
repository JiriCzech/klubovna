extends SceneTree
## Unit tests of the phone's rules: the snake game, the message threads and the BrainRot TV feed.
## No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/phone_logic_test.gd
##
## Prints PHONE_LOGIC_OK <checks> or PHONE_LOGIC_FAIL with the failed checks; exit code 0 or 1.

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	_test_snake_moves()
	_test_snake_turns()
	_test_snake_eats_and_grows()
	_test_snake_crashes()
	_test_snake_food_and_seed()
	_test_snake_full_board()
	_test_messages_content()
	_test_messages_flow()
	_test_messages_bad_content()
	_test_photos()
	_test_photo_bad_content()
	_test_photo_archive()
	_test_feed()
	_test_feed_bad_entries()
	_test_screen_level()
	if _failures.is_empty():
		print("PHONE_LOGIC_OK %d checks" % _checks)
	else:
		print("PHONE_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


# --------------------------------------------------------------------------------------------
# Snake
# --------------------------------------------------------------------------------------------

func _test_snake_moves() -> void:
	var game: SnakeGame = SnakeGame.new(10, 8, 3)
	_check(game.body.size() == SnakeGame.START_LENGTH, "snake starts %d long" % SnakeGame.START_LENGTH)
	_check(game.body[0] == Vector2i(5, 4) and game.body[1] == Vector2i(4, 4), "snake starts in the middle heading right")
	_check(not game.body.has(game.food), "food is not on the snake at the start")
	game.food = Vector2i(0, 0)
	var head: Vector2i = game.body[0]
	_check(game.step() == "move", "a free step is a move")
	_check(game.body[0] == head + SnakeGame.RIGHT and game.body.size() == SnakeGame.START_LENGTH, "a move keeps the length")
	_check(game.steps == 1 and game.score == 0, "a move counts a step, no score")


func _test_snake_turns() -> void:
	var game: SnakeGame = SnakeGame.new(10, 8, 3)
	game.food = Vector2i(0, 0)
	_check(not game.turn(SnakeGame.LEFT), "turning straight back is ignored")
	_check(not game.turn(SnakeGame.RIGHT), "turning to the same direction is ignored")
	_check(game.turn(SnakeGame.UP), "turning up is taken")
	_check(not game.turn(SnakeGame.DOWN), "turning back against a waiting turn is ignored")
	_check(game.turn(SnakeGame.LEFT), "a second waiting turn is taken")
	_check(not game.turn(SnakeGame.DOWN), "a third waiting turn is ignored")
	var head: Vector2i = game.body[0]
	game.step()
	_check(game.body[0] == head + SnakeGame.UP and game.direction == SnakeGame.UP, "the first waiting turn is used first")
	game.step()
	_check(game.body[0] == head + SnakeGame.UP + SnakeGame.LEFT, "the second waiting turn follows")
	# A quick up-left right after heading right must not turn the snake into itself.
	var quick: SnakeGame = SnakeGame.new(10, 8, 3)
	quick.food = Vector2i(0, 0)
	quick.turn(SnakeGame.UP)
	quick.turn(SnakeGame.LEFT)
	_check(quick.step() == "move" and quick.step() == "move" and quick.alive, "a quick U-turn in two steps is safe")


func _test_snake_eats_and_grows() -> void:
	var game: SnakeGame = SnakeGame.new(10, 8, 3)
	game.food = game.body[0] + SnakeGame.RIGHT
	_check(game.step() == "eat", "stepping on the food eats it")
	_check(game.body.size() == SnakeGame.START_LENGTH + 1 and game.score == 1, "eating grows the snake and scores")
	_check(game.food != Vector2i(-1, -1) and not game.body.has(game.food), "new food is on a free cell")
	_check(is_equal_approx(game.speed(), SnakeGame.START_SPEED + SnakeGame.SPEED_PER_FOOD), "the snake speeds up after eating")
	game.score = 100
	_check(is_equal_approx(game.speed(), SnakeGame.TOP_SPEED), "the speed stops at the top speed")


func _test_snake_crashes() -> void:
	var wall: SnakeGame = SnakeGame.new(10, 8, 3)
	wall.food = Vector2i(0, 0)
	var result: String = ""
	for _step: int in range(20):
		result = wall.step()
		if result != "move":
			break
	_check(result == "crash" and not wall.alive, "the right wall ends the game")
	_check(wall.body[0].x == wall.width - 1, "the head stops at the last cell before the wall")
	_check(wall.step() == "crash" and not wall.turn(SnakeGame.UP), "a crashed snake neither moves nor turns")
	# Into itself: a snake of 5 turning round in a tight square.
	var coil: SnakeGame = SnakeGame.new(10, 8, 3)
	coil.body = [Vector2i(5, 4), Vector2i(4, 4), Vector2i(3, 4), Vector2i(2, 4), Vector2i(1, 4)]
	coil.food = Vector2i(9, 7)
	coil.turn(SnakeGame.UP)
	coil.step()
	coil.turn(SnakeGame.LEFT)
	coil.step()
	coil.turn(SnakeGame.DOWN)
	_check(coil.step() == "crash", "turning into its own body ends the game")
	# Into the cell the tail leaves in the same step: allowed.
	var tail: SnakeGame = SnakeGame.new(10, 8, 3)
	tail.body = [Vector2i(5, 4), Vector2i(5, 5), Vector2i(4, 5), Vector2i(4, 4)]
	tail.direction = SnakeGame.UP
	tail.food = Vector2i(9, 7)
	tail.turn(SnakeGame.LEFT)
	_check(tail.step() == "move" and tail.alive, "the head may enter the cell the tail leaves")


func _test_snake_food_and_seed() -> void:
	var first: SnakeGame = SnakeGame.new(12, 12, 77)
	var second: SnakeGame = SnakeGame.new(12, 12, 77)
	var other: SnakeGame = SnakeGame.new(12, 12, 78)
	var same: bool = true
	var differs: bool = false
	var food_on_snake: int = 0
	for round_index: int in range(30):
		same = same and first.food == second.food
		differs = differs or first.food != other.food
		for game: SnakeGame in [first, second, other]:
			var way: Vector2i = SnakeGame.RIGHT if game.food.x >= 3 else SnakeGame.LEFT
			var line: Array[Vector2i] = []
			for back: int in range(1, 4):
				line.append(game.food - way * back)
			game.body = line
			game.direction = way
			game.step()
			if game.body.has(game.food):
				food_on_snake += 1
		_check(first.score == round_index + 1, "the snake eats the food it is put in front of (%d)" % round_index)
	_check(same, "the same seed gives the same food")
	_check(differs, "another seed gives other food")
	_check(food_on_snake == 0, "food never lands on the snake")


func _test_snake_full_board() -> void:
	var game: SnakeGame = SnakeGame.new(3, 1, 5)
	game.body = [Vector2i(1, 0), Vector2i(0, 0)]
	game.direction = SnakeGame.RIGHT
	game.food = Vector2i(2, 0)
	_check(game.step() == "full" and not game.alive, "eating the last free cell fills the board and ends the game")


# --------------------------------------------------------------------------------------------
# Messages
# --------------------------------------------------------------------------------------------

func _names() -> Dictionary[String, String]:
	return {"a": "Kuba", "b": "Bára", "c": "Ondra", "me": "Týna"}


func _test_messages_content() -> void:
	var data: Dictionary = MessageThreads.read_file()
	_check(not data.is_empty(), "the message content file loads")
	var threads: MessageThreads = MessageThreads.new()
	var problems: PackedStringArray = threads.setup(data, _names())
	_check(problems.is_empty(), "the message content has no problems: %s" % "; ".join(problems))
	_check(threads.thread_ids().size() >= 3, "there are at least three threads")
	for thread_id: String in threads.thread_ids():
		_check(not threads.messages(thread_id).is_empty(), "thread %s starts with a message" % thread_id)
		_check(not threads.choices(thread_id).is_empty(), "thread %s offers replies at the start" % thread_id)
		for message: Variant in threads.messages(thread_id):
			_check(not String((message as Dictionary)["text"]).contains("{"), "no unfilled role in %s" % thread_id)
	_check(threads.title("friend_a") == "Kuba", "a title with a role shows the name")
	_check(threads.unread_total() == 3, "the content starts with 3 unread messages (got %d)" % threads.unread_total())
	# Every path through every thread ends, and no text keeps a {role}.
	for thread_id: String in threads.thread_ids():
		_check(_walk_all_paths(data, thread_id), "every reply path of %s ends with filled texts" % thread_id)


## Plays every combination of replies of a thread to its end.
func _walk_all_paths(data: Dictionary, thread_id: String) -> bool:
	var pending: Array[Array] = [[]]
	var walked: int = 0
	while not pending.is_empty() and walked < 200:
		var picks: Array = pending.pop_back()
		var threads: MessageThreads = MessageThreads.new()
		threads.setup(data, _names())
		for pick: int in picks:
			_run(threads, 30.0)
			if not threads.choose(thread_id, pick):
				return false
		_run(threads, 30.0)
		for message: Variant in threads.messages(thread_id):
			if String((message as Dictionary)["text"]).contains("{"):
				return false
		var options: int = threads.choices(thread_id).size()
		for pick: int in range(options):
			var longer: Array = picks.duplicate()
			longer.append(pick)
			pending.append(longer)
		walked += 1
	return pending.is_empty()


func _run(threads: MessageThreads, seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		threads.tick(0.1)
		left -= 0.1


func _test_messages_flow() -> void:
	var threads: MessageThreads = MessageThreads.new()
	threads.setup(MessageThreads.read_file(), _names())
	var added: Array[Dictionary] = []
	var typing: Array[String] = []
	threads.message_added.connect(func(_thread_id: String, message: Dictionary) -> void: added.append(message))
	threads.typing_changed.connect(func(_thread_id: String, who: String) -> void: typing.append(who))
	# What a screen that redraws on `message_added` sees when the player's reply is announced (a weak
	# reference: a lambda holding the threads on their own signal would keep them alive past the test).
	var offered_at_reply: Array[int] = []
	var weak_threads: WeakRef = weakref(threads)
	threads.message_added.connect(func(thread_id: String, message: Dictionary) -> void:
		var live: MessageThreads = weak_threads.get_ref() as MessageThreads
		if live != null and bool(message["mine"]):
			offered_at_reply.append(live.choices(thread_id).size()))
	var before: int = threads.messages("parta").size()
	_check(not threads.choose("parta", 9), "a reply that does not exist is refused")
	_check(threads.choose("parta", 0), "the first reply is sent")
	_check(offered_at_reply.size() == 1 and offered_at_reply[0] == 0, "when the reply is announced, the used replies are already gone (offered then: %s)" % [offered_at_reply])
	_check(added.size() == 1 and bool(added[0]["mine"]) and String(added[0]["text"]) == "Klidně rozdám já.", "the sent reply is the player's message")
	_check(threads.choices("parta").is_empty(), "no replies while the friends write")
	_check(not threads.choose("parta", 0), "no reply can be sent while the friends write")
	threads.viewing = "parta"
	threads.tick(0.3)
	_check(added.size() == 1, "the answer does not come at once")
	_run(threads, 1.5)
	_check(typing.has("c"), "the friend types before the answer comes (%s)" % [typing])
	_run(threads, 6.0)
	_check(threads.messages("parta").size() == before + 3, "two answers came after the reply (%d)" % (threads.messages("parta").size() - before))
	_check(String(added[1]["text"]) == "Super. Jen hlídej, ať ti Bára nekouká do karet.", "the answer fills {b}: %s" % added[1]["text"])
	_check(String(added[1]["name"]) == "Ondra" and not bool(added[1]["mine"]), "the answer is from c (Ondra)")
	_check(threads.unread("parta") == 2, "messages that came while looking add no unread (kept the 2 from the start)")
	_check(typing.back() == "", "typing stops after the last answer")
	_check(threads.choices("parta").size() == 2, "the next replies are offered")
	threads.mark_read("parta")
	_check(threads.unread("parta") == 0, "marking read clears the unread count")
	threads.viewing = ""
	threads.choose("parta", 1)
	_run(threads, 10.0)
	_check(threads.unread("parta") == 2, "answers while not looking are unread (%d)" % threads.unread("parta"))
	_check(threads.choices("parta").is_empty(), "the thread ends after its last answers")
	_check(not threads.choose("parta", 0), "an ended thread takes no reply")
	_check(threads.name_of("mama") == "Máma", "a contact from the content has its name")


func _test_messages_bad_content() -> void:
	var threads: MessageThreads = MessageThreads.new()
	var broken: Dictionary = {"threads": [
		{"id": "x", "start": "s", "nodes": {"s": {"choices": [{"text": "jo", "next": "nowhere"}]}}},
		{"id": "y", "start": "missing", "nodes": {"s": {}}},
		{"id": "z", "start": "s", "members": ["a"], "history": [{"from": "a", "text": "Ahoj {me}"}],
				"nodes": {"s": {"choices": [{"text": "Ahoj {a}", "next": "t"}]}, "t": {"incoming": [{"from": "a", "text": "Čau"}]}}},
		"nonsense",
	]}
	var problems: PackedStringArray = threads.setup(broken, _names())
	_check(problems.size() == 3, "three broken threads are reported (%s)" % "; ".join(problems))
	_check(threads.thread_ids() == PackedStringArray(["z"]), "only the good thread is kept")
	_check(String((threads.messages("z")[0] as Dictionary)["text"]) == "Ahoj Týna", "{me} is filled with the player's name")
	_check(threads.choices("z") == PackedStringArray(["Ahoj Kuba"]), "choices are filled too")
	_check(MessageThreads.read_file("res://nothing_here.json").is_empty(), "a missing file gives no content")


## The last message of a thread that is not the player's ("" when there is none).
func _last_answer(threads: MessageThreads, thread_id: String) -> String:
	var all: Array = threads.messages(thread_id)
	for index: int in range(all.size() - 1, -1, -1):
		if not bool((all[index] as Dictionary)["mine"]):
			return String((all[index] as Dictionary)["text"])
	return ""


## Photos into the chat (F3 and F5 of the v10 play test): the friend who asked for a photo of the
## clubhouse answers by what is in it; the other threads answer with their photo lines.
func _test_photos() -> void:
	var threads: MessageThreads = MessageThreads.new()
	threads.setup(MessageThreads.read_file(), _names())
	var added: Array[Dictionary] = []
	threads.message_added.connect(func(_thread_id: String, message: Dictionary) -> void: added.append(message))
	_check(not threads.send_photo("nowhere", "user://a.png"), "a photo into a thread that does not exist is refused")
	_check(not threads.send_photo("friend_a", ""), "a photo without a file is refused")
	_check(threads.send_photo("friend_a", "user://room.png", PackedStringArray(["b"])), "a photo goes into the thread")
	var sent: Dictionary = added.back() if not added.is_empty() else {}
	_check(bool(sent.get("mine", false)) and String(sent.get("photo", "")) == "user://room.png", "the photo is the player's message with its file")
	_check(threads.choices("friend_a").is_empty(), "no replies are offered while the friend answers the photo")
	_run(threads, 8.0)
	_check(_last_answer(threads, "friend_a") == "Díky! Kamna tam sice nejsou, ale beru.", "a photo without the stove: %s" % _last_answer(threads, "friend_a"))
	threads.send_photo("friend_a", "user://stove.png", PackedStringArray(["stove", "c"]))
	_run(threads, 8.0)
	_check(_last_answer(threads, "friend_a") == "Paráda, i s kamny! Hned to visí na nástěnce.", "then a photo with the stove: %s" % _last_answer(threads, "friend_a"))
	threads.send_photo("friend_a", "user://stove2.png", PackedStringArray(["stove"]))
	_run(threads, 8.0)
	_check(_last_answer(threads, "friend_a") == "Kamna! Kdo přiložil?", "a photo after the asked one gets a line about the stove: %s" % _last_answer(threads, "friend_a"))
	_check(threads.choices("friend_a").is_empty(), "the thread about the photo has ended")

	var selfie: MessageThreads = MessageThreads.new()
	selfie.setup(MessageThreads.read_file(), _names())
	selfie.send_photo("friend_a", "user://kuba.png", PackedStringArray(["a"]))
	_run(selfie, 8.0)
	_check(_last_answer(selfie, "friend_a") == "Fotíš mě? To na nástěnku nedám. Zkus klubovnu i s kamny.", "a photo of the friend who asked: %s" % _last_answer(selfie, "friend_a"))
	selfie.send_photo("friend_a", "user://room.png")
	_run(selfie, 8.0)
	_check(_last_answer(selfie, "friend_a") == "Díky! Kamna tam sice nejsou, ale beru.", "after the photo of the friend, one of the room: %s" % _last_answer(selfie, "friend_a"))

	# The group: the friend in the photo answers; the replies of the open question come back afterwards.
	var offered_at_photo: Array[int] = []
	var weak_selfie: WeakRef = weakref(selfie)
	selfie.message_added.connect(func(thread_id: String, message: Dictionary) -> void:
		var live: MessageThreads = weak_selfie.get_ref() as MessageThreads
		if live != null and not String(message["photo"]).is_empty():
			offered_at_photo.append(live.choices(thread_id).size()))
	selfie.send_photo("parta", "user://bara.png", PackedStringArray(["b", "stove"]))
	_check(offered_at_photo.size() == 1 and offered_at_photo[0] == 0, "when the photo is announced, the group's replies are already hidden (offered then: %s)" % [offered_at_photo])
	_check(selfie.choices("parta").is_empty(), "the group's replies wait while somebody answers the photo")
	_run(selfie, 8.0)
	var group: Array = selfie.messages("parta")
	var answer: Dictionary = group.back()
	_check(String(answer["from"]) == "b" and String(answer["text"]) == "Smaž to. Hned.", "the friend in the photo answers about it: %s %s" % [answer["from"], answer["text"]])
	_check(selfie.choices("parta").size() == 2, "the group's open replies are offered again (%d)" % selfie.choices("parta").size())
	selfie.send_photo("mama", "user://room.png")
	_run(selfie, 8.0)
	_check(_last_answer(selfie, "mama") == "Hezký. Hlavně ať máte teplo.", "Máma answers with her own photo line: %s" % _last_answer(selfie, "mama"))


func _test_photo_bad_content() -> void:
	var threads: MessageThreads = MessageThreads.new()
	var broken: Dictionary = {"threads": [
		{"id": "p", "start": "s", "members": ["a"], "nodes": {"s": {"photo": [{"if": "stove", "next": "nowhere"}]}}},
		{"id": "q", "start": "s", "members": ["a"], "nodes": {"s": {"photo": ["nonsense"]}}},
		{"id": "r", "start": "s", "members": ["a"], "nodes": {"s": {}}},
	]}
	var problems: PackedStringArray = threads.setup(broken, _names())
	_check(problems.size() == 2, "photo answers that lead nowhere are reported (%s)" % "; ".join(problems))
	_check(threads.send_photo("r", "user://x.png", PackedStringArray(["a"])), "a photo goes into a thread without photo lines")
	_run(threads, 8.0)
	_check(threads.messages("r").size() == 1, "without photo lines nobody answers (%d messages)" % threads.messages("r").size())


## A new evening starts with an empty gallery (play test with Eda, F12a): the photos move to `photos/archiv/`, none
## is deleted, and a file that is not a photo stays.
func _test_photo_archive() -> void:
	var os: PhoneOS = PhoneOS.new()
	os.data_dir = "user://test_photo_archive"
	var folder: String = os.photos_dir()
	var archive: String = folder.path_join(PhoneOS.PHOTO_ARCHIVE)
	for path: String in [archive, folder]:
		if DirAccess.dir_exists_absolute(path):
			for file: String in DirAccess.get_files_at(path):
				DirAccess.remove_absolute(path.path_join(file))
	_check(os.archive_photos() == 0, "nothing is archived when there is no photo")
	DirAccess.make_dir_recursive_absolute(folder)
	for file: String in ["foto_a.png", "foto_b.png", "notes.txt"]:
		FileAccess.open(folder.path_join(file), FileAccess.WRITE).store_string("x")
	_check(os.archive_photos() == 2, "two photos are archived")
	var left: PackedStringArray = DirAccess.get_files_at(folder)
	_check(left.size() == 1 and left[0] == "notes.txt", "only the photos leave the gallery's folder (%s)" % ", ".join(left))
	var kept: PackedStringArray = DirAccess.get_files_at(archive)
	_check(kept.size() == 2 and kept.has("foto_a.png") and kept.has("foto_b.png"), "the photos are kept in the archive (%s)" % ", ".join(kept))
	_check(os.archive_photos() == 0, "a second evening without photos archives nothing")
	os.free()


# --------------------------------------------------------------------------------------------
# BrainRot TV feed
# --------------------------------------------------------------------------------------------

func _test_feed() -> void:
	var feed: BrainrotFeed = BrainrotFeed.new()
	var problems: PackedStringArray = feed.load_feed()
	_check(problems.is_empty(), "the shipped feed has no problems: %s" % "; ".join(problems))
	_check(feed.clips.size() >= 3, "the shipped feed has at least 3 clips (%d)" % feed.clips.size())
	for clip: Dictionary in feed.clips:
		_check(ResourceLoader.exists(String(clip["path"])) or FileAccess.file_exists(String(clip["path"])), "clip file exists: %s" % clip["path"])
		_check(not String(clip["title"]).is_empty() and not String(clip["channel"]).is_empty(), "clip has a title and a channel: %s" % clip["path"])
	var first: String = String(feed.current().get("path", ""))
	_check(feed.move(-1) and feed.index == feed.clips.size() - 1, "back from the first clip goes to the last (no end)")
	_check(feed.move(1) and String(feed.current()["path"]) == first, "forward from the last goes to the first")
	var likes: int = int(feed.current()["likes"])
	_check(feed.toggle_like() and int(feed.current()["likes"]) == likes + 1, "a like adds one")
	_check(not feed.toggle_like() and int(feed.current()["likes"]) == likes, "a second press takes it back")

	var empty: BrainrotFeed = BrainrotFeed.new()
	_check(not empty.load_feed("res://nothing_here.json").is_empty() and empty.is_empty(), "a missing feed is reported and empty")
	_check(not empty.move(1) and empty.current().is_empty() and not empty.toggle_like(), "an empty feed does nothing")

	for case: Array in [[0, "0"], [999, "999"], [1000, "1 tis."], [1234, "1,2 tis."], [12999, "12 tis."], [999999, "999 tis."],
			[1000000, "1 mil."], [2550000, "2,5 mil."], [31000000, "31 mil."]]:
		_check(BrainrotFeed.short_count(int(case[0])) == String(case[1]), "%d likes show as '%s' (got '%s')" % [case[0], case[1], BrainrotFeed.short_count(int(case[0]))])


## A feed the user filled by hand: entries with a missing clip, a format Godot cannot play or no object
## are left out and reported; the good entry stays. Written to a folder of its own under user://.
func _test_feed_bad_entries() -> void:
	var folder: String = "user://phone_logic_test_feed"
	DirAccess.make_dir_recursive_absolute(folder)
	for file_name: String in ["good.ogv", "clip.mp4"]:      # only their names and existence matter to the feed
		_write(folder.path_join(file_name), "not a real video")
	var entries: Array = [
		{"file": "good.ogv", "title": "Dobrý klip", "channel": "test_kanal", "likes": -5},
		{"file": "gone.ogv", "title": "Chybí", "channel": "test_kanal", "likes": 10},
		{"file": "clip.mp4", "title": "Jiný formát", "channel": "test_kanal", "likes": 10},
		"not an object",
	]
	var feed_path: String = folder.path_join("feed.json")
	_write(feed_path, JSON.stringify({"clips": entries}))
	var feed: BrainrotFeed = BrainrotFeed.new()
	var problems: PackedStringArray = feed.load_feed(feed_path)
	var said: String = "; ".join(problems)
	_check(problems.size() == 3, "three bad entries are reported (%d: %s)" % [problems.size(), said])
	_check(said.contains("gone.ogv is missing"), "a missing clip is named (%s)" % said)
	_check(said.contains("clip.mp4 is not an .ogv file"), "a clip in another format is named (%s)" % said)
	_check(said.contains("not an object"), "an entry that is not an object is reported (%s)" % said)
	_check(feed.clips.size() == 1 and String(feed.current().get("path", "")).ends_with("good.ogv"), "only the good entry stays (%d clips)" % feed.clips.size())
	_check(feed.clips.size() == 1 and int(feed.current()["likes"]) == 0, "negative likes become 0")
	_write(feed_path, "[1, 2]")
	var wrong_shape: PackedStringArray = feed.load_feed(feed_path)
	_check(wrong_shape.size() == 1 and wrong_shape[0].contains("is not {") and feed.is_empty(), "a feed that is not {\"clips\": [...]} is reported and empty (%s)" % "; ".join(wrong_shape))
	for file_name: String in ["good.ogv", "clip.mp4", "feed.json"]:
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)


# --------------------------------------------------------------------------------------------
# The screen in the room
# --------------------------------------------------------------------------------------------

## The screen's white stays below the room's glow threshold: a white screen above it blooms (v10 play
## test, "telefon přesvícený"). The phone autotest measures the picture itself.
func _test_screen_level() -> void:
	_check(PhoneDevice.SCREEN_LEVEL < RoomLook.GLOW_THRESHOLD, "the screen's white enters the tone mapper at %.2f, not below the glow threshold %.2f"
			% [PhoneDevice.SCREEN_LEVEL, RoomLook.GLOW_THRESHOLD])


## Writes a text file and closes it at once, so the next read sees all of it.
func _write(path: String, text: String) -> void:
	var out: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	out.store_string(text)
	out.close()
