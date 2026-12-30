"""Export best YOLOX-Nano checkpoint to ONNX (--decode_in_inference) & write manifest."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np
import onnx
import onnxruntime as ort
import torch
import torch.nn as nn

DETECTOR_ROOT = Path(__file__).resolve().parent
if str(DETECTOR_ROOT) not in sys.path:
    sys.path.insert(0, str(DETECTOR_ROOT))

from classes import CLASSES
from exps.yolox_nano_circuit22 import Exp
from yolox.models.network_blocks import SiLU
from yolox.utils import replace_module


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description="Export YOLOX-Nano circuit detector to ONNX + manifest.")
    parser.add_argument(
        "--ckpt",
        type=Path,
        default=DETECTOR_ROOT / "runs" / "yolox_nano_circuit22_v1" / "best_ckpt.pth",
    )
    parser.add_argument(
        "--out-onnx",
        type=Path,
        default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.onnx",
    )
    parser.add_argument(
        "--out-manifest",
        type=Path,
        default=DETECTOR_ROOT / "artifacts" / "yolox_nano_circuit22_v1.manifest.json",
    )
    parser.add_argument("--opset", type=int, default=13)
    args = parser.parse_args()

    exp = Exp()
    model = exp.get_model()
    ckpt = torch.load(str(args.ckpt), map_location="cpu", weights_only=False)
    state = ckpt["model"] if isinstance(ckpt, dict) and "model" in ckpt else ckpt
    model.load_state_dict(state)
    model.eval()
    model = replace_module(model, nn.SiLU, SiLU)
    # CRITICAL: matches SPEC_VISION_ONDEVICE.md output [1, N, 27] (cx, cy, w, h, obj, 22 scores)
    model.head.decode_in_inference = True

    args.out_onnx.parent.mkdir(parents=True, exist_ok=True)
    dummy = torch.zeros(1, 3, 640, 640, dtype=torch.float32)
    with torch.no_grad():
        torch_out = model(dummy).numpy()

    torch.onnx.export(
        model,
        dummy,
        str(args.out_onnx),
        input_names=["images"],
        output_names=["output"],
        opset_version=args.opset,
        do_constant_folding=True,
    )

    onnx_model = onnx.load(str(args.out_onnx))
    onnx.checker.check_model(onnx_model)

    sess = ort.InferenceSession(str(args.out_onnx), providers=["CPUExecutionProvider"])
    in_meta = sess.get_inputs()[0]
    out_meta = sess.get_outputs()[0]
    ort_out = sess.run([out_meta.name], {in_meta.name: dummy.numpy()})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))

    print(f"Exported ONNX: {args.out_onnx}")
    print(f"  Size:        {args.out_onnx.stat().st_size:,} bytes ({args.out_onnx.stat().st_size / (1024*1024):.2f} MiB)")
    print(f"  Input:       name={in_meta.name} shape={in_meta.shape} type={in_meta.type}")
    print(f"  Output:      name={out_meta.name} shape={out_meta.shape} type={out_meta.type}")
    print(f"  Zero-input max abs diff (PyTorch vs ORT): {max_diff:.6e}")

    assert list(in_meta.shape) == [1, 3, 640, 640], f"Unexpected input shape: {in_meta.shape}"
    assert len(out_meta.shape) == 3 and out_meta.shape[0] == 1 and out_meta.shape[2] == 27, (
        f"Unexpected output shape: {out_meta.shape}"
    )

    digest = sha256_file(args.out_onnx)
    manifest = {
        "version": 1,
        "S": 640,
        "input_name": in_meta.name,
        "input_shape": list(in_meta.shape),
        "input_format": "BGR_float32_0_255_letterbox_top_left_pad114",
        "output_name": out_meta.name,
        "output_shape": list(out_meta.shape),
        "decode_in_inference": True,
        "classes": list(CLASSES),
        "sha256": digest,
        "size_bytes": args.out_onnx.stat().st_size,
        "model_file": args.out_onnx.name,
    }
    args.out_manifest.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote manifest: {args.out_manifest}")
    print(f"  SHA-256:     {digest}")


if __name__ == "__main__":
    main()
