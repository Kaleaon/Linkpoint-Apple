# Session 1437 — group switcher strip (G-698-1) + format fix

CI on bd9ba42a (session 1436): Lint success, Swift Lint &
Format failure at the SwiftFormat step (job 154199630164 log:
MessagesView.swift:360 wrapArguments, :361 indent — the IM
switcher chip's wrapped accessibilityIdentifier), Appetize in
progress. 4bbb7848 Appetize failure final — the known four
build layers, publish skipped.

Fix: the IM chip identifier is now a single line, semantics
unchanged.

G-698-1 remainder: the group session view now carries the
same bounded switcher strip as the IM detail
(BoundedFlowActionRow, .groupThreads overflow, selected group
kept inline, cap 6, localized "More group threads (n)")
whenever the merged group set (memberships + active/chat/
notice groups, identical merge to the list) has more than
one entry. Switching swaps the open session in place; the
session view is keyed by group id so draft text and notice
panel state never carry across a switch, and onAppear
re-runs mark-read + lazy session start for the new group.
Chip identifiers group_thread_switcher_<uuid>, strip
group_thread_switcher. No new user-facing literals (group
names are dynamic), so no catalog keys. Post-disconnect
strip remains.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
