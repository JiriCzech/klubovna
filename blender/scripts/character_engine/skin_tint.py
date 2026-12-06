"""A warm tint on the skin of the face: blush on the cheeks, a warmer nose tip and ears, a slight shade round the
eyes. Stored as the colour attribute `SkinTint` (a linear multiplier; white leaves the skin colour as it is) on the
head, the nose and the ears, painted in canonical space before the proportion morph, so every head shape carries it
in the same place. The glTF export writes it as COLOR_0 (`exporter.VERTEX_COLOR_NAME`) and Godot multiplies the
skin colour by it (`CharacterMaterials`); meshes without it (the body) count as white there.
"""

import math
from typing import Callable, Dict, Tuple

import bpy
from mathutils import Vector

from .config import CharacterSpec

ATTR = "SkinTint"
CHEEK = (1.0, 0.84, 0.81)       # multiplier at the centre of a cheek's blush
NOSE_TIP = (1.0, 0.89, 0.86)
EAR = (1.0, 0.91, 0.88)
EYE_SHADE = 0.92                # all channels at the rim of the eye's opening

Tint = Tuple[float, float, float]


def _smooth(edge0: float, edge1: float, x: float) -> float:
    t = min(1.0, max(0.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def _toward(tint: Tint, weight: float) -> Tint:
    return (1.0 - (1.0 - tint[0]) * weight, 1.0 - (1.0 - tint[1]) * weight, 1.0 - (1.0 - tint[2]) * weight)


def _times(a: Tint, b: Tint) -> Tint:
    return (a[0] * b[0], a[1] * b[1], a[2] * b[2])


def head_tint(spec: CharacterSpec, p: Vector) -> Tint:
    """Tint of the head skin at canonical point `p` (the face looks to -Y)."""
    front = _smooth(-0.04, -0.075, p.y)
    if front <= 0.0:
        return (1.0, 1.0, 1.0)
    ex, ez, er = spec.eye_spacing_half, spec.eye_z, spec.eye_radius
    cheek_x, cheek_z = ex + 0.012, ez - er - 0.020
    cheek = math.exp(-(((abs(p.x) - cheek_x) / 0.026) ** 2 + ((p.z - cheek_z) / 0.020) ** 2))
    rim = math.hypot(abs(p.x) - ex, p.z - ez) - er * 1.06
    shade = math.exp(-((rim / 0.006) ** 2))
    tint = _toward(CHEEK, cheek * front)
    return _times(tint, _toward((EYE_SHADE, EYE_SHADE, EYE_SHADE), shade * front))


def nose_tint(spec: CharacterSpec, p: Vector) -> Tint:
    """The nose warms towards its tip (its lowest, front-most part)."""
    tip_z = spec.eye_z - spec.nose_drop - 0.012
    weight = math.exp(-(((p.z - tip_z) / 0.016) ** 2)) * _smooth(-0.10, -0.125, p.y)
    return _toward(NOSE_TIP, weight)


def paint(obj: bpy.types.Object, tint_at: Callable[[Vector], Tint]) -> None:
    """Write the per-vertex tint of `obj` (world = canonical space) into its `SkinTint` attribute."""
    mesh = obj.data
    old = mesh.color_attributes.get(ATTR)
    if old is not None:
        mesh.color_attributes.remove(old)
    attr = mesh.color_attributes.new(name=ATTR, type="FLOAT_COLOR", domain="POINT")
    world = obj.matrix_world
    values = []
    for vertex in mesh.vertices:
        r, g, b = tint_at(world @ vertex.co)
        values += [r, g, b, 1.0]
    attr.data.foreach_set("color", values)
    mesh.color_attributes.active_color = attr
    mesh.update()


def paint_face(spec: CharacterSpec, char_objs: Dict[str, bpy.types.Object]) -> int:
    """Tint the head, the nose and the ears of `char_objs` (call before the morph); returns the meshes painted."""
    jobs = {
        "Char_Head": lambda p: head_tint(spec, p),
        "Char_Nose": lambda p: nose_tint(spec, p),
        "Char_Ear_L": lambda _p: EAR,
        "Char_Ear_R": lambda _p: EAR,
    }
    painted = 0
    for name, tint_at in jobs.items():
        obj = char_objs.get(name)
        if obj is not None and obj.type == "MESH":
            paint(obj, tint_at)
            painted += 1
    return painted
