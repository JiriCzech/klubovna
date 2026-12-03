"""Chunky round toy glasses without lenses (`glasses_round`): two rims, a bridge and two temples."""

import math
from typing import Dict, List

import bmesh
import bpy
from mathutils import Vector

from ..base_body import _finalize_quad_object, _get_or_create_collection
from ..config import CharacterSpec, OutfitSpec
from ..face_features import HeadSurface
from .head_shell import add_ring_tube, add_tube

RIM_RADIUS_X = 0.0415
RIM_RADIUS_Z = 0.0390
RIM_TUBE = 0.0056
TEMPLE_TUBE = 0.0042
WRAP_DEG = 7.0            # rims turn slightly around the face
EYE_CLEARANCE = 0.0125    # rim plane in front of the eyeball
SKIN_CLEARANCE = 0.0100   # temples float this far off the head side (clears the sideburns)


def build_glasses_round(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Build `Outfit_Glasses` on the canonical head. It deforms with the head (morph role 'head')."""
    spec = char_spec
    coll = _get_or_create_collection("Outfit_Glasses")
    surf = HeadSurface(char_objs["Char_Head"])
    bm = bmesh.new()

    rim_y = spec.eye_center_y - spec.eye_radius - EYE_CLEARANCE
    rim_z = spec.eye_z + 0.002
    up = Vector((0.0, 0.0, 1.0))
    ear_z = spec.ear_center_z + 0.030                    # temples rest on the upper ear root
    ear_y = spec.ear_front_y + 0.012

    hinges: Dict[float, Vector] = {}
    inner: Dict[float, Vector] = {}
    for side in (1.0, -1.0):
        wrap = math.radians(WRAP_DEG) * side
        axis_u = Vector((math.cos(wrap), math.sin(wrap), 0.0))   # along the rim towards +X, outer edge swept back
        centre = Vector((side * spec.eye_spacing_half, rim_y, rim_z))
        add_ring_tube(bm, centre, axis_u, up, RIM_RADIUS_X, RIM_RADIUS_Z, RIM_TUBE, squareness=0.30)
        hinges[side] = centre + axis_u * (side * RIM_RADIUS_X) + up * 0.010
        inner[side] = centre - axis_u * (side * RIM_RADIUS_X) + up * 0.008

    # Bridge: shallow forward arc between the inner rim edges, above the nose.
    bridge = []
    for k in range(5):
        t = k / 4.0
        p = inner[-1.0].lerp(inner[1.0], t)
        bulge = math.sin(math.pi * t)
        bridge.append(p + Vector((0.0, -0.0035 * bulge, 0.0030 * bulge)))
    add_tube(bm, bridge, RIM_TUBE * 0.92, up)

    # Temples: from the hinge back along the head side to the ear root.
    for side in (1.0, -1.0):
        start = hinges[side]
        path = [start]
        n = 7
        for k in range(1, n + 1):
            t = k / n
            y = start.y + (ear_y - start.y) * t
            z = start.z + (ear_z - start.z) * (t ** 1.3)
            x_line = abs(start.x) + 0.006 * t
            try:
                skin, _nrm = surf.side_point(side, y, z)
                x = max(x_line, abs(skin.x) + SKIN_CLEARANCE)
            except ValueError:
                x = x_line                                # in front of the face: nothing to clear yet
            path.append(Vector((side * x, y, z)))
        # Tip tucks down behind the top of the ear.
        tip = path[-1]
        path.append(Vector((tip.x - side * 0.004, tip.y + 0.012, tip.z - 0.010)))
        add_tube(bm, path, TEMPLE_TUBE, Vector((side, 0.0, 0.0)), flat=1.35)

    glasses_obj = _finalize_quad_object(
        bm=bm,
        name="Outfit_Glasses",
        collection=coll,
        materials=[materials["Mat_GlassesFrame"]],
        origin=(0.0, 0.0, 1.352),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    return [glasses_obj]
