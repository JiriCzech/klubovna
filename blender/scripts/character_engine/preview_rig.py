"""Reusable LookDev studio rig & 2x2 contact sheet renderer (collection 'LookDev_Studio')."""

import math
import os
from typing import Dict, List, Tuple
import bpy
import numpy as np
from mathutils import Vector

from .materials import srgb_to_linear


def _get_or_reset_studio_collection(name: str = "LookDev_Studio") -> bpy.types.Collection:
    coll = bpy.data.collections.get(name)
    if coll is not None:
        for obj in list(coll.objects):
            data = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if data is not None and getattr(data, "users", 0) == 0:
                if isinstance(data, bpy.types.Mesh):
                    bpy.data.meshes.remove(data)
                elif isinstance(data, bpy.types.Light):
                    bpy.data.lights.remove(data)
                elif isinstance(data, bpy.types.Camera):
                    bpy.data.cameras.remove(data)
    else:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    return coll


def _aim_object_at(obj: bpy.types.Object, target: Vector) -> None:
    direction = target - obj.location
    rot_quat = direction.to_track_quat("-Z", "Y")
    obj.rotation_euler = rot_quat.to_euler()


def build_lookdev_studio() -> Dict[str, bpy.types.Object]:
    """Configure EEVEE + AgX, neutral grey turnaround studio, 3-point lighting, and camera."""
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0

    # Render engine & AgX color management
    scene.render.engine = "BLENDER_EEVEE"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Base Contrast"
    scene.view_settings.exposure = 0.0
    scene.view_settings.gamma = 1.0

    scene.eevee.taa_render_samples = 64
    scene.eevee.taa_samples = 32
    scene.eevee.use_shadows = True
    scene.eevee.shadow_ray_count = 4
    scene.eevee.shadow_step_count = 12
    scene.eevee.use_raytracing = True

    # Clean neutral mid-grey world background matching character_turnaround_ref.webp
    world = scene.world
    if world is None:
        world = bpy.data.worlds.new("LookDev_World")
        scene.world = world
    world.use_nodes = True
    bg_node = world.node_tree.nodes.get("Background")
    if bg_node is not None:
        bg_node.inputs["Color"].default_value = srgb_to_linear((0.46, 0.46, 0.45))
        bg_node.inputs["Strength"].default_value = 0.65

    studio_coll = _get_or_reset_studio_collection("LookDev_Studio")
    studio_objs: Dict[str, bpy.types.Object] = {}

    # Matte neutral grey studio floor at Z = 0.0 for soft grounding contact shadow
    mat_floor = bpy.data.materials.get("Mat_StudioFloor")
    if mat_floor is None:
        mat_floor = bpy.data.materials.new("Mat_StudioFloor")
    mat_floor.use_nodes = True
    bsdf_f = mat_floor.node_tree.nodes.get("Principled BSDF")
    if bsdf_f is not None:
        bsdf_f.inputs["Base Color"].default_value = srgb_to_linear((0.49, 0.49, 0.48))
        bsdf_f.inputs["Roughness"].default_value = 0.90
        bsdf_f.inputs["Specular IOR Level"].default_value = 0.25

    floor_mesh = bpy.data.meshes.new("StudioFloor_Mesh")
    r_f = 6.0
    floor_mesh.from_pydata(
        [(-r_f, -r_f, 0.0), (r_f, -r_f, 0.0), (r_f, r_f, 0.0), (-r_f, r_f, 0.0)],
        [],
        [(0, 1, 2, 3)],
    )
    floor_mesh.update()
    floor_obj = bpy.data.objects.new("Studio_Floor", floor_mesh)
    floor_obj.data.materials.append(mat_floor)
    studio_coll.objects.link(floor_obj)
    studio_objs["Studio_Floor"] = floor_obj

    # 3-Point Studio Lighting
    focus_pt = Vector((0.0, 0.0, 1.05))

    # 1. Warm Upper Key Light
    key_data = bpy.data.lights.new("Studio_KeyLight", type="AREA")
    key_data.energy = 135.0
    key_data.size = 2.2
    key_data.color = (1.0, 0.95, 0.89)
    key_data.use_shadow = True
    key_obj = bpy.data.objects.new("Studio_KeyLight", key_data)
    key_obj.location = Vector((-1.45, -2.35, 2.85))
    _aim_object_at(key_obj, focus_pt)
    studio_coll.objects.link(key_obj)
    studio_objs["Studio_KeyLight"] = key_obj

    # 2. Soft Front-Right Fill Light
    fill_data = bpy.data.lights.new("Studio_FillLight", type="AREA")
    fill_data.energy = 65.0
    fill_data.size = 2.8
    fill_data.color = (0.97, 0.98, 1.0)
    fill_data.use_shadow = False
    fill_obj = bpy.data.objects.new("Studio_FillLight", fill_data)
    fill_obj.location = Vector((2.10, -2.20, 1.45))
    _aim_object_at(fill_obj, focus_pt)
    studio_coll.objects.link(fill_obj)
    studio_objs["Studio_FillLight"] = fill_obj

    # 3. Cool Back Rim Light for clean silhouette separation
    rim_data = bpy.data.lights.new("Studio_RimLight", type="AREA")
    rim_data.energy = 95.0
    rim_data.size = 2.0
    rim_data.color = (0.86, 0.92, 1.0)
    rim_data.use_shadow = False
    rim_obj = bpy.data.objects.new("Studio_RimLight", rim_data)
    rim_obj.location = Vector((1.35, 2.25, 2.35))
    _aim_object_at(rim_obj, Vector((0.0, 0.0, 1.15)))
    studio_coll.objects.link(rim_obj)
    studio_objs["Studio_RimLight"] = rim_obj

    # Studio Camera (70 mm portrait lens to minimize perspective distortion, matching turnaround)
    cam_data = bpy.data.cameras.new("Studio_Camera")
    cam_data.lens = 70.0
    cam_data.clip_start = 0.05
    cam_data.clip_end = 50.0
    cam_obj = bpy.data.objects.new("Studio_Camera", cam_data)
    studio_coll.objects.link(cam_obj)
    scene.camera = cam_obj
    studio_objs["Studio_Camera"] = cam_obj

    return studio_objs


def _compose_2x2_sheet(image_paths: Dict[str, str], output_sheet_path: str, tile_size: int = 800) -> str:
    """Combine front (TL), three_quarter (TR), side (BL), face_closeup (BR) into 1600x1600 PNG."""
    sheet_size = tile_size * 2
    canvas = np.zeros((sheet_size, sheet_size, 4), dtype=np.float32)
    canvas[:, :, 3] = 1.0

    # Note: Blender image pixel buffer row 0 is BOTTOM of image!
    placements: List[Tuple[str, int, int]] = [
        ("front", tile_size, 0),                 # Top-Left: rows 800..1600, cols 0..800
        ("three_quarter", tile_size, tile_size), # Top-Right: rows 800..1600, cols 800..1600
        ("side", 0, 0),                          # Bottom-Left: rows 0..800, cols 0..800
        ("face_closeup", 0, tile_size),          # Bottom-Right: rows 0..800, cols 800..1600
    ]

    for key, row0, col0 in placements:
        img = bpy.data.images.load(image_paths[key], check_existing=False)
        arr = np.empty(tile_size * tile_size * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        tile = arr.reshape((tile_size, tile_size, 4))
        # Draw subtle 2px dark divider border for crisp sheet readability
        canvas[row0 : row0 + tile_size, col0 : col0 + tile_size, :] = tile
        bpy.data.images.remove(img)

    # Subtle 2px divider lines at center cross
    div_color = np.array([0.16, 0.16, 0.16, 1.0], dtype=np.float32)
    canvas[tile_size - 1 : tile_size + 1, :, :] = div_color
    canvas[:, tile_size - 1 : tile_size + 1, :] = div_color

    sheet_img = bpy.data.images.new("Temp_ContactSheet", width=sheet_size, height=sheet_size, alpha=True)
    sheet_img.pixels.foreach_set(canvas.ravel())
    sheet_img.filepath_raw = output_sheet_path
    sheet_img.file_format = "PNG"
    sheet_img.save()
    bpy.data.images.remove(sheet_img)
    return output_sheet_path


def render_turnaround_sheet(
    renders_dir: str,
    prefix: str = "char_base_v1",
    tile_size: int = 800,
    face_target_z: float = 1.38,
    face_dist: float = 1.05,
) -> Dict[str, str]:
    """Render front, three_quarter, side, face_closeup (800x800) + 1600x1600 contact sheet."""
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

    # Turn directions match character_turnaround_ref.webp (3/4 and side both face left on image!)
    body_target = Vector((0.0, 0.0, 0.80))
    body_dist = 3.70
    tq_rad = math.radians(34.0)

    face_target = Vector((0.0, -0.02, face_target_z))
    face_rad = math.radians(14.0)

    views: List[Tuple[str, Vector, Vector, float]] = [
        ("front", Vector((0.0, -body_dist, 0.84)), body_target, 70.0),
        (
            "three_quarter",
            Vector((math.sin(tq_rad) * body_dist, -math.cos(tq_rad) * body_dist, 0.84)),
            body_target,
            70.0,
        ),
        ("side", Vector((body_dist, 0.0, 0.84)), body_target, 70.0),
        (
            "face_closeup",
            Vector((math.sin(face_rad) * face_dist, -math.cos(face_rad) * face_dist, face_target_z + 0.02)),
            face_target,
            80.0,
        ),
    ]

    output_paths: Dict[str, str] = {}
    for view_name, cam_pos, target_pos, lens_mm in views:
        cam_obj.location = cam_pos
        cam_obj.data.lens = lens_mm
        _aim_object_at(cam_obj, target_pos)
        out_file = os.path.join(renders_dir, f"{prefix}_{view_name}.png")
        scene.render.filepath = out_file
        bpy.ops.render.render(write_still=True)
        output_paths[view_name] = out_file

    # Leave camera on front/3-quarter view for convenient viewport inspection
    cam_obj.location = Vector((math.sin(tq_rad) * body_dist, -math.cos(tq_rad) * body_dist, 0.84))
    cam_obj.data.lens = 70.0
    _aim_object_at(cam_obj, body_target)

    sheet_path = os.path.join(renders_dir, f"{prefix}_sheet.png")
    _compose_2x2_sheet(output_paths, sheet_path, tile_size=tile_size)
    output_paths["sheet"] = sheet_path
    return output_paths


def render_pocket_closeup(
    renders_dir: str,
    prefix: str = "char_hero_v1b",
    tile_size: int = 800,
) -> str:
    """Render 3/4 torso/pocket closeup highlighting side hand openings, rolled lip, and belly volume."""
    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    prev_loc = cam_obj.location.copy()
    prev_rot = cam_obj.rotation_euler.copy()
    prev_lens = cam_obj.data.lens

    scene.render.resolution_x = tile_size
    scene.render.resolution_y = tile_size
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"

    target = Vector((0.0, -0.09, 0.855))
    az_rad = math.radians(38.0)
    dist = 1.15
    cam_obj.location = Vector((math.sin(az_rad) * dist, -0.09 - math.cos(az_rad) * dist, 0.89))
    cam_obj.data.lens = 75.0
    _aim_object_at(cam_obj, target)

    out_file = os.path.join(renders_dir, f"{prefix}_pocket_closeup.png")
    scene.render.filepath = out_file
    bpy.ops.render.render(write_still=True)

    cam_obj.location = prev_loc
    cam_obj.rotation_euler = prev_rot
    cam_obj.data.lens = prev_lens
    return out_file
