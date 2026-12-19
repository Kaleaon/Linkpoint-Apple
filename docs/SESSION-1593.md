# Session 1593 — sheet-chrome title overload + trash reason

CI at c28eff92: guardrails + ShellCheck success; Swift Lint
failure is the pre-existing format debt; visionOS fails on the
unknown `visionossimulator` platform (infra). Simulator tests
finished 4647/0, then the app build failed diagnostic-less at
the retained-chat `body` in LoginView. Device and macOS both
narrowed to the same two errors in
InventorySharePickerSheetView — the s1592 layer is cleared.
At 9e088593 the simulator suite finished 4647/1 (teleport
sync-wait timedOut flake; green at c28eff92).

Root cause, one shape in both sheets: `linkpointSheetChrome`
has three overloads — `verbatimTitle: String` (dismiss label
defaulted), `title: String` + required `dismissLabel: L10nKey`,
and `title: L10nKey` (dismiss label defaulted). Both call sites
passed an already-formatted `String` sheetTitle with no
dismiss label, so overload resolution picked the `L10nKey`
form and failed to convert — a clean error on device/macOS,
diagnostic-less in the simulator app build at LoginView.

Fixes:

- Share picker + retained-chat sheet: `verbatimTitle:
  sheetTitle` — the titles are already localized/formatted
  (`shareWith` with the recipient name; `disconnectViewChat`
  localized in locale), which is exactly the verbatim
  overload's contract. Dismiss behaviour unchanged
  (`showsDismissButton: false` both).
- Share picker dispatch: `evaluation.blockedReason ==
  .inTrash` names no case; the policy enum's item case is
  `.trashItem` (folder is `.trashFolder`, and this branch is
  the item target). The blocked-reason early return above
  means the flag is currently always false here; the correct
  member keeps the intent if that guard ever moves.

UNVERIFIED-ON-APPLE: Linux-side checks only (swift_balance
clean on both files, no trailing whitespace). iOS/macOS shell
only — nothing to mirror.
