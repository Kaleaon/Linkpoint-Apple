# Session 1587 — next Swift layer + guardrails ratchet

CI at eaf97a84 (s1586): Lint workflows + guardrails SUCCESS,
Swift Lint FAILURE pre-existing, visionOS unknown-platform
infra. Device job down to ONE error and macOS to ONE error
(s1586 fixes held); simulator still running at audit.
CI at 668eb445 (mirror c784): Lint workflows FAILURE —
reachability ratchet 1875 > 1874, sole new unwired symbol
PictureInPictureWorldToolsPolicy.labelOnKey (c784's key
constants are only referenced inside the policy itself).

Fixes:
- AppContentDispatcher radarScope: snapshot.map now passes
  the view locale — RadarAccessibility.summarizeMinimap
  takes (MinimapSnapshot, Locale?) (MinimapView:806 call
  shape), the bare function reference no longer typechecks.
- ChangeThumbnailSheetView: capture-viewport button wrapped
  in #if canImport(UIKit). captureViewportAndPrepare() is
  UIKit-only and canCaptureViewport is already false off
  UIKit, so macOS hid the button but still typechecked the
  call. Behaviour unchanged on every platform.
- PictureInPictureWorldToolsPolicy: labelKey(enabled:)
  returns the catalog key literals directly; the labelKey /
  labelOnKey constants are deleted (unwired-symbol ratchet).
  Test inequality now compares labelKey(enabled:) values.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode. Verified by
swift_balance, replica asserts and CI annotations only.
