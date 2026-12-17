# Mirror cycle 699 (iOS): sheet pane-title contract

Origin: Android 7c463ad8..72a653c3 (2 commits).

- eb4578e0: RLVa `@tpto` force-teleport test fix (global
  meters, not local). Production code unchanged — nothing
  to mirror.
- 72a653c3: `InventoryCreateMenuBottomSheet` passed neither
  title nor `paneTitleText` to `ThemedBottomSheet`, failing
  release compile; TalkBack pane semantics require one. Fix
  passes the same localized create-menu title the sheet
  header shows (`inventory_create_menu_title`, folder name).

## iOS translation

iOS has no inventory create-menu sheet and no localized
create-menu key (only `shell.inventory.new_folder`), so no
string is invented. The contract travels instead:

- `SheetPaneTitlePolicy`: resolve one pane title — explicit
  pane title first, otherwise the visible header title
  verbatim (whitespace folded to one announcement line,
  user names never truncated); `isSatisfied` pins Android's
  title-OR-paneTitleText rule as a testable check.
- `linkpointSheetPaneTitle` host modifier: VoiceOver
  container label with `.accessibilityElement(children:
  .contain)` — the sheet announces as a named pane while
  rows stay individually swipe-reachable. No-op when no
  title resolves. No layout/safe-area/lifecycle change.
- Wired into the inventory action sheet
  (`InventoryActionSheetView`), whose header/navigation
  title is the target folder/item name — the same string
  the header shows, per the Android fix.

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM): swift_balance
via vectors.py import, Python replica of the policy
vectors, tree readback after push. VoiceOver pane
announcement on a simulator/device is still owed.

## Catch-up

- G-699-1: adopt `linkpointSheetPaneTitle` in
  `SheetChromeModifier` / remaining modal sheets (audit
  which lack a navigation title), and give the iOS
  inventory create flow a localized create-menu title key
  if/when a create-menu sheet lands; Xcode VoiceOver run.
- G-698-1 (live-strip wiring/localized strings) and
  G-698-2 (Xcode/VoiceOver/Dynamic Type) remain open.
