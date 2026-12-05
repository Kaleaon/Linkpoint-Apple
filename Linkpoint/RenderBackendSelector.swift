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
        deviceAvailable: false, deviceName: nil, supportsMetal3Features: false)
}

// MARK: - Backend status (trunk `RenderBackendStatus`)

/// Live status snapshot of Linkpoint's 3D render engine
/// selection, detected Metal capability, and whether an
/// automatic fallback from full Metal to Reduced Metal occurred.
/// Field-for-field the trunk's `RenderBackendStatus`, with the
/// GLES version pair replaced by the Metal capability above.
struct RenderBackendStatus: Equatable {
    var requestedBackend: RenderBackend
    var activeBackend: RenderBackend
    var capability: MetalCapability
    var fallbackOccurred: Bool
    var fallbackReason: String?
    var noticeDismissed: Bool

    /// True when the in-viewport auto-fallback banner should be
    /// visible to the user (the trunk's `showFallbackBanner`).
    var showFallbackBanner: Bool { fallbackOccurred && !noticeDismissed }

    /// One line for Settings and Diagnostics: the detected GPU,
    /// the active backend, and the fallback reason when one fired.
    var statusLine: String {
        var line = "\(capability.label) · active: \(activeBackend.label)"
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

// MARK: - Shared scene culler (trunk `SharedSceneCuller`)

// The trunk's `SimObject` / `SceneStore` / `FrustumCuller` /
// `RenderDebugFilter` scene model does not exist on iOS yet, so
// the culler is translated over lightweight records the caller
// supplies (local id, kind, distance squared, attachment owner)
// instead of the scene graph. The RULES are the trunk's rules,
// verbatim — pass order, the 8 m near-camera guard, the
// draw-distance cut, the culled-owner skip, the tier-then-
// distance sort — with the frustum test and the debug-filter
// veto expressed as caller-supplied predicates the renderer leg
// wires to the real frustum / filter when they land. Until then
// the predicates default to "everything in frustum" / "draw
// everything", and the doc says so — the culler never claims a
// frustum test it cannot run.

/// One lightweight draw candidate for the culler: the fields the
/// two passes actually decide on. Positions/rotations ride the
/// renderer leg's scene model; the culler decides visibility
/// and order, not geometry.
struct SceneDrawCandidateInput: Equatable {
    var localId: Int64
    var isAvatar: Bool
    var isSelfAvatar: Bool
    /// True for a body attachment (non-HUD); world prims/meshes
    /// are neither avatars nor attachments.
    var isBodyAttachment: Bool
    /// Owner avatar's local id for attachments; nil otherwise.
    /// HUD attachments never reach the culler (the trunk skips
    /// them in pass 2 before any other test).
    var ownerAvatarLocalId: Int64?
    /// Squared distance from the camera, in metres².
    var distSq: Float
    /// True when the trunk's `RenderDebugFilter` isolates this
    /// object: isolated objects bypass the draw-distance and
    /// frustum cuts, exactly like the trunk's `isIsolated` path.
    var isIsolated: Bool = false
}

/// A prioritized visible draw candidate produced by
/// `SceneCulling`, the iOS twin of the trunk's
/// `SceneDrawCandidate` (minus the scene-graph payload).
struct SceneDrawCandidate: Equatable {
    var localId: Int64
    var distSq: Float
    var priorityTier: Int
    var ownerAvatarLocalId: Int64?
}

/// Output of a single backend-agnostic visibility, frustum-
/// culling, and streaming-priority pass.
struct SceneCullingResult: Equatable {
    var candidates: [SceneDrawCandidate]
    var avatarsCount: Int
    var attachmentsCount: Int
    var culledCount: Int
    var culledAvatarIds: Set<Int64>
}

/// Unified 2-pass visibility culler and streaming-priority
/// sorter, shared by full Metal and Reduced Metal (the trunk
/// shares the same object between Filament and OpenGL ES).
enum SceneCulling {
    /// 8 m near-camera frustum guard, squared (the trunk's
    /// `NEAR_GUARD_DIST_SQ`).
    static let nearGuardDistSq: Float = 64
    /// Frustum sphere radius for avatars (the trunk's
    /// `AVATAR_FRUSTUM_RADIUS`).
    static let avatarFrustumRadius: Float = 2.5

    /// Run both passes over `all` and return the sorted
    /// candidates. `intersectsFrustum` is the trunk's
    /// `FrustumCuller.intersectsSphere` (nil culler = no frustum
    /// test, same as the trunk's `culler != null` guard);
    /// `shouldDraw` is the trunk's `RenderDebugFilter.
    /// shouldDrawObject` veto (nil = draw everything).
    /// `jellyDolledLocalIds` are the owners whose attachments
    /// are skipped (the trunk's ARC JellyDoll check).
    static func collectCandidates(
        _ all: [SceneDrawCandidateInput],
        drawDistanceMeters: Float,
        selfLocalId: Int64?,
        isMouselook: Bool,
        jellyDolledLocalIds: Set<Int64> = [],
        intersectsFrustum: ((Int64, Float) -> Bool)? = nil,
        shouldDraw: ((Int64) -> Bool)? = nil
    ) -> SceneCullingResult {
        let maxDistSq = drawDistanceMeters * drawDistanceMeters
        var candidates: [SceneDrawCandidate] = []
        var culledAvatarIds = Set<Int64>()
        var avatars = 0
        var attachments = 0
        var culled = 0

        // Pass 1: avatars. A draw-distance cull records the id
        // (so pass 2 skips its attachments cheaply) but does NOT
        // increment `culled` — the trunk counts only frustum
        // culls there, and this translation keeps that exact
        // accounting so the diagnostics numbers mean the same
        // thing on both platforms.
        for o in all where o.isAvatar {
            avatars += 1
            let d2 = o.distSq
            if !o.isIsolated && d2 > maxDistSq {
                culledAvatarIds.insert(o.localId)
                continue
            }
            if !o.isIsolated && o.localId != selfLocalId && d2 > nearGuardDistSq
                && intersectsFrustum.map({ !$0(o.localId, avatarFrustumRadius) }) ?? false {
                culledAvatarIds.insert(o.localId)
                culled += 1
                continue
            }
            if let shouldDraw, !shouldDraw(o.localId) { continue }
            let tier = WorldRenderOptimization.avatarStreamingPriorityTier(
                isAvatar: true,
                isSelfAvatar: o.localId == selfLocalId,
                isBodyAttachment: false,
                isSelfAttachment: false,
                distSq: d2
            )
            candidates.append(SceneDrawCandidate(
                localId: o.localId, distSq: d2, priorityTier: tier, ownerAvatarLocalId: nil))
        }

        // Pass 2: body attachments and world prims/meshes.
        for o in all where !o.isAvatar {
            if let ownerId = o.ownerAvatarLocalId {
                // Body attachment.
                if jellyDolledLocalIds.contains(ownerId) && !o.isIsolated { continue }
                if culledAvatarIds.contains(ownerId) && !o.isIsolated {
                    culled += 1
                    continue
                }
                attachments += 1
                let d2 = o.distSq
                if !o.isIsolated && d2 > maxDistSq { continue }
                if let shouldDraw, !shouldDraw(o.localId) { continue }
                let tier = WorldRenderOptimization.avatarStreamingPriorityTier(
                    isAvatar: false,
                    isSelfAvatar: false,
                    isBodyAttachment: true,
                    isSelfAttachment: ownerId == selfLocalId,
                    distSq: d2
                )
                candidates.append(SceneDrawCandidate(
                    localId: o.localId, distSq: d2, priorityTier: tier, ownerAvatarLocalId: ownerId))
                continue
            }
            // World prim/mesh/sculpt: tier 2, frustum-tested with
            // radius max(0.5 * scale, 1) — the scale is not in
            // the lightweight record, so the renderer leg passes
            // it via `intersectsFrustum`'s radius argument when
            // it wires the real frustum; the default radius here
            // is the trunk's 1 m floor.
            let d2 = o.distSq
            if !o.isIsolated && d2 > maxDistSq { continue }
            if !o.isIsolated && d2 > nearGuardDistSq
                && intersectsFrustum.map({ !$0(o.localId, 1.0) }) ?? false {
                culled += 1
                continue
            }
            if let shouldDraw, !shouldDraw(o.localId) { continue }
            candidates.append(SceneDrawCandidate(
                localId: o.localId, distSq: d2, priorityTier: 2, ownerAvatarLocalId: nil))
        }

        candidates.sort {
            if $0.priorityTier != $1.priorityTier { return $0.priorityTier < $1.priorityTier }
            return $0.distSq < $1.distSq
        }
        return SceneCullingResult(
            candidates: candidates,
            avatarsCount: avatars,
            attachmentsCount: attachments,
            culledCount: culled,
            culledAvatarIds: culledAvatarIds
        )
    }
}

// MARK: - Shared local-light budgeter (trunk `LocalLightBudgeter`)

// Lives in `SharedSceneCuller.kt` in the trunk: the deterministic
// light scorer/capper both backends share in `syncLights`.

/// Shared local-light candidate scorer and capper used by both
/// full Metal and Reduced Metal. Scores lights by effective
/// reach relative to camera distance (`distanceSq − radius²`
/// bias plus intensity weighting) so nearby bright lights win
/// deterministically when a dense region exposes dozens of
/// light-bearing prims. Lower score = higher priority.
enum LocalLightBudgeter {
    /// Filament's local-light cap — the full-Metal tier's cap.
    static let maxLocalLightsFullMetal = 24
    /// The lightweight renderer's cap — the Reduced Metal tier's
    /// cap (the trunk's `DEFAULT_GLES_MAX_LOCAL_LIGHTS`: the
    /// reduced tier IS the lightweight engine, so it takes the
    /// lightweight budget, not the Filament one).
    static let maxLocalLightsReducedMetal = 8

    /// Select up to `maxLights` highest-priority lights within
    /// `maxRangeMeters` of `cameraPos`. Deterministic ordering
    /// (best-scored first, tie-broken by local id).
    static func selectTopLights<T>(
        _ candidates: [T],
        cameraPos: SIMD3<Float>,
        maxLights: Int,
        maxRangeMeters: Float,
        localIdOf: (T) -> Int64,
        positionOf: (T) -> SIMD3<Float>,
        radiusOf: (T) -> Float,
        intensityOf: (T) -> Float
    ) -> [T] {
        guard !candidates.isEmpty, maxLights > 0 else { return [] }
        var scored: [(score: Float, item: T)] = []
        for c in candidates {
            let radius = radiusOf(c)
            let intensity = intensityOf(c)
            if radius <= 0.05 || intensity <= 0.001 { continue }
            let p = positionOf(c)
            let dx = p.x - cameraPos.x
            let dy = p.y - cameraPos.y
            let dz = p.z - cameraPos.z
            let distSq = dx * dx + dy * dy + dz * dz
            let reach = maxRangeMeters + radius
            if distSq > reach * reach { continue }
            let effectiveDistSq = max(distSq - radius * radius * 0.5, 0)
            let score = effectiveDistSq / max(intensity, 0.1)
            scored.append((score: score, item: c))
        }
        scored.sort {
            if $0.score != $1.score { return $0.score < $1.score }
            return localIdOf($0.item) < localIdOf($1.item)
        }
        return Array(scored.prefix(maxLights).map { $0.item })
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
    /// The max avatar complexity (ARC) the JellyDoll evaluation
    /// enforces — the trunk's `maxAvatarComplexity` (default
    /// `AvatarComplexity.DEFAULT_MAX_COMPLEXITY`, 350,000 in the
    /// Ultra preset). iOS pins the trunk default; the renderer
    /// leg wires it to the stored ARC pref.
    var maxAvatarComplexity: Int = 350_000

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

    /// The trunk's stats-strip line, iOS wording: "[Metal]
    /// 12/48 objs · 60 fps · 128MB".
    var statsStrip: String {
        "[\(engineLabel)] \(drawn)/\(objectsInRegion) objs · \(fps) fps · \(vramUsedMb)MB"
    }
}

enum SceneDiagnostics {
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
        vramUsedMb: Int
    ) -> SceneDiagnosticsSnapshot {
        SceneDiagnosticsSnapshot(
            engineLabel: backend.shortLabel,
            drawn: drawn.count,
            objectsInRegion: objectsInRegion,
            culled: culled,
            avatars: avatars,
            jellyDolls: jellyDolls,
            fps: fps,
            vramUsedMb: vramUsedMb
        )
    }
}
