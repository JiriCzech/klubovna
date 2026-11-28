"""Relaxed charcoal sweatpants with natural fabric drape + waist ties + full-coverage socks (`sweatpants_relaxed`)."""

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
    _spherify_square,
)
from .tops import _add_cord_tube


def _build_sweatpants_mesh(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build 100% quad relaxed baggy sweatpants with organic knee/ankle drape (non-tubular!)."""
    bm = bmesh.new()
    nx, ny, nz = 6, 6, 3
    verts_map, faces_map = _build_grid_box(bm, nx, ny, nz)

    z_levels = [0.646, 0.686, 0.722, 0.752]
    rx_levels = [0.182, 0.181, 0.175, 0.171]
    ry_levels = [0.128, 0.134, 0.131, 0.127]

    pelvis_u_map = [-1.0, -0.58, -0.09, 0.0, 0.09, 0.58, 1.0]

    for (ix, iy, iz), v in verts_map.items():
        u = pelvis_u_map[ix] if iz <= 1 else (-1.0 + 2.0 * (ix / nx))
        vv = -1.0 + 2.0 * (iy / ny)
        sx, sy = _spherify_square(u, vv)
        z = z_levels[iz]
        if iz == 0:
            crotch_w = max(0.0, 1.0 - abs(u) * 4.2)
            z = 0.646 - 0.022 * crotch_w
        v.co = Vector((sx * rx_levels[iz], sy * ry_levels[iz], z))

    for side_sign, ix_range in ((1.0, range(4, 6)), (-1.0, range(0, 2))):
        leg_faces = [faces_map[("-Z", ix, iy)] for ix in ix_range for iy in range(ny)]
        for lf in leg_faces:
            bm.faces.remove(lf)

        ix0 = 4 if side_sign > 0 else 0
        ix1 = ix0 + 2
        leg_ring0: List[bmesh.types.BMVert] = (
            [verts_map[(ix, ny, 0)] for ix in range(ix0, ix1)]
            + [verts_map[(ix1, iy, 0)] for iy in range(ny, 0, -1)]
            + [verts_map[(ix, 0, 0)] for ix in range(ix1, ix0, -1)]
            + [verts_map[(ix0, iy, 0)] for iy in range(0, ny)]
        )

        leg_cx = side_sign * 0.092
        scx = sum(v.co.x for v in leg_ring0) / len(leg_ring0)
        scy = sum(v.co.y for v in leg_ring0) / len(leg_ring0)
        leg_angles = [math.atan2(v.co.y - scy, v.co.x - scx) for v in leg_ring0]

        for v, ang in zip(leg_ring0, leg_angles):
            v.co.x = 0.42 * v.co.x + 0.58 * (leg_cx + 0.094 * math.cos(ang))
            v.co.y = 0.42 * v.co.y + 0.58 * (0.100 * math.sin(ang))

        # Organic, non-tubular relaxed jogger silhouette matching character_turnaround_ref.webp:
        # Fuller upper thigh -> gentle taper above knee -> subtle forward knee break ->
        # soft stacked lower-calf blouson folds -> snug elastic ankle cuff!
        # (z, rx, ry, x_shift, y_shift, fold_asym)
        leg_sections = [
            (0.585, 0.095, 0.100, 0.003 * side_sign, 0.000, 0.000),   # Relaxed upper thigh
            (0.490, 0.091, 0.096, 0.002 * side_sign, -0.002, 0.002),
            (0.425, 0.086, 0.091, 0.000, -0.004, -0.002),             # Subtle taper above knee
            (0.375, 0.090, 0.096, 0.002 * side_sign, -0.009, 0.003),  # Soft knee articulation swell
            (0.310, 0.087, 0.093, 0.001 * side_sign, -0.002, -0.002),
            (0.235, 0.094, 0.098, 0.004 * side_sign, 0.002, 0.004),   # Upper ankle fabric gather
            (0.195, 0.089, 0.094, 0.001 * side_sign, -0.004, -0.003), # Soft fold valley
            (0.165, 0.096, 0.100, 0.004 * side_sign, -0.003, 0.005),  # Prominent jogger puff over cuff!
            (0.144, 0.066, 0.069, -0.002 * side_sign, 0.000, 0.000),  # Crisp cuff seam groove
            (0.128, 0.068, 0.071, -0.002 * side_sign, 0.000, 0.000),  # Ribbed elastic ankle cuff
            (0.114, 0.064, 0.067, -0.002 * side_sign, 0.000, 0.000),  # Bottom of ankle cuff
            (0.120, 0.056, 0.059, -0.002 * side_sign, 0.000, 0.000),  # Inward lip tucked onto sock
        ]

        ring_prev = leg_ring0
        for lz, lrx, lry, x_sh, y_sh, f_wave in leg_sections:
            ring_next: List[bmesh.types.BMVert] = []
            for a in leg_angles:
                ca, sa = math.cos(a), math.sin(a)
                # Subtle organic fabric lobe modulation so cross-section isn't a rigid pipe
                drape = 1.0 + f_wave * 8.0 * math.cos(2.0 * a + 0.6 * side_sign)
                px = leg_cx + x_sh + lrx * drape * ca
                py = y_sh + lry * drape * sa
                ring_next.append(bm.verts.new(Vector((px, py, lz))))
            _bridge_rings(bm, ring_prev, ring_next, mat_index=0)
            ring_prev = ring_next

        cap_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
        idx = 0
        for ix_l in range(0, 2):
            cap_grid[(ix_l, ny)] = ring_prev[idx]; idx += 1
        for iy_l in range(ny, 0, -1):
            cap_grid[(2, iy_l)] = ring_prev[idx]; idx += 1
        for ix_l in range(2, 0, -1):
            cap_grid[(ix_l, 0)] = ring_prev[idx]; idx += 1
        for iy_l in range(0, ny):
            cap_grid[(0, iy_l)] = ring_prev[idx]; idx += 1
        for iy_l in range(1, ny):
            vl, vr = cap_grid[(0, iy_l)], cap_grid[(2, iy_l)]
            cap_grid[(1, iy_l)] = bm.verts.new(Vector((0.5 * (vl.co.x + vr.co.x), 0.5 * (vl.co.y + vr.co.y), 0.126)))
        for ix_l in range(2):
            for iy_l in range(ny):
                bm.faces.new((cap_grid[(ix_l, iy_l + 1)], cap_grid[(ix_l + 1, iy_l + 1)], cap_grid[(ix_l + 1, iy_l)], cap_grid[(ix_l, iy_l)]))

    for side_sign, z_tip in ((1.0, 0.674), (-1.0, 0.679)):
        x_t = side_sign * 0.018
        pts = [
            Vector((x_t * 0.85, -0.132, 0.728)),
            Vector((x_t, -0.143, 0.708)),
            Vector((x_t * 1.08, -0.141, 0.690)),
            Vector((x_t * 1.12, -0.137, z_tip)),
        ]
        _add_cord_tube(bm, pts, [0.0052, 0.0056, 0.0056, 0.0048], mat_index=0)

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Sweatpants",
        collection=coll,
        materials=[materials["Mat_Sweatpants"]],
        origin=(0.0, 0.0, 0.0),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def _build_socks_mesh(
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build full-coverage ankle & instep socks (flares forward at instep -> 0 bare-skin sliver!)."""
    bm = bmesh.new()
    n_cap = 4
    perim_4x4: List[Tuple[int, int]] = (
        [(iu, 0) for iu in range(n_cap)]
        + [(n_cap, iv) for iv in range(n_cap)]
        + [(iu, n_cap) for iu in range(n_cap, 0, -1)]
        + [(0, iv) for iv in range(n_cap, 0, -1)]
    )

    for side_sign in (1.0, -1.0):
        cx = side_sign * 0.089
        # Stations flare forward along -Y below Z=0.10 so Char_Body instep (Y=-0.085 at Z=0.09) is 100% enclosed!
        # (z, rx, y_front, y_back)
        sock_stations = [
            (0.138, 0.058, -0.058, 0.062),
            (0.114, 0.059, -0.066, 0.062),
            (0.092, 0.062, -0.102, 0.061),
            (0.064, 0.064, -0.128, 0.060),
        ]

        rings: List[List[bmesh.types.BMVert]] = []
        top_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
        bot_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}

        for iz_idx, (zv, rx, yf, yb) in enumerate(sock_stations):
            ymid = 0.5 * (yf + yb)
            yhalf = 0.5 * (yb - yf)
            ring: List[bmesh.types.BMVert] = []
            for iu, iv in perim_4x4:
                su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
                bv = bm.verts.new(Vector((cx + su * rx, ymid + sv * yhalf, zv)))
                ring.append(bv)
                if iz_idx == 0:
                    top_grid[(iu, iv)] = bv
                if iz_idx == len(sock_stations) - 1:
                    bot_grid[(iu, iv)] = bv
            rings.append(ring)

        for i in range(len(rings) - 1):
            _bridge_rings(bm, list(reversed(rings[i])), list(reversed(rings[i + 1])), mat_index=0)

        for iu in range(1, n_cap):
            for iv in range(1, n_cap):
                su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
                top_grid[(iu, iv)] = bm.verts.new(Vector((cx + su * 0.038, 0.002 + sv * 0.038, sock_stations[0][0])))
                bot_grid[(iu, iv)] = bm.verts.new(Vector((cx + su * 0.042, -0.034 + sv * 0.055, sock_stations[-1][0])))

        for iu in range(n_cap):
            for iv in range(n_cap):
                bm.faces.new((top_grid[(iu, iv)], top_grid[(iu + 1, iv)], top_grid[(iu + 1, iv + 1)], top_grid[(iu, iv + 1)]))
                bm.faces.new((bot_grid[(iu, iv + 1)], bot_grid[(iu + 1, iv + 1)], bot_grid[(iu + 1, iv)], bot_grid[(iu, iv)]))

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Socks",
        collection=coll,
        materials=[materials["Mat_Socks"]],
        origin=(0.0, 0.0, 0.100),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def build_sweatpants_relaxed(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Generate relaxed sweatpants + waist drawstrings + socks in 'Outfit_Sweatpants_Relaxed'."""
    coll = _get_or_create_collection("Outfit_Sweatpants_Relaxed")
    return [
        _build_sweatpants_mesh(char_spec, outfit_spec, coll, materials),
        _build_socks_mesh(outfit_spec, coll, materials),
    ]
