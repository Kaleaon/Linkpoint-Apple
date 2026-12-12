# Mirror cycle 492 (iOS): PR #301 snapshot preview / J2K Photo Album

Android merge `f1e2af0f2b6736062b53c935f2b5ca667f671090`
(11 files +1791/-99): "feat(phototools): add snapshot preview
sheet with J2K Photo Album upload". Phototools upload no
longer fires immediately: a frozen-frame preview sheet
(Crop/Fit, Retake/Close, Screen/1080p/1:1 Square/Hi-Res 2K
presets, JPEG/PNG local formats, name max 63, description
max 127, Hide HUD before capture, Destination: Photo Album
+ fee row) encodes ISO 15444-1 JPEG2000 (.j2c, power-of-two
<=1024) off the main thread, requests the server fee quote
(NewFileAgentInventory, asset_type texture/0,
inventory_type snapshot/15, typeDefault 15 Photo Album,
nextOwnerMask 581632), and charges only on the explicit
second tap "Confirm Upload (L$...)".

## Landed

- `Linkpoint/SnapshotPreviewPolicy.swift` — preset/format/
  framing catalogs with exact Android labels; aspect-safe
  center-crop and fit geometry; .j2c upload dimensions
  (proportional clamp to 1024, nearest power of two, min 4,
  ties low); name/description sanitizers and timestamped
  default name; local-save file-name prefix sanitizer; .j2c
  SOC/SIZ payload validation (rejects JPEG/PNG); exact quote
  request fields; capability gate (connected +
  NewFileAgentInventory non-blank); fee/button copy; and
  `SnapshotPreviewUploadGate`, the two-step state machine
  (quote never charges, confirm exactly once, edit/retake/
  dismiss invalidates via generation bump, dismiss blocked
  only while uploading).
- `LinkpointTests/SnapshotPreviewPolicyTests.swift` — 11
  XCTest cases carrying the Android vectors (1024x512,
  1024x1024, 512x1024, centered crops, 486x1080 fit, 63/127
  limits, Photo Album quote fields, two-step gate).
- pbxproj registration (C492 ids).

iOS translation: SwiftUI sheet in the safe area, 44pt touch
targets, VoiceOver labels, Photos add-only save (sandbox,
no Pictures folder), cancellable encode/quote task that
also cancels on backgrounding before confirm. Existing
`AssetUpload.swift` upload-kind/typeDefault modelling is
credited; this adds the snapshot-preview contract.
Android defects not copied: UTF-16-unit truncation (grapheme
prefix here), quote invalidation limited to text edits
(covers preset/framing/format here), require() crashes on
bad geometry (nil here).

## Verification / gaps

swift_balance clean; python mirror of geometry/gate vectors
PASS. No Xcode/Swift toolchain in the sandbox —
UNVERIFIED-ON-APPLE, Appetize verdict owed. Follow-ups:
live sheet wiring, Filament frame freeze + Hide HUD, J2K
encoder, Photos save, session quote/confirm verbs.
