# Session 1436 — IM thread switcher strip (G-698-1) + c702 format fixes

CI on 4bbb7848 (cycle 702): Lint success, Swift Lint & Format
failure at the SwiftFormat step (job 154190232871 log:
CockpitDragDropPolicy.swift blankLinesAroundMark:3, indent:115,
indent:148), Appetize in progress. fba7ac01: Lint + Swift Lint &
Format success (session 1435 localized overflow proven),
Appetize cancelled. e55a3746 Appetize failure final and
eed7e113 Appetize failure final — the known four build layers.

Fixes: blank line after the MARK comment; the two flagged
multi-line guard continuations rewritten (wearable gate as an
if-block, share gate as a single-line guard with braced else),
semantics unchanged.

G-698-1 remainder: the IM thread detail now carries a bounded
switcher strip (BoundedFlowActionRow, .imThreads overflow,
selected thread kept inline, cap 6, localized "More IM
threads (n)") whenever more than one IM thread is open.
Switching reuses the list's routing: detached threads open
their sheet, others swap the detail in place. Chip identifiers
im_thread_switcher_<uuid>, strip im_thread_switcher. No new
user-facing literals (partner names are dynamic), so no
catalog keys. Group switcher + post-disconnect strip remain.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
