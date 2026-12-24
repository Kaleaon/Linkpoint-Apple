# Mirror cycle 1011 -- iOS leg

Date: 2026-12-24 ~06:26 CST. Disk 58 GB (above floor), source-only.
UNVERIFIED-ON-APPLE (no Xcode).

## Audit / lock

- s1884 complete 8e21887a (experience-logo BoM masking, Android
  53ca28ba), lock clear, no s1885 seen; leg claimed c1011-iOS.
- Apple eb25d458..8e21887a ahead1/behind0 verified live = s1884
  genuine iOS-origin, not duplicated. CI 8e21887a pending/queued x3.
- Android 53ca28ba..8b2d9b3c ahead1 = 8b2d9b3c BoM sentinel terrain
  texture/material id masking (Messages.kt + TerrainTest) -- genuine
  next sentinel lane, owed to s1885/next cycle, not folded into this
  one-chunk land. Android head had moved on to ad4290a7 by probe.

## Landed

c1010 staged LSL preprocessor editor-adoption policy, re-audited at
8e21887a (policy types grep-absent; c1008 config/result/diagnostic/
codec signatures match the stage exactly), appended to existing
files only (pbxproj source set untouched):

- `Linkpoint/LSLEditorRules.swift`: `LSLPreprocessorEditorDecision`
  + `LSLPreprocessorEditorPolicy.decision` -- disabled = passthrough
  untouched; enabled without engine result = blocked (fail closed,
  no raw directives uploaded); error diagnostics or over-budget
  output (min of result/config caps, sanitized config) = blocked;
  clean = ready with encoded output (re-encoded via the c1008 codec
  if empty), warnings non-blocking; `editorSourceOnOpen` restores
  the unprocessed original. Macro/include engine itself not faked.
- `LinkpointTests/LiveTaskInventoryAndLSLEditorTests.swift`:
  Mirror1010 tests x6.
- iOS parameters: pure Foundation value types, no file/window/touch
  behaviour; editor sheet (single-window, safe-area) presents
  blocked diagnostics in-sheet, save/compile only on
  passthrough/ready; include folder stays caller-owned Files
  security-scoped reference.

## Catch-up owed

- Android 8b2d9b3c terrain texture/material BoM masking (+ delta
  since, head ad4290a7 at probe).
- Editor-sheet wiring of the policy, macro/include expansion
  engine, lowerers, optimizer, settings.
- Base-gateway map/dialog/parcel-media population, hop
  deep-link/QR, deselect base-first, scene hooks, on-device.
