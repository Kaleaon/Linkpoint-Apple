# Minimap range rings + camera wedge — iOS parity spec (mirror cycle 141)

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

Slice source (read from the pc local twin `c257520`, tree
`ac5a4e02` == remote target tree):
- `app/src/main/kotlin/app/linkpoint/pc/Minimap.kt`
  (blob `0400702a`, 49,987 bytes) — the whole slice's logic
  (`MinimapRangeRing`, `MINIMAP_RANGE_RINGS`,
  `minimapRingRadiusPx`, `visibleRangeRings`,
  `cameraBearingDegrees`, `minimapBearingPoint`,
  `cameraWedgePoints`) plus the `MinimapPanel` wiring
  (`cameraYawProvider`, `showRangeRings`, the RINGS toggle
  button, the ring + wedge paint).
- `app/src/main/kotlin/app/linkpoint/pc/SelfTest.kt`
  (blob `c9952df6`, 1,263,896 bytes) — `runPass2Checks`, the
  two "Minimap rings + camera wedge" `p2` checks (:17702,
  :17706), transliterated as the R50i mirror goldens.

## What landed (code commit)

- `Linkpoint/Minimap.swift` — the pure-Swift mirror of the
  slice's logic, all verbatim from the pc (same names, same
  arithmetic, same defaults):
  - `MinimapRangeRing` (label + rangeMetres) and
    `minimapRangeRings` — Whisper 10, Chat 20, Shout 100
    (`Minimap.kt:321-327` for the list shape; Shout corrected
    96 → 100 by mirror cycle 146 — see D141.1).
  - `MinimapGeometry.rangeRingRadiusPx` — `rangeMetres *
    (canvasSize / spanMetres)` (`Minimap.kt:330-331`).
  - `MinimapGeometry.visibleRangeRings` — rings whose radius
    fits inside the edge circle, never clipped into a lie
    (`Minimap.kt:334-335`).
  - `MinimapGeometry.cameraBearingDegrees` — bearing is −yaw,
    normalised to [0, 360) (`Minimap.kt:342-345`).
  - `MinimapGeometry.bearingPoint` — north-up point at a
    bearing + radius from the centre
    (`Minimap.kt:348-351`).
  - `MinimapGeometry.cameraWedgePoints` — centre + two edge
    points at ±30° around the bearing
    (`Minimap.kt:354-359`).
  - `MinimapSnapshot.cameraYawRadians: Float? = nil` — the
    wedge's bearing, defaulting nil (D141.3).
- `Linkpoint/MinimapView.swift` — the strip wiring:
  - `@State showRangeRings = true` (the pc's panel field,
    default true) + a "Range rings" Toggle (D141.2).
  - `rangeRings(size:)` — white 110/255-alpha circles, 1 pt
    stroke, label at the top of each ring (pc `drawString`
    position, centred); drawn right after the edge circle,
    under the bearing line and the markers, like the pc.
  - `cameraWedge(yawRadians:size:)` — yellow 70/255-alpha
    triangle, radius centre × 0.55, ±30° around the camera
    bearing; drawn only when `snapshot.cameraYawRadians` is
    non-nil (D141.3).
  - The canvas VoiceOver summary names the rings state and,
    when a yaw exists, the camera bearing in degrees + the
    direction word.

## iOS translations

- **D141.1 — ranges (96 → 100, RESOLVED mirror cycle 146,
  Dec 4, 2026).** The pc's Shout ring shipped at 96 m; the
  Firestorm source says 100. Verified this leg by fetching the
  files from FirestormViewer/phoenix-firestorm @ master head
  `847bfc54c3b7d1fb7801a755e4ef5bb3b03744c3` (the same ref the
  coordinator's code-search pre-check cited — the search index
  was stale for this query; the constant lives in
  `lfsimfeaturehandler.cpp`, not in the three files the search
  returned): `indra/newview/lfsimfeaturehandler.cpp:39-41`
  constructor defaults `mSayRange(20), mShoutRange(100),
  mWhisperRange(10)`; `indra/newview/lfsimfeaturehandler.cpp:105-107`
  the SimFeatures extras override (`shout-range`, default 100);
  `indra/newview/lfsimfeaturehandler.cpp:263-265` the reset
  defaults (20 / 100 / 10); `indra/newview/lfsimfeaturehandler.h:96-98`
  the `sayRange()` / `shoutRange()` / `whisperRange()` accessors;
  `indra/newview/llnetmap.cpp:880-894` the minimap draws each
  ring from `LFSimFeatureHandler::getInstance()->shoutRange()`
  (the old hardcoded `drawRing(100.0, ...)` is commented out
  at :891). Corroboration: the official viewer
  (secondlife/viewer @ develop) defines no chat-range
  constants in `llviewerchat.cpp` / `llchatbar.cpp` — the
  range is enforced server-side and the viewer reads it from
  SimFeatures, which is exactly the Firestorm path above. The
  SL wiki's 100 m agrees. The ring is therefore 100 m in this
  shell; the other four shells fix their 96 the same way
  (coordinator owns the all-five fix). Caveat, carried
  forward: the value is sim-advertised — a region/grid may
  advertise a different `shout-range` via SimFeatures, and
  this shell's ring is a static display of the default; wiring
  a live SimFeatures feed is a later chunk, not this one.
- **D141.2 — the RINGS toggle is a SwiftUI Toggle, not a
  toggle button.** The pc's `JToggleButton("RINGS")` sits in
  its zoom row beside the zoom picker; a phone has no room
  for that row, and the Toggle is the iOS shape for an
  on/off display preference. Same default (on), same
  in-memory-only scope (the pc keeps `showRangeRings` a
  panel field, not session state; the strip keeps it
  `@State`, not persisted).
- **D141.3 — the wedge feed waits on the verified heading
  source.** The pc wires its wedge to
  `View3DPanel.camera.yaw` through `cameraYawProvider`. iOS
  has no 3D view yet (no Filament world view — the renderer
  remainder), so there is no orbit-camera yaw to wire. The
  snapshot carries `cameraYawRadians` as an optional that
  defaults nil, the bridge does not set it, and the view
  draws no wedge while it is nil — the same heading-source
  gap as ROTATE (`bodyYawRadians` exists in base but the
  compass convention is unverified). The shell never draws a
  wedge from a guessed heading. Wiring the feed is the
  follow-up once the heading source is verified.
- **D141.4 — paint becomes SwiftUI shapes, same layer order.**
  The pc paints rings then wedge inside its canvas paint,
  before the waypoint bearing line; the strip draws
  `rangeRings` then `cameraWedge` in the same ZStack slot —
  after the background + region label, before the bearing
  line, the markers, the waypoint flag and the self marker.
  Colours carry over as opacities: white 110/255, yellow
  70/255. The ring label sits at the pc's `drawString`
  point (centre + 3, centre − r + 11), centred as a SwiftUI
  `Text` — the same spot, not a re-layout.
- **D141.5 — no new file, no pbxproj change.** The slice is
  pure geometry + view wiring inside the existing
  `Minimap.swift` / `MinimapView.swift`, so no new file
  references are claimed (live max stays `...60264`).

## Vectors (R50i, `vectors.py`)

- Target: `be19cf5b` parent / tree / stats / 13 files,
  `Minimap.kt` +83/−0, blob SHAs.
- Trunk rules pinned from the fetched `Minimap.kt` blob:
  the ring list, the radius / visible / bearing / wedge
  functions, the toggle + provider + paint strings.
- Trunk goldens pinned from the fetched `SelfTest.kt`
  blob: the two "Minimap rings + camera wedge" `p2` checks
  (:17702, :17706) with their literals.
- Swift source pins in `Minimap.swift` / `MinimapView.swift`.
- Python mirrors of the geometry (`c141_*` in
  `vectors.py`): ring radius 20 m at span 128 / size 300 =
  46.875; visible rings at span 64 = Whisper + Chat, at span
  256 = all three; bearing 0 = 0°, −π/2 yaw = 90°;
  wedge(150, 90, 80) has 3 points with the east edge point
  right of centre.

## Still open

- Apple proof pending: no Xcode compile (module name,
  `MinimapGeometry` extension, `MinimapSnapshot`
  memberwise-init default, `ForEach` over
  `visibleRangeRings`); no live session attach; no
  Simulator/device minimap run.
- The wedge feed (D141.3): wiring `cameraYawRadians` once a
  verified heading source exists (same claim item as ROTATE).
- The 96-vs-100 Shout question (D141.1): RESOLVED mirror cycle
  146 — Firestorm pins shout at 100 m, the ring is 100 m now;
  the other four shells fix their 96 the same way (coordinator
  owns the all-five fix). A live SimFeatures feed (a region
  advertising a different `shout-range`) is a later chunk.
- The remaining three `be19cf5b` bundle slices (adaptive
  quality, font scaling, O4 panels) queue for later cycles.

## Cycle 146 (R55i, `vectors.py`)

- The Shout ring constant changed 96 → 100 in
  `Linkpoint/Minimap.swift` (`minimapRangeRings`), with the
  Firestorm citation in the file header, the `MinimapRangeRing`
  doc comment, `Linkpoint/MinimapView.swift`, and this doc
  (D141.1). No geometry, toggle, wedge, or paint change — the
  radius / visible / bearing / wedge functions are unchanged.
- R55i pins the 100 in the working tree (tree-mode) and the
  pushed chain (record-tree `--landed`); R50i's Swift pin was
  updated 96 → 100 in the same change (the cycle-141
  `--landed` 11/0/0 stands as history against the old tree),
  and the `c141_visible_rings` Python mirror now lists Shout
  100.0. The pc-trunk pins (R50i.trunkRings, 96.0 in the
  `be19cf5b` blob) and the macOS cycle-141 pins are untouched
  — they pin the pc commit and the mac tree as they stand.
