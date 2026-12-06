"""Parametric 100% quad + Subdivision Surface generator for Base Body & Face v1."""

import math
from typing import Callable, Dict, List, Optional, Sequence, Set, Tuple
import bpy
import bmesh
from mathutils import Vector

from .config import CharacterSpec

# Subdivision Surface Catmull-Clark radius compensation for 4-sided finger tubes
_QUAD_TUBE_SUBD_COMP: float = 1.22


# ---------------------------------------------------------------------------
# Low-level BMesh & Topology Utilities (100% pure quads, 0 non-manifold edges)
# ---------------------------------------------------------------------------

def _get_or_create_collection(name: str) -> bpy.types.Collection:
    coll = bpy.data.collections.get(name)
    if coll is None:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    return coll


def _finalize_quad_object(
    bm: bmesh.types.BMesh,
    name: str,
    collection: bpy.types.Collection,
    materials: Sequence[bpy.types.Material],
    origin: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    subd_viewport: int = 2,
    subd_render: int = 2,
) -> bpy.types.Object:
    """Purge any orphan wire edges/verts, verify 100% quad 2-manifold mesh, and create smooth SubD object."""
    for e in [e for e in bm.edges if len(e.link_faces) == 0]:
        bm.edges.remove(e)
    for v in [v for v in bm.verts if len(v.link_faces) == 0]:
        bm.verts.remove(v)

    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()

    ox, oy, oz = origin
    if abs(ox) > 1e-7 or abs(oy) > 1e-7 or abs(oz) > 1e-7:
        offset = Vector((-ox, -oy, -oz))
        for v in bm.verts:
            v.co += offset

    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))

    bad_faces = [f for f in bm.faces if len(f.verts) != 4]
    if bad_faces:
        raise ValueError(f"{name}: topology violation - found {len(bad_faces)} non-quad faces!")

    existing = bpy.data.objects.get(name)
    if existing is not None:
        old_mesh = existing.data
        bpy.data.objects.remove(existing, do_unlink=True)
        if old_mesh is not None and old_mesh.users == 0:
            bpy.data.meshes.remove(old_mesh)

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    obj.location = Vector(origin)
    obj.rotation_euler = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)

    for mat in materials:
        obj.data.materials.append(mat)

    collection.objects.link(obj)

    subd = obj.modifiers.new(name="Subdivision", type="SUBSURF")
    subd.levels = subd_viewport
    subd.render_levels = subd_render
    subd.uv_smooth = "PRESERVE_BOUNDARIES"
    subd.boundary_smooth = "ALL"

    return obj


def _spherify_cube(u: float, v: float, w: float) -> Tuple[float, float, float]:
    """Analytical uniform mapping from [-1, 1]^3 cube surface to unit sphere."""
    u2, v2, w2 = u * u, v * v, w * w
    sx = u * math.sqrt(max(0.0, 1.0 - 0.5 * v2 - 0.5 * w2 + (v2 * w2) / 3.0))
    sy = v * math.sqrt(max(0.0, 1.0 - 0.5 * u2 - 0.5 * w2 + (u2 * w2) / 3.0))
    sz = w * math.sqrt(max(0.0, 1.0 - 0.5 * u2 - 0.5 * v2 + (u2 * v2) / 3.0))
    return sx, sy, sz


def _spherify_square(u: float, v: float) -> Tuple[float, float]:
    """Analytical mapping from [-1, 1]^2 square onto unit disk (perimeter -> exact unit circle)."""
    sx = u * math.sqrt(max(0.0, 1.0 - 0.5 * v * v))
    sy = v * math.sqrt(max(0.0, 1.0 - 0.5 * u * u))
    return sx, sy


def _build_grid_box(
    bm: bmesh.types.BMesh,
    nx: int,
    ny: int,
    nz: int,
) -> Tuple[Dict[Tuple[int, int, int], bmesh.types.BMVert], Dict[Tuple[str, int, int], bmesh.types.BMFace]]:
    verts_map: Dict[Tuple[int, int, int], bmesh.types.BMVert] = {}
    for ix in range(nx + 1):
        for iy in range(ny + 1):
            for iz in range(nz + 1):
                if ix in (0, nx) or iy in (0, ny) or iz in (0, nz):
                    u = -1.0 + 2.0 * (ix / nx)
                    v = -1.0 + 2.0 * (iy / ny)
                    w = -1.0 + 2.0 * (iz / nz)
                    verts_map[(ix, iy, iz)] = bm.verts.new((u, v, w))

    faces_map: Dict[Tuple[str, int, int], bmesh.types.BMFace] = {}

    for ix in range(nx):
        for iz in range(nz):
            faces_map[("-Y", ix, iz)] = bm.faces.new((
                verts_map[(ix, 0, iz)],
                verts_map[(ix + 1, 0, iz)],
                verts_map[(ix + 1, 0, iz + 1)],
                verts_map[(ix, 0, iz + 1)],
            ))
            faces_map[("+Y", ix, iz)] = bm.faces.new((
                verts_map[(ix + 1, ny, iz)],
                verts_map[(ix, ny, iz)],
                verts_map[(ix, ny, iz + 1)],
                verts_map[(ix + 1, ny, iz + 1)],
            ))

    for iy in range(ny):
        for iz in range(nz):
            faces_map[("+X", iy, iz)] = bm.faces.new((
                verts_map[(nx, iy, iz)],
                verts_map[(nx, iy + 1, iz)],
                verts_map[(nx, iy + 1, iz + 1)],
                verts_map[(nx, iy, iz + 1)],
            ))
            faces_map[("-X", iy, iz)] = bm.faces.new((
                verts_map[(0, iy + 1, iz)],
                verts_map[(0, iy, iz)],
                verts_map[(0, iy, iz + 1)],
                verts_map[(0, iy + 1, iz + 1)],
            ))

    for ix in range(nx):
        for iy in range(ny):
            faces_map[("+Z", ix, iy)] = bm.faces.new((
                verts_map[(ix, iy, nz)],
                verts_map[(ix + 1, iy, nz)],
                verts_map[(ix + 1, iy + 1, nz)],
                verts_map[(ix, iy + 1, nz)],
            ))
            faces_map[("-Z", ix, iy)] = bm.faces.new((
                verts_map[(ix, iy + 1, 0)],
                verts_map[(ix + 1, iy + 1, 0)],
                verts_map[(ix + 1, iy, 0)],
                verts_map[(ix, iy, 0)],
            ))

    return verts_map, faces_map


def _extrude_quad_patch(
    bm: bmesh.types.BMesh,
    patch_faces: Sequence[bmesh.types.BMFace],
    transform_fn: Callable[[Vector], Vector],
    cap_mat_index: Optional[int] = None,
    wall_mat_index: Optional[int] = None,
) -> Tuple[List[bmesh.types.BMFace], List[bmesh.types.BMFace], Dict[bmesh.types.BMVert, bmesh.types.BMVert]]:
    """Deterministically extrude a connected patch of quads while preserving 100% quad manifold topology."""
    patch_set: Set[bmesh.types.BMFace] = set(patch_faces)

    old_verts: List[bmesh.types.BMVert] = []
    seen_verts: Set[bmesh.types.BMVert] = set()
    boundary_half_edges: List[Tuple[bmesh.types.BMVert, bmesh.types.BMVert, int]] = []

    for f in patch_faces:
        f_verts = list(f.verts)
        n = len(f_verts)
        for v in f_verts:
            if v not in seen_verts:
                seen_verts.add(v)
                old_verts.append(v)
        for i in range(n):
            va = f_verts[i]
            vb = f_verts[(i + 1) % n]
            edge = bm.edges.get((va, vb))
            other_in_patch = any((lf in patch_set and lf != f) for lf in edge.link_faces)
            if not other_in_patch:
                boundary_half_edges.append((va, vb, f.material_index))

    vert_map: Dict[bmesh.types.BMVert, bmesh.types.BMVert] = {}
    for v in old_verts:
        vert_map[v] = bm.verts.new(transform_fn(v.co.copy()))

    face_specs = [([vert_map[v] for v in f.verts], f.material_index) for f in patch_faces]
    for f in patch_faces:
        bm.faces.remove(f)

    wall_faces: List[bmesh.types.BMFace] = []
    for va, vb, orig_mat in boundary_half_edges:
        wf = bm.faces.new((va, vb, vert_map[vb], vert_map[va]))
        wf.material_index = orig_mat if wall_mat_index is None else wall_mat_index
        wall_faces.append(wf)

    cap_faces: List[bmesh.types.BMFace] = []
    for new_vlist, orig_mat in face_specs:
        cf = bm.faces.new(new_vlist)
        cf.material_index = orig_mat if cap_mat_index is None else cap_mat_index
        cap_faces.append(cf)

    return cap_faces, wall_faces, vert_map


def _bridge_rings(
    bm: bmesh.types.BMesh,
    ring_a: Sequence[bmesh.types.BMVert],
    ring_b: Sequence[bmesh.types.BMVert],
    mat_index: int = 0,
) -> List[bmesh.types.BMFace]:
    n = len(ring_a)
    assert len(ring_b) == n, f"Ring size mismatch: {n} vs {len(ring_b)}"
    faces: List[bmesh.types.BMFace] = []
    for i in range(n):
        j = (i + 1) % n
        f = bm.faces.new((ring_a[i], ring_a[j], ring_b[j], ring_b[i]))
        f.material_index = mat_index
        faces.append(f)
    return faces


# ---------------------------------------------------------------------------
# 1. Head Generator (Char_Head) - Plush Bean/Capsule + Round Button Nose + C-Ears + Mouth
# ---------------------------------------------------------------------------

def _head_bean_surface(
    sx: float,
    sy: float,
    sz: float,
    spec: CharacterSpec,
    include_nose: bool = True,
) -> Vector:
    """Map unit sphere direction (sx, sy, sz) onto plush cylindrical Klubovna Vinyl-Toy head."""
    # Cylindrical-bean superellipsoid (p = 2.60 keeps cheeks & jaw full and rounded like a vinyl figure)
    p_exp = 2.60
    norm_p = (abs(sx) ** p_exp + abs(sy) ** p_exp + abs(sz) ** p_exp) ** (1.0 / p_exp)
    if norm_p > 1e-6:
        ux, uy, uz = sx / norm_p, sy / norm_p, sz / norm_p
    else:
        ux, uy, uz = sx, sy, sz

    z_mid = 0.5 * (spec.chin_z + spec.head_crown_z)
    half_h = 0.5 * (spec.head_crown_z - spec.chin_z)
    z = z_mid + uz * half_h

    # Full chubby lower cheeks & rounded jawline
    cheek_bell = math.exp(-((sz + 0.38) / 0.44) ** 2)
    rx = spec.head_half_width + spec.cheek_fullness * cheek_bell
    if sz > 0.50:
        rx *= 1.0 - 0.03 * ((sz - 0.50) / 0.50) ** 2

    ry = spec.head_half_depth
    if sy < 0.0:
        ry *= 0.94 + 0.055 * cheek_bell
    else:
        if sz < -0.25:
            ry *= 1.0 - 0.18 * ((-sz - 0.25) / 0.75) ** 1.4

    x = ux * rx
    y = uy * ry

    if sz < -0.55 and sy < 0.15:
        jaw_t = (-sz - 0.55) / 0.45
        z += 0.006 * (jaw_t ** 1.5) * max(0.0, -sy)

    # Front facial sculpting (-Y side), smoothly faded toward the temples (no hard cut-offs)
    front_w = max(0.0, min(1.0, (-sy - 0.05) / 0.35))
    front_w = front_w * front_w * (3.0 - 2.0 * front_w)
    if front_w > 0.0:
        # 1. Smooth shallow eye sockets (soft union of both sockets)
        sock_terms = []
        for side_sign in (-1.0, 1.0):
            dx = (x - side_sign * spec.eye_spacing_half) / (spec.eye_radius * 1.15)
            dz = (z - spec.eye_z) / (spec.eye_radius * 1.08)
            sock_terms.append(math.exp(-(dx * dx + dz * dz) * 1.15))
        sock = 1.0 - (1.0 - sock_terms[0]) * (1.0 - sock_terms[1])
        # Soft fill between the upper eye halves -> flat clean glabella (no nose-root ridge)
        gx = x / (spec.eye_spacing_half * 0.85)
        gz = (z - (spec.eye_z + 0.006)) / (spec.eye_radius * 1.05)
        glabella = 0.22 * math.exp(-(gx * gx) * 1.6 - (gz * gz) * 1.1)
        y += spec.socket_depth * min(1.0, sock + glabella) * front_w

        # 2. Gentle brow ridge fullness
        brow_dz = (z - (spec.eye_z + 0.046)) / 0.024
        brow_dx = x / 0.105
        y -= 0.0045 * math.exp(-(brow_dz * brow_dz + 0.5 * brow_dx * brow_dx)) * front_w

    # NOTE: the nose is a separate Char_Nose object (face_features.build_nose);
    # `include_nose` is kept only for API compatibility.
    return Vector((x, y, z))


def _project_front_y_on_head(x: float, z: float, spec: CharacterSpec, include_nose: bool = False) -> float:
    """Compute exact flush front (-Y) head surface coordinate for a given (x, z) point."""
    z_mid = 0.5 * (spec.chin_z + spec.head_crown_z)
    half_h = 0.5 * (spec.head_crown_z - spec.chin_z)
    sz = max(-0.96, min(0.96, (z - z_mid) / half_h))
    sx = max(-0.96, min(0.96, x / spec.head_half_width))
    for _ in range(3):
        rem = max(0.02, 1.0 - sx * sx - sz * sz)
        sy = -math.sqrt(rem)
        pt = _head_bean_surface(sx, sy, sz, spec, include_nose=include_nose)
        sx = max(-0.96, min(0.96, sx + (x - pt.x) / spec.head_half_width))
        sz = max(-0.96, min(0.96, sz + (z - pt.z) / half_h))
    sy = -math.sqrt(max(0.02, 1.0 - sx * sx - sz * sz))
    return _head_bean_surface(sx, sy, sz, spec, include_nose=include_nose).y


def _build_head(
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    bm = bmesh.new()
    nx, ny, nz = 16, 12, 16
    verts_map, faces_map = _build_grid_box(bm, nx, ny, nz)

    for (ix, iy, iz), v in verts_map.items():
        u = -1.0 + 2.0 * (ix / nx)
        vv = -1.0 + 2.0 * (iy / ny)
        w = -1.0 + 2.0 * (iz / nz)
        sx, sy, sz = _spherify_cube(u, vv, w)
        v.co = _head_bean_surface(sx, sy, sz, spec, include_nose=True)

    # Nose: separate smooth Char_Nose (face_features.build_nose) -> clean skin between the eyes.

    # 2. Flush Sculpted Mouth Crease (iz = 2 on nx=16 -> Z ~ 1.274 m, 100% flush!)
    mouth_patch = [faces_map[("-Y", ix, 2)] for ix in (6, 7, 8, 9)]
    mouth_verts: Set[bmesh.types.BMVert] = set()
    for f in mouth_patch:
        mouth_verts.update(f.verts)
    zs_m = sorted(v.co.z for v in mouth_verts)
    z_split = 0.5 * (zs_m[0] + zs_m[-1])
    for v in mouth_verts:
        mx = v.co.x * (spec.mouth_width * 0.52 / 0.040)
        mx = max(-spec.mouth_width * 0.52, min(spec.mouth_width * 0.52, mx))
        slant = 0.0035 * (mx / max(1e-4, spec.mouth_width * 0.5))
        taper = 1.0 - 0.45 * ((mx / max(1e-4, spec.mouth_width * 0.52)) ** 2)
        half_gap = 0.0038 * taper
        mz = spec.mouth_z + slant + (half_gap if v.co.z > z_split else -half_gap)
        my = _project_front_y_on_head(mx, mz, spec, include_nose=False)
        v.co = Vector((mx, my, mz))

    def _mouth_rim(co: Vector) -> Vector:
        slant = 0.0035 * (co.x / max(1e-4, spec.mouth_width * 0.5))
        mid_z = spec.mouth_z + slant
        nx_m = co.x * 0.90
        nz_m = mid_z + (co.z - mid_z) * 0.48
        ny_m = _project_front_y_on_head(nx_m, nz_m, spec, include_nose=False) + 0.0008
        return Vector((nx_m, ny_m, nz_m))

    mouth_cap1, _, _ = _extrude_quad_patch(bm, mouth_patch, _mouth_rim, cap_mat_index=0, wall_mat_index=0)

    def _mouth_inner(co: Vector) -> Vector:
        slant = 0.0035 * (co.x / max(1e-4, spec.mouth_width * 0.5))
        mid_z = spec.mouth_z + slant
        nx_m = co.x * 0.94
        nz_m = mid_z + (co.z - mid_z) * 0.40
        ny_m = _project_front_y_on_head(nx_m, nz_m, spec, include_nose=False) + 0.0065
        return Vector((nx_m, ny_m, nz_m))

    _extrude_quad_patch(bm, mouth_cap1, _mouth_inner, cap_mat_index=1, wall_mat_index=1)

    # Ears: separate sculpted C-pinna objects (face_features.build_ear).

    return _finalize_quad_object(
        bm=bm,
        name="Char_Head",
        collection=collection,
        materials=[materials["Mat_Skin"], materials["Mat_MouthInner"]],
        origin=(0.0, 0.0, 0.0),
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


# ---------------------------------------------------------------------------
# 2. Eyes, Deeply Socket-Tucked Eyelids & Bold Eyebrows
# ---------------------------------------------------------------------------

def _build_eyeball(
    name: str,
    center: Tuple[float, float, float],
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build 100% quad eyeball sphere facing -Y with crisp concentric pupil."""
    bm = bmesh.new()
    r = spec.eye_radius
    p_rad = math.radians(spec.pupil_angle_deg)

    n_cap = 4
    theta_cap = p_rad * 0.72
    cap_verts: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    for iu in range(n_cap + 1):
        for iv in range(n_cap + 1):
            u = -1.0 + 2.0 * (iu / n_cap)
            v = -1.0 + 2.0 * (iv / n_cap)
            sx, sz = _spherify_square(u, v)
            rho = math.hypot(sx, sz)
            th = rho * theta_cap
            if rho > 1e-6:
                px = r * math.sin(th) * (sx / rho)
                pz = r * math.sin(th) * (sz / rho)
            else:
                px, pz = 0.0, 0.0
            py = -r * math.cos(th)
            cap_verts[(iu, iv)] = bm.verts.new(Vector(center) + Vector((px, py, pz)))

    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                cap_verts[(iu, iv)],
                cap_verts[(iu + 1, iv)],
                cap_verts[(iu + 1, iv + 1)],
                cap_verts[(iu, iv + 1)],
            ))
            f.material_index = 1

    ring_prev: List[bmesh.types.BMVert] = []
    for iu in range(n_cap):
        ring_prev.append(cap_verts[(iu, 0)])
    for iv in range(n_cap):
        ring_prev.append(cap_verts[(n_cap, iv)])
    for iu in range(n_cap, 0, -1):
        ring_prev.append(cap_verts[(iu, n_cap)])
    for iv in range(n_cap, 0, -1):
        ring_prev.append(cap_verts[(0, iv)])

    angles = [math.atan2(v.co.z - center[2], v.co.x - center[0]) for v in ring_prev]

    ring_specs = [
        (p_rad * 0.96, 1),
        (p_rad * 1.03, 1),
        (p_rad * 1.12, 0),
        (math.radians(36.0), 0),
        (math.radians(64.0), 0),
        (math.radians(94.0), 0),
        (math.radians(124.0), 0),
        (math.radians(152.0), 0),
    ]

    for th, mat_idx in ring_specs:
        ring_next = [
            bm.verts.new(Vector(center) + Vector((r * math.sin(th) * math.cos(a), -r * math.cos(th), r * math.sin(th) * math.sin(a))))
            for a in angles
        ]
        _bridge_rings(bm, ring_prev, ring_next, mat_index=mat_idx)
        ring_prev = ring_next

    back_verts: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    perim_coords: List[Tuple[int, int]] = []
    for iu in range(n_cap):
        perim_coords.append((iu, 0))
    for iv in range(n_cap):
        perim_coords.append((n_cap, iv))
    for iu in range(n_cap, 0, -1):
        perim_coords.append((iu, n_cap))
    for iv in range(n_cap, 0, -1):
        perim_coords.append((0, iv))
    for idx, key in enumerate(perim_coords):
        back_verts[key] = ring_prev[idx]

    th_back = math.radians(152.0)
    th_span = math.pi - th_back
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            u = -1.0 + 2.0 * (iu / n_cap)
            v = -1.0 + 2.0 * (iv / n_cap)
            sx, sz = _spherify_square(u, v)
            rho = math.hypot(sx, sz)
            th = math.pi - rho * th_span
            if rho > 1e-6:
                px = r * math.sin(th) * (sx / rho)
                pz = r * math.sin(th) * (sz / rho)
            else:
                px, pz = 0.0, 0.0
            py = -r * math.cos(th)
            back_verts[(iu, iv)] = bm.verts.new(Vector(center) + Vector((px, py, pz)))

    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                back_verts[(iu, iv + 1)],
                back_verts[(iu + 1, iv + 1)],
                back_verts[(iu + 1, iv)],
                back_verts[(iu, iv)],
            ))
            f.material_index = 0

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_EyeWhite"], materials["Mat_EyePupil"]],
        origin=center,
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


def _build_eyelid(
    name: str,
    center: Tuple[float, float, float],
    side_sign: float,
    is_upper: bool,
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build sleek spherical eyelid shell whose rear rim buries cleanly inside Char_Head."""
    bm = bmesh.new()
    r_in = spec.eye_radius + 0.0005
    r_out_front = spec.eye_radius + (0.0028 if is_upper else 0.0020)
    r_out_back = spec.eye_radius + 0.0110

    n_az = 10
    n_el = 3
    az_min, az_max = math.radians(-85.0), math.radians(85.0)

    # Rest (open) pose: the shell front edge sits behind the eyeball equator, fully buried
    # inside Char_Head. Blink / squint (Task #05) rotates the lids about the eye pivot.
    if is_upper:
        el_front_base = math.radians(spec.eyelid_rest_upper_deg)
        el_back = el_front_base + math.radians(70.0)
    else:
        el_front_base = math.radians(spec.eyelid_rest_lower_deg)
        el_back = el_front_base - math.radians(65.0)

    inner_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    outer_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    c_vec = Vector(center)

    for ia in range(n_az + 1):
        az = az_min + (az_max - az_min) * (ia / n_az)
        lid_slant = math.radians(-6.0 * side_sign * math.sin(az)) if is_upper else 0.0
        corner_tuck = (abs(math.sin(az)) ** 2.0) * math.radians(10.0 if is_upper else -10.0)
        el_start = el_front_base + lid_slant + corner_tuck

        for ie in range(n_el + 1):
            t_el = ie / n_el
            el = el_start + (el_back - el_start) * t_el
            dir_vec = Vector((
                math.cos(el) * math.sin(az),
                -math.cos(el) * math.cos(az),
                math.sin(el),
            ))
            # Pull rear rings (+Y) smoothly inward into skull so zero visible seam/bag!
            bury_y = Vector((0.0, 0.012 * (t_el ** 1.5), 0.0))
            r_out = r_out_front + (r_out_back - r_out_front) * (t_el ** 1.3)
            inner_grid[(ia, ie)] = bm.verts.new(c_vec + dir_vec * r_in + bury_y)
            outer_grid[(ia, ie)] = bm.verts.new(c_vec + dir_vec * r_out + bury_y)

    for ia in range(n_az):
        for ie in range(n_el):
            bm.faces.new((
                outer_grid[(ia, ie)],
                outer_grid[(ia + 1, ie)],
                outer_grid[(ia + 1, ie + 1)],
                outer_grid[(ia, ie + 1)],
            ))
            bm.faces.new((
                inner_grid[(ia, ie + 1)],
                inner_grid[(ia + 1, ie + 1)],
                inner_grid[(ia + 1, ie)],
                inner_grid[(ia, ie)],
            ))

    for ia in range(n_az):
        bm.faces.new((inner_grid[(ia, 0)], inner_grid[(ia + 1, 0)], outer_grid[(ia + 1, 0)], outer_grid[(ia, 0)]))
        bm.faces.new((outer_grid[(ia, n_el)], outer_grid[(ia + 1, n_el)], inner_grid[(ia + 1, n_el)], inner_grid[(ia, n_el)]))
    for ie in range(n_el):
        bm.faces.new((outer_grid[(0, ie)], outer_grid[(0, ie + 1)], inner_grid[(0, ie + 1)], inner_grid[(0, ie)]))
        bm.faces.new((inner_grid[(n_az, ie)], inner_grid[(n_az, ie + 1)], outer_grid[(n_az, ie + 1)], outer_grid[(n_az, ie)]))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Skin"]],
        origin=center,
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


def _build_lashes(
    name: str,
    center: Tuple[float, float, float],
    side_sign: float,
    spec: CharacterSpec,
    surf,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Upper eyelashes: a thin dark band on the upper rim of the eye socket, bound to `Head`.

    The upper lid rests buried in the head (its leading edge 4-14 mm under the skin), so the band sits where
    the eye leaves the head: per column across the eye, the angle above the eye's front at which a point on the
    eyeball's surface enters the head is found by bisection. From there the band rises up and 31 deg forward
    (in world space: at the rim the skin faces forward and down, so a direction taken from the skin would point
    the lashes at the viewer and hide their length), 4 mm (inner corner) to 7 mm (outer corner) long, 3.2 mm
    thick at the root, the outer corner flicking outward; a band point that would sink into the skin is pushed
    out along the skin normal. The brow starts only 12 mm above the eye's top, so the look rests on three spikes
    at the outer corner (12, 9.8 and 7.9 mm), pointing outward and up where no brow is in the way. The sizes suit
    the big cartoon eyes (7 cm across): smaller lashes vanish at the distance the game shows faces from. It does
    not move with a blink. Godot shows it only for characters with `lashes` on.
    """
    c_eye = Vector(center)
    r_probe = spec.eye_radius + 0.0004
    n_cols, n_rows = 9, 3
    u_span = 0.86

    def _smooth(t: float) -> float:
        t = max(0.0, min(1.0, t))
        return t * t * (3.0 - 2.0 * t)

    def _probe(x0: float, alpha: float) -> Vector:
        ryz = math.sqrt(max(1e-8, r_probe * r_probe - x0 * x0))
        return c_eye + Vector((x0, -ryz * math.cos(alpha), ryz * math.sin(alpha)))

    rims: List[Tuple[float, float, float]] = []          # (u, x0, rim angle)
    for ic in range(n_cols + 1):
        u = -u_span + 2.0 * u_span * ic / n_cols
        x0 = u * spec.eye_radius * 0.96
        lo, hi = math.radians(-30.0), math.radians(89.0)
        if surf.signed_distance(_probe(x0, lo)) <= 0.0 or surf.signed_distance(_probe(x0, hi)) >= 0.0:
            continue                                # the eye does not show in this column (deep corner)
        for _step in range(30):
            mid = 0.5 * (lo + hi)
            if surf.signed_distance(_probe(x0, mid)) > 0.0:
                lo = mid
            else:
                hi = mid
        rims.append((u, x0, 0.5 * (lo + hi)))
    if len(rims) < 6:
        raise ValueError(f"{name}: the socket rim was found in only {len(rims)} of {n_cols + 1} columns")
    n_cols = len(rims) - 1

    front: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    back: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    bm = bmesh.new()
    direction = Vector((0.0, -0.60, 1.0)).normalized()            # up, 31 deg forward (the face looks to -Y)
    across = Vector((1.0, 0.0, 0.0)).cross(direction).normalized()  # band thickness: the front grid forward-down
    for ic, (u, x0, alpha) in enumerate(rims):
        outer = u * side_sign                       # +1 at the outer corner, -1 at the inner corner
        root = _probe(x0, alpha)
        length = 0.0040 + 0.0030 * _smooth((outer + 1.0) * 0.5)
        flick = Vector((side_sign, 0.0, 0.0)) * 0.0040 * max(0.0, outer) ** 2
        for ir in range(n_rows + 1):
            t = ir / n_rows
            centre = root + direction * (length * t - 0.0008) + flick * t * t
            half = 0.0016 + (0.0004 - 0.0016) * t
            depth = surf.signed_distance(centre)
            if ir > 0 and depth < half:             # keep the band out of the skin above the rim
                _loc, skin_n, _i, _d = surf.bvh.find_nearest(centre)
                centre = centre + skin_n.normalized() * (half - depth)
            for grid, s in ((front, 1.0), (back, -1.0)):
                grid[(ic, ir)] = bm.verts.new(centre + across * (s * half))

    for ic in range(n_cols):
        for ir in range(n_rows):
            bm.faces.new((front[(ic, ir)], front[(ic + 1, ir)], front[(ic + 1, ir + 1)], front[(ic, ir + 1)]))
            bm.faces.new((back[(ic, ir + 1)], back[(ic + 1, ir + 1)], back[(ic + 1, ir)], back[(ic, ir)]))
        bm.faces.new((back[(ic, 0)], back[(ic + 1, 0)], front[(ic + 1, 0)], front[(ic, 0)]))
        bm.faces.new((front[(ic, n_rows)], front[(ic + 1, n_rows)], back[(ic + 1, n_rows)], back[(ic, n_rows)]))
    for ir in range(n_rows):
        bm.faces.new((front[(0, ir)], front[(0, ir + 1)], back[(0, ir + 1)], back[(0, ir)]))
        bm.faces.new((back[(n_cols, ir)], back[(n_cols, ir + 1)], front[(n_cols, ir + 1)], front[(n_cols, ir)]))

    # Three spikes at the outer corner: 4-sided tapered tubes leaning outward and up, the outermost furthest.
    for k, (u, x0, alpha) in enumerate(sorted(rims, key=lambda r: -r[0] * side_sign)[:3]):
        root = _probe(x0, alpha)
        _loc, skin_n, _i, _d = surf.bvh.find_nearest(root)
        skin_n = skin_n.normalized()
        axis = (direction + Vector((side_sign * (1.3 - 0.35 * k), 0.0, 0.0))).normalized()
        side_a = axis.cross(Vector((0.0, 0.0, 1.0))).normalized()
        side_b = axis.cross(side_a).normalized()
        scale = 1.0 - 0.18 * k
        rings = []
        for along, radius in ((-0.0008, 0.0018), (0.0060 * scale, 0.0011), (0.0120 * scale, 0.0003)):
            c_ring = root + axis * along
            rings.append([bm.verts.new(c_ring + (side_a * math.cos(k * math.pi / 2.0)
                                                 + side_b * math.sin(k * math.pi / 2.0)) * radius)
                          for k in range(4)])
        for ra, rb in zip(rings[:-1], rings[1:]):
            for k in range(4):
                bm.faces.new((ra[k], ra[(k + 1) % 4], rb[(k + 1) % 4], rb[k]))
        bm.faces.new(tuple(reversed(rings[0])))
        bm.faces.new(tuple(rings[-1]))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Lash"]],
        origin=center,
        subd_viewport=1,
        subd_render=1,
    )


# ---------------------------------------------------------------------------
# 3. Unified Watertight Body Generator (Pronated Expressive Hands + Sturdy Legs)
# ---------------------------------------------------------------------------

def _rotate_around_axis(vec: Vector, axis: Vector, angle_rad: float) -> Vector:
    """Rodrigues rotation of `vec` around unit `axis` by `angle_rad`."""
    ca = math.cos(angle_rad)
    sa = math.sin(angle_rad)
    return vec * ca + axis.cross(vec) * sa + axis * (axis.dot(vec) * (1.0 - ca))


def _compute_thumb_frame(
    spec: CharacterSpec,
    wrist_center: Vector,
    hand_dir: Vector,
    hand_dorsal: Vector,
    pinky_dir: Vector,
) -> Dict[str, object]:
    """Compute shared mirror-symmetric lower radial-palmar thumb root, 46-deg opposable frame,
    and phalanx centerline points used identically by `base_body.py` and `rig.py`.
    """
    radial_dir = -pinky_dir
    palmar_dir = -hand_dorsal

    # Exact analytical positions of the 4 corners of `thumb_quad` on `palm_ring_prox` (0.015) & `palm_ring_mid` (0.044)
    th0 = math.radians(168.75)
    c_th, s_th = math.cos(th0), math.sin(th0)

    def _saddle_corners(dist_p: float, hw: float, ht: float, p_shift: float, bb: float, tw: float) -> Tuple[Vector, Vector]:
        pc = wrist_center + hand_dir * dist_p + pinky_dir * p_shift
        u_val = (1.0 - bb) * c_th + bb * (-1.0)
        v_top = (1.0 - bb) * s_th + bb * 0.86
        v_bot = (1.0 - bb) * (-s_th) + bb * (-0.90)
        p_top = (
            pc
            + pinky_dir * (hw * u_val)
            + hand_dorsal * (ht * v_top)
            + radial_dir * (0.0040 * tw)
            + palmar_dir * (0.0072 * tw)
        )
        p_bot = (
            pc
            + pinky_dir * (hw * u_val)
            + hand_dorsal * (ht * v_bot)
            + radial_dir * (0.0070 * tw)
            + palmar_dir * (spec.thenar_pad_fullness * 1.08 * tw)
        )
        return p_top, p_bot

    p_prox_0, p_prox_15 = _saddle_corners(
        0.015, spec.palm_half_width * 0.93, spec.palm_half_thick * 1.06, -0.003, 0.32, 0.72
    )
    p_mid_0, p_mid_15 = _saddle_corners(
        0.044, spec.palm_half_width * 1.02, spec.palm_half_thick * 1.02, -0.004, 0.70, 1.00
    )
    tc0 = 0.25 * (p_prox_0 + p_mid_0 + p_mid_15 + p_prox_15)

    # Rest A-pose thumb direction: ~38.5 deg radial abduction + ~32 deg palmar pitch
    abd_r = math.radians(spec.thumb_abduct_deg)
    pit_r = math.radians(spec.thumb_pitch_palmar_deg)
    in_palm = (hand_dir * math.cos(abd_r) + radial_dir * math.sin(abd_r)).normalized()
    thumb_dir = (in_palm * math.cos(pit_r) + palmar_dir * math.sin(pit_r)).normalized()

    # Pure mirror-symmetric Gram-Schmidt orthonormal basis (zero cross products -> identical Left/Right symmetry!)
    dorsal_perp0 = (hand_dorsal - thumb_dir * hand_dorsal.dot(thumb_dir)).normalized()
    ulnar_raw = pinky_dir - thumb_dir * pinky_dir.dot(thumb_dir)
    ulnar_perp = (ulnar_raw - dorsal_perp0 * ulnar_raw.dot(dorsal_perp0)).normalized()

    # ~46 deg opposition roll: thumb pad (-thumb_dorsal) aims diagonally across palm toward Index & Middle pads!
    opp_r = math.radians(spec.thumb_oppose_deg)
    thumb_dorsal = (dorsal_perp0 * math.cos(opp_r) - ulnar_perp * math.sin(opp_r)).normalized()
    thumb_pad_dir = -thumb_dorsal
    thumb_side = (ulnar_perp * math.cos(opp_r) + dorsal_perp0 * math.sin(opp_r)).normalized()

    t_base_c = tc0 + thumb_dir * 0.014
    t_pts: List[Vector] = [t_base_c]
    seg_dorsals: List[Vector] = [thumb_dorsal]

    # Refined 2-phalange Vinyl-Toy thumb (~20-24% slimmer cross-section -> ~1.14x vs Index, +7% sleeker distal length!)
    step_defs = (
        (0.0220, spec.thumb_prox_radius, 0.0122, 0.0130, 10.0),
        (0.0205, spec.thumb_dist_radius, 0.0110, 0.0124, 19.0),
        (0.0140, 0.0086, 0.0078, 0.0084, 26.0),
    )
    c_cur = t_base_c
    for s_len, _rw, _rd, _rp, t_curl_deg in step_defs:
        tcr = math.radians(t_curl_deg)
        seg_dir = (thumb_dir * math.cos(tcr) + thumb_pad_dir * math.sin(tcr)).normalized()
        seg_dor = (thumb_dorsal * math.cos(tcr) + thumb_dir * math.sin(tcr)).normalized()
        c_cur = c_cur + seg_dir * s_len
        t_pts.append(c_cur)
        seg_dorsals.append(seg_dor)

    return {
        "tc0": tc0,
        "saddle_verts": (p_prox_0, p_mid_0, p_mid_15, p_prox_15),
        "thumb_dir": thumb_dir,
        "thumb_dorsal": thumb_dorsal,
        "thumb_pad_dir": thumb_pad_dir,
        "thumb_side": thumb_side,
        "t_pts": t_pts,
        "seg_dorsals": seg_dorsals,
        "step_defs": step_defs,
    }


def _build_body(
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build 100% pure-quad unified body mesh matching turnaround proportions."""
    bm = bmesh.new()
    nx, ny, nz = 6, 6, 8
    verts_map, faces_map = _build_grid_box(bm, nx, ny, nz)

    z_levels = [
        spec.hip_joint_z,          # iz=0: 0.695
        0.765,                     # iz=1
        spec.waist_z,              # iz=2: 0.855
        0.950,                     # iz=3
        spec.armpit_z,             # iz=4: 1.035
        1.080,                     # iz=5
        1.120,                     # iz=6
        1.152,                     # iz=7
        1.182,                     # iz=8
    ]
    rx_levels = [
        spec.hip_half_width,
        spec.hip_half_width + 0.004,
        spec.waist_half_width,
        spec.chest_half_width - 0.002,
        spec.chest_half_width,
        spec.shoulder_half_width,
        spec.shoulder_half_width,
        spec.shoulder_half_width - 0.022,
        0.100,
    ]
    ry_levels = [
        spec.torso_half_depth,
        spec.torso_half_depth + 0.008,
        spec.torso_half_depth + 0.010,
        spec.torso_half_depth + 0.005,
        spec.torso_half_depth + 0.002,
        spec.torso_half_depth,
        spec.torso_half_depth - 0.006,
        0.092,
        0.082,
    ]
    y_off_levels = [0.002, -0.006, -0.010, -0.006, -0.002, 0.002, 0.006, 0.010, 0.014]

    pelvis_u_map = [-1.0, -0.58, -0.10, 0.0, 0.10, 0.58, 1.0]

    for (ix, iy, iz), v in verts_map.items():
        if iz == 0:
            u = pelvis_u_map[ix]
        elif iz == 1:
            u = 0.5 * pelvis_u_map[ix] + 0.5 * (-1.0 + 2.0 * (ix / nx))
        else:
            u = -1.0 + 2.0 * (ix / nx)

        vv = -1.0 + 2.0 * (iy / ny)
        sx, sy = _spherify_square(u, vv)
        z = z_levels[iz]
        rx = rx_levels[iz]
        ry = ry_levels[iz]
        y_off = y_off_levels[iz]

        if iz == 0:
            crotch_w = max(0.0, 1.0 - abs(u) * 3.8)
            z = spec.hip_joint_z - (spec.hip_joint_z - spec.crotch_z) * crotch_w

        v.co = Vector((sx * rx, sy * ry + y_off, z))

    # --- A) Smooth Sturdy Neck ---
    neck_patch = [faces_map[("+Z", ix, iy)] for ix in range(1, 5) for iy in range(1, 5)]
    neck_base_verts: Set[bmesh.types.BMVert] = set()
    for f in neck_patch:
        neck_base_verts.update(f.verts)
    for v in neck_base_verts:
        dx = v.co.x
        dy = v.co.y - 0.014
        r_n = math.hypot(dx / 0.088, dy / 0.082)
        if r_n > 0.65:
            v.co.x = dx / r_n
            v.co.y = 0.014 + dy / r_n
            v.co.z = 1.190

    neck_rings = [
        (1.204, spec.neck_radius_x * 1.03, spec.neck_radius_y * 1.03, 0.015),
        (1.230, spec.neck_radius_x * 0.98, spec.neck_radius_y * 0.98, 0.016),
        (1.265, spec.neck_radius_x * 0.94, spec.neck_radius_y * 0.94, 0.016),
    ]
    cur_neck = neck_patch
    for nz_val, nrx, nry, ny_c in neck_rings:
        def _neck_step(co: Vector, z_t: float = nz_val, rx_t: float = nrx, ry_t: float = nry, yc: float = ny_c) -> Vector:
            dx = co.x
            dy = co.y - yc
            r_cur = math.hypot(dx / max(1e-4, rx_t), dy / max(1e-4, ry_t))
            scale = (0.85 if r_cur < 0.65 else (1.0 / r_cur))
            return Vector((dx * scale, yc + dy * scale, z_t))
        cur_neck, _, _ = _extrude_quad_patch(bm, cur_neck, _neck_step, cap_mat_index=0, wall_mat_index=0)

    # --- B) Sturdy Column Legs + Chunky Rounded Feet (Flat Soles at Z = 0.000) ---
    for side_sign, ix_range in ((1.0, range(4, 6)), (-1.0, range(0, 2))):
        leg_faces = [faces_map[("-Z", ix, iy)] for ix in ix_range for iy in range(ny)]
        for lf in leg_faces:
            bm.faces.remove(lf)

        ix0 = 4 if side_sign > 0 else 0
        ix1 = ix0 + 2
        leg_ring0: List[bmesh.types.BMVert] = []
        for ix in range(ix0, ix1):
            leg_ring0.append(verts_map[(ix, ny, 0)])
        for iy in range(ny, 0, -1):
            leg_ring0.append(verts_map[(ix1, iy, 0)])
        for ix in range(ix1, ix0, -1):
            leg_ring0.append(verts_map[(ix, 0, 0)])
        for iy in range(0, ny):
            leg_ring0.append(verts_map[(ix0, iy, 0)])

        leg_cx = side_sign * spec.leg_spacing_half
        scx = sum(v.co.x for v in leg_ring0) / len(leg_ring0)
        scy = sum(v.co.y for v in leg_ring0) / len(leg_ring0)
        leg_angles = [math.atan2(v.co.y - scy, v.co.x - scx) for v in leg_ring0]

        for v, ang in zip(leg_ring0, leg_angles):
            v.co.x = 0.45 * v.co.x + 0.55 * (leg_cx + spec.thigh_radius * 1.03 * math.cos(ang))
            v.co.y = 0.45 * v.co.y + 0.55 * (spec.thigh_radius * 1.06 * math.sin(ang))

        leg_sections = [
            (0.650, spec.thigh_radius * 1.02, spec.thigh_radius * 1.06, 0.002),
            (0.525, spec.thigh_radius * 0.97, spec.thigh_radius * 1.02, 0.000),
            (0.428, spec.knee_radius * 1.03, spec.knee_radius * 1.05, -0.003),
            (spec.knee_z, spec.knee_radius, spec.knee_radius * 1.05, -0.006),
            (0.342, spec.knee_radius * 0.99, spec.knee_radius * 1.03, -0.002),
            (0.235, spec.calf_radius, spec.calf_radius * 1.07, 0.006),
            (0.132, spec.ankle_radius * 1.07, spec.ankle_radius * 1.08, 0.003),
            (spec.ankle_z, spec.ankle_radius, spec.ankle_radius * 1.05, 0.002),
        ]

        ring_prev = leg_ring0
        for lz, lrx, lry, lyc in leg_sections:
            ring_next = [
                bm.verts.new(Vector((leg_cx + lrx * math.cos(a), lyc + lry * math.sin(a), lz)))
                for a in leg_angles
            ]
            _bridge_rings(bm, ring_prev, ring_next, mat_index=0)
            ring_prev = ring_next

        def _foot_ring_pos(ang: float, z_val: float, width_s: float, front_y: float, back_y: float) -> Vector:
            ca, sa = math.cos(ang), math.sin(ang)
            y_mid = 0.5 * (front_y + back_y)
            y_half = 0.5 * (back_y - front_y)
            ca_round = math.copysign(abs(ca) ** 0.80, ca)
            sa_round = math.copysign(abs(sa) ** 0.85, sa)
            toe_broaden = 1.0 + 0.14 * max(0.0, -sa)
            fx = leg_cx + spec.foot_width_half * width_s * toe_broaden * ca_round
            fy = y_mid + y_half * sa_round
            return Vector((fx, fy, z_val))

        foot_sections = [
            (0.064, 0.96, -0.124, 0.052),
            (0.038, 1.03, spec.foot_toe_y, spec.foot_heel_y),
            (0.010, 1.00, spec.foot_toe_y * 0.99, spec.foot_heel_y * 0.99),
            (0.000, 0.96, spec.foot_toe_y * 0.96, spec.foot_heel_y * 0.96),
        ]
        for fz, ws, fy_f, fy_b in foot_sections:
            ring_next = [bm.verts.new(_foot_ring_pos(a, fz, ws, fy_f, fy_b)) for a in leg_angles]
            _bridge_rings(bm, ring_prev, ring_next, mat_index=0)
            ring_prev = ring_next

        sole_inset_ring = [
            bm.verts.new(Vector((
                leg_cx + (v.co.x - leg_cx) * 0.82,
                -0.052 + (v.co.y + 0.052) * 0.82,
                0.000,
            )))
            for v in ring_prev
        ]
        _bridge_rings(bm, ring_prev, sole_inset_ring, mat_index=0)

        sole_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
        idx = 0
        for ix_l in range(0, 2):
            sole_grid[(ix_l, ny)] = sole_inset_ring[idx]; idx += 1
        for iy_l in range(ny, 0, -1):
            sole_grid[(2, iy_l)] = sole_inset_ring[idx]; idx += 1
        for ix_l in range(2, 0, -1):
            sole_grid[(ix_l, 0)] = sole_inset_ring[idx]; idx += 1
        for iy_l in range(0, ny):
            sole_grid[(0, iy_l)] = sole_inset_ring[idx]; idx += 1

        for iy_l in range(1, ny):
            v_left = sole_grid[(0, iy_l)]
            v_right = sole_grid[(2, iy_l)]
            sole_grid[(1, iy_l)] = bm.verts.new(Vector((
                0.5 * (v_left.co.x + v_right.co.x),
                0.5 * (v_left.co.y + v_right.co.y),
                0.000,
            )))

        for ix_l in range(2):
            for iy_l in range(ny):
                bm.faces.new((
                    sole_grid[(ix_l, iy_l + 1)],
                    sole_grid[(ix_l + 1, iy_l + 1)],
                    sole_grid[(ix_l + 1, iy_l)],
                    sole_grid[(ix_l, iy_l)],
                ))

    # --- C) Sturdier Arms + Natural Pronation (~38 deg) + Big Expressive 5-Fingered Hands ---
    for side_tag, side_sign in (("+X", 1.0), ("-X", -1.0)):
        arm_patch = [faces_map[(side_tag, iy, iz)] for iy in range(1, 5) for iz in range(4, 8)]
        for af in arm_patch:
            bm.faces.remove(af)

        ix_side = nx if side_sign > 0 else 0
        dorsal_8: List[bmesh.types.BMVert] = [
            verts_map[(ix_side, 1, 6)],
            verts_map[(ix_side, 1, 7)],
            verts_map[(ix_side, 1, 8)],
            verts_map[(ix_side, 2, 8)],
            verts_map[(ix_side, 3, 8)],
            verts_map[(ix_side, 4, 8)],
            verts_map[(ix_side, 5, 8)],
            verts_map[(ix_side, 5, 7)],
        ]
        palmar_8: List[bmesh.types.BMVert] = [
            verts_map[(ix_side, 5, 6)],
            verts_map[(ix_side, 5, 5)],
            verts_map[(ix_side, 5, 4)],
            verts_map[(ix_side, 4, 4)],
            verts_map[(ix_side, 3, 4)],
            verts_map[(ix_side, 2, 4)],
            verts_map[(ix_side, 1, 4)],
            verts_map[(ix_side, 1, 5)],
        ]
        arm_ring0 = dorsal_8 + palmar_8

        def _bridge_arm(r_a: List[bmesh.types.BMVert], r_b: List[bmesh.types.BMVert]) -> None:
            if side_sign > 0:
                _bridge_rings(bm, r_a, r_b, mat_index=0)
            else:
                _bridge_rings(bm, list(reversed(r_a)), list(reversed(r_b)), mat_index=0)

        ang_rad = math.radians(spec.arm_angle_deg)
        arm_dir = Vector((side_sign * math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
        base_dorsal_dir = Vector((side_sign * math.cos(ang_rad), 0.0, math.sin(ang_rad))).normalized()
        base_pinky_dir = Vector((0.0, 1.0, 0.0))

        # Pronation sign: rotate dorsal_dir toward front (-Y) so back of hand faces front-outward!
        # Check cross product: for +X arm, arm_dir ~ (+0.54, 0, -0.84), base_dorsal ~ (+0.84, 0, +0.54).
        # arm_dir.cross(base_dorsal) = (0, -0.54*0.54 - (-0.84*0.84), 0) = (0, +0.41, 0) = +Y!
        # So NEGATIVE rotation around arm_dir rotates +dorsal toward -Y (front)!
        # For -X arm, arm_dir ~ (-0.54, 0, -0.84), base_dorsal ~ (-0.84, 0, +0.54).
        # arm_dir.cross(base_dorsal) = (0, -(-0.54*0.54 - (-0.84*-0.84)), 0) = (0, -0.41, 0) = -Y!
        # So POSITIVE rotation around arm_dir rotates +dorsal toward -Y (front)!
        pron_sign = -side_sign
        max_pron_rad = math.radians(spec.wrist_pronation_deg) * pron_sign

        sh_origin = Vector((side_sign * (spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020))

        ring_thetas: List[float] = []
        for k in range(8):
            ring_thetas.append(math.radians(168.75 - k * 22.5))
        for k in range(8):
            ring_thetas.append(math.radians(-11.25 - k * 22.5))

        total_arm_len = spec.upper_arm_length + spec.forearm_length
        # Progressive forearm pronation (0% at shoulder -> 25% at elbow -> 100% at wrist!)
        arm_stations = [
            (0.028, 0.058, 0.060, 0.004, 0.0, 0.00),
            (0.100, spec.upper_arm_radius, spec.upper_arm_radius, 0.008, 0.0, 0.08),
            (0.165, spec.elbow_radius * 1.03, spec.elbow_radius * 1.02, 0.012, 0.0, 0.18),
            (spec.upper_arm_length, spec.elbow_radius, spec.elbow_radius * 1.04, 0.014, 3.0, 0.30),
            (spec.upper_arm_length + 0.048, 0.053, 0.051, 0.006, 5.0, 0.58),
            (total_arm_len - 0.055, 0.048, 0.042, -0.008, 8.0, 0.84),
            (total_arm_len, spec.wrist_radius_y, spec.wrist_radius_thick, -0.018, 10.0, 1.00),
        ]

        ring_prev = arm_ring0
        wrist_center = sh_origin
        wrist_dorsal = base_dorsal_dir
        wrist_pinky = base_pinky_dir

        for s_dist, ry_w, rd_t, y_curve, curl_deg, pron_frac in arm_stations:
            pron_ang = max_pron_rad * pron_frac
            p_dorsal = _rotate_around_axis(base_dorsal_dir, arm_dir, pron_ang).normalized()
            p_pinky = _rotate_around_axis(base_pinky_dir, arm_dir, pron_ang).normalized()

            curl_r = math.radians(curl_deg)
            local_dorsal = (p_dorsal * math.cos(curl_r) + arm_dir * math.sin(curl_r)).normalized()
            c_pt = sh_origin + arm_dir * s_dist + Vector((0.0, y_curve, 0.0))

            wrist_center = c_pt
            wrist_dorsal = local_dorsal
            wrist_pinky = p_pinky

            ring_next = [
                bm.verts.new(c_pt + p_pinky * (ry_w * math.cos(th)) + local_dorsal * (rd_t * math.sin(th)))
                for th in ring_thetas
            ]
            _bridge_arm(ring_prev, ring_next)
            ring_prev = ring_next

        # Hand frame inherits pronated wrist orientation + gentle relaxed inward curl
        hand_curl_rad = math.radians(16.0)
        hand_dir = (arm_dir * math.cos(hand_curl_rad) - wrist_dorsal * math.sin(hand_curl_rad)).normalized()
        hand_dorsal = (wrist_dorsal * math.cos(hand_curl_rad) + arm_dir * math.sin(hand_curl_rad)).normalized()
        pinky_dir = wrist_pinky

        col_widths = [0.39, 0.15, 0.39, 0.15, 0.38, 0.15, 0.39]
        u_nodes = [-1.0]
        for cw in col_widths:
            u_nodes.append(u_nodes[-1] + cw)

        def _make_palm_ring(
            dist_p: float,
            half_w: float,
            half_t: float,
            p_shift: float,
            box_blend: float,
            thenar_w: float = 0.0,
        ) -> List[bmesh.types.BMVert]:
            p_center = wrist_center + hand_dir * dist_p + pinky_dir * p_shift
            radial_dir = -pinky_dir
            palmar_dir = -hand_dorsal
            full = spec.thenar_pad_fullness * thenar_w
            verts_16: List[bmesh.types.BMVert] = []
            for k in range(8):
                th = ring_thetas[k]
                ell_u, ell_v = math.cos(th), math.sin(th)
                grid_u = u_nodes[k]
                arch_v = 1.0 - 0.14 * (grid_u * grid_u)
                u_val = (1.0 - box_blend) * ell_u + box_blend * grid_u
                v_val = (1.0 - box_blend) * ell_v + box_blend * arch_v
                pt = p_center + pinky_dir * (half_w * u_val) + hand_dorsal * (half_t * v_val)
                if thenar_w > 0.0:
                    if k == 0:
                        pt = pt + radial_dir * (0.0040 * thenar_w) + palmar_dir * (0.0072 * thenar_w)
                    elif k == 1:
                        pt = pt + radial_dir * (0.0015 * thenar_w) + palmar_dir * (0.0020 * thenar_w)
                verts_16.append(bm.verts.new(pt))
            for k in range(8):
                th = ring_thetas[8 + k]
                ell_u, ell_v = math.cos(th), math.sin(th)
                grid_u = u_nodes[7 - k]
                arch_v = -(1.0 - 0.10 * (grid_u * grid_u))
                u_val = (1.0 - box_blend) * ell_u + box_blend * grid_u
                v_val = (1.0 - box_blend) * ell_v + box_blend * arch_v
                pt = p_center + pinky_dir * (half_w * u_val) + hand_dorsal * (half_t * v_val)
                if thenar_w > 0.0:
                    # Plush palmar-radial thenar eminence (`palcove brisko`) + subtle hypothenar heel pad
                    if k == 7:
                        pt = pt + radial_dir * (0.0070 * thenar_w) + palmar_dir * (full * 1.08)
                    elif k == 6:
                        pt = pt + radial_dir * (0.0040 * thenar_w) + palmar_dir * (full * 1.18)
                    elif k == 5:
                        pt = pt + radial_dir * (0.0012 * thenar_w) + palmar_dir * (full * 0.80)
                    elif k == 4:
                        pt = pt + palmar_dir * (full * 0.22)
                    elif k == 1:
                        pt = pt + palmar_dir * (0.0026 * thenar_w)
                    elif k == 0:
                        pt = pt + palmar_dir * (0.0017 * thenar_w)
                verts_16.append(bm.verts.new(pt))
            return verts_16

        # Lower radial-palmar thumb saddle (~first third of palm from wrist) + smooth palmar thenar pad
        palm_ring_prox = _make_palm_ring(
            0.015, spec.palm_half_width * 0.93, spec.palm_half_thick * 1.06, -0.003, 0.32, thenar_w=0.72
        )
        _bridge_arm(ring_prev, palm_ring_prox)

        palm_ring_mid = _make_palm_ring(
            0.044, spec.palm_half_width * 1.02, spec.palm_half_thick * 1.02, -0.004, 0.70, thenar_w=1.00
        )
        _bridge_arm(palm_ring_prox, palm_ring_mid)

        palm_ring_dist = _make_palm_ring(
            spec.palm_length, spec.palm_half_width, spec.palm_half_thick * 0.92, -0.002, 1.00, thenar_w=0.0
        )
        _bridge_arm(palm_ring_mid, palm_ring_dist)

        D_dist = palm_ring_dist[0:8]
        P_dist = list(reversed(palm_ring_dist[8:16]))

        distal_quads: List[bmesh.types.BMFace] = []
        for u_idx in range(7):
            if side_sign > 0:
                fq = bm.faces.new((D_dist[u_idx], D_dist[u_idx + 1], P_dist[u_idx + 1], P_dist[u_idx]))
            else:
                fq = bm.faces.new((P_dist[u_idx], P_dist[u_idx + 1], D_dist[u_idx + 1], D_dist[u_idx]))
            distal_quads.append(fq)

        # Big Plump Sausage-Bean Vinyl Fingers
        finger_specs = [
            (0, 0.93, 0.0130, -4.5, 25.0),
            (2, 1.00, 0.0136, -0.5, 28.0),
            (4, 0.94, 0.0130,  3.0, 30.0),
            (6, 0.80, 0.0118,  6.5, 33.0),
        ]
        for q_idx, len_mult, f_rad, splay_deg, total_curl_deg in finger_specs:
            f_face = distal_quads[q_idx]
            f_len = spec.finger_base_length * len_mult
            cage_r = f_rad * _QUAD_TUBE_SUBD_COMP

            splay_r = math.radians(splay_deg)
            f_base_dir = (hand_dir * math.cos(splay_r) + pinky_dir * math.sin(splay_r)).normalized()

            cur_f_patch = [f_face]
            c_cur = f_face.calc_center_median()
            n_f_steps = 4
            for step in range(1, n_f_steps + 1):
                frac = step / n_f_steps
                step_curl = math.radians(total_curl_deg * frac)
                seg_dir = (f_base_dir * math.cos(step_curl) - hand_dorsal * math.sin(step_curl)).normalized()
                seg_dorsal = (hand_dorsal * math.cos(step_curl) + f_base_dir * math.sin(step_curl)).normalized()
                seg_len = (f_len / n_f_steps) * (0.76 if step == n_f_steps else 1.08)
                c_next = c_cur + seg_dir * seg_len

                r_scale = 1.03 if step == 1 else (0.98 if step == 2 else (0.92 if step == 3 else 0.66))
                cr = cage_r * r_scale

                def _finger_step(
                    co: Vector,
                    cn: Vector = c_next,
                    cc: Vector = c_cur,
                    sd: Vector = seg_dorsal,
                    pk: Vector = pinky_dir,
                    rad_c: float = cr,
                ) -> Vector:
                    rel = co - cc
                    su = 1.0 if rel.dot(pk) >= 0.0 else -1.0
                    sv = 1.0 if rel.dot(sd) >= 0.0 else -1.0
                    return cn + pk * (su * rad_c) + sd * (sv * rad_c * 0.96)

                cur_f_patch, _, _ = _extrude_quad_patch(bm, cur_f_patch, _finger_step, cap_mat_index=0, wall_mat_index=0)
                c_cur = c_next

        # Opposable Plush Vinyl-Toy Thumb emerging smoothly from Lower Radial-Palmar Thenar Pad
        thumb_quad = bm.faces.get((palm_ring_prox[0], palm_ring_mid[0], palm_ring_mid[15], palm_ring_prox[15]))
        if thumb_quad is not None:
            tf = _compute_thumb_frame(spec, wrist_center, hand_dir, hand_dorsal, pinky_dir)
            thumb_dir_v: Vector = tf["thumb_dir"]      # type: ignore[assignment]
            thumb_dorsal_v: Vector = tf["thumb_dorsal"]  # type: ignore[assignment]
            thumb_side_v: Vector = tf["thumb_side"]    # type: ignore[assignment]
            t_pts_v: List[Vector] = tf["t_pts"]        # type: ignore[assignment]
            seg_dorsals_v: List[Vector] = tf["seg_dorsals"]  # type: ignore[assignment]
            step_defs_v = tf["step_defs"]

            d_comp = _QUAD_TUBE_SUBD_COMP * math.sqrt(2.0)
            c0_v = palm_ring_prox[0]
            c1_v = palm_ring_mid[0]
            c2_v = palm_ring_mid[15]
            c3_v = palm_ring_prox[15]
            orig_cos = (c0_v.co.copy(), c1_v.co.copy(), c2_v.co.copy(), c3_v.co.copy())

            # Step 0: Smooth slimmed cushion flare from the thenar mound into the opposed thumb shaft (-20% slimmer, zero step!)
            cur_t_patch, _, vmap0 = _extrude_quad_patch(bm, [thumb_quad], lambda co: co.copy(), cap_mat_index=0, wall_mat_index=0)
            c0_v, c1_v, c2_v, c3_v = vmap0[c0_v], vmap0[c1_v], vmap0[c2_v], vmap0[c3_v]
            t_base_c = t_pts_v[0]
            target0 = (
                t_base_c + thumb_dorsal_v * (0.0136 * d_comp),
                t_base_c + thumb_side_v * (0.0146 * d_comp),
                t_base_c - thumb_dorsal_v * (0.0148 * d_comp),
                t_base_c - thumb_side_v * (0.0148 * d_comp),
            )
            for cv, oco, tco in zip((c0_v, c1_v, c2_v, c3_v), orig_cos, target0):
                cv.co = (oco + thumb_dir_v * 0.014) * 0.38 + tco * 0.62

            # Steps 1..3: Proximal shaft (IP joint) -> Fleshy Distal Pad -> Rounded Dome Tip
            for step_i, (_s_len, rw, rd, rp, _t_curl) in enumerate(step_defs_v, start=1):
                cur_t_patch, _, vmap_s = _extrude_quad_patch(
                    bm, cur_t_patch, lambda co: co.copy(), cap_mat_index=0, wall_mat_index=0
                )
                c0_v, c1_v, c2_v, c3_v = vmap_s[c0_v], vmap_s[c1_v], vmap_s[c2_v], vmap_s[c3_v]
                cn = t_pts_v[step_i]
                sd = seg_dorsals_v[step_i]
                c0_v.co = cn + sd * (rd * d_comp)
                c1_v.co = cn + thumb_side_v * (rw * d_comp)
                c2_v.co = cn - sd * (rp * d_comp)
                c3_v.co = cn - thumb_side_v * (rw * d_comp)

    return _finalize_quad_object(
        bm=bm,
        name="Char_Body",
        collection=collection,
        materials=[materials["Mat_Skin"]],
        origin=(0.0, 0.0, 0.0),
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


# ---------------------------------------------------------------------------
# Public Entry Point: Build Full Base Character into Collection 'Character_Base'
# ---------------------------------------------------------------------------

def build_character_base(
    spec: CharacterSpec,
    materials: Dict[str, bpy.types.Material],
) -> Dict[str, bpy.types.Object]:
    """Generate all base character objects in collection 'Character_Base'."""
    from . import face_features  # lazy import (face_features reuses helpers from this module)
    from . import wrinkles

    collection = _get_or_create_collection("Character_Base")

    created: Dict[str, bpy.types.Object] = {}
    created["Char_Head"] = _build_head(spec, collection, materials)
    surf = face_features.HeadSurface(created["Char_Head"])

    eye_l_center = (spec.eye_spacing_half, spec.eye_center_y, spec.eye_z)
    eye_r_center = (-spec.eye_spacing_half, spec.eye_center_y, spec.eye_z)

    created["Char_Eye_L"] = _build_eyeball("Char_Eye_L", eye_l_center, spec, collection, materials)
    created["Char_Eye_R"] = _build_eyeball("Char_Eye_R", eye_r_center, spec, collection, materials)

    created["Char_Eyelid_Upper_L"] = _build_eyelid("Char_Eyelid_Upper_L", eye_l_center, 1.0, True, spec, collection, materials)
    created["Char_Eyelid_Upper_R"] = _build_eyelid("Char_Eyelid_Upper_R", eye_r_center, -1.0, True, spec, collection, materials)
    created["Char_Eyelid_Lower_L"] = _build_eyelid("Char_Eyelid_Lower_L", eye_l_center, 1.0, False, spec, collection, materials)
    created["Char_Eyelid_Lower_R"] = _build_eyelid("Char_Eyelid_Lower_R", eye_r_center, -1.0, False, spec, collection, materials)

    created["Char_Eyebrow_L"] = face_features.build_eyebrow("Char_Eyebrow_L", 1.0, spec, surf, collection, materials)
    created["Char_Eyebrow_R"] = face_features.build_eyebrow("Char_Eyebrow_R", -1.0, spec, surf, collection, materials)
    created["Char_Lashes_L"] = _build_lashes("Char_Lashes_L", eye_l_center, 1.0, spec, surf, collection, materials)
    created["Char_Lashes_R"] = _build_lashes("Char_Lashes_R", eye_r_center, -1.0, spec, surf, collection, materials)
    created.update(wrinkles.build_wrinkles(spec, surf, collection, materials))

    created["Char_Nose"] = face_features.build_nose(spec, surf, collection, materials)
    created["Char_Ear_L"] = face_features.build_ear("Char_Ear_L", 1.0, spec, surf, collection, materials)
    created["Char_Ear_R"] = face_features.build_ear("Char_Ear_R", -1.0, spec, surf, collection, materials)

    created["Char_Body"] = _build_body(spec, collection, materials)

    return created
