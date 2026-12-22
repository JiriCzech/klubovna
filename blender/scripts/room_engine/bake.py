"""Blender materials for the room, lightmap UVs and the Cycles light bake.

Six lightmaps share one UV layout (`Lightmap`, second UV channel), one per light the game switches on its own:
    base   what never goes out: moonlight and the screens (direct + bounced)
    fairy  the fairy lights (direct + bounced)
    floor  the floor lamp: its bulb and its glowing shade (direct + bounced)
    neon   the neon sign (direct + bounced)
    key    only the *bounced* light of the pendant lamp; its direct light is real-time in Godot
    fire   the stove fire, direct + bounced; Godot scales it with the flicker

All hold diffuse lighting without surface colour, so Godot multiplies them by the albedo. Light adds up, so
the sum of base, fairy, floor and neon is what one "base" lightmap held before the lights could be switched.
"""

import math
import time
from typing import Any, Dict, List, Sequence, Tuple

import bpy
import numpy as np
from mathutils import Vector

from . import layout as L
from . import meshkit as mk

LIGHTMAP_UV = "Lightmap"
BAKE_NODE = "BakeTarget"
# How far (texels) the baked light is spread beyond every lightmap island.
MARGIN_TEXELS = 8

# Lit materials: average albedo (sRGB) used for the colour of bounced light.
LIT_MATERIALS: Dict[str, Tuple[float, float, float]] = {
    "M_WallPlanks": (0.29, 0.17, 0.11),
    "M_FloorPlanks": (0.24, 0.155, 0.10),
    "M_Wood": (0.42, 0.27, 0.16),
    "M_TableTop": (0.40, 0.25, 0.14),
    "M_Poster": (0.50, 0.44, 0.40),
    "M_Wallpaper": (0.20, 0.34, 0.33),
    "M_Rug": (0.55, 0.47, 0.36),
    "M_RugSmall": (0.47, 0.34, 0.25),
    "M_Fabric": (0.94, 0.94, 0.94),
    "M_Paint": (1.0, 1.0, 1.0),
    "M_Gloss": (1.0, 1.0, 1.0),
    "M_Iron": (1.0, 1.0, 1.0),
    "M_Glass": (0.30, 0.27, 0.26),      # the turntable's lid (a prop: never baked)
}
# Unlit materials: emission strength while baking (0 = does not light the room). Each lightmap pass switches on
# only its own emitters (`PASSES`).
EMIT_MATERIALS: Dict[str, float] = {
    "M_EmitNeon": 34.0,
    "M_Screen": 5.0,
    "M_ScreenLive": 3.5,          # the arcade's live screen (neon on black); the PC's is hidden while baking (it starts off)
    "M_EmitArcade": 4.0,          # the arcade's marquee
    "M_EmitArcadeEdge": 3.0,      # the arcade's neon edge and coin slots (at 10 they dyed the wooden cabinet red)
    "M_EmitKey": 0.0,
    "M_EmitBulb": 0.0,
    "M_EmitFairy": 0.0,           # the fairy bulbs: the fairy pass lights the room with point lights instead
    "M_EmitShade": 3.0,
    "M_EmitFire": 0.0,
    "M_Backdrop": 0.0,
    "M_Wire": 0.0,
    "M_Exterior": 0.0,
    "M_ExteriorGlow": 0.0,
    "M_ExteriorAdd": 0.0,
}
# The lightmap passes: the lights (`make_lights` groups) and emitters on in each, the bake's filter and how hard
# the result is denoised. The emissive meshes are shown only in passes with an emitter on.
PASSES: List[Dict[str, Any]] = [
    {"name": "base", "lights": ["moon"], "emit": ["M_Screen"], "filter": {"DIRECT", "INDIRECT"}, "denoise": 2},
    # The arcade on its plug: its screen, marquee and neon edge.
    {"name": "arcade", "lights": [], "emit": ["M_ScreenLive", "M_EmitArcade", "M_EmitArcadeEdge"], "filter": {"DIRECT", "INDIRECT"}, "denoise": 3},
    {"name": "fairy", "lights": ["fairy"], "emit": [], "filter": {"DIRECT", "INDIRECT"}, "denoise": 2},
    {"name": "floor", "lights": ["floor"], "emit": ["M_EmitShade"], "filter": {"DIRECT", "INDIRECT"}, "denoise": 3},
    {"name": "neon", "lights": [], "emit": ["M_EmitNeon"], "filter": {"DIRECT", "INDIRECT"}, "denoise": 3},
    {"name": "key", "lights": ["key"], "emit": [], "filter": {"INDIRECT"}, "denoise": 4},
    {"name": "fire", "lights": ["fire"], "emit": [], "filter": {"DIRECT", "INDIRECT"}, "denoise": 3},
]
LIGHTMAP_KINDS = [p["name"] for p in PASSES]
SCREEN_COLOR = L.SCREEN_BLUE
# Emitters that light the bake in one flat colour (screens and the marquee: their pictures come only in the game);
# the others take their vertex colour.
FLAT_EMIT_COLORS = {"M_Screen": SCREEN_COLOR, "M_ScreenLive": L.ARCADE_GLOW, "M_EmitArcade": L.ARCADE_GLOW}


def make_materials() -> Dict[str, bpy.types.Material]:
    materials: Dict[str, bpy.types.Material] = {}
    for name in list(LIT_MATERIALS) + list(EMIT_MATERIALS):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        nodes.clear()
        out = nodes.new("ShaderNodeOutputMaterial")
        attr = nodes.new("ShaderNodeAttribute")
        attr.attribute_name = mk.COLOR_NAME
        if name in LIT_MATERIALS:
            bsdf = nodes.new("ShaderNodeBsdfPrincipled")
            bsdf.inputs["Roughness"].default_value = 0.75
            mult = nodes.new("ShaderNodeVectorMath")
            mult.operation = "MULTIPLY"
            mult.inputs[1].default_value = mk.linear_color(LIT_MATERIALS[name])[:3]
            links.new(attr.outputs["Color"], mult.inputs[0])
            links.new(mult.outputs["Vector"], bsdf.inputs["Base Color"])
            links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        else:
            emission = nodes.new("ShaderNodeEmission")
            emission.inputs["Strength"].default_value = EMIT_MATERIALS[name]
            if name in FLAT_EMIT_COLORS:
                emission.inputs["Color"].default_value = mk.linear_color(FLAT_EMIT_COLORS[name])
            else:
                links.new(attr.outputs["Color"], emission.inputs["Color"])
            links.new(emission.outputs["Emission"], out.inputs["Surface"])
        target = nodes.new("ShaderNodeTexImage")
        target.name = BAKE_NODE
        materials[name] = mat
    return materials


# ----------------------------------------------------------------------------------------------
# Lightmap UVs
# ----------------------------------------------------------------------------------------------

def _pack(margin: float) -> None:
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    try:
        bpy.ops.uv.pack_islands(rotate=True, margin_method="FRACTION", margin=margin, shape_method="CONCAVE")
    except TypeError:
        bpy.ops.uv.pack_islands(rotate=True, margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def _cable_strips(objects: Sequence[bpy.types.Object], width: float) -> int:
    """Give every cable (faces with a `meshkit.STRIP_UV` layout) one lightmap island: a straight strip as long as
    the cable at its object's texel density and `width` wide (UV units of the packed layout). Returns the number
    of cable faces; the strips still have to be packed. The strip layer is removed."""
    faces = 0
    for obj in objects:
        mesh = obj.data
        if mk.STRIP_UV not in mesh.uv_layers:
            continue
        strip = np.empty(len(mesh.loops) * 2, np.float32)
        mesh.uv_layers[mk.STRIP_UV].data.foreach_get("uv", strip)
        strip = strip.reshape(-1, 2)
        uv = np.empty(len(mesh.loops) * 2, np.float32)
        mesh.uv_layers[LIGHTMAP_UV].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        cable = strip[:, 0] >= 1.0
        # The object's texel density (UV per metre), measured on its other faces.
        uv_area, area = 0.0, 0.0
        for poly in mesh.polygons:
            if cable[poly.loop_start]:
                faces += 1
                continue
            if area > 4.0:
                continue
            pts = uv[poly.loop_start:poly.loop_start + poly.loop_total]
            x, y = pts[:, 0], pts[:, 1]
            uv_area += 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))
            area += poly.area
        per_metre = math.sqrt(uv_area / area) if area > 0.0 else 1.0
        index = np.floor(strip[:, 1])
        uv[cable, 0] = (strip[cable, 0] - 1.0) * per_metre
        uv[cable, 1] = index[cable] * width * 3.0 + (strip[cable, 1] - index[cable]) * 2.0 * width
        mesh.uv_layers[LIGHTMAP_UV].data.foreach_set("uv", uv.reshape(-1))
        mesh.uv_layers.remove(mesh.uv_layers[mk.STRIP_UV])
        mesh.uv_layers.active = mesh.uv_layers[LIGHTMAP_UV]
    return faces


def add_lightmap_uvs(objects: Sequence[bpy.types.Object], margin: float, density: Dict[str, float], strip_width: float = 0.0) -> None:
    """Unwrap all objects into one shared 0..1 square (second UV channel).

    `density` maps an object name to its texel density relative to the others (small props get less).
    `strip_width` (UV units, a few texels) is the width of a cable's island: see `_cable_strips`."""
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        layer = obj.data.uv_layers.new(name=LIGHTMAP_UV)
        obj.data.uv_layers.active = layer
        obj.data.uv_layers[mk.UV_NAME].active_render = True
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.0, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    for obj in objects:
        factor = density.get(obj.name, 1.0)
        if factor != 1.0:
            data = obj.data.uv_layers[LIGHTMAP_UV].data
            uv = np.empty(len(data) * 2, np.float32)
            data.foreach_get("uv", uv)
            data.foreach_set("uv", uv * factor)
    _pack(margin)
    # The cables: packed once more as strips, now that the layout's scale is known.
    if strip_width > 0.0 and _cable_strips(objects, strip_width) > 0:
        _pack(margin)


def lightmap_coverage(objects: Sequence[bpy.types.Object]) -> Dict[str, float]:
    """UV bounds and used area of the lightmap layout (a sanity check for the log)."""
    lo, hi, area = [1e9, 1e9], [-1e9, -1e9], 0.0
    scale: Dict[str, float] = {}
    for obj in objects:
        mesh = obj.data
        own = 0.0
        uv = np.empty(len(mesh.loops) * 2, np.float32)
        mesh.uv_layers[LIGHTMAP_UV].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        lo = [min(lo[0], float(uv[:, 0].min())), min(lo[1], float(uv[:, 1].min()))]
        hi = [max(hi[0], float(uv[:, 0].max())), max(hi[1], float(uv[:, 1].max()))]
        for poly in mesh.polygons:
            pts = uv[poly.loop_start:poly.loop_start + poly.loop_total]
            x, y = pts[:, 0], pts[:, 1]
            own += 0.5 * abs(float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))))
        area += own
        # Lightmap width per metre of surface: multiply by the lightmap size to get texels per metre.
        scale[obj.name] = math.sqrt(own / max(sum(poly.area for poly in mesh.polygons), 1e-9))
    return {"min_u": lo[0], "min_v": lo[1], "max_u": hi[0], "max_v": hi[1], "used": area, "uv_per_metre": scale}


# ----------------------------------------------------------------------------------------------
# Lights and bake
# ----------------------------------------------------------------------------------------------

def _light(name: str, kind: str, location: Sequence[float], color: Sequence[float], power: float,
           collection: bpy.types.Collection) -> bpy.types.Object:
    data = bpy.data.lights.new(name, kind)
    data.color = mk.linear_color(tuple(color))[:3]
    data.energy = power
    obj = bpy.data.objects.new(name, data)
    obj.location = location
    collection.objects.link(obj)
    return obj


def make_lights(info: Dict[str, Any]) -> Dict[str, List[bpy.types.Object]]:
    """Cycles lights for the bake, by the pass that uses them: moonlight, fairy bulbs, the floor lamp's bulb, the
    pendant lamp (key) and the stove (fire)."""
    collection = bpy.data.collections.new("BakeLights")
    bpy.context.scene.collection.children.link(collection)
    fairy: List[bpy.types.Object] = []
    for index, bulb in enumerate(info["bulbs"]):
        if index % L.FAIRY_BAKE_EVERY:
            continue
        # Pull each baked fairy point light slightly off the walls/chimney and below the ceiling so
        # inverse-square falloff creates a warm ambient wash instead of blowing out brick/plank hotspots.
        inward = Vector((-bulb.x, -bulb.y, 0.0))
        if inward.length > 0.01:
            inward = inward.normalized() * 0.09
        loc = (bulb.x + inward.x, bulb.y + inward.y, bulb.z - 0.055)
        light = _light("Fairy_%03d" % index, "POINT", loc, L.WARM_BULB, L.FAIRY_BAKE_POWER_W * L.FAIRY_BAKE_EVERY, collection)
        light.data.shadow_soft_size = 0.14
        fairy.append(light)
    lamp = L.FLOOR_LAMP
    bulb = _light("FloorLamp", "POINT", (lamp["position"][0], lamp["position"][1], lamp["height"] - 0.14), L.WARM_BULB,
                  lamp["energy"] * L.GODOT_ENERGY_TO_WATTS, collection)
    bulb.data.shadow_soft_size = 0.12
    # Moonlight through the window: a sun lamp, so the strength is already in W/m2.
    moon = _light("Moon", "SUN", (L.HALF_X + 3.0, L.WINDOW["center_y"], 3.0), L.MOON, L.MOON_LIGHT["strength"], collection)
    moon.data.angle = math.radians(3.0)
    moon.rotation_mode = "QUATERNION"
    moon.rotation_quaternion = Vector(L.MOON_LIGHT["direction"]).normalized().to_track_quat("-Z", "Y")
    fire = _light("Fire_Stove", "POINT", L.FIRE_LIGHT["position"], L.FIRE_LIGHT["color"], L.FIRE_LIGHT["energy"] * L.GODOT_ENERGY_TO_WATTS, collection)
    fire.data.shadow_soft_size = 0.13
    key = _light("Key_Pendant", "SPOT", L.KEY_LIGHT["position"], L.KEY_LIGHT["color"], L.KEY_LIGHT["energy"] * L.GODOT_ENERGY_TO_WATTS, collection)
    key.data.spot_size = math.radians(2.0 * L.KEY_LIGHT["angle_deg"])
    key.data.spot_blend = 0.65
    key.data.shadow_soft_size = 0.14
    return {"moon": [moon], "fairy": fairy, "floor": [bulb], "key": [key], "fire": [fire]}


def set_emission(on: Sequence[str]) -> None:
    """Every emissive material glows with its bake strength if it is in `on`, else not at all."""
    for name, strength in EMIT_MATERIALS.items():
        mat = bpy.data.materials.get(name)
        if mat is None:
            continue
        for node in mat.node_tree.nodes:
            if node.type == "EMISSION":
                node.inputs["Strength"].default_value = strength if name in on else 0.0


def setup_cycles(samples: int) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 1
    scene.cycles.caustics_reflective = False
    scene.cycles.caustics_refractive = False
    scene.cycles.sample_clamp_indirect = 8.0
    world = bpy.data.worlds.new("RoomWorld")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    scene.world = world


def denoise(rgb: np.ndarray, iterations: int, sigma: float = 0.30) -> np.ndarray:
    """Edge-stopping a-trous filter for a baked lightmap (Cycles does not denoise bakes).

    Texels that the bake never touched (exactly zero) are ignored. A pre-blurred copy guides the edge
    weights, so noise does not count as an edge but shadow borders and light pools do."""
    kernel = (1.0 / 16.0, 0.25, 0.375, 0.25, 1.0 / 16.0)
    mask = (rgb.max(axis=2) > 0.0).astype(np.float32)

    def blur(values: np.ndarray, step: int, guide: np.ndarray = None) -> np.ndarray:
        acc = np.zeros_like(values)
        weight_sum = np.zeros(values.shape[:2], np.float32)
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                shift = (dy * step, dx * step)
                weight = kernel[dy + 2] * kernel[dx + 2] * np.roll(mask, shift, axis=(0, 1))
                if guide is not None:
                    weight = weight * np.exp(-((np.roll(guide, shift, axis=(0, 1)) - guide) / sigma) ** 2)
                acc += np.roll(values, shift, axis=(0, 1)) * weight[..., None]
                weight_sum += weight
        return acc / np.maximum(weight_sum, 1e-6)[..., None] * mask[..., None]

    out = rgb.astype(np.float32)
    # Fireflies: nothing may be much brighter than its blurred surroundings.
    out = np.minimum(out, blur(out, 1) * 2.5 + 0.02)
    for iteration in range(iterations):
        step = 2 ** iteration
        guide = np.log1p(blur(blur(out, 1), 2).sum(axis=2) * 4.0)
        out = blur(out, step, guide)
    return out


def spread(rgb: np.ndarray, covered: np.ndarray, steps: int) -> np.ndarray:
    """Spread every island's light into the free texels round it, `steps` texels far (bilinear sampling and
    the mipmaps read there). A covered texel never changes; a free one takes the mean of its nearest covered ones."""
    out = rgb.astype(np.float32).copy()
    known = covered.copy()
    height, width = known.shape
    for _step in range(steps):
        padded = np.pad(out, ((1, 1), (1, 1), (0, 0)))
        seen = np.pad(known, 1).astype(np.float32)
        acc = np.zeros_like(out)
        weight = np.zeros(known.shape, np.float32)
        for dy in range(3):
            for dx in range(3):
                if dy == 1 and dx == 1:
                    continue
                near = seen[dy:dy + height, dx:dx + width] * (2.0 if dy == 1 or dx == 1 else 1.0)
                acc += padded[dy:dy + height, dx:dx + width] * near[..., None]
                weight += near
        fresh = (weight > 0.0) & ~known
        if not fresh.any():
            break
        out[fresh] = acc[fresh] / weight[fresh][:, None]
        known |= fresh
    return out


def _bake_pass(name: str, objects: Sequence[bpy.types.Object], size: int, passes: set, path: str, denoise_iterations: int) -> Dict[str, float]:
    """Bake `objects` into one lightmap. Each object is baked alone, without a margin, into a cleared image whose
    alpha marks the texels it covers; the margin is spread afterwards over the free texels only. (The bake's own
    margin fills every texel within its reach that the object does not cover, the texels of the objects baked before
    it included: a dark island left black notches in a lit one next to it.)"""
    work = bpy.data.images.new(name + "_Work", size, size, alpha=True, float_buffer=True)
    work.colorspace_settings.name = "Non-Color"
    used = {slot.material for obj in objects for slot in obj.material_slots if slot.material}
    for mat in used:
        node = mat.node_tree.nodes[BAKE_NODE]
        node.image = work
        mat.node_tree.nodes.active = node
    start = time.time()
    rgb = np.zeros((size, size, 3), np.float32)
    covered = np.zeros((size, size), bool)
    shared = 0
    pixels = np.empty(size * size * 4, np.float32)
    for obj in objects:
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.bake(type="DIFFUSE", pass_filter=passes, margin=0, uv_layer=LIGHTMAP_UV, use_clear=True, target="IMAGE_TEXTURES")
        work.pixels.foreach_get(pixels)
        rgba = pixels.reshape(size, size, 4)
        own = rgba[..., 3] > 0.0
        shared += int((own & covered).sum())
        rgb[own] = rgba[..., :3][own]
        covered |= own
    for mat in used:
        mat.node_tree.nodes[BAKE_NODE].image = None
    bpy.data.images.remove(work)
    rgb = denoise(spread(rgb, covered, MARGIN_TEXELS), denoise_iterations)
    image = bpy.data.images.new(name, size, size, alpha=False, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    rgba = np.ones((size, size, 4), np.float32)
    rgba[..., :3] = rgb
    image.pixels.foreach_set(rgba.ravel())
    image.filepath_raw = path
    image.file_format = "OPEN_EXR"
    image.save()
    return {"seconds": round(time.time() - start, 1), "mean": float(rgb.mean()), "max": float(rgb.max()),
            "p99": float(np.percentile(rgb, 99.0)), "covered_texels": int(covered.sum()), "shared_texels": shared}


def bake_lightmaps(objects: Sequence[bpy.types.Object], hidden: Sequence[bpy.types.Object], emissive: Sequence[bpy.types.Object],
                   lights: Dict[str, List[bpy.types.Object]], size: int, samples: int, paths: Dict[str, str]) -> Dict[str, Any]:
    """Bake one lightmap per entry of `PASSES`; `paths` maps each pass's name to its EXR file."""
    setup_cycles(samples)
    for obj in hidden:
        obj.hide_render = True
    stats: Dict[str, Any] = {}
    for spec in PASSES:
        for kind, group in lights.items():
            for light in group:
                light.hide_render = kind not in spec["lights"]
        set_emission(spec["emit"])
        for obj in emissive:
            obj.hide_render = not spec["emit"]
        stats[spec["name"]] = _bake_pass("LM_" + spec["name"].title(), objects, size, spec["filter"], paths[spec["name"]], spec["denoise"])
    set_emission(list(EMIT_MATERIALS))
    for obj in list(hidden) + list(emissive):
        obj.hide_render = False
    return stats
