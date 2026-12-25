extends SceneTree
## Unit tests of the arcade and the old PC: the rules of "Vesmírná hlídka" (`SparkGame`), the score table
## (`ArcadeScores`), the arcade's screen flow (`ArcadeScreen`) and "Wokna XP" (`WoknaOs`: boot, windows,
## programs, the blue screen). No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/arcade_logic_test.gd
##
## Prints ARCADE_LOGIC_OK <checks> or ARCADE_LOGIC_FAIL with the failed checks; exit code 0 or 1.

const TEST_DIR: String = "user://test_arcade_logic"

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	_test_game_start()
	_test_game_shooting()
	_test_game_frost_and_flames()
	_test_game_log()
	_test_game_determinism()
	_test_game_autopilot()
	_test_scores_order()
	_test_scores_file()
	_test_scores_bad_file()
	_test_screen_flow()
	_test_screen_power()
	_test_font_covers_texts()
	_test_os_content()
	_test_os_boot()
	_test_os_windows()
	_test_os_programs()
	_test_os_crash()
	_test_os_shutdown()
	for file_name: String in DirAccess.get_files_at(TEST_DIR):
		DirAccess.remove_absolute(TEST_DIR.path_join(file_name))
	if _failures.is_empty():
		print("ARCADE_LOGIC_OK %d checks" % _checks)
	else:
		print("ARCADE_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


## Plays `seconds` in frames of 1/60 s (one `update` caps a long hitch at a quarter of a second).
static func _advance(game: SparkGame, seconds: float) -> void:
	for _i: int in range(roundi(seconds * 60.0)):
		game.update(1.0 / 60.0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


# --------------------------------------------------------------------------------------------
# Vesmírná hlídka: the rules
# --------------------------------------------------------------------------------------------

func _test_game_start() -> void:
	var game: SparkGame = SparkGame.new(5)
	_check(game.wave == 1 and game.flames == SparkGame.START_FLAMES and game.score == 0 and not game.over, "a game starts in wave 1 with 3 flames")
	_check(game.fallers.is_empty(), "nothing falls at the very start")
	_advance(game, 1.2)
	var flakes: int = 0
	for faller: SparkGame.Faller in game.fallers:
		if faller.kind == &"flake" and faller.size == 3:
			flakes += 1
	_check(flakes >= 1, "a big flake falls after a second")
	var x: float = game.player_x
	game.set_input(false, true, false)
	_advance(game, 0.5)
	_check(game.player_x > x + 40.0, "the spark moves right (%.1f -> %.1f)" % [x, game.player_x])
	game.set_input(true, false, false)
	_advance(game, 5.0)
	_check(is_equal_approx(game.player_x, SparkGame.PLAYER_MARGIN), "the spark stops at the left edge")


func _test_game_shooting() -> void:
	var game: SparkGame = SparkGame.new(7)
	game.fallers.clear()
	var big: SparkGame.Faller = SparkGame.Faller.new(&"flake", Vector2(game.player_x, 120.0), Vector2.ZERO, 3, 0.0)
	game.fallers.append(big)
	game.set_input(false, false, true)
	for _i: int in range(240):
		game.step()
	_check(int(game.counts.get("shot", 0)) >= 5, "holding fire shoots again and again (%d)" % int(game.counts.get("shot", 0)))
	_check(int(game.counts.get("split", 0)) >= 1, "a shot splits a big flake")
	_check(game.score >= SparkGame.FLAKE_POINTS[3], "a split scores (%d)" % game.score)
	var shot_count: int = int(game.counts.get("shot", 0))
	_check(shot_count <= ceili(240.0 * SparkGame.STEP / SparkGame.SHOT_COOLDOWN) + 1, "the cooldown limits the shots (%d)" % shot_count)
	# A small flake melts: points for the smallest, nothing new is born.
	var small_game: SparkGame = SparkGame.new(8)
	small_game.fallers.clear()
	small_game.fallers.append(SparkGame.Faller.new(&"flake", Vector2(small_game.player_x, 150.0), Vector2.ZERO, 1, 0.0))
	small_game.set_input(false, false, true)
	for _i: int in range(60):
		small_game.step()
	_check(int(small_game.counts.get("melt", 0)) == 1 and small_game.score == SparkGame.FLAKE_POINTS[1], "a small flake melts for %d points" % SparkGame.FLAKE_POINTS[1])


func _test_game_frost_and_flames() -> void:
	var game: SparkGame = SparkGame.new(9)
	game.fallers.clear()
	game.frost = SparkGame.FROST_FULL - 1
	game.fallers.append(SparkGame.Faller.new(&"flake", Vector2(20.0, SparkGame.GROUND_Y - 10.0), Vector2(0.0, 30.0), 1, 0.0))
	game.player_x = 180.0
	for _i: int in range(60):
		game.step()
	_check(game.flames == SparkGame.START_FLAMES - 1 and game.frost == 0, "a full frost bar costs a flame and empties (%d flames, frost %d)" % [game.flames, game.frost])
	# A flake on the spark costs a flame, then the spark blinks and cannot be hit.
	var hit: SparkGame = SparkGame.new(10)
	hit.fallers.clear()
	hit.fallers.append(SparkGame.Faller.new(&"flake", Vector2(hit.player_x, SparkGame.PLAYER_Y - 4.0), Vector2.ZERO, 3, 0.0))
	hit.step()
	_check(hit.flames == SparkGame.START_FLAMES - 1 and hit.safe_left > 0.0, "a flake touching the spark costs a flame")
	hit.fallers.append(SparkGame.Faller.new(&"flake", Vector2(hit.player_x, SparkGame.PLAYER_Y - 4.0), Vector2.ZERO, 3, 0.0))
	hit.step()
	_check(hit.flames == SparkGame.START_FLAMES - 1, "the blinking spark is not hit again")
	hit.flames = 1
	hit.safe_left = 0.0
	hit.step()
	_check(hit.over and int(hit.counts.get("over", 0)) == 1, "losing the last flame ends the game")
	var score: int = hit.score
	hit.set_input(false, false, true)
	hit.update(1.0)
	_check(hit.score == score and hit.events.is_empty(), "nothing happens after the game is over")


func _test_game_log() -> void:
	var game: SparkGame = SparkGame.new(11)
	game.fallers.clear()
	game.fallers.append(SparkGame.Faller.new(&"log", Vector2(game.player_x, SparkGame.PLAYER_Y - 6.0), Vector2(0.0, 30.0), 1, 0.0))
	game.step()
	_check(game.is_triple() and game.score == SparkGame.LOG_POINTS, "a caught log gives the triple shot and points")
	game.set_input(false, false, true)
	game.step()
	_check(game.shots.size() == 3, "the triple shot fires three sparks (%d)" % game.shots.size())


func _test_game_determinism() -> void:
	var a: SparkGame = SparkGame.new(1234)
	var b: SparkGame = SparkGame.new(1234)
	for _i: int in range(2400):
		for game: SparkGame in [a, b]:
			var pick: Dictionary = game.autopilot()
			game.set_input(bool(pick["left"]), bool(pick["right"]), bool(pick["fire"]))
			game.step()
	_check(a.score == b.score and a.wave == b.wave and a.flames == b.flames and a.fallers.size() == b.fallers.size(),
			"a seed and the same inputs give the same game (%d / %d)" % [a.score, b.score])
	var c: SparkGame = SparkGame.new(1235)
	for _i: int in range(2400):
		var pick: Dictionary = c.autopilot()
		c.set_input(bool(pick["left"]), bool(pick["right"]), bool(pick["fire"]))
		c.step()
	_check(c.score != a.score or c.fallers.size() != a.fallers.size(), "another seed gives another game")


func _test_game_autopilot() -> void:
	var best: int = 0
	var waves: int = 0
	for seed_value: int in [3, 4, 5]:
		var game: SparkGame = SparkGame.new(seed_value)
		var seconds: float = 0.0
		while not game.over and seconds < 240.0:
			var pick: Dictionary = game.autopilot()
			game.set_input(bool(pick["left"]), bool(pick["right"]), bool(pick["fire"]))
			game.update(1.0 / 30.0)
			seconds += 1.0 / 30.0
		best = maxi(best, game.score)
		waves = maxi(waves, game.wave)
	_check(best >= 300, "the autopilot scores (best %d)" % best)
	_check(waves >= 3, "the autopilot reaches wave 3 (%d)" % waves)
	var idle: SparkGame = SparkGame.new(6)
	var idle_seconds: float = 0.0
	while not idle.over and idle_seconds < 300.0:
		_advance(idle, 0.25)
		idle_seconds += 0.25
	_check(idle.over, "a game nobody plays ends (frost, %.0f s)" % idle_seconds)


# --------------------------------------------------------------------------------------------
# The score table
# --------------------------------------------------------------------------------------------

func _test_scores_order() -> void:
	var table: ArcadeScores = ArcadeScores.new(TEST_DIR.path_join("order.json"))
	_check(not table.qualifies(0), "a zero score does not enter the table")
	_check(table.insert("ab", 100, 2) == 0 and String(table.entries[0]["name"]) == "AB", "a first score enters at the top, upper case")
	_check(table.insert("CCC", 300, 4) == 0, "a better score goes above")
	_check(table.insert("DDD", 100, 2) == 2, "an equal score goes below the one already there")
	for index: int in range(12):
		table.insert("X%d" % index, 10 + index, 1)
	_check(table.entries.size() == ArcadeScores.MAX_ENTRIES, "the table keeps ten entries (%d)" % table.entries.size())
	var sorted: bool = true
	for index: int in range(1, table.entries.size()):
		sorted = sorted and int(table.entries[index - 1]["score"]) >= int(table.entries[index]["score"])
	_check(sorted, "the table is sorted best first")
	var last: int = int(table.entries[table.entries.size() - 1]["score"])
	_check(not table.qualifies(last) and table.insert("LOW", last, 1) == -1, "a score not above the tenth stays out")
	_check(table.best() == 300, "the best score is the top one")
	_check(ArcadeScores.clean_name("ž-a7?bc") == "-A7", "a name keeps only the arcade's letters, three at most")


func _test_scores_file() -> void:
	var path: String = TEST_DIR.path_join("scores.json")
	var table: ArcadeScores = ArcadeScores.new(path)
	table.load_file()
	_check(table.entries.is_empty() and table.load_problem.is_empty(), "no file yet: an empty table, no problem")
	table.insert("JIS", 420, 3)
	table.insert("KRA", 380, 3)
	_check(table.save_file() and FileAccess.file_exists(path), "the table is saved")
	var again: ArcadeScores = ArcadeScores.new(path)
	again.load_file()
	_check(again.entries.size() == 2 and String(again.entries[0]["name"]) == "JIS" and int(again.entries[1]["score"]) == 380 and int(again.entries[0]["wave"]) == 3,
			"the saved table loads back the same")


func _test_scores_bad_file() -> void:
	var path: String = TEST_DIR.path_join("bad.json")
	for content: String in ["not json at all", "[1, 2, 3]", "{\"scores\": 5}"]:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		file.store_string(content)
		file.close()
		var broken: ArcadeScores = ArcadeScores.new(path)
		broken.load_file()
		_check(broken.entries.is_empty() and not broken.load_problem.is_empty(), "a broken file gives an empty table (%s)" % content)
	var mixed: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	mixed.store_string(JSON.stringify({"scores": [{"name": "OK", "score": 50}, {"name": "", "score": 70}, {"name": "NEG", "score": -5},
			{"name": "STR", "score": "90"}, 7, {"name": "TOP", "score": 99, "wave": 0}]}))
	mixed.close()
	var table: ArcadeScores = ArcadeScores.new(path)
	table.load_file()
	_check(table.entries.size() == 2 and String(table.entries[0]["name"]) == "TOP" and int(table.entries[0]["wave"]) == 1,
			"bad entries are skipped, good ones kept (%d)" % table.entries.size())


# --------------------------------------------------------------------------------------------
# The arcade's screen: attract, a game, a name, the table
# --------------------------------------------------------------------------------------------

func _test_screen_flow() -> void:
	var path: String = TEST_DIR.path_join("screen.json")
	var screen: ArcadeScreen = ArcadeScreen.new()
	screen.scores = ArcadeScores.new(path)
	var sounds: Array[StringName] = []
	screen.sound_requested.connect(func(sound: StringName) -> void: sounds.append(sound))
	var saved: Array[int] = []
	screen.score_saved.connect(func(place: int, points: int) -> void: saved.append_array([place, points]))
	for _i: int in range(60 * 14):
		screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.ATTRACT and screen.page == 2, "the attract loop reaches the demo page (page %d)" % screen.page)
	screen.press(&"start")
	_check(screen.state == ArcadeScreen.State.PLAYING and sounds.has(&"arcade_start"), "Enter starts a game")
	screen.hold(&"fire", true)
	for _i: int in range(30):
		screen.tick(1.0 / 60.0)
	_check(sounds.has(&"arcade_shot"), "holding fire plays the shot sound")
	screen.pause()
	_check(screen.state == ArcadeScreen.State.PAUSED, "leaving the arcade pauses the game")
	var paused_time: float = screen.game.time
	for _i: int in range(60):
		screen.tick(1.0 / 60.0)
	_check(is_equal_approx(screen.game.time, paused_time), "a paused game does not run")
	screen.press(&"start")
	_check(screen.state == ArcadeScreen.State.PLAYING, "Enter goes on after the pause")
	# End the game by the rules: a score, then the last flame goes (fire released, so no shot breaks the flake first).
	screen.hold(&"fire", false)
	screen.game.shots.clear()
	screen.game.score = 230
	screen.game.flames = 1
	screen.game.safe_left = 0.0
	screen.game.fallers.append(SparkGame.Faller.new(&"flake", Vector2(screen.game.player_x, SparkGame.PLAYER_Y - 4.0), Vector2.ZERO, 3, 0.0))
	screen.tick(1.0 / 60.0)
	screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.OVER and sounds.has(&"arcade_over"), "the last flame lost: game over")
	for _i: int in range(ceili(ArcadeScreen.OVER_SEC * 60.0) + 2):
		screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.NAME and sounds.has(&"arcade_record"), "a score for the table asks for a name")
	screen.press(&"up")
	screen.press(&"up")
	_check(screen.entered_name() == "CAA", "up/down turn the letter wheel (%s)" % screen.entered_name())
	screen.press(&"right")
	screen.type_letter("k")
	_check(screen.entered_name() == "CKA" and screen.name_slot == 2, "a typed letter fills a slot and moves on (%s)" % screen.entered_name())
	screen.type_letter("9")
	_check(screen.state == ArcadeScreen.State.TABLE and screen.last_place == 0, "the third letter saves the score")
	_check(saved.size() == 2 and saved[0] == 0 and saved[1] == 230 and FileAccess.file_exists(path), "the score is saved to the file")
	var loaded: ArcadeScores = ArcadeScores.new(path)
	loaded.load_file()
	_check(loaded.entries.size() == 1 and String(loaded.entries[0]["name"]) == "CK9" and int(loaded.entries[0]["score"]) == 230, "the file holds the new entry")
	for _i: int in range(ceili(ArcadeScreen.TABLE_SEC * 60.0) + 2):
		screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.ATTRACT, "the table goes back to the attract loop")
	# A score that is too low skips the name.
	for index: int in range(10):
		screen.scores.insert("AAA", 1000 + index, 3)
	screen.start_game(5)
	screen.game.score = 5
	screen.game.flames = 0
	screen.game.over = true
	screen.tick(1.0 / 60.0)
	for _i: int in range(ceili(ArcadeScreen.OVER_SEC * 60.0) + 2):
		screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.TABLE and screen.last_place == -1, "a low score shows the table without a name")
	screen.free()


## The plug: out during a game loses it and nothing answers the keys; back in, the boot test runs into the
## attract loop; the score table survives.
func _test_screen_power() -> void:
	var screen: ArcadeScreen = ArcadeScreen.new()
	screen.scores = ArcadeScores.new(TEST_DIR.path_join("power.json"))
	screen.scores.insert("ABC", 500, 3)
	var sounds: Array[StringName] = []
	screen.sound_requested.connect(func(sound: StringName) -> void: sounds.append(sound))
	screen.start_game(5)
	screen.tick(0.5)
	screen.power_off()
	_check(screen.state == ArcadeScreen.State.OFF and screen.game == null and not screen.is_powered(), "unplugging loses the running game")
	screen.press(&"start")
	screen.tick(1.0)
	_check(screen.state == ArcadeScreen.State.OFF and screen.hint().is_empty(), "an unplugged arcade does not start a game")
	screen.power_on()
	_check(screen.state == ArcadeScreen.State.BOOT and screen.is_powered(), "plugging in starts the boot test")
	sounds.clear()
	screen.press(&"start")
	_check(screen.state == ArcadeScreen.State.BOOT, "Enter does nothing during the boot test")
	for _i: int in range(ceili(ArcadeScreen.BOOT_SEC * 60.0) + 2):
		screen.tick(1.0 / 60.0)
	_check(screen.state == ArcadeScreen.State.ATTRACT and screen.page == 0, "the boot test ends on the title page (state %d)" % screen.state)
	_check(sounds.count(&"arcade_blip") == ArcadeScreen.BOOT_LINES.size(), "each boot line beeps once (%d)" % sounds.count(&"arcade_blip"))
	_check(screen.scores.best() == 500, "the score table survives unplugging")
	screen.free()


## Every letter the arcade prints has a glyph in its pixel font (a missing one would be a gap).
func _test_font_covers_texts() -> void:
	var texts: PackedStringArray = [ArcadeScreen.TITLE, "CHRAŇ PLANETU!", "STISKNI ENTER", "REKORD 0123456789", "NEJLEPŠÍ HLÍDKY",
			"---", "DEMO", "PAUZA", "ENTER = DÁL", "KONEC HRY", "SKÓRE", "NOVÝ REKORD!", "TVOJE ZNAČKA", "↑↓ PÍSMENO  ENTER DÁL", "VLNA",
			"3×", "ENTER = NOVÁ HRA", " 1.", "1UP", "VOLNÁ HRA", "TEST SYSTÉMU", ArcadeScores.LETTERS]
	texts.append_array(ArcadeScreen.BOOT_LINES)
	var missing: String = ""
	for text: String in texts:
		for letter: String in text:
			if not PixelFont.has_letter(letter) and not missing.contains(letter):
				missing += letter
	_check(missing.is_empty(), "the pixel font has every letter the arcade prints (missing: %s)" % missing)


# --------------------------------------------------------------------------------------------
# Wokna XP
# --------------------------------------------------------------------------------------------

func _run_os(os: WoknaOs, seconds: float, working: bool = true) -> void:
	var left: float = seconds
	while left > 0.0:
		os.tick(minf(0.1, left), working)
		left -= 0.1


func _booted_os() -> WoknaOs:
	var os: WoknaOs = WoknaOs.new()
	os.crash_override = 10000.0
	os.power_on()
	# Each phase change drops the rest of its tick, so give the boot a little more than the sum.
	_run_os(os, WoknaOs.BIOS_SEC + WoknaOs.LOGO_SEC + WoknaOs.WELCOME_SEC + 0.6)
	return os


func _test_os_boot() -> void:
	var os: WoknaOs = WoknaOs.new()
	_check(os.phase == WoknaOs.Phase.OFF and not os.is_on(), "the PC starts switched off")
	var sounds: Array[StringName] = []
	os.sound_requested.connect(func(sound: StringName) -> void: sounds.append(sound))
	var disk: Array[float] = []
	os.disk_busy.connect(func(seconds: float) -> void: disk.append(seconds))
	os.power_on()
	_check(os.phase == WoknaOs.Phase.BIOS and disk.size() == 1, "power on: the BIOS screen, the disk works")
	_run_os(os, WoknaOs.BIOS_SEC + 0.15)
	_check(os.phase == WoknaOs.Phase.LOGO, "after the BIOS the logo")
	_run_os(os, WoknaOs.LOGO_SEC + 0.15)
	_check(os.phase == WoknaOs.Phase.WELCOME and sounds.has(&"pc_chime"), "after the logo the welcome with the chime")
	_run_os(os, WoknaOs.WELCOME_SEC + 0.15)
	_check(os.is_desktop() and os.boots == 1, "then the desktop")
	_check(WoknaOs.CRASH_AFTER.x <= os.crash_after and os.crash_after <= WoknaOs.CRASH_AFTER.y, "the crash time is picked in 45..75 s (%.1f)" % os.crash_after)
	os.mouse_button(true)
	os.mouse_button(false)
	_check(sounds.has(&"pc_click"), "a click clicks")
	os.power_off()
	_check(os.phase == WoknaOs.Phase.OFF and os.windows.is_empty(), "power off clears everything")
	os.free()


func _test_os_windows() -> void:
	var os: WoknaOs = _booted_os()
	os.click_at(os.icon_center("notepad"))
	_check(os.selected_icon == 3 and os.windows.is_empty(), "one click selects an icon")
	os.tick(1.0, true)
	os.click_at(os.icon_center("notepad"))
	_check(os.windows.is_empty(), "two slow clicks do not open it")
	os.click_at(os.icon_center("notepad"))
	_check(not os.window_of("notepad").is_empty(), "a double click opens the program")
	os.double_click_at(os.icon_center("computer"))
	var computer: Dictionary = os.window_of("computer")
	_check(not computer.is_empty() and os.focused_window() == computer, "a second program opens in front")
	var notepad: Dictionary = os.window_of("notepad")
	os.click_at(os.title_center(notepad))
	_check(os.focused_window() == notepad, "a click on a window brings it to the front")
	var before: Vector2 = (notepad["rect"] as Rect2).position
	os.drag(os.title_center(notepad), os.title_center(notepad) + Vector2(120.0, 60.0))
	_check(((notepad["rect"] as Rect2).position - before).is_equal_approx(Vector2(120.0, 60.0)), "dragging the title bar moves the window")
	os.click_at(os.minimize_button_center(notepad))
	_check(bool(notepad["min"]) and os.focused_window() == computer, "the minimise button hides the window")
	os.click_at(os.task_button_center(notepad))
	_check(not bool(notepad["min"]) and os.focused_window() == notepad, "its taskbar button brings it back")
	os.click_at(os.task_button_center(notepad))
	_check(bool(notepad["min"]), "the taskbar button of the front window minimises it")
	os.click_at(os.close_button_center(computer))
	_check(os.window_of("computer").is_empty(), "the close button closes the window")
	os.click_at(os.start_button_center())
	_check(os.start_open, "Start opens the menu")
	os.click_at(Vector2(600.0, 200.0))
	_check(not os.start_open, "a click elsewhere closes it")
	os.click_at(os.start_button_center())
	os.click_at(os.start_item_center("paint"))
	_check(not os.window_of("paint").is_empty() and not os.start_open, "a start menu item opens its program")
	os.free()


## The PC's texts come from the data file: it reads without a problem, holds what the screens need, and a file
## that is not there is reported and leaves the texts empty instead of stopping the game.
func _test_os_content() -> void:
	_check(WoknaContent.problems().is_empty(), "the PC's data file has no problems: %s" % [WoknaContent.problems()])
	var names: PackedStringArray = PackedStringArray()
	for document: Dictionary in WoknaContent.DOCUMENTS:
		names.append(String(document["name"]))
	_check(names == PackedStringArray(["tajny_plan.txt", "nakup.txt", "ukol_z_matiky.txt"]), "the three documents are in the data file (%s)" % [names])
	_check(WoknaContent.DOCUMENTS_STATUS == "Objektů: 3" and WoknaContent.SYSTEM_NAME == "Wokna" and WoknaContent.APPS.size() == 6
			and WoknaContent.ICONS.size() == 6 and WoknaContent.START_ITEMS.size() == 5 and WoknaContent.DRIVES.size() == 3
			and WoknaContent.BIOS_LINES.size() == 13 and WoknaContent.BSOD_LINES.size() == 20 and WoknaContent.INTERNET_LINES.size() == 6,
			"the data file holds the texts of every screen")
	_check((WoknaContent.APPS["paint"]["size"] as Array)[0] is int, "a window's size is whole pixels")
	var missing: PackedStringArray = WoknaContent.read_texts("res://data/pc/no_such_file.json")
	_check(not missing.is_empty() and WoknaContent.DOCUMENTS.is_empty() and WoknaContent.SYSTEM_NAME.is_empty(), "a missing data file is reported and shows empty")
	_check(WoknaContent.read_texts().is_empty() and WoknaContent.DOCUMENTS.size() == 3, "the data file reads again")


func _test_os_programs() -> void:
	var os: WoknaOs = _booted_os()
	var sounds: Array[StringName] = []
	os.sound_requested.connect(func(sound: StringName) -> void: sounds.append(sound))
	os.double_click_at(os.icon_center("documents"))
	var documents: Dictionary = os.window_of("documents")
	os.double_click_at(os.item_center(documents, 0))
	_check(os.note_title == String(WoknaContent.DOCUMENTS[0]["name"]) and os.note_text.begins_with("TAJNÝ PLÁN"), "a document opens in the notepad")
	var length: int = os.note_text.length()
	for letter: String in "Ahoj!":
		os.key_input(KEY_NONE, letter.unicode_at(0))
	os.key_input(KEY_ENTER, 0)
	_check(os.note_text.length() == length + 6 and os.note_text.ends_with("Ahoj!\n"), "keys type into the notepad")
	os.key_input(KEY_BACKSPACE, 0)
	_check(os.note_text.ends_with("Ahoj!"), "Backspace deletes")
	os.double_click_at(os.icon_center("computer"))
	var computer: Dictionary = os.window_of("computer")
	os.click_at(os.item_center(computer, 1))
	_check(int(computer["selected"]) == 1, "a drive can be selected")
	os.double_click_at(os.icon_center("paint"))
	var paint: Dictionary = os.window_of("paint")
	os.click_at(os.paint_swatch_center(paint, 3))
	_check(os.paint_color == 3, "a colour of the palette is picked")
	var canvas: Rect2 = os.paint_canvas(paint)
	os.drag(canvas.position + Vector2(20.0, 20.0), canvas.position + Vector2(140.0, 90.0), 10)
	_check(os.strokes.size() >= 8 and (os.strokes[0]["color"] as Color) == WoknaOs.PAINT_COLORS[3], "dragging paints strokes (%d)" % os.strokes.size())
	var outside: int = 0
	for stroke: Dictionary in os.strokes:
		for point: Vector2 in [stroke["a"] as Vector2, stroke["b"] as Vector2]:
			if not Rect2(Vector2.ZERO, canvas.size).has_point(point):
				outside += 1
	_check(outside == 0, "strokes stay on the canvas")
	os.double_click_at(os.icon_center("internet"))
	var internet: Dictionary = os.window_of("internet")
	_check(not bool(internet["dialed"]), "the browser dials first")
	_run_os(os, WoknaOs.INTERNET_DIAL_SEC + 0.2)
	_check(bool(internet["dialed"]) and sounds.has(&"pc_error"), "then it cannot show the page (error sound)")
	os.double_click_at(os.icon_center("trash"))
	_check(os.windows.size() == 6, "all six programs can be open at once (%d)" % os.windows.size())
	os.free()


func _test_os_crash() -> void:
	var os: WoknaOs = WoknaOs.new()
	os.crash_override = 5.0
	var sounds: Array[StringName] = []
	os.sound_requested.connect(func(sound: StringName) -> void: sounds.append(sound))
	os.power_on()
	_run_os(os, WoknaOs.BIOS_SEC + WoknaOs.LOGO_SEC + WoknaOs.WELCOME_SEC + 0.6, false)
	_run_os(os, 20.0, false)
	_check(os.is_desktop(), "time away from the PC does not crash it")
	_run_os(os, 3.0, true)
	_check(os.is_desktop(), "a little work does not crash it yet")
	os.double_click_at(os.icon_center("notepad"))
	_run_os(os, 1.0, true)
	_check(os.phase == WoknaOs.Phase.BSOD and os.crashes == 1 and sounds.has(&"pc_bsod"), "after enough work: the blue screen")
	os.key_input(KEY_A, 97)
	_check(os.phase == WoknaOs.Phase.BSOD, "a key right away does not restart yet")
	_run_os(os, WoknaOs.BSOD_MIN_SEC)
	os.key_input(KEY_A, 97)
	_check(os.phase == WoknaOs.Phase.BIOS and os.windows.is_empty() and is_zero_approx(os.work_time), "then any key restarts it, the work is lost")
	os.free()


func _test_os_shutdown() -> void:
	var os: WoknaOs = _booted_os()
	var off: Array[bool] = []
	os.shut_down.connect(func() -> void: off.append(true))
	os.click_at(os.start_button_center())
	os.click_at(os.shutdown_button_center())
	_check(os.phase == WoknaOs.Phase.SHUTDOWN, "Vypnout počítač shuts the system down")
	_run_os(os, WoknaOs.SHUTDOWN_SEC + 0.3)
	_check(os.phase == WoknaOs.Phase.OFF and off.size() == 1, "and then the machine goes off")
	os.free()
