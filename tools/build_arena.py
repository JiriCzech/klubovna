"""Build the zombie finale's arena into `godot/assets/arena/` (generated, not tracked by git).

Blender, headless: the clubhouse from outside, the yard, the lane and the blocked road home (`arena.glb`), the
hand-held things (`items.glb`) and what the game needs to know about them (`arena.json`); then Godot `.import`
files where none exists yet. About half a minute.

Usage:
    python tools/build_arena.py [--blend]

Afterwards run the Godot import:  godot --headless --path godot --import
"""

import argparse
import json
import os
import subprocess
import sys
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(REPO, "blender", "scripts")
RES_ROOT = "res://assets/arena/"
SCENE_PARAMS = {
    "meshes/ensure_tangents": "true", "meshes/generate_lods": "false", "meshes/create_shadow_meshes": "true",
    "meshes/light_baking": "0", "animation/import": "false",
}


def write_import_file(path: str, res_path: str) -> bool:
    target = path + ".import"
    if os.path.exists(target):
        return False
    lines = ["[remap]", "", 'importer="scene"', 'type="PackedScene"', "", "[deps]", "", 'source_file="%s"' % res_path, "", "[params]", ""]
    lines += ["%s=%s" % item for item in SCENE_PARAMS.items()]
    with open(target, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")
    return True


def main() -> int:
    ap = argparse.ArgumentParser(description="Build the zombie finale's arena")
    ap.add_argument("--out", default=os.path.join(REPO, "godot", "assets", "arena"))
    ap.add_argument("--work", default=os.path.join(REPO, "build", "arena"))
    ap.add_argument("--blend", action="store_true", help="Also save build/arena/arena.blend")
    ap.add_argument("--blender", default=os.environ.get("KLUB_BLENDER", os.path.normpath(os.path.join(REPO, "../../blender-5.3.0-windows-x64/blender.exe"))))
    args = ap.parse_args()
    out_dir = os.path.abspath(args.out)
    work_dir = os.path.abspath(args.work)
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(work_dir, exist_ok=True)
    started = time.time()
    report_path = os.path.join(work_dir, "report.json")
    log_path = os.path.join(work_dir, "blender.log")
    command = [args.blender, "-b", "--factory-startup", "-P", os.path.join(SCRIPTS, "build_arena.py"), "--", "--out-dir", out_dir,
               "--report", report_path]
    if args.blend:
        command += ["--blend", os.path.join(work_dir, "arena.blend")]
    print("blender (log: %s)" % os.path.relpath(log_path, REPO))
    with open(log_path, "w", encoding="utf-8") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
    with open(log_path, encoding="utf-8", errors="replace") as log:
        ok = "ARENA_BUILD_OK" in log.read()
    if result.returncode != 0 or not ok:
        print("ARENA BUILD FAILED, see %s" % log_path)
        return 1
    with open(report_path, encoding="utf-8") as handle:
        report = json.load(handle)
    print("triangles: %s" % report["triangles"])
    print("arena.json: %s, pine colliders %d" % (report["counts"], report["pine_colliders"]))
    written = [name for name in ("arena.glb", "items.glb") if write_import_file(os.path.join(out_dir, name), RES_ROOT + name)]
    if written:
        print("import files written: %s" % ", ".join(written))
    print("ARENA_OK in %.0f s -> %s" % (time.time() - started, os.path.relpath(out_dir, REPO)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
