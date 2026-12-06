extends SceneTree
## Unit tests of the zombie finale's rules without a scene: the tuned resource (`FinaleConfig`,
## `resources/finale_config.tres`), the party's lives, grabs, bites, rescues and ammunition (`FinaleState`), and
## the director's escalation (`FinaleDirector`), up to the point that nobody gets out:
##
##   godot --headless --path godot --script res://tests/finale_logic_test.gd
##
## Prints FINALE_LOGIC_OK <checks> or FINALE_LOGIC_FAIL with the failed checks; exit code 0 or 1.

const TICK: float = 1.0 / 60.0
const PLAYER: int = 1
const FRIEND: int = 2
const OTHER: int = 3

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	_test_config()
	_test_ammo()
	_test_hits()
	_test_grab_and_rescue()
	_test_grab_without_help()
	_test_struggle()
	_test_rising()
	_test_party_dead()
	_test_director_start()
	_test_director_escalation()
	_test_director_cut_off()
	_test_director_points()
	_test_nobody_gets_out()
	if _failures.is_empty():
		print("FINALE_LOGIC_OK %d checks" % _checks)
	else:
		print("FINALE_LOGIC_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


## A state with the player and two friends, each with the given config.
static func _party(cfg: FinaleConfig) -> FinaleState:
	var state: FinaleState = FinaleState.new(cfg)
	state.add_survivor(PLAYER, "Hráč", true)
	state.add_survivor(FRIEND, "Kamarád", false)
	state.add_survivor(OTHER, "Kamarádka", false)
	return state


static func _run(state: FinaleState, seconds: float) -> void:
	for _i: int in range(roundi(seconds / TICK)):
		state.step(TICK)


# --------------------------------------------------------------------------------------------
# The tuned resource
# --------------------------------------------------------------------------------------------

func _test_config() -> void:
	_check(ResourceLoader.exists(FinaleConfig.DEFAULT_PATH), "config: %s is missing" % FinaleConfig.DEFAULT_PATH)
	var cfg: FinaleConfig = FinaleConfig.load_default()
	_check(cfg != null and cfg.resource_path == FinaleConfig.DEFAULT_PATH, "config: load_default does not return the tuned resource")
	if cfg == null:
		return
	_check(cfg.phase_starts.size() == cfg.phase_targets.size() and cfg.phase_starts.size() == cfg.phase_spawn_gaps.size(),
			"config: the phase arrays differ in length (%d, %d, %d)" % [cfg.phase_starts.size(), cfg.phase_targets.size(), cfg.phase_spawn_gaps.size()])
	for index: int in range(1, cfg.phase_starts.size()):
		_check(cfg.phase_starts[index] > cfg.phase_starts[index - 1], "config: phase %d does not start after phase %d" % [index, index - 1])
		_check(cfg.phase_targets[index] >= cfg.phase_targets[index - 1], "config: phase %d keeps fewer up than phase %d" % [index, index - 1])
	_check(cfg.phase_targets[cfg.phase_targets.size() - 1] <= cfg.max_zombies, "config: the last phase wants more than max_zombies")
	_check(cfg.damage_head >= cfg.zombie_health, "config: a head shot does not kill")
	_check(cfg.damage_body < cfg.zombie_health, "config: one body shot kills")
	_check(cfg.friend_reaction_min <= cfg.friend_reaction_max, "config: the friends' reaction range is upside down")
	_check(is_equal_approx(cfg.grab_time_for(0), cfg.grab_seconds), "config: a first grab does not last grab_seconds")
	_check(cfg.grab_time_for(2) < cfg.grab_time_for(1), "config: an earlier bite does not shorten the next grab")
	_check(is_equal_approx(cfg.grab_time_for(99), cfg.grab_seconds_min), "config: a grab is shorter than grab_seconds_min")
	_check(cfg.phase_at(0.0) == 0 and cfg.phase_at(cfg.phase_starts[1] + 0.1) == 1 and cfg.phase_at(1.0e6) == cfg.phase_starts.size() - 1,
			"config: phase_at picks the wrong phase")


# --------------------------------------------------------------------------------------------
# The party
# --------------------------------------------------------------------------------------------

func _test_ammo() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	state.give_gun(PLAYER, cfg.magazine_size, cfg.spare_rounds)
	var fired: int = 0
	for _i: int in range(cfg.magazine_size + 3):
		if state.shoot(PLAYER):
			fired += 1
	_check(fired == cfg.magazine_size, "ammo: %d shots from a magazine of %d" % [fired, cfg.magazine_size])
	_check(not state.shoot(PLAYER), "ammo: an empty magazine still fires")
	_check(state.reload(PLAYER), "ammo: no reload from a full pocket")
	_check(state.rounds_in_magazine(PLAYER) == mini(cfg.magazine_size, cfg.spare_rounds) and state.rounds_spare(PLAYER) == maxi(cfg.spare_rounds - cfg.magazine_size, 0),
			"ammo: the reload gave %d + %d" % [state.rounds_in_magazine(PLAYER), state.rounds_spare(PLAYER)])
	_check(not state.reload(PLAYER) or state.rounds_spare(PLAYER) > 0, "ammo: a reload from an empty pocket")
	while state.shoot(PLAYER):
		fired += 1
	_check(fired == cfg.magazine_size + cfg.spare_rounds, "ammo: %d rounds in all, %d expected" % [fired, cfg.magazine_size + cfg.spare_rounds])
	_check(not state.reload(PLAYER), "ammo: a reload after the last round")
	_check(not state.shoot(FRIEND), "ammo: a friend without a gun fired")
	# Nobody shoots while held.
	state.give_gun(FRIEND, 3, 0)
	state.add_zombie(10)
	state.grab(10, FRIEND)
	_check(not state.shoot(FRIEND), "ammo: a grabbed friend fired")


func _test_hits() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	state.add_zombie(10)
	var head: Dictionary = state.hit_zombie(10, FinaleState.PART_HEAD)
	_check(bool(head["killed"]) and not state.zombie_alive(10), "hits: a head shot did not kill")
	_check(int(state.hit_zombie(10, FinaleState.PART_HEAD)["damage"]) == 0, "hits: a dead zombie took damage")
	state.add_zombie(11)
	var body_hits: int = 0
	while state.zombie_alive(11) and body_hits < 20:
		state.hit_zombie(11, FinaleState.PART_BODY)
		body_hits += 1
	_check(body_hits == ceili(float(cfg.zombie_health) / float(cfg.damage_body)), "hits: %d body shots to kill" % body_hits)
	_check(body_hits >= 2, "hits: one body shot killed")
	state.add_zombie(12)
	state.hit_zombie(12, FinaleState.PART_LIMB)
	_check(state.zombie_alive(12), "hits: a limb shot killed")
	_check(state.kills == 2, "hits: %d kills counted, 2 expected" % state.kills)
	# A kill frees the one it held.
	state.grab(12, PLAYER)
	state.hit_zombie(12, FinaleState.PART_HEAD)
	_check(state.life_of(PLAYER) == FinaleState.Life.ALIVE, "hits: killing the holder did not free the player")


func _test_grab_and_rescue() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	state.add_zombie(10)
	state.add_zombie(11)
	var bites: Array[int] = []
	state.survivor_bitten.connect(func(_who: int, _zombie: int, count: int) -> void: bites.append(count))
	_check(state.grab(10, FRIEND), "grab: a free zombie could not grab a free friend")
	_check(not state.grab(11, FRIEND), "grab: two zombies held one friend")
	_check(not state.grab(10, OTHER), "grab: one zombie held two")
	_check(state.held_by(FRIEND) == 10 and state.holding(10) == FRIEND, "grab: who holds whom is wrong")
	_run(state, cfg.bite_interval * 0.6 + 0.05)
	_check(bites.size() == 1, "grab: %d bites in the first moment, 1 expected" % bites.size())
	var progress: float = state.grab_progress(FRIEND)
	_check(progress > 0.0 and progress < 1.0, "grab: progress %.2f while held" % progress)
	# A friend kills the holder: free, bitten, safe for a moment.
	state.hit_zombie(10, FinaleState.PART_HEAD)
	_check(state.life_of(FRIEND) == FinaleState.Life.ALIVE, "rescue: the friend is not free")
	_check(state.bites_of(FRIEND) == 1, "rescue: the bites went away")
	_check(not state.grab(11, FRIEND), "rescue: grabbed again at once")
	_run(state, cfg.grab_immunity + 0.05)
	_check(state.grab(11, FRIEND), "rescue: never grabbed again after the immunity")
	# A shove (release) frees too; the zombie lives on.
	state.release(11)
	_check(state.life_of(FRIEND) == FinaleState.Life.ALIVE and state.zombie_alive(11), "rescue: a shove did not free the friend")


func _test_grab_without_help() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	state.add_zombie(10)
	var deaths: Array[int] = []
	state.survivor_died.connect(func(who: int, _zombie: int) -> void: deaths.append(who))
	state.grab(10, PLAYER)
	_run(state, cfg.grab_seconds - 0.2)
	_check(state.life_of(PLAYER) == FinaleState.Life.GRABBED, "no help: the player died before grab_seconds")
	_run(state, 0.4)
	_check(state.life_of(PLAYER) == FinaleState.Life.DEAD and deaths.size() == 1 and deaths[0] == PLAYER, "no help: the player still lives after grab_seconds")
	_check(state.holding(10) == 0, "no help: the zombie still holds the dead")
	_check(not state.grab(10, PLAYER), "no help: a dead player was grabbed")
	# Every bite before shortens the next grab.
	state.add_zombie(11)
	state.grab(11, FRIEND)
	_run(state, cfg.bite_interval * 2.0)
	state.release(11)
	var before: int = state.bites_of(FRIEND)
	_run(state, cfg.grab_immunity + 0.05)
	state.grab(11, FRIEND)
	var lived: float = 0.0
	while state.is_alive(FRIEND) and lived < 30.0:
		state.step(TICK)
		lived += TICK
	_check(before >= 2 and absf(lived - cfg.grab_time_for(before)) < 0.05, "no help: a grab after %d bites lasted %.2f s, %.2f expected" % [before, lived, cfg.grab_time_for(before)])


func _test_struggle() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	state.add_zombie(10)
	state.grab(10, PLAYER)
	_run(state, 1.0)
	for _i: int in range(200):
		state.struggle(PLAYER)
	var lived: float = 1.0
	while state.is_alive(PLAYER) and lived < 30.0:
		state.step(TICK)
		lived += TICK
	_check(lived > cfg.grab_seconds + 0.1, "struggle: fighting back bought no time (%.2f s)" % lived)
	_check(lived <= cfg.grab_seconds + cfg.struggle_max + 0.05, "struggle: fighting back bought more than struggle_max (%.2f s)" % lived)


func _test_rising() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var state: FinaleState = _party(cfg)
	var rose: Array[int] = []
	state.survivor_rose.connect(func(who: int) -> void: rose.append(who))
	state.kill_survivor(FRIEND)
	state.kill_survivor(PLAYER)
	_run(state, cfg.rise_seconds - 0.2)
	_check(rose.is_empty(), "rising: a dead friend rose too soon")
	_run(state, 0.4)
	_check(rose.size() == 1 and rose[0] == FRIEND, "rising: %s rose, only the friend expected" % str(rose))
	_run(state, cfg.rise_seconds * 2.0)
	_check(rose.size() == 1, "rising: somebody rose twice or the player rose (%s)" % str(rose))
	var still: FinaleConfig = FinaleConfig.new()
	still.dead_friends_rise = false
	var quiet: FinaleState = _party(still)
	var quiet_rose: Array[int] = []
	quiet.survivor_rose.connect(func(who: int) -> void: quiet_rose.append(who))
	quiet.kill_survivor(FRIEND)
	_run(quiet, still.rise_seconds + 1.0)
	_check(quiet_rose.is_empty(), "rising: a friend rose with dead_friends_rise off")


func _test_party_dead() -> void:
	var state: FinaleState = _party(FinaleConfig.new())
	var ends: Array[int] = [0]
	state.party_dead.connect(func() -> void: ends[0] += 1)
	state.kill_survivor(FRIEND)
	state.kill_survivor(PLAYER)
	_check(ends[0] == 0, "end: the evening ended with one alive")
	state.kill_survivor(OTHER)
	state.kill_survivor(OTHER)
	_check(ends[0] == 1, "end: party_dead sent %d times" % ends[0])
	_check(state.living_count() == 0, "end: %d still alive" % state.living_count())


# --------------------------------------------------------------------------------------------
# The director
# --------------------------------------------------------------------------------------------

func _test_director_start() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var director: FinaleDirector = FinaleDirector.new(cfg)
	_check(director.step(1.0, 0, 0).is_empty(), "director: spawned before the door opened")
	director.start()
	var during_quiet: int = 0
	var t: float = 0.0
	while t < cfg.quiet_seconds - 0.1:
		during_quiet += director.step(TICK, 0, 0).size()
		t += TICK
	_check(during_quiet == 0, "director: %d spawned in the quiet start" % during_quiet)
	var first: int = 0
	while t < cfg.quiet_seconds + 1.0:
		first += director.step(TICK, first, 0).size()
		t += TICK
	_check(first >= 1, "director: nobody came after the quiet start")


func _test_director_escalation() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var director: FinaleDirector = FinaleDirector.new(cfg)
	director.start()
	var last_target: int = 0
	for index: int in range(cfg.phase_starts.size()):
		director.time = maxf(cfg.phase_starts[index], cfg.quiet_seconds) + 0.5
		var target: int = director.target_count(0)
		_check(target >= last_target, "director: phase %d wants %d, fewer than before (%d)" % [index, target, last_target])
		last_target = target
	director.time = cfg.phase_starts[cfg.phase_starts.size() - 1] + 0.5
	var at_start: float = float(director.target_count(0))
	_check(director.target_count(10) > director.target_count(0) or director.target_count(0) == cfg.max_zombies, "director: kills bring no more")
	director.time += 60.0
	_check(float(director.target_count(0)) > at_start or director.target_count(0) == cfg.max_zombies, "director: the last phase does not grow")
	director.time = 1.0e5
	_check(director.target_count(0) == cfg.max_zombies, "director: never reaches max_zombies (%d)" % director.target_count(0))
	# The cap holds even with a full queue.
	director.cut_off()
	director.time += 10.0
	var out: Array[Dictionary] = director.step(TICK, cfg.max_zombies, 0)
	_check(out.is_empty(), "director: %d spawned over max_zombies" % out.size())
	# Runners only from RUNNER_PHASE on.
	var early: FinaleDirector = FinaleDirector.new(cfg, 7)
	early.start()
	var runners: int = 0
	var t: float = 0.0
	while t < cfg.phase_starts[FinaleDirector.RUNNER_PHASE] - 1.0:
		for item: Dictionary in early.step(TICK, 0, 0):
			if bool(item["runner"]):
				runners += 1
		t += TICK
	_check(runners == 0, "director: %d runners before phase %d" % [runners, FinaleDirector.RUNNER_PHASE])


func _test_director_cut_off() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var director: FinaleDirector = FinaleDirector.new(cfg)
	_check(not director.cut_off(), "cut-off: sent before the door opened")
	director.start()
	_check(director.cut_off(), "cut-off: not sent")
	_check(not director.cut_off(), "cut-off: sent twice")
	var crowd: Array[Dictionary] = []
	var t: float = 0.0
	while t < FinaleDirector.CUT_OFF_GAP * float(FinaleDirector.CUT_OFF_CROWD) + 0.2 and t < cfg.quiet_seconds - 0.1:
		crowd.append_array(director.step(TICK, crowd.size(), 0))
		t += TICK
	_check(crowd.size() == FinaleDirector.CUT_OFF_CROWD, "cut-off: a crowd of %d, %d expected" % [crowd.size(), FinaleDirector.CUT_OFF_CROWD])
	var from_road: bool = true
	for item: Dictionary in crowd:
		from_road = from_road and String(item["group"]) == "road"
	_check(from_road, "cut-off: not all came down the road")
	_check(not crowd.is_empty() and bool(crowd[0]["runner"]), "cut-off: the first of the crowd does not run")


func _test_director_points() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var director: FinaleDirector = FinaleDirector.new(cfg)
	_check(director.choose_point([], [Vector3.ZERO]) == -1, "points: a point from an empty group")
	var points: Array[Vector3] = [Vector3(2.0, 0.0, 0.0), Vector3(cfg.spawn_min_distance + 4.0, 0.0, 0.0), Vector3(-3.0, 0.0, 1.0)]
	var far_picked: int = 0
	for _i: int in range(50):
		if director.choose_point(points, [Vector3.ZERO]) == 1:
			far_picked += 1
	_check(far_picked == 50, "points: a point nearer than spawn_min_distance was used (%d of 50 far)" % far_picked)


## The rules leave no way out: the director keeps the crowd coming for ever. A party that puts one down every
## 1.5 s (far better than it can aim) runs out of rounds and still faces a full crowd; with endless rounds it faces
## one too, because the last phase brings them faster than that.
func _test_nobody_gets_out() -> void:
	var cfg: FinaleConfig = FinaleConfig.new()
	var rounds: int = cfg.magazine_size + cfg.spare_rounds + cfg.friend_rounds
	for endless: bool in [false, true]:
		var director: FinaleDirector = FinaleDirector.new(cfg, 99)
		director.start()
		var alive: int = 0
		var kills: int = 0
		var next_kill: float = 0.0
		var t: float = 0.0
		while t < 600.0:
			alive += director.step(0.1, alive, kills).size()
			if t >= next_kill and alive > 0 and (endless or kills < rounds):
				alive -= 1
				kills += 1
				next_kill = t + 1.5
			t += 0.1
		var party: String = "with endless rounds" if endless else "with %d rounds" % rounds
		_check(endless or kills == rounds, "no way out: %d put down %s" % [kills, party])
		_check(alive >= cfg.max_zombies - 2, "no way out: only %d up after ten minutes %s" % [alive, party])
