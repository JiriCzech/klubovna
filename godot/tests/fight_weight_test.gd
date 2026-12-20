extends SceneTree
## Headless check of F1 combat weight (plan_finale_arkada, F1): part reaction distances, killing body throw,
## 3 fall directions, head-kill burst + drop within 0.5 s + voice cut-off + recycle restore, overlapping real-time
## hit-stops, real-time trauma decay at time_scale = 0, settings toggles, and the gun recoil spring.
##
##   godot --headless --path godot --script res://tests/fight_weight_test.gd
##   godot --headless --path godot --script res://tests/fight_weight_test.gd -- --sabotage
##
## Prints FIGHT_WEIGHT_OK <checks> or FIGHT_WEIGHT_FAIL ...; exit code 0 or 1.

var _started: bool = false
var _sabotage: bool = false
var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	_sabotage = OS.get_cmdline_user_args().has("--sabotage")


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	GameSettings.save_enabled = false
	GameSettings.set_value(GameSettings.KEY_SHAKE, 1.0)
	GameSettings.set_value(GameSettings.KEY_HIT_STOP, 1.0)

	var cfg: FinaleConfig = FinaleConfig.load_default()
	if _sabotage:
		cfg = cfg.duplicate() as FinaleConfig
		cfg.step_back_chest_m = 0.02
		cfg.kill_throw_body_m = 0.05
		cfg.fall_head_seconds = 0.9

	var stage: Node3D = Node3D.new()
	stage.name = "WeightStage"
	root.add_child(stage)

	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = ClubhouseRoom.PHYSICS_WORLD
	floor_body.collision_mask = 0
	var floor_shape: CollisionShape3D = CollisionShape3D.new()
	var plane: BoxShape3D = BoxShape3D.new()
	plane.size = Vector3(80.0, 0.5, 80.0)
	floor_shape.shape = plane
	floor_shape.position = Vector3(0.0, -0.25, 0.0)
	floor_body.add_child(floor_shape)
	stage.add_child(floor_body)

	var catalog: CharacterCatalog = CharacterCatalog.load_default()

	# 1. Chest step-back, shoulder half-turn, leg stumble on flat floor (no FinaleAudio passed in headless mode so
	# AudioServer dummy mixing does not hold OGG playbacks across quit()).
	var z_chest: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(0.0, 0.0, 0.0), Vector3.BACK)
	await _ticks(4)
	var start_chest: Vector3 = z_chest.global_position
	z_chest.take_hit(FinaleState.PART_BODY, z_chest.chest_point(), Vector3.BACK, Vector3.FORWARD, false, "Chest")
	await _ticks(36)
	var chest_move: float = Vector2(z_chest.global_position.x - start_chest.x, z_chest.global_position.z - start_chest.z).length()
	print("FIGHT_WEIGHT chest_step=%.3f m (target %.3f m)" % [chest_move, cfg.step_back_chest_m])
	_check(absf(chest_move - cfg.step_back_chest_m) <= 0.12, "chest step-back %.3f m outside target %.3f +/- 0.12 m" % [chest_move, cfg.step_back_chest_m])

	var z_shoulder: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(4.0, 0.0, 0.0), Vector3.BACK)
	await _ticks(4)
	var yaw_before: float = z_shoulder.rotation.y
	var start_sh: Vector3 = z_shoulder.global_position
	z_shoulder.take_hit(FinaleState.PART_BODY, z_shoulder.chest_point() + Vector3.RIGHT * 0.16, Vector3.BACK, Vector3.FORWARD, false, "LeftShoulder")
	await _ticks(30)
	var yaw_delta_deg: float = absf(rad_to_deg(wrapf(z_shoulder.rotation.y - yaw_before, -PI, PI)))
	var sh_move: float = Vector2(z_shoulder.global_position.x - start_sh.x, z_shoulder.global_position.z - start_sh.z).length()
	print("FIGHT_WEIGHT shoulder_turn=%.1f deg, step=%.3f m" % [yaw_delta_deg, sh_move])
	_check(yaw_delta_deg >= 25.0, "shoulder hit turned only %.1f deg (expected >= 25)" % yaw_delta_deg)
	_check(sh_move >= 0.10, "shoulder hit stepped only %.3f m" % sh_move)

	var z_leg: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(8.0, 0.0, 0.0), Vector3.BACK)
	await _ticks(4)
	var start_leg: Vector3 = z_leg.global_position
	z_leg.take_hit(FinaleState.PART_LIMB, z_leg.global_position + Vector3(0.08, 0.55, 0.1), Vector3.BACK, Vector3.FORWARD, false, "LeftUpperLeg")
	await _ticks(32)
	var leg_move: float = Vector2(z_leg.global_position.x - start_leg.x, z_leg.global_position.z - start_leg.z).length()
	print("FIGHT_WEIGHT leg_stumble=%.3f m" % leg_move)
	_check(leg_move >= 0.12, "leg hit stumbled only %.3f m" % leg_move)

	# 2. Killing body throw distance (0.8..1.05 m) and 3 distinct fall directions.
	var z_front: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(-4.0, 0.0, 0.0), Vector3.BACK)
	var z_back: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(-8.0, 0.0, 0.0), Vector3.BACK)
	var z_side: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(-12.0, 0.0, 0.0), Vector3.BACK)
	await _ticks(4)
	var start_throw: Vector3 = z_front.global_position
	z_front.take_hit(FinaleState.PART_BODY, z_front.chest_point(), Vector3.BACK, Vector3.FORWARD, true, "Chest")
	z_back.take_hit(FinaleState.PART_BODY, z_back.chest_point(), Vector3.FORWARD, Vector3.BACK, true, "Chest")
	z_side.take_hit(FinaleState.PART_BODY, z_side.chest_point(), Vector3.LEFT, Vector3.RIGHT, true, "Chest")
	await _ticks(40)
	var throw_dist: float = Vector2(z_front.global_position.x - start_throw.x, z_front.global_position.z - start_throw.z).length()
	var styles: Dictionary[int, bool] = {}
	styles[z_front.fall_style()] = true
	styles[z_back.fall_style()] = true
	styles[z_side.fall_style()] = true
	print("FIGHT_WEIGHT body_throw=%.3f m, styles=%s" % [throw_dist, styles.keys()])
	_check(throw_dist >= 0.72 and throw_dist <= 1.15, "body kill throw %.3f m outside [0.72, 1.15] m" % throw_dist)
	_check(styles.size() == 3, "expected 3 distinct body fall styles, got %d (%s)" % [styles.size(), styles.keys()])

	# 3. Head kill: head gone, voice cut-off, DOWN within 0.50 s, recycle restores head.
	var z_head: ZombieActor = _spawn_zombie(stage, catalog, cfg, Vector3(0.0, 0.0, 6.0), Vector3.BACK)
	await _ticks(4)
	var mock_voice: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	mock_voice.stream = load("res://assets/sounds/finale/body_fall.wav") as AudioStream
	mock_voice.volume_db = -80.0
	stage.add_child(mock_voice)
	mock_voice.play()
	z_head._voice_player = mock_voice
	z_head._voice_stream = mock_voice.stream
	z_head.take_hit(FinaleState.PART_HEAD, z_head.head_point(), Vector3.BACK, Vector3.FORWARD, true, "Head")
	_check(z_head.rig.is_head_gone(), "head kill did not hide the head")
	_check(not mock_voice.playing and z_head._voice_player == null, "head kill did not cut off the active voice")
	mock_voice.stop()
	mock_voice.stream = null
	mock_voice.free()
	var fell_ticks: int = 0
	for _i: int in range(30):
		await physics_frame
		fell_ticks += 1
		if z_head.is_down() and z_head.fall_progress() >= 1.0:
			break
	var head_fall_s: float = float(fell_ticks) / float(Engine.physics_ticks_per_second)
	print("FIGHT_WEIGHT head_fall=%.3f s (limit 0.500 s), progress=%.2f" % [head_fall_s, z_head.fall_progress()])
	_check(z_head.is_down() and z_head.fall_progress() >= 1.0 and head_fall_s <= 0.50,
			"head kill did not finish falling within 0.50 s (%.3f s, progress %.2f)" % [head_fall_s, z_head.fall_progress()])
	z_head.recycle()
	_check(not z_head.rig.is_head_gone(), "recycle() did not restore the head")

	# 4. Overlapping hit-stops (two kills 30 ms apart), real-time trauma decay at time_scale = 0, and settings toggles.
	var cam: Camera3D = Camera3D.new()
	stage.add_child(cam)
	var fb: FightFeedback = FightFeedback.new()
	stage.add_child(fb)
	fb.setup(null, null, cfg, stage)
	_check(fb.has_kill_streams(), "FightFeedback did not load kill thump/crack/wet streams")
	fb.fire(FightFeedback.Tier.HEAD_KILL, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, true)
	var slowed_1: float = Engine.time_scale
	await _sleep_real_ms(30)
	fb.fire(FightFeedback.Tier.HEAD_KILL, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, true)
	var slowed_2: float = Engine.time_scale
	await _sleep_real_ms(int(cfg.hit_stop_head_seconds * 1000.0) + 60)
	await process_frame
	var restored: float = Engine.time_scale
	print("FIGHT_WEIGHT hit_stop slowed=%.2f -> %.2f -> restored=%.2f" % [slowed_1, slowed_2, restored])
	_check(slowed_1 <= cfg.hit_stop_time_scale + 0.01 and slowed_2 <= cfg.hit_stop_time_scale + 0.01,
			"hit-stop did not slow Engine.time_scale (%.2f, %.2f)" % [slowed_1, slowed_2])
	_check(is_equal_approx(restored, 1.0), "Engine.time_scale did not return to 1.0 after overlapping hit-stops (%.3f)" % restored)

	# Trauma decays to 0 in real time even when Engine.time_scale == 0.0.
	Engine.time_scale = 0.0
	fb.add_trauma(1.0)
	var real_deadline: int = Time.get_ticks_usec() + int((1.0 / cfg.trauma_decay + 0.25) * 1000000.0)
	while Time.get_ticks_usec() < real_deadline and fb.trauma > 0.0:
		fb.step_real_time(cam)
		OS.delay_msec(10)
	fb.step_real_time(cam)
	Engine.time_scale = 1.0
	print("FIGHT_WEIGHT trauma_at_zero_scale=%.4f h_off=%.4f v_off=%.4f roll=%.4f" % [fb.trauma, cam.h_offset, cam.v_offset, cam.rotation.z])
	_check(fb.trauma == 0.0, "trauma did not decay to 0 at time_scale=0 (%.4f)" % fb.trauma)
	_check(cam.h_offset == 0.0 and cam.v_offset == 0.0 and is_zero_approx(cam.rotation.z), "camera shake did not return to rest")

	# Settings toggles turn shake and hit-stop cleanly off.
	GameSettings.set_value(GameSettings.KEY_SHAKE, 0.0)
	GameSettings.set_value(GameSettings.KEY_HIT_STOP, 0.0)
	fb.fire(FightFeedback.Tier.HEAD_KILL, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, true)
	fb.step_real_time(cam)
	_check(is_equal_approx(Engine.time_scale, 1.0), "hit-stop still slowed time when KEY_HIT_STOP=0")
	_check(cam.h_offset == 0.0 and cam.v_offset == 0.0, "camera shook when KEY_SHAKE=0")
	GameSettings.set_value(GameSettings.KEY_SHAKE, 1.0)
	GameSettings.set_value(GameSettings.KEY_HIT_STOP, 1.0)
	fb.trauma = 0.0

	# 5. Pistol recoil spring rises smoothly from 0 and returns to rest.
	var pistol: FinalePistol = FinalePistol.new()
	pistol.audio = null
	stage.add_child(pistol)
	await process_frame
	pistol.fire(false)
	var kick_initial: float = pistol.kick
	var kick_peak: float = 0.0
	for _i: int in range(18):
		pistol._process(1.0 / 60.0)
		kick_peak = maxf(kick_peak, pistol.kick)
	for _i: int in range(60):
		pistol._process(1.0 / 60.0)
	var kick_end: float = pistol.kick
	print("FIGHT_WEIGHT gun_spring init=%.3f peak=%.3f end=%.3f" % [kick_initial, kick_peak, kick_end])
	_check(kick_initial == 0.0 and kick_peak > 0.30 and kick_end < 0.05,
			"pistol spring curve invalid (init %.3f, peak %.3f, end %.3f)" % [kick_initial, kick_peak, kick_end])

	var app_node: Node = root.get_node_or_null("App")
	if app_node != null and app_node.has_method("clear_hit_stop"):
		app_node.call("clear_hit_stop")
	stage.free()
	CharacterWounds.clear_all_stains()
	FinalePistol.clear_caches()
	await process_frame
	await process_frame
	if _failures.is_empty():
		print("FIGHT_WEIGHT_OK %d checks" % _checks)
		quit(0)
	else:
		print("FIGHT_WEIGHT_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
		quit(1)


func _spawn_zombie(stage: Node3D, catalog: CharacterCatalog, cfg: FinaleConfig,
		at: Vector3, facing: Vector3) -> ZombieActor:
	var z: ZombieActor = ZombieActor.new()
	z.appearance = CharacterGenerator.random_appearance(4069 + int(absf(at.x) * 37.0), catalog, [25, 40])
	z.config = cfg
	z.audio = null
	z.look_seed = 700 + int(absf(at.x) * 19.0)
	stage.add_child(z)
	z.place(at, facing)
	return z


func _ticks(count: int) -> void:
	for _i: int in range(count):
		await physics_frame


func _sleep_real_ms(ms: int) -> void:
	var until: int = Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame
