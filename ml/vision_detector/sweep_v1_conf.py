#!/usr/bin/env python3
"""Fast confidence-threshold sweep on yolox_nano_circuit22_v1.onnx + comp-NMS."""

from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path
from typing import Any

import onnxruntime as ort

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES, UNSUPPORTED_ID
from eval_real import evaluate
from infer_real_photos import (
    COMPONENT_CLASS_IDS,
    _apply_component_nms,
    _decode_and_nms,
    _letterbox_spec,
    _load_image_exif_bgr,
    _verify_manifest,
)


def _fmt_pr(p: float | None, r: float | None) -> str:
    ps = f"{p*100:4.1f}" if p is not None else " N/A"
    rs = f"{r*100:4.1f}" if r is not None else " N/A"
    return f"{ps}/{rs}"


def _agg_pr(per_class: dict[str, Any], names: list[str]) -> tuple[float | None, float | None]:
    tp = sum(per_class[n]["tp"] for n in names)
    fp = sum(per_class[n]["fp"] for n in names)
    fn = sum(per_class[n]["fn"] for n in names)
    p = tp / (tp + fp) if (tp + fp) > 0 else None
    r = tp / (tp + fn) if (tp + fn) > 0 else None
    return p, r


def _run_eval_for_thresholds(
    raw_by_file: dict[str, list[dict[str, Any]]],
    gt_path: Path,
    core_conf: float,
    unsup_conf: float,
    comp_nms_iou: float,
    tmp_dir: Path,
) -> dict[str, Any]:
    images_payload = []
    for fname, dets in raw_by_file.items():
        filtered = [
            d for d in dets
            if d["score"] >= (unsup_conf if d["class_id"] == UNSUPPORTED_ID else core_conf)
        ]
        kept, _supp = _apply_component_nms(filtered, comp_nms_iou)
        images_payload.append({"file": fname, "detections": kept})

    pred_file = tmp_dir / "pred_tmp.json"
    pred_file.write_text(json.dumps({"images": images_payload}), encoding="utf-8")
    return evaluate(gt_path, pred_file, iou_thr=0.50, conf_thr=0.0, only_done=True)


def _print_row(label: str, res: dict[str, Any]) -> None:
    me = res["manual_edits_non_text"]
    pc = res["per_class"]
    res_p, res_r = _agg_pr(pc, ["resistor_h", "resistor_v"])
    _, vsrc_r = _agg_pr(pc, ["vsrc_up", "vsrc_right", "vsrc_down", "vsrc_left"])
    _, isrc_r = _agg_pr(pc, ["isrc_up", "isrc_right", "isrc_down", "isrc_left"])
    j_p, j_r = pc["junction"]["precision"], pc["junction"]["recall"]
    u_p, u_r = pc["unsupported"]["precision"], pc["unsupported"]["recall"]
    t_p, t_r = pc["text"]["precision"], pc["text"]["recall"]
    vs_s = f"{vsrc_r*100:4.1f}" if vsrc_r is not None else " N/A"
    is_s = f"{isrc_r*100:4.1f}" if isrc_r is not None else " N/A"
    print(
        f"{label:<18} | {me['total']:>5} | {me['median']:>3}/{me['mean']:>4.2f}/{me['worst_edits']:>2} | "
        f"{me['extra']:>3}/{me['missing']:>3}/{me['wrong_class_or_dir']:>2} | "
        f"{_fmt_pr(res_p, res_r):>9} | {vs_s}/{is_s} | "
        f"{_fmt_pr(j_p, j_r):>9} | {_fmt_pr(u_p, u_r):>9} | {_fmt_pr(t_p, t_r):>9}"
    )


def main() -> None:
    model_path = DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.onnx"
    manifest_path = DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.manifest.json"
    img_dir = DETECTOR_ROOT / "real_test_photos"
    gt_path = img_dir / "gt_dev27_coco.json"

    manifest = _verify_manifest(model_path, manifest_path)
    gt_data = json.loads(gt_path.read_text(encoding="utf-8"))
    gt_files = [Path(im["file_name"]).name for im in gt_data["images"] if im.get("done", True)]

    so = ort.SessionOptions()
    so.intra_op_num_threads = 4
    so.inter_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    sess = ort.InferenceSession(str(model_path), sess_options=so, providers=["CPUExecutionProvider"])
    in_name = sess.get_inputs()[0].name
    out_name = sess.get_outputs()[0].name

    # Run inference ONCE per GT image at low floor 0.15 (per-class NMS 0.45).
    raw_by_file: dict[str, list[dict[str, Any]]] = {}
    for fname in gt_files:
        img_bgr, _ = _load_image_exif_bgr(img_dir / fname)
        h, w = img_bgr.shape[:2]
        inp, sc = _letterbox_spec(img_bgr, size=int(manifest["S"]))
        raw_out = sess.run([out_name], {in_name: inp})[0]
        raw_by_file[fname] = _decode_and_nms(raw_out, sc, w, h, min_conf=0.15, nms_thr=0.45)

    header = (
        f"{'Setting':<18} | {'Edits':>5} | {'Med/Mean/Wr':>11} | {'FP /FN /Wr':>10} | "
        f"{'Res P/R':>9} | {'Vs/Is R':>9} | {'Jun P/R':>9} | {'Uns P/R':>9} | {'Txt P/R':>9}"
    )
    sep = "-" * len(header)

    print(f"=== Global conf sweep: v1.onnx + comp-NMS (iou=0.45, classes={sorted(COMPONENT_CLASS_IDS)}) on {len(gt_files)} GT images ===")
    print(header)
    print(sep)

    grid_results = []
    with tempfile.TemporaryDirectory() as td:
        tmp_dir = Path(td)
        for conf in [0.25, 0.30, 0.35, 0.40, 0.45, 0.50, 0.55]:
            res = _run_eval_for_thresholds(raw_by_file, gt_path, conf, conf, 0.45, tmp_dir)
            _print_row(f"conf={conf:.2f}", res)
            grid_results.append((conf, res))

        best_conf, best_res = min(
            grid_results,
            key=lambda x: (
                x[1]["manual_edits_non_text"]["total"],
                x[1]["manual_edits_non_text"]["median"],
                x[1]["manual_edits_non_text"]["worst_edits"],
            ),
        )
        print(f"\nBest global conf: {best_conf:.2f} (total_edits={best_res['manual_edits_non_text']['total']}, median={best_res['manual_edits_non_text']['median']})")

        print(f"\n=== 2-threshold check: core={{0..20}} @ {best_conf:.2f}, unsupported(21) swept ===")
        print(header)
        print(sep)
        for u_conf in [best_conf, round(best_conf + 0.10, 2), round(best_conf + 0.15, 2)]:
            res = _run_eval_for_thresholds(raw_by_file, gt_path, best_conf, u_conf, 0.45, tmp_dir)
            _print_row(f"c={best_conf:.2f}, u={u_conf:.2f}", res)


if __name__ == "__main__":
    main()
