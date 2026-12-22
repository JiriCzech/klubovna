class_name FinaleState
extends RefCounted
## The rules of the finale, without any node: who lives, who is held and bitten, how much a zombie can take, who has
## rounds left. The scene and the AI send commands (`hit_zombie`, `grab`, `release`, `struggle`, `shoot`) and step the
## clock; everything that follows comes back as signals. Nothing here can make the party win.
##
## Ids: survivors and zombies have their own ids (> 0), given by the caller.
##
## In a network game every real player is a survivor under their participant id. On a joined player's computer the
## state is a `mirror`: who is held, bitten, freed or dead comes only through `show_*()`; the clock just runs a grab's
## time down for the picture.

signal survivor_grabbed(survivor_id: int, zombie_id: int)
signal survivor_bitten(survivor_id: int, zombie_id: int, bites: int)
signal survivor_freed(survivor_id: int, zombie_id: int)
signal survivor_died(survivor_id: int, zombie_id: int)
signal survivor_rose(survivor_id: int)
signal zombie_hit(zombie_id: int, part: StringName, damage: int, killed: bool)
signal zombie_died(zombie_id: int)
signal party_dead

enum Life { ALIVE, GRABBED, DEAD }

const PART_HEAD: StringName = &"head"
const PART_BODY: StringName = &"body"
const PART_LIMB: StringName = &"limb"
const PART_HATCHET: StringName = &"hatchet"

var config: FinaleConfig = null
## survivor id -> {name, player, life, bites, held_by, grab_left, grab_total, bite_left, struggle, immune, dead_for, rose}
var survivors: Dictionary[int, Dictionary] = {}
## zombie id -> {health, max_health, kind, alive, holding}
var zombies: Dictionary[int, Dictionary] = {}
## Rounds by survivor: {magazine, spare}; a survivor without a gun has none.
var ammo: Dictionary[int, Vector2i] = {}
var kills: int = 0
var time: float = 0.0
## True on a joined player's computer: nothing here is decided, only shown.
var mirror: bool = false
var _party_dead_sent: bool = false


func _init(cfg: FinaleConfig = null) -> void:
	config = cfg if cfg != null else FinaleConfig.new()


func add_survivor(id: int, display_name: String, is_player: bool) -> void:
	survivors[id] = {"name": display_name, "player": is_player, "life": Life.ALIVE, "bites": 0, "held_by": 0,
			"grab_left": 0.0, "grab_total": 0.0, "bite_left": 0.0, "struggle": 0.0, "immune": 0.0, "dead_for": 0.0, "rose": false}


func add_zombie(id: int, kind: StringName = &"common") -> void:
	var max_hp: int = config.health_for_kind(kind)
	zombies[id] = {"health": max_hp, "max_health": max_hp, "kind": kind, "alive": true, "holding": 0}


func zombie_health(zombie_id: int) -> int:
	return int(zombies[zombie_id]["health"]) if zombies.has(zombie_id) else 0


func zombie_kind(zombie_id: int) -> StringName:
	return zombies[zombie_id].get("kind", &"common") if zombies.has(zombie_id) else &"common"


## A gun with this many rounds in the magazine and in the pocket.
func give_gun(survivor_id: int, magazine: int, spare: int) -> void:
	ammo[survivor_id] = Vector2i(magazine, spare)


func life_of(survivor_id: int) -> Life:
	return survivors[survivor_id]["life"] if survivors.has(survivor_id) else Life.DEAD


func is_alive(survivor_id: int) -> bool:
	return life_of(survivor_id) != Life.DEAD


func is_free(survivor_id: int) -> bool:
	return life_of(survivor_id) == Life.ALIVE


func zombie_alive(zombie_id: int) -> bool:
	return zombies.has(zombie_id) and bool(zombies[zombie_id]["alive"])


## The zombie that holds this survivor (0: nobody).
func held_by(survivor_id: int) -> int:
	return int(survivors[survivor_id]["held_by"]) if survivors.has(survivor_id) else 0


## The survivor this zombie holds (0: nobody).
func holding(zombie_id: int) -> int:
	return int(zombies[zombie_id]["holding"]) if zombies.has(zombie_id) else 0


func living_count() -> int:
	var count: int = 0
	for id: int in survivors:
		if is_alive(id):
			count += 1
	return count


func living_zombies() -> int:
	var count: int = 0
	for id: int in zombies:
		if zombie_alive(id):
			count += 1
	return count


## 0..1: how far a grabbed survivor is from death (0 = just grabbed, 1 = dead), 0 when not held.
func grab_progress(survivor_id: int) -> float:
	if life_of(survivor_id) != Life.GRABBED:
		return 0.0
	var info: Dictionary = survivors[survivor_id]
	return clampf(1.0 - float(info["grab_left"]) / maxf(float(info["grab_total"]), 0.001), 0.0, 1.0)


func bites_of(survivor_id: int) -> int:
	return int(survivors[survivor_id]["bites"]) if survivors.has(survivor_id) else 0


func rounds_in_magazine(survivor_id: int) -> int:
	return ammo[survivor_id].x if ammo.has(survivor_id) else 0


func rounds_spare(survivor_id: int) -> int:
	return ammo[survivor_id].y if ammo.has(survivor_id) else 0


## Fires one round: false when the magazine is empty (a dry click) or the shooter cannot shoot.
func shoot(survivor_id: int) -> bool:
	if not ammo.has(survivor_id) or not is_free(survivor_id):
		return false
	var rounds: Vector2i = ammo[survivor_id]
	if rounds.x <= 0:
		return false
	ammo[survivor_id] = Vector2i(rounds.x - 1, rounds.y)
	return true


## Fills the magazine from the pocket; false when it is full or the pocket is empty.
func reload(survivor_id: int) -> bool:
	if not ammo.has(survivor_id):
		return false
	var rounds: Vector2i = ammo[survivor_id]
	var room: int = config.magazine_size - rounds.x
	var take: int = mini(room, rounds.y)
	if take <= 0:
		return false
	ammo[survivor_id] = Vector2i(rounds.x + take, rounds.y - take)
	return true


## A hit on a zombie: a bullet on `PART_HEAD`, `PART_BODY` or `PART_LIMB`, or a hatchet blow. Returns
## {damage, killed}; a dead or unknown zombie takes nothing.
func hit_zombie(zombie_id: int, part: StringName, damage_scale: float = 1.0) -> Dictionary:
	if not zombie_alive(zombie_id):
		return {"damage": 0, "killed": false}
	var base_damage: int = config.damage_body
	match part:
		PART_HEAD:
			base_damage = config.damage_head
		PART_LIMB:
			base_damage = config.damage_limb
		PART_HATCHET:
			base_damage = config.damage_hatchet
	var damage: int = maxi(roundi(float(base_damage) * damage_scale), 1)
	var info: Dictionary = zombies[zombie_id]
	info["health"] = int(info["health"]) - damage
	var killed: bool = int(info["health"]) <= 0
	if killed:
		_kill_zombie(zombie_id)
	zombie_hit.emit(zombie_id, part, damage, killed)
	if killed:
		zombie_died.emit(zombie_id)
	return {"damage": damage, "killed": killed}


## A zombie that dies some other way (taken away by the director).
func remove_zombie(zombie_id: int) -> void:
	if zombie_alive(zombie_id):
		_kill_zombie(zombie_id)
	zombies.erase(zombie_id)


func _kill_zombie(zombie_id: int) -> void:
	var info: Dictionary = zombies[zombie_id]
	info["alive"] = false
	kills += 1
	var victim: int = int(info["holding"])
	if victim != 0 and not mirror:
		_free(victim, zombie_id)


## A zombie takes hold of a survivor: only a free survivor (not just freed) and a free living zombie.
func grab(zombie_id: int, survivor_id: int) -> bool:
	if mirror or not zombie_alive(zombie_id) or holding(zombie_id) != 0 or not is_free(survivor_id):
		return false
	var info: Dictionary = survivors[survivor_id]
	if float(info["immune"]) > 0.0:
		return false
	var total: float = config.grab_time_for(int(info["bites"]))
	info["life"] = Life.GRABBED
	info["held_by"] = zombie_id
	info["grab_total"] = total
	info["grab_left"] = total
	info["bite_left"] = config.bite_interval * 0.6
	info["struggle"] = 0.0
	zombies[zombie_id]["holding"] = survivor_id
	survivor_grabbed.emit(survivor_id, zombie_id)
	return true


## The zombie lets go (shoved off, staggered by a hit): the survivor is free again, the bites stay.
func release(zombie_id: int) -> void:
	var victim: int = holding(zombie_id)
	if victim != 0 and not mirror:
		_free(victim, zombie_id)


func _free(survivor_id: int, zombie_id: int) -> void:
	var info: Dictionary = survivors[survivor_id]
	if info["life"] != Life.GRABBED:
		return
	info["life"] = Life.ALIVE
	info["held_by"] = 0
	info["immune"] = config.grab_immunity
	if zombies.has(zombie_id):
		zombies[zombie_id]["holding"] = 0
	survivor_freed.emit(survivor_id, zombie_id)


## The held survivor fights back: a little more time, less with each press, never more than `struggle_max`.
func struggle(survivor_id: int) -> void:
	if life_of(survivor_id) != Life.GRABBED:
		return
	var info: Dictionary = survivors[survivor_id]
	var used: float = float(info["struggle"])
	var gain: float = config.struggle_gain * (1.0 - used / maxf(config.struggle_max, 0.001))
	if gain <= 0.0:
		return
	info["struggle"] = used + gain
	info["grab_left"] = minf(float(info["grab_left"]) + gain, float(info["grab_total"]))


## Kills a survivor at once (a fall in the arena is not possible; this is for tests and the director's end).
func kill_survivor(survivor_id: int) -> void:
	if mirror or not is_alive(survivor_id):
		return
	_die(survivor_id, held_by(survivor_id))


func step(delta: float) -> void:
	time += delta
	for id: int in survivors:
		var info: Dictionary = survivors[id]
		match info["life"]:
			Life.ALIVE:
				info["immune"] = maxf(float(info["immune"]) - delta, 0.0)
			Life.GRABBED:
				info["grab_left"] = float(info["grab_left"]) - delta
				if mirror:
					info["grab_left"] = maxf(float(info["grab_left"]), 0.0)
					continue
				info["bite_left"] = float(info["bite_left"]) - delta
				if float(info["bite_left"]) <= 0.0:
					info["bite_left"] = lerpf(config.bite_interval, config.bite_interval * 0.55, grab_progress(id))
					info["bites"] = int(info["bites"]) + 1
					survivor_bitten.emit(id, int(info["held_by"]), int(info["bites"]))
				if float(info["grab_left"]) <= 0.0:
					_die(id, int(info["held_by"]))
			Life.DEAD:
				info["dead_for"] = float(info["dead_for"]) + delta
				if config.dead_friends_rise and not bool(info["player"]) and not bool(info["rose"]) \
						and float(info["dead_for"]) >= config.rise_seconds:
					info["rose"] = true
					survivor_rose.emit(id)


func _die(survivor_id: int, zombie_id: int) -> void:
	var info: Dictionary = survivors[survivor_id]
	info["life"] = Life.DEAD
	info["held_by"] = 0
	info["dead_for"] = 0.0
	if zombies.has(zombie_id):
		zombies[zombie_id]["holding"] = 0
	survivor_died.emit(survivor_id, zombie_id)
	if living_count() == 0 and not _party_dead_sent:
		_party_dead_sent = true
		party_dead.emit()


## Somebody dropped out of the game: they count neither among the living nor among the dead.
func remove_survivor(survivor_id: int) -> void:
	if not survivors.has(survivor_id):
		return
	var holder: int = held_by(survivor_id)
	if holder != 0 and zombies.has(holder):
		zombies[holder]["holding"] = 0
	survivors.erase(survivor_id)
	ammo.erase(survivor_id)


## How much longer the one who is held lives without help (s).
func grab_left(survivor_id: int) -> float:
	return float(survivors[survivor_id]["grab_left"]) if survivors.has(survivor_id) else 0.0


# --------------------------------------------------------------------------------------------
# On a mirror: what the host says
# --------------------------------------------------------------------------------------------

func show_grab(survivor_id: int, zombie_id: int, left: float, total: float, bites: int) -> void:
	if not survivors.has(survivor_id):
		return
	var info: Dictionary = survivors[survivor_id]
	info["life"] = Life.GRABBED
	info["held_by"] = zombie_id
	info["grab_total"] = total
	info["grab_left"] = left
	info["struggle"] = 0.0
	info["bites"] = bites
	survivor_grabbed.emit(survivor_id, zombie_id)


func show_bite(survivor_id: int, zombie_id: int, bites: int, left: float) -> void:
	if not survivors.has(survivor_id):
		return
	survivors[survivor_id]["bites"] = bites
	survivors[survivor_id]["grab_left"] = left
	survivor_bitten.emit(survivor_id, zombie_id, bites)


func show_freed(survivor_id: int, zombie_id: int) -> void:
	if life_of(survivor_id) != Life.GRABBED:
		return
	survivors[survivor_id]["life"] = Life.ALIVE
	survivors[survivor_id]["held_by"] = 0
	survivor_freed.emit(survivor_id, zombie_id)


func show_death(survivor_id: int, zombie_id: int) -> void:
	if is_alive(survivor_id):
		_die(survivor_id, zombie_id)
