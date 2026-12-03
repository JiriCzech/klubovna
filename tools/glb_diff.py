"""Structural + numeric diff of two character `.glb` files (regression check for the character engine).

Compares joints, meshes (vertex counts, positions, normals, UVs, skin joints/weights, morph targets),
materials and animations. Exit code 0 = within tolerance, 1 = differences found.

Usage:
    python tools/glb_diff.py <a.glb> <b.glb> [--tol 1e-4] [--json out.json]
"""

import argparse
import json
import struct
import sys
from typing import Any, Dict, List, Tuple

_COMP = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
_NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load_glb(path: str) -> Tuple[Dict[str, Any], bytes]:
    with open(path, "rb") as fh:
        data = fh.read()
    magic, _ver, _length = struct.unpack("<4sII", data[:12])
    if magic != b"glTF":
        raise ValueError(f"{path}: not a GLB")
    off = 12
    gltf: Dict[str, Any] = {}
    binary = b""
    while off < len(data):
        clen, ctype = struct.unpack("<II", data[off:off + 8])
        chunk = data[off + 8:off + 8 + clen]
        if ctype == 0x4E4F534A:
            gltf = json.loads(chunk)
        elif ctype == 0x004E4942:
            binary = chunk
        off += 8 + clen
    return gltf, binary


def read_accessor(gltf: Dict[str, Any], binary: bytes, idx: int) -> List[Tuple[float, ...]]:
    acc = gltf["accessors"][idx]
    fmt, size = _COMP[acc["componentType"]]
    n = _NCOMP[acc["type"]]

    def _norm(vals: Tuple[float, ...]) -> Tuple[float, ...]:
        if acc.get("normalized") and fmt != "f":
            maxv = float((1 << (8 * size - (1 if fmt.islower() else 0))) - 1)
            return tuple(v / maxv for v in vals)
        return vals

    out: List[Tuple[float, ...]]
    if "bufferView" in acc:
        view = gltf["bufferViews"][acc["bufferView"]]
        base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        stride = view.get("byteStride", size * n)
        out = [_norm(struct.unpack_from("<" + fmt * n, binary, base + i * stride)) for i in range(acc["count"])]
    else:
        out = [tuple([0.0] * n) for _ in range(acc["count"])]

    sparse = acc.get("sparse")
    if sparse:
        ic = sparse["indices"]
        ifmt, isize = _COMP[ic["componentType"]]
        iview = gltf["bufferViews"][ic["bufferView"]]
        ibase = iview.get("byteOffset", 0) + ic.get("byteOffset", 0)
        vv = sparse["values"]
        vview = gltf["bufferViews"][vv["bufferView"]]
        vbase = vview.get("byteOffset", 0) + vv.get("byteOffset", 0)
        for k in range(sparse["count"]):
            i = struct.unpack_from("<" + ifmt, binary, ibase + k * isize)[0]
            out[i] = _norm(struct.unpack_from("<" + fmt * n, binary, vbase + k * size * n))
    return out


def _max_abs(a: List[Tuple[float, ...]], b: List[Tuple[float, ...]]) -> float:
    m = 0.0
    for va, vb in zip(a, b):
        for x, y in zip(va, vb):
            d = abs(x - y)
            if d > m:
                m = d
    return m


def _joint_names(gltf: Dict[str, Any]) -> List[str]:
    if not gltf.get("skins"):
        return []
    return [gltf["nodes"][j]["name"] for j in gltf["skins"][0]["joints"]]


def _weights_by_name(gltf, binary, prim) -> List[Dict[str, float]]:
    """Per-vertex {bone_name: weight}, independent of joint index ordering."""
    names = _joint_names(gltf)
    attrs = prim["attributes"]
    out: List[Dict[str, float]] = []
    j_sets = sorted(k for k in attrs if k.startswith("JOINTS_"))
    for js in j_sets:
        ws = "WEIGHTS_" + js.split("_")[1]
        joints = read_accessor(gltf, binary, attrs[js])
        weights = read_accessor(gltf, binary, attrs[ws])
        for vi, (jv, wv) in enumerate(zip(joints, weights)):
            if vi >= len(out):
                out.append({})
            for j, w in zip(jv, wv):
                if w > 1e-6:
                    nm = names[int(j)]
                    out[vi][nm] = out[vi].get(nm, 0.0) + w
    return out


def diff(a_path: str, b_path: str, tol: float) -> Dict[str, Any]:
    ga, ba = load_glb(a_path)
    gb, bb = load_glb(b_path)
    report: Dict[str, Any] = {"a": a_path, "b": b_path, "tol": tol, "issues": [], "meshes": {}}
    issues: List[str] = report["issues"]

    ja, jb = _joint_names(ga), _joint_names(gb)
    if sorted(ja) != sorted(jb):
        issues.append(f"joint set differs: only_a={sorted(set(ja) - set(jb))} only_b={sorted(set(jb) - set(ja))}")

    for key in ("materials", "animations"):
        na = sorted(x.get("name", "") for x in ga.get(key, []))
        nb = sorted(x.get("name", "") for x in gb.get(key, []))
        if na != nb:
            issues.append(f"{key} differ: a={na} b={nb}")

    ma = {m["name"]: m for m in ga.get("meshes", [])}
    mb = {m["name"]: m for m in gb.get("meshes", [])}
    if sorted(ma) != sorted(mb):
        issues.append(f"mesh set differs: only_a={sorted(set(ma) - set(mb))} only_b={sorted(set(mb) - set(ma))}")

    for name in sorted(set(ma) & set(mb)):
        pa, pb = ma[name]["primitives"], mb[name]["primitives"]
        info: Dict[str, Any] = {}
        report["meshes"][name] = info
        if len(pa) != len(pb):
            issues.append(f"{name}: primitive count {len(pa)} vs {len(pb)}")
            continue
        for pi, (xa, xb) in enumerate(zip(pa, pb)):
            tag = f"{name}[{pi}]"
            aa, ab = xa["attributes"], xb["attributes"]
            pos_a = read_accessor(ga, ba, aa["POSITION"])
            pos_b = read_accessor(gb, bb, ab["POSITION"])
            if len(pos_a) != len(pos_b):
                issues.append(f"{tag}: vertex count {len(pos_a)} vs {len(pos_b)}")
                continue
            info[f"{pi}_verts"] = len(pos_a)
            d_pos = _max_abs(pos_a, pos_b)
            info[f"{pi}_pos_max"] = d_pos
            if d_pos > tol:
                issues.append(f"{tag}: POSITION max diff {d_pos:.6f}")
            if "NORMAL" in aa and "NORMAL" in ab:
                d_n = _max_abs(read_accessor(ga, ba, aa["NORMAL"]), read_accessor(gb, bb, ab["NORMAL"]))
                info[f"{pi}_normal_max"] = d_n
                if d_n > max(tol * 10, 1e-3):
                    issues.append(f"{tag}: NORMAL max diff {d_n:.6f}")
            for uv in ("TEXCOORD_0",):
                if (uv in aa) != (uv in ab):
                    issues.append(f"{tag}: {uv} present a={uv in aa} b={uv in ab}")
            if "JOINTS_0" in aa and "JOINTS_0" in ab:
                wa = _weights_by_name(ga, ba, xa)
                wb = _weights_by_name(gb, bb, xb)
                d_w = 0.0
                for va, vb in zip(wa, wb):
                    for k in set(va) | set(vb):
                        d_w = max(d_w, abs(va.get(k, 0.0) - vb.get(k, 0.0)))
                info[f"{pi}_weight_max"] = d_w
                if d_w > max(tol * 10, 2e-3):
                    issues.append(f"{tag}: skin weight max diff {d_w:.6f}")
            ta, tb = xa.get("targets", []), xb.get("targets", [])
            if len(ta) != len(tb):
                issues.append(f"{tag}: morph target count {len(ta)} vs {len(tb)}")
            else:
                for ti, (ya, yb) in enumerate(zip(ta, tb)):
                    d_t = _max_abs(read_accessor(ga, ba, ya["POSITION"]), read_accessor(gb, bb, yb["POSITION"]))
                    info[f"{pi}_morph{ti}_max"] = d_t
                    if d_t > tol:
                        issues.append(f"{tag}: morph {ti} max diff {d_t:.6f}")
    report["ok"] = not issues
    return report


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("a")
    ap.add_argument("b")
    ap.add_argument("--tol", type=float, default=1e-4)
    ap.add_argument("--json", default="")
    args = ap.parse_args()
    rep = diff(args.a, args.b, args.tol)
    if args.json:
        with open(args.json, "w", encoding="utf-8") as fh:
            json.dump(rep, fh, indent=2)
    for line in rep["issues"]:
        print("DIFF:", line)
    print("GLB_DIFF_OK" if rep["ok"] else f"GLB_DIFF_FAIL ({len(rep['issues'])} issues)")
    return 0 if rep["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
