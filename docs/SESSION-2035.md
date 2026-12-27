# Session 2035 (iOS) - quick-prefs slider formatters use active locale

Android eaa345cd routed Quick-Prefs catalog slider formatters through
LocaleFormatters with the active UI locale: multiplier/decimal for
mesh LOD, grouped integers for draw distance, complexity, drawn
objects, physics percent and kbps; editable bound-number fields stay
Locale.US so typed values remain parseable.

iOS translation (QuickPrefsMath in QuickPrefsViews.swift; the drawer
already reads the SwiftUI Environment locale):

- groupedInteger / multiplierLabel / multiplierRangeLabel /
  percentLabel formatters taking an explicit Locale, mirroring
  Android formatInteger / formatMultiplier / formatDecimal semantics
  and its sliderFormattersUseSuppliedLocale vectors (US vs German
  decimal comma and grouping).
- drawDistanceLabel / complexityLabel gain a locale parameter
  (default .current, existing one-argument callers unchanged) plus
  range-label companions for host adoption.
- Call sites pass the Environment locale: gyro sensitivity
  multiplier, HUD scale and edge-padding percents, draw distance,
  max avatar complexity.
- Editable hover-height entry stays en_US_POSIX (formatHoverInput),
  matching Android's editable-field rule; the hover display label
  keeps its V8 Locale.US spec.

Non-finite slider values degrade to zero in the new formatters.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
