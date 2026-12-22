extends RefCounted
## Side test of the gramophone: the wheel leafs through every cover in the crate, and the covers and the controls are lit
## well enough to see (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var decks: RecordPlayer = game._record_player
	game._state.drawers[ClubhouseState.DUSTY_DRAWER] = true
	game._state.request_take_dusty_record(1)
	game._enter_station(decks)
	await game._seconds(1.2)
	var seen: Dictionary[int, bool] = {}
	for index: int in range(decks.sleeve_order().size()):
		seen[decks.sleeve_order()[0]] = true
		await game._shot("records_%d" % index, true)
		var wheel: InputEventMouseButton = InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		wheel.pressed = true
		decks.mouse_button(wheel)
		await game._seconds(0.22)
		if index == 0:
			await game._shot("records_on_the_way", true)
		await game._seconds(0.7)
	print("VINYL covers seen in front: %d of %d, order %s" % [seen.size(), VinylRecords.count(), decks.sleeve_order()])
	if seen.size() != VinylRecords.count():
		problems.append("only %d covers came to the front" % seen.size())
	if decks.record_busy():
		problems.append("the crate did not come to rest")
	return problems
