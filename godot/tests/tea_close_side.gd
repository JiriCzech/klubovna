extends RefCounted
## Side test of the tea things for a player who stands right at the worktop, as people do: nothing may be pushed over,
## off the worktop or into the sink while things are taken, moved and put down, and a kettle put into the sink by any
## way can be filled. Also what can be done there on foot: the cabinet's door, the tea, the tap (`--side-test`, see
## `clubhouse_game.gd`).

const NEAR_X: float = -3.03                 # as near as the worktop lets a player

var _problems: PackedStringArray = PackedStringArray()
var _game: Control = null
var _station: TeaStation = null
var _view: TeaView = null
var _state: ClubhouseState = null
var _frame: Transform3D = Transform3D.IDENTITY


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	_game = game
	_station = game._tea_station
	_view = game._tea_view
	_state = game._state
	_frame = ClubhouseRoom.transform_from(game._room.data["anchors"]["tea_counter"])
	game._probe_input = true
	var player: PlayerController = game._player
	player.place_at(Vector3(NEAR_X, 0.0, -3.42), Vector3.LEFT)
	player.look_at_point(_frame * Vector3(-0.15, 0.0, 0.30))
	await game._seconds(0.5)
	_where("at the start")

	# On foot: the kettle into the hands, a look over the worktop with it.
	_state.request_pick_up(1, "kettle")
	await game._seconds(0.6)
	for at: Vector3 in [Vector3(-0.35, 0.05, 0.30), Vector3(-0.6, 0.05, 0.25), Vector3(-0.2, 0.05, 0.40), Vector3(0.34, -0.05, 0.30)]:
		player.look_at_point(_frame * at)
		await game._seconds(0.5)
	_where("after a look over the worktop with the kettle")
	await game._shot("close_1_kettle", true)
	# Put down where one looks: into the sink.
	_put()
	await game._seconds(0.8)
	_where("the kettle put into the sink on foot")
	await game._shot("close_2_in_sink", true)
	_key(KEY_E)
	await game._seconds(0.8)
	await game._shot("close_3_station", true)
	_state.request_tea_tap(1, true)
	await game._seconds(2.0)
	print("CLOSE the kettle in the sink has %.2f of its water, place '%s'" % [_state.tea.water, _state.tea.kettle_spot])
	_check(_state.tea.water > 0.2, "a kettle put into the sink on foot does not fill")
	await game._shot("close_4_tap", true)
	_state.request_tea_tap(1, false)

	# In the hand game: every mug up and back, then all of them put down where the pointer is, one after another.
	for mug: String in ["mug_1", "mug_0", "mug_2", "mug_3"]:
		_state.request_pick_up(1, mug)
		await game._seconds(0.5)
		_station.put_back()
		await game._seconds(0.5)
		_where("after %s was in the hand" % mug)
	for mug: String in ["mug_1", "mug_0", "mug_2", "mug_3"]:
		_state.request_pick_up(1, mug)
		await game._seconds(0.4)
		_station.move_pointer_to(_station._camera().unproject_position(_frame * Vector3(-0.5, 0.05, 0.3)))
		_station.press()
		_station.release()
		await game._seconds(0.5)
	_where("after all mugs were put to the teapot")
	_apart()
	await game._shot("close_5_mugs", true)
	_key(KEY_E)
	await game._seconds(0.8)

	# On foot: the cabinet, the tea, the tap.
	_look(Vector3(-0.54, 0.80, 0.25))
	await game._seconds(0.3)
	_prompt("at the cabinet", "[E] Otevřít skříňku")
	game._act(player, game.VERB_INTERACT)
	await game._seconds(0.7)
	_check(_state.tea.door_open, "the cabinet does not open on foot")
	player.look_at_point(game._room.devices.part_center("tea_box"))
	await game._seconds(0.3)
	_prompt("at the tea in the cabinet", "[LTM] Vyndat čaj")
	await game._shot("close_6_cabinet", true)
	game._act(player, game.VERB_PRIMARY)
	await game._seconds(0.8)
	_check(_state.tea.box_out, "the tea does not come out on foot")
	_look(Vector3(-0.54, 0.95, 0.10))
	await game._seconds(0.3)
	_prompt("into the open cabinet", "[E] Zavřít skříňku")
	game._act(player, game.VERB_INTERACT)
	await game._seconds(0.6)
	_check(not _state.tea.door_open, "the cabinet does not shut on foot")
	_look(Vector3(0.34, 0.15, 0.12))
	await game._seconds(0.3)
	_prompt("at the tap", "[LTM] Pustit vodu")
	_look(Vector3(-0.35, 0.05, 0.26))
	await game._seconds(0.3)
	await game._shot("close_7_foot", true)

	# A mug taken away with the bag in it: [E] takes the bag out, wherever one is. Put down away from the worktop it
	# stands, upright, on what is under the hands.
	_state.tea.mugs["mug_0"]["level"] = 1.0
	_state.tea.mugs["mug_0"]["bag"] = true
	_state.request_pick_up(1, "mug_0")
	player.place_at(Vector3(-1.6, 0.0, -2.0), Vector3(1.0, 0.0, 1.0))
	await game._seconds(0.6)
	_prompt("with a bag in the mug in the hand", "[E] Vytáhnout pytlík")
	game._act(player, game.VERB_INTERACT)
	await game._seconds(0.3)
	_prompt("with the bag out", "[E] Napít se")
	var table: Vector3 = game._room.table_center()
	player.place_at(Vector3(table.x - 1.15, 0.0, table.z), Vector3.RIGHT)
	player.look_at_point(table + Vector3(-0.35, 0.0, 0.1))
	await game._seconds(0.6)
	_prompt("over the table with the mug", "[LTM] Postavit")
	game._act(player, game.VERB_PRIMARY)
	await game._seconds(0.5)
	var on_table: PropBody = game._props["mug_0"]
	print("CLOSE the mug on the table at %.2v, table top at %.2v, upright %.2f" % [on_table.global_position, table, on_table.uprightness()])
	_check(on_table.uprightness() > 0.98 and absf(on_table.global_position.y - table.y) < 0.03, "the mug does not stand on the table")
	await game._shot("close_8_table", true)

	# A mug that lies on the floor is back when somebody steps up to the worktop; the one on the table stays there.
	player.place_at(Vector3(NEAR_X, 0.0, -3.42), Vector3.LEFT)
	var lost: PropBody = game._props["mug_3"]
	lost.stop_carry(Vector3.ZERO)
	lost.global_transform = Transform3D(Basis(Vector3.RIGHT, 1.5), _frame * Vector3(0.0, -0.7, 0.9))
	await game._seconds(0.5)
	_look(Vector3(-0.2, 0.0, 0.5))
	await game._seconds(0.2)
	_key(KEY_E)
	await game._seconds(0.6)
	_check(on_table.uprightness() > 0.98 and absf(on_table.global_position.y - table.y) < 0.03, "the mug on the table was tidied away")
	_state.request_pick_up(1, "mug_0")
	await game._seconds(0.5)
	_station.put_back()
	await game._seconds(0.5)
	_where("after a mug lay on the floor")
	return _problems


@warning_ignore("unsafe_property_access", "unsafe_method_access")
func _look(at: Vector3) -> void:
	_game._player.look_at_point(_frame * at)


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _prompt(where: String, expected: String) -> void:
	var said: String = _game._prompt_text(_game._options(_game._player))
	print("CLOSE %s: '%s'" % [where, said])
	_check(said.contains(expected), "%s the prompt is '%s', not '%s'" % [where, said, expected])


## No two of the things stand in one another.
@warning_ignore("unsafe_property_access")
func _apart() -> void:
	var things: Array[String] = ["kettle", "mug_0", "mug_1", "mug_2", "mug_3"]
	for one: int in range(things.size()):
		for other: int in range(one + 1, things.size()):
			var away: float = (_game._props[things[one]] as Node3D).global_position.distance_to((_game._props[things[other]] as Node3D).global_position)
			_check(away > 0.08, "%s and %s stand %.0f mm apart" % [things[one], things[other], away * 1000.0])


## Tells where the tea things are and complains about those that lie or are not at the worktop any more.
@warning_ignore("unsafe_property_access")
func _where(when: String) -> void:
	var parts: PackedStringArray = PackedStringArray()
	for prop_id: String in ["kettle", "mug_0", "mug_1", "mug_2", "mug_3"]:
		var body: PropBody = _game._props[prop_id]
		var at: Vector3 = _frame.affine_inverse() * body.global_position
		parts.append("%s (%.2f %.2f %.2f)%s" % [prop_id, at.x, at.y, at.z, " LIES" if body.uprightness() < 0.8 else ""])
		if _state.held_prop(1) == prop_id:
			continue
		if body.uprightness() < 0.8:
			_check(false, "%s: %s lies on its side" % [when, prop_id])
		if absf(at.x) > 0.8 or at.y < -0.2 or at.y > 0.9 or at.z < 0.0 or at.z > 0.62:
			_check(false, "%s: %s is gone from the worktop" % [when, prop_id])
	print("CLOSE %s: %s" % [when, ", ".join(parts)])


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _put() -> void:
	if not _game._act(_game._player, _game.VERB_PRIMARY):
		_check(false, "nothing to put the kettle down with")


func _check(good: bool, problem: String) -> void:
	if not good:
		_problems.append(problem)


@warning_ignore("unsafe_method_access")
func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	_game._unhandled_input(event)
