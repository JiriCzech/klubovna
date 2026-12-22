extends SceneTree
## The phone in a network game: player threads, typing and the story of each player. Headless:
##
##   godot --headless --path godot --script res://tests/phone_net_test.gd
##
## Prints PHONE_NET_OK <checks> or PHONE_NET_FAIL with the failed checks; exit code 0 or 1.

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


## On the first frame: the screen's controls need a tree.
func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_test_threads()
	_test_story()
	_test_screen()
	if _failures.is_empty():
		print("PHONE_NET_OK %d checks" % _checks)
	else:
		print("PHONE_NET_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


func _names() -> Dictionary[String, String]:
	return {"me": "Týna", "p1": "Jirka", "p3": "Ola"}


func _test_threads() -> void:
	_check(MessageThreads.clean_text("  a\nb\tc" + String.chr(7) + String.chr(127) + "  ") == "a b c", "control characters and line breaks go")
	_check(MessageThreads.clean_text(" \n ") == "", "only white space is nothing")
	_check(MessageThreads.clean_text("x".repeat(200)).length() == MessageThreads.TEXT_MAX, "a long text is cut at %d" % MessageThreads.TEXT_MAX)

	var threads: MessageThreads = MessageThreads.new()
	threads.setup(NetStory.content(2), _names())
	var added: Array[Dictionary] = []
	var sent: Array = []
	threads.message_added.connect(func(_id: String, message: Dictionary) -> void: added.append(message))
	threads.text_sent.connect(func(id: String, text: String) -> void: sent.append([id, text]))
	_check(threads.add_player_thread("pm_1", "Jirka", ["p1"]), "a player thread is added")
	_check(threads.add_player_thread("all", "Všichni", ["p1", "p3"]), "the shared thread is added")
	_check(not threads.add_player_thread("pm_1", "Jirka", ["p1"]), "an id is added once")
	_check(threads.thread_ids() == PackedStringArray(["pm_1", "all", "bracha"]), "player threads stand on top: %s" % [threads.thread_ids()])
	_check(threads.can_type("pm_1") and not threads.can_type("bracha") and not threads.can_type("nowhere"), "typing only in player threads")
	_check(threads.send_text("pm_1", "  Čau, kde jsi? {me}\n"), "a text is sent")
	_check(sent == [["pm_1", "Čau, kde jsi? {me}"]], "the game is told the cleaned text, unfilled: %s" % [sent])
	_check(bool(added.back()["mine"]) and String(added.back()["from"]) == "me", "it is my message")
	_check(not threads.send_text("pm_1", "   ") and not threads.send_text("bracha", "ahoj"), "no empty text, no typing into a story thread")
	_check(threads.receive("pm_1", "p1", "Venku."), "a message arrives")
	_check(threads.messages("pm_1").size() == 2 and threads.unread("pm_1") == 1, "at once and unread")
	_check(String(added.back()["name"]) == "Jirka" and threads.typing("pm_1") == "", "with the name, no typing pause")
	_check(not threads.receive("pm_1", "p3", "x") and not threads.receive("bracha", "p1", "x") and not threads.receive("pm_1", "me", "x"),
			"only a member of a player thread sends into it")
	threads.set_role_name("p4", "Eda")
	_check(threads.name_of("p4") == "Eda", "a name can be given later")
	_check(not threads.send_photo("pm_1", "user://a.png"), "no photos to players")
	_check(threads.choices("pm_1").is_empty() and not threads.choose("pm_1", 0), "no replies to pick")


func _test_story() -> void:
	var solo: Dictionary = MessageThreads.read_file()
	var mum: Dictionary = NetStory.content(1)
	var solo_mum: Dictionary = {}
	for thread: Dictionary in solo["threads"]:
		if thread["id"] == "mama":
			solo_mum = thread
	_check(mum["threads"] == [solo_mum], "slot 1 is Mum's thread of the solo game")
	_check(NetStory.night_message(1) == {"thread": "mama", "role": "mama", "text": NightTurn.MESSAGE_TEXT, "next": "night_alert"}, "Mum's night message")
	_check(NetStory.content(0).is_empty() and NetStory.content(5).is_empty() and NetStory.night_message(5).is_empty(), "no other slots")
	var titles: PackedStringArray = ["Máma", "Brácha", "Babička", "Soused Karel"]
	for slot: int in range(1, NetStory.SLOTS + 1):
		var night: Dictionary = NetStory.night_message(slot)
		for start: int in range(2):
			for answer: int in range(2):
				var threads: MessageThreads = MessageThreads.new()
				var problems: PackedStringArray = threads.setup(NetStory.content(slot), _names())
				var id: String = night["thread"]
				_check(problems.is_empty() and threads.thread_ids() == PackedStringArray([id]), "slot %d has one good thread: %s" % [slot, problems])
				_check(threads.title(id) == titles[slot - 1] and threads.name_of(night["role"]) == titles[slot - 1], "slot %d contact name" % slot)
				_check(threads.choices(id).size() == 2 and threads.choose(id, start), "slot %d start replies" % slot)
				_run(threads)
				_check(threads.messages(id).size() == 3, "slot %d answers the start reply" % slot)
				_check(threads.post(id, night["role"], night["text"], night["next"]), "slot %d night message is posted" % slot)
				_run(threads)
				_check(String(threads.messages(id).back()["text"]) == night["text"], "slot %d night text arrives" % slot)
				_check(threads.choices(id).size() == 2 and threads.choose(id, answer), "slot %d night replies" % slot)
				_run(threads)
				_check(threads.messages(id).size() == 6 and not bool(threads.messages(id).back()["mine"]), "slot %d answers at night" % slot)
				threads.send_photo(id, "user://a.png")
				_run(threads)
				_check(threads.messages(id).size() == 8, "slot %d answers a photo" % slot)


func _test_screen() -> void:
	var phone: PhoneOS = PhoneOS.new()
	phone.data_dir = "user://phone_net_test"
	root.add_child(phone)
	phone.setup(_names(), null, null, NetStory.content(3))
	phone.messages.add_player_thread("pm_1", "Jirka", ["p1"])
	phone.awake = true
	phone.open_app(&"messages")
	var app: MessagesApp = phone.app(&"messages") as MessagesApp
	_check(not phone.type_key(_key(KEY_A, "a")), "no typing in the list")
	app.show_thread("babicka")
	_check(not phone.type_key(_key(KEY_A, "a")) and app.input_shown() == "" and app.choice_centers().size() == 2, "a story thread has replies, no text line")
	app.show_thread("pm_1")
	_check(app.input_shown() == "|Napiš zprávu…" and app.choice_centers().is_empty(), "an empty text line: %s" % app.input_shown())
	_check(app.attach_button_center() != Vector2(-1.0, -1.0) and not (app.get("_attach_btn") as Button).visible, "no photo button")
	_check(not phone.type_key(_key(KEY_TAB, "")) and not phone.type_key(_key(KEY_ESCAPE, "")), "Tab and Esc stay the game's")
	_check(not phone.type_key(_key(KEY_BACKSPACE, "")), "Backspace on an empty line is not used")
	_check(phone.type_key(_key(KEY_BACKSPACE, "", true)), "a held Backspace does not go back")
	for letter: String in ["Ř", "e", "f", " ", "q", "ž"]:
		_check(phone.type_key(_key(KEY_F if letter == "f" else KEY_A, letter)), "letter %s is typed" % letter)
	_check(phone.type_key(_key(KEY_A, "ž", true)), "a held letter repeats")
	_check(phone.type_key(_key(KEY_SHIFT, "")) and phone.type_key(_key(KEY_NONE, "")), "other keys are not shortcuts")
	_check(phone.type_key(_key(KEY_BACKSPACE, "")) and app.draft_text() == "Řef qž", "Backspace deletes: %s" % app.draft_text())
	_check(app.input_shown() == "Řef qž|", "the line shows the draft: %s" % app.input_shown())
	phone.tick(0.6)
	_check(app.input_shown() == "Řef qž|", "the caret blinks by colour only")
	var scroll: ScrollContainer = app.get("_scroll")
	var input: Control = app.get("_input")
	var short_height: float = input.size.y
	for index: int in range(150):
		phone.type_key(_key(KEY_A, "m" if index % 9 != 0 else " "))
	_check(app.draft_text().length() == MessageThreads.TEXT_MAX, "the line stops at the limit")
	_check(input.size.y > short_height * 2.0 and input.position.y + input.size.y <= app.size.y, "a long text wraps inside the screen")
	_check(scroll.position.y + scroll.size.y <= input.position.y, "the bubbles stay above the line")
	_check(phone.type_key(_key(KEY_ENTER, "")) and app.draft_text() == "" and phone.messages.messages("pm_1").size() == 1, "Enter sends")
	_check(is_equal_approx(input.size.y, short_height) or input.size.y <= short_height + 2.0, "the line is small again")
	phone.type_key(_key(KEY_A, "a"))
	app.call("_show_list")
	app.show_thread("pm_1")
	_check(app.draft_text() == "a", "the draft waits in its thread")
	(app.get("_send_btn") as Button).pressed.emit()
	_check(phone.messages.messages("pm_1").size() == 2 and app.draft_text() == "", "Poslat sends")
	phone.key(KEY_BACKSPACE)
	_check(app.shown_thread() == "" and phone.current_app() == &"messages", "Backspace goes back to the list")
	phone.open_app(&"gallery")
	var gallery: GalleryApp = phone.app(&"gallery") as GalleryApp
	gallery.call("_show_picker")
	_check(gallery.send_row_center("pm_1") == Vector2(-1.0, -1.0) and (gallery.get("_picker_buttons") as Dictionary).size() == 1,
			"the gallery offers no player thread")
	phone.queue_free()


func _key(code: Key, letter: String, echo: bool = false) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.unicode = letter.unicode_at(0) if not letter.is_empty() else 0
	event.pressed = true
	event.echo = echo
	return event


func _run(threads: MessageThreads) -> void:
	for _step: int in range(200):
		threads.tick(0.1)
