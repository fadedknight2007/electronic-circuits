"""Explicit unit and pixel tests for v1 22-class remap tables and taxonomy."""

from __future__ import annotations

import math

import cv2
import numpy as np
import pytest

from classes import (
    CLASS_TO_ID,
    CLASSES,
    HFLIP,
    ROT90_CW,
    TAXONOMY_V1_22,
    UNSUPPORTED_ID,
    UNSUPPORTED_SUBTYPES,
    VFLIP,
    load_classes_json,
    load_taxonomy_json,
    remap_label,
)
from generate_synthetic import render_isolated_symbol


def test_classes_json_and_taxonomy_match_spec() -> None:
    expected = (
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
    assert CLASSES == expected
    cjson = load_classes_json()
    assert cjson["num_classes"] == 22
    assert [(c["id"], c["name"]) for c in cjson["classes"]] == list(enumerate(expected))
    assert cjson["remaps"]["rot90_cw"] == ROT90_CW
    assert cjson["remaps"]["hflip"] == HFLIP
    assert cjson["remaps"]["vflip"] == VFLIP

    tjson = load_taxonomy_json()
    assert tjson["mapping"] == TAXONOMY_V1_22
    assert len(UNSUPPORTED_SUBTYPES) == 13
    for st in UNSUPPORTED_SUBTYPES:
        assert tjson["mapping"][st] == UNSUPPORTED_ID == 21
    for i, name in enumerate(expected):
        assert tjson["mapping"][name] == i


def test_rot90_cw_every_entry_explicitly() -> None:
    expected = {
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
    assert ROT90_CW == expected
    assert "ground" not in ROT90_CW
    for src, dst in expected.items():
        assert remap_label(src, "rot90_cw") == dst


def test_hflip_every_entry_explicitly() -> None:
    expected = {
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
    assert HFLIP == expected
    assert "ground" not in HFLIP
    for src, dst in expected.items():
        assert remap_label(src, "hflip") == dst


def test_vflip_every_entry_explicitly() -> None:
    expected = {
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
    assert VFLIP == expected
    assert "ground" not in VFLIP
    for src, dst in expected.items():
        assert remap_label(src, "vflip") == dst


def test_ground_has_no_valid_transform() -> None:
    for tfm in ("rot90_cw", "hflip", "vflip"):
        with pytest.raises(ValueError, match="ground"):
            remap_label("ground", tfm)


def _dark_quadrant_counts(img_bgr: np.ndarray, bbox: list[float]) -> dict[str, int]:
    """Count dark interior ink pixels in the 4 inner halves (excluding outer contour)."""
    gray = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2GRAY)
    x, y, bw, bh = bbox
    cx = int(round(x + bw * 0.5))
    cy = int(round(y + bh * 0.5))
    rx = int(round(bw * 0.34))
    ry = int(round(bh * 0.34))
    inner = gray[max(0, cy - ry):cy + ry, max(0, cx - rx):cx + rx]
    dark = (inner < 120).astype(np.uint8)
    h, w = dark.shape
    return {
        "top": int(dark[: h // 2, :].sum()),
        "bottom": int(dark[h // 2 :, :].sum()),
        "left": int(dark[:, : w // 2].sum()),
        "right": int(dark[:, w // 2 :].sum()),
    }


def _dominant_side_pair(counts: dict[str, int], axis: str) -> str:
    if axis == "vertical":
        return "top" if counts["top"] > counts["bottom"] else "bottom"
    return "left" if counts["left"] > counts["right"] else "right"


def test_pixel_vsrc_up_rotations_and_flips() -> None:
    # The '+' symbol has MORE dark pixels than the '-' bar, so the '+' side always wins.
    img_up, bbox = render_isolated_symbol("vsrc_up", size=240, seed=7, stroke_width=4, variant="circle")
    assert _dominant_side_pair(_dark_quadrant_counts(img_up, bbox), "vertical") == "top"

    img_r90 = cv2.rotate(img_up, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_up", "rot90_cw") == "vsrc_right"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r90, bbox), "horizontal") == "right"

    img_r180 = cv2.rotate(img_r90, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_right", "rot90_cw") == "vsrc_down"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r180, bbox), "vertical") == "bottom"

    img_r270 = cv2.rotate(img_r180, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_down", "rot90_cw") == "vsrc_left"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r270, bbox), "horizontal") == "left"

    img_vflip = cv2.flip(img_up, 0)
    assert remap_label("vsrc_up", "vflip") == "vsrc_down"
    assert _dominant_side_pair(_dark_quadrant_counts(img_vflip, bbox), "vertical") == "bottom"

    img_hflip_up = cv2.flip(img_up, 1)
    assert remap_label("vsrc_up", "hflip") == "vsrc_up"
    assert _dominant_side_pair(_dark_quadrant_counts(img_hflip_up, bbox), "vertical") == "top"

    img_hflip_right = cv2.flip(img_r90, 1)
    assert remap_label("vsrc_right", "hflip") == "vsrc_left"
    assert _dominant_side_pair(_dark_quadrant_counts(img_hflip_right, bbox), "horizontal") == "left"


def test_pixel_isrc_up_rotations_and_flips() -> None:
    # The filled arrowhead has MORE dark pixels than the arrow shaft tail.
    img_up, bbox = render_isolated_symbol("isrc_up", size=240, seed=11, stroke_width=4)
    assert _dominant_side_pair(_dark_quadrant_counts(img_up, bbox), "vertical") == "top"

    img_r90 = cv2.rotate(img_up, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("isrc_up", "rot90_cw") == "isrc_right"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r90, bbox), "horizontal") == "right"

    img_r180 = cv2.rotate(img_r90, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("isrc_right", "rot90_cw") == "isrc_down"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r180, bbox), "vertical") == "bottom"

    img_r270 = cv2.rotate(img_r180, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("isrc_down", "rot90_cw") == "isrc_left"
    assert _dominant_side_pair(_dark_quadrant_counts(img_r270, bbox), "horizontal") == "left"

    img_vflip = cv2.flip(img_up, 0)
    assert remap_label("isrc_up", "vflip") == "isrc_down"
    assert _dominant_side_pair(_dark_quadrant_counts(img_vflip, bbox), "vertical") == "bottom"

    img_hflip_up = cv2.flip(img_up, 1)
    assert remap_label("isrc_up", "hflip") == "isrc_up"
    assert _dominant_side_pair(_dark_quadrant_counts(img_hflip_up, bbox), "vertical") == "top"

    img_hflip_right = cv2.flip(img_r90, 1)
    assert remap_label("isrc_right", "hflip") == "isrc_left"
    assert _dominant_side_pair(_dark_quadrant_counts(img_hflip_right, bbox), "horizontal") == "left"


def _longer_plate_side(img_bgr: np.ndarray, bbox: list[float], axis: str) -> str:
    """Compare the span of the OUTERMOST plate on each side of a rotated battery symbol."""
    gray = cv2.cvtColor(img_bgr, cv2.COLOR_BGR2GRAY)
    x, y, bw, bh = bbox
    cx, cy = x + bw * 0.5, y + bh * 0.5
    half = max(bw, bh) * 0.5 + 2.0
    x0, y0 = max(0, int(math.floor(cx - half))), max(0, int(math.floor(cy - half)))
    x1, y1 = min(gray.shape[1], int(math.ceil(cx + half))), min(gray.shape[0], int(math.ceil(cy + half)))
    dark = gray[y0:y1, x0:x1] < 120
    # Exclude the narrow central wire leads by checking pixels inside the plate bands:
    # scan from each outer edge inward until hitting the first plate line (span > 10 px).
    if axis == "vertical":
        row_spans = []
        for r in range(dark.shape[0]):
            idx = np.flatnonzero(dark[r, :])
            row_spans.append(int(idx[-1] - idx[0] + 1) if idx.size else 0)
        top_band = [sp for sp in row_spans[: len(row_spans) // 2] if sp > 12]
        bot_band = [sp for sp in row_spans[len(row_spans) // 2 :] if sp > 12]
        top_plate = top_band[0]
        bot_plate = bot_band[-1]
        assert abs(top_plate - bot_plate) >= 8, f"Ambiguous outer plates: top={top_plate}, bot={bot_plate}"
        return "top" if top_plate > bot_plate else "bottom"

    col_spans = []
    for c in range(dark.shape[1]):
        idx = np.flatnonzero(dark[:, c])
        col_spans.append(int(idx[-1] - idx[0] + 1) if idx.size else 0)
    left_band = [sp for sp in col_spans[: len(col_spans) // 2] if sp > 12]
    right_band = [sp for sp in col_spans[len(col_spans) // 2 :] if sp > 12]
    left_plate = left_band[0]
    right_plate = right_band[-1]
    assert abs(left_plate - right_plate) >= 8, f"Ambiguous outer plates: left={left_plate}, right={right_plate}"
    return "left" if left_plate > right_plate else "right"


@pytest.mark.parametrize("variant", ["battery_2p", "battery_4p"])
def test_pixel_battery_vsrc_up_rotations_and_flips(variant: str) -> None:
    """Battery vsrc_up: longer thin plate (+) must follow every rot90_cw / hflip / vflip."""
    img_up, bbox = render_isolated_symbol("vsrc_up", size=240, seed=19, stroke_width=4, variant=variant)
    assert _longer_plate_side(img_up, bbox, "vertical") == "top"

    img_r90 = cv2.rotate(img_up, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_up", "rot90_cw") == "vsrc_right"
    assert _longer_plate_side(img_r90, bbox, "horizontal") == "right"

    img_r180 = cv2.rotate(img_r90, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_right", "rot90_cw") == "vsrc_down"
    assert _longer_plate_side(img_r180, bbox, "vertical") == "bottom"

    img_r270 = cv2.rotate(img_r180, cv2.ROTATE_90_CLOCKWISE)
    assert remap_label("vsrc_down", "rot90_cw") == "vsrc_left"
    assert _longer_plate_side(img_r270, bbox, "horizontal") == "left"

    img_vflip = cv2.flip(img_up, 0)
    assert remap_label("vsrc_up", "vflip") == "vsrc_down"
    assert _longer_plate_side(img_vflip, bbox, "vertical") == "bottom"

    img_hflip_up = cv2.flip(img_up, 1)
    assert remap_label("vsrc_up", "hflip") == "vsrc_up"
    assert _longer_plate_side(img_hflip_up, bbox, "vertical") == "top"

    img_hflip_right = cv2.flip(img_r90, 1)
    assert remap_label("vsrc_right", "hflip") == "vsrc_left"
    assert _longer_plate_side(img_hflip_right, bbox, "horizontal") == "left"
