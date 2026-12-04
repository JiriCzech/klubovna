"""Duhová edice (rainbow edition) of Šlus: data only. The drawing is in compose.py and pictures.py.

Look: a dark navy card, fine gold-foil line art in an art-deco frame, rainbow-foil accents.
"""

from typing import Dict, List, Tuple

Color = Tuple[int, int, int]

ID = "duha"
NAME = "Duhová"
GAME = "ŠLUS"

# Card colour: lighter in the middle, darker toward the edge.
NAVY_CORE: Color = (27, 38, 86)
NAVY_EDGE: Color = (10, 15, 38)
NAVY: Color = (18, 26, 60)
WASH: Color = (70, 92, 160)          # the inside of clouds and medallions

# Gold foil, from its shadow to its highlight.
GOLD_DARK: Color = (172, 126, 58)
GOLD: Color = (226, 184, 102)
GOLD_LIGHT: Color = (255, 240, 190)

RAINBOW: List[Color] = [(238, 86, 78), (247, 152, 66), (250, 214, 88), (98, 198, 124), (80, 152, 234), (152, 112, 216)]

# Four suits = four bands of the rainbow. Each has its own shape and its own colour.
SUITS: List[Dict[str, object]] = [
    {"name": "plamen", "symbol": "flame", "color": (242, 100, 72)},
    {"name": "hvězda", "symbol": "star", "color": (252, 206, 84)},
    {"name": "list", "symbol": "leaf", "color": (78, 204, 146)},
    {"name": "měsíc", "symbol": "moon", "color": (156, 146, 244)},
]

# The picture of a rank is the same in every suit: the weather gets worse as the card gets worse.
RANKS: Dict[int, Tuple[str, str]] = {
    1: ("clear", "jasno"), 2: ("fair", "skoro jasno"), 3: ("partly", "polojasno"), 4: ("cloud", "oblačno"),
    5: ("overcast", "zataženo"), 6: ("drizzle", "mrholení"), 7: ("rain", "déšť"), 8: ("downpour", "liják"),
    9: ("wind", "vítr"), 10: ("snow", "sníh"), 11: ("hail", "kroupy"), 12: ("storm", "bouřka"), 13: ("tornado", "tornádo"),
}

# Icon on the cards that carry a power.
POWERS: Dict[int, str] = {7: "eye", 8: "eye", 9: "keyhole", 10: "keyhole", 11: "swap", 12: "swap"}
