class_name NightCrate
extends Node3D
## Grandpa's crate on the night the evening turns (plan_konec_vecera, step K4): a padlock hangs on it. Once the
## leaning window boards in front of it are gone, the player unlocks the padlock with the key hidden inside the
## ceramic vase, then pulls the lid up with the mouse (let go too early, it falls shut). In it lie two pistols,
## two magazines and a torch. The player takes one pistol; the rest waits for the friends.
##
## In a network game anybody can unlock it and lift the lid, one at a time, and everybody sees it. The host decides; the
## one who lifts moves the lid on the own screen at once. Each player takes a pistol of their own (`gun_there` is
## this computer's).

signal opened
signal gun_taken
## The padlock is unlocked and drops off.
signal lock_broke
## Something the other computers must show; on a mirror: a wish for the host (multiplayer contract).
signal net_out(what: StringName, args: Array, except: int)

const TEXT_UNLOCK: String = "Odemknout klíčem"
const TEXT_LIFT: String = "Zvednout víko (drž a táhni nahoru)"
## The lid stands this far over the body's front (props.py, `CRATE["lid_over"]`); the model's own padlock lies
## within this distance of where the lock hangs.
const LID_OVER: float = 0.012
const MODEL_LOCK_REACH: float = 0.075
const INFO_KEY: String = "Zamčeno. Potřebuješ klíč"
const INFO_BLOCKED: String = "Dědova bedna — přístup blokují prkna"
const TEXT_TAKE: String = "Vzít pistoli"
const LOCK_DROP_SEC: float = 0.4
## The lid: its rattle at unlock (degrees), how much a pixel of the mouse lifts it (share of the way), from where
## it swings open by itself, how fast a let-go lid falls (share per second), and thrown open (it leans on the wall).
const JOLT_DEG: float = 1.6
const LIFT_PER_PIXEL: float = 0.0022
const LIFT_OPEN_AT: float = 0.62
const LID_FALL_PER_SEC: float = 2.6
const OPEN_DEG: float = 74.0
const OPEN_SEC: float = 0.45
## The lid held on another computer: how often its height is sent, how long without word before the hand counts as
## gone, and how fast the lid follows here (share per second).
const LIFT_SEND_SEC: float = 0.04
const LIFT_ALIVE_SEC: float = 0.4
const LIFTER_LOST_SEC: float = 2.0
const LIFT_FOLLOW: float = 5.0
const UNLOCK_SOUNDS: PackedStringArray = ["res://assets/sounds/arrival/key_unlock.ogg", "res://assets/sounds/night/nail_home.wav"]
const MISS_SOUNDS: PackedStringArray = ["res://assets/sounds/night/board_place.wav"]
const DROP_SOUNDS: PackedStringArray = ["res://assets/sounds/night/nail_home.wav"]
const SOUND_DIR: String = "res://assets/sounds/police/"
const PRY_SOUNDS: PackedStringArray = ["res://assets/sounds/police/crate_pry.ogg", "res://assets/sounds/lid_open.wav"]
const LID_SOUNDS: PackedStringArray = ["res://assets/sounds/police/crate_lid.ogg", "res://assets/sounds/lid_close.wav"]

## 0..1: half for the lock (a third a blow), half for the lid's way up.
var progress: float = 0.0
var is_open: bool = false
var gun_there: bool = false
## True on a joined player's computer.
var mirror: bool = false
## How often each sound was started (for the test).
var sounds_played: Dictionary[StringName, int] = {}

var _lid: Node3D = null
var _lid_rest: Transform3D = Transform3D.IDENTITY
var _lid_sign: float = -1.0
var _lid_deg: float = 0.0
var _open_t: float = -1.0
var _time: float = 0.0
var _centre: Vector3 = Vector3.ZERO
var _size: Vector3 = Vector3.ONE
var _frame: Basis = Basis.IDENTITY
var _contents: Node3D = null
var _gun: Node3D = null
var _second_gun: Node3D = null
var _torch_item: Node3D = null
var _mags: Array[Node3D] = []
## The padlock: whether it has been unlocked with the key; the lid is held by the hand.
var lock_off: bool = false
var lifting: bool = false
## Surfaces of the crate's model that were its own padlock and are hidden (1 is right; 0 means two locks show).
var model_lock_hidden: int = 0
var _lock: Node3D = null
var _lock_rest: Transform3D = Transform3D.IDENTITY
var _lock_swing: float = 0.0
var _lock_floor_drop: float = 0.0
var _out_local: Vector3 = Vector3.BACK
var _drop_t: float = -1.0
var _drop_from: Transform3D = Transform3D.IDENTITY
var _jolt: float = 0.0
var _lift: float = 0.0
var _dropped_from: float = 0.0
var _open_from: float = 0.0
var _filled: bool = false
var _unlock_sound: AudioStreamPlayer3D = null
var _miss_sound: AudioStreamPlayer3D = null
var _drop_sound: AudioStreamPlayer3D = null
var _pry_sound: AudioStreamPlayer3D = null
var _lid_sound: AudioStreamPlayer3D = null
var _lifter: int = 0                 # who holds the lid on another computer (on a mirror just 1), 0 = nobody
var _lifter_left: float = 0.0
var _lift_to: float = 0.0
var _lift_sent: float = -1.0
var _send_left: float = 0.0


## False when the room has no crate.
func setup(room: ClubhouseRoom) -> bool:
	var box: Dictionary = room.fixture_box("crate")
	_lid = room.fixture("crate_lid")
	if box.is_empty() or _lid == null:
		return false
	var xform: Transform3D = box["transform"]
	_centre = xform.origin
	_size = box["size"]
	_frame = xform.basis.orthonormalized()
	_lid_rest = _lid.transform
	# The lid lies from its hinges towards the crate's middle: it must rise on that side.
	var towards: Vector3 = _lid.global_transform.affine_inverse() * _centre
	towards.y = 0.0
	_lid_sign = 1.0 if (Basis(Vector3.RIGHT, 0.5) * towards).y > 0.0 else -1.0
	global_position = _centre
	_pry_sound = _speaker(PRY_SOUNDS, -4.0)
	_lid_sound = _speaker(LID_SOUNDS, 0.0)
	_unlock_sound = _speaker(UNLOCK_SOUNDS, 1.0)
	_miss_sound = _speaker(MISS_SOUNDS, -3.0)
	_drop_sound = _speaker(DROP_SOUNDS, -6.0)
	_build_lock(room)
	return true


func centre() -> Vector3:
	return _centre


## The lid's angle now, degrees.
func lid_deg() -> float:
	return _lid_deg


## Where the padlock hangs (world): the blows must be aimed at it.
func lock_point() -> Vector3:
	return _lock.global_position if _lock != null else _centre


## Unlocks the padlock with grandpa's key: clicks open, drops to the floor, and lets the lid be lifted.
func unlock_with_key() -> bool:
	if lock_off or is_open:
		return false
	if mirror:
		net_out.emit(&"unlock", [], 0)
		return true
	net_out.emit(&"unlocked", [], 0)
	return _unlock()


func _unlock() -> bool:
	lock_off = true
	progress = 0.5
	_jolt = 0.65
	_drop_t = 0.0
	if _lock != null:
		_drop_from = _lock.transform
	if _unlock_sound != null and _unlock_sound.stream != null:
		_unlock_sound.pitch_scale = randf_range(0.96, 1.04)
		_unlock_sound.play()
		sounds_played[&"unlock"] = int(sounds_played.get(&"unlock", 0)) + 1
	lock_broke.emit()
	return true


## The lid is taken hold of (the lock must be off). From now on `lift_by` raises it until `end_lift`.
func begin_lift() -> bool:
	if not lock_off or is_open or _lifter != 0:
		return false
	_fill_once()
	lifting = true
	_lift_sent = -1.0
	_send_left = 0.0
	return true


func _fill_once() -> void:
	if not _filled:
		_filled = true
		_fill()


## The hand goes up by `pixels` of the mouse (down when negative): the lid follows. Past `LIFT_OPEN_AT` it
## swings open by itself. True at the moment it does.
func lift_by(pixels: float) -> bool:
	if not lifting or is_open:
		return false
	_lift = clampf(_lift + pixels * LIFT_PER_PIXEL, 0.0, 1.0)
	progress = 0.5 + 0.5 * _lift
	if absf(pixels) > 0.5:
		_creak()
	if _lift < LIFT_OPEN_AT:
		return false
	if mirror:
		_lift = LIFT_OPEN_AT          # high enough: the host lets it swing open
		return false
	net_out.emit(&"opened", [], 0)
	return _open()


func _creak() -> void:
	if not _pry_sound.playing:
		_pry_sound.pitch_scale = randf_range(0.92, 1.05)
		_pry_sound.play()
		sounds_played[&"pry"] = int(sounds_played.get(&"pry", 0)) + 1


func _open() -> bool:
	_fill_once()
	lifting = false
	_lifter = 0
	is_open = true
	gun_there = true
	progress = 1.0
	_open_from = _lid_deg
	_open_t = 0.0
	_pry_sound.stop()
	_lid_sound.play()
	sounds_played[&"lid"] = int(sounds_played.get(&"lid", 0)) + 1
	opened.emit()
	return true


## The lid is let go: it falls shut again unless it is already open.
func end_lift() -> void:
	if lifting:
		net_out.emit(&"let_go", [], 0)
	lifting = false


# --------------------------------------------------------------------------------------------
# The same crate on every computer
# --------------------------------------------------------------------------------------------

## What came from the other side (multiplayer contract).
func net_in(what: StringName, args: Array, from: int) -> void:
	match what:
		&"unlock":
			if not mirror:
				unlock_with_key()
		&"unlocked":
			if not lock_off:
				_unlock()
		&"lid":
			_lid_held_by(from, float(args[0]))
		&"let_go":
			if _lifter == from:
				_lifter = 0
				if not mirror:
					net_out.emit(&"let_go", [], from)
		&"opened":
			if not is_open:
				_open()
		&"taken":
			# There lie two: the one another player took is not the one kept for this one.
			if _second_gun != null:
				_second_gun.visible = false
			if not mirror:
				net_out.emit(&"taken", [], from)


## The lid stands at `height` in a hand on another computer.
func _lid_held_by(who: int, height: float) -> void:
	if is_open or (not mirror and (not lock_off or lifting or (_lifter != 0 and _lifter != who))):
		return          # the one who holds it already keeps it: that hand hears of it with the next height
	if lifting:
		end_lift()          # the host gave it to somebody else
	_fill_once()
	_lifter = who
	_lifter_left = LIFTER_LOST_SEC
	_lift_to = clampf(height, 0.0, 1.0)
	if not mirror and _lift_to >= LIFT_OPEN_AT - 0.001:
		net_out.emit(&"opened", [], 0)
		_open()


## Sends the height of the lid while a hand holds it, and lets it follow a hand elsewhere.
func _tick_shared_lid(delta: float) -> void:
	if _lifter != 0:
		_lifter_left -= delta
		if absf(_lift_to - _lift) > 0.004:
			_creak()
		_lift = move_toward(_lift, _lift_to, delta * LIFT_FOLLOW)
		progress = 0.5 + 0.5 * _lift
		if _lifter_left <= 0.0:
			_lifter = 0
			if not mirror:
				net_out.emit(&"let_go", [], 0)
	if not lifting and (mirror or _lifter == 0):
		return
	_send_left -= delta
	var height: float = _lift if lifting else _lift_to
	if _send_left > 0.0 and (is_equal_approx(height, _lift_sent) or _send_left > LIFT_ALIVE_SEC - LIFT_SEND_SEC):
		return
	_send_left = LIFT_ALIVE_SEC
	_lift_sent = height
	net_out.emit(&"lid", [height], _lifter)


## The player takes a pistol out: where it lay (world), so the hand can come from there.
func take_gun() -> Transform3D:
	if not gun_there or _gun == null:
		return Transform3D.IDENTITY
	gun_there = false
	var from: Transform3D = _gun.global_transform
	_gun.visible = false
	net_out.emit(&"taken", [], 0)
	gun_taken.emit()
	return from


## Where to look to take the pistol (for the test and the hint).
func gun_point() -> Vector3:
	return _gun.global_position if _gun != null else _centre


## Hides the second pistol, magazines and torch when the friends arm up for the evening fight.
func take_friends_gear() -> void:
	if _second_gun != null:
		_second_gun.visible = false
	if _torch_item != null:
		_torch_item.visible = false
	for mag: Node3D in _mags:
		if mag != null:
			mag.visible = false


func _process(delta: float) -> void:
	if _lid == null:
		return
	_time += delta
	_jolt = maxf(_jolt - delta * 5.0, 0.0)
	_tick_lock(delta)
	if not is_open and (lifting or _lifter != 0):
		_tick_shared_lid(delta)
	if not lifting and _lifter == 0 and not is_open and _lift > 0.0:
		# Let go: the lid falls shut, with a thud when it had been up a good way.
		var was: float = _lift
		_lift = maxf(_lift - delta * LID_FALL_PER_SEC, 0.0)
		if _lift <= 0.0 and was > 0.0 and _dropped_from > 0.12:
			_miss_sound.pitch_scale = 0.75
			_miss_sound.play()
		if _lift <= 0.0:
			_dropped_from = 0.0
			_pry_sound.stop()
		progress = 0.5 + 0.5 * _lift
	elif lifting or _lifter != 0:
		_dropped_from = maxf(_dropped_from, _lift)
	var angle: float = 0.0
	if _open_t >= 0.0:
		_open_t = minf(_open_t + delta / OPEN_SEC, 1.0)
		# Thrown open: past the end and back, once.
		var t: float = _open_t
		angle = lerpf(_open_from, OPEN_DEG, 1.0 - pow(1.0 - t, 3.0)) + sin(t * PI) * 5.0 * (1.0 - t)
	elif _lift > 0.0:
		angle = OPEN_DEG * _lift
	elif _jolt > 0.0:
		# A blow on the lock rattles the lid.
		angle = absf(sin(_time * 38.0)) * JOLT_DEG * _jolt
	if is_equal_approx(angle, _lid_deg):
		return
	_lid_deg = angle
	_lid.transform = _lid_rest * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(angle) * _lid_sign), Vector3.ZERO)


## The padlock: knocked askew by each blow, and after the last one it drops to the floor and lies there.
func _tick_lock(delta: float) -> void:
	if _lock == null:
		return
	if _drop_t >= 0.0:
		if _drop_t >= 1.0:
			return
		_drop_t = minf(_drop_t + delta / LOCK_DROP_SEC, 1.0)
		var fall: float = _drop_t * _drop_t
		var down: float = _lock_floor_drop * fall
		_lock.transform = Transform3D(_drop_from.basis * Basis(Vector3.RIGHT, 1.4 * _drop_t) * Basis(Vector3.FORWARD, 0.9 * _drop_t),
				_drop_from.origin + Vector3.DOWN * down + _out_local * 0.16 * _drop_t)
		if _drop_t >= 1.0:
			_drop_sound.play()
		return
	_lock_swing = maxf(_lock_swing - delta * 3.0, 0.0)
	var askew: float = sin(_time * 24.0) * 0.35 * _lock_swing
	_lock.transform = Transform3D(_lock_rest.basis * Basis(Vector3.FORWARD, askew), _lock_rest.origin)


## The crate's model carries a small padlock of its own (blender/scripts/room_engine/props.py, `_crate`), which
## cannot fall off: every surface of the model that lies wholly round `at` is made unseen, so that the one lock
## on the crate is the one that is knocked off. How many surfaces went.
func _hide_model_lock(crate: Node3D, at: Vector3) -> int:
	if crate == null:
		return 0
	var unseen: StandardMaterial3D = StandardMaterial3D.new()
	unseen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	unseen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	unseen.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	var hidden: int = 0
	for node: Node in crate.find_children("*", "MeshInstance3D", true, false):
		var visual: MeshInstance3D = node as MeshInstance3D
		if visual.mesh == null:
			continue
		for surface: int in range(visual.mesh.get_surface_count()):
			var vertices: PackedVector3Array = visual.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var all_near: bool = not vertices.is_empty()
			for vertex: Vector3 in vertices:
				if (visual.global_transform * vertex).distance_to(at) > MODEL_LOCK_REACH:
					all_near = false
					break
			if all_near:
				visual.set_surface_override_material(surface, unseen)
				hidden += 1
	return hidden


## The padlock on the crate's front (the side away from the lid's hinges), hanging in the model's staple: a body
## and a shackle, and the sparks a blow strikes from it.
func _build_lock(room: ClubhouseRoom) -> void:
	var hinge: Vector3 = _lid.global_position
	var out: Vector3 = Vector3(_centre.x - hinge.x, 0.0, _centre.z - hinge.z)
	if out.length() < 0.01:
		out = _frame.z
	out = out.normalized()
	# The crate's box is the lid's, which stands `LID_OVER` over the body's front; the lid's hinges lie at the
	# body's top. The lock hangs in the staple the model has there, where the model's own padlock was.
	var reach: float = absf(out.dot(_frame.x)) * _size.x * 0.5 + absf(out.dot(_frame.z)) * _size.z * 0.5 - LID_OVER
	_lock = Node3D.new()
	_lock.name = "Padlock"
	add_child(_lock)
	_lock.global_transform = Transform3D(Basis.looking_at(-out, Vector3.UP),
			Vector3(_centre.x, _lid.global_position.y - 0.055, _centre.z) + out * (reach + 0.02))
	model_lock_hidden = _hide_model_lock(room.fixture("crate"), _lock.global_position)
	_lock_rest = _lock.transform
	_out_local = global_transform.basis.inverse() * out
	_lock_floor_drop = maxf(_lock.global_position.y - (_centre.y - _size.y * 0.5) - 0.03, 0.0)
	var steel: StandardMaterial3D = StandardMaterial3D.new()
	steel.albedo_color = Color(0.34, 0.35, 0.38)
	steel.metallic = 0.25
	steel.roughness = 0.5
	var brass: StandardMaterial3D = StandardMaterial3D.new()
	brass.albedo_color = Color(0.72, 0.56, 0.22)
	brass.metallic = 0.25
	brass.roughness = 0.45
	brass.emission_enabled = true
	brass.emission = Color(0.72, 0.56, 0.22)
	brass.emission_energy_multiplier = 0.2
	var body: MeshInstance3D = MeshInstance3D.new()
	var body_mesh: BoxMesh = BoxMesh.new()
	body_mesh.size = Vector3(0.062, 0.054, 0.024)
	body_mesh.material = brass
	body.mesh = body_mesh
	body.position = Vector3(0.0, -0.03, 0.0)
	_lock.add_child(body)
	var shackle: MeshInstance3D = MeshInstance3D.new()
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = 0.013
	ring.outer_radius = 0.022
	ring.material = steel
	shackle.mesh = ring
	shackle.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	shackle.position = Vector3(0.0, 0.008, 0.0)
	_lock.add_child(shackle)


## What lies in the crate, on its floor.
func _fill() -> void:
	_contents = Node3D.new()
	_contents.name = "Contents"
	add_child(_contents)
	var floor_y: float = -_size.y * 0.5 + 0.105
	_gun = _pistol()
	_place(_gun, Vector3(-0.17, floor_y + 0.016, 0.03), -24.0)
	_second_gun = _pistol()
	_place(_second_gun, Vector3(0.10, floor_y + 0.016, -0.05), 18.0)
	_mags.clear()
	for index: int in range(2):
		var mag: MeshInstance3D = FinalePistol.make_item("Item_GunMag")
		_place(mag, Vector3(0.27 + 0.045 * float(index), floor_y + 0.012, 0.07 - 0.03 * float(index)), 62.0 + 30.0 * float(index))
		_mags.append(mag)
	_torch_item = FinalePistol.make_item("Item_Torch")
	_contents.add_child(_torch_item)
	_torch_item.transform = Transform3D(_frame * Basis(Vector3.UP, deg_to_rad(74.0)), _frame * Vector3(-0.33, floor_y + 0.02, -0.07))


func _pistol() -> Node3D:
	var gun: Node3D = Node3D.new()
	gun.name = "Pistol"
	for part: String in ["Item_GunFrame", "Item_GunSlide", "Item_GunMag"]:
		gun.add_child(FinalePistol.make_item(part))
	return gun


## Lays an item on its side at `local` (the crate's own axes), turned `yaw_deg` round the upright.
func _place(item: Node3D, local: Vector3, yaw_deg: float) -> void:
	_contents.add_child(item)
	item.transform = Transform3D(_frame * Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3.BACK, PI * 0.5), _frame * local)


func _speaker(paths: PackedStringArray, volume_db: float) -> AudioStreamPlayer3D:
	var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	for path: String in paths:
		if ResourceLoader.exists(path):
			player.stream = load(path) as AudioStream
			break
	player.unit_size = 3.0
	player.max_distance = 20.0
	player.volume_db = volume_db
	add_child(player)
	return player
