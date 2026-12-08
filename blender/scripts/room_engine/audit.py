"""Clip check of the room build: does a cable, or a loose part in one of its poses, run through something?

Run before `Kit.join()`, while every piece is still an object of its own. Two kinds of piece:

  * a closed solid (a box, a cylinder, a tube, a lathe with both ends on its axis): a point is inside when a ray
    from it leaves the solid once more than it enters it (counted with the face normals, so a piece made of
    several solids that overlap is still one solid);
  * an open sheet (a wall, the floor, a screen): a point is behind it when it lies within BEHIND of the sheet on
    the side its normals point away from.

    clips = audit.cable_clips(kit)                      # every `Kit.cable`
    clips += audit.pose_clips(kit, name, objects, matrix)   # loose parts in a pose (a plug on the floor, a drawer)

Each clip is a dict: what clips into which piece, how deep (mm), over what length and where.
"""

from typing import Any, Dict, List, Optional, Sequence, Tuple

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

from .meshkit import Kit

# A cable may sink this far into a surface before it counts (it lies on the floor, it touches its plug).
TOLERANCE = 0.0005
# Distance between the points checked along a cable, and along the edges of a loose part.
STEP = 0.003
# Pieces that are not in the room, or that the game moves (each in its own space).
SKIP_PREFIXES = ("Prop_", "Exterior")
# How far behind an open sheet a point still counts as having gone through it.
BEHIND = 0.012
# Rays for the inside test: three directions that are parallel to no face of the room, two of three decide.
_RAYS = (Vector((0.371, 0.557, 0.743)).normalized(), Vector((-0.629, 0.311, -0.713)).normalized(),
         Vector((0.127, -0.881, 0.455)).normalized())
_RAY_STEP = 2e-5


class _Obstacle:
    def __init__(self, group: str, obj: bpy.types.Object, matrix: Optional[Matrix] = None):
        world = matrix if matrix is not None else obj.matrix_world
        verts = [world @ v.co for v in obj.data.vertices]
        self.group = group
        self.name = obj.name
        self.low = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
        self.high = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
        self.tree = BVHTree.FromPolygons(verts, [tuple(p.vertices) for p in obj.data.polygons])
        uses: Dict[Tuple[int, int], int] = {}
        for poly in obj.data.polygons:
            for key in poly.edge_keys:
                uses[key] = uses.get(key, 0) + 1
        self.closed = bool(uses) and all(count == 2 for count in uses.values())

    def near(self, low: Vector, high: Vector, margin: float) -> bool:
        return all(self.low[a] - margin <= high[a] and self.high[a] + margin >= low[a] for a in range(3))

    def _around(self, point: Vector, margin: float) -> bool:
        return all(self.low[a] - margin <= point[a] <= self.high[a] + margin for a in range(3))

    def contains(self, point: Vector) -> bool:
        """Closed solids only: is the point inside?"""
        if not self._around(point, 0.0):
            return False
        votes = 0
        for ray in _RAYS:
            winding, origin, last = 0, point, -1
            for _ in range(96):
                location, normal, index, _distance = self.tree.ray_cast(origin, ray)
                if location is None:
                    break
                if index != last or (location - origin).length > 4.0 * _RAY_STEP:
                    winding += 1 if normal.dot(ray) > 0.0 else -1
                last = index
                origin = location + ray * _RAY_STEP
            votes += 1 if winding != 0 else 0
        return votes >= 2

    def depth(self, point: Vector, radius: float) -> float:
        """How deep a ball of `radius` at `point` reaches into this piece (<= 0: it does not touch it)."""
        if self.closed:
            if self.contains(point):
                _location, _normal, _index, distance = self.tree.find_nearest(point)
                return radius + distance
            if radius <= 0.0 or not self._around(point, radius):
                return -1.0
            location, _normal, _index, distance = self.tree.find_nearest(point, radius)
            return radius - distance if location is not None else -1.0
        if not self._around(point, radius + BEHIND):
            return -1.0
        location, _normal, _index, distance = self.tree.find_nearest(point, radius + BEHIND)
        if location is None:
            return -1.0
        # On an edge the nearest face is a matter of chance: behind means behind every face that near.
        faces = self.tree.find_nearest_range(point, distance + 1e-4)
        behind = bool(faces) and all((point - at).dot(normal) < -1e-6 for at, normal, _i, _d in faces)
        return radius + distance if behind else radius - distance

    def describe(self) -> str:
        size = self.high - self.low
        centre = (self.high + self.low) * 0.5
        return "%s piece %.2f x %.2f x %.2f m at (%.2f, %.2f, %.2f)" % (self.group, size.x, size.y, size.z, centre.x, centre.y, centre.z)


def _obstacles(kit: Kit, skip: Sequence[bpy.types.Object]) -> List[_Obstacle]:
    skipped = {obj.name for obj in skip}
    out: List[_Obstacle] = []
    for group, objects in kit.groups.items():
        if group.startswith(SKIP_PREFIXES):
            continue
        for obj in objects:
            if obj.name not in skipped and len(obj.data.polygons) > 0:
                out.append(_Obstacle(group, obj))
    return out


def _samples(points: Sequence[Vector], buried: Tuple[float, float]) -> List[Vector]:
    """Points every STEP along the polyline, leaving out the buried start and end."""
    lengths = [(b - a).length for a, b in zip(points[:-1], points[1:])]
    total = sum(lengths)
    out: List[Vector] = []
    travelled = 0.0
    for a, b, length in zip(points[:-1], points[1:], lengths):
        count = max(int(length / STEP), 1)
        for k in range(count + 1):
            at = travelled + length * k / count
            if buried[0] <= at <= total - buried[1]:
                out.append(a.lerp(b, k / count))
        travelled += length
    return out


def _edge_samples(obj: bpy.types.Object, matrix: Matrix) -> List[Vector]:
    """A loose part's corners and points every STEP along its edges, placed by `matrix` (the piece keeps its own
    place inside the part)."""
    world = matrix @ obj.matrix_world
    verts = [world @ v.co for v in obj.data.vertices]
    out = list(verts)
    for edge in obj.data.edges:
        a, b = verts[edge.vertices[0]], verts[edge.vertices[1]]
        count = int((b - a).length / STEP)
        out += [a.lerp(b, k / (count + 1)) for k in range(1, count + 1)]
    return out


def _report(name: str, hits: Dict[str, Dict[str, Any]]) -> List[Dict[str, Any]]:
    return [{"what": name, "into": into, "depth_mm": round(hit["depth"] * 1000.0, 1), "length_m": round(hit["count"] * STEP, 3),
             "at": [round(c, 3) for c in hit["at"]]} for into, hit in sorted(hits.items())]


def _check(points: Sequence[Vector], radius: float, obstacles: Sequence[_Obstacle]) -> Dict[str, Dict[str, Any]]:
    if not points:
        return {}
    low = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
    high = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
    hits: Dict[str, Dict[str, Any]] = {}
    for obstacle in obstacles:
        if not obstacle.near(low, high, radius + BEHIND):
            continue
        for point in points:
            depth = obstacle.depth(point, radius)
            if depth <= TOLERANCE:
                continue
            hit = hits.setdefault(obstacle.describe(), {"depth": 0.0, "count": 0, "at": point})
            hit["count"] += 1
            if depth > hit["depth"]:
                hit["depth"], hit["at"] = depth, point
    return hits


def cable_clips(kit: Kit, extra: Optional[Sequence[Dict[str, Any]]] = None) -> List[Dict[str, Any]]:
    """Every cable of the kit (and of `extra`: {name, points (world), radius}) against every other piece of the
    room. Cables are not checked against each other."""
    obstacles = _obstacles(kit, [cable["object"] for cable in kit.cables])
    clips: List[Dict[str, Any]] = []
    for cable in list(kit.cables) + list(extra or []):
        points = _samples([Vector(p) for p in cable["points"]], cable.get("buried", (0.0, 0.0)))
        clips += _report(cable["name"], _check(points, cable["radius"], obstacles))
    return clips


def pose_clips(kit: Kit, name: str, objects: Sequence[bpy.types.Object], matrix: Matrix,
               obstacles: Optional[Sequence[_Obstacle]] = None) -> List[Dict[str, Any]]:
    """Loose parts (prop meshes built around their own origin) placed by `matrix`: their corners and edges
    against the room."""
    if obstacles is None:
        obstacles = _obstacles(kit, [cable["object"] for cable in kit.cables])
    points: List[Vector] = []
    for obj in objects:
        points += _edge_samples(obj, matrix)
    return _report(name, _check(points, 0.0, obstacles))


def content_clips(name: str, objects: Sequence[bpy.types.Object], deeper_than: float) -> List[Dict[str, Any]]:
    """The pieces of one loose part against each other (what lies in a drawer): a piece that reaches more than
    `deeper_than` into another one. Soft things lying on each other stay under it; a cable through a pile of
    magazines does not."""
    solids = [_Obstacle(name, obj) for obj in objects if len(obj.data.polygons) > 0]
    clips: List[Dict[str, Any]] = []
    for index, obj in enumerate(objects):
        points = _edge_samples(obj, Matrix.Identity(4))
        others = [solid for solid in solids if solid.name != obj.name]
        hits = {into: hit for into, hit in _check(points, 0.0, others).items() if hit["depth"] > deeper_than}
        clips += _report("%s piece %d" % (name, index), hits)
    return clips


def room_clips(kit: Kit, devices: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Everything the build checks: the cables, each plug's cable from the floor to the plug (in its socket and
    lying on the floor), each plug lying on the floor and each drawer shut and pulled out (`devices` is what
    `props.build_devices` returned)."""
    # The plug's own end of the cable is inside the plug's grip, which is a prop: nothing to bury.
    risers = [{"name": "cable to the %s plug %s" % (socket["id"], where), "radius": socket["riser_radius"],
               "points": [socket["floor"], socket[key]]}
              for socket in devices["sockets"] for where, key in (("in its socket", "cable_in"), ("on the floor", "cable_out"))]
    clips = cable_clips(kit, risers)
    obstacles = _obstacles(kit, [cable["object"] for cable in kit.cables])
    poses = {device["id"]: device for device in devices["devices"]}
    for socket in devices["sockets"]:
        clips += pose_clips(kit, "plug of %s on the floor" % socket["id"], kit.groups.get("Prop_Plug", []),
                            poses[socket["plug"]]["states"]["out"], obstacles)
    for device in devices["devices"]:
        if not device["id"].startswith("drawer_"):
            continue
        parts = kit.groups.get(device["mesh"].replace("Room_", "", 1), [])
        for state, matrix in device["states"].items():
            clips += pose_clips(kit, "%s %s" % (device["id"], state), parts, matrix, obstacles)
    return clips
