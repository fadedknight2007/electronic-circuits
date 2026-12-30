# Circuit Vision Detector (`ml/vision_detector/`)

On-device 22-class YOLOX-Nano detector matching `SPEC_VISION_ONDEVICE.md`.

## Pinned Dependencies

- **Conda env:** `circuit_ml` (Python `3.11`, isolated from `base` and `voiceassistant`)
- **YOLOX:** `Megvii-BaseDetection/YOLOX` (Apache-2.0), release tag **`0.3.0`**
  - Pinned commit SHA: **`419778480ab6ec0590e5d3831b3afb3b46ab2aa3`**
- **Model contract:**
  - Input: `[1, 3, 640, 640]` `float32`, BGR, `0..255`, top-left letterbox padded with `114`
  - Output: `[1, 8400, 27]` `float32` (`--decode_in_inference`): `cx, cy, w, h, objectness, 22 class scores`
  - Score: `objectness * class_score`

## Critical No-Flip Guarantee

Upstream YOLOX `0.3.0` applies a hardcoded `FLIP = random.uniform(0, 1) > 0.5` inside `MosaicDetection.mixup()` **even when `flip_prob = 0.0`**.
`exps/yolox_nano_circuit22.py` subclasses `MosaicDetection` (`NoFlipMosaicDetection`) to disable flips unconditionally across base, mosaic, and mixup paths, and keeps rotation within `degrees = 8.0` (`<= 10°`). Verified by `test_no_flip_augmentation.py`.

## Commands

```powershell
conda activate circuit_ml
cd ml/vision_detector

# 1. Verify remap & no-flip tests
python -m pytest -v test_remaps.py test_no_flip_augmentation.py

# 2. Generate & validate 5,000-image synthetic dataset (4000 / 500 / 500)
python generate_synthetic.py --count 5000 --seed 2026 --output-dir data_5k --split-counts 4000 500 500
python validate_dataset.py --data-dir data_5k

# 3. Train YOLOX-Nano (80 epochs, FP16)
python .third_party/YOLOX/tools/train.py -f exps/yolox_nano_circuit22.py -d 1 -b 32 --fp16 -o

# 4. Export ONNX (--decode_in_inference) & manifest
python export_and_manifest.py

# 5. Evaluate ONNX on held-out test split (CPU onnxruntime)
python eval_onnx.py
```

## Gitignored Outputs

- `data/`, `data_5k/` — generated synthetic datasets
- `.third_party/` — cloned YOLOX `0.3.0` & optional pretrained weights
- `runs/` — checkpoints and training logs
- `artifacts/` — exported `.onnx`, manifest JSON, eval JSON, prediction grids
