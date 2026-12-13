// Linkpoint for iOS — Pre-compiled Filament v81 material catalog & frame pipeline coordinator.
//
// Pure Swift (`Foundation` + `simd`): compiles in both SwiftPM (`LinkpointCore`)
// and Xcode (`Linkpoint`).
//
// 1. `FilamentMaterialCatalog` loads and validates all 20 pre-compiled v81 Metal
//    `.filamat` bundles cataloged in `MaterialBundlePolicy.catalog` strictly per
//    `MaterialBundlePolicy.loadOrder` (`.precompiledBundle` only — never embeds
//    an on-device shader compiler) and validates each package header against
//    `FilamentVersion.canLoad(materialVersion:)`.
// 2. `FilamentFramePipelineCoordinator` wires the nine rendering subsystems
//    (`WaterMaterialDriverPolicy`, `ReflectionsManager`, `RefractionPass`,
//    `MeshSkinner`, `SpatialOctree`, `SharedSceneCuller`, `SpotShadow`,
//    `DynamicCubemap`, `WeatherPrecipMaterial`) plus `BackgroundFramePrepWorker`
//    and `RenderPipelineTelemetry` into one deterministic frame-step pipeline
//    consumed by `FilamentWorldRenderEngine` and covered by pure-Swift unit tests.

import Foundation
import simd

// MARK: - .filamat Binary Header & Pre-Compiled Catalog

/// Parsed header metadata from a Filament compiled `.filamat` chunk container.
struct FilamentMaterialHeader: Equatable {
    let materialVersion: Int
    let featureLevel: Int
    let materialName: String
}

/// Validated pre-compiled `.filamat` package ready for `LPFilamentMetalBridge`.
struct FilamentMaterialPackage: Equatable {
    let catalogName: String
    let header: FilamentMaterialHeader
    let data: Data
}

/// Errors surfaced when loading or validating pre-compiled `.filamat` bundles.
enum FilamentMaterialLoadError: Error, Equatable, LocalizedError {
    case missingBundle(name: String)
    case invalidPackageHeader(name: String)
    case versionMismatch(name: String, expected: Int, actual: Int)
    case unsupportedLoadSource

    var errorDescription: String? {
        switch self {
        case .missingBundle(let name):
            return "Missing pre-compiled Metal material bundle '\(name).filamat'."
        case .invalidPackageHeader(let name):
            return "Corrupt or unreadable .filamat header in '\(name).filamat'."
        case .versionMismatch(let name, let expected, let actual):
            return "Material '\(name).filamat' has version \(actual); Filament \(FilamentVersion.target) requires version \(expected)."
        case .unsupportedLoadSource:
            return "MaterialBundlePolicy requires pre-compiled bundles only."
        }
    }
}

/// Loader and v81 header validator for the 20 pre-compiled Metal `.filamat` bundles.
enum FilamentMaterialCatalog {
    /// Chunk tags inside Filament's `ChunkContainer` (little-endian 8-byte ASCII).
    private static let tagMatVersion = Data("SREV_TAM".utf8)
    private static let tagMatFeatureLevel = Data("TAEF_TAM".utf8)
    private static let tagMatName = Data("EMAN_TAM".utf8)

    /// Parses the version, feature level, and embedded name from a `.filamat` blob.
    static func parseMaterialHeader(data: Data) -> FilamentMaterialHeader? {
        var offset = 0
        var version: Int?
        var featureLevel = 0
        var name = ""
        let count = data.count

        // Scan the leading metadata chunks (all three live in the first ~128 bytes).
        var chunksScanned = 0
        while offset + 12 <= count && chunksScanned < 16 {
            let tag = data.subdata(in: offset ..< (offset + 8))
            let size = Int(readUInt32LE(data, at: offset + 8))
            let payloadStart = offset + 12
            let payloadEnd = payloadStart + size
            guard size >= 0 && payloadEnd <= count else { break }

            if tag == tagMatVersion && size >= 4 {
                version = Int(readUInt32LE(data, at: payloadStart))
            } else if tag == tagMatFeatureLevel && size >= 1 {
                featureLevel = Int(data[payloadStart])
            } else if tag == tagMatName && size > 0 {
                let raw = data.subdata(in: payloadStart ..< payloadEnd)
                let trimmed = raw.prefix(while: { $0 != 0 })
                name = String(decoding: trimmed, as: UTF8.self)
            }

            offset = payloadEnd
            chunksScanned += 1
            if version != nil && !name.isEmpty {
                break
            }
        }

        guard let resolvedVersion = version else { return nil }
        return FilamentMaterialHeader(
            materialVersion: resolvedVersion,
            featureLevel: featureLevel,
            materialName: name
        )
    }

    /// Validates a single `.filamat` payload against `FilamentVersion.canLoad(materialVersion:)`.
    static func validateBundle(
        name: String,
        data: Data
    ) -> Result<FilamentMaterialPackage, FilamentMaterialLoadError> {
        guard MaterialBundlePolicy.loadOrder == [.precompiledBundle] else {
            return .failure(.unsupportedLoadSource)
        }
        guard let header = parseMaterialHeader(data: data) else {
            return .failure(.invalidPackageHeader(name: name))
        }
        guard FilamentVersion.canLoad(materialVersion: header.materialVersion) else {
            return .failure(.versionMismatch(
                name: name,
                expected: FilamentVersion.targetMaterialVersion,
                actual: header.materialVersion
            ))
        }
        return .success(FilamentMaterialPackage(catalogName: name, header: header, data: data))
    }

    /// Loads and validates all 20 `.filamat` bundles from a filesystem directory
    /// (used in unit tests and CLI checks).
    static func loadAllPrecompiledBundles(
        fromDirectory directoryURL: URL
    ) throws -> [String: FilamentMaterialPackage] {
        var result: [String: FilamentMaterialPackage] = [:]
        result.reserveCapacity(MaterialBundlePolicy.catalog.count)
        for name in MaterialBundlePolicy.catalog {
            let fileURL = directoryURL.appendingPathComponent("\(name).filamat")
            guard let data = try? Data(contentsOf: fileURL) else {
                throw FilamentMaterialLoadError.missingBundle(name: name)
            }
            switch validateBundle(name: name, data: data) {
            case .success(let pkg):
                result[name] = pkg
            case .failure(let err):
                throw err
            }
        }
        return result
    }

    /// Loads and validates all 20 `.filamat` bundles from an iOS `Bundle`
    /// (`Materials/<name>.filamat` inside app resources).
    static func loadAllPrecompiledBundles(
        from bundle: Bundle = .main
    ) throws -> [String: FilamentMaterialPackage] {
        var result: [String: FilamentMaterialPackage] = [:]
        result.reserveCapacity(MaterialBundlePolicy.catalog.count)
        for name in MaterialBundlePolicy.catalog {
            let url = bundle.url(forResource: name, withExtension: "filamat", subdirectory: "Materials")
                ?? bundle.url(forResource: name, withExtension: "filamat")
            guard let resolvedURL = url, let data = try? Data(contentsOf: resolvedURL) else {
                throw FilamentMaterialLoadError.missingBundle(name: name)
            }
            switch validateBundle(name: name, data: data) {
            case .success(let pkg):
                result[name] = pkg
            case .failure(let err):
                throw err
            }
        }
        return result
    }

    private static func readUInt32LE(_ data: Data, at index: Int) -> UInt32 {
        let b0 = UInt32(data[index])
        let b1 = UInt32(data[index + 1]) << 8
        let b2 = UInt32(data[index + 2]) << 16
        let b3 = UInt32(data[index + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}

// MARK: - Frame Pipeline Coordinator (Wires the 9 Dormant Rendering Subsystems)

/// Per-frame output produced by `FilamentFramePipelineCoordinator` and applied
/// to the native Filament bridge by `FilamentWorldRenderEngine`.
struct FilamentFrameStepOutput {
    let visibleCandidates: [SceneDrawCandidate]
    let drawnRecords: [DiagnosticDrawnRecord]
    let objectsInRegion: Int
    let culledCount: Int
    let avatarCount: Int
    let waterSwapPlan: WaterMaterialDriverPolicy.SwapPlan
    let waterEnvBindAction: WaterMaterialDriverPolicy.BindAction
    let waterRefractionBindAction: WaterMaterialDriverPolicy.BindAction
    let reflectionsRebuilt: Bool
    let spotShadowWinners: Set<Int64>
    let sunShadowSplits: SunSplits
    let avatarJointPalettes: [Int64: [[Float]]]
    let weatherTimeSeconds: Float
    let weatherUniformValues: [String: [Float]]
    let pipelineTelemetry: RenderPipelineTelemetry
}

/// Pure-Swift frame coordinator wiring all nine previously-dormant rendering
/// modules + `BackgroundFramePrepWorker` into a single deterministic frame loop.
final class FilamentFramePipelineCoordinator {
    let cullIndex = SceneCullOctreeIndex()
    let prepWorker = BackgroundFramePrepWorker(queueLabel: "linkpoint.filament.frame-prep")
    let reflectionsManager: ReflectionsManager
    private(set) var refractionPass: RefractionPass?

    private var waterUnderwaterApplied = false
    private var lastBoundEnvTexture: AnyObject?
    private var lastBoundRefractionTexture: AnyObject?
    private var weatherElapsedSeconds: Float = 0

    var waterHeightMeters: Float = 20.0
    var drawDistanceMeters: Float = 128.0
    var shadowDetail: Int = shadowDetailDefault
    var weatherDensity: Float = 0.0
    var weatherKind: Float = 0.0
    var glowEnabled: Bool = true
    var auroraSkyActive: Bool = false
    var godRaysActive: Bool = false
    var godRaysStrength: Float = 0.0

    /// Cached default avatar skin used by `MeshSkinner` for skinned avatar meshes.
    private static let defaultAvatarSkin: MeshSkin = {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        return MeshSkin(
            jointNames: ["mPelvis", "mTorso", "mHead", "mCustomAttachment"],
            bindShape: identity,
            inverseBind: [
                identity,
                MeshSkinner.translation(0, 0, -0.35),
                MeshSkinner.translation(0, 0, -0.75),
                MeshSkinner.translation(0, 0, -0.50),
            ],
            altInverseBind: nil
        )
    }()

    init(initialSkybox: AnyObject? = nil) {
        self.reflectionsManager = ReflectionsManager(initialSkybox: initialSkybox)
    }

    func installRefractionPass(
        engine: RefractionPassEngine,
        scene: AnyObject,
        camera: AnyObject
    ) {
        refractionPass?.destroy()
        refractionPass = RefractionPass(engine: engine, scene: scene, camera: camera)
    }

    func resizeRefractionPass(viewportWidth: Int, viewportHeight: Int) {
        refractionPass?.resize(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
    }

    /// Rebuilds the `SpatialOctree`-backed `SceneCullOctreeIndex` from live scene prims.
    func syncScenePrims(_ prims: [WorldRenderPrim]) {
        cullIndex.clear()
        for prim in prims {
            let cullObj = SceneCullObject(
                localId: prim.localId,
                fullId: UUID(),
                isAvatar: prim.isAvatar,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: prim.position,
                rotation: prim.rotation,
                scale: prim.scale,
                sculptKind: prim.isAvatar ? .mesh : .prim
            )
            cullIndex.put(cullObj)
        }
        prepWorker.invalidate()
    }

    /// Executes one full frame step across all nine rendering subsystems.
    func stepFrame(
        dt: Float,
        sceneIsActive: Bool,
        cameraPose: WorldEngineCameraPose,
        skyConfig: WorldSkyConfig,
        punctualLights: [FilamentLightSpec],
        reflectionsEngine: ReflectionsEngine,
        reflectionsFormatSupported: Bool,
        hasWaterRenderableInstance: Bool,
        isMouselook: Bool,
        viewportAspect: Float
    ) -> FilamentFrameStepOutput {
        // 1. SpatialOctree + SharedSceneCuller + BackgroundFramePrepWorker
        let forward = simd_normalize(cameraPose.center - cameraPose.eye)
        let frustumPose = CameraPose(
            eye: cameraPose.eye,
            center: cameraPose.center,
            up: cameraPose.up,
            fovYDegrees: cameraPose.fovDegrees
        )
        let frustumCuller = FrustumCuller.fromCamera(
            pose: frustumPose,
            aspect: max(viewportAspect, 0.1),
            near: WorldCameraMath.nearPlaneMeters,
            far: drawDistanceMeters
        )
        let filter = SceneCullFilter.allowAll

        let culling: SceneCullingResult
        if let prepared = prepWorker.consumeIfFresh(
            sceneVersion: cullIndex.version,
            camera: cameraPose.eye,
            drawDistanceMeters: drawDistanceMeters,
            isMouselook: isMouselook,
            filter: filter,
            selfLocalId: nil
        ) {
            culling = prepared
        } else {
            culling = SharedSceneCuller.collectCandidates(
                index: cullIndex,
                camera: cameraPose.eye,
                drawDistanceMeters: drawDistanceMeters,
                culler: frustumCuller,
                filter: filter,
                selfLocalId: nil,
                isMouselook: isMouselook,
                waterHiddenLocalIds: [],
                isJellyDolled: { _ in false }
            )
        }

        prepWorker.schedule(
            index: cullIndex,
            camera: cameraPose.eye,
            drawDistanceMeters: drawDistanceMeters,
            culler: frustumCuller,
            filter: filter,
            selfLocalId: nil,
            isMouselook: isMouselook,
            waterHiddenLocalIds: [],
            isJellyDolledSnapshot: []
        )

        // 2. ReflectionsManager + DynamicCubemap (gated by quantized sky fingerprint)
        let skyFingerprint = Self.skyFingerprint(for: skyConfig)
        let reflectionsRebuilt = reflectionsManager.update(
            fingerprint: skyFingerprint,
            skyRadiance: { (dx: Double, dy: Double, dz: Double) -> (Double, Double, Double) in
                Self.evaluateSkyRadiance(dx: dx, dy: dy, dz: dz, skyConfig: skyConfig)
            },
            size: DynamicCubemap.baseSize,
            formatSupported: reflectionsFormatSupported,
            engine: reflectionsEngine
        )

        // 3. WaterMaterialDriverPolicy (swap plan + identity-gated env & refraction binds)
        let wantUnderwater = cameraPose.eye.z < waterHeightMeters
        let waterSwapPlan = WaterMaterialDriverPolicy.swapPlan(
            wantUnderwater: wantUnderwater,
            applied: waterUnderwaterApplied,
            hasRenderableInstance: hasWaterRenderableInstance
        )
        waterUnderwaterApplied = waterSwapPlan.appliedAfter

        let currentEnv = reflectionsManager.reflections
        let envChanged = (currentEnv !== lastBoundEnvTexture)
        let waterEnvBindAction = WaterMaterialDriverPolicy.bindAction(
            changed: envChanged,
            hasTexture: currentEnv != nil
        )
        if envChanged {
            lastBoundEnvTexture = currentEnv
        }

        let currentRefraction = refractionPass?.texture
        let refractionChanged = (currentRefraction !== lastBoundRefractionTexture)
        let waterRefractionBindAction = WaterMaterialDriverPolicy.bindAction(
            changed: refractionChanged,
            hasTexture: currentRefraction != nil
        )
        if refractionChanged {
            lastBoundRefractionTexture = currentRefraction
        }

        // 4. MeshSkinner (compute joint palettes for visible avatars)
        var avatarJointPalettes: [Int64: [[Float]]] = [:]
        for candidate in culling.candidates where candidate.object.isAvatar {
            let pelvis = MeshSkinner.translation(0, 0, 0)
            var palette: [[Float]] = []
            palette.reserveCapacity(Self.defaultAvatarSkin.inverseBind.count)
            for j in 0 ..< Self.defaultAvatarSkin.inverseBind.count {
                let jointMat = MeshSkinner.unknownJointPaletteMatrix(
                    skin: Self.defaultAvatarSkin,
                    pelvisMatrix: pelvis,
                    jointIndex: j
                )
                palette.append(jointMat)
            }
            avatarJointPalettes[candidate.object.localId] = palette
        }

        // 5. SpotShadow (2-slot spot winners) + SunShadow (4-split CSM)
        let cameraArr = [Double(cameraPose.eye.x), Double(cameraPose.eye.y), Double(cameraPose.eye.z)]
        let cameraAtArr = [Double(forward.x), Double(forward.y), Double(forward.z)]
        let spotShadowWinners = selectSpotShadowLights(
            specs: punctualLights,
            camera: cameraArr,
            cameraAt: cameraAtArr,
            shadowDetail: shadowDetailClamped(shadowDetail)
        )
        let lightTravelDir = CameraVec3(
            x: -skyConfig.sunDirection.x,
            y: -skyConfig.sunDirection.y,
            z: -skyConfig.sunDirection.z
        ).normalized()
        let camLeft = simd_normalize(simd_cross(cameraPose.up, forward))
        let sunShadowSplits = resolveSunShadowSplits(
            nearClip: sunShadowCameraNear,
            farClip: sunShadowFarClip,
            cameraFar: max(drawDistanceMeters, 16.0),
            splitExponent: shadowSplitExponentDefault,
            lightDir: lightTravelDir,
            up: CameraVec3(x: cameraPose.up.x, y: cameraPose.up.y, z: cameraPose.up.z).normalized(),
            leftAxis: CameraVec3(x: camLeft.x, y: camLeft.y, z: camLeft.z)
        )

        // 6. WeatherPrecipMaterial (foreground-only uTime + 11 uniforms)
        if WeatherPrecipMaterial.shouldAdvanceTime(sceneIsActive: sceneIsActive) {
            weatherElapsedSeconds += max(dt, 0)
        }
        let weatherUniforms: [String: [Float]] = [
            "uCameraPos": [cameraPose.eye.x, cameraPose.eye.y, cameraPose.eye.z],
            "uVolumeSize": [24.0, 24.0, 18.0],
            "uTime": [weatherElapsedSeconds],
            "uDensity": [weatherDensity],
            "uKind": [weatherKind],
            "uFallSpeed": [weatherKind > 0.5 ? 1.8 : 9.5],
            "uWindDrift": [0.4, 0.2],
            "uDropSize": [weatherKind > 0.5 ? 0.08 : 0.02, weatherKind > 0.5 ? 0.08 : 0.35],
            "uSwayAmp": [weatherKind > 0.5 ? 0.35 : 0.05],
            "uTint": [0.85, 0.90, 0.98],
            "uLightningBoost": [0.0],
        ]

        // 7. Drawn records & RenderPipelineTelemetry for SceneDiagnosticsSnapshot
        var drawnRecords: [DiagnosticDrawnRecord] = []
        drawnRecords.reserveCapacity(culling.candidates.count)
        var visibleAvatars = 0
        for candidate in culling.candidates {
            let obj = candidate.object
            if obj.isAvatar { visibleAvatars += 1 }
            drawnRecords.append(DiagnosticDrawnRecord(
                localId: obj.localId,
                geometryKind: obj.isAvatar ? "avatar" : (obj.isMesh ? "mesh" : "prim"),
                meshLod: obj.isMesh ? "high" : nil,
                skinningMode: obj.isAvatar ? "skinned" : "rigid",
                faceCount: 6
            ))
        }

        let telemetry = RenderPipelineTelemetry(
            backendLabel: "Filament (Metal)",
            postProcessingEnabled: glowEnabled,
            toneMapping: "LINEAR",
            bloomEnabled: glowEnabled,
            bloomStrength: min(0.18, FilamentRenderPolicy.maxFilamentBloomStrength),
            bloomLevels: FilamentRenderPolicy.safeFilamentBloomLevels,
            bloomHighlightClamp: FilamentRenderPolicy.maxBloomHighlightClamp,
            viewFogEnabled: true,
            viewFogIblColor: reflectionsManager.installed,
            dynamicResolutionEnabled: true,
            maxRenderScalePercent: 100,
            auroraSkyActive: auroraSkyActive,
            godRaysActive: godRaysActive,
            godRaysStrength: min(godRaysStrength, FilamentRenderPolicy.maxFilamentGodRaysStrength),
            refractionPassActive: refractionPass?.isReady ?? false
        )

        return FilamentFrameStepOutput(
            visibleCandidates: culling.candidates,
            drawnRecords: drawnRecords,
            objectsInRegion: cullIndex.size,
            culledCount: culling.culledCount,
            avatarCount: visibleAvatars,
            waterSwapPlan: waterSwapPlan,
            waterEnvBindAction: waterEnvBindAction,
            waterRefractionBindAction: waterRefractionBindAction,
            reflectionsRebuilt: reflectionsRebuilt,
            spotShadowWinners: spotShadowWinners,
            sunShadowSplits: sunShadowSplits,
            avatarJointPalettes: avatarJointPalettes,
            weatherTimeSeconds: weatherElapsedSeconds,
            weatherUniformValues: weatherUniforms,
            pipelineTelemetry: telemetry
        )
    }

    func destroy(reflectionsEngine: ReflectionsEngine) {
        prepWorker.shutdown()
        refractionPass?.destroy()
        refractionPass = nil
        reflectionsManager.destroyRetired(engine: reflectionsEngine)
        reflectionsManager.destroy(engine: reflectionsEngine)
        lastBoundEnvTexture = nil
        lastBoundRefractionTexture = nil
        cullIndex.clear()
    }

    private static func evaluateSkyRadiance(
        dx: Double,
        dy: Double,
        dz: Double,
        skyConfig: WorldSkyConfig
    ) -> (Double, Double, Double) {
        let upFrac: Double = min(max(dz * 0.5 + 0.5, 0.0), 1.0)
        let oneMinusUp: Double = 1.0 - upFrac
        let horizonWeight: Double = pow(1.0 - abs(dz), 3.0)
        let oneMinusHorizon: Double = 1.0 - horizonWeight

        let sunX: Double = Double(skyConfig.sunDirection.x)
        let sunY: Double = Double(skyConfig.sunDirection.y)
        let sunZ: Double = Double(skyConfig.sunDirection.z)
        let sunDot: Double = max(dx * sunX + dy * sunY + dz * sunZ, 0.0)
        let sunGlow: Double = pow(sunDot, 24.0) * 0.45

        let baseR: Double = Double(skyConfig.groundColor.x) * oneMinusUp + Double(skyConfig.zenithColor.x) * upFrac
        let baseG: Double = Double(skyConfig.groundColor.y) * oneMinusUp + Double(skyConfig.zenithColor.y) * upFrac
        let baseB: Double = Double(skyConfig.groundColor.z) * oneMinusUp + Double(skyConfig.zenithColor.z) * upFrac

        let horizonR: Double = Double(skyConfig.horizonColor.x) * horizonWeight
        let horizonG: Double = Double(skyConfig.horizonColor.y) * horizonWeight
        let horizonB: Double = Double(skyConfig.horizonColor.z) * horizonWeight

        let glowR: Double = sunGlow * Double(skyConfig.sunColor.x)
        let glowG: Double = sunGlow * Double(skyConfig.sunColor.y)
        let glowB: Double = sunGlow * Double(skyConfig.sunColor.z)

        let rawR: Double = baseR * oneMinusHorizon + horizonR + glowR
        let rawG: Double = baseG * oneMinusHorizon + horizonG + glowG
        let rawB: Double = baseB * oneMinusHorizon + horizonB + glowB

        let r: Double = min(max(rawR, 0.0), 1.0)
        let g: Double = min(max(rawG, 0.0), 1.0)
        let b: Double = min(max(rawB, 0.0), 1.0)
        return (r, g, b)
    }

    private static func skyFingerprint(for sky: WorldSkyConfig) -> Int64 {
        let q: (Float) -> Int64 = { Int64(($0 * 500.0).rounded()) }
        var h: Int64 = 17
        for v in [
            sky.zenithColor.x, sky.zenithColor.y, sky.zenithColor.z,
            sky.horizonColor.x, sky.horizonColor.y, sky.horizonColor.z,
            sky.sunDirection.x, sky.sunDirection.y, sky.sunDirection.z,
            sky.sunColor.x, sky.sunColor.y, sky.sunColor.z,
        ] {
            h = h &* 31 &+ q(v)
        }
        return h
    }
}
