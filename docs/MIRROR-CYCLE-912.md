# Mirror cycle 912 (iOS) -- legacy Pose sheet owner arbitration

Apple ec175068..97c75452 (c911 reconcile + s1756 Pose
dispatcher mount) and s1757 d1f49cf6 (Shape Studio
auto-stand caller) are iOS-origin, verified-already,
not duplicated. Android ae9a0f94..54c6f8e3 ahead41 is
Stitch UI/renderer churn (incl. aa1240dd..54c6f8e3
WorldScreen extraction refactor per s1757); no bounded
iOS contract taken from it, none faked.

Owed piece taken: c910 mountPlan arbitration had no
caller. PoseStandSheetArbitration912 (pure, in
PoseRiggedUnifyPolicy.swift) is the single owner
record; ClientAoSessionAdapter holds it (outlives
either sheet) and exposes claim/release;
AvatarHealthSheetView claims .legacyClientAoPreset and
PoseStandSheetView claims .poseStand on appear, each
releases on disappear. Claim replaces, never stacks
(single-window iOS); a stale release from a replaced
sheet never clears the new owner; dismissal never
deactivates an active stand. No new strings.

4 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
Catch-up: local-preview surface, GridCapabilityProfile
session wiring/separator/limits/SLua, typed
core-failure mappers, on-device.
