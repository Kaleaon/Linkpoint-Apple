// Linkpoint for iOS — 3D rendering backend selector (mirror cycle 177).
//
// Swift-side mirror of Linkpoint-Android trunk commit `24c0ee3d`
// ("feat: implement 3D rendering backend selector", parent
// `e62cc9fb`, committed 2026-12-05 10:54 CST — 32 files,
// +7869/−783). Only the selector abstraction is mirrored here —
// the backend enum, the environment probe, the auto-fallback rule,
// and engine re-initialization via keyed UI state — translated
// to iOS parameters. The GLES renderer itself
// (`GlesWorldRenderer` / `GlesShaderLibrary` / `Gles*`, ~5,000
// lines) is Android/OpenGL-specific and is NOT copied: Metal is
// the only Apple backend.
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - Backends: Metal (Filament) and Reduced Metal. The trunk
//   offers Filament vs OpenGL ES; iOS offers full Metal vs a
//   reduced-quality Metal tier (lower resolution scale, no
//   shadows/glow — the degradation the renderer leg applies
//   when full Metal cannot start or the device is constrained).
//   The fallback path is graceful degradation, never a GLES
//   port. The no-world placeholder ConnectedView already shows
//   is the last resort when even Reduced Metal cannot start.
// - Probe: the trunk reads Android `ConfigurationInfo.reqGlEsVersion`
//   via ActivityManager; iOS reads the real Metal device
//   (`MTLCreateSystemDefaultDevice`) and its Metal 3 feature
//   family (`MTLGPUFamily.common3`, the Filament Metal floor).
//   No invented GPU API: every read below is a real Metal call,
//   and the no-Metal fallback reports the same unknown the
//   trunk's `(0, 0)` decode reports.
// - Keyed re-init: the trunk keys `WorldScreen` by
//   `renderEngineBackend` inside `movableContentOf` (Root.kt);
//   iOS keys the world placeholder in ConnectedView by
//   `bridge.renderBackend` (`.id(...)`), so the same key tears
//   down and remounts the Metal world view when it lands.
// - Persistence: the trunk stores the flat SharedPreferences
//   key `render_engine_backend`; iOS stores `renderBackendKey`
//   in the per-account `GraphicsRenderPreferences` blob (the
//   cycle-116 store pattern). The key is pinned in the doc for
//   cross-platform debugging.
// - The Metal world view does not exist yet (O116.5 stands):
//   this selector persists, probes, and exposes status; the
//   renderer leg applies it. Nothing here claims a Metal
//   engine exists, and no frame-rate sample is fabricated.
//
// Trunk sources, pinned file:line (commit `24c0ee3d`):
// - `world/WorldRenderEngine.kt` — `RenderEngineBackend` enum
//   (FILAMENT/OPENGL_ES, DEFAULT=FILAMENT, `byKey`) + the
//   `WorldRenderEngine` shared contract both renderers implement.
//   The iOS `WorldRenderEngine` protocol is the renderer leg's
//   work — this cycle mirrors the enum + the probe + the status,
//   not the 40-member contract (no engine exists to implement it).
// - `world/RenderBackendProbe.kt` — `RenderBackendStatus`,
//   `decodeGlEsVersion`, `detectDeviceGlEsVersion`,
//   `evaluatePreFlight`, `buildInitFailureFallback`,
//   `createEngineWithFallback`.
// - `ViewerHost.kt` — `renderEngineBackend` /
//   `renderBackendStatus` flows, `setRenderEngineBackend`,
//   `updateRenderBackendStatus`, `dismissRenderFallbackNotice`,
//   `openSettingsRequested`.
// - `data/Prefs.kt` — `renderEngineBackendKey`.
// - `ui/GraphicsSettingsSection.kt` — the "3D Render Engine"
//   section (radio rows + status card).
// - `ui/Root.kt` — `key(renderEngineBackend)` around WorldScreen.
// - `ui/WorldScreen.kt` — `remember(renderEngineBackend)` engine
//   creation, the fallback banner, `[engineLabel]` in the stats.
// - `world/shared/SharedSceneCuller.kt` — the backend-agnostic
//   2-pass culler (+ `LocalLightBudgeter` in the same file).
// - `world/shared/SharedAvatarPoseCoordinator.kt` — the
//   backend-agnostic pose coordinator (joint-override sync).
// - `world/shared/SharedSceneDiagnostics.kt` — the
//   backend-agnostic diagnostics snapshot builder.
// - Tests: `FilamentSharedCoreTest.kt` (390 lines) +
//   `GlesEngineTest.kt` (137 lines) — transliterated as vectors
//   R60i in `docs/MIRROR-CYCLE-177.md`, not as XCTest: the
//   trunk tests are JVM tests the same way, and the GLES half
//   has no iOS target at all.

import Foundation
#if canImport(Metal)
    import Metal
#endif

// MARK: - Backend enum (trunk `RenderEngineBackend`)

/// Selectable 3D rendering backend for Linkpoint's world viewport.
///
/// The trunk's two backends are Filament (PBR) and OpenGL ES
/// (Lumiya-inspired). iOS has one GPU API — Metal — so the
/// choice is between full Metal (Filament) and Reduced Metal
/// (the graceful-degradation tier the auto-fallback picks when
/// full Metal cannot start). There is deliberately no third
/// "no world" case: the placeholder ConnectedView shows IS the
/// no-world state, not a backend.
enum RenderBackend: String, CaseIterable, Codable, Equatable {
    case metal
    case metalReduced = "metal_reduced"

    var key: String { rawValue }

    var label: String {
        switch self {
        case .metal: return "Metal (Filament)"
        case .metalReduced: return "Reduced Metal"
        }
    }

    var shortLabel: String {
        switch self {
        case .metal: return "Metal"
        case .metalReduced: return "Reduced"
        }
    }

    var summary: String {
        switch self {
        case .metal:
            return "Physically based PBR materials, sky IBL, cascaded sun shadows, and bloom"
        case .metalReduced:
            return "Reduced-quality Metal — lower resolution scale, no shadows or glow — for devices where full Metal cannot start"
        }
    }

    /// The trunk's `DEFAULT` is Filament; the iOS default is its
    /// translation, full Metal.
    static let `default`: RenderBackend = .metal

    /// The trunk's `byKey`: case-insensitive, unknown keys fall
    /// back to the default (never nil, never a crash on a stored
    /// key a build does not know).
    static func byKey(_ key: String?) -> RenderBackend {
        guard let key else { return .default }
        return RenderBackend.allCases.first { $0.key.lowercased() == key.lowercased() } ?? .default
    }
}

// MARK: - Metal capability (trunk `detectDeviceGlEsVersion`)

/// What the environment probe found on this device: the Metal
/// device (if any) and whether it clears the Metal 3 feature
/// family the Filament Metal backend needs. The trunk reports
/// `(major, minor)` OpenGL ES; iOS reports a device + a feature
/// family — the same question ("can the full backend run here?")
/// asked through the platform's own API.
struct MetalCapability: Equatable {
    var deviceAvailable: Bool
    var deviceName: String?
    /// `MTLGPUFamily.common3` — the Metal 3 feature set. False
    /// covers both "no Metal device" and "device predates Metal 3".
    var supportsMetal3Features: Bool

    /// True only when full Metal can run: a device exists AND it
    /// clears the Metal 3 family.
    var supportsFullMetal: Bool { deviceAvailable && supportsMetal3Features }

    /// Human-readable GPU badge, the iOS twin of the trunk's
    /// `detectedGlesLabel` ("OpenGL ES 3.2"). Unknown devices
    /// report "Metal unavailable", never a guessed model name.
    var label: String {
        guard deviceAvailable else { return "Metal unavailable" }
        let name = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, !name.isEmpty {
            return supportsMetal3Features ? "\(name) · Metal 3" : "\(name) · Metal"
        }
        return supportsMetal3Features ? "Metal 3 device" : "Metal device"
    }

    static let unavailable = MetalCapability(
        deviceAvailable: false, deviceName: nil, supportsMetal3Features: false
    )
}

// MARK: - Backend status (trunk `RenderBackendStatus`)

/// Concrete 3D render engine instance active in `WorldViewportHostController`.
/// Separates the requested backend preference from the engine actually running
/// so `GraphicsSettingsView` and diagnostics never label `MetalWorldRenderEngine`
/// as "Metal (Filament)".
enum ActiveRenderEngine: String, Equatable, Codable {
    case filamentMetal = "filament_metal"
    case metalReduced = "metal_reduced"

    var label: String {
        switch self {
        case .filamentMetal: return RenderBackend.metal.label
        case .metalReduced: return RenderBackend.metalReduced.label
        }
    }

    static func defaultFor(backend: RenderBackend) -> ActiveRenderEngine {
        switch backend {
        case .metal: return .filamentMetal
        case .metalReduced: return .metalReduced
        }
    }
}

/// Live status snapshot of Linkpoint's 3D render engine
/// selection, detected Metal capability, and whether an
/// automatic fallback from full Metal to Reduced Metal occurred.
/// Field-for-field the trunk's `RenderBackendStatus`, with the
/// GLES version pair replaced by the Metal capability above.
struct RenderBackendStatus: Equatable {
    var requestedBackend: RenderBackend
    var activeBackend: RenderBackend
    var activeEngine: ActiveRenderEngine
    var capability: MetalCapability
    var fallbackOccurred: Bool
    var fallbackReason: String?
    var noticeDismissed: Bool

    init(
        requestedBackend: RenderBackend,
        activeBackend: RenderBackend,
        activeEngine: ActiveRenderEngine? = nil,
        capability: MetalCapability,
        fallbackOccurred: Bool,
        fallbackReason: String?,
        noticeDismissed: Bool
    ) {
        self.requestedBackend = requestedBackend
        self.activeBackend = activeBackend
        self.activeEngine = activeEngine ?? ActiveRenderEngine.defaultFor(backend: activeBackend)
        self.capability = capability
        self.fallbackOccurred = fallbackOccurred
        self.fallbackReason = fallbackReason
        self.noticeDismissed = noticeDismissed
    }

    /// Returns a copy stamped with the concrete engine instance that actually
    /// started, keeping `activeBackend` consistent when running Reduced Metal.
    func withActiveEngine(_ engine: ActiveRenderEngine) -> RenderBackendStatus {
        var copy = self
        copy.activeEngine = engine
        switch engine {
        case .filamentMetal:
            copy.activeBackend = .metal
        case .metalReduced:
            copy.activeBackend = .metalReduced
        }
        return copy
    }

    /// True when the in-viewport auto-fallback banner should be
    /// visible to the user (the trunk's `showFallbackBanner`).
    var showFallbackBanner: Bool { fallbackOccurred && !noticeDismissed }

    /// One line for Settings and Diagnostics: the detected GPU,
    /// the active engine, and the fallback reason when one fired.
    var statusLine: String {
        var line = "\(capability.label) · active: \(activeEngine.label)"
        if fallbackOccurred, let reason = fallbackReason, !reason.isEmpty {
            line += " · \(reason)"
        }
        return line
    }

    static func initial(requested: RenderBackend, capability: MetalCapability) -> RenderBackendStatus {
        RenderBackendProbe.evaluatePreFlight(requested: requested, capability: capability)
    }
}

// MARK: - Probe + guarded factory (trunk `RenderBackendProbe`)

/// Capability probe and guarded renderer selection.
///
/// Probes the device's Metal capability before constructing
/// Filament (`Engine.create` needs Metal 3 on Apple) and wraps
/// engine initialization in a fail-safe guard so a device
/// without Metal, a pre-Metal-3 GPU, or a fatal initialization
/// error degrades to Reduced Metal instead of crashing the 3D
/// viewport. The trunk's `createEngineWithFallback` returns an
/// engine instance; iOS returns the SELECTION only — the Metal
/// world view does not exist yet (O116.5), so there is no engine
/// to construct. The renderer leg calls this and builds the
/// engine for the returned backend.
enum RenderBackendProbe {
    /// Probe the device's Metal capability via the real Metal
    /// API, without opening a render pipeline. The trunk probes
    /// without opening EGL; iOS probes without opening a
    /// `MTLRenderPipelineState` — same rule, platform API.
    static func detectMetalCapability() -> MetalCapability {
        #if canImport(Metal)
            guard let device = MTLCreateSystemDefaultDevice() else {
                return .unavailable
            }
            return MetalCapability(
                deviceAvailable: true,
                deviceName: device.name,
                supportsMetal3Features: device.supportsFamily(.common3)
            )
        #else
            // No Metal (SwiftPM on Linux): report the same unknown
            // the trunk's `(0, 0)` decode reports — never a guess.
            return .unavailable
        #endif
    }

    /// Pure pre-flight decision for whether `requested` can
    /// proceed directly or must fall back to Reduced Metal
    /// before touching native Filament APIs. Branch-for-branch
    /// the trunk's `evaluatePreFlight`, with the GLES-version
    /// test replaced by the Metal-capability test.
    static func evaluatePreFlight(
        requested: RenderBackend,
        capability: MetalCapability
    ) -> RenderBackendStatus {
        if requested == .metal && !capability.supportsFullMetal {
            return RenderBackendStatus(
                requestedBackend: requested,
                activeBackend: .metalReduced,
                capability: capability,
                fallbackOccurred: true,
                fallbackReason: "This device reports \(capability.label), while full Metal requires a Metal 3 device. Linkpoint automatically switched to Reduced Metal.",
                noticeDismissed: false
            )
        }
        return RenderBackendStatus(
            requestedBackend: requested,
            activeBackend: requested,
            capability: capability,
            fallbackOccurred: false,
            fallbackReason: nil,
            noticeDismissed: false
        )
    }

    /// Build a fallback status after a runtime Metal
    /// initialization failure. The trunk always falls back to
    /// OpenGL ES; iOS falls back to Reduced Metal — unless the
    /// request already WAS Reduced Metal, in which case the
    /// active backend stays Reduced Metal and the reason says
    /// the world stays on its placeholder (there is no third
    /// backend to fall to, and inventing one would fake parity).
    static func buildInitFailureFallback(
        requested: RenderBackend,
        capability: MetalCapability,
        error: Error
    ) -> RenderBackendStatus {
        let detail = (error as NSError).localizedDescription
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = detail.isEmpty ? String(describing: type(of: error)) : String(detail.prefix(120))
        if requested == .metalReduced {
            return RenderBackendStatus(
                requestedBackend: requested,
                activeBackend: .metalReduced,
                capability: capability,
                fallbackOccurred: true,
                fallbackReason: "Reduced Metal could not initialize on this device (\(clipped)). The 3D world stays on its placeholder.",
                noticeDismissed: false
            )
        }
        return RenderBackendStatus(
            requestedBackend: requested,
            activeBackend: .metalReduced,
            capability: capability,
            fallbackOccurred: true,
            fallbackReason: "Metal could not initialize on this device (\(clipped)). Linkpoint automatically switched to Reduced Metal.",
            noticeDismissed: false
        )
    }

    /// Marker written before a full-Metal (Filament) engine start
    /// and cleared once the engine is ready (Android #856
    /// `encodeRenderAttemptMarker`). The trunk encodes
    /// `filament:<api>`; iOS has one GPU API, so the pair is
    /// `<backend key>:metal` — the two-part shape is kept so a
    /// malformed leftover is rejected, never guessed at.
    static func encodeRenderAttemptMarker(backend: RenderBackend) -> String {
        "\(backend.key):metal"
    }

    /// Decide whether a leftover render-attempt `marker` from a
    /// previous process means that attempt died before an engine
    /// was ready (native crash / process death) and the persisted
    /// backend must auto-revert to Reduced Metal instead of
    /// retrying the same Filament configuration on every launch
    /// (Android #856 `interruptedRenderAttemptDetail`). Returns a
    /// short human-readable detail for the fallback notice, or
    /// nil when no recovery is needed: no marker, a malformed
    /// marker, a marker for the reduced tier, or the user already
    /// switched to Reduced Metal. Key matching is exact — the
    /// forgiving `byKey` default must never turn garbage into a
    /// recovery.
    static func interruptedRenderAttemptDetail(
        marker: String?,
        persistedBackend: RenderBackend
    ) -> String? {
        guard let marker else { return nil }
        let parts = marker.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        guard parts[0] == RenderBackend.metal.key, parts[1] == "metal" else { return nil }
        guard persistedBackend == .metal else { return nil }
        return "previous Metal (Filament) start did not finish"
    }

    /// Fallback status for an interrupted full-Metal start, or
    /// nil when `interruptedRenderAttemptDetail` finds nothing to
    /// recover. The caller persists the reversion to Reduced
    /// Metal; this stays pure so every rule is testable without
    /// a device or defaults.
    static func buildInterruptedAttemptFallback(
        requested: RenderBackend,
        capability: MetalCapability,
        marker: String?
    ) -> RenderBackendStatus? {
        guard let detail = interruptedRenderAttemptDetail(
            marker: marker,
            persistedBackend: requested
        ) else { return nil }
        return RenderBackendStatus(
            requestedBackend: requested,
            activeBackend: .metalReduced,
            capability: capability,
            fallbackOccurred: true,
            fallbackReason: "\(detail). Linkpoint automatically switched to Reduced Metal.",
            noticeDismissed: false
        )
    }

    /// Resolve the backend selection for `requested` against the
    /// live device capability: pre-flight first, then the
    /// requested backend when it clears. The renderer leg calls
    /// this when it builds the world view and reports a runtime
    /// failure through `buildInitFailureFallback` — this function
    /// never constructs an engine, because no engine exists yet.
    static func createEngineSelection(
        requested: RenderBackend,
        capability: MetalCapability = detectMetalCapability()
    ) -> (backend: RenderBackend, status: RenderBackendStatus) {
        let preFlight = evaluatePreFlight(requested: requested, capability: capability)
        return (preFlight.activeBackend, preFlight)
    }
}

// MARK: - Shared avatar pose coordinator (trunk `SharedAvatarPoseCoordinator`)

// The trunk coordinator owns `.anim` keyframe blending,
// `VisualParams` shape morphing, `alt_inverse_bind_matrix`
// joint position overrides, BoM classic-slot visibility, ARC
// JellyDoll evaluation, Animesh stepping, bone palette
// flattening, and rigid/rigged attachment world transforms —
// none of which exists on iOS yet (no `.anim` player, no rig
// model — the cycle-175 iOS leg landed the solver, not the
// player). What IS translatable now is the coordinator's
// CONTRACT: per-avatar state keyed by local id, and the joint-
// override sync that marks affected skeletons dirty so the next
// pose step picks the overrides up. The blending/morphing/
// skinning halves stay with the renderer leg; inventing them
// here would fake a player that does not exist.

/// Per-avatar pose state: the fields the coordinator tracks
/// between pose steps. `jointPosOverrides` are the
/// `alt_inverse_bind_matrix` joint position overrides
/// aggregated from the avatar's currently loaded rigged
/// attachments; `overridesDirty` is set by `updateJointOverrides`
/// so the next pose step re-skins the affected skeleton.
struct AvatarPoseState: Equatable {
    var localId: Int64
    var lastPos: SIMD3<Float>
    var speedMps: Float
    var phaseSeconds: Float
    var poseRevision: Int64
    var jellyDolled: Bool
    var jointPosOverrides: [String: SIMD3<Float>]
    var overridesDirty: Bool

    init(localId: Int64, lastPos: SIMD3<Float> = SIMD3<Float>(0, 0, 0)) {
        self.localId = localId
        self.lastPos = lastPos
        self.speedMps = 0
        self.phaseSeconds = 0
        self.poseRevision = 0
        self.jellyDolled = false
        self.jointPosOverrides = [:]
        self.overridesDirty = false
    }
}

/// Backend-agnostic avatar pose coordinator, shared by full
/// Metal and Reduced Metal. Owns the per-avatar states and the
/// joint-override sync; the pose stepping itself rides the
/// renderer leg's `.anim` player when it lands.
final class AvatarPoseCoordinator {
    private var states: [Int64: AvatarPoseState] = [:]
    private var animeshStates: [Int64: AvatarPoseState] = [:]
    private var poserOverrides = PoseRiggedUnifyPolicy.SelfPoserOverrides()
    /// Local-only animation preview UUID active on the self avatar (never sent to simulator).
    private(set) var selfLocalPreviewAnimationId: UUID?

    /// The max avatar complexity (ARC) the JellyDoll evaluation
    /// enforces — the trunk's `maxAvatarComplexity` (default
    /// `AvatarComplexity.DEFAULT_MAX_COMPLEXITY`, 350,000 in the
    /// Ultra preset). iOS pins the trunk default; the renderer
    /// leg wires it to the stored ARC pref.
    var maxAvatarComplexity: Int = 350_000

    /// Latest evaluated self `AvatarComplexityReport` published by `stepAvatarPoses`.
    private(set) var selfComplexityReport: AvatarComplexityReport?

    /// Invoked only when `selfComplexityReport` changes so SwiftUI observers do not re-render every frame.
    var onSelfComplexityChanged: ((AvatarComplexityReport?) -> Void)?

    /// Publish a newly evaluated self complexity report, suppressing redundant notifications when unchanged.
    @discardableResult
    func updateSelfComplexity(_ report: AvatarComplexityReport?) -> Bool {
        guard selfComplexityReport != report else { return false }
        selfComplexityReport = report
        onSelfComplexityChanged?(report)
        return true
    }

    /// Per-avatar render overrides (`alwaysRender` / `doNotRender`) keyed by
    /// avatar UUID, synced from `RenderingSettingsStore` for both Metal and
    /// Filament renderers.
    var avatarRenderOverrides: [UUID: AvatarRenderSetting] = [:]

    /// Always render friends in full detail above the ARC
    /// ceiling (Android `always_show_friends`, default off).
    /// Synced from the shell pref; safety and explicit
    /// per-avatar overrides still win.
    var alwaysShowFriends: Bool = false

    /// Toggles a local-only animation preview overlay on the self avatar without
    /// transmitting any `AgentAnimation` packet. Returns `true` when `animationId`
    /// is now actively previewing, or `false` when the preview was cleared.
    @discardableResult
    func toggleLocalPreviewAnimation(_ animationId: UUID) -> Bool {
        guard animationId != AnimationExplorerPolicy.zeroUUID else { return false }
        let next: UUID? = (selfLocalPreviewAnimationId == animationId) ? nil : animationId
        selfLocalPreviewAnimationId = next
        markAllTrackedAvatarsDirty()
        return next != nil
    }

    /// Idempotent set/clear of the local-only preview
    /// overlay (c915 Pose Stand offline preview): setting
    /// the id already showing is a no-op, unlike the
    /// toggle above. Zero UUID clears. Never transmitted.
    @discardableResult
    func setLocalPreviewAnimation(_ animationId: UUID?) -> Bool {
        let next = (animationId == AnimationExplorerPolicy.zeroUUID)
            ? nil : animationId
        guard next != selfLocalPreviewAnimationId else {
            return next != nil
        }
        selfLocalPreviewAnimationId = next
        markAllTrackedAvatarsDirty()
        return next != nil
    }

    /// Clears any active local-only animation preview overlay on the self avatar.
    func clearLocalPreviewAnimation() {
        guard selfLocalPreviewAnimationId != nil else { return }
        selfLocalPreviewAnimationId = nil
        markAllTrackedAvatarsDirty()
    }

    /// Returns the active local preview animation UUID strictly for the self avatar.
    func localPreviewAnimationId(isSelf: Bool) -> UUID? {
        isSelf ? selfLocalPreviewAnimationId : nil
    }

    private func markAllTrackedAvatarsDirty() {
        for avatarId in states.keys {
            if var existing = states[avatarId] {
                existing.overridesDirty = true
                states[avatarId] = existing
            }
        }
    }

    /// Live self-only poser bone rotation overrides (`G-454-2`).
    /// Assigning a different map dirties every tracked avatar state;
    /// re-assigning an identical map is a no-op so skeletons stay clean.
    var selfPoserOverrides: [String: PoserQuat] {
        get { poserOverrides.map }
        set {
            let dirtied = poserOverrides.set(newValue, trackedAvatarIds: Array(states.keys))
            for avatarId in dirtied {
                if var existing = states[avatarId] {
                    existing.overridesDirty = true
                    states[avatarId] = existing
                }
            }
        }
    }

    /// Live self-only poser bone position offsets in meters.
    /// Assigning a different map dirties every tracked avatar state.
    var selfPoserPositionOverrides: [String: PoserPositionOffset] {
        get { poserOverrides.positionMap }
        set {
            let dirtied = poserOverrides.setPositions(newValue, trackedAvatarIds: Array(states.keys))
            for avatarId in dirtied {
                if var existing = states[avatarId] {
                    existing.overridesDirty = true
                    states[avatarId] = existing
                }
            }
        }
    }

    /// Returns the active poser quaternion overrides strictly for the local
    /// user's own avatar (`isSelf == true`); remote avatars and Animesh always
    /// receive an empty dictionary (`PoseRiggedUnifyPolicy.SelfPoserOverrides`).
    func poserOverrides(isSelf: Bool) -> [String: PoserQuat] {
        poserOverrides.overrides(isSelf: isSelf)
    }

    /// Returns the active poser position offsets strictly for the local
    /// user's own avatar (`isSelf == true`); remote avatars and Animesh always
    /// receive an empty dictionary.
    func poserPositionOverrides(isSelf: Bool) -> [String: PoserPositionOffset] {
        poserOverrides.positionOverrides(isSelf: isSelf)
    }

    /// Tracked avatar local IDs currently managed by the coordinator.
    var trackedAvatarIds: [Int64] {
        Array(states.keys)
    }

    /// Tracks an Animesh object only when `PoseRiggedUnifyPolicy.tracksAnimesh`
    /// allows it (mesh-sculpt only). Non-mesh objects are pruned if stale.
    @discardableResult
    func trackAnimesh(localId: Int64, sculptKind: PoseRiggedUnifyPolicy.SculptKind) -> Bool {
        guard PoseRiggedUnifyPolicy.tracksAnimesh(sculpt: sculptKind) else {
            animeshStates.removeValue(forKey: localId)
            return false
        }
        if animeshStates[localId] == nil {
            animeshStates[localId] = AvatarPoseState(localId: localId)
        }
        return true
    }

    /// Returns tracked Animesh pose state if the object is mesh-sculpt tracked.
    func animeshState(for localId: Int64) -> AvatarPoseState? {
        animeshStates[localId]
    }

    /// State for `localId`, creating it on first use (the trunk
    /// creates states lazily the same way).
    func state(for localId: Int64) -> AvatarPoseState {
        if let existing = states[localId] { return existing }
        let created = AvatarPoseState(localId: localId)
        states[localId] = created
        return created
    }

    /// Synchronize `alt_inverse_bind_matrix` joint position
    /// overrides aggregated from currently loaded rigged
    /// attachments. Marks affected states dirty so the next pose
    /// step updates affected skeletons immediately; states whose
    /// overrides did not change are left clean (the trunk's
    /// `updateJointOverrides` contract).
    func updateJointOverrides(_ avatarSkins: [Int64: [String: SIMD3<Float>]]) {
        for (avatarId, overrides) in avatarSkins {
            var state = state(for: avatarId)
            if state.jointPosOverrides != overrides {
                state.jointPosOverrides = overrides
                state.overridesDirty = true
                states[avatarId] = state
            }
        }
        // Avatars whose skins vanished lose their overrides and
        // go dirty too, so the next step un-applies them. The
        // stale ids are collected first: updating values while
        // iterating the dictionary's keys is not a shape to
        // lean on.
        let staleIds = states.keys.filter { avatarSkins[$0] == nil }
        for avatarId in staleIds {
            var state = states[avatarId]!
            if !state.jointPosOverrides.isEmpty {
                state.jointPosOverrides = [:]
                state.overridesDirty = true
                states[avatarId] = state
            }
        }
    }

    /// The pose step consumed this avatar's overrides: clear the
    /// dirty flag (and bump the revision, so diagnostics can
    /// tell a re-skinned skeleton from a stale one).
    func notePoseStepped(localId: Int64, phaseSeconds: Float) {
        guard var state = states[localId] else { return }
        state.overridesDirty = false
        state.phaseSeconds = phaseSeconds
        state.poseRevision += 1
        states[localId] = state
    }

    /// Resets self poser overrides and joint position overrides, marking the
    /// target avatar (or all tracked avatars when `localId` is nil) dirty so
    /// the next pose step forces a local skeleton re-skin.
    @discardableResult
    func resetSkeleton(for localId: Int64? = nil) -> [Int64] {
        _ = poserOverrides.set([:], trackedAvatarIds: [])
        let targetIds: [Int64]
        if let localId {
            _ = state(for: localId)
            targetIds = [localId]
        } else {
            targetIds = Array(states.keys)
        }
        for avatarId in targetIds {
            guard var existing = states[avatarId] else { continue }
            existing.jointPosOverrides = [:]
            existing.phaseSeconds = 0
            existing.overridesDirty = true
            states[avatarId] = existing
        }
        return targetIds
    }

    /// Whether a pose state has been initialized for `localId`.
    func hasState(for localId: Int64) -> Bool {
        states[localId] != nil
    }

    /// Advance per-avatar kinematics, animation phase, and JellyDoll state.
    /// Increments `poseRevision` only when pose-affecting state changes
    /// (first frame, movement, flight transition, or dirty joint overrides).
    @discardableResult
    func updateAvatarPose(
        localId: Int64,
        position: SIMD3<Float>,
        velocity: SIMD3<Float> = SIMD3<Float>(0, 0, 0),
        dt: Float,
        isFlying: Bool = false,
        jellyDolled: Bool = false
    ) -> AvatarPoseState {
        let isNew = states[localId] == nil
        var current = states[localId] ?? AvatarPoseState(localId: localId, lastPos: position)
        let clampedDt = max(dt, 0)
        let delta = position - current.lastPos
        let deltaLen = (delta.x * delta.x + delta.y * delta.y + delta.z * delta.z).squareRoot()
        let displacementSpeed: Float = clampedDt > 1e-4 ? (deltaLen / clampedDt) : 0
        let velocitySpeed = (velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z).squareRoot()
        let speed = max(displacementSpeed, velocitySpeed)
        let moving = speed > 0.05 || isFlying
        let phaseAdvance = moving ? clampedDt * (isFlying ? 1.5 : min(max(speed, 0.5), 4.0)) : 0
        let nextPhase = current.phaseSeconds + phaseAdvance
        let shouldStep = isNew
            || current.overridesDirty
            || current.jellyDolled != jellyDolled
            || phaseAdvance > 1e-4
            || abs(speed - current.speedMps) > 0.1

        current.lastPos = position
        current.speedMps = speed
        current.jellyDolled = jellyDolled
        if shouldStep {
            current.overridesDirty = false
            current.phaseSeconds = nextPhase
            current.poseRevision += 1
        }
        states[localId] = current
        return current
    }

    /// Forget any tracked avatar or animesh whose local ID is no longer in `activeIds`.
    func pruneAvatars(keeping activeIds: Set<Int64>) {
        let staleIds = states.keys.filter { !activeIds.contains($0) }
        for id in staleIds {
            states.removeValue(forKey: id)
        }
    }

    /// Forget an avatar that left the region (the trunk drops
    /// states on ObjectUpdate kill; the renderer leg calls this
    /// from the same event).
    func removeAvatar(localId: Int64) {
        states.removeValue(forKey: localId)
    }
}

// MARK: - Shared scene diagnostics (trunk `SharedSceneDiagnostics`)

// The trunk builder takes the session, the drawn-object map, the
// camera pose, the FOV, and the frustum culler and produces a
// `SceneDiagnosticsSnapshot` with per-face texture/BoM detail.
// iOS has no scene model, no drawn map, and no camera pose yet,
// so the translation is the SNAPSHOT SHAPE plus a pure builder
// over the values the renderer leg will supply — the per-face
// hydration and the ray-target collector stay with the renderer
// leg (they need drawn objects that do not exist here).

/// Backend-agnostic view of one drawn object for scene
/// diagnostics: the fields the snapshot counts and labels,
/// without the per-face texture payload (renderer leg).
struct DiagnosticDrawnRecord: Equatable {
    var localId: Int64
    var geometryKind: String
    var meshLod: String?
    var skinningMode: String
    var faceCount: Int
}

/// Backend-agnostic scene diagnostics snapshot: what the
/// Diagnostics inspector shows for the active backend. The
/// trunk's snapshot carries the same counts plus the camera
/// pose/FOV the iOS renderer leg will add when the world view
/// lands; until then the pose fields stay absent rather than
/// estimated.
struct SceneDiagnosticsSnapshot: Equatable {
    /// The trunk's stats strip shows `[engineLabel]` first
    /// ("[Filament]" / "[OpenGL ES]"); iOS shows "[Metal]" /
    /// "[Reduced Metal]" — the same slot, the platform's label.
    var engineLabel: String
    var drawn: Int
    var objectsInRegion: Int
    var culled: Int
    var avatars: Int
    var jellyDolls: Int
    var fps: Int
    var vramUsedMb: Int
    /// One frame's render-pipeline & post-processing telemetry
    /// (mirror cycle 369; Android `RenderPipelineTelemetry`,
    /// `SceneDiagnostics.kt:212-229,252`). Nil until the Metal world
    /// view supplies it — the inspector hides the section, never
    /// invents values.
    var pipelineTelemetry: RenderPipelineTelemetry?
    /// Rolling frame pacing, phase timing, draw-load, and GPU/process
    /// memory telemetry (parity with Android `FramePerformanceTelemetry`,
    /// `SceneDiagnostics.kt:364-398`). Nil until an active renderer
    /// publishes a sample.
    var frameTelemetry: FramePerformanceTelemetry?

    /// The trunk's stats-strip line, iOS wording: "[Metal]
    /// 12/48 objs · 60 fps · 128MB".
    var statsStrip: String {
        "[\(engineLabel)] \(drawn)/\(objectsInRegion) objs · \(fps) fps · \(vramUsedMb)MB"
    }
}

enum SceneDiagnostics {
    /// Build the snapshot from a measured drawn object count without
    /// allocating per-object `DiagnosticDrawnRecord` arrays.
    static func buildSnapshot(
        backend: RenderBackend,
        drawnCount: Int,
        objectsInRegion: Int,
        culled: Int,
        avatars: Int,
        jellyDolls: Int,
        fps: Int,
        vramUsedMb: Int,
        pipelineTelemetry: RenderPipelineTelemetry? = nil
    ) -> SceneDiagnosticsSnapshot {
        SceneDiagnosticsSnapshot(
            engineLabel: backend.shortLabel,
            drawn: drawnCount,
            objectsInRegion: objectsInRegion,
            culled: culled,
            avatars: avatars,
            jellyDolls: jellyDolls,
            fps: fps,
            vramUsedMb: vramUsedMb,
            pipelineTelemetry: pipelineTelemetry
        )
    }

    /// Build the snapshot from the drawn records the renderer
    /// leg supplies. Pure: no session, no pose, no estimates —
    /// the caller passes the numbers it actually measured.
    static func buildSnapshot(
        backend: RenderBackend,
        drawn: [DiagnosticDrawnRecord],
        objectsInRegion: Int,
        culled: Int,
        avatars: Int,
        jellyDolls: Int,
        fps: Int,
        vramUsedMb: Int,
        pipelineTelemetry: RenderPipelineTelemetry? = nil,
        frameTelemetry: FramePerformanceTelemetry? = nil
    ) -> SceneDiagnosticsSnapshot {
        buildSnapshot(
            backend: backend,
            drawnCount: drawn.count,
            objectsInRegion: objectsInRegion,
            culled: culled,
            avatars: avatars,
            jellyDolls: jellyDolls,
            fps: fps,
            vramUsedMb: vramUsedMb,
            pipelineTelemetry: pipelineTelemetry,
            frameTelemetry: frameTelemetry
        )
    }
}
