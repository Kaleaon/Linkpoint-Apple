# Session 1956 (iOS) - wave43 remainder: metro caller border, entity button text layout

Android unchanged at `a58795fc`; CI on `8cb19c54`/`fc4ba507`
all completed/failure standing. Took the two wave43
(`a9360ba4`) arms queued by s1955/c1065.

Metro caller border (`ThemedControlStateTokens.kt`
`resolveThemedSurfacePolicy`): backdrop `callerBorder` is now
`if (effectiveBorder != null) style.border else null` -
presence follows the effective caller border, value is the
policy-resolved style border. iOS audit: no `callerBorder`
seam. Landed `ThemedSurfaceCallerBorderPolicy` in
`Theme.swift` (generic over the border type). Flagged:
effective-present/style-nil loses caller presence downstream,
Android behaviour preserved.

Entity button text layout (`AccessibleControls.kt`
`ThemedEntityActionButton`): label `TextLayoutResult`
captured via `onTextLayout`, remembered per `actionLabel`,
exposed as `GetTextLayoutResult` on the merged semantics
only once captured; inner label semantics cleared, one line,
ellipsis. iOS audit: no entity-action-button seam. Landed
`EntityActionButtonTextLayoutPolicy` in
`AccessibleControls.swift`: merged element speaks the
entity-scoped label, inner label hidden, one line tail
truncation, layout exposed only when captured for the
current label (VoiceOver has no layout-result action; the
shape is the contract).

Owed: host call sites (themed surface backdrop, entity
action button), chat wireframe/Pip-Boy exact-token border,
stargate strip exact 10, HUD preview merged, panel-width /
phototools host, mixer host, on-device.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
