"""Main Executable Builder for Rigged Hero Character & `.glb` Export (`build_rigged_hero.py`).

Builds approved Hero Grey Hoodie v1b, rigs with Humanoid + Facial + Spring bones, creates
Mouth_* Shape Keys and 3 core cyclic animations (`Idle_Stand`, `Sit_Table`, `Walk_Loop`),
exports `godot/assets/characters/hero_grey_hoodie.glb`, renders `char_rig_v1_sheet.png`,
and saves `blender/characters/hero_grey_hoodie_rigged_v1.blend`.
"""

import importlib
import math
import os
import sys
from typing import Any, Dict, List, Tuple
import bpy
import numpy as np
from mathutils import Vector

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
_SCRIPTS_DIR = os.path.dirname(_THIS_DIR)
if _SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, _SCRIPTS_DIR)

import character_engine.config as _cfg_mod
import character_engine.materials as _mat_mod
import character_engine.base_body as _body_mod
import character_engine.face_features as _face_mod
import character_engine.preview_rig as _rig_studio_mod
import character_engine.fp_grip_presets as _fp_presets_mod
import character_engine.wardrobe.hair as _w_hair
import character_engine.wardrobe.hats as _w_hats
import character_engine.wardrobe.tops as _w_tops
import character_engine.wardrobe.bottoms as _w_bottoms
import character_engine.wardrobe.shoes as _w_shoes
import character_engine.wardrobe as _wardrobe_mod
import character_engine.rig as _rig_mod
import character_engine.animations as _anim_mod
import character_engine.exporter as _exp_mod

for _m in (
    _cfg_mod, _mat_mod, _body_mod, _face_mod, _fp_presets_mod, _rig_studio_mod,
    _w_hair, _w_hats, _w_tops, _w_bottoms, _w_shoes, _wardrobe_mod,
    _rig_mod, _anim_mod, _exp_mod,
):
    importlib.reload(_m)

from character_engine.config import CharacterSpec, OutfitSpec
from character_engine.materials import build_character_materials, build_wardrobe_materials
from character_engine.base_body import build_character_base
from character_engine.wardrobe import build_wardrobe_outfit
from character_engine.preview_rig import _aim_object_at, build_lookdev_studio, render_first_person_lookdev
from character_engine.build_base_character import clear_scene
from character_engine.rig import audit_drawstring_clearance, audit_legs_and_elbows, build_character_rig
from character_engine.animations import (
    _orient_bone_world,
    apply_expression_shock,
    apply_expression_suspicious,
    apply_idle_stand_pose,
    apply_sit_table_pose,
    apply_walk_loop_pose,
    build_core_animations,
    reset_rig_and_expressions,
)
from character_engine.exporter import export_character_glb


def _compose_2x2_custom_sheet(
    tile_paths: Dict[str, str],
    layout: Tuple[str, str, str, str],
    output_sheet_path: str,
    tile_size: int = 800,
) -> str:
    """Compose (TL, TR, BL, BR) tiles into a 1600x1600 PNG contact sheet."""
    sheet_size = tile_size * 2
    canvas = np.zeros((sheet_size, sheet_size, 4), dtype=np.float32)
    canvas[:, :, 3] = 1.0

    placements: List[Tuple[str, int, int]] = [
        (layout[0], tile_size, 0),
        (layout[1], tile_size, tile_size),
        (layout[2], 0, 0),
        (layout[3], 0, tile_size),
    ]
    for key, r0, c0 in placements:
        img = bpy.data.images.load(tile_paths[key], check_existing=False)
        arr = np.empty(tile_size * tile_size * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        canvas[r0 : r0 + tile_size, c0 : c0 + tile_size, :] = arr.reshape((tile_size, tile_size, 4))
        bpy.data.images.remove(img)

    div = np.array([0.16, 0.16, 0.16, 1.0], dtype=np.float32)
    canvas[tile_size - 1 : tile_size + 1, :, :] = div
    canvas[:, tile_size - 1 : tile_size + 1, :] = div

    out_img = bpy.data.images.new("Temp_RigSheet", width=sheet_size, height=sheet_size, alpha=True)
    out_img.pixels.foreach_set(canvas.ravel())
    out_img.filepath_raw = output_sheet_path
    out_img.file_format = "PNG"
    out_img.save()
    bpy.data.images.remove(out_img)
    return output_sheet_path


def _compose_rig_2x2_sheet(
    tile_paths: Dict[str, str],
    output_sheet_path: str,
    tile_size: int = 800,
) -> str:
    """Compose sit_3q (TL), walk_3q (TR), expr_shock (BL), expr_suspicious (BR) into 1600x1600 PNG."""
    return _compose_2x2_custom_sheet(
        tile_paths,
        ("sit_3q", "walk_3q", "expr_shock", "expr_suspicious"),
        output_sheet_path,
        tile_size=tile_size,
    )


def render_anim_arms_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1b",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render 4-view animation & arm/hand QA sheet: walk_3q, walk_side, idle_3q, sit_3q."""
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `walk_3q`: Peak stride (Left leg forward / Right arm forward) from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 2. `walk_side`: Peak stride from pure side profile (+X looking toward -X, character walking left!)
    _shoot(
        "walk_side",
        Vector((3.65, 0.0, 0.84)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 3. `idle_3q`: Relaxed standing idle from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_idle_stand_pose(arm_obj, phase_rad=0.35, blink_w=0.0)
    _shoot(
        "idle_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 4. `sit_3q`: Seated card-table pose from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    _shoot(
        "sit_3q",
        Vector((math.sin(az_3q) * 3.10, -math.cos(az_3q) * 3.10, 0.90)),
        Vector((0.0, -0.06, 0.67)),
        70.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("walk_3q", "walk_side", "idle_3q", "sit_3q"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["sheet"] = sheet_path
    return outputs


def render_v1c_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1c",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render 4-view v1c QA sheet: walk_3q, walk_side, sit_3q, and closeup_wrists_sit."""
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `walk_3q`: Peak stride (Left leg forward / Right arm forward) from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 2. `walk_side`: Peak stride from pure side profile (+X)
    _shoot(
        "walk_side",
        Vector((3.65, 0.0, 0.84)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 3. `sit_3q`: Seated card-table pose from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    _shoot(
        "sit_3q",
        Vector((math.sin(az_3q) * 3.10, -math.cos(az_3q) * 3.10, 0.90)),
        Vector((0.0, -0.06, 0.67)),
        70.0,
    )

    # 4. `closeup_wrists_sit`: Tight 3/4 torso/waist/pocket/cuff-wrist closeup in Sit_Table!
    az_cu = math.radians(30.0)
    cu_dist = 1.32
    cu_tgt = Vector((0.0, -0.14, 0.685))
    _shoot(
        "closeup_wrists_sit",
        Vector((math.sin(az_cu) * cu_dist, -0.14 - math.cos(az_cu) * cu_dist, 0.77)),
        cu_tgt,
        75.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("walk_3q", "walk_side", "sit_3q", "closeup_wrists_sit"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["sheet"] = sheet_path
    return outputs


def render_v1k_elbows_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1k",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render 2x2 elbow polish QA sheet (`<prefix>_elbows_sheet.png`) under strict Godot 4 LBS:
      - Tile 1 (TL): `sit_front` – Front view of character at table (`Sit_Table`) showing both elbows & hands
      - Tile 2 (TR): `sit_left_elbow_3q` – 3/4 closeup on Left hoodie elbow in `Sit_Table`
      - Tile 3 (BL): `sit_right_elbow_side` – Pure side profile (`-X`) of Right hoodie elbow in `Sit_Table`
      - Tile 4 (BR): `idle_apose_3q` – `Idle_Stand` / relaxed 3/4 view proving smooth rest sleeve & armpit
    """
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 75.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    # Tile 1 (TL): Front view of seated character (`Sit_Table`) framing upper body, both elbows & hands
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    _shoot("sit_front", Vector((0.0, -1.62, 0.90)), Vector((0.0, -0.18, 0.80)), 74.0)

    # Tile 2 (TR): 3/4 closeup on Left hoodie elbow in `Sit_Table`
    az_l = math.radians(40.0)
    dist_l = 1.04
    tgt_l = Vector((0.15, -0.18, 0.75))
    _shoot(
        "sit_left_elbow_3q",
        Vector((tgt_l.x + math.sin(az_l) * dist_l, tgt_l.y - math.cos(az_l) * dist_l, 0.83)),
        tgt_l,
        80.0,
    )

    # Tile 3 (BL): Pure side profile (`-X` looking toward `+X`) of Right hoodie elbow in `Sit_Table`
    _shoot("sit_right_elbow_side", Vector((-1.12, -0.18, 0.77)), Vector((-0.16, -0.18, 0.76)), 82.0)

    # Tile 4 (BR): `Idle_Stand` 3/4 view proving smooth relaxed sleeve contour & intact armpit
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_idle_stand_pose(arm_obj, phase_rad=0.35, blink_w=0.0)
    az_id = math.radians(34.0)
    _shoot(
        "idle_apose_3q",
        Vector((math.sin(az_id) * 2.05, -math.cos(az_id) * 2.05, 1.04)),
        Vector((0.04, 0.0, 0.98)),
        76.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    az_3q = math.radians(36.0)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_elbows_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("sit_front", "sit_left_elbow_3q", "sit_right_elbow_side", "idle_apose_3q"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["elbows_sheet"] = sheet_path
    return outputs


def render_v1j_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1j",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render Task #06b (`v1j`) 2x2 QA sheet (`<prefix>_legs_elbows_sheet.png`) under strict Godot 4 LBS:
      - Tile 1 (TL): `walk_left_side` – Left side profile (`+X`) of `Walk_Loop` at peak stride (phase=0)
      - Tile 2 (TR): `walk_right_side` – Right side profile (`-X`) of `Walk_Loop` at opposite peak stride (phase=pi)
      - Tile 3 (BL): `sit_elbows_3q` – Front 3/4 closeup of bent hoodie elbows & cuffs in `Sit_Table`
      - Tile 4 (BR): `sit_elbow_side` – Pure side profile closeup of bent hoodie elbow in `Sit_Table`
    """
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 75.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    # Tile 1 (TL): Left side profile (+X) of Walk_Loop peak stride (legs, calves, ankles & sneakers crystal clear!)
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot("walk_left_side", Vector((2.55, -0.02, 0.56)), Vector((0.0, -0.02, 0.50)), 72.0)

    # Tile 2 (TR): Right side profile (-X) of Walk_Loop opposite peak stride (phase = pi)
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=math.pi)
    _shoot("walk_right_side", Vector((-2.55, -0.02, 0.56)), Vector((0.0, -0.02, 0.50)), 72.0)

    # Tile 3 (BL): Front 3/4 closeup of BOTH bent hoodie elbows in Sit_Table
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_el = math.radians(34.0)
    el_dist = 1.24
    el_tgt = Vector((0.03, -0.10, 0.77))
    _shoot(
        "sit_elbows_3q",
        Vector((el_tgt.x + math.sin(az_el) * el_dist, el_tgt.y - math.cos(az_el) * el_dist, 0.85)),
        el_tgt,
        78.0,
    )

    # Tile 4 (BR): Side closeup of Left hoodie elbow bend in Sit_Table (plus opposite 3/4 readability)
    _shoot("sit_elbow_side", Vector((1.12, -0.10, 0.77)), Vector((0.12, -0.08, 0.76)), 82.0)

    reset_rig_and_expressions(arm_obj, head_obj)
    az_3q = math.radians(36.0)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_legs_elbows_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("walk_left_side", "walk_right_side", "sit_elbows_3q", "sit_elbow_side"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["legs_elbows_sheet"] = sheet_path
    return outputs


def render_v1i_qa_outputs(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
    prefix: str = "char_rig_v1i",
    tile_size: int = 800,
) -> Dict[str, Any]:
    """Render all `v1i` polish QA outputs under strict Godot 4 LBS (`use_deform_preserve_volume = False`):
      - `<prefix>_fp_card_16x9.png` (1280x720) – refined slim thumb Palm-Cradle Cabo card `12`
      - `<prefix>_fp_phone_16x9.png` (1280x720) – refined slim thumb Palm-Cradle Smartphone
      - `<prefix>_drawstrings_sheet.png` (1600x1600 2x2):
          1. `drawstrings_sit_closeup` (3/4 chest & drawstrings in `Sit_Table`)
          2. `drawstrings_walk_closeup` (3/4 chest, drawstrings & smooth armpit in `Walk_Loop`)
          3. `drawstrings_side_profile` (pure 90 deg side profile in `Sit_Table` proving tight chest drape)
          4. `drawstrings_collar_detail` (tight macro 3/4 detail of drawstring roots anchored inside hood collar!)
    """
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    fp_outputs = render_first_person_lookdev(
        renders_dir=renders_dir,
        arm_obj=arm_obj,
        head_obj=head_obj,
        body_obj=body_obj,
        char_objs=char_objs,
        outfit_groups=outfit_groups,
        prefix=prefix,
    )
    outputs: Dict[str, Any] = dict(fp_outputs)

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 80.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    # Tile 1 (TL): `drawstrings_sit_closeup` – 3/4 chest & drawstrings in `Sit_Table`
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_ds = math.radians(24.0)
    ds_dist = 1.05
    ds_sit_tgt = Vector((0.0, -0.17, 0.85))
    _shoot(
        "drawstrings_sit_closeup",
        Vector((ds_sit_tgt.x + math.sin(az_ds) * ds_dist, ds_sit_tgt.y - math.cos(az_ds) * ds_dist, 0.90)),
        ds_sit_tgt,
        80.0,
    )

    # Tile 3 (BL): `drawstrings_side_profile` – pure 90 deg side profile in `Sit_Table`
    _shoot(
        "drawstrings_side_profile",
        Vector((1.02, -0.17, 0.86)),
        Vector((0.0, -0.17, 0.85)),
        85.0,
    )

    # Tile 4 (BR): `drawstrings_collar_detail` – tight macro 3/4 closeup on drawstring roots entering hood V-collar!
    az_col = math.radians(48.0)
    col_dist = 0.62
    col_tgt = Vector((0.015, -0.145, 0.925))
    _shoot(
        "drawstrings_collar_detail",
        Vector((col_tgt.x + math.sin(az_col) * col_dist, col_tgt.y - math.cos(az_col) * col_dist, 0.955)),
        col_tgt,
        92.0,
    )

    # Tile 2 (TR): `drawstrings_walk_closeup` – chest, drawstrings & smooth armpit in `Walk_Loop`
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    az_wa = math.radians(30.0)
    wa_dist = 1.18
    wa_tgt = Vector((0.06, -0.08, 1.03))
    _shoot(
        "drawstrings_walk_closeup",
        Vector((wa_tgt.x + math.sin(az_wa) * wa_dist, wa_tgt.y - math.cos(az_wa) * wa_dist, 1.07)),
        wa_tgt,
        78.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    az_3q = math.radians(36.0)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    ds_sheet_path = os.path.join(renders_dir, f"{prefix}_drawstrings_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("drawstrings_sit_closeup", "drawstrings_walk_closeup", "drawstrings_side_profile", "drawstrings_collar_detail"),
        ds_sheet_path,
        tile_size=tile_size,
    )
    outputs["drawstrings_sheet"] = ds_sheet_path
    return outputs


def render_v1h_qa_outputs(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
    prefix: str = "char_rig_v1h",
    tile_size: int = 800,
) -> Dict[str, Any]:
    """Render all Task #05g (`v1h`) QA outputs under strict Godot 4 LBS (`use_deform_preserve_volume = False`):
      - `<prefix>_fp_card_16x9.png` (1280x720) – Palm-Cradle Cabo card `12` (`fp_ref_card.jpg`)
      - `<prefix>_fp_phone_16x9.png` (1280x720) – Palm-Cradle Smartphone (`0fp_ref_phone.jpg`)
      - `<prefix>_drawstrings_sheet.png` (1600x1600 2x2):
          1. `drawstrings_sit_closeup` (chest & BVH-offset drawstrings in `Sit_Table`)
          2. `drawstrings_walk_closeup` (chest, drawstrings & preserved smooth armpit in `Walk_Loop`)
          3. `drawstrings_side_profile` (pure side profile in `Sit_Table` proving clean chest air gap)
          4. `fp_card_palm_side` (oblique/side check of Palm-Cradle card grip proving 0% clipping)
    """
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    fp_outputs = render_first_person_lookdev(
        renders_dir=renders_dir,
        arm_obj=arm_obj,
        head_obj=head_obj,
        body_obj=body_obj,
        char_objs=char_objs,
        outfit_groups=outfit_groups,
        prefix=prefix,
    )
    outputs: Dict[str, Any] = dict(fp_outputs)

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 78.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    # Tile 1 (TL): `drawstrings_sit_closeup` – 3/4 chest & drawstrings in `Sit_Table`
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_ds = math.radians(24.0)
    ds_dist = 1.05
    ds_sit_tgt = Vector((0.0, -0.17, 0.85))
    _shoot(
        "drawstrings_sit_closeup",
        Vector((ds_sit_tgt.x + math.sin(az_ds) * ds_dist, ds_sit_tgt.y - math.cos(az_ds) * ds_dist, 0.90)),
        ds_sit_tgt,
        80.0,
    )

    # Tile 3 (BL): `drawstrings_side_profile` – pure side profile in `Sit_Table` showing clean chest air gap!
    _shoot(
        "drawstrings_side_profile",
        Vector((1.02, -0.17, 0.86)),
        Vector((0.0, -0.17, 0.85)),
        85.0,
    )

    # Tile 2 (TR): `drawstrings_walk_closeup` – chest, drawstrings & smooth front-left armpit in `Walk_Loop`
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    az_wa = math.radians(30.0)
    wa_dist = 1.18
    wa_tgt = Vector((0.06, -0.08, 1.03))
    _shoot(
        "drawstrings_walk_closeup",
        Vector((wa_tgt.x + math.sin(az_wa) * wa_dist, wa_tgt.y - math.cos(az_wa) * wa_dist, 1.07)),
        wa_tgt,
        78.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    az_3q = math.radians(36.0)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    ds_sheet_path = os.path.join(renders_dir, f"{prefix}_drawstrings_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("drawstrings_sit_closeup", "drawstrings_walk_closeup", "drawstrings_side_profile", "fp_card_palm_side"),
        ds_sheet_path,
        tile_size=tile_size,
    )
    outputs["drawstrings_sheet"] = ds_sheet_path
    return outputs


def render_v1g_qa_outputs(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
    prefix: str = "char_rig_v1g",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render all Task #05f (`v1g`) QA outputs under strict Godot 4 LBS (`use_deform_preserve_volume = False`):
      - `<prefix>_fp_card_16x9.png` (1280x720)
      - `<prefix>_fp_phone_16x9.png` (1280x720)
      - `<prefix>_armpit_sheet.png` (1600x1600 2x2):
          1. `walk_armpit_closeup` (exact same camera as `v1f` for 1:1 before/after LBS comparison!)
          2. `walk_3q` (full character in `Walk_Loop` showing natural relaxed arm swing)
          3. `sit_flank_regression` (exact `Sit_Table` flank & armpit regression check)
          4. `fp_card_side_check` (edge-on side profile of the 1st-person card grip proving 0% clipping)
    """
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    # 1. Render 16:9 First-Person Card `12`, Smartphone, and 800x800 FP Card Side Check
    fp_outputs = render_first_person_lookdev(
        renders_dir=renders_dir,
        arm_obj=arm_obj,
        head_obj=head_obj,
        body_obj=body_obj,
        char_objs=char_objs,
        outfit_groups=outfit_groups,
        prefix=prefix,
    )
    outputs: Dict[str, str] = dict(fp_outputs)

    # 2. Render 800x800 3rd-person Armpit & Regression tiles
    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # Tile 1: `walk_armpit_closeup` (1:1 identical framing to `v1f`!)
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    az_wa = math.radians(34.0)
    wa_dist = 1.24
    wa_tgt = Vector((0.12, -0.02, 0.99))
    _shoot(
        "walk_armpit_closeup",
        Vector((wa_tgt.x + math.sin(az_wa) * wa_dist, wa_tgt.y - math.cos(az_wa) * wa_dist, 1.04)),
        wa_tgt,
        78.0,
    )

    # Tile 2: `walk_3q` (full character walk stride with relaxed baggy-hoodie arm clearance)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # Tile 3: `sit_flank_regression` (exact `Sit_Table` flank/armpit/pocket/wrists check)
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_fl = math.radians(38.0)
    fl_dist = 1.32
    fl_tgt = Vector((0.03, -0.11, 0.70))
    _shoot(
        "sit_flank_regression",
        Vector((0.03 + math.sin(az_fl) * fl_dist, -0.11 - math.cos(az_fl) * fl_dist, 0.77)),
        fl_tgt,
        75.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    armpit_sheet_path = os.path.join(renders_dir, f"{prefix}_armpit_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("walk_armpit_closeup", "walk_3q", "sit_flank_regression", "fp_card_side_check"),
        armpit_sheet_path,
        tile_size=tile_size,
    )
    outputs["armpit_sheet"] = armpit_sheet_path
    return outputs


def render_v1f_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    prefix: str = "char_rig_v1f",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render dedicated 4-view v1f Armpit LBS & Readable Card-Pinch QA sheet:
    1. `walk_armpit_closeup`: tight 3/4 front-armpit closeup at peak Left arm backswing in `Walk_Loop` under Godot LBS
    2. `sit_flank_regression`: tight 3/4 `Sit_Table` flank & armpit regression test (zero dent return!)
    3. `card_pinch_front`: readable 1st-person Cabo card view from the thumb side (matching `target_lookdev.jpg`!)
    4. `card_pinch_side`: crisp edge-on profile view proving clean thumb-vs-index/middle pinch with zero clipping!
    """
    import bmesh
    from mathutils import Euler, Matrix
    from character_engine.materials import _make_pbr_mat

    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    # Enforce Godot 4 Linear Blend Skinning parity (`use_deform_preserve_volume = False` on all Armature modifiers!)
    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `walk_armpit_closeup`: Peak Left-arm backswing (`phase_rad = 0.0`, `Left arm_cp = -1`) tight 3/4 closeup
    #    directly on the front-left armpit & chest transition under LBS!
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    az_wa = math.radians(34.0)
    wa_dist = 1.24
    wa_tgt = Vector((0.12, -0.02, 0.99))
    _shoot(
        "walk_armpit_closeup",
        Vector((wa_tgt.x + math.sin(az_wa) * wa_dist, wa_tgt.y - math.cos(az_wa) * wa_dist, 1.04)),
        wa_tgt,
        78.0,
    )

    # 2. `sit_flank_regression`: Exact 1:1 regression closeup on `Sit_Table` flank, armpit, pocket & wrists!
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_fl = math.radians(38.0)
    fl_dist = 1.32
    fl_tgt = Vector((0.03, -0.11, 0.70))
    _shoot(
        "sit_flank_regression",
        Vector((0.03 + math.sin(az_fl) * fl_dist, -0.11 - math.cos(az_fl) * fl_dist, 0.77)),
        fl_tgt,
        75.0,
    )

    # 3 & 4. `card_pinch_front` & `card_pinch_side`:
    #    Pose Right hand raised cleanly forward-outward (matching 1st-person Cabo hand in `target_lookdev.jpg`),
    #    with a temporary `0.063 x 0.088 m` card pinched cleanly between thumb pad & index/middle pads!
    #    Cleaned up immediately in `finally:` -> ZERO trace in `.blend` or `.glb`!
    temp_card_obj = None
    temp_card_mesh = None
    temp_card_mat = None
    try:
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_idle_stand_pose(arm_obj, phase_rad=0.0, blink_w=0.0)

        # Raise Right arm out into wide-open front-right studio space so the THUMB-PAD face (`-pinch_nrm`)
        # of the pinched Cabo card catches the warm studio Key light cleanly — 100% unobstructed by torso!
        _orient_bone_world(arm_obj, "RightUpperArm", Vector((-0.52, -0.45, -0.73)), Vector((-0.72, -0.55, 0.42)))
        _orient_bone_world(arm_obj, "RightLowerArm", Vector((-0.18, -0.78, 0.60)), Vector((-0.42, -0.68, -0.60)))
        _orient_bone_world(arm_obj, "RightHand",     Vector((-0.06, -0.50, 0.86)), Vector((-0.34, -0.82, -0.46)))

        pbs = arm_obj.pose.bones
        # Index & Middle gently curled so their distal pads press cleanly against the back (+pinch_nrm) face
        # well clear of the lower card edge; Ring & Little tuck comfortably lower!
        pbs["RightIndexProximal"].rotation_euler = Euler((math.radians(-30.0), 0.0, 0.0), "XYZ")
        pbs["RightIndexIntermediate"].rotation_euler = Euler((math.radians(-36.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleProximal"].rotation_euler = Euler((math.radians(-34.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleIntermediate"].rotation_euler = Euler((math.radians(-40.0), 0.0, 0.0), "XYZ")
        pbs["RightRingProximal"].rotation_euler = Euler((math.radians(-54.0), 0.0, 0.0), "XYZ")
        pbs["RightRingIntermediate"].rotation_euler = Euler((math.radians(-60.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleProximal"].rotation_euler = Euler((math.radians(-60.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleIntermediate"].rotation_euler = Euler((math.radians(-66.0), 0.0, 0.0), "XYZ")

        def _measure_pinch(tx_deg: float, tz_deg: float, tdx_deg: float):
            pbs["RightThumbProximal"].rotation_euler = Euler(
                (math.radians(tx_deg), 0.0, math.radians(tz_deg)), "XYZ"
            )
            pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(tdx_deg), 0.0, 0.0), "XYZ")
            bpy.context.view_layer.update()

            deps = bpy.context.evaluated_depsgraph_get()
            ev_b = body_obj.evaluated_get(deps)
            me_e = ev_b.to_mesh()
            mw_b = ev_b.matrix_world

            td_h = arm_obj.matrix_world @ pbs["RightThumbDistal"].head
            td_t = arm_obj.matrix_world @ pbs["RightThumbDistal"].tail
            td_p = td_h.lerp(td_t, 0.65)

            ix_h = arm_obj.matrix_world @ pbs["RightIndexIntermediate"].head
            ix_t = arm_obj.matrix_world @ pbs["RightIndexIntermediate"].tail
            md_h = arm_obj.matrix_world @ pbs["RightMiddleIntermediate"].head
            md_t = arm_obj.matrix_world @ pbs["RightMiddleIntermediate"].tail
            fg_p = 0.68 * ix_h.lerp(ix_t, 0.78) + 0.32 * md_h.lerp(md_t, 0.74)

            p_vec = fg_p - td_p
            p_nrm = p_vec.normalized() if p_vec.length > 1e-5 else Vector((0.0, 1.0, 0.0))

            t_max = -1e9
            f_min = 1e9
            for v in me_e.vertices:
                wco = mw_b @ v.co
                if (wco - td_p).length < 0.019:
                    t_max = max(t_max, (wco - td_p).dot(p_nrm))
                if (wco - fg_p).length < 0.020:
                    f_min = min(f_min, (wco - td_p).dot(p_nrm))
            ev_b.to_mesh_clear()
            return td_p, fg_p, p_nrm, t_max, f_min

        card_thick = 0.0015
        target_gap = card_thick + 0.0012  # 0.6 mm clean visual clearance per side -> zero skin clipping!
        # Binary search `tz_deg` (`-2 deg` open -> `-36 deg` closed) with smooth opposable `tx = -22 deg`, `tdx = -12 deg`
        lo_tz, hi_tz = -2.0, -36.0
        best_res = _measure_pinch(-22.0, -18.0, -12.0)
        for _ in range(7):
            mid_tz = 0.5 * (lo_tz + hi_tz)
            res = _measure_pinch(-22.0, mid_tz, -12.0)
            gap = res[4] - res[3]
            best_res = res
            if abs(gap - target_gap) <= 0.00025:
                break
            if gap > target_gap:
                lo_tz = mid_tz
            else:
                hi_tz = mid_tz

        td_pad_pt, finger_pad_pt, pinch_nrm, thumb_max_s, finger_min_s = best_res
        pinch_contact_mid = td_pad_pt + pinch_nrm * (0.5 * (thumb_max_s + finger_min_s))

        # Align card plane cleanly TANGENT to the Index/Middle finger pads (`card_y_ax` parallel to Index shaft!)
        # so the card sits flat between the plump thumb pad and index/middle pads with ZERO diagonal slicing through Index!
        ix_base_w = arm_obj.matrix_world @ pbs["RightIndexProximal"].head
        ix_tip_w = arm_obj.matrix_world @ pbs["RightIndexIntermediate"].tail
        card_y_ax = (ix_tip_w - ix_base_w).normalized()
        # Orthogonalize `pinch_nrm` perpendicular to `card_y_ax` (true tangent normal between thumb pad & index pad!)
        p_nrm_tan = (pinch_nrm - card_y_ax * pinch_nrm.dot(card_y_ax)).normalized()
        pinch_nrm = p_nrm_tan

        # Re-sample exact skin extremes along the true tangent normal `pinch_nrm` so BOTH faces kiss cleanly (0 clipping!)
        deps = bpy.context.evaluated_depsgraph_get()
        ev_b = body_obj.evaluated_get(deps)
        me_e = ev_b.to_mesh()
        mw_b = ev_b.matrix_world
        t_max_t, f_min_t = -1e9, 1e9
        for v in me_e.vertices:
            wco = mw_b @ v.co
            if (wco - td_pad_pt).length < 0.019:
                t_max_t = max(t_max_t, (wco - td_pad_pt).dot(pinch_nrm))
            if (wco - finger_pad_pt).length < 0.022:
                f_min_t = min(f_min_t, (wco - td_pad_pt).dot(pinch_nrm))
        ev_b.to_mesh_clear()
        # Place card right on the clean gap plane outside the Index/Middle pads (`f_min_t - 0.5*card_thick - 0.0005` if tight)
        card_s = 0.5 * (t_max_t + f_min_t)
        if f_min_t - card_s < 0.5 * card_thick + 0.0004:
            card_s = f_min_t - 0.5 * card_thick - 0.0005
        pinch_contact_mid = td_pad_pt + pinch_nrm * card_s

        card_x_ax = card_y_ax.cross(pinch_nrm).normalized()
        open_x = card_x_ax if (card_x_ax.x * -0.8 + card_x_ax.y * -0.6) >= 0.0 else -card_x_ax

        # Grip cleanly near lower-right corner so the upright 0.063 x 0.088 m Cabo card rises cleanly above the pinch!
        card_center = pinch_contact_mid + open_x * 0.014 + card_y_ax * 0.026

        bm_card = bmesh.new()
        bmesh.ops.create_cube(bm_card, size=1.0)
        for v in bm_card.verts:
            v.co = Vector((v.co.x * 0.063, v.co.y * 0.088, v.co.z * card_thick))
        bmesh.ops.bevel(bm_card, geom=list(bm_card.edges), offset=0.0004, segments=1, affect="EDGES")
        temp_card_mesh = bpy.data.meshes.new("Temp_CaboCard_Mesh")
        bm_card.to_mesh(temp_card_mesh)
        bm_card.free()
        for p in temp_card_mesh.polygons:
            p.use_smooth = True

        temp_card_mat = _make_pbr_mat("Temp_Mat_CaboCard", (0.97, 0.96, 0.92), roughness=0.38, spec_ior=0.45)
        temp_card_mesh.materials.append(temp_card_mat)

        temp_card_obj = bpy.data.objects.new("Temp_CaboCard", temp_card_mesh)
        scene.collection.objects.link(temp_card_obj)
        rot_m = Matrix((open_x, card_y_ax, pinch_nrm)).transposed().to_4x4()
        rot_m.translation = card_center
        temp_card_obj.matrix_world = rot_m
        bpy.context.view_layer.update()

        # 3. `card_pinch_front`: 1st-person player view directly from the THUMB (`-pinch_nrm`) & OPEN (`+open_x`) side!
        #    100% unobstructed: shows full front face of card, plump rounded thumb pad on card & index/middle behind!
        front_focus = pinch_contact_mid + open_x * 0.008 + card_y_ax * 0.022
        cam_front_dir = (-pinch_nrm * 0.86 + open_x * 0.42 + card_y_ax * 0.24).normalized()
        _shoot(
            "card_pinch_front",
            front_focus + cam_front_dir * 0.42,
            front_focus,
            82.0,
        )

        # 4. `card_pinch_side`: Crisp edge-on profile (`+open_x`, nearly perpendicular to `pinch_nrm`)
        #    directly proving the card sits cleanly sandwiched between rounded thumb pad & index/middle pads with ZERO clipping!
        side_focus = pinch_contact_mid + card_y_ax * 0.020
        cam_side_dir = (open_x * 0.95 + card_y_ax * 0.16 - pinch_nrm * 0.14).normalized()
        _shoot(
            "card_pinch_side",
            side_focus + cam_side_dir * 0.39,
            side_focus,
            85.0,
        )
    finally:
        if temp_card_obj is not None:
            bpy.data.objects.remove(temp_card_obj, do_unlink=True)
        if temp_card_mesh is not None and temp_card_mesh.users == 0:
            bpy.data.meshes.remove(temp_card_mesh)
        if temp_card_mat is not None and temp_card_mat.users == 0:
            bpy.data.materials.remove(temp_card_mat)
        reset_rig_and_expressions(arm_obj, head_obj)

    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("walk_armpit_closeup", "sit_flank_regression", "card_pinch_front", "card_pinch_side"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["sheet"] = sheet_path
    return outputs


def render_v1e_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    prefix: str = "char_rig_v1e",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render dedicated 4-view v1e Thumb & Hand QA sheet:
    1. `hands_sit_closeup`: 1:1 comparison vs `char_rig_v1d_sit_flank_closeup.png`
    2. `hand_palm_detail`: close-up from palmar / inner-thumb side showing soft thenar pad & lower wrist-side root
    3. `hand_card_pinch`: temporary test pose with a `0.063 x 0.088 m` Cabo playing card pinched cleanly between thumb & index/middle pads (cleaned up immediately; NOT exported to `.glb`!)
    4. `walk_3q`: `Walk_Loop` 3/4 regression test
    """
    import bmesh
    from mathutils import Euler, Matrix
    from character_engine.materials import _make_pbr_mat

    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `hands_sit_closeup`: Exact 1:1 framing with `char_rig_v1d_sit_flank_closeup.png`
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    az_fl = math.radians(38.0)
    fl_dist = 1.32
    fl_tgt = Vector((0.03, -0.11, 0.70))
    _shoot(
        "hands_sit_closeup",
        Vector((0.03 + math.sin(az_fl) * fl_dist, -0.11 - math.cos(az_fl) * fl_dist, 0.77)),
        fl_tgt,
        75.0,
    )

    # 2. `hand_palm_detail`: Supinate Left forearm gently forward so studio lights illuminate the open palm,
    #    soft palmar thenar pad (`palcove brisko`), low wrist-side root, and ~46-deg thumb opposition!
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_idle_stand_pose(arm_obj, phase_rad=0.0, blink_w=0.0)
    _orient_bone_world(arm_obj, "LeftUpperArm", Vector((0.22, -0.22, -0.95)), Vector((0.88, -0.46, 0.0)))
    _orient_bone_world(arm_obj, "LeftLowerArm", Vector((-0.08, -0.92, 0.38)), Vector((0.35, 0.34, -0.87)))
    # Dorsal points downward-back (+0.32, +0.36, -0.88) -> PALM (-Z) faces UP-FORWARD (-0.32, -0.36, +0.88) toward key light!
    _orient_bone_world(arm_obj, "LeftHand", Vector((-0.10, -0.94, 0.32)), Vector((0.32, 0.36, -0.88)))
    # Keep fingers & thumb in open/relaxed anatomical pose so thenar pad & opposition angle are crystal clear
    for fn, sc in (("Index", 0.85), ("Middle", 0.95), ("Ring", 1.05), ("Little", 1.15)):
        arm_obj.pose.bones[f"Left{fn}Proximal"].rotation_euler = Euler((math.radians(-6.0 * sc), 0.0, 0.0), "XYZ")
        arm_obj.pose.bones[f"Left{fn}Intermediate"].rotation_euler = Euler((math.radians(-7.0 * sc), 0.0, 0.0), "XYZ")
    arm_obj.pose.bones["LeftThumbProximal"].rotation_euler = Euler((math.radians(-2.0), 0.0, 0.0), "XYZ")
    arm_obj.pose.bones["LeftThumbDistal"].rotation_euler = Euler((math.radians(-3.0), 0.0, 0.0), "XYZ")
    bpy.context.view_layer.update()

    lh_head = arm_obj.matrix_world @ arm_obj.pose.bones["LeftHand"].head
    lh_tail = arm_obj.matrix_world @ arm_obj.pose.bones["LeftHand"].tail
    palm_focus = lh_head.lerp(lh_tail, 0.58) + Vector((-0.010, -0.006, 0.012))
    # Shoot from inner-radial / palmar 3/4 angle showing full open palm, soft thenar pad, cuff & opposed thumb
    _shoot(
        "hand_palm_detail",
        palm_focus + Vector((-0.26, -0.41, 0.28)),
        palm_focus,
        78.0,
    )

    # 3. `hand_card_pinch`: Temporary test pose + temporary `0.063 x 0.088 m` Cabo playing card
    #    pinched cleanly between thumb pad and index/middle pads (deleted immediately in `finally:`!)
    temp_card_obj = None
    temp_card_mesh = None
    temp_card_mat = None
    try:
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_sit_table_pose(arm_obj, phase_rad=0.2)

        # Hold Left hand comfortably forward in handshake/card-pinch orientation:
        # Back of hand faces outward (+X), palm faces inward (-X), thumb comes over from top/front onto near card face!
        _orient_bone_world(arm_obj, "LeftUpperArm", Vector((0.20, -0.30, -0.93)), Vector((0.86, -0.42, 0.28)))
        _orient_bone_world(arm_obj, "LeftLowerArm", Vector((-0.22, -0.90, 0.38)), Vector((0.92, -0.18, 0.34)))
        _orient_bone_world(arm_obj, "LeftHand", Vector((-0.20, -0.92, 0.34)), Vector((0.92, -0.16, 0.36)))

        pbs = arm_obj.pose.bones
        # Index & Middle curl behind the far (+X) face of the card; Ring & Little tuck naturally further in
        pbs["LeftIndexProximal"].rotation_euler = Euler((math.radians(-28.0), 0.0, 0.0), "XYZ")
        pbs["LeftIndexIntermediate"].rotation_euler = Euler((math.radians(-32.0), 0.0, 0.0), "XYZ")
        pbs["LeftMiddleProximal"].rotation_euler = Euler((math.radians(-32.0), 0.0, 0.0), "XYZ")
        pbs["LeftMiddleIntermediate"].rotation_euler = Euler((math.radians(-36.0), 0.0, 0.0), "XYZ")
        pbs["LeftRingProximal"].rotation_euler = Euler((math.radians(-48.0), 0.0, 0.0), "XYZ")
        pbs["LeftRingIntermediate"].rotation_euler = Euler((math.radians(-54.0), 0.0, 0.0), "XYZ")
        pbs["LeftLittleProximal"].rotation_euler = Euler((math.radians(-54.0), 0.0, 0.0), "XYZ")
        pbs["LeftLittleIntermediate"].rotation_euler = Euler((math.radians(-60.0), 0.0, 0.0), "XYZ")

        # Opposable thumb flexes diagonally across onto the near (-X) face of the card opposite Index/Middle!
        pbs["LeftThumbProximal"].rotation_euler = Euler((math.radians(-28.0), 0.0, math.radians(10.0)), "XYZ")
        pbs["LeftThumbDistal"].rotation_euler = Euler((math.radians(-20.0), 0.0, 0.0), "XYZ")
        bpy.context.view_layer.update()

        # Sample exact evaluated surface contact points on ThumbDistal pad vs Index/Middle pads for zero-gap card pinch!
        deps = bpy.context.evaluated_depsgraph_get()
        ev_body = body_obj.evaluated_get(deps)
        me_eval = ev_body.to_mesh()
        mw_b = ev_body.matrix_world

        td_head = arm_obj.matrix_world @ pbs["LeftThumbDistal"].head
        td_tail = arm_obj.matrix_world @ pbs["LeftThumbDistal"].tail
        td_pad_pt = td_head.lerp(td_tail, 0.62)

        idx_head = arm_obj.matrix_world @ pbs["LeftIndexIntermediate"].head
        idx_tail = arm_obj.matrix_world @ pbs["LeftIndexIntermediate"].tail
        mid_head = arm_obj.matrix_world @ pbs["LeftMiddleIntermediate"].head
        mid_tail = arm_obj.matrix_world @ pbs["LeftMiddleIntermediate"].tail
        finger_pad_pt = 0.60 * idx_head.lerp(idx_tail, 0.65) + 0.40 * mid_head.lerp(mid_tail, 0.60)

        pinch_dir = finger_pad_pt - td_pad_pt
        pinch_dist = pinch_dir.length
        pinch_nrm = pinch_dir.normalized() if pinch_dist > 1e-5 else Vector((0.8, -0.2, -0.5)).normalized()

        thumb_max_s = -1e9
        finger_min_s = 1e9
        for v in me_eval.vertices:
            wco = mw_b @ v.co
            if (wco - td_pad_pt).length < 0.020:
                thumb_max_s = max(thumb_max_s, (wco - td_pad_pt).dot(pinch_nrm))
            if (wco - finger_pad_pt).length < 0.022:
                finger_min_s = min(finger_min_s, (wco - td_pad_pt).dot(pinch_nrm))
        ev_body.to_mesh_clear()

        # Auto-calibrate thumb flexion so gap between evaluated thumb pad & index/middle pads == card_thick + 1.0 mm (zero poke-through!)
        card_thick = 0.0015
        target_gap = card_thick + 0.0012
        cur_gap = finger_min_s - thumb_max_s
        if abs(cur_gap - target_gap) > 0.0003:
            delta_deg = math.degrees(max(-0.35, min(0.38, (cur_gap - target_gap) / 0.042)))
            pbs["LeftThumbProximal"].rotation_euler = Euler(
                (math.radians(-28.0 - delta_deg * 0.72), 0.0, math.radians(10.0 + delta_deg * 0.22)), "XYZ"
            )
            pbs["LeftThumbDistal"].rotation_euler = Euler(
                (math.radians(-20.0 - delta_deg * 0.35), 0.0, 0.0), "XYZ"
            )
            bpy.context.view_layer.update()

            deps = bpy.context.evaluated_depsgraph_get()
            ev_body = body_obj.evaluated_get(deps)
            me_eval = ev_body.to_mesh()
            td_head = arm_obj.matrix_world @ pbs["LeftThumbDistal"].head
            td_tail = arm_obj.matrix_world @ pbs["LeftThumbDistal"].tail
            td_pad_pt = td_head.lerp(td_tail, 0.62)
            pinch_dir = finger_pad_pt - td_pad_pt
            pinch_nrm = pinch_dir.normalized() if pinch_dir.length > 1e-5 else pinch_nrm
            thumb_max_s = -1e9
            finger_min_s = 1e9
            for v in me_eval.vertices:
                wco = mw_b @ v.co
                if (wco - td_pad_pt).length < 0.022:
                    thumb_max_s = max(thumb_max_s, (wco - td_pad_pt).dot(pinch_nrm))
                if (wco - finger_pad_pt).length < 0.024:
                    finger_min_s = min(finger_min_s, (wco - td_pad_pt).dot(pinch_nrm))
            ev_body.to_mesh_clear()

        pinch_contact_mid = td_pad_pt + pinch_nrm * (0.5 * (thumb_max_s + finger_min_s))

        # Card orientation: normal = `pinch_nrm` (thumb pad on `-pinch_nrm` face, index/middle on `+pinch_nrm` face!),
        # `card_y_ax` (`0.088 m` height) strictly UPWARD (+Z); `open_edge_dir` toward studio front (-Y) so studio Key light hits it!
        card_z_up = Vector((-0.14, -0.20, 0.97)).normalized()
        card_y_ax = (card_z_up - pinch_nrm * card_z_up.dot(pinch_nrm)).normalized()
        if card_y_ax.z < 0.0:
            card_y_ax = -card_y_ax
        card_x_ax = card_y_ax.cross(pinch_nrm).normalized()
        open_edge_dir = card_x_ax if card_x_ax.y < 0.0 else -card_x_ax

        # Pinch grips the lower corner so the full 0.063 x 0.088 m Cabo card fans upward & toward the open lit side!
        card_center = pinch_contact_mid + open_edge_dir * 0.008 + card_y_ax * 0.026

        bm_card = bmesh.new()
        bmesh.ops.create_cube(bm_card, size=1.0)
        for v in bm_card.verts:
            v.co = Vector((v.co.x * 0.063, v.co.y * 0.088, v.co.z * card_thick))
        bmesh.ops.bevel(bm_card, geom=list(bm_card.edges), offset=0.0004, segments=1, affect="EDGES")
        temp_card_mesh = bpy.data.meshes.new("Temp_CaboCard_Mesh")
        bm_card.to_mesh(temp_card_mesh)
        bm_card.free()
        for p in temp_card_mesh.polygons:
            p.use_smooth = True

        temp_card_mat = _make_pbr_mat("Temp_Mat_CaboCard", (0.95, 0.94, 0.90), roughness=0.42, spec_ior=0.45)
        temp_card_mesh.materials.append(temp_card_mat)

        temp_card_obj = bpy.data.objects.new("Temp_CaboCard", temp_card_mesh)
        scene.collection.objects.link(temp_card_obj)
        rot_m = Matrix((card_x_ax, card_y_ax, pinch_nrm)).transposed().to_4x4()
        rot_m.translation = card_center
        temp_card_obj.matrix_world = rot_m
        bpy.context.view_layer.update()

        # Shoot from the brightly-lit front-palmar 3/4 side (`-pinch_nrm` = thumb face + `open_edge_dir` = front `-Y`!):
        # Shows thumb pad & palmar thenar pad pressing near face AND curled Index/Middle pads supporting opposite face!
        pinch_focus = pinch_contact_mid + card_y_ax * 0.008
        cam_dir = (-pinch_nrm * 0.64 + open_edge_dir * 0.72 + card_y_ax * 0.26).normalized()
        _shoot(
            "hand_card_pinch",
            pinch_focus + cam_dir * 0.45,
            pinch_focus,
            80.0,
        )
    finally:
        if temp_card_obj is not None:
            bpy.data.objects.remove(temp_card_obj, do_unlink=True)
        if temp_card_mesh is not None and temp_card_mesh.users == 0:
            bpy.data.meshes.remove(temp_card_mesh)
        if temp_card_mat is not None and temp_card_mat.users == 0:
            bpy.data.materials.remove(temp_card_mat)
        reset_rig_and_expressions(arm_obj, head_obj)

    # 4. `walk_3q`: Regression test of Walk_Loop from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("hands_sit_closeup", "hand_palm_detail", "hand_card_pinch", "walk_3q"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["sheet"] = sheet_path
    return outputs


def render_v1d_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1d",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render 4-view v1d QA sheet: sit_3q, sit_side, sit_flank_closeup, and walk_3q regression test."""
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `sit_3q`: Full seated character from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    _shoot(
        "sit_3q",
        Vector((math.sin(az_3q) * 3.10, -math.cos(az_3q) * 3.10, 0.90)),
        Vector((0.0, -0.06, 0.67)),
        70.0,
    )

    # 2. `sit_side`: Pure side profile of Sit_Table (flank, back, elbow, lower hem)
    _shoot(
        "sit_side",
        Vector((3.15, -0.06, 0.72)),
        Vector((0.0, -0.06, 0.67)),
        70.0,
    )

    # 3. `sit_flank_closeup`: Tight 3/4 close-up on hoodie flank, armpit, pocket & both wrists/cuffs!
    az_fl = math.radians(38.0)
    fl_dist = 1.32
    fl_tgt = Vector((0.03, -0.11, 0.70))
    _shoot(
        "sit_flank_closeup",
        Vector((0.03 + math.sin(az_fl) * fl_dist, -0.11 - math.cos(az_fl) * fl_dist, 0.77)),
        fl_tgt,
        75.0,
    )

    # 4. `walk_3q`: Regression test of Walk_Loop from 3/4 front
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.60, -math.cos(az_3q) * 3.60, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_custom_sheet(
        outputs,
        ("sit_3q", "sit_side", "sit_flank_closeup", "walk_3q"),
        sheet_path,
        tile_size=tile_size,
    )
    outputs["sheet"] = sheet_path
    return outputs


def render_rig_qa_sheet(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    prefix: str = "char_rig_v1",
    tile_size: int = 800,
) -> Dict[str, str]:
    """Render the 4 mandatory deformation & expression QA shots + 1600x1600 2x2 sheet."""
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False

    # Ensure NLA doesn't override direct QA pose inspection
    if arm_obj.animation_data is not None:
        arm_obj.animation_data.action = None
        for tr in arm_obj.animation_data.nla_tracks:
            tr.mute = True

    outputs: Dict[str, str] = {}

    def _shoot(name: str, cam_pos: Vector, tgt: Vector, lens_mm: float = 70.0) -> None:
        bpy.context.view_layer.update()
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, tgt)
        out_p = os.path.join(renders_dir, f"{prefix}_{name}.png")
        scene.render.filepath = out_p
        bpy.ops.render.render(write_still=True)
        outputs[name] = out_p

    az_3q = math.radians(36.0)

    # 1. `sit_3q`: Seated at 0.75 m table from 3/4 angle
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_sit_table_pose(arm_obj, phase_rad=0.4)
    _shoot(
        "sit_3q",
        Vector((math.sin(az_3q) * 3.10, -math.cos(az_3q) * 3.10, 0.90)),
        Vector((0.0, -0.06, 0.67)),
        70.0,
    )

    # 2. `walk_3q`: Peak stride of `Walk_Loop` from 3/4 angle
    reset_rig_and_expressions(arm_obj, head_obj)
    apply_walk_loop_pose(arm_obj, phase_rad=0.0)
    _shoot(
        "walk_3q",
        Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86)),
        Vector((0.0, 0.0, 0.80)),
        70.0,
    )

    # 3. `expr_shock`: Close-up face in shocked '13 in Cabo' expression
    apply_expression_shock(arm_obj, head_obj)
    az_face = math.radians(12.0)
    _shoot(
        "expr_shock",
        Vector((math.sin(az_face) * 1.16, -math.cos(az_face) * 1.16, 1.42)),
        Vector((0.0, -0.02, 1.395)),
        80.0,
    )

    # 4. `expr_suspicious`: Close-up face in suspicious squinting side-eye expression
    apply_expression_suspicious(arm_obj, head_obj)
    _shoot(
        "expr_suspicious",
        Vector((math.sin(az_face) * 1.16, -math.cos(az_face) * 1.16, 1.42)),
        Vector((0.0, -0.02, 1.395)),
        80.0,
    )

    # Restore clean rest pose & viewport 3/4 framing
    reset_rig_and_expressions(arm_obj, head_obj)
    cam_obj.location = Vector((math.sin(az_3q) * 3.65, -math.cos(az_3q) * 3.65, 0.86))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, Vector((0.0, 0.0, 0.80)))

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_rig_2x2_sheet(outputs, sheet_path, tile_size=tile_size)
    outputs["sheet"] = sheet_path
    return outputs


def build_rig_and_export_hero(
    project_root: str,
    prefix: str = "char_rig_v1i",
    qa_mode: str = "v1i",
) -> Dict[str, Any]:
    """Full end-to-end build -> rig -> animate -> QA render -> `.glb` export -> save `.blend`."""
    clear_scene()

    char_spec = CharacterSpec()
    outfit_spec = OutfitSpec()

    materials = build_character_materials(char_spec)
    build_wardrobe_materials(outfit_spec, materials)

    char_objs = build_character_base(char_spec, materials)
    outfit_groups = build_wardrobe_outfit(char_spec, outfit_spec, char_objs, materials)
    build_lookdev_studio()

    rig_info = build_character_rig(char_spec, char_objs, outfit_groups)
    arm_obj = rig_info["armature"]
    head_obj = char_objs["Char_Head"]
    body_obj = char_objs["Char_Body"]

    actions = build_core_animations(arm_obj, head_obj)

    top_map = {o.name: o for o in outfit_groups.get("top", [])}
    drawstring_audit: Dict[str, Dict[str, float]] = {}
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

    renders_dir = os.path.join(project_root, "blender", "renders")
    blend_path = os.path.join(project_root, "blender", "characters", "hero_grey_hoodie_rigged_v1.blend")
    glb_path = os.path.join(project_root, "godot", "assets", "characters", "hero_grey_hoodie.glb")

    if qa_mode == "v1k":
        render_paths = render_v1k_elbows_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1j":
        render_paths = render_v1j_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1i":
        render_paths = render_v1i_qa_outputs(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            body_obj=body_obj,
            char_objs=char_objs,
            outfit_groups=outfit_groups,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1h":
        render_paths = render_v1h_qa_outputs(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            body_obj=body_obj,
            char_objs=char_objs,
            outfit_groups=outfit_groups,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1g":
        render_paths = render_v1g_qa_outputs(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            body_obj=body_obj,
            char_objs=char_objs,
            outfit_groups=outfit_groups,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1f":
        render_paths = render_v1f_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            body_obj=body_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1e":
        render_paths = render_v1e_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            body_obj=body_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1d":
        render_paths = render_v1d_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "v1c":
        render_paths = render_v1c_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )
    elif qa_mode == "anim_arms":
        render_paths = render_anim_arms_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )
    else:
        render_paths = render_rig_qa_sheet(
            renders_dir=renders_dir,
            arm_obj=arm_obj,
            head_obj=head_obj,
            prefix=prefix,
            tile_size=800,
        )

    glb_audit = export_character_glb(
        output_glb_path=glb_path,
        arm_obj=arm_obj,
        char_objs=char_objs,
        outfit_groups=outfit_groups,
        spec=char_spec,
        outfit_spec=outfit_spec,
    )

    os.makedirs(os.path.dirname(blend_path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)

    return {
        "blend_path": blend_path,
        "glb_path": glb_path,
        "renders": render_paths,
        "rig": {
            "bone_count": rig_info["bone_count"],
            "bone_names": rig_info["bone_names"],
            "shape_keys": rig_info["shape_keys"],
            "actions": list(actions.keys()),
        },
        "glb_audit": glb_audit,
        "drawstring_audit": drawstring_audit,
        "legs_elbows_audit": legs_elbows_audit,
    }


if __name__ == "__main__":
    root_dir = os.path.abspath(os.path.join(_THIS_DIR, "..", "..", ".."))
    out = build_rig_and_export_hero(project_root=root_dir, prefix="char_rig_v1k", qa_mode="v1k")
    print("RIGGED_HERO_BUILD_RESULT:", out)
