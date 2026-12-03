"""Shared builders for things that sit on the head.

`build_head_shell` wraps a closed 100 % quad shell around the canonical head between a rim line and the crown
(full hairstyles, beanie). `add_tube` / `add_ring_tube` sweep quad tubes (glasses frames).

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
) -> None:
    """Add a closed shell that hugs the head from the rim line up over the crown.

    rim_z(abs_phi_deg)  : height of the lower edge around the head (0 = back .. 180 = front)
    thickness(point)    : metres above the skin
    material(point)     : material slot per face (sampled at the face's lower ring)
    z_split             : height where the horizontal band hands over to the dome; above every rim height
    rim_levels          : extra rings at fixed heights above the rim (crisp cuff / fringe edges)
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
