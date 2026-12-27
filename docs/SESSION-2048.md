# Session 2048 — Brutalist compact nav tabs

Android delta since f3b82ce8 was two commits: debf561a
(PR #6098) plus its merge. It gives every Brutalist compact
nav tab a 1 dp structural border (active and inactive) and
aligns the non-scrollable tab row spacing with the
scrollable one.

iOS had no Brutalist compact-tab contract
(`compactNav`/`navTab`/`BrutalistShell` search 0). Landed
`BrutalistCompactNavTabPolicy` in
`ShellChromePanelPolicy.swift`: tab border = panel border
when present, else `borderStroke` at
`resolveShellRuleWidth` (layout border width, 1 pt
fallback), independent of active state; tab spacing =
quarter list spacing clamped 0...4 pt for both scrollable
and non-scrollable bars; content padding = quarter
spacing unit clamped to micro spacing. Garbage inputs
sanitise without ever dropping the outline. XCTest x3
mirrors the Android vectors.

Still owed: SwiftUI host adoption (tab surface stroke +
row spacing in the compact bar), queued mesh/terrain
occluder + RLVa showinv arms, on-device proof.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
