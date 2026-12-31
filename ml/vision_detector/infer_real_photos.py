#!/usr/bin/env python3
"""Standalone real-photo inference for YOLOX-Nano circuit detector (ONNX Runtime CPU).

Applies EXIF orientation (matching circuit_vision_native behavior), exact
SPEC_VISION_ONDEVICE.md preprocessing (BGR float32 0..255, top-left letterbox
to 640x640 padded with 114), validates manifest + SHA-256, and writes annotated
overlays, an optional grid, and a concise JSON/console summary.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any

import cv2
import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES

IMAGE_EXTENSIONS: frozenset[str] = frozenset({".jpg", ".jpeg", ".png", ".webp", ".bmp"})

# Component classes participating in class-agnostic component NMS (excludes 19: junction, 20: text).
COMPONENT_CLASS_IDS: frozenset[int] = frozenset(list(range(19)) + [21])

# Distinct BGR colors per symbol family (readable on light paper & whiteboards).
FAMILY_COLORS_BGR: dict[str, tuple[int, int, int]] = {
    "resistor": (136, 150, 0),
    "vsrc": (220, 100, 20),
    "isrc": (190, 155, 0),
    "dvsrc": (180, 45, 165),
    "disrc": (135, 0, 205),
    "ground": (35, 155, 25),
    "junction": (25, 25, 225),
    "text": (95, 95, 95),
    "unsupported": (0, 110, 255),
}


def _family_of(class_name: str) -> str:
    if class_name.startswith("resistor"):
        return "resistor"
    for prefix in ("vsrc", "isrc", "dvsrc", "disrc"):
        if class_name.startswith(prefix + "_"):
            return prefix
    return class_name


def _color_for(class_name: str) -> tuple[int, int, int]:
    return FAMILY_COLORS_BGR.get(_family_of(class_name), (0, 0, 0))


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _verify_manifest(model_path: Path, manifest_path: Path) -> dict[str, Any]:
    if not model_path.is_file():
        raise FileNotFoundError(f"ONNX model not found: {model_path}")
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Manifest not found: {manifest_path}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("version") != 1:
        raise ValueError(f"Unsupported manifest version: {manifest.get('version')!r} (expected 1)")
    if manifest.get("S") != 640:
        raise ValueError(f"Unexpected manifest input size S: {manifest.get('S')!r} (expected 640)")
    if manifest.get("classes") != list(CLASSES):
        raise ValueError("Manifest classes do not match exact v1 22-class order.")
    actual_sha = _sha256_file(model_path)
    if manifest.get("sha256") != actual_sha:
        raise ValueError(
            f"ONNX SHA-256 mismatch!\n  manifest: {manifest.get('sha256')}\n  actual:   {actual_sha}"
        )
    return manifest


def _load_image_exif_bgr(path: Path) -> tuple[np.ndarray, int]:
    """Load photo honoring EXIF Orientation tag, returning (BGR uint8 array, orientation_tag)."""
    with Image.open(path) as pil_img:
        exif = pil_img.getexif()
        orientation = int(exif.get(274, 1)) if exif else 1
        upright = ImageOps.exif_transpose(pil_img)
        rgb = upright.convert("RGB")
        arr_rgb = np.asarray(rgb, dtype=np.uint8)
    arr_bgr = cv2.cvtColor(arr_rgb, cv2.COLOR_RGB2BGR)
    return arr_bgr, orientation


def _letterbox_spec(img_bgr: np.ndarray, size: int = 640) -> tuple[np.ndarray, float]:
    """EXACT spec preprocessing: BGR, 0..255, float32, top-left letterbox padded with 114."""
    h, w = img_bgr.shape[:2]
    scale = min(size / float(h), size / float(w))
    nh = max(1, int(round(h * scale)))
    nw = max(1, int(round(w * scale)))
    resized = cv2.resize(img_bgr, (nw, nh), interpolation=cv2.INTER_LINEAR)
    padded = np.full((size, size, 3), 114, dtype=np.uint8)
    padded[:nh, :nw] = resized
    chw = np.ascontiguousarray(padded.transpose(2, 0, 1), dtype=np.float32)
    return chw[None, ...], scale


def _nms_xyxy(boxes: np.ndarray, scores: np.ndarray, iou_thr: float) -> list[int]:
    if len(boxes) == 0:
        return []
    order = scores.argsort()[::-1]
    keep: list[int] = []
    while order.size > 0:
        i = int(order[0])
        keep.append(i)
        if order.size == 1:
            break
        xx1 = np.maximum(boxes[i, 0], boxes[order[1:], 0])
        yy1 = np.maximum(boxes[i, 1], boxes[order[1:], 1])
        xx2 = np.minimum(boxes[i, 2], boxes[order[1:], 2])
        yy2 = np.minimum(boxes[i, 3], boxes[order[1:], 3])
        inter = np.maximum(0.0, xx2 - xx1) * np.maximum(0.0, yy2 - yy1)
        ai = (boxes[i, 2] - boxes[i, 0]) * (boxes[i, 3] - boxes[i, 1])
        aj = (boxes[order[1:], 2] - boxes[order[1:], 0]) * (boxes[order[1:], 3] - boxes[order[1:], 1])
        iou = inter / np.maximum(ai + aj - inter, 1e-6)
        inds = np.where(iou <= iou_thr)[0]
        order = order[inds + 1]
    return keep


def _decode_and_nms(
    raw_out: np.ndarray,
    scale: float,
    img_w: int,
    img_h: int,
    min_conf: float,
    nms_thr: float,
) -> list[dict[str, Any]]:
    pred = raw_out[0]  # (8400, 27)
    cx, cy, w, h = pred[:, 0], pred[:, 1], pred[:, 2], pred[:, 3]
    obj = pred[:, 4:5]
    cls_scores = pred[:, 5:]
    scores_all = obj * cls_scores
    best_cls = np.argmax(scores_all, axis=1)
    best_score = scores_all[np.arange(len(pred)), best_cls]

    mask = best_score >= min_conf
    if not np.any(mask):
        return []

    cx, cy, w, h = cx[mask], cy[mask], w[mask], h[mask]
    best_cls = best_cls[mask]
    best_score = best_score[mask]

    x1 = np.clip((cx - w * 0.5) / scale, 0.0, float(img_w))
    y1 = np.clip((cy - h * 0.5) / scale, 0.0, float(img_h))
    x2 = np.clip((cx + w * 0.5) / scale, 0.0, float(img_w))
    y2 = np.clip((cy + h * 0.5) / scale, 0.0, float(img_h))
    boxes = np.stack([x1, y1, x2, y2], axis=1)

    dets: list[dict[str, Any]] = []
    for cid in np.unique(best_cls):
        cm = best_cls == cid
        c_boxes = boxes[cm]
        c_scores = best_score[cm]
        keep = _nms_xyxy(c_boxes, c_scores, nms_thr)
        for k in keep:
            b = c_boxes[k]
            dets.append(
                {
                    "class_id": int(cid),
                    "class_name": CLASSES[int(cid)],
                    "score": round(float(c_scores[k]), 4),
                    "bbox_xyxy": [round(float(v), 1) for v in b.tolist()],
                }
            )
    dets.sort(key=lambda d: d["score"], reverse=True)
    return dets


def _apply_component_nms(
    dets: list[dict[str, Any]],
    iou_thr: float,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Class-agnostic greedy NMS across component classes {0..18, 21}.

    Keeps 19 (junction) and 20 (text) completely independent from component suppression.
    Returns (kept_dets, suppressed_dets).
    """
    comp = [d for d in dets if d["class_id"] in COMPONENT_CLASS_IDS]
    other = [d for d in dets if d["class_id"] not in COMPONENT_CLASS_IDS]
    if len(comp) <= 1:
        return dets, []

    comp_sorted = sorted(comp, key=lambda d: d["score"], reverse=True)
    c_boxes = np.array([d["bbox_xyxy"] for d in comp_sorted], dtype=np.float32)
    c_scores = np.array([d["score"] for d in comp_sorted], dtype=np.float32)
    keep_idx = set(_nms_xyxy(c_boxes, c_scores, iou_thr))

    kept = [comp_sorted[i] for i in range(len(comp_sorted)) if i in keep_idx] + other
    suppressed = [comp_sorted[i] for i in range(len(comp_sorted)) if i not in keep_idx]
    kept.sort(key=lambda d: d["score"], reverse=True)
    return kept, suppressed


def _draw_overlay(img_bgr: np.ndarray, dets: list[dict[str, Any]]) -> np.ndarray:
    """Draw resolution-scaled compact readable boxes & pill labels onto a copy of img_bgr."""
    vis = img_bgr.copy()
    h, w = vis.shape[:2]
    longest = max(h, w)
    box_thick = max(1, int(round(longest / 520.0)))
    font_scale = max(0.32, longest / 2400.0)
    font_thick = 1 if font_scale < 0.65 else 2
    pad = max(2, int(round(font_scale * 4.0)))

    for d in dets:
        cname = d["class_name"]
        color = _color_for(cname)
        x1, y1, x2, y2 = [int(round(v)) for v in d["bbox_xyxy"]]
        cv2.rectangle(vis, (x1, y1), (x2, y2), color, box_thick)

        label = f"{cname} {d['score']:.2f}"
        (tw, th), baseline = cv2.getTextSize(label, cv2.FONT_HERSHEY_SIMPLEX, font_scale, font_thick)
        lx1 = max(0, min(x1, w - tw - 2 * pad))
        ly_bot = y1 - box_thick if y1 - th - 2 * pad - box_thick >= 0 else min(h, y1 + th + 2 * pad + box_thick)
        ly_top = max(0, ly_bot - th - 2 * pad)
        cv2.rectangle(vis, (lx1, ly_top), (lx1 + tw + 2 * pad, ly_bot), color, -1)
        cv2.putText(
            vis,
            label,
            (lx1 + pad, ly_bot - pad - baseline // 2),
            cv2.FONT_HERSHEY_SIMPLEX,
            font_scale,
            (255, 255, 255),
            font_thick,
            cv2.LINE_AA,
        )
    return vis


def _save_grid(items: list[tuple[np.ndarray, str]], out_path: Path) -> None:
    cols = min(4, max(1, math.ceil(math.sqrt(len(items)))))
    rows = math.ceil(len(items) / cols)
    cell_w, cell_h = 480, 380
    header_h = 26
    canvas = np.full((rows * cell_h, cols * cell_w, 3), 245, dtype=np.uint8)

    for idx, (vis, title) in enumerate(items):
        r, c = divmod(idx, cols)
        h, w = vis.shape[:2]
        sc = min((cell_w - 16) / float(w), (cell_h - header_h - 12) / float(h))
        nw = max(1, int(round(w * sc)))
        nh = max(1, int(round(h * sc)))
        thumb = cv2.resize(vis, (nw, nh), interpolation=cv2.INTER_AREA if sc < 1.0 else cv2.INTER_LINEAR)
        x0 = c * cell_w + (cell_w - nw) // 2
        y0 = r * cell_h + header_h + (cell_h - header_h - nh) // 2
        canvas[y0 : y0 + nh, x0 : x0 + nw] = thumb
        cv2.putText(
            canvas,
            title,
            (c * cell_w + 10, r * cell_h + 18),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.50,
            (30, 30, 30),
            1,
            cv2.LINE_AA,
        )

    cv2.imwrite(str(out_path), canvas)


def _collect_inputs(input_path: Path) -> list[Path]:
    if input_path.is_file():
        return [input_path]
    if not input_path.is_dir():
        raise FileNotFoundError(f"Input path not found: {input_path}")
    files = sorted(
        p for p in input_path.iterdir()
        if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS and not p.stem.endswith("_pred")
    )
    if not files:
        raise ValueError(f"No supported images ({sorted(IMAGE_EXTENSIONS)}) found in: {input_path}")
    return files


def main() -> None:
    parser = argparse.ArgumentParser(description="Run YOLOX-Nano circuit detector on real phone photos.")
    parser.add_argument(
        "--model",
        type=Path,
        default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.onnx",
        help="Path to exported ONNX model.",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.manifest.json",
        help="Path to model manifest JSON.",
    )
    parser.add_argument(
        "--input-dir",
        type=Path,
        required=True,
        help="Directory of real photos OR path to a single image.",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=DETECTOR_ROOT / "real_test_photos" / "output",
        help="Output directory for overlays, grid, and summary JSON.",
    )
    parser.add_argument("--conf", type=float, default=0.25, help="Primary confidence threshold.")
    parser.add_argument("--nms", type=float, default=0.45, help="Per-class NMS IoU threshold.")
    parser.add_argument(
        "--component-nms-iou",
        type=float,
        default=0.45,
        help="Class-agnostic NMS IoU threshold across component classes {0..18, 21}.",
    )
    parser.add_argument(
        "--no-component-nms",
        action="store_true",
        help="Disable class-agnostic component NMS (keep per-class NMS only).",
    )
    parser.add_argument(
        "--export-coco",
        type=Path,
        default=None,
        help="Optional path to export predictions as a standard 22-class COCO JSON (e.g. for manual pre-labeling).",
    )
    parser.add_argument(
        "--threads",
        type=int,
        default=4,
        help="ONNX Runtime intra_op_num_threads (4 benchmarked fastest: 18.3 ms median).",
    )
    args = parser.parse_args()

    manifest = _verify_manifest(args.model, args.manifest)
    image_paths = _collect_inputs(args.input_dir)
    args.output_dir.mkdir(parents=True, exist_ok=True)

    so = ort.SessionOptions()
    so.intra_op_num_threads = max(1, int(args.threads))
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(str(args.model), sess_options=so, providers=["CPUExecutionProvider"])
    in_name = sess.get_inputs()[0].name
    out_name = sess.get_outputs()[0].name

    low_floor = 0.15
    decode_floor = min(args.conf, low_floor)
    use_comp_nms = not args.no_component_nms

    print(
        f"Verified {args.model.name} (S={manifest['S']}, SHA-256 MATCH, threads={so.intra_op_num_threads}, "
        f"conf={args.conf:.2f}, nms={args.nms:.2f}, comp_nms={use_comp_nms}"
        + (f"@{args.component_nms_iou:.2f})" if use_comp_nms else ")")
    )
    print(f"Processing {len(image_paths)} image(s) -> {args.output_dir}\n")

    records: list[dict[str, Any]] = []
    grid_items: list[tuple[np.ndarray, str]] = []
    coco_images: list[dict[str, Any]] = []
    coco_annotations: list[dict[str, Any]] = []
    ann_id = 1
    total_suppressed = 0

    for img_idx, img_path in enumerate(image_paths, start=1):
        img_bgr, exif_orient = _load_image_exif_bgr(img_path)
        h, w = img_bgr.shape[:2]
        inp, scale = _letterbox_spec(img_bgr, size=int(manifest["S"]))

        t0 = time.perf_counter()
        raw_out = sess.run([out_name], {in_name: inp})[0]
        infer_ms = (time.perf_counter() - t0) * 1000.0

        all_dets = _decode_and_nms(raw_out, scale, w, h, min_conf=decode_floor, nms_thr=args.nms)
        dets = [d for d in all_dets if d["score"] >= args.conf]
        low_hits = [d for d in all_dets if low_floor <= d["score"] < args.conf]

        suppressed_comp: list[dict[str, Any]] = []
        if use_comp_nms:
            dets, suppressed_comp = _apply_component_nms(dets, args.component_nms_iou)
            total_suppressed += len(suppressed_comp)

        counts = dict(sorted(Counter(d["class_name"] for d in dets).items()))
        low_counts = dict(sorted(Counter(d["class_name"] for d in low_hits).items()))

        overlay = _draw_overlay(img_bgr, dets)
        out_img = args.output_dir / f"{img_path.stem}_pred.jpg"
        cv2.imwrite(str(out_img), overlay, [cv2.IMWRITE_JPEG_QUALITY, 92])

        grid_items.append((overlay, f"{img_path.name} ({w}x{h}, {len(dets)} det, {infer_ms:.1f}ms)"))
        records.append(
            {
                "file": img_path.name,
                "width": w,
                "height": h,
                "exif_orientation": exif_orient,
                "inference_ms": round(infer_ms, 2),
                "num_detections": len(dets),
                "num_suppressed_by_comp_nms": len(suppressed_comp),
                "suppressed_by_comp_nms": suppressed_comp,
                "class_counts": counts,
                "low_conf_015_to_conf_count": len(low_hits),
                "low_conf_class_counts": low_counts,
                "output_overlay": out_img.name,
                "detections": dets,
                "low_conf_hits": low_hits,
            }
        )

        coco_images.append(
            {
                "id": img_idx,
                "file_name": img_path.name,
                "width": w,
                "height": h,
                "exif_orientation": exif_orient,
            }
        )
        for d in dets:
            x1, y1, x2, y2 = d["bbox_xyxy"]
            bw = round(max(0.0, x2 - x1), 2)
            bh = round(max(0.0, y2 - y1), 2)
            coco_annotations.append(
                {
                    "id": ann_id,
                    "image_id": img_idx,
                    "category_id": d["class_id"],
                    "bbox": [round(x1, 2), round(y1, 2), bw, bh],
                    "area": round(bw * bh, 2),
                    "iscrowd": 0,
                    "score": d["score"],
                }
            )
            ann_id += 1

        supp_tag = f" | -{len(suppressed_comp):2d} comp-nms" if use_comp_nms else ""
        print(
            f"  {img_path.name:<28} {w}x{h} (EXIF={exif_orient}) | "
            f"{infer_ms:6.1f} ms | {len(dets):3d} det{supp_tag} | {len(low_hits):2d} low(0.15..{args.conf:.2f})"
        )
        if counts:
            print(f"    classes: {counts}")
        if suppressed_comp:
            print(f"    supp:    {dict(sorted(Counter(d['class_name'] for d in suppressed_comp).items()))}")
        if low_counts:
            print(f"    low:     {low_counts}")

    grid_path: Path | None = None
    if len(grid_items) > 1:
        grid_path = args.output_dir / "real_predictions_grid.png"
        _save_grid(grid_items, grid_path)
        print(f"\nSaved grid:    {grid_path}")

    if args.export_coco is not None:
        args.export_coco.parent.mkdir(parents=True, exist_ok=True)
        coco_payload = {
            "info": {
                "description": f"Pre-labels from {args.model.name} (conf>={args.conf}, nms={args.nms}, comp_nms={use_comp_nms}@{args.component_nms_iou})",
                "version": "1",
            },
            "categories": [
                {"id": cid, "name": name, "supercategory": "circuit"}
                for cid, name in enumerate(CLASSES)
            ],
            "images": coco_images,
            "annotations": coco_annotations,
        }
        args.export_coco.write_text(json.dumps(coco_payload, indent=2), encoding="utf-8")
        print(f"Saved COCO pre-labels: {args.export_coco} ({len(coco_images)} images, {len(coco_annotations)} boxes)")

    summary = {
        "model": args.model.name,
        "sha256": manifest["sha256"],
        "conf_threshold": args.conf,
        "nms_threshold": args.nms,
        "component_nms_enabled": use_comp_nms,
        "component_nms_iou": args.component_nms_iou if use_comp_nms else None,
        "component_nms_class_ids": sorted(COMPONENT_CLASS_IDS) if use_comp_nms else None,
        "total_suppressed_by_comp_nms": total_suppressed,
        "intra_op_num_threads": so.intra_op_num_threads,
        "num_images": len(records),
        "grid_file": grid_path.name if grid_path else None,
        "coco_prelabels_file": str(args.export_coco) if args.export_coco else None,
        "images": records,
    }
    summary_path = args.output_dir / "real_inference_summary.json"
    summary_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"Saved summary: {summary_path}")
    if use_comp_nms:
        print(f"Total boxes suppressed by component NMS: {total_suppressed}")


if __name__ == "__main__":
    main()
