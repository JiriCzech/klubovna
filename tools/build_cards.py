"""Card art of Šlus, drawn by code (Pillow). No font file and no outside picture is used.

    python tools/build_cards.py --edition duha --sheet <file.png>     # sample sheet for choosing the look
    python tools/build_cards.py --edition duha --out <dir>            # the edition's files for the game
    python tools/build_cards.py --edition duha --look-sheet <file.png> [--table <photo.png>]
                                                                      # the simpler look in several palettes

The game's files (normally `--out godot/assets/cards/<edition>`): atlas.png (all faces, back, blank),
atlas_foil.png (where the foil is), linen.png (paper finish), box.png (box cover), edition.json (names).
"""

import argparse
import importlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from PIL import Image  # noqa: E402

from card_art import compose, simple  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--edition", default="duha")
    parser.add_argument("--sheet", help="write the sample sheet to this PNG")
    parser.add_argument("--out", help="write the edition's files for the game into this folder")
    parser.add_argument("--look-sheet", help="write the sheet of simpler looks (palettes to choose from) to this PNG")
    parser.add_argument("--table", help="for --look-sheet: a photo of the table to lay the cards on")
    args = parser.parse_args()
    edition = importlib.import_module("card_art.editions.%s" % args.edition)
    if not args.sheet and not args.out and not args.look_sheet:
        parser.error("nothing to do: give --sheet, --look-sheet or --out")
    if args.look_sheet:
        os.makedirs(os.path.dirname(os.path.abspath(args.look_sheet)), exist_ok=True)
        simple.look_sheet(edition, Image.open(args.table) if args.table else None).save(args.look_sheet)
        print("LOOK SHEET", args.look_sheet)
    if args.sheet:
        os.makedirs(os.path.dirname(os.path.abspath(args.sheet)), exist_ok=True)
        compose.sample_sheet(edition).save(args.sheet)
        print("SHEET", args.sheet)
    if args.out:
        os.makedirs(args.out, exist_ok=True)
        colour, foil = compose.atlas(edition)
        colour.save(os.path.join(args.out, "atlas.png"))
        foil.save(os.path.join(args.out, "atlas_foil.png"))
        compose.linen().save(os.path.join(args.out, "linen.png"))
        compose.box_cover(edition).save(os.path.join(args.out, "box.png"))
        data = {
            "id": edition.ID,
            "name": edition.NAME,
            "game": edition.GAME,
            "suits": [{"name": suit["name"], "color": list(suit["color"])} for suit in edition.SUITS],
            "ranks": {str(rank): names[1] for rank, names in edition.RANKS.items()},
            "joker": "duha",
            "card_color": list(edition.NAVY),
            "foil_color": list(edition.GOLD),
            "atlas": {"columns": compose.ATLAS_COLUMNS, "rows": compose.ATLAS_ROWS, "cell": list(compose.CELL),
                      "back": compose.BACK, "blank": compose.BLANK},
        }
        with open(os.path.join(args.out, "edition.json"), "w", encoding="utf-8", newline="\n") as handle:
            json.dump(data, handle, ensure_ascii=False, indent=2)
            handle.write("\n")
        print("ATLAS", args.out)


if __name__ == "__main__":
    main()
