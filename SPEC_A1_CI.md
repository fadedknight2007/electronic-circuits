# Two tickets (separate branches, one commit series each)

Rules: the rules of SPEC.md apply (stop and ask, run format/analyze/test, paste full output). Do not change `packages/circuit_core`.

## Ticket A1: font, queries UI, reference arrows (`apps/circuit_app`)
- Bundle Vazirmatn as a local asset (no runtime download, no google_fonts). Include its OFL license file and register it with `LicenseRegistry`.
- Queries UI: list, add, remove. Kinds: voltage, current, power, thevenin, norton. Pins and elements are chosen from lists. `exclude` is selectable for thevenin/norton. Every change can be undone.
- Draw on the schematic, for each element, a current arrow from pin `a` to pin `b`, and + at `a`, - at `b` for voltages. Arrows can be toggled off.
- A negative current is shown as is, with a short Persian note that the real direction is opposite to the arrow.

Acceptance: widget tests for add/remove/undo of each query kind; arrows follow pin order after a JSON load; app works with networking off.

## Ticket CI: fast checks and release signing
- Push and pull request: analyze and test only, for both packages.
- APK build: only on tags `v*` and `workflow_dispatch`.
- Release signing reads GitHub Secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`. The release build fails if any is missing; never fall back to the debug key.
- Add `*.jks` and `key.properties` to `.gitignore`. Never print or commit secrets.
- Report the current `applicationId` and wait for confirmation before the first signed build.

Acceptance: a PR runs no APK build; a manual run produces a signed arm64 APK; report the output of `apksigner verify --print-certs`.
