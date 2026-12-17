# Mirror cycle 718 - iOS leg (origin)

Apple bfa5a846..9296a0a8 is s1459 LoginDestinationStore and
s1460 AccessibleControlsDefaults trap hardening: iOS-origin
shell work, nothing to re-mirror into iOS. This leg lands the
two staged iOS policies that were waiting behind session
locks, in existing reachable files (no new pbxproj entries,
no reachability-ratchet change):

- Cycle 716 ColorGradingDirtyKeyPolicy (Android fba6c521 /
  PR #1581): exact ColorGrading build key, quality/gamut
  excluded from grading-input changes, ULTRA LUT promotion
  after a 200 ms settle window. Appended to
  CinematicLookPolicy.swift with its XCTest class. Live
  Metal renderer wiring remains catch-up with G-693-1.
- Cycle 717 BidiIsolationPolicy (Android 7f485249 /
  PR #1582): RTL detection via Locale.Language
  characterDirection, LRI/PDI and FSI/PDI isolation with
  balanced outer-isolate detection. Appended to
  ShoppingSheetsPolicy.swift and hosted in the commerce
  price/balance/remaining labels (locale parameter defaults
  to .current; LTR output byte-identical, unknown balance
  still an em dash). Destination-row wiring remains
  catch-up. formatLinden also stops trapping on Int.min
  (magnitude instead of abs; remaining label no longer
  negates), covered by the new host test.

iOS parameters throughout: Swift value types, touch
single-window shell, safe-area SwiftUI text, Filament on
Metal; no macOS parameters copied. Verified: swift_balance
via vectors.py import, replica truth tables, exact anchors,
no trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode).
