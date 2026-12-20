# Session 1613 — ChangeThumbnailSheetView indent debt

CI audit: 36a748d6 (mirror cycle 797) and f8148eea (session 1612)
workflows were all pending/queued at audit; 041d7947/79524cc2 runs
were cancelled. No new device/simulator/macOS verdict yet. The last
completed Swift Lint run (21f015ba) reported 1674 error lines; the
ParcelInfoView (549), WorldViewportHostView (191), UiSound (88 of
99), GridSearchView (65) and McpBridgeCoordinator (62 of 63) shares
were fixed by sessions 1608-1612, leaving roughly 717 expected.

Next-largest shares are wrapArguments in test files
(RlvaSharedFolderPolicyTests 84, SlurlAndMinimapTests 62,
SystemDialogPolicyTests 56). The discriminator against unflagged
wrapped calls is closing-paren placement, but nested
`?.contains(...)` cases make the exact SwiftFormat rewrite unsafe to
guess without SwiftFormat locally, so those stay queued.

This session instead takes the largest remaining uniform indent
block: ChangeThumbnailSheetView lines 337-360, the whole
`#if canImport(UIKit)` capture-viewport block, flagged (indent) on
exactly those 24 lines. The sibling `#if` block at line 363 indents
its `if` to 16 and is unflagged, so the fix is +4 spaces on exactly
the 24 flagged lines. Stripped content is asserted identical; no
multiline strings in the file. Whitespace only, no behaviour change.

UNVERIFIED-ON-APPLE: no Xcode/SwiftFormat on this Linux VM; the
Swift Lint workflow on the next completed run is the proof.
