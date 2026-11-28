"""Short brown hair peeking from under cap (`hair_short_cap`) with 360 hairline & clean ear cutouts."""

import math
from typing import Dict, List, Tuple
import bpy
import bmesh
from mathutils import Vector

from ..config import CharacterSpec, OutfitSpec
from ..base_body import (
    _bridge_rings,
    _finalize_quad_object,
    _get_or_create_collection,
    _spherify_square,
)
from ..face_features import HeadSurface


def _hair_bottom_z(abs_phi_deg: float) -> float:
    """Closed 360-deg lower hairline Z(phi) where phi=0 is back (+Y), +/-90 is side, +/-180 is front (-Y).

    - 0..58 deg (back nape): neat rounded nape hairline at Z = 1.278 m
    - 58..94 deg (over ear): clean high arch at Z = 1.418 m (safely above Char_Ear Z_max = 1.4092 m!)
    - 94..116 deg (temple sideburn): neat short sideburn tab dipping to Z = 1.366 m in front of ear
    - 116..180 deg (upper forehead under arched visor): clean hairline at Z = 1.436 m above eyebrows!
    """
    if abs_phi_deg <= 58.0:
        t = abs_phi_deg / 58.0
        return 1.278 + 0.036 * (t ** 1.8)
    if abs_phi_deg <= 69.0:
        t = (abs_phi_deg - 58.0) / 11.0
        s = t * t * (3.0 - 2.0 * t)
        return 1.314 + (1.418 - 1.314) * s
    if abs_phi_deg <= 93.0:
        mid_boost = 0.004 * math.sin(math.pi * (abs_phi_deg - 69.0) / 24.0)
        return 1.418 + mid_boost
    if abs_phi_deg <= 104.0:
        t = (abs_phi_deg - 93.0) / 11.0
        s = t * t * (3.0 - 2.0 * t)
        return 1.418 - (1.418 - 1.366) * s
    if abs_phi_deg <= 114.0:
        t = (abs_phi_deg - 104.0) / 10.0
        return 1.366 + 0.020 * (t * t)
    if abs_phi_deg <= 128.0:
        t = (abs_phi_deg - 114.0) / 14.0
        s = t * t * (3.0 - 2.0 * t)
        return 1.386 + (1.437 - 1.386) * s
    # Smooth upper forehead hairline right under the arched cap visor (safely above eyebrows 1.420!)
    t_front = (abs_phi_deg - 128.0) / 52.0
    return 1.437 + 0.005 * math.cos(0.5 * math.pi * (1.0 - t_front))


def build_hair_short_cap(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Build closed 360-deg 100% quad short-hair layer in collection 'Outfit_Hair_ShortCap'."""
    coll = _get_or_create_collection("Outfit_Hair_ShortCap")
    surf = HeadSurface(char_objs["Char_Head"])

    bm = bmesh.new()
    n_phi = 48  # Periodic 360-deg ring -> 0 seam edges!
    n_z = 6
    z_top = 1.482  # Tucks cleanly inside Outfit_Cap dome

    inner_rings: List[List[bmesh.types.BMVert]] = []
    outer_rings: List[List[bmesh.types.BMVert]] = []

    for iz in range(n_z + 1):
        tz = iz / n_z
        in_ring: List[bmesh.types.BMVert] = []
        out_ring: List[bmesh.types.BMVert] = []
        for ip in range(n_phi):
            phi_deg = -180.0 + 360.0 * (ip / n_phi)
            phi_rad = math.radians(phi_deg)
            ray_dir = Vector((math.sin(phi_rad), math.cos(phi_rad), 0.0)).normalized()
            z_bot = _hair_bottom_z(abs(phi_deg))
            z_val = z_bot + (z_top - z_bot) * tz

            origin_out = Vector((ray_dir.x * 0.45, ray_dir.y * 0.45, z_val))
            hit_loc, hit_nrm, _idx, _dist = surf.bvh.ray_cast(origin_out, -ray_dir)
            if hit_loc is None:
                hit_loc = Vector((ray_dir.x * 0.155, ray_dir.y * 0.145, z_val))
                hit_nrm = ray_dir

            out_dir = Vector((hit_nrm.x, hit_nrm.y, hit_nrm.z * 0.35)).normalized()
            # Slightly slimmer on forehead under visor (4.2 mm), plush on sideburns & nape (7.0 mm)
            forehead_slim = 1.0 - 0.38 * max(0.0, (abs(phi_deg) - 122.0) / 58.0)
            edge_profile = 0.40 + 0.60 * math.sin(math.pi * min(1.0, tz * 1.15)) if tz < 0.7 else 0.70
            thick_out = 0.0072 * edge_profile * forehead_slim
            bury_in = 0.0040

            in_ring.append(bm.verts.new(hit_loc - out_dir * bury_in))
            out_ring.append(bm.verts.new(hit_loc + out_dir * thick_out))
        inner_rings.append(in_ring)
        outer_rings.append(out_ring)

    # Outer & inner cylindrical bands + bottom & top border rims -> closed 100% quad torus!
    for iz in range(n_z):
        _bridge_rings(bm, outer_rings[iz], outer_rings[iz + 1], mat_index=0)
        _bridge_rings(bm, inner_rings[iz + 1], inner_rings[iz], mat_index=0)

    _bridge_rings(bm, inner_rings[0], outer_rings[0], mat_index=0)
    _bridge_rings(bm, outer_rings[n_z], inner_rings[n_z], mat_index=0)

    hair_obj = _finalize_quad_object(
        bm=bm,
        name="Outfit_Hair",
        collection=coll,
        materials=[materials["Mat_Hair"]],
        origin=(0.0, 0.0, 1.360),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    return [hair_obj]
