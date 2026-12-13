"""Tops. Hoodie (`hoodie_basic`): relaxed body/sleeves, sculpted 2-fold rear hood, flush kangaroo pocket, drawstrings.

Sweater (`sweater_crew`), T-shirt (`tshirt_basic`) and the two-colour long tee (`tee_long`) are the hoodie's
body with other proportions (`TopShape`), so the rig can weight them with the same routine.
"""

import math
from dataclasses import dataclass, replace
from typing import Any, Dict, List, Optional, Set, Tuple
import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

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


@dataclass(frozen=True)
class TopShape:
    """Proportions of one top on the hoodie's quad layout.

    Every top shares the layout (same grid, same sleeve rings), so the rig weights all of them with the
    one routine tuned for the hoodie. Radii are in metres per height level of the torso grid.
    """

    name: str = "Outfit_Hoodie_Body"
    materials: Tuple[str, ...] = ("Mat_Hoodie",)
    rx: Tuple[float, ...] = (0.182, 0.187, 0.186, 0.181, 0.196, 0.196, 0.197, 0.206, 0.205, 0.182, 0.116)
    ry_front: Tuple[float, ...] = (0.140, 0.146, 0.145, 0.140, 0.160, 0.160, 0.149, 0.141, 0.129, 0.112, 0.095)
    ry_back: Tuple[float, ...] = (0.134, 0.139, 0.138, 0.134, 0.145, 0.146, 0.143, 0.139, 0.131, 0.116, 0.100)
    # Steps from the neck opening to its recessed cap: (scale of the opening, height, material index).
    # One step is a plain opening; three steps (out and up, in, down) make a raised collar band.
    collar: Tuple[Tuple[float, float, int], ...] = ((0.80, 1.178, 0),)
    # Sleeve half sizes (across, thick) at the armpit ring, the bicep ring and where the cuff starts.
    sleeve_armpit: Tuple[float, float] = (0.082, 0.083)
    sleeve_bicep: Tuple[float, float] = (0.078, 0.079)
    sleeve_fore: Tuple[float, float] = (0.0725, 0.0685)
    # The five cuff rings: start of the cuff, groove, bulge, end, inner lip.
    cuff: Tuple[Tuple[float, float], ...] = ((0.0725, 0.068), (0.059, 0.051), (0.062, 0.054), (0.059, 0.051), (0.047, 0.038))
    short_sleeve: bool = False
    # Material indices: waistband rows, sleeves, cuffs (or the hem band of a short sleeve).
    hem_mat: int = 0
    sleeve_mat: int = 0
    cuff_mat: int = 0
    # Material index of each ring of side faces of the torso, from the hem up (rows 0..9), and of the
    # shoulders' top; empty = everything keeps index 0 (and the hem its `hem_mat`).
    row_mats: Tuple[int, ...] = ()
    top_mat: int = 0
    # Bands round a long sleeve: (station index, material index).
    sleeve_bands: Tuple[Tuple[int, int], ...] = ()


HOODIE_SHAPE = TopShape()

SWEATER_SHAPE = TopShape(
    name="Outfit_Sweater_Body",
    materials=("Mat_Sweater", "Mat_SweaterRib"),
    rx=(0.183, 0.188, 0.187, 0.183, 0.191, 0.191, 0.194, 0.204, 0.203, 0.180, 0.115),
    ry_front=(0.140, 0.146, 0.145, 0.141, 0.152, 0.153, 0.146, 0.139, 0.128, 0.111, 0.095),
    ry_back=(0.134, 0.139, 0.138, 0.135, 0.142, 0.143, 0.141, 0.138, 0.130, 0.115, 0.100),
    collar=((1.04, 1.203, 1), (0.90, 1.207, 1), (0.82, 1.186, 1)),
    sleeve_armpit=(0.080, 0.081),
    sleeve_bicep=(0.075, 0.076),
    sleeve_fore=(0.069, 0.066),
    cuff=((0.069, 0.065), (0.058, 0.050), (0.061, 0.053), (0.058, 0.050), (0.047, 0.038)),
    hem_mat=1,
    cuff_mat=1,
)

# Thin jersey: straight body without a waistband, close sleeves, flat collar band.
_TEE_SHAPE = TopShape(
    name="Outfit_TeeLong_Body",
    materials=("Mat_TeeLong", "Mat_TeeLongSleeve"),
    rx=(0.184, 0.185, 0.185, 0.185, 0.184, 0.182, 0.187, 0.197, 0.197, 0.176, 0.113),
    ry_front=(0.141, 0.142, 0.143, 0.143, 0.145, 0.146, 0.141, 0.135, 0.125, 0.109, 0.093),
    ry_back=(0.135, 0.136, 0.136, 0.136, 0.136, 0.136, 0.136, 0.134, 0.127, 0.113, 0.098),
    collar=((1.02, 1.197, 1), (0.90, 1.199, 1), (0.82, 1.184, 1)),
    sleeve_armpit=(0.077, 0.078),
    sleeve_bicep=(0.072, 0.073),
    sleeve_fore=(0.063, 0.060),
    cuff=((0.063, 0.059), (0.057, 0.049), (0.058, 0.050), (0.057, 0.049), (0.047, 0.038)),
)
TEE_LONG_SHAPE = replace(_TEE_SHAPE, sleeve_mat=1, cuff_mat=1)
# The police patrol jacket: the sweater's roomy cut. Hi-vis yellow body and sleeves (0), navy waist, shoulders,
# collar and cuffs (1), silver reflective bands round the waist seam, the chest and the upper arms (2).
POLICE_JACKET_SHAPE = replace(
    SWEATER_SHAPE,
    name="Outfit_PoliceJacket_Body",
    materials=("Mat_PoliceHiVis", "Mat_PoliceNavy", "Mat_PoliceReflex"),
    hem_mat=1,
    cuff_mat=1,
    row_mats=(1, 1, 1, 2, 0, 0, 2, 1, 1, 1),
    top_mat=1,
    sleeve_bands=((3, 2), (4, 2)),
)
TSHIRT_SHAPE = replace(
    _TEE_SHAPE, name="Outfit_Tshirt_Body", materials=("Mat_Tshirt", "Mat_TshirtTrim"), short_sleeve=True, cuff_mat=1
)
# The T-shirt with full sleeves: never exported, it only lends its skin weights to the short-sleeved one.
TSHIRT_PROXY_SHAPE = replace(_TEE_SHAPE, name="Outfit_Tshirt_WeightProxy", materials=("Mat_Tshirt", "Mat_TshirtTrim"))

# Custom properties the rig reads (see `rig.build_character_rig`).
PROP_TOP_BODY = "klub_top_body"            # mesh on the hoodie layout: gets the full top weighting
PROP_WEIGHT_SOURCE = "klub_weight_source"  # name of the object this mesh copies its weights from
PROP_WEIGHT_PROXY = "klub_weight_proxy"    # helper mesh: deleted after the rig, never exported
# Vertex attribute: 1.0 on the vertices of a sleeve (rings after the armhole and the end cap), 0.0 elsewhere.
ATTR_SLEEVE = "klub_sleeve"


def _build_top_body(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
    shape: TopShape = HOODIE_SHAPE,
) -> bpy.types.Object:
    """Build one 100% quad top: torso + waist rows + sleeves + cuffs (or short sleeves with a hem band)."""
    bm = bmesh.new()
    sleeve_layer = bm.verts.layers.float.new(ATTR_SLEEVE)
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
    rx_levels, ry_front_levels, ry_back_levels = shape.rx, shape.ry_front, shape.ry_back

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

    if shape.hem_mat:
        for (side, _i, row), face in faces_map.items():
            if side == "-Z" or (side in ("+X", "-X", "+Y", "-Y") and row <= 2):
                face.material_index = shape.hem_mat
    if shape.row_mats:
        for (side, _i, row), face in faces_map.items():
            if side in ("+X", "-X", "+Y", "-Y") and row < len(shape.row_mats):
                face.material_index = shape.row_mats[row]
            elif side == "+Z":
                face.material_index = shape.top_mat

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

    patch_faces: List[bmesh.types.BMFace] = collar_patch
    scale_prev = 1.0
    for scale, z_step, step_mat in shape.collar:
        ratio = scale / scale_prev

        def _collar_step(co: Vector, ratio: float = ratio, z_step: float = z_step) -> Vector:
            return Vector((co.x * ratio, 0.012 + (co.y - 0.012) * ratio, z_step))

        patch_faces, _walls, _vert_map = _extrude_quad_patch(
            bm, patch_faces, _collar_step, cap_mat_index=step_mat, wall_mat_index=step_mat
        )
        scale_prev = scale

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

        # Soften the lower & front armhole rim (`k = 0, 8..15`, keeping Z >= 1.011 so torso BFS below Z < 1.000 stays 100% isolated!)
        # Eliminates both the bottom V-pocket and the front chest-to-sleeve pinch (`iy=1, iz=6..8`).
        for k_rim in [0] + list(range(8, 16)):
            rv = sleeve_ring0[k_rim]
            if rv.co.z <= 1.125:
                is_bottom = rv.co.z < 1.030
                is_front = rv.co.y < -0.025
                rv.co.x += side_sign * (0.0060 if is_bottom else (0.0050 if is_front else 0.0035))
                if is_bottom:
                    rv.co.z = max(1.011, rv.co.z - 0.0035)
                if is_front:
                    rv.co.y -= 0.0045

        def _bridge_sleeve(r_a: List[bmesh.types.BMVert], r_b: List[bmesh.types.BMVert], mat_index: int = 0) -> None:
            if side_sign > 0:
                _bridge_rings(bm, r_a, r_b, mat_index=mat_index)
            else:
                _bridge_rings(bm, list(reversed(r_a)), list(reversed(r_b)), mat_index=mat_index)

        arm_dir = Vector((side_sign * math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
        base_dorsal_dir = Vector((side_sign * math.cos(ang_rad), 0.0, math.sin(ang_rad))).normalized()
        base_pinky_dir = Vector((0.0, 1.0, 0.0))
        max_pron_rad = math.radians(char_spec.wrist_pronation_deg) * (-side_sign)

        sh_origin = Vector((side_sign * (char_spec.shoulder_half_width - 0.010), 0.006, char_spec.shoulder_z - 0.020))

        ring_thetas: List[float] = [math.radians(168.75 - k * 22.5) for k in range(8)] + [
            math.radians(-11.25 - k * 22.5) for k in range(8)
        ]

        # Dense, evenly-spaced elbow quad loops (+5 longitudinal loops per sleeve; 6 loops within +/-75 mm
        # around `elbow_s = 0.195 m`) so `Sit_Table` bends into a smooth Vinyl-Toy arc even at SubD Level 1!
        # Stations 0 (`0.044`) & 1 (`0.114`) and the 5 wrist-cuff stations (`>= total_arm_len - 0.062`)
        # remain 100% geometrically identical to preserve the approved armpit gusset and wrist cuffs.
        elbow_s_ref = char_spec.upper_arm_length  # 0.195 m
        s_bicep_end = 0.114
        s_cuff_start = total_arm_len - 0.062      # 0.313 m
        mid_s_list = (0.140, 0.167, elbow_s_ref, 0.221, 0.246, 0.270, 0.292)

        bicep_ry, bicep_rd = shape.sleeve_bicep
        fore_ry, fore_rd = shape.sleeve_fore
        mid_sleeve_stations: List[Tuple[float, float, float, float, float, float]] = []
        for s_m in mid_s_list:
            t_m = (s_m - s_bicep_end) / (s_cuff_start - s_bicep_end)
            sm_m = t_m * t_m * (3.0 - 2.0 * t_m)
            ry_m = bicep_ry + (fore_ry - bicep_ry) * sm_m
            rd_m = bicep_rd + (fore_rd - bicep_rd) * sm_m
            yc_m = 0.008 * (1.0 - t_m) + (-0.007) * t_m + 0.0075 * (math.sin(math.pi * t_m) ** 1.2)
            cd_m = 8.0 * (t_m ** 1.35)
            pf_m = 0.08 + (0.82 - 0.08) * sm_m
            mid_sleeve_stations.append((s_m, ry_m, rd_m, yc_m, cd_m, pf_m))

        armpit_station = (0.044, shape.sleeve_armpit[0], shape.sleeve_armpit[1], 0.004, 0.0, 0.00)
        bicep_station = (s_bicep_end, bicep_ry, bicep_rd, 0.008, 0.0, 0.08)
        if shape.short_sleeve:
            # Hem band, its edge, then back inside to a cap that closes the empty sleeve behind the opening.
            # The arm skin starts at s = 0.138 (`ARM_MID_FROM_S`); the cap at s = 0.150, just inside the mouth,
            # hides where it starts and keeps the inside of the sleeve in the shirt's colour.
            sleeve_stations = [
                armpit_station,
                bicep_station,
                (0.143, bicep_ry, bicep_rd, 0.009, 0.0, 0.10),
                (0.158, bicep_ry + 0.001, bicep_rd + 0.001, 0.009, 0.0, 0.12),
                (0.155, bicep_ry - 0.007, bicep_rd - 0.007, 0.009, 0.0, 0.12),
                (0.150, bicep_ry - 0.012, bicep_rd - 0.012, 0.009, 0.0, 0.11),
            ]
            station_mats = [shape.sleeve_mat] * 3 + [shape.cuff_mat] * 2 + [shape.sleeve_mat]
            cap_half = (0.5 * bicep_ry, 0.5 * bicep_rd)
        else:
            cuff = shape.cuff
            sleeve_stations = (
                [armpit_station, bicep_station]
                + mid_sleeve_stations
                + [
                    (total_arm_len - 0.062, cuff[0][0], cuff[0][1], -0.007, 8.0, 0.82),
                    (total_arm_len - 0.048, cuff[1][0], cuff[1][1], -0.010, 9.0, 0.90),
                    (total_arm_len - 0.030, cuff[2][0], cuff[2][1], -0.013, 9.5, 0.95),
                    (total_arm_len - 0.010, cuff[3][0], cuff[3][1], -0.017, 10.0, 1.00),
                    (total_arm_len - 0.016, cuff[4][0], cuff[4][1], -0.016, 10.0, 1.00),
                ]
            )
            station_mats = [shape.sleeve_mat] * (len(sleeve_stations) - 4) + [shape.cuff_mat] * 4
            for band_at, band_mat in shape.sleeve_bands:
                station_mats[band_at] = band_mat
            cap_half = (0.025, 0.020)
        # The ring next to the armhole keeps the body's colour: it folds when the arm reaches forward,
        # and a fold in a second colour reads as a flap.
        station_mats[0] = 0

        # Precompute reference elbow ring positions so Stations 0 & 1 keep the exact approved armpit gusset!
        elbow_s, elbow_ryw, elbow_rdt, elbow_yc, elbow_cd, elbow_pf = (
            elbow_s_ref, 0.075, 0.077, 0.014, 3.0, 0.30
        )
        elbow_pa = max_pron_rad * elbow_pf
        elbow_pdor = _rotate_around_axis(base_dorsal_dir, arm_dir, elbow_pa).normalized()
        elbow_ppnk = _rotate_around_axis(base_pinky_dir, arm_dir, elbow_pa).normalized()
        elbow_cr = math.radians(elbow_cd)
        elbow_ldor = (elbow_pdor * math.cos(elbow_cr) + arm_dir * math.sin(elbow_cr)).normalized()
        elbow_cpt = sh_origin + arm_dir * elbow_s + Vector((0.0, elbow_yc, 0.0))
        elbow_ring_pts = [
            elbow_cpt + elbow_ppnk * (elbow_ryw * math.cos(th)) + elbow_ldor * (elbow_rdt * math.sin(th))
            for th in ring_thetas
        ]
        ring0_pts = [v.co.copy() for v in sleeve_ring0]

        ring_prev = sleeve_ring0
        cuff_end_center = sh_origin
        cuff_dorsal = base_dorsal_dir
        cuff_pinky = base_pinky_dir

        for st_idx, (s_dist, ry_w, rd_t, y_curve, curl_deg, pron_frac) in enumerate(sleeve_stations):
            pron_ang = max_pron_rad * pron_frac
            p_dorsal = _rotate_around_axis(base_dorsal_dir, arm_dir, pron_ang).normalized()
            p_pinky = _rotate_around_axis(base_pinky_dir, arm_dir, pron_ang).normalized()
            curl_r = math.radians(curl_deg)
            local_dorsal = (p_dorsal * math.cos(curl_r) + arm_dir * math.sin(curl_r)).normalized()
            c_pt = sh_origin + arm_dir * s_dist + Vector((0.0, y_curve, 0.0))

            cuff_end_center = c_pt
            cuff_dorsal = local_dorsal
            cuff_pinky = p_pinky

            # Broad C1 Gaussian elbow contour slimming (~3.5% outer .. ~6.8% inner-front crook at `elbow_s`)
            # with wide sigma (0.078 m) so bicep -> elbow -> forearm tapers in one continuous Vinyl-Toy sweep
            # with zero hourglass pinch in `Sit_Table` and zero visible step in Rest A-pose!
            g_elbow = 0.0
            if s_bicep_end < s_dist < s_cuff_start and not shape.short_sleeve:
                t_env = (s_dist - s_bicep_end) / (s_cuff_start - s_bicep_end)
                env_c1 = math.sin(math.pi * t_env) ** 1.3
                g_elbow = math.exp(-(((s_dist - elbow_s_ref) / 0.078) ** 2)) * env_c1

            ring_next: List[bmesh.types.BMVert] = []
            for k_th, th in enumerate(ring_thetas):
                inner_front_w = 0.60 * max(0.0, -math.cos(th)) + 0.40 * max(0.0, -math.sin(th))
                r_scale = 1.0 - g_elbow * (0.035 + 0.034 * inner_front_w)
                cyl_pt = (
                    c_pt
                    + p_pinky * (ry_w * r_scale * math.cos(th))
                    + local_dorsal * (rd_t * r_scale * math.sin(th))
                )
                # Smooth underarm + front-armpit gusset on Stations 0 & 1:
                # Covers BOTH the underarm (`sin(th) < 0`) AND the front pectoral-sleeve fold (`cos(th) < -0.35`, `sin(th) < 0.45`)
                # so no vertex in the lower/front armpit ever retreats inward behind `sleeve_ring0`!
                u_under = max(0.0, -math.sin(th)) ** 0.82
                u_front = max(0.0, -math.cos(th) - 0.25) / 0.75 * max(0.0, 0.48 - math.sin(th)) / 0.48
                u_gusset = min(1.0, max(u_under, 0.78 * u_front))
                if st_idx in (0, 1) and u_gusset > 1e-3:
                    t_span = 0.28 if st_idx == 0 else 0.64
                    arch_drop = 0.0065 * math.sin(math.pi * t_span) * u_under
                    arch_out = 0.0060 * math.sin(math.pi * t_span) * u_gusset
                    arch_fwd = -0.0035 * math.sin(math.pi * t_span) * u_front
                    gusset_pt = ring0_pts[k_th].lerp(elbow_ring_pts[k_th], t_span) + Vector(
                        (side_sign * arch_out, arch_fwd, -arch_drop)
                    )
                    blend_g = (0.88 if st_idx == 0 else 0.56) * u_gusset
                    pt_final = cyl_pt.lerp(gusset_pt, blend_g)
                    # Guarantee monotonic outward X progression across both bottom AND front armpit!
                    min_abs_x = abs(ring_prev[k_th].co.x) + (0.0055 if st_idx == 0 else 0.0075) * u_gusset
                    if abs(pt_final.x) < min_abs_x:
                        pt_final.x = side_sign * min_abs_x
                    ring_next.append(bm.verts.new(pt_final))
                else:
                    ring_next.append(bm.verts.new(cyl_pt))

            for sleeve_vert in ring_next:
                sleeve_vert[sleeve_layer] = 1.0
            _bridge_sleeve(ring_prev, ring_next, station_mats[st_idx])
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
                cuff_cap[(iu, iv)] = bm.verts.new(cap_c - cuff_pinky * (cap_half[0] * su) + cuff_dorsal * (cap_half[1] * sv))
                cuff_cap[(iu, iv)][sleeve_layer] = 1.0
        for iu in range(4):
            for iv in range(4):
                if side_sign > 0:
                    cap_face = bm.faces.new((cuff_cap[(iu, iv)], cuff_cap[(iu + 1, iv)], cuff_cap[(iu + 1, iv + 1)], cuff_cap[(iu, iv + 1)]))
                else:
                    cap_face = bm.faces.new((cuff_cap[(iu, iv + 1)], cuff_cap[(iu + 1, iv + 1)], cuff_cap[(iu + 1, iv)], cuff_cap[(iu, iv)]))
                cap_face.material_index = station_mats[-1]

    top_obj = _finalize_quad_object(
        bm=bm,
        name=shape.name,
        collection=coll,
        materials=[materials[m] for m in shape.materials],
        origin=(0.0, 0.0, 0.0),
        subd_viewport=outfit_spec.subd_viewport,
        subd_render=outfit_spec.subd_render,
    )
    top_obj[PROP_TOP_BODY] = True
    return top_obj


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
    hoodie_body_obj: Optional[bpy.types.Object] = None,
) -> bpy.types.Object:
    """Build 100% quad plush kangaroo pocket seated on waist-rib seam with recessed side hand openings."""
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    body_bvh = BVHTree.FromObject(hoodie_body_obj, depsgraph) if hoodie_body_obj is not None else None
    body_mw = hoodie_body_obj.matrix_world if hoodie_body_obj is not None else None
    body_inv = body_mw.inverted() if body_mw is not None else None

    def _sample_belly(x: float, z: float) -> Tuple[Vector, Vector]:
        """Query exact evaluated Outfit_Hoodie_Body front belly surface & horizontal outward normal."""
        if body_bvh is not None and body_mw is not None and body_inv is not None:
            ro_w = Vector((x, -0.50, z))
            ro_l = body_inv @ ro_w
            rd_l = (body_inv.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
            hit_loc, hit_nrm, _hi, _hd = body_bvh.ray_cast(ro_l, rd_l)
            if hit_loc is not None:
                pt_w = body_mw @ hit_loc
                n_w = (body_mw.to_3x3().inverted_safe().transposed() @ hit_nrm).normalized()
                # Project primarily along -Y (slight belly-normal blend) so rolled lip doesn't mask side openings!
                out_xy = Vector((n_w.x * 0.12, -0.992, 0.0)).normalized()
                return pt_w, out_xy
        by = -0.157 * math.sqrt(max(0.15, 1.0 - (x / 0.196) ** 2))
        nx_est = x / 0.196
        out_xy = Vector((nx_est * 0.12, -0.992, 0.0)).normalized()
        return Vector((x, by, z)), out_xy

    bm = bmesh.new()
    nx, ny, nz = 12, 4, 10
    vmap, fmap = _build_grid_box(bm, nx, ny, nz)

    # Vertical rows (iz=0..10): seated directly in waist-rib groove (0.768 m) up to soft top seam (0.923 m)
    z_rows = [0.768, 0.779, 0.794, 0.812, 0.833, 0.854, 0.875, 0.894, 0.908, 0.917, 0.923]
    half_w_rows = [0.135, 0.138, 0.137, 0.130, 0.122, 0.114, 0.106, 0.098, 0.091, 0.087, 0.084]
    # Non-uniform horizontal u spacing adds support loops 6% from both slanted edges (crisp rolled hem + zero SubD collapse!)
    u_cols = [-1.0, -0.935, -0.82, -0.66, -0.46, -0.24, 0.0, 0.24, 0.46, 0.66, 0.82, 0.935, 1.0]
    # Soft plush lower-mid pouch belly (~11.5-12.0 mm evaluated post-SubD), flush at bottom waistband & sewn top seam
    center_off_rows = [-0.0018, 0.0058, 0.0112, 0.0128, 0.0132, 0.0128, 0.0116, 0.0102, 0.0072, 0.0024, -0.0022]
    # Hand-opening lift factor along left & right slanted edges (iz=2..8 clearly open with soft stitched corners)
    open_fac_rows = [0.00, 0.00, 0.62, 0.96, 1.00, 1.00, 0.97, 0.86, 0.42, 0.00, 0.00]

    for (ix, iy, iz), v in vmap.items():
        u = u_cols[ix]
        au = abs(u)
        side_sign = 1.0 if u >= 0.0 else -1.0
        z = z_rows[iz]
        hw = half_w_rows[iz]
        c_off = center_off_rows[iz]
        op_f = open_fac_rows[iz]

        # Rolled hem cuff (iy=1) rounds gently outward (+1.0 mm), while cavity mouth (iy=2..4) stays directly under lip!
        x = u * hw
        if ix in (0, nx) and op_f > 0.0:
            if iy == 1:
                x += side_sign * (0.0010 * op_f)
            elif iy == 2:
                x -= side_sign * (0.0005 * op_f)
            elif iy == 3:
                x += side_sign * (0.0000 * op_f)
            elif iy == 4:
                x += side_sign * (0.0006 * op_f)

        belly_pt, out_dir = _sample_belly(x, z)

        # Front surface protrusion smoothly blends center pouch dome toward slanted rolled hem outer edge (~12.2 mm)
        edge_outer_off = (0.0122 * op_f) + (c_off * 0.45 * (1.0 - op_f))
        if iz in (0, 10):
            edge_outer_off = c_off
        h_blend = au ** 1.85
        # Subtle +0.8 mm sewn hem welt along the support loop (au=0.935) for tactile Vinyl Toy cuff read!
        hem_welt = 0.0008 * op_f if (ix in (1, nx - 1) and op_f > 0.0) else 0.0
        front_off = c_off * (1.0 - h_blend) + edge_outer_off * h_blend + hem_welt

        # Inner rolled lip evaluates to ~6.0-6.5 mm real open air gap off hoodie belly after SubD L2 (5-7 mm target!)
        lip_inner_off = 0.0078 * op_f if op_f > 0.0 else (front_off * 0.35)
        if ix in (0, nx) and op_f > 0.35:
            back_off = 0.0014
        elif ix in (0, nx) and op_f > 0.0:
            back_off = -0.0002
        elif ix in (1, nx - 1) and op_f > 0.0:
            back_off = -0.0018
        else:
            back_off = -0.0055

        if iy == 0:
            off = front_off
        elif iy == 1:
            if ix in (0, nx) and op_f > 0.0:
                off = 0.52 * front_off + 0.48 * lip_inner_off + 0.0004 * op_f
            else:
                off = front_off * 0.72 + back_off * 0.28
        elif iy == 2:
            if ix in (0, nx) and op_f > 0.0:
                off = lip_inner_off
            else:
                off = front_off * 0.35 + back_off * 0.65
        elif iy == 3:
            if ix in (0, nx) and op_f > 0.0:
                off = 0.48 * lip_inner_off + 0.52 * back_off
            else:
                off = front_off * 0.12 + back_off * 0.88
        else:
            off = back_off

        # Slight upward tuck at very bottom inner rows so pocket roots tightly into waist-rib groove
        z_adj = z
        if iz == 0 and iy >= 2:
            z_adj += 0.0025

        v.co = Vector((belly_pt.x, belly_pt.y, z_adj)) + out_dir * off

    # Extrude deep recessed hand-entry cavities inward on BOTH left (+X) and right (-X) slanted openings!
    for side_tag, side_sign in (("+X", 1.0), ("-X", -1.0)):
        ix_side = nx if side_sign > 0.0 else 0
        opening_faces = [fmap[(side_tag, iy, iz)] for iy in (2, 3) for iz in range(2, 8)]

        # Track semantic (iy, iz) for every boundary/interior vertex of the opening patch
        vert_meta: Dict[bmesh.types.BMVert, Tuple[int, int]] = {}
        for iy in (2, 3, 4):
            for iz in range(2, 9):
                vert_meta[vmap[(ix_side, iy, iz)]] = (iy, iz)

        def _cavity_target(iy_idx: int, iz_idx: int, depth_in: float) -> Vector:
            z_val = z_rows[iz_idx]
            hw_val = half_w_rows[iz_idx]
            op_val = open_fac_rows[iz_idx]
            x_in = side_sign * max(0.015, hw_val - depth_in)
            b_pt, o_dir = _sample_belly(x_in, z_val)
            # Keep ceiling ~4.2+ mm behind outer front wall & dark back lining ~1.6 mm proud of belly (0 belly kiss!)
            ceil_off = max(0.0024, 0.0076 * op_val)
            floor_off = 0.0016 if op_val > 0.35 else 0.0004
            if iy_idx == 2:
                off_c = ceil_off
            elif iy_idx == 3:
                off_c = 0.50 * (ceil_off + floor_off)
            else:
                off_c = floor_off
            return Vector((b_pt.x, b_pt.y, z_val)) + o_dir * off_c

        # Step 1: 7 mm inward right behind the overhanging rolled lip (sharp shadow drop-off)
        cap_1, _walls_1, vmap_1 = _extrude_quad_patch(
            bm,
            opening_faces,
            lambda co: co,
            cap_mat_index=1,
            wall_mat_index=1,
        )
        meta_1: Dict[bmesh.types.BMVert, Tuple[int, int]] = {}
        for old_v, new_v in vmap_1.items():
            iy_i, iz_i = vert_meta[old_v]
            new_v.co = _cavity_target(iy_i, iz_i, depth_in=0.007)
            meta_1[new_v] = (iy_i, iz_i)

        # Step 2: +25 mm deeper into pocket interior (32 mm total real dark tunnel depth!)
        _cap_2, _walls_2, vmap_2 = _extrude_quad_patch(
            bm,
            cap_1,
            lambda co: co,
            cap_mat_index=1,
            wall_mat_index=1,
        )
        for old_v, new_v in vmap_2.items():
            iy_i, iz_i = meta_1[old_v]
            new_v.co = _cavity_target(iy_i, iz_i, depth_in=0.032)

    inner_mat = materials.get("Mat_HoodiePocketInner", materials["Mat_Hoodie"])
    return _finalize_quad_object(
        bm=bm,
        name="Outfit_Hoodie_Pocket",
        collection=coll,
        materials=[materials["Mat_Hoodie"], inner_mat],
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


def compute_hoodie_drawstring_spines(
    hoodie_body_obj: Optional[bpy.types.Object] = None,
    clearance_m: float = 0.0018,
    root_tuck_in_m: float = 0.0085,
) -> Dict[str, Dict[str, Any]]:
    """Compute BVH-offset drawstring spines (`L`, `R`) anchored INSIDE the hood collar tunnel and hugging the chest.

    - Root station (`i = 0`, `z = 1.168 m`) is intentionally buried `+root_tuck_in_m` (`+8.5 mm` in `+Y`) inside the
      hoodie collar/hood V-tunnel so cords emerge seamlessly from the fabric with ZERO visible floating top cap!
    - Free-hanging stations (`i = 2..10`, `z <= 1.150 m`) follow the evaluated front chest of `Outfit_Hoodie_Body`
      tightly at `radius + clearance_m` (`r + 1.8 mm` -> natural ~1.5-2.0 mm surface gap with soft contact shadow!).
    """
    body_bvh = None
    body_mw = None
    body_inv = None
    if hoodie_body_obj is not None:
        bpy.context.view_layer.update()
        depsgraph = bpy.context.evaluated_depsgraph_get()
        body_bvh = BVHTree.FromObject(hoodie_body_obj, depsgraph)
        body_mw = hoodie_body_obj.matrix_world.copy()
        body_inv = body_mw.inverted()

    def _frontmost_chest_y(x_q: float, z_q: float, r_q: float) -> float:
        """Return the minimum (most forward `-Y`) evaluated `Outfit_Hoodie_Body` Y across the cord footprint."""
        if body_bvh is not None and body_mw is not None and body_inv is not None:
            rd_l = (body_inv.to_3x3() @ Vector((0.0, 1.0, 0.0))).normalized()
            hits_y: List[float] = []
            sample_offsets = (
                (0.0, 0.0),
                (-r_q, 0.0),
                (r_q, 0.0),
                (0.0, -0.0040),
                (0.0, 0.0040),
                (-r_q * 0.75, -0.0030),
                (r_q * 0.75, -0.0030),
            )
            for dx, dz in sample_offsets:
                ro_w = Vector((x_q + dx, -0.55, z_q + dz))
                ro_l = body_inv @ ro_w
                hit_loc, _hit_nrm, _hi, _hd = body_bvh.ray_cast(ro_l, rd_l)
                if hit_loc is not None:
                    pt_w = body_mw @ hit_loc
                    hits_y.append(pt_w.y)
            if hits_y:
                return min(hits_y)
        t_est = max(0.0, min(1.0, (1.168 - z_q) / 0.163))
        return -0.128 - 0.036 * (t_est ** 0.65)

    spines: Dict[str, Dict[str, Any]] = {}
    for s_tag, side_sign, z_end in (("L", 1.0, 1.005), ("R", -1.0, 1.018)):
        x_c = side_sign * 0.033
        z_start = 1.168  # Buried inside the folded front V-collar tunnel of `Outfit_Hoodie_Hood`!
        n_s = 11
        raw_pts: List[Vector] = []
        rads: List[float] = []
        is_free_flags: List[bool] = []
        for i in range(n_s + 1):
            t = i / n_s
            z = z_start + (z_end - z_start) * t
            x = x_c + side_sign * 0.002 * math.sin(math.pi * t)
            r = 0.0060 if t < 0.80 else (0.0068 if t < 0.94 else 0.0050)
            y_surf = _frontmost_chest_y(x, z, r)
            if i == 0:
                # Buried +8.5 mm INSIDE the collar tunnel (hidden completely beneath the front hood lip!)
                y_center = y_surf + root_tuck_in_m
                is_free_flags.append(False)
            elif i == 1:
                # Transitional collar eyelet exit (`z ~ 1.153 m`): emerges right underneath the overhanging hood rim!
                y_center = y_surf - (r + clearance_m * 0.80)
                is_free_flags.append(False)
            else:
                # Free-hanging shaft (`z <= 1.140 m` down to aglet tip): hugs chest closely at `r + 1.8 mm`!
                y_center = y_surf - (r + clearance_m)
                is_free_flags.append(True)
            raw_pts.append(Vector((x, y_center, z)))
            rads.append(r)

        # Smooth free-hanging spine Y gently WITHOUT ever moving backward (+Y) closer to the chest!
        pts = [p.copy() for p in raw_pts]
        for _ in range(2):
            nxt = [p.copy() for p in pts]
            for i in range(2, n_s):
                y_avg = 0.25 * pts[i - 1].y + 0.50 * pts[i].y + 0.25 * pts[i + 1].y
                nxt[i].y = min(raw_pts[i].y, y_avg)
            pts = nxt

        # Final BVH radial-ring safety check on every free-hanging ring (`i >= 2`) so real clearance >= clearance_m!
        if body_bvh is not None and body_mw is not None and body_inv is not None:
            for i in range(2, n_s + 1):
                p = pts[i]
                r = rads[i]
                tang = (pts[min(n_s, i + 1)] - pts[max(0, i - 1)]).normalized()
                ref = Vector((0.0, -1.0, 0.0)) if abs(tang.y) < 0.9 else Vector((1.0, 0.0, 0.0))
                b1 = tang.cross(ref).normalized()
                b2 = b1.cross(tang).normalized()
                min_clear = 1e9
                for k_ang in range(8):
                    ang = 2.0 * math.pi * (k_ang / 8.0)
                    v_w = p + (b1 * math.cos(ang) + b2 * math.sin(ang)) * r
                    v_l = body_inv @ v_w
                    loc_l, nrm_l, _hi, _hd = body_bvh.find_nearest(v_l)
                    if loc_l is not None:
                        loc_w = body_mw @ loc_l
                        nrm_w = (body_mw.to_3x3().inverted_safe().transposed() @ nrm_l).normalized()
                        sd = (v_w - loc_w).dot(nrm_w)
                        min_clear = min(min_clear, sd)
                if min_clear < clearance_m:
                    pts[i].y -= (clearance_m - min_clear) + 0.0002

        spines[s_tag] = {
            "pts": pts,
            "rads": rads,
            "head": pts[1].copy(),        # Pivot bone right at collar exit (`z ~ 1.153 m`), buried root stays 100% Chest!
            "mid": pts[(1 + n_s) // 2].copy(),
            "tail": pts[-1].copy(),
        }
    return spines


def _build_hoodie_drawstrings(
    outfit_spec: OutfitSpec,
    coll: bpy.types.Collection,
    materials: Dict[str, bpy.types.Material],
    hoodie_body_obj: Optional[bpy.types.Object] = None,
) -> bpy.types.Object:
    """Build two drawstrings anchored inside the hood collar tunnel and hugging the chest at r + 1.8 mm."""
    bm = bmesh.new()
    spines = compute_hoodie_drawstring_spines(
        hoodie_body_obj=hoodie_body_obj,
        clearance_m=0.0018,
        root_tuck_in_m=0.0085,
    )

    for s_tag in ("L", "R"):
        _add_cord_tube(bm, spines[s_tag]["pts"], spines[s_tag]["rads"], mat_index=0)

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
    hoodie_body = _build_top_body(char_spec, outfit_spec, coll, materials, HOODIE_SHAPE)
    return [
        hoodie_body,
        _build_hoodie_hood(outfit_spec, coll, materials),
        _build_kangaroo_pocket(outfit_spec, coll, materials, hoodie_body_obj=hoodie_body),
        _build_hoodie_drawstrings(outfit_spec, coll, materials, hoodie_body_obj=hoodie_body),
    ]


def build_sweater_crew(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Crew-neck sweater: straight body, ribbed waistband, cuffs and collar in the accent colour."""
    coll = _get_or_create_collection("Outfit_Sweater_Crew")
    return [_build_top_body(char_spec, outfit_spec, coll, materials, SWEATER_SHAPE)]


def build_jacket_police(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Police patrol jacket: hi-vis yellow with navy shoulders, collar, waist and cuffs and reflective bands."""
    coll = _get_or_create_collection("Outfit_Jacket_Police")
    return [_build_top_body(char_spec, outfit_spec, coll, materials, POLICE_JACKET_SHAPE)]


def build_tee_long(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """Thin long-sleeved tee: body in the main colour, sleeves and collar band in the accent colour."""
    coll = _get_or_create_collection("Outfit_Tee_Long")
    return [_build_top_body(char_spec, outfit_spec, coll, materials, TEE_LONG_SHAPE)]


def build_tshirt_basic(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    materials: Dict[str, bpy.types.Material],
) -> List[bpy.types.Object]:
    """T-shirt with short sleeves; collar band and sleeve hems in the accent colour.

    The second object is its long-sleeved twin: the rig weights the twin (it has the layout the weighting
    expects), copies the weights onto the T-shirt and deletes the twin.
    """
    coll = _get_or_create_collection("Outfit_Tshirt_Basic")
    proxy = _build_top_body(char_spec, outfit_spec, coll, materials, TSHIRT_PROXY_SHAPE)
    proxy[PROP_WEIGHT_PROXY] = True
    tshirt = _build_top_body(char_spec, outfit_spec, coll, materials, TSHIRT_SHAPE)
    del tshirt[PROP_TOP_BODY]
    tshirt[PROP_WEIGHT_SOURCE] = proxy.name
    return [tshirt, proxy]
