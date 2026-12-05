extends SceneTree
## Unit tests of the start of the evening (G3 slice B): `EveningPlan` and `data/social/evening.json`,
## `MessageThreads.post`, and the paths of `FriendWalk` from the porch to every chair. The paths are
## also swept with a body-sized capsule against the room's real collision, and the doorway is checked:
## open for a friend, shut for the player, no gap in the wall around it (the room is loaded, nothing is
## drawn):
##
##   godot --headless --path godot --script res://tests/evening_logic_test.gd
##
## Prints EVENING_LOGIC_OK <checks> or EVENING_LOGIC_FAIL with the failed checks; exit code 0 or 1.

## The same words as in `social_logic_test.gd`: Czech past tense and a few words that give away a gender.
const GENDERED: String = "(?i)([^\\s.,!?…]+(l|la|lo|li|ly)\\s+(jsem|jsi|jsme|jste)(?![^\\s.,!?…])|(^|\\s)(jsem|jsi|jsme|jste)\\s+[^\\s.,!?…]+(l|la|lo|li|ly)(?![^\\s.,!?…])|(^|\\s)(rád|ráda|sám|sama)(?![^\\s.,!?…]))"
const TICK: float = 0.05
## The capsule of a walking body (`PlayerController`), lifted off the floor and the rugs.
const BODY_RADIUS: float = 0.26
const BODY_HEIGHT: float = 1.5
const BODY_LIFT: float = 0.06
const SWEEP_STEP: float = 0.05

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _room: ClubhouseRoom = null
var _frames: int = 0


func _init() -> void:
	_test_file()
	_test_bad_content()
	_test_times()
	_test_sooner_when_ready()
	_test_speed()
	_test_objectives()
	_test_greetings()
	_test_words()
	_test_post()
	_test_path_shape()


## The room needs the tree: it is loaded on the first frame and swept on a later physics frame.
func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_room = ClubhouseRoom.new()
		_room.spawn_static_props = false
		root.add_child(_room)
		_room.build_collision()
	return false


func _physics_process(_delta: float) -> bool:
	if _room == null or _frames < 3:
		return false
	_test_paths_clear()
	_room.queue_free()
	_room = null
	if _failures.is_empty():
		print("EVENING_LOGIC_OK %d checks" % _checks)
	else:
		print("EVENING_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)
	return true


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


## A plan of the real content for three friends. Fails the test when the content has problems.
func _plan(speed: float = 1.0, rng_seed: int = 7) -> EveningPlan:
	var plan: EveningPlan = EveningPlan.new()
	var problems: PackedStringArray = plan.setup(EveningPlan.read_file(), 3, rng_seed, speed)
	_check(problems.is_empty(), "the real evening.json has problems: %s" % "; ".join(problems))
	return plan


## Runs the plan to `until` seconds in steps of TICK; `ready_at` is when the tasks are done (INF: never).
## Returns [{t, kind, what}] of every message and knock, with the time it came.
func _run(plan: EveningPlan, until: float, ready_at: float = INF) -> Array[Dictionary]:
	var seen: Array[Dictionary] = []
	var on_message: Callable = func(role: String, text: String) -> void: seen.append({"t": plan.clock, "kind": "message", "what": "%s: %s" % [role, text]})
	var on_knock: Callable = func(friend: int) -> void: seen.append({"t": plan.clock, "kind": "knock", "what": friend})
	plan.message_due.connect(on_message)
	plan.knocked.connect(on_knock)
	while plan.clock < until - 0.0001:
		plan.tick(TICK, plan.clock + TICK >= ready_at - 0.0001)
	plan.message_due.disconnect(on_message)
	plan.knocked.disconnect(on_knock)
	return seen


func _knock_times(seen: Array[Dictionary]) -> Array[float]:
	var times: Array[float] = []
	for event: Dictionary in seen:
		if event["kind"] == "knock":
			times.append(float(event["t"]))
	return times


func _test_file() -> void:
	var data: Dictionary = EveningPlan.read_file()
	_check(not data.is_empty(), "evening.json is missing or broken")
	var plan: EveningPlan = _plan()
	_check(plan.message_count() == 3, "3 messages before the friends come (%d)" % plan.message_count())
	var roles: Array[String] = []
	for message: Variant in data.get("messages", []):
		roles.append(String((message as Dictionary).get("from", "")))
	_check(",".join(roles) == "a,b,c", "each friend writes once, in the order they come (%s)" % ", ".join(roles))
	for key: String in ["greet_warm", "greet_cold", "all_seated"]:
		_check((data.get(key, []) as Array).size() >= 2, "%s has at least two lines to pick from" % key)


func _test_bad_content() -> void:
	var cases: Dictionary[String, Dictionary] = {
		"messages is not a list": {"messages": 3},
		"is from an unknown role 'x'": {"messages": [{"at": 1, "from": "x", "text": "Ahoj"}]},
		"has no time": {"messages": [{"from": "a", "text": "Ahoj"}]},
		"arrival.gap is not a time above 0": {"arrival": {"first": 40, "gap": 0, "soon": 5, "soon_gap": 12}},
		"greet_cold is missing or empty": {"greet_cold": []},
		"objective 'box' is missing": {"objectives": {"stove": "a", "wait": "c", "open": "d"}},
		"longer than 70 characters": {"all_seated": ["x".repeat(71)]},
	}
	for expected: String in cases:
		var data: Dictionary = EveningPlan.read_file()
		data.merge(cases[expected], true)
		var problems: PackedStringArray = EveningPlan.new().setup(data, 3, 1)
		_check(" | ".join(problems).contains(expected), "bad content is reported: '%s' in %s" % [expected, problems])
	_check(not EveningPlan.new().setup({}, 3, 1).is_empty(), "empty content is reported")


func _test_times() -> void:
	var plan: EveningPlan = _plan()
	var seen: Array[Dictionary] = _run(plan, 120.0)
	var knocks: Array[float] = _knock_times(seen)
	_check(knocks.size() == 3, "three knocks without the tasks done (%d)" % knocks.size())
	var wanted: Array[float] = [40.0, 65.0, 90.0]
	for index: int in range(mini(knocks.size(), 3)):
		_check(absf(knocks[index] - wanted[index]) <= TICK + 0.001, "knock %d at %.0f s (%.2f)" % [index, wanted[index], knocks[index]])
	var message_at: Array[float] = []
	for event: Dictionary in seen:
		if event["kind"] == "message":
			message_at.append(float(event["t"]))
	_check(message_at.size() == 3, "three messages (%d)" % message_at.size())
	var message_wanted: Array[float] = [4.0, 12.0, 20.0]
	for index: int in range(mini(message_at.size(), 3)):
		_check(absf(message_at[index] - message_wanted[index]) <= TICK + 0.001, "message %d at %.0f s (%.2f)" % [index, message_wanted[index], message_at[index]])
	_check(plan.knocks() == 3 and plan.messages_sent() == 3, "the plan counts its knocks and messages")
	var quiet: EveningPlan = _plan()
	_check(_knock_times(_run(quiet, 39.9)).is_empty(), "nobody knocks before 40 s")


func _test_sooner_when_ready() -> void:
	# Ready at 10 s: the first friend within 5 s, the others 12 s apart.
	var early: Array[float] = _knock_times(_run(_plan(), 60.0, 10.0))
	_check(early.size() == 3, "all three come once the tasks are done early (%d)" % early.size())
	var wanted: Array[float] = [15.0, 27.0, 39.0]
	for index: int in range(mini(early.size(), 3)):
		_check(absf(early[index] - wanted[index]) <= TICK + 0.001, "ready at 10 s: knock %d at %.0f s (%.2f)" % [index, wanted[index], early[index]])
	# Ready at 50 s, after the first knock: the next two at 55 and 67 s instead of 65 and 90.
	var later: Array[float] = _knock_times(_run(_plan(), 100.0, 50.0))
	var wanted_later: Array[float] = [40.0, 55.0, 67.0]
	for index: int in range(mini(later.size(), 3)):
		_check(absf(later[index] - wanted_later[index]) <= TICK + 0.001, "ready at 50 s: knock %d at %.0f s (%.2f)" % [index, wanted_later[index], later[index]])
	# Ready at 88 s: the third friend knocks at 90 s as planned (never later than the plan).
	var late: Array[float] = _knock_times(_run(_plan(), 100.0, 88.0))
	_check(late.size() == 3 and absf(late[2] - 90.0) <= TICK + 0.001, "ready at 88 s: the last knock stays at 90 s (%s)" % [late])


func _test_speed() -> void:
	var plan: EveningPlan = _plan(12.0)
	var knocks: Array[float] = _knock_times(_run(plan, 10.0))
	_check(knocks.size() == 3 and absf(knocks[0] - 40.0 / 12.0) <= TICK + 0.001 and absf(knocks[2] - 90.0 / 12.0) <= TICK + 0.001,
			"speed 12 brings the knocks 12 times sooner (%s)" % [knocks])
	_check(absf(plan.knock_time(1) - 65.0 / 12.0) < 0.001 and is_inf(plan.knock_time(3)), "knock_time tells the plan")


func _test_objectives() -> void:
	var plan: EveningPlan = _plan()
	var data: Dictionary = EveningPlan.read_file()["objectives"]
	for stove: bool in [false, true]:
		for box: bool in [false, true]:
			for seated: bool in [false, true]:
				var wanted: String = data["stove"] if not stove else (data["box"] if not box else (data["wait"] if not seated else data["open"]))
				var got: String = plan.objective(stove, box, seated, false)
				_check(got == wanted, "objective with stove %s, box %s, seated %s: '%s' (got '%s')" % [stove, box, seated, wanted, got])
				_check(plan.objective(stove, box, seated, true).is_empty(), "no objective once the game is out")


func _test_greetings() -> void:
	var data: Dictionary = EveningPlan.read_file()
	var plan: EveningPlan = _plan()
	for index: int in range(60):
		var warm: bool = index % 2 == 0
		var line: String = plan.greeting(EveningPlan.WARM_AT if warm else EveningPlan.WARM_AT - 0.01)
		_check((data["greet_warm" if warm else "greet_cold"] as Array).has(line), "a %s room gets a %s greeting ('%s')" % ["warm" if warm else "cold", "warm" if warm else "cold", line])
	# Friends coming into the same cold room one after another never say the same.
	var last: String = ""
	var repeats: int = 0
	for _index: int in range(60):
		var line: String = plan.greeting(0.0)
		repeats += 1 if line == last else 0
		last = line
	_check(repeats == 0, "no greeting twice in a row (%d of 60)" % repeats)
	var said: Dictionary = {}
	for _index: int in range(30):
		said[plan.all_seated_line()] = true
	_check(said.size() == (data["all_seated"] as Array).size(), "every 'all here' line comes up (%d of %d)" % [said.size(), (data["all_seated"] as Array).size()])


func _test_words() -> void:
	var gendered: RegEx = RegEx.create_from_string(GENDERED)
	_check(gendered.search("Prohrál jsem.") != null and gendered.search("Jsem rád.") != null, "the gender check finds gendered words")
	var data: Dictionary = EveningPlan.read_file()
	var texts: Array[String] = []
	for message: Variant in data.get("messages", []):
		texts.append(String((message as Dictionary)["text"]))
	for key: String in ["greet_warm", "greet_cold", "all_seated"]:
		for line: Variant in data.get(key, []):
			texts.append(String(line))
	for key: Variant in data.get("objectives", {}):
		texts.append(String(data["objectives"][key]))
	for text: String in texts:
		_check(gendered.search(text) == null, "'%s' gives away no gender" % text)


func _test_post() -> void:
	var threads: MessageThreads = MessageThreads.new()
	var names: Dictionary[String, String] = {"a": "Alex", "b": "Sam", "c": "Robin", "me": "Já"}
	var problems: PackedStringArray = threads.setup(MessageThreads.read_file(), names)
	_check(problems.is_empty(), "messages.json loads (%s)" % "; ".join(problems))
	var before: int = threads.messages("parta").size()
	var unread: int = threads.unread("parta")
	_check(not threads.post("nikdo", "a", "Ahoj"), "a post into an unknown thread is refused")
	_check(not threads.post("friend_a", "b", "Ahoj"), "a post from somebody outside the thread is refused")
	_check(not threads.post("parta", "a", "  "), "a post without text is refused")
	_check(threads.post("parta", "a", "Vyrážím.") and threads.post("parta", "b", "Já taky."), "posts into the group are taken")
	var first_due: float = MessageThreads.READ_PAUSE + maxf(MessageThreads.TYPE_LEAST, MessageThreads.TYPE_PER_CHAR * "Vyrážím.".length())
	threads.tick(first_due - 0.05)
	_check(threads.messages("parta").size() == before and threads.typing("parta") == "a", "the post waits for its typing pause, the friend types")
	threads.tick(0.1)
	_check(threads.messages("parta").size() == before + 1, "the first post arrives after its pause")
	threads.tick(5.0)
	var added: Array = threads.messages("parta").slice(before)
	_check(added.size() == 2 and String((added[0] as Dictionary)["text"]) == "Vyrážím." and String((added[1] as Dictionary)["name"]) == "Sam",
			"both posts arrive in order with the names filled in")
	_check(threads.unread("parta") == unread + 2, "posts count as unread (%d)" % threads.unread("parta"))


## The paths from the door to each chair, as geometry: they go round the table the shorter way on the
## ring and end behind the chair.
func _test_path_shape() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/room/room.json"))
	var spawn: Vector3 = _vec(data["spawn"]["position"])
	var door: Vector3 = Vector3(spawn.x, 0.0, float(data["room"]["half_z"]) - FriendWalk.DOOR_DEPTH)
	var center: Vector3 = _vec(data["table"]["center"])
	center.y = 0.0
	for seat: Dictionary in data["seats"]:
		var origin: Vector3 = _vec(seat["position"])
		var seat_xform: Transform3D = Transform3D(Basis.looking_at(-_vec(seat["facing"]).normalized()), Vector3(origin.x, 0.0, origin.z))
		var path: PackedVector3Array = FriendWalk.path_to_seat(door, center, seat_xform)
		var behind: Vector3 = seat_xform.origin - seat_xform.basis.z * FriendWalk.STAND_BACK
		_check(path.size() >= 2 and path[path.size() - 1].distance_to(Vector3(behind.x, 0.0, behind.z)) < 0.001,
				"the path to %s ends %.2f m behind the chair" % [seat["id"], FriendWalk.STAND_BACK])
		var ring_ok: bool = true
		for index: int in range(path.size() - 1):
			ring_ok = ring_ok and absf((path[index] - center).length() - FriendWalk.RING_RADIUS) < 0.001
		_check(ring_ok, "the path to %s keeps to the ring" % seat["id"])
		var turned: float = 0.0
		for index: int in range(1, path.size()):
			turned += absf(wrapf(atan2(path[index].z - center.z, path[index].x - center.x) - atan2(path[index - 1].z - center.z, path[index - 1].x - center.x), -PI, PI))
		var direct: float = absf(wrapf(atan2(origin.z - center.z, origin.x - center.x) - atan2(door.z - center.z, door.x - center.x), -PI, PI))
		_check(turned <= direct + 0.01, "the path to %s goes round the table the shorter way (%.0f° for %.0f°)" % [seat["id"], rad_to_deg(turned), rad_to_deg(direct)])


## Every path from the door, swept with the walking body's capsule, touches nothing solid in the room.
## A capsule on a chair must touch it (the sweep can see furniture at all).
func _test_paths_clear() -> void:
	var space: PhysicsDirectSpaceState3D = _room.get_world_3d().direct_space_state
	var door: Vector3 = _room.door_inside(FriendWalk.DOOR_DEPTH)
	var porch: Vector3 = _room.door_outside(FriendWalk.PORCH_WAIT)
	var seat_ids: PackedStringArray = _room.seat_ids()
	_check(seat_ids.size() == 4, "the room has four chairs (%d)" % seat_ids.size())
	_check(_blocked(space, _room.seat_transform("north").origin) != "", "a body on a chair touches the chair (the sweep sees furniture)")
	_check(_blocked(space, door) == "", "the point inside the door is clear (%s)" % _blocked(space, door))
	_check(_blocked(space, porch) == "", "the porch point is clear (%s)" % _blocked(space, porch))
	_test_doorway(space)
	for seat_id: String in seat_ids:
		var path: PackedVector3Array = FriendWalk.path_to_seat(door, _room.table_center(), _room.seat_transform(seat_id))
		path.insert(0, door)
		var from: Vector3 = porch
		var hit: String = ""
		for point: Vector3 in path:
			var length: float = from.distance_to(point)
			var steps: int = maxi(1, int(ceil(length / SWEEP_STEP)))
			for step: int in range(steps + 1):
				var at: Vector3 = from.lerp(point, float(step) / steps)
				var what: String = _blocked(space, at)
				if not what.is_empty() and hit.is_empty():
					hit = "%s at (%.2f, %.2f)" % [what, at.x, at.z]
			from = point
		_check(hit.is_empty(), "the way from the porch to %s is clear for a body (touches %s)" % [seat_id, hit])


## The doorway lets a friend through and stops the player; the slabs behind the wall beside and above the
## door leave no gap. The small balls sit where only those slabs are (clear of the wall, the linings and
## the porch).
func _test_doorway(space: PhysicsDirectSpaceState3D) -> void:
	var sill: Vector3 = _room.door_outside(0.12)
	_check(_blocked(space, sill) == "", "the doorway is open for a friend (%s)" % _blocked(space, sill))
	var player_hit: String = _blocked(space, sill, ClubhouseRoom.PHYSICS_DOORWAY)
	_check(player_hit == "Doorway", "the doorway stops the player ('%s')" % player_hit)
	var outward: Vector3 = _room.door_outside(1.0) - _room.door_outside(0.0)
	var along: Vector3 = Vector3.UP.cross(outward).normalized()
	for side: float in [-1.0, 1.0]:
		var beside: Vector3 = _room.door_outside(0.3) + along * side * (_room.door_width() * 0.5 + 0.19) + Vector3.UP * 1.0
		_check(_touches(space, beside, 0.1) != "", "the wall beside the door is closed at (%.2f, %.2f)" % [beside.x, beside.z])
	var above: Vector3 = _room.door_outside(0.3) + Vector3.UP * (_room.door_height() + 0.15)
	_check(_touches(space, above, 0.08) != "", "the wall above the door is closed")


## What a standing body at floor point `at` touches, or "".
func _blocked(space: PhysicsDirectSpaceState3D, at: Vector3, mask: int = ClubhouseRoom.PHYSICS_WORLD) -> String:
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	return _hit_name(space, capsule, Vector3(at.x, BODY_LIFT + BODY_HEIGHT * 0.5, at.z), mask)


## What a ball of `radius` at `at` touches, or "".
func _touches(space: PhysicsDirectSpaceState3D, at: Vector3, radius: float, mask: int = ClubhouseRoom.PHYSICS_WORLD) -> String:
	var ball: SphereShape3D = SphereShape3D.new()
	ball.radius = radius
	return _hit_name(space, ball, at, mask)


func _hit_name(space: PhysicsDirectSpaceState3D, shape: Shape3D, at: Vector3, mask: int) -> String:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = mask
	query.transform = Transform3D(Basis.IDENTITY, at)
	var hits: Array[Dictionary] = space.intersect_shape(query, 1)
	if hits.is_empty():
		return ""
	var body: CollisionObject3D = hits[0]["collider"] as CollisionObject3D
	var owner_id: int = body.shape_find_owner(int(hits[0]["shape"])) if body != null else -1
	var owner_node: Object = body.shape_owner_get_owner(owner_id) if owner_id >= 0 else null
	return String((owner_node as Node).name) if owner_node is Node else "something"


static func _vec(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))
