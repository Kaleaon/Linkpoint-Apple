# Session 1547 — SwiftPM visibility: bannerRole + radar rounding

CI at 8190bf9e (c764) / 95f17191 (s1546): Lint workflows SUCCESS
both; Swift Lint FAILURE pre-existing (SwiftFormat); Appetize
FAILURE. The simulator job now fails in "Run SwiftPM unit tests
(LinkpointCore)" — the s1545/s1546 Swift compile fixes held and
the failure moved to LinkpointCore compilation, with exactly
8 unique errors from 2 root causes, both SwiftPM-exclude
visibility:

1. `GridSearchView.swift:907` — `feedbackTone.bannerRole`:
   the `EventReminderFeedbackTone.bannerRole` extension lived
   in CalendarEventComposerView.swift (SwiftPM-excluded) while
   GridSearchView.swift is included (s1546 moved the banner
   there). Extension moved verbatim to AccessibleControls.swift
   (included, defines AccessibleStatusBannerRole) and removed
   from the composer (no duplicate in the app target).
2. `Minimap.swift` x5 — `RadarAccessibility` not in scope:
   c764 wired the included Minimap.swift to helpers on
   RadarAccessibility in MapRadarLogoAccessibility.swift
   (SwiftPM-excluded). The pure helpers now live as
   `RadarDistanceRounding` in Minimap.swift; RadarAccessibility
   delegates, one implementation, same semantics (negative /
   non-finite unknown, 0 stays, huge saturates, NaN nil).
   The c764 XCTest assertions retarget to the visible helper,
   plus a bannerRole mapping test.

Still red, unchanged: linkpoint-base XCFramework
Kotlin/Native (ViewerSession conflicting declarations,
valuesSnapshot/putIfAbsent/complete unresolved) on
iosArm64/macosArm64/xrosSimulatorArm64 — base pin/patch-stack
chunk. UNVERIFIED-ON-APPLE (Linux sandbox; CI is the proof).
