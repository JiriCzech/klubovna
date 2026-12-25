extends RefCounted
## Side test of the hands (play test with Eda, F6a and F7a): with a thing in the hand a click of the left button puts
## it down, the button held and let go throws it, and the right button calls a wound-up throw off (`--side-test`, see
## `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var state: ClubhouseState = game._state
	var box: PropBody = game._props[game.CARD_BOX_ID]
	var center: Vector3 = game._room.table_center()
	var spot: Vector3 = Vector3(center.x + 2.3, 0.0, center.z + 2.3)

	# 1. A short press: the box is put on the floor in front of the feet, it does not fly.
	player.place_at(spot, Vector3(-1.0, 0.0, -1.0).normalized())
	# The box starts on its shelf, too far to be taken from here: first onto the floor before the feet.
	box.put_on(spot + Vector3(-0.6, 0.0, -0.6), 0.0)
	await game._seconds(0.5)
	if not state.request_pick_up(1, game.CARD_BOX_ID):
		return PackedStringArray(["the box cannot be picked up (me %d, exists %s, holder %d, held '%s', seat '%s', table game '%s', busy %s)" % [
				game._me, state.prop_exists(game.CARD_BOX_ID), state.holder_of(game.CARD_BOX_ID), state.held_prop(1), state.seat_of(1),
				state.table_game_prop, state.prop_busy.call(game.CARD_BOX_ID)]])
	player.look_at_point(spot + Vector3(-0.6, 0.0, -0.6))
	await game._seconds(0.6)
	var prompt: String = game._prompt_text(game._options(player))
	if prompt != "[LTM] Položit    [Podrž LTM] Hodit":
		problems.append("with the box in the hand the prompt is '%s'" % prompt)
	game._throw_press = 0.1
	game.left_released()
	await game._seconds(1.0)
	var put_away: float = Vector2(box.global_position.x - spot.x, box.global_position.z - spot.z).length()
	if not state.held_prop(1).is_empty() or put_away > 1.3 or box.linear_velocity.length() > 0.2:
		problems.append("a click did not put the box down (held '%s', %.2f m away, speed %.2f)" % [state.held_prop(1), put_away, box.linear_velocity.length()])

	# 2. Wound up and called off: the box stays in the hand.
	state.request_pick_up(1, game.CARD_BOX_ID)
	await game._seconds(0.5)
	player.look_at_point(player.eye_position() + Vector3(-1.0, 0.1, -1.0))
	game._throw_press = 0.0
	await game._seconds(game.THROW_HOLD_SEC + 0.25)
	# A notice (a new message on the phone) may stand above the keys.
	if game.throw_wind_up() < 0.99 or not String(game._prompt.text).ends_with(game.THROW_READY_PROMPT):
		problems.append("held, the throw is wound up %.2f and the prompt is '%s'" % [game.throw_wind_up(), game._prompt.text])
	await game._shot("throw_wound_up", true)
	game._throw_press = -1.0
	await game._seconds(0.3)
	if state.held_prop(1) != game.CARD_BOX_ID:
		problems.append("the box left the hand without the button let go")

	# 3. Held and let go: it flies.
	game._throw_press = game.THROW_HOLD_SEC + 0.05
	game.left_released()
	await game._physics_frames(4)
	var speed: float = box.linear_velocity.length()
	await game._seconds(1.2)
	var thrown_away: float = Vector2(box.global_position.x - spot.x, box.global_position.z - spot.z).length()
	if not state.held_prop(1).is_empty() or speed < 3.0 or thrown_away < 1.5:
		problems.append("the button held and let go did not throw the box (speed %.2f, %.2f m away)" % [speed, thrown_away])
	print("THROW put %.2f m away, thrown at %.1f m/s to %.2f m" % [put_away, speed, thrown_away])
	return problems
