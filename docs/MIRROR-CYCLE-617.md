# Mirror cycle 617 (iOS) — origin audit + G-616-1 subset

UNVERIFIED-ON-APPLE (no Xcode on this VM; CI/Appetize verdict owed).

## Origin range 0dd62dbd..646982e5 (audited, no defect)

One commit (646982e5, session s1305): Social test-compile fix —
`MinimapMarker` test call reordered to declaration order with
`altitudeMark: .none` (a real `MinimapAltitudeMark` case) and
`isLeader: false` (correct for a non-party marker; optional
`bearingDegrees`/`pingType` default nil), `RadarActionKind`
qualification on `isEnabled`, and `ResidentProfile.groupNames`
computed as `groups.map(\.name)` — exactly what
SocialSuiteTests asserts beside the identical
`groups.map(\.name)` line, so no `sharedGroups` confusion.
Trivial/test-only; no behavioural overclaim beyond its own
UNVERIFIED label. Nothing to fix in-range.

## G-616-1: @ObservationIgnored audit (bounded subset)

Code search was rate-limited, so the subset was enumerated
from the recursive tree at 646982e5 (467 Linkpoint Swift
files) by filename class, outside the seven domain stores
audited in cycle 616: 20 Store/Settings/ViewModel + 35
Model/Controller/Manager/Engine/Adapter/Coordinator + 56
View/Screen/Panel/Sheet/Bridge/HUD + 6
Session/Live/Runtime/State/Cache/Catalog = 117 files.
Eleven carry @ObservationIgnored properties. All are
callbacks, private internals, `let` dependencies, weak
back-references, tasks/timers, or per-tick state whose
tracking would invalidate per frame — except two
low-frequency UI-state vars, now tracked:

- `ClientAoStore.account` (`private(set)`, was ignored):
  identity of the profile the AO sheet shows; changes only
  on login and `setAccount` already guards equality. A
  reader of `account` alone went stale across an account
  switch whose loaded profile matched. Observation
  regression test added (change invalidates, same-account
  call does not).
- `WorldViewportHostController.isSnapshotPreviewPresented`
  (`private(set)`, was ignored): presentation state feeding
  computed `isBlockingOverlayOpen`. Today's readers are
  imperative (focus-controller updates in the setter), which
  masked it; a body reader of either would not invalidate
  on sheet present/dismiss. Writes equality-suppressed in
  `setSnapshotPreviewPresented`/`detach`; focus logic
  unchanged and still unconditional.

Left ignored with reason (checked, not just classified):
`ClientAoSessionAdapter.lastLocomotion` (per-tick write;
sheet reads tracked `runtime`/`isConnected`/`lastError`),
`NavigationCoordinator.isForegroundActive`/`autoPilotEngine`
(lifecycle gate / engine; tracked `autoPilotState` mirrors
it), `WorldViewportHostController.engine`/`focusController`
(transitions ride tracked `lifecycleState`/`initErrorMessage`;
body reads them only under the lifecycle switch),
`AppUpdateController.autoCheckDone`,
`SessionModalCoordinator.dismissingModal`,
`GyroCameraController.onGyroDelta` (callback),
`NotificationPresentationCoordinator` queues (public
presentation state is tracked), `ParcelAudioPlayerController`
player/observers, `WearablesController.transport`/
`cofCoordinator`, `LocalContactsStore` defaults/key
(`contacts` tracked), `ClientAoStore` file store/manager.

Non-@Observable plain stores in the subset
(`TeleportHistoryStore`, `WorldMapTileStore`, struct/file
stores) were read but not migrated: history/tile state is
consumed imperatively or re-derived on tracked teleport/
location changes; migrating them is a separate chunk, not
an ignored-property fix.

Remaining: files outside these filename classes were not
audited — G-617-1. CI/Appetize + SwiftFormat verdict on this
landing — G-617-2.
