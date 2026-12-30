"""Mandatory verification that NoFlipMosaicDetection + TrainTransform NEVER flip."""

from __future__ import annotations

import json
import random
import sys
from pathlib import Path

import cv2
import numpy as np

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from exps.yolox_nano_circuit22 import Exp, NoFlipMosaicDetection, SplitCOCODataset
from yolox.data import TrainTransform


def _make_marker_dataset(root: Path) -> Path:
    """Create a tiny COCO dataset where EVERY box has a bright RED marker on its RIGHT
    half and a bright BLUE marker on its TOP half (so any H-flip or V-flip is unmistakable).
    """
    img_dir = root / "train"
    img_dir.mkdir(parents=True, exist_ok=True)
    images = []
    annotations = []
    ann_id = 1

    # Class 3 = vsrc_right, Class 7 = isrc_right
    for i in range(6):
        img = np.full((320, 320, 3), 230, dtype=np.uint8)
        # Left side: GREEN vertical strip (BGR: 0, 220, 0)
        # Right side: RED vertical strip (BGR: 0, 0, 230)
        # Top side (inside box): BLUE bar (BGR: 230, 0, 0)
        # Bottom side (inside box): YELLOW bar (BGR: 0, 220, 220)
        x1, y1, x2, y2 = 80, 90, 240, 230
        img[y1:y2, x1:x1 + 36] = (0, 220, 0)      # left = green
        img[y1:y2, x2 - 36:x2] = (0, 0, 230)      # right = red
        img[y1:y1 + 28, x1 + 40:x2 - 40] = (230, 0, 0)   # top = blue
        img[y2 - 28:y2, x1 + 40:x2 - 40] = (0, 220, 220) # bottom = yellow

        fname = f"marker_{i:02d}.png"
        cv2.imwrite(str(img_dir / fname), img)
        images.append({"id": i + 1, "file_name": fname, "width": 320, "height": 320})
        annotations.append({
            "id": ann_id,
            "image_id": i + 1,
            "category_id": 3 if i % 2 == 0 else 7,
            "bbox": [x1, y1, x2 - x1, y2 - y1],
            "area": (x2 - x1) * (y2 - y1),
            "iscrowd": 0,
        })
        ann_id += 1

    categories = [{"id": c, "name": f"cls_{c}", "supercategory": "circuit"} for c in range(22)]
    coco = {"categories": categories, "images": images, "annotations": annotations}
    (root / "train" / "annotations_coco.json").write_text(json.dumps(coco), encoding="utf-8")
    return root


def test_zero_flips_in_mosaic_mixup_and_train_transform(tmp_path: Path) -> None:
    random.seed(1234)
    np.random.seed(1234)

    ds_root = _make_marker_dataset(tmp_path / "marker_ds")
    base_ds = SplitCOCODataset(
        data_dir=str(ds_root),
        json_file="annotations_coco.json",
        name="train",
        img_size=(640, 640),
        preproc=TrainTransform(max_labels=120, flip_prob=0.0, hsv_prob=0.0),
    )

    exp = Exp()
    assert exp.flip_prob == 0.0
    assert exp.degrees <= 10.0

    mosaic_ds = NoFlipMosaicDetection(
        dataset=base_ds,
        mosaic=True,
        img_size=(640, 640),
        preproc=TrainTransform(max_labels=120, flip_prob=0.0, hsv_prob=0.0),
        degrees=exp.degrees,
        translate=exp.translate,
        mosaic_scale=exp.mosaic_scale,
        mixup_scale=exp.mixup_scale,
        shear=exp.shear,
        enable_mixup=True,
        mosaic_prob=1.0,
        mixup_prob=1.0,
    )

    checked_boxes = 0
    checked_v = 0
    for i in range(50):
        img_chw, labels, _, _ = mosaic_ds[i % len(mosaic_ds)]
        img = img_chw.transpose(1, 2, 0).astype(np.float32)  # HWC BGR
        assert img.shape == (640, 640, 3)

        valid = labels[labels[:, 3] > 1.0]
        assert len(valid) > 0
        for row in valid:
            cls_id, cx, cy, bw, bh = row
            assert 0 <= int(cls_id) < 22, f"Out-of-range class ID: {cls_id}"
            x1 = int(round(cx - bw / 2))
            x2 = int(round(cx + bw / 2))
            y1 = int(round(cy - bh / 2))
            y2 = int(round(cy + bh / 2))
            # Skip boxes clipped against the 640x640 border (missing one half of marker)
            if x1 <= 2 or y1 <= 2 or x2 >= 638 or y2 >= 638:
                continue
            if x2 - x1 < 40 or y2 - y1 < 40:
                continue

            patch = img[y1:y2, x1:x2]
            pw, ph = patch.shape[1], patch.shape[0]
            # Check horizontal orientation on unclipped boxes containing red vs green polarity
            left_strip = patch[:, : max(4, pw // 4)]
            right_strip = patch[:, pw - max(4, pw // 4) :]
            left_rg = float(left_strip[:, :, 2].mean() - left_strip[:, :, 1].mean())
            right_rg = float(right_strip[:, :, 2].mean() - right_strip[:, :, 1].mean())
            # A horizontal flip swaps RED (right, +rg) onto left and GREEN (left, -rg) onto right.
            assert not (left_rg > 20.0 and right_rg < -20.0), (
                f"Horizontal flip detected on sample {i}! left_rg={left_rg:.1f}, right_rg={right_rg:.1f}"
            )
            if right_rg > 20.0 and left_rg < -20.0:
                checked_boxes += 1

            # Check vertical orientation: top is BLUE (+by), bottom is YELLOW (-by).
            # A vertical flip swaps BLUE onto bottom and YELLOW onto top.
            top_strip = patch[: max(4, ph // 4), :]
            bot_strip = patch[ph - max(4, ph // 4) :, :]
            top_by = float(top_strip[:, :, 0].mean() - top_strip[:, :, 2].mean())
            bot_by = float(bot_strip[:, :, 0].mean() - bot_strip[:, :, 2].mean())
            assert not (top_by < -20.0 and bot_by > 20.0), (
                f"Vertical flip detected on sample {i}! top_by={top_by:.1f}, bot_by={bot_by:.1f}"
            )
            if top_by > 20.0 and bot_by < -20.0:
                checked_v += 1

    # Direct mixup() test on blank origin canvas (30 trials, zero blending noise):
    mixup_checked = 0
    for j in range(30):
        origin_blank = np.full((640, 640, 3), 114, dtype=np.uint8)
        origin_lbl = np.zeros((0, 5), dtype=np.float32)
        mixed_img, mixed_lbl = mosaic_ds.mixup(origin_blank, origin_lbl, (640, 640))
        for row in mixed_lbl:
            x1, y1, x2, y2 = [int(round(v)) for v in row[:4]]
            if x1 <= 2 or y1 <= 2 or x2 >= 638 or y2 >= 638 or x2 - x1 < 40 or y2 - y1 < 40:
                continue
            p = mixed_img[y1:y2, x1:x2].astype(np.float32)
            pw, ph = p.shape[1], p.shape[0]
            l_rg = float(p[:, : max(4, pw // 4), 2].mean() - p[:, : max(4, pw // 4), 1].mean())
            r_rg = float(p[:, pw - max(4, pw // 4) :, 2].mean() - p[:, pw - max(4, pw // 4) :, 1].mean())
            assert r_rg > 30.0 and l_rg < -30.0, (
                f"mixup() flipped horizontally on trial {j}! l_rg={l_rg:.1f}, r_rg={r_rg:.1f}"
            )
            t_by = float(p[: max(4, ph // 4), pw // 4 : 3 * pw // 4, 0].mean() - p[: max(4, ph // 4), pw // 4 : 3 * pw // 4, 2].mean())
            b_by = float(p[ph - max(4, ph // 4) :, pw // 4 : 3 * pw // 4, 0].mean() - p[ph - max(4, ph // 4) :, pw // 4 : 3 * pw // 4, 2].mean())
            assert t_by > 20.0 and b_by < -20.0, (
                f"mixup() flipped vertically on trial {j}! t_by={t_by:.1f}, b_by={b_by:.1f}"
            )
            mixup_checked += 1

    assert checked_boxes >= 10, f"Too few unclipped H-marker boxes verified: {checked_boxes}"
    assert checked_v >= 10, f"Too few unclipped V-marker boxes verified: {checked_v}"
    assert mixup_checked >= 10, f"Too few direct mixup() boxes verified: {mixup_checked}"
    print(
        f"PASS: Verified {checked_boxes} H + {checked_v} V mosaic boxes and {mixup_checked} "
        "direct mixup() boxes — ZERO flips detected!"
    )
