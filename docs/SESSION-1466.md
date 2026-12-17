# Session 1466 — camera bookmark decode boolean hardening

`CameraBookmarkPolicy.finiteFloat` read every numeric field via
`NSNumber.floatValue` with only a finiteness check. A JSON
boolean bridges to `NSNumber`, so persisted/corrupt payloads
invented pose values instead of being treated as absent:

- `true` yaw/pitch/distance kept a malformed bookmark alive
  (1 rad / 1 rad / clamped 1.2 m) instead of skipping it.
- `true` fovDegrees clamped to the 10° minimum instead of
  falling back to the legacy `fov` key or the 60° default;
  `false` rollDegrees read as a genuine 0.
- A boolean focusTarget/freeOffset component invented a 1 m
  offset instead of dropping the vector.

Fix: booleans are absent (CF type identity, the same pattern as
`DirectorPersistence` / spend guardrails / Destination Guide).
Genuine 0/1 numbers, clamps, and non-finite rejection are
unchanged. One XCTest covers required-field skip, optional
fallbacks, vector dropping, and genuine-value preservation.
iOS shell parser hardening; nothing to mirror.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
