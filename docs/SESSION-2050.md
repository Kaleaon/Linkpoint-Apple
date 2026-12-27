# Session 2050 (iOS): feedback card chrome resolver

Android f369bfd3 introduced FeedbackCardChrome.kt, one
shared resolver for state blocks, inline status banners
and notification cards; iOS had no equivalent (search
feedbackCard: 0), so each surface improvised its own
border / icon-box / header tokens.

Landed: FeedbackCardChromePolicy in Theme.swift.
Brutalist: opaque control-width (1 pt, 2 pt high
contrast) card and icon-box borders calibrated to the
chrome floor (3.0 / 4.5 HC) against container, extra
backgrounds, card-contrast and panel surfaces (with
Android's extras-only recalibration when the combined
pass misses an extra), opaque flat icon-box fill from
surfaceContainerLowest, icon tint at the text floor
(4.5 / 7.0 HC), transparent accent falling back to
outlineVariant, inactive cards bordering in
outlineVariant, monospace letter-spaced headers
uppercased only when the look uppercases labels
(explicit locale). Non-Brutalist: 0.14-alpha accent
icon-box fill, no icon-box border, accent icon tint,
unmodified titles, and Android's border gate (drawn
unless required and the look carries none) with caller
colour/alpha/width honoured, width floored at the
control width, calibration under high contrast or a
translucent stroke. LinkpointRGB is opaque, so alpha
rides beside each colour.

Host adoption (state block, status banner,
notification card surfaces) is owed. Mac seam owed at
the gate, staged-only. UNVERIFIED-ON-APPLE (no Xcode
on this host).
