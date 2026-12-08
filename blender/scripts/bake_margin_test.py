"""Test of the lightmap bake's margin: an object baked later must not paint over the texels of one baked before it.

    blender -b --factory-startup -P blender/scripts/bake_margin_test.py

Two small planes share one 64 px lightmap. A lies in the light and is baked first; B is shut under a lid (no light
reaches it) and baked second. With their islands three texels apart, A must keep its light, the free texels next to
A must carry A's light (the margin), and no texel may belong to both. With the islands laid over each other, the
bake must count the shared texels.

Prints BAKE_MARGIN_OK <checks> or BAKE_MARGIN_FAIL <failed checks>; exit code 0 or 1.
"""

import os
import sys
import tempfile

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

import bpy  # noqa: E402
import numpy as np  # noqa: E402

from room_engine import bake  # noqa: E402

SIZE = 64
# A's island: texel columns and rows 20..29. B's island starts three free columns further, or three columns inside A.
A_BOX = (20, 20, 30, 30)
B_APART = (33, 20, 43, 30)
B_OVER = (27, 20, 37, 30)


def _plane(name, centre, material, half=0.5):
    mesh = bpy.data.meshes.new(name)
    x, y, z = centre
    mesh.from_pydata([(x - half, y - half, z), (x + half, y - half, z), (x + half, y + half, z), (x - half, y + half, z)], [], [(0, 1, 2, 3)])
    mesh.uv_layers.new(name=bake.LIGHTMAP_UV)
    if material is not None:
        mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _set_island(obj, box):
    u0, v0, u1, v1 = (value / SIZE for value in box)
    for loop, uv in zip(obj.data.uv_layers[bake.LIGHTMAP_UV].data, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]):
        loop.uv = uv


def _baked(name, objects, folder):
    """One bake pass over `objects`; returns its figures and the saved lightmap's red channel."""
    path = os.path.join(folder, name + ".exr")
    stats = bake._bake_pass(name, objects, SIZE, {"DIRECT", "INDIRECT"}, path, 0)
    image = bpy.data.images.load(path)
    pixels = np.empty(SIZE * SIZE * image.channels, np.float32)
    image.pixels.foreach_get(pixels)
    return stats, pixels.reshape(SIZE, SIZE, image.channels)[..., 0]


def main() -> int:
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj)
    bake.setup_cycles(8)
    material = bpy.data.materials.new("M_Test")
    material.use_nodes = True
    material.node_tree.nodes.new("ShaderNodeTexImage").name = bake.BAKE_NODE
    a = _plane("A", (0.0, 0.0, 0.0), material)
    b = _plane("B", (5.0, 0.0, 0.0), material)
    _plane("Lid", (5.0, 0.0, 0.01), None, half=2.0)
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3.0
    bpy.context.scene.collection.objects.link(sun)
    _set_island(a, A_BOX)

    failed = []
    checks = 0

    def check(what, ok, detail):
        nonlocal checks
        checks += 1
        print("%s %s: %s" % ("ok  " if ok else "FAIL", what, detail))
        if not ok:
            failed.append(what)

    with tempfile.TemporaryDirectory() as folder:
        _set_island(b, B_APART)
        stats, red = _baked("LM_Apart", [a, b], folder)
        island_a = red[20:30, 20:30]
        island_b = red[20:30, 33:43]
        check("A keeps its light after B's bake", float(island_a.min()) > 0.5, "A's texels %.3f .. %.3f" % (island_a.min(), island_a.max()))
        check("B is dark", float(island_b.max()) == 0.0, "B's texels %.3f .. %.3f" % (island_b.min(), island_b.max()))
        check("the free texel next to A carries A's light", float(red[25, 30]) > 0.5, "row 25, column 30: %.3f" % red[25, 30])
        check("the margin reaches four texels beyond A", float(red[25, 15]) > 0.5, "row 25, column 15: %.3f" % red[25, 15])
        check("the margin ends", float(red[25, 4]) == 0.0, "row 25, column 4: %.3f" % red[25, 4])
        check("islands apart share no texel", stats.get("shared_texels") == 0, "shared_texels %s" % stats.get("shared_texels"))

        _set_island(b, B_OVER)
        stats, _red = _baked("LM_Over", [a, b], folder)
        check("islands laid over each other are counted", (stats.get("shared_texels") or 0) > 0, "shared_texels %s" % stats.get("shared_texels"))

    if failed:
        print("BAKE_MARGIN_FAIL %d of %d checks: %s" % (len(failed), checks, "; ".join(failed)))
        return 1
    print("BAKE_MARGIN_OK %d checks" % checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
