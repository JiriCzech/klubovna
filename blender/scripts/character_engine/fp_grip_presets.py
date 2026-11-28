"""Reusable First-Person "Palm-Cradle" Grip Presets & Hand Socket Transforms (`fp_grip_presets.py`).

Engine-First data module shared between Blender LookDev (`preview_rig.py`) and Godot 4 Card & Table Engine.
All local bone rotations are XYZ Euler angles (degrees) relative to `Char_Armature` rest pose (Godot 4 LBS parity,
`use_deform_preserve_volume = False`), and item socket transforms are expressed directly in `RightHand` bone space
(suitable for `BoneAttachment3D` attached to `RightHand` in Godot 4.7.2).

Matched 1:1 against real photo references:
  - `docs/references/fp_ref_card.jpg`  (Cabo card `0.063 x 0.088 x 0.0012 m` in open right palm)
  - `docs/references/0fp_ref_phone.jpg` (Smartphone `0.074 x 0.152 x 0.009 m` in open right palm)
"""

import math
from typing import Any, Dict, Tuple
import bpy
from mathutils import Euler, Matrix, Quaternion, Vector


# 16:9 Seated First-Person Camera (`1280x720`, FOV ~65.5 deg horizontal = 28.0 mm on 36 mm sensor)
FP_CAMERA_PRESET: Dict[str, Any] = {
    "resolution": (1280, 720),
    "lens_mm": 28.0,
    "sensor_width_mm": 36.0,
    "horizontal_fov_deg": 65.47,
    "eye_location_m": (-0.025, -0.055, 1.085),
    "look_target_m": (-0.075, -0.880, 0.720),
    "clip_start_m": 0.03,
}


# Shared World-Space Palm-Cradle Arm Orientation (used by calibration & Godot IK target reference)
FP_PALM_CRADLE_WORLD_BASIS: Dict[str, Dict[str, Tuple[float, float, float]]] = {
    "LeftUpperArm": {"dir": (0.28, -0.10, -0.95), "dorsal": (0.86, -0.48, 0.16)},
    "LeftLowerArm": {"dir": (0.05, -0.82, -0.57), "dorsal": (0.65, 0.00, 0.76)},
    "RightUpperArm": {"dir": (-0.22, -0.78, -0.58), "dorsal": (-0.90, 0.08, 0.42)},
    "RightLowerArm": {"dir": (0.40, -0.81, 0.43), "dorsal": (-0.44, -0.74, -0.51)},
    "RightHand": {"dir": (0.55, -0.44, 0.71), "dorsal": (-0.24, -0.80, -0.55)},
}


# Verified Palm-Cradle Presets (updated from live Blender LBS calibration; zero-clipping guaranteed)
FP_GRIP_PRESETS: Dict[str, Dict[str, Any]] = {
    "palm_cradle_card": {
        "item_name": "Cabo_Card_12",
        "item_size_m": (0.063, 0.088, 0.0012),
        "reference_photo": "docs/references/fp_ref_card.jpg",
        "socket_bone": "RightHand",
        "arm_world_basis": {
            "RightUpperArm": {"dir": (-0.22, -0.78, -0.58), "dorsal": (-0.90, 0.08, 0.42)},
            "RightLowerArm": {"dir": (0.40, -0.81, 0.43), "dorsal": (-0.44, -0.74, -0.51)},
            "RightHand": {"dir": (0.55, -0.44, 0.71), "dorsal": (-0.24, -0.80, -0.55)},
        },
        # Local XYZ Euler rotations (degrees) relative to rest pose (calibrated under Godot 4 LBS parity!)
        "bone_rotations_deg": {
            "LeftUpperArm": (-16.787, 14.949, -23.466),
            "LeftLowerArm": (-10.955, 41.976, -43.908),
            "RightUpperArm": (-1.132, 15.393, 63.272),
            "RightLowerArm": (-54.100, 31.603, 9.243),
            "RightHand": (-17.876, 9.216, 7.166),
            "RightIndexProximal": (-22.0, 0.0, 0.0),
            "RightIndexIntermediate": (-46.0, 0.0, 0.0),
            "RightMiddleProximal": (-26.0, 0.0, 2.0),
            "RightMiddleIntermediate": (-50.0, 0.0, 0.0),
            "RightRingProximal": (-30.0, 0.0, 8.0),
            "RightRingIntermediate": (-54.0, 0.0, 0.0),
            "RightLittleProximal": (-42.0, 0.0, 20.0),
            "RightLittleIntermediate": (-60.0, 0.0, 0.0),
            "RightThumbProximal": (-4.0, 0.0, -4.0),
            "RightThumbDistal": (-8.0, 0.0, 0.0),
        },
        # Relative item transform in `RightHand` bone space (`m_hand_world.inverted() @ m_item_world`)
        "socket_in_hand": {
            "translation_m": (-0.02656, 0.08317, -0.05194),
            "rotation_euler_xyz_deg": (5.089, 177.015, 31.080),
            "rotation_quat_xyzw": (-0.266442, 0.962477, -0.035787, 0.036961),
        },
        "verified_metrics": {
            "clip_verts": 0,
            "cuff_clip_verts": 0,
            "thumb_right_edge_gap_mm": 1.11,
        },
    },
    "palm_cradle_phone": {
        "item_name": "Klubovna_Smartphone",
        "item_size_m": (0.074, 0.152, 0.009),
        "reference_photo": "docs/references/0fp_ref_phone.jpg",
        "socket_bone": "RightHand",
        "arm_world_basis": {
            "RightUpperArm": {"dir": (-0.22, -0.78, -0.58), "dorsal": (-0.90, 0.08, 0.42)},
            "RightLowerArm": {"dir": (0.40, -0.81, 0.43), "dorsal": (-0.44, -0.74, -0.51)},
            "RightHand": {"dir": (0.55, -0.44, 0.71), "dorsal": (-0.24, -0.80, -0.55)},
        },
        "bone_rotations_deg": {
            "LeftUpperArm": (-16.787, 14.949, -23.466),
            "LeftLowerArm": (-10.955, 41.976, -43.908),
            "RightUpperArm": (-1.132, 15.393, 63.272),
            "RightLowerArm": (-54.100, 31.603, 9.243),
            "RightHand": (-17.876, 9.216, 7.166),
            "RightIndexProximal": (-18.0, 0.0, 0.0),
            "RightIndexIntermediate": (-42.0, 0.0, 0.0),
            "RightMiddleProximal": (-22.0, 0.0, 2.0),
            "RightMiddleIntermediate": (-46.0, 0.0, 0.0),
            "RightRingProximal": (-26.0, 0.0, 7.0),
            "RightRingIntermediate": (-50.0, 0.0, 0.0),
            "RightLittleProximal": (-36.0, 0.0, 18.0),
            "RightLittleIntermediate": (-56.0, 0.0, 0.0),
            "RightThumbProximal": (12.0, 0.0, -6.0),
            "RightThumbDistal": (-14.0, 0.0, 0.0),
        },
        "socket_in_hand": {
            "translation_m": (-0.03578, 0.09540, -0.05498),
            "rotation_euler_xyz_deg": (5.022, 176.946, 31.653),
            "rotation_quat_xyzw": (-0.271240, 0.961146, -0.034879, 0.037557),
        },
        "verified_metrics": {
            "clip_verts": 0,
            "cuff_clip_verts": 0,
            "thumb_right_edge_gap_mm": 0.90,
        },
    },
}


def compute_hand_local_socket(arm_obj: bpy.types.Object, item_world_matrix: Matrix, bone_name: str = "RightHand") -> Dict[str, Any]:
    """Compute item transform relative to `bone_name` world pose matrix (`BoneAttachment3D` ready for Godot 4)."""
    pb = arm_obj.pose.bones[bone_name]
    hand_mw = arm_obj.matrix_world @ pb.matrix
    rel_mat = hand_mw.inverted() @ item_world_matrix
    loc = rel_mat.to_translation()
    eul = rel_mat.to_euler("XYZ")
    quat = rel_mat.to_quaternion()
    return {
        "translation_m": (round(loc.x, 5), round(loc.y, 5), round(loc.z, 5)),
        "rotation_euler_xyz_deg": (
            round(math.degrees(eul.x), 3),
            round(math.degrees(eul.y), 3),
            round(math.degrees(eul.z), 3),
        ),
        "rotation_quat_xyzw": (
            round(quat.x, 6),
            round(quat.y, 6),
            round(quat.z, 6),
            round(quat.w, 6),
        ),
    }


def extract_right_arm_rotations_deg(arm_obj: bpy.types.Object) -> Dict[str, Tuple[float, float, float]]:
    """Snapshot exact local XYZ Euler rotations (degrees) of all right-arm & finger pose bones."""
    bones = (
        "LeftUpperArm",
        "LeftLowerArm",
        "RightUpperArm",
        "RightLowerArm",
        "RightHand",
        "RightIndexProximal",
        "RightIndexIntermediate",
        "RightMiddleProximal",
        "RightMiddleIntermediate",
        "RightRingProximal",
        "RightRingIntermediate",
        "RightLittleProximal",
        "RightLittleIntermediate",
        "RightThumbProximal",
        "RightThumbDistal",
    )
    out: Dict[str, Tuple[float, float, float]] = {}
    for bname in bones:
        pb = arm_obj.pose.bones.get(bname)
        if pb is None:
            continue
        e = pb.rotation_euler
        out[bname] = (
            round(math.degrees(e.x), 3),
            round(math.degrees(e.y), 3),
            round(math.degrees(e.z), 3),
        )
    return out


def apply_fp_grip_preset(arm_obj: bpy.types.Object, preset_name: str) -> Matrix:
    """Apply a stored Palm-Cradle preset from `FP_GRIP_PRESETS` onto `arm_obj` and return item world matrix."""
    preset = FP_GRIP_PRESETS[preset_name]
    pbs = arm_obj.pose.bones
    for bname, deg_xyz in preset["bone_rotations_deg"].items():
        pb = pbs.get(bname)
        if pb is not None:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = Euler(
                (math.radians(deg_xyz[0]), math.radians(deg_xyz[1]), math.radians(deg_xyz[2])),
                "XYZ",
            )
    bpy.context.view_layer.update()

    sock = preset["socket_in_hand"]
    qx, qy, qz, qw = sock["rotation_quat_xyzw"]
    rel_mat = Quaternion((qw, qx, qy, qz)).to_matrix().to_4x4()
    rel_mat.translation = Vector(sock["translation_m"])
    hand_mw = arm_obj.matrix_world @ pbs[preset["socket_bone"]].matrix
    return hand_mw @ rel_mat
