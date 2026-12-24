// RenderingSettingsStore.swift — @MainActor @Observable domain store for
// graphics/render backend, adaptive quality, lighting/shadows/glow/water,
// texture eviction, mesh LOD, streaming cache, motion interpolation and
// asset streaming (via typed capability gateways), appearance/theme,
// language, accessibility, Quick-Prefs, and world input / movement.

import Foundation
import Observation
import simd
import SwiftUI

/// The outcome of a Language settings Apply (D-LANG-3): persisted and applied
/// (`.saved`), file write failed (`.saveFailed`), or code outside the picker
/// set (`.refused`).
enum LanguageApplyOutcome: Equatable {
    case saved
    case saveFailed
    case refused
}

/// The outcome of an accessibility Apply: the file persisted (`.saved`) or
/// the write failed (`.saveFailed` — the in-memory value is unchanged then).
enum AccessibilityApplyOutcome: Equatable {
    case saved
    case saveFailed
}

@MainActor
@Observable
final class RenderingSettingsStore: MovementDispatchFeed, MovementSessionSink {
    // MARK: - Graphics & Render Backend (mirror cycles 116, 142, 177)

    private(set) var graphicsRenderPreferences: GraphicsRenderPreferences = .default
    private(set) var renderBackend: RenderBackend = .default
    private(set) var renderBackendStatus: RenderBackendStatus = RenderBackendStatus.initial(
        requested: .default,
        capability: RenderBackendProbe.detectMetalCapability()
    )
    /// Leftover full-Metal start marker (mirror cycle 640, Android #856).
    static let renderAttemptMarkerDefaultsKey = "linkpoint.renderAttemptMarker"
    /// Optional Avatar Health preference to reset the local skeleton automatically after standing up.
    static let autoResetSkeletonAfterStandUpDefaultsKey = "linkpoint.avatarHealth.autoResetSkeletonAfterStandUp"
    /// Optional Camera preference (Firestorm parity: DisableCameraConstraints) lifting the 64 m / 80 m distance limits to 512 m.
    static let disableCameraConstraintsDefaultsKey = "linkpoint.camera.disableCameraConstraints"
    /// Persisted 3D avatar name tag & in-world hover text overlay settings.
    static let nameTagSettingsDefaultsKey = "linkpoint.overlay.nameTagAndHoverTextSettings.v1"
    /// Persistent 3D in-world avatar name tag & floating object hover text overlay preferences.
    static let worldOverlayLabelSettingsDefaultsKey = "linkpoint.worldOverlayLabelSettings"
    /// The interrupted-start check runs once per process: a later
    /// bindSession must not mistake this process's live attempt
    /// marker for a previous process's interrupted one.
    @ObservationIgnored private var renderAttemptRecoveryChecked = false

    /// Optional Avatar Health preference: when enabled, `SessionBridge` runs a local
    /// skeleton reset automatically after `session.standUp()`.
    private(set) var autoResetSkeletonAfterStandUp: Bool = UserDefaults.standard.bool(
        forKey: RenderingSettingsStore.autoResetSkeletonAfterStandUpDefaultsKey
    )

    func setAutoResetSkeletonAfterStandUp(_ enabled: Bool) {
        autoResetSkeletonAfterStandUp = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoResetSkeletonAfterStandUpDefaultsKey)
    }

    /// Optional Camera preference: when enabled, lifts camera distance clamps from 64 m / 80 m to 512 m.
    private(set) var disableCameraConstraints: Bool = UserDefaults.standard.bool(
        forKey: RenderingSettingsStore.disableCameraConstraintsDefaultsKey
    )

    func setDisableCameraConstraints(_ enabled: Bool) {
        disableCameraConstraints = enabled
        UserDefaults.standard.set(enabled, forKey: Self.disableCameraConstraintsDefaultsKey)
    }

    /// 3D billboard name tag and floating object hover text visibility settings.
    private(set) var nameTagSettings: WorldBillboardLabelSettings = RenderingSettingsStore.loadNameTagSettings()

    func updateNameTagSettings(_ settings: WorldBillboardLabelSettings) {
        let clamped = settings.clamped()
        nameTagSettings = clamped
        if let encoded = try? JSONEncoder().encode(clamped) {
            UserDefaults.standard.set(encoded, forKey: Self.nameTagSettingsDefaultsKey)
        }
    }

    static func loadNameTagSettings(defaults: UserDefaults = .standard) -> WorldBillboardLabelSettings {
        guard let data = defaults.data(forKey: nameTagSettingsDefaultsKey),
              let decoded = try? JSONDecoder().decode(WorldBillboardLabelSettings.self, from: data) else {
            return .defaultSettings
        }
        return decoded.clamped()
    }

    /// Persistent 3D in-world name tag and floating object hover text settings.
    private(set) var worldOverlayLabelSettings: WorldOverlayLabelSettings =
        RenderingSettingsStore.loadWorldOverlayLabelSettings()

    static func loadWorldOverlayLabelSettings(
        from defaults: UserDefaults = .standard
    ) -> WorldOverlayLabelSettings {
        guard let data = defaults.data(forKey: worldOverlayLabelSettingsDefaultsKey),
              let decoded = try? JSONDecoder().decode(WorldOverlayLabelSettings.self, from: data) else {
            return .default
        }
        return decoded.clamped()
    }

    func updateWorldOverlayLabelSettings(
        _ next: WorldOverlayLabelSettings,
        defaults: UserDefaults = .standard
    ) {
        let clamped = next.clamped()
        worldOverlayLabelSettings = clamped
        if let encoded = try? JSONEncoder().encode(clamped) {
            defaults.set(encoded, forKey: Self.worldOverlayLabelSettingsDefaultsKey)
        }
    }

    func resetWorldOverlayLabelSettings(defaults: UserDefaults = .standard) {
        updateWorldOverlayLabelSettings(.default, defaults: defaults)
    }

    /// Native iOS `SceneStore` conforming to `SceneCullIndex`, populated from
    /// active region object updates and queried by `SharedSceneCuller` and LOD debug.
    @ObservationIgnored let sceneStore = SceneStore()
    private(set) var selfAttachmentsRevision: Int = 0
    /// Latest camera eye position reported by `WorldViewportHostController` for LOD histograms.
    @ObservationIgnored private(set) var latestCameraPosition = SIMD3<Float>(128, 128, 22)
    /// Session and persisted object/avatar derender blacklist store (Mirror Cycle 529).
    @ObservationIgnored let assetBlacklistStore = AssetBlacklistStore()

    func assetBlacklistPersistenceKey(for accountKey: String) -> String {
        AssetBlacklistPolicy.persistenceKey(accountKey: accountKey)
    }

    @discardableResult
    func clearTemporaryDerenderedAssets() -> Bool {
        assetBlacklistStore.clearTemporary()
    }

    /// Latest live scene diagnostics snapshot published by the active 3D viewport
    /// (`WorldViewportHostView` / `FilamentWorldRenderEngine`) via `SceneDiagnostics.buildSnapshot`.
    private(set) var sceneDiagnostics: SceneDiagnosticsSnapshot?
    /// Latest live `SimStats (Low 140)` simulator and network telemetry snapshot (G-567-1).
    private(set) var simTelemetrySnapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot?
    /// Current C.17 freshness presentation plan for `simTelemetrySnapshot`.
    private(set) var simStatsFreshnessPlan: SharedStateSimStatsPolicy.SimStatsFreshnessPlan =
        SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: nil,
            nowMs: 0,
            lastUpdateText: nil
        )
    @ObservationIgnored private var simTelemetryCoordinator = SimStatsTelemetryCoordinator()
    @ObservationIgnored private var latestViewportCameraEye: SIMD3<Float> = SIMD3<Float>(128, 128, 25)
    @ObservationIgnored private var selectedViewportObjectLocalId: Int64?
    @ObservationIgnored let adaptiveQualitySession = AdaptiveQualitySession()
    private(set) var adaptiveQualityStatus: String = "Adaptive quality off"

    // MARK: - Wave 3: Adaptive Frame Governor, Render Stats HUD & XR Runtime

    /// Live OpenXR / visionOS runtime probe is not available in iOS builds.
    let supportsLiveXrRuntime: Bool = false

    @ObservationIgnored let adaptiveFrameGovernor = AdaptiveFrameGovernor()
    private(set) var adaptiveBudgetSnapshot: AdaptiveBudgetSnapshot?
    private(set) var resolvedEffectsBudget: ResolvedEffectsBudget?
    private(set) var rlvaRunSitRestrictions = RlvaRunSitLockPolicy.Restrictions()
    private(set) var rlvaRunSitNotice: String?
    private(set) var rlvaCameraMinDistanceMeters: Float?
    private(set) var rlvaCameraMaxDistanceMeters: Float?
    private(set) var rlvaVisionSphereState: RlvaVisionSphereState = .inactive
    private(set) var renderStatsHudState = RenderStatsHudState()
    private(set) var lastRenderStatsEffects: [RenderStatsHudEffect] = []
    @ObservationIgnored let xrSessionController = XrSessionController(probe: NoRuntimeXrProbe())
    private(set) var xrSessionState: XrSessionState = .idle

    // MARK: - Lighting, Shadows, Glow & Water (E-3, E-4, E-5, E-7)

    @ObservationIgnored private var lightRegistry: [Int64: LightCandidate] = [:]
    @ObservationIgnored private let lightFader = NearbyLightFader()
    @ObservationIgnored let filamentLightSync = FilamentLightSync()
    @ObservationIgnored private var residentProjectorTextureWidths: [UUID: Int] = [:]
    @ObservationIgnored var projectionTextureWidthProvider: ((UUID) -> Int?)?
    @ObservationIgnored private var waterFogSettings: WaterFogSettings = .default
    @ObservationIgnored private var preEepPreviewWaterFogSettings: WaterFogSettings?
    /// Read-only view of the region's current water fog & height settings for the Metal water pass.
    var currentWaterFogSettings: WaterFogSettings { waterFogSettings }
    /// Cached per-session mesh/sculpt geometry supply shared by `WaterPrimRenderer` and `MetalWorldRenderEngine`.
    @ObservationIgnored let waterPrimMeshSupply = WaterPrimMeshSupply()
    /// Marked water-prim surface renderer reconciled from live scene updates.
    @ObservationIgnored let waterPrimRenderer = WaterPrimRenderer()
    /// Provider wired by `SessionBridge` to capture a live `WorldLiveSceneSnapshot` from `session.scene.snapshot()`.
    @ObservationIgnored var liveSceneSnapshotProvider: (([Float]) -> WorldLiveSceneSnapshot?)?
    /// Version-gated provider wired by `SessionBridge` that returns `.unchanged` before calling
    /// `session.scene.snapshot()` when the composite scene sync token matches the last synced state.
    @ObservationIgnored var liveSceneSnapshotResultProvider: (([Float], Bool) -> WorldLiveSceneSnapshotFetchResult)?
    /// Latest live 3D scene snapshot published by `SessionBridge` / `WorldViewportHostController`
    /// and observed reactively by `VisionOsImmersiveWorldView` without a duplicate engine or polling timer.
    private(set) var latestLiveSceneSnapshot: WorldLiveSceneSnapshot?
    /// Monotonic revision incremented whenever `latestLiveSceneSnapshot` changes.
    private(set) var liveSceneRevision: UInt64 = 0
    /// Monotonic revision incremented whenever `waterFogSettings` changes.
    private(set) var waterFogRevision: UInt64 = 0
    /// Latest evaluated self `AvatarComplexityReport` published by the active 3D renderer or
    /// fallback snapshot evaluator. Only updated on change so SwiftUI does not re-render every frame.
    private(set) var selfAvatarComplexity: AvatarComplexityReport?
    @ObservationIgnored private var isRendererComplexityActive = false
    @ObservationIgnored private var lastRendererComplexitySceneVersion: UInt64?

    /// Authoritative maximum avatar complexity (ARC) ceiling configured by the resident.
    var effectiveMaxAvatarComplexity: Int {
        quickPrefsMaxAvatarComplexity
    }

    /// Publish a live self `AvatarComplexityReport` from the active 3D renderer, suppressing
    /// redundant SwiftUI invalidations when the report is unchanged.
    func updateSelfAvatarComplexity(
        _ report: AvatarComplexityReport?,
        sceneVersion: UInt64? = nil
    ) {
        isRendererComplexityActive = true
        lastRendererComplexitySceneVersion = sceneVersion ?? latestLiveSceneSnapshot?.sceneVersion
        if selfAvatarComplexity != report {
            selfAvatarComplexity = report
        }
    }

    /// Mark the 3D renderer as paused or unmounted so `resolvedSelfAvatarComplexity` evaluates
    /// directly from `latestLiveSceneSnapshot` and cached mesh triangle counts.
    func markRendererComplexityInactive() {
        isRendererComplexityActive = false
        lastRendererComplexitySceneVersion = nil
        if let snapshot = latestLiveSceneSnapshot {
            let evaluated = evaluateSelfComplexityFallback(from: snapshot)
            if selfAvatarComplexity != evaluated {
                selfAvatarComplexity = evaluated
            }
        }
    }

    /// Resolve the resident's current self `AvatarComplexityReport`. Uses the active 3D renderer's
    /// published report when fresh, and falls back to evaluating `latestLiveSceneSnapshot` +
    /// cached `waterPrimMeshSupply` triangle counts when rendering is paused or unmounted or when
    /// attachments change while paused.
    var resolvedSelfAvatarComplexity: AvatarComplexityReport? {
        if let snapshot = latestLiveSceneSnapshot {
            if !snapshot.isConnected {
                return nil
            }
            let rendererFresh = isRendererComplexityActive
                && selfAvatarComplexity != nil
                && lastRendererComplexitySceneVersion == snapshot.sceneVersion
            if rendererFresh {
                return selfAvatarComplexity
            }
            return evaluateSelfComplexityFallback(from: snapshot)
        }
        return selfAvatarComplexity
    }

    /// Diagnostics ARC summary for the bug-reports sheet
    /// (session 1876, caller feed for the cycle-1003 host
    /// mount): computed from the latest published scene
    /// snapshot plus the resolved self report and the
    /// resident's complexity ceiling, exactly as cycle
    /// 1003 prescribed. Call on sheet presentation or an
    /// explicit refresh tap only — it is O(prims). No
    /// snapshot yet, or a disconnected snapshot, yields
    /// nil so the section shows unavailable rather than
    /// fabricated zeroes.
    func diagnosticsArcSummary() -> AvatarComplexitySummary? {
        guard let snapshot = latestLiveSceneSnapshot
        else { return nil }
        return DiagnosticsArcHostSnapshot.summary(
            isConnected: snapshot.isConnected,
            prims: snapshot.prims,
            selfAvatarLocalId: snapshot.selfAvatarLocalId,
            selfReport: resolvedSelfAvatarComplexity,
            maxComplexityLimit: effectiveMaxAvatarComplexity
        )
    }

    /// Re-fetches the latest live scene snapshot (when connected) and refreshes the self ARC
    /// report immediately — ensuring detach actions update Outfits and Avatar Health even while
    /// the 3D viewport is paused or unmounted.
    @discardableResult
    func refreshSelfAvatarComplexityFromLiveScene(terrainHeights: [Float] = []) -> AvatarComplexityReport? {
        if let snapshot = fetchLiveSceneSnapshot(terrainHeights: terrainHeights) {
            let evaluated = snapshot.isConnected ? evaluateSelfComplexityFallback(from: snapshot) : nil
            if selfAvatarComplexity != evaluated {
                selfAvatarComplexity = evaluated
            }
            return evaluated
        }
        if let snapshot = latestLiveSceneSnapshot {
            let evaluated = snapshot.isConnected ? evaluateSelfComplexityFallback(from: snapshot) : nil
            if selfAvatarComplexity != evaluated {
                selfAvatarComplexity = evaluated
            }
            return evaluated
        }
        return selfAvatarComplexity
    }

    func evaluateSelfComplexityFallback(from snapshot: WorldLiveSceneSnapshot) -> AvatarComplexityReport? {
        guard snapshot.isConnected else { return nil }
        return AvatarComplexityCalculator.evaluateSelf(
            in: snapshot.prims,
            selfAvatarLocalId: snapshot.selfAvatarLocalId,
            meshSupply: waterPrimMeshSupply,
            maxComplexity: effectiveMaxAvatarComplexity,
            nameLookup: { [sceneStore] prim in
                sceneStore.selfAttachment(localId: prim.localId)?.name ?? prim.name
            }
        )
    }

    /// Publishes a live scene snapshot for shared observers (such as the visionOS
    /// RealityKit immersive space), suppressing redundant invalidations when unchanged.
    func publishLiveSceneSnapshot(_ snapshot: WorldLiveSceneSnapshot) {
        if latestLiveSceneSnapshot == snapshot {
            return
        }
        latestLiveSceneSnapshot = snapshot
        liveSceneRevision &+= 1
        if !snapshot.isConnected {
            isRendererComplexityActive = false
            lastRendererComplexitySceneVersion = nil
            if selfAvatarComplexity != nil {
                selfAvatarComplexity = nil
            }
        } else if !isRendererComplexityActive {
            let evaluated = evaluateSelfComplexityFallback(from: snapshot)
            if selfAvatarComplexity != evaluated {
                selfAvatarComplexity = evaluated
            }
        }
    }

    /// Fetch the latest live scene snapshot result, returning `.unchanged` on idle ticks
    /// without re-running `publishLiveSceneSnapshot`'s O(N) equality check.
    func fetchLiveSceneSnapshotResult(
        terrainHeights: [Float],
        forceRefresh: Bool = false
    ) -> WorldLiveSceneSnapshotFetchResult {
        if let resultProvider = liveSceneSnapshotResultProvider {
            let result = resultProvider(terrainHeights, forceRefresh)
            if case .updated(let snapshot) = result {
                publishLiveSceneSnapshot(snapshot)
            }
            return result
        }
        guard let snapshot = liveSceneSnapshotProvider?(terrainHeights) else {
            return .unavailable
        }
        publishLiveSceneSnapshot(snapshot)
        return .updated(snapshot)
    }

    /// Fetch the latest live scene snapshot (objects, worn HUDs, terrain heights, water state, water prims, animesh)
    /// and publish it to shared scene observers.
    func fetchLiveSceneSnapshot(terrainHeights: [Float]) -> WorldLiveSceneSnapshot? {
        switch fetchLiveSceneSnapshotResult(terrainHeights: terrainHeights, forceRefresh: false) {
        case .updated(let snapshot):
            return snapshot
        case .unchanged:
            return latestLiveSceneSnapshot
        case .unavailable:
            return nil
        }
    }

    @ObservationIgnored private(set) var filamentLightCount: Int = 0
    private(set) var shadowDetail: Int = shadowDetailDefault
    private(set) var glowOn: Bool = GlowPreferences.default.enabled
    private(set) var glowBloomOptions: GlowBloomOptions?
    private(set) var glowPostProcessingEnabled: Bool = false
    private(set) var spotShadowWinners: Set<Int64> = []
    private(set) var sunShadowOptions: SunShadowOptions?
    private(set) var sunShadowsActive: Bool = false
    @ObservationIgnored private(set) var projectorMaterialBinding: ProjectorMaterialBinding = .unbound
    @ObservationIgnored private(set) var waterFogBinding: WaterFogBinding = WaterFogBinding(
        parameters: .default,
        eye: [0, 0, WaterFog.defaultWaterHeight]
    )
    @ObservationIgnored private(set) var waterGlintBinding: WaterGlintBinding?
    @ObservationIgnored private(set) var waterUnderwaterBinding: WaterUnderwaterBinding?
    @ObservationIgnored private(set) var waterUnderwater: Bool = false
    private(set) var waterPrimPlans: [String: WaterPrimPlan] = [:]
    private(set) var waterPrimDrawCount: Int = 0

    // MARK: - GPU Textures, Mesh LOD & Streaming Cache (design §6, cycle 75)

    @ObservationIgnored let textureStore = GpuTextureStore()
    private(set) var textureCount: Int = 0
    private(set) var textureBytesUsed: Int64 = 0

    @ObservationIgnored let meshLodStore = MeshLodStore()
    var lodFactor: Float = LodPreferences.defaultLodFactor
    var drawDistance: Int = LodPreferences.defaultDrawDistance
    var showLodDebug: Bool = false

    // MARK: - Highlight Transparent & Six-Category Beacons (session-only, default OFF on launch)

    /// In-memory Highlight Transparent diagnostic overlay toggle (defaults to false on launch).
    var highlightTransparentEnabled: Bool = false
    /// In-memory six-category Beacons overlay settings (defaults to all off on launch).
    var beaconSettings: BeaconOverlaySettings = .default

    /// True when at least one beacon category and display mode is active.
    var hasActiveBeacon: Bool {
        beaconSettings.hasActiveBeacon
    }

    /// True when any visual inspection override (Highlight Transparent or Beacons) is active.
    var hasActiveRenderFilterOverrides: Bool {
        highlightTransparentEnabled || hasActiveBeacon
    }

    func setHighlightTransparentEnabled(_ enabled: Bool) {
        if highlightTransparentEnabled != enabled {
            highlightTransparentEnabled = enabled
        }
    }

    func toggleHighlightTransparent() {
        highlightTransparentEnabled.toggle()
    }

    func setBeaconSettings(_ settings: BeaconOverlaySettings) {
        var normalized = settings
        normalized.setLineWidth(settings.lineWidth)
        if beaconSettings != normalized {
            beaconSettings = normalized
        }
    }

    func setBeaconCategory(_ category: BeaconCategory, enabled: Bool) {
        var next = beaconSettings
        next.setCategory(category, enabled: enabled)
        setBeaconSettings(next)
    }

    func setBeaconShowLines(_ show: Bool) {
        var next = beaconSettings
        next.showBeaconLines = show
        setBeaconSettings(next)
    }

    func setBeaconShowHighlights(_ show: Bool) {
        var next = beaconSettings
        next.showHighlights = show
        setBeaconSettings(next)
    }

    func setBeaconLineWidth(_ width: Int) {
        var next = beaconSettings
        next.setLineWidth(width)
        setBeaconSettings(next)
    }

    func clearAllBeacons() {
        var next = beaconSettings
        next.clearAll()
        setBeaconSettings(next)
    }

    #if !SWIFT_PACKAGE
        // LodDebugSnapshot lives in LodDebugOverlay.swift, excluded from
        // the SwiftPM LinkpointCore target (Package.swift); the Xcode app
        // targets (iOS + native macOS) include it, so gate on SWIFT_PACKAGE
        // rather than UIKit (s1372: ungating broke swift test emit-module).
        private(set) var lodDebugSnapshot: LodDebugSnapshot?
    #endif
    private(set) var meshLodCount: Int = 0
    private(set) var meshLodFailedCount: Int = 0

    private(set) var cacheOverview: CacheOverview?
    private(set) var cacheOperationStatus: CacheOperationStatus?
    private(set) var cachePreferences: CachePreferences = .default
    private(set) var isCacheReady: Bool = false
    @ObservationIgnored private var cacheManager: AssetCacheManager?
    /// External contributors registered by the host
    /// (s1495). Managers are recreated per account, so
    /// registrations are held here and handed to every
    /// new manager; registering also applies to the
    /// live manager immediately.
    @ObservationIgnored
    private var pendingExternalContributors:
        [ExternalStorageContributor] = []
    @ObservationIgnored private var streamingCacheController: StreamingCacheController?
    @ObservationIgnored private var cacheSessionGeneration: UInt64 = 0
    @ObservationIgnored private let cacheOverviewCoordinator = CacheOverviewRefreshCoordinator()
    @ObservationIgnored private let cacheOperationsCoordinator = CacheOperationsCoordinator()
    @ObservationIgnored var onCacheOperationExecuted: (@Sendable (String, Bool) -> Void)?
    private(set) var backgroundCacheEngine: BackgroundAssetCacheEngine?
    @ObservationIgnored let predictivePreloader = PredictiveTexturePreloader()
    @ObservationIgnored var onEffectiveMaxTextureDimensionChanged: ((Int) -> Void)?
    private(set) var dataSaverCaps: CellularDataSaverRuntimeCaps = .inactive()

    /// Non-destructive effective max texture dimension (capped when Data Saver
    /// is active; returns the saved Wi-Fi ceiling when inactive).
    var effectiveMaxTextureDimension: Int {
        dataSaverCaps.effectiveMaxTextureDimension
    }

    /// Constrained hardware tier (Android
    /// `DeviceTier.CONSTRAINED`); RAM-only classification,
    /// power signals never change the tier.
    var isConstrainedDeviceTier: Bool {
        DeviceTierPolicy.classify(.current()) == .constrained
    }

    /// App battery saver or OS Low Power Mode (Android
    /// `isEffectiveBatterySaver`).
    var effectiveBatterySaverEnabled: Bool {
        graphicsRenderPreferences.batterySaverEnabled
            || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// Serious/critical thermal state (Android
    /// `isThermalProtectionActive`; fair is pre-throttle
    /// only, matching `ThermalPowerSnapshot`).
    var thermalProtectionActive: Bool {
        ThermalHeadroomPolicy.tier(
            thermalState: ProcessInfo.processInfo.thermalState
        ) == .throttled
    }

    /// Non-destructive effective predictive texture
    /// preloading state: saved preference AND not
    /// constrained tier AND not effective battery saver
    /// AND not thermal protection AND not Data Saver
    /// (mirror cycle 899 `ReactivePreloadingPolicy`,
    /// Android 48767410). The saved preference in
    /// `graphicsRenderPreferences` is never mutated, so
    /// clearing every gate restores it immediately.
    var effectivePredictivePreloadingEnabled: Bool {
        ReactivePreloadingPolicy.effectivePredictivePreloading(
            savedEnabled: graphicsRenderPreferences
                .predictiveTexturePreloading,
            isConstrainedTier: isConstrainedDeviceTier,
            effectiveBatterySaver: effectiveBatterySaverEnabled,
            thermalProtectionActive: thermalProtectionActive,
            dataSaverSuspends: dataSaverCaps.suspendPredictivePreloading
        )
    }

    /// Avatar-prefetch cap for the current tier
    /// (constrained 8, default 24). The background-
    /// cache prefetcher takes this as its live
    /// maxAvatarsProvider (mirror cycle 901, re-read
    /// every poll); startAvatarPrefetcher below is
    /// the store starter that hands it over (s1745).
    var avatarPrefetchMaxAvatars: Int {
        ReactivePreloadingPolicy.avatarPrefetchMaxAvatars(
            isConstrainedTier: isConstrainedDeviceTier
        )
    }

    /// Starts the background-cache avatar prefetcher
    /// with the reactive cap as its live provider.
    /// Returns false when no background cache engine
    /// is live yet, so the scene caller can retry
    /// after cache setup instead of assuming a
    /// start. The provider recomputes the tier cap
    /// directly (no self capture): the poll timer
    /// runs on a utility queue, off this store's
    /// main actor. The live scene adapter + hooks
    /// caller is still owed, none claimed.
    @discardableResult
    func startAvatarPrefetcher(
        sceneProvider: @escaping () -> BackgroundAssetSceneSource?,
        selfIdProvider: @escaping () -> UUID?,
        hooks: AvatarPrefetchHooks,
        pollIntervalMs: Int64 =
            BackgroundAssetCacheEngine.defaultPrefetchPollMs
    ) -> Bool {
        guard let backgroundCacheEngine else { return false }
        backgroundCacheEngine.startAvatarPrefetcher(
            sceneProvider: sceneProvider,
            selfIdProvider: selfIdProvider,
            hooks: hooks,
            pollIntervalMs: pollIntervalMs,
            maxAvatarsProvider: {
                ReactivePreloadingPolicy
                    .avatarPrefetchMaxAvatars(
                        isConstrainedTier: DeviceTierPolicy.classify(.current())
                            == .constrained
                    )
            }
        )
        return true
    }

    /// Creates and starts the background cache
    /// engine for a freshly set-up cache manager
    /// (s1746, the engine-creation half owed since
    /// c901/s1745), replacing any previous engine:
    /// the old engine is stopped first so its
    /// write-behind hooks, sweep monitor, and
    /// avatar prefetcher never outlive their
    /// account's manager. Starting attaches the
    /// write-behind hooks and the disk-space
    /// auto-purge monitor; the avatar prefetcher
    /// itself still starts only via
    /// startAvatarPrefetcher above, whose live
    /// scene adapter + hooks caller remains owed.
    /// No overview callback is wired: cache
    /// overview refresh stays with
    /// cacheOverviewCoordinator.
    @discardableResult
    func installBackgroundCacheEngine(
        manager: AssetCacheManager
    ) -> BackgroundAssetCacheEngine {
        backgroundCacheEngine?.stop()
        let engine = BackgroundAssetCacheEngine(
            cacheManager: manager
        )
        backgroundCacheEngine = engine
        engine.start()
        return engine
    }

    /// Pushes the reactive gate into the preloader
    /// without mutating the saved preference: `enabled`
    /// stays the saved value while Data Saver and
    /// reactive (tier/battery/thermal) suspensions ride
    /// their own flags. Callers that observe thermal or
    /// Low Power Mode changes should call this to
    /// re-sync; session bind, preference updates, and
    /// Data Saver cap changes already do.
    func syncPredictivePreloaderGate() {
        predictivePreloader.enabled =
            graphicsRenderPreferences.predictiveTexturePreloading
        predictivePreloader.suspendedByDataSaver =
            dataSaverCaps.suspendPredictivePreloading
        predictivePreloader.suspendedByReactivePolicy =
            isConstrainedDeviceTier
                || effectiveBatterySaverEnabled
                || thermalProtectionActive
    }

    /// Applies non-destructive Data Saver runtime caps without mutating
    /// `graphicsRenderPreferences`.
    func applyDataSaverCaps(_ caps: CellularDataSaverRuntimeCaps) {
        dataSaverCaps = caps
        syncPredictivePreloaderGate()
        onEffectiveMaxTextureDimensionChanged?(effectiveMaxTextureDimension)
    }

    var cacheReady: Bool { isCacheReady }

    // MARK: - Motion Interpolation (U-68) via Typed Capability Gateway

    @ObservationIgnored let motionGateway: any MotionInterpolationGateway
    private(set) var motionSettings: MotionInterpolationSettings = .default

    var motionInterpolationAvailable: Bool {
        motionGateway.isAvailable
    }

    var motionCapabilityStatus: CapabilityAvailability {
        motionGateway.capabilityStatus
    }

    func requestMotionTick() -> MotionTickResult {
        motionGateway.requestMotionTick(hasSession: hasActiveSession)
    }

    var motionTickStateLabel: String {
        switch requestMotionTick() {
        case .noSession: return "No session"
        case .pendingBase: return "Waiting for the core motion tick"
        case .ticked: return "Ticking once per rendered frame"
        }
    }

    // MARK: - Asset Streaming (U-69) via Typed Capability Gateway

    @ObservationIgnored let streamingGateway: any AssetStreamingGateway
    private(set) var streamingSnapshot: StreamingSnapshot?

    var streamingCapabilities: StreamingCapabilities {
        streamingGateway.capabilities
    }

    var streamingCapabilityStatus: CapabilityAvailability {
        streamingGateway.capabilityStatus
    }

    func requestStreamingTick() -> StreamingTickResult {
        streamingGateway.requestStreamingTick(hasSession: hasActiveSession)
    }

    var streamingTickStateLabel: String {
        switch requestStreamingTick() {
        case .noSession: return "No session"
        case .pendingBase: return "Waiting for the core streaming tick"
        case .ticked: return "Ticking once per rendered frame"
        }
    }

    func fetchTextureNow(id: String, noAssetFetch: Bool = false) -> OnDemandFetchResult {
        streamingGateway.fetchTextureNow(id: id, noAssetFetch: noAssetFetch, hasSession: hasActiveSession)
    }

    // MARK: - Appearance (Layout Packs + Theme)

    private(set) var appearanceLayoutKey: String = AppearanceValue.default.layoutKey
    private(set) var appearancePaletteKey: String = AppearanceValue.default.paletteKey
    private(set) var persistedCustomTheme: CustomTheme?
    private(set) var previewCustomTheme: CustomTheme?
    var customTheme: CustomTheme? {
        previewCustomTheme ?? persistedCustomTheme
    }

    private(set) var glassEffectsEnabled: Bool = AppearanceValue.default.glassEffectsEnabled
    private(set) var systemHighContrast: Bool = false
    private(set) var systemReduceTransparency: Bool = false
    private(set) var accessibilitySettings: AccessibilitySettingsValue = .default
    @ObservationIgnored private var pendingPreLoginAccessibility: AccessibilitySettingsValue?
    @ObservationIgnored private var themeCache: LinkpointThemeCache = LinkpointThemeCache(
        paletteKey: AppearanceValue.default.paletteKey,
        layoutKey: AppearanceValue.default.layoutKey,
        glassEffectsEnabled: AppearanceValue.default.glassEffectsEnabled,
        highContrast: false
    )
    private(set) var appearanceTheme: LinkpointTheme = LinkpointTheme.resolve(
        paletteKey: AppearanceValue.default.paletteKey,
        layoutKey: AppearanceValue.default.layoutKey,
        glassEffectsEnabled: AppearanceValue.default.glassEffectsEnabled,
        highContrast: false
    )

    var effectiveHighContrast: Bool {
        AccessibilitySettingsValue.effectiveHighContrast(
            inApp: accessibilitySettings.highContrast,
            systemIncreasedContrast: systemHighContrast
        )
    }

    /// Effective glass-effects state combining the per-account preference
    /// with Apple Reduce Transparency (`systemReduceTransparency`).
    var effectiveGlassEffectsEnabled: Bool {
        glassEffectsEnabled && !systemReduceTransparency
    }

    // MARK: - Quick-Prefs & World Input / Movement (cycles 78, 344, 346, 347)

    @ObservationIgnored let worldInputController = WorldInputController()
    @ObservationIgnored lazy var hardwareInputAdapter = WorldHardwareInputAdapter(controller: worldInputController)
    var quickPrefsAlwaysRun: Bool = false
    var quickPrefsHoverHeight: Float = 0
    var quickPrefsIsFlying: Bool = false
    var quickPrefsSkyPreset: QuickSkyPreset = .region

    /// Runtime `linkpoint_base` capabilities probed on the active session.
    private(set) var baseCapabilities: LinkpointBaseCapabilities = .none

    /// Live EEP grid-apply (`ExtEnvironment`) and inventory `.settings` upload handlers wired by `SessionBridge`.
    @ObservationIgnored var onApplyEepToGrid: ((EepGridApplyScope, Int?, EepDraftState) async -> Result<EepEnvironmentSnapshot, Error>)?
    @ObservationIgnored var onSaveEepInventoryAsset: ((EepDraftState) async -> Result<UUID, Error>)?

    /// Shared backend-agnostic avatar pose coordinator (`G-454-2`) and live local poser state.
    @ObservationIgnored let avatarPoseCoordinator = AvatarPoseCoordinator()
    /// Active local-only animation preview UUID on the self avatar, observed by Animation Explorer.
    private(set) var activeLocalPreviewAnimationId: UUID?
    @ObservationIgnored let avatarRenderExceptionStore = AvatarRenderExceptionStore()
    @ObservationIgnored var avatarRenderExceptionsDefaults: UserDefaults = .standard
    @ObservationIgnored private var avatarRenderExceptionsAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var avatarRenderExceptionsSelfId: UUID?
    private(set) var avatarRenderExceptionSnapshot: AvatarRenderExceptionSnapshot = .empty
    private(set) var avatarRenderOverrides: [UUID: AvatarRenderSetting] = [:]
    private(set) var avatarPoserState = AvatarPoserState()
    private(set) var selfSkeletonResetToken: Int = 0
    @ObservationIgnored var onSelfPoserOverridesChanged: (([String: PoserQuat]) -> Void)?
    private(set) var eepLocalPreview: EepLocalPreviewPayload?
    private(set) var eepPresets: [EepPresetRecord] = []
    var quickPrefsCameraPreset: QuickCameraPreset = .rear
    var quickPrefsMaxAvatarComplexity: Int = QuickPrefsMath.complexityDefault

    var movementLocomotion = MovementLocomotionState()
    /// Provider reading the single authoritative `AutoPilotState` owned by
    /// `NavigationCoordinator`.
    @ObservationIgnored var autoPilotStateProvider: (() -> AutoPilotState)?
    var movementWireState: MovementWireState = .pendingBaseGapB346_1
    private(set) var lastDispatchedMovement: MovementControlState?
    var movementControlStyle: MovementControlStyle = MovementPreferences.controlStyle()
    private(set) var movementJoystickResetEpoch: Int = 0
    var movementPressedButtonsState = MovementPressedButtons.none

    private(set) var movementBodyYaw: Float = 0
    @ObservationIgnored private var movementJoystickState: TouchJoystickState = .neutral
    @ObservationIgnored private var movementDispatchLoop: MovementDispatchLoop?

    // MARK: - App-Only Excluded-Type Settings (UIKit / App Target)

    // c666: WorldInputFocus.swift / AnimeshPreferences.swift are
    // excluded from SwiftPM LinkpointCore and platform-neutral
    // (Foundation + linkpoint_base; AppKit branch in
    // WorldInputFocus), while SessionBridge/LinkpointApp (both app
    // targets) reference these members — gate on !SWIFT_PACKAGE,
    // not UIKit (d1b96a70 macOS job 153437590509; c663 precedent).
    #if !SWIFT_PACKAGE
        @ObservationIgnored lazy var worldInputFocusController = WorldInputFocusController(input: worldInputController)
        private(set) var animeshPreferences: AnimeshPreferences = .default
    #endif
    // Language preference is platform-neutral (Foundation + linkpoint_base
    // types only) and LanguageSettingsView compiles on native macOS, so
    // these members must not be UIKit-gated (Appetize macOS job). Their
    // types live in LanguagePreference.swift, excluded from the SwiftPM
    // LinkpointCore target (it imports linkpoint_base), so the cluster is
    // gated on !SWIFT_PACKAGE: present in both Xcode app targets, absent
    // under swift test (s1372).
    #if !SWIFT_PACKAGE
        private(set) var languagePreference: LanguagePreferenceValue = .default
        private(set) var languagePush: LanguagePushResult = .noSession
    #endif

    #if !SWIFT_PACKAGE
        @ObservationIgnored private var pendingPreLoginLanguage: LanguagePreferenceValue?
    #endif
    @ObservationIgnored var onResolvedCoreLanguage: (() -> String?)?
    #if !SWIFT_PACKAGE
        @ObservationIgnored var onApplyCoreAnimeshSettings: ((AnimeshPreferences) -> Void)?
    #endif
    #if !SWIFT_PACKAGE
        @ObservationIgnored var onApplyCoreLanguagePreference: ((LanguagePreferenceValue) -> Void)?
        @ObservationIgnored var onPushCoreAgentLanguage: ((LanguagePreferenceValue, @escaping (LanguagePushResult) -> Void) -> Void)?
    #endif

    #if !SWIFT_PACKAGE
        private var resolvedLanguageDisplay: String {
            let localResolved = LanguageResolverValue.resolve(
                languagePreference.language,
                systemLanguage: LanguageResolverValue.systemLanguageCode()
            )
            if hasActiveSession, let core = onResolvedCoreLanguage?() {
                if case .canonical(let coreTag) = LocalePackCatalogPolicy.normalize(core),
                   LocalePackCatalogPolicy.bundledCanonicalTags.contains(coreTag) {
                    if coreTag == "en", localResolved != "en" {
                        return localResolved
                    }
                    return coreTag
                }
                return localResolved
            }
            return localResolved
        }

        var resolvedLanguageLabel: String { resolvedLanguageDisplay }
        var languageGridCode: String { LanguageResolverValue.gridCode(resolvedLanguageDisplay) }
        var languageSectionAvailable: Bool { LanguagePreferenceValue.capabilityAvailableInM2 }
        /// The app's UI locale (D-LANG-4): the resolved language mapped
        /// through `LocalePackCatalogPolicy.bundleLocalization(forCanonicalTag:)`
        /// (so canonical `zh-CN` resolves to Apple bundle `zh-Hans`),
        /// injected at the root via `.environment(\.locale, appLocale)`.
        /// SwiftUI controls using `LocalizedStringKey` (via `L10n.*.key`)
        /// and computed strings using `LocalizedStrings.resolve(_:locale:)`
        /// (via `LocalizedStringResource` bound to `@Environment(\.locale)`
        /// or `appLocale`) update live with no app restart. Bare
        /// `String(localized:)` reads the process locale and does NOT
        /// follow `.environment(\.locale)`, so views must not call it.
        var appLocale: Locale {
            Self.resolvedAppLocale(forCanonicalTag: resolvedLanguageDisplay)
        }

        /// Active picker tag for `AppLanguagePillPolicy` (`""` for system default,
        /// canonical BCP-47 tag such as `"pt-BR"` or `"zh-CN"` otherwise).
        var activeLanguagePickerTag: String {
            let stored = languagePreference.language
            if stored == LanguagePreferenceValue.defaultCode || stored.isEmpty {
                return AppLanguagePillPolicy.systemDefaultTag
            }
            if case .canonical(let tag) = LocalePackCatalogPolicy.normalize(stored) {
                return tag
            }
            return stored
        }

        /// The app's UI layout direction derived from
        /// `LocalePackCatalogPolicy.entry(forCanonicalTag:)?.isRightToLeft`,
        /// injected at the root via `.environment(\.layoutDirection, appLayoutDirection)`.
        var appLayoutDirection: LayoutDirection {
            Self.resolvedLayoutDirection(forCanonicalTag: resolvedLanguageDisplay)
        }

        /// Canonical BCP-47 speech language tag for VoiceOver announcements
        /// (WCAG 2.2 SC 3.1.1), synchronized with `LinkpointAccessibilityAnnouncer`.
        var appSpeechLanguageTag: String {
            Self.resolvedSpeechLanguageTag(forCanonicalTag: resolvedLanguageDisplay)
        }

        private func syncAccessibilitySpeechLanguage() {
            LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag = appSpeechLanguageTag
        }
    #endif

    /// Pure-Swift helper resolving an Apple bundle `Locale` from a canonical
    /// or legacy tag (`zh-CN` -> `zh-Hans`) via `LocalePackCatalogPolicy`.
    nonisolated static func resolvedAppLocale(forCanonicalTag tag: String) -> Locale {
        let canonical: String
        if case .canonical(let normalized) = LocalePackCatalogPolicy.normalize(tag) {
            canonical = normalized
        } else {
            canonical = tag
        }
        let bundleId = LocalePackCatalogPolicy.entry(forCanonicalTag: canonical)?.bundleLocalization
            ?? canonical
        return Locale(identifier: bundleId)
    }

    /// Pure-Swift helper resolving the canonical BCP-47 VoiceOver speech
    /// language tag (`zh-Hans` -> `zh-CN`, `pt` -> `pt-BR`) via
    /// `LocalePackCatalogPolicy`.
    nonisolated static func resolvedSpeechLanguageTag(forCanonicalTag tag: String) -> String {
        LocalePackCatalogPolicy.speechLanguageTag(for: tag) ?? "en"
    }

    /// Pure-Swift helper resolving SwiftUI `LayoutDirection` for a canonical
    /// or legacy tag (`ar` -> `.rightToLeft`, all others -> `.leftToRight`).
    nonisolated static func resolvedLayoutDirection(forCanonicalTag tag: String) -> LayoutDirection {
        let canonical: String
        if case .canonical(let normalized) = LocalePackCatalogPolicy.normalize(tag) {
            canonical = normalized
        } else {
            canonical = tag
        }
        let isRTL = LocalePackCatalogPolicy.entry(forCanonicalTag: canonical)?.isRightToLeft ?? false
        return isRTL ? .rightToLeft : .leftToRight
    }

    /// Pure-Swift helper computing launch-time legacy tag migration using
    /// `LocalePackCatalogPolicy.migrationPlan(storedTag:)`:
    /// - `"default"` stays `"default"` with no rewrite.
    /// - Legacy tags (`pt` -> `pt-BR`, `zh-Hans` -> `zh-CN`) return the
    ///   rewritten canonical tag with `shouldPersistRewrite == true`.
    /// - Unsupported tags (`zh-Hant`, `pt-PT`, unknown) are preserved untouched.
    nonisolated static func migratedLanguageTag(
        storedTag: String,
        defaultCode: String = "default"
    ) -> (tag: String, shouldPersistRewrite: Bool) {
        if storedTag == defaultCode {
            return (storedTag, false)
        }
        switch LocalePackCatalogPolicy.migrationPlan(storedTag: storedTag) {
        case .rewrite(let canonical):
            return (canonical, true)
        case .none:
            return (storedTag, false)
        case .preserveUnsupported(let raw):
            return (raw, false)
        }
    }

    // Account bindings & session flags
    @ObservationIgnored private var hasActiveSession: Bool = false
    @ObservationIgnored private var sessionCapabilities: [String: String] = [:]
    private(set) var endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    @ObservationIgnored private var graphicsRenderAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var animeshAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var lodAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var cacheAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var appearanceAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var languageAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var accessibilityAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var worldInputAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var eepPresetsAccount: (gridKey: String, name: String)?
    @ObservationIgnored private let eepPresetStore: EepPresetStore
    @ObservationIgnored private var pendingPreLoginAppearance: AppearanceValue?
    @ObservationIgnored private var glowPreferences: GlowPreferences = .default

    // Coordinator / cross-store callbacks
    @ObservationIgnored var onRememberedAccount: (() -> (gridKey: String, name: String)?)?
    @ObservationIgnored var onAccessibilitySettingsChanged: ((AccessibilitySettingsValue) -> Void)?
    @ObservationIgnored var onAppLocaleChanged: ((Locale) -> Void)?
    @ObservationIgnored var onApplyQuickCameraPreset: ((QuickCameraPreset) -> Bool)?
    @ObservationIgnored var onSetCoreHoverHeight: ((Float) -> Void)?
    @ObservationIgnored let hoverSyncCoordinator: HoverSyncCoordinator

    init(
        motionGateway: any MotionInterpolationGateway = PendingBaseMotionInterpolationGateway(),
        streamingGateway: any AssetStreamingGateway = PendingBaseAssetStreamingGateway(),
        hoverSyncTransport: (any CapabilityHTTPTransport)? = nil,
        hoverDebounceNanoseconds: UInt64 = HoverSyncCoordinator.defaultDebounceNanoseconds,
        eepPresetStore: EepPresetStore = EepPresetStore()
    ) {
        self.motionGateway = motionGateway
        self.streamingGateway = streamingGateway
        self.eepPresetStore = eepPresetStore
        self.hoverSyncCoordinator = HoverSyncCoordinator(
            transport: hoverSyncTransport,
            debounceNanoseconds: hoverDebounceNanoseconds
        )
        let storedComplexity = UserDefaults.standard.integer(forKey: "max_avatar_complexity")
        self.quickPrefsMaxAvatarComplexity = storedComplexity == 0
            ? QuickPrefsMath.complexityDefault
            : min(max(storedComplexity, QuickPrefsMath.complexityMin), QuickPrefsMath.complexityMax)
        if UserDefaults.standard.object(forKey: SessionLifecycleStore.Prefs.shadowDetail) != nil {
            self.shadowDetail = shadowDetailClamped(
                UserDefaults.standard.integer(forKey: SessionLifecycleStore.Prefs.shadowDetail)
            )
        }
        #if !SWIFT_PACKAGE
            syncAccessibilitySpeechLanguage()
        #endif
    }

    /// Loads remembered-account pre-login appearance, language, and accessibility
    /// settings at launch.
    func loadRememberedPreLoginSettings(account: (gridKey: String, name: String)?) {
        guard let account else { return }
        let appearance = AppearanceValue.parse(
            AppearanceStore.load(gridKey: account.gridKey, name: account.name)
        )
        if AccessibilitySettingsStore.exists(gridKey: account.gridKey, name: account.name) {
            accessibilitySettings = AccessibilitySettingsValue.parse(
                AccessibilitySettingsStore.load(gridKey: account.gridKey, name: account.name)
            )
        } else {
            accessibilitySettings = AccessibilitySettingsValue.freshInstall()
        }
        applyAppearance(
            layoutKey: appearance.layoutKey,
            paletteKey: appearance.paletteKey,
            glassEffectsEnabled: appearance.glassEffectsEnabled,
            persistedCustomTheme: CustomThemeCodec.parsePersistedOrNull(
                appearance.customThemeJson,
                localizedDefaultName: localizedThemeDefaultName
            ),
            previewCustomTheme: nil
        )
        #if !SWIFT_PACKAGE
            let langText = LanguagePreferenceStore.load(gridKey: account.gridKey, name: account.name)
            let parsed = LanguagePreferenceValue.parse(langText)
            languagePreference = migrateAndPersistLanguagePreference(parsed, account: account)
            syncAccessibilitySpeechLanguage()
        #endif
        // Legacy accessibility remap table is migrated into world-input
        // settings by loadWorldInputSettings(); nothing to load here.
    }

    /// Exposes the active hover-sync URLSession delegate for unit tests.
    var hoverSyncSessionDelegate: URLSessionDelegate? {
        hoverSyncCoordinator.sessionDelegate
    }

    /// Updates the active grid `EndpointSecurityPolicy`, invalidates prior
    /// hover-sync sessions if the policy changed, and re-filters cached capabilities.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        endpointSecurityPolicy = policy
        hoverSyncCoordinator.updateEndpointSecurityPolicy(policy)
        if !sessionCapabilities.isEmpty {
            sessionCapabilities = policy.filterCapabilityUrls(sessionCapabilities)
        }
    }

    // MARK: - Session Binding

    func bindSession(
        gridKey: String,
        name: String,
        selfAvatarId: UUID? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    ) {
        hasActiveSession = true
        self.endpointSecurityPolicy = endpointSecurityPolicy
        hoverSyncCoordinator.resetEndpointSecurityPolicy(to: endpointSecurityPolicy)
        movementWireState = (onDispatchCoreMovement != nil || onSetCoreMovement != nil || onDispatchMovement != nil) ? .ready : .pendingBaseGapB346_1
        graphicsRenderAccount = (gridKey: gridKey, name: name)
        graphicsRenderPreferences = GraphicsRenderPreferences.load(gridKey: gridKey, name: name)
        syncPredictivePreloaderGate()
        renderBackend = RenderBackend.byKey(graphicsRenderPreferences.renderBackendKey)
        let capability = RenderBackendProbe.detectMetalCapability()
        if !renderAttemptRecoveryChecked {
            renderAttemptRecoveryChecked = true
            let marker = UserDefaults.standard.string(forKey: Self.renderAttemptMarkerDefaultsKey)
            UserDefaults.standard.removeObject(forKey: Self.renderAttemptMarkerDefaultsKey)
            if let recovery = RenderBackendProbe.buildInterruptedAttemptFallback(
                requested: renderBackend,
                capability: capability,
                marker: marker
            ) {
                var prefs = graphicsRenderPreferences
                prefs.renderBackendKey = RenderBackend.metalReduced.key
                graphicsRenderPreferences = prefs
                prefs.save(gridKey: gridKey, name: name)
                renderBackend = .metalReduced
                renderBackendStatus = recovery
            } else {
                renderBackendStatus = RenderBackendProbe.evaluatePreFlight(
                    requested: renderBackend,
                    capability: capability
                )
            }
        } else {
            renderBackendStatus = RenderBackendProbe.evaluatePreFlight(
                requested: renderBackend,
                capability: capability
            )
        }
        armAdaptiveQuality()

        glowPreferences = GlowPreferences.load()
        glowOn = glowPreferences.enabled

        lodAccount = (gridKey: gridKey, name: name)
        let storedLodPrefs = LodPreferences.load(gridKey: gridKey, name: name)
        let reconciledLodPrefs = LodPreferences.reconciled(
            with: graphicsRenderPreferences,
            showLodDebug: storedLodPrefs.showLodDebug
        )
        applyLodPreferences(reconciledLodPrefs)

        loadCachePreferences(gridKey: gridKey, name: name)

        worldInputAccount = (gridKey: gridKey, name: name)
        loadWorldInputSettings()

        eepPresetsAccount = (gridKey: gridKey, name: name)
        eepPresets = eepPresetStore.load(gridKey: gridKey, name: name)

        avatarRenderExceptionsAccount = (gridKey: gridKey, name: name)
        avatarRenderExceptionsSelfId = selfAvatarId
        loadAvatarRenderExceptions(gridKey: gridKey, name: name, selfAvatarId: selfAvatarId)

        appearanceAccount = (gridKey: gridKey, name: name)
        loadAppearance()

        accessibilityAccount = (gridKey: gridKey, name: name)
        loadAccessibilitySettings()

        #if !SWIFT_PACKAGE
            animeshAccount = (gridKey: gridKey, name: name)
            animeshPreferences = AnimeshPreferences.load(gridKey: gridKey, name: name)
            onApplyCoreAnimeshSettings?(animeshPreferences)
        #endif
        #if !SWIFT_PACKAGE
            languageAccount = (gridKey: gridKey, name: name)
            loadLanguagePreference()
        #endif
    }

    /// Reloads all per-account persisted preferences and settings files for the
    /// currently bound session (or remembered pre-login account when signed out)
    /// after a backup restore completes.
    func reloadPersistedPreferencesForActiveAccount() {
        guard let account = graphicsRenderAccount else {
            loadRememberedPreLoginSettings(account: onRememberedAccount?())
            return
        }
        graphicsRenderPreferences = GraphicsRenderPreferences.load(
            gridKey: account.gridKey,
            name: account.name
        )
        predictivePreloader.enabled = graphicsRenderPreferences.predictiveTexturePreloading
        renderBackend = RenderBackend.byKey(graphicsRenderPreferences.renderBackendKey)

        let storedLodPrefs = LodPreferences.load(
            gridKey: account.gridKey,
            name: account.name
        )
        let reconciledLodPrefs = LodPreferences.reconciled(
            with: graphicsRenderPreferences,
            showLodDebug: storedLodPrefs.showLodDebug
        )
        applyLodPreferences(reconciledLodPrefs)

        loadCachePreferences(gridKey: account.gridKey, name: account.name)
        loadWorldInputSettings()
        eepPresets = eepPresetStore.load(gridKey: account.gridKey, name: account.name)
        loadAppearance()
        loadAccessibilitySettings()

        #if !SWIFT_PACKAGE
            animeshPreferences = AnimeshPreferences.load(
                gridKey: account.gridKey,
                name: account.name
            )
            onApplyCoreAnimeshSettings?(animeshPreferences)
            loadLanguagePreference()
        #endif
    }

    func applyCapabilities(_ capabilities: [String: String]) {
        sessionCapabilities = endpointSecurityPolicy.filterCapabilityUrls(capabilities)
    }

    // MARK: - Graphics, Render Backend & Adaptive Quality

    func updateGraphicsRenderPreferences(_ preferences: GraphicsRenderPreferences) {
        let clamped = preferences.clamped()
        graphicsRenderPreferences = clamped
        syncPredictivePreloaderGate()
        renderBackend = RenderBackend.byKey(clamped.renderBackendKey)
        if let account = graphicsRenderAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
        let reconciledLod = LodPreferences.reconciled(with: clamped, showLodDebug: showLodDebug)
        applyLodPreferences(reconciledLod)
        if let account = lodAccount {
            reconciledLod.save(gridKey: account.gridKey, name: account.name)
        }
        armAdaptiveQuality()
    }

    var ssaoQuality: SsaoQuality {
        graphicsRenderPreferences.ssaoQuality
    }

    var antiAliasingMode: AntiAliasingMode {
        graphicsRenderPreferences.antiAliasingMode
    }

    var ssrEnabled: Bool {
        graphicsRenderPreferences.resolvedSsrEnabled
    }

    var activeWorldRenderQualityConfig: WorldRenderQualityConfig {
        WorldRenderQualityConfig.resolve(
            backend: renderBackend,
            drawDistanceMeters: graphicsRenderPreferences.drawDistanceMeters,
            shadowDetail: shadowDetail,
            glowOn: glowOn,
            ssaoQuality: ssaoQuality,
            antiAliasingMode: antiAliasingMode,
            ssrEnabled: ssrEnabled
        )
    }

    func setSsaoQuality(_ quality: SsaoQuality) {
        var next = graphicsRenderPreferences
        next.ssaoQualityKey = quality.key
        updateGraphicsRenderPreferences(next)
    }

    func setAntiAliasingMode(_ mode: AntiAliasingMode) {
        var next = graphicsRenderPreferences
        next.antiAliasingModeKey = mode.key
        updateGraphicsRenderPreferences(next)
    }

    func setSsrEnabled(_ enabled: Bool) {
        var next = graphicsRenderPreferences
        next.ssrEnabled = enabled
        updateGraphicsRenderPreferences(next)
    }

    func setRenderBackend(_ backend: RenderBackend) {
        var prefs = graphicsRenderPreferences
        prefs.renderBackendKey = backend.key
        graphicsRenderPreferences = prefs
        if let account = graphicsRenderAccount {
            prefs.save(gridKey: account.gridKey, name: account.name)
        }
        renderBackend = backend
        if backend != .metal {
            // Leaving full Metal by choice: no interrupted attempt can
            // be pending against a backend the user no longer persists
            // (Android #856 completeRenderAttempt on backend switch).
            clearRenderAttemptMarker()
        }
        renderBackendStatus = RenderBackendProbe.evaluatePreFlight(
            requested: backend,
            capability: RenderBackendProbe.detectMetalCapability()
        )
    }

    func updateRenderBackendStatus(_ status: RenderBackendStatus) {
        renderBackendStatus = status
    }

    /// Publish the latest measured scene diagnostics snapshot from the live
    /// Metal render engine (`SceneDiagnostics.buildSnapshot`).
    func updateSceneDiagnostics(_ snapshot: SceneDiagnosticsSnapshot?) {
        sceneDiagnostics = snapshot
    }

    func dismissRenderFallbackNotice() {
        var status = renderBackendStatus
        status.noticeDismissed = true
        renderBackendStatus = status
    }

    /// Record that a full-Metal engine start is beginning, so a
    /// process death before readiness auto-reverts to Reduced
    /// Metal next launch (mirror cycle 640). Reduced Metal starts
    /// write nothing — there is no lower tier to revert to.
    func markRenderAttemptStarted() {
        guard renderBackend == .metal else { return }
        UserDefaults.standard.set(
            RenderBackendProbe.encodeRenderAttemptMarker(backend: renderBackend),
            forKey: Self.renderAttemptMarkerDefaultsKey
        )
    }

    /// The engine reached readiness: the attempt marker has done
    /// its job and must not trigger a recovery next launch.
    func clearRenderAttemptMarker() {
        UserDefaults.standard.removeObject(forKey: Self.renderAttemptMarkerDefaultsKey)
    }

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

    func feedAdaptiveFpsSample(_ fps: Int) {
        guard let decision = adaptiveQualitySession.feed(fps: fps),
              let target = decision.targetLevel else { return }
        applyAdaptivePreset(GraphicsPreset.byLevel(target), reason: decision.reason)
    }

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

    private func armAdaptiveQuality() {
        let prefs = graphicsRenderPreferences
        let ceiling = prefs.adaptiveQualityCeilingLevel
            ?? WorldRenderOptimization.matchingPreset(
                prefs.snapshot(shadowDetail: shadowDetail, glowOn: glowOn)
            )?.rawValue ?? GraphicsPreset.recommended.rawValue
        adaptiveQualitySession.arm(enabled: prefs.adaptiveQualityEnabled, ceilingLevel: ceiling)
        adaptiveQualityStatus = adaptiveQualitySession.statusText
    }

    // MARK: - Glow & Spot Shadow

    func setGlowOn(_ enabled: Bool) {
        glowPreferences = GlowPreferences(enabled: enabled)
        _ = GlowPreferences.save(glowPreferences)
        glowOn = enabled
    }

    func setShadowDetail(_ level: Int) {
        let clamped = shadowDetailClamped(level)
        shadowDetail = clamped
        UserDefaults.standard.set(clamped, forKey: SessionLifecycleStore.Prefs.shadowDetail)
    }

    // MARK: - LOD Preferences & Debug Snapshot

    func applyLodPreferences(_ preferences: LodPreferences) {
        lodFactor = preferences.lodFactor
        drawDistance = preferences.drawDistance
        showLodDebug = preferences.showLodDebug
    }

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

    func setLodFactor(_ factor: Float) {
        updateLodPreferences(LodPreferences(
            lodFactor: factor,
            drawDistance: drawDistance,
            showLodDebug: showLodDebug
        ))
    }

    func resetLodFactor() {
        setLodFactor(LodPreferences.defaultLodFactor)
    }

    func setDrawDistance(_ metres: Int) {
        updateLodPreferences(LodPreferences(
            lodFactor: lodFactor,
            drawDistance: metres,
            showLodDebug: showLodDebug
        ))
    }

    func setShowLodDebug(_ show: Bool) {
        updateLodPreferences(LodPreferences(
            lodFactor: lodFactor,
            drawDistance: drawDistance,
            showLodDebug: show
        ))
    }

    func noteLatestCameraPosition(_ position: SIMD3<Float>) {
        latestCameraPosition = position
        latestViewportCameraEye = position
    }

    /// Pure-Swift LOD histogram breakdown of drawn non-HUD objects within `drawDistance`.
    struct LodHistogramCounts: Equatable {
        let lowest: Int
        let low: Int
        let medium: Int
        let highLod: Int
    }

    /// Computes live LOD detail counts across `sceneStore` relative to `cameraEye`.
    /// Returns `nil` before any live scene objects or diagnostics have arrived.
    func computeLodHistogram(cameraEye: SIMD3<Float>? = nil) -> LodHistogramCounts? {
        guard sceneStore.objectCount > 0 || sceneDiagnostics != nil else {
            return nil
        }
        let eye = cameraEye ?? latestViewportCameraEye
        let counts = sceneStore.computeLodHistogram(
            cameraPosition: eye,
            drawDistance: Float(drawDistance),
            lodFactor: lodFactor
        )
        return LodHistogramCounts(
            lowest: counts.lowest,
            low: counts.low,
            medium: counts.medium,
            highLod: counts.highLod
        )
    }

    /// Records the latest viewport camera eye, diagnostics snapshot, and selected object ID
    /// for `refreshLodDebugSnapshot()`.
    func noteViewportTelemetry(
        cameraEye: SIMD3<Float>,
        diagnostics: SceneDiagnosticsSnapshot,
        selectedLocalId: Int64?
    ) {
        latestViewportCameraEye = cameraEye
        latestCameraPosition = cameraEye
        selectedViewportObjectLocalId = selectedLocalId
        sceneDiagnostics = diagnostics
    }

    func refreshLodDebugSnapshot() {
        #if canImport(UIKit)
            guard let counts = computeLodHistogram() else {
                lodDebugSnapshot = nil
                return
            }
            var selectedReadout: LodSelectedObject?
            if let selectedId = selectedViewportObjectLocalId,
               let obj = sceneStore.object(localId: selectedId) {
                let worldPos = sceneStore.worldTransform(localId: obj.localId)?.position ?? obj.position
                let distance = simd_length(worldPos - latestViewportCameraEye)
                let radius = MeshLod.meshRadius(
                    scaleX: obj.scale.x,
                    scaleY: obj.scale.y,
                    scaleZ: obj.scale.z
                )
                let factor = max(lodFactor, MeshLod.minLodFactor)
                let detail = MeshLod.selectDetail(
                    distance: distance,
                    radius: radius,
                    lodFactor: factor
                )
                let tanValue: Float? = distance > 0 ? (factor * radius) / distance : nil
                selectedReadout = LodSelectedObject(
                    detail: detail,
                    distance: distance,
                    radius: radius,
                    tan: tanValue,
                    lodFactor: factor
                )
            }
            lodDebugSnapshot = LodDebugSnapshot(
                histogram: LodHistogram(
                    lowest: counts.lowest,
                    low: counts.low,
                    medium: counts.medium,
                    highLod: counts.highLod
                ),
                selected: selectedReadout
            )
        #endif
    }

    #if canImport(UIKit)
        func noteLodDebugSnapshot(_ snapshot: LodDebugSnapshot) {
            lodDebugSnapshot = snapshot
        }

        func clearLodDebugSnapshot() {
            lodDebugSnapshot = nil
        }
    #endif

    // MARK: - Live Scene Store & Diagnostics (Filament Metal Host)

    /// Ingest a region object into the native iOS `SceneStore`.
    func ingestSceneObject(_ object: SceneCullObject) {
        sceneStore.upsert(object)
    }

    /// Ingest a batch of region objects into the native iOS `SceneStore`.
    func ingestSceneObjects(_ objects: [SceneCullObject]) {
        sceneStore.upsertBatch(objects)
    }

    /// Remove a killed region object from the native iOS `SceneStore`.
    func removeSceneObject(localId: Int64) {
        sceneStore.remove(localId: localId)
    }

    /// Replace the resolved self-worn attachment index and bump the observable revision.
    func replaceSelfAttachments(_ records: [SelfWornAttachmentRecord]) {
        sceneStore.replaceSelfAttachments(records)
        selfAttachmentsRevision &+= 1
    }

    /// Clear all region objects on region change or logout.
    func clearSceneStore() {
        sceneStore.clear()
        selfAttachmentsRevision &+= 1
        clearSimTelemetry()
        latestLiveSceneSnapshot = nil
        isRendererComplexityActive = false
        lastRendererComplexitySceneVersion = nil
        if selfAvatarComplexity != nil {
            selfAvatarComplexity = nil
        }
    }

    /// Record a live `SceneDiagnosticsSnapshot` produced by the Filament Metal renderer.
    func noteSceneDiagnostics(_ snapshot: SceneDiagnosticsSnapshot) {
        sceneDiagnostics = snapshot
    }

    /// Clear live scene diagnostics on logout.
    func clearSceneDiagnostics() {
        sceneDiagnostics = nil
    }

    // MARK: - Live SimStats Telemetry (Low 140, G-567-1)

    /// Updates the current region handle for `SimStats` matching and clears
    /// stale simulator telemetry whenever the region changes.
    func setSimTelemetryRegion(handle: Int64) {
        if simTelemetryCoordinator.setCurrentRegion(handle: handle) {
            simTelemetrySnapshot = nil
            simStatsFreshnessPlan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
                snapshot: nil,
                nowMs: 0,
                lastUpdateText: nil
            )
        }
    }

    /// Updates the current region coordinates for `SimStats` matching and clears
    /// stale simulator telemetry whenever the region changes.
    func setSimTelemetryRegion(regionX: UInt32, regionY: UInt32) {
        if simTelemetryCoordinator.setCurrentRegion(regionX: regionX, regionY: regionY) {
            simTelemetrySnapshot = nil
            simStatsFreshnessPlan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
                snapshot: nil,
                nowMs: 0,
                lastUpdateText: nil
            )
        }
    }

    /// Updates latest circuit RTT / counter baselines without emitting a new SimStats snapshot.
    func updateCircuitTelemetryMetrics(
        pingRttMs: Int64? = nil,
        counters: SharedStateSimStatsPolicy.CircuitCounters? = nil
    ) {
        simTelemetryCoordinator.updateCircuitMetrics(
            pingRttMs: pingRttMs,
            counters: counters
        )
    }

    /// Ingests a decoded or raw `SimStats (Low 140)` packet through
    /// `SharedStateSimStatsPolicy.decodeSimStats`, `windowedPacketLossRatio`,
    /// and `reduceTelemetry`, publishing the latest snapshot and freshness plan.
    @discardableResult
    func ingestSimStats(
        regionWords: [UInt32],
        statBlocks: [(id: UInt32, value: Double)],
        declaredStatCount: Int,
        pingRttMs: Int64? = nil,
        circuitCounters: SharedStateSimStatsPolicy.CircuitCounters? = nil,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000.0),
        sceneActive: Bool,
        lastUpdateText: String? = nil
    ) -> Result<
        SharedStateSimStatsPolicy.SimTelemetrySnapshot,
        SharedStateSimStatsPolicy.TelemetryRejection
    >? {
        let result = simTelemetryCoordinator.ingestPacket(
            regionWords: regionWords,
            statBlocks: statBlocks,
            declaredStatCount: declaredStatCount,
            pingRttMs: pingRttMs,
            circuitCounters: circuitCounters,
            nowMs: nowMs,
            sceneActive: sceneActive
        )
        if case .success(let snapshot) = result {
            simTelemetrySnapshot = snapshot
            simStatsFreshnessPlan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
                snapshot: snapshot,
                nowMs: nowMs,
                lastUpdateText: lastUpdateText
            )
        }
        return result
    }

    /// Re-evaluates `simStatsFreshnessPlan` at `nowMs` (e.g. on 1 Hz UI ticks)
    /// so aged readings transition from `.live` to `.stale`.
    @discardableResult
    func refreshSimStatsFreshness(
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000.0),
        lastUpdateText: String? = nil
    ) -> SharedStateSimStatsPolicy.SimStatsFreshnessPlan {
        let resolvedLastUpdate = lastUpdateText ?? simTelemetrySnapshot.flatMap {
            formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs)
        }
        let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: simTelemetrySnapshot,
            nowMs: nowMs,
            lastUpdateText: resolvedLastUpdate
        )
        simStatsFreshnessPlan = plan
        return plan
    }

    /// Clears live simulator telemetry immediately on region change or logout.
    func clearSimTelemetry(resetRegion: Bool = false) {
        if resetRegion {
            simTelemetryCoordinator.resetForLogout()
        } else {
            simTelemetryCoordinator.clearTelemetry()
        }
        simTelemetrySnapshot = nil
        simStatsFreshnessPlan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: nil,
            nowMs: 0,
            lastUpdateText: nil
        )
    }

    // MARK: - Streaming Cache

    private final class StreamingControllerBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: StreamingCacheController?

        var controller: StreamingCacheController? {
            get { lock.withLock { storage } }
            set { lock.withLock { storage = newValue } }
        }
    }

    private struct CacheInitializationResult: Sendable {
        let manager: AssetCacheManager
        let controller: StreamingCacheController
        let overview: CacheOverview
    }

    func waitForPendingCacheOperations() async {
        await cacheOperationsCoordinator.waitUntilIdle()
    }

    /// Returns the active `.sounds` disk cache bucket when cache preferences are loaded.
    var soundsDiskCache: DiskByteCache? {
        cacheManager?.sounds
    }

    func ensureSoundsCache(gridKey: String, name: String) -> DiskByteCache {
        if let manager = cacheManager,
           let account = cacheAccount,
           account.gridKey == gridKey,
           account.name == name {
            return manager.sounds
        }
        loadCachePreferences(gridKey: gridKey, name: name)
        if let manager = cacheManager {
            return manager.sounds
        }
        let key = CacheDirectory.accountKey(gridKey: gridKey, name: name)
        let root = CacheDirectory.rootURL(accountKey: key)
        return DiskByteCache(
            directory: root.appendingPathComponent(CacheBucket.sounds.dirName),
            maxBytes: 0,
            enabled: false
        )
    }

    func ensureDownloadsCache(gridKey: String, name: String) -> DiskByteCache {
        if let manager = cacheManager,
           let account = cacheAccount,
           account.gridKey == gridKey,
           account.name == name {
            return manager.downloads
        }
        loadCachePreferences(gridKey: gridKey, name: name)
        if let manager = cacheManager {
            return manager.downloads
        }
        let key = CacheDirectory.accountKey(gridKey: gridKey, name: name)
        let root = CacheDirectory.rootURL(accountKey: key)
        return DiskByteCache(
            directory: root.appendingPathComponent(CacheBucket.downloads.dirName),
            maxBytes: 0,
            enabled: false
        )
    }

    func loadCachePreferences(gridKey: String, name: String) {
        if let existing = cacheManager,
           let account = cacheAccount,
           account.gridKey == gridKey,
           account.name == name {
            _ = existing
            refreshCacheOverview()
            return
        }
        let prefs = CachePreferences.load(gridKey: gridKey, name: name)
        cacheAccount = (gridKey: gridKey, name: name)
        cachePreferences = prefs
        cacheSessionGeneration &+= 1
        let expectedGeneration = cacheSessionGeneration
        cacheOperationsCoordinator.cancelPending()
        cacheOverviewCoordinator.reset()
        backgroundCacheEngine?.stop()
        backgroundCacheEngine = nil
        cacheManager = nil
        streamingCacheController = nil
        isCacheReady = false
        cacheOverview = nil

        let key = CacheDirectory.accountKey(gridKey: gridKey, name: name)
        let hook = onCacheOperationExecuted
        let contributors = pendingExternalContributors
        cacheOperationsCoordinator.enqueue(
            operation: {
                hook?("setup", Thread.isMainThread)
                let root = CacheDirectory.rootURL(accountKey: key)
                let controllerBox = StreamingControllerBox()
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
                        return controllerBox.controller?.streamingBytesUsed() ?? 0
                    },
                    externalEntryCountProvider: { bucket in
                        guard bucket == .streaming else { return 0 }
                        return controllerBox.controller?.streamingCache?.entryCount() ?? 0
                    },
                    externalClearer: { bucket in
                        guard bucket == .streaming else { return }
                        controllerBox.controller?.clearStreamingCache()
                    },
                    externalContributors: contributors
                )
                let controller = StreamingCacheController(
                    rootDir: root,
                    streamingLimitBytes: manager.bucketLimitBytes(.streaming),
                    downloadsLimitBytes: manager.bucketLimitBytes(.downloads),
                    streamingEnabled: prefs.isEnabled && prefs.isBucketEnabled(.streaming),
                    downloadsEnabled: prefs.isEnabled && prefs.isBucketEnabled(.downloads)
                )
                controllerBox.controller = controller
                let initialOverview = manager.overview()
                return CacheInitializationResult(
                    manager: manager,
                    controller: controller,
                    overview: initialOverview
                )
            },
            onComplete: { [weak self] result in
                guard let self, self.cacheSessionGeneration == expectedGeneration else { return }
                self.streamingCacheController = result.controller
                self.cacheManager = result.manager
                self.installBackgroundCacheEngine(
                    manager: result.manager
                )
                self.isCacheReady = true
                self.cacheOverviewCoordinator.publishPrecomputed(
                    result.overview,
                    from: result.manager,
                    isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
                    apply: { [weak self] value in self?.cacheOverview = value }
                )
                if self.cachePreferences != prefs {
                    self.enqueueCacheReconfigure(self.cachePreferences)
                }
            }
        )
    }

    /// Register the bounded app-private stores with the
    /// cache manager (Android ViewerHost contributor
    /// list, s1495): replace-by-id, held for future
    /// per-account managers, applied to the live one.
    func registerExternalStorageContributors(
        _ contributors: [ExternalStorageContributor]
    ) {
        for contributor in contributors {
            pendingExternalContributors.removeAll {
                $0.id == contributor.id
            }
            pendingExternalContributors.append(contributor)
            cacheManager?.registerExternalContributor(contributor)
        }
    }

    /// Contributor ids held for the next manager, in
    /// registration order (readback for tests/host).
    var registeredExternalContributorIds: [String] {
        pendingExternalContributors.map(\.id)
    }

    func refreshCacheOverview() {
        cacheOverviewCoordinator.refresh(
            manager: cacheManager,
            isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
            apply: { [weak self] value in self?.cacheOverview = value }
        )
    }

    func updateCachePreferences(_ preferences: CachePreferences) {
        let clamped = preferences.clamped()
        cachePreferences = clamped
        if let account = cacheAccount {
            clamped.save(gridKey: account.gridKey, name: account.name)
        }
        guard cacheManager != nil else { return }
        enqueueCacheReconfigure(clamped)
    }

    private func enqueueCacheReconfigure(_ clamped: CachePreferences) {
        guard let manager = cacheManager else { return }
        let controller = streamingCacheController
        let expectedGeneration = cacheSessionGeneration
        let totalBytes = clamped.isEnabled
            ? Int64(clamped.totalLimitMb) * AssetCacheManager.bytesPerMib
            : 0
        let bucketEnabled = Dictionary(
            uniqueKeysWithValues: CacheBucket.allCases.map { ($0, clamped.isBucketEnabled($0)) }
        )
        let streamingEnabled = clamped.isEnabled && clamped.isBucketEnabled(.streaming)
        let downloadsEnabled = clamped.isEnabled && clamped.isBucketEnabled(.downloads)
        let hook = onCacheOperationExecuted

        cacheOperationsCoordinator.enqueue(
            coalesceKey: "reconfigure",
            operation: {
                hook?("reconfigure", Thread.isMainThread)
                manager.applyPreferences(totalLimitBytes: totalBytes, bucketEnabled: bucketEnabled)
                controller?.reconfigure(
                    newRootDir: manager.rootDirectory(),
                    newStreamingLimitBytes: manager.bucketLimitBytes(.streaming),
                    newDownloadsLimitBytes: manager.bucketLimitBytes(.downloads),
                    newStreamingEnabled: streamingEnabled,
                    newDownloadsEnabled: downloadsEnabled
                )
                return manager.overview()
            },
            onComplete: { [weak self] overview in
                guard let self, self.cacheSessionGeneration == expectedGeneration else { return }
                self.cacheOverviewCoordinator.publishPrecomputed(
                    overview,
                    from: manager,
                    isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
                    apply: { [weak self] value in self?.cacheOverview = value }
                )
            }
        )
    }

    func setCacheTotalLimitMb(_ limitMb: Int) {
        var prefs = cachePreferences
        prefs.totalLimitMb = limitMb
        updateCachePreferences(prefs)
    }

    func setCacheEnabled(_ enabled: Bool) {
        var prefs = cachePreferences
        prefs.isEnabled = enabled
        updateCachePreferences(prefs)
    }

    func isCacheBucketEnabled(_ bucket: CacheBucket) -> Bool {
        cachePreferences.isBucketEnabled(bucket)
    }

    func setCacheBucketEnabled(_ bucket: CacheBucket, enabled: Bool) {
        var prefs = cachePreferences
        prefs.bucketEnabled[bucket.dirName] = enabled
        updateCachePreferences(prefs)
    }

    func clearCacheBucket(_ bucket: CacheBucket) {
        guard let manager = cacheManager else { return }
        cacheOperationStatus = .clearingBucket(bucket.label)
        let expectedGeneration = cacheSessionGeneration
        let hook = onCacheOperationExecuted
        cacheOperationsCoordinator.enqueue(
            operation: {
                hook?("clearBucket", Thread.isMainThread)
                manager.clearBucket(bucket)
                return manager.overview()
            },
            onComplete: { [weak self] overview in
                if self?.cacheSessionGeneration != expectedGeneration {
                    self?.cacheOperationStatus = nil
                    return
                }
                guard let self else { return }
                self.cacheOperationStatus = .clearedBucket(bucket.label)
                self.cacheOverviewCoordinator.publishPrecomputed(
                    overview,
                    from: manager,
                    isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
                    apply: { [weak self] value in self?.cacheOverview = value }
                )
            }
        )
    }

    func clearAllCaches() {
        guard let manager = cacheManager else { return }
        cacheOperationStatus = .clearingAll
        let expectedGeneration = cacheSessionGeneration
        let hook = onCacheOperationExecuted
        cacheOperationsCoordinator.enqueue(
            operation: {
                hook?("clearAll", Thread.isMainThread)
                manager.clearAll()
                return manager.overview()
            },
            onComplete: { [weak self] overview in
                if self?.cacheSessionGeneration != expectedGeneration {
                    self?.cacheOperationStatus = nil
                    return
                }
                guard let self else { return }
                self.cacheOperationStatus = .clearedAll
                self.cacheOverviewCoordinator.publishPrecomputed(
                    overview,
                    from: manager,
                    isCurrentManager: { [weak self] candidate in self?.cacheManager === candidate },
                    apply: { [weak self] value in self?.cacheOverview = value }
                )
            }
        )
    }

    // MARK: - Appearance (Layout Packs + Theme)

    func loadAppearance() {
        guard let account = appearanceAccount else { return }
        if let pending = pendingPreLoginAppearance {
            pendingPreLoginAppearance = nil
            AppearanceStore.save(
                AppearanceValue.serialize(pending),
                gridKey: account.gridKey, name: account.name
            )
            applyAppearance(
                layoutKey: pending.layoutKey,
                paletteKey: pending.paletteKey,
                glassEffectsEnabled: pending.glassEffectsEnabled,
                persistedCustomTheme: CustomThemeCodec.parsePersistedOrNull(
                    pending.customThemeJson,
                    localizedDefaultName: localizedThemeDefaultName
                ),
                previewCustomTheme: nil
            )
            return
        }
        let parsed = AppearanceValue.parse(
            AppearanceStore.load(gridKey: account.gridKey, name: account.name)
        )
        applyAppearance(
            layoutKey: parsed.layoutKey,
            paletteKey: parsed.paletteKey,
            glassEffectsEnabled: parsed.glassEffectsEnabled,
            persistedCustomTheme: CustomThemeCodec.parsePersistedOrNull(
                parsed.customThemeJson,
                localizedDefaultName: localizedThemeDefaultName
            ),
            previewCustomTheme: nil
        )
    }

    func setLayout(_ key: String) {
        applyAppearance(
            layoutKey: LayoutPacks.byKey(key).key,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: persistedCustomTheme,
            previewCustomTheme: previewCustomTheme
        )
        saveAppearance()
    }

    func setPalette(_ key: String) {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: Palettes.byKey(key).key,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: nil,
            previewCustomTheme: nil
        )
        saveAppearance()
    }

    /// Updates the in-memory custom theme immediately for live preview across the app
    /// without mutating persisted custom theme state.
    func setCustomThemePreview(_ theme: CustomTheme?) {
        let preview = theme.map { raw in
            CustomTheme(
                version: CustomThemeCodec.schemaVersion,
                active: true,
                name: String(raw.name.prefix(CustomThemeCodec.maxThemeNameLength)),
                colors: raw.colors
            )
        }
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: persistedCustomTheme,
            previewCustomTheme: preview
        )
    }

    /// Clears any active transient custom theme preview, reverting to `persistedCustomTheme`.
    func clearCustomThemePreview() {
        guard previewCustomTheme != nil else { return }
        setCustomThemePreview(nil)
    }

    /// Localized blank-name fallback for custom themes, resolved in
    /// the in-app locale (Android ea79fa70 placeholder contract).
    private var localizedThemeDefaultName: String {
        L10n.Shell.Appearance.themeNamePlaceholder
            .localized(in: appLocale)
    }

    /// Persists `theme` to per-account storage under `custom_theme_v1` and activates it immediately.
    func saveCustomTheme(_ theme: CustomTheme) {
        let normalized = CustomTheme(
            version: CustomThemeCodec.schemaVersion,
            active: true,
            name: CustomThemeCodec.normalizeThemeName(
                theme.name,
                localizedDefaultName: localizedThemeDefaultName
            ),
            colors: theme.colors
        )
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: normalized,
            previewCustomTheme: nil
        )
        saveAppearance()
    }

    /// Validates and imports a version 1 custom theme JSON string.
    /// Fails closed on invalid/oversized/unsupported payloads, leaving the active theme intact.
    @discardableResult
    func importCustomThemeJson(_ json: String) -> ThemeValidationResult {
        let validation = CustomThemeCodec.validateThemeJson(
            json, localizedDefaultName: localizedThemeDefaultName
        )
        if validation.valid, let imported = validation.theme {
            saveCustomTheme(imported)
        }
        return validation
    }

    /// Clears any active custom theme override and restores the selected base palette.
    func resetCustomTheme() {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: nil,
            previewCustomTheme: nil
        )
        saveAppearance()
    }

    func setGlassEffectsEnabled(_ enabled: Bool) {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: enabled,
            persistedCustomTheme: persistedCustomTheme,
            previewCustomTheme: previewCustomTheme
        )
        saveAppearance()
    }

    func setSystemHighContrast(_ enabled: Bool) {
        guard systemHighContrast != enabled else { return }
        systemHighContrast = enabled
        refreshAppearanceTheme()
    }

    func setSystemReduceTransparency(_ enabled: Bool) {
        guard systemReduceTransparency != enabled else { return }
        systemReduceTransparency = enabled
        refreshAppearanceTheme()
    }

    private func refreshAppearanceTheme() {
        applyAppearance(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            persistedCustomTheme: persistedCustomTheme,
            previewCustomTheme: previewCustomTheme
        )
    }

    private func applyAppearance(
        layoutKey: String,
        paletteKey: String,
        glassEffectsEnabled: Bool,
        persistedCustomTheme: CustomTheme?,
        previewCustomTheme: CustomTheme? = nil
    ) {
        if appearanceLayoutKey != layoutKey {
            appearanceLayoutKey = layoutKey
        }
        if appearancePaletteKey != paletteKey {
            appearancePaletteKey = paletteKey
        }
        if self.glassEffectsEnabled != glassEffectsEnabled {
            self.glassEffectsEnabled = glassEffectsEnabled
        }
        if self.persistedCustomTheme != persistedCustomTheme {
            self.persistedCustomTheme = persistedCustomTheme
        }
        if self.previewCustomTheme != previewCustomTheme {
            self.previewCustomTheme = previewCustomTheme
        }
        let nextTheme = themeCache.resolve(
            paletteKey: appearancePaletteKey,
            layoutKey: appearanceLayoutKey,
            glassEffectsEnabled: effectiveGlassEffectsEnabled,
            highContrast: effectiveHighContrast,
            customTheme: customTheme
        )
        if appearanceTheme != nextTheme {
            appearanceTheme = nextTheme
        }
    }

    // MARK: - Filament Light & Water Fog Sync (E-3 / E-4)

    /// Feed one scene light into the registry `syncFilamentLights`
    /// resolves from (the `SessionBridge.updateLight` feed point;
    /// rotation carried from the base `worldTransform`).
    func updateLight(
        localId: Int64,
        position: [Double],
        params: LightParams,
        image: LightImageParams? = nil,
        scale: [Double]? = nil,
        rotation: CameraQuat = .identity,
        isMoving: Bool = false,
        isSelected: Bool = false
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

    /// Drop every registered light and the synced-light state
    /// derived from them (logout reset does the same, plus water).
    func clearLights() {
        lightRegistry.removeAll()
        filamentLightSync.reset()
        residentProjectorTextureWidths.removeAll()
        filamentLightCount = 0
        spotShadowWinners = []
        projectorMaterialBinding = .unbound
    }

    /// Replace the region water fog/height settings the next
    /// `syncFilamentLights` binds (water fog/glint/underwater).
    func updateWaterSettings(_ settings: WaterFogSettings) {
        if waterFogSettings != settings {
            waterFogSettings = settings
            waterFogRevision &+= 1
        }
    }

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
        for spec in specs {
            guard let tex = spec.projectionTexture else { continue }
            if let width = projectionTextureWidthProvider?(tex) {
                residentProjectorTextureWidths[tex] = width
                textureStore.markUsed(id: tex)
            } else {
                residentProjectorTextureWidths.removeValue(forKey: tex)
            }
        }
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
        if spotShadowWinners != shadowWinners {
            spotShadowWinners = shadowWinners
        }
        return actions
    }

    private func saveAppearance() {
        let customJson = persistedCustomTheme.map {
            CustomThemeCodec.toJsonString(
                $0, pretty: false,
                localizedDefaultName: localizedThemeDefaultName
            )
        }
        let value = AppearanceValue(
            layoutKey: appearanceLayoutKey,
            paletteKey: appearancePaletteKey,
            glassEffectsEnabled: glassEffectsEnabled,
            customThemeJson: customJson
        )
        if let account = appearanceAccount {
            AppearanceStore.save(AppearanceValue.serialize(value), gridKey: account.gridKey, name: account.name)
        } else if let remembered = onRememberedAccount?() {
            AppearanceStore.save(AppearanceValue.serialize(value), gridKey: remembered.gridKey, name: remembered.name)
        } else {
            pendingPreLoginAppearance = value
        }
    }

    // MARK: - Quick-Prefs & World Input / Movement

    private static func legacyHoldToggleMigrationKey(gridKey: String, name: String) -> String {
        let safeGrid = AccessibilityRemapStore.sanitize(gridKey)
        let safeName = AccessibilityRemapStore.sanitize(name)
        return "linkpoint.worldInput.migratedLegacyHoldToggle.\(safeGrid)_\(safeName)"
    }

    func loadWorldInputSettings() {
        guard let account = worldInputAccount else { return }
        #if !SWIFT_PACKAGE
            var resolved = WorldInputSettingsStore.load(
                gridKey: account.gridKey, name: account.name
            ) ?? .default
            let migrationKey = Self.legacyHoldToggleMigrationKey(
                gridKey: account.gridKey, name: account.name
            )
            if !UserDefaults.standard.bool(forKey: migrationKey) {
                let legacyTable = AccessibilityRemapStore.load(
                    gridKey: account.gridKey, name: account.name
                )
                let migrated = resolved.mergingLegacyHoldToggle(legacyTable)
                if migrated != resolved {
                    resolved = migrated
                    _ = WorldInputSettingsStore.save(
                        resolved, gridKey: account.gridKey, name: account.name
                    )
                }
                UserDefaults.standard.set(true, forKey: migrationKey)
            }
            worldInputController.updateConfig(resolved)
        #else
            _ = account
            worldInputController.updateConfig(.default)
        #endif
    }

    @discardableResult
    func applyWorldInputConfig(_ next: WorldInputConfig) -> Bool {
        #if !SWIFT_PACKAGE
            if let account = worldInputAccount {
                guard WorldInputSettingsStore.save(
                    next, gridKey: account.gridKey, name: account.name
                ) else {
                    return false
                }
            }
        #endif
        worldInputController.updateConfig(next)
        return true
    }

    func setQuickPrefsAlwaysRun(_ enabled: Bool) {
        switch RlvaRunSitLockPolicy.setAlwaysRunDecision(
            enabled: enabled,
            restrictions: rlvaRunSitRestrictions
        ) {
        case .allow:
            rlvaRunSitNotice = nil
            quickPrefsAlwaysRun = enabled
            onSetCoreAlwaysRun?(enabled)
        case .rejectLocked(let notice):
            rlvaRunSitNotice = notice
            quickPrefsAlwaysRun = false
        }
    }

    @discardableResult
    func applyRlvaRunSitRestrictions(
        _ restrictions: RlvaRunSitLockPolicy.Restrictions,
        connected: Bool,
        sceneActive: Bool
    ) -> RlvaRunSitLockPolicy.RestrictionTransition {
        rlvaRunSitRestrictions = restrictions
        if restrictions.canAlwaysRun {
            rlvaRunSitNotice = nil
        }
        let currentState = RlvaRunSitLockPolicy.RunState(
            alwaysRunPreference: quickPrefsAlwaysRun,
            transientRunActive: movementLocomotion.isRunning && !quickPrefsAlwaysRun,
            fastControls: movementLocomotion.isRunning ? [.fastAt] : [],
            isRunning: movementLocomotion.isRunning || quickPrefsAlwaysRun
        )
        let transition = RlvaRunSitLockPolicy.applyRestrictions(
            restrictions,
            to: currentState,
            connected: connected,
            sceneActive: sceneActive
        )
        quickPrefsAlwaysRun = transition.state.alwaysRunPreference
        if !transition.state.isRunning {
            movementLocomotion.isRunning = false
        }
        if let sync = transition.setAlwaysRunToSync, !transition.deferredUntilSceneActive {
            onSetCoreAlwaysRun?(sync)
        }
        return transition
    }

    func updateRlvaCameraDistanceLimits(minMeters: Float?, maxMeters: Float?) {
        rlvaCameraMinDistanceMeters = minMeters
        rlvaCameraMaxDistanceMeters = maxMeters
    }

    func updateRlvaVisionSphereState(_ state: RlvaVisionSphereState) {
        rlvaVisionSphereState = state
    }

    func setQuickPrefsHoverHeight(_ height: Float, syncImmediately: Bool) {
        let capUrl = sessionCapabilities[HoverHeightSyncPolicy.agentPreferencesCapName]
        guard let applied = hoverSyncCoordinator.setHover(
            height,
            syncImmediately: syncImmediately,
            connected: hasActiveSession,
            capURL: capUrl,
            connectedProvider: { [weak self] in
                self?.hasActiveSession ?? false
            },
            capURLProvider: { [weak self] in
                self?.sessionCapabilities[HoverHeightSyncPolicy.agentPreferencesCapName]
            }
        ) else {
            return
        }
        quickPrefsHoverHeight = applied
        onSetCoreHoverHeight?(quickPrefsHoverHeight)
    }

    /// Cancels any pending hover debounce or in-flight `AgentPreferences`
    /// POST on disconnect or app backgrounding while preserving the local
    /// hover value for reconnect.
    func handleHoverSyncDisconnectOrBackground() {
        hoverSyncCoordinator.disconnectOrBackground()
    }

    func setQuickPrefsFlying(_ flying: Bool) {
        quickPrefsIsFlying = flying
    }

    func applyQuickSkyPreset(_ preset: QuickSkyPreset) {
        clearEepLocalPreview()
        quickPrefsSkyPreset = preset
    }

    /// Resolved cross-platform EEP sky state obeying deterministic precedence:
    /// active `eepLocalPreview` > non-`.region` `quickPrefsSkyPreset` > region baseline.
    var resolvedEepSkyState: ResolvedEepSkyState {
        EepSkyResolver.resolve(
            skyPreset: quickPrefsSkyPreset,
            eepPreview: eepLocalPreview,
            waterSettings: waterFogSettings
        )
    }

    /// Resolved `WorldSkyConfig` in Second Life Z-up coordinates for Filament
    /// and Metal renderers.
    var resolvedWorldSkyConfig: WorldSkyConfig {
        resolvedEepSkyState.worldSkyConfig
    }

    func applyBaseCapabilities(_ capabilities: LinkpointBaseCapabilities) {
        baseCapabilities = capabilities
    }

    /// Dispatches a live `ExtEnvironment` write for the current parcel or region.
    func applyEepToGrid(
        scope: EepGridApplyScope,
        parcelLocalId: Int?,
        draft: EepDraftState
    ) async -> Result<EepEnvironmentSnapshot, Error> {
        guard hasActiveSession else {
            return .failure(EepGridWriteError.notConnected)
        }
        guard baseCapabilities.eepGridApply, let handler = onApplyEepToGrid else {
            return .failure(EepGridWriteError.unsupportedOnBuild(scope))
        }
        if scope == .parcel && parcelLocalId == nil {
            return .failure(EepGridWriteError.missingParcel)
        }
        return await handler(scope, parcelLocalId, draft)
    }

    /// Uploads the current EEP draft as a Second Life `.settings` inventory asset.
    func saveEepInventoryAsset(from draft: EepDraftState) async -> Result<UUID, Error> {
        guard hasActiveSession else {
            return .failure(EepGridWriteError.notConnected)
        }
        guard baseCapabilities.eepAssetUpload, let handler = onSaveEepInventoryAsset else {
            return .failure(EepGridWriteError.assetUploadUnavailable)
        }
        return await handler(draft)
    }

    /// Updates local avatar poser state and forwards quaternion overrides to
    /// `avatarPoseCoordinator.selfPoserOverrides` only on change (`G-454-2`).
    @discardableResult
    func updateAvatarPoserState(_ next: AvatarPoserState) -> Bool {
        guard PoseRiggedUnifyPolicy.shouldForwardPoserState(old: avatarPoserState, new: next) else {
            return false
        }
        avatarPoserState = next
        let overrides = next.toQuaternionMap()
        avatarPoseCoordinator.selfPoserOverrides = overrides
        onSelfPoserOverridesChanged?(overrides)
        return true
    }

    /// Toggles a local-only animation preview on the self avatar via `avatarPoseCoordinator`
    /// without sending any `AgentAnimation` packet to the simulator.
    @discardableResult
    func toggleLocalPreviewAnimation(_ animationId: UUID) -> Bool {
        let started = avatarPoseCoordinator.toggleLocalPreviewAnimation(animationId)
        activeLocalPreviewAnimationId = avatarPoseCoordinator.selfLocalPreviewAnimationId
        return started
    }

    /// c915: pose preview this store last applied to
    /// the renderer, so pose teardown only clears its
    /// own preview (Animation Explorer ownership).
    @ObservationIgnored private var poseStandPreviewAppliedId: UUID?

    /// Syncs the s1761 Pose Stand offline preview into
    /// the local-only renderer preview surface. Nil
    /// (connected / stopped / detached) clears only
    /// when the renderer still shows the pose preview.
    func syncPoseStandPreviewAnimation(_ next: UUID?) {
        switch PoseStandPreviewRendererPolicy915.action(
            previousApplied: poseStandPreviewAppliedId,
            next: next,
            currentRenderer: activeLocalPreviewAnimationId
        ) {
        case .none:
            break
        case .set(let id):
            avatarPoseCoordinator.setLocalPreviewAnimation(id)
            activeLocalPreviewAnimationId =
                avatarPoseCoordinator.selfLocalPreviewAnimationId
        case .clear:
            avatarPoseCoordinator.setLocalPreviewAnimation(nil)
            activeLocalPreviewAnimationId =
                avatarPoseCoordinator.selfLocalPreviewAnimationId
        }
        poseStandPreviewAppliedId = next
    }

    /// Clears any active local-only animation preview on the self avatar.
    func clearLocalPreviewAnimation() {
        avatarPoseCoordinator.clearLocalPreviewAnimation()
        activeLocalPreviewAnimationId = nil
        poseStandPreviewAppliedId = nil
    }

    /// Resets local self-avatar poser overrides and `AvatarPoseCoordinator` joint
    /// overrides, marking the skeleton dirty and bumping `selfSkeletonResetToken`
    /// so active 3D viewports force a local skeleton re-skin.
    @discardableResult
    func resetSelfSkeleton(localId: Int64? = nil) -> [Int64] {
        avatarPoserState = AvatarPoserState()
        clearLocalPreviewAnimation()
        let dirtied = avatarPoseCoordinator.resetSkeleton(for: localId)
        onSelfPoserOverridesChanged?([:])
        selfSkeletonResetToken &+= 1
        return dirtied
    }

    func applyEepLocalPreview(_ payload: EepLocalPreviewPayload) {
        if preEepPreviewWaterFogSettings == nil {
            preEepPreviewWaterFogSettings = waterFogSettings
        }
        eepLocalPreview = payload
        let water = payload.water
        let nextWater = WaterFogSettings(
            fogColor: [Double(water.fogR), Double(water.fogG), Double(water.fogB)],
            fogDensity: Double(water.waterFogDensity),
            fogMod: Double(water.underwaterFogMod),
            waterHeight: waterFogSettings.waterHeight,
            blurMultiplier: Double(water.blurMultiplier)
        )
        if waterFogSettings != nextWater {
            waterFogSettings = nextWater
            waterFogRevision &+= 1
        }
    }

    /// Updates local-only sun azimuth and/or elevation via `applyEepLocalPreview`,
    /// seeding from the active `EepSkyResolver` state when no local EEP preview is
    /// active yet so scrubbing never mutates region or parcel EEP settings.
    func updateLocalSunPreview(
        azimuthDegrees: Float? = nil,
        elevationDegrees: Float? = nil
    ) {
        if var existing = eepLocalPreview {
            if let azimuthDegrees {
                existing.sky.sunAzimuth = EepRanges.clamp(azimuthDegrees, to: EepRanges.sunAzimuth)
            }
            if let elevationDegrees {
                existing.sky.sunElevation = EepRanges.clamp(elevationDegrees, to: EepRanges.sunElevation)
            }
            existing.sky = existing.sky.clamped()
            applyEepLocalPreview(existing)
            return
        }

        let resolved = resolvedEepSkyState
        let ambientDenomR = max(0.72 + resolved.horizonColor.x * 0.28, 0.01)
        let ambientDenomG = max(0.72 + resolved.horizonColor.y * 0.28, 0.01)
        let ambientDenomB = max(0.72 + resolved.horizonColor.z * 0.28, 0.01)
        let estimatedAmbient = (
            (resolved.ambientColor.x / ambientDenomR)
                + (resolved.ambientColor.y / ambientDenomG)
                + (resolved.ambientColor.z / ambientDenomB)
        ) / 3.0

        var seededSky = EepSkyParameters.default
        seededSky.sunAzimuth = EepRanges.clamp(
            azimuthDegrees ?? resolved.sunAzimuthDegrees,
            to: EepRanges.sunAzimuth
        )
        seededSky.sunElevation = EepRanges.clamp(
            elevationDegrees ?? resolved.sunElevationDegrees,
            to: EepRanges.sunElevation
        )
        seededSky.sunlightR = resolved.sunColor.x
        seededSky.sunlightG = resolved.sunColor.y
        seededSky.sunlightB = resolved.sunColor.z
        seededSky.ambientLevel = estimatedAmbient
        seededSky.blueHorizonR = resolved.horizonColor.x
        seededSky.blueHorizonG = resolved.horizonColor.y
        seededSky.blueHorizonB = resolved.horizonColor.z
        seededSky.hazeHorizon = resolved.hazeHorizon
        seededSky.starBrightness = resolved.starBrightness

        var seededWater = EepWaterParameters.default
        if waterFogSettings.fogColor.indices.contains(0) {
            seededWater.fogR = Float(waterFogSettings.fogColor[0])
        }
        if waterFogSettings.fogColor.indices.contains(1) {
            seededWater.fogG = Float(waterFogSettings.fogColor[1])
        }
        if waterFogSettings.fogColor.indices.contains(2) {
            seededWater.fogB = Float(waterFogSettings.fogColor[2])
        }
        seededWater.waterFogDensity = Float(waterFogSettings.fogDensity)
        seededWater.underwaterFogMod = Float(waterFogSettings.fogMod)
        seededWater.blurMultiplier = Float(waterFogSettings.blurMultiplier)

        let payload = EepLocalPreviewPayload(
            sky: seededSky.clamped(),
            water: seededWater.clamped(),
            useFourPhaseCycle: false,
            dayLengthSeconds: EepRanges.defaultDayLengthSeconds,
            timeOfDayFraction: 0.5,
            assetName: "Photo Tools Sun"
        )
        applyEepLocalPreview(payload)
    }

    func clearEepLocalPreview() {
        eepLocalPreview = nil
        if let saved = preEepPreviewWaterFogSettings {
            if waterFogSettings != saved {
                waterFogSettings = saved
                waterFogRevision &+= 1
            }
            preEepPreviewWaterFogSettings = nil
        }
    }

    /// Saves the clamped EEP draft as a per-account local preset JSON record
    /// and updates `eepPresets` only when the atomic write succeeds.
    @discardableResult
    func saveEepPreset(from draft: EepDraftState) throws -> EepPresetRecord {
        guard let account = eepPresetsAccount else {
            throw EepPresetStoreError.noActiveAccount
        }
        let candidate = EepPresetRecord.fromDraft(draft)
        let updated = try eepPresetStore.upsert(
            candidate,
            existing: eepPresets,
            gridKey: account.gridKey,
            name: account.name
        )
        eepPresets = updated
        return updated.first(where: {
            $0.target == candidate.target
                && $0.name.caseInsensitiveCompare(candidate.name) == .orderedSame
        }) ?? candidate
    }

    /// Applies a saved local preset to the active EEP studio session and
    /// dispatches an immediate live local preview update.
    @discardableResult
    func applyEepPreset(
        _ preset: EepPresetRecord,
        to session: inout EepEditorSessionState
    ) -> EepLocalPreviewPayload {
        let payload = session.applyPreset(preset)
        applyEepLocalPreview(payload)
        return payload
    }

    /// Deletes a saved local preset by ID from per-account storage and updates
    /// `eepPresets` only when the atomic write succeeds.
    @discardableResult
    func deleteEepPreset(id: String) throws -> EepPresetRecord {
        guard let account = eepPresetsAccount else {
            throw EepPresetStoreError.noActiveAccount
        }
        guard let existing = eepPresets.first(where: { $0.id == id }) else {
            throw EepPresetStoreError.presetNotFound
        }
        let updated = try eepPresetStore.delete(
            id: id,
            existing: eepPresets,
            gridKey: account.gridKey,
            name: account.name
        )
        eepPresets = updated
        return existing
    }

    @discardableResult
    func applyQuickCameraPreset(_ preset: QuickCameraPreset) -> Bool {
        quickPrefsCameraPreset = preset
        return onApplyQuickCameraPreset?(preset) ?? false
    }

    func setQuickPrefsMaxAvatarComplexity(_ arc: Int) {
        let clamped = min(max(arc, QuickPrefsMath.complexityMin), QuickPrefsMath.complexityMax)
        quickPrefsMaxAvatarComplexity = clamped
        avatarPoseCoordinator.maxAvatarComplexity = clamped
        UserDefaults.standard.set(clamped, forKey: "max_avatar_complexity")
    }

    // MARK: - Per-Avatar Render Exceptions

    func avatarRenderSetting(for avatarId: UUID?) -> AvatarRenderSetting {
        avatarRenderExceptionStore.setting(for: avatarId)
    }

    @discardableResult
    func setAvatarRenderSetting(
        _ setting: AvatarRenderSetting,
        for avatarId: UUID,
        name: String,
        selfAvatarId: UUID? = nil,
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> Bool {
        let effectiveSelfId = selfAvatarId ?? avatarRenderExceptionsSelfId
        let accepted = avatarRenderExceptionStore.setSetting(
            setting,
            for: avatarId,
            name: name,
            timestampMs: timestampMs,
            selfAvatarId: effectiveSelfId
        )
        guard accepted else { return false }
        persistAndSyncAvatarRenderExceptions()
        return true
    }

    @discardableResult
    func removeAvatarRenderException(_ avatarId: UUID) -> Bool {
        let removed = avatarRenderExceptionStore.remove(avatarId)
        guard removed else { return false }
        persistAndSyncAvatarRenderExceptions()
        return true
    }

    @discardableResult
    func clearAvatarRenderExceptions() -> Bool {
        let cleared = avatarRenderExceptionStore.clearAll()
        guard cleared else { return false }
        persistAndSyncAvatarRenderExceptions()
        return true
    }

    private func loadAvatarRenderExceptions(
        gridKey: String,
        name: String,
        selfAvatarId: UUID?
    ) {
        let key = AvatarRenderExceptionPolicy.persistenceKey(gridKey: gridKey, name: name)
        let raw = avatarRenderExceptionsDefaults.string(forKey: key)
        let decoded = AvatarRenderExceptionPolicy.decode(raw)
        avatarRenderExceptionStore.load(decoded, selfAvatarId: selfAvatarId)
        syncAvatarRenderExceptionsState()
    }

    private func persistAndSyncAvatarRenderExceptions() {
        syncAvatarRenderExceptionsState()
        guard let account = avatarRenderExceptionsAccount else { return }
        let key = AvatarRenderExceptionPolicy.persistenceKey(
            gridKey: account.gridKey,
            name: account.name
        )
        let entries = avatarRenderExceptionStore.snapshot.entries
        if entries.isEmpty {
            avatarRenderExceptionsDefaults.removeObject(forKey: key)
        } else {
            let encoded = AvatarRenderExceptionPolicy.encode(entries)
            avatarRenderExceptionsDefaults.set(encoded, forKey: key)
        }
    }

    private func syncAvatarRenderExceptionsState() {
        let snapshot = avatarRenderExceptionStore.snapshot
        avatarRenderExceptionSnapshot = snapshot
        avatarRenderOverrides = snapshot.overrides
        avatarPoseCoordinator.avatarRenderOverrides = snapshot.overrides
    }

    func setQuickPrefsBatterySaver(_ enabled: Bool) {
        var prefs = graphicsRenderPreferences
        prefs.batterySaverEnabled = enabled
        updateGraphicsRenderPreferences(prefs)
    }

    // MARK: - MovementDispatchFeed & MovementSessionSink

    var movementAxes: WorldInputAxes { worldInputController.axes }

    var movementJoystick: MovementJoystickSample {
        MovementJoystickSample(
            forwardDir: movementJoystickState.forwardDir,
            strafeDir: movementJoystickState.strafeDir,
            turnRate: movementJoystickState.turnRate,
            runDetent: RlvaRunSitLockPolicy.joystickRunDetent(
                stickActive: movementJoystickState.active,
                runDetent: movementJoystickState.runDetent,
                restrictions: rlvaRunSitRestrictions
            ),
            active: movementJoystickState.active
        )
    }

    var movementPressedButtons: MovementPressedButtons { movementPressedButtonsState }
    var movementIsFlying: Bool { quickPrefsIsFlying }
    var movementIsMouselook: Bool { false }
    var movementYaw: Float { movementBodyYaw }
    var movementAutoPilotIsIdle: Bool { (autoPilotStateProvider?() ?? .idle) == .idle }
    var movementBatterySaverEnabled: Bool { graphicsRenderPreferences.batterySaverEnabled }
    var movementRlvaRunSitRestrictions: RlvaRunSitLockPolicy.Restrictions { rlvaRunSitRestrictions }
    var movementAlwaysRunPreference: Bool { quickPrefsAlwaysRun }

    /// Camera-orbit callback wired by the active `WorldViewportHostView`
    /// so D-pad and hardware-key turn pulses orbit the camera rig.
    @ObservationIgnored var onMovementOrbitYaw: ((Float) -> Void)?

    /// Camera-focus callback wired by the active `WorldViewportHostView`
    /// so Radar Look At and Area Search Focus center the 3D viewport camera
    /// on a target world-space coordinate.
    @ObservationIgnored var onFocusWorldPoint: ((SIMD3<Float>) -> Void)?

    /// Whether the active 3D viewport host is mounted and ready to launch
    /// EEP Environment Studio and frozen-frame Snapshot Preview.
    private(set) var viewportPhotoToolsAvailable: Bool = false

    /// Viewport photo-tool callbacks wired by the active `WorldViewportHostView`
    /// so `DockedPhotoToolsPanelHost` can open `EepEditorDrawerView` and trigger
    /// frozen-frame capture into `SnapshotPreviewSheetView`.
    @ObservationIgnored var onOpenEepEnvironmentStudio: (() -> Void)?
    @ObservationIgnored var onCaptureViewportSnapshot: (() -> Void)?
    @ObservationIgnored var onOpenVisualLens: (() -> Void)?

    func bindViewportPhotoToolActions(
        onOpenEepStudio: @escaping () -> Void,
        onCaptureSnapshot: @escaping () -> Void,
        onOpenVisualLens: (() -> Void)? = nil
    ) {
        onOpenEepEnvironmentStudio = onOpenEepStudio
        onCaptureViewportSnapshot = onCaptureSnapshot
        self.onOpenVisualLens = onOpenVisualLens
        viewportPhotoToolsAvailable = true
    }

    func clearViewportPhotoToolActions() {
        onOpenEepEnvironmentStudio = nil
        onCaptureViewportSnapshot = nil
        onOpenVisualLens = nil
        viewportPhotoToolsAvailable = false
    }

    @discardableResult
    func requestOpenEepEnvironmentStudio() -> Bool {
        guard let handler = onOpenEepEnvironmentStudio else { return false }
        handler()
        return true
    }

    @discardableResult
    func requestCaptureViewportSnapshot() -> Bool {
        guard let handler = onCaptureViewportSnapshot else { return false }
        handler()
        return true
    }

    @discardableResult
    func requestOpenVisualLens() -> Bool {
        guard let handler = onOpenVisualLens else { return false }
        handler()
        return true
    }

    func movementOrbitByYaw(_ radians: Float) {
        onMovementOrbitYaw?(radians)
    }

    /// Focuses the active 3D viewport camera on a world-space coordinate if a viewport is attached.
    @discardableResult
    func focusCameraOnWorldPoint(x: Double, y: Double, z: Double) -> Bool {
        guard x.isFinite, y.isFinite, z.isFinite else { return false }
        guard let handler = onFocusWorldPoint else { return false }
        handler(SIMD3<Float>(Float(x), Float(y), Float(z)))
        return true
    }

    /// Update `movementBodyYaw` when the camera rig turns the avatar heading
    /// in lockstep (`CameraRigMode.follow` or `.mouselook`).
    func noteCameraCoupledAvatarYaw(_ yaw: Float) {
        movementBodyYaw = CameraRigCouplingPolicy.wrapAngle(yaw)
        onVerifiedHeadingYaw?(movementBodyYaw)
    }

    /// Hook notified on manual non-zero movement so NavigationCoordinator
    /// cancels any active Auto-Pilot session immediately.
    @ObservationIgnored var onManualMovement: ((Int, Int, Int, Int) -> Void)?
    /// Hook notified when movement supplies a verified body heading yaw.
    @ObservationIgnored var onVerifiedHeadingYaw: ((Float) -> Void)?
    /// Hook dispatching resolved movement inputs into `linkpoint_base.ViewerSession.setMovement`.
    /// Returns `true` when an active connected session accepted the dispatch.
    @ObservationIgnored var onDispatchCoreMovement: ((MovementControlState) -> Bool)?
    /// Hook synchronizing the persistent Always Run toggle into `linkpoint_base.ViewerSession`.
    @ObservationIgnored var onSetCoreAlwaysRun: ((Bool) -> Void)?
    /// Hook invoked from `WorldViewportHostView` object pick card to temporarily or permanently derender an object/avatar.
    @ObservationIgnored var onDerenderObject: ((Int64, String, Bool, Bool) -> Bool)?
    /// Hook forwarding resolved movement control state to `ViewerSession.setMovement`.
    /// Returns `true` when dispatched to an active grid session.
    @ObservationIgnored var onSetCoreMovement: ((MovementControlState) -> Bool)?
    /// Hook invoked when `setMovement(_:)` dispatches a movement state while
    /// a live session is active. Injected by `SessionBridge` so `LinkpointCore`
    /// stays free of `linkpoint_base` imports.
    @ObservationIgnored var onDispatchMovement: ((MovementControlState) -> Void)?

    func handleMovementDisconnect() {
        hasActiveSession = false
        resetMovementWireState()
    }

    func setMovement(_ state: MovementControlState) {
        let activeAutoPilot = autoPilotStateProvider?() ?? .idle
        let currentMovementAutoPilot: MovementAutoPilotState
        switch activeAutoPilot {
        case .idle:
            currentMovementAutoPilot = .idle
        case .following:
            currentMovementAutoPilot = .following
        case .walkingTo:
            currentMovementAutoPilot = .walkingTo
        }
        let previousGroundSitting = movementLocomotion.isGroundSitting
        let allowedAlwaysRun = quickPrefsAlwaysRun && rlvaRunSitRestrictions.canAlwaysRun
        let effectiveFast = RlvaRunSitLockPolicy.effectiveRun(
            alwaysRunPreference: quickPrefsAlwaysRun,
            transientFast: state.fast,
            restrictions: rlvaRunSitRestrictions
        )
        // Flight exit clears the vertical channel for
        // this dispatch (Android setFlying(false),
        // 23557ab5); horizontal input is preserved.
        var maskedState = MovementSessionApply
            .clearingVerticalOnFlightExit(
                state,
                wasFlying: movementLocomotion.isFlying
            )
        maskedState.fast = effectiveFast
        let applied = MovementSessionApply.apply(
            maskedState,
            alwaysRun: allowedAlwaysRun,
            currentAutoPilot: currentMovementAutoPilot,
            isSeated: movementLocomotion.isSeated,
            isFalling: movementLocomotion.isFalling,
            isJumping: movementLocomotion.isJumping
        )
        var locomotion = applied.locomotion
        locomotion.isGroundSitting = previousGroundSitting
        movementLocomotion = locomotion
        movementBodyYaw = applied.bodyYaw
        onVerifiedHeadingYaw?(applied.bodyYaw)
        lastDispatchedMovement = maskedState
        if !maskedState.fromAutoPilot && maskedState.hasInput {
            onManualMovement?(maskedState.forward, maskedState.strafe, maskedState.up, maskedState.turn)
        }
        if let dispatch = onDispatchCoreMovement {
            movementWireState = dispatch(maskedState) ? .ready : .pendingBaseGapB346_1
        } else if hasActiveSession {
            if let sendMovement = onSetCoreMovement, sendMovement(maskedState) {
                movementWireState = .ready
            } else if let dispatchMovement = onDispatchMovement {
                dispatchMovement(maskedState)
                movementWireState = .ready
            } else {
                movementWireState = .pendingBaseGapB346_1
            }
        } else {
            movementWireState = .pendingBaseGapB346_1
        }
    }

    func applyOwnAvatarSitStatus(isSeated: Bool, isGroundSitting: Bool) {
        movementLocomotion.isSeated = isSeated
        movementLocomotion.isGroundSitting = isGroundSitting
    }

    /// Own-avatar airborne posture from the bridge
    /// AvatarAnimation inference (Android
    /// `inferPostureState` FALLDOWN/JUMP UUIDs).
    /// Bridge caller landed s1798
    /// (`OwnAvatarAirborneInference` over active
    /// `recentSelfAnimations`); `setMovement`
    /// preserves the last values and disconnect
    /// resets them via `.neutral`.
    func applyOwnAvatarAirborneStatus(
        isFalling: Bool, isJumping: Bool
    ) {
        movementLocomotion.isFalling = isFalling
        movementLocomotion.isJumping = isJumping
    }

    func resetMovementWireState() {
        movementWireState = .pendingBaseGapB346_1
        movementLocomotion = .neutral
        lastDispatchedMovement = nil
    }

    func startMovementDispatch() {
        guard movementDispatchLoop == nil else { return }
        let loop = MovementDispatchLoop(feed: self, sink: self)
        movementDispatchLoop = loop
        worldInputController.onMovementPulse = { [weak loop] action in
            loop?.pulse(action)
        }
        loop.start()
    }

    func stopMovementDispatch() {
        movementDispatchLoop?.stop()
        movementDispatchLoop = nil
        worldInputController.onMovementPulse = nil
        worldInputController.clearHeld()
        setMovement(.zero)
    }

    func setMovementControlStyle(_ style: MovementControlStyle) {
        guard style != movementControlStyle else { return }
        movementControlStyle = style
        MovementPreferences.setControlStyle(style)
        movementJoystickState = .neutral
        worldInputController.setTouchJoystick(.neutral)
        movementJoystickResetEpoch += 1
    }

    func setMovementJoystick(_ state: TouchJoystickState) {
        movementJoystickState = state
        worldInputController.setTouchJoystick(state)
    }

    func noteMovementPadPressed(_ pressed: MovementPressedButtons) {
        movementPressedButtonsState = pressed
    }

    func movementTapStep(_ channel: MovementStepPulse.Channel, direction: Int) {
        movementDispatchLoop?.tapStep(channel, direction: direction)
    }

    // MARK: - App-Only Language & Accessibility (UIKit)

    #if !SWIFT_PACKAGE
        func updateAnimeshPreferences(_ preferences: AnimeshPreferences) {
            animeshPreferences = preferences
            if let account = animeshAccount {
                preferences.save(gridKey: account.gridKey, name: account.name)
            }
            onApplyCoreAnimeshSettings?(preferences)
        }
    #endif

    #if !SWIFT_PACKAGE
        private func migrateLanguagePreference(
            _ preference: LanguagePreferenceValue
        ) -> (value: LanguagePreferenceValue, didRewrite: Bool) {
            guard preference.language != LanguagePreferenceValue.defaultCode else {
                return (preference, false)
            }
            switch LocalePackCatalogPolicy.migrationPlan(storedTag: preference.language) {
            case .none, .preserveUnsupported:
                return (preference, false)
            case .rewrite(let canonicalTag):
                var migrated = preference
                migrated.language = canonicalTag
                return (migrated, true)
            }
        }

        private func migrateAndPersistLanguagePreference(
            _ preference: LanguagePreferenceValue,
            account: (gridKey: String, name: String)
        ) -> LanguagePreferenceValue {
            let result = migrateLanguagePreference(preference)
            if result.didRewrite {
                _ = LanguagePreferenceStore.save(
                    result.value.serialize(),
                    gridKey: account.gridKey,
                    name: account.name
                )
            }
            return result.value
        }

        // Language methods are platform-neutral like the members above;
        // LanguageSettingsView (native macOS) calls applyLanguageSettings.
        func loadLanguagePreference() {
            guard let account = languageAccount else { return }
            if let pending = pendingPreLoginLanguage {
                pendingPreLoginLanguage = nil
                let migrated = migrateLanguagePreference(pending).value
                LanguagePreferenceStore.save(
                    migrated.serialize(),
                    gridKey: account.gridKey, name: account.name
                )
                languagePreference = migrated
            } else {
                let text = LanguagePreferenceStore.load(gridKey: account.gridKey, name: account.name)
                let parsed = LanguagePreferenceValue.parse(text)
                languagePreference = migrateAndPersistLanguagePreference(parsed, account: account)
            }
            syncAccessibilitySpeechLanguage()
            onAppLocaleChanged?(appLocale)
            onApplyCoreLanguagePreference?(languagePreference)
            pushAgentLanguage()
        }

        /// Maps a picker tag (`""` or canonical BCP-47 tag like `"zh-CN"` / `"pt-BR"`)
        /// to the stored catalogue code (`"default"` or Apple bundle code).
        static func storageCode(forPickerTag tag: String) -> String {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == LanguagePreferenceValue.defaultCode {
                return LanguagePreferenceValue.defaultCode
            }
            if case .canonical(let canonical) = LocalePackCatalogPolicy.normalize(trimmed) {
                return LocalePackCatalogPolicy.bundleLocalization(forCanonicalTag: canonical)
            }
            return trimmed
        }

        /// Applies a UI language pick from `LanguagePickerSheet` without modifying
        /// the user's `languageIsPublic` (`llGetAgentLanguage`) privacy setting.
        @discardableResult
        func applyAppLanguageSelection(tag: String) -> LanguageApplyOutcome {
            let code = Self.storageCode(forPickerTag: tag)
            return applyLanguageSettings(
                code: code,
                isPublic: languagePreference.languageIsPublic
            )
        }

        func applyLanguageSettings(code: String, isPublic: Bool) -> LanguageApplyOutcome {
            let normalizedCode = Self.storageCode(forPickerTag: code)
            guard LanguageResolverValue.pickerCodes.contains(normalizedCode) else { return .refused }
            let staged = LanguagePreferenceValue(
                language: normalizedCode,
                languageIsPublic: isPublic,
                purgeCacheOnNextStartup: languagePreference.purgeCacheOnNextStartup
            )
            if let account = languageAccount {
                guard LanguagePreferenceStore.save(
                    staged.serialize(), gridKey: account.gridKey, name: account.name
                ) else {
                    return .saveFailed
                }
            } else if let remembered = onRememberedAccount?() {
                guard LanguagePreferenceStore.save(
                    staged.serialize(), gridKey: remembered.gridKey, name: remembered.name
                ) else {
                    return .saveFailed
                }
            } else {
                pendingPreLoginLanguage = staged
                languagePreference = staged
                syncAccessibilitySpeechLanguage()
                onAppLocaleChanged?(appLocale)
                return .saved
            }
            languagePreference = staged
            syncAccessibilitySpeechLanguage()
            onAppLocaleChanged?(appLocale)
            onApplyCoreLanguagePreference?(staged)
            pushAgentLanguage()
            return .saved
        }

        func pushAgentLanguage() {
            guard hasActiveSession else {
                languagePush = .noSession
                return
            }
            guard sessionCapabilities["UpdateAgentLanguage"] != nil else {
                languagePush = .noCap
                return
            }
            languagePush = .sending
            onPushCoreAgentLanguage?(languagePreference) { [weak self] result in
                Task { @MainActor [weak self] in
                    self?.languagePush = result
                }
            }
        }
    #endif

    // MARK: - Accessibility Settings (U-74)

    func loadAccessibilitySettings() {
        guard let account = accessibilityAccount else { return }
        if let pending = pendingPreLoginAccessibility {
            pendingPreLoginAccessibility = nil
            _ = AccessibilitySettingsStore.save(
                pending.serialize(),
                gridKey: account.gridKey, name: account.name
            )
            accessibilitySettings = pending
            refreshAppearanceTheme()
            onAccessibilitySettingsChanged?(accessibilitySettings)
            return
        }
        if AccessibilitySettingsStore.exists(gridKey: account.gridKey, name: account.name) {
            accessibilitySettings = AccessibilitySettingsValue.parse(
                AccessibilitySettingsStore.load(gridKey: account.gridKey, name: account.name)
            )
        } else {
            accessibilitySettings = AccessibilitySettingsValue.freshInstall()
        }
        refreshAppearanceTheme()
        onAccessibilitySettingsChanged?(accessibilitySettings)
    }

    func applyAccessibilitySettings(_ staged: AccessibilitySettingsValue) -> AccessibilityApplyOutcome {
        if let account = accessibilityAccount {
            guard AccessibilitySettingsStore.save(staged.serialize(), gridKey: account.gridKey, name: account.name) else {
                return .saveFailed
            }
            accessibilitySettings = staged
            refreshAppearanceTheme()
            onAccessibilitySettingsChanged?(staged)
            return .saved
        } else if let remembered = onRememberedAccount?() {
            guard AccessibilitySettingsStore.save(staged.serialize(), gridKey: remembered.gridKey, name: remembered.name) else {
                return .saveFailed
            }
            accessibilitySettings = staged
            refreshAppearanceTheme()
            onAccessibilitySettingsChanged?(staged)
            return .saved
        } else {
            pendingPreLoginAccessibility = staged
            accessibilitySettings = staged
            refreshAppearanceTheme()
            onAccessibilitySettingsChanged?(staged)
            return .saved
        }
    }

    // MARK: - Wave 3: Frame Governor, Render Stats, Water Driver & XR Runtime

    @discardableResult
    func recordFrameBudget(
        seconds: Double,
        targetFps: Float,
        batterySaverEnabled: Bool
    ) -> AdaptiveBudgetSnapshot {
        let snapshot = adaptiveFrameGovernor.recordFrameDurationSeconds(
            seconds,
            targetFps: targetFps,
            batterySaverEnabled: batterySaverEnabled
        )
        adaptiveBudgetSnapshot = snapshot
        let thermalTier: ThermalHeadroomTier
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            thermalTier = .normal
        case .fair:
            thermalTier = .preThrottle
        case .serious, .critical:
            thermalTier = .throttled
        @unknown default:
            thermalTier = .normal
        }
        resolvedEffectsBudget = EffectsBudgetPolicy.resolve(
            preset: .mid,
            deviceTier: .standard,
            drawDistanceMeters: 128,
            governor: EffectsGovernorBudget(snapshot: snapshot),
            lowPowerModeEnabled: batterySaverEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalTier: thermalTier,
            isForeground: true
        )
        return snapshot
    }

    @discardableResult
    func tapRenderStatsChip() -> [RenderStatsHudEffect] {
        let effects = renderStatsHudState.tapStatsChip()
        lastRenderStatsEffects = effects
        return effects
    }

    @discardableResult
    func setShowRenderStats(_ enabled: Bool) -> [RenderStatsHudEffect] {
        let effects = renderStatsHudState.setShowRenderStats(enabled)
        lastRenderStatsEffects = effects
        return effects
    }

    func planWaterMaterialSwap(
        wantUnderwater: Bool,
        applied: Bool,
        hasRenderableInstance: Bool
    ) -> WaterMaterialDriverPolicy.SwapPlan {
        WaterMaterialDriverPolicy.swapPlan(
            wantUnderwater: wantUnderwater,
            applied: applied,
            hasRenderableInstance: hasRenderableInstance
        )
    }

    @discardableResult
    func probeXrRuntime() -> XrSessionState {
        if xrSessionController.state == .noRuntime
            || xrSessionController.state == .sessionStopped
            || xrSessionController.state == .error {
            xrSessionController.reset()
        }
        if xrSessionController.state == .idle {
            xrSessionController.probeRuntime()
        }
        xrSessionState = xrSessionController.state
        return xrSessionState
    }

    @discardableResult
    func beginXrSessionIfSupported() -> Bool {
        guard supportsLiveXrRuntime, xrSessionController.state == .ready else {
            return false
        }
        xrSessionController.beginSession()
        xrSessionState = xrSessionController.state
        return true
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        baseCapabilities = .none
        avatarPoserState = AvatarPoserState()
        clearLocalPreviewAnimation()
        avatarPoseCoordinator.selfPoserOverrides = [:]
        onSelfPoserOverridesChanged?([:])
        movementWireState = .pendingBaseGapB346_1
        sessionCapabilities = [:]
        endpointSecurityPolicy = .publicOnly
        adaptiveFrameGovernor.reset()
        adaptiveBudgetSnapshot = nil
        lastRenderStatsEffects = []
        if xrSessionController.state == .noRuntime
            || xrSessionController.state == .sessionStopped
            || xrSessionController.state == .error {
            xrSessionController.reset()
        }
        xrSessionState = xrSessionController.state
        hoverSyncCoordinator.teardown()
        quickPrefsHoverHeight = 0
        animeshAccount = nil
        graphicsRenderAccount = nil
        glowBloomOptions = nil
        glowPostProcessingEnabled = false
        sceneDiagnostics = nil
        lightRegistry.removeAll()
        filamentLightSync.reset()
        residentProjectorTextureWidths.removeAll()
        filamentLightCount = 0
        spotShadowWinners = []
        sunShadowOptions = nil
        sunShadowsActive = false
        projectorMaterialBinding = .unbound
        waterFogBinding = WaterFogBinding(
            parameters: .default,
            eye: [0, 0, WaterFog.defaultWaterHeight]
        )
        waterGlintBinding = nil
        waterUnderwaterBinding = nil
        waterUnderwater = false
        waterPrimPlans = [:]
        waterPrimDrawCount = 0
        clearEepLocalPreview()
        clearViewportPhotoToolActions()
        eepPresetsAccount = nil
        eepPresets = []
        avatarRenderExceptionsAccount = nil
        avatarRenderExceptionsSelfId = nil
        _ = avatarRenderExceptionStore.clearAll()
        syncAvatarRenderExceptionsState()
        preEepPreviewWaterFogSettings = nil
        waterFogSettings = .default
        waterPrimMeshSupply.clear()
        waterPrimRenderer.destroy()
        textureStore.clear()
        textureCount = 0
        textureBytesUsed = 0
        meshLodStore.clear()
        meshLodCount = 0
        meshLodFailedCount = 0
        lodAccount = nil
        #if canImport(UIKit)
            lodDebugSnapshot = nil
        #endif
        sceneStore.clear()
        latestCameraPosition = SIMD3<Float>(128, 128, 22)
        sceneDiagnostics = nil
        clearSimTelemetry(resetRegion: true)
        latestViewportCameraEye = SIMD3<Float>(128, 128, 25)
        selectedViewportObjectLocalId = nil
        cacheSessionGeneration &+= 1
        cacheOperationsCoordinator.cancelPending()
        cacheAccount = nil
        cacheManager = nil
        streamingCacheController = nil
        isCacheReady = false
        cacheOverviewCoordinator.reset()
        cacheOverview = nil
        backgroundCacheEngine?.stop()
        backgroundCacheEngine = nil
        dataSaverCaps = .inactive(
            savedMaxTextureDimension: CellularDataSaverPolicy.defaultSavedMaxTextureDimension,
            savedPredictivePreloadingEnabled: graphicsRenderPreferences.predictiveTexturePreloading,
            savedParcelAudioEnabled: true
        )
        syncPredictivePreloaderGate()
        streamingSnapshot = nil
        worldInputAccount = nil
        worldInputController.clearHeld()
        stopMovementDispatch()
        resetMovementWireState()
        appearanceAccount = nil
        languageAccount = nil
        accessibilityAccount = nil

        if let remembered = onRememberedAccount?() {
            loadRememberedPreLoginSettings(account: remembered)
        } else {
            accessibilitySettings = AccessibilitySettingsValue.freshInstall()
            applyAppearance(
                layoutKey: AppearanceValue.default.layoutKey,
                paletteKey: AppearanceValue.default.paletteKey,
                glassEffectsEnabled: AppearanceValue.default.glassEffectsEnabled,
                persistedCustomTheme: nil,
                previewCustomTheme: nil
            )
            #if !SWIFT_PACKAGE
                languagePreference = .default
                languagePush = .noSession
                syncAccessibilitySpeechLanguage()
            #endif
        }
    }
}
