class_name PhoneCarry
extends Node
## Takes the phone out of the pocket into the right hand in front of the eyes, and puts it back:
## the phone (`PhoneDevice`), the hand (`CharacterPhoneHold`) and the view (the player's focus mode).
## The game decides when the phone may come out and routes the keys and the mouse here while `is_up()`.

## A message came while the phone was in the pocket.
signal notified(sender: String, words: String)
## The camera mode started or ended: Foťák open with the phone up, the player walks and aims with it.
signal aiming_changed(on: bool)

const RAISE_SEC: float = 0.4
const LOWER_SEC: float = 0.3
## The share of the view's height that the screen takes (the field of view follows from the distance).
const SCREEN_SHARE: float = 0.68
## Where the phone is wanted, from the eyes: right, up and ahead in the body's own turn (metres).
## It comes nearer when the arm would not reach that far.
const HOLD_OFFSET: Vector3 = Vector3(0.04, -0.10, 0.26)
## How far from the shoulder the wrist may go, as a share of the arm's length (a little bent).
const REACH_SHARE: float = 0.9
## Where the phone waits in the pocket, from the feet (its sounds come from there).
const POCKET: Vector3 = Vector3(0.14, 0.9, 0.0)
## Camera mode: where the phone is held, from the eyes in the view's own axes (right, up, back), so its
## lens looks where the eyes look; and how long the view takes to go to the eyes and back to the phone.
const CAMERA_HOLD: Vector3 = Vector3(0.0, -0.032, -0.29)
const AIM_SEC: float = 0.3

var device: PhoneDevice = null
var holder: PlayerController = null

var _amount: float = 0.0          # 0 = in the pocket, 1 = up in front of the eyes
var _wanted: float = 0.0
var _goal: Transform3D = Transform3D.IDENTITY
var _view: Transform3D = Transform3D.IDENTITY
var _fov: float = 45.0
var _last_pixel: Vector2 = Vector2(-1.0, -1.0)
var _aiming: bool = false
var _was_first_person: bool = true


## Builds the phone in `world_parent` (a node of the 3D world); call once `holder` is in the tree.
## `content`: the message threads (as `MessageThreads.setup` takes them); empty = `messages.json`.
func setup(owner_player: PlayerController, world_parent: Node, names: Dictionary[String, String], data_dir: String,
		content: Dictionary = {}) -> void:
	holder = owner_player
	device = PhoneDevice.new()
	device.name = "Phone"
	device.visible = false
	world_parent.add_child(device)
	device.setup(names, data_dir, content)
	device.set_awake(false)
	device.os.notified.connect(_on_notified)
	device.os.app_changed.connect(_on_app_changed)
	_park()


## True from Tab until the phone is put away again (also while it is still coming up).
func is_up() -> bool:
	return _wanted > 0.5


## True when the phone is all the way up and takes the mouse.
func is_ready() -> bool:
	return _wanted > 0.5 and _amount >= 1.0


## Out of the pocket: the hand brings the phone up, the view goes to its screen.
func raise() -> void:
	if is_up():
		return
	_aim()
	_wanted = 1.0
	device.visible = true
	device.set_awake(true)
	holder.enter_focus(_view, _fov, RAISE_SEC * (1.0 - _amount))


## Back into the pocket: the view goes back to the eyes, the hand takes the phone down.
func lower() -> void:
	if not is_up():
		return
	_wanted = 0.0
	_last_pixel = Vector2(-1.0, -1.0)
	if _aiming:
		device.os.go_home()             # the camera mode ends with Foťák
	holder.leave_focus(LOWER_SEC * _amount)


## True while Foťák is open with the phone up: the view is the eyes' own, the player walks and turns,
## and the phone stays before the eyes with its lens where they look.
func is_aiming() -> bool:
	return _aiming


## Takes a photo in the camera mode: its file, or "" when none was taken.
func shoot() -> String:
	var camera: CameraApp = device.os.app(&"camera") as CameraApp
	if not _aiming or camera == null:
		return ""
	return camera.take_photo()


## Zooms the lens in the camera mode (positive steps zoom in).
func zoom(steps: int) -> void:
	var camera: CameraApp = device.os.app(&"camera") as CameraApp
	if _aiming and camera != null:
		camera.zoom_by(steps)


## Where the phone is held and the view on it (fixed while it is up).
func goal() -> Transform3D:
	return _goal


func view() -> Transform3D:
	return _view


func fov() -> float:
	return _fov


## The screen pixel under a point of the 3D view (the world viewport's pixels), or (-1, -1).
func pixel_at(view_point: Vector2) -> Vector2:
	var camera: Camera3D = holder.active_camera()
	return device.pixel_of(camera.project_ray_origin(view_point), camera.project_ray_normal(view_point))


## A mouse event at a point of the 3D view goes to the screen; true when it landed on the screen.
## A release off the screen still goes where the press was, so a press or a drag always ends.
func mouse(event: InputEventMouse, view_point: Vector2) -> bool:
	if not is_ready():
		return false
	var pixel: Vector2 = pixel_at(view_point)
	if pixel.x < 0.0:
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed and _last_pixel.x >= 0.0:
			device.push(event, _last_pixel)
		return false
	_last_pixel = pixel
	device.push(event, pixel)
	return true


## A key while the phone is up; true when the phone used it.
func key(keycode: Key) -> bool:
	return is_ready() and device.os.key(keycode)


## A keyboard event while the phone is up; true when the phone used it as typing (then it is nothing
## else: no shortcut, no `key()`). Hand it echoes and releases too; releases are never used.
func type_key(event: InputEventKey) -> bool:
	return is_ready() and device.os.type_key(event)


func _ready() -> void:
	# Run after PlayerController and animations so aiming phone + lens never lag by a frame while walking.
	process_priority = 50


func _process(delta: float) -> void:
	if device == null:
		return
	if _aiming and _amount >= 1.0:
		_follow_view()
	device.tick(delta)
	if _amount == _wanted:
		if _amount <= 0.0:
			_park()
		return
	var seconds: float = RAISE_SEC if _wanted > _amount else LOWER_SEC
	_amount = move_toward(_amount, _wanted, delta / seconds)
	_place()
	if _amount <= 0.0:
		var hold: CharacterPhoneHold = _hold()
		if hold != null:
			hold.drop()
		device.visible = false
		device.set_awake(false)
		_park()


## The hand and the phone on their way: in the relaxed hand at first, at `_goal` at the end.
func _place() -> void:
	var hold: CharacterPhoneHold = _hold()
	if hold == null:
		var pocket: Transform3D = Transform3D(_goal.basis, holder.global_transform * POCKET)
		device.global_transform = pocket.interpolate_with(_goal, smoothstep(0.0, 1.0, _amount))
		return
	hold.card = device
	hold.goal = _goal
	hold.weight = _amount
	hold.attach = 1.0 - smoothstep(0.8, 1.0, _amount)


## The phone in front of the body (where the body faces, also on a chair), its screen to the eyes,
## no farther than the arm reaches; the view looks at the screen from the eyes.
func _aim() -> void:
	holder.reset_body_offset()
	var eye: Vector3 = holder.eye_position()
	var ahead: Vector3 = -holder.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized() if ahead.length() > 0.001 else Vector3.FORWARD
	var right: Vector3 = ahead.cross(Vector3.UP).normalized()
	var point: Vector3 = eye + right * HOLD_OFFSET.x + Vector3.UP * HOLD_OFFSET.y + ahead * HOLD_OFFSET.z
	var hold: CharacterPhoneHold = _hold()
	if hold != null and hold.arm_length() > 0.0:
		var shoulder: Vector3 = hold.shoulder_world()
		var reach: float = hold.arm_length() * REACH_SHARE
		for _pass: int in range(4):
			var wrist: Vector3 = (_facing(point, eye) * hold.socket().affine_inverse()).origin
			var over: float = shoulder.distance_to(wrist) - reach
			if over <= 0.001:
				break
			point += (shoulder - wrist).normalized() * over
	_goal = _facing(point, eye)
	var middle: Vector3 = _goal * Vector3(0.0, 0.0, PhoneDevice.SIZE.z * 0.5)
	_view = Transform3D(Basis.looking_at(middle - eye, Vector3.UP), eye)
	var half_height: float = PhoneDevice.SCREEN_SIZE.y / SCREEN_SHARE * 0.5
	_fov = clampf(rad_to_deg(2.0 * atan(half_height / eye.distance_to(middle))), 30.0, 75.0)


## The phone at `point` with its screen turned to `eye`, its top up.
static func _facing(point: Vector3, eye: Vector3) -> Transform3D:
	var facing: Vector3 = (eye - point).normalized()
	var side: Vector3 = Vector3.UP.cross(facing).normalized()
	return Transform3D(Basis(side, facing.cross(side), facing), point)


## Camera mode: the phone rigidly anchored before the eyes where the view looks (no shoulder-bob yanking
## while walking, and applied before `device.tick()` so the rear camera lens never lags by a frame).
func _follow_view() -> void:
	var turn: Basis = Basis.looking_at(holder.view_direction(), Vector3.UP)
	_goal = Transform3D(turn, holder.eye_position() + turn * CAMERA_HOLD)
	device.global_transform = _goal
	var hold: CharacterPhoneHold = _hold()
	if hold != null:
		hold.attach = 0.0
		hold.goal = _goal


## The phone at `xform`, moved towards the shoulder until the wrist is within the arm's reach.
func _within_reach(xform: Transform3D) -> Transform3D:
	var hold: CharacterPhoneHold = _hold()
	if hold == null or hold.arm_length() <= 0.0:
		return xform
	var shoulder: Vector3 = hold.shoulder_world()
	var reach: float = hold.arm_length() * REACH_SHARE
	var out: Transform3D = xform
	for _pass: int in range(4):
		var wrist: Vector3 = (out * hold.socket().affine_inverse()).origin
		var over: float = shoulder.distance_to(wrist) - reach
		if over <= 0.001:
			break
		out.origin += (shoulder - wrist).normalized() * over
	return out


## Foťák came on the screen with the phone up: the camera mode starts; another app (or the home
## screen) ends it.
func _on_app_changed(app_id: StringName) -> void:
	if app_id == &"camera" and is_up():
		_start_aiming()
	elif _aiming:
		_stop_aiming()


## The view leaves the phone for the eyes (always the first person: the screen is what aims).
func _start_aiming() -> void:
	if _aiming:
		return
	_aiming = true
	_was_first_person = holder.is_first_person()
	holder.set_first_person(true)
	holder.leave_focus(AIM_SEC)
	aiming_changed.emit(true)


## Back to the phone in the hand (when it is still up), and to the view the player had.
func _stop_aiming() -> void:
	_aiming = false
	if is_up():
		_aim()
		holder.enter_focus(_view, _fov, AIM_SEC)
		var hold: CharacterPhoneHold = _hold()
		if hold != null:
			hold.goal = _goal
	holder.set_first_person(_was_first_person)
	aiming_changed.emit(false)


func _hold() -> CharacterPhoneHold:
	return holder.rig.phone_hold() if holder.rig != null else null


func _park() -> void:
	device.global_position = holder.global_transform * POCKET


func _on_notified(sender: String, words: String) -> void:
	device.play(&"phone_ding", -4.0)
	notified.emit(sender, words)
