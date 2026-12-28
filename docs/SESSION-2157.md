# Session 2157 (iOS)

c1209 iOS leg complete catch-up/blocked
(head bfc70b92 confirmed, then
RemoteDisconnected on the CI read);
verified live head bfc70b92 unchanged,
not duplicated. CI bfc70b92: Lint,
Appetize, and Swift Lint & Format all
completed/failure (standing class).
Android 45cc2733..6e11dda5 ahead99:
Stitch merge wave; no new iOS contract
folded.

Bevel per-field twenty-sixth adoption:
the avatar render exceptions search well
in AvatarRenderExceptionsSheetView
(avatar_render_exceptions_search_field).
Unlike the twenty-five raw-TextField
wells before it (s2138-s2152,
c1201-c1207), this field is the shared
AccessibleLabeledTextField component --
a caption label above the control -- so
applying the host at the call site would
overlay label and field together,
against the host's per-field-not-form
rule. Instead the component gains an
opt-in: bevelEnabled /
bevelIsRectangular / bevelCornerSmallPt
init parameters (nil corner by default,
so every existing call site keeps the
plain well unchanged) and applies
textFieldWellBevelHost (sunken, rimless,
enabled forwarded -- the field is never
disabled) on the field control itself,
inside the min-height frame, label
outside the overlay. The call site
forwards the pack cornerSmall (floored
at 8 pt by the policy, 0 when the pack
geometry is rectangular); the
linkpointTheme environment value was
already present in the sheet. The s2063
gate is skeuomorph-keyed and that pack
is not in LayoutPacks.all yet (G-544-1),
so the host is nil on shipped packs
today and the existing chrome is
unchanged; the overlay is decorative
and hit-test-transparent, so entry,
filtering, and the touch target are
untouched. iOS parameters: touch
single-window sheet, safe-area layout
unchanged. The opt-in is reusable for
the remaining labeled-field wells, one
call site per slice.

XCTest x2 pins the fractional
above-floor (29.5 passthrough) and
below-floor (0.25 -> 8) corner arms and
the enabled state resolving a rimless
sunken light plan at corner 28.

Census: 0 AccessibleStatusBanner call
sites remain (0 in the changed files;
bevel host refs 0 -> 1 in
AccessibleControls.swift, first opt-in
call site in QuickPrefsViews.swift).
UNVERIFIED-ON-APPLE (no Xcode here;
replica + balance checks only). Next:
CI of this head, Android delta, bevel
per-field next field, picker
profile/estate, tonal call sites,
on-device.
