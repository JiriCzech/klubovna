"""Core Cyclic Character Animations @ 24 fps & Facial Expression Poses (`animations.py`).

Generates 3 cyclic glTF-ready NLA Actions on `Char_Armature`:
  1. `Idle_Stand` (48 frames - relaxed standing posture, soft elbows, palms inward, natural blink)
  2. `Sit_Table`  (48 frames - seated at 0.75 m Klubovna card table, feet flat on Z = 0.0, relaxed palms down-inward)
  3. `Walk_Loop`  (32 frames - lively stylized stride with clear contralateral arm swing & natural elbow bend)
Plus reusable facial pose helpers (`apply_expression_shock`, `apply_expression_suspicious`, `reset_rig_and_expressions`).
"""

import math
from typing import Dict, List, Tuple
import bpy
from mathutils import Euler, Matrix, Vector


def _rad(deg_x: float, deg_y: float = 0.0, deg_z: float = 0.0) -> Tuple[float, float, float]:
    return (math.radians(deg_x), math.radians(deg_y), math.radians(deg_z))


def _orient_bone_world(
    arm_obj: bpy.types.Object,
    bone_name: str,
    target_y_world: Vector,
    target_z_world: Vector,
) -> None:
    """Orient `pose.bones[bone_name]` cleanly in armature space so local +Y aligns with
    `target_y_world` (bone length) and local +Z aligns with `target_z_world` (dorsal / back of hand).

    Completely eliminates rest-pose pronation/A-pose roll drift on Left & Right limbs!
    """
    bpy.context.view_layer.update()
    pb = arm_obj.pose.bones[bone_name]

    y_ax = target_y_world.normalized()
    z_proj = target_z_world - y_ax * target_z_world.dot(y_ax)
    if z_proj.length < 1e-5:
        fallback = Vector((1.0, 0.0, 0.0)) if abs(y_ax.x) < 0.8 else Vector((0.0, 0.0, 1.0))
        z_proj = fallback - y_ax * fallback.dot(y_ax)
    z_ax = z_proj.normalized()
    x_ax = y_ax.cross(z_ax).normalized()
    z_ax = x_ax.cross(y_ax).normalized()

    r_target_w = Matrix((x_ax, y_ax, z_ax)).transposed()  # Columns = [x_ax, y_ax, z_ax]
    # Current bone orientation when local rotation is Identity (accounts for posed parent chain!)
    cur_local_rot = pb.rotation_euler.to_matrix()
    base_world_rot = pb.matrix.to_3x3() @ cur_local_rot.inverted()
    r_local = base_world_rot.inverted() @ r_target_w
    pb.rotation_euler = r_local.to_euler("XYZ")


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


def _curl_hand_fingers(
    arm_obj: bpy.types.Object,
    side_tag: str,
    base_curl_deg: float = 24.0,
    thumb_deg: float = 10.0,
    thumb_adduct_deg: float = 6.0,
) -> None:
    """Apply natural progressive inward palm curl to all 5 fingers (10 bones per hand).

    Note: In our right-handed finger frames (+Y = along finger, +Z = dorsal / nail normal),
    +X x +Y = +Z (dorsal), so NEGATIVE rot_x curls fingers & opposed thumb INWARD toward the palm!
    On ThumbProximal, `s_sign * thumb_adduct_deg` around local +Z gently tucks the thumb forward/inward
    along the radial border of the palm toward the Index finger.
    """
    s_sign = 1.0 if side_tag == "Left" else -1.0
    # Progressive gentle arc from Index (slightly looser) to Little (slightly more curled)
    finger_scales = (
        ("Index", 0.84),
        ("Middle", 0.96),
        ("Ring", 1.08),
        ("Little", 1.20),
    )
    for fname, f_scale in finger_scales:
        pb_p = arm_obj.pose.bones.get(f"{side_tag}{fname}Proximal")
        pb_i = arm_obj.pose.bones.get(f"{side_tag}{fname}Intermediate")
        if pb_p is not None:
            pb_p.rotation_euler = Euler(_rad(-base_curl_deg * 0.92 * f_scale, 0.0, 0.0), "XYZ")
        if pb_i is not None:
            pb_i.rotation_euler = Euler(_rad(-base_curl_deg * 1.10 * f_scale, 0.0, 0.0), "XYZ")

    # Opposable thumb: soft C-arc curving gently forward & inward toward palm/index (never a downward hook!)
    pb_tp = arm_obj.pose.bones.get(f"{side_tag}ThumbProximal")
    pb_td = arm_obj.pose.bones.get(f"{side_tag}ThumbDistal")
    if pb_tp is not None:
        pb_tp.rotation_euler = Euler(_rad(-thumb_deg * 0.55, 0.0, s_sign * thumb_adduct_deg), "XYZ")
    if pb_td is not None:
        pb_td.rotation_euler = Euler(_rad(-thumb_deg * 0.85, 0.0, 0.0), "XYZ")


def _keyframe_bones(
    arm_obj: bpy.types.Object,
    bone_names: List[str],
    frame: int,
    key_loc_bones: Tuple[str, ...] = ("Hips",),
) -> None:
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


def apply_idle_stand_pose(arm_obj: bpy.types.Object, phase_rad: float = 0.0, blink_w: float = 0.0) -> None:
    """Pose character in relaxed standing idle: clear side gap, ~14 deg elbows, palms inward, thumbs forward."""
    pbs = arm_obj.pose.bones
    breath = math.sin(phase_rad)
    sway = math.sin(phase_rad + 0.6)

    # Hips: local +Y is up (+Z_world), local +X is +X_world, local +Z is -Y_world
    pbs["Hips"].location = Vector((0.006 * sway, -0.004 * abs(breath), 0.0))
    pbs["Hips"].rotation_euler = Euler(_rad(0.0, 1.2 * sway, 1.4 * sway), "XYZ")

    pbs["Spine"].rotation_euler = Euler(_rad(1.4 + 1.3 * breath, -0.8 * sway, -0.8 * sway), "XYZ")
    pbs["Chest"].rotation_euler = Euler(_rad(-1.0 - 1.7 * breath, -1.0 * sway, 0.0), "XYZ")
    pbs["Neck"].rotation_euler = Euler(_rad(0.8 * breath, 0.0, 0.0), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(0.6 * breath, 2.5 * math.sin(phase_rad - 0.4), -1.2 * sway), "XYZ")

    # Relaxed hanging arms with comfortable side gap from hoodie torso, ~14 deg soft elbow bend,
    # palms naturally facing inward toward thighs and thumbs pointing forward (-Y)!
    pbs["LeftShoulder"].rotation_euler = Euler(_rad(0.0, 0.0, -1.5 + 1.0 * breath), "XYZ")
    pbs["RightShoulder"].rotation_euler = Euler(_rad(0.0, 0.0, 1.5 - 1.0 * breath), "XYZ")
    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        # Distribute 38-deg rest-pose pronation compensation smoothly: UpperArm (~50%) + LowerArm (~40%) + Hand (~10%)!
        ua_dir = Vector((s * (0.24 + 0.015 * breath), 0.02, -0.97))
        ua_dorsal = Vector((s * 0.86, -0.50, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}UpperArm", ua_dir, ua_dorsal)

        # ~14-15 deg soft natural elbow bend forward (-Y), clear of hips, zero single-joint twist!
        la_dir = Vector((s * 0.12, -0.24 - 0.02 * breath, -0.96))
        la_dorsal = Vector((s * 0.96, -0.22, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}LowerArm", la_dir, la_dorsal)

        # Palm faces smoothly inward toward thigh (-s, 0, 0), thumb points forward (-Y)
        hd_dir = Vector((s * 0.05, -0.26, -0.965))
        hd_dorsal = Vector((s * 0.96, -0.24, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}Hand", hd_dir, hd_dorsal)
        _curl_hand_fingers(
            arm_obj, side_tag, base_curl_deg=23.0 + 1.5 * breath, thumb_deg=9.0, thumb_adduct_deg=5.5
        )

    # Subtle knee softness
    pbs["LeftUpperLeg"].rotation_euler = Euler(_rad(-2.5, 0.0, 1.2 * sway), "XYZ")
    pbs["RightUpperLeg"].rotation_euler = Euler(_rad(-2.5, 0.0, 1.2 * sway), "XYZ")
    pbs["LeftLowerLeg"].rotation_euler = Euler(_rad(5.0, 0.0, 0.0), "XYZ")
    pbs["RightLowerLeg"].rotation_euler = Euler(_rad(5.0, 0.0, 0.0), "XYZ")
    pbs["LeftFoot"].rotation_euler = Euler(_rad(-2.5, 0.0, 0.0), "XYZ")
    pbs["RightFoot"].rotation_euler = Euler(_rad(-2.5, 0.0, 0.0), "XYZ")

    # Coaxial blink (+/-58 deg closes upper & lower eyelids cleanly at equator)
    for side_tag in ("Left", "Right"):
        pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(58.0 * blink_w, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-58.0 * blink_w, 0.0, 0.0), "XYZ")

    # Gentle drawstring & hood follow-through (Drawstring +rot_x swings FORWARD -Y away from chest -> NEVER < 0!)
    pbs["Hood_Back"].rotation_euler = Euler(_rad(1.8 * math.sin(phase_rad - 0.8), 0.0, 0.0), "XYZ")
    for s_tag in ("L", "R"):
        pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(
            _rad(1.8 + 1.4 * math.sin(phase_rad - 0.5), 0.0, 1.2 * sway), "XYZ"
        )
        pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(
            _rad(2.0 + 1.6 * math.sin(phase_rad - 0.9), 0.0, 1.5 * sway), "XYZ"
        )


def _build_idle_stand_action(arm_obj: bpy.types.Object, head_obj: bpy.types.Object) -> bpy.types.Action:
    """48-frame (2.0 s @ 24 fps) breathing idle with relaxed arms, subtle sway & natural blink."""
    n_frames = 48
    act = _create_clean_action(arm_obj, "Idle_Stand", n_frames)
    tracked = [pb.name for pb in arm_obj.pose.bones]

    sample_frames = sorted(set(range(1, n_frames + 1, 2)) | {1, 25, 27, 28, 29, 31, n_frames})
    for f in sample_frames:
        t = (f - 1) / (n_frames - 1)
        blink_w = math.exp(-(((f - 28.0) / 2.0) ** 2))
        if blink_w < 0.02:
            blink_w = 0.0
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_idle_stand_pose(arm_obj, phase_rad=2.0 * math.pi * t, blink_w=blink_w)
        _keyframe_bones(arm_obj, tracked, f)

    return act


def apply_sit_table_pose(arm_obj: bpy.types.Object, phase_rad: float = 0.0) -> None:
    """Pose character seated on chair (Hips Z ~ 0.462 m, soles flat on Z = 0.0, relaxed palms down-inward over 0.75 m table)."""
    pbs = arm_obj.pose.bones
    breath = math.sin(phase_rad)
    glance = math.sin(phase_rad - 0.5)

    # Lower Hips to Z ~ 0.462 m so vertical shins land sneaker soles dead-flat on Z = 0.000 m (unchanged from v1!)
    hips_rest_mat3 = arm_obj.data.bones["Hips"].matrix_local.to_3x3()
    world_hip_offset = Vector((0.0, 0.030, -0.236 + 0.002 * breath))
    pbs["Hips"].location = hips_rest_mat3.inverted() @ world_hip_offset
    pbs["Hips"].rotation_euler = Euler(_rad(-3.0, 0.0, 0.0), "XYZ")

    # Engaged cozy forward lean toward the card table (unchanged from v1!)
    pbs["Spine"].rotation_euler = Euler(_rad(7.5 + 1.2 * breath, 0.0, 0.0), "XYZ")
    pbs["Chest"].rotation_euler = Euler(_rad(6.5 + 1.4 * breath, 2.0 * glance, 0.0), "XYZ")
    pbs["Neck"].rotation_euler = Euler(_rad(-4.5, 0.0, 0.0), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(-2.5 + 1.0 * breath, 5.5 * glance, -1.8 * glance), "XYZ")

    # Seated legs: thighs horizontal forward (-Y), knees ~90 deg, sneaker soles flat on Z = 0.0 (unchanged from v1!)
    pbs["LeftUpperLeg"].rotation_euler = Euler(_rad(-74.5, -4.5, -5.0), "XYZ")
    pbs["RightUpperLeg"].rotation_euler = Euler(_rad(-74.5, 4.5, 5.0), "XYZ")
    pbs["LeftLowerLeg"].rotation_euler = Euler(_rad(78.5, 0.0, 0.0), "XYZ")
    pbs["RightLowerLeg"].rotation_euler = Euler(_rad(78.5, 0.0, 0.0), "XYZ")
    pbs["LeftFoot"].rotation_euler = Euler(_rad(-1.0, 0.0, 3.0), "XYZ")
    pbs["RightFoot"].rotation_euler = Euler(_rad(-1.0, 0.0, -3.0), "XYZ")

    # Same forearm height & reach over 0.75 m table, polished with relaxed palms facing softly DOWN & INWARD!
    pbs["LeftShoulder"].rotation_euler = Euler(_rad(2.0, 0.0, -4.5), "XYZ")
    pbs["RightShoulder"].rotation_euler = Euler(_rad(2.0, 0.0, 4.5), "XYZ")
    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        # Distribute tabletop pronation roll smoothly across UpperArm + LowerArm + Hand -> zero elbow/wrist pinch!
        ua_dir = Vector((s * 0.22, -0.18 - 0.02 * breath, -0.96))
        ua_dorsal = Vector((s * 0.74, -0.30, 0.60))
        _orient_bone_world(arm_obj, f"{side_tag}UpperArm", ua_dir, ua_dorsal)

        # Forearm horizontal forward over 0.75 m tabletop; dorsal smoothly angled up-out so palm faces down-inward!
        la_dir = Vector((-s * 0.32, -0.95, 0.02 + 0.02 * breath))
        la_dorsal = Vector((s * 0.50, 0.0, 0.87))
        _orient_bone_world(arm_obj, f"{side_tag}LowerArm", la_dir, la_dorsal)

        # Hand rests comfortably at table edge: dorsal = (s*0.42, 0, +0.91) -> palm (-Z) faces ~65 deg DOWN & ~25 deg INWARD!
        hd_dir = Vector((-s * 0.24, -0.96, -0.12))
        hd_dorsal = Vector((s * 0.44, 0.0, 0.90))
        _orient_bone_world(arm_obj, f"{side_tag}Hand", hd_dir, hd_dorsal)
        _curl_hand_fingers(arm_obj, side_tag, base_curl_deg=25.0, thumb_deg=6.5, thumb_adduct_deg=-3.5)

    # Subtle focused card-player squint & eye scan
    squint = 0.5 + 0.5 * math.sin(phase_rad + 0.8)
    for side_tag in ("Left", "Right"):
        pbs[f"{side_tag}Eye"].rotation_euler = Euler(_rad(-9.0, 0.0, -6.0 * glance), "XYZ")
        pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(20.0 + 8.0 * squint, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-18.0 - 6.0 * squint, 0.0, 0.0), "XYZ")

    # Natural gravity drape on hoodie drawstrings when leaning forward:
    # Drawstring +X_bone = -X_world, so POSITIVE rot_x swings tips FORWARD (-Y) away from the tilted chest!
    for s_tag in ("L", "R"):
        pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(_rad(7.5 + 1.4 * breath, 0.0, 0.0), "XYZ")
        pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(_rad(3.5 + 1.0 * breath, 0.0, 0.0), "XYZ")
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
    """Pose character at phase `phase_rad` (0..2pi) of lively 32-frame walk cycle with energetic contralateral arm swing."""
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

    # Left leg leads at phase_rad = 0 (c1=+1: Left leg forward, Right arm swinging cleanly FORWARD!)
    for side_tag, s, leg_ph in (("Left", 1.0, phase_rad), ("Right", -1.0, phase_rad + math.pi)):
        cp = math.cos(leg_ph)   # +1 = forward leg contact, -1 = rear leg push-off
        sp = math.sin(leg_ph)   # +1 = planted stance, -1 = swing passing lift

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

        # Energetic contralateral arm swing (arm_cp = +1 -> arm forward -Y; arm_cp = -1 -> arm back +Y)
        arm_cp = -cp
        # Natural clavicle protraction/retraction (~4.5 deg rot_z in arm-swing direction) splits the shoulder/armpit
        # bend across two joints (Shoulder + UpperArm) without over-retracting on backswing!
        pbs[f"{side_tag}Shoulder"].rotation_euler = Euler(_rad(-1.0, 0.0, -s * 4.5 * arm_cp), "XYZ")

        # Natural baggy-hoodie side clearance (~19.3 deg from vertical = +5.4 deg relaxed gap vs tight 13.9 deg)
        # and balanced swing (+27 deg forward / -19.5 deg back) -> lively stride with zero underarm crushing under LBS!
        ua_pitch = math.radians(23.25 * arm_cp + 3.75)  # +27.0 deg forward (-Y), -19.5 deg backward (+Y)
        ua_out = 0.330 - 0.035 * max(0.0, arm_cp)       # ~19.3 deg on backswing, ~17.2 deg on forward swing
        ua_vert_len = math.sqrt(max(0.01, 1.0 - ua_out * ua_out))
        ua_dir = Vector((s * ua_out, -ua_vert_len * math.sin(ua_pitch), -ua_vert_len * math.cos(ua_pitch)))
        ua_dorsal = Vector((s * 0.88, -0.46, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}UpperArm", ua_dir, ua_dorsal)

        # Always bent at elbow (~17 deg at rear peak -> ~38 deg at forward swing peak, NEVER locked straight!)
        elbow_bend = math.radians(26.5 + 11.5 * arm_cp)
        la_pitch = ua_pitch + elbow_bend
        la_out = 0.22 - 0.14 * max(0.0, arm_cp)  # Gently swings slightly inward in front of hip on forward swing
        la_vert_len = math.sqrt(max(0.01, 1.0 - la_out * la_out))
        la_dir = Vector((s * la_out, -la_vert_len * math.sin(la_pitch), -la_vert_len * math.cos(la_pitch)))
        # Dorsal faces cleanly OUTWARD (+s, 0, 0) -> palm faces INWARD toward thigh, thumb points FORWARD (-Y)!
        la_dorsal = Vector((s * 0.97, -0.18, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}LowerArm", la_dir, la_dorsal)

        # Hand continues forearm smoothly (tiny <6 deg local wrist delta -> zero wrist twist/offset inside cuff!)
        hd_pitch = la_pitch - math.radians(3.0)
        hd_out = 0.16 - 0.11 * max(0.0, arm_cp)
        hd_vert_len = math.sqrt(max(0.01, 1.0 - hd_out * hd_out))
        hd_dir = Vector((s * hd_out, -hd_vert_len * math.sin(hd_pitch), -hd_vert_len * math.cos(hd_pitch)))
        hd_dorsal = Vector((s * 0.97, -0.20, 0.0))
        _orient_bone_world(arm_obj, f"{side_tag}Hand", hd_dir, hd_dorsal)
        _curl_hand_fingers(
            arm_obj, side_tag, base_curl_deg=25.0 + 3.0 * max(0.0, arm_cp), thumb_deg=10.0, thumb_adduct_deg=6.5
        )

    # Playful secondary bounce on rear hood & drawstrings (+rot_x >= +0.5 deg -> swings forward/sideways, NEVER into chest!)
    lag_2 = math.sin(2.0 * phase_rad - 0.7)
    pbs["Hood_Back"].rotation_euler = Euler(_rad(5.5 * lag_2, 0.0, 0.0), "XYZ")
    for s_tag in ("L", "R"):
        pbs[f"Drawstring_{s_tag}_01"].rotation_euler = Euler(_rad(4.2 + 3.4 * lag_2, 0.0, -3.2 * c1), "XYZ")
        pbs[f"Drawstring_{s_tag}_02"].rotation_euler = Euler(
            _rad(4.8 + 4.0 * math.sin(2.0 * phase_rad - 1.1), 0.0, -4.2 * c1), "XYZ"
        )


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

    pbs["Neck"].rotation_euler = Euler(_rad(-3.0, 0.0, 0.0), "XYZ")
    pbs["Head"].rotation_euler = Euler(_rad(5.5, 2.5, -1.2), "XYZ")

    pbs["LeftEye"].rotation_euler = Euler(_rad(-14.5, 0.0, -3.5), "XYZ")
    pbs["RightEye"].rotation_euler = Euler(_rad(-14.5, 0.0, 3.5), "XYZ")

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

    pbs["Head"].rotation_euler = Euler(_rad(2.5, 7.5, -2.5), "XYZ")

    pbs["LeftEye"].rotation_euler = Euler(_rad(-2.0, 0.0, -15.5), "XYZ")
    pbs["RightEye"].rotation_euler = Euler(_rad(-2.0, 0.0, -15.5), "XYZ")

    for side_tag in ("Left", "Right"):
        pbs[f"{side_tag}EyelidUpper"].rotation_euler = Euler(_rad(35.0, 0.0, 0.0), "XYZ")
        pbs[f"{side_tag}EyelidLower"].rotation_euler = Euler(_rad(-33.0, 0.0, 0.0), "XYZ")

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

    arm_obj.animation_data.action = None
    for act_name, act in actions.items():
        track = arm_obj.animation_data.nla_tracks.new()
        track.name = act_name
        strip = track.strips.new(act_name, 1, act)
        strip.name = act_name
        if hasattr(act, "slots") and len(act.slots) > 0 and hasattr(strip, "action_slot"):
            strip.action_slot = act.slots[0]
        track.mute = False

    for tr in arm_obj.animation_data.nla_tracks:
        tr.mute = True
    reset_rig_and_expressions(arm_obj, head_obj)
    return actions
