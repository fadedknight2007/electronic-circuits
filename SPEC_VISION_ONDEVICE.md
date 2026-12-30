# SPEC: on-device vision (photo -> VisionInput -> Schematic)

Rules of SPEC.md apply. One branch per ticket, in order, each reviewed before the next. Start V2a after the local-persistence branch is merged.

## Boundaries
| location | contains | may depend on |
|---|---|---|
| `packages/circuit_vision` | VisionInput JSON, segment filtering, detector output decoding, NMS, `buildSchematic` | `circuit_core` only |
| `packages/circuit_vision_native` (V2b) | image decode, preprocessing, lines, ONNX session | `circuit_vision`, `dartcv4` 2.3.3, `flutter_onnxruntime` 1.10.0 |
| `apps/circuit_app` | picking, crop/rotate, review UI | all of the above |

- `dartcv4`: pixels only (decode, resize, threshold, morphology). `flutter_onnxruntime`: model inference only.
- Exact versions (no `^`). Default dartcv4 modules (core, imgproc, imgcodecs).
- The app reaches native code through one interface, so widget tests use a fake.
- Any new package (e.g. image picking): report license, platforms and size, then wait for approval.
- Fully offline. Images never leave the device and are not stored unless the user saves them.

## V2a: review UI, no new native dependencies
- Add `VisionInput.fromJson/toJson` (with `"version": 1`) to `circuit_vision`.
- Fixtures in app assets: clean, polarity unknown, dependent source, no ground, dangling pin. JSON file import in debug builds only.
- Review page: source image (or blank canvas of `width` x `height`), `sourceBoxes`, draft schematic, all 11 warnings in Persian. Tapping a warning selects the part or box.
- Fix in place on the draft: values, control, flip polarity (swap pins), confirm polarity, delete part, add ground.
- Missing value, missing control and ground status are recomputed from the draft after each edit. `missing value` and `missing control` are draft checks, not VisionResult warnings.
- "Apply" replaces the editor schematic after confirmation, as one undo step. Allowed with unresolved items (the editor highlights them). Cancel changes nothing.

Acceptance: a test for each warning text; apply/undo/cancel; every fixture opens on a narrow screen.

## V2b: image input and line extraction
- Android: camera and gallery. Windows: file only. JPEG and PNG.
- Before processing the user can crop and rotate by 90 degrees. Verify EXIF orientation with a test image.
- Downscale so the long side is at most 1600 px before further work. Run off the UI thread. Release every native Mat.
- Pipeline: grayscale -> adaptive threshold (ink is white) -> denoise -> separate horizontal and vertical morphological openings -> one `DetectedSegment` per line, in the cropped image's pixels.
- All thresholds in one config object, relative to image size.
- Debug overlay of segments. This ticket creates no components.

Acceptance: synthetic images give the expected segments within 5 px; bad file shows a Persian error; report time and peak memory on a real phone for a 12 MP photo.

CI: native build hooks may also run during `flutter test`. Report fast-check and APK build times before and after, and APK size per ABI. If fast checks grow by more than 3 minutes, stop and report. Cache the native build.

## V2c: ONNX adapter (model may not exist yet)
### Classes (version 1, order fixed)
`resistor_h, resistor_v`, then for each of `vsrc, isrc, dvsrc, disrc`: `_up, _right, _down, _left`, then `ground, junction, text, unsupported`. Total 22.
- Direction means: where `+` is (voltage) or where the arrow points (current).
- Training augmentation that flips or rotates must remap these labels.

### Tensors (verify against the exported file and stop if it differs)
- Input: `[1,3,S,S]` float32, BGR, 0..255, letterbox padded with 114, image at top-left. S = 640.
- Output: `[1,N,27]`, exported with decode-in-inference: cx, cy, w, h in input pixels, objectness, 22 class scores. Score = objectness * class score.
- A manifest JSON beside the model holds version, S, class list and SHA-256. Mismatch is an error.

### Mapping (pure Dart, in circuit_vision)
- Per-class NMS, then one more NMS across directions of the same kind. Map boxes back to cropped-image pixels.
- Pins: midpoints of the two box sides on the component axis, ordered as `VisionInput` requires. Ground: top midpoint (upright symbol only in v1).
- `polarityKnown` = false when the best direction beats the next one (same box) by less than 0.2. Always true for resistors.
- `junction` -> point at box center; `text` -> texts.
- Mask component and text boxes before line extraction.

Acceptance: decoding and mapping tests with hand-made tensors; a tiny dummy ONNX runs on Windows and Android; without a model the app says so and keeps V2a/V2b usable.

### Model benchmark (separate task, when a model exists)
At least 30 own photos (notebook and board) not used in training. Report per-class recall, pin and polarity accuracy, **manual edits needed per circuit**, latency, memory, size. Do not release the camera feature if the median is above 3 edits.

## Out of scope
OCR, wire hop arcs, diagonal parts, perspective correction. The UI compensates only with crop, 90-degree rotation and a capture hint: shoot straight from above, even light, whole circuit in frame.
