# Session 2030 - Liquid Glass chrome HC envelope

CI 72ff4533 pending x3; 3dd2444c Lint failure,
Appetize/Swift queued. Android 59c54e30..a617f5e4
ahead 98 genuine (Groups primary nav 08bbf96e, HC
frosted/shader floors a4ac5b2a, wearable tint
ec6e03d8, RLVa fail-closed 1fae58d2, self-update
cancellable 8041a326 among merges; draft TTL
291bec17 is CI tooling, no iOS contract).

Took a4ac5b2a: Android
resolveLiquidGlassChromeTokens collapses the Liquid
Glass chrome envelope to opaque surfaceContainerHigh
in high contrast so the five liquidGlass* tokens meet
text 7.0 / chrome 4.5; iOS had no such resolver
(LiquidGlassChrome search 0 in Theme.swift).

Landed LiquidGlassChromeContrastPolicy in Theme.swift:
floors 7.0/4.5 HC, 4.5/3.0 standard; envelope() HC =
[opaque base] only (host envelope ignored wholesale),
standard = base + host envelope in order, never empty;
resolve() ensures foreground/secondary/accent at text
floor and rim at chrome floor against the envelope,
active-pill border against opaque primaryContainer
(Android verbatim). iOS has no tint/composite-envelope
producer yet, so the host passes its envelope in.
5 XCTest incl. hostile white+black host envelope in HC
still meeting floors on the collapsed base.

Owed: liquid-glass tint/envelope producer + chrome
host wiring, Groups primary nav 08bbf96e, wearable
tint, RLVa clamping, self-update cancellable, IM sheet
host/l10n, hudDisabledContainer producer, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
