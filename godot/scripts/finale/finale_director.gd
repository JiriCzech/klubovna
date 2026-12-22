class_name FinaleDirector
extends RefCounted
## When and where the dead come, without any node. A slow start (a few, so the player can try the pistol and hope),
## then more and from more sides, then a crowd that only grows. Every zombie put down brings more (the shots are
## heard). The scene asks `step()` every frame and spawns what it returns; `cut_off()` sends a crowd from the road
## home when the party tries it.

## Spawn groups of `arena.json` (where each group's points are, see `arena.py` `build_spawns`).
const GROUPS_BY_PHASE: Array[Array] = [
	["lane_west", "lane_east", "road"],
	["lane_west", "lane_east", "road", "field"],
	["lane_west", "lane_east", "road", "field", "forest_west", "woodshed"],
	["lane_west", "lane_east", "road", "field", "forest_west", "woodshed", "forest_north"],
	["lane_west", "lane_east", "road", "field", "forest_west", "woodshed", "forest_north"],
]
## The first phase in which some of them run.
const RUNNER_PHASE: int = 3
const CUT_OFF_CROWD: int = 5
const CUT_OFF_GAP: float = 0.35

var config: FinaleConfig = null
## Seconds since the party left the house (the director's clock).
var time: float = 0.0
var running: bool = false
## More players, more of the dead: 1.0 is the game for one. The phase's count grows and the gaps shrink by it.
var crowd_factor: float = 1.0
var spawned: int = 0
var _gap_left: float = 0.0
var _queue: Array[Dictionary] = []
var _cut_off_sent: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(cfg: FinaleConfig = null, rng_seed: int = 1409) -> void:
	config = cfg if cfg != null else FinaleConfig.new()
	_rng.seed = rng_seed


## The door is open: the clock starts.
func start() -> void:
	running = true
	time = 0.0
	_gap_left = 0.0


func phase() -> int:
	return config.phase_at(time)


## How many should be up now, given how many the party has put down.
func target_count(kills: int) -> int:
	if time < config.quiet_seconds:
		return 0
	var index: int = phase()
	var target: float = float(config.phase_targets[mini(index, config.phase_targets.size() - 1)]) * crowd_factor + float(kills) * config.target_per_kill
	var last: int = config.phase_starts.size() - 1
	if index == last:
		target += (time - config.phase_starts[last]) / 60.0 * config.doom_growth_per_minute
	return mini(int(target), config.max_zombies)


## Advances the clock; returns the zombies to bring now: [{group, runner}].
func step(delta: float, alive: int, kills: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not running:
		return out
	time += delta
	_gap_left -= delta
	while not _queue.is_empty() and float(_queue[0]["at"]) <= time:
		var item: Dictionary = _queue.pop_front()
		if alive + out.size() < config.max_zombies:
			out.append({"group": item["group"], "runner": bool(item["runner"])})
	if time < config.quiet_seconds:
		return out
	if _gap_left <= 0.0 and alive + out.size() < target_count(kills):
		var index: int = phase()
		var groups: Array = GROUPS_BY_PHASE[mini(index, GROUPS_BY_PHASE.size() - 1)]
		out.append({"group": String(groups[_rng.randi_range(0, groups.size() - 1)]), "runner": index >= RUNNER_PHASE and _rng.randf() < config.runner_share})
		_gap_left = config.phase_spawn_gaps[mini(index, config.phase_spawn_gaps.size() - 1)] / maxf(crowd_factor, 0.1)
	spawned += out.size()
	return out


## The party went for the road home: a crowd comes down it (once).
func cut_off() -> bool:
	if _cut_off_sent or not running:
		return false
	_cut_off_sent = true
	for index: int in range(roundi(float(CUT_OFF_CROWD) * crowd_factor)):
		_queue.append({"at": time + CUT_OFF_GAP * float(index), "group": "road", "runner": index == 0})
	return true


## A spawn point of `group` from `points`: the farthest from the living (at least `spawn_min_distance` when one is),
## with a little chance in it so the same point is not always used. -1 when the group has no points.
func choose_point(points: Array[Vector3], living: Array[Vector3]) -> int:
	if points.is_empty():
		return -1
	var best: int = -1
	var best_score: float = -INF
	for index: int in range(points.size()):
		var nearest: float = INF
		for person: Vector3 in living:
			nearest = minf(nearest, Vector2(points[index].x - person.x, points[index].z - person.z).length())
		var score: float = (nearest if nearest < INF else 50.0) + _rng.randf_range(0.0, 6.0)
		if nearest < config.spawn_min_distance:
			score -= 100.0
		if score > best_score:
			best_score = score
			best = index
	return best
