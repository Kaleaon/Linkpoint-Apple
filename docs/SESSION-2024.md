# Session 2024 - Rule-rail compact tab separation floor

CI a43400f2 pending x3; 4ac98e2c all cancelled.
Android 481255af..0833079a ahead 8: phone-layout
harness hardening, LocalGrid stale-autosave guard
(9bf344d1, host lifecycle - no iOS LocalGrid host),
roleplay reset publication order (6bcf3032, no iOS
roleplayPersonas seam). Taken from the queued
genuine list: 94e72894 rule-rail compact tab floor.

Android measured the active compact bottom tab
only 2.0 dp below the DOUBLE_EDITORIAL divider
bottom against a >=3.5 dp contract; the compact
nav bar top padding was the pack microSpacing
(2 dp for rule_rail). The fix floors that top
padding at 4 dp in RuleAndRailShell only; packs
with larger microSpacing are unchanged.

iOS audit at a43400f2: rule_rail falls through to
DefaultTabShellView, whose dock items already pad
4 pt vertically, but there is no double-rule host
and no compact-tab top-padding policy
(compactTabTopPadding search 0). Landed
DensityTokenPolicy.ruleRailCompactTabTopPaddingPt:
raw form max(sanitised microSpacing, 4) with
garbage resolving to the 4 pt floor; keyed form
resolves rule_rail tokens (micro 2 -> 4, also
under compact-density forcing) and returns nil
for every other pack and unknown/nil/blank keys,
since the Android floor is shell-specific, not a
generic compact-nav rule. XCTest pins 2->4,
larger micro unchanged, other-pack nil, garbage.

Owed: rule-rail double-rule + compact tab host
consuming the policy, cyberpunk detent 925256cc,
emoji focus 8cd59a2a, estate/inventory/HUD/SLURL
queued genuine, compact indicator host,
segmented/tab/card-stack/transcript/chat-bar/
estate/material hosts, HC dd454bb8, HUD RTL,
on-device. UNVERIFIED-ON-APPLE (no Xcode here).
