class_name NetNightTest
extends NetStoryTest
## The night for the copies of `NetAutotest`: the turn of the evening, the crate, the fight, a death and the drive away.

const PORCH_GAP: float = 0.9

var night: NightTurn = null
var yard: NightYard = null
var fight: NightFight = null
var gun: NightGun = null
var _guards: bool = false


func _init(test: NetAutotest) -> void:
	super(test)
	night = g.get("_night")
	yard = g.get("_yard")
	fight = g.get("_fight")
	gun = g.get("_gun")


func last() -> int:
	return Net.players.size()


func stand(at: Vector3, look: Vector3) -> void:
	player().place_at(Vector3(at.x, 0.0, at.z), Vector3(look.x - at.x, 0.0, look.z - at.z).normalized())
	player().look_at_point(look)
	await t.wait(0.15)


## Outside: on the snow, not in it.
func stand_outside(at: Vector3, look: Vector3) -> void:
	player().place_at(Vector3(at.x, yard.arena.ground_height(at.x, at.z, 0.3) + 0.02, at.z), Vector3(look.x - at.x, 0.0, look.z - at.z).normalized())
	player().look_at_point(look)
	await t.wait(0.15)


## The message comes to everybody; `quick`: the light dies at once.
func into_the_dark(quick: bool) -> void:
	await t.together("before the night")
	if not state().seat_of(me).is_empty():
		state().request_stand(me)
	if me == 1:
		g.call("start_turn")
	await t.until("the message has come", func() -> bool: return bool(g.get("_mum_posted")))
	var thread: String = g.get("_night_thread")
	t.say("the message is in '%s'" % thread)
	t.check((me == 1) == (thread == "mama" or thread == String(g.get("MUM_THREAD"))), "Mum writes only to the host")
	if quick:
		await t.wait(0.4)
		if me == 1:
			night._set_stage(NightTurn.Stage.DARK)
	else:
		await t.wait(1.0)
		((g.get("_phone") as PhoneCarry).device.os.messages).mark_read(thread)
	await t.until("it is dark here", func() -> bool: return night.stage >= NightTurn.Stage.DARK and yard.is_dark() and not state().power, 40.0)
	await t.together("dark")


func board(key: String) -> void:
	var boards: NightBoards = g.call("night_boards", key)
	await t.until("%s: boarding begins" % key, func() -> bool: return boards.active or boards.is_done())
	# All of them hammer, each from a place of their own.
	var side: Vector3 = boards.inward().cross(Vector3.UP) * (0.35 if me % 2 == 0 else -0.35)
	await stand(boards.centre() + boards.inward() * 1.1 + side, boards.centre())
	var end: int = Time.get_ticks_msec() + 45000
	while not boards.is_done() and Time.get_ticks_msec() < end:
		player().look_at_point(boards.next_point())
		await t.wait(0.12 + 0.05 * me)
		g.call("_board_click", key)
		await t.wait(0.12)
	t.check(boards.is_done(), "%s is boarded up here (%d of %d)" % [key, boards.boards_up, boards.slots])
	await t.shot("boards_" + key)


func evening_turn() -> void:
	await into_the_dark(false)
	await t.shot("dark")
	var room: ClubhouseRoom = g.get("_room")
	if me == last():
		g.call("set_torch", true)
		var window: Vector3 = ClubhouseRoom._vec((room.data["front_window"] as Dictionary)["center"])
		await stand(window + Vector3(-0.35, 0.0, -0.75), window + Vector3(-0.35, 0.0, 3.0))
	# With the curtains drawn nobody sees them, they come all the same, only later.
	await t.until("the figures are on their way", func() -> bool:
		return night.figures_out or yard.figures.any(func(actor: ZombieActor) -> bool: return actor.visible), 40.0)
	await t.wait(4.0)
	await t.shot("figures")
	await t.until("they bang on the door", func() -> bool: return night.stage >= NightTurn.Stage.BANGING, 45.0)
	var seen: int = 0
	for actor: ZombieActor in yard.figures:
		seen += 1 if actor.visible else 0
	t.check(seen >= 3, "%d of the dead are in sight here" % seen)
	if me == last():
		t.check(g.call("lock_door"), "the door can be locked")
	await t.until("the door is locked", func() -> bool: return night.door_locked())
	await board("front_window")
	await t.until("the east window breaks", func() -> bool: return night.stage >= NightTurn.Stage.BOARD_EAST, 15.0)
	await t.wait(0.8)
	await t.shot("east_broken")
	t.check((g.get("_window") as NightWindow).broken, "the glass is gone here")
	await board("window")
	await t.until("the house is sealed", func() -> bool: return night.stage >= NightTurn.Stage.SEALED)


## Straight to the sealed house.
func skip_to_sealed() -> void:
	await into_the_dark(true)
	for key: String in ["front_window", "window"]:
		(g.call("night_boards", key) as NightBoards).seal_instantly()
	await t.together("boards up")
	if me == 1:
		night._send_figures()
		night._set_stage(NightTurn.Stage.SEALED)


func crate() -> void:
	await t.until("the crate's turn", func() -> bool: return night.stage >= NightTurn.Stage.CRATE, 15.0)
	var chest: NightCrate = g.get("_crate")
	if not bool(g.call("has_crate_key")):
		g.set("_has_crate_key", true)           # the vase has its own step in the clubhouse part
	await t.together("crate")
	var middle: Vector3 = chest.gun_point()
	var to_room: Vector3 = Vector3(-middle.x, 0.0, -middle.z).normalized()
	await stand(middle + to_room * (0.8 + 0.3 * (me - 1)), middle)
	if me == last():
		t.check(g.call("unlock_crate"), "the key fits")
	await t.until("the lock is off", func() -> bool: return chest.lock_off)
	await t.together("lock off")
	if me == last():
		g.set("_test_hold", true)
		t.check(chest.begin_lift(), "the lid can be taken")
		for _pull: int in range(10):
			chest.lift_by(60.0)
			await t.wait(0.05)
	await t.until("the crate is open", func() -> bool: return chest.is_open)
	g.set("_test_hold", false)
	await t.wait(0.8)
	await t.shot("crate")
	await t.until("the guns can be taken", func() -> bool: return chest.gun_there and night.stage >= NightTurn.Stage.GUNS)
	await t.wait(0.4 * me)
	t.check(g.call("take_gun"), "a pistol for player %d" % me)
	await t.together("armed")
	t.check(gun.has_gun, "the pistol is in the hand")
	await t.until("the others hold theirs", func() -> bool:
		return others().all(func(id: int) -> bool: return gun.remote_guns.has(id) and gun.remote_guns[id].is_out()))
	await t.shot("armed")
	await t.until("the policeman calls", func() -> bool: return night.stage >= NightTurn.Stage.CALL, 60.0)


func skip_to_call() -> void:
	await into_the_dark(true)
	for key: String in ["front_window", "window"]:
		(g.call("night_boards", key) as NightBoards).seal_instantly()
	(g.get("_police") as NightPolice).place_aftermath_ready(false)
	await t.together("aftermath")
	if me == 1:
		night._set_stage(NightTurn.Stage.CALL)
	await t.until("the policeman calls", func() -> bool: return night.stage >= NightTurn.Stage.CALL)


## `dies`: how many of the last players the dead get before the drive.
func the_fight(dies: int) -> void:
	var police: NightPolice = g.get("_police")
	var room: ClubhouseRoom = g.get("_room")
	if me == last():
		t.check(g.call("unlock_door"), "the door can be unlocked")
	await t.until("the fight runs here", func() -> bool: return fight.running and fight.evening_mode, 20.0)
	await t.together("fight")
	await t.wait(1.0)
	var porch: Vector3 = room.door_outside(1.2)
	await stand_outside(porch + Vector3((me - 1) * PORCH_GAP - 0.4, 0.0, 0.0), porch + Vector3(0.0, 1.4, 8.0))
	await t.until("out to the policeman", func() -> bool: return fight.evening_stage >= NightFight.EveningStage.TO_POLICE)
	await t.shot("yard")
	if me == last():
		var lies: Vector3 = police.policeman.global_position
		var way: Vector3 = Vector3(porch.x - lies.x, 0.0, porch.z - lies.z).normalized()
		await stand_outside(lies + way * 4.0, lies)
	await t.until("the policeman turns", func() -> bool: return fight.evening_stage >= NightFight.EveningStage.KILL_POLICE, 20.0)
	await t.wait(1.0)
	await t.shot("policeman")
	var end: int = Time.get_ticks_msec() + 15000
	while fight.evening_stage == NightFight.EveningStage.KILL_POLICE and Time.get_ticks_msec() < end:
		if me == last() and fight.policeman_zombie != null and is_instance_valid(fight.policeman_zombie) and fight.policeman_zombie.is_active():
			shoot(fight.policeman_zombie)
		await t.wait(0.3)
	await t.until("the way to the car is free", func() -> bool: return fight.evening_stage >= NightFight.EveningStage.TO_CAR)
	await t.together("to the car")
	if (g.get("_phone") as PhoneCarry).is_up():
		g.call("_phone_down")
	t.check(fight.take_ammo("car"), "ammunition for each")
	await t.until("what everybody is told can be read", func() -> bool: return (g.get("_subtitle") as Control).visible, 6.0)
	await t.shot("told")

	# One of the dead gets the last player; the host shoots it off them.
	var car: Vector3 = police.driver_door_point()
	await stand_outside(car + Vector3(-0.9 * (me - 1), 0.0, -1.8), car)
	await t.together("at the car")
	await grab_and_free()

	if me == last():
		t.check(fight.try_start_car(), "the starter can be tried")
	await t.until("it does not start", func() -> bool: return fight.evening_stage >= NightFight.EveningStage.OPEN_HOOD)
	await t.wait(0.5)
	if me == 1:
		t.check(fight.open_car_hood(), "the hood can be opened")
	await t.until("the hood is open", func() -> bool: return fight.evening_stage >= NightFight.EveningStage.FIX_HOOD)
	if me == last():
		var hood: Vector3 = police.hood_point()
		var at: Vector3 = hood + (player().global_position - hood).normalized() * 0.9
		await stand_outside(at, police.hood_interact_point())
		g.set("_test_hold", true)
	else:
		guard()
	await t.wait(1.5)
	await t.shot("hood")
	var told: Array[int] = [0]
	await t.until("the engine runs", func() -> bool:
		if Time.get_ticks_msec() > told[0]:
			told[0] = Time.get_ticks_msec() + 4000
			t.say("hood %.2f by %d, lives %s, %.1f m from it, %d of the dead" % [fight.hood_progress, fight.hood_worker,
					others().map(func(id: int) -> int: return fight.state.life_of(id)) + [fight.state.life_of(me)],
					player().global_position.distance_to(police.hood_point()), fight.active_zombies().size()])
		return fight.engine_running, 60.0)
	_guards = false
	g.set("_test_hold", false)
	await t.together("engine")
	if dies > 0:
		await death(dies)
	if dies >= last():
		await t.until("the end card", func() -> bool: return (g.get("_fight_hud") as NightFightHud).is_end_shown() or fight._end_shown, 30.0)
		await t.shot("lost")
		await again()
		return
	if me == 1:
		await t.wait(0.5)
		t.check(fight.board_and_escape(), "all stand at the car")
	await t.until("the car leaves", func() -> bool: return fight.is_escaping())
	await t.wait(2.5)
	await t.shot("drive")
	await t.until("the end", func() -> bool: return (g.get("_fight_hud") as NightFightHud).is_end_shown(), 25.0)
	await t.wait(1.0)
	t.say("names: " + (g.get("_fight_hud") as NightFightHud).end_names_text().replace("\n", " | "))
	await t.shot("end")


func shoot(actor: ZombieActor) -> void:
	yard.hit_figure(actor, FinaleState.PART_HEAD, actor.head_point(), Vector3.UP, (actor.head_point() - player().eye_position()).normalized(), 1.0, "Head")


## Shoots whoever comes near anybody, as a player on guard would.
func guard() -> void:
	_guards = true
	while _guards and t.failed.is_empty() and is_instance_valid(fight):
		await t.wait(0.25)
		for actor: ZombieActor in fight.active_zombies():
			if Net.ids().any(func(id: int) -> bool:
					return body_of(id) != null and body_of(id).global_position.distance_to(actor.global_position) < 6.0):
				shoot(actor)
				break


func grab_and_free() -> void:
	var held: Array[ZombieActor] = [null]
	if me == 1:
		held[0] = await somebody_dead_at(last())
		fight.state.survivors[last()]["immune"] = 0.0
		fight.state.grab(held[0].zombie_id, last())
	await t.until("player %d is held" % last(), func() -> bool: return fight.state.life_of(last()) == FinaleState.Life.GRABBED)
	await t.wait(0.7)
	await t.shot("held")
	await t.together("held")
	if me == 1:
		for _round: int in range(4):
			if held[0].is_active():
				shoot(held[0])
			await t.wait(0.2)
	await t.until("player %d is free again" % last(), func() -> bool: return fight.state.life_of(last()) == FinaleState.Life.ALIVE)
	await t.together("free")


## Host: one of the dead right at a player: a new one, or the nearest when the yard is full.
func somebody_dead_at(victim: int) -> ZombieActor:
	var prey: Vector3 = body_of(victim).global_position
	var actor: ZombieActor = fight.spawn_at(prey + Vector3(-1.0, 0.0, 0.4), &"common")
	var end: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < end and (actor == null or not actor.is_active()):
		await t.wait(0.1)
		if actor == null:
			var near: Array[ZombieActor] = fight.active_zombies()
			near.sort_custom(func(a: ZombieActor, b: ZombieActor) -> bool:
				return a.global_position.distance_to(prey) < b.global_position.distance_to(prey))
			actor = near[0] if not near.is_empty() else fight.spawn_at(prey + Vector3(-1.0, 0.0, 0.4), &"common")
	return actor


## The dead get the last `count` players, one after another.
func death(count: int) -> void:
	for victim: int in range(last(), last() - count, -1):
		if me == 1:
			var killer: ZombieActor = await somebody_dead_at(victim)
			for id: int in Net.ids():
				fight.state.survivors[id]["immune"] = 0.0 if id == victim else 600.0       # only the victim falls now
			fight.state.grab(killer.zombie_id, victim)
			for _bite: int in range(8):
				if fight.state.life_of(victim) == FinaleState.Life.GRABBED:
					fight.state.step(fight.config.bite_interval + 0.1)
					await t.wait(0.1)
		await t.until("player %d is dead" % victim, func() -> bool: return fight.state.life_of(victim) == FinaleState.Life.DEAD, 40.0)
		await t.together("dead %d" % victim)
	if me > last() - count and count < last():
		t.say("lives %s" % str(Net.ids().map(func(id: int) -> int: return fight.state.life_of(id))))
		await t.until("the dead one watches a teammate", func() -> bool: return fight.spectated() != 0, 20.0)
	await t.wait(2.0)
	await t.shot("after_death")
	if me == 1:
		for actor: ZombieActor in fight.active_zombies():
			shoot(actor)
			shoot(actor)
	await t.together("after death")


## The host starts another round for all from the end card: everybody lands in a new game, still connected.
func again() -> void:
	await t.together("the end is seen")
	var old: Node = g
	var count: int = Net.players.size()
	if me == 1:
		(g.get("_fight_hud") as NightFightHud).restart_requested.emit()
	await t.until("a new game stands", func() -> bool:
		var now: Node = t.get_tree().current_scene
		return now != null and now != old and now.has_method("net_in"), 90.0)
	await t.wait(1.0)
	t.game = t.get_tree().current_scene
	var round_two: NetNightTest = NetNightTest.new(t)
	t.check(Net.players.size() == count, "all are still connected")
	await t.until("the others are seen again", func() -> bool:
		return others().all(func(id: int) -> bool: return round_two.body_of(id) != null and round_two.body_of(id).visible), 40.0)
	await t.together("round two")
	t.check(not round_two.fight.running and round_two.state().power, "the evening is before the night again")
	await round_two.into_the_dark(true)
