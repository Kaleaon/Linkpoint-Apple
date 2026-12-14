# Mirror cycle 593 (iOS) - LLEmbeddedItems preservation

Target: Android PR #806 (merge `e3f55cdc`, head
`fc6f945b`) "Preserve LLEmbeddedItems blocks when
encoding and saving notecards" - 7 files (parser,
ViewerSession fetch/save, editor UI carry + notice,
tests).

## Contract mirrored

- `ParsedNotecard(bodyText, embeddedItemsBlock,
  embeddedItemCount)`; raw-byte line scan captures the
  block verbatim (opens at braceDepth 1, `count` read
  at depth 2, nested braces tracked, inner `count` /
  `Text length` decoys ignored, CRLF + multi-byte
  UTF-8 names byte-exact).
- Encode writes a supplied non-empty block verbatim
  (newline appended if missing); no block keeps the
  `count 0` golden. Body `Text length` is UTF-8 bytes;
  encode does not normalize CR (BC-1 pin kept).
- Save resolution: supplied block, else load existing
  asset and reuse its block, fail closed if it cannot
  load; create opts out of preservation. Editor carries
  block+count and shows the preserved-on-save notice.

## iOS audit (at ccf5545d)

Shell `NotecardParser` (Inventory.swift, BC-1 copy) was
extract-only, encoder hardcoded `count 0`;
`fetchNotecardText` body-only; Commerce save fallback
encodes via count-0 `NotecardEncoder` twin - the strip
defect was live on iOS. Extended the existing parser
in place (no second codec): `parse()` +
`ParsedNotecard` + encode overload, `extractBodyText`
delegating. Credited: `NotecardFetchSession` ephemeral
session, `NotecardEditorRules`,
`InventoryCapabilityUploadClient`.

## Defects not copied

- Empty supplied block never becomes `count 0`; it
  falls through to load-existing / fail-closed.
- Supplied/loaded blocks are validated (prefix,
  balanced braces ending at the closing brace, count
  line) - invalid fails closed, never count-0 fallback.
- Negative/unparseable count coerces to 0 for the
  number but a present block still shows the generic
  preserved notice.
- A present-but-unreadable embedded section is
  reported (`embeddedSectionPresent`) and fails the
  save closed instead of stripping unknown content.
- Block context is bound to the item id; a stale block
  from another card never attaches.

## Landed

- `Linkpoint/Inventory.swift` - parser extension.
- `Linkpoint/NotecardEmbeddedItemsPolicy.swift` -
  save/loaded resolution, validation, notice, lifecycle.
- `LinkpointTests/NotecardEmbeddedItemsPolicyTests.swift`
  - 12 XCTest vectors (dual-import header per s1273).
- pbxproj C593 registration + reachability allowlist.

## iOS parameters

Touch sheet editor, single window; notice is static
text inside the safe area, VoiceOver-read, Dynamic
Type scaling, never blocking 44pt Save/Cancel. Block
bytes in memory only, item-bound, never persisted
(capability-URL hygiene). Save while the scene is not
active defers to activation; nothing uploads from the
background. No entitlement claimed. Same vectors for
iosArm64 / iosSimulatorArm64.

## Verification / catch-up

swift_balance + python replica; no Xcode here -
**UNVERIFIED-ON-APPLE**.
Catch-up G-593-1: live wiring - fetch returns parsed
block through SessionBridge/Commerce store, editor
state carries EditContext + notice, base
saveNotecardText verb takes the block (or Commerce
fallback uses parser encode + fail-closed load, never
the count-0 twin for edits); G-593-2: Xcode/Appetize
verdict.
