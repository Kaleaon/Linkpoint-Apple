# Mirror cycle 1114 — iOS leg

Target: Android 5c8b477e..3981a3f8 (69 commits, genuine) and
Apple a527a72c..82881a24 (s2019 locomotion UUIDs, s2020
ChatOutboundPipeline + cleanup — already landed, verified).

Taken: Android b9c158fd "Account for compact transcript chrome
in scroll and search indices". iOS had no transcript layout
index policy (code search empty for transcriptLayoutItemCount /
TranscriptLayout; later searches rate-limited, absence also
asserted in the two edited files).

Landed TranscriptLayoutPolicy in Linkpoint/LocalChatModel.swift:
layoutItemCount (clamped message + extra chrome rows),
layoutIndex (search target + leading chrome), lastLayoutIndex
(auto-scroll/jump target, nil with no messages), and
extraLayoutItems (header/footer presence). XCTest vectors are
Android's numbers (5/0=5, 5/1=6, 5/2=7, handled 6+2=8) plus
search/jump/clamp rows. iOS parameters: single-window touch
transcript inside safe areas; no macOS parameters copied.
Host wiring (compact header row in the SwiftUI transcript)
remains owed; this is the policy+vectors chunk.
UNVERIFIED-ON-APPLE (no Xcode here).
