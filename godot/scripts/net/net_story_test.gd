class_name NetStoryTest
extends RefCounted
## What the copies of `NetAutotest` play: every step is done by one player and seen by all.

var t: NetAutotest = null
var g: Node = null
var me: int = 1


func _init(test: NetAutotest) -> void:
	t = test
	g = test.game
	me = Net.my_id()


## `part`: "clubhouse", "cards", ... or "" for everything. Parts run alone so that several can run side by side.
func run(part: String = "") -> void:
	await t.until("the others are seen", func() -> bool:
		for id: int in others():
			if body_of(id) == null or not body_of(id).visible:
				return false
		return true, 60.0)          # who skipped the arrival waits for the others
	await t.together("start")
	if part.is_empty() or part == "clubhouse":
		await clubhouse()
	if part.is_empty() or part == "tea":
		await tea()
	if part.is_empty() or part == "cards":
		await cards()
	var dark: NetNightTest = NetNightTest.new(t) if self is not NetNightTest else null
	match part:
		"":
			await dark.evening_turn()
			await dark.crate()
			await dark.the_fight(0)
		"night":
			await dark.evening_turn()
		"leave":
			await leaving()
		"crate":
			await dark.skip_to_sealed()
			await dark.crate()
		"fight", "death", "lost":
			await dark.skip_to_call()
			await dark.the_fight({"fight": 0, "death": 1, "lost": Net.players.size()}[part])


func others() -> Array[int]:
	var out: Array[int] = []
	for id: int in Net.ids():
		if id != me:
			out.append(id)
	return out


func state() -> ClubhouseState:
	return g.get("_state")


func player() -> PlayerController:
	return g.get("_player")


func body_of(id: int) -> PlayerController:
	return (g.get("_participants") as Dictionary).get(id)


func clubhouse() -> void:
	await t.shot("start")
	for id: int in others():
		t.check(body_of(id).global_position.distance_to(player().global_position) > 0.45, "player %d stands apart" % id)

	# Player 2 switches the floor lamp, the host opens a drawer.
	if me == 2:
		state().request_toggle_switch(me, "floor_lamp")
	elif me == 1:
		state().request_toggle_drawer(me, 2)
	await t.until("the lamp is on everywhere", func() -> bool: return state().switches["floor_lamp"])
	await t.until("the drawer is open everywhere", func() -> bool: return state().drawers[2])

	# Player 2 carries a log about.
	var log_id: String = ""
	var top: float = -1.0
	for id: String in (g.get("_props") as Dictionary):
		var height: float = ((g.get("_props") as Dictionary)[id] as PropBody).global_position.y
		if state().prop_kind(id) == ClubhouseState.KIND_LOG and height > top + 0.01:
			log_id = id
			top = height
	var wood: PropBody = (g.get("_props") as Dictionary)[log_id]
	var lay: Vector3 = wood.global_position
	await t.together("log")
	if me == 2:
		player().place_at(Vector3(lay.x - 0.35, 0.0, lay.z - 0.85), Vector3.BACK)
		player().look_at_point(lay)
		await t.wait(0.3)
		state().request_pick_up(me, log_id)
	await t.until("player 2 holds the log", func() -> bool: return state().held_prop(2) == log_id)
	await t.wait(1.2)
	var hands: Vector3 = body_of(2).hands().global_position
	t.check(wood.global_position.distance_to(hands) < 0.35, "the log is in the hands of player 2 (%.2f m)" % wood.global_position.distance_to(hands))
	await t.shot("log")
	await t.together("log held")
	if me == 2:
		player().look_at_point(Vector3(0.0, 1.2, 0.0))
		await t.wait(0.2)
		state().request_release(me, ClubhouseState.RELEASE_THROW)
	await t.until("the log flies", func() -> bool: return state().held_prop(2).is_empty())
	await t.wait(2.5)
	t.check(wood.global_position.distance_to(lay) > 0.3 and wood.global_position.y < 1.2, "the log lies elsewhere")
	t.say("log at %s" % wood.global_position)

	# The fire, the door, the vase and its key.
	await t.together("fire")
	if me == Net.players.size():
		state().request_light_stove(me)
	await t.until("the fire burns everywhere", func() -> bool: return state().stove_lit)
	if me == 2:
		g.call("toggle_door")
	await t.until("the door is open everywhere", func() -> bool: return (g.get("_room") as ClubhouseRoom).get_door_open() > 0.95)
	await t.together("door open")
	if me == 2:
		g.call("toggle_door")
	await t.until("the door is shut everywhere", func() -> bool: return (g.get("_room") as ClubhouseRoom).get_door_open() < 0.05)
	if me == 1:
		state().report_broken("vase")
	await t.until("the key lies there", func() -> bool: return g.get("_vase_key_body") != null)
	await t.wait(1.0)
	if me == 2:
		g.call("take_crate_key")
	await t.until("somebody has the key", func() -> bool: return g.call("has_crate_key"))

	# Messages. The others see the phone in the hand.
	await t.together("sms")
	if me == 2:
		player().place_at(Vector3(-0.6, 0.0, 2.6), Vector3.BACK)
		g.call("_phone_up")
	elif me == 1:
		player().place_at(Vector3(-0.6, 0.0, 3.7), Vector3.FORWARD)
	await t.wait(1.2)
	await t.shot("phone")
	var messages: MessageThreads = (g.get("_phone") as PhoneCarry).device.os.messages
	if me == 2:
		messages.send_text("pm_1", "Ahoj, žluťoučký kůň")
	if me == 1:
		await t.until("the text came", func() -> bool: return messages.unread("pm_2") == 1)

	# One player at the arcade at a time.
	await t.together("arcade")
	if me == 2:
		g.call("_enter_station", g.get("_arcade"))
	await t.until("player 2 stands at the arcade", func() -> bool: return int((g.get("_station_users") as Dictionary).get(&"arcade", 0)) == 2)
	if me == 1:
		g.call("_enter_station", g.get("_arcade"))
		await t.wait(0.5)
		t.check(g.get("_station") == null, "the arcade is taken")
	await t.together("arcade seen")
	if me == 2:
		g.call("_leave_station")
	await t.until("the arcade is free", func() -> bool: return not (g.get("_station_users") as Dictionary).has(&"arcade"))
	await t.together("end of the clubhouse")


## The last player makes tea from the empty kettle to the first sip; everybody has the same water, heat and tea.
func tea() -> void:
	await t.together("tea")
	var cook: int = Net.players.size()
	var at_work: bool = me == cook
	var pot: TeaState = state().tea
	var anchors: Dictionary = (g.get("_room") as ClubhouseRoom).data["anchors"]
	var props: Dictionary = g.get("_props")
	var station: TeaStation = g.get("_tea_station")
	# On foot first: the cabinet's door.
	var frame: Transform3D = ClubhouseRoom.transform_from(anchors["tea_counter"])
	if at_work:
		player().place_at(Vector3(-3.03, 0.0, -3.42), Vector3.LEFT)
		player().look_at_point(frame * Vector3(-0.54, 0.80, 0.25))
		await t.wait(0.4)
		g.call("_act", player(), &"interact")
	await t.until("the cabinet is open everywhere", func() -> bool: return pot.door_open)
	if at_work:
		player().look_at_point(frame * Vector3(-0.1, 0.1, 0.35))
		await t.wait(0.3)
		g.call("_enter_station", station)
	await t.until("the worktop is taken", func() -> bool: return station.is_focused() if at_work else bool(g.call("_station_busy", &"tea")))
	if at_work:
		state().request_pick_up(me, "kettle")
	await t.until("the cook has the kettle", func() -> bool: return state().held_prop(cook) == "kettle")
	if at_work:
		state().request_set_down(me, ClubhouseRoom.transform_from(anchors["kettle_sink"]), TeaState.SPOT_SINK)
		state().request_tea_tap(me, true)
	await t.until("water runs into the kettle", func() -> bool: return pot.tap_on and pot.kettle_spot == TeaState.SPOT_SINK and pot.water > 0.1)
	await t.shot("tea_water")
	await t.until("the kettle is full everywhere", func() -> bool: return pot.water > 0.99 and not pot.tap_on)
	var sink: Vector3 = ClubhouseRoom.transform_from(anchors["kettle_sink"]).origin
	t.check((props["kettle"] as PropBody).global_position.distance_to(sink) < 0.03, "the kettle stands under the tap")
	await t.together("kettle full")
	if at_work:
		state().request_pick_up(me, "kettle")
		await t.wait(0.3)
		g.call("_leave_station")
	await t.until("the cook carries the kettle", func() -> bool: return state().held_prop(cook) == "kettle")
	await t.until("the worktop is free", func() -> bool: return not station.is_focused() and not bool(g.call("_station_busy", &"tea")))
	if at_work:
		state().request_set_down(me, ClubhouseRoom.transform_from(anchors["kettle_stove"]), TeaState.SPOT_STOVE)
	if me == 1:
		state().stove.make_burning()
	await t.until("the kettle warms up", func() -> bool: return pot.kettle_spot == TeaState.SPOT_STOVE and pot.heat > 0.05)
	await t.together("warm")
	if me == 1:
		pot.heat = 0.97
	await t.until("the kettle whistles everywhere", func() -> bool: return pot.whistles())
	await t.together("whistles")
	if at_work:
		state().request_pick_up(me, "kettle")
		state().request_tea_door(me, true)
		state().request_tea_box(me, true)
		state().request_tea_lid(me, true)
		await t.wait(0.4)
		state().request_tea_bag(me, "mug_2", true)
	await t.until("a bag is in the mug", func() -> bool: return pot.has_bag("mug_2") and pot.box_open)
	while at_work and pot.level("mug_2") < 0.999 and state().request_tea_pour(me, "mug_2", 0.1):
		await t.wait(0.1)
	await t.until("the mug is full everywhere", func() -> bool: return pot.level("mug_2") > 0.99)
	t.check(not pot.can_sip("mug_2"), "not to be drunk with the bag in it")
	await t.together("steeping")
	if me == 1:
		pot.mugs["mug_2"]["steep"] = TeaState.STEEP_SEC
	await t.until("the tea is good everywhere", func() -> bool: return pot.strength("mug_2") >= 1.0)
	if at_work:
		state().request_tea_bag(me, "mug_2", false)
		state().request_release(me, ClubhouseState.RELEASE_PUT)
	await t.until("the bag is out", func() -> bool: return not pot.has_bag("mug_2") and pot.bags_used == 1 and state().held_prop(cook).is_empty())
	await t.together("bag out")
	var sips: Array[int] = [0]
	state().tea_sipped.connect(func(who: int, _mug: String) -> void: sips[0] += 1 if who == cook else 0)
	if at_work:
		player().place_at(Vector3(-2.75, 0.0, -3.42), Vector3.LEFT)
		await t.wait(0.3)
		state().request_pick_up(me, "mug_2")
		await t.wait(0.6)
		state().request_tea_sip(me)
	await t.until("everybody sees the sip", func() -> bool: return sips[0] == 1 and pot.level("mug_2") < 0.9)
	await t.wait(0.9)
	t.check((props["mug_2"] as PropBody).global_position.distance_to(body_of(cook).eye_position()) < 0.5, "the mug is at the mouth")
	await t.shot("tea_sip")
	await t.wait(1.2)
	# The mug goes back on the worktop, on foot, and stands there for everybody.
	if at_work:
		player().place_at(Vector3(-3.03, 0.0, -3.42), Vector3.LEFT)
		player().look_at_point(frame * Vector3(-0.1, 0.0, 0.40))
		await t.wait(0.4)
		g.call("_act", player(), &"primary")
	await t.until("the hands are free again", func() -> bool: return state().held_prop(cook).is_empty())
	await t.wait(0.8)
	var mug: PropBody = props["mug_2"]
	var off: float = INF
	for place: Transform3D in station.get("_places"):
		off = minf(off, (frame * place.origin).distance_to(mug.global_position))
	print("NET the mug is %.3f m from its place, upright %.3f" % [off, mug.uprightness()])
	t.check(off < 0.01 and mug.uprightness() > 0.99, "the mug stands in a place on the worktop (%.3f m off)" % off)
	await t.shot("tea_done")

	# A sip from the chair (play test with Eda, A5): the mug stands on the table, the cook sits down and drinks from
	# it without taking it; everybody sees the mug go up and back.
	var worktop: Transform3D = mug.global_transform
	var table: Vector3 = (g.get("_room") as ClubhouseRoom).table_center()
	var on_table: Vector3 = table + Vector3(0.45, 0.0, 0.45)
	if me == 1:
		mug.put_on(on_table, 0.0, true)
	await t.until("the mug stands on the table", func() -> bool: return Vector2(mug.global_position.x - on_table.x, mug.global_position.z - on_table.z).length() < 0.03)
	if at_work:
		state().request_sit(me, "south")
	await t.until("the cook sits", func() -> bool: return state().seat_of(cook) == "south")
	await t.together("cook seated")
	var stood: Vector3 = mug.global_position
	if at_work:
		state().request_table_sip(me, "mug_2")
	await t.until("everybody sees the sip from the chair", func() -> bool: return sips[0] == 2)
	await t.wait(0.9)
	print("NET the mug on the table rose %.2f m for the sip" % (mug.global_position.y - stood.y))
	t.check(mug.global_position.y - stood.y > 0.15, "the mug on the table goes up for the sip (%.2f m)" % (mug.global_position.y - stood.y))
	await t.shot("tea_table_sip")
	await t.wait(1.6)
	t.check(mug.global_position.distance_to(stood) < 0.02, "after the sip the mug is back at its place on the table (%.3f m off)" % mug.global_position.distance_to(stood))
	if at_work:
		state().request_stand(me)
	if me == 1:
		mug.set_down(worktop, true)
	await t.until("the cook is up and the mug back on the worktop", func() -> bool: return state().seat_of(cook).is_empty() and mug.global_position.distance_to(worktop.origin) < 0.03)
	await t.together("table sip")


## The box goes to the table, all sit down, the last player pulls the lid off, and a whole round is played with
## a brain for each player. Nobody may learn another player's cards.
func cards() -> void:
	await sit_and_open()
	await t.together("cards out")
	var table: CardTable = g.get("_card_table")
	var rules: CardGameRules = g.get("_card_rules")
	var last: int = Net.players.size()
	table.pace = 4.0
	var seat: int = table.local_seat
	var brain: CardGameAI = CardGameAI.new(seat, rules.seat_count, 100 + me, {"call_at": 9, "max_unknown": 1, "patience": 2}, rules.config)
	rules.happened.connect(brain.observe)
	var strange: Array[String] = []
	rules.secret.connect(func(to: int, event: Dictionary) -> void:
		if to == seat:
			brain.learn(event)
		elif rules is CardRulesMirror:
			strange.append(JSON.stringify(event)))
	var events: Dictionary[String, int] = {}
	rules.happened.connect(func(event: Dictionary) -> void:
		events[String(event["type"])] = int(events.get(String(event["type"]), 0)) + 1)
	var end: int = Time.get_ticks_msec() + 60000
	var pictured: bool = false
	while not events.has("score_written") and Time.get_ticks_msec() < end:
		await t.wait(0.2)
		var by_hand: String = String({CardGameRules.Phase.BOXED: "shuffle", CardGameRules.Phase.DEAL: "deal",
				CardGameRules.Phase.SCORE: "write_score"}.get(rules.phase, ""))
		if not by_hand.is_empty():
			if me == last:
				rules.request(seat, {"cmd": by_hand})
			continue
		if not pictured and rules.phase == CardGameRules.Phase.PLAY:
			pictured = true
			await t.shot("cards_play")
		var command: Dictionary = brain.next_command(rules.view_for(seat))
		if not command.is_empty():
			rules.request(seat, command)
	t.say("events " + JSON.stringify(events))
	t.check(events.has("score_written"), "a whole round was played (phase %d, step %d)" % [rules.phase, rules.step])
	t.check(strange.is_empty(), "no secrets of others: " + "; ".join(strange))
	if rules is CardRulesMirror:
		var hidden: bool = true
		for card: int in rules._deck:
			hidden = hidden and card == CardDeck.NO_CARD
		t.check(hidden, "the deck is unknown here")
	await t.together("round over")
	await t.wait(0.5)
	await t.shot("cards_score")


## The last player drops out in the middle of a card game: the rest play on. Then the host goes: the others land in
## the menu, which says why.
func leaving() -> void:
	var everybody: int = Net.players.size()
	var gone: int = everybody
	await sit_and_open()
	await t.together("cards are out")
	if me == gone:
		await t.wait(0.5)
		return
	await t.until("player %d is gone" % gone, func() -> bool: return body_of(gone) == null and not Net.players.has(gone), 30.0)
	await t.wait(1.0)
	t.check((g.get("_card_table") as CardTable).is_open(), "the card game goes on")
	t.check(state().seat_of(gone).is_empty(), "their chair is free")
	t.count = everybody - 1
	if me != 1:
		await t.wait(0.2)
		Net.to_host(&"beat", ["the rest is here", me])
		await t.until("back in the menu", func() -> bool:
			return t.get_tree().current_scene != null and t.get_tree().current_scene.name.begins_with("Title"), 40.0)
		t.check(not NetLobby.last_words.is_empty() or not Net.is_on(), "the menu knows why: '%s'" % NetLobby.last_words)
	elif everybody > 2:
		await t.together("the rest is here")


func sit_and_open() -> void:
	await t.together("cards")
	var table: CardTable = g.get("_card_table")
	var room: ClubhouseRoom = g.get("_room")
	var seats: Array = Array(room.seat_ids())
	if me == 1:
		var box: PropBody = (g.get("_props") as Dictionary)[g.get("CARD_BOX_ID")]
		box.freeze = false
		box.linear_velocity = Vector3.ZERO
		box.angular_velocity = Vector3.ZERO
		box.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), room.table_center() + Vector3.UP * 0.05)
	await t.until("the box is on the table", func() -> bool: return table.box_on_table())
	state().request_sit(me, seats[me - 1])
	await t.until("all sit", func() -> bool: return state().seated().size() == Net.players.size())
	await t.wait(1.0)
	var last: int = Net.players.size()
	if me == last:
		g.call("_enter_focus")
	await t.wait(1.5)
	if me == last:
		if table.mirror:
			table.net_out.emit(&"lid_grab", [], 0)
			table.net_out.emit(&"lid_off", [], 0)
		else:
			table.open_requested.emit()
	await t.until("the game is open", func() -> bool: return table.is_open())
	var rules: CardGameRules = g.get("_card_rules")
	t.check(rules.seat_count == Net.players.size(), "every player has a seat")
	await t.wait(0.8)
	if me == last:
		table.activate(table.target_of_kind("box"))
	await t.until("the game is laid out", func() -> bool: return table._deck_travel >= 1.0 and not table._deck_lifting())
	await t.shot("cards_out")
