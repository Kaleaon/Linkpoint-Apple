# Session 2028 - themed enabled-state HC alpha

CI 461fe9ca pending x3; 7a8a4e03 all cancelled.
Android 5439c43c..a31a74ae ahead 14 genuine
(IM search skeleton/timeout 9d37cbb7, HC disabled
alpha 2a687b26, disabled HUD chip pin 086d66bb,
SAF refcount Android-only, merges/extraction).

Taken: Android 2a687b26. themedEnabledState now
resolves LocalHighContrastEnabled when no explicit
alpha is given (0.65 HC / 0.45 standard), explicit
alpha wins, enabled never dimmed; slider alpha and
the Mac Aqua segmented-tab gel disabled arm (alpha
+ floor AA text 4.5 HC / AA chrome 3.0) wired the
same way. iOS had the s1931 token table but no
enabled-state/slider/gel entry point (search 0/0/0).

Landed ThemedEnabledStatePolicy in Theme.swift
(resolveDisabledAlpha, opacity with sanitised
explicit override, sliderAlpha,
segmentedTabGelDisabled) + XCTest with Android
numbers. Host feeds effective HC and applies
opacity without double-dimming native controls.

Owed: host wiring (switch/checkbox/radio/slider/
close/segmented), IM search skeleton/timeout seam,
hudDisabledContainer chip fallback, frosted host +
liquid-glass envelope, Filament/Metal pooled
lookup, cyberpunk detent, emoji focus,
estate/inventory/HUD/SLURL queued, compact hosts,
on-device. UNVERIFIED-ON-APPLE (no Xcode here).
