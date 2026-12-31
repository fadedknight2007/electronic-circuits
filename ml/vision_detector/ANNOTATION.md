# Circuit Vision Detector — Annotation Guide (v1, 22-class COCO)

These rules apply equally to **synthetic training data** (`generate_synthetic.py`) and **real notebook/whiteboard photos** annotated for training or benchmarking.

## 1. General Rules

- **Coordinate format:** Pixel `[x, y, w, h]` in the **native** (un-letterboxed) upright image frame. Do not pre-letterbox images on disk.
- **No horizontal/vertical flips or 90° rotations of finished images:** Directional symbols carry polarity/direction semantics and text labels must not be mirrored. Always label the symbol's native upright appearance.
- **Occlusion:** If a wire, grid line, shadow, or text label overlaps a symbol, draw the box around the **full** symbol body — **do not shrink the box**.
- **Tight body boxes:** Exclude connecting wire leads extending away from the symbol body. Include only the symbol's graphic primitives (plus full stroke thickness).

## 2. Core 22 Classes (`0..21`, fixed order)

| ID | Class | Direction & Box Rules |
|---:|---|---|
| 0 | `resistor_h` | Horizontal resistor. Tight around zigzag body (no leads). |
| 1 | `resistor_v` | Vertical resistor. Tight around zigzag body (no leads). |
| 2–5 | `vsrc_up`, `vsrc_right`, `vsrc_down`, `vsrc_left` | Independent DC voltage source (circle `+`/`−` OR 2-plate/4-plate DC battery). Direction = **where `+` is located** (for batteries: the side of the **longer thin plate**). Tight around circle or battery plates (no wire leads). |
| 6–9 | `isrc_up`, `isrc_right`, `isrc_down`, `isrc_left` | Independent DC current source. Direction = **where the arrow points**. Tight around circle body (no leads). |
| 10–13 | `dvsrc_up`, `dvsrc_right`, `dvsrc_down`, `dvsrc_left` | Dependent voltage source (diamond with `+`/`−`). Direction = **where `+` is located**. Tight around diamond body (no leads). |
| 14–17 | `disrc_up`, `disrc_right`, `disrc_down`, `disrc_left` | Dependent current source (diamond with arrow). Direction = **where the arrow points**. Tight around diamond body (no leads). |
| 18 | `ground` | Earth/ground bars symbol. Tight around the horizontal bars (no vertical stem lead). **Upright only** in v1 — never rotated or flipped (small handheld tilt `±5°` allowed). |
| 19 | `junction` | Drawn **only where an explicit solder dot is drawn**. Small square centered on the dot. Size must be **≥ 12 px** after top-left letterbox to `640×640`. A wire crossing, corner, or T-joint **without** an explicit filled dot receives **no** label (even with minor ink thickening). |
| 20 | `text` | One box per distinct text label (e.g., `R1`, `10 kΩ`, `1.5A`, `15.75V`, `= 3A`, `L1`, `C1`). Do not merge separate labels into one wide box. Loose standalone branch `+`/`−` markers or uncircled arrows beside wires are **not** components and receive **no** label. |
| 21 | `unsupported` | Any out-of-scope circuit symbol (see fine-grained subtypes below). |

## 3. Future Circuits-2 & Electronics-1 Subtypes (mapped to `unsupported` in v1)

In `raw_annotations.json` (and real-photo labeling tools), record the exact fine-grained `subtype` so future model versions can be trained **without re-labeling**. In v1 22-class COCO JSON, all 13 subtypes map to class `21` (`unsupported`) via `taxonomy_v1_22.json`.

| Raw `subtype` | Tight Box Rule (exclude wire leads) |
|---|---|
| `capacitor_h` | Tight around the two vertical parallel plates (equal-length non-polarized, or one straight + one curved polarized plate). Distinct from battery `vsrc_*` which has a long thin `+` plate (`>= 1.8×`) vs shorter thicker `−` plate. |
| `capacitor_v` | Tight around the two horizontal parallel plates (equal-length non-polarized, or one straight + one curved polarized plate). |
| `inductor_h` | Tight around the horizontal coil arches or hand-drawn cursive looped coils (plus optional parallel core bar(s)). |
| `inductor_v` | Tight around the vertical coil arches or hand-drawn cursive looped coils (plus optional parallel core bar(s)). |
| `ac_vsrc` | Tight around the circle containing the sine wave (`~`). |
| `switch` | Tight around the switch arm and both terminal contact dots/circles. |
| `opamp` | Tight around the triangular op-amp body only (including `+`/`−` input markers inside in either polarity order; exclude the 2 input leads, 1 output lead, and optional supply stubs). |
| `diode` | Tight around the triangle and straight cathode bar. |
| `zener` | Tight around the triangle and bent Zener cathode bar. |
| `bjt_npn` | Tight around the transistor circle/core body (base bar, collector/emitter arms inside body; exclude long outer leads). |
| `bjt_pnp` | Same as `bjt_npn`, with inward emitter arrow. |
| `mosfet_n` | Tight around the MOSFET core/circle body (gate bar, channel, substrate arrow; exclude long outer leads). |
| `mosfet_p` | Same as `mosfet_n`, with outward substrate arrow. |

## 4. Synthetic Box Derivation Rule

Bounding boxes are **never** computed from corners of an unrotated axis-aligned box or from thresholded ink masks. Instead, each symbol records its own body stroke primitives (polylines/arcs/dots) in local coordinates, transforms every sample point by the exact affine placement (scale + rotation + `±5°` global tilt + translation), takes `(min_x, min_y, max_x, max_y)`, and pads outward by half the stroke width.

## 5. Quality Checklist (Real Photos)

- Shoot straight from above, even light, whole circuit in frame.
- Verify every dot has a `junction` box (and dot-free crossings have none).
- Verify `vsrc_*`/`dvsrc_*` direction matches the **`+`** side, not the `−` side.
- Verify `isrc_*`/`disrc_*` direction matches the **arrowhead**, not the tail.
- Verify `ground` is upright and excludes the vertical connecting wire.
- Label any capacitor, inductor, AC source, switch, op-amp, diode, zener, BJT, or MOSFET with its exact `subtype` (which exports as `unsupported` in v1).
