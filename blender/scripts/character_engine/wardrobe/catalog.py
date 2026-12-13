"""Part catalog metadata for the runtime assembler and the character creator (pure data, no bpy).

A character is assembled from parts that share one skeleton:
  - body   : `Char_Body` + skeleton + animations, one file per body type
  - head   : head skin, eyes, lids, brows, nose, ears, one file per head shape x face preset
  - slots  : hair, hat, glasses, top, bottoms, shoes; each part is one or more files ("pieces")

What a file depends on decides how many copies of it exist:
  - ("body",)          garments: follow the body proportions
  - ("body", "head")   pieces that touch both (the hood wraps the head)
  - ("head", "face")   everything bound to the head: the facial feature fields move a few millimetres of
                       hair and hat near the temples, so head items follow the face preset too
"""

from typing import Any, Dict, List, Tuple

# Body skin regions, in the order of their ids. A garment lists the regions it covers; the skin shader
# hides them. The id is stored per face in the second UV channel of `Char_Body` (see `region_u`).
BODY_REGIONS: Tuple[str, ...] = (
    "neck", "hand", "torso", "hips", "arm_upper", "arm_lower", "leg_upper", "leg_lower", "foot",
    "arm_mid", "leg_mid",
)
# Short garments: the upper arm and the thigh are each split in two, so a short sleeve or a short leg
# hides only the part it covers. Both limits lie on a ring of the body mesh (canonical space).
# Upper-arm faces further than this along the arm axis are "arm_mid". A short sleeve follows the arm fully
# from its ring at 0.114 on (`rig.py`), and its mouth is closed by a cap at 0.150 (`tops.py`). The skin starts
# a little behind that cap, so that no skin shows inside the sleeve: seen from the front, the mouth of the
# far sleeve of somebody with the hands on the table read as a hole in the shirt.
ARM_MID_FROM_S = 0.138
LEG_MID_BELOW_Z = 0.50      # thigh faces below this height are "leg_mid"
ARMS_COVERED: Tuple[str, ...] = ("arm_upper", "arm_mid", "arm_lower")
LEGS_COVERED: Tuple[str, ...] = ("leg_upper", "leg_mid", "leg_lower")
# Parts that leave arm or leg skin visible. The baked single-file export cannot show that skin.
SKIN_REGION_ONLY: Tuple[str, ...] = ("tshirt_basic", "shorts_relaxed")
HIPS_TOP_Z = 0.725      # canonical waistline: trunk faces below it belong to the bottoms ("hips"), not the top
REGION_U_STEPS = 16     # region id -> u = (id + 0.5) / REGION_U_STEPS, room for 16 regions


def region_u(region_id: int) -> float:
    return (region_id + 0.5) / REGION_U_STEPS


DEPS_BODY: Tuple[str, ...] = ("body",)
DEPS_BODY_HEAD: Tuple[str, ...] = ("body", "head")
DEPS_HEAD_FACE: Tuple[str, ...] = ("head", "face")

# Czech labels for the creator UI. Unknown preset ids fall back to the id itself.
AXIS_LABELS: Dict[str, Dict[str, str]] = {
    "body": {"hero": "Střední", "slim": "Štíhlá", "stocky": "Statná",
             "female": "Střední", "female_slim": "Štíhlá", "female_stocky": "Statná"},
    "head": {"hero": "Základní", "round": "Kulatá", "long": "Dlouhá", "pear": "Hruška", "egg": "Vejce",
             "wide": "Široká"},
    "face": {"hero": "Základní", "big_eyes": "Velké oči", "small_close": "Malé oči u sebe",
             "wide_mouth": "Široká ústa"},
}

# Slots in creator order. `none_id` is the choice that builds nothing; `deps` is the default for its pieces.
SLOTS: List[Dict[str, Any]] = [
    {"id": "hair", "label": "Vlasy", "deps": DEPS_HEAD_FACE, "none_id": "bald", "default": "hair_short"},
    {"id": "hat", "label": "Čepice", "deps": DEPS_HEAD_FACE, "none_id": "none", "default": "none"},
    {"id": "glasses", "label": "Brýle", "deps": DEPS_HEAD_FACE, "none_id": "none", "default": "none"},
    {"id": "top", "label": "Vršek", "deps": DEPS_BODY, "none_id": "", "default": "hoodie_basic"},
    {"id": "bottoms", "label": "Kalhoty", "deps": DEPS_BODY, "none_id": "", "default": "sweatpants_relaxed"},
    {"id": "shoes", "label": "Boty", "deps": DEPS_BODY, "none_id": "", "default": "sneakers_chunky"},
]

# colors: material name -> appearance colour key, [key, darken] for a darker shade of that colour,
#         (a negative darken lightens instead), or None for a material that keeps the colour authored
#         in Blender.
# hides : body regions covered by the part.
# pieces: extra files split off the part: piece name -> {"objects": [...], "deps": (...)}.
PART_INFO: Dict[str, Dict[str, Dict[str, Any]]] = {
    "hair": {
        "bald": {"label": "Bez vlasů"},
        "hair_short": {"label": "Krátké", "colors": {"Mat_Hair": "hair_color"}},
        "hair_fringe": {"label": "Ofina", "colors": {"Mat_Hair": "hair_color"}},
        "hair_curly": {"label": "Husté", "colors": {"Mat_Hair": "hair_color"}},
        # hides_head: nodes of the head file that the part covers (Godot hides them while it is worn).
        "hair_bob": {"label": "Mikádo", "colors": {"Mat_Hair": "hair_color"},
                     "hides_head": ["Char_Ear_L", "Char_Ear_R"]},
        "hair_ponytail": {"label": "Culík",
                          "colors": {"Mat_Hair": "hair_color", "Mat_HairTie": ["hair_color", 0.55]}},
        "hair_bun": {"label": "Drdol", "colors": {"Mat_Hair": "hair_color"}},
        "hair_receding": {"label": "Kouty", "colors": {"Mat_Hair": "hair_color"}},
        "hair_horseshoe": {"label": "Věnec", "colors": {"Mat_Hair": "hair_color"}},
        # Thin band worn under every hat instead of the chosen hairstyle; not offered in the creator.
        "hair_short_cap": {"label": "Pod čepici", "colors": {"Mat_Hair": "hair_color"}, "selectable": False},
    },
    "hat": {
        "none": {"label": "Bez čepice"},
        "cap_classic": {
            "label": "Kšiltovka",
            "colors": {"Mat_CapFront": "hat_color_primary", "Mat_CapDark": "hat_color_secondary"},
            "under_hair": "hair_short_cap",
        },
        "beanie": {
            "label": "Kulich",
            "colors": {"Mat_BeanieMain": "hat_color_primary", "Mat_BeanieCuff": "hat_color_secondary"},
            "under_hair": "hair_short_cap",
        },
    },
    "glasses": {
        "none": {"label": "Bez brýlí"},
        "glasses_round": {"label": "Kulaté", "colors": {"Mat_GlassesFrame": "glasses_color"}},
    },
    "top": {
        "hoodie_basic": {
            "label": "Mikina",
            "colors": {
                "Mat_Hoodie": "hoodie_color",
                "Mat_HoodiePocketInner": ["hoodie_color", 0.66],
                "Mat_HoodieDrawstring": "hoodie_accent_color",
            },
            "hides": ["torso", *ARMS_COVERED],
            "pieces": {"hood": {"objects": ["Outfit_Hoodie_Hood"], "deps": DEPS_BODY_HEAD}},
        },
        "sweater_crew": {
            "label": "Svetr",
            "colors": {"Mat_Sweater": "hoodie_color", "Mat_SweaterRib": "hoodie_accent_color"},
            "hides": ["torso", *ARMS_COVERED],
        },
        "tshirt_basic": {
            "label": "Tričko",
            "colors": {"Mat_Tshirt": "hoodie_color", "Mat_TshirtTrim": "hoodie_accent_color"},
            "hides": ["torso", "arm_upper"],
        },
        "tee_long": {
            "label": "Dvoubarevné triko",
            "colors": {"Mat_TeeLong": "hoodie_color", "Mat_TeeLongSleeve": "hoodie_accent_color"},
            "hides": ["torso", *ARMS_COVERED],
        },
        # The policeman's jacket (the end of the evening): its colours are its own; not offered in the creator.
        "jacket_police": {
            "label": "Policejní bunda",
            "colors": {"Mat_PoliceHiVis": None, "Mat_PoliceNavy": None, "Mat_PoliceReflex": None},
            "hides": ["torso", *ARMS_COVERED],
            "selectable": False,
        },
    },
    "bottoms": {
        "sweatpants_relaxed": {
            "label": "Tepláky",
            "colors": {"Mat_Sweatpants": "pants_color", "Mat_Socks": None},
            "hides": ["hips", *LEGS_COVERED],
        },
        "jeans_straight": {
            "label": "Džíny",
            "colors": {"Mat_Jeans": "pants_color", "Mat_JeansCuff": ["pants_color", -0.30], "Mat_Socks": None},
            "hides": ["hips", *LEGS_COVERED],
        },
        "shorts_relaxed": {
            "label": "Kraťasy",
            "colors": {"Mat_Shorts": "pants_color", "Mat_Socks": None},
            "hides": ["hips", "leg_upper"],
        },
    },
    "shoes": {
        "sneakers_chunky": {
            "label": "Tenisky",
            "colors": {
                "Mat_SneakerUpper": "shoe_primary_color",
                "Mat_SneakerSole": "shoe_sole_color",
                "Mat_HoodieDrawstring": "hoodie_accent_color",     # laces share the drawstring material
            },
            "hides": ["foot"],
        },
        "plimsolls": {
            "label": "Plátěnky",
            "colors": {
                "Mat_PlimsollUpper": "shoe_primary_color",
                "Mat_PlimsollSole": "shoe_sole_color",
                "Mat_PlimsollLace": "shoe_sole_color",
            },
            "hides": ["foot"],
        },
        "slippers": {
            "label": "Bačkory",
            "colors": {
                "Mat_SlipperUpper": "shoe_primary_color",
                "Mat_SlipperSole": ["shoe_primary_color", 0.45],
                "Mat_SlipperTrim": "shoe_sole_color",
            },
            "hides": ["foot"],
        },
    },
}

# Always-on colour channels of the body and head files.
BASE_COLORS: Dict[str, Any] = {
    "Mat_Skin": "skin_color",
    "Mat_MouthInner": ["skin_color", 0.66],
    "Mat_Brow": ["hair_color", 0.18],
    "Mat_Lash": ["hair_color", 0.60],
    "Mat_Wrinkle": ["skin_color", 0.30],
    "Mat_EyeWhite": None,
    "Mat_EyePupil": None,
}


def part_file(slot: str, part_id: str, piece: str, deps: Tuple[str, ...]) -> str:
    """File pattern of one piece, relative to the parts folder; `{body}`, `{head}`, `{face}` are filled in later."""
    stem = part_id if not piece else f"{part_id}.{piece}"
    return f"{slot}/{stem}__" + "_".join("{" + d + "}" for d in deps) + ".glb"


BODY_FILE = "body/body__{body}.glb"
HEAD_FILE = "head/head__{head}_{face}.glb"
