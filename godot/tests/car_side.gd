extends RefCounted
## Side test of the patrol car: the player walks to it, reads where to stand, and gets it going with [E] at every step up
## to the escape; from the wrong side of the car the prompt says where to go (`--side-test`, see `clubhouse_game.gd`).

var _problems: PackedStringArray = PackedStringArray()


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var player: PlayerController = game._player
	var fight: NightFight = game._fight
	var police: NightPolice = game._police
	var yard: NightYard = game._yard
	game._probe_input = true
	game._state.set_power(false)
	yard.go_dark(true)
	for key: String in game.BOARDS_ON:
		var boards: NightBoards = game._boards.get(key)
		if boards != null:
			boards.seal_instantly()
	police.place_aftermath_ready(false)
	if not game._gun.has_gun:
		game._gun.take(player.active_camera().global_transform)
	game._night.stage = NightTurn.Stage.CALL
	game.unlock_door()
	await game._seconds(1.0)
	fight.set_grab_enabled(false)
	var porch: Vector3 = game._room.door_outside(1.15)
	player.place_at(_ground(yard, porch), Vector3.BACK)
	await game._wait_for(func() -> bool: return fight.evening_stage == NightFight.EveningStage.TO_POLICE, 4.0)
	await _walk(game, police.policeman.global_position, 4.0)
	await game._wait_for(func() -> bool: return fight.policeman_zombie != null, 4.0)
	if fight.policeman_zombie == null:
		_problems.append("the policeman does not get up")
		return _problems
	await _walk(game, police.car_node().global_position, 3.4)
	_expect(game, "Nejdřív zastřel policistu", "before the policeman is down")
	await game._wait_for(func() -> bool: return fight.policeman_zombie.is_active(), 5.0)
	for _shot: int in range(4):
		if fight.policeman_zombie.is_active():
			yard.hit_figure(fight.policeman_zombie, FinaleState.PART_HEAD, fight.policeman_zombie.head_point(), Vector3.UP, Vector3.FORWARD, 1.0, "Head")
	await game._wait_for(func() -> bool: return fight.evening_stage == NightFight.EveningStage.TO_CAR, 4.0)
	_clear(fight)
	await _look_from(game, police.driver_door_point(), 5.5, "car_1_from_afar")

	# The other side of the car: told where to go, nothing to press.
	var car: Node3D = police.car_node()
	player.place_at(_ground(yard, car.global_transform * Vector3(1.7, 0.0, 0.1)), car.global_position - player.global_position)
	await game._seconds(0.4)
	_expect(game, "Nastartovat jde od dveří řidiče", "on the far side")

	# Round the front of the car to the driver's door (the yard's paths do not know the parked car).
	for round_it: Vector3 in [Vector3(2.0, 0.0, -3.4), Vector3(-2.6, 0.0, -3.4), Vector3(-2.8, 0.0, 0.1)]:
		await _walk(game, car.global_transform * round_it, 0.5)
	await _walk(game, police.driver_door_point(), 1.2)
	player.look_at_point(player.eye_position() + Vector3(0.0, 0.2, 5.0))
	await game._seconds(0.3)
	_expect(game, "[E] Zkusit nastartovat", "at the driver's door, looking away")
	player.look_at_point(car.global_position + Vector3.UP)
	await game._seconds(0.3)
	await game._shot("car_2_door", true)
	_press(game)
	await game._seconds(0.5)
	_stage(fight, NightFight.EveningStage.OPEN_HOOD, "the starter")

	for round_it: Vector3 in [Vector3(-2.8, 0.0, -0.6), Vector3(-2.4, 0.0, -3.4)]:
		await _walk(game, car.global_transform * round_it, 0.5)
	await _walk(game, police.hood_point(), 1.2)
	player.look_at_point(police.hood_interact_point())
	await game._seconds(0.3)
	_expect(game, "[E] Otevřít kapotu", "in front of the car")
	await game._shot("car_3_hood", true)
	_press(game)
	await game._seconds(0.6)
	_stage(fight, NightFight.EveningStage.FIX_HOOD, "opening the hood")
	if not game._fight_hud.is_hood_repair_shown():
		_problems.append("at the open hood nothing says to hold [E]")
	game._test_hold = true
	await game._seconds(1.5)
	await game._shot("car_4_repair", true)
	await game._wait_for(func() -> bool:
		_clear(fight)
		return fight.engine_running, NightFight.HOOD_REPAIR_SEC + 4.0)
	game._test_hold = false
	_stage(fight, NightFight.EveningStage.BOARD_CAR, "holding [E] at the hood")

	for round_it: Vector3 in [Vector3(-2.4, 0.0, -3.4), Vector3(-2.8, 0.0, 0.1)]:
		await _walk(game, car.global_transform * round_it, 0.5)
	await _walk(game, police.driver_door_point(), 1.2)
	await game._seconds(0.3)
	_expect(game, "[E] Nastoupit a odjet", "at the door with the engine running")
	await game._shot("car_5_board", true)
	_press(game)
	await game._seconds(1.5)
	if not fight.is_escaping():
		_problems.append("the car does not leave")
	await game._shot("car_6_drive", true)
	return _problems


func _stage(fight: NightFight, wanted: NightFight.EveningStage, after: String) -> void:
	print("CAR %s: stage %s" % [after, NightFight.EveningStage.keys()[fight.evening_stage]])
	if fight.evening_stage != wanted:
		_problems.append("%s led to %s" % [after, NightFight.EveningStage.keys()[fight.evening_stage]])


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _expect(game: Control, text: String, where: String) -> void:
	var shown: String = game._prompt_text(game._options(game._player))
	print("CAR %s: '%s'" % [where, shown])
	if not shown.contains(text):
		_problems.append("%s the prompt is '%s'" % [where, shown])


func _clear(fight: NightFight) -> void:
	for actor: ZombieActor in fight.active_zombies():
		if fight.player.global_position.distance_to(actor.global_position) < 9.0:
			fight.yard.hit_figure(actor, FinaleState.PART_HEAD, actor.head_point(), Vector3.UP, Vector3.FORWARD, 1.0, "Head")


func _ground(yard: NightYard, at: Vector3) -> Vector3:
	return Vector3(at.x, yard.arena.ground_height(at.x, at.z, at.y) + 0.02, at.z)


## Walks like a player does, along the yard's paths, until `near` metres from `to`.
@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _walk(game: Control, to: Vector3, near: float) -> void:
	var player: PlayerController = game._player
	var map: RID = game._yard.arena.get_world_3d().navigation_map
	var end: int = Time.get_ticks_msec() + 7000
	while Time.get_ticks_msec() < end:
		var gap: Vector3 = to - player.global_position
		if Vector2(gap.x, gap.z).length() <= near:
			break
		var next: Vector3 = to
		for point: Vector3 in NavigationServer3D.map_get_path(map, player.global_position, to, true):
			if Vector2(point.x - player.global_position.x, point.z - player.global_position.z).length() > 0.4:
				next = point
				break
		player.look_at_point(Vector3(next.x, player.eye_position().y, next.z))
		player.set_move(Vector2(0.0, 1.0), true)
		_clear(game._fight)
		await game._frames(1)
	player.set_move(Vector2.ZERO)
	await game._frames(3)
	var left: Vector3 = to - player.global_position
	print("CAR walked to %.1f m from the place" % Vector2(left.x, left.z).length())
	if Vector2(left.x, left.z).length() > near + 0.3:
		_problems.append("cannot walk to %s (%.1f m left)" % [to, Vector2(left.x, left.z).length()])


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func _look_from(game: Control, place: Vector3, away: float, shot: String) -> void:
	var player: PlayerController = game._player
	var back: Vector3 = player.global_position - place
	back.y = 0.0
	if back.length() < 0.5:
		back = Vector3(-1.0, 0.0, -1.0)
	player.place_at(_ground(game._yard, place + back.normalized() * away), -back)
	player.look_at_point(place + Vector3.UP * 0.8)
	await game._seconds(0.8)
	await game._shot(shot, true)


@warning_ignore("unsafe_method_access")
func _press(game: Control) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = KEY_E
	event.keycode = KEY_E
	event.pressed = true
	game._unhandled_input(event)
