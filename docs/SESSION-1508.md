# Session 1508 (iOS): inventory-unpacked event cue

CI on s1507's 4d3b4f5b: Lint 50287799642 SUCCESS,
Swift Lint & Format 50287799678 / Appetize
50287799760 FAILURE -- the pre-existing layers.

## Chunk

`inventoryUnpacked` was one of the remaining
unwired `UiSoundEffect` cues. Audit: the Quick
Unpacker flow lives in `CommerceInventoryStore`
(`unpackProgress`: idle / working / done /
unconfirmed / error, `UnpackProgressState` in
InventoryShoppingTools.swift); the store holds no
sound settings, and the progress banner renders in
`InventoryView`, which is also where an unpack is
started. So the cue wires at the view, the same
shape as s1507's snapshot sites:

- `UiSoundEventCuePolicy.effectForUnpackCompletion`:
  cues only on entering `.done` from a non-done
  state. Working steps, the unconfirmed-copy
  safety outcome (box kept in-world) and errors
  stay silent; a done banner re-rendering does
  not re-cue.
- `InventoryView` observes `unpackProgress` via
  `onChange` and plays through
  `UiInteractionCuePlayer.playEffect` with the
  root-injected `VoiceStore` environment read
  (both scenes inject it in LinkpointApp).
  Settings gate/cooldown stay in the player; the
  250 ms cooldown folds simultaneous observers
  (tab + docked inventory) into one sound.
- Known limit: the cue needs an inventory surface
  mounted at completion; navigating away mid-run
  means no cue. Store-level plumbing of sound
  settings would lift that, at the cost of a new
  store cross-reference.
- 1 XCTest (entering done cues, other transitions
  silent).

Remaining unwired cues: alert, keywordAlert.
`alert` audit note for the next session:
SessionBridge already has `playAlertFeedback()`
(native alert audio + haptic for toast/modal/
LoadURL surfaces), so wiring `.alert` there must
decide replace-vs-layer, not just add a call.

## Verification

swift_balance ([], 0) on all three edited Swift
files (vectors.py import), Python replica of the
policy decision PASS 4/4, cue site count asserted,
no trailing whitespace. UNVERIFIED-ON-APPLE: no
Xcode here; the XCTest runs only on Apple
CI/device.
