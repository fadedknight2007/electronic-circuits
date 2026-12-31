"""Seeded synthetic circuit dataset generator (Phase 1, v1 22-class COCO).

Outputs (under `--out-dir`, default `ml/vision_detector/data`):
  - `<split>/images/<stem>.jpg`               native aspect-ratio images (NOT pre-letterboxed)
  - `<split>/wire_masks/<stem>.png`           wires-only binary mask (255 = wire ink)
  - `<split>/vision_input/<stem>.json`        ground-truth VisionInput v1 JSON
  - `<split>/annotations_coco.json`           standard 22-class COCO JSON (categories 0..21)
  - `<split>/raw_annotations.json`            fine-grained subtypes & metadata for future training
  - `samples_grid.png`                        visual review grid with color-coded v1 boxes
  - `crops_grid.png`                          >=8 nearest-neighbor crops per directional class
                                              + 4 resistor_h/v + 3 crops per unsupported subtype,
                                              all cut from 640x640 top-left letterboxed images
"""

from __future__ import annotations

import argparse
import json
import math
import random
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

from classes import (
    CLASSES,
    DIRECTIONAL_CLASSES,
    DIRECTIONS,
    GROUND_ID,
    JUNCTION_ID,
    TEXT_ID,
    UNSUPPORTED_ID,
    UNSUPPORTED_SUBTYPES,
    map_subtype_to_v1_id,
)

# Mixed native image aspect ratios (width, height) — NEVER pre-letterboxed.
NATIVE_ASPECT_RATIOS: tuple[tuple[int, int], ...] = (
    (800, 800),   # 1:1
    (960, 720),   # 4:3
    (720, 960),   # 3:4
    (1280, 720),  # 16:9
    (720, 1280),  # 9:16
    (1024, 768),  # 4:3
    (768, 1024),  # 3:4
)

BACKGROUNDS: tuple[str, ...] = ("plain", "lined", "grid", "whiteboard", "digital_whiteboard")
BACKGROUND_WEIGHTS: tuple[float, ...] = (0.20, 0.20, 0.18, 0.17, 0.25)

DIRECTION_ANGLE_DEG: dict[str, float] = {
    "right": 0.0,
    "down": 90.0,
    "left": 180.0,
    "up": -90.0,
}

TEXT_POOL_BY_KIND: dict[str, tuple[str, ...]] = {
    "resistor": (
        "R1", "R2", "R3", "R4", "RL", "100 Ω", "1 kΩ", "1kΩ", "6Ω", "2.2 kΩ",
        "4.7 kΩ", "10 kΩ", "20 Ω", "4 Ω", "12Ω", "2.2kΩ",
    ),
    "vsrc": ("V1", "V2", "Vs", "5 V", "9 V", "12V", "12 V", "15.75V", "24 V", "= 5V", "= 12V"),
    "isrc": ("I1", "I2", "Is", "2 mA", "5 mA", "10 mA", "1.5A", "= 3A", "3 A", "2A"),
    "dvsrc": ("E1", "E2", "2Vx", "3Vx", "5Ix", "0.5Vx"),
    "disrc": ("G1", "G2", "2Ix", "4Ix", "0.2Vx", "3Vx"),
    "capacitor": ("C1", "C2", "10 uF", "100 nF", "47 uF", "470uF", "22uF"),
    "inductor": ("L1", "L2", "10 mH", "4.7 mH", "20mH", "20 H", "4 H", "2.5 H"),
    "ac_vsrc": ("Vac", "12 Vrms", "50 Hz", "2sin(t)"),
    "switch": ("S1", "SW1", "K1"),
    "opamp": ("U1", "U2", "OP1", "741"),
    "diode": ("D1", "D2", "1N4148"),
    "zener": ("DZ1", "Z1", "5.1 V"),
    "bjt": ("Q1", "Q2", "2N2222"),
    "mosfet": ("M1", "M2", "NMOS", "PMOS"),
}

# Boosted sampling pool for future subtypes so inductor, capacitor, and opamp get extra coverage.
WEIGHTED_UNSUPPORTED_POOL: tuple[str, ...] = (
    *UNSUPPORTED_SUBTYPES,
    "inductor_h",
    "inductor_v",
    "capacitor_h",
    "capacitor_v",
    "opamp",
    "inductor_h",
    "inductor_v",
)


@dataclass
class StrokePrimitive:
    """A single polyline in local symbol coordinates (plus optional closed/fill/color flags)."""
    points: np.ndarray  # shape (N, 2) float64
    closed: bool = False
    fill: bool = False
    thickness_scale: float = 1.0
    is_inner: bool = False  # capped separately so +/- never fuse with diamond/circle borders
    fill_color: tuple[int, int, int] | None = None
    stroke_color: tuple[int, int, int] | None = None


@dataclass
class SymbolGeometry:
    """Local-space body strokes separated cleanly from connecting wire leads."""
    body_strokes: list[StrokePrimitive]
    lead_strokes: list[StrokePrimitive]
    # Two pin offsets (local coords):
    # - voltage: [plus, minus]; current: [tail, head]; ground: [stem]; others: [a, b]
    pins_local: list[tuple[float, float]]
    body_half_span: float
    variant: str = "default"


def _circle_points(
    cx: float,
    cy: float,
    r: float,
    n: int = 36,
    rx_scale: float = 1.0,
    ry_scale: float = 1.0,
    gap_rad: float = 0.0,
    start_rad: float = 0.0,
) -> np.ndarray:
    end = start_rad + 2.0 * math.pi - gap_rad
    ang = np.linspace(start_rad, end, n, endpoint=(gap_rad > 0.0))
    return np.column_stack([cx + r * rx_scale * np.cos(ang), cy + r * ry_scale * np.sin(ang)])


def _arc_points(cx: float, cy: float, r: float, a0: float, a1: float, n: int = 16) -> np.ndarray:
    ang = np.linspace(a0, a1, n, endpoint=True)
    return np.column_stack([cx + r * np.cos(ang), cy + r * np.sin(ang)])


def _plus_strokes(
    cx: float,
    cy: float,
    arm: float,
    t_scale: float = 0.72,
    stroke_color: tuple[int, int, int] | None = None,
) -> list[StrokePrimitive]:
    return [
        StrokePrimitive(np.array([[cx - arm, cy], [cx + arm, cy]], dtype=float), thickness_scale=t_scale, is_inner=True, stroke_color=stroke_color),
        StrokePrimitive(np.array([[cx, cy - arm], [cx, cy + arm]], dtype=float), thickness_scale=t_scale, is_inner=True, stroke_color=stroke_color),
    ]


def _minus_stroke(
    cx: float,
    cy: float,
    arm: float,
    t_scale: float = 0.72,
    stroke_color: tuple[int, int, int] | None = None,
) -> StrokePrimitive:
    return StrokePrimitive(
        np.array([[cx - arm, cy], [cx + arm, cy]], dtype=float),
        thickness_scale=t_scale,
        is_inner=True,
        stroke_color=stroke_color,
    )


def _arrow_strokes(
    x_tail: float,
    x_head: float,
    y: float = 0.0,
    head_len: float = 0.34,
    head_half_w: float = 0.24,
    filled_head: bool = True,
    shaft_t_scale: float = 0.80,
    stroke_color: tuple[int, int, int] | None = None,
) -> list[StrokePrimitive]:
    """Draws an arrow pointing from x_tail toward x_head (positive x direction)."""
    sign = 1.0 if x_head >= x_tail else -1.0
    base_x = x_head - sign * head_len
    shaft = StrokePrimitive(
        np.array([[x_tail, y], [base_x + sign * 0.05, y]], dtype=float),
        thickness_scale=shaft_t_scale,
        is_inner=True,
        stroke_color=stroke_color,
    )
    head_pts = np.array(
        [[x_head, y], [base_x, y - head_half_w], [base_x, y + head_half_w]],
        dtype=float,
    )
    if filled_head:
        return [
            shaft,
            StrokePrimitive(
                head_pts,
                closed=True,
                fill=True,
                thickness_scale=0.65,
                is_inner=True,
                fill_color=stroke_color,
                stroke_color=stroke_color,
            ),
        ]
    return [
        shaft,
        StrokePrimitive(
            np.array([[base_x, y - head_half_w], [x_head, y], [base_x, y + head_half_w]], dtype=float),
            thickness_scale=shaft_t_scale,
            is_inner=True,
            stroke_color=stroke_color,
        ),
    ]


def build_symbol_geometry(
    subtype: str,
    rng: random.Random,
    unit: float = 42.0,
    span: float = 160.0,
    force_variant: str | None = None,
    allow_color_fill: bool = False,
) -> SymbolGeometry:
    """Build local-space geometry aligned along local +x (except ground: upright).

    For directional sources (`vsrc`, `isrc`, `dvsrc`, `disrc`), `+` or arrowhead
    is ALWAYS located toward local `+x`. Rotating by DIRECTION_ANGLE_DEG[dir]
    places `+` / arrowhead on the exact requested side (`up`, `right`, `down`, `left`).
    """
    half_span = span * 0.5
    s = unit

    if subtype in ("resistor_h", "resistor_v"):
        n_peaks = rng.choice([5, 6, 7])
        body_half = s * rng.uniform(0.70, 0.92)
        amp = s * rng.uniform(0.24, 0.36)
        xs = np.linspace(-body_half, body_half, n_peaks + 2)
        pts = [[xs[0], 0.0]]
        for i in range(1, n_peaks + 1):
            y = amp if i % 2 == 1 else -amp
            pts.append([xs[i], y])
        pts.append([xs[-1], 0.0])
        body = [StrokePrimitive(np.array(pts, dtype=float), thickness_scale=rng.uniform(0.85, 1.15))]
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-body_half, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[body_half, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], body_half, variant="zigzag")

    if subtype.startswith("vsrc_") or subtype.startswith("dvsrc_"):
        is_dep = subtype.startswith("dvsrc_")
        use_battery = (not is_dep) and (
            force_variant in ("battery_2p", "battery_4p")
            or (force_variant is None and rng.random() < 0.40)
        )
        if use_battery:
            is_4p = (force_variant == "battery_4p") or (force_variant is None and rng.random() < 0.50)
            long_half = s * rng.uniform(0.50, 0.68)
            ratio = rng.uniform(1.85, 2.25)
            short_half = long_half / ratio
            long_t = rng.uniform(0.82, 0.98)
            short_t = long_t * rng.uniform(1.45, 1.95)
            body = []
            if is_4p:
                # 4-plate battery from +x (long) to -x (short): +L, -S, +L, -S
                cell_gap = s * rng.uniform(0.18, 0.24)
                short_t_4p = long_t * rng.uniform(1.15, 1.40)
                xs_p = [1.5 * cell_gap, 0.5 * cell_gap, -0.5 * cell_gap, -1.5 * cell_gap]
                body_half = 1.5 * cell_gap
                for pi, px in enumerate(xs_p):
                    if pi % 2 == 0:
                        body.append(StrokePrimitive(np.array([[px, -long_half], [px, long_half]], dtype=float), thickness_scale=long_t))
                    else:
                        body.append(StrokePrimitive(np.array([[px, -short_half], [px, short_half]], dtype=float), thickness_scale=short_t_4p))
                variant = "battery_4p"
            else:
                # 2-plate battery: long thin (+) plate at +gap, short thick (-) plate at -gap
                gap = s * rng.uniform(0.15, 0.24)
                body_half = gap
                body.append(StrokePrimitive(np.array([[gap, -long_half], [gap, long_half]], dtype=float), thickness_scale=long_t))
                body.append(StrokePrimitive(np.array([[-gap, -short_half], [-gap, short_half]], dtype=float), thickness_scale=short_t))
                variant = "battery_2p"

            # Optional small +/- polarity signs beside the outer plates (only when not forced isolated).
            if force_variant is None and rng.random() < 0.55:
                arm = s * rng.uniform(0.11, 0.15)
                off_y = -long_half * rng.uniform(0.68, 0.88)
                body.extend(_plus_strokes(body_half + s * 0.22, off_y, arm, t_scale=0.62))
                is_horiz_src = subtype.endswith("_left") or subtype.endswith("_right")
                if is_horiz_src:
                    body.append(_minus_stroke(-body_half - s * 0.22, off_y, arm, t_scale=0.62))
                else:
                    body.append(
                        StrokePrimitive(
                            np.array([[-body_half - s * 0.22, off_y - arm], [-body_half - s * 0.22, off_y + arm]], dtype=float),
                            thickness_scale=0.62,
                            is_inner=True,
                        )
                    )

            leads = [
                StrokePrimitive(np.array([[-half_span, 0.0], [-body_half, 0.0]], dtype=float)),
                StrokePrimitive(np.array([[body_half, 0.0], [half_span, 0.0]], dtype=float)),
            ]
            return SymbolGeometry(body, leads, [(half_span, 0.0), (-half_span, 0.0)], body_half, variant=variant)

        # Circle (vsrc) or Diamond (dvsrc)
        scale_jitter = 1.0 if force_variant == "circle" else rng.uniform(0.85, 1.55)
        r = min(half_span * 0.72, s * rng.uniform(0.52, 0.66) * scale_jitter)
        body = []
        fill_col = None
        inner_col = None
        if allow_color_fill and (not is_dep) and rng.random() < 0.20:
            fill_col, inner_col = rng.choice([
                ((250, 232, 200), (190, 95, 20)),   # pale blue fill + blue +/-
                ((205, 228, 255), (20, 90, 210)),   # pale orange fill + orange +/-
                ((210, 245, 245), (30, 30, 30)),    # pale yellow fill + black +/-
            ])
        if is_dep:
            contour = np.array(
                [[r * 1.18, 0.0], [0.0, r * 1.06], [-r * 1.18, 0.0], [0.0, -r * 1.06]],
                dtype=float,
            )
            body_half = r * 1.18
            sign_offset = r * rng.uniform(0.40, 0.48)
            arm = r * rng.uniform(0.18, 0.22)
            body.append(StrokePrimitive(contour, closed=True))
            variant = "diamond"
        else:
            rx_s = rng.uniform(0.92, 1.08)
            ry_s = rng.uniform(0.90, 1.10)
            unclosed = (fill_col is None) and (rng.random() < 0.24)
            gap_rad = rng.uniform(0.18, 0.42) if unclosed else 0.0
            start_rad = rng.uniform(0.0, 2.0 * math.pi) if unclosed else 0.0
            contour = _circle_points(0.0, 0.0, r, n=36, rx_scale=rx_s, ry_scale=ry_s, gap_rad=gap_rad, start_rad=start_rad)
            body_half = r * rx_s
            sign_offset = r * rx_s * rng.uniform(0.40, 0.50)
            arm = r * rng.uniform(0.19, 0.25)
            if fill_col is not None:
                body.append(StrokePrimitive(contour, closed=True, fill=True, fill_color=fill_col, stroke_color=inner_col))
            body.append(StrokePrimitive(contour, closed=not unclosed, stroke_color=inner_col if fill_col is not None else None))
            variant = "circle_colored" if fill_col is not None else "circle"

        body.extend(_plus_strokes(sign_offset, 0.0, arm, t_scale=0.72, stroke_color=inner_col))
        # Keep the minus bar horizontal in screen space regardless of orientation.
        is_horiz_source = subtype.endswith("_left") or subtype.endswith("_right")
        if is_horiz_source:
            body.append(
                StrokePrimitive(
                    np.array([[-sign_offset - arm, 0.0], [-sign_offset + arm, 0.0]], dtype=float),
                    thickness_scale=0.72,
                    is_inner=True,
                    stroke_color=inner_col,
                )
            )
        else:
            body.append(
                StrokePrimitive(
                    np.array([[-sign_offset, -arm], [-sign_offset, arm]], dtype=float),
                    thickness_scale=0.72,
                    is_inner=True,
                    stroke_color=inner_col,
                )
            )
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-body_half, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[body_half, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        # pins_local: [plus, minus]
        return SymbolGeometry(body, leads, [(half_span, 0.0), (-half_span, 0.0)], body_half, variant=variant)

    if subtype.startswith("isrc_") or subtype.startswith("disrc_"):
        is_dep = subtype.startswith("disrc_")
        scale_jitter = rng.uniform(0.85, 1.55)
        r = min(half_span * 0.72, s * rng.uniform(0.52, 0.66) * scale_jitter)
        body = []
        fill_col = None
        inner_col = None
        if allow_color_fill and (not is_dep) and rng.random() < 0.28:
            fill_col, inner_col = rng.choice([
                ((255, 224, 185), (195, 90, 15)),   # light blue fill + dark blue arrow
                ((195, 222, 255), (20, 85, 215)),   # light orange fill + orange-red arrow
                ((205, 240, 210), (25, 130, 35)),   # light green fill + green arrow
                ((235, 215, 245), (135, 35, 155)),  # light purple fill + purple arrow
                ((215, 245, 250), (25, 25, 28)),    # warm yellow fill + black arrow
            ])
        if is_dep:
            contour = np.array(
                [[r * 1.18, 0.0], [0.0, r * 1.06], [-r * 1.18, 0.0], [0.0, -r * 1.06]],
                dtype=float,
            )
            body_half = r * 1.18
            body.append(StrokePrimitive(contour, closed=True))
            variant = "diamond"
        else:
            rx_s = rng.uniform(0.92, 1.08)
            ry_s = rng.uniform(0.90, 1.10)
            unclosed = (fill_col is None) and (rng.random() < 0.24)
            gap_rad = rng.uniform(0.18, 0.42) if unclosed else 0.0
            start_rad = rng.uniform(0.0, 2.0 * math.pi) if unclosed else 0.0
            contour = _circle_points(0.0, 0.0, r, n=36, rx_scale=rx_s, ry_scale=ry_s, gap_rad=gap_rad, start_rad=start_rad)
            body_half = r * rx_s
            if fill_col is not None:
                body.append(StrokePrimitive(contour, closed=True, fill=True, fill_color=fill_col, stroke_color=inner_col))
            body.append(StrokePrimitive(contour, closed=not unclosed, stroke_color=inner_col if fill_col is not None else None))
            variant = "circle_colored" if fill_col is not None else "circle"

        # Varied arrowhead styles: wide filled, sleek filled, or open chevron.
        arrow_style = rng.choice(["filled_std", "filled_wide", "filled_sleek", "open_v"])
        if arrow_style == "filled_wide":
            hl, hw, filled, st = r * 0.46, r * 0.34, True, 0.85
        elif arrow_style == "filled_sleek":
            hl, hw, filled, st = r * 0.50, r * 0.19, True, 0.78
        elif arrow_style == "open_v":
            hl, hw, filled, st = r * 0.42, r * 0.28, False, 0.90
        else:
            hl, hw, filled, st = r * 0.44, r * 0.25, True, 0.80
        body.extend(
            _arrow_strokes(
                -r * 0.60,
                r * 0.62,
                y=0.0,
                head_len=hl,
                head_half_w=hw,
                filled_head=filled,
                shaft_t_scale=st,
                stroke_color=inner_col,
            )
        )
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-body_half, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[body_half, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        # pins_local: [tail, head]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], body_half, variant=variant)

    if subtype == "ground":
        # Always upright in local coords: stem comes down from (0, -stem_h) to (0, 0).
        w1 = s * rng.uniform(0.54, 0.68)
        w2 = w1 * 0.64
        w3 = w1 * 0.30
        gap = s * rng.uniform(0.18, 0.24)
        stem_h = s * rng.uniform(0.36, 0.54)
        body = [
            StrokePrimitive(np.array([[-w1, 0.0], [w1, 0.0]], dtype=float), thickness_scale=1.08),
            StrokePrimitive(np.array([[-w2, gap], [w2, gap]], dtype=float), thickness_scale=1.02),
            StrokePrimitive(np.array([[-w3, gap * 2.0], [w3, gap * 2.0]], dtype=float), thickness_scale=0.98),
        ]
        leads = [StrokePrimitive(np.array([[0.0, -stem_h], [0.0, 0.0]], dtype=float))]
        return SymbolGeometry(body, leads, [(0.0, -stem_h)], w1)

    if subtype in ("capacitor_h", "capacitor_v"):
        polarized = rng.random() < 0.28
        gap = s * rng.uniform(0.13, 0.28)
        plate_half = s * rng.uniform(0.40, 0.65)
        t_scale = rng.uniform(0.85, 1.45)
        if polarized:
            # One strictly straight plate + one gently curved plate (+ optional small + sign).
            ys = np.linspace(-plate_half, plate_half, 18)
            curve_amp = s * rng.uniform(0.12, 0.20)
            xs_c = gap + curve_amp * (ys / max(1e-6, plate_half)) ** 2
            body = [
                StrokePrimitive(np.array([[-gap, -plate_half], [-gap, plate_half]], dtype=float), thickness_scale=t_scale),
                StrokePrimitive(np.column_stack([xs_c, ys]), thickness_scale=t_scale),
            ]
            if rng.random() < 0.65:
                body.extend(_plus_strokes(-gap - s * 0.22, -plate_half * 0.72, s * 0.11, t_scale=0.62))
            variant = "cap_polarized"
        else:
            # Two strictly equal-length parallel plates (clearly distinct from battery vsrc!).
            body = [
                StrokePrimitive(np.array([[-gap, -plate_half], [-gap, plate_half]], dtype=float), thickness_scale=t_scale),
                StrokePrimitive(np.array([[gap, -plate_half], [gap, plate_half]], dtype=float), thickness_scale=t_scale),
            ]
            variant = "cap_equal"
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-gap, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[gap, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], gap, variant=variant)

    if subtype in ("inductor_h", "inductor_v"):
        n_loops = rng.choice([3, 4, 4, 5])
        cursive = rng.random() < 0.48
        # Match coil size & stroke weight closely to resistors (fixing inductor->resistor confusion!).
        body_half = s * rng.uniform(0.68, 0.92)
        t_scale = rng.uniform(0.78, 1.08)
        body = []
        if cursive:
            # Hand-drawn cursive looped coil with small self-crossing base loops (like student notebooks).
            loop_h = s * rng.uniform(0.32, 0.44)
            loop_overlap = rng.uniform(0.35, 0.62)
            # Parametric trochoid-like loops from -body_half to +body_half
            ts = np.linspace(0.0, n_loops * 2.0 * math.pi, n_loops * 18)
            base_x = (ts / (n_loops * 2.0 * math.pi)) * (2.0 * body_half) - body_half
            step_x = (2.0 * body_half) / n_loops
            xs = base_x - (step_x * loop_overlap * 0.52) * np.sin(ts)
            ys = -loop_h * 0.5 * (1.0 - np.cos(ts)) + loop_h * 0.14
            body.append(StrokePrimitive(np.column_stack([xs, ys]), thickness_scale=t_scale))
            x_start, x_end = float(xs[0]), float(xs[-1])
            y_start, y_end = float(ys[0]), float(ys[-1])
            variant = "inductor_cursive"
        else:
            # Classic clean 3-5 semicircular arches (matching printed textbook coils!).
            r = body_half / n_loops
            arch_h = r * rng.uniform(0.95, 1.45)
            for i in range(n_loops):
                cx = -body_half + r + i * 2.0 * r
                ang = np.linspace(math.pi, 0.0, 14)
                pts = np.column_stack([cx + r * np.cos(ang), -arch_h * np.sin(ang)])
                body.append(StrokePrimitive(pts, thickness_scale=t_scale))
            x_start, x_end = -body_half, body_half
            y_start, y_end = 0.0, 0.0
            variant = "inductor_arch"

        # Occasional parallel iron-core bar(s) alongside the coil (~28%).
        if rng.random() < 0.28:
            n_bars = rng.choice([1, 2])
            bar_y0 = -s * rng.uniform(0.44, 0.54)
            for bi in range(n_bars):
                by = bar_y0 - bi * s * 0.13
                body.append(
                    StrokePrimitive(
                        np.array([[-body_half * 0.92, by], [body_half * 0.92, by]], dtype=float),
                        thickness_scale=min(0.78, max(0.62, t_scale * 0.78)),
                    )
                )

        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [x_start, y_start]], dtype=float)),
            StrokePrimitive(np.array([[x_end, y_end], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], body_half, variant=variant)

    if subtype == "ac_vsrc":
        r = s * rng.uniform(0.54, 0.72)
        xs = np.linspace(-r * 0.56, r * 0.56, 28)
        ys = np.sin(xs / (r * 0.56) * math.pi) * (r * 0.28)
        body = [
            StrokePrimitive(_circle_points(0.0, 0.0, r, n=36), closed=True),
            StrokePrimitive(np.column_stack([xs, ys]), is_inner=True, thickness_scale=0.80),
        ]
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-r, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[r, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], r)

    if subtype == "switch":
        body_half = s * 0.58
        dot_r = s * 0.10
        lift = s * rng.uniform(0.32, 0.48)
        body = [
            StrokePrimitive(_circle_points(-body_half, 0.0, dot_r, n=16), closed=True),
            StrokePrimitive(_circle_points(body_half, 0.0, dot_r, n=16), closed=True),
            StrokePrimitive(
                np.array([[-body_half + dot_r * 0.7, -dot_r * 0.5], [body_half * 0.88, -lift]], dtype=float),
                thickness_scale=1.08,
            ),
        ]
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-body_half - dot_r, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[body_half + dot_r, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], body_half + dot_r)

    if subtype == "opamp":
        # Larger realistic scale (1.3x–2.1x resistor half-width) & varied triangle aspect ratio.
        op_scale = rng.uniform(1.15, 1.55)
        w_half = min(half_span * 0.78, s * rng.uniform(0.68, 0.84) * op_scale)
        h_half = w_half * rng.uniform(0.76, 1.08)
        tri = np.array([[-w_half, -h_half], [w_half, 0.0], [-w_half, h_half]], dtype=float)
        arm = min(w_half * 0.16, h_half * 0.18)
        plus_on_top = rng.random() < 0.50
        y_top_in = -h_half * 0.42
        y_bot_in = h_half * 0.42
        in_x = -w_half + w_half * 0.34
        body = [StrokePrimitive(tri, closed=True)]
        if plus_on_top:
            body.extend(_plus_strokes(in_x, y_top_in, arm, t_scale=0.66))
            body.append(_minus_stroke(in_x, y_bot_in, arm, t_scale=0.66))
        else:
            body.append(_minus_stroke(in_x, y_top_in, arm, t_scale=0.66))
            body.extend(_plus_strokes(in_x, y_bot_in, arm, t_scale=0.66))

        # Two input leads entering flat side + one output lead exiting apex (+ optional supply stubs).
        leads = [
            StrokePrimitive(np.array([[-half_span, y_top_in], [-w_half, y_top_in]], dtype=float)),
            StrokePrimitive(np.array([[-half_span, y_bot_in], [-w_half, y_bot_in]], dtype=float)),
            StrokePrimitive(np.array([[w_half, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        if rng.random() < 0.45:
            sup_x = -w_half * 0.28
            y_edge = h_half * (1.0 - (sup_x + w_half) / (2.0 * w_half))
            stub = s * rng.uniform(0.24, 0.40)
            leads.append(StrokePrimitive(np.array([[sup_x, -y_edge], [sup_x, -y_edge - stub]], dtype=float)))
            leads.append(StrokePrimitive(np.array([[sup_x, y_edge], [sup_x, y_edge + stub]], dtype=float)))
        return SymbolGeometry(
            body,
            leads,
            [(-half_span, 0.0), (half_span, 0.0)],
            w_half,
            variant="opamp_plus_top" if plus_on_top else "opamp_minus_top",
        )

    if subtype in ("diode", "zener"):
        body_half = s * 0.38
        h_half = s * 0.40
        tri = np.array([[-body_half, -h_half], [body_half, 0.0], [-body_half, h_half]], dtype=float)
        body = [StrokePrimitive(tri, closed=True, fill=rng.random() < 0.35)]
        if subtype == "zener":
            wing = s * 0.16
            bar = np.array(
                [
                    [body_half + wing * 0.65, -h_half - wing * 0.35],
                    [body_half, -h_half],
                    [body_half, h_half],
                    [body_half - wing * 0.65, h_half + wing * 0.35],
                ],
                dtype=float,
            )
            body.append(StrokePrimitive(bar, thickness_scale=1.12))
        else:
            body.append(
                StrokePrimitive(
                    np.array([[body_half, -h_half], [body_half, h_half]], dtype=float),
                    thickness_scale=1.12,
                )
            )
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-body_half, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[body_half, 0.0], [half_span, 0.0]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], body_half)

    if subtype in ("bjt_npn", "bjt_pnp"):
        r = s * 0.58
        bx = -r * 0.32
        body = [
            StrokePrimitive(_circle_points(0.0, 0.0, r, n=36), closed=True),
            StrokePrimitive(np.array([[bx, -r * 0.54], [bx, r * 0.54]], dtype=float), thickness_scale=1.15, is_inner=True),
            StrokePrimitive(np.array([[bx, -r * 0.22], [r * 0.48, -r * 0.72]], dtype=float), is_inner=True),
            StrokePrimitive(np.array([[bx, r * 0.22], [r * 0.48, r * 0.72]], dtype=float), is_inner=True),
            StrokePrimitive(np.array([[-r, 0.0], [bx, 0.0]], dtype=float), is_inner=True),
        ]
        if subtype == "bjt_npn":
            arrow_pts = np.array([[r * 0.48, r * 0.72], [r * 0.14, r * 0.62], [r * 0.30, r * 0.38]], dtype=float)
        else:
            arrow_pts = np.array([[bx, r * 0.22], [r * 0.12, r * 0.26], [r * 0.02, r * 0.50]], dtype=float)
        body.append(StrokePrimitive(arrow_pts, closed=True, fill=True, thickness_scale=0.70, is_inner=True))
        leads = [
            StrokePrimitive(np.array([[-half_span, 0.0], [-r, 0.0]], dtype=float)),
            StrokePrimitive(np.array([[r * 0.48, -r * 0.72], [r * 0.48, -half_span * 0.70]], dtype=float)),
            StrokePrimitive(np.array([[r * 0.48, r * 0.72], [r * 0.48, half_span * 0.70]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], r)

    if subtype in ("mosfet_n", "mosfet_p"):
        r = s * 0.58
        gx = -r * 0.42
        cx = -r * 0.18
        body = [
            StrokePrimitive(_circle_points(0.0, 0.0, r, n=36), closed=True),
            StrokePrimitive(np.array([[gx, -r * 0.50], [gx, r * 0.50]], dtype=float), thickness_scale=1.1, is_inner=True),
            StrokePrimitive(np.array([[cx, -r * 0.52], [cx, -r * 0.22]], dtype=float), thickness_scale=1.1, is_inner=True),
            StrokePrimitive(np.array([[cx, -r * 0.14], [cx, r * 0.14]], dtype=float), thickness_scale=1.1, is_inner=True),
            StrokePrimitive(np.array([[cx, r * 0.22], [cx, r * 0.52]], dtype=float), thickness_scale=1.1, is_inner=True),
            StrokePrimitive(np.array([[cx, -r * 0.38], [r * 0.48, -r * 0.38]], dtype=float), is_inner=True),
            StrokePrimitive(np.array([[cx, r * 0.38], [r * 0.48, r * 0.38]], dtype=float), is_inner=True),
            StrokePrimitive(np.array([[cx, 0.0], [r * 0.48, 0.0], [r * 0.48, r * 0.38]], dtype=float), is_inner=True),
            StrokePrimitive(np.array([[-r, r * 0.32], [gx, r * 0.32]], dtype=float), is_inner=True),
        ]
        if subtype == "mosfet_n":
            arr = np.array([[cx, 0.0], [cx + r * 0.24, -r * 0.14], [cx + r * 0.24, r * 0.14]], dtype=float)
        else:
            arr = np.array([[r * 0.30, 0.0], [r * 0.06, -r * 0.14], [r * 0.06, r * 0.14]], dtype=float)
        body.append(StrokePrimitive(arr, closed=True, fill=True, thickness_scale=0.68, is_inner=True))
        leads = [
            StrokePrimitive(np.array([[-half_span, r * 0.32], [-r, r * 0.32]], dtype=float)),
            StrokePrimitive(np.array([[r * 0.48, -r * 0.38], [r * 0.48, -half_span * 0.70]], dtype=float)),
            StrokePrimitive(np.array([[r * 0.48, r * 0.38], [r * 0.48, half_span * 0.70]], dtype=float)),
        ]
        return SymbolGeometry(body, leads, [(-half_span, 0.0), (half_span, 0.0)], r)

    raise ValueError(f"Unsupported subtype geometry: {subtype!r}")


def _transform_points(
    pts: np.ndarray,
    center: tuple[float, float],
    angle_deg: float,
    scale: float = 1.0,
) -> np.ndarray:
    rad = math.radians(angle_deg)
    ca = math.cos(rad)
    sa = math.sin(rad)
    rot = np.array([[ca, -sa], [sa, ca]], dtype=float)
    return (pts * scale) @ rot.T + np.array(center, dtype=float)


def _apply_homography(pts: np.ndarray, H: np.ndarray) -> np.ndarray:
    p = pts.astype(np.float64).reshape((-1, 1, 2))
    out = cv2.perspectiveTransform(p, H).reshape((-1, 2))
    return out


def _jitter_polyline(pts: np.ndarray, rng: random.Random, jitter_px: float, closed: bool = False) -> np.ndarray:
    if jitter_px <= 0.05 or len(pts) < 2:
        return pts
    out = pts.copy()
    noise = np.array(
        [[rng.gauss(0.0, jitter_px), rng.gauss(0.0, jitter_px)] for _ in range(len(out))],
        dtype=float,
    )
    if closed:
        out += noise
    elif len(out) > 2:
        out[1:-1] += noise[1:-1]
    return out


def _draw_primitives(
    canvas: np.ndarray,
    primitives: list[StrokePrimitive],
    center: tuple[float, float],
    angle_deg: float,
    scale: float,
    color: tuple[int, int, int] | int,
    base_thickness: int,
    max_inner_thickness: int,
    rng: random.Random,
    jitter_px: float,
    collect_points: list[np.ndarray] | None = None,
) -> None:
    for prim in primitives:
        pts_w = _transform_points(prim.points, center, angle_deg, scale=scale)
        pts_w = _jitter_polyline(pts_w, rng, jitter_px, closed=prim.closed)
        if collect_points is not None:
            collect_points.append(pts_w)
        pts_i = np.round(pts_w).astype(np.int32).reshape((-1, 1, 2))
        t = max(1, int(round(base_thickness * prim.thickness_scale)))
        if prim.is_inner:
            t = min(t, max_inner_thickness)
        scol = prim.stroke_color if prim.stroke_color is not None else color
        if prim.fill:
            fcol = prim.fill_color if prim.fill_color is not None else scol
            cv2.fillPoly(canvas, [pts_i], fcol, lineType=cv2.LINE_AA)
            if prim.fill_color is None:
                cv2.polylines(canvas, [pts_i], isClosed=True, color=scol, thickness=1, lineType=cv2.LINE_AA)
        else:
            cv2.polylines(canvas, [pts_i], isClosed=prim.closed, color=scol, thickness=t, lineType=cv2.LINE_AA)


def render_isolated_symbol(
    subtype: str,
    size: int = 200,
    seed: int = 0,
    stroke_width: int = 4,
    variant: str | None = None,
) -> tuple[np.ndarray, list[float]]:
    """Render a single clean symbol on a white canvas for pixel remap unit tests."""
    rng = random.Random(seed)
    canvas = np.full((size, size, 3), 255, dtype=np.uint8)
    geom = build_symbol_geometry(
        subtype, rng=rng, unit=size * 0.24, span=size * 0.78, force_variant=variant
    )

    if subtype == "ground" or subtype.endswith("_h"):
        angle = 0.0
    elif subtype.endswith("_v"):
        angle = 90.0
    else:
        angle = 0.0
        for d in DIRECTIONS:
            if subtype.endswith(f"_{d}"):
                angle = DIRECTION_ANGLE_DEG[d]
                break

    center = (size * 0.5, size * 0.5)
    body_pts: list[np.ndarray] = []
    _draw_primitives(
        canvas, geom.lead_strokes, center, angle, 1.0, (0, 0, 0),
        stroke_width, max(2, stroke_width - 1), rng, 0.0,
    )
    _draw_primitives(
        canvas, geom.body_strokes, center, angle, 1.0, (0, 0, 0),
        stroke_width, max(2, stroke_width - 1), rng, 0.0, collect_points=body_pts,
    )
    all_pts = np.vstack(body_pts)
    pad = stroke_width * 0.5 + 1.0
    x0 = max(0.0, float(all_pts[:, 0].min() - pad))
    y0 = max(0.0, float(all_pts[:, 1].min() - pad))
    x1 = min(float(size), float(all_pts[:, 0].max() + pad))
    y1 = min(float(size), float(all_pts[:, 1].max() + pad))
    return canvas, [x0, y0, x1 - x0, y1 - y0]


def letterbox_top_left(
    image: np.ndarray,
    target_size: int = 640,
    pad_value: int = 114,
) -> tuple[np.ndarray, float]:
    """Top-left letterbox matching SPEC_VISION_ONDEVICE.md (padded with 114)."""
    h, w = image.shape[:2]
    scale = target_size / float(max(h, w))
    new_w = max(1, int(round(w * scale)))
    new_h = max(1, int(round(h * scale)))
    resized = cv2.resize(image, (new_w, new_h), interpolation=cv2.INTER_LINEAR)
    out = np.full((target_size, target_size, 3), pad_value, dtype=np.uint8)
    out[:new_h, :new_w] = resized
    return out, scale


def _discover_fonts() -> list[Path]:
    font_dir = Path("C:/Windows/Fonts")
    preferred = [
        "Inkfree.ttf",
        "segoepr.ttf",
        "segoeprb.ttf",
        "segoesc.ttf",
        "comic.ttf",
        "arial.ttf",
        "arialbd.ttf",
        "calibri.ttf",
        "segoeui.ttf",
        "consola.ttf",
        "cour.ttf",
        "tahoma.ttf",
        "times.ttf",
        "verdana.ttf",
    ]
    return [font_dir / n for n in preferred if (font_dir / n).exists()]


def _make_background(w: int, h: int, bg_type: str, rng: random.Random) -> np.ndarray:
    warm_lamp = rng.random() < 0.42
    if bg_type == "plain":
        base = rng.randint(228, 250)
        if warm_lamp:
            tint = (max(0, base - rng.randint(14, 28)), max(0, base - rng.randint(4, 12)), base)
        else:
            tint = (
                max(0, min(255, base + rng.randint(-6, 4))),
                max(0, min(255, base + rng.randint(-4, 4))),
                max(0, min(255, base + rng.randint(-2, 6))),
            )
        img = np.full((h, w, 3), tint, dtype=np.uint8)
    elif bg_type == "lined":
        base = rng.randint(228, 246)
        b_ch = max(0, base - (rng.randint(12, 24) if warm_lamp else rng.randint(2, 6)))
        g_ch = max(0, base - (rng.randint(3, 10) if warm_lamp else 0))
        img = np.full((h, w, 3), (b_ch, g_ch, base), dtype=np.uint8)
        step = rng.randint(28, 44)
        offset = rng.randint(0, step - 1)
        line_c = (rng.randint(182, 212), rng.randint(178, 206), rng.randint(168, 198))
        for y in range(offset, h, step):
            cv2.line(img, (0, y), (w - 1, y), line_c, 1)
        if rng.random() < 0.65:
            margin_x = int(w * rng.uniform(0.06, 0.12))
            cv2.line(img, (margin_x, 0), (margin_x, h - 1), (165, 162, 222), 1)
    elif bg_type == "grid":
        base = rng.randint(230, 246)
        b_ch = max(0, base - (rng.randint(10, 22) if warm_lamp else rng.randint(2, 6)))
        g_ch = max(0, base - (rng.randint(2, 8) if warm_lamp else 0))
        img = np.full((h, w, 3), (b_ch, g_ch, base), dtype=np.uint8)
        step = rng.randint(24, 38)
        ox = rng.randint(0, step - 1)
        oy = rng.randint(0, step - 1)
        line_c = (rng.randint(188, 216), rng.randint(196, 222), rng.randint(188, 216))
        for x in range(ox, w, step):
            cv2.line(img, (x, 0), (x, h - 1), line_c, 1)
        for y in range(oy, h, step):
            cv2.line(img, (0, y), (w - 1, y), line_c, 1)
    elif bg_type == "digital_whiteboard":
        # Clean digital whiteboard / textbook schematic (near-pure white background).
        base = rng.randint(248, 255)
        img = np.full((h, w, 3), (base, base, base), dtype=np.uint8)
    else:  # whiteboard
        base = rng.randint(220, 238)
        img = np.full((h, w, 3), (base, base + 2, base + 2), dtype=np.uint8)
        for _ in range(rng.randint(4, 9)):
            x0, y0 = rng.randint(0, w - 1), rng.randint(0, h - 1)
            x1 = max(0, min(w - 1, x0 + rng.randint(-180, 180)))
            y1 = max(0, min(h - 1, y0 + rng.randint(-40, 40)))
            cv2.line(img, (x0, y0), (x1, y1), (base - 11, base - 9, base - 7), rng.randint(12, 28))
        img = cv2.GaussianBlur(img, (0, 0), 7.0)
    return img


def _choose_ink_bgr(bg_type: str, rng: random.Random) -> tuple[int, int, int]:
    """Sample realistic ink: crisp black/blue digital, ballpoint, pencil-gray, or whiteboard marker."""
    if bg_type == "digital_whiteboard":
        # Crisp dark black/charcoal strokes most of the time (teacher annotations are colored separately).
        if rng.random() < 0.85:
            v = rng.randint(10, 38)
            return (v, v, v)
        return rng.choice([(145, 55, 22), (32, 32, 145), (50, 95, 20)])
    if bg_type == "whiteboard" and rng.random() < 0.50:
        return rng.choice([(145, 55, 22), (28, 28, 32), (82, 74, 18), (32, 32, 138)])
    r = rng.random()
    if r < 0.45:
        v = rng.randint(16, 52)
        return (v + rng.randint(0, 10), v + rng.randint(0, 6), v + rng.randint(0, 6))
    if r < 0.78:
        return (rng.randint(108, 165), rng.randint(42, 76), rng.randint(18, 46))
    v = rng.randint(86, 128)
    return (v + rng.randint(0, 6), v + rng.randint(0, 4), v)


def _apply_photo_degradations(img: np.ndarray, rng: random.Random, bg_type: str = "plain") -> np.ndarray:
    h, w = img.shape[:2]
    out = img.astype(np.float32)

    is_digital = bg_type == "digital_whiteboard"
    if not is_digital:
        # Stronger soft directional indoor lighting gradient / phone shadow.
        if rng.random() < 0.90:
            ang = rng.uniform(0.0, 2.0 * math.pi)
            yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
            proj = (xx / w - 0.5) * math.cos(ang) + (yy / h - 0.5) * math.sin(ang)
            strength = rng.uniform(0.10, 0.34)
            gain = 1.0 - strength * (proj + 0.5)
            out *= gain[..., None]

        # Soft localized phone/hand shadow blob.
        if rng.random() < 0.55:
            cx = rng.uniform(0.1, 0.9) * w
            cy = rng.uniform(0.1, 0.9) * h
            rad = rng.uniform(0.22, 0.50) * max(w, h)
            yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
            dist2 = ((xx - cx) ** 2 + (yy - cy) ** 2) / (rad ** 2 + 1e-6)
            shadow = 1.0 - rng.uniform(0.14, 0.34) * np.exp(-dist2)
            out *= shadow[..., None]

        if rng.random() < 0.85:
            sigma = rng.uniform(1.5, 6.5)
            noise = np.random.default_rng(rng.randint(0, 10**9)).normal(0.0, sigma, out.shape).astype(np.float32)
            out += noise
    elif rng.random() < 0.45:
        sigma = rng.uniform(0.5, 2.0)
        noise = np.random.default_rng(rng.randint(0, 10**9)).normal(0.0, sigma, out.shape).astype(np.float32)
        out += noise

    out = np.clip(out, 0, 255).astype(np.uint8)

    # A1: Random downscale-then-upscale simulating small <350 px screenshots.
    if rng.random() < 0.28:
        target_w = rng.randint(240, 420)
        if target_w < w:
            ds_h = max(120, int(round(h * (target_w / float(w)))))
            small = cv2.resize(out, (target_w, ds_h), interpolation=cv2.INTER_AREA)
            out = cv2.resize(small, (w, h), interpolation=rng.choice([cv2.INTER_LINEAR, cv2.INTER_CUBIC]))

    if rng.random() < (0.20 if is_digital else 0.42):
        k = rng.choice([3, 3, 5])
        out = cv2.GaussianBlur(out, (k, k), rng.uniform(0.4, 0.95))

    if rng.random() < 0.92:
        quality = rng.randint(62, 95) if is_digital else rng.randint(58, 94)
        ok, enc = cv2.imencode(".jpg", out, [int(cv2.IMWRITE_JPEG_QUALITY), quality])
        if ok:
            out = cv2.imdecode(enc, cv2.IMREAD_COLOR)

    return out


def _make_mild_homography(w: int, h: int, rng: random.Random) -> np.ndarray:
    """Create a mild handheld perspective homography keeping content inside frame."""
    if rng.random() < 0.20:
        return np.eye(3, dtype=np.float64)
    # Perturb the 4 image corners slightly inward/around (up to ~3.2% of min side).
    max_shift = min(w, h) * rng.uniform(0.012, 0.032)
    src = np.array([[0, 0], [w - 1, 0], [w - 1, h - 1], [0, h - 1]], dtype=np.float32)
    dst = np.array(
        [
            [rng.uniform(0.0, max_shift), rng.uniform(0.0, max_shift)],
            [w - 1 - rng.uniform(0.0, max_shift), rng.uniform(0.0, max_shift)],
            [w - 1 - rng.uniform(0.0, max_shift), h - 1 - rng.uniform(0.0, max_shift)],
            [rng.uniform(0.0, max_shift), h - 1 - rng.uniform(0.0, max_shift)],
        ],
        dtype=np.float32,
    )
    return cv2.getPerspectiveTransform(src, dst)


def _bbox_from_points(pts_list: list[np.ndarray], pad: float, w: int, h: int) -> list[float] | None:
    if not pts_list:
        return None
    pts = np.vstack(pts_list)
    x0 = max(0.0, float(pts[:, 0].min() - pad))
    y0 = max(0.0, float(pts[:, 1].min() - pad))
    x1 = min(float(w), float(pts[:, 0].max() + pad))
    y1 = min(float(h), float(pts[:, 1].max() + pad))
    if x1 - x0 < 2.0 or y1 - y0 < 2.0:
        return None
    return [round(x0, 2), round(y0, 2), round(x1 - x0, 2), round(y1 - y0, 2)]


def _boxes_overlap(a: list[float], b: list[float], margin: float = 4.0) -> bool:
    ax0, ay0, aw, ah = a
    bx0, by0, bw, bh = b
    return not (
        ax0 + aw + margin <= bx0
        or bx0 + bw + margin <= ax0
        or ay0 + ah + margin <= by0
        or by0 + bh + margin <= ay0
    )


def _subtype_to_vision_kind(subtype: str) -> str:
    if subtype in ("resistor_h", "resistor_v"):
        return "resistor"
    if subtype.startswith("vsrc_"):
        return "voltageSource"
    if subtype.startswith("isrc_"):
        return "currentSource"
    if subtype.startswith("dvsrc_"):
        return "dependentVoltageSource"
    if subtype.startswith("disrc_"):
        return "dependentCurrentSource"
    if subtype == "ground":
        return "ground"
    return "unsupported"


def _sample_label_text(subtype: str, idx: int, rng: random.Random) -> str:
    if subtype in ("resistor_h", "resistor_v"):
        pool = TEXT_POOL_BY_KIND["resistor"]
    elif subtype.startswith("vsrc_"):
        pool = TEXT_POOL_BY_KIND["vsrc"]
    elif subtype.startswith("isrc_"):
        pool = TEXT_POOL_BY_KIND["isrc"]
    elif subtype.startswith("dvsrc_"):
        pool = TEXT_POOL_BY_KIND["dvsrc"]
    elif subtype.startswith("disrc_"):
        pool = TEXT_POOL_BY_KIND["disrc"]
    elif subtype.startswith("capacitor_"):
        pool = TEXT_POOL_BY_KIND["capacitor"]
    elif subtype.startswith("inductor_"):
        pool = TEXT_POOL_BY_KIND["inductor"]
    elif subtype == "ac_vsrc":
        pool = TEXT_POOL_BY_KIND["ac_vsrc"]
    elif subtype == "switch":
        pool = TEXT_POOL_BY_KIND["switch"]
    elif subtype == "opamp":
        pool = TEXT_POOL_BY_KIND["opamp"]
    elif subtype == "diode":
        pool = TEXT_POOL_BY_KIND["diode"]
    elif subtype == "zener":
        pool = TEXT_POOL_BY_KIND["zener"]
    elif subtype.startswith("bjt_"):
        pool = TEXT_POOL_BY_KIND["bjt"]
    elif subtype.startswith("mosfet_"):
        pool = TEXT_POOL_BY_KIND["mosfet"]
    else:
        return f"X{idx}"
    return rng.choice(pool)


def _draw_text_label(
    canvas_bgr: np.ndarray,
    text: str,
    anchor: tuple[float, float],
    font_paths: list[Path],
    font_size: int,
    ink_bgr: tuple[int, int, int],
    angle_deg: float,
    rng: random.Random,
    lb_scale: float,
    existing_boxes: list[list[float]],
) -> tuple[list[float], np.ndarray] | None:
    """Render upright text (only ±5° tilt) enforcing >=12 px short side at 640 letterbox.

    Returns (pre_warp_bbox, glyph_corner_points_for_homography) or None if rejected.
    """
    h, w = canvas_bgr.shape[:2]
    font_size = max(font_size, int(math.ceil(18.0 / lb_scale)))

    if font_paths:
        fp = rng.choice(font_paths)
        try:
            font = ImageFont.truetype(str(fp), size=font_size)
        except Exception:
            font = ImageFont.load_default()
    else:
        font = ImageFont.load_default()

    dummy = Image.new("RGBA", (10, 10), (0, 0, 0, 0))
    d = ImageDraw.Draw(dummy)
    tb = d.textbbox((0, 0), text, font=font)
    tw = max(1, tb[2] - tb[0])
    th = max(1, tb[3] - tb[1])

    # Enforce >= 12 px short side after letterbox to 640 (pad glyphs slightly if needed).
    pad = 4
    layer = Image.new("RGBA", (tw + pad * 2, th + pad * 2), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    ink_rgb = (ink_bgr[2], ink_bgr[1], ink_bgr[0], 245)
    ld.text((pad - tb[0], pad - tb[1]), text, font=font, fill=ink_rgb)

    rotated = layer.rotate(-angle_deg, expand=True, resample=Image.Resampling.BICUBIC)
    arr = np.array(rotated)
    alpha = arr[:, :, 3]
    ys, xs = np.nonzero(alpha > 20)
    if len(xs) == 0:
        return None

    rw, rh = rotated.size
    ax = int(round(anchor[0] - rw / 2.0))
    ay = int(round(anchor[1] - rh / 2.0))
    ax = max(6, min(w - rw - 6, ax))
    ay = max(6, min(h - rh - 6, ay))

    tx0 = max(0.0, float(ax + xs.min() - 1))
    ty0 = max(0.0, float(ay + ys.min() - 1))
    tx1 = min(float(w), float(ax + xs.max() + 2))
    ty1 = min(float(h), float(ay + ys.max() + 2))
    cand_box = [tx0, ty0, tx1 - tx0, ty1 - ty0]

    # Enforce short side >= 12 px after letterbox to 640.
    if min(cand_box[2], cand_box[3]) * lb_scale < 12.2:
        return None

    # Prefer avoiding overlap with components/other text (~82% of the time).
    if rng.random() < 0.82:
        if any(_boxes_overlap(cand_box, eb, margin=3.0) for eb in existing_boxes):
            return None

    x1 = min(w, ax + rw)
    y1 = min(h, ay + rh)
    crop_w = x1 - ax
    crop_h = y1 - ay
    if crop_w <= 2 or crop_h <= 2:
        return None

    src = arr[:crop_h, :crop_w]
    a_f = src[:, :, 3:4].astype(np.float32) / 255.0
    src_bgr = src[:, :, [2, 1, 0]].astype(np.float32)
    dst_roi = canvas_bgr[ay:y1, ax:x1].astype(np.float32)
    canvas_bgr[ay:y1, ax:x1] = np.clip(src_bgr * a_f + dst_roi * (1.0 - a_f), 0, 255).astype(np.uint8)

    corners = np.array(
        [[tx0, ty0], [tx1, ty0], [tx1, ty1], [tx0, ty1]],
        dtype=float,
    )
    return cand_box, corners


def _build_queues(count: int, seed: int) -> tuple[list[str], list[str]]:
    """Build balanced shuffled queues for directional sources & future unsupported subtypes."""
    rng = random.Random(seed + 10_000)
    dir_q: list[str] = []
    unsup_q: list[str] = []
    while len(dir_q) < count * 8:
        chunk = list(DIRECTIONAL_CLASSES)
        rng.shuffle(chunk)
        dir_q.extend(chunk)
    while len(unsup_q) < count * 4:
        chunk = list(WEIGHTED_UNSUPPORTED_POOL)
        rng.shuffle(chunk)
        unsup_q.extend(chunk)
    return dir_q, unsup_q


def _draw_hard_negatives(
    canvas: np.ndarray,
    wire_mask: np.ndarray,
    img_w: int,
    img_h: int,
    ink_bgr: tuple[int, int, int],
    stroke_w: int,
    jitter_px: float,
    bg_type: str,
    placed_pre_boxes: list[list[float]],
    rng: random.Random,
) -> None:
    """Draw unlabeled hard negatives targeting v1 extra-box false positives:
      - long straight/tilted/wobbly wires & cut-off edge wire stubs
      - broken/dashed wire gaps (NOT capacitors or unsupported)
      - loose external +/- signs & standalone directional arrows (NOT vsrc/isrc/unsupported)
      - subtle colored teacher arrows/ticks on digital_whiteboard style
    """
    # 1. Cut-off edge wire stubs / extra tilted stray wires (~55%).
    n_stray = rng.randint(1, 3) if rng.random() < 0.55 else 0
    for _ in range(n_stray):
        edge_side = rng.choice(["left", "right", "top", "bottom"])
        ln = rng.uniform(55.0, 180.0)
        ang_jitter = rng.uniform(-0.22, 0.22)
        if edge_side == "left":
            p0 = (0.0, rng.uniform(img_h * 0.12, img_h * 0.88))
            p1 = (ln * math.cos(ang_jitter), p0[1] + ln * math.sin(ang_jitter))
        elif edge_side == "right":
            p0 = (img_w - 1.0, rng.uniform(img_h * 0.12, img_h * 0.88))
            p1 = (img_w - 1.0 - ln * math.cos(ang_jitter), p0[1] + ln * math.sin(ang_jitter))
        elif edge_side == "top":
            p0 = (rng.uniform(img_w * 0.12, img_w * 0.88), 0.0)
            p1 = (p0[0] + ln * math.sin(ang_jitter), ln * math.cos(ang_jitter))
        else:
            p0 = (rng.uniform(img_w * 0.12, img_w * 0.88), img_h - 1.0)
            p1 = (p0[0] + ln * math.sin(ang_jitter), img_h - 1.0 - ln * math.cos(ang_jitter))
        # Avoid stomping directly onto labeled component boxes.
        sb = [min(p0[0], p1[0]), min(p0[1], p1[1]), abs(p1[0] - p0[0]) + 4, abs(p1[1] - p0[1]) + 4]
        if any(_boxes_overlap(sb, b, margin=8.0) for b in placed_pre_boxes):
            continue
        ts = np.linspace(0.0, 1.0, 6)
        pts = np.column_stack([p0[0] + (p1[0] - p0[0]) * ts, p0[1] + (p1[1] - p0[1]) * ts])
        pts = _jitter_polyline(pts, rng, max(0.5, jitter_px * 1.1))
        pts_i = np.round(pts).astype(np.int32).reshape((-1, 1, 2))
        cv2.polylines(canvas, [pts_i], False, ink_bgr, max(1, stroke_w - rng.choice([0, 1])), cv2.LINE_AA)
        cv2.polylines(wire_mask, [pts_i], False, 255, stroke_w, cv2.LINE_AA)

    # 2. Broken / gapped wire segment in free margin (~35%) — NOT capacitor/unsupported.
    if rng.random() < 0.35:
        horiz = rng.random() < 0.5
        cx = rng.uniform(img_w * 0.12, img_w * 0.88)
        cy = rng.uniform(img_h * 0.12, img_h * 0.88)
        half = rng.uniform(36.0, 72.0)
        gap = rng.uniform(8.0, 18.0)
        if horiz:
            seg_box = [cx - half, cy - 10, 2 * half, 20]
            segs = [((cx - half, cy), (cx - gap * 0.5, cy)), ((cx + gap * 0.5, cy), (cx + half, cy))]
        else:
            seg_box = [cx - 10, cy - half, 20, 2 * half]
            segs = [((cx, cy - half), (cx, cy - gap * 0.5)), ((cx, cy + gap * 0.5), (cx, cy + half))]
        if not any(_boxes_overlap(seg_box, b, margin=12.0) for b in placed_pre_boxes):
            for pa, pb in segs:
                cv2.line(canvas, (int(pa[0]), int(pa[1])), (int(pb[0]), int(pb[1])), ink_bgr, stroke_w, cv2.LINE_AA)
                cv2.line(wire_mask, (int(pa[0]), int(pa[1])), (int(pb[0]), int(pb[1])), 255, stroke_w, cv2.LINE_AA)

    # 3. Loose external +/- signs or standalone current arrow outside any circle (~45%).
    n_loose = rng.randint(1, 2) if rng.random() < 0.45 else 0
    for _ in range(n_loose):
        cx = rng.uniform(img_w * 0.08, img_w * 0.92)
        cy = rng.uniform(img_h * 0.08, img_h * 0.92)
        kind = rng.choice(["plus", "minus", "arrow"])
        col = ink_bgr
        if bg_type == "digital_whiteboard" and rng.random() < 0.65:
            col = rng.choice([(200, 90, 20), (20, 100, 225)])
        lbox = [cx - 24, cy - 24, 48, 48]
        if any(_boxes_overlap(lbox, b, margin=12.0) for b in placed_pre_boxes):
            continue
        t_ln = max(1, min(3, stroke_w - 1))
        if kind == "plus":
            arm = rng.uniform(6.0, 11.0)
            cv2.line(canvas, (int(cx - arm), int(cy)), (int(cx + arm), int(cy)), col, t_ln, cv2.LINE_AA)
            cv2.line(canvas, (int(cx), int(cy - arm)), (int(cx), int(cy + arm)), col, t_ln, cv2.LINE_AA)
        elif kind == "minus":
            arm = rng.uniform(6.0, 11.0)
            cv2.line(canvas, (int(cx - arm), int(cy)), (int(cx + arm), int(cy)), col, t_ln, cv2.LINE_AA)
        else:
            ang = rng.choice([0.0, math.pi * 0.5, math.pi, -math.pi * 0.5]) + rng.uniform(-0.18, 0.18)
            ln = rng.uniform(22.0, 42.0)
            x1, y1 = cx - math.cos(ang) * ln * 0.5, cy - math.sin(ang) * ln * 0.5
            x2, y2 = cx + math.cos(ang) * ln * 0.5, cy + math.sin(ang) * ln * 0.5
            cv2.arrowedLine(canvas, (int(x1), int(y1)), (int(x2), int(y2)), col, t_ln, tipLength=0.30, line_type=cv2.LINE_AA)


def _pop_matching(queue: list[str], predicate, fallback: list[str], rng: random.Random) -> str:
    for i, item in enumerate(queue[:48]):
        if predicate(item):
            return queue.pop(i)
    return rng.choice(fallback)


def generate_sample(
    sample_id: int,
    stem: str,
    split: str,
    topology_id: str,
    style_seed: int,
    dir_q: list[str],
    unsup_q: list[str],
    font_paths: list[Path],
    out_dir: Path,
) -> tuple[dict[str, Any], list[dict[str, Any]], list[dict[str, Any]]]:
    """Generate one synthetic circuit image, wire mask, VisionInput JSON, and labels."""
    rng = random.Random(style_seed)
    img_w, img_h = rng.choice(NATIVE_ASPECT_RATIOS)
    bg_type = rng.choices(BACKGROUNDS, weights=BACKGROUND_WEIGHTS, k=1)[0]
    canvas = _make_background(img_w, img_h, bg_type, rng)
    wire_mask = np.zeros((img_h, img_w), dtype=np.uint8)
    ink_bgr = _choose_ink_bgr(bg_type, rng)

    # ~60% of circuits are pure Circuits-1 (0 unsupported symbols).
    is_pure_c1 = rng.random() < 0.60

    # Build a connected grid with 1..3 closed meshes (2..3 rows, 2..4 cols).
    cols = rng.choice([2, 3, 3, 4]) if img_w >= img_h else rng.choice([2, 2, 3])
    rows = rng.choice([2, 2, 3]) if img_h >= img_w else rng.choice([2, 2, 3])

    edges: list[tuple[tuple[int, int], tuple[int, int], bool]] = []
    for r in range(rows):
        for c in range(cols - 1):
            edges.append(((c, r), (c + 1, r), True))
    for r in range(rows - 1):
        for c in range(cols):
            edges.append(((c, r), (c, r + 1), False))

    rng.shuffle(edges)
    max_comp = min(12, len(edges))
    min_comp = min(2, max_comp)
    target_n = rng.randint(max(min_comp, min(4, max_comp)), max_comp)
    comp_edges = edges[:target_n]
    wire_edges = edges[target_n:]

    # Decide how many unsupported slots this circuit gets (0 for pure C1).
    n_unsup = 0 if is_pure_c1 else rng.randint(1, min(3, max(1, target_n // 2)))
    unsup_indices = set(rng.sample(range(target_n), k=n_unsup)) if n_unsup > 0 else set()

    # Generous cell spacing relative to symbol body size so clear wire leads separate parts.
    cell_x = 160.0
    cell_y = 160.0
    grid_w = (cols - 1) * cell_x
    grid_h = (rows - 1) * cell_y

    # Account for outer symbol overhang (ground below bottom row + component bodies/text).
    total_local_w = grid_w + 135.0
    total_local_h = grid_h + 185.0

    # Framing: ~75% tightly/normally framed (55%–92% fill), ~25% looser wide shots (35%–55% fill).
    tight_shot = rng.random() < 0.75
    target_fill = rng.uniform(0.58, 0.90) if tight_shot else rng.uniform(0.36, 0.54)
    scale_x = (img_w * target_fill) / max(1.0, total_local_w)
    scale_y = (img_h * target_fill) / max(1.0, total_local_h)
    circuit_scale = min(scale_x, scale_y)

    # Cap max scale so 2-component circuits still look proportional and stay inside frame.
    circuit_scale = min(circuit_scale, min(img_w, img_h) / 310.0)
    tilt_deg = rng.uniform(-5.0, 5.0)

    # Pen stroke width capped carefully relative to scaled symbol size.
    raw_stroke = rng.uniform(2.0, 4.4) * max(0.75, min(1.35, circuit_scale))
    stroke_w = max(2, min(6, int(round(raw_stroke))))
    jitter_px = rng.uniform(0.0, 1.35)

    # Off-center placement strictly within remaining margin.
    used_w = total_local_w * circuit_scale
    used_h = total_local_h * circuit_scale
    max_dx = max(0.0, (img_w - used_w) * 0.34)
    max_dy = max(0.0, (img_h - used_h) * 0.34)
    origin_x = img_w * 0.5 + rng.uniform(-max_dx, max_dx)
    origin_y = img_h * 0.48 + rng.uniform(-max_dy, max_dy)

    def grid_to_img(gx: float, gy: float) -> tuple[float, float]:
        local = np.array([[(gx - (cols - 1) * 0.5) * cell_x, (gy - (rows - 1) * 0.5) * cell_y]], dtype=float)
        world = _transform_points(local, (origin_x, origin_y), tilt_deg, scale=circuit_scale)[0]
        return float(world[0]), float(world[1])

    # Precompute letterbox scale & mild perspective homography H.
    lb_scale = 640.0 / float(max(img_w, img_h))
    H = _make_mild_homography(img_w, img_h, rng)

    # Collect pending annotations before applying homography H.
    pending_coco: list[dict[str, Any]] = []
    pending_raw: list[dict[str, Any]] = []
    pending_vi_comps: list[dict[str, Any]] = []
    pending_vi_juncs: list[dict[str, Any]] = []
    pending_vi_texts: list[dict[str, Any]] = []
    pending_vi_segs: list[dict[str, Any]] = []
    placed_pre_boxes: list[list[float]] = []

    def add_wire_segment(p1: tuple[float, float], p2: tuple[float, float]) -> None:
        pts = np.array([[p1[0], p1[1]], [p2[0], p2[1]]], dtype=float)
        if jitter_px > 0.25:
            ts = np.linspace(0.0, 1.0, 5)
            pts = np.column_stack([
                p1[0] + (p2[0] - p1[0]) * ts,
                p1[1] + (p2[1] - p1[1]) * ts,
            ])
            pts = _jitter_polyline(pts, rng, jitter_px * 0.65)
        pts_i = np.round(pts).astype(np.int32).reshape((-1, 1, 2))
        cv2.polylines(canvas, [pts_i], False, ink_bgr, stroke_w, cv2.LINE_AA)
        cv2.polylines(wire_mask, [pts_i], False, 255, stroke_w, cv2.LINE_AA)
        wp = _apply_homography(np.array([p1, p2], dtype=float), H)
        pending_vi_segs.append({
            "p1": {"x": round(float(max(0.0, min(img_w, wp[0, 0]))), 2), "y": round(float(max(0.0, min(img_h, wp[0, 1]))), 2)},
            "p2": {"x": round(float(max(0.0, min(img_w, wp[1, 0]))), 2), "y": round(float(max(0.0, min(img_h, wp[1, 1]))), 2)},
            "score": 1.0,
        })

    # 1. Pure wire edges.
    for (c1, r1), (c2, r2), _ in wire_edges:
        add_wire_segment(grid_to_img(c1, r1), grid_to_img(c2, r2))

    # 2. Optional dot-free wire crossing (NO junction annotation).
    if rng.random() < 0.45 and cols >= 3 and rows >= 2:
        mc = rng.randint(0, cols - 2)
        mr = rng.randint(0, rows - 2)
        add_wire_segment(grid_to_img(mc + 0.16, mr + 0.5), grid_to_img(mc + 0.84, mr + 0.5))
        add_wire_segment(grid_to_img(mc + 0.5, mr + 0.16), grid_to_img(mc + 0.5, mr + 0.84))

    # 3. Component edges (more resistors on pure C1 circuits, balanced sources & unsupported subtypes).
    pending_text_requests: list[tuple[str, int, tuple[float, float], bool]] = []
    for idx, ((c1, r1), (c2, r2), is_h) in enumerate(comp_edges, start=1):
        if (idx - 1) in unsup_indices:
            if is_h:
                subtype = _pop_matching(
                    unsup_q,
                    lambda s: s not in ("capacitor_v", "inductor_v"),
                    ["capacitor_h", "inductor_h", "ac_vsrc", "switch", "opamp", "diode", "zener", "bjt_npn", "bjt_pnp", "mosfet_n", "mosfet_p"],
                    rng,
                )
            else:
                subtype = _pop_matching(
                    unsup_q,
                    lambda s: s not in ("capacitor_h", "inductor_h"),
                    ["capacitor_v", "inductor_v", "ac_vsrc", "switch", "opamp", "diode", "zener", "bjt_npn", "bjt_pnp", "mosfet_n", "mosfet_p"],
                    rng,
                )
        else:
            # Higher resistor frequency on pure C1 circuits (~45% resistors, ~55% directional sources).
            res_prob = 0.46 if is_pure_c1 else 0.34
            if rng.random() < res_prob:
                subtype = "resistor_h" if is_h else "resistor_v"
            else:
                if is_h:
                    subtype = _pop_matching(
                        dir_q,
                        lambda s: s.endswith("_left") or s.endswith("_right"),
                        ["vsrc_left", "vsrc_right", "isrc_left", "isrc_right", "dvsrc_left", "dvsrc_right", "disrc_left", "disrc_right"],
                        rng,
                    )
                else:
                    subtype = _pop_matching(
                        dir_q,
                        lambda s: s.endswith("_up") or s.endswith("_down"),
                        ["vsrc_up", "vsrc_down", "isrc_up", "isrc_down", "dvsrc_up", "dvsrc_down", "disrc_up", "disrc_down"],
                        rng,
                    )

        cat_id = map_subtype_to_v1_id(subtype)
        center = grid_to_img((c1 + c2) * 0.5, (r1 + r2) * 0.5)

        # Vary orientation of switch, opamp, diode, zener (not always pointing right).
        if subtype in ("switch", "opamp", "diode", "zener"):
            base_angle = rng.choice([0.0, 180.0]) if is_h else rng.choice([90.0, 270.0])
            orientation = {0.0: "right", 90.0: "down", 180.0: "left", 270.0: "up"}[base_angle]
        elif subtype in ("resistor_h", "capacitor_h", "inductor_h", "ac_vsrc", "bjt_npn", "bjt_pnp", "mosfet_n", "mosfet_p"):
            base_angle = 0.0 if is_h else 90.0
            orientation = "h" if is_h else "v"
        elif subtype in ("resistor_v", "capacitor_v", "inductor_v"):
            base_angle = 90.0
            orientation = "v"
        else:
            orientation = subtype.split("_")[-1]
            base_angle = DIRECTION_ANGLE_DEG[orientation]

        total_angle = base_angle + tilt_deg
        allow_color = (bg_type == "digital_whiteboard") or (rng.random() < 0.25)
        geom = build_symbol_geometry(subtype, rng=rng, unit=42.0, span=160.0, allow_color_fill=allow_color)
        # Inner detail stroke capped strictly so +/- never fuse with diamond walls.
        inner_cap = max(1, min(stroke_w - 1 if stroke_w >= 3 else 2, int(round(12.0 * circuit_scale * 0.24))))

        _draw_primitives(
            canvas, geom.lead_strokes, center, total_angle, circuit_scale,
            ink_bgr, stroke_w, inner_cap, rng, jitter_px * 0.45,
        )
        _draw_primitives(
            wire_mask, geom.lead_strokes, center, total_angle, circuit_scale,
            255, stroke_w, inner_cap, rng, jitter_px * 0.45,
        )
        body_pts: list[np.ndarray] = []
        _draw_primitives(
            canvas, geom.body_strokes, center, total_angle, circuit_scale,
            ink_bgr, stroke_w, inner_cap, rng, jitter_px * 0.45, collect_points=body_pts,
        )

        # Record pre-warp bbox for text collision avoidance.
        pre_bbox = _bbox_from_points(body_pts, pad=stroke_w * 0.5 + 1.0, w=img_w, h=img_h)
        if pre_bbox is None:
            continue
        placed_pre_boxes.append(pre_bbox)

        # Project EXACT body stroke points through homography H before taking min/max!
        warped_body = [_apply_homography(bp, H) for bp in body_pts]
        bbox = _bbox_from_points(warped_body, pad=stroke_w * 0.5 + 1.0, w=img_w, h=img_h)
        if bbox is None:
            continue

        pins_world = _transform_points(np.array(geom.pins_local, dtype=float), center, total_angle, scale=circuit_scale)
        pins_warped = _apply_homography(pins_world, H)
        pins_xy = [
            {"x": round(float(max(0.0, min(img_w, p[0]))), 2), "y": round(float(max(0.0, min(img_h, p[1]))), 2)}
            for p in pins_warped
        ]

        pending_coco.append({
            "image_id": sample_id,
            "category_id": cat_id,
            "bbox": bbox,
            "area": round(bbox[2] * bbox[3], 2),
            "iscrowd": 0,
        })
        pending_raw.append({
            "image_id": sample_id,
            "category_id": cat_id,
            "category_name": CLASSES[cat_id],
            "subtype": subtype,
            "variant": geom.variant,
            "orientation": orientation,
            "polarity_known": True,
            "bbox": bbox,
            "pins": pins_xy,
            "topology_id": topology_id,
            "style_seed": style_seed,
        })
        pending_vi_comps.append({
            "kind": _subtype_to_vision_kind(subtype),
            "box": {
                "left": bbox[0],
                "top": bbox[1],
                "right": round(bbox[0] + bbox[2], 2),
                "bottom": round(bbox[1] + bbox[3], 2),
            },
            "pins": pins_xy,
            "score": 1.0,
            "polarityKnown": True,
        })

        if rng.random() < 0.78:
            pending_text_requests.append((subtype, idx, center, is_h))

    # 4. Upright ground symbol (~72% present).
    if rng.random() < 0.72:
        g_col = rng.randint(0, cols - 1)
        g_node = grid_to_img(g_col, rows - 1)
        geom_g = build_symbol_geometry("ground", rng=rng, unit=42.0, span=160.0)
        stem_len = -geom_g.pins_local[0][1]
        g_center = (
            g_node[0] - math.sin(math.radians(tilt_deg)) * stem_len * circuit_scale,
            g_node[1] + math.cos(math.radians(tilt_deg)) * stem_len * circuit_scale,
        )
        _draw_primitives(
            canvas, geom_g.lead_strokes, g_center, tilt_deg, circuit_scale,
            ink_bgr, stroke_w, stroke_w, rng, jitter_px * 0.35,
        )
        _draw_primitives(
            wire_mask, geom_g.lead_strokes, g_center, tilt_deg, circuit_scale,
            255, stroke_w, stroke_w, rng, jitter_px * 0.35,
        )
        g_pts: list[np.ndarray] = []
        _draw_primitives(
            canvas, geom_g.body_strokes, g_center, tilt_deg, circuit_scale,
            ink_bgr, stroke_w, stroke_w, rng, jitter_px * 0.35, collect_points=g_pts,
        )
        pre_g = _bbox_from_points(g_pts, pad=stroke_w * 0.5 + 1.0, w=img_w, h=img_h)
        if pre_g is not None:
            placed_pre_boxes.append(pre_g)
        warped_g = [_apply_homography(gp, H) for gp in g_pts]
        gbbox = _bbox_from_points(warped_g, pad=stroke_w * 0.5 + 1.0, w=img_w, h=img_h)
        if gbbox is not None:
            gp_w = _apply_homography(np.array([g_node], dtype=float), H)[0]
            pin_top = {"x": round(float(max(0.0, min(img_w, gp_w[0]))), 2), "y": round(float(max(0.0, min(img_h, gp_w[1]))), 2)}
            pending_coco.append({
                "image_id": sample_id,
                "category_id": GROUND_ID,
                "bbox": gbbox,
                "area": round(gbbox[2] * gbbox[3], 2),
                "iscrowd": 0,
            })
            pending_raw.append({
                "image_id": sample_id,
                "category_id": GROUND_ID,
                "category_name": "ground",
                "subtype": "ground",
                "orientation": "upright",
                "polarity_known": True,
                "bbox": gbbox,
                "pins": [pin_top],
                "topology_id": topology_id,
                "style_seed": style_seed,
            })
            pending_vi_comps.append({
                "kind": "ground",
                "box": {
                    "left": gbbox[0],
                    "top": gbbox[1],
                    "right": round(gbbox[0] + gbbox[2], 2),
                    "bottom": round(gbbox[1] + gbbox[3], 2),
                },
                "pins": [pin_top],
                "score": 1.0,
                "polarityKnown": True,
            })

    # 5. Text labels (placed adjacent to components, avoiding most overlaps, >=12 px at 640!).
    for subtype, idx, center, is_h in pending_text_requests:
        label_text = _sample_label_text(subtype, idx, rng)
        font_sz = max(20, int(round(rng.uniform(22, 30) * max(0.85, min(1.3, circuit_scale)))))
        side = rng.choice([-1.0, 1.0])
        offset_dist = rng.uniform(46.0, 62.0) * circuit_scale
        res = None
        # Try preferred side, then opposite side so labels stay uncluttered.
        for s_try in (side, -side):
            if is_h:
                t_anchor = (center[0] + rng.uniform(-12, 12), center[1] + s_try * offset_dist)
            else:
                t_anchor = (center[0] + s_try * offset_dist, center[1] + rng.uniform(-10, 10))
            res = _draw_text_label(
                canvas, label_text, t_anchor, font_paths, font_sz, ink_bgr, tilt_deg, rng,
                lb_scale=lb_scale, existing_boxes=placed_pre_boxes,
            )
            if res is not None:
                break
        if res is None:
            continue
        pre_tb, tb_corners = res
        placed_pre_boxes.append(pre_tb)
        warped_tb = _apply_homography(tb_corners, H)
        tbbox = _bbox_from_points([warped_tb], pad=0.0, w=img_w, h=img_h)
        if tbbox is None or min(tbbox[2], tbbox[3]) * lb_scale < 12.0:
            continue
        pending_coco.append({
            "image_id": sample_id,
            "category_id": TEXT_ID,
            "bbox": tbbox,
            "area": round(tbbox[2] * tbbox[3], 2),
            "iscrowd": 0,
        })
        pending_raw.append({
            "image_id": sample_id,
            "category_id": TEXT_ID,
            "category_name": "text",
            "subtype": "text",
            "text": label_text,
            "bbox": tbbox,
            "topology_id": topology_id,
            "style_seed": style_seed,
        })
        pending_vi_texts.append({
            "box": {
                "left": tbbox[0],
                "top": tbbox[1],
                "right": round(tbbox[0] + tbbox[2], 2),
                "bottom": round(tbbox[1] + tbbox[3], 2),
            }
        })

    # 6. Junction dots at ~50% of degree >= 3 nodes ONLY (square >= 12 px at 640).
    #    The other ~50% stay dot-free — with subtle ink thickening on some — NEVER labeled junction!
    deg: dict[tuple[int, int], int] = {}
    for (c1, r1), (c2, r2), _ in edges:
        deg[(c1, r1)] = deg.get((c1, r1), 0) + 1
        deg[(c2, r2)] = deg.get((c2, r2), 0) + 1

    min_j_side_native = max(14.5 / lb_scale, stroke_w * 3.8)
    for node, d in deg.items():
        jx, jy = grid_to_img(node[0], node[1])
        if d >= 3 and rng.random() < 0.50:
            dot_r = max(int(round(stroke_w * 1.5)), int(round(4.8 / lb_scale)))
            cv2.circle(canvas, (int(round(jx)), int(round(jy))), dot_r, ink_bgr, -1, cv2.LINE_AA)
            jw = _apply_homography(np.array([[jx, jy]], dtype=float), H)[0]
            jwx, jwy = float(jw[0]), float(jw[1])
            half = max(min_j_side_native * 0.5, dot_r + 2.0)
            x0 = max(0.0, jwx - half)
            y0 = max(0.0, jwy - half)
            x1 = min(float(img_w), jwx + half)
            y1 = min(float(img_h), jwy + half)
            jbbox = [round(x0, 2), round(y0, 2), round(x1 - x0, 2), round(y1 - y0, 2)]
            if min(jbbox[2], jbbox[3]) * lb_scale < 12.0:
                continue
            pending_coco.append({
                "image_id": sample_id,
                "category_id": JUNCTION_ID,
                "bbox": jbbox,
                "area": round(jbbox[2] * jbbox[3], 2),
                "iscrowd": 0,
            })
            pending_raw.append({
                "image_id": sample_id,
                "category_id": JUNCTION_ID,
                "category_name": "junction",
                "subtype": "junction",
                "bbox": jbbox,
                "point": {"x": round(jwx, 2), "y": round(jwy, 2)},
                "topology_id": topology_id,
                "style_seed": style_seed,
            })
            pending_vi_juncs.append({
                "point": {"x": round(jwx, 2), "y": round(jwy, 2)},
                "score": 1.0,
            })
        elif d >= 2 and rng.random() < 0.45:
            # Subtle natural ink thickening on dot-free corners / T-joints (hard negative, NO label!).
            thick_r = max(1, int(round(stroke_w * rng.uniform(0.60, 0.90))))
            cv2.circle(canvas, (int(round(jx)), int(round(jy))), thick_r, ink_bgr, -1, cv2.LINE_AA)

    # 7. Unlabeled hard negatives (edge wire stubs, broken wires, loose +/- and arrows).
    _draw_hard_negatives(
        canvas, wire_mask, img_w, img_h, ink_bgr, stroke_w, jitter_px, bg_type, placed_pre_boxes, rng
    )

    # Apply the EXACT same mild perspective homography H to both photo canvas and wire mask!
    canvas_warped = cv2.warpPerspective(
        canvas, H, (img_w, img_h),
        flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE,
    )
    mask_warped = cv2.warpPerspective(
        wire_mask, H, (img_w, img_h),
        flags=cv2.INTER_NEAREST, borderMode=cv2.BORDER_CONSTANT, borderValue=0,
    )

    photo = _apply_photo_degradations(canvas_warped, rng, bg_type=bg_type)

    img_rel = f"images/{stem}.jpg"
    mask_rel = f"wire_masks/{stem}.png"
    vi_rel = f"vision_input/{stem}.json"

    img_path = out_dir / split / img_rel
    mask_path = out_dir / split / mask_rel
    vi_path = out_dir / split / vi_rel
    img_path.parent.mkdir(parents=True, exist_ok=True)
    mask_path.parent.mkdir(parents=True, exist_ok=True)
    vi_path.parent.mkdir(parents=True, exist_ok=True)

    cv2.imwrite(str(img_path), photo, [int(cv2.IMWRITE_JPEG_QUALITY), rng.randint(82, 95)])
    cv2.imwrite(str(mask_path), mask_warped)

    vision_input = {
        "version": 1,
        "width": float(img_w),
        "height": float(img_h),
        "components": pending_vi_comps,
        "junctions": pending_vi_juncs,
        "texts": pending_vi_texts,
        "segments": pending_vi_segs,
    }
    vi_path.write_text(json.dumps(vision_input, indent=2), encoding="utf-8")

    image_entry = {
        "id": sample_id,
        "file_name": img_rel,
        "wire_mask": mask_rel,
        "vision_input": vi_rel,
        "width": img_w,
        "height": img_h,
        "topology_id": topology_id,
        "style_seed": style_seed,
        "background": bg_type,
        "pure_circuits_1": is_pure_c1,
        "tilt_deg": round(tilt_deg, 2),
        "num_components": len(pending_vi_comps),
    }
    return image_entry, pending_coco, pending_raw


def _color_for_category(cat_id: int) -> tuple[int, int, int]:
    if cat_id in (0, 1):
        return (0, 150, 136)
    if 2 <= cat_id <= 5:
        return (33, 150, 243)
    if 6 <= cat_id <= 9:
        return (233, 30, 99)
    if 10 <= cat_id <= 13:
        return (255, 152, 0)
    if 14 <= cat_id <= 17:
        return (156, 39, 176)
    if cat_id == GROUND_ID:
        return (76, 175, 80)
    if cat_id == JUNCTION_ID:
        return (0, 0, 255)
    if cat_id == TEXT_ID:
        return (120, 120, 120)
    return (0, 80, 255)


def build_samples_grid(out_dir: Path, records: list[tuple[str, dict[str, Any], list[dict[str, Any]]]]) -> Path:
    chosen = records[:20]
    cols = 5
    rows = max(1, math.ceil(len(chosen) / cols))
    tile_w, tile_h = 320, 260
    grid = np.full((rows * tile_h, cols * tile_w, 3), 245, dtype=np.uint8)

    for i, (split, img_entry, anns) in enumerate(chosen):
        img = cv2.imread(str(out_dir / split / img_entry["file_name"]))
        if img is None:
            continue
        vis = img.copy()
        for a in anns:
            x, y, bw, bh = a["bbox"]
            col = _color_for_category(a["category_id"])
            cv2.rectangle(vis, (int(x), int(y)), (int(x + bw), int(y + bh)), col, 2)
        lb, _ = letterbox_top_left(vis, target_size=240, pad_value=235)
        r, c = divmod(i, cols)
        y0 = r * tile_h + 18
        x0 = c * tile_w + 40
        grid[y0:y0 + 240, x0:x0 + 240] = lb
        tag = "C1" if img_entry.get("pure_circuits_1") else "mix"
        label = f"{split} {img_entry['width']}x{img_entry['height']} {img_entry['background']} [{tag}]"
        cv2.putText(grid, label, (c * tile_w + 8, r * tile_h + 14), cv2.FONT_HERSHEY_SIMPLEX, 0.39, (30, 30, 30), 1, cv2.LINE_AA)

    path = out_dir / "samples_grid.png"
    cv2.imwrite(str(path), grid)
    return path


def build_crops_grid(
    out_dir: Path,
    records: list[tuple[str, dict[str, Any], list[dict[str, Any]]]],
    crops_per_dir: int = 8,
) -> Path:
    """Cut >=8 crops per directional class + 4 resistor_h/resistor_v + 3 per unsupported subtype
    from the 640x640 top-left letterboxed image, enlarged with INTER_NEAREST (no smoothing).
    """
    res_crops: dict[str, list[np.ndarray]] = {"resistor_h": [], "resistor_v": []}
    dir_crops: dict[str, list[np.ndarray]] = {name: [] for name in DIRECTIONAL_CLASSES}
    unsup_crops: dict[str, list[np.ndarray]] = {st: [] for st in UNSUPPORTED_SUBTYPES}
    crop_tile = 76
    label_w = 135

    for split, img_entry, raw_anns in records:
        img = cv2.imread(str(out_dir / split / img_entry["file_name"]))
        if img is None:
            continue
        lb, scale = letterbox_top_left(img, target_size=640, pad_value=114)
        for a in raw_anns:
            st = a["subtype"]
            x, y, bw, bh = a["bbox"]
            lx0 = max(0, int(math.floor(x * scale)) - 4)
            ly0 = max(0, int(math.floor(y * scale)) - 4)
            lx1 = min(640, int(math.ceil((x + bw) * scale)) + 4)
            ly1 = min(640, int(math.ceil((y + bh) * scale)) + 4)
            if lx1 <= lx0 or ly1 <= ly0:
                continue

            if st in res_crops and len(res_crops[st]) < 4:
                enlarged = cv2.resize(lb[ly0:ly1, lx0:lx1], (crop_tile - 4, crop_tile - 4), interpolation=cv2.INTER_NEAREST)
                res_crops[st].append(enlarged)
            elif st in dir_crops and len(dir_crops[st]) < crops_per_dir:
                enlarged = cv2.resize(lb[ly0:ly1, lx0:lx1], (crop_tile - 4, crop_tile - 4), interpolation=cv2.INTER_NEAREST)
                dir_crops[st].append(enlarged)
            elif st in unsup_crops:
                cap_n = 6 if st in ("capacitor_h", "capacitor_v", "inductor_h", "inductor_v", "opamp") else 3
                if len(unsup_crops[st]) < cap_n:
                    enlarged = cv2.resize(lb[ly0:ly1, lx0:lx1], (crop_tile - 4, crop_tile - 4), interpolation=cv2.INTER_NEAREST)
                    unsup_crops[st].append(enlarged)

    total_rows = 2 + len(DIRECTIONAL_CLASSES) + len(UNSUPPORTED_SUBTYPES)
    grid_w = label_w + crops_per_dir * crop_tile + 8
    grid_h = total_rows * crop_tile + 28
    grid = np.full((grid_h, grid_w, 3), 240, dtype=np.uint8)

    cv2.putText(
        grid,
        "640x640 Letterboxed Crops (INTER_NEAREST): resistor_h/v (4) + 16 Directional (8) + cap/ind/opamp (6) + other unsup (3)",
        (10, 18),
        cv2.FONT_HERSHEY_SIMPLEX,
        0.43,
        (20, 20, 20),
        1,
        cv2.LINE_AA,
    )

    row_idx = 0
    for name in ("resistor_h", "resistor_v"):
        y0 = 28 + row_idx * crop_tile
        cv2.putText(grid, name, (8, y0 + crop_tile // 2 + 4), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (0, 120, 100), 1, cv2.LINE_AA)
        for ci, tile in enumerate(res_crops[name]):
            x0 = label_w + ci * crop_tile + 2
            grid[y0 + 2:y0 + crop_tile - 2, x0:x0 + crop_tile - 4] = tile
        row_idx += 1

    for name in DIRECTIONAL_CLASSES:
        y0 = 28 + row_idx * crop_tile
        cv2.putText(grid, name, (8, y0 + crop_tile // 2 + 4), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (15, 76, 129), 1, cv2.LINE_AA)
        for ci, tile in enumerate(dir_crops[name]):
            x0 = label_w + ci * crop_tile + 2
            grid[y0 + 2:y0 + crop_tile - 2, x0:x0 + crop_tile - 4] = tile
        row_idx += 1

    for st in UNSUPPORTED_SUBTYPES:
        y0 = 28 + row_idx * crop_tile
        cv2.putText(grid, f"unsup:{st}", (6, y0 + crop_tile // 2 + 4), cv2.FONT_HERSHEY_SIMPLEX, 0.37, (180, 50, 20), 1, cv2.LINE_AA)
        for ci, tile in enumerate(unsup_crops[st]):
            x0 = label_w + ci * crop_tile + 2
            grid[y0 + 2:y0 + crop_tile - 2, x0:x0 + crop_tile - 4] = tile
        row_idx += 1

    path = out_dir / "crops_grid.png"
    cv2.imwrite(str(path), grid)
    return path


def generate_dataset(
    out_dir: Path,
    count: int,
    seed: int,
    split_counts: tuple[int, int, int] | None = None,
) -> None:
    # Remove stale files from prior runs if regenerating in the same folder.
    for split in ("train", "val", "test"):
        for sub in ("images", "wire_masks", "vision_input"):
            d = out_dir / split / sub
            if d.exists():
                for f in d.iterdir():
                    if f.is_file():
                        f.unlink()

    out_dir.mkdir(parents=True, exist_ok=True)
    font_paths = _discover_fonts()
    dir_q, unsup_q = _build_queues(count, seed)

    if split_counts is not None:
        n_train, n_val, n_test = split_counts
        if n_train + n_val + n_test != count:
            raise ValueError(
                f"split_counts {split_counts} must sum to count ({count})."
            )
    elif count >= 1000:
        n_train = int(round(count * 0.80))
        n_val = int(round(count * 0.10))
        n_test = count - n_train - n_val
    else:
        n_train = max(1, int(round(count * 0.70)))
        n_val = max(1, int(round(count * 0.15)))
        n_test = max(1, count - n_train - n_val)
        while n_train + n_val + n_test > count and n_train > 1:
            n_train -= 1

    split_plan = (["train"] * n_train) + (["val"] * n_val) + (["test"] * n_test)
    categories = [{"id": i, "name": name, "supercategory": "circuit"} for i, name in enumerate(CLASSES)]

    coco_by_split: dict[str, dict[str, Any]] = {
        s: {"info": {"description": "Circuit Vision v1 Synthetic Dataset", "version": "1.1"}, "categories": categories, "images": [], "annotations": []}
        for s in ("train", "val", "test")
    }
    raw_by_split: dict[str, dict[str, Any]] = {
        s: {"version": 1, "images": [], "annotations": []}
        for s in ("train", "val", "test")
    }

    global_ann_id = 1
    sample_records_coco: list[tuple[str, dict[str, Any], list[dict[str, Any]]]] = []
    sample_records_raw: list[tuple[str, dict[str, Any], list[dict[str, Any]]]] = []

    pure_c1_count = 0
    for i, split in enumerate(split_plan):
        sample_id = i + 1
        stem = f"{split}_{sample_id:04d}"
        topology_id = f"topo_{seed}_{sample_id:04d}"
        style_seed = seed * 100_003 + sample_id * 7919

        img_entry, coco_anns, raw_anns = generate_sample(
            sample_id=sample_id,
            stem=stem,
            split=split,
            topology_id=topology_id,
            style_seed=style_seed,
            dir_q=dir_q,
            unsup_q=unsup_q,
            font_paths=font_paths,
            out_dir=out_dir,
        )
        if img_entry["pure_circuits_1"]:
            pure_c1_count += 1

        for ca, ra in zip(coco_anns, raw_anns):
            ca["id"] = global_ann_id
            ra["id"] = global_ann_id
            global_ann_id += 1

        coco_by_split[split]["images"].append(img_entry)
        coco_by_split[split]["annotations"].extend(coco_anns)
        raw_by_split[split]["images"].append(img_entry)
        raw_by_split[split]["annotations"].extend(raw_anns)

        sample_records_coco.append((split, img_entry, coco_anns))
        sample_records_raw.append((split, img_entry, raw_anns))

    for split in ("train", "val", "test"):
        split_dir = out_dir / split
        split_dir.mkdir(parents=True, exist_ok=True)
        (split_dir / "annotations_coco.json").write_text(json.dumps(coco_by_split[split], indent=2), encoding="utf-8")
        (split_dir / "raw_annotations.json").write_text(json.dumps(raw_by_split[split], indent=2), encoding="utf-8")

    samples_grid = build_samples_grid(out_dir, sample_records_coco)
    crops_grid = build_crops_grid(out_dir, sample_records_raw, crops_per_dir=8)
    print(f"Generated {count} samples ({n_train} train / {n_val} val / {n_test} test; {pure_c1_count} pure Circuits-1) in {out_dir}")
    print(f"Samples grid: {samples_grid}")
    print(f"Crops grid:   {crops_grid}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate synthetic v1 22-class circuit dataset.")
    parser.add_argument(
        "--out-dir",
        "--output-dir",
        dest="out_dir",
        type=Path,
        default=Path(__file__).with_name("data"),
    )
    parser.add_argument("--count", type=int, default=60)
    parser.add_argument("--seed", type=int, default=2026)
    parser.add_argument(
        "--split-counts",
        nargs=3,
        type=int,
        metavar=("TRAIN", "VAL", "TEST"),
        default=None,
    )
    args = parser.parse_args()
    split_counts = tuple(args.split_counts) if args.split_counts else None
    generate_dataset(args.out_dir, args.count, args.seed, split_counts=split_counts)


if __name__ == "__main__":
    main()
