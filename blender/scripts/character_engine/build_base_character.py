"""Main executable builder for Base Body & Face v1 (`base_character_v1.blend`)."""

import importlib
import os
import sys
from typing import Any, Dict
import bpy
import bmesh
from mathutils import Vector

# Ensure `blender/scripts` is on sys.path when executed inside Blender MCP
_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
_SCRIPTS_DIR = os.path.dirname(_THIS_DIR)
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

import character_engine.config as _cfg_mod
import character_engine.materials as _mat_mod
import character_engine.base_body as _body_mod
import character_engine.preview_rig as _rig_mod

# Reload submodules so iterative tweaks in MCP take effect immediately
importlib.reload(_cfg_mod)
importlib.reload(_mat_mod)
importlib.reload(_body_mod)
importlib.reload(_rig_mod)

from character_engine.config import CharacterSpec
from character_engine.materials import build_character_materials
from character_engine.base_body import build_character_base
from character_engine.preview_rig import build_lookdev_studio, render_turnaround_sheet


def clear_scene() -> None:
    """Cleanly remove all objects, orphan meshes, lights, cameras, and empty collections."""
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for col in list(bpy.data.collections):
        bpy.data.collections.remove(col)
    for mesh in list(bpy.data.meshes):
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    for lt in list(bpy.data.lights):
        if lt.users == 0:
            bpy.data.lights.remove(lt)
    for cam in list(bpy.data.cameras):
        if cam.users == 0:
            bpy.data.cameras.remove(cam)
    for mat in list(bpy.data.materials):
        if mat.users == 0:
            bpy.data.materials.remove(mat)


def inspect_character_metrics(char_objs: Dict[str, bpy.types.Object]) -> Dict[str, Any]:
    """Measure exact world bounding box, polycounts before/after SubD, and manifold health."""
    depsgraph = bpy.context.evaluated_depsgraph_get()

    base_polys = 0
    eval_polys = 0
    non_quads = 0
    non_manifold_edges = 0

    min_v = Vector((1e9, 1e9, 1e9))
    max_v = Vector((-1e9, -1e9, -1e9))

    for name, obj in char_objs.items():
        mesh = obj.data
        base_polys += len(mesh.polygons)
        for p in mesh.polygons:
            if len(p.vertices) != 4:
                non_quads += 1

        bm_chk = bmesh.new()
        bm_chk.from_mesh(mesh)
        non_manifold_edges += sum(1 for e in bm_chk.edges if not e.is_manifold)
        bm_chk.free()

        eval_obj = obj.evaluated_get(depsgraph)
        eval_mesh = eval_obj.to_mesh()
        eval_polys += len(eval_mesh.polygons)
        mat_w = eval_obj.matrix_world
        for v in eval_mesh.vertices:
            wco = mat_w @ v.co
            min_v.x = min(min_v.x, wco.x)
            min_v.y = min(min_v.y, wco.y)
            min_v.z = min(min_v.z, wco.z)
            max_v.x = max(max_v.x, wco.x)
            max_v.y = max(max_v.y, wco.y)
            max_v.z = max(max_v.z, wco.z)
        eval_obj.to_mesh_clear()

    # Head-only evaluated Z span
    head_eval = char_objs["Char_Head"].evaluated_get(depsgraph)
    head_mesh = head_eval.to_mesh()
    hz_min = min((head_eval.matrix_world @ v.co).z for v in head_mesh.vertices)
    hz_max = max((head_eval.matrix_world @ v.co).z for v in head_mesh.vertices)
    head_eval.to_mesh_clear()

    total_h = max_v.z - min_v.z
    head_h = hz_max - hz_min

    return {
        "bbox_min": tuple(round(c, 4) for c in min_v),
        "bbox_max": tuple(round(c, 4) for c in max_v),
        "total_height_m": round(total_h, 4),
        "head_height_m": round(head_h, 4),
        "head_ratio": round(total_h / head_h, 2) if head_h > 0 else 0.0,
        "arm_span_m": round(max_v.x - min_v.x, 4),
        "base_quads": base_polys,
        "subd_quads": eval_polys,
        "non_quads": non_quads,
        "non_manifold_edges": non_manifold_edges,
    }


def build_and_render(
    project_root: str,
    prefix: str = "char_base_v1",
) -> Dict[str, Any]:
    """Clean scene, build Character_Base + LookDev_Studio, save .blend, and render sheet."""
    clear_scene()

    spec = CharacterSpec()
    materials = build_character_materials(spec)
    char_objs = build_character_base(spec, materials)
    build_lookdev_studio()

    bpy.context.view_layer.update()
    metrics = inspect_character_metrics(char_objs)

    blend_dir = os.path.join(project_root, "blender", "characters")
    renders_dir = os.path.join(project_root, "blender", "renders")
    os.makedirs(blend_dir, exist_ok=True)
    os.makedirs(renders_dir, exist_ok=True)

    blend_path = os.path.join(blend_dir, "base_character_v1.blend")
    render_paths = render_turnaround_sheet(renders_dir=renders_dir, prefix=prefix, tile_size=800)

    bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    return {
        "blend_path": blend_path,
        "renders": render_paths,
        "metrics": metrics,
    }


if __name__ == "__main__":
    root_dir = os.path.abspath(os.path.join(_THIS_DIR, "..", "..", ".."))
    result = build_and_render(project_root=root_dir, prefix="char_base_v1")
    print("BUILD_RESULT:", result)
