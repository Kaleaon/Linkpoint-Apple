# Session 1990 - material swatch typed blocks

CI cbb50c97 Lint completed/failure standing, Swift
Lint queued, Appetize pending; dda94381 Lint + Swift
Lint failure standing, Appetize in progress. Android
d22d70f8..f96fb184 ahead 1: CI KDoc/file-size fix, no
iOS contract.

Took the next bounded slice of queued Android
425aa110 (localized controller errors; persona slice
landed mirror c1091): material-swatch apply blocks.
iOS audit at cbb50c97: SwatchApply / MaterialSwatch
code search 0 - no swatch host. Landed in the
existing BuildStudioTextureLogic.swift:

- SwatchApplyBlockReason (noChannelsSelected /
  objectUuidUnavailable), stable keys, Android English
  verbatim, blank/raw-key/%/control localized results
  degrade to English.
- MaterialSwatchLabelPolicy: stored label trimmed
  verbatim (blank stays blank, no baked Face N);
  display label resolves localized Face N from
  sourceFaceIndex coerced >= 0 (nil -> 0), template
  must carry {face} once.
- SwatchApplyBlockedPolicy precedence verbatim from
  Android texture tab: missing capabilities (joined
  ", "), typed reason, non-blank caller error, generic
  apply-failed.
- XCTest x4 mirroring Android vectors (typed reasons
  without English literals, blank sampled label,
  display-label sites, precedence).

Owed: swatch tray/texture-tab host + apply pipeline,
xcstrings entries, rest of 425aa110 (CrowdDiet RLVa
detach reason + generic attachment label), persona
host, COF/segmented/SeeAVs/badge/background hosts,
on-device. Mac swatch-block seam owed at gate,
staged-only. UNVERIFIED-ON-APPLE (no Xcode; replica +
balance only).
