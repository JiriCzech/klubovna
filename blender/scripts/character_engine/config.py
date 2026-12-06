"""Parametric proportion & shading specification for Klubovna characters."""

from dataclasses import dataclass, fields
from typing import Any, Dict, Optional, Tuple


@dataclass
class CharacterSpec:
    """Complete parametric dimensions (in meters, 1 unit = 1 m) and material colors.

    Calibrated 1:1 to `docs/references/character_turnaround_ref.webp` (~4.2 heads bare /
    ~4.3 heads with cap, bare-head height 1.58 m) with ~1.5-2.0 cm slimmer torso/limb
    volume under future modular hoodie, sweatpants, and sneakers (Task #04).
    """

    name: str = "Char_Base_v1"

    # Overall vertical landmarks (Z in meters, soles flat at Z = 0.0)
    total_height: float = 1.580
    chin_z: float = 1.202
    head_crown_z: float = 1.580        # Head height = 0.378 m -> ~4.18 bare / ~4.32 with cap
    shoulder_z: float = 1.150
    armpit_z: float = 1.035
    waist_z: float = 0.855
    crotch_z: float = 0.675
    hip_joint_z: float = 0.695
    knee_z: float = 0.388
    ankle_z: float = 0.088
    sole_z: float = 0.000

    # Head dimensions (plush cylindrical Vinyl-Toy / Bean capsule, full cheeks & jaw)
    head_half_width: float = 0.162     # Full head width ~0.324 m (excluding ears)
    head_half_depth: float = 0.148     # Full head depth ~0.296 m (excluding nose)
    cheek_fullness: float = 0.015      # Plush lower-cheek & rounded jaw fullness
    eye_z: float = 1.352               # Vertical eye center
    eye_spacing_half: float = 0.058    # Half inter-pupillary distance (0.116 m total)
    eye_radius: float = 0.0355         # Expressive spherical eyeballs (diameter ~7.1 cm)
    eye_center_y: float = -0.1105      # 3.5 mm deeper (v1b): eyes sit in the sockets, not glued on
    pupil_angle_deg: float = 15.5      # Crisp dark pupil (~30% of visible sclera width)
    socket_depth: float = 0.0170       # Smooth shallow socket depression

    # Eyebrows & facial features
    brow_thickness: float = 0.0200
    brow_width: float = 0.084
    brow_tilt_deg: float = 15.5        # Focused/suspicious inward Klubovna slant
    brow_embed: float = 0.40           # Fraction of brow thickness above skin (rest buried -> no gap)

    # Separate soft elongated teardrop/pear nose (Char_Nose), higher than wide
    nose_width: float = 0.031          # Narrower than height (soft pear/teardrop proportions)
    nose_height: float = 0.046         # Vertically elongated matching character_turnaround_ref
    nose_protrusion: float = 0.019     # Soft rounded vinyl profile (not a sharp horizontal peg)
    nose_drop: float = 0.022           # Nose apex center sits cleanly in lower half between eyes
    nose_flare: float = 0.62           # Kept for backwards config compatibility

    # Sculpted C-shaped ear pinna (Char_Ear_L/R) - brow-to-nose height, soft rounded half-oval
    ear_height: float = 0.094          # Evaluates to Z ~ 1.324 .. 1.410 m (unchanged from v1d)
    ear_thickness: float = 0.023       # Plump vinyl helix rim readable from side & front
    ear_depth_back: float = 0.045      # Rounded C-pinna behind attachment line
    ear_depth_front: float = 0.022     # Deep buried front root into narrower upper temple
    ear_yaw_deg: float = 16.0          # Hugs snugly to head in front view while concha faces -Y
    ear_roll_deg: float = 10.5         # Gentle \/ flare (+2.0..+3.5 mm) with round upper apex
    ear_tilt_back_deg: float = 9.0     # Natural anatomical Y-Z tilt (unchanged from v1d)
    ear_center_z: float = 1.367        # Unchanged from v1d -> top near brow, lobe at nose
    ear_front_y: float = 0.008         # Behind vertical head midline (unchanged from v1d)
    ear_concha_depth: float = 0.0145   # Clear soft-shaded inner bowl inside plump C-helix
    ear_burial: float = 0.0085         # Snug compact vinyl ear placement against skull

    # Eyelid rest (open) elevation of the shell front edge - fully buried in the head
    eyelid_rest_upper_deg: float = 100.0
    eyelid_rest_lower_deg: float = -100.0
    mouth_z: float = 1.274
    mouth_width: float = 0.056

    # Torso & limb proportions (stout bean silhouette, ~1.5-2 cm slimmer than baggy clothes)
    shoulder_half_width: float = 0.168
    chest_half_width: float = 0.162
    waist_half_width: float = 0.158
    hip_half_width: float = 0.160
    torso_half_depth: float = 0.115
    neck_radius_x: float = 0.078
    neck_radius_y: float = 0.074

    # Arms (A-pose ~33 deg from vertical, 38 deg natural wrist pronation) & big Vinyl hands
    arm_angle_deg: float = 33.0
    wrist_pronation_deg: float = 38.0
    upper_arm_length: float = 0.195
    forearm_length: float = 0.185
    upper_arm_radius: float = 0.055
    elbow_radius: float = 0.051
    wrist_radius_y: float = 0.045
    wrist_radius_thick: float = 0.036
    palm_length: float = 0.084
    palm_half_width: float = 0.055
    palm_half_thick: float = 0.024
    finger_base_length: float = 0.066

    # Opposable Vinyl-Toy thumb & palmar thenar pad (Task #05d + refined proportions Task #05h/v1i)
    thenar_pad_fullness: float = 0.0090   # Soft balanced palmar-radial mound near wrist (smooth LBS blend)
    thumb_abduct_deg: float = 38.5        # Rest A-pose radial abduction (~35-42 deg outward)
    thumb_pitch_palmar_deg: float = 27.0  # Smooth rest palmar pitch (zero inner-web fold crease)
    thumb_oppose_deg: float = 46.0        # Opposition roll (~40-50 deg) aiming thumb pad at index/middle
    thumb_prox_radius: float = 0.0136     # Refined slimmed proximal thumb (~1.14x vs index shaft, -18% vs v1h)
    thumb_dist_radius: float = 0.0124     # Refined sleek distal thumb pad (~1.14x vs index distal, -22% vs v1h)

    # Legs & feet (sturdy column legs, smooth groin arch, chunky flat-soled feet on Z = 0.0)
    leg_spacing_half: float = 0.088
    thigh_radius: float = 0.072
    knee_radius: float = 0.062
    calf_radius: float = 0.063
    ankle_radius: float = 0.049
    foot_width_half: float = 0.059
    foot_heel_y: float = 0.056
    foot_toe_y: float = -0.170

    # Subdivision Surface levels
    subd_viewport: int = 2
    subd_render: int = 2

    # Colors in sRGB (converted to scene-linear inside materials.py)
    skin_srgb: Tuple[float, float, float] = (0.89, 0.69, 0.56)
    eye_white_srgb: Tuple[float, float, float] = (0.95, 0.94, 0.92)
    eye_pupil_srgb: Tuple[float, float, float] = (0.13, 0.08, 0.06)
    brow_srgb: Tuple[float, float, float] = (0.28, 0.17, 0.10)
    mouth_inner_srgb: Tuple[float, float, float] = (0.30, 0.15, 0.12)

    @property
    def head_height(self) -> float:
        return self.head_crown_z - self.chin_z

    @property
    def head_ratio(self) -> float:
        return self.total_height / self.head_height


# CharacterSpec fields that only shape detached facial features or colors. They may differ per NPC because the
# canonical build stays consistent with the rig when they change. Every other CharacterSpec field is a canonical
# proportion landmark: rig, weights, masks and garments are tuned to it, so per-NPC proportions go through
# `MorphSpec` instead (see `morph.py`). Extend this list only after the harness verifies the field.
FEATURE_FIELDS: Tuple[str, ...] = (
    "skin_srgb",
    "eye_white_srgb",
    "eye_pupil_srgb",
    "brow_srgb",
    "mouth_inner_srgb",
    "pupil_angle_deg",
    "nose_width",
    "nose_height",
    "nose_protrusion",
    "nose_drop",
    "brow_thickness",
    "brow_width",
    "brow_tilt_deg",
)


def make_canonical_spec(overrides: Optional[Dict[str, Any]] = None) -> "CharacterSpec":
    """Reference `CharacterSpec` with only whitelisted feature fields overridden; rejects proportion fields."""
    overrides = dict(overrides or {})
    bad = sorted(k for k in overrides if k not in FEATURE_FIELDS)
    if bad:
        raise ValueError(
            f"CharacterSpec fields {bad} are canonical proportions; change proportions with MorphSpec instead"
        )
    return CharacterSpec(**overrides)


@dataclass
class MorphSpec:
    """Per-NPC proportion morph applied after the canonical build (all factors relative to the hero, 1.0 = hero).

    Each factor scales one or more rest bones in their own bone frame (X = width, Y = length, Z = depth).
    Meshes follow through their skin weights, so body, garments, bones and shape keys stay consistent.
    """

    name: str = "hero"

    # Head (Head bone frame: X width, Y height, Z depth) + taper shape
    head_width: float = 1.0
    head_height: float = 1.0
    head_depth: float = 1.0
    head_jaw: float = 0.0          # + wider lower face (pear), - narrower jaw; fraction of width at chin level
    head_crown: float = 0.0        # + wider crown (egg / brainy), - narrower crown; fraction at crown level
    neck_length: float = 1.0
    neck_thickness: float = 1.0

    # Facial features: local deformations of the canonical face (skin, sockets, face bones, shape keys together)
    eye_size: float = 1.0          # eyeball + socket + lids, 0.8 .. 1.25
    eye_spacing: float = 1.0       # distance between the eyes, 0.8 .. 1.25
    ear_size: float = 1.0          # uniform ear scale around its root, 0.7 .. 1.4
    mouth_width: float = 1.0       # mouth slit and all mouth shape keys, 0.7 .. 1.5

    # Torso (Hips / Spine / Chest)
    torso_width: float = 1.0
    torso_depth: float = 1.0
    torso_length: float = 1.0
    belly: float = 1.0             # extra depth on Spine (and half on Hips)
    shoulder_width: float = 1.0    # clavicle length (moves arms outward)

    # Limbs
    arm_length: float = 1.0
    arm_thickness: float = 1.0
    leg_length: float = 1.0
    leg_thickness: float = 1.0
    hand_size: float = 1.0
    foot_size: float = 1.0

    # Body shape: local fields on the body skin in canonical space (`morph.BodyShape`), 0 = the hero's shape.
    # Garments follow them through the skin. Female bodies use all three.
    bust: float = 0.0              # a fuller chest front (two broad mounds), 1.0 = 4.5 cm forward
    waist: float = 0.0             # torso narrower around the waist line, 1.0 = 15 % narrower
    hips: float = 0.0              # pelvis and thigh tops wider, seat fuller, 1.0 = 19 % wider

    def is_identity(self) -> bool:
        for f in fields(self):
            if f.name == "name":
                continue
            neutral = 0.0 if f.name in ZERO_NEUTRAL_FIELDS else 1.0
            if getattr(self, f.name) != neutral:
                return False
        return True


# MorphSpec fields whose neutral value is 0.0 (offsets and field strengths); all other factors are neutral at 1.0.
ZERO_NEUTRAL_FIELDS: Tuple[str, ...] = ("head_jaw", "head_crown", "bust", "waist", "hips")


@dataclass
class OutfitSpec:
    """Modular wardrobe slot IDs and sRGB colors aligned with Godot CharacterAppearance."""

    preset_name: str = "preset_grey_hoodie"

    # Slot IDs (aligned 1:1 with Godot CharacterAppearance resource fields)
    # hair_id: bald | hair_short | hair_fringe | hair_curly (hair_short_cap = legacy name of hair_short)
    # hat_id: none | cap_classic | beanie        glasses_id: none | glasses_round
    hair_id: str = "hair_short_cap"
    hat_id: str = "cap_classic"
    glasses_id: str = "none"
    hoodie_id: str = "hoodie_basic"
    bottoms_id: str = "sweatpants_relaxed"
    shoes_id: str = "sneakers_chunky"

    # sRGB colors calibrated to character_turnaround_ref.webp, target_lookdev.jpg & preset_grey_hoodie.tres
    hoodie_srgb: Tuple[float, float, float] = (0.34, 0.37, 0.42)
    hoodie_drawstring_srgb: Tuple[float, float, float] = (0.64, 0.65, 0.66)
    sweatpants_srgb: Tuple[float, float, float] = (0.21, 0.21, 0.22)
    cap_front_srgb: Tuple[float, float, float] = (0.85, 0.84, 0.80)
    cap_dark_srgb: Tuple[float, float, float] = (0.27, 0.29, 0.33)
    hair_srgb: Tuple[float, float, float] = (0.35, 0.22, 0.14)
    beanie_main_srgb: Tuple[float, float, float] = (0.62, 0.24, 0.20)
    beanie_cuff_srgb: Tuple[float, float, float] = (0.85, 0.84, 0.80)
    glasses_frame_srgb: Tuple[float, float, float] = (0.10, 0.10, 0.11)
    sneaker_upper_srgb: Tuple[float, float, float] = (0.37, 0.38, 0.39)
    sneaker_sole_srgb: Tuple[float, float, float] = (0.84, 0.82, 0.76)
    socks_srgb: Tuple[float, float, float] = (0.78, 0.77, 0.73)

    # Subdivision levels for wardrobe meshes
    subd_viewport: int = 2
    subd_render: int = 2



def make_outfit_spec(overrides: Optional[Dict[str, Any]] = None) -> "OutfitSpec":
    """`OutfitSpec` with the given fields overridden; unknown field names are an error, colors become tuples."""
    overrides = dict(overrides or {})
    known = {f.name for f in fields(OutfitSpec)}
    bad = sorted(k for k in overrides if k not in known)
    if bad:
        raise ValueError(f"Unknown OutfitSpec fields: {bad}")
    for key, value in overrides.items():
        if isinstance(value, list):
            overrides[key] = tuple(value)
    return OutfitSpec(**overrides)
