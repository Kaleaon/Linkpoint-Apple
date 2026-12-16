# Mirror cycle 644 — iOS leg

Apple head at leg start: `0e0ab255` (cycle 643 staged-optional
runner wired at `FilamentWorldRenderEngine.init`); s1348's
SwiftFormat blank-line fix `5cd86b9d` (SessionBridge only,
disjoint) landed while this leg waited out the macOS leg,
so this commit parents onto it. Queued parity target picked: async
staged post-first-frame optional loading (the cycle-643
catch-up), over the Appetize verdict (s1348 already scoped
the SwiftFormat sole errors) and the `copyTaskInventoryToFolder`
base verb (needs a base-repo claim, out of this leg's scope).

## Chunk: defer optional materials to a budgeted post-first-frame pump

Cycle 643 made the 7 optional materials non-fatal but still
loaded all of them synchronously inside engine init, before
the first frame. Android #856's staged half defers them;
this leg completes that translation in iOS parameters
(single window, Metal, display-link lifecycle):

- `OptionalMaterialStagingQueue` (StagedMaterialPreloadPolicy):
  catalog-order queue, `nextBatch` capped at
  `FrameCompileBudget.defaultFrameBudget` (2), `shouldStage`
  gate (first frame rendered, foreground, not destroyed),
  `cancel` for teardown. A name leaves exactly once, so a
  failed optional is never retried per frame.
- `FilamentWorldRenderEngine.init` now loads only the 13
  core materials (still fatal) and keeps the material bundle
  for the pump. First frame renders core-only; downstream
  lookups already fall back while an optional is pending
  (skinned -> prim_lit/prim, weather if-let, matKey -> prim).
- `pumpOptionalMaterialStaging` runs on display-link ticks
  between frames (never inside beginFrame/endFrame), at most
  2 optionals per tick through
  `StagedOptionalMaterialRunner.runSynchronously`, failures
  appended to `optionalMaterialFailures`. Backgrounding stops
  the display link and teardown cancels the queue, so no
  staging runs while backgrounded or after destroy — no
  background GPU work is faked.
- Attach upgrades: `weather_precip` installs its shared
  instance/renderable via the extracted
  `installWeatherMaterialIfNeeded` (also called from shared
  scene setup, no-op before attach); a skinned variant
  rebuilds prim entities so avatars leave the prim_lit
  fallback instead of waiting for the next scene sync.
- Tests: queue drains 2/2/2/1 in catalog order, gate truth
  table, cancel, zero-budget batch.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance via
vectors.py import + python replica only. Appetize/SwiftLint
verdicts owed on this commit (expect iphoneos sole known
`copyTaskInventoryToFolder` base-verb error, G-638-1
remainder).

Catch-up: off-main payload prepare + warm-up instance
precompile (prepare still runs on the main thread between
frames, bounded by the 2/tick budget); G-638-1 remainder
(copyTaskInventoryToFolder base verb — needs base-repo claim
— and SwiftLint layer); Appetize/SwiftLint verdicts;
on-device proof.
