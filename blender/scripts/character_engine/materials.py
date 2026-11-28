"""PBR Vinyl Toy / Soft Clay materials for Blender 5.3 (Principled BSDF)."""

from typing import Dict, Tuple
import bpy
from .config import CharacterSpec


def _channel_srgb_to_linear(c: float) -> float:
    c = max(0.0, min(1.0, c))
    if c <= 0.04045:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def srgb_to_linear(rgb: Tuple[float, float, float], alpha: float = 1.0) -> Tuple[float, float, float, float]:
    """Convert sRGB (0..1) triplet into Blender scene-linear RGBA."""
    return (
        _channel_srgb_to_linear(rgb[0]),
        _channel_srgb_to_linear(rgb[1]),
        _channel_srgb_to_linear(rgb[2]),
        alpha,
    )


def _get_or_reset_material(name: str) -> Tuple[bpy.types.Material, bpy.types.Node]:
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    nodes.clear()

    out_node = nodes.new(type="ShaderNodeOutputMaterial")
    out_node.location = (300, 0)
    bsdf = nodes.new(type="ShaderNodeBsdfPrincipled")
    bsdf.location = (0, 0)
    links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])
    return mat, bsdf


def build_character_materials(spec: CharacterSpec) -> Dict[str, bpy.types.Material]:
    """Create or update all base character PBR materials verified for Blender 5.3."""
    materials: Dict[str, bpy.types.Material] = {}

    # 1. Mat_Skin - Warm satin-matte Vinyl / Soft Clay with gentle SSS
    mat_skin, bsdf_skin = _get_or_reset_material("Mat_Skin")
    bsdf_skin.inputs["Base Color"].default_value = srgb_to_linear(spec.skin_srgb)
    bsdf_skin.inputs["Metallic"].default_value = 0.0
    bsdf_skin.inputs["Roughness"].default_value = 0.52
    bsdf_skin.inputs["Specular IOR Level"].default_value = 0.42
    bsdf_skin.inputs["Subsurface Weight"].default_value = 0.15
    bsdf_skin.inputs["Subsurface Scale"].default_value = 0.024
    bsdf_skin.inputs["Subsurface Radius"].default_value = (1.0, 0.42, 0.25)
    mat_skin.diffuse_color = srgb_to_linear(spec.skin_srgb)
    materials["Mat_Skin"] = mat_skin

    # 2. Mat_EyeWhite - Glossy warm-white sclera for lively catchlights
    mat_eye_w, bsdf_eye_w = _get_or_reset_material("Mat_EyeWhite")
    bsdf_eye_w.inputs["Base Color"].default_value = srgb_to_linear(spec.eye_white_srgb)
    bsdf_eye_w.inputs["Metallic"].default_value = 0.0
    bsdf_eye_w.inputs["Roughness"].default_value = 0.12
    bsdf_eye_w.inputs["Specular IOR Level"].default_value = 0.50
    mat_eye_w.diffuse_color = srgb_to_linear(spec.eye_white_srgb)
    materials["Mat_EyeWhite"] = mat_eye_w

    # 3. Mat_EyePupil - Deep glossy dark espresso-black pupil/iris
    mat_pupil, bsdf_pupil = _get_or_reset_material("Mat_EyePupil")
    bsdf_pupil.inputs["Base Color"].default_value = srgb_to_linear(spec.eye_pupil_srgb)
    bsdf_pupil.inputs["Metallic"].default_value = 0.0
    bsdf_pupil.inputs["Roughness"].default_value = 0.08
    bsdf_pupil.inputs["Specular IOR Level"].default_value = 0.55
    mat_pupil.diffuse_color = srgb_to_linear(spec.eye_pupil_srgb)
    materials["Mat_EyePupil"] = mat_pupil

    # 4. Mat_Brow - Soft matte dark brown eyebrow clay
    mat_brow, bsdf_brow = _get_or_reset_material("Mat_Brow")
    bsdf_brow.inputs["Base Color"].default_value = srgb_to_linear(spec.brow_srgb)
    bsdf_brow.inputs["Metallic"].default_value = 0.0
    bsdf_brow.inputs["Roughness"].default_value = 0.65
    bsdf_brow.inputs["Specular IOR Level"].default_value = 0.38
    mat_brow.diffuse_color = srgb_to_linear(spec.brow_srgb)
    materials["Mat_Brow"] = mat_brow

    # 5. Mat_MouthInner - Subtle dark warm interior for clean mouth readability
    mat_mouth, bsdf_mouth = _get_or_reset_material("Mat_MouthInner")
    bsdf_mouth.inputs["Base Color"].default_value = srgb_to_linear(spec.mouth_inner_srgb)
    bsdf_mouth.inputs["Metallic"].default_value = 0.0
    bsdf_mouth.inputs["Roughness"].default_value = 0.68
    bsdf_mouth.inputs["Specular IOR Level"].default_value = 0.35
    mat_mouth.diffuse_color = srgb_to_linear(spec.mouth_inner_srgb)
    materials["Mat_MouthInner"] = mat_mouth

    return materials
