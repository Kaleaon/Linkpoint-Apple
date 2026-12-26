# Mirror cycle 1112 (iOS leg)

Android range 7be14e1c..43191549 (ahead 5): b0253d7a
test-only shard fixes plus merges carry no iOS
contract; genuine contract is 43191549, pause
replay must not schedule a second OS notification
check. Apple range e6d8ce7a..0ea3f50b is Session
2017 inventory link tab defaults, iOS-origin and
already landed; CI e6d8ce7a Lint + Swift Lint
completed/failure (standing class), Appetize
queued at probe; no runs returned for 0ea3f50b.

Landed in iOS parameters only:
OsNotificationCheckGate in
NotificationsConnectionSettingsPolicy.swift —
claimCheck() true exactly once per
(permissionVersion, resumeCount) pair, replay
retains the last result instead of resetting to
the initial value, registration catch-up scene
activation ignored, genuine future resume and
permission-result version bump each form a new
pair. Host wiring (UNUserNotificationCenter
getNotificationSettings on claim, scenePhase
.active feed, authorization callback bump) remains
owed with the other hosts: bridge wiring,
estate/material call sites, outfits/terrain/
particle-chip hosts. 5 XCTest cases.

UNVERIFIED-ON-APPLE (no Xcode on this VM; balance
+ replica only).
