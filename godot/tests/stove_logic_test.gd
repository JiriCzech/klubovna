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
	_check(fire.can_add_piece() and fire.free_slot() == 2 and fire.add_piece() == 2, "the third piece does not go to slot C")
	_check(not fire.can_add_piece() and fire.add_piece() == -1 and fire.piece_count() == 3, "a fourth piece fits")
	_check(not fire.piece(2)["lit"] and float(fire.piece(2)["catching"]) > 0.9, "a piece laid on the fire burns at once")
	_run(fire, StoveFire.PIECE_CATCH_FIRE_SEC + STEP)
	_check(fire.piece(2)["lit"] and _events.has(&"piece_caught"), "a piece laid on the fire did not catch")
	# Three pieces: the fire lasts three pieces' time in all.
	_run(fire, 3.0 * StoveFire.PIECE_BURN_SEC - 10.0 - StoveFire.PIECE_CATCH_FIRE_SEC - 30.0)
	_check(fire.stage == StoveFire.Stage.BURNING, "three pieces burnt down too soon")
	_run(fire, 45.0)
	_check(fire.stage == StoveFire.Stage.EMBERS, "three pieces burn longer than three pieces' time")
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
