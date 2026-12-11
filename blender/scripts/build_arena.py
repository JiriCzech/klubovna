"""Headless build of the zombie finale's arena: `arena.glb`, `items.glb` and `arena.json`.

Usage:
    blender -b --factory-startup -P blender/scripts/build_arena.py -- --out-dir <godot/assets/arena> [--blend <file>] [--report <json>]

Normally run through `python tools/build_arena.py`. Nothing is baked: the arena is drawn with the exterior's
look (light in the vertex colours) and lit on top in the game.
"""

import argparse
import json
import os
import sys
import time
from typing import Any, Dict, Tuple

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from arena_engine import arena  # noqa: E402
from room_engine import bake, exterior, meshkit  # noqa: E402

# Hand-held things: real PBR materials (base colour sRGB, metallic, roughness, emission strength). Metallic stays
# at 0.5 or below: without reflections a fully metallic surface renders almost black in Godot.
ITEM_MATERIALS: Dict[str, Tuple[Tuple[float, float, float], float, float, float]] = {
    "M_GunPolymer": ((0.055, 0.055, 0.06), 0.0, 0.62, 0.0),
    "M_GunSteel": ((0.13, 0.13, 0.14), 0.5, 0.34, 0.0),
    "M_GunDark": ((0.035, 0.035, 0.04), 0.3, 0.5, 0.0),
    "M_Brass": ((0.78, 0.57, 0.26), 0.5, 0.3, 0.0),
    "M_HatchetWood": ((0.50, 0.33, 0.18), 0.0, 0.7, 0.0),
    "M_HatchetSteel": ((0.36, 0.37, 0.39), 0.5, 0.32, 0.0),
    "M_TorchBody": ((0.07, 0.07, 0.08), 0.3, 0.45, 0.0),
    "M_TorchLens": ((1.0, 0.96, 0.86), 0.0, 0.2, 4.0),
}
LIT_GROUPS = ("Exterior", "House", "Props", "Gate", "Wreck")


def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Zombie finale arena build")
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--blend", default="")
    ap.add_argument("--report", default="")
    return ap.parse_args(argv)


def item_materials() -> Dict[str, bpy.types.Material]:
    materials = {}
    for name, (color, metallic, roughness, emission) in ITEM_MATERIALS.items():
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = meshkit.linear_color(color)
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
        if emission > 0.0:
            bsdf.inputs["Emission Color"].default_value = meshkit.linear_color(color)
            bsdf.inputs["Emission Strength"].default_value = emission
        materials[name] = mat
    return materials


def _enum_or(op_props, prop: str, wanted: str, fallback: str) -> str:
    items = [i.identifier for i in op_props[prop].enum_items]
    return wanted if wanted in items else fallback


def export(path: str, objects, vertex_colors: bool) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    props = bpy.ops.export_scene.gltf.get_rna_type().properties
    color_mode = "ACTIVE" if vertex_colors else _enum_or(props, "export_vertex_color", "NONE", "MATERIAL")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_tangents=False, export_materials="EXPORT", export_image_format="NONE",
        export_vertex_color=color_mode, export_active_vertex_color_when_no_material=vertex_colors, export_all_vertex_colors=False,
        export_animations=False, export_skins=False, export_morph=False, export_lights=False, export_cameras=False,
    )


def main() -> None:
    args = _parse_args()
    out_dir = os.path.abspath(args.out_dir)
    os.makedirs(out_dir, exist_ok=True)
    report: Dict[str, Any] = {"out_dir": out_dir}
    started = time.time()

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    collection = bpy.data.collections.new("Arena")
    bpy.context.scene.collection.children.link(collection)
    kit = meshkit.Kit(2612, collection, bake.make_materials())
    rec, world = arena.build_arena(kit)
    groups = kit.join("Arena_")
    for name in LIT_GROUPS:
        exterior.shade_exterior(groups[name], moonlit=True)
    exterior.shade_exterior(groups["ExteriorShadow"], moonlit=False)
    exterior.shade_exterior(groups["WreckShadow"], moonlit=False)
    report["triangles"] = {}
    for name, obj in groups.items():
        obj.data.calc_loop_triangles()
        report["triangles"][name] = len(obj.data.loop_triangles)
    export(os.path.join(out_dir, "arena.glb"), list(groups.values()), True)

    items_collection = bpy.data.collections.new("Items")
    bpy.context.scene.collection.children.link(items_collection)
    item_kit = meshkit.Kit(5, items_collection, item_materials())
    items = arena.build_items(item_kit)
    item_groups = item_kit.join("Item_")
    for name, obj in item_groups.items():
        obj.data.calc_loop_triangles()
        report["triangles"]["Item_" + name] = len(obj.data.loop_triangles)
    export(os.path.join(out_dir, "items.glb"), list(item_groups.values()), False)

    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend))

    data = arena.export_dict(rec, world)
    data["items"] = items
    with open(os.path.join(out_dir, "arena.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(data, handle, indent=1)
    report["counts"] = {key: len(value) for key, value in data.items() if isinstance(value, list)}
    report["pine_colliders"] = data["pine_colliders"]
    report["seconds"] = round(time.time() - started, 1)
    if args.report:
        with open(os.path.abspath(args.report), "w", encoding="utf-8", newline="\n") as handle:
            json.dump(report, handle, indent=1)
    print("ARENA_BUILD_OK %s" % json.dumps(report))


if __name__ == "__main__":
    main()
