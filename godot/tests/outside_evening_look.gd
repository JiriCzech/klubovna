extends SceneTree
## End-to-end verification and visual inspection of going outside during the normal evening
## (Stage.IDLE) and inspecting the outdoor woodshed firewood logs.
##
## Usage:
##   godot --path godot --resolution 1280x720 --script res://tests/outside_evening_look.gd -- --out=<dir>
##
## Prints OUTSIDE_EVENING_OK or OUTSIDE_EVENING_FAIL <reasons>; exit code 0 or 1.

var _out: String = ""
var _game: Control = null
var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0
var _shots: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not _out.is_empty():
		DirAccess.make_dir_recursive_absolute(_out)
	var scene: PackedScene = load("res://scenes/game/clubhouse.tscn") as PackedScene
	_game = scene.instantiate() as Control
	root.add_child(_game)
	_game._autotest_dir = _out
	if _game._hint != null:
		_game._hint.visible = false
	_game._room.fire_flicker_enabled = false
	await _physics_frames(8)

	var room: ClubhouseRoom = _game._room
	var player: PlayerController = _game._player
	var night: NightTurn = _game.night()
	var yard: NightYard = _game.yard()
	_check(room != null and player != null and night != null and yard != null, "clubhouse scene initialized")
	_check(night.stage == NightTurn.Stage.IDLE, "starts in Stage.IDLE")
	_check(not yard.has_arena(), "arena is not loaded before door is opened")
	if not _failures.is_empty():
		_finish()
		return

	# Switch room lights on and light the stove so chimney smoke rises outside.
	_game.press_wall_switch(true)
	_game._state.stove.make_burning()
	await _physics_frames(4)

	# Stand inside facing the front door and aim at the door centre.
	var door_inside: Vector3 = room.door_inside(1.2)
	var door_center: Vector3 = ClubhouseRoom._vec(room.data["door"]["center"]) + Vector3.UP * 1.1
	player.place_at(door_inside, door_center - door_inside)
	player.look_at_point(door_center)
	await _physics_frames(4)

	var prompt_before: String = _game._prompt_text(_game._options(player))
	_check(prompt_before.contains("Otevřít dveře"), "door offers '[E] Otevřít dveře' in Stage.IDLE (got '%s')" % prompt_before)

	_check(_game._act(player, &"interact"), "interact opens door in Stage.IDLE")
	_check(await _wait_for(func() -> bool: return room.get_door_open() >= 0.99, 2.5), "door swung open (%.2f)" % room.get_door_open())
	await _physics_frames(4)
	_check(not room.is_doorway_solid(), "doorway collider disabled when open")
	_check(yard.has_arena() and not yard.is_dark(), "yard arena loaded in quiet evening mode")
	_check(yard.arena.get_porch_light() > 0.9 and yard.arena.get_street_power() > 0.9, "porch and street lamps lit in evening")
	await _shot("01_door_open_porch")

	# Walk straight out through the open doorway onto the porch and snow.
	player.place_at(room.door_inside(1.1), Vector3.BACK)
	player.look_at_point(Vector3(-2.0, 1.35, 11.0))
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.5)
	player.set_move(Vector2.ZERO)
	await _seconds(0.8)
	_check(_game.is_player_outside(), "player marked outside after walking out")
	_check(player.global_position.z > 4.4, "player walked out onto porch/yard (z=%.2f > 4.4)" % player.global_position.z)
	if room.environment != null:
		_check(absf(room.environment.fog_depth_begin - FinaleArena.FOG_BEGIN) < 0.5,
				"outdoor fog_depth_begin blended to %.2f (%.2f)" % [room.environment.fog_depth_begin, FinaleArena.FOG_BEGIN])
	_check((_rig_layers(player.rig) & NightYard.LAYER_YARD) != 0 and (_rig_layers(player.rig) & ClubhouseRoom.LAYER_DYNAMIC) == 0,
			"player rig switched to LAYER_YARD outside")
	await _shot("02_yard_from_porch")

	# Inspect woodshed logs from front, left 3/4, right 3/4, and close-up.
	await _stand_and_look(player, Vector3(5.35, 0.0, -5.6), Vector3(7.2, 0.92, -5.6))
	await _shot("03_woodshed_front")

	await _stand_and_look(player, Vector3(5.25, 0.0, -4.15), Vector3(7.2, 0.85, -5.6))
	await _shot("04_woodshed_angle_left")

	await _stand_and_look(player, Vector3(5.25, 0.0, -7.05), Vector3(7.2, 0.85, -5.6))
	await _shot("05_woodshed_angle_right")

	await _stand_and_look(player, Vector3(5.95, 0.0, -5.5), Vector3(7.1, 0.78, -5.6))
	await _shot("06_woodshed_closeup")

	# The outhouse in the yard's north-east corner: seen from the path to it, and solid when walked into.
	var yard_y: float = float(room.data.get("door", {}).get("ground_y", 0.0))
	await _stand_and_look(player, Vector3(3.9, yard_y + 0.02, -7.6), Vector3(6.6, 1.0, -8.8))
	await _shot("06b_outhouse")
	player.place_at(Vector3(4.8, yard_y + 0.02, -8.8), Vector3.RIGHT)
	await _physics_frames(6)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.5)
	player.set_move(Vector2.ZERO)
	await _physics_frames(6)
	_check(player.global_position.x > 5.4 and player.global_position.x < 6.05,
			"the outhouse's door stops the player walking into it (x=%.2f)" % player.global_position.x)
	await _stand_and_look(player, Vector3(1.2, yard_y + 0.02, 6.6), Vector3(5.4, -0.2, 3.0))
	await _shot("06c_path_round_house")

	# Look back at the lit clubhouse with porch lantern and chimney smoke, plus west woodpile.
	await _stand_and_look(player, Vector3(-6.2, 0.0, 10.0), Vector3(-1.0, 1.8, 2.5))
	await _shot("07_house_lit_evening")

	await _stand_and_look(player, Vector3(-5.8, 0.0, 0.4), Vector3(-3.9, 0.75, 0.2))
	await _shot("08_west_woodpile")

	# Walk up to the fence gate, open it, walk onto lane past aftermath wreck spot, then return and shut gate.
	var gate_mid: Vector3 = yard.gate_position()
	await _stand_and_look(player, Vector3(gate_mid.x, 0.0, gate_mid.z - 1.15), gate_mid + Vector3.UP * 0.65)
	var gate_prompt: String = _game._prompt_text(_game._options(player))
	_check(gate_prompt.contains("Otevřít branku"), "gate offers '[E] Otevřít branku' (got '%s')" % gate_prompt)
	_check(_game._act(player, &"interact"), "interact opens fence gate")
	_check(await _wait_for(func() -> bool: return yard.arena.get_gate_open() >= 0.99, 2.5), "fence gate swung open")
	await _physics_frames(4)

	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.5)
	player.set_move(Vector2.ZERO)
	await _physics_frames(4)
	_check(player.global_position.z > 13.0, "walked through open gate onto lane (z=%.2f > 13.0)" % player.global_position.z)

	# Friends' car wreck spot at (3.6, 0, 14.6) must be passable in quiet evening mode.
	player.place_at(Vector3(1.8, 0.0, 14.6), Vector3.RIGHT)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.2)
	player.set_move(Vector2.ZERO)
	await _physics_frames(4)
	_check(player.global_position.x > 3.6, "walked freely across quiet lane past wreck zone (x=%.2f > 3.6)" % player.global_position.x)
	await _stand_and_look(player, Vector3(3.6, 0.0, 15.2), Vector3(-2.0, 1.2, 6.0))
	await _shot("09_lane_no_wrecks")

	# Close gate by aiming at the swung-open gate leaf (hinge + inward leaf offset).
	var open_leaf_aim: Vector3 = yard.arena.point("gate_hinge") + Vector3(-0.08, 0.62, -0.78)
	await _stand_and_look(player, Vector3(gate_mid.x - 0.25, 0.0, gate_mid.z + 0.85), open_leaf_aim)
	var gate_close_prompt: String = _game._prompt_text(_game._options(player))
	_check(gate_close_prompt.contains("Zavřít branku"), "gate offers '[E] Zavřít branku' (got '%s')" % gate_close_prompt)
	_check(_game._act(player, &"interact"), "interact shuts fence gate")
	_check(await _wait_for(func() -> bool: return yard.arena.get_gate_open() <= 0.01, 2.5), "fence gate swung shut")

	# Up the porch steps from the yard: the ramp over them carries the player onto the deck (the controller has no
	# step-up), and down again.
	var ground_y: float = float(room.data.get("door", {}).get("ground_y", 0.0))
	var porch_depth: float = float(room.data.get("door", {}).get("porch_depth", 1.46))
	player.place_at(room.door_outside(porch_depth + 1.5) + Vector3(0.0, ground_y + 0.02, 0.0), Vector3.FORWARD)
	await _physics_frames(6)
	_check(player.global_position.y < ground_y + 0.10, "the player stands on the snow below the porch (y=%.2f)" % player.global_position.y)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.0)
	player.set_move(Vector2.ZERO)
	await _physics_frames(6)
	_check(player.global_position.y > -0.03 and player.global_position.z < room.door_outside(porch_depth - 0.1).z,
			"walked up the porch steps onto the deck (y=%.2f, z=%.2f)" % [player.global_position.y, player.global_position.z])
	player.place_at(room.door_outside(porch_depth - 0.4), Vector3.BACK)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.0)
	player.set_move(Vector2.ZERO)
	await _physics_frames(6)
	_check(player.global_position.y < ground_y + 0.10 and player.global_position.z > room.door_outside(porch_depth + 0.6).z,
			"walked down the porch steps to the snow (y=%.2f, z=%.2f)" % [player.global_position.y, player.global_position.z])

	# Walk back inside from the porch, then close the front door from inside and verify doorway solidity.
	player.place_at(room.door_outside(0.95), Vector3.FORWARD)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.2)
	player.set_move(Vector2.ZERO)
	await _seconds(0.8)
	var half_z: float = float(room.data.get("room", {}).get("half_z", 3.7))
	_check(not _game.is_player_outside() and player.global_position.z < half_z - 0.7, "walked back inside clubhouse (z=%.2f)" % player.global_position.z)
	_check((_rig_layers(player.rig) & ClubhouseRoom.LAYER_DYNAMIC) != 0 and (_rig_layers(player.rig) & NightYard.LAYER_YARD) == 0,
			"player rig restored to LAYER_DYNAMIC inside")
	if room.environment != null:
		_check(absf(room.environment.fog_depth_begin - NightYard.INSIDE_FOG_BEGIN) < 0.5,
				"indoor fog_depth_begin restored to %.2f" % room.environment.fog_depth_begin)

	# Aim at open door leaf from inside and close it.
	var leaf_aim: Vector3 = ClubhouseRoom._vec(room.data["door"]["center"]) + Vector3(-0.35, 1.1, -0.45)
	await _stand_and_look(player, room.door_inside(1.25), leaf_aim)
	var close_prompt: String = _game._prompt_text(_game._options(player))
	_check(close_prompt.contains("Zavřít dveře"), "open door offers '[E] Zavřít dveře' (got '%s')" % close_prompt)
	_check(_game._act(player, &"interact"), "interact shuts front door")
	_check(await _wait_for(func() -> bool: return room.get_door_open() <= 0.01, 2.5), "front door shut again")
	await _physics_frames(4)
	_check(room.is_doorway_solid(), "doorway collider solid again when shut")

	# Verify walking into shut door stops at wall.
	player.place_at(room.door_inside(0.8), Vector3.BACK)
	player.set_move(Vector2(0.0, 1.0))
	await _seconds(1.0)
	player.set_move(Vector2.ZERO)
	await _physics_frames(4)
	_check(player.global_position.z < half_z + 0.15, "shut door blocks player from exiting (z=%.2f < %.2f)" % [player.global_position.z, half_z + 0.15])

	# East window view toward woodshed.
	await _stand_and_look(player, Vector3(2.45, 0.0, -0.65), Vector3(7.2, 0.9, -5.6))
	await _shot("10_window_woodshed")

	# NightTurn transition still works cleanly after evening walk outside.
	_check(_game.start_turn(), "NightTurn.start_turn() starts cleanly from inside")
	_check(await _wait_for(func() -> bool: return night.stage == NightTurn.Stage.DARK, NightTurn.UNREAD_SEC + 10.0),
			"NightTurn reached Stage.DARK (stage=%d)" % night.stage)
	await _seconds(0.8)
	_check(yard.is_dark(), "yard transitioned to is_dark()")
	_check(yard.arena.get_porch_light() <= 0.01 and yard.arena.get_street_power() <= 0.01, "lights killed in Stage.DARK")
	_check(yard.figures.size() == NightYard.WALKERS.size() + 1, "figures built for NightTurn (%d)" % yard.figures.size())
	await _shot("11_after_turn_dark")

	_finish()


func _stand_and_look(player: PlayerController, pos: Vector3, target: Vector3) -> void:
	player.place_at(pos, target - pos)
	player.look_at_point(target)
	await _physics_frames(5)


func _rig_layers(node: Node) -> int:
	for child: Node in node.find_children("*", "MeshInstance3D", true, false):
		return (child as VisualInstance3D).layers
	return 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(what)


func _wait_for(predicate: Callable, timeout_sec: float) -> bool:
	var left: float = timeout_sec
	while left > 0.0:
		if bool(predicate.call()):
			return true
		await physics_frame
		left -= 1.0 / 60.0
	return bool(predicate.call())


func _physics_frames(count: int) -> void:
	for _i: int in range(count):
		await physics_frame


func _seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(shot_name: String) -> void:
	await _physics_frames(4)
	await RenderingServer.frame_post_draw
	_shots += 1
	if not _out.is_empty():
		root.get_texture().get_image().save_png(_out.path_join("%s.png" % shot_name))


func _finish() -> void:
	if _failures.is_empty():
		print("OUTSIDE_EVENING_OK %d checks %d shots" % [_checks, _shots])
		quit(0)
	else:
		print("OUTSIDE_EVENING_FAIL %s" % "; ".join(_failures))
		quit(1)
