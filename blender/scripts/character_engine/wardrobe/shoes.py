"""Chunky skate sneakers (`sneakers_chunky`): thick Z=0.000 cream sole, grey upper, tongue & 3 tonal straps."""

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


def _sneaker_ring_point(
    cx: float,
    side_sign: float,
    ang: float,
    half_w: float,
    y_front: float,
    y_back: float,
    z_val: float,
    arch_tilt: float = 0.0,
) -> Vector:
    ca, sa = math.cos(ang), math.sin(ang)
    ca_r = math.copysign(abs(ca) ** 0.76, ca)
    sa_r = math.copysign(abs(sa) ** 0.82, sa)

    y_mid = 0.5 * (y_front + y_back)
    y_half = 0.5 * (y_back - y_front)

    toe_broad = 1.0 + 0.16 * max(0.0, -sa)
    lat_asym = 0.003 * side_sign * max(0.0, -sa)

    px = cx + lat_asym + half_w * toe_broad * ca_r
    py = y_mid + y_half * sa_r
    pz = z_val + arch_tilt * sa
    return Vector((px, py, pz))


def _build_single_sneaker(
    name: str,
    side_sign: float,
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build one complete 100% quad chunky sneaker (Sole=0, Upper=1, Lace/Drawstring=2)."""
    bm = bmesh.new()
    n_cap = 4
    perim_4x4: List[Tuple[int, int]] = (
        [(iu, 0) for iu in range(n_cap)]
        + [(n_cap, iv) for iv in range(n_cap)]
        + [(iu, n_cap) for iu in range(n_cap, 0, -1)]
        + [(0, iv) for iv in range(n_cap, 0, -1)]
    )

    angles: List[float] = []
    for iu, iv in perim_4x4:
        su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
        angles.append(math.atan2(sv, su))

    cx = side_sign * 0.090
    hw_sole = 0.077
    yf_sole = -0.204
    yb_sole = 0.074

    # 1. Dead-flat chunky cream rubber sole on Z = 0.0000 m
    sole_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    for iu in range(n_cap + 1):
        for iv in range(n_cap + 1):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            rho = math.hypot(su, sv)
            ang = math.atan2(sv, su)
            pt_edge = _sneaker_ring_point(cx, side_sign, ang, hw_sole * 0.86, yf_sole * 0.90, yb_sole * 0.88, 0.000)
            c_mid = Vector((cx, 0.5 * (yf_sole + yb_sole), 0.000))
            sole_grid[(iu, iv)] = bm.verts.new(c_mid + (pt_edge - c_mid) * rho)

    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                sole_grid[(iu, iv + 1)],
                sole_grid[(iu + 1, iv + 1)],
                sole_grid[(iu + 1, iv)],
                sole_grid[(iu, iv)],
            ))
            f.material_index = 0

    ring_prev = [sole_grid[k] for k in perim_4x4]

    # Chunkier 3.1 cm cream rubber foxing + plump grey skate upper + full collar enclosing instep & sock!
    shoe_stations = [
        (0.000, 0.98, yf_sole * 0.98, yb_sole * 0.98, 0.000, 0),
        (0.003, 1.00, yf_sole, yb_sole, 0.000, 0),
        (0.017, 1.01, yf_sole * 1.005, yb_sole * 1.005, -0.001, 0),
        (0.031, 0.99, yf_sole * 0.99, yb_sole * 0.99, -0.002, 0),   # Bold chunky cream sole wall!
        (0.033, 0.95, yf_sole * 0.97, yb_sole * 0.97, -0.002, 0),
        (0.035, 0.94, yf_sole * 0.965, yb_sole * 0.965, -0.001, 1), # Start of Mat_SneakerUpper
        (0.060, 0.92, -0.190, 0.070, 0.003, 1),                     # Plush rounded toe box
        (0.084, 0.86, -0.140, 0.068, 0.006, 1),                     # Full high vamp (0 instep gap!)
        (0.098, 0.84, -0.092, 0.066, 0.002, 1),                     # Padded skate collar rim
        (0.094, 0.72, -0.070, 0.056, 0.001, 1),                     # Rolled inner collar hugging sock
        (0.074, 0.66, -0.060, 0.050, 0.000, 1),
    ]

    for zv, hwm, yf, yb, tilt, mat_i in shoe_stations:
        ring_next = [
            bm.verts.new(_sneaker_ring_point(cx, side_sign, a, hw_sole * hwm, yf, yb, zv, arch_tilt=tilt))
            for a in angles
        ]
        _bridge_rings(bm, list(reversed(ring_prev)), list(reversed(ring_next)), mat_index=mat_i)
        ring_prev = ring_next

    throat_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {k: ring_prev[i] for i, k in enumerate(perim_4x4)}
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            throat_grid[(iu, iv)] = bm.verts.new(Vector((cx + su * 0.032, -0.005 + sv * 0.032, 0.074)))
    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                throat_grid[(iu, iv)],
                throat_grid[(iu + 1, iv)],
                throat_grid[(iu + 1, iv + 1)],
                throat_grid[(iu, iv + 1)],
            ))
            f.material_index = 1

    # 2. Puffy Skate Tongue (Mat_SneakerUpper = 1) overlapping cleanly from inside collar up to Z = 0.116 m
    t_vmap, t_fmap = _build_grid_box(bm, 6, 2, 4)
    for f in t_fmap.values():
        f.material_index = 1
    for (ix, iy, iz), tv in t_vmap.items():
        u = -1.0 + 2.0 * (ix / 6)
        vv = -1.0 + 2.0 * (iy / 2)
        w = -1.0 + 2.0 * (iz / 4)
        su, _sw = _spherify_square(u, w)
        tz = 0.5 * (w + 1.0)
        tx = cx + (0.55 * u + 0.45 * su) * 0.046 * (0.92 + 0.10 * tz)
        tz_pos = 0.068 + 0.046 * tz + 0.006 * (1.0 - u * u)
        ty_mid = -0.115 + 0.052 * tz - 0.008 * (1.0 - u * u)
        ty = ty_mid + vv * 0.011
        tv.co = Vector((tx, ty, tz_pos))

    # 3. Three Plump Tonal Grey-Cream Laces across Vamp (Mat_HoodieDrawstring = 2, matching turnaround!)
    lace_specs = [
        (-0.094, 0.093, 0.046, -0.009),
        (-0.116, 0.084, 0.049, -0.011),
        (-0.138, 0.074, 0.051, -0.012),
    ]
    for ly, lz, lhw, l_drop in lace_specs:
        l_vmap, l_fmap = _build_grid_box(bm, 6, 2, 2)
        for f in l_fmap.values():
            f.material_index = 2
        for (ix, iy, iz), lv in l_vmap.items():
            u = -1.0 + 2.0 * (ix / 6)
            vv = -1.0 + 2.0 * (iy / 2)
            w = -1.0 + 2.0 * (iz / 2)
            sv, sw = _spherify_square(vv, w)
            lx = cx + u * lhw
            arch = 1.0 - (u * u) ** 1.1
            end_bury = -0.009 * (u ** 4)
            ly_pos = ly - 0.007 * arch + sv * 0.0072
            lz_pos = lz + 0.012 * arch + l_drop * (1.0 - arch) + end_bury + sw * 0.0052
            lv.co = Vector((lx, ly_pos, lz_pos))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=coll,
        materials=[
            materials["Mat_SneakerSole"],
            materials["Mat_SneakerUpper"],
            materials["Mat_HoodieDrawstring"],
        ],
        origin=(cx, -0.060, 0.000),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def build_sneakers_chunky(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Generate chunky Left & Right skate sneakers on Z = 0.000 m in 'Outfit_Sneakers_Chunky'."""
    coll = _get_or_create_collection("Outfit_Sneakers_Chunky")
    return [
        _build_single_sneaker("Outfit_Sneaker_L", 1.0, outfit_spec, coll, materials),
        _build_single_sneaker("Outfit_Sneaker_R", -1.0, outfit_spec, coll, materials),
    ]
