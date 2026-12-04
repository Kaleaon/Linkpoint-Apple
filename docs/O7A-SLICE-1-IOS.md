# O7-a slice 1 — iOS parity spec (mirror cycle 138)

Target: linkpoint-pc `be19cf5b2f59a6ac32b029e919967e5f5f8ae925`
("Modernization pass 2: O7-a slice 1 …", committed 2026-12-04T17:14:55Z),
parent exactly `e044a8413030c150ffdeea85f3360728a9aa2185`,
tree `ac5a4e02211f290c1452a3ff12e2ed6b9ee94c2d`
(local twin `c257520` in `~/workspace/linkpoint-repos-work/pc-seed`,
same tree — the slice diff below was read from the twin).

The pc commit is a 7-feature bundle — 13 files, +1169/−40.
**This cycle mirrors ONLY the O7-a slice 1 named first.**
The other six bundle slices are NOT folded in — queued for later cycles:
chat modernisation (`@mentions`, group snooze, torn-off IM),
inventory favourites + filter tabs, minimap range rings + camera wedge,
adaptive quality / DeltaFPS (`AppConfig.adaptiveQualityEnabled`,
`PcRenderOptimization`, `Main.kt` FPS wiring),
whole-UI font scaling (`PcUiFontScale`), O4 panel migrations +
PANELS launcher (incl. the `mute_list` HIDDEN → FLOATING default
in `PcLayoutModel.kt`).

## Slice-1 source pins (pc, file:line in the `c257520` tree)

| Piece | pc file | Lines / hunk |
|---|---|---|
| Rename enum | `WorldInput.kt` | `PcWorldAction.TOGGLE_ZEN_HUD` → `TOGGLE_HUD` (:175); default chord Ctrl+Alt+H unchanged (:372); gamepad SELECT 109 unchanged (:408) |
| Rename alias | `WorldInput.kt` | `resolveWorldAction` — `TOGGLE_ZEN_HUD` → `TOGGLE_HUD`, else `valueOf`; used by both `k.` and `g.` parse branches (:412–452) |
| Rename presets + label | `GamepadMapping.kt` | SELECT binding in both presets (:200, :223); label `"Hide HUD"` (:436) |
| Rename dispatch | `Main.kt` | `PcWorldAction.TOGGLE_HUD ->` toggle branch (:4769) |
| Saved viewport write | `layout/PcLayoutModel.kt` | `layout.viewportWidthDp/HeightDp` in `toProperties` (:823–831) |
| Saved viewport load | `layout/swing/PcDockedWindow.kt` | `loadLayoutState` reads the keys as the load viewport, fail-open to the live viewport (:703–720) |
| Atomic save | `layout/swing/PcDockedWindow.kt` | `saveLayoutState` via `AtomicFiles.write` (temp + `ATOMIC_MOVE`, plain-replace fallback); failure logs + returns false (:742–752) |
| Vectors | `SelfTest.kt` | `runO7ZenPersistenceChecks` (:17879–17986): V-O7-7 atomic save, V-O7-8 saved viewport, V-O7-11 rename, V-O7-12 quit-in-Zen round-trip, 4-vector meta-check |

No base work in this slice: no base export, no `base-seed` touch
(U-67 in flight; Windows-loop Session 2 flag blocks base-seed ops).
No macOS code. `BugReportsView`'s transport line untouched (flagged
stale per Joe's Dec 4 email-transport order — out of target).

## 1. HUD-toggle rename + alias — LANDED

iOS equivalent of `PcWorldAction.TOGGLE_ZEN_HUD` is `WorldAction.toggleZenHud`
(`Linkpoint/WorldInput.swift`); renamed to `toggleHud = "TOGGLE_HUD"`,
same `"Hide / Show HUD"` label. All use sites renamed with it:
the `label` / `category` switches, the default key table
(Ctrl+Alt+H chord unchanged), the default gamepad table
(SELECT unchanged), both `GamepadPreset` tables (`.select` unchanged),
and the short label (`"Hide HUD"`).

**Alias — how iOS registers both names to the same action.**
`WorldInputConfig.resolveWorldAction(_:)` (new, `WorldInput.swift`)
maps the old config-file name `TOGGLE_ZEN_HUD` to `.toggleHud` and
passes every other name through `WorldAction(rawValue:)`; both the
`k.` and `g.` parse branches call it, exactly as pc's
`resolveWorldAction` does for `k.`/`g.`. Serialisation writes
`action.rawValue`, so a re-saved file writes `g.TOGGLE_HUD=` and
never the old name. Unknown names still resolve to nil (fail-safe
skip). The action is keyed by `WorldAction` everywhere downstream,
so both spellings land on the same binding:

- Keyboard: `WorldKeyCommandSpecs.specs(for:)` (`WorldInputFocus.swift`)
  builds the `UIKeyCommand` install list from `config.keyBindings`
  keyed by action — the Ctrl+Alt+H chord for `.toggleHud` becomes
  one installable command (input `h`, control + alternate flags).
  The world view installs real `UIKeyCommand`s from these specs
  when it lands (O-U74-IOS-3); until then the specs are the install
  list the vectors pin.
- Gamepad: `dispatchGamepadButton` resolves via
  `config.gamepadBindings` keyed by action — SELECT still binds
  `.toggleHud`. The live `GCController` adapter is the O-U74-IOS-3
  follow-up (mapping model + diagram UI exist; the adapter does not
  yet) — the binding is model-correct, live-path pending.

`docs/GAMEPAD-VISUALIZER-IOS.md` updated: `Select=TOGGLE_HUD`
(renamed from `TOGGLE_ZEN_HUD`, old name stays a parse alias).

## 2. Atomic layout save — LANDED (one hardening + two verified-already stores)

The iOS layout state has two stores, and the pc fix (temp file +
atomic replace, no torn file) maps onto each differently:

- **File store — the theme layout pack** (`AppearanceStore.save`,
  `Theme.swift`, `appearance.txt` per account under
  `linkpoint/appearance/<grid>_<name>/`): **VERIFIED-ALREADY**.
  It writes with `text.write(to: url, atomically: true, encoding: .utf8)`
  — Foundation's `atomically: true` is temp file + rename, the exact
  property pc's `AtomicFiles.write` adds. No code change; pinned by
  R47 vectors.
- **Dictionary store — the docked layout state**
  (`DockedSessionWindow.saveLayoutState`, `layout.state` in
  `UserDefaults`): **VERIFIED-ALREADY for on-disk atomicity, HARDENED
  for the return value.** UserDefaults persists the plist by atomic
  file replacement, so a crash mid-save can lose at most the in-flight
  save, never tear the stored dictionary — the stored state is never
  a half-written file. What pc's V-O7-7 also demands is that a failed
  save *reports* false instead of silently succeeding; the iOS save
  previously returned `true` unconditionally. It now reads the
  dictionary back after the set and returns false unless the stored
  dictionary is exactly what was written. (The read-back verifies the
  store accepted the write; the on-disk atomicity is the system's
  plist replacement — stated plainly, not oversold.)
- The merge-save semantics (O5/C-O5-7) are unchanged: this pack's
  stale keys are dropped first, every other pack's keys survive.

## 3. Saved viewport — LANDED

- **Write:** `LpLayoutModel.toProperties` (`LayoutModel.swift`) now
  writes `layout.viewportWidthDp` / `layout.viewportHeightDp` from
  `state.viewport` — additive keys, schema stays v1, files written
  before O7 carry neither. iOS points are the density-independent
  unit here, so the `Dp` key names carry over unchanged from the
  bridge schema.
- **Load:** `DockedSessionWindow.loadLayoutState` reads the saved
  keys from the stored map and loads against the saved viewport when
  both are present and positive, else the live viewport passed in
  (fail-open, exactly as pc's `loadLayoutState`). A stored
  1200-wide float rect survives a load against a narrow live
  viewport; a pre-O7 file (no keys) clamps to the live viewport
  exactly as before.
- **What persists, in iOS terms.** The saved viewport is the
  post-safe-area size in points at save time (the `GeometryReader`
  size `DockedSessionView` reads is already post-safe-area, so no
  chrome the model places can sit under the notch, the Dynamic
  Island, or the home indicator). Orientation and split-view /
  Stage Manager state are NOT stored as separate fields — they
  arrive as the viewport size itself: on launch the state loads
  against the saved viewport, and the live resize feed
  (`.task(id: proxy.size)` → `updateViewport`) corrects to the real
  post-safe-area size on first layout, panels preserved
  (D-O2-IOS-8). The provisional launch viewport in `DockedSessionHost`
  (390×844 iPhone-14 logical points) is the iOS form of pc's 880×560
  placeholder — the saved viewport is what stops it crushing a
  landscape-iPad layout on first paint.
- **Desktop maximise / resize has NO iOS equivalent, stated
  explicitly.** iOS is a single-window phone/tablet form factor:
  there is no maximise button, no resizable desktop frame, no
  saved window rectangle. The translation is the one above —
  orientation + split-view / Stage Manager size changes arriving
  as viewport updates — not a window-geometry record. Nothing in
  this slice pretends otherwise.

## 4. Quit-in-Zen round-trip (V-O7-12) — VERIFIED-ALREADY

`layout.zen` is written by `toProperties` and read back by
`fromPropertiesOrDefaults` (`strictBool(map["layout.zen"])`),
so save-with-zen → load returns zen true and the pre-Zen dock
state identical. No code change; pinned by R47 vectors.

## Vectors — R47

`hidden_files/vectors.py`, R47 (targeted tree-mode + record-tree
`--landed`, cycle-137 R46 pattern): pc target commit pins
(parent/tree/stats/13 files + blob SHAs + byte counts for the six
slice-1 files, fetched from the local twin `c257520` whose tree
`ac5a4e02` equals the remote target's tree), trunk-rule pins
(alias resolver, atomic save, saved viewport, quit-in-Zen),
Swift pins (rename sites, `resolveWorldAction`, viewport keys,
load-viewport, atomic appearance write, save read-back, zen
round-trip), balance checks on the three touched Swift files,
pbxproj referential validation (no new files — no pbxproj change),
and the meta-check that all R47 vectors ran.

## Pending / owed

- **Apple proof pending:** no Xcode compile on this VM — the Swift
  changes are verified by the proper balance scanner + vectors only.
  First Xcode build (O-SL-1) still owed to the loop.
- **Live input path pending (O-U74-IOS-3):** the `UIKeyCommand`
  install and the `GCController` adapter that make the renamed
  toggle fire from a real keyboard / gamepad. Model + specs are
  correct; the live path is a follow-up, not this cycle.
- **Other six bundle slices** (chat modernisation, inventory
  favourites, minimap, adaptive quality, font scaling, O4 panels)
  are queued for later cycles — not folded in here.
- **Base follow-ups:** none from this slice (no base export).
