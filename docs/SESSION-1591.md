# Session 1591 — diagnostic-less body failures, round 2

CI on 554625d2: Lint workflows SUCCESS, guardrails SUCCESS,
Swift Lint FAILURE (pre-existing), visionOS unknown platform
visionossimulator (infra), simulator still running at audit.
40952fec simulator finished its test suite 4647/0, then the app
build failed on one diagnostic-less type-checker error:
`InventorySharePickerSheetView.swift:122:25` (`body`). The same
single error is the device failure on 554625d2. macOS on
554625d2 fails on the analogous single error at
`LoginView.swift:2413:25` (retained-chat sheet `body`).

Changes (behaviour-preserving decomposition only):

- `InventorySharePickerSheetView`: the s1589 section split was
  not enough, so `body` now composes typed pieces —
  `sheetList`, `@ToolbarContentBuilder sheetToolbar`,
  `confirmActions(for:)` / `confirmMessage(for:)` alert
  builders, a `confirmPresented: Binding<Bool>`, and a
  `sheetTitle: String`. Identifiers, copy, tasks, and dispatch
  are unchanged.
- `RetainedChatSheetView` (LoginView.swift): the s1590
  chatScroll split was not enough on macOS, so the toolbar and
  title are typed builders (`closeToolbar`, `sheetTitle`) and
  each row is its own `RetainedChatLineView` type instead of a
  `@ViewBuilder` function.

Verification: `swift_balance` ([], 0) on both files via
vectors.py import; no trailing whitespace. No Apple compile is
possible in this Linux sandbox — UNVERIFIED-ON-APPLE; the
device/simulator/macOS CI verdicts on this commit are the
proof. iOS/macOS shell only; nothing to mirror.
