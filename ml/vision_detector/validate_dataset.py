"""Validate generated synthetic dataset against v1 22-class COCO & VisionInput specs."""

from __future__ import annotations

import argparse
import json
import math
from collections import Counter
from pathlib import Path
from typing import Any

import numpy as np

from classes import (
    CLASSES,
    JUNCTION_ID,
    TEXT_ID,
    UNSUPPORTED_ID,
    UNSUPPORTED_SUBTYPES,
    load_taxonomy_json,
)

EXPECTED_VISION_KINDS = {
    "resistor": 2,
    "voltageSource": 2,
    "currentSource": 2,
    "dependentVoltageSource": 2,
    "dependentCurrentSource": 2,
    "ground": 1,
    "unsupported": None,  # 0 or more allowed
}


def _validate_box(bbox: Any, w: float, h: float, ctx: str, errors: list[str]) -> None:
    if not isinstance(bbox, list) or len(bbox) != 4:
        errors.append(f"{ctx}: invalid bbox format {bbox!r}")
        return
    x, y, bw, bh = bbox
    if not all(isinstance(v, (int, float)) and math.isfinite(v) for v in bbox):
        errors.append(f"{ctx}: non-finite bbox {bbox!r}")
        return
    if bw <= 0 or bh <= 0:
        errors.append(f"{ctx}: non-positive bbox area {bbox!r}")
    if x < -1e-3 or y < -1e-3 or x + bw > w + 1e-2 or y + bh > h + 1e-2:
        errors.append(f"{ctx}: bbox {bbox!r} outside image bounds {w}x{h}")


def _validate_vision_input(path: Path, expected_w: float, expected_h: float, errors: list[str]) -> None:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        errors.append(f"{path}: failed to parse VisionInput JSON ({exc})")
        return

    if data.get("version") != 1:
        errors.append(f"{path}: expected version=1, got {data.get('version')!r}")
    if abs(float(data.get("width", -1)) - expected_w) > 1e-2:
        errors.append(f"{path}: width mismatch")
    if abs(float(data.get("height", -1)) - expected_h) > 1e-2:
        errors.append(f"{path}: height mismatch")

    for i, comp in enumerate(data.get("components", [])):
        kind = comp.get("kind")
        if kind not in EXPECTED_VISION_KINDS:
            errors.append(f"{path}: component[{i}] unknown kind {kind!r}")
            continue
        pins = comp.get("pins", [])
        req_pins = EXPECTED_VISION_KINDS[kind]
        if req_pins is not None and len(pins) != req_pins:
            errors.append(f"{path}: component[{i}] ({kind}) expected {req_pins} pins, got {len(pins)}")
        score = comp.get("score", -1)
        if not (0.0 <= float(score) <= 1.0):
            errors.append(f"{path}: component[{i}] score out of [0,1]: {score!r}")
        box = comp.get("box", {})
        if box.get("right", -1) < box.get("left", 0) or box.get("bottom", -1) < box.get("top", 0):
            errors.append(f"{path}: component[{i}] inverted box {box!r}")


def validate(data_dir: Path) -> int:
    errors: list[str] = []
    taxonomy_doc = load_taxonomy_json()
    taxonomy: dict[str, int] = taxonomy_doc["mapping"]

    splits = ("train", "val", "test")
    class_counts: Counter[int] = Counter()
    subtype_counts: Counter[str] = Counter()
    size_640_by_class: dict[int, list[float]] = {i: [] for i in range(len(CLASSES))}
    junction_min_px_640 = float("inf")
    text_min_short_px_640 = float("inf")
    pure_c1_images = 0

    seen_topos: dict[str, str] = {}
    seen_seeds: dict[int, str] = {}

    total_images = 0
    for split in splits:
        split_dir = data_dir / split
        coco_path = split_dir / "annotations_coco.json"
        raw_path = split_dir / "raw_annotations.json"
        if not coco_path.exists() or not raw_path.exists():
            errors.append(f"Missing annotations JSON in split '{split}'")
            continue

        coco = json.loads(coco_path.read_text(encoding="utf-8"))
        raw = json.loads(raw_path.read_text(encoding="utf-8"))

        cats = coco.get("categories", [])
        if [c.get("id") for c in cats] != list(range(len(CLASSES))):
            errors.append(f"{split}: category IDs do not match 0..21")
        if [c.get("name") for c in cats] != list(CLASSES):
            errors.append(f"{split}: category names do not match spec order")

        imgs_by_id = {im["id"]: im for im in coco.get("images", [])}
        total_images += len(imgs_by_id)
        for im in imgs_by_id.values():
            if im.get("pure_circuits_1") is True:
                pure_c1_images += 1

        for im in imgs_by_id.values():
            tid = im.get("topology_id")
            if tid in seen_topos and seen_topos[tid] != split:
                errors.append(f"Split leakage: topology_id {tid} in both {seen_topos[tid]} and {split}")
            seen_topos[tid] = split

            sseed = im.get("style_seed")
            if sseed in seen_seeds and seen_seeds[sseed] != split:
                errors.append(f"Split leakage: style_seed {sseed} in both {seen_seeds[sseed]} and {split}")
            seen_seeds[sseed] = split

            for key in ("file_name", "wire_mask", "vision_input"):
                p = split_dir / im[key]
                if not p.exists():
                    errors.append(f"{split}: missing {key} file {p}")
            vi_path = split_dir / im["vision_input"]
            if vi_path.exists():
                _validate_vision_input(vi_path, float(im["width"]), float(im["height"]), errors)

        for a in coco.get("annotations", []):
            cid = a.get("category_id")
            if not isinstance(cid, int) or not (0 <= cid < len(CLASSES)):
                errors.append(f"{split}: invalid COCO category_id {cid!r}")
                continue
            im = imgs_by_id.get(a["image_id"])
            if im is None:
                errors.append(f"{split}: annotation references unknown image_id {a['image_id']}")
                continue
            w, h = float(im["width"]), float(im["height"])
            _validate_box(a.get("bbox"), w, h, f"{split} coco ann {a.get('id')}", errors)
            class_counts[cid] += 1

            lb_scale = 640.0 / max(w, h)
            bw640 = float(a["bbox"][2]) * lb_scale
            bh640 = float(a["bbox"][3]) * lb_scale
            long640 = max(bw640, bh640)
            size_640_by_class[cid].append(long640)
            if cid == JUNCTION_ID:
                junction_min_px_640 = min(junction_min_px_640, min(bw640, bh640))
                if min(bw640, bh640) < 11.99:
                    errors.append(
                        f"{split}: junction ann {a.get('id')} smaller than 12px after letterbox "
                        f"({bw640:.2f}x{bh640:.2f} px)"
                    )
            if cid == TEXT_ID:
                short640 = min(bw640, bh640)
                text_min_short_px_640 = min(text_min_short_px_640, short640)
                if short640 < 11.99:
                    errors.append(
                        f"{split}: text ann {a.get('id')} short side smaller than 12px after letterbox "
                        f"({bw640:.2f}x{bh640:.2f} px)"
                    )

        for ra in raw.get("annotations", []):
            st = ra.get("subtype")
            if st not in taxonomy:
                errors.append(f"{split}: raw subtype {st!r} missing from taxonomy_v1_22.json")
            else:
                expected_id = taxonomy[st]
                if ra.get("category_id") != expected_id:
                    errors.append(
                        f"{split}: raw ann {ra.get('id')} subtype {st!r} has category_id "
                        f"{ra.get('category_id')} != taxonomy {expected_id}"
                    )
            if ra.get("category_id") == UNSUPPORTED_ID:
                subtype_counts[str(st)] += 1

    print(f"Validated {total_images} images across {splits} ({pure_c1_images} pure Circuits-1 / {total_images - pure_c1_images} with unsupported)")
    print(f"Errors: {len(errors)}")
    if errors:
        for e in errors[:30]:
            print(f"  ERROR: {e}")

    print("\n=== Class Counts & Letterbox-640 Long-Side Size (px) ===")
    print(f"{'ID':>2}  {'Class':<14}  {'Count':>5}  {'Min':>6}  {'P10':>6}  {'Med':>6}  {'P90':>6}  {'Max':>6}")
    for cid, name in enumerate(CLASSES):
        cnt = class_counts[cid]
        vals = size_640_by_class[cid]
        if vals:
            arr = np.array(vals, dtype=float)
            p10, med, p90 = np.percentile(arr, [10, 50, 90])
            print(
                f"{cid:>2}  {name:<14}  {cnt:>5}  "
                f"{arr.min():>6.1f}  {p10:>6.1f}  {med:>6.1f}  {p90:>6.1f}  {arr.max():>6.1f}"
            )
        else:
            print(f"{cid:>2}  {name:<14}  {cnt:>5}       -       -       -       -       -")

    print("\n=== Future Subtypes inside `unsupported` (class 21) ===")
    for st in UNSUPPORTED_SUBTYPES:
        print(f"  {st:<14}: {subtype_counts[st]:>4}")
    if math.isfinite(junction_min_px_640):
        print(f"\nMin junction side after letterbox to 640: {junction_min_px_640:.2f} px")
    if math.isfinite(text_min_short_px_640):
        print(f"Min text short side after letterbox to 640: {text_min_short_px_640:.2f} px")

    return 1 if errors else 0


def main() -> None:
    parser = argparse.ArgumentParser(description="Validate synthetic v1 circuit dataset.")
    parser.add_argument("--data-dir", type=Path, default=Path(__file__).with_name("data"))
    args = parser.parse_args()
    raise SystemExit(validate(args.data_dir))


if __name__ == "__main__":
    main()
