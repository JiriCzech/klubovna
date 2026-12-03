"""Full hairstyles for a bare head: `hair_short`, `hair_fringe`, `hair_curly`.

Under a hat every style falls back to the thin `hair_short_cap` band (see `wardrobe.resolve_hair`),
because a full hair volume would come through the hat.
"""

import math
from typing import Callable, Dict, List

import bmesh
import bpy

from ..base_body import _finalize_quad_object, _get_or_create_collection
from ..config import CharacterSpec, OutfitSpec
from ..face_features import HeadSurface
from .hair import _hair_bottom_z
from .head_shell import ShellPoint, build_head_shell


def _smooth(t: float) -> float:
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def _edge_taper(sp: ShellPoint, reach: float = 0.022) -> float:
    """Thin at the hairline, full thickness `reach` metres above it."""
    return 0.30 + 0.70 * _smooth(sp.dz / reach)


# ---------------------------------------------------------------------------------------------------------------
# Style definitions: rim line (hairline) + thickness
# ---------------------------------------------------------------------------------------------------------------

def _rim_short(abs_phi: float) -> float:
    """Nape, ear arch and sideburns of the under-cap band; forehead hairline rises to 1.480 m at the centre."""
    if abs_phi <= 128.0:
        return _hair_bottom_z(abs_phi)
    return 1.437 + 0.043 * _smooth((abs_phi - 128.0) / 44.0)


def _thick_short(sp: ShellPoint) -> float:
    top = _smooth((sp.u - 0.25) / 0.5)
    return (0.0085 + 0.0045 * top) * _edge_taper(sp)


def _rim_fringe(abs_phi: float) -> float:
    """Longer at the nape, straight fringe low on the forehead with soft scallops."""
    if abs_phi <= 104.0:
        return _hair_bottom_z(abs_phi) - 0.012 * (1.0 - _smooth(abs_phi / 58.0))
    if abs_phi <= 124.0:
        return 1.366 + (1.428 - 1.366) * _smooth((abs_phi - 104.0) / 20.0)
    scallop = 0.0045 * math.cos(math.radians((abs_phi - 180.0) * 9.0))
    return 1.431 + scallop * _smooth((abs_phi - 124.0) / 10.0)


def _thick_fringe(sp: ShellPoint) -> float:
    top = _smooth((sp.u - 0.15) / 0.45)
    front = max(0.0, sp.cos_front)
    return (0.0130 + 0.0090 * top + 0.0030 * front * (1.0 - top)) * _edge_taper(sp, reach=0.014)


def _rim_curly(abs_phi: float) -> float:
    if abs_phi <= 128.0:
        return _hair_bottom_z(abs_phi) + 0.006 * (1.0 - _smooth(abs_phi / 58.0))
    return 1.437 + 0.030 * _smooth((abs_phi - 128.0) / 40.0)


def _thick_curly(sp: ShellPoint) -> float:
    """Puffy volume with rounded lumps; the lump pattern is periodic around the head."""
    phi = math.radians(sp.phi_deg)
    # Low frequencies only: the shell has 48 columns and about 14 rows, finer lumps would alias.
    lumps = (
        0.60 * math.sin(6.0 * phi + 1.3) * math.sin(5.0 * sp.u * math.pi)
        + 0.40 * math.cos(4.0 * phi) * math.cos(3.0 * sp.u * math.pi + 0.7)
    )
    lumps *= 1.0 - _smooth((sp.u - 0.82) / 0.18)          # the azimuth is degenerate at the apex
    top = _smooth((sp.u - 0.10) / 0.40)
    return (0.0220 + 0.0140 * top) * (1.0 + 0.36 * lumps) * _edge_taper(sp, reach=0.018)


_STYLES: Dict[str, Dict[str, Callable]] = {
    "hair_short": {"rim": _rim_short, "thickness": _thick_short},
    "hair_fringe": {"rim": _rim_fringe, "thickness": _thick_fringe},
    "hair_curly": {"rim": _rim_curly, "thickness": _thick_curly},
}
FULL_HAIR_IDS = tuple(_STYLES)


def build_hair_full(
    style_id: str,
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Build one full hairstyle as `Outfit_Hair` (same object name as the under-cap band: one hair per head)."""
    style = _STYLES[style_id]
    coll = _get_or_create_collection("Outfit_Hair_Full")
    surf = HeadSurface(char_objs["Char_Head"])
    bm = bmesh.new()
    build_head_shell(
        bm,
        surf,
        rim_z=style["rim"],
        thickness=style["thickness"],
        z_split=1.500,
        rim_levels=(0.010,),
        n_band=4,
        n_dome=4,
    )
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
