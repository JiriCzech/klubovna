extends SceneTree
## Headless check of the combat data table in `resources/finale_config.tres` (plan_finale_arkada, F1).
## Prints rounds and seconds to kill for every weapon, target kind, and hit zone, and fails outside the band.
##
##   godot --headless --path godot --script res://tests/fight_table_test.gd
##   godot --headless --path godot --script res://tests/fight_table_test.gd -- --sabotage
##
## Prints FIGHT_TABLE_OK <checks> or FIGHT_TABLE_FAIL ...; exit code 0 or 1.

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	var sabotage: bool = OS.get_cmdline_user_args().has("--sabotage")
	var cfg: FinaleConfig = FinaleConfig.load_default()
	_check(cfg != null and cfg.resource_path == FinaleConfig.DEFAULT_PATH, "config: missing %s" % FinaleConfig.DEFAULT_PATH)
	if cfg == null:
		_finish()
		return
	if sabotage:
		cfg = cfg.duplicate() as FinaleConfig
		cfg.damage_body = 15
	print("FIGHT_TABLE weapon | target | hp | zone | dmg | rounds | ttk_s | pen_dmg")
	var weapons: Dictionary[StringName, Dictionary] = cfg.weapons_table()
	var targets: Dictionary[StringName, int] = cfg.targets_table()
	for weapon_id: StringName in weapons:
		for target_id: StringName in targets:
			for zone: StringName in [&"head", &"chest", &"shoulder", &"leg"]:
				var row: Dictionary = cfg.ttk_for(weapon_id, target_id, zone)
				var pen_dmg: int = maxi(roundi(float(row["damage"]) * cfg.penetration_damage_scale), 1)
				print("FIGHT_TABLE %s | %s | %d | %s | %d | %d | %.2f | %d" % [
					String(weapon_id), String(target_id), int(row["hp"]), String(zone),
					int(row["damage"]), int(row["rounds"]), float(row["seconds"]), pen_dmg])
	for problem: String in cfg.band_problems():
		_check(false, "band: " + problem)
	_check(cfg.tough_health == 150, "tough_health is %d, expected 150" % cfg.tough_health)
	_check(cfg.damage_body == 50, "damage_body is %d, expected 50" % cfg.damage_body)
	_check(cfg.damage_limb == 25, "damage_limb is %d, expected 25" % cfg.damage_limb)
	_check(cfg.damage_head >= cfg.tough_health, "damage_head (%d) does not kill tough (%d)" % [cfg.damage_head, cfg.tough_health])
	_check(cfg.max_corpses >= 20, "max_corpses is %d, expected >= 20" % cfg.max_corpses)
	_check(is_equal_approx(cfg.penetration_damage_scale, 0.5), "penetration_damage_scale is %.2f, expected 0.50" % cfg.penetration_damage_scale)
	_check(cfg.kill_throw_body_m >= 0.8 and cfg.kill_throw_body_m <= 1.0, "kill_throw_body_m %.2f outside [0.8, 1.0]" % cfg.kill_throw_body_m)
	_check(cfg.hit_stop_head_seconds >= 0.04 and cfg.hit_stop_head_seconds <= 0.06, "hit_stop_head_seconds %.3f outside [0.04, 0.06]" % cfg.hit_stop_head_seconds)
	_finish()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("FIGHT_TABLE_OK %d checks" % _checks)
		quit(0)
	else:
		print("FIGHT_TABLE_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
		quit(1)
