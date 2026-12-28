# Mirror cycle 1195 (iOS)

Planner replacement-link wiring: `InventoryLinkScanner
.resolveReplacementDescription` now routes through
`WearableLayerOrderPlanner.resolveLinkDescription` (landed
c1194, wired into `savedOutfitLinks` s2137), so replacement
links share the planner's stackable-slot / valid-token /
fallback contract with outfit saves instead of a second
ad-hoc codec check. Semantics preserved exactly: a valid
stackable `@<type_code><layer_index>` token on the existing
link is preserved trimmed; invalid, non-token, and
non-stackable (body-part/Physics) descriptions fall back to
the replacement target's description; no desired plan
overrides the existing token on this path.

Android delta since a387127b (894a2cef): captions-mixer
ThemedInline parity with Apple s2134 (already present iOS),
spotless/CI, map tile badge declutter at large font scale
(no iOS tile-badge surface folded this cycle).

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only). Next: planner reconcileWithCof /
planReplacement worn-order call sites, bevel per-field,
picker profile/estate, tonal call sites, on-device.
