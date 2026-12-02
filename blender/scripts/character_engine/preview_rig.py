"""Reusable LookDev studio rig & 2x2 contact sheet renderer (collection 'LookDev_Studio')."""

import math
import os
from typing import Any, Dict, List, Optional, Tuple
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


# ---------------------------------------------------------------------------
# First-Person 16:9 Hand & Item-Hold LookDev (`fp_card_16x9`, `fp_phone_16x9`)
# ---------------------------------------------------------------------------

_GLYPH_BITMAPS_7X9: Dict[str, Tuple[str, ...]] = {
    "1": (
        "...##..",
        "..###..",
        ".####..",
        "...##..",
        "...##..",
        "...##..",
        "...##..",
        "...##..",
        ".######",
    ),
    "2": (
        ".#####.",
        "##...##",
        ".....##",
        "....##.",
        "..###..",
        ".##....",
        "##.....",
        "##...##",
        "#######",
    ),
    "4": (
        "....##.",
        "...###.",
        "..####.",
        ".##.##.",
        "##..##.",
        "#######",
        "....##.",
        "....##.",
        "....##.",
    ),
    ":": (
        ".......",
        "..##...",
        "..##...",
        ".......",
        ".......",
        "..##...",
        "..##...",
        ".......",
        ".......",
    ),
}


def _blit_text_rgba(
    canvas: np.ndarray,
    text: str,
    x0: int,
    y0_top: int,
    scale: int,
    fg_rgba: Tuple[float, float, float, float],
    outline_rgba: Tuple[float, float, float, float] = (0.0, 0.0, 0.0, 0.0),
    outline_px: int = 0,
    invert_180: bool = False,
) -> None:
    """Stamp crisp pixel-scaled bitmap digits onto a top-down `(H, W, 4)` float32 canvas."""
    glyphs = [_GLYPH_BITMAPS_7X9[ch] for ch in text if ch in _GLYPH_BITMAPS_7X9]
    if not glyphs:
        return
    gw = 7 * scale
    gh = 9 * scale
    gap = max(2, scale * 1)
    tot_w = len(glyphs) * gw + (len(glyphs) - 1) * gap
    mask = np.zeros((gh, tot_w), dtype=bool)

    for gi, rows in enumerate(glyphs):
        gx = gi * (gw + gap)
        for ri, row_str in enumerate(rows):
            for ci, ch in enumerate(row_str):
                if ch == "#":
                    mask[ri * scale : (ri + 1) * scale, gx + ci * scale : gx + (ci + 1) * scale] = True

    if invert_180:
        mask = mask[::-1, ::-1]

    h_c, w_c, _ = canvas.shape
    if outline_px > 0 and outline_rgba[3] > 0.0:
        out_col = np.array(outline_rgba, dtype=np.float32)
        for dy in range(-outline_px, outline_px + 1):
            for dx in range(-outline_px, outline_px + 1):
                if dx * dx + dy * dy > (outline_px + 0.5) ** 2:
                    continue
                ry0 = max(0, y0_top + dy)
                ry1 = min(h_c, y0_top + dy + gh)
                rx0 = max(0, x0 + dx)
                rx1 = min(w_c, x0 + dx + tot_w)
                if ry1 > ry0 and rx1 > rx0:
                    sub_m = mask[ry0 - (y0_top + dy) : ry1 - (y0_top + dy), rx0 - (x0 + dx) : rx1 - (x0 + dx)]
                    canvas[ry0:ry1, rx0:rx1][sub_m] = out_col

    fg_col = np.array(fg_rgba, dtype=np.float32)
    ry0 = max(0, y0_top)
    ry1 = min(h_c, y0_top + gh)
    rx0 = max(0, x0)
    rx1 = min(w_c, x0 + tot_w)
    if ry1 > ry0 and rx1 > rx0:
        sub_m = mask[ry0 - y0_top : ry1 - y0_top, rx0 - x0 : rx1 - x0]
        canvas[ry0:ry1, rx0:rx1][sub_m] = fg_col


def _create_cabo_card_12_image(name: str = "Temp_Img_CaboCard12") -> bpy.types.Image:
    """Procedurally generate a vibrant 512x716 Cabo '12' playing card texture matching `target_lookdev.jpg`."""
    w, h = 512, 716
    # Build in top-down `(H, W, 4)` sRGB space, then flip vertically for Blender bottom-up UV space
    img_td = np.zeros((h, w, 4), dtype=np.float32)
    border_col = np.array([0.96, 0.95, 0.91, 1.0], dtype=np.float32)
    img_td[:, :, :] = border_col

    pad = 34
    palette = np.array(
        [
            [0.95, 0.24, 0.22, 1.0],  # Coral Red
            [0.98, 0.56, 0.14, 1.0],  # Warm Orange
            [0.98, 0.84, 0.18, 1.0],  # Gold Yellow
            [0.26, 0.78, 0.36, 1.0],  # Emerald Green
            [0.16, 0.68, 0.88, 1.0],  # Cyan Blue
            [0.36, 0.34, 0.86, 1.0],  # Indigo
            [0.78, 0.26, 0.74, 1.0],  # Magenta
        ],
        dtype=np.float32,
    )
    # Colorful diagonal rainbow mosaic inside the white card frame (just like `target_lookdev.jpg`!)
    cell = 26
    yy, xx = np.meshgrid(np.arange(pad, h - pad), np.arange(pad, w - pad), indexing="ij")
    c_idx = ((xx // cell) + (yy // cell)) % len(palette)
    checker_shade = np.where((((xx // cell) + (yy // cell)) % 2) == 0, 1.0, 0.88)[:, :, None]
    inner = palette[c_idx].copy()
    inner[:, :, :3] *= checker_shade
    img_td[pad : h - pad, pad : w - pad, :] = inner

    # Thin crisp dark inner frame line
    frame_dark = np.array([0.14, 0.13, 0.15, 1.0], dtype=np.float32)
    img_td[pad : pad + 3, pad : w - pad] = frame_dark
    img_td[h - pad - 3 : h - pad, pad : w - pad] = frame_dark
    img_td[pad : h - pad, pad : pad + 3] = frame_dark
    img_td[pad : h - pad, w - pad - 3 : w - pad] = frame_dark

    # Soft cream center medallion so the giant black '12' pops with 100% contrast
    cy, cx = h // 2, w // 2
    yg, xg = np.ogrid[:h, :w]
    dist_ell = ((xg - cx) / 142.0) ** 2 + ((yg - cy) / 128.0) ** 2
    img_td[dist_ell <= 1.08] = np.array([0.12, 0.11, 0.13, 1.0], dtype=np.float32)
    img_td[dist_ell <= 0.94] = np.array([0.98, 0.96, 0.90, 1.0], dtype=np.float32)

    # Corner white badges for top-left & bottom-right '12'
    img_td[pad + 10 : pad + 92, pad + 10 : pad + 122] = border_col
    img_td[h - pad - 92 : h - pad - 10, w - pad - 122 : w - pad - 10] = border_col

    black = (0.07, 0.07, 0.09, 1.0)
    white = (0.99, 0.98, 0.95, 1.0)
    # 1) Top-left '12'
    _blit_text_rgba(img_td, "12", pad + 18, pad + 20, scale=6, fg_rgba=black, outline_rgba=white, outline_px=3)
    # 2) Giant center '12'
    _blit_text_rgba(img_td, "12", cx - 108, cy - 63, scale=14, fg_rgba=black, outline_rgba=white, outline_px=5)
    # 3) Bottom-right inverted '12'
    _blit_text_rgba(
        img_td, "12", w - pad - 114, h - pad - 82, scale=6, fg_rgba=black, outline_rgba=white, outline_px=3, invert_180=True
    )

    img_bu = np.ascontiguousarray(img_td[::-1, :, :])
    bl_img = bpy.data.images.new(name, width=w, height=h, alpha=True)
    bl_img.colorspace_settings.name = "sRGB"
    bl_img.pixels.foreach_set(img_bu.ravel())
    bl_img.pack()
    return bl_img


def _create_smartphone_ui_image(name: str = "Temp_Img_PhoneUI") -> bpy.types.Image:
    """Procedurally generate a crisp 512x1024 smartphone home-screen texture (status bar + 3x3 app grid + dock)."""
    w, h = 512, 1024
    img_td = np.zeros((h, w, 4), dtype=np.float32)

    # Smooth twilight club gradient wallpaper
    y_norm = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    r_bg = 0.11 + 0.08 * y_norm
    g_bg = 0.14 + 0.06 * (1.0 - y_norm)
    b_bg = 0.25 + 0.12 * (1.0 - y_norm)
    img_td[:, :, 0] = r_bg
    img_td[:, :, 1] = g_bg
    img_td[:, :, 2] = b_bg
    img_td[:, :, 3] = 1.0

    def _fill_round_rect(x0: int, y0: int, rw: int, rh: int, rad: int, rgba: Tuple[float, float, float, float]) -> None:
        col = np.array(rgba, dtype=np.float32)
        yy, xx = np.ogrid[y0 : y0 + rh, x0 : x0 + rw]
        cx0, cx1 = x0 + rad, x0 + rw - rad - 1
        cy0, cy1 = y0 + rad, y0 + rh - rad - 1
        dx = np.maximum(0, np.maximum(cx0 - xx, xx - cx1))
        dy = np.maximum(0, np.maximum(cy0 - yy, yy - cy1))
        inside = (dx * dx + dy * dy) <= (rad * rad)
        img_td[y0 : y0 + rh, x0 : x0 + rw][inside] = col

    # 1) Top status bar + speaker pill + clock '21:42' + signal + green battery
    _fill_round_rect(196, 18, 120, 22, 11, (0.04, 0.04, 0.06, 1.0))
    _blit_text_rgba(img_td, "21:42", 36, 22, scale=3, fg_rgba=(0.96, 0.97, 0.99, 1.0))
    # Signal bars & battery icon on top-right
    for bi, bh in enumerate((8, 12, 16, 20)):
        img_td[42 - bh : 42, 392 + bi * 9 : 398 + bi * 9] = (0.95, 0.96, 0.99, 1.0)
    _fill_round_rect(436, 23, 44, 20, 5, (0.25, 0.86, 0.44, 1.0))

    # 2) Clean frosted header widget card
    _fill_round_rect(40, 78, w - 80, 112, 24, (0.22, 0.27, 0.38, 1.0))
    _fill_round_rect(64, 104, 190, 22, 10, (0.96, 0.78, 0.28, 1.0))
    _fill_round_rect(64, 140, 310, 16, 8, (0.78, 0.83, 0.92, 1.0))

    # 3) Vibrant 3x3 App Icon Grid
    icon_colors = [
        (0.95, 0.34, 0.28, 1.0),
        (0.24, 0.76, 0.46, 1.0),
        (0.22, 0.62, 0.96, 1.0),
        (0.97, 0.68, 0.18, 1.0),
        (0.64, 0.36, 0.92, 1.0),
        (0.18, 0.78, 0.78, 1.0),
        (0.94, 0.36, 0.62, 1.0),
        (0.38, 0.46, 0.58, 1.0),
        (0.52, 0.80, 0.24, 1.0),
    ]
    icon_sz = 104
    gap_x = 46
    gap_y = 54
    start_x = (w - (3 * icon_sz + 2 * gap_x)) // 2
    start_y = 238
    white_glyph = (0.98, 0.98, 0.99, 1.0)
    label_pill = (0.76, 0.80, 0.88, 1.0)

    for idx_i, ic_col in enumerate(icon_colors):
        r_i, c_i = divmod(idx_i, 3)
        ix = start_x + c_i * (icon_sz + gap_x)
        iy = start_y + r_i * (icon_sz + gap_y)
        _fill_round_rect(ix, iy, icon_sz, icon_sz, 24, ic_col)
        # Clean centered white symbol inside each icon + subtle app label bar below
        _fill_round_rect(ix + 28, iy + 28, 48, 48, 12 if (idx_i % 2 == 0) else 24, white_glyph)
        _fill_round_rect(ix + 18, iy + icon_sz + 12, icon_sz - 36, 10, 5, label_pill)

    # 4) Frosted Bottom Dock Bar with 4 mini icons + home indicator bar
    _fill_round_rect(34, 838, w - 68, 126, 32, (0.20, 0.24, 0.34, 1.0))
    for di, dcol in enumerate(
        ((0.24, 0.80, 0.44, 1.0), (0.24, 0.64, 0.96, 1.0), (0.96, 0.54, 0.22, 1.0), (0.88, 0.34, 0.48, 1.0))
    ):
        dx = 62 + di * 102
        _fill_round_rect(dx, 860, 82, 82, 20, dcol)
        _fill_round_rect(dx + 22, 882, 38, 38, 10, white_glyph)
    _fill_round_rect((w - 168) // 2, 988, 168, 10, 5, (0.90, 0.92, 0.96, 1.0))

    img_bu = np.ascontiguousarray(img_td[::-1, :, :])
    bl_img = bpy.data.images.new(name, width=w, height=h, alpha=True)
    bl_img.colorspace_settings.name = "sRGB"
    bl_img.pixels.foreach_set(img_bu.ravel())
    bl_img.pack()
    return bl_img


def _make_textured_card_or_screen_mat(
    name: str,
    image: bpy.types.Image,
    roughness: float = 0.38,
    emission_strength: float = 0.0,
) -> bpy.types.Material:
    """Create a Principled BSDF material driven by `image` (with optional screen self-illumination)."""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    out_n = nodes.new(type="ShaderNodeOutputMaterial")
    out_n.location = (360, 0)
    bsdf = nodes.new(type="ShaderNodeBsdfPrincipled")
    bsdf.location = (60, 0)
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.42

    tex_n = nodes.new(type="ShaderNodeTexImage")
    tex_n.location = (-260, 0)
    tex_n.image = image
    tex_n.extension = "CLIP"

    links.new(tex_n.outputs["Color"], bsdf.inputs["Base Color"])
    if emission_strength > 0.0 and "Emission Color" in bsdf.inputs and "Emission Strength" in bsdf.inputs:
        links.new(tex_n.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    links.new(bsdf.outputs["BSDF"], out_n.inputs["Surface"])
    return mat


def _build_rounded_rect_prop_mesh(
    name: str,
    width: float,
    height: float,
    thick: float,
    corner_r: float,
    front_inset: float = 0.0,
) -> bpy.types.Mesh:
    """Build a clean smooth-shaded rounded-corner slab (`+Z` local = front face with planar [0..1] UVs on mat slot 1)."""
    import bmesh

    bm = bmesh.new()
    n_arc = 5
    hx = width * 0.5 - corner_r
    hy = height * 0.5 - corner_r
    hz = thick * 0.5

    corners = [
        (hx, hy, 0.0),
        (-hx, hy, 0.0),
        (-hx, -hy, 0.0),
        (hx, -hy, 0.0),
    ]
    perim_xy: List[Tuple[float, float]] = []
    for ci, (cx, cy, _) in enumerate(corners):
        a0 = ci * (math.pi * 0.5)
        for k in range(n_arc):
            ang = a0 + (math.pi * 0.5) * (k / n_arc)
            perim_xy.append((cx + corner_r * math.cos(ang), cy + corner_r * math.sin(ang)))

    n_p = len(perim_xy)
    scale_in = max(0.70, 1.0 - (2.0 * front_inset) / max(1e-4, min(width, height)))
    front_outer = [bm.verts.new((px, py, hz)) for (px, py) in perim_xy]
    back_outer = [bm.verts.new((px, py, -hz)) for (px, py) in perim_xy]

    # Side wall quads (material 0 = body/border)
    for i in range(n_p):
        j = (i + 1) % n_p
        f_side = bm.faces.new((back_outer[i], back_outer[j], front_outer[j], front_outer[i]))
        f_side.material_index = 0

    # Back face (material 0)
    f_back = bm.faces.new(list(reversed(back_outer)))
    f_back.material_index = 0

    if front_inset > 1e-5:
        # Bezel ring (material 0) + inset screen face (material 1)
        ix_scale = (width - 2.0 * front_inset) / width
        iy_scale = (height - 2.0 * front_inset) / height
        front_inner = [bm.verts.new((px * ix_scale, py * iy_scale, hz + 0.00015)) for (px, py) in perim_xy]
        for i in range(n_p):
            j = (i + 1) % n_p
            fbz = bm.faces.new((front_outer[i], front_outer[j], front_inner[j], front_inner[i]))
            fbz.material_index = 0
        f_screen = bm.faces.new(front_inner)
        f_screen.material_index = 1
        uv_w = width - 2.0 * front_inset
        uv_h = height - 2.0 * front_inset
    else:
        f_screen = bm.faces.new(front_outer)
        f_screen.material_index = 1
        uv_w = width
        uv_h = height
        scale_in = 1.0

    uv_layer = bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for loop in f.loops:
            if f.material_index == 1:
                u_val = 0.5 + (loop.vert.co.x / max(1e-5, uv_w))
                v_val = 0.5 + (loop.vert.co.y / max(1e-5, uv_h))
                loop[uv_layer].uv = (max(0.0, min(1.0, u_val)), max(0.0, min(1.0, v_val)))
            else:
                loop[uv_layer].uv = (0.02, 0.02)

    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False  # Flat crisp planar front/screen & clean rounded perimeter
    return me


def render_first_person_lookdev(
    renders_dir: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    body_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
    prefix: str = "char_rig_v1g",
) -> Dict[str, str]:
    """Render 16:9 First-Person LookDev shots (`1280x720`, FOV ~68 deg) + `800x800` side clipping check:
      - `<prefix>_fp_card_16x9.png`: Right hand holding Cabo card `12` (1:1 with `target_lookdev.jpg`)
      - `<prefix>_fp_phone_16x9.png`: Right hand cradling smartphone with readable 3x3 UI
      - `<prefix>_fp_card_side_check.png`: Side/edge-on profile of the exact 1st-person card grip (0% clipping proof)
    All temporary props, textures, materials, lights & camera changes are removed in `finally:`.
    """
    import bmesh
    from mathutils import Euler, Matrix
    from .materials import _make_pbr_mat
    from .animations import _orient_bone_world, apply_sit_table_pose, reset_rig_and_expressions

    os.makedirs(renders_dir, exist_ok=True)
    scene = bpy.context.scene
    cam_obj = scene.camera
    if cam_obj is None:
        studio = build_lookdev_studio()
        cam_obj = studio["Studio_Camera"]

    # Guarantee Godot 4 LBS parity (`use_deform_preserve_volume = False`) and SubD L2 on hands in render
    for obj in bpy.data.objects:
        for mod in obj.modifiers:
            if mod.type == "ARMATURE":
                mod.use_deform_preserve_volume = False

    prev_subd: List[Tuple[bpy.types.Modifier, int, int]] = []
    for mod in body_obj.modifiers:
        if mod.type == "SUBSURF":
            prev_subd.append((mod, mod.levels, mod.render_levels))
            mod.levels = 2
            mod.render_levels = 2

    # Temporarily mask `Char_Body` to Right Arm/Hand only (`v.co.x < -0.095`) so the local player's exposed neck
    # right below the 1st-person eye camera never intrudes at the bottom edge of 16:9 viewmodel renders!
    fp_arm_vg = body_obj.vertex_groups.new(name="Temp_FP_RightArmOnly_VG")
    right_arm_vids = [v.index for v in body_obj.data.vertices if v.co.x < -0.095]
    fp_arm_vg.add(right_arm_vids, 1.0, "REPLACE")
    fp_arm_mask = body_obj.modifiers.new(name="Temp_FP_RightArmMask", type="MASK")
    fp_arm_mask.vertex_group = fp_arm_vg.name
    # Place mask before Subsurf so SubD L2 evaluates fast and cleanly on the right hand only
    while body_obj.modifiers.find(fp_arm_mask.name) > 1:
        with bpy.context.temp_override(object=body_obj):
            bpy.ops.object.modifier_move_up(modifier=fp_arm_mask.name)

    prev_res = (scene.render.resolution_x, scene.render.resolution_y)
    prev_cam_loc = cam_obj.location.copy()
    prev_cam_rot = cam_obj.rotation_euler.copy()
    prev_cam_lens = cam_obj.data.lens
    prev_clip_start = cam_obj.data.clip_start

    # Hide local player's head, facial parts, hair & cap ONLY during 1st-person camera renders (standard FPS viewmodel practice!)
    local_head_parts: List[bpy.types.Object] = [
        o for k, o in char_objs.items() if k != "Char_Body"
    ] + outfit_groups.get("hair", []) + outfit_groups.get("hat", [])
    prev_hide_render = [(o, o.hide_render) for o in local_head_parts]

    temp_objs: List[bpy.types.Object] = []
    temp_meshes: List[bpy.types.Mesh] = []
    temp_lights: List[bpy.types.Light] = []
    temp_mats: List[bpy.types.Material] = []
    temp_imgs: List[bpy.types.Image] = []
    outputs: Dict[str, str] = {}

    try:
        if arm_obj.animation_data is not None:
            arm_obj.animation_data.action = None
            for tr in arm_obj.animation_data.nla_tracks:
                tr.mute = True

        cam_obj.data.clip_start = 0.03

        # 1) Temporary dark-walnut Klubovna card table (`Z_top = 0.750 m`) + warm overhead pendant lamp (`target_lookdev.jpg` mood!)
        bm_tbl = bmesh.new()
        bmesh.ops.create_cone(bm_tbl, cap_ends=True, cap_tris=False, segments=48, radius1=0.82, radius2=0.82, depth=0.045)
        me_tbl = bpy.data.meshes.new("Temp_FP_Table_Mesh")
        bm_tbl.to_mesh(me_tbl)
        bm_tbl.free()
        for p in me_tbl.polygons:
            p.use_smooth = True
        mat_tbl = _make_pbr_mat("Temp_Mat_FPTable", (0.22, 0.13, 0.08), roughness=0.60, spec_ior=0.40)
        me_tbl.materials.append(mat_tbl)
        obj_tbl = bpy.data.objects.new("Temp_FP_Table", me_tbl)
        obj_tbl.location = Vector((0.0, -0.74, 0.720))
        scene.collection.objects.link(obj_tbl)
        temp_objs.append(obj_tbl)
        temp_meshes.append(me_tbl)
        temp_mats.append(mat_tbl)

        # Warm overhead Klubovna pendant lamp illuminating the tabletop & player-facing card/phone without overexposing skin
        lt_data = bpy.data.lights.new(name="Temp_FP_PendantLight_Data", type="AREA")
        lt_data.shape = "DISK"
        lt_data.size = 0.58
        lt_data.energy = 6.5
        lt_data.color = (1.0, 0.93, 0.84)
        lt_obj = bpy.data.objects.new("Temp_FP_PendantLight", lt_data)
        lt_obj.location = Vector((-0.04, -0.38, 1.56))
        _aim_object_at(lt_obj, Vector((-0.10, -0.32, 0.88)))
        scene.collection.objects.link(lt_obj)
        temp_objs.append(lt_obj)
        temp_lights.append(lt_data)

        # Gentle player-side fill so card face & thumb pad keep soft Vinyl-Toy shading
        fill_data = bpy.data.lights.new(name="Temp_FP_Fill_Data", type="AREA")
        fill_data.shape = "RECTANGLE"
        fill_data.size = 0.65
        fill_data.size_y = 0.45
        fill_data.energy = 2.2
        fill_data.color = (0.95, 0.97, 1.0)
        fill_obj = bpy.data.objects.new("Temp_FP_FillLight", fill_data)
        fill_obj.location = Vector((-0.18, 0.16, 1.14))
        _aim_object_at(fill_obj, Vector((-0.12, -0.28, 0.92)))
        scene.collection.objects.link(fill_obj)
        temp_objs.append(fill_obj)
        temp_lights.append(fill_data)

        # Seated player eye camera (`1280x720`, 28.0 mm lens = ~65.5 deg horizontal FOV, close & readable Palm-Cradle!)
        from .fp_grip_presets import (
            FP_CAMERA_PRESET,
            FP_GRIP_PRESETS,
            FP_PALM_CRADLE_WORLD_BASIS,
            compute_hand_local_socket,
            extract_right_arm_rotations_deg,
        )

        fp_eye_pos = Vector(FP_CAMERA_PRESET["eye_location_m"])
        fp_look_tgt = Vector(FP_CAMERA_PRESET["look_target_m"])
        fp_lens_mm = float(FP_CAMERA_PRESET["lens_mm"])

        hoodie_body_obj = next((o for o in outfit_groups.get("top", []) if o.name == "Outfit_Hoodie_Body"), None)

        def _count_obb_clipping(
            target_obj: Optional[bpy.types.Object],
            center: Vector,
            ax_x: Vector,
            ax_y: Vector,
            ax_z: Vector,
            w: float,
            h: float,
            t: float,
            pad: float = 0.00025,
        ) -> int:
            if target_obj is None:
                return 0
            deps_c = bpy.context.evaluated_depsgraph_get()
            ev_c = target_obj.evaluated_get(deps_c)
            me_c = ev_c.to_mesh()
            mw_c = ev_c.matrix_world
            cnt = 0
            hx, hy, hz = w * 0.5 + pad, h * 0.5 + pad, t * 0.5 + pad
            for vv in me_c.vertices:
                rc = (mw_c @ vv.co) - center
                if abs(rc.dot(ax_x)) < hx and abs(rc.dot(ax_y)) < hy and abs(rc.dot(ax_z)) < hz:
                    cnt += 1
            ev_c.to_mesh_clear()
            return cnt

        def _solve_palm_cradle_pose(
            preset_key: str,
            item_w: float,
            item_h: float,
            item_t: float,
            up_tilt_x: float,
            y_shift_from_mid: float,
            x_shift_from_left_tips: float,
            target_thumb_tip_y: float,
            thumb_distal_curl_deg: float,
        ) -> Tuple[Vector, Vector, Vector, Vector, Dict[str, Any]]:
            """Solve unified Open-Palm Cradle pose matching `fp_ref_card.jpg` & `0fp_ref_phone.jpg` with 0% clipping!
            - Right forearm & grey cuff enter diagonally from bottom-right; open palm faces player's eyes.
            - Index/Middle/Ring wrap cleanly around LEFT edge (`-item_w/2`), Little supports bottom-left corner.
            - Right Thumb is adducted tightly along RIGHT edge (`+item_w/2`, ~1.2 mm snug contact, zero outward splay!).
            """
            reset_rig_and_expressions(arm_obj, head_obj)
            apply_sit_table_pose(arm_obj, phase_rad=0.0)
            pbs = arm_obj.pose.bones

            for bname in ("LeftUpperArm", "LeftLowerArm"):
                wb = FP_PALM_CRADLE_WORLD_BASIS[bname]
                _orient_bone_world(arm_obj, bname, Vector(wb["dir"]), Vector(wb["dorsal"]))

            arm_basis = FP_GRIP_PRESETS[preset_key]["arm_world_basis"]
            for bname in ("RightUpperArm", "RightLowerArm", "RightHand"):
                wb = arm_basis[bname]
                _orient_bone_world(arm_obj, bname, Vector(wb["dir"]), Vector(wb["dorsal"]))

            finger_rots = FP_GRIP_PRESETS[preset_key]["bone_rotations_deg"]
            for fn in ("Index", "Middle", "Ring", "Little"):
                for ph in ("Proximal", "Intermediate"):
                    bn = f"Right{fn}{ph}"
                    rx, ry, rz = finger_rots[bn]
                    pbs[bn].rotation_euler = Euler((math.radians(rx), math.radians(ry), math.radians(rz)), "XYZ")

            # Temporarily move thumb slightly clear while measuring pure 4-finger/palm cradle frame
            pbs["RightThumbProximal"].rotation_euler = Euler((math.radians(-6.0), 0.0, math.radians(-18.0)), "XYZ")
            pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(thumb_distal_curl_deg), 0.0, 0.0), "XYZ")
            bpy.context.view_layer.update()

            hand_h = arm_obj.matrix_world @ pbs["RightHand"].head
            hand_t = arm_obj.matrix_world @ pbs["RightHand"].tail
            palm_mid = hand_h.lerp(hand_t, 0.68)

            # Build clean upright item basis perpendicular to player's gaze (`fp_eye_pos`) with gentle ergonomic tilt
            to_eye = (fp_eye_pos - palm_mid).normalized()
            up_ref = Vector((up_tilt_x, -0.34, 0.94)).normalized()
            ax_z = (to_eye - up_ref * (to_eye.dot(up_ref) * 0.88)).normalized()
            ax_y = (up_ref - ax_z * up_ref.dot(ax_z)).normalized()
            ax_x = ax_y.cross(ax_z).normalized()
            if ax_x.x > 0.0:
                ax_x = -ax_x
                ax_z = ax_x.cross(ax_y).normalized()

            # Compute left-edge fingertip anchor from Index, Middle, Ring tips so their rounded pads peek visibly on LEFT edge!
            ix_b = arm_obj.matrix_world @ pbs["RightIndexProximal"].head
            lt_b = arm_obj.matrix_world @ pbs["RightLittleProximal"].head
            ix_t = arm_obj.matrix_world @ pbs["RightIndexIntermediate"].tail
            md_t = arm_obj.matrix_world @ pbs["RightMiddleIntermediate"].tail
            rg_t = arm_obj.matrix_world @ pbs["RightRingIntermediate"].tail
            lt_t = arm_obj.matrix_world @ pbs["RightLittleIntermediate"].tail
            left_tips_mid = (ix_t + md_t + rg_t) / 3.0
            knuckle_mid = 0.5 * (ix_b + lt_b)

            # Place left border (`-item_w/2`) right inside the curled Index/Middle/Ring fingertips so rounded bulbs wrap edge!
            anchor_ref = knuckle_mid
            left_tip_x = min((p - anchor_ref).dot(ax_x) for p in (ix_t, md_t, rg_t))
            center_x = left_tip_x + item_w * 0.5 + x_shift_from_left_tips
            center_y = ((left_tips_mid - anchor_ref).dot(ax_y) + (lt_t - anchor_ref).dot(ax_y)) * 0.5 + y_shift_from_mid
            anchor_xy = anchor_ref + ax_x * center_x + ax_y * center_y

            # Measure palm/back-of-fingers surface under inner footprint (excluding outer curled fingertips & thumb)
            # so back of card/phone sits flush (`+0.8 mm`) on the open palm & curled finger shafts with 0 poke-through!
            deps_0 = bpy.context.evaluated_depsgraph_get()
            ev_0 = body_obj.evaluated_get(deps_0)
            me_0 = ev_0.to_mesh()
            mw_0 = ev_0.matrix_world

            tp_h0 = arm_obj.matrix_world @ pbs["RightThumbProximal"].head
            td_h0 = arm_obj.matrix_world @ pbs["RightThumbDistal"].head
            td_t0 = arm_obj.matrix_world @ pbs["RightThumbDistal"].tail

            def _dist_seg(pt: Vector, a: Vector, b: Vector) -> float:
                ab = b - a
                u = max(0.0, min(1.0, (pt - a).dot(ab) / max(1e-8, ab.length_squared)))
                return (pt - (a + ab * u)).length

            max_back_z = -1e9
            for v in me_0.vertices:
                wco = mw_0 @ v.co
                # Ignore thumb distal/proximal shaft during back-palm depth query (thumb will be tucked cleanly alongside +X!)
                if min(_dist_seg(wco, tp_h0, td_h0), _dist_seg(wco, td_h0, td_t0)) < 0.017:
                    continue
                rel = wco - anchor_xy
                xp, yp, zp = rel.dot(ax_x), rel.dot(ax_y), rel.dot(ax_z)
                if -item_w * 0.5 - 0.0004 <= xp <= item_w * 0.5 + 0.0004 and abs(yp) <= item_h * 0.5 + 0.0004 and abs(zp) < 0.06:
                    max_back_z = max(max_back_z, zp)
            ev_0.to_mesh_clear()

            if max_back_z < -0.5:
                max_back_z = 0.015
            item_center = anchor_xy + ax_z * (max_back_z + item_t * 0.5 + 0.00085)

            # Snug Right-Edge Thumb Optimizer: adduct RightThumbProximal (`rot_z` negative!) tightly alongside `+item_w/2`
            # so thumb runs upward along the right border/bezel (1-2 mm flush contact, ZERO outward splay, ZERO screen block!)
            best_score = 1e9
            best_th = (-8.0, -24.0, thumb_distal_curl_deg)
            best_gap_mm = 99.0

            def _eval_thumb(tx_d: float, tz_d: float, tdx_d: float) -> Tuple[int, int, float, float, float]:
                pbs["RightThumbProximal"].rotation_euler = Euler(
                    (math.radians(tx_d), 0.0, math.radians(tz_d)), "XYZ"
                )
                pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(tdx_d), 0.0, 0.0), "XYZ")
                bpy.context.view_layer.update()

                deps_t = bpy.context.evaluated_depsgraph_get()
                ev_t = body_obj.evaluated_get(deps_t)
                me_t = ev_t.to_mesh()
                mw_t = ev_t.matrix_world

                tp_h = arm_obj.matrix_world @ pbs["RightThumbProximal"].head
                td_h = arm_obj.matrix_world @ pbs["RightThumbDistal"].head
                td_t = arm_obj.matrix_world @ pbs["RightThumbDistal"].tail
                td_mid = td_h.lerp(td_t, 0.55)
                tip_y = (td_t - item_center).dot(ax_y)
                tip_z = (td_mid - item_center).dot(ax_z)

                clip_t = 0
                front_occl = 0
                min_right_gap = 1e9
                hx_p, hy_p, hz_p = item_w * 0.5 + 0.0005, item_h * 0.5 + 0.0005, item_t * 0.5 + 0.0005
                for vv in me_t.vertices:
                    wco = mw_t @ vv.co
                    if min(_dist_seg(wco, tp_h, td_h), _dist_seg(wco, td_h, td_t)) < 0.0195:
                        rc = wco - item_center
                        xv, yv, zv = rc.dot(ax_x), rc.dot(ax_y), rc.dot(ax_z)
                        if abs(xv) < hx_p and abs(yv) < hy_p and abs(zv) < hz_p:
                            clip_t += 1
                        # Penalize any thumb vertex covering the readable front face (`xv < item_w/2 - 1.5 mm` & `zv > 0`)
                        if abs(yv) < item_h * 0.5 and zv > 0.0 and xv < item_w * 0.5 - 0.0015:
                            front_occl += 1
                        # Measure closest lateral clearance of distal thumb shaft to the right edge (`+item_w/2`)
                        if _dist_seg(wco, td_h, td_t) < 0.0165 and abs(yv) <= item_h * 0.55:
                            min_right_gap = min(min_right_gap, xv - item_w * 0.5)
                ev_t.to_mesh_clear()
                return clip_t, front_occl, min_right_gap, tip_y, tip_z

            # Coarse grid across strictly adducted (`tz <= -6 deg`) thumb poses + gentle pitch/curl
            for tz_try in (-42.0, -36.0, -30.0, -24.0, -18.0, -12.0, -6.0):
                for tx_try in (-22.0, -14.0, -6.0, 2.0, 10.0, 18.0):
                    c_t, f_o, rg, ty, tz_val = _eval_thumb(tx_try, tz_try, thumb_distal_curl_deg)
                    # Target: 0 clip, 0 front occlusion, 1.0 mm right-edge hug, natural upper-right thumb height & plane!
                    sc = (
                        c_t * 100.0
                        + f_o * 18.0
                        + abs(rg - 0.0010) * 60.0
                        + (0.0 if rg >= 0.0004 else (0.0004 - rg) * 400.0)
                        + abs(ty - target_thumb_tip_y) * 6.0
                        + abs(tz_val - 0.004) * 14.0
                    )
                    if sc < best_score:
                        best_score = sc
                        best_th = (tx_try, tz_try, thumb_distal_curl_deg)
                        best_gap_mm = rg * 1000.0

            # Fine local refinement (+/- 6 deg in 2 deg steps) around best adducted thumb pose
            bx0, bz0, bdx0 = best_th
            for dz in (-6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0):
                for dx in (-6.0, -3.0, 0.0, 3.0, 6.0):
                    for ddx in (-4.0, 0.0, 4.0):
                        tx_c, tz_c, tdx_c = bx0 + dx, min(-4.0, bz0 + dz), bdx0 + ddx
                        c_t, f_o, rg, ty, tz_val = _eval_thumb(tx_c, tz_c, tdx_c)
                        sc = (
                            c_t * 100.0
                            + f_o * 18.0
                            + abs(rg - 0.0010) * 60.0
                            + (0.0 if rg >= 0.0004 else (0.0004 - rg) * 400.0)
                            + abs(ty - target_thumb_tip_y) * 6.0
                            + abs(tz_val - 0.004) * 14.0
                        )
                        if sc < best_score:
                            best_score = sc
                            best_th = (tx_c, tz_c, tdx_c)
                            best_gap_mm = rg * 1000.0

            # Apply winning snugly-tucked thumb pose!
            pbs["RightThumbProximal"].rotation_euler = Euler(
                (math.radians(best_th[0]), 0.0, math.radians(best_th[1])), "XYZ"
            )
            pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(best_th[2]), 0.0, 0.0), "XYZ")
            bpy.context.view_layer.update()

            # Final unfiltered safety guard across ALL `Char_Body` vertices: if any vertex still touches < 0.25 mm,
            # lift item by tiny +0.4 mm steps along `+ax_z` until strictly 0 clipping vertices!
            clip_all = _count_obb_clipping(body_obj, item_center, ax_x, ax_y, ax_z, item_w, item_h, item_t)
            for _ in range(12):
                if clip_all == 0:
                    break
                item_center = item_center + ax_z * 0.00045
                clip_all = _count_obb_clipping(body_obj, item_center, ax_x, ax_y, ax_z, item_w, item_h, item_t)

            cuff_clip = _count_obb_clipping(hoodie_body_obj, item_center, ax_x, ax_y, ax_z, item_w, item_h, item_t)

            item_rot_mat = Matrix((ax_x, ax_y, ax_z)).transposed().to_4x4()
            item_rot_mat.translation = item_center
            socket_info = compute_hand_local_socket(arm_obj, item_rot_mat, "RightHand")
            bone_rots_deg = extract_right_arm_rotations_deg(arm_obj)

            audit = {
                "preset": preset_key,
                "clip_verts": int(clip_all),
                "cuff_clip_verts": int(cuff_clip),
                "thumb_rot_deg": (round(best_th[0], 2), round(best_th[1], 2), round(best_th[2], 2)),
                "thumb_right_edge_gap_mm": round(best_gap_mm, 2),
                "bone_rotations_deg": bone_rots_deg,
                "socket_in_hand": socket_info,
            }
            return item_center, ax_x, ax_y, ax_z, audit

        for ho in local_head_parts:
            ho.hide_render = True

        # =====================================================================
        # SHOT A: `fp_card_16x9` (1280x720) + `fp_card_palm_side` (800x800) – `fp_ref_card.jpg` Palm-Cradle!
        # =====================================================================
        card_w, card_h, card_t = 0.063, 0.088, 0.0012
        card_center, card_x_ax, card_y_ax, card_z_front, card_audit = _solve_palm_cradle_pose(
            preset_key="palm_cradle_card",
            item_w=card_w,
            item_h=card_h,
            item_t=card_t,
            up_tilt_x=0.07,
            y_shift_from_mid=0.011,
            x_shift_from_left_tips=0.0105,
            target_thumb_tip_y=0.026,
            thumb_distal_curl_deg=-12.0,
        )
        print("FP_PALM_CRADLE_CARD_AUDIT:", card_audit)

        img_card = _create_cabo_card_12_image()
        temp_imgs.append(img_card)
        mat_card_border = _make_pbr_mat("Temp_Mat_CardBorder", (0.96, 0.95, 0.91), roughness=0.42, spec_ior=0.45)
        mat_card_face = _make_textured_card_or_screen_mat("Temp_Mat_CardFace12", img_card, roughness=0.38, emission_strength=0.06)
        temp_mats.extend([mat_card_border, mat_card_face])

        me_card = _build_rounded_rect_prop_mesh("Temp_FP_CaboCard12_Mesh", card_w, card_h, card_t, corner_r=0.0045)
        me_card.materials.append(mat_card_border)
        me_card.materials.append(mat_card_face)
        temp_meshes.append(me_card)

        obj_card = bpy.data.objects.new("Temp_FP_CaboCard12", me_card)
        scene.collection.objects.link(obj_card)
        temp_objs.append(obj_card)
        rot_card = Matrix((card_x_ax, card_y_ax, card_z_front)).transposed().to_4x4()
        rot_card.translation = card_center
        obj_card.matrix_world = rot_card
        bpy.context.view_layer.update()

        # Render 1: `fp_card_16x9.png` (`1280x720`, FOV ~65.5 deg)
        scene.render.resolution_x = 1280
        scene.render.resolution_y = 720
        cam_obj.location = fp_eye_pos
        cam_obj.data.lens = fp_lens_mm
        _aim_object_at(cam_obj, fp_look_tgt)
        out_fp_card = os.path.join(renders_dir, f"{prefix}_fp_card_16x9.png")
        scene.render.filepath = out_fp_card
        bpy.ops.render.render(write_still=True)
        outputs["fp_card_16x9"] = out_fp_card

        # Render 1b: `fp_card_palm_side.png` (`800x800` oblique/side proof of 0% clipping of card in palm & fingers!)
        scene.render.resolution_x = 800
        scene.render.resolution_y = 800
        side_tgt = card_center - card_y_ax * 0.004
        cam_side_pos = side_tgt + (-card_x_ax * 0.78 + card_y_ax * 0.34 + card_z_front * 0.52).normalized() * 0.34
        cam_obj.location = cam_side_pos
        cam_obj.data.lens = 75.0
        _aim_object_at(cam_obj, side_tgt)
        out_fp_side = os.path.join(renders_dir, f"{prefix}_fp_card_palm_side.png")
        scene.render.filepath = out_fp_side
        bpy.ops.render.render(write_still=True)
        outputs["fp_card_palm_side"] = out_fp_side
        outputs["fp_card_side_check"] = out_fp_side

        obj_card.hide_render = True

        # =====================================================================
        # SHOT B: `fp_phone_16x9.png` (1280x720) – `0fp_ref_phone.jpg` Palm-Cradle!
        # =====================================================================
        phone_w, phone_h, phone_t = 0.074, 0.152, 0.009
        phone_center, phone_x_ax, phone_y_ax, phone_z_front, phone_audit = _solve_palm_cradle_pose(
            preset_key="palm_cradle_phone",
            item_w=phone_w,
            item_h=phone_h,
            item_t=phone_t,
            up_tilt_x=0.06,
            y_shift_from_mid=0.022,
            x_shift_from_left_tips=0.0095,
            target_thumb_tip_y=0.020,
            thumb_distal_curl_deg=-14.0,
        )
        print("FP_PALM_CRADLE_PHONE_AUDIT:", phone_audit)

        img_phone = _create_smartphone_ui_image()
        temp_imgs.append(img_phone)
        mat_phone_body = _make_pbr_mat("Temp_Mat_PhoneBody", (0.10, 0.11, 0.13), roughness=0.32, spec_ior=0.48)
        mat_phone_screen = _make_textured_card_or_screen_mat(
            "Temp_Mat_PhoneScreen", img_phone, roughness=0.22, emission_strength=0.26
        )
        temp_mats.extend([mat_phone_body, mat_phone_screen])

        me_phone = _build_rounded_rect_prop_mesh(
            "Temp_FP_Smartphone_Mesh", phone_w, phone_h, phone_t, corner_r=0.010, front_inset=0.0038
        )
        me_phone.materials.append(mat_phone_body)
        me_phone.materials.append(mat_phone_screen)
        temp_meshes.append(me_phone)

        obj_phone = bpy.data.objects.new("Temp_FP_Smartphone", me_phone)
        scene.collection.objects.link(obj_phone)
        temp_objs.append(obj_phone)
        rot_phone = Matrix((phone_x_ax, phone_y_ax, phone_z_front)).transposed().to_4x4()
        rot_phone.translation = phone_center
        obj_phone.matrix_world = rot_phone
        bpy.context.view_layer.update()

        scene.render.resolution_x = 1280
        scene.render.resolution_y = 720
        cam_obj.location = fp_eye_pos
        cam_obj.data.lens = fp_lens_mm
        _aim_object_at(cam_obj, fp_look_tgt)
        out_fp_phone = os.path.join(renders_dir, f"{prefix}_fp_phone_16x9.png")
        scene.render.filepath = out_fp_phone
        bpy.ops.render.render(write_still=True)
        outputs["fp_phone_16x9"] = out_fp_phone
        outputs["fp_audits"] = {"card": card_audit, "phone": phone_audit}

    finally:
        if fp_arm_mask is not None and fp_arm_mask.name in body_obj.modifiers:
            body_obj.modifiers.remove(fp_arm_mask)
        if fp_arm_vg is not None and fp_arm_vg.name in body_obj.vertex_groups:
            body_obj.vertex_groups.remove(fp_arm_vg)
        for mod_ref, lv_v, lv_r in prev_subd:
            mod_ref.levels = lv_v
            mod_ref.render_levels = lv_r
        for obj_ref, prev_hr in prev_hide_render:
            obj_ref.hide_render = prev_hr
        for to in temp_objs:
            bpy.data.objects.remove(to, do_unlink=True)
        for tm in temp_meshes:
            if tm.users == 0:
                bpy.data.meshes.remove(tm)
        for tl in temp_lights:
            if tl.users == 0:
                bpy.data.lights.remove(tl)
        for tmat in temp_mats:
            if tmat.users == 0:
                bpy.data.materials.remove(tmat)
        for timg in temp_imgs:
            if timg.users == 0:
                bpy.data.images.remove(timg)

        scene.render.resolution_x, scene.render.resolution_y = prev_res
        cam_obj.location = prev_cam_loc
        cam_obj.rotation_euler = prev_cam_rot
        cam_obj.data.lens = prev_cam_lens
        cam_obj.data.clip_start = prev_clip_start
        reset_rig_and_expressions(arm_obj, head_obj)

    return outputs
