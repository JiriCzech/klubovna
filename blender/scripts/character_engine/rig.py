"""Humanoid, Facial & Spring-Bone Rigging + Mouth Shape Keys (`rig.py`).

100% compatible with Godot 4.7.2 `SkeletonProfileHumanoid` + `SpringBoneSimulator3D`.
Leaves approved base character & hero wardrobe geometry untouched.
"""

import math
from typing import Dict, Iterable, List, Optional, Sequence, Set, Tuple
import bpy
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

from .config import CharacterSpec
from .base_body import _compute_thumb_frame, _project_front_y_on_head, _rotate_around_axis


HUMANOID_CORE_BONES: Tuple[str, ...] = (
    "Hips",
    "Spine",
    "Chest",
    "Neck",
    "Head",
    "LeftShoulder",
    "LeftUpperArm",
    "LeftLowerArm",
    "LeftHand",
    "RightShoulder",
    "RightUpperArm",
    "RightLowerArm",
    "RightHand",
    "LeftUpperLeg",
    "LeftLowerLeg",
    "LeftFoot",
    "LeftToes",
    "RightUpperLeg",
    "RightLowerLeg",
    "RightFoot",
    "RightToes",
)

FACIAL_BONES: Tuple[str, ...] = (
    "LeftEye",
    "RightEye",
    "LeftEyelidUpper",
    "LeftEyelidLower",
    "RightEyelidUpper",
    "RightEyelidLower",
    "LeftEyebrow",
    "RightEyebrow",
)

SPRING_BONES: Tuple[str, ...] = (
    "Hood_Back",
    "Drawstring_L_01",
    "Drawstring_L_02",
    "Drawstring_R_01",
    "Drawstring_R_02",
)


def normalize_mesh_transforms(objects: Iterable[bpy.types.Object]) -> None:
    """Bake object-level transforms into mesh data so every rigged mesh has Origin=(0,0,0), Rot=0, Scale=1."""
    # Force depsgraph evaluation first so freshly created objects (e.g. `Outfit_Hoodie_Drawstrings`)
    # have up-to-date `matrix_world` reflecting their `location`/`rotation`/`scale`!
    bpy.context.view_layer.update()
    ident = Matrix.Identity(4)
    for obj in objects:
        if obj is None or obj.type != "MESH":
            continue
        mw = obj.matrix_world.copy()
        if mw != ident:
            obj.data.transform(mw)
            obj.data.update()
            obj.matrix_world = ident.copy()
    bpy.context.view_layer.update()


def _select_only(active_obj: bpy.types.Object, extra_objs: Sequence[bpy.types.Object] = ()) -> None:
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    for o in extra_objs:
        o.select_set(True)
    active_obj.select_set(True)
    bpy.context.view_layer.objects.active = active_obj


def _enforce_max_4_influences(obj: bpy.types.Object) -> None:
    """Guarantee <= 4 normalized positive bone weights per vertex (ignoring `_Mask_*` helper groups)."""
    mesh = obj.data
    n_groups = len(obj.vertex_groups)
    if n_groups == 0:
        return
    mask_gids = {vg.index for vg in obj.vertex_groups if vg.name.startswith("_Mask_")}

    for v in mesh.vertices:
        raw = [
            (g.group, max(0.0, g.weight))
            for g in v.groups
            if g.weight > 1e-5 and g.group < n_groups and g.group not in mask_gids
        ]
        if not raw:
            continue
        raw.sort(key=lambda item: item[1], reverse=True)
        top4 = raw[:4]
        total = sum(w for _, w in top4)
        if total <= 1e-8:
            continue
        keep_ids = {gid for gid, _ in top4} | mask_gids
        for g in list(v.groups):
            if g.group not in keep_ids:
                obj.vertex_groups[g.group].remove([v.index])
        for gid, w in top4:
            obj.vertex_groups[gid].add([v.index], w / total, "REPLACE")


def _assign_rigid_bone(
    obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    bone_name: str,
) -> None:
    """Bind `obj` 100% rigidly (weight = 1.0) to a single deformation bone."""
    obj.vertex_groups.clear()
    vg = obj.vertex_groups.new(name=bone_name)
    all_ids = [v.index for v in obj.data.vertices]
    if all_ids:
        vg.add(all_ids, 1.0, "REPLACE")
    _attach_armature_modifier(obj, arm_obj)


def _attach_armature_modifier(obj: bpy.types.Object, arm_obj: bpy.types.Object) -> None:
    """Parent `obj` to `arm_obj` and place `Armature` modifier ABOVE `Subdivision`."""
    obj.parent = arm_obj
    obj.matrix_parent_inverse = arm_obj.matrix_world.inverted()

    arm_mod = None
    for m in obj.modifiers:
        if m.type == "ARMATURE":
            arm_mod = m
            break
    if arm_mod is None:
        arm_mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    arm_mod.object = arm_obj
    arm_mod.use_vertex_groups = True
    arm_mod.use_bone_envelopes = False

    # Move Armature to index 0 (before Subdivision Surface) for smooth joint bending!
    idx = obj.modifiers.find(arm_mod.name)
    if idx > 0:
        _select_only(obj)
        bpy.ops.object.modifier_move_to_index(modifier=arm_mod.name, index=0)


def create_char_armature(
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    drawstring_spines: Optional[Dict[str, Dict[str, Vector]]] = None,
) -> bpy.types.Object:
    """Create `Char_Armature` at (0,0,0) with SkeletonProfileHumanoid + Facial + Spring bones."""
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")

    arm_data = bpy.data.armatures.new("Char_Armature_Data")
    arm_data.display_type = "OCTAHEDRAL"
    arm_obj = bpy.data.objects.new("Char_Armature", arm_data)
    arm_obj.location = (0.0, 0.0, 0.0)
    arm_obj.rotation_euler = (0.0, 0.0, 0.0)
    arm_obj.scale = (1.0, 1.0, 1.0)
    collection.objects.link(arm_obj)

    _select_only(arm_obj)
    bpy.ops.object.mode_set(mode="EDIT")
    ebones = arm_data.edit_bones

    def _add_bone(
        name: str,
        head: Tuple[float, float, float],
        tail: Tuple[float, float, float],
        z_axis_hint: Tuple[float, float, float],
        parent_name: Optional[str] = None,
        connected: bool = False,
        deform: bool = True,
    ) -> bpy.types.EditBone:
        eb = ebones.new(name)
        eb.head = Vector(head)
        eb.tail = Vector(tail)
        eb.align_roll(Vector(z_axis_hint))
        eb.use_deform = deform
        if parent_name is not None:
            eb.parent = ebones[parent_name]
            eb.use_connect = connected
        return eb

    # --- 1. Spine, Neck & Head (local +X = +X_world so +rot_x pitches forward toward -Y) ---
    _add_bone("Hips", (0.0, 0.002, spec.hip_joint_z), (0.0, -0.004, 0.815), (0.0, -1.0, 0.0), None, False)
    _add_bone("Spine", (0.0, -0.004, 0.815), (0.0, -0.004, 0.960), (0.0, -1.0, 0.0), "Hips", True)
    _add_bone("Chest", (0.0, -0.004, 0.960), (0.0, 0.008, 1.155), (0.0, -1.0, 0.0), "Spine", True)
    _add_bone("Neck", (0.0, 0.008, 1.155), (0.0, 0.014, 1.235), (0.0, -1.0, 0.0), "Chest", True)
    _add_bone("Head", (0.0, 0.014, 1.235), (0.0, 0.000, 1.540), (0.0, -1.0, 0.0), "Neck", True)

    # --- 2. Facial Bones (parented to Head) ---
    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        ex, ey, ez = s * spec.eye_spacing_half, spec.eye_center_y, spec.eye_z
        # Eye bone points purely forward (-Y); z_hint=(0,0,1) -> +rot_x looks DOWN, +rot_z looks LEFT (+X)
        _add_bone(f"{side_tag}Eye", (ex, ey, ez), (ex, ey - 0.040, ez), (0.0, 0.0, 1.0), "Head", False)
        # Eyelids pivot at exact eyeball center! local +X = (+1, 0, 0):
        # Upper: +rot_x closes lid downward; Lower: -rot_x raises lid upward!
        _add_bone(f"{side_tag}EyelidUpper", (ex, ey, ez), (ex, ey, ez + 0.036), (0.0, -1.0, 0.0), "Head", False)
        _add_bone(f"{side_tag}EyelidLower", (ex, ey, ez), (ex, ey, ez - 0.036), (0.0, 1.0, 0.0), "Head", False)
        # Eyebrow pivot on forehead surface; local +Y = +Z_world (up), local +Z = -Y_world (forward)
        bx, by, bz = s * 0.0546, -0.1435, 1.4031
        _add_bone(f"{side_tag}Eyebrow", (bx, by, bz), (bx, by, bz + 0.030), (0.0, -1.0, 0.0), "Head", False)

    # --- 3. Secondary Spring Bones for Godot `SpringBoneSimulator3D` (parented to Chest) ---
    # Align `Drawstring_L/R_01 -> 02` dead-center onto the BVH-offset curved drawstring spine!
    _add_bone("Hood_Back", (0.0, 0.095, 1.168), (0.0, 0.205, 1.148), (0.0, 0.0, 1.0), "Chest", False)
    if drawstring_spines is not None and "L" in drawstring_spines and "R" in drawstring_spines:
        l_h, l_m, l_t = drawstring_spines["L"]["head"], drawstring_spines["L"]["mid"], drawstring_spines["L"]["tail"]
        r_h, r_m, r_t = drawstring_spines["R"]["head"], drawstring_spines["R"]["mid"], drawstring_spines["R"]["tail"]
    else:
        l_h, l_m, l_t = Vector((0.033, -0.146, 1.152)), Vector((0.035, -0.172, 1.0785)), Vector((0.033, -0.180, 1.005))
        r_h, r_m, r_t = Vector((-0.033, -0.146, 1.152)), Vector((-0.035, -0.172, 1.085)), Vector((-0.033, -0.180, 1.018))
    _add_bone("Drawstring_L_01", tuple(l_h), tuple(l_m), (0.0, -1.0, 0.0), "Chest", False)
    _add_bone("Drawstring_L_02", tuple(l_m), tuple(l_t), (0.0, -1.0, 0.0), "Drawstring_L_01", True)
    _add_bone("Drawstring_R_01", tuple(r_h), tuple(r_m), (0.0, -1.0, 0.0), "Chest", False)
    _add_bone("Drawstring_R_02", tuple(r_m), tuple(r_t), (0.0, -1.0, 0.0), "Drawstring_R_01", True)

    # --- 4. Arms & 5-Fingered Hands (exact match to base_body.py arm & finger centerlines) ---
    ang_rad = math.radians(spec.arm_angle_deg)
    total_arm_len = spec.upper_arm_length + spec.forearm_length
    col_widths = [0.39, 0.15, 0.39, 0.15, 0.38, 0.15, 0.39]
    u_nodes = [-1.0]
    for cw in col_widths:
        u_nodes.append(u_nodes[-1] + cw)

    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        sh_origin = Vector((s * (spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020))
        arm_dir = Vector((s * math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
        base_dorsal = Vector((s * math.cos(ang_rad), 0.0, math.sin(ang_rad))).normalized()
        base_pinky = Vector((0.0, 1.0, 0.0))
        max_pron_rad = math.radians(spec.wrist_pronation_deg) * (-s)

        elbow_pt = sh_origin + arm_dir * spec.upper_arm_length + Vector((0.0, 0.014, 0.0))
        wrist_pt = sh_origin + arm_dir * total_arm_len + Vector((0.0, -0.018, 0.0))

        # Pronated wrist & hand basis matching base_body.py
        p_dorsal = _rotate_around_axis(base_dorsal, arm_dir, max_pron_rad).normalized()
        p_pinky = _rotate_around_axis(base_pinky, arm_dir, max_pron_rad).normalized()
        curl_10 = math.radians(10.0)
        wrist_dorsal = (p_dorsal * math.cos(curl_10) + arm_dir * math.sin(curl_10)).normalized()

        hand_curl = math.radians(16.0)
        hand_dir = (arm_dir * math.cos(hand_curl) - wrist_dorsal * math.sin(hand_curl)).normalized()
        hand_dorsal = (wrist_dorsal * math.cos(hand_curl) + arm_dir * math.sin(hand_curl)).normalized()
        knuckle_center = wrist_pt + hand_dir * spec.palm_length + p_pinky * (-0.002)

        _add_bone(
            f"{side_tag}Shoulder",
            (s * 0.062, 0.006, 1.138),
            tuple(sh_origin),
            (0.0, 0.0, 1.0),
            "Chest",
            False,
        )
        _add_bone(
            f"{side_tag}UpperArm",
            tuple(sh_origin),
            tuple(elbow_pt),
            tuple(base_dorsal),
            f"{side_tag}Shoulder",
            True,
        )
        _add_bone(
            f"{side_tag}LowerArm",
            tuple(elbow_pt),
            tuple(wrist_pt),
            tuple(wrist_dorsal),
            f"{side_tag}UpperArm",
            True,
        )
        _add_bone(
            f"{side_tag}Hand",
            tuple(wrist_pt),
            tuple(knuckle_center),
            tuple(hand_dorsal),
            f"{side_tag}LowerArm",
            True,
        )

        # 4 Fingers (Index, Middle, Ring, Little) - 2 phalanges each (`Proximal`, `Intermediate`)
        finger_defs = [
            ("Index", 0, 0.93, -4.5, 25.0),
            ("Middle", 2, 1.00, -0.5, 28.0),
            ("Ring", 4, 0.94, 3.0, 30.0),
            ("Little", 6, 0.80, 6.5, 33.0),
        ]
        for fname, q_idx, len_mult, splay_deg, total_curl_deg in finger_defs:
            u_mid = 0.5 * (u_nodes[q_idx] + u_nodes[q_idx + 1])
            c0 = knuckle_center + p_pinky * (spec.palm_half_width * u_mid)
            f_len = spec.finger_base_length * len_mult
            splay_r = math.radians(splay_deg)
            f_base_dir = (hand_dir * math.cos(splay_r) + p_pinky * math.sin(splay_r)).normalized()

            pts_f = [c0]
            c_cur = c0
            for step in range(1, 5):
                frac = step / 4.0
                sc = math.radians(total_curl_deg * frac)
                seg_dir = (f_base_dir * math.cos(sc) - hand_dorsal * math.sin(sc)).normalized()
                seg_len = (f_len / 4.0) * (0.76 if step == 4 else 1.08)
                c_cur = c_cur + seg_dir * seg_len
                pts_f.append(c_cur)

            p_name = f"{side_tag}{fname}Proximal"
            d_name = f"{side_tag}{fname}Intermediate"
            _add_bone(p_name, tuple(pts_f[0]), tuple(pts_f[2]), tuple(hand_dorsal), f"{side_tag}Hand", False)
            _add_bone(d_name, tuple(pts_f[2]), tuple(pts_f[4]), tuple(hand_dorsal), p_name, True)

        # Opposable Thumb (`ThumbProximal` -> `ThumbDistal`): lower wrist-side root + ~46 deg opposition roll
        tf = _compute_thumb_frame(spec, wrist_pt, hand_dir, hand_dorsal, p_pinky)
        tc0_v: Vector = tf["tc0"]                      # type: ignore[assignment]
        t_pts_v: List[Vector] = tf["t_pts"]            # type: ignore[assignment]
        seg_dorsals_v: List[Vector] = tf["seg_dorsals"]  # type: ignore[assignment]

        tp_name = f"{side_tag}ThumbProximal"
        td_name = f"{side_tag}ThumbDistal"
        # z_axis_hint = opposed thumb_dorsal -> -rot_x flexes thumb pad diagonally across palm against Index/Middle!
        _add_bone(tp_name, tuple(tc0_v), tuple(t_pts_v[1]), tuple(seg_dorsals_v[0]), f"{side_tag}Hand", False)
        _add_bone(td_name, tuple(t_pts_v[1]), tuple(t_pts_v[3]), tuple(seg_dorsals_v[2]), tp_name, True)

    # --- 5. Legs & Feet (local +X = (+1, 0, 0): -rot_x lifts leg forward -Y, +rot_x bends knee backward +Y) ---
    for side_tag, s in (("Left", 1.0), ("Right", -1.0)):
        lx = s * spec.leg_spacing_half
        _add_bone(f"{side_tag}UpperLeg", (lx, 0.000, spec.hip_joint_z), (lx, -0.006, spec.knee_z), (0.0, 1.0, 0.0), "Hips", False)
        _add_bone(f"{side_tag}LowerLeg", (lx, -0.006, spec.knee_z), (lx, 0.002, spec.ankle_z), (0.0, 1.0, 0.0), f"{side_tag}UpperLeg", True)
        _add_bone(f"{side_tag}Foot", (lx, 0.002, spec.ankle_z), (lx, -0.095, 0.026), (0.0, 0.4, 1.0), f"{side_tag}LowerLeg", True)
        _add_bone(f"{side_tag}Toes", (lx, -0.095, 0.026), (lx, -0.180, 0.018), (0.0, 0.0, 1.0), f"{side_tag}Foot", True)

    bpy.ops.object.mode_set(mode="OBJECT")

    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "XYZ"

    return arm_obj


def add_mouth_shape_keys(head_obj: bpy.types.Object, spec: CharacterSpec) -> List[str]:
    """Create Basis + Mouth_Smile, Mouth_Shock, Mouth_Frown Shape Keys on `Char_Head`."""
    mesh = head_obj.data
    if mesh.shape_keys is not None:
        head_obj.shape_key_clear()

    sk_basis = head_obj.shape_key_add(name="Basis", from_mix=False)
    sk_basis.interpolation = "KEY_LINEAR"

    base_coords = [v.co.copy() for v in mesh.vertices]
    # Identify inner mouth cavity vertices (Mat_MouthInner = 1) vs surrounding lip/cheek skin
    inner_verts: Set[int] = set()
    for poly in mesh.polygons:
        if poly.material_index == 1:
            inner_verts.update(poly.vertices)

    mz0 = spec.mouth_z
    hw0 = 0.5 * spec.mouth_width  # 0.028 m

    sk_smile = head_obj.shape_key_add(name="Mouth_Smile", from_mix=False)
    sk_shock = head_obj.shape_key_add(name="Mouth_Shock", from_mix=False)
    sk_frown = head_obj.shape_key_add(name="Mouth_Frown", from_mix=False)

    for idx, co in enumerate(base_coords):
        if co.y > -0.075 or not (1.205 <= co.z <= 1.335) or abs(co.x) > 0.095:
            sk_smile.data[idx].co = co
            sk_shock.data[idx].co = co
            sk_frown.data[idx].co = co
            continue

        slant = 0.0035 * max(-1.2, min(1.2, co.x / hw0))
        local_mid_z = mz0 + slant
        dz = co.z - local_mid_z
        ax = abs(co.x)

        # Smooth influence mask centered on the mouth crease + subtle cheek/chin falloff
        rx_n = ax / (hw0 * 1.45)
        rz_n = abs(dz) / 0.024
        mouth_w = math.exp(-(rx_n ** 2.2) * 0.85 - (rz_n ** 2.0) * 1.15)
        lip_core_w = math.exp(-((ax / (hw0 * 1.12)) ** 2.6) * 0.70 - ((abs(dz) / 0.012) ** 2.0) * 1.1)
        is_inner = idx in inner_verts

        # --- 1. Mouth_Smile (warm amused grin, raised wide corners, subtle cheek lift) ---
        u_x = min(1.3, ax / hw0)
        corner_lift = (0.0105 * (u_x ** 1.65) - 0.0022 * (1.0 - min(1.0, u_x * u_x))) - slant * 0.85
        part_z = (0.0018 if dz >= 0.0 else -0.0022) * (1.0 - 0.55 * min(1.0, u_x * u_x)) * lip_core_w
        sm_x = co.x * (1.0 + 0.24 * mouth_w)
        sm_z = co.z + corner_lift * mouth_w + part_z
        # Subtle cheek puff above mouth corners
        cheek_w = math.exp(-(((ax - 0.042) / 0.026) ** 2) - (((co.z - 1.292) / 0.022) ** 2))
        sm_z += 0.0025 * cheek_w
        surf_y_base = _project_front_y_on_head(co.x, max(1.215, min(1.34, co.z)), spec, include_nose=False)
        depth_in = co.y - surf_y_base
        sm_surf_y = _project_front_y_on_head(sm_x, max(1.215, min(1.34, sm_z)), spec, include_nose=False)
        sm_y = sm_surf_y + depth_in - 0.0018 * cheek_w + (0.0015 if is_inner else 0.0) * lip_core_w
        sk_smile.data[idx].co = Vector((sm_x, sm_y, sm_z))

        # --- 2. Mouth_Shock (compact round "O" gasp when drawing a 13 in Cabo!) ---
        sh_w = math.exp(-((ax / (hw0 * 1.55)) ** 2.0) * 0.80 - ((abs(dz) / 0.028) ** 2.0) * 0.95)
        sh_x = co.x * (1.0 - 0.46 * sh_w)
        cos_round = math.sqrt(max(0.0, 1.0 - min(1.0, (ax / (hw0 * 1.06)) ** 2)))
        open_up = 0.0095 * cos_round
        open_dn = -0.0125 * cos_round
        if dz >= 0.0:
            sh_dz = open_up * lip_core_w
        else:
            # Lower lip + chin drop together cleanly
            chin_drop_w = math.exp(-((ax / 0.055) ** 2) - (((co.z - 1.245) / 0.035) ** 2))
            sh_dz = open_dn * lip_core_w - 0.0055 * chin_drop_w * (1.0 - lip_core_w)
        sh_z = co.z - slant * sh_w + sh_dz
        sh_surf_y = _project_front_y_on_head(sh_x, max(1.210, min(1.34, sh_z)), spec, include_nose=False)
        # Push inner cavity deeper (+Y) and puff lip rim slightly forward (-Y) for plush "O" ring
        rim_puff = -0.0022 * lip_core_w * (0.0 if is_inner else 1.0)
        cav_deep = 0.0090 * lip_core_w if is_inner else 0.0
        sk_shock.data[idx].co = Vector((sh_x, sh_surf_y + depth_in + rim_puff + cav_deep, sh_z))

        # --- 3. Mouth_Frown (suspicious / skeptical downward-pulled corners) ---
        fr_arch = 0.0036 * (1.0 - min(1.2, u_x * u_x)) - 0.0085 * (u_x ** 1.55) - slant * 0.90
        fr_x = co.x * (1.0 + 0.08 * mouth_w)
        fr_z = co.z + fr_arch * mouth_w
        fr_surf_y = _project_front_y_on_head(fr_x, max(1.215, min(1.34, fr_z)), spec, include_nose=False)
        fr_y = fr_surf_y + depth_in - 0.0008 * lip_core_w
        sk_frown.data[idx].co = Vector((fr_x, fr_y, fr_z))

    for sk in (sk_smile, sk_shock, sk_frown):
        sk.value = 0.0
        sk.slider_min = 0.0
        sk.slider_max = 1.0

    mesh.update()
    return ["Basis", "Mouth_Smile", "Mouth_Shock", "Mouth_Frown"]


def transfer_mouth_shape_keys(head_obj: bpy.types.Object, target_obj: bpy.types.Object) -> int:
    """Give a rigid head item that lies on the skin (the wrinkles) the head's shape keys: every vertex moves like
    the nearest point of the head's cage, interpolated over that face. Returns how many vertices move at all."""
    from mathutils.bvhtree import BVHTree
    from mathutils.interpolate import poly_3d_calc

    keys = head_obj.data.shape_keys
    if keys is None:
        return 0
    basis = keys.reference_key
    head_world = head_obj.matrix_world
    base = [head_world @ d.co for d in basis.data]
    polys = [tuple(poly.vertices) for poly in head_obj.data.polygons]
    bvh = BVHTree.FromPolygons(base, polys)
    others = [kb for kb in keys.key_blocks if kb != basis]
    moved_by = [[head_world.to_3x3() @ (kb.data[i].co - basis.data[i].co) for i in range(len(base))] for kb in others]

    mesh = target_obj.data
    to_local = target_obj.matrix_world.inverted().to_3x3()
    deltas: List[List[Vector]] = [[] for _kb in others]
    moving = 0
    for v in mesh.vertices:
        world = target_obj.matrix_world @ v.co
        loc, _nrm, face, _dist = bvh.find_nearest(world)
        corners = polys[face]
        weights = poly_3d_calc([base[i] for i in corners], loc)
        moves = False
        for k in range(len(others)):
            d = Vector((0.0, 0.0, 0.0))
            for w, i in zip(weights, corners):
                d += moved_by[k][i] * w
            d = to_local @ d
            deltas[k].append(d)
            moves = moves or d.length > 1e-6
        moving += int(moves)

    if mesh.shape_keys is not None:
        target_obj.shape_key_clear()
    target_obj.shape_key_add(name="Basis", from_mix=False)
    for k, kb in enumerate(others):
        new_key = target_obj.shape_key_add(name=kb.name, from_mix=False)
        for i, v in enumerate(mesh.vertices):
            new_key.data[i].co = v.co + deltas[k][i]
        new_key.value = 0.0
        new_key.slider_min = 0.0
        new_key.slider_max = 1.0
    mesh.update()
    return moving


def _bind_body_with_clean_weights(body_obj: bpy.types.Object, arm_obj: bpy.types.Object, spec: CharacterSpec) -> None:
    """Bind `Char_Body` via ARMATURE_AUTO (excluding face & spring bones), refine groin/hips, cap to 4 influences."""
    arm_data = arm_obj.data
    non_body_bones = set(FACIAL_BONES) | set(SPRING_BONES)

    # Temporarily disable deform on facial & spring bones so heat diffusion never steals chest/neck weights!
    saved_deform: Dict[str, bool] = {}
    for b in arm_data.bones:
        if b.name in non_body_bones:
            saved_deform[b.name] = b.use_deform
            b.use_deform = False

    body_obj.vertex_groups.clear()
    _select_only(arm_obj, [body_obj])
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")

    for bname, prev_val in saved_deform.items():
        arm_data.bones[bname].use_deform = prev_val

    # Ensure all armature bone groups exist on Char_Body for clean Data Transfer downstream
    for b in arm_data.bones:
        if b.use_deform and body_obj.vertex_groups.get(b.name) is None:
            body_obj.vertex_groups.new(name=b.name)

    # Anatomical Left/Right guard on legs & arms: zero opposite-side limb bleed across the groin/chest!
    left_limb_groups = [vg.index for vg in body_obj.vertex_groups if vg.name.startswith("Left")]
    right_limb_groups = [vg.index for vg in body_obj.vertex_groups if vg.name.startswith("Right")]
    vg_hips = body_obj.vertex_groups["Hips"]

    ang_r = math.radians(spec.arm_angle_deg)
    total_arm_len = spec.upper_arm_length + spec.forearm_length
    arm_meta = []
    for side_tag, s_sign in (("Left", 1.0), ("Right", -1.0)):
        sh_o = Vector((s_sign * (spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020))
        a_dir = Vector((s_sign * math.sin(ang_r), 0.0, -math.cos(ang_r))).normalized()
        b_dor = Vector((s_sign * math.cos(ang_r), 0.0, math.sin(ang_r))).normalized()
        max_pr = math.radians(spec.wrist_pronation_deg) * (-s_sign)
        p_dor = _rotate_around_axis(b_dor, a_dir, max_pr).normalized()
        p_pnk = _rotate_around_axis(Vector((0.0, 1.0, 0.0)), a_dir, max_pr).normalized()
        c10 = math.radians(10.0)
        w_dor = (p_dor * math.cos(c10) + a_dir * math.sin(c10)).normalized()
        hc = math.radians(16.0)
        h_dir = (a_dir * math.cos(hc) - w_dor * math.sin(hc)).normalized()
        h_dor = (w_dor * math.cos(hc) + a_dir * math.sin(hc)).normalized()
        w_pt = sh_o + a_dir * total_arm_len + Vector((0.0, -0.018, 0.0))
        tf_m = _compute_thumb_frame(spec, w_pt, h_dir, h_dor, p_pnk)
        tc0_m: Vector = tf_m["tc0"]              # type: ignore[assignment]
        t_pts_m: List[Vector] = tf_m["t_pts"]    # type: ignore[assignment]
        t_axis_m = (t_pts_m[3] - tc0_m).normalized()
        arm_meta.append((side_tag, s_sign, sh_o, a_dir, w_pt, h_dir, p_pnk, tc0_m, t_axis_m))

    finger_prefixes = ("Thumb", "Index", "Middle", "Ring", "Little")
    non_thumb_fingers = ("Index", "Middle", "Ring", "Little")

    for v in body_obj.data.vertices:
        co = v.co
        if co.x > 0.012:
            for rg in right_limb_groups:
                body_obj.vertex_groups[rg].remove([v.index])
        elif co.x < -0.012:
            for lg in left_limb_groups:
                body_obj.vertex_groups[lg].remove([v.index])
        # Center groin bridge (-0.025 <= x <= +0.025, 0.65 <= z <= 0.74): anchor strongly to Hips so Sit_Table never pinches!
        if abs(co.x) < 0.028 and 0.650 <= co.z <= 0.745 and abs(co.y) < 0.14:
            hip_boost = 0.65 * (1.0 - abs(co.x) / 0.028)
            vg_hips.add([v.index], hip_boost, "ADD")

        # Clean, radially symmetric forearm-to-wrist transition & strict Thumb <-> Index/Wrist isolation!
        for side_tag, s_sign, sh_o, a_dir, w_pt, h_dir, p_pnk, tc0_m, t_axis_m in arm_meta:
            if co.x * s_sign > 0.24:
                s_proj = (co - sh_o).dot(a_dir)
                # Strictly 0% Thumb weight anywhere upstream of s = 0.394 (forearm & wrist)
                if s_proj < 0.394:
                    body_obj.vertex_groups[f"{side_tag}ThumbProximal"].remove([v.index])
                    body_obj.vertex_groups[f"{side_tag}ThumbDistal"].remove([v.index])

                if 0.305 <= s_proj <= 0.394:
                    # Remove any finger/thumb/upper-arm bleed in the cuff & wrist zone
                    for vg in body_obj.vertex_groups:
                        if any(vg.name.startswith(f"{side_tag}{fp}") for fp in finger_prefixes) or vg.name == f"{side_tag}UpperArm":
                            vg.remove([v.index])
                    # Radially symmetric smooth ramp: 100% LowerArm inside cuff (<=0.358) -> 70% Hand at palm base (0.394)
                    t_w = max(0.0, min(1.0, (s_proj - 0.358) / (0.394 - 0.358)))
                    w_hand = 0.70 * (t_w * t_w * (3.0 - 2.0 * t_w))
                    w_low = 1.0 - w_hand
                    body_obj.vertex_groups[f"{side_tag}LowerArm"].add([v.index], w_low, "REPLACE")
                    if w_hand > 1e-4:
                        body_obj.vertex_groups[f"{side_tag}Hand"].add([v.index], w_hand, "REPLACE")
                    else:
                        body_obj.vertex_groups[f"{side_tag}Hand"].remove([v.index])
                elif s_proj > 0.394:
                    dist_p = (co - w_pt).dot(h_dir)
                    rel_tc = co - tc0_m
                    t_along = rel_tc.dot(t_axis_m)
                    t_perp = (rel_tc - t_axis_m * t_along).length

                    # 1) Continuous C1 Thumb + Thenar Pad cushion (`t_along >= -0.018`, `t_perp < 0.036`):
                    #    Single smooth Hand <-> ThumbProximal <-> ThumbDistal transition eliminates any pinched crease
                    #    at the palm-thumb root under Godot 4 LBS (`use_deform_preserve_volume = False`)!
                    if t_along >= 0.002 and t_perp < 0.031:
                        for vg in body_obj.vertex_groups:
                            if not vg.name.startswith("_Mask_"):
                                vg.remove([v.index])
                        if t_along <= 0.028:
                            # Broad 44 mm C1 ramp across CMC saddle & proximal shaft (`-0.016 .. +0.028`)
                            u0 = max(0.0, min(1.0, (t_along + 0.016) / 0.044))
                            s0 = u0 * u0 * (3.0 - 2.0 * u0)
                            w_h = 1.0 - s0
                            w_tp = s0
                            w_td = 0.0
                        else:
                            w_h = 0.0
                            # Smooth C1 transition across IP joint (`t_along ~ 0.036 m` on elongated thumb)
                            u1 = max(0.0, min(1.0, (t_along - 0.025) / 0.022))
                            s1 = u1 * u1 * (3.0 - 2.0 * u1)
                            w_tp = 1.0 - s1
                            w_td = s1
                        if w_h > 1e-4:
                            body_obj.vertex_groups[f"{side_tag}Hand"].add([v.index], w_h, "REPLACE")
                        if w_tp > 1e-4:
                            body_obj.vertex_groups[f"{side_tag}ThumbProximal"].add([v.index], w_tp, "REPLACE")
                        if w_td > 1e-4:
                            body_obj.vertex_groups[f"{side_tag}ThumbDistal"].add([v.index], w_td, "REPLACE")
                    # 2) Knuckle line & all 4 fingers (Index..Little, dist_p >= 0.081): strictly 0% Thumb bleed!
                    elif dist_p >= 0.081:
                        body_obj.vertex_groups[f"{side_tag}ThumbProximal"].remove([v.index])
                        body_obj.vertex_groups[f"{side_tag}ThumbDistal"].remove([v.index])
                    # 3) Palmar-radial thenar pad (`palcove brisko`, `dist_p < 0.072`, radial side):
                    #    Continuous C1 match with `t_along = 0.002` above (`u0(0.002) = 18/44 = 0.409 -> s0 = 0.365`)
                    #    with gentle radial falloff so ZERO sharp boundary forms in the palm under LBS!
                    elif dist_p < 0.072 and (co - w_pt).dot(-p_pnk) > 0.010:
                        for fp in non_thumb_fingers:
                            body_obj.vertex_groups[f"{side_tag}{fp}Proximal"].remove([v.index])
                            body_obj.vertex_groups[f"{side_tag}{fp}Intermediate"].remove([v.index])
                        body_obj.vertex_groups[f"{side_tag}ThumbDistal"].remove([v.index])
                        if -0.018 <= t_along < 0.002 and t_perp < 0.040:
                            u_pad = max(0.0, min(1.0, (t_along + 0.016) / 0.044))
                            s_pad = u_pad * u_pad * (3.0 - 2.0 * u_pad)
                            r_t = max(0.0, min(1.0, (0.040 - t_perp) / 0.016))
                            r_s = r_t * r_t * (3.0 - 2.0 * r_t)
                            w_tp_pad = s_pad * r_s
                            body_obj.vertex_groups[f"{side_tag}Hand"].add([v.index], 1.0 - w_tp_pad, "REPLACE")
                            if w_tp_pad > 1e-4:
                                body_obj.vertex_groups[f"{side_tag}ThumbProximal"].add([v.index], w_tp_pad, "REPLACE")
                            else:
                                body_obj.vertex_groups[f"{side_tag}ThumbProximal"].remove([v.index])

    # Gentle 2-pass local graph-Laplacian weight smoothing strictly in the thenar/thumb-base collar (`-0.016..+0.022`)
    # for velvety crease-free palm-to-thumb deformation on BOTH hands under LBS (`preserve_volume = False`)!
    b_adj: Dict[int, List[int]] = {v.index: [] for v in body_obj.data.vertices}
    for e in body_obj.data.edges:
        a, b = e.vertices[0], e.vertices[1]
        b_adj[a].append(b)
        b_adj[b].append(a)
    thumb_smooth_verts: Set[int] = set()
    for v in body_obj.data.vertices:
        co = v.co
        for _st, s_sign, sh_o, a_dir, w_pt, h_dir, _pp, tc0_m, t_axis_m in arm_meta:
            if co.x * s_sign > 0.24:
                s_proj = (co - sh_o).dot(a_dir)
                dist_p = (co - w_pt).dot(h_dir)
                if s_proj > 0.398 and dist_p < 0.074:
                    rel_tc = co - tc0_m
                    t_al = rel_tc.dot(t_axis_m)
                    t_pe = (rel_tc - t_axis_m * t_al).length
                    if -0.016 <= t_al <= 0.022 and t_pe < 0.036:
                        thumb_smooth_verts.add(v.index)
                break
    b_vg_names = [vg.name for vg in body_obj.vertex_groups]
    for _ in range(2):
        snap_w: Dict[int, Dict[str, float]] = {}
        for v in body_obj.data.vertices:
            snap_w[v.index] = {
                b_vg_names[g.group]: g.weight
                for g in v.groups
                if g.group < len(b_vg_names) and not b_vg_names[g.group].startswith("_Mask_") and g.weight > 1e-5
            }
        for vid in thumb_smooth_verts:
            nbs = b_adj[vid]
            if not nbs:
                continue
            acc: Dict[str, float] = {}
            for k, val in snap_w[vid].items():
                acc[k] = acc.get(k, 0.0) + val * 0.56
            nb_f = 0.44 / len(nbs)
            for nb in nbs:
                for k, val in snap_w[nb].items():
                    if any(fn in k for fn in non_thumb_fingers) or k.endswith("ThumbDistal"):
                        continue
                    acc[k] = acc.get(k, 0.0) + val * nb_f
            for vg in body_obj.vertex_groups:
                if not vg.name.startswith("_Mask_"):
                    vg.remove([vid])
            for k, val in acc.items():
                if val > 1e-4:
                    body_obj.vertex_groups[k].add([vid], val, "REPLACE")

    # Universal safety guard: ensure no vertex on Char_Body was left unweighted after group isolation
    deform_vg_ids = {
        vg.index for vg in body_obj.vertex_groups if not vg.name.startswith("_Mask_") and arm_data.bones.get(vg.name) and arm_data.bones[vg.name].use_deform
    }
    for v in body_obj.data.vertices:
        tot_w = sum(g.weight for g in v.groups if g.group in deform_vg_ids and g.weight > 1e-5)
        if tot_w < 1e-4:
            fallback_bone = "LeftHand" if v.co.x >= 0.0 else "RightHand"
            body_obj.vertex_groups[fallback_bone].add([v.index], 1.0, "REPLACE")

    _enforce_strict_leg_isolation(body_obj, spec, arm_obj=arm_obj, crotch_split_z=0.630)
    _enforce_max_4_influences(body_obj)
    _attach_armature_modifier(body_obj, arm_obj)


def _enforce_strict_leg_isolation(
    obj: bpy.types.Object,
    spec: CharacterSpec,
    arm_obj: Optional[bpy.types.Object] = None,
    crotch_split_z: float = 0.618,
) -> None:
    """Strictly eliminate all cross-leg bone weight bleed below `spec.crotch_z` (0.675 m).

    Uses mesh-edge topological islands below `crotch_split_z` so even baggy inner-calf/ankle folds
    whose coordinates drift across `X = 0` stay 100% locked to their own leg tube, while exact
    centerline crotch bridge vertices (`|X| < 0.002`) anchor cleanly and symmetrically to `Hips`.
    """
    mesh = obj.data
    leg_left = ("LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes")
    leg_right = ("RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes")
    left_set = set(leg_left)
    right_set = set(leg_right)

    # 1. Connected-component topological leg islands strictly below the crotch join (`z < crotch_split_z`)
    adj: Dict[int, List[int]] = {v.index: [] for v in mesh.vertices}
    for e in mesh.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)

    below_vids: Set[int] = {v.index for v in mesh.vertices if v.co.z < crotch_split_z}
    island_side: Dict[int, int] = {}  # +1 = Left, -1 = Right
    visited: Set[int] = set()
    for vid in below_vids:
        if vid in visited:
            continue
        comp: List[int] = []
        stack = [vid]
        visited.add(vid)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for nb in adj[cur]:
                if nb in below_vids and nb not in visited:
                    visited.add(nb)
                    stack.append(nb)
        mean_x = sum(mesh.vertices[i].co.x for i in comp) / max(1, len(comp))
        side_val = 1 if mean_x >= 0.0 else -1
        for i in comp:
            island_side[i] = side_val

    vg_hips = obj.vertex_groups.get("Hips") or obj.vertex_groups.new(name="Hips")
    mask_gids = {vg.index for vg in obj.vertex_groups if vg.name.startswith("_Mask_")}

    def _remove_groups(vid: int, names: Iterable[str]) -> None:
        for bn in names:
            vg = obj.vertex_groups.get(bn)
            if vg is not None:
                vg.remove([vid])

    # 2. Enforce zero opposite-leg weight on EVERY vertex with `z < spec.crotch_z`
    for v in mesh.vertices:
        if v.co.z >= spec.crotch_z:
            continue
        vid = v.index
        if vid in island_side:
            if island_side[vid] > 0:
                _remove_groups(vid, right_set)
                fallback_side = "Left"
            else:
                _remove_groups(vid, left_set)
                fallback_side = "Right"
        elif abs(v.co.x) < 0.002:
            # Exact X=0 crotch centerline bridge: strip BOTH leg sides and anchor cleanly to Hips!
            _remove_groups(vid, left_set)
            _remove_groups(vid, right_set)
            vg_hips.add([vid], 1.0, "REPLACE")
            continue
        elif v.co.x > 0.0:
            _remove_groups(vid, right_set)
            fallback_side = "Left"
        else:
            _remove_groups(vid, left_set)
            fallback_side = "Right"

        # Smooth Hips cushion across the narrow inner crotch bridge (`crotch_split_z <= z < 0.660, |x| < 0.028`)
        # so the 5.7 mm step off the X=0 centerline never creates a sharp stretch jump while keeping 0 cross-leg weight!
        if vid not in island_side and crotch_split_z <= v.co.z < 0.660 and 0.002 <= abs(v.co.x) < 0.028:
            t_cr = (abs(v.co.x) - 0.002) / (0.028 - 0.002)
            s_cr = t_cr * t_cr * (3.0 - 2.0 * t_cr)
            target_hips = 0.86 * (1.0 - s_cr) + 0.16 * s_cr
            same_leg_set = left_set if v.co.x > 0.0 else right_set
            rem_leg = [(g.group, g.weight) for g in v.groups if obj.vertex_groups[g.group].name in same_leg_set and g.weight > 1e-5]
            tot_leg = sum(w for _, w in rem_leg)
            if tot_leg > 1e-5:
                scale_leg = (1.0 - target_hips) / tot_leg
                for gid, w in rem_leg:
                    obj.vertex_groups[gid].add([vid], w * scale_leg, "REPLACE")
                vg_hips.add([vid], target_hips, "REPLACE")
                continue

        # Safety guard: ensure vertex still has positive deform weight after stripping opposite leg
        rem_w = sum(g.weight for g in v.groups if g.group not in mask_gids and g.weight > 1e-5)
        if rem_w < 1e-4:
            if v.co.z < spec.ankle_z:
                fb_name = f"{fallback_side}Foot"
            elif v.co.z < spec.knee_z:
                fb_name = f"{fallback_side}LowerLeg"
            else:
                fb_name = f"{fallback_side}UpperLeg"
            fb_vg = obj.vertex_groups.get(fb_name) or obj.vertex_groups.new(name=fb_name)
            fb_vg.add([vid], 1.0, "REPLACE")

    _enforce_max_4_influences(obj)


def _transfer_weights_from_source(
    src_obj: bpy.types.Object,
    dst_obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
    allowed_bones: Optional[Set[str]] = None,
    smooth_Repeat: int = 2,
) -> None:
    """Transfer interpolated skin weights from `src_obj` onto `dst_obj` and cap to <= 4 influences."""
    dst_obj.vertex_groups.clear()
    for vg in src_obj.vertex_groups:
        if allowed_bones is None or vg.name in allowed_bones:
            dst_obj.vertex_groups.new(name=vg.name)

    dt = dst_obj.modifiers.new(name="TempWeightTransfer", type="DATA_TRANSFER")
    dt.object = src_obj
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"

    _select_only(dst_obj)
    bpy.ops.object.modifier_move_to_index(modifier=dt.name, index=0)
    bpy.ops.object.modifier_apply(modifier=dt.name)

    if allowed_bones is not None:
        for vg in list(dst_obj.vertex_groups):
            if vg.name not in allowed_bones:
                dst_obj.vertex_groups.remove(vg)

    if smooth_Repeat > 0 and len(dst_obj.vertex_groups) > 0:
        _select_only(dst_obj)
        bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
        bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.45, repeat=smooth_Repeat)
        bpy.ops.object.mode_set(mode="OBJECT")

    _enforce_max_4_influences(dst_obj)
    _attach_armature_modifier(dst_obj, arm_obj)


def _read_vertex_weights(obj: bpy.types.Object) -> List[Dict[str, float]]:
    """Per vertex: bone name -> weight, as currently stored in the vertex groups."""
    names = {vg.index: vg.name for vg in obj.vertex_groups}
    return [{names[g.group]: g.weight for g in v.groups if g.group in names} for v in obj.data.vertices]


def _weight_hood_and_drawstrings(
    hood_obj: bpy.types.Object,
    strings_obj: bpy.types.Object,
    hoodie_body_obj: bpy.types.Object,
    arm_obj: bpy.types.Object,
) -> None:
    """Skin folded rear hood (`Hood_Back` + `Chest`/`Neck`) and front drawstrings (`Drawstring_L/R_01/02`)."""
    # 1. Outfit_Hoodie_Hood: transfer base Chest/Neck from Hoodie_Body, then blend rear pouch onto `Hood_Back`
    _transfer_weights_from_source(
        src_obj=hoodie_body_obj,
        dst_obj=hood_obj,
        arm_obj=arm_obj,
        allowed_bones={"Chest", "Neck", "LeftShoulder", "RightShoulder"},
        smooth_Repeat=2,
    )
    vg_chest = hood_obj.vertex_groups.get("Chest") or hood_obj.vertex_groups.new(name="Chest")
    vg_neck = hood_obj.vertex_groups.get("Neck") or hood_obj.vertex_groups.new(name="Neck")
    vg_hood = hood_obj.vertex_groups.get("Hood_Back") or hood_obj.vertex_groups.new(name="Hood_Back")

    for v in hood_obj.data.vertices:
        co = v.co
        # Rear folded pouch (y > 0.045) smoothly transitions onto spring bone `Hood_Back`
        if co.y > 0.045:
            t_back = min(1.0, (co.y - 0.045) / 0.115)
            w_spring = (t_back * t_back * (3.0 - 2.0 * t_back)) * 0.92
            for vg in hood_obj.vertex_groups:
                vg.remove([v.index])
            vg_hood.add([v.index], w_spring, "REPLACE")
            vg_chest.add([v.index], (1.0 - w_spring) * 0.78, "REPLACE")
            vg_neck.add([v.index], (1.0 - w_spring) * 0.22, "REPLACE")
    _enforce_max_4_influences(hood_obj)

    # 2. Outfit_Hoodie_Drawstrings: exact chain weights on `Chest` -> `Drawstring_*_01` -> `Drawstring_*_02`
    strings_obj.vertex_groups.clear()
    vg_c = strings_obj.vertex_groups.new(name="Chest")
    vg_l1 = strings_obj.vertex_groups.new(name="Drawstring_L_01")
    vg_l2 = strings_obj.vertex_groups.new(name="Drawstring_L_02")
    vg_r1 = strings_obj.vertex_groups.new(name="Drawstring_R_01")
    vg_r2 = strings_obj.vertex_groups.new(name="Drawstring_R_02")

    for v in strings_obj.data.vertices:
        co = v.co
        is_left = co.x >= 0.0
        z_bot = 1.005 if is_left else 1.018
        z_exit = 1.153  # Collar exit eyelet: buried root (`z >= 1.153`) stays 100% anchored to `Chest`!
        if co.z >= z_exit:
            w_chest, w_01, w_02 = 1.0, 0.0, 0.0
        else:
            t = max(0.0, min(1.0, (z_exit - co.z) / (z_exit - z_bot)))  # 0 at collar exit, 1 at aglet tip
            if t < 0.14:
                s_root = t / 0.14
                w_chest = 1.0 - s_root
                w_01 = s_root
                w_02 = 0.0
            elif t < 0.55:
                s_mid = (t - 0.14) / 0.41
                w_chest = 0.0
                w_01 = 1.0 - 0.55 * (s_mid * s_mid)
                w_02 = 1.0 - w_01
            else:
                s_tip = (t - 0.55) / 0.45
                w_chest = 0.0
                w_01 = 0.45 * ((1.0 - s_tip) ** 1.4)
                w_02 = 1.0 - w_01

        if w_chest > 1e-4:
            vg_c.add([v.index], w_chest, "REPLACE")
        if is_left:
            if w_01 > 1e-4:
                vg_l1.add([v.index], w_01, "REPLACE")
            if w_02 > 1e-4:
                vg_l2.add([v.index], w_02, "REPLACE")
        else:
            if w_01 > 1e-4:
                vg_r1.add([v.index], w_01, "REPLACE")
            if w_02 > 1e-4:
                vg_r2.add([v.index], w_02, "REPLACE")

    _enforce_max_4_influences(strings_obj)
    _attach_armature_modifier(strings_obj, arm_obj)


def _weight_sneaker(sneaker_obj: bpy.types.Object, side_tag: str, arm_obj: bpy.types.Object) -> None:
    """Analytical crisp foot + toe-flex + ankle-collar skinning for chunky sneakers."""
    sneaker_obj.vertex_groups.clear()
    vg_foot = sneaker_obj.vertex_groups.new(name=f"{side_tag}Foot")
    vg_toes = sneaker_obj.vertex_groups.new(name=f"{side_tag}Toes")
    vg_shin = sneaker_obj.vertex_groups.new(name=f"{side_tag}LowerLeg")

    for v in sneaker_obj.data.vertices:
        co = v.co
        # Smooth toe flex forward of ball of foot (y < -0.088)
        w_toe = 0.0
        if co.y < -0.088:
            t_toe = min(1.0, (-0.088 - co.y) / 0.075)
            w_toe = t_toe * t_toe * (3.0 - 2.0 * t_toe)
        # Subtle ankle-collar follow near top rim (z > 0.082) so sock/collar never separates
        w_shin = 0.0
        if co.z > 0.082 and co.y > -0.105:
            w_shin = 0.25 * min(1.0, (co.z - 0.082) / 0.025)
        w_foot = max(0.0, 1.0 - w_toe - w_shin)
        if w_foot > 1e-4:
            vg_foot.add([v.index], w_foot, "REPLACE")
        if w_toe > 1e-4:
            vg_toes.add([v.index], w_toe, "REPLACE")
        if w_shin > 1e-4:
            vg_shin.add([v.index], w_shin, "REPLACE")

    _enforce_max_4_influences(sneaker_obj)
    _attach_armature_modifier(sneaker_obj, arm_obj)


def _calibrate_eyelids_for_rotational_blink(
    char_objs: Dict[str, bpy.types.Object],
    spec: CharacterSpec,
) -> None:
    """Align buried eyelid shells coaxially around the X-axis through each eyeball center.

    In rest pose (`rot_x = 0`), the shells remain 100% hidden inside `Char_Head` behind the
    socket rim (0 visible change to the rest model). When rotated around `LeftEyelidUpper` /
    `LeftEyelidLower`, every vertex glides concentrically 0.6 mm over the eyeball with a clean
    full-width lid edge and zero cheek protrusion.
    """
    r_in = spec.eye_radius + 0.0006
    r_out = spec.eye_radius + 0.0024
    n_az, n_el = 10, 3

    for side_suffix, s in (("L", 1.0), ("R", -1.0)):
        c_eye = Vector((s * spec.eye_spacing_half, spec.eye_center_y, spec.eye_z))
        for part_tag, is_upper in (("Upper", True), ("Lower", False)):
            lid_obj = char_objs[f"Char_Eyelid_{part_tag}_{side_suffix}"]
            verts = lid_obj.data.vertices
            if len(verts) != (n_az + 1) * (n_el + 1) * 2:
                continue

            sign_z = 1.0 if is_upper else -1.0
            for ia in range(n_az + 1):
                u_az = -1.0 + 2.0 * (ia / n_az)  # -1..+1 across full eye socket width
                x_rel = u_az * (spec.eye_radius * 0.96)
                # Rest leading edge sits at +/-58 deg (safely buried inside Char_Head socket rim!)
                alpha_start = math.radians(58.0 + 8.0 * (u_az * u_az)) * sign_z
                alpha_back = math.radians(136.0) * sign_z

                for ie in range(n_el + 1):
                    t_el = ie / n_el
                    alpha = alpha_start + (alpha_back - alpha_start) * t_el
                    ca, sa = math.cos(alpha), math.sin(alpha)

                    ryz_in = math.sqrt(max(0.003 ** 2, r_in * r_in - x_rel * x_rel))
                    ryz_out = math.sqrt(max(0.004 ** 2, r_out * r_out - x_rel * x_rel))

                    idx_base = 2 * (ia * (n_el + 1) + ie)
                    verts[idx_base].co = c_eye + Vector((x_rel, -ryz_in * ca, ryz_in * sa))
                    verts[idx_base + 1].co = c_eye + Vector((x_rel, -ryz_out * ca, ryz_out * sa))

            lid_obj.data.update()


def build_character_rig(
    spec: CharacterSpec,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
) -> Dict[str, object]:
    """Build `Char_Armature`, Mouth Shape Keys, and full deformation-clean skinning across character & outfit."""
    all_meshes: List[bpy.types.Object] = list(char_objs.values())
    for objs in outfit_groups.values():
        all_meshes.extend(objs)

    # 1. Normalize all mesh transforms so every mesh & armature shares exact Identity transform at (0, 0, 0)
    normalize_mesh_transforms(all_meshes)

    # 1b. Calibrate hidden eyelid shells coaxially around eyeball X-hinge for crisp notch-free blink & squint
    _calibrate_eyelids_for_rotational_blink(char_objs, spec)

    # 2. Create `Char_Armature` inside `Character_Base` collection (aligning Drawstring_L/R onto actual BVH spine!)
    char_coll = bpy.data.collections.get("Character_Base") or bpy.context.scene.collection
    top_lookup = {o.name: o for o in outfit_groups.get("top", [])}
    ds_spines: Optional[Dict[str, Dict[str, Vector]]] = None
    if "Outfit_Hoodie_Drawstrings" in top_lookup:
        ds_obj = top_lookup["Outfit_Hoodie_Drawstrings"]
        ds_spines = {}
        for s_tag, is_l in (("L", True), ("R", False)):
            side_vs = [v.co.copy() for v in ds_obj.data.vertices if (v.co.x >= 0.0) == is_l]
            if side_vs:
                z_max = max(p.z for p in side_vs)
                z_min = min(p.z for p in side_vs)
                z_mid = 0.5 * (z_max + z_min)

                def _slice_center(z_tgt: float) -> Vector:
                    band = [p for p in side_vs if abs(p.z - z_tgt) <= 0.012]
                    if not band:
                        band = sorted(side_vs, key=lambda p: abs(p.z - z_tgt))[:8]
                    return sum(band, Vector((0.0, 0.0, 0.0))) / len(band)

                ds_spines[s_tag] = {
                    "head": _slice_center(1.153),
                    "mid": _slice_center(0.5 * (1.153 + z_min)),
                    "tail": _slice_center(z_min + 0.004),
                }
    arm_obj = create_char_armature(spec, char_coll, drawstring_spines=ds_spines)

    # 3. Add Mouth Shape Keys on `Char_Head` (`Basis`, `Mouth_Smile`, `Mouth_Shock`, `Mouth_Frown`)
    shape_keys = add_mouth_shape_keys(char_objs["Char_Head"], spec)

    # 4. Bind 100% rigid head, face & hat/hair attachments
    _assign_rigid_bone(char_objs["Char_Head"], arm_obj, "Head")
    _assign_rigid_bone(char_objs["Char_Nose"], arm_obj, "Head")
    _assign_rigid_bone(char_objs["Char_Ear_L"], arm_obj, "Head")
    _assign_rigid_bone(char_objs["Char_Ear_R"], arm_obj, "Head")
    _assign_rigid_bone(char_objs["Char_Eye_L"], arm_obj, "LeftEye")
    _assign_rigid_bone(char_objs["Char_Eye_R"], arm_obj, "RightEye")
    _assign_rigid_bone(char_objs["Char_Eyelid_Upper_L"], arm_obj, "LeftEyelidUpper")
    _assign_rigid_bone(char_objs["Char_Eyelid_Lower_L"], arm_obj, "LeftEyelidLower")
    _assign_rigid_bone(char_objs["Char_Eyelid_Upper_R"], arm_obj, "RightEyelidUpper")
    _assign_rigid_bone(char_objs["Char_Eyelid_Lower_R"], arm_obj, "RightEyelidLower")
    _assign_rigid_bone(char_objs["Char_Eyebrow_L"], arm_obj, "LeftEyebrow")
    _assign_rigid_bone(char_objs["Char_Eyebrow_R"], arm_obj, "RightEyebrow")
    _assign_rigid_bone(char_objs["Char_Lashes_L"], arm_obj, "Head")
    _assign_rigid_bone(char_objs["Char_Lashes_R"], arm_obj, "Head")
    from .wrinkles import WRINKLE_NAMES
    for wrinkle_name in WRINKLE_NAMES:
        transfer_mouth_shape_keys(char_objs["Char_Head"], char_objs[wrinkle_name])
        _assign_rigid_bone(char_objs[wrinkle_name], arm_obj, "Head")

    for hair_obj in outfit_groups.get("hair", []):
        _assign_rigid_bone(hair_obj, arm_obj, "Head")
    for hat_obj in outfit_groups.get("hat", []):
        _assign_rigid_bone(hat_obj, arm_obj, "Head")
    for glasses_obj in outfit_groups.get("glasses", []):
        _assign_rigid_bone(glasses_obj, arm_obj, "Head")

    # 5. Bind soft `Char_Body`
    body_obj = char_objs["Char_Body"]
    _bind_body_with_clean_weights(body_obj, arm_obj, spec)

    # 6. Bind modular wardrobe via Data Transfer + Spring Bone chains
    # IMPORTANT: Exclude UpperLeg bones from hoodie & kangaroo pocket so 90-deg sitting NEVER yanks or creases the hem!
    upper_body_bones = {
        "Hips", "Spine", "Chest", "Neck",
        "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
        "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
    }
    lower_body_bones = {
        "Hips", "Spine",
        "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
        "RightUpperLeg", "RightLowerLeg", "RightFoot",
    }

    top_objs = {o.name: o for o in outfit_groups.get("top", [])}
    hoodie_body = top_objs.get("Outfit_Hoodie_Body")
    hoodie_pocket = top_objs.get("Outfit_Hoodie_Pocket")
    hoodie_hood = top_objs.get("Outfit_Hoodie_Hood")
    hoodie_strings = top_objs.get("Outfit_Hoodie_Drawstrings")

    ang_r_w = math.radians(spec.arm_angle_deg)
    arm_axes_w = [
        (
            "Left",
            1.0,
            Vector((spec.shoulder_half_width - 0.010, 0.006, spec.shoulder_z - 0.020)),
            Vector((math.sin(ang_r_w), 0.0, -math.cos(ang_r_w))).normalized(),
        ),
        (
            "Right",
            -1.0,
            Vector((-(spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020)),
            Vector((-math.sin(ang_r_w), 0.0, -math.cos(ang_r_w))).normalized(),
        ),
    ]

    # Every top on the hoodie's quad layout (hoodie, sweater, long tee, the T-shirt's long-sleeved twin)
    # goes through the same weighting. The loop variable keeps the hoodie's name on purpose.
    for hoodie_body in [o for o in outfit_groups.get("top", []) if o.get("klub_top_body")]:
        _transfer_weights_from_source(body_obj, hoodie_body, arm_obj, allowed_bones=upper_body_bones, smooth_Repeat=1)
        vg_h_hips = hoodie_body.vertex_groups.get("Hips") or hoodie_body.vertex_groups.new(name="Hips")
        vg_h_spine = hoodie_body.vertex_groups.get("Spine") or hoodie_body.vertex_groups.new(name="Spine")
        vg_h_chest = hoodie_body.vertex_groups.get("Chest") or hoodie_body.vertex_groups.new(name="Chest")

        # 1. Exact topological separation (mesh-edge BFS) between torso-below-armpit vs extruded sleeves!
        #    Avoids any |X| threshold accidentally hitting torso flank vertices (rx=0.196 m at Z=0.812..0.908)!
        adj: Dict[int, List[int]] = {v.index: [] for v in hoodie_body.data.vertices}
        for e in hoodie_body.data.edges:
            a, b = e.vertices[0], e.vertices[1]
            adj[a].append(b)
            adj[b].append(a)

        torso_below_armpit: Set[int] = set()
        queue_t = [v.index for v in hoodie_body.data.vertices if v.co.z < 0.740]
        torso_below_armpit.update(queue_t)
        while queue_t:
            cur_i = queue_t.pop()
            for nb in adj[cur_i]:
                if nb not in torso_below_armpit and hoodie_body.data.vertices[nb].co.z < 1.000:
                    torso_below_armpit.add(nb)
                    queue_t.append(nb)

        # Direct 1-hop neighbors of `torso_below_armpit` at Z >= 1.000 are the exact lower-armpit ring (Z ~ 1.015)!
        armpit_base_ring: Set[int] = set()
        for ti in torso_below_armpit:
            for nb in adj[ti]:
                if nb not in torso_below_armpit:
                    armpit_base_ring.add(nb)

        # Exact ring-distance BFS inward from the sleeve cuffs (`s_arm >= 0.310`) so every sleeve ring
        # (including underside armpit vertices with |X| < 0.172!) is handled as a complete unbroken 16-vert ring!
        # Self-calibrates `h_rim` dynamically where inward BFS first hits `armpit_base_ring`, supporting any
        # number of added elbow/forearm longitudinal quad loops!
        cuff_seeds: List[int] = []
        for v in hoodie_body.data.vertices:
            for _st, s_sign, sh_o, a_dir in arm_axes_w:
                if v.co.x * s_sign > 0.22 and (v.co - sh_o).dot(a_dir) >= 0.310:
                    cuff_seeds.append(v.index)
                    break

        sleeve_hop: Dict[int, int] = {vid: 0 for vid in cuff_seeds}
        bfs_q = list(cuff_seeds)
        head_idx = 0
        h_rim_detected: Optional[int] = None
        while head_idx < len(bfs_q):
            cur_i = bfs_q[head_idx]
            head_idx += 1
            cur_h = sleeve_hop[cur_i]
            if h_rim_detected is not None and cur_h >= h_rim_detected:
                continue
            for nb in adj[cur_i]:
                if nb in sleeve_hop or nb in torso_below_armpit:
                    continue
                nh = cur_h + 1
                sleeve_hop[nb] = nh
                if nb in armpit_base_ring and h_rim_detected is None:
                    h_rim_detected = nh
                bfs_q.append(nb)

        h_rim = h_rim_detected if h_rim_detected is not None else 5
        h_st0 = h_rim - 1  # Station 0 (`s = 0.044`, inner armpit gusset ring)
        h_st1 = h_rim - 2  # Station 1 (`s = 0.114`, outer armpit / upper-bicep ring)

        # Complete extruded sleeve vertices = hops 0 .. h_st0; armhole rim on torso = hop h_rim
        sleeve_verts: Set[int] = {vid for vid, h in sleeve_hop.items() if h <= h_st0}
        armhole_rim: Set[int] = {vid for vid, h in sleeve_hop.items() if h == h_rim}

        def _torso_vertical_weights(z_val: float) -> Tuple[float, float, float]:
            """Continuous C1 vertical ramp (Hips, Spine, Chest) from Z=0.720 to Z=1.050 (zero jump at Z=0.790!)."""
            # Hips fades smoothly 0.72 -> 0.00 across Z = 0.720..0.910
            th = max(0.0, min(1.0, (z_val - 0.720) / 0.190))
            sh = th * th * (3.0 - 2.0 * th)
            w_hips = 0.72 * (1.0 - sh)
            # Chest rises smoothly 0.00 -> 0.86 across Z = 0.830..1.050
            tc = max(0.0, min(1.0, (z_val - 0.830) / 0.220))
            sc = tc * tc * (3.0 - 2.0 * tc)
            w_chest = 0.86 * sc
            w_spine = max(0.0, 1.0 - w_hips - w_chest)
            tot = w_hips + w_spine + w_chest
            return (w_hips / tot, w_spine / tot, w_chest / tot)

        for v in hoodie_body.data.vertices:
            co = v.co
            vid = v.index

            # A) Pure torso below armpit (Z = 0.720..0.960, front, back & BOTH flanks):
            #    100% ZERO arm/shoulder weights -> completely preserves smooth hoodie flank in Sit_Table!
            if vid in torso_below_armpit:
                w_hp, w_sp, w_ch = _torso_vertical_weights(co.z)
                for vg in hoodie_body.vertex_groups:
                    vg.remove([vid])
                if w_hp > 1e-4:
                    vg_h_hips.add([vid], w_hp, "REPLACE")
                if w_sp > 1e-4:
                    vg_h_spine.add([vid], w_sp, "REPLACE")
                if w_ch > 1e-4:
                    vg_h_chest.add([vid], w_ch, "REPLACE")
                continue

            # B) Lower armpit ring (Z ~ 1.015 on torso box): soft Chest/Spine + Shoulder-led cushion + low UpperArm
            #    Smoothly transitions front/side chest into Sleeve Ring 1 without kinking in Sit_Table or Walk_Loop!
            if vid in armpit_base_ring:
                w_hp, w_sp, w_ch = _torso_vertical_weights(co.z)
                s_tag = "Left" if co.x >= 0.0 else "Right"
                lat_t = max(0.0, min(1.0, (abs(co.x) - 0.125) / 0.072))
                lat_s = lat_t * lat_t * (3.0 - 2.0 * lat_t)
                # Shoulder leads the cushion (22% Shoulder + 12% UpperArm = 34% max at outer rim)
                w_arm_total = 0.34 * lat_s
                w_sh = w_arm_total * 0.65
                w_ua = w_arm_total * 0.35
                w_torso_rem = 1.0 - w_arm_total
                for vg in hoodie_body.vertex_groups:
                    vg.remove([vid])
                if w_hp * w_torso_rem > 1e-4:
                    vg_h_hips.add([vid], w_hp * w_torso_rem, "REPLACE")
                if w_sp * w_torso_rem > 1e-4:
                    vg_h_spine.add([vid], w_sp * w_torso_rem, "REPLACE")
                if w_ch * w_torso_rem > 1e-4:
                    vg_h_chest.add([vid], w_ch * w_torso_rem, "REPLACE")
                if w_sh > 1e-4:
                    (hoodie_body.vertex_groups.get(f"{s_tag}Shoulder") or hoodie_body.vertex_groups.new(name=f"{s_tag}Shoulder")).add([vid], w_sh, "REPLACE")
                if w_ua > 1e-4:
                    (hoodie_body.vertex_groups.get(f"{s_tag}UpperArm") or hoodie_body.vertex_groups.new(name=f"{s_tag}UpperArm")).add([vid], w_ua, "REPLACE")
                continue

            # B2) Upper torso armhole rim (Z ~ 1.070..1.160, directly bordering Sleeve Ring 1):
            #     Broad Shoulder-led Chest <-> Shoulder <-> UpperArm bridge (prevents LBS fold crease in Walk_Loop!)
            if vid in armhole_rim:
                s_tag = "Left" if co.x >= 0.0 else "Right"
                tz_a = max(0.0, min(1.0, (co.z - 1.030) / 0.130))
                sz_a = tz_a * tz_a * (3.0 - 2.0 * tz_a)
                w_ch_a = 0.34 - 0.14 * sz_a
                w_sh_a = 0.40 + 0.12 * sz_a
                w_ua_a = max(0.0, 1.0 - w_ch_a - w_sh_a)
                for vg in hoodie_body.vertex_groups:
                    vg.remove([vid])
                vg_h_chest.add([vid], w_ch_a, "REPLACE")
                (hoodie_body.vertex_groups.get(f"{s_tag}Shoulder") or hoodie_body.vertex_groups.new(name=f"{s_tag}Shoulder")).add([vid], w_sh_a, "REPLACE")
                (hoodie_body.vertex_groups.get(f"{s_tag}UpperArm") or hoodie_body.vertex_groups.new(name=f"{s_tag}UpperArm")).add([vid], w_ua_a, "REPLACE")
                continue

            # C) Complete extruded sleeve rings (hops 0..4):
            #    - Hop 4 (Ring 1, s ~ 0.032) & Hop 3 (Ring 2, s ~ 0.105): 100% unbroken circumferential
            #      Chest <-> Shoulder <-> UpperArm gradient with 0% LowerArm bleed (fixes Walk_Loop front-armpit dent!)
            #    - Hop 2..1 (Elbow & Forearm): clean UpperArm/LowerArm with zero torso drag!
            #    - Hop 0 (Wrist cuff, s >= 0.320): exact radially symmetric ramp matching Char_Body 1:1!
            if vid in sleeve_verts:
                hop = sleeve_hop[vid]
                for side_tag, s_sign, sh_o, a_dir in arm_axes_w:
                    if co.x * s_sign > 0.0:
                        s_proj = (co - sh_o).dot(a_dir)
                        if s_proj >= 0.320:
                            for vg in hoodie_body.vertex_groups:
                                vg.remove([vid])
                            t_c = max(0.0, min(1.0, (s_proj - 0.358) / (0.394 - 0.358)))
                            w_hand = min(0.22, 0.70 * (t_c * t_c * (3.0 - 2.0 * t_c)))
                            w_low = 1.0 - w_hand
                            vg_lo = hoodie_body.vertex_groups.get(f"{side_tag}LowerArm") or hoodie_body.vertex_groups.new(name=f"{side_tag}LowerArm")
                            vg_hd = hoodie_body.vertex_groups.get(f"{side_tag}Hand") or hoodie_body.vertex_groups.new(name=f"{side_tag}Hand")
                            vg_lo.add([vid], w_low, "REPLACE")
                            if w_hand > 1e-4:
                                vg_hd.add([vid], w_hand, "REPLACE")
                        elif hop == h_st0:
                            # Complete Sleeve Ring 1 (plush armpit gusset): 0% LowerArm, soft Chest + Shoulder + UpperArm cushion
                            tz1 = max(0.0, min(1.0, (co.z - 0.985) / 0.155))
                            sz1 = tz1 * tz1 * (3.0 - 2.0 * tz1)
                            w_ch = 0.30 - 0.14 * sz1
                            w_sh = 0.36 + 0.04 * sz1
                            w_ua = max(0.0, 1.0 - w_ch - w_sh)
                            for vg in hoodie_body.vertex_groups:
                                vg.remove([vid])
                            vg_h_chest.add([vid], w_ch, "REPLACE")
                            (hoodie_body.vertex_groups.get(f"{side_tag}Shoulder") or hoodie_body.vertex_groups.new(name=f"{side_tag}Shoulder")).add([vid], w_sh, "REPLACE")
                            (hoodie_body.vertex_groups.get(f"{side_tag}UpperArm") or hoodie_body.vertex_groups.new(name=f"{side_tag}UpperArm")).add([vid], w_ua, "REPLACE")
                        elif hop == h_st1:
                            # Complete Sleeve Ring 2 (outer gusset & mid-bicep):
                            # 0% LowerArm bleed! Smooth circumferential gradient from underside gusset -> outer bicep!
                            tz2 = max(0.0, min(1.0, (co.z - 0.960) / 0.125))
                            sz2 = tz2 * tz2 * (3.0 - 2.0 * tz2)
                            w_ch = 0.16 * (1.0 - 0.82 * sz2)
                            w_sh = 0.28 - 0.14 * sz2
                            w_ua = max(0.0, 1.0 - w_ch - w_sh)
                            for vg in hoodie_body.vertex_groups:
                                vg.remove([vid])
                            if w_ch > 1e-4:
                                vg_h_chest.add([vid], w_ch, "REPLACE")
                            if w_sh > 1e-4:
                                (hoodie_body.vertex_groups.get(f"{side_tag}Shoulder") or hoodie_body.vertex_groups.new(name=f"{side_tag}Shoulder")).add([vid], w_sh, "REPLACE")
                            (hoodie_body.vertex_groups.get(f"{side_tag}UpperArm") or hoodie_body.vertex_groups.new(name=f"{side_tag}UpperArm")).add([vid], w_ua, "REPLACE")
                        else:
                            # Dense bicep, elbow & forearm loops (`hop <= h_st1 - 1`, `s < 0.320`):
                            # Set analytical C1 ramp BEFORE smoothing so `h_st1 <-> h_st1 - 1` has zero boundary jump!
                            ch_t = max(0.0, min(1.0, (0.158 - s_proj) / (0.158 - 0.114)))
                            w_ch_v = 0.06 * (ch_t * ch_t * (3.0 - 2.0 * ch_t))
                            sh_t = max(0.0, min(1.0, (0.182 - s_proj) / (0.182 - 0.114)))
                            w_sh_v = 0.17 * (sh_t * sh_t * (3.0 - 2.0 * sh_t))

                            # Center UpperArm <-> LowerArm C1 smoothstep around `elbow_s = 0.195 m` (`[0.130 .. 0.278]`)
                            # so LowerArm never lifts the upper bicep (`s <= 0.130`) into the armpit!
                            u_e = max(0.0, min(1.0, (s_proj - 0.130) / (0.278 - 0.130)))
                            w_la_frac = u_e * u_e * (3.0 - 2.0 * u_e)

                            w_hand_pre = 0.0
                            if s_proj > 0.305:
                                vg_hd_chk = hoodie_body.vertex_groups.get(f"{side_tag}Hand")
                                if vg_hd_chk is not None:
                                    try:
                                        w_hand_pre = vg_hd_chk.weight(vid)
                                    except RuntimeError:
                                        w_hand_pre = 0.0

                            arm_budget = max(0.0, 1.0 - w_hand_pre - w_ch_v - w_sh_v)
                            w_ua_v = arm_budget * (1.0 - w_la_frac)
                            w_la_v = arm_budget * w_la_frac

                            for vg in hoodie_body.vertex_groups:
                                vg.remove([vid])
                            if w_ch_v > 1e-4:
                                vg_h_chest.add([vid], w_ch_v, "REPLACE")
                            if w_sh_v > 1e-4:
                                (hoodie_body.vertex_groups.get(f"{side_tag}Shoulder") or hoodie_body.vertex_groups.new(name=f"{side_tag}Shoulder")).add([vid], w_sh_v, "REPLACE")
                            if w_ua_v > 1e-4:
                                (hoodie_body.vertex_groups.get(f"{side_tag}UpperArm") or hoodie_body.vertex_groups.new(name=f"{side_tag}UpperArm")).add([vid], w_ua_v, "REPLACE")
                            if w_la_v > 1e-4:
                                (hoodie_body.vertex_groups.get(f"{side_tag}LowerArm") or hoodie_body.vertex_groups.new(name=f"{side_tag}LowerArm")).add([vid], w_la_v, "REPLACE")
                            if w_hand_pre > 1e-4:
                                (hoodie_body.vertex_groups.get(f"{side_tag}Hand") or hoodie_body.vertex_groups.new(name=f"{side_tag}Hand")).add([vid], w_hand_pre, "REPLACE")
                        break

        # D) Gentle 3-pass graph-Laplacian weight smoothing strictly in the armpit/shoulder transition band
        #    (leaves `torso_below_armpit` [Z <= 0.96 m] and wrist cuff [s >= 0.318] 100% locked!)
        smooth_band: Set[int] = set()
        for v in hoodie_body.data.vertices:
            vid = v.index
            if vid in torso_below_armpit:
                continue
            if vid in armpit_base_ring or vid in armhole_rim:
                smooth_band.add(vid)
                continue
            if vid in sleeve_verts:
                if sleeve_hop[vid] in (h_st1, h_st0):
                    smooth_band.add(vid)
            elif 1.02 <= v.co.z <= 1.165 and abs(v.co.x) >= 0.100:
                smooth_band.add(vid)

        vg_names = [vg.name for vg in hoodie_body.vertex_groups]
        for _ in range(3):
            cur_w: Dict[int, Dict[str, float]] = {}
            for v in hoodie_body.data.vertices:
                cur_w[v.index] = {
                    vg_names[g.group]: g.weight
                    for g in v.groups
                    if g.group < len(vg_names) and g.weight > 1e-5
                }
            for vid in smooth_band:
                nbs = adj[vid]
                if not nbs:
                    continue
                acc: Dict[str, float] = {}
                for k, val in cur_w[vid].items():
                    acc[k] = acc.get(k, 0.0) + val * 0.52
                nb_w = 0.48 / len(nbs)
                for nb in nbs:
                    for k, val in cur_w[nb].items():
                        # Never leak LowerArm back into armpit rings (`hop >= h_st1` or torso) during smoothing!
                        if k.endswith("LowerArm"):
                            continue
                        acc[k] = acc.get(k, 0.0) + val * nb_w
                tot_d = sum(acc.values())
                if tot_d > 1e-6:
                    for vg in hoodie_body.vertex_groups:
                        vg.remove([vid])
                    for k, val in acc.items():
                        wn_d = val / tot_d
                        if wn_d > 1e-4:
                            hoodie_body.vertex_groups[k].add([vid], wn_d, "REPLACE")

        # E) 5-pass longitudinal Laplacian across the bicep + dense elbow loops (`s < 0.318`):
        #    - Includes upper/front bicep of `h_st1` (`co.z >= 1.015`, while still blocking `LowerArm` on `h_st1`
        #      and leaving underarm `co.z < 1.015` untouched for `Walk_Loop` armpit stability).
        #    - Preserves `Chest` and `Shoulder` feathering across `h_st1 <-> h_st1 - 1 <-> h_st1 - 2` so there is
        #      ZERO stiffness cliff on the front bicep when `UpperArm` reaches forward in `Sit_Table`!
        elbow_smooth_vids: Set[int] = set()
        for vid in sleeve_verts:
            h_v = sleeve_hop[vid]
            if h_v > h_st1:
                continue
            co = hoodie_body.data.vertices[vid].co
            if h_v == h_st1 and co.z < 1.015:
                continue
            for _side_tag, s_sign, sh_o, a_dir in arm_axes_w:
                if co.x * s_sign > 0.0:
                    if (co - sh_o).dot(a_dir) < 0.318:
                        elbow_smooth_vids.add(vid)
                    break

        vg_names_e2 = [vg.name for vg in hoodie_body.vertex_groups]
        for _ in range(5):
            snap_e: Dict[int, Dict[str, float]] = {
                v.index: {
                    vg_names_e2[g.group]: g.weight
                    for g in v.groups
                    if g.group < len(vg_names_e2) and g.weight > 1e-5
                }
                for v in hoodie_body.data.vertices
            }
            for vid in elbow_smooth_vids:
                nbs = adj[vid]
                if not nbs:
                    continue
                is_st1 = sleeve_hop.get(vid, 0) >= h_st1
                acc_e: Dict[str, float] = {}
                for k, val in snap_e[vid].items():
                    acc_e[k] = acc_e.get(k, 0.0) + val * 0.52
                nb_we = 0.48 / len(nbs)
                for nb in nbs:
                    for k, val in snap_e[nb].items():
                        if k in ("Hips", "Spine", "Neck"):
                            continue
                        if is_st1 and k.endswith("LowerArm"):
                            continue
                        acc_e[k] = acc_e.get(k, 0.0) + val * nb_we
                tot_e = sum(acc_e.values())
                if tot_e > 1e-6:
                    for vg in hoodie_body.vertex_groups:
                        vg.remove([vid])
                    for k, val in acc_e.items():
                        wn = val / tot_e
                        if wn > 1e-4:
                            hoodie_body.vertex_groups[k].add([vid], wn, "REPLACE")

        _enforce_max_4_influences(hoodie_body)

    # Tops that copy their weights from a twin with the full layout (the short-sleeved T-shirt).
    # The twin's sleeve is a soft cushion that lags behind the arm, which is fine while the arm skin is
    # hidden. Below a short sleeve the skin shows and follows the arm bones fully, so the outer part of the
    # sleeve takes the weights of the arm under it; otherwise the arm leaves the sleeve when it reaches
    # forward. The weights come from arm vertices only: a plain nearest-surface transfer gives the underside
    # of the sleeve the weights of the torso's side, which is closer, and the hem then stays behind.
    for top_obj in outfit_groups.get("top", []):
        source_name = top_obj.get("klub_weight_source")
        if not source_name:
            continue
        _transfer_weights_from_source(
            bpy.data.objects[source_name], top_obj, arm_obj, allowed_bones=upper_body_bones, smooth_Repeat=0
        )
        twin_weights = _read_vertex_weights(top_obj)
        body_weights = _read_vertex_weights(body_obj)
        sleeve_attr = top_obj.data.attributes.get("klub_sleeve")
        if sleeve_attr is None:
            raise RuntimeError(f"{top_obj.name} has no sleeve tag (attribute klub_sleeve)")
        on_sleeve = [item.value > 0.5 for item in sleeve_attr.data]
        for side_tag, s_sign, sh_o, a_dir in arm_axes_w:
            arm_bones = (f"{side_tag}Shoulder", f"{side_tag}UpperArm", f"{side_tag}LowerArm")
            arm_verts = []
            for bv in body_obj.data.vertices:
                rel = bv.co - sh_o
                s_arm = rel.dot(a_dir)
                if bv.co.x * s_sign <= 0.0 or s_arm < 0.02 or s_arm > 0.26:
                    continue
                if (rel - a_dir * s_arm).length > 0.085:
                    continue
                if sum(body_weights[bv.index].get(b, 0.0) for b in arm_bones) < 0.6:
                    continue
                arm_verts.append(bv.index)
            if not arm_verts:
                raise RuntimeError(f"no arm vertices found for the {side_tag} sleeve of {top_obj.name}")
            tree = KDTree(len(arm_verts))
            for slot, index in enumerate(arm_verts):
                tree.insert(body_obj.data.vertices[index].co, slot)
            tree.balance()
            for v in top_obj.data.vertices:
                if not on_sleeve[v.index] or v.co.x * s_sign <= 0.0:
                    continue
                # From 0.010 m along the arm: the ring next to the armhole (0.044) already goes a third of the
                # way with the arm. Left with the chest, it folds the sleeve when the hands rest on the table.
                t_arm = min(1.0, max(0.0, ((v.co - sh_o).dot(a_dir) - 0.010) / 0.085))
                follow = t_arm * t_arm * (3.0 - 2.0 * t_arm)
                if follow <= 0.0:
                    continue
                skin: Dict[str, float] = {}
                total = 0.0
                for _co, slot, dist in tree.find_n(v.co, 4):
                    share = 1.0 / max(dist, 1e-4) ** 2
                    total += share
                    for name, w in body_weights[arm_verts[slot]].items():
                        if name in upper_body_bones:
                            skin[name] = skin.get(name, 0.0) + w * share
                blended = {name: w * (1.0 - follow) for name, w in twin_weights[v.index].items()}
                for name, w in skin.items():
                    blended[name] = blended.get(name, 0.0) + w / total * follow
                for vg in top_obj.vertex_groups:
                    vg.remove([v.index])
                for name, w in blended.items():
                    if w > 1e-4:
                        group = top_obj.vertex_groups.get(name) or top_obj.vertex_groups.new(name=name)
                        group.add([v.index], w, "REPLACE")
        _enforce_max_4_influences(top_obj)

    hoodie_body = top_objs.get("Outfit_Hoodie_Body")
    if hoodie_pocket is not None and hoodie_body is not None:
        # Transfer directly from `Outfit_Hoodie_Body` (pure Hips/Spine/Chest -> 0 thigh distortion in Sit_Table!)
        _transfer_weights_from_source(
            hoodie_body,
            hoodie_pocket,
            arm_obj,
            allowed_bones={"Hips", "Spine", "Chest"},
            smooth_Repeat=2,
        )

    if hoodie_hood is not None and hoodie_strings is not None and hoodie_body is not None:
        _weight_hood_and_drawstrings(hoodie_hood, hoodie_strings, hoodie_body, arm_obj)

    for bot_obj in outfit_groups.get("bottoms", []):
        # Sync upper waistband of sweatpants cleanly with Hips/Spine so thighs bend cleanly beneath hoodie hem without clipping!
        _transfer_weights_from_source(body_obj, bot_obj, arm_obj, allowed_bones=lower_body_bones, smooth_Repeat=2)
        if bot_obj.get("klub_pants"):
            vg_sp = bot_obj.vertex_groups.get("Spine") or bot_obj.vertex_groups.new(name="Spine")
            vg_hp = bot_obj.vertex_groups.get("Hips") or bot_obj.vertex_groups.new(name="Hips")
            for v in bot_obj.data.vertices:
                if v.co.z >= 0.700:
                    t_wb = min(1.0, (v.co.z - 0.700) / 0.050)
                    s_wb = t_wb * t_wb * (3.0 - 2.0 * t_wb)
                    # Gently attenuate UpperLeg near upper waistband so pants tuck smoothly inside hoodie hem!
                    for leg_b in ("LeftUpperLeg", "RightUpperLeg"):
                        vg_lg = bot_obj.vertex_groups.get(leg_b)
                        if vg_lg is not None:
                            try:
                                cur_w = vg_lg.weight(v.index)
                            except RuntimeError:
                                cur_w = 0.0
                            if cur_w > 0.0:
                                vg_lg.add([v.index], cur_w * (1.0 - 0.85 * s_wb), "REPLACE")
                    vg_hp.add([v.index], 0.55 * s_wb, "ADD")
                    vg_sp.add([v.index], 0.25 * s_wb, "ADD")
            # Anchor front waist-tie cords (`|x| < 0.032, y < -0.120, z >= 0.665`) cleanly to Hips/Spine (zero leg pull!)
            for v in bot_obj.data.vertices:
                if abs(v.co.x) < 0.032 and v.co.y < -0.120 and v.co.z >= 0.665:
                    for vg in bot_obj.vertex_groups:
                        vg.remove([v.index])
                    vg_hp.add([v.index], 0.84, "REPLACE")
                    vg_sp.add([v.index], 0.16, "REPLACE")
        # Strictly eliminate cross-leg weight bleed on ALL lower-body garments (`Outfit_Sweatpants`, `Outfit_Socks`)
        # using topological leg-island isolation below crotch (`z < spec.crotch_z`)!
        _enforce_strict_leg_isolation(bot_obj, spec, arm_obj=arm_obj, crotch_split_z=0.618)

    for shoe_obj in outfit_groups.get("shoes", []):
        side_tag = "Left" if ("_L" in shoe_obj.name or shoe_obj.data.vertices[0].co.x >= 0.0) else "Right"
        _weight_sneaker(shoe_obj, side_tag, arm_obj)
        _enforce_strict_leg_isolation(shoe_obj, spec, arm_obj=arm_obj, crotch_split_z=0.618)

    # 7. Non-destructive `Mask_CoveredBody` modifier on `Char_Body` (preserves 100% of `Char_Body` mesh data!)
    # CRITICAL: s >= 0.295 includes the forearm ring at s=0.325 (5.5 cm deep INSIDE the hoodie cuff -> zero hollow wrist hole!)
    if outfit_groups.get("top") and outfit_groups.get("bottoms") and outfit_groups.get("shoes"):
        vg_vis = body_obj.vertex_groups.get("_Mask_ExposedSkin") or body_obj.vertex_groups.new(name="_Mask_ExposedSkin")
        exposed_vids: List[int] = []
        for v in body_obj.data.vertices:
            co = v.co
            if co.z >= 1.160 and math.hypot(co.x, co.y) < 0.130:
                exposed_vids.append(v.index)
                continue
            for _st, s_sign, sh_o, a_dir in arm_axes_w:
                if co.x * s_sign > 0.24:
                    if (co - sh_o).dot(a_dir) >= 0.295:
                        exposed_vids.append(v.index)
                        break
        vg_vis.add(exposed_vids, 1.0, "REPLACE")
        mask_mod = body_obj.modifiers.new(name="Mask_CoveredBody", type="MASK")
        mask_mod.vertex_group = vg_vis.name
        mask_mod.invert_vertex_group = False
        # Place Mask modifier right before Subdivision (after Armature)
        _select_only(body_obj)
        bpy.ops.object.modifier_move_to_index(modifier=mask_mod.name, index=1)

    bpy.context.view_layer.update()
    bone_names = [b.name for b in arm_obj.data.bones]
    return {
        "armature": arm_obj,
        "bone_names": bone_names,
        "bone_count": len(bone_names),
        "shape_keys": shape_keys,
    }


def audit_drawstring_clearance(
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    hoodie_body_obj: bpy.types.Object,
    strings_obj: bpy.types.Object,
) -> Dict[str, Dict[str, float]]:
    """Verify under strict Godot 4 LBS (`use_deform_preserve_volume = False`) that `Outfit_Hoodie_Drawstrings`
    has ZERO vertices penetrating `Outfit_Hoodie_Body` across Rest A-pose, `Idle_Stand`, `Sit_Table`, and `Walk_Loop`.
    """
    from mathutils.bvhtree import BVHTree
    from .animations import (
        apply_idle_stand_pose,
        apply_sit_table_pose,
        apply_walk_loop_pose,
        reset_rig_and_expressions,
    )

    for obj in (hoodie_body_obj, strings_obj):
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    chest_rest_mw = arm_obj.matrix_world @ arm_obj.data.bones["Chest"].matrix_local

    def _measure_current_pose() -> Tuple[int, int, float, float]:
        """Measure BVH signed clearance of free-hanging drawstring verts (`rest_z < 1.148`) separately from the
        intentionally buried collar-tunnel root (`rest_z >= 1.148`).
        """
        bpy.context.view_layer.update()
        deps = bpy.context.evaluated_depsgraph_get()
        body_bvh = BVHTree.FromObject(hoodie_body_obj, deps)
        mw_b = hoodie_body_obj.matrix_world
        inv_b = mw_b.inverted()
        nrm_mat_b = mw_b.to_3x3().inverted_safe().transposed()

        chest_pose_mw = arm_obj.matrix_world @ arm_obj.pose.bones["Chest"].matrix
        to_chest_rest = chest_rest_mw @ chest_pose_mw.inverted()

        ev_s = strings_obj.evaluated_get(deps)
        me_s = ev_s.to_mesh()
        mw_s = ev_s.matrix_world
        free_clip_cnt = 0
        tucked_root_cnt = 0
        min_free_sd = 1e9
        max_free_sd = -1e9
        for v in me_s.vertices:
            wco = mw_s @ v.co
            co_chest_rest = to_chest_rest @ wco
            if co_chest_rest.z >= 1.148:
                tucked_root_cnt += 1
                continue
            loc_l, nrm_l, _hi, _hd = body_bvh.find_nearest(inv_b @ wco)
            if loc_l is None:
                continue
            loc_w = mw_b @ loc_l
            nrm_w = (nrm_mat_b @ nrm_l).normalized()
            sd = (wco - loc_w).dot(nrm_w)
            min_free_sd = min(min_free_sd, sd)
            max_free_sd = max(max_free_sd, sd)
            if sd <= 0.0:
                free_clip_cnt += 1
        ev_s.to_mesh_clear()
        return free_clip_cnt, tucked_root_cnt, min_free_sd * 1000.0, max_free_sd * 1000.0

    results: Dict[str, Dict[str, float]] = {}

    # 1. Rest A-pose
    reset_rig_and_expressions(arm_obj, head_obj)
    c_rest, r_rest, min_rest, max_rest = _measure_current_pose()
    results["Rest_APose"] = {
        "drawstring_free_clip_verts": int(c_rest),
        "tucked_root_verts": int(r_rest),
        "min_clearance_mm": round(min_rest, 3),
        "max_clearance_mm": round(max_rest, 3),
    }

    # 2. Cyclic poses sampled across 4 key phases (0, pi/2, pi, 3pi/2)
    pose_fns = (
        ("Idle_Stand", lambda ph: apply_idle_stand_pose(arm_obj, phase_rad=ph, blink_w=0.0)),
        ("Sit_Table", lambda ph: apply_sit_table_pose(arm_obj, phase_rad=ph)),
        ("Walk_Loop", lambda ph: apply_walk_loop_pose(arm_obj, phase_rad=ph)),
    )
    for pname, fn in pose_fns:
        worst_clip = 0
        root_cnt_last = 0
        worst_min_mm = 1e9
        worst_max_mm = -1e9
        for ph in (0.0, 0.5 * math.pi, math.pi, 1.5 * math.pi):
            reset_rig_and_expressions(arm_obj, head_obj)
            fn(ph)
            c_p, r_p, min_p, max_p = _measure_current_pose()
            worst_clip = max(worst_clip, c_p)
            root_cnt_last = r_p
            worst_min_mm = min(worst_min_mm, min_p)
            worst_max_mm = max(worst_max_mm, max_p)
        results[pname] = {
            "drawstring_free_clip_verts": int(worst_clip),
            "tucked_root_verts": int(root_cnt_last),
            "min_clearance_mm": round(worst_min_mm, 3),
            "max_clearance_mm": round(worst_max_mm, 3),
        }

    reset_rig_and_expressions(arm_obj, head_obj)
    return results


def audit_legs_and_elbows(
    spec: CharacterSpec,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
) -> Dict[str, object]:
    """Programmatic LBS audit (`use_deform_preserve_volume = False`) verifying:
      1. `cross_leg_weight_verts == 0` across `Outfit_Sweatpants`, `Outfit_Socks`, `Outfit_Sneaker_L/R`, `Char_Body`
         below `spec.crotch_z` (checked via both topological leg-island side AND X-sign!).
      2. `max_pant_edge_stretch` across 8 `Walk_Loop` phases (including full stride) on `Outfit_Sweatpants`.
      3. `max_elbow_dihedral_deg` & `elbow_edges_over_75deg` on BOTH sleeves of `Outfit_Hoodie_Body` in `Sit_Table`.
    """
    from .animations import apply_sit_table_pose, apply_walk_loop_pose, reset_rig_and_expressions

    leg_left = {"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"}
    leg_right = {"RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"}

    lower_objs: List[bpy.types.Object] = []
    if "Char_Body" in char_objs:
        lower_objs.append(char_objs["Char_Body"])
    lower_objs.extend(outfit_groups.get("bottoms", []))
    lower_objs.extend(outfit_groups.get("shoes", []))

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    per_mesh_cross: Dict[str, int] = {}
    total_cross = 0
    for obj in lower_objs:
        mesh = obj.data
        vg_names = [vg.name for vg in obj.vertex_groups]
        adj: Dict[int, List[int]] = {v.index: [] for v in mesh.vertices}
        for e in mesh.edges:
            a, b = e.vertices[0], e.vertices[1]
            adj[a].append(b)
            adj[b].append(a)
        split_z = 0.618 if obj.name != "Char_Body" else 0.630
        below = {v.index for v in mesh.vertices if v.co.z < split_z}
        isl_side: Dict[int, int] = {}
        vis: Set[int] = set()
        for vid in below:
            if vid in vis:
                continue
            comp: List[int] = []
            st = [vid]
            vis.add(vid)
            while st:
                ci = st.pop()
                comp.append(ci)
                for nb in adj[ci]:
                    if nb in below and nb not in vis:
                        vis.add(nb)
                        st.append(nb)
            mx = sum(mesh.vertices[i].co.x for i in comp) / max(1, len(comp))
            sv = 1 if mx >= 0.0 else -1
            for i in comp:
                isl_side[i] = sv

        bad_cnt = 0
        for v in mesh.vertices:
            if v.co.z >= spec.crotch_z:
                continue
            ws = {vg_names[g.group]: g.weight for g in v.groups if g.group < len(vg_names) and g.weight > 1e-6}
            if v.index in isl_side:
                opp = leg_right if isl_side[v.index] > 0 else leg_left
            elif abs(v.co.x) < 0.002:
                opp = leg_left | leg_right
            else:
                opp = leg_right if v.co.x > 0.0 else leg_left
            if any(k in opp for k in ws):
                bad_cnt += 1
        per_mesh_cross[obj.name] = bad_cnt
        total_cross += bad_cnt

    # 2. Measure max_pant_edge_stretch on Outfit_Sweatpants across 8 Walk_Loop phases under LBS
    pants_obj = next((o for o in outfit_groups.get("bottoms", []) if o.name == "Outfit_Sweatpants"), None)
    max_stretch = 0.0
    max_leg_stretch = 0.0
    max_stretch_phase = 0.0
    edges_over_2x = 0
    if pants_obj is not None:
        reset_rig_and_expressions(arm_obj, head_obj)
        bpy.context.view_layer.update()
        deps = bpy.context.evaluated_depsgraph_get()
        ev0 = pants_obj.evaluated_get(deps)
        me0 = ev0.to_mesh()
        rest_lens = [(me0.vertices[e.vertices[0]].co - me0.vertices[e.vertices[1]].co).length for e in me0.edges]
        rest_zmid = [0.5 * (me0.vertices[e.vertices[0]].co.z + me0.vertices[e.vertices[1]].co.z) for e in me0.edges]
        ev0.to_mesh_clear()

        for pi in range(8):
            ph = (pi / 8.0) * math.tau
            apply_walk_loop_pose(arm_obj, phase_rad=ph)
            bpy.context.view_layer.update()
            deps = bpy.context.evaluated_depsgraph_get()
            ev1 = pants_obj.evaluated_get(deps)
            me1 = ev1.to_mesh()
            over_2_this = 0
            for ei, e in enumerate(me1.edges):
                l0 = rest_lens[ei]
                if l0 < 1e-5:
                    continue
                r = (me1.vertices[e.vertices[0]].co - me1.vertices[e.vertices[1]].co).length / l0
                if r > max_stretch:
                    max_stretch = r
                    max_stretch_phase = ph
                if rest_zmid[ei] < 0.600 and r > max_leg_stretch:
                    max_leg_stretch = r
                if r > 2.0:
                    over_2_this += 1
            edges_over_2x = max(edges_over_2x, over_2_this)
            ev1.to_mesh_clear()

    # 3. Measure sleeve elbow dihedral smoothness in Sit_Table on BOTH Left & Right sleeves
    hoodie_obj = next((o for o in outfit_groups.get("top", []) if o.name == "Outfit_Hoodie_Body"), None)
    elbow_metrics: Dict[str, object] = {}
    if hoodie_obj is not None:
        ang_r = math.radians(spec.arm_angle_deg)
        axes = [
            ("Left", 1.0, Vector((spec.shoulder_half_width - 0.010, 0.006, spec.shoulder_z - 0.020)), Vector((math.sin(ang_r), 0.0, -math.cos(ang_r))).normalized()),
            ("Right", -1.0, Vector((-(spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020)), Vector((-math.sin(ang_r), 0.0, -math.cos(ang_r))).normalized()),
        ]
        vg_tag = hoodie_obj.vertex_groups.new(name="_Audit_ElbowZone")
        tag_vids = []
        for v in hoodie_obj.data.vertices:
            for _st, s_sign, sh_o, a_dir in axes:
                if v.co.x * s_sign > 0.21:
                    sp = (v.co - sh_o).dot(a_dir)
                    if 0.110 <= sp <= 0.310:
                        tag_vids.append(v.index)
                        break
        vg_tag.add(tag_vids, 1.0, "REPLACE")

        reset_rig_and_expressions(arm_obj, head_obj)
        apply_sit_table_pose(arm_obj, phase_rad=0.4)
        bpy.context.view_layer.update()
        deps = bpy.context.evaluated_depsgraph_get()
        ev_h = hoodie_obj.evaluated_get(deps)
        me_h = ev_h.to_mesh()
        t_idx = ev_h.vertex_groups["_Audit_ElbowZone"].index
        in_el = {v.index for v in me_h.vertices if any(g.group == t_idx and g.weight > 0.5 for g in v.groups)}
        ep: Dict[Tuple[int, int], List[Vector]] = {}
        for p in me_h.polygons:
            if any(vi in in_el for vi in p.vertices):
                for ek in p.edge_keys:
                    if ek[0] in in_el and ek[1] in in_el:
                        ep.setdefault(ek, []).append(p.normal.copy())
        angs = [math.degrees(math.acos(max(-1.0, min(1.0, ns[0].dot(ns[1]))))) for ns in ep.values() if len(ns) == 2]
        pb_ua = arm_obj.pose.bones["LeftUpperArm"]
        pb_la = arm_obj.pose.bones["LeftLowerArm"]
        ua_dir_v = (pb_ua.tail - pb_ua.head).normalized()
        la_dir_v = (pb_la.tail - pb_la.head).normalized()
        sit_elbow_bend_deg = math.degrees(math.acos(max(-1.0, min(1.0, ua_dir_v.dot(la_dir_v)))))

        ev_h.to_mesh_clear()
        hoodie_obj.vertex_groups.remove(vg_tag)
        angs.sort(reverse=True)
        elbow_metrics = {
            "sit_elbow_bend_deg": round(sit_elbow_bend_deg, 2),
            "max_elbow_dihedral_deg": round(angs[0], 1) if angs else 0.0,
            "top10_avg_dihedral_deg": round(sum(angs[:10]) / max(1, len(angs[:10])), 1),
            "elbow_edges_over_50deg": sum(1 for a in angs if a > 50.0),
            "elbow_edges_over_75deg": sum(1 for a in angs if a > 75.0),
        }

    reset_rig_and_expressions(arm_obj, head_obj)
    return {
        "cross_leg_weight_verts": total_cross,
        "per_mesh_cross_leg_verts": per_mesh_cross,
        "max_pant_edge_stretch": round(max_stretch, 3),
        "max_pant_leg_edge_stretch": round(max_leg_stretch, 3),
        "max_pant_edge_stretch_phase_rad": round(max_stretch_phase, 2),
        "pant_edges_over_2x": edges_over_2x,
        "elbow_lbs": elbow_metrics,
    }
