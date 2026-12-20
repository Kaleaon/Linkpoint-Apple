# Session 1644 — Privacy Shield labels into LinkpointCore; guardrail ratchet

CI verdicts read this session:

- `3cbaabb1` (s1643): simulator FAILURE — every annotation is
  `cannot find 'PrivacyShieldRedactedSpokenChannel/Labels' in
  scope` in `PictureInPicturePolicyTests.swift` (c819 tests).
  Root cause: c819 put the types in `WorldAccessibility.swift`,
  which `Package.swift` excludes from `LinkpointCore` (UIKit),
  while the tests `@testable import LinkpointCore`. Guardrails
  FAILURE with localization lint now PASSED (s1643 es fix
  confirmed) but unwired policy symbols 1875 > ceiling 1874:
  non-baseline `LibraryOutfitCopyPolicy.destinationFolderType/
  reportedFailure/rollbackSteps` (queued on linkpoint-base, no
  iOS library-folder surface), stale baseline entries
  `EndpointSecurityPolicy.isLocalHostTarget` and
  `PlanetMoveInput.derive`. macOS/visionOS/device in progress;
  lint/strict/ShellCheck FAILURE (known debt).
- `88658392` (c819): only lint-class checks reported, FAILURE.
- `1a18c4e5`: macOS FAILURE was the s1643-fixed timeout plural
  test; device SUCCESS; simulator/guardrails/visionOS FAILURE.
- Android delta since `c21e085e`: `e69788f5` + `31194639`,
  login timeout quantity call-site fixes in `ViewerHost.kt` —
  Android-internal, no iOS surface.

## Fixes

- Moved `PrivacyShieldRedactedSpokenChannel` +
  `PrivacyShieldRedactedSpokenLabels` verbatim from
  `WorldAccessibility.swift` to `AccessibleControls.swift`
  (Foundation-only, core-included, live-region semantics home).
  Public API unchanged; no fake call site added — wiring still
  lands with the Privacy Shield / spoken-readout seam.
- `EndpointSecurityPolicy.multiLabelPublicSuffixes` is now
  `private` (referenced only inside its own file; verified by
  code search before the search rate limit).
- Baseline: removed the 2 stale entries + the privatized
  symbol; ceiling 1874 -> 1871 (= allowlisted count).
  Remaining guardrail failure is exactly the 3 outfit-copy
  symbols (actual 1874 vs ceiling 1871), queued on base
  execution — not baseline-added, per the ratchet.

UNVERIFIED-ON-APPLE: no Xcode here; simulator verdict owed on
this commit.
