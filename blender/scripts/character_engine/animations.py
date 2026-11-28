"""Core Cyclic Character Animations @ 24 fps & Facial Expression Poses (`animations.py`).

Generates 3 cyclic glTF-ready NLA Actions on `Char_Armature`:
  1. `Idle_Stand` (48 frames)
  2. `Sit_Table`  (48 frames - seated at 0.75 m Klubovna card table, feet flat on Z = 0.0)
  3. `Walk_Loop`  (32 frames - lively stylized stride)
Plus reusable facial pose helpers (`apply_expression_shock`, `apply_expression_suspicious`, `reset_rig_and_expressions`).
"""

import math
from typing import Dict, List, Tuple
import bpy
from mathutils import Euler, Quaternion, Vector


def _rad(deg_x: float, deg_y: float = 0.0, deg_z: float = 0.0) -> Tuple[float, float, float]:
    return (math.radians(deg_x), math.radians(deg_y), math.radians(deg_z))


def _aim_limb_bone_world(
    arm_obj: bpy.types.Object,
    bone_name: str,
    target_dir_world: Vector,
    twist_deg: float = 0.0,
) -> None:
    """Rotate `pose.bones[bone_name]` so its +Y axis points along `target_dir_world` in armature space."""
    bpy.context.view_layer.update()
    pb = arm_obj.pose.bones[bone_name]
    cur_y = (pb.matrix.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
    tgt_y = target_dir_world.normalized()
    q_world = cur_y.rotation_difference(tgt_y)
    if abs(twist_deg) > 1e-4:
        q_world = Quaternion(tgt_y, math.radians(twist_deg)) @ q_world
    # Convert world delta rotation into pose bone's local space
    cur_mat3 = pb.matrix.to_3x3()
    rest_local = pb.rotation_euler.to_matrix()
    delta_local = cur_mat3.inverted() @ q_world.to_matrix() @ cur_mat3
    pb.rotation_euler = (rest_local @ delta_local).to_euler("XYZ")


def reset_rig_and_expressions(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> None:
    """Reset all pose bones to identity rest pose and all Shape Keys to 0.0."""
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"
        pb.location = Vector((0.0, 0.0, 0.0))
        pb.rotation_euler = Euler((0.0, 0.0, 0.0), "XYZ")
        pb.scale = Vector((1.0, 1.0, 1.0))

    if head_obj.data.shape_keys is not None:
        for kb in head_obj.data.shape_keys.key_blocks:
            if kb.name != "Basis":
                kb.value = 0.0

    bpy.context.view_layer.update()


def _curl_hand_fingers(arm_obj: bpy.types.Object, side_tag: str, curl_deg: float, thumb_deg: float = 10.0) -> None:
    """Apply gentle natural curl to the 5 fingers of one hand."""
    for fname in ("Index", "Middle", "Ring", "Little"):
        for seg in ("Proximal", "Intermediate"):
            pb = arm_obj.pose.bones.get(f"{side_tag}{fname}{seg}")
            if pb is not None:
                # Local +Z = dorsal -> +rot_x curls finger inward toward palm!
                pb.rotation_euler = Euler(_rad(curl_deg, 0.0, 0.0), "XYZ")
    for seg, mult in (("Proximal", 0.55), ("Distal", 0.85)):
        pb_t = arm_obj.pose.bones.get(f"{side_tag}Thumb{seg}")
        if pb_t is not None:
            pb_t.rotation_euler = Euler(_rad(thumb_deg * mult, 0.0, 0.0), "XYZ")


def _keyframe_bones(arm_obj: bpy.types.Object, bone_names: List[str], frame: int, key_loc_bones: Tuple[str, ...] = ("Hips",)) -> None:
    for bname in bone_names:
        pb = arm_obj.pose.bones.get(bname)
        if pb is None:
            continue
        pb.keyframe_insert(data_path="rotation_euler", frame=frame)
        if bname in key_loc_bones:
            pb.keyframe_insert(data_path="location", frame=frame)


def _create_clean_action(arm_obj: bpy.types.Object, name: str, frame_end: int) -> bpy.types.Action:
    old = bpy.data.actions.get(name)
    if old is not None:
        bpy.data.actions.remove(old)
    act = bpy.data.actions.new(name=name)
    act.use_fake_user = True
    act.use_frame_range = True
    act.frame_start = 1.0
    act.frame_end = float(frame_end)
    if arm_obj.animation_data is None:
        arm_obj.animation_data_create()
    arm_obj.animation_data.action = act
    return act


def _build_idle_stand_action(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> bpy.types.Action:
    """48-frame (2.0 s @ 24 fps) breathing idle with relaxed arms, subtle sway & natural blink."""
    n_frames = 48
    act = _create_clean_action(arm_obj, "Idle_Stand", n_frames)
    pbs = arm_obj.pose.bones
    tracked = [pb.name for pb in pbs]

    # Sample every 2 frames + exact blink peak frames for smooth glTF export
    sample_frames = sorted(set(range(1, n_frames + 1, 2)) | {1, 25, 27, 28, 29, 31, n_frames})
    for f in sample_frames:
        t = (f - 1) / (n_frames - 1)  # f=1 -> 0.0, f=48 -> 1.0 (exact cyclic match!)
        ph = 2.0 * math.pi * t
        breath = math.sin(ph)
        sway = math.sin(ph + 0.6)

        reset_rig_and_expressions(arm_obj, head_obj)

        # Hips: local +Y is up (+Z_world), local +X is +X_world, local +Z is -Y_world
        pbs["Hips"].location = Vector((0.006 * sway, -0.004 * abs(breath), 0.0))
        pbs["Hips"].rotation_euler = Euler(_rad(0.0, 1.2 * sway, 1.4 * sway), "XYZ")

        pbs["Spine"].rotation_euler = Euler(_rad(1.6 + 1.4 * breath, -0.8 * sway, -0.8 * sway), "XYZ")
        pbs["Chest"].rotation_euler = Euler(_rad(-1.2 - 1.8 * breath, -1.0 * sway, 0.0), "XYZ")
        pbs["Neck"].rotation_euler = Euler(_rad(0.8 * breath, 0.0, 0.0), "XYZ")
        pbs["Head"].rotation_euler = Euler(_rad(0.6 * breath, 2.5 * math.sin(ph - 0.4), -1.2 * sway), "XYZ")

        # Relax arms down closer to sides from the 33-deg A-pose (UpperArm local +Z = dorsal: -rot_z lowers Left, +rot_z lowers Right!)
        pbs["LeftShoulder"].rotation_euler = Euler(_rad(0.0, 0.0, -2.0 + 1.2 * breath), "XYZ")
        pbs["RightShoulder"].rotation_euler = Euler(_rad(0.0, 0.0, 2.0 - 1.2 * breath), "XYZ")
        pbs["LeftUpperArm"].rotation_euler = Euler(_rad(3.5 + 1.2 * breath, 0.0, -15.5 - 1.0 * breath), "XYZ")
        pbs["RightUpperArm"].rotation_euler = Euler(_rad(3.5 + 1.2 * breath, 0.0, 15.5 + 1.0 * breath), "XYZ")
        pbs["LeftLowerArm"].rotation_euler = Euler(_rad(11.0 + 1.5 * breath, 0.0, -4.0), "XYZ")
        pbs["RightLowerArm"].rotation_euler = Euler(_rad(11.0 + 1.5 * breath, 0.0, 4.0), "XYZ")
        _curl_hand_fingers(arm_obj, "Left", 8.0, 6.0)
        _curl_hand_fingers(arm_obj, "Right", 8.0, 6.0)

        # Subtle knee softness
        pbs["LeftUpperLeg"].rotation_euler = Euler(_rad(-2.5, 0.0, 1.2 * sway), "XYZ")
        pbs["RightUpperLeg"].rotation_euler = Euler(_rad(-2.5, 0.0, 1.2 * sway), "XYZ")
        pbs["LeftLowerLeg"].rotation_euler = Euler(_rad(5.0, 0.0, 0.0), "XYZ")
        pbs["RightLowerLeg"].rotation_euler = Euler(_rad(5.0, 0.0, 0.0), "XYZ")
        pbs["LeftFoot"].rotation_euler = Euler(_rad(-2.5, 0.0, 0.0), "XYZ")
        pbs["RightFoot"].rotation_euler = Euler(_rad(-2.5, 0.0, 0.0), "XYZ")

        # Crisp natural coaxial blink centered at frame 28 (+/-58 deg closes coaxial lids cleanly at equator!)
        blink_w = math.exp(-(((f - 28.0) / 2.0) ** 2))
        if blink_w < 0.02:
            blink_w = 0.0
        for side_tag in ("Left", "Right"):
            pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(58.0 * blink_w, 0.0, 0.0), "XYZ")
            pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-58.0 * blink_w, 0.0, 0.0), "XYZ")

        # Gentle drawstring & hood follow-through
        pbs["Hood_Back"].rotation_euler = Euler(_rad(1.8 * math.sin(ph - 0.8), 0.0, 0.0), "XYZ")
        for s_tag in ("L", "R"):
            pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(_rad(2.2 * math.sin(ph - 0.5), 0.0, 1.2 * sway), "XYZ")
            pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(_rad(3.0 * math.sin(ph - 0.9), 0.0, 1.5 * sway), "XYZ")

        _keyframe_bones(arm_obj, tracked, f)

    return act


def apply_sit_table_pose(arm_obj: bpy.types.Object, phase_rad: float = 0.0) -> None:
    """Pose character seated on a chair (Hips Z ~ 0.462 m, soles flat on Z = 0.0, forearms forward over 0.75 m table)."""
    pbs = arm_obj.pose.bones
    breath = math.sin(phase_rad)
    glance = math.sin(phase_rad - 0.5)

    # Lower Hips to Z ~ 0.462 m so vertical shins land sneaker soles dead-flat on Z = 0.000 m!
    hips_rest_mat3 = arm_obj.data.bones["Hips"].matrix_local.to_3x3()
    world_hip_offset = Vector((0.0, 0.030, -0.236 + 0.002 * breath))
    pbs["Hips"].location = hips_rest_mat3.inverted() @ world_hip_offset
    pbs["Hips"].rotation_euler = Euler(_rad(-3.0, 0.0, 0.0), "XYZ")

    # Engaged cozy forward lean toward the card table
    pbs["Spine"].rotation_euler = Euler(_rad(7.5 + 1.2 * breath, 0.0, 0.0), "XYZ")
    pbs["Chest"].rotation_euler = Euler(_rad(6.5 + 1.4 * breath, 2.0 * glance, 0.0), "XYZ")
    pbs["Neck"].rotation_euler = Euler(_rad(-4.5, 0.0, 0.0), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(-2.5 + 1.0 * breath, 5.5 * glance, -1.8 * glance), "XYZ")

    # Seated legs: thighs horizontal forward (-Y), knees ~90 deg, sneaker soles flat on Z = 0.0!
    pbs["LeftUpperLeg"].rotation_euler = Euler(_rad(-74.5, -4.5, -5.0), "XYZ")
    pbs["RightUpperLeg"].rotation_euler = Euler(_rad(-74.5, 4.5, 5.0), "XYZ")
    pbs["LeftLowerLeg"].rotation_euler = Euler(_rad(78.5, 0.0, 0.0), "XYZ")
    pbs["RightLowerLeg"].rotation_euler = Euler(_rad(78.5, 0.0, 0.0), "XYZ")
    pbs["LeftFoot"].rotation_euler = Euler(_rad(-1.0, 0.0, 3.0), "XYZ")
    pbs["RightFoot"].rotation_euler = Euler(_rad(-1.0, 0.0, -3.0), "XYZ")

    # Exact world-aimed tabletop arms: elbows relaxed down beside ribs (Z ~ 0.76 m), forearms horizontal over 0.75 m table!
    pbs["LeftShoulder"].rotation_euler = Euler(_rad(2.0, 0.0, -5.0), "XYZ")
    pbs["RightShoulder"].rotation_euler = Euler(_rad(2.0, 0.0, 5.0), "XYZ")
    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        # Upper arm hangs relaxed beside torso (~Z = 0.89 -> 0.74 m)
        ua_dir = Vector((s * 0.18, -0.18 - 0.02 * breath, -0.965))
        _aim_limb_bone_world(arm_obj, f"{side_tag}UpperArm", ua_dir, twist_deg=-s * 8.0)
        # Forearm rests horizontally forward (-Y) & gently inward right above the 0.75 m tabletop (Z ~ 0.76 m!)
        la_dir = Vector((-s * 0.34, -0.94, 0.03 + 0.02 * breath))
        _aim_limb_bone_world(arm_obj, f"{side_tag}LowerArm", la_dir, twist_deg=s * 24.0)
        # Hand rests relaxed & slightly pronated over cards on the tabletop
        hd_dir = Vector((-s * 0.22, -0.97, -0.08))
        _aim_limb_bone_world(arm_obj, f"{side_tag}Hand", hd_dir)
        _curl_hand_fingers(arm_obj, side_tag, 18.0, 14.0)

    # Subtle focused card-player squint & eye scan (coaxial eyelids: +24 deg upper / -22 deg lower!)
    squint = 0.5 + 0.5 * math.sin(phase_rad + 0.8)
    for side_tag in ("Left", "Right"):
        pbs[f"{side_tag}Eye"].rotation_euler = Euler(_rad(-9.0, 0.0, -6.0 * glance), "XYZ")
        pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(20.0 + 8.0 * squint, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-18.0 - 6.0 * squint, 0.0, 0.0), "XYZ")

    # Natural gravity drape on hoodie drawstrings when leaning forward
    for s_tag in ("L", "R"):
        pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(_rad(-10.0 - 1.5 * breath, 0.0, 0.0), "XYZ")
        pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(_rad(-4.5 - 1.5 * breath, 0.0, 0.0), "XYZ")
    pbs["Hood_Back"].rotation_euler = Euler(_rad(-5.5 + 1.2 * breath, 0.0, 0.0), "XYZ")


def _build_sit_table_action(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> bpy.types.Action:
    """48-frame (2.0 s @ 24 fps) cyclic Klubovna card-table seated idle."""
    n_frames = 48
    act = _create_clean_action(arm_obj, "Sit_Table", n_frames)
    tracked = [pb.name for pb in arm_obj.pose.bones]

    for f in sorted(set(range(1, n_frames + 1, 2)) | {1, n_frames}):
        t = (f - 1) / (n_frames - 1)
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_sit_table_pose(arm_obj, phase_rad=2.0 * math.pi * t)
        _keyframe_bones(arm_obj, tracked, f)

    return act


def apply_walk_loop_pose(arm_obj: bpy.types.Object, phase_rad: float = 0.0) -> None:
    """Pose character at phase `phase_rad` (0..2pi) of a lively stylized 32-frame walk cycle."""
    pbs = arm_obj.pose.bones
    s1 = math.sin(phase_rad)
    c1 = math.cos(phase_rad)
    # Double-frequency bounce: lowest at contact (c1 = ±1), highest at passing (c1 = 0)
    bounce = -0.014 * math.cos(2.0 * phase_rad)

    hips_rest_mat3 = arm_obj.data.bones["Hips"].matrix_local.to_3x3()
    world_hip_off = Vector((0.012 * c1, 0.0, -0.012 + bounce))
    pbs["Hips"].location = hips_rest_mat3.inverted() @ world_hip_off
    pbs["Hips"].rotation_euler = Euler(_rad(3.0, -5.5 * c1, 3.0 * s1), "XYZ")

    pbs["Spine"].rotation_euler = Euler(_rad(2.5, 3.5 * c1, -2.0 * s1), "XYZ")
    pbs["Chest"].rotation_euler = Euler(_rad(2.0 - 1.5 * math.cos(2.0 * phase_rad), 5.5 * c1, -1.5 * s1), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(-2.0 + 1.5 * math.cos(2.0 * phase_rad), -4.0 * c1, 1.5 * s1), "XYZ")

    # Left leg leads at phase_rad = pi/2 (c1=0, s1=+1); at phase_rad = 0, c1=+1 is full Left-forward / Right-back stride!
    for side_tag, s, leg_ph in (("Left", 1.0, phase_rad), ("Right", -1.0, phase_rad + math.pi)):
        cp = math.cos(leg_ph)   # +1 = forward contact, -1 = back push-off
        sp = math.sin(leg_ph)   # +1 = planted stance, -1 = swing passing lift

        # Smooth knee bend: slight cushion in stance (~10 deg), lively lift during swing (~44 deg)
        swing_lift = max(0.0, -sp)
        stance_cush = max(0.0, sp)
        thigh_deg = -27.0 * cp - 10.0 * swing_lift
        knee_deg = 8.0 + 38.0 * (swing_lift ** 1.2) + 8.0 * stance_cush
        foot_deg = -12.0 * cp + 14.0 * swing_lift
        toe_deg = 16.0 * max(0.0, -cp) * max(0.0, sp + 0.3)

        pbs[f"{side_tag}UpperLeg"].rotation_euler = Euler(_rad(thigh_deg, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}LowerLeg"].rotation_euler = Euler(_rad(knee_deg, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}Foot"].rotation_euler = Euler(_rad(foot_deg, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}Toes"].rotation_euler = Euler(_rad(toe_deg, 0.0, 0.0), "XYZ")

        # Opposite arm swing (when Left leg is forward cp=+1, Right arm swings forward!)
        arm_cp = -cp
        ua_bone = arm_obj.data.bones[f"{side_tag}UpperArm"]
        la_bone = arm_obj.data.bones[f"{side_tag}LowerArm"]
        r_ua_w = Euler((math.radians(24.0 * arm_cp), math.radians(s * 14.0), 0.0), "XYZ").to_matrix()
        m_ua = ua_bone.matrix_local.to_3x3()
        pbs[f"{side_tag}UpperArm"].rotation_euler = (m_ua.inverted() @ r_ua_w @ m_ua).to_euler("XYZ")

        elbow_swing = 20.0 + 14.0 * max(0.0, arm_cp)
        r_la_w = Euler((math.radians(elbow_swing), 0.0, math.radians(-s * 6.0)), "XYZ").to_matrix()
        m_la = la_bone.matrix_local.to_3x3()
        pbs[f"{side_tag}LowerArm"].rotation_euler = (m_la.inverted() @ r_la_w @ m_la).to_euler("XYZ")
        _curl_hand_fingers(arm_obj, side_tag, 12.0, 10.0)

    # Playful secondary bounce on rear hood & drawstrings
    lag_2 = math.sin(2.0 * phase_rad - 0.7)
    pbs["Hood_Back"].rotation_euler = Euler(_rad(5.5 * lag_2, 0.0, 0.0), "XYZ")
    for s_tag in ("L", "R"):
        pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(_rad(5.0 * lag_2 - 4.0, 0.0, -3.5 * c1), "XYZ")
        pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(_rad(7.5 * math.sin(2.0 * phase_rad - 1.1), 0.0, -4.5 * c1), "XYZ")


def _build_walk_loop_action(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> bpy.types.Action:
    """32-frame (1.33 s @ 24 fps) lively stylized walk cycle."""
    n_frames = 32
    act = _create_clean_action(arm_obj, "Walk_Loop", n_frames)
    tracked = [pb.name for pb in arm_obj.pose.bones]

    for f in range(1, n_frames + 1):
        t = (f - 1) / (n_frames - 1)
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_walk_loop_pose(arm_obj, phase_rad=2.0 * math.pi * t)
        _keyframe_bones(arm_obj, tracked, f)

    return act


def apply_expression_shock(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> None:
    """Pose hilarious 'Shock' expression: Mouth_Shock=1, high arched brows, wide eyes staring down at a 13 card."""
    reset_rig_and_expressions(arm_obj, head_obj)
    pbs = arm_obj.pose.bones

    if head_obj.data.shape_keys is not None:
        head_obj.data.shape_keys.key_blocks["Mouth_Shock"].value = 1.0

    # Slight startled head recoil + downward card gaze
    pbs["Neck"].rotation_euler = Euler(_rad(-3.0, 0.0, 0.0), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(5.5, 2.5, -1.2), "XYZ")

    # Note: Eye local +X is (-1, 0, 0) (-X_world), so NEGATIVE rot_x pitches gaze DOWNWARD at the drawn card!
    pbs["LeftEye"].rotation_euler = Euler(_rad(-14.5, 0.0, -3.5), "XYZ")
    pbs["RightEye"].rotation_euler = Euler(_rad(-14.5, 0.0, 3.5), "XYZ")

    # High lifted & surprised arched eyebrows (lifting inner ends cleanly upward!)
    pbs["LeftEyebrow"].location = Vector((0.0, 0.0175, -0.0020))
    pbs["RightEyebrow"].location = Vector((0.0, 0.0175, -0.0020))
    pbs["LeftEyebrow"].rotation_euler = Euler(_rad(0.0, 0.0, -16.5), "XYZ")
    pbs["RightEyebrow"].rotation_euler = Euler(_rad(0.0, 0.0, 16.5), "XYZ")

    bpy.context.view_layer.update()


def apply_expression_suspicious(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> None:
    """Pose comedic 'Suspicious' expression: Mouth_Frown=1, lowered furrowed brows, sleek narrowed lids, side-eye."""
    reset_rig_and_expressions(arm_obj, head_obj)
    pbs = arm_obj.pose.bones

    if head_obj.data.shape_keys is not None:
        head_obj.data.shape_keys.key_blocks["Mouth_Frown"].value = 1.0

    # Subtle skeptical head turn & chin tuck while side-eyeing opponent
    pbs["Head"].rotation_euler = Euler(_rad(2.5, 7.5, -2.5), "XYZ")

    # Sideways suspicious glance (-15.5 deg yaw toward character's right / viewer's left!)
    pbs["LeftEye"].rotation_euler = Euler(_rad(-2.0, 0.0, -15.5), "XYZ")
    pbs["RightEye"].rotation_euler = Euler(_rad(-2.0, 0.0, -15.5), "XYZ")

    # Coaxial sleek narrowed eyelids (+35 deg upper -> +23 deg el, -33 deg lower -> -25 deg el: 0 pupil clip, 0 cheek bulge!)
    for side_tag in ("Left", "Right"):
        pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(35.0, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-33.0, 0.0, 0.0), "XYZ")

    # Lowered, furrowed eyebrows hugging cleanly over narrowed lids
    pbs["LeftEyebrow"].location = Vector((-0.003, -0.0085, -0.0010))
    pbs["RightEyebrow"].location = Vector((0.003, -0.0100, -0.0010))
    pbs["LeftEyebrow"].rotation_euler = Euler(_rad(0.0, 0.0, 6.0), "XYZ")
    pbs["RightEyebrow"].rotation_euler = Euler(_rad(0.0, 0.0, -7.5), "XYZ")

    bpy.context.view_layer.update()


def build_core_animations(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> Dict[str, bpy.types.Action]:
    """Create `Idle_Stand`, `Sit_Table`, and `Walk_Loop` @ 24 fps and push them cleanly onto NLA tracks."""
    scene = bpy.context.scene
    scene.render.fps = 24
    scene.render.fps_base = 1.0

    if arm_obj.animation_data is not None:
        for tr in list(arm_obj.animation_data.nla_tracks):
            arm_obj.animation_data.nla_tracks.remove(tr)

    actions: Dict[str, bpy.types.Action] = {
        "Idle_Stand": _build_idle_stand_action(arm_obj, head_obj),
        "Sit_Table": _build_sit_table_action(arm_obj, head_obj),
        "Walk_Loop": _build_walk_loop_action(arm_obj, head_obj),
    }

    # Clear active action and push each action onto its own dedicated named NLA track for glTF 2.0 export!
    arm_obj.animation_data.action = None
    for act_name, act in actions.items():
        track = arm_obj.animation_data.nla_tracks.new()
        track.name = act_name
        strip = track.strips.new(act_name, 1, act)
        strip.name = act_name
        if hasattr(act, "slots") and len(act.slots) > 0 and hasattr(strip, "action_slot"):
            strip.action_slot = act.slots[0]
        track.mute = False

    # Leave armature in clean rest pose when NLA is muted for skinning/export, or mute tracks until export
    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = True
    reset_rig_and_expressions(arm_obj, head_obj)
    return actions
