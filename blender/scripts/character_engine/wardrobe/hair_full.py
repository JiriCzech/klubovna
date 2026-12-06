"""Full hairstyles for a bare head: `hair_short`, `hair_fringe`, `hair_curly`, `hair_bob`, `hair_ponytail`,
`hair_bun`, `hair_receding`, `hair_horseshoe`.

Hair that hangs below the head (the bob, the ponytail) ends above 1.27 m: the hood of the hoodie reaches
1.256 m behind the neck, and all hair is rigid on the `Head` bone (no new bones in the shared skeleton).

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
from mathutils import Vector

from .head_shell import ShellPoint, add_blob, add_tapered_tube, build_head_band, build_head_shell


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


def _rim_bob(abs_phi: float) -> float:
    """Chin-length bob, a little longer towards the face; straight fringe above the brows."""
    if abs_phi <= 112.0:
        return 1.276 - 0.012 * _smooth((abs_phi - 30.0) / 82.0)
    if abs_phi <= 126.0:
        return 1.264 + (1.432 - 1.264) * _smooth((abs_phi - 112.0) / 14.0)
    scallop = 0.004 * math.cos(math.radians((abs_phi - 180.0) * 9.0))
    return 1.432 + scallop * _smooth((abs_phi - 126.0) / 8.0)


def _hang_bob(abs_phi: float) -> float:
    """The bob hangs from the widest part of the head: 1.382 m at the back, 1.352 m at the face."""
    w = 0.5 + 0.5 * math.cos(math.radians(abs_phi))
    return 1.352 + 0.030 * w * w


def _thick_bob(sp: ShellPoint) -> float:
    top = _smooth((sp.u - 0.15) / 0.45)
    reach = 0.030 - 0.016 * _smooth((sp.cos_front - 0.30) / 0.40)    # rounded ends; a crisp fringe
    return (0.0150 + 0.0100 * top) * _edge_taper(sp, reach=reach)


def _rim_soft(abs_phi: float) -> float:
    """Hair pulled back: the under-cap band's nape and ear arch, no sideburn tab: a soft line in front of the
    ear down to the temple (1.402 m), then a rounded hairline over the forehead (1.448 m in the middle)."""
    if abs_phi <= 93.0:
        return _hair_bottom_z(abs_phi)
    if abs_phi <= 112.0:
        return 1.418 - 0.016 * _smooth((abs_phi - 93.0) / 19.0)
    if abs_phi <= 145.0:
        return 1.402 + 0.040 * _smooth((abs_phi - 112.0) / 33.0)
    return 1.442 + 0.006 * _smooth((abs_phi - 145.0) / 35.0)


def _thick_soft(sp: ShellPoint) -> float:
    """Fuller and rounder on top than the boys' short cut."""
    top = _smooth((sp.u - 0.20) / 0.5)
    return (0.0095 + 0.0075 * top) * _edge_taper(sp, reach=0.018)


def _side_locks(bm: bmesh.types.BMesh, surf: HeadSurface) -> None:
    """Two loose locks in front of the ears, from under the hair down to the jaw (1.28 m): hair pulled back
    still frames the face from the front. Flat ribbons, up to 36 mm wide and 9 mm thick, 1.5 mm off the skin;
    below the widest part of the head they fall nearly straight instead of following the jaw inward, the tip
    curving a little towards the face."""
    flat = 0.50                                     # thickness off the skin / half width
    path = [(-0.068, 1.445, 0.0120), (-0.064, 1.420, 0.0165), (-0.062, 1.388, 0.0180), (-0.064, 1.354, 0.0165),
            (-0.069, 1.322, 0.0130), (-0.075, 1.298, 0.0085), (-0.080, 1.284, 0.0025)]
    for side in (-1.0, 1.0):
        points: List[Vector] = []
        x_prev = 0.0
        for y, z, r in path:
            loc, _nrm = surf.side_point(side, y, z)
            x = max(abs(loc.x) + r * flat + 0.0015, x_prev - 0.004)
            x_prev = x
            points.append(Vector((side * x, y, z)))
        add_tapered_tube(bm, points, [r for _y, _z, r in path], Vector((side, 0.0, 0.0)), mat_index=0, flat=flat)


def _ponytail(bm: bmesh.types.BMesh, surf: HeadSurface) -> None:
    """A tie at the back of the head and a full tail curving back and down (its tip ends at 1.285 m, above the
    hood), wider across than deep; the locks in front of the ears."""
    across = Vector((1.0, 0.0, 0.0))      # the tie and the tail lie in the YZ plane: X is never along them
    add_tapered_tube(bm, [Vector((0.0, 0.150, 1.432)), Vector((0.0, 0.164, 1.431)), Vector((0.0, 0.178, 1.429))],
                     [0.0230, 0.0260, 0.0230], across, mat_index=1, flat=1.15)
    tail = [(0.170, 1.432, 0.0220), (0.196, 1.426, 0.0340), (0.222, 1.404, 0.0400), (0.238, 1.370, 0.0380),
            (0.242, 1.336, 0.0310), (0.236, 1.308, 0.0200), (0.226, 1.292, 0.0070)]
    add_tapered_tube(bm, [Vector((0.0, y, z)) for y, z, _r in tail], [r for _y, _z, r in tail],
                     across, mat_index=0, flat=1.35)
    _side_locks(bm, surf)


def _bun(bm: bmesh.types.BMesh, surf: HeadSurface) -> None:
    """A round bun high on the back of the head (it shows over the crown from the front); the locks in front
    of the ears."""
    add_blob(bm, Vector((0.0, 0.128, 1.570)), (0.066, 0.060, 0.056), mat_index=0)
    _side_locks(bm, surf)


def _rim_receding(abs_phi: float) -> float:
    """Receding hairline: the temples bare up to 1.515 m, a lower forelock in the middle."""
    if abs_phi <= 128.0:
        return _hair_bottom_z(abs_phi)
    if abs_phi <= 150.0:
        return 1.437 + (1.515 - 1.437) * _smooth((abs_phi - 128.0) / 22.0)
    return 1.515 - 0.027 * _smooth((abs_phi - 150.0) / 30.0)


def _thick_receding(sp: ShellPoint) -> float:
    top = _smooth((sp.u - 0.25) / 0.5)
    return (0.0065 + 0.0030 * top) * _edge_taper(sp)


def _band_lo(abs_phi: float) -> float:
    return _hair_bottom_z(abs_phi)


def _band_hi(abs_phi: float) -> float:
    """Upper edge of the hair ring: up to the bulge at the back of the head (about 1.465 m) in uneven tufts (two
    waves of different length, together up to 8 mm, so the edge does not read as a band); the crown stays bare;
    the ring thins out at the temples."""
    a = math.radians(abs_phi)
    tufts = 0.0050 * math.cos(a * 7.0 + 0.6) + 0.0030 * math.cos(a * 12.0 + 1.9)
    high = 1.465 - 0.012 * _smooth(abs_phi / 90.0) + tufts
    t = _smooth((abs_phi - 100.0) / 22.0)
    return high * (1.0 - t) + (_band_lo(abs_phi) + 0.016) * t


_BAND_ROWS = (0.0, 0.06, 0.22, 0.42, 0.62, 0.80, 0.93, 1.0)


def _thick_band(phi: float, t: float) -> float:
    """4 mm at the nape line, 11 mm over the middle, 2.5 mm at the upper edge; thinner at the temple ends. Round
    the head the middle ripples by up to 30 % in uneven clumps, so the ring shows locks instead of one cushion."""
    ends = 1.0 - 0.6 * _smooth((abs(phi) - 105.0) / 17.0)
    a = math.radians(phi)
    clumps = 1.0 + (0.20 * math.cos(a * 19.0 + 0.7) + 0.10 * math.cos(a * 31.0 + 2.1)) * math.sin(math.pi * t)
    body = 0.0025 + 0.0080 * math.sin(math.pi * t ** 0.85) ** 0.7 * clumps + 0.0015 * (1.0 - t)
    return body * ends


_STYLES: Dict[str, Dict[str, object]] = {
    "hair_short": {"rim": _rim_short, "thickness": _thick_short},
    "hair_fringe": {"rim": _rim_fringe, "thickness": _thick_fringe},
    "hair_curly": {"rim": _rim_curly, "thickness": _thick_curly},
    "hair_bob": {"rim": _rim_bob, "thickness": _thick_bob, "hang": _hang_bob, "n_band": 6},
    "hair_ponytail": {"rim": _rim_soft, "thickness": _thick_soft, "extras": _ponytail,
                      "materials": ("Mat_Hair", "Mat_HairTie")},
    "hair_bun": {"rim": _rim_soft, "thickness": _thick_soft, "extras": _bun},
    "hair_receding": {"rim": _rim_receding, "thickness": _thick_receding, "z_split": 1.535},
    "hair_horseshoe": {"band": {"phi_max": 122.0, "lo": _band_lo, "hi": _band_hi, "thickness": _thick_band,
                                "rows": _BAND_ROWS, "n_cols": 72}},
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
    band = style.get("band")
    if band is not None:
        build_head_band(bm, surf, phi_max=band["phi_max"], rim_lo=band["lo"], rim_hi=band["hi"],
                        thickness=band["thickness"], rows=band.get("rows"), n_cols=band.get("n_cols", 44), bury=0.003)
    else:
        build_head_shell(
            bm,
            surf,
            rim_z=style["rim"],
            thickness=style["thickness"],
            z_split=style.get("z_split", 1.500),
            rim_levels=(0.010,),
            n_band=style.get("n_band", 4),
            n_dome=4,
            hang_z=style.get("hang"),
        )
    extras = style.get("extras")
    if extras is not None:
        extras(bm, surf)
    hair_obj = _finalize_quad_object(
        bm=bm,
        name="Outfit_Hair",
        collection=coll,
        materials=[materials[name] for name in style.get("materials", ("Mat_Hair",))],
        origin=(0.0, 0.0, 1.360),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    return [hair_obj]
