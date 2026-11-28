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
    _cfg_mod, _mat_mod, _body_mod, _face_mod, _rig_studio_mod,
    _w_hair, _w_hats, _w_tops, _w_bottoms, _w_shoes, _wardrobe_mod,
    _rig_mod, _anim_mod, _exp_mod,
):
    importlib.reload(_m)

from character_engine.config import CharacterSpec, OutfitSpec
from character_engine.materials import build_character_materials, build_wardrobe_materials
from character_engine.base_body import build_character_base
from character_engine.wardrobe import build_wardrobe_outfit
from character_engine.preview_rig import _aim_object_at, build_lookdev_studio
from character_engine.build_base_character import clear_scene
from character_engine.rig import build_character_rig
from character_engine.animations import (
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
    prefix: str = "char_rig_v1d",
    qa_mode: str = "v1d",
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

    actions = build_core_animations(arm_obj, head_obj)

    renders_dir = os.path.join(project_root, "blender", "renders")
    blend_path = os.path.join(project_root, "blender", "characters", "hero_grey_hoodie_rigged_v1.blend")
    glb_path = os.path.join(project_root, "godot", "assets", "characters", "hero_grey_hoodie.glb")

    if qa_mode == "v1d":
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
    }


if __name__ == "__main__":
    root_dir = os.path.abspath(os.path.join(_THIS_DIR, "..", "..", ".."))
    out = build_rig_and_export_hero(project_root=root_dir, prefix="char_rig_v1d", qa_mode="v1d")
    print("RIGGED_HERO_BUILD_RESULT:", out)
