"""Surface-conforming facial features for Klubovna characters (Task #03b).

Nose, ears and eyebrows are separate smooth 100 % quad objects fitted onto the
*evaluated* (Subdivision Surface) Char_Head via a BVH tree. Thanks to that they sit
flush on the face without air gaps and without pinching the head topology
(no nose-root creases between the eyes, no tube-like extruded ears).
"""

import math
from typing import Callable, Dict, List, Sequence, Tuple
import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

from .config import CharacterSpec
from .base_body import (
    _bridge_rings,
    _build_grid_box,
    _finalize_quad_object,
    _spherify_cube,
    _spherify_square,
)


# ---------------------------------------------------------------------------
# Evaluated head surface queries
# ---------------------------------------------------------------------------

class HeadSurface:
    """Ray-cast / nearest-point queries against the SubD-evaluated Char_Head."""

    def __init__(self, head_obj: bpy.types.Object) -> None:
        bpy.context.view_layer.update()
        depsgraph = bpy.context.evaluated_depsgraph_get()
        self.bvh = BVHTree.FromObject(head_obj, depsgraph)

    def _ray(self, origin: Vector, direction: Vector) -> Tuple[Vector, Vector]:
        loc, nrm, _idx, _dist = self.bvh.ray_cast(origin, direction)
        if loc is None:
            raise ValueError(f"HeadSurface: ray from {tuple(origin)} missed the head")
        return loc, nrm

    def front_y(self, x: float, z: float) -> float:
        """Y coordinate of the face surface (seen from -Y) at (x, z)."""
        loc, _ = self._ray(Vector((x, -1.0, z)), Vector((0.0, 1.0, 0.0)))
        return loc.y

    def front_point(self, x: float, z: float, sample: float = 0.003) -> Tuple[Vector, Vector]:
        """Face surface point and a smoothed outward normal at (x, z)."""
        loc, nrm = self._ray(Vector((x, -1.0, z)), Vector((0.0, 1.0, 0.0)))
        acc = nrm.copy()
        for dx, dz in ((sample, 0.0), (-sample, 0.0), (0.0, sample), (0.0, -sample)):
            _l, n2 = self._ray(Vector((x + dx, -1.0, z + dz)), Vector((0.0, 1.0, 0.0)))
            acc += n2
        return loc.copy(), acc.normalized()

    def side_point(self, side_sign: float, y: float, z: float) -> Tuple[Vector, Vector]:
        """Head side surface point (seen from +/-X) at (y, z)."""
        loc, nrm = self._ray(Vector((side_sign * 1.0, y, z)), Vector((-side_sign, 0.0, 0.0)))
        return loc.copy(), nrm.copy()

    def signed_distance(self, p: Vector) -> float:
        """Positive outside the head, negative inside (buried)."""
        loc, nrm, _idx, dist = self.bvh.find_nearest(p)
        return dist if (p - loc).dot(nrm) >= 0.0 else -dist


# ---------------------------------------------------------------------------
# Revolved 100 % quad solid (front 4x4 cap -> 16-vertex rings -> back 4x4 cap)
# ---------------------------------------------------------------------------

def _revolved_quad_solid(
    bm: bmesh.types.BMesh,
    front_fn: Callable[[float, float], Vector],
    ring_fns: Sequence[Callable[[float], Vector]],
    back_fn: Callable[[float, float], Vector],
    n_cap: int = 4,
) -> None:
    """front_fn(rho, ang) / back_fn(rho, ang) map the unit disk caps; ring_fns(ang) map each ring."""
    cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    for iu in range(n_cap + 1):
        for iv in range(n_cap + 1):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            cap[(iu, iv)] = bm.verts.new(front_fn(math.hypot(su, sv), math.atan2(sv, su)))
    for iu in range(n_cap):
        for iv in range(n_cap):
            bm.faces.new((cap[(iu, iv)], cap[(iu + 1, iv)], cap[(iu + 1, iv + 1)], cap[(iu, iv + 1)]))

    perim: List[Tuple[int, int]] = []
    perim += [(iu, 0) for iu in range(n_cap)]
    perim += [(n_cap, iv) for iv in range(n_cap)]
    perim += [(iu, n_cap) for iu in range(n_cap, 0, -1)]
    perim += [(0, iv) for iv in range(n_cap, 0, -1)]

    angles: List[float] = []
    for iu, iv in perim:
        su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
        angles.append(math.atan2(sv, su))

    ring_prev = [cap[k] for k in perim]
    for fn in ring_fns:
        ring_next = [bm.verts.new(fn(a)) for a in angles]
        _bridge_rings(bm, ring_prev, ring_next)
        ring_prev = ring_next

    back: Dict[Tuple[int, int], bmesh.types.BMVert] = {k: ring_prev[i] for i, k in enumerate(perim)}
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            back[(iu, iv)] = bm.verts.new(back_fn(math.hypot(su, sv), math.atan2(sv, su)))
    for iu in range(n_cap):
        for iv in range(n_cap):
            bm.faces.new((back[(iu, iv + 1)], back[(iu + 1, iv + 1)], back[(iu + 1, iv)], back[(iu, iv)]))


# ---------------------------------------------------------------------------
# 1. Soft button / droplet nose (Char_Nose)
# ---------------------------------------------------------------------------

def build_nose(
    spec: CharacterSpec,
    surf: HeadSurface,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Plump half-ellipsoid button nose whose base flares tangentially into the face.

    Profile along a meridian (front tip -> back):
      * front: ellipsoid dome (height above face = h_eq + cos(theta) * ry)
      * skirt: radius grows 1 -> 1 + flare while height falls to 0 with zero slope,
        so the nose meets the face tangentially (no hard contact crease)
      * under-fold + back cap: buried a few mm inside the head (never visible)
    """
    bm = bmesh.new()
    # Soft elongated teardrop/pear nose: upper bridge rises gently & obliquely from between the eyes,
    # widening smoothly into a plump, generously rounded lower vinyl tip (no horizontal peg look).
    cz_apex = spec.eye_z - spec.nose_drop - 0.004  # Rounded apex sits in lower third of nose height
    rx = 0.5 * spec.nose_width
    rz_up = 0.62 * spec.nose_height    # Longer, gradual oblique upper bridge (~28.5 mm)
    rz_down = 0.38 * spec.nose_height  # Plump, well-rounded lower bulb (~17.5 mm)
    ry = spec.nose_protrusion
    bury = 0.0065  # Buried back half into Char_Head -> clean contact without hovering AO ring

    def place(th: float, ang: float) -> Vector:
        sr, cr = math.sin(th), math.cos(th)
        ca, sa = math.cos(ang), math.sin(ang)

        # Asymmetric vertical span: longer tapering bridge above apex, plump round dome below apex
        z_rel = sr * (sa * rz_up if sa >= 0.0 else sa * rz_down)
        z = cz_apex + z_rel

        # Normalized vertical parameter u_z in [-1, +1] for teardrop width & bridge slope
        u_z = z_rel / (rz_up if z_rel >= 0.0 else rz_down)
        # Pear/teardrop width: narrower upper bridge tapering gently into glabella, fuller lower bulb
        if u_z >= 0.0:
            width_taper = 1.0 - 0.34 * (u_z ** 1.15)
        else:
            width_taper = 1.0 + 0.14 * ((-u_z) ** 0.85) * (1.0 - 0.35 * (-u_z))
        x = sr * ca * rx * width_taper

        # Gentle oblique upper-bridge slope vs fuller rounded lower tip dome
        if cr > 0.0:
            # Make front tip dome fuller/rounder (cr^0.86) while softening the upper bridge slope
            bridge_soften = 1.0 - 0.20 * max(0.0, u_z) ** 1.2
            protrude = (cr ** 0.88) * ry * bridge_soften
            # Slight downward fullness right at the nose tip so side silhouette is a plush arc
            y_offset = -protrude
        else:
            # Rear half plunges cleanly behind the face surface
            y_offset = -cr * bury

        # Follow head surface smoothly across vertical height so bridge melts cleanly into face
        base_y = surf.front_y(x * 0.40, cz_apex + z_rel * 0.72)
        y = (base_y + 0.0018 * (sr * sr)) + y_offset
        return Vector((x, y, z))

    theta_cap = math.radians(24.0)

    def front_fn(rho: float, ang: float) -> Vector:
        return place(rho * theta_cap, ang)

    ring_fns: List[Callable[[float], Vector]] = []
    for deg in (40.0, 58.0, 76.0, 92.0, 112.0, 135.0):
        th = math.radians(deg)
        ring_fns.append(lambda a, th=th: place(th, a))

    th_back = math.radians(135.0)
    th_span = math.pi - th_back

    def back_fn(rho: float, ang: float) -> Vector:
        return place(math.pi - rho * th_span, ang)

    _revolved_quad_solid(bm, front_fn, ring_fns, back_fn)

    origin = (0.0, surf.front_y(0.0, cz_apex), cz_apex)
    return _finalize_quad_object(
        bm=bm,
        name="Char_Nose",
        collection=collection,
        materials=[materials["Mat_Skin"]],
        origin=origin,
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


# ---------------------------------------------------------------------------
# 2. Sculpted C-shaped ear pinna (Char_Ear_L / Char_Ear_R)
# ---------------------------------------------------------------------------

def measure_ear_silhouette_flare(ear_obj: bpy.types.Object) -> Dict[str, float]:
    """Measure evaluated SubD ear Z bounds and upper-vs-lower |X| flare (guarantees \\/ silhouette)."""
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    ev = ear_obj.evaluated_get(depsgraph)
    me = ev.to_mesh()
    pts = [ev.matrix_world @ v.co for v in me.vertices]
    ev.to_mesh_clear()

    zs = [p.z for p in pts]
    ys = [p.y for p in pts]
    z_min, z_max = min(zs), max(zs)
    z_mid = 0.5 * (z_min + z_max)

    upper_x = max(abs(p.x) for p in pts if p.z >= z_mid)
    lower_x = max(abs(p.x) for p in pts if p.z < z_mid)
    diff_mm = (upper_x - lower_x) * 1000.0
    return {
        "z_min": round(z_min, 4),
        "z_mid": round(z_mid, 4),
        "z_max": round(z_max, 4),
        "y_min": round(min(ys), 4),
        "y_max": round(max(ys), 4),
        "max_abs_x_upper_half": round(upper_x, 4),
        "max_abs_x_lower_half": round(lower_x, 4),
        "upper_minus_lower_mm": round(diff_mm, 2),
    }


def build_ear(
    name: str,
    side_sign: float,
    spec: CharacterSpec,
    surf: HeadSurface,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Flattened, plump C-shaped pinna with natural \\/ front silhouette and Y-Z backward tilt.

    Crucially, the outer helix silhouette is anchored to a FIXED reference skull width at
    eye-level rather than shrinking inward with the conical upper temple (which caused an
    inverted /\\ droop in v1c). Only the buried front/inner root conforms inward into the
    narrower temple so there is zero gap anywhere along the head junction.
    """
    bm = bmesh.new()
    nxg, nyg, nzg = 2, 8, 10
    verts_map, _ = _build_grid_box(bm, nxg, nyg, nzg)

    yaw = math.radians(spec.ear_yaw_deg)
    roll = math.radians(spec.ear_roll_deg)
    tilt_tan = math.tan(math.radians(spec.ear_tilt_back_deg))
    s = side_sign
    n_vec = Vector((s * math.cos(yaw), -math.sin(yaw), 0.0))
    b_vec = Vector((s * math.sin(yaw), math.cos(yaw), 0.0))
    up = Vector((0.0, 0.0, 1.0))

    # Fixed reference X from mid/lower eye level -> outer ear silhouette never droops into /\!
    attach_ref, _ = surf.side_point(s, spec.ear_front_y, spec.eye_z)
    ref_x = attach_ref.x
    ref_y = attach_ref.y

    half_h = 0.5 * spec.ear_height
    half_t = 0.5 * spec.ear_thickness
    w_back = spec.ear_depth_back
    w_front = spec.ear_depth_front
    base_origin = Vector((ref_x, ref_y, spec.ear_center_z)) + b_vec * (w_front * 0.25) + n_vec * (half_t - spec.ear_burial)

    for (ix, iy, iz), v in verts_map.items():
        dx, dy, dz = _spherify_cube(-1.0 + 2.0 * ix / nxg, -1.0 + 2.0 * iy / nyg, -1.0 + 2.0 * iz / nzg)

        zl = dz * half_h
        z_world = spec.ear_center_z + zl

        # Soft rounded half-oval outline (round upper helix apex, no elf corner, snug lobe below)
        dy_full = math.copysign(abs(dy) ** 0.88, dy)
        upper_round = 1.0 + 0.04 * max(0.0, dz) * (1.0 - max(0.0, dz)) - 0.12 * (max(0.0, dz - 0.35) ** 2)
        lobe_taper = 1.0 - 0.30 * (max(0.0, -dz) ** 1.8)
        yl = dy_full * (w_back if dy >= 0.0 else w_front) * upper_round * lobe_taper
        # Natural anatomical Y-Z backward tilt (~9 deg: top leans +Y, lobe tucks slightly -Y)
        yl += zl * tilt_tan
        # Soft C-curve at extreme top helix & bottom lobe
        yl -= 0.0055 * (dz * dz)

        # Gentle natural \/ front flare (+2.0..+3.5 mm upper vs lower) with smoothly rounded top apex
        flare_upper_arc = 0.0030 * math.exp(-((dz - 0.28) / 0.52) ** 2)
        top_apex_round = -0.0055 * (max(0.0, dz - 0.35) ** 2)
        lobe_hug = -0.0064 * (max(0.0, -dz) ** 1.50)
        roll_shift = zl * math.sin(roll) * 0.45 + flare_upper_arc + top_apex_round + lobe_hug

        thick = half_t * (1.0 + 0.03 * max(0.0, dz) - 0.14 * (max(0.0, dz - 0.45) ** 2) - 0.24 * (max(0.0, -dz) ** 1.6))
        xl = dx * thick + roll_shift

        if dx > 0.0:
            # Distinct soft-shaded concha bowl framed by plump rolled outer C-helix
            qy = (dy - 0.03) / 0.60
            qz = (dz + 0.02) / 0.64
            r2 = qy * qy + qz * qz
            if r2 < 1.0:
                xl -= spec.ear_concha_depth * ((1.0 - r2) ** 1.35) * (dx * dx)
            r_rim = math.sqrt(r2)
            if dy > -0.15 and 0.65 < r_rim < 1.45:
                rim_bump = math.exp(-((r_rim - 1.02) / 0.24) ** 2)
                xl += 0.0038 * rim_bump * (dx * dx)

        # Cup back helix subtly outward (softened at upper corner so silhouette stays round)
        xl += 0.0030 * (max(0.0, dy) ** 1.8) * (1.0 - 0.45 * max(0.0, dz) ** 2)
        root_tuck = max(0.0, -dy)
        inner_tuck = max(0.0, -dx)
        xl -= 0.016 * (root_tuck ** 1.2) + 0.008 * (inner_tuck ** 1.3)

        world_pt = Vector((base_origin.x, base_origin.y, 0.0)) + n_vec * xl + b_vec * yl + up * z_world

        # Guarantee buried front/inner root stays well inside the local skull radius even at upper temple
        if dy < -0.15 or (dx < -0.5 and dy < 0.25):
            skull_pt, _ = surf.side_point(s, max(-0.08, min(0.08, world_pt.y)), z_world)
            embed_w = max(max(0.0, (-dy - 0.15) / 0.85), max(0.0, (-dx - 0.5) / 0.5) * 0.7)
            target_x = skull_pt.x - s * 0.012
            if s * (world_pt.x - target_x) > 0.0:
                world_pt.x = world_pt.x * (1.0 - embed_w) + target_x * embed_w

        v.co = world_pt

    ear_obj = _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Skin"]],
        origin=tuple(attach_ref),
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )

    # Mandatory programmatic guard: gentle natural \/ silhouette (+2.0..+3.5 mm, no elf corner or /\ droop)
    flare = measure_ear_silhouette_flare(ear_obj)
    if not (2.0 <= flare["upper_minus_lower_mm"] <= 3.5):
        raise ValueError(
            f"{name}: ear silhouette flare guard failed! "
            f"upper={flare['max_abs_x_upper_half']:.4f}, lower={flare['max_abs_x_lower_half']:.4f} "
            f"(diff={flare['upper_minus_lower_mm']:.2f} mm, expected +2.0..+3.5 mm)"
        )
    return ear_obj


# ---------------------------------------------------------------------------
# 3. Pillow eyebrows pressed onto the forehead curve (Char_Eyebrow_L / _R)
# ---------------------------------------------------------------------------

def build_eyebrow(
    name: str,
    side_sign: float,
    spec: CharacterSpec,
    surf: HeadSurface,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Bold rounded 3D eyebrow whose spine follows the evaluated forehead surface.

    Each cross-section is oriented by the local surface normal and only
    `spec.brow_embed` of its thickness sits above the skin, so the back half is
    buried in the forehead -> no air gap in side view.
    """
    bm = bmesh.new()
    n_seg = 7
    n_cap = 2

    x_inner = side_sign * 0.018
    x_outer = side_sign * (0.018 + spec.brow_width)
    z_inner = spec.eye_z + 0.036
    z_rise = spec.brow_width * math.tan(math.radians(spec.brow_tilt_deg))

    spine: List[Vector] = []
    normals: List[Vector] = []
    radii: List[Tuple[float, float]] = []
    for i in range(n_seg + 1):
        t = i / n_seg
        bx = x_inner + (x_outer - x_inner) * t
        bz = z_inner + z_rise * t + 0.0055 * math.sin(math.pi * t)
        loc, nrm = surf.front_point(bx, bz)
        taper = 0.62 + 0.38 * math.sin(math.pi * (0.12 + 0.78 * t))
        r_thick = spec.brow_thickness * 0.50 * taper
        r_height = spec.brow_thickness * 0.60 * taper
        spine.append(loc + nrm * (r_thick * spec.brow_embed))
        normals.append(nrm)
        radii.append((r_thick, r_height))

    pivot = tuple(spine[n_seg // 2])
    perim_2x2 = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
    rings: List[List[bmesh.types.BMVert]] = []
    start_cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    end_cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {}

    for i in range(n_seg + 1):
        p = spine[i]
        tang = (spine[min(n_seg, i + 1)] - spine[max(0, i - 1)]).normalized()
        nrm = (normals[i] - tang * normals[i].dot(tang)).normalized()
        binorm = tang.cross(nrm).normalized()
        r_thick, r_height = radii[i]
        ring: List[bmesh.types.BMVert] = []
        for ku, kv in perim_2x2:
            su, sv = _spherify_square(-1.0 + ku, -1.0 + kv)
            bv = bm.verts.new(p + nrm * (su * r_thick) + binorm * (sv * r_height))
            ring.append(bv)
            if i == 0:
                start_cap[(ku, kv)] = bv
            if i == n_seg:
                end_cap[(ku, kv)] = bv
        rings.append(ring)

    for i in range(n_seg):
        _bridge_rings(bm, rings[i], rings[i + 1])

    tang0 = (spine[1] - spine[0]).normalized()
    tang1 = (spine[n_seg] - spine[n_seg - 1]).normalized()
    start_cap[(1, 1)] = bm.verts.new(spine[0] - tang0 * 0.005)
    end_cap[(1, 1)] = bm.verts.new(spine[n_seg] + tang1 * 0.005)

    for ku in range(n_cap):
        for kv in range(n_cap):
            bm.faces.new((start_cap[(ku, kv + 1)], start_cap[(ku + 1, kv + 1)], start_cap[(ku + 1, kv)], start_cap[(ku, kv)]))
            bm.faces.new((end_cap[(ku, kv)], end_cap[(ku + 1, kv)], end_cap[(ku + 1, kv + 1)], end_cap[(ku, kv + 1)]))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Brow"]],
        origin=pivot,
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )
