extends RefCounted
## Side test of the room's reactions (`RoomReactions`, `clubhouse_game.gd: room_event`): something happens in the room
## and a friend says a line with a face; the same event is not answered twice in a row; a lost card box is answered
## through the same layer (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	if game.room_event("vase_broke"):
		problems.append("somebody answered before any friend came in")
	for index: int in range(240):
		if game._all_friends_seated():
			break
		await game._seconds(0.5)
	if not game._all_friends_seated():
		problems.append("the friends did not sit down")
		return problems
	await game._seconds(4.0)          # the "everybody here" line ends
	var noticed: Array[String] = []
	game.room_event_noticed.connect(func(event: String, who: int) -> void: noticed.append("%s %d" % [event, who]))

	# The vase breaks for real: a friend is shocked and says so; a moment later the face is calm again.
	var reactions: RoomReactions = game._room_reactions
	game._state.report_broken("vase")
	await game._seconds(0.4)
	var said: Dictionary = reactions.history[reactions.history.size() - 1] if not reactions.history.is_empty() else {}
	var line: Dictionary = game._evening_line
	if String(said.get("event", "")) != "vase_broke" or String(line.get("text", "")) != String(said.get("text", "-")):
		problems.append("the broken vase got no line (history %s, subtitle %s)" % [said, line])
		return problems
	var friend: PlayerController = game._participants[int(said["friend"])]
	if friend.rig.get_expression() != CharacterRig.ExpressionState.SHOCK:
		problems.append("the friend who speaks is not shocked (face %d)" % friend.rig.get_expression())
	if String(line.get("name", "")) != friend.appearance.display_name:
		problems.append("the subtitle names '%s', the speaker is '%s'" % [line.get("name", ""), friend.appearance.display_name])
	var table: Vector3 = game._card_table.global_position
	var face_at: Vector3 = friend.global_position + Vector3.UP * 1.1
	await game._stand_and_look(face_at, Vector3(table.x - friend.global_position.x, 0.0, table.z - friend.global_position.z).normalized(), 1.5)
	await game._shot("reaction_vase", true)
	if game.room_event("vase_broke"):
		problems.append("the same event was answered again within its cooldown")
	await game._seconds(game.FACE_ANSWER_SEC + TableTalk.LINE_MOST_SEC)
	if friend.rig.get_expression() != CharacterRig.ExpressionState.NEUTRAL:
		problems.append("the shocked face did not relax (face %d)" % friend.rig.get_expression())
	if not game._evening_line.is_empty():
		problems.append("the line stayed up")

	# An event nobody knows, and an event for one friend.
	if game.room_event("nothing_like_it"):
		problems.append("an unknown event was answered")
	var first: int = game._friend_order[0]
	if not game.room_event("box_lost") or int(reactions.history[reactions.history.size() - 1]["friend"]) != first:
		problems.append("the lost box is not answered by the first friend")
	if noticed.size() != 2 or not noticed[0].begins_with("vase_broke ") or noticed[1] != "box_lost %d" % first:
		problems.append("the game did not report the two reactions (got %s)" % [noticed])
	print("REACTIONS said: %s" % [reactions.history])
	return problems
