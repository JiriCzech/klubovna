"""Modular wardrobe generators for the Klubovna Blender Character Engine."""

from typing import Dict, List
import bpy

from ..config import CharacterSpec, OutfitSpec
from .hair import build_hair_short_cap
from .hats import build_cap_classic
from .tops import build_hoodie_basic
from .bottoms import build_sweatpants_relaxed
from .shoes import build_sneakers_chunky


def build_wardrobe_outfit(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> Dict[str, List[bpy.types.Object]]:
    """Build all active modular wardrobe slots in separate clean collections."""
    built: Dict[str, List[bpy.types.Object]] = {}

    if outfit_spec.hair_id == "hair_short_cap":
        built["hair"] = build_hair_short_cap(char_spec, outfit_spec, char_objs, materials)

    if outfit_spec.hat_id == "cap_classic":
        built["hat"] = build_cap_classic(char_spec, outfit_spec, char_objs, materials)

    if outfit_spec.hoodie_id == "hoodie_basic":
        built["top"] = build_hoodie_basic(char_spec, outfit_spec, materials)

    if outfit_spec.bottoms_id == "sweatpants_relaxed":
        built["bottoms"] = build_sweatpants_relaxed(char_spec, outfit_spec, materials)

    if outfit_spec.shoes_id == "sneakers_chunky":
        built["shoes"] = build_sneakers_chunky(char_spec, outfit_spec, materials)

    return built


__all__ = [
    "build_hair_short_cap",
    "build_cap_classic",
    "build_hoodie_basic",
    "build_sweatpants_relaxed",
    "build_sneakers_chunky",
    "build_wardrobe_outfit",
]
