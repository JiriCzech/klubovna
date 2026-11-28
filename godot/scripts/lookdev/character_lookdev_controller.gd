class_name CharacterLookDevController
extends Node3D
## Testovací LookDev orchestrátor a kompaktní klikací HUD pro scénu character_lookdev.tscn (F5).
## Všechna tlačítka mají focus_mode = FOCUS_NONE a pracují paralelně s klávesovými zkratkami:
##   1 / 2 / 3     - Kamerové presety (Stůl / Detail tváře / 3/4 celá postava)
##   Z / X / C     - Animace (Sit_Table / Idle_Stand / Walk_Loop)
##   4 / 5 / 6 / 7 - Výrazy (Neutral / Smile / Shock / Suspicious)
##   Space         - Ruční mrknutí (trigger_blink)
##   T             - Zapnout / vypnout Eye Tracking na kameru
##   R             - Přepnout CharacterAppearance preset (Šedá mikina <-> Oliváč)
##   G             - Pružný impuls pro otestování SpringBoneSimulator3D

const SEAT_CHAR_POS: Vector3 = Vector3(0.0, 0.0, 0.20)
const STAND_CHAR_POS: Vector3 = Vector3(-1.02, 0.0, 0.72)
const CHAIR_SEATED_POS: Vector3 = Vector3(0.0, 0.0, 0.16)
const CHAIR_PUSHED_BACK_POS: Vector3 = Vector3(0.0, 0.0, 0.04)

const SEATED_TABLE_FOCUS: Vector3 = Vector3(0.0, 0.82, 0.58)
const SEATED_FACE_FOCUS: Vector3 = Vector3(0.0, 1.13, 0.20)
const SEATED_BODY_FOCUS: Vector3 = Vector3(0.0, 0.72, 0.32)

const STANDING_TABLE_FOCUS: Vector3 = Vector3(-0.48, 0.88, 0.78)
const STANDING_FACE_FOCUS: Vector3 = Vector3(-1.02, 1.37, 0.72)
const STANDING_BODY_FOCUS: Vector3 = Vector3(-1.02, 0.84, 0.72)

@export var preset_default: CharacterAppearance
@export var preset_alt: CharacterAppearance

@onready var hero_rig: CharacterRig = $CharacterAnchor/HeroCharacter as CharacterRig
@onready var wooden_chair: Node3D = $EnvironmentPlaceholders/WoodenChair as Node3D
@onready var lookdev_cam: LookDevCamera = $LookDevCamera as LookDevCamera

@onready var btn_sit: Button = $LookDevHUD/HUDPanel/Margin/VBox/AnimRow/BtnSit as Button
@onready var btn_stand: Button = $LookDevHUD/HUDPanel/Margin/VBox/AnimRow/BtnStand as Button
@onready var btn_walk: Button = $LookDevHUD/HUDPanel/Margin/VBox/AnimRow/BtnWalk as Button

@onready var btn_neutral: Button = $LookDevHUD/HUDPanel/Margin/VBox/ExprRow/BtnNeutral as Button
@onready var btn_smile: Button = $LookDevHUD/HUDPanel/Margin/VBox/ExprRow/BtnSmile as Button
@onready var btn_shock: Button = $LookDevHUD/HUDPanel/Margin/VBox/ExprRow/BtnShock as Button
@onready var btn_suspicious: Button = $LookDevHUD/HUDPanel/Margin/VBox/ExprRow/BtnSuspicious as Button

@onready var btn_blink: Button = $LookDevHUD/HUDPanel/Margin/VBox/ActionRow/BtnBlink as Button
@onready var btn_eye_track: Button = $LookDevHUD/HUDPanel/Margin/VBox/ActionRow/BtnEyeTrack as Button
@onready var btn_jolt: Button = $LookDevHUD/HUDPanel/Margin/VBox/ActionRow/BtnJolt as Button
@onready var btn_preset: Button = $LookDevHUD/HUDPanel/Margin/VBox/ActionRow/BtnPreset as Button

@onready var btn_cam_table: Button = $LookDevHUD/HUDPanel/Margin/VBox/CamRow/BtnCamTable as Button
@onready var btn_cam_face: Button = $LookDevHUD/HUDPanel/Margin/VBox/CamRow/BtnCamFace as Button
@onready var btn_cam_body: Button = $LookDevHUD/HUDPanel/Margin/VBox/CamRow/BtnCamBody as Button

var _using_alt_preset: bool = false
var _target_char_pos: Vector3 = SEAT_CHAR_POS
var _target_chair_pos: Vector3 = CHAIR_SEATED_POS
var _active_cam_preset: LookDevCamera.CameraPreset = LookDevCamera.CameraPreset.TABLE_PLAYER


func _ready() -> void:
	if preset_default == null:
		preset_default = load("res://resources/characters/preset_grey_hoodie.tres") as CharacterAppearance
	if preset_alt == null:
		preset_alt = load("res://resources/characters/preset_test_olive.tres") as CharacterAppearance

	_wire_hud_buttons()

	if lookdev_cam != null:
		lookdev_cam.preset_changed.connect(_on_camera_preset_changed)

	if hero_rig != null:
		if preset_default != null:
			hero_rig.apply_appearance(preset_default)
		if lookdev_cam != null:
			hero_rig.set_eye_target(lookdev_cam)
			hero_rig.set_eye_tracking_enabled(true)
		_set_pose_mode(CharacterRig.ANIM_SIT_TABLE, true)

	_refresh_hud()


func _process(delta: float) -> void:
	var w: float = 1.0 - exp(-10.0 * delta)
	if hero_rig != null:
		hero_rig.position = hero_rig.position.lerp(_target_char_pos, w)
	if wooden_chair != null:
		wooden_chair.position = wooden_chair.position.lerp(_target_chair_pos, w)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event: InputEventKey = event
	if not key_event.pressed or key_event.echo:
		return
	if hero_rig == null:
		return

	match key_event.keycode:
		KEY_1, KEY_KP_1:
			_active_cam_preset = LookDevCamera.CameraPreset.TABLE_PLAYER
			_refresh_hud()
		KEY_2, KEY_KP_2:
			_active_cam_preset = LookDevCamera.CameraPreset.FACE_CLOSEUP
			_refresh_hud()
		KEY_3, KEY_KP_3:
			_active_cam_preset = LookDevCamera.CameraPreset.FULL_BODY_THREE_QUARTER
			_refresh_hud()
		KEY_Z:
			_set_pose_mode(CharacterRig.ANIM_SIT_TABLE, false)
		KEY_X:
			_set_pose_mode(CharacterRig.ANIM_IDLE_STAND, false)
		KEY_C:
			_set_pose_mode(CharacterRig.ANIM_WALK_LOOP, false)
		KEY_4, KEY_KP_4:
			_set_expression(CharacterRig.ExpressionState.NEUTRAL)
		KEY_5, KEY_KP_5:
			_set_expression(CharacterRig.ExpressionState.SMILE)
		KEY_6, KEY_KP_6:
			_set_expression(CharacterRig.ExpressionState.SHOCK)
		KEY_7, KEY_KP_7:
			_set_expression(CharacterRig.ExpressionState.SUSPICIOUS)
		KEY_SPACE:
			_trigger_blink()
		KEY_T:
			_toggle_eye_tracking()
		KEY_R:
			_toggle_preset()
		KEY_G:
			_trigger_jolt()


func _wire_hud_buttons() -> void:
	var all_buttons: Array[Button] = [
		btn_sit, btn_stand, btn_walk,
		btn_neutral, btn_smile, btn_shock, btn_suspicious,
		btn_blink, btn_eye_track, btn_jolt, btn_preset,
		btn_cam_table, btn_cam_face, btn_cam_body,
	]
	for b: Button in all_buttons:
		if b != null:
			b.focus_mode = Control.FOCUS_NONE

	if btn_sit != null:
		btn_sit.pressed.connect(func() -> void: _set_pose_mode(CharacterRig.ANIM_SIT_TABLE, false))
	if btn_stand != null:
		btn_stand.pressed.connect(func() -> void: _set_pose_mode(CharacterRig.ANIM_IDLE_STAND, false))
	if btn_walk != null:
		btn_walk.pressed.connect(func() -> void: _set_pose_mode(CharacterRig.ANIM_WALK_LOOP, false))

	if btn_neutral != null:
		btn_neutral.pressed.connect(func() -> void: _set_expression(CharacterRig.ExpressionState.NEUTRAL))
	if btn_smile != null:
		btn_smile.pressed.connect(func() -> void: _set_expression(CharacterRig.ExpressionState.SMILE))
	if btn_shock != null:
		btn_shock.pressed.connect(func() -> void: _set_expression(CharacterRig.ExpressionState.SHOCK))
	if btn_suspicious != null:
		btn_suspicious.pressed.connect(func() -> void: _set_expression(CharacterRig.ExpressionState.SUSPICIOUS))

	if btn_blink != null:
		btn_blink.pressed.connect(_trigger_blink)
	if btn_eye_track != null:
		btn_eye_track.pressed.connect(_toggle_eye_tracking)
	if btn_jolt != null:
		btn_jolt.pressed.connect(_trigger_jolt)
	if btn_preset != null:
		btn_preset.pressed.connect(_toggle_preset)

	if btn_cam_table != null:
		btn_cam_table.pressed.connect(func() -> void: _select_camera_preset(LookDevCamera.CameraPreset.TABLE_PLAYER))
	if btn_cam_face != null:
		btn_cam_face.pressed.connect(func() -> void: _select_camera_preset(LookDevCamera.CameraPreset.FACE_CLOSEUP))
	if btn_cam_body != null:
		btn_cam_body.pressed.connect(func() -> void: _select_camera_preset(LookDevCamera.CameraPreset.FULL_BODY_THREE_QUARTER))


func _on_camera_preset_changed(preset: LookDevCamera.CameraPreset) -> void:
	_active_cam_preset = preset
	_refresh_hud()


func _select_camera_preset(preset: LookDevCamera.CameraPreset) -> void:
	_active_cam_preset = preset
	if lookdev_cam != null:
		lookdev_cam.apply_preset(preset, false)
	_refresh_hud()


func _set_expression(state: CharacterRig.ExpressionState) -> void:
	if hero_rig == null:
		return
	hero_rig.set_expression(state)
	_refresh_hud()


func _trigger_blink() -> void:
	if hero_rig != null:
		hero_rig.trigger_blink()


func _toggle_eye_tracking() -> void:
	if hero_rig == null:
		return
	hero_rig.set_eye_tracking_enabled(not hero_rig.eye_tracking_enabled)
	_refresh_hud()


func _toggle_preset() -> void:
	if hero_rig == null:
		return
	_using_alt_preset = not _using_alt_preset
	var chosen: CharacterAppearance = preset_alt if _using_alt_preset else preset_default
	if chosen != null:
		hero_rig.apply_appearance(chosen)
	_refresh_hud()


func _trigger_jolt() -> void:
	if hero_rig != null:
		hero_rig.trigger_spring_impulse(1.15)


func _set_pose_mode(anim_name: StringName, instant: bool) -> void:
	if hero_rig == null:
		return
	var is_sitting: bool = (anim_name == CharacterRig.ANIM_SIT_TABLE)
	_target_char_pos = SEAT_CHAR_POS if is_sitting else STAND_CHAR_POS
	_target_chair_pos = CHAIR_SEATED_POS if is_sitting else CHAIR_PUSHED_BACK_POS

	if instant:
		hero_rig.position = _target_char_pos
		if wooden_chair != null:
			wooden_chair.position = _target_chair_pos

	hero_rig.play_anim(anim_name, 0.0 if instant else 0.25)

	if lookdev_cam != null:
		if is_sitting:
			lookdev_cam.preset_table_target = SEATED_TABLE_FOCUS
			lookdev_cam.preset_face_target = SEATED_FACE_FOCUS
			lookdev_cam.preset_body_target = SEATED_BODY_FOCUS
		else:
			lookdev_cam.preset_table_target = STANDING_TABLE_FOCUS
			lookdev_cam.preset_face_target = STANDING_FACE_FOCUS
			lookdev_cam.preset_body_target = STANDING_BODY_FOCUS
		lookdev_cam.apply_preset(_active_cam_preset, instant)

	_refresh_hud()


func _refresh_hud() -> void:
	if hero_rig == null:
		return

	var cur_anim: StringName = hero_rig.get_current_anim()
	if btn_sit != null:
		btn_sit.set_pressed_no_signal(cur_anim == CharacterRig.ANIM_SIT_TABLE)
	if btn_stand != null:
		btn_stand.set_pressed_no_signal(cur_anim == CharacterRig.ANIM_IDLE_STAND)
	if btn_walk != null:
		btn_walk.set_pressed_no_signal(cur_anim == CharacterRig.ANIM_WALK_LOOP)

	var cur_expr: CharacterRig.ExpressionState = hero_rig.get_expression()
	if btn_neutral != null:
		btn_neutral.set_pressed_no_signal(cur_expr == CharacterRig.ExpressionState.NEUTRAL)
	if btn_smile != null:
		btn_smile.set_pressed_no_signal(cur_expr == CharacterRig.ExpressionState.SMILE)
	if btn_shock != null:
		btn_shock.set_pressed_no_signal(cur_expr == CharacterRig.ExpressionState.SHOCK)
	if btn_suspicious != null:
		btn_suspicious.set_pressed_no_signal(cur_expr == CharacterRig.ExpressionState.SUSPICIOUS)

	if btn_eye_track != null:
		btn_eye_track.set_pressed_no_signal(hero_rig.eye_tracking_enabled)
		btn_eye_track.text = "Oči: ON" if hero_rig.eye_tracking_enabled else "Oči: OFF"

	if btn_preset != null:
		btn_preset.set_pressed_no_signal(_using_alt_preset)
		btn_preset.text = "Preset: Oliváč" if _using_alt_preset else "Preset: Šedá"

	if btn_cam_table != null:
		btn_cam_table.set_pressed_no_signal(_active_cam_preset == LookDevCamera.CameraPreset.TABLE_PLAYER)
	if btn_cam_face != null:
		btn_cam_face.set_pressed_no_signal(_active_cam_preset == LookDevCamera.CameraPreset.FACE_CLOSEUP)
	if btn_cam_body != null:
		btn_cam_body.set_pressed_no_signal(_active_cam_preset == LookDevCamera.CameraPreset.FULL_BODY_THREE_QUARTER)
