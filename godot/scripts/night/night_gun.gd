class_name NightGun
extends Node3D
## The pistol in the player's hands inside the running evening (plan_konec_vecera, step K4): the finale's
## `FinalePistol` held in front of the eyes, its rounds, the shot's ray, the recoil and the reload. The evening's
## controls decide when the trigger is pulled (LMB with nothing else aimed at, R reloads).

## A round left the barrel: where from and which way (after the scatter).
signal fired(origin: Vector3, direction: Vector3)

const VIEW_HOLD: Vector3 = Vector3(0.05, -0.19, -0.25)
const VIEW_LOWERED: Vector3 = Vector3(0.20, -0.40, -0.28)
const TAKE_SECONDS: float = 0.5
## Two spare magazines come out of the crate with it.
const SPARE_MAGAZINES: int = 2
const SHOT_SOUNDS: PackedStringArray = ["res://assets/sounds/police/pistol_close.ogg", "res://assets/sounds/finale/pistol_shot.wav"]
const SHOT_DB: float = -2.0

var has_gun: bool = false
## The range: the spare rounds are topped up at every reload, so they never run out.
var endless: bool = false
var rounds: int = 0
var spare: int = 0
## Shots fired and what the last one hit ("" nothing, "world", or the body part of one of the dead).
var shots: int = 0
var last_hit: String = ""
var dry_clicks: int = 0

var _player: PlayerController = null
var _yard: NightYard = null
var _config: FinaleConfig = null
var _audio: FinaleAudio = null
var _pistol: FinalePistol = null
var _shot_sound: AudioStreamPlayer = null
var _take_t: float = -1.0
var _take_from: Transform3D = Transform3D.IDENTITY
var _fire_left: float = 0.0
var _reload_left: float = 0.0
var _recoil_return: float = 0.0
var _shake: float = 0.0
var _lowered: float = 0.0
var _busy: bool = false
var _bob_time: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(player: PlayerController, yard: NightYard) -> void:
	_player = player
	_yard = yard
	_config = FinaleConfig.load_default()
	_rng.seed = 9719
	_audio = FinaleAudio.new()
	_audio.name = "GunAudio"
	add_child(_audio)
	_shot_sound = AudioStreamPlayer.new()
	_shot_sound.name = "Shot"
	for path: String in SHOT_SOUNDS:
		if ResourceLoader.exists(path):
			_shot_sound.stream = load(path) as AudioStream
			break
	_shot_sound.volume_db = SHOT_DB
	_shot_sound.max_polyphony = 4
	add_child(_shot_sound)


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


## The hands are busy with something else (the phone, the cards, a machine, the menu): the gun hangs low and stays
## silent.
func set_busy(busy: bool) -> void:
	_busy = busy


func can_fire() -> bool:
	return has_gun and not _busy and _take_t < 0.0 and _reload_left <= 0.0 and _fire_left <= 0.0


func reloading() -> bool:
	return _reload_left > 0.0


## The trigger. True when a round went.
func fire() -> bool:
	if not can_fire():
		return false
	if rounds <= 0:
		_fire_left = 0.25
		dry_clicks += 1
		_pistol.click()
		_audio.play(&"dry_click", -3.0, _rng.randf_range(0.95, 1.05))
		return false
	rounds -= 1
	shots += 1
	_fire_left = _config.fire_interval
	_pistol.fire(rounds == 0)
	_shot_sound.pitch_scale = _rng.randf_range(0.97, 1.03)
	_shot_sound.play()
	var camera: Camera3D = _player.active_camera()
	var moving: bool = Vector2(_player.velocity.x, _player.velocity.z).length() > 0.5
	var aim: Vector3 = _scatter(-camera.global_basis.z, _config.spread_moving_deg if moving else _config.spread_deg)
	_shoot_ray(camera.global_position, aim)
	var kick: float = deg_to_rad(_config.recoil_pitch_deg) * _rng.randf_range(0.85, 1.15)
	_player.add_look(deg_to_rad(_rng.randf_range(-_config.recoil_yaw_deg, _config.recoil_yaw_deg)), kick)
	_recoil_return += kick * _config.recoil_recovery
	_shake = maxf(_shake, _config.shake_shot)
	fired.emit(camera.global_position, aim)
	return true


## A new magazine. True when one went in.
func reload() -> bool:
	if not has_gun or _busy or _reload_left > 0.0 or _take_t >= 0.0 or spare <= 0 or rounds >= _config.magazine_size:
		return false
	var moved: int = mini(_config.magazine_size - rounds, spare)
	rounds += moved
	spare -= moved
	if endless:
		spare = _config.magazine_size * SPARE_MAGAZINES
	_reload_left = _config.reload_seconds
	_pistol.reload(_config.reload_seconds)
	return true


## "8 / 16" for the corner of the screen, "" without a gun.
func ammo_text() -> String:
	return "%d / %d" % [rounds, spare] if has_gun else ""


func _shoot_ray(origin: Vector3, aim: Vector3) -> void:
	last_hit = ""
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + aim * _config.range_m)
	query.collision_mask = ClubhouseRoom.PHYSICS_WORLD | FinaleArena.PHYSICS_HITBOX
	query.collide_with_areas = true
	query.exclude = [_player.get_rid()]
	var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var collider: Object = hit["collider"]
	if collider is Area3D and (collider as Area3D).has_meta(&"actor"):
		var actor: ZombieActor = (collider as Area3D).get_meta(&"actor") as ZombieActor
		var part: StringName = (collider as Area3D).get_meta(&"part")
		last_hit = String(part)
		if _yard != null:
			_yard.hit_figure(actor, part, hit["position"], hit["normal"], aim)
		return
	last_hit = "world"
	_puff(hit["position"], hit["normal"])


## A little dust where a round hits wood or stone.
func _puff(point: Vector3, normal: Vector3) -> void:
	var puff: GPUParticles3D = GPUParticles3D.new()
	puff.amount = 10
	puff.lifetime = 0.45
	puff.one_shot = true
	puff.explosiveness = 0.95
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = normal
	process.spread = 38.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 1.8
	process.gravity = Vector3(0.0, -4.0, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.3
	puff.process_material = process
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.022, 0.022)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = Color(0.62, 0.52, 0.40)
	quad.material = mat
	puff.draw_pass_1 = quad
	add_child(puff)
	puff.global_position = point + normal * 0.01
	puff.emitting = true
	get_tree().create_timer(1.2).timeout.connect(puff.queue_free)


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
	if _take_t >= 0.0:
		_take_t += delta / TAKE_SECONDS
		if _take_t >= 1.0:
			_take_t = -1.0
	# The view comes back down after the kick, and shakes a little with it.
	if _recoil_return > 0.0001:
		var back: float = minf(_recoil_return, _recoil_return * 9.0 * delta + 0.0004)
		_player.add_look(0.0, -back)
		_recoil_return -= back
	var camera: Camera3D = _player.active_camera()
	if _shake > 0.0005:
		camera.h_offset = _rng.randf_range(-1.0, 1.0) * _shake
		camera.v_offset = _rng.randf_range(-1.0, 1.0) * _shake
		_shake *= exp(-11.0 * delta)
	elif camera.h_offset != 0.0 or camera.v_offset != 0.0:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		_shake = 0.0
	_update_view(delta, camera)


## The gun in front of the eyes: kicked by the recoil, swaying with the steps, hanging low while the hands are busy.
func _update_view(delta: float, camera: Camera3D) -> void:
	var hold: CharacterItemHold = _player.rig.item_hold()
	if hold == null or hold.card == null:
		return
	_lowered = move_toward(_lowered, 1.0 if _busy else 0.0, delta * 3.0)
	var speed: float = Vector2(_player.velocity.x, _player.velocity.z).length()
	_bob_time += delta * (4.0 + speed * 2.6)
	var sway: float = clampf(speed / PlayerController.RUN_SPEED, 0.0, 1.0)
	var bob: Vector3 = Vector3(sin(_bob_time) * 0.008, -absf(cos(_bob_time)) * 0.010, 0.0) * sway
	var place: Vector3 = VIEW_HOLD.lerp(VIEW_LOWERED, smoothstep(0.0, 1.0, _lowered)) + bob
	var view: Transform3D = camera.global_transform * Transform3D(Basis(Vector3.UP, 0.03) * Basis(Vector3.RIGHT, -0.5 * _lowered), place) \
			* _pistol.kick_transform()
	if _take_t >= 0.0:
		var t: float = smoothstep(0.0, 1.0, _take_t)
		hold.weight = t
		hold.goal = _take_from.interpolate_with(view, t)
	else:
		hold.weight = 1.0
		hold.goal = view
