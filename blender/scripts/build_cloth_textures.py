"""Write the characters' cloth textures (`character_engine/cloth_textures.py`) into one folder.

Usage:
    blender -b --factory-startup -P blender/scripts/build_cloth_textures.py -- --out-dir <parts dir>/textures

`tools/build_parts.py` runs it after the part sessions and writes the Godot `.import` files next to the maps.
"""

import argparse
import os
import sys

_THIS_DIR = os.path.dirname(os.path.abspath(__file__))
if _THIS_DIR not in sys.path:
    sys.path.insert(0, _THIS_DIR)

from character_engine import cloth_textures  # noqa: E402


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    parser = argparse.ArgumentParser(description="Write the cloth textures of the characters")
    parser.add_argument("--out-dir", required=True)
    args = parser.parse_args(argv)
    paths = cloth_textures.write_all(args.out_dir)
    print("CLOTH_TEXTURES_OK %d files -> %s" % (len(paths), args.out_dir))


main()
