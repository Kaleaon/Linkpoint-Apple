# Mirror cycle 141 — minimap range rings + camera wedge (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the minimap range-rings +
camera-wedge slice named fourth (slice 4). Slice 1 (O7-a) was
mirrored in cycle 138, slice 2 (chat modernisation) in cycle
139, slice 3 (inventory favourites + filter tabs) in cycle 140;
the remaining three slices (adaptive quality, font scaling, O4
panels) queue for later cycles, not folded in.
Full iOS disposition in `docs/MINIMAP-RANGE-RINGS-IOS.md`.

## What landed (code commit)

- `Linkpoint/Minimap.swift` — the pure-Swift mirror of the
  slice's logic, verbatim: `MinimapRangeRing` +
  `minimapRangeRings` (Whisper 10 / Chat 20 / Shout 96),
  `MinimapGeometry.rangeRingRadiusPx`,
  `MinimapGeometry.visibleRangeRings`,
  `MinimapGeometry.cameraBearingDegrees`,
  `MinimapGeometry.bearingPoint`,
  `MinimapGeometry.cameraWedgePoints` (±30°), and
  `MinimapSnapshot.cameraYawRadians: Float? = nil` (the wedge
  feed, nil until a verified heading source lands).
- `Linkpoint/MinimapView.swift` — `@State showRangeRings =
  true` + a "Range rings" Toggle, `rangeRings(size:)` (white
  110/255-alpha circles + labels, under the bearing line and
  markers), `cameraWedge(yawRadians:size:)` (yellow
  70/255-alpha triangle, radius centre × 0.55, only when a yaw
  exists), and the rings state + camera bearing in the canvas
  VoiceOver summary.
- `README.md` — Mirror status, cycle 141 entry.
- `docs/MINIMAP-RANGE-RINGS-IOS.md` (new) — parity spec with
  pc file:line pins and the iOS translations (D141.1–D141.5),
  including the open 96-vs-100 Shout question.

No `SessionBridge.swift` change (the snapshot field defaults
nil; the bridge sets nothing) and no pbxproj change (no new
Swift file — the slice lives inside the existing minimap
files).

## Vectors

- R50i targeted tree-mode: 34/0/0 (`run_r50_ios_pr141` +
  `run_r50_ios_tree`).
- R50i record-tree `--landed`: 11/0/0 (5 remote blobs + 6 chain
  checks) — run by the leg against the follow-up tree created by
  the API before the ref PATCH (vectors.py run_r50_ios_landed,
  constants filled in vectors.py).
- Kept R49i `--landed` still passes 13/0/0 (cycle-140 leg);
  R49iL is superseded in vectors.py by R50iL because cycle 141
  changed one of its pinned files (README.md) — the cycle-140
  landed state stands from that leg's 13/0/0 run.

## Pushes

Code commit: local `0854245` → remote `912ba101`
Record commit: local `3c5149b` → remote `3dd861b5`
Follow-up commit: local TBD → remote TBD

Chain: code `912ba101` (tree `64e25557`, parent `b88afbf9`)
→ record `3dd861b5` (tree `e368cc7c`) → follow-up TBD
(tree TBD).

## Still open

- Apple proof pending: no Xcode compile (module name,
  `MinimapGeometry` extension, `MinimapSnapshot`
  memberwise-init default, `ForEach` over
  `visibleRangeRings`); no live session attach; no
  Simulator/device minimap run.
- The wedge feed (D141.3): wiring `cameraYawRadians` once a
  verified heading source exists (same claim item as ROTATE).
- The 96-vs-100 Shout question (D141.1): Firestorm-source
  confirmation owed; fix on all five together if 100 is right.
- The remaining three `be19cf5b` bundle slices (adaptive
  quality, font scaling, O4 panels) queue for later cycles.
