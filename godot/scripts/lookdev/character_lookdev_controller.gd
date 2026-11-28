class_name CharacterLookDevController
extends Node3D
## Testovací LookDev orchestrátor a minimalistický HUD pro scénu character_lookdev.tscn (F5).
## Ovládání (bez kolize s kamerovými presety 1-3 v LookDevCamera):
##   1 / 2 / 3   - Kamerové presety (Stůl / Detail tváře / 3/4 celá postava)
##   Z / X / C   - Animace (Sit_Table / Idle_Stand / Walk_Loop)
##   4 / 5 / 6 / 7 - Výrazy (Neutral / Smile / Shock / Suspicious)
##   Space       - Ruční mrknutí (trigger_blink)
##   T           - Zapnout / vypnout Eye Tracking na kameru
##   R           - Přepnout CharacterAppearance preset (Šedá mikina <-> Oliváč)
##   G           - Pružný impuls pro otestování SpringBoneSimulator3D

const SEAT_CHAR_POS: Vector3 = Vector3(0.0, 0.0, 0.20)
const STAND_CHAR_POS: Vector3 = Vector3(-1.02, 0.0, 0.72)
const CHAIR_SEATED_POS: Vector3 = Vector3(0.0, 0.0, 0.16)
const CHAIR_PUSHED_BACK_POS: Vector3 = Vector3(0.0, 0.0, 0.04)

const SEATED_TABLE_FOCUS: Vector3 = Vector3(0.0, 0.84, 0.58)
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
@onready var status_label: Label = $LookDevHUD/HUDPanel/Margin/VBox/StatusLabel as Label

var _using_alt_preset: bool = false
var _target_char_pos: Vector3 = SEAT_CHAR_POS
var _target_chair_pos: Vector3 = CHAIR_SEATED_POS
var _active_cam_preset: LookDevCamera.CameraPreset = LookDevCamera.CameraPreset.TABLE_PLAYER


func _ready() -> void:
	if preset_default == null:
		preset_default = load("res://resources/characters/preset_grey_hoodie.tres") as CharacterAppearance
	if preset_alt == null:
		preset_alt = load("res://resources/characters/preset_test_olive.tres") as CharacterAppearance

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
			hero_rig.set_expression(CharacterRig.ExpressionState.NEUTRAL)
			_refresh_hud()
		KEY_5, KEY_KP_5:
			hero_rig.set_expression(CharacterRig.ExpressionState.SMILE)
			_refresh_hud()
		KEY_6, KEY_KP_6:
			hero_rig.set_expression(CharacterRig.ExpressionState.SHOCK)
			_refresh_hud()
		KEY_7, KEY_KP_7:
			hero_rig.set_expression(CharacterRig.ExpressionState.SUSPICIOUS)
			_refresh_hud()
		KEY_SPACE:
			hero_rig.trigger_blink()
		KEY_T:
			hero_rig.set_eye_tracking_enabled(not hero_rig.eye_tracking_enabled)
			_refresh_hud()
		KEY_R:
			_using_alt_preset = not _using_alt_preset
			var chosen: CharacterAppearance = preset_alt if _using_alt_preset else preset_default
			if chosen != null:
				hero_rig.apply_appearance(chosen)
			_refresh_hud()
		KEY_G:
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
	if status_label == null or hero_rig == null:
		return
	var expr_names: Array[String] = ["Neutral", "Smile", "Shock", "Suspicious"]
	var expr_idx: int = clampi(int(hero_rig.get_expression()), 0, expr_names.size() - 1)
	var preset_title: String = hero_rig.appearance.display_name if hero_rig.appearance != null else "Default"
	var eye_str: String = "ON" if hero_rig.eye_tracking_enabled else "OFF"
	status_label.text = (
		"Anim [Z/X/C]: %s\n" % String(hero_rig.get_current_anim())
		+ "Expr [4/5/6/7]: %s  |  Blink [Space]\n" % expr_names[expr_idx]
		+ "Eye Track [T]: %s  |  Spring Jolt [G]\n" % eye_str
		+ "Preset [R]: %s  |  Cam [1/2/3 + RMB/Wheel]" % preset_title
	)
