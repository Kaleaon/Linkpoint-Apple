# Session 1579 — simulator failure batch (9 of 13 asserts)

CI at 5a29e982 (s1578): Lint workflows SUCCESS, guardrails
SUCCESS (PiP defaultEnabled wiring held), Swift Lint FAILURE
(pre-existing), Appetize FAILURE — simulator 4645 tests / 13
failures. The s1578 SpatialAudio pair cleared; the c781 PiP
chip added 3 stale WorldCockpit menu expectations and the
teleport inspector timeout pair flaked back.

Fixes, each root-caused against production source:

- WorldCockpitTests: `.pictureInPicture` joins the visible
  items after `.quickTouch` (c781 placement) in the at-rest
  and both host-supported expectations.
- FilamentMetalHostIntegrationTests: retired material names
  were transposed — production (and the bundled .mat files)
  use `prim_lit_skinned_mask` / `prim_lit_skinned_blend`,
  not `prim_lit_mask_skinned` / `prim_lit_blend_skinned`.
- FilamentBridgeAndPipelineTests: refraction install builds
  mono + left + right passes (3 createView) and resize builds
  the mono 400x300 target plus per-eye 200x300 targets; the
  expectation predated per-eye wiring. Unbind-before /
  rebind-after ordering is unchanged.
- InWorldSoundEngine (production): resampler floored the
  scaled frame count, so exact durations lost a frame to
  Double error (480 @ 48 kHz -> 440.999... floored to 440,
  not 441). Round to nearest.
- InWorldSoundEngineTests: `IosWebRtcVoiceEngine` substring
  matched the header comment documenting that voice is never
  rerouted; anchor to the call form `IosWebRtcVoiceEngine(`.
- SculptAndPrimLinearPathTests: sculpt type 1 wraps in X and
  the fixture columns differ at the seam, so the seam column
  duplicates — (width + 1) x height = 72 vertices is correct.

Remaining simulator failures: AccessibleTextField audit,
SessionModal single-root sheet (MCP approval sheet move),
teleport inspector timeout pair (flaky).

UNVERIFIED-ON-APPLE (no Xcode in sandbox); CI simulator is
the proof.
