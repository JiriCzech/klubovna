extends RefCounted
## Side test of handing tea to a friend (plan_playtest_eda.md, C3): with a mug of tea in the hand and a seated friend
## under the crosshair the prompt offers to hand it over; the mug goes to the table by the friend, who takes a sip,
## says how the tea is and drinks the rest; cold tea gets another word (`--side-test`, see `clubhouse_game.gd`).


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
	var state: ClubhouseState = game._state
	var tea: TeaState = state.tea
	var reactions: RoomReactions = game._room_reactions
	var center: Vector3 = game._room.table_center()
	var mug: PropBody = null
	for prop_id: String in game._props:
		if (game._props[prop_id] as PropBody).kind == ClubhouseState.KIND_MUG:
			mug = game._props[prop_id]
			break
	if mug == null:
		return PackedStringArray(["there is no mug in the room"])

	# What a friend says by the tea's strength and heat.
	for case: Array in [[0.0, 1.0, "tea_water"], [1.0, 0.0, "tea_cold"], [0.5, 1.0, "tea_weak"], [1.0, 1.0, "tea_good"], [1.8, 1.0, "tea_bitter"]]:
		if game.tea_verdict(case[0], case[1]) != case[2]:
			problems.append("tea of strength %.1f and steam %.1f is '%s', not '%s'" % [case[0], case[1], game.tea_verdict(case[0], case[1]), case[2]])
		if not reactions.known(case[2]):
			problems.append("the reactions do not know '%s'" % case[2])

	# Good hot tea for the first friend.
	var first: int = game._friend_order[0]
	_fill(tea, mug.prop_id, 1.0)
	if not await _take_and_face(game, mug, first):
		problems.append("the mug could not be taken to the first friend")
		return problems
	if game._friend_to_serve() != first:
		problems.append("looking at the first friend with tea in the hand offers nobody (%d)" % game._friend_to_serve())
		return problems
	var options: Dictionary = game._options(game._player)
	var friend_name: String = game._participant_name(first)
	if String(options.get(game.VERB_INTERACT, {}).get("text", "")) != game.SERVE_TEXT % friend_name or friend_name.is_empty():
		problems.append("the prompt does not offer the tea to '%s' (%s)" % [friend_name, options.get(game.VERB_INTERACT, {})])
		return problems
	await game._shot("serve_offer", true)
	(options[game.VERB_INTERACT]["run"] as Callable).call()
	await game._seconds(0.3)
	var drinker: PlayerController = game._participants[first]
	var flat: Vector2 = Vector2(mug.global_position.x - center.x, mug.global_position.z - center.z)
	var to_friend: Vector2 = Vector2(drinker.global_position.x - center.x, drinker.global_position.z - center.z)
	if not state.held_prop(game._me).is_empty() or state.holder_of(mug.prop_id) != 0:
		problems.append("the mug is still in somebody's hand")
	if absf(flat.length() - game.TABLE_VESSEL_RING) > 0.02 or flat.dot(to_friend) <= 0.0 or mug.uprightness() < 0.95:
		problems.append("the mug does not stand on the table on the friend's side (%s from the middle, upright %.2f)" % [flat, mug.uprightness()])
	if game._friend_to_serve() != 0:
		problems.append("a friend who has a mug is offered another")
	var level: float = tea.level(mug.prop_id)
	await game._seconds(game.SERVE_FIRST_SIP_SEC + game.SIP_UP_SEC + 0.3)
	await game._shot("serve_sip")
	await game._seconds(game.SIP_DRINK_SEC + 0.4)
	var said: Dictionary = reactions.history[reactions.history.size() - 1] if not reactions.history.is_empty() else {}
	if String(said.get("event", "")) != "tea_good" or int(said.get("friend", 0)) != first:
		problems.append("the first friend did not say the tea is good (last %s)" % [said])
	if absf(level - tea.level(mug.prop_id) - 1.0 / TeaState.SIPS) > 0.01:
		problems.append("the friend's sip took %.2f of the mug" % (level - tea.level(mug.prop_id)))
	await game._shot("serve_good", true)
	# The rest goes sip by sip (the test does not wait between the sips), and the mug stays on the table.
	for sip: int in range(TeaState.SIPS + 2):
		if not game._served.has(mug.prop_id):
			break
		game._served[mug.prop_id]["wait"] = 0.05
		await game._seconds(game.SIP_UP_SEC + game.SIP_DRINK_SEC + game.SIP_DOWN_SEC + 0.3)
	if game._served.has(mug.prop_id) or tea.level(mug.prop_id) > TeaState.EMPTY:
		problems.append("the friend did not drink the mug up (level %.2f)" % tea.level(mug.prop_id))
	if reactions.history.size() != 1:
		problems.append("the friend spoke about the tea %d times" % reactions.history.size())

	# Tea gone cold for the next friend.
	var second: int = game._friend_order[1]
	_fill(tea, mug.prop_id, 0.0)
	if not await _take_and_face(game, mug, second) or game._friend_to_serve() != second or not game.serve_tea(second):
		problems.append("the mug could not be handed to the second friend")
		return problems
	await game._seconds(game.SERVE_FIRST_SIP_SEC + game.SIP_UP_SEC + game.SIP_DRINK_SEC + 0.7)
	said = reactions.history[reactions.history.size() - 1]
	if String(said.get("event", "")) != "tea_cold" or int(said.get("friend", 0)) != second:
		problems.append("the second friend did not say the tea is cold (last %s)" % [said])
	# The player takes the mug back: the friend lets it be.
	state.request_pick_up(game._me, mug.prop_id)
	await game._seconds(0.5)
	if game._served.has(mug.prop_id):
		problems.append("a mug taken away is still the friend's")
	print("SERVE said: %s" % [reactions.history])
	return problems


## A full mug of well steeped tea, as hot as `heat`.
func _fill(tea: TeaState, mug: String, heat: float) -> void:
	var cup: Dictionary = tea.mugs[mug]
	cup["level"] = 1.0
	cup["bag"] = false
	cup["steep"] = TeaState.STEEP_SEC
	cup["heat"] = heat


## The player takes the mug and stands behind `friend`'s shoulder, looking at them.
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _take_and_face(game: Control, mug: PropBody, friend: int) -> bool:
	if not game._state.request_pick_up(game._me, mug.prop_id):
		return false
	await game._seconds(0.3)
	var body: PlayerController = game._participants[friend]
	var center: Vector3 = game._room.table_center()
	var away: Vector3 = Vector3(body.global_position.x - center.x, 0.0, body.global_position.z - center.z).normalized()
	await game._stand_and_look(body.eye_position() - Vector3.UP * 0.2, away.rotated(Vector3.UP, 0.9), 1.3)
	await game._seconds(0.3)
	return game._state.held_prop(game._me) == mug.prop_id
