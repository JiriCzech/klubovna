extends SceneTree
## Headless check of the evening fight in a network game (multiplayer contract, part D): one host and two joined
## players in one process, each with its own room, yard, police car, pistol, HUD and fight, joined hook to hook.
## Player 2 hears the host at once, player 3 80 ms late (both ways). Everything sent goes through bytes.
##
## Covered: who is hunted, the grab of a joined player, the struggle, freeing by a teammate (shove and hit), whose kill
## it is, ammunition per player, the policeman, the starter, the hood repaired by a joined player, boarding refused until
## all are near, bites to death, watching through a teammate, the drive and its end card, the end when all are dead,
## a player who leaves, the pistols of the others, the reload by itself, and no hit-stop.
##
##   godot --headless --path godot --script res://tests/fight_mirror_test.gd [--fixed-fps 60 before --script: faster]
##
## Prints FIGHT_MIRROR_OK <checks> checks or FIGHT_MIRROR_FAIL ...; exit code 0 or 1.

const LATE_SEC: float = 0.08
const PACKET_SEC: float = 0.05
const NAMES: Dictionary[int, String] = {1: "Alfa", 2: "Bravo", 3: "Cyril"}
## Where the three stand when nothing else is said: on the lane, far from each other and from the policeman.
const SPOTS: Dictionary[int, Vector3] = {1: Vector3(3.0, 0.0, 16.6), 2: Vector3(12.0, 0.0, 16.6), 3: Vector3(21.0, 0.0, 16.6)}


## One player's computer.
class Desk:
	extends RefCounted
	var id: int = 1
	var delay: float = 0.0
	var world: SubViewport = null
	var room: ClubhouseRoom = null
	var yard: NightYard = null
	var police: NightPolice = null
	var gun: NightGun = null
	var hud: NightFightHud = null
	var fight: NightFight = null
	var bodies: Dictionary[int, PlayerController] = {}
	var parts: Dictionary[String, Object] = {}
	var said: Array[PackedStringArray] = []
	var asked: int = 0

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
		for one: int in NAMES:
			var body: PlayerController = PlayerController.new()
			body.participant_id = one
			body.has_view = one == id
			body.remote = one != id
			body.appearance = CharacterGenerator.random_appearance(40 + one, CharacterCatalog.load_default(), [20])
			body.appearance.display_name = NAMES[one]
			world.add_child(body)
			body.place_at(room.spawn_transform().origin + Vector3(0.7 * float(one - 2), 0.0, 0.0), Vector3.BACK)
			bodies[one] = body
		yard = NightYard.new()
		yard.mirror = mirror
		world.add_child(yard)
		yard.setup(room)
		police = NightPolice.new()
		police.mirror = mirror
		world.add_child(police)
		police.setup(room, world, yard)
		gun = NightGun.new()
		gun.mirror = mirror
		world.add_child(gun)
		gun.setup(bodies[id], yard)
		hud = NightFightHud.new()
		world.add_child(hud)
		fight = NightFight.new()
		world.add_child(fight)
		fight.setup(yard, bodies[id], gun, hud)
		fight.mirror = mirror
		fight.set_players(bodies, id)
		fight.spoke.connect(func(who: String, text: String) -> void: said.append(PackedStringArray([who, text])))
		fight.start_asked.connect(func() -> void: asked += 1)
		parts = {"yard": yard, "police": police, "gun": gun, "fight": fight}

	func me() -> PlayerController:
		return bodies[id]

	func start() -> bool:
		return fight.start_evening([], police, room)


var _sides: Array[Desk] = []
var _post: Array[Dictionary] = []
var _clock: float = 0.0
var _packet_left: float = 0.0
var _slowest: float = 1.0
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
		_slowest = minf(_slowest, Engine.time_scale)
		_packet_left -= delta
		if _packet_left <= 0.0:
			_packet_left = PACKET_SEC
			_send_streams()
		_deliver()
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
	var bytes: PackedByteArray = var_to_bytes(args)
	if from.id != 1:
		_put(_sides[0], from.delay, "pose", &"at_once", var_to_bytes(from.me().pose()), from.id)
		_put(_sides[0], from.delay, part, what, bytes, from.id)
		return
	for side: Desk in _sides:
		if side.id != 1 and side.id != except:
			_put(side, side.delay, part, what, bytes, 1)


func _put(to: Desk, delay: float, part: String, what: StringName, bytes: PackedByteArray, from: int) -> void:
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
		match String(letter["part"]):
			"dead":
				side.yard.show_dead(args[0])
			"pose":
				if side.bodies.has(int(letter["from"])):
					side.bodies[int(letter["from"])].show_pose(args[0], args[1], args[2], args[3], letter["what"] == &"at_once")
			_:
				side.parts[letter["part"]].call(&"net_in", letter["what"], args, letter["from"])


func _send_streams() -> void:
	var data: PackedByteArray = _sides[0].yard.pack_dead()
	for side: Desk in _sides:
		if side.id != 1 and not data.is_empty():
			_put(side, side.delay, "dead", &"", var_to_bytes([data]), 1)
		for other: Desk in _sides:
			if other != side:
				_put(other, maxf(side.delay, other.delay), "pose", &"", var_to_bytes(side.me().pose()), side.id)


# --------------------------------------------------------------------------------------------
# The evening
# --------------------------------------------------------------------------------------------

func _run() -> void:
	GameSettings.save_enabled = false
	for number: int in [1, 2, 3]:
		var side: Desk = Desk.new()
		side.build(root, number, LATE_SEC if number == 3 else 0.0)
		_sides.append(side)
		await process_frame
	for side: Desk in _sides:
		_wire(side)
	_wired = true
	var host: Desk = _sides[0]
	host.yard.prepare()
	await _seconds(0.5)
	host.yard.go_dark(true)
	await _seconds(0.5)
	for side: Desk in _sides:
		side.police.place_aftermath_ready(false)
	await _seconds(0.5)
	var most: int = host.fight.config.max_zombies
	await _start()
	host.fight.config.max_zombies = 0          # nobody comes by themselves: the test sends whom it needs
	await _guns()
	await _hunted()
	await _grabbed()
	await _ammo()
	await _policeman()
	await _car()
	await _bitten_to_death()
	await _drive()
	await _all_dead()
	host.fight.config.max_zombies = most
	_check(_slowest >= 1.0, "a hit-stop slowed the game to %.2f" % _slowest)
	_wired = false
	await _clear()
	if _failures.is_empty():
		print("FIGHT_MIRROR_OK %d checks" % _checks)
	else:
		print("FIGHT_MIRROR_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _start() -> void:
	var host: Desk = _sides[0]
	_check(host.start(), "the host's fight did not start")
	await _seconds(0.3)
	for side: Desk in _sides.slice(1):
		_check(side.asked == 1 and not side.fight.running, "side %d: asked to start %d times" % [side.id, side.asked])
		_check(side.start(), "side %d: the fight did not start" % side.id)
	for side: Desk in _sides:
		_check(side.fight.networked and side.hud.networked and side.gun.feedback.networked, "side %d: not a network fight" % side.id)
		_check(side.fight.current_objective() == "Vyjdi ven" and side.fight.state.survivors.size() == 3, "side %d: '%s', %d survivors" % [side.id, side.fight.current_objective(), side.fight.state.survivors.size()])
	_check(_sides[1].fight.director == null and host.fight.director != null, "a mirror has a director")
	var one: FinaleDirector = FinaleDirector.new(host.fight.config)
	_check(is_equal_approx(host.fight.director.crowd_factor, 1.7) and one.crowd_factor == 1.0, "crowd factor %.2f" % host.fight.director.crowd_factor)
	var many: FinaleDirector = FinaleDirector.new(host.fight.config)
	many.crowd_factor = 1.7
	one.time = one.config.quiet_seconds + 0.1
	many.time = one.time
	_check(many.target_count(0) > one.target_count(0) and many.target_count(500) <= host.fight.config.max_zombies,
			"with three players %d come up, with one %d" % [many.target_count(0), one.target_count(0)])
	# The first one out (a joined player) opens the evening for all.
	_stand(3, SPOTS[3])
	await _seconds(0.5)
	for side: Desk in _sides:
		_check(side.fight.evening_stage == NightFight.EveningStage.TO_POLICE and side.fight.current_objective() == "Zachraň policistu",
				"side %d: stage %d '%s' after the first one left" % [side.id, side.fight.evening_stage, side.fight.current_objective()])
		_check(not side.said.is_empty() and side.said[-1][0].is_empty() and not side.said[-1][1].is_empty(), "side %d heard %s" % [side.id, side.said])
	for id: int in NAMES:
		_stand(id, SPOTS[id])
	await _seconds(0.3)


func _guns() -> void:
	for side: Desk in _sides:
		side.gun.take(side.me().active_camera().global_transform)
	await _seconds(NightGun.TAKE_SECONDS + 0.6)
	for side: Desk in _sides:
		for id: int in side.gun.remote_guns:
			_check(side.gun.remote_guns[id].is_out(), "side %d: %s has no pistol in the hand" % [side.id, NAMES[id]])
	var near: Desk = _sides[1]
	_look(2, SPOTS[2] + Vector3(0.0, 1.2, 14.0))
	_check(near.gun.fire(), "a joined player cannot fire")
	await _seconds(0.4)
	_check(_sides[0].gun.remote_guns[2].shots == 1 and _sides[2].gun.remote_guns[2].shots == 1 and _sides[0].gun.remote_guns[3].shots == 0,
			"the shot was not seen by the others")
	# The empty magazine is changed by itself, a shove breaks it off, and it begins again.
	near.gun.rounds = 1
	near.gun.spare = 30
	near.gun.fire()
	await _seconds(0.2)
	_check(near.gun.rounds == 0 and not near.gun.reloading(), "the reload came at once")
	_check(await _until(near.gun.reloading, 0.5), "the empty gun was not reloaded by itself")
	_check(near.fight.melee_shove(), "no shove during the reload")
	_check(not near.gun.reloading() and near.gun.rounds == 0 and near.gun.spare == 30, "the shove left %d rounds, %d spare" % [near.gun.rounds, near.gun.spare])
	_check(await _until(near.gun.reloading, 1.5), "the reload did not begin again after the shove")
	await _seconds(near.gun._reload_total + 0.3)
	_check(near.gun.rounds == near.gun._config.magazine_size and near.gun.spare == 30 - near.gun.rounds, "after the reload %d rounds, %d spare" % [near.gun.rounds, near.gun.spare])
	_check(_sides[0].gun.remote_guns[2].reloads == 2 and _sides[2].gun.remote_guns[2].reloads == 2, "the others saw %d reloads" % _sides[0].gun.remote_guns[2].reloads)


func _hunted() -> void:
	var host: Desk = _sides[0]
	for id: int in NAMES:
		var one: ZombieActor = _send(SPOTS[id] + Vector3(1.0, 0.0, -5.0))
		_check(one != null and one.target_id == id, "one beside %s hunts %d" % [NAMES[id], one.target_id if one != null else -1])
		_kill_all()
	# Between two of them it keeps the one it has; when the other is much nearer it turns.
	_stand(2, Vector3(10.0, 0.0, 16.6))
	_stand(3, Vector3(18.0, 0.0, 16.6))
	await _seconds(0.3)
	var actor: ZombieActor = _send(Vector3(13.7, 0.0, 16.6))
	actor.speed = 0.0
	var first: int = actor.target_id
	var turns: int = 0
	for step: int in range(12):
		actor.place(Vector3(14.6 if step % 2 == 0 else 13.4, 0.0, 16.6), Vector3.BACK)
		await _seconds(0.12)
		turns += 1 if actor.target_id != first else 0
	_check(turns == 0, "it wavers between two players at the same distance")
	var other: int = 5 - first
	actor.place(Vector3(17.0 if other == 3 else 11.0, 0.0, 14.8), Vector3.BACK)
	_check(await _until(func() -> bool: return actor.target_id == other, 1.0), "it does not turn to one who is much nearer")
	_kill_all()
	_stand(2, SPOTS[2])
	_stand(3, SPOTS[3])
	await _seconds(0.3)
	_check(host.fight.active_zombies().is_empty() and _sides[2].fight.active_zombies().is_empty(), "the dead still stand on side 3")


## Sends one of the dead at player `id` until it has hold of them on every computer.
func _take_hold(id: int) -> bool:
	var host: Desk = _sides[0]
	_send(host.bodies[id].global_position + Vector3(0.0, 0.0, -2.2))
	var held: bool = await _until(func() -> bool: return host.fight.state.life_of(id) == FinaleState.Life.GRABBED, 12.0)
	await _seconds(0.25)
	return held


func _grabbed() -> void:
	var host: Desk = _sides[0]
	var near: Desk = _sides[1]
	var far: Desk = _sides[2]
	# The late one is held and tears loose alone.
	_check(await _take_hold(3), "a joined player is never grabbed")
	for side: Desk in _sides:
		_check(side.fight.state.life_of(3) == FinaleState.Life.GRABBED and side.fight.is_player_grabbed() == (side.id == 3), "side %d: who is held" % side.id)
		var holder: ZombieActor = side.yard.actor_of(side.yard.code_of(side.fight._zombie(side.fight.state.held_by(3))))
		_check(holder != null and holder.is_holding() and side.yard.code_of(holder) == host.yard.code_of(host.fight._zombie(host.fight.state.held_by(3))), "side %d: another holder" % side.id)
	_check(far.gun.locked and far.hud.is_struggle_shown() and not near.gun.locked and not host.gun.locked, "whose gun is locked by the grab")
	_check(not far.fight.melee_shove() and not far.gun.fire() and not far.gun.reload(), "the one who is held shoves, shoots or reloads")
	for _press: int in range(14):
		if not far.fight.is_player_grabbed():
			break
		far.fight.struggle()
		await _seconds(0.1)
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(side.fight.state.life_of(3) == FinaleState.Life.ALIVE, "side %d: the struggle did not free" % side.id)
	_check(far.fight.break_frees == 1 and host.fight.break_frees == 0 and not far.gun.locked and not far.hud.is_struggle_shown(), "tearing loose is not shown to the one who did it")
	_kill_all()
	await _seconds(host.fight.config.grab_immunity + 0.3)
	# A teammate frees with a shove: the late one the first one.
	_check(await _take_hold(1), "the host is never grabbed")
	_stand(3, host.me().global_position + Vector3(1.0, 0.0, -1.2))
	var at_holder: Vector3 = host.fight._zombie(host.fight.state.held_by(1)).chest_point()
	_look(3, at_holder)
	await _seconds(0.3)
	_check(far.fight.melee_shove(), "no shove")
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.state.life_of(1) == FinaleState.Life.ALIVE, "side %d: a teammate's shove did not free" % side.id)
	_check(not host.gun.locked and host.fight.break_frees == 0, "the freed one's gun stays locked")
	_kill_all()
	_stand(3, SPOTS[3])
	await _seconds(host.fight.config.grab_immunity + 0.3)
	# And with a round, which is then this player's kill.
	_check(await _take_hold(2), "player 2 is never grabbed")
	var before: Array[int] = [host.fight.kills, near.fight.kills, far.fight.kills]
	var team: int = host.fight.team_kills
	var target: ZombieActor = far.fight._zombie(far.fight.state.held_by(2))
	far.yard.hit_figure(target, FinaleState.PART_HEAD, target.head_point(), Vector3.UP, Vector3.LEFT)
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.state.life_of(2) == FinaleState.Life.ALIVE and side.fight.team_kills == team + 1, "side %d: freed %s, %d kills of all" % [side.id, side.fight.state.life_of(2) == FinaleState.Life.ALIVE, side.fight.team_kills])
	_check([host.fight.kills, near.fight.kills, far.fight.kills] == [before[0], before[1], before[2] + 1], "whose kill: %d %d %d before %s" % [host.fight.kills, near.fight.kills, far.fight.kills, before])
	_check(far.fight.head_kills == 1 and far.fight.streak == 1, "the head and the streak are not the shooter's")
	_kill_all()
	await _seconds(host.fight.config.grab_immunity + 0.3)


func _ammo() -> void:
	var near: Desk = _sides[1]
	var spare: Array[int] = [_sides[0].gun.spare, near.gun.spare, _sides[2].gun.spare]
	_check(near.fight.take_ammo("car") and not near.fight.take_ammo("car"), "the magazines at the car are not taken once")
	await _seconds(0.3)
	_check(near.gun.spare == spare[1] + NightFight.AMMO_PICKUP_ROUNDS and _sides[0].gun.spare == spare[0] and _sides[2].gun.spare == spare[2], "one player's ammunition is another's")
	_check(_sides[2].fight.take_ammo("car") and _sides[2].gun.spare == spare[2] + NightFight.AMMO_PICKUP_ROUNDS, "the magazines were gone for the others")


func _policeman() -> void:
	var host: Desk = _sides[0]
	var lies: Vector3 = host.police.policeman.global_position
	_stand(3, lies + Vector3(2.5, 0.0, 1.5))
	_check(await _until(func() -> bool: return host.fight.policeman_zombie != null, 1.5), "the policeman does not rise before a joined player")
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.evening_stage == NightFight.EveningStage.KILL_POLICE and side.fight.policeman_zombie != null, "side %d: stage %d" % [side.id, side.fight.evening_stage])
		_check(side.yard.code_of(side.fight.policeman_zombie) == host.yard.code_of(host.fight.policeman_zombie) and not side.police.policeman.visible,
				"side %d: another policeman" % side.id)
	_check(host.fight.policeman_zombie.target_id == 3, "the policeman hunts %d" % host.fight.policeman_zombie.target_id)
	_check(await _until(host.fight.policeman_zombie.is_active, 4.0), "the policeman stays lying")
	await _seconds(0.3)
	var him: ZombieActor = _sides[1].fight.policeman_zombie
	_check(him.is_active() and him.global_position.distance_to(host.fight.policeman_zombie.global_position) < 0.4, "the policeman stands elsewhere on side 2")
	for _round: int in range(3):
		_sides[1].yard.hit_figure(him, FinaleState.PART_HEAD, him.head_point(), Vector3.UP, Vector3.LEFT)
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.evening_stage == NightFight.EveningStage.TO_CAR and side.fight.can_try_car(), "side %d: stage %d after the policeman" % [side.id, side.fight.evening_stage])
	_kill_all()
	_stand(3, SPOTS[3])
	await _seconds(0.3)


func _car() -> void:
	var host: Desk = _sides[0]
	var near: Desk = _sides[1]
	var far: Desk = _sides[2]
	_check(near.fight.try_start_car(), "a joined player cannot try the starter")
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(side.fight.starter_tried and side.fight.can_open_hood(), "side %d: the starter" % side.id)
	_check(far.fight.open_car_hood(), "a joined player cannot open the hood")
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.hood_open and side.fight.can_fix_hood(), "side %d: the hood" % side.id)
	# Player 2 works, lets go for a moment, and works on.
	_stand(2, _at_hood())
	await _seconds(0.3)
	near.fight.set_hood_hold(true)
	await _seconds(1.5)
	for side: Desk in _sides:
		_check(side.fight.hood_worker == 2 and absf(side.fight.hood_progress - host.fight.hood_progress) < 0.06 and side.fight.hood_progress > 0.15,
				"side %d: worker %d, %.2f done, the host %.2f" % [side.id, side.fight.hood_worker, side.fight.hood_progress, host.fight.hood_progress])
		_check(side.fight.is_hood_working() == (side.id == 2) and side.gun.locked == (side.id == 2), "side %d: whose hands are full" % side.id)
	near.fight.set_hood_hold(false)
	await _seconds(0.3)
	_check(host.fight.hood_worker == 0 and not near.gun.locked and host.fight.hood_progress > 0.05, "letting go of the hood")
	near.fight.set_hood_hold(true)
	_check(await _until(func() -> bool: return host.fight.engine_running, NightFight.HOOD_REPAIR_SEC + 1.0), "the engine does not run (%.2f)" % host.fight.hood_progress)
	near.fight.set_hood_hold(false)
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(side.fight.engine_running and side.fight.can_board_car() and side.fight.current_objective() == "Nastup do auta" and not side.gun.locked,
				"side %d: the engine %s, '%s'" % [side.id, side.fight.engine_running, side.fight.current_objective()])
	# Not without the others.
	_check(near.fight.board_and_escape(), "a joined player cannot ask to board")
	await _seconds(0.3)
	for side: Desk in _sides:
		_check(not side.fight.is_escaping(), "side %d: the car left without the others" % side.id)
	_check(near.fight.last_hint == "Počkej na ostatní" and far.fight.last_hint.is_empty() and host.fight.last_hint.is_empty(), "who is told to wait")
	_check(not host.fight.board_and_escape() and host.fight.last_hint == "Počkej na ostatní", "the host leaves without the others")


func _bitten_to_death() -> void:
	var host: Desk = _sides[0]
	var far: Desk = _sides[2]
	_check(await _take_hold(3), "player 3 is not grabbed a second time")
	_check(await _until(func() -> bool: return host.fight.state.bites_of(3) >= 1, 6.0), "it does not bite")
	await _seconds(0.3)
	_check(far.fight.state.bites_of(3) == host.fight.state.bites_of(3), "the bites are not told")
	_check(await _until(func() -> bool: return not host.fight.state.is_alive(3), 15.0), "the bites do not kill")
	await _seconds(0.4)
	for side: Desk in _sides:
		_check(not side.fight.state.is_alive(3) and side.fight.is_player_dead() == (side.id == 3) and side.fight.state.living_count() == 2, "side %d: who is dead" % side.id)
	_check(host.fight.director.crowd_factor < 1.5, "as many come as before the death")
	await _seconds(NightFight.DEATH_VIEW_SECONDS + 1.2)
	_check(far.fight.spectated() == 1, "the dead one watches through %d, the nearest is 1" % far.fight.spectated())
	var eyes: Camera3D = far.world.get_camera_3d()
	_check(eyes != null and eyes.global_position.distance_to(host.me().eye_position()) < 0.15, "the view is not at the teammate's eyes")
	_check(not far.hud.is_end_shown() and far.fight.running, "the evening ended for the dead one")
	_check(absf(host.bodies[3].rig.transform.basis.y.y) < 0.4 and not host.gun.remote_guns[3].is_out(), "the dead one still stands")
	# The one that fed goes on after somebody who lives.
	var fed: ZombieActor = host.fight.active_zombies()[0]
	_check(await _until(func() -> bool: return fed.target_id != 3 and fed.target != null, 8.0), "the one that fed hunts nobody")
	_kill_all()
	# Nobody moves the car's ways for the dead one: the two who live are enough.
	_stand(1, _at_hood() + Vector3(0.0, 0.0, 0.9))
	await _seconds(0.3)


func _drive() -> void:
	var host: Desk = _sides[0]
	_check(_sides[1].fight.board_and_escape(), "boarding")
	await _seconds(0.3)
	var gone: Array[Vector3] = []
	for side: Desk in _sides:
		_check(side.fight.is_escaping() and side.fight._escape_zombies.size() == 8 and side.world.get_camera_3d() == side.fight._escape_camera, "side %d: no drive" % side.id)
		_check(side.fight.spectated() == 0, "side %d still watches" % side.id)
		gone.append(side.police.car_node().global_position)
	await _seconds(4.0)
	for side: Desk in _sides:
		_check(side.fight.escape_kills == host.fight.escape_kills and side.fight.escape_kills > 0, "side %d: %d ran over, the host %d" % [side.id, side.fight.escape_kills, host.fight.escape_kills])
		_check(side.police.car_node().global_position.distance_to(host.police.car_node().global_position) < 2.5, "side %d: the car is elsewhere" % side.id)
	await _seconds(NightFight.ESCAPE_DURATION - 3.9)
	for side: Desk in _sides:
		_check(side.fight.evening_stage == NightFight.EveningStage.ESCAPED and side.hud.is_end_shown() and side.hud._end_title.text.contains("Unikli"), "side %d: no end card ('%s')" % [side.id, side.hud._end_title.text])
		_check(side.hud.end_names_text() == "Přežili: Alfa  ·  Bravo\nNepřežili: Cyril", "side %d: names '%s'" % [side.id, side.hud.end_names_text()])
		_check_again(side)
		_check(side.fight.team_kills == host.fight.team_kills, "side %d: %d kills of all, the host %d" % [side.id, side.fight.team_kills, host.fight.team_kills])


## The end card: the host can start the next round, the others only read who does it; the menu is there for everybody.
func _check_again(side: Desk) -> void:
	var button: Button = side.hud._end_restart
	_check(side.hud._end_menu.visible and button.visible, "side %d: a button is missing on the end card" % side.id)
	_check(button.disabled == (side.id != 1), "side %d: starting again is %s" % [side.id, "off" if button.disabled else "on"])
	_check(button.text == ("Znovu od setmění" if side.id == 1 else "Další kolo spustí Alfa"), "side %d: the button says '%s'" % [side.id, button.text])


## A second fight on the same boards: they die one after another, the host first.
func _all_dead() -> void:
	var host: Desk = _sides[0]
	for side: Desk in _sides:
		side.fight.running = false
	_check(host.start(), "no second fight")
	host.fight.config.max_zombies = 0
	for side: Desk in _sides.slice(1):
		_check(side.start(), "side %d: no second fight" % side.id)
	for id: int in NAMES:
		_stand(id, SPOTS[id])
	await _seconds(0.5)
	host.fight.state.kill_survivor(1)
	await _seconds(NightFight.DEATH_VIEW_SECONDS + 1.2)
	_check(host.fight.spectated() == 2 and not host.hud.is_end_shown(), "the dead host watches through %d" % host.fight.spectated())
	_check(await _take_hold(2), "with the host dead nobody is grabbed")
	_check(_sides[1].fight.is_player_grabbed(), "the grab is not told with the host dead")
	host.fight.state.kill_survivor(2)
	_check(await _until(func() -> bool: return host.fight.spectated() == 3, 3.0), "the dead host does not go on to the last one who lives")
	# The last one who lives leaves the game: that is the end, too, for the ones who stayed.
	host.fight.drop_player(3)
	await _seconds(0.3)
	_check(not _sides[1].fight._players.has(3) and _sides[1].fight.state.living_count() == 0, "side 2 does not know that 3 left")
	await _seconds(NightFight.DEATH_VIEW_SECONDS + NightFight.EVENING_DEATH_FADE_SEC + 1.0)
	for side: Desk in _sides.slice(0, 2):
		_check(side.fight.is_evening_death_finished() and side.hud.is_end_shown() and side.hud._end_title.text.contains("Konec"), "side %d: no end when all are dead ('%s')" % [side.id, side.hud._end_title.text])
		_check(side.hud.end_names_text() == "Alfa  ·  Bravo", "side %d: names '%s'" % [side.id, side.hud.end_names_text()])
		_check_again(side)


# --------------------------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------------------------

## Where one stands to work under the hood.
func _at_hood() -> Vector3:
	return _sides[0].police.hood_interact_point() * Vector3(1.0, 0.0, 1.0) + Vector3(0.0, 0.0, 0.9)


## A player walks on their own computer; the others see it by the poses.
func _stand(id: int, at: Vector3) -> void:
	for side: Desk in _sides:
		if side.id == id:
			var ground: float = side.yard.arena.ground_height(at.x, at.z, 0.0)
			side.me().place_at(Vector3(at.x, ground + 0.02, at.z), Vector3.BACK)


func _look(id: int, point: Vector3) -> void:
	for side: Desk in _sides:
		if side.id == id:
			side.me().look_at_point(point)


func _send(at: Vector3) -> ZombieActor:
	return _sides[0].fight.spawn_at(at)


## The host's dead fall down, all of them.
func _kill_all() -> void:
	var host: Desk = _sides[0]
	for actor: ZombieActor in host.fight.active_zombies():
		while actor.is_active():
			host.yard.hit_figure(actor, FinaleState.PART_HEAD, actor.head_point(), Vector3.UP, Vector3.LEFT)


func _seconds(seconds: float) -> void:
	var till: float = _clock + seconds
	while _clock < till:
		await process_frame


func _until(done: Callable, seconds: float) -> bool:
	var till: float = _clock + seconds
	while _clock < till:
		if bool(done.call()):
			return true
		await process_frame
	return bool(done.call())


func _clear() -> void:
	for kind: String in ["AudioStreamPlayer3D", "AudioStreamPlayer"]:
		for node: Node in root.find_children("*", kind, true, false):
			node.call(&"stop")
			node.set(&"stream", null)
	CharacterWounds.clear_all_stains()
	for side: Desk in _sides:
		side.world.queue_free()
		side.parts.clear()
	_sides.clear()
	_post.clear()
	for _frame: int in range(12):
		await process_frame
