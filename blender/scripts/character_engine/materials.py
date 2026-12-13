"""PBR Vinyl Toy / Soft Clay & Fabric materials for Blender 5.3 (Principled BSDF)."""

from typing import Dict, Optional, Tuple
import bpy
from .config import CharacterSpec, OutfitSpec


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


def _make_pbr_mat(
    name: str,
    srgb: Tuple[float, float, float],
    roughness: float,
    spec_ior: float = 0.38,
    sheen_weight: float = 0.0,
    sheen_roughness: float = 0.55,
) -> bpy.types.Material:
    mat, bsdf = _get_or_reset_material(name)
    lin = srgb_to_linear(srgb)
    bsdf.inputs["Base Color"].default_value = lin
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = spec_ior
    if sheen_weight > 0.0:
        bsdf.inputs["Sheen Weight"].default_value = sheen_weight
        bsdf.inputs["Sheen Roughness"].default_value = sheen_roughness
    mat.diffuse_color = lin
    return mat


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
    materials["Mat_EyeWhite"] = _make_pbr_mat("Mat_EyeWhite", spec.eye_white_srgb, roughness=0.12, spec_ior=0.50)

    # 3. Mat_EyePupil - Deep glossy dark espresso-black pupil/iris
    materials["Mat_EyePupil"] = _make_pbr_mat("Mat_EyePupil", spec.eye_pupil_srgb, roughness=0.08, spec_ior=0.55)

    # 4. Mat_Brow - Soft matte dark brown eyebrow clay
    materials["Mat_Brow"] = _make_pbr_mat("Mat_Brow", spec.brow_srgb, roughness=0.65, spec_ior=0.38)

    # 4b. Mat_Lash - eyelashes, darker than the brows (Godot: the hair colour darkened)
    materials["Mat_Lash"] = _make_pbr_mat(
        "Mat_Lash", tuple(c * 0.45 for c in spec.brow_srgb), roughness=0.70, spec_ior=0.32
    )

    # 4c. Mat_Wrinkle - age wrinkles on the skin (Godot: the skin colour darkened)
    materials["Mat_Wrinkle"] = _make_pbr_mat(
        "Mat_Wrinkle", tuple(c * 0.70 for c in spec.skin_srgb), roughness=0.55, spec_ior=0.40
    )

    # 5. Mat_MouthInner - Subtle dark warm interior for clean mouth readability
    materials["Mat_MouthInner"] = _make_pbr_mat("Mat_MouthInner", spec.mouth_inner_srgb, roughness=0.68, spec_ior=0.35)

    return materials


def build_wardrobe_materials(
    outfit: Optional[OutfitSpec] = None,
    materials: Optional[Dict[str, bpy.types.Material]] = None,
) -> Dict[str, bpy.types.Material]:
    """Create or update all modular wardrobe PBR materials for Blender 5.3."""
    if outfit is None:
        outfit = OutfitSpec()
    if materials is None:
        materials = {}

    materials["Mat_Hoodie"] = _make_pbr_mat(
        "Mat_Hoodie", outfit.hoodie_srgb, roughness=0.80, spec_ior=0.35, sheen_weight=0.30, sheen_roughness=0.55
    )
    pocket_inner_srgb = tuple(c * 0.34 for c in outfit.hoodie_srgb)
    materials["Mat_HoodiePocketInner"] = _make_pbr_mat(
        "Mat_HoodiePocketInner", pocket_inner_srgb, roughness=0.90, spec_ior=0.14, sheen_weight=0.06
    )
    materials["Mat_HoodieDrawstring"] = _make_pbr_mat(
        "Mat_HoodieDrawstring", outfit.hoodie_drawstring_srgb, roughness=0.72, spec_ior=0.36, sheen_weight=0.20
    )
    materials["Mat_Sweatpants"] = _make_pbr_mat(
        "Mat_Sweatpants", outfit.sweatpants_srgb, roughness=0.82, spec_ior=0.32, sheen_weight=0.28, sheen_roughness=0.58
    )
    # Garments added after the hoodie outfit reuse its colour channels; Godot recolours them by name.
    cloth = dict(roughness=0.82, spec_ior=0.32, sheen_weight=0.28, sheen_roughness=0.58)
    lighter = tuple(c + (1.0 - c) * 0.30 for c in outfit.sweatpants_srgb)
    for name, srgb in (
        ("Mat_Sweater", outfit.hoodie_srgb),
        ("Mat_SweaterRib", outfit.hoodie_drawstring_srgb),
        ("Mat_Tshirt", outfit.hoodie_srgb),
        ("Mat_TshirtTrim", outfit.hoodie_drawstring_srgb),
        ("Mat_TeeLong", outfit.hoodie_srgb),
        ("Mat_TeeLongSleeve", outfit.hoodie_drawstring_srgb),
        ("Mat_Jeans", outfit.sweatpants_srgb),
        ("Mat_JeansCuff", lighter),
        ("Mat_Shorts", outfit.sweatpants_srgb),
        ("Mat_PlimsollUpper", outfit.sneaker_upper_srgb),
        ("Mat_SlipperUpper", outfit.sneaker_upper_srgb),
        ("Mat_SlipperTrim", outfit.sneaker_sole_srgb),
    ):
        materials[name] = _make_pbr_mat(name, srgb, **cloth)
    # The police jacket keeps its own colours (hi-vis yellow, navy, silver reflective tape).
    materials["Mat_PoliceHiVis"] = _make_pbr_mat("Mat_PoliceHiVis", (0.80, 0.93, 0.16), **cloth)
    materials["Mat_PoliceNavy"] = _make_pbr_mat("Mat_PoliceNavy", (0.09, 0.12, 0.22), **cloth)
    materials["Mat_PoliceReflex"] = _make_pbr_mat("Mat_PoliceReflex", (0.80, 0.82, 0.84), roughness=0.35, spec_ior=0.5)
    for name, srgb in (
        ("Mat_PlimsollSole", outfit.sneaker_sole_srgb),
        ("Mat_PlimsollLace", outfit.sneaker_sole_srgb),
        ("Mat_SlipperSole", tuple(c * 0.55 for c in outfit.sneaker_upper_srgb)),
    ):
        materials[name] = _make_pbr_mat(name, srgb, roughness=0.58, spec_ior=0.42)
    materials["Mat_CapFront"] = _make_pbr_mat(
        "Mat_CapFront", outfit.cap_front_srgb, roughness=0.74, spec_ior=0.36, sheen_weight=0.22
    )
    materials["Mat_CapDark"] = _make_pbr_mat(
        "Mat_CapDark", outfit.cap_dark_srgb, roughness=0.75, spec_ior=0.36, sheen_weight=0.22
    )
    materials["Mat_Hair"] = _make_pbr_mat(
        "Mat_Hair", outfit.hair_srgb, roughness=0.68, spec_ior=0.36
    )
    materials["Mat_HairTie"] = _make_pbr_mat(
        "Mat_HairTie", tuple(c * 0.45 for c in outfit.hair_srgb), roughness=0.60, spec_ior=0.40
    )
    materials["Mat_BeanieMain"] = _make_pbr_mat(
        "Mat_BeanieMain", outfit.beanie_main_srgb, roughness=0.84, spec_ior=0.30, sheen_weight=0.32, sheen_roughness=0.55
    )
    materials["Mat_BeanieCuff"] = _make_pbr_mat(
        "Mat_BeanieCuff", outfit.beanie_cuff_srgb, roughness=0.84, spec_ior=0.30, sheen_weight=0.32, sheen_roughness=0.55
    )
    materials["Mat_GlassesFrame"] = _make_pbr_mat(
        "Mat_GlassesFrame", outfit.glasses_frame_srgb, roughness=0.32, spec_ior=0.50
    )
    materials["Mat_SneakerUpper"] = _make_pbr_mat(
        "Mat_SneakerUpper", outfit.sneaker_upper_srgb, roughness=0.72, spec_ior=0.36, sheen_weight=0.20
    )
    materials["Mat_SneakerSole"] = _make_pbr_mat(
        "Mat_SneakerSole", outfit.sneaker_sole_srgb, roughness=0.58, spec_ior=0.42
    )
    materials["Mat_Socks"] = _make_pbr_mat(
        "Mat_Socks", outfit.socks_srgb, roughness=0.78, spec_ior=0.34, sheen_weight=0.25
    )

    return materials
