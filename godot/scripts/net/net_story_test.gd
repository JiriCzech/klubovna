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


func run() -> void:
	await clubhouse()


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
	await t.until("the others are seen", func() -> bool:
		for id: int in others():
			if body_of(id) == null or not body_of(id).visible:
				return false
		return true)
	await t.together("start")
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
