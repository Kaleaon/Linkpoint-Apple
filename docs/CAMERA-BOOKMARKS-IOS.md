# Camera bookmarks (iOS) — cycle 494 catch-up

Android PR #264 (merge 8fe5468b) unified camera-bookmark
persistence (`camera_bookmarks_v1` first, legacy
`phototools_camera_bookmarks_json` fallback). Windows and
macOS landed the slice in mirror cycle 494; iOS was the
recorded catch-up. This lands it on iOS with identical
semantics: cap 50, names trimmed to 64, blank names
dropped, yaw wrapped (-pi, pi], pitch [-1.42, 1.42],
distance [1.2, 64], fovDegrees [10, 150] (legacy `fov`
key, default 60), rollDegrees [-180, 180], mode by
Android wire name (unknown -> ORBIT), focusTarget /
freeOffset clamped +/-4096 per axis, malformed or
non-finite payloads decode empty/skipped,
`{"items":[...]}` wrapper accepted.

- `CameraBookmarkPolicy.swift` + 11 XCTest: model, mode
  enum with Android wire names, sanitize / encode /
  decode, UserDefaults store (v1-first load, save clears
  legacy), add/remove returning the persisted list.
- iOS credit, not duplicated: `CameraVec3`
  (CameraPresets.swift) reused for vectors.
  `CameraModeValue` raw values are core CameraMode names,
  not bookmark wire names, so the bookmark mode keeps its
  own enum; mapping belongs to live rig apply (U-66).

## Defects not copied (same fixes as macOS 494)

1. Android encode takes first 50 before dropping blank
   names (wastes slots) — filter first, then cap.
2. Encode writes non-finite floats verbatim — sanitized
   to clamped defaults on encode too.
3. Save never clears the legacy key (stale resurrection
   if v1 blanked) — save removes legacy after writing v1.
4. Missing id falls back to non-unique name — kept for
   wire compat, duplicates de-duplicated with suffix.

Catch-up: live rig capture/apply + Photo Tools sheet
wiring (U-66), Appetize/Xcode proof, base U-67.
Linux camera-bookmark catch-up still owed (mirror queue).

UNVERIFIED-ON-APPLE (no Xcode here); swift_balance clean,
python mirror vectors pass. Base untouched (U-67).
