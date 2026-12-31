# Mirror cycle 1234 - bevel per-field adoption at grid-search filter min-area well

Eighty-ninth per-field adoption of the s2066
text-field bevel host, sixty-fifth and
sixty-sixth call sites of the s2157
AccessibleLabeledTextField bevel opt-in (the
same logical field appears in both the iOS and
non-iOS branches of priceAndAreaFields, so both
take the opt-in together).

Apple head f0a1a1a8 (session 2195, 88th,
grid-search filter max-price; cb5b8a70..f0a1a1a8
ahead 1, so the 88th was already in and not
duplicated) verified live; CI f0a1a1a8 Lint
workflows, Swift Lint and Appetize all
completed failure at probe. Android
87271e6f..f65f6662 ahead 2 (df9290be
WayfindingHaptics test fix, f65f6662
AppearanceVisualParamSlider extraction), no
new iOS contract folded.

The filter min-area well takes bevelEnabled
true (no disabled gate on the field),
rectangular from pack cornerSmall == 0, and
the pack cornerSmall floored at 8pt or 0
rectangular; theme environment already on
GridSearchFilterSheet from s2195. Host on the
field control, caption outside; s2063 gate
keeps non-skeuomorph packs unchanged (host nil
on shipped packs, G-544-1). Label, prompt,
binding, identifier and keyboard type
untouched. GridSearchView labeled fields now
complete (4/4 call sites adopted).

XCTest x2 pins the fractional above-floor
(149.25 passthrough) and below-floor
(1.75 -> 8) corner arms and the enabled state
resolving a rimless sunken dark plan at
corner 148.

Census: opt-in call sites in file 2 -> 4
(64 -> 66 overall, one logical field);
unadopted in file: none.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, Android delta since
f65f6662, bevel next census field (fresh
census, GridSearchView complete), tonal,
on-device.
Mac seam owed at gate: bevel fields x89 + prior
queued seams, staged-only.
