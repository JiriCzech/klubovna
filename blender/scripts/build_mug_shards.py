"""Headless build of the pieces a tea mug breaks into: `mug_shards.glb`.

Usage:
    blender -b --factory-startup -P blender/scripts/build_mug_shards.py -- --out-dir <godot/assets/props>

Normally run through `python tools/build_mug_shards.py`. For each mug of the room (`props.MUG_COLORS`) the pieces
`MugShard<mug>_<nn>` are cut from the mug's own shape (`props.build_mug_shards`): they fit together into the mug,
with the origin in the middle of its base, so the game puts them where the mug was and lets them fly apart. Colours
are in the vertex colours, the material is the room's `M_Gloss`. The room itself is not rebuilt for this.
"""

import argparse
import json
import os
import sys

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from room_engine import bake, meshkit, props  # noqa: E402

import build_arena  # noqa: E402


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Mug shards build")
    ap.add_argument("--out-dir", required=True)
    args = ap.parse_args(argv)
    out_dir = os.path.abspath(args.out_dir)
    os.makedirs(out_dir, exist_ok=True)

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    collection = bpy.data.collections.new("MugShards")
    bpy.context.scene.collection.children.link(collection)
    kit = meshkit.Kit(31, collection, bake.make_materials())
    counts = {}
    for index in range(len(props.MUG_COLORS)):
        counts["mug_%d" % index] = props.build_mug_shards(kit, index)
    pieces = kit.join("")
    triangles = 0
    for obj in pieces.values():
        obj.data.calc_loop_triangles()
        triangles += len(obj.data.loop_triangles)
    build_arena.export(os.path.join(out_dir, "mug_shards.glb"), list(pieces.values()), True)
    print("MUG_SHARDS_BUILD_OK %s" % json.dumps({"pieces": counts, "objects": len(pieces), "triangles": triangles}))


if __name__ == "__main__":
    main()
