// Linkpoint for iOS — shared water material driver policy
// (mirror cycle 440, STAGED behind s896).
//
// Translation of Android PR61 merge
// cd40b9cb1656423855ad607c738889000666d9db "Share
// WaterMaterialDriver across EnvironmentRenderer and
// WaterPrimRenderer" (9 files, +521/-553; parents 46ea14d6 +
// 2c319446). Android facts pinned verbatim:
// - New WaterMaterialDriver.kt (+319) dedupes EnvironmentRenderer
//   (+44/-268) and WaterPrimRenderer (+54/-220): ONE driver per
//   water plane owns one water.mat instance (waterMi, public) and
//   one underwater.mat instance (private), tracks sampler
//   bindings uNormalMap/uNormalMap2/uEnvironmentMap/
//   uRefractionMap, writes every shared uniform in one place, and
//   swaps the entity material instance on camera plane crossing.
// - WaterSurfaceParams: 32 fields, 10 defaults (normalMapNext =
//   normalMapCurrent, waterBlend 0, refractionMode/Depth/
//   dispersion nil, turbulence 0, dynamicWaves true, caustics 0,
//   volumetricLighting false, displacers empty). Region water
//   fills it from EnvSample water (cross-fade normalMapNext =
//   waterNext.normalMap, waterBlend, DisplacerCut.REGION, no
//   refraction mode/depth/dispersion/turbulence/caustics/
//   volumetric overrides — defaults ride); prim water fills it
//   per prim (single normal map, scaled time, refraction
//   mode/depth/dispersion, turbulence/caustics nil-coalesced 0,
//   dynamicWaves `!= false`, volumetric `== true`,
//   DisplacerCut.PRIMS, seeded initial env/refraction maps).
// - Init: wave tables (uFrequency/uPhase/uAmplitude/
//   uDirection01/uDirection23), uNormalScale 0.06, uSunUp 1,
//   white placeholders + use-flags 0 for normal/env/refraction,
//   uRefractionDepth 1, explicit uDynamicWaves 1 / uTurbulence 0
//   / uCaustics 0 / uDisplacerCount 0; underwater uLightDir
//   (0,0,1), uVolumetric 0; then seed binds.
// - bindEnvironmentMap / bindRefractionMap: identity-gated via
//   resolveEnvironmentMapBind; unchanged = no-op; null restores
//   white cubemap / white + use-flag 0. Env binds with the
//   repeating sampler, refraction ALWAYS clampLinearSampler.
// - update(): atmosphere + fog/fresnel/light/ambient (sun vs
//   moon by sunUp)/camera/time/pixelAngle/waterHeight,
//   displacers cut for level+target, wave dirs, normal scale,
//   blend/turbulence/dynamicWaves/caustics, normal bind, glint
//   roughness/LOD/specular, WaterPrimRefraction.resolve (below =
//   camera.z < waterHeight) -> offset/eta(nil->0)/dispersion/
//   depth; ALL 9 underwater uniforms every sync (fog, modified
//   density, fogKS, height, camera, ambient, light colour/dir,
//   volumetric) so the swap never shows stale values. Swap only
//   when wantUnderwater != applied; setMaterialInstanceAt only
//   when the renderable instance is non-zero; applied flag flips
//   regardless.
// - Normal bind: readiness-gated via resolveWaterNormalBind;
//   rebind only on id OR texture-identity change; uUseNormalMap
//   flips 1 once; not-ready + enabled -> white/white/0 + clear.
// - onBeforeDestroyTexture: only slots referencing the old
//   texture rebind to replacement ?? white; null replacement
//   clears id and disables uUseNormalMap. destroy(): waterMi
//   then underwaterMi.
// - WorldRenderer (+14/-6): bindWaterEnvironmentMap forwards to
//   both renderers (joining bindWaterRefractionMap); unbind
//   null BEFORE ReflectionsManager.uninstall destroys cubemap.
// - 5 guard tests retargeted at the driver (TextureLifecycle,
//   Caustics, DynamicWaves, Refraction, Volumetric): driver sets
//   the uniform, renderers only forward params / delegate binds,
//   neither renderer sets uRefractionMap directly.
//
// iOS parameters (translation, never Android/macOS copy):
// Filament on Metal via iosArm64/iosSimulatorArm64 XCFramework;
// one Swift driver type per plane over the C++ MaterialInstance
// seam. Single-window touch shell: water uniforms are
// renderer-internal — safe areas/notch do not inset them.
// Strict lifecycle: update/bind/swap only while the scene is
// active/foreground; backgrounding makes no GPU claim; unbind
// before cubemap destroy and destroy instances before engine
// teardown. No iOS water renderer wiring exists yet — contract
// + vectors only, none faked. Apple proof pending (no Xcode).

import Foundation

enum WaterMaterialDriverPolicy {
    static let driverFileName = "WaterMaterialDriver.swift"
    static let paramsFieldCount = 32
    static let paramsDefaultCount = 10
    static let underwaterUniformCount = 9

    enum PlaneKind: String, Equatable, CaseIterable {
        case regionWater // EnvironmentRenderer, DisplacerCut.REGION
        case primWater // WaterPrimRenderer, DisplacerCut.PRIMS
    }

    enum Sampler: String, Equatable {
        case repeatingSampler // env + normal maps
        case clampLinearSampler // refraction, always
    }

    struct SurfaceParamsDefaults: Equatable {
        var waterBlend: Float = 0
        var refractionModeIsNil = true
        var refractionDepthIsNil = true
        var dispersionIsNil = true
        var turbulence: Float = 0
        var dynamicWaves = true
        var caustics: Float = 0
        var volumetricLighting = false
        var displacersEmpty = true
        var normalNextDefaultsToCurrent = true
    }

    /// Init uniform writes, in Android order (water, then underwater).
    static let initWaterUniforms = [
        "uFrequency", "uPhase", "uAmplitude", "uDirection01",
        "uDirection23", "uNormalScale", "uSunUp", "uNormalMap",
        "uNormalMap2", "uUseNormalMap", "uWaterBlend",
        "uEnvironmentMap", "uUseEnvironmentMap", "uRefractionMap",
        "uUseRefraction", "uRefractionOffset", "uRefractionEta",
        "uRefractionDispersion", "uRefractionDepth", "uDynamicWaves",
        "uTurbulence", "uCaustics", "uDisplacerCount",
    ]
    static let initUnderwaterUniforms = ["uLightDir", "uVolumetric"]

    /// Surface (water.mat) fog uniforms written every sync
    /// (session 1525, G-715-1 remainder): water.mat declares
    /// uFogColor/uFogDensity and drives its refracted colour,
    /// refraction fog mix and opacity from them, but the engine
    /// only ever wrote them on the underwater instance, so the
    /// surface ran on the .mat defaults (black fog colour, zero
    /// density). Same waterState values as the underwater pair.
    static let waterFogSyncUniforms = ["uFogColor", "uFogDensity"]

    /// All 9 underwater uniforms written every sync, Android order.
    static let underwaterSyncUniforms = [
        "uFogColor", "uFogDensity", "uFogKS", "uWaterHeight",
        "uCameraPos", "uSurfaceAmbient", "uLightColor", "uLightDir",
        "uVolumetric",
    ]

    enum BindAction: Equatable {
        case noOpUnchanged
        case bindTexture(useFlag: Float)
        case bindWhitePlaceholder(useFlag: Float)
    }

    /// Identity gate shared by env + refraction binds.
    static func bindAction(changed: Bool, hasTexture: Bool) -> BindAction {
        if !changed { return .noOpUnchanged }
        return hasTexture ? .bindTexture(useFlag: 1)
            : .bindWhitePlaceholder(useFlag: 0)
    }

    static func sampler(forRefraction: Bool) -> Sampler {
        forRefraction ? .clampLinearSampler : .repeatingSampler
    }

    enum NormalBindAction: Equatable {
        case bindAndEnable
        case bindAlreadyEnabled
        case unbindToWhiteAndDisable
        case noOp
    }

    static func normalBindAction(useNormalMap: Bool,
                                 currentlyEnabled: Bool) -> NormalBindAction {
        if useNormalMap {
            return currentlyEnabled ? .bindAlreadyEnabled : .bindAndEnable
        }
        return currentlyEnabled ? .unbindToWhiteAndDisable : .noOp
    }

    /// Slot rebinds only on id change OR texture-identity change.
    static func normalSlotNeedsRebind(idChanged: Bool,
                                      textureIdentityChanged: Bool) -> Bool {
        idChanged || textureIdentityChanged
    }

    struct SwapPlan: Equatable {
        var setMaterialInstance: Bool
        var appliedAfter: Bool
    }

    /// Swap only on crossing; applied flips even with no instance.
    static func swapPlan(wantUnderwater: Bool, applied: Bool,
                         hasRenderableInstance: Bool) -> SwapPlan {
        if wantUnderwater == applied {
            return SwapPlan(setMaterialInstance: false, appliedAfter: applied)
        }
        return SwapPlan(setMaterialInstance: hasRenderableInstance,
                        appliedAfter: wantUnderwater)
    }

    enum DestroyTextureAction: Equatable {
        case noOpNotReferenced
        case rebindToReplacement
        case rebindToWhiteClearAndDisable
    }

    static func onBeforeDestroy(referenced: Bool,
                                hasReplacement: Bool) -> DestroyTextureAction {
        if !referenced { return .noOpNotReferenced }
        return hasReplacement ? .rebindToReplacement
            : .rebindToWhiteClearAndDisable
    }

    /// destroy() order: water instance, then underwater instance.
    static let destroyOrder = ["waterMi", "underwaterMi"]

    /// WorldRenderer forwarding: both renderers, env and refraction;
    /// unbind precedes cubemap uninstall/destroy.
    static let worldBindForwarding = [
        "environmentRenderer.bindEnvironmentMap",
        "waterPrimRenderer.bindEnvironmentMap",
        "environmentRenderer.bindRefractionMap",
        "waterPrimRenderer.bindRefractionMap",
    ]
    static let unbindBeforeUninstall = true

    /// Guard-test rule: renderers forward params / delegate binds;
    /// only the driver writes water/underwater uniforms directly.
    static let rendererWritesUniformsDirectly = false
}

// MARK: - WaterLodGridPolicy (session 1902)

/// Session 1902 (Android b4ef2c13 + 55c8a51c): camera-
/// centered concentric LOD water grid with vertex wave
/// displacement, outer rings anchored to fixed region
/// bounds. iOS had no WaterLod/waterGrid seam (code
/// search 0), so this is the pure-Foundation mesh +
/// shader-math seam the Filament-on-Metal water
/// material consumes: local XY, z = 0, 8 rings from
/// 0.5 m core spacing to 64 m at +/-1536 m, adjacent
/// 2:1 rings stitched with 3 triangles on border cells
/// sharing the exact midpoint vertex (no T-junctions).
/// One draw call, USHORT indices. The material side
/// (water_vertex_waves.glsl on Android) snaps the
/// origin to the 8 m lattice, maps outer rings
/// monotonically to 128 +/- 1536 instead of clamping,
/// and attenuates displacement 64 m -> 256 m; those
/// formulas are pinned here verbatim. No production
/// caller invented; material/uniform wiring owed.
/// UNVERIFIED-ON-APPLE.
enum WaterLodGridPolicy {
    static let snapStepMeters: Float = 8
    static let maxRadiusMeters: Float = 1536
    static let boundingBoxHalfHeight: Float = 4
    static let maxUshortVertices = 65_535
    static let boundsMin: Float = 128 - 1536
    static let boundsMax: Float = 128 + 1536
    static let attenuationStartMeters: Float = 64
    static let attenuationEndMeters: Float = 256
    static let swellFrequencyScale: Float = 0.05

    struct RingSpec: Equatable {
        let innerRadiusMeters: Int
        let outerRadiusMeters: Int
        let stepHalfMeters: Int
        var stepMeters: Float { Float(stepHalfMeters) * 0.5 }
    }

    static let rings: [RingSpec] = [
        RingSpec(innerRadiusMeters: 0, outerRadiusMeters: 16, stepHalfMeters: 1),
        RingSpec(innerRadiusMeters: 16, outerRadiusMeters: 32, stepHalfMeters: 2),
        RingSpec(innerRadiusMeters: 32, outerRadiusMeters: 64, stepHalfMeters: 4),
        RingSpec(innerRadiusMeters: 64, outerRadiusMeters: 128, stepHalfMeters: 8),
        RingSpec(innerRadiusMeters: 128, outerRadiusMeters: 256, stepHalfMeters: 16),
        RingSpec(innerRadiusMeters: 256, outerRadiusMeters: 512, stepHalfMeters: 32),
        RingSpec(innerRadiusMeters: 512, outerRadiusMeters: 1024, stepHalfMeters: 64),
        RingSpec(innerRadiusMeters: 1024, outerRadiusMeters: 1536, stepHalfMeters: 128),
    ]

    struct Mesh: Equatable {
        let positions: [Float]
        let indices: [UInt16]
        var vertexCount: Int { positions.count / 3 }
        var indexCount: Int { indices.count }
        var triangleCount: Int { indices.count / 3 }
    }

    /// Builds the static concentric LOD mesh in local
    /// XY (z = 0), integer half-meter units for exact
    /// seam deduplication, exactly as Android build().
    static func build() -> Mesh {
        var vertexIndexByKey: [Int64: Int] = [:]
        vertexIndexByKey.reserveCapacity(32_768)
        var positions: [Float] = []
        positions.reserveCapacity(32_768 * 3)
        var indices: [UInt16] = []
        indices.reserveCapacity(160_000)

        func vertex(_ xHalfMeters: Int, _ yHalfMeters: Int) -> UInt16 {
            let key = (Int64(xHalfMeters) << 32)
                | Int64(UInt32(bitPattern: Int32(yHalfMeters)))
            if let existing = vertexIndexByKey[key] {
                return UInt16(existing)
            }
            let id = positions.count / 3
            precondition(id < maxUshortVertices,
                         "WaterLodGrid vertex count exceeded USHORT limit")
            vertexIndexByKey[key] = id
            positions.append(Float(xHalfMeters) * 0.5)
            positions.append(Float(yHalfMeters) * 0.5)
            positions.append(0)
            return UInt16(id)
        }

        func triangle(_ a: UInt16, _ b: UInt16, _ c: UInt16) {
            indices.append(a)
            indices.append(b)
            indices.append(c)
        }

        for ring in rings {
            let step = ring.stepHalfMeters
            let halfStep = step / 2
            let inner = ring.innerRadiusMeters * 2
            let outer = ring.outerRadiusMeters * 2
            var y0 = -outer
            while y0 < outer {
                let y1 = y0 + step
                var x0 = -outer
                while x0 < outer {
                    let x1 = x0 + step
                    let insideInner = inner > 0 && x0 >= -inner
                        && x1 <= inner && y0 >= -inner && y1 <= inner
                    if !insideInner {
                        let bl = vertex(x0, y0)
                        let br = vertex(x1, y0)
                        let tr = vertex(x1, y1)
                        let tl = vertex(x0, y1)
                        if inner > 0 && y0 == inner
                            && x0 >= -inner && x1 <= inner {
                            let mid = vertex(x0 + halfStep, y0)
                            triangle(bl, mid, tl)
                            triangle(mid, br, tr)
                            triangle(mid, tr, tl)
                        } else if inner > 0 && y1 == -inner
                            && x0 >= -inner && x1 <= inner {
                            let mid = vertex(x0 + halfStep, y1)
                            triangle(bl, br, mid)
                            triangle(bl, mid, tl)
                            triangle(br, tr, mid)
                        } else if inner > 0 && x0 == inner
                            && y0 >= -inner && y1 <= inner {
                            let mid = vertex(x0, y0 + halfStep)
                            triangle(bl, br, mid)
                            triangle(mid, br, tr)
                            triangle(mid, tr, tl)
                        } else if inner > 0 && x1 == -inner
                            && y0 >= -inner && y1 <= inner {
                            let mid = vertex(x1, y0 + halfStep)
                            triangle(bl, br, mid)
                            triangle(bl, mid, tl)
                            triangle(tl, mid, tr)
                        } else {
                            triangle(bl, br, tr)
                            triangle(bl, tr, tl)
                        }
                    }
                    x0 = x1
                }
                y0 = y1
            }
        }
        return Mesh(positions: positions, indices: indices)
    }

    /// Camera-follow origin: snapped to the 8 m lattice
    /// (every displaced ring divides it evenly, zero
    /// vertex swimming), clamped one snap step inside
    /// the attenuation span of the fixed bounds so
    /// every outer interval keeps positive scale.
    static func snappedOrigin(cameraX: Float, cameraY: Float)
        -> (x: Float, y: Float) {
        let margin = attenuationEndMeters + snapStepMeters
        func axis(_ camera: Float) -> Float {
            let snapped = (camera / snapStepMeters + 0.5)
                .rounded(.down) * snapStepMeters
            return min(max(snapped, boundsMin + margin),
                       boundsMax - margin)
        }
        return (axis(cameraX), axis(cameraY))
    }

    /// Outer-ring axis mapping: inner lattice rides the
    /// snapped origin; beyond +/-256 m the axis maps
    /// monotonically onto the fixed region perimeter
    /// (never clamped, which would collapse triangles).
    static func mapAxis(localCoord: Float, origin: Float) -> Float {
        if localCoord < -attenuationEndMeters {
            let t = (localCoord + maxRadiusMeters)
                / (maxRadiusMeters - attenuationEndMeters)
            return boundsMin + (origin - attenuationEndMeters - boundsMin) * t
        }
        if localCoord > attenuationEndMeters {
            let t = (localCoord - attenuationEndMeters)
                / (maxRadiusMeters - attenuationEndMeters)
            return (origin + attenuationEndMeters)
                + (boundsMax - origin - attenuationEndMeters) * t
        }
        return localCoord + origin
    }

    /// Wave-displacement attenuation: full to 64 m,
    /// smoothstep to zero at 256 m from the camera.
    static func displacementAttenuation(distanceMeters: Float) -> Float {
        let t = min(max((distanceMeters - attenuationStartMeters)
            / (attenuationEndMeters - attenuationStartMeters), 0), 1)
        return 1 - t * t * (3 - 2 * t)
    }
}
