# Tone-mapping / refraction-pass post-processing fix — iOS parity spec (mirror cycle 132)

Target: Linkpoint-Android trunk commit `6d1e7a7f`
("fix(water): disable post-processing on the refraction pass",
parent `e5839404`, tree `2c6867fd`, committed
2026-12-04T11:59:21Z = 05:59:21 CST) — the refraction View ran
Filament defaults (post-processing ON, ACES_LEGACY tone mapping)
while the main View runs post OFF, so the sampled scene carried a
single misplaced ACES_LEGACY grade (+ FXAA on the halved-resolution
target) the directly-visible scene never gets.

Trunk source, SHA-verified by recomputing the git blob hash of
the fetched content (all 3 recomputed SHAs match the commit JSON):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `app/.../world/RefractionPass.kt` | `ad9a4c7a…` | 6,191 | +15 |
| `app/.../world/WaterRefractionMaterialTest.kt` | `46c707e4…` | 11,591 | +19/−4 |
| `materials/water.mat` | `61320cc5…` | 27,461 | +7/−5 |

iOS landing: `Linkpoint/RefractionPass.swift` (the
`RefractionPassEngine.setPostProcessingEnabled` seam + the
`false` call in `init`, header rule) — no new Swift file, no
pbxproj change. The mono pass and both stereo eye passes inherit
it (`StereoRefractionPasses` builds one `RefractionPass` per eye
on the same engine).

## F132 — findings (trunk rule, pinned from the fetched blobs)

- F132.1 **The trunk's one-line fix, verbatim.** In
  `RefractionPass.init`: `view.isPostProcessingEnabled = false`
  (RefractionPass.kt, +15, comment block). Filament's default is
  post ON (View.h: "Enabled by default") and the default
  tone-mapping operator is ACES_LEGACY (ColorGrading.h) — leaving
  it on grades the half-res offscreen sample (+ FXAA on the
  half-res target) while the directly-visible scene never gets
  that grade. View.h sanctions disabling post-processing "when
  using custom render targets (see RenderTarget)".
- F132.2 **LINEAR would be the wrong fix.** Setting the tone
  mapping to LINEAR instead of disabling post-processing leaves
  FXAA / dithering / gamma-encoding running on the target (trunk
  comment, verbatim). The fix is the gate, not the operator.
- F132.3 **Main-view parity is the ground, not the fix.** The
  main View runs post OFF (LINEAR = no tone mapping when glow is
  on — Glow.swift: the trunk's materials already output
  display-ready colour, so the post chain must not tone-map
  twice; `SessionBridge.syncGlow` publishes the gate). The
  refraction sample must match the main view's linear pipeline —
  that is what "matches the directly-visible scene" means. The
  HUD view follows the same convention (trunk: HudRenderer.kt:88).
- F132.4 **The iOS seam is the engine closure, not a Filament
  call.** No Filament Engine / Scene / Camera / View type exists
  on iOS yet (no Filament world view; first Xcode build pending),
  so the pass shape travels through `RefractionPassEngine` —
  closures the Filament-on-Metal view fills in when it lands.
  The cycle-132 seam adds `setPostProcessingEnabled:
  (AnyObject, Bool) -> Void` and calls it with `false` in
  `init`, immediately after the water-layer deselect
  (`setLayerEnabled(created, waterLayer, false)`) — same order
  as the trunk, so the pass can never render a graded target
  even on its first frame.
- F132.5 **The stereo branch inherits it for free.** Cycle 119's
  `StereoRefractionPasses` builds its left/right passes as
  `RefractionPass(engine: engine, scene: scene, camera: camera)`
  on the same engine — both eye Views get post OFF in `init`,
  so each eye's half-res target is ungraded. The 360° cubemap
  capture samples the mono texture, so it inherits it too.
  No change to `RefractionPerEye.swift` was needed.
- F132.6 **The stale wording is corrected on the trunk, and
  stays corrected here.** The trunk's `water.mat` comment and
  `WaterRefractionMaterialTest` KDoc previously said "if the
  refraction View tone-maps its target, the sample is
  double-tone-mapped through the main view" — the fix rewrites
  both to state the View runs post OFF (no ACES_LEGACY grade
  or FXAA on the half-res target). The new trunk test
  `refractionPassDisablesPostProcessing` pins the source text
  (`view.isPostProcessingEnabled = false`); the iOS vectors
  R43 pin the Swift equivalent
  (`setPostProcessingEnabled(created, false)`).
- F132.7 **The brief's numbers verified correct.** 3 files
  +41/−9, exactly as briefed; all three blobs recomputed and
  matching; committer date 2026-12-04T11:59:21Z = 05:59:21 CST
  (author 05:59:21 CST — the brief's time is the committer
  time). (Cycle 116 proved brief numbers can be wrong; this
  cycle re-verified them instead of trusting them.)

## Verification

- Code commit: remote `25ffa5cddd5e004ff965cb6c6e961b90b059772a`
  (local twin `42ef4ccaaff3779f5c4ede278518a93c86ff65e3`).
- Vectors R43 tree-mode: 30 passed / 0 failed / 0 pending.
- Vectors R43 `--landed`: TBD — fill commit after the `--landed` run.
- No Xcode compile — Apple proof pending; no live leg claimed.
