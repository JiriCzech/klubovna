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
    cz = spec.eye_z - spec.nose_drop
    rx = 0.5 * spec.nose_width
    rz = 0.5 * spec.nose_height
    ry = spec.nose_protrusion
    bury = 0.0055  # Embed ellipsoid center slightly inside face -> clean vinyl contact, zero AO halo!

    def place(th: float, ang: float) -> Vector:
        sr, cr = math.sin(th), math.cos(th)
        ca, sa = math.cos(ang), math.sin(ang)
        bulb = 1.0 + 0.10 * max(0.0, -sa)
        x = sr * ca * rx * bulb
        z = cz + sr * sa * rz
        # Base surface at nose center + clean ellipsoid offset (plunges cleanly into skin, no hovering skirt)
        base_y = surf.front_y(x * 0.5, cz + (z - cz) * 0.5)
        y = (base_y + bury) - cr * (ry + bury)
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

    origin = (0.0, surf.front_y(0.0, cz), cz)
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

def build_ear(
    name: str,
    side_sign: float,
    spec: CharacterSpec,
    surf: HeadSurface,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Flattened, rounded C/half-oval pinna with a thick helix rim and a shallow concha.

    Local frame: n = ear plane normal (outward, yawed back so the concha faces slightly
    forward to -Y), b = backward in-plane direction, Z = up. The front (attachment) part
    is buried inside the head; the back rim stands off the skull like a real ear.
    """
    bm = bmesh.new()
    nxg, nyg, nzg = 2, 8, 10
    verts_map, _ = _build_grid_box(bm, nxg, nyg, nzg)

    yaw = math.radians(spec.ear_yaw_deg)
    s = side_sign
    n_vec = Vector((s * math.cos(yaw), -math.sin(yaw), 0.0))
    b_vec = Vector((s * math.sin(yaw), math.cos(yaw), 0.0))
    up = Vector((0.0, 0.0, 1.0))

    # Pre-sample skull side X curvature across ear Z span so top & lobe roots never gap!
    attach_mid, _ = surf.side_point(s, spec.ear_front_y, spec.ear_center_z)
    half_h = 0.5 * spec.ear_height
    half_t = 0.5 * spec.ear_thickness
    w_back = spec.ear_depth_back
    w_front = spec.ear_depth_front

    for (ix, iy, iz), v in verts_map.items():
        dx, dy, dz = _spherify_cube(-1.0 + 2.0 * ix / nxg, -1.0 + 2.0 * iy / nyg, -1.0 + 2.0 * iz / nzg)

        zl = dz * half_h
        z_world = spec.ear_center_z + zl
        # Follow exact skull side contour at each Z height so zero gap at top helix or earlobe!
        attach_z, _ = surf.side_point(s, spec.ear_front_y, z_world)
        local_origin = Vector((attach_z.x, attach_mid.y, z_world)) + b_vec * (w_front * 0.30) + n_vec * (half_t - spec.ear_burial)

        # C-shaped rounded half-oval outline with gently narrower earlobe at bottom
        dy_full = math.copysign(abs(dy) ** 0.76, dy)
        taper = 1.0 - 0.30 * max(0.0, -dz) ** 2 - 0.05 * max(0.0, dz) ** 2
        yl = dy_full * (w_back if dy >= 0.0 else w_front) * taper
        # C-curve: top helix & bottom lobe curve smoothly forward toward cheek
        yl -= 0.0055 * (dz * dz)

        thick = half_t * (1.0 - 0.24 * max(0.0, -dz) ** 2)
        xl = dx * thick
        if dx > 0.0:
            # Raised plump outer C-helix ridge framing the clearly readable soft concha hollow
            qy = (dy - 0.02) / 0.62
            qz = (dz + 0.04) / 0.66
            r2 = qy * qy + qz * qz
            if r2 < 1.0:
                xl -= spec.ear_concha_depth * ((1.0 - r2) ** 1.35) * (dx * dx)
            # Soft rounded helix roll around outer C-perimeter (top, back, lower curve)
            r_rim = math.sqrt(r2)
            if dy > -0.15 and 0.65 < r_rim < 1.45:
                rim_bump = math.exp(-((r_rim - 1.02) / 0.24) ** 2)
                xl += 0.0042 * rim_bump * (dx * dx)
        # Tuck front attachment root smoothly deeper into skull; cup outer back rim gently
        root_tuck = max(0.0, -dy)
        xl -= 0.011 * (root_tuck ** 1.25)
        xl += 0.0045 * max(0.0, dy) ** 1.8

        v.co = Vector((local_origin.x, local_origin.y, 0.0)) + n_vec * xl + b_vec * yl + up * z_world

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Skin"]],
        origin=tuple(attach_mid),
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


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
