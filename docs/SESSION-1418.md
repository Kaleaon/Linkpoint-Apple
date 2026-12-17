# Session 1418 — iOS

CI verdicts at session start: dc54867d (s1417 SwiftFormat
layer) Swift Lint & Format 49963635673 + Lint 49963635703
queued, Appetize 49963635725 cancelled; 31e4790f (c691
QuickPrefs radio adoption) Swift Lint & Format 49965119798
+ Lint 49965119711 queued, Appetize 49965119699 pending.
SwiftFormat proof incl. c690/c691 files, SwiftLint strict
first run and Appetize verdict still owed on the queue; no
new failure layer.

Landed (G-690-1 remainder, menu-item adoption):
LanguagePickerSheet language rows now apply
`themedButtonStateSemantics(.menuItem(selected: row.isSelected))`
instead of a bare conditional `.isSelected` trait. Selected
row keeps the VoiceOver selected trait, unselected rows
claim none, neither claims toggle or a value (menu items
offer selection/state only, Android ThemedDropdownMenuItem).
Checkmark, identifiers, targets and actions unchanged. One
XCTest pins the menu-item contract.

iOS shell adoption of the c690 policy; Android already has
the semantics (PR #1263), nothing new to mirror.
Catch-up G-690-1 remainder: icon-toggle active-container
rendering; G-689-1 inline transcript host.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
