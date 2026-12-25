extends SceneTree
## Test of the stove's rules (`StoveFire`, plan_kamna.md part B), without any scene:
## the laid fire, lighting, catching (slower with the door open), burning down, coals, feeding on a fire and on
## coals, a cold stove, laying the fire again, the limit of three pieces, the levels the light and the friends read.
##
##   godot --headless --path godot --script res://tests/stove_logic_test.gd
##
## Prints STOVE_LOGIC_OK <checks>, or STOVE_LOGIC_FAIL with what failed, and exits with 1.

const STEP: float = 0.25

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _events: Array[StringName] = []


func _initialize() -> void:
	_test_laid()
	_test_catching()
	_test_burning_down()
	_test_feeding()
	_test_cold_and_prepare()
	_test_state()
	_test_climate()
	if _failures.is_empty():
		print("STOVE_LOGIC_OK %d checks" % _checks)
		quit(0)
	else:
		print("STOVE_LOGIC_FAIL %d of %d checks:" % [_failures.size(), _checks])
		for failure: String in _failures:
			print("  " + failure)
		quit(1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _fire() -> StoveFire:
	var fire: StoveFire = StoveFire.new()
	_events.clear()
	fire.event.connect(func(id: StringName) -> void: _events.append(id))
	return fire


## Runs the fire for `seconds`. Returns the highest fire level seen.
func _run(fire: StoveFire, seconds: float) -> float:
	var top: float = 0.0
	var left: float = seconds
	while left > 0.0001:
		var step: float = minf(STEP, left)
		fire.tick(step)
		top = maxf(top, fire.fire_level())
		left -= step
	return top


func _test_laid() -> void:
	var fire: StoveFire = _fire()
	_check(fire.stage == StoveFire.Stage.LAID, "a new stove is not laid")
	_check(fire.piece_count() == 2 and fire.piece(0)["present"] and fire.piece(1)["present"] and not fire.piece(2)["present"],
			"the laid fire is not pieces A and B")
	_check(fire.has_kindling() and fire.paper_burnt() == 0.0, "the laid fire has no fresh paper and kindling")
	_check(fire.fire_level() == 0.0 and fire.ember_level() == 0.0 and fire.heat() == 0.0 and not fire.is_lit(), "the laid fire gives light or warmth")
	_check(is_equal_approx(fire.fuel_sec(), 2.0 * StoveFire.PIECE_BURN_SEC), "the laid wood is not two pieces' worth")
	_run(fire, 600.0)
	_check(fire.stage == StoveFire.Stage.LAID and fire.fire_level() == 0.0, "the laid fire changed by itself")
	_check(not fire.can_prepare(), "a laid fire can be laid again")
	var empty: StoveFire = StoveFire.new(false)
	_check(empty.stage == StoveFire.Stage.COLD and empty.piece_count() == 0 and not empty.can_light(), "an empty stove is not cold and empty")


func _test_catching() -> void:
	var fire: StoveFire = _fire()
	_check(fire.can_light() and fire.light(), "the laid fire cannot be lit")
	_check(fire.stage == StoveFire.Stage.CATCHING and fire.is_lit() and _events == [&"lit"], "lighting did not start the catching")
	_check(not fire.light(), "a burning fire can be lit again")
	_run(fire, StoveFire.CATCH_SEC * 0.5)
	_check(fire.stage == StoveFire.Stage.CATCHING, "the wood caught in half the time")
	_check(fire.fire_level() > 0.05 and fire.fire_level() <= StoveFire.CATCHING_LEVEL + 0.001, "the young fire's level is %.2f" % fire.fire_level())
	_check(fire.paper_burnt() >= 1.0 and fire.kindling_burnt() > 0.4 and fire.kindling_burnt() < 1.0, "paper %.2f, kindling %.2f half way" % [fire.paper_burnt(), fire.kindling_burnt()])
	_check(not fire.piece(0)["lit"], "the wood burns before the kindling has burnt")
	_run(fire, StoveFire.CATCH_SEC * 0.5 + STEP)
	_check(fire.stage == StoveFire.Stage.BURNING and _events.has(&"caught"), "the wood did not catch after CATCH_SEC")
	_check(fire.piece(0)["lit"] and fire.piece(1)["lit"] and not fire.has_kindling() and fire.coals, "after catching the pieces do not burn")
	# With the door open it takes longer.
	var open: StoveFire = _fire()
	open.set_door(true)
	open.light()
	_run(open, StoveFire.CATCH_SEC + STEP)
	_check(open.stage == StoveFire.Stage.CATCHING, "with the door open the wood caught as fast as with it shut")
	_run(open, StoveFire.CATCH_SEC / StoveFire.CATCH_OPEN_DOOR - StoveFire.CATCH_SEC + STEP)
	_check(open.stage == StoveFire.Stage.BURNING, "with the door open the wood never caught")
	_check(_events.has(&"door_open"), "opening the door is not an event")
	# Paper and kindling alone: a short glow, then cold.
	var bare: StoveFire = _fire()
	bare.make_cold()
	bare.prepare()
	_check(bare.stage == StoveFire.Stage.LAID and bare.piece_count() == 0 and not bare.coals, "a cold stove laid again is not a laid fire without wood")
	bare.light()
	_run(bare, StoveFire.CATCH_SEC + STEP)
	_check(bare.stage == StoveFire.Stage.EMBERS and bare.ember_level() > 0.0, "kindling without wood leaves no coals")
	_run(bare, StoveFire.EMBERS_KINDLING_SEC + STEP)
	_check(bare.stage == StoveFire.Stage.COLD, "the coals of kindling alone last longer than EMBERS_KINDLING_SEC")


func _test_burning_down() -> void:
	var fire: StoveFire = _fire()
	fire.light()
	_run(fire, StoveFire.CATCH_SEC + STEP)
	var top: float = _run(fire, StoveFire.RISE_SEC + 1.0)
	_check(top > 0.98 and fire.heat() > 0.98, "the fire does not reach its full height (%.2f)" % top)
	_check(fire.ember_level() > 0.0, "a burning fire has no coals under it")
	# Two pieces burn together for twice a piece's time.
	var total: float = 2.0 * StoveFire.PIECE_BURN_SEC
	_run(fire, total * 0.5 - StoveFire.RISE_SEC - 1.0)
	_check(fire.stage == StoveFire.Stage.BURNING and fire.piece_count() == 2, "half way the two pieces are not both there")
	_check(absf(float(fire.piece(0)["burnt"]) - 0.5) < 0.02 and absf(float(fire.piece(1)["burnt"]) - 0.5) < 0.02, "half way the pieces are not half burnt")
	_check(fire.fire_level() > 0.98, "half way the fire is not full")
	_run(fire, total * 0.5 - 20.0)
	_check(fire.stage == StoveFire.Stage.BURNING and fire.fire_level() < 0.6 and fire.fire_level() > 0.0, "20 s before the end the fire does not sink (%.2f)" % fire.fire_level())
	_run(fire, 20.0 + 2.0 * STEP)
	_check(fire.stage == StoveFire.Stage.EMBERS and _events.has(&"embers"), "the fire did not go to coals after its wood")
	_check(fire.piece_count() == 0 and fire.fire_level() == 0.0 and not fire.is_lit(), "coals still have wood or flames")
	_check(fire.ember_level() > 0.9, "fresh coals do not glow (%.2f)" % fire.ember_level())
	_check(absf(fire.heat() - StoveFire.EMBER_HEAT * fire.ember_level()) < 0.001 and fire.heat() > 0.3, "fresh coals are not warm (%.2f)" % fire.heat())
	var before: float = fire.ember_level()
	_run(fire, StoveFire.EMBERS_SEC * 0.5)
	_check(fire.stage == StoveFire.Stage.EMBERS and fire.ember_level() < before and fire.ember_level() > 0.3, "the coals do not fade slowly (%.2f)" % fire.ember_level())
	_run(fire, StoveFire.EMBERS_SEC * 0.5 + STEP)
	_check(fire.stage == StoveFire.Stage.COLD and _events.has(&"cold"), "the coals did not go cold after EMBERS_SEC")
	_check(fire.ember_level() == 0.0 and fire.heat() == 0.0 and fire.coals, "a cold stove glows, or its dead coals are gone")


func _test_feeding() -> void:
	# On a burning fire: the third piece goes across (slot C), a fourth does not fit.
	var fire: StoveFire = _fire()
	fire.light()
	_run(fire, StoveFire.CATCH_SEC + 10.0)
	_check(is_equal_approx(fire.power(), 1.0) and absf(fire.output() - fire.heat()) < 0.001, "the fire as laid (two pieces) does not burn at power 1")
	_check(fire.can_add_piece() and fire.free_slot() == 2 and fire.add_piece() == 2, "the third piece does not go to slot C")
	_check(not fire.piece(2)["lit"] and float(fire.piece(2)["catching"]) > 0.9, "a piece laid on the fire burns at once")
	_run(fire, StoveFire.PIECE_CATCH_FIRE_SEC + STEP)
	_check(fire.piece(2)["lit"] and _events.has(&"piece_caught"), "a piece laid on the fire did not catch")
	# Three pieces burn 1.3 times as hard: hotter, and the wood lasts 3 / 1.3 pieces' time instead of 3.
	_check(is_equal_approx(fire.power(), 1.3) and fire.output() > 1.25 and fire.heat() <= 1.0, "three burning pieces do not burn harder than two (power %.2f, output %.2f)" % [fire.power(), fire.output()])
	var lasts: float = fire.fuel_sec() / 1.3
	_run(fire, lasts - 40.0)
	_check(fire.stage == StoveFire.Stage.BURNING, "three pieces burnt down too soon")
	_run(fire, 80.0)
	_check(fire.stage == StoveFire.Stage.EMBERS, "three pieces burn longer than their wood at power 1.3 lasts")
	# Five pieces fit: C across A and B, D and E on top; a sixth does not. Full, the fire burns twice as hard.
	var full: StoveFire = _fire()
	full.light()
	_run(full, StoveFire.CATCH_SEC + 10.0)
	_check(full.add_piece() == 2 and full.add_piece() == 3 and full.add_piece() == 4, "the fourth and the fifth piece do not go to slots D and E")
	_check(not full.can_add_piece() and full.add_piece() == -1 and full.piece_count() == 5, "a sixth piece fits")
	_run(full, StoveFire.PIECE_CATCH_FIRE_SEC + STEP)
	_check(is_equal_approx(full.power(), 2.0) and full.output() > 1.9, "a full firebox does not burn twice as hard (power %.2f, output %.2f)" % [full.power(), full.output()])
	_check(is_equal_approx(StoveFire.POWER[4], 1.6) and StoveFire.POWER[3] < RoomClimate.HOT_AT and StoveFire.POWER[4] > RoomClimate.HOT_AT,
			"three pieces must stay under the heat that is too much, four must go over it")
	lasts = full.fuel_sec() / 2.0
	_run(full, lasts - 60.0)
	_check(full.stage == StoveFire.Stage.BURNING and full.piece_count() >= 3, "a full firebox burnt down too soon")
	_run(full, 240.0)
	_check(full.stage == StoveFire.Stage.EMBERS, "a full firebox burns longer than its wood lasts")
	# On coals: the piece smokes, then burns, and the fire rises again.
	_run(fire, 60.0)
	_events.clear()
	_check(fire.add_piece() == 0, "a piece laid on coals does not go to slot A")
	_check(fire.stage == StoveFire.Stage.EMBERS and fire.fire_level() == 0.0, "a piece laid on coals burns at once")
	_run(fire, StoveFire.PIECE_CATCH_EMBERS_SEC * 0.5)
	_check(fire.stage == StoveFire.Stage.EMBERS and float(fire.piece(0)["catching"]) > 0.3, "a piece on coals caught in half the time")
	_run(fire, StoveFire.PIECE_CATCH_EMBERS_SEC * 0.5 + STEP)
	_check(fire.stage == StoveFire.Stage.BURNING and _events == [&"piece_added", &"piece_caught"], "a piece on coals did not catch: %s" % str(_events))
	var top: float = _run(fire, StoveFire.RISE_SEC + 1.0)
	_check(top > 0.98, "the fire fed on coals does not rise to full (%.2f)" % top)
	_run(fire, StoveFire.PIECE_BURN_SEC)
	_check(fire.stage == StoveFire.Stage.EMBERS, "one piece burns longer than PIECE_BURN_SEC")
	# A piece laid on coals keeps them from going cold while it waits, and two pieces go to A and B.
	fire.add_piece()
	_check(fire.add_piece() == 1, "the second piece on coals does not go to slot B")


func _test_cold_and_prepare() -> void:
	var fire: StoveFire = _fire()
	fire.make_cold()
	_check(fire.stage == StoveFire.Stage.COLD and not fire.can_light() and not fire.light(), "a cold stove can be lit without a laid fire")
	_check(fire.add_piece() == 0, "wood cannot be laid into a cold stove")
	_run(fire, 120.0)
	_check(fire.stage == StoveFire.Stage.COLD and not fire.piece(0)["lit"] and fire.fire_level() == 0.0, "wood burns in a cold stove")
	_check(fire.can_prepare() and fire.prepare() and _events.has(&"prepared"), "a cold stove cannot be laid again")
	_check(fire.stage == StoveFire.Stage.LAID and fire.has_kindling() and fire.paper_burnt() == 0.0 and fire.piece_count() == 1,
			"the fire laid again is not fresh paper with the wood that lay there")
	_check(fire.light(), "the fire laid again cannot be lit")
	_run(fire, StoveFire.CATCH_SEC + STEP)
	_check(fire.stage == StoveFire.Stage.BURNING and fire.piece(0)["lit"], "the fire laid again does not burn")
	# Snapshot and restore put everything back.
	var saved: Dictionary = fire.snapshot()
	var level: float = fire.fire_level()
	fire.make_cold()
	fire.restore(saved)
	_check(fire.stage == StoveFire.Stage.BURNING and is_equal_approx(fire.fire_level(), level) and fire.piece_count() == 1, "restore does not bring the fire back")


## Runs the room's climate for `seconds` with a steady stove and door.
func _air(climate: RoomClimate, seconds: float, output: float, door: float = 0.0, left_open: bool = false) -> void:
	var left: float = seconds
	while left > 0.0001:
		climate.tick(minf(STEP, left), output, door, left_open)
		left -= STEP


## The room's temperature (`RoomClimate`): it follows the stove with a delay, too much wood makes it too hot, the
## open door cools it, a door left open in a room that is not warm is a draught.
func _test_climate() -> void:
	_check(is_equal_approx(RoomClimate.goal(1.0, 0.0), 1.0) and is_equal_approx(RoomClimate.goal(1.6, 1.0), 1.6 * RoomClimate.DOOR_KEEPS)
			and RoomClimate.goal(-1.0, 0.0) == 0.0, "the temperature does not head for the stove's output, less with the door open")
	var climate: RoomClimate = RoomClimate.new()
	var told: Array[String] = []
	climate.got_hot.connect(func() -> void: told.append("hot"))
	climate.cooled_down.connect(func() -> void: told.append("cooled"))
	_check(climate.temp == 0.0 and climate.warmth() == 0.0 and not climate.hot, "a new room is not cold")
	# The fire as laid: warm in about a minute, never too hot.
	_air(climate, 20.0, 1.0)
	_check(climate.temp > 0.3 and climate.temp < 0.6, "the room warms too fast or too slowly (%.2f after 20 s)" % climate.temp)
	_air(climate, 60.0, 1.0)
	_check(climate.temp > 0.85 and climate.warmth() > 0.85, "the room is not warm 80 s after a full fire (%.2f)" % climate.temp)
	_air(climate, 600.0, 1.3)
	_check(not climate.hot and told.is_empty() and climate.temp < RoomClimate.HOT_AT and is_equal_approx(climate.warmth(), 1.0),
			"three burning pieces make the room too hot (%.2f)" % climate.temp)
	# Four pieces: too hot within a minute, and it stays so.
	climate.settle(1.0)
	_air(climate, 20.0, 1.6)
	_check(not climate.hot, "four pieces make the room too hot within 20 s (%.2f)" % climate.temp)
	_air(climate, 40.0, 1.6)
	_check(climate.hot and told == ["hot"], "four pieces do not make the room too hot within a minute (%.2f, told %s)" % [climate.temp, told])
	_air(climate, 300.0, 1.6)
	_check(climate.hot and told == ["hot"] and climate.temp > 1.55, "the room does not stay hot, or says so twice (%s)" % [told])
	# The open door: fine again within half a minute; with the door open the full fire is bearable.
	_air(climate, 8.0, 1.6, 1.0, true)
	_check(climate.hot, "the open door cools the room in 8 s (%.2f)" % climate.temp)
	_air(climate, 22.0, 1.6, 1.0, true)
	_check(not climate.hot and told == ["hot", "cooled"], "the open door does not cool the room within half a minute (%.2f, told %s)" % [climate.temp, told])
	_air(climate, 300.0, 1.6, 1.0, true)
	_check(absf(climate.temp - 0.8) < 0.01 and not climate.is_draughty(), "four pieces with the door open do not settle at a bearable 0.8 (%.2f)" % climate.temp)
	_air(climate, 300.0, 2.0, 1.0, true)
	_check(absf(climate.temp - 1.0) < 0.01 and not climate.hot, "a full firebox with the door open is still too hot (%.2f)" % climate.temp)
	# The door shut again on four pieces: too hot again.
	_air(climate, 90.0, 1.6)
	_check(climate.hot and told == ["hot", "cooled", "hot"], "shutting the door on four pieces does not bring the heat back (%s)" % [told])
	# A draught: the door left open in a room that is not warm, after a while; a door that only swings is none.
	climate.settle(1.0)
	_check(not climate.hot and told.size() == 3, "settling tells somebody")
	_air(climate, RoomClimate.DRAUGHT_AFTER_SEC - 1.0, 1.0, 1.0, true)
	_check(not climate.is_draughty(), "a draught before the door stood open long enough")
	_air(climate, 2.0, 1.0, 1.0, true)
	_check(climate.is_draughty() and climate.temp < RoomClimate.DRAUGHT_AT, "the door left open on the fire as laid is no draught (%.2f)" % climate.temp)
	_air(climate, 1.0, 1.0, 0.0, false)
	_check(not climate.is_draughty(), "the draught goes on after the door is shut")
	_air(climate, 60.0, 0.0, 1.0, false)
	_check(not climate.is_draughty(), "a door that swings for a friend counts as left open")
	# The room cools slowly when the fire dies.
	climate.settle(1.0)
	_air(climate, 60.0, 0.0)
	_check(climate.temp > 0.4 and climate.temp < 0.6, "the room does not cool slowly by a dead stove (%.2f after a minute)" % climate.temp)


## The game's state passes the rules on: props of kind "log" feed the stove, the old names still answer.
func _test_state() -> void:
	var state: ClubhouseState = ClubhouseState.new(true)
	var changes: Array[int] = [0]
	var seen: Array[StringName] = []
	state.stove_changed.connect(func() -> void: changes[0] += 1)
	state.stove_event.connect(func(id: StringName) -> void: seen.append(id))
	_check(state.stove.stage == StoveFire.Stage.LAID and not state.stove_lit and state.stove_logs() == 2 and state.stove_heat() == 0.0,
			"an evening does not start with a laid, cold stove")
	_check(state.can_light_stove() and not state.can_prepare_stove(), "the laid stove cannot be lit, or can be laid")
	state.register_prop("log_1", ClubhouseState.KIND_LOG)
	state.register_prop("card_game", ClubhouseState.KIND_CARD_BOX)
	_check(not state.can_add_log(1), "wood can be laid without holding any")
	state.request_pick_up(1, "card_game")
	_check(not state.can_add_log(1), "a card box can be laid into the stove")
	state.request_release(1, ClubhouseState.RELEASE_PUT)
	state.request_pick_up(1, "log_1")
	_check(state.can_add_log(1) and state.request_add_log(1), "a carried piece cannot be laid in")
	_check(state.stove_logs() == 3 and not state.prop_exists("log_1") and state.held_prop(1).is_empty(), "the laid piece is still a prop")
	# A match at the paper: the paper catches little by little, forgets a match taken away too soon, and burns
	# by itself only after the whole PAPER_TAKE_SEC.
	var held: float = 0.0
	while held < StoveFire.PAPER_TAKE_SEC * 0.5:
		_check(not state.request_hold_match(1, STEP), "half the time at the paper already lit the fire")
		state.tick(STEP)
		held += STEP
	_check(not state.stove_lit and state.stove.paper_catch > 0.4 and state.stove.paper_catch < 0.6 and state.fire_level() == 0.0,
			"a match held half the time: the paper has caught %.2f, lit %s" % [state.stove.paper_catch, state.stove_lit])
	var away: float = 0.0
	while away < StoveFire.PAPER_FORGET_SEC + 2.0 * STEP:
		state.tick(STEP)
		away += STEP
	_check(state.stove.paper_catch == 0.0 and not state.stove_lit, "the paper did not forget the match taken away (%.2f)" % state.stove.paper_catch)
	held = 0.0
	var lit_at: float = -1.0
	while held < StoveFire.PAPER_TAKE_SEC + 1.0 and lit_at < 0.0:
		if state.request_hold_match(1, STEP):
			lit_at = held + STEP
		state.tick(STEP)
		held += STEP
	_check(absf(lit_at - StoveFire.PAPER_TAKE_SEC) <= 2.0 * STEP and state.stove_lit and seen.has(&"lit") and changes[0] >= 2,
			"a match held at the paper lit the fire after %.2f s, not %.2f" % [lit_at, StoveFire.PAPER_TAKE_SEC])
	_check(not state.request_hold_match(1, STEP) and not state.request_light_stove(1), "a burning fire can be lit again")
	state.request_stove_door(1, true)
	_check(state.stove.door_open and seen.has(&"door_open"), "the door does not open through the state")
	var left: float = StoveFire.CATCH_SEC / StoveFire.CATCH_OPEN_DOOR + 6.0
	while left > 0.0:
		state.tick(STEP)
		left -= STEP
	_check(state.fire_level() > 0.98 and state.stove_heat() > 0.98, "the state's fire does not burn fully (%.2f)" % state.fire_level())
