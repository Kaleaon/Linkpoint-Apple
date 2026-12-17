# Mirror cycle 715 (iOS): Z-up-safe view fog by default

Delta surveyed: Android 91aba3f4..66458bda (20 commits:
grid-selection centralisation #1572, session teardown
race #1570, RECONNECTING socket guard #1568, fog
743ed983/#1569, CI/test fixes), PC 7150e879..f4878ce1
(localisation catalog, Collada streaming, OpenAL,
jlink — desktop parameters, no iOS shell contract),
Apple 3948d0a1..28aa26da (51-commit merge sweep +
s1454/s1455). Bounded genuine slice: Android
743ed983 "Enable Z-up-safe Filament view fog by
default and restore water fog variant".

iOS residue: RenderDebugFilter.showFilamentViewFog
still defaulted false, so resolveViewFog never
enabled above water despite already enforcing the
Z-up-safe plan (height/heightFalloff 0,
fogColorFromIbl false, inScatteringSize -1, bounded
opacity/density, underwater and negligible-density
gates). hasActiveOverrides also treated fog-on as
the override, inverting the new default.

Landed: default true, hasActiveOverrides inverted
(!showFilamentViewFog), plan/resolver docs updated
(Android's stale "disabled by default" header
comment in FilamentRenderPolicy.kt not copied),
XCTest default/opt-out/underwater pins. iOS
parameters: policy only, no new entitlements, no
touch/lifecycle surface; single-window Metal view
consumes the same plan when the renderer host wires
it (G-693-1).

Not mirrored: water.mat fog-variant restore —
iOS has no .mat sources / filamat step in repo
yet; that half rides the renderer/material host
(G-715-1, with G-693-1). Grid-selection, teardown
and reconnect slices remain for later cycles.

Verification: python replica of the gate,
swift_balance via vectors.py import, exact-anchor
subs, tree/commit/compare/readback. No Xcode in
this sandbox — UNVERIFIED-ON-APPLE.

Catch-up: G-715-1 water fog material variant +
renderer consumption; G-702-1 texture/landmark/
Pencil hosts; G-693-1 renderer host; G-701-1
SellLand; burst #1546; on-device fog/VoiceOver.
