# AgentWearablesUpdate / COF sync delta — iOS contract (cycle 422, STAGED)

Source: Android merge `16c129fbc5417c03ff814d7e8562abf64309d16b`
(PR #69, parents `9038f39c` + `e9a431ae`), read exactly via PAT:
ViewerSession +110/−50, AisClient +38, InventoryRepository +13,
UdpInventoryDataSource +30, Models +11/−1, Messages +3/−2,
ThemedToolChrome +1/−1, tests AgentWearablesAndCofSyncTest +437
(4 cases), OutfitAndMultiHudTest +48, SessionTest +2 (test-only
`receivedPackets` alias, no iOS leg).

## PR #59 overlap — DISTINCT, not superseded

PR #59 (merge `46ea14d6`, same title, 20:30Z) landed the
foundation: AgentWearablesUpdate (Low 382) decode/encode, worn
state, COF link sync, mandatory/RLVa guards, Take Off UI
(ViewerSession +480/−41, Messages +45, Wire +1, RlvaEngine,
3 UI files, 603-line test). PR #69 (22:25Z) is a hardening delta
on top. **PR #59 is still unmirrored on iOS** — this leg stages
only the PR #69 delta; PR #59 foundation is G-422-2 catch-up and
must land with/before this at s896 clearance. Cycles 420/421
(wearable resolution) are adjacent, not a substitute.

## Contract (PR #69 delta, exact)

- Models: `WearableType.isMandatoryBodyPart` (Shape/Skin/Hair/
  Eyes) + `rlvaName` (enum name lowercased, for
  `@addoutfit:`/`@remoutfit:`); `WornWearable.type` alias;
  `WornWearable.isMandatoryBodyPart` now via the slot property.
- Messages decode guard: missing count byte → 0 entries; entry
  needs 33 bytes remaining or decode stops (partial tail dropped).
- `wearableSerial` resets to 1 at login reset AND disconnect
  reset (with worn clear + synced flag false).
- `resolveLinkedItem(item, inv = current)`: loaded target wins;
  else synthesize target (id = link assetId, assetId = worn
  entry's assetId or nil, assetType inferred: invType 18 →
  body-part code ? 13 : 5 incl. invalid → 5; 6 → 6; else 24).
- `createInventoryLink` via repository `createLink`: AIS POST
  `category/<folderId>` `{"links":[{linked_id,type,inv_type,
  name,desc}]}` (defaults 24/18), UDP LinkInventoryItem fallback
  (new sender verb). Old 254-char truncation removed both paths.
  Returned id may be targetId (AIS extract fallback; UDP always);
  failure/unparseable → random UUID.
- COF Mutex serializes remove-links, whole COF sync, and
  take-off stale computation+removal (computed inside lock);
  empty removal no-ops unlocked; nested callers use Locked
  variant. iOS: serial queue/actor, same nesting rule.
- `removeWearable` = alias of `takeOffWearable`.
- `detachInventoryItem`: worn match (direct or via COF link
  target) → takeOffWearable before `@detach` gate; else gate,
  detach unwrapped target, remove stale COF links.
- Save-outfit supplement loop: unlinked non-null worn entries
  get AT_LINK/18 links (blank name → slot label); sent count
  NOT incremented for these (quirk).
- ThemedToolChrome: disabled chip fg = onSurface @ 0.38 (was
  fg @ 0.42) — iOS shell applies same alpha on its chip surface.

## Gaps

- G-422-1: landing blocked s896; queue …419→420→422.
- G-422-2: PR #59 foundation unmirrored (wire, worn state, COF
  sync core, guards, UI) — prerequisite catch-up, bounded chunk
  of its own; do not land 422 alone claiming wearables parity.
- G-422-3: quirks mirrored, Android decision: no name truncation,
  targetId-as-link-id, supplement uncounted, `rlvaName` alpha vs
  possible alpha_mask enum spelling — verify enum name at landing.
- G-422-4: live wiring (AIS/UDP execution, COF queue, SwiftUI
  touch surface, lifecycle) + base-candidate (commonMain once
  U-67 clears; base untouched) + no Xcode, UNVERIFIED-ON-APPLE.
