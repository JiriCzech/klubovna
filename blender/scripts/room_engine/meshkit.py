"""Small bmesh toolkit for the room: primitives with UVs, pieces grouped into exportable objects.

A *piece* is one bmesh in local space plus a transform, material(s) and a flat vertex colour. Pieces are
collected per group; `Kit.join()` turns every group into one mesh object (one draw call per material).

UV conventions
- `UVMap` (first channel): texture mapping. Wood uses world-scaled box mapping with `u` along the grain.
- `Lightmap` (second channel) is added after joining, see `lighting.py`.
"""

import math
import random
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import bmesh
import bpy
from mathutils import Matrix, Vector

Color = Tuple[float, float, float]
UV_NAME = "UVMap"
STRIP_UV = "CableStrip"        # a cable laid out as a straight strip, for the lightmap unwrap only (`_strip_uvs`)
COLOR_NAME = "Color"
WHITE: Color = (1.0, 1.0, 1.0)


def srgb_to_linear(c: float) -> float:
    c = max(0.0, min(1.0, c))
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def linear_color(rgb: Color) -> Tuple[float, float, float, float]:
    return (srgb_to_linear(rgb[0]), srgb_to_linear(rgb[1]), srgb_to_linear(rgb[2]), 1.0)


def place(location: Sequence[float], rot_z_deg: float = 0.0, rot_x_deg: float = 0.0, rot_y_deg: float = 0.0) -> Matrix:
    """Transform: rotate about X, then Y, then Z, then translate."""
    return (Matrix.Translation(Vector(location))
            @ Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
            @ Matrix.Rotation(math.radians(rot_y_deg), 4, "Y")
            @ Matrix.Rotation(math.radians(rot_x_deg), 4, "X"))


# ----------------------------------------------------------------------------------------------
# Primitives (all return a new bmesh with a UV layer)
# ----------------------------------------------------------------------------------------------

def _new_bm() -> bmesh.types.BMesh:
    bm = bmesh.new()
    bm.loops.layers.uv.new(UV_NAME)
    return bm


def bevel_edges(bm: bmesh.types.BMesh, edges: Iterable[bmesh.types.BMEdge], width: float, segments: int = 2) -> None:
    edges = list(edges)
    if width > 0.0 and edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=segments, profile=0.5,
                        affect="EDGES", clamp_overlap=True)


def box(sx: float, sy: float, sz: float, bevel: float = 0.006, segments: int = 2) -> bmesh.types.BMesh:
    """Box centred on the origin with rounded edges."""
    bm = _new_bm()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector((sx, sy, sz)), verts=bm.verts)
    bevel_edges(bm, bm.edges[:], min(bevel, 0.45 * min(sx, sy, sz)), segments)
    return bm


def cylinder(radius: float, depth: float, segments: int = 24, bevel: float = 0.0, radius_top: Optional[float] = None,
             bevel_segments: int = 2) -> bmesh.types.BMesh:
    """Cylinder or cone frustum along Z, centred on the origin."""
    bm = _new_bm()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius,
                          radius2=radius if radius_top is None else radius_top, depth=depth)
    if bevel > 0.0:
        rim = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6]
        bevel_edges(bm, rim, bevel, bevel_segments)
    return bm


def lathe(profile: Sequence[Tuple[float, float]], segments: int = 24, cap_start: bool = False, cap_end: bool = False) -> bmesh.types.BMesh:
    """Surface of revolution about Z from (radius, z) points. Radius 0 points close the surface."""
    bm = _new_bm()
    rings: List[List[bmesh.types.BMVert]] = []
    for radius, z in profile:
        if radius <= 1e-7:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            rings.append([bm.verts.new((radius * math.cos(2.0 * math.pi * i / segments),
                                        radius * math.sin(2.0 * math.pi * i / segments), z)) for i in range(segments)])
    for a, b in zip(rings[:-1], rings[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[j], b[i]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap_start and len(rings[0]) > 1:
        bm.faces.new(list(reversed(rings[0])))
    if cap_end and len(rings[-1]) > 1:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def tube(points: Sequence[Sequence[float]], radius: float, sides: int = 6, closed: bool = False) -> bmesh.types.BMesh:
    """Tube swept along a polyline (parallel transport frames), capped unless closed."""
    bm = _new_bm()
    pts = [Vector(p) for p in points]
    count = len(pts)
    tangents = []
    for i in range(count):
        a = pts[(i - 1) % count] if (closed or i > 0) else pts[i]
        b = pts[(i + 1) % count] if (closed or i < count - 1) else pts[i]
        t = b - a
        tangents.append(t.normalized() if t.length > 1e-9 else Vector((0.0, 0.0, 1.0)))
    normal = tangents[0].orthogonal().normalized()
    rings = []
    for i in range(count):
        t = tangents[i]
        normal = (normal - t * normal.dot(t))
        normal = normal.normalized() if normal.length > 1e-9 else t.orthogonal().normalized()
        binormal = t.cross(normal)
        rings.append([bm.verts.new(pts[i] + radius * (math.cos(2.0 * math.pi * k / sides) * normal
                                                      + math.sin(2.0 * math.pi * k / sides) * binormal))
                      for k in range(sides)])
    span = count if closed else count - 1
    for i in range(span):
        a, b = rings[i], rings[(i + 1) % count]
        for k in range(sides):
            j = (k + 1) % sides
            bm.faces.new((a[k], a[j], b[j], b[k]))
    if not closed:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def _strip_uvs(bm: bmesh.types.BMesh, path: Sequence[Vector], sides: int, index: int) -> None:
    """A UV layer (STRIP_UV) that lays a `tube` out as one straight strip, whatever its bends: u = 1 + metres
    along the path, v = `index` + half the way round (0 .. 0.5). A cable is a few millimetres round, less than a
    lightmap texel: unwrapped like everything else it would get no light of its own. The lightmap unwrap
    (`bake.add_lightmap_uvs`) turns the strip into an island a few texels wide and removes the layer."""
    layer = bm.loops.layers.uv.new(STRIP_UV)
    travelled = [0.0]
    for a, b in zip(path[:-1], path[1:]):
        travelled.append(travelled[-1] + (b - a).length)
    bm.verts.index_update()             # `tube` made the vertices ring by ring: index = ring * sides + k
    for face in bm.faces:
        spots = [divmod(loop.vert.index, sides) for loop in face.loops]
        # The face that closes the tube runs from the last side back to the first: its first side is `sides`.
        closing = len({ring for ring, _k in spots}) > 1 and {0, sides - 1} <= {k for _ring, k in spots}
        for loop, (ring, k) in zip(face.loops, spots):
            loop[layer].uv = (1.0 + travelled[ring], index + 0.5 * (sides if closing and k == 0 else k) / sides)


def round_corners(points: Sequence[Sequence[float]], bend: float, steps: int = 4) -> List[Vector]:
    """The polyline with every inner corner replaced by an arc of radius `bend` (a cable does not kink). The arc
    starts and ends on the two legs, at most 45 % of the shorter leg from the corner; straight runs stay straight."""
    pts = [Vector(p) for p in points]
    if bend <= 0.0 or len(pts) < 3:
        return pts
    out: List[Vector] = [pts[0]]
    for before, corner, after in zip(pts[:-2], pts[1:-1], pts[2:]):
        to_before, to_after = before - corner, after - corner
        if to_before.length < 1e-6 or to_after.length < 1e-6:
            out.append(corner)
            continue
        angle = to_before.angle(to_after)
        if angle > math.pi - 0.05 or angle < 0.05:           # straight on, or folded back on itself
            out.append(corner)
            continue
        # A circle of radius `bend` touches both legs `cut` from the corner.
        cut = min(bend / math.tan(angle * 0.5), 0.45 * to_before.length, 0.45 * to_after.length)
        radius = cut * math.tan(angle * 0.5)
        a, b = to_before.normalized(), to_after.normalized()
        centre = corner + (a + b).normalized() * (radius / math.sin(angle * 0.5))
        start, end = corner + a * cut - centre, corner + b * cut - centre
        sweep = start.angle(end)
        axis = start.cross(end)
        if axis.length < 1e-12:
            out.append(corner)
            continue
        for k in range(steps + 1):
            out.append(centre + Matrix.Rotation(sweep * k / steps, 3, axis.normalized()) @ start)
    out.append(pts[-1])
    return out


def prism(outline: Sequence[Tuple[float, float]], width: float, bevel: float = 0.0) -> bmesh.types.BMesh:
    """Outline given in the (Y, Z) plane, extruded along X and centred on X = 0."""
    bm = _new_bm()
    left = [bm.verts.new((-width * 0.5, y, z)) for y, z in outline]
    right = [bm.verts.new((width * 0.5, y, z)) for y, z in outline]
    bm.faces.new(left)
    bm.faces.new(list(reversed(right)))
    for i in range(len(outline)):
        j = (i + 1) % len(outline)
        bm.faces.new((left[j], left[i], right[i], right[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if bevel > 0.0:
        bevel_edges(bm, bm.edges[:], bevel, 2)
    return bm


def ribbon(points: Sequence[Tuple[float, float]], z0: float, z1: float, tile_m: float) -> bmesh.types.BMesh:
    """Upright strip that follows (x, y) points from left to right (+X), facing -Y: a curtain or a banner.

    UVs: u follows the strip, v goes up, one texture tile per `tile_m` metres."""
    bm = _new_bm()
    uv_layer = bm.loops.layers.uv[UV_NAME]
    lower = [bm.verts.new((x, y, z0)) for x, y in points]
    upper = [bm.verts.new((x, y, z1)) for x, y in points]
    travelled = [0.0]
    for (xa, ya), (xb, yb) in zip(points[:-1], points[1:]):
        travelled.append(travelled[-1] + math.hypot(xb - xa, yb - ya))
    for i in range(len(points) - 1):
        face = bm.faces.new((lower[i], lower[i + 1], upper[i + 1], upper[i]))
        coords = ((travelled[i], z0), (travelled[i + 1], z0), (travelled[i + 1], z1), (travelled[i], z1))
        for loop, (u, v) in zip(face.loops, coords):
            loop[uv_layer].uv = (u / tile_m, v / tile_m)
    return bm


def quad(corners: Sequence[Sequence[float]], uvs: Sequence[Sequence[float]]) -> bmesh.types.BMesh:
    """One quad with explicit UVs (corners counter-clockwise seen from the front)."""
    bm = _new_bm()
    uv_layer = bm.loops.layers.uv[UV_NAME]
    face = bm.faces.new([bm.verts.new(c) for c in corners])
    for loop, uv in zip(face.loops, uvs):
        loop[uv_layer].uv = uv
    return bm


# ----------------------------------------------------------------------------------------------
# UV mapping
# ----------------------------------------------------------------------------------------------

def uv_grain(bm: bmesh.types.BMesh, tile_m: float, grain_axis: int, offset: Tuple[float, float] = (0.0, 0.0),
             faces: Optional[Iterable[bmesh.types.BMFace]] = None) -> None:
    """Box mapping in local space, `u` along `grain_axis` (0/1/2), one texture tile per `tile_m` metres."""
    uv_layer = bm.loops.layers.uv[UV_NAME]
    bm.normal_update()
    for face in (bm.faces if faces is None else faces):
        n = face.normal
        dominant = max(range(3), key=lambda a: abs(n[a]))
        plane = [a for a in range(3) if a != dominant]
        if grain_axis in plane:
            u_axis = grain_axis
            v_axis = plane[0] if plane[1] == grain_axis else plane[1]
        else:
            u_axis, v_axis = plane
        for loop in face.loops:
            co = loop.vert.co
            loop[uv_layer].uv = (co[u_axis] / tile_m + offset[0], co[v_axis] / tile_m + offset[1])


def uv_planar(bm: bmesh.types.BMesh, origin: Tuple[float, float], size: Tuple[float, float], rect: Tuple[float, float, float, float],
              axes: Tuple[int, int] = (0, 2), faces: Optional[Iterable[bmesh.types.BMFace]] = None) -> None:
    """Map the local rectangle (`origin`, `size`, on `axes`) onto the UV rectangle `rect` = (u0, v0, u1, v1).

    v0 is the UV at the *top* of the local rectangle (image rows grow downwards)."""
    uv_layer = bm.loops.layers.uv[UV_NAME]
    for face in (bm.faces if faces is None else faces):
        for loop in face.loops:
            co = loop.vert.co
            s = (co[axes[0]] - origin[0]) / size[0]
            t = (co[axes[1]] - origin[1]) / size[1]
            loop[uv_layer].uv = (rect[0] + (rect[2] - rect[0]) * s, rect[3] + (rect[1] - rect[3]) * t)


# ----------------------------------------------------------------------------------------------
# Pieces and groups
# ----------------------------------------------------------------------------------------------

class Kit:
    """Collects pieces per group and joins each group into one object."""

    def __init__(self, seed: int, collection: bpy.types.Collection, materials: Dict[str, bpy.types.Material]):
        self.rng = random.Random(seed)
        self.collection = collection
        self.materials = materials
        self.groups: Dict[str, List[bpy.types.Object]] = {}
        # Thin things that must not run through the room: {name, object, points (world), radius, buried}. The
        # build checks them against every other piece before the groups are joined (`audit.py`).
        self.cables: List[Dict[str, Any]] = []
        self._counter = 0

    def rand_offset(self) -> Tuple[float, float]:
        return (self.rng.random(), self.rng.random())

    def add(self, group: str, bm: bmesh.types.BMesh, matrix: Matrix, material, color: Color = WHITE,
            smooth: bool = True) -> bpy.types.Object:
        """`material` is a name or a list of names (faces pick one through `material_index`)."""
        names = [material] if isinstance(material, str) else list(material)
        for face in bm.faces:
            face.smooth = smooth
        self._counter += 1
        mesh = bpy.data.meshes.new("%s_%04d" % (group, self._counter))
        bm.to_mesh(mesh)
        bm.free()
        attr = mesh.color_attributes.new(COLOR_NAME, "FLOAT_COLOR", "CORNER")
        attr.data.foreach_set("color", list(linear_color(color)) * len(mesh.loops))
        for name in names:
            mesh.materials.append(self.materials[name])
        obj = bpy.data.objects.new(mesh.name, mesh)
        self.collection.objects.link(obj)
        obj.matrix_world = matrix
        self.groups.setdefault(group, []).append(obj)
        return obj

    def wood(self, group: str, size: Sequence[float], matrix: Matrix, material: str = "M_Wood", color: Color = WHITE,
             bevel: float = 0.006, tile_m: float = 1.0, grain_axis: Optional[int] = None) -> bpy.types.Object:
        """A board: box with the grain along its longest side (or `grain_axis`)."""
        bm = box(size[0], size[1], size[2], bevel)
        axis = max(range(3), key=lambda a: size[a]) if grain_axis is None else grain_axis
        uv_grain(bm, tile_m, axis, self.rand_offset())
        return self.add(group, bm, matrix, material, color)

    def fabric(self, group: str, bm: bmesh.types.BMesh, matrix: Matrix, color: Color, tile_m: float = 0.25) -> bpy.types.Object:
        """Upholstery and cloth: the weave texture is box mapped, the colour comes from `color`."""
        uv_grain(bm, tile_m, 0, self.rand_offset())
        return self.add(group, bm, matrix, "M_Fabric", color)

    def paint(self, group: str, bm: bmesh.types.BMesh, matrix: Matrix, color: Color, material: str = "M_Paint") -> bpy.types.Object:
        return self.add(group, bm, matrix, material, color)

    def cable(self, name: str, points: Sequence[Sequence[float]], radius: float, matrix: Matrix, color: Color, group: str = "Detail",
              material: str = "M_Paint", sides: int = 6, bend: float = 0.0, buried: Tuple[float, float] = (0.0, 0.0)) -> bpy.types.Object:
        """A cable along `points` (in `matrix`'s frame), its corners rounded with radius `bend`. It is remembered
        for the clip check: only its first `buried[0]` and last `buried[1]` metres may run inside something (where
        it enters its device or its plug)."""
        path = round_corners(points, bend)
        bm = tube(path, radius, sides)
        _strip_uvs(bm, path, sides, len(self.cables))
        obj = self.add(group, bm, matrix, material, color)
        self.cables.append({"name": name, "object": obj, "points": [matrix @ p for p in path], "radius": radius, "buried": buried})
        return obj

    def join(self, name_prefix: str = "Room_") -> Dict[str, bpy.types.Object]:
        """Join every group into one object named `<prefix><Group>`, apply transforms and weighted normals."""
        result: Dict[str, bpy.types.Object] = {}
        view_layer = bpy.context.view_layer
        for group, objects in self.groups.items():
            bpy.ops.object.select_all(action="DESELECT")
            for obj in objects:
                obj.select_set(True)
            view_layer.objects.active = objects[0]
            if len(objects) > 1:
                bpy.ops.object.join()
            joined = view_layer.objects.active
            joined.name = name_prefix + group
            joined.data.name = joined.name
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            modifier = joined.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
            modifier.mode = "FACE_AREA"
            modifier.weight = 60
            modifier.keep_sharp = False
            bpy.ops.object.modifier_apply(modifier=modifier.name)
            joined.data.uv_layers[UV_NAME].active_render = True
            result[group] = joined
        self.groups = {}
        return result
