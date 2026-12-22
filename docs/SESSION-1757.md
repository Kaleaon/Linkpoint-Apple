# Session 1757 - Shape Studio Auto-Stand caller

Apple head unchanged 97c75452 (s1756 dispatcher
mount); CI Lint completed/failure (standing class),
Swift Lint/Appetize pending. Android aa1240dd..
54c6f8e3 ahead1 is a WorldScreen extraction refactor
only, no iOS contract.

Landed the s1756 catch-up: Shape Studio never
consumed the persisted pose_stand_auto_stand
preference. Android BodyShapeStudio DisposableEffect
calls host.onBodyShapeStudioOpened/Closed (read live
@54c6f8e3); iOS ShapeStudioSheet only had a manual
toggle plus started-in-studio cleanup.
ClientAoSessionAdapter now owns
onBodyShapeStudioOpened/Closed(profile:) routing the
controller transitions through the s1756 dispatcher
(stopAll pulse before stance start, AO restore on
release), and the sheet calls them from
onAppear/onDisappear. ShapeStudioAutoStandMountPolicy
guards the mount: Auto-Stand on, controller and
runtime both inactive (never stacks on a legacy
unmapped-preset stand), connected (fails closed
offline like startPoseStand), mapped preset present;
release only for auto-activated stands, so a manual
stand predating the studio survives closing it and
the sheet's manual cleanup still runs after.
Exhaustive 32-mask policy tests plus controller
lifecycle tests.

Still owed: local-preview surface, GridCapability
session wiring, legacy sheet owner arbitration at
presentation, typed core-failure mappers, on-device.

UNVERIFIED-ON-APPLE (no Xcode here).
