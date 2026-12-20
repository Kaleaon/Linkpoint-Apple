# Session 1609 — macOS drag-source wrapper + WorldViewportHostView indent

CI at audit: 524f977f (s1608) all pending; 6aee316f Appetize/Swift Lint
cancelled, Lint queued; ef1df986 Lint SUCCESS, rest cancelled;
21f015ba Lint SUCCESS, Swift Lint FAILURE 1672 (549 ParcelInfoView,
fixed s1608; 191 WorldViewportHostView next), Appetize in progress with
guardrails SUCCESS, visionOS infra failure, macOS FAILURE with exactly
2 errors: InventoryView `cockpitInventoryDragSource` has no member on
`some View` — the modifier was defined only inside `#if os(iOS)` in
CockpitDragDropHost.swift while InventoryView calls it unconditionally
(exposed once s1606 cleared the earlier InventoryView macOS errors).

Fix, following the file's established pattern (cockpitPencilHoverHost,
cockpitWorldDropHost): rename the iOS implementation to
`cockpitInventoryDragSourceHost`, add an unconditional
`cockpitInventoryDragSource(payload:enabled:)` wrapper in the
cross-platform extension that forwards on iOS and is inert (`self`)
elsewhere. No caller change, no behaviour change on iOS, no new macOS
drag behaviour invented.

Also re-indent exactly the 191 SwiftFormat-flagged lines in
WorldViewportHostView.swift (hostLifecycleStage2/3/4 modifier chains,
+4), whitespace only, stripped content identical.

UNVERIFIED-ON-APPLE: no Xcode/SwiftFormat on this Linux VM; macOS
compile and Swift Lint verdicts owed from CI.
