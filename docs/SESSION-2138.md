# Session 2138 (iOS)

Waited out mirror c1196 (15a494d8, reconciledWorn)
and c1197 (20b82e95, replacementWorn); planner
worn-order call sites are now all wired. CI
20b82e95: Lint workflows failure, Swift Lint &
Format in progress, Appetize queued (standing
class). Android c7ec5ebd..20a3aae2 ahead2: voice
status subtitle ThemedInline (mirror c1197 Android
leg; no iOS statusSubtitle surface) and RuleAndRail
compact-bar book-pane clamp (Android nav shell; no
iOS RuleAndRail surface). No new iOS contract
folded.

Bevel per-field adoption, first field: the
language-picker search well
(`LanguagePickerSheet.searchBar`) takes
`textFieldWellBevelHost(enabled: true,
isRectangular: theme.layout.cornerSmall == 0,
cornerSmallPt: theme.layout.cornerSmall)` after its
translucent well background. Sunken, rimless,
enabled forwarded (the field is never disabled);
decorative hit-test-transparent overlay, so entry,
clear button, focus, VoiceOver identifiers and the
44 pt well height are untouched. The s2063 gate is
key-keyed to the skeuomorph pack, which is not in
`LayoutPacks.all` yet (catch-up G-544-1), so the
host resolves nil on every shipped pack today and
becomes live when that pack lands; XCTest x2 pins
exactly that (nil across shipped packs, sunken
rimless plan at the 8 pt floored corner for the
skeuomorph key).

Census: 0 AccessibleStatusBanner sites remain.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only). Next: CI of this head,
Android delta since 20a3aae2, bevel per-field next
field, picker profile/estate, tonal call sites,
on-device.
