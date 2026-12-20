extends SceneTree
## Headless check of Stage F2 wave pacing, single-authority `FinaleState` health (common 100, tough 150,
## 0.5x penetration), quickening bites while grabbed, and local best-score persistence.
##
##   godot --headless --path godot --script res://tests/fight_waves_test.gd
##   godot --headless --path godot --script res://tests/fight_waves_test.gd -- --sabotage
##
## Prints FIGHT_WAVES_OK <checks> or FIGHT_WAVES_FAIL ...; exit code 0 or 1.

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
	var cfg: FinaleConfig = FinaleConfig.load_default()
	var beats: Array[Dictionary] = cfg.wave_beats()
	if _sabotage:
		beats[0]["count"] = 4
		beats[1]["tough_share"] = 0.5
		beats[1]["rest_after"] = 0.5
	var pacing: PackedStringArray = cfg.wave_pacing_problems(beats)
	print("FIGHT_WAVES beats=%d pacing_problems=%d" % [beats.size(), pacing.size()])
	_check(pacing.is_empty(), "wave pacing problems: %s" % "; ".join(pacing))

	# Endless scaling stays capped under 30 and keeps relief rests.
	var late: Dictionary = cfg.wave_beat(20)
	_check(int(late["max_up"]) <= 30 and float(late["rest_after"]) >= cfg.reload_seconds + 1.0,
			"late wave 20 invalid: %s" % str(late))

	# Speeds: runner strictly faster than player run speed (3.6 m/s).
	var speed_to_check: float = 2.0 if _sabotage else cfg.runner_speed
	_check(speed_to_check > PlayerController.RUN_SPEED,
			"runner_speed %.2f is not faster than PlayerController.RUN_SPEED %.2f" % [speed_to_check, PlayerController.RUN_SPEED])
	_check(cfg.shamble_speed_min >= 1.0 and cfg.shamble_speed_max >= cfg.shamble_speed_min,
			"shamble speed range [%.2f, %.2f] invalid" % [cfg.shamble_speed_min, cfg.shamble_speed_max])

	# Single FinaleState health authority: common (100), tough (150), penetration (0.5x).
	var state: FinaleState = FinaleState.new(cfg)
	state.add_survivor(1, "Hráč", true)
	state.add_zombie(10, &"common")
	state.add_zombie(11, &"tough")
	_check(state.zombie_health(10) == cfg.zombie_health and state.zombie_health(11) == cfg.tough_health,
			"initial HP wrong: common=%d tough=%d" % [state.zombie_health(10), state.zombie_health(11)])
	var r1: Dictionary = state.hit_zombie(11, FinaleState.PART_BODY, 1.0)
	var r2: Dictionary = state.hit_zombie(11, FinaleState.PART_BODY, 1.0)
	var r3: Dictionary = state.hit_zombie(11, FinaleState.PART_BODY, 1.0)
	_check(not bool(r1["killed"]) and not bool(r2["killed"]) and bool(r3["killed"]),
			"tough body shots should kill on round 3 (%s/%s/%s)" % [r1["killed"], r2["killed"], r3["killed"]])
	state.add_zombie(12, &"common")
	var pen: Dictionary = state.hit_zombie(12, FinaleState.PART_BODY, cfg.penetration_damage_scale)
	_check(int(pen["damage"]) == 25 and state.zombie_health(12) == 75 and not bool(pen["killed"]),
			"penetrating body shot wrong: %s hp=%d" % [str(pen), state.zombie_health(12)])
	var pen_head: Dictionary = state.hit_zombie(12, FinaleState.PART_HEAD, cfg.penetration_damage_scale)
	_check(int(pen_head["damage"]) == 100 and bool(pen_head["killed"]),
			"penetrating head shot wrong: %s" % str(pen_head))

	# Bites quicken while held (gap between bite 1 and 2 > gap near the end of the grab).
	var bite_times: Array[float] = []
	var clock: Array[float] = [0.0]
	var bite_state: FinaleState = FinaleState.new(cfg)
	bite_state.add_survivor(1, "Hráč", true)
	bite_state.add_zombie(20, &"common")
	bite_state.survivor_bitten.connect(func(_s: int, _z: int, _n: int) -> void: bite_times.append(clock[0]))
	bite_state.grab(20, 1)
	for _i: int in range(360):
		clock[0] += 1.0 / 60.0
		bite_state.step(1.0 / 60.0)
	var early_gap: float = bite_times[1] - bite_times[0] if bite_times.size() >= 2 else 0.0
	var late_gap: float = bite_times[bite_times.size() - 1] - bite_times[bite_times.size() - 2] if bite_times.size() >= 3 else 0.0
	print("FIGHT_WAVES bites=%d early_gap=%.2f s late_gap=%.2f s" % [bite_times.size(), early_gap, late_gap])
	_check(bite_times.size() >= 3 and late_gap < early_gap,
			"bites did not quicken during grab (count=%d early=%.2f late=%.2f)" % [bite_times.size(), early_gap, late_gap])

	# Best-score save/load in user:// test path (removed after check).
	var temp_path: String = "user://range_best_test_tmp.json"
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
	var nf: NightFight = NightFight.new()
	nf.best_path = temp_path
	nf.kills = 14
	nf.wave_index = 2
	nf.best_streak = 5
	var saved_new: bool = nf.save_best()
	var nf2: NightFight = NightFight.new()
	nf2.best_path = temp_path
	nf2.load_best()
	_check(saved_new and nf2.best_kills == 14 and nf2.best_wave == 3 and nf2.best_streak_saved == 5,
			"best-score save/load mismatch: saved=%s kills=%d wave=%d streak=%d" % [
				saved_new, nf2.best_kills, nf2.best_wave, nf2.best_streak_saved])
	nf.free()
	nf2.free()
	if FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))

	if _failures.is_empty():
		print("FIGHT_WAVES_OK %d checks" % _checks)
		quit(0)
	else:
		print("FIGHT_WAVES_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
		quit(1)
