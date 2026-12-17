# Session 1417 — SwiftFormat final layer

CI verdicts: 443a5e55 Lint success, Appetize cancelled,
Swift Lint & Format 49956505536 FAILURE; 975e7882 Lint
success, Appetize cancelled, Swift Lint & Format
49958586887 FAILURE; b342946e (c690) all queued/pending.
Both failures are the same SwiftFormat layer (SwiftLint
strict skipped): 14 flagged lines in 4 files.

Fixed, whitespace/import-order only:
- ViewerNoticeBannerView retry-button modifiers take
  continuation indent (single-line trailing closure).
- InventorySharePickerPolicyTests: `) .blockedReason`
  spaceAroundOperators x7 (s1414 wrap collapse residue).
- ExtEnvironmentAndParcelAdminTests: XCTest import sorts
  with Foundation before the conditional imports.
- LinkpointApp docked banner padding modifiers align with
  ViewerNoticeBannerView( (s1416 mount residue).

Next: SwiftFormat proof on this head, then SwiftLint strict
runs for the first time; Appetize verdict. G-689-1 inline
transcript host and G-690-1 call-site adoption remain.
UNVERIFIED-ON-APPLE (no Xcode; balance/token checks only).
Apple-internal CI conformance, nothing to mirror.
