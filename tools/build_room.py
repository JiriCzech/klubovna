"""Build the clubhouse room assets into `godot/assets/room/` (generated, not tracked by git).

Steps:
    1. poster and screen atlas (Pillow, `tools/room_posters.py`)
    2. Blender, headless: textures, geometry, lightmap bake, `clubhouse.glb`, `room.json`
       (`blender/scripts/build_room.py`)
    3. Godot `.import` files with the settings these assets need (only where none exists yet)

Usage:
    python tools/build_room.py                    # full build, about 8 minutes
    python tools/build_room.py --draft            # small noisy lightmap, about 1.5 minutes
    python tools/build_room.py --skip textures,bake   # geometry only; lightmaps must still fit!

Afterwards run the Godot import:  godot --headless --path godot --import
"""

import argparse
import json
import os
import subprocess
import sys
import time
from typing import Dict, List

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(REPO, "blender", "scripts")
sys.path.insert(0, SCRIPTS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from room_engine import layout  # noqa: E402  (pure data, no bpy)

RES_ROOT = "res://assets/room/"

TEXTURE_PARAMS_COMMON = {
    "compress/lossy_quality": "0.7", "compress/hdr_compression": "1", "compress/channel_pack": "0", "mipmaps/limit": "-1",
    "roughness/mode": "0", "roughness/src_normal": '""', "process/fix_alpha_border": "true", "process/premult_alpha": "false",
    "process/normal_map_invert_y": "false", "process/hdr_as_srgb": "false", "process/hdr_clamp_exposure": "false",
    "process/size_limit": "0", "detect_3d/compress_to": "0",
}
# kind -> the import parameters that differ: compression mode (0 lossless, 2 VRAM), BC7 instead of DXT, normal map, mipmaps
TEXTURE_KINDS = {
    "albedo": {"compress/mode": "2", "compress/high_quality": "true", "compress/normal_map": "0", "mipmaps/generate": "true"},
    "normal": {"compress/mode": "2", "compress/high_quality": "false", "compress/normal_map": "1", "mipmaps/generate": "true"},
    "orm": {"compress/mode": "2", "compress/high_quality": "false", "compress/normal_map": "0", "mipmaps/generate": "true"},
    "lightmap": {"compress/mode": "0", "compress/high_quality": "false", "compress/normal_map": "0", "mipmaps/generate": "false"},
}
SCENE_PARAMS = {
    "meshes/ensure_tangents": "true", "meshes/generate_lods": "false", "meshes/create_shadow_meshes": "true",
    "meshes/light_baking": "0", "animation/import": "false",
}


def _default_tool(env: str, relative: str) -> str:
    return os.environ.get(env, os.path.normpath(os.path.join(REPO, relative)))


def texture_kind(filename: str) -> str:
    stem = os.path.splitext(filename)[0]
    if stem.startswith("lightmap"):
        return "lightmap"
    for kind in ("normal", "orm"):
        if stem.endswith("_" + kind):
            return kind
    return "albedo"


def write_import_files(out_dir: str) -> List[str]:
    """Write a `.import` file next to every asset that has none (Godot completes it on the next import)."""
    written: List[str] = []

    def write(path: str, importer: str, kind: str, res_path: str, params: Dict[str, str]) -> None:
        target = path + ".import"
        if os.path.exists(target):
            return
        lines = ["[remap]", "", 'importer="%s"' % importer, 'type="%s"' % kind, "", "[deps]", "", 'source_file="%s"' % res_path, "", "[params]", ""]
        lines += ["%s=%s" % item for item in params.items()]
        with open(target, "w", encoding="utf-8", newline="\n") as handle:
            handle.write("\n".join(lines) + "\n")
        written.append(os.path.relpath(target, out_dir))

    write(os.path.join(out_dir, "clubhouse.glb"), "scene", "PackedScene", RES_ROOT + "clubhouse.glb", SCENE_PARAMS)
    tex_dir = os.path.join(out_dir, "textures")
    for name in sorted(os.listdir(tex_dir)):
        if os.path.splitext(name)[1].lower() not in (".png", ".exr"):
            continue
        params = dict(TEXTURE_KINDS[texture_kind(name)])
        params.update(TEXTURE_PARAMS_COMMON)
        write(os.path.join(tex_dir, name), "texture", "CompressedTexture2D", RES_ROOT + "textures/" + name, params)
    return written


def main() -> int:
    ap = argparse.ArgumentParser(description="Build the clubhouse room assets")
    ap.add_argument("--out", default=os.path.join(REPO, "godot", "assets", "room"))
    ap.add_argument("--work", default=os.path.join(REPO, "build", "room"))
    ap.add_argument("--lightmap", type=int, default=1024)
    ap.add_argument("--samples", type=int, default=96)
    ap.add_argument("--draft", action="store_true", help="512 px lightmap with 24 samples")
    ap.add_argument("--skip", default="", help="Comma separated: atlas, textures, bake")
    ap.add_argument("--blend", action="store_true", help="Also save build/room/clubhouse.blend")
    ap.add_argument("--blender", default=_default_tool("KLUB_BLENDER", "../../blender-5.3.0-windows-x64/blender.exe"))
    args = ap.parse_args()
    skip = {s.strip() for s in args.skip.split(",") if s.strip()}
    if args.draft:
        args.lightmap, args.samples = 512, 24
    out_dir = os.path.abspath(args.out)
    work_dir = os.path.abspath(args.work)
    os.makedirs(os.path.join(out_dir, "textures"), exist_ok=True)
    os.makedirs(work_dir, exist_ok=True)
    started = time.time()

    if "atlas" not in skip:
        import room_posters
        room_posters.build_atlas(os.path.join(out_dir, "textures", "atlas.png"), layout.ATLAS_SIZE, layout.ATLAS_RECTS)
        print("atlas: textures/atlas.png")

    report_path = os.path.join(work_dir, "report.json")
    log_path = os.path.join(work_dir, "blender.log")
    command = [args.blender, "-b", "--factory-startup", "-P", os.path.join(SCRIPTS, "build_room.py"), "--", "--out-dir", out_dir,
               "--lightmap", str(args.lightmap), "--samples", str(args.samples), "--report", report_path]
    blender_skip = sorted(skip & {"textures", "bake"})
    if blender_skip:
        command += ["--skip", ",".join(blender_skip)]
    if args.blend:
        command += ["--blend", os.path.join(work_dir, "clubhouse.blend")]
    print("blender: lightmap %d px, %d samples (log: %s)" % (args.lightmap, args.samples, os.path.relpath(log_path, REPO)))
    with open(log_path, "w", encoding="utf-8") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
    with open(log_path, encoding="utf-8", errors="replace") as log:
        lines = log.read().splitlines()
    ok = any(line.startswith("ROOM_BUILD_OK") for line in lines)
    if result.returncode != 0 or not ok:
        # A cable, plug or drawer that runs through another piece stops the build before anything is written.
        for line in lines:
            if line.startswith(("CLIP ", "ROOM_BUILD_FAIL")):
                print(line)
        print("ROOM BUILD FAILED, see %s" % log_path)
        return 1
    with open(report_path, encoding="utf-8") as handle:
        report = json.load(handle)
    print("clip check: %d cables, the plugs and the drawers run through nothing" % report["cables"])
    print("triangles: %s" % report["triangles"])
    print("lightmap layout: %.0f %% of the atlas used, texels per metre: %s" % (
        100.0 * report["lightmap_uv"]["used"],
        ", ".join("%s %.0f" % (name, scale * args.lightmap) for name, scale in sorted(report["lightmap_uv"]["uv_per_metre"].items()))))
    if "bake" in report:
        print("bake: " + ", ".join("%s %.0f s" % (kind, stats["seconds"]) for kind, stats in report["bake"].items()))
        print("lightmap islands: %d texels covered, none shared between objects" % max(stats["covered_texels"] for stats in report["bake"].values()))

    written = write_import_files(out_dir)
    if written:
        print("import files written: %d" % len(written))
    print("ROOM_OK in %.0f s -> %s" % (time.time() - started, os.path.relpath(out_dir, REPO)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
