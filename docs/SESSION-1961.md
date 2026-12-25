# Session 1961 - effective font scale floor

CI 11104032 + 48b65f3b: Lint / Swift Lint / Appetize all
completed/failure (standing class). Android
ae1678ac..a9cd40c9 ahead 1: Aero glass fills routed
through drawGlassRoundRect + guardrail cap ratchets,
explicitly no rendering change -- no iOS contract.

Taken from the ae1678ac remainder: its last raw
`LocalDensity.current.fontScale` layout-guard reads
(DestinationsGuidePane, chat-bar compact threshold in
WorldViewportAndOverlayHost) now go through
`currentEffectiveFontScale()` (Theme.kt), i.e.
`effectiveFontScale` floors at
`LARGE_TYPE_FONT_SCALE_FLOOR` = 1.35 when large type is
on and preserves higher OS scales. iOS audit at
11104032: no effectiveFontScale / largeType seam
(search 0/0).

Landed: EffectiveFontScalePolicy in UiFontScale.swift
(floor constant + effectiveFontScale(fontScale:
largeTypeEnabled:)). Host passes its system scale and
large-type flag; iOS has no separate large-type setting
yet, so the driving setting is the host's call, flagged
in-code. Zero/negative under large type floors (Android
bare maxOf preserved); non-finite unchanged (iOS
addition -- Swift max(.nan, 1.35) would hide garbage).

Owed: layout-guard host call sites (destinations guide,
chat-bar threshold) + which iOS setting drives the
large-type flag; ae1678ac last arm (exact-token
borderStroke enforceContrast=false); strip/metadata
host; other-files id-derived identifiers; on-device.

UNVERIFIED-ON-APPLE (no Xcode here).
