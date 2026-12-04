"""Duhová edice (rainbow edition) of Šlus: data only. The drawing is in compose.py and pictures.py.

Look: a warm charcoal card with a single gold-foil border, gold line art and rainbow-foil accents.
"""

from typing import Dict, List, Tuple

Color = Tuple[int, int, int]

ID = "duha"
NAME = "Duhová"
GAME = "ŠLUS"

# Card colour: lighter in the middle, darker toward the edge.
PAPER_CORE: Color = (56, 47, 44)
PAPER_EDGE: Color = (28, 23, 23)
PAPER: Color = (42, 35, 33)
WASH: Color = (112, 97, 90)          # the inside of clouds

# Gold foil, from its shadow to its highlight.
GOLD_DARK: Color = (172, 126, 58)
GOLD: Color = (226, 184, 102)
GOLD_LIGHT: Color = (255, 240, 190)

RAINBOW: List[Color] = [(238, 86, 78), (247, 152, 66), (250, 214, 88), (98, 198, 124), (80, 152, 234), (152, 112, 216)]

# The picture of a rank: the weather gets worse as the card gets worse.
RANKS: Dict[int, Tuple[str, str]] = {
    1: ("clear", "jasno"), 2: ("fair", "skoro jasno"), 3: ("partly", "polojasno"), 4: ("cloud", "oblačno"),
    5: ("overcast", "zataženo"), 6: ("drizzle", "mrholení"), 7: ("rain", "déšť"), 8: ("downpour", "liják"),
    9: ("wind", "vítr"), 10: ("snow", "sníh"), 11: ("hail", "kroupy"), 12: ("storm", "bouřka"), 13: ("tornado", "tornádo"),
}

# The word on the band of the cards that carry a power.
POWERS: Dict[int, str] = {7: "KUK", 8: "KUK", 9: "ŠPEH", 10: "ŠPEH", 11: "VÝMĚNA", 12: "VÝMĚNA"}
