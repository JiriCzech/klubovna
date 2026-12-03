"""Character validation harness: build every head x body x outfit variant and check it.

For each variant:
  1. Blender (`blender/scripts/harness_variant.py`): build the GLB, measure skin poke-through, see-through holes,
     eye visibility, scalp through headwear, feet on the ground; render a contact sheet.
  2. Pure Python: GLB structure against the hero (joints, animations, meshes, UVs, weights, morph targets).
  3. Godot (`godot/scenes/harness/variant_check.tscn`): load at runtime into CharacterRig, play animations,
     expressions and spring bones, take screenshots.

The hero is the baseline: fit numbers are judged relative to it (thresholds in `LIMITS`).
Writes `<out>/report.json`, `<out>/report.md`, `<out>/godot_overview.png`, `<out>/sheets/*.png`.
Exit code 0 = no FAIL, 1 = at least one FAIL, 2 = harness itself broke.

Usage (from the repo root):
    python tools/harness/run_harness.py [--out build/harness] [--only hero,stocky-round] [--quick]
                                        [--jobs 3] [--skip-godot] [--blender <exe>] [--godot <exe>]
    python tools/harness/run_harness.py --self-test     # sabotaged heroes must FAIL (proves the checks bite)
Tool paths can also come from the environment: KLUB_BLENDER, KLUB_GODOT.
"""

import argparse
import concurrent.futures
import json
import math
import os
import subprocess
import sys
import time
from typing import Any, Dict, List, Optional, Tuple

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools"))

import glb_diff  # noqa: E402

PRESET_DIR = os.path.join(REPO, "blender", "scripts", "presets", "morphs")
HERO_GLB = os.path.join(REPO, "godot", "assets", "characters", "hero_grey_hoodie.glb")
LOOK_DIR = os.path.join(REPO, "blender", "scripts", "presets", "looks")
LOOK_SEP = "__"     # <variant tag>__<look>: the same head wearing another hair / hat / glasses set
HERO_TAG = "hero"
OUTFITS = ["grey_hoodie"]  # one outfit until the garment registry exists (phase 4)

# Relative to the hero baseline unless stated otherwise. Pixels are ~4 mm wide (see `mm_per_pixel`).
LIMITS: Dict[str, float] = {
    "see_through_extra_px": 40.0,      # FAIL: worst single image may exceed the hero by this many hole pixels
    "poke_factor": 1.5,                # WARN: summed covered-skin pixels vs hero (not visible in game)
    "poke_extra_px": 300.0,
    "eye_visible_tolerance": 0.15,     # FAIL: visible share of the eyeballs vs hero (sunk in / popping out)
    "ear_front_tolerance": 0.20,       # FAIL: visible share of the ears from the front vs hero (detached / buried)
    "ear_side_drop": 0.15,             # FAIL: visible share of the ear from the side may drop this much (buried)
    "scalp_factor": 1.3,               # FAIL: head skin seen from above / behind
    "scalp_extra": 0.01,
    "glasses_front_min": 0.55,         # FAIL: visible share of the glasses from the front on the hero head (absolute)
    "glasses_drop": 0.12,              # FAIL: glasses visibility vs the same look on the hero head (sunk / lifted off)
    "ground_rest_m": 0.005,            # FAIL: lowest point in rest pose must be on the floor (absolute)
    "ground_pose_m": 0.02,             # FAIL: lowest foot point in sit / walk vs hero
    "weight_sum_tolerance": 0.01,      # FAIL: skin weights must sum to 1
    "morph_min_displacement_m": 1e-4,  # FAIL: a mouth shape key that moves nothing
}


# ---------------------------------------------------------------------------------------------------------------
# Matrix
# ---------------------------------------------------------------------------------------------------------------

def discover_matrix() -> List[Dict[str, Any]]:
    """Variant list from the `body_*`, `head_*` and `face_*` presets (the hero counts as each of them).

    Three blocks instead of the full cube, so every pair of axes that can interact is covered:
      - body x head on the hero face: full fit measurement (clothes on every body, cap and hair on every head)
      - head x face on the hero body: the body is the hero's, so the quick fit pass is enough
      - head x look (`presets/looks/look_*.json`: hair, hat, glasses) on the hero body and face: quick pass,
        judged against the same look on the hero head
    """
    axes: Dict[str, List[Tuple[str, Optional[str]]]] = {k: [(HERO_TAG, None)] for k in ("body", "head", "face")}
    for name in sorted(os.listdir(PRESET_DIR)):
        stem, ext = os.path.splitext(name)
        if ext != ".json":
            continue
        for axis in axes:
            if stem.startswith(axis + "_"):
                axes[axis].append((stem[len(axis) + 1:], os.path.join(PRESET_DIR, name)))
    looks: List[Tuple[str, str]] = []
    if os.path.isdir(LOOK_DIR):
        for name in sorted(os.listdir(LOOK_DIR)):
            stem, ext = os.path.splitext(name)
            if ext == ".json" and stem.startswith("look_"):
                looks.append((stem[len("look_"):], os.path.join(LOOK_DIR, name)))
    variants: List[Dict[str, Any]] = []

    def _add(body, head, face, outfit, head_only, look=None):
        if body[0] == head[0] == face[0] == HERO_TAG:
            tag = HERO_TAG
        else:
            tag = f"{body[0]}-{head[0]}" + (f"-{face[0]}" if face[0] != HERO_TAG else "")
        if len(OUTFITS) > 1:
            tag = f"{tag}-{outfit}"
        if look:
            tag = f"{tag}{LOOK_SEP}{look[0]}"
        variants.append({
            "tag": tag, "body": body[0], "head": head[0], "face": face[0], "outfit": outfit,
            "look": look[0] if look else "",
            "head_only": head_only,
            "morph_files": [p for p in (body[1], head[1], face[1]) if p],
            "outfit_files": [look[1]] if look else [],
        })

    for outfit in OUTFITS:
        for body in axes["body"]:
            for head in axes["head"]:
                _add(body, head, axes["face"][0], outfit, False)
        for head in axes["head"]:
            for face in axes["face"][1:]:
                _add(axes["body"][0], head, face, outfit, True)
        for look in looks:
            for head in axes["head"]:
                _add(axes["body"][0], head, axes["face"][0], outfit, True, look)
    return variants


def look_base_tag(look: str) -> str:
    """Tag of the hero head wearing `look`: the baseline for that look on every other head."""
    return f"{HERO_TAG}{LOOK_SEP}{look}"


# ---------------------------------------------------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------------------------------------------------

def run_blender(blender: str, variant: Dict[str, Any], out_dir: str, quick: bool) -> Dict[str, Any]:
    tag = variant["tag"]
    cmd = [
        blender, "-b", "--factory-startup", "-P", os.path.join(REPO, "blender", "scripts", "harness_variant.py"),
        "--", "--out-dir", out_dir, "--tag", tag,
    ]
    if variant["morph_files"]:
        cmd += ["--morph"] + variant["morph_files"]
    if variant.get("outfit_files"):
        cmd += ["--outfit"] + variant["outfit_files"]
    if quick or variant.get("head_only"):
        cmd.append("--quick")
    if variant.get("sabotage"):
        cmd += ["--sabotage", variant["sabotage"]]
    log_path = os.path.join(out_dir, "logs", f"blender_{tag}.log")
    t0 = time.time()
    with open(log_path, "w", encoding="utf-8", errors="replace") as log:
        proc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, cwd=REPO)
    json_path = os.path.join(out_dir, "variants", f"{tag}.json")
    with open(log_path, "r", encoding="utf-8", errors="replace") as log:
        ok_line = any(line.startswith("HARNESS_VARIANT_OK") for line in log)
    if proc.returncode != 0 or not ok_line or not os.path.isfile(json_path):
        return {"error": f"Blender build failed (exit {proc.returncode}), see {log_path}"}
    with open(json_path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    data["wall_seconds"] = round(time.time() - t0, 1)
    return data


def glb_facts(path: str) -> Dict[str, Any]:
    """Structural facts of one GLB plus the problems that do not need a baseline."""
    gltf, binary = glb_diff.load_glb(path)
    problems: List[str] = []
    joints = [gltf["nodes"][j]["name"] for j in gltf["skins"][0]["joints"]] if gltf.get("skins") else []
    meshes: Dict[str, Dict[str, Any]] = {}
    lo = [math.inf] * 3
    hi = [-math.inf] * 3
    for node in gltf.get("nodes", []):
        if "mesh" not in node:
            continue
        name = node["name"]
        mesh = gltf["meshes"][node["mesh"]]
        verts = 0
        targets: List[float] = []
        for prim in mesh["primitives"]:
            attrs = prim["attributes"]
            for required in ("POSITION", "NORMAL", "TEXCOORD_0", "JOINTS_0", "WEIGHTS_0"):
                if required not in attrs:
                    problems.append(f"{name}: primitive without {required}")
            if "JOINTS_1" in attrs:
                problems.append(f"{name}: more than 4 bone influences")
            pos = glb_diff.read_accessor(gltf, binary, attrs["POSITION"])
            verts += len(pos)
            for p in pos:
                if not all(math.isfinite(c) for c in p):
                    problems.append(f"{name}: non-finite vertex position")
                    break
                for axis in range(3):
                    lo[axis] = min(lo[axis], p[axis])
                    hi[axis] = max(hi[axis], p[axis])
            if "WEIGHTS_0" in attrs:
                worst = max(abs(sum(w) - 1.0) for w in glb_diff.read_accessor(gltf, binary, attrs["WEIGHTS_0"]))
                if worst > LIMITS["weight_sum_tolerance"]:
                    problems.append(f"{name}: skin weights sum off by {worst:.4f}")
            for t_idx, target in enumerate(prim.get("targets", [])):
                disp = glb_diff.read_accessor(gltf, binary, target["POSITION"])
                peak = max((max(abs(c) for c in d) for d in disp), default=0.0)
                while len(targets) <= t_idx:
                    targets.append(0.0)
                targets[t_idx] = max(targets[t_idx], peak)
        target_names = (mesh.get("extras") or {}).get("targetNames", [])
        meshes[name] = {
            "vertices": verts,
            "morph_targets": {
                (target_names[i] if i < len(target_names) else f"target_{i}"): round(v, 5)
                for i, v in enumerate(targets)
            },
        }
    for mesh_name, info in meshes.items():
        for target_name, peak in info["morph_targets"].items():
            if peak < LIMITS["morph_min_displacement_m"]:
                problems.append(f"{mesh_name}: morph target {target_name} moves nothing")
    return {
        "joints": joints,
        "animations": sorted(a.get("name", "") for a in gltf.get("animations", [])),
        "meshes": meshes,
        "materials": sorted(m.get("name", "") for m in gltf.get("materials", [])),
        "vertices_total": sum(m["vertices"] for m in meshes.values()),
        "bounds_min": [round(v, 4) for v in lo],
        "bounds_max": [round(v, 4) for v in hi],
        "size_mb": round(os.path.getsize(path) / 1e6, 2),
        "problems": problems,
    }


def run_godot(godot: str, out_dir: str, only: List[str]) -> Dict[str, Any]:
    cmd = [
        godot, "--path", os.path.join(REPO, "godot"), "res://scenes/harness/variant_check.tscn", "--fixed-fps", "60",
        "--", f"--glb-dir={os.path.join(out_dir, 'glb')}", f"--out={out_dir}",
    ]
    if only:
        cmd.append("--only=" + ",".join(only))
    log_path = os.path.join(out_dir, "logs", "godot.log")
    with open(log_path, "w", encoding="utf-8", errors="replace") as log:
        proc = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, cwd=REPO)
    with open(log_path, "r", encoding="utf-8", errors="replace") as log:
        lines = log.read().splitlines()
    errors = [ln.strip() for ln in lines if "ERROR" in ln or "SCRIPT ERROR" in ln]
    report_path = os.path.join(out_dir, "godot_report.json")
    variants: Dict[str, Any] = {}
    if os.path.isfile(report_path):
        with open(report_path, "r", encoding="utf-8") as fh:
            for item in json.load(fh).get("variants", []):
                variants[item["tag"]] = item
    done = any(ln.startswith("HARNESS_GODOT_DONE") for ln in lines)
    return {"exit_code": proc.returncode, "finished": done, "log_errors": errors, "variants": variants, "log": log_path}


# ---------------------------------------------------------------------------------------------------------------
# Verdicts
# ---------------------------------------------------------------------------------------------------------------

def _look_problems(variant: Dict[str, Any]) -> List[str]:
    """A look baseline has no reference to copy: check that the head slots it asks for were really built."""
    items, groups = variant.get("head_items", {}), variant.get("outfit_groups", {})
    meshes = variant["glb_facts"]["meshes"]
    wanted = {
        "hair": items.get("hair_id") != "bald",
        "hat": items.get("hat_id") != "none",
        "glasses": items.get("glasses_id") != "none",
    }
    problems: List[str] = []
    for slot, want in wanted.items():
        names = groups.get(slot, [])
        if want and not names:
            problems.append(f"look asks for {slot} but none was built")
        if not want and names:
            problems.append(f"look asks for no {slot} but {names} was built")
        problems.extend(f"{name} is missing in the GLB" for name in names if name not in meshes)
    return problems


def judge(variant: Dict[str, Any], hero: Dict[str, Any], look_base: Optional[Dict[str, Any]] = None) -> None:
    """Fill `variant['fail']` / `variant['warn']` by comparing with the hero baseline.

    A variant with a look (other hair / hat / glasses) has a different mesh set and face coverage than the hero,
    so those are compared with `look_base`: the hero head wearing the same look. The look baseline itself
    (`look_base` is None) is checked against the hero where that still makes sense, plus absolute checks.
    """
    fail: List[str] = []
    warn: List[str] = []
    variant["fail"], variant["warn"] = fail, warn
    if variant.get("error"):
        fail.append(variant["error"])
        return
    is_hero = variant["tag"] == HERO_TAG
    look = variant.get("look") or ""
    is_look_base = bool(look) and look_base is None
    if look_base is not None and look_base.get("error"):
        fail.append(f"look baseline {look_base['tag']} did not build")
        return
    ref = look_base if look_base is not None else hero      # what the meshes and the face must match
    ref_name = ref["tag"]

    # GLB structure
    facts, hero_facts, ref_facts = variant["glb_facts"], hero["glb_facts"], ref["glb_facts"]
    fail.extend(facts["problems"])
    if facts["joints"] != hero_facts["joints"]:
        fail.append(f"skeleton differs from hero ({len(facts['joints'])} vs {len(hero_facts['joints'])} joints)")
    if facts["animations"] != hero_facts["animations"]:
        fail.append(f"animations differ from hero: {facts['animations']}")
    if is_look_base:
        fail.extend(_look_problems(variant))
    else:
        if sorted(facts["meshes"]) != sorted(ref_facts["meshes"]):
            fail.append(f"mesh set differs from {ref_name}")
        if facts["materials"] != ref_facts["materials"]:
            fail.append(f"material set differs from {ref_name}")
    if abs(facts["bounds_min"][1]) > LIMITS["ground_rest_m"]:
        fail.append(f"GLB rest pose is {facts['bounds_min'][1]:+.4f} m off the floor")
    if is_hero and variant.get("regression") and not variant["regression"]["ok"]:
        fail.append(f"hero differs from committed GLB: {variant['regression']['issues'][:3]}")
    # A look baseline swaps its head items on purpose (another hair mesh under the same name).
    swapped = {name for slot in ("hair", "hat", "glasses") for name in variant.get("outfit_groups", {}).get(slot, [])}
    changed = [m for m, info in facts["meshes"].items()
               if m in ref_facts["meshes"] and info["vertices"] != ref_facts["meshes"][m]["vertices"]
               and not (is_look_base and m in swapped)]
    variant["uv_layout_differs"] = changed
    if changed:
        warn.append(f"vertex count differs from {ref_name} on {len(changed)} meshes "
                    "(fallback UV islands are per variant)")

    # Fit (head-only variants ran the quick pass, so they are compared with the hero's quick pass)
    fit = variant["fit"]
    hero_fit = hero["fit_quick"] if variant.get("head_only") and "fit_quick" in hero else hero["fit"]
    holes, hero_holes = fit["see_through"]["max_single_image"], hero_fit["see_through"]["max_single_image"]
    if holes > hero_holes + LIMITS["see_through_extra_px"]:
        worst = fit["see_through"]["worst"]
        fail.append(f"see-through holes: {holes} px in {worst.get('pose')} view {worst.get('view')} (hero {hero_holes})")
    poke, hero_poke = fit["poke_through"]["total"], hero_fit["poke_through"]["total"]
    if poke > hero_poke * LIMITS["poke_factor"] + LIMITS["poke_extra_px"]:
        warn.append(f"covered skin outside clothes: {poke} px (hero {hero_poke})")

    # Face
    face, ref_face = variant["face"], ref["face"]
    has_glasses = face.get("glasses_front") is not None
    if abs(face["eye_visible"] - ref_face["eye_visible"]) > LIMITS["eye_visible_tolerance"]:
        fail.append(f"eyes visible {face['eye_visible']:.2f} vs {ref_name} {ref_face['eye_visible']:.2f} "
                    "(sunk in or popping out)")
    if abs(face["ear_front"] - ref_face["ear_front"]) > LIMITS["ear_front_tolerance"]:
        fail.append(f"ears visible from the front {face['ear_front']:.2f} vs {ref_name} "
                    f"{ref_face['ear_front']:.2f} (detached or buried)")
    if face["ear_side"] < ref_face["ear_side"] - LIMITS["ear_side_drop"]:
        fail.append(f"ear visible from the side {face['ear_side']:.2f} vs {ref_name} "
                    f"{ref_face['ear_side']:.2f} (buried)")
    # A bald look baseline shows its whole scalp on purpose; every other head is compared with its reference.
    if not (is_look_base and not face["has_headwear"]):
        if face["scalp_ratio"] > ref_face["scalp_ratio"] * LIMITS["scalp_factor"] + LIMITS["scalp_extra"]:
            fail.append(f"head skin through headwear: {face['scalp_ratio']:.4f} "
                        f"({ref_name} {ref_face['scalp_ratio']:.4f})")
    if has_glasses:
        if is_look_base or ref_face.get("glasses_front") is None:
            if face["glasses_front"] < LIMITS["glasses_front_min"]:
                fail.append(f"glasses visible from the front {face['glasses_front']:.2f} "
                            f"(limit {LIMITS['glasses_front_min']:.2f}: sunk into the face)")
        else:
            for key, label in (("glasses_front", "front"), ("glasses_side", "side")):
                if abs(face[key] - ref_face[key]) > LIMITS["glasses_drop"]:
                    fail.append(f"glasses visible from the {label} {face[key]:.2f} vs {ref_name} "
                                f"{ref_face[key]:.2f} (sunk in or lifted off)")

    # Ground
    ground = variant["ground"]
    hero_ground = hero["ground_quick"] if variant.get("head_only") and "ground_quick" in hero else hero["ground"]
    if abs(ground["rest_min_z"]) > LIMITS["ground_rest_m"]:
        fail.append(f"rest pose is {ground['rest_min_z']:+.4f} m off the floor")
    for key in ("sit_min_z", "walk_min_z"):
        delta = ground[key] - hero_ground[key]
        if abs(delta) > LIMITS["ground_pose_m"]:
            fail.append(f"{key}: feet {delta:+.3f} m vs hero")

    # Godot
    gd = variant.get("godot")
    if gd is None:
        if not variant.get("godot_skipped"):
            fail.append("no Godot result")
    else:
        fail.extend(f"Godot: {p}" for p in gd.get("problems", []))
        hero_gd = hero.get("godot") or {}
        if hero_gd and gd.get("bone_count") != hero_gd.get("bone_count"):
            fail.append("Godot: bone count differs from hero")
        ref_gd = ref.get("godot") or {}
        if not is_look_base and ref_gd and gd.get("mesh_count") != ref_gd.get("mesh_count"):
            fail.append(f"Godot: mesh count differs from {ref_name}")


def write_markdown(report: Dict[str, Any], path: str) -> None:
    lines = [
        "# Character harness report",
        "",
        f"- Variants: {report['summary']['count']}, FAIL: {report['summary']['failed']}, "
        f"WARN: {report['summary']['warned']}, mode: {'quick' if report['quick'] else 'full'}, "
        f"time: {report['seconds']} s",
        f"- Godot: {report['godot_status']}",
        "",
        "| Variant | Result | Holes px (worst image) | Poke px (sum) | Eyes vis. | Ears front | Ear side | Scalp "
        "| Sit feet mm | Spring mm |",
        "|---|---|---|---|---|---|---|---|---|---|",
    ]
    for v in report["variants"]:
        if v.get("error"):
            lines.append(f"| {v['tag']} | FAIL | – | – | – | – | – | – | – | – |")
            continue
        gd = v.get("godot") or {}
        travel = gd.get("spring_travel", {})
        spring = max((float(x) for x in travel.values()), default=float("nan")) * 1000.0
        result = "FAIL" if v["fail"] else ("WARN" if v["warn"] else "OK")
        lines.append(
            f"| {v['tag']} | {result} | {v['fit']['see_through']['max_single_image']} | "
            f"{v['fit']['poke_through']['total']}{' (q)' if v.get('head_only') else ''} | "
            f"{v['face']['eye_visible']:.2f} | {v['face']['ear_front']:.2f} | {v['face']['ear_side']:.2f} | "
            f"{v['face']['scalp_ratio']:.4f} | {v['ground']['sit_min_z'] * 1000.0:.1f} | {spring:.0f} |"
        )
    lines.append("")
    for v in report["variants"]:
        for kind in ("fail", "warn"):
            for msg in v.get(kind, []):
                lines.append(f"- **{kind.upper()}** `{v['tag']}`: {msg}")
    if report["godot_log_errors"]:
        lines += ["", "## Godot log errors", ""] + [f"- `{e}`" for e in report["godot_log_errors"][:20]]
    lines += [
        "",
        "Holes = covered skin still visible after shrinking the body 2 cm: a real opening in the clothes (visible in game).",
        "Poke = clothing-covered skin outside the clothes; the exporter deletes that skin, so it is a fit indicator only.",
        "(q) = head-only variant on the hero body, measured with the quick fit pass and judged against the hero's quick pass.",
    ]
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")


def write_blender_overview(variants: List[Dict[str, Any]], path: str) -> bool:
    """Front view + neutral face of every variant side by side (needs Pillow; skipped without it)."""
    try:
        from PIL import Image
    except ImportError:
        return False
    tile, cols = 240, 5
    good = [v for v in variants if not v.get("error") and os.path.isfile(v.get("sheet", ""))]
    if not good:
        return False
    rows = math.ceil(len(good) / cols)
    sheet = Image.new("RGB", (cols * tile * 2, rows * tile), (41, 41, 43))
    for i, v in enumerate(good):
        src = Image.open(v["sheet"]).convert("RGB")
        cell = src.height // 2
        front = src.crop((0, 0, cell, cell)).resize((tile, tile), Image.LANCZOS)
        face = src.crop((0, cell, cell, cell * 2)).resize((tile, tile), Image.LANCZOS)
        x, y = (i % cols) * tile * 2, (i // cols) * tile
        sheet.paste(front, (x, y))
        sheet.paste(face, (x + tile, y))
    sheet.save(path)
    return True


# ---------------------------------------------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------------------------------------------

# Deliberately broken heroes and the text the matching FAIL must contain.
SELF_TEST: Dict[str, str] = {
    "holes": "see-through holes",
    "eyes": "eyes visible",
    "ears": "ears visible from the front",
    "cap": "head skin through headwear",
    "ground": "off the floor",
    "glasses": "glasses visible",
}
SELF_TEST_LOOKS: Dict[str, str] = {"glasses": "cap_glasses"}     # sabotages that need a look to break


def self_test(blender: str, out_dir: str, jobs: int) -> int:
    """Prove that the fit checks can fail: the hero must pass, every sabotaged hero must fail its check."""
    for sub in ("logs", "glb", "sheets", "variants"):
        os.makedirs(os.path.join(out_dir, sub), exist_ok=True)
    variants: List[Dict[str, Any]] = [{"tag": HERO_TAG, "morph_files": []}]
    for look in sorted(set(SELF_TEST_LOOKS.values())):
        look_file = os.path.join(LOOK_DIR, f"look_{look}.json")
        variants.append({"tag": look_base_tag(look), "morph_files": [], "look": look, "outfit_files": [look_file]})
    for name in SELF_TEST:
        look = SELF_TEST_LOOKS.get(name, "")
        variants.append({
            "tag": f"selftest-{name}", "morph_files": [], "sabotage": name, "look": look,
            "outfit_files": [os.path.join(LOOK_DIR, f"look_{look}.json")] if look else [],
        })
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        for variant, data in zip(variants, pool.map(lambda v: run_blender(blender, v, out_dir, True), variants)):
            variant.update(data)
    broken = [v["tag"] for v in variants if v.get("error")]
    if broken:
        print(f"SELFTEST_FAIL build errors: {broken}")
        return 2
    for v in variants:
        v["glb_facts"] = glb_facts(v["glb"])
        v["godot_skipped"] = True
    hero = variants[0]
    bases = {v["look"]: v for v in variants if v.get("look") and not v.get("sabotage")}
    ok = True
    for v in variants:
        judge(v, hero, bases.get(v.get("look", "")) if v.get("sabotage") else None)
        if not v.get("sabotage"):
            good = not v["fail"]
            print(f"  {v['tag']}: {'passes' if good else 'UNEXPECTED FAIL ' + str(v['fail'])}")
        else:
            needle = SELF_TEST[v["sabotage"]]
            good = any(needle in msg for msg in v["fail"])
            print(f"  {v['tag']}: {'caught' if good else 'NOT CAUGHT'} -> {v['fail']}")
        ok = ok and good
    print("SELFTEST_OK" if ok else "SELFTEST_FAIL")
    return 0 if ok else 1


# ---------------------------------------------------------------------------------------------------------------
# Entry
# ---------------------------------------------------------------------------------------------------------------

def _default_tool(env_name: str, relative: str) -> str:
    return os.environ.get(env_name) or os.path.abspath(os.path.join(REPO, relative))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=os.path.join(REPO, "build", "harness"))
    ap.add_argument("--only", default="", help="Comma separated variant tags (the hero is always added)")
    ap.add_argument("--quick", action="store_true", help="Fewer poses and views per variant")
    ap.add_argument("--jobs", type=int, default=3, help="Parallel Blender processes")
    ap.add_argument("--skip-godot", action="store_true")
    ap.add_argument("--list", action="store_true", help="Print the variant matrix and exit")
    ap.add_argument("--self-test", action="store_true",
                    help="Check the checks: sabotaged heroes must fail (Blender only, ~1 min)")
    ap.add_argument("--blender", default=_default_tool("KLUB_BLENDER", "../../blender-5.3.0-windows-x64/blender.exe"))
    ap.add_argument("--godot", default=_default_tool("KLUB_GODOT", "../../Godot/Godot_v4.7.2-stable_win64_console.exe"))
    args = ap.parse_args()

    matrix = discover_matrix()
    if args.list:
        for v in matrix:
            print(v["tag"])
        return 0
    if args.only:
        wanted = {t.strip() for t in args.only.split(",") if t.strip()} | {HERO_TAG}
        unknown = wanted - {v["tag"] for v in matrix}
        if unknown:
            print(f"Unknown variant tags: {sorted(unknown)}")
            return 2
        wanted |= {look_base_tag(v["look"]) for v in matrix if v["tag"] in wanted and v["look"]}
        matrix = [v for v in matrix if v["tag"] in wanted]
    for exe in (args.blender,) + (() if args.skip_godot else (args.godot,)):
        if not os.path.isfile(exe):
            print(f"Tool not found: {exe}")
            return 2

    out_dir = os.path.abspath(args.out)
    if args.self_test:
        if not os.path.isfile(args.blender):
            print(f"Tool not found: {args.blender}")
            return 2
        return self_test(args.blender, os.path.join(out_dir, "selftest"), args.jobs)
    for sub in ("logs", "glb", "sheets", "variants"):
        os.makedirs(os.path.join(out_dir, sub), exist_ok=True)
    t0 = time.time()

    print(f"Building {len(matrix)} variants with {args.jobs} Blender processes...")
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        futures = {pool.submit(run_blender, args.blender, v, out_dir, args.quick): v for v in matrix}
        for fut in concurrent.futures.as_completed(futures):
            variant = futures[fut]
            variant.update(fut.result())
            print(f"  {variant['tag']}: {variant.get('error') or str(variant.get('wall_seconds')) + ' s'}")

    for v in matrix:
        if not v.get("error"):
            v["glb_facts"] = glb_facts(v["glb"])
    hero = next(v for v in matrix if v["tag"] == HERO_TAG)
    if hero.get("error"):
        print("The hero baseline did not build:", hero["error"])
        return 2
    hero["regression"] = glb_diff.diff(HERO_GLB, hero["glb"], 1e-4)
    if not args.quick and any(v.get("head_only") for v in matrix):
        # Baseline for the head-only variants: the hero measured with the same quick pass.
        quick_hero = run_blender(args.blender, {"tag": "hero-quickpass", "morph_files": []}, out_dir, True)
        if quick_hero.get("error"):
            print("The quick hero baseline did not build:", quick_hero["error"])
            return 2
        hero["fit_quick"] = quick_hero["fit"]
        hero["ground_quick"] = quick_hero["ground"]     # the quick pass samples fewer walk and sit frames
        for leftover in ("glb/hero-quickpass.glb", "sheets/hero-quickpass.png", "variants/hero-quickpass.json"):
            try:
                os.remove(os.path.join(out_dir, leftover))
            except OSError:
                pass

    godot: Dict[str, Any] = {"log_errors": [], "variants": {}}
    godot_status = "skipped"
    if not args.skip_godot:
        print("Running the Godot runtime check...")
        godot = run_godot(args.godot, out_dir, [v["tag"] for v in matrix if not v.get("error")])
        godot_status = (
            f"exit {godot['exit_code']}, {'finished' if godot['finished'] else 'DID NOT FINISH'}, "
            f"{len(godot['log_errors'])} error lines in the log"
        )
    for v in matrix:
        v["godot_skipped"] = args.skip_godot
        v["godot"] = godot["variants"].get(v["tag"])

    look_bases = {v["look"]: v for v in matrix if v["look"] and v["tag"] == look_base_tag(v["look"])}
    for v in matrix:
        base = look_bases.get(v["look"])
        judge(v, hero, base if base is not v else None)
    harness_failures: List[str] = []
    if not args.skip_godot and (not godot.get("finished") or godot["log_errors"]):
        harness_failures.append("Godot run did not finish cleanly or logged errors")

    failed = [v["tag"] for v in matrix if v["fail"]]
    warned = [v["tag"] for v in matrix if v["warn"] and not v["fail"]]
    report = {
        "quick": args.quick,
        "seconds": round(time.time() - t0, 1),
        "limits": LIMITS,
        "summary": {"count": len(matrix), "failed": len(failed), "warned": len(warned),
                    "failed_tags": failed, "warned_tags": warned, "harness_failures": harness_failures},
        "godot_status": godot_status,
        "godot_log_errors": godot["log_errors"],
        "variants": matrix,
    }
    with open(os.path.join(out_dir, "report.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(report, fh, indent=2)
    write_markdown(report, os.path.join(out_dir, "report.md"))
    write_blender_overview(matrix, os.path.join(out_dir, "blender_overview.png"))

    print(f"HARNESS_DONE variants={len(matrix)} fail={len(failed)} warn={len(warned)} "
          f"godot=[{godot_status}] time={report['seconds']}s report={os.path.join(out_dir, 'report.md')}")
    for tag in failed:
        print(f"  FAIL {tag}: {next(v for v in matrix if v['tag'] == tag)['fail']}")
    return 1 if (failed or harness_failures) else 0


if __name__ == "__main__":
    sys.exit(main())
