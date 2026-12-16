# Mirror cycle 675 (iOS): Find Original link resolution

Origin: burst remainder -- Android PR #1047 Places unified
travel (merge d1044f2a) and PR #1086 Find Original (head
1b80152c, merge f32a5a38), both merged 2026-12-16 after the
cycle-674 origin window. Places drawer still does not exist on
iOS (no PlacesView; GridSearch is a sheet), so the bounded
piece taken is #1086's pure half. G-674-1 at cycle start:
77c33c33 Lint 49863026160 + Swift Lint & Format 49863026165
queued, Appetize 49863026176 pending; 6f680803 simulator job
in progress, macOS/visionOS/iphoneos queued -- verdicts still
owed, now also on this commit.

Landed in `Linkpoint/InventoryFindOriginalPolicy.swift`
(+ 8 XCTest):

- `canFindOriginal` = `item.isLink` (AT_LINK 24 /
  AT_LINK_FOLDER 25, Current Outfit/Trash/Library included),
  Android capabilities rule verbatim.
- `resolve` -> resolved (target, isFolder, isLibrary,
  navigationPath below personal/Library root) / notYetLoaded
  (valid id, crawl incomplete) / broken (complete crawl,
  cycle, self-link, nil/zero id), covering direct and chained
  links, link-to-folder-link recursion, and folder links
  revealing the target folder row in its parent.
- `resolveRevealTargetById` for Outfits/worn jumps: plain item
  reveals itself, link resolves, missing id splits
  notYetLoaded/broken on crawl state, zero id broken.
- Library verdicts take explicit libraryRootId/libraryOwnerId
  parameters (Apple snapshot has no such fields yet; nil = no
  Library tree) following Android Models.kt parent-walk and
  unknown-parent owner rules.

Android defect not copied: its folder-link branch reports
notYetLoaded only when the folder skeleton is completely
empty; here a valid missing folder id during an incomplete
crawl is notYetLoaded, matching its item-link branch.

iOS parameters: value-type outcome for the single-window touch
inventory sheet (navigation path for the NavigationStack,
isLibrary for the Library tab, broken as readable failure);
sheet row/scroll/highlight, Outfits button and bridge Library
fields are queued wiring, not claimed. Places unified travel
(#1047) remains queued behind a Places drawer.

Verification: swift_balance via vectors.py import, python
replica of resolve/reveal/library/navigation rules, pbxproj +
allowlist checks. UNVERIFIED-ON-APPLE -- Appetize/Xcode owed.
