"""Headless, render-free build of the rigged hero character and its `.glb`.

Runs the same pipeline as `character_engine/build_rigged_hero.py` (build -> rig -> animate -> audit
-> export) but skips every QA render, so it works under `blender -b` and is fast enough for
regression checks and the validation harness.

Usage:
    blender -b --factory-startup -P blender/scripts/build_hero_glb.py -- --out <path.glb>
        [--blend <path.blend>] [--report <path.json>]
        [--spec <feature_overrides.json>] [--morph <morph.json>] [--force-morph]

`--spec` may only override `config.FEATURE_FIELDS`; proportions go through `--morph` (`MorphSpec`).
"""

import argparse
import json
import os
import sys
from typing import Any, Dict, Optional

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402

from character_engine.config import MorphSpec, make_canonical_spec, make_outfit_spec  # noqa: E402
from character_engine.materials import build_character_materials, build_wardrobe_materials  # noqa: E402
from character_engine.base_body import build_character_base  # noqa: E402
from character_engine.wardrobe import build_wardrobe_outfit, build_wardrobe_parts, drop_weight_proxies  # noqa: E402
from character_engine.build_base_character import clear_scene  # noqa: E402
from character_engine.rig import (  # noqa: E402
    audit_drawstring_clearance,
    audit_legs_and_elbows,
    build_character_rig,
)
from character_engine.animations import build_core_animations  # noqa: E402
from character_engine.exporter import (  # noqa: E402
    ensure_canonical_uvs,
    export_character_glb,
    mark_body_regions,
    mark_exposed_body_faces,
)
from character_engine.morph import apply_morph  # noqa: E402
from character_engine import skin_tint  # noqa: E402


def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Headless hero character build")
    parser.add_argument("--out", required=True, help="Output .glb path")
    parser.add_argument("--blend", default="", help="Optional .blend path to save after the build")
    parser.add_argument("--report", default="", help="Optional JSON report path")
    parser.add_argument("--spec", default="", help="Optional JSON file with CharacterSpec FEATURE field overrides")
    parser.add_argument("--morph", default="", help="Optional JSON file with MorphSpec fields (per-NPC proportions)")
    parser.add_argument("--force-morph", action="store_true", help="Run the warp even for a neutral morph (math check)")
    parser.add_argument("--outfit", default="", help="Optional JSON file with OutfitSpec fields (hair, hat, glasses...)")
    return parser.parse_args(argv)


def build_scene(
    spec_overrides: Optional[Dict[str, Any]] = None,
    morph: Optional[MorphSpec] = None,
    force_morph: bool = False,
    outfit_overrides: Optional[Dict[str, Any]] = None,
    all_parts: bool = False,
) -> Dict[str, Any]:
    """Build, rig, animate and morph one character in the current scene (no export).

    `all_parts` builds every head item at once and marks body skin regions instead of the exposed-skin
    mask: the scene is then ready for the per-part export (`build_parts.py`).
    """
    clear_scene()

    char_spec = make_canonical_spec(spec_overrides)
    morph = morph or MorphSpec()
    outfit_spec = make_outfit_spec(outfit_overrides)

    materials = build_character_materials(char_spec)
    build_wardrobe_materials(outfit_spec, materials)

    char_objs = build_character_base(char_spec, materials)
    parts: Dict[str, Any] = {}
    if all_parts:
        outfit_groups, parts = build_wardrobe_parts(char_spec, outfit_spec, char_objs, materials)
    else:
        outfit_groups = build_wardrobe_outfit(char_spec, outfit_spec, char_objs, materials)
    outfit_group_names = {group: [o.name for o in objs] for group, objs in outfit_groups.items()}

    rig_info = build_character_rig(char_spec, char_objs, outfit_groups)
    if drop_weight_proxies(outfit_groups):
        outfit_group_names = {group: [o.name for o in objs] for group, objs in outfit_groups.items()}
    arm_obj = rig_info["armature"]
    head_obj = char_objs["Char_Head"]
    actions = build_core_animations(arm_obj, head_obj)

    top_map = {o.name: o for o in outfit_groups.get("top", [])}
    drawstring_audit = {}
    if "Outfit_Hoodie_Body" in top_map and "Outfit_Hoodie_Drawstrings" in top_map:
        drawstring_audit = audit_drawstring_clearance(
            arm_obj=arm_obj,
            head_obj=head_obj,
            hoodie_body_obj=top_map["Outfit_Hoodie_Body"],
            strings_obj=top_map["Outfit_Hoodie_Drawstrings"],
        )
    legs_elbows_audit = audit_legs_and_elbows(
        spec=char_spec,
        arm_obj=arm_obj,
        head_obj=head_obj,
        char_objs=char_objs,
        outfit_groups=outfit_groups,
    )

    # Canonical-space bookkeeping must happen before the warp (it measures canonical landmarks).
    body_regions: Dict[str, int] = {}
    if all_parts:
        body_regions = mark_body_regions(char_objs["Char_Body"], char_spec)
    else:
        mark_exposed_body_faces(char_objs["Char_Body"], char_spec, outfit_spec)
    canonical_uvs = ensure_canonical_uvs(arm_obj)
    skin_tint.paint_face(char_spec, char_objs)
    morph_report = apply_morph(arm_obj, char_spec, morph, force=force_morph)

    return {
        "char_spec": char_spec,
        "outfit_spec": outfit_spec,
        "char_objs": char_objs,
        "outfit_groups": outfit_groups,
        "outfit_group_names": outfit_group_names,
        "parts": parts,
        "arm_obj": arm_obj,
        "head_obj": head_obj,
        "rig_info": rig_info,
        "actions": actions,
        "body_regions": body_regions,
        "canonical_uvs": canonical_uvs,
        "morph_report": morph_report,
        "drawstring_audit": drawstring_audit,
        "legs_elbows_audit": legs_elbows_audit,
    }


def build(
    out_glb: str,
    blend_path: str = "",
    spec_overrides: Optional[Dict[str, Any]] = None,
    morph: Optional[MorphSpec] = None,
    force_morph: bool = False,
    outfit_overrides: Optional[Dict[str, Any]] = None,
) -> dict:
    scene = build_scene(spec_overrides, morph, force_morph, outfit_overrides)
    outfit_spec = scene["outfit_spec"]
    rig_info, actions = scene["rig_info"], scene["actions"]
    outfit_group_names = scene["outfit_group_names"]
    morph_report, canonical_uvs = scene["morph_report"], scene["canonical_uvs"]
    drawstring_audit, legs_elbows_audit = scene["drawstring_audit"], scene["legs_elbows_audit"]

    glb_audit = export_character_glb(
        output_glb_path=out_glb,
        arm_obj=scene["arm_obj"],
        char_objs=scene["char_objs"],
        outfit_groups=scene["outfit_groups"],
        spec=scene["char_spec"],
        outfit_spec=outfit_spec,
    )

    if blend_path:
        os.makedirs(os.path.dirname(os.path.abspath(blend_path)), exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    return {
        "glb_path": out_glb,
        "blend_path": blend_path,
        "bone_count": rig_info["bone_count"],
        "shape_keys": rig_info["shape_keys"],
        "actions": list(actions.keys()),
        "head_items": {
            "hair_id": outfit_spec.hair_id,
            "hat_id": outfit_spec.hat_id,
            "glasses_id": outfit_spec.glasses_id,
        },
        "outfit_groups": outfit_group_names,
        "morph": morph_report,
        "canonical_uvs": canonical_uvs,
        "glb_audit": glb_audit,
        "drawstring_audit": drawstring_audit,
        "legs_elbows_audit": legs_elbows_audit,
    }


if __name__ == "__main__":
    args = _parse_args()
    overrides: Dict[str, Any] = {}
    if args.spec:
        with open(args.spec, "r", encoding="utf-8") as fh:
            overrides = json.load(fh)
    morph_spec = MorphSpec()
    if args.morph:
        with open(args.morph, "r", encoding="utf-8") as fh:
            morph_spec = MorphSpec(**json.load(fh))
    outfit_overrides: Dict[str, Any] = {}
    if args.outfit:
        with open(args.outfit, "r", encoding="utf-8") as fh:
            outfit_overrides = json.load(fh)
    result = build(
        os.path.abspath(args.out),
        os.path.abspath(args.blend) if args.blend else "",
        overrides,
        morph_spec,
        args.force_morph,
        outfit_overrides,
    )
    if args.report:
        with open(args.report, "w", encoding="utf-8") as fh:
            json.dump(result, fh, indent=2, default=str)
    print("HERO_GLB_BUILD_OK", result["glb_path"])
