# Mirror cycle 911 (iOS) - c910 Pose Stand sheet
# reconcile stage landed

Apple 5cd65588..336bc669 ahead2/behind0 verified
live: s1754 Pose Stand catalog xcstrings x11 +
typed keys, s1755 sheet reconciliation (preset
bridge, labels, prefs) -- genuine iOS-origin
contract, verified-already, not duplicated. The
c910 arbitration/dispatch types were still absent
at head (grep 0), so that stage lands here:
PoseStandSheetOwner910 / PoseStandSheetReconcile910
/ PoseStandDispatcher910 appended to
PoseRiggedUnifyPolicy.swift, 8 XCTest appended.
Single sheet owner replace-never-stack, both
surfaces route through PoseStandController only,
dismissal never deactivates, 44 pt floor, effects
order AO-pause > animations > AO-restore > preview
> persist, dispatcher drops stale/duplicate,
background defer + coalesce-latest, flush-once
foreground (touch, single-window, safe-area,
strict-lifecycle iOS parameters; no new strings).

Android c5f13fdb..ce026693 ahead23/behind0: GLES
ES 3.0 UBO static-instancing renderer-internal
work + WorldInputHandlerEffects extraction. No
bounded iOS contract (Filament/Metal shell; not
faked). Android head had already moved to
c2cd80c3 at leg start.

Catch-up: mount dispatcher in PoseStandSheetView
(scenePhase flush, caller-monotonic sequence,
effects -> session/AO/preview/store), repoint
legacy ClientAo sheet, Shape Studio auto-stand,
GridCapabilityProfile session wiring, on-device.
UNVERIFIED-ON-APPLE (no Xcode; disk below floor).
