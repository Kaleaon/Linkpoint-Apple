// Linkpoint for iOS — Pre-compiled Filament v81 Metal material catalog & frame pipeline coordinator.
//
// Pure Swift (`Foundation` + `simd`): compiles in both SwiftPM (`LinkpointCore`)
// and Xcode (`Linkpoint`).
//
// 1. `FilamentMaterialCatalog` loads and validates pre-compiled v81 Metal
//    `.filamat` bundles (both the 13 core shared materials via `FilamentMaterialName`
//    and the full 20-material `MaterialBundlePolicy.catalog` strictly per
//    `MaterialBundlePolicy.loadOrder == [.precompiledBundle]`) and validates each
//    package header against `FilamentVersion.canLoad(materialVersion:)`.
// 2. `FilamentFramePipelineCoordinator` wires the nine rendering subsystems
//    (`WaterMaterialDriverPolicy`, `ReflectionsManager`, `RefractionPass`,
//    `MeshSkinner`, `SpatialOctree`, `SharedSceneCuller`, `SpotShadow`,
//    `DynamicCubemap`, `WeatherPrecipMaterial`) plus `BackgroundFramePrepWorker`
//    and `RenderPipelineTelemetry` into one deterministic frame-step pipeline
//    consumed by `FilamentWorldRenderEngine` and covered by pure-Swift unit tests.

import Foundation
import simd

// MARK: - Core 13 Material Names & Validated Package

/// Canonical set of 19 shared Filament 1.81.0 material packages bundled in the iOS app.
enum FilamentMaterialName: String, CaseIterable, Equatable, Hashable {
    case beacon
    case clouds
    case flat
    case particle
    case particleAdd = "particle_add"
    case particleMultiply = "particle_multiply"
    case particleScreen = "particle_screen"
    case prim
    case primBlend = "prim_blend"
    case primBlendHighlight = "prim_blend_highlight"
    case primLit = "prim_lit"
    case primLitBlend = "prim_lit_blend"
    case primLitMask = "prim_lit_mask"
    case sky
    case stars
    case terrain
    case underwater
    case water
    case waterLit = "water_lit"

    var resourceName: String { rawValue }
    var fileName: String { "\(rawValue).filamat" }
}

/// A loaded and version-validated `.filamat` binary package ready for `LPFilamentMetalBridge`.
struct ValidatedFilamentMaterial: Equatable {
    let name: FilamentMaterialName
    let version: Int
    let data: Data
}

/// Errors emitted while locating or validating bundled `.filamat` material packages.
enum FilamentMaterialCatalogError: Error, Equatable, LocalizedError {
    case missingResource(String)
    case unreadableHeader(String)
    case unsupportedVersion(name: String, found: Int, expected: Int)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name):
            return "Missing bundled Filament material '\(name).filamat'."
        case .unreadableHeader(let name):
            return "Material '\(name).filamat' has an invalid or truncated Filament header."
        case .unsupportedVersion(let name, let found, let expected):
            return "Material '\(name).filamat' has version \(found); Filament \(FilamentVersion.target) requires version \(expected)."
        }
    }
}

// MARK: - .filamat Binary Header & Pre-Compiled 20-Material Catalog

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

/// Loader and v81 header validator for pre-compiled Metal `.filamat` bundles.
enum FilamentMaterialCatalog {
    /// All 13 core shared material packages.
    static let requiredMaterials: [FilamentMaterialName] = FilamentMaterialName.allCases

    /// Little-endian 8-byte chunk tag for `MAT_VERS` in Filament `filaflat` packages.
    private static let matVersChunkTag: [UInt8] = Array("SREV_TAM".utf8)

    /// Chunk tags inside Filament's `ChunkContainer` (little-endian 8-byte ASCII).
    private static let tagMatVersion = Data("SREV_TAM".utf8)
    private static let tagMatFeatureLevel = Data("TAEF_TAM".utf8)
    private static let tagMatName = Data("EMAN_TAM".utf8)

    /// Parses the material version from a `.filamat` binary package by scanning
    /// Filament `filaflat` chunk headers (`8-byte tag + uint32 size + payload`)
    /// for the `MAT_VERS` chunk.
    static func parseMaterialVersion(from data: Data) -> Int? {
        let bytes = [UInt8](data)
        var offset = 0
        while offset + 12 <= bytes.count {
            let size = Int(UInt32(bytes[offset + 8])
                | (UInt32(bytes[offset + 9]) << 8)
                | (UInt32(bytes[offset + 10]) << 16)
                | (UInt32(bytes[offset + 11]) << 24))
            let payloadStart = offset + 12
            guard size >= 0, payloadStart + size <= bytes.count else {
                return nil
            }
            if Array(bytes[offset ..< (offset + 8)]) == matVersChunkTag && size >= 4 {
                let version = Int(UInt32(bytes[payloadStart])
                    | (UInt32(bytes[payloadStart + 1]) << 8)
                    | (UInt32(bytes[payloadStart + 2]) << 16)
                    | (UInt32(bytes[payloadStart + 3]) << 24))
                return version
            }
            offset = payloadStart + size
        }
        return nil
    }

    /// Validates raw `.filamat` bytes for `name` through `FilamentVersion.canLoad(materialVersion:)`.
    static func validate(
        name: FilamentMaterialName,
        data: Data
    ) throws -> ValidatedFilamentMaterial {
        guard let version = parseMaterialVersion(from: data) else {
            throw FilamentMaterialCatalogError.unreadableHeader(name.resourceName)
        }
        guard FilamentVersion.canLoad(materialVersion: version) else {
            throw FilamentMaterialCatalogError.unsupportedVersion(
                name: name.resourceName,
                found: version,
                expected: FilamentVersion.targetMaterialVersion
            )
        }
        return ValidatedFilamentMaterial(name: name, version: version, data: data)
    }

    /// Loads and validates all 13 bundled `.filamat` material packages from `bundle`.
    /// Searches both `Materials/` subdirectory and top-level bundle resources so both
    /// folder-referenced and flattened Xcode resource layouts work seamlessly.
    static func loadBundledMaterials(
        from bundle: Bundle = .main
    ) throws -> [ValidatedFilamentMaterial] {
        var loaded: [ValidatedFilamentMaterial] = []
        loaded.reserveCapacity(requiredMaterials.count)
        for material in requiredMaterials {
            let url = bundle.url(
                forResource: material.resourceName,
                withExtension: "filamat",
                subdirectory: "Materials"
            ) ?? bundle.url(
                forResource: material.resourceName,
                withExtension: "filamat"
            )
            guard let resourceURL = url, let data = try? Data(contentsOf: resourceURL) else {
                throw FilamentMaterialCatalogError.missingResource(material.resourceName)
            }
            loaded.append(try validate(name: material, data: data))
        }
        return loaded
    }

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

    /// Loads and validates one `.filamat` bundle from an iOS
    /// `Bundle` (`Materials/<name>.filamat` inside app
    /// resources). Cycle 643: the per-name form lets engine init
    /// keep core materials fatal while optional materials fail
    /// non-fatally through StagedOptionalMaterialRunner.
    static func loadPrecompiledBundle(
        name: String,
        from bundle: Bundle = .main
    ) throws -> FilamentMaterialPackage {
        let url = bundle.url(forResource: name, withExtension: "filamat", subdirectory: "Materials")
            ?? bundle.url(forResource: name, withExtension: "filamat")
        guard let resolvedURL = url, let data = try? Data(contentsOf: resolvedURL) else {
            throw FilamentMaterialLoadError.missingBundle(name: name)
        }
        switch validateBundle(name: name, data: data) {
        case .success(let pkg):
            return pkg
        case .failure(let err):
            throw err
        }
    }

    /// Loads and validates all 20 `.filamat` bundles from an iOS `Bundle`
    /// (`Materials/<name>.filamat` inside app resources).
    static func loadAllPrecompiledBundles(
        from bundle: Bundle = .main
    ) throws -> [String: FilamentMaterialPackage] {
        var result: [String: FilamentMaterialPackage] = [:]
        result.reserveCapacity(MaterialBundlePolicy.catalog.count)
        for name in MaterialBundlePolicy.catalog {
            result[name] = try loadPrecompiledBundle(name: name, from: bundle)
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

/// Typed value-type container for the 11 `weather_precip.filamat` shader uniforms,
/// avoiding per-frame `[String: [Float]]` heap dictionary allocations.
struct WeatherPrecipUniforms: Equatable {
    let cameraPos: SIMD3<Float>
    let volumeSize: SIMD3<Float>
    let time: Float
    let density: Float
    let kind: Float
    let fallSpeed: Float
    let windDrift: SIMD2<Float>
    let dropSize: SIMD2<Float>
    let swayAmp: Float
    let tint: SIMD3<Float>
    let lightningBoost: Float
}

/// Per-frame output produced by `FilamentFramePipelineCoordinator` and applied
/// to the native Filament bridge by `FilamentWorldRenderEngine`.
struct FilamentFrameStepOutput {
    let visibleCandidates: [SceneDrawCandidate]
    let drawnCount: Int
    let objectsInRegion: Int
    let culledCount: Int
    let avatarCount: Int
    let waterSwapPlan: WaterMaterialDriverPolicy.SwapPlan
    let waterEnvBindAction: WaterMaterialDriverPolicy.BindAction
    let waterRefractionBindAction: WaterMaterialDriverPolicy.BindAction
    let reflectionsRebuilt: Bool
    let spotShadowWinners: Set<Int64>
    let sunShadowSplits: SunSplits
    let avatarJointPalettes: [Int64: [Float]]
    let weatherTimeSeconds: Float
    let weatherUniforms: WeatherPrecipUniforms
    let pipelineTelemetry: RenderPipelineTelemetry

    /// On-demand compatibility view for callers that still inspect
    /// `[DiagnosticDrawnRecord]` without allocating during `stepFrame`.
    var drawnRecords: [DiagnosticDrawnRecord] {
        visibleCandidates.map { candidate in
            let obj = candidate.object
            return DiagnosticDrawnRecord(
                localId: obj.localId,
                geometryKind: obj.isAvatar ? "avatar" : (obj.isMesh ? "mesh" : "prim"),
                meshLod: obj.isMesh ? "high" : nil,
                skinningMode: obj.isAvatar ? "skinned" : "rigid",
                faceCount: 6
            )
        }
    }
}

/// Pure-Swift frame coordinator wiring all nine previously-dormant rendering
/// modules + `BackgroundFramePrepWorker` into a single deterministic frame loop.
final class FilamentFramePipelineCoordinator {
    let cullIndex = SceneStore()
    let prepWorker = BackgroundFramePrepWorker(queueLabel: "linkpoint.filament.frame-prep")
    let reflectionsManager: ReflectionsManager
    private(set) var refractionPass: RefractionPass?
    private(set) var stereoRefractionPasses: StereoRefractionPasses?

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

    /// Precomputed static flattened 64-float (4 joints × 16 column-major floats)
    /// joint palette for `defaultAvatarSkin`, computed once and shared across frames.
    static let defaultAvatarFlatJointPalette: [Float] = {
        let pelvis = MeshSkinner.translation(0, 0, 0)
        var flat: [Float] = []
        flat.reserveCapacity(defaultAvatarSkin.inverseBind.count * 16)
        for j in 0 ..< defaultAvatarSkin.inverseBind.count {
            let jointMat = MeshSkinner.unknownJointPaletteMatrix(
                skin: defaultAvatarSkin,
                pelvisMatrix: pelvis,
                jointIndex: j
            )
            flat.append(contentsOf: jointMat)
        }
        return flat
    }()

    /// Number of joints in `defaultAvatarFlatJointPalette`.
    static let defaultAvatarJointCount: Int = defaultAvatarSkin.inverseBind.count

    init(initialSkybox: AnyObject? = nil) {
        self.reflectionsManager = ReflectionsManager(initialSkybox: initialSkybox)
    }

    func installRefractionPass(
        engine: RefractionPassEngine,
        scene: AnyObject,
        camera: AnyObject
    ) {
        stereoRefractionPasses?.destroy()
        stereoRefractionPasses = nil
        refractionPass?.destroy()
        let mono = RefractionPass(engine: engine, scene: scene, camera: camera)
        refractionPass = mono
        stereoRefractionPasses = StereoRefractionPasses(
            engine: engine,
            scene: scene,
            camera: camera,
            mono: mono
        )
    }

    /// Resizes mono and per-eye refraction passes in the exact
    /// `RefractionSurfaceChangeStep.orderedSteps` order: unbind (`nil`) BEFORE
    /// resizing so no water material instance retains a destroyed texture,
    /// resize mono and both eye passes, then immediately rebind the new mono
    /// target.
    func resizeRefractionPass(
        viewportWidth: Int,
        viewportHeight: Int,
        binder: StereoRefractionBinder? = nil
    ) {
        for step in RefractionSurfaceChangeStep.orderedSteps {
            switch step {
            case .unbind:
                lastBoundRefractionTexture = nil
                binder?(nil)
            case .resizeMono:
                if stereoRefractionPasses == nil {
                    refractionPass?.resize(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
                } else {
                    stereoRefractionPasses?.resize(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
                }
            case .resizeLeftEye, .resizeRightEye:
                // Handled atomically by `stereoRefractionPasses?.resize` in `.resizeMono`
                // while preserving the explicit `RefractionSurfaceChangeStep.orderedSteps` sequence.
                break
            case .rebind:
                let current = refractionPass?.texture
                lastBoundRefractionTexture = current
                binder?(current)
            }
        }
    }

    func renderStereoRefractionEye(
        _ eye: StereoRefractionEye,
        binder: StereoRefractionBinder
    ) {
        stereoRefractionPasses?.renderEye(eye, binder: binder)
    }

    func leaveStereoRefraction(binder: StereoRefractionBinder) {
        stereoRefractionPasses?.leaveStereo(binder: binder)
        lastBoundRefractionTexture = stereoRefractionPasses?.monoTexture
    }

    /// Rebuilds the `SpatialOctree`-backed `SceneStore` from live scene prims.
    func syncScenePrims(_ prims: [WorldRenderPrim]) {
        cullIndex.clear()
        let cullObjects = prims.map { prim in
            SceneCullObject(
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
        }
        cullIndex.upsertBatch(cullObjects)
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

        // 4. MeshSkinner (record visible avatars referencing the pre-flattened joint palette)
        var avatarJointPalettes: [Int64: [Float]] = [:]
        var visibleAvatars = 0
        for candidate in culling.candidates where candidate.object.isAvatar {
            visibleAvatars += 1
            avatarJointPalettes[candidate.object.localId] = Self.defaultAvatarFlatJointPalette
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

        // 6. WeatherPrecipMaterial (foreground-only uTime + 11 typed uniforms)
        if WeatherPrecipMaterial.shouldAdvanceTime(sceneIsActive: sceneIsActive) {
            weatherElapsedSeconds += max(dt, 0)
        }
        let weatherUniforms = WeatherPrecipUniforms(
            cameraPos: cameraPose.eye,
            volumeSize: SIMD3<Float>(24.0, 24.0, 18.0),
            time: weatherElapsedSeconds,
            density: weatherDensity,
            kind: weatherKind,
            fallSpeed: weatherKind > 0.5 ? 1.8 : 9.5,
            windDrift: SIMD2<Float>(0.4, 0.2),
            dropSize: SIMD2<Float>(
                weatherKind > 0.5 ? 0.08 : 0.02,
                weatherKind > 0.5 ? 0.08 : 0.35
            ),
            swayAmp: weatherKind > 0.5 ? 0.35 : 0.05,
            tint: SIMD3<Float>(0.85, 0.90, 0.98),
            lightningBoost: 0.0
        )

        // 7. Count-based diagnostics & RenderPipelineTelemetry for SceneDiagnosticsSnapshot
        let drawnCount = culling.candidates.count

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
            drawnCount: drawnCount,
            objectsInRegion: cullIndex.objectCount,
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
            weatherUniforms: weatherUniforms,
            pipelineTelemetry: telemetry
        )
    }

    func destroy(reflectionsEngine: ReflectionsEngine) {
        prepWorker.shutdown()
        stereoRefractionPasses?.destroy()
        stereoRefractionPasses = nil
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

    static func skyFingerprint(for sky: WorldSkyConfig) -> Int64 {
        let q: (Float) -> Int64 = { Int64(($0 * 500.0).rounded()) }
        var h: Int64 = 17
        for v in [
            sky.zenithColor.x, sky.zenithColor.y, sky.zenithColor.z,
            sky.horizonColor.x, sky.horizonColor.y, sky.horizonColor.z,
            sky.groundColor.x, sky.groundColor.y, sky.groundColor.z,
            sky.sunDirection.x, sky.sunDirection.y, sky.sunDirection.z,
            sky.sunColor.x, sky.sunColor.y, sky.sunColor.z,
            sky.ambientColor.x, sky.ambientColor.y, sky.ambientColor.z,
            sky.iblIntensity / 1000.0,
            sky.hazeHorizon,
            sky.starBrightness / 100.0,
        ] {
            h = h &* 31 &+ q(v)
        }
        return h
    }
}
