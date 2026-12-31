#!/usr/bin/env python3
"""Evaluate detector predictions on manually labeled real photos (COCO GT).

Default thresholds per amendment A0: IoU = 0.50, conf = 0.25.
Reports:
  - Per-class TP, FP, FN, Precision, Recall
  - Class confusion pairs & directional errors (for vsrc/isrc/dvsrc/disrc)
  - Manual edits per circuit (excluding `text` id 20, reported separately):
      wrong class or direction on matched box = 1 edit
      missing GT box (unmatched)              = 1 edit
      extra predicted box (unmatched)         = 1 edit
    Reports median, mean, total, and worst circuit(s).
  - Optional `--compare-raw <raw_pred_json>` to count exact correct (TP) boxes
    removed by class-agnostic component-level NMS (amendment A3).
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES, DIRECTIONAL_PREFIXES, TEXT_ID


def _iou_xyxy(a: list[float], b: list[float]) -> float:
    ix1, iy1 = max(a[0], b[0]), max(a[1], b[1])
    ix2, iy2 = min(a[2], b[2]), min(a[3], b[3])
    iw, ih = max(0.0, ix2 - ix1), max(0.0, iy2 - iy1)
    inter = iw * ih
    ua = max(0.0, a[2] - a[0]) * max(0.0, a[3] - a[1])
    ub = max(0.0, b[2] - b[0]) * max(0.0, b[3] - b[1])
    return inter / max(ua + ub - inter, 1e-6)


def _xywh_to_xyxy(b: list[float]) -> list[float]:
    return [float(b[0]), float(b[1]), float(b[0]) + float(b[2]), float(b[1]) + float(b[3])]


def _family_of(name: str) -> str:
    for p in DIRECTIONAL_PREFIXES:
        if name.startswith(p + "_"):
            return p
    return name


def _load_gt_coco(
    gt_path: Path,
    only_done: bool = True,
) -> tuple[dict[str, dict[str, Any]], dict[str, list[dict[str, Any]]], int]:
    data = json.loads(gt_path.read_text(encoding="utf-8"))
    cats = data.get("categories", [])
    cat_id_to_name = {int(c["id"]): c["name"] for c in cats}
    name_to_std_id = {name: i for i, name in enumerate(CLASSES)}

    all_images = data["images"]
    has_done_flag = any("done" in im for im in all_images)
    total_images = len(all_images)

    img_by_id: dict[int, dict[str, Any]] = {}
    img_by_file: dict[str, dict[str, Any]] = {}
    for im in all_images:
        if only_done and has_done_flag and not bool(im.get("done", False)):
            continue
        fname = Path(im["file_name"]).name
        img_by_id[int(im["id"])] = {"file_name": fname, "width": im["width"], "height": im["height"]}
        img_by_file[fname] = img_by_id[int(im["id"])]

    if not img_by_file:
        raise ValueError(
            f"No images marked 'done' in {gt_path} ({total_images} total). "
            "Mark images done in label_tool.py or pass --all."
        )

    gt_by_file: dict[str, list[dict[str, Any]]] = {fname: [] for fname in img_by_file}
    for ann in data.get("annotations", []):
        if ann.get("iscrowd", 0):
            continue
        iid = int(ann["image_id"])
        if iid not in img_by_id:
            continue
        im = img_by_id[iid]
        raw_cid = int(ann["category_id"])
        cname = cat_id_to_name.get(raw_cid, CLASSES[raw_cid] if 0 <= raw_cid < len(CLASSES) else None)
        if cname not in name_to_std_id:
            raise ValueError(f"Unknown GT category id={raw_cid} name={cname!r} in {gt_path}")
        entry: dict[str, Any] = {
            "class_id": name_to_std_id[cname],
            "class_name": cname,
            "bbox_xyxy": _xywh_to_xyxy(ann["bbox"]),
        }
        if ann.get("subtype"):
            entry["subtype"] = str(ann["subtype"])
        gt_by_file[im["file_name"]].append(entry)
    return img_by_file, gt_by_file, total_images


def _load_preds(pred_path: Path, conf_thr: float) -> dict[str, list[dict[str, Any]]]:
    """Load predictions from either infer_real_photos summary JSON or standard COCO JSON."""
    data = json.loads(pred_path.read_text(encoding="utf-8"))
    preds_by_file: dict[str, list[dict[str, Any]]] = defaultdict(list)

    if isinstance(data, dict) and "images" in data and data["images"] and "detections" in data["images"][0]:
        for im in data["images"]:
            fname = Path(im["file"]).name
            preds_by_file.setdefault(fname, [])
            for d in im.get("detections", []):
                score = float(d.get("score", 1.0))
                if score < conf_thr:
                    continue
                preds_by_file[fname].append(
                    {
                        "class_id": int(d["class_id"]),
                        "class_name": CLASSES[int(d["class_id"])],
                        "score": score,
                        "bbox_xyxy": [float(v) for v in d["bbox_xyxy"]],
                    }
                )
        return preds_by_file

    # Standard COCO JSON (either list of det dicts OR dict with images/annotations/categories)
    if isinstance(data, dict) and "annotations" in data and "images" in data:
        img_id_to_file = {int(im["id"]): Path(im["file_name"]).name for im in data["images"]}
        for fname in img_id_to_file.values():
            preds_by_file.setdefault(fname, [])
        cats = data.get("categories", [])
        cat_id_to_name = {int(c["id"]): c["name"] for c in cats}
        name_to_std_id = {name: i for i, name in enumerate(CLASSES)}
        for ann in data["annotations"]:
            score = float(ann.get("score", 1.0))
            if score < conf_thr:
                continue
            fname = img_id_to_file[int(ann["image_id"])]
            raw_cid = int(ann["category_id"])
            cname = cat_id_to_name.get(raw_cid, CLASSES[raw_cid])
            cid = name_to_std_id[cname]
            preds_by_file[fname].append(
                {
                    "class_id": cid,
                    "class_name": cname,
                    "score": score,
                    "bbox_xyxy": _xywh_to_xyxy(ann["bbox"]),
                }
            )
        return preds_by_file

    raise ValueError(f"Unrecognized prediction JSON format: {pred_path}")


def _match_class_aware(
    gts: list[dict[str, Any]],
    preds: list[dict[str, Any]],
    iou_thr: float,
) -> tuple[set[int], set[int]]:
    """Greedy class-aware matching sorted by descending prediction score."""
    matched_gt: set[int] = set()
    matched_pred: set[int] = set()
    order = sorted(range(len(preds)), key=lambda i: preds[i]["score"], reverse=True)
    for pi in order:
        p = preds[pi]
        best_gi = -1
        best_iou = iou_thr
        for gi, g in enumerate(gts):
            if gi in matched_gt or g["class_id"] != p["class_id"]:
                continue
            v = _iou_xyxy(g["bbox_xyxy"], p["bbox_xyxy"])
            if v >= best_iou:
                best_iou = v
                best_gi = gi
        if best_gi >= 0:
            matched_gt.add(best_gi)
            matched_pred.add(pi)
    return matched_gt, matched_pred


def _match_class_agnostic(
    gts: list[dict[str, Any]],
    preds: list[dict[str, Any]],
    iou_thr: float,
) -> list[tuple[int, int, float]]:
    """Greedy 1-to-1 class-agnostic matching sorted by highest IoU (tie-broken by score)."""
    pairs: list[tuple[float, float, int, int]] = []
    for gi, g in enumerate(gts):
        for pi, p in enumerate(preds):
            v = _iou_xyxy(g["bbox_xyxy"], p["bbox_xyxy"])
            if v >= iou_thr:
                # Prefer same-class match on near-ties, otherwise higher IoU then score.
                same_bonus = 0.001 if g["class_id"] == p["class_id"] else 0.0
                pairs.append((v + same_bonus, p["score"], gi, pi))
    pairs.sort(reverse=True)
    used_g: set[int] = set()
    used_p: set[int] = set()
    matches: list[tuple[int, int, float]] = []
    for val, _sc, gi, pi in pairs:
        if gi in used_g or pi in used_p:
            continue
        used_g.add(gi)
        used_p.add(pi)
        matches.append((gi, pi, _iou_xyxy(gts[gi]["bbox_xyxy"], preds[pi]["bbox_xyxy"])))
    return matches


def evaluate(
    gt_path: Path,
    pred_path: Path,
    iou_thr: float,
    conf_thr: float,
    only_done: bool = True,
) -> dict[str, Any]:
    img_by_file, gt_by_file, total_gt_images = _load_gt_coco(gt_path, only_done=only_done)
    preds_by_file = _load_preds(pred_path, conf_thr)

    tp = Counter()
    fp = Counter()
    fn = Counter()
    gt_count = Counter()
    confusion: Counter[str] = Counter()
    dir_same_family_errors: Counter[str] = Counter()
    dir_total_gt = 0
    dir_exact_ok = 0
    isrc_total_gt = 0
    isrc_detected_any = 0
    isrc_dir_ok = 0

    subtype_gt: Counter[str] = Counter()
    subtype_exact_tp: Counter[str] = Counter()
    subtype_detected_any: Counter[str] = Counter()
    subtype_missed: Counter[str] = Counter()
    subtype_preds: dict[str, Counter[str]] = defaultdict(Counter)

    edits_per_circuit: list[dict[str, Any]] = []
    total_wrong_cls = 0
    total_missing = 0
    total_extra = 0
    matched_tp_boxes: dict[str, list[tuple[int, list[float]]]] = {}

    for fname in sorted(img_by_file.keys()):
        gts_all = gt_by_file.get(fname, [])
        preds_all = preds_by_file.get(fname, [])

        # Per-class TP/FP/FN across ALL 22 classes (including text, reported cleanly).
        m_gt, m_pred = _match_class_aware(gts_all, preds_all, iou_thr)
        matched_tp_boxes[fname] = [(gts_all[gi]["class_id"], gts_all[gi]["bbox_xyxy"]) for gi in m_gt]
        for gi, g in enumerate(gts_all):
            gt_count[g["class_name"]] += 1
            if gi in m_gt:
                tp[g["class_name"]] += 1
            else:
                fn[g["class_name"]] += 1
        for pi, p in enumerate(preds_all):
            if pi not in m_pred:
                fp[p["class_name"]] += 1

        # Manual edits & confusion on NON-TEXT classes ({0..19, 21}).
        gts_comp = [g for g in gts_all if g["class_id"] != TEXT_ID]
        preds_comp = [p for p in preds_all if p["class_id"] != TEXT_ID]
        matches = _match_class_agnostic(gts_comp, preds_comp, iou_thr)
        matched_pred_for_gt = {gi: preds_comp[pi] for gi, pi, _ in matches}
        used_g = set(matched_pred_for_gt.keys())
        used_p = {pi for _, pi, _ in matches}

        # Subtype recall & confusion (e.g. inductor, capacitor, opamp, battery, other).
        for gi, g in enumerate(gts_comp):
            sub = g.get("subtype")
            if not sub:
                continue
            subtype_gt[sub] += 1
            mp = matched_pred_for_gt.get(gi)
            if mp is None:
                # Check if predicted as text (so e.g. inductor -> text shows up clearly!)
                text_hit = None
                best_tiou = iou_thr
                for pt in preds_all:
                    if pt["class_id"] == TEXT_ID:
                        v = _iou_xyxy(g["bbox_xyxy"], pt["bbox_xyxy"])
                        if v >= best_tiou:
                            best_tiou = v
                            text_hit = pt
                if text_hit is not None:
                    subtype_preds[sub]["text"] += 1
                else:
                    subtype_missed[sub] += 1
                    subtype_preds[sub]["<missed>"] += 1
            else:
                subtype_detected_any[sub] += 1
                subtype_preds[sub][mp["class_name"]] += 1
                if mp["class_id"] == g["class_id"]:
                    subtype_exact_tp[sub] += 1

        wrong_cls = 0
        for gi, pi, _v in matches:
            g = gts_comp[gi]
            p = preds_comp[pi]
            is_dir = 2 <= g["class_id"] <= 17
            is_isrc = 6 <= g["class_id"] <= 9
            if is_dir:
                dir_total_gt += 1
            if is_isrc:
                isrc_total_gt += 1
                if p["class_id"] in (6, 7, 8, 9):
                    isrc_detected_any += 1
            if g["class_id"] == p["class_id"]:
                if is_dir:
                    dir_exact_ok += 1
                if is_isrc:
                    isrc_dir_ok += 1
            else:
                wrong_cls += 1
                confusion[f"{g['class_name']} -> {p['class_name']}"] += 1
                if is_dir and _family_of(g["class_name"]) == _family_of(p["class_name"]):
                    dir_same_family_errors[f"{g['class_name']} -> {p['class_name']}"] += 1

        missing = len(gts_comp) - len(used_g)
        extra = len(preds_comp) - len(used_p)
        edits = wrong_cls + missing + extra
        total_wrong_cls += wrong_cls
        total_missing += missing
        total_extra += extra
        edits_per_circuit.append(
            {
                "file": fname,
                "gt_components": len(gts_comp),
                "pred_components": len(preds_comp),
                "wrong_class_or_dir": wrong_cls,
                "missing": missing,
                "extra": extra,
                "edits": edits,
            }
        )

    edit_vals = [e["edits"] for e in edits_per_circuit]
    worst = sorted(edits_per_circuit, key=lambda e: (-e["edits"], e["file"]))[:5]
    per_class = {}
    for name in CLASSES:
        t, f_p, f_n = tp[name], fp[name], fn[name]
        prec = t / (t + f_p) if (t + f_p) > 0 else None
        rec = t / (t + f_n) if (t + f_n) > 0 else None
        per_class[name] = {
            "gt": gt_count[name],
            "tp": t,
            "fp": f_p,
            "fn": f_n,
            "precision": round(prec, 4) if prec is not None else None,
            "recall": round(rec, 4) if rec is not None else None,
        }

    per_subtype = {}
    for sub in sorted(subtype_gt.keys()):
        g_tot = subtype_gt[sub]
        ex_tp = subtype_exact_tp[sub]
        per_subtype[sub] = {
            "gt": g_tot,
            "exact_tp": ex_tp,
            "exact_recall": round(ex_tp / g_tot, 4) if g_tot > 0 else None,
            "detected_non_text": subtype_detected_any[sub],
            "missed": subtype_missed[sub],
            "predicted_as": dict(subtype_preds[sub].most_common()),
        }

    isrc_gt_total_all = sum(gt_count[CLASSES[c]] for c in range(6, 10))
    return {
        "gt_file": str(gt_path),
        "pred_file": str(pred_path),
        "iou_threshold": iou_thr,
        "conf_threshold": conf_thr,
        "num_images": len(img_by_file),
        "total_gt_images": total_gt_images,
        "only_done": only_done,
        "per_class": per_class,
        "per_subtype": per_subtype,
        "text_separate": per_class["text"],
        "manual_edits_non_text": {
            "total": sum(edit_vals),
            "wrong_class_or_dir": total_wrong_cls,
            "missing": total_missing,
            "extra": total_extra,
            "median": statistics.median(edit_vals) if edit_vals else 0,
            "mean": round(statistics.mean(edit_vals), 2) if edit_vals else 0.0,
            "worst_edits": max(edit_vals) if edit_vals else 0,
            "worst_circuits": worst,
            "per_image": edits_per_circuit,
        },
        "directional_summary": {
            "gt_directional_matched_any": dir_total_gt,
            "exact_class_and_dir": dir_exact_ok,
            "same_family_wrong_dir_total": sum(dir_same_family_errors.values()),
            "same_family_wrong_dir_pairs": dir_same_family_errors.most_common(20),
        },
        "isrc_summary": {
            "gt_total": isrc_gt_total_all,
            "tp_exact": sum(tp[CLASSES[c]] for c in range(6, 10)),
            "matched_as_any_isrc": isrc_detected_any,
            "recall_exact": round(sum(tp[CLASSES[c]] for c in range(6, 10)) / isrc_gt_total_all, 4)
            if isrc_gt_total_all > 0
            else None,
            "direction_acc_given_isrc_box": round(isrc_dir_ok / isrc_detected_any, 4)
            if isrc_detected_any > 0
            else None,
        },
        "confusion_top20": confusion.most_common(20),
        "_matched_tp_boxes": matched_tp_boxes,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluate real-photo predictions vs corrected COCO GT.")
    parser.add_argument("--gt", type=Path, required=True, help="Ground-truth COCO JSON (hand-corrected).")
    parser.add_argument("--pred", type=Path, required=True, help="Predictions JSON (summary JSON or COCO JSON).")
    parser.add_argument("--compare-raw", type=Path, default=None, help="Optional raw (no comp-NMS) predictions JSON to count correct boxes removed by comp-NMS.")
    parser.add_argument("--iou", type=float, default=0.50, help="IoU threshold (default 0.50).")
    parser.add_argument("--conf", type=float, default=0.25, help="Confidence threshold (default 0.25).")
    parser.add_argument("--all", action="store_true", help="Evaluate all GT images even if some are not marked 'done'.")
    parser.add_argument("--out-json", type=Path, default=None, help="Optional path to save full JSON report.")
    args = parser.parse_args()

    only_done = not args.all
    res = evaluate(args.gt, args.pred, args.iou, args.conf, only_done=only_done)
    nms_tps = res.pop("_matched_tp_boxes")

    removed_correct = None
    if args.compare_raw is not None:
        raw_res = evaluate(args.gt, args.compare_raw, args.iou, args.conf, only_done=only_done)
        raw_tps = raw_res["_matched_tp_boxes"]
        removed_by_cls: Counter[str] = Counter()
        for fname, rlist in raw_tps.items():
            nset = {(cid, tuple(round(v, 2) for v in b)) for cid, b in nms_tps.get(fname, [])}
            for cid, b in rlist:
                key = (cid, tuple(round(v, 2) for v in b))
                if key not in nset:
                    removed_by_cls[CLASSES[cid]] += 1
        removed_correct = {"total": sum(removed_by_cls.values()), "by_class": dict(removed_by_cls)}
        res["comp_nms_removed_correct_boxes"] = removed_correct

    print(
        f"=== Real-Photo Evaluation ({res['num_images']} / {res['total_gt_images']} images"
        f"{' marked done' if only_done else ''}, IoU>={args.iou}, conf>={args.conf}) ==="
    )
    print(f"GT:   {args.gt}")
    print(f"Pred: {args.pred}\n")

    print(f"{'ID':>2}  {'Class':<14} {'GT':>4} {'TP':>4} {'FP':>4} {'FN':>4} {'Prec':>7} {'Rec':>7}")
    print("-" * 55)
    for cid, name in enumerate(CLASSES):
        c = res["per_class"][name]
        if c["gt"] == 0 and c["fp"] == 0:
            continue
        p_str = f"{c['precision']*100:6.1f}%" if c["precision"] is not None else "    N/A"
        r_str = f"{c['recall']*100:6.1f}%" if c["recall"] is not None else "    N/A"
        print(f"{cid:>2}  {name:<14} {c['gt']:>4} {c['tp']:>4} {c['fp']:>4} {c['fn']:>4} {p_str:>7} {r_str:>7}")

    me = res["manual_edits_non_text"]
    print("\n=== Manual Edits per Circuit (excluding `text` id 20) ===")
    print(
        f"  Total edits: {me['total']} "
        f"(wrong_class_or_dir={me['wrong_class_or_dir']}, missing={me['missing']}, extra={me['extra']})"
    )
    print(f"  Median: {me['median']} | Mean: {me['mean']} | Worst: {me['worst_edits']}")
    print("  Top 5 worst circuits:")
    for w in me["worst_circuits"]:
        print(
            f"    {w['file']:<32} edits={w['edits']:>2} "
            f"(wrong={w['wrong_class_or_dir']}, miss={w['missing']}, extra={w['extra']})"
        )

    tx = res["text_separate"]
    print(f"\n=== `text` (id 20, reported separately) ===")
    print(f"  GT={tx['gt']} TP={tx['tp']} FP={tx['fp']} FN={tx['fn']} Prec={tx['precision']} Rec={tx['recall']}")

    ds = res["directional_summary"]
    print(f"\n=== Directional & `isrc` Summary ===")
    print(
        f"  Matched directional GT: {ds['gt_directional_matched_any']}, "
        f"exact={ds['exact_class_and_dir']}, same-family wrong-dir={ds['same_family_wrong_dir_total']}"
    )
    if ds["same_family_wrong_dir_pairs"]:
        print(f"  Direction error pairs: {ds['same_family_wrong_dir_pairs']}")
    isr = res["isrc_summary"]
    print(
        f"  isrc: GT={isr['gt_total']}, TP_exact={isr['tp_exact']}, recall_exact={isr['recall_exact']}, "
        f"dir_acc_given_isrc_box={isr['direction_acc_given_isrc_box']}"
    )

    if res["per_subtype"]:
        print("\n=== Per-Subtype Recall & Confusion (GT boxes with `subtype`) ===")
        for sub, sd in res["per_subtype"].items():
            rec_s = f"{sd['exact_recall']*100:5.1f}%" if sd["exact_recall"] is not None else "  N/A"
            print(
                f"  {sub:<10}: GT={sd['gt']:>3} | exact_TP={sd['exact_tp']:>3} ({rec_s}) | "
                f"missed={sd['missed']:>2} | predicted_as={sd['predicted_as']}"
            )

    if res["confusion_top20"]:
        print("\n=== Top Class Confusions (non-text, IoU>=0.50) ===")
        for pair, cnt in res["confusion_top20"]:
            print(f"  {pair:<32}: {cnt}")

    if removed_correct is not None:
        print(f"\n=== Component-NMS Removed Correct Boxes (vs --compare-raw) ===")
        print(f"  Total TP removed: {removed_correct['total']} {removed_by_cls_str(removed_correct['by_class'])}")

    if args.out_json is not None:
        args.out_json.parent.mkdir(parents=True, exist_ok=True)
        args.out_json.write_text(json.dumps(res, indent=2), encoding="utf-8")
        print(f"\nSaved JSON report: {args.out_json}")


def removed_by_cls_str(d: dict[str, int]) -> str:
    return str(d) if d else "{}"


if __name__ == "__main__":
    main()
