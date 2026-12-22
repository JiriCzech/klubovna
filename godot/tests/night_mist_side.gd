extends RefCounted
## Side test: with the mains gone (the night) the mist stays outside. Looks across the room from its corners and out of
## the window (`--side-test`, see `clubhouse_game.gd`; start with `--start=turn`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var room: ClubhouseRoom = game._room
	var yard: NightYard = game._yard
	yard.prepare()
	yard.preload_arena()
	for _wait: int in range(200):
		if yard.has_arena():
			break
		yard.go_dark(true)
		await game._seconds(0.1)
	game._state.stove.make_burning()
	game._state.set_power(false)
	await game._seconds(5.5)
	var spots: Array[Array] = [[Vector3(2.9, 0.0, 2.2), Vector3(-1.0, 0.0, -1.2)], [Vector3(-2.6, 0.0, 3.0), Vector3(1.0, 0.0, -1.2)],
			[Vector3(0.45, 0.0, 2.9), Vector3(0.0, 0.0, 1.0)]]
	for index: int in range(spots.size()):
		player.place_at(spots[index][0], spots[index][1])
		await game._seconds(1.2)
		var far: float = game._far_wall_in_view()
		var begins: float = room.environment.fog_depth_begin
		print("FOG at %d: dark %s, begins %.1f m, the room reaches %.1f m" % [index, yard.is_dark(), begins, far])
		if begins < far:
			problems.append("mist in the room (from %.1f m, the wall is %.1f m far)" % [begins, far])
		await game._shot("mist_%d" % index)
	return problems
