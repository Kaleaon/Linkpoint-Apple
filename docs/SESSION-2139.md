# Session 2139 (iOS)

CI 17a3bdde (s2138): Lint workflows and Swift
Lint & Format failure, Appetize in progress
(standing class). Android unchanged at 20a3aae2
since s2138; no new iOS contract folded.

Bevel per-field adoption, second field: the
grid-search well (`GridSearchView.searchBar`)
takes `textFieldWellBevelHost(enabled: true,
isRectangular: theme.layout.cornerSmall == 0,
cornerSmallPt: theme.layout.cornerSmall)` after
its quaternary well background, before the
accessibility label. Sunken, rimless, enabled
forwarded (the field is never disabled);
decorative hit-test-transparent overlay, so
entry, submit, clear/search siblings, VoiceOver
label and the minimum touch-target height are
untouched. The s2063 gate is key-keyed to the
skeuomorph pack, which is not in
`LayoutPacks.all` yet (catch-up G-544-1), so the
host resolves nil on every shipped pack today
and becomes live when that pack lands; XCTest x2
pins the corner arms s2138 did not (rectangular
geometry resolves 0 pt, cornerSmall above the
8 pt floor passes through, rim width 0, nil key
stays nil).

Census: 0 AccessibleStatusBanner sites remain.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only). Next: CI of this head,
Android delta since 20a3aae2, bevel per-field
next field, picker profile/estate, tonal call
sites, on-device.
