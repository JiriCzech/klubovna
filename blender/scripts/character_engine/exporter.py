"""Non-destructive `.glb` Export Pipeline & Binary glTF Header Auditor (`exporter.py`).

Duplicates character + wardrobe onto a temporary export collection (leaving `.blend` untouched):
  - Applies SubD level 2 on Head/Facial features (preserving all Mouth_* Shape Keys!).
  - Applies automatic hidden-skin mask + SubD level 1 on Body & Wardrobe for 0% joint clipping & crisp FPS.
  - Enforces <= 4 normalized bone influences and exports `godot/assets/characters/hero_grey_hoodie.glb`.
"""

import json
import math
import os
import struct
from typing import Any, Dict, List, Optional, Set, Tuple
import bpy
import bmesh
from mathutils import Vector

from .config import CharacterSpec, OutfitSpec
from .rig import _enforce_max_4_influences, _select_only
from .animations import reset_rig_and_expressions
from .wardrobe.catalog import ARM_MID_FROM_S, BODY_REGIONS, HIPS_TOP_Z, LEG_MID_BELOW_Z, region_u


# Meshes baked at SubD level 2 in `.glb`:
# Includes `Char_Body` (which after hidden-skin culling contains ONLY exposed neck & 5-fingered hands!)
# so close-up 1st-person hands (~30 cm from camera) have velvety-smooth 16-sided finger silhouettes in Godot 4!
FACE_SUBD_L2_NAMES: Set[str] = {
    "Char_Body",
    "Char_Head",
    "Char_Nose",
    "Char_Ear_L",
    "Char_Ear_R",
    "Char_Eye_L",
    "Char_Eye_R",
    "Char_Eyelid_Upper_L",
    "Char_Eyelid_Lower_L",
    "Char_Eyelid_Upper_R",
    "Char_Eyelid_Lower_R",
    "Char_Eyebrow_L",
    "Char_Eyebrow_R",
}


# Head meshes a character shows only by choice (Godot's `CharacterAppearance.lashes` and `age`): the part export
# keeps them in the head file, the baked export (one fixed look, the default one) leaves them out.
OPTIONAL_HEAD_NAMES: Set[str] = {"Char_Lashes_L", "Char_Lashes_R", "Char_Wrinkles_1", "Char_Wrinkles_2", "Char_Wrinkles_3"}


EXPOSED_FACE_ATTR = "klub_exposed"
REGION_FACE_ATTR = "klub_region"
REGION_UV_NAME = "KlubRegion"

# Dominant deform bone of a covered body face -> skin region (first match wins).
_REGION_BY_BONE: Tuple[Tuple[str, str], ...] = (
    ("UpperArm", "arm_upper"),
    ("LowerArm", "arm_lower"), ("Hand", "arm_lower"), ("Thumb", "arm_lower"), ("Index", "arm_lower"),
    ("Middle", "arm_lower"), ("Ring", "arm_lower"), ("Little", "arm_lower"),
    ("UpperLeg", "leg_upper"),
    ("LowerLeg", "leg_lower"),
    ("Foot", "foot"), ("Toes", "foot"),
)


def mark_body_regions(body_obj: bpy.types.Object, spec: CharacterSpec) -> Dict[str, int]:
    """Give every `Char_Body` face a skin region id (`BODY_REGIONS`) in CANONICAL space, for the part export.

    The runtime skin shader hides whole regions under the garments that cover them, instead of the exporter
    deleting the covered faces. Neck and hands are exactly the faces the baked export keeps, so a character
    assembled with the default outfit shows the same skin as the baked hero. The covered rest is split by
    the dominant deform bone of each face. Must run after the rig (weights) and before `morph.apply_morph`.
    """
    mesh = body_obj.data
    always_visible = _exposed_predicate(spec, OutfitSpec())
    group_region: Dict[int, int] = {}
    for vg in body_obj.vertex_groups:
        for needle, region in _REGION_BY_BONE:
            if needle in vg.name:
                group_region[vg.index] = BODY_REGIONS.index(region)
                break
    torso, hips = BODY_REGIONS.index("torso"), BODY_REGIONS.index("hips")
    arm_upper, arm_mid = BODY_REGIONS.index("arm_upper"), BODY_REGIONS.index("arm_mid")
    leg_upper, leg_mid = BODY_REGIONS.index("leg_upper"), BODY_REGIONS.index("leg_mid")
    ang_rad = math.radians(spec.arm_angle_deg)
    shoulder = Vector((spec.shoulder_half_width - 0.010, 0.006, spec.shoulder_z - 0.020))
    arm_dir = Vector((math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
    neck, hand = BODY_REGIONS.index("neck"), BODY_REGIONS.index("hand")

    bm = bmesh.new()
    bm.from_mesh(mesh)
    centers = [f.calc_center_median() for f in bm.faces]
    bm.free()
    regions: List[int] = []
    for poly, center in zip(mesh.polygons, centers):
        if always_visible(center):
            regions.append(neck if (center.z >= 1.165 and math.hypot(center.x, center.y) < 0.125) else hand)
            continue
        score: Dict[int, float] = {}
        for vi in poly.vertices:
            for g in mesh.vertices[vi].groups:
                region = group_region.get(g.group, torso)
                score[region] = score.get(region, 0.0) + g.weight
        region = max(score, key=score.get) if score else torso
        if region == torso and center.z < HIPS_TOP_Z:
            region = hips
        elif region == arm_upper:
            # Mirror the right arm onto the left one: both share the same distance along the arm.
            if (Vector((abs(center.x), center.y, center.z)) - shoulder).dot(arm_dir) >= ARM_MID_FROM_S:
                region = arm_mid
        elif region == leg_upper and center.z < LEG_MID_BELOW_Z:
            region = leg_mid
        regions.append(region)

    attr = mesh.attributes.get(REGION_FACE_ATTR)
    if attr is not None:
        mesh.attributes.remove(attr)
    attr = mesh.attributes.new(name=REGION_FACE_ATTR, type="INT", domain="FACE")
    attr.data.foreach_set("value", regions)
    return {name: regions.count(i) for i, name in enumerate(BODY_REGIONS)}


def _write_region_uv(body_copy: bpy.types.Object) -> None:
    """Turn the region face attribute into the second UV channel: every corner of a face gets u = region_u(id).

    A UV channel survives the SubD bake and the glTF export untouched (no colour space, no quantisation to
    8 bits), and faces of one region stay one UV point, so the subdivided faces keep the id of their parent.
    """
    mesh = body_copy.data
    stored = mesh.attributes.get(REGION_FACE_ATTR)
    if stored is None:
        raise ValueError("Char_Body has no skin regions: call mark_body_regions() before the proportion morph")
    regions = [0] * len(mesh.polygons)
    stored.data.foreach_get("value", regions)
    mesh.attributes.remove(stored)
    layer = mesh.uv_layers.new(name=REGION_UV_NAME, do_init=False)
    uvs = [0.0] * (len(mesh.loops) * 2)
    for poly in mesh.polygons:
        u = region_u(regions[poly.index])
        for li in poly.loop_indices:
            uvs[li * 2] = u
            uvs[li * 2 + 1] = 0.5
    layer.data.foreach_set("uv", uvs)
    mesh.uv_layers.active_index = 0
    mesh.uv_layers[0].active_render = True


def mark_exposed_body_faces(
    body_obj: bpy.types.Object,
    spec: CharacterSpec,
    outfit_spec: OutfitSpec,
) -> int:
    """Classify `Char_Body` faces as exposed (1) / covered (0) in CANONICAL space and store an INT face attribute.

    Must run before `morph.apply_morph`: the classification uses canonical landmarks, so after the body
    is warped the exporter reads this attribute instead of re-measuring warped coordinates.
    """
    mesh = body_obj.data
    is_exposed = _exposed_predicate(spec, outfit_spec)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    flags = [1 if is_exposed(f.calc_center_median()) else 0 for f in bm.faces]
    bm.free()
    attr = mesh.attributes.get(EXPOSED_FACE_ATTR)
    if attr is not None:
        mesh.attributes.remove(attr)
    attr = mesh.attributes.new(name=EXPOSED_FACE_ATTR, type="INT", domain="FACE")
    attr.data.foreach_set("value", flags)
    return sum(flags)


def _mask_hidden_body_polygons(
    body_copy: bpy.types.Object,
    spec: CharacterSpec,
    outfit_spec: OutfitSpec,
) -> Dict[str, int]:
    """Delete opaque-clothing-covered polygons on the temporary `Char_Body` copy -> 0% elbow/knee clipping!

    Keeps:
      - Exposed neck with ~2.5 cm overlap tucked inside collar (`Z >= 1.165`)
      - Exposed wrists & 5-fingered hands with ~3.0 cm overlap tucked inside sleeve cuffs (`s_arm >= 0.342`)

    Uses the canonical `klub_exposed` face attribute when present (morphed characters), otherwise measures
    the current coordinates (unmorphed hero, identical result).
    """
    mesh = body_copy.data
    polys_before = len(mesh.polygons)

    stored = mesh.attributes.get(EXPOSED_FACE_ATTR)
    stored_flags: List[int] = []
    if stored is not None:
        stored_flags = [0] * len(mesh.polygons)
        stored.data.foreach_get("value", stored_flags)
        mesh.attributes.remove(stored)
    is_exposed = _exposed_predicate(spec, outfit_spec)

    # Build filtered mesh via bmesh while preserving all vertex groups (`CD_MDEFORMVERT`)!
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    if stored_flags:
        faces_to_remove = [f for f in bm.faces if not stored_flags[f.index]]
    else:
        faces_to_remove = [f for f in bm.faces if not is_exposed(f.calc_center_median())]
    if faces_to_remove:
        bmesh.ops.delete(bm, geom=faces_to_remove, context="FACES")
    loose_verts = [v for v in bm.verts if not v.link_faces]
    if loose_verts:
        bmesh.ops.delete(bm, geom=loose_verts, context="VERTS")
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()

    polys_after = len(mesh.polygons)
    return {
        "body_base_polys_before_mask": polys_before,
        "body_base_polys_after_mask": polys_after,
        "body_culled_polys": polys_before - polys_after,
    }


def _exposed_predicate(spec: CharacterSpec, outfit_spec: OutfitSpec):
    """Return `f(face_center) -> bool` telling whether a canonical body face stays visible under the outfit."""
    mask_top = bool(outfit_spec.hoodie_id)
    mask_bottoms = bool(outfit_spec.bottoms_id)
    mask_shoes = bool(outfit_spec.shoes_id)

    ang_rad = math.radians(spec.arm_angle_deg)
    arm_axes: List[Tuple[Vector, Vector]] = []
    for s in (1.0, -1.0):
        sh_orig = Vector((s * (spec.shoulder_half_width - 0.010), 0.006, spec.shoulder_z - 0.020))
        arm_dir = Vector((s * math.sin(ang_rad), 0.0, -math.cos(ang_rad))).normalized()
        arm_axes.append((sh_orig, arm_dir))

    def _is_exposed_poly_center(c: Vector) -> bool:
        # 1. Neck exposed above collar (with overlap down to Z = 1.165)
        if c.z >= 1.165 and math.hypot(c.x, c.y) < 0.125:
            return True
        # 2. Wrists & lower forearm beyond s_arm >= 0.305 (~5.5 cm tucked deep inside sleeve cuff -> zero wrist hole!)
        for sh_orig, arm_dir in arm_axes:
            if c.x * sh_orig.x > 0.0 and abs(c.x) > 0.24:
                s_proj = (c - sh_orig).dot(arm_dir)
                if s_proj >= 0.305:
                    return True
        # 3. Respect optional partial outfits in future modular presets
        if not mask_top and c.z >= 0.725:
            return True
        if not mask_bottoms and 0.105 <= c.z < 0.725:
            return True
        if not mask_shoes and c.z < 0.105:
            return True
        return False

    return _is_exposed_poly_center


# The one colour attribute the parts carry: the face's warm tint (`skin_tint.py`), written as COLOR_0.
VERTEX_COLOR_NAME = "SkinTint"


def _ensure_uv_layer(obj: bpy.types.Object, face_flags: Optional[List[int]] = None) -> bool:
    """Give `obj` a fallback Smart-UV map when it has none (garments with authored UVs are left untouched).

    Runs on the pre-SubD cage so the SubD bake interpolates the UVs. Without UVs Godot cannot generate
    tangents (import error) and no texture / normal map can ever be applied.
    `face_flags` (one int per polygon) limits the unwrap to the flagged faces.
    The map is then scaled to metres (`_scale_uvs_to_metres`), so tiling cloth textures have one real size.
    """
    mesh = obj.data
    if len(mesh.uv_layers) > 0:
        return False
    mesh.uv_layers.new(name="UVMap")
    if mesh.shape_keys is not None:
        obj.active_shape_key_index = 0
    _select_only(obj)
    if face_flags is not None:
        mesh.polygons.foreach_set("select", [bool(f) for f in face_flags])
        mesh.update()
    bpy.ops.object.mode_set(mode="EDIT")
    if face_flags is None:
        bpy.ops.mesh.select_all(action="SELECT")
    else:
        bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.003, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    _scale_uvs_to_metres(obj, face_flags)
    return True


def _scale_uvs_to_metres(obj: bpy.types.Object, face_flags: Optional[List[int]] = None) -> float:
    """Scale the active UV map about (0, 0) so one UV unit spans one metre of the surface (mean over the faces).

    Smart UV packs every mesh into the unit square, so a sock and a hoodie came out at different texel sizes.
    With metric UVs a tiling cloth texture has one real size on every part (Godot sets `uv1_scale` per cloth kind).
    Only the flagged faces count when `face_flags` is given. Returns the factor applied.
    """
    mesh = obj.data
    layer = mesh.uv_layers.active
    coords = [0.0] * (len(mesh.loops) * 2)
    layer.data.foreach_get("uv", coords)
    world = obj.matrix_world
    points = [world @ v.co for v in mesh.vertices]
    area_3d = 0.0
    area_uv = 0.0
    for poly in mesh.polygons:
        if face_flags is not None and not face_flags[poly.index]:
            continue
        loops = list(poly.loop_indices)
        p0 = points[mesh.loops[loops[0]].vertex_index]
        u0, v0 = coords[loops[0] * 2], coords[loops[0] * 2 + 1]
        for a, b in zip(loops[1:-1], loops[2:]):
            p1 = points[mesh.loops[a].vertex_index]
            p2 = points[mesh.loops[b].vertex_index]
            area_3d += (p1 - p0).cross(p2 - p0).length * 0.5
            du1, dv1 = coords[a * 2] - u0, coords[a * 2 + 1] - v0
            du2, dv2 = coords[b * 2] - u0, coords[b * 2 + 1] - v0
            area_uv += abs(du1 * dv2 - du2 * dv1) * 0.5
    if area_uv <= 1e-12 or area_3d <= 1e-12:
        return 1.0
    factor = math.sqrt(area_3d / area_uv)
    layer.data.foreach_set("uv", [c * factor for c in coords])
    mesh.update()
    return factor


def ensure_canonical_uvs(arm_obj: bpy.types.Object) -> List[str]:
    """Fallback UVs for every rigged mesh, made in canonical space (call before `apply_morph`).

    A proportion morph changes face angles, so unwrapping after it would give each variant its own UV
    islands and vertex splits. Unwrapping the canonical shape keeps one UV layout for all variants.
    The body unwraps only its exposed faces: the covered ones are deleted at export.
    """
    done: List[str] = []
    for obj in bpy.data.objects:
        if obj.type != "MESH" or not any(m.type == "ARMATURE" and m.object == arm_obj for m in obj.modifiers):
            continue
        flags: Optional[List[int]] = None
        stored = obj.data.attributes.get(EXPOSED_FACE_ATTR)
        if stored is not None:
            flags = [0] * len(obj.data.polygons)
            stored.data.foreach_get("value", flags)
        if _ensure_uv_layer(obj, flags):
            done.append(obj.name)
    return done


def _bake_subd_preserving_shape_keys(obj: bpy.types.Object, subd_level: int) -> None:
    """Apply `Subdivision Surface` at `subd_level` while 100% preserving Shape Keys, vertex groups & normals."""
    arm_mods = [m for m in obj.modifiers if m.type == "ARMATURE"]
    for am in arm_mods:
        am.show_viewport = False

    subd_mod = None
    for m in obj.modifiers:
        if m.type == "SUBSURF":
            subd_mod = m
            break
    if subd_mod is None:
        subd_mod = obj.modifiers.new(name="Subdivision", type="SUBSURF")
    subd_mod.levels = subd_level
    subd_mod.render_levels = subd_level

    has_sk = obj.data.shape_keys is not None and len(obj.data.shape_keys.key_blocks) > 1

    if not has_sk:
        if obj.data.shape_keys is not None:
            obj.shape_key_clear()
        _select_only(obj)
        if obj.modifiers.find(subd_mod.name) > 0:
            bpy.ops.object.modifier_move_to_index(modifier=subd_mod.name, index=0)
        bpy.ops.object.modifier_apply(modifier=subd_mod.name)
        for am in arm_mods:
            if obj.modifiers.find(am.name) > 0:
                bpy.ops.object.modifier_move_to_index(modifier=am.name, index=0)
    else:
        key_blocks = obj.data.shape_keys.key_blocks
        sk_names = [kb.name for kb in key_blocks if kb.name != "Basis"]
        for kb in key_blocks:
            kb.value = 0.0

        bpy.context.view_layer.update()
        deps_basis = bpy.context.evaluated_depsgraph_get()
        ev_basis = obj.evaluated_get(deps_basis)
        new_mesh = bpy.data.meshes.new_from_object(ev_basis, preserve_all_data_layers=True, depsgraph=deps_basis)

        sk_baked_coords: Dict[str, List[float]] = {}
        n_verts = len(new_mesh.vertices)
        for sk_name in sk_names:
            for kb in obj.data.shape_keys.key_blocks:
                kb.value = 1.0 if kb.name == sk_name else 0.0
            bpy.context.view_layer.update()
            deps_sk = bpy.context.evaluated_depsgraph_get()
            ev_sk = obj.evaluated_get(deps_sk)
            me_sk = ev_sk.to_mesh()
            buf = [0.0] * (n_verts * 3)
            me_sk.vertices.foreach_get("co", buf)
            ev_sk.to_mesh_clear()
            sk_baked_coords[sk_name] = buf

        old_mesh = obj.data
        target_mesh_name = old_mesh.name
        old_mesh.name = f"__old__{target_mesh_name}"
        obj.modifiers.remove(subd_mod)
        obj.data = new_mesh
        new_mesh.name = target_mesh_name
        if old_mesh.users == 0:
            bpy.data.meshes.remove(old_mesh)

        obj.shape_key_add(name="Basis", from_mix=False)
        for sk_name in sk_names:
            sk_new = obj.shape_key_add(name=sk_name, from_mix=False)
            sk_new.data.foreach_set("co", sk_baked_coords[sk_name])
            sk_new.value = 0.0
            sk_new.slider_min = 0.0
            sk_new.slider_max = 1.0

    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.update()

    _enforce_max_4_influences(obj)
    for am in arm_mods:
        am.show_viewport = True


def inspect_glb_header(glb_path: str) -> Dict[str, Any]:
    """Parse binary glTF 2.0 JSON chunk from `glb_path` to verify bones, animations, morph targets & polycount."""
    with open(glb_path, "rb") as fh:
        magic, version, total_len = struct.unpack("<4sII", fh.read(12))
        if magic != b"glTF":
            raise ValueError(f"Invalid GLB magic header: {magic!r}")
        chunk_len, chunk_type = struct.unpack("<II", fh.read(8))
        if chunk_type != 0x4E4F534A:  # 'JSON'
            raise ValueError(f"Expected JSON chunk first, got {chunk_type:#x}")
        gltf = json.loads(fh.read(chunk_len).decode("utf-8"))

    nodes = gltf.get("nodes", [])
    skins = gltf.get("skins", [])
    joint_names: List[str] = []
    if skins:
        joint_names = [nodes[j].get("name", f"joint_{j}") for j in skins[0].get("joints", [])]

    anim_names = [a.get("name", "") for a in gltf.get("animations", [])]

    morph_targets: Dict[str, List[str]] = {}
    accessors = gltf.get("accessors", [])
    total_triangles = 0
    for m in gltf.get("meshes", []):
        mname = m.get("name", "Mesh")
        extras = m.get("extras", {})
        if "targetNames" in extras:
            morph_targets[mname] = extras["targetNames"]
        for prim in m.get("primitives", []):
            if "extras" in prim and "targetNames" in prim["extras"] and mname not in morph_targets:
                morph_targets[mname] = prim["extras"]["targetNames"]
            idx_acc = prim.get("indices")
            if idx_acc is not None and idx_acc < len(accessors):
                total_triangles += accessors[idx_acc].get("count", 0) // 3

    return {
        "file_size_bytes": total_len,
        "gltf_version": version,
        "joint_count": len(joint_names),
        "joint_names": joint_names,
        "animation_names": anim_names,
        "morph_targets": morph_targets,
        "total_exported_triangles": total_triangles,
    }


def export_character_glb(
    output_glb_path: str,
    arm_obj: bpy.types.Object,
    char_objs: Dict[str, bpy.types.Object],
    outfit_groups: Dict[str, List[bpy.types.Object]],
    spec: CharacterSpec,
    outfit_spec: OutfitSpec,
) -> Dict[str, Any]:
    """Non-destructively bake selective SubD + hidden-skin mask on temporary copies and export `.glb`."""
    src_meshes: List[bpy.types.Object] = [obj for name, obj in char_objs.items() if name not in OPTIONAL_HEAD_NAMES]
    for objs in outfit_groups.values():
        src_meshes.extend(objs)
    return _export_meshes(
        output_glb_path, arm_obj, char_objs["Char_Head"], [(m, m.name) for m in src_meshes], spec, outfit_spec,
        animations=True, body_regions=False,
    )


def export_part_glb(
    output_glb_path: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    items: List[Tuple[bpy.types.Object, str]],
    spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    animations: bool = False,
) -> Dict[str, Any]:
    """Export one part: the full skeleton plus the given `(object, node name)` meshes.

    `Char_Body` is exported whole with its skin regions in the second UV channel (nothing is deleted).
    Only the body part carries the animations.
    """
    return _export_meshes(
        output_glb_path, arm_obj, head_obj, items, spec, outfit_spec, animations=animations, body_regions=True,
    )


def _export_meshes(
    output_glb_path: str,
    arm_obj: bpy.types.Object,
    head_obj: bpy.types.Object,
    items: List[Tuple[bpy.types.Object, str]],
    spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    animations: bool,
    body_regions: bool,
) -> Dict[str, Any]:
    os.makedirs(os.path.dirname(os.path.abspath(output_glb_path)), exist_ok=True)

    reset_rig_and_expressions(arm_obj, head_obj)

    # Unmute NLA tracks during export so `NLA_TRACKS` mode exports all 3 animations cleanly!
    prev_nla_mute: List[Tuple[bpy.types.NlaTrack, bool]] = []
    if arm_obj.animation_data is not None:
        for tr in arm_obj.animation_data.nla_tracks:
            prev_nla_mute.append((tr, tr.mute))
            tr.mute = False

    src_meshes: List[bpy.types.Object] = [obj for obj, _name in items]
    export_names: Dict[str, str] = {}

    temp_coll = bpy.data.collections.new("_Temp_GLB_Export")
    bpy.context.scene.collection.children.link(temp_coll)

    orig_names: List[Tuple[Any, str]] = []
    temp_objects: List[bpy.types.Object] = []
    temp_meshes: List[bpy.types.Mesh] = []
    temp_arm_data = None
    mask_stats: Dict[str, int] = {}
    total_baked_quads = 0
    uv_generated: List[str] = []

    try:
        # Temporarily rename originals & mesh datablocks so exported copies carry 100% clean names (`Char_Head_Mesh`, etc.)
        orig_names.append((arm_obj, arm_obj.name))
        arm_obj.name = f"__src__{orig_names[-1][1]}"
        for m_obj, export_name in items:
            orig_names.append((m_obj, m_obj.name))
            m_obj.name = f"__src__{orig_names[-1][1]}"
            export_names[m_obj.name] = export_name
            orig_names.append((m_obj.data, m_obj.data.name))
            m_obj.data.name = f"__src__{orig_names[-1][1]}"

        # Duplicate Armature (preserving animation_data & NLA tracks!)
        arm_copy = arm_obj.copy()
        temp_arm_data = arm_obj.data.copy()
        arm_copy.data = temp_arm_data
        arm_copy.name = orig_names[0][1]
        temp_coll.objects.link(arm_copy)
        temp_objects.append(arm_copy)

        if animations and arm_obj.animation_data is not None:
            arm_copy.animation_data_create()
            for tr_src in arm_obj.animation_data.nla_tracks:
                tr_dst = arm_copy.animation_data.nla_tracks.new()
                tr_dst.name = tr_src.name
                tr_dst.mute = False
                for st_src in tr_src.strips:
                    st_dst = tr_dst.strips.new(st_src.name, int(st_src.frame_start), st_src.action)
                    st_dst.name = st_src.name
                    if hasattr(st_src, "action_slot") and st_src.action_slot is not None:
                        st_dst.action_slot = st_src.action_slot

        # Duplicate & process each character/wardrobe mesh
        for src_m in src_meshes:
            clean_name = export_names[src_m.name]
            m_copy = src_m.copy()
            m_copy.data = src_m.data.copy()
            m_copy.name = clean_name
            m_copy.data.name = f"{clean_name}_Mesh"
            m_copy.parent = arm_copy
            m_copy.matrix_parent_inverse = arm_copy.matrix_world.inverted()
            for mod in m_copy.modifiers:
                if mod.type == "ARMATURE":
                    mod.object = arm_copy

            temp_coll.objects.link(m_copy)
            temp_objects.append(m_copy)

            if clean_name == "Char_Body":
                # Remove viewport Mask modifier on export copy before permanent polygon culling + SubD bake
                for mm in [m for m in m_copy.modifiers if m.type == "MASK"]:
                    m_copy.modifiers.remove(mm)
                vg_m = m_copy.vertex_groups.get("_Mask_ExposedSkin")
                if vg_m is not None:
                    m_copy.vertex_groups.remove(vg_m)
                if body_regions:
                    _write_region_uv(m_copy)
                else:
                    mask_stats = _mask_hidden_body_polygons(m_copy, spec, outfit_spec)

            if _ensure_uv_layer(m_copy):
                uv_generated.append(clean_name)

            subd_lvl = 2 if clean_name in FACE_SUBD_L2_NAMES else 1
            _bake_subd_preserving_shape_keys(m_copy, subd_level=subd_lvl)
            total_baked_quads += len(m_copy.data.polygons)

        # Select ONLY temporary export objects (zero studio lights/camera/floor!)
        _select_only(arm_copy, temp_objects)

        bpy.ops.export_scene.gltf(
            filepath=output_glb_path,
            use_selection=True,
            export_format="GLB",
            export_yup=True,
            export_apply=False,
            export_def_bones=True,
            export_skins=True,
            export_all_influences=False,
            export_influence_nb=4,
            export_morph=True,
            export_morph_normal=True,
            export_vertex_color="NAME",
            export_vertex_color_name=VERTEX_COLOR_NAME,
            export_morph_animation=animations,
            export_animations=animations,
            export_animation_mode="NLA_TRACKS",
            export_nla_strips=True,
            export_reset_pose_bones=True,
        )

    finally:
        # Remove temporary export objects, their baked meshes, & temporary collection
        if bpy.context.mode != "OBJECT":
            bpy.ops.object.mode_set(mode="OBJECT")
        for to in temp_objects:
            m_data = to.data if to.type == "MESH" else None
            bpy.data.objects.remove(to, do_unlink=True)
            if m_data is not None and m_data.users == 0:
                bpy.data.meshes.remove(m_data)
        if temp_arm_data is not None and temp_arm_data.users == 0:
            bpy.data.armatures.remove(temp_arm_data)
        bpy.data.collections.remove(temp_coll)

        # Restore original canonical object names & NLA mute states
        for obj_ref, orig_n in orig_names:
            obj_ref.name = orig_n
        for tr_ref, prev_m in prev_nla_mute:
            tr_ref.mute = prev_m
        reset_rig_and_expressions(arm_obj, head_obj)

    glb_audit = inspect_glb_header(output_glb_path)
    glb_audit["baked_export_quads"] = total_baked_quads
    glb_audit["uv_generated"] = uv_generated
    glb_audit.update(mask_stats)
    return glb_audit
