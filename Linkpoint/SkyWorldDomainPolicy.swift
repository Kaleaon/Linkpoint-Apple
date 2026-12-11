// Linkpoint for iOS — sky world-vertex-domain policy (mirror cycle 414, STAGED).
//
// Swift translation of the Android 96331384 contract
// ("refactor(materials): switch sky elements to world vertex domain",
// parent fe51689d): aurora/clouds/god_rays/stars .mat moved from
// `vertexDomain : device` to `vertexDomain : world`, domes centred on
// the camera in world space (`getWorldCameraPosition() + p * R`) for
// reliable depth occlusion, plus new sky.mat / underwater.mat /
// water.mat and the FilamentRenderPolicy additions (+198 lines:
// priority/dome hierarchy, refraction gating, CSM cascades, scene-sync
// throttle, particle clamps).
//
// iOS parameters (translation, never a copy of the Android shell):
// Filament on Metal, single-window touch UI; no .mat/filamat step on
// iOS yet (BF-181-2, as recorded in cycle 369) — this file pins the
// numbers the Metal material set must carry when it is built
// (TODO(first-Xcode-build)), it does not invent a Metal pipeline.
// Depends on staged cycle 369's FilamentRenderPolicy.swift landing
// first; the companion patch raises its skyDomeRadiusMeters
// 1050 -> 1060 to match this cycle.

import Foundation

/// One sky/overlay dome layer in the world-domain hierarchy.
enum SkyDomeLayer: String, CaseIterable, Equatable {
    case sky
    case starsAndAurora
    case clouds
    case godRays

    /// Filament render priority (0...7), Android PRIORITY_* pins.
    var priority: Int {
        switch self {
        case .sky: return SkyWorldDomainPolicy.prioritySky
        case .starsAndAurora: return SkyWorldDomainPolicy.priorityStarsAndAurora
        case .clouds: return SkyWorldDomainPolicy.priorityClouds
        case .godRays: return SkyWorldDomainPolicy.priorityGodRays
        }
    }

    /// Camera-centred world-space dome radius in metres. Nested
    /// strictly inside the camera far plane (1100 m) and beyond max
    /// draw distance (512 m) so depth occlusion is reliable.
    var radiusMeters: Float {
        switch self {
        case .sky: return SkyWorldDomainPolicy.skyDomeRadiusMeters
        case .starsAndAurora: return SkyWorldDomainPolicy.starsAuroraDomeRadiusMeters
        case .clouds: return SkyWorldDomainPolicy.cloudsDomeRadiusMeters
        case .godRays: return SkyWorldDomainPolicy.godRaysDomeRadiusMeters
        }
    }
}

enum SkyWorldDomainPolicy {
    // MARK: - Material contract (all sky/overlay domes)

    /// Every sky/overlay material (sky, clouds, stars, aurora_sky,
    /// god_rays) is `vertexDomain : world` — never `device`, never
    /// `clip.xyww`, never a manual `getClipFromWorldMatrix` multiply
    /// in the vertex stage; the vertex block centres the dome on
    /// `getWorldCameraPosition()`.
    static let vertexDomain = "world"
    static let depthCulling = true
    static let depthWrite = false

    // MARK: - Render priority hierarchy (Filament priority 0...7)

    /// Opaque sky dome draws first in the opaque pass.
    static let prioritySky = 0
    /// Additive stars & aurora curtains, first in transparent pass.
    static let priorityStarsAndAurora = 1
    /// Overhead Z-up cloud layer, over stars/aurora, behind water.
    static let priorityClouds = 2
    /// Default opaque terrain, prims, avatars.
    static let priorityOpaqueWorld = 4
    /// Region water, underwater surface, water prims/walls.
    static let priorityWater = 5
    /// Alpha-blended prims and camera-facing particles, over water.
    static let priorityTransparentAndParticles = 6
    /// God-ray shafts last in transparent pass, depth-occluded.
    static let priorityGodRays = 7

    // MARK: - Dome radii (metres, camera-centred, world domain)

    static let skyDomeRadiusMeters: Float = 1060
    static let starsAuroraDomeRadiusMeters: Float = 1050
    static let cloudsDomeRadiusMeters: Float = 1040
    static let godRaysDomeRadiusMeters: Float = 1030
    /// Camera far plane the domes nest inside (cycle 369 pin).
    static let cameraFarMeters: Float = 1100
    static let maxDrawDistanceMeters: Float = 512

    // MARK: - Offscreen refraction pass gating

    static let refractionLookUpAltitudeMeters: Float = 64
    static let refractionMaxAltitudeMeters: Float = 180

    /// Whether the expensive behind-water refraction pass runs this
    /// frame; skipping falls back to analytic refraction/fog tint.
    /// Direct translation of Android `shouldRunRefractionPass`.
    static func shouldRunRefractionPass(
        showWater: Bool,
        isolatedObject: Bool,
        isUnderwater: Bool,
        hasWaterPrims: Bool,
        cameraZ: Float,
        regionWaterHeight: Float,
        cameraForwardZ: Float,
        shadowDetail: Int,
        batterySaver: Bool,
        gpuOverloaded: Bool
    ) -> Bool {
        if !showWater || isolatedObject || isUnderwater { return false }
        if batterySaver || gpuOverloaded { return false }
        if shadowDetail <= 0 && !hasWaterPrims { return false }
        if !hasWaterPrims {
            let altitudeAboveWater = cameraZ - regionWaterHeight
            if altitudeAboveWater > refractionMaxAltitudeMeters { return false }
            if altitudeAboveWater > refractionLookUpAltitudeMeters && cameraForwardZ > 0.15 {
                return false
            }
        }
        return true
    }

    // MARK: - Tiered CSM shadow cascades & adaptive load shedding

    static func resolveSunCascadeCount(
        shadowDetail: Int,
        gpuOverloaded: Bool = false,
        batterySaver: Bool = false
    ) -> Int {
        if shadowDetail <= 0 { return 0 }
        let baseCascades: Int
        switch shadowDetail {
        case 1: baseCascades = 2
        case 2: baseCascades = 3
        default: baseCascades = 4
        }
        if gpuOverloaded { return max(baseCascades - 1, 1) }
        if batterySaver { return min(baseCascades, 2) }
        return baseCascades
    }

    static func resolveShadowMapMaxSize(
        shadowDetail: Int,
        gpuOverloaded: Bool = false,
        batterySaver: Bool = false
    ) -> Int {
        if gpuOverloaded || batterySaver { return 1024 }
        if shadowDetail <= 1 { return 1024 }
        if shadowDetail == 2 { return 1536 }
        return 2048
    }

    /// Filament's cascade-split setter always reads 3 floats.
    static let filamentCascadeSplitArrayLength = 3

    /// Fixed 3-element cascade split positions; unused trailing slots
    /// filled with strictly increasing valid fractions in (0, 1).
    static func selectCascadeSplitPositions(
        fullFourCascadeSplits: [Float],
        cascades: Int
    ) -> [Float] {
        let c = min(max(cascades, 1), 4)
        func finiteOr(_ index: Int, _ fallback: Float) -> Float {
            guard index < fullFourCascadeSplits.count,
                  fullFourCascadeSplits[index].isFinite else { return fallback }
            return fullFourCascadeSplits[index]
        }
        let raw0 = finiteOr(0, 0.08)
        let raw1 = finiteOr(1, 0.25)
        let raw2 = finiteOr(2, 0.55)
        let s0 = min(max(raw0, 0.01), 0.90)
        let s1 = min(max(raw1, s0 + 0.01), 0.94)
        let s2 = min(max(raw2, s1 + 0.01), 0.97)
        switch c {
        case 2:
            let pad1 = min(max(s2, s1 + 0.01), 0.98)
            let pad2 = min(max((pad1 + 1) * 0.5, pad1 + 0.005), 0.995)
            return [s1, pad1, pad2]
        case 3:
            let pad2 = min(max((s2 + 1) * 0.5, s2 + 0.005), 0.995)
            return [s0, s2, pad2]
        default:
            return [s0, s1, s2]
        }
    }

    // MARK: - Scene sync burst throttling

    static let minSceneSyncIntervalMs: Int64 = 80
    static let overloadedSceneSyncIntervalMs: Int64 = 180
    static let periodicSceneSyncIntervalMs: Int64 = 250

    static func shouldRunSceneSync(
        nowMs: Int64,
        lastSyncMs: Int64,
        sceneVersionChanged: Bool,
        forceSync: Bool,
        gpuOverloaded: Bool,
        batterySaver: Bool
    ) -> Bool {
        if forceSync || lastSyncMs <= 0 { return true }
        let elapsedMs = max(nowMs - lastSyncMs, 0)
        if sceneVersionChanged {
            let minInterval = (gpuOverloaded || batterySaver)
                ? overloadedSceneSyncIntervalMs
                : minSceneSyncIntervalMs
            return elapsedMs >= minInterval
        }
        let periodicInterval = (gpuOverloaded || batterySaver)
            ? periodicSceneSyncIntervalMs * 2
            : periodicSceneSyncIntervalMs
        return elapsedMs >= periodicInterval
    }

    // MARK: - Particle texture readiness, scale clamping, near fade

    static let minParticleSizeMeters: Float = 0.01
    static let maxParticleSizeMeters: Float = 4.0
    static let particleNearFadeStartMeters: Float = 0.35
    static let particleNearFadeEndMeters: Float = 1.15

    /// Suppress textured particle batches until their texture is
    /// resident, so pending systems never show as white squares.
    static func shouldRenderParticleBatch(
        hasRequestedTexture: Bool,
        textureResident: Bool
    ) -> Bool {
        !hasRequestedTexture || textureResident
    }

    /// Clamp particle sprite dimensions to SL's [0.01 m, 4.0 m].
    static func sanitizeParticleScale(_ rawSize: Float) -> Float {
        if !rawSize.isFinite || rawSize <= 0 { return minParticleSizeMeters }
        return min(max(rawSize, minParticleSizeMeters), maxParticleSizeMeters)
    }

    /// Smoothstep attenuation for particles clipping into the lens
    /// (0.35 m...1.15 m).
    static func particleNearCameraAlphaFactor(distanceMeters: Float) -> Float {
        if !distanceMeters.isFinite || distanceMeters <= particleNearFadeStartMeters {
            return 0
        }
        if distanceMeters >= particleNearFadeEndMeters { return 1 }
        let t = (distanceMeters - particleNearFadeStartMeters)
            / (particleNearFadeEndMeters - particleNearFadeStartMeters)
        return t * t * (3 - 2 * t)
    }
}
