class_name CharacterFaceModifier
extends SkeletonModifier3D
## Nativní Godot 4.7 SkeletonModifier3D pro procedurální ovládání očí, víček a obočí.
## Běží čistě NAD AnimationPlayerem (uvnitř Skeleton3D pipeline) bez přepisování animací těla.

const MAX_EYE_YAW_RAD: float = deg_to_rad(22.0)
const MAX_EYE_PITCH_RAD: float = deg_to_rad(15.0)
const BLINK_CLOSE_DEG: float = 58.0

# Expression brow & eyelid pose presets (in Head space: +X = character left, +Y = up, +Z = forward).
# Rest eyebrows carry a ~15 deg inward-downward slant, so SMILE uses -15.5/+15.5 deg Z + +10.5 mm Y
# to flatten into a relaxed, warm, friendly arch, while SHOCK lifts even higher and SUSPICIOUS deepens the frown.
const SMILE_UPPER_LID_DEG: float = 0.0
const SMILE_LOWER_LID_DEG: float = -12.0
const SMILE_BROW_OFFSET_L: Vector3 = Vector3(0.0, 0.0105, 0.0015)
const SMILE_BROW_OFFSET_R: Vector3 = Vector3(0.0, 0.0105, 0.0015)
const SMILE_BROW_ROT_Z_L_DEG: float = -15.5
const SMILE_BROW_ROT_Z_R_DEG: float = 15.5

const SHOCK_UPPER_LID_DEG: float = -4.0
const SHOCK_LOWER_LID_DEG: float = 4.0
const SHOCK_BROW_OFFSET_L: Vector3 = Vector3(0.0, 0.0185, 0.002)
const SHOCK_BROW_OFFSET_R: Vector3 = Vector3(0.0, 0.0185, 0.002)
const SHOCK_BROW_ROT_Z_L_DEG: float = -20.0
const SHOCK_BROW_ROT_Z_R_DEG: float = 20.0
const SHOCK_GAZE_BIAS_DEG: Vector2 = Vector2(0.0, -5.0)

const SUSPICIOUS_UPPER_LID_DEG: float = 35.0
const SUSPICIOUS_LOWER_LID_DEG: float = -33.0
const SUSPICIOUS_BROW_OFFSET_L: Vector3 = Vector3(-0.003, -0.0085, 0.001)
const SUSPICIOUS_BROW_OFFSET_R: Vector3 = Vector3(0.003, -0.0105, 0.001)
const SUSPICIOUS_BROW_ROT_Z_L_DEG: float = 6.5
const SUSPICIOUS_BROW_ROT_Z_R_DEG: float = -8.0
const SUSPICIOUS_GAZE_BIAS_DEG: Vector2 = Vector2(-11.0, -1.5)

# Calmer brows (`brow_relax_factor` 1.0): the rest slant turned 13 deg towards level, the brows 3 mm higher.
# The turn adds to the expression's; the sum stays within the SHOCK range.
const BROW_RELAX_ROT_DEG: float = 13.0
const BROW_RELAX_LIFT: float = 0.003
const BROW_ROT_LIMIT_DEG: float = 21.0

var eye_tracking_enabled: bool = true
var eye_target: Node3D = null

var target_upper_lid_deg: float = 0.0
var target_lower_lid_deg: float = 0.0
var target_brow_offset_l: Vector3 = Vector3.ZERO
var target_brow_offset_r: Vector3 = Vector3.ZERO
var target_brow_rot_z_l_deg: float = 0.0
var target_brow_rot_z_r_deg: float = 0.0
var target_gaze_bias_deg: Vector2 = Vector2.ZERO

var blink_weight: float = 0.0
var eye_scale_factor: float = 1.0
var brow_thickness_factor: float = 1.0
var brow_relax_factor: float = 0.0

var _bones_cached: bool = false
var _idx_head: int = -1
var _idx_eye_l: int = -1
var _idx_eye_r: int = -1
var _idx_lid_up_l: int = -1
var _idx_lid_low_l: int = -1
var _idx_lid_up_r: int = -1
var _idx_lid_low_r: int = -1
var _idx_brow_l: int = -1
var _idx_brow_r: int = -1

var _rest_eye_l: Transform3D = Transform3D.IDENTITY
var _rest_eye_r: Transform3D = Transform3D.IDENTITY
var _rest_lid_up_l: Transform3D = Transform3D.IDENTITY
var _rest_lid_low_l: Transform3D = Transform3D.IDENTITY
var _rest_lid_up_r: Transform3D = Transform3D.IDENTITY
var _rest_lid_low_r: Transform3D = Transform3D.IDENTITY
var _rest_brow_l: Transform3D = Transform3D.IDENTITY
var _rest_brow_r: Transform3D = Transform3D.IDENTITY

var _cur_yaw_l: float = 0.0
var _cur_pitch_l: float = 0.0
var _cur_yaw_r: float = 0.0
var _cur_pitch_r: float = 0.0
var _cur_upper_lid_deg: float = 0.0
var _cur_lower_lid_deg: float = 0.0
var _cur_brow_offset_l: Vector3 = Vector3.ZERO
var _cur_brow_offset_r: Vector3 = Vector3.ZERO
var _cur_brow_rot_z_l_deg: float = 0.0
var _cur_brow_rot_z_r_deg: float = 0.0


func apply_neutral_targets() -> void:
	target_upper_lid_deg = 0.0
	target_lower_lid_deg = 0.0
	target_brow_offset_l = Vector3.ZERO
	target_brow_offset_r = Vector3.ZERO
	target_brow_rot_z_l_deg = 0.0
	target_brow_rot_z_r_deg = 0.0
	target_gaze_bias_deg = Vector2.ZERO


func apply_smile_targets() -> void:
	target_upper_lid_deg = SMILE_UPPER_LID_DEG
	target_lower_lid_deg = SMILE_LOWER_LID_DEG
	target_brow_offset_l = SMILE_BROW_OFFSET_L
	target_brow_offset_r = SMILE_BROW_OFFSET_R
	target_brow_rot_z_l_deg = SMILE_BROW_ROT_Z_L_DEG
	target_brow_rot_z_r_deg = SMILE_BROW_ROT_Z_R_DEG
	target_gaze_bias_deg = Vector2.ZERO


func apply_shock_targets() -> void:
	target_upper_lid_deg = SHOCK_UPPER_LID_DEG
	target_lower_lid_deg = SHOCK_LOWER_LID_DEG
	target_brow_offset_l = SHOCK_BROW_OFFSET_L
	target_brow_offset_r = SHOCK_BROW_OFFSET_R
	target_brow_rot_z_l_deg = SHOCK_BROW_ROT_Z_L_DEG
	target_brow_rot_z_r_deg = SHOCK_BROW_ROT_Z_R_DEG
	target_gaze_bias_deg = SHOCK_GAZE_BIAS_DEG


func apply_suspicious_targets() -> void:
	target_upper_lid_deg = SUSPICIOUS_UPPER_LID_DEG
	target_lower_lid_deg = SUSPICIOUS_LOWER_LID_DEG
	target_brow_offset_l = SUSPICIOUS_BROW_OFFSET_L
	target_brow_offset_r = SUSPICIOUS_BROW_OFFSET_R
	target_brow_rot_z_l_deg = SUSPICIOUS_BROW_ROT_Z_L_DEG
	target_brow_rot_z_r_deg = SUSPICIOUS_BROW_ROT_Z_R_DEG
	target_gaze_bias_deg = SUSPICIOUS_GAZE_BIAS_DEG


## Call after the rest pose of the face bones changed (another head part on a modular character).
func refresh_rests() -> void:
	_bones_cached = false


func _skeleton_changed(_old_skeleton: Skeleton3D, new_skeleton: Skeleton3D) -> void:
	_bones_cached = false
	if new_skeleton != null:
		_cache_bones(new_skeleton)


func _cache_bones(skel: Skeleton3D) -> void:
	_idx_head = skel.find_bone("Head")
	_idx_eye_l = skel.find_bone("LeftEye")
	_idx_eye_r = skel.find_bone("RightEye")
	_idx_lid_up_l = skel.find_bone("LeftEyelidUpper")
	_idx_lid_low_l = skel.find_bone("LeftEyelidLower")
	_idx_lid_up_r = skel.find_bone("RightEyelidUpper")
	_idx_lid_low_r = skel.find_bone("RightEyelidLower")
	_idx_brow_l = skel.find_bone("LeftEyebrow")
	_idx_brow_r = skel.find_bone("RightEyebrow")

	if _idx_eye_l >= 0:
		_rest_eye_l = skel.get_bone_rest(_idx_eye_l)
	if _idx_eye_r >= 0:
		_rest_eye_r = skel.get_bone_rest(_idx_eye_r)
	if _idx_lid_up_l >= 0:
		_rest_lid_up_l = skel.get_bone_rest(_idx_lid_up_l)
	if _idx_lid_low_l >= 0:
		_rest_lid_low_l = skel.get_bone_rest(_idx_lid_low_l)
	if _idx_lid_up_r >= 0:
		_rest_lid_up_r = skel.get_bone_rest(_idx_lid_up_r)
	if _idx_lid_low_r >= 0:
		_rest_lid_low_r = skel.get_bone_rest(_idx_lid_low_r)
	if _idx_brow_l >= 0:
		_rest_brow_l = skel.get_bone_rest(_idx_brow_l)
	if _idx_brow_r >= 0:
		_rest_brow_r = skel.get_bone_rest(_idx_brow_r)

	_bones_cached = (_idx_head >= 0 and _idx_eye_l >= 0 and _idx_eye_r >= 0)


func _process_modification_with_delta(delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if not _bones_cached:
		_cache_bones(skel)
	if not _bones_cached:
		return

	var dt: float = maxf(delta, 0.0001)
	var expr_blend: float = 1.0 - exp(-12.0 * dt)
	var eye_blend: float = 1.0 - exp(-15.0 * dt)

	# 1. Smoothly interpolate expression targets
	_cur_upper_lid_deg = lerpf(_cur_upper_lid_deg, target_upper_lid_deg, expr_blend)
	_cur_lower_lid_deg = lerpf(_cur_lower_lid_deg, target_lower_lid_deg, expr_blend)
	_cur_brow_offset_l = _cur_brow_offset_l.lerp(target_brow_offset_l, expr_blend)
	_cur_brow_offset_r = _cur_brow_offset_r.lerp(target_brow_offset_r, expr_blend)
	_cur_brow_rot_z_l_deg = lerpf(_cur_brow_rot_z_l_deg, target_brow_rot_z_l_deg, expr_blend)
	_cur_brow_rot_z_r_deg = lerpf(_cur_brow_rot_z_r_deg, target_brow_rot_z_r_deg, expr_blend)

	# 2. Eye Tracking in Head space (+Z_head = forward, +Y_head = up, +X_head = character left)
	#    Imported Eye bone rest basis: +X_eye = (-1,0,0), +Y_eye = (0,0,+1) [pupil forward], +Z_eye = (0,+1,0) [up]
	var desired_yaw_l: float = deg_to_rad(target_gaze_bias_deg.x)
	var desired_pitch_l: float = deg_to_rad(target_gaze_bias_deg.y)
	var desired_yaw_r: float = deg_to_rad(target_gaze_bias_deg.x)
	var desired_pitch_r: float = deg_to_rad(target_gaze_bias_deg.y)

	if eye_tracking_enabled and is_instance_valid(eye_target) and eye_target.is_inside_tree():
		var head_global_in_skel: Transform3D = skel.get_bone_global_pose(_idx_head)
		var head_world: Transform3D = skel.global_transform * head_global_in_skel
		var target_in_head: Vector3 = head_world.affine_inverse() * eye_target.global_position

		var dir_l: Vector3 = (target_in_head - _rest_eye_l.origin).normalized()
		var dir_r: Vector3 = (target_in_head - _rest_eye_r.origin).normalized()

		desired_yaw_l = clampf(
			atan2(dir_l.x, maxf(0.08, dir_l.z)) + deg_to_rad(target_gaze_bias_deg.x),
			-MAX_EYE_YAW_RAD,
			MAX_EYE_YAW_RAD
		)
		desired_pitch_l = clampf(
			asin(clampf(dir_l.y, -1.0, 1.0)) + deg_to_rad(target_gaze_bias_deg.y),
			-MAX_EYE_PITCH_RAD,
			MAX_EYE_PITCH_RAD
		)
		desired_yaw_r = clampf(
			atan2(dir_r.x, maxf(0.08, dir_r.z)) + deg_to_rad(target_gaze_bias_deg.x),
			-MAX_EYE_YAW_RAD,
			MAX_EYE_YAW_RAD
		)
		desired_pitch_r = clampf(
			asin(clampf(dir_r.y, -1.0, 1.0)) + deg_to_rad(target_gaze_bias_deg.y),
			-MAX_EYE_PITCH_RAD,
			MAX_EYE_PITCH_RAD
		)

	_cur_yaw_l = lerpf(_cur_yaw_l, desired_yaw_l, eye_blend)
	_cur_pitch_l = lerpf(_cur_pitch_l, desired_pitch_l, eye_blend)
	_cur_yaw_r = lerpf(_cur_yaw_r, desired_yaw_r, eye_blend)
	_cur_pitch_r = lerpf(_cur_pitch_r, desired_pitch_r, eye_blend)

	var q_eye_l: Quaternion = Quaternion(Vector3.BACK, _cur_yaw_l) * Quaternion(Vector3.RIGHT, _cur_pitch_l)
	var q_eye_r: Quaternion = Quaternion(Vector3.BACK, _cur_yaw_r) * Quaternion(Vector3.RIGHT, _cur_pitch_r)
	var eye_scale_vec: Vector3 = Vector3.ONE * eye_scale_factor

	skel.set_bone_pose_rotation(_idx_eye_l, _rest_eye_l.basis.get_rotation_quaternion() * q_eye_l)
	skel.set_bone_pose_scale(_idx_eye_l, eye_scale_vec)
	skel.set_bone_pose_rotation(_idx_eye_r, _rest_eye_r.basis.get_rotation_quaternion() * q_eye_r)
	skel.set_bone_pose_scale(_idx_eye_r, eye_scale_vec)

	# 3. Coaxial Eyelids (expression squint + blink envelope; Upper +58 deg / Lower -58 deg = full close)
	var bw: float = clampf(blink_weight, 0.0, 1.0)
	var final_up_rad: float = deg_to_rad(lerpf(_cur_upper_lid_deg, BLINK_CLOSE_DEG, bw))
	var final_low_rad: float = deg_to_rad(lerpf(_cur_lower_lid_deg, -BLINK_CLOSE_DEG, bw))
	var q_up: Quaternion = Quaternion(Vector3.RIGHT, final_up_rad)
	var q_low: Quaternion = Quaternion(Vector3.RIGHT, final_low_rad)

	if _idx_lid_up_l >= 0:
		skel.set_bone_pose_rotation(_idx_lid_up_l, _rest_lid_up_l.basis.get_rotation_quaternion() * q_up)
	if _idx_lid_low_l >= 0:
		skel.set_bone_pose_rotation(_idx_lid_low_l, _rest_lid_low_l.basis.get_rotation_quaternion() * q_low)
	if _idx_lid_up_r >= 0:
		skel.set_bone_pose_rotation(_idx_lid_up_r, _rest_lid_up_r.basis.get_rotation_quaternion() * q_up)
	if _idx_lid_low_r >= 0:
		skel.set_bone_pose_rotation(_idx_lid_low_r, _rest_lid_low_r.basis.get_rotation_quaternion() * q_low)

	# 4. Expressive Eyebrows (local offset in Head + Z slant + thickness scale)
	var brow_scale_vec: Vector3 = Vector3(1.0, brow_thickness_factor, 1.0)
	var relax: float = clampf(brow_relax_factor, 0.0, 1.0)
	var relax_lift: Vector3 = Vector3(0.0, BROW_RELAX_LIFT * relax, 0.0)
	if _idx_brow_l >= 0:
		var rot_l: float = clampf(_cur_brow_rot_z_l_deg - BROW_RELAX_ROT_DEG * relax, -BROW_ROT_LIMIT_DEG, BROW_ROT_LIMIT_DEG)
		var q_bl: Quaternion = Quaternion(Vector3.BACK, deg_to_rad(rot_l))
		skel.set_bone_pose_position(_idx_brow_l, _rest_brow_l.origin + _cur_brow_offset_l + relax_lift)
		skel.set_bone_pose_rotation(_idx_brow_l, _rest_brow_l.basis.get_rotation_quaternion() * q_bl)
		skel.set_bone_pose_scale(_idx_brow_l, brow_scale_vec)
	if _idx_brow_r >= 0:
		var rot_r: float = clampf(_cur_brow_rot_z_r_deg + BROW_RELAX_ROT_DEG * relax, -BROW_ROT_LIMIT_DEG, BROW_ROT_LIMIT_DEG)
		var q_br: Quaternion = Quaternion(Vector3.BACK, deg_to_rad(rot_r))
		skel.set_bone_pose_position(_idx_brow_r, _rest_brow_r.origin + _cur_brow_offset_r + relax_lift)
		skel.set_bone_pose_rotation(_idx_brow_r, _rest_brow_r.basis.get_rotation_quaternion() * q_br)
		skel.set_bone_pose_scale(_idx_brow_r, brow_scale_vec)
