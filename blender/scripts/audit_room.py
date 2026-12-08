"""Clip check of the clubhouse room without building it: geometry only, no textures, no bake, no export.

    blender -b --factory-startup -P blender/scripts/audit_room.py -- [--json <file>]

Prints every cable (and plug lying on the floor) that runs through another piece of the room, then
ROOM_AUDIT_OK or ROOM_AUDIT_FAIL. The room build runs the same check and fails on a clip.
"""

import argparse
import json
import os
import sys

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from room_engine import audit, bake, builders, meshkit, props  # noqa: E402


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Clubhouse room clip check")
    ap.add_argument("--json", default="")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--contents", type=float, default=0.0,
                    help="Also list what lies in each drawer and reaches deeper than this (m) into its neighbour; for a look, not a verdict")
    args = ap.parse_args(argv)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    collection = bpy.data.collections.new("Room")
    bpy.context.scene.collection.children.link(collection)
    kit = meshkit.Kit(args.seed, collection, bake.make_materials())
    builders.build_all(kit)
    props.build_props(kit)
    devices = props.build_devices(kit)
    clips = audit.room_clips(kit, devices)
    for clip in clips:
        print("CLIP %s -> %s: %.1f mm deep over %.3f m, at %s" % (clip["what"], clip["into"], clip["depth_mm"], clip["length_m"], clip["at"]))
    if args.contents > 0.0:
        for group, objects in kit.groups.items():
            if group.startswith("Prop_Drawer"):
                for clip in audit.content_clips(group, objects, args.contents):
                    print("CONTENT %s -> %s: %.1f mm deep, at %s" % (clip["what"], clip["into"], clip["depth_mm"], clip["at"]))
    if args.json:
        with open(os.path.abspath(args.json), "w", encoding="utf-8", newline="\n") as handle:
            json.dump({"cables": [c["name"] for c in kit.cables], "clips": clips}, handle, indent=1)
    print("ROOM_AUDIT_FAIL %d clips of %d cables" % (len(clips), len(kit.cables)) if clips else "ROOM_AUDIT_OK %d cables" % len(kit.cables))
    sys.exit(1 if clips else 0)


if __name__ == "__main__":
    main()
