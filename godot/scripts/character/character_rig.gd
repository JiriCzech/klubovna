class_name CharacterRig
extends Node3D
## Znovupoužitelný prezentanční controller postavy pro projekt Klubovna (Engine-First).
## Zapouzdřuje:
##   1. Per-instance duplikaci materiálů a živé přebarvení z CharacterAppearance Resource
##   2. Plynulé smyčkované animace (Idle_Stand, Sit_Table, Walk_Loop)
##   3. Sekundární pružnou fyziku (SpringBoneSimulator3D + kolizní ochrana hrudi)
##   4. Oční tracking, automatické mrkání a komické výrazy přes CharacterFaceModifier + Blend Shapes
##
## Two kinds of model:
##   - baked  : the scene has a child `Model` (one character GLB); the appearance recolours it
##   - modular: no `Model` child; the rig assembles one from part files (CharacterAssembler) and the
##              appearance also picks body type, head shape, face, hair, hat, glasses and garments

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
var _beanie_mesh: MeshInstance3D = null
var _glasses_mesh: MeshInstance3D = null
var _hood_mesh: MeshInstance3D = null
var _face_modifier: CharacterFaceModifier = null
var _hand_rest: CharacterHandRest = null
var _hand_rest_height: float = NAN
var _card_hold: CharacterCardHold = null
var _phone_hold: CharacterPhoneHold = null
var _item_hold: CharacterItemHold = null
var _action: CharacterAction = null
var _head_hidden: bool = false
var _body_hidden: bool = false
var _head_gone: bool = false
var _neck_stump: MeshInstance3D = null
var _spring_simulator: SpringBoneSimulator3D = null
var _assembler: CharacterAssembler = null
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
var _mouth_dirty: bool = true

var _blink_timer: float = 3.2
var _blink_elapsed: float = -1.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _impulse_time_left: float = 0.0
var _impulse_duration: float = 0.42
var _impulse_strength: float = 0.0
var _model_rest_pos: Vector3 = Vector3.ZERO
var _model_rest_rot: Vector3 = Vector3.ZERO
var _model_base_pos: Vector3 = Vector3.ZERO

# Age (`CharacterAge`): the model's scale, the hips' height in the sit clip (the Model's own space) for the
# seated lift, and the posture modifier.
var _age_scale: float = 1.0
var _sit_hips: float = NAN
var _posture: CharacterPosture = null

# Head-file meshes other than the head that carry the mouth's shape keys (the wrinkles), and their indices
# of Mouth_Smile, Mouth_Shock and Mouth_Frown (-1 = missing).
var _mouth_meshes: Array[MeshInstance3D] = []
var _mouth_shape_idx: Array[Vector3i] = []


func _ready() -> void:
	_rng.randomize()
	if get_node_or_null("Model") == null:
		_build_modular_model()
	_resolve_rig_nodes()
	_duplicate_instance_materials()
	_setup_animations()
	_setup_posture()
	_setup_face_modifier()
	_setup_spring_bones()
	_apply_hand_rest()
	_apply_head_hidden()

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

	if _assembler != null:
		_apply_modular(new_appearance)
	else:
		_apply_baked(new_appearance)

	_apply_age(new_appearance)
	if _face_modifier != null:
		_face_modifier.eye_scale_factor = clampf(new_appearance.eye_scale, 0.5, 1.5)
		_face_modifier.brow_thickness_factor = clampf(
				new_appearance.brow_thickness * CharacterAge.brow_scale(new_appearance.age), 0.5, 1.5)
		_face_modifier.brow_relax_factor = clampf(new_appearance.brow_relax, 0.0, 1.0)


func is_modular() -> bool:
	return _assembler != null


## Height, head size and posture of the appearance's age (`CharacterAge`). The wrinkles are head-file meshes
## that the assembler shows by age.
func _apply_age(look: CharacterAppearance) -> void:
	_age_scale = CharacterAge.height_scale(look.age)
	if _model_root != null:
		_model_root.scale = Vector3.ONE * _age_scale
	if _posture != null:
		_posture.stoop_degrees = CharacterAge.stoop_degrees(look.age)
		_posture.head_scale = CharacterAge.head_scale(look.age)
		_posture.active = absf(_posture.stoop_degrees) > 0.01 or absf(_posture.head_scale - 1.0) > 0.005
	_update_model_rest()


## Length of the character's stride against the one the walk clip is made for (the age's height): for the same
## speed a shorter stride needs a faster clip.
func stride_scale() -> float:
	return _age_scale


## The Model's resting place: where the GLB put it, raised while the character sits by what a smaller model
## would sink below the seat (the sit clip puts the hips on the seat at full size), so every age sits on it.
## The model moves there over a few frames (`_update_spring_impulse`), with the clip's own blend.
func _update_model_rest() -> void:
	var lift: float = 0.0
	if _current_anim == ANIM_SIT_TABLE and not is_nan(_sit_hips):
		lift = (1.0 - _age_scale) * _sit_hips
	_model_rest_pos = _model_base_pos + Vector3(0.0, lift, 0.0)


## Height of the hips above the feet in the sit clip, in the Model's own space (before its scale), or NAN when
## the clip or its Hips track is missing.
func _sit_hips_height() -> float:
	if _anim_player == null or _skeleton == null or _model_root == null or not _anim_player.has_animation(ANIM_SIT_TABLE):
		return NAN
	var to_model: Transform3D = Transform3D.IDENTITY
	var node: Node = _skeleton
	while node != null and node != _model_root:
		var spatial: Node3D = node as Node3D
		if spatial != null:
			to_model = spatial.transform * to_model
		node = node.get_parent()
	var anim: Animation = _anim_player.get_animation(ANIM_SIT_TABLE)
	for track: int in range(anim.get_track_count()):
		var path: NodePath = anim.track_get_path(track)
		if anim.track_get_type(track) == Animation.TYPE_POSITION_3D and path.get_subname_count() > 0 \
				and String(path.get_subname(0)) == "Hips":
			return (to_model * anim.position_track_interpolate(track, 0.0)).y
	return NAN


## Swap the parts that changed, then recolour. The skeleton, animation player, spring bones and face
## modifier stay in place.
func _apply_modular(new_appearance: CharacterAppearance) -> void:
	var changed: Dictionary[String, bool] = _assembler.sync(new_appearance)
	if changed["body"]:
		_setup_animations()
		if not _current_anim.is_empty():
			play_anim(_current_anim, 0.0)
	if changed["meshes"]:
		_duplicate_instance_materials()
		_resolve_head_mesh()
		_apply_head_hidden()
	if changed["rests"]:
		if _face_modifier != null:
			_face_modifier.refresh_rests()
		if _spring_simulator != null:
			_spring_simulator.reset()
	var colors: Dictionary[StringName, Color] = _assembler.catalog.material_colors(new_appearance)
	for mat_name: StringName in colors:
		_set_mat_albedo(mat_name, colors[mat_name])


func _apply_baked(new_appearance: CharacterAppearance) -> void:
	_set_mat_albedo(&"Mat_Skin", new_appearance.skin_color)
	_set_mat_albedo(&"Mat_MouthInner", new_appearance.skin_color.darkened(0.66))
	_set_mat_albedo(&"Mat_Hoodie", new_appearance.hoodie_color)
	_set_mat_albedo(&"Mat_HoodiePocketInner", new_appearance.hoodie_color.darkened(0.66))
	_set_mat_albedo(&"Mat_HoodieDrawstring", new_appearance.hoodie_accent_color)
	_set_mat_albedo(&"Mat_CapFront", new_appearance.hat_color_primary)
	_set_mat_albedo(&"Mat_CapDark", new_appearance.hat_color_secondary)
	_set_mat_albedo(&"Mat_BeanieMain", new_appearance.hat_color_primary)
	_set_mat_albedo(&"Mat_BeanieCuff", new_appearance.hat_color_secondary)
	_set_mat_albedo(&"Mat_GlassesFrame", new_appearance.glasses_color)
	_set_mat_albedo(&"Mat_Hair", new_appearance.hair_color)
	_set_mat_albedo(&"Mat_Brow", new_appearance.hair_color.darkened(0.18))
	_set_mat_albedo(&"Mat_Sweatpants", new_appearance.pants_color)
	_set_mat_albedo(&"Mat_SneakerUpper", new_appearance.shoe_primary_color)
	_set_mat_albedo(&"Mat_SneakerSole", new_appearance.shoe_sole_color)

	# A baked GLB carries one head set; ids that it does not carry hide it.
	if _cap_mesh != null:
		_cap_mesh.visible = (new_appearance.hat_id == "cap_classic")
	if _beanie_mesh != null:
		_beanie_mesh.visible = (new_appearance.hat_id == "beanie")
	if _glasses_mesh != null:
		_glasses_mesh.visible = (new_appearance.glasses_id != "none")
	if _hair_mesh != null:
		_hair_mesh.visible = (new_appearance.hair_id != "bald")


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
	_update_model_rest()
	if blend_time <= 0.01 and _model_root != null and _impulse_time_left <= 0.0:
		_model_root.position = _model_rest_pos       # no blend: the seated lift does not slide in either
	if _spring_simulator != null and blend_time <= 0.01:
		_spring_simulator.reset()


## Playback speed of the current clip (1 = as authored). Used to match the walk cycle to the walking speed.
func set_animation_speed(speed: float) -> void:
	if _anim_player != null:
		_anim_player.speed_scale = speed


## Hides the head and what is worn on it but keeps their shadows: for the first-person camera of the
## player who is this character, so the camera does not look at the inside of its own head.
func set_head_hidden(hidden: bool) -> void:
	_head_hidden = hidden
	_apply_head_hidden()


## Hides the whole character model while keeping its shadow (for station focus views whose camera
## can step behind where the player stands, such as the gramophone or the stove).
func set_body_hidden(hidden: bool) -> void:
	_body_hidden = hidden
	_apply_head_hidden()


## Hides the head and what is worn on it when a head shot bursts the head, showing a neck stump cap.
func set_head_gone(gone: bool) -> void:
	if _head_gone == gone:
		return
	_head_gone = gone
	if gone:
		CharacterWounds.clear_head(self)
		var to_hide: Array[MeshInstance3D] = []
		if _assembler != null:
			to_hide = _assembler.severable_head_nodes()
		else:
			for baked: MeshInstance3D in [_head_mesh, _cap_mesh, _hair_mesh, _beanie_mesh, _glasses_mesh]:
				if baked != null:
					to_hide.append(baked)
		for mi: MeshInstance3D in to_hide:
			mi.visible = false
		_ensure_neck_stump()
		if _neck_stump != null:
			_neck_stump.visible = true
	else:
		if _neck_stump != null:
			_neck_stump.visible = false
		if _assembler != null:
			_assembler.restore_head_nodes(appearance if appearance != null else CharacterAppearance.new())
		elif appearance != null:
			if _head_mesh != null:
				_head_mesh.visible = true
			_apply_baked(appearance)
		_apply_head_hidden()


func is_head_gone() -> bool:
	return _head_gone


func _ensure_neck_stump() -> void:
	if _neck_stump != null or _skeleton == null:
		return
	var neck_idx: int = _skeleton.find_bone("Neck")
	if neck_idx < 0:
		neck_idx = _skeleton.find_bone("Head")
	if neck_idx < 0:
		return
	var holder: BoneAttachment3D = BoneAttachment3D.new()
	holder.name = "NeckStumpAttachment"
	holder.bone_idx = neck_idx
	_skeleton.add_child(holder)
	var stump: MeshInstance3D = MeshInstance3D.new()
	stump.name = "NeckStump"
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.068
	sphere.height = 0.055
	sphere.radial_segments = 10
	sphere.rings = 5
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.025, 0.02)
	mat.roughness = 0.45
	mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	sphere.material = mat
	stump.mesh = sphere
	stump.position = Vector3(0.0, 0.055, 0.0)
	var ref_body: MeshInstance3D = _skeleton.get_node_or_null("Char_Body") as MeshInstance3D
	stump.layers = ref_body.layers if ref_body != null else ClubhouseRoom.LAYER_DYNAMIC
	holder.add_child(stump)
	_neck_stump = stump


func _apply_head_hidden() -> void:
	var hide_neck: bool = _head_hidden or _body_hidden
	var head_nodes: Array[MeshInstance3D] = []
	if _assembler != null:
		if _assembler.set_neck_hidden(hide_neck):
			_duplicate_instance_materials()
		head_nodes.assign(_assembler.head_part_nodes())
	else:
		head_nodes.assign([_head_mesh, _cap_mesh, _hair_mesh, _beanie_mesh, _glasses_mesh, _hood_mesh])
	if _skeleton != null:
		for child: Node in _skeleton.get_children():
			var mi: MeshInstance3D = child as MeshInstance3D
			if mi == null:
				continue
			var hide_mesh: bool = _body_hidden or (_head_hidden and head_nodes.has(mi))
			mi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hide_mesh
					else GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		return
	for node: MeshInstance3D in head_nodes:
		if node != null:
			node.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hide_neck
					else GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## Model height scale of the current age (`CharacterAge.height_scale`).
func age_scale() -> float:
	return _age_scale


## How far forward (m) the age stoop shifts the upper chest and neck (`CharacterPosture`).
func stoop_forward() -> float:
	var deg: float = CharacterAge.stoop_degrees(appearance.age) if appearance != null else 0.0
	if deg <= 0.0:
		return 0.0
	var bend: float = deg_to_rad(deg)
	return _age_scale * (0.340 * sin(bend * CharacterPosture.SPINE_SHARE)
			+ 0.195 * sin(bend * CharacterPosture.CHEST_SHARE))


## Horizontal distance (m) from the character's centre to the front of the chest/belly, including age stoop.
func torso_front_depth() -> float:
	var front: float = 0.165
	if _assembler != null:
		var tops: Array[MeshInstance3D] = _assembler.top_part_nodes()
		if not tops.is_empty():
			front = 0.0
			for node: MeshInstance3D in tops:
				if node != null and node.mesh != null:
					front = maxf(front, node.mesh.get_aabb().end.z)
			if front <= 0.0:
				front = 0.165
	return front * _age_scale + stoop_forward()


## Height of a bone above the character's feet in the rest pose (metres), or `fallback` when there is no such bone.
func rest_height(bone_name: String, fallback: float) -> float:
	if _skeleton == null:
		return fallback
	var bone: int = _skeleton.find_bone(bone_name)
	if bone < 0:
		return fallback
	var to_rig: Transform3D = global_transform.affine_inverse() * _skeleton.global_transform
	return (to_rig * _skeleton.get_bone_global_rest(bone).origin).y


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
	_mouth_dirty = true
	if _face_modifier == null:
		return

	match state:
		ExpressionState.NEUTRAL:
			_target_bs_smile = 0.0
			_target_bs_shock = 0.0
			_target_bs_frown = 0.0
			_face_modifier.apply_neutral_targets()

		ExpressionState.SMILE:
			_target_bs_smile = 1.0
			_target_bs_shock = 0.0
			_target_bs_frown = 0.0
			_face_modifier.apply_smile_targets()

		ExpressionState.SHOCK:
			_target_bs_smile = 0.0
			_target_bs_shock = 1.0
			_target_bs_frown = 0.0
			_face_modifier.apply_shock_targets()

		ExpressionState.SUSPICIOUS:
			_target_bs_smile = 0.0
			_target_bs_shock = 0.0
			_target_bs_frown = 1.0
			_face_modifier.apply_suspicious_targets()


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


## Rests both hands on a horizontal surface at this world height (a table top), on top of the
## current animation. Use it while the character sits at a table; `clear_hand_rest()` ends it.
## Safe to call before the rig is in the tree: the height is kept and applied once the skeleton exists.
func set_hand_rest_height(world_y: float) -> void:
	_hand_rest_height = world_y
	_apply_hand_rest()


## While the hands rest on a table: the nearer hand moves towards a point in the world and back.
func reach_towards(world_point: Vector3, seconds: float) -> void:
	if _hand_rest != null and _hand_rest.active:
		_hand_rest.reach(world_point, seconds)


func clear_hand_rest() -> void:
	_hand_rest_height = NAN
	_apply_hand_rest()


func _apply_hand_rest() -> void:
	if is_nan(_hand_rest_height):
		if _hand_rest != null:
			_hand_rest.active = false
		return
	if _skeleton == null:
		return
	if _hand_rest == null:
		_hand_rest = CharacterHandRest.new()
		_hand_rest.name = "CharacterHandRest"
		_skeleton.add_child(_hand_rest)
		if _card_hold != null:
			_skeleton.move_child(_card_hold, -1)     # the card hold works on top of the rested hands
		if _phone_hold != null:
			_skeleton.move_child(_phone_hold, -1)    # ... and the phone on top of everything
	_hand_rest.surface_height = _hand_rest_height
	_hand_rest.active = true


## The modifier that holds a playing card in the right hand (made on first use; it does nothing
## until it is given a card), or null while the rig has no skeleton.
func card_hold() -> CharacterCardHold:
	if _card_hold == null and _skeleton != null:
		_card_hold = CharacterCardHold.new()
		_card_hold.name = "CharacterCardHold"
		_skeleton.add_child(_card_hold)
		if _phone_hold != null:
			_skeleton.move_child(_phone_hold, -1)
	return _card_hold


## The modifier that holds the phone in the right hand (made on first use), or null while the rig
## has no skeleton. It works on top of the hand rest and the card hold.
func phone_hold() -> CharacterPhoneHold:
	if _phone_hold == null and _skeleton != null:
		_phone_hold = CharacterPhoneHold.new()
		_phone_hold.name = "CharacterPhoneHold"
		_skeleton.add_child(_phone_hold)
	return _phone_hold


## The modifier of fighting and dying (`CharacterAction`, made on first use), or null while the rig has no skeleton.
## It works right after the posture, before the spring bones and the hand modifiers.
func action() -> CharacterAction:
	if _action == null and _skeleton != null:
		_action = CharacterAction.new()
		_action.name = "CharacterAction"
		_skeleton.add_child(_action)
		_skeleton.move_child(_action, _posture.get_index() + 1 if _posture != null else 0)
	return _action


## The modifier that holds a pistol, a hatchet or a torch in the right hand (`CharacterItemHold`, made on first use),
## or null while the rig has no skeleton. It works last, on top of everything else.
func item_hold() -> CharacterItemHold:
	if _item_hold == null and _skeleton != null:
		_item_hold = CharacterItemHold.new()
		_item_hold.name = "CharacterItemHold"
		_skeleton.add_child(_item_hold)
	return _item_hold


## True while an already-created item or phone hold is actively positioning the hand(s).
func has_active_item_or_phone_hold() -> bool:
	return (_item_hold != null and _item_hold.weight > 0.01) or (_phone_hold != null and _phone_hold.weight > 0.01)


## The rig's own material instances by material name (what `CharacterZombie` repaints).
func instance_materials() -> Dictionary[StringName, StandardMaterial3D]:
	return _instance_materials


func get_spring_simulator() -> SpringBoneSimulator3D:
	return _spring_simulator


func _build_modular_model() -> void:
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		push_error("CharacterRig: no part catalog in %s (run tools/build_parts.py)." % CharacterCatalog.DEFAULT_DIR)
		return
	if appearance == null:
		appearance = CharacterAppearance.new()
	var assembler: CharacterAssembler = CharacterAssembler.new(catalog)
	var model: Node3D = assembler.build(appearance)
	if model == null:
		return
	_assembler = assembler
	add_child(model)


func _resolve_rig_nodes() -> void:
	_model_root = get_node_or_null("Model") as Node3D
	if _model_root == null and get_child_count() > 0:
		_model_root = get_child(0) as Node3D
	if _model_root == null:
		push_error("CharacterRig: Missing instantiated GLB child 'Model'.")
		return

	_model_rest_pos = _model_root.position
	_model_rest_rot = _model_root.rotation
	_model_base_pos = _model_root.position
	_skeleton = _model_root.get_node_or_null("Char_Armature/Skeleton3D") as Skeleton3D
	_anim_player = _model_root.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _skeleton != null:
		_cap_mesh = _skeleton.get_node_or_null("Outfit_Cap") as MeshInstance3D
		_hair_mesh = _skeleton.get_node_or_null("Outfit_Hair") as MeshInstance3D
		_beanie_mesh = _skeleton.get_node_or_null("Outfit_Beanie") as MeshInstance3D
		_glasses_mesh = _skeleton.get_node_or_null("Outfit_Glasses") as MeshInstance3D
		_hood_mesh = _skeleton.get_node_or_null("Outfit_Hoodie_Hood") as MeshInstance3D
	_resolve_head_mesh()


func _resolve_head_mesh() -> void:
	_mouth_dirty = true
	_head_mesh = _skeleton.get_node_or_null("Char_Head") as MeshInstance3D if _skeleton != null else null
	_idx_bs_smile = -1
	_idx_bs_shock = -1
	_idx_bs_frown = -1
	if _head_mesh != null and _head_mesh.mesh != null:
		_idx_bs_smile = _head_mesh.find_blend_shape_by_name("Mouth_Smile")
		_idx_bs_shock = _head_mesh.find_blend_shape_by_name("Mouth_Shock")
		_idx_bs_frown = _head_mesh.find_blend_shape_by_name("Mouth_Frown")
	_mouth_meshes.clear()
	_mouth_shape_idx.clear()
	if _skeleton == null:
		return
	for child: Node in _skeleton.get_children():
		var mesh_node: MeshInstance3D = child as MeshInstance3D
		if mesh_node == null or mesh_node == _head_mesh or mesh_node.mesh == null:
			continue
		var idx: Vector3i = Vector3i(mesh_node.find_blend_shape_by_name("Mouth_Smile"),
				mesh_node.find_blend_shape_by_name("Mouth_Shock"), mesh_node.find_blend_shape_by_name("Mouth_Frown"))
		if idx.x >= 0 or idx.y >= 0 or idx.z >= 0:
			_mouth_meshes.append(mesh_node)
			_mouth_shape_idx.append(idx)


## Give every surface a per-instance material, one per material name. Safe to call again after parts
## were swapped: surfaces that already carry an instance material keep it.
func _duplicate_instance_materials() -> void:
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
						CharacterMaterials.tune(key, dup)
						_instance_materials[key] = dup
					mi.set_surface_override_material(si, dup)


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
		if _assembler != null:
			_strip_bone_tracks(dup_anim, _assembler.head_child_bones())
		local_lib.add_animation(anim_name, dup_anim)
		if anim_name == ANIM_WALK_IMPORTED and not default_lib.has_animation(ANIM_WALK_LOOP):
			local_lib.add_animation(ANIM_WALK_LOOP, dup_anim)

	_anim_player.remove_animation_library(&"")
	_anim_player.add_animation_library(&"", local_lib)
	# The importer drops tracks that only hold the rest pose. Without this a bone that the next clip does
	# not animate keeps the pose of the previous clip (toes stay bent after walking).
	_anim_player.deterministic = true
	_sit_hips = _sit_hips_height()
	_update_model_rest()


## Remove the tracks of `bones`: on a modular character the bones under Head rest where the head part
## puts them, not where the body file's animation recorded them.
func _strip_bone_tracks(anim: Animation, bones: PackedStringArray) -> void:
	for track: int in range(anim.get_track_count() - 1, -1, -1):
		var path: NodePath = anim.track_get_path(track)
		if path.get_subname_count() > 0 and bones.has(String(path.get_subname(0))):
			anim.remove_track(track)


## The age posture runs first, before the face modifier, the spring bones and the hand modifiers made later.
func _setup_posture() -> void:
	if _skeleton == null:
		return
	_posture = CharacterPosture.new()
	_posture.name = "CharacterPosture"
	_skeleton.add_child(_posture)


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
	if _blink_elapsed < 0.0 and not auto_blink_enabled:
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
	var settled: bool = (absf(_cur_bs_smile - _target_bs_smile) < 0.001
			and absf(_cur_bs_shock - _target_bs_shock) < 0.001
			and absf(_cur_bs_frown - _target_bs_frown) < 0.001)
	if settled and not _mouth_dirty:
		return
	if settled:
		_cur_bs_smile = _target_bs_smile
		_cur_bs_shock = _target_bs_shock
		_cur_bs_frown = _target_bs_frown
		_mouth_dirty = false
	else:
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
	for index: int in range(_mouth_meshes.size()):
		var mesh_node: MeshInstance3D = _mouth_meshes[index]
		if not is_instance_valid(mesh_node):
			continue
		var idx: Vector3i = _mouth_shape_idx[index]
		if idx.x >= 0:
			mesh_node.set_blend_shape_value(idx.x, _cur_bs_smile)
		if idx.y >= 0:
			mesh_node.set_blend_shape_value(idx.y, _cur_bs_shock)
		if idx.z >= 0:
			mesh_node.set_blend_shape_value(idx.z, _cur_bs_frown)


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
		if _model_root.position.distance_squared_to(_model_rest_pos) < 0.000001 \
				and _model_root.rotation.distance_squared_to(_model_rest_rot) < 0.000001:
			_model_root.position = _model_rest_pos
			_model_root.rotation = _model_rest_rot
			if _spring_simulator.active:
				_spring_simulator.set_external_force(Vector3.ZERO)
			return
		_model_root.position = _model_root.position.lerp(_model_rest_pos, 1.0 - exp(-16.0 * delta))
		_model_root.rotation = _model_root.rotation.lerp(_model_rest_rot, 1.0 - exp(-16.0 * delta))
		if _spring_simulator.active:
			_spring_simulator.set_external_force(Vector3.ZERO)
