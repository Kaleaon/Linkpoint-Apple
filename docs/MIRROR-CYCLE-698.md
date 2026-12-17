# Mirror cycle 698 — iOS leg

Target: Android PR #1563 (7c463ad8) ThemedFlowActionRow
overflow guardrail — bounded horizontal action/switcher
strips (IM/group thread switchers, post-disconnect thread
strips, chat-log channel chips, estate tabs, cockpit
strips) cap inline chips at 6, fold the rest into an
overflow menu ("More groups (2)", "More conversations (n)",
"More log channels (n)", "More group threads (n)",
"More IM threads (n)"), keep selected + pinned (chat-log
"All") entries inline by evicting the last non-required
chip, and never overflow/clip the container; chip
accessibility labels survive in row and menu alike.

iOS translation (`BoundedFlowActionRowPolicy.swift`,
policy + host + 12 XCTest): pure partition policy matching
Android's published vectors (9 entries, cap 6, selected 7
-> inline [0,1,2,3,4,7] overflow [5,6,8]; pinned 8 +
selected 7 -> overflow [4,5,6]), overflow-label table
verbatim, bounded strip height (44 pt floor, Dynamic Type
growth clamped to 96 pt), and a SwiftUI host
`BoundedFlowActionRow`: horizontal ScrollView (scrolls
within bounds, showsIndicators off), LazyHStack of inline
chips with 44 pt touch targets, native Menu for folded
entries, safe-area-clearing horizontal padding inside the
scroll content, one-line visual truncation with the full
VoiceOver label preserved, .isSelected trait instead of
colour-only selection. Touch / single-window / safe-area /
Dynamic Type parameters; not a macOS copy.

Defect not copied: required entries exceeding the cap
could evict the selected entry in a naive port; here the
selected entry claims its inline slot first, pinned follow
in caller order, required set truncates deterministically.

Not a duplicate: WrappingFlowLayout wraps action rows onto
extra lines; no iOS strip capped inline chips with an
overflow menu or kept selected/pinned entries inline.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance via
vectors.py import + python replica only.

Catch-up:
- G-698-1: wire BoundedFlowActionRow into the live iOS
  strips (chat IM/group switchers, chat-log channels,
  post-disconnect sheet) replacing unbounded horizontal
  ScrollViews; localized overflow strings.
- G-698-2: Xcode/simulator + VoiceOver/Dynamic Type run.
