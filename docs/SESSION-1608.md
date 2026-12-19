# Session 1608 — ParcelInfoView SwiftFormat indent debt

CI audit at session start (head 6aee316f, mirror cycle 794):

- 6aee316f: Appetize / Lint workflows / Swift Lint all pending.
- ef1df986 (s1607): Lint workflows SUCCESS; Appetize and Swift Lint
  cancelled by concurrency.
- 21f015ba (s1606): Lint workflows SUCCESS; Appetize and Swift Lint
  still queued — the macOS verdict past the InventoryView
  `loadTexturePreview` / type-check layer is still owed.
- f673f8d0 (s1605) Appetize finished: device + simulator SUCCESS,
  macOS FAILURE with exactly the two InventoryView diagnostics s1606
  addressed (`loadTexturePreview` member + type-check timeout, each
  reported twice), visionOS infra failure with no Swift diagnostics.
- f2cbcb26 (mirror c793) Swift Lint FAILURE: 1674 errors, of which
  549 are `(indent)` errors in `ParcelInfoView.swift` — the largest
  single-file share, left by the s1596 stage/section split, which
  kept the original body indentation inside the new builders.

## Change

Re-indent exactly the 549 flagged lines in `ParcelInfoView.swift`,
nothing else:

- lines 220–361 (`parcelBodyStage2` modifier chain): +4 — chain
  continuations after the `AnyView(...)` call sit one level in.
- lines 366–523 (`parcelListContent`, `parcelMainContent` bodies): −4.
- lines 528–801 (identity/access/covenant/media/flags section
  builders): −8 — they kept List > Section depth.
- lines 1607–1609 (`#if canImport(UIKit)` keyboard block): −4 to
  align with its `TextField`.
- lines 1627–1630 (modifiers after the buyer-field `#endif`): +4,
  matching the price field's post-`#endif` chain.

Whitespace only: stripped line content is identical before/after
(asserted), no trailing whitespace introduced, `swift_balance`
`([], 0)` via vectors.py import. Expected Swift Lint count drops
from 1674 by 549 (plus s1606's two DiagnosticsViews fixes, already
landed but not yet lint-verdicted) once CI runs on this head.

UNVERIFIED-ON-APPLE: no Xcode on this VM; SwiftFormat itself could
not be run locally (no binary, disk at floor), so the indent deltas
are derived from the flagged-line set and the surrounding unflagged
code, and the lint verdict is owed by CI.
