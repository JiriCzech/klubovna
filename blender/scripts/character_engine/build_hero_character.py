"""Main executable builder for Hero Character (`hero_grey_hoodie_v1.blend`).

Leaves `base_character_v1.blend`, `base_body.py`, and `face_features.py` 100% untouched.
"""

import importlib
import os
import sys
from typing import Any, Dict, List
import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
_SCRIPTS_DIR = os.path.dirname(_THIS_DIR)
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

import character_engine as _pkg_mod
import character_engine.config as _cfg_mod
import character_engine.materials as _mat_mod
import character_engine.base_body as _body_mod
import character_engine.face_features as _face_mod
import character_engine.preview_rig as _rig_mod

importlib.reload(_cfg_mod)
importlib.reload(_mat_mod)
importlib.reload(_body_mod)
importlib.reload(_face_mod)
importlib.reload(_rig_mod)
importlib.reload(_pkg_mod)

import character_engine.wardrobe.hair as _w_hair
import character_engine.wardrobe.hats as _w_hats
import character_engine.wardrobe.tops as _w_tops
import character_engine.wardrobe.bottoms as _w_bottoms
import character_engine.wardrobe.shoes as _w_shoes
import character_engine.wardrobe as _wardrobe_mod

importlib.reload(_w_hair)
importlib.reload(_w_hats)
importlib.reload(_w_tops)
importlib.reload(_w_bottoms)
importlib.reload(_w_shoes)
importlib.reload(_wardrobe_mod)

from character_engine.config import CharacterSpec, OutfitSpec
from character_engine.materials import build_character_materials, build_wardrobe_materials
from character_engine.base_body import build_character_base
from character_engine.preview_rig import build_lookdev_studio, render_pocket_closeup, render_turnaround_sheet
from character_engine.wardrobe import build_wardrobe_outfit
from character_engine.build_base_character import clear_scene


def inspect_hero_metrics_and_clipping(
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
) -> Dict[str, Any]:
    """Verify 100% quad topology, non_manifold == 0, height with cap, and 0 skin/ear clipping."""
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()

    all_outfit_objs: List[bpy.types.Object] = []
    per_slot_quads: Dict[str, Dict[str, int]] = {}
    for slot, objs in outfit_groups.items():
        all_outfit_objs.extend(objs)
        b_q = sum(len(o.data.polygons) for o in objs)
        s_q = 0
        for o in objs:
            ev = o.evaluated_get(depsgraph)
            me = ev.to_mesh()
            s_q += len(me.polygons)
            ev.to_mesh_clear()
        per_slot_quads[slot] = {"base_quads": b_q, "subd_quads": s_q}

    all_scene_char_objs = list(char_objs.values()) + all_outfit_objs

    base_quads = 0
    subd_quads = 0
    non_quads = 0
    non_manifold_edges = 0

    min_v = Vector((1e9, 1e9, 1e9))
    max_v = Vector((-1e9, -1e9, -1e9))

    for obj in all_scene_char_objs:
        mesh = obj.data
        base_quads += len(mesh.polygons)
        for p in mesh.polygons:
            if len(p.vertices) != 4:
                non_quads += 1

        bm_chk = bmesh.new()
        bm_chk.from_mesh(mesh)
        non_manifold_edges += sum(1 for e in bm_chk.edges if not e.is_manifold)
        bm_chk.free()

        ev = obj.evaluated_get(depsgraph)
        me = ev.to_mesh()
        subd_quads += len(me.polygons)
        mw = ev.matrix_world
        for v in me.vertices:
            wco = mw @ v.co
            min_v.x = min(min_v.x, wco.x)
            min_v.y = min(min_v.y, wco.y)
            min_v.z = min(min_v.z, wco.z)
            max_v.x = max(max_v.x, wco.x)
            max_v.y = max(max_v.y, wco.y)
            max_v.z = max(max_v.z, wco.z)
        ev.to_mesh_clear()

    # --- True Outward-Raycast Clipping Check (handles double-walled garments accurately!) ---
    def _eval_world_verts_and_normals(obj: bpy.types.Object):
        ev = obj.evaluated_get(depsgraph)
        me = ev.to_mesh()
        mw = ev.matrix_world
        mn = mw.to_3x3().inverted_safe().transposed()
        items = [(mw @ v.co, (mn @ v.normal).normalized()) for v in me.vertices]
        ev.to_mesh_clear()
        return items

    def _count_exposed_raycast(
        inner_items,
        outer_objs: List[bpy.types.Object],
        mode: str = "normal",
        max_dist: float = 0.45,
    ) -> int:
        """A covered inner vertex clips ONLY if an inward ray from outside fails to hit any garment before skin!

        Note: BVHTree.FromObject operates in each object's LOCAL space, so rays must be transformed
        via `obj.matrix_world.inverted()`. Outward radial blending prevents armpit/groin normals from
        shooting inward into internal body cavities.
        """
        bvh_entries = [(BVHTree.FromObject(o, depsgraph), o.matrix_world.inverted()) for o in outer_objs]
        exposed = 0
        for pt, nrm in inner_items:
            if mode == "torso_arms":
                rad = Vector((pt.x, pt.y, 0.0))
                rad_dir = rad.normalized() if rad.length > 1e-4 else Vector((nrm.x, nrm.y, 0.0)).normalized()
                ray_dir = (rad_dir * 0.65 + Vector((nrm.x, nrm.y, nrm.z * 0.35)) * 0.35).normalized()
            elif mode == "legs":
                lx = 0.090 if pt.x >= 0.0 else -0.090
                rad = Vector((pt.x - lx, pt.y + 0.015, 0.0))
                rad_dir = rad.normalized() if rad.length > 1e-4 else Vector((nrm.x, nrm.y, 0.0)).normalized()
                ray_dir = (rad_dir * 0.55 + Vector((nrm.x, nrm.y, 0.0)) * 0.45).normalized()
            else:
                ray_dir = Vector((nrm.x, nrm.y, nrm.z * 0.55))
                ray_dir = ray_dir.normalized() if ray_dir.length >= 1e-5 else nrm
            ray_origin_w = pt + ray_dir * max_dist
            ray_target_w = pt - ray_dir * 0.0012
            covered = False
            for bvh, inv_m in bvh_entries:
                ro_l = inv_m @ ray_origin_w
                rt_l = inv_m @ ray_target_w
                vec_l = rt_l - ro_l
                dist_l = vec_l.length
                if dist_l > 1e-6:
                    hit_loc, _hn, _hi, hit_d = bvh.ray_cast(ro_l, vec_l / dist_l, dist_l)
                    if hit_loc is not None and hit_d <= dist_l:
                        covered = True
                        break
            if not covered:
                exposed += 1
        return exposed

    body_items = _eval_world_verts_and_normals(char_objs["Char_Body"])
    head_items = _eval_world_verts_and_normals(char_objs["Char_Head"])

    sh_x, sh_z = 0.158, 1.130
    covered_torso_arms = [
        (p, n) for (p, n) in body_items
        if 0.725 <= p.z <= 1.155
        and (
            abs(p.x) < 0.175
            or ((abs(p.x) - sh_x) * 0.544639 + (sh_z - p.z) * 0.838671) <= 0.352
        )
    ]
    # Exclude bare A-pose hands/fingers hanging at |X| >= 0.22 m
    covered_legs = [
        (p, n) for (p, n) in body_items
        if 0.080 <= p.z < 0.725 and 0.024 < abs(p.x) < 0.220
    ]
    covered_feet = [
        (p, n) for (p, n) in body_items
        if 0.003 <= p.z < 0.080
    ]
    covered_crown = [
        (p, n) for (p, n) in head_items
        if p.z >= 1.464
    ]

    all_garments = (
        outfit_groups.get("top", [])
        + outfit_groups.get("bottoms", [])
        + outfit_groups.get("shoes", [])
    )
    clip_torso_arms = _count_exposed_raycast(covered_torso_arms, all_garments, mode="torso_arms")
    clip_legs = _count_exposed_raycast(covered_legs, all_garments, mode="legs")
    clip_feet = _count_exposed_raycast(covered_feet, all_garments, mode="normal", max_dist=0.20)
    clip_crown = _count_exposed_raycast(covered_crown, outfit_groups.get("hat", []), mode="normal", max_dist=0.25)

    # Hair-vs-Ear clearance check (using local-space BVH of Char_Ear_L/R!)
    hair_items = []
    for ho in outfit_groups.get("hair", []):
        hair_items.extend(_eval_world_verts_and_normals(ho))
    ear_entries = [
        (BVHTree.FromObject(char_objs[en], depsgraph), char_objs[en].matrix_world.inverted())
        for en in ("Char_Ear_L", "Char_Ear_R")
    ]
    hair_in_ear = 0
    for hp, _hn in hair_items:
        if abs(hp.x) > 0.168:
            for eb, inv_e in ear_entries:
                hp_l = inv_e @ hp
                loc, nrm, _i, _d = eb.find_nearest(hp_l)
                if loc is not None and (hp_l - loc).dot(nrm) < -0.0005:
                    hair_in_ear += 1

    # Hair-vs-Cap check: outer surface of upper hair (Z >= 1.462) must sit cleanly inside Outfit_Cap!
    upper_hair = [(hp, hn) for (hp, hn) in hair_items if hp.z >= 1.462 and (hp.x * hn.x + hp.y * hn.y) > 0.0]
    hair_outside_cap = _count_exposed_raycast(upper_hair, outfit_groups.get("hat", []), mode="normal", max_dist=0.25)

    clipping_report = {
        "torso_arms_protruding_verts": clip_torso_arms,
        "legs_protruding_verts": clip_legs,
        "feet_protruding_verts": clip_feet,
        "crown_protruding_verts": clip_crown,
        "hair_inside_ear_verts": hair_in_ear,
        "hair_outside_cap_verts": hair_outside_cap,
        "total_clipping_violations": (
            clip_torso_arms + clip_legs + clip_feet + clip_crown + hair_in_ear + hair_outside_cap
        ),
    }

    return {
        "bbox_min": tuple(round(c, 4) for c in min_v),
        "bbox_max": tuple(round(c, 4) for c in max_v),
        "total_height_with_cap_m": round(max_v.z - min_v.z, 4),
        "sole_min_z_m": round(min_v.z, 5),
        "total_base_quads": base_quads,
        "total_subd_quads": subd_quads,
        "wardrobe_slots": per_slot_quads,
        "non_quads": non_quads,
        "non_manifold_edges": non_manifold_edges,
        "clipping": clipping_report,
    }


def build_and_render_hero(
    project_root: str,
    prefix: str = "char_hero_v1b",
    include_pocket_closeup: bool = True,
) -> Dict[str, Any]:
    """Build Character_Base + modular Grey Hoodie Hero Outfit, save .blend, and render sheet."""
    clear_scene()

    char_spec = CharacterSpec()
    outfit_spec = OutfitSpec()

    materials = build_character_materials(char_spec)
    build_wardrobe_materials(outfit_spec, materials)

    char_objs = build_character_base(char_spec, materials)
    outfit_groups = build_wardrobe_outfit(char_spec, outfit_spec, char_objs, materials)
    build_lookdev_studio()

    metrics = inspect_hero_metrics_and_clipping(char_objs, outfit_groups)

    blend_dir = os.path.join(project_root, "blender", "characters")
    renders_dir = os.path.join(project_root, "blender", "renders")
    os.makedirs(blend_dir, exist_ok=True)
    os.makedirs(renders_dir, exist_ok=True)

    blend_path = os.path.join(blend_dir, "hero_grey_hoodie_v1.blend")
    render_paths = render_turnaround_sheet(
        renders_dir=renders_dir,
        prefix=prefix,
        tile_size=800,
        face_target_z=1.40,
        face_dist=1.18,
    )
    if include_pocket_closeup:
        render_paths["pocket_closeup"] = render_pocket_closeup(
            renders_dir=renders_dir,
            prefix=prefix,
            tile_size=800,
        )

    bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    return {
        "blend_path": blend_path,
        "renders": render_paths,
        "metrics": metrics,
    }


if __name__ == "__main__":
    root_dir = os.path.abspath(os.path.join(_THIS_DIR, "..", "..", ".."))
    result = build_and_render_hero(project_root=root_dir, prefix="char_hero_v1b")
    print("HERO_BUILD_RESULT:", result)
