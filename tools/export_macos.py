"""Exports the game for macOS (Apple silicon and Intel) as one zip, from Windows.

    python tools/export_macos.py [--out DIR] [--godot PATH]

Needs `macos.zip` of the Godot 4.7.2 export templates under
%APPDATA%/Godot/export_templates/4.7.2.stable/ and the generated assets imported.

Works on a mirror of the project (`build/macos_project`): the Mac build wants ETC2/ASTC textures, and
importing them must not touch the project people work in. The mirror stays for the next export, so only
changed files are imported again. The result is a .zip because an .app written on Windows would lose the
executable flag. The build is signed ad hoc only: on the first start macOS asks for permission by hand
(System Settings, Privacy & Security, Open Anyway). Prints EXPORT_OK.
"""
import argparse
import re
import subprocess
import sys
import zipfile
from pathlib import Path

import build_stamp

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "godot"
MIRROR = ROOT / "build" / "macos_project"
DEFAULT_GODOT = ROOT.parent.parent / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
PRESET_NAME = "macOS"
ZIP_NAME = "Klubovna_mac.zip"
BUNDLE_ID = "cz.klubovna.game"
VERSION = "0.1.0"
NETWORK_REASON = "Klubovna se spojuje s ostatními hráči ve stejné síti."

# The official template holds one binary for both processors only, so the build is always universal.
PRESET = """[preset.0]

name="{name}"
platform="macOS"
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

export/distribution_type=1
binary_format/architecture="universal"
custom_template/debug=""
custom_template/release=""
debug/export_console_wrapper=0
application/bundle_identifier="{bundle}"
application/signature=""
application/app_category="Games"
application/short_version="{version}"
application/version="{version}"
application/copyright=""
application/min_macos_version_x86_64="10.15"
application/min_macos_version_arm64="11.00"
application/export_angle=0
application/additional_plist_content="<key>NSLocalNetworkUsageDescription</key><string>{reason}</string>"
display/high_res=true
xcode/platform_build="14C18"
xcode/sdk_version="13.1"
xcode/sdk_name="macosx13.1"
xcode/xcode_version="1420"
xcode/xcode_build="14C18"
codesign/codesign=1
codesign/installer_identity=""
codesign/apple_team_id=""
codesign/identity=""
codesign/entitlements/custom_file=""
codesign/entitlements/allow_jit_code_execution=false
codesign/entitlements/allow_unsigned_executable_memory=false
codesign/entitlements/allow_dyld_environment_variables=false
codesign/entitlements/disable_library_validation=true
codesign/entitlements/audio_input=false
codesign/entitlements/camera=false
codesign/entitlements/app_sandbox/enabled=false
notarization/notarization=0
texture_format/s3tc_bptc=true
texture_format/etc2_astc=true
"""


def mirror() -> bool:
    if not (MIRROR / ".godot").exists():
        # The first time the project's own import cache comes along: only the VRAM textures are imported again.
        subprocess.run(["robocopy", str(PROJECT / ".godot"), str(MIRROR / ".godot"), "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP",
                        "/MT:16"], capture_output=True, text=True)
    MIRROR.mkdir(parents=True, exist_ok=True)
    # /XO: the .import files the mirror wrote for its own textures are newer and stay. /MIR also removes what the project no longer has; robocopy's codes below 8 are successes.
    code = subprocess.run(["robocopy", str(PROJECT), str(MIRROR), "/MIR", "/XO", "/NFL", "/NDL", "/NJH", "/NJS", "/NP", "/MT:16",
                           "/XD", str(PROJECT / ".godot"), str(MIRROR / ".godot"),
                           "/XF", "export_presets.cfg"], capture_output=True, text=True).returncode
    settings = MIRROR / "project.godot"
    text = settings.read_text(encoding="utf-8")
    line = "textures/vram_compression/import_etc2_astc=true"
    if line not in text:
        text = re.sub(r"(?m)^\[rendering\]\s*$", "[rendering]\n\n" + line, text, count=1) if "[rendering]" in text \
            else text.rstrip() + "\n\n[rendering]\n\n" + line + "\n"
        settings.write_text(text, encoding="utf-8", newline="\n")
    return code < 8


def run(godot: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run([str(godot), "--headless", "--path", str(MIRROR), *args], capture_output=True, text=True,
                          errors="replace")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, default=ROOT / "build" / "macos")
    parser.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    args = parser.parse_args()

    if not mirror():
        print("EXPORT_FAIL mirror")
        return 1
    preset = PRESET.format(name=PRESET_NAME, bundle=BUNDLE_ID, version=VERSION, reason=NETWORK_REASON)
    (MIRROR / "export_presets.cfg").write_text(preset, encoding="utf-8", newline="\n")
    print("build", build_stamp.write(MIRROR))
    out_dir = args.out.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / ZIP_NAME
    if target.exists():
        target.unlink()

    imported = run(args.godot, "--import")
    (out_dir / "import.log").write_text(imported.stdout + imported.stderr, encoding="utf-8")
    if imported.returncode != 0:
        print("EXPORT_FAIL import, see", out_dir / "import.log")
        return 1
    exported = run(args.godot, "--export-release", PRESET_NAME, str(target))
    log = exported.stdout + exported.stderr
    (out_dir / "export.log").write_text(log, encoding="utf-8")
    for line in [line for line in log.splitlines() if "ERROR" in line or "WARNING" in line][:20]:
        print(line)
    if exported.returncode != 0 or not target.exists():
        print("EXPORT_FAIL see", out_dir / "export.log")
        return 1
    with zipfile.ZipFile(target) as archive:
        for info in archive.infolist():
            mode = (info.external_attr >> 16) & 0o777
            if "/MacOS/" in info.filename or info.filename.endswith((".pck", "CodeResources")):
                print(f"  {info.filename} {info.file_size / 1e6:.1f} MB mode {mode:o}")
    print(f"EXPORT_OK {target} {target.stat().st_size / 1e6:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
