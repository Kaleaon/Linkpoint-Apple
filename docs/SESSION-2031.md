# Session 2031 - Floater drag elevation by shadow policy

CI d04e8ff4 Lint failure, Appetize/Swift queued;
72ff4533 Lint failure, rest cancelled (standing
class). Android a617f5e4..281b38a4 ahead 125
genuine; took 6d832dfa (suppress floater drag
elevation for bevel and flat shadow policies).
iOS dragElevation code search: 0 hits.

Android contract, verbatim: dragElevationDelta is
6 dp only for ShadowPolicy.ELEVATED, 0 for
BEVEL/NONE (ThemedControlStateTokens), and
resolveFloaterEffectiveElevation adds the delta
while dragging only when ELEVATED
(FloaterWindowFrame) - a stale positive delta
cannot lift a bevel/flat floater.

Landed FloaterDragElevationPolicy in
SemanticLookPrimitivesPolicy.swift: delta by
policy and by layout key, effective elevation
(base + delta only dragging+elevated, non-finite
sanitised, negative delta floored at base).
Also corrected the canonical shadow-policy table:
pipboy is NONE in current Android
GeneratedCanonicalLayoutPacks (iOS table dated
from cycle 919 had it elevated by default);
bevel win95/winamp, none
pipboy/brutalist/lcars/metro.

4 XCTest with Android numbers (base 8/delta 6
bevel+none stay 8, winamp 0, m3_expressive 6).

Owed: floater host consuming the policy (drag
state + shadow render), Groups nav 08bbf96e,
wearable tint, RLVa clamping, self-update
cancellable, liquid-glass tint/envelope producer,
IM sheet host/l10n, hudDisabledContainer
producer, on-device. UNVERIFIED-ON-APPLE.
