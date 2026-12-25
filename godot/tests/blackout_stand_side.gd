extends RefCounted
## Side test of the blackout at the table: the seated player's character gets up by itself a moment after the light
## dies, and can walk (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	game._test_real_seat = true
	var seat: String = ""
	for id: String in game._room.seat_ids():
		if state.seat_is_free(id):
			seat = id
	state.request_sit(1, seat)
	await game._seconds(0.8)
	if state.seat_of(1).is_empty():
		problems.append("the player did not sit down")
	game.start_turn()
	game._night._set_stage(NightTurn.Stage.DARK)
	await game._seconds(0.3)
	if state.seat_of(1).is_empty():
		problems.append("the player is up at once, before the beat")
	await game._shot("blackout_seated", true)
	await game._seconds(game.BLACKOUT_STAND_SEC + 1.2)
	if not state.seat_of(1).is_empty() or player.is_focused():
		problems.append("the player still sits %.1f s after the light died (seat '%s', focused %s)" % [game.BLACKOUT_STAND_SEC + 1.5, state.seat_of(1), player.is_focused()])
	if player.mode != PlayerController.Mode.ROAM:
		problems.append("the player cannot walk after getting up (mode %d)" % player.mode)
	await game._shot("blackout_up", true)
	print("BLACKOUT the player is up: %s" % state.seat_of(1).is_empty())
	return problems
