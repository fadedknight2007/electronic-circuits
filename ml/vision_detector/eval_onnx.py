"""Evaluate exported YOLOX-Nano ONNX model on held-out `test` split via CPU onnxruntime."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import statistics
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

import cv2
import numpy as np
import onnxruntime as ort
from pycocotools.coco import COCO
from pycocotools.cocoeval import COCOeval

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES, DIRECTIONAL_PREFIXES, UNSUPPORTED_ID


def _sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _letterbox_spec(img_bgr: np.ndarray, size: int = 640) -> tuple[np.ndarray, float]:
    """EXACT spec preprocessing: BGR, 0..255, float32, top-left letterbox padded with 114."""
    h, w = img_bgr.shape[:2]
    scale = min(size / float(h), size / float(w))
    nh = int(round(h * scale))
    nw = int(round(w * scale))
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
    conf_thr: float = 0.01,
    nms_thr: float = 0.5,
) -> list[tuple[int, float, list[float]]]:
    """Decode [1, N, 27] output -> list of (class_id, score, [x1, y1, x2, y2]) in native px."""
    pred = raw_out[0]  # (N, 27)
    cx, cy, w, h = pred[:, 0], pred[:, 1], pred[:, 2], pred[:, 3]
    obj = pred[:, 4:5]
    cls_scores = pred[:, 5:]
    scores_all = obj * cls_scores
    best_cls = np.argmax(scores_all, axis=1)
    best_score = scores_all[np.arange(len(pred)), best_cls]

    mask = best_score >= conf_thr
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

    dets: list[tuple[int, float, list[float]]] = []
    for cid in np.unique(best_cls):
        cm = best_cls == cid
        c_boxes = boxes[cm]
        c_scores = best_score[cm]
        keep = _nms_xyxy(c_boxes, c_scores, nms_thr)
        for k in keep:
            dets.append((int(cid), float(c_scores[k]), c_boxes[k].tolist()))
    return dets


def _iou(a: list[float], b: list[float]) -> float:
    ix1, iy1 = max(a[0], b[0]), max(a[1], b[1])
    ix2, iy2 = min(a[2], b[2]), min(a[3], b[3])
    iw, ih = max(0.0, ix2 - ix1), max(0.0, iy2 - iy1)
    inter = iw * ih
    ua = max(0.0, a[2] - a[0]) * max(0.0, a[3] - a[1])
    ub = max(0.0, b[2] - b[0]) * max(0.0, b[3] - b[1])
    return inter / max(ua + ub - inter, 1e-6)


def _family_of(name: str) -> str:
    for p in DIRECTIONAL_PREFIXES:
        if name.startswith(p + "_"):
            return p
    return name


def _check_pytorch_parity(ckpt_path: Path, onnx_path: Path, sample_imgs: list[Path]) -> float:
    import torch
    import torch.nn as nn
    from exps.yolox_nano_circuit22 import Exp
    from yolox.models.network_blocks import SiLU
    from yolox.utils import replace_module

    exp = Exp()
    model = exp.get_model()
    ckpt = torch.load(str(ckpt_path), map_location="cpu", weights_only=False)
    state = ckpt["model"] if isinstance(ckpt, dict) and "model" in ckpt else ckpt
    model.load_state_dict(state)
    model.eval()
    model = replace_module(model, nn.SiLU, SiLU)
    model.head.decode_in_inference = True

    sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
    in_name = sess.get_inputs()[0].name
    out_name = sess.get_outputs()[0].name

    max_diff = 0.0
    for p in sample_imgs:
        img = cv2.imread(str(p))
        inp, _ = _letterbox_spec(img, 640)
        with torch.no_grad():
            pt_out = model(torch.from_numpy(inp)).numpy()
        ort_out = sess.run([out_name], {in_name: inp})[0]
        max_diff = max(max_diff, float(np.max(np.abs(pt_out - ort_out))))
    return max_diff


def _save_predictions_grid(
    vis_records: list[tuple[np.ndarray, list[tuple[int, float, list[float]]], str]],
    out_path: Path,
) -> None:
    chosen = vis_records[:16]
    cols = 4
    rows = max(1, math.ceil(len(chosen) / cols))
    tw, th = 360, 290
    grid = np.full((rows * th, cols * tw, 3), 245, dtype=np.uint8)

    for i, (img, dets, title) in enumerate(chosen):
        vis = img.copy()
        for cid, score, b in dets:
            if score < 0.30:
                continue
            x1, y1, x2, y2 = [int(round(v)) for v in b]
            color = (0, 150, 136) if cid in (0, 1) else (
                (230, 100, 0) if 2 <= cid <= 17 else (
                    (0, 160, 0) if cid == 18 else (
                        (0, 0, 230) if cid == 19 else (
                            (110, 110, 110) if cid == 20 else (0, 80, 255)
                        )
                    )
                )
            )
            cv2.rectangle(vis, (x1, y1), (x2, y2), color, 2)
            label = f"{CLASSES[cid]} {score:.2f}"
            cv2.putText(vis, label, (x1, max(12, y1 - 3)), cv2.FONT_HERSHEY_SIMPLEX, 0.38, color, 1, cv2.LINE_AA)

        h, w = vis.shape[:2]
        sc = min(340.0 / w, 260.0 / h)
        resized = cv2.resize(vis, (int(w * sc), int(h * sc)), interpolation=cv2.INTER_LINEAR)
        r, c = divmod(i, cols)
        y0 = r * th + 20 + (260 - resized.shape[0]) // 2
        x0 = c * tw + 10 + (340 - resized.shape[1]) // 2
        grid[y0 : y0 + resized.shape[0], x0 : x0 + resized.shape[1]] = resized
        cv2.putText(grid, title, (c * tw + 10, r * th + 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (25, 25, 25), 1, cv2.LINE_AA)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(out_path), grid)


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluate ONNX circuit detector on test split.")
    parser.add_argument("--onnx", type=Path, default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.onnx")
    parser.add_argument("--manifest", type=Path, default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.manifest.json")
    parser.add_argument("--ckpt", type=Path, default=DETECTOR_ROOT / "runs" / "yolox_nano_circuit22_v1" / "best_ckpt.pth")
    parser.add_argument("--data-dir", type=Path, default=DETECTOR_ROOT / "data_5k")
    parser.add_argument("--out-grid", type=Path, default=DETECTOR_ROOT / "artifacts" / "test_predictions_grid.png")
    parser.add_argument("--out-json", type=Path, default=DETECTOR_ROOT / "artifacts" / "eval_summary.json")
    args = parser.parse_args()

    # 1. Verify manifest strictly matches SPEC_VISION_ONDEVICE.md.
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    actual_sha = _sha256(args.onnx)
    assert manifest["version"] == 1
    assert manifest["S"] == 640
    assert manifest["classes"] == list(CLASSES)
    assert manifest["sha256"] == actual_sha, "Manifest SHA-256 mismatch!"

    onnx_bytes = args.onnx.stat().st_size
    sess = ort.InferenceSession(str(args.onnx), providers=["CPUExecutionProvider"])
    in_meta = sess.get_inputs()[0]
    out_meta = sess.get_outputs()[0]
    print(f"ONNX verified: {args.onnx.name} ({onnx_bytes:,} bytes / {onnx_bytes/(1024*1024):.2f} MiB)")
    print(f"  Input:  {in_meta.name} {in_meta.shape} {in_meta.type}")
    print(f"  Output: {out_meta.name} {out_meta.shape} {out_meta.type}")
    print(f"  SHA256: {actual_sha} (manifest MATCH)")

    # 2. Load held-out test split.
    test_dir = args.data_dir / "test"
    coco_gt_path = test_dir / "annotations_coco.json"
    raw_gt = json.loads((test_dir / "raw_annotations.json").read_text(encoding="utf-8"))
    coco_gt = COCO(str(coco_gt_path))
    raw_by_img: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for ra in raw_gt["annotations"]:
        raw_by_img[ra["image_id"]].append(ra)

    img_ids = sorted(coco_gt.getImgIds())
    sample_paths = [test_dir / coco_gt.loadImgs(i)[0]["file_name"] for i in img_ids[:5]]

    # 3. PyTorch vs ONNX Runtime parity on 5 real test images.
    max_diff = None
    if args.ckpt.exists():
        max_diff = _check_pytorch_parity(args.ckpt, args.onnx, sample_paths)
        print(f"PyTorch vs ORT max abs diff (5 test images): {max_diff:.6e}")

    # 4. CPU latency benchmark (5 warmup + 50 timed single-image inferences).
    warmup_img = cv2.imread(str(sample_paths[0]))
    warmup_inp, _ = _letterbox_spec(warmup_img, 640)
    for _ in range(5):
        sess.run([out_meta.name], {in_meta.name: warmup_inp})
    lat_ms: list[float] = []
    for k in range(50):
        img = cv2.imread(str(sample_paths[k % len(sample_paths)]))
        inp, _ = _letterbox_spec(img, 640)
        t0 = time.perf_counter()
        sess.run([out_meta.name], {in_meta.name: inp})
        lat_ms.append((time.perf_counter() - t0) * 1000.0)
    med_lat = statistics.median(lat_ms)
    print(f"CPU ONNXRuntime median latency (640x640): {med_lat:.2f} ms (p90={np.percentile(lat_ms, 90):.2f} ms)")

    # 5. Run full inference on all 500 held-out test images.
    coco_results: list[dict[str, Any]] = []
    vis_records: list[tuple[np.ndarray, list[tuple[int, float, list[float]]], str]] = []

    dir_correct = 0
    dir_same_family_wrong_dir = 0
    dir_cross_family = 0
    dir_missed = 0
    dir_detail: Counter[str] = Counter()

    unsup_total = 0
    unsup_correct = 0
    unsup_as_other: Counter[str] = Counter()
    unsup_missed = 0

    for img_id in img_ids:
        im_info = coco_gt.loadImgs(img_id)[0]
        img_path = test_dir / im_info["file_name"]
        img = cv2.imread(str(img_path))
        inp, scale = _letterbox_spec(img, 640)
        raw_out = sess.run([out_meta.name], {in_meta.name: inp})[0]
        dets = _decode_and_nms(raw_out, scale, im_info["width"], im_info["height"], conf_thr=0.01, nms_thr=0.5)

        for cid, score, b in dets:
            coco_results.append({
                "image_id": img_id,
                "category_id": cid,
                "bbox": [round(b[0], 2), round(b[1], 2), round(b[2] - b[0], 2), round(b[3] - b[1], 2)],
                "score": round(score, 5),
            })

        if len(vis_records) < 16:
            vis_records.append((img, dets, f"test id={img_id} {im_info['width']}x{im_info['height']}"))

        # Directional & unsupported confusion analysis at score >= 0.25, IoU >= 0.50.
        strong = [d for d in dets if d[1] >= 0.25]
        for ra in raw_by_img[img_id]:
            gc = ra["category_id"]
            gname = CLASSES[gc]
            gb = [ra["bbox"][0], ra["bbox"][1], ra["bbox"][0] + ra["bbox"][2], ra["bbox"][1] + ra["bbox"][3]]

            best_match = None
            best_iou = 0.0
            for d in strong:
                iou_v = _iou(gb, d[2])
                if iou_v >= 0.50 and iou_v > best_iou:
                    best_iou = iou_v
                    best_match = d

            if 2 <= gc <= 17:
                if best_match is None:
                    dir_missed += 1
                elif best_match[0] == gc:
                    dir_correct += 1
                else:
                    pname = CLASSES[best_match[0]]
                    if _family_of(pname) == _family_of(gname):
                        dir_same_family_wrong_dir += 1
                        dir_detail[f"{gname} -> {pname}"] += 1
                    else:
                        dir_cross_family += 1
                        dir_detail[f"{gname} -> {pname}"] += 1
            elif gc == UNSUPPORTED_ID:
                unsup_total += 1
                if best_match is None:
                    unsup_missed += 1
                elif best_match[0] == UNSUPPORTED_ID:
                    unsup_correct += 1
                else:
                    unsup_as_other[CLASSES[best_match[0]]] += 1

    # 6. COCOeval mAP@0.5:0.95, mAP@0.5, and per-class AP@0.5.
    coco_dt = coco_gt.loadRes(coco_results) if coco_results else COCO()
    ev = COCOeval(coco_gt, coco_dt, "bbox")
    ev.evaluate()
    ev.accumulate()
    ev.summarize()
    map_50_95 = float(ev.stats[0])
    map_50 = float(ev.stats[1])

    # Extract per-class AP@0.5 (iouThr index 0 = 0.50).
    precisions = ev.eval["precision"]  # (T, R, K, A, M)
    per_class_ap50: dict[str, float] = {}
    print("\n=== Per-Class AP@0.5 (held-out test split) ===")
    for k, name in enumerate(CLASSES):
        p = precisions[0, :, k, 0, -1]
        p = p[p > -1]
        ap = float(np.mean(p)) if p.size > 0 else float("nan")
        per_class_ap50[name] = round(ap, 4) if math.isfinite(ap) else -1.0
        print(f"  {k:>2}  {name:<14}: {ap*100:6.2f}%" if math.isfinite(ap) else f"  {k:>2}  {name:<14}:   N/A")

    print("\n=== Directional Confusion Summary (score>=0.25, IoU>=0.50) ===")
    print(f"  Correct exact class+direction: {dir_correct}")
    print(f"  Same symbol, WRONG direction:  {dir_same_family_wrong_dir}")
    print(f"  Cross-family confusion:        {dir_cross_family}")
    print(f"  Missed:                        {dir_missed}")
    if dir_detail:
        print("  Top confusions:", dir_detail.most_common(10))

    print("\n=== `unsupported` Confusion Summary (score>=0.25, IoU>=0.50) ===")
    print(f"  Total GT unsupported: {unsup_total}, correct={unsup_correct}, missed={unsup_missed}")
    print(f"  Confused as other:    {dict(unsup_as_other.most_common(10))}")

    _save_predictions_grid(vis_records, args.out_grid)
    print(f"\nSaved test predictions grid: {args.out_grid}")

    summary = {
        "onnx_bytes": onnx_bytes,
        "onnx_mib": round(onnx_bytes / (1024 * 1024), 2),
        "onnx_sha256": actual_sha,
        "pytorch_vs_ort_max_abs_diff": max_diff,
        "cpu_ort_median_latency_ms": round(med_lat, 2),
        "mAP_50_95": round(map_50_95, 4),
        "mAP_50": round(map_50, 4),
        "per_class_ap50": per_class_ap50,
        "directional_confusion": {
            "correct": dir_correct,
            "same_family_wrong_direction": dir_same_family_wrong_dir,
            "cross_family": dir_cross_family,
            "missed": dir_missed,
            "top_pairs": dir_detail.most_common(10),
        },
        "unsupported_confusion": {
            "total": unsup_total,
            "correct": unsup_correct,
            "missed": unsup_missed,
            "as_other": dict(unsup_as_other),
        },
    }
    args.out_json.write_text(json.dumps(summary, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
