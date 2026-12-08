extends SceneTree
## Unit tests of the gramophone's rules (`TurntableState`), the records' data (`VinylRecords`) and the room's
## switches, sockets and drawers in `ClubhouseState` (the dusty record in the bottom drawer). No scene, no
## rendering:
##
##   godot --headless --path godot --script res://tests/gramophone_logic_test.gd
##
## Prints GRAMOPHONE_LOGIC_OK <checks> or GRAMOPHONE_LOGIC_FAIL with the failed checks; exit code 0 or 1.

const FRAME: float = 1.0 / 60.0

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _sounds: Array[StringName] = []


func _init() -> void:
	_test_records_data()
	_test_tray_and_hand()
	_test_placing_needs_lid_and_clear_arm()
	_test_motor_and_power()
	_test_lead_in_then_music()
	_test_music_follows_speed()
	_test_side_plays_to_the_end()
	_test_frames_do_not_matter()
	_test_flip()
	_test_second_record_in_the_hand()
	_test_moving_the_arm_lifts_the_needle()
	_test_lid_shut()
	_test_room_controls()
	if _failures.is_empty():
		print("GRAMOPHONE_LOGIC_OK %d checks" % _checks)
	else:
		print("GRAMOPHONE_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


## A turntable with short sides (record 0: 20 s and 14 s) that records its sounds into `_sounds`.
func _deck() -> TurntableState:
	var deck: TurntableState = TurntableState.new()
	deck.set_lengths(0, 20.0, 14.0)
	deck.add_record(0)
	_sounds.clear()
	deck.sounded.connect(func(kind: StringName) -> void: _sounds.append(kind))
	return deck


static func _run(deck: TurntableState, seconds: float) -> void:
	for _i: int in range(roundi(seconds / FRAME)):
		deck.tick(FRAME)


## Record 0 on the platter, the motor at speed, the needle lowered at `radius`.
static func _play_from(deck: TurntableState, radius: float) -> void:
	deck.take_out(0)
	deck.place_on_platter()
	deck.toggle_motor()
	_run(deck, TurntableState.SPIN_UP_SEC + 0.1)
	deck.move_arm(radius)
	deck.toggle_cue()
	_run(deck, TurntableState.CUE_DOWN_SEC + FRAME * 2.0)


# --------------------------------------------------------------------------------------------

func _test_records_data() -> void:
	_check(VinylRecords.count() == 3, "there are %d records, not 3" % VinylRecords.count())
	var files: Dictionary[String, bool] = {}
	for record_id: int in range(VinylRecords.count()):
		_check(not VinylRecords.title(record_id).is_empty(), "record %d has no title" % record_id)
		for side: int in range(2):
			var path: String = VinylRecords.file(record_id, side)
			files[path] = true
			_check(ResourceLoader.exists(path), "record %d side %d: no file %s" % [record_id, side, path])
			var stream: AudioStream = load(path) as AudioStream
			_check(stream != null and stream.get_length() > 60.0,
					"record %d side %d is not a piece of music over a minute (%s)" % [record_id, side, path])
			if stream is AudioStreamMP3:
				_check(not (stream as AudioStreamMP3).loop, "record %d side %d loops (a side must end)" % [record_id, side])
			_check(not VinylRecords.track(record_id, side).is_empty(), "record %d side %d has no track name" % [record_id, side])
	_check(files.size() == 6, "the six sides do not have six different pieces (%d)" % files.size())
	var credits: PackedStringArray = VinylRecords.credits()
	var pieces: int = 0
	for line: String in credits:
		if line.contains("Kevin MacLeod (incompetech.com)"):
			pieces += 1
	_check(pieces == 6, "the credits name %d pieces, not 6" % pieces)
	_check("\n".join(credits).contains("Creative Commons: By Attribution 4.0"), "the credits do not carry the licence")
	_check(VinylRecords.is_dusty(VinylRecords.DUSTY) and not VinylRecords.is_dusty(VinylRecords.EVENING), "only the third record is dusty")


func _test_tray_and_hand() -> void:
	var deck: TurntableState = _deck()
	deck.add_record(0)
	_check(deck.tray == [0], "a record is added to the tray twice (%s)" % [deck.tray])
	_check(deck.take_out(0) and deck.in_hand == 0 and deck.tray.is_empty(), "taking the record out of its sleeve failed")
	_check(not deck.take_out(0), "the same record came out twice")
	_check(deck.side == 0, "a record comes out with side B up")
	_check(deck.put_back() and deck.in_hand == -1 and deck.tray == [0], "putting the record back failed")
	_check(_sounds.count(&"record_out") == 1 and _sounds.count(&"record_in") == 1, "the sleeve sounds did not play (%s)" % [_sounds])


func _test_placing_needs_lid_and_clear_arm() -> void:
	var deck: TurntableState = _deck()
	deck.take_out(0)
	deck.move_arm(0.10)
	_check(not deck.place_on_platter(), "a record went on the platter under the arm")
	deck.move_arm(deck.rest_radius)
	deck.toggle_lid()
	_check(not deck.place_on_platter(), "a record went on the platter with the lid shut")
	deck.toggle_lid()
	_check(deck.place_on_platter() and deck.on_platter == 0 and deck.in_hand == -1, "the record did not go on the platter")
	_check(deck.lift_from_platter() and deck.in_hand == 0, "the record did not come off the platter")


func _test_motor_and_power() -> void:
	var deck: TurntableState = _deck()
	deck.toggle_motor()
	_run(deck, TurntableState.SPIN_UP_SEC * 0.5)
	_check(deck.platter_speed > 0.2 and deck.platter_speed < 1.0, "the platter does not spin up gradually (%.2f)" % deck.platter_speed)
	_run(deck, TurntableState.SPIN_UP_SEC)
	_check(is_equal_approx(deck.platter_speed, 1.0), "the platter does not reach 33 rpm (%.2f)" % deck.platter_speed)
	deck.toggle_speed()
	_run(deck, TurntableState.SPIN_UP_SEC)
	_check(is_equal_approx(deck.platter_speed, TurntableState.SPEED_45), "the platter does not reach 45 rpm (%.2f)" % deck.platter_speed)
	deck.set_powered(false)
	_run(deck, TurntableState.SPIN_DOWN_SEC * 0.5)
	_check(deck.platter_speed > 0.0, "the platter stops dead when the plug comes out")
	_run(deck, TurntableState.SPIN_DOWN_SEC)
	_check(deck.platter_speed == 0.0, "the platter keeps turning without power (%.2f)" % deck.platter_speed)
	_check(deck.motor_on, "pulling the plug switched the start button off")
	deck.set_powered(true)
	_run(deck, TurntableState.SPIN_UP_SEC * 2.0)
	_check(deck.platter_speed > 1.0, "the platter does not start again with the plug back in")


func _test_lead_in_then_music() -> void:
	var deck: TurntableState = _deck()
	_play_from(deck, deck.record_radius - 0.0002)
	_check(deck.zone() == &"lead_in", "the needle on the record's edge is not in the lead-in (%s)" % deck.zone())
	_check(not deck.playing() and deck.sounding(), "the lead-in plays music or makes no sound")
	_check(_sounds.has(&"needle_down"), "the needle landing made no sound")
	_run(deck, TurntableState.LEAD_IN_SEC + 0.2)
	_check(deck.zone() == &"music" and deck.playing(), "after the lead-in the music does not play (%s)" % deck.zone())
	_check(deck.track_time() < 0.5, "the music does not start at its beginning (%.2f s)" % deck.track_time())


func _test_music_follows_speed() -> void:
	var deck: TurntableState = _deck()
	_play_from(deck, deck.music_in - 0.0001)
	var start: float = deck.track_time()
	_run(deck, 5.0)
	_check(absf(deck.track_time() - start - 5.0) < 0.05, "5 s at 33 rpm moved the music %.2f s" % (deck.track_time() - start))
	_check(is_equal_approx(deck.pitch(), 1.0), "the pitch at 33 rpm is %.2f" % deck.pitch())
	deck.toggle_speed()
	_run(deck, TurntableState.SPIN_UP_SEC)
	start = deck.track_time()
	_run(deck, 4.0)
	_check(absf(deck.track_time() - start - 4.0 * TurntableState.SPEED_45) < 0.05,
			"4 s at 45 rpm moved the music %.2f s, not %.2f" % [deck.track_time() - start, 4.0 * TurntableState.SPEED_45])
	_check(is_equal_approx(deck.pitch(), TurntableState.SPEED_45), "the pitch at 45 rpm is %.2f" % deck.pitch())


func _test_side_plays_to_the_end() -> void:
	var deck: TurntableState = _deck()
	_play_from(deck, deck.music_in - 0.0001)
	_run(deck, 19.0)
	_check(deck.playing() and deck.track_time() > 18.5, "the side stopped before its end (%.2f s, %s)" % [deck.track_time(), deck.zone()])
	_run(deck, 1.0 + TurntableState.RUNOUT_SEC * 0.5)
	_check(deck.zone() == &"runout" and not deck.playing() and deck.sounding(), "after the music the needle is not in the run-out (%s)" % deck.zone())
	_run(deck, TurntableState.RUNOUT_SEC * 0.5 + TurntableState.REVOLUTION_SEC * 0.5)
	_check(deck.zone() == &"locked", "the run-out does not end in the locked groove (%s)" % deck.zone())
	_check(not deck.returning, "the arm returned before the locked groove turned")
	_run(deck, TurntableState.REVOLUTION_SEC * float(TurntableState.RETURN_TURNS))
	_check(deck.returning and deck.needle_height >= 1.0, "the arm did not lift and return after %d turns" % TurntableState.RETURN_TURNS)
	_check(_sounds.count(&"runout_click") >= 1 and _sounds.has(&"arm_return"), "no run-out clicks or return sound (%s)" % [_sounds])
	_run(deck, TurntableState.ARM_RETURN_SEC + 0.2)
	_check(deck.at_rest() and not deck.returning and not deck.motor_on, "the arm is not home with the motor off (rest %s, motor %s)" % [deck.at_rest(), deck.motor_on])
	_run(deck, TurntableState.SPIN_DOWN_SEC + 0.1)
	_check(deck.platter_speed == 0.0, "the platter still turns after the side")
	_check(deck.on_platter == 0, "the record left the platter by itself")


func _test_frames_do_not_matter() -> void:
	var smooth: TurntableState = _deck()
	_play_from(smooth, 0.150)
	var hitch: TurntableState = _deck()
	_play_from(hitch, 0.150)
	_run(smooth, 12.0)
	for _i: int in range(6):
		hitch.tick(2.0)
	_check(absf(smooth.arm_radius - hitch.arm_radius) < 0.0003 and absf(smooth.track_time() - hitch.track_time()) < 0.1,
			"long frames move the needle elsewhere (%.2f s against %.2f s)" % [hitch.track_time(), smooth.track_time()])


func _test_flip() -> void:
	var deck: TurntableState = _deck()
	_check(not deck.flip(), "nothing to turn over, yet it turned")
	deck.take_out(0)
	_check(deck.flip() and deck.side == 1, "the record in the hand did not turn over")
	deck.flip()
	deck.place_on_platter()
	deck.toggle_motor()
	_run(deck, TurntableState.SPIN_UP_SEC + 0.1)
	deck.move_arm(deck.music_in - 0.0001)
	deck.toggle_cue()
	_run(deck, TurntableState.CUE_DOWN_SEC + 0.1)
	_check(not deck.flip() and deck.side == 0, "the record turned over under the needle")
	deck.toggle_cue()
	_run(deck, TurntableState.CUE_UP_SEC + 0.1)
	deck.move_arm(deck.rest_radius)
	_check(deck.flip() and deck.side == 1, "the record on the platter did not turn over with the arm home")
	_check(_sounds.count(&"flipped") == 3, "three turns over made %d sounds" % _sounds.count(&"flipped"))
	deck.move_arm(deck.music_in - 0.0001)
	deck.toggle_cue()
	_run(deck, TurntableState.CUE_DOWN_SEC + 0.1 + 13.0)
	_check(deck.playing() and deck.track_time() > 12.5, "side B does not play (%.2f s)" % deck.track_time())
	_run(deck, 1.5)
	_check(not deck.playing(), "side B (14 s) does not end at its own length (still %s at %.2f s)" % [deck.zone(), deck.track_time()])


## A second record out of the crate while one plays on the platter: each keeps its own side.
func _test_second_record_in_the_hand() -> void:
	var deck: TurntableState = _deck()
	deck.set_lengths(1, 30.0, 25.0)
	deck.add_record(1)
	deck.take_out(0)
	deck.flip()
	deck.place_on_platter()
	_check(deck.platter_side() == 1, "the record laid on with side B up lies with side %d up" % deck.platter_side())
	deck.toggle_motor()
	_run(deck, TurntableState.SPIN_UP_SEC + 0.1)
	deck.move_arm(deck.music_in - 0.0001)
	deck.toggle_cue()
	_run(deck, TurntableState.CUE_DOWN_SEC + 0.1 + 13.0)
	_check(deck.take_out(1) and deck.side == 0, "the second record did not come out with side A up")
	_check(deck.platter_side() == 1, "taking a second record out turned the playing record over")
	_check(deck.playing() and deck.track_time() > 12.5, "taking a second record out moved the music (%.2f s)" % deck.track_time())
	_run(deck, 1.5)
	_check(not deck.playing(), "with a second record in the hand side B (14 s) played on as side A")
	_check(deck.flip() and deck.side == 1 and deck.platter_side() == 1, "the record in the hand did not turn over on its own")
	deck.flip()
	_check(deck.side == 0 and deck.platter_side() == 1, "turning the record in the hand back turned the one on the platter")
	_check(deck.put_back() and deck.side == 1, "with the hand empty again the side is not the platter record's")


func _test_moving_the_arm_lifts_the_needle() -> void:
	var deck: TurntableState = _deck()
	_play_from(deck, deck.music_in - 0.0001)
	_run(deck, 1.0)
	_check(deck.move_arm(0.10) and deck.needle_height >= 1.0 and not deck.cue_down, "moving the arm left the needle down")
	_check(_sounds.has(&"scratch"), "dragging the arm off a playing record made no scratch")
	_check(not deck.playing(), "the music plays with the needle lifted")
	_check(is_equal_approx(deck.arm_radius, 0.10), "the arm is not where it was moved (%.3f)" % deck.arm_radius)
	deck.move_arm(0.0)
	_check(deck.arm_radius >= TurntableState.ARM_MIN_RADIUS, "the arm went into the spindle (%.3f)" % deck.arm_radius)


func _test_lid_shut() -> void:
	var deck: TurntableState = _deck()
	deck.toggle_lid()
	_check(not deck.move_arm(0.12), "the arm moved under a shut lid")
	deck.take_out(0)
	_check(not deck.place_on_platter(), "a record went on the platter under a shut lid")
	_check(_sounds.has(&"lid_close"), "shutting the lid made no sound")


func _test_room_controls() -> void:
	var room: ClubhouseState = ClubhouseState.new()
	_check(room.turntable.tray == [VinylRecords.EVENING, VinylRecords.ROCK], "the crate does not start with two records (%s)" % [room.turntable.tray])
	_check(not room.can_take_dusty_record(), "the dusty record can be taken from a shut drawer")
	_check(not room.request_take_dusty_record(0), "the dusty record came out of a shut drawer")
	room.request_toggle_drawer(0, ClubhouseState.DUSTY_DRAWER)
	_check(room.request_take_dusty_record(0) and room.turntable.tray.has(VinylRecords.DUSTY), "the dusty record did not go into the crate")
	_check(not room.request_take_dusty_record(0) and room.turntable.tray.count(VinylRecords.DUSTY) == 1, "the dusty record was taken twice")
	room.request_toggle_switch(0, "floor_lamp")
	_check(not room.light_on("floor_lamp"), "the pull cord did not put the floor lamp out")
	room.request_toggle_switch(0, "floor_lamp")
	room.request_toggle_plug(0, "floor_lamp")
	_check(not room.light_on("floor_lamp") and room.switches["floor_lamp"], "an unplugged floor lamp gives light")
	room.request_toggle_plug(0, "neon")
	_check(not room.light_on("neon"), "an unplugged neon gives light")
	room.request_toggle_plug(0, "gramophone")
	_check(not room.turntable.powered, "unplugging the gramophone left it powered")
	_check(not room.request_toggle_drawer(0, 3) and not room.request_toggle_switch(0, "x"), "a drawer or switch that does not exist toggled")
