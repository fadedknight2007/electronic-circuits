# SPEC: MissingControl and packages/circuit_vision (pure Dart)

The rules of SPEC.md apply (stop and ask, full test output). Two tickets, separate branches, in order. v1/v2 fixtures stay byte-identical. List every existing test you had to change and why.

## Ticket V0: MissingControl (`circuit_core`, `circuit_app`)
- In `Schematic`, a dependent source may have `control` null or absent. `Netlist` still requires it.
- While `control` is null, the part type is only a placeholder for the control kind: the diamond symbol shows voltage or current output, not what controls it.
- `toNetlist`: throws `MissingValue` if any value is missing, otherwise `MissingControl` (a `CircuitError`) listing all ids without control.
- Add `Schematic` helpers that return both id lists, so the UI can show everything at once.
- App: highlight such parts. The control picker offers both kinds and sets the type to match: voltage output VCVS/CCVS, current output VCCS/CCCS. One undo step.
- Removing a referenced part with cascade delete keeps working.

Acceptance: round-trip with null control; both errors; picker changes type and undoes.

## Ticket V1: `packages/circuit_vision`
Depends only on `circuit_core`. No Flutter, OpenCV or ONNX. Add it to the fast CI checks.

### API
`VisionResult buildSchematic(VisionInput input, {VisionConfig config})`

All coordinates are image pixels (double), y down. Boxes are [left, top, right, bottom]. Scores are 0..1.

VisionInput:
- `width`, `height`
- `components`: `kind`, `box`, `pins`, `score`, `polarityKnown`
  - kinds: resistor, voltageSource, currentSource, dependentVoltageSource, dependentCurrentSource, ground, unsupported
  - pins: 2 points (ground 1; unsupported 0 or more). Voltage sources: [plus, minus]. Current sources: [tail, head] of the arrow.
- `junctions`: `point`, `score`
- `texts`: `box` (unused in this version)
- `segments`: `p1`, `p2`, `score`

VisionResult:
- `schematic`: version 2, every `value` null, every `control` null, `queries` empty
- `sourceBoxes`: part id -> box
- `warnings`: `code`, `partIds`, `box?`

Invalid numbers throw `FormatException`. Poor detections never throw; they produce warnings.

### Algorithm (all tolerances in VisionConfig)
`L` = median distance between the two pins of accepted components. If there are none, return an empty schematic with `noComponents`.
1. Drop components and segments below `minScore` (0.25). Of two components with IoU > 0.5 keep the higher score. `unsupported` adds a warning and no part.
2. Segments within 10 degrees of horizontal or vertical are made exact; others are dropped (`diagonalSegment`).
3. Merge collinear fragments whose gap is at most 0.25 L. Do not merge across a component.
4. Remove the part of a segment that lies between the two pins of a component (it would short it).
5. Close gaps up to 0.35 L: extend an endpoint along its own direction to a pin, or to a perpendicular segment.
6. Snap: cluster all x of pins, endpoints and junctions (a cluster spans at most 0.2 L). Grid value = round(mean / (L/4)), forced strictly increasing so two clusters never merge. Same for y.
7. Crossing segments are connected only if a junction is within 0.2 L: add a vertex there. Otherwise keep them unconnected (`unconnectedCrossing`).
8. A component whose pins snap to one point is dropped (`degenerateComponent`).

### Parts
- Types: R, V, I, VCVS (dependent voltage), VCCS (dependent current), GND.
- Ids: R1.., V1.., I1.., E1.. (VCVS), G1.. (VCCS), GND1.., ordered by box center (y, then x). Output must not depend on input order.
- `confidence` = score.

### Warnings
noComponents, lowScoreDropped, unsupported, diagonalSegment, degenerateComponent, unconnectedCrossing, unusedJunction, danglingPin, noGround (never invent a ground), polarityUnknown, controlKindUnknown (every dependent source).

### Acceptance tests
- One hand-written case per warning code.
- Synthetic round trip: take the sample circuits, render their geometry to pixel detections, add pin and endpoint jitter up to 0.05 L, split wires and leave gaps up to 0.2 L. After restoring values and controls, pin connectivity and `solve` results must match the original. 200 runs, fixed seed.
- Shuffled input gives identical output.

Out of scope: OCR, rotation or perspective correction, wire hop arcs, diagonal components.
