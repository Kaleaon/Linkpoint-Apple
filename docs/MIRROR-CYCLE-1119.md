# Mirror cycle 1119 (iOS) - HUD chip background

Android head a31a74ae unchanged since s2028 took
2a687b26 (HC disabled alpha) from the newest range;
Apple head d1ba8c5f. Taken: Android 086d66bb, the
disabled HUD chip fallback pin, with its routing
hudChipBackgroundColor / hudChipUsesShaderBackdrop
(ThemedHudChipResolvers.kt).

Landed ThemedHudChipBackgroundPolicy in Theme.swift:
shader-backdrop chips (frosted inactive with glass
outside a frosted host, Frutiger Aero, Mac Aqua
active) transparent; otherwise disabled chips take
the calibrated opaque hudDisabledContainer colour
(forced alpha 1, never the old 0.38 fade of the
enabled inactive fallback); enabled active / CAP /
inactive arms at hudChipInactiveAlpha (sanitised).
XCTest covers shader, glass-off and frosted-host
disabled fallbacks, and enabled arms.

Owed: hudDisabledContainer producer (calibrated
token derivation) + HUD chip host wiring feeding
look/scheme colours, frosted host + liquid-glass
envelope producer, IM search skeleton/timeout seam
(9d37cbb7), wearable/icon-registry/banner/settings
queued, compact hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
