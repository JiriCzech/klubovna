extends SceneTree
## Headless check of the night in a network game (multiplayer contract, part C): one host and two mirrors in one
## process, each with its own room, yard and world, joined hook to hook. The first mirror hears the host at once, the
## second one 80 ms late (both ways) and loses every tenth packet of the dead. The whole night is played (the message,
## the dark, the figures, the lock, both windows, the crate, the police), the players of all three doing the work in
## turns, and at each step and at the end the three must agree: stage, boards, crate, the bodies in sight, where they
## are and who is dead. Everything sent goes through bytes, as over a network.
##
##   godot --headless --path godot --script res://tests/night_mirror_test.gd [--fixed-fps 60 before --script: faster]
##
## With `-- --drop=<part>/<what>,...` the wire loses those messages (e.g. `yard/hit`): the test has to fail then.
## Prints NIGHT_MIRROR_OK <checks> checks or NIGHT_MIRROR_FAIL ...; exit code 0 or 1.

const LATE_SEC: float = 0.08
const PACKET_SEC: float = 0.05
const PLACE_TOLERANCE: float = 0.12
## A moving body is where the host's was at most this long ago (one packet and the glide), besides the wire's delay
## and two frames (a slow computer sends and moves once a frame).
const LAG_SEC: float = 0.12


## One player's computer: the classes of the night wired as the game wires them.
class Desk:
	extends RefCounted
	var id: int = 1
	var delay: float = 0.0
	var world: SubViewport = null
	var room: ClubhouseRoom = null
	var player: PlayerController = null
	var turn: NightTurn = NightTurn.new()
	var yard: NightYard = null
	var police: NightPolice = null
	var window: NightWindow = null
	var crate: NightCrate = null
	var boards: Dictionary[String, NightBoards] = {}
	var parts: Dictionary[String, Object] = {}
	var stages: Array[int] = []
	var phases: Array[int] = []
	var hints: PackedStringArray = PackedStringArray()
	var said: PackedStringArray = PackedStringArray()
	var doors: Array[bool] = []
	var blows: int = 0
	var hits: Array[Dictionary] = []
	var read: bool = false
	var looks: bool = false

	func build(root: Node, number: int, late: float) -> void:
		id = number
		delay = late
		var mirror: bool = id != 1
		world = SubViewport.new()
		world.name = "World%d" % id
		world.own_world_3d = true
		world.size = Vector2i(64, 64)
		world.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(world)
		room = ClubhouseRoom.new()
		room.spawn_static_props = false
		world.add_child(room)
		room.build_collision()
		player = PlayerController.new()
		player.participant_id = id
		player.has_view = false
		world.add_child(player)
		player.place_at(room.spawn_transform().origin, Vector3.BACK)
		turn.mirror = mirror
		turn.no_friends = true
		turn.others = 2
		yard = NightYard.new()
		yard.mirror = mirror
		world.add_child(yard)
		yard.setup(room)
		for key: String in ["front_window", "window"]:
			var one: NightBoards = NightBoards.new()
			one.mirror = mirror
			world.add_child(one)
			one.setup(room, key, 4 if key == "front_window" else 3)
			one.blow.connect(func(_home: bool) -> void:
				blows += 1
				yard.answer_blow())
			one.finished.connect(func() -> void: turn.window_boarded(key == "front_window"))
			boards[key] = one
			parts["boards_" + key] = one
		window = NightWindow.new()
		window.mirror = mirror
		world.add_child(window)
		window.setup(yard, boards["window"], player)
		crate = NightCrate.new()
		crate.mirror = mirror
		world.add_child(crate)
		crate.setup(room)
		crate.opened.connect(turn.crate_opened)
		police = NightPolice.new()
		police.mirror = mirror
		world.add_child(police)
		police.setup(room, world, yard)
		police.finished.connect(turn.police_done)
		police.said.connect(func(_who: String, text: String) -> void: said.append(text))
		turn.stage_changed.connect(_on_stage)
		turn.hint.connect(func(text: String) -> void: hints.append(text))
		turn.line.connect(func(_friend: int, text: String) -> void: said.append("FRIEND " + text))
		turn.door_turned.connect(func(locked: bool) -> void: doors.append(locked))
		turn.figures_sent.connect(yard.send_figures)
		turn.window_blow.connect(func(_count: int) -> void: window.blow())
		yard.body_hit.connect(func(actor: ZombieActor, part: StringName, killed: bool, by: int) -> void:
			hits.append({"code": yard.code_of(actor), "part": part, "killed": killed, "by": by}))
		parts["turn"] = turn
		parts["yard"] = yard
		parts["window"] = window
		parts["crate"] = crate
		parts["police"] = police

	## What `ClubhouseGame._on_night_stage` does, the same on every side.
	func _on_stage(stage: NightTurn.Stage) -> void:
		stages.append(stage)
		match stage:
			NightTurn.Stage.DARK:
				yard.go_dark(true)
			NightTurn.Stage.BANGING:
				yard.set_banging(true)
			NightTurn.Stage.BOARD_FRONT:
				boards["front_window"].begin()
			NightTurn.Stage.BOARD_EAST:
				window.break_in()
				boards["window"].begin()
			NightTurn.Stage.SEALED:
				window.seal()
			NightTurn.Stage.CRATE:
				police.prepare()
			NightTurn.Stage.GUNS, NightTurn.Stage.POLICE:
				if police.phase == NightPolice.Phase.IDLE:
					police.start()
			NightTurn.Stage.CALL:
				police.call_out()

	func tick(delta: float) -> void:
		turn.tick(delta, read, looks, yard.at_door())
		if phases.is_empty() or phases[-1] != int(police.phase):
			phases.append(int(police.phase))

	## A click where the next board or nail is, seen from the middle of the room.
	func click(key: String) -> bool:
		var one: NightBoards = boards[key]
		var eye: Vector3 = one.centre() + one.inward() * 1.1
		return one.act(eye, (one.next_point() - eye).normalized())


var _sides: Array[Desk] = []
var _post: Array[Dictionary] = []          # {at, side, part, what, args, from} in the order sent
var _clock: float = 0.0
var _packet_left: float = 0.0
var _trail: Array[Dictionary] = []         # {at, places: code -> where the host's body was}
var _packets: int = 0
var _biggest: int = 0
var _sent: int = 0
var _dropped: PackedStringArray = PackedStringArray()          # what the wire loses: the test must then fail
var _started: bool = false
var _wired: bool = false
var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _process(delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	if _wired:
		_clock += delta
		_deliver()
		for side: Desk in _sides:
			side.tick(delta)
		var places: Dictionary = {}
		for actor: ZombieActor in _sides[0].yard.figures + _sides[0].yard.horde:
			if actor.visible:
				places[_sides[0].yard.code_of(actor)] = actor.global_position
		_trail.append({"at": _clock, "places": places})
		while float(_trail[0]["at"]) < _clock - 1.0:
			_trail.pop_front()
		_packet_left -= delta
		if _packet_left <= 0.0:
			_packet_left = PACKET_SEC
			_send_dead()
	return false


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
		print("  failed: ", what)


# --------------------------------------------------------------------------------------------
# The wire
# --------------------------------------------------------------------------------------------

func _wire(side: Desk) -> void:
	for part: String in side.parts:
		side.parts[part].connect(&"net_out", func(what: StringName, args: Array, except: int) -> void: _route(side, part, what, args, except))


func _route(from: Desk, part: String, what: StringName, args: Array, except: int) -> void:
	_sent += 1
	var bytes: PackedByteArray = var_to_bytes(args)
	if from.id != 1:
		_put(_sides[0], from.delay, part, what, bytes, from.id)
		return
	for side: Desk in _sides:
		if side.id != 1 and side.id != except:
			_put(side, side.delay, part, what, bytes, 1)


func _put(to: Desk, delay: float, part: String, what: StringName, bytes: PackedByteArray, from: int) -> void:
	if _dropped.has("%s/%s" % [part, what]):
		return
	_post.append({"at": _clock + delay, "side": to, "part": part, "what": what, "bytes": bytes, "from": from})


func _deliver() -> void:
	var due: Array[Dictionary] = []
	var later: Array[Dictionary] = []
	for letter: Dictionary in _post:
		if float(letter["at"]) <= _clock:
			due.append(letter)
		else:
			later.append(letter)
	_post = later
	for letter: Dictionary in due:
		var side: Desk = letter["side"]
		var args: Array = bytes_to_var(letter["bytes"])
		if String(letter["part"]) == "dead":
			side.yard.show_dead(args[0])
		else:
			side.parts[letter["part"]].call(&"net_in", letter["what"], args, letter["from"])


func _send_dead() -> void:
	var data: PackedByteArray = _sides[0].yard.pack_dead()
	if data.is_empty():
		return
	_packets += 1
	_biggest = maxi(_biggest, data.size())
	for side: Desk in _sides:
		if side.id != 1 and not (side.delay > 0.0 and _packets % 10 == 0):
			_put(side, side.delay, "dead", &"", var_to_bytes([data]), 1)


# --------------------------------------------------------------------------------------------
# The night
# --------------------------------------------------------------------------------------------

func _run() -> void:
	GameSettings.save_enabled = false
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--drop="):
			_dropped = argument.trim_prefix("--drop=").split(",")
	for number: int in [1, 2, 3]:
		var side: Desk = Desk.new()
		side.build(root, number, LATE_SEC if number == 3 else 0.0)
		_sides.append(side)
		await process_frame
	for side: Desk in _sides:
		_wire(side)
	var bodies: Array = []
	for side: Desk in _sides:
		bodies.append(side.player)
	_sides[0].window.everybody = func() -> Array: return bodies
	_wired = true
	await _night()
	await _bodies()
	_wired = false
	print("NIGHT_MIRROR sent %d messages, %d packets of the dead (biggest %d bytes)" % [_sent, _packets, _biggest])
	await _clear()
	if _failures.is_empty():
		print("NIGHT_MIRROR_OK %d checks" % _checks)
	else:
		print("NIGHT_MIRROR_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _night() -> void:
	var host: Desk = _sides[0]
	var near: Desk = _sides[1]
	var far: Desk = _sides[2]
	_check(not near.turn.start() and host.turn.start(), "only the host starts the turn")
	await _seconds(0.5)
	host.read = true
	near.read = true
	await _seconds(NightTurn.AFTER_READ_SEC + 1.0)
	_check(host.turn.stage == NightTurn.Stage.MESSAGE, "the light died before everybody had read the message")
	far.read = true
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.DARK, 6.0), "the light did not die")
	await _agree("dark")
	for side: Desk in _sides:
		_check(side.yard.is_dark(), "side %d: the yard is not dark" % side.id)
		_check(side.yard.figures.size() == 4 and _looks_of(side) == _looks_of(host), "side %d: other figures than the host's" % side.id)
	await _seconds(NightTurn.TORCH_AT)
	for side: Desk in _sides:
		_check(side.hints == PackedStringArray([NightTurn.HINT_TORCH]), "side %d: hints in the dark %s" % [side.id, side.hints])
	far.looks = true
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.SEEN, 3.0), "a look on a mirror did not send the figures")
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.BANGING, 16.0), "nobody came to the door")
	await _seconds(1.5)
	await _agree("banging")
	for side: Desk in _sides:
		_check(side.yard.banging and side.yard.arena.get_gate_open() > 0.95, "side %d: no banging or a shut gate" % side.id)
	# The late one turns the key.
	_check(far.turn.lock_door() and not far.turn.lock_door(), "a mirror asks for the lock once")
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.BOARD_FRONT, 1.0), "the lock turned on a mirror did not count")
	await _seconds(0.3)
	_check(host.doors == [true] and near.doors == [true] and far.doors.is_empty(), "who hears the lock: %s %s %s" % [host.doors, near.doors, far.doors])
	await _board("front_window")
	_check(host.turn.stage == NightTurn.Stage.BREAK, "the front window's last nail did not end its boarding (stage %d)" % host.turn.stage)
	await _agree("front window")
	# The late one stands at the east window when it breaks in.
	var centre: Vector3 = host.boards["window"].centre()
	far.player.global_position = Vector3(centre.x, 0.0, centre.z) + host.boards["window"].inward() * 0.9
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.BOARD_EAST, 5.0), "the east window did not break in")
	_check(host.window.nearest_player() == far.player, "the arms do not go for the nearest player")
	await _seconds(5.0)
	for side: Desk in _sides:
		_check(side.window.broken and side.window.blows == 2, "side %d: window broken %s, %d blows" % [side.id, side.window.broken, side.window.blows])
		_check(side.window._crack_points == host.window._crack_points and not side.window._crack_points.is_empty(), "side %d: other cracks" % side.id)
		_check(side.window.lunges == host.window.lunges and side.window.lunges > 0, "side %d: %d lunges, the host %d" % [side.id, side.window.lunges, host.window.lunges])
	await _agree("the arms")
	await _board("window")
	_check(host.turn.stage == NightTurn.Stage.SEALED, "the east window's last nail did not seal the house (stage %d)" % host.turn.stage)
	await _seconds(0.3)
	_check(near.window.sealed and far.window.sealed, "the window is not sealed on the mirrors")
	_check(await _until(func() -> bool: return host.turn.stage == NightTurn.Stage.CRATE, 5.0), "the crate's turn did not come")
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(side.hints.count(NightTurn.HINT_KEY_HIDDEN) == 1, "side %d: hints %s" % [side.id, side.hints])
	await _crate()
	await _police()


## A window boarded by all three, clicking at the same moments.
func _board(key: String) -> void:
	var host: Desk = _sides[0]
	var before: Array[int] = []
	for side: Desk in _sides:
		before.append(side.blows)
	var waited: float = 0.0
	while not host.boards[key].is_done() and waited < 20.0:
		for side: Desk in _sides:
			side.click(key)
		await _seconds(0.12)
		waited += 0.12
	await _seconds(0.4)
	var wanted: int = host.boards[key].slots * NightBoards.BLOWS_PER_NAIL * 2
	for index: int in range(_sides.size()):
		var side: Desk = _sides[index]
		var one: NightBoards = side.boards[key]
		_check(one.is_done() and one.boards_up == one.slots and one.get_child_count() == host.boards[key].get_child_count(),
				"side %d: %s has %d boards, loose %s" % [side.id, key, one.boards_up, one.has_loose_board()])
		_check(side.blows - before[index] == wanted, "side %d: %d blows on %s, %d needed" % [side.id, side.blows - before[index], key, wanted])
	print("NIGHT_MIRROR %s boarded by three in %.1f s" % [key, waited])


func _crate() -> void:
	var host: Desk = _sides[0]
	var near: Desk = _sides[1]
	var far: Desk = _sides[2]
	_check(not far.crate.begin_lift(), "the locked lid can be lifted")
	_check(near.crate.unlock_with_key(), "a mirror cannot unlock")
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(side.crate.lock_off and not side.crate.is_open, "side %d: the lock is on" % side.id)
	# Half way up and let go; meanwhile nobody else can take it.
	_check(far.crate.begin_lift(), "a mirror cannot take the lid")
	for _step: int in range(8):
		far.crate.lift_by(20.0)
		await _seconds(0.05)
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(absf(side.crate.lid_deg() - far.crate.lid_deg()) < 1.0 and side.crate.lid_deg() > 20.0, "side %d: the lid stands at %.1f, in the hand at %.1f" % [side.id, side.crate.lid_deg(), far.crate.lid_deg()])
	_check(not host.crate.begin_lift() and not near.crate.begin_lift(), "two hands on one lid")
	far.crate.end_lift()
	await _seconds(0.9)
	for side: Desk in _sides:
		_check(side.crate.lid_deg() < 0.5 and not side.crate.is_open, "side %d: the lid let go stands at %.1f" % [side.id, side.crate.lid_deg()])
	_check(near.crate.begin_lift(), "the lid cannot be taken again")
	for _step: int in range(20):
		near.crate.lift_by(20.0)
		await _seconds(0.05)
	await _seconds(0.7)
	for side: Desk in _sides:
		_check(side.crate.is_open and side.crate.gun_there and side.crate.lid_deg() > NightCrate.OPEN_DEG - 1.0, "side %d: open %s, lid %.1f" % [side.id, side.crate.is_open, side.crate.lid_deg()])
		_check(side.turn.stage >= NightTurn.Stage.GUNS, "side %d: stage %d with the crate open" % [side.id, side.turn.stage])
	near.crate.take_gun()
	near.turn.gun_taken()
	await _seconds(0.3)
	_check(not near.crate.gun_there and host.crate.gun_there and far.crate.gun_there, "one player's pistol was everybody's")
	_check(host.turn.stage == NightTurn.Stage.POLICE, "the first pistol did not bring the police (stage %d)" % host.turn.stage)
	for side: Desk in [host, far]:
		side.crate.take_gun()
		side.turn.gun_taken()
	for side: Desk in _sides:
		_check(side.hints.count(NightTurn.HINT_GUN) == 1, "side %d: the pistol's keys were shown %d times" % [side.id, side.hints.count(NightTurn.HINT_GUN)])


func _police() -> void:
	var host: Desk = _sides[0]
	_check(await _until(func() -> bool: return host.police.phase >= NightPolice.Phase.SHOOT, 14.0), "the policeman did not begin to shoot")
	await _seconds(2.0)
	await _agree("the shooting")
	_check(await _until(func() -> bool: return host.police.phase == NightPolice.Phase.DONE, 30.0), "the police scene did not end")
	await _seconds(0.5)
	for side: Desk in _sides:
		var him: Vector3 = side.police.policeman.global_position
		_check(side.phases == host.phases, "side %d: parts %s, the host %s" % [side.id, side.phases, host.phases])
		_check(side.police.shots_fired == host.police.shots_fired and side.police.shots_fired > 5, "side %d: %d rounds, the host %d" % [side.id, side.police.shots_fired, host.police.shots_fired])
		_check(side.police.policeman_down() and him.distance_to(host.police.policeman.global_position) < 0.05, "side %d: the policeman is not where the host's is" % side.id)
		_check(side.police.grabbed == host.police.grabbed, "side %d: grabbed %s" % [side.id, side.police.grabbed])
		_check(side.police.car_node().global_transform.is_equal_approx(host.police.car_node().global_transform), "side %d: the car stands elsewhere" % side.id)
		_check(side.police._pistol.global_transform.is_equal_approx(host.police._pistol.global_transform), "side %d: his pistol lies elsewhere" % side.id)
		_check(side.police.is_car_solid(), "side %d: one walks through the car" % side.id)
		_check(side.said == host.said and side.said.size() >= 3, "side %d heard %s" % [side.id, side.said])
		_check(side.police.sounds_played == host.police.sounds_played, "side %d: sounds %s, the host %s" % [side.id, side.police.sounds_played, host.police.sounds_played])
	_check(host.turn.stage == NightTurn.Stage.CALL, "the call did not come (stage %d)" % host.turn.stage)
	await _agree("after the police")
	_check(_sides[2].turn.unlock_door(), "a mirror cannot unlock the door")
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.turn.stage == NightTurn.Stage.OPEN and side.stages == host.stages, "side %d: stages %s, the host %s" % [side.id, side.stages, host.stages])


## The bodies in the fight: hits from every side, a wrong guess, a body used again, one made elsewhere that rises.
func _bodies() -> void:
	var host: Desk = _sides[0]
	var near: Desk = _sides[1]
	var far: Desk = _sides[2]
	for actor: ZombieActor in host.yard.living_horde() + host.yard.living_figures():
		actor.visible = false
		actor.process_mode = Node.PROCESS_MODE_DISABLED
	host.yard.prepare_horde(10)
	await _seconds(0.6)
	await _agree("the yard cleared")
	var goal: Vector3 = Vector3(-2.0, 0.0, 14.5)
	var sent: Array[ZombieActor] = []
	for from: Vector3 in [Vector3(-12.0, 0.0, 16.8), Vector3(7.0, 0.0, 16.6), Vector3(-9.0, 0.0, 17.2), Vector3(3.5, 0.0, 17.2)]:
		sent.append(host.yard.send_body(from, goal, false, null, &"tough" if sent.size() == 1 else (&"runner" if sent.size() == 2 else &"common")))
	_check(not sent.has(null), "not every body could be sent")
	await _seconds(1.5)
	await _agree("bodies on the way")
	for side: Desk in [near, far]:
		for actor: ZombieActor in sent:
			var copy: ZombieActor = side.yard.actor_of(host.yard.code_of(actor))
			_check(copy != null and copy.kind == actor.kind and copy.zombie_id == actor.zombie_id and copy.rig.get_current_anim() == actor.rig.get_current_anim(),
					"side %d: a body is of another kind or stands while it walks" % side.id)
	# The late one shoots: the body falls there at once, then everywhere the same way.
	var struck: ZombieActor = sent[0]
	var code: int = host.yard.code_of(struck)
	var target: ZombieActor = far.yard.actor_of(code)
	var hit: Dictionary = _aim_at(target)
	_check(not hit.is_empty(), "a ray does not find the hit boxes of a mirror's body")
	var aim: Vector3 = Vector3(0.6, 0.0, -0.8).normalized()
	_check(far.yard.hit_figure(target, FinaleState.PART_HEAD, target.head_point(), -aim, aim, 1.0, "Head"), "a head shot on a mirror does not kill")
	_check(target.is_down() and not struck.is_down(), "the own shot does not show at once")
	await _seconds(1.2)
	_check(struck.is_down() and not host.yard.state.zombie_alive(struck.zombie_id), "the host did not count a mirror's shot")
	_check(near.yard.actor_of(code).is_down() and near.hits.back() == {"code": code, "part": FinaleState.PART_HEAD, "killed": true, "by": 3},
			"the other mirror was not told whose shot it was: %s" % str(near.hits.back()))
	await _agree("a head shot from a mirror")
	# A mirror that guesses wrong: the host's word wins.
	var wrong: ZombieActor = near.yard.actor_of(host.yard.code_of(sent[1]))
	wrong.shown_health = 1
	_check(near.yard.hit_figure(wrong, FinaleState.PART_LIMB, wrong.chest_point(), Vector3.BACK, Vector3.FORWARD, 1.0, "LeftUpperLeg"), "the wrong guess was not made")
	_check(wrong.is_down(), "the guess does not show")
	await _seconds(1.4)
	_check(not sent[1].is_down() and wrong.is_active() and wrong._hitboxes[0].collision_layer != 0, "the host's word on who lives does not win")
	# Shoved about by somebody: every side sees it stagger to the same place.
	sent[1].knockback_shove(sent[1].global_position + Vector3.RIGHT, 1.55, 0.9)
	await _seconds(0.3)
	_check(near.yard.actor_of(host.yard.code_of(sent[1])).mode == ZombieActor.Mode.STAGGER, "a shove does not show on a mirror")
	await _seconds(1.0)
	await _agree("a shove")
	# A body shot down is used again as somebody new.
	var life: int = struck.life
	host.yard._fell_at[struck.get_instance_id()] = -100000
	host.yard._horde_wanted = host.yard.horde.size()
	for actor: ZombieActor in host.yard.horde:
		if not actor.visible:
			actor.visible = true
			actor.global_position = Vector3(5.0, -40.0, 0.0)
	host.yard._config = host.yard._config.duplicate() as FinaleConfig
	host.yard._config.max_corpses = 0
	var again: ZombieActor = host.yard.send_body(Vector3(-9.0, 0.0, 16.8), goal, false)
	_check(again == struck and struck.life == life + 1, "the corpse was not used again")
	await _seconds(0.6)
	for side: Desk in [near, far]:
		var copy: ZombieActor = side.yard.actor_of(code)
		_check(copy.life == struck.life and copy.is_active() and not copy.rig.is_head_gone() and _off(side, code, copy.global_position) < PLACE_TOLERANCE,
				"side %d: the body used again is still the old one" % side.id)
	# One made elsewhere gets up.
	var risen: Array[ZombieActor] = []
	var number: int = 0
	for side: Desk in _sides:
		var actor: ZombieActor = ZombieActor.new()
		actor.appearance = NightPolice.appearance()
		actor.config = side.yard._config
		actor.look_seed = 9090
		side.world.add_child(actor)
		actor.place(host.yard._ground(Vector3(-5.0, 0.0, 15.0)), Vector3.BACK)
		if side == host:
			number = side.yard.add_extra(actor)
		else:
			side.yard.add_extra_as(number, actor)
		actor.rise(Vector3.BACK)
		risen.append(actor)
	_check(number >= NightYard.CODE_EXTRA and far.yard.actor_of(number) == risen[2] and risen[2].mirror, "the extra body has no number")
	await _seconds(1.0)
	_check(risen[1].mode == ZombieActor.Mode.RISE and absf(risen[1].fall_progress() - risen[0].fall_progress()) < 0.12, "the risen one does not get up in step")
	await _seconds(2.2)
	risen[0].hear(goal + Vector3(6.0, 0.0, 0.0))
	await _seconds(1.0)
	_check(risen[1].is_active() and risen[2].is_active() and risen[1].mode == risen[0].mode, "the risen one does not stand")
	await _agree("the risen one")
	await _push_test(near)
	# Everybody dies; the three yards are the same field of dead.
	for actor: ZombieActor in host.yard.horde + [risen[0]]:
		if actor.visible and actor.is_active():
			host.yard.hit_figure(actor, FinaleState.PART_BODY, actor.chest_point(), Vector3.LEFT, Vector3.RIGHT, 50.0, "Chest")
	await _seconds(2.5)
	await _agree("the end")
	for side: Desk in [near, far]:
		for actor: ZombieActor in side.yard.horde:
			if actor.visible:
				_check(actor.is_down(), "side %d: somebody still stands at the end" % side.id)
	risen[0].free()
	host.yard.pack_dead()
	_check(host.yard.actor_of(number) == null, "a freed body still has its number")


## A mirror's body walks at a player who stands still: it goes round, the player is not thrown away.
func _push_test(side: Desk) -> void:
	var actor: ZombieActor = side.yard.actor_of(side.yard.code_of(_sides[1].yard.horde[0]))
	var ground: float = side.yard.arena.ground_height(-3.0, 15.0, 0.0)
	side.player.world_mask |= ClubhouseRoom.PHYSICS_PLAYER | FinaleArena.PHYSICS_ZOMBIE
	side.player.collision_mask = side.player.world_mask
	side.player.place_at(Vector3(-3.0, ground + 0.02, 15.0), Vector3.BACK)
	await _seconds(0.3)
	var stood: Vector3 = side.player.global_position
	var walker: ZombieActor = ZombieActor.new()
	walker.config = actor.config
	walker.mirror = true
	side.world.add_child(walker)
	walker.place(stood + Vector3(-2.0, 0.0, 0.05), Vector3.RIGHT)
	var guide: ZombieActor = ZombieActor.new()
	guide.config = actor.config
	_sides[0].world.add_child(guide)
	guide.process_mode = Node.PROCESS_MODE_DISABLED
	var data: PackedByteArray = PackedByteArray()
	data.resize(ZombieActor.PACKED_SIZE)
	var farthest: float = 0.0
	for step: int in range(40):
		guide.place(stood + Vector3(-2.0 + 0.1 * float(step), 0.0, 0.05), Vector3.RIGHT)
		guide.mode = ZombieActor.Mode.CHASE
		guide.pack_into(data, 0, 1, 3)
		walker.show_packed(data, 0, false)
		await _seconds(0.05)
		farthest = maxf(farthest, side.player.global_position.distance_to(stood))
	_check(farthest < 0.25, "a mirror's body threw the player %.2f m" % farthest)
	_check(walker.global_position.distance_to(guide.global_position) < 0.6, "the body is stuck behind the player (%.2f m)" % walker.global_position.distance_to(guide.global_position))
	print("NIGHT_MIRROR a body walking at a player moved them %.3f m" % farthest)
	walker.queue_free()
	guide.queue_free()


# --------------------------------------------------------------------------------------------
# Comparing
# --------------------------------------------------------------------------------------------

## How far `point` is from the way the host's body went within the time a mirror may lag.
func _off(side: Desk, code: int, point: Vector3) -> float:
	var frame: float = 0.0
	for index: int in range(1, _trail.size()):
		frame = maxf(frame, float(_trail[index]["at"]) - float(_trail[index - 1]["at"]))
	var best: float = INF
	var before: Variant = null
	for step: Dictionary in _trail:
		var here: Variant = step["places"].get(code)
		if here != null and float(step["at"]) >= _clock - side.delay - LAG_SEC - 2.0 * frame:
			var from: Vector3 = before if before != null else here
			best = minf(best, point.distance_to(Geometry3D.get_closest_point_to_segment(point, from, here)))
		before = here
	return best


## Stage, windows, crate and every body agree with the host's.
func _agree(when: String) -> void:
	await _seconds(0.25)
	var host: Desk = _sides[0]
	var truth: Dictionary = _bodies_of(host)
	for side: Desk in _sides:
		if side == host:
			continue
		_check(side.turn.stage == host.turn.stage, "%s, side %d: stage %d, the host %d" % [when, side.id, side.turn.stage, host.turn.stage])
		_check(side.turn.objective() == host.turn.objective(), "%s, side %d: another objective" % [when, side.id])
		for key: String in host.boards:
			_check(side.boards[key]._state() == host.boards[key]._state(), "%s, side %d: %s %s, the host %s" % [when, side.id, key, side.boards[key]._state(), host.boards[key]._state()])
		_check(side.crate.lock_off == host.crate.lock_off and side.crate.is_open == host.crate.is_open, "%s, side %d: another crate" % [when, side.id])
		var shown: Dictionary = _bodies_of(side)
		var codes: Array = shown.keys()
		var wanted: Array = truth.keys()
		codes.sort()
		wanted.sort()
		_check(codes == wanted, "%s, side %d: bodies %s, the host %s" % [when, side.id, codes, wanted])
		var worst: float = 0.0
		for code: int in truth:
			if not shown.has(code):
				continue
			var mine: Dictionary = shown[code]
			var his: Dictionary = truth[code]
			var gap: float = _off(side, code, mine["at"])
			worst = maxf(worst, gap)
			_check(gap <= PLACE_TOLERANCE, "%s, side %d: body %d is %.2f m off" % [when, side.id, code, gap])
			_check(mine["dead"] == his["dead"], "%s, side %d: body %d dead %s" % [when, side.id, code, mine["dead"]])
			if his["dead"] and mine["dead"]:
				_check(mine["style"] == his["style"] and mine["headless"] == his["headless"] and absf(wrapf(float(mine["yaw"]) - float(his["yaw"]), -PI, PI)) < 0.1
						and (mine["way"] as Vector3).dot(his["way"]) > 0.99, "%s, side %d: body %d lies another way" % [when, side.id, code])
		print("NIGHT_MIRROR %s, side %d: %d bodies, the farthest off %.3f m" % [when, side.id, shown.size(), worst])


func _bodies_of(side: Desk) -> Dictionary:
	var out: Dictionary = {}
	for actor: ZombieActor in side.yard.figures + side.yard.horde:
		if actor.visible:
			out[side.yard.code_of(actor)] = {"at": actor.global_position, "dead": actor.is_down(), "style": actor.fall_style(), "yaw": actor.rotation.y,
					"headless": actor.rig.is_head_gone(), "way": actor._fall_direction}
	return out


func _looks_of(side: Desk) -> Array:
	var out: Array = []
	for actor: ZombieActor in side.yard.figures:
		out.append([actor.appearance.to_dict(), actor.look_seed, actor.action.quirk])
	return out


## A ray at the body's chest finds one of its hit boxes.
func _aim_at(actor: ZombieActor) -> Dictionary:
	var from: Vector3 = actor.chest_point() + Vector3(0.0, 0.3, -4.0)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, actor.chest_point() + (actor.chest_point() - from) * 0.1)
	query.collision_mask = FinaleArena.PHYSICS_HITBOX
	query.collide_with_areas = true
	var hit: Dictionary = actor.get_world_3d().direct_space_state.intersect_ray(query)
	return hit if not hit.is_empty() and (hit["collider"] as Object).get_meta(&"actor", null) == actor else {}


func _seconds(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		await process_frame
		left -= root.get_process_delta_time()


func _until(what: Callable, seconds: float) -> bool:
	var left: float = seconds
	while left > 0.0:
		if bool(what.call()):
			return true
		await process_frame
		left -= root.get_process_delta_time()
	return bool(what.call())


## Sounds still playing would be reported as leaked at the exit.
func _clear() -> void:
	for node: Node in root.find_children("*", "AudioStreamPlayer3D", true, false):
		(node as AudioStreamPlayer3D).stop()
		(node as AudioStreamPlayer3D).stream = null
	CharacterWounds.clear_all_stains()
	for side: Desk in _sides:
		side.world.queue_free()
		side.parts.clear()
		side.turn = null          # its signals hold the desk
	_sides.clear()
	_post.clear()
	for _frame: int in range(12):
		await process_frame
