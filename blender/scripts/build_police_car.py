"""Headless build of the police car that drives up on the night the evening turns: `police_car.glb` and
`police_car.json`.

Usage:
    blender -b --factory-startup -P blender/scripts/build_police_car.py -- --out-dir <godot/assets/arena>

Normally run through `python tools/build_police_car.py`. The car is the arena's own (`arena.build_car`), built at the
origin with its nose along +Y (Godot -Z) and no snow on it. Its parts are objects of their own, so the game can
move them: `Car_Body`, `Car_Lamps` (the headlights), `Car_BeaconL`, `Car_BeaconR` (the beacon's lenses) and
`Car_Door` (the driver's door, shut). Colours are in the vertex colours, like the arena's.
"""

import argparse
import json
import os
import sys

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from arena_engine import arena  # noqa: E402
from room_engine import bake, meshkit  # noqa: E402

import build_arena  # noqa: E402

CAR_COLOR = (0.80, 0.81, 0.82)


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Police car build")
    ap.add_argument("--out-dir", required=True)
    args = ap.parse_args(argv)
    out_dir = os.path.abspath(args.out_dir)
    os.makedirs(out_dir, exist_ok=True)

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    collection = bpy.data.collections.new("PoliceCar")
    bpy.context.scene.collection.children.link(collection)
    kit = meshkit.Kit(158, collection, bake.make_materials())
    arena.build_car(kit, None, 0.0, 0.0, 0.0, "estate", CAR_COLOR, snow=0.0, police=True, glow_lights=True, group="Body",
                    glow_group="Lamps", beacon_groups=("BeaconL", "BeaconR"), door_group="Door", ground=0.0)
    groups = kit.join("Car_")
    triangles = {}
    for name, obj in groups.items():
        obj.data.calc_loop_triangles()
        triangles[name] = len(obj.data.loop_triangles)
    build_arena.export(os.path.join(out_dir, "police_car.glb"), list(groups.values()), True)
    data = arena.police_car_points("estate")
    data["objects"] = ["Car_" + name for name in groups]
    with open(os.path.join(out_dir, "police_car.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(data, handle, indent=1)
    print("POLICE_CAR_BUILD_OK %s" % json.dumps(triangles))


if __name__ == "__main__":
    main()
