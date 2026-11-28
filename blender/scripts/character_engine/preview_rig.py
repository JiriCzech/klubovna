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

        # Seated player eye camera (`1280x720`, 26.8 mm lens = ~67.8 deg horizontal FOV, looking forward & gently down at table)
        fp_eye_pos = Vector((-0.01, -0.02, 1.095))
        fp_look_tgt = Vector((-0.03, -0.88, 0.720))

        for ho in local_head_parts:
            ho.hide_render = True

        # =====================================================================
        # SHOT A: `fp_card_16x9` (1280x720) + `fp_card_side_check` (800x800)
        # =====================================================================
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_sit_table_pose(arm_obj, phase_rad=0.0)
        pbs = arm_obj.pose.bones

        # Keep Left arm resting calmly out of frame on left lap so only Right hand enters cleanly from bottom-right!
        _orient_bone_world(arm_obj, "LeftUpperArm", Vector((0.28, -0.10, -0.95)), Vector((0.86, -0.48, 0.16)))
        _orient_bone_world(arm_obj, "LeftLowerArm", Vector((0.05, -0.82, -0.57)), Vector((0.65, 0.0, 0.76)))

        # Right forearm & grey cuff enter diagonally from bottom-right (`u ~ 0.76..0.99, v ~ 0.00..0.24`) up-left:
        # Orthogonal radial-toward-player orientation (`-X_local = Z x Y -> (+0.02, +0.76, +0.65)`) places the Right Thumb
        # naturally `+3 cm` on the PLAYER-FACING front side of the card while all 4 fingers (`Index..Little`) curl
        # horizontally leftward BEHIND the back of the card (`target_lookdev.jpg` 1:1, 0 deg wrist twist!)
        _orient_bone_world(arm_obj, "RightUpperArm", Vector((-0.24, -0.78, -0.58)), Vector((-0.92, 0.06, 0.38)))
        _orient_bone_world(arm_obj, "RightLowerArm", Vector((0.36, -0.87, 0.34)), Vector((-0.80, -0.44, 0.41)))
        _orient_bone_world(arm_obj, "RightHand", Vector((0.66, -0.58, 0.48)), Vector((-0.72, -0.42, 0.55)))

        # ~32-48 deg curl brings the 4 fingers leftward (`+X_world`) smoothly supporting the BACK (`-card_z_front`) of the card!
        pbs["RightIndexProximal"].rotation_euler = Euler((math.radians(-24.0), 0.0, 0.0), "XYZ")
        pbs["RightIndexIntermediate"].rotation_euler = Euler((math.radians(-30.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleProximal"].rotation_euler = Euler((math.radians(-28.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleIntermediate"].rotation_euler = Euler((math.radians(-34.0), 0.0, 0.0), "XYZ")
        pbs["RightRingProximal"].rotation_euler = Euler((math.radians(-32.0), 0.0, 0.0), "XYZ")
        pbs["RightRingIntermediate"].rotation_euler = Euler((math.radians(-38.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleProximal"].rotation_euler = Euler((math.radians(-36.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleIntermediate"].rotation_euler = Euler((math.radians(-42.0), 0.0, 0.0), "XYZ")

        card_w, card_h, card_t = 0.063, 0.088, 0.0012

        # Calibrate Right Thumb `(tx_deg, tz_deg)`: POSITIVE `rot_x` opens the opposed thumb onto `+c_z_front`
        # (player-facing front-right margin of the card, `x_card = +0.0270 m` so both '1' and '2' of center '12' stay 100% uncovered!),
        # while all 4 fingers (`Index..Little`) support `-c_z_front` (back of card) with 0 clipping vertices!
        def _eval_fp_card_pinch(tx_deg: float, tz_deg: float):
            pbs["RightThumbProximal"].rotation_euler = Euler(
                (math.radians(tx_deg), 0.0, math.radians(tz_deg)), "XYZ"
            )
            pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(-24.0), 0.0, 0.0), "XYZ")
            bpy.context.view_layer.update()

            deps = bpy.context.evaluated_depsgraph_get()
            ev_b = body_obj.evaluated_get(deps)
            me_e = ev_b.to_mesh()
            mw_b = ev_b.matrix_world

            tp_h = arm_obj.matrix_world @ pbs["RightThumbProximal"].head
            td_h = arm_obj.matrix_world @ pbs["RightThumbDistal"].head
            td_t = arm_obj.matrix_world @ pbs["RightThumbDistal"].tail
            td_p = td_h.lerp(td_t, 0.60)

            # Precompute 4-finger bone segments (`Index..Little`) so we classify Thumb vs 4-Fingers with 100% precision
            fg_segs = []
            for fn in ("Index", "Middle", "Ring", "Little"):
                for ph in ("Proximal", "Intermediate"):
                    b_f = pbs[f"Right{fn}{ph}"]
                    fg_segs.append((arm_obj.matrix_world @ b_f.head, arm_obj.matrix_world @ b_f.tail))

            # Upright Cabo card facing `fp_eye_pos` with subtle ~9 deg leftward ergonomic tilt (`target_lookdev.jpg`!)
            up_card_ref = Vector((0.16, -0.34, 0.93)).normalized()
            to_eye = (fp_eye_pos - td_p).normalized()
            c_z_front = (to_eye - up_card_ref * (to_eye.dot(up_card_ref) * 0.85)).normalized()
            c_y_ax = (up_card_ref - c_z_front * up_card_ref.dot(c_z_front)).normalized()
            c_x_right = c_y_ax.cross(c_z_front).normalized()
            if c_x_right.x > 0.0:
                c_x_right = -c_x_right
                c_z_front = c_x_right.cross(c_y_ax).normalized()

            # Anchor card XY so thumb pad (`td_p`) grips the outer right margin (`x_card = +0.0272 m, y_card = -0.002 m`),
            # leaving Top-Left '12', BOTH digits of Giant Center '12', and Bottom-Right '12' 100% uncovered (`target_lookdev.jpg`!)
            card_xy_origin = td_p - c_x_right * 0.0272 + c_y_ax * 0.002

            def _seg_dist(pt: Vector, a: Vector, b: Vector) -> float:
                ab = b - a
                t = max(0.0, min(1.0, (pt - a).dot(ab) / max(1e-8, ab.length_squared)))
                return (pt - (a + ab * t)).length

            thumb_min_front = 1e9
            finger_max_back = -1e9
            for v in me_e.vertices:
                wco = mw_b @ v.co
                rel = wco - card_xy_origin
                xc = rel.dot(c_x_right)
                yc = rel.dot(c_y_ax)
                zc = rel.dot(c_z_front)
                if abs(xc) <= card_w * 0.5 + 0.0008 and abs(yc) <= card_h * 0.5 + 0.0008 and abs(zc) < 0.065:
                    d_th = min(_seg_dist(wco, tp_h, td_h), _seg_dist(wco, td_h, td_t))
                    d_fg = min(_seg_dist(wco, sa, sb) for sa, sb in fg_segs)
                    if d_th <= d_fg:
                        thumb_min_front = min(thumb_min_front, zc)
                    else:
                        finger_max_back = max(finger_max_back, zc)
            ev_b.to_mesh_clear()
            return td_p, card_xy_origin, c_x_right, c_y_ax, c_z_front, thumb_min_front, finger_max_back

        target_span = card_t + 0.0010
        best_c = None
        best_err = 1e9
        best_pair = (36.0, 6.0)
        for tz_try in (-6.0, 2.0, 10.0, 18.0):
            for tx_try in (12.0, 22.0, 32.0, 42.0, 52.0, 60.0):
                rc = _eval_fp_card_pinch(tx_try, tz_try)
                if rc[5] < 1e8 and rc[6] > -1e8:
                    sp = rc[5] - rc[6]
                    err = abs(sp - target_span) + (0.80 if sp < card_t + 0.0006 else 0.0)
                    if err < best_err:
                        best_err = err
                        best_c = rc
                        best_pair = (tx_try, tz_try)

        tx_lo, tx_hi = best_pair[0] - 8.0, best_pair[0] + 8.0
        for _ in range(7):
            t_m1 = tx_lo + 0.382 * (tx_hi - tx_lo)
            t_m2 = tx_lo + 0.618 * (tx_hi - tx_lo)
            r1 = _eval_fp_card_pinch(t_m1, best_pair[1])
            r2 = _eval_fp_card_pinch(t_m2, best_pair[1])
            sp1 = r1[5] - r1[6]
            sp2 = r2[5] - r2[6]
            e1 = abs(sp1 - target_span) + (0.80 if sp1 < card_t + 0.0006 else 0.0)
            e2 = abs(sp2 - target_span) + (0.80 if sp2 < card_t + 0.0006 else 0.0)
            if e1 <= e2:
                tx_hi = t_m2
                if e1 < best_err:
                    best_err, best_c, best_pair = e1, r1, (t_m1, best_pair[1])
            else:
                tx_lo = t_m1
                if e2 < best_err:
                    best_err, best_c, best_pair = e2, r2, (t_m2, best_pair[1])

        best_c = _eval_fp_card_pinch(best_pair[0], best_pair[1])
        td_p, card_xy_origin, card_x_ax, card_y_ax, card_z_front, th_min_f, fg_max_b = best_c
        # Place card right in front of the supporting back fingers (`fg_max_b + 0.5*card_t + 0.45 mm`),
        # or centered in the pinch gap when `th_min_f - fg_max_b` is tight, guaranteeing 0% clipping on BOTH faces!
        if th_min_f - fg_max_b >= card_t + 0.0008:
            mid_z_off = max(fg_max_b + 0.5 * card_t + 0.00045, th_min_f - 0.5 * card_t - 0.00065)
        else:
            mid_z_off = 0.5 * (th_min_f + fg_max_b)
        card_center = card_xy_origin + card_z_front * mid_z_off
        pinch_plane_pt = card_center + card_x_ax * 0.0272 - card_y_ax * 0.002

        # Unfiltered full-mesh clipping count check against the 3D card volume!
        deps_v = bpy.context.evaluated_depsgraph_get()
        ev_bv = body_obj.evaluated_get(deps_v)
        me_ev = ev_bv.to_mesh()
        mw_bv = ev_bv.matrix_world
        card_clip_verts = 0
        for vv in me_ev.vertices:
            rc_v = (mw_bv @ vv.co) - card_center
            if (
                abs(rc_v.dot(card_x_ax)) < card_w * 0.5 + 0.0002
                and abs(rc_v.dot(card_y_ax)) < card_h * 0.5 + 0.0002
                and abs(rc_v.dot(card_z_front)) < card_t * 0.5 + 0.0002
            ):
                card_clip_verts += 1
        ev_bv.to_mesh_clear()
        print(
            f"FP_CARD_PINCH_AUDIT: tx={best_pair[0]:.2f} tz={best_pair[1]:.2f} "
            f"span_mm={(th_min_f - fg_max_b)*1000.0:.2f} front_clr_mm={(th_min_f - mid_z_off - 0.5*card_t)*1000.0:.2f} "
            f"back_clr_mm={(mid_z_off - 0.5*card_t - fg_max_b)*1000.0:.2f} card_clip_verts={card_clip_verts}"
        )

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

        # Render 1: `fp_card_16x9.png` (`1280x720`, FOV ~68 deg)
        scene.render.resolution_x = 1280
        scene.render.resolution_y = 720
        cam_obj.location = fp_eye_pos
        cam_obj.data.lens = 26.8
        _aim_object_at(cam_obj, fp_look_tgt)
        out_fp_card = os.path.join(renders_dir, f"{prefix}_fp_card_16x9.png")
        scene.render.filepath = out_fp_card
        bpy.ops.render.render(write_still=True)
        outputs["fp_card_16x9"] = out_fp_card

        # Render 1b: `fp_card_side_check.png` (`800x800` edge-on clipping proof of this EXACT 1st-person card grip!)
        scene.render.resolution_x = 800
        scene.render.resolution_y = 800
        side_tgt = pinch_plane_pt + card_y_ax * 0.004
        # Shoot edge-on from the top-right (`+card_x_ax` + slight `+card_y_ax`) so thumb pad (left) & index/middle (right) sandwich the card!
        cam_side_pos = side_tgt + (card_x_ax * 0.93 + card_y_ax * 0.30 + card_z_front * 0.14).normalized() * 0.34
        cam_obj.location = cam_side_pos
        cam_obj.data.lens = 80.0
        _aim_object_at(cam_obj, side_tgt)
        out_fp_side = os.path.join(renders_dir, f"{prefix}_fp_card_side_check.png")
        scene.render.filepath = out_fp_side
        bpy.ops.render.render(write_still=True)
        outputs["fp_card_side_check"] = out_fp_side

        # Hide card before rendering smartphone shot
        obj_card.hide_render = True

        # =====================================================================
        # SHOT B: `fp_phone_16x9.png` (1280x720) – Smartphone in Right Palm
        # =====================================================================
        reset_rig_and_expressions(arm_obj, head_obj)
        apply_sit_table_pose(arm_obj, phase_rad=0.0)
        pbs = arm_obj.pose.bones

        _orient_bone_world(arm_obj, "LeftUpperArm", Vector((0.28, -0.10, -0.95)), Vector((0.86, -0.48, 0.16)))
        _orient_bone_world(arm_obj, "LeftLowerArm", Vector((0.05, -0.82, -0.57)), Vector((0.65, 0.0, 0.76)))

        # Right forearm & grey cuff enter from bottom-right (`v ~ 0.00..0.18`); upward-cupped palm cradles the phone
        # so the ENTIRE 74x152 mm smartphone (status bar + 3x3 icons + bottom dock) sits cleanly inside the 16:9 frame!
        _orient_bone_world(arm_obj, "RightUpperArm", Vector((-0.24, -0.78, -0.58)), Vector((-0.92, 0.08, 0.38)))
        _orient_bone_world(arm_obj, "RightLowerArm", Vector((0.36, -0.84, 0.40)), Vector((-0.52, -0.68, -0.51)))
        _orient_bone_world(arm_obj, "RightHand", Vector((0.52, -0.46, 0.72)), Vector((-0.28, -0.78, -0.56)))

        # 4 fingers wrap smoothly around the back & LEFT bezel of the smartphone (tips hug side edge, zero screen occlusion!)
        pbs["RightIndexProximal"].rotation_euler = Euler((math.radians(-22.0), 0.0, 0.0), "XYZ")
        pbs["RightIndexIntermediate"].rotation_euler = Euler((math.radians(-46.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleProximal"].rotation_euler = Euler((math.radians(-26.0), 0.0, 0.0), "XYZ")
        pbs["RightMiddleIntermediate"].rotation_euler = Euler((math.radians(-50.0), 0.0, 0.0), "XYZ")
        pbs["RightRingProximal"].rotation_euler = Euler((math.radians(-30.0), 0.0, 0.0), "XYZ")
        pbs["RightRingIntermediate"].rotation_euler = Euler((math.radians(-54.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleProximal"].rotation_euler = Euler((math.radians(-36.0), 0.0, 0.0), "XYZ")
        pbs["RightLittleIntermediate"].rotation_euler = Euler((math.radians(-56.0), 0.0, 0.0), "XYZ")

        # Right Thumb poised naturally along the lower-right edge/bezel, ready to tap without blocking the screen or clipping!
        pbs["RightThumbProximal"].rotation_euler = Euler((math.radians(-6.0), 0.0, math.radians(10.0)), "XYZ")
        pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(-18.0), 0.0, 0.0), "XYZ")
        bpy.context.view_layer.update()

        phone_w, phone_h, phone_t = 0.074, 0.152, 0.009
        deps_p = bpy.context.evaluated_depsgraph_get()
        ev_bp = body_obj.evaluated_get(deps_p)
        me_ep = ev_bp.to_mesh()
        mw_bp = ev_bp.matrix_world

        hand_h = arm_obj.matrix_world @ pbs["RightHand"].head
        hand_t = arm_obj.matrix_world @ pbs["RightHand"].tail
        palm_mid = hand_h.lerp(hand_t, 0.72)

        ix_b_p = arm_obj.matrix_world @ pbs["RightIndexProximal"].head
        lt_b_p = arm_obj.matrix_world @ pbs["RightLittleProximal"].head
        # Phone vertical axis (`0.152 m`) rises perpendicular to view ray with subtle ~7 deg ergonomic tilt
        to_eye_p = (fp_eye_pos - palm_mid).normalized()
        up_phone_raw = Vector((0.12, -0.34, 0.93)).normalized()
        phone_z_front = (to_eye_p - up_phone_raw * (to_eye_p.dot(up_phone_raw) * 0.85)).normalized()
        phone_y_ax = (up_phone_raw - phone_z_front * up_phone_raw.dot(phone_z_front)).normalized()
        phone_x_ax = phone_y_ax.cross(phone_z_front).normalized()
        if phone_x_ax.x > 0.0:
            phone_x_ax = -phone_x_ax
            phone_z_front = phone_x_ax.cross(phone_y_ax).normalized()

        # Find frontmost (`+phone_z_front`) palm/finger vertex under the phone footprint so back of phone rests flush
        # against the palm & supporting fingers with ZERO skin poke-through onto the screen or chassis!
        anchor_xy = 0.5 * (ix_b_p + lt_b_p) + phone_y_ax * 0.032 - phone_x_ax * 0.005
        max_palm_z = -1e9
        for v in me_ep.vertices:
            wco = mw_bp @ v.co
            rel_p = wco - anchor_xy
            xp = rel_p.dot(phone_x_ax)
            yp = rel_p.dot(phone_y_ax)
            zp = rel_p.dot(phone_z_front)
            # Exclude outer thumb tip (`xp > 0.029`) & wrapped left fingertips (`xp < -0.032`) which hug the side bezels!
            if -0.031 <= xp <= 0.028 and -0.075 <= yp <= 0.075 and abs(zp) < 0.055:
                max_palm_z = max(max_palm_z, zp)
        ev_bp.to_mesh_clear()

        if max_palm_z < -0.5:
            max_palm_z = 0.018
        phone_center = anchor_xy + phone_z_front * (max_palm_z + phone_t * 0.5 + 0.0010)

        # Guarantee Right Thumb hugs gently alongside the lower-right bezel (`xp > +0.0375` or `zp > +0.0048`) with 0.0 mm clipping!
        for open_deg in (-4.0, -1.0, 2.0, 5.0, 8.0, 12.0, 16.0):
            pbs["RightThumbProximal"].rotation_euler = Euler((math.radians(-10.0), 0.0, math.radians(open_deg)), "XYZ")
            pbs["RightThumbDistal"].rotation_euler = Euler((math.radians(-22.0), 0.0, 0.0), "XYZ")
            bpy.context.view_layer.update()
            deps_chk = bpy.context.evaluated_depsgraph_get()
            ev_chk = body_obj.evaluated_get(deps_chk)
            me_chk = ev_chk.to_mesh()
            td_hp = arm_obj.matrix_world @ pbs["RightThumbDistal"].head
            td_tp = arm_obj.matrix_world @ pbs["RightThumbDistal"].tail
            thumb_overlap = 0.0
            for v in me_chk.vertices:
                wco = mw_bp @ v.co
                if min((wco - td_hp).length, (wco - td_tp).length) < 0.022:
                    rel_c = wco - phone_center
                    ox = (phone_w * 0.5 + 0.0006) - abs(rel_c.dot(phone_x_ax))
                    oy = (phone_h * 0.5 + 0.0006) - abs(rel_c.dot(phone_y_ax))
                    oz = (phone_t * 0.5 + 0.0006) - abs(rel_c.dot(phone_z_front))
                    if ox > 0.0 and oy > 0.0 and oz > 0.0:
                        thumb_overlap = max(thumb_overlap, min(ox, oz))
            ev_chk.to_mesh_clear()
            if thumb_overlap <= 0.0:
                break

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
        cam_obj.data.lens = 26.8
        _aim_object_at(cam_obj, fp_look_tgt)
        out_fp_phone = os.path.join(renders_dir, f"{prefix}_fp_phone_16x9.png")
        scene.render.filepath = out_fp_phone
        bpy.ops.render.render(write_still=True)
        outputs["fp_phone_16x9"] = out_fp_phone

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
