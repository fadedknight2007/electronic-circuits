"""Canonical v1 22-class definitions, taxonomy mapping, and label remap tables.

Class order strictly matches SPEC_VISION_ONDEVICE.md (version 1, IDs 0..21).
"""

from __future__ import annotations

import json
from pathlib import Path

CLASSES: tuple[str, ...] = (
    "resistor_h",
    "resistor_v",
    "vsrc_up",
    "vsrc_right",
    "vsrc_down",
    "vsrc_left",
    "isrc_up",
    "isrc_right",
    "isrc_down",
    "isrc_left",
    "dvsrc_up",
    "dvsrc_right",
    "dvsrc_down",
    "dvsrc_left",
    "disrc_up",
    "disrc_right",
    "disrc_down",
    "disrc_left",
    "ground",
    "junction",
    "text",
    "unsupported",
)

NUM_CLASSES: int = len(CLASSES)
assert NUM_CLASSES == 22

CLASS_TO_ID: dict[str, int] = {name: idx for idx, name in enumerate(CLASSES)}
ID_TO_CLASS: dict[int, str] = {idx: name for idx, name in enumerate(CLASSES)}

UNSUPPORTED_ID: int = CLASS_TO_ID["unsupported"]
GROUND_ID: int = CLASS_TO_ID["ground"]
JUNCTION_ID: int = CLASS_TO_ID["junction"]
TEXT_ID: int = CLASS_TO_ID["text"]

DIRECTIONAL_PREFIXES: tuple[str, ...] = ("vsrc", "isrc", "dvsrc", "disrc")
DIRECTIONS: tuple[str, ...] = ("up", "right", "down", "left")
DIRECTIONAL_CLASSES: tuple[str, ...] = tuple(
    f"{p}_{d}" for p in DIRECTIONAL_PREFIXES for d in DIRECTIONS
)

# Future Circuits-2 & Electronics-1 fine-grained subtypes mapped to `unsupported` (21) in v1.
UNSUPPORTED_SUBTYPES: tuple[str, ...] = (
    "capacitor_h",
    "capacitor_v",
    "inductor_h",
    "inductor_v",
    "ac_vsrc",
    "switch",
    "opamp",
    "diode",
    "zener",
    "bjt_npn",
    "bjt_pnp",
    "mosfet_n",
    "mosfet_p",
)

# Explicit mapping tables by class name.
# NOTE: `ground` has NO valid rotation or flip transform in v1.
ROT90_CW: dict[str, str] = {
    "resistor_h": "resistor_v",
    "resistor_v": "resistor_h",
    "vsrc_up": "vsrc_right",
    "vsrc_right": "vsrc_down",
    "vsrc_down": "vsrc_left",
    "vsrc_left": "vsrc_up",
    "isrc_up": "isrc_right",
    "isrc_right": "isrc_down",
    "isrc_down": "isrc_left",
    "isrc_left": "isrc_up",
    "dvsrc_up": "dvsrc_right",
    "dvsrc_right": "dvsrc_down",
    "dvsrc_down": "dvsrc_left",
    "dvsrc_left": "dvsrc_up",
    "disrc_up": "disrc_right",
    "disrc_right": "disrc_down",
    "disrc_down": "disrc_left",
    "disrc_left": "disrc_up",
    "junction": "junction",
    "text": "text",
    "unsupported": "unsupported",
}

HFLIP: dict[str, str] = {
    "resistor_h": "resistor_h",
    "resistor_v": "resistor_v",
    "vsrc_up": "vsrc_up",
    "vsrc_right": "vsrc_left",
    "vsrc_down": "vsrc_down",
    "vsrc_left": "vsrc_right",
    "isrc_up": "isrc_up",
    "isrc_right": "isrc_left",
    "isrc_down": "isrc_down",
    "isrc_left": "isrc_right",
    "dvsrc_up": "dvsrc_up",
    "dvsrc_right": "dvsrc_left",
    "dvsrc_down": "dvsrc_down",
    "dvsrc_left": "dvsrc_right",
    "disrc_up": "disrc_up",
    "disrc_right": "disrc_left",
    "disrc_down": "disrc_down",
    "disrc_left": "disrc_right",
    "junction": "junction",
    "text": "text",
    "unsupported": "unsupported",
}

VFLIP: dict[str, str] = {
    "resistor_h": "resistor_h",
    "resistor_v": "resistor_v",
    "vsrc_up": "vsrc_down",
    "vsrc_right": "vsrc_right",
    "vsrc_down": "vsrc_up",
    "vsrc_left": "vsrc_left",
    "isrc_up": "isrc_down",
    "isrc_right": "isrc_right",
    "isrc_down": "isrc_up",
    "isrc_left": "isrc_left",
    "dvsrc_up": "dvsrc_down",
    "dvsrc_right": "dvsrc_right",
    "dvsrc_down": "dvsrc_up",
    "dvsrc_left": "dvsrc_left",
    "disrc_up": "disrc_down",
    "disrc_right": "disrc_right",
    "disrc_down": "disrc_up",
    "disrc_left": "disrc_left",
    "junction": "junction",
    "text": "text",
    "unsupported": "unsupported",
}

ROT90_CW_ID: dict[int, int] = {CLASS_TO_ID[k]: CLASS_TO_ID[v] for k, v in ROT90_CW.items()}
HFLIP_ID: dict[int, int] = {CLASS_TO_ID[k]: CLASS_TO_ID[v] for k, v in HFLIP.items()}
VFLIP_ID: dict[int, int] = {CLASS_TO_ID[k]: CLASS_TO_ID[v] for k, v in VFLIP.items()}

# Complete fine-grained raw subtype -> v1 22-class ID mapping.
TAXONOMY_V1_22: dict[str, int] = {
    **CLASS_TO_ID,
    **{subtype: UNSUPPORTED_ID for subtype in UNSUPPORTED_SUBTYPES},
}


def remap_label(label: str, transform: str) -> str:
    """Remap a class name under 'rot90_cw', 'hflip', or 'vflip'.

    Raises ValueError for 'ground' (no valid transform in v1) or unknown inputs.
    """
    if label == "ground":
        raise ValueError("Class 'ground' has no valid rotation or flip transform in v1.")
    if transform == "rot90_cw":
        table = ROT90_CW
    elif transform == "hflip":
        table = HFLIP
    elif transform == "vflip":
        table = VFLIP
    else:
        raise ValueError(f"Unknown transform: {transform!r}")
    if label not in table:
        raise ValueError(f"Unknown or unmappable class: {label!r}")
    return table[label]


def remap_id(class_id: int, transform: str) -> int:
    """Remap a v1 class ID (0..21) under 'rot90_cw', 'hflip', or 'vflip'."""
    if class_id not in ID_TO_CLASS:
        raise ValueError(f"Invalid class ID: {class_id!r}")
    return CLASS_TO_ID[remap_label(ID_TO_CLASS[class_id], transform)]


def map_subtype_to_v1_id(subtype: str) -> int:
    """Map a fine-grained raw subtype to its v1 22-class ID (0..21)."""
    if subtype not in TAXONOMY_V1_22:
        raise ValueError(f"Unknown raw subtype not in taxonomy_v1_22: {subtype!r}")
    return TAXONOMY_V1_22[subtype]


def load_classes_json(path: Path | None = None) -> dict:
    p = path or Path(__file__).with_name("classes.json")
    return json.loads(p.read_text(encoding="utf-8"))


def load_taxonomy_json(path: Path | None = None) -> dict:
    p = path or Path(__file__).with_name("taxonomy_v1_22.json")
    return json.loads(p.read_text(encoding="utf-8"))
