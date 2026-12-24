# Session 1860 (iOS): hop itinerary controller slice 2 — teleport dispatch

CI a7e58c0e Lint completed/failure (standing class), Swift Lint and
Appetize queued; fd80d940 all cancelled. Android
91f8fce7..605e4b19 ahead 247 (Stitch train), no bounded iOS
contract taken; landed the queued second slice of Android
`HopItineraryController` (lines 495-653 at 605e4b19) on top of the
c991 controller, in `Linkpoint/SlurlParser.swift` (no pbxproj
change).

The controller now takes the same host seams as Android, all with
no-op/blank defaults so existing call sites are unchanged:
`activeGridScopeProvider`, `normalizeGridScope` (trim by default),
`launchTeleport`, and `cancelActiveTeleport`, plus the
`lastCompletedAttemptId` dedupe field (reset on bind and on
reset, as on Android). New surface, transition-for-transition:
`teleportToNextStop` (resumes when paused first),
`teleportToStop`, `skipCurrentStop`, `deferStopAndAdvance`,
`skipAndRetryLaterCurrentStop` (cancel, then skip),
`canSkipAndRetryLater` (failed region-full/parcel-full only;
iOS carries `TeleportFailurePolicy.codeRegionFull`, parcel-full
is the Android `CODE_PARCEL_FULL` literal),
`onTeleportSessionStateChanged` (completed-only arrival marking
through the reducer, repeated non-zero attempt ids ignored,
target cleared only when the marked stop was the target),
`confirmCrossGridStopTeleport` /
`dismissCrossGridStopTeleport`, and the private dispatch:
same-grid or blank-scope stops record the active target and
launch immediately, a stop scoped to a different grid stages
`CrossGridHopStopPrompt` and launches nothing until confirmed,
scope comparison case-insensitive. State republishes through
`onStateChange` before each launch so a SwiftUI host never
renders a stale target.

Two XCTest cases (`HopItineraryControllerDispatchTests`):
paused-resume next-stop launch, cross-grid prompt/dismiss/
confirm with case-insensitive same-grid scope, skip-and-retry
cancel + defer + advance, can-skip code/phase gating, arrival
marking with attempt dedupe, and defer-with-no-next-open.

Owed: hop panel/HUD/QR/deep-link host wiring (the launch/cancel
seams are not yet bound to the live teleport store), deselect
verb+signal (base first), scene hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode here). Disk 53 GB below floor,
source-only, no downloads. Mirror out: mac hop dispatch at gate
(own window/menu parameters).
