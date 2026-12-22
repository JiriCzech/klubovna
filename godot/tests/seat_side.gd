extends RefCounted
## Side test of the table: sitting down leads to the cards at once, [E] gets up from them in one step, [F] looks round
## and back (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	game._test_real_seat = true
	game._probe_input = true
	var seat: String = ""
	for id: String in game._room.seat_ids():
		if state.seat_is_free(id):
			seat = id
	state.request_sit(1, seat)
	await game._seconds(0.6)
	if player.is_focused():
		problems.append("the view goes to the cards with no cards on the table")
	state.request_stand(1)
	var box: PropBody = game._props["card_game"]
	box.put_on(game._room.table_center() + Vector3(0.0, 0.01, 0.0), 0.0)
	await game._seconds(1.0)
	state.request_sit(1, seat)
	await game._seconds(0.8)
	if not player.is_focused():
		problems.append("sitting down does not lead to the cards")
	await game._shot("seat_cards", true)
	_key(game, KEY_F)
	await game._seconds(0.6)
	if player.is_focused() or state.seat_of(1).is_empty():
		problems.append("[F] does not look round from the chair")
	await game._shot("seat_round", true)
	_key(game, KEY_F)
	await game._seconds(0.6)
	if not player.is_focused():
		problems.append("[F] does not lead back to the cards")
	_key(game, KEY_E)
	await game._seconds(0.6)
	if player.is_focused() or not state.seat_of(1).is_empty():
		problems.append("[E] does not get up from the cards (focused %s, seat '%s')" % [player.is_focused(), state.seat_of(1)])
	print("SEAT done, the player is up: %s" % state.seat_of(1).is_empty())
	return problems


@warning_ignore("unsafe_method_access")
func _key(game: Control, code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	game._unhandled_input(event)
