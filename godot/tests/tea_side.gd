extends RefCounted
## Side test of making tea, with clicks on what the view shows: water into the kettle, the kettle to the stove until it
## whistles, back, the tea out of the cabinet, a bag into a mug, hot water over it, the bag out, and a sip from the mug
## (`--side-test`, see `clubhouse_game.gd`).

var _problems: PackedStringArray = PackedStringArray()
var _game: Control = null
var _station: TeaStation = null
var _view: TeaView = null
var _tea: TeaState = null


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	_game = game
	_station = game._tea_station
	_view = game._tea_view
	_tea = game._state.tea
	game._probe_input = true
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	var frame: Transform3D = ClubhouseRoom.transform_from(game._room.data["anchors"]["tea_counter"])
	player.place_at(Vector3(-2.75, 0.0, -3.42), Vector3.LEFT)
	player.look_at_point(frame * Vector3(-0.1, 0.1, 0.25))
	await game._seconds(0.5)
	_prompt("in front of the worktop", "Vařit čaj")
	await game._shot("tea_00_corner", true)
	_key(KEY_E)
	await game._seconds(0.8)
	_hint("at the worktop", "Vezmi konev")
	await _shot("tea_01_station")

	# Water.
	await _click(_view.look_of("kettle").global_position + Vector3.UP * 0.07, "Vzít konev")
	_check(state.held_prop(1) == "kettle", "the kettle is not in the hand")
	await _point(frame * Vector3(0.34, 0.0, 0.28), "Postavit pod kohoutek")
	await _shot("tea_02_kettle_in_hand")
	await _click(frame * Vector3(0.34, 0.0, 0.28), "Postavit pod kohoutek")
	_check(_tea.kettle_spot == TeaState.SPOT_SINK, "the kettle is not under the tap")
	await _click(frame * Vector3(0.34, 0.20, 0.16), "Pustit vodu")
	await game._seconds(1.5)
	await _shot("tea_03_filling")
	await _until(func() -> bool: return not _tea.tap_on, TeaState.FILL_SEC + 1.0)
	_check(_tea.water > 0.99, "the kettle did not fill (%.2f)" % _tea.water)
	await _click(_view.look_of("kettle").global_position + Vector3.UP * 0.12, "Vzít konev")
	await game._seconds(0.3)
	_key(KEY_E)
	await game._seconds(0.7)
	_check(game._station == null and state.held_prop(1) == "kettle", "the player does not leave with the kettle")
	await game._shot("tea_04_carry", true)

	# The stove.
	state.stove.make_burning()
	var plate: Vector3 = ClubhouseRoom.transform_from(game._room.data["anchors"]["kettle_stove"]).origin
	await _carry_to(Vector3(plate.x - 0.9, 0.0, plate.z - 0.9), Vector3(1.0, 0.0, 1.0))
	player.look_at_point(plate - Vector3.UP * 0.25)
	await game._seconds(0.5)
	_prompt("at the stove", "Postavit konev na kamna")
	_key(KEY_E)
	await game._seconds(1.5)
	_check(_tea.kettle_spot == TeaState.SPOT_STOVE, "the kettle is not on the stove")
	_check(_tea.heat > 0.02, "the kettle does not warm up")
	print("TEA warmed to %.3f in 1.5 s, fire %.2f" % [_tea.heat, state.stove_heat()])
	_tea.heat = 0.97
	await _until(_view.is_whistling, 6.0)
	_check(_view.is_whistling() and _tea.whistles() or _tea.heat > 0.93, "the kettle does not whistle")
	await game._seconds(1.2)
	player.look_at_point(plate + Vector3.UP * 0.1)
	await game._seconds(0.3)
	await game._shot("tea_05_boils", true)
	_prompt("at the boiling kettle", "Vzít konev")
	game._act(player, game.VERB_PRIMARY)
	await game._seconds(0.6)
	_check(state.held_prop(1) == "kettle" and not _view.is_whistling(), "the kettle was not taken off the stove, or whistles on")

	# Back to the worktop with it.
	await _carry_to(Vector3(-2.75, 0.0, -3.42), Vector3.LEFT)
	player.look_at_point(frame * Vector3(-0.1, 0.1, 0.25))
	await game._seconds(0.4)
	_prompt("back with the kettle", "Postavit na linku")
	_key(KEY_E)
	await game._seconds(0.8)
	await _click(frame * Vector3(-0.07, 0.0, 0.35), "Postavit na linku")
	_check(_tea.kettle_spot == TeaState.SPOT_COUNTER, "the kettle is not on the worktop")
	await _click(frame * Vector3(-0.54, 0.80, 0.27), "Otevřít skříňku")
	await game._seconds(0.6)
	await _shot("tea_06_cabinet")
	await _click(game._room.devices.part_center("tea_box"), "Vyndat čaj")
	await game._seconds(0.8)
	await _click(game._room.devices.part_center("tea_box"), "Otevřít krabičku")
	await game._seconds(0.5)
	await _click(game._room.devices.part_center("tea_box"), "Vzít pytlík")
	_check(_station.has_bag_in_hand(), "no tea bag in the hand")
	var mug: String = "mug_0"
	await _point(_view.look_of(mug).global_position + Vector3.UP * 0.04, "Dát pytlík do hrnku")
	await _shot("tea_07_bag")
	await _click(_view.look_of(mug).global_position + Vector3.UP * 0.04, "Dát pytlík do hrnku")
	_check(_tea.has_bag(mug), "the bag is not in the mug")
	await _click(_view.look_of("kettle").global_position + Vector3.UP * 0.07, "Vzít konev")
	await _point(_view.look_of(mug).global_position + Vector3.UP * 0.05, "Drž: nalít vodu")
	_station.press()
	await game._seconds(1.6)
	await _shot("tea_08_pouring")
	await _until(func() -> bool: return _tea.level(mug) >= 0.999, 5.0)
	_station.release()
	_check(_tea.level(mug) > 0.99, "the mug did not fill (%.2f)" % _tea.level(mug))
	await game._seconds(0.5)
	await _click(frame * Vector3(-0.07, 0.0, 0.35), "Postavit na linku")
	await _point(_view.look_of(mug).global_position + Vector3.UP * 0.05, "Čaj se louhuje")
	_check(not _tea.can_sip(mug), "the tea can be drunk with the bag in it")
	await game._seconds(1.0)
	var early: float = _tea.strength(mug)
	_tea.mugs[mug]["steep"] = TeaState.STEEP_SEC
	await game._seconds(0.8)
	await _shot("tea_09_steeped")
	await _click(_view.look_of(mug).global_position + Vector3.UP * 0.05, "Vytáhnout pytlík")
	await game._seconds(0.8)
	_check(not _tea.has_bag(mug) and _tea.bags_used == 1, "the bag is not out")
	print("TEA strength %.2f while steeping, %.2f at the end" % [early, _tea.strength(mug)])
	await _shot("tea_10_bag_out")
	await _click(_view.look_of(mug).global_position + Vector3.UP * 0.05, "Vzít hrnek")
	await game._seconds(0.3)
	_key(KEY_E)
	await game._seconds(0.8)

	# Drinking.
	await _carry_to(Vector3(-1.4, 0.0, -2.4), Vector3(1.0, 0.0, 0.8))
	await game._seconds(0.6)
	_prompt("with the mug", "Napít se")
	await game._shot("tea_11_mug", true)
	var before: float = _tea.level(mug)
	_key(KEY_E)
	await game._seconds(0.9)
	await game._shot("tea_12_sip", true)
	await game._seconds(1.4)
	_check(_tea.level(mug) < before - 0.1, "the tea does not go down")
	await game._shot("tea_13_after", true)
	for _sip: int in range(TeaState.SIPS - 1):
		game._drinks.clear()
		state.request_tea_sip(1)
	_check(_tea.level(mug) == 0.0, "the mug is not empty after %d sips (%.2f)" % [TeaState.SIPS, _tea.level(mug)])
	return _problems


## The player is put somewhere with what they carry (a jump would tear it out of their hands).
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _carry_to(at: Vector3, facing: Vector3) -> void:
	var held: String = _game._state.held_prop(1)
	_game._state.request_release(1, &"drop")
	_game._player.place_at(at, facing)
	await _game._frames(3)
	if not held.is_empty():
		_game._props[held].global_position = _game._player.hands().global_position
		_game._state.request_pick_up(1, held)


func _check(good: bool, problem: String) -> void:
	if not good:
		_problems.append(problem)


@warning_ignore("unsafe_method_access")
func _until(done: Callable, seconds: float) -> void:
	await _game._wait_for(done, seconds)


@warning_ignore("unsafe_method_access")
func _point(at: Vector3, expected: String) -> void:
	_station.move_pointer_to(_station._camera().unproject_position(at))
	await _game._seconds(0.35)
	_hint("pointing", expected)


@warning_ignore("unsafe_method_access")
func _click(at: Vector3, expected: String) -> void:
	await _point(at, expected)
	_station.press()
	_station.release()
	await _game._seconds(0.35)


func _hint(where: String, expected: String) -> void:
	var said: String = _station.prompt()
	print("TEA %s: '%s'" % [where, said])
	_check(said.contains(expected), "%s it says '%s', not '%s'" % [where, said, expected])


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _prompt(where: String, expected: String) -> void:
	var said: String = _game._prompt_text(_game._options(_game._player))
	print("TEA %s: '%s'" % [where, said])
	_check(said.contains(expected), "%s the prompt is '%s', not '%s'" % [where, said, expected])


@warning_ignore("unsafe_method_access")
func _shot(shot: String) -> void:
	await _game._shot(shot, true)


@warning_ignore("unsafe_method_access")
func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	_game._unhandled_input(event)
