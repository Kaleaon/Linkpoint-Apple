# Build Studio asset picker / batch PBR — iOS (mirror cycle 475)

Android PR #306, merge `4fba852f`, 8 files +1501/-175:
inventory asset picker for Build Studio Legacy/PBR tabs,
transactional multi-face PBR commits in one
`ModifyMaterialParams` POST, resolved prim/mesh/sculpt face
counts, strict Legacy texture UUID validation, typed status.

## Landed this cycle (bounded chunk)

`Linkpoint/BuildStudioAssetPickerPolicy.swift` — pure policy
over the existing `InventorySnapshot`: `resolvedFaceCount`,
target/inspection face resolution, face labels, strict UUID
parse, `BuildStudioStatus`, transactional commit outcome,
batch planning (distinct non-negative sides, in-flight and
no-valid-sides guards, single flush), picker default folder /
link unwrapping / type filter / loaded search / breadcrumbs /
display names. 7 XCTest in
`LinkpointTests/BuildStudioAssetPickerPolicyTests.swift`.

iOS parameters: touch (48 pt minimum targets), single-window
phone/tablet, safe areas owned by the future sheet, strict
lifecycle. No macOS code or parameters copied.

## Defects not copied

- Android flushes a partially queued batch (`queuedAny`);
  the iOS plan requires every valid side queued first.
- Android default-folder pick is map-order dependent;
  iOS picks deterministically.
- Android `UUID.fromString` accepts non-canonical forms;
  iOS requires canonical UUIDs.
- Source-string tests replaced with behaviour tests.

## Catch-up / remainder

- SwiftUI picker sheet (search, breadcrumbs, Up/Refresh,
  auto-fetch unloaded folders, safe-area insets) and Build
  Studio host wiring — iOS has no Build Studio sheet yet.
- Live session send of the single `ModifyMaterialParams`
  POST and optimistic-state rollback at the call site.
- UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; Appetize
  verdict owed on the landed head.
