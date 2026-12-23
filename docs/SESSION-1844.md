# Session 1844 (iOS)

CI 6e16e302 Lint failure standing, Swift Lint/Appetize
queued; 988c8aa7 Lint+Swift Lint failure, Appetize
cancelled. Android f470f99c..15e73e1b ahead220 Stitch
train; one genuine contract in it: 47573f03 "Fail
studio-plan rez closed on missing bundled asset
payloads".

Gap: iOS discovered a missing payload only when that
id's sequential upload was attempted -- earlier ids
had already uploaded (fee spent) and promoted, and
the failure was untyped unexpectedError. The
prequoted missingPayloadIds were ignored entirely.

Landed the Android contract in iOS parameters:
typed missingBundledAssetPayload(missingTextureIds:)
(iOS plans carry local textures only, no material
ids), checked before any upload from prequoted
missing ids union the new adapter
missingLocalTexturePayloads check (same embedded >
registry resolution, via new
StudioPlanQuotePolicy.missingPayloadIds), in
referenced order. Upload opt-out still rezzes
sanitized. Label + L10n key + xcstrings x11 locales
verbatim Android 47573f03 (%1$d -> %1$lld). 1 XCTest:
policy, typed failure with zero uploads/prims, label
count, opt-out completion.

Still owed: deselect verb+signal (base verb first),
scene adapter hooks, on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS missing-payload precheck owed at the mac
gate, in macOS parameters, never copied.
