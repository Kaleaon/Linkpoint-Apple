# O2 docked session window — iOS

Mirror cycle 125. The SwiftUI mirror of linkpoint-pc remote main
`ee11e9984250be6b9454dd89e9f1d834421bc2f8` (parent
`8043797081ac4ad1611dde45ec0aefa08bc3900a`, tree
`52115e4329787b9aefbb3d99cf9a4932fab791a3`, committed
2026-12-04T07:54:29Z): `PcDockedWindow.kt` +604 (blob
`ffe637a5593286d0fe23cb833443954f3f8ff530`), `PcLayoutModel.kt`
+6/−1 (blob `bd5a5260632a29d5bdab96aefa2c4a0edf2f597e` — the
V-O2-9 floatRect open-gate), `AppConfig.kt` +10 (blob
`324331ed2a158e1fa99e68ae35937537bf4ffec5` — the
`layout.docked.enabled` flag), `Main.kt` +151/−8 (blob
`1a194f491128556f5e23c1d68c4cb3a00a8f866e` — wiring + the
raisePanel re-read fix), `SelfTest.kt` +1404/−1062 (blob
`cf102ba2abb7481ad9d2ad9507537da49344fdc9` —
`runO2DockedWindowChecks`, 12 vectors V-O2-1..V-O2-12). All five
blobs re-verified by recomputation against the remote commit
(R40.2). Local reference: pc-seed `eb41fed` (same tree
`52115e43`, same author date — the push recreated the commit, so
the local sha differs while the content is identical).

## What landed

- `Linkpoint/DockedSessionWindow.swift` (+869) — `DockedLayoutFlag`
  / `DockedPanelHome` / `DockedChatMode` / `DockedFloatingSheet` /
  `DockedSessionWindow` (ObservableObject) / `DockedSessionView`
  (SwiftUI): the docked root over the cycle-122 O1
  `LayoutModel.swift`, floating panels as sheets, the MORE · LEGACY
  list, Chat LOCAL / IM / GROUP modes, Zen, persistence through
  UserDefaults under the same O1 §7 keys.
- `Linkpoint/LayoutModel.swift` (+16/−1) — the O2 model delta
  only: `fromProperties` gates the loaded float rect on `open`
  (V-O2-9, `:1039`; header note `:40-46`). Nothing else in the
  model changed.
- `project.pbxproj` — `DockedSessionWindow.swift` build + file refs
  (`...6024F` / `...60250`; live max `...60250`).
- README — status line under "Mirror status" (O2 row).
- No `docs/MIRROR-CYCLE-125.md` record file (cycle-123 pattern):
  the landing record lives in MIRROR-STATE.md / the coordinator's
  close.

## What landed in mirror cycle 126 (T125.1 + T125.4)

- `Linkpoint/DockedLayoutSettingsView.swift` (NEW, +59) — the
  T125.1 Settings pane: a SwiftUI Toggle over
  `DockedLayoutFlag` with the trunk's label ("Docked layout
  (experimental) — takes effect at next login"), the trunk's
  description in its words, and the applied status line
  ("Docked layout on — the docked layout applies at your next
  login." / "… off — the tabbed window returns at your next
  login.").
- `Linkpoint/LinkpointApp.swift` (+117/−1) — the T125.4 shell
  wiring (O122.2 carried): `ContentView` shows
  `DockedSessionHost` when the flag is on and the tabbed
  `ConnectedView` when it is off; `DockedSessionHost` owns one
  `DockedSessionWindow` per login (`@StateObject`, built once
  from the persisted layout + the bridge's layout pack key,
  saved back on every state change, GROUPS raise via a weak
  back-reference box); the builders map hands the adapter the
  12 panel views the shell already builds (world_3d honest
  not-landed placeholder, chat, map, offers, groups, inventory,
  asset_upload, settings, automation, text_mode, camera,
  voice); chat.im deliberately unwired (no Messages view on
  iOS yet — the trunk's Basic-mode shape); Poser / PhotoTools
  NOT wired (staged untracked pieces, not in the tree). The
  tabbed window also gains a "Docked layout" button + sheet, so
  the toggle is reachable whichever window is live.
- `project.pbxproj` — `DockedLayoutSettingsView.swift` build +
  file refs (`...60251` / `...60252`; live max `...60252`).
- README — status line under "Mirror status" (cycle-126 row).

## Decisions (iOS translation, never a copy)

- **D-O2-IOS-1 — flag: same key, iOS store.** `layout.docked.enabled`
  is the identical key on every shell (F122.6), default false, read
  once at session-window build time, effective at the next login
  (D-O2-1/D-O2-2 carried). The bridge stores it in AppConfig
  (`dockedLayoutEnabled`); iOS stores the literal "true"/"false"
  in UserDefaults (`DockedLayoutFlag`). A non-string value reads
  false — fail-closed to the tabbed shape. The Settings checkbox
  is the shell's wiring (T125.1, landed in mirror cycle 126 as
  `DockedLayoutSettingsView` — a SwiftUI Toggle over the same
  key, same label, same next-login effect).
- **D-O2-IOS-2 — no window seam.** The bridge's `DialogHandle`
  seam exists because Swing needs a testable stand-in for a
  JDialog. SwiftUI sheets are declarative values, not windows:
  there is nothing to construct headless, so there is no handle
  protocol and no fake. The sheet's identity IS the panel id
  (`DockedFloatingSheet`), and the "same handle" rule (D-O2-10)
  becomes "same panel id, same saved model rect on reopen".
- **D-O2-IOS-3 — the legacy strip is a sheet list, not a tab
  strip.** There is no JTabbedPane in the iOS session window.
  The MORE · LEGACY list is a sheet with a List (registry order
  + builder extras, same membership rule as the bridge);
  tapping a row raises the panel. `legacyStripIndex(id:)` is
  the same index-or-−1 seam the bridge's Main.kt selects
  through.
- **D-O2-IOS-4 — one sheet at a time.** iOS presents one sheet
  per hierarchy; the bridge shows all floating dialogs at once.
  The adapter keeps the bridge's one-entry-per-floating-panel
  stack (`floatingStack`, hidden entries included — the
  bridge's `floating` map keeps hidden handles too) and
  presents the top entry that is open, floating, and visible.
  Raising moves a panel to the top of the stack: the iOS form
  of "raise brings to front" (D-O2-IOS-5).
- **D-O2-IOS-5 — raise = move to the top of the stack.**
  `raisePanel` re-reads the state after `openPanel` (the
  Main.kt fix, carried verbatim — V-O2-11) and `openFloating`
  moves the id to the stack top, so the raised panel is the
  presented sheet.
- **D-O2-IOS-6 — no `applyZenToFrame` work.** Zen ON hides
  every dock, sheet, and the minimap corner; the model is never
  mutated. On iOS the view re-renders from `state` on its own,
  so `applyZenToFrame()` is a presentation sync only — there is
  no frame to re-lay out by hand.
- **D-O2-IOS-7 — guarded builders, Swift form.** Swift view
  builders cannot throw at construction time the way Kotlin
  builders can, so there is no throwing-builder seam to catch.
  The guard that carries is the honest placeholder: a missing
  builder yields the "not available in this build" view in its
  slot, the window still opens, and builders run exactly once
  (cached — the portable half of V-O2-10). A builder that wants
  to report a failure returns the placeholder itself.
- **D-O2-IOS-8 — viewport changes preserve panels.**
  `updateViewport(_:)` swaps the viewport and re-applies the
  narrow rule, exactly as `fromProperties` applies it on load.
  A widened viewport does not un-float panels the narrow rule
  floated (bridge parity — the model has no un-float on
  widening).
- **D-O2-IOS-9 — sheet dismissal is user-only.** SwiftUI calls
  the sheet binding's setter with nil on ANY dismissal, so the
  setter only closes the panel when the window still presents
  it: a programmatic hide (Zen on, dock, model change) clears
  `presentedFloatingId` first and the setter never fires.
  `sheetDismissed(_:)` guards a second time on the live slot,
  so a Zen-driven dismissal can never close a panel by
  accident.
- **D-O2-IOS-10 — persistence store is UserDefaults, keys are
  the bridge's.** The layout dictionary is stored under the
  single key `layout.state`; the dictionary itself uses the O1
  §7 keys (`layout.pack.<key>.panel.<id>.*`, schemaVersion 1),
  so a layout is portable across shells. A stored dictionary
  with a non-string value loads whole-layout defaults
  (V-O2-9's garbage case, carried).
- **D-O2-IOS-11 — the view never leaves the safe area.**
  `DockedSessionView` reads its GeometryReader size inside the
  safe area (F122.1) and never calls `ignoresSafeArea`, so no
  model chrome can sit under the notch, the Dynamic Island, or
  the home indicator. iPad popovers (instead of sheets for
  floating panels) are a follow-up, not this chunk (T125.2).

## Carried bridge decisions (unchanged)

- **D-O2-3 / D-O2-11** — the adapter decides containers only;
  the model is the only source of truth; every gesture is a
  model transition.
- **D-O2-4** — the legacy list's membership rule (migrated set
  + registry order + builder extras); panels that were never
  tabs stay where they are until their O4 migration (G-O2-1).
- **D-O2-6** — the BASE (3D view) is placed once and kept; the
  cached panel view is never rebuilt on re-render (M5.1).
- **D-O2-7** — the adapter never touches frame chrome.
- **D-O2-9** — builders run once, lazily, guarded.
- **D-O2-10** — close-to-HIDDEN: closing hides the sheet and
  moves the panel to HIDDEN; reopening re-shows the same panel
  at its saved rect. Docking drops the floating entry (a dock
  is not a close).
- **G-O1-2 (carried)** — the 0.85 default-fraction budget is not
  met by the spec's own default (0.558 measured). Joe/design own
  the number; nothing here fudges the geometry to reach 0.85.

## Base / Windows surface table

Bridge file:line pins are pc-seed `eb41fed`
(`PcDockedWindow.kt`, `PcLayoutModel.kt`, `AppConfig.kt`,
`Main.kt`, `SelfTest.kt`); iOS pins are
`DockedSessionWindow.swift` unless noted.

| Bridge surface | iOS surface | Note |
|---|---|---|
| `DialogHandle` (`PcDockedWindow.kt:57`) | — (no seam; D-O2-IOS-2) | sheets are values, not windows |
| `SwingDialogHandle` (`:66`) | — (no seam; D-O2-IOS-2) | |
| `PcDockedSessionWindow` (`:122`) | `DockedSessionWindow` (`DockedSessionWindow.swift:154`) | ObservableObject; state is @Published |
| `dockedRoot: JLayeredPane` (`:139`) | `DockedSessionView` (`:668`) | SwiftUI root; BASE + docks + corner |
| `panelComponent(id)` (`:176`) | `panelView(id:)` (`:254`) | cached AnyView; missing builder → honest placeholder (D-O2-IOS-7) |
| `render()` (`:200`) | declarative re-render from `state` | no render method; D-O2-IOS-6 |
| `renderSideDock` (`:235`) | `sideDockPanelIds(slot:)` (`:354`) + `panelRect` frames in the view | equal-split math stays in the model |
| `renderBottomDock` (`:287`) | `chatDock(in:)` (view, `DockedSessionWindow.swift`) | bottom rect from `panelRect` |
| `buildChatPanel()` (`:301`) | `chatDock(in:)` + `DockedChatMode` (`:111`) | segmented Picker, not CardLayout |
| `showChatMode(modeId)` (`:346`) | `showChatMode(_:)` (`:560`) | opens chat first, then sets the mode |
| `buildLegacyStrip()` (`:386`) | `legacyStripIds(builders:)` (`:328`) + `legacyListView()` | sheet List, not JTabbedPane (D-O2-IOS-3) |
| `transition(next)` (`:420`) | `transition(_:)` (`:386`) | no-op when unchanged; persists + re-syncs |
| `syncDialogVisibility()` (`:431`) | `syncFloatingPresentation()` (`:400`) | presented sheet = top open+floating stack entry, Zen off |
| `openPanel` (`:439`) | `openPanel(_:)` (`:421`) | restores prevSlot (O1 V-O1-3) |
| `closePanel` (`:444`) | `closePanel(_:)` (`:429`) | floating → `closeFloating` |
| `floatPanel` (`:450`) | `floatPanel(_:rect:)` (`:439`) | clamped (O1 V-O1-13), then `openFloating` |
| `dockPanel` (`:459`) | `dockPanel(_:slot:)` (`:448`) | drops the stack entry; float rect discarded (O1 V-O1-4) |
| `toggleZen()` (`:466`) | `toggleZen()` (`:455`) | flag only, never mutates panels |
| `applyZenToFrame()` (`:475`) | `applyZenToFrame()` (`:466`) | sync only (D-O2-IOS-6) |
| `openFloating(id)` (`:487`) | `openFloating(_:)` (`:479`) | appends / raises to stack top; false when `canFloat` is false |
| `closeFloating(id)` (`:515`) | `closeFloating(_:)` (`:498`) | hide + HIDDEN, stack entry kept |
| `disposeFloatingDialogs()` (`:521`) | `disposeFloatingSheets()` (`:522`) | clears the stack; nothing to dispose |
| `raisePanel(id)` (`:529`) | `raisePanel(_:)` (`:530`) | re-reads state after `openPanel` (V-O2-11 fix, verbatim) |
| `legacyStripTabIndex(id)` (`:542`) | `legacyStripIndex(id:)` (`:346`) | index or −1 |
| `floatingCount()` (`:553`) | `floatingCount()` (`:549`) | counts hidden entries too (bridge parity) |
| `floatingHandle(id)` (`:556`) | `isFloatingPresented(_:)` (`:552`) | presented-sheet check |
| `STRIP_HEIGHT_DP` 240 (`:565`) | — (no fixed band) | the sheet list sizes itself; no model rect |
| `LAYOUT_FILE` (`:572`) | `layoutStateDefaultsKey` (`:601`) | UserDefaults key `layout.state` (D-O2-IOS-10) |
| `loadLayoutState` (`:576`) | `loadLayoutState(packKey:viewport:defaults:)` (`:608`) | fail-open; non-string value → defaults |
| `saveLayoutState` (`:593`) | `saveLayoutState(_:defaults:)` (`:632`) | stores the `toProperties` dict |
| `AppConfig.dockedLayoutEnabled` (`AppConfig.kt:152`, default false) | `DockedLayoutFlag` (`:50`) | same key `layout.docked.enabled` (D-O2-IOS-1) |
| `AppConfig` to/fromProperties (`AppConfig.kt:375` / `:451`) | `DockedLayoutFlag.isEnabled(in:)` / `setEnabled` | missing key → false; only "true" enables |
| Settings checkbox (`Main.kt:2751`, `:4344`) | — (T125.1) | shell wiring; this chunk exposes the flag only |
| `Main.kt` docked wiring (`:2892`, `:2940`, `:2948`, `:2953`) | `DockedSessionView` + `onStateChange` | shell wires `saveLayoutState` on state change |
| `Main.kt` raise profile (`:1873`) | `raisePanel(_:)` | same gesture, any panel id |
| `PcLayoutModel` floatRect gate (`PcLayoutModel.kt:894`) | `LayoutModel.swift:1039` | `open && slotOk == .floating` (O2 model delta) |
| `runO2DockedWindowChecks` (`SelfTest.kt:16769`) | R40 transliteration (C125.1–C125.12 below) | Swift has no test target wired for this file yet; the vectors run as Python transliteration of the Swift logic, pinned to the bridge blobs (O1 precedent) |

## Test vectors (C125.1–C125.12 — transliterations of V-O2-1..V-O2-12)

Viewport 1920x1080 unless noted. All asserted by R40 in
`vectors.py` (Python transliteration of
`DockedSessionWindow.swift` + the `LayoutModel.swift` O2 gate,
pinned to the bridge blobs).

- **C125.1 (V-O2-1):** flag default + round-trip — a fresh store
  has `layout.docked.enabled` missing → false; storing "true"
  reads true and round-trips; storing "false" reads false; a
  missing key loads false. (Bridge: fresh `AppConfig` false;
  `toProperties`/`fromProperties` round-trip false and true.)
- **C125.2 (V-O2-2):** flag-on root — the docked root holds the
  BASE (world_3d) plus the side stacks, the bottom chat, and the
  minimap corner; no tabbed pane at the top level. (Bridge:
  root is a JLayeredPane with ≥4 children, none a JTabbedPane.)
- **C125.3 (V-O2-3):** default-open set through the adapter —
  chat BOTTOM, friends LEFT, radar RIGHT, map in the minimap
  corner; unobstructed fraction still 0.558; Groups and Asset
  Upload live in the legacy list (`legacyStripIndex >= 0`).
- **C125.4 (V-O2-4):** tab-count parity — all 25 tab slots have
  exactly one home (BASE / dock / corner / chat mode / floating
  / strip); the four migrated floating panels (offers, settings,
  camera, voice) are NOT built until floated (no panel view in
  the built cache); STRIP is checked before the FLOATING
  fallback, so unmigrated floating panels (profile,
  transactions) map to the strip. Closed floating panels map
  NOWHERE in the live slot (HIDDEN) — the fallback assigns
  their home from the default slot.
- **C125.5 (V-O2-5):** 3D guard — a missing world_3d builder
  yields the honest placeholder ("not available in this
  build"), the window still builds, and the placeholder is the
  BASE child. (D-O2-IOS-7: Swift builders cannot throw, so the
  missing-builder case is the portable half of the vector.)
- **C125.6 (V-O2-6):** close/reopen round-trip — friends closes
  to HIDDEN and leaves the dock tree, reopen restores LEFT at
  320 dp with the same cached view instance.
- **C125.7 (V-O2-7):** floating sheets — offers/settings/camera/
  voice each open exactly one stack entry; close hides it (same
  entry, saved rect); reopen re-shows the same entry; no
  duplicates; the presented sheet is the top of the stack.
- **C125.8 (V-O2-8):** Zen round-trip — Zen ON leaves only the
  BASE in the root and hides floating sheets; Zen OFF restores
  the exact pre-Zen state and re-shows them.
- **C125.9 (V-O2-9):** persistence round-trip — a non-trivial
  state (inventory open, teleport floating, friends closed)
  saves and reloads equal; garbage keys and a non-string value
  both load defaults (fail-open). The closed-teleport case is the
  sharp gate test: a stored map with teleport's slot still
  FLOATING but open false must load with no float rect — without
  the `open` gate in `fromProperties`, it would load a centred
  rect the default state does not have, breaking the round-trip.
- **C125.10 (V-O2-10):** guarded-builder drill — a missing
  inventory builder yields the honest placeholder in its strip
  slot, the window still opens, and the builder map is
  consulted exactly once per id (cached placeholder, no
  re-build). (D-O2-IOS-7: the throwing half has no Swift
  equivalent; the exactly-once caching is the pinned half.)
- **C125.11 (V-O2-11):** raise from closed opens the floating
  sheet — a closed offers panel raises to a presented sheet on
  first raise; close hides it; re-raise re-shows the same stack
  entry. (The raisePanel re-read fix: without re-reading the
  state after `openPanel`, the first raise of a closed floating
  panel opens it in the model but shows no sheet.)
- **C125.12 (V-O2-12):** the whole vector set ran (c84 V20
  pattern) — all 11 docked-window vectors ran.

## iOS-only vectors (C125.13–C125.15)

- **C125.13 — viewport change preserves panels:** adopting a
  390x844 viewport (iPhone portrait) keeps the open set and
  re-applies the narrow rule (radar floats); adopting 1920x1080
  again keeps the panels (no un-float on widening — bridge
  parity, D-O2-IOS-8).
- **C125.14 — sheet-dismissal guard (D-O2-IOS-9):** a
  programmatic hide (Zen on) clears the presented sheet without
  closing the panel; the panel is still open+floating when Zen
  turns off. Only a user swipe-dismiss while the sheet is
  presented closes the panel to HIDDEN.
- **C125.15 — safe-area contract (F122.1):** no code in
  `DockedSessionWindow.swift` references safe-area insets of its
  own, calls `ignoresSafeArea`, or imports UIKit — the shell
  passes the post-safe-area viewport; the doc pins that the
  view is placed inside the safe area (checked by R40).

## Gaps / open items

- **T125.1 — Settings checkbox. DONE in mirror cycle 126**
  (`DockedLayoutSettingsView.swift`, Toggle over
  `DockedLayoutFlag`, trunk label + description + status line;
  reachable from the tabbed window's settings list and from
  the docked window's Settings panel).
- **T125.2 — iPad popovers.** Floating panels present as sheets
  on every device today; iPad could present them as popovers
  anchored to the toolbar instead (D-O2-IOS-11 follow-up).
- **T125.3 — first Xcode build.** No Xcode compile on this VM;
  first Xcode build settles the Swift (first-build pins: the
  `@Published` + `@ObservedObject` wiring, the
  `Binding<DockedFloatingSheet?>` sheet dance, the
  `.task(id: proxy.size)` viewport update, the segmented Picker
  inside the bottom chat dock — plus the cycle-126 pins: the
  `DockedSessionHost` `@StateObject` + weak-ref-box wiring, the
  `Form` + `Toggle` + `.onChange` in the settings pane, and the
  builders map's environment flow into lazily cached `AnyView`s).
- **T125.4 — shell wiring. DONE in mirror cycle 126**
  (`DockedSessionHost` in `LinkpointApp.swift`: flag-on shows
  `DockedSessionView`, flag-off keeps the tabbed
  `ConnectedView`; the flag is read at session-window build
  time, the window is built once per login).
- **T125.5 — live leg.** First Simulator/device login with the
  docked window on, and the renderer remainder (Filament world
  view replacing ConnectedView; water draw on screen nowhere
  yet — O117.6).
- **T125.6 — sheet drag-to-move.** A floating sheet's rect comes
  from the model today; moving a sheet by drag (the bridge's
  drag end-point) is a later gesture, not this chunk.

## Verification

Vectors R40 tree-mode **222 passed / 0 failed / 1 pending**
(targeted: R3 + R4 + R5 + R38 + R40 pr125 + R40 tree): R40.1
target-commit pins (parent/tree/+2175/−1071/5 files/message),
R40.2 bridge-blob pins (all five blobs SHA-verified by
recomputation + the flag/gate/adapter/wiring/vector rules),
R40.3 Swift transliteration C125.1–C125.15 (flag default +
round-trip, flag-on root, default-open set + 0.558, 25-home
parity, 3D-guard placeholder, close/reopen same-instance,
floating sheets, Zen round-trip, persistence round-trip incl.
the sharp closed-teleport gate case, guarded-builder
exactly-once, raise-from-closed, vector-count 11, viewport
change, sheet-dismissal guard, safe-area contract), R40.4
Swift source / gate / doc / README / pbxproj pins, R40T tree
state (local HEAD `8205958`, git status exactly the leg
files). The 1 pending is pre-existing, not this leg:
R38.blob-SelfTest.kt pends on a JSON decode error — the O1
SelfTest.kt blob (1,141,215 bytes) exceeds the gh.py JSON cap
on the old fetch path; R38's transliteration tail is skipped
after it, and the R38 baseline stands from the cycle-122 leg's
1984/0/2 --landed run. The `_c122_from_props` O2 gate was
verified directly against the exact R38 C122.6/C122.7
scenarios (both pass) plus the closed-float round-trip and the
stale-store gate case. Two R40 bugs were caught and fixed by
the vectors themselves: the blob-text helper dropped the
content's final newline (every blob hash mismatched), and the
Python mirror's `render()` returned placeholder text instead
of the panel id (C125.5 failed).

Landed: code commit `0b84199211c38b924f02f4d9f2a71e5b6f4c3692`
on Kaleaon/Linkpoint-Apple main (parent exactly
`03a289902fd658a0e277fe7b2f9ea62a0974e115`, tree
`907cccb425160d91d7c16b715343fa8ae7324bbd` == local tree,
5 files +1212/−1) — verified by independent gh.py readback
(commit + branch head). This doc was filled with the landed
shas in the follow-up commit.

## Cycle 126 follow-up (T125.1 + T125.4)

Vectors R41 tree-mode **243 passed / 0 failed / 1 pending**
(targeted: R3 + R4 + R5 + R38 + R40 pr125 + R41 pr126 + R41
tree): R41.1 trunk checkbox + wiring rules re-read from the O2
blobs (label, load, save, flag-on branch, flag default false);
R41.2 Swift source pins (settings Toggle, app branch + host,
12-builder span with chat.im absent and no Poser/PhotoTools
references, tabbed fallback, pbxproj `...60251`/`...60252`);
R41.3 Python mirror (choose-root both ways, read-once, builder
set ⊆ 25 tab ids, chat.im placeholder, GROUPS raise opens
groups, BASE placed first); R41.4 doc / README pins; R41T tree
state (local HEAD `b84e196`, git status exactly the leg files,
balance scan clean on both changed Swift files). The 1 pending
is pre-existing, not this leg: R38.blob-SelfTest.kt (see above).
R40 re-run green; R38 re-run green except that pending.

Landed: code commit `be69628c789b7e230ab7b9c292ebf25b5792233c`
on Kaleaon/Linkpoint-Apple main (parent exactly
`0444f136ba784af73d7a27fa33d05a407e28e734`, tree
`a7cbe1f53bb79e8df241cdfba33caa698420df51` == local tree,
5 files: NEW DockedLayoutSettingsView.swift +59, pbxproj +4,
LinkpointApp.swift +117/−1, README.md +11, O2 doc +69/−13) —
verified by independent gh.py readback (commit + branch head).
This doc was filled with the landed shas in the follow-up commit.

No Xcode compile — Apple proof pending. OpenSim probe HTTP 404
(grid listening). Disk 53 GB free (BELOW the 55 GB floor; no
downloads — source-only + API).
