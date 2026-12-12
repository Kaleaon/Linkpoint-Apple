# MIRROR-CYCLE-464 — iOS leg

Android PR #118 feature
2c0aea4cd85c9b740b06e7dcfaaa337c1ebf2e4c (read exactly via
PAT gh.py GH_LIMIT=1000000, STATUS 200; group-dialog tail
read at the feature sha): ViewerHost.kt +29,
GridSearchScreen.kt +121/-38, ProfileIntegrationTest.kt +15,
ViewerSession.kt +37, SplashGestureSearchParcelTest.kt +60.
Cycle 433 credited (ParcelInfo/EventInfo/JoinGroup wire IDs,
8s inspector waits, directory coords, inspector label in
MapSearchTeleportPolicy), not duplicated. Local parent tree
5e13085a == remote head 992d7549 tree before landing.
Disk 66 GB. No Xcode: UNVERIFIED-ON-APPLE.

## Landed (iOS translation, never macOS copy)

- `SearchActionsPolicy.swift` (new, pure): teleportToParcel
  decision in Android order (RLVa location gate -> 8s
  ParcelInfo resolve -> handle/sim-name/unavailable, notices
  verbatim, label "<name|sim> (x, y, z)"); host-scope launch
  survival contract (dialog close must not cancel; zero
  handle never launched; "Map Destination" default);
  place/event dialog teleport routing; awaitGroupProfile
  alias note; group-modal alignment (subtitle without
  roleCount, insignia 56 + "<group> insignia", member-title
  line with — fallback, roles line, CHARTER heading +
  fallback, fee banner gate/text/tint, Founder Profile gate
  + "Founder" fallback, "Join Group (L$fee)" /
  "Confirm Join (L$fee)", Activate Tag / Group Chat /
  Invite Only labels + status messages, 48pt actions with
  40 forbidden, 360 scroll max); Android test tags verbatim.
- `SearchActionsViews.swift` (new, SwiftPM-excluded like
  ShoppingSheetsViews): GridSearchGroupModalView sheet
  (insignia/role header card, CHARTER, fee banner, wrapping
  action row, Android tags, semantic colours, 48pt) and
  SearchResultActionButton (48pt). Callback-driven contract
  — see gaps.
- `SearchActionsPolicyTests.swift`: 6 XCTest (RLVa-first
  ordering, routing/labels, parcel/event wire goldens via
  cycle-433 coords, modal copy, fee/founder gates, layout/
  tags). pbxproj IDs A1B2C3D4E5F603E6–EB.
- Verification: python vectors PASS (decision ordering,
  labels, subtitle, parcel/event local coords);
  swift_balance ([],0) x3. No Xcode/Appetize run by this leg.

## Gaps / catch-up

- G-464-1: no iOS GridSearchScreen surface and no base
  requestParcelInfo/requestEventInfo/requestGroupProfile-
  Async/joinGroup/activateGroup/startGroupSession/knownName/
  insignia-texture verbs (U-67) — policy + modal are
  contracts awaiting session wiring; no teleport/join is
  performed or faked here. Founder nil = NULL_UUID.
- G-464-2: Appetize main run 48889675209 (head 9efe1f2b)
  FAILURE in SwiftPM tests is coordinator/Apple-loop
  diagnosis, not raced by this leg; verdict on this landing
  still owed.

Landed: remote 576b78a76003c9445654233cab8ec5d930c169ea
(parent 992d7549, tree 09479f08 verified equal to local,
6 files +770/-0), PATCH ref 200, fresh commit readback
verified.
