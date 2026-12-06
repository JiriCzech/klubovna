"""Build every character part for the runtime assembler and write the part catalog.

    python tools/build_parts.py [--out godot/assets/characters/parts] [--jobs 4] [--only body-head-face,...]

One Blender session per archetype (`blender/scripts/build_parts.py`). A file is written by the session that
owns its dependency class, so nothing is built twice:

    body x head, hero face   -> hood pieces; with the hero head also the body file and the garments;
                                with the hero body also the head file and the head items
    hero body, head x face   -> head file and head items of the other face presets

The catalog (`catalog.json` next to the parts) lists axes, slots, parts, file patterns, colour channels and
hidden skin regions for the Godot assembler and the character creator. The cloth textures go to `textures/` next
to them (`blender/scripts/build_cloth_textures.py`), with their Godot `.import` settings. The parts are generated
output: they are not tracked in git, rebuild them with this script.
"""

import argparse
import importlib.util
import json
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from typing import Any, Dict, List, Optional, Tuple

REPO = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SCRIPTS = os.path.join(REPO, "blender", "scripts")
PRESET_DIR = os.path.join(SCRIPTS, "presets", "morphs")
HERO = "hero"
AXES = ("body", "head", "face")
CATALOG_VERSION = 1


def load_catalog_module():
    """`wardrobe/catalog.py` is pure data, but its package imports bpy: load the file on its own."""
    path = os.path.join(SCRIPTS, "character_engine", "wardrobe", "catalog.py")
    spec = importlib.util.spec_from_file_location("klub_part_catalog", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def discover_axes() -> Dict[str, List[Tuple[str, Optional[str]]]]:
    """Axis -> [(id, preset file)], the hero (no preset) first, then `<axis>_<id>.json` in name order."""
    axes: Dict[str, List[Tuple[str, Optional[str]]]] = {axis: [(HERO, None)] for axis in AXES}
    for name in sorted(os.listdir(PRESET_DIR)):
        stem, ext = os.path.splitext(name)
        if ext != ".json":
            continue
        for axis in AXES:
            if stem.startswith(axis + "_"):
                axes[axis].append((stem[len(axis) + 1:], os.path.join(PRESET_DIR, name)))
    return axes


def plan_sessions(axes: Dict[str, List[Tuple[str, Optional[str]]]]) -> List[Dict[str, Any]]:
    sessions: List[Dict[str, Any]] = []

    def _add(body, head, face, emit):
        sessions.append({
            "tag": f"{body[0]}-{head[0]}-{face[0]}", "body": body[0], "head": head[0], "face": face[0],
            "emit": emit, "morph_files": [p for p in (body[1], head[1], face[1]) if p],
        })

    hero_face = axes["face"][0]
    for body in axes["body"]:
        for head in axes["head"]:
            emit = ["body_head"]
            if head[0] == HERO:
                emit.append("body")
            if body[0] == HERO:
                emit.append("head_face")
            _add(body, head, hero_face, emit)
    for head in axes["head"]:
        for face in axes["face"][1:]:
            _add(axes["body"][0], head, face, ["head_face"])
    return sessions


def run_session(blender: str, session: Dict[str, Any], out_dir: str, work_dir: str) -> Dict[str, Any]:
    tag = session["tag"]
    manifest_path = os.path.join(work_dir, "manifests", f"{tag}.json")
    log_path = os.path.join(work_dir, "logs", f"{tag}.log")
    if os.path.isfile(manifest_path):
        os.remove(manifest_path)
    cmd = [
        blender, "-b", "--factory-startup", "-P", os.path.join(SCRIPTS, "build_parts.py"), "--",
        "--out-dir", out_dir, "--body", session["body"], "--head", session["head"], "--face", session["face"],
        "--emit", ",".join(session["emit"]), "--manifest", manifest_path,
    ]
    if session["morph_files"]:
        cmd += ["--morph"] + session["morph_files"]
    with open(log_path, "w", encoding="utf-8", errors="replace") as log:
        proc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, cwd=REPO)
    with open(log_path, "r", encoding="utf-8", errors="replace") as log:
        ok_line = any(line.startswith("PARTS_BUILD_OK") for line in log)
    if proc.returncode != 0 or not ok_line or not os.path.isfile(manifest_path):
        return {"tag": tag, "error": f"Blender build failed (exit {proc.returncode}), see {log_path}"}
    with open(manifest_path, "r", encoding="utf-8") as fh:
        return json.load(fh)


# Godot import settings of the cloth textures (the same as the room's): VRAM compressed with mipmaps, normal maps
# flagged as such. Written only where no `.import` file exists yet; Godot completes it on the next import.
TEXTURE_PARAMS_COMMON = {
    "compress/lossy_quality": "0.7", "compress/hdr_compression": "1", "compress/channel_pack": "0", "mipmaps/limit": "-1",
    "roughness/mode": "0", "roughness/src_normal": '""', "process/fix_alpha_border": "true", "process/premult_alpha": "false",
    "process/normal_map_invert_y": "false", "process/hdr_as_srgb": "false", "process/hdr_clamp_exposure": "false",
    "process/size_limit": "0", "detect_3d/compress_to": "0",
}
TEXTURE_KINDS = {
    "albedo": {"compress/mode": "2", "compress/high_quality": "true", "compress/normal_map": "0", "mipmaps/generate": "true"},
    "normal": {"compress/mode": "2", "compress/high_quality": "false", "compress/normal_map": "1", "mipmaps/generate": "true"},
    "orm": {"compress/mode": "2", "compress/high_quality": "false", "compress/normal_map": "0", "mipmaps/generate": "true"},
}


def build_textures(blender: str, out_dir: str, work_dir: str) -> Optional[str]:
    """Write the cloth textures into `<out_dir>/textures` and their `.import` files; returns an error or None."""
    tex_dir = os.path.join(out_dir, "textures")
    log_path = os.path.join(work_dir, "logs", "cloth_textures.log")
    cmd = [blender, "-b", "--factory-startup", "-P", os.path.join(SCRIPTS, "build_cloth_textures.py"), "--",
           "--out-dir", tex_dir]
    with open(log_path, "w", encoding="utf-8", errors="replace") as log:
        proc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, cwd=REPO)
    with open(log_path, "r", encoding="utf-8", errors="replace") as log:
        ok_line = any(line.startswith("CLOTH_TEXTURES_OK") for line in log)
    if proc.returncode != 0 or not ok_line:
        return f"cloth textures failed (exit {proc.returncode}), see {log_path}"
    for name in sorted(os.listdir(tex_dir)):
        stem, ext = os.path.splitext(name)
        target = os.path.join(tex_dir, name + ".import")
        if ext.lower() != ".png" or os.path.exists(target):
            continue
        kind = next((k for k in ("normal", "orm") if stem.endswith("_" + k)), "albedo")
        params = dict(TEXTURE_KINDS[kind])
        params.update(TEXTURE_PARAMS_COMMON)
        res_path = "res://assets/characters/parts/textures/" + name
        lines = ["[remap]", "", 'importer="texture"', 'type="CompressedTexture2D"', "", "[deps]", "",
                 'source_file="%s"' % res_path, "", "[params]", ""] + ["%s=%s" % item for item in params.items()]
        with open(target, "w", encoding="utf-8", newline="\n") as handle:
            handle.write("\n".join(lines) + "\n")
    return None


def build_catalog(cat, axes: Dict[str, List[Tuple[str, Optional[str]]]], manifests: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Static metadata (`wardrobe/catalog.py`) joined with what the builds wrote (node and material names)."""
    built: Dict[Tuple[str, str, str], Dict[str, Any]] = {}
    for manifest in manifests:
        for entry in manifest["files"]:
            key = (entry["slot"], entry["part"], entry["piece"])
            known = built.setdefault(key, {
                "pattern": entry["pattern"], "deps": entry["deps"], "nodes": entry["nodes"],
                "materials": entry["materials"],
            })
            if known["nodes"] != entry["nodes"] or known["materials"] != entry["materials"]:
                raise ValueError(f"{key}: node or material names differ between archetypes")

    def _files(slot: str, part_id: str) -> List[Dict[str, Any]]:
        out = []
        for (b_slot, b_part, piece), info in sorted(built.items()):
            if (b_slot, b_part) == (slot, part_id):
                out.append({"piece": piece, "file": info["pattern"], "deps": info["deps"], "nodes": info["nodes"],
                            "materials": info["materials"]})
        return out

    slots = []
    for slot in cat.SLOTS:
        parts = []
        for part_id, info in cat.PART_INFO[slot["id"]].items():
            files = _files(slot["id"], part_id)
            if not files and part_id != slot["none_id"]:
                raise ValueError(f"{slot['id']}/{part_id}: no file was built")
            used = {m for f in files for m in f["materials"]}
            missing = sorted(used - set(info.get("colors", {})))
            if missing:
                raise ValueError(f"{slot['id']}/{part_id}: materials without a colour channel: {missing}")
            part = {
                "id": part_id, "label": info["label"], "selectable": info.get("selectable", True), "files": files,
                "colors": info.get("colors", {}), "hides": info.get("hides", []),
            }
            if "under_hair" in info:
                part["under_hair"] = info["under_hair"]
            if "hides_head" in info:
                part["hides_head"] = list(info["hides_head"])
            parts.append(part)
        slots.append({
            "id": slot["id"], "label": slot["label"], "none_id": slot["none_id"], "default": slot["default"],
            "parts": parts,
        })

    body_file, head_file = _files("body", "body")[0], _files("head", "head")[0]
    missing = sorted(set(body_file["materials"] + head_file["materials"]) - set(cat.BASE_COLORS))
    if missing:
        raise ValueError(f"body/head: materials without a colour channel: {missing}")

    return {
        "version": CATALOG_VERSION,
        "regions": list(cat.BODY_REGIONS),
        "region_u_steps": cat.REGION_U_STEPS,
        "axes": {
            axis: [{"id": ident, "label": cat.AXIS_LABELS[axis].get(ident, ident)} for ident, _file in axes[axis]]
            for axis in AXES
        },
        "body": body_file,
        "head": head_file,
        "base_colors": cat.BASE_COLORS,
        "slots": slots,
    }


def _default_tool(env_name: str, relative: str) -> str:
    return os.environ.get(env_name) or os.path.normpath(os.path.join(REPO, relative))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=os.path.join(REPO, "godot", "assets", "characters", "parts"))
    ap.add_argument("--work", default=os.path.join(REPO, "build", "parts"), help="Logs and per-session manifests")
    ap.add_argument("--jobs", type=int, default=4, help="Parallel Blender processes")
    ap.add_argument("--only", default="", help="Comma separated session tags (body-head-face); the catalog is "
                    "then rebuilt from the manifests of earlier runs")
    ap.add_argument("--list", action="store_true", help="Print the sessions and exit")
    ap.add_argument("--catalog-only", action="store_true", help="Rewrite the catalog from the last run's manifests")
    ap.add_argument("--blender", default=_default_tool("KLUB_BLENDER", "../../blender-5.3.0-windows-x64/blender.exe"))
    args = ap.parse_args()

    axes = discover_axes()
    sessions = plan_sessions(axes)
    if args.list:
        for session in sessions:
            print(f"{session['tag']:32s} emit {','.join(session['emit'])}")
        print(f"{len(sessions)} sessions")
        return 0
    todo = sessions
    if args.catalog_only:
        todo = []
    elif args.only:
        wanted = {t.strip() for t in args.only.split(",") if t.strip()}
        unknown = wanted - {s["tag"] for s in sessions}
        if unknown:
            print(f"Unknown session tags: {sorted(unknown)}")
            return 2
        todo = [s for s in sessions if s["tag"] in wanted]

    out_dir = os.path.abspath(args.out)
    work_dir = os.path.abspath(args.work)
    for sub in ("manifests", "logs"):
        os.makedirs(os.path.join(work_dir, sub), exist_ok=True)
    os.makedirs(out_dir, exist_ok=True)

    t0 = time.time()
    failed: List[str] = []
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for result in pool.map(lambda s: run_session(args.blender, s, out_dir, work_dir), todo):
            if "error" in result:
                failed.append(result["tag"])
                print(f"FAIL {result['tag']}: {result['error']}")
            else:
                tag = f"{result['body']}-{result['head']}-{result['face']}"
                print(f"ok   {tag:32s} {len(result['files']):3d} files {result['seconds']:6.1f} s")
    if failed:
        print(f"PARTS_BUILD_FAILED {len(failed)} of {len(todo)} sessions")
        return 1
    if not args.catalog_only:
        error = build_textures(args.blender, out_dir, work_dir)
        if error:
            print(f"PARTS_BUILD_FAILED {error}")
            return 1

    manifests: List[Dict[str, Any]] = []
    for session in sessions:
        path = os.path.join(work_dir, "manifests", f"{session['tag']}.json")
        if not os.path.isfile(path):
            print(f"No manifest for {session['tag']}: run the full build before using --only")
            return 1
        with open(path, "r", encoding="utf-8") as fh:
            manifests.append(json.load(fh))
    catalog = build_catalog(load_catalog_module(), axes, manifests)
    with open(os.path.join(out_dir, "catalog.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(catalog, fh, indent=2, ensure_ascii=False)
        fh.write("\n")

    files = [entry for manifest in manifests for entry in manifest["files"]]
    missing = [e["file"] for e in files if not os.path.isfile(os.path.join(out_dir, e["file"].replace("/", os.sep)))]
    if missing:
        print(f"PARTS_BUILD_FAILED missing files: {missing[:5]}")
        return 1
    total_mb = sum(e["bytes"] for e in files) / 1e6
    print(f"PARTS_BUILD_OK {len(files)} files, {total_mb:.1f} MB, {time.time() - t0:.0f} s -> {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
