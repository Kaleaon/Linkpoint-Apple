// Linkpoint for iOS — session bridge to linkpoint-base.
//
// The bridge is the only file that talks to the base framework. It
// owns the login state machine (idle → working → connected, with
// needs-MFA and failed branches), the persisted login preferences,
// the install device id, and the MFA hash — mirroring Android's
// ViewerHost.login/logout shape (Linkpoint-Android
// ViewerHost.kt:66-100) in iOS parameters.
//
// BASE API SURFACE WIRED AGAINST (linkpoint-base, read-only;
// base-seed at local HEAD ab373ee, U-58 in flight — NOT modified):
// - app.linkpoint.core.login.Grid(key:label:loginUrl:) — constructed
//   directly here with the exact values from Login.kt's companion
//   (AGNI / ADITI / OSGRID / KITELY); the local-OpenSim entry is the
//   DEBUG-only grid the Android MOCK grid mirrors, pointed at the
//   host loopback the iOS Simulator shares with the Mac.
// - LoginRequest(grid:username:password:start:mfaToken:mfaHash:
//   deviceId:platformVersion:platform:) — `platform` is passed as
//   "iOS" and `platformVersion` as "iOS <systemVersion>".
//   Login.kt's KDoc is explicit: the "Android" default must NOT be
//   carried to Apple targets verbatim.
// - LoginClient.login(http:req:) — suspend; the raw password is
//   passed through and hashed inside the base (buildParams), which
//   truncates to 16 characters ONLY for Linden login servers
//   (LibreMetaverse parity, cross-proved live against the local
//   OpenSim Nov 28, 2026). The shell never hashes, never stores the
//   password.
// - LoginFailure(reason:code:mfaRequired:message:gridMessage:) —
//   `mfaRequired` drives the authenticator-code branch; `code` is
//   one of bad_credentials / already_logged_in / terms /
//   update_required / critical_message / account_disabled /
//   mfa_required / mfa_failed / login_failed.
// - LoginResult — agentId, sessionId, secureSessionId, circuitCode,
//   simIp, simPort, seedCapability, firstName, lastName, regionX/Y,
//   message, buddies, inventoryRootId, mfaHash, firstLogin (U-56).
// - ViewerSession(http:scope:) then connect(LoginResult) (suspend,
//   requires DISCONNECTED) and logout() (suspend, no-op when
//   DISCONNECTED). ConnectionState: DISCONNECTED / CONNECTING /
//   CONNECTED / LOGGING_OUT (Models.kt:99).
// - createHttp() — the Apple actual is CFNetwork-backed
//   (appleMain net/HttpCFNetwork.kt:266, `CFHTTPMessage` +
//   `CFReadStream`, replacing the NSURLSession design); no cookie
//   handling — CFHTTP streams keep no persistent cookie store.
// - U-58 animesh (base-seed local HEAD 9942442, remote 2fe32317,
//   LANDED — see docs/ANIMESH-IOS.md for the full table):
//   ViewerSession.animesh (AnimeshStore), animeshSettings
//   (StateFlow), setAnimeshSettings, requestAnimeshRig,
//   animeshPose / animeshBounds, complexityFor /
//   controlAvatarComplexityFor, renderDecisionFor. The detection
//   rule is the linkset root's 0x70 extended-mesh flag (single LE
//   U32); attached animesh roots cost as control avatars (ARC
//   +1250 base term + 1000 surcharge, goldens 2770) and the U-57
//   only-myself filter exempts them. The shell-side remainder
//   (control-avatar draw, bounds culling, settings enforcement,
//   animesh UI, U-57 warning bar's animesh line) is the next chunk.
// - E-3 punctual lights (base-seed local HEAD fa73026, U-60 in
//   flight — NOT modified; see docs/E3-PUNCTUAL-LIGHTS-IOS.md for
//   the full table): the base decodes only the PRESENCE of a
//   PARAMS_LIGHT block (`SimObject.hasLight`,
//   `ObjectDecoder.kt:235-239`) and has no light parameters yet, so
//   the shell keeps its own light registry (`updateLight` /
//   `nearbyLights` / `nearbyLightsFaded`) fed by the base E-3 port
//   when it lands. The Swift `LightParams` / `LightImageParams`
//   model, the pure `selectNearbyLights` resolver, and the
//   `NearbyLightFader` (LIGHT_FADE_TIME 0.2 s fade hysteresis, mirror
//   cycle 6) mirror the Android trunk (`LightParams.kt`, remote
//   e6774594 — fade hysteresis is NOT landed on Android yet).
//   The Filament light-entity mapping landed in mirror cycle 19
//   (`FilamentLights.swift` + `syncFilamentLights` /
//   `teardownFilamentLights` on this bridge, mirroring the
//   trunk's `FilamentLights.kt` + `WorldRenderer.syncLights`,
//   Android remote 022cacfc): the spec + sync decision exist;
//   the Filament view's real `LightManager` calls are the
//   remaining renderer piece. Spot shadows landed in mirror
//   cycle 25 (`SpotShadow.swift` + the bridge's `shadowDetail`
//   / `spotShadowWinners` + the sync's rebuild-on-flip, Android
//   remote 5c28af5b): the ≤ 2 winners are selected per frame and
//   ride on the create action as `castsShadow`; the prim/terrain
//   cast+receive flips are the world view's piece.
// - U-59 macros (base-seed local HEAD d28393d, remote e951b6f7,
//   LANDED — see docs/MACRO-IOS.md for the full table):
//   ViewerSession.macros (MacroEngine), macroSettings
//   (StateFlow), updateMacroSettings, runMacro / runMacroCommand,
//   MacroSettings / MacroSource / MacroRunResult / MacroError.
//   The DSL is one command per line (`say` / `whisper` / `shout`,
//   `im`, `teleport`, `home`, `sit`, `stand`, `moveitem`, `wait`,
//   `print`, `stop`) plus `on chat` / `on im` callbacks with an
//   optional `from` filter; no variables, conditionals, or loops.
//   The LSL channel is OFF by default (opt-in + prefix-gated).
//   The shell-side remainder this bridge carries: the
//   automation-script file store, the `/lua` console, and the
//   per-account settings — the macro actions themselves stay in
//   the core, reached only through runMacro / runMacroCommand.
// - Voice gate (base remote main 5569886f, LANDED — see
//   docs/VOICE-GATE-IOS.md for the full table): `ViewerSession.voice`
//   (VoiceController), `voice.availability` (StateFlow, driven by
//   `onRegionEntered` from SimulatorFeatures on every region entry),
//   `VoiceAvailability.fromFeatures` (null → Unknown, ANY non-null
//   map → WebRtc — explicit "webrtc", empty/absent VoiceServerType,
//   and legacy "vivox" alike; official viewer 26.5.1 removed Vivox
//   entirely). The strictness stays per-parcel at JOIN
//   (`VoiceChannelSession.join`, untouched — a parcel whose
//   ParcelVoiceInfo reports a non-WebRTC server type, or no channel,
//   refuses the join there). The shell mirrors the gate rule in
//   `VoiceGate.swift`, reads the live value through
//   `refreshVoiceAvailability()`, and surfaces it in the session UI
//   — it installs NO voice engine and joins NO channel (a join
//   without an engine throws "No voice engine installed").
// - U-60 text-only client mode (base-seed local HEAD a117d74,
//   remote b061ecda, LANDED — see docs/TEXT-MODE-IOS.md for the
//   full table): `TextModeSettings` (v1 file format, fail-safe
//   parse — the shell persists the core's text, not a second JSON
//   encoding), `ViewerSession.updateTextModeSettings`, and the
//   session verbs the text shell needs: touch / grab / move /
//   release (ObjectGrab 117 / GrabUpdate 118 / DeGrab 119,
//   libomv ClickObject shape), landmarks (CreateInventoryItem
//   305, AT/IT_LANDMARK 3, zero transaction id;
//   TeleportLandmarkRequest 65), animations + v2 gesture playback
//   (AgentAnimation High 5), plus the World-menu verbs the text
//   shell surfaces (sitOnGround / standUp / teleportHome). The
//   no-asset-fetch option gates DOWNLOADS only (D60.4): ObjectUpdate
//   still flows into the SceneStore and `nearby`, so the text shell
//   keeps its world model. The full native SwiftUI text shell is
//   the follow-up — this chunk is the settings mirror, the verb
//   adapter, and the verb UI over the connected session.
// - GPU texture memory eviction (design §6, mirror cycle 8 — see
//   docs/GPU-TEXTURE-EVICTION-IOS.md): the Android trunk's policy
//   (Linkpoint-Android remote main 158606e0, sessions 231/232/233)
//   mirrored in `TextureEviction.swift` — 256 MiB trunk default,
//   selectVictims oldest-first never-used-this-frame, exact
//   mip-chain byte sums — plus the `GpuTextureStore` accounting
//   layer this bridge owns (`textureStore`, `textureCount` /
//   `textureBytesUsed` diagnostics, cleared on logout). The
//   viewer does NOT evict whole textures (it sheds mips — see the
//   file header for the traps); the trunk deviation stands. iOS
//   adds `didReceiveMemoryWarning` as a second eviction trigger
//   and never does background texture work.
// - Mesh LOD policy (design §6, mirror cycle 13 — see
//   docs/MESH-LOD-IOS.md): the Android trunk's policy
//   (Linkpoint-Android remote main 122e8a05, sessions 234/235)
//   mirrored in `MeshLod.swift` — the pure `MeshLod` resolver
//   (tan formula + 0.01 rounding + thresholds {0.03, 0.06, 0.24,
//   3.0}, RenderVolumeLODFactor 1.0, no hysteresis) + the
//   `MeshLodStore` fetcher/selection shape (per-(asset, LOD)
//   decoded cache, download-once bookkeeping, per-LOD failure
//   reporting, draw-signature LOD term). The actual download /
//   decode lives in the base (`LlMesh.decode`, preferred-first
//   order); the store holds ids + LOD names + decode metadata
//   until the XCFramework exposes a Swift-callable mesh fetcher.
//   The Filament mesh-LOD switch is the renderer remainder.
//   LOD UI (design §6, mirror cycle 14 — see docs/LOD-UI-IOS.md):
//   the Settings LOD section + debug overlay from `lod-ui-spec.md`
//   — `LodPreferences` (renderVolumeLodFactor / drawDistance /
//   showLodDebug, per-account store), `LodSettingsView`, and
//   `LodDebugOverlayView` over the renderer's snapshot. The overlay
//   is NOT attached to a live 3D view yet (no Filament world view)
//   and selection does not exist yet, so it shows "No selection"
//   and "—" until the renderer feeds a snapshot.
// - U-61 camera presets + LEAP-style camera API (base remote main
//   fe95aaba, LANDED — see docs/CAMERA-PRESETS-IOS.md for the full
//   table): `CameraPreset` / `CameraPresetSettings` /
//   `CameraState` (core/scene/Camera.kt), `LeapCameraApi`
//   (core/scene/LeapCamera.kt), and the session verbs
//   `cameraPresetSettings` / `cameraState` (StateFlows),
//   `updateCameraPresetSettings` / `loadCameraPresetSettings` /
//   `cameraPresetSettingsText`, `applyCameraPreset` /
//   `saveCameraPreset` / `deleteCameraPreset` /
//   `resetCameraPresets`, `updateCameraState`, `leapCameraReply` /
//   `dispatchLeapCamera` (ViewerSession.kt:2097-2206). The shell
//   mirrors the preset values + resolve math in
//   `CameraPresets.swift`, persists the per-account
//   `# linkpoint-camera-presets v1` file
//   (`CameraPresetStore.swift`), and drives the live camera through
//   the bridge. The camera floater (zoom + FoV sliders as preset
//   editors, pose readout, mode row) landed in mirror cycle 11 in
//   `CameraView.swift`; the LEAP transport does not exist in core
//   or here.
// - Retry-teleport race hardening (mirror cycle 15, base/Android
//   remote main 37e6d3af — see docs/TELEPORT-SESSION-IOS.md):
//   the teleport-attempt epoch guard (`TeleportSession.swift` —
//   `TeleportSessionState.attemptId`, guarded `failTeleportSession`,
//   synchronous disconnected `retryTeleport`) as a pure-Swift
//   shell-side mirror. The bridge stamps the mirror when
//   `teleportHome` / `teleportToLandmark` is invoked and exposes it
//   as `teleportSession`; the core's `teleportSession` StateFlow is
//   observed through `refreshTeleportSession()` (mirror cycle 17 —
//   the core flow exists on remote linkpoint-base main b23b359b,
//   ViewerSession.kt:135-136; the s236 epoch guard does NOT exist
//   in the core yet, so an observed core state carries attemptId 0
//   — see `teleportSessionState(from:)`). The mirror tracks the
//   shell's own attempts; the progress sheet
//   (`TeleportProgressView.swift`, mirror cycle 17) renders it.
// - U-62 parcel/group voice moderation + AI noise suppression
//   (base remote main 17c9be78, LANDED — see
//   docs/VOICE-MODERATION-IOS.md for the full table):
//   `VoiceModeration.isNearbyChatModerator` over
//   `ViewerSession.moderationContext()` (WebRTC region + spatial
//   channel only + voice-connected; restricted parcel → owner with
//   `GP_SESSION_MODERATOR` 1<<37, else estate manager / region
//   owner; parcel flags 1<<29 / 1<<30), the four
//   `VoiceController.moderateMute/Unmute/MuteAll/UnmuteAll` verbs
//   (fire-and-forget cap POSTs, result over SLData `"m"` frames),
//   `VoiceController.participants` (level / speaking / muted — the
//   muted flag conflates moderator mute with the personal-mute
//   echo, K3), `VoiceEvent.SelfModeratorMuted` + PTT cut (unmute
//   never re-enables the mic), `VoiceProcessingSettings` (echo /
//   AGC / noise 0..4, viewer defaults 1/1/4, `#
//   linkpoint-voice-processing-settings v1` file) and
//   `ViewerSession.trustRankFor` (display badge + local defaults,
//   never moderation power). The shell mirrors the predicate, the
//   settings format and the rank model in
//   `VoiceModeration.swift`, persists the core's v1 text per
//   account (`VoiceProcessingSettingsStore.swift`), and renders the
//   moderation menu + self-mute banner + settings section in
//   `VoiceModerationView.swift`. The engine APM is U-32's half
//   (Apple VoiceProcessingIO) — never faked here. The
//   `SelfModeratorMuted` event arrives over the core `events` flow
//   (replay=0 — the collector must subscribe before the emission,
//   O355.5); the bridge carries a `noteSelfModeratorMuted` feed
//   point for it until a Swift-side flow collector lands
//   (TODO(first-Xcode-build)).
//
// - U-68 movement prediction + remote interpolation (mirror cycle
//   23, over the Windows session-179 spec — see
//   docs/MOTION-INTERPOLATION-IOS.md for the full table):
//   forward extrapolation (dead reckoning) from the last update
//   with a phase-out — the five viewer-named settings with their
//   shipped defaults (VelocityInterpolate 1, PingInterpolate 0,
//   InterpolationTime 3, InterpolationPhaseOut 1,
//   RegionCrossingInterpolationTime 1), the intended mapping
//   (taper from 1 s, stop at 3 s — D-U68-1, never the shipped
//   viewers' crossed assignment), and one `lp_motion_tick()` per
//   rendered frame (no `now` argument — the core owns the clock,
//   D-U68-7). The shell mirrors the predict / ping-advance /
//   phase / scope-guard formulas in pure Swift
//   (`MotionInterpolation.swift`), renders the visible-but-
//   disabled MOTION SMOOTHING sub-section in
//   `MotionInterpolationView.swift` (M2: no file written, no save
//   claim), and carries the tick seam in `requestMotionTick()`
//   below. No U-68 surface exists in linkpoint-base yet, so the
//   seam reports `.pendingBase` and ticks nothing — never a faked
//   live tick. Own avatar stays server-echo-only, ever.
//
// - U-69 smooth asset streaming, priority + LOD, STREAMING half
//   (mirror cycle 28, over the Windows session-180 spec — see
//   docs/ASSET-STREAMING-IOS.md for the full table): priority IS
//   on-screen pixel area with boost classes ON_DEMAND > AVATAR >
//   UI > WORLD (D-U69-1, shell-side labels until the landing pins
//   the official `EBoostLevel` enum); the Diagnostics STREAMING
//   detail card ([NET-03-STRM], polled 1 s, 0 events) + the
//   Settings NETWORK and Cache pointer rows in
//   `AssetStreamingView.swift`; the frame-budget pump shares one
//   per-frame tick with U-68 (`requestStreamingTick()` below);
//   on-demand fetch is textures-only, capped at 1 of the
//   texture gate's 2 slots (`fetchTextureNow(_:)` below).
//   No U-69 surface exists in linkpoint-base yet (fetchers FIFO
//   and priority-free, F342.6), so the snapshot stays nil, the
//   tick reports `.pendingBase`, and on-demand returns
//   `.unsupported` — never a faked live queue. The LOD half is
//   NOT this piece (mirror cycles 13/14). The §8 C-ABI names
//   (`lp_streaming_json`, `lp_streaming_capabilities_json`,
//   `lp_streaming_fetch_now`, `lp_streaming_tick`) are proposals
//   only — nothing frozen (freeze firm 152; proposed max 163).
//   F-C28-6: the header draft now carries the U-69 streaming
//   section (sibling cycle-28 agent, linux-seed working tree,
//   `include/linkpoint_base.h:5961+`, uncommitted) — the spec's
//   §8 "0 stream hits" pin is stale as of this cycle. The
//   section adds seven pure-function declarations beyond §8;
//   their arithmetic agrees with `AssetStreaming.swift`
//   (T1–T7); the header returns -1 for invalid inputs where
//   the Swift model clamps (convention difference, no
//   behavioural conflict — the shell never passes invalid
//   inputs).
//
// - U-63 i18n — English / French / Japanese UI (mirror cycle
//   24, over the landed core — remote main `b72d1104`, record
//   `765ee1ff`): the 346-key inventory (`StringKeys` /
//   `StringsTable`, en/fr/ja complete, variable parity asserted
//   by the generator) as `Localizable.xcstrings` (generated by
//   `cycle24-ios-u63-xcstrings.py` from the pinned commit —
//   never hand-transcribed) + the Language sheet (picker:
//   System default / English / Français / 日本語, + the
//   share-with-scripts toggle) over the core
//   `LanguagePreference` (`# linkpoint-language-preference v1`,
//   per-account file) + `LanguageResolver` (the Aurora ladder:
//   exact → parent → same-language region → English; zh-CN →
//   zh-Hans, zh-TW → zh-Hant, pt-PT reads pt-BR, no/nn → nb)
//   + the `UpdateAgentLanguage` POST (`{language,
//   language_is_public}`, grid code = first subtag) on login /
//   region change / preference change + the EXT-8308 purge
//   flag. The shell mirrors the preference + the ladder in
//   pure Swift (`LanguagePreference.swift` — `*Value` suffix
//   per the collision rule, `toBase()` for the core call),
//   persists the core's v1 text per account
//   (`LanguagePreferenceStore.swift`), and renders the picker
//   in `LanguageSettingsView.swift`. The 40 core-routed
//   emission sites (`t()` call sites in `ViewerSession`) reach
//   the iOS UI through the existing surfaces — teleport
//   progress (`TeleportProgressView.statusText`), the connected
//   view's notice lines, and the Text Mode verb errors — see
//   docs/I18N-IOS.md for the site-to-surface table; the iOS
//   shell has no general `ViewerNotice` consumer yet, so a
//   notice whose surface does not exist yet is listed there,
//   never silently dropped. fr/ja are the core's hand-written
//   first-pass (D63.5), consumed verbatim — never
//   re-translated here. No German, no appearance-parameter
//   names, no EventQueue error strings: follow-ups, not this
//   chunk. The push seam is LIVE (the core surface landed),
//   not `.pendingBase` — but its exact Kotlin-export
//   spellings are TODO(first-Xcode-build) pins, and the POST
//   returns false on OpenSim (no cap offered) by design.
//
// - LANGUAGE section spec (U-63 shell layer, mirror cycle 27,
//   over the Windows session-184 spec — see
//   docs/LANGUAGE-SECTION-IOS.md): the cycle-24 sheet becomes
//   a staged-Apply section (D-LANG-3 — its own Apply button,
//   write-then-update, never piggybacked on any SAVE CHANGES;
//   a failed file write stops before the session value
//   changes), live switch with no restart (D-LANG-4 — the app
//   renders catalogue strings in the resolved language via
//   `.environment(\.locale)` at the root; the Language sheet
//   is the first catalogue-rendered surface), the pre-login
//   rule (D-LANG-5 — system language until an account is
//   chosen; the remembered account's stored preference governs
//   before login; a pre-login Apply with no remembered account
//   stages a pending value the next login applies), the
//   purge-flag pending line (D-LANG-6 — the flag now survives
//   until the next login, when the no-op purge clears it),
//   no login-screen row (D-LANG-8 — the login screen carries
//   only a Language navigation button, never the picker),
//   `{name}` substitution shell-side (D-LANG-9), never
//   re-translate fr/ja (D-LANG-10). The public-only flip
//   re-POST (D-U63-C4) was already covered in cycle 24 —
//   `pushAgentLanguage` runs on every apply, not only on a
//   resolved-language change — verified live this cycle, not
//   duplicated.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Kotlin suspend functions are exported to
// Swift as methods taking a completion handler; data-class
// constructors lose their default arguments, so every parameter is
// passed explicitly above. Unit-returning suspend functions
// (connect, logout) export a completion handler carrying only the
// error — no result parameter. The framework module name below follows
// the KMP default from the base's rootProject.name
// ("linkpoint-base" → linkpoint_base); if the base sets an explicit
// binaries.framework baseName, this import changes to match. The
// LoginFailure cast in the completion handler is the one error
// passthrough to pin against the built framework. None of this has
// been compiled here — there is no Xcode on this VM.
//
// iOS parameters honoured:
// - Touch-first: no keyboard/mouse assumptions anywhere; the view
//   layer (LoginView) carries the touch targets.
// - Credentials: the password is never stored. The install device id
//   (hashed into id0/mac by the base, never sent raw) and the MFA
//   hash live in the Keychain (default access group — no custom
//   entitlements needed for v1). The remembered name, grid key and
//   start location live in UserDefaults.
// - Lifecycle: scenePhase changes are observed; the session is not
//   torn down on backgrounding (no UIBackgroundModes declared —
//   see LinkpointApp.swift).

import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit
import UserNotifications

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64. Default KMP naming from
// rootProject.name "linkpoint-base" gives linkpoint_base.
import linkpoint_base

/// The login state machine, mirroring Android's LoginUi
/// (Idle / Working / NeedsMfa / Failed) plus the connected and
/// recoverable disconnected states.
enum LoginState: Equatable {
    case idle
    case working
    case needsMfa(message: String)
    case failed(message: String)
    case connected(ConnectedSession)
    case disconnected(DisconnectedSession)

    var attemptPhase: LoginAttemptPhase {
        switch self {
        case .idle:
            return .idle
        case .working:
            return .working
        case .needsMfa:
            return .needsMfa
        case .failed:
            return .failed
        case .connected, .disconnected:
            return .connected
        }
    }
}

/// Recoverable disconnected session state shown when iOS suspends
/// the app and the UDP circuit expires. Keeps the connected shell
/// mounted while presenting a localized reconnect banner.
struct DisconnectedSession: Equatable {
    let session: ConnectedSession
    let reasonKey: String?
    let isReconnecting: Bool
    let needsPassword: Bool
    let needsMfa: Bool
    let errorMessage: String?
}

/// What the connected screen needs from a LoginResult. The full
/// result (circuit, seed capability, inventory skeleton) stays with
/// the ViewerSession inside the bridge.
struct ConnectedSession: Equatable {
    let agentId: String
    let sessionId: String
    let displayName: String
    let regionName: String?
}

/// One known animesh root as the SwiftUI layer sees it (U-58): the
/// control avatar's identity is the root's full id as a string, plus
/// the linkset root's local id and whether its rig fetch has settled.
/// The base `AnimeshObject` stays behind the bridge; the renderer
/// chunk consumes this shape and never touches `Uuid` directly.
struct AnimeshControlAvatar: Identifiable {
    /// The animesh root's full id (canonical UUID string).
    let id: String
    /// The linkset root's local id in this region.
    let rootLocalId: Int64
    /// True once the rig fetch has settled (with or without a
    /// binding) — the shell must not ask for the rig again.
    let rigResolved: Bool
}

/// One scene object as the text-mode view sees it (U-60): the
/// region-local id the touch/grab verbs take, the full id the move
/// verb takes, and the two flags the view shows. NO NAME — an
/// ObjectUpdate carries no object name, so the view lists local ids
/// and never invents one. The base `SimObject` stays behind the
/// bridge; the text view consumes this shape and never touches
/// `Uuid` directly.
struct TextModeObject: Identifiable {
    /// The object's region-local id — the touch/grab/release key.
    let localId: Int64
    /// The object's full id (canonical UUID string), or nil until
    /// a full update arrives — the move verb needs this.
    let fullId: String?
    /// True for avatar objects (pcode AVATAR).
    let isAvatar: Bool
    /// True when the linkset root carries the 0x70 animesh flag.
    let isAnimeshRoot: Bool

    var id: Int64 { localId }
}

/// One landmark as the text-mode view sees it (U-60): the inventory
/// item id the teleport verb takes, plus the name the view shows.
/// The base `InventoryItem` stays behind the bridge.
struct TextModeLandmark: Identifiable {
    /// The landmark's inventory item id (canonical UUID string).
    let id: String
    /// The landmark's inventory name.
    let name: String
}

/// One gesture as the text-mode view sees it (U-60): the inventory
/// item id the play verb takes, plus the name the view shows. The
/// base `InventoryItem` stays behind the bridge; the v2 asset is
/// never re-parsed on this side — the core's `GesturePlayer` owns
/// playback.
struct TextModeGesture: Identifiable {
    /// The gesture's inventory item id (canonical UUID string).
    let id: String
    /// The gesture's inventory name.
    let name: String
}

/// One animation as the text-mode view sees it (U-60): the
/// inventory item id the start/stop verbs take, plus the name the
/// view shows. The base `InventoryItem` stays behind the bridge.
struct TextModeAnimation: Identifiable {
    /// The animation's inventory item id (canonical UUID string).
    let id: String
    /// The animation's inventory name.
    let name: String
}

/// One macro run's result as the SwiftUI layer sees it (U-59):
/// the outcome in words, the steps the watchdog counted, the
/// `print` log in order, and the first error — if any — as plain
/// text carrying its line number. The base `MacroRunResult` stays
/// behind the bridge; the console consumes this shape and never
/// touches `MacroError` directly.
struct MacroRunSummary {
    /// "completed", "stopped", or "failed".
    let outcomeText: String
    /// Steps spent against the run's budget (D59.4).
    let stepsUsed: Int
    /// The run log (`print` lines + engine diagnostics), in order.
    let logLines: [String]
    /// The first error as human-readable text with its line number
    /// (e.g. "line 3: unknown command 'dance'"), or nil when the
    /// run had no error.
    let errorText: String?
}

/// One registered `on chat` / `on im` callback as the console shows
/// it (U-59): the kind, who it listens to, the command word it
/// runs, and which source registered it. The base `MacroCallback`
/// stays behind the bridge.
struct MacroCallbackSummary: Identifiable {
    /// "chat" or "im".
    let kind: String
    /// "from <uuid>" or "from anyone".
    let fromText: String
    /// The command word (`say`, `teleport`, …) — the first word of
    /// the callback's command, taken from its description.
    let commandWord: String
    /// The registering source in words ("console", "automation
    /// script", "chat line", "UI", "LSL", "D-Bus").
    let sourceText: String
    /// Stable row identity: kind + from + command word.
    var id: String { "\(kind)|\(fromText)|\(commandWord)" }
}

@MainActor
@Observable
final class SessionBridge {
    /// The App Store update controller (mirror cycle 76): the
    /// throttled launch check + the Settings manual check + the
    /// "Open App Store" hand-off. Owned by the bridge so both the
    /// root gate alert and the Updates sheet read the same state.
    /// iOS has no in-app installer — see docs/SELF-UPDATE-IOS.md.
    let updates = AppUpdateController()
    /// Serializes root App Store update alerts and LoginView post-crash
    /// sheets so only one launch modal displays at a time.
    let launchModals = LaunchModalCoordinator()
    /// Single-source wearables & COF coordinator shared by
    /// `OutfitsView` and `InventoryView`. Holds `self` weakly via
    /// `WearablesTransport` so there is no retain cycle.
    @ObservationIgnored lazy var wearablesController: WearablesController = WearablesController(transport: self)
    private(set) var state: LoginState = .idle
    /// Plain-language disconnect notice surfaced on the login screen
    /// when foreground reconciliation detects that a backgrounded
    /// session died or expired.
    private(set) var sessionDisconnectNotice: String?
    private(set) var backgroundSessionSettings: BackgroundSessionPolicy.Settings = BackgroundSessionSettingsStore.load()
    private(set) var isAutoReconnecting = false
    private(set) var reconnectingStatusText = BackgroundSessionPolicy.statusReconnecting
    private(set) var reconnectingAttempt = 0
    private(set) var lastGridKey: String
    private(set) var rememberedName: String
    private(set) var rememberName: Bool
    private(set) var startLocation: String
    /// The graphics render preferences for the logged-in account
    /// (mirror cycle 116 — the render-settings half of trunk
    /// `6bb511b5`): trunk defaults until a session loads the
    /// account's stored values. The settings UI that edits these
    /// is `GraphicsSettingsView`.
    private(set) var graphicsRenderPreferences: GraphicsRenderPreferences = .default
    /// The selected 3D rendering backend (mirror cycle 177, trunk
    /// `24c0ee3d`): full Metal by default; Reduced Metal when the
    /// user picks it or the probe falls back. Derived from the
    /// stored `renderBackendKey` on login; the settings UI changes
    /// it through `setRenderBackend`.
    private(set) var renderBackend: RenderBackend = .default
    /// Live 3D render engine capability probe & full-Metal ->
    /// Reduced-Metal auto-fallback state (the trunk's
    /// `renderBackendStatus`). Initialized from the live device
    /// probe; the renderer leg reports runtime init failures
    /// through `updateRenderBackendStatus`.
    private(set) var renderBackendStatus: RenderBackendStatus = RenderBackendStatus.initial(
        requested: .default, capability: RenderBackendProbe.detectMetalCapability())
    /// The DeltaFPS adaptive-quality session (mirror cycle 142, pc
    /// `be19cf5b` slice 5): the PC `SessionWindow`'s nullable
    /// `adaptiveQuality` controller, armed from the stored
    /// preferences. Nil controller while the opt-in is off.
    let adaptiveQualitySession = AdaptiveQualitySession()
    /// One line for the Graphics settings status line — the
    /// session's state ("off", "on — ceiling Mid, waiting for
    /// frame-rate samples", "stepped down to Low-Mid …"). Updated
    /// whenever the session arms or a step applies; it NEVER
    /// reports a frame rate, because nothing feeds one yet.
    private(set) var adaptiveQualityStatus: String = "Adaptive quality off"
    /// The animesh preferences for the logged-in account (U-58):
    /// viewer defaults until a session loads the account's stored
    /// values. The settings UI that edits these is a later chunk.
    private(set) var animeshPreferences: AnimeshPreferences = .default
    /// The macro preferences for the logged-in account (U-59):
    /// viewer defaults until a session loads the account's stored
    /// values. The `/lua` console edits these (see MacroConsoleView).
    private(set) var macroPreferences: MacroPreferences = .default
    /// The text-mode preferences for the logged-in account (U-60):
    /// viewer defaults until a session loads the account's stored
    /// values. The text-mode view edits these (see TextModeView);
    /// the stored value is the core's v1 text, not JSON — see
    /// TextModePreferences.swift for why.
    private(set) var textModePreferences: TextModePreferences = .default
    /// The camera preset settings for the logged-in account (U-61):
    /// viewer defaults (Rear View active, no customs) until a
    /// session loads the account's stored file. The camera view
    /// edits these (see CameraView); the stored value is the core's
    /// `# linkpoint-camera-presets v1` text — see
    /// CameraPresets.swift for why the file, not JSON, is the store.
    private(set) var cameraPresetSettings: CameraPresetSettingsValue = .default
    /// The glow / bloom preference (E-5, mirror cycle 45): the
    /// viewer's `RenderGlow`, persisted GLOBALLY — one fixed
    /// `linkpoint.glowOn` key, NOT per account (interim, scope
    /// UNDECIDED per O-LOD-UI-4). Loaded on login success (see
    /// `finishLogin`); the stored value survives logout. Not
    /// @Published — the `glowOn` flag below is the published
    /// face; the sheet edits through `setGlowOn(_:)`.
    /// (LANDING-NOTES step 2 said `= .glowDefault` — the staged
    /// `Glow.swift` spells the default `.default`; corrected here.)
    private(set) var glowPreferences: GlowPreferences = .default
    /// The live camera state as the core last reported it (U-61):
    /// the position/focus/fov the renderer drives from and the LEAP
    /// read-out reads from. Nil until a preset is applied or the
    /// live camera is driven — the core's default state (Rear View
    /// at the origin) is the fallback, never an invented position.
    private(set) var cameraState: CameraStateValue?
    /// The LEAP `getCamera` reply for the current camera state
    /// (U-61): position, rotation, fov, focus — read-only, rebuilt
    /// by `refreshCameraState()` from `cameraState`. Nil while
    /// there is no camera state to report.
    private(set) var leapCameraReply: LeapCameraReply?
    /// The Director track being edited / played (U-66, mirror
    /// cycle 33): the shell's Swift mirror of the core track
    /// (`DirectorTrackValue`). Nil while no track is loaded —
    /// track editing works offline, capture / playback need a
    /// session (a live camera to capture from and to drive).
    private(set) var directorTrack: DirectorTrackValue?
    /// The account's saved Director track names, alphabetical
    /// (DirectorStore). Empty while logged out or with no files.
    private(set) var directorTrackNames: [String] = []
    /// The Director playback state (U-66): idle / delay / playing /
    /// stop-hold / end-hold, published by the player on every
    /// play / stop / scrub / tick.
    private(set) var directorPlaybackState: DirectorPlaybackStateValue = .idle
    /// The Director playhead in track seconds, published by the
    /// player on every scrub / tick.
    private(set) var directorPlayheadSeconds: Double = 0.0
    /// The last RLVa gate denial reason (D66.8), or nil. Shown as
    /// the denial banner in the Director sheet; cleared by
    /// `directorClearDenial()`.
    private(set) var directorDenial: String?
    /// The current track's validation errors (live — every edit
    /// re-validates). The file is written by Save only when this
    /// list is empty.
    private(set) var directorValidationErrors: [String] = []
    /// True while the recorder seam is capturing (U-66 recorder
    /// UI): the playback clock runs and the frame index is live.
    /// There is no encoder in this build — see DirectorViews.
    private(set) var directorIsRecording: Bool = false
    /// The recorder seam's frames per second (24 / 30 / 60).
    private(set) var directorRecordFps: Int = 30
    /// Undo / redo availability for the Director track (100 steps,
    /// bridge-owned).
    private(set) var directorCanUndo: Bool = false
    private(set) var directorCanRedo: Bool = false
    /// Bug reporting (mirror cycle 35): the queued reports for
    /// the Bug reports sheet, oldest first, re-read from
    /// `bug-reports/` whenever the sheet appears or a capture /
    /// flush lands. Empty until the first capture — the shell
    /// never invents reports.
    private(set) var diagnosticsPendingReports: [BugReport] = []
    /// The queued-report count (files on disk + the in-memory
    /// fallback for failed writes). The sheet's "Send now" button
    /// disables on 0.
    private(set) var diagnosticsPendingCount: Int = 0
    /// The last flush outcome in one human line ("Sent 2
    /// report(s)", "Send failed — 1 report(s) still queued",
    /// "Nothing to send", "Never flushed").
    private(set) var diagnosticsLastFlush: String = "Never flushed"
    /// The pending post-crash prompt (mirror cycle 84, PR #20):
    /// the first unacknowledged CRASH-kind report in the queue,
    /// re-read with the rest of the diagnostics state. LoginView
    /// shows the CrashDetectedDialog sheet over it; nil means
    /// no popup this launch.
    private(set) var diagnosticsPendingCrashPrompt: BugReport?
    /// How many CRASH-kind reports are queued — the login
    /// screen's "Send bug report (N saved)" count (PR #20).
    private(set) var diagnosticsCrashCount: Int = 0
    /// Ids already sent to GitHub (persisted reviewed/sent
    /// lists, D84.2) — the Bug reports sheet badges them "Sent".
    private(set) var diagnosticsSentReportIds: [String] = []
    /// The auto-send toggle (default ON, Joe's order) — viewer-wide,
    /// read from DiagnosticsSettings at launch, written on flip.
    private(set) var diagnosticsAutoSend: Bool = DiagnosticsSettings.autoSend
    /// The endpoint override text (empty = the Vercel default) —
    /// viewer-wide, read from DiagnosticsSettings at launch.
    private(set) var diagnosticsEndpointOverride: String = DiagnosticsSettings.endpointOverride
    /// Layout packs + theme (mirror cycle 35): the current layout
    /// pack key + colour pack key, published so ContentView's theme
    /// environment re-resolves live on every tap. Defaults are
    /// polished / ink (Android's defaults); a remembered account's
    /// stored appearance governs from launch, a logged-in account's
    /// from login.
    private(set) var appearanceLayoutKey: String = AppearanceValue.default.layoutKey
    private(set) var appearancePaletteKey: String = AppearanceValue.default.paletteKey
    /// Whether Liquid Glass AGSL refractive shaders, frosted blur, and animated silk-wave effects are enabled for this account — the Android `ViewerHost.glassEffectsEnabled` (ViewerHost.kt:346-348). Default true, matching Android; a remembered account's stored value governs from launch, a logged-in account's from login.
    private(set) var glassEffectsEnabled: Bool = AppearanceValue.default.glassEffectsEnabled

    @ObservationIgnored private var themeCache = LinkpointThemeCache()

    /// The resolved theme for the current keys — cached and updated
    /// only when `appearanceLayoutKey`, `appearancePaletteKey`, or
    /// `glassEffectsEnabled` changes.
    private(set) var appearanceTheme: LinkpointTheme = LinkpointTheme.default
    /// The region's voice gate state (voice gate, base 5569886f):
    /// what the session UI shows — voice available (WebRTC),
    /// status unknown, or unavailable with a reason. Starts
    /// `.unknown` and is refreshed from the core's
    /// `voice.availability` flow (see `refreshVoiceAvailability`).
    /// `.webRTC` means the gate ALLOWS voice; live call state is
    /// published separately via `voiceSessionState` and `microphoneMuted`.
    private(set) var voiceAvailability: VoiceAvailability = .unknown
    /// Live WebRTC voice call state, driven by `session.voice.state`
    /// and the installed `IosWebRtcVoiceEngine`.
    private(set) var voiceCallState: VoiceCallState = .idle
    /// Computed alias for `microphoneMuted` (single source of truth).
    var voiceMicrophoneMuted: Bool { microphoneMuted }
    /// Single source of truth for local microphone mute state
    /// (`VoiceParityPolicy.initialMicrophoneMuted`). Observed by all voice
    /// controls — never duplicated in per-view `@State`.
    private(set) var microphoneMuted: Bool = VoiceParityPolicy.initialMicrophoneMuted
    /// Current lifecycle state of the active voice channel session.
    private(set) var voiceSessionState: VoiceSessionStateValue = .idle
    /// Last voice join/connection failure reason, if any.
    private(set) var voiceFailureMessage: String?
    /// Whether the user is actively holding push-to-talk.
    private(set) var isPushToTalkActive: Bool = false
    /// True when the user joined voice without microphone permission
    /// (listen-only fallback per `WebRtcAdapterContract.listenOnlyWithoutMicrophone`).
    private(set) var voiceListenOnly: Bool = false
    /// True while `AVAudioSession` reports an active audio interruption.
    private(set) var voiceAudioInterrupted: Bool = false

    @ObservationIgnored private let voiceCoordinator = VoiceParityCoordinator()
    @ObservationIgnored private var voiceCollectorTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var voiceSpatialTickTask: Task<Void, Never>?
    @ObservationIgnored private var voiceGridKey: String?
    @ObservationIgnored private var lastObservedRegionHandle: Int64?
    @ObservationIgnored private var lastObservedParcelLocalId: Int?
    @ObservationIgnored private var voiceCameraForward: VoiceParityPolicy.Vec3?
    /// Whether the local user may moderate nearby (spatial) voice
    /// right now (U-62): the core's `isNearbyChatModerator` over the
    /// core's `moderationContext()`, re-read fresh whenever the
    /// moderation sheet appears and after every moderation action
    /// (D-VMM-6). False while disconnected or while the context is
    /// unavailable — never faked, never cached at login.
    private(set) var isVoiceModerator: Bool = false
    /// The current-region voice participants (U-62): the spatial
    /// channel's rows, from `voice.participants`. Empty until a
    /// voice session joins — the shell never invents participants.
    private(set) var voiceParticipants: [VoiceParticipantRow] = []
    /// The voice-processing settings for the logged-in account
    /// (U-62): viewer defaults until a session loads the account's
    /// stored file. The settings UI edits these (see
    /// VoiceModerationView); the stored value is the core's v1
    /// text, not JSON — see VoiceProcessingSettingsStore for why.
    private(set) var voiceProcessingSettings: VoiceProcessingSettingsValue = .default
    /// Whether a moderator currently has the local user muted (U-62):
    /// the last `VoiceEvent.SelfModeratorMuted` value. The core cut
    /// the microphone on mute; it never re-enables it on unmute.
    private(set) var selfModeratorMuted: Bool = false
    /// The self-mute notice waiting to be shown (U-62): set by the
    /// `SelfModeratorMuted` feed point, dismissed by the sheet.
    /// Nil when no notice is waiting.
    private(set) var selfModeratorMutedNotice: String?
    /// The last moderation action's report (U-62, D-VMM-7): the
    /// success line or the failure reason. Nil until the first
    /// action. The row tag updates when the `"m"` echo arrives —
    /// not before; this line is the invocation report, never a
    /// confirmation of effect.
    private(set) var voiceModerationStatus: String?
    /// Whether a WebRTC voice channel is currently connected.
    var voiceConnected: Bool { voiceSessionState == .connected }
    /// Whether a WebRTC voice join is currently in progress.
    var voiceConnecting: Bool { voiceSessionState == .connecting }
    /// True when iOS microphone permission was denied on join.
    private(set) var voiceMicrophonePermissionDenied: Bool = false
    /// Active voice channel spec (`.local` spatial or `.multiagent` group), or nil.
    private(set) var voiceActiveSpec: VoiceParityPolicy.Spec?
    /// Human-readable active voice channel label for `VoiceMixerView` and headers.
    private(set) var voiceChannelLabel: String = "Not connected"
    /// Last voice connection / permission status line for `VoiceMixerView`.
    private(set) var voiceStatusMessage: String?
    /// Per-speaker gain overrides keyed by canonical agent UUID string
    /// (0.0...2.0, default 1.0 = 100%). Applied server-side via `setPeerGain`.
    private(set) var voicePeerGains: [String: Float] = [:]
    /// Master audio toggles, volume levels, and spatial ears-at-camera setting
    /// for `SoundSettingsView` (`MoreScreen.sound`).
    private(set) var soundAudioSettings: SoundAudioSettings = SoundAudioSettingsStore.load()
    /// The recording-consent value for the logged-in account
    /// (U-67, mirror cycle 22), in consent terms: `true` means
    /// consent to be recorded (toggle OFF, the default), `false`
    /// means opted out (toggle ON). Stored per account by
    /// `RecordingConsentStore`; the session flag is the core's
    /// (B8.17, unlanded — the push seam reports `.pendingBase`
    /// until then). Never read as the opt-out directly — use
    /// `recordingConsentOptOut`, the single polarity mapping.
    private(set) var recordingConsent: Bool = RecordingConsent.defaultConsent
    /// The nearby avatars' recording-consent states (U-67, spec
    /// §3): the `lp_nearby_json` ride-home, self row only on
    /// SL/OpenSim until a distribution channel exists. Empty until
    /// the base half lands the field — the shell never invents
    /// rows, and an absent field is unknown, never fabricated.
    private(set) var nearbyRecordingConsent: [NearbyAvatarConsent] = []
    /// The last session-flag push attempt (U-67, spec §2.2).
    /// `.pendingBase` while B8.17 is unlanded — the stored value
    /// is re-pushed at the next login once the call exists.
    private(set) var recordingConsentPush: RecordingConsentPushResult = .noSession
    /// The motion-interpolation settings for the logged-in account
    /// (U-68, mirror cycle 23): the five viewer-named settings
    /// with their shipped defaults. M2: display values only — the
    /// Motion Smoothing sheet shows the defaults, no file is
    /// written, and no value is pushed to the core (no U-68
    /// surface exists in base yet). When the U-68 milestone lands,
    /// this loads the account's stored file at login and the
    /// sheet edits it live.
    private(set) var motionSettings: MotionInterpolationSettings = .default
    /// Whether motion interpolation is available (U-68, spec §4,
    /// D-U68-5): the single capabilities key
    /// `motion_interpolation`, `false` in M2 and `true` at the
    /// U-68 milestone with a live session. The five settings live
    /// or die together — no per-setting keys.
    var motionInterpolationAvailable: Bool {
        MotionInterpolation.capabilityAvailableInM2
    }
    /// The language preference for the logged-in account (U-63,
    /// mirror cycle 24): the saved catalogue code + the
    /// share-with-scripts flag + the EXT-8308 purge flag. The
    /// viewer defaults stand until a session loads the account's
    /// stored file. The Language sheet edits this (see
    /// LanguageSettingsView); the stored value is the core's v1
    /// text, not JSON — see LanguagePreferenceStore for why.
    private(set) var languagePreference: LanguagePreferenceValue = .default
    /// The accessibility settings for the logged-in account
    /// (U-74, mirror cycle 43): the five fields of the `# 
    /// linkpoint-accessibility-settings v1` format (text
    /// scale, colourblind preset, high contrast, reduce
    /// motion, captions mode). The viewer defaults stand
    /// until a session loads the account's stored file. The
    /// Accessibility sheet edits this (see
    /// AccessibilitySettingsView). No session push in v1 —
    /// the base half does not exist yet (D-A11Y-10).
    private(set) var accessibilitySettings: AccessibilitySettingsValue = .default
    /// The input remap table for the logged-in account
    /// (U-74, mirror cycle 43): diffs only against the
    /// WASD + QE fixture, all HOLD. The Remap editor edits
    /// this (see AccessibilityRemapView). The effect waits
    /// on the keyboard/controller input path.
    private(set) var remapTable: AccessibilityRemapTable = .default
    /// The world-input controller (mirror cycle 78): the
    /// hardware keyboard + gamepad binding model for the 3D
    /// world viewport (`WorldInputController` — the trunk's
    /// `WorldInput.kt` in iOS parameters). Owned here so
    /// the Controls sheet and the world view share one
    /// instance; the world view drives it through
    /// `WorldInputFocusController`, the Controls sheet edits
    /// its config (see `WorldInputSettingsView`). The
    /// config is per-account (see `worldInputAccount`).
    /// No session push — the axes feed the world view's
    /// movement dispatch when it lands, not the core.
    let worldInputController = WorldInputController()
    /// Viewport focus + pointer capture controller driving `worldInputController`.
    /// `viewportFocused` defaults `false` per D-WF-IOS-1.
    @ObservationIgnored lazy var worldInputFocusController = WorldInputFocusController(input: worldInputController)
    /// Live GameController adapter (O-U74-IOS-3) feeding
    /// `worldInputController` with connected gamepads, live visual-mapper
    /// state, press-to-rebind capture, and in-world stick/button inputs.
    @ObservationIgnored lazy var hardwareInputAdapter = WorldHardwareInputAdapter(controller: worldInputController)
    /// Shared `AVAudioSession` coordinator owned by the app shell.
    private let audioSessionCoordinator = AvAudioSessionCoordinator()
    /// Active iOS WebRTC voice engine installed on `session.voice.engine`.
    private var voiceEngine: IosWebRtcVoiceEngine?
    /// The live minimap snapshot (U-79, mirror cycle 44): the
    /// region, self position, markers, waypoint and vector-grid
    /// flag the Minimap strip + the text-mode MARKERS section
    /// render. Nil while disconnected — the views show the honest
    /// `Not connected` state instead. Refreshed by
    /// `refreshMinimap()` on appear + the 1 s poll (§4.7); a live
    /// StateFlow collector is the follow-up.
    private(set) var minimapSnapshot: MinimapSnapshot?
    /// The Omnifilter preferences for the logged-in account (U-65):
    /// viewer defaults (OFF, "Default" set, zero rules) until a
    /// session loads the account's stored values. The Message Rules
    /// sheet edits these (see OmnifilterSettingsView); the stored
    /// value is the Swift model's JSON, per account — see
    /// OmnifilterPreferences.swift for why the core's LLSD text is
    /// export/inspection only.
    private(set) var omnifilterPreferences: OmnifilterPreferences = .default
    /// The CmdLine preferences for the logged-in account (U-65):
    /// viewer defaults (ON, Firestorm's 20 shipped words) until a
    /// session loads the account's stored values. The Chat Commands
    /// tab edits these (see OmnifilterSettingsView); the stored
    /// value is the Swift model's JSON, per account — see
    /// CmdLinePreferences.swift.
    private(set) var cmdLinePreferences: CmdLinePreferences = .default
    /// The visible filter log for the live session (U-65): one row
    /// per rule action (drop / replace / auto-answer), newest last,
    /// capped at 200 rows by the core. Session-scoped — the core
    /// clears it on disconnect, and the shell clears its mirror on
    /// logout. Read by polling `session.filterLog.value` (the
    /// WinUI spec §4 pattern — no 1 Hz event flood, no new event
    /// kind); a live StateFlow collector is the follow-up.
    private(set) var filterLogEntries: [FilterLogEntryRow] = []
    /// The last agent-language push attempt (U-63): the result
    /// of posting `{language, language_is_public}` to the
    /// UpdateAgentLanguage cap. `.noCap` when the region does not
    /// offer the cap (OpenSim 0.9.3.0 offers it once requested —
    /// U-63 live leg) — the grid keeps the last language either way; the viewer still uses the pick.
    private(set) var languagePush: LanguagePushResult = .noSession
    /// The resolved UI language for the logged-in account
    /// (U-63): the core's `resolvedLanguage()` while a session
    /// is live, the Swift ladder's answer before login. The
    /// Language sheet shows this, never the raw stored code.
    var resolvedLanguageLabel: String {
        resolvedLanguageDisplay
    }
    /// The grid code of the resolved language (U-63): the first
    /// subtag (`zh-Hans` → `zh`) — what scripts compare with
    /// `llGetAgentLanguage`.
    var languageGridCode: String {
        LanguageResolverValue.gridCode(resolvedLanguageDisplay)
    }
    /// Whether the LANGUAGE section is live (D-LANG-7, mirror
    /// cycle 27): the single capabilities key `language`,
    /// `true` in M2. The shell-side map entry, following the
    /// `motion_interpolation` pattern — there is no
    /// `lp_language_capabilities_json` (D-U63-C3).
    var languageSectionAvailable: Bool {
        LanguagePreferenceValue.capabilityAvailableInM2
    }
    /// Whether a session is live right now — the Apply status
    /// line's grid line reads "The grid is told now." with a
    /// session, "The grid is told when you connect." without
    /// one (D-LANG-3 / spec §3).
    var hasLiveSession: Bool {
        session != nil
    }
    /// The app's UI locale (D-LANG-4, mirror cycle 27): the
    /// resolved language, so catalogue strings (`Text` with a
    /// Localizable key, `String(localized:)`) render in the
    /// language the preference names — live, no restart. The
    /// root view sets `.environment(\.locale, appLocale)`.
    /// Pre-login this is the system language (the preference
    /// is `.default` until an account is chosen — D-LANG-5);
    /// in-session it is the core's resolved language. The
    /// Language sheet is the first catalogue-rendered
    /// surface; the rest of the app's chrome is still
    /// hardcoded English literals (O-U63-5).
    var appLocale: Locale {
        Locale(identifier: resolvedLanguageDisplay)
    }
    /// The resolved language, from the core while a session is
    /// live, from the Swift ladder otherwise. Private — the
    /// view reads the label / grid code above.
    private var resolvedLanguageDisplay: String {
        if let session {
            return session.resolvedLanguage()
        }
        return LanguageResolverValue.resolve(
            languagePreference.language,
            systemLanguage: LanguageResolverValue.systemLanguageCode()
        )
    }
    /// The per-session GPU texture store (design §6, mirror cycle
    /// 8): the renderer's texture accounting + eviction policy.
    /// The store itself is not @Published — the diagnostics below
    /// are, refreshed by `refreshTextureDiagnostics()` after
    /// every store call the bridge makes.
    let textureStore = GpuTextureStore()
    /// Uploaded textures currently held, for diagnostics (mirrors
    /// Android `GpuTextures.textureCount`).
    private(set) var textureCount: Int = 0
    /// Exact GPU bytes currently held (mirrors Android
    /// `GpuTextures.textureBytesUsed`).
    private(set) var textureBytesUsed: Int64 = 0
    /// The per-session mesh LOD store (design §6, mirror cycle
    /// 13): the renderer's per-(asset, LOD) decoded-mesh cache +
    /// selection shape. The store itself is not @Published — the
    /// diagnostics below are, refreshed by
    /// `refreshMeshLodDiagnostics()` after every store call the
    /// bridge makes.
    let meshLodStore = MeshLodStore()
    /// `RenderVolumeLODFactor` (reconciled default 1.25x from
    /// `GraphicsRenderPreferences` / `WorldRenderOptimization`);
    /// kept synchronized with `graphicsRenderPreferences.lodFactor`.
    var lodFactor: Float = LodPreferences.defaultLodFactor
    /// Draw distance in metres — the trunk's distance cull
    /// (reconciled default 128 m from `GraphicsRenderPreferences` /
    /// `WorldRenderOptimization`). NOT lodFactor (K-LOD-2): it
    /// removes objects, lodFactor degrades them.
    var drawDistance: Int = LodPreferences.defaultDrawDistance
    /// Show the LOD debug overlay (default off). Shell-side state —
    /// the overlay is a shell rendering choice over renderer data,
    /// not a renderer mode.
    var showLodDebug: Bool = false
    /// The latest LOD debug snapshot the renderer reported, or nil
    /// before the first frame — the overlay shows "—", never zeros,
    /// until a snapshot exists. Session state, never persisted.
    private(set) var lodDebugSnapshot: LodDebugSnapshot?
    /// The account the stored LOD preferences belong to, so an edit
    /// while connected persists under the right key. Nil while
    /// logged out. The per-account shape is the shell's existing
    /// settings store, NOT a decision of the open scope question
    /// (O-LOD-UI-4 — per-machine vs per-account undecided).
    private var lodAccount: (gridKey: String, name: String)?
    /// Streaming cache (mirror cycle 75): the latest cache
    /// overview, or nil before the first refresh — the Cache
    /// sheet shows "—", never zeros, until one exists. The
    /// overview is session state (a snapshot), never persisted;
    /// the preferences behind it are per-account.
    private(set) var cacheOverview: CacheOverview?
    /// The cache preferences for the logged-in account (total
    /// limit, global enable, per-bucket flags). The Cache sheet
    /// reads these; the defaults stand before login.
    private(set) var cachePreferences: CachePreferences = .default
    /// True once a per-account cache manager exists (after
    /// login). The Cache sheet's controls are disabled until
    /// then — the cache root is per-account (D75.1), so there
    /// is nothing to manage while logged out.
    var cacheReady: Bool { cacheManager != nil }
    /// The account the stored cache preferences belong to, so
    /// an edit while connected persists under the right key.
    /// Nil while logged out. The cached BYTES survive logout
    /// (per-account, NOT cleared) — only the live manager
    /// reference and the overview are dropped.
    private var cacheAccount: (gridKey: String, name: String)?
    /// The per-account cache manager (sounds / textures /
    /// meshes-assets / downloads buckets) and the streaming /
    /// downloads controller. Created on login, dropped on
    /// logout; the bytes stay on disk under the account root.
    private var cacheManager: AssetCacheManager?
    private var streamingCacheController: StreamingCacheController?
    private let cacheOverviewCoordinator = CacheOverviewRefreshCoordinator()
    /// The cycle-120 background asset cache engine (write-behind
    /// glTF cache + avatar prefetch + auto-purge monitor). Built
    /// with the cache manager on login, stopped on logout; the
    /// cached bytes survive (the engine is the writer, not the
    /// store). The upload studio reads its manager's `gltfAssets`
    /// bucket for the Collada→glTF conversion cache.
    private(set) var backgroundCacheEngine: BackgroundAssetCacheEngine?
    /// The cycle-120 predictive texture preloader (trunk
    /// `PredictiveTexturePreloader`). Owned here; the render loop
    /// drives it via `runPredictivePreloadTick`. Its `requestMip`
    /// closure returns false until base follow-up F120-B2 lands
    /// (`TextureFetcher` has no requestMip/preview-mip surface
    /// yet) — the planner still runs and its telemetry still
    /// reports the plan, so the gap is visible, never silent.
    let predictivePreloader = PredictiveTexturePreloader()
    /// The `PredictivePreloadSceneSource` forwarder for the
    /// preloader (the two scene-source protocols share method
    /// names with different object types — see the conformance
    /// note at the end of this file).
    @ObservationIgnored private lazy var preloadSceneSource = SessionBridgePreloadSource(bridge: self)
    /// Dedicated iOS scene lifecycle coordinator (background diagnostics flush
    /// with bounded UIKit background task + foreground dead-session recovery).
    @ObservationIgnored private lazy var lifecycleCoordinator = AppLifecycleCoordinator(
        checkSessionStatus: { [weak self] in
            self?.currentLifecycleSessionStatus() ?? .none
        },
        onSessionDisconnected: { [weak self] message in
            self?.clearLiveSessionState(nextState: .failed(message: message))
        },
        onSessionStillConnected: { [weak self] in
            self?.refreshLiveSessionSurfaces()
        },
        onForegroundAutoUpload: { [weak self] in
            self?.flushBugReportsIfAutoSend()
        }
    )
    /// Decoded (asset, LOD) records currently held, for
    /// diagnostics.
    private(set) var meshLodCount: Int = 0
    /// Mesh LOD failures currently recorded, for diagnostics.
    private(set) var meshLodFailedCount: Int = 0
    /// The shell-side teleport session mirror (mirror cycle 15,
    /// retry-teleport race hardening — see docs/TELEPORT-SESSION-
    /// IOS.md and `TeleportSession.swift`). Stamped when a teleport
    /// verb is invoked; nil when no teleport is in flight. Session
    /// state, never persisted — the core's `teleportSession`
    /// StateFlow is NOT observed yet (TODO(first-Xcode-build)), so
    /// this tracks the shell's own attempts only.
    private(set) var teleportSession: TeleportSessionState?
    /// The epoch-guarded store behind `teleportSession`.
    private let teleportSessionStore = TeleportSessionStore()
    /// Last requested teleport target, retained so `retryTeleport()` can
    /// re-execute Home, direct-handle, named-region, or SLurl teleports.
    private var lastTeleportTarget: TeleportTarget?

    /// Bounded LRU cache (64 entries) and sanitized login `map-server-url`
    /// for grid-aware world map tiles. Cleared on logout and grid switch.
    let worldMapTileStore = WorldMapTileStore()
    /// Known map blocks keyed by `"gridX,gridY"`.
    private(set) var worldMapBlocks: [String: MapSearchTeleportPolicy.MapBlock] = [:]

    /// Browser-style back/forward teleport history stack.
    let teleportHistoryStore = TeleportHistoryStore()
    private(set) var canTeleportBack: Bool = false
    private(set) var canTeleportForward: Bool = false

    /// Grid search results and state for `GridSearchView`.
    private(set) var gridSearchResults: GridSearchResultsPage = .empty
    private(set) var gridSearchLoading: Bool = false
    private(set) var gridSearchStatusMessage: String?

    /// Pluggable live protocol handlers for base session codecs pending in
    /// `linkpoint-base` (see `docs/MAP-SEARCH-TELEPORT-IOS.md:L55-L61`).
    var directHandleTeleportHandler: ((UInt64, Float, Float, Float, String, @escaping (Result<String?, Error>) -> Void) -> Void)?
    var namedRegionTeleportHandler: ((String, Float, Float, Float, @escaping (Result<String?, Error>) -> Void) -> Void)?
    var mapBlocksRequestHandler: ((GridBounds) -> Void)?
    var directorySearchHandler: ((GridSearchTab, String, @escaping (Result<GridSearchResultsPage, Error>) -> Void) -> Void)?
    var joinGroupHandler: ((UUID, @escaping (Result<Bool, Error>) -> Void) -> Void)?

    /// Whether the bridge currently has an active connected session.
    var isSessionConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    /// Coordinator for `scenePhaseChanged(_:)` background/foreground
    /// reconciliation.
    private var bridgeLifecycleCoordinator = BridgeLifecycleCoordinator()
    /// Continuous foreground-only observer for core `teleportSession` updates.
    private var teleportObservationTask: Task<Void, Never>?
    /// Tracks whether the app is currently foregrounded (`ScenePhase.active`).
    private var isForegroundActive: Bool = true
    /// Sanitized grid-supplied `map-server-url` (never falls back to Second Life
    /// on OpenSim or local grids).
    private(set) var mapServerURL: String? = nil
    /// Becomes true once movement or camera updates supply a verified heading yaw.
    private var hasVerifiedHeadingYaw: Bool = false
    /// Hook notified on manual non-zero movement so NavigationCoordinator
    /// cancels any active Auto-Pilot session immediately.
    var onManualMovement: ((Int, Int, Int, Int) -> Void)?

    private var session: ViewerSession?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var backgroundChatPollTask: Task<Void, Never>?
    @ObservationIgnored private lazy var backgroundController: BackgroundSessionLifecycleController = makeBackgroundController()
    /// Tracks the finite iOS background task grace window and
    /// foreground health checks (no UIBackgroundModes required).
    private var backgroundTaskTracker = BackgroundGraceReconnectPolicy.BackgroundTaskTracker()
    /// RAM-only reconnect parameters for the active session. Never
    /// persisted to UserDefaults, Keychain, or disk; cleared on
    /// explicit logout, fatal auth failure, or process termination.
    private var reconnectContext: BackgroundGraceReconnectPolicy.InMemoryReconnectContext?
    /// Delayed post-foreground watchdog health re-check task.
    private var foregroundWatchdogTask: Task<Void, Never>?
    private let http = linkpoint_base.HttpCFNetworkKt.createHttp()
    /// Wall-clock time the current ViewerSession was constructed
    /// (U-58): the core's animation clock (`animationNow()`) is
    /// private and starts at session construction, so the shell
    /// approximates "now" as the interval since this timestamp.
    /// See `animationNow` — the offset is a first-Xcode-build pin,
    /// and the honest fix is a public core clock accessor.
    private var sessionCreatedAt: Date?
    /// The account the stored animesh preferences belong to, so an
    /// edit while connected persists under the right key.
    private var animeshAccount: (gridKey: String, name: String)?
    /// The account the stored graphics render preferences belong
    /// to (mirror cycle 116), so an edit while connected persists
    /// under the right key.
    private var graphicsRenderAccount: (gridKey: String, name: String)?
    /// The account the waypoint file belongs to (U-79): set on
    /// login success, dropped on logout. The waypoint FILE
    /// survives logout (per-account, NOT cleared) — only the
    /// live binding, the in-memory waypoint and the snapshot
    /// are dropped.
    private var minimapAccount: (gridKey: String, name: String)?
    /// The current waypoint (the one slot, §6.1) — in memory;
    /// persisted per account through `WaypointStore` while
    /// `WaypointStore.isPersistenceEnabled` holds (O353.5,
    /// G-U79-4: the claim decides).
    private var waypoint: MinimapWaypoint?
    /// The account the stored macro preferences and automation
    /// script belong to (U-59), so an edit while connected persists
    /// under the right key. Nil while logged out — the console can
    /// still edit the script text, but it cannot save or run it.
    private var macroAccount: (gridKey: String, name: String)?
    /// The account the stored text-mode preferences belong to
    /// (U-60), so an edit while connected persists under the right
    /// key. Nil while logged out.
    private var textModeAccount: (gridKey: String, name: String)?
    /// The account the stored camera preset file belongs to
    /// (U-61), so an edit while connected persists under the right
    /// key. Nil while logged out.
    private var cameraAccount: (gridKey: String, name: String)?
    /// The account the stored Director track files belong to
    /// (U-66), so a save while connected lands under the right
    /// key. Nil while logged out.
    private var directorAccount: (gridKey: String, name: String)?
    /// The Director playback machine (U-66): the Swift mirror of
    /// the core `DirectorPlaybackMachine`, driven through
    /// `driveCamera(to:)` until the `lp_director_*` C-ABI verbs
    /// land (D66.19, proposed-only).
    private let directorPlayer = DirectorPlayer()
    /// The Director undo / redo stacks (100 steps each): the
    /// pre-edit tracks, newest last.
    private var directorUndoStack: [DirectorTrackValue] = []
    private var directorRedoStack: [DirectorTrackValue] = []
    /// The account the stored voice-processing settings file belongs
    /// to (U-62), so an edit while connected persists under the
    /// right key. Nil while logged out.
    private var voiceProcessingAccount: (gridKey: String, name: String)?
    /// Last group voice target for single ICE retry.
    private var voiceLastGroupTarget: (id: String, name: String)?
    /// The account the stored recording-consent file belongs to
    /// (U-67), so a toggle flip while connected persists under
    /// the right key. Nil while logged out.
    private var recordingConsentAccount: (gridKey: String, name: String)?
    /// The account the stored language-preference file belongs
    /// to (U-63), so a picker change while connected persists
    /// under the right key. Nil while logged out.
    private var languageAccount: (gridKey: String, name: String)?
    /// The account the stored accessibility-settings file and
    /// the input mappings file belong to (U-74, mirror cycle
    /// 43), so an Apply while connected persists under the
    /// right key. Nil while logged out.
    private var accessibilityAccount: (gridKey: String, name: String)?
    /// The account the stored world-input config file
    /// belongs to (mirror cycle 78), so a Controls-sheet
    /// change while connected persists under the right key.
    /// Nil while logged out.
    private var worldInputAccount: (gridKey: String, name: String)?
    /// Accessibility settings staged by a pre-login Apply with
    /// no remembered account (the D-LANG-5 pattern): the next
    /// login applies them to the account that logs in and
    /// persists them to that account's file, then clears them.
    /// Nil otherwise — the common pre-login path persists
    /// straight to the remembered account's file instead.
    private var pendingPreLoginAccessibility: AccessibilitySettingsValue?
    /// The account the stored appearance file belongs to (layout
    /// packs + theme, mirror cycle 35), so a picker change while
    /// connected persists under the right key. Nil while logged out.
    private var appearanceAccount: (gridKey: String, name: String)?
    /// The account the stored Omnifilter preferences belong to
    /// (U-65), so an edit while connected persists under the
    /// right key. Nil while logged out.
    private var omnifilterAccount: (gridKey: String, name: String)?
    /// The account the stored CmdLine preferences belong to
    /// (U-65), so an edit while connected persists under the
    /// right key. Nil while logged out.
    private var cmdLineAccount: (gridKey: String, name: String)?
    /// A language preference staged by a pre-login Apply with
    /// no remembered account (D-LANG-5, mirror cycle 27): the
    /// next login applies it to the account that logs in and
    /// persists it to that account's file, then clears it. Nil
    /// otherwise — the common pre-login path persists straight
    /// to the remembered account's file instead.
    private var pendingPreLoginLanguage: LanguagePreferenceValue?
    /// An appearance staged by a pre-login picker change with no
    /// remembered account (mirror cycle 35): the next login
    /// applies it to the account that logs in and persists it to
    /// that account's file, then clears it. Nil otherwise — the
    /// common pre-login path persists straight to the remembered
    /// account's file instead.
    private var pendingPreLoginAppearance: AppearanceValue?
    /// Dedicated ephemeral URLSession for notecard fetches so bearer
    /// `ViewerAsset` capability URLs and private notecard payloads stay
    /// out of `URLCache.shared` and persistent cookie storage. Reused
    /// across fetches and invalidated on `deinit`.
    private let notecardSession: URLSession = NotecardFetchSession.makeSession()

    /// Exposes the active notecard URLSession configuration for unit tests.
    var notecardSessionConfiguration: URLSessionConfiguration {
        notecardSession.configuration
    }

    /// Preference keys. Internal (not private) so LoginView can
    /// seed its fields from the same stored values without owning
    /// a second SessionBridge instance.
    enum Prefs {
        static let gridKey = "linkpoint.gridKey"
        static let rememberedName = "linkpoint.rememberedName"
        static let rememberName = "linkpoint.rememberName"
        static let startLocation = "linkpoint.startLocation"
        /// Shadow detail (design §6, E-3 spot shadows, mirror
        /// cycle 25): the viewer's global `RenderShadowDetail`
        /// (0 None / 1 Sun/Moon / 2 Sun/Moon + Projectors,
        /// default 2). Global, not per-account — the viewer
        /// setting is viewer-wide, so it lives in UserDefaults
        /// beside the grid key, never in a per-account file.
        static let shadowDetail = "linkpoint.shadowDetail"
    }

    init() {
        // Bug reporting (mirror cycle 35): install the crash
        // handlers FIRST, before any session work — the bridge is
        // built before LinkpointApp.init() runs, so this is the
        // earliest hook the app has.
        installDiagnosticsCrashHandlers()
        let defaults = UserDefaults.standard
        // Mirror cycle 180 (Android PR #23): a stored `mock`
        // grid key migrates to the `local` on-device region
        // and the migration is persisted, so the old
        // development key never resurfaces.
        let storedGridKey = defaults.string(forKey: Prefs.gridKey) ?? "agni"
        // Local, not self.lastGridKey: init cannot READ a property
        // before all stored properties are initialized (run 147).
        let migratedGridKey = Self.migratedGridKey(storedGridKey)
        self.lastGridKey = migratedGridKey
        if migratedGridKey != storedGridKey {
            defaults.set(migratedGridKey, forKey: Prefs.gridKey)
        }
        self.rememberedName = defaults.string(forKey: Prefs.rememberedName) ?? ""
        self.rememberName = defaults.bool(forKey: Prefs.rememberName)
        self.startLocation = defaults.string(forKey: Prefs.startLocation) ?? "last"
        // Mirror cycle 341: the saved-accounts list loads once
        // at bridge init, like the remembered name above it.
        self.savedProfiles = LoginProfileStore.load()

        // Mirror cycle 343: restore the persisted Away/Busy
        // auto-reply messages; the status itself always starts
        // ONLINE for a fresh launch (Android ViewerHost init
        // restores PresenceConfig with status ONLINE + the
        // persisted messages — the last session's Away/Busy
        // never survives a restart).
        let storedPresence = PresenceStore.load()
        self.presenceConfig = PresenceConfig(
            status: .online,
            awayMessage: storedPresence.awayMessage,
            busyMessage: storedPresence.busyMessage,
            busyAutoDeclineTp: storedPresence.busyAutoDeclineTp)

        // Mirror cycle 344: restore the persisted max avatar
        // complexity (trunk key `max_avatar_complexity`).
        // Unknown / out-of-range stored values fall back to
        // the 120,000 default (T16 rule: never crash, never
        // surface a raw stored value).
        let storedComplexity = UserDefaults.standard.integer(forKey: "max_avatar_complexity")
        self.quickPrefsMaxAvatarComplexity = storedComplexity == 0
            ? QuickPrefsMath.complexityDefault
            : min(max(storedComplexity, QuickPrefsMath.complexityMin), QuickPrefsMath.complexityMax)
        // U-63 pre-login rule (D-LANG-5, mirror cycle 27): before
        // any account is chosen the shell renders in the system
        // language — but a REMEMBERED account is a chosen one,
        // so its stored preference governs from launch: load its
        // file (parse only, no session, no push) so `appLocale`
        // and the pre-login Language sheet start from the right
        // language instead of the system default. No remembered
        // account → the `.default` stands and the system
        // language rules.
        if let remembered = rememberedLanguageAccount() {
            let text = LanguagePreferenceStore.load(
                gridKey: remembered.gridKey, name: remembered.name
            )
            self.languagePreference = LanguagePreferenceValue.parse(text)
        }
        // Layout packs + theme (mirror cycle 35): the same
        // pre-login rule as the language preference — a REMEMBERED
        // account's stored appearance governs from launch, so the
        // login screen already wears it. No remembered account →
        // the polished / ink defaults stand.
        if let remembered = rememberedLanguageAccount() {
            let appearance = AppearanceValue.parse(AppearanceStore.load(
                gridKey: remembered.gridKey, name: remembered.name))
            self.applyAppearance(
                layoutKey: appearance.layoutKey,
                paletteKey: appearance.paletteKey,
                glassEffectsEnabled: appearance.glassEffectsEnabled
            )
        }
        // U-74 accessibility (mirror cycle 43): the same
        // pre-login rule — a REMEMBERED account's stored
        // settings govern from launch, so the login screen's
        // Accessibility sheet starts from the right values.
        // No file → the fresh-install value (reduce motion
        // from the iOS system setting, D-U74-10) lives in
        // memory only — no file is written until the first
        // Apply. No remembered account → the defaults stand.
        if let remembered = rememberedLanguageAccount() {
            if AccessibilitySettingsStore.exists(
                gridKey: remembered.gridKey, name: remembered.name
            ) {
                self.accessibilitySettings = AccessibilitySettingsValue.parse(
                    AccessibilitySettingsStore.load(
                        gridKey: remembered.gridKey, name: remembered.name
                    )
                )
            } else {
                self.accessibilitySettings = AccessibilitySettingsValue.freshInstall()
            }
            self.remapTable = AccessibilityRemapStore.load(
                gridKey: remembered.gridKey, name: remembered.name
            )
        }
        // Shadow detail: `integer(forKey:)` returns 0 for a
        // missing key, which would wrongly mean "None" — read
        // the object and fall back to the viewer default 2
        // when no value is stored yet.
        self.shadowDetail = shadowDetailClamped(
            (defaults.object(forKey: Prefs.shadowDetail) as? Int) ?? shadowDetailDefault
        )
        self.glowPreferences = GlowPreferences.load()
        self.glowOn = self.glowPreferences.enabled
        // Dispatch AVAudioSession interruption notifications to @Published state on MainActor.
        self.audioSessionCoordinator.onInterruptionChanged = { [weak self] interrupted in
            self?.voiceAudioInterrupted = interrupted
        }
        // GPU texture eviction (design §6): `didReceiveMemoryWarning`
        // is the iOS-only ADDITIONAL eviction trigger alongside the
        // budget rule — the OS tells us memory is scarce, so the
        // store evicts everything not used this frame. The observer
        // fires on the main queue; the store call is @MainActor
        // through the Task. No background texture work is ever
        // started from here — this only sheds what is held.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.evictTexturesForMemoryWarning()
            }
        }
        // Clear any volatile in-memory reconnect credential and end
        // any active background task immediately when the process
        // terminates (no password ever survives process lifetime).
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.backgroundController.clearForLogoutOrAltSwitch()
                self.stopBackgroundChatPolling()
                self.clearReconnectContextAndBackgroundTask()
            }
        }
        // Bug reporting (mirror cycle 35): restore the on-device
        // queue (a crashed run's reports go out first) and flush
        // on a background Task when automatic sending is on.
        // Never blocks launch — the flush is fire-and-forget.
        // Cycle 176 (Android 98b61e9e): the launch flush is
        // AUTOMATIC, so it also requires a real app context —
        // `shouldAutoUpload()` is false under a test harness, so
        // a test run never POSTs synthetic reports. The login
        // flush below stays ungated, as Android left
        // `onLoginCompleted` untouched: a completed login implies
        // a real session (D176.1).
        _ = DiagnosticsReporter.shared.restorePending()
        _ = AutoBugReporter.shared
        refreshDiagnosticsState()
        if AutoBugReporter.shouldAutoUpload() {
            flushBugReports()
        }
        _ = backgroundController
        // Start observing GameController connect/disconnect so
        // `connectedGamepads`, `gamepadLive`, and press-to-rebind
        // capture work immediately when Settings or World opens.
        hardwareInputAdapter.start()
    }

    deinit {
        notecardSession.invalidateAndCancel()
    }

    // MARK: - Grids

    /// The grids the login screen offers. Values are verbatim from
    /// Login.kt's Grid companion (AGNI / ADITI / OSGRID / KITELY).
    /// The local-OpenSim entry is DEBUG-only, mirroring Android's
    /// old MOCK grid gating: the iOS Simulator shares the Mac's
    /// loopback, so 127.0.0.1:9000 reaches the host OpenSim; on a
    /// physical device it would not, which is why it never ships.
    /// The On-device Local Region entry (mirror cycle 180,
    /// Android PR #23 merge b9b7629c, `Grid.LOCAL`) is NOT
    /// DEBUG-only: the region is hosted on the device itself,
    /// so 127.0.0.1:19000 is the host on Simulator and on a
    /// physical device alike, and a LAN-hosted region is
    /// reached through the same grid with the invite code as
    /// the password.
    static var grids: [linkpoint_base.Grid] {
        var all = [
            linkpoint_base.Grid(key: "agni", label: "Second Life (Main Grid - Agni)", loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi"),
            linkpoint_base.Grid(key: "aditi", label: "Second Life Beta (Aditi)", loginUrl: "https://login.aditi.lindenlab.com/cgi-bin/login.cgi"),
            linkpoint_base.Grid(key: "osgrid", label: "OSgrid (OpenSim)", loginUrl: "https://login.osgrid.org/"),
            linkpoint_base.Grid(key: "kitely", label: "Kitely (OpenSim)", loginUrl: "https://login.kitely.com/"),
            linkpoint_base.Grid(key: LocalRegion.gridKey, label: LocalRegion.gridLabel, loginUrl: LocalRegion.localLoginURL),
        ]
#if DEBUG
        all.append(linkpoint_base.Grid(key: "opensim-local", label: "Local OpenSim (development)", loginUrl: "http://127.0.0.1:9000/"))
#endif
        return all
    }

    /// A stored grid key, migrated to its current form
    /// (mirror cycle 180, Android PR #23): the retired
    /// development `mock` key resolves to the `local`
    /// on-device region, exactly as Android's
    /// `Grid.byKey(LEGACY_MOCK_KEY)` returns `Grid.LOCAL`.
    static func migratedGridKey(_ key: String) -> String {
        key == LocalRegion.legacyMockKey ? LocalRegion.gridKey : key
    }

    static func grid(forKey key: String) -> linkpoint_base.Grid {
        grids.first { $0.key == migratedGridKey(key) } ?? grids[0]
    }

    /// The real build version of this shell (Info.plist
    /// CFBundleShortVersionString via `installedAppVersion()`,
    /// the same source Diagnostics reports) — the value the
    /// login path sends as `version` once base-seed LoginRequest
    /// gains the `viewerVersion` field (base follow-up F110.1;
    /// base-seed Login.kt:210 still sends ViewerIdentity.VERSION
    /// "2.0.0" today). Never a hardcoded string: the plist value
    /// is what Xcode stamps at build time.
    static var viewerVersion: String { installedAppVersion() }

    /// Grid key whose critical login message has actually been
    /// shown to the user this session (Android ViewerHost
    /// `criticalMessageSeenGridKey`, 41e8d244). The next login
    /// attempt for that grid may honestly assert `read_critical`
    /// — once base-seed LoginRequest gains the `criticalRead`
    /// field (base follow-up F110.2).
    private var criticalMessageSeenGridKey: String?

    /// True when this session has shown the user the grid's
    /// critical login message (see criticalMessageSeenGridKey).
    func criticalMessageSeen(forGridKey gridKey: String) -> Bool {
        criticalMessageSeenGridKey == gridKey
    }

    // MARK: - Login / logout

    /// The session backing the connected shell, preserved across
    /// `.connected` and `.disconnected` recovery states so SwiftUI
    /// keeps `ConnectedView` / `DockedSessionHost` mounted without
    /// tearing down view identity.
    var activeShellSession: ConnectedSession? {
        switch state {
        case .connected(let session):
            return session
        case .disconnected(let disconnected):
            return disconnected.session
        default:
            return nil
        }
    }

    /// Mirrors ViewerHost.login: guard against a double login, build
    /// the request, run LoginClient.login, then start the session
    /// with the result. The MFA branch re-presents the login screen
    /// with the authenticator-code field (see LoginView).
    func login(
        grid: linkpoint_base.Grid,
        name: String,
        password: String,
        start: String,
        mfaToken: String,
        rememberName: Bool,
        allowInsecureHTTP: Bool = false
    ) {
        let phase = state.attemptPhase
        guard canAttemptLogin(phase: phase, hasActiveSession: session != nil) else { return }
        sessionDisconnectNotice = nil
        // TPV compliance (mirror cycle 110, Android
        // ViewerHost.login, 41e8d244): never assert agree_to_tos
        // on the user's behalf. Login may proceed only after the
        // user accepted THIS grid's Terms of Service in-app
        // (TosAcceptance, per grid, persisted); the login screen
        // collects it, this gate is the backstop.
        guard TosAcceptance.isAccepted(gridKey: grid.key) else {
            state = .failed(message: "Please read and accept \(grid.label)'s Terms of Service on the login screen before logging in.")
            return
        }
        // Transport security: require HTTPS for all non-loopback
        // remote login endpoints unless explicitly confirmed by
        // the user; allow HTTP only for loopback hosts and
        // paired private-LAN LocalRegion endpoints.
        if let failureMessage = LoginTransportSecurity.validateLoginURL(
            grid.loginUrl,
            gridKey: grid.key,
            allowInsecureHTTP: allowInsecureHTTP
        ).failureMessage {
            state = .failed(message: failureMessage)
            return
        }
        let resolvedMfaToken = effectiveLoginMfaToken(phase: phase, mfaToken: mfaToken)
        state = .working
        // TPV compliance (mirror cycle 110): the request carries
        // no viewerVersion / tosAccepted / criticalRead yet —
        // base-seed LoginRequest (Login.kt:33-53) has no such
        // fields, so there is nothing to pass (base follow-ups
        // F110.1/F110.2). When base lands them, this call site
        // passes viewerVersion + TosAcceptance.isAccepted(gridKey:)
        // + criticalMessageSeen(forGridKey:) here; until then the
        // shell's honest half is the UI gate + bridge gate above.
        let request = LoginRequest(
            grid: grid,
            username: name,
            password: password,
            start: start,
            mfaToken: resolvedMfaToken,
            mfaHash: mfaHash(gridKey: grid.key, name: name),
            deviceId: deviceId,
            platformVersion: "iOS \(UIDevice.current.systemVersion)",
            platform: "iOS"
        )
        LoginClient.shared.login(http: http, req: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result {
                    self.finishLogin(grid: grid, name: name, start: start, rememberName: rememberName, password: password, result: result)
                } else if let failure = error as? LoginFailure {
                    // TODO(first-Xcode-build): pin the LoginFailure
                    // passthrough against the built framework — see
                    // the header comment. Fallback below covers a
                    // wrapped NSError. `failure.code` (used for the
                    // critical-message tracking just below) is
                    // pinned at the same build: base-seed Login.kt
                    // declares LoginFailure with a `code` String
                    // property (Login.kt:25-31).
                    //
                    // A critical-message refusal has now actually
                    // displayed the grid's message to the user
                    // (the failure state shows it), so the next
                    // attempt for this grid may honestly assert
                    // read_critical once base lands the field
                    // (F110.2) — Android ViewerHost.login, 41e8d244.
                    if failure.code == "critical_message" {
                        self.criticalMessageSeenGridKey = grid.key
                    }
                    self.state = failure.mfaRequired
                        ? .needsMfa(message: failure.message)
                        : .failed(message: failure.message)
                } else if let error {
                    self.state = .failed(message: "Could not connect: \(error.localizedDescription)")
                } else {
                    self.state = .failed(message: "Login failed")
                }
            }
        }
    }

    /// Re-establishes a dropped session from the recoverable
    /// `.disconnected` state using the active session's grid, avatar
    /// name, start location, device ID, and Keychain MFA hash. Uses
    /// the RAM-only in-memory credential when available and prompts
    /// for a password only when none is held in memory.
    func reconnectSession(password: String? = nil, mfaToken: String = "") {
        guard case .disconnected(let disconnected) = state, !disconnected.isReconnecting else { return }
        guard var context = reconnectContext else {
            state = .disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: true,
                needsMfa: false,
                errorMessage: "Session details are no longer available. Please log out and sign in again."
            ))
            return
        }
        let providedPassword = (password?.isEmpty == false) ? password : nil
        if let providedPassword {
            context.updatePassword(providedPassword)
            reconnectContext = context
        }
        guard let effectivePassword = providedPassword ?? context.password, !effectivePassword.isEmpty else {
            state = .disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: true,
                needsMfa: disconnected.needsMfa,
                errorMessage: disconnected.errorMessage
            ))
            return
        }
        let grid = Self.grid(forKey: context.gridKey)
        guard TosAcceptance.isAccepted(gridKey: grid.key) else {
            state = .disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: !context.hasPassword,
                needsMfa: false,
                errorMessage: "Please accept \(grid.label)'s Terms of Service before reconnecting."
            ))
            return
        }
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        session = nil
        sessionCreatedAt = nil
        state = .disconnected(DisconnectedSession(
            session: disconnected.session,
            reasonKey: disconnected.reasonKey,
            isReconnecting: true,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil
        ))
        let request = LoginRequest(
            grid: grid,
            username: context.avatarName,
            password: effectivePassword,
            start: context.startLocation,
            mfaToken: mfaToken,
            mfaHash: mfaHash(gridKey: grid.key, name: context.avatarName),
            deviceId: deviceId,
            platformVersion: "iOS \(UIDevice.current.systemVersion)",
            platform: "iOS"
        )
        LoginClient.shared.login(http: http, req: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                // If the user explicitly logged out while reconnect was in flight, abort cleanly.
                guard case .disconnected = self.state else { return }
                if let result {
                    self.finishLogin(
                        grid: grid,
                        name: context.avatarName,
                        start: context.startLocation,
                        rememberName: self.rememberName,
                        password: effectivePassword,
                        result: result,
                        reconnectingFrom: disconnected
                    )
                } else if let failure = error as? LoginFailure {
                    if failure.code == "critical_message" {
                        self.criticalMessageSeenGridKey = grid.key
                    }
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: failure.code,
                        mfaRequired: failure.mfaRequired,
                        message: failure.message,
                        context: &self.reconnectContext
                    )
                    self.state = .disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    ))
                } else if let error {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Could not connect: \(error.localizedDescription)",
                        context: &self.reconnectContext
                    )
                    self.state = .disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    ))
                } else {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Reconnection failed",
                        context: &self.reconnectContext
                    )
                    self.state = .disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    ))
                }
            }
        }
    }

    private func finishLogin(
        grid: linkpoint_base.Grid,
        name: String,
        start: String,
        rememberName: Bool,
        password: String,
        result: LoginResult,
        reconnectingFrom: DisconnectedSession? = nil
    ) {
        self.rememberName = rememberName
        if let hash = result.mfaHash, rememberName {
            saveMfaHash(hash, gridKey: grid.key, name: name)
        }
        let defaults = UserDefaults.standard
        defaults.set(grid.key, forKey: Prefs.gridKey)
        defaults.set(rememberName, forKey: Prefs.rememberName)
        defaults.set(start, forKey: Prefs.startLocation)
        defaults.set(rememberName ? name : "", forKey: Prefs.rememberedName)
        self.lastGridKey = grid.key
        self.rememberedName = rememberName ? name : ""
        self.startLocation = start

        // Mirror cycle 341 (saved accounts, Android a60b1d1c
        // ViewerHost.login): a successful login with Remember
        // on records the account — most-recent-first, capped
        // at 16 — so the next login screen offers it as a
        // one-tap chip and the Alt Switcher lists it. The gate
        // is the bridge's `rememberName`: the login screen's
        // toggle now flows through `setRememberName` (O-341-1 —
        // before this leg the toggle never reached the bridge,
        // so the MFA-hash save gated on it read a stale value
        // too).
        if rememberName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordSavedAccount(gridKey: grid.key, name: name, start: start)
        }

        // Capture the construction time BEFORE the session exists:
        // the core animation clock starts at ViewerSession init.
        let createdAt = Date()
        // Swift gets no Kotlin default arguments and kotlinx's
        // MainScope() factory is not re-exported through the header,
        // so every parameter is passed explicitly: the scope comes
        // from the core's linkpointMainScope() helper, and the
        // circuit factory / clock / timeouts mirror the core's own
        // constructor defaults (ViewerSession.kt, Circuit.to).
        let session = ViewerSession(
            http: http,
            scope: ShellScopeKt.linkpointMainScope(),
            circuitFactory: { scope, host, port in
                Circuit.companion.to(
                    scope: scope, host: host, port: port.int32Value,
                    resendIntervalMs: 1_000, maxResends: 5, ackIntervalMs: 200
                )
            },
            clock: { KotlinLong(value: Int64(Date().timeIntervalSince1970 * 1_000)) },
            handshakeTimeoutMs: 30_000,
            silenceTimeoutMs: 60_000,
            watchdogIntervalMs: 5_000
        )
        self.session = session
        // U-32: install the concrete iOS WebRTC voice engine once per session
        // creation, immediately after `self.session` is assigned.
        self.voiceEngine?.release()
        let engine = IosWebRtcVoiceEngine(audioSession: self.audioSessionCoordinator)
        engine.onListenOnlyFallback = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voiceListenOnly = true
                self.voiceMicrophonePermissionDenied = !IosWebRtcVoiceEngine.hasMicrophonePermission
                self.microphoneMuted = true
                self.voiceStatusMessage = "Microphone access denied — joined in listen-only mode."
            }
        }
        session.voice.engine = engine
        session.voice.gridKey = grid.key
        self.voiceEngine = engine
        self.voiceGridKey = grid.key
        self.voiceCoordinator.onDisconnect()
        self.microphoneMuted = self.voiceCoordinator.microphoneMuted
        self.updateVoiceSessionState(.idle)
        self.isPushToTalkActive = false
        self.voiceActiveSpec = nil
        self.voiceChannelLabel = "Not connected"
        self.voiceStatusMessage = nil
        self.voiceListenOnly = false
        self.voiceAudioInterrupted = false
        self.lastObservedRegionHandle = nil
        self.lastObservedParcelLocalId = nil
        self.voiceCameraForward = nil
        self.startVoiceObservers(session: session)
        self.sessionCreatedAt = createdAt
        // Script dialogs (mirror cycle 37): a new session starts
        // with an empty queue (the trunk's connect-clear) — a dialog
        // from the last session never survives into the next.
        clearScriptDialogs()
        // Group chat / notices / offers (mirror cycle 82, PR #5):
        // a new session starts with no groups, sessions, notices,
        // invites, offers or transcript lines from the last one.
        clearGroupChat()
        // Killer Frost water prims (mirror cycle 85): a new session
        // starts with no marker tracker, settings or plans from the
        // last one.
        clearWaterPrimPlans()
        // World map tile cache & teleport history: clear on grid switch
        // or new login; never fall back to Second Life tile hosts.
        worldMapTileStore.setGridContext(gridKey: grid.key, rawMapServerURL: nil)
        worldMapBlocks = [:]
        clearTeleportHistory()
        lastTeleportTarget = nil
        gridSearchResults = .empty
        gridSearchStatusMessage = nil
        clearEnvironmentState()
        // L$ payments (mirror cycle 77): a new session starts with
        // no balance, no notices and no open payment target.
        clearPaymentState()
        inventorySnapshot = InventorySnapshot()
        wearablesController.resetForLogin()
        activeGestureIds = []
        // connect/logout return Unit, so their exported completion
        // handlers carry only the error (no result parameter).
        session.connect(result: result) { [weak self] error in
            guard let self else { return }
            Task { @MainActor in
                if let error {
                    self.stopVoiceObservers()
                    self.stopVoiceSpatialTick()
                    self.session?.voice.engine = nil
                    self.voiceEngine?.release()
                    self.voiceEngine = nil
                    self.voiceGridKey = nil
                    self.voiceCoordinator.onDisconnect()
                    self.microphoneMuted = self.voiceCoordinator.microphoneMuted
                    self.updateVoiceSessionState(.idle)
                    self.isPushToTalkActive = false
                    self.voiceActiveSpec = nil
                    self.voiceChannelLabel = "Not connected"
                    self.voiceStatusMessage = nil
                    self.voiceListenOnly = false
                    self.voiceAudioInterrupted = false
                    self.session = nil
                    self.sessionCreatedAt = nil
                    if let disconnected = reconnectingFrom {
                        self.state = .disconnected(DisconnectedSession(
                            session: disconnected.session,
                            reasonKey: disconnected.reasonKey,
                            isReconnecting: false,
                            needsPassword: !(self.reconnectContext?.hasPassword ?? false),
                            needsMfa: false,
                            errorMessage: "Could not connect: \(error.localizedDescription)"
                        ))
                    } else {
                        self.reconnectContext = nil
                        self.state = .failed(message: "Could not connect: \(error.localizedDescription)")
                    }
                } else {
                    // Retain session reconnect metadata strictly in
                    // RAM for foreground recovery; never persisted.
                    self.reconnectContext = BackgroundGraceReconnectPolicy.InMemoryReconnectContext(
                        gridKey: grid.key,
                        avatarName: name,
                        startLocation: start,
                        password: password
                    )
                    // U-58: load this account's animesh preferences
                    // and push them into the core before the world
                    // view can meet an animesh.
                    self.animeshPreferences = AnimeshPreferences.load(gridKey: grid.key, name: name)
                    self.animeshAccount = (gridKey: grid.key, name: name)
                    self.applyAnimeshSettings()
                    // Mirror cycle 116: load this account's graphics
                    // render preferences (the render-settings half
                    // of trunk `6bb511b5`). There is no renderer to
                    // push them into yet — the Metal world view does
                    // not exist, so they persist and the settings UI
                    // edits them; the renderer leg applies them
                    // (O116.5). A missing file is not an error — the
                    // trunk defaults stand.
                    self.graphicsRenderPreferences = GraphicsRenderPreferences.load(gridKey: grid.key, name: name)
                    self.graphicsRenderAccount = (gridKey: grid.key, name: name)
                    // Mirror cycle 177: derive the backend
                    // selection from the loaded prefs and
                    // re-evaluate the pre-flight against the
                    // live device capability.
                    self.renderBackend = RenderBackend.byKey(self.graphicsRenderPreferences.renderBackendKey)
                    self.renderBackendStatus = RenderBackendProbe.evaluatePreFlight(
                        requested: self.renderBackend,
                        capability: RenderBackendProbe.detectMetalCapability())
                    // Mirror cycle 142: arm adaptive quality from the
                    // loaded preferences (the PC arms it when the 3D
                    // view is built); off stays off, on arms at the
                    // matched preset ceiling.
                    self.armAdaptiveQuality()
                    // E-5: load the global glow preference.
                    // A missing key is not an error — the viewer
                    // default (on) applies.
                    self.glowPreferences = GlowPreferences.load()
                    self.glowOn = self.glowPreferences.enabled
                    // U-59: load this account's macro preferences and
                    // push them into the core BEFORE the automation
                    // script runs — the script's step budget and LSL
                    // gate come from these settings.
                    self.macroPreferences = MacroPreferences.load(gridKey: grid.key, name: name)
                    self.macroAccount = (gridKey: grid.key, name: name)
                    self.applyMacroSettings()
                    // U-60: load this account's text-mode preferences
                    // and push them into the core BEFORE the world
                    // view can meet an asset — the no-asset-fetch
                    // gate is read live by every fetcher, so a
                    // stored `true` must be in place from the first
                    // ObjectUpdate, not applied after the downloads
                    // have already started.
                    self.textModePreferences = TextModePreferences.load(gridKey: grid.key, name: name)
                    self.textModeAccount = (gridKey: grid.key, name: name)
                    self.applyTextModeSettings()
                    // U-61: load this account's camera preset file
                    // and push it into the core BEFORE the world
                    // view can meet the camera — the active preset
                    // is the camera the renderer drives from, so a
                    // stored custom must be in place from the first
                    // frame, not applied after the default has
                    // already been shown. A missing file is not an
                    // error — the viewer defaults stand.
                    self.cameraPresetSettings = CameraPresetSettingsValue.parse(
                        CameraPresetStore.load(gridKey: grid.key, name: name) ?? ""
                    )
                    self.cameraAccount = (gridKey: grid.key, name: name)
                    self.applyCameraPresetSettings()
                    // U-66: bind the Director track files to this
                    // account and list them for the timeline sheet.
                    // No track is auto-loaded — the sheet lists the
                    // saved tracks and the user picks one. A missing
                    // directory is not an error — the list is empty.
                    self.directorAccount = (gridKey: grid.key, name: name)
                    self.directorRefreshTrackNames()
                    // LOD UI (design §6, mirror cycle 14): reconcile
                    // drawDistance and lodFactor from
                    // `graphicsRenderPreferences` (single source of
                    // truth) while preserving the persisted
                    // `showLodDebug` toggle.
                    let storedLodPrefs = LodPreferences.load(gridKey: grid.key, name: name)
                    let reconciledLodPrefs = LodPreferences.reconciled(
                        with: self.graphicsRenderPreferences,
                        showLodDebug: storedLodPrefs.showLodDebug
                    )
                    self.lodAccount = (gridKey: grid.key, name: name)
                    self.applyLodPreferences(reconciledLodPrefs)
                    // Streaming cache (mirror cycle 75): build
                    // this account's cache manager + streaming
                    // controller BEFORE any fetcher can meet the
                    // network — the per-account root is fixed at
                    // login, and a stored limit is the limit the
                    // caches enforce from the first byte, not
                    // applied after the defaults have already been
                    // used. A missing file is not an error — the
                    // viewer defaults stand.
                    self.loadCachePreferences(gridKey: grid.key, name: name)
                    // U-62: load this account's voice-processing
                    // settings file and push it into the core BEFORE
                    // the voice session can meet a join — the
                    // settings are applied at join, so a stored
                    // value must be in place from the first join,
                    // not applied after the defaults have already
                    // been used. A missing file is not an error —
                    // the viewer defaults stand.
                    self.voiceProcessingAccount = (gridKey: grid.key, name: name)
                    self.loadVoiceProcessingSettings()
                    // U-67: load this account's recording-consent
                    // file and push the stored value into the core
                    // ONCE per login — always, even when the stored
                    // value is the default `true` (no "skip if
                    // default" cleverness, spec §2.2). A missing
                    // file is not an error — the default stands.
                    // Until B8.17 lands the push seam reports
                    // `.pendingBase` and pushes nothing; the stored
                    // value is what the next login will send.
                    self.recordingConsentAccount = (gridKey: grid.key, name: name)
                    self.loadRecordingConsent()
                    // U-63: load this account's language preference
                    // and push it into the core BEFORE the world
                    // view can meet a session message — the resolved
                    // language is what the core's `t()` renders from
                    // the first notice, not applied after the
                    // English defaults have already been shown. A
                    // missing file is not an error — the viewer
                    // defaults stand. The push is always attempted,
                    // even when the stored value is the default
                    // (no "skip if default" cleverness) — the grid
                    // gets the language on every login.
                    self.languageAccount = (gridKey: grid.key, name: name)
                    self.loadLanguagePreference()
                    // U-74 accessibility (mirror cycle 43): load
                    // this account's stored settings + remap table.
                    // A missing file is not an error — the viewer
                    // defaults stand (or the fresh-install value
                    // when no file exists at all). No session push
                    // in v1 — the base half does not exist yet, so
                    // the file is the store until the U-74 base
                    // claim lands (D-A11Y-10).
                    self.accessibilityAccount = (gridKey: grid.key, name: name)
                    self.loadAccessibilitySettings()
                    self.remapTable = AccessibilityRemapStore.load(
                        gridKey: grid.key, name: name
                    )
                    // World input (mirror cycle 78): load this
                    // account's stored key/gamepad config into
                    // the shared input controller BEFORE the
                    // world view can meet a keypress — a stored
                    // config is the config the viewport uses
                    // from the first frame, not applied after
                    // the defaults have already been used. A
                    // missing file is not an error — the viewer
                    // defaults stand.
                    self.worldInputAccount = (gridKey: grid.key, name: name)
                    self.loadWorldInputSettings()
                    // U-79 live minimap (mirror cycle 44): load
                    // this account's waypoint. A missing file is
                    // not an error — no waypoint set. A malformed
                    // file parses to nil (fail-safe) — the waypoint
                    // stays unset and the bad file is left in
                    // place, never silently rewritten.
                    self.minimapAccount = (gridKey: grid.key, name: name)
                    self.waypoint = WaypointStore.load(gridKey: grid.key, name: name)
                    // Layout packs + theme (mirror cycle 35): load
                    // this account's stored appearance (a pending
                    // pre-login change wins for this login, per
                    // `loadAppearance`).
                    self.appearanceAccount = (gridKey: grid.key, name: name)
                    self.loadAppearance()
                    // U-65: load this account's Omnifilter + CmdLine
                    // preferences and push them into the core BEFORE
                    // the first inbound message can meet a rule — a
                    // stored master-ON must be in place from the
                    // first ChatFromSimulator, not applied after the
                    // unfiltered lines have already been delivered.
                    // A missing file is not an error — the viewer
                    // defaults stand (Omnifilter OFF, CmdLine ON).
                    self.omnifilterAccount = (gridKey: grid.key, name: name)
                    self.cmdLineAccount = (gridKey: grid.key, name: name)
                    self.omnifilterPreferences = OmnifilterPreferences.load(gridKey: grid.key, name: name)
                    self.cmdLinePreferences = CmdLinePreferences.load(gridKey: grid.key, name: name)
                    self.applyOmnifilterSettings()
                    self.applyCmdLineSettings()
                    // Mirror cycle 139 (chat modernisation): load
                    // this account's group snoozes BEFORE the
                    // first group line can meet a notification
                    // surface — a stored snooze must be in place
                    // from the first refreshGroupChat, not applied
                    // after the badge has already been raised. A
                    // missing file is not an error — no group is
                    // snoozed. Expired timed snoozes are dropped
                    // in memory (the file is rewritten on the
                    // next snooze change, never at login).
                    self.groupSnoozeAccount = (gridKey: grid.key, name: name)
                    self.groupSnoozes = GroupSnooze.pruneExpired(
                        GroupSnooze.parse(GroupSnoozeStore.load(gridKey: grid.key, name: name)),
                        nowMs: Int64(Date().timeIntervalSince1970 * 1000))
                    // Notification center (Requirement 7): restore this
                    // account's persisted notifications + DND flag,
                    // expiring any active session-bound items from a
                    // previous session.
                    self.restoreNotificationsForAccount(agentKey: "\(result.agentId)")
                    // Mirror cycle 140 (inventory favourites):
                    // load this account's starred ids BEFORE the
                    // first inventory render can meet the tab
                    // filter — a stored favourite must be in
                    // place from the first refreshInventorySnapshot,
                    // not applied after the list has already
                    // rendered unstarred. A missing entry is not
                    // an error — no item is favourited.
                    self.inventoryFavouritesAccount = (gridKey: grid.key, name: name)
                    self.inventoryFavouriteIds = InventoryFavouritesStore.load(
                        gridKey: grid.key, name: name)
                    // Mirror cycle 340 (chat logs, Android a60b1d1c):
                    // the transcript file belongs to this account
                    // from the first refresh — a stored transcript
                    // must be appendable from the first line, not
                    // after the first refresh has already dropped
                    // it. The watermark resets: a fresh login
                    // re-records from the core's retained flow
                    // (takeLast(1000)). A re-login CAN re-append
                    // lines already in the file when the core still
                    // retains them — the store has no dedup, and
                    // Android has the same shape (watermarked per
                    // process, not per file). O-340-2.
                    self.chatLogAccount = (gridKey: grid.key, name: name)
                    self.lastRecordedChatId = Int64.min
                    self.state = .connected(ConnectedSession(
                        agentId: result.agentId,
                        sessionId: result.sessionId,
                        displayName: result.fullName,
                        regionName: nil
                    ))
                    // Background session policy (gap G-426-3): retain
                    // credentials strictly in memory for deferred
                    // auto-relogin, seed chat/group freshness so initial
                    // history never notifies, and request notification
                    // authorization on demand when alerts are enabled.
                    self.backgroundController.recordConnectedLogin(
                        gridKey: grid.key,
                        name: name,
                        secret: password
                    )
                    self.refreshGroupChat()
                    // Voice gate: read the core's current gate state
                    // for the session UI. The core fetches
                    // SimulatorFeatures asynchronously on region entry,
                    // so this first read is usually .unknown; the
                    // session view re-reads on appear (see
                    // ConnectedView) once the region has answered.
                    self.refreshVoiceAvailability()
                    self.startVoiceEventsCollection()
                    // The automation script runs once per login, as
                    // LOCAL_FILE. A missing or empty file is not an
                    // error — the run simply does not happen. The
                    // result is left for the console to show; a
                    // failure here never blocks the login.
                    self.runAutomationScript()
                    // Bug reporting (mirror cycle 35): the report
                    // context for this session — grid + avatar
                    // name, never the session key — and the queued
                    // reports go out on a background Task now that
                    // the session is up. Never blocks the login.
                    // Region is NOT set here: it is nil at login
                    // and the shell has no region-change hook yet
                    // (G-BUG-2) — the context carries grid + avatar
                    // until the world view lands a region feed.
                    DiagnosticsReporter.shared.setContext(key: "grid", value: grid.key)
                    DiagnosticsReporter.shared.setContext(key: "avatar", value: result.fullName)
                    self.flushBugReportsIfAutoSend()
                }
            }
        }
    }

    /// Dismisses the session-disconnect notice on the login screen.
    func dismissSessionDisconnectNotice() {
        sessionDisconnectNotice = nil
    }

    /// Mirrors ViewerHost.logout: session.logout() then back to idle.
    func logout() {
        sessionDisconnectNotice = nil
        backgroundController.clearForLogoutOrAltSwitch()
        stopBackgroundChatPolling()
        clearReconnectContextAndBackgroundTask()
        guard let session else {
            clearLiveSessionState(nextState: .idle)
            return
        }
        state = .working
        session.logout { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.clearLiveSessionState(nextState: .idle)
            }
        }
    }

    /// Resets all live per-session state without touching persisted per-account
    /// preferences or queued device-scoped diagnostic reports. Shared by explicit
    /// `logout()` and foreground dead-session recovery in `AppLifecycleCoordinator`
    /// so both paths clear the exact same fields.
    func clearLiveSessionState(nextState: LoginState = .idle) {
        self.session?.voice.engine = nil
        self.session = nil
        self.sessionCreatedAt = nil
        self.bridgeLifecycleCoordinator.reset()
        // Bug reporting (mirror cycle 35): the report
        // context belongs to the session — grid + avatar
        // name are cleared with it. The queued reports
        // themselves survive logout (device-scoped, not
        // account-scoped) and still go out at the next
        // launch / login.
        DiagnosticsReporter.shared.clearContext()
        // The stored preferences survive logout (per-account,
        // NOT cleared on connect/disconnect) — only the live
        // account binding is dropped. The core forgets the
        // registered callbacks on its own (`macros.clear()`).
        self.macroAccount = nil
        self.animeshAccount = nil
        // U-79: the waypoint file survives logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding, the in-memory
        // waypoint and the snapshot are dropped.
        self.minimapAccount = nil
        self.waypoint = nil
        self.minimapSnapshot = nil
        self.worldMapTileStore.clear()
        self.worldMapBlocks = [:]
        self.clearTeleportHistory()
        self.lastTeleportTarget = nil
        self.gridSearchResults = .empty
        self.gridSearchLoading = false
        self.gridSearchStatusMessage = nil
        self.radarAutoPilotEngine.stop()
        self.movementAutoPilotState = .idle
        // E-5: the stored glow preference survives logout
        // (global, NOT cleared on connect/disconnect)
        // — only the live binding, the published
        // options and the post-processing gate are dropped.
        self.glowBloomOptions = nil
        self.glowPostProcessingEnabled = false
        self.appliedGlowBloom = nil
        self.textModeAccount = nil
        self.textureFetchSource.clearAll()
        // The stored camera preset file survives logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding and the live
        // camera state are dropped. The core resets its own
        // camera state on disconnect.
        self.cameraAccount = nil
        self.cameraState = nil
        self.leapCameraReply = nil
        // U-66: the Director track files survive logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding, the in-memory
        // track and the player state are dropped. Playback
        // ends with the session (the player resets, the
        // pre-play view is gone with the session).
        self.directorAccount = nil
        self.directorPlayer.reset()
        self.directorTrack = nil
        self.directorTrackNames = []
        self.directorPlaybackState = .idle
        self.directorPlayheadSeconds = 0.0
        self.directorDenial = nil
        self.directorValidationErrors = []
        self.directorIsRecording = false
        self.directorUndoStack = []
        self.directorRedoStack = []
        self.directorCanUndo = false
        self.directorCanRedo = false
        // E-3: a light never survives logout into the next
        // region — the registry is per-session state.
        self.clearLights()
        // Script dialogs (mirror cycle 37): unanswered
        // dialogs never survive logout — the queue is
        // per-session state, cleared like the trunk's
        // connect-clear.
        self.clearScriptDialogs()
        // Group chat / notices / offers (mirror cycle 82,
        // PR #5): groups, sessions, notices, invites,
        // offers, transcript lines and attachment answers
        // never survive logout.
        self.expireAndResetNotificationsOnLogout()
        self.clearGroupChat()
        // Killer Frost water prims (mirror cycle 85): the
        // marker tracker, parsed settings, plan cache and
        // pending fetches never survive logout.
        self.clearWaterPrimPlans()
        // Reflections cubemap (mirror cycle 93): the
        // manager, the region-water bind and the sync
        // throttle never survive logout — a cubemap
        // built for one region must never rebind into
        // the next.
        self.clearEnvironmentState()
        // L$ payments (mirror cycle 77): balance, notices
        // and any open payment target never survive logout.
        self.clearPaymentState()
        self.inventorySnapshot = InventorySnapshot()
        self.wearablesController.resetForDisconnect()
        self.activeGestureIds = []
        // GPU texture eviction (design §6): a texture never
        // survives logout into the next region — the store
        // is per-session state.
        self.clearTextures()
        // Mesh LOD (design §6): a mesh never survives
        // logout into the next region — the store is
        // per-session state.
        self.clearMeshLods()
        // LOD UI (design §6, mirror cycle 14): the stored
        // LOD preferences survive logout (per-account, NOT
        // cleared on connect/disconnect) — only the live
        // account binding is dropped. The debug snapshot is
        // session state, never persisted: on logout it is
        // gone, and on the next login the overlay starts
        // at "—" until the first frame.
        self.lodAccount = nil
        self.clearLodDebugSnapshot()
        // Streaming cache (mirror cycle 75): the cached
        // bytes survive logout (per-account, NOT cleared)
        // — only the live manager reference, the
        // controller, the account binding and the
        // overview are dropped. The next login rebuilds
        // the manager on the same per-account root and
        // the scan picks the persisted entries back up.
        self.cacheAccount = nil
        self.cacheManager = nil
        self.streamingCacheController = nil
        self.cacheOverviewCoordinator.reset()
        self.cacheOverview = nil
        // Background asset cache engine (mirror cycle 120):
        // stop the writer/monitor/prefetch timers; the
        // cached bytes survive logout (per-account, NOT
        // cleared) — only the live engine is dropped. The
        // next login rebuilds it on the same manager root.
        self.backgroundCacheEngine?.stop()
        self.backgroundCacheEngine = nil
        // Retry-teleport race hardening (mirror cycle 15):
        // a teleport session never survives logout into the
        // next region — the mirror is per-session state.
        self.stopTeleportObservation()
        self.teleportSessionStore.cancelTeleportSession()
        self.teleportSession = nil
        self.mapServerURL = nil
        self.hasVerifiedHeadingYaw = false
        // Voice gate & WebRTC engine teardown: cancel reactive
        // collectors and 10 Hz spatial tick, release the engine
        // cleanly, clear cached TURN/ICE servers, and reset all
        // published voice state.
        self.stopVoiceObservers()
        self.stopVoiceSpatialTick()
        self.voiceEngine?.release()
        self.voiceEngine = nil
        self.voiceGridKey = nil
        self.lastObservedRegionHandle = nil
        self.lastObservedParcelLocalId = nil
        self.voiceCameraForward = nil
        self.voiceCoordinator.onDisconnect()
        self.microphoneMuted = self.voiceCoordinator.microphoneMuted
        self.updateVoiceSessionState(.idle)
        self.isPushToTalkActive = false
        self.voiceListenOnly = false
        self.voiceAudioInterrupted = false
        self.voiceMicrophonePermissionDenied = false
        self.voiceActiveSpec = nil
        self.voiceLastGroupTarget = nil
        self.voiceChannelLabel = "Not connected"
        self.voiceStatusMessage = nil
        self.voicePeerGains = [:]
        self.microphoneMuted = VoiceParityPolicy.initialMicrophoneMuted
        self.voiceAvailability = .unknown
        self.microphoneMuted = self.voiceCoordinator.microphoneMuted
        self.voiceSessionState = .idle
        self.voiceFailureMessage = nil
        self.isPushToTalkActive = false
        // U-62: moderation state belongs to the session just
        // left — the menu, the participant list, the self-
        // mute flag and the last status line are all gone on
        // logout. The stored settings file survives logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding is dropped.
        self.voiceProcessingAccount = nil
        self.isVoiceModerator = false
        self.voiceParticipants = []
        self.selfModeratorMuted = false
        self.selfModeratorMutedNotice = nil
        self.voiceModerationStatus = nil
        // U-67: the session flag is cleared with the
        // session (T17) — the live binding, the nearby
        // snapshot and the last push result are all gone
        // on logout. The stored file survives logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding is dropped, and
        // the next login re-pushes the stored value.
        self.recordingConsentAccount = nil
        self.recordingConsent = RecordingConsent.defaultConsent
        self.nearbyRecordingConsent = []
        self.recordingConsentPush = .noSession
        // U-63: the stored language file survives logout
        // (per-account, NOT cleared on connect/disconnect)
        // — only the live account binding is dropped, and
        // the next login re-pushes the stored value. The
        // live preference falls back to the REMEMBERED
        // account's stored value (D-LANG-5 — a remembered
        // account is a chosen one), or the viewer default
        // when there is none, so the login screen never
        // shows the previous account's language as its
        // own when nothing was remembered.
        self.languageAccount = nil
        self.languagePreference = self.rememberedLanguagePreference()
        self.languagePush = .noSession
        // World input (mirror cycle 78): the stored
        // config file survives logout (per-account, NOT
        // cleared on connect/disconnect) — only the live
        // account binding is dropped, and the next login
        // re-loads the stored value. Held movement keys
        // are cleared with the session — a key held
        // across logout must never keep the avatar moving
        // on the next login.
        self.worldInputAccount = nil
        self.worldInputController.clearHeld()
        // Layout packs + theme (mirror cycle 35): the stored
        // appearance file survives logout (per-account, NOT
        // cleared on connect/disconnect) — only the live
        // account binding is dropped, and the next login
        // re-loads the stored value. The live appearance
        // falls back to the REMEMBERED account's stored
        // value, or the polished / ink defaults when there
        // is none, so the login screen never wears the
        // previous account's theme as its own.
        self.appearanceAccount = nil
        let rememberedAppearance = self.rememberedAppearance()
        self.applyAppearance(
            layoutKey: rememberedAppearance.layoutKey,
            paletteKey: rememberedAppearance.paletteKey,
            glassEffectsEnabled: rememberedAppearance.glassEffectsEnabled
        )
        // U-65: the stored Omnifilter + CmdLine files survive
        // logout (per-account, NOT cleared on
        // connect/disconnect) — only the live account
        // bindings are dropped, and the next login re-pushes
        // the stored values. The filter log is session state:
        // the core clears it on disconnect, and the mirror
        // is cleared here with it.
        self.omnifilterAccount = nil
        self.cmdLineAccount = nil
        self.filterLogEntries = []
        self.state = nextState
    }

    // MARK: - Animesh (U-58)

    /// Push the current animesh preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected —
    /// the stored values are re-applied at the next login.
    func applyAnimeshSettings() {
        session?.setAnimeshSettings(settings: animeshPreferences.toBase())
    }

    /// Replace the animesh preferences for the logged-in account:
    /// persist under the account's key and push into the core when
    /// a session is live. The settings UI calls this; until it
    /// lands, the viewer defaults stand.
    func updateAnimeshPreferences(_ preferences: AnimeshPreferences) {
        animeshPreferences = preferences
        if let account = animeshAccount {
            preferences.save(gridKey: account.gridKey, name: account.name)
        }
        applyAnimeshSettings()
    }

    /// Replace the graphics render preferences for the logged-in
    /// account (mirror cycle 116): persist under the account's key.
    /// The settings UI calls this. There is no renderer application
    /// yet — the Metal world view does not exist, so the stored
    /// values are applied by the renderer leg when it lands
    /// (O116.5); until then the trunk defaults stand at the
    /// renderer and these prefs are settings-only.
    func updateGraphicsRenderPreferences(_ preferences: GraphicsRenderPreferences) {
        let clamped = preferences.clamped()
        graphicsRenderPreferences = clamped
        // The committed prefs carry the backend key: keep the
        // published selection in step (backend changes themselves
        // go through `setRenderBackend`, which also persists).
        renderBackend = RenderBackend.byKey(clamped.renderBackendKey)
        if let account = graphicsRenderAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
        // Keep bridged `lodFactor` and `drawDistance` synchronized
        // with `GraphicsRenderPreferences` as the single source of
        // truth.
        let reconciledLod = LodPreferences.reconciled(with: clamped, showLodDebug: showLodDebug)
        applyLodPreferences(reconciledLod)
        if let account = lodAccount {
            reconciledLod.save(gridKey: account.gridKey, name: account.name)
        }
        // A manual settings change re-arms adaptive quality from the
        // new preferences — the PC's `armAdaptiveQuality` on
        // settings apply. (An adaptive step does NOT come through
        // here; see `applyAdaptivePreset`.)
        armAdaptiveQuality()
    }

    // MARK: - 3D render backend (mirror cycle 177, trunk `24c0ee3d`)

    /// Select a 3D rendering backend: persist the key under the
    /// account, publish the selection, and re-evaluate the
    /// pre-flight against the already-probed capability (the
    /// trunk's `setRenderEngineBackend`). The world view is keyed
    /// by `renderBackend`, so the change tears the old engine
    /// down and mounts the new one when the renderer leg lands.
    func setRenderBackend(_ backend: RenderBackend) {
        var prefs = graphicsRenderPreferences
        prefs.renderBackendKey = backend.key
        graphicsRenderPreferences = prefs
        if let account = graphicsRenderAccount {
            prefs.save(gridKey: account.gridKey, name: account.name)
        }
        renderBackend = backend
        let cur = renderBackendStatus
        renderBackendStatus = RenderBackendProbe.evaluatePreFlight(
            requested: backend, capability: cur.capability)
    }

    /// Replace the live backend status — the renderer leg calls
    /// this with the `createEngineSelection` / init-failure
    /// result when it builds the world view (the trunk's
    /// `updateRenderBackendStatus`).
    func updateRenderBackendStatus(_ status: RenderBackendStatus) {
        renderBackendStatus = status
        renderBackend = status.activeBackend
    }

    /// Dismiss the auto-fallback notice (the trunk's
    /// `dismissRenderFallbackNotice`).
    func dismissRenderFallbackNotice() {
        guard !renderBackendStatus.noticeDismissed else { return }
        var status = renderBackendStatus
        status.noticeDismissed = true
        renderBackendStatus = status
    }

    // MARK: - Adaptive quality (mirror cycle 142, DeltaFPS)

    /// (Re)arm the adaptive-quality controller from the stored
    /// preferences — the PC `armAdaptiveQuality`, with the
    /// ceiling-erosion fix (D142.8): ceiling = the stored
    /// hand-picked ceiling when one exists, else the currently
    /// matched preset level, or Recommended (Mid) when the
    /// settings are custom. An adaptive step never writes the
    /// stored ceiling, so re-arming after a step — or on the next
    /// login — cannot ratchet the ceiling down to the stepped-down
    /// level. Off stays off.
    private func armAdaptiveQuality() {
        let prefs = graphicsRenderPreferences
        let ceiling = prefs.adaptiveQualityCeilingLevel
            ?? WorldRenderOptimization.matchingPreset(
                prefs.snapshot(shadowDetail: shadowDetail, glowOn: glowOn)
            )?.rawValue ?? GraphicsPreset.recommended.rawValue
        adaptiveQualitySession.arm(enabled: prefs.adaptiveQualityEnabled, ceilingLevel: ceiling)
        adaptiveQualityStatus = adaptiveQualitySession.statusText
    }

    /// The user picked a preset by hand (tier chip, slider commit
    /// to an exact preset, Reset to Recommended) — the PC
    /// `applyGraphicsPresetFromUi` re-pin: the picked preset
    /// becomes the ceiling and the applied level. Called by the
    /// settings view after it commits the preset. The picked level
    /// is ALSO stored as the ceiling (D142.8) — this is the only
    /// write to `adaptiveQualityCeilingLevel`; an adaptive step
    /// never writes it. Stored even while adaptive quality is off,
    /// so turning it on later arms at the preset the user last
    /// chose. The session re-pin itself is a no-op while off.
    func noteUserPreset(_ preset: GraphicsPreset) {
        var prefs = graphicsRenderPreferences
        prefs.adaptiveQualityCeilingLevel = preset.rawValue
        graphicsRenderPreferences = prefs
        if let account = graphicsRenderAccount {
            prefs.save(gridKey: account.gridKey, name: account.name)
        }
        adaptiveQualitySession.onUserPreset(preset)
        adaptiveQualityStatus = adaptiveQualitySession.statusText
    }

    /// THE FPS-FEED SEAM. The future Metal world view calls this
    /// with each computed FPS value (~2/sec, the PC `onFpsSample`
    /// cadence); a sustained low/high run steps the applied preset
    /// down/up, never above the user's ceiling. Called by NOTHING
    /// today — the world view does not exist — so this is dead
    /// code with an honest name until the renderer leg wires it.
    /// Never call it with a guessed or fabricated frame rate.
    func feedAdaptiveFpsSample(_ fps: Int) {
        guard let decision = adaptiveQualitySession.feed(fps: fps),
              let target = decision.targetLevel else { return }
        applyAdaptivePreset(GraphicsPreset.byLevel(target), reason: decision.reason)
    }

    /// Apply an adaptive step: the preset's fields land in the
    /// stored preferences and persist — but the controller is NOT
    /// re-armed, so the ceiling stays the user's original preset
    /// (the PC re-pins `currentLevel` after applying for exactly
    /// this reason; here the session already holds it).
    private func applyAdaptivePreset(_ preset: GraphicsPreset, reason: String) {
        let next = graphicsRenderPreferences.applyingPreset(preset).clamped()
        graphicsRenderPreferences = next
        if let account = graphicsRenderAccount {
            next.save(gridKey: account.gridKey, name: account.name)
        }
        let reconciledLod = LodPreferences.reconciled(with: next, showLodDebug: showLodDebug)
        applyLodPreferences(reconciledLod)
        if let account = lodAccount {
            reconciledLod.save(gridKey: account.gridKey, name: account.name)
        }
        adaptiveQualityStatus = "Adaptive quality stepped to \(preset.label) (\(reason))"
    }

    /// The animesh roots the core knows in this region, as the
    /// SwiftUI layer consumes them. Empty until ObjectUpdate
    /// traffic reports a linkset root carrying the 0x70 flag; the
    /// local OpenSim sends no 0x70, so this stays empty there.
    func animeshSnapshot() -> [AnimeshControlAvatar] {
        guard let session else { return [] }
        return session.animesh.snapshot().map { record in
            AnimeshControlAvatar(
                id: record.objectId.description,
                rootLocalId: record.rootLocalId,
                rigResolved: record.rigResolved
            )
        }
    }

    /// True when this full id is a known animesh root — the control
    /// avatar's identity (`AnimeshStore.isAnimesh`, U-57's
    /// `isControlAvatar`). The string must be a canonical UUID;
    /// anything else is not an animesh.
    func isAnimesh(rootId: String) -> Bool {
        guard let session, let id = Uuid.companion.parse(text: rootId) else { return false }
        return session.animesh.isAnimesh(id: id)
    }

    /// Resolve one animesh root's rig (U-58): fetch the root mesh
    /// asset and resolve its skin against the avatar skeleton.
    /// `localId` may name the root or any of its children — the
    /// core resolves the linkset root first. Returns false when the
    /// object is unknown, not part of a known animesh, not a mesh,
    /// or its rig is already resolved. Call only while
    /// `rigResolved` is false; a skinless mesh or a failed fetch
    /// settles the record without a binding.
    func requestAnimeshRig(localId: Int64) -> Bool {
        guard let session else { return false }
        return session.requestAnimeshRig(localId: localId)
    }

    /// Ask for the rig of every known animesh root whose rig has
    /// not settled yet — the one call the renderer loop needs per
    /// region change. Returns how many fetches actually started.
    @discardableResult
    func requestAnimeshRigsForUnresolved() -> Int {
        guard let session else { return 0 }
        var started = 0
        for record in session.animesh.snapshot() where !record.rigResolved {
            if session.requestAnimeshRig(localId: record.rootLocalId) {
                started += 1
            }
        }
        return started
    }

    /// The blended joint pose of one animesh root (U-58): the
    /// subject-generic pose with the root's full id as the subject —
    /// the ObjectAnimation feed drives it, the poser overrides
    /// apply to it like any avatar's. Empty while no animation is
    /// running for the root. The renderer samples this per frame;
    /// `now` is the shell-side animation clock (see
    /// `animationNow`).
    func animeshPose(rootId: String) -> [String: JointPose] {
        guard let session, let id = Uuid.companion.parse(text: rootId) else { return [:] }
        return session.animeshPose(rootId: id, now: animationNow)
    }

    /// The exact pose-aware bound of an animesh root's rigged mesh
    /// (U-58), in the animesh's local space — the U-31
    /// `riggedAttachmentBounds` shape with the animesh record in
    /// place of the attachment record. Nil while the mesh has not
    /// arrived or the rig is unresolved: the renderer draws the
    /// animesh unculled until then.
    func animeshBounds(rootId: String) -> Aabb? {
        guard let session, let id = Uuid.companion.parse(text: rootId) else { return nil }
        return session.animeshBounds(rootId: id, now: animationNow)
    }

    /// This animesh root's own ARC total (U-58), or nil when it has
    /// not been computed yet — the control-avatar cost the
    /// renderer's budget reads (goldens 2770: +1250 base term +
    /// 1000 surcharge over the volume cost). Attached roots also
    /// join their owner's total; in-world roots live only here.
    func controlAvatarComplexity(rootId: String) -> Int64? {
        guard let session, let id = Uuid.companion.parse(text: rootId) else { return nil }
        return session.controlAvatarComplexityFor(id: id)?.int64Value
    }

    /// This avatar's ARC total, or nil when it has not been
    /// computed yet. An animesh root's own total answers here too
    /// (the control-avatar map is the fallback) — the single call
    /// the U-57 render decision reads per id.
    func avatarComplexity(id: String) -> Int64? {
        guard let session, let uuid = Uuid.companion.parse(text: id) else { return nil }
        return session.complexityFor(id: uuid)?.int64Value
    }

    /// The pure render decision for one id at a shell-supplied
    /// visibility rank (self = 1) — the U-57 decision the renderer
    /// applies to avatars and control avatars alike. Control
    /// avatars are exempt from the only-myself / friends-only
    /// hiding modes by construction (`RenderAvatarFriendsOnly`
    /// "does not affect inworld control avatars (animeshes), nor
    /// self").
    func renderDecisionFor(id: String, visibilityRank: Int) -> RenderDecision? {
        guard let session, let uuid = Uuid.companion.parse(text: id) else { return nil }
        return session.renderDecisionFor(id: uuid, visibilityRank: Int32(visibilityRank))
    }

    /// Seconds since this session was constructed, approximating
    /// the core's animation clock. The core's `animationNow()` is
    /// private and counts from `TimeSource.Monotonic` at
    /// `ViewerSession` construction (`ViewerSession.kt:402,2861`);
    /// Kotlin default arguments do not cross into Swift, so
    /// `animeshPose` / `animeshBounds` must be passed `now`
    /// explicitly. This value tracks the same origin to within the
    /// sub-millisecond construction gap, plus any wall-vs-monotonic
    /// drift over a long session (system clock steps). A pose sampled
    /// with it is phase-correct to that drift — good enough to draw
    /// with, and the first Xcode build must pin it against a pose
    /// sampled at a known core time. The honest fix is a public
    /// core clock accessor; the shell cannot manufacture the core's
    /// monotonic origin from outside.
    private var animationNow: Double {
        guard let createdAt = sessionCreatedAt else { return 0 }
        return Date().timeIntervalSince(createdAt)
    }

    // MARK: - Macros (U-59)

    /// The last automation-script run at login, waiting for the
    /// console to show it (see `consumeAutomationScriptResult`). A
    /// login-time script failure must not be silent — but it must
    /// also never block the login, so the result waits here instead
    /// of surfacing as an alert.
    private(set) var automationScriptResult: MacroRunSummary?

    /// Push the current macro preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected —
    /// the stored values are re-applied at the next login.
    func applyMacroSettings() {
        session?.updateMacroSettings(settings: macroPreferences.toBase())
    }

    /// Replace the macro preferences for the logged-in account:
    /// persist under the account's key and push into the core when
    /// a session is live. The console calls this; until it lands,
    /// the viewer defaults stand.
    func updateMacroPreferences(_ preferences: MacroPreferences) {
        let clamped = preferences.clamped()
        macroPreferences = clamped
        if let account = macroAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
        applyMacroSettings()
    }

    // MARK: - Omnifilter + CmdLine (U-65, base 679aebeb)

    /// Push the current Omnifilter preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected —
    /// the stored values are re-applied at the next login.
    ///
    /// TODO(first-Xcode-build): pin the
    /// `updateOmnifilterSettings(settings:)` call shape against the
    /// built framework's generated header.
    func applyOmnifilterSettings() {
        session?.updateOmnifilterSettings(settings: omnifilterPreferences.toBase())
    }

    /// Replace the Omnifilter preferences for the logged-in account:
    /// persist under the account's key and push into the core when
    /// a session is live. The Message Rules sheet calls this; until
    /// it lands, the viewer defaults stand (OFF).
    func updateOmnifilterPreferences(_ preferences: OmnifilterPreferences) {
        omnifilterPreferences = preferences
        if let account = omnifilterAccount {
            preferences.save(gridKey: account.gridKey, name: account.name)
        }
        applyOmnifilterSettings()
    }

    /// Push the current CmdLine preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected.
    ///
    /// TODO(first-Xcode-build): pin the
    /// `updateCmdLineSettings(settings:)` call shape against the
    /// built framework's generated header.
    func applyCmdLineSettings() {
        session?.updateCmdLineSettings(settings: cmdLinePreferences.toBase())
    }

    /// Replace the CmdLine preferences for the logged-in account:
    /// persist under the account's key and push into the core when
    /// a session is live. The Chat Commands tab calls this; until
    /// it lands, the viewer defaults stand (ON).
    func updateCmdLinePreferences(_ preferences: CmdLinePreferences) {
        cmdLinePreferences = preferences
        if let account = cmdLineAccount {
            preferences.save(gridKey: account.gridKey, name: account.name)
        }
        applyCmdLineSettings()
    }

    /// Re-read the core's visible filter log and publish it for the
    /// filter-log tab. The core caps the log at 200 rows, newest
    /// last. Called when the Message Rules sheet appears and on the
    /// tab's Refresh — the log is polled, not pushed (WinUI spec §4:
    /// no 1 Hz event flood, no new event kind); a live StateFlow
    /// collector is the follow-up.
    ///
    /// TODO(first-Xcode-build): pin the `filterLog` `.value` read
    /// and the `FilterLogEntry` field spellings (`timestampMs`,
    /// `ruleName`, `action`) against the built framework's generated
    /// header.
    func refreshFilterLog() {
        guard let session else {
            filterLogEntries = []
            return
        }
        filterLogEntries = ((session.filterLog.value_ as? [linkpoint_base.FilterLogEntry]) ?? [])
            .map { FilterLogEntryRow(base: $0) }
    }

    /// Clear the visible filter log (the view only — the stored
    /// rules are untouched; the log is not persisted).
    func clearFilterLog() {
        session?.clearFilterLog()
        filterLogEntries = []
    }

    /// Import one Firestorm notecard body as a rule set named
    /// `name` (D65.12): the body is parsed by the core's
    /// `OmnifilterNotecard`, the set is stored under the name given
    /// here (the body's own name is ignored), and a duplicate name
    /// is rejected. The inventory read itself (fetching the
    /// notecard asset) is the caller's — this takes the body text.
    /// On success the stored preferences are refreshed from the
    /// core's answer and persisted.
    ///
    /// TODO(first-Xcode-build): pin the
    /// `OmnifilterImportResultImported` /
    /// `OmnifilterImportResultRejected` subclass spellings and
    /// their `ruleSet` / `reason` fields against the built
    /// framework's generated header.
    func importOmnifilterRuleSet(
        name: String, body: String,
        completion: @escaping (OmnifilterImportOutcome) -> Void
    ) {
        guard let session else {
            completion(.rejected(reason: "Not connected — log in to import a rule set."))
            return
        }
        let result = session.importOmnifilterRuleSet(name: name, body: body)
        if result is OmnifilterImportResult.Imported {
            // The core stored the set — re-read the live document
            // so the sheet shows the imported rules, then persist.
            guard let settings = session.omnifilterSettings.value_ as? OmnifilterSettings else {
                completion(.rejected(reason: "The import did not return a known result."))
                return
            }
            omnifilterPreferences = OmnifilterPreferences(base: settings)
            if let account = omnifilterAccount {
                omnifilterPreferences.save(gridKey: account.gridKey, name: account.name)
            }
            completion(.imported)
        } else if let rejected = result as? OmnifilterImportResult.Rejected {
            completion(.rejected(reason: rejected.reason))
        } else {
            completion(.rejected(reason: "The import did not return a known result."))
        }
    }

    /// Export one rule set as a Firestorm notecard body
    /// (`omnifilter_rule_set` v4), or nil when no set has that name.
    /// The inventory write itself (creating the notecard item) is a
    /// follow-up — no notecard-create verb exists in the core yet —
    /// so the sheet shows this body text to copy.
    func exportOmnifilterRuleSet(name: String) -> String? {
        session?.exportOmnifilterRuleSet(name: name)
    }

    /// The Omnifilter settings as the core's LLSD v1 file text
    /// (inspection/export only — the shell never parses it back).
    func omnifilterSettingsText() -> String? {
        session?.omnifilterSettingsText()
    }

    /// The CmdLine settings as the core's `# linkpoint-cmdline v1`
    /// text (inspection/export only).
    func cmdLineSettingsText() -> String? {
        session?.cmdLineSettingsText()
    }

    /// Run one composer line through the chat pipeline (U-65 §6.1):
    /// trim → `/lua` prefix first (U-59, never chat, never a CmdLine
    /// word) → chat-type/channel triggers (`/me`, `/whisper`, `/shout`,
    /// `/<channel>`) → the core's `sendChatLine` (with resolved `chatType`
    /// and `channel`; CmdLine word matching only intercepts channel 0).
    ///
    /// TODO(first-Xcode-build): pin the `sendChatLine(text:chatType:channel:)`
    /// completion-handler spelling (a suspend fun returning Bool)
    /// against the built framework's generated header.
    /// Send a local chat line with explicit Whisper/Say/Shout mode and
    /// channel (Requirement 2). Delegates to the unified `ChatComposer.classify`
    /// pipeline preserving trim -> `/lua` -> triggers -> channel-0 CmdLine -> chat.
    func sendChatLine(
        _ line: String,
        mode: LocalChatMode,
        channel: Int32,
        completion: @escaping (ChatComposerOutcome) -> Void
    ) {
        let range = LocalChatSpeechRange(rawValue: Int(mode.rawValue)) ?? .say
        sendChatLine(line, speechRange: range, channel: Int(channel), completion: completion)
    }

    func sendChatLine(
        _ line: String,
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        completion: @escaping (ChatComposerOutcome) -> Void
    ) {
        guard let session else {
            completion(.notConnected)
            return
        }
        // The pipeline classification is the tested pure function
        // (ChatComposer.classify) — the bridge performs only the
        // side effects it names. The `.cmdLineCandidate` and `.chat`
        // routes both go through the core's `sendChatLine`: the core
        // runs the word match on channel 0 and consumes the line when
        // a word matches, or sends it as chat with the resolved
        // `chatType` and `channel` otherwise.
        switch ChatComposer.classify(
            line: line,
            luaPrefix: macroPreferences.commandPrefix,
            cmdLine: cmdLinePreferences,
            speechRange: speechRange,
            channel: channel
        ) {
        case .empty:
            completion(.empty)
        case .macro:
            // A chat-line macro, not a console line: the source is
            // CHAT_LINE (U-59), never sent to public chat.
            session.runMacroCommand(
                line: line.trimmingCharacters(in: .whitespacesAndNewlines), source: .chatLine
            ) { [weak self] _, _ in
                Task { @MainActor in
                    self?.refreshGroupChat()
                    completion(.macro)
                }
            }
        case .cmdLineCandidate(_, let text, let chatType, let resolvedChannel),
             .chat(let text, let chatType, let resolvedChannel):
            session.sendChatLine(
                text: text,
                chatType: Int32(chatType),
                channel: Int32(resolvedChannel)
            ) { [weak self] consumed, error in
                guard let self else { return }
                Task { @MainActor in
                    if error != nil {
                        completion(.notConnected)
                    } else if consumed?.boolValue == true {
                        self.refreshGroupChat()
                        completion(.consumed)
                    } else {
                        self.refreshGroupChat()
                        completion(.sent)
                    }
                }
            }
        }
    }

    /// The logged-in account's saved automation script, or nil when
    /// there is no account, no file, or the file cannot be read.
    /// The console offers the starter script when this is nil.
    func loadAutomationScriptText() -> String? {
        guard let account = macroAccount else { return nil }
        return MacroScriptStore.load(
            gridKey: account.gridKey, name: account.name,
            scriptName: macroPreferences.automationScriptName
        )
    }

    /// Save script text as the logged-in account's automation
    /// script. False when there is no account or the write failed —
    /// the console reports it instead of pretending the save landed.
    @discardableResult
    func saveAutomationScriptText(_ text: String) -> Bool {
        guard let account = macroAccount else { return false }
        return MacroScriptStore.save(
            text, gridKey: account.gridKey, name: account.name,
            scriptName: macroPreferences.automationScriptName
        )
    }

    /// Runs the logged-in account's automation script once, as
    /// LOCAL_FILE. A missing or empty file is not an error — nothing
    /// runs. Called once per login (see `finishLogin`); the result
    /// waits in `automationScriptResult` for the console.
    private func runAutomationScript() {
        guard let session, let account = macroAccount else { return }
        guard
            let text = MacroScriptStore.load(
                gridKey: account.gridKey, name: account.name,
                scriptName: macroPreferences.automationScriptName
            ),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return
        }
        runMacro(text: text, source: .localFile, session: session) { [weak self] summary in
            guard let self else { return }
            Task { @MainActor in
                self.automationScriptResult = summary
            }
        }
    }

    /// Take the waiting login-time script result, if any, and clear
    /// it — the console consumes it once when it opens, so a second
    /// opening never shows the same run twice. A run that finishes
    /// while the console is already open waits here until the next
    /// opening; re-running from the console shows a fresh result.
    func consumeAutomationScriptResult() -> MacroRunSummary? {
        let result = automationScriptResult
        automationScriptResult = nil
        return result
    }

    /// Run script text from the console as the automation-script
    /// file's source (LOCAL_FILE). The console saves the text
    /// separately; this call only runs what it is given.
    func runAutomationScriptText(_ text: String, completion: @escaping (MacroRunSummary) -> Void) {
        guard let session else {
            completion(MacroRunSummary(
                outcomeText: "failed", stepsUsed: 0, logLines: [],
                errorText: "Not connected — log in to run a macro."
            ))
            return
        }
        runMacro(text: text, source: .localFile, session: session, completion: completion)
    }

    /// Run one `/lua …` line from the console. The core strips the
    /// configured command prefix when present; the rest is one
    /// command or one `on` registration. An LSL line never reaches
    /// here — LSL is a grid source, not a console one.
    func runConsoleCommand(line: String, completion: @escaping (MacroRunSummary) -> Void) {
        guard let session else {
            completion(MacroRunSummary(
                outcomeText: "failed", stepsUsed: 0, logLines: [],
                errorText: "Not connected — log in to run a macro."
            ))
            return
        }
        session.runMacroCommand(line: line, source: .console) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                completion(self.summarizeRun(result, error: error))
            }
        }
    }

    /// The callbacks the engine currently holds, in registration
    /// order — what the console's callback status shows. Empty
    /// until a script or command line registers an `on` line; the
    /// core forgets them all on the next connect (`macros.clear()`).
    func registeredMacroCallbacks() -> [MacroCallbackSummary] {
        guard let session else { return [] }
        return session.macros.registeredCallbacks.map { callback in
            let kind: String
            switch callback.kind {
            case .chat: kind = "chat"
            case .im: kind = "im"
            default: kind = "?"
            }
            let from = callback.fromId.map { "from \($0.description)" } ?? "from anyone"
            // The command word is the type name before the `(` in
            // the command's description (e.g. `Say(text=..., ...)`).
            let commandWord = String(describing: callback.command)
                .split(separator: "(", maxSplits: 1).first.map(String.init) ?? "?"
            return MacroCallbackSummary(
                kind: kind,
                fromText: from,
                commandWord: commandWord,
                sourceText: macroSourceText(callback.source)
            )
        }
    }

    /// One `runMacro` call through the Kotlin/Native completion
    /// handler, mapped to the console's summary shape. Kotlin
    /// suspend functions export with a completion handler carrying
    /// the result and the error (see the login call above); a
    /// transport-level error arrives as `error`, a macro-level
    /// failure arrives inside the result.
    private func runMacro(
        text: String, source: MacroSource, session: ViewerSession,
        completion: @escaping (MacroRunSummary) -> Void
    ) {
        session.runMacro(text: text, source: source) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                completion(self.summarizeRun(result, error: error))
            }
        }
    }

    /// Map a core run result to the console's summary. A missing
    /// result with no error means the core answered with nothing —
    /// reported as a failure, never as a success.
    private func summarizeRun(_ result: MacroRunResult?, error: Error?) -> MacroRunSummary {
        if let error {
            return MacroRunSummary(
                outcomeText: "failed", stepsUsed: 0, logLines: [],
                errorText: "Could not run the macro: \(error.localizedDescription)"
            )
        }
        guard let result else {
            return MacroRunSummary(
                outcomeText: "failed", stepsUsed: 0, logLines: [],
                errorText: "The core answered with no result."
            )
        }
        let outcome: String
        switch result.outcome {
        case .completed: outcome = "completed"
        case .stopped: outcome = "stopped"
        case .failed: outcome = "failed"
        default: outcome = "unknown"
        }
        return MacroRunSummary(
            outcomeText: outcome,
            stepsUsed: Int(result.stepsUsed),
            logLines: result.log,
            errorText: result.error.map { macroErrorText($0) }
        )
    }

    /// One macro error as human-readable text, with its line
    /// number where the core carries one. The flattened nested
    /// names (`MacroErrorParseError`, …) are the Kotlin/Native
    /// spelling of the core's nested `MacroError` data classes —
    /// TODO(first-Xcode-build): pin them against the built
    /// framework's generated header. Anything unrecognized falls
    /// back to the Kotlin `toString`, which for the data classes
    /// still carries the line number (e.g.
    /// `ParseError(line=3, message=…)`), and for the
    /// `BudgetExceeded` object reads exactly that.
    private func macroErrorText(_ error: MacroError) -> String {
        if let parse = error as? MacroErrorParseError {
            return "line \(parse.line): \(parse.message)"
        }
        if let unknown = error as? MacroErrorUnknownCommand {
            return "line \(unknown.line): unknown command '\(unknown.command)'"
        }
        if let denied = error as? MacroErrorDenied {
            return "denied: \(denied.action) — \(denied.reason)"
        }
        if let failed = error as? MacroErrorActionFailed {
            return "\(failed.action) failed: \(failed.cause)"
        }
        return String(describing: error)
    }

    /// A macro source in words, for the callback status list.
    private func macroSourceText(_ source: MacroSource) -> String {
        switch source {
        case .localFile: return "automation script"
        case .console: return "console"
        case .chatLine: return "chat line"
        case .uiCallback: return "UI"
        case .lsl: return "LSL"
        case .dbus: return "D-Bus"
        default: return "?"
        }
    }

    // MARK: - Script dialogs (llDialog / llTextBox, mirror cycle 37)

    /// Unanswered script dialogs, oldest first; the sheet shows the
    /// first (design §6, mirror cycle 37 — the Android trunk's
    /// `ViewerSession.dialogs`, da6e1b062). The queue lives in the
    /// bridge, in-memory only, cleared on logout and on the next
    /// login (the trunk's connect-clear) — dialogs are NOT persisted;
    /// a backgrounded-then-killed app loses unanswered dialogs
    /// exactly as the trunk's connect-clear does. The base offers
    /// flow is the source of truth: this queue is a cap-25
    /// drop-oldest mirror of the core's ScriptDialog offers, never
    /// a second decode.
    private(set) var scriptDialogs: [ScriptDialog] = []

    /// The base offers behind the mirrored dialogs, keyed by the
    /// shell dialog's id — the bridge answers/dismisses through the
    /// offer object the core already holds. Never exposed to a view.
    private var scriptDialogOffers: [String: linkpoint_base.PendingOffer.ScriptDialog] = [:]

    /// L$ balance (mirror cycle 77): the core's `balance`
    /// (`MoneyBalanceReply`, Low 313) as the last reply left it —
    /// nil until the first reply lands. The core is the authority;
    /// this is a read-only mirror, never a local ledger.
    private(set) var lindenBalance: Int?

    /// Session payment notices (mirror cycle 77): local-only until
    /// the base lands a `paymentNotices` feed (O-PAY-1) — today
    /// nothing is ever sent (live transfers are Joe-gated), so the
    /// list stays empty and the balance sheet shows its empty
    /// state honestly. Never fabricated from chat text.
    private(set) var paymentNotices: [PaymentNotice] = []

    /// Active L$ payment modal target (mirror cycle 77, the trunk's
    /// `ViewerHost.paymentTarget`): set by `openPaymentModal`, read
    /// by ConnectedView's payment sheet, cleared on dismiss/logout.
    private(set) var paymentTarget: PaymentTarget?

    /// Shell-local group-owned object state (mirror cycle 86,
    /// PR #18): the trunk keeps `_objectOwners`,
    /// `_groupOwnedObjects` and `groupNames` in `ViewerSession`;
    /// the base exposes none of them yet (BF-86-2), so this shell
    /// keeps the same four maps until the feed lands. `objectOwners`
    /// is the known owner id per object (group id for group-owned
    /// objects); `groupOwnedObjectIds` is the set of objects the
    /// grid reported as group-owned; `groupNamesById` is fed from
    /// the membership list in `refreshGroupChat` (a
    /// `UUIDGroupNameReply`-fed map is the base follow-up);
    /// `requestedGroupNames` records ids already demanded so a
    /// later send never re-asks. All four are per-session state,
    /// cleared with the payment state on login/logout.
    private var objectOwnerIds: [UUID: UUID] = [:]
    private var groupOwnedObjectIds: Set<UUID> = []
    private var groupNamesById: [UUID: String] = [:]
    private var requestedGroupNames: Set<UUID> = []

    /// This session's own agent id for the payment self-transfer
    /// guard — the connected session's agentId, or nil when not
    /// connected (the validator then skips the self check, exactly
    /// as the trunk does when `selfId` is null).
    var selfId: UUID? {
        if case .connected(let session) = state {
            return UUID(uuidString: session.agentId)
        }
        return nil
    }

    /// The queue the bridge mirrors into (cap 25, drop-oldest —
    /// React-Linkpoint's rule, the trunk's `MAX_PENDING_DIALOGS`).
    private var scriptDialogQueue = ScriptDialogQueue()

    /// Re-read the core's ScriptDialog offers and publish them for
    /// the dialog sheet. The core decodes ScriptDialog (Low 190)
    /// and routes it into `session.offers` as a
    /// `PendingOffer.ScriptDialog` — muted objects suppressed, the
    /// omnifilter auto-answer tried first (U-65) — so the shell only
    /// ever sees what the core did not auto-answer. Called when the
    /// connected view appears and when the dialog sheet appears —
    /// the offers are polled, not pushed (the `refreshFilterLog`
    /// idiom: no 1 Hz event flood, no new event kind); a live
    /// StateFlow collector is the follow-up.
    ///
    /// TODO(first-Xcode-build): pin the `offers` `.value` read and
    /// the `Uuid` → String conversion against the built framework's
    /// generated header. (The offer type is pinned: `be43fcad` —
    /// `linkpoint_base.PendingOffer.ScriptDialog`.)
    func refreshScriptDialogs() {
        guard let session else {
            clearScriptDialogs()
            return
        }
        var fresh: [ScriptDialog] = []
        var offers: [String: linkpoint_base.PendingOffer.ScriptDialog] = [:]
        for offer in (session.offers.value_ as? [linkpoint_base.PendingOffer]) ?? [] {
            guard let dialogOffer = offer as? linkpoint_base.PendingOffer.ScriptDialog,
                  let dialog = ScriptDialog(base: dialogOffer) else { continue }
            fresh.append(dialog)
            offers[dialog.id] = dialogOffer
        }
        scriptDialogQueue.replace(with: fresh)
        scriptDialogs = scriptDialogQueue.dialogs
        scriptDialogOffers = offers
    }

    /// Clear the mirrored dialogs (logout / next login). The core
    /// forgets its own offers on disconnect; the shell mirror is
    /// dropped with it.
    func clearScriptDialogs() {
        scriptDialogQueue = ScriptDialogQueue()
        scriptDialogs = []
        scriptDialogOffers = [:]
    }

    // MARK: - Group chat / notices / offers (mirror cycle 82, PR #5)

    /// The membership list (`session.groups`), as shell rows.
    private(set) var groupMemberships: [GroupMembership] = []
    /// The base's known group chat sessions (`groupStore.chats`).
    private(set) var groupChatSessions: [GroupChatSessionRow] = []
    /// The base's full group notices (`groupStore.notices`), oldest
    /// first (the base's map loses arrival order across the Swift
    /// bridge, so the rows are ordered by timestamp — the arrival
    /// order approximation, never claimed as exact).
    private(set) var groupNotices: [GroupNoticeRow] = []
    /// Unanswered chat-session invitations (`groupStore.invites`).
    private(set) var groupChatInvites: [GroupChatInviteRow] = []
    /// Answerable pending offers for the banner (Lure / Friend /
    /// Inventory / GroupInvite only — see refreshGroupChat).
    private(set) var pendingOffers: [PendingOfferRow] = []
    /// Group-chat transcript lines: the base `chat` flow filtered
    /// to ChatKind.IM rows with a session id (the group id). The
    /// 1-to-1 list never sees these rows — the view filters by
    /// group, exactly as the trunk filters its groupChat map.
    private(set) var groupChatEntries: [GroupChatEntry] = []
    /// A group to open from outside the Groups sheet (the trunk's
    /// `ViewerHost.groupTarget`); the sheet consumes it on open.
    private(set) var groupTarget: GroupTarget?

    /// The base offers behind the banner rows, keyed by the shell
    /// row's id — the bridge answers through the offer object the
    /// core already holds. Never exposed to a view.
    private var pendingOfferBases: [String: linkpoint_base.PendingOffer] = [:]
    /// The base notices behind the notice rows, keyed by notice id.
    private var groupNoticeBases: [String: linkpoint_base.GroupNotice] = [:]
    /// The base invites behind the invite rows, keyed by session id.
    private var groupChatInviteBases: [String: linkpoint_base.GroupChatInvite] = [:]
    /// Shell-local notice-attachment answers, keyed by notice id
    /// string: the base `GroupNotice` carries NO attachment state
    /// (B82-3), so the shell remembers what the resident tapped.
    /// Cleared on logout with everything else per-session.
    private var noticeAttachmentStates: [String: GroupNoticeAttachmentState] = [:]

    // MARK: - Chat modernisation (mirror cycle 139, be19cf5b slice 2)

    /// The signed-in resident's full name ("First Last"), from
    /// the connected session — the mention target. Nil while
    /// logged out.
    var signedInDisplayName: String? {
        if case .connected(let session) = state { return session.displayName }
        return nil
    }

    /// Per-group notification snoozes for this account:
    /// group id -> snooze expiry epoch ms. Loaded from this
    /// account's file at login, saved on every change; cleared
    /// (in memory) on logout — the file keeps the state for the
    /// next login.
    private(set) var groupSnoozes: [UUID: Int64] = [:]
    /// The account the in-memory snoozes belong to.
    private var groupSnoozeAccount: (gridKey: String, name: String)?
    /// Per-account inventory favourites for this account:
    /// starred item ids. Loaded from this account's
    /// UserDefaults entry at login, saved on every change;
    /// cleared (in memory) on logout — the store keeps the
    /// state for the next login. Mirror cycle 140.
    private(set) var inventoryFavouriteIds: Set<UUID> = []
    /// The account the in-memory favourites belong to.
    private var inventoryFavouritesAccount: (gridKey: String, name: String)?

    /// Saved login accounts (mirror cycle 341, Android
    /// a60b1d1c `ViewerHost.savedAccounts`): the login screen's
    /// quick-pick chips + the in-world Alt Switcher sheet.
    /// Published so both surfaces follow a login-time record.
    /// Loaded once at bridge init from the UserDefaults JSON
    /// store; the store keeps the list across logout — only
    /// the live session state clears there, never this list.
    private(set) var savedProfiles: [LoginProfile] = []

    /// Presence (mirror cycle 343, Android a60b1d1c
    /// `ViewerHost.setPresenceStatus` /
    /// `updatePresenceSettings` + `ViewerSession.presenceConfig`):
    /// the resident's Online / Away / Busy state, the Away &
    /// Busy auto-reply messages, and the Busy auto-decline-
    /// teleports flag. Published so the status chip, the
    /// settings sheet, and the Alt Switcher presence section
    /// all follow one value. Shell-local for now: no base
    /// surface mirrors this to the simulator yet (see
    /// LANDING-NOTE §7) — the config is held + persisted
    /// here, never faked as live on the grid.
    private(set) var presenceConfig: PresenceConfig = PresenceConfig()
    /// The IM auto-reply rate limiter (Android
    /// `PresenceAutoReplyPolicy`, 10 minutes per sender).
    /// Consulted by `presenceAutoReplyText` only — the
    /// receipt-path hook is a pending item (§7).
    private let presenceAutoReplyPolicy = PresenceAutoReplyPolicy()

    /// Quick-Prefs drawer state (mirror cycle 344, Android
    /// a60b1d1c `QuickPrefsDrawer.kt` + `ViewerHost` flows).
    /// Session-only unless noted: the grid verbs for Always
    /// Run / hover-height sync / fixed environment do not
    /// exist in linkpoint-base yet (U-67 in flight), so these
    /// hold + persist locally and are never faked as live on
    /// the grid (same honesty rule as cycle 343's presence).
    /// Published so the drawer follows one value.
    /// Always Run (Android `ViewerSession._alwaysRun`,
    /// default false). Session-only: the `setAlwaysRun`
    /// message send is pending the base verb.
    var quickPrefsAlwaysRun: Bool = false
    /// Hover height in metres, clamped to ±0.50, dead-zoned
    /// at 0.004 (spec §3.4, T6). Persisted per avatar (trunk
    /// key `avatar_hover_z_<UUID>`); grid sync pending.
    var quickPrefsHoverHeight: Float = 0
    /// Flight Mode switch state (Android WorldScreen-local
    /// `fly`). Session-only UI state: the climb logic has no
    /// iOS owner until the world view lands.
    var quickPrefsIsFlying: Bool = false
    /// Active sky preset highlight (T4: local fiction — never
    /// read back from the environment). Default Region.
    var quickPrefsSkyPreset: QuickSkyPreset = .region
    /// Active camera preset highlight (T4: local fiction).
    /// Default Rear.
    var quickPrefsCameraPreset: QuickCameraPreset = .rear
    /// Max avatar complexity in ARC (trunk key
    /// `max_avatar_complexity`, default 120,000). Quantised
    /// to 5,000-ARC steps on write (T17).
    var quickPrefsMaxAvatarComplexity: Int = QuickPrefsMath.complexityDefault

    /// Movement dispatch state (mirror cycle 346 W1, Android
    /// a60b1d1c `WorldScreen.kt` dispatch loop +
    /// `ViewerSession.kt:5914` `setMovement`). SHELL-CARRIED:
    /// base `f251ca87` has no `setMovement` turn/mouselook/
    /// fromAutoPilot, no `AutoPilotState`, and no locomotion
    /// snapshot (B346-1–B346-3), so this leg holds the dispatch
    /// state locally and does NOT claim a grid AgentUpdate.
    /// The wire send is `movementWireState`, pending the base
    /// verb — the loop dispatches into `setMovement` below and
    /// the state is visible to the world view + diagnostics.
    /// Published locomotion snapshot (trunk `_locomotion`).
    var movementLocomotion = MovementLocomotionState()
    /// Shell AutoPilot state (trunk `autoPilot: StateFlow`,
    /// B346-2). Defaults Idle; manual input cancels it.
    var movementAutoPilotState = AutoPilotState.idle
    /// Pure AutoPilot state machine backing `followAvatar` /
    /// `stopFollowingAvatar` from the radar resident action sheet.
    @ObservationIgnored private var radarAutoPilotEngine = AutoPilotEngine()
    /// Whether the last dispatch reached the grid (B346-1).
    var movementWireState = MovementWireState.pendingBaseGapB346_1
    /// Last state handed to `setMovement` (nil until the loop
    /// runs once). Diagnostics + the world view read this, not
    /// the grid.
    private(set) var lastDispatchedMovement: MovementControlState?
    /// Body yaw in radians (0 faces east, trunk
    /// `ViewerSession.bodyYaw`). Updated by `setMovement`;
    /// the future world view / renderer feeds live yaw here —
    /// until then the loop holds the last dispatched yaw
    /// (never invented).
    private(set) var movementBodyYaw: Float = 0
    /// The W1 dispatch loop (16/33 ms ticks). Created by
    /// `startMovementDispatch`, cancelled by
    /// `stopMovementDispatch`. Nil until the world view asks
    /// for it — the loop never starts itself.
    private var movementDispatchLoop: MovementDispatchLoop?
    /// Camera-orbit callback wired by the active `WorldViewportHostView`
    /// so D-pad and hardware-key turn pulses orbit the camera rig.
    var onMovementOrbitYaw: ((Float) -> Void)?

    /// Movement-pad state (mirror cycle 347 W6, Android
    /// a60b1d1c `WorldScreen.kt` movement pad). The pad style
    /// (DPAD / JOYSTICK, staged-338 `MovementPreferences`)
    /// is published so the pad view follows it; the joystick
    /// state is stored for the dispatch feed; the pressed
    /// buttons are stored for the dispatch feed; the reset
    /// epoch bumps on every style change (§10.5 stale-stick
    /// fix — the pad recreates the joystick view on a bump).
    /// 338-GATED: `MovementControlStyle`,
    /// `MovementPreferences`, and `TouchJoystickState` all
    /// live in staged-338 `VirtualTouchJoystick.swift`.
    var movementControlStyle: MovementControlStyle = MovementPreferences.controlStyle()
    /// Counts style changes; the movement pad observes it.
    private(set) var movementJoystickResetEpoch: Int = 0
    /// Last joystick state the pad reported (staged-338
    /// `TouchJoystickState`). `.neutral` until the pad moves.
    private(set) var movementJoystickState = TouchJoystickState.neutral
    /// Held on-screen pad buttons (W6 DPad column + W7 Fly
    /// Up/Down), reported by the pad views.
    var movementPressedButtonsState = MovementPressedButtons.none

    /// The account the chat-log file belongs to (mirror cycle 340,
    /// Android a60b1d1c): set at login, cleared at logout. The file
    /// is per-account, never per-session — the transcript survives
    /// logout and reloads under the same account next login.
    private var chatLogAccount: (gridKey: String, name: String)?
    /// Highest base chat-row id already recorded in the log file.
    /// Advances even while logging is disabled, so re-enabling
    /// never backfills lines the user chose not to record
    /// (Android ViewerHost.kt:492-496).
    private var lastRecordedChatId: Int64 = Int64.min
    /// The app's chat-log store (nil when the device reports no
    /// Application Support directory — logging is then
    /// unavailable, never an error).
    private let chatLogStore = ChatLogStore.appStore()
    /// Live local chat transcript lines (Requirement 1): `.local`,
    /// `.objectIm`, and `.system` rows from `session.chat`, with
    /// mention highlighting applied strictly to non-system lines
    /// (`kind != .system`, F139.9 / D139.7). Feeds `ChatScreenView`
    /// and `LocalChatPanelView` (and its VoiceOver announcement coalescer).
    private(set) var localChatEntries: [LocalChatEntry] = []
    /// Typed friends list published from `session.friends`
    /// (Requirement 4), online first then alphabetical.
    private(set) var friendsList: [FriendEntry] = []
    /// Typed nearby residents published from `session.nearby`
    /// (Requirement 4), closest first then alphabetical.
    private(set) var nearbyAvatars: [NearbyResidentEntry] = []
    /// Active typing peers keyed by lowercase UUID string
    /// (Requirement 7, `NotificationCenterPolicy.typingPeers`).
    private(set) var typingPeers: Set<String> = []
    /// Currently presented resident profile sheet target
    /// (Requirement 5, O-139-3).
    var residentProfileTarget: ResidentProfile? = nil
    /// Pending 1-to-1 IM partner target when launching an IM from
    /// Friends, Nearby, or ResidentProfileView.
    var imTargetPartner: (id: UUID, name: String)? = nil
    /// Per-account notification center feed (Requirement 7).
    private(set) var notifications: [NotificationRecord] = []
    /// Per-account Do Not Disturb flag (Requirements 7 & 8).
    private(set) var notificationDoNotDisturb: Bool = false
    /// Notification center drawer presentation state; reset on
    /// disconnect, logout, or account switch.
    var showingNotificationDrawer: Bool = false
    /// Active LoadURL validation modal record; reset on disconnect/logout.
    var pendingWebLinkModal: NotificationRecord? = nil
    /// Active script permission prompts awaiting Grant / Deny.
    private(set) var pendingScriptPermissions: [ScriptPermissionPrompt] = []
    /// Raw unread message counts per group id (suppressed in UI when
    /// `isGroupSnoozed(groupId:)` is true, Requirement 8 / O-139-1).
    private(set) var groupUnreadCounts: [UUID: Int] = [:]

    private var lastAutoReplyChatId: Int64 = Int64.min
    private var lastGroupUnreadChatId: Int64 = Int64.min
    private var notificationAccountId: String? = nil
    private var notificationNextId: Int64 = 1
    private var recordedOfferNotificationIds: Set<String> = []
    private var recordedDialogNotificationIds: Set<String> = []
    /// 1-to-1 IM lines: ChatKind.IM rows whose session id is NOT
    /// a group id, in arrival order. Feeds `MessagesView`, `MessagesPanelView`, and
    /// `DetachedConversationSheet`.
    private(set) var imChatEntries: [ImChatEntry] = []
    /// Detached (torn-off) IM partners, in-memory only (the pc
    /// keeps no file for these either): a partner here has its
    /// conversation in the detached sheet instead of the
    /// Messages pane.
    private(set) var detachedImPartners: Set<UUID> = []
    /// Mention-completion candidates for the composers: distinct
    /// sender names the shell has seen (nearby avatars, friends,
    /// group-chat senders), excluding the resident themself.
    private(set) var mentionCandidateNames: [String] = []

    /// Re-read the core's group state and publish it for the Groups
    /// sheet + the offers banner. The core is the source of truth:
    /// groups, sessions, notices, invites, chat lines and offers
    /// are read from the base flows, never kept as a second decode.
    /// Called when the connected view appears and when the Groups
    /// sheet appears — the mirrors are polled, not pushed (the
    /// `refreshFilterLog` idiom: no 1 Hz event flood, no new event
    /// kind); a live StateFlow collector is the follow-up.
    /// ScriptDialog offers never reach the banner (their sheet
    /// already presents them); ScriptPermissions / LoadUrl offers
    /// have no banner UI on iOS yet (O82-3) and are filtered out,
    /// never rendered as another kind.
    ///
    /// TODO(first-Xcode-build): pin the `groups` / `groupStore` /
    /// `chat` / `offers` `.value` reads, the `Uuid` → String
    /// conversion (`"\(uuid)"`, the Kotlin `toString()`), the
    /// `ChatKind.im` spelling, and the GroupNotice /
    /// GroupChatSession / GroupChatInvite / PendingOffer field
    /// spellings against the built framework's generated header.
    func refreshGroupChat() {
        guard let session else {
            clearGroupChat()
            return
        }
        // Memberships, in the base's order.
        groupMemberships = ((session.groups.value_ as? [linkpoint_base.GroupInfo]) ?? []).map { info in
            GroupMembership(
                id: UUID(uuidString: "\(info.id)") ?? UUID(),
                name: info.name,
                acceptNotices: info.acceptNotices
            )
        }
        let membershipNames: [String: String] = Dictionary(
            uniqueKeysWithValues: groupMemberships.map { ($0.id.uuidString, $0.name) })
        // Group-name source for the payment owner line (mirror
        // cycle 86, PR #18): the membership list is the trunk's
        // `_groups` fallback in `resolveGroupNameOrNull` — a
        // `UUIDGroupNameReply`-fed map is the base follow-up
        // (BF-86-1). Blank / "—" names count as unknown, exactly
        // as the resolver requires.
        groupNamesById = Dictionary(
            uniqueKeysWithValues: groupMemberships.compactMap { membership in
                membership.name.isEmpty || membership.name == "—"
                    ? nil : (membership.id, membership.name)
            })
        // Sessions, sorted by resolved name for a stable list (the
        // base's map order does not survive the Swift bridge).
        let chats = (session.groupStore.chats.value_ as? [linkpoint_base.Uuid: linkpoint_base.GroupChatSession]) ?? [:]
        groupChatSessions = chats.map { key, value in
            GroupChatSessionRow(
                id: UUID(uuidString: "\(key)") ?? UUID(),
                name: value.name.map { "\($0)" },
                joined: value.joined
            )
        }.sorted { ($0.name ?? $0.id.uuidString) < ($1.name ?? $1.id.uuidString) }
        // Notices, oldest first; the group name resolves from the
        // membership list, "—" when unknown (the trunk's rule).
        let notices = (session.groupStore.notices.value_ as? [linkpoint_base.Uuid: linkpoint_base.GroupNotice]) ?? [:]
        var noticeBases: [String: linkpoint_base.GroupNotice] = [:]
        groupNotices = notices.map { key, value in
            let id = UUID(uuidString: "\(key)") ?? UUID()
            noticeBases[id.uuidString] = value
            return GroupNoticeRow(
                id: id,
                groupId: UUID(uuidString: "\(value.groupId)") ?? UUID(),
                groupName: membershipNames["\(value.groupId)"] ?? "—",
                fromName: value.fromName,
                subject: value.subject,
                body: value.body,
                timestampMs: value.timestampSec * 1000,
                hasAttachment: value.attachment != nil,
                attachmentAssetType: value.attachment.map { Int($0.assetType) },
                attachmentName: value.attachment.map { $0.name },
                attachmentState: noticeAttachmentStates[id.uuidString] ?? .available
            )
        }.sorted {
            if $0.timestampMs != $1.timestampMs { return $0.timestampMs < $1.timestampMs }
            return $0.id.uuidString < $1.id.uuidString
        }
        groupNoticeBases = noticeBases
        // Invites, in the base's order.
        let invites = (session.groupStore.invites.value_ as? [linkpoint_base.GroupChatInvite]) ?? []
        var inviteBases: [String: linkpoint_base.GroupChatInvite] = [:]
        groupChatInvites = invites.map { invite in
            let sessionId = UUID(uuidString: "\(invite.sessionId)") ?? UUID()
            inviteBases[sessionId.uuidString] = invite
            return GroupChatInviteRow(
                id: sessionId,
                sessionId: sessionId,
                fromId: UUID(uuidString: "\(invite.fromId)") ?? UUID(),
                fromName: invite.fromName,
                text: invite.text,
                voice: invite.voice
            )
        }
        groupChatInviteBases = inviteBases
        // Transcript lines: read `session.chat` once and feed local
        // chat, group chat, 1-to-1 IMs, auto-reply, and chat logs.
        let chatRows = (session.chat.value_ as? [linkpoint_base.ChatEntry]) ?? []
        let mentionName = signedInDisplayName
        // Requirement 1: live local chat transcript (non-IM rows),
        // applying mention highlighting strictly when `kind != .system`
        // (F139.9 / D139.7).
        localChatEntries = chatRows.compactMap { entry in
            let localKind: LocalChatKind
            if entry.kind == linkpoint_base.ChatKind.local {
                localKind = .local
            } else if entry.kind == linkpoint_base.ChatKind.objectIm {
                localKind = .objectIm
            } else if entry.kind == linkpoint_base.ChatKind.system {
                localKind = .system
            } else {
                return nil
            }
            let mentioned: Bool
            if localKind != .system, let mentionName {
                mentioned = MentionDetector.isMention(
                    text: entry.text, fromName: entry.fromName,
                    outgoing: entry.outgoing, history: entry.history,
                    fullName: mentionName)
            } else {
                mentioned = false
            }
            return LocalChatEntry(
                id: entry.id,
                fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                fromName: entry.fromName,
                text: entry.text,
                kind: localKind,
                outgoing: entry.outgoing,
                timestampMs: entry.timestampMs,
                history: entry.history,
                isMention: mentioned
            )
        }
        groupChatEntries = chatRows.compactMap { entry in
            guard entry.kind == linkpoint_base.ChatKind.im,
                  let sessionId = entry.sessionId,
                  let groupId = UUID(uuidString: "\(sessionId)") else { return nil }
            return GroupChatEntry(
                id: entry.id,
                groupId: groupId,
                fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                fromName: entry.fromName,
                text: entry.text,
                outgoing: entry.outgoing,
                timestampMs: entry.timestampMs,
                offline: entry.offline,
                history: entry.history,
                isMention: mentionName.map {
                    MentionDetector.isMention(
                        text: entry.text, fromName: entry.fromName,
                        outgoing: entry.outgoing, history: entry.history,
                        fullName: $0)
                } ?? false
            )
        }
        // Requirement 8 / O-139-1: track new incoming group messages
        // per group; snoozed groups never increment unread badges.
        for entry in groupChatEntries where entry.id > lastGroupUnreadChatId {
            lastGroupUnreadChatId = entry.id
            if !entry.outgoing, !entry.history, !isGroupSnoozed(groupId: entry.groupId) {
                groupUnreadCounts[entry.groupId, default: 0] += 1
            }
        }
        // 1-to-1 IM lines (mirror cycle 139): IM rows whose
        // session id is a partner, not a group — source for
        // `MessagesView`, `MessagesPanelView`, and `DetachedConversationSheet`.
        // Group ids are the membership + session ids; a 1-to-1 session id
        // is never one of them.
        let groupIds = Set(groupMemberships.map(\.id))
            .union(groupChatSessions.map(\.id))
        imChatEntries = chatRows.compactMap { entry in
            guard entry.kind == linkpoint_base.ChatKind.im,
                  let sessionId = entry.sessionId,
                  let partnerId = UUID(uuidString: "\(sessionId)"),
                  !groupIds.contains(partnerId) else { return nil }
            return ImChatEntry(
                id: entry.id,
                partnerId: partnerId,
                fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                fromName: entry.fromName,
                text: entry.text,
                outgoing: entry.outgoing,
                timestampMs: entry.timestampMs,
                offline: entry.offline,
                history: entry.history,
                isMention: mentionName.map {
                    MentionDetector.isMention(
                        text: entry.text, fromName: entry.fromName,
                        outgoing: entry.outgoing, history: entry.history,
                        fullName: $0)
                } ?? false
            )
        }
        // Requirement 6 & 7: incoming 1-to-1 IM receipt hook —
        // clears typing indicator for the sender and evaluates
        // `presenceAutoReplyPolicy` (throttled to 10 min/sender).
        var pendingAutoReplies: [(partnerId: UUID, text: String)] = []
        for entry in imChatEntries where entry.id > lastAutoReplyChatId {
            lastAutoReplyChatId = entry.id
            guard !entry.outgoing, !entry.history else { continue }
            let senderId = entry.fromId ?? entry.partnerId
            typingPeers = NotificationCenterPolicy.typingPeers(
                typingPeers,
                dialog: 0,
                from: senderId.uuidString.lowercased(),
                fromGroup: false)
            if let reply = presenceAutoReplyText(
                senderId: senderId,
                fromGroup: false,
                isStandardAgentIm: true
            ) {
                pendingAutoReplies.append((partnerId: entry.partnerId, text: reply))
            }
        }
        for autoReply in pendingAutoReplies {
            _ = sendInstantMessage(partnerId: autoReply.partnerId, text: autoReply.text)
        }
        // Detached partners with no live conversation drop out
        // (the pc's prune-on-rebuild arm, ChatModern.kt).
        // Mirror cycle 340 (chat logs, Android a60b1d1c): record
        // the new rows of this refresh into the per-account
        // transcript.
        recordNewChatEntries(chatRows, groupIds: groupIds, membershipNames: membershipNames)
        evaluateBackgroundNotifications(
            chatRows: chatRows,
            groupIds: groupIds,
            membershipNames: membershipNames
        )

        detachedImPartners = TornOffConversations.prune(
            detachedImPartners,
            livePartners: Set(imChatEntries.map(\.partnerId)))
        // Requirement 4 & O-139-2: publish typed nearby residents and
        // friends from `session.nearby` / `session.friends`, and
        // build the mention-candidate pool from them + group senders.
        // TODO(first-Xcode-build): pin `Friend.online` alongside
        // `session.nearby` / `session.friends` `.value_` reads and
        // `NearbyAvatar.name` / `Friend.name` spellings against the
        // built framework's generated header.
        let rawNearby = (session.nearby.value_ as? [linkpoint_base.NearbyAvatar]) ?? []
        let mappedNearby: [NearbyResidentEntry] = rawNearby.compactMap { avatar in
            guard let id = UUID(uuidString: "\(avatar.id)") else { return nil }
            return NearbyResidentEntry(
                id: id,
                name: avatar.name ?? "",
                distanceMeters: avatar.distance?.doubleValue
            )
        }
        nearbyAvatars = PeopleListHelper.sortedNearby(mappedNearby)

        let rawFriends = (session.friends.value_ as? [linkpoint_base.Friend]) ?? []
        let mappedFriends: [FriendEntry] = rawFriends.compactMap { friend in
            guard let id = UUID(uuidString: "\(friend.id)") else { return nil }
            return FriendEntry(
                id: id,
                name: friend.name ?? "",
                isOnline: friend.online
            )
        }
        friendsList = PeopleListHelper.sortedFriends(mappedFriends)

        mentionCandidateNames = PeopleListHelper.mentionCandidates(
            friends: friendsList,
            nearby: nearbyAvatars,
            extraNames: groupChatEntries.map(\.fromName) + localChatEntries.map(\.fromName),
            excluding: mentionName
        )
        // Banner offers: the four answerable kinds only.
        // Requirement 6: when Busy + busyAutoDeclineTp is enabled,
        // automatically decline incoming teleport lures.
        var offerBases: [String: linkpoint_base.PendingOffer] = [:]
        var rows: [PendingOfferRow] = []
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        for offer in (session.offers.value_ as? [linkpoint_base.PendingOffer]) ?? [] {
            guard let id = UUID(uuidString: "\(offer.id)") else { continue }
            let fromId = UUID(uuidString: "\(offer.fromId)") ?? UUID()
            if let _ = offer as? linkpoint_base.PendingOffer.Lure {
                if presenceConfig.status == .busy && presenceConfig.busyAutoDeclineTp {
                    session.declineOffer(offer: offer)
                    let record = NotificationCenterPolicy.offerRecord(
                        offerId: id.uuidString,
                        nowMs: nowMs,
                        kind: .lure,
                        fromName: offer.fromName,
                        text: offer.text,
                        senderId: fromId.uuidString
                    )
                    var resolvedRecord = record
                    resolvedRecord.status = .dismissed
                    resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
                    if recordedOfferNotificationIds.insert(id.uuidString).inserted {
                        notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
                        persistNotifications()
                    }
                    continue
                }
                rows.append(.lure(id: id, fromId: fromId, fromName: offer.fromName, text: offer.text))
            } else if let _ = offer as? linkpoint_base.PendingOffer.Friend {
                rows.append(.friend(id: id, fromId: fromId, fromName: offer.fromName, text: offer.text))
            } else if let inventory = offer as? linkpoint_base.PendingOffer.Inventory {
                rows.append(.inventory(
                    id: id, fromId: fromId, fromName: offer.fromName, text: offer.text,
                    assetType: Int(inventory.assetType),
                    objectId: inventory.objectId.map { UUID(uuidString: "\($0)") } ?? nil,
                    fromTask: inventory.fromTask))
            } else if let invite = offer as? linkpoint_base.PendingOffer.GroupInvite {
                rows.append(.groupInvite(
                    id: id, fromId: fromId, fromName: offer.fromName, text: offer.text,
                    fee: Int(invite.fee),
                    roleId: UUID(uuidString: "\(invite.roleId)") ?? UUID(),
                    transactionId: invite.transactionId.map { UUID(uuidString: "\($0)") } ?? nil,
                    offline: invite.offline))
            } else {
                // ScriptDialog (own sheet), ScriptPermissions and
                // LoadUrl (ingested via dedicated verbs): skipped.
                continue
            }
            offerBases[id.uuidString] = offer
        }
        pendingOffers = rows
        pendingOfferBases = offerBases
        syncLiveOffersAndDialogsToNotifications(nowMs: nowMs)
    }

    /// Clear the group mirrors (login / logout): groups, sessions,
    /// notices, invites, offers, transcript lines, the target and
    /// the shell-local attachment answers are per-session state —
    /// none of them survives into the next session, like the
    /// trunk's connect-clear.
    func clearGroupChat() {
        groupMemberships = []
        groupChatSessions = []
        groupNotices = []
        groupChatInvites = []
        pendingOffers = []
        groupChatEntries = []
        groupTarget = nil
        pendingOfferBases = [:]
        groupNoticeBases = [:]
        groupChatInviteBases = [:]
        noticeAttachmentStates = [:]
        // Mirror cycle 139: the chat-modernisation mirrors are
        // per-session state — the 1-to-1 lines, the completion
        // pool and the detached set never survive into the next
        // session, like the trunk's connect-clear. The snoozes
        // are per-account, not per-session: only the in-memory
        // map clears here — the file keeps the state for the
        // next login, which reloads it.
        localChatEntries = []
        imChatEntries = []
        localChatEntries = []
        friendsList = []
        nearbyAvatars = []
        typingPeers = []
        residentProfileTarget = nil
        imTargetPartner = nil
        groupUnreadCounts = [:]
        lastAutoReplyChatId = Int64.min
        lastGroupUnreadChatId = Int64.min
        recordedOfferNotificationIds = []
        recordedDialogNotificationIds = []
        pendingScriptPermissions = []
        presenceAutoReplyPolicy.clearHistory()
        mentionCandidateNames = []
        detachedImPartners = []
        groupSnoozes = [:]
        groupSnoozeAccount = nil
        // Mirror cycle 340: the chat-log file is per-account, not
        // per-session — only the in-memory account + watermark
        // clear here; the file keeps the transcript for the next
        // login, which reloads it.
        chatLogAccount = nil
        lastRecordedChatId = Int64.min
        // Mirror cycle 140: the favourites are per-account,
        // not per-session — only the in-memory set clears here;
        // the UserDefaults entry keeps the state for the next
        // login, which reloads it.
        inventoryFavouriteIds = []
        inventoryFavouritesAccount = nil
    }

    // MARK: - Chat modernisation verbs (mirror cycle 139)

    /// True when `groupId`'s notifications are snoozed right now.
    func isGroupSnoozed(groupId: UUID) -> Bool {
        GroupSnooze.isSnoozed(
            groupSnoozes, groupId: groupId,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000))
    }

    /// Snooze `groupId`'s notifications for `durationMs`
    /// (`GroupSnooze.oneHourMs` / `eightHoursMs` /
    /// `indefinite` — the Catznip durations) and persist the
    /// map for this account. Logged out (no account) → the
    /// in-memory change still applies; the save is skipped and
    /// the next login reloads the file.
    func snoozeGroup(groupId: UUID, durationMs: Int64) {
        groupSnoozes = GroupSnooze.snooze(
            groupSnoozes, groupId: groupId, durationMs: durationMs,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000))
        saveGroupSnoozes()
    }

    /// Turn `groupId`'s snooze off and persist the map for this
    /// account.
    func unsnoozeGroup(groupId: UUID) {
        groupSnoozes = GroupSnooze.unsnooze(groupSnoozes, groupId: groupId)
        saveGroupSnoozes()
    }

    // MARK: - Inventory favourites verbs (mirror cycle 140)

    /// True when `itemId` is starred for this account.
    func isInventoryFavourite(itemId: UUID) -> Bool {
        inventoryFavouriteIds.contains(itemId)
    }

    /// Star `itemId` if it is not starred, unstar it if it is,
    /// and persist the set for this account. Logged out (no
    /// account) → the in-memory change still applies; the save
    /// is skipped and the next login reloads the store.
    func toggleInventoryFavourite(itemId: UUID) {
        inventoryFavouriteIds = InventoryFavourites.toggle(
            inventoryFavouriteIds, itemId: itemId)
        saveInventoryFavourites()
    }

    /// Persist the favourites set for this account. Returns
    /// false when the save failed or there is no account — the
    /// caller never pretends the save landed.
    @discardableResult
    private func saveInventoryFavourites() -> Bool {
        guard let account = inventoryFavouritesAccount else { return false }
        return InventoryFavouritesStore.save(
            inventoryFavouriteIds,
            gridKey: account.gridKey, name: account.name)
    }

    /// Persist the snooze map for this account. Returns false
    /// when the save failed or there is no account — the caller
    /// never pretends the save landed.
    @discardableResult
    private func saveGroupSnoozes() -> Bool {
        guard let account = groupSnoozeAccount else { return false }
        return GroupSnoozeStore.save(
            GroupSnooze.serialize(groupSnoozes),
            gridKey: account.gridKey, name: account.name)
    }

    // MARK: - Saved accounts (mirror cycle 341, Android a60b1d1c)

    /// Set the Remember toggle's value (mirror cycle 341):
    /// the login screen's toggle writes through here so the
    /// bridge — and the login-time saved-account record + the
    /// MFA-hash save, both gated on `rememberName` — sees the
    /// user's choice, not the last launch's persisted value.
    /// O-341-1: before this leg the toggle never reached the
    /// bridge at all.
    func setRememberName(_ value: Bool) {
        rememberName = value
        UserDefaults.standard.set(value, forKey: Prefs.rememberName)
    }

    /// Record a successful login as a saved account (Android
    /// `ViewerHost` upsert arm): stamps now, replaces the same
    /// identity, sorts most-recent-first, caps at 16. Never a
    /// password — the profile carries name/grid/start only.
    func recordSavedAccount(gridKey: String, name: String, start: String) {
        let profile = LoginProfile.sanitized(
            name: name, gridKey: gridKey, customUrl: "", start: start,
            lastLoginMs: Int64(Date().timeIntervalSince1970 * 1000))
        savedProfiles = upsertLoginProfile(savedProfiles, profile)
        LoginProfileStore.save(savedProfiles)
    }

    /// Remove a saved account (Android `removeSavedAccount`).
    /// iOS has no saved password to clear alongside it — the
    /// `alsoClearPassword` arm is a no-op here by construction.
    func removeSavedAccount(_ profile: LoginProfile) {
        savedProfiles = removeLoginProfile(
            savedProfiles, name: profile.name, gridKey: profile.gridKey)
        LoginProfileStore.save(savedProfiles)
    }

    /// Switch to a saved account (Android
    /// `switchToSavedAccount`): log out first when connected,
    /// then land on the login form pre-filled for that account.
    /// iOS stores no password, so the auto-sign-in arm has no
    /// iOS form — the pre-filled form IS the Android fallback
    /// branch (no saved password, or ToS unaccepted).
    /// ContentView rebuilds LoginView from these prefs when
    /// the state returns to .idle (LinkpointApp.swift:96).
    func switchToSavedAccount(_ profile: LoginProfile) {
        backgroundController.clearForLogoutOrAltSwitch()
        stopBackgroundChatPolling()
        clearReconnectContextAndBackgroundTask()
        let defaults = UserDefaults.standard
        defaults.set(profile.gridKey, forKey: Prefs.gridKey)
        defaults.set(profile.name, forKey: Prefs.rememberedName)
        defaults.set(true, forKey: Prefs.rememberName)
        defaults.set(profile.start, forKey: Prefs.startLocation)
        rememberName = true
        lastGridKey = profile.gridKey
        rememberedName = profile.name
        startLocation = profile.start
        if session != nil {
            logout()
        } else if state != .idle {
            state = .idle
        }
    }

    // MARK: - Presence (mirror cycle 343, Android a60b1d1c)

    /// Set the presence status (Android
    /// `ViewerHost.setPresenceStatus` → `session.setPresence`).
    /// Applies + persists immediately, like Android's chip tap.
    /// The simulator-side mirror (AgentControl.AWAY + the
    /// built-in Away/Busy animations) is NOT done here — no
    /// base verb exists for it yet (LANDING-NOTE §7).
    func setPresenceStatus(_ status: PresenceStatus) {
        presenceConfig = PresenceConfig(
            status: status,
            awayMessage: presenceConfig.awayMessage,
            busyMessage: presenceConfig.busyMessage,
            busyAutoDeclineTp: presenceConfig.busyAutoDeclineTp)
        PresenceStore.save(presenceConfig)
    }

    /// Save the auto-reply messages + the Busy auto-decline
    /// flag (Android `ViewerHost.updatePresenceSettings`).
    /// The status itself is applied immediately by
    /// `setPresenceStatus`; this persists the drafts from the
    /// settings sheet's Save button.
    func updatePresenceSettings(
        awayMessage: String,
        busyMessage: String,
        busyAutoDeclineTp: Bool
    ) {
        presenceConfig = PresenceConfig(
            status: presenceConfig.status,
            awayMessage: awayMessage,
            busyMessage: busyMessage,
            busyAutoDeclineTp: busyAutoDeclineTp)
        PresenceStore.save(presenceConfig)
    }

    /// The auto-reply text for an incoming IM from this sender,
    /// if one should be sent (Android
    /// `PresenceAutoReplyPolicy.evaluateReply`, 10-minute
    /// per-sender cooldown, self/group/non-standard
    /// suppressed). NOT wired to the IM receipt path in this
    /// leg — the receipt hook + the busy auto-decline
    /// teleport hook need session/base verbs that do not exist
    /// yet (LANDING-NOTE §7). The policy + this seam are the
    /// honest half; no auto-reply is sent until the hook lands.
    func presenceAutoReplyText(
        senderId: UUID,
        fromGroup: Bool,
        isStandardAgentIm: Bool
    ) -> String? {
        presenceAutoReplyPolicy.evaluateReply(
            config: presenceConfig,
            senderId: senderId,
            selfId: selfId,
            fromGroup: fromGroup,
            isStandardAgentIm: isStandardAgentIm,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000))
    }

    // MARK: - Quick-Prefs (mirror cycle 344, Android a60b1d1c)

    /// Set Always Run (Android `ViewerSession.setAlwaysRun`).
    /// Session-only for now: the `Messages.setAlwaysRun`
    /// send needs a base verb (U-67). Flipping the switch
    /// while disconnected changes local state only — same
    /// rule as Android's offline tap (spec §3.3, T8).
    func setQuickPrefsAlwaysRun(_ enabled: Bool) {
        quickPrefsAlwaysRun = enabled
    }

    /// Set the hover height in metres (Android
    /// `ViewerHost.setLocalHoverHeight`). Clamps to ±0.50,
    /// snaps |v| < 0.015 to 0, dead-zones |v| < 0.004 to 0
    /// (T6 — three distinct epsilons, kept distinct), and
    /// persists per avatar. `syncImmediately` mirrors the
    /// Android signature: the Reset path passes true, slider
    /// drags pass false (T7 — the 220 ms debounce belongs to
    /// the future grid-sync path; until the base verb lands
    /// the flag is recorded, not acted on).
    func setQuickPrefsHoverHeight(_ height: Float, syncImmediately: Bool) {
        let clamped = min(max(height, QuickPrefsMath.hoverMin), QuickPrefsMath.hoverMax)
        let deadZoned = abs(clamped) < QuickPrefsMath.hoverResetEpsilon ? 0 : clamped
        let snapped = QuickPrefsMath.snapHover(deadZoned)
        quickPrefsHoverHeight = snapped
        if let selfId {
            UserDefaults.standard.set(
                snapped,
                forKey: "avatar_hover_z_\(selfId.uuidString)")
        }
        _ = syncImmediately
    }

    /// Set Flight Mode (Android WorldScreen `fly` + the
    /// drawer's `onToggleFly`). Session-only UI state: turning
    /// fly off cancels the climb job on Android; iOS has no
    /// climb job until the world view lands, so this records
    /// the switch and nothing else.
    func setQuickPrefsFlying(_ flying: Bool) {
        quickPrefsIsFlying = flying
    }

    /// Apply a Quick-Prefs sky preset (Android
    /// `applyQuickSkyPreset`). RECORDS the selection only:
    /// applying a fixed environment needs a base verb
    /// (`setFixedEnvironment` / `clearFixedEnvironment`)
    /// that does not exist yet (U-67). The numbers live in
    /// `QuickSkyPreset` — they are the payload for that verb
    /// when it lands. Region is a CLEAR, not a sky (T11).
    func applyQuickSkyPreset(_ preset: QuickSkyPreset) {
        quickPrefsSkyPreset = preset
    }

    /// Apply a Quick-Prefs camera preset (Android
    /// `applyQuickCameraPreset`). Returns true when the live
    /// camera was actually moved. Rear/Front/Side go through
    /// the existing `applyCameraPreset` with the built-in
    /// preset names (offset-based official preset files —
    /// T1: iOS has no yaw to accumulate). Overhead has no
    /// iOS built-in preset and Mouselook has no bridge mode
    /// setter, so both return false and only the highlight
    /// moves (the view says so). Reset is the caller's job:
    /// it applies `.rear` and forces the highlight to Rear
    /// (T2 — Reset is NOT Rear on Android either).
    @discardableResult
    func applyQuickCameraPreset(_ preset: QuickCameraPreset) -> Bool {
        guard let name = preset.iosPresetName else { return false }
        return applyCameraPreset(name)
    }

    /// Set the max avatar complexity (Android
    /// `Prefs.maxAvatarComplexity`). Quantised to 5,000-ARC
    /// steps and clamped to 20,000–350,000 (T17); persisted
    /// under the trunk key `max_avatar_complexity`. There is
    /// no live renderer consumer on iOS yet — the value is
    /// held for the renderer leg, like the snapshot's `arc`
    /// field (`GraphicsRenderSettings`, codec default 120k).
    func setQuickPrefsMaxAvatarComplexity(_ arc: Int) {
        let clamped = min(max(arc, QuickPrefsMath.complexityMin), QuickPrefsMath.complexityMax)
        let quantised = (clamped / QuickPrefsMath.complexityStep) * QuickPrefsMath.complexityStep
        quickPrefsMaxAvatarComplexity = quantised
        UserDefaults.standard.set(quantised, forKey: "max_avatar_complexity")
    }

    /// Set Battery Saver (Android `Prefs.battery_saver_enabled`).
    /// The effect (50%–72% render scale + 30 FPS cap) is
    /// already host-side via `GraphicsRenderPreferences`
    /// (T13); this only flips the boolean through the
    /// existing preferences commit path (which persists it
    /// under the logged-in account).
    func setQuickPrefsBatterySaver(_ enabled: Bool) {
        var prefs = graphicsRenderPreferences
        prefs.batterySaverEnabled = enabled
        updateGraphicsRenderPreferences(prefs)
    }

    // MARK: - Chat log verbs (mirror cycle 340, Android a60b1d1c)

    /// The account key the transcript file belongs to:
    /// "<grid>_<name>" (Android `activeAccountKey()`); the store
    /// sanitizes it once.
    var chatLogAccountKey: String? {
        chatLogAccount.map { "\($0.gridKey)_\($0.name)" }
    }

    /// The account label for the export header: the signed-in
    /// resident's name (Android `activeAccountLabel()` falls back
    /// through rememberedName to "Resident"; iOS has no
    /// remembered-name accessor on the bridge, so the fallback is
    /// "Resident" directly).
    var chatLogAccountLabel: String {
        signedInDisplayName ?? "Resident"
    }

    /// Whether transcript recording is on (UserDefaults
    /// `chat_logs_enabled`, default true).
    var chatLogsEnabled: Bool {
        ChatLogPreferences.isEnabled()
    }

    /// Set the record toggle. The watermark keeps advancing while
    /// off, so re-enabling never backfills.
    func setChatLogsEnabled(_ enabled: Bool) {
        ChatLogPreferences.setEnabled(enabled)
    }

    /// Load this account's stored transcript, oldest first.
    /// Logged out (no account) or no store → empty, never an error.
    func loadChatLogs() -> [ChatLogRecord] {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return [] }
        return store.loadAll(accountKey: key)
    }

    /// Delete this account's stored transcript. Logged out → no-op.
    func clearChatLogs() {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return }
        store.clear(accountKey: key)
    }

    /// Record the new rows of one `refreshGroupChat` pass into the
    /// per-account transcript (Android ViewerHost.kt:488-558, one
    /// flow on iOS — group lines arrive through `session.chat`
    /// too, so a single id watermark covers all three feeds).
    ///
    /// TODO(first-Xcode-build): pin the `ChatKind` case spellings
    /// against the built framework's generated header
    /// (`LinkpointBase.framework/Headers/LinkpointBase-Swift.h`).
    /// The Kotlin UPPER_SNAKE names lower-camel-case on export
    /// (the CmdLine adapter's header precedent: `CmdLine.Command`
    /// cases spell `.teleportPosition`; the macOS cycle-126 leg
    /// carries the same TODO) — `.local` / `.objectIm` /
    /// `.system` are the expected forms, `.im` is already used
    /// in this file. An unrecognized kind is skipped, never
    /// recorded — the recorder must not crash on a future kind.
    private func recordNewChatEntries(
        _ entries: [linkpoint_base.ChatEntry],
        groupIds: Set<UUID>,
        membershipNames: [String: String]
    ) {
        guard let accountKey = chatLogAccountKey, let store = chatLogStore else {
            if let last = entries.last {
                lastRecordedChatId = max(lastRecordedChatId, last.id)
            }
            return
        }
        let enabled = ChatLogPreferences.isEnabled()
        var fresh: [ChatLogRecord] = []
        for entry in entries {
            if entry.id <= lastRecordedChatId { continue }
            lastRecordedChatId = entry.id
            guard enabled else { continue }
            if entry.kind == linkpoint_base.ChatKind.system { continue }
            let channel: (key: String, label: String)
            if entry.kind == linkpoint_base.ChatKind.im {
                if let sessionId = entry.sessionId,
                   let groupId = UUID(uuidString: "\(sessionId)"),
                   groupIds.contains(groupId) {
                    channel = (
                        key: "group_\(groupId.uuidString)",
                        label: "Group · \(membershipNames[groupId.uuidString] ?? "Group")")
                } else {
                    let sid = entry.sessionId.map { "\($0)" }
                        ?? entry.fromId.map { "\($0)" } ?? "im"
                    // Outgoing IMs have no partner name on iOS: no
                    // `knownNames` feed exists in base yet (O-PAY-2
                    // remainder) — Android's own fallback is "IM".
                    let partner = entry.outgoing
                        ? "IM"
                        : (entry.fromName.isEmpty ? "IM" : entry.fromName)
                    channel = (key: "im_\(sid)", label: "IM · \(partner)")
                }
            } else if entry.kind == linkpoint_base.ChatKind.local
                        || entry.kind == linkpoint_base.ChatKind.objectIm {
                channel = (key: ChatLogStore.channelLocal, label: "Local Chat")
            } else {
                continue
            }
            fresh.append(ChatLogRecord(
                timestampMs: entry.timestampMs,
                channelKey: channel.key,
                channelLabel: channel.label,
                senderName: entry.fromName.isEmpty ? "Resident" : entry.fromName,
                message: entry.text,
                outgoing: entry.outgoing))
        }
        if !fresh.isEmpty {
            store.appendBatch(accountKey: accountKey, records: fresh)
        }
    }

    /// Detach `partnerId`'s 1-to-1 conversation into the
    /// detached sheet (the iOS form of the pc's torn-off JFrame;
    /// a sheet, never a floating desktop window).
    func detachImConversation(partnerId: UUID) {
        detachedImPartners = TornOffConversations.detach(
            detachedImPartners, partner: partnerId)
    }

    /// Reattach `partnerId`'s conversation to the Messages pane
    /// (closing the sheet calls this — the pc's windowClosed arm).
    func reattachImConversation(partnerId: UUID) {
        detachedImPartners = TornOffConversations.reattach(
            detachedImPartners, partner: partnerId)
    }

    /// Send a line into a 1-to-1 IM conversation — the base's
    /// `sendInstantMessage` (ViewerSession.kt:3196; the same
    /// verb the Messages pane's Send button uses — the detached
    /// sheet sends through it too). Empty after trim, or no
    /// session, returns false and the composer keeps the text
    /// for retry.
    ///
    /// TODO(first-Xcode-build): pin the `sendInstantMessage`
    /// selector spelling against the built framework's generated
    /// header — it follows the tree's established verb pattern
    /// (`sendGroupChat` :3743), but the mapping is unverified
    /// until the first Xcode build.
    @discardableResult
    func sendInstantMessage(partnerId: UUID, text: String) -> Bool {
        guard case .connected = state, let session,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let id = Uuid.companion.parse(text: partnerId.uuidString) else { return false }
        session.sendInstantMessage(toId: id, text: text)
        refreshGroupChat()
        return true
    }

    // MARK: - Killer Frost water prims (mirror cycle 85, Android 0fb524a8;
    // draw half mirror cycle 87, Android 7e523fd1)

    /// The render plan per marked object, keyed by the object's
    /// canonical UUID string — the shell-side decision cache the
    /// Filament view reads when it hides a marked prim's faces and
    /// draws water in their place. Plans are computed on demand
    /// (`planWaterPrim`) from a supplied mesh; the cache is
    /// per-session state, cleared with the settings below.
    private(set) var waterPrimPlans: [String: WaterPrimPlan] = [:]

    /// Parsed description settings per marked object full id (the
    /// trunk's `_waterPrims`). The renderer reads the face-0
    /// colour/alpha live from the `SimObject` itself, so only the
    /// settings are stored here.
    private(set) var waterPrimSettings: [String: WaterPrimSettings] = [:]

    /// Marker appearances whose description fetch is still owed (the
    /// trunk sends `RequestObjectPropertiesFamily` here, bounded to
    /// 8 per object batch). The send itself is the next chunk (O85-1:
    /// `SessionBridge` exposes no such send today); the set is kept
    /// so the fetch is not dropped when the send lands.
    private var waterPrimPendingFetches: Set<String> = []

    private var waterPrimTracker = WaterPrimTracker()

    /// Per-object sync cache (plan, surface footprint, side walls, displacer
    /// cut, local bounds, and geometry generation) so steady-state 500 ms
    /// sync ticks skip geometry rebuilds for static water prims.
    private var waterPrimSyncCache = WaterPrimSyncCache()

    /// The mesh/sculpt prim supply (cycle 104, Android 3b0b7c70):
    /// the cached, request-once store the world view reads when it
    /// builds a `WaterPrimDrawSupply` for a marked mesh/sculpt prim
    /// — the trunk's `cpuFacesForPick` faces, triangulated on read.
    /// Per-session state, cleared with the plans (see
    /// `clearWaterPrimPlans`); the base's `LlMesh.decode` /
    /// `Sculpt.build` feed it through the seam below
    /// (TODO(first-Xcode-build)).
    let waterPrimMeshSupply = WaterPrimMeshSupply()

    /// Note the water-prim markers in the current scene snapshot
    /// (the trunk's `checkWaterPrimMarkers`, minus the send): any
    /// in-world prim whose hover text is exactly one U+2800 marker
    /// gets its description fetch queued; clearing the marker drops
    /// its settings and plan. Called by the world/object sync on its
    /// object cadence (O85-3) — not from the light sync, which ticks
    /// every frame. No-op while disconnected.
    ///
    /// TODO(first-Xcode-build): pin the exported base `SimObject`
    /// spellings this reads (`text` is a base field, `Objects.kt:82`,
    /// but its Kotlin/Native export is unconfirmed here).
    func refreshWaterPrimMarkers() {
        guard let session else { return }
        var live: Set<UUID> = []
        var liveStrings: Set<String> = []
        for object in session.scene.snapshot() {
            guard let fullId = object.fullId else { continue }
            guard let id = UUID(uuidString: fullId.description) else { continue }
            live.insert(id)
            liveStrings.insert(fullId.description)
            // O85-2: the trunk also ignores attachments
            // (`attachmentPoint != 0 || attachmentRoot != null`);
            // the base exposes no attachment root/point on iOS yet,
            // so avatars are the only exclusion pinned here.
            switch waterPrimTracker.note(objectId: id,
                                         isMarker: WaterPrim.isWaterMarker(object.text),
                                         isInWorld: !object.isAvatar) {
            case .fetch(let fetched):
                waterPrimPendingFetches.insert(fetched.uuidString)
            case .clear(let cleared):
                waterPrimSettings.removeValue(forKey: cleared.uuidString)
                waterPrimPlans.removeValue(forKey: cleared.uuidString)
                waterPrimPendingFetches.remove(cleared.uuidString)
                waterPrimSyncCache.remove(objectId: cleared)
            case .none:
                break
            }
        }
        for key in waterPrimSettings.keys where !liveStrings.contains(key) {
            waterPrimSettings.removeValue(forKey: key)
        }
        for key in waterPrimPlans.keys where !liveStrings.contains(key) {
            waterPrimPlans.removeValue(forKey: key)
        }
        waterPrimPendingFetches.formIntersection(liveStrings)
        waterPrimTracker.prune(live)
        waterPrimSyncCache.prune(keeping: live)
    }

    /// A marked prim's description arrived (the trunk's
    /// `ObjectPropertiesFamily` branch): parse it only for objects
    /// whose marker the tracker saw — replies for other objects are
    /// ignored here. The description fetch send is O85-1; until it
    /// lands this is called by whatever supplies descriptions.
    func noteWaterPrimDescription(objectId: UUID, description: String) {
        guard waterPrimTracker.isMarked(objectId) else { return }
        waterPrimSettings[objectId.uuidString] = WaterPrim.parseDescription(description)
    }

    /// Compute (and cache) the render plan for a marked object from
    /// a supplied `PrimMesh` (`PrimVolume.build` for parametric prims,
    /// `PrimMesh.triangulated()` for mesh/sculpt prims) — the renderer
    /// calls this per marked object once its mesh exists. `eep` defaults
    /// to the trunk's default water; the region/parcel EEP water feeds
    /// in here when the environment sync exposes it (O85-4). Unmarked
    /// objects have no settings and plan `.notWater` only through the
    /// mesh/surface rules — the marker gate itself lives in
    /// `refreshWaterPrimMarkers`, as on the trunk.
    @discardableResult
    func planWaterPrim(
        objectId: UUID,
        input: WaterPrimObjectInput,
        mesh: PrimMesh,
        eep: WaterPrimEepWater = .defaultWater
    ) -> WaterPrimPlan {
        let settings = waterPrimSettings[objectId.uuidString] ?? WaterPrimSettings()
        let plan = WaterPrimRender.planFor(input, settings: settings, mesh: mesh, eep: eep)
        let key = objectId.uuidString
        if waterPrimPlans[key] != plan {
            waterPrimPlans[key] = plan
        }
        return plan
    }

    /// The draw-half reconcile (mirror cycle 87, Android 7e523fd1,
    /// `WorldRenderer.syncWaterPrims`): the `WaterPrimRenderer`
    /// model the Filament-on-Metal view reads its draw commands
    /// from when it lands. No engine handle lives here — the view
    /// owns the entities.
    private var waterPrimRenderer = WaterPrimRenderer()

    /// Marked water prims currently drawn (the trunk's
    /// `WorldStats.waterPrims`).
    private(set) var waterPrimDrawCount = 0

    /// Canonical UUID strings of the marked prims whose own faces
    /// are hidden because the prim is drawn as water (the trunk's
    /// `waterHiddenLocalIds`, keyed by UUID string like
    /// `waterPrimPlans` — the base `SimObject` local id is not
    /// stable across sessions, the full id is). The world view
    /// hides these prims' faces (the `INVISIBLE_APPEARANCE` path)
    /// while the entity stays in the scene graph, so picking still
    /// hits the prim; un-hiding re-applies through the normal path
    /// when the id leaves this set. The per-face application
    /// itself is the Filament view's job (O87-3) — this set is the
    /// contract it reads.
    private(set) var waterHiddenObjectIds: Set<String> = []

    /// The displacer cuts for the region water (cycle 89, Android
    /// dedb0723 — the trunk's `EnvironmentRenderer` stored list,
    /// `setRegionWaterDisplacers`): the latest world-space cut
    /// geometries from `syncWaterPrimDraws`, as a
    /// `WaterPrimRegionDisplacerState` the region-water renderer
    /// reads when it lands (it filters them against the live
    /// region water level itself). The displacer prims are NOT in
    /// `waterHiddenObjectIds` — their own faces stay drawn and
    /// they stay pickable.
    private(set) var regionWaterDisplacers = WaterPrimRegionDisplacerState()

    /// The reflections cubemap currently bound to the region
    /// water (mirror cycle 93 — the trunk's
    /// `EnvironmentRenderer.appliedEnvironmentMap` +
    /// `environmentMapEnabled`, design §6, W-3): iOS has no
    /// region-water renderer yet, so the bind lives here as
    /// applied state the renderer reads when it lands — the
    /// same `resolveEnvironmentMapBind` identity gate the prim
    /// water uses, so both water kinds always see the same
    /// cubemap. Null while the analytic path is in use; the
    /// flag flips only on a real bind/unbind, never per sync.
    private var regionWaterEnvironmentMap: AnyObject? = nil
    private var regionWaterEnvironmentMapEnabledState = false

    /// The refraction-pass texture applied to the region
    /// water (mirror cycle 118 — the trunk's
    /// `EnvironmentRenderer.appliedRefractionMap` +
    /// `refractionMapEnabled`, design §6, water): iOS has no
    /// region-water renderer yet, so the bind lives here as
    /// applied state the renderer reads when it lands — the
    /// same `resolveRefractionMapBind` identity gate the prim
    /// water uses, so both water kinds always see the same
    /// texture. Null while the analytic path is in use; the
    /// flag flips only on a real bind/unbind, never per sync.
    private var regionWaterRefractionMap: AnyObject? = nil
    private var regionWaterRefractionMapEnabledState = false

    /// The reflections cubemap source (mirror cycle 93,
    /// Android 84017d51 — the trunk's `ReflectionsManager`,
    /// app/.../world): the SH-fingerprint-gated rebuild of
    /// the cubemap + skybox from the resolved sky. The
    /// manager owns no engine — the Filament-on-Metal view
    /// supplies a `ReflectionsEngine` per sync — and the
    /// bridge owns no texture: the handles are opaque
    /// `AnyObject`, rebound through the cycle-91 identity
    /// gate. Fresh instance per session (see
    /// `clearEnvironmentState`): a cubemap built for one
    /// region must never rebind into the next.
    private var reflectionsManager = ReflectionsManager()

    /// The last environment-sync clock (seconds, the
    /// caller's clock) — the trunk's `WorldRenderer
    /// .syncEnvironment` 1 Hz throttle (`lastEnv`): a sync
    /// runs at most once per second, and the first sync
    /// after connect always runs.
    private var lastEnvironmentSync: TimeInterval? = nil

    /// Compute the render plan for every marked in-world prim,
    /// hand the `.water` entries to the `WaterPrimRenderer` for
    /// drawing, and record the hidden set. Runs on the
    /// object-sync cadence, so the hide is in place when the
    /// prims' faces refresh. The world view supplies each marked
    /// object's mesh + world transform through `supplyFor` (the
    /// bridge owns neither); unmarked objects, avatars, and
    /// attachments never reach the plan. Mesh/sculpt prims reach
    /// the plan through the LlMesh→PrimMesh supply (cycle 104,
    /// Android 3b0b7c70): the world view resolves the prim's
    /// sculpt asset through `waterPrimMeshSupply` (cached,
    /// request-once) and hands `planFor` the triangulated mesh;
    /// while the asset is still downloading `supplyFor` returns
    /// nil and the prim is planned on a later sync. Only the
    /// finite-box rule stays parametric — a mesh/sculpt prim's
    /// default params would false-positive as an untortured box.
    /// Displacers (`WaterPrimRender.Plan.Displacer`) are collected
    /// into world-space cut geometries and handed to both water
    /// renderers — the region water takes the cuts straddling its
    /// level (`regionWaterDisplacers`), each prim water instance
    /// takes the ones straddling its own level — while the
    /// displacer prim's own faces stay drawn (it is a normal prim,
    /// not water) and it stays pickable. Sculpt/mesh displacers
    /// resolve through the same supply (their cut is
    /// bounds-based, so the triangulated mesh works for them too).
    /// No-op while disconnected.
    func syncWaterPrimDraws(
        supplyFor: (UUID) -> WaterPrimDrawSupply?,
        light: EnvironmentLight,
        sky: WaterPrimSkyAtmosphere? = nil,
        camera: [Float],
        timeSeconds: Float,
        pixelAngle: Float,
        eep: WaterPrimEepWater = .defaultWater,
        normalMapAvailable: (UUID) -> Bool = { _ in false }
    ) {
        guard case .connected = state, session != nil else { return }
        var entries: [WaterPrimRendererEntry] = []
        var displacers: [WaterPrimRender.WaterPrimDisplacerCutGeometry] = []
        var hidden: Set<String> = []
        let eye = CameraVec3(x: camera[0], y: camera[1], z: camera[2])
        for id in waterPrimTracker.markedIds {
            guard let supply = supplyFor(id) else { continue }
            if supply.isAvatar || supply.isAttachment { continue }
            let key = id.uuidString
            let settings = waterPrimSettings[key] ?? WaterPrimSettings()
            let cached = waterPrimSyncCache.resolve(
                objectId: id, supply: supply, settings: settings, eep: eep)
            if waterPrimPlans[key] != cached.plan {
                waterPrimPlans[key] = cached.plan
            }
            switch cached.plan {
            case .displacer:
                // A displacer, not water: resolve it to a
                // world-space footprint + Z range (cycle 89,
                // Android dedb0723). Its own faces stay drawn —
                // it never joins `entries` or `hidden`.
                if let cut = cached.displacerCut {
                    displacers.append(cut)
                }
            case .water:
                guard case let .water(_, _, waterLevel: level, _, _, _, _) = cached.plan else { break }
                let geometry = cached.geometry
                if geometry.indexCount == 0 || geometry.indexCount > WaterPrimRenderer.maxIndexCount { continue }
                let walls = cached.walls
                // The underwater variant (cycle 92, Android
                // 84017d51; spec §4 "camera inside"): decided here
                // at plan time, while the mesh is in hand — the eye
                // is in this prim's water when it is inside the
                // closed mesh (ray parity) and below the water
                // level. The renderer swaps this prim's surface to
                // the underwater variant while it holds, unless
                // the description sets `U0`. `camera` is [x, y, z],
                // as the uniforms already assume.
                let underwater = WaterPrimRender.isEyeInsideVolume(
                    mesh: supply.mesh, eye: eye, waterLevel: level,
                    worldPosition: supply.worldPosition,
                    worldRotation: supply.worldRotation,
                    scale: supply.input.scale,
                    localBounds: cached.localBounds)
                entries.append(WaterPrimRendererEntry(
                    plan: cached.plan, geometry: geometry, walls: walls,
                    rotation: supply.worldRotation, underwater: underwater,
                    geometryGeneration: cached.geometryGeneration))
                hidden.insert(key)
            case .notWater:
                break
            }
        }
        waterHiddenObjectIds = hidden
        regionWaterDisplacers.set(displacers)
        waterPrimRenderer.sync(
            entries: entries, displacers: displacers,
            light: light, sky: sky, camera: camera,
            timeSeconds: timeSeconds, pixelAngle: pixelAngle,
            normalMapAvailable: normalMapAvailable)
        let newDrawCount = waterPrimRenderer.drawnCount
        if waterPrimDrawCount != newDrawCount {
            waterPrimDrawCount = newDrawCount
        }
    }

    /// The reflections-cubemap bind for prim water (mirror cycle
    /// 91, Android 0985e441, `WorldRenderer.syncEnvironment`):
    /// the feed point the environment sync calls, beside the
    /// region-water bind, so both water kinds always see the same
    /// cubemap — in BOTH branches: teardown-null (dynamic-sky
    /// IBL flag off, or the cubemap never built) and rebuild (a
    /// fresh texture after the SH fingerprint moved). A null bind
    /// restores the white placeholder + flag 0 on every live
    /// prim-water instance, so the analytic path resumes; a
    /// rebind only happens when the texture identity moves.
    /// The live caller is `syncEnvironmentReflections` (cycle
    /// 93 — O91.2 closed): it feeds this beside
    /// `syncRegionWaterEnvironmentMap` on every due sync. The
    /// texture handle is opaque (`AnyObject`) — no Filament
    /// Texture type exists on iOS yet; the Filament-on-Metal
    /// view supplies the real reflections texture when it
    /// lands.
    func syncWaterPrimEnvironmentMap(_ texture: AnyObject?) {
        waterPrimRenderer.bindEnvironmentMap(texture)
    }

    /// The refraction-pass texture currently applied to prim water
    /// (nil while the analytic path is in use) — the view binds
    /// this one texture to every prim-water material instance,
    /// with the per-command `useRefraction` flag from
    /// `WaterPrimDrawCommand.uniforms`.
    var waterPrimAppliedRefractionMap: AnyObject? {
        waterPrimRenderer.appliedRefractionMap
    }

    /// The refraction-pass texture bind for prim water (mirror cycle
    /// 118, Android 11b5e5d2, `WorldRenderer.syncEnvironment`):
    /// the feed point the world view calls when the refraction
    /// pass produces (or loses) its target, beside the
    /// region-water bind, so both water kinds always see the same
    /// texture — in BOTH branches: null before the first resize
    /// (no target yet) or after teardown, and the live texture
    /// after the first resize. A null bind restores the white
    /// placeholder + flag 0 on every live prim-water instance, so
    /// the analytic path resumes; a rebind only happens when the
    /// texture identity moves. The texture handle is opaque
    /// (`AnyObject`) — no Filament Texture type exists on iOS yet;
    /// the Filament-on-Metal view supplies the real refraction
    /// texture when it lands. The live caller is the world
    /// view's pass hook (O118.5): it feeds this beside
    /// `syncRegionWaterRefractionMap` whenever the pass
    /// retargets — the pass texture changes on resize, not on
    /// the 1 Hz environment cadence, so this is NOT fed from
    /// `syncEnvironmentReflections`.
    func syncWaterPrimRefractionMap(_ texture: AnyObject?) {
        waterPrimRenderer.bindRefractionMap(texture)
    }

    /// The refraction-pass texture bind for the region water
    /// (mirror cycle 118, Android 11b5e5d2 — the trunk's
    /// `EnvironmentRenderer.bindRefractionMap`, design §6,
    /// water): the same texture the prim water binds, fed by
    /// the same world-view pass hook, in BOTH branches. The
    /// region-water renderer does not exist on iOS yet, so the
    /// bind is applied state this bridge holds —
    /// `regionWaterRefractionMap` +
    /// `regionWaterRefractionMapEnabled` — which the renderer
    /// reads when it lands (it binds the texture to water.mat's
    /// `uRefractionMap` and flips `uUseRefraction` on the flag,
    /// exactly as the trunk does; a null bind restores the white
    /// placeholder and the analytic path). The identity gate
    /// is the cycle-118 resolver: a rebind only when the
    /// texture identity moves, a null-after-null is a
    /// no-change.
    func syncRegionWaterRefractionMap(_ texture: AnyObject?) {
        let bind = resolveRefractionMapBind(texture: texture, applied: regionWaterRefractionMap)
        if bind.changed {
            regionWaterRefractionMap = texture
            regionWaterRefractionMapEnabledState = bind.useRefraction
        }
    }

    /// The refraction-pass texture currently applied to the
    /// region water (nil while the analytic path is in use).
    var regionWaterAppliedRefractionMap: AnyObject? {
        regionWaterRefractionMap
    }

    /// Whether the region water samples the refraction texture
    /// (`uUseRefraction` 1) or the analytic fog tint (0).
    var regionWaterRefractionMapEnabled: Bool {
        regionWaterRefractionMapEnabledState
    }

    /// The reflections cubemap currently applied to prim water
    /// (nil while the analytic path is in use) — the view binds
    /// this one texture to every prim-water material instance,
    /// with the per-command `useEnvironmentMap` flag from
    /// `WaterPrimDrawCommand.uniforms`.
    var waterPrimAppliedEnvironmentMap: AnyObject? {
        waterPrimRenderer.appliedEnvironmentMap
    }

    /// The reflections-cubemap bind for the region water
    /// (mirror cycle 93, Android 84017d51 — the trunk's
    /// `EnvironmentRenderer.bindEnvironmentMap`, design §6,
    /// W-3): the same cubemap the prim water binds, fed by
    /// the same environment sync (`syncEnvironmentReflections`),
    /// in BOTH branches. The region-water renderer does not
    /// exist on iOS yet, so the bind is applied state this
    /// bridge holds — `regionWaterAppliedEnvironmentMap` +
    /// `regionWaterEnvironmentMapEnabled` — which the
    /// renderer reads when it lands (it binds the texture to
    /// water.mat's `uEnvironmentMap` and flips
    /// `uUseEnvironmentMap` on the flag, exactly as the
    /// trunk does; a null bind restores the white
    /// placeholder and the analytic path). The identity gate
    /// is the cycle-91 resolver: a rebind only when the
    /// texture identity moves, a null-after-null is a
    /// no-change.
    func syncRegionWaterEnvironmentMap(_ texture: AnyObject?) {
        let bind = resolveEnvironmentMapBind(texture: texture, applied: regionWaterEnvironmentMap)
        if bind.changed {
            regionWaterEnvironmentMap = texture
            regionWaterEnvironmentMapEnabledState = bind.useEnvironmentMap
        }
    }

    /// The reflections cubemap currently applied to the
    /// region water (nil while the analytic path is in use).
    var regionWaterAppliedEnvironmentMap: AnyObject? {
        regionWaterEnvironmentMap
    }

    /// Whether the region water samples the cubemap
    /// (`uUseEnvironmentMap` 1) or the analytic
    /// atmosphereColor path (0).
    var regionWaterEnvironmentMapEnabled: Bool {
        regionWaterEnvironmentMapEnabledState
    }

    /// Cubemap rebuilds since the session started (the
    /// trunk's `WorldStats.reflectionsRebuilds`).
    var reflectionsRebuilds: Int {
        reflectionsManager.rebuilds
    }

    /// True once a cubemap skybox has replaced the initial
    /// flat-colour skybox.
    var reflectionsInstalled: Bool {
        reflectionsManager.installed
    }

    /// Whether an environment sync is due at `now` (the
    /// trunk's `WorldRenderer.syncEnvironment` 1 Hz
    /// throttle): the first sync after connect always runs,
    /// then at most once per second. The world view checks
    /// this before generating the cubemap, so a throttled
    /// sync costs no sky evaluation.
    func isEnvironmentSyncDue(now: TimeInterval) -> Bool {
        guard let last = lastEnvironmentSync else { return true }
        return now - last >= 1.0
    }

    /// The live environment-sync caller (mirror cycle 93,
    /// Android 84017d51, `WorldRenderer.syncEnvironment`,
    /// 1 Hz throttle): feeds the fresh reflections texture
    /// to BOTH water binds — region water beside prim water
    /// — in BOTH branches, mirroring the trunk's call site
    /// exactly. `now` is the caller's clock (seconds);
    /// `fingerprint` is the sample's SH fingerprint (the
    /// same value the IndirectLight rebuild uses, so SH,
    /// reflections and background all change on the same
    /// sync); `skyRadiance` is the sky function (see
    /// `DynamicCubemap.generate`); `size` is the level-0
    /// cubemap edge (64 by default); `flatSky` is the
    /// horizon colour (`Lighting.sky`) for the flag-off
    /// flat skybox; `engine` is the Filament-on-Metal
    /// view's engine, or nil while no view exists. Returns
    /// true when the cubemap (and the skybox built from it)
    /// was rebuilt this sync. No-op while disconnected, and
    /// no-op when the sync is not due (the throttle);
    /// either way the waters keep their current bind. The
    /// ordering mirrors the trunk: teardown first on the
    /// flag-off branch (uninstall, then null to both
    /// waters); on the flag-on branch rebuild, then bind
    /// the (possibly unchanged) cubemap to both waters,
    /// then destroy the retired texture once both have
    /// rebound — so the water uses the previous sync's
    /// cubemap for one sync after a rebuild, the same sky
    /// either way, no pop. With no engine the waters fall
    /// back to the analytic path (null to both) and the
    /// manager is left alone — the view calls
    /// `clearEnvironmentState` when its engine goes away,
    /// so a dead handle can never rebind.
    @discardableResult
    func syncEnvironmentReflections(
        now: TimeInterval,
        fingerprint: Int64,
        skyRadiance: (Double, Double, Double) -> (Double, Double, Double),
        size: Int = DynamicCubemap.baseSize,
        dynamicSkyIbl: Bool,
        formatSupported: Bool,
        engine: ReflectionsEngine?,
        flatSky: [Double]
    ) -> Bool {
        guard case .connected = state, session != nil else { return false }
        guard isEnvironmentSyncDue(now: now) else { return false }
        lastEnvironmentSync = now
        guard let engine else {
            syncRegionWaterEnvironmentMap(nil)
            syncWaterPrimEnvironmentMap(nil)
            return false
        }
        if !dynamicSkyIbl {
            if reflectionsManager.installed {
                _ = reflectionsManager.uninstall(flatSky: flatSky, engine: engine)
            }
            syncRegionWaterEnvironmentMap(nil)
            syncWaterPrimEnvironmentMap(nil)
            return false
        }
        let rebuilt = reflectionsManager.update(
            fingerprint: fingerprint, skyRadiance: skyRadiance,
            size: size, formatSupported: formatSupported, engine: engine)
        syncRegionWaterEnvironmentMap(reflectionsManager.reflections)
        syncWaterPrimEnvironmentMap(reflectionsManager.reflections)
        reflectionsManager.destroyRetired(engine: engine)
        return rebuilt
    }

    /// Clear the environment state (logout): the reflections
    /// manager is dropped for a fresh instance, the
    /// region-water bind returns to the analytic path, and
    /// the sync throttle resets — a cubemap built for one
    /// region must never rebind into the next (the
    /// fingerprint gate would otherwise see the same sky
    /// and hand the new session the old session's texture).
    /// The view destroys the engine-side textures at its
    /// own teardown; this only drops the bridge's
    /// references (`ReflectionsManager.forget`).
    func clearEnvironmentState() {
        reflectionsManager.forget()
        reflectionsManager = ReflectionsManager()
        regionWaterEnvironmentMap = nil
        regionWaterEnvironmentMapEnabledState = false
        regionWaterRefractionMap = nil
        regionWaterRefractionMapEnabledState = false
        lastEnvironmentSync = nil
    }

    /// Clear the water-prim mirrors (login / logout): the tracker,
    /// the parsed settings, the plan cache, the pending fetches and
    /// the mesh/sculpt supply are per-session state — none of them
    /// survives into the next session, like the trunk's
    /// connect-clear.
    func clearWaterPrimPlans() {
        waterPrimTracker.clear()
        waterPrimSettings = [:]
        waterPrimPlans = [:]
        waterPrimPendingFetches = []
        waterPrimSyncCache.clear()
        waterPrimMeshSupply.clear()
        waterPrimRenderer.destroy()
        waterHiddenObjectIds = []
        regionWaterDisplacers.set([])
        waterPrimDrawCount = 0
    }

    /// Open (join) a group's chat session — the base's
    /// `openGroupChat` (SESSION_GROUP_START, dialog 15). The sim
    /// confirms with a ChatterBoxSessionStartReply caps event; the
    /// session row appears on the next refresh. Sessions are
    /// opened lazily on demand, never at login.
    func openGroupChat(groupId: UUID) {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return }
        session.openGroupChat(groupId: id)
        refreshGroupChat()
    }

    /// Send a line into a group chat session — the base's
    /// `sendGroupChat` (SESSION_SEND, dialog 17; the base appends
    /// the outgoing line to `chat` itself). Empty after trim, or
    /// no session, returns false and the composer keeps the text
    /// for retry. The session is opened first when it is not open
    /// (the base's send does NOT auto-open; the trunk's lazy start
    /// is the shell's call, made here).
    @discardableResult
    func sendGroupChat(groupId: UUID, text: String) -> Bool {
        guard case .connected = state, let session,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let id = Uuid.companion.parse(text: groupId.uuidString) else { return false }
        if !groupChatSessions.contains(where: { $0.id == groupId }) {
            session.openGroupChat(groupId: id)
        }
        session.sendGroupChat(groupId: id, text: text)
        refreshGroupChat()
        return true
    }

    /// Leave a group chat session — the base's `leaveGroupChat`
    /// (SESSION_DROP, dialog 18; the trunk calls the same value
    /// SESSION_LEAVE). The base forgets the session locally.
    func leaveGroupChat(groupId: UUID) {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return }
        session.leaveGroupChat(groupId: id)
        refreshGroupChat()
    }

    /// Ask for a group's notice summaries — the base's
    /// `requestGroupNotices` (GroupNoticesListRequest, Low 58); the
    /// answer fills `groupStore.noticeLists`.
    func requestGroupNotices(groupId: UUID) {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return }
        session.requestGroupNotices(groupId: id)
    }

    /// Ask for one notice's full text — the base's
    /// `requestGroupNotice` (GroupNoticeRequest, Low 60); the
    /// answer (dialog 37) fills `groupStore.notices`.
    func requestGroupNotice(noticeId: UUID) {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: noticeId.uuidString) else { return }
        session.requestGroupNotice(noticeId: id)
    }

    /// Answer a notice's attachment — the base's
    /// `respondToGroupNoticeAttachment` (dialog 33 accept with the
    /// destination folder's id in the bucket, dialog 34 decline
    /// with an empty bucket). The shell records the answer locally
    /// (the base keeps no attachment state) and refreshes so the
    /// card shows it. A notice without an attachment, or one
    /// already answered, answers nothing.
    func answerGroupNoticeAttachment(notice: GroupNoticeRow, accept: Bool) {
        guard case .connected = state, notice.hasAttachment, notice.attachmentState == .available,
              let session, let base = groupNoticeBases[notice.id.uuidString] else { return }
        session.respondToGroupNoticeAttachment(notice: base, accept: accept)
        noticeAttachmentStates[notice.id.uuidString] = accept ? .accepted : .declined
        refreshGroupChat()
    }

    /// Answer a banner offer — the base's `acceptOffer` /
    /// `declineOffer` (inventory → type folder / Trash on decline,
    /// group invite → GROUP_INVITATION_ACCEPT 35 / DECLINE 36,
    /// friend → accept/decline friendship, lure → accept teleports
    /// / decline sends nothing). The core drops the offer from its
    /// list either way; the banner refreshes on the next read.
    func acceptPendingOffer(_ offer: PendingOfferRow) {
        guard case .connected = state, let session, let base = pendingOfferBases[offer.id.uuidString] else { return }
        session.acceptOffer(offer: base)
        resolveNotificationByReference(offer.id.uuidString, status: .resolved, summary: "Accepted")
        refreshGroupChat()
    }

    func declinePendingOffer(_ offer: PendingOfferRow) {
        guard case .connected = state, let session, let base = pendingOfferBases[offer.id.uuidString] else { return }
        session.declineOffer(offer: base)
        resolveNotificationByReference(offer.id.uuidString, status: .dismissed, summary: "Declined")
        refreshGroupChat()
    }

    // MARK: - Social suite helpers (profiles, typing, unread, notification center)

    /// Open a resident profile sheet using live known facts (friends,
    /// nearby distance, shared groups) while honestly marking grid
    /// bio/picks as `.pendingBaseVerb` until Layer B lands.
    func openResidentProfile(id: UUID, fallbackName: String) {
        let isConnected: Bool = {
            if case .connected = state { return true }
            return false
        }()
        residentProfileTarget = ResidentProfileBuilder.build(
            id: id,
            fallbackName: fallbackName,
            friends: friendsList,
            nearby: nearbyAvatars,
            sharedGroups: [],
            bio: nil,
            loadState: isConnected ? .pendingBaseVerb : .unavailable("Not connected to Second Life.")
        )
    }

    /// Resolve a resident by display name (for mention taps where only
    /// sender name may be known) and open their profile sheet.
    func openResidentProfile(named name: String, knownId: UUID? = nil) {
        if let knownId {
            openResidentProfile(id: knownId, fallbackName: name)
            return
        }
        let lower = name.lowercased()
        if let friend = friendsList.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: friend.id, fallbackName: friend.displayName)
            return
        }
        if let nearby = nearbyAvatars.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: nearby.id, fallbackName: nearby.displayName)
            return
        }
        if let entry = imChatEntries.last(where: { !$0.outgoing && $0.fromName.lowercased() == lower }) {
            openResidentProfile(id: entry.fromId ?? entry.partnerId, fallbackName: entry.fromName)
            return
        }
        if let entry = groupChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openResidentProfile(id: fromId, fallbackName: entry.fromName)
            return
        }
        if let entry = localChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openResidentProfile(id: fromId, fallbackName: entry.fromName)
            return
        }
        // No UUID known for this sender yet — do not fabricate a fake grid profile.
        residentProfileTarget = ResidentProfile(
            id: UUID(),
            displayName: name,
            isFriend: false,
            isOnline: nil,
            distanceMeters: nil,
            sharedGroups: [],
            bio: nil,
            loadState: .unavailable("Resident UUID not available in current session.")
        )
    }

    func dismissResidentProfile() {
        residentProfileTarget = nil
    }

    /// Open a 1-to-1 IM conversation with a resident (from Friends,
    /// Nearby, or ResidentProfileView).
    func openImConversation(partnerId: UUID, partnerName: String) {
        imTargetPartner = (id: partnerId, name: partnerName)
    }

    func consumeImTarget() {
        imTargetPartner = nil
    }

    /// Mark a group's unread counter as read when the user opens it.
    func markGroupRead(groupId: UUID) {
        groupUnreadCounts[groupId] = 0
    }

    /// Visible unread badge count for a group row (0 while snoozed, O-139-1).
    func visibleGroupUnreadCount(groupId: UUID) -> Int {
        GroupSnoozeNotificationFilter.visibleUnreadCount(
            rawUnread: groupUnreadCounts[groupId] ?? 0,
            isSnoozed: isGroupSnoozed(groupId: groupId)
        )
    }

    /// Update live typing indicators from `TYPING_START` (41),
    /// `TYPING_STOP` (42), or incoming non-group IM (0).
    func noteTypingEvent(dialog: Int, from: String, fromGroup: Bool) {
        typingPeers = NotificationCenterPolicy.typingPeers(
            typingPeers,
            dialog: dialog,
            from: from.lowercased(),
            fromGroup: fromGroup)
    }

    func clearTypingPeers() {
        typingPeers = []
    }

    /// Live typing indicator text for a 1-to-1 IM partner, or nil.
    func typingIndicatorText(for partnerId: UUID, partnerName: String) -> String? {
        guard typingPeers.contains(partnerId.uuidString.lowercased()) else { return nil }
        return NotificationCenterPolicy.typingIndicatorLabel(
            name: partnerName.isEmpty ? "Resident" : partnerName)
    }

    /// Unread notification badge count for the header bell.
    var unreadNotificationCount: Int {
        NotificationCenterPolicy.unreadCount(notifications)
    }

    /// True when any active notification or script permission prompt
    /// requires security caution (Debit L$ / Elevated).
    var hasCautionNotification: Bool {
        pendingScriptPermissions.contains(where: { $0.requiresCaution })
            || notifications.contains(where: { $0.isActive && $0.requiresCaution })
    }

    /// First pending script permission prompt requiring caution (Debit L$).
    var firstCautionPermissionPrompt: ScriptPermissionPrompt? {
        pendingScriptPermissions.first(where: { $0.requiresCaution })
    }

    /// Restore persisted notifications for `agentKey`, expiring any
    /// active session-bound items from the previous session.
    func restoreNotificationsForAccount(agentKey: String) {
        notificationAccountId = agentKey
        let restored = NotificationCenterStore.restoreForLogin(agentId: agentKey)
        notifications = restored.items
        notificationDoNotDisturb = restored.doNotDisturb
        showingNotificationDrawer = false
        pendingWebLinkModal = nil
    }

    /// Expire active session-bound notifications on disconnect/logout
    /// and persist before resetting in-memory state.
    func expireAndResetNotificationsOnLogout() {
        if let agentKey = notificationAccountId {
            _ = NotificationCenterStore.expireAndPersistOnLogout(
                PersistedNotifications(items: notifications, doNotDisturb: notificationDoNotDisturb),
                agentId: agentKey)
        }
        notificationAccountId = nil
        notifications = []
        notificationDoNotDisturb = false
        showingNotificationDrawer = false
        pendingWebLinkModal = nil
        pendingScriptPermissions = []
        typingPeers = []
    }

    private func persistNotifications() {
        guard let agentKey = notificationAccountId else { return }
        NotificationCenterStore.save(
            PersistedNotifications(items: notifications, doNotDisturb: notificationDoNotDisturb),
            agentId: agentKey)
    }

    private func nextNotificationId() -> Int64 {
        let id = notificationNextId
        notificationNextId += 1
        return id
    }

    private func syncLiveOffersAndDialogsToNotifications(nowMs: Int64) {
        var changed = false
        for offer in pendingOffers {
            let ref = offer.id.uuidString
            guard recordedOfferNotificationIds.insert(ref).inserted else { continue }
            let record: NotificationRecord
            switch offer {
            case .lure(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .lure,
                    fromName: fromName, text: text, senderId: fromId.uuidString)
            case .friend(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .friend,
                    fromName: fromName, text: text, senderId: fromId.uuidString)
            case .inventory(_, let fromId, let fromName, let text, let assetType, _, let fromTask):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .inventoryOffer,
                    fromName: fromName, text: text, senderId: fromId.uuidString,
                    assetTypeLabel: assetTypeLabel(for: assetType), isTaskOffer: fromTask)
            case .groupInvite(_, let fromId, let fromName, let text, let fee, _, _, _):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .groupInvitation,
                    fromName: fromName, text: text, senderId: fromId.uuidString,
                    groupName: groupNamesById[fromId] ?? fromName, membershipFee: fee)
            }
            notifications = NotificationCenterPolicy.add(record, to: notifications)
            changed = true
        }
        for dialog in scriptDialogs {
            let receivedMs = Int64(dialog.receivedAt.timeIntervalSince1970 * 1000)
            let ref = NotificationCenterPolicy.scriptDialogRefId(
                objectId: dialog.objectId.uuidString,
                channel: dialog.channel,
                receivedAt: receivedMs)
            guard recordedDialogNotificationIds.insert(dialog.id).inserted else { continue }
            let record = NotificationCenterPolicy.scriptDialogRecord(
                nextId: nextNotificationId(),
                nowMs: nowMs,
                objectId: dialog.objectId.uuidString,
                objectName: dialog.objectName,
                ownerName: dialog.ownerName,
                message: dialog.message,
                channel: dialog.channel,
                receivedAt: receivedMs)
            _ = ref
            notifications = NotificationCenterPolicy.add(record, to: notifications)
            changed = true
        }
        if changed {
            persistNotifications()
        }
    }

    func recordSimulatorAlert(
        message: String,
        modal: Bool = false,
        senderName: String = "",
        senderId: String? = nil,
        senderIsObject: Bool = false
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard let record = NotificationCenterPolicy.alertRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            message: message,
            modal: modal,
            senderName: senderName,
            senderId: senderId,
            senderIsObject: senderIsObject) else { return }
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
    }

    func recordWebLink(
        objectName: String,
        objectId: String,
        message: String,
        url: String,
        presentModal: Bool = true
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let record = NotificationCenterPolicy.webLinkRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            objectName: objectName,
            objectId: objectId,
            message: message,
            url: url)
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
        if presentModal && !notificationDoNotDisturb {
            pendingWebLinkModal = record
        }
    }

    func recordScriptPermission(
        taskId: String,
        itemId: String,
        objectName: String,
        objectOwner: String,
        questions: Int,
        receivedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let prompt = ScriptPermissionPrompt(
            taskId: taskId,
            itemId: itemId,
            objectName: objectName,
            objectOwner: objectOwner,
            questions: questions,
            receivedAtMs: receivedAtMs)
        if !pendingScriptPermissions.contains(where: { $0.id == prompt.id }) {
            pendingScriptPermissions.append(prompt)
        }
        let record = NotificationCenterPolicy.scriptPermissionRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            taskId: taskId,
            itemId: itemId,
            objectName: objectName,
            objectOwner: objectOwner,
            questions: questions,
            receivedAt: receivedAtMs)
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
    }

    func answerScriptPermission(_ prompt: ScriptPermissionPrompt, grant: Bool) {
        pendingScriptPermissions.removeAll { $0.id == prompt.id }
        let summary = grant ? "Granted" : "Denied"
        resolveNotificationByReference(prompt.referenceId, status: .resolved, summary: summary)
    }

    func markNotificationRead(id: String) {
        notifications = NotificationCenterPolicy.markRead(id: id, in: notifications)
        persistNotifications()
    }

    func markAllNotificationsRead() {
        notifications = NotificationCenterPolicy.markAllRead(notifications)
        persistNotifications()
    }

    func dismissNotification(id: String) {
        notifications = NotificationCenterPolicy.dismiss(id: id, in: notifications)
        persistNotifications()
    }

    func clearReadNotifications() {
        notifications = NotificationCenterPolicy.clearRead(notifications)
        persistNotifications()
    }

    func setNotificationDoNotDisturb(_ enabled: Bool) {
        notificationDoNotDisturb = enabled
        persistNotifications()
    }

    func markWebLinkOpened(id: String) {
        notifications = NotificationCenterPolicy.markWebLinkOpened(id: id, in: notifications)
        persistNotifications()
    }

    func resolveNotificationByReference(_ referenceId: String, status: NotificationStatus, summary: String) {
        notifications = NotificationCenterPolicy.resolveByReference(
            referenceId: referenceId,
            status: status,
            summary: summary,
            in: notifications)
        persistNotifications()
    }

    /// Accept a chat-session invitation through the
    /// ChatSessionRequest capability (the base's
    /// `acceptGroupChatInvite`); without the capability the base
    /// reports the error and the invite is still dismissed
    /// locally. Declining has no wire form — dismiss is local-only
    /// (the base's own comment).
    func acceptGroupChatInvite(_ invite: GroupChatInviteRow) {
        guard case .connected = state, let session, let base = groupChatInviteBases[invite.sessionId.uuidString] else { return }
        session.acceptGroupChatInvite(invite: base)
        refreshGroupChat()
    }

    func dismissGroupChatInvite(_ invite: GroupChatInviteRow) {
        guard let session, let base = groupChatInviteBases[invite.sessionId.uuidString] else { return }
        session.dismissGroupChatInvite(invite: base)
        refreshGroupChat()
    }

    /// Point the Groups sheet at a group from outside it (the
    /// trunk's `ViewerHost.groupTarget`); the sheet opens the
    /// group and clears the target.
    func openGroupTarget(id: UUID, name: String) {
        groupTarget = GroupTarget(id: id, name: name)
    }

    func consumeGroupTarget() {
        groupTarget = nil
    }

    /// Answer a button dialog by choosing the button at
    /// `buttonIndex` (an index into `dialog.buttons`, wire order).
    /// Sends ScriptDialogReply (Low 191) through the base verb
    /// `session.respondToScriptDialog` — the sim delivers the label
    /// to the script as a listen event on the dialog channel, and no
    /// separate ChatFromViewer is sent. Returns `.refused` — and
    /// leaves the dialog queued — when the index names no button,
    /// the dialog is a text box (answer it with
    /// `answerScriptDialogText`), or the label cannot travel in the
    /// reply's Variable 1 field. NEVER calls the core's
    /// `acceptOffer` for a dialog: its accept path answers button 0
    /// unconditionally, which would answer the wrong button whenever
    /// the user picked another. Without a session, or when the
    /// offer behind the dialog is gone, the answer is refused and
    /// the dialog is dropped from the mirror (the core no longer
    /// holds it).
    @discardableResult
    func answerScriptDialog(_ dialog: ScriptDialog, buttonIndex: Int) -> ScriptDialogSendOutcome {
        let outcome = scriptDialogQueue.replyForButton(dialog: dialog, buttonIndex: buttonIndex)
        guard case .sent(let reply) = outcome else { return outcome }
        guard let session, let offer = scriptDialogOffers[dialog.id] else {
            scriptDialogQueue.dismiss(dialog)
            scriptDialogs = scriptDialogQueue.dialogs
            scriptDialogOffers.removeValue(forKey: dialog.id)
            return .refused("That dialog is no longer waiting — the session moved on.")
        }
        session.respondToScriptDialog(offer: offer, buttonIndex: Int32(buttonIndex))
        scriptDialogQueue.dismiss(dialog)
        scriptDialogs = scriptDialogQueue.dialogs
        scriptDialogOffers.removeValue(forKey: dialog.id)
        return .sent(reply)
    }

    /// Answer a text-box dialog with the typed `text`: it goes back
    /// as the label of the marker button, which is how llTextBox
    /// receives it. Empty text is not an answer (React-Linkpoint's
    /// rule, matching the official viewer), and text past 254 UTF-8
    /// bytes cannot travel in the reply field; both return
    /// `.refused` and leave the dialog queued. A VALID text reply
    /// returns `.pendingCoreVerb` — the base has NO text-box reply
    /// verb yet (O-SD-1: its `respondToScriptDialog` reads the label
    /// from the offer's buttons, and for a text box that button IS
    /// the marker string), so the bridge cannot send it; the dialog
    /// stays queued and the view says so. The base follow-up is a
    /// `respondToScriptDialogText(offer, text)` verb (or a label
    /// override on the existing verb).
    @discardableResult
    func answerScriptDialogText(_ dialog: ScriptDialog, text: String) -> ScriptDialogSendOutcome {
        scriptDialogQueue.replyForText(dialog: dialog, text: text)
    }

    /// Close a dialog without answering it. Calls the core's
    /// `declineOffer` — for a dialog the core's decline path is
    /// local-only (sends nothing), which is the viewer's ignore
    /// path. Without a session, or when the offer behind the dialog
    /// is gone, the mirror drops it locally.
    func dismissScriptDialog(_ dialog: ScriptDialog) {
        if let session, let offer = scriptDialogOffers[dialog.id] {
            session.declineOffer(offer: offer)
        }
        scriptDialogQueue.dismiss(dialog)
        scriptDialogs = scriptDialogQueue.dialogs
        scriptDialogOffers.removeValue(forKey: dialog.id)
    }

    // MARK: - L$ payments (mirror cycle 77)

    /// Clear the payment mirror (login / logout): the balance, the
    /// notices and any open payment target are per-session state —
    /// a payment from the last session never survives into the
    /// next, like the trunk's connect-clear.
    func clearPaymentState() {
        lindenBalance = nil
        paymentNotices = []
        paymentTarget = nil
        objectOwnerIds = [:]
        groupOwnedObjectIds = []
        groupNamesById = [:]
        requestedGroupNames = []
    }

    /// Open the confirmed L$ payment sheet for `target` — the
    /// trunk's `ViewerHost.openPaymentModal`. People/profile and
    /// balance-notice taps route here; the sheet itself is mounted
    /// on ConnectedView. Object taps from inside a sheet (Text
    /// Mode) present the sheet locally instead — iOS shows one
    /// modal at a time (D77.7).
    func openPaymentModal(_ target: PaymentTarget) {
        paymentTarget = target
    }

    /// Dismiss the payment sheet without sending anything.
    func dismissPaymentModal() {
        paymentTarget = nil
    }

    /// Refresh the L$ balance from the grid (`MoneyBalanceRequest`,
    /// Low 313) and re-read the core's `balance` flow into the
    /// published mirror. A balance READ, not a transfer — safe to
    /// call from the sheet's appear / Refresh button.
    ///
    /// TODO(first-Xcode-build): pin the `balance` `.value` read and
    /// the `NSNumber` → Int conversion against the built
    /// framework's generated header (Kotlin `Int?` exports as
    /// `NSNumber?` in the handler idiom, SessionBridge.swift:4439).
    func refreshLindenBalance() {
        guard let session, case .connected = state else { return }
        session.refreshBalance()
        lindenBalance = (session.balance.value_ as? NSNumber)?.intValue
    }

    /// Query an object's `PayPriceReply` (Low 162). The base has NO
    /// pay-price request verb yet (O-PAY-1: no
    /// `requestObjectPayPrice`, no `payPrices` flow), so today this
    /// always returns `.pendingCoreVerb` and the sheet shows the
    /// honest load-failed state with a retry — the object presets
    /// stay hidden until the verb lands. The signature already
    /// carries the trunk's shape (`objectId` + known `ownerId`) so
    /// the call site does not change when the verb lands. The
    /// trunk's request is RequestObjectPropertiesFamily (Medium 5)
    /// + RequestPayPrice (Low 161); PR #18 corrected the reply to
    /// ObjectPropertiesFamily Medium 10 (base `Wire.kt` agrees —
    /// the trunk's own `Wire.kt` still pins `medium(9)`, F86.1).
    func requestObjectPayPrice(objectId: UUID, ownerId: UUID?) -> PaymentPayPriceOutcome {
        guard session != nil else { return .pendingCoreVerb }
        return .pendingCoreVerb
    }

    /// The best known owner name for an object, or nil when not yet
    /// reported. Mirror cycle 86 (PR #18): the group-owned path
    /// now resolves shell-locally through
    /// `GroupOwnedObjectOwnerResolver` — a group-owned object
    /// shows "Group-owned" until its group name arrives, then
    /// "<Group Name> (Group)" — while a non-group object still
    /// shows "—" (nil) until an agent-name feed lands (the
    /// O-PAY-2 remainder: no `knownNames` feed in base yet, so
    /// never a guessed name). The owner id is the shell-local
    /// `objectOwners` map first, then the target's own owner id
    /// (already zero-UUID-filtered at construction) — the trunk's
    /// `knownObjectOwnerName` chain, minus its scene lookup, which
    /// the base `SimObject` cannot supply (no owner id — BF-86-2).
    func paymentOwnerName(for target: PaymentTarget) -> String? {
        guard case .inWorldObject(let objectId, _, _, let targetOwnerId) = target else {
            return nil
        }
        let ownerId = objectOwnerIds[objectId] ?? targetOwnerId
        return GroupOwnedObjectOwnerResolver.knownObjectOwnerName(
            objectId: objectId,
            ownerId: ownerId,
            groupOwnedObjectIds: groupOwnedObjectIds,
            groupNames: groupNamesById,
            membershipNames: Dictionary(
                uniqueKeysWithValues: groupMemberships.map { ($0.id, $0.name) }),
            knownAgentNames: [:]
        )
    }

    /// Record a group-owned object (mirror cycle 86, PR #18,
    /// `ViewerSession` ObjectProperties arm): the object's owner
    /// is its group id, and the group name is demanded when
    /// unknown. Returns the group ids newly demanded — the actual
    /// `UUIDGroupNameRequest` (Low 237) send is base-gated
    /// (BF-86-1), so today the demand is only recorded. No live
    /// call site yet: the base exposes no ObjectProperties /
    /// ObjectUpdate owner feed (BF-86-2) — this is the hookup
    /// point for it, vector-pinned.
    @discardableResult
    func noteGroupOwnedObject(objectId: UUID, groupId: UUID) -> [UUID] {
        guard groupId != GroupOwnedObjectOwnerResolver.nilUUID else { return [] }
        objectOwnerIds[objectId] = groupId
        groupOwnedObjectIds.insert(objectId)
        return requestGroupNamesIfNeeded([groupId])
    }

    /// Record a valid (non-zero) owner for an object (mirror cycle
    /// 86, PR #18, ObjectProperties arm): a valid owner REMOVES
    /// the object from the group-owned set — an object the grid
    /// once reported group-owned is not group-owned anymore once
    /// a real owner appears. No live call site yet (BF-86-2).
    func noteObjectOwner(objectId: UUID, ownerId: UUID) {
        guard ownerId != GroupOwnedObjectOwnerResolver.nilUUID else { return }
        objectOwnerIds[objectId] = ownerId
        groupOwnedObjectIds.remove(objectId)
    }

    /// Demand group names for `wanted`, once each (mirror cycle
    /// 86, PR #18, `requestGroupNames`): the pure selection —
    /// non-zero, unknown, not already requested — is recorded so
    /// a later send never re-asks. The send itself is base-gated
    /// (BF-86-1: base has no `UUIDGroupNameRequest` Low 237 verb);
    /// the returned ids are the demand, chunked at 50 per request
    /// by the sender when the verb lands.
    @discardableResult
    func requestGroupNamesIfNeeded(_ wanted: [UUID]) -> [UUID] {
        let fresh = GroupOwnedObjectOwnerResolver.freshGroupNameRequests(
            wanted: wanted,
            knownGroupIds: Set(groupNamesById.keys),
            alreadyRequested: requestedGroupNames
        )
        requestedGroupNames.formUnion(fresh)
        return fresh
    }

    /// Submit a CONFIRMED payment: re-validates the draft against
    /// the live balance and the object's pay price, exactly as the
    /// trunk's `submitConfirmedPayment` does — then STOPS. Live L$
    /// transfers are Joe-gated, so this shell returns
    /// `.transferGated` and NEVER calls the base's `payResident` /
    /// `payObject` / `transferMoney` (the trunk's submit is the
    /// only sender of `MoneyTransferRequest`; nothing here sends
    /// one). The sheet reports the gate and keeps the draft — the
    /// live-transfer leg flips this one return when Joe approves
    /// it, and the vectors pin that flip (R1.gate).
    func submitConfirmedPayment(
        target: PaymentTarget,
        amount: Int,
        isResident: Bool,
        ownerName: String?,
        description: String,
        usingCustomInput: Bool,
        payPrice: ObjectPayPrice?
    ) -> PaymentSubmissionResult {
        guard session != nil, case .connected = state else {
            return .disconnected
        }
        let validation = PaymentValidator.validate(
            amount: amount,
            rawInputEmpty: false,
            currentBalance: lindenBalance,
            isResident: isResident,
            targetId: target.targetId,
            selfId: selfId,
            payPrice: payPrice,
            usingCustomInput: usingCustomInput
        )
        if case .valid = validation {
            return .transferGated
        }
        return .rejected(reason: validation)
    }

    // MARK: - Text mode (U-60)

    /// Push the current text-mode preferences into the core. Called
    /// once per successful login (see `finishLogin`) and on every
    /// preference edit while connected. No-op while disconnected —
    /// the stored values are re-applied at the next login. The
    /// gate is read live by every fetcher, so a stored `true` must
    /// be in place before the first ObjectUpdate, not after the
    /// downloads have already started.
    func applyTextModeSettings() {
        session?.updateTextModeSettings(settings: textModePreferences.toBase())
    }

    /// Replace the text-mode preferences for the logged-in account:
    /// persist under the account's key (as the core's v1 text) and
    /// push into the core when a session is live. The text-mode
    /// view calls this; until it lands, the viewer defaults stand
    /// (assets fetch — a corrupt stored file can never silently
    /// blind the client).
    func updateTextModePreferences(_ preferences: TextModePreferences) {
        textModePreferences = preferences
        if let account = textModeAccount {
            preferences.save(gridKey: account.gridKey, name: account.name)
        }
        applyTextModeSettings()
    }

    /// The no-pick click surface (libomv's `ClickObject(localID)`):
    /// all-zero vectors, face 0 — exactly core
    /// `GrabSurfaceInfo.ZERO` (`Messages.kt:826`). The shell has no
    /// 3D pick to fill a surface from yet (the Filament world view
    /// is a later milestone), so every touch/grab/release goes out
    /// with this surface.
    /// Pinned (Appetize header dump, `4004641c`): the nested class
    /// is `linkpoint_base.Messages.GrabSurfaceInfo` and the
    /// companion's zero is `.companion.ZERO` — NOT the flattened
    /// `MessagesGrabSurfaceInfo` / `.zero` spellings. If a later
    /// framework export names it differently, this is the one line
    /// that changes — the four verbs below pass the surface through
    /// untouched.
    private var zeroSurface: linkpoint_base.Messages.GrabSurfaceInfo {
        linkpoint_base.Messages.GrabSurfaceInfo.companion.ZERO
    }

    /// Build a Kotlin FloatArray from three Swift floats (an
    /// LLVector3 grab offset / position).
    /// TODO(first-Xcode-build): pin `KotlinFloatArray(size:)` and
    /// `set(index:value:)` against the built framework.
    private func floatArray(_ values: [Float]) -> KotlinFloatArray {
        let array = KotlinFloatArray(size: Int32(values.count))
        for (index, value) in values.enumerated() {
            array.set(index: Int32(index), value: value)
        }
        return array
    }

    /// Touch an object (U-60): ObjectGrab + DeGrab 50 ms apart,
    /// the libomv `ClickObject(localID)` shape. Fire-and-forget —
    /// the core launches it in the session scope. No-op while
    /// disconnected. `localId` is the object's region-local id
    /// from `nearbyObjects()`.
    func touchObject(localId: Int64) {
        guard case .connected = state, let session else { return }
        session.touchObject(localId: localId, surface: zeroSurface)
    }

    /// Touch an object at a picked face / UV (spec S6
    /// fallback): the HUD-prim activation fallback — the
    /// ray-pick at the node centre failed (geometry still
    /// streaming, or the centre is hollow) — still sends
    /// `session.touchObject` at face 0, UV (0.5, 0.5), ST
    /// from face 0's texture, so a VoiceOver click on a HUD
    /// prim always produces a touch, never a silent no-op
    /// (`HudRenderer.kt:292-306` `activateVirtualPrim`).
    /// The same surface shape (one `GrabSurfaceInfo` entry
    /// per grab, face + UV/ST + zero position/normal/
    /// binormal) is what the core's `touchObject` already
    /// sends with the zero surface — only the UV/ST and
    /// face differ. No-op while disconnected.
    /// TODO(first-Xcode-build): pin the `GrabSurfaceInfo`
    /// constructor's Swift labels against the built
    /// framework (the `.companion.ZERO` spelling is pinned
    /// from the Appetize header dump; the constructor is
    /// the standard Kotlin/Native data-class mapping).
    func touchObject(localId: Int64, face: Int, uv: (Float, Float), st: (Float, Float)) {
        guard case .connected = state, let session else { return }
        let surface = linkpoint_base.Messages.GrabSurfaceInfo(
            uvCoord: floatArray([uv.0, uv.1, 0]),
            stCoord: floatArray([st.0, st.1, 0]),
            faceIndex: Int32(face),
            position: floatArray([0, 0, 0]),
            normal: floatArray([0, 0, 0]),
            binormal: floatArray([0, 0, 0]))
        session.touchObject(localId: localId, surface: surface)
    }

    /// Grab an object and hold it (U-60, ObjectGrab, Low 117).
    /// The grab is held until `releaseGrab`; drag updates go
    /// through `moveGrabbedObject`. No-op while disconnected.
    func grabObject(localId: Int64) {
        guard case .connected = state, let session else { return }
        session.grabObject(localId: localId, grabOffset: nil, surface: zeroSurface)
    }

    /// Move a grabbed object (U-60, ObjectGrabUpdate, Low 118).
    /// Takes the object's FULL id, per the template — resolved
    /// here from the local id via the SceneStore snapshot, so the
    /// caller never invents one. Returns false when the object is
    /// not in the snapshot or has no full id yet (a terse update
    /// carries no full id until a full update arrives).
    /// `timeSinceLastMs` is the milliseconds since the last update
    /// (the sim caps it at 100). The grab offset / position are
    /// region-space LLVector3s. No-op while disconnected.
    @discardableResult
    func moveGrabbedObject(localId: Int64, offset: [Float], position: [Float], timeSinceLastMs: Int64) -> Bool {
        guard case .connected = state, let session else { return false }
        guard
            let object = session.scene.snapshot().first(where: { $0.localId == localId }),
            let fullId = object.fullId
        else { return false }
        session.moveGrabbedObject(
            objectId: fullId,
            grabOffsetInitial: floatArray(offset),
            grabPosition: floatArray(position),
            timeSinceLastMs: timeSinceLastMs,
            surface: zeroSurface
        )
        return true
    }

    /// Release a grabbed object (U-60, ObjectDeGrab, Low 119).
    /// The same (zero) surface that went out with the grab goes
    /// out here. No-op while disconnected.
    func releaseGrab(localId: Int64) {
        guard case .connected = state, let session else { return }
        session.releaseGrab(localId: localId, surface: zeroSurface)
    }

    /// The objects the SceneStore knows in this region, as the
    /// text-mode view consumes them — local id, full id, avatar
    /// flag, animesh-root flag. Sorted by local id. NO NAMES: an
    /// ObjectUpdate carries no object name (names arrive via
    /// ObjectProperties, which the core does not fetch yet), so the
    /// view lists local ids and never invents a name — see
    /// docs/TEXT-MODE-IOS.md. Empty until ObjectUpdate traffic
    /// arrives; the local OpenSim sends it, so this populates
    /// there. (D60.4: this list keeps flowing with no-asset-fetch
    /// on — the gate stops downloads, never the scene.)
    func nearbyObjects() -> [TextModeObject] {
        guard let session else { return [] }
        return session.scene.snapshot().map { object in
            TextModeObject(
                localId: object.localId,
                fullId: object.fullId?.description,
                isAvatar: object.isAvatar,
                isAnimeshRoot: object.isAnimeshRoot
            )
        }.sorted { $0.localId < $1.localId }
    }

    /// Create a landmark at the agent's current position (U-60):
    /// CreateInventoryItem (Low 305) with Type / InvType
    /// AT_LANDMARK / IT_LANDMARK (3) into the Landmarks folder,
    /// zero transaction id — the simulator builds the landmark
    /// asset from where the agent stands, so no asset data and no
    /// position are sent. Returns false when the Landmarks folder
    /// is not known yet (the shell fetches inventory first) or the
    /// name is blank. The created item's id is sim-assigned and
    /// arrives via UpdateCreateInventoryItem / the folder's next
    /// fetch — never invented. No-op while disconnected.
    @discardableResult
    func createLandmark(name: String, description: String = "") -> Bool {
        guard case .connected = state, let session else { return false }
        return session.createLandmark(name: name, description: description)
    }

    /// The landmarks in the Landmarks folder, from inventory state
    /// (empty until the shell fetches it).
    func landmarks() -> [TextModeLandmark] {
        guard let session else { return [] }
        return session.landmarks().map { item in
            TextModeLandmark(id: item.id.description, name: item.name)
        }
    }

    /// Teleport to a landmark by its inventory item id (U-60,
    /// TeleportLandmarkRequest, Low 65). The id must be a canonical
    /// UUID string from `landmarks()`; anything else is ignored.
    /// No-op while disconnected.
    func teleportToLandmark(id: String) {
        guard case .connected = state, let session, let landmarkId = Uuid.companion.parse(text: id) else { return }
        let name = landmarks().first { $0.id == id }?.name ?? id
        teleportSession = teleportSessionStore.startTeleportSession(
            target: .landmark(id: id, name: name)
        )
        session.teleportToLandmark(landmarkId: landmarkId)
        startTeleportObservationIfNeeded()
    }

    /// The gestures in the loaded inventory (asset type 21), as the
    /// text-mode view consumes them — item id + name. Empty until
    /// the shell fetches inventory. A gesture plays through the
    /// core's v2 player (`playGesture`), never by re-parsing the
    /// asset on this side.
    func gestures() -> [TextModeGesture] {
        guard let session, let inv = session.inventory.value_ as? InventoryState else { return [] }
        return inv.items.values.flatMap { $0 }
            .filter { $0.assetType == 21 }
            .map { item in TextModeGesture(id: item.id.description, name: item.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// The animations in the loaded inventory (asset type 20), as
    /// the text-mode view consumes them — item id + name. Empty
    /// until the shell fetches inventory.
    func animations() -> [TextModeAnimation] {
        guard let session, let inv = session.inventory.value_ as? InventoryState else { return [] }
        return inv.items.values.flatMap { $0 }
            .filter { $0.assetType == 20 }
            .map { item in TextModeAnimation(id: item.id.description, name: item.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// Play a gesture by its inventory item id (U-60): the core
    /// resolves the item to its asset id, fetches the v2 asset
    /// through the ViewerAsset cap, and plays it in the session
    /// scope. Returns false (plus a core notice) when the item is
    /// not in the loaded inventory or has no asset id. A fetch
    /// failure is reported the same way; the play itself runs
    /// asynchronously. False when no-asset-fetch is on (the fetch
    /// cannot start) — the toggle and the verb are honest about
    /// that in the view. No-op while disconnected.
    @discardableResult
    func playGesture(itemId: String) -> Bool {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: itemId) else { return false }
        return session.playGesture(itemId: id)
    }

    /// Play a gesture by its asset id (U-60). Returns false when
    /// the fetch cannot start (no-asset-fetch is on, or no
    /// ViewerAsset cap yet). No-op while disconnected.
    @discardableResult
    func playGestureAsset(assetId: String) -> Bool {
        guard case .connected = state, let session, let id = Uuid.companion.parse(text: assetId) else { return false }
        return session.playGestureAsset(assetId: id)
    }

    /// Start an animation on our own avatar (U-60): one
    /// AgentAnimation toggle out. The animation is remembered by
    /// the core so `stopAllAnimations` can stop it later.
    /// No-op while disconnected.
    func startAnimation(id: String) {
        guard case .connected = state, let session, let animId = Uuid.companion.parse(text: id) else { return }
        session.startAnimation(animId: animId)
    }

    /// Stop an animation on our own avatar (U-60): one
    /// AgentAnimation toggle out. No-op while disconnected.
    func stopAnimation(id: String) {
        guard case .connected = state, let session, let animId = Uuid.companion.parse(text: id) else { return }
        session.stopAnimation(animId: animId)
    }

    /// Stop every animation on our own avatar (U-60, Radegast's
    /// "stop all animations"): one batched AgentAnimation with an
    /// off toggle for each animation we started, each AO animation
    /// currently playing, and each animation the sim last signaled.
    /// A pulse, not an AO disable. No-op while disconnected.
    func stopAllAnimations() {
        guard case .connected = state, let session else { return }
        session.stopAllAnimations()
    }

    /// Sit on the ground (U-60, Radegast's World-menu "ground
    /// sit"). No-op while disconnected.
    func sitOnGround() {
        guard case .connected = state, let session else { return }
        session.sitOnGround()
    }

    /// Stand up (U-60, Radegast's World-menu "stand"). No-op
    /// while disconnected.
    func standUp() {
        guard case .connected = state, let session else { return }
        session.standUp()
    }

    /// Teleport home (U-60, Radegast's World-menu "teleport
    /// home"). No-op while disconnected.
    func teleportHome() {
        guard case .connected = state, let session else { return }
        // Mirror cycle 15: stamp the shell-side session before the
        // core verb runs, as the base does (`ViewerSession.kt:1039`
        // — `startTeleportSession("Home")` before the request).
        teleportSession = teleportSessionStore.startTeleportSession(target: .home)
        session.teleportHome()
        startTeleportObservationIfNeeded()
    }

    // MARK: - Inventory workspace (Android PR #15 mirror, cycle 83)

    /// The shell's read of the base inventory state, published so
    /// InventoryView re-renders when the base state moves. The
    /// base is the authority; the snapshot is a read — the view
    /// re-reads it after every fetch and every mutation.
    private(set) var inventorySnapshot = InventorySnapshot()

    /// Inventory item ids of gestures currently active on the simulator
    /// this session, mirrored from the base `session.activeGestureIds`.
    private(set) var activeGestureIds: Set<UUID> = []

    /// Mirror cycle 342: Quick Unpacker progress (Android
    /// ViewerHost.unpackProgress). Published so InventoryView's
    /// banner renders it. D342.1 — the live flow cannot run
    /// until base lands the unpack verbs; until then
    /// unpackBoxItem reports the honest pending error through
    /// this same state machine.
    var unpackProgress: UnpackProgressState = .idle

    /// Foreground-only `TextureFetchSource` backed by the region `ViewerAsset`
    /// capability and Apple `ImageIO` JPEG 2000 decoding. Honors
    /// `textModePreferences.noAssetFetch` before touching the network.
    @ObservationIgnored lazy var textureFetchSource: ViewerAssetTextureFetchSource = ViewerAssetTextureFetchSource(
        capabilityUrlProvider: { [weak self] in
            (self?.session?.capabilities.value_ as? [String: String])?["ViewerAsset"]
        },
        isAssetFetchAllowed: { [weak self] in
            !(self?.textModePreferences.noAssetFetch ?? false)
        }
    )

    /// Wired to the base `ViewerSession.purgeInventoryFolder` verb
    /// (BF-83-1: AIS3 DELETE `category/{id}/children`, else UDP
    /// `PurgeInventoryDescendents`). Enables Empty Trash in `InventoryView`.
    let supportsPurgeInventoryFolder = true

    /// Re-reads the live base inventory state into the published
    /// snapshot. No-op while disconnected (the snapshot keeps
    /// its last value; the view shows the empty state).
    func refreshInventorySnapshot() {
        guard let session, let inv = session.inventory.value_ as? InventoryState else { return }
        inventorySnapshot = InventorySnapshot(inv)
        if let rawGestures = session.activeGestureIds.value_ as? Set<AnyHashable> {
            activeGestureIds = Set(rawGestures.compactMap { UUID(uuidString: "\($0)") })
        }
    }

    /// True when the gesture with [itemId] is currently active on the simulator.
    func isGestureActive(itemId: UUID) -> Bool {
        activeGestureIds.contains(itemId)
    }

    /// Fetches one folder's contents (FetchInventoryDescendents2
    /// / AIS3, base `fetchInventoryFolder`, suspend). The caller
    /// refreshes the snapshot on success. Error carries the
    /// base's failure (HTTP status / not connected).
    ///
    /// TODO(first-Xcode-build): pin the completion-handler shape
    /// for a Unit-returning suspend — the tree's only suspend
    /// precedent (connect/logout) is Unit-returning, carrying
    /// only the error; this follows that spelling.
    func fetchInventoryFolder(id: UUID, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let folderId = Uuid.companion.parse(text: id.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.fetchInventoryFolder(folderId: folderId) { error in
            completion(error)
        }
    }

    /// Dismisses the unpack status banner (Android
    /// ViewerHost.dismissUnpackProgress).
    func dismissUnpackProgress() {
        unpackProgress = .idle
    }

    /// Cycle 463 (#117B): manually delete a temporary rezzed
    /// box kept in-world after an unconfirmed unpack (Android
    /// ViewerHost.deleteUnpackedBox: delete if connected, then
    /// Idle). D342.1: base has no deleteObject verb on iOS, so
    /// this reports the honest pending error (box local id in
    /// the reason) instead of pretending the box is gone.
    func deleteUnpackedBox(localId: Int64) {
        guard case .unconfirmed(let name, _, _) = unpackProgress else {
            unpackProgress = .idle
            return
        }
        unpackProgress = .error(
            itemName: name,
            reason: "Deleting the kept box (local id \(localId)) needs the base deleteObject verb — not yet available on iOS. The box is still in-world.")
    }

    /// Cycle 463 (#117B): Rez in World row (Android
    /// session.rezInventoryItem, 2 m in front of avatar).
    func rezInventoryItemInWorld(item: InventoryItemInfo) {
        guard case .connected = state, session != nil else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        rezInventoryItem(itemId: item.id) { [weak self] error in
            if let error {
                Task { @MainActor in
                    self?.unpackProgress = .error(
                        itemName: item.name,
                        reason: "Unable to rez \"\(item.name)\" in world: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Unpacks a boxed Inventory object (`assetType == 6`).
    /// D342.1: STUB — the live flow needs the base unpack verbs
    /// (see the hunk header). Until they land this reports the
    /// pending error through the banner, exactly as a real
    /// failure would surface; it never pretends to unpack.
    func unpackBoxItem(item: InventoryItemInfo) {
        guard case .connected = state, session != nil else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.baseVerbsPending)
    }

    /// Creates a notecard (Android
    /// ViewerSession.createNotecardAsync). D342.4: STUB — throws
    /// the honest pending error until base lands the verb.
    func createNotecard(folderId: UUID, name: String, body: String) async throws {
        guard case .connected = state, session != nil else {
            throw InventoryBridgeError.noSession
        }
        throw InventoryBridgeError.notecardSaveUnavailable
    }

    /// Saves notecard text (Android
    /// ViewerSession.saveNotecardText). D342.4: STUB — throws
    /// the honest pending error until base lands the verb.
    func saveNotecardText(item: InventoryItemInfo, body: String) async throws {
        guard case .connected = state, session != nil else {
            throw InventoryBridgeError.noSession
        }
        throw InventoryBridgeError.notecardSaveUnavailable
    }

    /// Creates a folder under [parentId] (base suspend
    /// `createInventoryFolder`, AIS3 POST then UDP fallback; the
    /// server-assigned id lands in the base model — the shell
    /// re-reads the snapshot rather than trusting the return).
    /// The name is trimmed to 63 characters by the base.
    ///
    /// Mirror cycle 179 (Android PR #22): the service must hand
    /// back a real new id — never the parent id, never the zero
    /// UUID. The base files whatever it got into the local model
    /// (BF-179-2 tracks the base-side check); the shell refuses
    /// to report success on a bogus id instead of showing a
    /// folder that is its own parent. The UDP path returns a
    /// fresh client-generated id, so this check cannot fire
    /// there; the AIS path returns the server-assigned id.
    func createInventoryFolder(parentId: UUID, name: String, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let parent = Uuid.companion.parse(text: parentId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.createInventoryFolder(parentId: parent, name: name, typeDefault: -1) { createdId, error in
            if let error {
                completion(error)
                return
            }
            let createdUUID = createdId.flatMap { UUID(uuidString: "\($0)") }
            guard InventorySnapshot.isValidCreatedFolderId(createdUUID, parentId: parentId) else {
                completion(InventoryBridgeError.invalidCreatedFolderId)
                return
            }
            completion(nil)
        }
    }

    /// Renames a folder (base suspend `renameInventoryFolder`:
    /// AIS3 PATCH, else the full-record UDP update). The base
    /// refuses protected system folders; the error surfaces.
    func renameInventoryFolder(folderId: UUID, newName: String, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let folder = Uuid.companion.parse(text: folderId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.renameInventoryFolder(folderId: folder, newName: newName) { error in
            completion(error)
        }
    }

    /// Renames an item (base suspend `renameInventoryItem`:
    /// AIS3 PATCH, else the full-record UDP update).
    func renameInventoryItem(itemId: UUID, newName: String, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.renameInventoryItem(itemId: item, newName: newName) { error in
            completion(error)
        }
    }

    /// Moves a folder under a new parent (base sync
    /// `moveInventoryFolder`: UDP MoveInventoryFolder — moves
    /// are never AIS3 by the base's rule 4; the local model
    /// follows at send time). The cycle guard (never move a
    /// folder into itself or its subtree) is the view's
    /// eligible-targets list; the base re-parents on send.
    func moveInventoryFolder(folderId: UUID, newParentId: UUID, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session,
              let folder = Uuid.companion.parse(text: folderId.uuidString),
              let parent = Uuid.companion.parse(text: newParentId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.moveInventoryFolder(folderId: folder, targetParentId: parent)
        completion(nil)
    }

    /// Moves an item into another folder (base sync
    /// `moveInventoryItem`: UDP MoveInventoryItem — moves are
    /// never AIS3 by the base's rule 4; a non-empty [newName]
    /// renames in the same message). The local model follows at
    /// send time.
    func moveInventoryItem(itemId: UUID, newFolderId: UUID, newName: String = "", completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session,
              let item = Uuid.companion.parse(text: itemId.uuidString),
              let folder = Uuid.companion.parse(text: newFolderId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.moveInventoryItem(itemId: item, targetFolderId: folder, newName: newName)
        completion(nil)
    }

    /// Moves a folder to Trash (the trunk's
    /// `trashInventoryFolderAsync` — a move into the Trash
    /// folder, which the base's move verb performs). Errors when
    /// the grid has no Trash folder.
    func trashInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard let trash = inventorySnapshot.trashFolderId() else {
            completion(InventoryBridgeError.noTrashFolder)
            return
        }
        moveInventoryFolder(folderId: folderId, newParentId: trash, completion: completion)
    }

    /// Moves an item to Trash (the trunk's
    /// `trashInventoryItemAsync` — a move into the Trash
    /// folder). Errors when the grid has no Trash folder.
    func trashInventoryItem(itemId: UUID, completion: @escaping (Error?) -> Void) {
        guard let trash = inventorySnapshot.trashFolderId() else {
            completion(InventoryBridgeError.noTrashFolder)
            return
        }
        moveInventoryItem(itemId: itemId, newFolderId: trash, completion: completion)
    }

    /// Permanently deletes a folder and everything the local
    /// model knows is inside it (base suspend
    /// `deleteInventoryFolder`; a 410 already-gone is reconciled
    /// by the base, not an error).
    func removeInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let folder = Uuid.companion.parse(text: folderId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.deleteInventoryFolder(folderId: folder) { error in
            completion(error)
        }
    }

    /// Permanently deletes an item (base suspend
    /// `deleteInventoryItem`; a 410 already-gone is reconciled
    /// by the base, not an error).
    func removeInventoryItem(itemId: UUID, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.deleteInventoryItem(itemId: item) { error in
            completion(error)
        }
    }

    /// Permanently purges all descendents of Trash (`typeDefault == 14`)
    /// or Lost and Found (`typeDefault == 16`) via the base suspend
    /// `purgeInventoryFolder` verb (BF-83-1: AIS3 DELETE
    /// `category/{id}/children` with UDP `PurgeInventoryDescendents`
    /// fallback). Never mutates `inventorySnapshot` locally; caller
    /// refreshes via `refreshInventorySnapshot()` on success.
    func purgeInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard case .connected = state, let session, let folder = Uuid.companion.parse(text: folderId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.purgeInventoryFolder(folderId: folder) { error in
            completion(error)
        }
    }

    /// Wears a clothing/body-part item or attaches an inventory object
    /// to the avatar via the base suspend `attachInventoryItem` verb
    /// (BF-83-6). Pass `replace: false` to Add an attachment without
    /// replacing existing items at the attachment point.
    func attachInventoryItem(
        itemId: UUID,
        attachPoint: Int = 0,
        replace: Bool = false,
        completion: @escaping (Error?) -> Void
    ) {
        guard case .connected = state, let session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.attachInventoryItem(itemId: item, attachPoint: Int32(attachPoint), replace: replace) { error in
            completion(error)
        }
    }

    /// Rezzes an inventory object in world in front of the avatar via
    /// the base suspend `rezInventoryItem` verb (BF-83-6, `RezObject`).
    func rezInventoryItem(
        itemId: UUID,
        distanceMeters: Float = 2.0,
        completion: @escaping (Error?) -> Void
    ) {
        guard case .connected = state, let session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.rezInventoryItem(itemId: item, distanceMeters: distanceMeters) { error in
            completion(error)
        }
    }

    /// Activates or deactivates an inventory gesture on the simulator
    /// via the base suspend `activateGesture` verb (BF-83-6).
    func setGestureActive(
        itemId: UUID,
        active: Bool,
        completion: @escaping (Error?) -> Void
    ) {
        guard case .connected = state, let session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
            completion(InventoryBridgeError.noSession)
            return
        }
        session.activateGesture(itemId: item, active: active) { error in
            completion(error)
        }
    }

    /// Fetches and decodes an inventory texture (`assetType == 0`) through the
    /// foreground-only `ViewerAssetTextureFetchSource` using Apple `ImageIO`.
    func loadTexturePreview(assetId: UUID) async -> Result<TexturePreviewImage, Error> {
        guard case .connected = state, session != nil else {
            return .failure(InventoryBridgeError.noSession)
        }
        let result = await textureFetchSource.fetchDecodedImage(id: assetId)
        switch result {
        case .success(let decoded):
            return .success(TexturePreviewImage(
                cgImage: decoded.cgImage,
                width: decoded.width,
                height: decoded.height,
                hasAlpha: decoded.hasAlpha
            ))
        case .failure(let error):
            return .failure(TexturePreviewLoadError.underlying(error))
        }
    }

    /// Fetches a notecard asset (`AT_NOTECARD = 7`) through the
    /// region's `ViewerAsset` capability
    /// (`?notecard_id=<assetId>`) and extracts its UTF-8 body
    /// text via NotecardParser — the trunk's `fetchNotecardText`
    /// (ViewerSession.kt), spelled shell-side because the base
    /// has no fetchNotecardText (BF-83-4). Uses the dedicated
    /// ephemeral `notecardSession` (`urlCache == nil`,
    /// `httpCookieStorage == nil`, `.reloadIgnoringLocalCacheData`)
    /// so bearer capability URLs and private notecard bodies are
    /// never persisted to disk. The URLSession request is foreground
    /// only (no background session), matching the base Apple
    /// HTTP actual's foreground-only rule.
    func fetchNotecardText(assetId: UUID, completion: @escaping (String?, Error?) -> Void) {
        guard let session else {
            completion(nil, InventoryBridgeError.noSession)
            return
        }
        guard let cap = (session.capabilities.value_ as? [String: String])?["ViewerAsset"],
              !cap.isEmpty else {
            completion(nil, InventoryBridgeError.noViewerAssetCap)
            return
        }
        let separator = cap.contains("?") ? "&" : "?"
        guard let url = URL(string: "\(cap)\(separator)notecard_id=\(assetId.uuidString)") else {
            completion(nil, InventoryBridgeError.badCapUrl)
            return
        }
        let request = NotecardFetchSession.makeRequest(url: url)
        notecardSession.dataTask(with: request) { data, response, error in
            if let error {
                completion(nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data else {
                completion(nil, InventoryBridgeError.notecardFetchFailed(
                    (response as? HTTPURLResponse)?.statusCode ?? 0))
                return
            }
            completion(NotecardParser.extractBodyText([UInt8](data)), nil)
        }.resume()
    }

    /// Queues an in-session teleport confirmation for a SLurl
    /// destination — the trunk's `host.pendingTeleportPrompt =
    /// dest` assignment from the notecard reader. The existing
    /// ConnectedView alert presents it; confirm / dismiss clear
    /// it through the methods already there.
    func queueTeleportPrompt(_ dest: SlurlDestination) {
        pendingTeleportPrompt = dest
    }

    // MARK: - SLurl deep links (mirror cycle 74)

    /// The SLurl destination the login screen should prefill from
    /// an external deep link received while disconnected, mirroring
    /// `ViewerHost.pendingLoginDestination`. Consumed by LoginView
    /// (which applies the grid key + start location, then calls
    /// `consumePendingLoginDestination()`).
    private(set) var pendingLoginDestination: SlurlDestination?

    /// The SLurl destination awaiting in-session teleport
    /// confirmation, mirroring `ViewerHost.pendingTeleportPrompt`.
    /// The ConnectedView alert presents it; confirm / dismiss
    /// clear it through the methods below.
    private(set) var pendingTeleportPrompt: SlurlDestination?

    /// Handles an external SLurl deep link (`secondlife://`,
    /// `sl://`, `hop://`, `maps.secondlife.com/secondlife/`),
    /// mirroring `ViewerHost.handleExternalSlurl`
    /// (ViewerHost.kt:266-285, Linkpoint-Android 9fc18230).
    /// Prefills the login start location when disconnected, or
    /// queues a confirmation dialog before an in-session
    /// teleport when connected. Returns false when the URL is not
    /// a SLurl at all — the caller (`.onOpenURL`) then ignores it.
    func handleExternalSlurl(_ rawUri: String) -> Bool {
        guard let dest = SlurlParser.parseUrl(rawUri) else { return false }
        AutoBugReporter.shared.recordBreadcrumb(
            category: "slurl",
            message: "External SLurl received: \(dest.toDisplayLabel())"
        )
        switch state {
        case .idle, .failed, .needsMfa:
            if let key = SlurlParser.matchKnownGridKey(dest.gridHost) {
                UserDefaults.standard.set(key, forKey: Prefs.gridKey)
            }
            UserDefaults.standard.set(dest.toStartLocationUri(), forKey: Prefs.startLocation)
            startLocation = dest.toStartLocationUri()
            pendingLoginDestination = dest
            return true
        case .working, .connected:
            pendingTeleportPrompt = dest
            return true
        }
    }

    /// Clears the pending login destination after LoginView has
    /// applied it, mirroring `ViewerHost.consumePendingLoginDestination`.
    func consumePendingLoginDestination() {
        pendingLoginDestination = nil
    }

    /// Dismisses the pending in-session teleport prompt without
    /// teleporting, mirroring `ViewerHost.dismissPendingTeleport`.
    func dismissPendingTeleport() {
        pendingTeleportPrompt = nil
    }

    /// Confirms the pending in-session teleport, mirroring
    /// `ViewerHost.confirmPendingTeleport` — the prompt clears
    /// first, then the destination is driven through
    /// `teleportToSlurlDestination(_:)`.
    func confirmPendingTeleport() {
        guard let dest = pendingTeleportPrompt else { return }
        pendingTeleportPrompt = nil
        teleportToSlurlDestination(dest)
    }

    /// Updates the login `map-server-url` after sanitizing through
    /// `MapSearchTeleportPolicy.loginMapServerURL`. Clears the bounded LRU
    /// tile cache when the grid or map server URL changes.
    func configureMapServerURL(_ raw: Any?, gridKey: String) {
        mapServerURL = MapSearchTeleportPolicy.loginMapServerURL(raw)
        worldMapTileStore.setGridContext(gridKey: gridKey, rawMapServerURL: raw)
    }

    /// Set the grid-supplied `map-server-url` after sanitizing through
    /// `MapSearchTeleportPolicy.loginMapServerURL`. Never falls back to
    /// Second Life tile hosts on OpenSim or local grids.
    func setMapServerURL(_ raw: Any?) {
        mapServerURL = MapSearchTeleportPolicy.loginMapServerURL(raw)
    }

    /// Synchronizes published `canTeleportBack` and `canTeleportForward` flags
    /// from `teleportHistoryStore`.
    private func syncTeleportHistoryFlags() {
        canTeleportBack = teleportHistoryStore.canGoBack
        canTeleportForward = teleportHistoryStore.canGoForward
    }

    /// Clears teleport back/forward history (logout or grid switch).
    func clearTeleportHistory() {
        teleportHistoryStore.clear()
        syncTeleportHistoryFlags()
    }

    /// Builds `AppContentShellInputs` bound to `teleportHistoryStore`.
    func makeShellInputs(
        title: String,
        subtitle: String,
        balance: String,
        savedAccountCount: Int = 0,
        accountLabel: String = "Resident",
        gridLabel: String = "—"
    ) -> AppContentShellInputs {
        let base = AppContentShellInputs(
            title: title,
            subtitle: subtitle,
            balance: balance,
            savedAccountCount: savedAccountCount,
            accountLabel: accountLabel,
            gridLabel: gridLabel
        )
        return AppContentDispatcher.bindTeleportHistory(
            to: base,
            history: teleportHistoryStore,
            onTeleportBack: { [weak self] in self?.teleportBack() },
            onTeleportForward: { [weak self] in self?.teleportForward() }
        )
    }

    /// Direct-handle teleport (used by WorldMapView, MinimapView waypoints,
    /// GridSearchView inspectors, and teleport history).
    func teleportToRegionHandle(
        _ handle: UInt64,
        x: Float,
        y: Float,
        z: Float,
        label: String,
        regionName: String? = nil,
        recordHistory: Bool = true
    ) {
        let clampedX = min(255, max(0, x))
        let clampedY = min(255, max(0, y))
        let clampedZ = min(4096, max(0, z))
        let target = TeleportTarget.regionHandle(
            handle: handle,
            x: clampedX,
            y: clampedY,
            z: clampedZ,
            label: label
        )
        lastTeleportTarget = target

        guard isSessionConnected else {
            teleportSessionStore.failTeleportSession(reason: "Not connected to Second Life")
            teleportSession = teleportSessionStore.session
            return
        }

        let started = teleportSessionStore.startTeleportSession(destination: label, target: target)
        let attemptId = started.attemptId
        teleportSession = started

        if let handler = directHandleTeleportHandler {
            teleportSessionStore.updateTeleportProgress(
                phase: .contacting,
                stepPercent: 40,
                statusText: "Contacting \(regionName ?? label)...",
                regionName: regionName
            )
            teleportSession = teleportSessionStore.session
            handler(handle, clampedX, clampedY, clampedZ, label) { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let arrivedRegion):
                        let finalName = arrivedRegion ?? regionName ?? label
                        self.teleportSessionStore.completeTeleportSession(regionName: finalName)
                        self.teleportSession = self.teleportSessionStore.session
                        if recordHistory {
                            self.teleportHistoryStore.record(TeleportHistoryRecord(
                                regionName: finalName,
                                regionHandle: handle,
                                x: clampedX,
                                y: clampedY,
                                z: clampedZ
                            ))
                            self.syncTeleportHistoryFlags()
                        }
                        self.directorEndForTeleport()
                    case .failure(let error):
                        self.teleportSessionStore.failTeleportSession(
                            reason: error.localizedDescription,
                            attemptId: attemptId
                        )
                        self.teleportSession = self.teleportSessionStore.session
                    }
                }
            }
            return
        }

        if recordHistory {
            let entryName = regionName ?? label
            teleportHistoryStore.record(TeleportHistoryRecord(
                regionName: entryName,
                regionHandle: handle,
                x: clampedX,
                y: clampedY,
                z: clampedZ
            ))
            syncTeleportHistoryFlags()
        }
        dispatchRegionHandleTeleport(handle: handle, x: clampedX, y: clampedY, z: clampedZ, attemptId: attemptId)
    }

    /// Named-region teleport (used by SLurl Go, GridSearch sim-name fallback,
    /// and history navigation when handle is 0).
    func teleportToRegion(
        name: String,
        x: Float = 128,
        y: Float = 128,
        z: Float = 30,
        recordHistory: Bool = true
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let clampedX = min(255, max(0, x))
        let clampedY = min(255, max(0, y))
        let clampedZ = min(4096, max(0, z))
        let label = "\(trimmed) (\(Int(clampedX)), \(Int(clampedY)), \(Int(clampedZ)))"
        let target = TeleportTarget.namedRegion(regionName: trimmed, x: clampedX, y: clampedY, z: clampedZ, gridHost: nil)
        lastTeleportTarget = target

        guard isSessionConnected else {
            teleportSessionStore.failTeleportSession(reason: "Not connected to Second Life")
            teleportSession = teleportSessionStore.session
            return
        }

        let started = teleportSessionStore.startTeleportSession(destination: label, target: target)
        let attemptId = started.attemptId
        teleportSession = started

        if let handler = namedRegionTeleportHandler {
            teleportSessionStore.updateTeleportProgress(
                phase: .contacting,
                stepPercent: 40,
                statusText: "Contacting \(trimmed)...",
                regionName: trimmed
            )
            teleportSession = teleportSessionStore.session
            handler(trimmed, clampedX, clampedY, clampedZ) { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    switch result {
                    case .success(let arrivedRegion):
                        let finalName = arrivedRegion ?? trimmed
                        self.teleportSessionStore.completeTeleportSession(regionName: finalName)
                        self.teleportSession = self.teleportSessionStore.session
                        if recordHistory {
                            self.teleportHistoryStore.record(TeleportHistoryRecord(
                                regionName: finalName,
                                regionHandle: 0,
                                x: clampedX,
                                y: clampedY,
                                z: clampedZ
                            ))
                            self.syncTeleportHistoryFlags()
                        }
                        self.directorEndForTeleport()
                    case .failure(let error):
                        self.teleportSessionStore.failTeleportSession(
                            reason: error.localizedDescription,
                            attemptId: attemptId
                        )
                        self.teleportSession = self.teleportSessionStore.session
                    }
                }
            }
            return
        }

        if recordHistory {
            teleportHistoryStore.record(TeleportHistoryRecord(
                regionName: trimmed,
                regionHandle: 0,
                x: clampedX,
                y: clampedY,
                z: clampedZ
            ))
            syncTeleportHistoryFlags()
        }
        dispatchNamedRegionTeleport(regionName: trimmed, x: clampedX, y: clampedY, z: clampedZ, attemptId: attemptId)
    }

    /// Teleport to the active minimap waypoint via its region handle.
    func teleportToWaypoint() {
        guard let waypoint else { return }
        let handle = UInt64(bitPattern: waypoint.regionHandle)
        let regionName = waypoint.regionName ?? minimapSnapshot?.regionName ?? "Waypoint"
        let label = "\(regionName) (\(Int(waypoint.x.rounded())), \(Int(waypoint.y.rounded())), \(Int(waypoint.z.rounded())))"
        teleportToRegionHandle(
            handle,
            x: Float(waypoint.x),
            y: Float(waypoint.y),
            z: Float(waypoint.z),
            label: label,
            regionName: regionName
        )
    }

    /// Teleport to a SLurl / named-region destination through the core
    /// session. Dispatches via pinned `sendChatLine` commands (`gtp` for
    /// same-region coordinates, `mapto` for named regions) when available,
    /// and fails gracefully under the epoch guard if disconnected or
    /// unconsumed rather than silently stalling in `INITIATING`.
    func teleportToSlurlDestination(_ dest: SlurlDestination) {
        let target = TeleportTarget.namedRegion(
            regionName: dest.region,
            x: Float(dest.x),
            y: Float(dest.y),
            z: Float(dest.z),
            gridHost: dest.gridHost
        )
        let started = teleportSessionStore.startTeleportSession(target: target)
        teleportSession = started
        dispatchNamedRegionTeleport(
            regionName: dest.region,
            x: Float(dest.x),
            y: Float(dest.y),
            z: Float(dest.z),
            attemptId: started.attemptId
        )
        teleportHistoryStore.record(TeleportHistoryRecord(
            regionName: dest.region,
            regionHandle: 0,
            x: Float(dest.x),
            y: Float(dest.y),
            z: Float(dest.z)
        ))
        syncTeleportHistoryFlags()
    }

    /// Dispatches a `MapSearchTeleportPolicy.InspectorTeleport` from GridSearchView.
    /// Returns a user-facing failure message if the teleport cannot be started, or nil on launch.
    @discardableResult
    func teleportFromInspector(
        _ target: MapSearchTeleportPolicy.InspectorTeleport,
        fallbackName: String
    ) -> String? {
        guard isSessionConnected else {
            return MapSearchTeleportPolicy.inspectorFailureMessage(
                name: fallbackName,
                reason: "Not connected to Second Life"
            )
        }
        switch target {
        case .byHandle(let handle, let x, let y, let z, let label):
            teleportToRegionHandle(handle, x: x, y: y, z: z, label: label, regionName: fallbackName)
            return nil
        case .bySimName(let simName, let x, let y, let z):
            teleportToRegion(name: simName, x: x, y: y, z: z)
            return nil
        case .unavailable:
            return MapSearchTeleportPolicy.inspectorFailureMessage(
                name: fallbackName,
                reason: nil
            )
        }
    }

    /// Navigates backward in `teleportHistoryStore` without truncating forward history.
    func teleportBack() {
        guard let previous = teleportHistoryStore.goBack() else { return }
        syncTeleportHistoryFlags()
        if previous.regionHandle != 0 {
            teleportToRegionHandle(
                previous.regionHandle,
                x: previous.x,
                y: previous.y,
                z: previous.z,
                label: previous.displayLabel,
                regionName: previous.regionName,
                recordHistory: false
            )
        } else {
            teleportToRegion(
                name: previous.regionName,
                x: previous.x,
                y: previous.y,
                z: previous.z,
                recordHistory: false
            )
        }
    }

    /// Navigates forward in `teleportHistoryStore` without truncating history.
    func teleportForward() {
        guard let next = teleportHistoryStore.goForward() else { return }
        syncTeleportHistoryFlags()
        if next.regionHandle != 0 {
            teleportToRegionHandle(
                next.regionHandle,
                x: next.x,
                y: next.y,
                z: next.z,
                label: next.displayLabel,
                regionName: next.regionName,
                recordHistory: false
            )
        } else {
            teleportToRegion(
                name: next.regionName,
                x: next.x,
                y: next.y,
                z: next.z,
                recordHistory: false
            )
        }
    }

    /// Teleport to a direct region handle + local coordinates.
    /// Same-region handles dispatch via `gtp`; cross-region direct-handle
    /// teleports depend on an unpinned KMP signature and fail gracefully
    /// with an explicit user-facing notice rather than stalling in `INITIATING`.
    func teleportToRegionHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String) {
        let target = TeleportTarget.regionHandle(handle: handle, x: x, y: y, z: z, label: label)
        let started = teleportSessionStore.startTeleportSession(target: target)
        teleportSession = started
        dispatchRegionHandleTeleport(handle: handle, x: x, y: y, z: z, attemptId: started.attemptId)
    }

    private func dispatchNamedRegionTeleport(
        regionName: String,
        x: Float,
        y: Float,
        z: Float,
        attemptId: Int64
    ) {
        guard case .connected = state, let session else {
            teleportSessionStore.failTeleportSession(reason: "Not connected to Second Life", attemptId: attemptId)
            teleportSession = teleportSessionStore.session
            return
        }
        let currentRegion = minimapSnapshot?.regionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isSameRegion = !currentRegion.isEmpty && currentRegion.caseInsensitiveCompare(regionName) == .orderedSame
        guard cmdLinePreferences.enabled else {
            teleportSessionStore.failTeleportSession(
                reason: "Enable chat commands or use a landmark to teleport to \(regionName).",
                attemptId: attemptId
            )
            teleportSession = teleportSessionStore.session
            return
        }
        let commandLine: String
        if isSameRegion {
            let word = cmdLinePreferences.word(for: .teleportPosition)
            commandLine = "\(word) \(Int(x.rounded())) \(Int(y.rounded())) \(Int(z.rounded()))"
        } else {
            let word = cmdLinePreferences.word(for: .teleportRegion)
            commandLine = "\(word) \(regionName)"
        }
        startTeleportObservationIfNeeded()
        session.sendChatLine(text: commandLine, chatType: 1, channel: 0) { [weak self] consumed, error in
            guard let self else { return }
            Task { @MainActor in
                if let error {
                    self.teleportSessionStore.failTeleportSession(
                        reason: MapSearchTeleportPolicy.slashTeleportFailure(
                            regionName: regionName, reason: error.localizedDescription
                        ),
                        attemptId: attemptId
                    )
                    self.teleportSession = self.teleportSessionStore.session
                    self.stopTeleportObservation()
                } else if consumed?.boolValue != true {
                    self.teleportSessionStore.failTeleportSession(
                        reason: MapSearchTeleportPolicy.slashTeleportNotStarted(regionName: regionName),
                        attemptId: attemptId
                    )
                    self.teleportSession = self.teleportSessionStore.session
                    self.stopTeleportObservation()
                } else {
                    self.refreshTeleportSession()
                }
            }
        }
    }

    private func dispatchRegionHandleTeleport(
        handle: UInt64,
        x: Float,
        y: Float,
        z: Float,
        attemptId: Int64
    ) {
        guard case .connected = state else {
            teleportSessionStore.failTeleportSession(reason: "Not connected to Second Life", attemptId: attemptId)
            teleportSession = teleportSessionStore.session
            return
        }
        if let currentHandle = minimapSnapshot?.regionHandle,
           currentHandle != 0,
           UInt64(bitPattern: currentHandle) == handle,
           let regionName = minimapSnapshot?.regionName, !regionName.isEmpty {
            dispatchNamedRegionTeleport(regionName: regionName, x: x, y: y, z: z, attemptId: attemptId)
            return
        }
        // Direct-handle cross-region teleport has no pinned KMP signature yet:
        // fail gracefully with an explicit user-facing notice instead of stalling.
        teleportSessionStore.failTeleportSession(
            reason: "Direct-handle teleport is not yet exported by the core runtime. Use a region name or SLurl to teleport.",
            attemptId: attemptId
        )
        teleportSession = teleportSessionStore.session
        stopTeleportObservation()
    }

    /// Retry the current teleport (mirror cycle 15, session 236) by
    /// relaunching the stored typed `TeleportTarget` (Home, landmark UUID,
    /// SLurl, region handle, or named region) while preserving the epoch
    /// guard and synchronous disconnected failure rule.
    func retryTeleport() {
        let connected: Bool
        if case .connected = state { connected = true } else { connected = false }
        teleportSessionStore.retryTeleportTarget(isConnected: connected) { [weak self] target, attemptId in
            guard let self else { return }
            switch target {
            case .home:
                self.session?.teleportHome()
                self.startTeleportObservationIfNeeded()
            case .landmark(let id, _):
                if let landmarkId = Uuid.companion.parse(text: id), let session = self.session {
                    session.teleportToLandmark(landmarkId: landmarkId)
                    self.startTeleportObservationIfNeeded()
                } else {
                    self.teleportSessionStore.failTeleportSession(
                        reason: "Landmark UUID is invalid or unavailable.",
                        attemptId: attemptId
                    )
                }
            case .slurl(let dest):
                self.dispatchNamedRegionTeleport(
                    regionName: dest.region,
                    x: Float(dest.x),
                    y: Float(dest.y),
                    z: Float(dest.z),
                    attemptId: attemptId
                )
            case .namedRegion(let regionName, let x, let y, let z, _):
                self.dispatchNamedRegionTeleport(
                    regionName: regionName, x: x, y: y, z: z, attemptId: attemptId
                )
            case .regionHandle(let handle, let x, let y, let z, _):
                self.dispatchRegionHandleTeleport(
                    handle: handle, x: x, y: y, z: z, attemptId: attemptId
                )
            }
        }
        teleportSession = teleportSessionStore.session
    }

    // MARK: - World map tiles, blocks, and grid search

    /// Requests map blocks for `bounds`, seeding the current region immediately via
    /// `MapSearchTeleportPolicy.seedBlock`.
    func requestMapBlocks(bounds: GridBounds) {
        guard isSessionConnected else { return }
        if let snapshot = minimapSnapshot, snapshot.regionHandle != 0 {
            let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
            let key = "\(grid.x),\(grid.y)"
            let existingName = worldMapBlocks[key]?.name
            if let seeded = MapSearchTeleportPolicy.seedBlock(
                gridX: grid.x,
                gridY: grid.y,
                name: snapshot.regionName,
                access: worldMapBlocks[key]?.access,
                waterHeight: nil,
                nearbyCount: snapshot.markers.count,
                existingName: existingName
            ) {
                worldMapBlocks[key] = seeded
            }
        }
        mapBlocksRequestHandler?(bounds)
    }

    /// Merges map blocks returned from `MapBlockReply` according to
    /// `MapSearchTeleportPolicy.shouldStoreMapBlock`.
    func mergeMapBlocks(_ blocks: [MapSearchTeleportPolicy.MapBlock]) {
        for block in blocks where MapSearchTeleportPolicy.shouldStoreMapBlock(x: block.x, y: block.y) {
            worldMapBlocks["\(block.x),\(block.y)"] = block
        }
    }

    /// Asynchronously loads a grid-aware map tile image using `MapSearchTeleportPolicy.tileURL`
    /// and `WorldMapTileStore` (`MapTileLRUCache`, 64 entries). Returns nil when `map-server-url`
    /// is absent/invalid (never falling back to Second Life tile hosts).
    func loadMapTileImage(x: Int, y: Int, zoomLevel: Int = 1) async -> UIImage? {
        if let cached = worldMapTileStore.cachedTileData(x: x, y: y, zoomLevel: zoomLevel),
           let image = UIImage(data: cached) {
            return image
        }
        guard let url = worldMapTileStore.tileURL(x: x, y: y, zoomLevel: zoomLevel) else {
            return nil
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let image = UIImage(data: data) else {
                return nil
            }
            worldMapTileStore.storeTileData(data, x: x, y: y, zoomLevel: zoomLevel)
            return image
        } catch {
            return nil
        }
    }

    /// Cached terrain heightfield for the current region (populated when
    /// LayerData terrain patches arrive from base).
    private(set) var currentRegionTerrainHeights: [Float] = []

    /// Updates the current region's terrain heightfield for procedural map tile rendering.
    func updateCurrentRegionTerrain(heights: [Float]) {
        currentRegionTerrainHeights = heights
    }

    /// Renders a procedural terrain tile for the current region using
    /// `WorldMapTerrainRenderer.renderTerrainRGBA` and `MapSearchTeleportPolicy.terrainBandColor`.
    func renderCurrentRegionTerrainTile(tileSize: Int = 64) -> UIImage? {
        guard !currentRegionTerrainHeights.isEmpty else { return nil }
        let side = Int(Double(currentRegionTerrainHeights.count).squareRoot())
        guard side > 0 && side * side <= currentRegionTerrainHeights.count else { return nil }
        let waterHeight = Float(waterFogSettings.waterHeight)
        let rgba = WorldMapTerrainRenderer.renderTerrainRGBA(
            heights: currentRegionTerrainHeights,
            gridWidth: side,
            gridHeight: side,
            waterHeight: waterHeight,
            tileSize: tileSize
        )
        return imageFromRGBA(rgba, width: tileSize, height: tileSize)
    }

    private func imageFromRGBA(_ rgba: [UInt8], width: Int, height: Int) -> UIImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let bytesPerRow = width * 4
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    /// Executes a Grid Search query across Places, People, Events, or Groups.
    /// Uses `directorySearchHandler` when base directory codecs are wired; otherwise
    /// searches known session regions, nearby residents/friends, and group memberships.
    func performGridSearch(tab: GridSearchTab, query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let handler = directorySearchHandler {
            gridSearchLoading = true
            gridSearchStatusMessage = nil
            handler(tab, trimmed) { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    self.gridSearchLoading = false
                    switch result {
                    case .success(let page):
                        self.gridSearchResults = page
                        self.gridSearchStatusMessage = page.statusNote
                    case .failure(let error):
                        self.gridSearchResults = .empty
                        self.gridSearchStatusMessage = error.localizedDescription
                    }
                }
            }
            return
        }

        // Session-backed local matches while base directory codecs are pending.
        let lower = trimmed.lowercased()
        let places: [GridSearchPlaceResult] = worldMapBlocks.values
            .filter { block in
                MapSearchTeleportPolicy.isBlockOnline(block)
                    && (lower.isEmpty || block.name.lowercased().contains(lower))
            }
            .sorted { $0.name < $1.name }
            .map { block in
                let flags: Int64 = block.access == 42 ? 0x02 : (block.access == 21 ? 0x01 : 0)
                return GridSearchPlaceResult(
                    id: "\(block.x),\(block.y)",
                    name: block.name,
                    description: "Online region (\(MapSearchTeleportPolicy.ratingName(access: block.access)))",
                    simName: block.name,
                    globalX: Double(block.x * 256 + 128),
                    globalY: Double(block.y * 256 + 128),
                    globalZ: 30,
                    flags: flags
                )
            }

        let people: [GridSearchPersonResult] = (minimapSnapshot?.markers ?? [])
            .filter { marker in
                (marker.kind == .friend || marker.kind == .other || marker.kind == .party)
                    && (lower.isEmpty || (marker.name ?? "").lowercased().contains(lower))
            }
            .map { marker in
                GridSearchPersonResult(
                    id: marker.id,
                    displayName: marker.name ?? "Unknown Resident",
                    isOnline: true,
                    isFriend: marker.kind == .friend
                )
            }

        let groups: [GridSearchGroupResult] = groupMemberships
            .filter { lower.isEmpty || $0.name.lowercased().contains(lower) }
            .map { membership in
                GridSearchGroupResult(
                    id: membership.id,
                    name: membership.name,
                    charter: "",
                    memberCount: 1,
                    openEnrollment: true,
                    membershipFee: 0,
                    isMember: true
                )
            }

        gridSearchLoading = false
        gridSearchResults = GridSearchResultsPage(
            places: places,
            people: people,
            events: [],
            groups: groups,
            statusNote: "Showing active session results — full grid directory queries activate when base directory codecs connect."
        )
        gridSearchStatusMessage = gridSearchResults.statusNote
    }

    /// Requests to join a group from the Grid Search group inspector.
    func joinDirectoryGroup(
        groupId: UUID,
        name: String,
        completion: @escaping (Bool, String?) -> Void
    ) {
        guard isSessionConnected else {
            completion(false, "Not connected to Second Life")
            return
        }
        if let handler = joinGroupHandler {
            handler(groupId) { result in
                Task { @MainActor in
                    switch result {
                    case .success(let joined):
                        completion(joined, joined ? "Joined \(name)" : "Could not join group")
                    case .failure(let error):
                        completion(false, error.localizedDescription)
                    }
                }
            }
            return
        }
        completion(false, "Could not join group — JoinGroup protocol codec is pending base wiring.")
    }
    /// Clear the shell-side teleport session mirror and the core
    /// session (teardown). The core's `cancelTeleportSession()`
    /// nulls its session and resets its retry bookkeeping
    /// (`teleportAskedAt` / `lastTeleportRequest` /
    /// `awaitingRetryStart`); it does NOT abort the grid-side
    /// teleport — no abort verb is pinned in the base, so an
    /// in-flight request runs to completion/failure on the grid and
    /// the session state then reflects it through the observed flow.
    /// TODO(first-Xcode-build): pin the `cancelTeleportSession`
    /// call shape against the built framework's generated header.
    func cancelTeleportSession() {
        stopTeleportObservation()
        session?.cancelTeleportSession()
        teleportSessionStore.cancelTeleportSession()
        teleportSession = nil
    }

    private func startTeleportObservationIfNeeded() {
        guard isForegroundActive, teleportObservationTask == nil else { return }
        teleportObservationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, let self, self.isForegroundActive else { break }
                self.refreshTeleportSession()
                if let current = self.teleportSession, current.phase.isTerminal {
                    break
                }
                if self.teleportSession == nil {
                    break
                }
            }
            self?.teleportObservationTask = nil
        }
    }

    private func stopTeleportObservation() {
        teleportObservationTask?.cancel()
        teleportObservationTask = nil
    }

    func refreshTeleportSession() {
        guard let session else {
            if !TeleportSessionStore.shouldPreserveWhenCoreIsNil(teleportSession) {
                teleportSessionStore.clearSession()
                teleportSession = nil
            }
            stopTeleportObservation()
            return
        }
        guard let core = session.teleportSession.value_ as? linkpoint_base.TeleportSessionState else {
            if TeleportSessionStore.shouldPreserveWhenCoreIsNil(teleportSession) || teleportSession?.phase == .failed {
                return
            }
            teleportSessionStore.clearSession()
            teleportSession = nil
            stopTeleportObservation()
            return
        }
        let previousPhase = teleportSession?.phase
        let preservedTarget = teleportSession?.target ?? teleportSessionStore.session?.target
        let mapped = teleportSessionState(from: core, target: preservedTarget)
        teleportSession = teleportSessionStore.syncFromCore(mapped)
        // U-66 (D66.1): a completed teleport ends Director playback
        // (the camera returns to its pre-play view) — the track
        // never follows the avatar across regions.
        if teleportSession?.phase == .completed && previousPhase != .completed {
            directorEndForTeleport()
        }
        if let phase = teleportSession?.phase, phase.isTerminal {
            stopTeleportObservation()
        }
    }

    /// The shell mirror of a core `TeleportSessionState`. Fields map
    /// one-to-one; millis become `Date(timeIntervalSince1970:
    /// millis / 1000)`. The core state carries no `attemptId` (the
    /// s236 epoch guard is not in the core yet), so the mirror is
    /// stamped 0 — unstamped legacy, never a fabricated id. The
    /// shell-side typed `target` is carried forward so retries keep
    /// landmark UUIDs and SLurl coordinates. An unrecognised core
    /// phase is a compile-time exhaustive-switch failure, not a
    /// runtime guess: no phase is ever fabricated from an unknown
    /// value.
    private func teleportSessionState(
        from core: linkpoint_base.TeleportSessionState,
        target: TeleportTarget? = nil
    ) -> TeleportSessionState {
        TeleportSessionState(
            active: core.active,
            destination: core.destination,
            target: target,
            regionName: core.regionName,
            phase: teleportPhaseValue(from: core.phase),
            stepPercent: Int(core.stepPercent),
            statusText: core.statusText,
            error: core.error,
            startedAt: Date(timeIntervalSince1970: TimeInterval(core.startedAt) / 1000),
            completedAt: core.completedAt.map { Date(timeIntervalSince1970: TimeInterval(truncating: $0) / 1000) },
            attemptId: 0
        )
    }

    /// Map the core's `TeleportPhase` to the Swift mirror. Covers
    /// the seven trunk cases (Models.kt:105-113). Swift cannot prove
    /// a Kotlin enum switch exhaustive, so a default arm is required;
    /// a future eighth case degrades to `.failed` rather than being
    /// silently mapped to a wrong in-progress phase.
    private func teleportPhaseValue(from phase: linkpoint_base.TeleportPhase) -> TeleportPhase {
        switch phase {
        case .initiating: return .initiating
        case .contacting: return .contacting
        case .preparing: return .preparing
        case .arriving: return .arriving
        case .completed: return .completed
        case .failed: return .failed
        case .cancelled: return .cancelled
        default: return .failed
        }
    }

    // MARK: - Camera presets + LEAP read-out (U-61)

    /// Push the current camera preset settings into the core.
    /// Called once per successful login (see `finishLogin`) and on
    /// every preset edit while connected. No-op while disconnected
    /// — the stored file is re-applied at the next login.
    func applyCameraPresetSettings() {
        session?.updateCameraPresetSettings(settings: cameraSettingsToBase(cameraPresetSettings))
    }

    /// Persist the current camera preset settings to the account's
    /// file. When a session is live the text comes from the core's
    /// own `cameraPresetSettingsText()` — the core owns the format,
    /// so its serialization is authoritative; offline, the Swift
    /// mirror's `serialize()` writes the same bytes (verified by
    /// the round-trip vectors in docs/CAMERA-PRESETS-IOS.md).
    private func persistCameraPresetFile() {
        guard let account = cameraAccount else { return }
        let text = session?.cameraPresetSettingsText() ?? cameraPresetSettings.serialize()
        _ = CameraPresetStore.save(text, gridKey: account.gridKey, name: account.name)
    }

    /// Apply the preset named `name`: the core resolves it against
    /// the session's tracked avatar position and body yaw, installs
    /// the resulting state, and makes it the active preset. Returns
    /// false (and leaves the camera alone) when no preset of that
    /// name exists. No-op while disconnected.
    @discardableResult
    func applyCameraPreset(_ name: String) -> Bool {
        guard let session else { return false }
        guard session.applyCameraPreset(name: name) else { return false }
        guard let presetSettings = session.cameraPresetSettings.value_ as? linkpoint_base.CameraPresetSettings else { return false }
        cameraPresetSettings = cameraPresetSettingsValue(from: presetSettings)
        persistCameraPresetFile()
        refreshCameraState()
        return true
    }

    /// Save a custom preset (replaces a custom of the same name, or
    /// a built-in by name — the official Save floater permits
    /// replacing a default; `resetCameraPresets` restores it).
    /// Returns false when the name is blank. No-op while
    /// disconnected — the mirror is updated only when the core
    /// accepts the save.
    @discardableResult
    func saveCameraPreset(_ preset: CameraPresetValue) -> Bool {
        guard let session else { return false }
        guard session.saveCameraPreset(preset: cameraPresetToBase(preset)) else { return false }
        cameraPresetSettings = cameraPresetSettings.withCustom(preset)
        persistCameraPresetFile()
        return true
    }

    /// Save a preset and apply it in one step — the floater's
    /// "Save & Apply" path, so slider edits reach the live camera
    /// through save + apply (the shell never resolves a preset
    /// itself: the core resolves against the tracked avatar
    /// position). Returns false when the save fails (nothing is
    /// applied) or the apply fails after a successful save (the
    /// saved values stand; the view reports the failure). No-op
    /// while disconnected.
    @discardableResult
    func saveAndApplyCameraPreset(_ preset: CameraPresetValue) -> Bool {
        guard saveCameraPreset(preset) else { return false }
        return applyCameraPreset(preset.name)
    }

    /// Delete a custom preset by name. Built-ins cannot be deleted
    /// — returns false (plus the view's own message); use
    /// `resetCameraPresets` to restore a replaced default. Returns
    /// false when no custom of that name exists. No-op while
    /// disconnected.
    @discardableResult
    func deleteCameraPreset(_ name: String) -> Bool {
        guard let session else { return false }
        guard session.deleteCameraPreset(name: name) else { return false }
        cameraPresetSettings = cameraPresetSettings.withoutCustom(name)
        if cameraPresetSettings.activeName == name {
            cameraPresetSettings = CameraPresetSettingsValue(
                activeName: CameraPresetValue.defaultActiveName,
                customs: cameraPresetSettings.customs
            )
        }
        persistCameraPresetFile()
        return true
    }

    /// Restore the defaults: Rear View active, no customs; the core
    /// re-resolves the camera at the avatar. No-op while
    /// disconnected.
    func resetCameraPresets() {
        guard let session else { return }
        session.resetCameraPresets()
        cameraPresetSettings = .default
        persistCameraPresetFile()
        refreshCameraState()
    }

    /// Re-read the core's live camera state into the published
    /// mirror + the LEAP read-out. The camera view calls this on
    /// appear and on Refresh — a live StateFlow collector is the
    /// follow-up (same standing item as the voice gate's
    /// `refreshVoiceAvailability`). Disconnected, both published
    /// values clear to nil.
    /// TODO(first-Xcode-build): pin `cameraState` (StateFlow) and
    /// its `.value` read, the `CameraState` / `Vec3` / `Quat` /
    /// `CameraMode` property spellings, and the `CameraMode` enum
    /// cases (`thirdPerson` / `mouselook` / `flycam` / `orbit`)
    /// against the built framework's generated header.
    func refreshCameraState() {
        guard let session else {
            if cameraState != nil { cameraState = nil }
            if leapCameraReply != nil { leapCameraReply = nil }
            return
        }
        guard let coreState = session.cameraState.value_ as? linkpoint_base.CameraState else { return }
        let state = cameraStateValue(from: coreState)
        if cameraState != state {
            cameraState = state
        }
        let reply = LeapCameraReply.getCameraReply(state: state)
        if leapCameraReply != reply {
            leapCameraReply = reply
        }
    }

    /// Drive the live camera to an explicit state (U-61, D61.3):
    /// the shell owns the live camera for mouselook / flycam /
    /// orbit / focus changes — the core holds the state of record
    /// for LEAP + consumers. The camera floater drives through
    /// `saveAndApplyCameraPreset` (save + apply); the preset picker
    /// drives through `applyCameraPreset` instead. No-op while
    /// disconnected.
    func driveCamera(to state: CameraStateValue) {
        guard let session else { return }
        session.updateCameraState(state: cameraStateToBase(state))
        refreshCameraState()
    }

    // MARK: - Camera core-type conversions (U-61)

    /// The core `CameraPreset` for a Swift mirror value. The base
    /// data-class constructor takes every parameter explicitly
    /// (Kotlin default arguments do not cross into Swift).
    /// TODO(first-Xcode-build): pin the `CameraPreset` /
    /// `CameraOffset` constructor spellings against the built
    /// framework's generated header.
    private func cameraPresetToBase(_ preset: CameraPresetValue) -> linkpoint_base.CameraPreset {
        linkpoint_base.CameraPreset(
            name: preset.name,
            cameraOffset: linkpoint_base.CameraOffset(
                x: preset.cameraOffset.x, y: preset.cameraOffset.y, z: preset.cameraOffset.z
            ),
            focusOffset: linkpoint_base.CameraOffset(
                x: preset.focusOffset.x, y: preset.focusOffset.y, z: preset.focusOffset.z
            ),
            fovRadians: preset.fovRadians,
            offsetScale: preset.offsetScale,
            zoomFraction: preset.zoomFraction
        )
    }

    /// The core `CameraPresetSettings` for a Swift mirror value.
    private func cameraSettingsToBase(_ settings: CameraPresetSettingsValue) -> linkpoint_base.CameraPresetSettings {
        linkpoint_base.CameraPresetSettings(
            activeName: settings.activeName,
            customs: settings.customs.map { cameraPresetToBase($0) }
        )
    }

    /// The core `CameraState` for a Swift mirror value.
    private func cameraStateToBase(_ state: CameraStateValue) -> linkpoint_base.CameraState {
        linkpoint_base.CameraState(
            position: linkpoint_base.Vec3(x: state.position.x, y: state.position.y, z: state.position.z),
            rotation: linkpoint_base.Quat(x: state.rotation.x, y: state.rotation.y, z: state.rotation.z, w: state.rotation.w),
            focus: linkpoint_base.Vec3(x: state.focus.x, y: state.focus.y, z: state.focus.z),
            fovRadians: state.fovRadians,
            mode: cameraModeToBase(state.mode)
        )
    }

    /// The core `CameraMode` for a Swift mirror mode. KMP enums
    /// export with lowerCamelCase cases (see the macro outcome
    /// switch in `summarizeRun`); the case spellings are a
    /// TODO(first-Xcode-build) pin.
    private func cameraModeToBase(_ mode: CameraModeValue) -> linkpoint_base.CameraMode {
        switch mode {
        case .thirdPerson: return .thirdperson
        case .mouselook: return .mouselook
        case .flycam: return .flycam
        case .orbit: return .orbit
        }
    }

    /// The Swift mirror of a core `CameraMode`.
    private func cameraModeValue(from mode: linkpoint_base.CameraMode) -> CameraModeValue {
        switch mode {
        case .thirdperson: return .thirdPerson
        case .mouselook: return .mouselook
        case .flycam: return .flycam
        case .orbit: return .orbit
        default: return .thirdPerson
        }
    }

    /// The Swift mirror of a core `CameraPreset`.
    private func cameraPresetValue(from preset: linkpoint_base.CameraPreset) -> CameraPresetValue {
        CameraPresetValue(
            name: preset.name,
            cameraOffset: CameraVec3(x: preset.cameraOffset.x, y: preset.cameraOffset.y, z: preset.cameraOffset.z),
            focusOffset: CameraVec3(x: preset.focusOffset.x, y: preset.focusOffset.y, z: preset.focusOffset.z),
            fovRadians: preset.fovRadians,
            offsetScale: preset.offsetScale,
            zoomFraction: preset.zoomFraction
        )
    }

    /// The Swift mirror of a core `CameraPresetSettings`.
    private func cameraPresetSettingsValue(from settings: linkpoint_base.CameraPresetSettings) -> CameraPresetSettingsValue {
        CameraPresetSettingsValue(
            activeName: settings.activeName,
            customs: settings.customs.map { cameraPresetValue(from: $0) }
        )
    }

    /// The Swift mirror of a core `CameraState`.
    private func cameraStateValue(from state: linkpoint_base.CameraState) -> CameraStateValue {
        CameraStateValue(
            position: CameraVec3(x: state.position.x, y: state.position.y, z: state.position.z),
            rotation: CameraQuat(x: state.rotation.x, y: state.rotation.y, z: state.rotation.z, w: state.rotation.w),
            focus: CameraVec3(x: state.focus.x, y: state.focus.y, z: state.focus.z),
            fovRadians: state.fovRadians,
            mode: cameraModeValue(from: state.mode)
        )
    }

    // MARK: - Director (U-66, mirror cycle 33)

    /// The Director track model, sampler, player and persistence
    /// are the Swift mirrors in Director.swift /
    /// DirectorSampler.swift / DirectorPlayback.swift /
    /// DirectorPersistence.swift; the files are DirectorStore.swift.
    /// The bridge owns the account binding, the published track +
    /// playback state, the undo stacks, and the drive of the live
    /// camera through `driveCamera(to:)` — the player never calls
    /// the core machine (no `lp_director_*` C-ABI verbs exist yet,
    /// D66.19 proposed-only). When they land, this section swaps
    /// the Swift player for the core machine and the mirrors stay
    /// as the offline editor.
    ///
    /// Edits are in-memory until Save (the camera-preset draft
    /// pattern): the file is written only by `directorSaveTrack`,
    /// and only when the track validates. A corrupt file loads as
    /// nil and is left untouched — the in-memory track stands.

    /// Re-reads the account's saved track names for the sheet.
    private func directorRefreshTrackNames() {
        guard let account = directorAccount else {
            directorTrackNames = []
            return
        }
        directorTrackNames = DirectorStore.trackNames(gridKey: account.gridKey, name: account.name)
    }

    /// Loads the saved track `named` from the account's file.
    /// Returns false (and leaves the current track alone) when
    /// there is no file or the record is malformed.
    @discardableResult
    func directorLoadTrack(named name: String) -> Bool {
        guard let account = directorAccount,
              let loaded = DirectorStore.load(trackName: name, gridKey: account.gridKey, name: account.name) else {
            directorValidationErrors = ["Could not load track \"\(name)\" — the file is missing or not a Director track."]
            return false
        }
        directorReplaceTrack(loaded)
        return true
    }

    /// Starts a new empty track of `name` (the file appears on
    /// Save). Returns false when the name is blank.
    @discardableResult
    func directorNewTrack(name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        directorReplaceTrack(DirectorTrackValue(name: trimmed))
        return true
    }

    /// Saves the current track to the account's file. Returns
    /// false (and writes nothing) when there is no track, the
    /// track is invalid, or the write failed — the errors are
    /// published for the sheet instead of pretending the save
    /// landed.
    @discardableResult
    func directorSaveTrack() -> Bool {
        guard let track = directorTrack else { return false }
        let errors = track.validate()
        directorValidationErrors = errors
        guard errors.isEmpty else { return false }
        guard let account = directorAccount else { return false }
        guard DirectorStore.save(track, gridKey: account.gridKey, name: account.name) else { return false }
        directorRefreshTrackNames()
        return true
    }

    /// Deletes the saved track `named`. When it is the current
    /// track, the in-memory track clears too (the player resets).
    /// Returns false when there was no file or the delete failed.
    @discardableResult
    func directorDeleteTrack(named name: String) -> Bool {
        guard let account = directorAccount else { return false }
        guard DirectorStore.delete(trackName: name, gridKey: account.gridKey, name: account.name) else { return false }
        if directorTrack?.name == name {
            directorPlayer.reset()
            directorTrack = nil
            directorPlaybackState = .idle
            directorPlayheadSeconds = 0.0
            directorValidationErrors = []
        }
        directorRefreshTrackNames()
        return true
    }

    /// Captures the live camera — position, full rotation with
    /// roll, view angle — as a keyframe at the playhead time
    /// (D66.24: the keyframe's own time IS the playhead capture).
    /// Returns false (and captures nothing) when there is no track
    /// or no live camera. No-op while disconnected.
    @discardableResult
    func directorCaptureKeyframe() -> Bool {
        guard directorTrack != nil, let camera = cameraState else { return false }
        let kf = DirectorKeyframeValue.fromCameraState(camera, timeSeconds: directorPlayheadSeconds)
        directorEdit { $0.addKeyframe(kf) }
        return true
    }

    /// Starts playback of the current track from the live camera
    /// (the pre-play view, restored on any end). Returns false
    /// (and does not start) when there is no track, no live camera,
    /// or the RLVa gate / validation refuses — the denial is
    /// published for the sheet's banner.
    @discardableResult
    func directorPlay(loop: Bool) -> Bool {
        guard let track = directorTrack, let camera = cameraState else { return false }
        if directorPlayer.track != track {
            _ = directorPlayer.setTrack(track)
        }
        guard directorPlayer.play(view: camera, loop: loop) else {
            directorDenial = directorPlayer.lastDenial
                ?? "The track could not be played (empty, unnamed or invalid)."
            directorPublishPlayback()
            return false
        }
        directorDenial = nil
        directorPublishPlayback()
        return true
    }

    /// Ends playback and returns the camera to its pre-play view.
    /// Also ends an active recording (the frame index goes dead
    /// with playback).
    func directorStop() {
        guard directorPlayer.isActive else { return }
        if let ret = directorPlayer.stop() {
            driveCamera(to: ret)
        }
        directorIsRecording = false
        directorPublishPlayback()
    }

    /// Ends playback for a teleport / region crossing (D66.1):
    /// same as `directorStop`. Called from
    /// `refreshTeleportSession` on a completed teleport; the
    /// region-crossing call site is the follow-up (no single hook
    /// exists in the bridge yet).
    func directorEndForTeleport() {
        directorStop()
    }

    /// Resumes from a stop-keyframe hold. Returns false when not
    /// holding or the gate refuses.
    @discardableResult
    func directorResume() -> Bool {
        guard directorPlayer.resume() else {
            if let denial = directorPlayer.lastDenial {
                directorDenial = denial
            }
            directorPublishPlayback()
            return false
        }
        directorPublishPlayback()
        return true
    }

    /// Moves the playhead to `timeSeconds` (GO TO / hold-playhead /
    /// GO TO START). RLVa-gated ("director-scrub"), clamped to [0,
    /// totalDuration]. While idle it publishes the scrubbed view at
    /// once; while playing it continues from there.
    func directorScrub(to timeSeconds: Double) {
        guard let camera = cameraState ?? directorFallbackCamera() else { return }
        guard let view = directorPlayer.scrubTo(timeSeconds, currentCamera: camera) else {
            if let denial = directorPlayer.lastDenial {
                directorDenial = denial
            }
            return
        }
        driveCamera(to: view)
        directorPublishPlayback()
    }

    /// Goes to the start of the track (time 0).
    func directorGoToStart() {
        directorScrub(to: 0.0)
    }

    /// Advances playback one tick (~33 ms, called by the sheet's
    /// timer while playback is active). Publishes the returned
    /// state through `driveCamera(to:)`; when playback ends the
    /// pre-play view is restored and an active recording stops.
    /// No-op while idle or with no live camera (a disconnect ends
    /// playback — the player resets on logout).
    func directorTick() {
        guard directorPlayer.isActive else { return }
        guard let camera = cameraState else {
            directorStop()
            return
        }
        if let view = directorPlayer.tick(currentCamera: camera) {
            driveCamera(to: view)
        }
        if !directorPlayer.isActive && directorIsRecording {
            directorIsRecording = false
        }
        directorPublishPlayback()
    }

    /// Clears the RLVa denial banner.
    func directorClearDenial() {
        directorDenial = nil
    }

    /// Starts / stops the recorder seam. Recording needs playback
    /// (the frame index is dead while idle) — turning it on while
    /// idle is a no-op the sheet's button already prevents.
    func directorSetRecording(_ recording: Bool) {
        guard recording == false || directorPlayer.isActive else { return }
        directorIsRecording = recording
    }

    /// Sets the recorder seam's frames per second (24 / 30 / 60).
    /// Any other value is ignored — the seam only knows those three.
    func directorSetRecordFps(_ fps: Int) {
        guard fps == 24 || fps == 30 || fps == 60 else { return }
        directorRecordFps = fps
    }

    /// The recorder seam's live frame index at `fps` (-1 when not
    /// playing). The film keeps real time — a late frame is
    /// repeated, never skipped.
    func directorFrameIndex() -> Int64 {
        directorPlayer.frameIndexAt(nowMs: SystemDirectorClock().nowMs(), fps: directorRecordFps)
    }

    /// Undoes the last track edit (100 steps). Returns false when
    /// the stack is empty.
    @discardableResult
    func directorUndo() -> Bool {
        guard let current = directorTrack, let prev = directorUndoStack.popLast() else { return false }
        directorRedoStack.append(current)
        if directorRedoStack.count > 100 { directorRedoStack.removeFirst() }
        directorApplyRestoredTrack(prev)
        return true
    }

    /// Redoes the last undone track edit. Returns false when the
    /// stack is empty.
    @discardableResult
    func directorRedo() -> Bool {
        guard let current = directorTrack, let next = directorRedoStack.popLast() else { return false }
        directorUndoStack.append(current)
        if directorUndoStack.count > 100 { directorUndoStack.removeFirst() }
        directorApplyRestoredTrack(next)
        return true
    }

    // MARK: - Director track edits (in-memory until Save)

    /// Moves keyframe `id` to `seconds` (D66.20 — the keyframe
    /// moves only; the two adjacent durations adjust; later
    /// keyframes do NOT move).
    func directorMoveKeyframe(id: String, to seconds: Double) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            return track.withKeyframeTime(idx, seconds: seconds)
        }
    }

    /// Sets segment `index`'s duration (later keyframes move with
    /// it — the only edit that moves the tail).
    func directorSetSegmentDuration(index: Int, seconds: Double) {
        directorEdit { $0.withSegmentDuration(index, seconds: seconds) }
    }

    /// Sets keyframe `id`'s stop hold.
    func directorSetKeyframeStop(id: String, stop: Bool) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.stop = stop
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    /// Sets keyframe `id`'s view angle in degrees (30–120).
    func directorSetKeyframeFov(id: String, degrees: Double) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.fovRadians = Float(degrees * Double.pi / 180.0)
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    /// Clears keyframe `id`'s lock target. (Setting a lock needs
    /// the in-world picking surface — follow-up.)
    func directorClearKeyframeLock(id: String) {
        directorEdit { track in
            guard let idx = track.keyframes.firstIndex(where: { $0.id == id }) else { return track }
            var kfs = track.keyframes
            var kf = kfs[idx]
            kf.lock = nil
            kfs[idx] = kf
            var out = track
            out.keyframes = kfs
            return out
        }
    }

    /// Deletes keyframe `id`.
    func directorDeleteKeyframe(id: String) {
        directorEdit { $0.withoutKeyframe(id: id) }
    }

    /// Sets the track's interpolation curve.
    func directorSetCurve(_ curve: DirectorCurveValue) {
        directorEdit { track in
            var out = track
            out.curve = curve
            return out
        }
    }

    /// Sets the track's picture format.
    func directorSetFormat(_ format: DirectorFormatValue) {
        directorEdit { track in
            var out = track
            out.format = format
            return out
        }
    }

    /// Sets even speed (rewrites every segment duration; turning
    /// it off leaves the durations as they are).
    func directorSetEvenSpeed(_ enabled: Bool) {
        directorEdit { $0.withEvenSpeed(enabled) }
    }

    /// Sets ease-the-time on the first/last segment.
    func directorSetSmoothStartEnd(_ enabled: Bool) {
        directorEdit { track in
            var out = track
            out.smoothStartEnd = enabled
            return out
        }
    }

    /// Stretches the total duration (every segment alike, D66.23 —
    /// the times move with the durations).
    func directorSetTotalDuration(_ seconds: Double) {
        directorEdit { $0.withTotalDuration(seconds) }
    }

    /// Sets the lens focus distance in metres (nil = follow the
    /// lock target, D66.13).
    func directorSetFocusDistance(_ metres: Float?) {
        directorEdit { track in
            var out = track
            out.lens.focusDistance = metres
            return out
        }
    }

    /// Sets the isolation key color (green first, `#00FF00`).
    func directorSetKeyColor(_ color: String) {
        directorEdit { track in
            var out = track
            out.isolation.keyColor = color
            return out
        }
    }

    // MARK: - Director internals

    /// The camera the player scrubs from when no live camera state
    /// has arrived yet: the viewer default (Rear View at the
    /// origin), never an invented position. Nil while logged out
    /// (scrub needs a session either way).
    private func directorFallbackCamera() -> CameraStateValue? {
        guard session != nil else { return nil }
        return CameraPresetSettingsValue.defaultState
    }

    /// Publishes the player's state + playhead for the sheet.
    private func directorPublishPlayback() {
        let nextState = directorPlayer.state
        if directorPlaybackState != nextState {
            directorPlaybackState = nextState
        }
        let nextPlayhead = directorPlayer.trackTimeSeconds
        if directorPlayheadSeconds != nextPlayhead {
            directorPlayheadSeconds = nextPlayhead
        }
    }

    /// Replaces the current track wholesale (load / new): the old
    /// track goes on the undo stack, the redo stack clears, the
    /// player takes the new track (stopping playback first,
    /// D66.22), and the playhead resets.
    private func directorReplaceTrack(_ track: DirectorTrackValue) {
        if let current = directorTrack {
            directorUndoStack.append(current)
            if directorUndoStack.count > 100 { directorUndoStack.removeFirst() }
        }
        directorRedoStack = []
        directorTrack = track
        directorValidationErrors = track.validate()
        if let ret = directorPlayer.setTrack(track) {
            driveCamera(to: ret)
        }
        directorPlaybackState = directorPlayer.state
        directorPlayheadSeconds = directorPlayer.trackTimeSeconds
        directorPublishUndoState()
    }

    /// Applies one bounded edit: the pre-edit track goes on the
    /// undo stack (100 steps), the redo stack clears, the player
    /// takes the edited track (stopping playback first, D66.22),
    /// and the validation errors re-publish live.
    private func directorEdit(_ transform: (DirectorTrackValue) -> DirectorTrackValue) {
        guard let track = directorTrack else { return }
        let next = transform(track)
        guard next != track else { return }
        directorUndoStack.append(track)
        if directorUndoStack.count > 100 { directorUndoStack.removeFirst() }
        directorRedoStack = []
        directorTrack = next
        directorValidationErrors = next.validate()
        if let ret = directorPlayer.setTrack(next) {
            driveCamera(to: ret)
        }
        directorPlaybackState = directorPlayer.state
        directorPlayheadSeconds = directorPlayer.trackTimeSeconds
        directorPublishUndoState()
    }

    /// Applies an undo / redo restoration: the player takes the
    /// restored track (stopping playback first, D66.22).
    private func directorApplyRestoredTrack(_ track: DirectorTrackValue) {
        directorTrack = track
        directorValidationErrors = track.validate()
        if let ret = directorPlayer.setTrack(track) {
            driveCamera(to: ret)
        }
        directorPlaybackState = directorPlayer.state
        directorPlayheadSeconds = directorPlayer.trackTimeSeconds
        directorPublishUndoState()
    }

    private func directorPublishUndoState() {
        directorCanUndo = !directorUndoStack.isEmpty
        directorCanRedo = !directorRedoStack.isEmpty
    }

    // MARK: - Voice gate (base 5569886f)

    /// Re-read the region's voice gate state from the core and
    /// publish it for the session UI. The core drives
    /// `voice.availability` from SimulatorFeatures on every region
    /// entry (`VoiceController.onRegionEntered`): Unknown until the
    /// region answers, then WebRtc for ANY answered map. The shell
    /// never fetches SimulatorFeatures itself and never re-runs the
    /// gate rule on its own map — this reads the core's already-
    /// gated value. No session → `.unknown` (never faked).
    ///
    /// Call sites: once per successful login (see `finishLogin`),
    /// and when the session view appears (see ConnectedView) —
    /// the region's answer usually lands after the login returns.
    /// A live StateFlow collector is the follow-up (the core's
    /// `availability` flow is observable; the shell reads its
    /// current `.value` here instead — see docs/VOICE-GATE-IOS.md).
    /// TODO(first-Xcode-build): pin `VoiceController.availability`
    /// (StateFlow) and its `.value` read, and the nested-case
    /// class names in `mapCoreAvailability`, against the built
    /// framework's generated header.
    // MARK: - Spatial voice controls & reactive observers (SwiftPM WebRTC)

    /// Bridge adapter for collecting Kotlin `StateFlow` / `SharedFlow`
    /// emissions from Swift tasks.
    private final class KotlinFlowCollector: NSObject, Kotlinx_coroutines_coreFlowCollector {
        private let onEmit: (Any?) -> Void

        init(_ onEmit: @escaping (Any?) -> Void) {
            self.onEmit = onEmit
            super.init()
        }

        func emit(value: Any?) async throws {
            onEmit(value)
        }
    }

    private func updateVoiceSessionState(_ state: VoiceSessionStateValue, failure: String? = nil) {
        voiceSessionState = state
        if let failure {
            voiceFailureMessage = failure
            voiceStatusMessage = failure
        } else if state != .failed {
            voiceFailureMessage = nil
        }
        switch state {
        case .idle:
            voiceCallState = .idle
        case .connecting:
            voiceCallState = .connecting
        case .connected:
            voiceCallState = .connected
        case .closing:
            voiceCallState = .closing
        case .closed:
            voiceCallState = .closed
        case .failed:
            voiceCallState = .failed(voiceFailureMessage ?? "Voice connection failed")
        }
    }

    /// Join spatial (region/parcel) WebRTC voice. Delegates to `joinSpatialVoice()`.
    func joinLocalVoice() {
        joinSpatialVoice(parcelLocalId: nil, isIceRetry: false)
    }

    /// Join the current parcel's spatial WebRTC voice channel.
    /// Requests microphone permission if undetermined; if denied, proceeds in
    /// listen-only mode with `microphoneMuted == true`.
    func joinSpatialVoice(parcelLocalId: Int? = nil, isIceRetry: Bool = false) {
        guard let session else {
            voiceStatusMessage = "Connect to a region before joining voice."
            return
        }
        guard voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceAvailability {
                voiceFailureMessage = reason
            }
            voiceStatusMessage = voiceAvailability.statusText
            return
        }
        voiceStatusMessage = isIceRetry ? "Retrying voice connection with TURN relay…" : "Joining spatial voice…"
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            let micGranted = await AvAudioSessionCoordinator.requestMicrophonePermission()
            self.voiceMicrophonePermissionDenied = !micGranted
            self.voiceListenOnly = !micGranted
            if !micGranted {
                self.microphoneMuted = self.voiceCoordinator.applyListenOnlyMute()
                self.isPushToTalkActive = false
                session.voice.setMicrophoneMuted(muted: true)
                self.voiceEngine?.setAllMicrophonesEnabled(false)
            } else {
                session.voice.setMicrophoneMuted(muted: self.microphoneMuted)
                self.voiceEngine?.setAllMicrophonesEnabled(
                    VoiceParityPolicy.microphoneEnabled(muted: self.microphoneMuted)
                )
            }
            self.voiceFailureMessage = nil
            self.performSpatialJoin(parcelLocalId: parcelLocalId, isIceRetry: isIceRetry)
        }
    }

    /// Join a group (multi-agent) WebRTC voice channel.
    func joinGroupVoice(groupId: String, groupName: String, isIceRetry: Bool = false) {
        guard let session, let uuid = Uuid.companion.parse(text: groupId) else {
            voiceStatusMessage = "Invalid group for voice call."
            return
        }
        guard voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceAvailability {
                voiceFailureMessage = reason
            }
            voiceStatusMessage = voiceAvailability.statusText
            return
        }
        voiceLastGroupTarget = (id: groupId, name: groupName)
        voiceStatusMessage = isIceRetry
            ? "Retrying \(groupName) voice with TURN relay…"
            : "Joining \(groupName) voice…"
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            let micGranted = await AvAudioSessionCoordinator.requestMicrophonePermission()
            self.voiceMicrophonePermissionDenied = !micGranted
            self.voiceListenOnly = !micGranted
            if !micGranted {
                self.microphoneMuted = self.voiceCoordinator.applyListenOnlyMute()
                self.isPushToTalkActive = false
                session.voice.setMicrophoneMuted(muted: true)
                self.voiceEngine?.setAllMicrophonesEnabled(false)
            } else {
                session.voice.setMicrophoneMuted(muted: self.microphoneMuted)
                self.voiceEngine?.setAllMicrophonesEnabled(
                    VoiceParityPolicy.microphoneEnabled(muted: self.microphoneMuted)
                )
            }
            _ = self.voiceCoordinator.beginJoin(
                spec: .multiagent,
                gridKey: self.voiceGridKey,
                isIceRetry: isIceRetry
            )
            self.voiceActiveSpec = .multiagent
            self.voiceChannelLabel = self.voiceListenOnly ? "\(groupName) (Listen-Only)" : groupName
            self.updateVoiceSessionState(.connecting)
            self.stopVoiceSpatialTick()
            do {
                try await session.voice.joinGroup(groupId: uuid)
                guard self.session === session else { return }
                self.voiceStatusMessage = self.voiceListenOnly
                    ? "Joined \(groupName) voice in listen-only mode."
                    : "Connected to \(groupName) voice."
            } catch {
                guard self.session === session else { return }
                self.updateVoiceSessionState(.failed, failure: "Group voice join failed: \(error.localizedDescription)")
                self.stopVoiceSpatialTick()
            }
        }
    }

    /// Leave the active voice channel, applying `VoiceParityPolicy.userLeave`,
    /// `.internalLeave`, or `.disconnect` effects.
    func leaveVoice(userInitiated: Bool = true, isDisconnect: Bool = false) {
        if isDisconnect {
            voiceCoordinator.onDisconnect()
        } else if userInitiated {
            voiceCoordinator.onUserLeave()
        } else {
            voiceCoordinator.onInternalLeave()
        }
        stopVoiceSpatialTick()
        isPushToTalkActive = false
        voiceListenOnly = false
        voiceActiveSpec = nil
        voiceChannelLabel = "Not connected"
        voiceFailureMessage = nil
        if userInitiated {
            voiceStatusMessage = "Left voice channel."
        }
        voiceEngine?.closeActivePeerConnections()
        guard let session else {
            updateVoiceSessionState(.idle)
            voiceParticipants = []
            return
        }
        updateVoiceSessionState(.closing)
        Task { @MainActor [weak self] in
            do {
                try await session.voice.leave()
            } catch {
                // Best-effort leave.
            }
            guard let self else { return }
            self.updateVoiceSessionState(.idle)
            self.voiceParticipants = []
        }
    }

    /// Mute or unmute the local microphone in the active voice channel.
    func setVoiceMicrophoneMuted(_ muted: Bool) {
        setMicrophoneMuted(muted)
    }

    /// Toggle local microphone mute state.
    func toggleVoiceMicrophoneMute() {
        toggleMicrophoneMute()
    }

    /// Updates `microphoneMuted` and forwards mute state to the active
    /// voice controller and WebRTC engine.
    func setMicrophoneMuted(_ muted: Bool) {
        if voiceListenOnly && !IosWebRtcVoiceEngine.hasMicrophonePermission {
            voiceMicrophonePermissionDenied = true
            microphoneMuted = voiceCoordinator.applyListenOnlyMute()
            isPushToTalkActive = false
            session?.voice.setMicrophoneMuted(muted: true)
            voiceEngine?.setAllMicrophonesEnabled(false)
            return
        }
        if muted != microphoneMuted {
            _ = voiceCoordinator.toggleMute()
        }
        microphoneMuted = muted
        isPushToTalkActive = false
        session?.voice.setMicrophoneMuted(muted: muted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: muted))
    }

    /// Toggle local microphone mute using the single-source `microphoneMuted`
    /// state. Never duplicates mute state in views.
    func toggleMicrophoneMute() {
        guard !voiceListenOnly else {
            microphoneMuted = true
            isPushToTalkActive = false
            voiceMicrophonePermissionDenied = !IosWebRtcVoiceEngine.hasMicrophonePermission
            voiceStatusMessage = "Microphone permission is disabled in iOS Settings (listen-only mode)."
            return
        }
        let muted = voiceCoordinator.toggleMute()
        microphoneMuted = muted
        isPushToTalkActive = false
        session?.voice.setMicrophoneMuted(muted: muted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: muted))
    }

    /// Hold-to-talk control: pressing unmutes the microphone; releasing mutes it.
    func setPushToTalk(_ active: Bool) {
        guard !voiceListenOnly else {
            isPushToTalkActive = false
            microphoneMuted = true
            return
        }
        let muted = voiceCoordinator.setPushToTalk(active)
        isPushToTalkActive = active
        microphoneMuted = muted
        session?.voice.setMicrophoneMuted(muted: muted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: muted))
    }

    private func performSpatialJoin(parcelLocalId: Int?, isIceRetry: Bool) {
        guard let session else { return }
        let spec: VoiceParityPolicy.Spec = .local(parcelLocalId: parcelLocalId)
        _ = voiceCoordinator.beginJoin(
            spec: spec,
            gridKey: voiceGridKey,
            isIceRetry: isIceRetry
        )
        voiceActiveSpec = spec
        voiceChannelLabel = voiceListenOnly ? "Spatial Voice (Listen-Only)" : "Spatial Voice"
        updateVoiceSessionState(.connecting)
        let boxedParcelId = parcelLocalId.map { KotlinInt(int: Int32($0)) }
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            do {
                try await session.voice.joinLocal(parcelLocalId: boxedParcelId, primary: true)
            } catch {
                guard self.session === session else { return }
                self.updateVoiceSessionState(.failed, failure: error.localizedDescription)
                self.stopVoiceSpatialTick()
            }
        }
    }

    private func startVoiceObservers(session: ViewerSession) {
        stopVoiceObservers()

        let availabilityTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                guard let core = value as? linkpoint_base.VoiceAvailability else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    let mapped = self.mapCoreAvailability(core)
                    self.voiceAvailability = mapped
                    let decision = self.voiceCoordinator.onAvailabilityUpdated(
                        self.parityAvailability(from: mapped),
                        sessionConnected: self.voiceSessionState.isConnected
                    )
                    self.executeParcelVoiceDecision(decision, session: session)
                }
            }
            do {
                try await session.voice.availability.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let participantsTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                let map = (value as? [linkpoint_base.Uuid: linkpoint_base.VoiceParticipant]) ?? [:]
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    self.publishVoiceParticipants(map)
                }
            }
            do {
                try await session.voice.participants.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let eventsTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                guard let event = value as? linkpoint_base.VoiceEvent else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    self.handleCoreVoiceEvent(event, session: session)
                }
            }
            do {
                try await session.voice.events.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let stateTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                guard let coreState = value as? linkpoint_base.VoiceSessionState else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    let mapped = self.mapCoreVoiceState(coreState)
                    self.updateVoiceSessionState(mapped)
                    if mapped == .connected {
                        let parcelInfo = session.voice.parcelVoice.value_ as? linkpoint_base.ParcelVoiceInfo
                        self.voiceCoordinator.noteConnected(channelUri: parcelInfo?.channelUri)
                        self.voiceActiveSpec = self.voiceCoordinator.activeSpec
                        if self.voiceActiveSpec?.isLocal != false {
                            self.voiceChannelLabel = self.voiceListenOnly ? "Spatial Voice (Listen-Only)" : "Spatial Voice"
                            self.voiceStatusMessage = self.voiceListenOnly
                                ? "Joined spatial voice in listen-only mode."
                                : "Connected to spatial voice."
                            self.startVoiceSpatialTick()
                        } else {
                            self.stopVoiceSpatialTick()
                        }
                        self.refreshModerationContext()
                    } else {
                        self.stopVoiceSpatialTick()
                    }
                }
            }
            do {
                try await session.voice.state.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let failureTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                let message = value as? String
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    self.voiceFailureMessage = message
                    if let message, !message.isEmpty {
                        self.voiceStatusMessage = message
                    }
                }
            }
            do {
                try await session.voice.failure.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let regionTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                guard let region = value as? linkpoint_base.RegionInfo else { return }
                let handle = region.handle
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    if let previous = self.lastObservedRegionHandle, previous != handle {
                        let action = self.voiceCoordinator.onRegionEntered()
                        if action == .leaveSpatialKeepIntent {
                            self.stopVoiceSpatialTick()
                            self.voiceEngine?.closeActivePeerConnections()
                        }
                    }
                    self.lastObservedRegionHandle = handle
                }
            }
            do {
                try await session.region.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        let parcelTask = Task { [weak self] in
            let collector = KotlinFlowCollector { value in
                guard let parcel = value as? linkpoint_base.ParcelInfo else { return }
                let localId = Int(parcel.localId)
                Task { @MainActor [weak self] in
                    guard let self, self.session === session else { return }
                    guard VoiceParityPolicy.parcelPropertiesTriggersVoiceRefresh(localId: localId) else {
                        return
                    }
                    if self.lastObservedParcelLocalId == localId {
                        return
                    }
                    self.lastObservedParcelLocalId = localId
                    self.refreshParcelVoiceForAutoRejoin(session: session)
                }
            }
            do {
                try await session.parcel.collect(collector: collector)
            } catch {
                // Cancelled on logout.
            }
        }

        voiceCollectorTasks = [
            availabilityTask,
            participantsTask,
            eventsTask,
            stateTask,
            failureTask,
            regionTask,
            parcelTask,
        ]
    }

    private func stopVoiceObservers() {
        for task in voiceCollectorTasks {
            task.cancel()
        }
        voiceCollectorTasks.removeAll()
    }

    private func handleCoreVoiceEvent(_ event: linkpoint_base.VoiceEvent, session: ViewerSession) {
        if let mod = event as? linkpoint_base.VoiceEventSelfModeratorMuted {
            noteSelfModeratorMuted(mod.muted)
        } else if event is linkpoint_base.VoiceEventIceConnectionFailed {
            let shouldRetry = voiceCoordinator.consumeIceFailureRetryIfAllowed(
                sessionIsCurrent: self.session === session
            )
            if shouldRetry {
                if case .multiagent = voiceCoordinator.activeSpec, let group = voiceLastGroupTarget {
                    joinGroupVoice(groupId: group.id, groupName: group.name, isIceRetry: true)
                } else {
                    let parcelId: Int?
                    if case .local(let id) = voiceCoordinator.activeSpec {
                        parcelId = id
                    } else {
                        parcelId = nil
                    }
                    performSpatialJoin(parcelLocalId: parcelId, isIceRetry: true)
                }
            } else {
                updateVoiceSessionState(.failed, failure: "Voice ICE connection failed.")
                stopVoiceSpatialTick()
            }
        } else if let trickle = event as? linkpoint_base.VoiceEventTrickleFailed {
            voiceFailureMessage = trickle.message
            voiceStatusMessage = trickle.message
        }
    }

    private func refreshParcelVoiceForAutoRejoin(session: ViewerSession) {
        let gen = voiceCoordinator.generation
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            do {
                guard let info = try await session.voice.refreshParcelVoice() else { return }
                guard self.session === session else { return }
                let decision = self.voiceCoordinator.onParcelRefreshed(
                    parcelLocalId: Int(info.parcelLocalId),
                    channelUri: info.channelUri,
                    voiceServerType: info.voiceServerType,
                    availability: self.parityAvailability(from: self.voiceAvailability),
                    sessionConnected: self.voiceSessionState.isConnected,
                    expectedGeneration: gen
                )
                self.executeParcelVoiceDecision(decision, session: session)
            } catch {
                // Best-effort refresh — failures never crash the event queue.
            }
        }
    }

    private func executeParcelVoiceDecision(
        _ decision: VoiceParityPolicy.ApplyParcelAction,
        session: ViewerSession
    ) {
        switch decision {
        case .ignore, .alreadyOnChannel:
            break
        case .leaveLocalKeepIntent:
            stopVoiceSpatialTick()
            voiceEngine?.closeActivePeerConnections()
            Task { @MainActor in
                do {
                    try await session.voice.leave()
                } catch {
                    // Best-effort leave keeping spatial rejoin intent.
                }
            }
        case .joinLocal(let parcelLocalId):
            performSpatialJoin(parcelLocalId: parcelLocalId, isIceRetry: false)
        }
    }

    private func startVoiceSpatialTick() {
        stopVoiceSpatialTick()
        let tickNs = UInt64(VoiceParityPolicy.spatialTickMs) * 1_000_000
        voiceSpatialTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let session = self.session, self.voiceSessionState.isConnected else {
                    break
                }
                self.sendSpatialPoseTick(session: session)
                do {
                    try await Task.sleep(nanoseconds: tickNs)
                } catch {
                    break
                }
            }
        }
    }

    private func stopVoiceSpatialTick() {
        voiceSpatialTickTask?.cancel()
        voiceSpatialTickTask = nil
    }

    private func sendSpatialPoseTick(session: ViewerSession) {
        let region = session.region.value_ as? linkpoint_base.RegionInfo
        let regionHandle = region?.handle ?? 0

        var regionPos: VoiceParityPolicy.Vec3?
        if let pos = region?.position, pos.size >= 3 {
            regionPos = VoiceParityPolicy.Vec3(
                x: pos.get(index: 0),
                y: pos.get(index: 1),
                z: pos.get(index: 2)
            )
        }

        var cameraEye: VoiceParityPolicy.Vec3?
        if let cam = session.cameraState.value_ as? linkpoint_base.CameraState {
            let eye = VoiceParityPolicy.Vec3(x: cam.position.x, y: cam.position.y, z: cam.position.z)
            let lookAt = VoiceParityPolicy.Vec3(x: cam.focus.x, y: cam.focus.y, z: cam.focus.z)
            cameraEye = eye
            voiceCameraForward = VoiceParityPolicy.updatedCameraForward(
                eye: eye,
                lookAt: lookAt,
                previous: voiceCameraForward
            )
        }

        guard let frame = voiceCoordinator.nextSpatialFrame(
            regionHandle: regionHandle,
            avatarPos: regionPos,
            regionPos: regionPos,
            bodyYawRadians: 0,
            earsAtCamera: soundAudioSettings.earsAtCamera,
            cameraEye: cameraEye,
            cameraForward: voiceCameraForward
        ) else {
            return
        }

        let sp = linkpoint_base.SlData.GlobalPos(
            x: Int32(frame.speakerPos.x),
            y: Int32(frame.speakerPos.y),
            z: Int32(frame.speakerPos.z)
        )
        let sh = linkpoint_base.SlData.Heading(
            x: Int32(frame.speakerHeading.x),
            y: Int32(frame.speakerHeading.y),
            z: Int32(frame.speakerHeading.z),
            w: Int32(frame.speakerHeading.w)
        )
        let lp = linkpoint_base.SlData.GlobalPos(
            x: Int32(frame.listenerPos.x),
            y: Int32(frame.listenerPos.y),
            z: Int32(frame.listenerPos.z)
        )
        let lh = linkpoint_base.SlData.Heading(
            x: Int32(frame.listenerHeading.x),
            y: Int32(frame.listenerHeading.y),
            z: Int32(frame.listenerHeading.z),
            w: Int32(frame.listenerHeading.w)
        )
        session.voice.updateSpatial(sp: sp, sh: sh, lp: lp, lh: lh)
    }

    private func publishVoiceParticipants(_ participants: [linkpoint_base.Uuid: linkpoint_base.VoiceParticipant]) {
        voiceParticipants = participants.map { id, participant in
            VoiceParticipantRow(
                id: id.description,
                displayName: String(id.description.prefix(8)),
                level: participant.level,
                speaking: participant.speaking,
                muted: participant.muted
            )
        }.sorted { $0.displayName < $1.displayName }
    }

    private func mapCoreVoiceState(_ core: linkpoint_base.VoiceSessionState) -> VoiceSessionStateValue {
        switch core {
        case .idle: return .idle
        case .connecting: return .connecting
        case .connected: return .connected
        case .closing: return .closing
        case .closed: return .closed
        case .failed: return .failed
        default: return .idle
        }
    }

    private func parityAvailability(from value: VoiceAvailability) -> VoiceParityPolicy.Availability {
        switch value {
        case .unknown: return .unknown
        case .webRTC: return .webRtc
        case .unavailable: return .unavailable
        }
    }

    func refreshVoiceAvailability() {
        guard let session else {
            voiceAvailability = .unknown
            updateVoiceSessionState(.idle)
            return
        }
        guard let availability = session.voice.availability.value_ as? linkpoint_base.VoiceAvailability else {
            voiceAvailability = .unknown
            return
        }
        voiceAvailability = mapCoreAvailability(availability)
    }

    /// Map the core's `VoiceAvailability` to the Swift mirror.
    /// The core type is qualified (`linkpoint_base.`) because the
    /// Swift enum shadows the imported name in this module — see
    /// `VoiceGate.swift`. The nested-case spellings
    /// (`VoiceAvailabilityUnknown` / `VoiceAvailabilityWebRtc` /
    /// `VoiceAvailabilityUnavailable`) are the Kotlin/Native
    /// flattening of the core's nested `Unknown` / `WebRtc` /
    /// `Unavailable` — TODO(first-Xcode-build): pin them against
    /// the built framework. Anything unrecognized maps to
    /// `.unknown`: an unknown shape must never be reported as
    /// voice-available.
    private func mapCoreAvailability(_ core: linkpoint_base.VoiceAvailability) -> VoiceAvailability {
        if core is linkpoint_base.VoiceAvailabilityUnknown {
            return .unknown
        }
        if core is linkpoint_base.VoiceAvailabilityWebRtc {
            return .webRTC
        }
        if let unavailable = core as? linkpoint_base.VoiceAvailabilityUnavailable {
            return .unavailable(reason: unavailable.reason)
        }
        return .unknown
    }

    // MARK: - Voice moderation (U-62, base 17c9be78)

    /// Re-read the moderation eligibility from the core and publish
    /// whether the local user may moderate nearby voice right now.
    /// The core builds the context from live session state
    /// (`ViewerSession.moderationContext()` — null before login, and
    /// the shell treats null as "not a moderator", no menu, no
    /// error) and the core's own `VoiceModeration.isNearbyChatModerator`
    /// decides on it. The shell NEVER probes a verb for enablement:
    /// `moderate()` returns false both when the local user is not a
    /// moderator AND when the region never granted the cap, so a
    /// probe cannot distinguish the two.
    ///
    /// Call sites: once per successful login (see `finishLogin`
    /// — the first read is usually false until group powers and
    /// parcel data land), and when the moderation sheet appears
    /// (see VoiceModerationView) — D-VMM-6: enablement is evaluated
    /// fresh at every menu open, never cached at login.
    /// TODO(first-Xcode-build): pin the `VoiceModeration` object
    /// export spelling (`VoiceModeration.shared`) and the
    /// `moderationContext()` nullable return against the built
    /// framework. The Swift mirror in `VoiceModeration.swift`
    /// decides identically on the same fixtures (see the doc's
    /// vectors) — if the core and the mirror ever disagree on a
    /// context, the core's answer is the authority and the
    /// disagreement is a bug to report, not a shell override.
    func refreshModerationContext() {
        guard let session, let context = session.moderationContext() else {
            isVoiceModerator = false
            return
        }
        isVoiceModerator = linkpoint_base.VoiceModeration.shared.isNearbyChatModerator(ctx: context)
    }

    /// Re-read the current-region voice participants from the core
    /// (`VoiceController.participants`) and publish them as rows
    /// for the moderation sheet. The list is the spatial channel's
    /// participants only — never the coarse location list, never a
    /// position feed. No session → empty (never faked).
    /// TODO(first-Xcode-build): pin the `Map<Uuid,
    /// VoiceParticipant>` → Swift dictionary bridging and the
    /// `VoiceParticipant` field spellings (`agentId`, `level`,
    /// `speaking`, `muted`) against the built framework.
    func refreshVoiceParticipants() {
        guard let session else {
            voiceParticipants = []
            return
        }
        guard let participants = session.voice.participants.value_ as? [linkpoint_base.Uuid: linkpoint_base.VoiceParticipant] else {
            voiceParticipants = []
            return
        }
        publishVoiceParticipants(participants)
    }

    /// The client-side trust rank for one avatar, as the menu header
    /// shows it (display-only — never moderation power). The core
    /// reads friend status, shared groups and the mute list from the
    /// session (`ViewerSession.trustRankFor`); `ageDays` is nil until
    /// a profile fetch lands (follow-up), so unknown age never
    /// promotes above Visitor on its own. No session → Visitor.
    /// TODO(first-Xcode-build): pin the `trustRankFor` export
    /// spelling (default `avatarGroupIds`) and the `TrustRank.label`
    /// read against the built framework.
    func trustRankLabel(for agentId: String) -> String {
        guard let session, let id = Uuid.companion.parse(text: agentId) else {
            return TrustRankValue.visitor.label
        }
        let rank = session.trustRankFor(agentId: id, ageDays: nil, avatarGroupIds: [])
        return TrustRankValue.fromLabel(rank.label).label
    }

    /// Mute one participant's voice (moderator action): POST
    /// `{operand: "mute", agent_id}` over the moderation cap. The
    /// effect arrives back over SLData as `"m"` frames — the row tag
    /// updates when the echo arrives, not before. Returns nothing;
    /// the outcome is the status line (D-VMM-7).
    func moderateMute(agentId: String, displayName: String) {
        guard let session, let id = Uuid.companion.parse(text: agentId) else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        session.voice.moderateMute(agentId: id) { [weak self] success, _ in
            guard let self else { return }
            Task { @MainActor in
                self.voiceModerationStatus = (success?.boolValue == true)
                    ? VoiceModerationStatus.success(operand: .mute, displayName: displayName)
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
                self.refreshVoiceParticipants()
            }
        }
    }

    /// Unmute one participant's voice (moderator action): POST
    /// `{operand: "unmute", agent_id}` over the moderation cap.
    func moderateUnmute(agentId: String, displayName: String) {
        guard let session, let id = Uuid.companion.parse(text: agentId) else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        session.voice.moderateUnmute(agentId: id) { [weak self] success, _ in
            guard let self else { return }
            Task { @MainActor in
                self.voiceModerationStatus = (success?.boolValue == true)
                    ? VoiceModerationStatus.success(operand: .unmute, displayName: displayName)
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
                self.refreshVoiceParticipants()
            }
        }
    }

    /// Mute everyone's voice (moderator action): POST
    /// `{operand: "mute_all"}` — `agent_id` omitted. Sticky on the
    /// server: late joiners arrive muted. No state is shown for it
    /// (no checkmark, no "mute-all ON" indicator — O-B8.12-3).
    func moderateMuteAll() {
        guard let session else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        session.voice.moderateMuteAll { [weak self] success, _ in
            guard let self else { return }
            Task { @MainActor in
                self.voiceModerationStatus = (success?.boolValue == true)
                    ? VoiceModerationStatus.success(operand: .muteAll, displayName: "")
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
                self.refreshVoiceParticipants()
            }
        }
    }

    /// Unmute everyone's voice (moderator action): POST
    /// `{operand: "unmute_all"}` — `agent_id` omitted. Clears the
    /// sticky state for everyone present and for late joiners.
    func moderateUnmuteAll() {
        guard let session else {
            voiceModerationStatus = VoiceModerationStatus.unavailable
            return
        }
        session.voice.moderateUnmuteAll { [weak self] success, _ in
            guard let self else { return }
            Task { @MainActor in
                self.voiceModerationStatus = (success?.boolValue == true)
                    ? VoiceModerationStatus.success(operand: .unmuteAll, displayName: "")
                    : VoiceModerationStatus.unavailable
                self.refreshModerationContext()
                self.refreshVoiceParticipants()
            }
        }
    }

    /// Personal mute (NOT a moderator action): sends the SLData
    /// `"m"` frame (local only) via `VoiceController.setPeerMuted`.
    /// It shares no label and no menu with any moderator verb
    /// (D-VMM-5). No session or an unparsable id → silent no-op:
    /// personal mute is a row affordance, not a reported action.
    func setPeerMuted(agentId: String, muted: Bool) {
        guard let session, let id = Uuid.companion.parse(text: agentId) else { return }
        session.voice.setPeerMuted(agentId: id, muted: muted)
    }

    /// Returns the stored per-speaker gain override (0.0...2.0, default 1.0).
    func peerGain(for agentId: String) -> Float {
        voicePeerGains[agentId] ?? VoiceSpeakerGain.defaultGain
    }

    /// Adjusts one speaker's volume via the server-side mixer `"ug"` gain map
    /// without muting other residents.
    func setPeerGain(agentId: String, gain: Float) {
        let clamped = VoiceSpeakerGain.clamp(gain)
        voicePeerGains[agentId] = clamped
        guard let session, let id = Uuid.companion.parse(text: agentId) else { return }
        session.voice.setPeerGain(agentId: id, gain: clamped)
    }

    // MARK: - Master audio settings (SoundSettingsView)

    func updateSoundAudioSettings(_ next: SoundAudioSettings) {
        let clamped = next.clamped()
        soundAudioSettings = clamped
        SoundAudioSettingsStore.save(clamped)
    }

    func setMasterMuted(_ muted: Bool) {
        var next = soundAudioSettings
        next.masterMuted = muted
        updateSoundAudioSettings(next)
    }

    func setMasterVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.masterVolume = volume
        updateSoundAudioSettings(next)
    }

    func setVoiceVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.voiceVolume = volume
        updateSoundAudioSettings(next)
    }

    func setParcelStreamVolume(_ volume: Float) {
        var next = soundAudioSettings
        next.parcelStreamVolume = volume
        updateSoundAudioSettings(next)
    }

    func setEarsAtCamera(_ enabled: Bool) {
        var next = soundAudioSettings
        next.earsAtCamera = enabled
        updateSoundAudioSettings(next)
    }

    /// Feed point for the `VoiceEvent.SelfModeratorMuted` event: a
    /// moderator muted / unmuted the LOCAL user on the spatial
    /// channel. Inbound moderator-mute sets `microphoneMuted = true`;
    /// moderator unmute NEVER unmutes the local mic
    /// (`VoiceParityPolicy.muteAfterModeratorEvent`).
    func noteSelfModeratorMuted(_ muted: Bool) {
        selfModeratorMuted = muted
        selfModeratorMutedNotice = SelfModeratorMuteBanner.line(muted: muted)
        let updatedMuted = voiceCoordinator.applyModeratorMute(muted)
        microphoneMuted = updatedMuted
        if muted {
            isPushToTalkActive = false
            voiceEngine?.setAllMicrophonesEnabled(false)
            session?.voice.setMicrophoneMuted(muted: true)
        }
    }

    /// Dismiss the waiting self-mute notice. The `selfModeratorMuted`
    /// flag is untouched — the microphone stays off until the user
    /// presses push-to-talk again, even after the notice is gone.
    func dismissSelfModeratorMuteNotice() {
        selfModeratorMutedNotice = nil
    }

    // MARK: - Voice-processing settings (U-62)

    /// Push the current voice-processing settings into the core and
    /// active WebRTC engine (triggering a mid-session audio track swap
    /// on live peer connections per `VoiceParityPolicy.trackSwapAction`).
    func applyVoiceProcessingSettings() {
        voiceEngine?.applyVoiceProcessing(settings: voiceProcessingSettings)
        guard let session else { return }
        session.updateVoiceProcessingSettings(settings: voiceProcessingSettings.toBase())
    }

    /// Load the logged-in account's voice-processing settings from
    /// its per-account file and push them into the core. Called once
    /// per successful login (see `finishLogin`). A missing file is
    /// not an error — the viewer defaults stand. A file the core
    /// cannot parse fails safe to the defaults (the tolerant v1
    /// parse — a bad file can never silently disable processing).
    func loadVoiceProcessingSettings() {
        guard let account = voiceProcessingAccount else { return }
        let text = VoiceProcessingSettingsStore.load(gridKey: account.gridKey, name: account.name)
        voiceProcessingSettings = VoiceProcessingSettingsValue.parse(text ?? "")
        guard let session else { return }
        session.loadVoiceProcessingSettings(text: text)
        applyVoiceProcessingSettings()
    }

    /// Replace the voice-processing settings for the logged-in
    /// account: persist the core's v1 text under the account's key
    /// and push into the core when a session is live. The settings
    /// UI calls the field setters below; until it lands, the viewer
    /// defaults stand.
    func updateVoiceProcessingSettings(_ settings: VoiceProcessingSettingsValue) {
        let clamped = settings.clamped()
        voiceProcessingSettings = clamped
        if let account = voiceProcessingAccount {
            VoiceProcessingSettingsStore.save(clamped.serialize(), gridKey: account.gridKey, name: account.name)
        }
        applyVoiceProcessingSettings()
    }

    /// Set echo cancellation (viewer `VoiceEchoCancellation`).
    /// Persisted under the logged-in account and applied on update.
    func setEchoCancellation(_ enabled: Bool) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: enabled,
            automaticGainControl: voiceProcessingSettings.automaticGainControl,
            noiseSuppressionLevel: voiceProcessingSettings.noiseSuppressionLevel
        ))
    }

    /// Set automatic gain control (viewer `VoiceAutomaticGainControl`).
    /// Persisted under the logged-in account and applied on update.
    func setAutomaticGainControl(_ enabled: Bool) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: voiceProcessingSettings.echoCancellation,
            automaticGainControl: enabled,
            noiseSuppressionLevel: voiceProcessingSettings.noiseSuppressionLevel
        ))
    }

    /// Set the noise suppression level 0..4 (viewer
    /// `VoiceNoiseSuppressionLevel`: None 0 / Low 1 / Moderate 2 /
    /// High 3 / VeryHigh 4). Out-of-range values clamp — a bad
    /// value can never silently disable processing. Persisted under
    /// the logged-in account and applied on update.
    func setNoiseSuppressionLevel(_ level: Int) {
        updateVoiceProcessingSettings(VoiceProcessingSettingsValue(
            echoCancellation: voiceProcessingSettings.echoCancellation,
            automaticGainControl: voiceProcessingSettings.automaticGainControl,
            noiseSuppressionLevel: level
        ))
    }

    /// The current voice-processing settings value, for the settings UI.
    var currentVoiceProcessingSettings: VoiceProcessingSettingsValue {
        voiceProcessingSettings
    }

    // MARK: - Recording consent (U-67, mirror cycle 22)

    /// The toggle position for the Privacy sheet, derived from the
    /// stored consent through the single polarity mapping
    /// (`RecordingConsent.optOutToggleIsOn`): ON ⇔ consent false.
    /// This computed property is the ONLY place the bridge inverts
    /// the value — never an inline `!` at a call site (D-U67-4).
    var recordingConsentOptOut: Bool {
        RecordingConsent.optOutToggleIsOn(forConsent: recordingConsent)
    }

    /// The opted-out count over the nearby snapshot (spec §4): rows
    /// with `recording_consent == false`. On SL/OpenSim today that
    /// is the self row only, so this can only ever be 0 or 1 until
    /// a distribution channel exists (D-U67-11).
    var optedOutNearbyCount: Int {
        optedOutCount(nearby: nearbyRecordingConsent)
    }

    /// Load the logged-in account's recording-consent file and push
    /// the stored value into the core ONCE per login (spec §2.2).
    /// Called once per successful login (see `finishLogin`). A
    /// missing file is not an error — the default stands (consent
    /// `true`, toggle OFF). A file the store cannot parse fails
    /// safe to the default — a bad file can never silently opt the
    /// user out. The push is always attempted, even when the stored
    /// value is the default `true` (no "skip if default"
    /// cleverness).
    func loadRecordingConsent() {
        guard let account = recordingConsentAccount else { return }
        recordingConsent = RecordingConsentStore.load(
            gridKey: account.gridKey, name: account.name
        ) ?? RecordingConsent.defaultConsent
        recordingConsentPush = pushRecordingConsent()
    }

    /// Flip the opt-out toggle: map the polarity once, persist the
    /// per-account file, then push the session flag. With a live
    /// session the push is attempted immediately (last-write-wins,
    /// never blocks on the network — B8.17 §3 step 8); with no
    /// session the file is written and the push waits for the next
    /// login (T4). The file appears the first time the toggle is
    /// live and flipped (D-U67-6) — loading never creates it.
    func setRecordingConsentOptOut(_ isOn: Bool) {
        let consent = RecordingConsent.consent(forOptOutToggle: isOn)
        recordingConsent = consent
        if let account = recordingConsentAccount {
            RecordingConsentStore.save(
                consent, gridKey: account.gridKey, name: account.name
            )
        }
        recordingConsentPush = pushRecordingConsent()
    }

    /// Push the stored consent value into the core session flag,
    /// once per login / on every toggle flip (spec §2.2).
    ///
    /// SEAM — never a faked live push: B8.17 has not landed, so
    /// the core exposes no `lp_set_recording_consent` action and
    /// no session flag yet (remote main `f16bce33` is the U-63
    /// i18n claim only). While that stands this returns
    /// `.pendingBase` with a session and pushes nothing; the
    /// stored value is re-pushed at the next login once the call
    /// exists. TODO(B8.17): replace the `.pendingBase` branch with
    /// the core call — `session.setRecordingConsent(...)` /
    /// `lp_set_recording_consent` as the claim spells it — and
    /// return `.pushed` on `LP_OK`. No wire traffic in v1 either
    /// way (D-U67-7): the flag never travels to the grid.
    func pushRecordingConsent() -> RecordingConsentPushResult {
        guard session != nil else { return .noSession }
        return .pendingBase
    }

    /// Refresh the nearby recording-consent snapshot (spec §3).
    /// SEAM: the ride-home is the `recording_consent` field on
    /// the core's nearby snapshot, and the base half has not
    /// landed it yet (`NearbyAvatar` has no consent field, K-U67-8)
    /// — until it does, every row is unknown and the snapshot
    /// stays empty. The count pill reads this snapshot, so it
    /// honestly shows 0 until the field exists. TODO(B8.17): fill
    /// this from the core's nearby snapshot (`lp_nearby_json`
    /// field, self row only on SL/OpenSim) on the existing
    /// snapshot cadence — no new event kind, no poll beyond it.
    func refreshNearbyRecordingConsent() {
        nearbyRecordingConsent = []
    }

    // MARK: - Minimap + waypoint (U-79, mirror cycle 44)

    /// Re-read the core's region + nearby + friends flows and
    /// publish the minimap snapshot (§4.7). The shell re-reads
    /// `lp_nearby_json` on `LP_EVENT_NEARBY`, `lp_region_json`
    /// on `LP_EVENT_REGION`, `lp_ping_json` on `LP_EVENT_PING`,
    /// and all three on its 1 s poll — no new event kind is
    /// proposed for the minimap's refresh. The Minimap strip
    /// calls this on appear + every second while visible; a live
    /// StateFlow collector is the follow-up. No session → the
    /// snapshot clears (the views show `Not connected`).
    ///
    /// TODO(first-Xcode-build): pin the three `.value_` reads
    /// (`session.region` / `session.nearby` /
    /// `session.friends`), the `RegionInfo` / `NearbyAvatar` /
    /// `Friend` export spellings, `KotlinFloatArray.get(index:)`
    /// for `RegionInfo.position`, and `Uuid.description` for the
    /// friend-id join, against the built framework's generated
    /// header — each follows the tree's established
    /// `.value_`-cast pattern (`filterLog` :1718, `offers` :2102,
    /// `teleportSession` :2524), but the mapping is unverified
    /// until the first Xcode build.
    func refreshMinimap() {
        guard let session else {
            if minimapSnapshot != nil {
                minimapSnapshot = nil
            }
            return
        }
        let region = session.region.value_ as? linkpoint_base.RegionInfo
        let nearby = (session.nearby.value_ as? [linkpoint_base.NearbyAvatar]) ?? []
        let friends = (session.friends.value_ as? [linkpoint_base.Friend]) ?? []
        let regionHandle = region?.handle ?? 0
        let regionName = region?.name
        // Self position from `RegionInfo.position` (Models.kt:86,
        // FloatArray? [x, y, z] in metres). Nil → the self marker
        // is omitted, never `128, 128, 26` by default (map spec
        // §3 rule) — and the markers are omitted with it: without
        // a self position there is no centre to place them around.
        // The position arrives with the region handshake, so the
        // window is the first moments after login only.
        var selfPosition: (x: Double, y: Double, z: Double)?
        if let position = region?.position, position.size >= 3 {
            selfPosition = (
                x: Double(position.get(index: 0)),
                y: Double(position.get(index: 1)),
                z: Double(position.get(index: 2))
            )
        }
        // Arrival (§6.1): live distance below 4 m clears the
        // waypoint (PROPOSED radius, O353.4). Cross-region
        // waypoints never arrive — no position data.
        if let waypoint, let selfPosition,
           MinimapGeometry.hasArrived(selfPosition: selfPosition, waypoint: waypoint, currentHandle: regionHandle) {
            self.waypoint = nil
            if let account = minimapAccount {
                WaypointStore.clear(gridKey: account.gridKey, name: account.name)
            }
        }
        // Friend vs other (§5.2/§5.3): the friends flow is the
        // source — a nearby avatar whose id is in it is a friend,
        // otherwise another resident. Party + ping-pin kinds are
        // NOT fed here: no U-78 party snapshot and no U-75 ping
        // surface exist in this shell yet (the model supports the
        // kinds; the bridge feeds none until they land).
        let friendIds = Set(friends.map { $0.id.description })
        var markers: [MinimapMarker] = []
        if let selfPosition {
            for avatar in nearby {
                let dx = Double(avatar.x) - selfPosition.x
                let dy = Double(avatar.y) - selfPosition.y
                let dz = Double(avatar.z) - selfPosition.z
                let distance = avatar.distance?.doubleValue ?? MinimapGeometry.distanceMetres(dx: dx, dy: dy)
                markers.append(MinimapMarker(
                    id: avatar.id.description,
                    name: avatar.name,
                    kind: friendIds.contains(avatar.id.description) ? .friend : .other,
                    x: Double(avatar.x), y: Double(avatar.y), z: Double(avatar.z),
                    distanceMetres: distance,
                    bearingDegrees: MinimapGeometry.bearingDegrees(dx: dx, dy: dy),
                    altitudeMark: MinimapGeometry.altitudeMark(dz: dz),
                    isLeader: false,
                    pingType: nil
                ))
            }
            // Sorted by distance, nearest first (§3); a marker
            // without a distance sorts last.
            markers.sort { ($0.distanceMetres ?? .greatestFiniteMagnitude) < ($1.distanceMetres ?? .greatestFiniteMagnitude) }
        }
        // Vector grid (§4.6): OpenSim grids never have map tiles
        // — osgrid / kitely / mock + local + the DEBUG-only
        // opensim-local. The on-device region has no tile host
        // either (mirror cycle 180, Android PR #23).
        // SL grids (agni / aditi) show the vector fallback too
        // until the tile fetch lands (O-U79-4).
        let gridKey = minimapAccount?.gridKey ?? ""
        let isKnownVectorGrid = ["osgrid", "kitely", "mock", "local", "opensim-local"].contains(gridKey)
        let hasTileHost = MapSearchTeleportPolicy.sanitizeMapServerBase(mapServerURL) != nil
        let isVectorGrid = isKnownVectorGrid && !hasTileHost
        var verifiedCameraYaw: Float?
        if let coreCameraState = session.cameraState.value_ as? linkpoint_base.CameraState {
            let liveCamera = cameraStateValue(from: coreCameraState)
            verifiedCameraYaw = MinimapGeometry.cameraYawRadians(from: liveCamera)
        }
        if verifiedCameraYaw == nil,
           let cam = cameraState,
           let focusYaw = MinimapGeometry.cameraYawFromFocus(
               position: (cam.position.x, cam.position.y, cam.position.z),
               focus: (cam.focus.x, cam.focus.y, cam.focus.z)
           ) {
            verifiedCameraYaw = focusYaw
        } else if verifiedCameraYaw == nil, hasVerifiedHeadingYaw {
            verifiedCameraYaw = MinimapGeometry.cameraYawFromBodyYaw(movementBodyYaw)
        }
        let nextSnapshot = MinimapSnapshot(
            regionName: regionName,
            regionHandle: regionHandle,
            selfPosition: selfPosition,
            markers: markers,
            waypoint: waypoint,
            isVectorGrid: isVectorGrid,
            cameraYawRadians: verifiedCameraYaw
        )
        if minimapSnapshot != nextSnapshot {
            minimapSnapshot = nextSnapshot
        }
        // Seed current region in worldMapBlocks and record in teleport history.
        if regionHandle != 0 {
            let grid = MinimapGeometry.regionGridXY(handle: regionHandle)
            let key = "\(grid.x),\(grid.y)"
            if let seeded = MapSearchTeleportPolicy.seedBlock(
                gridX: grid.x,
                gridY: grid.y,
                name: regionName,
                access: worldMapBlocks[key]?.access,
                waterHeight: Float(waterFogSettings.waterHeight),
                nearbyCount: markers.count,
                existingName: worldMapBlocks[key]?.name
            ) {
                worldMapBlocks[key] = seeded
            }
            if let regionName, !regionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                teleportHistoryStore.record(TeleportHistoryRecord(
                    regionName: regionName,
                    regionHandle: UInt64(bitPattern: regionHandle),
                    x: Float(selfPosition?.x ?? 128),
                    y: Float(selfPosition?.y ?? 128),
                    z: Float(selfPosition?.z ?? 30)
                ))
                syncTeleportHistoryFlags()
            }
        }
    }

    // MARK: - Radar resident actions

    /// Runtime availability for radar resident actions. Profile
    /// lookup and resident mute list have no `linkpoint_base` Swift
    /// exports yet, so they are explicitly reported as unavailable
    /// with user-facing reasons rather than failing silently.
    func radarActionAvailability(for resident: RadarResident) -> RadarActionAvailability {
        let connected: Bool
        if case .connected = state { connected = true } else { connected = false }
        let isFollowingTarget: Bool
        if case .following(let targetId, _, _) = movementAutoPilotState,
           let residentId = resident.uuid {
            isFollowingTarget = targetId == residentId
        } else {
            isFollowingTarget = false
        }
        return RadarActionAvailability(
            isConnected: connected,
            hasSelfPosition: minimapSnapshot?.selfPosition != nil,
            hasValidUUID: resident.uuid != nil,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: isFollowingTarget
        )
    }

    /// Teleport to a nearby resident: computes coordinates with a
    /// 1.5 m personal-space offset via
    /// `RadarMapGeometry.teleportToAvatarDestination`, cancels any
    /// active AutoPilot session, and starts a teleport session on
    /// `SessionBridge` (the same shell-side teleport-session pattern
    /// as `teleportToSlurlDestination`).
    ///
    /// TODO(first-Xcode-build): wire the direct-handle coordinate
    /// teleport call once `linkpoint_base` exports
    /// `teleport(regionName:x:y:z:)` / `teleportToRegionHandle`.
    @discardableResult
    func teleportToAvatar(
        targetId: UUID? = nil,
        targetName: String?,
        targetPosition: (x: Float, y: Float, z: Float),
        targetIsCoarse: Bool = true
    ) -> RadarActionDispatchResult {
        _ = targetId
        guard case .connected = state else {
            return .disabled(reason: "Not connected to a session.")
        }
        guard let selfPos = minimapSnapshot?.selfPosition else {
            return .disabled(reason: "Current region position is not available yet.")
        }
        let dest = RadarMapGeometry.teleportToAvatarDestination(
            target: targetPosition,
            myPosition: (x: Float(selfPos.x), y: Float(selfPos.y), z: Float(selfPos.z)),
            targetIsCoarse: targetIsCoarse
        )
        radarAutoPilotEngine.noteTeleport()
        movementAutoPilotState = radarAutoPilotEngine.state
        let regionLabel = minimapSnapshot?.regionName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetLabel = targetName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix: String
        if let regionLabel, !regionLabel.isEmpty {
            prefix = regionLabel
        } else if let targetLabel, !targetLabel.isEmpty {
            prefix = targetLabel
        } else {
            prefix = "Resident"
        }
        let destination = "\(prefix) (\(Int(dest.x.rounded())), \(Int(dest.y.rounded())), \(Int(dest.z.rounded())))"
        teleportSession = teleportSessionStore.startTeleportSession(destination: destination)
        return .startedTeleport(
            destination: destination,
            coords: RadarCoords(x: dest.x, y: dest.y, z: dest.z)
        )
    }

    /// Start following a nearby resident via `AutoPilotEngine`.
    /// Updates `movementAutoPilotState` so both the radar banner
    /// and movement dispatch observe the active follow session.
    @discardableResult
    func followAvatar(
        targetId: UUID,
        targetName: String?,
        targetPosition: (x: Float, y: Float, z: Float)?
    ) -> RadarActionDispatchResult {
        guard case .connected = state else {
            return .disabled(reason: "Not connected to a session.")
        }
        guard let selfPos = minimapSnapshot?.selfPosition else {
            return .disabled(reason: "Current region position is not available yet.")
        }
        let started = radarAutoPilotEngine.startFollowing(
            targetId: targetId,
            targetName: targetName,
            targetPosition: targetPosition,
            from: (x: Float(selfPos.x), y: Float(selfPos.y), z: Float(selfPos.z))
        )
        movementAutoPilotState = radarAutoPilotEngine.state
        guard started else {
            let label = targetName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolved = (label?.isEmpty == false) ? label! : "Resident"
            return .failed(reason: "\(resolved) is not nearby to follow.")
        }
        if case .following(let id, let resolvedName, _) = radarAutoPilotEngine.state {
            return .startedFollow(targetId: id, targetName: resolvedName)
        }
        return .startedFollow(targetId: targetId, targetName: targetName ?? "Resident")
    }

    /// Stop any active AutoPilot / follow-avatar session.
    func stopFollowingAvatar() {
        radarAutoPilotEngine.stop()
        movementAutoPilotState = .idle
    }

    /// Request a resident's profile. `linkpoint_base` does not
    /// export a resident profile lookup verb yet, so this returns
    /// an explicit `.disabled(reason:)` rather than failing silently.
    @discardableResult
    func requestResidentProfile(agentId: UUID, name: String?) -> RadarActionDispatchResult {
        _ = (agentId, name)
        guard case .connected = state else {
            return .disabled(reason: "Not connected to a session.")
        }
        return .disabled(reason: RadarActionAvailability.profileMissingExportReason)
    }

    /// Mute a resident on the avatar mute list. `linkpoint_base`
    /// does not export a resident mute-list verb yet (spatial voice
    /// peer mute is separate), so this returns an explicit
    /// `.disabled(reason:)` rather than failing silently.
    @discardableResult
    func muteAvatar(agentId: UUID, name: String?) -> RadarActionDispatchResult {
        _ = (agentId, name)
        guard case .connected = state else {
            return .disabled(reason: "Not connected to a session.")
        }
        return .disabled(reason: RadarActionAvailability.muteMissingExportReason)
    }

    /// Set the waypoint from a minimap tap (§6.2, map-tap path):
    /// the tapped region-local (x, y) at the avatar's z.
    /// Same-region only — the minimap shows only the current
    /// region, so a tap can never set a cross-region waypoint.
    /// Setting replaces the old waypoint (one slot, no queue).
    @discardableResult
    func setWaypointFromMapTap(x: Double, y: Double, z: Double) -> MinimapWaypoint? {
        guard let regionHandle = minimapSnapshot?.regionHandle else { return nil }
        let newWaypoint = MinimapWaypoint(
            regionHandle: regionHandle,
            regionName: minimapSnapshot?.regionName,
            x: x, y: y, z: z,
            source: .mapTap,
            sender: nil,
            pingType: nil,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        waypoint = newWaypoint
        persistWaypoint()
        refreshMinimap()
        return newWaypoint
    }

    /// Teleport to a minimap waypoint by constructing a `SlurlDestination`
    /// from the waypoint's region name (falling back to the current region
    /// for same-region waypoints) and clamped coordinates, then delegating
    /// to `teleportToSlurlDestination(_:)`. No-op if no region name can be
    /// resolved (such as a cross-region waypoint lacking `regionName`).
    func teleportToWaypoint(_ waypoint: MinimapWaypoint) {
        let currentHandle = minimapSnapshot?.regionHandle ?? waypoint.regionHandle
        guard let destination = waypoint.slurlDestination(
            currentRegionName: minimapSnapshot?.regionName,
            currentRegionHandle: currentHandle
        ) else {
            return
        }
        teleportToSlurlDestination(destination)
    }

    /// Set the waypoint from a chat SLURL link (§6.2, chat-link
    /// path): any region. The HANDLE must arrive already resolved
    /// — the caller resolves the region name with the existing
    /// `lp_map_lookup` first (spec §12). The bridge never resolves
    /// a name here and never synthesises a teleport from
    /// `teleport(regionName, …)` (D-U79-S6). The chat screen +
    /// teleport §4 resolver do not exist on iOS yet — this
    /// function is the trigger's landing point.
    func setWaypointFromChatLink(regionName: String, regionHandle: Int64, x: Double, y: Double, z: Double) {
        waypoint = MinimapWaypoint(
            regionHandle: regionHandle,
            regionName: regionName,
            x: x, y: y, z: z,
            source: .chatLink,
            sender: nil,
            pingType: nil,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        persistWaypoint()
        refreshMinimap()
    }

    /// Clear the waypoint (§6.1): memory + file + snapshot.
    func clearWaypoint() {
        waypoint = nil
        if let account = minimapAccount {
            WaypointStore.clear(gridKey: account.gridKey, name: account.name)
        }
        refreshMinimap()
    }

    /// Persist the in-memory waypoint to the account's file
    /// (§6.6). A failed write leaves the in-memory waypoint in
    /// place — the caller keeps it and the file stays stale
    /// rather than the waypoint being dropped on a disk error.
    private func persistWaypoint() {
        guard let waypoint, let account = minimapAccount else { return }
        _ = WaypointStore.save(waypoint, gridKey: account.gridKey, name: account.name)
    }

    /// The logged-in avatar's id, from the connected state — the
    /// self row of the nearby snapshot (D-U67-9). Nil while logged
    /// out. The core session object exposes no agent-id accessor
    /// the shell can read, so the bridge's own connected state is
    /// the source — never a second login result, never a guess.
    private var selfAgentId: String? {
        if case .connected(let connected) = state { return connected.agentId }
        return nil
    }

    /// The capture-mode render decision for one avatar (spec §5,
    /// D-U67-12): the live core decision with the capture-mode
    /// override applied — mute-list HIDDEN first, then opted-out →
    /// SILHOUETTE, never self, unknown renders normally. The
    /// Filament view calls this per avatar per frame while a
    /// recording is running (U-73 capture); the live view never
    /// calls it — the live decision is untouched. Returns nil
    /// with no session, exactly like `renderDecisionFor`.
    ///
    /// TODO(first-Xcode-build): pin the `RenderDecision` case
    /// spellings (`FULL` / `IMPOSTER` / `SILHOUETTE` / `HIDDEN`,
    /// `RenderMode.kt:86-91`) against the built framework's
    /// generated header — the lowerCamelCase switch below follows
    /// the tree's established Kotlin-enum pattern
    /// (`teleportPhaseValue`), but the mapping is unverified
    /// until the first Xcode build.
    func captureRenderDecisionFor(
        id: String,
        visibilityRank: Int,
        isMuted: Bool,
        isCapturing: Bool
    ) -> LiveRenderDecision? {
        guard let live = renderDecisionFor(id: id, visibilityRank: visibilityRank) else {
            return nil
        }
        let liveDecision: LiveRenderDecision
        switch live {
        case .full: liveDecision = .full
        case .imposter: liveDecision = .imposter
        case .silhouette: liveDecision = .silhouette
        case .hidden: liveDecision = .hidden
        default: liveDecision = .hidden
        }
        let consent = nearbyRecordingConsent.first { $0.id == id }?.recordingConsent
        let isSelf = selfAgentId.map { id == $0 } ?? false
        return captureRenderDecision(
            live: liveDecision,
            recordingConsent: consent,
            isSelf: isSelf,
            isMuted: isMuted,
            isCapturing: isCapturing
        )
    }

    /// Whether this avatar's name tag is hidden in the captured
    /// frame (D-U67-15): opted-out, not self, while recording.
    /// Chat bubbles always stay — see `isChatBubbleShownInCapture`.
    func isNameTagHiddenInCaptureFor(id: String, isCapturing: Bool) -> Bool {
        let consent = nearbyRecordingConsent.first { $0.id == id }?.recordingConsent
        let isSelf = selfAgentId.map { id == $0 } ?? false
        return isNameTagHiddenInCapture(
            recordingConsent: consent, isSelf: isSelf, isCapturing: isCapturing
        )
    }

    // MARK: - Language preference (U-63, mirror cycle 24)

    /// The remembered account (grid key + avatar name) for
    /// the pre-login language rule (D-LANG-5): the last grid
    /// key + the remembered name, when a name was remembered.
    /// Nil when nothing was remembered — then the system
    /// language rules until an account logs in.
    private func rememberedLanguageAccount() -> (gridKey: String, name: String)? {
        let name = rememberedName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return (gridKey: lastGridKey, name: name)
    }

    /// The remembered account's stored preference, parsed from
    /// its per-account file — or the viewer default when there
    /// is no remembered account or no file. No session, no
    /// push: the pre-login read.
    private func rememberedLanguagePreference() -> LanguagePreferenceValue {
        guard let remembered = rememberedLanguageAccount() else {
            return .default
        }
        let text = LanguagePreferenceStore.load(
            gridKey: remembered.gridKey, name: remembered.name
        )
        return LanguagePreferenceValue.parse(text)
    }

    /// Load the logged-in account's language preference from
    /// its per-account file and push it into the core. Called
    /// once per successful login (see `finishLogin`). A missing
    /// file is not an error — the viewer defaults stand. A file
    /// the core cannot parse fails safe to the defaults (the
    /// tolerant v1 parse — a bad file can never silently lock
    /// the viewer to a language). The push is always attempted,
    /// even when the stored value is the default (no "skip if
    /// default" cleverness).
    ///
    /// A pre-login Apply may have staged a pending value with
    /// no remembered account (D-LANG-5) — it wins for the
    /// account now logging in, persists to that account's
    /// file, and clears. Login IS the next start (D-LANG-6):
    /// the inventory-name cache purge runs here, after the
    /// apply, and clears the flag.
    func loadLanguagePreference() {
        guard let account = languageAccount else { return }
        var text = LanguagePreferenceStore.load(gridKey: account.gridKey, name: account.name)
        if let pending = pendingPreLoginLanguage {
            pendingPreLoginLanguage = nil
            LanguagePreferenceStore.save(
                pending.serialize(), gridKey: account.gridKey, name: account.name
            )
            text = pending.serialize()
        }
        languagePreference = LanguagePreferenceValue.parse(text)
        guard let session else {
            languagePush = .noSession
            return
        }
        session.loadLanguagePreference(text: text)
        applyLanguagePreference()
        purgeLanguageCacheIfNeeded()
    }

    /// Push the current language preference into the core.
    /// Called once per successful login (see `finishLogin`) and
    /// on every Apply while connected. The core sets the
    /// EXT-8308 purge flag when the resolved language changes;
    /// the POST itself fires from `pushAgentLanguage` below
    /// (the core also posts on preference change / login /
    /// region change — see that function for why the shell
    /// posts too). No-op while disconnected — the stored values
    /// are re-applied at the next login.
    ///
    /// The published value is re-read from the core after the
    /// set (`languagePreferenceText()`): the core's flag is the
    /// one that counts, so the sheet's purge line shows while
    /// the flag reads 1 (D-LANG-6). The purge itself does NOT
    /// run here — it runs at the next login, in
    /// `loadLanguagePreference`.
    func applyLanguagePreference() {
        guard let session else { return }
        session.updateLanguagePreference(preference: languagePreference.toBase())
        languagePreference = LanguagePreferenceValue.parse(session.languagePreferenceText())
        pushAgentLanguage()
    }

    /// The result of an Apply in the Language section
    /// (D-LANG-3): write-then-update — the file persists
    /// FIRST, and a failed write stops before the session
    /// value changes.
    enum LanguageApplyOutcome {
        /// The file persisted and the preference applied.
        case saved
        /// The file write failed — the session value is
        /// unchanged and the sheet says so.
        case saveFailed
        /// The code is outside the picker set — never from
        /// the sheet, which only ever sends its own rows.
        case refused
    }

    /// Apply the Language section's staged values (D-LANG-3):
    /// the picker's code + the share-with-scripts toggle,
    /// behind the section's own Apply button. Write-then-
    /// update, in order: (1) persist the per-account file
    /// FIRST — a failed write surfaces the save-failed status
    /// and stops, the session value is not changed; (2) call
    /// `applyLanguagePreference`, which sets the core value
    /// (the core sets the EXT-8308 flag itself on a resolved-
    /// language change) and re-POSTs through
    /// `pushAgentLanguage` — the re-POST runs on EVERY apply,
    /// so a public-only flip reaches the grid (D-U63-C4;
    /// the core alone posts only on a resolved-language
    /// change). The picker row stays on the STORED code; the
    /// sheet re-renders live from the new resolved language
    /// (D-LANG-4), no restart.
    ///
    /// Pre-login (D-LANG-5): with a remembered account the
    /// file persists to that account's store and the next
    /// login picks it up; with no remembered account the
    /// staged value is held as pending and the next login
    /// applies it to the account that logs in. No POST is
    /// attempted without a session — the stored value is
    /// pushed at the next login.
    func applyLanguageSettings(code: String, isPublic: Bool) -> LanguageApplyOutcome {
        guard LanguageResolverValue.pickerCodes.contains(code) else { return .refused }
        let staged = LanguagePreferenceValue(
            language: code,
            languageIsPublic: isPublic,
            purgeCacheOnNextStartup: languagePreference.purgeCacheOnNextStartup
        )
        if let account = languageAccount {
            guard LanguagePreferenceStore.save(
                staged.serialize(), gridKey: account.gridKey, name: account.name
            ) else {
                return .saveFailed
            }
        } else if let remembered = rememberedLanguageAccount() {
            guard LanguagePreferenceStore.save(
                staged.serialize(), gridKey: remembered.gridKey, name: remembered.name
            ) else {
                return .saveFailed
            }
        } else {
            pendingPreLoginLanguage = staged
            languagePreference = staged
            return .saved
        }
        languagePreference = staged
        applyLanguagePreference()
        return .saved
    }

    /// The outcome of an accessibility Apply: the file
    /// persisted (`.saved`) or the write failed (`.saveFailed`
    /// — the in-memory value is unchanged then).
    enum AccessibilityApplyOutcome {
        case saved
        case saveFailed
    }

    /// The outcome of a comfort-FOV reset: applied live
    /// through the camera path (`.applied`), saved to the
    /// account's camera file for the next login
    /// (`.savedOffline`), already at Standard
    /// (`.alreadyStandard` — nothing was written), no
    /// account to save for (`.noAccount`), or the write
    /// failed (`.saveFailed`).
    enum ComfortFovOutcome {
        case applied
        case savedOffline
        case alreadyStandard
        case noAccount
        case saveFailed
    }

    /// Load this account's stored accessibility settings
    /// (U-74, mirror cycle 43): the per-account file, or
    /// the fresh-install value when no file exists (reduce
    /// motion from the iOS system setting, D-U74-10 — in
    /// memory only, no file written). A pre-login Apply
    /// may have staged a pending value with no remembered
    /// account — it wins for the account now logging in,
    /// persists to that account's file, and clears. No
    /// session push in v1 (D-A11Y-10).
    func loadAccessibilitySettings() {
        guard let account = accessibilityAccount else { return }
        if let pending = pendingPreLoginAccessibility {
            pendingPreLoginAccessibility = nil
            AccessibilitySettingsStore.save(
                pending.serialize(), gridKey: account.gridKey, name: account.name
            )
            accessibilitySettings = pending
            return
        }
        if AccessibilitySettingsStore.exists(gridKey: account.gridKey, name: account.name) {
            accessibilitySettings = AccessibilitySettingsValue.parse(
                AccessibilitySettingsStore.load(gridKey: account.gridKey, name: account.name)
            )
        } else {
            accessibilitySettings = AccessibilitySettingsValue.freshInstall()
        }
    }

    /// Replace the accessibility settings for the account:
    /// persist under the account's key (as the v1 text)
    /// FIRST — a failed write stops before the in-memory
    /// value changes (the D-LANG-3 write-then-update rule).
    /// With no account, a remembered account's file takes
    /// the value; with no remembered account either, the
    /// value is held pending for the next login. No session
    /// push in v1 — there is no base half to push to
    /// (D-A11Y-10); the file is the store.
    func applyAccessibilitySettings(_ staged: AccessibilitySettingsValue) -> AccessibilityApplyOutcome {
        if let account = accessibilityAccount {
            guard AccessibilitySettingsStore.save(
                staged.serialize(), gridKey: account.gridKey, name: account.name
            ) else {
                return .saveFailed
            }
        } else if let remembered = rememberedLanguageAccount() {
            guard AccessibilitySettingsStore.save(
                staged.serialize(), gridKey: remembered.gridKey, name: remembered.name
            ) else {
                return .saveFailed
            }
        } else {
            pendingPreLoginAccessibility = staged
            accessibilitySettings = staged
            return .saved
        }
        accessibilitySettings = staged
        return .saved
    }

    /// Load this account's stored world-input config into
    /// the shared input controller (mirror cycle 78). A
    /// missing file is not an error — the viewer defaults
    /// stand. No session push — the axes feed the world
    /// view's movement dispatch when it lands, not the core.
    func loadWorldInputSettings() {
        guard let account = worldInputAccount else { return }
        if let stored = WorldInputSettingsStore.load(
            gridKey: account.gridKey, name: account.name
        ) {
            worldInputController.updateConfig(stored)
        } else {
            worldInputController.updateConfig(.default)
        }
    }

    /// Replace the world-input config for the account:
    /// persist under the account's key FIRST — a failed
    /// write stops before the in-memory value changes (the
    /// D-LANG-3 write-then-update rule). With no account,
    /// the value updates in memory only (there is no
    /// account to file it under); the next login re-loads
    /// the stored value. Returns false when the save failed.
    @discardableResult
    func applyWorldInputConfig(_ next: WorldInputConfig) -> Bool {
        if let account = worldInputAccount {
            guard WorldInputSettingsStore.save(
                next, gridKey: account.gridKey, name: account.name
            ) else {
                return false
            }
        }
        worldInputController.updateConfig(next)
        return true
    }

    /// Replace the input remap table for the account:
    /// persist the mappings file FIRST — a failed write
    /// leaves the in-memory table unchanged. With no
    /// account, a remembered account's file takes the
    /// table; with no remembered account either, the table
    /// is held in memory only until a login binds it to an
    /// account. The effect waits on the keyboard/controller
    /// input path (O-U74-IOS-3).
    func applyRemapTable(_ staged: AccessibilityRemapTable) -> Bool {
        if let account = accessibilityAccount {
            guard AccessibilityRemapStore.save(
                staged, gridKey: account.gridKey, name: account.name
            ) else {
                return false
            }
        } else if let remembered = rememberedLanguageAccount() {
            guard AccessibilityRemapStore.save(
                staged, gridKey: remembered.gridKey, name: remembered.name
            ) else {
                return false
            }
        }
        remapTable = staged
        return true
    }

    /// Reset the active camera preset's field of view to
    /// Standard (60°, `CameraPresetValue.defaultFovRadians`)
    /// — the Accessibility sheet's comfort-FOV row
    /// (Windows spec §2.5, D-A11Y-7). When a session is
    /// live the reset goes through the existing camera
    /// path (save + apply, so the live camera follows at
    /// once); offline, the preset mirror is updated and
    /// the camera file is persisted with the Swift
    /// serialization, and the next login pushes it (the
    /// login path loads the file and calls
    /// `applyCameraPresetSettings`). Narrow is not offered
    /// until the camera-preset range pins its value
    /// (G-U74-6) — this method only ever writes Standard.
    func applyComfortFovStandard() -> ComfortFovOutcome {
        let active = cameraPresetSettings.activePreset()
        guard abs(active.fovRadians - CameraPresetValue.defaultFovRadians) >= 0.001 else {
            return .alreadyStandard
        }
        var reset = active
        reset.fovRadians = CameraPresetValue.defaultFovRadians
        if session != nil {
            return saveAndApplyCameraPreset(reset) ? .applied : .saveFailed
        }
        guard let account = cameraAccount ?? accessibilityAccount ?? rememberedLanguageAccount() else {
            return .noAccount
        }
        cameraPresetSettings = cameraPresetSettings.withCustom(reset)
        guard CameraPresetStore.save(
            cameraPresetSettings.serialize(), gridKey: account.gridKey, name: account.name
        ) else {
            return .saveFailed
        }
        return .savedOffline
    }

    /// POST the agent language to the UpdateAgentLanguage
    /// capability (U-63, official viewer's
    /// `LLAgentLanguage::update`): `{language,
    /// language_is_public}` where `language` is the grid code
    /// (first subtag) of the resolved language. Called after
    /// login and on every preference change.
    ///
    /// Why the shell posts at all, when the core already posts
    /// on preference change / login / region change
    /// (`ViewerSession.updateLanguagePreference`,
    /// `startCaps`): the core posts ONLY when the resolved
    /// language changes — flipping `language_is_public` alone
    /// never reaches the grid until the next login or region
    /// change (O-U63-3, a core-side gap, not decided here).
    /// The shell call posts the current
    /// `{language, language_is_public}` regardless of what
    /// changed, so the public flag reaches the grid on the
    /// flip. When the resolved language did change, the body
    /// is identical to the one the core just posted — the grid
    /// records the same value twice, and the POST is
    /// idempotent.
    ///
    /// The result is the UI's push state: `.noCap` when the
    /// region does not offer the cap (OpenSim 0.9.3.0 offers it
    /// once requested — U-63 live leg; checked on the core's
    /// public `capabilities` flow, the tree's established StateFlow `.value` read), `.pushed`
    /// / `.failed` from the POST. A `false` with no session
    /// error after the cap check means the POST itself failed.
    /// Caveat (O-U63-2): the cap map populates from `startCaps`
    /// after login — a preference change in the first seconds
    /// after login, before the caps arrive, reads as `.noCap`
    /// though the region may offer it; the core re-posts at
    /// login / region change either way, and the stored value
    /// is sent again at the next login.
    ///
    /// TODO(first-Xcode-build): pin the generated
    /// completion-handler shape for a Boolean-returning suspend
    /// — Kotlin Bool exports as `NSNumber?` in the handler, and
    /// the tree's only suspend precedent (connect/logout) is
    /// Unit-returning, carrying only the error. The
    /// `capabilities.value` map bridging (Kotlin
    /// `Map<String, String>` → Swift dictionary) is the same
    /// pin.
    func pushAgentLanguage() {
        guard let session else {
            languagePush = .noSession
            return
        }
        guard (session.capabilities.value_ as? [String: String])?["UpdateAgentLanguage"] != nil else {
            languagePush = .noCap
            return
        }
        languagePush = .sending
        session.updateAgentLanguage { [weak self] ok, error in
            guard let self else { return }
            Task { @MainActor in
                if error != nil {
                    self.languagePush = .failed
                } else if ok?.boolValue == true {
                    self.languagePush = .pushed
                } else {
                    self.languagePush = .failed
                }
            }
        }
    }

    /// Clear the EXT-8308 purge flag after the shell has purged
    /// the inventory-name cache. iOS has no inventory-name cache
    /// yet (no inventory UI), so the purge is a no-op that
    /// clears the flag — the view says so instead of pretending
    /// a cache was purged. When the inventory UI lands, this is
    /// where the purge runs, before the flag clears. Called
    /// ONLY from `loadLanguagePreference` — login IS the next
    /// start (D-LANG-6): the flag set by an in-session Apply
    /// survives until then, and the sheet's purge line shows
    /// while it reads 1. Never called from the Apply path.
    func purgeLanguageCacheIfNeeded() {
        guard languagePreference.purgeCacheOnNextStartup else { return }
        session?.markLanguageCachePurged()
        languagePreference = LanguagePreferenceValue(
            language: languagePreference.language,
            languageIsPublic: languagePreference.languageIsPublic,
            purgeCacheOnNextStartup: false
        )
        if let account = languageAccount {
            LanguagePreferenceStore.save(
                languagePreference.serialize(), gridKey: account.gridKey, name: account.name
            )
        }
    }

    // MARK: - Motion interpolation (U-68, mirror cycle 23)

    /// The frame-tick request (spec §5): one `lp_motion_tick()`
    /// per rendered frame, from the Filament render loop. The tick
    /// takes NO `now` argument (D-U68-7) — the core owns the clock
    /// via `animationNow()`, currently private (O-U68-3).
    ///
    /// SEAM — never a faked live tick: linkpoint-base has no U-68
    /// surface in commonMain (no MotionState, no per-frame tick,
    /// no interpolation settings, no VelocityInterpolateOn/Off
    /// messages, no time-dilation input — spec §0), so while that
    /// stands this returns `.pendingBase` with a session and ticks
    /// nothing. The Filament world view will call this once per
    /// rendered frame once the call exists; a paused tick loses
    /// nothing (the tick recomputes from MotionState each frame),
    /// and when the viewport is hidden no frame is rendered and no
    /// tick is needed. TODO(U-68 base claim): replace the
    /// `.pendingBase` branch with the core call —
    /// `session.motionTick()` / `lp_motion_tick` as the claim
    /// spells it (proposed-only, spec §8) — and return `.ticked`
    /// on `LP_OK`. The renderer reads predicted positions, never
    /// raw ones, while the tick is running; the shell keeps no
    /// second copy of the prediction and never smooths on top of
    /// the core's extrapolation.
    func requestMotionTick() -> MotionTickResult {
        guard session != nil else { return .noSession }
        return .pendingBase
    }

    /// The tick-state line the Motion Smoothing sheet shows
    /// (spec §5): honest about the seam — "No session" before
    /// login, "Waiting for the core motion tick" while the base
    /// half is unlanded, never "ticking" before a tick exists.
    var motionTickStateLabel: String {
        switch requestMotionTick() {
        case .noSession: return "No session"
        case .pendingBase: return "Waiting for the core motion tick"
        case .ticked: return "Ticking once per rendered frame"
        }
    }

    // MARK: - Asset streaming (U-69, mirror cycle 28)

    /// The streaming snapshot the Asset Streaming sheet shows
    /// (spec §3, `lp_streaming_json` proposed-only, §8.1). Nil
    /// before the first successful poll — the card shows "—",
    /// never a zero that means "measured zero" (§3.2). Stays nil
    /// while the base half is unlanded: linkpoint-base has no
    /// priority surface in commonMain (no `updatePriority` /
    /// `maxVirtualSize` / `BOOST_` hits, fetchers FIFO and
    /// priority-free, F342.6), so there is nothing to poll — the
    /// sheet says so instead of fabricating a queue. Cleared on
    /// logout with the session.
    private(set) var streamingSnapshot: StreamingSnapshot? = nil

    /// The streaming capabilities (spec §8.1
    /// `lp_streaming_capabilities_json`, proposed-only): every
    /// key false until its base half lands (the milestone-true
    /// rule). All false today — the whole priority surface is
    /// absent in commonMain.
    var streamingCapabilities: StreamingCapabilities { .noneLive }

    /// The per-frame streaming pump (spec §5.1): one
    /// `lp_streaming_tick()` per rendered frame, from the
    /// Filament render loop, beside `lp_motion_tick()` (U-68
    /// §5) — one tick, shared, no second loop, no timer, no
    /// background thread the shell starts. No `maxTimeMs`
    /// argument from the shell — the budget lives in the base
    /// claim, and the shell reads `budgetMs` back from the
    /// snapshot.
    ///
    /// SEAM — never a faked live tick: linkpoint-base has no
    /// U-69 surface in commonMain, so while that stands this
    /// returns `.pendingBase` with a session and ticks nothing.
    /// The Filament world view will call this once per rendered
    /// frame once the call exists; until the renderer exists
    /// (M3) there is no pump and no tick — the M2 card's budget
    /// row stays NOT CONNECTED (§3.1). TODO(U-69 base claim):
    /// replace the `.pendingBase` branch with the core call —
    /// `session.streamingTick()` / `lp_streaming_tick` as the
    /// claim spells it (proposed-only, spec §8.3) — and return
    /// `.ticked` on `LP_OK`. TODO(first-Xcode-build): pin the
    /// call-site shape against the landed getter.
    func requestStreamingTick() -> StreamingTickResult {
        guard session != nil else { return .noSession }
        return .pendingBase
    }

    /// The tick-state line the Asset Streaming sheet shows
    /// (spec §5.1): honest about the seam — "No session" before
    /// login, "Waiting for the core streaming tick" while the
    /// base half is unlanded, never "ticking" before a tick
    /// exists.
    var streamingTickStateLabel: String {
        switch requestStreamingTick() {
        case .noSession: return "No session"
        case .pendingBase: return "Waiting for the core streaming tick"
        case .ticked: return "Ticking once per rendered frame"
        }
    }

    /// The on-demand fetch (spec §4, `lp_streaming_fetch_now`
    /// proposed-only, §8.3): one-shot, idempotent, textures only
    /// in M3 (D-U69-7), capped at 1 of the texture gate's 2
    /// slots (D-U69-2). Contract-only in M2 — no 3D view, no prim
    /// to drop onto — so while the base half is unlanded this
    /// returns `.unsupported` and fetches nothing, never
    /// pretending the request jumped a queue that does not exist.
    /// The U-60 gate short-circuits first (T10): with
    /// `noAssetFetch` on, fetch is suppressed, not an empty
    /// queue. TODO(U-69 base claim): replace the
    /// `.unsupported` branch with the core call and return
    /// `.queued` on `LP_OK` (the idempotent repeat returns
    /// `.queued` too — no second request is made). TODO(first-Xcode-build): pin the
    /// texture-id validation against the landed action.
    func fetchTextureNow(id: String) -> OnDemandFetchResult {
        guard !id.isEmpty else { return .invalidArgument }
        guard !textModePreferences.noAssetFetch else { return .gateOn }
        guard session != nil else { return .unsupported }
        return .unsupported
    }

    // MARK: - Punctual lights (E-3)

    /// The punctual lights the shell knows in this region (E-3):
    /// the registry the renderer chunk reads per frame. Keyed by
    /// the light object's local id; the value carries the last
    /// decoded position + parameters. Empty until the feed point
    /// below is wired — see `updateLight`.
    private var lightRegistry: [Int64: LightCandidate] = [:]

    /// The fade hysteresis for the registry (E-3, mirror cycle 6):
    /// the viewer's `calcNearbyLights` UPDATE/FIND/INSERT phases plus
    /// the `setupHWLights` fade tick, over the pure resolver.
    /// `nearbyLightsFaded` is the per-frame call; the fader's
    /// state survives across frames until logout / region change.
    private let lightFader = NearbyLightFader()

    /// The Filament light-entity sync (E-3 renderer remainder,
    /// mirror cycle 19): the applied-spec tracking over the
    /// fader's per-frame output. `syncFilamentLights` is the
    /// per-frame call; the Filament view carries out the
    /// returned actions. The count below is the
    /// `WorldStats.lights` analogue, refreshed after every sync.
    let filamentLightSync = FilamentLightSync()
    /// Filament light entities currently held, for diagnostics
    /// (mirrors Android `WorldStats.lights`).
    @ObservationIgnored private(set) var filamentLightCount: Int = 0

    /// Shadow detail (design §6, E-3 spot shadows, mirror cycle
    /// 25; E-7 sun shadows, mirror cycle 40): the viewer's
    /// `RenderShadowDetail` — 0 None, 1 Sun/Moon, 2 Sun/Moon +
    /// Projectors. Default 2 (the viewer default); spot shadows
    /// run iff ≥ 2. Level 1 enables the sun's 4-split CSM
    /// (`SunShadow.swift` + `syncSunShadow` below). Global,
    /// stored in UserDefaults under `Prefs.shadowDetail`; the
    /// Shadow Detail sheet edits it (see `SpotShadowView`).
    private(set) var shadowDetail: Int = shadowDetailDefault

    /// Whether glow / bloom is on (E-5, mirror cycle 45): the
    /// viewer's `RenderGlow`, persisted globally
    /// (`GlowPreferences`, one fixed `linkpoint.glowOn` key —
    /// interim, scope UNDECIDED per O-LOD-UI-4). Published so the
    /// Glow settings sheet reads it; the Filament view reads the
    /// resolved `glowBloomOptions` + `glowPostProcessingEnabled`
    /// instead. Loaded from the global key on login success (see
    /// `finishLogin`); the stored preference survives logout —
    /// only the live binding is dropped.
    private(set) var glowOn: Bool = glowDefault

    /// The Filament bloom options the view applies (E-5): the
    /// resolved `GlowBloomOptions` from `syncGlow`, refreshed on
    /// the ~1/s environment cadence, not per frame. Nil until the
    /// first sync applies; cleared with the lights on logout.
    private(set) var glowBloomOptions: GlowBloomOptions?

    /// Whether the view is post-processed (E-5): true iff glow is
    /// on — bloom only runs inside the post chain, mirroring the
    /// viewer's `sRenderGlow` gate inside `generateGlow`. The
    /// view applies `ToneMapping.LINEAR` with it, so the
    /// display-ready in-shader colour is not tone-mapped twice.
    /// Cleared with the lights on logout.
    private(set) var glowPostProcessingEnabled: Bool = false

    /// The localIds of the spot lights casting shadows this
    /// frame — the ≤ 2 winners `syncFilamentLights` selected.
    /// Published for the Shadow Detail sheet's live count; empty
    /// while the gate is off or no spot is in range. Refreshed
    /// after every sync; cleared with the lights on logout /
    /// region change.
    private(set) var spotShadowWinners: Set<Int64> = []

    /// The sun shadow-map options the Filament view applies to
    /// the sun light (design §6, E-7 sun shadows, mirror cycle
    /// 40): the `SunShadowOptions` the view feeds to
    /// `LightManager.setShadowOptions` on the sun light's
    /// INSTANCE (never the entity int) — mapSize + the 4-cascade
    /// split fractions. Nil until the view wires the scene light
    /// into the sun-shadow sync (the O-WF-1 class) — the options
    /// are computed, never guessed — and the view must apply them
    /// ONLY when the sync says re-apply (see `syncSunShadow`).
    /// Published so the Filament view reads it per frame;
    /// refreshed on the ~1/s environment cadence, not per frame.
    /// Cleared with the lights on logout / region change.
    private(set) var sunShadowOptions: SunShadowOptions?

    /// Whether sun shadows are active as the sync sees them —
    /// the `shadowDetail ≥ 1` gate. The view issues the runtime
    /// `setShadowCaster` toggle only when this flips (see
    /// `syncSunShadow`). Published beside `sunShadowOptions`;
    /// cleared with the lights.
    private(set) var sunShadowsActive: Bool = false

    /// The sun shadow options last applied to the sun light
    /// instance, for the hysteresis re-apply rule
    /// (`sunShadowNeedsReapply`): nil until the first sync
    /// applies. The map size is part of the comparison — a
    /// map-size change re-applies unconditionally. Cleared with
    /// the lights.
    private var appliedSunShadowOptions: SunShadowOptions?

    /// The `setShadowCaster` state last issued to the sun light
    /// instance: nil until the first sync issues the toggle,
    /// which is re-issued only when the enabled state flips.
    /// Cleared with the lights.
    private var appliedSunShadowCaster: Bool?

    /// The bloom options last applied to the view, for the
    /// hysteresis re-apply rule (`syncGlow`): nil until the first
    /// sync applies. The options only move when the glow flag
    /// flips, so the apply is gated on this comparison and is not
    /// per-frame churn. Cleared with the lights on logout.
    private var appliedGlowBloom: GlowBloomOptions?

    /// Projection-texture prefetch seam (design §6, E-3
    /// projector pass, mirror cycle 29): the trunk's
    /// `WorldRenderer.syncLights` calls `gpuTextures.get(tex)`
    /// for every textured spot each frame — residency only,
    /// null while downloading / decoding / failed, retry on the
    /// next sync, no back-off (the same policy as the other
    /// binds). There is no `GpuTextures` in this shell yet, so
    /// the Filament view owns the seam: it sets this closure to
    /// return a texture's fetched width when resident, nil
    /// otherwise. Nil (the default) means no width is known and
    /// the prefetch is a no-op — the resolver stays uncalled
    /// until the view wires the provider. The view must remember
    /// the width alongside the uploaded texture (the fetcher
    /// releases decoded pixels after upload — the trunk's open
    /// flag, O-SP-2). Set by the view at startup, never by the
    /// bridge; read only on the render thread inside
    /// `syncFilamentLights`.
    var projectionTextureWidthProvider: ((UUID) -> Int?)?

    /// Fetched widths of the textured spots' projection
    /// textures, remembered per sync (the `PROJECTOR_LOD`
    /// input the material pass needs). Refreshed every
    /// `syncFilamentLights` from the provider — a texture whose
    /// width is nil this frame drops out of the map and is
    /// retried next sync. Cleared with the lights on logout /
    /// region change.
    private(set) var residentProjectorTextureWidths: [UUID: Int] = [:]

    /// The bound projector's per-frame material bind (design
    /// §6, E-3 material pass, mirror cycle 31): the
    /// `ProjectorMaterialBinding` the Filament view pushes into
    /// every cached lit and lit-masked material instance each
    /// frame (the trunk's `Materials.reproject`). Refreshed
    /// after every `syncFilamentLights` — `.unbound` when no
    /// textured spot is resident, which clears the term.
    /// Cleared with the lights on logout / region change.
    /// Published so the Filament view reads it per frame; the
    /// bound projector's light is NOT among the entities (its
    /// local id is suppressed in the sync below).
    @ObservationIgnored private(set) var projectorMaterialBinding: ProjectorMaterialBinding = .unbound

    /// The water settings the shell knows (design §6, E-4
    /// underwater bullet, mirror cycle 32): the `Env.Water`
    /// fog fields, fed by `updateWaterSettings` (the base EEP
    /// water-settings port's feed point). The defaults are
    /// `Env.DEFAULT_WATER` until the base port lands, so the
    /// fog is computed from the defaults, never guessed.
    private var waterFogSettings: WaterFogSettings = .default

    /// The water-fog per-frame material bind (design §6, E-4
    /// underwater bullet, mirror cycle 32): the
    /// `WaterFogBinding` the Filament view pushes into every
    /// cached blend (unlit transparent) and masked-lit
    /// material instance each frame (the trunk's
    /// `Materials.refog`). Refreshed after every
    /// `syncFilamentLights` — the per-sync parameters resolve
    /// from `waterFogSettings` + the scene light direction +
    /// the live eye, so the fog tracks the camera rather
    /// than the ~1/s environment cadence. The eye in the
    /// initial value is a pre-first-sync placeholder (at the
    /// water plane); the first sync replaces it with the
    /// live camera position. Cleared with the lights on
    /// logout / region change (back to the defaults +
    /// placeholder eye). Published so the Filament view reads
    /// it per frame; opaque lit / terrain / opaque unlit
    /// instances take NONE of these uniforms.
    @ObservationIgnored private(set) var waterFogBinding: WaterFogBinding = WaterFogBinding(
        parameters: .default, eye: [0, 0, WaterFog.defaultWaterHeight]
    )

    /// The PBR-glint per-sync material bind (design §6, E-4 water
    /// bullet, mirror cycle 37): the `WaterGlintBinding` the Filament
    /// view pushes into the water material instance at the ~1/s sync
    /// cadence (the trunk's `EnvironmentRenderer` glint bind). Nil
    /// until the view wires the scene light into `syncFilamentLights`
    /// (O-WF-1) — the glint is computed, never guessed — and the view
    /// must push it ONLY once the rebuilt shared `.filamat` set
    /// (O-GL-1) declares uRoughness / uReflectionLod / uSpecular.
    /// Refreshed after every `syncFilamentLights`, beside the fog
    /// bind. Cleared with the lights on logout / region change.
    @ObservationIgnored private(set) var waterGlintBinding: WaterGlintBinding?

    /// The underwater-variant per-sync material bind (design §6, E-4
    /// water bullet, mirror cycle 37): the `WaterUnderwaterBinding`
    /// the Filament view pushes into the underwater material instance
    /// — the 7 uniforms ride EVERY sync, so the swap never shows
    /// stale values (the trunk's `EnvironmentRenderer` underwater
    /// bind). Nil until the scene light is wired (O-WF-1) and the
    /// rebuilt set (O-GL-1) provides `underwater.filamat`. Cleared
    /// with the lights.
    @ObservationIgnored private(set) var waterUnderwaterBinding: WaterUnderwaterBinding?

    /// Whether the water entity currently shows the underwater
    /// variant (design §6, E-4 water bullet, mirror cycle 37): the
    /// trunk's `EnvironmentRenderer.waterUnderwater` — the view swaps
    /// the water entity's material instance to the underwater one
    /// when the eye crosses the plane (the viewer's pool selects
    /// `&gUnderWaterProgram` vs `&gWaterProgram` per frame; the
    /// trunk swaps at the ~1/s sync cadence). Published so the view
    /// swaps on the flag, not on a per-frame height test of its own.
    /// Refreshed in `syncFilamentLights`, cleared with the lights.
    @ObservationIgnored private(set) var waterUnderwater = false

    /// Feed the water settings into the shell (E-4). THE FEED
    /// POINT: the base EEP water-settings port must call this
    /// from the environment-settings path when the region's
    /// water settings arrive (with the `blurMultiplier` the
    /// pending PBR-glint chunk will need — carried, not used
    /// here). Today the base exposes no water settings, so
    /// nothing calls this yet and the defaults stand.
    /// TODO(first-Xcode-build): pin the base `Env.Water`
    /// export shape against the built framework before wiring
    /// the caller — the shape is not guessed here.
    func updateWaterSettings(_ settings: WaterFogSettings) {
        waterFogSettings = settings
    }

    /// Set the shadow detail (Settings → Shadow detail): clamped
    /// to 0...2, persisted to UserDefaults at once, published so
    /// the sheet and the next light sync see it. Takes effect on
    /// the next light sync — no restart, no re-login.
    func setShadowDetail(_ value: Int) {
        let clamped = shadowDetailClamped(value)
        shadowDetail = clamped
        UserDefaults.standard.set(clamped, forKey: Prefs.shadowDetail)
    }

    /// Set the glow flag (E-5): persists the global
    /// preference at once (a tap writes the value — there is no
    /// draft) and publishes it, so the next glow sync re-resolves
    /// the bloom options. The value is written to the single
    /// `linkpoint.glowOn` key immediately — there is no account
    /// binding to wait for.
    func setGlowOn(_ on: Bool) {
        glowOn = on
        glowPreferences = GlowPreferences(enabled: on)
        _ = GlowPreferences.save(glowPreferences)
        _ = syncGlow()
    }

    /// Sun shadow-map sync decision (design §6, E-7, mirror
    /// cycle 40): the trunk's `WorldRenderer.syncSunShadows`
    /// decision, translated — resolve the options for this
    /// sync's viewport / camera basis / light direction, then
    /// decide whether the Filament view must re-apply them
    /// and/or re-issue the caster toggle. Runs on the ~1/s
    /// environment cadence, not per frame (the caller is the
    /// environment sync, same as the trunk).
    ///
    /// `lightDirectionTowards` is
    /// `EnvironmentLight.lightDirection` — the direction
    /// TOWARDS the body — and this function negates it: the
    /// light TRAVELS the opposite way, exactly as the trunk
    /// negates `Lighting.lightDir`. `up` / `leftAxis` are the
    /// camera basis the view supplies (unit length); the
    /// defaults are the trunk's camera planes. Returns the
    /// resolved options plus the two flags the view MUST honour:
    /// apply the options iff `reapplyOptions`, issue
    /// `setShadowCaster(enabled)` iff `reapplyCaster`. The
    /// applied memories advance on THIS call, so a dropped flag
    /// loses the apply — the view must not call this speculatively.
    /// The view applies via `LightManager.setShadowOptions`
    /// (mapSize + `shadowCascades = 4` +
    /// `setCascadeSplitPositions(fractions)`) on the sun light's
    /// INSTANCE (`getInstance`, 0-guard — never the entity int),
    /// and `LightManager.setShadowCaster(instance, enabled)`.
    /// Until the Filament world view lands, the state is
    /// computed and published but no shadow map exists — the
    /// options are the contract the view consumes, not a claim
    /// of a rendered map.
    func syncSunShadow(
        viewportWidth: Int,
        viewportHeight: Int,
        nearClip: Float = sunShadowCameraNear,
        farClip: Float = sunShadowFarClip,
        cameraFar: Float = sunShadowCameraFar,
        lightDirectionTowards: CameraVec3,
        up: CameraVec3,
        leftAxis: CameraVec3,
        resolutionScale: Float = shadowResolutionScaleDefault
    ) -> (options: SunShadowOptions, reapplyOptions: Bool, reapplyCaster: Bool) {
        let enabled = sunShadowsEnabled(shadowDetail)
        let options = resolveSunShadowOptions(
            viewportWidth: viewportWidth, viewportHeight: viewportHeight,
            nearClip: nearClip, farClip: farClip, cameraFar: cameraFar,
            splitExponent: shadowSplitExponentDefault,
            lightDir: CameraVec3(
                x: -lightDirectionTowards.x,
                y: -lightDirectionTowards.y,
                z: -lightDirectionTowards.z),
            up: up, leftAxis: leftAxis, resolutionScale: resolutionScale)
        let reapplyOptions = appliedSunShadowOptions.map {
            sunShadowNeedsReapply(old: $0, new: options)
        } ?? true
        if reapplyOptions { appliedSunShadowOptions = options }
        let reapplyCaster = appliedSunShadowCaster != enabled
        if reapplyCaster { appliedSunShadowCaster = enabled }
        sunShadowOptions = options
        sunShadowsActive = enabled
        return (options, reapplyOptions, reapplyCaster)
    }

    // MARK: - Glow / bloom (E-5, mirror cycle 45)

    /// Resolve the Filament bloom options for the current glow
    /// flag and publish them for the Metal world view (the trunk's
    /// `WorldRenderer.syncGlow`, applied-options-gated, ~1/s
    /// environment cadence). The view applies, when enabled:
    /// `ToneMapping.LINEAR`, `BloomOptions` (strength /
    /// resolution / levels / threshold / ADD), and
    /// `isPostProcessingEnabled = true`; when disabled it applies
    /// bloom-disabled options and `isPostProcessingEnabled =
    /// false`, restoring the post-processing-off view. Returns the
    /// resolved options and whether the view must re-apply them.
    /// No Filament world view exists yet — the published state is
    /// the sync's decision, not a rendered bloom.
    ///
    /// TODO(first-Xcode-build): pin the Filament `BloomOptions`
    /// application against the Metal world view when it lands
    /// (the `View.setBloomOptions` / `setToneMapping` /
    /// `isPostProcessingEnabled` calls follow the trunk's
    /// `syncGlow` shape, but the Metal-side spelling is
    /// unverified until the first Filament view build).
    func syncGlow() -> (options: GlowBloomOptions, reapply: Bool) {
        let options = resolveGlowBloom(enabled: glowOn)
        let reapply = appliedGlowBloom != options
        if reapply {
            appliedGlowBloom = options
            glowBloomOptions = options
            glowPostProcessingEnabled = options.enabled
        }
        return (options, reapply)
    }

    /// Feed one light's parameters into the shell registry (E-3).
    /// THE FEED POINT: the base E-3 port must call this from the
    /// ObjectUpdate path when a PARAMS_LIGHT (0x20) block arrives
    /// (with the PARAMS_LIGHT_IMAGE (0x40) block as `image` when
    /// present) — today the base decodes only the block's presence
    /// (`SimObject.hasLight`), so nothing calls this yet and the
    /// registry stays empty on the live grid. The call is the
    /// shell-side half of the port; the core half (parse the 0x20 /
    /// 0x40 payloads in `ObjectDecoder`, expose them on
    /// `SimObject`) is a base follow-up, not this chunk. `isMoving`
    /// is the drawable-ACTIVE flag the renderer loop supplies once
    /// it exists; `isSelected` is the build floater's selection.
    /// TODO(first-Xcode-build): pin the base `SimObject.light` /
    /// `LightParams` export shapes against the built framework
    /// before wiring the caller — the shapes are not guessed here.
    /// `rotation` is the object's render rotation (world space),
    /// from the base `worldTransform` — the spot direction is
    /// rotation × (0,0,−1) (mirror cycle 19; the base exposes it
    /// as the second element of `worldTransform`). `scale` is
    /// the object's prim scale, when the Filament view has
    /// supplied it (O-SP-1, mirror cycle 31) — nil until the
    /// view wires it; a light with no scale is ineligible for
    /// the bound-projector selection.
    func updateLight(
        localId: Int64,
        position: [Double],
        params: LightParams,
        image: LightImageParams? = nil,
        isMoving: Bool = false,
        isSelected: Bool = false,
        rotation: CameraQuat = .identity,
        scale: [Double]? = nil
    ) {
        lightRegistry[localId] = LightCandidate(
            localId: localId,
            position: position,
            params: params,
            image: image,
            isMoving: isMoving,
            isSelected: isSelected,
            rotation: rotation,
            scale: scale
        )
    }

    /// Drop one light from the registry (its object was killed, or
    /// its update carried no PARAMS_LIGHT block any more). Also
    /// forgets its fade state — the shell analogue of the viewer's
    /// LIGHT-state drop in `calcNearbyLights` UPDATE.
    func removeLight(localId: Int64) {
        lightRegistry.removeValue(forKey: localId)
        lightFader.forget(localId: localId)
    }

    /// Clear the registry (logout / region change): a light never
    /// survives into a region it does not belong to. Also resets
    /// the fade state and the Filament sync (the view is torn
    /// down with the session, so the sync forgets its applied
    /// state without emitting destroys — the entities are
    /// already gone; prefer `teardownFilamentLights` while the
    /// view is still alive).
    func clearLights() {
        lightRegistry.removeAll()
        lightFader.reset()
        filamentLightSync.reset()
        filamentLightCount = 0
        spotShadowWinners = []
        sunShadowOptions = nil
        sunShadowsActive = false
        appliedSunShadowOptions = nil
        appliedSunShadowCaster = nil
        residentProjectorTextureWidths = [:]
        projectorMaterialBinding = .unbound
        waterFogBinding = WaterFogBinding(
            parameters: .default, eye: [0, 0, WaterFog.defaultWaterHeight]
        )
        waterGlintBinding = nil
        waterUnderwaterBinding = nil
        waterUnderwater = false
    }

    /// How many objects in the session's scene carry a light block
    /// (E-3 presence only): reads the core's scene store through
    /// `session.scene.snapshot()` and counts `SimObject.hasLight`.
    /// This is the one light fact the base exposes today — the
    /// parameters themselves are NOT in the core yet (see
    /// `updateLight`), so this count can exceed
    /// `lightRegistry.count` until the base E-3 port lands.
    /// TODO(first-Xcode-build): pin `ViewerSession.scene`,
    /// `SceneStore.snapshot()`, and `SimObject.hasLight` against
    /// the built framework — the animesh section's
    /// `session.animesh.snapshot()` is the export precedent.
    func lightBearingObjectCount() -> Int {
        guard let session else { return 0 }
        return session.scene.snapshot().filter { $0.hasLight }.count
    }

    /// The lights for this frame (E-3): the pure
    /// `selectNearbyLights` resolver over the registry, closest
    /// first. `cameraPosition` is the renderer's camera in world
    /// space (Z up); `farClip` is `RenderFarClip`; `deferred`
    /// selects the uncapped deferred set vs the 6-closest
    /// non-deferred set. This is the un-faded snapshot — the
    /// renderer reads `nearbyLightsFaded` per frame instead (same
    /// selection, with the viewer's fade hysteresis applied); this
    /// stays as the stateless selection for tests and for callers
    /// that do not keep frame state.
    func nearbyLights(
        cameraPosition: [Double],
        farClip: Double,
        deferred: Bool,
        localLightCount: Int = localLightCountDefault
    ) -> [NearbyLight] {
        selectNearbyLights(
            candidates: Array(lightRegistry.values),
            cameraPosition: cameraPosition,
            farClip: farClip,
            deferred: deferred,
            localLightCount: localLightCount
        )
    }

    /// The lights for this frame WITH fade hysteresis (E-3,
    /// mirror cycle 6): `NearbyLightFader.update` over the registry
    /// — the viewer's `calcNearbyLights` + `setupHWLights` fade
    /// model (`LIGHT_FADE_TIME` 0.2 s; see `LightFade.swift`).
    /// One call per rendered frame; `frameInterval` is seconds
    /// since the last frame (the `gFrameIntervalSeconds`
    /// analogue — CADisplayLink dt, no default: a guessed clock
    /// would silently mistime every fade). Each returned light
    /// carries its frame visibility, with colour / intensity
    /// already multiplied by it; new lights are invisible on
    /// their first frame and fully visible 0.2 s later. The
    /// renderer chunk turns each `FadedNearbyLight` into a Filament
    /// point/spot light entity (that step is the renderer
    /// remainder, not this chunk).
    func nearbyLightsFaded(
        cameraPosition: [Double],
        farClip: Double,
        deferred: Bool,
        frameInterval: Double,
        localLightCount: Int = localLightCountDefault
    ) -> [FadedNearbyLight] {
        lightFader.update(
            candidates: Array(lightRegistry.values),
            cameraPosition: cameraPosition,
            farClip: farClip,
            deferred: deferred,
            frameInterval: frameInterval,
            localLightCount: localLightCount
        )
    }

    /// The Filament light entities for this frame (E-3 renderer
    /// remainder, mirror cycle 19; spot shadows mirror cycle 25;
    /// projector prefetch mirror cycle 29; material pass mirror
    /// cycle 31; water fog mirror cycle 32): the trunk's `WorldRenderer.syncLights`, as the
    /// shell-side decision. Ticks the fader every frame (lights
    /// tick every frame, not on the 500 ms object cadence),
    /// resolves the faded set to Filament specs, prefetches each
    /// textured spot's projection texture through
    /// `projectionTextureWidthProvider` (residency only — a
    /// resident width is remembered in
    /// `residentProjectorTextureWidths` and the texture marked
    /// used-this-frame; nil retries next sync), selects the
    /// bound projector (the first resident textured spot in
    /// selection order — `selectBoundProjector`), suppresses
    /// its Filament entity (its light IS the material-side
    /// `postLighting` term — see `projectorMaterialBinding`),
    /// selects the ≤ 2 spot shadow winners per frame
    /// (`selectSpotShadowLights`, gated on `shadowDetail` ≥ 2,
    /// the bound projector excluded — `spotShadowWinners` is
    /// refreshed with them), refreshes `waterFogBinding` (the
    /// per-frame refog bind, E-4 mirror cycle 32 — the
    /// per-sync fog parameters + the live eye, pushed by the
    /// view into blend + masked-lit instances only), and
    /// reconciles them against the
    /// applied specs — only what moved is re-issued, and a
    /// shadow-slot flip rebuilds the entity (Filament 1.53.4 has
    /// no `setCastShadows`). The Filament view carries out the
    /// returned actions in order (create with
    /// `intensityCandela × visibility` and
    /// `castShadows(castsShadow)`; reissue; intensity-only on a
    /// fade tick; destroy) and pushes `projectorMaterialBinding`
    /// into every cached lit and lit-masked material instance.
    /// `cameraAt` is the view's lookAt direction (target −
    /// camera position, normalised — the Android trunk computes
    /// it the same way); the `[0, 0, -1]` default (looking down
    /// −Z) is the test-vector convention for callers with no
    /// camera yet. `lightDirectionZ` is the scene light
    /// direction's z (design §6, E-4 water fog, mirror cycle
    /// 32): it feeds `waterFogKS = 1 / max(lightDir.z, 0.3)`
    /// for the per-frame fog bind — the Filament view passes
    /// the scene light's z when it wires `EnvironmentLight`
    /// (O-WF-1); the 0.85 default is the trunk's
    /// `Materials.kt` default `fogKS = 1.0/0.85`, not a
    /// physical constant. `lightDiffuse` / `lightDirection` /
    /// `surfaceAmbient` are the scene light's colour, direction and
    /// ambient (the `EnvironmentLight` resolve — the view passes them
    /// when it wires it, O-WF-1); all three nil means the glint +
    /// underwater bindings stay unbound (nil), never computed from a
    /// guessed light. `deferred` is true for the Filament forward+
    /// path (the uncapped 256 set — the trunk passes `deferred
    /// = true`); `farClip` is `RenderFarClip` (256). Returns
    /// the actions; `filamentLightCount` is refreshed as the
    /// `WorldStats.lights` analogue. The registry is empty until
    /// the base E-3 port lands, so today this returns [] — the
    /// sync is verified by test vectors, not by a live light leg.
    @discardableResult
    func syncFilamentLights(
        cameraPosition: [Double],
        cameraAt: [Double] = [0, 0, -1],
        farClip: Double = lightFarClip,
        frameInterval: Double,
        deferred: Bool = true,
        localLightCount: Int = localLightCountDefault,
        lightDirectionZ: Double = WaterFog.defaultLightDirectionZ,
        lightDiffuse: [Double]? = nil,
        lightDirection: [Double]? = nil,
        surfaceAmbient: [Double]? = nil
    ) -> [FilamentLightSyncAction] {
        let faded = nearbyLightsFaded(
            cameraPosition: cameraPosition,
            farClip: farClip,
            deferred: deferred,
            frameInterval: frameInterval,
            localLightCount: localLightCount
        )
        let specs = resolveFilamentLights(faded: faded)
        // Projector prefetch (design §6, E-3 projector pass,
        // mirror cycle 29): the trunk's `WorldRenderer.syncLights`
        // prefetches each textured spot's projection texture so
        // the material-side `postLighting` term can bind it when
        // resident. A resident width marks the texture
        // used-this-frame (eviction protection, the trunk's
        // `HashMap` hit) and is remembered for the material pass;
        // a nil width drops the texture from the map and is
        // retried on the next sync — the same no-back-off policy
        // as the other binds. The provider is nil until the
        // Filament view wires it, so today this loop is a no-op.
        // Residency is remembered here so the bound-projector
        // resolve below (and the width it needs for
        // PROJECTOR_LOD) costs no second fetch.
        for spec in specs {
            guard let tex = spec.projectionTexture else { continue }
            if let width = projectionTextureWidthProvider?(tex) {
                residentProjectorTextureWidths[tex] = width
                markTextureUsed(id: tex)
            } else {
                residentProjectorTextureWidths.removeValue(forKey: tex)
            }
        }
        // The bound projector (design §6, E-3 material pass,
        // mirror cycle 31): the FIRST textured spot in selection
        // (closest-first) order whose texture is resident. A
        // candidate needs its image + rotation + prim scale from
        // the registry — a light with no image or no scale is
        // not a candidate (O-SP-1: the view supplies the scale;
        // never a guessed default). Its Filament entity is
        // suppressed below — the light IS the material term —
        // and it is excluded from the spot shadow slots: no
        // shadow map exists for a suppressed entity, and the
        // next spots still win shadows.
        let projectorCandidates: [ProjectorCandidate] = specs.compactMap { spec in
            guard spec.isSpot, spec.projectionTexture != nil else { return nil }
            guard let entry = lightRegistry[spec.localId],
                  let image = entry.image,
                  let scale = entry.scale else { return nil }
            return ProjectorCandidate(
                spec: spec, image: image,
                rotation: entry.rotation, scale: scale
            )
        }
        let boundProjector = selectBoundProjector(
            candidates: projectorCandidates
        ) { residentProjectorTextureWidths[$0] }
        let shadowWinners = selectSpotShadowLights(
            specs: specs,
            camera: cameraPosition,
            cameraAt: cameraAt,
            shadowDetail: shadowDetail,
            excludingLocalId: boundProjector?.localId
        )
        let actions = filamentLightSync.sync(
            specs: specs,
            faded: faded,
            shadowWinners: shadowWinners,
            suppressedLocalId: boundProjector?.localId
        )
        let nextLightCount = filamentLightSync.lightsCount
        if filamentLightCount != nextLightCount {
            filamentLightCount = nextLightCount
        }
        // Bind (or unbind) the projector into the lit materials
        // — nil when no textured spot is resident, which clears
        // the term. The view pushes this into every cached lit
        // and lit-masked instance each frame.
        let nextProjectorBinding: ProjectorMaterialBinding
        if let bound = boundProjector {
            nextProjectorBinding = ProjectorMaterialBinding(
                projector: bound, texture: bound.texture
            )
        } else {
            nextProjectorBinding = .unbound
        }
        if projectorMaterialBinding != nextProjectorBinding {
            projectorMaterialBinding = nextProjectorBinding
        }
        // Water fog (design §6, E-4 underwater bullet, mirror
        // cycle 32): push the per-sync fog parameters + the
        // live eye position into every blend / masked-lit
        // instance, every frame — the trunk's
        // `WorldRenderer.syncLights` calls `materials.refog`
        // here, after the projector bind. The fog's eye terms
        // (e0, the ray–plane entry) move with the camera, so
        // the ~1/s environment cadence would lag them. The
        // view pushes this binding ONLY into blend +
        // masked-lit instances — opaque lit / terrain /
        // opaque unlit take none (the viewer fogs no opaque
        // object directly).
        let fogParameters = WaterFogParameters(
            fogColor: waterFogSettings.fogColor,
            fogDensity: waterFogSettings.fogDensity,
            fogMod: waterFogSettings.fogMod,
            waterHeight: waterFogSettings.waterHeight,
            lightDirectionZ: lightDirectionZ,
            eyeZ: cameraPosition[2]
        )
        let nextWaterFogBinding = WaterFogBinding(
            parameters: fogParameters,
            eye: cameraPosition
        )
        if waterFogBinding != nextWaterFogBinding {
            waterFogBinding = nextWaterFogBinding
        }
        // PBR glint + underwater variant (design §6, E-4 water
        // bullet, mirror cycle 37): the trunk's
        // `EnvironmentRenderer` glint bind + the eye-crossing swap,
        // after the fog bind. The glint needs the full scene light
        // (`lightDiffuse` / `lightDirection` — the view passes the
        // `EnvironmentLight` resolve when it wires it, O-WF-1); with
        // no light the bindings stay unbound (nil), never computed
        // from a guessed light. The underwater uniforms ride every
        // sync so the swap never shows stale values, and the flag
        // flips only when the eye crosses the plane — the view swaps
        // the water entity's material instance on the flag. The view
        // must push the glint uniforms ONLY into the water instance
        // and the underwater uniforms ONLY into the underwater
        // instance, and ONLY once the rebuilt shared `.filamat` set
        // (O-GL-1) declares them.
        let nextWaterGlintBinding: WaterGlintBinding?
        let nextWaterUnderwaterBinding: WaterUnderwaterBinding?
        if let lightDiffuse, let lightDirection, let surfaceAmbient {
            let glintParameters = WaterGlintParameters(
                blurMultiplier: waterFogSettings.blurMultiplier,
                lightDiffuse: lightDiffuse,
                lightDirection: lightDirection
            )
            nextWaterGlintBinding = WaterGlintBinding(parameters: glintParameters)
            nextWaterUnderwaterBinding = WaterUnderwaterBinding(
                fogParameters: fogParameters,
                eye: cameraPosition,
                surfaceAmbient: surfaceAmbient,
                lightColor: lightDiffuse
            )
        } else {
            nextWaterGlintBinding = nil
            nextWaterUnderwaterBinding = nil
        }
        if waterGlintBinding != nextWaterGlintBinding {
            waterGlintBinding = nextWaterGlintBinding
        }
        if waterUnderwaterBinding != nextWaterUnderwaterBinding {
            waterUnderwaterBinding = nextWaterUnderwaterBinding
        }
        let nextWaterUnderwater = WaterFog.cameraUnderWater(
            eyeZ: cameraPosition[2], waterHeight: waterFogSettings.waterHeight
        )
        if waterUnderwater != nextWaterUnderwater {
            waterUnderwater = nextWaterUnderwater
        }
        // The authoritative winner set is the selection itself —
        // the actions alone would lose winners that kept their
        // slot (no create emitted for them). The bound projector
        // is excluded: no shadow map exists for it.
        if spotShadowWinners != shadowWinners {
            spotShadowWinners = shadowWinners
        }
        return actions
    }

    /// Destroy every Filament light entity (region change, while
    /// the view is still alive): a light never survives into a
    /// region it does not belong to. Returns the destroy actions
    /// in local-id order; the view carries them out. The fader
    /// and registry are NOT cleared here — the caller clears
    /// those separately (`clearLights`) once the region's new
    /// objects arrive.
    @discardableResult
    func teardownFilamentLights() -> [FilamentLightSyncAction] {
        let actions = filamentLightSync.teardown()
        filamentLightCount = 0
        return actions
    }

    // MARK: - GPU texture eviction (design §6, mirror cycle 8)

    /// Called once per rendered frame (mirrors Android
    /// `GpuTextures.beginFrame`): advances the store's frame
    /// counter and clears the used-this-frame set, so a burst of
    /// arrivals does not stall one frame. The renderer chunk calls
    /// this from its per-frame loop; `frameInterval` is NOT taken
    /// here (the eviction policy needs no clock — only the frame
    /// counter — unlike the E-3 fade, which does).
    func beginTextureFrame() {
        textureStore.beginFrame()
        refreshTextureDiagnostics()
    }

    /// Mark a texture used this frame — called when it is bound
    /// for a draw. A texture used this frame is never evicted.
    func markTextureUsed(id: UUID) {
        textureStore.markUsed(id: id)
    }

    /// Record an upload and evict least-recently-used textures not
    /// used this frame until admitting it fits the budget
    /// (mirrors Android `GpuTextures.get`'s upload path). `levelSizes`
    /// are the byte sizes of the decoded texture's RGBA8 mip levels,
    /// base level first. Returns the evicted ids, oldest-used
    /// first — the renderer destroys the Filament texture for each
    /// (TODO, first Filament view: no Filament texture exists in
    /// this shell yet, so today the ids are accounting-only and the
    /// return value is what the test vectors pin). A single texture
    /// larger than the whole budget is still admitted, after
    /// evicting everything else eligible.
    @discardableResult
    func noteTextureUpload(id: UUID, levelSizes: [Int]) -> [UUID] {
        let evicted = textureStore.noteUpload(id: id, levelSizes: levelSizes)
        refreshTextureDiagnostics()
        return evicted
    }

    /// iOS-only additional trigger: evict everything not used this
    /// frame. Called from the `didReceiveMemoryWarning` observer
    /// registered in `init` — the OS is telling us memory is
    /// scarce, so the budget rule is not the binding constraint any
    /// more. Textures used this frame stay (they are on screen
    /// now); everything else goes, and the next frame re-uploads
    /// on demand through the fetcher. Returns the evicted ids.
    /// Never starts background texture work.
    @discardableResult
    func evictTexturesForMemoryWarning() -> [UUID] {
        let evicted = textureStore.evictAllUnusedThisFrame()
        refreshTextureDiagnostics()
        return evicted
    }

    /// Drop all texture accounting (logout): a texture never
    /// survives into a region it does not belong to. (The Filament
    /// destroy for each held id is the renderer remainder's, as in
    /// `noteTextureUpload`.)
    func clearTextures() {
        textureStore.clear()
        refreshTextureDiagnostics()
    }

    /// Refresh the published texture diagnostics from the store.
    private func refreshTextureDiagnostics() {
        textureCount = textureStore.textureCount
        textureBytesUsed = textureStore.textureBytesUsed
    }

    // MARK: - Mesh LOD (design §6, mirror cycle 13)

    /// The LOD key the renderer draws for an object at `distance`
    /// metres with the given scale — the one-call selection form,
    /// mirroring Android `WorldRenderer`'s per-frame
    /// `selectLodName` call (distance from the camera, radius
    /// 0.5·|scale|, the trunk choice — the viewer's `mLODScaleBias`
    /// is unmodelled). No hysteresis: the same thresholds apply
    /// both directions, so approach rebuilds at a higher LOD and
    /// retreat drops it as soon as the detail changes.
    func selectMeshLod(distance: Float, scaleX: Float, scaleY: Float, scaleZ: Float) -> String {
        meshLodStore.selectLodName(
            distance: distance, scaleX: scaleX, scaleY: scaleY, scaleZ: scaleZ,
            lodFactor: lodFactor)
    }

    /// Start (or join) the download for a mesh asset. Returns true
    /// when a download must start now — the renderer calls this
    /// every frame for visible meshes; it is cheap once started.
    /// The actual download/decode is the base's (`LlMesh.decode`,
    /// preferred-first order) once the XCFramework exposes it; until
    /// then the store records the request and the feed point fills
    /// it through `noteMeshDownloaded` / `noteMeshDecoded`
    /// (TODO(first-Xcode-build)).
    @discardableResult
    func requestMeshLod(id: UUID) -> Bool {
        let started = meshLodStore.request(id: id)
        refreshMeshLodDiagnostics()
        return started
    }

    /// The decoded mesh at the requested LOD if it has arrived, nil
    /// while pending, failed or unavailable. A requested LOD the
    /// asset does not carry falls back to the highest decoded LOD
    /// available for that id.
    func peekMeshLod(id: UUID, preferredLod: String? = nil) -> DecodedMeshRecord? {
        meshLodStore.peek(id: id, preferredLod: preferredLod)
    }

    /// Record that the raw asset bytes for an id have landed (one
    /// download per id, however many LODs are decoded from it).
    /// Feed point for the base's mesh fetch, once exposed.
    func noteMeshDownloaded(id: UUID) {
        meshLodStore.noteDownloaded(id: id)
        refreshMeshLodDiagnostics()
    }

    /// Record a decoded LOD for an id (the feed point calls this
    /// with the base's decode result).
    func noteMeshDecoded(id: UUID, lod: String, record: DecodedMeshRecord) {
        meshLodStore.noteDecoded(id: id, lod: lod, record: record)
        refreshMeshLodDiagnostics()
    }

    /// Record a mesh failure for an id: a download failure (pass
    /// `lod: nil`) or a per-LOD decode failure (pass the LOD).
    func noteMeshFailed(id: UUID, lod: String? = nil, error: Error) {
        meshLodStore.noteFailed(id: id, lod: lod, error: error)
        refreshMeshLodDiagnostics()
    }

    /// The first recorded failure for a mesh id, or nil when
    /// nothing for this id has failed yet.
    func meshLodFailure(id: UUID) -> Error? {
        meshLodStore.failure(id: id)
    }

    /// Drop all mesh LOD state (logout): a mesh never survives
    /// into a region it does not belong to. (The Filament destroy
    /// for each held mesh is the renderer remainder's.)
    func clearMeshLods() {
        meshLodStore.clear()
        refreshMeshLodDiagnostics()
    }

    // MARK: - Water-prim mesh/sculpt supply (mirror cycle 104)

    /// Start (or join) the fetch for a marked mesh/sculpt prim's
    /// asset. Returns true when a fetch must start now — the world
    /// view calls this every sync for visible mesh/sculpt prims; it
    /// is cheap once started. The base's `LlMesh.decode` /
    /// `Sculpt.build` supply the faces through
    /// `noteWaterPrimMeshSupplied` (TODO(first-Xcode-build)).
    @discardableResult
    func requestWaterPrimMesh(assetId: UUID) -> Bool {
        waterPrimMeshSupply.request(assetId: assetId)
    }

    /// The triangulated `PrimMesh` for a sculpt asset id if its faces
    /// have arrived, nil while the asset is still downloading, failed or
    /// unavailable — the world view returns no supply for that prim
    /// this sync and it is planned on a later sync.
    func peekWaterPrimMesh(assetId: UUID) -> PrimMesh? {
        waterPrimMeshSupply.peekTriangulated(assetId: assetId)
    }

    /// Record the decoded `PrimMesh` faces for a sculpt asset id (the
    /// feed point calls this with the base's LlMesh decode /
    /// Sculpt.build result).
    func noteWaterPrimMeshSupplied(assetId: UUID, mesh: PrimMesh) {
        waterPrimMeshSupply.noteSupplied(assetId: assetId, mesh: mesh)
    }

    /// Record a fetch or decode failure for a sculpt asset id. The id
    /// stays failed until the supply is cleared — a failed sculpt
    /// never blocks the sync loop.
    func noteWaterPrimMeshFailed(assetId: UUID) {
        waterPrimMeshSupply.noteFailed(assetId: assetId)
    }

    /// Drop all water-prim mesh supply state (logout / region leave).
    func clearWaterPrimMeshSupply() {
        waterPrimMeshSupply.clear()
    }

    /// Refresh the published mesh LOD diagnostics from the store.
    private func refreshMeshLodDiagnostics() {
        meshLodCount = meshLodStore.decodedCount
        meshLodFailedCount = meshLodStore.failedCount
    }

    // MARK: - LOD UI preferences (design §6, mirror cycle 14)

    /// Apply a full LOD preferences value: the live fields the
    /// resolver and the overlay read. Called once per successful
    /// login (see `finishLogin`) and on every preference edit while
    /// connected. Takes effect on the next frame — no relog, no
    /// rebuild. The C-ABI calls (`lp_set_lod_factor`,
    /// `lp_set_draw_distance`) do not exist yet — the shell owns
    /// the values today and the renderer reads them through
    /// `lodFactor` / `drawDistance` (TODO(first-Xcode-build)).
    func applyLodPreferences(_ preferences: LodPreferences) {
        let clamped = preferences.clamped()
        lodFactor = clamped.lodFactor
        drawDistance = clamped.drawDistance
        showLodDebug = clamped.showLodDebug
    }

    /// Replace the LOD preferences for the logged-in account:
    /// synchronize `lodFactor` and `drawDistance` into
    /// `graphicsRenderPreferences` (single source of truth), persist
    /// both stores under the account's key, and apply. Backward-
    /// compatible entry point for callers outside `GraphicsSettingsView`.
    func updateLodPreferences(_ preferences: LodPreferences) {
        let clamped = preferences.clamped()
        let renderChanged =
            abs(graphicsRenderPreferences.lodFactor - clamped.lodFactor) > 0.0001
            || Int(graphicsRenderPreferences.drawDistanceMeters.rounded()) != clamped.drawDistance
        if renderChanged {
            var updatedGraphics = graphicsRenderPreferences
            updatedGraphics.lodFactor = clamped.lodFactor
            updatedGraphics.drawDistanceMeters = Float(clamped.drawDistance)
            let clampedGraphics = updatedGraphics.clamped()
            graphicsRenderPreferences = clampedGraphics
            if let account = graphicsRenderAccount {
                clampedGraphics.save(gridKey: account.gridKey, name: account.name)
            }
            armAdaptiveQuality()
        }
        applyLodPreferences(clamped)
        if let account = lodAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
    }

    /// Set the `RenderVolumeLODFactor`: clamped to 0.01–4.0 (the
    /// 4.0 cap is a Linkpoint choice until MAX_LOD_FACTOR is pinned
    /// — O-LOD-UI-1, never presented as viewer parity). Persisted
    /// under the logged-in account and applied on the next frame.
    func setLodFactor(_ factor: Float) {
        updateLodPreferences(LodPreferences(
            lodFactor: factor,
            drawDistance: drawDistance,
            showLodDebug: showLodDebug
        ))
    }

    /// Restore the viewer's `RenderVolumeLODFactor` default (1.0).
    func resetLodFactor() {
        setLodFactor(LodPreferences.defaultLodFactor)
    }

    /// Set the draw distance in metres: clamped to 16–512 m (the
    /// range is a Linkpoint choice until pinned — G-LOD-9).
    /// Persisted under the logged-in account and applied on the
    /// next frame. Draw distance is NOT lodFactor (K-LOD-2).
    func setDrawDistance(_ metres: Int) {
        updateLodPreferences(LodPreferences(
            lodFactor: lodFactor,
            drawDistance: metres,
            showLodDebug: showLodDebug
        ))
    }

    /// Show or hide the LOD debug overlay. Shell-side state — the
    /// overlay is a shell rendering choice over renderer data, not
    /// a renderer mode, so there is no `lp_set_lod_debug` action.
    /// Telemetry verbosity does NOT toggle it (spec §4.1).
    func setShowLodDebug(_ show: Bool) {
        updateLodPreferences(LodPreferences(
            lodFactor: lodFactor,
            drawDistance: drawDistance,
            showLodDebug: show
        ))
    }

    /// The current LOD preferences value, for the settings UI.
    var currentLodPreferences: LodPreferences {
        LodPreferences(lodFactor: lodFactor, drawDistance: drawDistance, showLodDebug: showLodDebug)
    }

    // MARK: - Streaming cache (mirror cycle 75)

    /// Build this account's cache manager + streaming
    /// controller from the stored preferences (login hook):
    /// the per-account root is Caches/LinkpointCache/
    /// <accountKey>/, the total limit is the stored one (0
    /// when caching is disabled globally), and the per-bucket
    /// flags are applied before any fetcher can meet the
    /// network. The streaming bucket's bytes are the
    /// controller-owned segment cache, counted through the
    /// manager's external providers (D75.2).
    func loadCachePreferences(gridKey: String, name: String) {
        let prefs = CachePreferences.load(gridKey: gridKey, name: name)
        cacheAccount = (gridKey: gridKey, name: name)
        cachePreferences = prefs
        let key = CacheDirectory.accountKey(gridKey: gridKey, name: name)
        let root = CacheDirectory.rootURL(accountKey: key)
        // The controller is built AFTER the manager so its
        // limits are the manager's bucket limits (streaming
        // 25%, downloads 10% of the total) — one source of
        // truth, not a second copy of the weight split. The
        // closures capture the local, so they see the
        // controller once it is assigned below.
        var controller: StreamingCacheController?
        let initialBucketEnabled = Dictionary(
            uniqueKeysWithValues: CacheBucket.allCases.map { ($0, prefs.isBucketEnabled($0)) }
        )
        let manager = AssetCacheManager(
            rootDir: root,
            totalLimitBytes: prefs.isEnabled
                ? Int64(prefs.totalLimitMb) * AssetCacheManager.bytesPerMib
                : 0,
            bucketEnabled: initialBucketEnabled,
            externalBytesProvider: { bucket in
                guard bucket == .streaming else { return 0 }
                return controller?.streamingBytesUsed() ?? 0
            },
            externalEntryCountProvider: { bucket in
                guard bucket == .streaming else { return 0 }
                return controller?.streamingCache?.entryCount() ?? 0
            },
            externalClearer: { bucket in
                guard bucket == .streaming else { return }
                controller?.clearStreamingCache()
            })
        controller = StreamingCacheController(
            rootDir: root,
            streamingLimitBytes: manager.bucketLimitBytes(.streaming),
            downloadsLimitBytes: manager.bucketLimitBytes(.downloads),
            streamingEnabled: prefs.isEnabled && prefs.isBucketEnabled(.streaming),
            downloadsEnabled: prefs.isEnabled && prefs.isBucketEnabled(.downloads))
        streamingCacheController = controller
        cacheManager = manager
        refreshCacheOverview()
        // Background asset cache engine (mirror cycle 120): the
        // writer + monitor + avatar prefetcher over the manager
        // just built. A previous engine (re-login) is stopped
        // first — its hooks detach from the old manager's caches.
        backgroundCacheEngine?.stop()
        let engine = BackgroundAssetCacheEngine(cacheManager: manager) { [weak self, weak manager] overview in
            // The monitor timer fires on a utility queue with a precomputed
            // CacheOverview; hop to @MainActor and assign directly without
            // recomputing manager.overview() on the main thread.
            Task { @MainActor [weak self, weak manager] in
                guard let self, let manager else { return }
                self.cacheOverviewCoordinator.publishPrecomputed(
                    overview,
                    from: manager,
                    isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
                    apply: { [weak self] value in self?.cacheOverview = value }
                )
            }
        }
        engine.start()
        engine.startAvatarPrefetcher(
            sceneProvider: { [weak self] in self },
            selfIdProvider: { [weak self] in self?.selfId },
            hooks: AvatarPrefetchHooks(
                requestMesh: { [weak self] id in _ = self?.requestMeshLod(id: id) },
                requestMaterial: { _ in /* No material fetch path in the bridge yet — TODO(first-Xcode-build). */ },
                peekMaterial: { _ in nil },
                requestTextureMip: { _, _ in /* No shell-side texture request path yet — base follow-up F120-B2; when it lands, forward (id, 128) to base TextureFetcher.requestMip — the avatar prefetch never requests full resolution (mirror cycle 136, trunk AVATAR_PRELOAD_MIP_DIM). */ },
                requestSculpt: { [weak self] id in _ = self?.requestMeshLod(id: id) },
                requestAnim: { _ in /* No animation-asset fetch path in the bridge yet — TODO(first-Xcode-build). */ }
            )
        )
        backgroundCacheEngine = engine
    }

    /// Refresh the published cache overview from the manager
    /// (the Cache sheet's Refresh button + the sheet's
    /// onAppear) on a background utility task so `@MainActor`
    /// never blocks on filesystem or cache locks. Overlapping
    /// requests are coalesced with a sequence counter so older
    /// snapshots cannot overwrite newer ones. A nil manager
    /// leaves the overview nil — the sheet shows "—", never
    /// zeros, before login.
    func refreshCacheOverview() {
        cacheOverviewCoordinator.refresh(
            manager: cacheManager,
            isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
            apply: { [weak self] value in self?.cacheOverview = value }
        )
    }

    /// The current cache preferences value, for the settings UI.
    var currentCachePreferences: CachePreferences { cachePreferences }

    /// Replace the cache preferences for the logged-in account:
    /// persist under the account's key and apply. The settings
    /// UI calls this; until it lands, the viewer defaults stand.
    func updateCachePreferences(_ preferences: CachePreferences) {
        let clamped = preferences.clamped()
        cachePreferences = clamped
        if let account = cacheAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
        guard let manager = cacheManager else { return }
        manager.setTotalLimitBytes(clamped.isEnabled
            ? Int64(clamped.totalLimitMb) * AssetCacheManager.bytesPerMib
            : 0)
        for bucket in CacheBucket.allCases {
            manager.setBucketEnabled(bucket, enabled: clamped.isBucketEnabled(bucket))
        }
        streamingCacheController?.reconfigure(
            newRootDir: manager.rootDirectory(),
            newStreamingLimitBytes: manager.bucketLimitBytes(.streaming),
            newDownloadsLimitBytes: manager.bucketLimitBytes(.downloads),
            newStreamingEnabled: clamped.isEnabled && clamped.isBucketEnabled(.streaming),
            newDownloadsEnabled: clamped.isEnabled && clamped.isBucketEnabled(.downloads))
        refreshCacheOverview()
    }

    /// Set the total cache limit in MiB: clamped to 256–
    /// 102,400 MiB by `CachePreferences.clamped()`. Persisted
    /// under the logged-in account and applied to the manager
    /// immediately — no relog, no rebuild.
    func setCacheTotalLimitMb(_ limitMb: Int) {
        var prefs = cachePreferences
        prefs.totalLimitMb = limitMb
        updateCachePreferences(prefs)
    }

    /// Enable or disable the whole disk cache (iOS addition —
    /// the trunk has per-bucket toggles only): disabling
    /// applies a 0-byte total limit, so every bucket refuses
    /// puts; re-enabling restores the stored limit. The stored
    /// limit itself is never overwritten by the toggle.
    func setCacheEnabled(_ enabled: Bool) {
        var prefs = cachePreferences
        prefs.isEnabled = enabled
        updateCachePreferences(prefs)
    }

    // MARK: - Asset upload (mirror cycle 120)

    /// True when the session is connected AND the region offers
    /// the `NewFileAgentInventory` capability (trunk
    /// `ViewerSession.hasUploadCapability()`). The studio's
    /// Upload button is disabled while this is false — and the
    /// verbs below still fail closed if the capability vanishes
    /// between the check and the call.
    var hasUploadCapability: Bool {
        guard case .connected = state, let session else { return false }
        guard let caps = session.capabilities.value_ as? [String: String] else { return false }
        guard let url = caps["NewFileAgentInventory"], !url.isEmpty else { return false }
        return true
    }

    /// The folder id for an upload of the given kind: the first
    /// inventory folder whose `typeDefault` matches the kind's
    /// folder, else the inventory root, else the zero UUID
    /// (trunk `uploadNewFileAgentInventory`'s resolution order).
    func uploadFolderId(forTypeDefault typeDefault: Int) -> UUID {
        if let folder = inventorySnapshot.folders.values.first(where: { $0.typeDefault == typeDefault }) {
            return folder.id
        }
        return inventorySnapshot.rootId ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    }

    /// Upload one asset through the `NewFileAgentInventory`
    /// capability (trunk `ViewerSession.uploadNewFileAgentInventory`).
    ///
    /// FAIL-CLOSED (base follow-up F120-B1): base has no
    /// `uploadNewFileAgentInventory` / upload verbs yet (verified
    /// against base-seed at cycle 120 — no such symbol in
    /// `ViewerSession`), so after the session + capability checks
    /// this throws `AssetUploadBridgeError.baseVerbMissing` and
    /// uploads NOTHING. The studio's Upload button must not
    /// pretend a live upload path exists until the base verbs
    /// land; the pure-Swift model/logic/converter/preloader/cache
    /// in this cycle are all real, the live leg is Joe-gated
    /// (needs a live session + real asset caps).
    /// TODO(first-Xcode-build): wire the base verb once it lands.
    func uploadNewFileAgentInventory(
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        targetFolderId: UUID? = nil,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask
    ) async throws -> UUID {
        guard case .connected = state, let session else {
            throw AssetUploadBridgeError.noSession
        }
        guard let caps = session.capabilities.value_ as? [String: String],
              let capUrl = caps["NewFileAgentInventory"], !capUrl.isEmpty else {
            throw AssetUploadBridgeError.noUploadCapability
        }
        _ = capUrl
        _ = name
        _ = description
        _ = assetType
        _ = inventoryType
        _ = expectedUploadCost
        _ = targetFolderId
        _ = nextOwnerMask
        throw AssetUploadBridgeError.baseVerbMissing
    }

    /// Upload a texture asset (trunk `uploadTexture`: texture /
    /// texture, folder 0, cost L$10).
    func uploadTexture(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "texture", inventoryType: "texture", expectedUploadCost: 10, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload a mesh asset (trunk `uploadMeshModel`: mesh / mesh,
    /// folder 49, cost L$10).
    func uploadMeshModel(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "mesh", inventoryType: "mesh", expectedUploadCost: 10, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload a sound asset (trunk `uploadSoundAsset`: sound /
    /// sound, folder 1, cost L$10).
    func uploadSoundAsset(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "sound", inventoryType: "sound", expectedUploadCost: 10, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload an animation asset (trunk `uploadAnimationAsset`:
    /// animation / animation, folder 20, cost L$10).
    func uploadAnimationAsset(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "animation", inventoryType: "animation", expectedUploadCost: 10, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload a glTF 2.0 PBR material asset (trunk
    /// `uploadMaterialAsset`: material / material, folder 57,
    /// cost L$0).
    func uploadMaterialAsset(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "material", inventoryType: "material", expectedUploadCost: 0, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload a notecard asset (trunk `uploadNotecardAsset`:
    /// notecard / notecard, folder 7, cost L$0).
    func uploadNotecardAsset(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "notecard", inventoryType: "notecard", expectedUploadCost: 0, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Upload an LSL script asset (trunk `uploadScriptAsset`:
    /// lsltext / script, folder 10, cost L$0).
    func uploadScriptAsset(name: String, description: String, bytes: Data, targetFolderId: UUID? = nil, nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask) async throws -> UUID {
        try await uploadNewFileAgentInventory(name: name, description: description, assetType: "lsltext", inventoryType: "script", expectedUploadCost: 0, targetFolderId: targetFolderId, nextOwnerMask: nextOwnerMask)
    }

    /// Dispatch one studio upload by kind (the view's single
    /// entry point). TEXT uploads as an LSL script when the
    /// inspection says so, else as a notecard (trunk
    /// `AssetUploadScreen` dispatch). The `bytes` are the final
    /// grid payload (LLMesh bytes for meshes, raw bytes
    /// otherwise); the view supplies them from the inspection.
    func uploadAsset(
        kind: UploadAssetKind,
        name: String,
        description: String,
        bytes: Data,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        targetFolderId: UUID? = nil,
        inspection: AssetInspection? = nil
    ) async throws -> UUID {
        let folder = targetFolderId ?? uploadFolderId(forTypeDefault: kind.defaultFolderType)
        switch kind {
        case .mesh:
            return try await uploadMeshModel(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        case .image:
            return try await uploadTexture(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        case .animation:
            return try await uploadAnimationAsset(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        case .sound:
            return try await uploadSoundAsset(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        case .material:
            return try await uploadMaterialAsset(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        case .text:
            if case .text(let textInspection) = inspection, textInspection.isLslScript {
                return try await uploadScriptAsset(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
            }
            return try await uploadNotecardAsset(name: name, description: description, bytes: bytes, targetFolderId: folder, nextOwnerMask: nextOwnerMask)
        }
    }

    /// Drive one predictive-preload pass from the render loop
    /// (trunk `PredictiveTexturePreloader.tick`). Returns the
    /// newly queued requests — empty while disabled, while
    /// throttled, and (until F120-B2) always, because the
    /// `requestMip` closure below returns false: base's
    /// `TextureFetcher` has no requestMip/preview-mip surface
    /// yet, so no mip is ever actually requested. The planner
    /// still runs and its telemetry still reports the plan.
    @discardableResult
    func runPredictivePreloadTick(
        pose: CameraPose,
        aspect: Float,
        viewportFovDegrees: Float,
        drawDistanceMeters: Float,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        batterySaver: Bool = false
    ) -> [PredictiveTextureRequest] {
        predictivePreloader.tick(
            pose: pose,
            aspect: aspect,
            viewportFovDegrees: viewportFovDegrees,
            drawDistanceMeters: drawDistanceMeters,
            scene: preloadSceneSource,
            selfId: selfId,
            nowMs: nowMs,
            peekMaterial: { _ in nil },
            isTextureAlreadyReadyOrQueued: { _ in false },
            requestMip: { _, _ in false },
            batterySaver: batterySaver
        )
    }

    // MARK: - Cycle 120 scene-source adapters

    /// Map one base `SimObject` to the prefetch/preload object
    /// shapes. Face texture ids are BoM-resolved against the
    /// owning avatar's appearance (BoM sentinels replaced with
    /// that avatar's baked texture) and NULL / BLANK /
    /// IMG_INVISIBLE / IMG_DEFAULT_AVATAR are filtered out —
    /// the engine trusts the source on both (see
    /// `AvatarPrefetchObject`'s doc). HUD attachments are NOT
    /// filtered here: the engine skips them via
    /// `isHudAttachmentPoint(object.state)` on the attachment
    /// point (`SimObject.state` is the attachment point for
    /// attachments, per base `Objects.kt`).
    private func prefetchObject(from object: SimObject) -> AvatarPrefetchObject {
        AvatarPrefetchObject(
            localId: object.localId,
            fullId: object.fullId.flatMap { UUID(uuidString: "\($0)") },
            parentId: object.parentId,
            isAvatar: object.isAvatar,
            worldPosition: worldPosition(of: object.localId)
                ?? SIMD3<Float>(object.position.x, object.position.y, object.position.z),
            attachmentPoint: Int(object.state),
            faceTextureIds: resolvedFaceTextureIds(for: object),
            materialIds: object.materialIds.values.compactMap { UUID(uuidString: "\($0)") },
            sculptAssetId: object.sculpt.map { UUID(uuidString: "\($0.assetId)") } ?? nil,
            sculptIsMesh: object.sculpt?.kind == .mesh
        )
    }

    func preloadObject(from object: SimObject) -> PreloadSceneObject {
        PreloadSceneObject(
            localId: object.localId,
            fullId: object.fullId.flatMap { UUID(uuidString: "\($0)") },
            parentId: object.parentId,
            isAvatar: object.isAvatar,
            attachmentPoint: Int(object.state),
            scale: SIMD3<Float>(object.scale.x, object.scale.y, object.scale.z),
            // Kotlin `TextureEntry.default` projects to Swift as `default_`
            // (`default` is a Swift keyword; generated header, run 130).
            defaultTextureId: object.textures.map { UUID(uuidString: "\($0.default_.textureId)") } ?? nil,
            explicitFaceTextures: Dictionary(
                uniqueKeysWithValues: (object.textures?.explicitFaces ?? []).compactMap { faceIndex in
                    guard let id = UUID(uuidString: "\(object.textures!.face(i: Int32(truncating: faceIndex)).textureId)") else { return nil }
                    return (Int(truncating: faceIndex), id)
                }),
            materialIds: object.materialIds.values.compactMap { UUID(uuidString: "\($0)") }
        )
    }

    /// The face texture ids of one object, BoM-resolved against
    /// the owning avatar's appearance and filtered (see
    /// `prefetchObject(from:)`). Resolution needs the avatar's
    /// `AppearanceTextures.resolveBakedTextureId` — for a
    /// non-attachment the object's own appearance is used when
    /// it is an avatar; for an attachment, the parent avatar's.
    private func resolvedFaceTextureIds(for object: SimObject) -> [UUID] {
        guard let textures = object.textures else { return [] }
        var ids: [UUID] = []
        let faceIndices = Set([0]).union(textures.explicitFaces.map { Int(truncating: $0) })
        var resolver: AppearanceTextures?
        if object.isAvatar, let fullId = object.fullId.flatMap({ UUID(uuidString: "\($0)") }) {
            resolver = appearanceTextures(for: fullId)
        } else if object.parentId != 0,
                  let parent = session?.scene.get(localId: object.parentId),
                  parent.isAvatar,
                  let parentId = parent.fullId.flatMap({ UUID(uuidString: "\($0)") }) {
            resolver = appearanceTextures(for: parentId)
        }
        for faceIndex in faceIndices {
            let raw = textures.face(i: Int32(faceIndex)).textureId
            let resolved = resolver?.resolveBakedTextureId(id: raw) ?? raw
            guard let uuid = UUID(uuidString: "\(resolved)"),
                  !AvatarTextureSlots.isUnsetTexture(uuid) else { continue }
            ids.append(uuid)
        }
        return ids
    }

    /// One avatar's `AppearanceTextures` from the base store, or
    /// nil when the avatar has no appearance yet.
    private func appearanceTextures(for fullId: UUID) -> AppearanceTextures? {
        guard let session,
              let agentId = Uuid.companion.parse(text: fullId.uuidString) else { return nil }
        return session.appearances.appearance(agentId: agentId)?.textures
    }

    /// The world position of one object, from base
    /// `SceneStore.worldTransform` (nil when the object or its
    /// parents are not in the store). Shared by both
    /// scene-source protocols (same requirement, same type).
    func worldPosition(of localId: Int64) -> SIMD3<Float>? {
        guard let session,
              let object = session.scene.get(localId: localId),
              let transform = session.scene.worldTransform(o: object) else { return nil }
        // `worldTransform` returns `Pair<Vec3, Quat>?`; `Pair.first`
        // projects as `Vec3?` in Swift (KotlinPair generics), so unwrap.
        guard let position = transform.first else { return nil }
        return SIMD3<Float>(position.x, position.y, position.z)
    }

    /// The live session for the cycle-120 scene-source wrapper
    /// (`SessionBridgePreloadSource` — `session` itself stays
    /// private).
    var sessionForCycle120: ViewerSession? { session }

    /// The scene version the prefetch/preload loops gate on
    /// (base `SceneStore.version`). Shared by both protocols
    /// (same requirement, same type — a class method satisfies
    /// both).
    func sceneVersion() -> Int64 {
        session?.scene.version ?? 0
    }

    /// Walk the parent chain from `parentId` to the avatar root
    /// (or nil when the chain breaks / is not an attachment).
    /// Shared by both protocols' `attachmentRoot(of:)`.
    func avatarRootSimObject(fromParentId parentId: Int64) -> SimObject? {
        guard let session else { return nil }
        var currentParentId = parentId
        var guardCount = 0
        while currentParentId != 0, guardCount < 64 {
            guard let parent = session.scene.get(localId: currentParentId) else { return nil }
            if parent.isAvatar { return parent }
            currentParentId = parent.parentId
            guardCount += 1
        }
        return nil
    }

    /// One avatar's appearance, pre-resolved from the base
    /// `AvatarAppearanceStore` (`appearance(agentId)` +
    /// `animation(agentId)`). Baked ids are keyed by the TRUNK
    /// viewer slot ints (`AvatarTextureSlots`), mapped to base
    /// `BakedTexture` explicitly — the ints differ from base
    /// `TextureIndex` (skirt 12 vs 19, hair 19 vs 20, left-arm /
    /// leg 20/21 vs 40/41, aux 22/23/24 vs 42/43/44): the trunk
    /// numbers are the viewer's baked-texture indices, base's
    /// are TextureEntry face indices, so the map is never
    /// positional. Shared by both protocols (same requirement,
    /// same type).
    ///
    /// TODO(first-Xcode-build): pin the KMP export spellings
    /// against the built XCFramework — `BakedTexture.bakedHead`
    /// et al, `AppearanceTextures.baked(bake:)` /
    /// `resolveBakedTextureId(id:)`, `AvatarAppearanceStore`
    /// `appearance(agentId:)` / `animation(agentId:)`,
    /// `SceneStore.worldTransform(o:)` / `get(localId:)` /
    /// `version`, `KotlinPair.first`, `SculptKind.mesh`,
    /// `SimObject.state` (the attachment point). The call
    /// shapes follow base-seed (read-only reference) exactly;
    /// only the Swift spellings are pins.
    func avatarAppearance(for fullId: UUID) -> AvatarAppearanceSnapshot? {
        guard let session,
              let agentId = Uuid.companion.parse(text: fullId.uuidString),
              let state = session.appearances.appearance(agentId: agentId) else { return nil }
        var baked: [Int: UUID] = [:]
        for (slot, bake) in Self.trunkBakedSlotBakes {
            if let id = state.textures.baked(bake: bake),
               let uuid = UUID(uuidString: "\(id)") {
                baked[slot] = uuid
            }
        }
        let anims = session.appearances.animation(agentId: agentId)?.signaled.keys
            .compactMap { UUID(uuidString: "\($0)") } ?? []
        return AvatarAppearanceSnapshot(bakedTextureIds: baked, animations: anims)
    }

    /// Trunk viewer baked-slot ints to base `BakedTexture`
    /// (see `avatarAppearance(for:)`).
    private static let trunkBakedSlotBakes: [(Int, BakedTexture)] = [
        (AvatarTextureSlots.headBaked, .bakedHead),
        (AvatarTextureSlots.upperBaked, .bakedUpper),
        (AvatarTextureSlots.lowerBaked, .bakedLower),
        (AvatarTextureSlots.eyesBaked, .bakedEyes),
        (AvatarTextureSlots.skirtBaked, .bakedSkirt),
        (AvatarTextureSlots.hairBaked, .bakedHair),
        (AvatarTextureSlots.leftArmBaked, .bakedLeftArm),
        (AvatarTextureSlots.leftLegBaked, .bakedLeftLeg),
        (AvatarTextureSlots.aux1Baked, .bakedAux1),
        (AvatarTextureSlots.aux2Baked, .bakedAux2),
        (AvatarTextureSlots.aux3Baked, .bakedAux3),
    ]

    /// Whether a bucket is enabled, for the settings UI. False
    /// before login (no manager) — the toggles are disabled
    /// until then.
    func isCacheBucketEnabled(_ bucket: CacheBucket) -> Bool {
        guard cacheManager != nil else { return false }
        return cachePreferences.isBucketEnabled(bucket)
    }

    /// Enable or disable one bucket: its share of the budget
    /// is reallocated to the rest (trunk `setBucketEnabled`).
    /// Persisted under the logged-in account.
    func setCacheBucketEnabled(_ bucket: CacheBucket, enabled: Bool) {
        var prefs = cachePreferences
        prefs.bucketEnabled[bucket.dirName] = enabled
        updateCachePreferences(prefs)
    }

    /// Clear one bucket's cached bytes (trunk `clearBucket`):
    /// the streaming bucket goes through the controller.
    func clearCacheBucket(_ bucket: CacheBucket) {
        cacheManager?.clearBucket(bucket)
        refreshCacheOverview()
    }

    /// Clear every bucket's cached bytes (trunk `clearAll`).
    func clearAllCaches() {
        cacheManager?.clearAll()
        refreshCacheOverview()
    }

    // MARK: - LOD debug snapshot (design §6, mirror cycle 14)

    /// Poll the renderer for a fresh LOD debug snapshot (the 1 Hz
    /// poll, spec §4.3). FEED POINT, not a live read yet: the iOS
    /// renderer carries no per-frame LOD histogram (O-LOD-UI-3 —
    /// the draw-signature LOD carriage is per object, via
    /// `selectMeshLod`, not a counted histogram), so this leaves
    /// the snapshot unchanged and the overlay keeps showing "—"
    /// until the renderer feeds one through
    /// `noteLodDebugSnapshot`. The histogram poll cost is
    /// unmeasured (G-LOD-11) — 1 Hz is assumed until the claim
    /// session measures it.
    func refreshLodDebugSnapshot() {
        // No renderer feed yet — the snapshot stays as last fed.
        // TODO(first-Xcode-build): read the renderer's per-frame
        // LOD histogram + selected-object readout here and set
        // lodDebugSnapshot. Never recompute the detail in the
        // shell (K-LOD-3): display the renderer's resolved detail
        // and reported inputs, "—" for anything it cannot report.
    }

    /// Feed point for the renderer: record one frame's LOD debug
    /// snapshot (histogram of DRAWN objects only + the selected
    /// object, or null selection). Called by the renderer, never
    /// by the shell — the shell never recomputes detail (K-LOD-3).
    func noteLodDebugSnapshot(_ snapshot: LodDebugSnapshot) {
        lodDebugSnapshot = snapshot
    }

    /// Drop the debug snapshot (logout): the histogram and the
    /// selected-object readout are session state, never persisted.
    func clearLodDebugSnapshot() {
        lodDebugSnapshot = nil
    }

    // MARK: - Lifecycle

    // MARK: - Appearance (layout packs + theme)

    /// The remembered account's stored appearance, parsed from
    /// its per-account file — or the defaults when there is no
    /// remembered account or no file. No session: the pre-login
    /// read, mirroring `rememberedLanguagePreference()`.
    private func rememberedAppearance() -> AppearanceValue {
        guard let remembered = rememberedLanguageAccount() else {
            return .default
        }
        return AppearanceValue.parse(AppearanceStore.load(
            gridKey: remembered.gridKey, name: remembered.name))
    }

    /// Load the logged-in account's appearance from its
    /// per-account file. Called once per successful login. A
    /// missing file is not an error — the defaults stand. A
    /// pre-login change with no remembered account is held
    /// pending (see `setLayout` / `setPalette`) — it wins for the
    /// account now logging in, persists to that account's file,
    /// and clears.
    func loadAppearance() {
        guard let account = appearanceAccount else { return }
        if let pending = pendingPreLoginAppearance {
            pendingPreLoginAppearance = nil
            AppearanceStore.save(
                AppearanceValue.serialize(pending),
                gridKey: account.gridKey, name: account.name)
            applyAppearance(
                layoutKey: pending.layoutKey,
                paletteKey: pending.paletteKey,
                glassEffectsEnabled: pending.glassEffectsEnabled
            )
            return
        }
        let parsed = AppearanceValue.parse(AppearanceStore.load(
            gridKey: account.gridKey, name: account.name))
        applyAppearance(
            layoutKey: parsed.layoutKey,
            paletteKey: parsed.paletteKey,
            glassEffectsEnabled: parsed.glassEffectsEnabled
        )
    }

    /// Apply a layout pack now (the theme re-resolves live) and
    /// persist it: to the logged-in account's file, else to the
    /// remembered account's file, else held pending for the next
    /// login.
    func setLayout(_ key: String) {
        applyAppearance(
            layoutKey: LayoutPacks.byKey(key).key,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled
        )
        saveAppearance()
    }

    /// Apply a colour pack now (the theme re-resolves live) and
    /// persist it, same rule as `setLayout`.
    func setPalette(_ key: String) {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: Palettes.byKey(key).key,
            glassEffectsEnabled: glassEffectsEnabled
        )
        saveAppearance()
    }

    /// Apply the glass-effects choice now (the theme re-resolves live) and persist it, same rule as `setLayout` — the Android `ViewerHost.setGlassEffectsEnabled` (ViewerHost.kt:946-949).
    func setGlassEffectsEnabled(_ enabled: Bool) {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: enabled
        )
        saveAppearance()
    }

    private func applyAppearance(layoutKey: String, paletteKey: String, glassEffectsEnabled: Bool) {
        if appearanceLayoutKey != layoutKey {
            appearanceLayoutKey = layoutKey
        }
        if appearancePaletteKey != paletteKey {
            appearancePaletteKey = paletteKey
        }
        if self.glassEffectsEnabled != glassEffectsEnabled {
            self.glassEffectsEnabled = glassEffectsEnabled
        }
        let nextTheme = themeCache.resolve(
            paletteKey: appearancePaletteKey,
            layoutKey: appearanceLayoutKey,
            glassEffectsEnabled: self.glassEffectsEnabled
        )
        if appearanceTheme != nextTheme {
            appearanceTheme = nextTheme
        }
    }

    private func saveAppearance() {
        let value = AppearanceValue(
            layoutKey: appearanceLayoutKey, paletteKey: appearancePaletteKey, glassEffectsEnabled: glassEffectsEnabled)
        if let account = appearanceAccount {
            AppearanceStore.save(
                AppearanceValue.serialize(value),
                gridKey: account.gridKey, name: account.name)
        } else if let remembered = rememberedLanguageAccount() {
            AppearanceStore.save(
                AppearanceValue.serialize(value),
                gridKey: remembered.gridKey, name: remembered.name)
        } else {
            pendingPreLoginAppearance = value
        }
    }

    // MARK: - Bug reporting

    /// Re-read the queued reports + count + last-flush line from
    /// the reporter into the published state the Bug reports sheet
    /// shows. Called at launch, when the sheet appears, and after
    /// every capture / flush.
    func refreshDiagnosticsState() {
        diagnosticsPendingReports = DiagnosticsReporter.shared.pendingReports()
        diagnosticsPendingCount = DiagnosticsReporter.shared.pendingCount
        diagnosticsLastFlush = DiagnosticsReporter.shared.lastFlushDescription
        diagnosticsPendingCrashPrompt = AutoBugReporter.shared.pendingCrashPrompt
        diagnosticsCrashCount = diagnosticsPendingReports.filter { $0.kind == .crash }.count
        diagnosticsSentReportIds = AutoBugReporter.shared.sentReportIds
    }

    /// Dismiss the post-crash popup (PR #20): marks every
    /// unacknowledged crash reviewed so it never re-prompts,
    /// then republishes the diagnostics state for the login
    /// screen and the sheet.
    func dismissCrashPrompt(reportId: String? = nil) {
        AutoBugReporter.shared.dismissCrashPrompt(reportId)
        refreshDiagnosticsState()
    }

    /// Reopen a dismissed crash prompt (PR #20) — the Bug
    /// reports sheet's "Details" path back to the dialog.
    func reopenCrashPrompt(reportId: String) {
        AutoBugReporter.shared.reopenCrashPrompt(reportId)
        refreshDiagnosticsState()
    }

    /// Send one queued report to GitHub (PR #20): builds the
    /// payload, copies the full Markdown to the pasteboard,
    /// opens the pre-filled issue URL through `urlOpener`, and
    /// marks the report SENT. Returns the payload and whether
    /// the URL was handed to the system opener — the caller
    /// offers the share sheet when it was not.
    func sendCrashReportToGitHub(
        report: BugReport,
        additionalNotes: String = "",
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool) {
        let result = AutoBugReporter.shared.sendBugReportToGitHub(
            report: report, additionalNotes: additionalNotes, urlOpener: urlOpener)
        refreshDiagnosticsState()
        return result
    }

    /// Create a manual report and send it to GitHub (PR #20) —
    /// the Bug reports sheet's "Send bug report" composer path.
    func createAndSendManualBugReportToGitHub(
        summary: String,
        notes: String,
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool)? {
        let result = AutoBugReporter.shared.createAndSendManualBugReportToGitHub(
            summary: summary, notes: notes, urlOpener: urlOpener)
        refreshDiagnosticsState()
        return result
    }

    /// Flush the queued reports on a background Task, then refresh
    /// the sheet state. Never blocks the caller — launch, login
    /// and the sheet's "Send now" all go through here.
    func flushBugReports() {
        Task {
            _ = await DiagnosticsReporter.shared.flush()
            refreshDiagnosticsState()
        }
    }

    /// Flush only when automatic sending is permitted (real app
    /// context, auto-send on, valid endpoint, and non-empty auth
    /// key). The sheet's "Send now" and a manual capture flush
    /// regardless — those are explicit user actions.
    func flushBugReportsIfAutoSend() {
        guard AutoBugReporter.shouldAutoUpload() else { return }
        flushBugReports()
    }

    /// Capture a MANUAL report from the sheet's composer, then
    /// flush it now — the user pressed Send, which is explicit
    /// consent for this report even when auto-send is off.
    func captureManualBugReport(title: String, detail: String) {
        _ = DiagnosticsReporter.shared.capture(kind: .manual, title: title, detail: detail)
        refreshDiagnosticsState()
        flushBugReports()
    }

    /// The auto-send toggle flip: persist (viewer-wide) and
    /// republish. A fresh install reads ON — see
    /// DiagnosticsSettings.
    func setDiagnosticsAutoSend(_ value: Bool) {
        DiagnosticsSettings.autoSend = value
        diagnosticsAutoSend = value
    }

    /// The endpoint override edit: persist (viewer-wide) and
    /// republish. Empty means the Vercel default.
    func setDiagnosticsEndpointOverride(_ value: String) {
        DiagnosticsSettings.endpointOverride = value
        diagnosticsEndpointOverride = value
    }

    // MARK: - Background session policy & scene lifecycle (gap G-426-3)

    /// Called from LinkpointApp on every scenePhase change.
    ///
    /// - Coordinates `BackgroundSessionLifecycleController` (finite
    ///   `UIApplication.shared.beginBackgroundTask` grace window, local
    ///   notifications during `.background`, and deferred auto-relogin at
    ///   `"last"` using memory-only `RetainedLogin`),
    ///   `BackgroundGraceReconnectPolicy` (foreground health watchdog and
    ///   recoverable `.disconnected` banner), `AppLifecycleCoordinator`
    ///   (bounded background diagnostics flush and lifecycle breadcrumbs),
    ///   and background asset cache pause/resume — with no fake
    ///   `UIBackgroundModes` declared in Info.plist.
    /// - Enforces foreground-only voice guardrail: entering `.background`
    ///   pauses the 10 Hz spatial pose timer and cleanly mutes/disconnects
    ///   active voice peer connections; `.inactive` pauses the pose timer;
    ///   `.active` resumes the pose timer if spatial voice is active.
    func scenePhaseChanged(_ phase: ScenePhase) {
        let active = (phase == .active)
        isForegroundActive = active
        if !active {
            stopTeleportObservation()
        } else if let current = teleportSession, !current.phase.isTerminal {
            startTeleportObservationIfNeeded()
        }
        switch phase {
        case .background:
            bridgeLifecycleCoordinator.recordBackground()
            // Foreground-only voice: pause the 10 Hz spatial tick and cleanly
            // close active peer connections on background suspension while
            // preserving spatial rejoin intent for return to the foreground.
            stopVoiceSpatialTick()
            let hadSpatial = voiceCoordinator.onBackgroundSuspend()
            isPushToTalkActive = false
            if hadSpatial || voiceSessionState.isActive {
                voiceEngine?.closeActivePeerConnections()
                voiceStatusMessage = "Voice disconnected while app was in background."
                if let session {
                    Task { @MainActor [weak self] in
                        do {
                            try await session.voice.leave()
                        } catch {
                            // Best-effort teardown on backgrounding.
                        }
                        guard let self, self.session === session else { return }
                        self.updateVoiceSessionState(.idle)
                    }
                }
            }
            backgroundCacheEngine?.pause()
            foregroundWatchdogTask?.cancel()
            foregroundWatchdogTask = nil
            lifecycleCoordinator.handleScenePhase(.background)
            backgroundController.handleSceneActivityChanged(.background)
            if backgroundController.backgroundTaskActive {
                startBackgroundChatPollingIfNeeded()
            } else {
                stopBackgroundChatPolling()
            }
            if case .connected = state, session != nil, backgroundSessionSettings.keepConnection {
                beginSessionBackgroundTask()
            }
        case .inactive:
            // Leave backgroundCacheEngine untouched during transient system
            // overlays so timers do not thrash.
            stopVoiceSpatialTick()
            stopBackgroundChatPolling()
            backgroundController.handleSceneActivityChanged(.inactive)
            lifecycleCoordinator.handleScenePhase(.inactive)
        case .active:
            backgroundCacheEngine?.resume()
            stopBackgroundChatPolling()
            refreshVoiceAvailability()
            if voiceConnected {
                refreshVoiceParticipants()
            }
            let snapshot = backgroundTaskTracker.handleBecomeActive(now: Date())
            if let taskId = snapshot.taskIdToEnd {
                UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: taskId))
            }
            backgroundController.handleSceneActivityChanged(.active)
            if case .connected(let connectedSession) = state {
                evaluateForegroundSessionHealth(
                    connectedSession: connectedSession,
                    elapsedBackgroundSeconds: snapshot.elapsedBackgroundSeconds,
                    didExpire: snapshot.didExpire
                )
            }
            lifecycleCoordinator.handleScenePhase(.active)
            if session != nil, voiceCoordinator.onForegroundResume() {
                performSpatialJoin(parcelLocalId: nil, isIceRetry: false)
            } else if session != nil, voiceSessionState.isConnected, voiceActiveSpec?.isLocal != false {
                startVoiceSpatialTick()
            }
        @unknown default:
            stopVoiceSpatialTick()
            lifecycleCoordinator.handleScenePhase(AppLifecyclePhase(phase))
        }
    }

    func setAutoReconnect(_ value: Bool) {
        var next = backgroundSessionSettings
        next.autoReconnect = value
        applyBackgroundSessionSettings(next)
    }

    func setNotifyImGroup(_ value: Bool) {
        var next = backgroundSessionSettings
        next.notifyImGroup = value
        applyBackgroundSessionSettings(next)
    }

    func setNotifyLocalChat(_ value: Bool) {
        var next = backgroundSessionSettings
        next.notifyLocalChat = value
        applyBackgroundSessionSettings(next)
    }

    func setKeepConnection(_ value: Bool) {
        var next = backgroundSessionSettings
        next.keepConnection = value
        applyBackgroundSessionSettings(next)
    }

    private func applyBackgroundSessionSettings(_ next: BackgroundSessionPolicy.Settings) {
        backgroundSessionSettings = next
        backgroundController.updateSettings(next)
        if !backgroundController.backgroundTaskActive {
            stopBackgroundChatPolling()
        }
    }

    private func makeBackgroundController() -> BackgroundSessionLifecycleController {
        BackgroundSessionLifecycleController(
            defaults: .standard,
            beginBackgroundTask: { [weak self] in
                self?.beginBackgroundGraceTask() ?? false
            },
            endBackgroundTask: { [weak self] in
                self?.endBackgroundGraceTask()
            },
            postNotification: { [weak self] payload in
                self?.postLocalNotification(payload)
            },
            requestNotificationAuth: { [weak self] in
                self?.requestNotificationAuthorizationIfNeeded()
            },
            currentConnectionState: { [weak self] in
                self?.currentCoreConnectionState() ?? .disconnected
            },
            isNeedsMfa: { [weak self] in
                guard let self else { return false }
                if case .needsMfa = self.state { return true }
                return false
            },
            isLoginFailed: { [weak self] in
                guard let self else { return false }
                if case .failed = self.state { return true }
                return false
            },
            performRelogin: { [weak self] gridKey, name, secret, request in
                guard let self else { return }
                self.session?.voice.engine = nil
                self.voiceEngine?.release()
                self.voiceEngine = nil
                self.session = nil
                self.sessionCreatedAt = nil
                self.state = .idle
                self.login(
                    grid: Self.grid(forKey: gridKey),
                    name: name,
                    password: secret,
                    start: request.start,
                    mfaToken: request.mfaToken,
                    rememberName: self.rememberName
                )
            },
            onReloginStateChanged: { [weak self] active, statusText, attempt in
                guard let self else { return }
                self.isAutoReconnecting = active
                self.reconnectingStatusText = statusText
                self.reconnectingAttempt = attempt
            },
            onReloginGaveUp: { [weak self] in
                guard let self else { return }
                if case .connected = self.state { return }
                if case .needsMfa = self.state { return }
                self.state = .idle
            }
        )
    }

    private func currentCoreConnectionState() -> BackgroundSessionPolicy.ConnectionState {
        if let session {
            if let raw = session.state.value_ {
                switch String(describing: raw).uppercased() {
                case "CONNECTED": return .connected
                case "CONNECTING": return .connecting
                case "RECONNECTING": return .reconnecting
                case "LOGGING_OUT": return .loggingOut
                case "DISCONNECTED": return .disconnected
                default: break
                }
            }
            if case .connected = state { return .connected }
            if case .working = state { return .connecting }
            return .disconnected
        }
        switch state {
        case .working: return .connecting
        case .connected, .disconnected, .idle, .failed, .needsMfa: return .disconnected
        }
    }

    private func beginBackgroundGraceTask() -> Bool {
        guard backgroundTaskID == .invalid else { return true }
        let id = UIApplication.shared.beginBackgroundTask(
            withName: "app.linkpoint.viewer.background-grace"
        ) { [weak self] in
            Task { @MainActor in
                self?.stopBackgroundChatPolling()
                self?.backgroundController.handleBackgroundTaskExpired()
            }
        }
        guard id != .invalid else { return false }
        backgroundTaskID = id
        return true
    }

    private func endBackgroundGraceTask() {
        stopBackgroundChatPolling()
        guard backgroundTaskID != .invalid else { return }
        let id = backgroundTaskID
        backgroundTaskID = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    private func startBackgroundChatPollingIfNeeded() {
        guard backgroundChatPollTask == nil else { return }
        backgroundChatPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled else { break }
                guard self.backgroundController.sceneActivity == .background,
                      self.backgroundTaskID != .invalid,
                      self.session != nil else { break }
                self.refreshGroupChat()
            }
        }
    }

    private func stopBackgroundChatPolling() {
        backgroundChatPollTask?.cancel()
        backgroundChatPollTask = nil
    }

    private func evaluateBackgroundNotifications(
        chatRows: [linkpoint_base.ChatEntry],
        groupIds: Set<UUID>,
        membershipNames: [String: String]
    ) {
        var nonGroupInputs: [BackgroundSessionChatInput] = []
        var groupedInputs: [String: [BackgroundSessionGroupInput]] = [:]

        for entry in chatRows {
            if entry.kind == linkpoint_base.ChatKind.im,
               let sessionId = entry.sessionId,
               let groupId = UUID(uuidString: "\(sessionId)"),
               groupIds.contains(groupId) {
                let gid = groupId.uuidString
                groupedInputs[gid, default: []].append(BackgroundSessionGroupInput(
                    groupID: gid,
                    outgoing: entry.outgoing,
                    fromName: entry.fromName,
                    text: entry.text
                ))
            } else {
                let mappedKind: BackgroundSessionPolicy.ChatKind
                if entry.kind == linkpoint_base.ChatKind.im {
                    mappedKind = .im
                } else if entry.kind == linkpoint_base.ChatKind.objectIm {
                    mappedKind = .objectIm
                } else if entry.kind == linkpoint_base.ChatKind.local {
                    mappedKind = .local
                } else {
                    mappedKind = .system
                }
                let key = entry.sessionId.map { "\($0)" }
                    ?? entry.fromId.map { "\($0)" }
                nonGroupInputs.append(BackgroundSessionChatInput(
                    id: entry.id,
                    kind: mappedKind,
                    outgoing: entry.outgoing,
                    fromName: entry.fromName,
                    text: entry.text,
                    sessionKey: key
                ))
            }
        }

        backgroundController.evaluateIncomingMessages(
            chatEntries: nonGroupInputs,
            groupEntriesByGroup: groupedInputs,
            groupNames: membershipNames
        )
    }

    func requestNotificationAuthorizationIfNeeded() {
        guard backgroundSessionSettings.notifyImGroup || backgroundSessionSettings.notifyLocalChat else {
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            ) { _, _ in }
        }
    }

    private func postLocalNotification(_ payload: BackgroundSessionNotificationPayload) {
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        content.threadIdentifier = payload.threadIdentifier
        let request = UNNotificationRequest(
            identifier: payload.identifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    /// Inspects the active `ViewerSession` connection state when returning
    /// to the foreground so a session that died while suspended is torn down
    /// cleanly instead of leaving stale UI in place.
    private func currentLifecycleSessionStatus() -> LifecycleSessionStatus {
        guard case .connected = state else {
            return .none
        }
        guard let session else {
            return .disconnected
        }
        if let connectionState = session.state.value_ as? linkpoint_base.ConnectionState,
           connectionState == linkpoint_base.ConnectionState.disconnected {
            return .disconnected
        }
        return .connected
    }

    private func beginSessionBackgroundTask() {
        guard backgroundTaskTracker.prepareForBackground(isConnected: true, now: Date()) else { return }
        let taskId = UIApplication.shared.beginBackgroundTask(
            withName: BackgroundGraceReconnectPolicy.backgroundTaskName
        ) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleBackgroundTaskExpiration()
            }
        }
        let rawId = taskId == .invalid
            ? BackgroundGraceReconnectPolicy.invalidTaskIdentifier
            : taskId.rawValue
        if let previousId = backgroundTaskTracker.recordStartedTask(id: rawId) {
            UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: previousId))
        }
    }

    private func handleBackgroundTaskExpiration() {
        if let taskId = backgroundTaskTracker.handleExpiration() {
            UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: taskId))
        }
    }

    private func clearReconnectContextAndBackgroundTask() {
        reconnectContext = nil
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        if let taskId = backgroundTaskTracker.resetForLogoutOrTermination() {
            UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: taskId))
        }
    }

    private var isCoreSessionConnected: Bool {
        guard let session else { return false }
        if let connectionState = session.state.value_ as? linkpoint_base.ConnectionState {
            return connectionState == linkpoint_base.ConnectionState.connected
        }
        return true
    }

    private func evaluateForegroundSessionHealth(
        connectedSession: ConnectedSession,
        elapsedBackgroundSeconds: TimeInterval?,
        didExpire: Bool
    ) {
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil

        let decision = BackgroundGraceReconnectPolicy.evaluateForegroundHealth(
            coreIsConnected: isCoreSessionConnected,
            elapsedBackgroundSeconds: elapsedBackgroundSeconds,
            didExpire: didExpire
        )
        switch decision {
        case .stayConnectedAndRefresh(let scheduleWatchdogRecheck):
            refreshLiveSessionSurfaces()
            if scheduleWatchdogRecheck {
                scheduleForegroundWatchdogRecheck(connectedSession: connectedSession)
            }
        case .transitionToDisconnected(let reasonKey):
            transitionToRecoverableDisconnected(
                connectedSession: connectedSession,
                reasonKey: reasonKey
            )
        }
    }

    private func scheduleForegroundWatchdogRecheck(connectedSession: ConnectedSession) {
        let delayNs = UInt64(BackgroundGraceReconnectPolicy.watchdogRecheckDelaySeconds * 1_000_000_000)
        foregroundWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard let self, !Task.isCancelled else { return }
            guard case .connected(let current) = self.state, current == connectedSession else { return }
            if !self.isCoreSessionConnected {
                self.transitionToRecoverableDisconnected(
                    connectedSession: current,
                    reasonKey: BackgroundGraceReconnectPolicy.disconnectedNoResponseKey
                )
            }
        }
    }

    private func transitionToRecoverableDisconnected(
        connectedSession: ConnectedSession,
        reasonKey: String
    ) {
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        if let liveSession = session {
            // Release the dead core session without resetting bridge
            // state to `.idle` or clearing `reconnectContext`.
            liveSession.logout { _ in }
            session = nil
            sessionCreatedAt = nil
        }
        state = .disconnected(DisconnectedSession(
            session: connectedSession,
            reasonKey: reasonKey,
            isReconnecting: false,
            needsPassword: !(reconnectContext?.hasPassword ?? false),
            needsMfa: false,
            errorMessage: nil
        ))
    }

    /// Refreshes live in-session surfaces after returning to `.active`
    /// within the background grace window.
    func refreshLiveSessionSurfaces() {
        guard case .connected = state else { return }
        refreshVoiceAvailability()
        refreshModerationContext()
        refreshVoiceParticipants()
        refreshNearbyRecordingConsent()
        refreshScriptDialogs()
        refreshGroupChat()
        refreshInventorySnapshot()
        refreshTeleportSession()
        refreshDiagnosticsState()
    }

    // MARK: - Device id (Keychain)

    /// A random id kept on this install; the base hashes it into the
    /// id0 / mac login fields and never sends it raw (Login.kt).
    /// Keychain, not UserDefaults: it must survive app updates and
    /// must not be trivially readable alongside the preferences.
    private var deviceId: String {
        KeychainStore.shared.readOrCreate(
            service: "linkpoint.device-id",
            account: "device"
        ) {
            UUID().uuidString
        }
    }

    // MARK: - MFA hash (Keychain)

    private func mfaHash(gridKey: String, name: String) -> String {
        KeychainStore.shared.read(service: "linkpoint.mfa-hash", account: "\(gridKey):\(name)") ?? ""
    }

    private func saveMfaHash(_ hash: String, gridKey: String, name: String) {
        KeychainStore.shared.write(hash, service: "linkpoint.mfa-hash", account: "\(gridKey):\(name)")
    }
}

/// Failures the inventory bridge can report on its own, before
/// the base is involved (no session, no Trash folder, no
/// ViewerAsset cap). Base failures arrive as the Kotlin error in
/// the completion handler, never wrapped — the view shows the
/// base's own message, exactly as the trunk shows the
/// repository's.
enum InventoryBridgeError: LocalizedError {
    case noSession
    case noTrashFolder
    case noViewerAssetCap
    case badCapUrl
    case notecardFetchFailed(Int)
    case invalidCreatedFolderId
    /// D342.4: notecard create/save needs the base
    /// UpdateNotecardAgentInventory verbs — not yet available.
    case notecardSaveUnavailable

    var errorDescription: String? {
        switch self {
        case .noSession:
            return "Not connected to Second Life"
        case .noTrashFolder:
            return "This grid has no Trash folder."
        case .noViewerAssetCap:
            return "This region does not offer the ViewerAsset capability."
        case .badCapUrl:
            return "The ViewerAsset capability URL is not usable."
        case .notecardFetchFailed(let status):
            return "Could not download notecard (HTTP \(status))."
        case .invalidCreatedFolderId:
            return "The service did not return a new folder ID."
        case .notecardSaveUnavailable:
            return "Notecard saving needs the base UpdateNotecardAgentInventory verbs — not yet available on iOS."
        }
    }
}

/// Failures the asset-upload bridge can report on its own,
/// before the base is involved (no session, no
/// NewFileAgentInventory capability, base verbs not landed
/// yet). The upload itself is the base's once F120-B1 lands.
enum AssetUploadBridgeError: LocalizedError {
    case noSession
    case noUploadCapability
    case baseVerbMissing

    var errorDescription: String? {
        switch self {
        case .noSession:
            return "Not connected to Second Life"
        case .noUploadCapability:
            return "This region does not offer asset uploads."
        case .baseVerbMissing:
            return "Asset upload is not available in this build yet (the shared core has no upload verbs)."
        }
    }
}

// MARK: - Cycle 120 scene-source conformances
//
// `BackgroundAssetSceneSource` and `PredictivePreloadSceneSource`
// share the method names `snapshotObjects()`, `sceneVersion()`,
// `worldPosition(of:)`, `attachmentRoot(of:)`, `object(localId:)`,
// `avatarAppearance(for:)` with different object types, so one
// type cannot conform to both directly: the bridge conforms to
// `BackgroundAssetSceneSource` (the engine's prefetcher takes
// it), and `SessionBridgePreloadSource` forwards the
// `PredictivePreloadSceneSource` side. The same-signature
// requirements (`sceneVersion`, `worldPosition`, `avatarAppearance`)
// are class methods on the bridge and satisfy both.

extension SessionBridge: BackgroundAssetSceneSource {
    func snapshotObjects() -> [AvatarPrefetchObject] {
        guard let session else { return [] }
        return session.scene.snapshot().map { prefetchObject(from: $0) }
    }

    func attachmentRoot(of object: AvatarPrefetchObject) -> AvatarPrefetchObject? {
        guard let root = avatarRootSimObject(fromParentId: object.parentId) else { return nil }
        return prefetchObject(from: root)
    }

    func object(localId: Int64) -> AvatarPrefetchObject? {
        guard let session, let object = session.scene.get(localId: localId) else { return nil }
        return prefetchObject(from: object)
    }
}

/// The `PredictivePreloadSceneSource` side of the bridge (see
/// the note above): a thin forwarder — the render loop passes
/// this to `PredictiveTexturePreloader.tick`.
///
/// `@MainActor` (run 130): the Xcode build errors on the
/// synchronous nonisolated calls from these methods into the
/// `@MainActor` bridge (`sessionForCycle120`, `preloadObject`,
/// `sceneVersion`, `worldPosition`, `avatarRootSimObject`,
/// `avatarAppearance`). The source is only ever driven from the
/// main-actor render loop via `runPredictivePreloadTick`, and
/// `tick` uses it synchronously within the call — so the
/// methods genuinely run on the main actor. Same warning class
/// as the sibling `BackgroundAssetSceneSource` conformance on
/// `SessionBridge` itself (nonisolated requirement satisfied by
/// a main-actor-isolated method: a warning in Swift 5 mode).
@MainActor
final class SessionBridgePreloadSource: PredictivePreloadSceneSource {
    private weak var bridge: SessionBridge?

    init(bridge: SessionBridge) {
        self.bridge = bridge
    }

    func snapshotObjects() -> [PreloadSceneObject] {
        guard let bridge, let session = bridge.sessionForCycle120 else { return [] }
        return session.scene.snapshot().map { bridge.preloadObject(from: $0) }
    }

    func sceneVersion() -> Int64 {
        bridge?.sceneVersion() ?? 0
    }

    func worldPosition(of localId: Int64) -> SIMD3<Float>? {
        bridge?.worldPosition(of: localId)
    }

    func attachmentRoot(of object: PreloadSceneObject) -> PreloadSceneObject? {
        guard let bridge, let root = bridge.avatarRootSimObject(fromParentId: object.parentId) else { return nil }
        return bridge.preloadObject(from: root)
    }

    func object(localId: Int64) -> PreloadSceneObject? {
        guard let bridge, let session = bridge.sessionForCycle120,
              let object = session.scene.get(localId: localId) else { return nil }
        return bridge.preloadObject(from: object)
    }

    func avatarAppearance(for fullId: UUID) -> AvatarAppearanceSnapshot? {
        bridge?.avatarAppearance(for: fullId)
    }
}

// MARK: - Movement dispatch (mirror cycle 346 W1, Android a60b1d1c)
//
// The W1 dispatch loop in iOS parameters. The bridge is the loop's
// feed AND sink: axes come from `worldInputController`, fly from
// the cycle-344 Quick-Prefs switch, yaw from `movementBodyYaw`,
// AutoPilot from `movementAutoPilotState`. The joystick feed is
// neutral until the staged-338 joystick lands and wires its state
// in; mouselook is false until the renderer leg owns a camera-mode
// feed; the orbit hook is a no-op until the renderer leg wires a
// rig verb. None of those feeds is faked — each is documented
// where it defaults.

extension SessionBridge: MovementDispatchFeed, MovementSessionSink {

    var movementAxes: WorldInputAxes { worldInputController.axes }

    /// Touch-joystick contribution, adapted from the pad's
    /// stored state (staged-338 `TouchJoystickState` → the
    /// cycle-346 `MovementJoystickSample`). `.neutral` until
    /// the pad reports — the loop resolves correctly without
    /// it (stick / steps only). 338-GATED: the stored state
    /// is set by `setMovementJoystick` (this patch).
    var movementJoystick: MovementJoystickSample {
        MovementJoystickSample(
            forwardDir: movementJoystickState.forwardDir,
            strafeDir: movementJoystickState.strafeDir,
            turnRate: movementJoystickState.turnRate,
            runDetent: movementJoystickState.runDetent,
            active: movementJoystickState.active)
    }

    /// Held on-screen pad buttons (W6 DPad column + W7 Fly
    /// Up/Down), as reported by the pad views. `.none` until
    /// a pad reports — the loop resolves correctly without
    /// them (stick / steps only).
    var movementPressedButtons: MovementPressedButtons { movementPressedButtonsState }

    var movementIsFlying: Bool { quickPrefsIsFlying }

    var movementIsMouselook: Bool { false }

    var movementYaw: Float { movementBodyYaw }

    var movementAutoPilotIsIdle: Bool { movementAutoPilotState == .idle }

    var movementBatterySaverEnabled: Bool {
        graphicsRenderPreferences.batterySaverEnabled
    }

    func movementOrbitByYaw(_ radians: Float) {
        onMovementOrbitYaw?(radians)
    }

    /// Update `movementBodyYaw` when the camera rig turns the avatar heading
    /// in lockstep (`CameraRigMode.follow` or `.mouselook`).
    func noteCameraCoupledAvatarYaw(_ yaw: Float) {
        movementBodyYaw = CameraRigCouplingPolicy.wrapAngle(yaw)
    }

    /// Shell-carried `setMovement` (trunk `ViewerSession.kt:5914`).
    /// Applies the trunk rule locally — AutoPilot cancel, run rule,
    /// locomotion snapshot, body-yaw update (see
    /// `MovementSessionApply`) — and records the dispatch. It does
    /// NOT send an AgentUpdate: base has no `setMovement` with
    /// turn/mouselook/fromAutoPilot (B346-1), so `movementWireState`
    /// stays `.pendingBaseGapB346_1` until the base verb lands.
    /// When it lands, this is the one place that gains the send.
    func setMovement(_ state: MovementControlState) {
        let currentMovementAutoPilot: MovementAutoPilotState
        switch movementAutoPilotState {
        case .idle:
            currentMovementAutoPilot = .idle
        case .following:
            currentMovementAutoPilot = .following
        case .walkingTo:
            currentMovementAutoPilot = .walkingTo
        }
        let applied = MovementSessionApply.apply(
            state,
            alwaysRun: quickPrefsAlwaysRun,
            currentAutoPilot: currentMovementAutoPilot,
            isSeated: movementLocomotion.isSeated)
        if applied.autoPilot == .idle {
            movementAutoPilotState = .idle
            radarAutoPilotEngine.stop()
        }
        movementLocomotion = applied.locomotion
        movementBodyYaw = applied.bodyYaw
        hasVerifiedHeadingYaw = true
        lastDispatchedMovement = state
        if !state.fromAutoPilot && state.hasInput {
            onManualMovement?(state.forward, state.strafe, state.up, state.turn)
        }
    }

    /// Start the W1 dispatch loop. Called by the future world view
    /// when it becomes active. Idempotent — a running loop is left
    /// alone. Subscribes the loop to `worldInputController`
    /// movement pulses (W2) for as long as it runs.
    func startMovementDispatch() {
        guard movementDispatchLoop == nil else { return }
        let loop = MovementDispatchLoop(feed: self, sink: self)
        movementDispatchLoop = loop
        worldInputController.onMovementPulse = { [weak loop] action in
            loop?.pulse(action)
        }
        loop.start()
    }

    /// Stop the W1 dispatch loop (the trunk's inactive branch):
    /// cancel the loop, drop the pulse subscription, clear held
    /// input, and dispatch a zero movement state.
    func stopMovementDispatch() {
        movementDispatchLoop?.stop()
        movementDispatchLoop = nil
        worldInputController.onMovementPulse = nil
        worldInputController.clearHeld()
        setMovement(.zero)
    }
}

// MARK: - Movement pad + control style (mirror cycle 347 W6, Android a60b1d1c)
//
// The W6 pad wiring in iOS parameters. `setMovementControlStyle`
// is the SINGLE choke point for style changes — the corner
// toggle AND the QuickPrefs movement section both go through
// it, so the §10.5 stale-stick fix (reset the joystick on
// EVERY style change) holds on both paths. The QuickPrefs
// movement section (staged-344 `QuickPrefsViews.swift`) must
// call it at landing time instead of writing
// `MovementPreferences` directly — see LANDING-NOTE.md §3.
// 338-GATED: `setTouchJoystick` is the staged-338
// `WorldInput.swift` fold; `MovementControlStyle` /
// `TouchJoystickState` / `MovementPreferences` are staged-338.
// 346-GATED: `movementDispatchLoop` + `MovementStepPulse`
// are staged-346.

extension SessionBridge {

    /// Set the movement control style (Android
    /// `ViewerHost.setMovementControlStyle`). Persists the
    /// style, publishes it, and — on an actual CHANGE —
    /// resets the joystick state to NEUTRAL everywhere: the
    /// stored dispatch-feed state, the controller fold
    /// (`setTouchJoystick(.neutral)`), and the pad view (via
    /// the reset epoch). A same-style call is a no-op: it
    /// must not kill an active stick for no reason (D347-10).
    func setMovementControlStyle(_ style: MovementControlStyle) {
        guard style != movementControlStyle else { return }
        movementControlStyle = style
        MovementPreferences.setControlStyle(style)
        movementJoystickState = .neutral
        worldInputController.setTouchJoystick(.neutral)
        movementJoystickResetEpoch += 1
    }

    /// Report a joystick state from the pad (staged-338
    /// `VirtualTouchJoystick.onStateChanged`). Stores it for
    /// the dispatch feed and folds it into the controller
    /// axes (the 338 fold).
    func setMovementJoystick(_ state: TouchJoystickState) {
        movementJoystickState = state
        worldInputController.setTouchJoystick(state)
    }

    /// Report the held on-screen pad buttons (W6 DPad column
    /// + W7 Fly Up/Down). The dispatch loop reads them through
    /// `movementPressedButtons`.
    func noteMovementPadPressed(_ pressed: MovementPressedButtons) {
        movementPressedButtonsState = pressed
    }

    /// Fire a tap step from an on-screen pad button (W4/W6/W7):
    /// a DPad tap or a Fly Up/Down tap that passed the 220 ms
    /// hold gate. Forwards to the dispatch loop with the trunk
    /// defaults (350 ms, 0.28 rad turn orbit —
    /// `MovementDispatchLoop.tapStep`); no-op while the loop
    /// is not running.
    func movementTapStep(_ channel: MovementStepPulse.Channel, direction: Int) {
        movementDispatchLoop?.tapStep(channel, direction: direction)
    }
}

// MARK: - WearablesTransport conformance

extension SessionBridge: WearablesTransport {
    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    var hasCircuit: Bool {
        isConnected && session != nil
    }

    /// `linkpoint-base` does not yet export live wearable packet verbs
    /// (`AgentWearablesRequest`, `AgentWearablesUpdate`,
    /// `AgentIsNowWearing`, `AgentSetAppearance`,
    /// `RezSingleAttachmentFromInv`, `ObjectDetach`). Keep this false
    /// so live packet-backed actions gate cleanly while COF inspection
    /// and save-outfit creation run against existing inventory verbs.
    var supportsLiveWearablePackets: Bool { false }

    var currentInventorySnapshot: InventorySnapshot {
        inventorySnapshot
    }

    func canAddOutfit(layer: String?) -> Bool {
        _ = layer
        return true
    }

    func canRemoveOutfit(layer: String?) -> Bool {
        _ = layer
        return true
    }

    func canDetach(itemId: UUID) -> Bool {
        _ = itemId
        return true
    }

    func sendAgentWearablesRequest() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentWearablesUpdate(
        serial: Int64,
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        _ = serial
        _ = wearables
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentIsNowWearing(
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        _ = wearables
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentSetAppearance() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func rezSingleAttachmentFromInv(
        itemId: UUID,
        name: String,
        description: String,
        attachPoint: Int
    ) async -> Bool {
        _ = itemId
        _ = name
        _ = description
        _ = attachPoint
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func detachObject(itemId: UUID) async -> Bool {
        _ = itemId
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func fetchInventoryFolder(id: UUID) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fetchInventoryFolder(id: id) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func createInventoryFolder(parentId: UUID, name: String) async throws -> UUID {
        guard case .connected = state, let session,
              let parent = Uuid.companion.parse(text: parentId.uuidString) else {
            throw InventoryBridgeError.noSession
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UUID, Error>) in
            session.createInventoryFolder(parentId: parent, name: name, typeDefault: -1) { createdId, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let createdUUID = createdId.flatMap { UUID(uuidString: "\($0)") }
                guard let validId = createdUUID,
                      InventorySnapshot.isValidCreatedFolderId(validId, parentId: parentId) else {
                    continuation.resume(throwing: InventoryBridgeError.invalidCreatedFolderId)
                    return
                }
                continuation.resume(returning: validId)
            }
        }
    }

    func createInventoryLink(
        folderId: UUID,
        targetId: UUID,
        assetType: Int,
        invType: Int,
        name: String,
        description: String
    ) async -> UUID {
        guard case .connected = state, let session,
              let cap = (session.capabilities.value_ as? [String: String])?["InventoryAPIv3"],
              !cap.isEmpty else {
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: false, aisIdExtracted: false,
                udpSent: false, returnedIdParses: false)
            return outcome == .targetIdFallback ? targetId : UUID()
        }

        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        guard let url = URL(string: "\(trimmedCap)/category/\(folderId.uuidString.lowercased())") else {
            return UUID()
        }

        let payload: [String: Any] = [
            "links": [[
                "linked_id": targetId.uuidString.lowercased(),
                "type": assetType,
                "inv_type": invType,
                "name": AgentWearablesCofSyncPolicy.linkNameTruncated(name),
                "desc": description,
            ]],
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return UUID()
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/llsd+json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200...299).contains(status)
            let extracted = Self.extractAisLinkUUID(from: data)
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: ok,
                aisIdExtracted: extracted != nil,
                udpSent: false,
                returnedIdParses: true)
            switch outcome {
            case .aisReturnedId:
                return extracted ?? targetId
            case .targetIdFallback:
                return targetId
            case .freshRandomId:
                return UUID()
            }
        } catch {
            return UUID()
        }
    }

    func deleteInventoryItem(itemId: UUID) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            removeInventoryItem(itemId: itemId) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    func refreshInventorySnapshot() async -> InventorySnapshot {
        let refresh: () -> Void = self.refreshInventorySnapshot
        refresh()
        return inventorySnapshot
    }

    private static func extractAisLinkUUID(from data: Data) -> UUID? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let idStr = obj["item_id"] as? String, let uuid = UUID(uuidString: idStr) {
            return uuid
        }
        if let links = obj["links"] as? [[String: Any]],
           let first = links.first,
           let idStr = (first["item_id"] as? String) ?? (first["id"] as? String),
           let uuid = UUID(uuidString: idStr) {
            return uuid
        }
        return nil
    }
}
