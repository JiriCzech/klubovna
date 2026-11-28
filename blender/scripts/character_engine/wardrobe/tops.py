"""Modular grey hoodie (`hoodie_basic`): relaxed body/sleeves, sculpted 2-fold rear hood, flush kangaroo pocket, drawstrings."""

import math
from typing import Dict, List, Set, Tuple
import bpy
import bmesh
from mathutils import Vector

from ..config import CharacterSpec, OutfitSpec
from ..base_body import (
    _bridge_rings,
    _build_grid_box,
    _extrude_quad_patch,
    _finalize_quad_object,
    _get_or_create_collection,
    _rotate_around_axis,
    _spherify_square,
)


def _build_hoodie_body_and_sleeves(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build unified 100% quad hoodie torso + ribbed waist hem + sleeves + ribbed wrist cuffs."""
    bm = bmesh.new()
    nx, ny, nz = 6, 6, 10
    verts_map, faces_map = _build_grid_box(bm, nx, ny, nz)

    z_levels = [
        0.720,  # iz=0: bottom edge of ribbed waistband
        0.745,  # iz=1: mid ribbed waistband
        0.768,  # iz=2: top of ribbed waistband
        0.774,  # iz=3: crisp waist-rib seam groove
        0.812,  # iz=4: cozy puffed lower belly blouson
        0.908,  # iz=5: mid belly / chest
        1.015,  # iz=6: armpit base (safely below Char_Body armpit 1.035)
        1.070,  # iz=7: lower chest / deltoid
        1.120,  # iz=8: mid shoulder
        1.160,  # iz=9: upper shoulder slope
        1.192,  # iz=10: neck collar base
    ]
    rx_levels = [
        0.182,
        0.187,
        0.186,
        0.181,
        0.196,
        0.196,
        0.197,
        0.206,
        0.205,
        0.182,
        0.116,
    ]
    ry_front_levels = [
        0.140,
        0.146,
        0.145,
        0.140,
        0.160,  # Cozy rounded front belly matching side profile!
        0.160,
        0.149,
        0.141,
        0.129,
        0.112,
        0.095,
    ]
    ry_back_levels = [
        0.134,
        0.139,
        0.138,
        0.134,
        0.145,
        0.146,
        0.143,
        0.139,
        0.131,
        0.116,
        0.100,
    ]

    for (ix, iy, iz), v in verts_map.items():
        u = -1.0 + 2.0 * (ix / nx)
        vv = -1.0 + 2.0 * (iy / ny)
        sx, sy = _spherify_square(u, vv)
        z = z_levels[iz]
        rx = rx_levels[iz]
        ry = ry_front_levels[iz] if sy < 0.0 else ry_back_levels[iz]

        if iz == 0 and (0 < ix < nx and 0 < iy < ny):
            z += 0.012

        v.co = Vector((sx * rx, sy * ry, z))

    # Recessed collar opening at top center 4x4 patch
    collar_patch = [faces_map[("+Z", ix, iy)] for ix in range(1, 5) for iy in range(1, 5)]
    collar_verts: Set[bmesh.types.BMVert] = set()
    for f in collar_patch:
        collar_verts.update(f.verts)
    for v in collar_verts:
        dx, dy = v.co.x, v.co.y - 0.010
        rn = math.hypot(dx / 0.098, dy / 0.092)
        if rn > 0.60:
            v.co.x = dx / rn
            v.co.y = 0.010 + dy / rn
            v.co.z = 1.190

    def _collar_inward(co: Vector) -> Vector:
        return Vector((co.x * 0.80, 0.012 + (co.y - 0.012) * 0.80, 1.178))

    _extrude_quad_patch(bm, collar_patch, _collar_inward, cap_mat_index=0, wall_mat_index=0)

    # Sleeves + Ribbed Wrist Cuffs
    ang_rad = math.radians(char_spec.arm_angle_deg)
    total_arm_len = char_spec.upper_arm_length + char_spec.forearm_length

    for side_tag, side_sign in (("+X", 1.0), ("-X", -1.0)):
        arm_patch = [faces_map[(side_tag, iy, iz)] for iy in range(1, 5) for iz in range(6, 10)]
        for af in arm_patch:
            bm.faces.remove(af)

        ix_side = nx if side_sign > 0 else 0
        dorsal_8: List[bmesh.types.BMVert] = [
            verts_map[(ix_side, 1, 8)],
            verts_map[(ix_side, 1, 9)],
            verts_map[(ix_side, 1, 10)],
            verts_map[(ix_side, 2, 10)],
            verts_map[(ix_side, 3, 10)],
            verts_map[(ix_side, 4, 10)],
            verts_map[(ix_side, 5, 10)],
            verts_map[(ix_side, 5, 9)],
        ]
        palmar_8: List[bmesh.types.BMVert] = [
            verts_map[(ix_side, 5, 8)],
            verts_map[(ix_side, 5, 7)],
            verts_map[(ix_side, 5, 6)],
            verts_map[(ix_side, 4, 6)],
            verts_map[(ix_side, 3, 6)],
            verts_map[(ix_side, 2, 6)],
            verts_map[(ix_side, 1, 6)],
            verts_map[(ix_side, 1, 7)],
        ]
        sleeve_ring0 = dorsal_8 + palmar_8

        def _bridge_sleeve(r_a: List[bmesh.types.BMVert], r_b: List[bmesh.types.BMVert]) -> None:
            if side_sign > 0:
                _bridge_rings(bm, r_a, r_b, mat_index=0)
            else:
                _bridge_rings(bm, list(reversed(r_a)), list(reversed(r_b)), mat_index=0)

        arm_dir = Vector((side_sign * math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
        base_dorsal_dir = Vector((side_sign * math.cos(ang_rad), 0.0, math.sin(ang_rad))).normalized()
        base_pinky_dir = Vector((0.0, 1.0, 0.0))
        max_pron_rad = math.radians(char_spec.wrist_pronation_deg) * (-side_sign)

        sh_origin = Vector((side_sign * (char_spec.shoulder_half_width - 0.010), 0.006, char_spec.shoulder_z - 0.020))

        ring_thetas: List[float] = [math.radians(168.75 - k * 22.5) for k in range(8)] + [
            math.radians(-11.25 - k * 22.5) for k in range(8)
        ]

        sleeve_stations = [
            (0.032, 0.082, 0.084, 0.004, 0.0, 0.00),
            (0.105, 0.078, 0.079, 0.008, 0.0, 0.08),
            (char_spec.upper_arm_length, 0.075, 0.077, 0.014, 3.0, 0.30),
            (char_spec.upper_arm_length + 0.060, 0.074, 0.072, 0.005, 5.0, 0.60),
            (total_arm_len - 0.062, 0.075, 0.069, -0.007, 8.0, 0.82),
            (total_arm_len - 0.048, 0.059, 0.051, -0.010, 9.0, 0.90),
            (total_arm_len - 0.030, 0.062, 0.054, -0.013, 9.5, 0.95),
            (total_arm_len - 0.010, 0.059, 0.051, -0.017, 10.0, 1.00),
            (total_arm_len - 0.016, 0.047, 0.038, -0.016, 10.0, 1.00),
        ]

        ring_prev = sleeve_ring0
        cuff_end_center = sh_origin
        cuff_dorsal = base_dorsal_dir
        cuff_pinky = base_pinky_dir

        for s_dist, ry_w, rd_t, y_curve, curl_deg, pron_frac in sleeve_stations:
            pron_ang = max_pron_rad * pron_frac
            p_dorsal = _rotate_around_axis(base_dorsal_dir, arm_dir, pron_ang).normalized()
            p_pinky = _rotate_around_axis(base_pinky_dir, arm_dir, pron_ang).normalized()
            curl_r = math.radians(curl_deg)
            local_dorsal = (p_dorsal * math.cos(curl_r) + arm_dir * math.sin(curl_r)).normalized()
            c_pt = sh_origin + arm_dir * s_dist + Vector((0.0, y_curve, 0.0))

            cuff_end_center = c_pt
            cuff_dorsal = local_dorsal
            cuff_pinky = p_pinky

            ring_next = [
                bm.verts.new(c_pt + p_pinky * (ry_w * math.cos(th)) + local_dorsal * (rd_t * math.sin(th)))
                for th in ring_thetas
            ]
            _bridge_sleeve(ring_prev, ring_next)
            ring_prev = ring_next

        cap_c = cuff_end_center - arm_dir * 0.008
        perim_4x4: List[Tuple[int, int]] = (
            [(iu, 0) for iu in range(4)]
            + [(4, iv) for iv in range(4)]
            + [(iu, 4) for iu in range(4, 0, -1)]
            + [(0, iv) for iv in range(4, 0, -1)]
        )
        cuff_cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {perim_4x4[i]: ring_prev[i] for i in range(16)}
        for iu in range(1, 4):
            for iv in range(1, 4):
                su, sv = _spherify_square(-1.0 + 0.5 * iu, -1.0 + 0.5 * iv)
                cuff_cap[(iu, iv)] = bm.verts.new(cap_c - cuff_pinky * (0.025 * su) + cuff_dorsal * (0.020 * sv))
        for iu in range(4):
            for iv in range(4):
                if side_sign > 0:
                    bm.faces.new((cuff_cap[(iu, iv)], cuff_cap[(iu + 1, iv)], cuff_cap[(iu + 1, iv + 1)], cuff_cap[(iu, iv + 1)]))
                else:
                    bm.faces.new((cuff_cap[(iu, iv + 1)], cuff_cap[(iu + 1, iv + 1)], cuff_cap[(iu + 1, iv)], cuff_cap[(iu, iv)]))

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Hoodie_Body",
        collection=coll,
        materials=[materials["Mat_Hoodie"]],
        origin=(0.0, 0.0, 0.0),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def _build_hoodie_hood(
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build snug V-neckline collar + compact 2-fold draped hood resting on upper back."""
    bm = bmesh.new()
    n_az = 36
    n_cs = 20  # Higher cross-section resolution preserves crisp 2-fold rear crease after SubD!

    rings: List[List[bmesh.types.BMVert]] = []
    for ia in range(n_az):
        phi = -math.pi + 2.0 * math.pi * (ia / n_az)  # 0 = BACK (+Y), +/-pi = FRONT (-Y)
        sp, cp = math.sin(phi), math.cos(phi)

        back_w = max(0.0, cp) ** 1.35
        front_w = max(0.0, -cp) ** 1.60
        front_v_pinch = max(0.0, -cp) ** 3.2
        side_w = abs(sp) ** 1.15

        rad_x = 0.112 + 0.015 * side_w
        rad_y_front = 0.105
        rad_y_back = 0.138

        cx = sp * rad_x * (1.0 - 0.15 * front_v_pinch)
        cy = cp * (rad_y_back if cp >= 0.0 else rad_y_front) + 0.010

        cz = 1.222 - 0.068 * front_w - 0.044 * back_w

        # Compact, sculpted folded hood dimensions matching character_turnaround_ref.webp side view:
        r_out = 0.021 + 0.013 * side_w + 0.042 * back_w
        r_up = 0.017 + 0.016 * side_w + 0.052 * back_w    # Top rim Z ~ 1.236 m right below nape hair!
        r_down = 0.021 + 0.013 * side_w + 0.082 * back_w  # Lower fold rests on upper back to Z ~ 1.096 m!

        out_dir = Vector((sp, cp, 0.0)).normalized()
        ring: List[bmesh.types.BMVert] = []
        for ic in range(n_cs):
            psi = -math.pi + 2.0 * math.pi * (ic / n_cs)  # 0 = outward, +pi/2 = top rim, -pi/2 = bottom rest
            cpsi, spsi = math.cos(psi), math.sin(psi)

            # Distinct folded-fabric overlap groove on outer-rear face (between upper rim roll & lower pouch!)
            fold_indent = 0.0
            upper_lip_boost = 0.0
            if back_w > 0.04 and cpsi > -0.1:
                fold_bell = math.exp(-((psi - (-0.22)) / 0.22) ** 2)
                fold_indent = -0.020 * back_w * fold_bell
                lip_bell = math.exp(-((psi - 0.35) / 0.32) ** 2)
                upper_lip_boost = 0.008 * back_w * lip_bell

            in_rad = 0.028 + 0.012 * side_w + 0.026 * back_w
            radial_off = ((r_out + upper_lip_boost) * cpsi + fold_indent) if cpsi >= 0.0 else (in_rad * cpsi)
            vert_off = (r_up * spsi) if spsi >= 0.0 else (r_down * spsi)

            back_rest_y = -0.038 * back_w * (max(0.0, -spsi) ** 1.25)

            pt = Vector((cx, cy + back_rest_y, cz)) + out_dir * radial_off + Vector((0.0, 0.0, vert_off))
            ring.append(bm.verts.new(pt))
        rings.append(ring)

    for ia in range(n_az):
        _bridge_rings(bm, rings[ia], rings[(ia + 1) % n_az], mat_index=0)

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Hoodie_Hood",
        collection=coll,
        materials=[materials["Mat_Hoodie"]],
        origin=(0.0, 0.0, 1.180),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def _build_kangaroo_pocket(
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build wider, lower-profile trapezoid kangaroo pocket sewn flush into the waistband seam."""
    bm = bmesh.new()
    nx, ny, nz = 12, 2, 8
    vmap, _ = _build_grid_box(bm, nx, ny, nz)

    z_bot = 0.770   # Sewn directly into waist-rib seam (zero bottom gap shadow!)
    z_top = 0.916
    half_w_bot = 0.128
    half_w_top = 0.084

    for (ix, iy, iz), v in vmap.items():
        u = -1.0 + 2.0 * (ix / nx)
        vv = -1.0 + 2.0 * (iy / ny)
        w = -1.0 + 2.0 * (iz / nz)

        su, sw = _spherify_square(u, w)
        u_r = 0.72 * u + 0.28 * su
        w_r = 0.76 * w + 0.24 * sw

        tz = 0.5 * (w_r + 1.0)
        slant_t = max(0.0, (tz - 0.24) / 0.76)
        half_w = half_w_bot * (1.0 - slant_t) + half_w_top * slant_t
        x = u_r * half_w
        z = z_bot + (z_top - z_bot) * tz

        # Exact match to Hoodie_Body front belly curve (ry_front ~ 0.159, rx ~ 0.195)
        belly_y = -0.157 * math.sqrt(max(0.15, 1.0 - (x / 0.196) ** 2))

        if vv < 0.0:
            # Subtle, realistic ~7.5 mm sewn-on fleece pocket thickness tapering flush into bottom & top seams!
            vert_taper = math.sin(math.pi * (0.06 + 0.88 * tz)) ** 0.75
            horiz_taper = math.cos(0.42 * math.pi * abs(u_r))
            pouch_dome = 0.0080 * horiz_taper * vert_taper
            # Crisp raised side-opening welt trim along both angled hand openings!
            side_welt = 0.0
            if 0.22 < tz < 0.96 and abs(u_r) > 0.74:
                side_welt = 0.0042 * math.exp(-((abs(u_r) - 0.90) / 0.10) ** 2)
            y = belly_y - 0.0018 - (pouch_dome + side_welt) * (-vv)
        else:
            y = belly_y + 0.012 * vv

        v.co = Vector((x, y, z))

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Hoodie_Pocket",
        collection=coll,
        materials=[materials["Mat_Hoodie"]],
        origin=(0.0, -0.158, 0.845),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def _add_cord_tube(
    bm: bmesh.types.BMesh,
    spine_pts: List[Vector],
    radii: List[float],
    mat_index: int = 0,
) -> None:
    """Append a closed 100% quad cylindrical cord (8-vert rings + 2x2 quad end caps) to `bm`."""
    perim_2x2 = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
    n_seg = len(spine_pts) - 1
    rings: List[List[bmesh.types.BMVert]] = []
    start_cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {}
    end_cap: Dict[Tuple[int, int], bmesh.types.BMVert] = {}

    for i, p in enumerate(spine_pts):
        tang = (spine_pts[min(n_seg, i + 1)] - spine_pts[max(0, i - 1)]).normalized()
        ref = Vector((0.0, -1.0, 0.0)) if abs(tang.y) < 0.9 else Vector((1.0, 0.0, 0.0))
        b1 = tang.cross(ref).normalized()
        b2 = b1.cross(tang).normalized()
        r = radii[i]
        ring: List[bmesh.types.BMVert] = []
        for ku, kv in perim_2x2:
            su, sv = _spherify_square(-1.0 + ku, -1.0 + kv)
            bv = bm.verts.new(p + b1 * (su * r) + b2 * (sv * r))
            ring.append(bv)
            if i == 0:
                start_cap[(ku, kv)] = bv
            if i == n_seg:
                end_cap[(ku, kv)] = bv
        rings.append(ring)

    for i in range(n_seg):
        _bridge_rings(bm, rings[i], rings[i + 1], mat_index=mat_index)

    t0 = (spine_pts[1] - spine_pts[0]).normalized()
    t1 = (spine_pts[-1] - spine_pts[-2]).normalized()
    start_cap[(1, 1)] = bm.verts.new(spine_pts[0] - t0 * (radii[0] * 0.45))
    end_cap[(1, 1)] = bm.verts.new(spine_pts[-1] + t1 * (radii[-1] * 0.55))

    for ku in range(2):
        for kv in range(2):
            f1 = bm.faces.new((start_cap[(ku, kv + 1)], start_cap[(ku + 1, kv + 1)], start_cap[(ku + 1, kv)], start_cap[(ku, kv)]))
            f2 = bm.faces.new((end_cap[(ku, kv)], end_cap[(ku + 1, kv)], end_cap[(ku + 1, kv + 1)], end_cap[(ku, kv + 1)]))
            f1.material_index = mat_index
            f2.material_index = mat_index


def _build_hoodie_drawstrings(
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
) -> bpy.types.Object:
    """Build two vertical drawstrings hanging from front V-collar with aglet tips."""
    bm = bmesh.new()

    for side_sign, z_end in ((1.0, 1.005), (-1.0, 1.018)):
        x_c = side_sign * 0.033
        z_start = 1.152
        pts: List[Vector] = []
        rads: List[float] = []
        n_s = 8
        for i in range(n_s + 1):
            t = i / n_s
            z = z_start + (z_end - z_start) * t
            chest_y = -0.124 - 0.034 * (t ** 0.65)
            if i == 0:
                chest_y += 0.012
            pts.append(Vector((x_c + side_sign * 0.002 * math.sin(math.pi * t), chest_y, z)))
            r = 0.0062 if t < 0.80 else (0.0072 if t < 0.96 else 0.0052)
            rads.append(r)
        _add_cord_tube(bm, pts, rads, mat_index=0)

    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Hoodie_Drawstrings",
        collection=coll,
        materials=[materials["Mat_HoodieDrawstring"]],
        origin=(0.0, -0.135, 1.152),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )


def build_hoodie_basic(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Generate complete modular grey hoodie in collection 'Outfit_Hoodie_Basic'."""
    coll = _get_or_create_collection("Outfit_Hoodie_Basic")
    return [
        _build_hoodie_body_and_sleeves(char_spec, outfit_spec, coll, materials),
        _build_hoodie_hood(outfit_spec, coll, materials),
        _build_kangaroo_pocket(outfit_spec, coll, materials),
        _build_hoodie_drawstrings(outfit_spec, coll, materials),
    ]
