// Linkpoint for iOS — Linkpoint Worlds planet render budgets.
//
// Mirror cycle 597 (Android PR #798, merge 1aebebab): Android adds
// device-tier quality/mesh budgets, memory-trim draining, adaptive
// 30 FPS pacing, and a fail-fast graphics pre-flight to
// PlanetRenderer/PlanetScreen, keeping Worlds decoupled from Second
// Life. This file is the iOS translation, in iOS parameters:
//
// - Device tier is an injected classification (physical memory /
//   GPU family are wiring-layer probes; nothing is invented here).
//   Only the budget-relevant tier defaults travel: constrained
//   64 m / 500 objects, standard and high-end 128 m / 1000.
// - Battery Saver becomes Low Power Mode
//   (ProcessInfo.isLowPowerModeEnabled), thermal state reuses the
//   credited ThermalHeadroomTier, and Picture-in-Picture is the
//   single-window iOS multitasking state (AVPictureInPicture).
// - Pacing plans a CADisplayLink preferred frame rate (30 when
//   capped, display-native otherwise) and keeps Android's exact
//   vsync-skip gate via the credited
//   WorldRenderOptimization.shouldRenderFrame.
// - Memory trim maps iOS signals (memory warning, scene
//   backgrounding) onto Android's three tiers with the same GPU
//   texture budget fractions; trims coalesce to the most severe
//   pending tier and drain on the render thread, flushing only
//   when stopped/backgrounded.
// - Pre-flight is Metal, not GLES: iOS has no OpenGL ES fallback
//   renderer, so an unsupported device skips native Filament init
//   entirely and shows the requirement notice with Leave working —
//   never a half-initialised renderer.
//
// Pure Foundation; the wiring layer owns CADisplayLink, Metal
// device creation, and Filament View options. UNVERIFIED-ON-APPLE
// (no Xcode in the mirror sandbox; Appetize/on-device proof owed).

import Foundation

/// Coarse hardware capability tier (Android DeviceTier). The
/// classification probe is wiring-owned; this policy only consumes
/// the result.
enum PlanetDeviceTier: Equatable {
    case constrained
    case standard
    case highEnd

    /// Budget-relevant tier defaults (Android DeviceTierDefaults):
    /// constrained draws nearer/fewer, which is what pulls its
    /// dynamic-resolution floor to 0.60.
    var drawDistanceMeters: Float { self == .constrained ? 64 : 128 }
    var maxDrawnObjects: Int { self == .constrained ? 500 : 1000 }
}

/// Quality preset band for mesh-resolution scaling (Android
/// GraphicsPreset collapsed to the bands the mesh rule reads).
enum PlanetQualityBand: Equatable {
    case low
    case lowMid
    case midOrAbove
}

struct PlanetMeshResolution: Equatable {
    var terrain: Int
    var sea: Int

    /// Cubesphere vertex count: 6 faces of (resolution + 1)^2.
    var terrainVertexCount: Int { 6 * (terrain + 1) * (terrain + 1) }
    var seaVertexCount: Int { 6 * (sea + 1) * (sea + 1) }
    var totalVertexCount: Int { terrainVertexCount + seaVertexCount }
}

/// Dynamic-resolution plan (Android RenderResolutionProfile plus
/// the optional-post-FX cap the newer Android resolver returns).
struct PlanetResolutionProfile: Equatable {
    var enabled: Bool
    var minScale: Float
    var maxScale: Float
    var highQualityUpscaling: Bool
    var capOptionalPostFx: Bool
}

/// Complete planet render budget for one power/thermal state
/// (Android PlanetRenderProfile).
struct PlanetRenderProfile: Equatable {
    var deviceTier: PlanetDeviceTier
    var mesh: PlanetMeshResolution
    var resolution: PlanetResolutionProfile
    var postProcessingEnabled: Bool
    var antiAliasingEnabled: Bool
    var temporalDitheringEnabled: Bool
    var capTo30Fps: Bool

    /// CADisplayLink plan: 30 when capped, nil = display-native
    /// (60/90/120 Hz ProMotion untouched).
    var preferredFramesPerSecond: Int? { capTo30Fps ? 30 : nil }

    /// FXAA/TAA/MSAA all follow the one AA gate (Android applies
    /// antiAliasingEnabled to all three); MSAA collapses to 1x.
    func fxaaEnabled(requested: Bool) -> Bool {
        requested && antiAliasingEnabled
    }

    func taaEnabled(requested: Bool) -> Bool {
        requested && antiAliasingEnabled
    }

    func effectiveMsaaSampleCount(requested: Int) -> Int {
        antiAliasingEnabled ? max(1, requested) : 1
    }

    func temporalDithering(requested: Bool) -> Bool {
        requested && temporalDitheringEnabled
    }
}

enum PlanetRenderBudgetPolicy {
    static let fullTerrainResolution = 48
    static let fullSeaResolution = 32
    static let constrainedTerrainResolution = 24
    static let constrainedSeaResolution = 16
    static let lowMidTerrainResolution = 36
    static let lowMidSeaResolution = 24

    static let pipMinResScale: Float = 0.50
    static let pipMaxResScale: Float = 0.65
    static let preThrottleMaxResScale: Float = 0.90

    static func meshResolution(for tier: PlanetDeviceTier) -> PlanetMeshResolution {
        tier == .constrained
            ? PlanetMeshResolution(
                terrain: constrainedTerrainResolution,
                sea: constrainedSeaResolution
            )
            : PlanetMeshResolution(
                terrain: fullTerrainResolution, sea: fullSeaResolution
            )
    }

    /// Mesh scaling from quality band, power state, and device
    /// tier: 24/16 on constrained, Low, or power-constrained;
    /// 36/24 on Low-Mid; 48/32 on Mid and above. Collision
    /// heightAt math is resolution-independent and untouched.
    static func resolveMeshResolution(
        band: PlanetQualityBand,
        powerConstrained: Bool,
        deviceTier: PlanetDeviceTier
    ) -> PlanetMeshResolution {
        if deviceTier == .constrained || powerConstrained || band == .low {
            return PlanetMeshResolution(
                terrain: constrainedTerrainResolution,
                sea: constrainedSeaResolution
            )
        }
        if band == .lowMid {
            return PlanetMeshResolution(
                terrain: lowMidTerrainResolution, sea: lowMidSeaResolution
            )
        }
        return PlanetMeshResolution(
            terrain: fullTerrainResolution, sea: fullSeaResolution
        )
    }

    /// Resolution precedence (Android resolveRenderResolutionProfile):
    /// PiP, then Low Power / throttled, then pre-throttle, then the
    /// tier base floor at full ceiling. Dynamic resolution is
    /// always enabled in the planet profile.
    static func resolveResolutionProfile(
        deviceTier: PlanetDeviceTier,
        lowPowerModeEnabled: Bool,
        thermalTier: ThermalHeadroomTier,
        pictureInPicture: Bool
    ) -> PlanetResolutionProfile {
        let baseMin = WorldRenderOptimization.dynamicResolutionMinScale(
            drawDistanceMeters: deviceTier.drawDistanceMeters,
            maxDrawnObjects: deviceTier.maxDrawnObjects
        )
        if pictureInPicture {
            return PlanetResolutionProfile(
                enabled: true, minScale: pipMinResScale,
                maxScale: pipMaxResScale, highQualityUpscaling: false,
                capOptionalPostFx: true
            )
        }
        if lowPowerModeEnabled || thermalTier == .throttled {
            return PlanetResolutionProfile(
                enabled: true,
                minScale: WorldRenderOptimization.batterySaverMinResScale,
                maxScale: WorldRenderOptimization.batterySaverMaxResScale,
                highQualityUpscaling: false, capOptionalPostFx: true
            )
        }
        if thermalTier == .preThrottle {
            return PlanetResolutionProfile(
                enabled: true, minScale: baseMin,
                maxScale: preThrottleMaxResScale,
                highQualityUpscaling: true, capOptionalPostFx: true
            )
        }
        return PlanetResolutionProfile(
            enabled: true, minScale: baseMin, maxScale: 1.0,
            highQualityUpscaling: true, capOptionalPostFx: false
        )
    }

    /// The complete budget. Reduced quality (AA + temporal
    /// dithering off) on constrained or throttled; 30 FPS cap on
    /// constrained, Low Power, throttled, or PiP; post-processing
    /// itself always stays on (Android pins it true).
    static func resolveProfile(
        deviceTier: PlanetDeviceTier,
        lowPowerModeEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal,
        pictureInPicture: Bool = false
    ) -> PlanetRenderProfile {
        let reducedQuality =
            deviceTier == .constrained || thermalTier == .throttled
        return PlanetRenderProfile(
            deviceTier: deviceTier,
            mesh: meshResolution(for: deviceTier),
            resolution: resolveResolutionProfile(
                deviceTier: deviceTier,
                lowPowerModeEnabled: lowPowerModeEnabled,
                thermalTier: thermalTier,
                pictureInPicture: pictureInPicture
            ),
            postProcessingEnabled: true,
            antiAliasingEnabled: !reducedQuality,
            temporalDitheringEnabled: !reducedQuality,
            capTo30Fps: deviceTier == .constrained
                || lowPowerModeEnabled
                || thermalTier == .throttled
                || pictureInPicture
        )
    }

    /// Frame pacing gate: the credited vsync-skip rule driven by
    /// the profile cap (Android passes capTo30Fps as the
    /// battery-saver flag). Cubemap capture bypasses the cap.
    static func shouldRenderFrame(
        profile: PlanetRenderProfile,
        frameTimeNanos: Int64,
        lastRenderedFrameNanos: Int64,
        capturingCubemap: Bool = false
    ) -> Bool {
        WorldRenderOptimization.shouldRenderFrame(
            frameTimeNanos: frameTimeNanos,
            lastRenderedFrameNanos: lastRenderedFrameNanos,
            batterySaverEnabled: profile.capTo30Fps,
            capturingCubemap: capturingCubemap
        )
    }
}

// MARK: - Memory trim

/// Three-tier memory pressure (Android MemoryTrimTier fractions).
enum PlanetMemoryTrimTier: Equatable {
    case moderate
    case normal
    case aggressive

    var gpuTextureBudgetFraction: Double {
        switch self {
        case .moderate: return 0.75
        case .normal: return 0.50
        case .aggressive: return 0.0
        }
    }

    var isAggressive: Bool { self == .aggressive }
    var severity: Int {
        switch self {
        case .moderate: return 0
        case .normal: return 1
        case .aggressive: return 2
        }
    }

    /// iOS signal mapping: a memory warning is severe foreground
    /// pressure (aggressive); scene backgrounding is the
    /// UI-hidden equivalent (normal). No signal, no trim.
    static func tier(
        memoryWarning: Bool, sceneBackgrounded: Bool
    ) -> PlanetMemoryTrimTier? {
        if memoryWarning { return .aggressive }
        if sceneBackgrounded { return .normal }
        return nil
    }
}

/// Coalescing pending-trim signal (Android PendingTrimSignal):
/// requests keep only the most severe tier; consuming clears.
/// A destroyed renderer drops pending work instead of draining
/// into freed GPU resources.
struct PlanetPendingTrim: Equatable {
    private(set) var pending: PlanetMemoryTrimTier?
    var isPending: Bool { pending != nil }

    mutating func request(_ tier: PlanetMemoryTrimTier) {
        if let current = pending, current.severity >= tier.severity {
            return
        }
        pending = tier
    }

    mutating func consume() -> PlanetMemoryTrimTier? {
        defer { pending = nil }
        return pending
    }

    mutating func cancel() { pending = nil }
}

/// What a drain must do on the render thread.
struct PlanetTrimDrainPlan: Equatable {
    var tier: PlanetMemoryTrimTier
    var trimMaterialCachesAggressively: Bool
    var flushAndWait: Bool
}

enum PlanetTrimPolicy {
    /// Drain plan, or nil when nothing is pending or the renderer
    /// is destroyed. flushAndWait only when stopped/backgrounded
    /// (Android: fromStoppedHandler || !started) — a running
    /// renderer trims caches inline in the frame loop.
    static func drainPlan(
        pending: PlanetMemoryTrimTier?,
        started: Bool,
        destroyed: Bool
    ) -> PlanetTrimDrainPlan? {
        guard let pending, !destroyed else { return nil }
        return PlanetTrimDrainPlan(
            tier: pending,
            trimMaterialCachesAggressively: pending.isAggressive,
            flushAndWait: !started
        )
    }
}

/// Which renderer family a trim registration belongs to. Worlds
/// and Second Life stay decoupled: registering one never evicts
/// the other (Android's single-slot registry clobbers whichever
/// registered first — not copied).
enum PlanetTrimRendererKind: Equatable {
    case planet
    case secondLife
}

/// Identity-keyed trim registry (Android ActiveRenderEngineRegistry
/// translated): one current renderer per kind, unregister only
/// clears its own slot, GPU-cache invalidation reaches only the
/// Second Life renderer. Weak lifetime is the wiring layer's job;
/// this policy tracks opaque identities.
struct PlanetTrimRegistry: Equatable {
    private(set) var planetID: ObjectIdentifier?
    private(set) var secondLifeID: ObjectIdentifier?

    mutating func register(kind: PlanetTrimRendererKind, id: ObjectIdentifier) {
        switch kind {
        case .planet: planetID = id
        case .secondLife: secondLifeID = id
        }
    }

    mutating func unregister(kind: PlanetTrimRendererKind, id: ObjectIdentifier) {
        switch kind {
        case .planet:
            if planetID == id { planetID = nil }
        case .secondLife:
            if secondLifeID == id { secondLifeID = nil }
        }
    }

    /// Identities that receive a trim dispatch, planet first.
    var trimRecipients: [ObjectIdentifier] {
        [planetID, secondLifeID].compactMap { $0 }
    }

    /// GPU-cache invalidation target: Second Life only, and only
    /// when at least one cache family is actually flushing.
    func gpuCacheInvalidationTarget(
        flushTextures: Bool, flushGeometry: Bool
    ) -> ObjectIdentifier? {
        guard flushTextures || flushGeometry else { return nil }
        return secondLifeID
    }
}

// MARK: - Graphics pre-flight

enum PlanetPreFlightBlockReason: Equatable {
    case metalUnavailable
    case filamentInitFailed
}

/// Fail-fast decision before any native graphics init (Android
/// PlanetPreFlightDecision, Metal parameters). Unsupported means:
/// skip native init, construct no renderer, show the requirement
/// notice, keep Leave working. There is no GLES fallback on iOS.
struct PlanetPreFlightDecision: Equatable {
    var blockReason: PlanetPreFlightBlockReason?
    var isSupported: Bool { blockReason == nil }
    var mayInitializeNativeGraphics: Bool { isSupported }
    var mayConstructRenderer: Bool { isSupported }
    var showsRequirementNotice: Bool { !isSupported }
    var leaveControlEnabled: Bool { true }
    /// A pre-flight block is an expected device state, not a bug
    /// report (Android skips bug reporting on the GLES path).
    var reportsBug: Bool { false }
}

enum PlanetPreFlightPolicy {
    /// Metal availability is checked first and init failure is
    /// never masked: an already-failed init blocks even on a
    /// Metal-capable device. (Android's screen passes
    /// filamentInitError: nil, discarding a known failure — not
    /// copied; callers pass the real state.)
    static func evaluate(
        metalSupported: Bool,
        filamentInitFailed: Bool
    ) -> PlanetPreFlightDecision {
        if !metalSupported {
            return PlanetPreFlightDecision(blockReason: .metalUnavailable)
        }
        if filamentInitFailed {
            return PlanetPreFlightDecision(blockReason: .filamentInitFailed)
        }
        return PlanetPreFlightDecision(blockReason: nil)
    }
}
