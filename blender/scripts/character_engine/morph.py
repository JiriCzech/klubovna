"""Landmark morph: warp the canonical (hero-proportioned) rigged character into per-NPC proportions.

Why a warp instead of a parametric rebuild: the canonical build (body, garments, weights, mouth shape keys,
skin mask) is hand-tuned to the hero's landmarks. Re-deriving ~1700 tuned numbers for every proportion is
fragile. Instead we build the hero exactly as before and then move *everything* with one consistent
deformation, so whatever fits on the hero keeps fitting on the NPC.

The deformation:
  1. Head shape `D` in canonical space (`HeadShape`): local facial feature fields (eye size, eye spacing, mouth
     width) followed by the jaw / crown taper. Applied to head-deformable meshes (head skin, cap, hair, glasses)
     and to every shape key. Rigid riders (nose, ears) and face bones (eyes, lids, brows) are only translated
     by `D` at their anchor so they keep their shape (riders also rotate with the skin at their root); ears
     also take `ear_size`, eyes and lids `eye_size`.
     Body shape `B` in canonical space (`BodyShape`): bust, waist and hip fields on the body skin, an offset
     per skin vertex that enters the skin's matrix (below) as a translation before the bone transforms.
  2. Per-bone rest transform `M_b = T(h'_b) . R_b S_b R_b^T . T(-h_b)`: a scale `S_b` in the bone's own frame
     (X width, Y length, Z depth) around its head, with the head carried along by the parent's transform.
     Bone directions never change, so local-rotation animations stay valid.
  3. The body skin, head pieces and face parts (and every shape-key position) move by linear blend skinning of
     `M_b` with their own skin weights. Garments instead take the blended matrix of their nearest body-skin
     point (`SkinProxy`): their animation weights differ from the skin's around armpits and crotch, and using
     them for proportions would open or close the gap between cloth and skin. The skin's matrices include the
     body shape's translation, so a garment moves with the skin under it and keeps its offset.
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
EAR_OBJECTS: Set[str] = {"Char_Ear_L", "Char_Ear_R"}
MORPH_ROLE_PROP = "klub_morph_role"
# Body skin mesh whose per-vertex morph is transferred to garments (garment weights are tuned for animation,
# not for proportions; following the skin keeps the garment-to-skin offset intact).
PROXY_BODY = "Char_Body"
HEAD_SKIN = "Char_Head"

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
    # Eyeballs and lids also carry the eye size (their bone heads sit in the eyeball centre).
    s_face = math.sqrt(morph.head_width * morph.head_height)
    for fb in FACE_BONES:
        s_bone = s_face if fb.endswith("Eyebrow") else s_face * morph.eye_size
        sc[fb] = (s_bone, s_bone, s_bone)
    return sc


# ---------------------------------------------------------------------------------------------------------------
# Head shape (canonical space)
# ---------------------------------------------------------------------------------------------------------------

def _falloff(d: float, d_end: float) -> float:
    """1 inside the unit core, smooth to 0 at `d_end` (d is a distance normalised by the core radius)."""
    if d <= 1.0:
        return 1.0
    if d >= d_end:
        return 0.0
    t = (d_end - d) / (d_end - 1.0)
    return t * t * (3.0 - 2.0 * t)


class HeadShape:
    """Canonical-space head deformer: local facial feature fields, then the jaw / crown taper.

    Feature fields act on the front of the head only (they fade out towards the back), so the skull, cap and
    hair behind the face keep their shape. Everything in front of the face (glasses) moves with it.
      - eye_spacing : each eye region slides sideways as a rigid patch
      - eye_size    : each eye region scales around the eyeball centre
      - mouth_width : the mouth region scales in X around the face midline
    Taper: width factor `1 + jaw*(1-u)^2 + crown*u^2`, u = 0 chin .. 1 crown.
    """

    def __init__(self, spec: CharacterSpec, morph: MorphSpec) -> None:
        self.jaw = morph.head_jaw
        self.crown = morph.head_crown
        self.z0 = spec.chin_z
        self.z1 = spec.head_crown_z
        self.taper_active = (self.jaw != 0.0) or (self.crown != 0.0)

        self.eye_size = morph.eye_size
        self.eye_spacing = morph.eye_spacing
        self.mouth_width = morph.mouth_width
        self.features_active = (self.eye_size != 1.0) or (self.eye_spacing != 1.0) or (self.mouth_width != 1.0)
        self.eye_centers = [
            Vector((side * spec.eye_spacing_half, spec.eye_center_y, spec.eye_z)) for side in (1.0, -1.0)
        ]
        self.eye_core = 1.30 * spec.eye_radius          # socket rim
        self.eye_slide = (self.eye_spacing - 1.0) * spec.eye_spacing_half
        self.mouth_z = spec.mouth_z
        self.mouth_core_x = 0.62 * spec.mouth_width     # slightly beyond the mouth corners
        self.mouth_core_z = 0.022
        # Front-of-head gate: full in front of the eyeball centres, gone at the ear line.
        self.y_full = spec.eye_center_y + 0.045
        self.y_none = 0.0
        self.active = self.taper_active or self.features_active

    # -- pieces -------------------------------------------------------------------------------------------------
    def _front_gate(self, y: float) -> float:
        if y <= self.y_full:
            return 1.0
        if y >= self.y_none:
            return 0.0
        t = (self.y_none - y) / (self.y_none - self.y_full)
        return t * t * (3.0 - 2.0 * t)

    def taper_factor(self, z: float) -> float:
        u = max(0.0, min(1.0, (z - self.z0) / (self.z1 - self.z0)))
        return 1.0 + self.jaw * (1.0 - u) ** 2 + self.crown * u * u

    def features(self, p: Vector) -> Vector:
        if not self.features_active:
            return p
        gate = self._front_gate(p.y)
        if gate <= 0.0:
            return p
        out = p.copy()
        for side, c in zip((1.0, -1.0), self.eye_centers):
            if self.eye_size != 1.0:
                rel = p - c
                w = _falloff(rel.length / self.eye_core, 2.4) * gate
                out += rel * ((self.eye_size - 1.0) * w)
            if self.eye_slide != 0.0:
                d = math.hypot(p.x - c.x, p.z - c.z) / self.eye_core
                out.x += side * self.eye_slide * _falloff(d, 1.9) * gate
        if self.mouth_width != 1.0:
            d = math.hypot(p.x / self.mouth_core_x, (p.z - self.mouth_z) / self.mouth_core_z)
            out.x += p.x * (self.mouth_width - 1.0) * _falloff(d, 2.6) * gate
        return out

    def rigid_frame(self, root: Vector) -> Tuple[Vector, Matrix]:
        """Where a rigid part attached at `root` goes: the moved root and the rotation of the skin under it.

        The skin's tangent plane at the root is spanned by the vertical and the horizontal direction around
        the head. The rotation maps that tangent frame to its deformed counterpart, so an ear keeps lying on a
        head side that now slants outward instead of sinking into it. (The polar rotation of the Jacobian is
        not enough: for a shear it turns only half as far as the surface does.)
        """
        if not self.active:
            return root.copy(), Matrix.Identity(3)
        radial = Vector((root.x, root.y, 0.0))
        if radial.length < 1e-6:
            return self.apply(root), Matrix.Identity(3)
        n0 = radial.normalized()
        t1 = Vector((0.0, 0.0, 1.0))
        t2 = t1.cross(n0)
        h = 0.004

        def _along(direction: Vector) -> Vector:
            return (self.apply(root + direction * h) - self.apply(root - direction * h)) / (2.0 * h)

        t1_new = _along(t1).normalized()
        n_new = _along(t2).cross(t1_new).normalized()
        t2_new = t1_new.cross(n_new)
        before = Matrix((n0, t2, t1)).transposed()          # columns = frame axes
        after = Matrix((n_new, t2_new, t1_new)).transposed()
        return self.apply(root), after @ before.transposed()

    def apply(self, p: Vector) -> Vector:
        if not self.active:
            return p
        p = self.features(p)
        if not self.taper_active:
            return p
        f = self.taper_factor(p.z)
        # Full effect on width, 40 % on depth: reads as a shape change, not a squash.
        return Vector((p.x * f, p.y * (1.0 + 0.4 * (f - 1.0)), p.z))


# ---------------------------------------------------------------------------------------------------------------
# Body shape (canonical space)
# ---------------------------------------------------------------------------------------------------------------

def _bell(x: float, center: float, half: float) -> float:
    """1 at `center`, falling smoothly to 0 at `center` +- `half`."""
    t = abs(x - center) / half
    if t >= 1.0:
        return 0.0
    s = 1.0 - t
    return s * s * (3.0 - 2.0 * s)


def _ramp(x: float, zero: float, full: float) -> float:
    """0 at `zero`, 1 at `full` (either order), smooth in between."""
    if zero == full:
        return 1.0 if x >= full else 0.0
    t = max(0.0, min(1.0, (x - zero) / (full - zero)))
    return t * t * (3.0 - 2.0 * t)


class BodyShape:
    """Canonical-space offsets for the body skin (front = -Y, soles at Z = 0), 0 = the hero's shape.

      - bust  : two broad, overlapping mounds on the chest front, pushed forward and a little down. The body
                is a coarse cage (chest rings at z 0.950 and 1.035, front columns 3.8 cm apart) smoothed by the
                subdivision at export: a mound narrower than about two columns would vanish in the smoothing.
      - waist : the torso narrows around the waist line (width fully, depth by half)
      - hips  : the pelvis and the tops of the thighs widen, the seat gets fuller
    Every field fades out smoothly and stays inside the torso (the A-pose arms hang outside them), so the
    offset is continuous across the skin and garments sampling it stay smooth.
    """

    BUST_FORWARD = 0.045           # m forward at bust 1.0, in the mound's middle
    BUST_DROP = 0.010              # m down at bust 1.0 (a mound, not a shelf)
    WAIST_NARROW = 0.15            # share of the width at waist 1.0
    HIPS_WIDEN = 0.19              # share of the width at hips 1.0
    SEAT_BACK = 0.028              # m backward at hips 1.0

    def __init__(self, spec: CharacterSpec, morph: MorphSpec) -> None:
        self.bust = morph.bust
        self.waist = morph.waist
        self.hips = morph.hips
        self.active = (self.bust != 0.0) or (self.waist != 0.0) or (self.hips != 0.0)
        self.bust_x = 0.28 * spec.chest_half_width
        self.bust_z = spec.armpit_z - 0.070
        self.bust_rx = 0.62 * spec.chest_half_width
        self.bust_rz = 0.100
        self.waist_z = spec.waist_z + 0.020
        self.waist_half = 0.15
        self.hips_z = spec.hip_joint_z - 0.020
        self.hips_half = 0.19
        # The torso's side: full inside, gone where the arms hang (wrist about 0.38 m out at waist height).
        self.side_full = spec.hip_half_width + 0.040
        self.side_none = spec.hip_half_width + 0.100
        self.depth_center = -0.004

    def offset(self, p: Vector) -> Vector:
        out = Vector((0.0, 0.0, 0.0))
        if not self.active:
            return out
        side = _ramp(abs(p.x), self.side_none, self.side_full)
        if side <= 0.0:
            return out
        if self.bust != 0.0:
            d2 = ((abs(p.x) - self.bust_x) / self.bust_rx) ** 2 + ((p.z - self.bust_z) / self.bust_rz) ** 2
            if d2 < 1.0:
                dome = (1.0 - d2) ** 2 * _ramp(p.y, 0.0, -0.060) * side
                out.y -= self.bust * self.BUST_FORWARD * dome
                out.z -= self.bust * self.BUST_DROP * dome
        if self.waist != 0.0:
            narrow = -self.waist * self.WAIST_NARROW * _bell(p.z, self.waist_z, self.waist_half) * side
            out.x += p.x * narrow
            out.y += (p.y - self.depth_center) * narrow * 0.5
        if self.hips != 0.0:
            band = _bell(p.z, self.hips_z, self.hips_half) * side
            out.x += p.x * self.hips * self.HIPS_WIDEN * band
            out.y += self.hips * self.SEAT_BACK * band * _ramp(p.y, 0.0, 0.060)
        return out

    def fold(self, obj: bpy.types.Object, vmats: List[Matrix]) -> List[Matrix]:
        """The skin's per-vertex matrices with each vertex's offset applied first (canonical positions)."""
        return [m @ Matrix.Translation(self.offset(v.co)) for m, v in zip(vmats, obj.data.vertices)]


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
    shape: HeadShape,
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
            h_new = mats[b.parent.name] @ shape.apply(h)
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
    shape: HeadShape,
    rider_root: Optional[Vector] = None,
    rider_scale: float = 1.0,
) -> Dict[str, Any]:
    mesh = obj.data

    rider_root_new = Vector((0.0, 0.0, 0.0))
    rider_rot = Matrix.Identity(3)
    if role == "rider":
        if rider_root is None:
            rider_root = sum((v.co for v in mesh.vertices), Vector((0.0, 0.0, 0.0))) / max(1, len(mesh.vertices))
        rider_root_new, rider_rot = shape.rigid_frame(rider_root)

    def _pt(i: int, p: Vector) -> Vector:
        if role == "head":
            p = shape.apply(p)
        elif role == "rider":
            p = rider_root_new + rider_rot @ ((p - rider_root) * rider_scale)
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


def _rider_root(obj: bpy.types.Object, head_obj: Optional[bpy.types.Object], band: float = 0.004) -> Vector:
    """Attachment point of a rigid head part: centre of its vertices lying on the head skin (within `band`).

    Riders are deliberately buried in the head (an ear reaches ~2 cm inside). Scaling or rotating one around
    its deepest point would sink or lift it, so the pivot has to be where it emerges from the skin.
    """
    verts = [v.co for v in obj.data.vertices]
    centroid = sum(verts, Vector((0.0, 0.0, 0.0))) / max(1, len(verts))
    if head_obj is None:
        return centroid
    hm = head_obj.data
    bvh = BVHTree.FromPolygons([v.co.copy() for v in hm.vertices], [tuple(p.vertices) for p in hm.polygons])
    on_skin = []
    for co in verts:
        loc, _nrm, _idx, dist = bvh.find_nearest(co)
        if loc is not None and dist <= band:
            on_skin.append(co)
    if not on_skin:
        return centroid
    return sum(on_skin, Vector((0.0, 0.0, 0.0))) / len(on_skin)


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
    shape = HeadShape(spec, morph)
    body = BodyShape(spec, morph)
    mats = compute_bone_transforms(arm_obj, morph, shape)

    meshes = _rigged_meshes(arm_obj)
    canonical_min_z = _min_z(meshes)

    # 1. All per-vertex matrices are computed on CANONICAL geometry before anything moves.
    roles = {obj.name: _morph_role(obj, deform_names) for obj in meshes}
    plans: Dict[str, Tuple[List[Matrix], int, float]] = {}
    proxy: Optional[SkinProxy] = None
    for obj in meshes:
        if roles[obj.name] != "garment":
            vm, unw = _vertex_matrices(obj, mats, deform_names)
            if roles[obj.name] == "skin" and body.active:
                vm = body.fold(obj, vm)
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

    head_obj = next((o for o in meshes if o.name == HEAD_SKIN), None)
    rider_roots = {o.name: _rider_root(o, head_obj) for o in meshes if roles[o.name] == "rider"}

    # 2. Apply.
    per_obj: Dict[str, Any] = {}
    for obj in meshes:
        vm, unw, dist = plans[obj.name]
        scale = morph.ear_size if obj.name in EAR_OBJECTS else 1.0
        per_obj[obj.name] = _warp_object(
            obj, roles[obj.name], vm, unw, shape, rider_root=rider_roots.get(obj.name), rider_scale=scale
        )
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
