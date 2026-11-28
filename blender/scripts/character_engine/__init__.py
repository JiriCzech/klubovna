"""Parametric Blender 5.3 Character Engine for project KLUBOVNA."""

from .config import CharacterSpec, OutfitSpec
from .materials import build_character_materials, build_wardrobe_materials, srgb_to_linear
from .base_body import build_character_base
from .preview_rig import build_lookdev_studio, render_turnaround_sheet
from .rig import build_character_rig
from .animations import build_core_animations
from .exporter import export_character_glb, inspect_glb_header

__all__ = [
    "CharacterSpec",
    "OutfitSpec",
    "build_character_materials",
    "build_wardrobe_materials",
    "srgb_to_linear",
    "build_character_base",
    "build_lookdev_studio",
    "render_turnaround_sheet",
    "build_character_rig",
    "build_core_animations",
    "export_character_glb",
    "inspect_glb_header",
]
