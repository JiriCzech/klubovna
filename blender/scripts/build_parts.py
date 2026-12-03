"""Headless build of one archetype (body x head x face) and export of its character parts.

Every part is its own `.glb` on the full shared skeleton, so Godot can assemble a character at runtime
(`tools/build_parts.py` runs this script over the whole archetype matrix and writes the catalog).

Usage:
    blender -b --factory-startup -P blender/scripts/build_parts.py -- --out-dir <parts dir>
        --body <id> --head <id> --face <id> [--morph <preset.json> ...]
        --emit body,body_head,head_face --manifest <manifest.json>

`--emit` names the dependency classes to write (see `character_engine/wardrobe/catalog.py`):
    body       body file (skin + skeleton + animations) and the garments
    body_head  pieces that follow body and head shape (the hood)
    head_face  head file and every head item (hair, hats, glasses)
"""

import argparse
import json
import os
import sys
import time
from typing import Any, Dict, List, Tuple

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

import build_hero_glb as builder  # noqa: E402
from character_engine.config import MorphSpec  # noqa: E402
from character_engine.exporter import export_part_glb  # noqa: E402
from character_engine.wardrobe import catalog  # noqa: E402

EMIT_CLASSES = {
    "body": catalog.DEPS_BODY,
    "body_head": catalog.DEPS_BODY_HEAD,
    "head_face": catalog.DEPS_HEAD_FACE,
}


def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(description="Character part export for one archetype")
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--body", required=True)
    ap.add_argument("--head", required=True)
    ap.add_argument("--face", required=True)
    ap.add_argument("--morph", nargs="*", default=[])
    ap.add_argument("--emit", required=True, help="Comma separated: " + ", ".join(EMIT_CLASSES))
    ap.add_argument("--manifest", required=True)
    return ap.parse_args(argv)


def _plan_files(scene: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Every part file this scene can produce: slot, part, piece, deps, file pattern and its objects."""
    char_objs = scene["char_objs"]
    files: List[Dict[str, Any]] = [
        {
            "slot": "body", "part": "body", "piece": "", "deps": catalog.DEPS_BODY, "file": catalog.BODY_FILE,
            "items": [(char_objs["Char_Body"], "Char_Body")], "animations": True,
        },
        {
            "slot": "head", "part": "head", "piece": "", "deps": catalog.DEPS_HEAD_FACE, "file": catalog.HEAD_FILE,
            "items": [(obj, name) for name, obj in char_objs.items() if name != "Char_Body"], "animations": False,
        },
    ]
    slot_deps = {slot["id"]: tuple(slot["deps"]) for slot in catalog.SLOTS}
    for slot, slot_parts in scene["parts"].items():
        for part_id, entries in slot_parts.items():
            info = catalog.PART_INFO[slot][part_id]
            remaining: List[Tuple[bpy.types.Object, str]] = list(entries)
            for piece, piece_info in info.get("pieces", {}).items():
                wanted = set(piece_info["objects"])
                items = [e for e in remaining if e[1] in wanted]
                if len(items) != len(wanted):
                    raise ValueError(f"{slot}/{part_id}.{piece}: objects {sorted(wanted)} not all built")
                remaining = [e for e in remaining if e[1] not in wanted]
                deps = tuple(piece_info["deps"])
                files.append({
                    "slot": slot, "part": part_id, "piece": piece, "deps": deps,
                    "file": catalog.part_file(slot, part_id, piece, deps), "items": items, "animations": False,
                })
            files.append({
                "slot": slot, "part": part_id, "piece": "", "deps": slot_deps[slot],
                "file": catalog.part_file(slot, part_id, "", slot_deps[slot]), "items": remaining, "animations": False,
            })
    return files


def main() -> None:
    args = _parse_args()
    t0 = time.time()
    emit = [e for e in args.emit.split(",") if e]
    for name in emit:
        if name not in EMIT_CLASSES:
            raise ValueError(f"Unknown emit class '{name}'")
    emit_deps = {EMIT_CLASSES[name] for name in emit}

    morph_fields: Dict[str, Any] = {}
    for path in args.morph:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        data.pop("name", None)
        morph_fields.update(data)
    tag = f"{args.body}-{args.head}-{args.face}"
    scene = builder.build_scene(morph=MorphSpec(name=tag, **morph_fields), all_parts=True)

    ids = {"body": args.body, "head": args.head, "face": args.face}
    written: List[Dict[str, Any]] = []
    for plan in _plan_files(scene):
        if plan["deps"] not in emit_deps:
            continue
        rel = plan["file"].format(**ids)
        path = os.path.join(args.out_dir, rel.replace("/", os.sep))
        audit = export_part_glb(
            path, scene["arm_obj"], scene["head_obj"], plan["items"], scene["char_spec"], scene["outfit_spec"],
            animations=plan["animations"],
        )
        written.append({
            "slot": plan["slot"], "part": plan["part"], "piece": plan["piece"], "deps": list(plan["deps"]),
            "pattern": plan["file"], "file": rel, "nodes": sorted(name for _obj, name in plan["items"]),
            "materials": sorted({s.material.name for obj, _n in plan["items"] for s in obj.material_slots if s.material}),
            "bytes": os.path.getsize(path), "quads": audit.get("baked_export_quads", 0),
        })

    manifest = {
        "body": args.body, "head": args.head, "face": args.face, "emit": emit, "morph": morph_fields,
        "bone_count": scene["rig_info"]["bone_count"],
        "body_regions": scene["body_regions"],
        "files": written,
        "seconds": round(time.time() - t0, 1),
    }
    os.makedirs(os.path.dirname(os.path.abspath(args.manifest)), exist_ok=True)
    with open(args.manifest, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
    print("PARTS_BUILD_OK", tag, len(written), manifest["seconds"])


if __name__ == "__main__":
    main()
