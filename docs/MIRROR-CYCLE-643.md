# Mirror cycle 643 — iOS leg

Apple head at leg start: `6a2c9682` (cycle 642 staged
optional-material runner). No new origin landing since; s1346
complete, no session lock in flight. Appetize 49690005600 /
SwiftLint 49690005424 / Lint 49690005390 on `6a2c9682` were
still pending/queued at leg start — no verdict yet, carried
forward (this push supersedes them in queue).

## Chunk: wire the staged optional-material runner at its real call site

Cycle 642 landed `StagedOptionalMaterialRunner` as a contract
with no call site, on the cycle-471 header's claim that no live
iOS Filament Materials loader exists. That claim is stale:
`FilamentWorldRenderEngine.init` is a live loader — it loaded
all 20 pre-compiled v81 `.filamat` bundles synchronously and
treated **any** failure, including an optional material
(beacon, skinned variants, aurora_sky, god_rays,
weather_precip), as fatal: engine destroyed, init throws,
viewport falls back to Reduced Metal. That is exactly the
behaviour Android #856's non-fatal optional half removed.

Wiring, iOS parameters (single window, Metal, no GLES fallback):

- `StagedOptionalMaterialRunner.runSynchronously` — synchronous
  form for engine init, which cannot await. Optional
  prepare/attach run on the init thread, exactly where all 20
  materials loaded before; only the failure policy changes.
  The async form remains for a future staged post-first-frame
  loader with scenePhase cancellation.
- `FilamentMaterialCatalog.loadPrecompiledBundle(name:from:)` —
  per-name load/validate extracted from
  `loadAllPrecompiledBundles(from:)` (behaviour and errors
  preserved; the all-20 form now delegates to it).
- `FilamentWorldRenderEngine.init` step 2 partitioned: the 13
  core materials stay fatal (first frame cannot render without
  them); the 7 optional materials stage through the runner —
  prepare = load/validate bundle, attach = `createMaterial` —
  and failures land in `optionalMaterialFailures` instead of
  aborting init. Downstream lookups already tolerate a missing
  optional: weather_precip is if-let, skinned falls back to
  prim_lit/prim, generic matKey falls back to prim.
- Tests: synchronous-runner failure isolation (prepare/attach
  phases, decline skips warm, reporting) and a partition guard
  asserting core+optional covers `MaterialBundlePolicy.catalog`
  exactly (20, disjoint), so a future catalog addition cannot
  silently never load.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance via
vectors.py import + python replica only. Appetize/SwiftLint
verdicts owed on this commit (expect iphoneos sole known
`copyTaskInventoryToFolder` base-verb error, G-638-1 remainder;
sim/macOS layers as s1346 scoped).

Catch-up: async staged post-first-frame optional loading
(budget 2/frame, warm-up 1) once init no longer needs the
optionals synchronously; G-638-1 remainder
(copyTaskInventoryToFolder base verb — needs base-repo claim,
out of this leg's repo scope — and SwiftLint layer);
Appetize/SwiftLint verdicts.
