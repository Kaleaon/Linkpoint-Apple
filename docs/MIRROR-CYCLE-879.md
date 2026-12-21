# Mirror cycle 879 (iOS) — HIDE_HEAD_ONLY self attachment labels

Apple ab8c84b7..d7954ddb is iOS-origin (s1714 object-buy
contents type label, s1715 world-map item type labels);
contract out, nothing to mirror in. Android
08c40446..0abc81d8 ahead12: GLES thermal, skin/Gradle
parity, MockGrid benchmarks, merges, 77546ffc map-item
i18n (already s1715), and 0abc81d8 Build Studio task-item
type labels (contents row + icon a11y use localized
assetTypeLabel; script reads Script, not LSL Script) —
queued, not duplicated here.

Landed the c878 stage (Android f15871cd): in mouselook
HIDE_HEAD_ONLY mode only head-region self attachment hover
labels / script-error badges hide; chest/hand self labels
stay, other avatars' labels always stay, HIDE_ALL still
hides every self label, head-only takes precedence.
SelfAttachmentLabelVisibilityPolicy appended to
WorldBillboardLabelSystem.swift (14 head IDs verbatim
Android HEAD_REGION_IDS) + XCTest. iOS parameters: touch
mouselook, single window, safe areas; caller wiring in the
projected hover-label/script-error-badge pass still owed
(isMouselook + self-visibility mode inputs). No strings.
UNVERIFIED-ON-APPLE (no Xcode).
