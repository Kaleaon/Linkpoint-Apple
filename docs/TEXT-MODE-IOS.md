# U-60 Text-only client mode — iOS shell-side piece (mirror cycle 7, Nov 30, 2026)

The iOS shell's U-60 text-mode piece: a Swift mirror of core
`TextModeSettings` (per-account persistence, fail-safe parse, v1
format) + a session adapter for the touch/grab, landmark and
gesture/animation verbs + a text-mode settings / verb UI in iOS
parameters (touch-first, single-window, SwiftUI; VoiceOver-friendly
labels where cheap — this is the accessibility point of the text
shell, but the full SwiftUI text shell is follow-up, not this chunk).

## Design source

NEW-VERSION-DESIGN.md §14 U-60 (`:3024`): Radegast 2.54 model —
Chat / Friends / Groups / Inventory / Search / Map tabs, File menu
(upload, second session, disconnect/reconnect), World menu (fly,
always run, ground sit, stand, stop animations, busy/away,
landmark, teleport home, display name, parcel/region info, sim
restart if owner), voice via Audio window, TTS/STT + screen-reader
navigation; second use case grid admin / script testing / bot
accounts. Two shells, one core: native SwiftUI text shell
(VoiceOver largely free from native controls — the accessibility
point) + Kotlin/JVM CLI shell. Scope guard: the flip-phone line
means a lightweight client, not an SMS/Telegram front end.

## Base surface wired against (read-only)

linkpoint-base, local base-seed HEAD `a117d74` (U-61 claim on top
of the U-60 record `608cccb`; the U-60 files are byte-identical
between the two — `git diff 608cccb a117d74` over the U-60 paths is
empty). Remote main `b061ecda`. Base-seed NOT modified.

| Shell call | Core symbol | File:line (base-seed a117d74) | Wire / behaviour |
|---|---|---|---|
| `TextModePreferences.toBase()` | `TextModeSettings(noAssetFetch:)` | `core/mode/TextModeSettings.kt` (whole file) | v1 format `# linkpoint-text-mode-settings v1` + `no_asset_fetch=<bool>`; `serialize()` / `parse()`; fail-safe to `false` |
| `TextModePreferences.parse(_:)` | `TextModeSettings.parse(text:)` | same file | Blank lines, `#` comments, unknown keys ignored; `true`/`1` → true, anything else → false |
| `applyTextModeSettings()` | `ViewerSession.updateTextModeSettings(settings:)` | `core/ViewerSession.kt:2079` | Replaces `_textModeSettings` (`:521`, exposed as `textModeSettings` StateFlow `:522`); fetchers read it live on every request |
| `touchObject(localId:)` | `ViewerSession.touchObject(localId:surface:)` | `core/ViewerSession.kt:2123` | ObjectGrab 117 + DeGrab 119, 50 ms apart (libomv `ClickObject`); fire-and-forget in session scope |
| `grabObject(localId:)` | `ViewerSession.grabObject(localId:grabOffset:surface:)` | `core/ViewerSession.kt:2139` | ObjectGrab 117, held until release |
| `moveGrabbedObject(localId:offset:position:timeSinceLastMs:)` | `ViewerSession.moveGrabbedObject(objectId:grabOffsetInitial:grabPosition:timeSinceLastMs:surface:)` | `core/ViewerSession.kt:2150` | ObjectGrabUpdate 118; takes the FULL id (resolved here from the SceneStore snapshot); sim caps `timeSinceLastMs` at 100 |
| `releaseGrab(localId:)` | `ViewerSession.releaseGrab(localId:surface:)` | `core/ViewerSession.kt:2159` | ObjectDeGrab 119; same surface as the grab |
| — (surface) | `Messages.GrabSurfaceInfo` / `.ZERO` | `core/net/Messages.kt:814` / `:826` | All-zero vectors, face 0; the no-pick click |
| — (builders) | `Messages.objectGrab` / `.objectGrabUpdate` / `.objectDeGrab` | `core/net/Messages.kt:856` / `:879` / `:902` | Low 117 / 118 / 119; GrabUpdate takes the full id, per the template |
| `createLandmark(name:description:)` | `ViewerSession.createLandmark(name:description:)` | `core/ViewerSession.kt:2179` | CreateInventoryItem 305 (`Messages.kt:1456`), AT/IT_LANDMARK 3, zero transaction id, into `landmarksFolderId()` (`:2165`); id is sim-assigned, arrives via UpdateCreateInventoryItem |
| `landmarks()` | `ViewerSession.landmarks()` | `core/ViewerSession.kt:2194` | Landmarks-folder items from inventory state |
| `teleportToLandmark(id:)` | `ViewerSession.teleportToLandmark(landmarkId:)` | `core/ViewerSession.kt:2200` | TeleportLandmarkRequest 65 (`Messages.teleportLandmark`, `Messages.kt:916`) |
| `gestures()` | `ViewerSession.inventory` (StateFlow) | `core/ViewerSession.kt:143` | `InventoryState.items` (`model/Models.kt:133`); asset type 21 = gesture (`Models.kt:113`) |
| `playGesture(itemId:)` | `ViewerSession.playGesture(itemId:)` | `core/ViewerSession.kt:2248` | Resolves item → asset id, fetches the v2 asset via `gestureFetcher` (`:382`, gated by the setting), plays via `GesturePlayer` (`core/scene/GesturePlayer.kt:32`, `play` `:37`); false + notice when unresolvable |
| `playGestureAsset(assetId:)` | `ViewerSession.playGestureAsset(assetId:)` | `core/ViewerSession.kt:2267` | Same fetch + play by asset id; false when the fetch cannot start (no-asset-fetch on, or no ViewerAsset cap yet) |
| — (gesture format) | `Gesture` / `GestureStep` | `core/scene/Gesture.kt:30` | v2 line-oriented text; steps Animation / Sound / Chat / Wait / EOF; strict parse (bad version / truncated / unknown step → null) |
| `startAnimation(id:)` | `ViewerSession.startAnimation(animId:)` | `core/ViewerSession.kt:2211` | One AgentAnimation toggle out (High 5); remembered in `ownAnimations` |
| `stopAnimation(id:)` | `ViewerSession.stopAnimation(animId:)` | `core/ViewerSession.kt:2218` | One AgentAnimation toggle out |
| `stopAllAnimations()` | `ViewerSession.stopAllAnimations()` | `core/ViewerSession.kt:2232` | One batched AgentAnimation, off toggles for own + AO + sim-signaled ids; a pulse, not an AO disable |
| `nearbyObjects()` | `ViewerSession.scene` (`SceneStore`) | `core/ViewerSession.kt:571` | `SceneStore.snapshot()` — ObjectUpdate-fed, flows with the gate ON (D60.4) |
| `sitOnGround()` / `standUp()` / `teleportHome()` | `ViewerSession.sitOnGround` / `.standUp` / `.teleportHome` | `core/ViewerSession.kt:4894` / `:4900` / `:4495` | Radegast World-menu verbs, already core verbs — surfaced, not re-implemented |

No-asset-fetch gates (core, D60.4 — downloads only): the Animation /
Material / Mesh / Gesture fetchers + TextureData / SoundFetcher /
AssetFetcher early-returns (`ViewerSession.kt:371-383` construction
sites). ObjectUpdate → SceneStore → `nearby` keeps flowing, so the
text shell keeps its world model with the toggle on.

## What this chunk landed (iOS only — no macOS code)

- `Linkpoint/TextModePreferences.swift` — Swift mirror of
  `TextModeSettings`: the same single field, `.default` (false),
  `toBase()` / `init(base:)`, the v1 `serialize()` / `parse(_:)`
  mirror, and per-account persistence. The stored value is the
  core's v1 TEXT in UserDefaults (`linkpoint.textmode.<grid>:<name>`),
  NOT a second JSON encoding — a deliberate divergence from
  `AnimeshPreferences`' JSON, because the core defines this format
  and the shell must not invent a parallel one; the same bytes read
  back identically on the Kotlin/JVM CLI shell.
- `Linkpoint/SessionBridge.swift` — `// MARK: - Text mode (U-60)`:
  `textModePreferences` published state + `textModeAccount`,
  load + push at login (before the world view can meet an asset),
  `applyTextModeSettings()` / `updateTextModePreferences(_:)`, and
  the verb adapter (touch / grab / move / release, nearby-objects
  snapshot, landmark create / list / teleport, gesture + animation
  inventory lists, gesture play by item or asset id, animation
  start / stop / stop-all, sit / stand / teleport home). Plus the
  `TextModeObject` / `TextModeLandmark` / `TextModeGesture` /
  `TextModeAnimation` shapes beside `AnimeshControlAvatar`.
- `Linkpoint/TextModeView.swift` — the verb UI, presented as a
  sheet from the connected view ("Text mode" button in
  `LinkpointApp.swift`): the toggle with its D60.4 footnote, the
  nearby-object list (Touch / Grab / Release / Select per row),
  the move steppers, landmark create + teleport, gesture play,
  animation start/stop + stop-all, and the World verbs.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — both new files
  in the group + Sources phase.
- This doc.

LoginView.swift untouched — start-at Last/Home intact. No macOS
code written; base-seed untouched.

## iOS parameters honoured (translation, never a copy)

- Touch-first: every verb is a large touch target; the move verb
  takes numeric steppers (a text shell's honest equivalent of a 3D
  drag — there is no Filament pick to drag from yet).
- Single-window: the view is a sheet over the connected view, like
  the /lua console — no multi-window surface (contrast macOS,
  which gets its own shell in Kaleaon/linkpoint-mac).
- Safe areas / VoiceOver: the sheet lays out inside the safe area;
  every button is a labelled text button (labels largely free from
  native controls — the accessibility point of the text shell);
  object rows carry explicit accessibility labels because a bare
  local id reads poorly.
- Credentials: nothing new is stored — the toggle and the verbs
  touch no credential; the per-account key is grid + avatar name
  only, like the animesh/macro stores.

## Honest gaps (not faked)

- **No object names.** An ObjectUpdate carries no object name
  (names arrive via ObjectProperties, which the core does not fetch
  yet), so rows read "Object \<local id\>" — the view never invents
  a name. ObjectProperties is the follow-up (core-side fetch).
- **Pull snapshots, not live flows.** The lists refresh on appear
  and by the Refresh button; a live StateFlow collector for
  `scene` / `inventory` is the follow-up (same standing item as
  the voice gate's `refreshVoiceAvailability`).
- **Gesture play fails with the toggle on — by design.** The
  fetcher gate blocks the v2 asset fetch, so `playGesture` returns
  false; the view says so in the gesture section instead of hiding
  it.
- **Move needs a full id.** A terse update carries no full id
  until a full update arrives; `moveGrabbedObject` returns false
  until then, and the view reports it.
- **Landmarks need the folder fetched.** `createLandmark` returns
  false until the Landmarks folder is known; the view reports it.
  The created item's id is sim-assigned — the view never invents
  one, and the landmark appears after the next inventory fetch.

## Test vectors (pure-Swift, checkable without Xcode)

The `TextModePreferences` v1 format is the part verifiable on this
VM — the vectors below are the core's own `TextModeSessionTest`
shape, re-expressed for the Swift mirror:

- **T1** `TextModePreferences.default.serialize()` ==
  `"# linkpoint-text-mode-settings v1\nno_asset_fetch=false\n"`.
- **T2** `parse(serialize())` round-trips: default → default,
  `noAssetFetch: true` → true.
- **T3** `parse("no_asset_fetch=true")` → true; `"1"` → true;
  `"TRUE"` → true (lowercased); `"yes"` → false; `"0"` → false;
  missing key → false; empty string → false; garbage → false.
- **T4** Comments (`# ...`), blank lines and unknown keys are
  ignored: `parse("# comment\nunknown_key=1\nno_asset_fetch=1\n")`
  → true.
- **T5** Whitespace tolerance: `"  no_asset_fetch = true  "` → true
  (key/value trimmed, matching the core's `trim()`).
- **T6** Bridge mapping: each Swift verb maps to exactly one core
  verb in the table above; no verb invents a wire message — the
  messages (`Messages.kt` builders) are core-owned.
- **T7** D60.4: `nearbyObjects()` reads `scene.snapshot()`, which
  ObjectUpdate feeds regardless of the gate — the list populates
  with the toggle on; the gate stops downloads, never the scene.
- **T8** Live leg: local OpenSim answers on
  `http://127.0.0.1:9000/` (HTTP 404 = grid listening). No live
  login is claimed from shell code that has never compiled — the
  core's own live leg (LIVE-LEG-OK, base landing record) covers
  the verbs; the shell's live leg waits on the first Xcode build.

## Verification (this cycle)

- Base symbols pinned file:line against local base-seed HEAD
  `a117d74` (U-60 code identical to `608cccb` — empty diff).
- Proper Swift scanner (strings with interpolation + comments
  handled): all Swift files brace/paren/bracket balanced
  (see cycle record).
- pbxproj referentially validated: both new file refs resolve,
  both build files are in the Sources phase, no duplicate ids.
- Local OpenSim check: HTTP 404 on `/` = grid listening.
- Disk: 54 GB free at start and end — BELOW the 55 GB floor;
  source-only work, no downloads by this cycle.

## PENDING — Apple proof (no Xcode on this VM)

- First Xcode build: build the base XCFramework
  (iosArm64/iosSimulatorArm64), confirm the framework module name
  (`linkpoint_base`), link + compile, run the Simulator login vs
  the local OpenSim.
- TODO(first-Xcode-build) pins in the new code:
  `MessagesGrabSurfaceInfo` flattened nested-class spelling +
  its companion `zero`; `KotlinFloatArray(size:)` +
  `set(index:value:)`; `List`/`Map` → Swift Array/Dictionary
  bridging on `scene.snapshot()` / `inventory.value.items`;
  `SimObject` computed properties (`isAvatar`,
  `isAnimeshRoot`) and `fullId` optionality; `Uuid.parse(text:)` /
  `.description` (already established by the animesh section).
- The core's `animationNow()` is still private (U-58 follow-up,
  unchanged by U-60 — the text verbs take no `now`).
- The full native SwiftUI text shell (Chat / Friends / Groups /
  Inventory / Search / Map tabs, File + World menus, TTS/STT) is
  the follow-up; this chunk is the settings mirror + verb adapter
  + verb UI. The Kotlin/JVM CLI shell is the other platform's
  follow-up, not this repo's.
