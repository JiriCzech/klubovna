extends RefCounted
## Side test of the stove's heat in the room (plan_playtest_eda.md, C2): five pieces fit and show in the firebox,
## a full firebox makes the room too hot and a friend says so, the open door cools it and a friend says that too,
## a door left open in a cold room is a draught (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for index: int in range(240):
		if game._all_friends_seated():
			break
		await game._seconds(0.5)
	if not game._all_friends_seated():
		problems.append("the friends did not sit down")
		return problems
	await game._seconds(4.0)          # the "everybody here" line ends
	var fire: StoveFire = game._state.stove
	var climate: RoomClimate = game._climate
	var reactions: RoomReactions = game._room_reactions
	var view: StoveView = game._room.stove
	if climate == null:
		problems.append("the solo game keeps no climate of the room")
		return problems

	# The fire as laid: warm, not hot. Three more pieces fit, a sixth does not.
	fire.make_burning()
	climate.settle(fire.output())
	await game._seconds(1.5)
	if climate.hot or absf(climate.temp - 1.0) > 0.05:
		problems.append("with the fire as laid the room is not just warm (%.2f)" % climate.temp)
	for slot: int in [2, 3, 4]:
		if fire.add_piece() != slot:
			problems.append("piece %d did not go to its slot" % slot)
	if fire.can_add_piece() or fire.piece_count() != 5:
		problems.append("the firebox does not hold five pieces (%d)" % fire.piece_count())
	await game._seconds(StoveFire.PIECE_CATCH_FIRE_SEC + 1.0)
	if not is_equal_approx(fire.power(), 2.0):
		problems.append("five burning pieces do not burn at power 2 (%.2f)" % fire.power())
	var low: MeshInstance3D = view.piece_node(0)
	for slot: int in [3, 4]:
		var node: MeshInstance3D = view.piece_node(slot)
		if node == null or not node.visible:
			problems.append("piece %d is not shown in the firebox" % slot)
		elif node.global_position.y < low.global_position.y + 0.05:
			problems.append("piece %d does not lie on top of the others (%.3f, the bottom piece %.3f)"
					% [slot, node.global_position.y, low.global_position.y])
	# The picture is taken from where the stove's hand game looks, with the door open.
	var station: StoveStation = game._stove_station
	var before: Camera3D = game._world.get_camera_3d()
	var close: Camera3D = Camera3D.new()
	game._room.add_child(close)
	close.global_transform = station.focus_view()
	close.fov = station.focus_fov()
	close.make_current()
	fire.set_door(true)
	await game._seconds(1.2)
	await game._shot("heat_five_pieces")
	fire.set_door(false)
	before.make_current()
	close.queue_free()

	# A minute of that: too hot, and within two seconds a friend says so.
	climate.tick(60.0, fire.output(), 0.0)
	if not climate.hot:
		problems.append("a minute of a full firebox does not make the room too hot (%.2f)" % climate.temp)
	await game._seconds(1.6)
	var said: Dictionary = _last(reactions)
	if String(said.get("event", "")) != "too_hot" or String(game._evening_line.get("text", "")) != String(said.get("text", "-")):
		problems.append("nobody said that it is too hot (history %s, subtitle %s)" % [said, game._evening_line])
		return problems
	var friend: PlayerController = game._participants[int(said["friend"])]
	var table: Vector3 = game._card_table.global_position
	await game._stand_and_look(friend.global_position + Vector3.UP * 1.1,
			Vector3(table.x - friend.global_position.x, 0.0, table.z - friend.global_position.z).normalized(), 1.5)
	await game._shot("heat_too_hot", true)
	await game._seconds(TableTalk.LINE_MOST_SEC)
	var count: int = reactions.history.size()
	await game._seconds(3.0)
	if reactions.history.size() != count:
		problems.append("the heat is said again within its cooldown")

	# The door: the room cools and somebody is glad.
	game._door_user_open = true
	await game._seconds(3.0)
	if game._room.get_door_open() < 0.9:
		problems.append("the room's door did not open (%.2f)" % game._room.get_door_open())
	climate.tick(45.0, fire.output(), 1.0, true)
	await game._seconds(0.5)
	said = _last(reactions)
	if climate.hot or String(said.get("event", "")) != "cooled_down":
		problems.append("the open door did not cool the room, or nobody said so (%.2f, last %s)" % [climate.temp, said])
	await game._seconds(TableTalk.LINE_MOST_SEC)

	# The fire is out and the door still stands open: a draught.
	fire.make_cold()
	climate.settle(0.0)
	climate.tick(RoomClimate.DRAUGHT_AFTER_SEC + 1.0, 0.0, 1.0, true)
	await game._seconds(1.6)
	said = _last(reactions)
	if String(said.get("event", "")) != "door_draught":
		problems.append("nobody minds the door left open in a cold room (last %s)" % [said])
	game._door_user_open = false
	await game._seconds(2.0)
	print("HEAT said: %s" % [reactions.history])
	return problems


func _last(reactions: RoomReactions) -> Dictionary:
	return reactions.history[reactions.history.size() - 1] if not reactions.history.is_empty() else {}
