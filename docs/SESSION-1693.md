# Session 1693 - declutter slice 3 chat chrome overflow

Apple 71fab0b6..371011d9 mid-session (47 Stitch
merges, ChatScreenView untouched, re-chained with
anchor asserts); Android unchanged e7a77a03; CI
71fab0b6/e7845c64 Swift Lint + ShellCheck failure
class, Appetize pending/cancelled.

Audited the remaining declutter slices first: slice
11 (AO 93b8220c) is verified-already on iOS - the
slot title is its own row and Pick from Inventory is
full-width below, nothing squeezes; slice 8
(6ecd2655) is verified-already - Inspect 3D is
already developerMode-gated and iOS has no Animation
Explorer / Script Debug chips to gate (none invented).

Landed slice 3 (Android 2f648f67): the chat header
keeps presence + notification bell visible, and the
permanent Logs button plus the local mode-row
Translate chip collapse into one 48 pt overflow menu
(shell.ui.more_actions). ChatChromeOverflowPolicy
decides the items: logs always, translate only on
the local segment where Translation is available
(Android local-subview scope). Identifiers
chat_screen_logs_button and local_chat_translate_toggle
are preserved on the menu items; translate shows a
checkmark while on. Search stays in the local pane
where iOS already keeps it. Slice 5 (header collapse
below 840) remains queued.

UNVERIFIED-ON-APPLE (no Xcode here).
