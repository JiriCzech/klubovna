"""Blender side of the character validation harness: build ONE variant and measure it.

Run by `tools/harness/run_harness.py` (or by hand):
    blender -b --factory-startup -P blender/scripts/harness_variant.py -- \
        --out-dir <dir> --tag <name> [--morph a.json b.json ...] [--spec features.json] [--quick]

Writes `<out-dir>/glb/<tag>.glb`, `<out-dir>/sheets/<tag>.png`, `<out-dir>/variants/<tag>.json`.

Measurements (all render based, so they see exactly what a player would see):
  * poke_through : covered body skin is painted pure red, everything else white; red pixels over
                   (poses x camera ring) = skin pushing out through clothes. The exporter deletes covered skin,
                   so this is NOT visible in game; it shows where a garment collapses below the body surface.
  * see_through  : same shots with the body shrunk 2 cm along its normals. Skin that merely pushed through the
                   cloth disappears under it; red that is still visible lies behind a real opening (hole, gap,
                   sleeve too short). In game the skin is gone there, so the player sees inside the garment.
  * eye_visible  : eyeball pixels seen from the front / eyeball pixels with everything else hidden. Independent
                   of eye size; drops when the eyes sink into the head, rises when they pop out.
  * ear_front / ear_side : the same visibility fraction for the ears (buried or detached ears).
  * scalp_ratio  : red head-skin pixels / all pixels from above and behind (skull through cap / hair).
  * ground       : lowest sneaker point in rest, sit and walk (floating or sinking feet).
"""

import argparse
import json
import math
import os
import sys
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bmesh  # noqa: E402
import bpy  # noqa: E402
import numpy as np  # noqa: E402
from mathutils import Vector  # noqa: E402

import build_hero_glb as builder  # noqa: E402
from character_engine.config import MorphSpec  # noqa: E402
from character_engine.exporter import EXPOSED_FACE_ATTR, FACE_SUBD_L2_NAMES  # noqa: E402
from character_engine.animations import (  # noqa: E402
    apply_expression_shock,
    apply_expression_suspicious,
    reset_rig_and_expressions,
)

QA_ATTR = "klub_qa"
RED = (1.0, 0.0, 0.0, 1.0)
GREEN = (0.0, 1.0, 0.0, 1.0)
BLUE = (0.0, 0.0, 1.0, 1.0)
WHITE = (1.0, 1.0, 1.0, 1.0)
SHRINK_M = 0.02
HEADWEAR_PREFIXES = ("Outfit_Cap", "Outfit_Hair", "Outfit_Beanie", "Outfit_Hat")
GLASSES_PREFIX = "Outfit_Glasses"


# ---------------------------------------------------------------------------------------------------------------
# Scene helpers
# ---------------------------------------------------------------------------------------------------------------

def _parse_args() -> argparse.Namespace:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--morph", nargs="*", default=[])
    ap.add_argument("--spec", default="")
    ap.add_argument("--outfit", nargs="*", default=[], help="JSON files with OutfitSpec fields (look presets)")
    ap.add_argument("--quick", action="store_true", help="Fewer poses and views (smoke test)")
    ap.add_argument("--sabotage", default="", choices=["", *SABOTAGES],
                    help="Self-test only: break the built character on purpose so a check must fail")
    return ap.parse_args(argv)


def _move_vertices(obj: bpy.types.Object, fn) -> None:
    for v in obj.data.vertices:
        v.co = fn(v.co)
    obj.data.update()


def _sabotage_holes() -> None:
    """Cut a window into the hoodie chest."""
    obj = bpy.data.objects["Outfit_Hoodie_Body"]
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    doomed = []
    for f in bm.faces:
        c = f.calc_center_median()
        if 0.98 < c.z < 1.10 and c.y < 0.0 and abs(c.x) < 0.09:
            doomed.append(f)
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def _sabotage_eyes() -> None:
    """Push the eyeballs 3 cm back into the skull (the character faces -Y)."""
    for o in bpy.data.objects:
        if o.type == "MESH" and o.name.startswith("Char_Eye_"):
            _move_vertices(o, lambda co: co + Vector((0.0, 0.03, 0.0)))


def _sabotage_ears() -> None:
    """Pull both ears 3 cm away from the head."""
    for o in bpy.data.objects:
        if o.type == "MESH" and o.name.startswith("Char_Ear_"):
            side = 1.0 if o.name.endswith("_L") else -1.0
            _move_vertices(o, lambda co, s=side: co + Vector((0.03 * s, 0.0, 0.0)))


def _sabotage_cap() -> None:
    """Shrink the cap by 12 % so the skull comes through."""
    obj = bpy.data.objects["Outfit_Cap"]
    centre = sum((v.co for v in obj.data.vertices), Vector()) / len(obj.data.vertices)
    _move_vertices(obj, lambda co: centre + (co - centre) * 0.88)


def _sabotage_glasses() -> None:
    """Push the glasses 3.5 cm back into the face."""
    _move_vertices(bpy.data.objects["Outfit_Glasses"], lambda co: co + Vector((0.0, 0.035, 0.0)))


def _sabotage_ground() -> None:
    """Lift the whole character 5 cm off the floor."""
    bpy.data.objects["Char_Armature"].location.z += 0.05
    bpy.context.view_layer.update()


SABOTAGES = {
    "holes": _sabotage_holes,
    "eyes": _sabotage_eyes,
    "ears": _sabotage_ears,
    "cap": _sabotage_cap,
    "glasses": _sabotage_glasses,
    "ground": _sabotage_ground,
}


def _rigged_meshes(arm: bpy.types.Object) -> List[bpy.types.Object]:
    return [
        o for o in bpy.data.objects
        if o.type == "MESH" and any(m.type == "ARMATURE" and m.object == arm for m in o.modifiers)
    ]


def _paint(obj: bpy.types.Object, rgba: Sequence[float], face_colors: Optional[List[Sequence[float]]] = None) -> None:
    """Fill the QA corner-color attribute with one color, or one color per face."""
    me = obj.data
    attr = me.color_attributes.get(QA_ATTR)
    if attr is None:
        attr = me.color_attributes.new(name=QA_ATTR, type="BYTE_COLOR", domain="CORNER")
    if face_colors is None:
        data = list(rgba) * len(me.loops)
    else:
        data = [0.0] * (len(me.loops) * 4)
        for p in me.polygons:
            c = face_colors[p.index]
            for li in range(p.loop_start, p.loop_start + p.loop_total):
                data[li * 4:li * 4 + 4] = c
    attr.data.foreach_set("color", data)
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.find(QA_ATTR)
    me.update()


class Stage:
    """Camera + render settings + pose control for one built character."""

    def __init__(self, tmp_dir: str) -> None:
        self.scn = bpy.context.scene
        self.tmp_dir = tmp_dir
        os.makedirs(tmp_dir, exist_ok=True)
        for o in list(self.scn.objects):
            if o.type in {"CAMERA", "LIGHT"} or o.name.startswith("LookDev"):
                bpy.data.objects.remove(o, do_unlink=True)
        self.arm = bpy.data.objects["Char_Armature"]
        self.head = bpy.data.objects["Char_Head"]
        self.meshes = _rigged_meshes(self.arm)
        # The GLB is already written. UV layers only slow down the SubD evaluation of every QA shot (2x).
        for o in self.meshes:
            while o.data.uv_layers:
                o.data.uv_layers.remove(o.data.uv_layers[0])
        self.body = bpy.data.objects["Char_Body"]
        for m in [m for m in self.body.modifiers if m.type == "MASK"]:
            self.body.modifiers.remove(m)
        self.body_culled = self._make_culled_body()
        for o in self.meshes + [self.body_culled]:
            for m in o.modifiers:
                if m.type == "SUBSURF":
                    # Mirror the exporter: SubD 2 on body / face, SubD 1 on garments.
                    lvl = 2 if o.name in FACE_SUBD_L2_NAMES else 1
                    m.levels = lvl
                    m.render_levels = lvl
        cam_data = bpy.data.cameras.new("QA_Cam")
        cam_data.type = "ORTHO"
        cam_data.clip_start = 0.05
        cam_data.clip_end = 30.0
        self.cam = bpy.data.objects.new("QA_Cam", cam_data)
        self.scn.collection.objects.link(self.cam)
        self.scn.camera = self.cam
        self.scn.render.engine = "BLENDER_WORKBENCH"
        self.scn.render.film_transparent = True
        self.scn.render.image_settings.file_format = "PNG"
        self.scn.render.image_settings.color_mode = "RGBA"
        self.scn.view_settings.view_transform = "Standard"
        ad = self.arm.animation_data
        if ad is not None:
            for tr in ad.nla_tracks:
                tr.mute = True
        self._shot = 0

    def _make_culled_body(self) -> bpy.types.Object:
        """Body copy without clothing-covered faces: what the exporter writes into the GLB."""
        src = self.body
        flags = [0] * len(src.data.polygons)
        src.data.attributes[EXPOSED_FACE_ATTR].data.foreach_get("value", flags)
        obj = src.copy()
        obj.data = src.data.copy()
        obj.name = "QA_BodyCulled"
        self.scn.collection.objects.link(obj)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if not flags[f.index]], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()
        obj.hide_render = True
        return obj

    def shrink_body(self, on: bool) -> None:
        """Pull the full body SHRINK_M inwards along its normals (see `measure_fit`)."""
        mod = self.body.modifiers.get("QA_Shrink")
        if mod is None:
            mod = self.body.modifiers.new(name="QA_Shrink", type="DISPLACE")
            mod.direction = "NORMAL"
            mod.mid_level = 0.0
            mod.strength = -SHRINK_M
        mod.show_render = on
        mod.show_viewport = on

    def use_culled_body(self, culled: bool) -> None:
        self.body.hide_render = culled
        self.body_culled.hide_render = not culled

    # -- shading ------------------------------------------------------------------------------------------------
    def flat(self) -> None:
        sh = self.scn.display.shading
        sh.light = "FLAT"
        sh.color_type = "VERTEX"
        sh.show_shadows = False
        sh.show_cavity = False
        sh.show_backface_culling = False
        self.scn.display.render_aa = "OFF"

    def lit(self) -> None:
        sh = self.scn.display.shading
        sh.light = "STUDIO"
        sh.color_type = "MATERIAL"
        sh.show_backface_culling = False
        self.scn.display.render_aa = "8"

    # -- pose ---------------------------------------------------------------------------------------------------
    def pose(self, action: Optional[str], frame: int = 1) -> None:
        ad = self.arm.animation_data
        if action is None:
            if ad is not None:
                ad.action = None
            reset_rig_and_expressions(self.arm, self.head)
            self.scn.frame_set(1)
        else:
            act = bpy.data.actions[action]
            ad.action = act
            if hasattr(ad, "action_slot") and len(act.slots):
                ad.action_slot = act.slots[0]
            self.scn.frame_set(frame)
        bpy.context.view_layer.update()

    def frames(self, action: str, count: int) -> List[int]:
        act = bpy.data.actions[action]
        f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
        if count <= 1:
            return [f0]
        return sorted({int(round(f0 + (f1 - f0) * i / count)) for i in range(count)})

    # -- camera -------------------------------------------------------------------------------------------------
    def aim(self, target: Vector, azimuth_deg: float, elevation_deg: float, ortho_scale: float, dist: float = 6.0) -> None:
        """Azimuth 0 = in front of the character (it faces -Y), 90 = its left side (+X), 180 = behind."""
        az, el = math.radians(azimuth_deg), math.radians(elevation_deg)
        direction = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
        self.cam.location = target + direction * dist
        self.cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
        self.cam.data.ortho_scale = ortho_scale

    def render(self, size: int, keep_as: str = "") -> np.ndarray:
        """Render and return an (h, w, 4) float array (row 0 = bottom)."""
        self.scn.render.resolution_x = size
        self.scn.render.resolution_y = size
        self._shot += 1
        path = keep_as or os.path.join(self.tmp_dir, "shot.png")
        self.scn.render.filepath = path
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(path, check_existing=False)
        buf = np.empty(size * size * 4, dtype=np.float32)
        img.pixels.foreach_get(buf)
        bpy.data.images.remove(img)
        return buf.reshape(size, size, 4)

    # -- landmarks ----------------------------------------------------------------------------------------------
    def bone_world(self, name: str, tail: bool = False) -> Vector:
        b = self.arm.data.bones[name]
        return self.arm.matrix_world @ (b.tail_local if tail else b.head_local)

    def height(self) -> float:
        return max((o.matrix_world @ v.co).z for o in self.meshes for v in o.data.vertices)


def _mask(img: np.ndarray, rgb: Tuple[int, int, int]) -> np.ndarray:
    """Pixels that are (almost) exactly the given pure color."""
    hi, lo = 0.9, 0.1
    m = img[..., 3] > 0.5
    for ch, on in enumerate(rgb):
        m &= (img[..., ch] > hi) if on else (img[..., ch] < lo)
    return m


def _count(img: np.ndarray, rgb: Tuple[int, int, int]) -> int:
    return int(_mask(img, rgb).sum())


def _opaque(img: np.ndarray) -> int:
    return int((img[..., 3] > 0.5).sum())


# ---------------------------------------------------------------------------------------------------------------
# Measurements
# ---------------------------------------------------------------------------------------------------------------

def _save_array(img: np.ndarray, path: str) -> str:
    out = bpy.data.images.new("qa_dbg", img.shape[1], img.shape[0], alpha=True)
    out.pixels.foreach_set(np.ascontiguousarray(img, dtype=np.float32).ravel())
    out.filepath_raw = path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    return path


def measure_fit(st: Stage, out_dir: str, tag: str, quick: bool) -> Dict[str, Any]:
    """Poke-through (covered skin outside the clothes) and see-through (holes) over poses x camera ring."""
    flags = [0] * len(st.body.data.polygons)
    st.body.data.attributes[EXPOSED_FACE_ATTR].data.foreach_get("value", flags)
    for o in st.meshes + [st.body_culled]:
        _paint(o, WHITE)
    _paint(st.body, WHITE, [GREEN if f else RED for f in flags])

    poses: List[Tuple[Optional[str], int]] = [(None, 1)]
    for action, n_full, n_quick in (("Idle_Stand", 2, 1), ("Sit_Table", 3, 1), ("Walk_Loop", 6, 2)):
        for f in st.frames(action, n_quick if quick else n_full):
            poses.append((action, f))
    views: List[Tuple[float, float]] = [(float(az), 10.0) for az in range(0, 360, 90 if quick else 45)]
    if not quick:
        views += [(0.0, 55.0), (180.0, 55.0), (0.0, -30.0), (180.0, -30.0)]

    h = st.height()
    target = Vector((0.0, -0.05, h * 0.5))
    scale = h * 1.25
    size = 512
    st.use_culled_body(False)
    st.flat()

    def _blank() -> Dict[str, Any]:
        return {"total": 0, "max_single_image": 0, "max_per_pose": {}, "worst": {}, "_img": None}

    poke, holes = _blank(), _blank()
    shots = 0
    for action, frame in poses:
        st.pose(action, frame)
        key = action or "REST"
        for az, el in views:
            st.aim(target, az, el, scale)
            st.shrink_body(False)
            full = st.render(size)
            st.shrink_body(True)
            shrunk = st.render(size)
            shots += 1
            red_mask = _mask(full, (1, 0, 0))
            hole_mask = _mask(shrunk, (1, 0, 0))
            for acc, mask in ((poke, red_mask), (holes, hole_mask)):
                n = int(mask.sum())
                acc["total"] += n
                acc["max_per_pose"][key] = max(acc["max_per_pose"].get(key, 0), n)
                if n > acc["max_single_image"]:
                    acc["max_single_image"] = n
                    acc["worst"] = {"pixels": n, "pose": key, "frame": frame, "view": [az, el]}
                    dbg = np.empty_like(full)
                    dbg[..., :3] = np.where(full[..., 3:4] > 0.5, 0.85, 0.12)
                    dbg[red_mask, :3] = (1.0, 0.0, 0.0)
                    dbg[hole_mask, :3] = (1.0, 0.0, 1.0)
                    dbg[..., 3] = 1.0
                    acc["_img"] = dbg
    for name, acc in (("poke", poke), ("holes", holes)):
        img = acc.pop("_img")
        acc["worst_png"] = (
            _save_array(img, os.path.join(out_dir, "sheets", f"{tag}_{name}_worst.png")) if img is not None else ""
        )
    st.shrink_body(False)
    st.use_culled_body(True)
    st.pose(None)
    return {
        "shots": shots,
        "shrink_m": SHRINK_M,
        "mm_per_pixel": round(1000.0 * scale / size, 2),
        "poke_through": poke,
        "see_through": holes,
    }


def _visible_fraction(st: Stage, prefix: str, size: int = 512) -> float:
    """Blue pixels of the `prefix` objects in the current view / the same with every other mesh hidden."""
    everything = st.meshes + [st.body_culled]
    for o in everything:
        _paint(o, BLUE if o.name.startswith(prefix) else WHITE)
    seen = _count(st.render(size), (0, 0, 1))
    hidden = [(o, o.hide_render) for o in everything if not o.name.startswith(prefix)]
    for o, _state in hidden:
        o.hide_render = True
    alone = _count(st.render(size), (0, 0, 1))
    for o, state in hidden:
        o.hide_render = state
    return round(seen / max(1, alone), 4)


def measure_face(st: Stage) -> Dict[str, Any]:
    """Eye and ear visibility and head skin showing from above / behind (rest pose)."""
    st.pose(None)
    st.use_culled_body(True)
    st.flat()
    head_base = st.bone_world("Head")
    head_top = st.bone_world("Head", tail=True)
    head_len = (head_top - head_base).length
    center = head_base.lerp(head_top, 0.45)
    eye_mid = (st.bone_world("LeftEye") + st.bone_world("RightEye")) * 0.5

    st.aim(Vector((0.0, eye_mid.y, eye_mid.z)), 0.0, 0.0, head_len * 1.6)
    eye_visible = _visible_fraction(st, "Char_Eye_")
    st.aim(center, 0.0, 0.0, head_len * 2.2)
    ear_front = _visible_fraction(st, "Char_Ear_")
    st.aim(center, 90.0, 0.0, head_len * 2.2)
    ear_side = _visible_fraction(st, "Char_Ear_L")

    glasses_front = glasses_side = None
    if any(o.name.startswith(GLASSES_PREFIX) for o in st.meshes):
        st.aim(center, 0.0, 0.0, head_len * 2.2)
        glasses_front = _visible_fraction(st, GLASSES_PREFIX)
        st.aim(center, 90.0, 0.0, head_len * 2.2)
        glasses_side = _visible_fraction(st, GLASSES_PREFIX)

    has_headwear = any(o.name.startswith(HEADWEAR_PREFIXES) for o in st.meshes)
    for o in st.meshes + [st.body_culled]:
        _paint(o, RED if o.name == "Char_Head" else WHITE)
    scalp_red = scalp_all = 0
    for az, el in ((0.0, 85.0), (180.0, 20.0), (135.0, 35.0), (225.0, 35.0)):
        st.aim(center, az, el, head_len * 1.9)
        img = st.render(384)
        scalp_red += _count(img, (1, 0, 0))
        scalp_all += _opaque(img)
    return {
        "eye_visible": eye_visible,
        "ear_front": ear_front,
        "ear_side": ear_side,
        "glasses_front": glasses_front,
        "glasses_side": glasses_side,
        "has_headwear": has_headwear,
        "scalp_ratio": round(scalp_red / max(1, scalp_all), 5),
    }


def measure_ground(st: Stage, quick: bool) -> Dict[str, Any]:
    """Lowest sneaker (or body) point per pose, in metres."""
    feet = [o for o in st.meshes if o.name.startswith("Outfit_Sneaker")] or [bpy.data.objects["Char_Body"]]

    def _min_z() -> float:
        dg = bpy.context.evaluated_depsgraph_get()
        lo = float("inf")
        for o in feet:
            ev = o.evaluated_get(dg)
            m = ev.to_mesh()
            co = np.empty(len(m.vertices) * 3, dtype=np.float32)
            m.vertices.foreach_get("co", co)
            ev.to_mesh_clear()
            lo = min(lo, float(co.reshape(-1, 3)[:, 2].min()) + o.matrix_world.translation.z)
        return lo

    st.pose(None)
    out: Dict[str, Any] = {"rest_min_z": round(_min_z(), 5)}
    for action, key, n in (("Sit_Table", "sit", 3), ("Walk_Loop", "walk", 8)):
        zs = []
        for f in st.frames(action, 2 if quick else n):
            st.pose(action, f)
            zs.append(_min_z())
        out[f"{key}_min_z"] = round(min(zs), 5)
        out[f"{key}_max_of_min_z"] = round(max(zs), 5)
    st.pose(None)
    return out


def render_contact_sheet(st: Stage, path: str) -> str:
    """2 x 4 lit sheet: front, side, sit, walk / neutral, smile, shock, suspicious."""
    st.lit()
    st.use_culled_body(True)
    h = st.height()
    body_t = Vector((0.0, -0.05, h * 0.5))
    tiles: List[np.ndarray] = []
    size = 400

    st.pose(None)
    st.aim(body_t, 0.0, 5.0, h * 1.15)
    tiles.append(st.render(size))
    st.aim(body_t, 90.0, 5.0, h * 1.15)
    tiles.append(st.render(size))
    st.pose("Sit_Table", st.frames("Sit_Table", 3)[1])
    st.aim(body_t + Vector((0.0, -0.15, -0.1)), 35.0, 15.0, h * 1.05)
    tiles.append(st.render(size))
    st.pose("Walk_Loop", st.frames("Walk_Loop", 6)[2])
    st.aim(body_t, 40.0, 10.0, h * 1.15)
    tiles.append(st.render(size))

    def _face_tile() -> np.ndarray:
        base, top = st.bone_world("Head"), st.bone_world("Head", tail=True)
        st.aim(base.lerp(top, 0.42), 14.0, 4.0, (top - base).length * 1.75)
        return st.render(size)

    keys = st.head.data.shape_keys.key_blocks if st.head.data.shape_keys else {}
    st.pose(None)
    tiles.append(_face_tile())
    st.pose(None)
    if "Mouth_Smile" in keys:
        keys["Mouth_Smile"].value = 1.0
    tiles.append(_face_tile())
    st.pose(None)
    apply_expression_shock(st.arm, st.head)
    bpy.context.view_layer.update()
    tiles.append(_face_tile())
    st.pose(None)
    apply_expression_suspicious(st.arm, st.head)
    bpy.context.view_layer.update()
    tiles.append(_face_tile())
    st.pose(None)

    bg = np.array([0.16, 0.16, 0.17, 1.0], dtype=np.float32)
    flat_tiles = []
    for t in tiles:
        a = t[..., 3:4]
        flat_tiles.append(t * a + bg * (1.0 - a))
    sheet = np.concatenate(
        [np.concatenate(flat_tiles[4:], axis=1), np.concatenate(flat_tiles[:4], axis=1)], axis=0
    )  # row 0 of the array is the bottom of the image
    img = bpy.data.images.new("sheet", sheet.shape[1], sheet.shape[0], alpha=True)
    img.pixels.foreach_set(sheet.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
    return path


# ---------------------------------------------------------------------------------------------------------------
# Entry
# ---------------------------------------------------------------------------------------------------------------

def main() -> None:
    args = _parse_args()
    t0 = time.time()
    for sub in ("glb", "sheets", "variants", "tmp"):
        os.makedirs(os.path.join(args.out_dir, sub), exist_ok=True)

    morph_fields: Dict[str, Any] = {}
    for path in args.morph:
        with open(path, "r", encoding="utf-8") as fh:
            d = json.load(fh)
        d.pop("name", None)
        morph_fields.update(d)
    spec_overrides: Dict[str, Any] = {}
    if args.spec:
        with open(args.spec, "r", encoding="utf-8") as fh:
            spec_overrides = json.load(fh)

    outfit_overrides: Dict[str, Any] = {}
    for path in args.outfit:
        with open(path, "r", encoding="utf-8") as fh:
            outfit_overrides.update(json.load(fh))

    glb_path = os.path.join(args.out_dir, "glb", f"{args.tag}.glb")
    build_report = builder.build(
        glb_path, "", spec_overrides, MorphSpec(name=args.tag, **morph_fields), outfit_overrides=outfit_overrides
    )

    if args.sabotage:
        SABOTAGES[args.sabotage]()
    st = Stage(os.path.join(args.out_dir, "tmp", args.tag))
    result: Dict[str, Any] = {
        "tag": args.tag,
        "sabotage": args.sabotage,
        "morph": morph_fields,
        "spec": spec_overrides,
        "look_overrides": outfit_overrides,
        "head_items": build_report["head_items"],
        "outfit_groups": build_report["outfit_groups"],
        "glb": glb_path,
        "bone_count": build_report["bone_count"],
        "ground_dz": build_report["morph"].get("ground_dz", 0.0),
        "height": round(st.height(), 4),
        "fit": measure_fit(st, args.out_dir, args.tag, args.quick),
        "face": measure_face(st),
        "ground": measure_ground(st, args.quick),
    }
    result["sheet"] = render_contact_sheet(st, os.path.join(args.out_dir, "sheets", f"{args.tag}.png"))
    result["seconds"] = round(time.time() - t0, 1)
    with open(os.path.join(args.out_dir, "variants", f"{args.tag}.json"), "w", encoding="utf-8") as fh:
        json.dump(result, fh, indent=2)
    print("HARNESS_VARIANT_OK", args.tag, result["seconds"])


if __name__ == "__main__":
    main()
