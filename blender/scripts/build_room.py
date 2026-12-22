"""Headless build of the clubhouse room: textures, geometry, baked lightmaps, GLB and `room.json`.

Usage:
    blender -b --factory-startup -P blender/scripts/build_room.py -- --out-dir <godot/assets/room>
        [--lightmap 1024] [--samples 96] [--skip textures,bake] [--blend <file.blend>] [--report <json>]

`--skip textures` reuses the texture files already in the output folder. `--skip bake` reuses the
lightmaps, which is only valid while the geometry (and so the lightmap UV layout) is unchanged.
Normally run through `python tools/build_room.py`, which also draws the poster atlas.
"""

import argparse
import json
import os
import sys
import time
from typing import Any, Dict, List

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from room_engine import audit, bake, builders, exterior, layout, meshkit, props, texgen  # noqa: E402

WOOD_TEXTURES: Dict[str, texgen.WoodSpec] = {
    "wall": texgen.WoodSpec(size=2048, seed=11, planks=16, joints_per_plank=(0, 1), light=(0.345, 0.225, 0.15), dark=(0.195, 0.115, 0.078)),
    "floor": texgen.WoodSpec(size=2048, seed=23, planks=14, joints_per_plank=(1, 2), gap_px=2.4, light=(0.33, 0.215, 0.14),
                             dark=(0.185, 0.11, 0.07), roughness=(0.42, 0.60), seam_dirt=0.45, knots=6),
    "wood": texgen.WoodSpec(size=1024, seed=5, planks=1, ring_px=(11.0, 11.0), warp=1.6, arch=3.0, knots=2,
                            light=(0.56, 0.37, 0.22), dark=(0.35, 0.205, 0.115), plank_tint=0.0, hue_spread=0.0,
                            roughness=(0.46, 0.62), normal_strength=1.6),
}
TABLE_TEXTURE = texgen.TableTopSpec(size=2048, seed=7, world_size=layout.TABLE_TEX_WORLD, radius=layout.TABLE_RADIUS)


def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Clubhouse room build")
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--lightmap", type=int, default=1024)
    ap.add_argument("--samples", type=int, default=96)
    ap.add_argument("--skip", default="", help="Comma separated: textures, bake, audit")
    ap.add_argument("--blend", default="")
    ap.add_argument("--report", default="")
    ap.add_argument("--seed", type=int, default=7)
    return ap.parse_args(argv)


def build_textures(tex_dir: str) -> List[str]:
    paths: List[str] = []
    for name, spec in WOOD_TEXTURES.items():
        paths += texgen.save_maps(texgen.wood(spec), os.path.join(tex_dir, name), spec.normal_strength)
    paths += texgen.save_maps(texgen.table_top(TABLE_TEXTURE), os.path.join(tex_dir, "table"), TABLE_TEXTURE.normal_strength, wrap=False)
    paper, rug = texgen.WallpaperSpec(), texgen.RugSpec()
    paths += texgen.save_maps(texgen.wallpaper(paper), os.path.join(tex_dir, "wallpaper"), paper.normal_strength)
    paths += texgen.save_maps(texgen.rug_woven(rug), os.path.join(tex_dir, "rug"), rug.normal_strength, wrap=False)
    paths += texgen.save_maps(texgen.rug_runner(rug), os.path.join(tex_dir, "runner"), rug.normal_strength, wrap=False)
    paths += texgen.save_maps(texgen.fabric(), os.path.join(tex_dir, "fabric"), 1.6)
    return paths


def main() -> None:
    args = _parse_args()
    skip = {s.strip() for s in args.skip.split(",") if s.strip()}
    out_dir = os.path.abspath(args.out_dir)
    tex_dir = os.path.join(out_dir, "textures")
    os.makedirs(tex_dir, exist_ok=True)
    report: Dict[str, Any] = {"out_dir": out_dir}
    started = time.time()

    if "textures" not in skip:
        t0 = time.time()
        report["textures"] = [os.path.basename(p) for p in build_textures(tex_dir)]
        report["textures_seconds"] = round(time.time() - t0, 1)

    # Geometry.
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    collection = bpy.data.collections.new("Room")
    bpy.context.scene.collection.children.link(collection)
    kit = meshkit.Kit(args.seed, collection, bake.make_materials())
    info = builders.build_all(kit)
    loose = props.build_props(kit)
    devices = props.build_devices(kit)
    # Clip check, while every piece is still an object of its own: no cable, plug or drawer may run through
    # another piece. A room with a clip is not built (`audit_room.py` runs the same check alone, in seconds).
    clips = audit.room_clips(kit, devices)
    report["cables"] = len(kit.cables)
    report["clips"] = clips
    if clips and "audit" not in skip:
        for clip in clips:
            print("CLIP %s -> %s: %.1f mm deep over %.3f m, at %s" % (clip["what"], clip["into"], clip["depth_mm"], clip["length_m"], clip["at"]))
        print("ROOM_BUILD_FAIL %d clips; nothing was written" % len(clips))
        sys.exit(1)
    outside = exterior.build_exterior(kit)
    groups = kit.join()
    # The world outside is drawn unlit: its light goes into the vertex colours (glows and light pools keep theirs).
    exterior.shade_exterior(groups["Exterior"], moonlit=True)
    exterior.shade_exterior(groups["ExteriorShadow"], moonlit=False)
    prop_objects = [obj for name, obj in groups.items() if name.startswith("Prop_")]
    outside_objects = [obj for name, obj in groups.items() if name.startswith("Exterior")]
    lit = [groups["Shell"], groups["Furniture"], groups["Detail"]]
    report["triangles"] = {}
    for name, obj in groups.items():
        obj.data.calc_loop_triangles()
        report["triangles"][name] = len(obj.data.loop_triangles)

    bake.add_lightmap_uvs(lit, margin=2.5 / args.lightmap, density={groups["Detail"].name: 0.28, groups["Furniture"].name: 0.80},
                          strip_width=4.0 / args.lightmap)
    # The cables' strip layout was for the lightmap unwrap only: the lightmap has to stay the second UV channel.
    for obj in groups.values():
        if meshkit.STRIP_UV in obj.data.uv_layers:
            obj.data.uv_layers.remove(obj.data.uv_layers[meshkit.STRIP_UV])
    report["lightmap_uv"] = bake.lightmap_coverage(lit)
    report["uv_layers"] = {name: [layer.name for layer in obj.data.uv_layers] for name, obj in groups.items() if name in ("Shell", "Furniture", "Detail")}

    # Light bake.
    lightmaps = {kind: "textures/lightmap_%s.exr" % kind for kind in bake.LIGHTMAP_KINDS}
    lights = bake.make_lights(info)
    if "bake" not in skip:
        # The arcade's live screen lights the room (in a pass of its own: it follows the plug); the PC's is dark
        # (the PC starts off).
        report["bake"] = bake.bake_lightmaps(lit, [groups["Fairy"], groups["Backdrop"], groups["ScreenPc"]] + prop_objects + outside_objects,
                                             [groups["Emissive"], groups["ScreenArcade"]], lights, args.lightmap, args.samples,
                                             {kind: os.path.join(out_dir, rel) for kind, rel in lightmaps.items()})
        # Two objects' lightmap islands on one texel: one of them would wear the other's light.
        shared = max(stats["shared_texels"] for stats in report["bake"].values())
        if shared:
            print("ROOM_BUILD_FAIL the lightmap islands of different objects share %d texels; the room was not exported" % shared)
            sys.exit(1)
    for kind in lights.values():
        for light in kind:
            light.hide_render = False

    if args.blend:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend))

    # Export.
    bpy.ops.object.select_all(action="DESELECT")
    for obj in groups.values():
        obj.select_set(True)
    bpy.context.view_layer.objects.active = groups["Shell"]
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(out_dir, "clubhouse.glb"), export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_texcoords=True, export_normals=True, export_tangents=False, export_materials="EXPORT", export_image_format="NONE",
        export_vertex_color="ACTIVE", export_active_vertex_color_when_no_material=True, export_all_vertex_colors=False,
        export_animations=False, export_skins=False, export_morph=False, export_lights=False, export_cameras=False,
    )

    fill_lights = []
    # A neon sign lights the room in front of it, not the shelf under it (a box in the shelf turned red).
    for sign in info["neon"]:
        if sign["fill_energy"] > 0.0:
            fill_lights.append({"id": sign["id"], "position": layout.to_godot(sign["position"]), "color": list(sign["color"]),
                                "energy": sign["fill_energy"], "range": 3.0,
                                "direction": layout.to_godot(sign["facing"]), "spot_angle": 55.0})
    fill_lights.append({"id": "arcade", "position": layout.to_godot(info["arcade"]["lights"][0]["position"]), "color": list(layout.ARCADE_GLOW),
                        "energy": 0.55, "range": 2.4})
    # The PC's screen: the game switches this light with the PC.
    corners = info["pc"]["screen_corners"]
    screen_mid = [sum(c[i] for c in corners) / 4.0 for i in range(3)]
    pc_light = (screen_mid[0] + 0.30, screen_mid[1], screen_mid[2])         # 30 cm in front of the west-wall screen
    fill_lights.append({"id": "pc", "position": layout.to_godot(pc_light), "color": list(layout.SCREEN_BLUE), "energy": 0.5, "range": 2.2})
    lamp = layout.FLOOR_LAMP
    fill_lights.append({"id": "floor_lamp", "position": layout.to_godot((lamp["position"][0] - 0.48, lamp["position"][1] - 0.12, lamp["height"] - 0.15)),
                        "color": list(layout.WARM_BULB), "energy": 0.42, "range": 3.0})
    room = layout.export_dict(fill_lights, {"size": args.lightmap, **lightmaps}, loose,
                              {**layout.export_stations(info["arcade"], info["pc"]), **layout.export_devices(devices, outside, builders.plinth_top())})
    with open(os.path.join(out_dir, "room.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(room, handle, indent=1)

    report["seconds"] = round(time.time() - started, 1)
    if args.report:
        with open(os.path.abspath(args.report), "w", encoding="utf-8", newline="\n") as handle:
            json.dump(report, handle, indent=1)
    print("ROOM_BUILD_OK %s" % json.dumps(report))


if __name__ == "__main__":
    main()
