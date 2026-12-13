class_name NightCrate
extends Node3D
## Grandpa's crate on the night the evening turns (plan_konec_vecera, step K4): pried open with the crowbar by
## holding the key (the lid creaks up a little, then gives), and what lies in it: two pistols, two magazines and a
## torch. The player takes one pistol; the rest waits for the friends.

signal opened
signal gun_taken

const TEXT_PRY: String = "Drž: vypáčit"
const INFO_CROWBAR: String = "Chce to páčidlo"
const TEXT_TAKE: String = "Vzít pistoli"
## Seconds of holding that open it, and how fast a let-go lid sinks back (share per second).
const PRY_SEC: float = 2.4
const RELAX_PER_SEC: float = 0.9
## The lid while it is pried (degrees at full progress, and its shake) and thrown open (it leans on the wall).
const PRY_DEG: float = 9.0
const SHAKE_DEG: float = 1.3
const OPEN_DEG: float = 74.0
const OPEN_SEC: float = 0.45
const SOUND_DIR: String = "res://assets/sounds/police/"
const PRY_SOUNDS: PackedStringArray = ["res://assets/sounds/police/crate_pry.ogg", "res://assets/sounds/lid_open.wav"]
const LID_SOUNDS: PackedStringArray = ["res://assets/sounds/police/crate_lid.ogg", "res://assets/sounds/lid_close.wav"]

## 0..1 while it is pried.
var progress: float = 0.0
var is_open: bool = false
var gun_there: bool = false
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
var _pry_sound: AudioStreamPlayer3D = null
var _lid_sound: AudioStreamPlayer3D = null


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
	return true


func centre() -> Vector3:
	return _centre


## The lid's angle now, degrees.
func lid_deg() -> float:
	return _lid_deg


## The key is held on the crate with the crowbar in the hand. True at the moment it gives.
func pry(delta: float) -> bool:
	if is_open:
		return false
	if not _pry_sound.playing:
		_pry_sound.pitch_scale = randf_range(0.92, 1.05)
		_pry_sound.play()
		sounds_played[&"pry"] = int(sounds_played.get(&"pry", 0)) + 1
	progress = minf(progress + delta / PRY_SEC, 1.0)
	if progress < 1.0:
		return false
	is_open = true
	gun_there = true
	_open_t = 0.0
	_pry_sound.stop()
	_lid_sound.play()
	sounds_played[&"lid"] = int(sounds_played.get(&"lid", 0)) + 1
	_fill()
	opened.emit()
	return true


## The key was let go: the lid sinks back.
func relax(delta: float) -> void:
	if is_open or progress <= 0.0:
		return
	progress = maxf(progress - delta * RELAX_PER_SEC, 0.0)
	if _pry_sound.playing:
		_pry_sound.stop()


## The player takes a pistol out: where it lay (world), so the hand can come from there.
func take_gun() -> Transform3D:
	if not gun_there or _gun == null:
		return Transform3D.IDENTITY
	gun_there = false
	var from: Transform3D = _gun.global_transform
	_gun.visible = false
	gun_taken.emit()
	return from


## Where to look to take the pistol (for the test and the hint).
func gun_point() -> Vector3:
	return _gun.global_position if _gun != null else _centre


func _process(delta: float) -> void:
	if _lid == null:
		return
	_time += delta
	var angle: float = 0.0
	if _open_t >= 0.0:
		_open_t = minf(_open_t + delta / OPEN_SEC, 1.0)
		# Thrown open: past the end and back, once.
		var t: float = _open_t
		angle = lerpf(PRY_DEG, OPEN_DEG, 1.0 - pow(1.0 - t, 3.0)) + sin(t * PI) * 5.0 * (1.0 - t)
	elif progress > 0.0:
		angle = PRY_DEG * smoothstep(0.0, 1.0, progress) + sin(_time * 31.0) * SHAKE_DEG * progress
	if is_equal_approx(angle, _lid_deg):
		return
	_lid_deg = angle
	_lid.transform = _lid_rest * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(angle) * _lid_sign), Vector3.ZERO)


## What lies in the crate, on its floor.
func _fill() -> void:
	_contents = Node3D.new()
	_contents.name = "Contents"
	add_child(_contents)
	var floor_y: float = -_size.y * 0.5 + 0.105
	_gun = _pistol()
	_place(_gun, Vector3(-0.17, floor_y + 0.016, 0.03), -24.0)
	_place(_pistol(), Vector3(0.10, floor_y + 0.016, -0.05), 18.0)
	for index: int in range(2):
		var mag: MeshInstance3D = FinalePistol.make_item("Item_GunMag")
		_place(mag, Vector3(0.27 + 0.045 * float(index), floor_y + 0.012, 0.07 - 0.03 * float(index)), 62.0 + 30.0 * float(index))
	var torch: MeshInstance3D = FinalePistol.make_item("Item_Torch")
	_contents.add_child(torch)
	torch.transform = Transform3D(_frame * Basis(Vector3.UP, deg_to_rad(74.0)), _frame * Vector3(-0.33, floor_y + 0.02, -0.07))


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
