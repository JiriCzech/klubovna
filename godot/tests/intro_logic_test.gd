extends SceneTree
## Logic test of the arrival intro and what it stands on (plan_flow_vecera, block 2):
## - `ArrivalIntro`: the order of its states, the durations, the events that fire once, the skip from every state;
## - `HoldSkip`: the ring fills while Space is held, fires once when full, empties and hides when let go;
## - `ClubhouseState`: the dark start, the wall switch as a command, the neon on its rocker;
## - the clubhouse scene itself started in `EveningStart.Mode.ARRIVAL` (and in the default mode): every light off
##   (the neon too), the door shut, the stove cold, the player just inside the doorway facing in, the objective line.
##
##   godot --headless --path godot --script res://tests/intro_logic_test.gd
##
## Prints INTRO_LOGIC_OK <checks> or INTRO_LOGIC_FAIL with the failed checks; exit code 0 or 1.

const STEP: float = 0.05
const EXPECTED_ORDER: Array[ArrivalIntro.State] = [
	ArrivalIntro.State.FADE_ITEMS, ArrivalIntro.State.WALK, ArrivalIntro.State.DOOR, ArrivalIntro.State.INSIDE,
	ArrivalIntro.State.LIGHT, ArrivalIntro.State.FIRST_PERSON, ArrivalIntro.State.CONTROL,
]
const SKIP_EVENTS: Array[StringName] = [&"door_shut", &"lights_on", &"neon_on"]

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	_test_intro_order()
	_test_intro_durations()
	_test_intro_events()
	_test_intro_skip()
	_test_intro_edges()
	_test_hold_skip()
	_test_state_dark_start()
	_test_state_neon_on_switch()
	_test_state_curtains()
	_test_evening_start_mode()
	_test_objective_line()
	_run.call_deferred()


func _run() -> void:
	await _test_game_scene()
	if _failures.is_empty():
		print("INTRO_LOGIC_OK %d checks" % _checks)
	else:
		print("INTRO_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


# --------------------------------------------------------------------------------------------
# ArrivalIntro
# --------------------------------------------------------------------------------------------

## An intro with its signals recorded: {changes: [[from, to]], events: [[id, skipped]]}.
func _recorded(intro: ArrivalIntro) -> Dictionary:
	var seen: Dictionary = {"changes": [], "events": []}
	intro.state_changed.connect(func(from: ArrivalIntro.State, to: ArrivalIntro.State) -> void: (seen["changes"] as Array).append([from, to]))
	intro.event_fired.connect(func(event: StringName, skipped: bool) -> void: (seen["events"] as Array).append([event, skipped]))
	return seen


func _event_ids(seen: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry: Array in seen["events"]:
		ids.append(entry[0])
	return ids


## Starts an intro and runs it into the middle of `state_id`.
func _intro_in_middle_of(state_id: ArrivalIntro.State) -> ArrivalIntro:
	var intro: ArrivalIntro = ArrivalIntro.new()
	intro.start()
	for state_before: ArrivalIntro.State in ArrivalIntro.ORDER:
		if state_before == state_id:
			break
		if state_before != ArrivalIntro.State.MENU:
			intro.advance(intro.duration_of(state_before))
	intro.advance(intro.duration_of(state_id) * 0.5)
	return intro


func _test_intro_order() -> void:
	var intro: ArrivalIntro = ArrivalIntro.new()
	var seen: Dictionary = _recorded(intro)
	_check(intro.state() == ArrivalIntro.State.MENU and not intro.is_running() and not intro.is_done(), "a new intro is not in MENU")
	intro.advance(5.0)
	_check(intro.state() == ArrivalIntro.State.MENU and intro.elapsed() == 0.0, "the intro ran before start()")
	_check(intro.state_progress() == 0.0, "MENU has progress")
	_check(intro.start() and intro.state() == ArrivalIntro.State.FADE_ITEMS, "start() did not leave MENU for FADE_ITEMS")
	_check(not intro.start(), "start() worked twice")
	var steps: int = 0
	while intro.is_running() and steps < 2000:
		intro.advance(STEP)
		steps += 1
	_check(intro.state() == ArrivalIntro.State.CONTROL and intro.is_done(), "the intro did not end in CONTROL (%s)" % ArrivalIntro.state_name(intro.state()))
	var changes: Array = seen["changes"]
	_check(changes.size() == EXPECTED_ORDER.size(), "%d state changes, not %d" % [changes.size(), EXPECTED_ORDER.size()])
	var previous: ArrivalIntro.State = ArrivalIntro.State.MENU
	for index: int in range(mini(changes.size(), EXPECTED_ORDER.size())):
		var change: Array = changes[index]
		_check(change[0] == previous and change[1] == EXPECTED_ORDER[index],
				"change %d was %s -> %s, not %s -> %s" % [index, ArrivalIntro.state_name(change[0]), ArrivalIntro.state_name(change[1]),
				ArrivalIntro.state_name(previous), ArrivalIntro.state_name(EXPECTED_ORDER[index])])
		previous = EXPECTED_ORDER[index]
	_check(ArrivalIntro.ORDER == [ArrivalIntro.State.MENU] + EXPECTED_ORDER, "ORDER is not MENU then the seven steps")
	_check(intro.state_progress() == 1.0, "CONTROL is not at progress 1")
	intro.advance(10.0)
	_check(intro.state() == ArrivalIntro.State.CONTROL and changes.size() == EXPECTED_ORDER.size(), "advancing in CONTROL changed something")


func _test_intro_durations() -> void:
	var intro: ArrivalIntro = ArrivalIntro.new()
	var sum: float = 0.0
	for state_id: ArrivalIntro.State in ArrivalIntro.ORDER:
		sum += intro.duration_of(state_id)
	_check(is_equal_approx(sum, intro.total_duration()), "the durations sum to %.2f, total_duration() says %.2f" % [sum, intro.total_duration()])
	_check(intro.total_duration() >= 15.0 and intro.total_duration() <= 20.0, "the intro takes %.1f s, not 15 to 20" % intro.total_duration())
	_check(intro.duration_of(ArrivalIntro.State.MENU) == 0.0 and intro.duration_of(ArrivalIntro.State.CONTROL) == 0.0, "MENU or CONTROL has a length")
	# Real time: advancing by the whole duration in small steps ends the run at the total.
	intro.start()
	var steps: int = 0
	while intro.is_running() and steps < 4000:
		intro.advance(STEP)
		steps += 1
	_check(absf(intro.elapsed() - intro.total_duration()) < 0.001 and absf(float(steps) * STEP - intro.total_duration()) < STEP * 2.0,
			"stepping took %d steps (%.2f s), elapsed %.2f, total %.2f" % [steps, steps * STEP, intro.elapsed(), intro.total_duration()])
	# Progress inside a state (for the camera) and a changed duration.
	var timed: ArrivalIntro = ArrivalIntro.new()
	timed.durations[ArrivalIntro.State.FADE_ITEMS] = 2.0
	timed.durations[ArrivalIntro.State.WALK] = 10.0
	timed.start()
	timed.advance(1.0)
	_check(timed.state() == ArrivalIntro.State.FADE_ITEMS and is_equal_approx(timed.state_progress(), 0.5), "halfway through a 2 s state the progress is %.2f" % timed.state_progress())
	timed.advance(1.0 + 2.5)
	_check(timed.state() == ArrivalIntro.State.WALK and is_equal_approx(timed.state_progress(), 0.25), "one delta over a state boundary: %s at %.2f, not WALK at 0.25" % [
			ArrivalIntro.state_name(timed.state()), timed.state_progress()])
	# A state with no length is passed at once.
	var instant: ArrivalIntro = ArrivalIntro.new()
	instant.durations[ArrivalIntro.State.FADE_ITEMS] = 0.0
	instant.start()
	_check(instant.state() == ArrivalIntro.State.FADE_ITEMS and instant.state_progress() == 1.0, "a state with no length is not at progress 1")
	instant.advance(0.01)
	_check(instant.state() == ArrivalIntro.State.WALK, "a state with no length was not passed")


func _test_intro_events() -> void:
	# In small steps: every event once, in the table's order, none marked as skipped.
	var intro: ArrivalIntro = ArrivalIntro.new()
	var seen: Dictionary = _recorded(intro)
	intro.start()
	while intro.is_running():
		intro.advance(STEP)
	var expected: Array[StringName] = []
	for event: Dictionary in ArrivalIntro.EVENTS:
		expected.append(event["id"])
	_check(_event_ids(seen) == expected, "events fired %s, expected %s" % [_event_ids(seen), expected])
	for entry: Array in seen["events"]:
		_check(not bool(entry[1]), "event %s was marked skipped in a normal run" % entry[0])
	# In one huge step: the same events, once each.
	var big: ArrivalIntro = ArrivalIntro.new()
	var big_log: Dictionary = _recorded(big)
	big.start()
	big.advance(1000.0)
	_check(big.is_done() and _event_ids(big_log) == expected, "one huge step fired %s" % [_event_ids(big_log)])
	# In steps of different sizes the events come at the same moments, and the light comes before the neon.
	var moments: Dictionary = {}
	var timed: ArrivalIntro = ArrivalIntro.new()
	var note_moment: Callable = func(event: StringName, _skipped: bool) -> void: moments[event] = timed.elapsed()
	timed.event_fired.connect(note_moment)
	timed.start()
	while timed.is_running():
		timed.advance(0.01)
	timed.event_fired.disconnect(note_moment)       # the listener holds the intro it listens to: cut it off, or neither is freed
	_check(float(moments.get(&"lights_on", -1.0)) > 0.0 and float(moments[&"lights_on"]) < float(moments.get(&"neon_on", -1.0)), "the neon did not come after the light (%s)" % [moments])
	var want_lights: float = 0.0
	for state_id: ArrivalIntro.State in [ArrivalIntro.State.FADE_ITEMS, ArrivalIntro.State.WALK, ArrivalIntro.State.DOOR, ArrivalIntro.State.INSIDE]:
		want_lights += timed.duration_of(state_id)
	want_lights += timed.duration_of(ArrivalIntro.State.LIGHT) * 0.25
	_check(absf(float(moments.get(&"lights_on", -1.0)) - want_lights) < 0.02, "the light came at %.2f s, expected %.2f" % [float(moments.get(&"lights_on", -1.0)), want_lights])
	_check(big.has_fired(&"neon_on") and not ArrivalIntro.new().has_fired(&"neon_on"), "has_fired is wrong")


func _test_intro_skip() -> void:
	for state_id: ArrivalIntro.State in ArrivalIntro.ORDER:
		if state_id == ArrivalIntro.State.MENU or state_id == ArrivalIntro.State.CONTROL:
			continue
		var name: String = ArrivalIntro.state_name(state_id)
		var intro: ArrivalIntro = _intro_in_middle_of(state_id)
		var seen: Dictionary = _recorded(intro)
		var fired_before: Array[StringName] = []
		for event: Dictionary in ArrivalIntro.EVENTS:
			if intro.has_fired(event["id"]):
				fired_before.append(event["id"])
		var pending: Array[StringName] = intro.events_on_skip()
		_check(intro.is_running(), "%s: the intro is not running before the skip" % name)
		_check(intro.skip(), "%s: skip() did not skip" % name)
		_check(intro.state() == ArrivalIntro.State.CONTROL and intro.is_done() and intro.was_skipped, "%s: the skip did not end in CONTROL" % name)
		var changes: Array = seen["changes"]
		_check(changes.size() == 1 and changes[0][0] == state_id and changes[0][1] == ArrivalIntro.State.CONTROL, "%s: the skip changed state as %s" % [name, changes])
		# The events a skip must still fire: exactly those not fired yet, once, marked as skipped.
		var fired_now: Array[StringName] = _event_ids(seen)
		var expected_now: Array[StringName] = []
		for id: StringName in SKIP_EVENTS:
			if not fired_before.has(id):
				expected_now.append(id)
		_check(fired_now == expected_now, "%s: the skip fired %s, expected %s" % [name, fired_now, expected_now])
		_check(pending == expected_now, "%s: events_on_skip() said %s, the skip fired %s" % [name, pending, expected_now])
		for entry: Array in seen["events"]:
			_check(bool(entry[1]), "%s: skip event %s was not marked skipped" % [name, entry[0]])
		for id: StringName in SKIP_EVENTS:
			_check(intro.has_fired(id), "%s: %s is not in effect after the skip" % [name, id])
		# Nothing fires twice, however the intro goes on.
		intro.advance(100.0)
		_check(_event_ids(seen) == expected_now and changes.size() == 1, "%s: something fired again after the skip" % name)
		_check(not intro.skip() and intro.events_on_skip().is_empty(), "%s: skip() worked twice" % name)
	# The skip right after start (nothing has fired) fires all three.
	var fresh: ArrivalIntro = ArrivalIntro.new()
	var fresh_log: Dictionary = _recorded(fresh)
	fresh.start()
	_check(fresh.events_on_skip() == SKIP_EVENTS, "at the start a skip would fire %s, not %s" % [fresh.events_on_skip(), SKIP_EVENTS])
	fresh.skip()
	_check(_event_ids(fresh_log) == SKIP_EVENTS, "a skip at the start fired %s" % [_event_ids(fresh_log)])
	# A skip drops the one-time events of the walk silently: they never fire.
	_check(not _event_ids(fresh_log).has(&"gate_open") and not _event_ids(fresh_log).has(&"door_open"), "a skip fired the gate or the door")
	# A skip late in LIGHT, after the light came: only the neon is left.
	var late: ArrivalIntro = ArrivalIntro.new()
	var late_log: Dictionary = _recorded(late)
	late.start()
	late.advance(late.total_duration() - late.duration_of(ArrivalIntro.State.FIRST_PERSON) - late.duration_of(ArrivalIntro.State.LIGHT) * 0.6)
	_check(late.state() == ArrivalIntro.State.LIGHT and late.has_fired(&"lights_on") and not late.has_fired(&"neon_on"), "the setup for a late skip is wrong")
	late_log["events"].clear()
	late.skip()
	_check(_event_ids(late_log) == [&"neon_on"], "a late skip fired %s, expected only neon_on" % [_event_ids(late_log)])


func _test_intro_edges() -> void:
	var intro: ArrivalIntro = ArrivalIntro.new()
	_check(not intro.skip() and intro.state() == ArrivalIntro.State.MENU, "skip() worked in MENU")
	_check(intro.events_on_skip().is_empty(), "MENU has events on skip")
	intro.start()
	intro.advance(intro.total_duration() + 1.0)
	_check(not intro.skip() and not intro.was_skipped, "skip() worked in CONTROL after a whole run")
	intro.reset()
	_check(intro.state() == ArrivalIntro.State.MENU and intro.elapsed() == 0.0 and not intro.has_fired(&"neon_on") and not intro.was_skipped, "reset() did not clear the intro")
	var seen: Dictionary = _recorded(intro)
	intro.start()
	intro.advance(1000.0)
	_check(_event_ids(seen).size() == ArrivalIntro.EVENTS.size(), "a second run after reset() fired %d events" % _event_ids(seen).size())
	var elapsed: float = intro.elapsed()
	intro.advance(-1.0)
	_check(intro.is_done() and intro.elapsed() == elapsed, "a negative delta changed something")


# --------------------------------------------------------------------------------------------
# HoldSkip
# --------------------------------------------------------------------------------------------

func _test_hold_skip() -> void:
	var skip: HoldSkip = HoldSkip.new()
	var fired: Array[int] = [0]
	skip.skipped.connect(func() -> void: fired[0] += 1)
	_check(not skip.visible and skip.progress() == 0.0, "the ring shows before Space is pressed")
	skip.step(0.5)
	_check(not skip.visible and skip.progress() == 0.0, "the ring shows with nothing held")
	skip.set_held(true)
	skip.step(0.4)
	_check(skip.visible and is_equal_approx(skip.progress(), 0.4 / skip.hold_seconds), "after 0.4 s held the ring is at %.2f" % skip.progress())
	skip.set_held(false)
	skip.step(0.05)
	_check(skip.progress() < 0.4 and skip.progress() > 0.0 and skip.visible, "let go early, the ring did not start to empty (%.2f)" % skip.progress())
	skip.step(2.0)
	_check(skip.progress() == 0.0 and not skip.visible and fired[0] == 0, "an early release did not empty and hide the ring, or fired")
	# A full hold fires once, however long Space stays down.
	skip.set_held(true)
	for _i: int in range(30):
		skip.step(0.05)
	_check(fired[0] == 1, "a full hold fired %d times" % fired[0])
	skip.set_held(false)
	skip.step(5.0)
	_check(not skip.visible, "the ring stayed after the skip")
	# A second hold fires again; a shorter hold time is a tunable.
	skip.hold_seconds = 0.25
	skip.set_held(true)
	skip.step(0.26)
	_check(fired[0] == 2, "a hold of 0.25 s did not fire (%d)" % fired[0])
	_check(skip.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the ring takes the mouse")
	skip.free()


# --------------------------------------------------------------------------------------------
# ClubhouseState
# --------------------------------------------------------------------------------------------

func _test_state_dark_start() -> void:
	var lit: ClubhouseState = ClubhouseState.new()
	for light_id: String in ["pendant", "fairy", "floor_lamp", "neon", "arcade"]:
		_check(lit.light_on(light_id), "the default start has %s off" % light_id)
	var dark: ClubhouseState = ClubhouseState.new(true)
	for light_id: String in ["pendant", "fairy", "floor_lamp", "neon"]:
		_check(not dark.light_on(light_id), "the dark start has %s on" % light_id)
	for switch_id: String in ClubhouseState.SWITCHES:
		_check(not dark.switches[switch_id], "the dark start has the switch %s up" % switch_id)
	for socket_id: String in ClubhouseState.SOCKETS:
		_check(dark.plugs[socket_id], "the dark start has %s unplugged" % socket_id)
	_check(not dark.stove_lit and dark.fire_level() == 0.0 and dark.stove.stage == StoveFire.Stage.LAID, "the dark start has a warm stove")
	_check(dark.light_on("arcade"), "the arcade's screen is not powered at the dark start")


func _test_state_neon_on_switch() -> void:
	var state: ClubhouseState = ClubhouseState.new(true)
	var changed: Array[String] = []
	state.switch_changed.connect(func(switch_id: String, on: bool) -> void: changed.append("%s:%s" % [switch_id, on]))
	# Switch off, plug in: dark.
	_check(state.plugs["neon"] and not state.light_on("neon"), "with the wall switch off the plugged-in neon glows")
	# The wall switch is a command: it validates and changes the state, then says so.
	_check(state.request_wall_switch(1, true), "pressing the wall switch did nothing")
	_check(changed == ["pendant:true", "fairy:true"], "pressing the wall switch said %s" % [changed])
	_check(state.light_on("pendant") and state.light_on("fairy") and state.light_on("neon"), "the wall switch on did not light the lamp, the fairy lights and the neon")
	_check(not state.light_on("floor_lamp"), "the wall switch lit the floor lamp (it has its own cord)")
	_check(not state.request_wall_switch(1, true) and changed.size() == 2, "pressing the switch to the state it is in changed something")
	# Unplugging still works.
	_check(state.request_toggle_plug(1, "neon") and not state.light_on("neon"), "unplugging the neon did not put it out")
	_check(state.light_on("fairy"), "unplugging the neon put the fairy lights out")
	_check(state.request_toggle_plug(1, "neon") and state.light_on("neon"), "plugging the neon in did not light it with the switch on")
	# An unplugged neon stays dark when the switch goes on.
	state.request_wall_switch(1, false)
	_check(not state.light_on("neon") and not state.light_on("fairy") and not state.light_on("pendant"), "the wall switch off left something lit")
	state.request_toggle_plug(1, "neon")
	_check(state.request_wall_switch(1, true) and not state.light_on("neon") and state.light_on("fairy"), "an unplugged neon glowed when the switch went on")
	state.request_toggle_plug(1, "neon")
	_check(state.light_on("neon"), "the neon did not come on once plugged in again")
	# Only the neon's rocker (the fairy lights') feeds it.
	_check(state.request_toggle_switch(1, "pendant") and state.light_on("neon"), "the pendant's rocker put the neon out")
	_check(state.request_toggle_switch(1, "fairy") and not state.light_on("neon"), "the fairy rocker did not put the neon out")
	_check(state.request_toggle_switch(1, "floor_lamp") and not state.light_on("neon"), "the floor lamp's cord lit the neon")
	state.request_toggle_switch(1, "fairy")
	_check(state.light_on("neon"), "the neon did not come back with its rocker")
	_check(not state.request_toggle_switch(1, "nonsense"), "a switch that does not exist toggled")
	# A single rocker up (the pendant) is a change for the wall switch that goes the other way.
	var half: ClubhouseState = ClubhouseState.new(true)
	half.request_toggle_switch(1, "pendant")
	_check(half.request_wall_switch(1, true) and half.light_on("fairy") and half.light_on("pendant"), "the wall switch did not finish a half-lit state")


func _test_state_curtains() -> void:
	var state: ClubhouseState = ClubhouseState.new()
	var east: Array[int] = [0]
	var front: Array[int] = [0]
	state.curtains_changed.connect(func() -> void: east[0] += 1)
	state.front_curtains_changed.connect(func() -> void: front[0] += 1)
	_check(not state.curtains_closed and not state.front_curtains_closed, "the curtains do not start drawn back")
	_check(state.request_toggle_front_curtains(1) and state.front_curtains_closed, "the front curtains did not close")
	_check(front[0] == 1 and east[0] == 0, "closing the front curtains said front %d, east %d" % [front[0], east[0]])
	_check(not state.curtains_closed, "the front curtains closed the east ones")
	_check(state.request_toggle_curtains(1) and state.curtains_closed and state.front_curtains_closed, "the east curtains did not close beside the front ones")
	_check(front[0] == 1 and east[0] == 1, "closing the east curtains said front %d, east %d" % [front[0], east[0]])
	_check(state.request_toggle_front_curtains(1) and not state.front_curtains_closed and state.curtains_closed, "the front curtains did not open on their own")
	_check(front[0] == 2 and east[0] == 1, "opening the front curtains said front %d, east %d" % [front[0], east[0]])


func _test_evening_start_mode() -> void:
	EveningStart.mode = EveningStart.Mode.DEFAULT
	_check(EveningStart.take() == EveningStart.Mode.DEFAULT, "the start mode is not DEFAULT at first")
	EveningStart.mode = EveningStart.Mode.ARRIVAL
	_check(EveningStart.take() == EveningStart.Mode.ARRIVAL, "take() did not return ARRIVAL")
	_check(EveningStart.mode == EveningStart.Mode.DEFAULT and EveningStart.take() == EveningStart.Mode.DEFAULT, "take() did not put the mode back to DEFAULT")
	_check(EveningStart.is_dark(EveningStart.Mode.ARRIVAL) and not EveningStart.is_dark(EveningStart.Mode.DEFAULT), "is_dark() is wrong")


func _test_objective_line() -> void:
	var plan: EveningPlan = EveningPlan.new()
	var problems: PackedStringArray = plan.setup(EveningPlan.read_file(), 3, 7, 1.0)
	_check(problems.is_empty(), "evening.json has problems: %s" % "; ".join(problems))
	_check(plan.objective(false, false, false, false) == "Zatop v kamnech", "the first objective is '%s'" % plan.objective(false, false, false, false))


# --------------------------------------------------------------------------------------------
# The clubhouse scene (needs the room's assets; headless, nothing is drawn)
# --------------------------------------------------------------------------------------------

func _seconds(duration: float) -> void:
	var until: int = Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


func _test_game_scene() -> void:
	if not ClubhouseRoom.assets_available():
		_check(false, "the room assets are missing, the scene could not be tested")
		return
	var scene: PackedScene = load("res://scenes/game/clubhouse.tscn")
	# The arrival start.
	EveningStart.mode = EveningStart.Mode.ARRIVAL
	var game: Node = scene.instantiate()
	root.add_child(game)
	for _i: int in range(6):
		await process_frame
	_check(EveningStart.mode == EveningStart.Mode.DEFAULT, "the scene did not take the start mode")
	_check(int(game.call("start_mode")) == EveningStart.Mode.ARRIVAL, "the scene does not report the arrival start")
	var state: ClubhouseState = game.get("_state")
	var room: ClubhouseRoom = game.get("_room")
	var player: PlayerController = game.get("_player")
	_check(state != null and room != null and player != null, "the scene has no state, room or player")
	if state == null or room == null or player == null:
		game.queue_free()
		return
	for light_id: String in ["pendant", "fairy", "floor_lamp", "neon"]:
		_check(not state.light_on(light_id), "arrival: the state has %s on" % light_id)
		_check(room.get_light_level(light_id) < 0.001, "arrival: the room shows %s at %.2f" % [light_id, room.get_light_level(light_id)])
	_check(room.devices != null and room.devices.state_of("switch_pendant") == "off" and room.devices.state_of("switch_fairy") == "off", "arrival: the wall switch's rockers are not down")
	_check(room.get_door_open() == 0.0 and room.door_leaf_angle_deg() < 0.5, "arrival: the door is not shut (%.2f)" % room.get_door_open())
	_check(not state.stove_lit and state.fire_level() == 0.0 and room.get_fire_level() == 0.0, "arrival: the stove is not cold")
	# Just inside the doorway, facing into the room.
	var inside: Vector3 = room.door_inside(EveningStart.DOORWAY_DEPTH)
	var inward: Vector3 = room.door_outside(0.0) - room.door_outside(1.0)
	var flat_gap: float = Vector2(player.global_position.x - inside.x, player.global_position.z - inside.z).length()
	_check(flat_gap < 0.05, "arrival: the player stands %.2f m from the doorway" % flat_gap)
	var half_z: float = float(room.data.get("room", {}).get("half_z", 3.0))
	_check(player.global_position.z < half_z and player.global_position.z > half_z - 1.2, "arrival: the player is not just inside the south wall (z %.2f, wall %.2f)" % [player.global_position.z, half_z])
	var looking: Vector3 = -player.global_transform.basis.z
	_check(looking.dot(inward) > 0.95, "arrival: the player does not face into the room (dot %.2f)" % looking.dot(inward))
	# The objective line starts as it does today.
	var objective: Label = game.get("_objective")
	_check(objective != null and objective.visible and objective.text == "Zatop v kamnech", "arrival: the objective line says '%s'" % (objective.text if objective != null else "none"))
	# The intro hands over: the wall switch as a command; the room shows it, the neon flickers on and then glows.
	_check(bool(game.call("press_wall_switch", true)), "press_wall_switch() changed nothing")
	_check(state.light_on("pendant") and state.light_on("fairy") and state.light_on("neon"), "press_wall_switch() did not switch the state on")
	await _seconds(1.5)
	for light_id: String in ["pendant", "fairy", "neon"]:
		_check(room.get_light_level(light_id) > 0.999, "after the wall switch the room shows %s at %.2f" % [light_id, room.get_light_level(light_id)])
	_check(room.get_light_level("floor_lamp") < 0.001, "the wall switch lit the floor lamp in the room")
	_check(not bool(game.call("press_wall_switch", true)), "pressing the wall switch twice changed something")
	# Unplugging the neon still puts it out.
	state.request_toggle_plug(1, "neon")
	await _seconds(0.6)
	_check(room.get_light_level("neon") < 0.001 and room.get_light_level("fairy") > 0.999, "unplugging the neon: neon %.2f, fairy %.2f" % [room.get_light_level("neon"), room.get_light_level("fairy")])
	game.queue_free()
	await process_frame
	await process_frame

	# The default start (tests, the lookdev scenes, the test jump): the lights are on as before.
	var plain: Node = scene.instantiate()
	root.add_child(plain)
	for _i: int in range(4):
		await process_frame
	var plain_state: ClubhouseState = plain.get("_state")
	var plain_room: ClubhouseRoom = plain.get("_room")
	_check(int(plain.call("start_mode")) == EveningStart.Mode.DEFAULT, "the plain scene reports the arrival start")
	for light_id: String in ["pendant", "fairy", "floor_lamp", "neon"]:
		_check(plain_state.light_on(light_id) and plain_room.get_light_level(light_id) > 0.999, "default: %s is not on" % light_id)
	var plain_player: PlayerController = plain.get("_player")
	var spawn: Transform3D = plain_room.spawn_transform()
	_check(Vector2(plain_player.global_position.x - spawn.origin.x, plain_player.global_position.z - spawn.origin.z).length() < 0.05, "default: the player is not at the spawn")
	plain.queue_free()
	await process_frame
	await process_frame

	# The start after the arrival that the title screen plays: the wall switch already pressed (no flicker, no
	# fade), the stove cold, the door shut, the player at the handed-over place looking at the handed-over point.
	var stand: Vector3 = Vector3(-1.14, 0.0, 3.08)
	var look: Vector3 = Vector3(0.0, 2.03, -3.64)
	EveningStart.mode = EveningStart.Mode.ARRIVED
	EveningStart.stand_at = stand
	EveningStart.look_at = look
	_check(EveningStart.is_dark(EveningStart.Mode.ARRIVED) and EveningStart.wall_switch_pressed(EveningStart.Mode.ARRIVED)
			and not EveningStart.wall_switch_pressed(EveningStart.Mode.ARRIVAL), "is_dark() or wall_switch_pressed() is wrong for ARRIVED")
	var arrived: Node = scene.instantiate()
	root.add_child(arrived)
	await process_frame
	var arrived_state: ClubhouseState = arrived.get("_state")
	var arrived_room: ClubhouseRoom = arrived.get("_room")
	var arrived_player: PlayerController = arrived.get("_player")
	_check(int(arrived.call("start_mode")) == EveningStart.Mode.ARRIVED and EveningStart.mode == EveningStart.Mode.DEFAULT, "arrived: the scene does not report the ARRIVED start")
	# Already on the first frame: nothing fades or flickers after the change of scene.
	for light_id: String in ["pendant", "fairy", "neon"]:
		_check(arrived_state.light_on(light_id) and arrived_room.get_light_level(light_id) > 0.999, "arrived: %s is at %.2f" % [light_id, arrived_room.get_light_level(light_id)])
	_check(not arrived_state.light_on("floor_lamp") and arrived_room.get_light_level("floor_lamp") < 0.001, "arrived: the floor lamp is on")
	_check(arrived_room.devices != null and arrived_room.devices.state_of("switch_pendant") == "on" and arrived_room.devices.state_of("switch_fairy") == "on", "arrived: the wall switch's rockers are not up")
	_check(arrived_room.get_door_open() == 0.0 and not arrived_state.stove_lit and arrived_room.get_fire_level() == 0.0, "arrived: the door is open or the stove burns")
	_check(arrived_player.global_position.distance_to(stand) < 0.02, "arrived: the player stands at %s" % arrived_player.global_position)
	var aim: Vector3 = (look - arrived_player.eye_position()).normalized()
	_check(arrived_player.view_direction().dot(aim) > 0.9999, "arrived: the player does not look at the handed-over point (dot %.4f)" % arrived_player.view_direction().dot(aim))
	_check(arrived_player.is_first_person(), "arrived: the view is not first person")
	_check(not bool(arrived.call("press_wall_switch", true)), "arrived: the wall switch was not pressed yet")
	arrived.queue_free()
	await process_frame
	# The neon's hum was playing: the audio thread lets go of its stream only a few mixes after the player is freed.
	# Quitting sooner leaves it "still in use at exit" now and then (4 runs of 20).
	await _seconds(0.4)
