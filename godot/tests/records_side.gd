extends RefCounted
## Side test of the gramophone: the wheel leafs through every cover in the crate, no record pokes out of its sleeve on the
## way, and the covers and the controls are lit well enough to see (`--side-test`, see `clubhouse_game.gd`).

const POKES_OUT: float = 0.0006             # a record this far off the middle of its sleeve would show through its wall (m)


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var decks: RecordPlayer = game._record_player
	game._state.drawers[ClubhouseState.DUSTY_DRAWER] = true
	game._state.request_take_dusty_record(1)
	game._enter_station(decks)
	await game._seconds(1.2)
	# The next step towards music is named above the keys and outlined (play test with Eda, F8c): a record first,
	# and behind a shut lid the lid.
	var step: String = decks.next_step()
	if not step.begins_with("sleeve:"):
		problems.append("with an empty platter the next step is '%s', not a sleeve" % step)
	elif decks.hover != step and (not decks._next_outline.is_shown() or not decks.prompt().begins_with(StationTexts.GRAMO_NEXT["sleeve"] + "\n")):
		problems.append("the next step is not shown (outline %s, prompt '%s')" % [decks._next_outline.is_shown(), decks.prompt()])
	decks.state.toggle_lid()
	await game._seconds(0.8)
	if decks.next_step() != "lid":
		problems.append("behind a shut lid the next step is '%s', not the lid" % decks.next_step())
	await game._shot("records_next_lid", true)
	decks.state.toggle_lid()
	await game._seconds(0.8)
	var worst: Array[float] = [0.0, 0.0]
	var look: Callable = func() -> void:
		# In every picture drawn: how far each record stands off its sleeve's middle.
		for record_id: int in decks.state.tray:
			var off: Vector3 = decks._sleeves[record_id].global_transform.affine_inverse() * decks._discs[record_id].global_position
			worst[0] = maxf(worst[0], absf(off.z))
			worst[1] += 1.0
	RenderingServer.frame_pre_draw.connect(look)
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
	RenderingServer.frame_pre_draw.disconnect(look)
	print("VINYL furthest off its sleeve's middle: %.1f mm (%d looks)" % [worst[0] * 1000.0, int(worst[1])])
	if worst[0] > POKES_OUT:
		problems.append("a record pokes %.1f mm out of its sleeve while leafing" % (worst[0] * 1000.0))
	if seen.size() != VinylRecords.count():
		problems.append("only %d covers came to the front" % seen.size())
	if decks.record_busy():
		problems.append("the crate did not come to rest")
	return problems
