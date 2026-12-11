# RLVa #RLV shared folders / gates / camera clamp / vision sphere — iOS (mirror cycle 456, STAGED)

Target: Android PR #114 FEATURE commit
`ec4793eb2e0bc27dc6c1676d71b1fb5962c3d902`, 17 files
+1417/−74, parent `abbdd3dd77388387cfc8e0e6d4cbae73919d3254`
(merge `ed89d920`), read exactly via PAT gh.py (STATUS 200,
GH_LIMIT=1000000). HEAD form at Android `5cec0993`:
`RlvaEngine.kt` blob `42c63547…` identical to the feature
commit; `CameraRig.kt`/`ViewerSession.kt` later touches are
CI fixes (`052ce1a2`, `c92c46c3`, `4bb38177`), not RLVa.

## Credited on iOS today

- `InventorySnapshot`/`InventoryFolderInfo`/
  `InventoryItemInfo` + name-sorted `children(of:)` — the
  staged tree queries run directly on this snapshot.
- Director/MacroConsole RLVa gate seam exists but is
  AllowAll ("no real RLVa gate exists yet … until U-42") —
  there is NO iOS RlvaEngine, no owner-say intake, no
  restriction store. Nothing to credit for enforcement.

## Staged (this directory)

- `RlvaSharedFolderPolicy.swift` — pure policy: vision
  sphere state + overlay alpha (0…0.94), restriction store
  (normalizeOption, hasException tplure/sendim/recvim fix,
  attach/detach/findfolder/setsphere command handling,
  folder ancestor locks, camdistmin/max floor/ceiling,
  sphere aggregation, clear/release), camera clamp
  decisions, #RLV tree resolve/visible/getinv/getinvworn
  masks/findfolder/collect over `InventorySnapshot`, UI
  gate decision + fartouch + attachmentPt.
- `RlvaSharedFolderPolicyTests.swift` — 8 XCTest cases.
- `RlvaSharedFolderVectors.py` — Python mirror vectors.

## Honest gaps / seams

- UNWIRED: no live session seam on iOS. Owner-say parsing,
  effect dispatch (chat reply on channel, rez/detach
  attachment verbs, worn-wearables transmit, COF snapshot),
  and the restriction store's home are base-candidate
  (linkpoint-base commonMain, U-67 in flight — coordinator
  claims) + SessionBridge wiring at landing. The staged
  policy deliberately does not invent protocol behaviour:
  every rule above is transcribed from the Android commit.
- `InventorySnapshot` lacks effective-asset-type and
  link-target (base record fields); policy takes them as
  closures with identity defaults. Bridge must supply the
  real ones or getinvworn/collect will miss linked items.
- Vision-sphere overlay + locked placeholders are UI work
  at landing (single-window, safe areas, non-interactive
  overlay under HUD, emergency clear/disable never gated).
- No Xcode: Apple proof pending, UNVERIFIED-ON-APPLE.

## iOS parameters

Touch/single-window/safe-area/strict-lifecycle translation,
never a macOS copy: full-screen locked placeholders inside
the one window, thumb-reachable emergency controls, sphere
overlay above the Metal view, restriction state session-only
(cleared on logout/disable, never persisted).
