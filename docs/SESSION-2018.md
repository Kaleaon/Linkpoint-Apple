# Session 2018 - chat-bar width budget counts emoji

CI 15bfe383 (c1112) queued/pending x3; 0ea3f50b Lint
completed/failure, Appetize cancelled, Swift Lint
queued; e6d8ce7a Lint + Swift Lint completed/failure
(standing class), Appetize in progress. Android
fc51e5e3..829b8e19 ahead 48: merge/test trains plus
genuine contracts (editable mesh, projector gobo,
shared-media whitelist, terrain smoothstep, emoji
budget/focus, parcel/Winamp extractions). Taken:
906e9f47, budget the emoji button in wide World Chat.

Android's non-compact width budget reserved 5 base
buttons while rendering 6 (history, range, emoji,
translate, roleplay, send), so compact mode engaged
late and the input could fall below its 160 dp floor.
Base 5 -> 6, default 6 -> 7 (WorldHudCoordinator,
read live at 829b8e19).

Landed WorldChatBarWidthBudgetPolicy appended to
WorldChatBarGeometry.swift (no new file): button
count 6/7/7/8, min-width formula (outer/input-row
padding 4/4, one gap per button, range button never
narrower than target, inline chrome, 160 input
floor, 48 touch-target floor), remaining-input
width, compact verdict with the 420 baseline floor.
Android WorldChatBarWidthBudgetTest numbers verbatim
in XCTest (590 min width, 130 remaining at 560,
compact 560 not 620, scaled targets compact at 620,
8 buttons inline at 680/850/952). Non-finite inputs
sanitise to floors; unknown width never forces
compact.

iOS bar renders fewer buttons today (no emoji/
translate/roleplay/dictation hosts); counts stay
Android's so the budget is correct as hosts arrive.
Host wiring (bar consuming the verdict beside
AdaptiveComposerPolicy, scaled-threshold producer)
owed with estate/material call sites, outfits/
terrain/particle-chip hosts, logTag logging.

UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica only).
