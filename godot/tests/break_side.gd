extends RefCounted
## Side test of the breakable mugs (plan_playtest_eda.md, C5): a mug put down or dropped a little stays whole, one that
## falls from the hands' height breaks into its pieces and spills its tea, a friend says a word, a thrown mug breaks,
## the kettle clangs and stays whole, and the tea worktop works on with the mugs that are left (`--side-test`, see
## `clubhouse_game.gd`).

const PIECES: int = 8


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
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	var tea: TeaState = state.tea
	var view: TeaView = game._tea_view
	var reactions: RoomReactions = game._room_reactions
	var center: Vector3 = game._room.table_center()
	var spot: Vector3 = Vector3(center.x + 2.3, 0.0, center.z + 2.3)
	var mug: PropBody = game._props["mug_2"]
	var upright: Basis = mug.global_basis
	if not mug.breakable or (game._props["kettle"] as PropBody).breakable or MugShards.mug_number(mug.mesh_names[0]) != 2:
		problems.append("the mug is not breakable, the kettle is, or the mug's number is not read (%d)" % MugShards.mug_number(mug.mesh_names[0]))
	var pieces: Dictionary[int, Array] = MugShards.load_all()
	for number: int in range(4):
		if (pieces.get(number, []) as Array).size() != PIECES:
			problems.append("mug %d has %d pieces in the model, not %d" % [number, (pieces.get(number, []) as Array).size(), PIECES])

	# 1. Put down, and dropped from 25 cm: whole.
	tea.mugs["mug_2"]["level"] = 1.0
	tea.mugs["mug_2"]["steep"] = TeaState.STEEP_SEC
	tea.mugs["mug_2"]["heat"] = 1.0
	tea.mugs["mug_2"]["bag"] = true
	mug.put_on(spot, 0.0)
	await game._seconds(0.6)
	mug.set_down(Transform3D(upright, spot + Vector3.UP * (mug.rest_offset + 0.25)), false)
	await game._seconds(0.9)
	if not state.prop_exists("mug_2") or not game._shards.is_empty():
		problems.append("a mug put down or dropped from 25 cm broke")
		return problems

	# 2. From 1.3 m: it breaks into its pieces, the tea and the bag are gone, a friend says a word.
	tea.mugs["mug_2"]["level"] = 1.0
	var spills: int = int(view.sounds_played.get(&"spill", 0))
	mug.set_down(Transform3D(upright, spot + Vector3.UP * (mug.rest_offset + 1.3)), false)
	await game._seconds(1.5)
	if state.prop_exists("mug_2") or game._props.has("mug_2") or game._shards.size() != PIECES:
		problems.append("a mug that fell 1.3 m did not break into %d pieces (exists %s, %d pieces)" % [PIECES, state.prop_exists("mug_2"), game._shards.size()])
		return problems
	if tea.level("mug_2") > 0.0 or tea.has_bag("mug_2") or view.mug_ids().has("mug_2") or view.look_of("mug_2") != null:
		problems.append("the broken mug still has tea (%.2f), a bag (%s) or a place at the worktop" % [tea.level("mug_2"), tea.has_bag("mug_2")])
	if int(view.sounds_played.get(&"mug_break", 0)) != 1 or int(view.sounds_played.get(&"spill", 0)) <= spills:
		problems.append("the breaking mug was not heard (break %d, spill %d -> %d)" % [
				int(view.sounds_played.get(&"mug_break", 0)), spills, int(view.sounds_played.get(&"spill", 0))])
	var said: Dictionary = reactions.history[reactions.history.size() - 1] if not reactions.history.is_empty() else {}
	if String(said.get("event", "")) != "mug_broke":
		problems.append("nobody says a word about the broken mug (last %s)" % [said])
	var far: int = 0
	var middle: Vector3 = Vector3.ZERO
	for shard: RigidBody3D in game._shards:
		var at: Vector3 = shard.global_transform * (shard.get_meta(&"center", Vector3.ZERO) as Vector3)
		middle += at / float(game._shards.size())
		if at.y < -0.05 or Vector2(at.x - spot.x, at.z - spot.z).length() > 2.5:
			far += 1
	if far > 0:
		problems.append("%d pieces of the mug flew out of the room or far from where it broke" % far)
	await game._stand_and_look(middle, Vector3(-1.0, 0.0, -1.0), 0.9)
	await game._seconds(0.3)
	await game._shot("break_mug_pieces", true)

	# 3. The kettle from the same height: it clangs and stays whole.
	var kettle: PropBody = game._props["kettle"]
	kettle.set_down(Transform3D(kettle.global_basis, spot + Vector3(0.5, kettle.rest_offset + 1.3, 0.0)), false)
	await game._seconds(1.2)
	if not state.prop_exists("kettle") or game.kettle_clangs < 1 or int(view.sounds_played.get(&"kettle_clang", 0)) < 1:
		problems.append("the dropped kettle broke or did not clang (exists %s, clangs %d)" % [state.prop_exists("kettle"), game.kettle_clangs])

	# 4. Thrown by hand at the wall: whole in the hand, broken after the throw.
	var thrown: PropBody = game._props["mug_3"]
	player.place_at(spot, Vector3(1.0, 0.0, 0.3).normalized())
	thrown.put_on(spot + Vector3(0.6, 0.0, 0.2), 0.0)
	await game._seconds(0.5)
	if not state.request_pick_up(game._me, "mug_3"):
		problems.append("the mug on the floor cannot be picked up")
		return problems
	player.look_at_point(player.eye_position() + Vector3(1.0, 0.0, 0.3))
	await game._seconds(0.8)
	if not state.prop_exists("mug_3"):
		problems.append("the mug broke in the hand")
		return problems
	game._throw_press = game.THROW_HOLD_SEC + 0.05
	game.left_released()
	await game._seconds(2.0)
	if state.prop_exists("mug_3") or game._shards.size() != PIECES * 2:
		problems.append("the thrown mug did not break (exists %s, %d pieces in the room)" % [state.prop_exists("mug_3"), game._shards.size()])
	await game._shot("break_mug_thrown", true)

	# 5. The worktop with the two mugs that are left: its hints and its pointer work on.
	game._enter_station(game._tea_station)
	await game._seconds(1.5)
	if view.mug_ids().size() != 2 or String(game._tea_station.prompt()).is_empty():
		problems.append("at the worktop %d mugs are left and the keys read '%s'" % [view.mug_ids().size(), game._tea_station.prompt()])
	await game._shot("break_worktop", true)
	game._leave_station()
	await game._seconds(0.5)
	print("BREAK said: %s" % [reactions.history])
	return problems
