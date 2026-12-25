extends RefCounted
## Side test of friends giving way (play test with Eda, F12b: "postavy prošly skrz sebe"): two friends are sent to
## chairs so that their ways round the table meet head-on, with the third standing in between. The same walk runs
## twice: without giving way (how it was; the check must fail there) and with it (`--side-test`, see
## `clubhouse_game.gd`).

const NEAR_LIMIT: float = 0.40          # two bodies nearer than this (centre to centre) stand in each other
const WALK_LIMIT_SEC: float = 25.0


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var order: Array[int] = game._friend_order
	if order.size() < 3:
		return PackedStringArray(["the test needs three friends, there are %d" % order.size()])
	# The evening starts with the friends coming in through the door: first everybody to a chair.
	var waited: float = 0.0
	while waited < 45.0 and not (game._all_friends_seated() and game._outside.is_empty() and game._walks.is_empty()):
		await game._seconds(0.5)
		waited += 0.5
	if not game._all_friends_seated():
		return PackedStringArray(["the friends were not at the table after %.0f s" % waited])
	var before: Dictionary = await _walk(game, false, "")
	var after: Dictionary = await _walk(game, true, "friend_way")
	print("FRIEND_WAY without: nearest %.2f m, %.1f s; with: nearest %.2f m, %.1f s, gave way %.1f s, rescues %d" % [
			before["nearest"], before["seconds"], after["nearest"], after["seconds"], after["gave_way"], after["rescues"]])
	if float(before["nearest"]) >= NEAR_LIMIT:
		problems.append("without giving way the friends stayed %.2f m apart: the walk does not make them meet" % before["nearest"])
	if float(after["nearest"]) < NEAR_LIMIT:
		problems.append("friends came as near as %.2f m (limit %.2f)" % [after["nearest"], NEAR_LIMIT])
	if not bool(after["seated"]):
		problems.append("with giving way not every friend reached a chair in %.0f s" % WALK_LIMIT_SEC)
	if int(after["rescues"]) > 0:
		problems.append("%d friends had to be put on their next point" % after["rescues"])
	if float(after["gave_way"]) <= 0.0:
		problems.append("nobody gave way")
	return problems


## Everybody up, to the start places, then called to the table. Returns the nearest two friends came on foot, the
## time until all sat, whether all sat, the rescues and the seconds spent giving way.
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _walk(game: Control, give_way: bool, shot: String) -> Dictionary:
	var state: ClubhouseState = game._state
	var center: Vector3 = game._room.table_center()
	var order: Array[int] = game._friend_order
	var ring: float = FriendWalk.RING_RADIUS
	game._clear_indoor_friend_life()
	game.friends_give_way = give_way
	game.walk_gave_way = 0.0
	# By the chair each one likes: the west one starts north-east, the east one north-west, the north one in between.
	var starts: Dictionary[String, Vector3] = {
		"west": Vector3(ring * 0.707, 0.0, -ring * 0.707), "east": Vector3(-ring * 0.707, 0.0, -ring * 0.707),
		"north": Vector3(0.0, 0.0, -ring - 0.05), "south": Vector3(0.0, 0.0, ring),
	}
	for pid: int in order:
		if not state.seat_of(pid).is_empty():
			state.request_stand(pid)
	await game._seconds(0.3)
	for pid: int in order:
		var at: Vector3 = starts[String(game._seat_wish[pid])]
		(game._participants[pid] as PlayerController).place_at(Vector3(center.x + at.x, 0.0, center.z + at.z), Vector3(-at.x, 0.0, -at.z).normalized())
	game._player.place_at(Vector3(center.x + 2.6, 0.0, center.z + 2.6), Vector3(-1.0, 0.0, -1.0).normalized())
	game._player.look_at_point(center + Vector3(0.0, 0.3, -1.6))
	await game._seconds(0.4)
	var rescues_before: int = int(game._arrival_log["rescues"])
	game._rally_friends_to_seats()
	var nearest: float = INF
	var seconds: float = 0.0
	var shot_taken: bool = shot.is_empty()
	while seconds < WALK_LIMIT_SEC and not game._all_friends_seated():
		await game.get_tree().physics_frame
		seconds += 1.0 / Engine.physics_ticks_per_second
		var gap: float = INF
		for first: int in range(order.size()):
			for second: int in range(first + 1, order.size()):
				if state.seat_of(order[first]).is_empty() and state.seat_of(order[second]).is_empty():
					var a: Vector3 = (game._participants[order[first]] as PlayerController).global_position
					var b: Vector3 = (game._participants[order[second]] as PlayerController).global_position
					gap = minf(gap, Vector2(a.x - b.x, a.z - b.z).length())
		nearest = minf(nearest, gap)
		if not shot_taken and gap < 0.95:
			shot_taken = true
			await game._shot(shot, true)
	return {"nearest": nearest, "seconds": seconds, "seated": game._all_friends_seated(),
			"rescues": int(game._arrival_log["rescues"]) - rescues_before, "gave_way": game.walk_gave_way}
