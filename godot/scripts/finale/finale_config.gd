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
## Hit points of a zombie and what one bullet takes from it by where it lands.
@export_range(10, 400) var zombie_health: int = 100
@export_range(10, 400) var damage_head: int = 200
@export_range(5, 200) var damage_body: int = 34
@export_range(0, 200) var damage_limb: int = 16
## A hatchet blow and a shove.
@export_range(5, 200) var damage_hatchet: int = 45
## Stagger of a body hit (s); a head hit kills, a limb hit staggers a little.
@export_range(0.0, 2.0) var stagger_body: float = 0.55
@export_range(0.0, 2.0) var stagger_limb: float = 0.3

@export_group("Zombies")
@export_range(0.2, 3.0) var shamble_speed_min: float = 0.55
@export_range(0.2, 3.0) var shamble_speed_max: float = 1.05
## Share of the zombies of the last phases that run.
@export_range(0.0, 1.0) var runner_share: float = 0.25
@export_range(1.0, 5.0) var runner_speed: float = 2.6
## How far a zombie notices a living person (m); a shot is heard this far.
@export_range(2.0, 60.0) var notice_distance: float = 14.0
@export_range(5.0, 120.0) var shot_heard_distance: float = 45.0
## The lunge: from this distance, this fast, this long.
@export_range(0.5, 4.0) var lunge_distance: float = 1.7
@export_range(1.0, 8.0) var lunge_speed: float = 3.2
@export_range(0.1, 1.5) var lunge_seconds: float = 0.45
## A lunge ends in a grab when the victim is this near.
@export_range(0.3, 2.0) var grab_reach: float = 0.95
@export_range(1, 60) var max_zombies: int = 18
## Corpses left lying before the oldest one out of sight is taken away.
@export_range(0, 40) var max_corpses: int = 10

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
