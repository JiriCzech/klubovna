"""Age wrinkles: thin darker strokes lying on the skin of the head, one full set per age level.

`Char_Wrinkles_1` is the set of a 40-year-old, `_2` of 60, `_3` of 80; Godot shows the one set of the character's
age (`CharacterAge`), and the baked export leaves all three out (`exporter.OPTIONAL_HEAD_NAMES`). Each set is
complete on its own, so a later level may draw a line longer or wider than an earlier one without overlap.

A stroke is a path of (x, z) points on the canonical face as seen from the front (the face looks to -Y), with a
half-width in metres. The strip follows the SubD-evaluated skin `LIFT` above it, flat (two rows: its edges),
tapering to rounded ends (SubD level 1 at export). Strokes near the mouth get the mouth's shape keys from the nearest skin
(`rig.transfer_mouth_shape_keys`), so they move with a smile; the proportion morphs move them with the skin
(they are bound to `Head` only, like the skin itself).
"""

import math
from typing import Dict, List, Sequence, Tuple

import bmesh
import bpy
from mathutils import Vector

from .config import CharacterSpec

LIFT = 0.00035          # strip height above the skin (m)
STEP = 0.0020           # sample spacing along a stroke, measured on the front projection (m)
END_WIDTH = 0.22        # share of the half-width left at a stroke's ends (SubD rounds them)

WRINKLE_NAMES: Tuple[str, ...] = ("Char_Wrinkles_1", "Char_Wrinkles_2", "Char_Wrinkles_3")

Stroke = Tuple[List[Tuple[float, float]], float]


def _mirror(points: Sequence[Tuple[float, float]]) -> List[Tuple[float, float]]:
    return [(-x, z) for x, z in points]


def level_strokes(spec: CharacterSpec, level: int) -> List[Stroke]:
    """The strokes of one level (1..3), both sides, from the canonical face landmarks of `spec`."""
    ex, ez, er = spec.eye_spacing_half, spec.eye_z, spec.eye_radius
    strokes: List[Stroke] = []

    def both(points: List[Tuple[float, float]], half_width: float) -> None:
        strokes.append((points, half_width))
        strokes.append((_mirror(points), half_width))

    def forehead(z0: float, half_len: float, half_width: float) -> None:
        """A line across the forehead, rising 4 mm towards x = +-5 cm like the brows, with a slight wobble."""
        pts: List[Tuple[float, float]] = []
        n = 9
        for i in range(n):
            x = -half_len + 2.0 * half_len * i / (n - 1)
            pts.append((x, z0 + 0.004 * (x / 0.05) ** 2 + 0.0006 * math.sin(x * 140.0 + z0 * 700.0)))
        strokes.append((pts, half_width))

    corner = (ex + 0.85 * er, ez)           # the outer corner of the eye's opening (front view)

    def crow(angle_deg: float, length: float, half_width: float, start: float = 0.006) -> None:
        """A crow's foot: from just outside the eye's outer corner outward, bowed a little."""
        a = math.radians(angle_deg)
        d = (math.cos(a), math.sin(a))
        nrm = (-d[1], d[0])
        pts = []
        for t in (0.0, 0.25, 0.5, 0.75, 1.0):
            s = start + length * t
            bow = 0.0012 * math.sin(math.pi * t)
            pts.append((corner[0] + d[0] * s + nrm[0] * bow, corner[1] + d[1] * s + nrm[1] * bow))
        both(pts, half_width)

    def under_eye(gap: float, a0: float, a1: float, half_width: float) -> None:
        """An arc under the eye, `gap` outside its radius, from angle a0 to a1 (degrees; 270 = straight down)."""
        r = er + gap
        pts = []
        for i in range(7):
            a = math.radians(a0 + (a1 - a0) * i / 6.0)
            pts.append((ex + r * math.cos(a), ez + r * math.sin(a)))
        both(pts, half_width)

    nose_side = (0.5 * spec.nose_width + 0.007, ez - spec.nose_drop - 0.018)   # beside the nose wing
    mouth_side = (0.5 * spec.mouth_width + 0.011, spec.mouth_z - 0.004)         # outside the mouth corner

    def fold(t_end: float, extra_drop: float, half_width: float) -> None:
        """The nasolabial fold from beside the nose wing towards the mouth corner, bowed outward; `t_end` < 1
        draws only its upper part, `extra_drop` runs it further down."""
        pts = []
        n = 7
        for i in range(n):
            t = t_end * i / (n - 1)
            x = nose_side[0] + (mouth_side[0] - nose_side[0]) * t + 0.004 * math.sin(math.pi * t)
            z = nose_side[1] + (mouth_side[1] - extra_drop - nose_side[1]) * t
            pts.append((x, z))
        both(pts, half_width)

    if level == 1:
        forehead(1.448, 0.030, 0.0010)
        crow(4.0, 0.010, 0.0009)
        fold(0.45, 0.0, 0.0010)
    elif level == 2:
        forehead(1.438, 0.042, 0.0012)
        forehead(1.456, 0.036, 0.0011)
        crow(24.0, 0.011, 0.0010)
        crow(0.0, 0.013, 0.0010)
        under_eye(0.009, 235.0, 315.0, 0.0009)
        fold(1.0, 0.0, 0.0012)
    elif level == 3:
        forehead(1.432, 0.048, 0.0015)
        forehead(1.448, 0.046, 0.0014)
        forehead(1.464, 0.036, 0.0012)
        crow(28.0, 0.013, 0.0012)
        crow(3.0, 0.016, 0.0012)
        crow(-20.0, 0.012, 0.0011)
        under_eye(0.008, 232.0, 322.0, 0.0012)
        under_eye(0.016, 240.0, 302.0, 0.0010)
        fold(1.0, 0.008, 0.0016)
        both([(0.5 * spec.mouth_width + 0.003, spec.mouth_z - 0.010),
              (0.5 * spec.mouth_width + 0.005, spec.mouth_z - 0.020),
              (0.5 * spec.mouth_width + 0.006, spec.mouth_z - 0.030)], 0.0011)       # marionette lines
        both([(0.0055, ez + 0.032), (0.0060, ez + 0.041), (0.0058, ez + 0.050)], 0.0009)  # between the brows
    else:
        raise ValueError(f"wrinkle level {level} is not 1..3")
    return strokes


def _resample(points: Sequence[Tuple[float, float]]) -> List[Tuple[float, float]]:
    """Catmull-Rom through the points, resampled at about STEP (at least 4 samples)."""
    pts = [Vector((x, 0.0, z)) for x, z in points]
    ext = [pts[0] * 2.0 - pts[1]] + pts + [pts[-1] * 2.0 - pts[-2]]
    dense: List[Vector] = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for k in range(16):
            t = k / 16.0
            dense.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
                                + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t))
    dense.append(pts[-1])
    length = sum((b - a).length for a, b in zip(dense[:-1], dense[1:]))
    n = max(4, int(math.ceil(length / STEP)) + 1)
    out: List[Tuple[float, float]] = []
    j = 0
    seg_start = 0.0
    for i in range(n):
        target = length * i / (n - 1)
        while j < len(dense) - 2 and seg_start + (dense[j + 1] - dense[j]).length < target:
            seg_start += (dense[j + 1] - dense[j]).length
            j += 1
        seg = (dense[j + 1] - dense[j])
        f = 0.0 if seg.length < 1e-9 else min(1.0, max(0.0, (target - seg_start) / seg.length))
        p = dense[j] + seg * f
        out.append((p.x, p.z))
    return out


def _add_stroke(bm: bmesh.types.BMesh, surf, points: Sequence[Tuple[float, float]], half_width: float) -> int:
    """One strip on the skin; returns its number of samples."""
    samples = _resample(points)
    centres: List[Vector] = []
    normals: List[Vector] = []
    for x, z in samples:
        loc, nrm = surf.front_point(x, z)
        centres.append(loc)
        normals.append(nrm)
    n = len(samples)
    rows: List[List[bmesh.types.BMVert]] = []
    for i in range(n):
        tangent = (centres[min(n - 1, i + 1)] - centres[max(0, i - 1)]).normalized()
        nrm = (normals[i] - tangent * normals[i].dot(tangent)).normalized()
        across = nrm.cross(tangent).normalized()
        u = i / (n - 1)
        width = half_width * max(END_WIDTH, math.sin(math.pi * u) ** 0.6)
        ring = []
        for a in (-1.0, 1.0):
            q = centres[i] + across * (a * width)
            loc, _skin_n, _idx, _dist = surf.bvh.find_nearest(q)
            ring.append(bm.verts.new(loc + nrm * LIFT))
        rows.append(ring)
    for i in range(n - 1):
        # (i, 0) -> (i+1, 0) -> (i+1, 1) -> (i, 1): the face normal is tangent x across = outward
        bm.faces.new((rows[i][0], rows[i + 1][0], rows[i + 1][1], rows[i][1]))
    return n


def _strip_object(bm: bmesh.types.BMesh, name: str, collection: bpy.types.Collection,
                  material: bpy.types.Material, origin: Vector) -> bpy.types.Object:
    """Mesh object from open strips; unlike `_finalize_quad_object` it keeps the face winding as built (normal
    recalculation has no inside to go by on an open strip and may turn it into the head)."""
    for v in bm.verts:
        v.co -= origin
    existing = bpy.data.objects.get(name)
    if existing is not None:
        old_mesh = existing.data
        bpy.data.objects.remove(existing, do_unlink=True)
        if old_mesh is not None and old_mesh.users == 0:
            bpy.data.meshes.remove(old_mesh)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = origin
    obj.data.materials.append(material)
    collection.objects.link(obj)
    subd = obj.modifiers.new(name="Subdivision", type="SUBSURF")
    subd.levels = 1
    subd.render_levels = 1
    subd.uv_smooth = "PRESERVE_BOUNDARIES"
    subd.boundary_smooth = "ALL"
    return obj


def build_wrinkles(
    spec: CharacterSpec,
    surf,
    collection: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> Dict[str, bpy.types.Object]:
    """The three wrinkle sets as objects named WRINKLE_NAMES, material `Mat_Wrinkle`."""
    out: Dict[str, bpy.types.Object] = {}
    origin = Vector((0.0, spec.eye_center_y, spec.eye_z))
    for level, name in enumerate(WRINKLE_NAMES, start=1):
        bm = bmesh.new()
        for points, half_width in level_strokes(spec, level):
            _add_stroke(bm, surf, points, half_width)
        out[name] = _strip_object(bm, name, collection, materials["Mat_Wrinkle"], origin)
    return out
