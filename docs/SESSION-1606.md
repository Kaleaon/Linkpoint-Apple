# Session 1606 — macOS InventoryView layer: loadTexturePreview gate + itemRows type-check

Date: 2026-12-19 (CST). Head at start: `f2cbcb26` (mirror cycle 793).

## CI audit

- `f2cbcb26`: Lint workflows SUCCESS; Swift Lint FAILURE (1674
  SwiftFormat errors — the 1672 pre-existing baseline plus 2 new
  indent errors in `DiagnosticsViews.swift:307/309` from cycle
  793); Appetize pending at audit.
- `f673f8d0`: Lint workflows SUCCESS; Swift Lint FAILURE at
  exactly the 1672 baseline (session 1605's re-indent held);
  guardrails SUCCESS; visionOS infra (`unknown platform:
  visionossimulator`); device/simulator in progress at audit;
  macOS FAILURE with exactly 2 errors (below).
- `dcb173cc`: Lint workflows SUCCESS; guardrails SUCCESS;
  simulator SUCCESS; device (iphoneos) SUCCESS; visionOS infra;
  macOS FAILURE with the same 2 errors.
- `d6bfac22`: device + simulator SUCCESS; macOS FAILURE
  (InventoryView timeouts session 1604 split); visionOS infra.

## The macOS layer

Both `dcb173cc` and `f673f8d0` macOS logs narrow to:

1. `InventoryView.swift:848` — `CommerceInventoryStore` has no
   member `loadTexturePreview` on macOS. The store method was
   `#if canImport(UIKit)`-gated, but everything it touches is
   cross-platform: `textureFetchSource` is ungated,
   `ViewerAssetTextureFetchSource` is CoreGraphics/ImageIO only,
   and `TexturePreviewImage` / `InventoryTexturePreviewView`
   render through `PlatformBridge`. The gate was the bug, not
   the call site — ungating gives macOS the same texture
   preview sheet iOS has instead of gating the sheet away.
2. `InventoryView.swift:1839` — type-check timeout in
   `itemRows` (the row initializer, drag payload/enabled
   expressions, background ternary, and three closures in one
   `ForEach` expression). `folderRows` passed; `itemRows` did
   not.

## Change

- `CommerceInventoryStore.swift`: `loadTexturePreview(assetId:)`
  ungated and dedented to member level; body unchanged.
- `InventoryView.swift`: `itemRows` now delegates per item to
  `itemRow(_:isGlobalSearch:inMultiSelect:)`; tap/long-press
  handlers, drag payload, drag-enabled state, and row
  background are separate typed helpers (`itemPrimaryTap`,
  `itemLongPress`, `itemDragPayload`, `itemDragEnabled`,
  `itemRowBackground`). Modifier order and behaviour unchanged.
- `DiagnosticsViews.swift`: the cycle-793 ternary continuation
  (2 SwiftFormat indent errors) rewritten as if/else, restoring
  the 1672 baseline.

## Verification

- `swift_balance` (vectors.py import): `([], 0)` on all three
  files; no trailing whitespace.
- Preservation check: every behaviour token from the old
  `itemRows` block (tap decision, toggle/entered, action sheet
  target, payload fields, drag-enabled inputs, background
  opacity, favourite lookup, row id) present in the new code.
- UNVERIFIED-ON-APPLE: no Xcode in this sandbox. Whether macOS
  compiles past InventoryView, and whether the SwiftFormat
  count returns to 1672, is owed by CI on this commit.
