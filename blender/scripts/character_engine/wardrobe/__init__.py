"""Modular wardrobe generators for the Klubovna Blender Character Engine."""

from functools import partial
from typing import Callable, Dict, List, Optional, Tuple
import bpy

from ..config import CharacterSpec, OutfitSpec
from .hair import build_hair_short_cap
from .hair_full import FULL_HAIR_IDS, build_hair_full
from .hats import build_cap_classic
from .beanie import build_beanie
from .glasses import build_glasses_round
from .catalog import SKIN_REGION_ONLY
from .tops import (
    PROP_WEIGHT_PROXY,
    build_hoodie_basic,
    build_jacket_police,
    build_sweater_crew,
    build_tee_long,
    build_tshirt_basic,
)
from .bottoms import build_jeans_straight, build_shorts_relaxed, build_sweatpants_relaxed
from .shoes import build_plimsolls, build_slippers, build_sneakers_chunky

HeadItemBuilder = Callable[
    [CharacterSpec, OutfitSpec, Dict[str, bpy.types.Object], Dict[str, bpy.types.Material]],
    List[bpy.types.Object],
]

# Head slot registries: id -> builder (None = nothing to build). Unknown ids are an error, never a silent skip.
HAT_BUILDERS: Dict[str, Optional[HeadItemBuilder]] = {
    "none": None,
    "cap_classic": build_cap_classic,
    "beanie": build_beanie,
}
GLASSES_BUILDERS: Dict[str, Optional[HeadItemBuilder]] = {
    "none": None,
    "glasses_round": build_glasses_round,
}
HAIR_BUILDERS: Dict[str, Optional[HeadItemBuilder]] = {"bald": None, "hair_short_cap": build_hair_short_cap}
HAIR_BUILDERS.update({style: partial(build_hair_full, style) for style in FULL_HAIR_IDS})
HAIR_IDS = tuple(HAIR_BUILDERS)
UNDER_HAT_HAIR = "hair_short_cap"     # thin band that fits under every hat
LEGACY_HAIR = {"hair_short_cap": "hair_short"}

GarmentBuilder = Callable[[CharacterSpec, OutfitSpec, Dict[str, bpy.types.Material]], List[bpy.types.Object]]

# Garment slots: slot -> part id -> builder. `GARMENT_FIELDS` names the OutfitSpec field that picks the part.
GARMENT_BUILDERS: Dict[str, Dict[str, GarmentBuilder]] = {
    "top": {
        "hoodie_basic": build_hoodie_basic,
        "sweater_crew": build_sweater_crew,
        "tshirt_basic": build_tshirt_basic,
        "tee_long": build_tee_long,
        "jacket_police": build_jacket_police,
    },
    "bottoms": {
        "sweatpants_relaxed": build_sweatpants_relaxed,
        "jeans_straight": build_jeans_straight,
        "shorts_relaxed": build_shorts_relaxed,
    },
    "shoes": {
        "sneakers_chunky": build_sneakers_chunky,
        "plimsolls": build_plimsolls,
        "slippers": build_slippers,
    },
}
GARMENT_FIELDS: Dict[str, str] = {"top": "hoodie_id", "bottoms": "bottoms_id", "shoes": "shoes_id"}


def drop_weight_proxies(outfit_groups: Dict[str, List[bpy.types.Object]]) -> List[str]:
    """Delete the helper meshes that only lent their skin weights (call after the rig). Returns their names."""
    dropped: List[str] = []
    for slot, objs in outfit_groups.items():
        keep: List[bpy.types.Object] = []
        for obj in objs:
            if obj.get(PROP_WEIGHT_PROXY):
                dropped.append(obj.name)
                mesh = obj.data
                bpy.data.objects.remove(obj, do_unlink=True)
                if mesh is not None and mesh.users == 0:
                    bpy.data.meshes.remove(mesh)
            else:
                keep.append(obj)
        outfit_groups[slot] = keep
    return dropped


def resolve_hair(outfit_spec: OutfitSpec) -> Optional[str]:
    """Which hair mesh to build: None (bald), the under-hat band, or a full style for a bare head."""
    if outfit_spec.hair_id not in HAIR_IDS:
        raise ValueError(f"Unknown hair_id '{outfit_spec.hair_id}' (known: {HAIR_IDS})")
    if outfit_spec.hat_id not in HAT_BUILDERS:
        raise ValueError(f"Unknown hat_id '{outfit_spec.hat_id}' (known: {tuple(HAT_BUILDERS)})")
    if outfit_spec.hair_id == "bald":
        return None
    if outfit_spec.hat_id != "none":
        return UNDER_HAT_HAIR
    return LEGACY_HAIR.get(outfit_spec.hair_id, outfit_spec.hair_id)


def build_wardrobe_outfit(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> Dict[str, List[bpy.types.Object]]:
    """Build all active modular wardrobe slots in separate clean collections."""
    built: Dict[str, List[bpy.types.Object]] = {}

    hair = resolve_hair(outfit_spec)
    if hair == UNDER_HAT_HAIR:
        built["hair"] = build_hair_short_cap(char_spec, outfit_spec, char_objs, materials)
    elif hair is not None:
        built["hair"] = build_hair_full(hair, char_spec, outfit_spec, char_objs, materials)

    hat_builder = HAT_BUILDERS[outfit_spec.hat_id]
    if hat_builder is not None:
        built["hat"] = hat_builder(char_spec, outfit_spec, char_objs, materials)

    if outfit_spec.glasses_id not in GLASSES_BUILDERS:
        raise ValueError(f"Unknown glasses_id '{outfit_spec.glasses_id}' (known: {tuple(GLASSES_BUILDERS)})")
    glasses_builder = GLASSES_BUILDERS[outfit_spec.glasses_id]
    if glasses_builder is not None:
        built["glasses"] = glasses_builder(char_spec, outfit_spec, char_objs, materials)

    for slot, builders in GARMENT_BUILDERS.items():
        part_id = getattr(outfit_spec, GARMENT_FIELDS[slot])
        if not part_id:
            continue
        if part_id not in builders:
            raise ValueError(f"Unknown {slot} '{part_id}' (known: {tuple(builders)})")
        if part_id in SKIN_REGION_ONLY:
            # The baked export deletes covered skin with one fixed rule (long sleeves, long legs).
            raise ValueError(f"{slot} '{part_id}' shows arm or leg skin: it exists only in the part export")
        built[slot] = builders[part_id](char_spec, outfit_spec, materials)

    return built


def build_wardrobe_parts(
    char_spec: CharacterSpec,
    outfit_spec: OutfitSpec,
    char_objs: Dict[str, bpy.types.Object],
    materials: Dict[str, bpy.types.Material],
) -> Tuple[Dict[str, List[bpy.types.Object]], Dict[str, Dict[str, List[Tuple[bpy.types.Object, str]]]]]:
    """Build every registered head item and every registered garment, for the per-part export.

    Returns `(outfit_groups, parts)`:
      - outfit_groups: same shape as `build_wardrobe_outfit`, with all hair / hats / glasses in their groups,
        so the rig binds them and the proportion morph deforms them together with the head
      - parts: slot -> part id -> [(object, export name)]. Head items all want the same node name
        (`Outfit_Hair`...), so in the scene each one is renamed to `Part_<slot>_<id>` right after it is built.
    """
    built: Dict[str, List[bpy.types.Object]] = {}
    parts: Dict[str, Dict[str, List[Tuple[bpy.types.Object, str]]]] = {}

    head_slots = (("hair", HAIR_BUILDERS), ("hat", HAT_BUILDERS), ("glasses", GLASSES_BUILDERS))
    for slot, builders in head_slots:
        built[slot] = []
        parts[slot] = {}
        for part_id, builder in builders.items():
            if builder is None:
                continue
            entries: List[Tuple[bpy.types.Object, str]] = []
            for obj in builder(char_spec, outfit_spec, char_objs, materials):
                export_name = obj.name
                obj.name = f"Part_{slot}_{part_id}" if export_name.startswith("Outfit_") else obj.name
                obj.data.name = obj.name + "_Mesh"
                entries.append((obj, export_name))
                built[slot].append(obj)
            parts[slot][part_id] = entries

    # Every garment of every slot is built side by side; each one becomes its own part file.
    for slot, builders in GARMENT_BUILDERS.items():
        built[slot] = []
        parts[slot] = {}
        for part_id, builder in builders.items():
            objs = builder(char_spec, outfit_spec, materials)
            built[slot].extend(objs)
            parts[slot][part_id] = [(obj, obj.name) for obj in objs if not obj.get(PROP_WEIGHT_PROXY)]
    return built, parts


__all__ = [
    "GARMENT_BUILDERS",
    "GARMENT_FIELDS",
    "drop_weight_proxies",
    "HAT_BUILDERS",
    "HAIR_BUILDERS",
    "build_wardrobe_parts",
    "GLASSES_BUILDERS",
    "HAIR_IDS",
    "build_hair_short_cap",
    "build_hair_full",
    "build_cap_classic",
    "build_beanie",
    "build_glasses_round",
    "build_hoodie_basic",
    "build_sweatpants_relaxed",
    "build_sneakers_chunky",
    "build_wardrobe_outfit",
    "resolve_hair",
]
