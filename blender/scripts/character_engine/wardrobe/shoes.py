"""Shoes. Chunky skate sneakers (`sneakers_chunky`): thick Z=0.000 cream sole, grey upper, tongue & 3 tonal straps.
Plimsolls (`plimsolls`) and slippers (`slippers`) are built by the same routine from another `ShoeShape`.
"""

import math
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple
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


# A shoe is a flat sole, a stack of rings ("stations") up to the collar, and optional extras.
# Station: (height, half width as a share of the sole, y front, y back, arch tilt, material index).
Station = Tuple[float, float, float, float, float, int]


@dataclass(frozen=True)
class ShoeShape:
    """One pair of shoes. Material indices: 0 = sole, 1 = upper, 2 = laces or trim."""

    materials: Tuple[str, str, str] = ("Mat_SneakerSole", "Mat_SneakerUpper", "Mat_HoodieDrawstring")
    hw_sole: float = 0.077
    yf_sole: float = -0.204
    yb_sole: float = 0.074
    stations: Optional[Tuple[Station, ...]] = None      # None = the chunky sneaker's own profile
    tongue: bool = True
    # Laces across the vamp: (y, height, half width, drop of the ends).
    laces: Tuple[Tuple[float, float, float, float], ...] = (
        (-0.094, 0.093, 0.046, -0.009),
        (-0.116, 0.084, 0.049, -0.011),
        (-0.138, 0.074, 0.051, -0.012),
    )
    # Upper faces in front of this y and up to this height take the sole material (rubber toe cap).
    toe_cap: Optional[Tuple[float, float]] = None
    # A ball on the vamp in the trim material: (y, height, radius).
    pompom: Optional[Tuple[float, float, float]] = None


SNEAKER_SHAPE = ShoeShape()

# Light canvas shoes: thin sole, low profile, rubber toe cap, laces in the sole colour.
PLIMSOLL_SHAPE = ShoeShape(
    materials=("Mat_PlimsollSole", "Mat_PlimsollUpper", "Mat_PlimsollLace"),
    hw_sole=0.074,
    yf_sole=-0.198,
    yb_sole=0.071,
    stations=(
        (0.000, 0.98, -0.198 * 0.98, 0.071 * 0.98, 0.000, 0),
        (0.003, 1.00, -0.198, 0.071, 0.000, 0),
        (0.015, 1.00, -0.198, 0.071, 0.000, 0),
        (0.019, 0.985, -0.198 * 0.99, 0.071 * 0.99, 0.000, 0),
        (0.021, 0.95, -0.198 * 0.975, 0.071 * 0.975, 0.000, 0),
        (0.023, 0.94, -0.198 * 0.97, 0.071 * 0.97, 0.000, 1),
        (0.046, 0.93, -0.186, 0.067, 0.002, 1),
        (0.074, 0.90, -0.138, 0.066, 0.005, 1),
        (0.095, 0.88, -0.092, 0.064, 0.002, 1),
        (0.091, 0.76, -0.070, 0.055, 0.001, 1),
        (0.074, 0.69, -0.060, 0.050, 0.000, 1),
    ),
    toe_cap=(-0.150, 0.050),
)

# Soft house slippers: thin sole, plump upper, a thick turned collar and a pompom in the trim colour.
SLIPPER_SHAPE = ShoeShape(
    materials=("Mat_SlipperSole", "Mat_SlipperUpper", "Mat_SlipperTrim"),
    hw_sole=0.078,
    yf_sole=-0.200,
    yb_sole=0.074,
    stations=(
        (0.000, 0.97, -0.200 * 0.97, 0.074 * 0.97, 0.000, 0),
        (0.002, 0.99, -0.200 * 0.99, 0.074 * 0.99, 0.000, 0),
        (0.009, 0.99, -0.200 * 0.99, 0.074 * 0.99, 0.000, 0),
        (0.011, 0.97, -0.200 * 0.975, 0.074 * 0.975, 0.000, 0),
        (0.013, 0.98, -0.200 * 0.98, 0.074 * 0.98, 0.000, 1),
        (0.036, 1.03, -0.200, 0.074 * 1.01, 0.001, 1),
        (0.066, 0.99, -0.172, 0.073, 0.004, 1),
        (0.088, 0.91, -0.124, 0.070, 0.004, 1),
        (0.098, 0.89, -0.108, 0.069, 0.002, 2),
        (0.107, 0.91, -0.110, 0.071, 0.002, 2),
        (0.104, 0.79, -0.088, 0.058, 0.001, 2),
        (0.086, 0.70, -0.070, 0.050, 0.000, 1),
    ),
    tongue=False,
    laces=(),
    pompom=(-0.146, 0.090, 0.021),
)


def _build_single_sneaker(
    name: str,
    side_sign: float,
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
    shape: ShoeShape = SNEAKER_SHAPE,
) -> bpy.types.Object:
    """Build one complete 100% quad shoe (Sole=0, Upper=1, Lace/Trim=2)."""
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
    hw_sole = shape.hw_sole
    yf_sole = shape.yf_sole
    yb_sole = shape.yb_sole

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
    sneaker_stations = [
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
    shoe_stations = list(shape.stations) if shape.stations is not None else sneaker_stations

    for zv, hwm, yf, yb, tilt, mat_i in shoe_stations:
        ring_next = [
            bm.verts.new(_sneaker_ring_point(cx, side_sign, a, hw_sole * hwm, yf, yb, zv, arch_tilt=tilt))
            for a in angles
        ]
        new_faces = _bridge_rings(bm, list(reversed(ring_prev)), list(reversed(ring_next)), mat_index=mat_i)
        if shape.toe_cap is not None and mat_i == 1 and zv <= shape.toe_cap[1]:
            for face in new_faces:
                if face.calc_center_median().y < shape.toe_cap[0]:
                    face.material_index = 0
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
    t_vmap, t_fmap = _build_grid_box(bm, 6, 2, 4) if shape.tongue else ({}, {})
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
    lace_specs = list(shape.laces)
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

    if shape.pompom is not None:
        pom_y, pom_z, pom_r = shape.pompom
        p_vmap, p_fmap = _build_grid_box(bm, 2, 2, 2)
        for f in p_fmap.values():
            f.material_index = 2
        for pv in p_vmap.values():
            sx, sy, sz = _spherify_cube(pv.co.x, pv.co.y, pv.co.z)
            pv.co = Vector((cx + sx * pom_r, pom_y + sy * pom_r, pom_z + sz * pom_r))

    return _finalize_quad_object(
        bm=bm,
        name=name,
        collection=coll,
        materials=[materials[m] for m in shape.materials],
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


def build_plimsolls(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Left & right canvas plimsolls in 'Outfit_Plimsolls'."""
    coll = _get_or_create_collection("Outfit_Plimsolls")
    return [
        _build_single_sneaker("Outfit_Plimsoll_L", 1.0, outfit_spec, coll, materials, PLIMSOLL_SHAPE),
        _build_single_sneaker("Outfit_Plimsoll_R", -1.0, outfit_spec, coll, materials, PLIMSOLL_SHAPE),
    ]


def build_slippers(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Left & right house slippers in 'Outfit_Slippers'."""
    coll = _get_or_create_collection("Outfit_Slippers")
    return [
        _build_single_sneaker("Outfit_Slipper_L", 1.0, outfit_spec, coll, materials, SLIPPER_SHAPE),
        _build_single_sneaker("Outfit_Slipper_R", -1.0, outfit_spec, coll, materials, SLIPPER_SHAPE),
    ]
