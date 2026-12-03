"""Check the character parts against the baked harness variants.

    python tools/harness/check_parts.py [--parts godot/assets/characters/parts] [--baked build/harness]

The baked variants (one `.glb` per archetype, `tools/harness/run_harness.py`) already passed the fit, face and
ground checks. A character assembled from parts is the same character when, for every baked variant:

  - every baked mesh has a part file that holds it (catalog lookup by body / head / face / look)
  - the part's vertices sit where the baked ones do: head meshes and head items in the space of the `Head`
    bone (they ride on any body), everything else in mesh space
  - skin weights are the same
  - the assembled skeleton (body bones from the body file, the bones under `Head` from the head file)
    has the baked bone rests

`Char_Body` is compared one way only (baked vertex -> nearest part vertex): the baked body has its covered
faces removed, the part keeps the whole skin and hides regions in the shader instead. The rim of the baked
cut is judged apart: the baked body is subdivided after the cut, which pulls its open border inwards, while
the part is subdivided whole (the rim sits under the collar and the cuffs in both).
Limits are in millimetres; see `LIMITS_MM` for what each one allows.
"""

import argparse
import json
import math
import os
import sys
from typing import Any, Dict, List, Optional, Tuple

REPO = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools"))
import glb_diff  # noqa: E402

HERO = "hero"
LOOK_SEP = "__"
Vec = Tuple[float, ...]

LIMITS_MM = {
    # Same build, same session class: only float noise is allowed.
    "exact": 0.05,
    # Garments and hood are built once per body (and head shape) on the hero face / hero head, but the head
    # shape and the facial feature fields nudge the collar area by fractions of a millimetre.
    "garment": 1.0,
    # The body file is built on the hero head: other head shapes move the neck skin slightly.
    "body": 2.0,
    # Baked vertices within BORDER_BAND of the cut: border subdivision differs from whole-skin subdivision.
    "body_border": 12.0,
    "rest": 0.02,
}
WEIGHT_TOL = 2e-3
BORDER_BAND = 0.03      # metres around the open border of the baked body


# ---------------------------------------------------------------------------------------------------------------
# GLB access
# ---------------------------------------------------------------------------------------------------------------

class Glb:
    def __init__(self, path: str) -> None:
        self.path = path
        self.gltf, self.binary = glb_diff.load_glb(path)
        skin = self.gltf["skins"][0]
        nodes = self.gltf["nodes"]
        self.joints: List[str] = [nodes[j]["name"] for j in skin["joints"]]
        ibm = glb_diff.read_accessor(self.gltf, self.binary, skin["inverseBindMatrices"])
        self.head_ibm: Vec = ibm[self.joints.index("Head")]
        self.rests: Dict[str, Tuple[Vec, Vec, Vec]] = {}
        self.children: Dict[str, List[str]] = {}
        for j in skin["joints"]:
            n = nodes[j]
            self.rests[n["name"]] = (
                tuple(n.get("translation", (0, 0, 0))), tuple(n.get("rotation", (0, 0, 0, 1))),
                tuple(n.get("scale", (1, 1, 1))),
            )
            self.children[n["name"]] = [nodes[c]["name"] for c in n.get("children", []) if c in skin["joints"]]
        self.mesh_nodes: Dict[str, Dict[str, Any]] = {n["name"]: n for n in nodes if "mesh" in n}
        self.animations = len(self.gltf.get("animations", []))
        self._cache: Dict[str, Tuple[List[Vec], List[Dict[str, float]]]] = {}

    def mesh(self, name: str) -> Tuple[List[Vec], List[Dict[str, float]]]:
        """(positions, per-vertex {bone: weight}) of one mesh node, primitives in file order."""
        if name not in self._cache:
            points: List[Vec] = []
            weights: List[Dict[str, float]] = []
            for prim in self.gltf["meshes"][self.mesh_nodes[name]["mesh"]]["primitives"]:
                points.extend(glb_diff.read_accessor(self.gltf, self.binary, prim["attributes"]["POSITION"]))
                weights.extend(glb_diff._weights_by_name(self.gltf, self.binary, prim))
            self._cache[name] = (points, weights)
        return self._cache[name]

    def border_points(self, name: str) -> List[Vec]:
        """Positions on open borders of a mesh (edges used by one triangle, after welding split vertices)."""
        edge_count: Dict[Tuple[Vec, Vec], int] = {}
        for prim in self.gltf["meshes"][self.mesh_nodes[name]["mesh"]]["primitives"]:
            pts = [tuple(round(c, 5) for c in p)
                   for p in glb_diff.read_accessor(self.gltf, self.binary, prim["attributes"]["POSITION"])]
            idx = [int(i[0]) for i in glb_diff.read_accessor(self.gltf, self.binary, prim["indices"])]
            for t in range(0, len(idx), 3):
                tri = (pts[idx[t]], pts[idx[t + 1]], pts[idx[t + 2]])
                for a, b in ((tri[0], tri[1]), (tri[1], tri[2]), (tri[2], tri[0])):
                    key = (a, b) if a <= b else (b, a)
                    edge_count[key] = edge_count.get(key, 0) + 1
        out = set()
        for (a, b), count in edge_count.items():
            if count == 1:
                out.add(a)
                out.add(b)
        return sorted(out)

    def head_subtree(self) -> List[str]:
        """Bones below `Head` (not `Head` itself): their rests come from the head file."""
        out: List[str] = []
        stack = list(self.children.get("Head", []))
        while stack:
            bone = stack.pop()
            out.append(bone)
            stack.extend(self.children.get(bone, []))
        return sorted(out)


def to_head_space(points: List[Vec], m: Vec) -> List[Vec]:
    return [
        (m[0] * x + m[4] * y + m[8] * z + m[12], m[1] * x + m[5] * y + m[9] * z + m[13],
         m[2] * x + m[6] * y + m[10] * z + m[14])
        for x, y, z in points
    ]


def nearest_dev(a_pts: List[Vec], b_pts: List[Vec], cap: float = 0.02) -> List[float]:
    """Distance from every point of A to its nearest point of B; `cap` when there is none within `cap`."""
    cell = cap
    grid: Dict[Tuple[int, int, int], List[Vec]] = {}
    for p in b_pts:
        grid.setdefault((math.floor(p[0] / cell), math.floor(p[1] / cell), math.floor(p[2] / cell)), []).append(p)
    out: List[float] = []
    for p in a_pts:
        k = (math.floor(p[0] / cell), math.floor(p[1] / cell), math.floor(p[2] / cell))
        best = cap
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    for q in grid.get((k[0] + dx, k[1] + dy, k[2] + dz), ()):
                        d = math.dist(p, q)
                        if d < best:
                            best = d
        out.append(best)
    return out


def weight_dev(a: List[Dict[str, float]], b: List[Dict[str, float]]) -> float:
    worst = 0.0
    for wa, wb in zip(a, b):
        for bone in set(wa) | set(wb):
            worst = max(worst, abs(wa.get(bone, 0.0) - wb.get(bone, 0.0)))
    return worst


def rest_dev(a: Tuple[Vec, Vec, Vec], b: Tuple[Vec, Vec, Vec]) -> float:
    """Largest difference of a bone rest: translation in metres, rotation and scale as plain numbers."""
    (t1, r1, s1), (t2, r2, s2) = a, b
    d_t = max(abs(x - y) for x, y in zip(t1 + s1, t2 + s2))
    d_r = min(max(abs(x - y) for x, y in zip(r1, r2)), max(abs(x + y) for x, y in zip(r1, r2)))
    return max(d_t, d_r)


# ---------------------------------------------------------------------------------------------------------------
# Catalog lookups
# ---------------------------------------------------------------------------------------------------------------

def parse_tag(tag: str) -> Dict[str, str]:
    base, _sep, look = tag.partition(LOOK_SEP)
    if base == HERO:
        return {"body": HERO, "head": HERO, "face": HERO, "look": look}
    bits = base.split("-")
    return {"body": bits[0], "head": bits[1], "face": bits[2] if len(bits) > 2 else HERO, "look": look}


def worn_parts(catalog: Dict[str, Any], head_items: Dict[str, str]) -> Dict[str, str]:
    """Slot -> part id a baked variant wears (the same rules as `wardrobe.resolve_hair`)."""
    slots = {s["id"]: s for s in catalog["slots"]}
    worn = {slot: slots[slot]["default"] for slot in ("top", "bottoms", "shoes")}
    hat = head_items["hat_id"]
    hair = head_items["hair_id"]
    if hair != "bald":
        hat_part = next(p for p in slots["hat"]["parts"] if p["id"] == hat)
        if "under_hair" in hat_part:
            hair = hat_part["under_hair"]
        elif hair == "hair_short_cap":
            hair = "hair_short"
    worn.update({"hair": hair, "hat": hat, "glasses": head_items["glasses_id"]})
    return worn


def expected_files(catalog: Dict[str, Any], ids: Dict[str, str], worn: Dict[str, str]) -> List[Dict[str, Any]]:
    """Catalog file entries (with the resolved path) that make up one character."""
    out: List[Dict[str, Any]] = []
    for entry, kind in ((catalog["body"], "body"), (catalog["head"], "head")):
        out.append({**entry, "kind": kind})
    for slot in catalog["slots"]:
        part = next(p for p in slot["parts"] if p["id"] == worn[slot["id"]])
        for entry in part["files"]:
            out.append({**entry, "kind": "head_item" if entry["deps"] == ["head", "face"] else "garment"})
    for entry in out:
        entry["path"] = entry["file"].format(**ids)
    return out


# ---------------------------------------------------------------------------------------------------------------
# Check
# ---------------------------------------------------------------------------------------------------------------

def check_variant(tag: str, baked_dir: str, parts_dir: str, catalog: Dict[str, Any], cache: Dict[str, Glb]) -> Dict[str, Any]:
    ids = parse_tag(tag)
    with open(os.path.join(baked_dir, "variants", f"{tag}.json"), "r", encoding="utf-8") as fh:
        variant = json.load(fh)
    baked = Glb(os.path.join(baked_dir, "glb", f"{tag}.glb"))
    problems: List[str] = []
    worst: Dict[str, float] = {"exact": 0.0, "garment": 0.0, "body": 0.0, "body_border": 0.0, "rest": 0.0}

    def _part(rel: str) -> Optional[Glb]:
        if rel not in cache:
            path = os.path.join(parts_dir, rel.replace("/", os.sep))
            if not os.path.isfile(path):
                return None
            cache[rel] = Glb(path)
        return cache[rel]

    files = expected_files(catalog, ids, worn_parts(catalog, variant["head_items"]))
    node_file: Dict[str, Dict[str, Any]] = {}
    for entry in files:
        part = _part(entry["path"])
        if part is None:
            problems.append(f"missing part file {entry['path']}")
            continue
        if part.joints != baked.joints:
            problems.append(f"{entry['path']}: joint list differs from the baked skeleton")
        if (part.animations > 0) != (entry["kind"] == "body"):
            problems.append(f"{entry['path']}: {part.animations} animations")
        if sorted(part.mesh_nodes) != entry["nodes"]:
            problems.append(f"{entry['path']}: nodes {sorted(part.mesh_nodes)} != catalog {entry['nodes']}")
        for node in entry["nodes"]:
            node_file[node] = entry

    for node in sorted(set(baked.mesh_nodes) - set(node_file)):
        problems.append(f"baked mesh {node} is in no part file")
    for node in sorted(set(node_file) - set(baked.mesh_nodes)):
        problems.append(f"part mesh {node} is not in the baked variant")

    for node in sorted(set(baked.mesh_nodes) & set(node_file)):
        entry = node_file[node]
        part = cache.get(entry["path"])
        if part is None:
            continue
        b_pts, b_w = baked.mesh(node)
        p_pts, p_w = part.mesh(node)
        if node == "Char_Body":
            devs = nearest_dev(b_pts, p_pts)
            near_border = nearest_dev(b_pts, baked.border_points(node), cap=BORDER_BAND)
            rim = [d for d, nb in zip(devs, near_border) if nb < BORDER_BAND]
            inner = [d for d, nb in zip(devs, near_border) if nb >= BORDER_BAND]
            if not rim or not inner:
                problems.append("Char_Body: could not split the baked body into rim and inner vertices")
                continue
            worst["body_border"] = max(rim) * 1000.0
            if worst["body_border"] > LIMITS_MM["body_border"]:
                problems.append(f"{node}: rim of the cut {worst['body_border']:.2f} mm from the part "
                                f"(limit {LIMITS_MM['body_border']} mm)")
            dev = max(inner) * 1000.0
            limit_key = "body"
        else:
            if len(b_pts) != len(p_pts):
                problems.append(f"{node}: {len(p_pts)} part vertices vs {len(b_pts)} baked")
                continue
            head_bound = entry["kind"] in ("head", "head_item")
            if head_bound:
                b_cmp, p_cmp = to_head_space(b_pts, baked.head_ibm), to_head_space(p_pts, part.head_ibm)
            else:
                b_cmp, p_cmp = b_pts, p_pts
            dev = max(math.dist(a, b) for a, b in zip(b_cmp, p_cmp)) * 1000.0
            w_dev = weight_dev(b_w, p_w)
            if w_dev > WEIGHT_TOL:
                problems.append(f"{node}: skin weights differ by {w_dev:.4f}")
            # A part is exact when it was built for exactly this archetype's values of the axes it depends on.
            limit_key = "exact" if head_bound else "garment"
        worst[limit_key] = max(worst[limit_key], dev)
        if dev > LIMITS_MM[limit_key]:
            problems.append(f"{node}: {dev:.2f} mm from the baked mesh (limit {LIMITS_MM[limit_key]} mm, {entry['path']})")

    body_part = cache.get(catalog["body"]["file"].format(**ids))
    head_part = cache.get(catalog["head"]["file"].format(**ids))
    if body_part is not None and head_part is not None:
        head_bones = set(baked.head_subtree())
        for bone, rest in baked.rests.items():
            source = head_part if bone in head_bones else body_part
            dev = rest_dev(rest, source.rests[bone]) * 1000.0
            worst["rest"] = max(worst["rest"], dev)
            if dev > LIMITS_MM["rest"]:
                problems.append(f"bone {bone}: rest differs by {dev:.3f} (x1000) from the {'head' if bone in head_bones else 'body'} file")

    return {"tag": tag, "ids": ids, "problems": problems, "worst_mm": {k: round(v, 3) for k, v in worst.items()}}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--parts", default=os.path.join(REPO, "godot", "assets", "characters", "parts"))
    ap.add_argument("--baked", default=os.path.join(REPO, "build", "harness"))
    ap.add_argument("--only", default="", help="Comma separated baked variant tags")
    ap.add_argument("--report", default="", help="Optional JSON report path")
    args = ap.parse_args()

    with open(os.path.join(args.parts, "catalog.json"), "r", encoding="utf-8") as fh:
        catalog = json.load(fh)
    tags = sorted(os.path.splitext(n)[0] for n in os.listdir(os.path.join(args.baked, "glb")) if n.endswith(".glb"))
    if args.only:
        tags = [t for t in tags if t in {x.strip() for x in args.only.split(",")}]
    if not tags:
        print("PARTS_CHECK_FAILED no baked variants: run tools/harness/run_harness.py first")
        return 1

    cache: Dict[str, Glb] = {}
    results = []
    failed = 0
    for tag in tags:
        result = check_variant(tag, args.baked, args.parts, catalog, cache)
        results.append(result)
        w = result["worst_mm"]
        status = "ok  " if not result["problems"] else "FAIL"
        print(f"{status} {tag:28s} head {w['exact']:.3f}  garment {w['garment']:.3f}  body {w['body']:.3f}"
              f"  rim {w['body_border']:.2f}  rest {w['rest']:.3f}")
        for problem in result["problems"]:
            print(f"       - {problem}")
        failed += bool(result["problems"])

    used = set(cache)
    all_files = set()
    for root, _dirs, names in os.walk(args.parts):
        for name in names:
            if name.endswith(".glb"):
                all_files.add(os.path.relpath(os.path.join(root, name), args.parts).replace(os.sep, "/"))
    unchecked = sorted(all_files - used)
    if args.report:
        with open(args.report, "w", encoding="utf-8") as fh:
            json.dump({"limits_mm": LIMITS_MM, "variants": results, "unchecked_files": unchecked}, fh, indent=2)
    print(f"{len(used)} of {len(all_files)} part files compared with a baked variant; {len(unchecked)} not covered")
    if failed:
        print(f"PARTS_CHECK_FAILED {failed} of {len(tags)} variants")
        return 1
    print(f"PARTS_CHECK_OK {len(tags)} variants")
    return 0


if __name__ == "__main__":
    sys.exit(main())
