class_name LookDevCamera
extends Camera3D
## Orbitální LookDev kamera pro kontrolu 3D postav v testovací scéně.
## Ovládání:
##   1 - Pohled hráče přes stůl (referenční kompozice)
##   2 - Detail obličeje (Face Close-up)
##   3 - 3/4 celá postava (Full Body)
##   Pravé tlačítko myši (držet + pohyb) - Plynulé otáčení kolem postavy
##   Kolečko myši - Zoom

signal preset_changed(preset: CameraPreset)

enum CameraPreset {
	TABLE_PLAYER = 1,
	FACE_CLOSEUP = 2,
	FULL_BODY_THREE_QUARTER = 3,
}

@export_group("Orbit Controls")
@export var orbit_sensitivity: float = 0.28
@export var zoom_step: float = 0.22
@export var min_distance: float = 0.55
@export var max_distance: float = 5.5
@export var min_pitch_deg: float = -12.0
@export var max_pitch_deg: float = 65.0
@export var smoothing_speed: float = 10.0

@export_group("Preset 1 - Player Across Table")
@export var preset_table_target: Vector3 = Vector3(0.0, 1.02, 0.0)
@export var preset_table_yaw_deg: float = 0.0
@export var preset_table_pitch_deg: float = 11.5
@export var preset_table_distance: float = 2.25

@export_group("Preset 2 - Face Close-up")
@export var preset_face_target: Vector3 = Vector3(0.0, 1.38, 0.0)
@export var preset_face_yaw_deg: float = 0.0
@export var preset_face_pitch_deg: float = 2.0
@export var preset_face_distance: float = 0.95

@export_group("Preset 3 - 3/4 Full Body")
@export var preset_body_target: Vector3 = Vector3(0.0, 0.86, 0.0)
@export var preset_body_yaw_deg: float = 34.0
@export var preset_body_pitch_deg: float = 10.0
@export var preset_body_distance: float = 2.85

var _target_focus: Vector3 = Vector3.ZERO
var _current_focus: Vector3 = Vector3.ZERO
var _target_yaw_deg: float = 0.0
var _current_yaw_deg: float = 0.0
var _target_pitch_deg: float = 11.5
var _current_pitch_deg: float = 11.5
var _target_distance: float = 2.25
var _current_distance: float = 2.25
var _is_orbiting: bool = false


func _ready() -> void:
	apply_preset(CameraPreset.TABLE_PLAYER, true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.pressed and not key_event.echo:
			match key_event.keycode:
				KEY_1, KEY_KP_1:
					apply_preset(CameraPreset.TABLE_PLAYER, false)
				KEY_2, KEY_KP_2:
					apply_preset(CameraPreset.FACE_CLOSEUP, false)
				KEY_3, KEY_KP_3:
					apply_preset(CameraPreset.FULL_BODY_THREE_QUARTER, false)
	elif event is InputEventMouseButton:
		var mouse_btn: InputEventMouseButton = event
		var over_ui: bool = get_viewport().gui_get_hovered_control() != null
		if mouse_btn.button_index == MOUSE_BUTTON_RIGHT:
			if mouse_btn.pressed:
				if not over_ui:
					_is_orbiting = true
			else:
				_is_orbiting = false
		elif mouse_btn.pressed and not over_ui and mouse_btn.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_distance = clampf(_target_distance - zoom_step, min_distance, max_distance)
		elif mouse_btn.pressed and not over_ui and mouse_btn.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_distance = clampf(_target_distance + zoom_step, min_distance, max_distance)
	elif event is InputEventMouseMotion and _is_orbiting:
		var motion: InputEventMouseMotion = event
		_target_yaw_deg -= motion.relative.x * orbit_sensitivity
		_target_pitch_deg = clampf(
			_target_pitch_deg + motion.relative.y * orbit_sensitivity,
			min_pitch_deg,
			max_pitch_deg
		)


func _process(delta: float) -> void:
	var weight: float = 1.0 - exp(-smoothing_speed * delta)
	_current_focus = _current_focus.lerp(_target_focus, weight)
	_current_yaw_deg = lerpf(_current_yaw_deg, _target_yaw_deg, weight)
	_current_pitch_deg = lerpf(_current_pitch_deg, _target_pitch_deg, weight)
	_current_distance = lerpf(_current_distance, _target_distance, weight)
	_update_camera_transform()


func apply_preset(preset: CameraPreset, instant: bool = false) -> void:
	match preset:
		CameraPreset.TABLE_PLAYER:
			_target_focus = preset_table_target
			_target_yaw_deg = preset_table_yaw_deg
			_target_pitch_deg = preset_table_pitch_deg
			_target_distance = preset_table_distance
		CameraPreset.FACE_CLOSEUP:
			_target_focus = preset_face_target
			_target_yaw_deg = preset_face_yaw_deg
			_target_pitch_deg = preset_face_pitch_deg
			_target_distance = preset_face_distance
		CameraPreset.FULL_BODY_THREE_QUARTER:
			_target_focus = preset_body_target
			_target_yaw_deg = preset_body_yaw_deg
			_target_pitch_deg = preset_body_pitch_deg
			_target_distance = preset_body_distance

	if instant:
		_current_focus = _target_focus
		_current_yaw_deg = _target_yaw_deg
		_current_pitch_deg = _target_pitch_deg
		_current_distance = _target_distance
		_update_camera_transform()

	preset_changed.emit(preset)


func _update_camera_transform() -> void:
	var yaw_rad: float = deg_to_rad(_current_yaw_deg)
	var pitch_rad: float = deg_to_rad(_current_pitch_deg)
	var horizontal_distance: float = _current_distance * cos(pitch_rad)
	var offset: Vector3 = Vector3(
		sin(yaw_rad) * horizontal_distance,
		sin(pitch_rad) * _current_distance,
		cos(yaw_rad) * horizontal_distance
	)
	var desired_position: Vector3 = _current_focus + offset
	if is_inside_tree():
		look_at_from_position(desired_position, _current_focus, Vector3.UP)
	else:
		transform = Transform3D(Basis.IDENTITY, desired_position).looking_at(_current_focus, Vector3.UP)
