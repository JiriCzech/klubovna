"""Shared builders for things that sit on the head.

`build_head_shell` wraps a closed 100 % quad shell around the canonical head between a rim line and the crown
(full hairstyles, beanie); below `hang_z` it hangs straight down instead (a bob). `build_head_band` lays an open
band around the back of the head (hair on the sides only). `add_tube` / `add_ring_tube` sweep quad tubes
(glasses frames), `add_tapered_tube` one with a radius per point (a ponytail), `add_blob` a rounded lump (a bun).

Everything is built on the canonical hero head. Other head shapes come from the proportion morph, which
deforms these meshes together with the skin (`morph.py`, role 'head').
"""

import math
from dataclasses import dataclass
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import bmesh
from mathutils import Vector

from ..base_body import _bridge_rings, _spherify_square
from ..face_features import HeadSurface


@dataclass
class ShellPoint:
    """Where a shell vertex sits: enough for style callbacks to shape thickness and materials."""

    phi_deg: float      # signed angle around the head: 0 = back (+Y), +/-90 = sides, +/-180 = front (-Y)
    u: float            # 0 at the rim .. 1 at the crown apex
    dz: float           # metres above the rim (band part only; grows past the band height on the dome)
    elev_deg: float     # 0 on the band, up to 90 at the apex

    @property
    def cos_front(self) -> float:
        """+1 straight ahead, 0 at the ears, -1 at the back."""
        return -math.cos(math.radians(self.phi_deg))


def _perimeter(n_cap: int) -> Tuple[List[Tuple[int, int]], List[float]]:
    """Grid perimeter of an n x n spherified square and the azimuth of each perimeter vertex."""
    coords: List[Tuple[int, int]] = (
        [(iu, 0) for iu in range(n_cap)]
        + [(n_cap, iv) for iv in range(n_cap)]
        + [(iu, n_cap) for iu in range(n_cap, 0, -1)]
        + [(0, iv) for iv in range(n_cap, 0, -1)]
    )
    angles = []
    for iu, iv in coords:
        su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
        angles.append(math.atan2(sv, su))
    return coords, angles


def build_head_shell(
    bm: bmesh.types.BMesh,
    surf: HeadSurface,
    rim_z: Callable[[float], float],
    thickness: Callable[[ShellPoint], float],
    material: Optional[Callable[[ShellPoint], int]] = None,
    z_split: float = 1.500,
    rim_levels: Sequence[float] = (),
    n_band: int = 4,
    n_dome: int = 4,
    n_cap: int = 12,
    cap_elev_deg: float = 56.0,
    bury: float = 0.004,
    hang_z: Optional[Callable[[float], float]] = None,
) -> None:
    """Add a closed shell that hugs the head from the rim line up over the crown.

    rim_z(abs_phi_deg)  : height of the lower edge around the head (0 = back .. 180 = front)
    thickness(point)    : metres above the skin
    material(point)     : material slot per face (sampled at the face's lower ring)
    z_split             : height where the horizontal band hands over to the dome; above every rim height
    rim_levels          : extra rings at fixed heights above the rim (crisp cuff / fringe edges)
    hang_z(abs_phi_deg) : below this height the shell hangs straight down from the skin point at that height
                          (a curtain off the jaw and neck), unless the skin there stands further out
    Rings share the 4 * n_cap azimuths of the top grid cap, so the whole shell is quads.
    """
    coords, angles = _perimeter(n_cap)
    n_ring = len(angles)
    centre = Vector((0.0, 0.0, z_split))

    def _skin(origin: Vector, direction: Vector) -> Tuple[Vector, Vector]:
        loc, nrm, _idx, _dist = surf.bvh.ray_cast(origin, direction)
        if loc is None:
            raise ValueError(f"head shell: ray from {tuple(origin)} missed the head")
        return loc, nrm

    def _phi(ang: float) -> float:
        return math.degrees(math.atan2(math.cos(ang), math.sin(ang)))

    outer_rings: List[List[bmesh.types.BMVert]] = []
    inner_rings: List[List[bmesh.types.BMVert]] = []
    ring_points: List[List[ShellPoint]] = []

    def _add(points: List[Tuple[Vector, Vector, ShellPoint, float]]) -> None:
        out_ring, in_ring, pts = [], [], []
        for loc, nrm, sp, flatten in points:
            out_dir = Vector((nrm.x, nrm.y, nrm.z * flatten)).normalized()
            out_ring.append(bm.verts.new(loc + out_dir * max(0.0005, thickness(sp))))
            in_ring.append(bm.verts.new(loc - out_dir * bury))
            pts.append(sp)
        outer_rings.append(out_ring)
        inner_rings.append(in_ring)
        ring_points.append(pts)

    # Band: horizontal rays, from the rim up to z_split.
    band_fracs = [k / n_band for k in range(1, n_band + 1)]
    n_rows = 1 + len(rim_levels) + n_band
    for row in range(n_rows):
        pts = []
        for ang in angles:
            dx, dy = math.cos(ang), math.sin(ang)
            phi = _phi(ang)
            z0 = rim_z(abs(phi))
            if z0 >= z_split - 0.004:
                raise ValueError(f"head shell: rim {z0:.3f} at phi {phi:.0f} reaches z_split {z_split:.3f}")
            top_fixed = z0 + (rim_levels[-1] if rim_levels else 0.0)
            if row == 0:
                z = z0
            elif row <= len(rim_levels):
                z = min(z0 + rim_levels[row - 1], z_split - 0.004)
            else:
                start = min(top_fixed, z_split - 0.004)
                z = start + (z_split - start) * band_fracs[row - 1 - len(rim_levels)]
            hang = hang_z(abs(phi)) if hang_z is not None else None
            if hang is not None and z < hang:
                loc, nrm = _skin(Vector((dx * 0.45, dy * 0.45, hang)), Vector((-dx, -dy, 0.0)))
                level = surf.bvh.ray_cast(Vector((dx * 0.45, dy * 0.45, z)), Vector((-dx, -dy, 0.0)))
                if level[0] is not None and level[0].xy.length > loc.xy.length:
                    loc, nrm = level[0], level[1]
                else:
                    flat = Vector((nrm.x, nrm.y, 0.0))
                    nrm = flat.normalized() if flat.length > 1e-6 else Vector((dx, dy, 0.0))
                    loc = Vector((loc.x, loc.y, z))
            else:
                loc, nrm = _skin(Vector((dx * 0.45, dy * 0.45, z)), Vector((-dx, -dy, 0.0)))
            frac = (z - z0) / (z_split - z0)
            sp = ShellPoint(phi_deg=phi, u=0.45 * frac, dz=z - z0, elev_deg=0.0)
            pts.append((loc, nrm, sp, 0.35 + 0.65 * frac))
        _add(pts)

    # Dome: radial rays from the head axis at z_split.
    def _dome_point(ang: float, elev_deg: float) -> Tuple[Vector, Vector, ShellPoint, float]:
        el = math.radians(elev_deg)
        d = Vector((math.cos(ang) * math.cos(el), math.sin(ang) * math.cos(el), math.sin(el)))
        loc, nrm = _skin(centre + d * 0.45, -d)
        phi = _phi(ang)
        sp = ShellPoint(
            phi_deg=phi, u=0.45 + 0.55 * (elev_deg / 90.0), dz=loc.z - rim_z(abs(phi)), elev_deg=elev_deg
        )
        return loc, nrm, sp, 1.0

    for j in range(1, n_dome + 1):
        _add([_dome_point(ang, cap_elev_deg * j / n_dome) for ang in angles])

    for a, b in zip(range(len(outer_rings) - 1), range(1, len(outer_rings))):
        for i in range(n_ring):
            j = (i + 1) % n_ring
            mat = material(ring_points[a][i]) if material else 0
            f = bm.faces.new((outer_rings[a][i], outer_rings[a][j], outer_rings[b][j], outer_rings[b][i]))
            f.material_index = mat
        _bridge_rings(bm, inner_rings[b], inner_rings[a], mat_index=0)
    _bridge_rings(bm, inner_rings[0], outer_rings[0], mat_index=material(ring_points[0][0]) if material else 0)

    # Top cap: n_cap x n_cap grid whose perimeter is the last dome ring.
    outer_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    inner_grid: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    grid_mat = 0
    for idx, key in enumerate(coords):
        outer_grid[key] = outer_rings[-1][idx]
        inner_grid[key] = inner_rings[-1][idx]
    for iu in range(1, n_cap):
        for iv in range(1, n_cap):
            su, sv = _spherify_square(-1.0 + 2.0 * iu / n_cap, -1.0 + 2.0 * iv / n_cap)
            rho = math.hypot(su, sv)
            loc, nrm, sp, _flat = _dome_point(math.atan2(sv, su), 90.0 - rho * (90.0 - cap_elev_deg))
            outer_grid[(iu, iv)] = bm.verts.new(loc + nrm * max(0.0005, thickness(sp)))
            inner_grid[(iu, iv)] = bm.verts.new(loc - nrm * bury)
            if material and iu == n_cap // 2 and iv == n_cap // 2:
                grid_mat = material(sp)
    for iu in range(n_cap):
        for iv in range(n_cap):
            f = bm.faces.new((
                outer_grid[(iu, iv)], outer_grid[(iu + 1, iv)], outer_grid[(iu + 1, iv + 1)], outer_grid[(iu, iv + 1)]
            ))
            f.material_index = grid_mat
            bm.faces.new((
                inner_grid[(iu, iv + 1)], inner_grid[(iu + 1, iv + 1)], inner_grid[(iu + 1, iv)], inner_grid[(iu, iv)]
            ))


def build_head_band(
    bm: bmesh.types.BMesh,
    surf: HeadSurface,
    phi_max: float,
    rim_lo: Callable[[float], float],
    rim_hi: Callable[[float], float],
    thickness: Callable[[float, float], float],
    n_cols: int = 44,
    n_rows: int = 5,
    bury: float = 0.004,
    rows: Optional[Sequence[float]] = None,
) -> None:
    """Add an open quad band on the head between two lines, from -phi_max round the back (phi 0) to +phi_max.

    rim_lo / rim_hi(abs_phi_deg) : lower and upper edge heights
    thickness(phi_deg, t)       : metres above the skin, t = 0 at the lower edge .. 1 at the upper edge
    rows                        : t of every row (0 .. 1, rising); default `n_rows` even steps. Rows close to the
                                  edges keep a thin band's edges out of the skin after the subdivision.
    The band is closed: outer and buried inner surface, lower and upper border, and a wall at each end.
    """
    ts = list(rows) if rows is not None else [ir / n_rows for ir in range(n_rows + 1)]
    if ts[0] != 0.0 or ts[-1] != 1.0 or any(b <= a for a, b in zip(ts, ts[1:])):
        raise ValueError(f"head band: rows must rise from 0 to 1, got {ts}")
    n_rows = len(ts) - 1
    outer: List[List[bmesh.types.BMVert]] = []
    inner: List[List[bmesh.types.BMVert]] = []
    for ic in range(n_cols + 1):
        phi = -phi_max + 2.0 * phi_max * ic / n_cols
        a = math.radians(phi)
        d = Vector((math.sin(a), math.cos(a), 0.0))
        lo, hi = rim_lo(abs(phi)), rim_hi(abs(phi))
        if hi <= lo:
            raise ValueError(f"head band: upper edge {hi:.3f} not above lower edge {lo:.3f} at phi {phi:.0f}")
        col_out, col_in = [], []
        for t in ts:
            z = lo + (hi - lo) * t
            loc, nrm, _idx, _dist = surf.bvh.ray_cast(Vector((d.x * 0.45, d.y * 0.45, z)), -d)
            if loc is None:
                raise ValueError(f"head band: ray at phi {phi:.0f}, z {z:.3f} missed the head")
            out_dir = Vector((nrm.x, nrm.y, nrm.z * 0.6)).normalized()
            col_out.append(bm.verts.new(loc + out_dir * max(0.0005, thickness(phi, t))))
            col_in.append(bm.verts.new(loc - out_dir * bury))
        outer.append(col_out)
        inner.append(col_in)
    for ic in range(n_cols):
        for ir in range(n_rows):
            bm.faces.new((outer[ic][ir], outer[ic + 1][ir], outer[ic + 1][ir + 1], outer[ic][ir + 1]))
            bm.faces.new((inner[ic][ir + 1], inner[ic + 1][ir + 1], inner[ic + 1][ir], inner[ic][ir]))
        bm.faces.new((inner[ic][0], inner[ic + 1][0], outer[ic + 1][0], outer[ic][0]))
        bm.faces.new((outer[ic][n_rows], outer[ic + 1][n_rows], inner[ic + 1][n_rows], inner[ic][n_rows]))
    for ir in range(n_rows):
        bm.faces.new((outer[0][ir], outer[0][ir + 1], inner[0][ir + 1], inner[0][ir]))
        bm.faces.new((inner[n_cols][ir], inner[n_cols][ir + 1], outer[n_cols][ir + 1], outer[n_cols][ir]))


def add_blob(
    bm: bmesh.types.BMesh, centre: Vector, radii: Tuple[float, float, float], mat_index: int = 0
) -> None:
    """Rounded lump: a cube cut once on every edge, pushed onto an ellipsoid (24 quads; SubD rounds it)."""
    first = len(bm.verts)                       # bmesh appends new vertices; wrappers are no stable set members
    made = bmesh.ops.create_cube(bm, size=2.0)
    cube_edges = list({e for v in made["verts"] for e in v.link_edges})
    bmesh.ops.subdivide_edges(bm, edges=cube_edges, cuts=1, use_grid_fill=True)
    bm.verts.ensure_lookup_table()
    new_verts = [bm.verts[i] for i in range(first, len(bm.verts))]
    for v in new_verts:
        n = v.co.normalized()
        v.co = centre + Vector((n.x * radii[0], n.y * radii[1], n.z * radii[2]))
    new_faces = {f for v in new_verts for f in v.link_faces}
    if any(len(f.verts) != 4 for f in new_faces) or len(new_faces) != 24:
        raise ValueError(f"add_blob: expected 24 quads, got {len(new_faces)}")
    for f in new_faces:
        f.material_index = mat_index


# ---------------------------------------------------------------------------------------------------------------
# Tubes
# ---------------------------------------------------------------------------------------------------------------

def _section(
    bm: bmesh.types.BMesh, centre: Vector, axis_a: Vector, axis_b: Vector, radius_a: float, radius_b: float, sides: int
) -> List[bmesh.types.BMVert]:
    ring = []
    for k in range(sides):
        t = 2.0 * math.pi * k / sides
        ring.append(bm.verts.new(centre + axis_a * (math.cos(t) * radius_a) + axis_b * (math.sin(t) * radius_b)))
    return ring


def _cap_section(bm: bmesh.types.BMesh, ring: Sequence[bmesh.types.BMVert], mat_index: int) -> None:
    """Close an 8-vertex section with four quads around a centre vertex."""
    assert len(ring) == 8, "tube caps need 8-sided sections"
    centre = bm.verts.new(sum((v.co for v in ring), Vector()) / len(ring))
    for k in range(0, 8, 2):
        f = bm.faces.new((centre, ring[k], ring[k + 1], ring[(k + 2) % 8]))
        f.material_index = mat_index


def add_tube(
    bm: bmesh.types.BMesh,
    points: Sequence[Vector],
    radius: float,
    up_hint: Vector,
    mat_index: int = 0,
    flat: float = 1.0,
) -> None:
    """Open 8-sided quad tube along a polyline, capped at both ends. `flat` < 1 flattens it along `up_hint`."""
    rings = []
    normal = up_hint.normalized()
    for i, p in enumerate(points):
        nxt = points[min(i + 1, len(points) - 1)]
        prv = points[max(i - 1, 0)]
        tangent = (nxt - prv).normalized()
        normal = (normal - tangent * normal.dot(tangent)).normalized()
        side = tangent.cross(normal).normalized()
        rings.append(_section(bm, p, side, normal, radius, radius * flat, 8))
    for a, b in zip(rings[:-1], rings[1:]):
        _bridge_rings(bm, a, b, mat_index=mat_index)
    _cap_section(bm, rings[0], mat_index)
    _cap_section(bm, rings[-1], mat_index)


def add_tapered_tube(
    bm: bmesh.types.BMesh,
    points: Sequence[Vector],
    radii: Sequence[float],
    up_hint: Vector,
    mat_index: int = 0,
    flat: float = 1.0,
) -> None:
    """Like `add_tube`, with its own radius at every point (capped at both ends)."""
    assert len(points) == len(radii) >= 2
    rings = []
    normal = up_hint.normalized()
    for i, p in enumerate(points):
        nxt = points[min(i + 1, len(points) - 1)]
        prv = points[max(i - 1, 0)]
        tangent = (nxt - prv).normalized()
        normal = (normal - tangent * normal.dot(tangent)).normalized()
        side = tangent.cross(normal).normalized()
        rings.append(_section(bm, p, side, normal, radii[i], radii[i] * flat, 8))
    for a, b in zip(rings[:-1], rings[1:]):
        _bridge_rings(bm, a, b, mat_index=mat_index)
    _cap_section(bm, rings[0], mat_index)
    _cap_section(bm, rings[-1], mat_index)


def add_ring_tube(
    bm: bmesh.types.BMesh,
    centre: Vector,
    axis_u: Vector,
    axis_v: Vector,
    radius_u: float,
    radius_v: float,
    tube_radius: float,
    squareness: float = 0.0,
    segments: int = 24,
    mat_index: int = 0,
) -> List[Vector]:
    """Closed quad tube around an ellipse (`squareness` > 0 pushes it towards a rounded rectangle).

    Returns the centre-line points, so callers can attach bridges and temples to exact rim positions.
    """
    normal = axis_u.cross(axis_v).normalized()
    power = 1.0 / (1.0 + squareness)      # superellipse: 1 = ellipse, below 1 = rounded rectangle
    line: List[Vector] = []
    rings = []
    for k in range(segments):
        t = 2.0 * math.pi * k / segments
        cu, cv = math.cos(t), math.sin(t)
        pu = math.copysign(abs(cu) ** power, cu) * radius_u
        pv = math.copysign(abs(cv) ** power, cv) * radius_v
        p = centre + axis_u * pu + axis_v * pv
        line.append(p)
    for k in range(segments):
        tangent = (line[(k + 1) % segments] - line[k - 1]).normalized()
        outward = tangent.cross(normal).normalized()
        rings.append(_section(bm, line[k], outward, normal, tube_radius, tube_radius, 8))
    for k in range(segments):
        _bridge_rings(bm, rings[k], rings[(k + 1) % segments], mat_index=mat_index)
    return line
