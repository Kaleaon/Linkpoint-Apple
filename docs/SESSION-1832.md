# Session 1832 (iOS): default bounded landmark download

CI 7eaab05f Lint failure standing, Swift Lint/Appetize
queued; e9abb11b Lint failure, Swift Lint/Appetize
cancelled. Android 980bb8f0..f1616936 ahead97 is a
Stitch merge train, no iOS contract.

Same unassigned-seam class as s1831: `fetchLandmarkAsset`
required `onFetchLandmarkAsset`, which no production
code assigns (tests only), so landmark asset resolution
always returned nil live.

Fix, mirroring the gesture/notecard paths:

- `LandmarkViewerAssetURL.build` (pure, beside the
  landmark policy): `?landmark_id=<uuid>` -- the form
  Android core requests (LandmarkResolutionTest) --
  with `EndpointSecurityPolicy` validation before and
  after; opted-in cleartext validates, strict rejects,
  stale id replaced.
- Default path: holder `boundedData` at the capability
  cap (pinned transport for cleartext, never the raw
  `currentSession` passthrough), non-2xx / transport
  failure / unparsable payload all fail closed to nil,
  parsed with the existing `parseLandmarkAsset`.
  Handler seam unchanged for tests.

One XCTest pins the builder. Still owed: script-source
handler default (needs its UpdateScript caps, not a
ViewerAsset query), deselect verb/signal, local-texture
promotion, on-device. UNVERIFIED-ON-APPLE (no Xcode);
CI pending. Mirror out: mac equivalent at gate.
