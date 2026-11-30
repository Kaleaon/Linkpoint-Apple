# Animesh — iOS shell (mirror cycle 2, Nov 30, 2026)

U-58 animesh, shell-side piece for iOS: a Swift settings model
mirroring the base `AnimeshSettings` plus the `SessionBridge`
surface over the core's animesh API. The core half is LANDED
(base remote main `2fe32317`, local `9942442`, tree `6799cbda`,
suite 1136); this chunk wires the iOS shell to it. No macOS code
lives here (`Kaleaon/linkpoint-mac` is a separate repo with its
own shell) and nothing in this chunk draws — the renderer-side
remainder is the next chunk, recorded below, never faked.

## What landed

- `Linkpoint/AnimeshPreferences.swift` — Swift-side mirror of
  the base `AnimeshSettings`: `allowLeftClick` (default false),
  `maxLegalOffset` (3.0), `maxLegalSize` (64.0), `debug`
  (false). Codable, per-account persistence in UserDefaults
  (one JSON blob per grid + avatar name — the base KDoc makes
  these a per-account preference, NOT cleared on
  connect/disconnect), plus the `toBase()` / `init(base:)`
  mapping. The settings UI that edits these values is a later
  chunk; this file is the model + the mapping only.
- `Linkpoint/SessionBridge.swift` — an animesh surface over the
  live `ViewerSession` (new `MARK: - Animesh (U-58)` section,
  plus the `AnimeshControlAvatar` shape the SwiftUI layer
  consumes): settings load + push on every successful login,
  `updateAnimeshPreferences` (persist + push while connected),
  `animeshSnapshot` / `isAnimesh`, `requestAnimeshRig` /
  `requestAnimeshRigsForUnresolved`, `animeshPose` /
  `animeshBounds`, `controlAvatarComplexity` /
  `avatarComplexity`, `renderDecisionFor`. The bridge also
  tracks the session-construction time so the pose/bounds verbs
  can be passed `now` (see "The animation clock" below).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the new
  source file added to the target (Sources phase).
- `LoginView.swift` was NOT touched: the start-at picker keeps
  Last location / Home (the cycle-1 parity spec requires it; the
  PC omission — no start-location control — is not copied).

## Base API surface wired against (read-only)

Base tree read at `~/workspace/linkpoint-repos-work/base-seed`,
local HEAD `9942442` (remote `2fe32317`, tree `6799cbda`).
**Base-seed was not modified** (U-59 is in flight there, owned
by the main session).

| Base symbol | Where | What the shell uses |
|---|---|---|
| `ExtendedMeshParams` (`PARAM_TYPE = 0x70`, `ANIMATED_MESH_ENABLED_FLAG = 0x1`) | `core/scene/Animesh.kt` | The detection rule, for the record: the linkset root's 0x70 extended-mesh flag is a single LE U32 (`LLExtendedMeshParams`, official viewer `llprimitive.cpp @ cf586871:2273–2285`); bit 0 is the animesh flag. The shell never decodes it — the core's `AnimeshStore` does. |
| `AnimeshSettings(allowLeftClick, maxLegalOffset, maxLegalSize, debug)` + `DEFAULT` | `core/scene/Animesh.kt` | The official `AnimatedObjects*` settings. Mirrored one-to-one by `AnimeshPreferences`; the core owns the shape and the defaults, the shell persists them (D57.9 pattern) and enforces them. |
| `AnimeshStore` (`objects`, `isAnimesh`, `snapshot`, `objectFor`) | `core/scene/Animesh.kt` | `ViewerSession.animesh`. The shell reads the snapshot (never the flow, in this chunk) and tests membership. Detection is the ROOT flag, re-evaluated on every Full object; a remote 0x70 flip creates/removes the record. An animesh part is NOT also an attachment. |
| `AnimeshObject(objectId, rootLocalId, rig, rigResolved)` | `core/scene/Animesh.kt` | Mapped to `AnimeshControlAvatar` (id as UUID string, root local id, rig-resolved flag). `rigResolved` is the settled/never signal: false while the rig has never been fetched, true once settled — with or without a binding. The shell asks for the rig only while it is false. |
| `ViewerSession.animeshSettings` (StateFlow) + `setAnimeshSettings(settings)` | `ViewerSession.kt:508-510,4537` | The bridge pushes the stored preferences on login and on edit. The flow is not observed from Swift in this chunk (see "First Xcode run"). |
| `ViewerSession.requestAnimeshRig(localId)` | `ViewerSession.kt:4583` | Returns false when the object is unknown, not a known animesh, not a mesh, or its rig is already resolved. `localId` may name the root or any child — the core resolves the linkset root first. A skinless mesh or a failed fetch settles the record without a binding. |
| `ViewerSession.animeshPose(rootId, now)` | `ViewerSession.kt:4546` | The blended joint pose of one root: the subject-generic `posedPose` with the root's full id as subject. The ObjectAnimation feed (High 30) drives it; poser overrides apply like any avatar's. Returns `Map<String, JointPose>` (`JointPose(rotation: Quat, position: Vec3?)`). |
| `ViewerSession.animeshBounds(rootId, now)` | `ViewerSession.kt:4557` | The exact pose-aware bound of the root's rigged mesh, in the animesh's local space (the U-31 `riggedAttachmentBounds` shape). Null while the mesh has not arrived or the rig is unresolved — the shell draws the animesh unculled until then. |
| `ViewerSession.complexityFor(id)` / `controlAvatarComplexityFor(id)` | `ViewerSession.kt:4449,4452` | `complexityFor` falls back to the control-avatar map, so an animesh root's own total answers there too. Attached roots cost as control avatars (ARC +1250 base term + 1000 surcharge, goldens 2770) and join the owner's total; in-world roots carry their own control cost only. |
| `ViewerSession.renderDecisionFor(id, visibilityRank)` + `renderDecisionInputs` | `ViewerSession.kt:4490,4508` | The pure U-57 render decision, now with `isControlAvatar` (the id is the animesh root's full id) and the control-avatar complexity. The U-57 hiding modes exempt control avatars (`RenderAvatarFriendsOnly` "does not affect inworld control avatars (animeshes), nor self"). |
| `ObjectAnimation = high(30)` + decode arm | `net/Wire.kt`, `net/Messages.kt` | The pose feed: sender + animation list, keyed by the object id into the subject-generic `AnimationPlayer`. The shell never decodes it — the core feeds it. |

## The animation clock

The core's `animationNow()` is **private**
(`ViewerSession.kt:2861`): it counts from
`TimeSource.Monotonic` at `ViewerSession` construction
(`ViewerSession.kt:402`). Kotlin default arguments do not
cross into Swift, so `animeshPose` / `animeshBounds` must be
passed `now` explicitly — and the shell cannot read the
core's monotonic origin from outside. The bridge therefore
captures a wall-clock timestamp immediately before
constructing the `ViewerSession` and passes the interval
since then. That tracks the core clock to within the
sub-millisecond construction gap, plus any wall-vs-monotonic
drift over a long session (system clock steps). A pose sampled
with it is phase-correct to that drift — good enough to draw
with. The honest fix is a public core clock accessor (a
follow-up for the base, recorded here, not something the
shell can manufacture). The first Xcode build must pin the
approximation against a pose sampled at a known core time.

## iOS parameters honoured

- **Touch input:** no new touch surface in this chunk (the
  `allowLeftClick` enforcement — whether a tap on an animesh
  selects it — belongs to the renderer chunk's tap handling,
  not to a mouse-style left-click model).
- **Single-window phone/tablet:** the animesh surface lives
  entirely in the bridge; no window, scene, or multi-window
  behaviour is assumed (contrast macOS, which re-expresses
  this in its own shell).
- **Safe areas / notch:** no UI in this chunk; the settings UI
  and the warning-bar line (next chunk) inherit the login
  screen's safe-area layout.
- **Lifecycle:** animesh settings are per-account and survive
  disconnect (base KDoc); the bridge re-applies them at the
  next login. No background fetch of rigs is attempted — iOS
  may suspend the app, and rig resolution resumes on return.
  Background keepalive stays an open follow-up, not assumed.
- **Entitlements:** none custom. Preferences live in
  UserDefaults (same store as the login preferences); no
  Keychain use — no secret is involved.

## Renderer-side remainder (next chunk — NOT in this one)

Recorded here so the mirror is honest about what is still
open; none of it is claimed as done:

1. **Control-avatar draw** — sample `animeshPose` per frame
   for every root in `animeshSnapshot`, request rigs for the
   unresolved ones (`requestAnimeshRigsForUnresolved`), and
   draw the rigged mesh through the Filament-on-Metal world
   view when it lands.
2. **Animesh bounds culling** — use `animeshBounds` per root;
   null means draw unculled until the mesh/rig arrives.
3. **Settings enforcement** — `allowLeftClick` gates tap
   selection on animesh; `maxLegalOffset` / `maxLegalSize`
   clamp the rendered position/bound (official viewer
   behaviour, F58.3); `debug` surfaces the debug overlay.
4. **Animesh UI** — the settings screen that edits
   `AnimeshPreferences` (via `updateAnimeshPreferences`) and
   any per-animesh affordance the design calls for.
5. **U-57 warning bar's animesh line** — the over-complexity
   warning bar (U-57 shell follow-up) gains a line per control
   avatar over the max-complexity cap, driven by
   `renderDecisionFor` / `controlAvatarComplexity` per root.
6. **Core follow-up** — a public animation-clock accessor so
   shells sample poses in the core's own time (see above).

## Verification performed (this sandbox)

- **Read-only base review:** every base symbol above was read
  in the base-seed tree at local HEAD `9942442` (file + line
  pinned in the table); the U-58 landing record
  (`docs/WORK-QUEUE.md:1983–2045`) was read in full; no
  protocol behaviour was invented.
- **Swift review:** no Swift toolchain exists on this VM
  (`swift`/`swiftc`/`xcodebuild` all absent), so no compile was
  possible. The sources were checked by careful review: brace /
  paren / bracket balance by script on both Swift files,
  `Codable` synthesis for the four-field struct, the
  `UserDefaults` JSON round-trip shape, the Kotlin/Native
  call shapes (`Uuid.parse(text:)` nullable companion,
  `Long?` → `NSNumber?` with `.int64Value`, `Map` →
  `[String: JointPose]`, `List` → `[AnimeshObject]`, data-class
  constructors with all parameters explicit, `Unit`
  non-suspend calls direct, `Int` → `Int32` for the
  visibility rank). The pbxproj was checked structurally
  (all ids resolve, the new source is in the Sources phase).
- **Local OpenSim:** the grid was up (HTTP 404 on the root, as
  expected — the local OpenSim sends no 0x70, so the animesh
  store stays empty there; the negative case from the U-58
  live leg). No live-socket / MockGrid test was run (excluded
  by the brief); no session was established from Swift here.
- **Login screen untouched:** `LoginView.swift` was not
  modified — the start-at picker (Last location / Home) is
  intact.
- **Disk:** 55 GB free at start and end — at the floor; no
  downloads, no clones, no toolchain installs.

## Pending (needs real Apple tooling — Joe's call where)

1. Build the base XCFramework (`iosArm64` /
   `iosSimulatorArm64`) and confirm the framework module name
   and the exported `AnimeshSettings` / `AnimeshStore` /
   `AnimeshObject` / `ViewerSession` animesh signatures —
   including the `Uuid.parse`, `Long?` → `NSNumber?`,
   `Map`/`List` bridging, and `Uuid.description` pins flagged
   `TODO(first-Xcode-build)` in the code.
2. Confirm `animeshSettings` StateFlow observation from Swift
   (whether the shell reads the flow back, or push-only from
   the bridge is the settled shape).
3. Pin the shell-side animation clock against a pose sampled
   at a known core time; land the public core clock accessor
   in the base if the drift matters.
4. Run on the iOS Simulator against the local OpenSim (DEBUG
   grid): log in, confirm the settings push and the empty
   animesh snapshot (the grid sends no 0x70); then the
   renderer chunk's live animesh draw against a grid that
   does send 0x70.
