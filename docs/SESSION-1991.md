# Session 1991 - Crowd Diet labels, RLVa reason

CI ff054c35 Lint completed/failure standing, Appetize
in progress, Swift Lint queued; cbb50c97 Lint + Swift
Lint failure standing, Appetize cancelled. Android
f96fb184..f3e47e9f ahead 39 merge train (genuine
1bd79f81 floater viewport clamping, 888cdd06 fitRail
solver, Skeuomorph/Brutalist arms queued behind this
slice).

Took the last bounded slice of queued Android
425aa110 (localized controller errors; persona c1091,
swatch s1990): Crowd Diet. iOS audit at ff054c35:
CrowdDiet code search docs-only, no planner/health
host; TryOnBlockedSlot exists in Outfits.swift (c1088).
Landed there:

- CrowdDietAttachmentLabelPolicy.storedName: script
  name only while display name blank, else non-blank
  display name, else point label -- unnamed/no-point
  stays blank, generic never baked in (Android test
  vector). storedPointLabel script fallback verbatim.
- displayName: blank stored name resolves localized
  generic "Attachment" at display time (Avatar Health
  shed row); blank/raw-key/control results degrade.
- rlvaDetachReason + lockedSlot (Android
  lockedSlotsFrom): host reason verbatim (even blank,
  Android ?: -- hosts must not feed one), nil resolves
  localized "Detaching is restricted by RLVa"; slot
  label point-else-name, non-positive point -> 0.
- blockedSlotDisplayLabel precedence: wearable >
  point > non-blank slot label > localized generic.
- TryOnRevertFailureReason (notConnected /
  cofSyncFailed) + failureNotice: typed reason wins,
  disconnected restore carries no English failure
  message, non-blank caller message verbatim, else
  generic outfit-action-failed. English verbatim.
- XCTest x5 mirroring Android vectors.

425aa110 is now fully mirrored at seam level. Owed:
Crowd Diet planner/health host + blocked-notice
rendering, xcstrings entries, swatch/persona hosts,
COF/segmented/SeeAVs/badge/background hosts,
on-device. Mac Crowd Diet seam owed at gate,
staged-only. UNVERIFIED-ON-APPLE (no Xcode; replica +
balance only).
