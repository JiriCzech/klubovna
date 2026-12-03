"""Landmark morph: warp the canonical (hero-proportioned) rigged character into per-NPC proportions.

Why a warp instead of a parametric rebuild: the canonical build (body, garments, weights, mouth shape keys,
skin mask) is hand-tuned to the hero's landmarks. Re-deriving ~1700 tuned numbers for every proportion is
fragile. Instead we build the hero exactly as before and then move *everything* with one consistent
deformation, so whatever fits on the hero keeps fitting on the NPC.

The deformation:
  1. Head shape taper `D` (jaw / crown) in canonical space, applied to head-deformable meshes (head skin, cap,
     hair). Rigid riders (nose, ears) and face bones (eyes, lids, brows) are only translated by `D` at their
     anchor so they keep their shape.
  2. Per-bone rest transform `M_b = T(h'_b) . R_b S_b R_b^T . T(-h_b)`: a scale `S_b` in the bone's own frame
     (X width, Y length, Z depth) around its head, with the head carried along by the parent's transform.
     Bone directions never change, so local-rotation animations stay valid.
  3. The body skin, head pieces and face parts (and every shape-key position) move by linear blend skinning of
     `M_b` with their own skin weights. Garments instead take the blended matrix of their nearest body-skin
     point (`SkinProxy`): their animation weights differ from the skin's around armpits and crotch, and using
     them for proportions would open or close the gap between cloth and skin.
  4. A global vertical shift keeps the soles on the ground; Hips location keys scale with leg length.

`MorphSpec()` (all factors neutral) is skipped entirely, so the hero stays bit-identical.
"""

import math
from typing import Any, Dict, Iterable, List, Optional, Set, Tuple

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc

from .config import CharacterSpec, MorphSpec

# Meshes bound 100% to `Head` that must keep their own shape (only translated by the head taper).
# Future glasses / accessories can opt in with the custom property `klub_morph_role = "rider"`.
RIDER_OBJECTS: Set[str] = {"Char_Nose", "Char_Ear_L", "Char_Ear_R"}
MORPH_ROLE_PROP = "klub_morph_role"
# Body skin mesh whose per-vertex morph is transferred to garments (garment weights are tuned for animation,
# not for proportions; following the skin keeps the garment-to-skin offset intact).
PROXY_BODY = "Char_Body"

FACE_BONES: Tuple[str, ...] = (
    "LeftEye", "RightEye",
    "LeftEyelidUpper", "LeftEyelidLower", "RightEyelidUpper", "RightEyelidLower",
    "LeftEyebrow", "RightEyebrow",
)
FINGER_PREFIXES: Tuple[str, ...] = ("Thumb", "Index", "Middle", "Ring", "Little")


# ---------------------------------------------------------------------------------------------------------------
# Bone scale table
# ---------------------------------------------------------------------------------------------------------------

def bone_scales(morph: MorphSpec) -> Dict[str, Tuple[float, float, float]]:
    """(sx, sy, sz) in bone frame for every bone the morph touches; unlisted bones keep (1, 1, 1)."""
    tw, td, tl = morph.torso_width, morph.torso_depth, morph.torso_length
    sc: Dict[str, Tuple[float, float, float]] = {
        "Hips": (tw, tl, td * (1.0 + 0.5 * (morph.belly - 1.0))),
        "Spine": (tw, tl, td * morph.belly),
        "Chest": (tw, tl, td),
        "Neck": (morph.neck_thickness, morph.neck_length, morph.neck_thickness),
        "Head": (morph.head_width, morph.head_height, morph.head_depth),
    }
    for side in ("Left", "Right"):
        sc[f"{side}Shoulder"] = (1.0, morph.shoulder_width, 1.0)
        sc[f"{side}UpperArm"] = (morph.arm_thickness, morph.arm_length, morph.arm_thickness)
        sc[f"{side}LowerArm"] = (morph.arm_thickness, morph.arm_length, morph.arm_thickness)
        hs = morph.hand_size
        sc[f"{side}Hand"] = (hs, hs, hs)
        for fp in FINGER_PREFIXES:
            for seg in ("Proximal", "Intermediate", "Distal"):
                sc[f"{side}{fp}{seg}"] = (hs, hs, hs)
        sc[f"{side}UpperLeg"] = (morph.leg_thickness, morph.leg_length, morph.leg_thickness)
        sc[f"{side}LowerLeg"] = (morph.leg_thickness, morph.leg_length, morph.leg_thickness)
        fs = morph.foot_size
        sc[f"{side}Foot"] = (fs, fs, fs)
        sc[f"{side}Toes"] = (fs, fs, fs)
    # Face bones: uniform scale so eyeballs stay spherical and lids stay concentric around them.
    s_face = math.sqrt(morph.head_width * morph.head_height)
    for fb in FACE_BONES:
        sc[fb] = (s_face, s_face, s_face)
    return sc


# ---------------------------------------------------------------------------------------------------------------
# Head taper
# ---------------------------------------------------------------------------------------------------------------

class HeadTaper:
    """Canonical-space head shape deformer: width factor `1 + jaw*(1-u)^2 + crown*u^2`, u = 0 chin .. 1 crown."""

    def __init__(self, spec: CharacterSpec, morph: MorphSpec) -> None:
        self.jaw = morph.head_jaw
        self.crown = morph.head_crown
        self.z0 = spec.chin_z
        self.z1 = spec.head_crown_z
        self.active = (self.jaw != 0.0) or (self.crown != 0.0)

    def factor(self, z: float) -> float:
        u = max(0.0, min(1.0, (z - self.z0) / (self.z1 - self.z0)))
        return 1.0 + self.jaw * (1.0 - u) ** 2 + self.crown * u * u

    def apply(self, p: Vector) -> Vector:
        if not self.active:
            return p
        f = self.factor(p.z)
        # Full effect on width, 40 % on depth: reads as a shape change, not a squash.
        return Vector((p.x * f, p.y * (1.0 + 0.4 * (f - 1.0)), p.z))


# ---------------------------------------------------------------------------------------------------------------
# Rest transforms
# ---------------------------------------------------------------------------------------------------------------

def _bone_depth(bone: bpy.types.Bone) -> int:
    d = 0
    while bone.parent is not None:
        bone = bone.parent
        d += 1
    return d


def compute_bone_transforms(
    arm_obj: bpy.types.Object,
    morph: MorphSpec,
    taper: HeadTaper,
) -> Dict[str, Matrix]:
    """Armature-space rest transform `M_b` (canonical -> morphed) for every bone, parents first."""
    scales = bone_scales(morph)
    bones = sorted(arm_obj.data.bones, key=_bone_depth)
    mats: Dict[str, Matrix] = {}
    for b in bones:
        h = b.head_local.copy()
        if b.parent is None:
            h_new = h.copy()
        elif b.name in FACE_BONES:
            h_new = mats[b.parent.name] @ taper.apply(h)
        else:
            h_new = mats[b.parent.name] @ h
        rot = b.matrix_local.to_3x3()
        sx, sy, sz = scales.get(b.name, (1.0, 1.0, 1.0))
        lin = rot @ Matrix.Diagonal((sx, sy, sz)) @ rot.transposed()
        m = Matrix.Translation(h_new) @ lin.to_4x4() @ Matrix.Translation(-h)
        mats[b.name] = m
    return mats


# ---------------------------------------------------------------------------------------------------------------
# Mesh warp
# ---------------------------------------------------------------------------------------------------------------

def _rigged_meshes(arm_obj: bpy.types.Object) -> List[bpy.types.Object]:
    out = []
    for obj in bpy.data.objects:
        if obj.type != "MESH":
            continue
        if any(m.type == "ARMATURE" and m.object == arm_obj for m in obj.modifiers):
            out.append(obj)
    return out


def _morph_role(obj: bpy.types.Object, deform_names: Set[str]) -> str:
    """Morph role of a rigged mesh.

    - 'rider'   : rigid feature on the head (nose, ears, glasses): LBS + translation by the head taper at its anchor
    - 'head'    : bound only to `Head` (head skin, cap, hair): head taper, then LBS
    - 'skin'    : the body skin itself (`Char_Body`): LBS with its own weights; also the proxy for garments
    - 'garment' : everything else not bound purely to face bones: follows the nearest body-skin point
    - 'bone'    : bound to its own face bone (eyes, lids, brows): LBS with its own weights
    """
    if MORPH_ROLE_PROP in obj.keys():
        return str(obj[MORPH_ROLE_PROP])
    if obj.name in RIDER_OBJECTS:
        return "rider"
    if obj.name == PROXY_BODY:
        return "skin"
    names = {vg.name for vg in obj.vertex_groups if vg.name in deform_names}
    if names == {"Head"}:
        return "head"
    if names and names <= set(FACE_BONES):
        return "bone"
    return "garment"


def _vertex_matrices(
    obj: bpy.types.Object,
    mats: Dict[str, Matrix],
    deform_names: Set[str],
) -> Tuple[List[Matrix], int]:
    """Blended LBS matrix per vertex (weights renormalised over deform bones). Returns (matrices, unweighted)."""
    gid_to_name = {vg.index: vg.name for vg in obj.vertex_groups}
    ident = Matrix.Identity(4)
    cache: Dict[Tuple[Tuple[str, float], ...], Matrix] = {}
    out: List[Matrix] = []
    unweighted = 0
    for v in obj.data.vertices:
        ws = []
        for g in v.groups:
            nm = gid_to_name.get(g.group)
            if nm in deform_names and g.weight > 1e-6:
                ws.append((nm, g.weight))
        if not ws:
            unweighted += 1
            out.append(ident)
            continue
        key = tuple(sorted(ws))
        m = cache.get(key)
        if m is None:
            tot = sum(w for _, w in ws)
            if len(ws) == 1:
                m = mats[ws[0][0]]
            else:
                m = Matrix(((0.0,) * 4,) * 4)
                for nm, w in ws:
                    m = m + mats[nm] * (w / tot)
            cache[key] = m
        out.append(m)
    return out, unweighted


class SkinProxy:
    """Canonical body skin + its per-vertex morph matrices; garments sample it at their nearest skin point."""

    def __init__(self, body_obj: bpy.types.Object, body_vmats: List[Matrix]) -> None:
        mesh = body_obj.data
        self.verts = [v.co.copy() for v in mesh.vertices]
        self.polys = [tuple(p.vertices) for p in mesh.polygons]
        self.vmats = body_vmats
        self.bvh = BVHTree.FromPolygons(self.verts, self.polys)

    def matrices_for(self, obj: bpy.types.Object) -> Tuple[List[Matrix], float]:
        """Interpolated skin matrix per vertex of `obj`; also returns the max distance to the skin."""
        out: List[Matrix] = []
        max_dist = 0.0
        for v in obj.data.vertices:
            loc, _nrm, fidx, dist = self.bvh.find_nearest(v.co)
            if loc is None:
                out.append(Matrix.Identity(4))
                continue
            max_dist = max(max_dist, dist)
            poly = self.polys[fidx]
            ws = poly_3d_calc([self.verts[i] for i in poly], loc)
            m = Matrix(((0.0,) * 4,) * 4)
            tot = 0.0
            for vi, w in zip(poly, ws):
                if w > 0.0:
                    m = m + self.vmats[vi] * w
                    tot += w
            out.append(m * (1.0 / tot) if tot > 0.0 else Matrix.Identity(4))
        return out, max_dist


def _warp_object(
    obj: bpy.types.Object,
    role: str,
    vmats: List[Matrix],
    unweighted: int,
    taper: HeadTaper,
) -> Dict[str, Any]:
    mesh = obj.data

    rider_offset = Vector((0.0, 0.0, 0.0))
    if role == "rider" and taper.active and len(mesh.vertices) > 0:
        anchor = sum((v.co for v in mesh.vertices), Vector((0.0, 0.0, 0.0))) / len(mesh.vertices)
        rider_offset = taper.apply(anchor) - anchor

    def _pt(i: int, p: Vector) -> Vector:
        if role == "head":
            p = taper.apply(p)
        elif role == "rider":
            p = p + rider_offset
        return vmats[i] @ p

    max_disp = 0.0
    if mesh.shape_keys is not None:
        for kb in mesh.shape_keys.key_blocks:
            for i, d in enumerate(kb.data):
                d.co = _pt(i, d.co.copy())
        basis = mesh.shape_keys.reference_key
        for i, v in enumerate(mesh.vertices):
            new_co = basis.data[i].co.copy()
            max_disp = max(max_disp, (new_co - v.co).length)
            v.co = new_co
    else:
        for i, v in enumerate(mesh.vertices):
            new_co = _pt(i, v.co.copy())
            max_disp = max(max_disp, (new_co - v.co).length)
            v.co = new_co
    mesh.update()
    return {"role": role, "max_displacement": max_disp, "unweighted_verts": unweighted}


def _translate_object_mesh(obj: bpy.types.Object, offset: Vector) -> None:
    mesh = obj.data
    if mesh.shape_keys is not None:
        for kb in mesh.shape_keys.key_blocks:
            for d in kb.data:
                d.co = d.co + offset
    for v in mesh.vertices:
        v.co = v.co + offset
    mesh.update()


def _min_z(objs: Iterable[bpy.types.Object]) -> float:
    return min((v.co.z for o in objs for v in o.data.vertices), default=0.0)


# ---------------------------------------------------------------------------------------------------------------
# Armature + animation
# ---------------------------------------------------------------------------------------------------------------

def _warp_armature(arm_obj: bpy.types.Object, mats: Dict[str, Matrix], ground_dz: float) -> None:
    canon = {b.name: (b.head_local.copy(), b.tail_local.copy()) for b in arm_obj.data.bones}
    shift = Vector((0.0, 0.0, ground_dz))
    if bpy.context.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")
    ebones = arm_obj.data.edit_bones
    z_axes = {eb.name: eb.z_axis.copy() for eb in ebones}
    # Disconnect temporarily so setting a child's head never drags its parent's tail (and vice versa).
    connected = {eb.name: eb.use_connect for eb in ebones}
    for eb in ebones:
        eb.use_connect = False
    for eb in ebones:
        h, t = canon[eb.name]
        m = mats[eb.name]
        eb.head = m @ h + shift
        eb.tail = m @ t + shift
    for eb in ebones:
        eb.align_roll(z_axes[eb.name])
    for eb in ebones:
        eb.use_connect = connected[eb.name]
    bpy.ops.object.mode_set(mode="OBJECT")


def _iter_fcurves(action: bpy.types.Action):
    """F-curves of an action on both legacy and slotted (Blender 4.4+/5.x) action APIs."""
    layers = getattr(action, "layers", None)
    if layers:
        for layer in layers:
            for strip in layer.strips:
                for bag in getattr(strip, "channelbags", []):
                    for fc in bag.fcurves:
                        yield fc
        return
    for fc in getattr(action, "fcurves", []):
        yield fc


def _scale_hips_location_keys(arm_obj: bpy.types.Object, factor: float) -> int:
    """Seated / walking hip drops are tuned to canonical leg length; scale them with the morph."""
    if factor == 1.0:
        return 0
    actions: Set[bpy.types.Action] = set()
    ad = arm_obj.animation_data
    if ad is not None:
        if ad.action is not None:
            actions.add(ad.action)
        for tr in ad.nla_tracks:
            for st in tr.strips:
                if st.action is not None:
                    actions.add(st.action)
    n = 0
    for act in actions:
        for fc in _iter_fcurves(act):
            if fc.data_path == 'pose.bones["Hips"].location':
                for kp in fc.keyframe_points:
                    kp.co.y *= factor
                    kp.handle_left.y *= factor
                    kp.handle_right.y *= factor
                    n += 1
                fc.update()
    return n


# ---------------------------------------------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------------------------------------------

def apply_morph(
    arm_obj: bpy.types.Object,
    spec: CharacterSpec,
    morph: MorphSpec,
    force: bool = False,
) -> Dict[str, Any]:
    """Warp the rigged canonical character in place. Call after rigging + animations, before export.

    `force=True` runs the full warp even for a neutral morph (used to verify the math is an exact identity).
    """
    if morph.is_identity() and not force:
        return {"applied": False}

    deform_names = {b.name for b in arm_obj.data.bones if b.use_deform}
    taper = HeadTaper(spec, morph)
    mats = compute_bone_transforms(arm_obj, morph, taper)

    meshes = _rigged_meshes(arm_obj)
    canonical_min_z = _min_z(meshes)

    # 1. All per-vertex matrices are computed on CANONICAL geometry before anything moves.
    roles = {obj.name: _morph_role(obj, deform_names) for obj in meshes}
    plans: Dict[str, Tuple[List[Matrix], int, float]] = {}
    proxy: Optional[SkinProxy] = None
    for obj in meshes:
        if roles[obj.name] != "garment":
            vm, unw = _vertex_matrices(obj, mats, deform_names)
            plans[obj.name] = (vm, unw, 0.0)
            if roles[obj.name] == "skin":
                proxy = SkinProxy(obj, vm)
    for obj in meshes:
        if roles[obj.name] == "garment":
            if proxy is None:
                vm, unw = _vertex_matrices(obj, mats, deform_names)
                plans[obj.name] = (vm, unw, 0.0)
            else:
                vm, dist = proxy.matrices_for(obj)
                plans[obj.name] = (vm, 0, dist)

    # 2. Apply.
    per_obj: Dict[str, Any] = {}
    for obj in meshes:
        vm, unw, dist = plans[obj.name]
        per_obj[obj.name] = _warp_object(obj, roles[obj.name], vm, unw, taper)
        per_obj[obj.name]["max_dist_to_skin"] = dist

    ground_dz = canonical_min_z - _min_z(meshes)
    if ground_dz != 0.0:
        for obj in meshes:
            _translate_object_mesh(obj, Vector((0.0, 0.0, ground_dz)))

    _warp_armature(arm_obj, mats, ground_dz)
    hips_keys = _scale_hips_location_keys(arm_obj, morph.leg_length)
    bpy.context.view_layer.update()

    return {
        "applied": True,
        "morph": morph.name,
        "ground_dz": ground_dz,
        "hips_location_keys_scaled": hips_keys,
        "objects": per_obj,
    }
