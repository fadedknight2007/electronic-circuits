# SPEC v2: schema, queries, Thevenin/Norton (DC only)

## Rules
- The rules and sign conventions of SPEC.md still apply (pure Dart, stop and ask, full test output).
- Work on a branch. Three tickets, in order: V2-A, V2-B, V2-C. One at a time.
- v1 test fixtures must stay byte-identical and keep loading. Do not loosen any existing assertion; list every test you had to change and why.
- No AC, no C/L, no op-amp implementation.

## V2-A: models, JSON, migration

### Schematic
```json
{"version": 2,
 "parts": [
  {"id":"V1","type":"V","pins":[[0,0],[0,4]],"value":10},
  {"id":"R1","type":"R","pins":[[0,0],[4,0]],"value":null},
  {"id":"E1","type":"VCVS","pins":[[8,0],[8,4]],"value":2,
   "control":{"voltage":[{"part":"R1","pin":"a"},{"part":"R1","pin":"b"}]}},
  {"id":"G","type":"GND","pins":[[0,4]]}
 ],
 "wires": [[[0,4],[8,4]]],
 "queries": [
  {"kind":"current","element":"R1"},
  {"kind":"thevenin","port":[{"part":"R1","pin":"b"},{"part":"G","pin":"g"}],"exclude":[]}
 ]}
```
- Pin names are defined per type in one table; `pins` follows that order. Two-terminal types: `a`, `b`. GND: `g`. Pin count comes from the table, never a hardcoded 2 (a later OPAMP will be `inp`, `inn`, `out`).
- `value` may be null or absent in `Schematic` only. If present it is finite, and > 0 for R. GND has none.
- `confidence` is unchanged.
- Voltage control: two pin references (plus, minus). Current control: element id, as before.
- A reference to a missing part or pin throws `FormatException` naming the field.
- Ids starting with `__` are reserved and rejected.

### Queries
| kind | fields |
|---|---|
| voltage | `between`: [plus, minus] |
| current, power | `element` |
| thevenin, norton | `port`: [plus, minus], `exclude`: element ids removed first (the load), default [] |

In `Schematic`, `between` and `port` hold pin references. In `Netlist` they hold node names. `queries` defaults to [].

### Netlist
`version: 2`, same elements, plus `queries`. `value` stays required.

### Compatibility
- One model only. `fromJson` accepts versions 1 and 2 and migrates v1 to v2 in memory. `toJson` writes only 2. Other versions throw.
- v1 `Netlist`: add empty `queries`.
- v1 `Schematic`: convert each control point to a pin reference. Use a pin exactly at the point (first in part order); otherwise use the connectivity code to find the net and take its first pin in part order. A point on no named net throws as before.

Acceptance: round-trip for v2; every v1 fixture loads; migrated control circuits (including a mid-segment control point) solve to the same results as before.

## V2-B: toNetlist
- Resolve pin references in controls and queries to node names. Control points no longer exist.
- Any part with null value: throw `MissingValue` (a `CircuitError`) listing all such ids.
- Keep `nodeOfPoint`.

Acceptance: moving a referenced part (pins and wires) keeps the control correct; rotating it by swapping pin positions keeps `a` and `b` meaning; missing values are all reported.

## V2-C: queries and Thevenin/Norton
`solve` is unchanged and ignores queries.

`TheveninResult thevenin(Netlist n, {required String plus, required String minus, Set<String> exclude})`
`List<QueryAnswer> answer(Netlist n)`: one answer per query, in order.

Remove `exclude` first. Then build three netlists and use `solve` on each:

| netlist | change | result |
|---|---|---|
| openCircuit | none | vth = v(plus) - v(minus) |
| shortCircuit | add V `__isc`, nodes [plus, minus], value 0 | isc = i(`__isc`) |
| testSource | set all independent V and I to 0; add I `__test`, nodes [minus, plus], value 1 | rth = v(plus) - v(minus) |

- `vth`, `isc`, `rth` are each nullable: null when that solve throws `SingularCircuit`, `VoltageSourceLoop` or `CurrentSourceCutset`. A norton answer is (isc, rth).
- If both `vth` and `isc` are null, throw `NoEquivalent`.
- A port node with no remaining element, or a control that refers to something excluded, throws `FormatException`. Other errors propagate.
- The result also exposes the three netlists, so the UI can call `explain` on each.

`explain`: the equations do not change. If there are voltage/current/power queries, the `results` step lists only the queried nodes and elements.

### Acceptance tests (tolerance 1e-9)
| circuit (`id type a b value`) | port, exclude | vth | isc | rth |
|---|---|---|---|---|
| V1 V 1 0 10; R1 R 1 2 2000; R2 R 2 0 3000; RL R 2 0 1000 | (2,0), RL | 6 | 0.005 | 1200 |
| I1 I 0 1 2; R1 R 1 0 5 | (1,0) | 10 | 2 | 5 |
| I1 I 0 1 2; RL R 1 0 7 | (1,0), RL | null | 2 | null |
| V1 V 1 0 10; RL R 1 0 7 | (1,0), RL | 10 | null | 0 |
| R1 R 1 0 10; G1 VCCS 0 1 0.2 [v 1,0] | (1,0) | 0 | 0 | -10 |

## Follow-up (separate ticket, after V2-C)
Adapt `apps/circuit_app` to the v2 API (editor stores pin references; removing a part also removes controls and queries that point to it, after telling the user).
