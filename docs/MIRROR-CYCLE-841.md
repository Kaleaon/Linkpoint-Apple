# Mirror cycle 841 (iOS) — quick-touch RLVa feedback

Apple fb2d1445..b7a66020 is iOS-origin: s1669 paste-failure
i18n (737d8e56), Stitch PR #449 merge (414539d4), s1670
bell/calendar labels (b7a66020) — contract out, nothing to
mirror in. Android 190ba614..e38cb9ee was not fully audited
(compare endpoint rate-limited); 190ba614 script-caution
i18n remains queued per s1670.

Landed the staged c836/c840 QuickTouch chunk (Android
bd3483db): QuickTouchRlvaFeedbackPolicy appended to
SurfaceInfoTouchPolicy.swift (iOS touch/banner/haptic
parameters; unknown/invalid RLVa max never rendered as a
fabricated 0 m, RLVa-off touch failure never blamed on
RLVa, haptic only on success, sit gates precede reach),
8 XCTest, catalog 9 keys x11 verbatim Android
strings_world.xml at e38cb9ee (%1$s -> %1$@), typed
L10n.World keys + allKeys. No quick-touch dispatch site
was wired this cycle — policy-only, disclosed; wiring
(UINotificationFeedbackGenerator only when performHaptic)
and any reachability-baseline symbol entries are owed.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance via
vectors.py import, catalog assertions, anchor counts.
CI verdict owed.

Catch-up: wire QuickTouch dispatch/banner/haptic,
script-caution 190ba614, bar-gating 256256ab, typed core
reasons 8689bc4b, upload defaults caller locale, MCP HUD,
minimap halos, on-device proof.
