"""Build the police car of the night the evening turns: `godot/assets/arena/police_car.glb` and `police_car.json`.

    python tools/build_police_car.py

One headless Blender run (`blender/scripts/build_police_car.py`), then the Godot `.import` file with the arena's
import settings (written only where none exists). Ends with `POLICE_CAR_OK` or `POLICE_CAR_FAIL`.
"""

import argparse
import os
import subprocess
import sys

REPO = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import build_arena  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser(description="Build the police car")
    ap.add_argument("--out", default=os.path.join(REPO, "godot", "assets", "arena"))
    ap.add_argument("--work", default=os.path.join(REPO, "build", "arena"))
    ap.add_argument("--blender", default=os.environ.get("KLUB_BLENDER", os.path.normpath(os.path.join(REPO, "../../blender-5.3.0-windows-x64/blender.exe"))))
    args = ap.parse_args()
    out_dir = os.path.abspath(args.out)
    os.makedirs(args.work, exist_ok=True)
    log_path = os.path.join(args.work, "police_car.log")
    command = [args.blender, "-b", "--factory-startup", "-P", os.path.join(REPO, "blender", "scripts", "build_police_car.py"), "--",
               "--out-dir", out_dir]
    with open(log_path, "w", encoding="utf-8") as log:
        result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
    with open(log_path, encoding="utf-8", errors="replace") as log:
        lines = [line.strip() for line in log if line.startswith("POLICE_CAR_BUILD_OK")]
    if result.returncode != 0 or not lines:
        print("POLICE_CAR_FAIL see %s" % log_path)
        return 1
    print(lines[-1])
    build_arena.write_import_file(os.path.join(out_dir, "police_car.glb"), build_arena.RES_ROOT + "police_car.glb")
    print("POLICE_CAR_OK -> %s" % os.path.relpath(out_dir, REPO))
    return 0


if __name__ == "__main__":
    sys.exit(main())
