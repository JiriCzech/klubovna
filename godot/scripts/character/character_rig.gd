class_name CharacterRig
extends Node3D
## Znovupoužitelný prezentanční controller postavy pro projekt Klubovna (Engine-First).
## Zapouzdřuje:
##   1. Per-instance duplikaci materiálů a živé přebarvení z CharacterAppearance Resource
##   2. Plynulé smyčkované animace (Idle_Stand, Sit_Table, Walk_Loop)
##   3. Sekundární pružnou fyziku (SpringBoneSimulator3D + kolizní ochrana hrudi)
##   4. Oční tracking, automatické mrkání a komické výrazy přes CharacterFaceModifier + Blend Shapes

enum ExpressionState {
	NEUTRAL = 0,
	SMILE = 1,
	SHOCK = 2,
	SUSPICIOUS = 3,
}

const ANIM_IDLE_STAND: StringName = &"Idle_Stand"
const ANIM_SIT_TABLE: StringName = &"Sit_Table"
const ANIM_WALK_LOOP: StringName = &"Walk_Loop"
const ANIM_WALK_IMPORTED: StringName = &"Walk"

const BLINK_CLOSE_DURATION: float = 0.07
const BLINK_OPEN_DURATION: float = 0.11
const BLINK_MIN_INTERVAL: float = 2.5
const BLINK_MAX_INTERVAL: float = 5.5

@export var appearance: CharacterAppearance:
	set(value):
		appearance = value
		if is_node_ready() and appearance != null:
			apply_appearance(appearance)

@export var initial_animation: StringName = ANIM_SIT_TABLE
@export var auto_blink_enabled: bool = true
@export var eye_tracking_enabled: bool = true:
	set(value):
		eye_tracking_enabled = value
		if _face_modifier != null:
			_face_modifier.eye_tracking_enabled = value

var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _head_mesh: MeshInstance3D = null
var _cap_mesh: MeshInstance3D = null
var _hair_mesh: MeshInstance3D = null
var _face_modifier: CharacterFaceModifier = null
var _spring_simulator: SpringBoneSimulator3D = null
var _chest_collider: SpringBoneCollisionSphere3D = null

var _instance_materials: Dictionary[StringName, StandardMaterial3D] = {}
var _current_anim: StringName = &""
var _expression_state: ExpressionState = ExpressionState.NEUTRAL

var _idx_bs_smile: int = -1
var _idx_bs_shock: int = -1
var _idx_bs_frown: int = -1
var _target_bs_smile: float = 0.0
var _target_bs_shock: float = 0.0
var _target_bs_frown: float = 0.0
var _cur_bs_smile: float = 0.0
var _cur_bs_shock: float = 0.0
var _cur_bs_frown: float = 0.0

var _blink_timer: float = 3.2
var _blink_elapsed: float = -1.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _impulse_time_left: float = 0.0
var _impulse_duration: float = 0.42
var _impulse_strength: float = 0.0
var _model_rest_pos: Vector3 = Vector3.ZERO
var _model_rest_rot: Vector3 = Vector3.ZERO


func _ready() -> void:
	_rng.randomize()
	_resolve_rig_nodes()
	_duplicate_instance_materials()
	_setup_animations()
	_setup_face_modifier()
	_setup_spring_bones()

	if appearance != null:
		apply_appearance(appearance)
	set_expression(ExpressionState.NEUTRAL)
	_schedule_next_blink()

	if not initial_animation.is_empty():
		play_anim(initial_animation, 0.0)


func _process(delta: float) -> void:
	_update_blink(delta)
	_update_mouth_blend_shapes(delta)
	_update_spring_impulse(delta)


func apply_appearance(new_appearance: CharacterAppearance) -> void:
	if new_appearance == null:
		return
	if appearance != new_appearance:
		appearance = new_appearance
	if _skeleton == null:
		return

	_set_mat_albedo(&"Mat_Skin", new_appearance.skin_color)
	_set_mat_albedo(&"Mat_MouthInner", new_appearance.skin_color.darkened(0.66))
	_set_mat_albedo(&"Mat_Hoodie", new_appearance.hoodie_color)
	_set_mat_albedo(&"Mat_HoodiePocketInner", new_appearance.hoodie_color.darkened(0.66))
	_set_mat_albedo(&"Mat_HoodieDrawstring", new_appearance.hoodie_accent_color)
	_set_mat_albedo(&"Mat_CapFront", new_appearance.hat_color_primary)
	_set_mat_albedo(&"Mat_CapDark", new_appearance.hat_color_secondary)
	_set_mat_albedo(&"Mat_Hair", new_appearance.hair_color)
	_set_mat_albedo(&"Mat_Brow", new_appearance.hair_color.darkened(0.18))
	_set_mat_albedo(&"Mat_Sweatpants", new_appearance.pants_color)
	_set_mat_albedo(&"Mat_SneakerUpper", new_appearance.shoe_primary_color)
	_set_mat_albedo(&"Mat_SneakerSole", new_appearance.shoe_sole_color)

	if _cap_mesh != null:
		_cap_mesh.visible = (new_appearance.hat_id != "none")
	if _hair_mesh != null:
		_hair_mesh.visible = (new_appearance.hair_id != "bald")

	if _face_modifier != null:
		_face_modifier.eye_scale_factor = clampf(new_appearance.eye_scale, 0.5, 1.5)
		_face_modifier.brow_thickness_factor = clampf(new_appearance.brow_thickness, 0.5, 1.5)


func play_anim(anim_name: StringName, blend_time: float = 0.25) -> void:
	if _anim_player == null:
		return
	var resolved: StringName = anim_name
	if not _anim_player.has_animation(resolved) and resolved == ANIM_WALK_LOOP and _anim_player.has_animation(ANIM_WALK_IMPORTED):
		resolved = ANIM_WALK_IMPORTED
	if not _anim_player.has_animation(resolved):
		push_warning("CharacterRig: Animation '%s' not found." % String(anim_name))
		return
	_current_anim = anim_name
	_anim_player.play(resolved, blend_time)
	if _spring_simulator != null and blend_time <= 0.01:
		_spring_simulator.reset()


func get_current_anim() -> StringName:
	return _current_anim


func set_eye_target(target: Node3D) -> void:
	if _face_modifier != null:
		_face_modifier.eye_target = target


func set_eye_tracking_enabled(enabled: bool) -> void:
	eye_tracking_enabled = enabled
	if _face_modifier != null:
		_face_modifier.eye_tracking_enabled = enabled


func set_expression(state: ExpressionState) -> void:
	_expression_state = state
	if _face_modifier == null:
		return

	match state:
		ExpressionState.NEUTRAL:
			_target_bs_smile = 0.0
			_target_bs_shock = 0.0
			_target_bs_frown = 0.0
			_face_modifier.target_upper_lid_deg = 0.0
			_face_modifier.target_lower_lid_deg = 0.0
			_face_modifier.target_brow_offset_l = Vector3.ZERO
			_face_modifier.target_brow_offset_r = Vector3.ZERO
			_face_modifier.target_brow_rot_z_l_deg = 0.0
			_face_modifier.target_brow_rot_z_r_deg = 0.0
			_face_modifier.target_gaze_bias_deg = Vector2.ZERO

		ExpressionState.SMILE:
			_target_bs_smile = 1.0
			_target_bs_shock = 0.0
			_target_bs_frown = 0.0
			_face_modifier.target_upper_lid_deg = 8.0
			_face_modifier.target_lower_lid_deg = -14.0
			_face_modifier.target_brow_offset_l = Vector3(0.0, 0.0055, 0.001)
			_face_modifier.target_brow_offset_r = Vector3(0.0, 0.0055, 0.001)
			_face_modifier.target_brow_rot_z_l_deg = -6.5
			_face_modifier.target_brow_rot_z_r_deg = 6.5
			_face_modifier.target_gaze_bias_deg = Vector2.ZERO

		ExpressionState.SHOCK:
			_target_bs_smile = 0.0
			_target_bs_shock = 1.0
			_target_bs_frown = 0.0
			_face_modifier.target_upper_lid_deg = -4.0
			_face_modifier.target_lower_lid_deg = 4.0
			_face_modifier.target_brow_offset_l = Vector3(0.0, 0.0175, 0.002)
			_face_modifier.target_brow_offset_r = Vector3(0.0, 0.0175, 0.002)
			_face_modifier.target_brow_rot_z_l_deg = -16.5
			_face_modifier.target_brow_rot_z_r_deg = 16.5
			_face_modifier.target_gaze_bias_deg = Vector2(0.0, -5.0)

		ExpressionState.SUSPICIOUS:
			_target_bs_smile = 0.0
			_target_bs_shock = 0.0
			_target_bs_frown = 1.0
			_face_modifier.target_upper_lid_deg = 35.0
			_face_modifier.target_lower_lid_deg = -33.0
			_face_modifier.target_brow_offset_l = Vector3(-0.003, -0.0085, 0.001)
			_face_modifier.target_brow_offset_r = Vector3(0.003, -0.0105, 0.001)
			_face_modifier.target_brow_rot_z_l_deg = 6.5
			_face_modifier.target_brow_rot_z_r_deg = -8.0
			_face_modifier.target_gaze_bias_deg = Vector2(-11.0, -1.5)


func get_expression() -> ExpressionState:
	return _expression_state


func trigger_blink() -> void:
	_blink_elapsed = 0.0
	_schedule_next_blink()


func trigger_spring_impulse(strength: float = 1.0) -> void:
	_impulse_strength = clampf(strength, 0.2, 2.5)
	_impulse_time_left = _impulse_duration


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_spring_simulator() -> SpringBoneSimulator3D:
	return _spring_simulator


func _resolve_rig_nodes() -> void:
	_model_root = get_node_or_null("Model") as Node3D
	if _model_root == null and get_child_count() > 0:
		_model_root = get_child(0) as Node3D
	if _model_root == null:
		push_error("CharacterRig: Missing instantiated GLB child 'Model'.")
		return

	_model_rest_pos = _model_root.position
	_model_rest_rot = _model_root.rotation
	_skeleton = _model_root.get_node_or_null("Char_Armature/Skeleton3D") as Skeleton3D
	_anim_player = _model_root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _skeleton != null:
		_head_mesh = _skeleton.get_node_or_null("Char_Head") as MeshInstance3D
		_cap_mesh = _skeleton.get_node_or_null("Outfit_Cap") as MeshInstance3D
		_hair_mesh = _skeleton.get_node_or_null("Outfit_Hair") as MeshInstance3D

	if _head_mesh != null and _head_mesh.mesh != null:
		_idx_bs_smile = _head_mesh.find_blend_shape_by_name("Mouth_Smile")
		_idx_bs_shock = _head_mesh.find_blend_shape_by_name("Mouth_Shock")
		_idx_bs_frown = _head_mesh.find_blend_shape_by_name("Mouth_Frown")


func _duplicate_instance_materials() -> void:
	_instance_materials.clear()
	if _skeleton == null:
		return

	for child: Node in _skeleton.get_children():
		if child is MeshInstance3D:
			var mi: MeshInstance3D = child
			if mi.mesh == null:
				continue
			var surf_count: int = mi.mesh.get_surface_count()
			for si: int in range(surf_count):
				var src_mat: Material = mi.get_active_material(si)
				if src_mat is StandardMaterial3D:
					var std_src: StandardMaterial3D = src_mat
					var key: StringName = StringName(std_src.resource_name)
					if key.is_empty():
						key = StringName("%s_surf_%d" % [mi.name, si])
					var dup: StandardMaterial3D = _instance_materials.get(key, null)
					if dup == null:
						dup = std_src.duplicate() as StandardMaterial3D
						_tune_vinyl_pbr_material(key, dup)
						_instance_materials[key] = dup
					mi.set_surface_override_material(si, dup)


func _tune_vinyl_pbr_material(mat_name: StringName, mat: StandardMaterial3D) -> void:
	mat.metallic = 0.0
	if mat_name == &"Mat_Skin":
		mat.roughness = clampf(mat.roughness, 0.48, 0.58)
		mat.metallic_specular = 0.40
		mat.subsurf_scatter_enabled = true
		mat.subsurf_scatter_skin_mode = true
		mat.subsurf_scatter_strength = 0.18
	elif mat_name == &"Mat_EyeWhite" or mat_name == &"Mat_EyePupil":
		mat.roughness = clampf(mat.roughness, 0.08, 0.16)
		mat.metallic_specular = 0.50
	else:
		mat.roughness = clampf(mat.roughness, 0.52, 0.85)
		mat.metallic_specular = 0.36


func _set_mat_albedo(mat_name: StringName, color: Color) -> void:
	var mat: StandardMaterial3D = _instance_materials.get(mat_name, null)
	if mat != null:
		mat.albedo_color = color


func _setup_animations() -> void:
	if _anim_player == null:
		return

	var default_lib: AnimationLibrary = _anim_player.get_animation_library(&"")
	if default_lib == null:
		return

	var local_lib: AnimationLibrary = AnimationLibrary.new()
	for anim_name: StringName in default_lib.get_animation_list():
		var orig_anim: Animation = default_lib.get_animation(anim_name)
		if orig_anim == null:
			continue
		var dup_anim: Animation = orig_anim.duplicate() as Animation
		dup_anim.loop_mode = Animation.LOOP_LINEAR
		local_lib.add_animation(anim_name, dup_anim)
		if anim_name == ANIM_WALK_IMPORTED and not default_lib.has_animation(ANIM_WALK_LOOP):
			local_lib.add_animation(ANIM_WALK_LOOP, dup_anim)

	_anim_player.remove_animation_library(&"")
	_anim_player.add_animation_library(&"", local_lib)


func _setup_face_modifier() -> void:
	if _skeleton == null:
		return
	_face_modifier = CharacterFaceModifier.new()
	_face_modifier.name = "CharacterFaceModifier"
	_face_modifier.eye_tracking_enabled = eye_tracking_enabled
	_skeleton.add_child(_face_modifier)


func _setup_spring_bones() -> void:
	if _skeleton == null:
		return

	_spring_simulator = SpringBoneSimulator3D.new()
	_spring_simulator.name = "SpringBoneSimulator3D"
	_skeleton.add_child(_spring_simulator)

	# Native Godot 4.7 Chest sphere collider inside upper torso behind drawstrings (prevents -Z chest penetration!)
	_chest_collider = SpringBoneCollisionSphere3D.new()
	_chest_collider.name = "ChestAntiClipCollider"
	_chest_collider.bone_name = "Chest"
	_chest_collider.radius = 0.160
	_chest_collider.position_offset = Vector3(0.0, 0.072, -0.018)
	_spring_simulator.add_child(_chest_collider)

	_spring_simulator.set_setting_count(3)

	# Chain 0: Hood_Back (soft cushioned rear hoodie pouch bounce)
	_spring_simulator.set_root_bone_name(0, "Hood_Back")
	_spring_simulator.set_end_bone_name(0, "Hood_Back")
	_spring_simulator.set_extend_end_bone(0, true)
	_spring_simulator.set_end_bone_direction(0, SkeletonModifier3D.BONE_DIRECTION_PLUS_Y)
	_spring_simulator.set_end_bone_length(0, 0.12)
	_spring_simulator.set_center_from(0, SpringBoneSimulator3D.CENTER_FROM_WORLD_ORIGIN)
	_spring_simulator.set_stiffness(0, 2.15)
	_spring_simulator.set_drag(0, 0.52)
	_spring_simulator.set_gravity(0, 0.12)
	_spring_simulator.set_gravity_direction(0, Vector3.DOWN)
	_spring_simulator.set_radius(0, 0.025)
	_spring_simulator.set_enable_all_child_collisions(0, false)

	# Chain 1: Drawstring_L_01 -> Drawstring_L_02 (protected by ChestAntiClipCollider)
	var ds_grav_dir: Vector3 = Vector3(0.0, -1.0, 0.10).normalized()
	_spring_simulator.set_root_bone_name(1, "Drawstring_L_01")
	_spring_simulator.set_end_bone_name(1, "Drawstring_L_02")
	_spring_simulator.set_extend_end_bone(1, true)
	_spring_simulator.set_end_bone_direction(1, SkeletonModifier3D.BONE_DIRECTION_PLUS_Y)
	_spring_simulator.set_end_bone_length(1, 0.075)
	_spring_simulator.set_center_from(1, SpringBoneSimulator3D.CENTER_FROM_WORLD_ORIGIN)
	_spring_simulator.set_stiffness(1, 1.48)
	_spring_simulator.set_drag(1, 0.42)
	_spring_simulator.set_gravity(1, 0.24)
	_spring_simulator.set_gravity_direction(1, ds_grav_dir)
	_spring_simulator.set_radius(1, 0.008)
	_spring_simulator.set_enable_all_child_collisions(1, true)

	# Chain 2: Drawstring_R_01 -> Drawstring_R_02 (slight stiffness offset for organic non-identical sway)
	_spring_simulator.set_root_bone_name(2, "Drawstring_R_01")
	_spring_simulator.set_end_bone_name(2, "Drawstring_R_02")
	_spring_simulator.set_extend_end_bone(2, true)
	_spring_simulator.set_end_bone_direction(2, SkeletonModifier3D.BONE_DIRECTION_PLUS_Y)
	_spring_simulator.set_end_bone_length(2, 0.072)
	_spring_simulator.set_center_from(2, SpringBoneSimulator3D.CENTER_FROM_WORLD_ORIGIN)
	_spring_simulator.set_stiffness(2, 1.60)
	_spring_simulator.set_drag(2, 0.42)
	_spring_simulator.set_gravity(2, 0.24)
	_spring_simulator.set_gravity_direction(2, ds_grav_dir)
	_spring_simulator.set_radius(2, 0.008)
	_spring_simulator.set_enable_all_child_collisions(2, true)


func _schedule_next_blink() -> void:
	_blink_timer = _rng.randf_range(BLINK_MIN_INTERVAL, BLINK_MAX_INTERVAL)


func _update_blink(delta: float) -> void:
	if _face_modifier == null:
		return

	if _blink_elapsed >= 0.0:
		_blink_elapsed += delta
		var total_dur: float = BLINK_CLOSE_DURATION + BLINK_OPEN_DURATION
		if _blink_elapsed < BLINK_CLOSE_DURATION:
			var t_c: float = _blink_elapsed / BLINK_CLOSE_DURATION
			_face_modifier.blink_weight = t_c * t_c * (3.0 - 2.0 * t_c)
		elif _blink_elapsed < total_dur:
			var t_o: float = (_blink_elapsed - BLINK_CLOSE_DURATION) / BLINK_OPEN_DURATION
			var s_o: float = t_o * t_o * (3.0 - 2.0 * t_o)
			_face_modifier.blink_weight = 1.0 - s_o
		else:
			_face_modifier.blink_weight = 0.0
			_blink_elapsed = -1.0
	elif auto_blink_enabled:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			trigger_blink()


func _update_mouth_blend_shapes(delta: float) -> void:
	if _head_mesh == null:
		return
	var w: float = 1.0 - exp(-12.0 * delta)
	_cur_bs_smile = lerpf(_cur_bs_smile, _target_bs_smile, w)
	_cur_bs_shock = lerpf(_cur_bs_shock, _target_bs_shock, w)
	_cur_bs_frown = lerpf(_cur_bs_frown, _target_bs_frown, w)

	if _idx_bs_smile >= 0:
		_head_mesh.set_blend_shape_value(_idx_bs_smile, _cur_bs_smile)
	if _idx_bs_shock >= 0:
		_head_mesh.set_blend_shape_value(_idx_bs_shock, _cur_bs_shock)
	if _idx_bs_frown >= 0:
		_head_mesh.set_blend_shape_value(_idx_bs_frown, _cur_bs_frown)


func _update_spring_impulse(delta: float) -> void:
	if _model_root == null or _spring_simulator == null:
		return
	if _impulse_time_left > 0.0:
		_impulse_time_left = maxf(0.0, _impulse_time_left - delta)
		var progress: float = 1.0 - (_impulse_time_left / _impulse_duration)
		var env: float = sin(progress * PI) * (1.0 - progress * 0.40)
		var osc: float = sin(progress * TAU * 2.0)
		var hop: float = sin(progress * TAU * 1.5)
		_model_root.position = _model_rest_pos + Vector3(0.026 * osc, 0.022 * hop, 0.016 * env) * _impulse_strength
		_model_root.rotation = _model_rest_rot + Vector3(deg_to_rad(3.2 * hop), deg_to_rad(4.2 * osc), deg_to_rad(-2.4 * osc)) * _impulse_strength
		_spring_simulator.set_external_force(Vector3(0.42 * osc, 0.22 * hop, 0.28 * env) * _impulse_strength)
	else:
		_model_root.position = _model_root.position.lerp(_model_rest_pos, 1.0 - exp(-16.0 * delta))
		_model_root.rotation = _model_root.rotation.lerp(_model_rest_rot, 1.0 - exp(-16.0 * delta))
		_spring_simulator.set_external_force(Vector3.ZERO)
