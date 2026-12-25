extends RefCounted
## Side test of the mugs at the card table: a mug put into the cards goes to a place outside them, and a seated
## player drinks from a mug that stands on the table, which then stands where it stood (`--side-test`, see
## `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	var center: Vector3 = game._room.table_center()
	var mug: PropBody = null
	for prop_id: String in game._props:
		if (game._props[prop_id] as PropBody).kind == ClubhouseState.KIND_MUG:
			mug = game._props[prop_id]
			break
	if mug == null:
		return PackedStringArray(["there is no mug in the room"])

	# 1. Places: a point in a row of cards and the table's middle lead to the ring; a point off the table stays.
	for aimed: Vector3 in [center + Vector3(0.0, 0.0, 0.44), center, center + Vector3(-0.2, 0.0, 0.3)]:
		var place: Vector3 = game._table_vessel_place(mug, aimed, player)
		var flat: Vector2 = Vector2(place.x - center.x, place.z - center.z)
		if absf(flat.length() - game.TABLE_VESSEL_RING) > 0.01:
			problems.append("a mug aimed at %s stands %.2f m from the middle, not on the ring" % [aimed - center, flat.length()])
		# Inside a row: within 0.30 m of a seat's axis and nearer than 0.51 m (plus the mug's own radius).
		var across: float = minf(absf(flat.x), absf(flat.y))
		var along: float = maxf(absf(flat.x), absf(flat.y))
		if across < 0.30 + 0.045 and along < 0.51 + 0.045:
			problems.append("the place %s is in a row of cards" % flat)
	var shelf: Vector3 = center + Vector3(3.0, 0.2, 0.0)
	if game._table_vessel_place(mug, shelf, player) != shelf:
		problems.append("a mug put down off the table was moved")

	# 2. Heat: hot water warms the mug, it cools with time, and the steam follows the heat (not the level).
	var tea: TeaState = state.tea
	var cup: Dictionary = tea.mugs[mug.prop_id]
	var kept: Dictionary = tea.snapshot()
	tea.kettle_spot = TeaState.LOOSE
	tea.water = 1.0
	tea.heat = 1.0
	tea.pour(mug.prop_id, TeaState.POUR_SEC)
	if tea.mug_heat(mug.prop_id) < 0.99 or tea.mug_steam(mug.prop_id) < 0.99:
		problems.append("a mug of boiling water has heat %.2f, steam %.2f" % [tea.mug_heat(mug.prop_id), tea.mug_steam(mug.prop_id)])
	tea.tick(TeaState.MUG_COOL_SEC * 0.5, 0.0)
	if absf(tea.mug_heat(mug.prop_id) - 0.5) > 0.01 or tea.mug_steam(mug.prop_id) <= 0.0:
		problems.append("after half the cooling time the mug has heat %.2f, steam %.2f" % [tea.mug_heat(mug.prop_id), tea.mug_steam(mug.prop_id)])
	tea.tick(TeaState.MUG_COOL_SEC * 0.25, 0.0)
	if tea.mug_steam(mug.prop_id) > 0.0 or tea.level(mug.prop_id) < 0.99:
		problems.append("a full mug of cold tea still steams (%.2f)" % tea.mug_steam(mug.prop_id))
	# Cold water can be poured too; a bag steeps in it, at a fifth of the speed.
	tea.restore(kept)
	tea.kettle_spot = TeaState.LOOSE
	tea.water = 1.0
	tea.heat = 0.0
	if not tea.pour(mug.prop_id, TeaState.POUR_SEC) or tea.level(mug.prop_id) < 0.99:
		problems.append("cold water cannot be poured (level %.2f)" % tea.level(mug.prop_id))
	tea.mugs[mug.prop_id]["bag"] = true
	tea.tick(TeaState.STEEP_SEC, 0.0)
	if absf(tea.strength(mug.prop_id) - TeaState.COLD_STEEP) > 0.01:
		problems.append("in cold water the tea is %.2f strong after the steeping time (%.2f)" % [tea.strength(mug.prop_id), TeaState.COLD_STEEP])
	tea.restore(kept)
	cup = tea.mugs[mug.prop_id]

	# 3. A sip from the chair; the steam on the way.
	var home: Vector3 = game._table_vessel_place(mug, center + Vector3(0.3, 0.0, 0.5), player)
	mug.put_on(home, 0.0, true)
	cup["level"] = 1.0
	cup["bag"] = false
	cup["heat"] = 0.0
	player.place_at(center + Vector3(0.75, 0.0, 1.35), Vector3.FORWARD)
	player.look_at_point(home)
	await game._seconds(1.6)
	var steam: CPUParticles3D = game._tea_view._cups[mug.prop_id]["steam"]
	if steam.emitting:
		problems.append("the mug of cold tea steams on the table")
	await game._shot("mug_cold", true)
	cup["heat"] = 1.0
	await game._seconds(2.2)
	if not steam.emitting:
		problems.append("the mug of hot tea does not steam")
	await game._shot("mug_hot", true)
	game._test_real_seat = true
	if state.request_table_sip(1, mug.prop_id):
		problems.append("a standing player drank from the mug on the table")
	state.request_sit(1, "south")
	await game._seconds(0.8)
	var stood: Transform3D = mug.global_transform
	if not state.request_table_sip(1, mug.prop_id):
		problems.append("the seated player cannot drink from the mug on the table (seat '%s', level %.2f)" % [state.seat_of(1), state.tea.level(mug.prop_id)])
	if absf(state.tea.level(mug.prop_id) - (1.0 - 1.0 / TeaState.SIPS)) > 0.001:
		problems.append("one sip left %.3f in the mug" % state.tea.level(mug.prop_id))
	await game._seconds(game.SIP_UP_SEC + 0.3)
	var lifted: float = mug.global_position.y - stood.origin.y
	if lifted < 0.2:
		problems.append("the mug rose only %.2f m for the sip" % lifted)
	await game._shot("mug_sip", true)
	await game._seconds(game.SIP_DRINK_SEC + game.SIP_DOWN_SEC + 0.6)
	if mug.global_position.distance_to(stood.origin) > 0.002:
		problems.append("after the sip the mug stands %.3f m from its place" % mug.global_position.distance_to(stood.origin))
	await game._shot("mug_back", true)
	print("MUG ring %.2f, rose %.2f, left %.2f" % [Vector2(home.x - center.x, home.z - center.z).length(), lifted, state.tea.level(mug.prop_id)])
	return problems
