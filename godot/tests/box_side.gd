extends RefCounted
## Side test of the lost card box: a box at rest on the floor under the table comes back onto the table by itself,
## a box on the open floor (where a hand reaches it) stays where it was put (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var box: PropBody = game._props["card_game"]
	var table: CardTable = game._card_table
	var center: Vector3 = game._room.table_center()
	var floor_y: float = center.y - 0.70

	# On the open floor, well away from the table: it is not lost and nothing moves it.
	var open_floor: Vector3 = Vector3(center.x, floor_y, center.z + 2.4)
	box.put_on(open_floor, 0.0)
	await game._seconds(game.BOX_LOST_RETURN_SEC + 2.0)
	if game.box_returns != 0 or table.box_on_table():
		problems.append("a box on the open floor was taken for lost (returns %d)" % game.box_returns)
	if Vector2(box.global_position.x - open_floor.x, box.global_position.z - open_floor.z).length() > 0.3:
		problems.append("the box on the open floor did not stay there")

	# Under the table: lost, and back on the table after the wait.
	box.put_on(Vector3(center.x + 0.25, floor_y, center.z + 0.10), 0.0)
	await game._seconds(1.0)
	if table.box_on_table():
		problems.append("the box under the table counts as on the table")
	if not game._box_is_lost(box):
		problems.append("the box under the table is not seen as lost (at %s, speed %.2f)" % [box.global_position, box.linear_velocity.length()])
	await game._shot("box_under_table", true)
	await game._seconds(game.BOX_LOST_RETURN_SEC + 1.5)
	if game.box_returns != 1:
		problems.append("the lost box was returned %d times, not once" % game.box_returns)
	if not table.box_on_table():
		problems.append("the lost box is not back on the table (at %s)" % box.global_position)
	await game._shot("box_back_on_table", true)
	print("BOX returns %d, on the table: %s" % [game.box_returns, table.box_on_table()])
	return problems
