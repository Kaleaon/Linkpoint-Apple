// Linkpoint for iOS — 3D world render engine contract & material package validator.
//
// Pure-Swift protocol and value types abstracting the iOS Filament-on-Metal
// 3D viewport engine lifecycle, CAMetalLayer attachment, frame ticking,
// camera pose updates, light/shadow synchronization, safety-policy hooks,
// and measured diagnostics reporting.
//
// Compiles cleanly under `swift test` (LinkpointCore) with zero UIKit,
// MetalKit, or Filament header imports.

import Foundation

// MARK: - Viewport geometry (platform-neutral)

/// Drawable surface dimensions in physical pixels and display scale factor.
struct WorldViewportSize: Equatable {
    var widthPx: Int
    var heightPx: Int
    var scale: Float

    var isValid: Bool { widthPx > 0 && heightPx > 0 && scale > 0 }

    var aspectRatio: Double {
        guard heightPx > 0 else { return 1.0 }
        return Double(widthPx) / Double(heightPx)
    }

    static let zero = WorldViewportSize(widthPx: 0, heightPx: 0, scale: 1.0)
}

// MARK: - Camera pose (pure Swift)

/// Live 3D camera pose for the Filament Metal viewport.
/// Uses Second Life's Z-up world convention (east +X, north +Y, up +Z)
/// converted at the Filament boundary where needed.
struct WorldOrbitCameraPose: Equatable {
    var targetX: Float
    var targetY: Float
    var targetZ: Float
    /// Orbit azimuth in radians around Z-up.
    var yawRadians: Float
    /// Orbit elevation in radians (clamped to avoid gimbal lock).
    var pitchRadians: Float
    /// Orbit distance in meters (clamped to [1.5, 80.0] per WorldAccessibility S18).
    var distanceMeters: Float
    /// Vertical field of view in degrees.
    var fovYDegrees: Float
    var nearClip: Float
    var farClip: Float

    static let minDistanceMeters: Float = 1.5
    static let maxDistanceMeters: Float = 80.0
    static let minPitchRadians: Float = -1.45
    static let maxPitchRadians: Float = 1.45
    static let defaultOrbitRadiansPerPoint: Float = 0.008

    static let `default` = WorldOrbitCameraPose(
        targetX: 128.0,
        targetY: 128.0,
        targetZ: 25.0,
        yawRadians: 0.0,
        pitchRadians: 0.28,
        distanceMeters: 6.0,
        fovYDegrees: 60.0,
        nearClip: 0.1,
        farClip: 256.0
    )

    /// Computed eye position in world space from orbit target, yaw, pitch, and distance.
    var eyePosition: [Double] {
        let cosPitch = cos(Double(pitchRadians))
        let sinPitch = sin(Double(pitchRadians))
        let cosYaw = cos(Double(yawRadians))
        let sinYaw = sin(Double(yawRadians))
        let d = Double(distanceMeters)
        let ex = Double(targetX) - d * cosPitch * cosYaw
        let ey = Double(targetY) - d * cosPitch * sinYaw
        let ez = Double(targetZ) + d * sinPitch
        return [ex, ey, ez]
    }

    /// Unit look-at vector from eye toward target.
    var forwardUnit: [Double] {
        let eye = eyePosition
        let dx = Double(targetX) - eye[0]
        let dy = Double(targetY) - eye[1]
        let dz = Double(targetZ) - eye[2]
        let len = sqrt(dx * dx + dy * dy + dz * dz)
        guard len > 1e-6 else { return [1, 0, 0] }
        return [dx / len, dy / len, dz / len]
    }

    /// Apply a one-finger touch drag delta (in UIKit points) to orbit yaw and pitch.
    mutating func applyOrbitDelta(dxPoints: Float, dyPoints: Float) {
        yawRadians -= dxPoints * Self.defaultOrbitRadiansPerPoint
        let nextPitch = pitchRadians + dyPoints * Self.defaultOrbitRadiansPerPoint
        pitchRadians = min(max(nextPitch, Self.minPitchRadians), Self.maxPitchRadians)
    }

    /// Apply a two-finger pinch scale factor (>1 zooms in, <1 zooms out),
    /// clamped to [1.5, 80.0] meters (WorldAccessibility D-WA-IOS-8 / S18).
    mutating func applyPinchScale(_ scaleFactor: Float) {
        guard scaleFactor.isFinite, scaleFactor > 0.001 else { return }
        let next = distanceMeters / scaleFactor
        distanceMeters = min(max(next, Self.minDistanceMeters), Self.maxDistanceMeters)
    }
}

// MARK: - Quality tier configuration (.metal vs .metalReduced)

/// Concrete Filament Metal quality parameters derived from `RenderBackend`,
/// `GraphicsRenderPreferences`, `shadowDetail`, and `glowOn`.
///
/// Enforces the backend contract from `RenderBackendSelector.swift:L94-L121`:
/// - `.metal`: full PBR, cascaded sun shadows, spot shadows, bloom/glow, 1.0 resolution scale.
/// - `.metalReduced`: lower resolution scale (0.75), shadows disabled, glow disabled,
///   FXAA/post-processing reduced for constrained devices or fallback.
struct WorldRenderQualityConfig: Equatable {
    var backend: RenderBackend
    var resolutionScale: Float
    var drawDistanceMeters: Float
    var shadowDetail: Int
    var sunShadowsEnabled: Bool
    var spotShadowsEnabled: Bool
    var sunShadowCascades: Int
    var glowEnabled: Bool
    var postProcessingEnabled: Bool
    var fxaaEnabled: Bool
    var maxLocalLights: Int

    static func resolve(
        backend: RenderBackend,
        drawDistanceMeters: Float,
        shadowDetail: Int,
        glowOn: Bool,
        maxLocalLights: Int = 256
    ) -> WorldRenderQualityConfig {
        let clampedDraw = min(max(drawDistanceMeters, 32.0), 512.0)
        switch backend {
        case .metal:
            let detail = min(max(shadowDetail, 0), 2)
            let sunOn = detail >= sunShadowDetailMin
            let spotOn = detail >= 2
            let cascades = sunOn
                ? FilamentRendererSafetyPolicy.shadowPlan(cascades: sunCascades).clampedCascades
                : FilamentRendererSafetyPolicy.minCascades
            return WorldRenderQualityConfig(
                backend: .metal,
                resolutionScale: 1.0,
                drawDistanceMeters: clampedDraw,
                shadowDetail: detail,
                sunShadowsEnabled: sunOn,
                spotShadowsEnabled: spotOn,
                sunShadowCascades: cascades,
                glowEnabled: glowOn,
                postProcessingEnabled: true,
                fxaaEnabled: true,
                maxLocalLights: min(max(maxLocalLights, 1), 256)
            )
        case .metalReduced:
            return WorldRenderQualityConfig(
                backend: .metalReduced,
                resolutionScale: 0.75,
                drawDistanceMeters: min(clampedDraw, 128.0),
                shadowDetail: 0,
                sunShadowsEnabled: false,
                spotShadowsEnabled: false,
                sunShadowCascades: FilamentRendererSafetyPolicy.minCascades,
                glowEnabled: false,
                postProcessingEnabled: false,
                fxaaEnabled: false,
                maxLocalLights: min(max(maxLocalLights, 1), 32)
            )
        }
    }
}

// MARK: - Measured frame diagnostics

/// Measured per-frame telemetry reported by a `WorldRenderEngine` implementation.
/// Feeds `SceneDiagnostics.buildSnapshot` and `SessionBridge.adaptiveQualitySession`.
struct WorldFrameDiagnostics: Equatable {
    var backend: RenderBackend
    var drawnRecords: [DiagnosticDrawnRecord]
    var objectsInRegion: Int
    var culled: Int
    var avatars: Int
    var jellyDolls: Int
    var fps: Int
    var vramUsedMb: Int
    var totalFramesRendered: UInt64
    var activeMaterialInstances: Int
    var pipelineTelemetry: RenderPipelineTelemetry?

    static func empty(backend: RenderBackend) -> WorldFrameDiagnostics {
        WorldFrameDiagnostics(
            backend: backend,
            drawnRecords: [],
            objectsInRegion: 0,
            culled: 0,
            avatars: 0,
            jellyDolls: 0,
            fps: 0,
            vramUsedMb: 0,
            totalFramesRendered: 0,
            activeMaterialInstances: 0,
            pipelineTelemetry: nil
        )
    }

    func toSceneDiagnosticsSnapshot() -> SceneDiagnosticsSnapshot {
        SceneDiagnostics.buildSnapshot(
            backend: backend,
            drawn: drawnRecords,
            objectsInRegion: objectsInRegion,
            culled: culled,
            avatars: avatars,
            jellyDolls: jellyDolls,
            fps: fps,
            vramUsedMb: vramUsedMb,
            pipelineTelemetry: pipelineTelemetry
        )
    }
}

// MARK: - Filament .filamat binary package parser & v81 validator

/// Errors raised when loading or validating compiled `.filamat` material packages.
enum FilamentMaterialError: Error, Equatable, LocalizedError {
    case missingResource(String)
    case truncatedHeader(String)
    case missingVersionChunk(String)
    case incompatibleVersion(name: String, found: Int, expected: Int)
    case engineRejectedPackage(String)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name):
            return "Missing compiled Metal material resource '\(name).filamat'."
        case .truncatedHeader(let name):
            return "Compiled material '\(name).filamat' has a truncated chunk header."
        case .missingVersionChunk(let name):
            return "Compiled material '\(name).filamat' contains no MAT_VERS chunk."
        case .incompatibleVersion(let name, let found, let expected):
            return "Material '\(name).filamat' is version \(found), but Filament \(FilamentVersion.target) requires version \(expected)."
        case .engineRejectedPackage(let name):
            return "Filament rejected compiled Metal material '\(name).filamat'."
        }
    }
}

/// Parsed metadata from a compiled Filament `.filamat` binary blob.
struct FilamentMaterialMetadata: Equatable {
    var materialVersion: Int
    var featureLevel: Int?
    var materialName: String?
    var byteCount: Int
}

/// Pure-Swift `.filamat` chunk inspector and Filament 1.81.0 version validator.
///
/// Filament `.filamat` binaries consist of back-to-back chunks:
///   [8-byte chunk tag][4-byte little-endian uint32 payload length][payload bytes]
/// The material version lives in chunk tag `SREV_TAM` (`MAT_VERS` reversed, 4-byte LE uint32),
/// feature level in `TAEF_TAM` (1-byte uint8), and material name in `EMAN_TAM` (NUL-terminated UTF-8).
enum FilamentMaterialPackage {
    /// The 13 shared Linkpoint material names compiled with `matc 1.81.0` for Metal.
    static let requiredMaterialNames: [String] = [
        "clouds",
        "flat",
        "particle",
        "particle_add",
        "prim",
        "prim_blend",
        "prim_lit",
        "prim_lit_mask",
        "sky",
        "stars",
        "terrain",
        "underwater",
        "water",
    ]

    private static let versionTag = Data("SREV_TAM".utf8)
    private static let featureTag = Data("TAEF_TAM".utf8)
    private static let nameTag = Data("EMAN_TAM".utf8)

    /// Parse metadata chunks from a `.filamat` binary blob.
    static func parse(_ data: Data, resourceName: String = "unknown") throws -> FilamentMaterialMetadata {
        let count = data.count
        guard count >= 12 else {
            throw FilamentMaterialError.truncatedHeader(resourceName)
        }
        var offset = 0
        var version: Int?
        var featureLevel: Int?
        var materialName: String?

        while offset + 12 <= count {
            let tag = data[offset ..< (offset + 8)]
            let b0 = UInt32(data[offset + 8])
            let b1 = UInt32(data[offset + 9]) << 8
            let b2 = UInt32(data[offset + 10]) << 16
            let b3 = UInt32(data[offset + 11]) << 24
            let payloadSize = Int(b0 | b1 | b2 | b3)
            let payloadStart = offset + 12
            let payloadEnd = payloadStart + payloadSize
            guard payloadSize >= 0, payloadEnd <= count else {
                throw FilamentMaterialError.truncatedHeader(resourceName)
            }

            if tag == versionTag, payloadSize >= 4 {
                let v0 = UInt32(data[payloadStart])
                let v1 = UInt32(data[payloadStart + 1]) << 8
                let v2 = UInt32(data[payloadStart + 2]) << 16
                let v3 = UInt32(data[payloadStart + 3]) << 24
                version = Int(v0 | v1 | v2 | v3)
            } else if tag == featureTag, payloadSize >= 1 {
                featureLevel = Int(data[payloadStart])
            } else if tag == nameTag, payloadSize > 0 {
                let nameSlice = data[payloadStart ..< payloadEnd]
                let trimmed = nameSlice.last == 0 ? nameSlice.dropLast() : nameSlice
                materialName = String(data: trimmed, encoding: .utf8)
            }

            offset = payloadEnd
            if version != nil && featureLevel != nil && materialName != nil {
                break
            }
        }

        guard let resolvedVersion = version else {
            throw FilamentMaterialError.missingVersionChunk(resourceName)
        }
        return FilamentMaterialMetadata(
            materialVersion: resolvedVersion,
            featureLevel: featureLevel,
            materialName: materialName,
            byteCount: count
        )
    }

    /// Parse and enforce `FilamentVersion.canLoad(materialVersion:)` (version 81 only).
    @discardableResult
    static func validate(_ data: Data, resourceName: String) throws -> FilamentMaterialMetadata {
        let meta = try parse(data, resourceName: resourceName)
        guard FilamentVersion.canLoad(materialVersion: meta.materialVersion) else {
            throw FilamentMaterialError.incompatibleVersion(
                name: resourceName,
                found: meta.materialVersion,
                expected: FilamentVersion.targetMaterialVersion
            )
        }
        return meta
    }
}

// MARK: - WorldRenderEngine protocol

/// Shared contract for Linkpoint's iOS 3D world render engines
/// (implemented by `FilamentMetalRenderEngine` for `.metal` and `.metalReduced`).
///
/// Abstracts engine lifecycle, `CAMetalLayer` attachment (typed as `AnyObject`
/// so pure-Swift modules compile without importing QuartzCore/Metal), frame
/// ticking, camera pose updates, light/shadow sync, material/texture safety
/// hooks, and diagnostics reporting.
protocol WorldRenderEngine: AnyObject {
    /// Active backend tier (`.metal` or `.metalReduced`).
    var backend: RenderBackend { get }

    /// True once `start()` succeeded and `teardown()` has not been called.
    var isRunning: Bool { get }

    /// Initialize native rendering resources and validate/load required materials.
    func start() throws

    /// Attach a `CAMetalLayer` (passed as `AnyObject` for platform neutrality)
    /// and create/bind the active window swapchain.
    func attachMetalLayer(_ layer: AnyObject, viewportSize: WorldViewportSize)

    /// Update viewport/projection dimensions when the surface bounds or scale change.
    func resize(viewportSize: WorldViewportSize)

    /// Detach the active `CAMetalLayer` and retire its swapchain via `SwapChainLifecyclePolicy`.
    func detachMetalLayer()

    /// Pause frame submission (e.g. app moving to `.inactive`/`.background`).
    func pause()

    /// Resume frame submission when returning to `.active` in the foreground.
    func resume()

    /// Synchronously flush and release all native engine, scene, material, and swapchain resources.
    func teardown()

    /// Apply live quality preferences (resolution scale, draw distance, shadows, glow)
    /// without relogging or recreating the engine.
    func applyQuality(_ config: WorldRenderQualityConfig)

    /// Update the live 3D camera pose (orbit, zoom, presets).
    func updateCamera(_ pose: WorldOrbitCameraPose)

    /// Synchronize point/spot lights (`FilamentLightSyncAction`) and directional sun CSM shadows.
    func syncLights(
        actions: [FilamentLightSyncAction],
        sunShadow: SunShadowOptions?,
        sunShadowsEnabled: Bool
    )

    /// Execute one render tick. Returns true if a frame was rendered, false if gated/skipped.
    @discardableResult
    func renderFrame(timestampNs: UInt64) -> Bool

    /// Reclaim retired `MaterialInstance` native handles (`UInt64`) not present in `activeHandles`.
    @discardableResult
    func reclaimUnusedMaterials(activeHandles: Set<UInt64>) -> Int

    /// Rebind any live `MaterialInstance` slots referencing `handle` before destroying that texture.
    @discardableResult
    func notifyBeforeDestroyTexture(handle: UInt64, replacementHandle: UInt64?) -> Int

    /// Snapshot of measured FPS, drawn object counts, and VRAM usage.
    func currentDiagnostics() -> WorldFrameDiagnostics
}
