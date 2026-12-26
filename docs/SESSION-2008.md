# Session 2008 - LiquidGlass book-compact rail

CI 9a212370 (c1104 iOS) Lint completed/failure,
Swift/Appetize in progress; db5471d7 + 6a2e6a8a
all completed/failure (standing). Android
ac460d73..c1376e30 ahead 30 is a test-fix merge
train; its border pre-clamp pair (2d874c70
removes, 3fb4627a restores) nets to the s1997
iOS contract, no iOS change.

Queued cdf361c4 LiquidGlass arm taken. Android:
compact-height book posture locally promotes
the start rail (shared policy unchanged), the
leading-pane dock clears, the canopy is capped
between rail and hinge (book - rail - 2*gap,
floored 0), status-bar padding only with no
rail and no book pane, and the ultra-compact
dock drops outer/content/tab vertical padding
to 0 (else max(gap/2, 4) / 4 / micro spacing).

iOS audit @9a212370: LiquidGlassShellView
switches on context.isWide alone; no book,
compact-height, or ultra-compact seam and no
book/hinge producer in the shell context.
Landed LiquidGlassBookRailPolicy.verdict in
SheetPaneTitlePolicy.swift + 5 XCTest. Unknown
book width never promotes; unknown rail width
yields no canopy cap; garbage gap/micro
sanitise instead of NaN-poisoning (Android
keeps the poison). Defect preserved: a shared
rail does not clear the bottom dock, only the
book-promoted rail does (verbatim Android).

Owed: shell-context book/compact-height/
ultra-compact producers + LiquidGlassShellView
consuming the verdict, dialog-footer +2 /
chip-order (8da3b522), phototools footer
(15db9287), segmented/slider/IM/region-debug/
Frutiger/minimap hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).
