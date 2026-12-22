class_name NightGun
extends Node3D
## The pistol in the player's hands inside the running evening (plan_konec_vecera, step K4): the finale's
## `FinalePistol` held in front of the eyes, its rounds, the shot's ray, the recoil and the reload. The evening's
## controls decide when the trigger is pulled (LMB with nothing else aimed at, R reloads).

## A round left the barrel: where from and which way (after the scatter).
signal fired(origin: Vector3, direction: Vector3)
## A round passed through a zombie into another target behind it.
signal penetrated_hit(killed_second: bool)
## Multiplayer hook (multiplayer_contract.md): what the others should see this gun do. Every message starts with the id
## of the player whose gun it is; the host passes a joined player's messages on to the rest.
signal net_out(what: StringName, args: Array, except: int)

const VIEW_HOLD: Vector3 = Vector3(0.05, -0.19, -0.25)
const VIEW_LOWERED: Vector3 = Vector3(0.20, -0.40, -0.28)
const TAKE_SECONDS: float = 0.5
## Three spare magazines come out of the crate with it.
const SPARE_MAGAZINES: int = 3
## The shot is made of layers (cut by `tools/build_fight_audio.py`): a crack picked at random, a low body under it,
## and a tail that is heard only outside. `SHOT_FALLBACK` is the single older sound, used when the cuts are missing.
const SHOT_DIR: String = "res://assets/sounds/fight/"
const SHOT_CRACKS: PackedStringArray = ["shot_var_1", "shot_var_2", "shot_var_3", "shot_var_4", "shot_var_5", "shot_crack"]
const SHOT_FALLBACK: String = "res://assets/sounds/police/pistol_close.ogg"
const CRACK_DB: float = -1.0
const BODY_DB: float = -6.0
const TAIL_DB: float = -9.0
## The last rounds of a magazine sound a little lower, so the empty gun is heard coming.
const LAST_ROUNDS: int = 2
const LAST_ROUNDS_PITCH: float = 0.93
## The tracer: how far ahead of the muzzle it starts (m), its thickness (m), colour and life (s).
const TRACER_SKIP: float = 1.5
const TRACER_WIDTH: float = 0.012
const TRACER_COLOR: Color = Color(1.0, 0.85, 0.55, 0.55)
const TRACER_SECONDS: float = 0.07
## A surface this flat counts as snow when the gun is fired outside; the colour of the snow it throws up (moonlit).
const SNOW_NORMAL_Y: float = 0.6
const SNOW_PUFF_COLOR: Color = Color(0.62, 0.68, 0.82)
## A click this long before the gun is ready still fires as soon as it is.
const FIRE_BUFFER: float = 0.1
## Aiming (the right button held): where the gun sits, how much the view narrows, how much tighter the rounds
## fly, how much softer the kick and slower the look are, and how fast the gun comes up (1/s).
const VIEW_AIM: Vector3 = Vector3(0.0, -0.088, -0.24)
const AIM_FOV_SCALE: float = 0.8
const AIM_SPREAD_SCALE: float = 0.35
const AIM_KICK_SCALE: float = 0.75
const AIM_LOOK_SCALE: float = 0.7
const AIM_SPEED: float = 9.0
## The view widens by this much (degrees) at a shot and comes back.
const FOV_PUNCH: float = 1.6
## Each shot opens the crosshair by this much (1 is fully open); an open crosshair scatters the rounds up to
## `BLOOM_SPREAD` times wider. It closes again at `BLOOM_CLOSE` per second (exponential).
const BLOOM_PER_SHOT: float = 0.3
const BLOOM_SPREAD: float = 1.5
const BLOOM_CLOSE: float = 6.0
## The crosshair shows a hit for this long (s).
const HIT_FLASH_SECONDS: float = 0.22
const SHOVE_ANIM_SECONDS: float = 0.28
const POINT_BLANK_DISTANCE: float = 3.5
## An empty magazine is changed by itself this long after the last shot (s), when there are rounds left.
const AUTO_RELOAD_DELAY: float = 0.35
## The most one frame counts towards it, so that a long frame does not skip the empty click.
const AUTO_RELOAD_STEP: float = 0.05
## From this share of a reload on the new magazine is in: breaking the reload off no longer takes the rounds back.
const RELOAD_IN_SHARE: float = 0.75

var has_gun: bool = false
## The right button is held with nothing else to do on it (the game sets it).
var aiming: bool = false
## The player cannot fire or reload while held or dead (`NightFight` sets this).
var locked: bool = false
## How open the crosshair is (0 to 1), and a hit just made: 1 right after it, falling to 0; `hit_head` for a head.
var bloom: float = 0.0
var hit_flash: float = 0.0
var hit_head: bool = false
var hit_killed: bool = false
## Current kill streak level fed by `NightFight` for audio punch escalation.
var streak_level: int = 0
## The range: the spare rounds are topped up at every reload, so they never run out.
var endless: bool = false
var rounds: int = 0
var spare: int = 0
## Shots fired and what the last one hit ("" nothing, "world", or the body part of one of the dead).
var shots: int = 0
var last_hit: String = ""
var dry_clicks: int = 0
## Tracers drawn, penetrations landed, and bullet holes placed (for tests).
var tracers: int = 0
var penetrations: int = 0
var bullet_holes_placed: int = 0
## Shared combat feedback bundle (trauma shake, hit-stop, kill audio, blood).
var feedback: FightFeedback = null
## True on a joined player's computer.
var mirror: bool = false
## The local player's participant id, and the pistols of the others by theirs (`set_others`).
var player_id: int = 1
var remote_guns: Dictionary[int, RemoteGun] = {}
## True while a round of this player's own is finding what it hits.
var in_shot: bool = false

var _player: PlayerController = null
var _yard: NightYard = null
var _config: FinaleConfig = null
var _audio: FinaleAudio = null
var _pistol: FinalePistol = null
var _shot_sound: AudioStreamPlayer = null
var _body_sound: AudioStreamPlayer = null
var _tail_sound: AudioStreamPlayer = null
var _queued: bool = false
var _aim: float = 0.0
var _punch: float = 0.0
var _fov_camera: Camera3D = null
var _fov_base: float = 0.0
var _take_t: float = -1.0
var _take_from: Transform3D = Transform3D.IDENTITY
var _fire_left: float = 0.0
var _reload_left: float = 0.0
var _reload_total: float = 1.25
var _reload_moved: int = 0
var _empty_for: float = 0.0
var _low_sent: bool = false
var _recoil_offset: Vector2 = Vector2.ZERO
var _recoil_vel: Vector2 = Vector2.ZERO
var _lowered: float = 0.0
var _shove_t: float = -1.0
var _empty_clicked: bool = false
var _busy: bool = false
var _bob_time: float = 0.0
var _bullet_holes: Array[MeshInstance3D] = []
var _hole_mesh_cache: QuadMesh = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(player: PlayerController, yard: NightYard) -> void:
	_player = player
	_yard = yard
	_config = FinaleConfig.load_default()
	_rng.seed = 9719
	_audio = FinaleAudio.new()
	_audio.name = "GunAudio"
	add_child(_audio)
	feedback = FightFeedback.new()
	feedback.name = "FightFeedback"
	add_child(feedback)
	feedback.setup(_player, _audio, _config, self)
	if _yard != null:
		_yard.feedback = feedback
	var cracks: AudioStreamRandomizer = AudioStreamRandomizer.new()
	cracks.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	for sound: String in SHOT_CRACKS:
		var crack: AudioStream = _sound(SHOT_DIR + sound + ".ogg")
		if crack != null:
			cracks.add_stream(-1, crack)
	_shot_sound = _layer("Shot", cracks if cracks.streams_count > 0 else _sound(SHOT_FALLBACK), CRACK_DB, 6)
	_body_sound = _layer("ShotBody", _sound(SHOT_DIR + "shot_body.ogg"), _config.shot_body_db, 4)
	_tail_sound = _layer("ShotTail", _sound(SHOT_DIR + "shot_tail_out.ogg"), TAIL_DB, 6)


func _sound(path: String) -> AudioStream:
	return load(path) as AudioStream if ResourceLoader.exists(path) else null


func _layer(layer_name: String, stream: AudioStream, volume_db: float, voices: int) -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.name = layer_name
	player.stream = stream
	player.volume_db = volume_db
	player.max_polyphony = voices
	add_child(player)
	return player


## The pistols of the other real players: `players` by participant id (the local one is skipped). Call it again when
## somebody joins or leaves.
func set_others(players: Dictionary[int, PlayerController], my_id: int) -> void:
	player_id = my_id
	for id: int in remote_guns.keys():
		if not players.has(id) or id == my_id:
			if is_instance_valid(remote_guns[id]):
				remote_guns[id].queue_free()
			remote_guns.erase(id)
	for id: int in players:
		if id == my_id or remote_guns.has(id) or not is_instance_valid(players[id]):
			continue
		var remote: RemoteGun = RemoteGun.new()
		remote.name = "RemoteGun_%d" % id
		remote.audio = _audio
		remote.yard = _yard
		add_child(remote)
		remote.show_for(players[id])
		remote_guns[id] = remote


## What somebody else's gun did (see `net_out`); the host passes it on.
func net_in(what: StringName, args: Array, from: int) -> void:
	var who: int = int(args[0]) if mirror else from
	var passed: Array = args.duplicate()
	passed[0] = who
	if not mirror:
		net_out.emit(what, passed, from)
	var remote: RemoteGun = remote_guns.get(who, null)
	if remote == null:
		return
	match what:
		&"gun_out":
			remote.set_out(bool(args[1]))
		&"shot":
			remote.set_out(true)
			remote.shoot(args[1], args[2], args[3], bool(args[4]))
		&"reload":
			remote.reload()
		&"reload_off":
			remote.cancel_reload()
		&"swing":
			remote.shove()
		&"low":
			remote.set_low(bool(args[1]))


## The gun is fired out in the open (the yard, the lane), not in the room.
func outside() -> bool:
	return _yard != null and _yard.is_dark() and _player != null and _player.global_position.z > _yard.door_face().z + 0.3


## The pistol comes to the hand from where it lay (`from`, world).
func take(from: Transform3D) -> void:
	if has_gun or _player == null:
		return
	has_gun = true
	rounds = _config.magazine_size
	spare = _config.magazine_size * SPARE_MAGAZINES
	_pistol = FinalePistol.new()
	_pistol.name = "Pistol"
	_pistol.audio = _audio
	add_child(_pistol)
	_pistol.global_transform = from
	_take_from = from
	_take_t = 0.0
	var hold: CharacterItemHold = _player.rig.item_hold()
	if hold != null:
		hold.set_kind(CharacterItemHold.Kind.PISTOL)
		hold.card = _pistol
		hold.attach = 0.0
		hold.support = 1.0
		hold.weight = 0.0
		hold.goal = from
	_audio.play(&"slide_rack", -7.0)
	net_out.emit(&"gun_out", [player_id, true], 0)


## Plays a snappy melee pistol-whip sweep on the viewmodel. It breaks a reload off.
func trigger_shove() -> void:
	if has_gun and not _busy and not locked:
		cancel_reload()
		_shove_t = 0.0
		net_out.emit(&"swing", [player_id], 0)


## The hands are busy with something else (the phone, the cards, a machine, the menu): the gun hangs low and stays
## silent.
func set_busy(busy: bool) -> void:
	_busy = busy


## Pins or frees the gun hand (while grabbed or dead): clears queued trigger pulls and aiming.
func set_locked(is_locked: bool) -> void:
	locked = is_locked
	if locked:
		_queued = false
		aiming = false


## Shows or hides the held pistol mesh; when hidden, releases the character's item hold so nothing floats in death views.
func set_rig_visible(shown: bool) -> void:
	if _pistol != null and is_instance_valid(_pistol):
		_pistol.visible = shown
	if not shown and _player != null and _player.rig != null:
		var hold: CharacterItemHold = _player.rig.item_hold()
		if hold != null:
			hold.drop()


func can_fire() -> bool:
	return has_gun and not _busy and not locked and _take_t < 0.0 and _reload_left <= 0.0 and _fire_left <= 0.0


func reloading() -> bool:
	return _reload_left > 0.0


## 0..1 progress through the current reload (0 when not reloading).
func reload_progress() -> float:
	if _reload_left <= 0.0 or _reload_total <= 0.001:
		return 0.0
	return clampf(1.0 - _reload_left / _reload_total, 0.0, 1.0)


## The trigger. True when a round went.
func fire() -> bool:
	if not can_fire():
		# Clicked a moment too early: the round goes as soon as the gun (or reload) is ready.
		if has_gun and not _busy and not locked and _take_t < 0.0 and rounds > 0 \
				and ((_reload_left <= 0.0 and _fire_left <= FIRE_BUFFER) or (_reload_left > 0.0 and _reload_left <= 0.14)):
			_queued = true
		return false
	_queued = false
	if rounds <= 0:
		if _empty_clicked and spare > 0:
			_empty_clicked = false
			reload()
			return false
		_empty_clicked = true
		_fire_left = 0.25
		dry_clicks += 1
		_pistol.click()
		_audio.play(&"dry_click", -3.0, _rng.randf_range(0.95, 1.05))
		return false
	_empty_clicked = false
	rounds -= 1
	shots += 1
	_fire_left = _config.fire_interval
	_pistol.fire(rounds == 0)
	var out: bool = outside()
	var pitch: float = LAST_ROUNDS_PITCH if rounds < LAST_ROUNDS else 1.0
	_shot_sound.pitch_scale = pitch * _rng.randf_range(0.97, 1.03)
	_shot_sound.play()
	if _body_sound.stream != null:
		_body_sound.volume_db = _config.shot_body_db
		_body_sound.pitch_scale = pitch * _rng.randf_range(0.94, 1.0)
		_body_sound.play()
	if out and _tail_sound.stream != null:
		_tail_sound.pitch_scale = _rng.randf_range(0.96, 1.04)
		_tail_sound.play()
	_pistol.outside = out
	var camera: Camera3D = _player.active_camera()
	var moving: bool = Vector2(_player.velocity.x, _player.velocity.z).length() > 0.5
	var spread: float = (_config.spread_moving_deg if moving else _config.spread_deg) * (1.0 + bloom * BLOOM_SPREAD) \
			* lerpf(1.0, AIM_SPREAD_SCALE, _aim)
	var aim: Vector3 = _scatter(-camera.global_basis.z, spread)
	in_shot = true
	var trace_end: Vector3 = _shoot_ray(camera.global_position, aim)
	in_shot = false
	net_out.emit(&"shot", [player_id, camera.global_position, aim, trace_end, rounds == 0], 0)
	bloom = minf(bloom + BLOOM_PER_SHOT, 1.0)
	_punch = FOV_PUNCH
	var scale_aim: float = lerpf(1.0, AIM_KICK_SCALE, _aim)
	var kick_pitch: float = deg_to_rad(_config.recoil_pitch_deg) * _rng.randf_range(0.88, 1.12) * scale_aim
	var kick_yaw: float = deg_to_rad(_rng.randf_range(-_config.recoil_yaw_deg, _config.recoil_yaw_deg)) * scale_aim
	# Small permanent climb plus spring velocity impulse so the view kicks smoothly and settles back.
	_player.add_look(kick_yaw * 0.25, kick_pitch * (1.0 - _config.recoil_recovery) * 0.35)
	_recoil_vel += Vector2(kick_yaw, kick_pitch * _config.recoil_recovery) * 21.0
	if feedback != null:
		feedback.fire(FightFeedback.Tier.SHOT)
	fired.emit(camera.global_position, aim)
	return true


## A new magazine. True when one went in.
func reload() -> bool:
	if not has_gun or _busy or locked or _reload_left > 0.0 or _take_t >= 0.0 or spare <= 0 or rounds >= _config.magazine_size:
		return false
	var moved: int = mini(_config.magazine_size - rounds, spare)
	rounds += moved
	spare -= moved
	if endless:
		spare = _config.magazine_size * SPARE_MAGAZINES
	_reload_moved = moved
	_reload_total = maxf(_config.reload_seconds, 0.4)
	_reload_left = _reload_total
	_empty_clicked = false
	_queued = false
	if _pistol != null:
		_pistol.reload(_reload_total)
	net_out.emit(&"reload", [player_id], 0)
	return true


## Breaks a running reload off: the rounds go back to the pocket unless the new magazine is already in.
func cancel_reload() -> void:
	if _reload_left <= 0.0:
		return
	if reload_progress() < RELOAD_IN_SHARE:
		rounds = maxi(rounds - _reload_moved, 0)
		if not endless:
			spare += _reload_moved
		if _pistol != null:
			_pistol.cancel_reload()
		net_out.emit(&"reload_off", [player_id], 0)
	_reload_left = 0.0


## The magazine is empty and there is another one: it is changed without a key, a moment after the last shot.
func _tick_auto_reload(delta: float) -> void:
	if rounds > 0 or spare <= 0 or _busy or locked or _take_t >= 0.0 or _reload_left > 0.0 or _shove_t >= 0.0:
		_empty_for = 0.0
		return
	_empty_for += minf(delta, AUTO_RELOAD_STEP)
	if _empty_for >= AUTO_RELOAD_DELAY:
		_empty_for = 0.0
		reload()


## "8 / 16" for the corner of the screen, "Přebíjím…" while swapping magazines, or "" without a gun.
func ammo_text() -> String:
	if not has_gun:
		return ""
	if _reload_left > 0.0:
		return "Přebíjím…  (%d)" % spare
	return "%d / %d" % [rounds, spare] + ("  [R]" if rounds == 0 and spare > 0 else "")


## How far the gun is up at the eye (0 to 1), and how much the look slows down with it.
func aim_amount() -> float:
	return _aim


func look_scale() -> float:
	return lerpf(1.0, AIM_LOOK_SCALE, _aim)


## Follows a round along `aim` and answers what it hits. Returns where it ended.
func _shoot_ray(origin: Vector3, aim: Vector3) -> Vector3:
	last_hit = ""
	var end: Vector3 = origin + aim * _config.range_m
	var seg_origin: Vector3 = origin
	var trace_end: Vector3 = end
	var damage_scale: float = 1.0
	var exclude: Array[RID] = [_player.get_rid()]
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	for seg_index: int in range(3):
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(seg_origin, end)
		query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | FinaleArena.PHYSICS_HITBOX
		query.collide_with_areas = true
		query.exclude = exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			trace_end = end
			break
		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		trace_end = hit_pos
		var collider: Object = hit["collider"]
		if collider is Area3D and (collider as Area3D).has_meta(&"actor"):
			var area: Area3D = collider as Area3D
			var actor: ZombieActor = area.get_meta(&"actor") as ZombieActor
			var part: StringName = area.get_meta(&"part")
			var bone_name: String = String(area.get_meta(&"bone", ""))
			if seg_index == 0:
				last_hit = String(part)
				hit_flash = 1.0
				hit_head = part == FinaleState.PART_HEAD
				hit_killed = false
			else:
				penetrations += 1
			var killed: bool = false
			var is_point_blank: bool = hit_pos.distance_to(origin) < POINT_BLANK_DISTANCE
			if _yard != null:
				killed = _yard.hit_figure(actor, part, hit_pos, hit_normal, aim, damage_scale, bone_name, is_point_blank, streak_level)
			if seg_index == 0:
				hit_killed = killed
			else:
				if killed:
					hit_killed = true
				penetrated_hit.emit(killed)
			if actor != null:
				exclude.append_array(actor.hitbox_rids())
			# A killing round or limb hit passes through into the next target at reduced damage.
			if killed or part == FinaleState.PART_LIMB:
				damage_scale *= _config.penetration_damage_scale
				seg_origin = hit_pos + aim * 0.03
				continue
			break
		if seg_index == 0:
			last_hit = "world"
		var snow: bool = outside() and hit_normal.y > SNOW_NORMAL_Y
		_puff(hit_pos, hit_normal, snow)
		_bullet_hole(hit_pos, hit_normal, snow)
		if snow:
			_audio.play_at(&"hit_ground", hit_pos, -4.0, _rng.randf_range(0.9, 1.15), 3.0)
		break
	_tracer(_pistol.muzzle_world(), trace_end)
	return trace_end


## Leaves a small dark bullet mark on wood/stone/snow, ring-buffered up to `max_bullet_holes`.
func _bullet_hole(point: Vector3, normal: Vector3, snow: bool) -> void:
	var limit: int = maxi(_config.max_bullet_holes, 1)
	while _bullet_holes.size() >= limit:
		var old: MeshInstance3D = _bullet_holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var hole: MeshInstance3D = MeshInstance3D.new()
	hole.name = "BulletHole"
	hole.mesh = _get_hole_mesh()
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hole.layers = ClubhouseRoom.LAYER_STATIC | NightYard.LAYER_YARD | NightYard.LAYER_YARD_WORLD
	add_child(hole)
	var up: Vector3 = normal.normalized() if normal.length() > 0.001 else Vector3.UP
	var side: Vector3 = up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
	var s: float = 1.6 if snow else 1.0
	hole.global_transform = Transform3D(Basis(side, up, side.cross(up)).rotated(up, _rng.randf() * TAU).scaled(Vector3.ONE * s),
			point + up * 0.012)
	_bullet_holes.append(hole)
	bullet_holes_placed += 1


func _get_hole_mesh() -> QuadMesh:
	if _hole_mesh_cache == null:
		var size: int = 16
		var img: Image = Image.create(size, size, false, Image.FORMAT_RGBA8)
		var half: float = float(size) * 0.5
		for y: int in range(size):
			for x: int in range(size):
				var r: float = Vector2((float(x) + 0.5 - half) / half, (float(y) + 0.5 - half) / half).length()
				var a: float = clampf(1.0 - smoothstep(0.45, 0.95, r), 0.0, 1.0)
				img.set_pixel(x, y, Color(0.06, 0.055, 0.06, a * 0.85))
		_hole_mesh_cache = QuadMesh.new()
		_hole_mesh_cache.size = Vector2(0.048, 0.048)
		_hole_mesh_cache.orientation = PlaneMesh.FACE_Y
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_texture = ImageTexture.create_from_image(img)
		_hole_mesh_cache.material = mat
	return _hole_mesh_cache


func _tracer(from: Vector3, to: Vector3) -> void:
	if draw_tracer(self, from, to):
		tracers += 1


## A short bright streak along a round's way (from a little ahead of the muzzle), gone in a blink. False when the way
## is too short for one.
static func draw_tracer(parent: Node3D, from: Vector3, to: Vector3) -> bool:
	var way: Vector3 = to - from
	var length: float = way.length()
	if length < TRACER_SKIP + 0.5:
		return false
	var streak: MeshInstance3D = MeshInstance3D.new()
	streak.name = "Tracer"
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(TRACER_WIDTH, TRACER_WIDTH, length - TRACER_SKIP)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = TRACER_COLOR
	mat.disable_fog = true
	box.material = mat
	streak.mesh = box
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(streak)
	var start: Vector3 = from + way / length * TRACER_SKIP
	streak.look_at_from_position((start + to) * 0.5, to, Vector3.UP if absf(way.y / length) < 0.99 else Vector3.RIGHT)
	var tween: Tween = streak.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, TRACER_SECONDS)
	tween.tween_callback(streak.queue_free)
	return true


func _puff(point: Vector3, normal: Vector3, snow: bool = false) -> void:
	draw_puff(self, point, normal, snow)


## A little dust where a round hits wood or stone, a bigger burst of snow where it lands in snow.
static func draw_puff(parent: Node3D, point: Vector3, normal: Vector3, snow: bool) -> void:
	var puff: GPUParticles3D = GPUParticles3D.new()
	puff.amount = 24 if snow else 10
	puff.lifetime = 0.7 if snow else 0.45
	puff.one_shot = true
	puff.explosiveness = 0.95
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = normal
	process.spread = 38.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 3.4 if snow else 1.8
	process.gravity = Vector3(0.0, -4.0, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.3
	puff.process_material = process
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.04, 0.04) if snow else Vector2(0.022, 0.022)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = SNOW_PUFF_COLOR if snow else Color(0.62, 0.52, 0.40)
	quad.material = mat
	puff.draw_pass_1 = quad
	parent.add_child(puff)
	puff.global_position = point + normal * 0.01
	puff.emitting = true
	parent.get_tree().create_timer(1.2).timeout.connect(puff.queue_free)


func _scatter(direction: Vector3, spread_deg: float) -> Vector3:
	if spread_deg <= 0.0:
		return direction
	var side: Vector3 = direction.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up: Vector3 = side.cross(direction).normalized()
	var angle: float = deg_to_rad(spread_deg) * sqrt(_rng.randf())
	var turn: float = _rng.randf() * TAU
	return (direction + (side * cos(turn) + up * sin(turn)) * tan(angle)).normalized()


func _process(delta: float) -> void:
	if not has_gun or _player == null:
		return
	_fire_left = maxf(_fire_left - delta, 0.0)
	_reload_left = maxf(_reload_left - delta, 0.0)
	if _queued and not locked and _reload_left <= 0.0 and _fire_left <= 0.0:
		_queued = false
		fire()
	if _take_t >= 0.0:
		_take_t += delta / TAKE_SECONDS
		if _take_t >= 1.0:
			_take_t = -1.0
	if _shove_t >= 0.0:
		_shove_t += delta / SHOVE_ANIM_SECONDS
		if _shove_t >= 1.0:
			_shove_t = -1.0
	_tick_auto_reload(delta)
	if (_busy or locked) != _low_sent:
		_low_sent = _busy or locked
		net_out.emit(&"low", [player_id, _low_sent], 0)
	# Second-order damped recoil spring on the view angle; camera shake itself lives in `FightFeedback`.
	if _recoil_offset.length_squared() > 0.00000001 or _recoil_vel.length_squared() > 0.00001:
		var old_offset: Vector2 = _recoil_offset
		var rem: float = minf(delta, 0.05)
		var stiffness: float = _config.recoil_spring_stiffness
		var damping: float = _config.recoil_spring_damping
		while rem > 0.0:
			var dt: float = minf(rem, 0.016)
			rem -= dt
			var acc: Vector2 = -stiffness * _recoil_offset - damping * _recoil_vel
			_recoil_vel += acc * dt
			_recoil_offset += _recoil_vel * dt
		if _recoil_offset.length() < 0.0001 and _recoil_vel.length() < 0.001:
			_recoil_offset = Vector2.ZERO
			_recoil_vel = Vector2.ZERO
		var step: Vector2 = _recoil_offset - old_offset
		_player.add_look(step.x, step.y)
	var camera: Camera3D = _player.active_camera()
	bloom *= exp(-BLOOM_CLOSE * delta)
	hit_flash = maxf(hit_flash - delta / HIT_FLASH_SECONDS, 0.0)
	_aim = move_toward(_aim, 1.0 if aiming and not _busy and not locked and _take_t < 0.0 and _reload_left <= 0.0 else 0.0, delta * AIM_SPEED)
	_punch *= exp(-14.0 * delta)
	_update_fov(camera)
	_update_view(delta, camera)


## The view narrows while aiming and jumps a little wider at a shot. The camera's own field of view is kept and
## put back: with the hands busy (a focus view blends its own) it is let go at once.
func _update_fov(camera: Camera3D) -> void:
	var wanted: bool = not _busy and not locked and (_aim > 0.001 or _punch > 0.02)
	if _fov_camera != null and (not wanted or camera != _fov_camera):
		if is_instance_valid(_fov_camera):
			_fov_camera.fov = _fov_base
		_fov_camera = null
	if not wanted:
		return
	if _fov_camera == null:
		_fov_camera = camera
		_fov_base = camera.fov
	camera.fov = _fov_base * lerpf(1.0, AIM_FOV_SCALE, smoothstep(0.0, 1.0, _aim)) + _punch


## The gun in front of the eyes: kicked by the recoil, swaying with the steps, hanging low while the hands are busy.
func _update_view(delta: float, camera: Camera3D) -> void:
	var hold: CharacterItemHold = _player.rig.item_hold()
	if hold == null or hold.card == null:
		return
	_lowered = move_toward(_lowered, 1.0 if (_busy or locked) else 0.0, delta * (8.0 if locked else 3.0))
	var speed: float = Vector2(_player.velocity.x, _player.velocity.z).length()
	_bob_time += delta * (4.0 + speed * 2.6)
	var sway: float = clampf(speed / PlayerController.RUN_SPEED, 0.0, 1.0)
	var bob: Vector3 = Vector3(sin(_bob_time) * 0.008, -absf(cos(_bob_time)) * 0.010, 0.0) * sway
	var up: float = smoothstep(0.0, 1.0, _aim)
	var place: Vector3 = VIEW_HOLD.lerp(VIEW_AIM, up).lerp(VIEW_LOWERED, smoothstep(0.0, 1.0, _lowered)) + bob * (1.0 - 0.7 * up)
	var shove_xform: Transform3D = Transform3D.IDENTITY
	if _shove_t >= 0.0:
		var pulse: float = sin(clampf(_shove_t, 0.0, 1.0) * PI)
		var shove_pos: Vector3 = Vector3(-0.16 * pulse, 0.04 * pulse, -0.14 * pulse)
		var shove_rot: Basis = Basis(Vector3.UP, deg_to_rad(52.0) * pulse) * Basis(Vector3.BACK, deg_to_rad(28.0) * pulse)
		shove_xform = Transform3D(shove_rot, shove_pos)
	var reload_xform: Transform3D = _reload_viewmodel_transform()
	var view: Transform3D = camera.global_transform * Transform3D(Basis(Vector3.UP, 0.03 * (1.0 - up)) * Basis(Vector3.RIGHT, -0.5 * _lowered), place) \
			* reload_xform * shove_xform * _pistol.kick_transform()
	if _take_t >= 0.0:
		var t: float = smoothstep(0.0, 1.0, _take_t)
		hold.weight = t
		hold.goal = _take_from.interpolate_with(view, t)
	else:
		hold.weight = 1.0
		hold.goal = view


## Tactile 4-phase reload motion: cant/expose magwell -> dip for fresh mag -> snappy mag-slap jolt -> slide-rack settle.
func _reload_viewmodel_transform() -> Transform3D:
	if _reload_left <= 0.0:
		return Transform3D.IDENTITY
	var p: float = reload_progress()
	var cant_in: float = smoothstep(0.0, 0.22, p)
	var cant_out: float = 1.0 - smoothstep(0.76, 1.0, p)
	var cant: float = cant_in * cant_out
	# Dip slightly while swapping, then a crisp upward bump at ~0.68 when the magazine clicks home.
	var dip: float = sin(clampf((p - 0.12) / 0.56, 0.0, 1.0) * PI)
	var mag_slap: float = sin(clampf((p - 0.62) / 0.14, 0.0, 1.0) * PI)
	var slide_pop: float = sin(clampf((p - 0.80) / 0.14, 0.0, 1.0) * PI)
	var pos: Vector3 = Vector3(
		0.045 * cant - 0.012 * slide_pop,
		-0.055 * dip + 0.034 * mag_slap + 0.010 * slide_pop,
		0.032 * cant + 0.024 * slide_pop
	)
	var rot: Basis = Basis(Vector3.BACK, deg_to_rad(32.0 * cant - 7.0 * slide_pop)) \
			* Basis(Vector3.RIGHT, deg_to_rad(18.0 * cant + 9.0 * mag_slap - 6.0 * slide_pop)) \
			* Basis(Vector3.UP, deg_to_rad(-10.0 * cant))
	return Transform3D(rot, pos)
