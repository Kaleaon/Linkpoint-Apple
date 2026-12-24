# Session 1893 (iOS) - gestures-enabled gate in the store

No Android delta since efdff931. Took the queued
gestures-enabled toggle lift: Android gates
playGesture / playGestureItem on areGesturesEnabled(),
but iOS kept the toggle as @AppStorage in the two
gesture sheets plus a UserDefaults read in the
chat-send path (c856), so CommerceInventoryStore's
play entry points - the SessionBridge handler and the
c1017 fetch-and-execute fallback alike - played while
muted whenever a caller skipped the sheet gate.

- `CommerceInventoryStore.gesturesEnabled`: one
  `gestures_enabled` key (absent = on, Android
  default), injectable defaults for tests; the sheets'
  @AppStorage reads/writes the same entry, so the
  toggle, banner, chat-trigger suppression, and play
  gate all observe one value.
- `playGesture(itemId:)`, `playGestureAsset(assetId:)`
  (sync), and the async fetch-and-execute
  `playGestureAsset(assetId:itemId:)` refuse while
  muted, before the bridge handler and before any
  fetch. Local preview (`executeGestureSteps`
  localOnly) is untouched - previewing in the editor
  while muted stays possible, matching the sheet
  banner's "active gestures stay saved" contract.
- SessionBridge chat-send now reads
  `commerceInventoryStore.gesturesEnabled` instead of
  open-coding the UserDefaults lookup.
- 3 XCTest (default-on + persistence, muted sync
  refusal before handler + unmute restores precedence,
  muted async refusal without fetch).

Still owed: gesture session sink wiring in
SessionBridge (onGestureSoundTrigger / onGestureChat /
local preview sinks are nil-dropped today).

UNVERIFIED-ON-APPLE (no Xcode on this VM).
