"""Knitted beanie with a folded cuff and a pompom (`beanie`)."""

import math
from typing import Dict, List

import bmesh
import bpy
from mathutils import Vector

from ..base_body import _build_grid_box, _finalize_quad_object, _get_or_create_collection, _spherify_cube
from ..config import CharacterSpec, OutfitSpec
from ..face_features import HeadSurface
from .head_shell import ShellPoint, build_head_shell

CUFF_HEIGHT = 0.042


def _beanie_rim_z(abs_phi: float) -> float:
    """Lower edge: above the eyebrows in front (1.452 m), just over the ear tops (1.424 m), lower at the nape."""
    cos_front = -math.cos(math.radians(abs_phi))
    return 1.424 + 0.028 * (max(0.0, cos_front) ** 1.5) - 0.050 * (max(0.0, -cos_front) ** 1.3)


def _beanie_thickness(sp: ShellPoint) -> float:
    body = 0.0105 + 0.0125 * max(0.0, (sp.u - 0.55) / 0.45) ** 1.6   # slouchy crown
    if sp.elev_deg > 0.0 or sp.dz > CUFF_HEIGHT + 0.004:
        return body
    return body + 0.0055                                              # folded cuff


def _beanie_material(sp: ShellPoint) -> int:
    return 1 if (sp.elev_deg == 0.0 and sp.dz < CUFF_HEIGHT) else 0


def build_beanie(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Build the beanie as `Outfit_Beanie` (slot 0 = body, slot 1 = cuff and pompom)."""
    coll = _get_or_create_collection("Outfit_Beanie")
    surf = HeadSurface(char_objs["Char_Head"])
    bm = bmesh.new()
    build_head_shell(
        bm,
        surf,
        rim_z=_beanie_rim_z,
        thickness=_beanie_thickness,
        material=_beanie_material,
        z_split=1.505,
        rim_levels=(0.014, 0.030, CUFF_HEIGHT, CUFF_HEIGHT + 0.006),
        n_band=2,
        n_dome=4,
    )
    top_z = max(v.co.z for v in bm.verts)

    # Pompom: spherified 4x4x4 box sunk a third into the crown.
    radius = 0.037
    centre = Vector((0.0, 0.004, top_z + radius * 0.45))
    n = 4
    vmap, fmap = _build_grid_box(bm, n, n, n)
    for (ix, iy, iz), v in vmap.items():
        dx, dy, dz = _spherify_cube(-1.0 + 2.0 * ix / n, -1.0 + 2.0 * iy / n, -1.0 + 2.0 * iz / n)
        v.co = centre + Vector((dx, dy, dz)) * radius
    for f in fmap.values():
        f.material_index = 1

    beanie_obj = _finalize_quad_object(
        bm=bm,
        name="Outfit_Beanie",
        collection=coll,
        materials=[materials["Mat_BeanieMain"], materials["Mat_BeanieCuff"]],
        origin=(0.0, 0.0, 1.420),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    return [beanie_obj]
