"""Exports the game as one Windows exe.

    python tools/export_windows.py [--out DIR] [--godot PATH]

Needs the Godot 4.7.2 export templates (Windows x86_64) installed under
%APPDATA%/Godot/export_templates/4.7.2.stable/, and the generated assets
(tools/build_parts.py, tools/build_room.py) imported.

Writes godot/export_presets.cfg (git ignores it; this script is its source), imports the
project, exports the release build with the data embedded in the exe, and prints EXPORT_OK.
"""
import argparse
import subprocess
import sys
from pathlib import Path

import build_stamp

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "godot"
DEFAULT_GODOT = ROOT.parent.parent / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
PRESET_NAME = "Windows Desktop"
EXE_NAME = "Klubovna.exe"
VERSION = "0.1.0.0"

# catalog.json, room.json and the cloth textures' cloth_textures.json are read as plain files, so they must be
# named here: the exporter only takes resources by itself. Editor add-ons and tests stay out of the game.
PRESET = f"""[preset.0]

name="{PRESET_NAME}"
platform="Windows Desktop"
runnable=true
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="*.json"
exclude_filter="addons/*, tests/*"
export_path=""
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=0
binary_format/embed_pck=true
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
binary_format/architecture="x86_64"
codesign/enable=false
application/modify_resources=true
application/icon="res://assets/ui/icon.ico"
application/console_wrapper_icon=""
application/icon_interpolation=4
application/file_version="{VERSION}"
application/product_version="{VERSION}"
application/company_name=""
application/product_name="Klubovna"
application/file_description="Klubovna"
application/copyright=""
application/trademarks=""
application/export_angle=0
application/export_d3d12=0
application/d3d12_agility_sdk_multiarch=true
ssh_remote_deploy/enabled=false
"""


def run(godot: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run([str(godot), "--headless", "--path", str(PROJECT), *args], capture_output=True, text=True, errors="replace")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, default=ROOT / "build" / "windows")
    parser.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    args = parser.parse_args()

    for needed in ("assets/characters/parts/catalog.json", "assets/characters/parts/textures/cloth_textures.json",
                   "assets/room/room.json", "assets/ui/icon.ico"):
        if not (PROJECT / needed).exists():
            print(f"EXPORT_FAIL missing godot/{needed} (build the assets first)")
            return 1

    (PROJECT / "export_presets.cfg").write_text(PRESET, encoding="utf-8", newline="\n")
    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    exe = out_dir / EXE_NAME
    if exe.exists():
        exe.unlink()

    print("build", build_stamp.write(PROJECT))
    try:
        return export(args.godot, out_dir, exe)
    finally:
        build_stamp.remove(PROJECT)


def export(godot: Path, out_dir: Path, exe: Path) -> int:
    imported = run(godot, "--import")
    if imported.returncode != 0:
        print(imported.stdout[-2000:], imported.stderr[-2000:])
        print("EXPORT_FAIL import")
        return 1
    exported = run(godot, "--export-release", PRESET_NAME, str(exe))
    log = exported.stdout + exported.stderr
    (out_dir / "export.log").write_text(log, encoding="utf-8")
    problems = [line for line in log.splitlines() if "ERROR" in line or "WARNING" in line]
    for line in problems[:20]:
        print(line)
    if exported.returncode != 0 or not exe.exists():
        print("EXPORT_FAIL see", out_dir / "export.log")
        return 1
    print(f"EXPORT_OK {exe} {exe.stat().st_size / 1e6:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
