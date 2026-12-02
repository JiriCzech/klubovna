"""Two-tone classic trucker/baseball cap (`cap_classic`) with gap-free arched visor."""

import math
from typing import Dict, List, Tuple
import bpy
import bmesh
from mathutils import Vector

from ..config import CharacterSpec, OutfitSpec
from ..base_body import (
    _bridge_rings,
    _build_grid_box,
    _finalize_quad_object,
    _get_or_create_collection,
    _spherify_cube,
    _spherify_square,
)
from ..face_features import HeadSurface


def _cap_rim_z(cos_front: float) -> float:
    """Rim Z height around head: cos_front = +1 at front (-Y), -1 at back (+Y).

    Matches the front visor root arch (~1.458 m at center, ~1.432 m at temples) so
    the visor and crown fuse with ZERO gap, while tilting down to 1.384 m at the back!
    """
    t = 0.5 * (1.0 - cos_front)
    front_arch = 0.026 * (max(0.0, cos_front) ** 1.50)
    return 1.432 + front_arch - 0.048 * (t ** 1.15)


def _build_cap_crown_and_button(
    bm: bmesh.types.BMesh,
    surf: HeadSurface,
) -> None:
    """Build closed 100% quad two-tone crown dome (Mat_CapFront=0, Mat_CapDark=1) + top button."""
    n_cap = 8
    apex_z = 1.622
    apex_y = 0.005

    perim_coords: List[Tuple[int, int]] = (
        [(iu, 0) for iu in range(n_cap)]
        + [(n_cap, iv) for iv in range(n_cap)]
        + [(iu, n_cap) for iu in range(n_cap, 0, -1)]
        + [(0, iv) for iv in range(n_cap, 0, -1)]
    )

    raw_angles: List[float] = []
    for iu, iv in perim_coords:
        su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
        raw_angles.append(math.atan2(sv, su))

    seam_deg = 49.0

    def _snap_seam_angle(a: float) -> float:
        d = math.degrees(math.atan2(math.sin(a + 0.5 * math.pi), math.cos(a + 0.5 * math.pi)))
        ad = abs(d)
        if 38.0 < ad <= 49.0:
            d = math.copysign(seam_deg - 1.1, d)
        elif 49.0 < ad < 60.0:
            d = math.copysign(seam_deg + 1.1, d)
        return math.radians(d) - 0.5 * math.pi

    ring_angles = [_snap_seam_angle(a) for a in raw_angles]

    def _is_front_panel_quad(i_seg: int) -> bool:
        a0 = ring_angles[i_seg]
        a1 = ring_angles[(i_seg + 1) % len(ring_angles)]
        amid = math.atan2(0.5 * (math.sin(a0) + math.sin(a1)), 0.5 * (math.cos(a0) + math.cos(a1)))
        d_front = abs(math.degrees(math.atan2(math.sin(amid + 0.5 * math.pi), math.cos(amid + 0.5 * math.pi))))
        return d_front < seam_deg

    eq_radii: List[float] = []
    for ang in ring_angles:
        dx, dy = math.cos(ang), math.sin(ang)
        origin = Vector((dx * 0.45, dy * 0.45, 1.435))
        loc, _n, _i, _d = surf.bvh.ray_cast(origin, Vector((-dx, -dy, 0.0)))
        r_skull = math.hypot(loc.x, loc.y) if loc is not None else 0.162
        eq_radii.append(r_skull + 0.0155)

    def _crown_point(ang: float, eq_r: float, s_elev: float, inset: float = 0.0) -> Vector:
        dx, dy = math.cos(ang), math.sin(ang)
        cos_front = -dy
        z_rim = _cap_rim_z(cos_front)
        front_structured = 1.0 + 0.050 * max(0.0, cos_front) * math.sin(math.pi * min(1.0, s_elev * 1.15))
        r_profile = math.cos(0.5 * math.pi * (s_elev ** 1.14)) * front_structured
        z_profile = math.sin(0.5 * math.pi * (s_elev ** 0.90))
        r_cur = max(0.0, eq_r * r_profile - inset * math.cos(0.45 * math.pi * s_elev))
        z_cur = z_rim + (apex_z - z_rim) * z_profile - inset * math.sin(0.5 * math.pi * s_elev)
        return Vector((dx * r_cur, apex_y * s_elev + dy * r_cur, z_cur))

    s_cap_edge = 0.80
    top_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    for idx, key in enumerate(perim_coords):
        top_grid[key] = bm.verts.new(_crown_point(ring_angles[idx], eq_radii[idx], s_cap_edge))

    avg_eq_r = sum(eq_radii) / len(eq_radii)
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            rho = math.hypot(su, sv)
            ang = _snap_seam_angle(math.atan2(sv, su))
            s_el = 1.0 - rho * (1.0 - s_cap_edge)
            top_grid[(iu, iv)] = bm.verts.new(_crown_point(ang, avg_eq_r, s_el))

    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                top_grid[(iu, iv)],
                top_grid[(iu + 1, iv)],
                top_grid[(iu + 1, iv + 1)],
                top_grid[(iu, iv + 1)],
            ))
            c_med = f.calc_center_median()
            ang_f = math.atan2(c_med.y - apex_y, c_med.x)
            d_f = abs(math.degrees(math.atan2(math.sin(ang_f + 0.5 * math.pi), math.cos(ang_f + 0.5 * math.pi))))
            f.material_index = 0 if (d_f < seam_deg and c_med.y < (apex_y - 0.008)) else 1

    ring_prev = [top_grid[k] for k in perim_coords]
    n_r = len(ring_prev)

    for s_el in (0.62, 0.42, 0.22, 0.06, 0.00):
        ring_next = [bm.verts.new(_crown_point(ring_angles[i], eq_radii[i], s_el)) for i in range(n_r)]
        faces = _bridge_rings(bm, ring_prev, ring_next, mat_index=1)
        for i_seg, f in enumerate(faces):
            f.material_index = 0 if _is_front_panel_quad(i_seg) else 1
        ring_prev = ring_next

    inner_thick = 0.0070
    for s_in in (0.00, 0.18, 0.55, s_cap_edge):
        ring_next = [bm.verts.new(_crown_point(ring_angles[i], eq_radii[i], s_in, inset=inner_thick)) for i in range(n_r)]
        _bridge_rings(bm, ring_prev, ring_next, mat_index=1)
        ring_prev = ring_next

    inner_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {k: ring_prev[i] for i, k in enumerate(perim_coords)}
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            rho = math.hypot(su, sv)
            ang = math.atan2(sv, su)
            s_el = 1.0 - rho * (1.0 - s_cap_edge)
            inner_grid[(iu, iv)] = bm.verts.new(_crown_point(ang, avg_eq_r, s_el, inset=inner_thick))

    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                inner_grid[(iu, iv + 1)],
                inner_grid[(iu + 1, iv + 1)],
                inner_grid[(iu + 1, iv)],
                inner_grid[(iu, iv)],
            ))
            f.material_index = 1

    # Top crown button (squatchee, Mat_CapDark = 1)
    btn_bm_verts, _ = _build_grid_box(bm, 4, 4, 2)
    btn_r = 0.015
    btn_h = 0.0055
    btn_cz = apex_z + 0.003
    for (ix, iy, iz), bv in btn_bm_verts.items():
        dx, dy, dz = _spherify_cube(-1.0 + 0.5 * ix, -1.0 + 0.5 * iy, -1.0 + 1.0 * iz)
        bv.co = Vector((dx * btn_r, apex_y + dy * btn_r, btn_cz + dz * btn_h))
    for f in bm.faces:
        if f.calc_center_median().z > apex_z + 0.0005:
            f.material_index = 1


def _build_cap_visor(bm: bmesh.types.BMesh) -> None:
    """Build full-width arched baseball visor seated flush into front headband (0 gap!)."""
    nx, ny, nz = 14, 6, 2
    vmap, fmap = _build_grid_box(bm, nx, ny, nz)

    for f in fmap.values():
        f.material_index = 1

    half_w_back = 0.153
    y_front = -0.246
    thick_half = 0.0050

    for (ix, iy, iz), v in vmap.items():
        u = -1.0 + 2.0 * (ix / nx)
        t_f = 1.0 - (iy / ny)        # 0 at buried back root, 1 at front tip
        w = -1.0 + 2.0 * (iz / nz)

        su, _st = _spherify_square(u, 2.0 * t_f - 1.0)
        round_blend = t_f ** 1.15
        half_w = half_w_back * (1.0 - 0.20 * round_blend)
        x = (u * (1.0 - 0.62 * round_blend) + su * (0.62 * round_blend)) * half_w

        # Bury back root cleanly inside crown headband (-0.132 at center, -0.055 at temples)
        y_root = -0.132 + 0.077 * (u * u)
        y_tip_u = y_front + 0.080 * (u * u)
        y = y_root + (y_tip_u - y_root) * (t_f ** 0.90)

        # Crisp curved visor arch showing dark underside crescent from front & 3/4 views (0 crown gap!)
        arch_z = 0.029 * (1.0 - (u * u) ** 1.08)
        slope_z = 0.003 * t_f - 0.004 * (u * u) * t_f
        z_mid = 1.430 + arch_z + slope_z

        edge_taper = 1.0 - 0.20 * (t_f ** 3) - 0.18 * (u ** 4)
        z = z_mid + w * thick_half * edge_taper

        v.co = Vector((x, y, z))


def build_cap_classic(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Build two-tone trucker/baseball cap in collection 'Outfit_Cap_Classic'."""
    coll = _get_or_create_collection("Outfit_Cap_Classic")
    surf = HeadSurface(char_objs["Char_Head"])

    bm = bmesh.new()
    _build_cap_crown_and_button(bm, surf)
    _build_cap_visor(bm)

    cap_obj = _finalize_quad_object(
        bm=bm,
        name="Outfit_Cap",
        collection=coll,
        materials=[materials["Mat_CapFront"], materials["Mat_CapDark"]],
        origin=(0.0, 0.0, 1.420),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    return [cap_obj]
