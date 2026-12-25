extends SceneTree
## Plays the hand game at the stove from code and saves pictures of it (plan_kamna.md, part C, point 13): the door
## pulled ajar and open, the matchbox, a scratch, a broken match, the strike, the match burning down and going out,
## the paper catching under a match and going out again, the fire lit, the door pulled shut. Checks the rules of the
## hand game on the way; the look is judged by eye. Needs a window:
##
##   godot --path godot --resolution 1280x720 --script res://tests/stove_station_look.gd -- --out=<dir>
##
## Prints STOVE_STATION_OK <checks> checks, <pictures> pictures, or STOVE_STATION_FAIL with the problems.

const SIZE: Vector2i = Vector2i(1280, 720)
const WHO: int = 1

var _out: String = ""
var _room: ClubhouseRoom = null
var _state: ClubhouseState = null
var _station: StoveStation = null
var _audio: StoveAudio = null
var _camera: Camera3D = null
var _saved: int = 0
var _wanted: int = 0
var _checks: int = 0
var _problems: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	_room = ClubhouseRoom.new()
	root.add_child(_room)
	if _out.is_empty() or _room.data.is_empty() or _room.stove == null:
		print("STOVE_STATION_FAIL no --out folder, or the room has no stove parts")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = SIZE
	_state = ClubhouseState.new()
	_station = StoveStation.new()
	root.add_child(_station)
	_station.setup(_room, _state)
	_audio = StoveAudio.new()
	root.add_child(_audio)
	_audio.setup(_room, _state)
	_camera = Camera3D.new()
	_camera.near = 0.04
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()
	_camera.global_transform = _station.focus_view()
	_camera.fov = _station.focus_fov()
	_station.set_camera_override(_camera)
	var left: Array[bool] = [false]
	_station.done.connect(func() -> void: left[0] = true)
	# A dim room, as in the evening before the fire burns.
	_room.set_lamp_level(0.7)
	for light_id: String in ["neon", "arcade"]:
		_room.set_light_level(light_id, 0.0)
	await _seconds(0.4)
	_station.enter(WHO)
	await _seconds(0.2)
	await _shot("m01_at_the_door")
	_check(_station.hint() == StationTexts.STOVE_DOOR_OPEN, "the hint at the shut door is '%s'" % _station.hint())
	_check(_station.next_thing() == "door", "at the shut door the next thing is '%s', not the door" % _station.next_thing())

	# The door follows the hand: pulled part of the way it stays ajar, and the matches wait until it is open.
	var door_shut_at: Vector2 = _station.screen_point_of("door")
	await _pull_door(0.45)
	await _seconds(0.6)
	_check(_state.stove.door_open and absf(_room.stove.door_amount() - 0.45) < 0.05 and not _station.door_held(),
			"the door pulled 45 %% of the way stands at %.2f (open %s)" % [_room.stove.door_amount(), _state.stove.door_open])
	_check(not _station.box_ready() and _station.hint() == StationTexts.STOVE_DOOR_OPEN, "the matchbox came to a door that is only ajar")
	_check(int(_station.sounds_played.get(&"door_open", 0)) == 1 and int(_station.sounds_played.get(&"hinge", 0)) >= 1
			and int(_station.sounds_played.get(&"door_shut", 0)) == 0,
			"the door pulled ajar sounded: latch %d, hinge %d, clank %d" % [int(_station.sounds_played.get(&"door_open", 0)),
			int(_station.sounds_played.get(&"hinge", 0)), int(_station.sounds_played.get(&"door_shut", 0))])
	await _shot("m01b_door_ajar")
	# Pushed back to a finger's width and let go, it falls shut with its clank.
	await _pull_door(-0.38)
	await _seconds(0.6)
	_check(not _state.stove.door_open and _room.stove.door_amount() == 0.0 and int(_station.sounds_played.get(&"door_shut", 0)) == 1,
			"the door let go nearly shut did not fall shut (%.2f)" % _room.stove.door_amount())
	# A pull straight down opens it too, a push up shuts it.
	await _pull_door(0.45, 0.45, true)
	await _seconds(0.6)
	_check(_state.stove.door_open and absf(_room.stove.door_amount() - 0.45) < 0.05,
			"the door pulled down 45 %% of the way stands at %.2f" % _room.stove.door_amount())
	await _pull_door(-0.38, 0.45, true)
	await _seconds(0.6)
	_check(not _state.stove.door_open and _room.stove.door_amount() == 0.0, "the door pushed up did not fall shut (%.2f)" % _room.stove.door_amount())
	# A short quick pull let go at once: the door swings on by itself, further than the hand took it.
	await _pull_door(0.30, 0.10, false, 0.0)
	var let_go_at: float = _room.stove.door_amount()
	await _seconds(1.2)
	_check(let_go_at < 0.30 and _room.stove.door_amount() > let_go_at + 0.12 and _room.stove.door_amount() > 0.35,
			"a flicked door did not swing on (let go at %.2f, came to rest at %.2f)" % [let_go_at, _room.stove.door_amount()])
	await _shot("m01c_door_flicked")
	await _pull_door(1.0)
	_check(_state.stove.door_open and _room.stove.door_amount() > 0.97, "the door pulled all the way stands at %.2f" % _room.stove.door_amount())
	# The pull that opens goes to the side the open door stands on (towards its hinges).
	var door_open_at: Vector2 = _station.screen_point_of("door")
	_check(signf(door_open_at.x - door_shut_at.x) == signf(_station.door_pull().x) and absf(door_open_at.x - door_shut_at.x) > 200.0,
			"the door opens by a pull of %.0f px, but stands open %.0f px from where it was shut" % [_station.door_pull().x, door_open_at.x - door_shut_at.x])
	_check(_station.door_pull_down().y > 0.0, "a pull down does not open the door")
	await _seconds(1.0)
	_check(_station.box_ready(), "the matchbox did not come to the hand")
	await _shot("m02_matchbox_in_hand")

	# Three slow strokes: three scratches, the match breaks.
	for stroke: int in range(3):
		await _stroke(0.5, "m03_scratch" if stroke == 0 else "")
	_check(_station.matches_broken == 1 and _station.matches_lit == 0 and _station.match_state == StoveStation.MatchState.NONE,
			"three slow strokes did not break one match (broken %d, lit %d, tries %d)" % [_station.matches_broken, _station.matches_lit, _station.tries])
	_check(_station.hint() == "Sirka se zlomila, vezmi další", "after a broken match the hint is '%s'" % _station.hint())
	await _seconds(StoveStation.NOTICE_SEC + 0.1)

	# A fast stroke lights the match; left alone it burns down and goes out.
	await _stroke(0.04, "")
	_check(_station.match_state == StoveStation.MatchState.BURNING, "a fast stroke did not light the match")
	await _frames(2)
	await _shot("m04_strike_flash")
	await _seconds(0.5)
	await _shot("m05_match_burning")
	_station.move_pointer_to(_station.screen_point_of("aside"))
	await _seconds(1.2)
	await _shot("m06_match_in_the_opening")
	_check(not _station.at_paper() and not _state.stove_lit, "the match away from the paper counts as at the paper")
	var early: float = _station.match_burnt()
	await _seconds(3.0)
	_check(_station.match_burnt() > early + 0.15 and _station.match_burnt() > 0.35,
			"the match does not burn down (burnt %.2f after 2 s, %.2f after 5 s)" % [early, _station.match_burnt()])
	await _shot("m06b_match_burnt_down")
	await _seconds(StoveStation.MATCH_BURN_SEC - 3.0)
	_check(_station.match_state == StoveStation.MatchState.NONE and not _state.stove_lit, "the match did not go out by itself")

	# The next match, held to the paper for half the time and taken away: the paper smoulders and goes out again.
	await _seconds(StoveStation.NOTICE_SEC + 0.1)
	await _stroke(0.04, "")
	_station.move_pointer_to(_station.screen_point_of("paper"))
	await _seconds(0.5)
	_check(_station.at_paper(), "the match brought to the paper is not at the paper")
	await _seconds(StoveFire.PAPER_TAKE_SEC * 0.5)
	_check(not _state.stove_lit and _state.stove.paper_catch > 0.35 and _state.stove.paper_catch < 0.9,
			"after half the time at the paper it has caught %.2f (lit %s)" % [_state.stove.paper_catch, _state.stove_lit])
	_check(_station.hint() == "Drž sirku u papíru, než chytne", "with the paper catching the hint is '%s'" % _station.hint())
	await _shot("m07_paper_catching")
	_station.move_pointer_to(_station.screen_point_of("aside"))
	await _seconds(StoveFire.PAPER_FORGET_SEC + 0.5)
	_check(not _state.stove_lit and _state.stove.paper_catch == 0.0, "the paper did not go out after the match was taken away (%.2f)" % _state.stove.paper_catch)
	await _shot("m07b_paper_went_out")
	var gone_by: int = Time.get_ticks_msec() + int((StoveStation.MATCH_BURN_SEC + 1.0) * 1000.0)
	while _station.match_state != StoveStation.MatchState.NONE and Time.get_ticks_msec() < gone_by:
		await _frame()

	# A third match, held until the paper burns by itself; the match stays in the hand and burns on.
	await _seconds(StoveStation.NOTICE_SEC + 0.1)
	await _stroke(0.04, "")
	_station.move_pointer_to(_station.screen_point_of("paper"))
	await _seconds(0.5 + StoveFire.PAPER_TAKE_SEC + 0.3)
	_check(_state.stove_lit, "the match held at the paper did not light the fire")
	_check(_station.match_state == StoveStation.MatchState.BURNING, "the match is gone from the hand as soon as the paper burns")
	await _frames(6)
	await _shot("m08_paper_catches")
	await _seconds(2.0)
	await _shot("m09_fire_catching")
	_check(_station.hint() == StationTexts.STOVE_DOOR_SHUT, "with the fire lit the hint is '%s'" % _station.hint())
	_check(_station.next_thing() == "door", "with the fire lit the next thing is '%s', not the door" % _station.next_thing())
	await _pull_door(-1.0)
	_check(_station.match_state == StoveStation.MatchState.NONE, "the hand took the door with the match still burning in it")
	_check(not _state.stove.door_open, "the door pulled shut is not shut (%.2f)" % _room.stove.door_amount())
	await _seconds(1.6)
	_check(left[0], "the station did not say it is done after the door was shut on the fire")
	await _shot("m10_door_shut")
	_check(_audio.share(&"catching") > 0.3 and _audio.share(&"burning") < 0.05,
			"the young fire does not sound like one (catching %.2f, burning %.2f)" % [_audio.share(&"catching"), _audio.share(&"burning")])

	# The fire's sound by stage: full fire with pops, then coals.
	_advance(StoveFire.CATCH_SEC / StoveFire.CATCH_OPEN_DOOR + StoveFire.RISE_SEC + 5.0)
	await _seconds(9.0)
	_check(_audio.share(&"burning") > 0.6 and _audio.share(&"catching") < 0.05,
			"the full fire does not sound like one (burning %.2f, catching %.2f)" % [_audio.share(&"burning"), _audio.share(&"catching")])
	_check(int(_audio.sounds_played.get(&"pop", 0)) >= 2, "the burning wood popped %d times in 9 s" % int(_audio.sounds_played.get(&"pop", 0)))
	_advance(_state.stove.fuel_sec() + 5.0)
	await _seconds(1.8)
	_check(_state.stove.stage == StoveFire.Stage.EMBERS, "the fire did not burn down to coals (stage %d)" % _state.stove.stage)
	_check(_audio.share(&"embers") > 0.3 and _audio.share(&"burning") < 0.05,
			"the coals do not sound like coals (embers %.2f, burning %.2f)" % [_audio.share(&"embers"), _audio.share(&"burning")])
	await _shot("m11_embers")

	# Feeding the coals by hand: the piece comes to the door, a click lays it in, sparks fly, the door is shut.
	var piece_mesh: String = ""
	for definition: Dictionary in _room.prop_definitions():
		if String(definition["kind"]) == ClubhouseState.KIND_LOG:
			piece_mesh = _room.prop_mesh_names(definition)[0]
			break
	_state.register_prop("log_test", ClubhouseState.KIND_LOG)
	_check(not piece_mesh.is_empty() and _state.request_pick_up(WHO, "log_test"), "no piece of wood to carry to the stove")
	left[0] = false
	_station.enter(WHO, piece_mesh)
	_check(_station.feeding() and _station.hint().is_empty(), "with a piece at the shut door the hint is '%s'" % _station.hint())
	# No click and no pull: the door opens by itself and the piece goes in (play test with Eda, F7a).
	await _click("door")
	_check(not _station.door_held(), "with a piece in the hands the door was taken by a click")
	await _seconds(StoveStation.FEED_DOOR_SEC * 0.5)
	await _shot("m12_piece_in_hand")
	_check(_state.stove.door_open and _state.stove.piece_count() == 0, "the door did not start to open by itself for the piece")
	await _seconds(StoveStation.FEED_DOOR_SEC + StoveStation.LAY_SEC)
	_check(_state.stove.piece_count() == 1 and _station.pieces_laid == 1 and not _station.feeding() and _state.held_prop(WHO).is_empty(),
			"the piece was not laid in (pieces %d, laid %d)" % [_state.stove.piece_count(), _station.pieces_laid])
	_check(int(_audio.sounds_played.get(&"wood", 0)) == 1, "the wood landing was heard %d times" % int(_audio.sounds_played.get(&"wood", 0)))
	await _frames(4)
	await _shot("m13_piece_lands")
	await _seconds(StoveFire.PIECE_CATCH_EMBERS_SEC + 1.5)
	_check(_state.stove_lit, "the piece laid on the coals did not catch")
	await _shot("m14_piece_caught")
	_check(left[0] and not _state.stove.door_open, "after feeding the door did not shut by itself or the station did not say it is done (done %s, door open %s)" % [left[0], _state.stove.door_open])
	_advance(_state.stove.fuel_sec() + StoveFire.EMBERS_SEC + 10.0)
	await _seconds(1.8)
	_check(_audio.share(&"burning") + _audio.share(&"embers") + _audio.share(&"catching") < 0.02, "a cold stove still sounds")
	for sound: StringName in [&"door_open", &"hinge", &"rattle", &"scratch", &"strike", &"match_out", &"paper_catch", &"door_shut"]:
		_check(int(_station.sounds_played.get(sound, 0)) >= 1, "the sound '%s' was not played" % sound)
	_check(int(_station.sounds_played.get(&"scratch", 0)) == 3, "scratches heard: %d, not 3" % int(_station.sounds_played.get(&"scratch", 0)))
	_check(_saved == _wanted, "%d of %d pictures saved" % [_saved, _wanted])
	if _problems.is_empty():
		print("STOVE_STATION_OK %d checks, %d pictures" % [_checks, _saved])
	else:
		print("STOVE_STATION_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


## Runs the fire for `seconds` without drawing.
func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_state.tick(minf(0.25, left))
		left -= 0.25


func _check(ok: bool, problem: String) -> void:
	_checks += 1
	if not ok:
		_problems.append(problem)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await _frame()


## One frame of the game: the state's clock, the fire's look and its light in the room.
func _frame() -> void:
	await process_frame
	_state.tick(1.0 / 60.0)
	_room.stove.show_fire(_state.stove)
	var light: Dictionary = StoveView.room_light(_state.stove)
	_room.set_fire_tone(light["tint"], float(light["flicker"]), float(light["pace"]))
	_room.set_fire_level(float(light["level"]))


func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await _frame()


func _button(pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	_station.mouse_button(event)


func _click(target: String) -> void:
	_station.move_pointer_to(_station.screen_point_of(target))
	await _frames(2)
	_button(true)
	await _frames(2)
	_button(false)
	await _frames(2)


## Takes the door and pulls it by `share` of its whole swing (negative = towards shut) in `seconds`, sideways or
## straight `down`, waits `hold` seconds for the door to come after the hand, and lets go.
func _pull_door(share: float, seconds: float = 0.45, down: bool = false, hold: float = 0.35) -> void:
	var from: Vector2 = _station.screen_point_of("door")
	_station.move_pointer_to(from)
	await _frames(2)
	_button(true)
	_check(_station.door_held(), "a press on the door did not take it")
	var travel: Vector2 = (_station.door_pull_down() if down else _station.door_pull()) * share
	var began: int = Time.get_ticks_msec()
	var done: float = 0.0
	while done < 1.0:
		await _frame()
		done = clampf(float(Time.get_ticks_msec() - began) / (seconds * 1000.0), 0.0, 1.0)
		_station.move_pointer_to(from + travel * done)
	if hold > 0.0:
		await _seconds(hold)
	_button(false)
	await _frames(2)


## A stroke along the matchbox's striking side that takes `seconds`; `shot` names a picture taken near its end.
func _stroke(seconds: float, shot: String) -> void:
	var from: Vector2 = _station.screen_point_of("box")
	var to: Vector2 = _station.screen_point_of("box_end")
	_station.move_pointer_to(from)
	await _frames(2)
	_button(true)
	var began: int = Time.get_ticks_msec()
	var share: float = 0.0
	var taken: bool = shot.is_empty()
	while share < 1.0:
		await _frame()
		share = clampf(float(Time.get_ticks_msec() - began) / (seconds * 1000.0), 0.0, 1.0)
		_station.move_pointer_to(from.lerp(to, share))
		if not taken and share > 0.9:
			taken = true
			await _frame()
			await _shot(shot)
	_button(false)
	await _frames(2)


func _shot(shot_name: String) -> void:
	_wanted += 1
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if image.save_png(_out.path_join("%s.png" % shot_name)) == OK:
		_saved += 1
