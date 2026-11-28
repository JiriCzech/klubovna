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

    if sy < -0.05:
        # 1. Smooth shallow eye sockets
        for side_sign in (-1.0, 1.0):
            ex = side_sign * spec.eye_spacing_half
            ez = spec.eye_z
            dx = (x - ex) / (spec.eye_radius * 1.15)
            dz = (z - ez) / (spec.eye_radius * 1.08)
            d2 = dx * dx + dz * dz
            if d2 < 3.2:
                y += spec.socket_depth * math.exp(-d2 * 1.15)

        # 2. Gentle brow ridge fullness
        brow_dz = (z - (spec.eye_z + 0.046)) / 0.024
        brow_dx = x / 0.105
        if abs(brow_dx) < 1.3 and abs(brow_dz) < 1.8:
            y -= 0.0045 * math.exp(-(brow_dz * brow_dz + 0.5 * brow_dx * brow_dx))

        # 3. Soft nose root transition
        if include_nose:
            nose_cz = spec.eye_z - 0.020
            ndx = x / (spec.nose_width * 0.65)
            ndz = (z - nose_cz) / (spec.nose_height * 0.68)
            nd2 = ndx * ndx + ndz * ndz
            if nd2 < 2.8:
                y -= (spec.nose_protrusion * 0.28) * math.exp(-nd2 * 1.2)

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

    # 1. Plump Spherical/Oval Vinyl Button Nose (2-step analytical ellipsoid dome -> zero V-pinch!)
    nose_cz = spec.eye_z - 0.020
    nose_patch = [faces_map[("-Y", ix, iz)] for ix in (7, 8) for iz in (6, 7)]
    # Map exact grid indices (ix in 7..9, iz in 6..8) onto [-1, 1]^2 -> spherified oval!
    nose_base_y = _project_front_y_on_head(0.0, nose_cz, spec, include_nose=False)
    rx_n = spec.nose_width * 0.52
    rz_n = spec.nose_height * 0.52

    nose_grid_uv: Dict[bmesh.types.BMVert, Tuple[float, float]] = {}
    for ix_n in (7, 8, 9):
        for iz_n in (6, 7, 8):
            v_n = verts_map[(ix_n, 0, iz_n)]
            u_loc = (ix_n - 8) * 1.0
            v_loc = (iz_n - 7) * 1.0
            su, sv = _spherify_square(u_loc, v_loc)
            nose_grid_uv[v_n] = (su, sv)
            px = su * rx_n * 1.08
            pz = nose_cz + sv * rz_n * 1.08
            py = _project_front_y_on_head(px, pz, spec, include_nose=False) - 0.003
            v_n.co = Vector((px, py, pz))

    # Step 1: Plump rounded button collar protruding halfway forward (-Y)
    def _nose_step1(co: Vector) -> Vector:
        su = max(-1.0, min(1.0, co.x / max(1e-4, rx_n * 1.08)))
        sv = max(-1.0, min(1.0, (co.z - nose_cz) / max(1e-4, rz_n * 1.08)))
        r2 = min(1.0, su * su + sv * sv)
        dome = math.sqrt(max(0.0, 1.0 - 0.55 * r2))
        return Vector((
            su * rx_n * 0.96,
            nose_base_y - spec.nose_protrusion * 0.65 * dome,
            nose_cz + sv * rz_n * 0.96,
        ))

    nose_cap1, _, _ = _extrude_quad_patch(bm, nose_patch, _nose_step1, cap_mat_index=0, wall_mat_index=0)

    # Step 2: Smooth spherical button tip clearly proud of eyeballs in side view!
    def _nose_step2(co: Vector) -> Vector:
        su = max(-1.0, min(1.0, co.x / max(1e-4, rx_n * 0.96)))
        sv = max(-1.0, min(1.0, (co.z - nose_cz) / max(1e-4, rz_n * 0.96)))
        r2 = min(1.0, su * su + sv * sv)
        dome = math.sqrt(max(0.0, 1.0 - 0.42 * r2))
        return Vector((
            su * rx_n * 0.58,
            nose_base_y - spec.nose_protrusion * 1.14 * dome,
            nose_cz + sv * rz_n * 0.58,
        ))

    _extrude_quad_patch(bm, nose_cap1, _nose_step2, cap_mat_index=0, wall_mat_index=0)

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

    # 3. Smooth Plump C-Oval Ears with Centered Concha Hollow (ZERO side-wall pinching!)
    for side_tag, side_sign in (("+X", 1.0), ("-X", -1.0)):
        ear_patch = [faces_map[(side_tag, iy, iz)] for iy in (5, 6) for iz in (5, 6, 7)]
        ear_verts: Set[bmesh.types.BMVert] = set()
        for f in ear_patch:
            ear_verts.update(f.verts)
        base_x = sum(v.co.x for v in ear_verts) / len(ear_verts)
        cy = sum(v.co.y for v in ear_verts) / len(ear_verts)
        cz = sum(v.co.z for v in ear_verts) / len(ear_verts)

        # Gently round the 3x4 vertex grid of ear_patch into a clean oval on the skull side
        ix_e = nx if side_sign > 0 else 0
        for iy_e in (5, 6, 7):
            for iz_e in (5, 6, 7, 8):
                v_e = verts_map[(ix_e, iy_e, iz_e)]
                u_e = (iy_e - 6.0)          # -1..+1
                w_e = (iz_e - 6.5) / 1.5    # -1..+1
                su, sw = _spherify_square(u_e, w_e)
                v_e.co.y = cy + su * 0.022
                v_e.co.z = cz + sw * (spec.ear_height * 0.48)

        # Cup ear slightly forward (~24 deg) so inner concha faces outward-and-forward (-Y) like turnaround!
        ear_out = Vector((side_sign * 0.91, -0.22, 0.0)).normalized()
        ear_back = Vector((side_sign * 0.22, 0.91, 0.0)).normalized()
        ear_up = Vector((0.0, 0.0, 1.0))
        ear_center1 = Vector((base_x, cy + 0.005, cz)) + ear_out * (spec.ear_protrusion * 0.85)

        def _ear_helix_step(co: Vector, ec: Vector = ear_center1, c_y: float = cy, c_z: float = cz, eb: Vector = ear_back, eu: Vector = ear_up) -> Vector:
            u_e = max(-1.0, min(1.0, (co.y - c_y) / 0.022))
            w_e = max(-1.0, min(1.0, (co.z - c_z) / (spec.ear_height * 0.48)))
            return ec + eb * (u_e * 0.021) + eu * (w_e * spec.ear_height * 0.50)

        ear_cap1, _, _ = _extrude_quad_patch(bm, ear_patch, _ear_helix_step, cap_mat_index=0, wall_mat_index=0)

        ear_center2 = ear_center1 + ear_out * (spec.ear_protrusion * 0.30)

        def _ear_rim_step(co: Vector, ec1: Vector = ear_center1, ec2: Vector = ear_center2, eb: Vector = ear_back, eu: Vector = ear_up) -> Vector:
            rel = co - ec1
            bu = rel.dot(eb)
            bw = rel.dot(eu)
            return ec2 + eb * (bu * 0.80) + eu * (bw * 0.82)

        ear_cap2, _, _ = _extrude_quad_patch(bm, ear_cap1, _ear_rim_step, cap_mat_index=0, wall_mat_index=0)

        # Smooth centered C-concha hollow directly on ear_cap2 (100% symmetrical, zero sharp notch!)
        ear_hollow_center = ear_center2 - ear_out * 0.0085 - ear_back * 0.002

        def _ear_concha_hollow(co: Vector, ec2: Vector = ear_center2, ehc: Vector = ear_hollow_center, eb: Vector = ear_back, eu: Vector = ear_up) -> Vector:
            rel = co - ec2
            bu = rel.dot(eb)
            bw = rel.dot(eu)
            return ehc + eb * (bu * 0.52) + eu * (bw * 0.56)

        _extrude_quad_patch(bm, ear_cap2, _ear_concha_hollow, cap_mat_index=0, wall_mat_index=0)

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

    if is_upper:
        el_front_base = math.radians(45.0)
        el_back = math.radians(125.0)
    else:
        el_front_base = math.radians(-62.0)
        el_back = math.radians(-125.0)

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


def _build_eyebrow(
    name: str,
    side_sign: float,
    spec: CharacterSpec,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build bold rounded 3D pillow eyebrow conforming snugly above upper eyelid."""
    bm = bmesh.new()
    n_seg = 7
    n_cap = 2

    x_inner = side_sign * 0.018
    x_outer = side_sign * (0.018 + spec.brow_width)
    z_inner = spec.eye_z + 0.036
    z_rise = spec.brow_width * math.tan(math.radians(spec.brow_tilt_deg))

    spine_pts: List[Vector] = []
    for i in range(n_seg + 1):
        t = i / n_seg
        bx = x_inner + (x_outer - x_inner) * t
        arch = 0.0055 * math.sin(math.pi * t)
        bz = z_inner + z_rise * t + arch
        by = _project_front_y_on_head(bx, bz, spec, include_nose=False)
        spine_pts.append(Vector((bx, by - 0.0055, bz)))

    pivot = tuple(spine_pts[n_seg // 2])
    rings: List[List[bmesh.types.BMVert]] = []
    start_cap_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    end_cap_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    perim_2x2 = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]

    for i in range(n_seg + 1):
        t = i / n_seg
        p = spine_pts[i]
        tang = (spine_pts[min(n_seg, i + 1)] - spine_pts[max(0, i - 1)]).normalized()
        nrm = Vector((p.x * 0.35, -1.0, 0.08)).normalized()
        binorm = tang.cross(nrm).normalized()
        nrm = binorm.cross(tang).normalized()

        taper = 0.62 + 0.38 * math.sin(math.pi * (0.12 + 0.78 * t))
        r_thick = spec.brow_thickness * 0.50 * taper
        r_height = spec.brow_thickness * 0.60 * taper

        ring: List[bmesh.types.BMVert] = []
        for ku, kv in perim_2x2:
            u = -1.0 + ku * 1.0
            v = -1.0 + kv * 1.0
            su, sv = _spherify_square(u, v)
            pos = p + nrm * (su * r_thick) + binorm * (sv * r_height)
            bv = bm.verts.new(pos)
            ring.append(bv)
            if i == 0:
                start_cap_grid[(ku, kv)] = bv
            if i == n_seg:
                end_cap_grid[(ku, kv)] = bv
        rings.append(ring)

    for i in range(n_seg):
        _bridge_rings(bm, rings[i], rings[i + 1], mat_index=0)

    tang0 = (spine_pts[1] - spine_pts[0]).normalized()
    tang1 = (spine_pts[n_seg] - spine_pts[n_seg - 1]).normalized()
    start_cap_grid[(1, 1)] = bm.verts.new(spine_pts[0] - tang0 * 0.005)
    end_cap_grid[(1, 1)] = bm.verts.new(spine_pts[n_seg] + tang1 * 0.005)

    for ku in range(n_cap):
        for kv in range(n_cap):
            bm.faces.new((
                start_cap_grid[(ku, kv + 1)],
                start_cap_grid[(ku + 1, kv + 1)],
                start_cap_grid[(ku + 1, kv)],
                start_cap_grid[(ku, kv)],
            ))
            bm.faces.new((
                end_cap_grid[(ku, kv)],
                end_cap_grid[(ku + 1, kv)],
                end_cap_grid[(ku + 1, kv + 1)],
                end_cap_grid[(ku, kv + 1)],
            ))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=collection,
        materials=[materials["Mat_Brow"]],
        origin=pivot,
        subd_viewport=spec.subd_viewport,
        subd_render=spec.subd_render,
    )


# ---------------------------------------------------------------------------
# 3. Unified Watertight Body Generator (Pronated Expressive Hands + Sturdy Legs)
# ---------------------------------------------------------------------------

def _rotate_around_axis(vec: Vector, axis: Vector, angle_rad: float) -> Vector:
    """Rodrigues rotation of `vec` around unit `axis` by `angle_rad`."""
    ca = math.cos(angle_rad)
    sa = math.sin(angle_rad)
    return vec * ca + axis.cross(vec) * sa + axis * (axis.dot(vec) * (1.0 - ca))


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

        def _make_palm_ring(dist_p: float, half_w: float, half_t: float, p_shift: float, box_blend: float) -> List[bmesh.types.BMVert]:
            p_center = wrist_center + hand_dir * dist_p + pinky_dir * p_shift
            verts_16: List[bmesh.types.BMVert] = []
            for k in range(8):
                th = ring_thetas[k]
                ell_u, ell_v = math.cos(th), math.sin(th)
                grid_u = u_nodes[k]
                arch_v = 1.0 - 0.14 * (grid_u * grid_u)
                u_val = (1.0 - box_blend) * ell_u + box_blend * grid_u
                v_val = (1.0 - box_blend) * ell_v + box_blend * arch_v
                verts_16.append(bm.verts.new(p_center + pinky_dir * (half_w * u_val) + hand_dorsal * (half_t * v_val)))
            for k in range(8):
                th = ring_thetas[8 + k]
                ell_u, ell_v = math.cos(th), math.sin(th)
                grid_u = u_nodes[7 - k]
                arch_v = -(1.0 - 0.10 * (grid_u * grid_u))
                u_val = (1.0 - box_blend) * ell_u + box_blend * grid_u
                v_val = (1.0 - box_blend) * ell_v + box_blend * arch_v
                verts_16.append(bm.verts.new(p_center + pinky_dir * (half_w * u_val) + hand_dorsal * (half_t * v_val)))
            return verts_16

        palm_ring_prox = _make_palm_ring(0.026, spec.palm_half_width * 0.94, spec.palm_half_thick * 1.06, -0.002, 0.35)
        _bridge_arm(ring_prev, palm_ring_prox)

        palm_ring_mid = _make_palm_ring(0.056, spec.palm_half_width * 1.03, spec.palm_half_thick * 1.02, -0.003, 0.72)
        _bridge_arm(palm_ring_prox, palm_ring_mid)

        palm_ring_dist = _make_palm_ring(spec.palm_length, spec.palm_half_width, spec.palm_half_thick * 0.92, -0.002, 1.00)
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

        # Plump Expressive Thumb on Radial Side
        thumb_quad = bm.faces.get((palm_ring_prox[0], palm_ring_mid[0], palm_ring_mid[15], palm_ring_prox[15]))
        if thumb_quad is not None:
            tc0 = thumb_quad.calc_center_median()
            thumb_dir = (-pinky_dir * 0.56 + hand_dir * 0.74 - hand_dorsal * 0.38).normalized()
            thumb_up = hand_dorsal
            thumb_side = thumb_dir.cross(thumb_up).normalized()
            thumb_up = thumb_side.cross(thumb_dir).normalized()

            t_base_c = tc0 + thumb_dir * 0.015
            t_rad0 = 0.0160 * _QUAD_TUBE_SUBD_COMP

            def _thumb_base(co: Vector) -> Vector:
                rel = co - tc0
                su = 1.0 if rel.dot(thumb_side) >= 0.0 else -1.0
                sv = 1.0 if rel.dot(thumb_up) >= 0.0 else -1.0
                return t_base_c + thumb_side * (su * t_rad0) + thumb_up * (sv * t_rad0 * 0.94)

            cur_t_patch, _, _ = _extrude_quad_patch(bm, [thumb_quad], _thumb_base, cap_mat_index=0, wall_mat_index=0)
            c_t = t_base_c

            thumb_steps = [
                (0.021, 0.0146, 12.0),
                (0.019, 0.0136, 24.0),
                (0.013, 0.0094, 32.0),
            ]
            for s_len, t_r, t_curl_deg in thumb_steps:
                tc_rad = math.radians(t_curl_deg)
                t_seg_dir = (thumb_dir * math.cos(tc_rad) + pinky_dir * (0.45 * math.sin(tc_rad)) + hand_dir * (0.55 * math.sin(tc_rad))).normalized()
                c_t_next = c_t + t_seg_dir * s_len
                cr_t = t_r * _QUAD_TUBE_SUBD_COMP

                def _thumb_step(
                    co: Vector,
                    cn: Vector = c_t_next,
                    cc: Vector = c_t,
                    ts: Vector = thumb_side,
                    tu: Vector = thumb_up,
                    rad_t: float = cr_t,
                ) -> Vector:
                    rel = co - cc
                    su = 1.0 if rel.dot(ts) >= 0.0 else -1.0
                    sv = 1.0 if rel.dot(tu) >= 0.0 else -1.0
                    return cn + ts * (su * rad_t) + tu * (sv * rad_t * 0.95)

                cur_t_patch, _, _ = _extrude_quad_patch(bm, cur_t_patch, _thumb_step, cap_mat_index=0, wall_mat_index=0)
                c_t = c_t_next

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
    collection = _get_or_create_collection("Character_Base")

    created: Dict[str, bpy.types.Object] = {}
    created["Char_Head"] = _build_head(spec, collection, materials)

    eye_l_center = (spec.eye_spacing_half, spec.eye_center_y, spec.eye_z)
    eye_r_center = (-spec.eye_spacing_half, spec.eye_center_y, spec.eye_z)

    created["Char_Eye_L"] = _build_eyeball("Char_Eye_L", eye_l_center, spec, collection, materials)
    created["Char_Eye_R"] = _build_eyeball("Char_Eye_R", eye_r_center, spec, collection, materials)

    created["Char_Eyelid_Upper_L"] = _build_eyelid("Char_Eyelid_Upper_L", eye_l_center, 1.0, True, spec, collection, materials)
    created["Char_Eyelid_Upper_R"] = _build_eyelid("Char_Eyelid_Upper_R", eye_r_center, -1.0, True, spec, collection, materials)
    created["Char_Eyelid_Lower_L"] = _build_eyelid("Char_Eyelid_Lower_L", eye_l_center, 1.0, False, spec, collection, materials)
    created["Char_Eyelid_Lower_R"] = _build_eyelid("Char_Eyelid_Lower_R", eye_r_center, -1.0, False, spec, collection, materials)

    created["Char_Eyebrow_L"] = _build_eyebrow("Char_Eyebrow_L", 1.0, spec, collection, materials)
    created["Char_Eyebrow_R"] = _build_eyebrow("Char_Eyebrow_R", -1.0, spec, collection, materials)

    created["Char_Body"] = _build_body(spec, collection, materials)

    return created
