# Session 1960 (iOS)

CI 48b65f3b: Lint + Swift Lint completed/failure (standing),
Appetize in progress; ab3ba5ce all completed/failure.
Android unchanged at ae1678ac.

Taken: the ae1678ac remainder's metadata arm. Android routed
the AR sheet metric pill through `metadataLineHeight(...)`
(Theme.kt), backed by `clampMetadataFontSize` /
`clampMetadataLineHeight` (LayoutPacks.kt): a pack
`minMetadataDp` floor (terminal 12, others 0) raises small
metadata type and scales its line height by the same ratio
so monospaced lines do not clip. iOS audit at 48b65f3b:
`LayoutPack.minMetadataDp` already mirrored in
LayoutModel.swift, but no clamp seam anywhere (search
metadataLineHeight / clampMetadata: 0).

Landed: MetadataTypographyFloorPolicy in UiFontScale.swift
-- clampedFontSizePt + clampedLineHeightPt as a pair (host
resolves both or neither, Dynamic Type on top). Android
asymmetries preserved and flagged in-code: non-positive
font raised to floor while its line height stays unscaled;
negative line height scales proportionally. Non-finite
inputs unchanged (iOS addition, never NaN out).

Owed: AR metric-pill / metadata host call sites applying
the pair; ae1678ac remainder (currentEffectiveFontScale
1.35 large-type floor, exact-token borderStroke
enforceContrast=false); stargate strip host; other-files
id-derived identifiers; on-device.

UNVERIFIED-ON-APPLE (no Xcode here).
