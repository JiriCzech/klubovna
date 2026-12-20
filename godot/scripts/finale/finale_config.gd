class_name FinaleConfig
extends Resource
## Every value of the zombie finale that is tuned by playing, in one resource (`resources/finale_config.tres`).
## The finale reads it once at the start; a test may pass its own copy.

const DEFAULT_PATH: String = "res://resources/finale_config.tres"

@export_group("Pistol")
## Rounds in the magazine when the player takes the pistol.
@export_range(1, 17) var magazine_size: int = 12
## Loose rounds in the pocket: one reload's worth, then nothing.
@export_range(0, 30) var spare_rounds: int = 6
## Shortest time between two shots (s).
@export_range(0.05, 1.0) var fire_interval: float = 0.14
@export_range(0.5, 4.0) var reload_seconds: float = 1.7
## How far the view kicks up on a shot (degrees) and how much of it comes back.
@export_range(0.0, 10.0) var recoil_pitch_deg: float = 2.6
@export_range(0.0, 4.0) var recoil_yaw_deg: float = 0.7
@export_range(0.0, 1.0) var recoil_recovery: float = 0.65
## Spread of a shot around the aim (degrees, at rest; it grows while walking and right after a shot).
@export_range(0.0, 5.0) var spread_deg: float = 0.35
@export_range(0.0, 5.0) var spread_moving_deg: float = 1.2
@export_range(10.0, 200.0) var range_m: float = 80.0

@export_group("Damage")
## Hit points of a common zombie and of a tough zombie, and what one bullet takes from it by where it lands.
@export_range(10, 400) var zombie_health: int = 100
@export_range(10, 600) var tough_health: int = 150
@export_range(10, 400) var damage_head: int = 200
@export_range(5, 200) var damage_body: int = 50
@export_range(0, 200) var damage_limb: int = 25
## Share of damage kept by a round after killing or passing through a limb.
@export_range(0.0, 1.0) var penetration_damage_scale: float = 0.5
## A hatchet blow and a shove.
@export_range(5, 200) var damage_hatchet: int = 45
## Target time-to-kill bands (seconds) verified by `tests/fight_table_test.gd`.
@export_range(0.0, 2.0) var ttk_common_body_min_s: float = 0.10
@export_range(0.0, 2.0) var ttk_common_body_max_s: float = 0.30
@export_range(0.0, 2.0) var ttk_tough_body_min_s: float = 0.20
@export_range(0.0, 2.0) var ttk_tough_body_max_s: float = 0.55
@export_range(0.0, 3.0) var ttk_limb_max_s: float = 0.85

@export_group("Reactions")
## Stagger durations (s) and push distances (m) by hit zone.
@export_range(0.0, 2.0) var stagger_body: float = 0.38
@export_range(0.0, 2.0) var stagger_limb: float = 0.32
@export_range(0.0, 2.0) var stagger_leg: float = 0.42
@export_range(0.0, 2.0) var step_back_chest_m: float = 0.35
@export_range(0.0, 2.0) var step_back_shoulder_m: float = 0.22
@export_range(0.0, 120.0) var turn_shoulder_deg: float = 52.0
@export_range(0.0, 2.0) var stumble_leg_m: float = 0.25
## Throw distance (m) and fall time (s) for killing hits.
@export_range(0.0, 3.0) var kill_throw_body_m: float = 0.90
@export_range(0.0, 2.0) var kill_throw_head_m: float = 0.18
@export_range(0.1, 2.0) var fall_body_seconds: float = 0.45
@export_range(0.1, 2.0) var fall_head_seconds: float = 0.28

@export_group("Zombies")
@export_range(0.2, 3.0) var shamble_speed_min: float = 1.0
@export_range(0.2, 3.0) var shamble_speed_max: float = 1.6
## Speed range of the tough zombie kind (m/s).
@export_range(0.2, 3.0) var tough_speed_min: float = 0.85
@export_range(0.2, 3.0) var tough_speed_max: float = 1.15
## Share of the zombies of the last phases that run.
@export_range(0.0, 1.0) var runner_share: float = 0.25
## Runners move faster than the player's run (`PlayerController.RUN_SPEED = 3.6`).
@export_range(1.0, 6.0) var runner_speed: float = 4.2
## How far a zombie notices a living person (m); a shot is heard this far.
@export_range(2.0, 60.0) var notice_distance: float = 14.0
@export_range(5.0, 120.0) var shot_heard_distance: float = 45.0
## Telegraph before a lunge starts (s), then the lunge itself.
@export_range(0.0, 1.5) var lunge_warning_seconds: float = 0.35
@export_range(0.5, 5.0) var lunge_distance: float = 2.4
@export_range(1.0, 8.0) var lunge_speed: float = 5.4
@export_range(0.1, 1.5) var lunge_seconds: float = 0.45
## A lunge ends in a grab when the victim is this near.
@export_range(0.3, 2.0) var grab_reach: float = 0.95
## Behind-player audio warning when a zombie closes in out of view.
@export_range(1.0, 10.0) var behind_alert_distance: float = 4.0
@export_range(0.3, 6.0) var behind_alert_cooldown: float = 1.6
@export_range(-24.0, 12.0) var behind_snarl_db: float = 2.5
@export_range(-24.0, 12.0) var behind_step_db: float = -1.0
## Kill-streak timeout (s) and directional audio lead before a wave spawns (s).
@export_range(1.0, 12.0) var streak_window_seconds: float = 4.5
@export_range(0.0, 4.0) var wave_cue_lead_seconds: float = 1.2
@export_range(1, 60) var max_zombies: int = 18
## Corpses left lying before the oldest one out of sight is taken away.
@export_range(0, 40) var max_corpses: int = 20
## World decals/marks kept on surfaces and ground.
@export_range(0, 128) var max_bullet_holes: int = 48
@export_range(0, 256) var max_blood_stains: int = 96

@export_group("Grab and bite")
## How long a grabbed person lives without help (s); every bite they took before shortens it.
@export_range(1.0, 15.0) var grab_seconds: float = 5.0
@export_range(0.0, 5.0) var grab_shorter_per_bite: float = 1.0
@export_range(0.5, 10.0) var grab_seconds_min: float = 2.0
## Time between two bites while held (s).
@export_range(0.3, 4.0) var bite_interval: float = 1.25
## Struggling (mouse buttons, E): each press buys this much, with diminishing returns, at most this much in all.
@export_range(0.0, 1.0) var struggle_gain: float = 0.12
@export_range(0.0, 5.0) var struggle_max: float = 1.2
## After being freed a person is not grabbed again for a moment (s).
@export_range(0.0, 3.0) var grab_immunity: float = 1.0

@export_group("Friends")
## Rounds in the friend's pistol (one friend has one).
@export_range(0, 30) var friend_rounds: int = 6
## Time to react to a new threat (s, from-to).
@export_range(0.0, 3.0) var friend_reaction_min: float = 0.45
@export_range(0.0, 3.0) var friend_reaction_max: float = 1.0
## Chance that a friend's shot hits, near (5 m) and far (20 m), and that a hit is a head hit.
@export_range(0.0, 1.0) var friend_hit_near: float = 0.7
@export_range(0.0, 1.0) var friend_hit_far: float = 0.25
@export_range(0.0, 1.0) var friend_head_share: float = 0.22
@export_range(0.3, 4.0) var friend_fire_interval: float = 0.9
## Friends help a grabbed person within this distance (m).
@export_range(2.0, 40.0) var rescue_distance: float = 14.0
## A dead friend rises as one of them after this long (s); off = they stay down.
@export var dead_friends_rise: bool = true
@export_range(1.0, 60.0) var rise_seconds: float = 9.0

@export_group("Director")
## Quiet after the door opens (s) before the first one turns round.
@export_range(0.0, 60.0) var quiet_seconds: float = 6.0
## Phases: from this time (s, from leaving the house) keep this many zombies up, spawning one every so often.
@export var phase_starts: PackedFloat32Array = PackedFloat32Array([0.0, 35.0, 75.0, 115.0, 150.0])
@export var phase_targets: PackedInt32Array = PackedInt32Array([2, 4, 7, 12, 18])
@export var phase_spawn_gaps: PackedFloat32Array = PackedFloat32Array([6.0, 4.0, 2.6, 1.6, 0.8])
## Every zombie put down brings this many more (the noise draws them), and the target grows by this much a minute
## in the last phase: nobody gets out.
@export_range(0.0, 2.0) var target_per_kill: float = 0.35
@export_range(0.0, 30.0) var doom_growth_per_minute: float = 8.0
## Spawn points closer to a living person than this are not used (m).
@export_range(4.0, 40.0) var spawn_min_distance: float = 16.0

@export_group("Feel")
## Camera shake of a shot, a bite and a grab (metres of camera offset).
@export_range(0.0, 0.1) var shake_shot: float = 0.012
@export_range(0.0, 0.2) var shake_bite: float = 0.05
@export_range(0.0, 0.5) var grab_pull_seconds: float = 0.18
## Seconds of black before the end card.
@export_range(0.0, 10.0) var death_fade_seconds: float = 3.5
## Tiered trauma shake values (0..1), decay (1/s), max offset (m) and max roll (degrees).
@export_range(0.0, 1.0) var trauma_shot: float = 0.18
@export_range(0.0, 1.0) var trauma_hit: float = 0.34
@export_range(0.0, 1.0) var trauma_kill: float = 0.58
@export_range(0.0, 1.0) var trauma_head_kill: float = 0.82
@export_range(0.1, 10.0) var trauma_decay: float = 2.4
@export var shake_max_offset: Vector2 = Vector2(0.026, 0.020)
@export_range(0.0, 8.0) var shake_max_roll_deg: float = 1.5
## Hit-stop freeze on head kills (real seconds) and slowed simulation time scale.
@export_range(0.0, 0.2) var hit_stop_head_seconds: float = 0.05
@export_range(0.0, 1.0) var hit_stop_time_scale: float = 0.05
## Grab and rescue camera trauma + slow-mo pulses routed through `App.hit_stop()`.
@export_range(0.0, 1.0) var trauma_grab: float = 0.55
@export_range(0.0, 1.0) var trauma_bite: float = 0.85
@export_range(0.0, 0.4) var hit_stop_grab_seconds: float = 0.08
@export_range(0.0, 1.0) var hit_stop_grab_scale: float = 0.35
@export_range(0.0, 0.4) var hit_stop_rescue_seconds: float = 0.06
@export_range(0.0, 1.0) var hit_stop_rescue_scale: float = 0.20
## Low shot layer and kill confirmation loudness (dB).
@export_range(-24.0, 12.0) var shot_body_db: float = -2.0
@export_range(-24.0, 12.0) var kill_thump_db: float = -1.5
@export_range(-24.0, 12.0) var head_crack_db: float = 0.5
## Second-order view recoil spring.
@export_range(20.0, 500.0) var recoil_spring_stiffness: float = 185.0
@export_range(1.0, 60.0) var recoil_spring_damping: float = 19.0


## The tuned resource when it exists, else the defaults above.
static func load_default() -> FinaleConfig:
	if ResourceLoader.exists(DEFAULT_PATH):
		var res: Resource = load(DEFAULT_PATH)
		if res is FinaleConfig:
			return res as FinaleConfig
	return FinaleConfig.new()


## The phase at `seconds` after leaving the house (index into the phase arrays).
func phase_at(seconds: float) -> int:
	var phase: int = 0
	for index: int in range(phase_starts.size()):
		if seconds >= phase_starts[index]:
			phase = index
	return phase


## How long a grab lasts for someone who was bitten `bites` times before.
func grab_time_for(bites: int) -> float:
	return maxf(grab_seconds_min, grab_seconds - grab_shorter_per_bite * float(bites))


## Maximum hit points for a zombie kind (`&"common"` or `&"tough"`).
func health_for_kind(kind: StringName) -> int:
	return tough_health if kind == &"tough" else zombie_health


## Target HP table for every zombie kind.
func targets_table() -> Dictionary[StringName, int]:
	return {&"common": zombie_health, &"tough": tough_health}


## Weapon data table used by combat and `fight_table_test.gd`.
func weapons_table() -> Dictionary[StringName, Dictionary]:
	return {
		&"pistol": {
			"fire_interval": fire_interval,
			"damage": {
				&"head": damage_head,
				&"chest": damage_body,
				&"shoulder": damage_body,
				&"leg": damage_limb,
			},
		},
	}


## Single unified hit-reaction table by body zone (`&"head"`, `&"chest"`, `&"shoulder"`, `&"leg"`).
func reaction_table() -> Dictionary[StringName, Dictionary]:
	return {
		&"head": {"distance_m": kill_throw_head_m, "duration_s": fall_head_seconds, "impulse": 2.2, "yaw_deg": 0.0, "fold": 0.0, "dip_m": 0.0},
		&"chest": {"distance_m": step_back_chest_m, "duration_s": stagger_body, "impulse": 1.15, "yaw_deg": 0.0, "fold": 1.0, "dip_m": 0.0},
		&"shoulder": {"distance_m": step_back_shoulder_m, "duration_s": stagger_body, "impulse": 0.9, "yaw_deg": turn_shoulder_deg, "fold": 0.35, "dip_m": 0.0},
		&"leg": {"distance_m": stumble_leg_m, "duration_s": stagger_leg, "impulse": 0.55, "yaw_deg": 12.0, "fold": 0.25, "dip_m": 0.11},
	}


## Rounds and time-to-kill (first shot at t = 0) for one weapon, target kind, and hit zone.
func ttk_for(weapon_id: StringName, target_id: StringName, zone: StringName) -> Dictionary:
	var weapons: Dictionary[StringName, Dictionary] = weapons_table()
	var targets: Dictionary[StringName, int] = targets_table()
	if not weapons.has(weapon_id) or not targets.has(target_id):
		return {"hp": 0, "damage": 0, "rounds": 0, "seconds": 0.0}
	var weapon: Dictionary = weapons[weapon_id]
	var dmg_map: Dictionary = weapon["damage"]
	var dmg: int = int(dmg_map.get(zone, 0))
	var hp: int = targets[target_id]
	var interval: float = float(weapon["fire_interval"])
	var shots: int = ceili(float(hp) / float(maxi(dmg, 1))) if dmg > 0 else 999
	return {"hp": hp, "damage": dmg, "rounds": shots, "seconds": float(maxi(shots - 1, 0)) * interval}


## Problems found when checking every weapon/target/zone entry against the configured TTK band.
func band_problems() -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for weapon_id: StringName in weapons_table():
		for target_id: StringName in targets_table():
			var head: Dictionary = ttk_for(weapon_id, target_id, &"head")
			if int(head["rounds"]) != 1:
				problems.append("%s/%s/head: %d rounds (expected 1)" % [weapon_id, target_id, int(head["rounds"])])
			for body_zone: StringName in [&"chest", &"shoulder"]:
				var body: Dictionary = ttk_for(weapon_id, target_id, body_zone)
				var sec: float = float(body["seconds"])
				var lo: float = ttk_tough_body_min_s if target_id == &"tough" else ttk_common_body_min_s
				var hi: float = ttk_tough_body_max_s if target_id == &"tough" else ttk_common_body_max_s
				if sec < lo - 0.001 or sec > hi + 0.001:
					problems.append("%s/%s/%s: %.2f s (%d rounds) outside [%.2f, %.2f]" % [weapon_id, target_id, body_zone, sec, int(body["rounds"]), lo, hi])
			var leg: Dictionary = ttk_for(weapon_id, target_id, &"leg")
			if float(leg["seconds"]) > ttk_limb_max_s + 0.001:
				problems.append("%s/%s/leg: %.2f s (%d rounds) above %.2f" % [weapon_id, target_id, float(leg["seconds"]), int(leg["rounds"]), ttk_limb_max_s])
	return problems


## Authored sawtooth wave beats for the arcade range (first wave is one slow shambler; tough enters from beat 3).
func wave_beats() -> Array[Dictionary]:
	return [
		{"count": 1, "max_up": 1, "spawn_gap": 0.0, "runner_share": 0.0, "tough_share": 0.0, "rest_after": 3.0, "intensity": 1},
		{"count": 5, "max_up": 4, "spawn_gap": 1.4, "runner_share": 0.0, "tough_share": 0.0, "rest_after": 3.5, "intensity": 3},
		{"count": 8, "max_up": 6, "spawn_gap": 1.0, "runner_share": 0.25, "tough_share": 0.0, "rest_after": 4.5, "intensity": 5},
		{"count": 6, "max_up": 5, "spawn_gap": 1.2, "runner_share": 0.15, "tough_share": 0.20, "rest_after": 4.0, "intensity": 4},
		{"count": 12, "max_up": 10, "spawn_gap": 0.85, "runner_share": 0.35, "tough_share": 0.20, "rest_after": 5.0, "intensity": 7},
		{"count": 9, "max_up": 8, "spawn_gap": 0.9, "runner_share": 0.45, "tough_share": 0.15, "rest_after": 4.5, "intensity": 6},
		{"count": 16, "max_up": 14, "spawn_gap": 0.7, "runner_share": 0.40, "tough_share": 0.25, "rest_after": 5.0, "intensity": 9},
	]


## Wave beat definition for any 0-based wave index (endless sawtooth scaling past the authored beats).
func wave_beat(index: int) -> Dictionary:
	var beats: Array[Dictionary] = wave_beats()
	if index < beats.size():
		return beats[maxi(index, 0)].duplicate()
	var extra: int = index - beats.size()
	var valley: bool = extra % 2 == 1
	var count: int = mini(18 + extra * 2 - (4 if valley else 0), 34)
	return {
		"count": count,
		"max_up": mini(15 + extra - (3 if valley else 0), 26),
		"spawn_gap": maxf(0.45, 0.68 - float(extra) * 0.03 + (0.14 if valley else 0.0)),
		"runner_share": minf(0.50, 0.38 + float(extra) * 0.02 + (0.06 if valley else 0.0)),
		"tough_share": minf(0.30, 0.22 + float(extra) * 0.015),
		"rest_after": 4.5 if valley else 5.0,
		"intensity": (9 + extra) if not valley else (8 + extra),
	}


## Checks authored wave pacing: solo opener, delayed toughs, reload rests before peaks, and sawtooth relief.
func wave_pacing_problems(beats_override: Array[Dictionary] = []) -> PackedStringArray:
	var beats: Array[Dictionary] = beats_override if not beats_override.is_empty() else wave_beats()
	var problems: PackedStringArray = PackedStringArray()
	if beats.size() < 3:
		problems.append("need at least 3 wave beats (got %d)" % beats.size())
		return problems
	var first: Dictionary = beats[0]
	if int(first["count"]) != 1 or float(first["runner_share"]) > 0.001 or float(first["tough_share"]) > 0.001:
		problems.append("beat 0 must be 1 slow shambler (count=%d, runners=%.2f, tough=%.2f)" % [
				int(first["count"]), float(first["runner_share"]), float(first["tough_share"])])
	var sawtooth_dips: int = 0
	for i: int in range(beats.size()):
		var b: Dictionary = beats[i]
		if i < 2 and float(b["tough_share"]) > 0.001:
			problems.append("beat %d introduces tough too early (%.2f)" % [i, float(b["tough_share"])])
		if int(b["count"]) < 1 or int(b["max_up"]) > 30:
			problems.append("beat %d count/cap out of bounds (count=%d, max_up=%d)" % [i, int(b["count"]), int(b["max_up"])])
		if i > 0:
			var prev: Dictionary = beats[i - 1]
			if int(b["intensity"]) < int(prev["intensity"]):
				sawtooth_dips += 1
			elif int(b["intensity"]) > int(prev["intensity"]) and float(prev["rest_after"]) < reload_seconds + 1.0 - 0.001:
				problems.append("beat %d rest %.2f s before peak %d is below reload+1s (%.2f s)" % [
						i - 1, float(prev["rest_after"]), i, reload_seconds + 1.0])
	if sawtooth_dips < 1:
		problems.append("wave beats have no sawtooth relief dip")
	if int(beats[beats.size() - 1]["intensity"]) <= int(first["intensity"]):
		problems.append("overall wave intensity does not escalate (%d -> %d)" % [
				int(first["intensity"]), int(beats[beats.size() - 1]["intensity"])])
	return problems
