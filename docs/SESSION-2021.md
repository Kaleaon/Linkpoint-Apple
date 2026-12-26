# Session 2021 — shell tab badge calibrated fill

CI 5af085db pending x3; 82881a24 cancelled x3 (superseded).
Android 3981a3f8..7325fffa ahead 62 genuine. Taken:
4f9d9589 "Keep unread badge fill equal to calibrated
contrast color" — ShellTabBadge renders
ThemedSurface(role: BADGE, applySurfaceTreatment: false,
tonal/shadow elevation 0) so the functional count shows
the resolveShellTabBadgeColors pair, not decorative
glass/card gloss (Robolectric: frutiger_aero + glass on,
interior pixels equal the calibrated opaque color).

iOS audit at 5af085db: badge text existed
(ChatUnreadCounts485.badgeText, cap 99+), no ShellTabBadge
or badge-fill/surface policy (code search empty).

Landed ShellTabBadgeSurfacePolicy in
Linkpoint/ChatLinkUnreadPolicy.swift: verdict(count:
microSpacingPt:glassEffectsEnabled:
decorativeSurfaceTreatment:) — visible iff badge text,
fillAlpha 1, no surface treatment, tonal/shadow 0,
16x16 pt minimum, horizontal padding = host microSpacing
token (garbage sanitises to 0), vertical padding 1 pt.
Glass/decorative inputs are accepted and deliberately
cannot change the verdict. XCTest pins the glossy setup,
glass invariance, hide/cap, and sanitisation.

Owed: SwiftUI tab host consuming the verdict with the
calibrated pair, chat-bar/estate/material hosts,
transcript compact-header host, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
