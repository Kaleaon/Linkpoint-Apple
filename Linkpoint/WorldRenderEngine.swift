// Linkpoint for iOS — Backend-agnostic 3D world render engine contract & pure-Swift core.
//
// Defines the `WorldRenderEngine` protocol matching the contract described in
// `RenderBackendSelector.swift` (trunk `world/WorldRenderEngine.kt`), so both
// the native MetalKit `.metalReduced` renderer and a future Filament Metal
// backend can conform without modifying app-shell views.
//
// Pure Swift (`Foundation` + `simd`): compiles in both SwiftPM (`LinkpointCore`)
// and Xcode (`Linkpoint`) so camera math, HUD layout transforms, procedural
// terrain/prim geometry, ray picking, and backend selection are unit-testable
// without UIKit or a GPU.

import Foundation
import simd

// MARK: - Scene & camera value types

/// Backend-agnostic camera pose in Second Life Z-up world space.
/// Mirrors `WorldCameraPose` in `WorldAccessibility.swift` without requiring UIKit.
struct WorldEngineCameraPose: Equatable {
    var eye: SIMD3<Float>
    var center: SIMD3<Float>
    var up: SIMD3<Float>
    var fovDegrees: Float
}

// MARK: - 3D In-World Name Tags & Hover Text Overlay Types

/// Visibility mode for floating 3D avatar name tags.
enum WorldNameTagVisibilityMode: String, CaseIterable, Codable, Equatable, Sendable {
    case off
    case on
    case nearbyOnly

    var key: String { rawValue }
}

/// Accent color preset used to distinguish friends' 3D avatar name tags.
enum WorldNameTagFriendColor: String, CaseIterable, Codable, Equatable, Sendable {
    case cyan
    case green
    case amber
    case violet
    case pink

    var key: String { rawValue }

    /// Linear/sRGB 0...1 RGB triple for SwiftUI `Canvas` rendering.
    var rgb: SIMD3<Float> {
        switch self {
        case .cyan:
            return SIMD3<Float>(0.32, 0.88, 1.0)
        case .green:
            return SIMD3<Float>(0.42, 0.96, 0.56)
        case .amber:
            return SIMD3<Float>(1.0, 0.82, 0.34)
        case .violet:
            return SIMD3<Float>(0.78, 0.62, 1.0)
        case .pink:
            return SIMD3<Float>(1.0, 0.56, 0.80)
        }
    }
}

/// Persistent user configuration for projected 3D avatar name tags and in-world `llSetText` hover text.
struct WorldOverlayLabelSettings: Codable, Equatable, Sendable {
    static let minLabelDistanceMeters: Float = 8.0
    static let maxLabelDistanceMetersCeiling: Float = 128.0
    static let defaultMaxLabelDistanceMeters: Float = 64.0
    static let nearbyAvatarMaxDistanceMeters: Float = 20.0
    static let defaultMaxVisibleLabels: Int = 48
    static let maxVisibleLabelsCeiling: Int = 64

    var nameTagMode: WorldNameTagVisibilityMode
    var showUsername: Bool
    var showDistance: Bool
    var friendHighlightColor: WorldNameTagFriendColor
    var showFloatingObjectText: Bool
    var maxLabelDistanceMeters: Float
    var maxVisibleLabels: Int

    static let `default` = WorldOverlayLabelSettings(
        nameTagMode: .on,
        showUsername: false,
        showDistance: true,
        friendHighlightColor: .cyan,
        showFloatingObjectText: true,
        maxLabelDistanceMeters: defaultMaxLabelDistanceMeters,
        maxVisibleLabels: defaultMaxVisibleLabels
    )

    init(
        nameTagMode: WorldNameTagVisibilityMode = .on,
        showUsername: Bool = false,
        showDistance: Bool = true,
        friendHighlightColor: WorldNameTagFriendColor = .cyan,
        showFloatingObjectText: Bool = true,
        maxLabelDistanceMeters: Float = defaultMaxLabelDistanceMeters,
        maxVisibleLabels: Int = defaultMaxVisibleLabels
    ) {
        self.nameTagMode = nameTagMode
        self.showUsername = showUsername
        self.showDistance = showDistance
        self.friendHighlightColor = friendHighlightColor
        self.showFloatingObjectText = showFloatingObjectText
        self.maxLabelDistanceMeters = maxLabelDistanceMeters
        self.maxVisibleLabels = maxVisibleLabels
    }

    var hasAnyLabelsEnabled: Bool {
        nameTagMode != .off || showFloatingObjectText
    }

    func clamped() -> WorldOverlayLabelSettings {
        var copy = self
        let safeDistance = maxLabelDistanceMeters.isFinite
            ? maxLabelDistanceMeters
            : Self.defaultMaxLabelDistanceMeters
        copy.maxLabelDistanceMeters = min(
            max(safeDistance, Self.minLabelDistanceMeters),
            Self.maxLabelDistanceMetersCeiling
        )
        copy.maxVisibleLabels = min(max(maxVisibleLabels, 1), Self.maxVisibleLabelsCeiling)
        return copy
    }
}

/// One projected 3D in-world label (avatar name tag or non-HUD object `llSetText` hover text)
/// ready for back-to-front rendering in a SwiftUI `Canvas` overlay.
struct WorldProjectedLabel: Equatable, Identifiable, Sendable {
    enum Kind: Equatable, Sendable {
        case avatarNameTag
        case objectHoverText
    }

    var localId: Int64
    var kind: Kind
    var primaryText: String
    var secondaryText: String?
    var distanceMeters: Float
    var distanceText: String?
    var screenX: Float
    var screenY: Float
    var depthMeters: Float
    var color: SIMD3<Float>
    var alpha: Float
    var isFriend: Bool

    var id: Int64 { localId }
}

/// Per-face appearance parameters for a renderable prim face, including optional glTF 2.0 PBR
/// material maps, scalar factors, alpha mode/cutoff, glow, and per-channel `KHR_texture_transform`.
struct WorldPrimFaceAppearance: Equatable {
    var faceIndex: Int
    var textureId: UUID?
    var color: SIMD4<Float>
    var repeatU: Float
    var repeatV: Float
    var offsetU: Float
    var offsetV: Float
    var rotation: Float
    var fullbright: Bool
    var pbrMaterialId: UUID?
    var normalTextureId: UUID?
    var metallicRoughnessTextureId: UUID?
    var emissiveTextureId: UUID?
    var roughnessFactor: Float
    var metallicFactor: Float
    var emissiveFactor: SIMD3<Float>
    var glow: Float
    var alphaMode: GltfPbrShadowPolicy.AlphaMode
    var alphaCutoff: Float
    var doubleSided: Bool
    var baseColorTransform: WorldPbrTextureTransform
    var normalTransform: WorldPbrTextureTransform
    var metallicRoughnessTransform: WorldPbrTextureTransform
    var emissiveTransform: WorldPbrTextureTransform
    var bump: Int
    var shiny: Int
    var texGen: Int

    init(
        faceIndex: Int = 0,
        textureId: UUID? = nil,
        color: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1),
        repeatU: Float = 1,
        repeatV: Float = 1,
        offsetU: Float = 0,
        offsetV: Float = 0,
        rotation: Float = 0,
        fullbright: Bool = false,
        pbrMaterialId: UUID? = nil,
        normalTextureId: UUID? = nil,
        metallicRoughnessTextureId: UUID? = nil,
        emissiveTextureId: UUID? = nil,
        roughnessFactor: Float = Float(GltfPbrShadowPolicy.defaultRoughness),
        metallicFactor: Float = Float(GltfPbrShadowPolicy.defaultMetallic),
        emissiveFactor: SIMD3<Float> = .zero,
        glow: Float = 0,
        alphaMode: GltfPbrShadowPolicy.AlphaMode = .opaque,
        alphaCutoff: Float = 0.5,
        doubleSided: Bool = false,
        baseColorTransform: WorldPbrTextureTransform = .identity,
        normalTransform: WorldPbrTextureTransform = .identity,
        metallicRoughnessTransform: WorldPbrTextureTransform = .identity,
        emissiveTransform: WorldPbrTextureTransform = .identity,
        bump: Int = 0,
        shiny: Int = 0,
        texGen: Int = 0
    ) {
        self.faceIndex = faceIndex
        self.textureId = textureId
        self.color = color
        self.repeatU = repeatU
        self.repeatV = repeatV
        self.offsetU = offsetU
        self.offsetV = offsetV
        self.rotation = rotation
        self.fullbright = fullbright
        self.pbrMaterialId = pbrMaterialId
        self.normalTextureId = normalTextureId
        self.metallicRoughnessTextureId = metallicRoughnessTextureId
        self.emissiveTextureId = emissiveTextureId
        self.roughnessFactor = roughnessFactor
        self.metallicFactor = metallicFactor
        self.emissiveFactor = emissiveFactor
        self.glow = glow
        self.alphaMode = alphaMode
        self.alphaCutoff = alphaCutoff
        self.doubleSided = doubleSided
        self.baseColorTransform = baseColorTransform
        self.normalTransform = normalTransform
        self.metallicRoughnessTransform = metallicRoughnessTransform
        self.emissiveTransform = emissiveTransform
        self.bump = bump
        self.shiny = shiny
        self.texGen = texGen
    }
}

/// Decoded Second Life `LLTextureAnim` state attached to a prim (used by animated HUD faces).
struct WorldPrimTextureAnim: Equatable {
    static let modeAnimOn: UInt8 = 0x01
    static let modeLoop: UInt8 = 0x02
    static let modeReverse: UInt8 = 0x04
    static let modePingPong: UInt8 = 0x08
    static let modeSmooth: UInt8 = 0x10
    static let modeRotate: UInt8 = 0x20
    static let modeScale: UInt8 = 0x40
    static let allSidesFace: Int = -1

    var mode: UInt8
    var face: Int
    var sizeX: UInt8
    var sizeY: UInt8
    var start: Float
    var length: Float
    var rate: Float

    var isEnabled: Bool {
        (mode & Self.modeAnimOn) != 0 && rate.isFinite && rate != 0
    }

    init(
        mode: UInt8 = 0,
        face: Int = WorldPrimTextureAnim.allSidesFace,
        sizeX: UInt8 = 1,
        sizeY: UInt8 = 1,
        start: Float = 0,
        length: Float = 0,
        rate: Float = 0
    ) {
        self.mode = mode
        self.face = face
        self.sizeX = sizeX
        self.sizeY = sizeY
        self.start = start
        self.length = length
        self.rate = rate
    }

    func appliesTo(faceIndex: Int) -> Bool {
        guard isEnabled else { return false }
        return face == Self.allSidesFace || face == 255 || face == faceIndex
    }

    /// Evaluate animated UV transform `(repeatU, repeatV, offsetU, offsetV, rotation)` for `elapsedSeconds`.
    func evaluateUvTransform(
        elapsedSeconds: Double,
        base: WorldPrimFaceAppearance
    ) -> (repeatU: Float, repeatV: Float, offsetU: Float, offsetV: Float, rotation: Float) {
        guard isEnabled, elapsedSeconds.isFinite, elapsedSeconds >= 0 else {
            return (base.repeatU, base.repeatV, base.offsetU, base.offsetV, base.rotation)
        }
        let isSmooth = (mode & Self.modeSmooth) != 0
        let isLoop = (mode & Self.modeLoop) != 0
        let isReverse = (mode & Self.modeReverse) != 0
        let isPingPong = (mode & Self.modePingPong) != 0
        let isRotate = (mode & Self.modeRotate) != 0
        let isScale = (mode & Self.modeScale) != 0

        let rawRate = Double(rate)
        let signedRate = isReverse ? -rawRate : rawRate

        if isRotate {
            let angle = Float(Double(base.rotation) + elapsedSeconds * signedRate)
            return (base.repeatU, base.repeatV, base.offsetU, base.offsetV, angle)
        }

        if isScale {
            let phase = elapsedSeconds * abs(rawRate)
            let cycle = isPingPong
                ? abs(phase.truncatingRemainder(dividingBy: 2.0) - 1.0)
                : phase.truncatingRemainder(dividingBy: 1.0)
            let span = max(Double(length), 0.01)
            let factor = Float(max(Double(start) + cycle * span, 0.01))
            return (base.repeatU * factor, base.repeatV * factor, base.offsetU, base.offsetV, base.rotation)
        }

        if isSmooth {
            let offsetDelta = Float(elapsedSeconds * signedRate)
            return (base.repeatU, base.repeatV, base.offsetU + offsetDelta, base.offsetV, base.rotation)
        }

        let cols = max(Int(sizeX), 1)
        let rows = max(Int(sizeY), 1)
        let totalFrames = max(cols * rows, 1)
        let frameStart = max(Double(start), 0)
        let frameLength = length > 0 ? Double(length) : Double(totalFrames)
        let rawStep = elapsedSeconds * abs(rawRate)

        let localFrame: Double
        if isLoop {
            if isPingPong && frameLength > 1 {
                let period = max(frameLength * 2.0 - 2.0, 1.0)
                let p = rawStep.truncatingRemainder(dividingBy: period)
                localFrame = p < frameLength ? p : (period - p)
            } else {
                localFrame = rawStep.truncatingRemainder(dividingBy: max(frameLength, 1.0))
            }
        } else {
            localFrame = min(rawStep, max(frameLength - 1.0, 0.0))
        }

        let directedFrame = isReverse ? max(frameLength - 1.0 - localFrame, 0.0) : localFrame
        let frameIndex = Int(floor(frameStart + directedFrame)) % totalFrames
        let col = frameIndex % cols
        let row = frameIndex / cols
        let repU = 1.0 / Float(cols)
        let repV = 1.0 / Float(rows)
        let offU = Float(col) * repU
        let offV = Float(row) * repV
        return (repU, repV, offU, offV, base.rotation)
    }
}

/// Safe-area insets (viewport points) fed into `UnifiedHudPresentationPolicy.edgePadding` and `hoverLabels`.
struct WorldHudSafeAreaInsets: Equatable {
    var top: Double = 0
    var bottom: Double = 0
    var leading: Double = 0
    var trailing: Double = 0
}

/// Maps Second Life HUD attachment point IDs (`31...38`) to `UnifiedHudPresentationPolicy` anchor coordinates.
enum HudAttachmentAnchor {
    static func anchor(for attachmentPoint: Int) -> (anchorY: Double, anchorZ: Double) {
        switch attachmentPoint {
        case 32: // HUD Top Right
            (-1.0, 1.0)
        case 33: // HUD Top
            (0.0, 1.0)
        case 34: // HUD Top Left
            (1.0, 1.0)
        case 36: // HUD Bottom Left
            (1.0, -1.0)
        case 37: // HUD Bottom
            (0.0, -1.0)
        case 38: // HUD Bottom Right
            (-1.0, -1.0)
        default: // 31 HUD Center 2, 35 HUD Center, or fallback
            (0.0, 0.0)
        }
    }
}

/// One worn multi-prim HUD linkset (root + child prims) in HUD space with precomputed extents.
struct WorldHudLinkset: Equatable {
    var rootLocalId: Int64
    var label: String
    var attachmentPoint: Int
    var anchorY: Double
    var anchorZ: Double
    var prims: [WorldRenderPrim]
    var extents: UnifiedHudPresentationPolicy.Extents
    var excludedPrimCount: Int
    var clampedPrimCount: Int
}

/// Resolved per-frame render & pick plan for one visible HUD linkset.
struct WorldHudRenderLinksetPlan: Equatable {
    var linkset: WorldHudLinkset
    var userScale: Double
    var offsetH: Double
    var offsetV: Double
    var paddingH: Double
    var paddingTop: Double
    var paddingBottom: Double
    var zOffset: Double
    var fitMatrix: [Double]
    var isActiveEdit: Bool
    var texAnimSteps: [UnifiedHudPresentationPolicy.TexAnimStep]
}

/// Region water surface configuration derived from `WaterFogSettings`.
struct WorldWaterSurfaceState: Equatable {
    var waterHeight: Float
    var fogColor: SIMD3<Float>
    var fogDensity: Float
    var blurMultiplier: Float
    var waveDir1: SIMD2<Float>
    var waveDir2: SIMD2<Float>

    init(
        waterHeight: Float = Float(WaterFog.defaultWaterHeight),
        fogColor: SIMD3<Float> = SIMD3<Float>(0.12, 0.34, 0.48),
        fogDensity: Float = 0.08,
        blurMultiplier: Float = 0.04,
        waveDir1: SIMD2<Float> = SIMD2<Float>(1.05, -0.42),
        waveDir2: SIMD2<Float> = SIMD2<Float>(1.10, -0.74)
    ) {
        self.waterHeight = waterHeight
        self.fogColor = fogColor
        self.fogDensity = fogDensity
        self.blurMultiplier = blurMultiplier
        self.waveDir1 = waveDir1
        self.waveDir2 = waveDir2
    }

    init(settings: WaterFogSettings) {
        let r = settings.fogColor.count > 0 ? Float(settings.fogColor[0]) : 0.12
        let g = settings.fogColor.count > 1 ? Float(settings.fogColor[1]) : 0.34
        let b = settings.fogColor.count > 2 ? Float(settings.fogColor[2]) : 0.48
        self.init(
            waterHeight: Float(settings.waterHeight),
            fogColor: SIMD3<Float>(r, g, b),
            fogDensity: Float(settings.fogDensity),
            blurMultiplier: Float(settings.blurMultiplier)
        )
    }

    static let `default` = WorldWaterSurfaceState()
}

/// One marked water prim surface (plus optional finite-box side walls) ready for the Metal water pass.
struct WorldWaterPrimSurface: Equatable, Identifiable {
    var localId: Int64
    var fullId: UUID
    var waterHeight: Float
    /// Flat world-space XY(Z) surface vertices (3 floats per vertex).
    var positions: [Float]
    var indices: [UInt32]
    /// Optional finite-box side wall vertices (3 floats per vertex).
    var wallPositions: [Float]
    var wallIndices: [UInt32]
    var tintColor: SIMD4<Float>
    var fresnelScale: Float
    var fresnelOffset: Float

    var id: UUID { fullId }

    init(
        localId: Int64,
        fullId: UUID,
        waterHeight: Float,
        positions: [Float],
        indices: [UInt32],
        wallPositions: [Float] = [],
        wallIndices: [UInt32] = [],
        tintColor: SIMD4<Float> = SIMD4<Float>(0.14, 0.42, 0.56, 0.78),
        fresnelScale: Float = 0.5,
        fresnelOffset: Float = 0.4
    ) {
        self.localId = localId
        self.fullId = fullId
        self.waterHeight = waterHeight
        self.positions = positions
        self.indices = indices
        self.wallPositions = wallPositions
        self.wallIndices = wallIndices
        self.tintColor = tintColor
        self.fresnelScale = fresnelScale
        self.fresnelOffset = fresnelOffset
    }
}

/// Live animesh root record forwarded from `SessionBridge`.
struct WorldAnimeshRecord: Equatable, Identifiable {
    var objectId: String
    var rootLocalId: Int64
    var rigResolved: Bool
    var sculptKind: PoseRiggedUnifyPolicy.SculptKind
    var jointCount: Int

    var id: String { objectId }

    init(
        objectId: String,
        rootLocalId: Int64,
        rigResolved: Bool = false,
        sculptKind: PoseRiggedUnifyPolicy.SculptKind = .mesh,
        jointCount: Int = 26
    ) {
        self.objectId = objectId
        self.rootLocalId = rootLocalId
        self.rigResolved = rigResolved
        self.sculptKind = sculptKind
        self.jointCount = jointCount
    }
}

/// Composite token capturing all inputs to `SessionBridge.buildLiveSceneSnapshot` so
/// idle 4 Hz sync ticks can return `.unchanged` before calling `session.scene.snapshot()`.
struct WorldLiveSceneSyncToken: Equatable {
    let sessionIdentifier: UInt
    let sceneVersion: Int64
    let animeshCount: Int
    let animeshDigest: Int
    let waterFogSettings: WaterFogSettings
    let waterPrimDrawCount: Int
    let terrainHeights: [Float]
    let lifecycleState: LoginState
    let localTextureRevision: Int

    init(
        sessionIdentifier: UInt,
        sceneVersion: Int64,
        animeshCount: Int,
        animeshDigest: Int,
        waterFogSettings: WaterFogSettings,
        waterPrimDrawCount: Int,
        terrainHeights: [Float],
        lifecycleState: LoginState,
        localTextureRevision: Int = 0
    ) {
        self.sessionIdentifier = sessionIdentifier
        self.sceneVersion = sceneVersion
        self.animeshCount = animeshCount
        self.animeshDigest = animeshDigest
        self.waterFogSettings = waterFogSettings
        self.waterPrimDrawCount = waterPrimDrawCount
        self.terrainHeights = terrainHeights
        self.lifecycleState = lifecycleState
        self.localTextureRevision = localTextureRevision
    }
}

/// Result of polling `SessionBridge` for a live 3D scene snapshot.
enum WorldLiveSceneSnapshotFetchResult: Equatable {
    case updated(WorldLiveSceneSnapshot)
    case unchanged
    case unavailable
}

/// Distinguishes scene-sync-driven accessibility invalidations (throttled to <= 1 Hz)
/// from direct user HUD gestures (which must invalidate VoiceOver immediately).
enum VirtualNodeInvalidationReason: Equatable {
    case sceneSync
    case hudGesture
}

/// Enforces a minimum interval (default 1.0 s / 1 Hz) for scene-driven virtual-node
/// invalidations while allowing direct HUD gesture invalidations through immediately.
struct VirtualNodeInvalidationThrottle {
    static let defaultSceneMinIntervalSeconds: TimeInterval = 1.0

    let sceneMinIntervalSeconds: TimeInterval
    private(set) var lastInvalidationTimestamp: TimeInterval?

    init(sceneMinIntervalSeconds: TimeInterval = defaultSceneMinIntervalSeconds) {
        self.sceneMinIntervalSeconds = sceneMinIntervalSeconds
    }

    /// Returns `true` if the invalidation should be dispatched now, recording `now`.
    mutating func shouldInvalidate(reason: VirtualNodeInvalidationReason, now: TimeInterval) -> Bool {
        switch reason {
        case .hudGesture:
            lastInvalidationTimestamp = now
            return true
        case .sceneSync:
            if let last = lastInvalidationTimestamp, now - last < sceneMinIntervalSeconds {
                return false
            }
            lastInvalidationTimestamp = now
            return true
        }
    }

    mutating func reset() {
        lastInvalidationTimestamp = nil
    }
}

/// Complete live scene snapshot synchronized from `SessionBridge` into `WorldRenderEngine`.
struct WorldLiveSceneSnapshot: Equatable {
    var sceneVersion: Int64
    var isConnected: Bool
    var prims: [WorldRenderPrim]
    var wornHuds: [WorldHudRef]
    var hudPrims: [WorldRenderPrim]
    var hudTextureIds: [Int64: UUID]
    var terrainHeights: [Float]
    var terrainMetadata: WorldTerrainMetadata
    var waterState: WorldWaterSurfaceState
    var waterPrims: [WorldWaterPrimSurface]
    var animeshRecords: [WorldAnimeshRecord]
    var particleEmitters: [WorldParticleEmitterSpec]
    var activeSoundObjectIds: Set<UUID>
    var selfAvatarPosition: SIMD3<Float>?
    var selfAvatarLocalId: Int64?

    init(
        sceneVersion: Int64 = 0,
        isConnected: Bool = true,
        prims: [WorldRenderPrim] = [],
        wornHuds: [WorldHudRef] = [],
        hudPrims: [WorldRenderPrim] = [],
        hudTextureIds: [Int64: UUID] = [:],
        terrainHeights: [Float] = [],
        terrainMetadata: WorldTerrainMetadata = .default,
        waterState: WorldWaterSurfaceState = .default,
        waterPrims: [WorldWaterPrimSurface] = [],
        animeshRecords: [WorldAnimeshRecord] = [],
        particleEmitters: [WorldParticleEmitterSpec] = [],
        activeSoundObjectIds: Set<UUID> = [],
        selfAvatarPosition: SIMD3<Float>? = nil,
        selfAvatarLocalId: Int64? = nil
    ) {
        self.sceneVersion = sceneVersion
        self.isConnected = isConnected
        self.prims = prims
        self.wornHuds = wornHuds
        self.hudPrims = hudPrims
        self.hudTextureIds = hudTextureIds
        self.terrainHeights = terrainHeights
        self.terrainMetadata = terrainMetadata
        self.waterState = waterState
        self.waterPrims = waterPrims
        self.animeshRecords = animeshRecords
        self.particleEmitters = particleEmitters
        self.activeSoundObjectIds = activeSoundObjectIds
        self.selfAvatarPosition = selfAvatarPosition
        self.selfAvatarLocalId = selfAvatarLocalId
    }
}

/// Second Life `PCode` byte constants matching `BuildStudioTextureLogic` and `ObjectUpdate`.
enum PCode {
    static let prim: Int = 9
    static let avatar: Int = 47
    static let grass: Int = 95
    static let newTree: Int = 111
    static let particleSystem: Int = 143
    static let tree: Int = 255

    static func isTree(_ pcode: Int) -> Bool {
        pcode == tree || pcode == newTree
    }

    static func isGrass(_ pcode: Int) -> Bool {
        pcode == grass
    }

    static func isFoliage(_ pcode: Int) -> Bool {
        isTree(pcode) || isGrass(pcode)
    }
}

/// One renderable 3D prim, avatar, or animesh object in the world scene.
struct WorldRenderPrim: Equatable, Identifiable {
    var localId: Int64
    var fullId: UUID?
    var parentId: Int64
    var name: String
    var hoverText: String?
    var hoverTextColor: SIMD3<Float>
    var hoverTextAlpha: Float
    var position: SIMD3<Float>
    var rotation: simd_quatf
    var scale: SIMD3<Float>
    var color: SIMD4<Float>
    var isAvatar: Bool
    var avatarDisplayName: String?
    var avatarUsername: String?
    var isFriend: Bool
    var isScripted: Bool
    var primParams: PrimParams
    var sculptAssetId: UUID?
    var sculptKind: PoseRiggedUnifyPolicy.SculptKind
    var sculptType: Int
    var defaultTextureId: UUID?
    var faceAppearances: [Int: WorldPrimFaceAppearance]
    var textureAnim: WorldPrimTextureAnim?
    var isAnimesh: Bool
    var isSelfAvatar: Bool
    var isWaterPrim: Bool
    var attachmentPoint: Int
    var attachItemId: UUID?
    var attachmentLocalOffset: SIMD3<Float>?
    var hasSkin: Bool
    var isFlying: Bool
    var velocity: SIMD3<Float>
    var flexibleParams: FlexibleParams?
    var isLight: Bool
    var lightParams: LightParams?
    var lightImageParams: LightImageParams?
    var reflectionProbeParams: ReflectionProbeParams?
    var physicalMaterial: Int
    var physicsProperties: BuildStudioPhysicsProperties?
    var clickAction: Int
    var isPhysical: Bool
    var isTouchScripted: Bool
    var hasSound: Bool
    var hasMedia: Bool
    var hasParticles: Bool
    var isMirror: Bool
    var pcode: Int
    var treeSpecies: Int?

    var id: Int64 { localId }
    var isTree: Bool { PCode.isTree(pcode) }
    var isGrass: Bool { PCode.isGrass(pcode) }
    var isFoliage: Bool { PCode.isFoliage(pcode) }

    init(
        localId: Int64,
        name: String,
        hoverText: String? = nil,
        hoverTextColor: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        hoverTextAlpha: Float = 1.0,
        position: SIMD3<Float>,
        rotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
        scale: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        color: SIMD4<Float> = SIMD4<Float>(0.78, 0.76, 0.72, 1.0),
        isAvatar: Bool = false,
        avatarDisplayName: String? = nil,
        avatarUsername: String? = nil,
        isFriend: Bool = false,
        isScripted: Bool = false,
        fullId: UUID? = nil,
        parentId: Int64 = 0,
        primParams: PrimParams = PrimParams(),
        sculptAssetId: UUID? = nil,
        sculptKind: PoseRiggedUnifyPolicy.SculptKind = .none,
        sculptType: Int = 1,
        defaultTextureId: UUID? = nil,
        faceAppearances: [Int: WorldPrimFaceAppearance] = [:],
        textureAnim: WorldPrimTextureAnim? = nil,
        isAnimesh: Bool = false,
        isSelfAvatar: Bool = false,
        isWaterPrim: Bool = false,
        attachmentPoint: Int = 0,
        attachItemId: UUID? = nil,
        attachmentLocalOffset: SIMD3<Float>? = nil,
        hasSkin: Bool = false,
        isFlying: Bool = false,
        velocity: SIMD3<Float> = SIMD3<Float>(0, 0, 0),
        flexibleParams: FlexibleParams? = nil,
        isLight: Bool = false,
        lightParams: LightParams? = nil,
        lightImageParams: LightImageParams? = nil,
        reflectionProbeParams: ReflectionProbeParams? = nil,
        physicalMaterial: Int = BuildStudioPhysicalMaterial.wood.rawValue,
        physicsProperties: BuildStudioPhysicsProperties? = nil,
        clickAction: Int = 0,
        isPhysical: Bool = false,
        isTouchScripted: Bool = false,
        hasSound: Bool = false,
        hasMedia: Bool = false,
        hasParticles: Bool = false,
        isMirror: Bool = false,
        pcode: Int = PCode.prim,
        treeSpecies: Int? = nil
    ) {
        self.localId = localId
        self.fullId = fullId
        self.parentId = parentId
        self.name = name
        self.hoverText = hoverText
        self.hoverTextColor = hoverTextColor
        self.hoverTextAlpha = hoverTextAlpha
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.color = color
        self.isAvatar = isAvatar
        self.avatarDisplayName = avatarDisplayName
        self.avatarUsername = avatarUsername
        self.isFriend = isFriend
        self.isScripted = isScripted
        self.primParams = primParams
        self.sculptAssetId = sculptAssetId
        self.sculptKind = sculptKind
        self.sculptType = sculptType
        self.defaultTextureId = defaultTextureId
        self.faceAppearances = faceAppearances
        self.textureAnim = textureAnim
        self.isAnimesh = isAnimesh
        self.isSelfAvatar = isSelfAvatar
        self.isWaterPrim = isWaterPrim
        self.attachmentPoint = attachmentPoint
        self.attachItemId = attachItemId
        self.attachmentLocalOffset = attachmentLocalOffset
        self.hasSkin = hasSkin
        self.isFlying = isFlying
        self.velocity = velocity
        self.flexibleParams = flexibleParams
        self.isLight = isLight || lightParams != nil
        self.lightParams = lightParams
        self.lightImageParams = lightImageParams
        self.reflectionProbeParams = reflectionProbeParams
        self.physicalMaterial = physicalMaterial
        self.physicsProperties = physicsProperties
        self.clickAction = clickAction
        self.isPhysical = isPhysical
        self.isTouchScripted = isTouchScripted
        self.hasSound = hasSound
        self.hasMedia = hasMedia
        self.hasParticles = hasParticles
        self.isMirror = isMirror
        self.pcode = isAvatar && pcode == PCode.prim ? PCode.avatar : pcode
        self.treeSpecies = treeSpecies
    }

    /// Resolve texture appearance for a specific face index.
    func appearance(forFace faceIndex: Int) -> WorldPrimFaceAppearance {
        if let explicit = faceAppearances[faceIndex] {
            return explicit
        }
        return WorldPrimFaceAppearance(
            faceIndex: faceIndex,
            textureId: defaultTextureId,
            color: color
        )
    }

    /// Resolve BoM baked texture appearance for a classic avatar channel TE slot
    /// (head 8, upper 9, lower 10, eyes 11, skirt 19, hair 20), falling back to
    /// legacy unbaked wearable slots (`AvatarTextureSlots.fallbackSlots`) before
    /// `defaultTextureId` or `AvatarTextureSlotRegistryPolicy.unresolvedFaceTexture`.
    func bakedAppearance(forChannelSlot slot: Int) -> WorldPrimFaceAppearance {
        if let explicit = faceAppearances[slot] {
            return explicit
        }
        if let fallbacks = AvatarTextureSlots.fallbackSlots[slot] {
            for fallbackSlot in fallbacks {
                if let fallback = faceAppearances[fallbackSlot], fallback.textureId != nil {
                    var copy = fallback
                    copy.faceIndex = slot
                    return copy
                }
            }
        }
        if let channel = BakedTextureChannel.allCases.first(where: { $0.teSlot == slot }),
           let unresolved = AvatarTextureSlotRegistryPolicy.unresolvedFaceTexture(
               channel: channel,
               hasSkirt: false
           ) {
            return WorldPrimFaceAppearance(
                faceIndex: slot,
                textureId: unresolved,
                color: SIMD4<Float>(1, 1, 1, 1)
            )
        }
        return WorldPrimFaceAppearance(
            faceIndex: slot,
            textureId: defaultTextureId,
            color: defaultTextureId != nil ? SIMD4<Float>(1, 1, 1, 1) : color
        )
    }
}

/// Result of picking a 3D scene object or worn HUD prim.
struct WorldPickResult: Equatable {
    var localId: Int64
    var fullId: UUID?
    var label: String
    var isHudPrim: Bool
    var isAvatar: Bool
    var isScripted: Bool
    var isAnimesh: Bool
    var hoverText: String?
    var face: Int
    var uv: SIMD2<Float>
    var st: SIMD2<Float>
    var worldPosition: SIMD3<Float>
    var distanceMeters: Float
    var clickAction: Int
    var hudRootLocalId: Int64?
    var hudTouchPosition: SIMD3<Float>?

    var resolvedClickAction: WorldClickAction {
        WorldClickAction.fromWireValue(clickAction)
    }

    init(
        localId: Int64,
        fullId: UUID? = nil,
        label: String,
        isHudPrim: Bool,
        isAvatar: Bool,
        isScripted: Bool = false,
        isAnimesh: Bool = false,
        hoverText: String? = nil,
        face: Int,
        uv: SIMD2<Float>,
        st: SIMD2<Float>,
        worldPosition: SIMD3<Float>,
        distanceMeters: Float,
        clickAction: Int = 0,
        hudRootLocalId: Int64? = nil,
        hudTouchPosition: SIMD3<Float>? = nil
    ) {
        self.localId = localId
        self.fullId = fullId
        self.label = label
        self.isHudPrim = isHudPrim
        self.isAvatar = isAvatar
        self.isScripted = isScripted
        self.isAnimesh = isAnimesh
        self.hoverText = hoverText
        self.face = face
        self.uv = uv
        self.st = st
        self.worldPosition = worldPosition
        self.distanceMeters = distanceMeters
        self.clickAction = clickAction
        self.hudRootLocalId = hudRootLocalId
        self.hudTouchPosition = hudTouchPosition
    }
}

/// Pure-Swift worn HUD layout state matching `WorldHudLayoutLimits`
/// (scale clamped [0.4, 1.9], offset clamped ±1.5, reset on HUD selection change).
struct WorldHudLayoutState: Equatable {
    static let userHudHiddenDefaultsKey = "linkpoint.world.hideWornHuds"
    static let scaleMin: Float = 0.4
    static let scaleMax: Float = 1.9
    static let offsetMax: Float = 1.5

    var wornHuds: [WorldHudRef] = []
    var displayedHudId: Int64?
    var showAllHuds: Bool = false
    var suppressedForSnapshot: Bool = false
    /// RLVa `@showhud=n` suppression (cycle 723 contract, session
    /// 1472 host): hides worn HUDs without mutating the durable
    /// displayed/show-all/scale state, so lifting the restriction
    /// restores exactly what was shown.
    var suppressedByRlva: Bool = false
    /// Resident-driven live HUD hide toggle (`Hide HUDs` / `Option+Shift+H`):
    /// hides worn HUDs non-destructively without mutating `displayedHudId`,
    /// `showAllHuds`, or layout scale/pan, independent of snapshot and RLVa suppression.
    var suppressedByUser: Bool = false
    /// Mouselook suppression (mirror cycle 905,
    /// Android PR #3003): worn HUDs hide in
    /// first-person mouselook unless the Controls
    /// show_huds_in_mouselook toggle is on, without
    /// mutating displayed/show-all/layout state.
    var suppressedByMouselook: Bool = false
    var scale: Float = 1.0
    var offsetX: Float = 0.0
    var offsetY: Float = 0.0

    var displayedHud: WorldHudRef? {
        guard let displayedHudId else { return nil }
        return wornHuds.first { $0.localId == displayedHudId }
    }

    /// Root local IDs of all currently visible worn HUDs, honoring single-HUD focus,
    /// Firestorm-style Show All HUDs mode, snapshot capture suppression,
    /// RLVa `@showhud=n` suppression, and user live hide toggle.
    var visibleHudRootIds: Set<Int64> {
        guard !suppressedForSnapshot, !suppressedByRlva, !suppressedByUser, !suppressedByMouselook else { return [] }
        if let displayedHudId, wornHuds.contains(where: { $0.localId == displayedHudId }) {
            return [displayedHudId]
        }
        if showAllHuds {
            return Set(wornHuds.map(\.localId))
        }
        return []
    }

    var hasVisibleHuds: Bool {
        !visibleHudRootIds.isEmpty
    }

    mutating func adjustScale(delta: Float) {
        scale = Self.clampedScale(scale + delta)
    }

    mutating func multiplyScale(by factor: Float) {
        guard factor.isFinite && factor > 0 else { return }
        scale = Self.clampedScale(scale * factor)
    }

    mutating func pan(deltaX: Float, deltaY: Float) {
        offsetX = Self.clampedOffset(offsetX + deltaX)
        offsetY = Self.clampedOffset(offsetY + deltaY)
    }

    mutating func resetLayout() {
        scale = 1.0
        offsetX = 0.0
        offsetY = 0.0
    }

    /// Selecting a different HUD resets scale and pan (spec S18 / V12).
    mutating func selectHud(localId: Int64?) {
        showAllHuds = false
        if displayedHudId != localId {
            displayedHudId = localId
            resetLayout()
        }
    }

    /// Toggle Firestorm-style Show All HUD Attachments mode.
    mutating func setShowAllHuds(_ show: Bool) {
        if showAllHuds != show {
            showAllHuds = show
            if show {
                displayedHudId = nil
                resetLayout()
            }
        } else if show && displayedHudId != nil {
            displayedHudId = nil
            resetLayout()
        }
    }

    /// Project a HUD-space point ([-0.5, 0.5] in x/y) into viewport points
    /// (UIKit top-left origin, y down).
    func projectHudPoint(
        _ hudPoint: SIMD3<Float>,
        viewportWidth: Float,
        viewportHeight: Float
    ) -> SIMD2<Float> {
        let baseHalf = min(viewportWidth, viewportHeight) * 0.28 * scale
        let cx = viewportWidth * 0.5 + offsetX * viewportWidth * 0.25
        let cy = viewportHeight * 0.5 + offsetY * viewportHeight * 0.25
        let px = cx + hudPoint.x * baseHalf * 2.0
        let py = cy - hudPoint.y * baseHalf * 2.0
        return SIMD2<Float>(px, py)
    }

    static func clampedScale(_ value: Float) -> Float {
        min(max(value, scaleMin), scaleMax)
    }

    static func clampedOffset(_ value: Float) -> Float {
        min(max(value, -offsetMax), offsetMax)
    }
}

/// Sky gradient & sun configuration for the world renderer.
struct WorldSkyConfig: Equatable, Sendable {
    var zenithColor: SIMD4<Float> = SIMD4<Float>(0.14, 0.34, 0.68, 1.0)
    var horizonColor: SIMD4<Float> = SIMD4<Float>(0.68, 0.82, 0.94, 1.0)
    var groundColor: SIMD4<Float> = SIMD4<Float>(0.24, 0.32, 0.26, 1.0)
    var sunDirection: SIMD3<Float> = simd_normalize(SIMD3<Float>(0.45, 0.35, 0.82))
    var sunColor: SIMD3<Float> = SIMD3<Float>(1.0, 0.96, 0.86)
    var ambientColor: SIMD3<Float> = SIMD3<Float>(0.34, 0.38, 0.44)
    var sunIntensityLux: Float = 95_000.0
    var iblIntensity: Float = 30_000.0
    var hazeHorizon: Float = 0.18
    var starBrightness: Float = 0.0
}

/// Platform-agnostic resolved EEP atmosphere snapshot shared across Filament,
/// Metal (Second Life Z-up), and visionOS RealityKit (Y-up) renderers.
struct ResolvedEepSkyState: Equatable, Sendable {
    var presetLabel: String
    var sunAzimuthDegrees: Float
    var sunElevationDegrees: Float
    /// Unit vector in Second Life Z-up space pointing from origin toward the sun.
    var sunDirectionSL: SIMD3<Float>
    /// Unit vector in RealityKit Y-up space pointing from origin toward the sun.
    var sunDirectionRealityKit: SIMD3<Float>
    var sunColor: SIMD3<Float>
    var sunIntensityLux: Float
    var ambientColor: SIMD3<Float>
    var horizonColor: SIMD3<Float>
    var zenithColor: SIMD3<Float>
    var groundColor: SIMD3<Float>
    var waterTint: SIMD3<Float>
    var iblIntensityExponent: Float
    var iblIntensity: Float
    var hazeHorizon: Float
    var starBrightness: Float

    /// Converts this resolved sky state into a Z-up `WorldSkyConfig` consumed
    /// by `FilamentWorldRenderEngine` and `MetalWorldRenderer`.
    var worldSkyConfig: WorldSkyConfig {
        WorldSkyConfig(
            zenithColor: SIMD4<Float>(zenithColor.x, zenithColor.y, zenithColor.z, 1.0),
            horizonColor: SIMD4<Float>(horizonColor.x, horizonColor.y, horizonColor.z, 1.0),
            groundColor: SIMD4<Float>(groundColor.x, groundColor.y, groundColor.z, 1.0),
            sunDirection: sunDirectionSL,
            sunColor: sunColor,
            ambientColor: ambientColor,
            sunIntensityLux: sunIntensityLux,
            iblIntensity: iblIntensity,
            hazeHorizon: hazeHorizon,
            starBrightness: starBrightness
        )
    }
}

/// Single cross-platform source of truth for resolving local EEP sky previews,
/// Quick-Prefs sky presets, and region baseline atmosphere across iOS, macOS,
/// and visionOS.
enum EepSkyResolver {
    /// Resolves active EEP environment lighting with deterministic precedence:
    /// active `eepPreview` > non-`.region` `skyPreset` > region baseline.
    static func resolve(
        skyPreset: QuickSkyPreset,
        eepPreview: EepLocalPreviewPayload?,
        waterSettings: WaterFogSettings = .default
    ) -> ResolvedEepSkyState {
        let presetLabel: String
        let azimuthDeg: Float
        let elevationDeg: Float
        let sunColor: SIMD3<Float>
        let ambientColor: SIMD3<Float>
        let horizonColor: SIMD3<Float>
        let zenithColor: SIMD3<Float>
        let hazeHorizon: Float
        let starBrightness: Float
        let probeAmbiance: Float

        if let preview = eepPreview {
            let sky = preview.sky.clamped()
            presetLabel = preview.assetName.isEmpty ? "EEP Preview" : preview.assetName
            azimuthDeg = sky.sunAzimuth
            elevationDeg = sky.sunElevation
            sunColor = SIMD3<Float>(
                clampUnit(sky.sunlightR),
                clampUnit(sky.sunlightG),
                clampUnit(sky.sunlightB)
            )
            let ambientScalar = clampUnit(sky.ambientLevel)
            horizonColor = SIMD3<Float>(
                clampUnit(sky.blueHorizonR),
                clampUnit(sky.blueHorizonG),
                clampUnit(sky.blueHorizonB)
            )
            zenithColor = SIMD3<Float>(
                clampUnit(sky.blueHorizonR * 0.48),
                clampUnit(sky.blueHorizonG * 0.68),
                clampUnit(min(sky.blueHorizonB * 1.05, 1.0))
            )
            ambientColor = SIMD3<Float>(
                clampUnit(ambientScalar * (0.72 + horizonColor.x * 0.28)),
                clampUnit(ambientScalar * (0.72 + horizonColor.y * 0.28)),
                clampUnit(ambientScalar * (0.72 + horizonColor.z * 0.28))
            )
            hazeHorizon = clampUnit(sky.hazeHorizon)
            starBrightness = max(sky.starBrightness, 0.0)
            probeAmbiance = max(sky.probeAmbiance, 0.0)
        } else if skyPreset != .region,
                  let az = skyPreset.azimuthDegrees,
                  let el = skyPreset.elevationDegrees,
                  let sun = skyPreset.sunlightRGB,
                  let amb = skyPreset.ambientRGB,
                  let horizon = skyPreset.blueHorizonRGB,
                  let density = skyPreset.blueDensityRGB {
            presetLabel = skyPreset.label
            azimuthDeg = Float(az)
            elevationDeg = Float(el)
            sunColor = SIMD3<Float>(Float(sun.0), Float(sun.1), Float(sun.2))
            ambientColor = SIMD3<Float>(Float(amb.0), Float(amb.1), Float(amb.2))
            horizonColor = SIMD3<Float>(Float(horizon.0), Float(horizon.1), Float(horizon.2))
            zenithColor = SIMD3<Float>(Float(density.0), Float(density.1), Float(density.2))
            hazeHorizon = Float(skyPreset.hazeHorizon ?? 0.19)
            starBrightness = Float(skyPreset.starBrightness ?? 0.0)
            probeAmbiance = 0.55
        } else {
            // Default region atmosphere (midday-balanced Second Life sky).
            presetLabel = skyPreset.label
            azimuthDeg = 20.0
            elevationDeg = 58.0
            sunColor = SIMD3<Float>(0.95, 0.96, 1.00)
            ambientColor = SIMD3<Float>(0.34, 0.38, 0.44)
            horizonColor = SIMD3<Float>(0.48, 0.60, 0.80)
            zenithColor = SIMD3<Float>(0.22, 0.46, 0.82)
            hazeHorizon = 0.18
            starBrightness = 0.0
            probeAmbiance = 0.50
        }

        let sunDirSL = sunDirectionInSecondLife(
            azimuthDegrees: azimuthDeg,
            elevationDegrees: elevationDeg
        )
        let sunDirRK = sunDirectionInRealityKit(
            azimuthDegrees: azimuthDeg,
            elevationDegrees: elevationDeg
        )
        let elevationFactor = max(sin(elevationDeg * Float.pi / 180.0), 0.0)
        let sunLuminance = sunColor.x * 0.2126 + sunColor.y * 0.7152 + sunColor.z * 0.0722
        let sunIntensityLux: Float
        if elevationDeg >= -4.0 {
            let twilightRamp = min(max((elevationDeg + 4.0) / 14.0, 0.05), 1.0)
            sunIntensityLux = max(800.0, (14_000.0 + 46_000.0 * elevationFactor) * sunLuminance * twilightRamp)
        } else {
            // Nighttime moonlight fallback so PBR materials remain legible.
            sunIntensityLux = max(650.0, 3_500.0 * sunLuminance)
        }

        let ambientLuminance = ambientColor.x * 0.2126 + ambientColor.y * 0.7152 + ambientColor.z * 0.0722
        let iblIntensityExponent = min(max((ambientLuminance * 1.4 + probeAmbiance * 0.6) - 0.55, -0.8), 1.2)
        let rawIblIntensity = 30_000.0 * pow(2.0, iblIntensityExponent)
        let scaledIblIntensity = elevationDeg < -4.0 ? rawIblIntensity * 0.45 : rawIblIntensity
        let iblIntensity = min(max(scaledIblIntensity, 4_500.0), 65_000.0)

        let waterFogR = waterSettings.fogColor.indices.contains(0) ? Float(waterSettings.fogColor[0]) : 0.015
        let waterFogG = waterSettings.fogColor.indices.contains(1) ? Float(waterSettings.fogColor[1]) : 0.149
        let waterFogB = waterSettings.fogColor.indices.contains(2) ? Float(waterSettings.fogColor[2]) : 0.251
        let waterTint = SIMD3<Float>(
            clampUnit(waterFogR * 0.55 + horizonColor.x * 0.45),
            clampUnit(waterFogG * 0.55 + horizonColor.y * 0.45),
            clampUnit(waterFogB * 0.55 + horizonColor.z * 0.45)
        )
        let groundColor = SIMD3<Float>(
            clampUnit(ambientColor.x * 0.55 + 0.06),
            clampUnit(ambientColor.y * 0.60 + 0.07),
            clampUnit(ambientColor.z * 0.50 + 0.06)
        )

        return ResolvedEepSkyState(
            presetLabel: presetLabel,
            sunAzimuthDegrees: azimuthDeg,
            sunElevationDegrees: elevationDeg,
            sunDirectionSL: sunDirSL,
            sunDirectionRealityKit: sunDirRK,
            sunColor: sunColor,
            sunIntensityLux: sunIntensityLux,
            ambientColor: ambientColor,
            horizonColor: horizonColor,
            zenithColor: zenithColor,
            groundColor: groundColor,
            waterTint: waterTint,
            iblIntensityExponent: iblIntensityExponent,
            iblIntensity: iblIntensity,
            hazeHorizon: hazeHorizon,
            starBrightness: starBrightness
        )
    }

    /// Converts Second Life azimuth/elevation angles (Z-up) into a normalized
    /// Second Life Z-up direction vector pointing toward the sun.
    static func sunDirectionInSecondLife(
        azimuthDegrees: Float,
        elevationDegrees: Float
    ) -> SIMD3<Float> {
        let azRad = azimuthDegrees * Float.pi / 180.0
        let elRad = elevationDegrees * Float.pi / 180.0
        let cosEl = cos(elRad)
        let slDir = SIMD3<Float>(
            cosEl * cos(azRad),
            cosEl * sin(azRad),
            sin(elRad)
        )
        let len = simd_length(slDir)
        return len > 1e-5 ? (slDir / len) : SIMD3<Float>(0, 0, 1)
    }

    /// Converts Second Life azimuth/elevation angles (Z-up) into a normalized
    /// RealityKit Y-up direction vector pointing toward the sun.
    static func sunDirectionInRealityKit(
        azimuthDegrees: Float,
        elevationDegrees: Float
    ) -> SIMD3<Float> {
        let slDir = sunDirectionInSecondLife(
            azimuthDegrees: azimuthDegrees,
            elevationDegrees: elevationDegrees
        )
        // SL (x, y, z) -> RealityKit (x, z, -y)
        let rkDir = SIMD3<Float>(slDir.x, slDir.z, -slDir.y)
        let len = simd_length(rkDir)
        return len > 1e-5 ? (rkDir / len) : SIMD3<Float>(0, 1, 0)
    }

    private static func clampUnit(_ value: Float) -> Float {
        min(max(value, 0.0), 1.0)
    }
}

// MARK: - WorldRenderEngine protocol (Requirement 1)

/// Backend-agnostic 3D world rendering contract (trunk `WorldRenderEngine.kt`).
/// Both the native MetalKit `.metalReduced` engine and a future Filament Metal
/// engine conform to this protocol so app-shell views (`WorldViewportHostView`,
/// `LinkpointApp`, `AppContentDispatcher`) remain backend-agnostic.
protocol WorldRenderEngine: AnyObject {
    var backend: RenderBackend { get }
    var engineLabel: String { get }
    var isRunning: Bool { get }

    var cameraState: CameraRigCouplingState { get set }
    var avatarPosition: SIMD3<Float> { get set }
    var avatarYaw: Float { get set }
    var hoverHeight: Float { get set }
    var isFlying: Bool { get set }
    var fovDegrees: Float { get set }
    var disableCameraConstraints: Bool { get set }

    var hudLayout: WorldHudLayoutState { get }
    var hudVisibilityState: UnifiedHudPresentationPolicy.VisibilityState { get }
    var hudLinksets: [WorldHudLinkset] { get }
    var hudSafeAreaInsets: WorldHudSafeAreaInsets { get set }
    var stereoPreviewEnabled: Bool { get set }
    var hudOverlayRevision: UInt64 { get }
    var hasVisibleHuds: Bool { get }
    var nameTagSettings: WorldBillboardLabelSettings { get set }
    /// Session 1788: live Privacy Shield effective state
    /// fed by the host; gates billboard labels through
    /// effectiveNameTagSettings without mutating the
    /// saved nameTagSettings.
    var privacyShieldActive: Bool { get set }
    /// Session 1789: live RLVa @shownames/@shownametags
    /// gate fed by the host; suppresses billboard name
    /// tags through effectiveNameTagSettings without
    /// mutating the saved nameTagSettings.
    var rlvaHideNames: Bool { get set }
    /// Session 1792: live RLVa @recvchat gate fed
    /// by the host; suppresses overhead chat
    /// bubbles through effectiveNameTagSettings
    /// (c937) without mutating saved settings.
    var rlvaCanReceiveChat: Bool { get set }
    var effectiveNameTagSettings: WorldBillboardLabelSettings { get }
    var hasVisibleInWorldLabels: Bool { get }
    /// Session 1793: overhead chat-bubble feed.
    /// The host records local-chat utterances;
    /// the overlay renderer snapshots them under
    /// effectiveNameTagSettings each frame.
    /// Default conformers record nothing and
    /// snapshot empty (bubble surface absent).
    func recordOverheadChat(
        _ utterance: OverheadChatUtterance
    )
    func overheadChatSnapshot(
        nowMs: Int64
    ) -> [UUID: [OverheadChatUtterance]]
    /// Mirror cycle 939: drop recorded bubbles whose
    /// speaker/owner the host now reports muted.
    func purgeMutedOverheadChat(
        _ isMuted: (UUID, String, UUID?) -> Bool
    )
    var resourcePool: SharedRenderResourcePool { get }
    var skyConfig: WorldSkyConfig { get set }
    var scenePrims: [WorldRenderPrim] { get }
    var hudPrims: [WorldRenderPrim] { get }
    var hasLiveSceneSnapshot: Bool { get }
    var terrainHeights: [Float] { get }
    var waterState: WorldWaterSurfaceState { get }
    var waterPrims: [WorldWaterPrimSurface] { get }
    var animeshRecords: [WorldAnimeshRecord] { get }
    var hudTextureIds: [Int64: UUID] { get }
    var selfPoserOverrides: PoseRiggedUnifyPolicy.SelfPoserOverrides { get }
    var selfShapePreviewVisualParams: [UInt8]? { get }
    var textureFetchSource: TextureFetchSource? { get set }
    var meshSupply: WaterPrimMeshSupply? { get set }
    var cameraPose: WorldEngineCameraPose { get }
    var diagnosticsSnapshot: SceneDiagnosticsSnapshot { get }

    /// Start or resume the render loop.
    func start()
    /// Pause rendering and retire the window swapchain before iOS suspends.
    func pauseForBackground()
    /// Force a local self-avatar skeleton reset and re-skin pass.
    func forceSelfSkeletonReskin()
    /// Recreate the window swapchain and resume rendering on foreground return.
    func resumeFromBackground()
    /// Bounded final teardown (must complete within the 1.2 s flush budget).
    func tearDown()

    /// Single-finger drag in viewport points: pans HUD when shown, else orbits/pans camera.
    func handleWorldDrag(deltaX: Float, deltaY: Float)
    /// Desktop pointer orbit drag (Option-drag or right-drag): orbits camera directly without turning avatar.
    func handleDesktopOrbit(deltaX: Float, deltaY: Float)
    /// Desktop pointer pan drag (middle-drag or Command-Option-drag): pans camera directly.
    func handleDesktopPan(deltaX: Float, deltaY: Float)
    /// Two-finger pinch scale ratio: scales HUD when shown, else adjusts camera distance.
    func handlePinchScale(_ scaleFactor: Float)
    /// Zoom camera by metres (positive = zoom out, negative = zoom in).
    func zoomCamera(deltaMeters: Float)
    /// Orbit camera yaw by radians (used by D-pad/key turn pulses).
    func orbitByYaw(_ radians: Float)
    /// Cycle camera mode (`follow` -> `freeOrbit` -> `cameraPan` -> `mouselook` -> `follow`).
    func cycleCameraMode()
    /// Switch camera directly to a specific `CameraRigMode`.
    func setCameraMode(_ mode: CameraRigMode)
    /// Snap camera to a deterministic preset relative to avatar yaw.
    func snapCamera(preset: CameraSnapPreset)
    /// Frame and zoom the orbit camera cleanly onto a world-space focus point,
    /// honoring optional RLVa camera distance floor/ceiling bounds.
    func focusCamera(
        on target: SIMD3<Float>,
        distanceMeters: Float?,
        minDistanceLimit: Float?,
        maxDistanceLimit: Float?
    )
    /// Focus camera in `.freeOrbit` mode on a world-space coordinate.
    func focusOnWorldPoint(_ target: SIMD3<Float>)
    /// Clear any active entity focus target when switching regions.
    func clearFocusTargetForRegionChange()
    /// Focus camera in `.freeOrbit` on a world-space target at a close viewing distance.
    func focusOn(target: SIMD3<Float>, distance: Float)
    /// Reset camera to default follow framing behind the avatar.
    func resetCamera()
    /// Apply live RLVa `@camdistmin`/`@camdistmax`/`@camzoommin`/`@camzoommax` bounds
    /// and immediately re-clamp active camera distance and mouselook eligibility.
    func setRlvaCameraDistanceLimits(minMeters: Float?, maxMeters: Float?)

    /// Step worn HUD scale by `delta`, clamped to [0.4, 1.9].
    func adjustHudScale(delta: Float)
    /// Reset worn HUD scale to 1.0 and offset to (0, 0).
    func resetHudLayout()
    /// Select a worn HUD by local id, or nil to hide.
    func selectHud(localId: Int64?)
    /// Promote an already-visible worn HUD to the front visual and pick layer.
    func bringHudToFront(localId: Int64)
    /// Explicitly show or hide a worn HUD by root local id.
    func setHudVisible(localId: Int64, visible: Bool)
    /// Compute per-HUD render & pick plans for all currently visible multi-prim HUD linksets.
    func visibleHudRenderPlans(
        viewportSize: SIMD2<Float>,
        elapsedSeconds: Double
    ) -> [WorldHudRenderLinksetPlan]
    /// Compute projected hovertext labels for all currently visible HUD prims inside safe-area bounds.
    func projectedHudHoverLabels(viewportSize: SIMD2<Float>) -> [UnifiedHudPresentationPolicy.HoverLabel]
    /// Compute projected 3D in-world avatar name tags and non-HUD object hover text labels.
    func projectedWorldLabels(
        viewportSize: SIMD2<Float>,
        settings: WorldOverlayLabelSettings
    ) -> [WorldProjectedLabel]
    /// Temporarily suppress all visible HUDs for snapshot capture.
    func suppressHudsTemporarilyForSnapshot() -> UnifiedHudPresentationPolicy.SuppressionToken
    /// Restore HUD visibility after snapshot capture using a generation-bound token.
    @discardableResult
    func restoreHudsAfterSnapshot(
        _ token: UnifiedHudPresentationPolicy.SuppressionToken
    ) -> UnifiedHudPresentationPolicy.RestoreOutcome
    /// Invalidate any in-flight snapshot suppression token when backgrounding.
    func invalidateHudSuppressionForBackground()
    /// Toggle Firestorm-style Show All HUD Attachments mode.
    func setShowAllHuds(_ show: Bool)
    /// Temporarily suppress HUD rendering and picking during snapshot capture.
    func setHudSuppressedForSnapshot(_ suppressed: Bool)
    /// Suppress worn-HUD rendering and picking while RLVa
    /// `@showhud=n` holds, without mutating durable HUD
    /// visibility/layout state.
    func setHudSuppressedByRlva(_ suppressed: Bool)
    /// Suppress worn-HUD rendering and picking while the resident's
    /// live Hide HUDs toggle is active, without mutating durable HUD
    /// visibility/layout state.
    func setHudSuppressedByUser(_ suppressed: Bool)
    /// Suppress worn-HUD rendering and picking in
    /// mouselook while show_huds_in_mouselook is
    /// off (mirror cycle 905), without mutating
    /// durable HUD visibility/layout state.
    func setHudSuppressedByMouselook(_ suppressed: Bool)

    /// Advance avatar position/heading from the movement locomotion snapshot.
    func updateMovementStep(locomotion: MovementLocomotionState, dt: Float)
    /// Synchronize live scene prims and worn HUDs from the session.
    func syncScene(prims: [WorldRenderPrim], wornHuds: [WorldHudRef])
    /// Synchronize a full live session snapshot (prims, HUDs, terrain, water, animesh).
    func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot)
    /// Apply live graphics quality settings (SSAO, SSR, anti-aliasing, shadows, glow, draw distance)
    /// to the active renderer without recreating the engine.
    func applyGraphicsSettings(_ snapshot: GraphicsQualitySnapshot)
    /// Update live Highlight Transparent and six-category Beacons overlay state without rebuilding the scene.
    func updateInspectionOverlays(
        highlightTransparent: Bool,
        beacons: BeaconOverlaySettings
    )
    /// Update local self-avatar bone rotation overrides (never applied to remote avatars or Animesh).
    func updateSelfPoserOverrides(_ overrides: [String: PoserQuat])
    /// Update per-avatar JellyDoll render overrides (`Always Render` / `Do Not Render`).
    func updateAvatarRenderOverrides(_ overrides: [UUID: AvatarRenderSetting])
    /// Update the always-show-friends ARC exemption (Android
    /// `always_show_friends`, default off).
    func updateAlwaysShowFriends(_ enabled: Bool)
    /// Update draft 249-byte `visualParams` for live self-avatar shape preview (`nil` restores worn shape).
    func updateSelfShapePreview(visualParams: [UInt8]?)
    /// Update live Depth of Field / cinematic look state (gated by `ThermalHeadroomPolicy.depthOfFieldAllowed`).
    func updateCinematicLook(_ look: ResolvedCinematicLook)
    /// Whether the 3D world simulation clock is currently paused for Freeze Frame photography.
    var isFreezeFrameActive: Bool { get }
    /// Pause or resume 3D world simulation clocks while keeping camera, lighting, and post-FX live.
    func setFreezeFrame(_ frozen: Bool)
    /// Throttled callback invoked when the active DoF focus distance changes (meters).
    var onLiveDofFocusDistanceChanged: ((Double) -> Void)? { get set }
    /// Update client-only Phototools studio light state (merged into local punctual lights without region edits).
    func updateStudioLight(_ state: StudioLightState)
    /// Ray-pick at a viewport point (top-left origin, points).
    func pickObject(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldPickResult?
    /// Active 3D transform gizmo state rendered in the viewport.
    var gizmoState: WorldGizmoState { get set }
    /// Ray-pick an interactive 3D gizmo handle at a viewport point.
    func pickGizmoAxis(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldGizmoAxis?
    /// Ray-pick an interactive 3D align handle when `gizmoState.mode == .align`.
    func pickGizmoAlignHandle(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldGizmoAlignHandle?
    /// Apply an optimistic local transform to a scene prim while dragging a 3D gizmo.
    func applyOptimisticPrimTransform(
        localId: Int64,
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: SIMD3<Float>
    )
    /// Apply an optimistic `BuildStudioObjectTransform` (respecting `.region` vs `.attachmentLocal`).
    func applyOptimisticPrimTransform(
        localId: Int64,
        transform: BuildStudioObjectTransform
    )
    /// Resolve a world-space terrain/parcel rez point from a viewport tap.
    func pickTerrainPoint(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> SIMD3<Float>
    /// Evict only the specified texture UUIDs from resident GPU textures and the
    /// shared texture pool without flushing unrelated scene textures.
    func evictTextures(_ ids: Set<UUID>)
    /// Evict all synthetic local textures from resident GPU textures and the
    /// shared texture pool (called on region change, logout, or disconnect).
    func evictLocalTextures()
    /// Optimistically update a single prim face's displayed texture UUID locally
    /// (for zero-cost local texture preview or revert) without sending packets.
    func applyLocalFaceTextureOverride(localId: Int64, faceIndex: Int, textureId: UUID)
    /// Render a clean 3D frame offscreen at the requested pixel dimensions without
    /// altering live viewport swapchain state. Returns `nil` when unsupported or unavailable.
    func captureOffscreenSnapshot(
        request: SnapshotOffscreenCaptureRequest
    ) async -> SnapshotOffscreenFrame?
}

extension WorldRenderEngine {
    func recordOverheadChat(
        _ utterance: OverheadChatUtterance
    ) {
        _ = utterance
    }

    func overheadChatSnapshot(
        nowMs: Int64
    ) -> [UUID: [OverheadChatUtterance]] {
        _ = nowMs
        return [:]
    }

    func purgeMutedOverheadChat(
        _ isMuted: (UUID, String, UUID?) -> Bool
    ) {
        _ = isMuted
    }

    func evictTextures(_ ids: Set<UUID>) {
        _ = resourcePool.evictTextures(ids)
    }

    func evictLocalTextures() {
        _ = resourcePool.evictLocalTextures()
    }

    func applyLocalFaceTextureOverride(localId: Int64, faceIndex: Int, textureId: UUID) {
        _ = (localId, faceIndex, textureId)
    }

    func pickGizmoAlignHandle(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldGizmoAlignHandle? {
        _ = point
        _ = viewportSize
        return nil
    }

    func updateAvatarRenderOverrides(_ overrides: [UUID: AvatarRenderSetting]) {
        _ = overrides
    }

    func updateAlwaysShowFriends(_ enabled: Bool) {
        _ = enabled
    }

    func captureOffscreenSnapshot(
        request: SnapshotOffscreenCaptureRequest
    ) async -> SnapshotOffscreenFrame? {
        _ = request
        return nil
    }

    func setHudSuppressedByMouselook(_ suppressed: Bool) {
        _ = suppressed
    }
}

// MARK: - Camera & Projection Math (Z-up SL world -> Metal clip space)

enum WorldCameraMath {
    static let avatarEyeHeightMeters: Float = CameraRigCouplingPolicy.defaultAvatarHeadHeight
    static let nearPlaneMeters: Float = 0.1
    static let farPlaneMeters: Float = SkyWorldDomainPolicy.cameraFarMeters

    /// Resolve a `WorldEngineCameraPose` from `CameraRigCouplingState` + avatar pose.
    /// Second Life uses Z-up, yaw 0 = +X (East), yaw +pi/2 = +Y (North).
    static func resolveCameraPose(
        cameraState: CameraRigCouplingState,
        avatarPosition: SIMD3<Float>,
        hoverHeight: Float,
        fovDegrees: Float = 60.0,
        constraintsDisabled: Bool? = nil
    ) -> WorldEngineCameraPose {
        let clampedFov = min(max(fovDegrees, 25.0), 110.0)
        let headTarget: SIMD3<Float>
        if cameraState.hasFocusTarget,
           let focus = cameraState.focusTarget,
           cameraState.mode != .mouselook {
            headTarget = SIMD3<Float>(
                focus.x + cameraState.freeOffset.x,
                focus.y + cameraState.freeOffset.y,
                focus.z + cameraState.freeOffset.z
            )
        } else {
            headTarget = SIMD3<Float>(
                avatarPosition.x + cameraState.freeOffset.x,
                avatarPosition.y + cameraState.freeOffset.y,
                avatarPosition.z + avatarEyeHeightMeters + hoverHeight + cameraState.freeOffset.z
            )
        }
        let cosPitch = cos(cameraState.pitch)
        let sinPitch = sin(cameraState.pitch)
        let forward = SIMD3<Float>(
            cos(cameraState.yaw) * cosPitch,
            sin(cameraState.yaw) * cosPitch,
            -sinPitch
        )
        let worldUp = SIMD3<Float>(0, 0, 1)

        if let sitPose = SitCameraTransitionPolicy.sitPose(
            override: cameraState.sitOverride,
            mode: cameraState.mode,
            avatarPosition: CameraVec3(x: avatarPosition.x, y: avatarPosition.y, z: avatarPosition.z),
            headPosition: CameraVec3(x: headTarget.x, y: headTarget.y, z: headTarget.z)
        ) {
            return WorldEngineCameraPose(
                eye: SIMD3<Float>(sitPose.eye.x, sitPose.eye.y, sitPose.eye.z),
                center: SIMD3<Float>(sitPose.center.x, sitPose.center.y, sitPose.center.z),
                up: worldUp,
                fovDegrees: clampedFov
            )
        }

        if cameraState.mode == .mouselook {
            return WorldEngineCameraPose(
                eye: headTarget,
                center: headTarget + forward,
                up: worldUp,
                fovDegrees: clampedFov
            )
        }

        let unconstrained = constraintsDisabled ?? cameraState.disableCameraConstraints
        let maxDistance = min(
            CameraRigCouplingPolicy.effectiveMaxDistance(constraintsDisabled: unconstrained),
            farPlaneMeters
        )
        let safeDistance = cameraState.distance.isFinite
            ? cameraState.distance
            : CameraRigCouplingPolicy.defaultDistance
        let distance = RlvaCameraClampPolicy.clamp(
            safeDistance,
            minLimit: cameraState.rlvaMinDistanceMeters,
            maxLimit: cameraState.rlvaMaxDistanceMeters,
            rigMin: CameraRigCouplingPolicy.minDistance,
            rigMax: maxDistance
        )
        let eye = headTarget - forward * distance
        return WorldEngineCameraPose(
            eye: eye,
            center: headTarget,
            up: worldUp,
            fovDegrees: clampedFov
        )
    }

    /// Right-handed look-at view matrix (camera looks down -Z in view space).
    static func viewMatrix(pose: WorldEngineCameraPose) -> simd_float4x4 {
        let fRaw = pose.center - pose.eye
        let fLen = simd_length(fRaw)
        let f = fLen > 1e-6 ? (fRaw / fLen) : SIMD3<Float>(1, 0, 0)
        var sRaw = simd_cross(f, pose.up)
        if simd_length(sRaw) <= 1e-6 {
            sRaw = simd_cross(f, SIMD3<Float>(0, 1, 0))
        }
        let s = simd_normalize(sRaw)
        let u = simd_cross(s, f)

        let col0 = SIMD4<Float>(s.x, u.x, -f.x, 0)
        let col1 = SIMD4<Float>(s.y, u.y, -f.y, 0)
        let col2 = SIMD4<Float>(s.z, u.z, -f.z, 0)
        let col3 = SIMD4<Float>(-simd_dot(s, pose.eye), -simd_dot(u, pose.eye), simd_dot(f, pose.eye), 1)
        return simd_float4x4(columns: (col0, col1, col2, col3))
    }

    /// Right-handed perspective projection matrix for Metal NDC (z in [0, 1]).
    static func perspectiveMatrix(
        fovDegrees: Float,
        aspect: Float,
        near: Float = nearPlaneMeters,
        far: Float = farPlaneMeters
    ) -> simd_float4x4 {
        let safeAspect = max(aspect, 0.2)
        let safeNear = max(near, 0.01)
        let safeFar = max(far, safeNear + 1.0)
        let fovRad = min(max(fovDegrees, 25.0), 110.0) * (.pi / 180.0)
        let yScale = 1.0 / tan(fovRad * 0.5)
        let xScale = yScale / safeAspect
        let zRange = safeFar - safeNear
        let zScale = -safeFar / zRange
        let wzScale = -(safeFar * safeNear) / zRange

        return simd_float4x4(columns: (
            SIMD4<Float>(xScale, 0, 0, 0),
            SIMD4<Float>(0, yScale, 0, 0),
            SIMD4<Float>(0, 0, zScale, -1),
            SIMD4<Float>(0, 0, wzScale, 0)
        ))
    }

    /// Compose a column-major model matrix from position, quaternion rotation, and scale
    /// directly on the stack (matching `SceneMath.composeTrsMatrix` with zero heap allocations).
    static func modelMatrix(
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: SIMD3<Float>
    ) -> simd_float4x4 {
        let qx = rotation.imag.x
        let qy = rotation.imag.y
        let qz = rotation.imag.z
        let qw = rotation.real
        let xx = qx * qx
        let yy = qy * qy
        let zz = qz * qz
        let xy = qx * qy
        let xz = qx * qz
        let yz = qy * qz
        let wx = qw * qx
        let wy = qw * qy
        let wz = qw * qz
        let sx = scale.x
        let sy = scale.y
        let sz = scale.z
        return simd_float4x4(columns: (
            SIMD4<Float>((1 - 2 * (yy + zz)) * sx, 2 * (xy + wz) * sx, 2 * (xz - wy) * sx, 0),
            SIMD4<Float>(2 * (xy - wz) * sy, (1 - 2 * (xx + zz)) * sy, 2 * (yz + wx) * sy, 0),
            SIMD4<Float>(2 * (xz + wy) * sz, 2 * (yz - wx) * sz, (1 - 2 * (xx + yy)) * sz, 0),
            SIMD4<Float>(position.x, position.y, position.z, 1)
        ))
    }
}

// MARK: - Procedural Terrain & Prim Geometry (pure Swift)

/// Interleaved lit vertex matching the Metal shader layout.
struct WorldLitVertex: Equatable {
    var position: SIMD3<Float>
    var normal: SIMD3<Float>
    var color: SIMD4<Float>
    var uv: SIMD2<Float>

    init(
        position: SIMD3<Float>,
        normal: SIMD3<Float>,
        color: SIMD4<Float>,
        uv: SIMD2<Float> = .zero
    ) {
        self.position = position
        self.normal = normal
        self.color = color
        self.uv = uv
    }
}

/// One built renderable submesh for a single SL face.
struct WorldBuiltSubmesh: Equatable {
    var faceIndex: Int
    var vertices: [WorldLitVertex]
    var indices: [UInt32]
}

enum WorldProceduralGeometry {
    /// Deterministic starter terrain elevation in metres (gentle rolling plaza + hills).
    static func terrainHeight(x: Float, y: Float) -> Float {
        let dx = x - 128.0
        let dy = y - 128.0
        let distFromPlaza = sqrt(dx * dx + dy * dy)
        // Flat central welcome plaza (radius 18 m) at z = 22 m, gently rolling terrain outside.
        let blend = SceneMath.smoothstep(14.0, 36.0, distFromPlaza)
        let hills = sin(x * 0.055) * cos(y * 0.055) * 4.5
            + sin((x + y) * 0.025) * 2.5
        return 22.0 + hills * blend
    }

    /// Generate a vertex-colored terrain grid centered around `(centerX, centerY)`.
    static func buildTerrainMesh(
        centerX: Float = 128.0,
        centerY: Float = 128.0,
        extentMeters: Float = 192.0,
        cellsPerSide: Int = 32
    ) -> (vertices: [WorldLitVertex], indices: [UInt32]) {
        let n = max(cellsPerSide, 2)
        let vertsPerSide = n + 1
        let step = extentMeters / Float(n)
        let startX = centerX - extentMeters * 0.5
        let startY = centerY - extentMeters * 0.5

        var vertices: [WorldLitVertex] = []
        vertices.reserveCapacity(vertsPerSide * vertsPerSide)

        for iy in 0 ..< vertsPerSide {
            for ix in 0 ..< vertsPerSide {
                let x = startX + Float(ix) * step
                let y = startY + Float(iy) * step
                let z = terrainHeight(x: x, y: y)

                // Finite-difference surface normal.
                let eps: Float = 0.5
                let hx = terrainHeight(x: x + eps, y: y) - terrainHeight(x: x - eps, y: y)
                let hy = terrainHeight(x: x, y: y + eps) - terrainHeight(x: x, y: y - eps)
                let normal = simd_normalize(SIMD3<Float>(-hx, -hy, 2.0 * eps))

                let color: SIMD4<Float>
                let dx = x - centerX
                let dy = y - centerY
                let plazaDist = sqrt(dx * dx + dy * dy)
                if plazaDist < 15.0 {
                    // Warm stone plaza tiles
                    let checker = ((Int(floor(x * 0.5)) + Int(floor(y * 0.5))) & 1) == 0
                    color = checker
                        ? SIMD4<Float>(0.68, 0.66, 0.61, 1.0)
                        : SIMD4<Float>(0.62, 0.60, 0.56, 1.0)
                } else if z < 20.5 {
                    color = SIMD4<Float>(0.74, 0.68, 0.52, 1.0) // Sand
                } else if z < 25.0 {
                    color = SIMD4<Float>(0.29, 0.52, 0.28, 1.0) // Grass
                } else {
                    color = SIMD4<Float>(0.48, 0.46, 0.44, 1.0) // Highland rock
                }

                vertices.append(WorldLitVertex(
                    position: SIMD3<Float>(x, y, z),
                    normal: normal,
                    color: color,
                    uv: SIMD2<Float>(Float(ix) / Float(n), Float(iy) / Float(n))
                ))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(n * n * 6)
        for iy in 0 ..< n {
            for ix in 0 ..< n {
                let row0 = UInt32(iy * vertsPerSide + ix)
                let row1 = UInt32((iy + 1) * vertsPerSide + ix)
                indices.append(row0)
                indices.append(row0 + 1)
                indices.append(row1 + 1)
                indices.append(row0)
                indices.append(row1 + 1)
                indices.append(row1)
            }
        }
        return (vertices, indices)
    }

    /// Bilinearly sample a square region heightfield (`side x side`) at region `(x, y)` metres.
    static func sampleHeightfield(
        heights: [Float],
        x: Float,
        y: Float,
        regionSizeMeters: Float = 256.0
    ) -> Float? {
        guard !heights.isEmpty else { return nil }
        let side = Int(Double(heights.count).squareRoot())
        guard side >= 2, side * side <= heights.count else {
            return heights.first
        }
        let maxCoord = Float(side - 1)
        let fx = min(max(x / max(regionSizeMeters, 1.0), 0.0), 1.0) * maxCoord
        let fy = min(max(y / max(regionSizeMeters, 1.0), 0.0), 1.0) * maxCoord
        let x0 = Int(floor(fx))
        let y0 = Int(floor(fy))
        let x1 = min(x0 + 1, side - 1)
        let y1 = min(y0 + 1, side - 1)
        let tx = fx - Float(x0)
        let ty = fy - Float(y0)

        let h00 = heights[y0 * side + x0]
        let h10 = heights[y0 * side + x1]
        let h01 = heights[y1 * side + x0]
        let h11 = heights[y1 * side + x1]
        let h0 = h00 + (h10 - h00) * tx
        let h1 = h01 + (h11 - h01) * tx
        return h0 + (h1 - h0) * ty
    }

    /// Build a dynamic terrain heightfield mesh from `currentRegionTerrainHeights`.
    /// Downsamples dense 256x256 heightfields cleanly to `maxCellsPerSide` to stay
    /// within mobile GPU vertex budgets while preserving exact region elevation.
    static func buildHeightfieldTerrainMesh(
        heights: [Float],
        regionSizeMeters: Float = 256.0,
        waterHeight: Float = Float(WaterFog.defaultWaterHeight),
        maxCellsPerSide: Int = 96
    ) -> (vertices: [WorldLitVertex], indices: [UInt32])? {
        guard !heights.isEmpty else { return nil }
        let side = Int(Double(heights.count).squareRoot())
        guard side >= 2, side * side <= heights.count else { return nil }

        let cells = min(max(side - 1, 2), max(maxCellsPerSide, 2))
        let vertsPerSide = cells + 1
        let stepMeters = regionSizeMeters / Float(cells)

        func heightAt(_ gx: Int, _ gy: Int) -> Float {
            let sx = min(max(gx, 0), cells)
            let sy = min(max(gy, 0), cells)
            let rx = Float(sx) * stepMeters
            let ry = Float(sy) * stepMeters
            return sampleHeightfield(
                heights: heights,
                x: rx,
                y: ry,
                regionSizeMeters: regionSizeMeters
            ) ?? waterHeight
        }

        var vertices: [WorldLitVertex] = []
        vertices.reserveCapacity(vertsPerSide * vertsPerSide)

        for iy in 0 ..< vertsPerSide {
            for ix in 0 ..< vertsPerSide {
                let x = Float(ix) * stepMeters
                let y = Float(iy) * stepMeters
                let z = heightAt(ix, iy)

                let hL = heightAt(ix - 1, iy)
                let hR = heightAt(ix + 1, iy)
                let hD = heightAt(ix, iy - 1)
                let hU = heightAt(ix, iy + 1)
                let dxSpan = stepMeters * (ix == 0 || ix == cells ? 1.0 : 2.0)
                let dySpan = stepMeters * (iy == 0 || iy == cells ? 1.0 : 2.0)
                let normal = simd_normalize(SIMD3<Float>(
                    -(hR - hL) / max(dxSpan, 1e-3),
                    -(hU - hD) / max(dySpan, 1e-3),
                    1.0
                ))

                let color: SIMD4<Float>
                if z < waterHeight - 0.5 {
                    color = SIMD4<Float>(0.52, 0.50, 0.40, 1.0) // Seabed
                } else if z < waterHeight + 1.5 {
                    color = SIMD4<Float>(0.74, 0.68, 0.52, 1.0) // Shore sand
                } else if z < waterHeight + 16.0 {
                    color = SIMD4<Float>(0.30, 0.53, 0.29, 1.0) // Grass
                } else {
                    color = SIMD4<Float>(0.50, 0.48, 0.46, 1.0) // Highland rock
                }

                vertices.append(WorldLitVertex(
                    position: SIMD3<Float>(x, y, z),
                    normal: normal,
                    color: color,
                    uv: SIMD2<Float>(Float(ix) / Float(cells), Float(iy) / Float(cells))
                ))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(cells * cells * 6)
        for iy in 0 ..< cells {
            for ix in 0 ..< cells {
                let row0 = UInt32(iy * vertsPerSide + ix)
                let row1 = UInt32((iy + 1) * vertsPerSide + ix)
                indices.append(row0)
                indices.append(row0 + 1)
                indices.append(row1 + 1)
                indices.append(row0)
                indices.append(row1 + 1)
                indices.append(row1)
            }
        }
        return (vertices, indices)
    }

    /// Generate a unit cube ([-0.5, 0.5]^3) with outward face normals and UVs.
    static func buildUnitCube() -> (vertices: [WorldLitVertex], indices: [UInt32]) {
        let white = SIMD4<Float>(1, 1, 1, 1)
        let faceUvs: [SIMD2<Float>] = [
            SIMD2<Float>(0, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(1, 1), SIMD2<Float>(0, 1),
        ]
        let faces: [(normal: SIMD3<Float>, corners: [SIMD3<Float>])] = [
            // +Z top
            (SIMD3<Float>(0, 0, 1), [
                SIMD3<Float>(-0.5, -0.5, 0.5), SIMD3<Float>(0.5, -0.5, 0.5),
                SIMD3<Float>(0.5, 0.5, 0.5), SIMD3<Float>(-0.5, 0.5, 0.5),
            ]),
            // -Z bottom
            (SIMD3<Float>(0, 0, -1), [
                SIMD3<Float>(-0.5, 0.5, -0.5), SIMD3<Float>(0.5, 0.5, -0.5),
                SIMD3<Float>(0.5, -0.5, -0.5), SIMD3<Float>(-0.5, -0.5, -0.5),
            ]),
            // +X east
            (SIMD3<Float>(1, 0, 0), [
                SIMD3<Float>(0.5, -0.5, -0.5), SIMD3<Float>(0.5, 0.5, -0.5),
                SIMD3<Float>(0.5, 0.5, 0.5), SIMD3<Float>(0.5, -0.5, 0.5),
            ]),
            // -X west
            (SIMD3<Float>(-1, 0, 0), [
                SIMD3<Float>(-0.5, 0.5, -0.5), SIMD3<Float>(-0.5, -0.5, -0.5),
                SIMD3<Float>(-0.5, -0.5, 0.5), SIMD3<Float>(-0.5, 0.5, 0.5),
            ]),
            // +Y north
            (SIMD3<Float>(0, 1, 0), [
                SIMD3<Float>(0.5, 0.5, -0.5), SIMD3<Float>(-0.5, 0.5, -0.5),
                SIMD3<Float>(-0.5, 0.5, 0.5), SIMD3<Float>(0.5, 0.5, 0.5),
            ]),
            // -Y south
            (SIMD3<Float>(0, -1, 0), [
                SIMD3<Float>(-0.5, -0.5, -0.5), SIMD3<Float>(0.5, -0.5, -0.5),
                SIMD3<Float>(0.5, -0.5, 0.5), SIMD3<Float>(-0.5, -0.5, 0.5),
            ]),
        ]

        var vertices: [WorldLitVertex] = []
        var indices: [UInt32] = []
        for (faceIdx, face) in faces.enumerated() {
            let base = UInt32(faceIdx * 4)
            for (cornerIdx, corner) in face.corners.enumerated() {
                vertices.append(WorldLitVertex(
                    position: corner,
                    normal: face.normal,
                    color: white,
                    uv: faceUvs[cornerIdx]
                ))
            }
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        return (vertices, indices)
    }

    /// Default region landmarks so connected users immediately see lit 3D prims around the plaza.
    static func starterRegionPrims() -> [WorldRenderPrim] {
        let baseZ = terrainHeight(x: 128.0, y: 128.0)
        return [
            WorldRenderPrim(
                localId: 1001,
                name: "Welcome Beacon",
                hoverText: "Tap to interact",
                position: SIMD3<Float>(136.0, 128.0, baseZ + 2.0),
                scale: SIMD3<Float>(1.4, 1.4, 4.0),
                color: SIMD4<Float>(0.24, 0.62, 0.88, 1.0),
                isScripted: true
            ),
            WorldRenderPrim(
                localId: 1002,
                name: "North Arch Pillar",
                position: SIMD3<Float>(134.0, 134.0, baseZ + 2.5),
                scale: SIMD3<Float>(1.2, 1.2, 5.0),
                color: SIMD4<Float>(0.84, 0.78, 0.66, 1.0)
            ),
            WorldRenderPrim(
                localId: 1003,
                name: "South Arch Pillar",
                position: SIMD3<Float>(134.0, 122.0, baseZ + 2.5),
                scale: SIMD3<Float>(1.2, 1.2, 5.0),
                color: SIMD4<Float>(0.84, 0.78, 0.66, 1.0)
            ),
            WorldRenderPrim(
                localId: 1004,
                name: "Info Kiosk",
                hoverText: "Region Guide",
                position: SIMD3<Float>(128.0, 135.0, baseZ + 1.2),
                scale: SIMD3<Float>(2.2, 0.6, 2.4),
                color: SIMD4<Float>(0.22, 0.56, 0.44, 1.0),
                isScripted: true
            ),
            WorldRenderPrim(
                localId: 1005,
                name: "Plaza Pavilion",
                position: SIMD3<Float>(120.0, 128.0, baseZ + 1.5),
                scale: SIMD3<Float>(3.0, 3.0, 3.0),
                color: SIMD4<Float>(0.76, 0.44, 0.34, 1.0)
            ),
        ]
    }
}

// MARK: - Per-Prim Geometry Builder (PrimVolume + cached mesh/sculpt)

enum WorldPrimGeometryBuilder {
    /// Convert a `PrimMesh` (from `PrimVolume.build` or cached mesh/sculpt supply)
    /// into per-face `WorldBuiltSubmesh` batches ready for Metal buffer upload.
    static func submeshes(from primMesh: PrimMesh) -> [WorldBuiltSubmesh] {
        let white = SIMD4<Float>(1, 1, 1, 1)
        var out: [WorldBuiltSubmesh] = []
        out.reserveCapacity(primMesh.faces.count)

        for face in primMesh.faces {
            let vCount = face.vertexCount
            guard vCount > 0 else { continue }
            var vertices: [WorldLitVertex] = []
            vertices.reserveCapacity(vCount)
            for i in 0 ..< vCount {
                let px = face.positions[i * 3]
                let py = face.positions[i * 3 + 1]
                let pz = face.positions[i * 3 + 2]
                let nx = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3] : 0
                let ny = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 1] : 0
                let nz = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 2] : 1
                let u = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2] : 0
                let v = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2 + 1] : 0
                vertices.append(WorldLitVertex(
                    position: SIMD3<Float>(px, py, pz),
                    normal: SIMD3<Float>(nx, ny, nz),
                    color: white,
                    uv: SIMD2<Float>(u, v)
                ))
            }

            let indices: [UInt32]
            if face.indices.isEmpty {
                indices = (0 ..< vCount).map { UInt32($0) }
            } else {
                indices = face.indices.compactMap { idx in
                    (idx >= 0 && idx < vCount) ? UInt32(idx) : nil
                }
            }
            guard indices.count >= 3 else { continue }
            out.append(WorldBuiltSubmesh(
                faceIndex: face.faceIndex,
                vertices: vertices,
                indices: indices
            ))
        }
        return out
    }

    /// Build per-face submeshes for `prim`: prefers cached decoded mesh/sculpt
    /// geometry from `meshSupply` when `prim.sculptAssetId` is supplied, and
    /// falls back to parametric `PrimVolume.build(prim.primParams)`.
    /// When `prim.flexibleParams` is present, bends each face's vertices and
    /// recomputes area-weighted normals via `FlexibleParams.deformFace`.
    static func buildSubmeshes(
        for prim: WorldRenderPrim,
        meshSupply: WaterPrimMeshSupply? = nil,
        timeSeconds: Float = 0
    ) -> [WorldBuiltSubmesh] {
        func applyFlexIfNeeded(_ mesh: PrimMesh) -> PrimMesh {
            guard let flex = prim.flexibleParams else { return mesh }
            let deformedFaces = mesh.faces.map { face in
                flex.deformFace(face, timeSeconds: timeSeconds)
            }
            return PrimMesh(faces: deformedFaces)
        }

        if let assetId = prim.sculptAssetId,
           let cachedMesh = meshSupply?.peek(assetId: assetId) {
            let built = submeshes(from: applyFlexIfNeeded(cachedMesh))
            if !built.isEmpty {
                return built
            }
        }
        let parametric = PrimVolume.build(params: prim.primParams)
        let built = submeshes(from: applyFlexIfNeeded(parametric))
        if !built.isEmpty {
            return built
        }
        let cube = WorldProceduralGeometry.buildUnitCube()
        return [WorldBuiltSubmesh(faceIndex: 0, vertices: cube.vertices, indices: cube.indices)]
    }
}

// MARK: - Avatar & Animesh Rig Builder (MeshSkinner + PoseRiggedUnifyPolicy)

/// Proportional multipliers derived from a 249-byte `visualParams` array
/// for client-side live 3D body shape preview on the self avatar rig.
struct SelfAvatarShapePreview: Equatable, Sendable {
    var heightMeters: Float
    var bodyWidthScale: Float
    var bodyDepthScale: Float
    var shoulderWidthScale: Float
    var torsoLengthScale: Float
    var armLengthScale: Float
    var legLengthScale: Float
    var hipWidthScale: Float
    var headSizeScale: Float
    var headStretchScale: Float
    var footSizeScale: Float

    static let neutral = SelfAvatarShapePreview(
        heightMeters: 1.8,
        bodyWidthScale: 1.0,
        bodyDepthScale: 1.0,
        shoulderWidthScale: 1.0,
        torsoLengthScale: 1.0,
        armLengthScale: 1.0,
        legLengthScale: 1.0,
        hipWidthScale: 1.0,
        headSizeScale: 1.0,
        headStretchScale: 1.0,
        footSizeScale: 1.0
    )

    static func from(visualParams: [UInt8]) -> SelfAvatarShapePreview {
        let canonical = WearableCodecPolicy.ensureStandardParamArray(visualParams)
        let size = AppearanceWire148Policy.estimateAvatarSize(visualParams: canonical)
        let clampedHeight = min(max(Float(size.height), 1.1), 2.5)

        func normalized(_ index: Int, defaultValue: Float = 0.5) -> Float {
            guard canonical.indices.contains(index) else { return defaultValue }
            return Float(canonical[index]) / 255.0
        }
        func centeredScale(_ index: Int, minScale: Float, maxScale: Float) -> Float {
            let t = normalized(index)
            return minScale + (maxScale - minScale) * t
        }

        let thickness = centeredScale(26, minScale: 0.78, maxScale: 1.32)
        let fat = 1.0 + normalized(99, defaultValue: 0.0) * 0.28
        return SelfAvatarShapePreview(
            heightMeters: clampedHeight,
            bodyWidthScale: thickness * (0.92 + 0.16 * fat),
            bodyDepthScale: thickness * fat,
            shoulderWidthScale: centeredScale(28, minScale: 0.80, maxScale: 1.26),
            torsoLengthScale: centeredScale(30, minScale: 0.82, maxScale: 1.22),
            armLengthScale: centeredScale(120, minScale: 0.80, maxScale: 1.25),
            legLengthScale: centeredScale(119, minScale: 0.80, maxScale: 1.25),
            hipWidthScale: centeredScale(29, minScale: 0.80, maxScale: 1.26),
            headSizeScale: centeredScale(116, minScale: 0.78, maxScale: 1.28),
            headStretchScale: centeredScale(103, minScale: 0.82, maxScale: 1.22),
            footSizeScale: centeredScale(83, minScale: 0.80, maxScale: 1.28)
        )
    }
}

/// Pure-Swift articulated & skinned avatar/animesh geometry builder driven by
/// `MeshSkinner` and `PoseRiggedUnifyPolicy`.
enum WorldAvatarRigBuilder {
    /// Classic avatar body channels rendered as per-slot submeshes
    /// (`BakedTextureChannel` TE slots: head 8, upper 9, lower 10, eyes 11, skirt 19, hair 20).
    static let classicBodyChannels: [BakedTextureChannel] = [
        .head,
        .upper,
        .lower,
        .eyes,
        .skirt,
        .hair,
    ]

    /// Articulated humanoid limb segment in local avatar space (feet at z = 0, head top at z ≈ 1.8).
    private struct BodyPartSpec {
        let name: String
        let channel: BakedTextureChannel
        let parentName: String?
        let offsetFromParent: SIMD3<Float>
        let scale: SIMD3<Float>
        let params: PrimParams
    }

    /// Default untextured fallback tint for a baked avatar channel slot when no
    /// texture has streamed in yet, derived from `BakedTextureChannel.baseRGBA`.
    static func fallbackColor(
        forBakedSlot slot: Int,
        accentColor: SIMD4<Float> = SIMD4<Float>(0.24, 0.54, 0.84, 1.0)
    ) -> SIMD4<Float> {
        guard let channel = BakedTextureChannel.allCases.first(where: { $0.teSlot == slot }) else {
            return accentColor
        }
        let rgba = channel.baseRGBA
        guard rgba.count == 4, rgba[3] > 0 else {
            return accentColor
        }
        return SIMD4<Float>(
            Float(rgba[0]) / 255.0,
            Float(rgba[1]) / 255.0,
            Float(rgba[2]) / 255.0,
            Float(rgba[3]) / 255.0
        )
    }

    /// Evaluate whether a classic avatar body channel submesh should be hidden
    /// via `GpuSkinningPolicy.shouldHideTransparentFace` (e.g., BoM alpha wearables
    /// setting `IMG_INVISIBLE` or near-zero alpha under a mesh body, or unworn skirt).
    static func shouldHideAvatarChannel(
        slot: Int,
        appearance: WorldPrimFaceAppearance,
        textureFullyTransparent: Bool = false
    ) -> Bool {
        let isInvisible = appearance.textureId == AvatarTextureSlots.imgInvisible
        // isBom is true for a classic channel, so a
        // fully-transparent baked texture never hides
        // via this arm (Android AlphaResolver:
        // !isBom && textureFullyTransparent); the
        // verdict is plumbed (s2026, s2025 producer)
        // so the host passes the pooled value instead
        // of a hardcoded false, and IMG_INVISIBLE /
        // near-zero alpha keep hiding as before.
        return GpuSkinningPolicy.shouldHideTransparentFace(
            hud: false,
            isInvisibleTexture: isInvisible,
            alpha: appearance.color.w,
            isBom: true,
            pbrAlphaMode: nil,
            textureFullyTransparent: textureFullyTransparent
        )
    }

    /// CPU-skin a `MeshFace` using `MeshSkinner` palette matrices (with the PR #21
    /// `unknownJointPaletteMatrix` rule for unknown joints).
    static func skinFace(
        _ face: MeshFace,
        skin: MeshSkin,
        pelvisMatrix: [Float],
        jointMatrices: [Int: [Float]] = [:]
    ) -> WorldBuiltSubmesh? {
        let vCount = face.vertexCount
        guard vCount > 0, !skin.inverseBind.isEmpty else { return nil }

        let jointCount = skin.inverseBind.count
        var palette: [[Float]] = []
        palette.reserveCapacity(jointCount)
        for j in 0 ..< jointCount {
            if let known = jointMatrices[j], known.count >= 16 {
                palette.append(MeshSkinner.mul4(known, MeshSkinner.mul4(skin.inverseBind[j], skin.bindShape)))
            } else {
                palette.append(MeshSkinner.unknownJointPaletteMatrix(
                    skin: skin,
                    pelvisMatrix: pelvisMatrix,
                    jointIndex: j
                ))
            }
        }

        let weights = face.skinWeights
        let joints = face.skinJoints
        var vertices: [WorldLitVertex] = []
        vertices.reserveCapacity(vCount)
        let white = SIMD4<Float>(1, 1, 1, 1)

        for i in 0 ..< vCount {
            let px = face.positions[i * 3]
            let py = face.positions[i * 3 + 1]
            let pz = face.positions[i * 3 + 2]
            let nx = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3] : 0
            let ny = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 1] : 0
            let nz = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 2] : 1
            let u = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2] : 0
            let v = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2 + 1] : 0

            var outPos = SIMD3<Float>(0, 0, 0)
            var outNorm = SIMD3<Float>(0, 0, 0)
            var totalWeight: Float = 0

            if let weights, let joints, i * 4 + 3 < weights.count, i * 4 + 3 < joints.count {
                for inf in 0 ..< 4 {
                    let w = weights[i * 4 + inf]
                    guard w > 1e-5 else { continue }
                    let jIdx = min(max(joints[i * 4 + inf], 0), jointCount - 1)
                    let m = palette[jIdx]
                    outPos += transformPoint(m, px, py, pz) * w
                    outNorm += transformVector(m, nx, ny, nz) * w
                    totalWeight += w
                }
            }

            if totalWeight <= 1e-5 {
                let m = palette[0]
                outPos = transformPoint(m, px, py, pz)
                outNorm = transformVector(m, nx, ny, nz)
            }
            let nLen = simd_length(outNorm)
            let finalNorm = nLen > 1e-5 ? (outNorm / nLen) : SIMD3<Float>(0, 0, 1)
            vertices.append(WorldLitVertex(
                position: outPos,
                normal: finalNorm,
                color: white,
                uv: SIMD2<Float>(u, v)
            ))
        }

        let indices: [UInt32] = face.indices.isEmpty
            ? (0 ..< vCount).map { UInt32($0) }
            : face.indices.compactMap { ($0 >= 0 && $0 < vCount) ? UInt32($0) : nil }
        guard indices.count >= 3 else { return nil }
        return WorldBuiltSubmesh(faceIndex: face.faceIndex, vertices: vertices, indices: indices)
    }

    /// Standard SL skeleton rest offsets relative to avatar feet (z = 0, height = 1.8m).
    private static let knownJointRestOffsets: [String: SIMD3<Float>] = [
        "mPelvis": SIMD3<Float>(0, 0, 0.94),
        "mTorso": SIMD3<Float>(0, 0, 1.08),
        "mChest": SIMD3<Float>(0, 0, 1.24),
        "mNeck": SIMD3<Float>(0, 0, 1.48),
        "mHead": SIMD3<Float>(0, 0, 1.58),
        "mCollarLeft": SIMD3<Float>(0, 0.10, 1.40),
        "mCollarRight": SIMD3<Float>(0, -0.10, 1.40),
        "mShoulderLeft": SIMD3<Float>(0, 0.22, 1.38),
        "mShoulderRight": SIMD3<Float>(0, -0.22, 1.38),
        "mElbowLeft": SIMD3<Float>(0, 0.27, 1.14),
        "mElbowRight": SIMD3<Float>(0, -0.27, 1.14),
        "mWristLeft": SIMD3<Float>(0, 0.29, 0.90),
        "mWristRight": SIMD3<Float>(0, -0.29, 0.90),
        "mHipLeft": SIMD3<Float>(0, 0.10, 0.88),
        "mHipRight": SIMD3<Float>(0, -0.10, 0.88),
        "mKneeLeft": SIMD3<Float>(0, 0.10, 0.48),
        "mKneeRight": SIMD3<Float>(0, -0.10, 0.48),
        "mAnkleLeft": SIMD3<Float>(0, 0.10, 0.10),
        "mAnkleRight": SIMD3<Float>(0, -0.10, 0.10),
        "mFootLeft": SIMD3<Float>(0.04, 0.10, 0.04),
        "mFootRight": SIMD3<Float>(0.04, -0.10, 0.04),
    ]

    /// Compute per-avatar pelvis and known-joint world matrices for `skinFace`.
    /// Unknown or custom Bento joints are intentionally omitted from `joints` so
    /// `skinFace` invokes `MeshSkinner.unknownJointPaletteMatrix` and preserves
    /// their authored bind pose instead of collapsing onto the pelvis.
    static func computeJointMatrices(
        heightMeters: Float,
        isAnimesh: Bool,
        poseState: AvatarPoseState,
        skin: MeshSkin,
        isFlying: Bool
    ) -> (pelvis: [Float], joints: [Int: [Float]]) {
        let resolvedHeight = PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
            isAnimesh: isAnimesh,
            scaleZ: max(heightMeters, 0.5)
        )
        let s = resolvedHeight / 1.8
        let strideAmp: Float = isFlying ? 0.06 * s : min(poseState.speedMps * 0.04, 0.14) * s
        let bobZ: Float = isFlying
            ? sin(poseState.phaseSeconds * 2.0) * 0.04 * s
            : abs(sin(poseState.phaseSeconds * 4.0)) * min(poseState.speedMps * 0.015, 0.04) * s
        let pelvisOffsetZ = (skin.pelvisOffset ?? 0) * s
        let pelvisOverride = poseState.jointPosOverrides["mPelvis"] ?? SIMD3<Float>(0, 0, 0)
        let pelvisMatrix = MeshSkinner.translation(
            pelvisOverride.x,
            pelvisOverride.y,
            pelvisOffsetZ + bobZ + pelvisOverride.z
        )

        var joints: [Int: [Float]] = [:]
        let swing = sin(poseState.phaseSeconds * 4.0) * strideAmp
        let flightLift: Float = isFlying ? 0.08 * s : 0

        for (index, name) in skin.jointNames.enumerated() {
            guard knownJointRestOffsets[name] != nil else {
                // Unknown / custom Bento joint: leave out of `joints` so `skinFace`
                // uses `MeshSkinner.unknownJointPaletteMatrix`.
                continue
            }
            let overridePos = poseState.jointPosOverrides[name] ?? SIMD3<Float>(0, 0, 0)
            var animDelta = SIMD3<Float>(0, 0, 0)
            switch name {
            case "mShoulderLeft", "mElbowLeft", "mWristLeft":
                animDelta = SIMD3<Float>(swing, 0, flightLift)
            case "mShoulderRight", "mElbowRight", "mWristRight":
                animDelta = SIMD3<Float>(-swing, 0, flightLift)
            case "mHipLeft", "mKneeLeft", "mAnkleLeft", "mFootLeft":
                animDelta = SIMD3<Float>(-swing * 1.1, 0, isFlying ? 0.10 * s : 0)
            case "mHipRight", "mKneeRight", "mAnkleRight", "mFootRight":
                animDelta = SIMD3<Float>(swing * 1.1, 0, isFlying ? 0.10 * s : 0)
            default:
                break
            }
            let localDelta = MeshSkinner.translation(
                animDelta.x + overridePos.x,
                animDelta.y + overridePos.y,
                animDelta.z + overridePos.z
            )
            joints[index] = MeshSkinner.mul4(pelvisMatrix, localDelta)
        }
        return (pelvisMatrix, joints)
    }

    /// CPU-skin every visible face of a rigged `PrimMesh` through `skinFace`,
    /// discarding alpha-hidden faces via `GpuSkinningPolicy.shouldHideTransparentFace`.
    static func skinPrimFaces(
        prim: WorldRenderPrim,
        mesh: PrimMesh,
        skin: MeshSkin,
        poseState: AvatarPoseState,
        ownerHeightMeters: Float? = nil,
        isFlying: Bool = false,
        textureFullyTransparent: (UUID?) -> Bool = { _ in false }
    ) -> [WorldBuiltSubmesh] {
        let height = ownerHeightMeters ?? max(prim.scale.z, 0.5)
        let (pelvisMatrix, jointMatrices) = computeJointMatrices(
            heightMeters: height,
            isAnimesh: prim.isAnimesh,
            poseState: poseState,
            skin: skin,
            isFlying: isFlying
        )
        var out: [WorldBuiltSubmesh] = []
        out.reserveCapacity(mesh.faces.count)
        for face in mesh.faces {
            let appearance = prim.appearance(forFace: face.faceIndex)
            let isInvisible = appearance.textureId == AvatarTextureSlots.imgInvisible
            let isBom = appearance.textureId.map { AvatarTextureSlots.bomUUIDToSlot[$0] != nil } ?? false
            // s2026: pooled isFullyTransparent verdict
            // (s2025 producer) via the host lookup,
            // keyed by face texture id; default false
            // preserves every existing caller. A
            // non-BoM fully-transparent face hides;
            // BoM faces never hide via this arm.
            if GpuSkinningPolicy.shouldHideTransparentFace(
                hud: false,
                isInvisibleTexture: isInvisible,
                alpha: appearance.color.w,
                isBom: isBom,
                pbrAlphaMode: nil,
                textureFullyTransparent:
                    textureFullyTransparent(appearance.textureId)
            ) {
                continue
            }
            if let skinned = skinFace(
                face,
                skin: skin,
                pelvisMatrix: pelvisMatrix,
                jointMatrices: jointMatrices
            ) {
                out.append(skinned)
            }
        }
        return out
    }

    /// Split the classic articulated avatar body into per-channel submeshes with UV
    /// coordinates mapped to `BakedTextureChannel` TE slots (head 8, upper 9,
    /// lower 10, eyes 11, skirt 19, hair 20) and white vertex colors so bound BoM
    /// baked textures render without hardcoded vertex color tinting.
    /// Optional `shapeVisualParams` and `boneOverrides` apply live client-side
    /// shape proportions and self-avatar bone rotations.
    static func buildArticulatedAvatarSubmeshes(
        heightMeters: Float = 1.8,
        isAnimesh: Bool = false,
        isFlying: Bool = false,
        includeSkirt: Bool = true,
        shapeVisualParams: [UInt8]? = nil,
        boneOverrides: [String: PoserQuat] = [:],
        bonePositionOverrides: [String: PoserPositionOffset] = [:]
    ) -> [WorldBuiltSubmesh] {
        let shapePreview = shapeVisualParams.map { SelfAvatarShapePreview.from(visualParams: $0) }
        let requestedHeight = shapePreview?.heightMeters ?? heightMeters
        let resolvedHeight = PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
            isAnimesh: isAnimesh,
            scaleZ: max(requestedHeight, 0.5)
        )
        let s = resolvedHeight / 1.8
        let p = shapePreview ?? .neutral
        let pelvisZ = 0.94 * s * (0.5 + 0.5 * p.legLengthScale)
        let pelvisRootMatrix = MeshSkinner.translation(0, 0, pelvisZ)

        var cylinderParams = PrimParams()
        cylinderParams.pathCurve = 0x10
        cylinderParams.profileCurve = 0 // circle

        var sphereParams = PrimParams()
        sphereParams.pathCurve = 0x20
        sphereParams.profileCurve = 5 // half-circle (sphere)

        var skirtParams = PrimParams()
        skirtParams.pathCurve = 0x10
        skirtParams.profileCurve = 0
        skirtParams.taperX = 0.25
        skirtParams.taperY = 0.25

        let chestZ: Float = 0.28 * s * p.torsoLengthScale
        let neckFromChestZ: Float = 0.23 * s * p.torsoLengthScale
        let headFromChestZ: Float = 0.36 * s * p.torsoLengthScale
        let armFromChestZ: Float = (isFlying ? 0.0 : -0.06) * s
        let shoulderY: Float = 0.27 * s * p.shoulderWidthScale
        let legZOffset: Float = (isFlying ? -0.34 : -0.44) * s * p.legLengthScale
        let hipY: Float = 0.10 * s * p.hipWidthScale
        let footFromHipZ: Float = (-0.84 * s * p.legLengthScale) - legZOffset

        var parts: [BodyPartSpec] = [
            // Pelvis (root, BakedTextureChannel.lower -> slot 10)
            BodyPartSpec(
                name: "mPelvis",
                channel: .lower,
                parentName: nil,
                offsetFromParent: SIMD3<Float>(0, 0, 0),
                scale: SIMD3<Float>(0.26 * s * p.bodyDepthScale, 0.34 * s * p.hipWidthScale * p.bodyWidthScale, 0.20 * s),
                params: cylinderParams
            ),
            // Torso / Chest (child of mPelvis, BakedTextureChannel.upper -> slot 9)
            BodyPartSpec(
                name: "mChest",
                channel: .upper,
                parentName: "mPelvis",
                offsetFromParent: SIMD3<Float>(0, 0, chestZ),
                scale: SIMD3<Float>(0.28 * s * p.bodyDepthScale, 0.42 * s * p.shoulderWidthScale * p.bodyWidthScale, 0.42 * s * p.torsoLengthScale),
                params: cylinderParams
            ),
            // Neck (child of mChest, BakedTextureChannel.head -> slot 8)
            BodyPartSpec(
                name: "mNeck",
                channel: .head,
                parentName: "mChest",
                offsetFromParent: SIMD3<Float>(0, 0, neckFromChestZ),
                scale: SIMD3<Float>(0.11 * s * p.headSizeScale, 0.11 * s * p.headSizeScale, 0.10 * s),
                params: cylinderParams
            ),
            // Head (child of mChest, BakedTextureChannel.head -> slot 8)
            BodyPartSpec(
                name: "mHead",
                channel: .head,
                parentName: "mChest",
                offsetFromParent: SIMD3<Float>(0, 0, headFromChestZ),
                scale: SIMD3<Float>(0.24 * s * p.headSizeScale, 0.22 * s * p.headSizeScale, 0.26 * s * p.headSizeScale * p.headStretchScale),
                params: sphereParams
            ),
            // Left & Right Arms (children of mChest, BakedTextureChannel.upper -> slot 9)
            BodyPartSpec(
                name: "mShoulderLeft",
                channel: .upper,
                parentName: "mChest",
                offsetFromParent: SIMD3<Float>(0, shoulderY, armFromChestZ),
                scale: SIMD3<Float>(0.11 * s * p.bodyWidthScale, 0.11 * s * p.bodyWidthScale, 0.56 * s * p.armLengthScale),
                params: cylinderParams
            ),
            BodyPartSpec(
                name: "mShoulderRight",
                channel: .upper,
                parentName: "mChest",
                offsetFromParent: SIMD3<Float>(0, -shoulderY, armFromChestZ),
                scale: SIMD3<Float>(0.11 * s * p.bodyWidthScale, 0.11 * s * p.bodyWidthScale, 0.56 * s * p.armLengthScale),
                params: cylinderParams
            ),
            // Left & Right Legs (children of mPelvis, BakedTextureChannel.lower -> slot 10)
            BodyPartSpec(
                name: "mHipLeft",
                channel: .lower,
                parentName: "mPelvis",
                offsetFromParent: SIMD3<Float>(0, hipY, legZOffset),
                scale: SIMD3<Float>(0.14 * s * p.bodyWidthScale, 0.14 * s * p.bodyWidthScale, 0.72 * s * p.legLengthScale),
                params: cylinderParams
            ),
            BodyPartSpec(
                name: "mHipRight",
                channel: .lower,
                parentName: "mPelvis",
                offsetFromParent: SIMD3<Float>(0, -hipY, legZOffset),
                scale: SIMD3<Float>(0.14 * s * p.bodyWidthScale, 0.14 * s * p.bodyWidthScale, 0.72 * s * p.legLengthScale),
                params: cylinderParams
            ),
            // Left & Right Feet (children of mHipLeft / mHipRight, BakedTextureChannel.lower -> slot 10)
            BodyPartSpec(
                name: "mFootLeft",
                channel: .lower,
                parentName: "mHipLeft",
                offsetFromParent: SIMD3<Float>(0.04 * s, 0, footFromHipZ),
                scale: SIMD3<Float>(0.24 * s * p.footSizeScale, 0.13 * s * p.footSizeScale, 0.14 * s),
                params: PrimParams()
            ),
            BodyPartSpec(
                name: "mFootRight",
                channel: .lower,
                parentName: "mHipRight",
                offsetFromParent: SIMD3<Float>(0.04 * s, 0, footFromHipZ),
                scale: SIMD3<Float>(0.24 * s * p.footSizeScale, 0.13 * s * p.footSizeScale, 0.14 * s),
                params: PrimParams()
            ),
            // Eyes (children of mHead, BakedTextureChannel.eyes -> slot 11)
            BodyPartSpec(
                name: "mEyeLeft",
                channel: .eyes,
                parentName: "mHead",
                offsetFromParent: SIMD3<Float>(0.10 * s * p.headSizeScale, 0.045 * s * p.headSizeScale, 0.02 * s * p.headSizeScale),
                scale: SIMD3<Float>(0.04 * s * p.headSizeScale, 0.04 * s * p.headSizeScale, 0.04 * s * p.headSizeScale),
                params: sphereParams
            ),
            BodyPartSpec(
                name: "mEyeRight",
                channel: .eyes,
                parentName: "mHead",
                offsetFromParent: SIMD3<Float>(0.10 * s * p.headSizeScale, -0.045 * s * p.headSizeScale, 0.02 * s * p.headSizeScale),
                scale: SIMD3<Float>(0.04 * s * p.headSizeScale, 0.04 * s * p.headSizeScale, 0.04 * s * p.headSizeScale),
                params: sphereParams
            ),
            // Hair (child of mHead, BakedTextureChannel.hair -> slot 20)
            BodyPartSpec(
                name: "mHair",
                channel: .hair,
                parentName: "mHead",
                offsetFromParent: SIMD3<Float>(-0.01 * s * p.headSizeScale, 0, 0.03 * s * p.headSizeScale),
                scale: SIMD3<Float>(0.26 * s * p.headSizeScale, 0.24 * s * p.headSizeScale, 0.27 * s * p.headSizeScale * p.headStretchScale),
                params: sphereParams
            ),
        ]

        if includeSkirt {
            parts.append(BodyPartSpec(
                name: "mSkirt",
                channel: .skirt,
                parentName: "mPelvis",
                offsetFromParent: SIMD3<Float>(0, 0, -0.18 * s),
                scale: SIMD3<Float>(0.34 * s * p.bodyDepthScale, 0.40 * s * p.hipWidthScale * p.bodyWidthScale, 0.42 * s),
                params: skirtParams
            ))
        }

        let white = SIMD4<Float>(1, 1, 1, 1)
        var worldTransformsByBone: [String: [Float]] = [:]
        var verticesBySlot: [Int: [WorldLitVertex]] = [:]
        var indicesBySlot: [Int: [UInt32]] = [:]

        for part in parts {
            let slot = part.channel.teSlot
            var channelVerts = verticesBySlot[slot] ?? []
            var channelIndices = indicesBySlot[slot] ?? []
            let parentMatrix = part.parentName.flatMap { worldTransformsByBone[$0] } ?? pelvisRootMatrix
            let posDelta = bonePositionOverrides[part.name] ?? .zero
            let localTranslation = MeshSkinner.translation(
                part.offsetFromParent.x + posDelta.x,
                part.offsetFromParent.y + posDelta.y,
                part.offsetFromParent.z + posDelta.z
            )
            let jointLocal: [Float]
            if let overrideQuat = boneOverrides[part.name], overrideQuat != .identity {
                jointLocal = MeshSkinner.mul4(localTranslation, MeshSkinner.rotation(from: overrideQuat))
            } else {
                jointLocal = localTranslation
            }
            let jointWorld = MeshSkinner.mul4(parentMatrix, jointLocal)
            worldTransformsByBone[part.name] = jointWorld
            let partMesh = PrimVolume.build(params: part.params)
            for face in partMesh.faces {
                let baseVertex = UInt32(channelVerts.count)
                let vCount = face.vertexCount
                for i in 0 ..< vCount {
                    let lx = face.positions[i * 3] * part.scale.x
                    let ly = face.positions[i * 3 + 1] * part.scale.y
                    let lz = face.positions[i * 3 + 2] * part.scale.z
                    let pos = transformPoint(jointWorld, lx, ly, lz)
                    let nx = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3] : 0
                    let ny = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 1] : 0
                    let nz = (i * 3 + 2 < face.normals.count) ? face.normals[i * 3 + 2] : 1
                    let rotNorm = transformVector(jointWorld, nx, ny, nz)
                    let nLen = simd_length(rotNorm)
                    let finalNorm = nLen > 1e-5 ? (rotNorm / nLen) : SIMD3<Float>(0, 0, 1)
                    let u = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2] : 0
                    let v = (i * 2 + 1 < face.uvs.count) ? face.uvs[i * 2 + 1] : 0
                    channelVerts.append(WorldLitVertex(
                        position: pos,
                        normal: finalNorm,
                        color: white,
                        uv: SIMD2<Float>(u, v)
                    ))
                }
                if face.indices.isEmpty {
                    for i in 0 ..< vCount {
                        channelIndices.append(baseVertex + UInt32(i))
                    }
                } else {
                    for idx in face.indices where idx >= 0 && idx < vCount {
                        channelIndices.append(baseVertex + UInt32(idx))
                    }
                }
            }
            verticesBySlot[slot] = channelVerts
            indicesBySlot[slot] = channelIndices
        }

        var submeshes: [WorldBuiltSubmesh] = []
        submeshes.reserveCapacity(classicBodyChannels.count)
        for channel in classicBodyChannels {
            let slot = channel.teSlot
            guard let verts = verticesBySlot[slot],
                  let inds = indicesBySlot[slot],
                  !verts.isEmpty,
                  inds.count >= 3 else {
                continue
            }
            submeshes.append(WorldBuiltSubmesh(
                faceIndex: slot,
                vertices: verts,
                indices: inds
            ))
        }
        return submeshes
    }

    /// Build a combined articulated humanoid rig composed from
    /// `buildArticulatedAvatarSubmeshes` for backward-compatible callers.
    static func buildArticulatedAvatarRig(
        heightMeters: Float = 1.8,
        isAnimesh: Bool = false,
        isFlying: Bool = false,
        accentColor: SIMD4<Float> = SIMD4<Float>(0.24, 0.54, 0.84, 1.0),
        shapeVisualParams: [UInt8]? = nil,
        boneOverrides: [String: PoserQuat] = [:],
        bonePositionOverrides: [String: PoserPositionOffset] = [:]
    ) -> (vertices: [WorldLitVertex], indices: [UInt32]) {
        let submeshes = buildArticulatedAvatarSubmeshes(
            heightMeters: heightMeters,
            isAnimesh: isAnimesh,
            isFlying: isFlying,
            includeSkirt: false,
            shapeVisualParams: shapeVisualParams,
            boneOverrides: boneOverrides,
            bonePositionOverrides: bonePositionOverrides
        )
        var allVertices: [WorldLitVertex] = []
        var allIndices: [UInt32] = []
        for sub in submeshes {
            let baseVertex = UInt32(allVertices.count)
            let channelColor = fallbackColor(forBakedSlot: sub.faceIndex, accentColor: accentColor)
            for v in sub.vertices {
                allVertices.append(WorldLitVertex(
                    position: v.position,
                    normal: v.normal,
                    color: channelColor,
                    uv: v.uv
                ))
            }
            for idx in sub.indices {
                allIndices.append(baseVertex + idx)
            }
        }
        return (allVertices, allIndices)
    }

    /// Canonical attachment point label for `PoseRiggedUnifyPolicy.riggedBuild`.
    static func attachmentPointName(for pointId: Int) -> String? {
        guard pointId > 0 else { return nil }
        return OutfitActionPolicy.attachmentPoints.first { $0.id == pointId }?.label
    }

    /// Local-space bone offset (feet at z = 0) for a non-HUD SL attachment point ID
    /// (`1...30`, `39...55`), scaled by avatar height and flight posture.
    static func attachmentPointLocalOffset(
        for pointId: Int,
        heightMeters: Float = 1.8,
        isFlying: Bool = false
    ) -> SIMD3<Float> {
        let s = max(heightMeters, 0.5) / 1.8
        let armZ: Float = isFlying ? 1.22 * s : 1.16 * s
        let legZ: Float = isFlying ? 0.60 * s : 0.50 * s
        switch pointId {
        case 1: return SIMD3<Float>(0.10 * s, 0, 1.24 * s) // Chest
        case 2: return SIMD3<Float>(0, 0, 1.66 * s) // Skull
        case 3: return SIMD3<Float>(0, 0.24 * s, 1.38 * s) // Left Shoulder
        case 4: return SIMD3<Float>(0, -0.24 * s, 1.38 * s) // Right Shoulder
        case 5: return SIMD3<Float>(0.04 * s, 0.30 * s, armZ - 0.26 * s) // Left Hand
        case 6: return SIMD3<Float>(0.04 * s, -0.30 * s, armZ - 0.26 * s) // Right Hand
        case 7: return SIMD3<Float>(0.04 * s, 0.10 * s, 0.10 * s) // Left Foot
        case 8: return SIMD3<Float>(0.04 * s, -0.10 * s, 0.10 * s) // Right Foot
        case 9: return SIMD3<Float>(-0.10 * s, 0, 1.22 * s) // Spine
        case 10, 40: return SIMD3<Float>(0, 0, 0.94 * s) // Pelvis / Avatar Center
        case 11, 47, 52: return SIMD3<Float>(0.11 * s, 0, 1.54 * s) // Mouth / Jaw / Tongue
        case 12: return SIMD3<Float>(0.10 * s, 0, 1.50 * s) // Chin
        case 13, 48: return SIMD3<Float>(0, 0.11 * s, 1.58 * s) // Left Ear
        case 14, 49: return SIMD3<Float>(0, -0.11 * s, 1.58 * s) // Right Ear
        case 15, 50: return SIMD3<Float>(0.10 * s, 0.045 * s, 1.60 * s) // Left Eye
        case 16, 51: return SIMD3<Float>(0.10 * s, -0.045 * s, 1.60 * s) // Right Eye
        case 17: return SIMD3<Float>(0.12 * s, 0, 1.58 * s) // Nose
        case 18: return SIMD3<Float>(0, -0.27 * s, armZ) // R Upper Arm
        case 19: return SIMD3<Float>(0, -0.29 * s, armZ - 0.14 * s) // R Forearm
        case 20: return SIMD3<Float>(0, 0.27 * s, armZ) // L Upper Arm
        case 21: return SIMD3<Float>(0, 0.29 * s, armZ - 0.14 * s) // L Forearm
        case 22: return SIMD3<Float>(0, -0.16 * s, 0.90 * s) // Right Hip
        case 23: return SIMD3<Float>(0, -0.10 * s, legZ + 0.18 * s) // R Upper Leg
        case 24: return SIMD3<Float>(0, -0.10 * s, legZ - 0.14 * s) // R Lower Leg
        case 25: return SIMD3<Float>(0, 0.16 * s, 0.90 * s) // Left Hip
        case 26: return SIMD3<Float>(0, 0.10 * s, legZ + 0.18 * s) // L Upper Leg
        case 27: return SIMD3<Float>(0, 0.10 * s, legZ - 0.14 * s) // L Lower Leg
        case 28: return SIMD3<Float>(0.10 * s, 0, 1.06 * s) // Stomach
        case 29: return SIMD3<Float>(0.11 * s, 0.08 * s, 1.24 * s) // Left Pec
        case 30: return SIMD3<Float>(0.11 * s, -0.08 * s, 1.24 * s) // Right Pec
        case 39: return SIMD3<Float>(0, 0, 1.46 * s) // Neck
        case 41: return SIMD3<Float>(0.05 * s, 0.31 * s, armZ - 0.28 * s) // Left Ring Finger
        case 42: return SIMD3<Float>(0.05 * s, -0.31 * s, armZ - 0.28 * s) // Right Ring Finger
        case 43: return SIMD3<Float>(-0.14 * s, 0, 0.90 * s) // Tail Base
        case 44: return SIMD3<Float>(-0.36 * s, 0, 0.78 * s) // Tail Tip
        case 45: return SIMD3<Float>(-0.14 * s, 0.16 * s, 1.28 * s) // Left Wing
        case 46: return SIMD3<Float>(-0.14 * s, -0.16 * s, 1.28 * s) // Right Wing
        case 53: return SIMD3<Float>(0.06 * s, 0, 0.86 * s) // Groin
        case 54: return SIMD3<Float>(-0.10 * s, 0.10 * s, 0.10 * s) // Left Hind Foot
        case 55: return SIMD3<Float>(-0.10 * s, -0.10 * s, 0.10 * s) // Right Hind Foot
        default: return SIMD3<Float>(0, 0, 0.94 * s)
        }
    }

    /// Compute world-space model matrix for a non-HUD rigid attachment (`attachmentPoint > 0`,
    /// not skinned) anchored to its parent avatar's attachment-point bone transform.
    static func rigidAttachmentModelMatrix(
        attachment: WorldRenderPrim,
        parentAvatar: WorldRenderPrim,
        isFlying: Bool
    ) -> simd_float4x4 {
        let rigBasePos = SIMD3<Float>(
            parentAvatar.position.x,
            parentAvatar.position.y,
            parentAvatar.position.z - (parentAvatar.scale.z * 0.5)
        )
        let boneLocalOffset = attachmentPointLocalOffset(
            for: attachment.attachmentPoint,
            heightMeters: max(parentAvatar.scale.z, 0.5),
            isFlying: isFlying
        )
        let worldBonePos = rigBasePos + parentAvatar.rotation.act(boneLocalOffset)
        let localAttachmentOffset: SIMD3<Float>
        if let explicitOffset = attachment.attachmentLocalOffset,
           explicitOffset.x.isFinite && explicitOffset.y.isFinite && explicitOffset.z.isFinite {
            localAttachmentOffset = parentAvatar.rotation.act(explicitOffset)
        } else {
            let deltaFromParent = attachment.position - parentAvatar.position
            localAttachmentOffset = simd_length(deltaFromParent) <= 4.0
                ? deltaFromParent
                : SIMD3<Float>(0, 0, 0)
        }
        return WorldCameraMath.modelMatrix(
            position: worldBonePos + localAttachmentOffset,
            rotation: attachment.rotation,
            scale: attachment.scale
        )
    }

    /// Evaluate whether an avatar, rigged attachment, or animesh object should be
    /// rendered via the unified rigged/articulated pipeline using `PoseRiggedUnifyPolicy`.
    static func riggedDecision(
        for prim: WorldRenderPrim,
        ownerAvatar: WorldRenderPrim? = nil,
        selfLocalId: Int64?,
        cameraPosition: SIMD3<Float>,
        useGpu: Bool = false,
        jointCount: Int = 26
    ) -> PoseRiggedUnifyPolicy.RiggedBuild? {
        if prim.isAnimesh {
            guard PoseRiggedUnifyPolicy.tracksAnimesh(sculpt: prim.sculptKind) else {
                return nil
            }
            let dist = simd_length(prim.position - cameraPosition)
            return PoseRiggedUnifyPolicy.riggedBuild(
                objectLocalId: prim.localId,
                objectScaleZ: prim.scale.z,
                ownerAvatarLocalId: nil,
                ownerScaleZ: nil,
                selfLocalId: selfLocalId,
                isSelfAttachment: false,
                attachmentPointName: nil,
                useGpu: useGpu,
                jointCount: jointCount,
                progressiveStreaming: true,
                distance: dist
            )
        }
        if !prim.isAvatar && prim.attachmentPoint > 0 && !isHudAttachmentPoint(prim.attachmentPoint) && prim.hasSkin {
            let ownerId = ownerAvatar?.localId ?? (prim.parentId > 0 ? prim.parentId : prim.localId)
            let ownerScaleZ = ownerAvatar?.scale.z ?? max(prim.scale.z, 1.8)
            let ownerPos = ownerAvatar?.position ?? prim.position
            let dist = simd_length(ownerPos - cameraPosition)
            let isSelfAttach = (ownerAvatar?.isSelfAvatar == true) || (selfLocalId != nil && ownerId == selfLocalId)
            return PoseRiggedUnifyPolicy.riggedBuild(
                objectLocalId: prim.localId,
                objectScaleZ: prim.scale.z,
                ownerAvatarLocalId: ownerId,
                ownerScaleZ: ownerScaleZ,
                selfLocalId: selfLocalId,
                isSelfAttachment: isSelfAttach,
                attachmentPointName: attachmentPointName(for: prim.attachmentPoint),
                useGpu: useGpu,
                jointCount: jointCount,
                progressiveStreaming: true,
                distance: dist
            )
        }
        guard prim.isAvatar else { return nil }
        let dist = simd_length(prim.position - cameraPosition)
        return PoseRiggedUnifyPolicy.riggedBuild(
            objectLocalId: prim.localId,
            objectScaleZ: prim.scale.z,
            ownerAvatarLocalId: prim.localId,
            ownerScaleZ: prim.scale.z,
            selfLocalId: selfLocalId,
            isSelfAttachment: prim.isSelfAvatar,
            attachmentPointName: nil,
            useGpu: useGpu,
            jointCount: jointCount,
            progressiveStreaming: true,
            distance: dist
        )
    }

    private static func transformPoint(_ m: [Float], _ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        SIMD3<Float>(
            m[0] * x + m[4] * y + m[8] * z + m[12],
            m[1] * x + m[5] * y + m[9] * z + m[13],
            m[2] * x + m[6] * y + m[10] * z + m[14]
        )
    }

    private static func transformVector(_ m: [Float], _ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        SIMD3<Float>(
            m[0] * x + m[4] * y + m[8] * z,
            m[1] * x + m[5] * y + m[9] * z,
            m[2] * x + m[6] * y + m[10] * z
        )
    }
}

/// Mouselook self-visibility for world picking (Android
/// MouselookSelfVisibility + SharedViewportPickCoordinator
/// .effectiveIgnoreLocalId, 0c33d354): outside mouselook the
/// self avatar and worn body attachments stay pickable
/// (touch tap / long-press / alt-focus in iOS parameters);
/// in touch mouselook they are ignored unless showAll.
/// iOS has no visibility setting surface yet, so the host
/// passes Android's provider default (.hideAll); this enum
/// is the seam that setting will bind. HUD picks and
/// terrain / double-tap landing picks are separate paths
/// and are not filtered here.
enum MouselookSelfVisibility: Equatable, Hashable, Sendable {
    case showAll
    case hideAll
    case hideHeadOnly
}

enum SelfPickFilterPolicy {
    static func effectiveIgnoreLocalId(
        isMouselook: Bool,
        visibility: MouselookSelfVisibility,
        ownLocalId: Int64?
    ) -> Int64? {
        guard isMouselook else { return nil }
        switch visibility {
        case .showAll:
            return nil
        case .hideAll, .hideHeadOnly:
            return ownLocalId
        }
    }

    /// Local ids excluded from a world pick for an ignored
    /// self avatar: the avatar plus every descendant prim
    /// (worn attachment linksets root-parented to it, as
    /// Android WorldPicker skips attachRoot.parentId ==
    /// ignoreLocalId). Cycle-safe: the set only grows.
    static func excludedLocalIds(
        prims: [WorldRenderPrim],
        ignoreLocalId: Int64?
    ) -> Set<Int64> {
        guard let ignoreLocalId else { return [] }
        var excluded: Set<Int64> = [ignoreLocalId]
        var grew = true
        while grew {
            grew = false
            for prim in prims
                where !excluded.contains(prim.localId)
                && excluded.contains(prim.parentId) {
                excluded.insert(prim.localId)
                grew = true
            }
        }
        return excluded
    }
}

// MARK: - Ray Picking (pure Swift)

enum WorldSceneRayPicker {
    private struct BoxHit {
        var t: Float
        var face: Int
        var uv: SIMD2<Float>
    }

    /// Cast a ray from a viewport point (top-left origin, points) against scene prim OBBs,
    /// returning exact hit face index (SL box convention 0..5) and local UV/ST coordinates.
    static func pickPrim(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose,
        prims: [WorldRenderPrim]
    ) -> WorldPickResult? {
        guard viewportSize.x > 0 && viewportSize.y > 0 else { return nil }
        let ndcX = (point.x / viewportSize.x) * 2.0 - 1.0
        let ndcY = 1.0 - (point.y / viewportSize.y) * 2.0

        let fwd = simd_normalize(pose.center - pose.eye)
        let right = simd_normalize(simd_cross(fwd, pose.up))
        let camUp = simd_normalize(simd_cross(right, fwd))
        let halfFov = min(max(pose.fovDegrees * 0.5, 5.0), 85.0) * (.pi / 180.0)
        let tanHalf = tan(halfFov)
        let aspect = max(viewportSize.x / viewportSize.y, 0.2)

        let rayDir = simd_normalize(
            fwd + right * (ndcX * aspect * tanHalf) + camUp * (ndcY * tanHalf)
        )

        var bestHit: (prim: WorldRenderPrim, hit: BoxHit)?
        for prim in prims {
            let half = SIMD3<Float>(
                max(prim.scale.x * 0.5, 0.2),
                max(prim.scale.y * 0.5, 0.2),
                max(prim.scale.z * 0.5, 0.2)
            )
            let invRot = prim.rotation.inverse
            let localOrigin = invRot.act(pose.eye - prim.position)
            let localDir = invRot.act(rayDir)

            if let boxHit = intersectAABB(origin: localOrigin, dir: localDir, halfExtents: half),
               boxHit.t >= WorldCameraMath.nearPlaneMeters {
                if bestHit == nil || boxHit.t < bestHit!.hit.t {
                    bestHit = (prim, boxHit)
                }
            }
        }

        guard let best = bestHit else { return nil }
        return WorldPickResult(
            localId: best.prim.localId,
            fullId: best.prim.fullId,
            label: best.prim.name,
            isHudPrim: false,
            isAvatar: best.prim.isAvatar,
            isScripted: best.prim.isScripted,
            isAnimesh: best.prim.isAnimesh,
            hoverText: best.prim.hoverText,
            face: best.hit.face,
            uv: best.hit.uv,
            st: best.hit.uv,
            worldPosition: pose.eye + rayDir * best.hit.t,
            distanceMeters: best.hit.t,
            clickAction: best.prim.clickAction
        )
    }

    /// Cast a HUD-space orthographic ray via `UnifiedHudPresentationPolicy.pickRay`
    /// against all visible multi-prim HUD linksets (front-most HUD first), returning
    /// the exact picked root or child prim `localId`, `face`, `uv`, and `st`.
    static func pickHudPrim(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        plans: [WorldHudRenderLinksetPlan]
    ) -> WorldPickResult? {
        guard viewportSize.x > 0, viewportSize.y > 0, !plans.isEmpty else { return nil }
        let ndcX = Double((point.x / viewportSize.x) * 2.0 - 1.0)
        let ndcY = Double(1.0 - (point.y / viewportSize.y) * 2.0)
        let aspect = max(Double(viewportSize.x / viewportSize.y), 0.1)

        // Iterate front-most HUD linkset first so overlapping HUDs resolve in visual order.
        for plan in plans.reversed() {
            let ray = UnifiedHudPresentationPolicy.pickRay(
                ndcX: ndcX,
                ndcY: ndcY,
                extents: plan.linkset.extents,
                userScale: plan.userScale,
                offsetH: plan.offsetH,
                offsetV: plan.offsetV,
                anchorY: plan.linkset.anchorY,
                anchorZ: plan.linkset.anchorZ,
                aspect: aspect,
                paddingH: plan.paddingH,
                paddingTop: plan.paddingTop,
                paddingBottom: plan.paddingBottom
            )
            let rayOrigin = SIMD3<Float>(Float(ray.origin.x), Float(ray.origin.y), Float(ray.origin.z))
            let rayDir = SIMD3<Float>(Float(ray.direction.x), Float(ray.direction.y), Float(ray.direction.z))

            var bestHit: (prim: WorldRenderPrim, hit: BoxHit)?
            for prim in plan.linkset.prims {
                let half = SIMD3<Float>(
                    max(abs(prim.scale.x) * 0.5, 1e-4),
                    max(abs(prim.scale.y) * 0.5, 1e-4),
                    max(abs(prim.scale.z) * 0.5, 1e-4)
                )
                let invRot = prim.rotation.inverse
                let localOrigin = invRot.act(rayOrigin - prim.position)
                let localDir = invRot.act(rayDir)
                if let boxHit = intersectAABB(origin: localOrigin, dir: localDir, halfExtents: half),
                   boxHit.t >= 0 {
                    if bestHit == nil || boxHit.t < bestHit!.hit.t {
                        bestHit = (prim, boxHit)
                    }
                }
            }

            if let best = bestHit {
                let hitPos = rayOrigin + rayDir * best.hit.t
                let projectedTouch = UnifiedHudPresentationPolicy.touchPosition(
                    touchX: Double(point.x),
                    touchY: Double(point.y),
                    viewportWidth: Double(viewportSize.x),
                    viewportHeight: Double(viewportSize.y),
                    anchorY: plan.linkset.anchorY,
                    anchorZ: plan.linkset.anchorZ,
                    userScale: plan.userScale,
                    offsetH: plan.offsetH,
                    offsetV: plan.offsetV,
                    paddingH: plan.paddingH,
                    paddingTop: plan.paddingTop,
                    paddingBottom: plan.paddingBottom
                )
                let hudTouchPos = SIMD3<Float>(
                    Float(projectedTouch.x),
                    Float(projectedTouch.y),
                    Float(projectedTouch.z)
                )
                return WorldPickResult(
                    localId: best.prim.localId,
                    fullId: best.prim.fullId,
                    label: best.prim.name,
                    isHudPrim: true,
                    isAvatar: false,
                    isScripted: best.prim.isScripted,
                    isAnimesh: false,
                    hoverText: best.prim.hoverText,
                    face: best.hit.face,
                    uv: best.hit.uv,
                    st: best.hit.uv,
                    worldPosition: hitPos,
                    distanceMeters: best.hit.t,
                    clickAction: best.prim.clickAction,
                    hudRootLocalId: plan.linkset.rootLocalId,
                    hudTouchPosition: hudTouchPos
                )
            }
        }
        return nil
    }

    private static func intersectAABB(
        origin: SIMD3<Float>,
        dir: SIMD3<Float>,
        halfExtents: SIMD3<Float>
    ) -> BoxHit? {
        var tMin: Float = 0.0
        var tMax: Float = WorldCameraMath.farPlaneMeters
        var hitAxis = 2
        var hitSign: Float = 1.0

        for axis in 0 ..< 3 {
            let o = origin[axis]
            let d = dir[axis]
            let h = halfExtents[axis]
            if abs(d) < 1e-6 {
                if o < -h || o > h { return nil }
            } else {
                var t1 = (-h - o) / d
                var t2 = (h - o) / d
                var sign: Float = -1.0
                if t1 > t2 {
                    swap(&t1, &t2)
                    sign = 1.0
                }
                if t1 > tMin {
                    tMin = t1
                    hitAxis = axis
                    hitSign = sign
                }
                tMax = min(tMax, t2)
                if tMin > tMax { return nil }
            }
        }

        let localHit = origin + dir * tMin
        let nx = min(max((localHit.x / max(halfExtents.x, 1e-4)) * 0.5 + 0.5, 0), 1)
        let ny = min(max((localHit.y / max(halfExtents.y, 1e-4)) * 0.5 + 0.5, 0), 1)
        let nz = min(max((localHit.z / max(halfExtents.z, 1e-4)) * 0.5 + 0.5, 0), 1)

        // SL box face convention: 0 = +Z top, 1 = +Y north, 2 = +X east, 3 = -Y south, 4 = -X west, 5 = -Z bottom
        let face: Int
        let uv: SIMD2<Float>
        switch (hitAxis, hitSign > 0) {
        case (2, true):
            face = 0; uv = SIMD2<Float>(nx, ny)
        case (1, true):
            face = 1; uv = SIMD2<Float>(1.0 - nx, nz)
        case (0, true):
            face = 2; uv = SIMD2<Float>(ny, nz)
        case (1, false):
            face = 3; uv = SIMD2<Float>(nx, nz)
        case (0, false):
            face = 4; uv = SIMD2<Float>(1.0 - ny, nz)
        default:
            face = 5; uv = SIMD2<Float>(nx, 1.0 - ny)
        }
        return BoxHit(t: tMin, face: face, uv: uv)
    }
}

// MARK: - Orthographic HUD Slot Math & Multi-Prim Ray Picking (pure Swift)

/// Pure-Swift orthographic HUD coordinate math shared by `FilamentWorldRenderEngine`,
/// `MetalWorldRenderEngine`, and `WorldHudRayPicker`.
///
/// Second Life HUD coordinate convention:
/// - Vertical screen span is 1.0 unit (`+Z` up, `[-0.5, +0.5]`).
/// - Horizontal screen span is `aspect` (`+Y` left, `-Y` right, `[-aspect/2, +aspect/2]`).
/// - Depth is `+X` into the screen (smaller `X` is closer to the viewer).
enum WorldHudMath {
    static let cameraEye = SIMD3<Float>(-10.0, 0.0, 0.0)
    static let cameraCenter = SIMD3<Float>(0.0, 0.0, 0.0)
    static let cameraUp = SIMD3<Float>(0.0, 0.0, 1.0)
    static let nearPlane: Float = 0.1
    static let farPlane: Float = 20.0

    struct OrthoFrustum: Equatable {
        var left: Float
        var right: Float
        var bottom: Float
        var top: Float
        var near: Float
        var far: Float
    }

    /// Second Life HUD attachment slot anchor in HUD space (slots 31...38).
    static func slotAnchor(attachmentPoint: Int, aspect: Float) -> SIMD3<Float> {
        let halfW = max(aspect, 0.2) * 0.5
        switch attachmentPoint {
        case 31: // HUD Center 2
            return SIMD3<Float>(0, 0, 0)
        case 32: // HUD Top Right
            return SIMD3<Float>(0, -halfW, 0.5)
        case 33: // HUD Top
            return SIMD3<Float>(0, 0, 0.5)
        case 34: // HUD Top Left
            return SIMD3<Float>(0, halfW, 0.5)
        case 35: // HUD Center
            return SIMD3<Float>(0, 0, 0)
        case 36: // HUD Bottom Left
            return SIMD3<Float>(0, halfW, -0.5)
        case 37: // HUD Bottom
            return SIMD3<Float>(0, 0, -0.5)
        case 38: // HUD Bottom Right
            return SIMD3<Float>(0, -halfW, -0.5)
        default:
            return SIMD3<Float>(0, 0, 0)
        }
    }

    /// Compute the orthographic HUD camera frustum combining viewport aspect with
    /// `WorldHudLayoutState` scale and pan offsets.
    static func orthoFrustum(aspect: Float, layout: WorldHudLayoutState) -> OrthoFrustum {
        let safeAspect = max(aspect, 0.2)
        let safeScale = max(layout.scale, WorldHudLayoutState.scaleMin)
        let baseHalfH: Float = 0.5
        let baseHalfW: Float = 0.5 * safeAspect
        let halfH = baseHalfH / safeScale
        let halfW = baseHalfW / safeScale
        let panX = layout.offsetX * baseHalfW * 0.5
        let panY = layout.offsetY * baseHalfH * 0.5
        return OrthoFrustum(
            left: -halfW - panX,
            right: halfW - panX,
            bottom: -halfH + panY,
            top: halfH + panY,
            near: nearPlane,
            far: farPlane
        )
    }

    /// Right-handed look-at view matrix for the HUD orthographic camera.
    static func viewMatrix() -> simd_float4x4 {
        let pose = WorldEngineCameraPose(
            eye: cameraEye,
            center: cameraCenter,
            up: cameraUp,
            fovDegrees: 60.0
        )
        return WorldCameraMath.viewMatrix(pose: pose)
    }

    /// Right-handed orthographic projection matrix for Metal NDC (`z` in `[0, 1]`).
    static func orthographicMatrix(frustum: OrthoFrustum) -> simd_float4x4 {
        let rl = max(frustum.right - frustum.left, 1e-4)
        let tb = max(frustum.top - frustum.bottom, 1e-4)
        let fn = max(frustum.far - frustum.near, 1e-4)
        return simd_float4x4(columns: (
            SIMD4<Float>(2.0 / rl, 0, 0, 0),
            SIMD4<Float>(0, 2.0 / tb, 0, 0),
            SIMD4<Float>(0, 0, -1.0 / fn, 0),
            SIMD4<Float>(
                -(frustum.right + frustum.left) / rl,
                -(frustum.top + frustum.bottom) / tb,
                -frustum.near / fn,
                1.0
            )
        ))
    }

    /// Walk `parentId` links within `hudPrimsById` to find the root HUD `localId`.
    static func hudRootId(
        for prim: WorldRenderPrim,
        hudPrimsById: [Int64: WorldRenderPrim],
        wornHudIds: Set<Int64>
    ) -> Int64? {
        if wornHudIds.contains(prim.localId) {
            return prim.localId
        }
        var currentParentId = prim.parentId
        var hops = 0
        while currentParentId > 0 && hops < 16 {
            if wornHudIds.contains(currentParentId) {
                return currentParentId
            }
            guard let parent = hudPrimsById[currentParentId] else {
                return nil
            }
            currentParentId = parent.parentId
            hops += 1
        }
        return nil
    }

    /// Filter `hudPrims` down to prims belonging to currently visible HUD roots.
    static func visibleHudPrims(
        hudPrims: [WorldRenderPrim],
        layout: WorldHudLayoutState
    ) -> [WorldRenderPrim] {
        let visibleRoots = layout.visibleHudRootIds
        guard !visibleRoots.isEmpty, !hudPrims.isEmpty else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: hudPrims.map { ($0.localId, $0) })
        let wornIds = Set(layout.wornHuds.map(\.localId))
        return hudPrims.filter { prim in
            guard let rootId = hudRootId(for: prim, hudPrimsById: byId, wornHudIds: wornIds) else {
                return false
            }
            return visibleRoots.contains(rootId)
        }
    }

    /// Compose the HUD-space model matrix for a HUD root or child prim anchored at its slot.
    static func hudPrimModelMatrix(prim: WorldRenderPrim, aspect: Float) -> simd_float4x4 {
        let anchor = slotAnchor(attachmentPoint: prim.attachmentPoint, aspect: aspect)
        let worldPos = anchor + prim.position
        return WorldCameraMath.modelMatrix(
            position: worldPos,
            rotation: prim.rotation,
            scale: prim.scale
        )
    }

    /// Project a HUD-space point into viewport points (top-left origin, y down).
    static func projectToViewport(
        hudPoint: SIMD3<Float>,
        viewportSize: SIMD2<Float>,
        layout: WorldHudLayoutState
    ) -> SIMD2<Float> {
        let aspect = max(viewportSize.x / max(viewportSize.y, 1.0), 0.2)
        let frustum = orthoFrustum(aspect: aspect, layout: layout)
        // Camera right = (0, -1, 0), up = (0, 0, 1).
        let screenX = -hudPoint.y
        let screenY = hudPoint.z
        let ndcX = ((screenX - frustum.left) / max(frustum.right - frustum.left, 1e-4)) * 2.0 - 1.0
        let ndcY = ((screenY - frustum.bottom) / max(frustum.top - frustum.bottom, 1e-4)) * 2.0 - 1.0
        let px = (ndcX * 0.5 + 0.5) * viewportSize.x
        let py = (0.5 - ndcY * 0.5) * viewportSize.y
        return SIMD2<Float>(px, py)
    }

    /// Apply Second Life TextureEntry UV transform (rotate about `(0.5, 0.5)`, repeat, offset)
    /// to convert raw surface `st` into `llDetectedTouchUV`.
    static func applyFaceUvTransform(
        st: SIMD2<Float>,
        appearance: WorldPrimFaceAppearance
    ) -> SIMD2<Float> {
        let centered = st - SIMD2<Float>(0.5, 0.5)
        let c = cos(appearance.rotation)
        let s = sin(appearance.rotation)
        let rotated = SIMD2<Float>(
            centered.x * c - centered.y * s,
            centered.x * s + centered.y * c
        )
        return SIMD2<Float>(
            rotated.x * appearance.repeatU + 0.5 + appearance.offsetU,
            rotated.y * appearance.repeatV + 0.5 + appearance.offsetV
        )
    }
}

/// Orthographic multi-prim HUD ray picker testing all visible HUD prim submesh triangles
/// in depth order and returning exact child `localId`, `face`, `uv`, and `st`.
enum WorldHudRayPicker {
    private struct TriangleHit {
        var tWorld: Float
        var prim: WorldRenderPrim
        var faceIndex: Int
        var st: SIMD2<Float>
        var uv: SIMD2<Float>
        var hudPosition: SIMD3<Float>
    }

    static func pickHudPrim(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        layout: WorldHudLayoutState,
        hudPrims: [WorldRenderPrim],
        meshSupply: WaterPrimMeshSupply? = nil
    ) -> WorldPickResult? {
        guard viewportSize.x > 0 && viewportSize.y > 0 else { return nil }
        let visiblePrims = WorldHudMath.visibleHudPrims(hudPrims: hudPrims, layout: layout)
        guard !visiblePrims.isEmpty else { return nil }

        let aspect = max(viewportSize.x / max(viewportSize.y, 1.0), 0.2)
        let frustum = WorldHudMath.orthoFrustum(aspect: aspect, layout: layout)
        let ndcX = (point.x / viewportSize.x) * 2.0 - 1.0
        let ndcY = 1.0 - (point.y / viewportSize.y) * 2.0
        let screenX = frustum.left + (ndcX * 0.5 + 0.5) * (frustum.right - frustum.left)
        let screenY = frustum.bottom + (ndcY * 0.5 + 0.5) * (frustum.top - frustum.bottom)

        // Orthographic ray in SL HUD space (camera right = -Y, up = +Z, forward = +X).
        let rayOrigin = SIMD3<Float>(WorldHudMath.cameraEye.x, -screenX, screenY)
        let rayDir = SIMD3<Float>(1.0, 0.0, 0.0)

        var bestHit: TriangleHit?

        for prim in visiblePrims {
            let model = WorldHudMath.hudPrimModelMatrix(prim: prim, aspect: aspect)
            let det = simd_determinant(model)
            guard det.isFinite && abs(det) > 1e-12 else { continue }
            let invModel = model.inverse

            let localOrigin4 = invModel * SIMD4<Float>(rayOrigin, 1.0)
            let localDir4 = invModel * SIMD4<Float>(rayDir, 0.0)
            let localOrigin = SIMD3<Float>(localOrigin4.x, localOrigin4.y, localOrigin4.z)
            let localDir = SIMD3<Float>(localDir4.x, localDir4.y, localDir4.z)
            guard simd_length_squared(localDir) > 1e-12 else { continue }

            let submeshes = WorldPrimGeometryBuilder.buildSubmeshes(for: prim, meshSupply: meshSupply)
            for sub in submeshes {
                let appearance = prim.appearance(forFace: sub.faceIndex)
                if appearance.color.w <= 0.01 || appearance.textureId == AvatarTextureSlots.imgInvisible {
                    continue
                }
                let verts = sub.vertices
                let indices = sub.indices
                let triCount = indices.count / 3
                guard triCount > 0 else { continue }

                for tri in 0 ..< triCount {
                    let i0 = Int(indices[tri * 3])
                    let i1 = Int(indices[tri * 3 + 1])
                    let i2 = Int(indices[tri * 3 + 2])
                    guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }
                    let v0 = verts[i0]
                    let v1 = verts[i1]
                    let v2 = verts[i2]

                    guard let hit = intersectTriangle(
                        origin: localOrigin,
                        dir: localDir,
                        p0: v0.position,
                        p1: v1.position,
                        p2: v2.position
                    ) else {
                        continue
                    }

                    let localHitPos = localOrigin + localDir * hit.t
                    let hudPos4 = model * SIMD4<Float>(localHitPos, 1.0)
                    let hudPos = SIMD3<Float>(hudPos4.x, hudPos4.y, hudPos4.z)
                    let tWorld = hudPos.x - rayOrigin.x
                    guard tWorld >= WorldHudMath.nearPlane && tWorld <= WorldHudMath.farPlane else {
                        continue
                    }

                    if let currentBest = bestHit, tWorld >= currentBest.tWorld {
                        continue
                    }

                    let w0 = 1.0 - hit.u - hit.v
                    let rawSt = v0.uv * w0 + v1.uv * hit.u + v2.uv * hit.v
                    let st = SIMD2<Float>(
                        min(max(rawSt.x, 0.0), 1.0),
                        min(max(rawSt.y, 0.0), 1.0)
                    )
                    let uv = WorldHudMath.applyFaceUvTransform(st: st, appearance: appearance)
                    bestHit = TriangleHit(
                        tWorld: tWorld,
                        prim: prim,
                        faceIndex: sub.faceIndex,
                        st: st,
                        uv: uv,
                        hudPosition: hudPos
                    )
                }
            }
        }

        guard let best = bestHit else { return nil }
        return WorldPickResult(
            localId: best.prim.localId,
            fullId: best.prim.fullId,
            label: best.prim.name,
            isHudPrim: true,
            isAvatar: false,
            isScripted: best.prim.isScripted,
            isAnimesh: false,
            hoverText: best.prim.hoverText,
            face: best.faceIndex,
            uv: best.uv,
            st: best.st,
            worldPosition: best.hudPosition,
            distanceMeters: best.tWorld,
            clickAction: best.prim.clickAction
        )
    }

    private static func intersectTriangle(
        origin: SIMD3<Float>,
        dir: SIMD3<Float>,
        p0: SIMD3<Float>,
        p1: SIMD3<Float>,
        p2: SIMD3<Float>
    ) -> (t: Float, u: Float, v: Float)? {
        let e1 = p1 - p0
        let e2 = p2 - p0
        let pvec = simd_cross(dir, e2)
        let det = simd_dot(e1, pvec)
        if abs(det) < 1e-7 {
            return nil
        }
        let invDet = 1.0 / det
        let tvec = origin - p0
        let u = simd_dot(tvec, pvec) * invDet
        if u < -1e-5 || u > 1.0 + 1e-5 {
            return nil
        }
        let qvec = simd_cross(tvec, e1)
        let v = simd_dot(dir, qvec) * invDet
        if v < -1e-5 || u + v > 1.0 + 1e-5 {
            return nil
        }
        let t = simd_dot(e2, qvec) * invDet
        if t < 0.0 {
            return nil
        }
        return (t, min(max(u, 0.0), 1.0), min(max(v, 0.0), 1.0))
    }
}

// MARK: - Pure-Swift Water Prim Buffer Cache & Instanced Batching Helpers

/// Cached GPU buffer entry for a single marked water prim surface.
struct WaterPrimBufferCacheEntry<BufferPair> {
    let localId: Int64
    let fingerprint: Int
    let indexCount: Int
    let buffers: BufferPair
}

/// Pure-Swift fingerprint & reuse cache for per-water-prim GPU vertex/index buffer pairs.
/// Parameterized by `BufferPair` so `MetalWorldRenderEngine` stores `(MTLBuffer, MTLBuffer)`
/// while `LinkpointCore` unit tests verify cache reuse, invalidation, and teardown without a GPU.
struct WaterPrimBufferCache<BufferPair> {
    private(set) var entries: [Int64: WaterPrimBufferCacheEntry<BufferPair>] = [:]
    private(set) var orderedLocalIds: [Int64] = []
    private(set) var buildCount: Int = 0
    private(set) var reuseCount: Int = 0

    static func fingerprint(for waterPrim: WorldWaterPrimSurface) -> Int {
        var hasher = Hasher()
        hasher.combine(waterPrim.localId)
        hasher.combine(waterPrim.fullId)
        hasher.combine(waterPrim.waterHeight.bitPattern)
        hasher.combine(waterPrim.tintColor.x.bitPattern)
        hasher.combine(waterPrim.tintColor.y.bitPattern)
        hasher.combine(waterPrim.tintColor.z.bitPattern)
        hasher.combine(waterPrim.tintColor.w.bitPattern)
        hasher.combine(waterPrim.positions.count)
        for value in waterPrim.positions {
            hasher.combine(value.bitPattern)
        }
        hasher.combine(waterPrim.indices.count)
        for idx in waterPrim.indices {
            hasher.combine(idx)
        }
        return hasher.finalize()
    }

    static func buildVertices(for waterPrim: WorldWaterPrimSurface) -> [WorldLitVertex] {
        let vCount = waterPrim.positions.count / 3
        guard vCount >= 3, waterPrim.indices.count >= 3 else { return [] }
        var verts: [WorldLitVertex] = []
        verts.reserveCapacity(vCount)
        for i in 0 ..< vCount {
            verts.append(WorldLitVertex(
                position: SIMD3<Float>(
                    waterPrim.positions[i * 3],
                    waterPrim.positions[i * 3 + 1],
                    waterPrim.waterHeight
                ),
                normal: SIMD3<Float>(0, 0, 1),
                color: waterPrim.tintColor,
                uv: SIMD2<Float>(0, 0)
            ))
        }
        return verts
    }

    mutating func sync(
        waterPrims: [WorldWaterPrimSurface],
        makeBuffers: (_ vertices: [WorldLitVertex], _ indices: [UInt32]) -> BufferPair?
    ) {
        var nextEntries: [Int64: WaterPrimBufferCacheEntry<BufferPair>] = [:]
        nextEntries.reserveCapacity(waterPrims.count)
        var nextOrder: [Int64] = []
        nextOrder.reserveCapacity(waterPrims.count)

        for waterPrim in waterPrims {
            let vCount = waterPrim.positions.count / 3
            guard vCount >= 3, waterPrim.indices.count >= 3 else { continue }
            let fp = Self.fingerprint(for: waterPrim)
            if let existing = entries[waterPrim.localId], existing.fingerprint == fp {
                nextEntries[waterPrim.localId] = existing
                nextOrder.append(waterPrim.localId)
                reuseCount += 1
                continue
            }
            let verts = Self.buildVertices(for: waterPrim)
            guard !verts.isEmpty,
                  let pair = makeBuffers(verts, waterPrim.indices) else {
                continue
            }
            nextEntries[waterPrim.localId] = WaterPrimBufferCacheEntry(
                localId: waterPrim.localId,
                fingerprint: fp,
                indexCount: waterPrim.indices.count,
                buffers: pair
            )
            nextOrder.append(waterPrim.localId)
            buildCount += 1
        }

        entries = nextEntries
        orderedLocalIds = nextOrder
    }

    var orderedEntries: [WaterPrimBufferCacheEntry<BufferPair>] {
        orderedLocalIds.compactMap { entries[$0] }
    }

    mutating func clear() {
        entries.removeAll()
        orderedLocalIds.removeAll()
    }
}

/// One instanced draw batch referencing a contiguous slice of packed per-instance uniforms.
struct InstancedDrawBatch<Key: Hashable> {
    let key: Key
    let firstInstance: Int
    let instanceCount: Int
}

/// Packed instanced draw plan produced by `InstancedDrawBatchBuilder`.
struct InstancedDrawBatchPlan<Key: Hashable, Uniform> {
    let instances: [Uniform]
    let batches: [InstancedDrawBatch<Key>]
}

/// Pure-Swift instanced draw-batch grouping helper.
/// Preserves first-seen batch order while grouping identical `(geometry, texture)` keys
/// into contiguous slices of packed per-instance uniforms.
struct InstancedDrawBatchBuilder<Key: Hashable, Uniform> {
    private var orderedKeys: [Key] = []
    private var buckets: [Key: [Uniform]] = [:]

    mutating func reset() {
        orderedKeys.removeAll(keepingCapacity: true)
        buckets.removeAll(keepingCapacity: true)
    }

    mutating func append(key: Key, uniform: Uniform) {
        if buckets[key] == nil {
            orderedKeys.append(key)
            buckets[key] = [uniform]
        } else {
            buckets[key]?.append(uniform)
        }
    }

    func buildPlan() -> InstancedDrawBatchPlan<Key, Uniform> {
        var totalCount = 0
        for key in orderedKeys {
            totalCount += buckets[key]?.count ?? 0
        }
        var packed: [Uniform] = []
        packed.reserveCapacity(totalCount)
        var batches: [InstancedDrawBatch<Key>] = []
        batches.reserveCapacity(orderedKeys.count)
        for key in orderedKeys {
            guard let items = buckets[key], !items.isEmpty else { continue }
            let first = packed.count
            packed.append(contentsOf: items)
            batches.append(InstancedDrawBatch(
                key: key,
                firstInstance: first,
                instanceCount: items.count
            ))
        }
        return InstancedDrawBatchPlan(instances: packed, batches: batches)
    }
}

// MARK: - Pure-Swift Headless / Base Engine Logic

/// Pure-Swift implementation of the shared `WorldRenderEngine` state machine.
/// Used directly in SwiftPM unit tests and composed by `MetalWorldRenderEngine`
/// so camera coupling, movement integration, HUD layout, and picking stay
/// identical across backends.
class BaseWorldRenderEngine: WorldRenderEngine {
    let backend: RenderBackend
    var engineLabel: String { backend.shortLabel }
    private(set) var isRunning: Bool = false

    var cameraState = CameraRigCouplingState()
    var avatarPosition: SIMD3<Float> = SIMD3<Float>(128.0, 128.0, WorldProceduralGeometry.terrainHeight(x: 128.0, y: 128.0))
    var avatarYaw: Float = 0
    var hoverHeight: Float = 0
    var isFlying: Bool = false
    var fovDegrees: Float = 60.0
    var disableCameraConstraints: Bool = false {
        didSet {
            cameraState.disableCameraConstraints = disableCameraConstraints
        }
    }

    private(set) var hudLayout = WorldHudLayoutState()
    private(set) var hudVisibilityState = UnifiedHudPresentationPolicy.VisibilityState()
    private(set) var hudLinksets: [WorldHudLinkset] = []
    private(set) var hudPrimLocalIds: Set<Int64> = []
    var hudSafeAreaInsets = WorldHudSafeAreaInsets() {
        didSet {
            if hudSafeAreaInsets != oldValue {
                noteHudOverlayChanged()
            }
        }
    }

    var stereoPreviewEnabled: Bool = false
    private(set) var hudOverlayRevision: UInt64 = 0
    var hasVisibleHuds: Bool {
        !hudLayout.suppressedForSnapshot
            && !hudLayout.suppressedByRlva
            && !hudLayout.suppressedByUser
            && !hudLayout.suppressedByMouselook
            && !visibleHudLinksets().isEmpty
    }

    var nameTagSettings: WorldBillboardLabelSettings = .defaultSettings {
        didSet {
            if nameTagSettings != oldValue {
                noteHudOverlayChanged()
            }
        }
    }

    var privacyShieldActive: Bool = false {
        didSet {
            if privacyShieldActive != oldValue {
                noteHudOverlayChanged()
            }
        }
    }

    var rlvaHideNames: Bool = false {
        didSet {
            if rlvaHideNames != oldValue {
                noteHudOverlayChanged()
            }
        }
    }

    var rlvaCanReceiveChat: Bool = true {
        didSet {
            if rlvaCanReceiveChat != oldValue {
                noteHudOverlayChanged()
            }
        }
    }

    var effectiveNameTagSettings: WorldBillboardLabelSettings {
        nameTagSettings.effective(
            privacyShieldActive: privacyShieldActive,
            rlvaHideNames: rlvaHideNames,
            rlvaCanReceiveChat: rlvaCanReceiveChat
        )
    }

    var hasVisibleInWorldLabels: Bool {
        WorldBillboardLabelProjector.hasEligibleLabels(
            prims: scenePrims,
            settings: effectiveNameTagSettings,
            overheadChatUtterances: overheadChatSnapshot(
                nowMs: Self.epochNowMs()
            ),
            nowMs: Self.epochNowMs()
        )
    }

    // Session 1793: c938 buffer owned by the
    // base engine; gate-off retains utterances
    // (snapshot seam), matching Android.
    let overheadChatBuffer = OverheadChatBuffer()

    static func epochNowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    func recordOverheadChat(
        _ utterance: OverheadChatUtterance
    ) {
        overheadChatBuffer.record(utterance)
        noteHudOverlayChanged()
    }

    func overheadChatSnapshot(
        nowMs: Int64
    ) -> [UUID: [OverheadChatUtterance]] {
        overheadChatBuffer.snapshotActive(
            settings: effectiveNameTagSettings,
            nowMs: nowMs
        )
    }

    func purgeMutedOverheadChat(
        _ isMuted: (UUID, String, UUID?) -> Bool
    ) {
        overheadChatBuffer.purgeMuted(isMuted)
        noteHudOverlayChanged()
    }

    /// Shared decoded CPU texture & geometry pool reused by Filament, Reduced Metal, and the HUD overlay.
    let resourcePool: SharedRenderResourcePool
    var skyConfig = WorldSkyConfig()
    var gizmoState = WorldGizmoState()
    private(set) var scenePrims: [WorldRenderPrim] = WorldProceduralGeometry.starterRegionPrims()
    private(set) var hudPrims: [WorldRenderPrim] = []
    private(set) var hasLiveSceneSnapshot: Bool = false
    private(set) var terrainHeights: [Float] = []
    private(set) var waterState: WorldWaterSurfaceState = .default
    private(set) var waterPrims: [WorldWaterPrimSurface] = []
    private(set) var animeshRecords: [WorldAnimeshRecord] = []
    private(set) var hudTextureIds: [Int64: UUID] = [:]
    private(set) var selfAvatarLocalId: Int64?
    private(set) var selfPoserOverrides = PoseRiggedUnifyPolicy.SelfPoserOverrides()
    private(set) var selfShapePreviewVisualParams: [UInt8]?
    private(set) var selfAvatarRigRevision: UInt64 = 0
    private(set) var lastSyncedSceneVersion: Int64 = -1
    private var hasSyncedLiveScene: Bool = false
    /// Total number of full scene cache rebuilds (`rebuildSceneCaches()`).
    private(set) var sceneCacheRebuildCount: Int = 0
    /// Total number of incremental scene cache diff syncs applied without clearing the octree.
    private(set) var incrementalSceneSyncCount: Int = 0
    /// Number of prims added or modified during the most recent incremental scene sync.
    private(set) var lastIncrementalUpsertCount: Int = 0
    /// Number of vanished prims removed during the most recent incremental scene sync.
    private(set) var lastIncrementalRemoveCount: Int = 0
    /// Whether the most recent `syncLiveScene` call modified `scenePrims`.
    private(set) var lastSyncChangedPrims: Bool = false
    /// Whether the most recent `syncLiveScene` call modified HUD layout or HUD prims.
    private(set) var lastSyncChangedHuds: Bool = false
    private(set) var appliedGraphicsSettings: GraphicsQualitySnapshot = GraphicsPreset.recommended.toSnapshot()
    private(set) var highlightTransparentEnabled: Bool = false
    private(set) var beaconSettings: BeaconOverlaySettings = .default
    private(set) var activeSoundObjectIds: Set<UUID> = []
    private(set) var cinematicLook: ResolvedCinematicLook = CinematicLookState().resolve()
    private(set) var effectiveDepthOfFieldEnabled: Bool = false
    private(set) var isDepthOfFieldThermalCapped: Bool = false
    private(set) var isFreezeFrameActive: Bool = false
    var onLiveDofFocusDistanceChanged: ((Double) -> Void)?
    private(set) var studioLightState = StudioLightState()
    var thermalTierOverride: ThermalHeadroomTier?
    var batterySaverOverride: Bool?

    /// Precomputed prim `simd_float4x4` model matrices keyed by `localId` (updated on scene sync).
    private(set) var cachedPrimModelMatrices: [Int64: simd_float4x4] = [:]
    /// Fast `localId -> WorldRenderPrim` lookup table synchronized with `scenePrims`.
    private(set) var primsByLocalId: [Int64: WorldRenderPrim] = [:]
    /// Precomputed set of marked water prim local IDs hidden from the opaque pass.
    private(set) var waterHiddenLocalIds: Set<Int64> = []
    /// Octree-backed spatial index queried each frame via `SharedSceneCuller.collectCandidates`.
    let sceneCullIndex = SceneStore()
    /// Effective draw distance (meters) used for frustum & octree range culling.
    var drawDistanceMeters: Float

    /// Texture fetch source (e.g. `CommerceInventoryStore.textureFetchSource`) driving `SharedTextureStreamer`.
    var textureFetchSource: TextureFetchSource?
    /// Optional cached mesh/sculpt geometry supply shared with `WaterPrimRenderer`.
    var meshSupply: WaterPrimMeshSupply?
    /// Backend-agnostic per-avatar pose coordinator shared by Metal and Filament renderers.
    let avatarPoseCoordinator = AvatarPoseCoordinator()

    /// Measured FPS supplied by the concrete renderer subclass.
    var measuredFps: Int = 0
    /// Measured VRAM MB supplied by the concrete renderer subclass.
    var measuredVramMb: Int = 0
    /// Measured culled object count from the active culling pipeline.
    var measuredCulledCount: Int = 0
    /// Optional per-frame drawn object count supplied by the active culling pipeline.
    var measuredDrawnCount: Int?
    /// Optional per-frame drawn records supplied by the active culling pipeline.
    var measuredDrawnRecords: [DiagnosticDrawnRecord]?
    /// Optional per-frame visible avatar count supplied by the active culling pipeline.
    var measuredAvatarCount: Int?
    /// Optional render-pipeline & post-processing telemetry supplied by the active engine.
    var pipelineTelemetry: RenderPipelineTelemetry?
    /// Shared zero-allocation rolling frame pacing telemetry collector.
    let framePacingTelemetry = FramePacingTelemetry()
    /// Latest 1 Hz rolling frame performance telemetry snapshot published by the active engine.
    var frameTelemetry: FramePerformanceTelemetry?

    /// Optional locomotion snapshot provider polled once per frame by active engines.
    var locomotionProvider: (() -> MovementLocomotionState)?
    /// Optional callback fired with measured FPS (~1 Hz) for adaptive quality.
    var onFpsSample: ((Int) -> Void)?
    /// Callback fired only when the evaluated self `AvatarComplexityReport` changes.
    var onSelfAvatarComplexityChanged: ((AvatarComplexityReport?, UInt64) -> Void)?
    /// Optional callback fired whenever camera coupling updates the avatar heading.
    var onCoupledAvatarYawChanged: ((Float) -> Void)?
    /// Optional callback fired whenever HUD layout or scene targets change (to invalidate a11y nodes).
    var onVirtualNodesInvalidated: (() -> Void)?
    /// Reason-tagged variant of `onVirtualNodesInvalidated` distinguishing throttled scene-sync
    /// invalidations from immediate user HUD gesture invalidations.
    var onVirtualNodesInvalidatedWithReason: ((VirtualNodeInvalidationReason) -> Void)?
    /// Optional callback fired whenever HUD overlay visibility, linksets, or transforms change.
    var onHudOverlayChanged: (() -> Void)?
    /// Optional callback fired whenever `scenePrims` updates (consumed by visionOS RealityKit sync).
    var onScenePrimsUpdated: (([WorldRenderPrim]) -> Void)?
    /// Optional callback fired whenever a camera transition (e.g. sit camera) produces a VoiceOver announcement.
    var onCameraAnnouncement: ((String) -> Void)?

    init(
        backend: RenderBackend = .metalReduced,
        resourcePool: SharedRenderResourcePool = SharedRenderResourcePool(
            maxTexturePoolBytes: WorldRenderSceneDefaults.maxTexturePoolBytes
        )
    ) {
        self.backend = backend
        self.resourcePool = resourcePool
        self.drawDistanceMeters = backend == .metalReduced ? 128.0 : 256.0
        rebuildSceneCaches()
    }

    private func notifyVirtualNodesInvalidated(reason: VirtualNodeInvalidationReason) {
        onVirtualNodesInvalidatedWithReason?(reason)
        onVirtualNodesInvalidated?()
    }

    private func makeSceneCullObject(for prim: WorldRenderPrim) -> SceneCullObject {
        let cullSculptKind: SceneSculptKind
        switch prim.sculptKind {
        case .mesh:
            cullSculptKind = .mesh
        case .other:
            cullSculptKind = prim.sculptAssetId != nil ? .sculpt : .prim
        case .none:
            cullSculptKind = prim.sculptAssetId != nil ? .mesh : .prim
        }
        return SceneCullObject(
            localId: prim.localId,
            fullId: prim.fullId ?? UUID(),
            isAvatar: prim.isAvatar,
            parentId: prim.parentId > 0 ? prim.parentId : nil,
            attachmentPoint: prim.attachmentPoint > 0 ? prim.attachmentPoint : nil,
            isHud: !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint),
            position: prim.position,
            rotation: prim.rotation,
            scale: prim.scale,
            sculptKind: cullSculptKind
        )
    }

    private func isHudCandidatePrim(_ prim: WorldRenderPrim) -> Bool {
        if !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) {
            return true
        }
        if hudPrimLocalIds.contains(prim.localId) {
            return true
        }
        if prim.parentId > 0 && hudPrimLocalIds.contains(prim.parentId) {
            return true
        }
        return false
    }

    /// Rebuild cached prim model matrices, lookup maps, and the `SceneStore` index.
    func rebuildSceneCaches() {
        sceneCacheRebuildCount += 1
        cachedPrimModelMatrices.removeAll(keepingCapacity: true)
        primsByLocalId.removeAll(keepingCapacity: true)
        waterHiddenLocalIds.removeAll(keepingCapacity: true)
        sceneCullIndex.clear()

        for prim in scenePrims {
            cachedPrimModelMatrices[prim.localId] = WorldCameraMath.modelMatrix(
                position: prim.position,
                rotation: prim.rotation,
                scale: prim.scale
            )
            primsByLocalId[prim.localId] = prim
            if prim.isWaterPrim {
                waterHiddenLocalIds.insert(prim.localId)
            }
            sceneCullIndex.upsert(makeSceneCullObject(for: prim))
        }
        rebuildHudLinksets()
    }

    /// Incrementally diff `newPrims` against `primsByLocalId`, updating only added, modified,
    /// or removed prims without calling `sceneCullIndex.clear()`.
    private func applyIncrementalSceneDiff(
        newPrims: [WorldRenderPrim]
    ) -> (primsChanged: Bool, hudPrimsChanged: Bool) {
        var seenIds = Set<Int64>()
        seenIds.reserveCapacity(newPrims.count)

        var upsertedCount = 0
        var removedCount = 0
        var hudPrimsChanged = false

        for prim in newPrims {
            seenIds.insert(prim.localId)
            if let existing = primsByLocalId[prim.localId] {
                if existing == prim {
                    continue
                }
                primsByLocalId[prim.localId] = prim
                if existing.position != prim.position
                    || existing.rotation != prim.rotation
                    || existing.scale != prim.scale {
                    cachedPrimModelMatrices[prim.localId] = WorldCameraMath.modelMatrix(
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: prim.scale
                    )
                }
                if existing.isWaterPrim != prim.isWaterPrim {
                    if prim.isWaterPrim {
                        waterHiddenLocalIds.insert(prim.localId)
                    } else {
                        waterHiddenLocalIds.remove(prim.localId)
                    }
                }
                sceneCullIndex.upsert(makeSceneCullObject(for: prim))
                if isHudCandidatePrim(existing) || isHudCandidatePrim(prim) {
                    hudPrimsChanged = true
                }
                upsertedCount += 1
            } else {
                primsByLocalId[prim.localId] = prim
                cachedPrimModelMatrices[prim.localId] = WorldCameraMath.modelMatrix(
                    position: prim.position,
                    rotation: prim.rotation,
                    scale: prim.scale
                )
                if prim.isWaterPrim {
                    waterHiddenLocalIds.insert(prim.localId)
                }
                sceneCullIndex.upsert(makeSceneCullObject(for: prim))
                if isHudCandidatePrim(prim) {
                    hudPrimsChanged = true
                }
                upsertedCount += 1
            }
        }

        if seenIds.count < primsByLocalId.count {
            let vanishedIds = primsByLocalId.keys.filter { !seenIds.contains($0) }
            for id in vanishedIds {
                let removed = primsByLocalId.removeValue(forKey: id)
                cachedPrimModelMatrices.removeValue(forKey: id)
                waterHiddenLocalIds.remove(id)
                sceneCullIndex.remove(localId: id)
                if hudPrimLocalIds.contains(id) || removed.map(isHudCandidatePrim) == true {
                    hudPrimsChanged = true
                }
                removedCount += 1
            }
        }

        incrementalSceneSyncCount += 1
        lastIncrementalUpsertCount = upsertedCount
        lastIncrementalRemoveCount = removedCount
        let primsChanged = upsertedCount > 0 || removedCount > 0
        return (primsChanged, hudPrimsChanged)
    }

    private func noteHudOverlayChanged() {
        hudOverlayRevision &+= 1
        onHudOverlayChanged?()
    }

    private static func rotatedHalfExtents(scale: SIMD3<Float>, rotation: simd_quatf) -> UnifiedHudPresentationPolicy.Vec3 {
        let hx = Double(UnifiedHudPresentationPolicy.clampScaleMagnitude(Double(abs(scale.x)))) * 0.5
        let hy = Double(UnifiedHudPresentationPolicy.clampScaleMagnitude(Double(abs(scale.y)))) * 0.5
        let hz = Double(UnifiedHudPresentationPolicy.clampScaleMagnitude(Double(abs(scale.z)))) * 0.5
        let rotMat = simd_float3x3(rotation)
        let rx = abs(Double(rotMat.columns.0.x)) * hx
            + abs(Double(rotMat.columns.1.x)) * hy
            + abs(Double(rotMat.columns.2.x)) * hz
        let ry = abs(Double(rotMat.columns.0.y)) * hx
            + abs(Double(rotMat.columns.1.y)) * hy
            + abs(Double(rotMat.columns.2.y)) * hz
        let rz = abs(Double(rotMat.columns.0.z)) * hx
            + abs(Double(rotMat.columns.1.z)) * hy
            + abs(Double(rotMat.columns.2.z)) * hz
        return UnifiedHudPresentationPolicy.Vec3(x: rx, y: ry, z: rz)
    }

    /// Group worn HUD root and child prims into `WorldHudLinkset` records and synchronize
    /// `UnifiedHudPresentationPolicy.VisibilityState`.
    func rebuildHudLinksets() {
        var primById: [Int64: WorldRenderPrim] = [:]
        primById.reserveCapacity(scenePrims.count)
        for prim in scenePrims {
            primById[prim.localId] = prim
        }

        // Identify HUD roots: non-avatar prims on HUD attachment points whose parent is not another HUD prim.
        var hudRootsById: [Int64: WorldRenderPrim] = [:]
        var orderedRootIds: [Int64] = []
        for prim in scenePrims where !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) {
            let parentIsHud: Bool
            if prim.parentId > 0, let parent = primById[prim.parentId],
               !parent.isAvatar && isHudAttachmentPoint(parent.attachmentPoint) {
                parentIsHud = true
            } else {
                parentIsHud = false
            }
            if !parentIsHud {
                hudRootsById[prim.localId] = prim
                orderedRootIds.append(prim.localId)
            }
        }

        func resolveHudRootId(for prim: WorldRenderPrim) -> Int64? {
            if hudRootsById[prim.localId] != nil {
                return prim.localId
            }
            var currentParent = prim.parentId
            var hops = 0
            while currentParent > 0 && hops < 16 {
                if hudRootsById[currentParent] != nil {
                    return currentParent
                }
                guard let parent = primById[currentParent] else { break }
                currentParent = parent.parentId
                hops += 1
            }
            return nil
        }

        var membersByRoot: [Int64: [WorldRenderPrim]] = [:]
        var nextHudPrimIds: Set<Int64> = []
        for prim in scenePrims where !prim.isAvatar {
            if let rootId = resolveHudRootId(for: prim) {
                membersByRoot[rootId, default: []].append(prim)
                nextHudPrimIds.insert(prim.localId)
            }
        }

        var builtLinksets: [WorldHudLinkset] = []
        builtLinksets.reserveCapacity(orderedRootIds.count)
        let labelByRootId = Dictionary(uniqueKeysWithValues: hudLayout.wornHuds.map { ($0.localId, $0.label) })

        for rootId in orderedRootIds {
            guard let root = hudRootsById[rootId] else { continue }
            let members = membersByRoot[rootId] ?? [root]
            let placements: [UnifiedHudPresentationPolicy.PrimPlacement] = members.map { prim in
                UnifiedHudPresentationPolicy.PrimPlacement(
                    localId: UInt64(bitPattern: prim.localId),
                    position: UnifiedHudPresentationPolicy.Vec3(
                        x: Double(prim.position.x),
                        y: Double(prim.position.y),
                        z: Double(prim.position.z)
                    ),
                    scale: UnifiedHudPresentationPolicy.Vec3(
                        x: Double(prim.scale.x),
                        y: Double(prim.scale.y),
                        z: Double(prim.scale.z)
                    ),
                    halfExtents: Self.rotatedHalfExtents(scale: prim.scale, rotation: prim.rotation)
                )
            }
            let extentsResult = UnifiedHudPresentationPolicy.extents(placements: placements)
            let fallbackExtents = UnifiedHudPresentationPolicy.Extents(
                min: UnifiedHudPresentationPolicy.Vec3(x: -0.05, y: -0.1, z: -0.1),
                max: UnifiedHudPresentationPolicy.Vec3(x: 0.05, y: 0.1, z: 0.1)
            )
            let anchor = HudAttachmentAnchor.anchor(for: root.attachmentPoint)
            builtLinksets.append(WorldHudLinkset(
                rootLocalId: rootId,
                label: labelByRootId[rootId] ?? root.name,
                attachmentPoint: root.attachmentPoint,
                anchorY: anchor.anchorY,
                anchorZ: anchor.anchorZ,
                prims: members,
                extents: extentsResult.extents ?? fallbackExtents,
                excludedPrimCount: extentsResult.excludedCount,
                clampedPrimCount: extentsResult.clampedCount
            ))
        }

        hudPrimLocalIds = nextHudPrimIds
        hudLinksets = builtLinksets

        // Sync visibility state with currently worn HUD roots without overriding manual hides or active suppression.
        let activeRootUIds = Set(builtLinksets.map { UInt64(bitPattern: $0.rootLocalId) })
        for existingId in hudVisibilityState.visibleIds where !activeRootUIds.contains(existingId) {
            hudVisibilityState.setVisible(existingId, false)
        }
        if hudSuppressionToken == nil {
            for linkset in builtLinksets {
                let uid = UInt64(bitPattern: linkset.rootLocalId)
                if !hudVisibilityState.visibleIds.contains(uid)
                    && !hudVisibilityState.manuallyHiddenIds.contains(uid) {
                    hudVisibilityState.setVisible(uid, true)
                }
            }
        }
        if let displayedId = hudLayout.displayedHudId {
            hudVisibilityState.setActiveEdit(UInt64(bitPattern: displayedId))
        } else {
            hudVisibilityState.setActiveEdit(nil)
        }
        noteHudOverlayChanged()
    }

    private var hudSuppressionToken: UnifiedHudPresentationPolicy.SuppressionToken?

    private func visibleHudLinksets() -> [WorldHudLinkset] {
        let linksetByUid = Dictionary(
            uniqueKeysWithValues: hudLinksets.map { (UInt64(bitPattern: $0.rootLocalId), $0) }
        )
        return hudVisibilityState.visibleIds.compactMap { linksetByUid[$0] }
    }

    func setHudVisible(localId: Int64, visible: Bool) {
        let uid = UInt64(bitPattern: localId)
        hudSuppressionToken = nil
        hudVisibilityState.setVisible(uid, visible)
        if !visible && hudLayout.displayedHudId == localId {
            hudLayout.selectHud(localId: nil)
        }
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func visibleHudRenderPlans(
        viewportSize: SIMD2<Float>,
        elapsedSeconds: Double = 0
    ) -> [WorldHudRenderLinksetPlan] {
        guard !hudLayout.suppressedForSnapshot,
              !hudLayout.suppressedByRlva,
              !hudLayout.suppressedByUser,
              !hudLayout.suppressedByMouselook else { return [] }
        let vpW = Double(max(viewportSize.x, 1))
        let vpH = Double(max(viewportSize.y, 1))
        let aspect = max(vpW / vpH, 0.1)
        let padding = UnifiedHudPresentationPolicy.edgePadding(
            safeAreaTop: hudSafeAreaInsets.top,
            safeAreaBottom: hudSafeAreaInsets.bottom,
            safeAreaLeading: hudSafeAreaInsets.leading,
            safeAreaTrailing: hudSafeAreaInsets.trailing,
            viewportWidth: vpW,
            viewportHeight: vpH
        )
        let visible = visibleHudLinksets()
        var plans: [WorldHudRenderLinksetPlan] = []
        plans.reserveCapacity(visible.count)
        for (layerIndex, linkset) in visible.enumerated() {
            let isEditTarget = hudLayout.displayedHudId == linkset.rootLocalId
            let userScale = isEditTarget ? Double(hudLayout.scale) : 1.0
            let offsetH = isEditTarget ? Double(-hudLayout.offsetX) * aspect * 0.5 : 0.0
            let offsetV = isEditTarget ? Double(-hudLayout.offsetY) * 0.5 : 0.0
            let zOffset = Double(layerIndex) * UnifiedHudPresentationPolicy.layerZStep
            let matrix = UnifiedHudPresentationPolicy.fitMatrix(
                extents: linkset.extents,
                userScale: userScale,
                offsetH: offsetH,
                offsetV: offsetV,
                anchorY: linkset.anchorY,
                anchorZ: linkset.anchorZ,
                aspect: aspect,
                zOffset: zOffset,
                paddingH: padding.horizontal,
                paddingTop: padding.top,
                paddingBottom: padding.bottom
            )
            let texAnimMembers: [UnifiedHudPresentationPolicy.TexAnimMember] = linkset.prims.compactMap { prim in
                guard let anim = prim.textureAnim, anim.isEnabled else { return nil }
                let faces: [Int]
                if anim.face == WorldPrimTextureAnim.allSidesFace || anim.face == 255 {
                    let explicit = Array(prim.faceAppearances.keys).sorted()
                    faces = explicit.isEmpty ? [0] : explicit
                } else {
                    faces = [anim.face]
                }
                return UnifiedHudPresentationPolicy.TexAnimMember(
                    localId: UInt64(bitPattern: prim.localId),
                    animEnabled: true,
                    appliesToFaces: faces
                )
            }
            let steps = UnifiedHudPresentationPolicy.texAnimSteps(
                members: texAnimMembers,
                elapsedSeconds: elapsedSeconds
            )
            plans.append(WorldHudRenderLinksetPlan(
                linkset: linkset,
                userScale: userScale,
                offsetH: offsetH,
                offsetV: offsetV,
                paddingH: padding.horizontal,
                paddingTop: padding.top,
                paddingBottom: padding.bottom,
                zOffset: zOffset,
                fitMatrix: matrix,
                isActiveEdit: isEditTarget,
                texAnimSteps: steps
            ))
        }
        return plans
    }

    func projectedHudHoverLabels(viewportSize: SIMD2<Float>) -> [UnifiedHudPresentationPolicy.HoverLabel] {
        let plans = visibleHudRenderPlans(viewportSize: viewportSize, elapsedSeconds: 0)
        guard !plans.isEmpty else { return [] }
        let matrixByUid = Dictionary(
            uniqueKeysWithValues: plans.map { (UInt64(bitPattern: $0.linkset.rootLocalId), $0.fitMatrix) }
        )
        let hudOrder = plans.map { UInt64(bitPattern: $0.linkset.rootLocalId) }
        var hoverPrims: [UnifiedHudPresentationPolicy.HoverPrim] = []
        for plan in plans {
            let hudUid = UInt64(bitPattern: plan.linkset.rootLocalId)
            for prim in plan.linkset.prims {
                guard let text = prim.hoverText, !text.isEmpty else { continue }
                hoverPrims.append(UnifiedHudPresentationPolicy.HoverPrim(
                    localId: UInt64(bitPattern: prim.localId),
                    hudId: hudUid,
                    position: UnifiedHudPresentationPolicy.Vec3(
                        x: Double(prim.position.x),
                        y: Double(prim.position.y),
                        z: Double(prim.position.z)
                    ),
                    halfExtents: Self.rotatedHalfExtents(scale: prim.scale, rotation: prim.rotation),
                    text: text,
                    textAlpha: Double(prim.hoverTextAlpha),
                    isWaterMarker: prim.isWaterPrim
                ))
            }
        }
        return UnifiedHudPresentationPolicy.hoverLabels(
            prims: hoverPrims,
            hudOrder: hudOrder,
            matrixForHud: { matrixByUid[$0] },
            viewportWidth: Double(viewportSize.x),
            viewportHeight: Double(viewportSize.y),
            safeAreaTop: hudSafeAreaInsets.top
        )
    }

    func projectedWorldLabels(
        viewportSize: SIMD2<Float>,
        settings: WorldOverlayLabelSettings
    ) -> [WorldProjectedLabel] {
        let clampedSettings = settings.clamped()
        guard clampedSettings.hasAnyLabelsEnabled,
              viewportSize.x.isFinite, viewportSize.y.isFinite,
              viewportSize.x > 0, viewportSize.y > 0,
              !scenePrims.isEmpty else {
            return []
        }

        let pose = cameraPose
        let fwdRaw = pose.center - pose.eye
        let fwdLen = simd_length(fwdRaw)
        guard fwdLen > 1e-6 else { return [] }
        let fwd = fwdRaw / fwdLen

        var rightRaw = simd_cross(fwd, pose.up)
        if simd_length(rightRaw) <= 1e-6 {
            rightRaw = simd_cross(fwd, SIMD3<Float>(0, 1, 0))
        }
        let rightLen = simd_length(rightRaw)
        guard rightLen > 1e-6 else { return [] }
        let right = rightRaw / rightLen
        let camUp = simd_normalize(simd_cross(right, fwd))

        let halfFovDeg = min(max(pose.fovDegrees * 0.5, 5.0), 85.0)
        let tanHalfFov = tan(halfFovDeg * (.pi / 180.0))
        let safeAspect = max(viewportSize.x / viewportSize.y, 0.2)
        let nearPlane = WorldCameraMath.nearPlaneMeters

        let showAvatars = clampedSettings.nameTagMode != .off
        let avatarMaxDistance: Float = clampedSettings.nameTagMode == .nearbyOnly
            ? min(clampedSettings.maxLabelDistanceMeters, WorldOverlayLabelSettings.nearbyAvatarMaxDistanceMeters)
            : clampedSettings.maxLabelDistanceMeters
        let objectMaxDistance: Float = clampedSettings.maxLabelDistanceMeters
        let friendRgb = clampedSettings.friendHighlightColor.rgb

        var candidates: [WorldProjectedLabel] = []
        candidates.reserveCapacity(min(scenePrims.count, clampedSettings.maxVisibleLabels * 2))

        for prim in scenePrims {
            if prim.isAvatar {
                guard showAvatars, !prim.isSelfAvatar else { continue }

                let avatarHeight = min(max(prim.scale.z, 0.6), 4.0)
                let anchorWorld = SIMD3<Float>(
                    prim.position.x,
                    prim.position.y,
                    prim.position.z + avatarHeight * 0.5 + 0.35
                )

                let rel = anchorWorld - pose.eye
                let zCam = simd_dot(rel, fwd)
                guard zCam > nearPlane else { continue }

                let dist = simd_length(rel)
                guard dist <= avatarMaxDistance else { continue }

                let ndcX = simd_dot(rel, right) / (zCam * safeAspect * tanHalfFov)
                let ndcY = simd_dot(rel, camUp) / (zCam * tanHalfFov)
                guard ndcX.isFinite, ndcY.isFinite, abs(ndcX) <= 1.15, abs(ndcY) <= 1.15 else {
                    continue
                }

                let screenX = (ndcX + 1.0) * 0.5 * viewportSize.x
                let screenY = (1.0 - ndcY) * 0.5 * viewportSize.y
                let fadeAlpha = Self.labelDistanceFadeAlpha(distance: dist, maxDistance: avatarMaxDistance)
                guard fadeAlpha > 0.001 else { continue }

                let rawDisplay = prim.avatarDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackName = prim.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let primaryText: String
                if let rawDisplay, !rawDisplay.isEmpty {
                    primaryText = rawDisplay
                } else if !fallbackName.isEmpty {
                    primaryText = fallbackName
                } else {
                    primaryText = "Avatar \(prim.localId)"
                }

                let secondaryText: String?
                if clampedSettings.showUsername,
                   let rawUsername = prim.avatarUsername?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawUsername.isEmpty,
                   rawUsername.lowercased() != primaryText.lowercased() {
                    secondaryText = rawUsername
                } else {
                    secondaryText = nil
                }

                let distanceText: String? = clampedSettings.showDistance
                    ? Self.formatLabelDistanceMeters(dist)
                    : nil

                let labelColor = prim.isFriend ? friendRgb : SIMD3<Float>(1.0, 1.0, 1.0)

                candidates.append(WorldProjectedLabel(
                    localId: prim.localId,
                    kind: .avatarNameTag,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    distanceMeters: dist,
                    distanceText: distanceText,
                    screenX: screenX,
                    screenY: screenY,
                    depthMeters: zCam,
                    color: labelColor,
                    alpha: fadeAlpha,
                    isFriend: prim.isFriend
                ))
            } else {
                guard clampedSettings.showFloatingObjectText else { continue }
                guard !isHudAttachmentPoint(prim.attachmentPoint) else { continue }
                guard !prim.isWaterPrim, !WaterPrim.isWaterMarker(prim.hoverText) else { continue }
                guard prim.hoverTextAlpha > 0.001 else { continue }
                guard let rawText = prim.hoverText,
                      !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }

                let halfExtents = Self.rotatedHalfExtents(scale: prim.scale, rotation: prim.rotation)
                let verticalHalf = max(Float(halfExtents.z), 0.08)
                let anchorWorld = SIMD3<Float>(
                    prim.position.x,
                    prim.position.y,
                    prim.position.z + verticalHalf + 0.25
                )

                let rel = anchorWorld - pose.eye
                let zCam = simd_dot(rel, fwd)
                guard zCam > nearPlane else { continue }

                let dist = simd_length(rel)
                guard dist <= objectMaxDistance else { continue }

                let ndcX = simd_dot(rel, right) / (zCam * safeAspect * tanHalfFov)
                let ndcY = simd_dot(rel, camUp) / (zCam * tanHalfFov)
                guard ndcX.isFinite, ndcY.isFinite, abs(ndcX) <= 1.15, abs(ndcY) <= 1.15 else {
                    continue
                }

                let screenX = (ndcX + 1.0) * 0.5 * viewportSize.x
                let screenY = (1.0 - ndcY) * 0.5 * viewportSize.y
                let fadeAlpha = Self.labelDistanceFadeAlpha(distance: dist, maxDistance: objectMaxDistance)
                let combinedAlpha = min(max(prim.hoverTextAlpha, 0.0), 1.0) * fadeAlpha
                guard combinedAlpha > 0.001 else { continue }

                let clampedColor = SIMD3<Float>(
                    min(max(prim.hoverTextColor.x, 0.0), 1.0),
                    min(max(prim.hoverTextColor.y, 0.0), 1.0),
                    min(max(prim.hoverTextColor.z, 0.0), 1.0)
                )

                candidates.append(WorldProjectedLabel(
                    localId: prim.localId,
                    kind: .objectHoverText,
                    primaryText: rawText,
                    secondaryText: nil,
                    distanceMeters: dist,
                    distanceText: nil,
                    screenX: screenX,
                    screenY: screenY,
                    depthMeters: zCam,
                    color: clampedColor,
                    alpha: combinedAlpha,
                    isFriend: false
                ))
            }
        }

        guard !candidates.isEmpty else { return [] }

        // Cap to nearest N labels so crowded regions do not stall SwiftUI Canvas redraws.
        if candidates.count > clampedSettings.maxVisibleLabels {
            candidates.sort { lhs, rhs in
                if lhs.distanceMeters != rhs.distanceMeters {
                    return lhs.distanceMeters < rhs.distanceMeters
                }
                return lhs.localId < rhs.localId
            }
            candidates.removeSubrange(clampedSettings.maxVisibleLabels...)
        }

        // Sort back-to-front so closer tags draw above distant tags.
        candidates.sort { lhs, rhs in
            if lhs.depthMeters != rhs.depthMeters {
                return lhs.depthMeters > rhs.depthMeters
            }
            return lhs.localId < rhs.localId
        }
        return candidates
    }

    private static func labelDistanceFadeAlpha(distance: Float, maxDistance: Float) -> Float {
        guard maxDistance > 0 else { return 0 }
        let fadeStart = maxDistance * 0.75
        if distance <= fadeStart {
            return 1.0
        }
        if distance >= maxDistance {
            return 0.0
        }
        let span = max(maxDistance - fadeStart, 0.001)
        return min(max(1.0 - (distance - fadeStart) / span, 0.0), 1.0)
    }

    private static func formatLabelDistanceMeters(_ distance: Float) -> String {
        if distance < 10.0 {
            return String(format: "%.1f m", distance)
        }
        return "\(Int(distance.rounded())) m"
    }

    func suppressHudsTemporarilyForSnapshot() -> UnifiedHudPresentationPolicy.SuppressionToken {
        let token = hudVisibilityState.suppressAllTemporarily()
        hudSuppressionToken = token
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
        return token
    }

    @discardableResult
    func restoreHudsAfterSnapshot(
        _ token: UnifiedHudPresentationPolicy.SuppressionToken
    ) -> UnifiedHudPresentationPolicy.RestoreOutcome {
        let wornIds: Set<UInt64> = Set(hudLinksets.map { UInt64(bitPattern: $0.rootLocalId) })
        let outcome = hudVisibilityState.restore(token, wornIds: wornIds)
        if case .restored = outcome {
            hudSuppressionToken = nil
            if let activeEdit = hudVisibilityState.activeEditHudId {
                hudLayout.selectHud(localId: Int64(bitPattern: activeEdit))
            }
            noteHudOverlayChanged()
            notifyVirtualNodesInvalidated(reason: .hudGesture)
        }
        return outcome
    }

    func invalidateHudSuppressionForBackground() {
        hudSuppressionToken = nil
        hudVisibilityState.invalidateSuppressionForBackground()
        noteHudOverlayChanged()
    }

    /// Step per-avatar and animesh poses in `avatarPoseCoordinator`, evaluating
    /// weighted Second Life ARC scores via `AvatarComplexityCalculator` against
    /// `avatarPoseCoordinator.maxAvatarComplexity` and publishing self complexity
    /// reports only when changed.
    func stepAvatarPoses(dt: Float, cameraPosition: SIMD3<Float>) {
        var activePoseOwners: Set<Int64> = []
        let bodyAttachmentsByOwner = AvatarComplexityCalculator.bodyAttachmentsByOwner(in: scenePrims)
        let triangleLookup: (WorldRenderPrim) -> Int = { [meshSupply] prim in
            if let assetId = prim.sculptAssetId, let mesh = meshSupply?.peek(assetId: assetId) {
                return AvatarComplexityCalculator.meshTriangleCount(mesh)
            }
            return AvatarComplexityCalculator.defaultTriangleEstimate(for: prim)
        }
        var evaluatedSelfReport: AvatarComplexityReport?

        for prim in scenePrims {
            let isTrackedAnimesh = prim.isAnimesh && PoseRiggedUnifyPolicy.tracksAnimesh(sculpt: prim.sculptKind)
            guard prim.isAvatar || isTrackedAnimesh else { continue }
            activePoseOwners.insert(prim.localId)
            let isSelf = prim.isSelfAvatar || (selfAvatarLocalId != nil && prim.localId == selfAvatarLocalId)
            let avatarIsFlying = isSelf ? (isFlying || prim.isFlying) : prim.isFlying
            let isJellyDolled: Bool
            if prim.isAvatar {
                let report = AvatarComplexityCalculator.evaluate(
                    avatar: prim,
                    bodyAttachments: bodyAttachmentsByOwner[prim.localId] ?? [],
                    triangleLookup: triangleLookup,
                    maxComplexity: avatarPoseCoordinator.maxAvatarComplexity,
                    isSelf: isSelf,
                    isFriend: prim.isFriend,
                    alwaysShowFriends: avatarPoseCoordinator.alwaysShowFriends
                )
                if isSelf {
                    evaluatedSelfReport = report
                }
                let effectiveMaxArc = avatarPoseCoordinator.maxAvatarComplexity <= 0
                    ? Int.max
                    : avatarPoseCoordinator.maxAvatarComplexity
                let resolvedByPolicy = AvatarRenderExceptionPolicy.resolveJellyDolled(
                    isAvatar: prim.isAvatar,
                    isSelf: isSelf,
                    avatarId: prim.fullId,
                    estimatedArc: report.score,
                    maxAvatarComplexity: effectiveMaxArc,
                    overrides: avatarPoseCoordinator.avatarRenderOverrides,
                    isFriend: prim.isFriend,
                    alwaysShowFriends: avatarPoseCoordinator.alwaysShowFriends
                )
                let hasAlwaysRenderOverride = prim.fullId.flatMap {
                    avatarPoseCoordinator.avatarRenderOverrides[$0]
                } == .alwaysRender
                isJellyDolled = resolvedByPolicy || (!hasAlwaysRenderOverride && report.isCrasherSpike)
            } else {
                isJellyDolled = false
            }
            let dVec = prim.position - cameraPosition
            let withinDist = isSelf || PoseRiggedUnifyPolicy.withinReskinDistance(
                dx: dVec.x,
                dy: dVec.y,
                dz: dVec.z,
                isGpuSkinned: false,
                maxSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance,
                maxGpuSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance
            )
            let hasExistingState = avatarPoseCoordinator.hasState(for: prim.localId)
            let jellyDollChanged = hasExistingState
                && avatarPoseCoordinator.state(for: prim.localId).jellyDolled != isJellyDolled
            if withinDist || !hasExistingState || jellyDollChanged {
                avatarPoseCoordinator.updateAvatarPose(
                    localId: prim.localId,
                    position: prim.position,
                    velocity: prim.velocity,
                    dt: dt,
                    isFlying: avatarIsFlying,
                    jellyDolled: isJellyDolled
                )
            }
        }
        if avatarPoseCoordinator.updateSelfComplexity(evaluatedSelfReport) {
            onSelfAvatarComplexityChanged?(evaluatedSelfReport, lastSyncedSceneVersion)
        }
        avatarPoseCoordinator.pruneAvatars(keeping: activePoseOwners)
    }

    /// Query visible prims and avatars via `SceneStore` + `FrustumCuller.fromCamera`.
    func queryVisibleScene(
        pose: WorldEngineCameraPose,
        viewportAspect: Float,
        drawDistanceMeters overrideDrawDistance: Float? = nil
    ) -> SceneCullingResult {
        let effectiveDrawDistance = max(overrideDrawDistance ?? drawDistanceMeters, 1.0)
        let frustumPose = CameraPose(
            eye: pose.eye,
            center: pose.center,
            up: pose.up,
            fovYDegrees: pose.fovDegrees
        )
        let culler = FrustumCuller.fromCamera(
            pose: frustumPose,
            aspect: max(viewportAspect, 0.2),
            near: WorldCameraMath.nearPlaneMeters,
            far: effectiveDrawDistance
        )
        let resolvedSelfId = selfAvatarLocalId ?? scenePrims.first(where: \.isSelfAvatar)?.localId
        return SharedSceneCuller.collectCandidates(
            index: sceneCullIndex,
            camera: pose.eye,
            drawDistanceMeters: effectiveDrawDistance,
            culler: culler,
            filter: .allowAll,
            selfLocalId: resolvedSelfId,
            isMouselook: cameraState.mode == .mouselook,
            waterHiddenLocalIds: waterHiddenLocalIds,
            isJellyDolled: { [avatarPoseCoordinator] id in
                avatarPoseCoordinator.hasState(for: id) && avatarPoseCoordinator.state(for: id).jellyDolled
            }
        )
    }

    /// Record live culling counts into `BaseWorldRenderEngine` diagnostics
    /// without allocating per-object `DiagnosticDrawnRecord` arrays.
    func recordCullingDiagnostics(from result: SceneCullingResult) {
        measuredCulledCount = result.culledCount
        measuredAvatarCount = result.avatarsCount
        measuredDrawnCount = result.candidates.count
    }

    var cameraPose: WorldEngineCameraPose {
        WorldCameraMath.resolveCameraPose(
            cameraState: cameraState,
            avatarPosition: avatarPosition,
            hoverHeight: hoverHeight,
            fovDegrees: fovDegrees,
            constraintsDisabled: disableCameraConstraints
        )
    }

    var diagnosticsSnapshot: SceneDiagnosticsSnapshot {
        let drawnCount = measuredDrawnCount ?? measuredDrawnRecords?.count ?? scenePrims.count
        let avatarCount = measuredAvatarCount ?? scenePrims.filter(\.isAvatar).count
        let jellyDollCount = avatarPoseCoordinator.trackedAvatarIds.reduce(0) { acc, id in
            acc + (avatarPoseCoordinator.state(for: id).jellyDolled ? 1 : 0)
        }
        return SceneDiagnostics.buildSnapshot(
            backend: backend,
            drawnCount: drawnCount,
            objectsInRegion: scenePrims.count,
            culled: measuredCulledCount,
            avatars: avatarCount,
            jellyDolls: jellyDollCount,
            fps: measuredFps,
            vramUsedMb: measuredVramMb,
            pipelineTelemetry: pipelineTelemetry,
            frameTelemetry: frameTelemetry
        )
    }

    func start() {
        isRunning = true
    }

    var hasCustomSelfAvatarRig: Bool {
        selfShapePreviewVisualParams != nil
            || !selfPoserOverrides.overrides(isSelf: true).isEmpty
            || !selfPoserOverrides.positionOverrides(isSelf: true).isEmpty
    }

    func updateSelfPoserOverrides(
        _ overrides: [String: PoserQuat],
        positions: [String: PoserPositionOffset] = [:]
    ) {
        let rotationsChanged = PoseRiggedUnifyPolicy.shouldForwardPoserState(
            old: selfPoserOverrides.map,
            new: overrides
        )
        let positionsChanged = PoseRiggedUnifyPolicy.shouldForwardPoserState(
            old: selfPoserOverrides.positionMap,
            new: positions
        )
        guard rotationsChanged || positionsChanged else {
            return
        }
        let trackedIds = selfAvatarLocalId.map { [$0] } ?? []
        _ = selfPoserOverrides.set(rotations: overrides, positions: positions, trackedAvatarIds: trackedIds)
        avatarPoseCoordinator.selfPoserOverrides = overrides
        avatarPoseCoordinator.selfPoserPositionOverrides = positions
        selfAvatarRigRevision &+= 1
        onSelfAvatarRigDidChange()
    }

    func updateAvatarRenderOverrides(_ overrides: [UUID: AvatarRenderSetting]) {
        guard avatarPoseCoordinator.avatarRenderOverrides != overrides else { return }
        avatarPoseCoordinator.avatarRenderOverrides = overrides
    }

    func updateAlwaysShowFriends(_ enabled: Bool) {
        guard avatarPoseCoordinator.alwaysShowFriends != enabled else { return }
        avatarPoseCoordinator.alwaysShowFriends = enabled
    }

    func forceSelfSkeletonReskin() {
        let trackedIds = selfAvatarLocalId.map { [$0] } ?? []
        _ = selfPoserOverrides.set(rotations: [:], positions: [:], trackedAvatarIds: trackedIds)
        avatarPoseCoordinator.selfPoserOverrides = [:]
        avatarPoseCoordinator.selfPoserPositionOverrides = [:]
        avatarPoseCoordinator.resetSkeleton(for: selfAvatarLocalId)
        selfAvatarRigRevision &+= 1
        onSelfAvatarRigDidChange()
    }

    func updateSelfShapePreview(visualParams: [UInt8]?) {
        let normalized = visualParams.map { WearableCodecPolicy.ensureStandardParamArray($0) }
        guard selfShapePreviewVisualParams != normalized else { return }
        selfShapePreviewVisualParams = normalized
        selfAvatarRigRevision &+= 1
        onSelfAvatarRigDidChange()
    }

    /// Builds the self avatar articulated rig with active draft shape preview and
    /// local self-poser rotation and position overrides (`isSelf: true` only).
    func buildSelfAvatarRig(isFlying: Bool) -> (vertices: [WorldLitVertex], indices: [UInt32]) {
        WorldAvatarRigBuilder.buildArticulatedAvatarRig(
            isFlying: isFlying,
            shapeVisualParams: selfShapePreviewVisualParams,
            boneOverrides: selfPoserOverrides.overrides(isSelf: true),
            bonePositionOverrides: selfPoserOverrides.positionOverrides(isSelf: true)
        )
    }

    /// Builds per-channel self avatar submeshes with active draft shape preview and
    /// local self-poser rotation and position overrides (`isSelf: true` only).
    func buildSelfAvatarSubmeshes(isFlying: Bool) -> [WorldBuiltSubmesh] {
        WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(
            isFlying: isFlying,
            shapeVisualParams: selfShapePreviewVisualParams,
            boneOverrides: selfPoserOverrides.overrides(isSelf: true),
            bonePositionOverrides: selfPoserOverrides.positionOverrides(isSelf: true)
        )
    }

    /// Overridable hook notified whenever local self-avatar shape preview or poser overrides change.
    func onSelfAvatarRigDidChange() {}

    func updateCinematicLook(_ look: ResolvedCinematicLook) {
        cinematicLook = look
        recomputeEffectiveDepthOfField()
        onCinematicLookDidChange()
    }

    func setFreezeFrame(_ frozen: Bool) {
        guard isFreezeFrameActive != frozen else { return }
        isFreezeFrameActive = frozen
        onFreezeFrameDidChange()
    }

    func updateStudioLight(_ state: StudioLightState) {
        guard studioLightState != state else { return }
        studioLightState = state
        onStudioLightDidChange()
    }

    /// Re-evaluates `effectiveDepthOfFieldEnabled` against `ThermalPostFxPlan.depthOfFieldAllowed`.
    func recomputeEffectiveDepthOfField() {
        let tier = thermalTierOverride ?? ThermalHeadroomPolicy.tier(
            thermalState: ProcessInfo.processInfo.thermalState
        )
        let batterySaver = batterySaverOverride ?? ProcessInfo.processInfo.isLowPowerModeEnabled
        let resolved = cinematicLook.applyingThermalPolicy(
            tier: tier,
            batterySaverEnabled: batterySaver
        )
        effectiveDepthOfFieldEnabled = resolved.effectiveDepthOfFieldEnabled
        isDepthOfFieldThermalCapped = resolved.depthOfFieldThermalCapped
    }

    /// Merges the active client-only studio light into `worldLights` while honoring
    /// `localLightCountDefault` / `maxSyncedLights` (256) without starving world lights.
    func effectivePunctualLights(
        worldLights: [FilamentLightSpec],
        maxCount: Int = maxSyncedLights
    ) -> [FilamentLightSpec] {
        let studioSpec = studioLightState.resolveLightSpec(
            avatarPosition: avatarPosition,
            avatarYaw: avatarYaw,
            cameraPose: cameraPose
        )
        return StudioLightState.mergePunctualLights(
            worldLights: worldLights,
            studioLight: studioSpec,
            maxCount: maxCount
        )
    }

    /// Overridable hook notified whenever cinematic look or thermal DoF gating changes.
    func onCinematicLookDidChange() {}

    /// Overridable hook notified whenever Freeze Frame state changes.
    func onFreezeFrameDidChange() {}

    /// Overridable hook notified whenever local studio light state changes.
    func onStudioLightDidChange() {}

    func pauseForBackground() {
        isRunning = false
        invalidateHudSuppressionForBackground()
        cameraState.clearSitCameraForSceneReconnect()
    }

    /// Stand-up / scene-reconnect path: drop any sit-camera
    /// override held by the camera state.
    func clearSitCameraForSceneReconnect() {
        cameraState.clearSitCameraForSceneReconnect()
    }

    func resumeFromBackground() {
        isRunning = true
    }

    func tearDown() {
        isRunning = false
        cameraState.clearSitCameraForSceneReconnect()
    }

    func handleWorldDrag(deltaX: Float, deltaY: Float) {
        if hudLayout.displayedHudId != nil {
            // Drag pans the displayed HUD (spec S9 / trap T11: invalidate virtual nodes).
            hudLayout.pan(deltaX: deltaX * 0.005, deltaY: deltaY * 0.005)
            noteHudOverlayChanged()
            notifyVirtualNodesInvalidated(reason: .hudGesture)
            return
        }
        let hadSitOverride = cameraState.sitOverride != nil
        cameraState.handleTouchDrag(deltaX: deltaX, deltaY: deltaY)
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
        if cameraState.mode.couplesAvatarHeading {
            let nextYaw = cameraState.avatarHeadingForMovement(currentAvatarYaw: avatarYaw)
            if abs(CameraRigCouplingPolicy.wrapAngle(nextYaw - avatarYaw)) > 1e-4 {
                avatarYaw = nextYaw
                onCoupledAvatarYawChanged?(nextYaw)
            }
        }
    }

    func handleDesktopOrbit(deltaX: Float, deltaY: Float) {
        guard deltaX.isFinite, deltaY.isFinite, deltaX != 0 || deltaY != 0 else { return }
        let hadSitOverride = cameraState.sitOverride != nil
        if cameraState.mode == .follow {
            cameraState.enterCameraOnlyOrbit()
        }
        cameraState.orbit(deltaYaw: -deltaX * 0.006, deltaPitch: -deltaY * 0.004)
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func handleDesktopPan(deltaX: Float, deltaY: Float) {
        guard deltaX.isFinite, deltaY.isFinite, deltaX != 0 || deltaY != 0 else { return }
        let hadSitOverride = cameraState.sitOverride != nil
        let panScale = min(max(cameraState.distance * 0.0022, 0.006), 0.09)
        let deltaRight = -deltaX * panScale
        let deltaUp = deltaY * panScale
        cameraState.pan(deltaRight: deltaRight, deltaUp: deltaUp)
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func handlePinchScale(_ scaleFactor: Float) {
        guard scaleFactor.isFinite && scaleFactor > 0 else { return }
        if hudLayout.displayedHudId != nil {
            hudLayout.multiplyScale(by: scaleFactor)
            noteHudOverlayChanged()
            notifyVirtualNodesInvalidated(reason: .hudGesture)
        } else {
            let hadSitOverride = cameraState.sitOverride != nil
            let targetDistance = cameraState.distance / scaleFactor
            let delta = targetDistance - cameraState.distance
            cameraState.zoom(deltaMeters: delta, constraintsDisabled: disableCameraConstraints)
            if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
                onCameraAnnouncement?(announcement)
            }
        }
    }

    func zoomCamera(deltaMeters: Float) {
        let hadSitOverride = cameraState.sitOverride != nil
        cameraState.zoom(deltaMeters: deltaMeters, constraintsDisabled: disableCameraConstraints)
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func orbitByYaw(_ radians: Float) {
        let hadSitOverride = cameraState.sitOverride != nil
        cameraState.orbit(deltaYaw: radians, deltaPitch: 0)
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
        if cameraState.mode.couplesAvatarHeading {
            avatarYaw = cameraState.avatarHeadingForMovement(currentAvatarYaw: avatarYaw)
            onCoupledAvatarYawChanged?(avatarYaw)
        }
    }

    func cycleCameraMode() {
        cameraState.cycleMode(avatarYaw: avatarYaw)
        if let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func setCameraMode(_ mode: CameraRigMode) {
        switch mode {
        case .follow:
            cameraState.enterMovementFollow(avatarYaw: avatarYaw)
        case .mouselook:
            if cameraState.mode != .mouselook {
                cameraState.toggleMouselook()
            }
        case .freeOrbit:
            cameraState.enterCameraOnlyOrbit()
        case .cameraPan:
            cameraState.enterCameraOnlyPan()
        }
    }

    func snapCamera(preset: CameraSnapPreset) {
        cameraState.snapToPreset(
            preset,
            avatarYaw: avatarYaw,
            constraintsDisabled: disableCameraConstraints
        )
        if let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func focusCamera(
        on target: SIMD3<Float>,
        distanceMeters: Float? = nil,
        minDistanceLimit: Float? = nil,
        maxDistanceLimit: Float? = nil
    ) {
        guard target.x.isFinite, target.y.isFinite, target.z.isFinite else { return }

        let currentEye = cameraPose.eye
        let avatarHead = SIMD3<Float>(
            avatarPosition.x,
            avatarPosition.y,
            avatarPosition.z + WorldCameraMath.avatarEyeHeightMeters + hoverHeight
        )
        let offset = target - avatarHead

        cameraState.enterCameraOnlyOrbit()
        if let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
        cameraState.hasFocusTarget = true
        cameraState.freeOffset = CameraRigOffset(x: offset.x, y: offset.y, z: offset.z)

        let lookVector = target - currentEye
        let horizontalDistance = hypot(lookVector.x, lookVector.y)
        if horizontalDistance > 1e-3 {
            cameraState.yaw = CameraRigCouplingPolicy.wrapAngle(atan2(lookVector.y, lookVector.x))
            let rawPitch = atan2(-lookVector.z, horizontalDistance)
            if rawPitch.isFinite {
                cameraState.pitch = min(max(rawPitch, -0.45), 1.42)
            }
        }

        let desiredDistance: Float
        if let explicit = distanceMeters, explicit.isFinite, explicit > 0 {
            desiredDistance = explicit
        } else {
            let currentDistance = simd_length(lookVector)
            let suggested = currentDistance.isFinite && currentDistance > 0
                ? min(max(currentDistance * 0.45, 2.0), 4.5)
                : 2.5
            desiredDistance = suggested
        }
        cameraState.distance = RlvaCameraClampPolicy.clamp(
            desiredDistance,
            minLimit: minDistanceLimit,
            maxLimit: maxDistanceLimit,
            rigMin: CameraRigCouplingPolicy.minDistance,
            rigMax: CameraRigCouplingPolicy.maxDistance
        )
    }

    func focusOnWorldPoint(_ target: SIMD3<Float>) {
        guard target.x.isFinite, target.y.isFinite, target.z.isFinite else { return }
        let hadSitOverride = cameraState.sitOverride != nil
        cameraState.focusOnWorldPoint(
            targetX: target.x,
            targetY: target.y,
            targetZ: target.z,
            avatarX: avatarPosition.x,
            avatarY: avatarPosition.y,
            avatarZ: avatarPosition.z,
            avatarHeadHeight: WorldCameraMath.avatarEyeHeightMeters + hoverHeight,
            constraintsDisabled: disableCameraConstraints
        )
        if hadSitOverride, let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func focusOn(target: SIMD3<Float>, distance: Float) {
        cameraState.focusOn(
            target: CameraVec3(x: target.x, y: target.y, z: target.z),
            distance: distance
        )
        if let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func clearFocusTargetForRegionChange() {
        cameraState.clearFocusTarget(avatarYaw: avatarYaw)
    }

    func resetCamera() {
        cameraState.resetToDefault(avatarYaw: avatarYaw)
        if let announcement = cameraState.lastSitCameraAnnouncement {
            onCameraAnnouncement?(announcement)
        }
    }

    func setRlvaCameraDistanceLimits(minMeters: Float?, maxMeters: Float?) {
        cameraState.applyRlvaCameraDistanceLimits(minMeters: minMeters, maxMeters: maxMeters)
    }

    func adjustHudScale(delta: Float) {
        hudLayout.adjustScale(delta: delta)
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func resetHudLayout() {
        hudLayout.resetLayout()
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func selectHud(localId: Int64?) {
        hudLayout.selectHud(localId: localId)
        if let localId {
            let uid = UInt64(bitPattern: localId)
            hudVisibilityState.setVisible(uid, true)
            _ = hudVisibilityState.bringToFront(uid)
            hudVisibilityState.setActiveEdit(uid)
        } else {
            hudVisibilityState.setActiveEdit(nil)
        }
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func bringHudToFront(localId: Int64) {
        let uid = UInt64(bitPattern: localId)
        guard hudVisibilityState.bringToFront(uid) else { return }
        hudSuppressionToken = nil
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func setShowAllHuds(_ show: Bool) {
        hudLayout.setShowAllHuds(show)
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func setHudSuppressedForSnapshot(_ suppressed: Bool) {
        hudLayout.suppressedForSnapshot = suppressed
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func setHudSuppressedByRlva(_ suppressed: Bool) {
        guard hudLayout.suppressedByRlva != suppressed else { return }
        hudLayout.suppressedByRlva = suppressed
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func setHudSuppressedByUser(_ suppressed: Bool) {
        guard hudLayout.suppressedByUser != suppressed else { return }
        hudLayout.suppressedByUser = suppressed
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func setHudSuppressedByMouselook(_ suppressed: Bool) {
        guard hudLayout.suppressedByMouselook != suppressed else { return }
        hudLayout.suppressedByMouselook = suppressed
        noteHudOverlayChanged()
        notifyVirtualNodesInvalidated(reason: .hudGesture)
    }

    func updateMovementStep(locomotion: MovementLocomotionState, dt: Float) {
        let safeDt = min(max(dt, 0), 0.1)
        guard safeDt > 0 else { return }

        let hasMovementInput = locomotion.forward != 0
            || locomotion.strafe != 0
            || locomotion.up != 0
            || locomotion.turn != 0
        if hasMovementInput && cameraState.hasFocusTarget {
            cameraState.enterMovementFollow(avatarYaw: avatarYaw)
        }

        if locomotion.turn != 0 {
            let turnSpeedRadPerSec: Float = 1.9
            let deltaYaw = Float(locomotion.turn) * turnSpeedRadPerSec * safeDt
            avatarYaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw + deltaYaw)
            if cameraState.mode.couplesAvatarHeading {
                cameraState.yaw = CameraRigCouplingPolicy.wrapAngle(avatarYaw + cameraState.lockedYawOffset)
            }
            onCoupledAvatarYawChanged?(avatarYaw)
        }

        // Connected live sessions keep own-avatar position server-echo-only
        // (`syncLiveScene` updates `avatarPosition` from simulator object
        // updates); only offline preview steps `avatarPosition` locally
        // (docs/MOTION-INTERPOLATION-IOS.md §3, T20).
        guard !hasLiveSceneSnapshot else { return }

        let moveSpeedMps: Float = locomotion.isRunning ? 5.2 : 3.2
        if locomotion.forward != 0 || locomotion.strafe != 0 {
            let fwd = SIMD3<Float>(cos(avatarYaw), sin(avatarYaw), 0)
            let left = SIMD3<Float>(-sin(avatarYaw), cos(avatarYaw), 0)
            let moveDir = fwd * Float(locomotion.forward) + left * Float(locomotion.strafe)
            let len = simd_length(moveDir)
            if len > 1e-4 {
                let delta = (moveDir / len) * moveSpeedMps * safeDt
                avatarPosition.x = min(max(avatarPosition.x + delta.x, 4.0), 252.0)
                avatarPosition.y = min(max(avatarPosition.y + delta.y, 4.0), 252.0)
            }
        }

        let groundZ = WorldProceduralGeometry.sampleHeightfield(
            heights: terrainHeights,
            x: avatarPosition.x,
            y: avatarPosition.y
        ) ?? WorldProceduralGeometry.terrainHeight(x: avatarPosition.x, y: avatarPosition.y)
        if isFlying || locomotion.isFlying {
            if locomotion.up != 0 {
                avatarPosition.z = min(max(avatarPosition.z + Float(locomotion.up) * 4.0 * safeDt, groundZ), 4096.0)
            } else if avatarPosition.z < groundZ {
                avatarPosition.z = groundZ
            }
        } else {
            avatarPosition.z = groundZ
        }
    }

    func syncScene(prims: [WorldRenderPrim], wornHuds: [WorldHudRef]) {
        var primsChanged = false
        if hasLiveSceneSnapshot || !prims.isEmpty {
            if scenePrims != prims {
                scenePrims = prims
                rebuildSceneCaches()
                primsChanged = true
            }
        }
        var hudChanged = false
        if hudLayout.wornHuds != wornHuds {
            hudLayout.wornHuds = wornHuds
            hudChanged = true
        }
        if let displayed = hudLayout.displayedHudId,
           !wornHuds.contains(where: { $0.localId == displayed }) {
            hudLayout.selectHud(localId: nil)
            hudChanged = true
        }
        if primsChanged || hudChanged {
            notifyVirtualNodesInvalidated(reason: .sceneSync)
        }
        if primsChanged {
            onScenePrimsUpdated?(scenePrims)
        }
    }

    func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot) {
        let connectionChanged = !hasSyncedLiveScene || snapshot.isConnected != hasLiveSceneSnapshot
        let regionReset = hasSyncedLiveScene && snapshot.sceneVersion < lastSyncedSceneVersion
        let versionUnchanged = !connectionChanged && !regionReset && snapshot.sceneVersion == lastSyncedSceneVersion

        var primsChanged = false
        var hudPrimsChanged = false
        var hudLayoutChanged = false

        if hudLayout.wornHuds != snapshot.wornHuds {
            hudLayout.wornHuds = snapshot.wornHuds
            hudLayoutChanged = true
        }
        if hudPrims != snapshot.hudPrims {
            hudPrims = snapshot.hudPrims
            hudLayoutChanged = true
        }
        if hudTextureIds != snapshot.hudTextureIds {
            hudTextureIds = snapshot.hudTextureIds
            hudLayoutChanged = true
        }
        if let displayed = hudLayout.displayedHudId,
           !snapshot.wornHuds.contains(where: { $0.localId == displayed }) {
            hudLayout.selectHud(localId: nil)
            hudLayoutChanged = true
        }

        if !snapshot.terrainHeights.isEmpty {
            terrainHeights = snapshot.terrainHeights
        }
        waterState = snapshot.waterState
        waterPrims = snapshot.waterPrims
        animeshRecords = snapshot.animeshRecords
        activeSoundObjectIds = snapshot.activeSoundObjectIds
        selfAvatarLocalId = snapshot.selfAvatarLocalId
        if let selfPos = snapshot.selfAvatarPosition {
            avatarPosition = selfPos
        }

        if versionUnchanged {
            lastIncrementalUpsertCount = 0
            lastIncrementalRemoveCount = 0
            if hudLayoutChanged {
                rebuildHudLinksets()
            }
        } else if connectionChanged || regionReset {
            hasSyncedLiveScene = true
            hasLiveSceneSnapshot = snapshot.isConnected
            lastSyncedSceneVersion = snapshot.sceneVersion
            lastIncrementalUpsertCount = 0
            lastIncrementalRemoveCount = 0
            scenePrims = snapshot.prims
            rebuildSceneCaches()
            primsChanged = true
            hudPrimsChanged = true
        } else {
            hasSyncedLiveScene = true
            hasLiveSceneSnapshot = snapshot.isConnected
            lastSyncedSceneVersion = snapshot.sceneVersion
            if snapshot.isConnected || !snapshot.prims.isEmpty {
                scenePrims = snapshot.prims
                let diff = applyIncrementalSceneDiff(newPrims: snapshot.prims)
                primsChanged = diff.primsChanged
                hudPrimsChanged = diff.hudPrimsChanged
                if hudPrimsChanged || hudLayoutChanged {
                    rebuildHudLinksets()
                }
            } else {
                lastIncrementalUpsertCount = 0
                lastIncrementalRemoveCount = 0
                if hudLayoutChanged {
                    rebuildHudLinksets()
                }
            }
        }

        lastSyncChangedPrims = primsChanged
        lastSyncChangedHuds = hudLayoutChanged || hudPrimsChanged

        if primsChanged || hudLayoutChanged || hudPrimsChanged {
            notifyVirtualNodesInvalidated(reason: .sceneSync)
        }
        if primsChanged {
            onScenePrimsUpdated?(scenePrims)
        }
    }

    func applyGraphicsSettings(_ snapshot: GraphicsQualitySnapshot) {
        appliedGraphicsSettings = snapshot.clamped()
        avatarPoseCoordinator.maxAvatarComplexity = appliedGraphicsSettings.maxAvatarComplexity
        recomputeEffectiveDepthOfField()
    }

    func updateInspectionOverlays(
        highlightTransparent: Bool,
        beacons: BeaconOverlaySettings
    ) {
        highlightTransparentEnabled = highlightTransparent
        beaconSettings = beacons
    }

    func pickObject(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldPickResult? {
        let hudPlans = visibleHudRenderPlans(viewportSize: viewportSize, elapsedSeconds: 0)
        let route = UnifiedHudPresentationPolicy.touchRoute(
            stereoPreviewEnabled: stereoPreviewEnabled,
            visibleHudCount: hudPlans.count
        )
        if route == .hud,
           let hudHit = WorldSceneRayPicker.pickHudPrim(
               at: point,
               viewportSize: viewportSize,
               plans: hudPlans
           ) {
            return hudHit
        }
        if !stereoPreviewEnabled,
           let hudHit = WorldHudRayPicker.pickHudPrim(
               at: point,
               viewportSize: viewportSize,
               layout: hudLayout,
               hudPrims: hudPrims,
               meshSupply: meshSupply
           ) {
            return hudHit
        }
        // c880: mouselook self-pick filter (Android
        // 0c33d354). No iOS visibility setting yet, so
        // stored visibility (c895 store) applies;
        // outside mouselook self + worn stay pickable.
        let selfPickExcluded = SelfPickFilterPolicy
            .excludedLocalIds(
                prims: scenePrims,
                ignoreLocalId: SelfPickFilterPolicy
                    .effectiveIgnoreLocalId(
                        isMouselook: cameraState.mode == .mouselook,
                        visibility: MouselookSelfVisibilityStore.load(),
                        ownLocalId: selfAvatarLocalId
                            ?? scenePrims.first(
                                where: \.isSelfAvatar
                            )?
                            .localId
                    )
            )
        let worldPrims = scenePrims.filter { prim in
            !hudPrimLocalIds.contains(prim.localId)
                && !selfPickExcluded.contains(prim.localId)
                && (prim.isAvatar || !isHudAttachmentPoint(prim.attachmentPoint))
        }
        return WorldSceneRayPicker.pickPrim(
            at: point,
            viewportSize: viewportSize,
            pose: cameraPose,
            prims: worldPrims
        )
    }
}

// MARK: - Backend Selection Helper

/// Resolves the effective backend + `RenderBackendStatus` when constructing a
/// 3D world render engine. On Metal 3 devices, `.metal` selects the native
/// Filament Metal backend (`FilamentWorldRenderEngine`) with
/// `fallbackOccurred == false`; on pre-Metal-3 devices or when Filament is
/// unavailable, it falls back cleanly to `.metalReduced` (`MetalWorldRenderEngine`).
enum WorldRenderBackendResolver {
    /// `Filament.xcframework` currently ships `ios-arm64`, `ios-arm64-simulator`,
    /// and `macos-arm64` slices only; visionOS windowed viewports run on native
    /// Reduced Metal (`MetalWorldRenderEngine`) while immersive mode uses RealityKit.
    static var supportsFilamentOnCurrentPlatform: Bool {
        #if os(iOS) || os(macOS)
            return true
        #else
            return false
        #endif
    }

    static func resolve(
        requested: RenderBackend,
        capability: MetalCapability = RenderBackendProbe.detectMetalCapability(),
        filamentAvailable: Bool = true,
        unavailableReason: String? = nil
    ) -> (backend: RenderBackend, status: RenderBackendStatus) {
        let preFlight = RenderBackendProbe.evaluatePreFlight(
            requested: requested,
            capability: capability
        )
        if preFlight.fallbackOccurred {
            return (preFlight.activeBackend, preFlight)
        }
        if requested == .metal {
            if filamentAvailable {
                return (.metal, preFlight)
            }
            let status = RenderBackendStatus(
                requestedBackend: .metal,
                activeBackend: .metalReduced,
                capability: capability,
                fallbackOccurred: true,
                fallbackReason: unavailableReason
                    ?? "Filament Metal backend unavailable on this build. Running on Reduced Metal.",
                noticeDismissed: false
            )
            return (.metalReduced, status)
        }
        return (.metalReduced, preFlight)
    }

    static func resolveForMetalKit(
        requested: RenderBackend,
        capability: MetalCapability = RenderBackendProbe.detectMetalCapability()
    ) -> (backend: RenderBackend, status: RenderBackendStatus) {
        resolve(requested: requested, capability: capability, filamentAvailable: true)
    }
}

// MARK: - Filament 1.81.0 Metal Render Contract & Material Validator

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
    static let unconstrainedMaxDistanceMeters: Float = CameraRigCouplingPolicy.unconstrainedMaxDistance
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
    /// clamped to [1.5, maxDistanceMeters] meters (default 80.0 m per WorldAccessibility D-WA-IOS-8 / S18,
    /// or 512.0 m when camera constraints are disabled).
    mutating func applyPinchScale(
        _ scaleFactor: Float,
        maxDistanceMeters: Float = WorldOrbitCameraPose.maxDistanceMeters
    ) {
        guard scaleFactor.isFinite, scaleFactor > 0.001, distanceMeters.isFinite else { return }
        let effectiveMax = min(
            maxDistanceMeters.isFinite
                ? max(maxDistanceMeters, Self.minDistanceMeters)
                : Self.maxDistanceMeters,
            WorldCameraMath.farPlaneMeters
        )
        let next = distanceMeters / scaleFactor
        guard next.isFinite else {
            distanceMeters = effectiveMax
            return
        }
        distanceMeters = min(max(next, Self.minDistanceMeters), effectiveMax)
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
    var ssaoQuality: SsaoQuality = .default
    var antiAliasingMode: AntiAliasingMode = .default
    var ssrEnabled: Bool = false

    static func resolve(
        backend: RenderBackend,
        drawDistanceMeters: Float,
        shadowDetail: Int,
        glowOn: Bool,
        maxLocalLights: Int = 256,
        ssaoQuality: SsaoQuality = .default,
        antiAliasingMode: AntiAliasingMode = .default,
        ssrEnabled: Bool = false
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
                fxaaEnabled: antiAliasingMode == .fxaa,
                maxLocalLights: min(max(maxLocalLights, 1), 256),
                ssaoQuality: ssaoQuality,
                antiAliasingMode: antiAliasingMode,
                ssrEnabled: ssrEnabled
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
                maxLocalLights: min(max(maxLocalLights, 1), 32),
                ssaoQuality: .off,
                antiAliasingMode: .none,
                ssrEnabled: false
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
    var frameTelemetry: FramePerformanceTelemetry?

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
            pipelineTelemetry: nil,
            frameTelemetry: nil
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
            pipelineTelemetry: pipelineTelemetry,
            frameTelemetry: frameTelemetry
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
enum FilamentMaterialPackageValidator {
    /// The 14 shared Linkpoint material names compiled with `matc 1.81.0` for Metal.
    static let requiredMaterialNames: [String] = [
        "clouds",
        "flat",
        "particle",
        "particle_add",
        "prim",
        "prim_blend",
        "prim_lit",
        "prim_lit_blend",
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
protocol FilamentMetalViewportEngine: AnyObject {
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

// MARK: - 3D Transform Gizmos (Move Arrows, Rotation Rings, Scale Handles)

/// Active 3D viewport transform gizmo mode.
enum WorldGizmoMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case none
    case move
    case rotate
    case scale
    case align

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Off"
        case .move: return "Move"
        case .rotate: return "Rotate"
        case .scale: return "Stretch"
        case .align: return "Align"
        }
    }

    var systemImage: String {
        switch self {
        case .none: return "cursorarrow"
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .rotate: return "rotate.3d"
        case .scale: return "arrow.up.left.and.arrow.down.right"
        case .align: return "align.horizontal.left"
        }
    }
}

/// Coordinate ruler frame used to orient gizmo handles and project drag transforms.
enum WorldGizmoRulerMode: String, CaseIterable, Identifiable, Equatable, Codable, Sendable {
    case world
    case local
    case reference

    var id: String { rawValue }

    var label: String {
        switch self {
        case .world: return "World"
        case .local: return "Local"
        case .reference: return "Reference"
        }
    }
}

/// Alignment operation supported by the 3D Align gizmo and Build Studio Object tab.
enum WorldGizmoAlignOperation: String, CaseIterable, Identifiable, Equatable, Sendable {
    case min
    case center
    case max
    case pack

    var id: String { rawValue }

    var label: String {
        switch self {
        case .min: return "Min"
        case .center: return "Center"
        case .max: return "Max"
        case .pack: return "Pack"
        }
    }
}

/// Interactive handle on the 3D Align bounding-box gizmo.
struct WorldGizmoAlignHandle: Equatable, Hashable, Sendable {
    let axis: WorldGizmoAxis
    let operation: WorldGizmoAlignOperation
}

/// World-space axis-aligned bounding box for one prim, linkset, or multi-object selection.
struct WorldGizmoBounds: Equatable, Sendable {
    var min: SIMD3<Float>
    var max: SIMD3<Float>

    var center: SIMD3<Float> {
        (min + max) * 0.5
    }

    var extents: SIMD3<Float> {
        max - min
    }

    var isValid: Bool {
        min.x.isFinite && min.y.isFinite && min.z.isFinite
            && max.x.isFinite && max.y.isFinite && max.z.isFinite
            && min.x <= max.x && min.y <= max.y && min.z <= max.z
    }

    func union(_ other: WorldGizmoBounds) -> WorldGizmoBounds {
        WorldGizmoBounds(
            min: simd_min(min, other.min),
            max: simd_max(max, other.max)
        )
    }
}

/// Snapshot of one selectable prim or linkset root used by multi-object alignment math.
struct WorldGizmoAlignItem: Equatable, Sendable {
    let localId: Int64
    let position: SIMD3<Float>
    let rotation: simd_quatf
    let scale: SIMD3<Float>
    let bounds: WorldGizmoBounds

    init(
        localId: Int64,
        position: SIMD3<Float>,
        rotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
        scale: SIMD3<Float> = SIMD3<Float>(0.5, 0.5, 0.5),
        bounds: WorldGizmoBounds? = nil
    ) {
        self.localId = localId
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.bounds = bounds ?? Self.worldBounds(position: position, rotation: rotation, scale: scale)
    }

    /// Computes the world-space axis-aligned bounding box for an oriented box prim.
    static func worldBounds(
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: SIMD3<Float>
    ) -> WorldGizmoBounds {
        let half = SIMD3<Float>(abs(scale.x), abs(scale.y), abs(scale.z)) * 0.5
        let q = simd_normalize(rotation)
        let ax = q.act(SIMD3<Float>(1, 0, 0))
        let ay = q.act(SIMD3<Float>(0, 1, 0))
        let az = q.act(SIMD3<Float>(0, 0, 1))
        let wx = abs(ax.x) * half.x + abs(ay.x) * half.y + abs(az.x) * half.z
        let wy = abs(ax.y) * half.x + abs(ay.y) * half.y + abs(az.y) * half.z
        let wz = abs(ax.z) * half.x + abs(ay.z) * half.y + abs(az.z) * half.z
        let worldHalf = SIMD3<Float>(wx, wy, wz)
        return WorldGizmoBounds(min: position - worldHalf, max: position + worldHalf)
    }
}

/// Interactive handle axis on the 3D transform gizmo.
enum WorldGizmoAxis: String, CaseIterable, Identifiable, Equatable, Sendable {
    case x
    case y
    case z

    var id: String { rawValue }

    var unitVector: SIMD3<Float> {
        switch self {
        case .x: return SIMD3<Float>(1, 0, 0)
        case .y: return SIMD3<Float>(0, 1, 0)
        case .z: return SIMD3<Float>(0, 0, 1)
        }
    }

    /// Standard RGB axis color (Red = X, Green = Y, Blue = Z).
    var baseColor: SIMD4<Float> {
        switch self {
        case .x: return SIMD4<Float>(0.95, 0.24, 0.24, 1.0)
        case .y: return SIMD4<Float>(0.22, 0.86, 0.34, 1.0)
        case .z: return SIMD4<Float>(0.24, 0.54, 0.98, 1.0)
        }
    }

    /// Bright yellow highlight color while an axis handle is dragged or hovered.
    static let highlightColor = SIMD4<Float>(1.0, 0.88, 0.20, 1.0)
}

/// Grid, angle, scale, and ruler frame settings for 3D gizmo drags.
struct WorldGizmoSnapConfig: Equatable, Codable, Sendable {
    static let minGridStepMeters: Float = 0.01
    static let maxGridStepMeters: Float = 5.0
    static let minAngleStepDegrees: Float = 0.01
    static let maxAngleStepDegrees: Float = 359.99
    static let minScaleStepMeters: Float = 0.01
    static let maxScaleStepMeters: Float = 5.0
    static let subUnitDivisor: Float = 2.0
    static let userDefaultsKey = "linkpoint.build.gizmoSnapConfig.v1"

    var enabled: Bool = false
    var gridStepMeters: Float = 0.25
    var angleStepDegrees: Float = 15.0
    var scaleStepMeters: Float = 0.10
    var rulerMode: WorldGizmoRulerMode = .world
    var referenceLocalId: Int64?
    var subUnitSnapping: Bool = false
    var absoluteWorldGrid: Bool = false

    init(
        enabled: Bool = false,
        gridStepMeters: Float = 0.25,
        angleStepDegrees: Float = 15.0,
        scaleStepMeters: Float = 0.10,
        rulerMode: WorldGizmoRulerMode = .world,
        referenceLocalId: Int64? = nil,
        subUnitSnapping: Bool = false,
        absoluteWorldGrid: Bool = false
    ) {
        self.enabled = enabled
        self.gridStepMeters = Self.clamp(gridStepMeters, min: Self.minGridStepMeters, max: Self.maxGridStepMeters, fallback: 0.25)
        self.angleStepDegrees = Self.clamp(angleStepDegrees, min: Self.minAngleStepDegrees, max: Self.maxAngleStepDegrees, fallback: 15.0)
        self.scaleStepMeters = Self.clamp(scaleStepMeters, min: Self.minScaleStepMeters, max: Self.maxScaleStepMeters, fallback: 0.10)
        self.rulerMode = rulerMode
        self.referenceLocalId = (referenceLocalId ?? 0) > 0 ? referenceLocalId : nil
        self.subUnitSnapping = subUnitSnapping
        self.absoluteWorldGrid = absoluteWorldGrid
    }

    func clamped() -> WorldGizmoSnapConfig {
        WorldGizmoSnapConfig(
            enabled: enabled,
            gridStepMeters: gridStepMeters,
            angleStepDegrees: angleStepDegrees,
            scaleStepMeters: scaleStepMeters,
            rulerMode: rulerMode,
            referenceLocalId: referenceLocalId,
            subUnitSnapping: subUnitSnapping,
            absoluteWorldGrid: absoluteWorldGrid
        )
    }

    /// Effective linear grid snap step in meters, halved when `subUnitSnapping` is enabled.
    var effectiveGridStepMeters: Float {
        let base = Self.clamp(gridStepMeters, min: Self.minGridStepMeters, max: Self.maxGridStepMeters, fallback: 0.25)
        return subUnitSnapping ? base / Self.subUnitDivisor : base
    }

    /// Effective rotation snap step in degrees.
    var effectiveAngleStepDegrees: Float {
        Self.clamp(angleStepDegrees, min: Self.minAngleStepDegrees, max: Self.maxAngleStepDegrees, fallback: 15.0)
    }

    /// Effective scale snap step in meters, halved when `subUnitSnapping` is enabled.
    var effectiveScaleStepMeters: Float {
        let base = Self.clamp(scaleStepMeters, min: Self.minScaleStepMeters, max: Self.maxScaleStepMeters, fallback: 0.10)
        return subUnitSnapping ? base / Self.subUnitDivisor : base
    }

    /// Loads persisted snap and ruler preferences from `UserDefaults`, clearing transient session `referenceLocalId`.
    static func loadPersisted(from defaults: UserDefaults = .standard) -> WorldGizmoSnapConfig {
        guard let data = defaults.data(forKey: userDefaultsKey),
              var decoded = try? JSONDecoder().decode(WorldGizmoSnapConfig.self, from: data) else {
            return WorldGizmoSnapConfig()
        }
        decoded.referenceLocalId = nil
        return decoded.clamped()
    }

    /// Persists snap and ruler preferences to `UserDefaults` (excluding transient session `referenceLocalId`).
    func savePersisted(to defaults: UserDefaults = .standard) {
        var storable = clamped()
        storable.referenceLocalId = nil
        if let data = try? JSONEncoder().encode(storable) {
            defaults.set(data, forKey: Self.userDefaultsKey)
        }
    }

    private static func clamp(_ value: Float, min lo: Float, max hi: Float, fallback: Float) -> Float {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, lo), hi)
    }
}

/// Pure-Swift state describing the active 3D gizmo rendered in the world viewport.
struct WorldGizmoState: Equatable, Sendable {
    var mode: WorldGizmoMode = .none
    var targetLocalId: Int64?
    var selectedLocalIds: [Int64] = []
    var editLinked: Bool = false
    var anchorPosition: SIMD3<Float> = .zero
    var anchorRotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var anchorScale: SIMD3<Float> = SIMD3<Float>(0.5, 0.5, 0.5)
    var referenceRotation: simd_quatf?
    var selectionBounds: WorldGizmoBounds?
    var activeAxis: WorldGizmoAxis?
    var activeAlignHandle: WorldGizmoAlignHandle?
    var snap = WorldGizmoSnapConfig()

    /// Resolved world-space rotation quaternion for the active ruler frame.
    var effectiveRulerRotation: simd_quatf {
        WorldGizmoMath.rulerRotation(
            for: snap.rulerMode,
            objectRotation: anchorRotation,
            referenceRotation: referenceRotation
        )
    }

    var isVisible: Bool {
        guard mode != .none, (targetLocalId ?? 0) > 0 else { return false }
        if mode == .align {
            return selectedLocalIds.count >= 2 && (selectionBounds?.isValid ?? false)
        }
        return true
    }
}

/// Pure-Swift procedural 3D gizmo mesh generator (Move arrows, Rotation rings, Scale handles).
enum WorldGizmoGeometryBuilder {
    /// Generates interleaved `WorldLitVertex` + triangle `UInt32` indices in world space
    /// for the active gizmo mode, scaled proportionally to camera distance.
    static func buildMesh(
        for state: WorldGizmoState,
        cameraEye: SIMD3<Float>
    ) -> (vertices: [WorldLitVertex], indices: [UInt32]) {
        guard state.isVisible else { return ([], []) }
        let handleLength = WorldGizmoMath.gizmoScale(for: state.anchorPosition, cameraEye: cameraEye)
        let frameRot = state.effectiveRulerRotation
        var vertices: [WorldLitVertex] = []
        var indices: [UInt32] = []

        switch state.mode {
        case .none:
            return ([], [])
        case .move:
            for axis in WorldGizmoAxis.allCases {
                let axisDir = WorldGizmoMath.axisDirection(for: axis, frameRotation: frameRot)
                let color = state.activeAxis == axis ? WorldGizmoAxis.highlightColor : axis.baseColor
                appendArrow(
                    origin: state.anchorPosition,
                    axis: axisDir,
                    length: handleLength,
                    shaftRadius: handleLength * 0.045,
                    coneRadius: handleLength * 0.13,
                    coneLength: handleLength * 0.26,
                    color: color,
                    vertices: &vertices,
                    indices: &indices
                )
            }
        case .rotate:
            for axis in WorldGizmoAxis.allCases {
                let axisDir = WorldGizmoMath.axisDirection(for: axis, frameRotation: frameRot)
                let color = state.activeAxis == axis ? WorldGizmoAxis.highlightColor : axis.baseColor
                appendRing(
                    center: state.anchorPosition,
                    normalAxis: axisDir,
                    majorRadius: handleLength * 0.85,
                    tubeRadius: handleLength * 0.04,
                    segments: 36,
                    color: color,
                    vertices: &vertices,
                    indices: &indices
                )
            }
        case .scale:
            for axis in WorldGizmoAxis.allCases {
                let axisDir = WorldGizmoMath.axisDirection(for: axis, frameRotation: frameRot)
                let color = state.activeAxis == axis ? WorldGizmoAxis.highlightColor : axis.baseColor
                appendScaleHandle(
                    origin: state.anchorPosition,
                    axis: axisDir,
                    length: handleLength,
                    shaftRadius: handleLength * 0.04,
                    cubeHalfExtent: handleLength * 0.11,
                    color: color,
                    vertices: &vertices,
                    indices: &indices
                )
            }
        case .align:
            guard state.selectedLocalIds.count >= 2,
                  let bounds = state.selectionBounds,
                  bounds.isValid else {
                return ([], [])
            }
            let alignHandleLength = WorldGizmoMath.gizmoScale(for: bounds.center, cameraEye: cameraEye)
            appendBoundsWireframe(
                bounds: bounds,
                rodRadius: alignHandleLength * 0.018,
                color: SIMD4<Float>(0.92, 0.94, 0.98, 0.85),
                vertices: &vertices,
                indices: &indices
            )
            let handles = WorldGizmoMath.alignHandlePositions(for: bounds, handleLength: alignHandleLength)
            for item in handles {
                let color = state.activeAlignHandle == item.handle
                    ? WorldGizmoAxis.highlightColor
                    : item.handle.axis.baseColor
                switch item.handle.operation {
                case .min:
                    appendArrow(
                        origin: item.anchor,
                        axis: -item.handle.axis.unitVector,
                        length: alignHandleLength * 0.42,
                        shaftRadius: alignHandleLength * 0.035,
                        coneRadius: alignHandleLength * 0.12,
                        coneLength: alignHandleLength * 0.22,
                        color: color,
                        vertices: &vertices,
                        indices: &indices
                    )
                case .max:
                    appendArrow(
                        origin: item.anchor,
                        axis: item.handle.axis.unitVector,
                        length: alignHandleLength * 0.42,
                        shaftRadius: alignHandleLength * 0.035,
                        coneRadius: alignHandleLength * 0.12,
                        coneLength: alignHandleLength * 0.22,
                        color: color,
                        vertices: &vertices,
                        indices: &indices
                    )
                case .center, .pack:
                    appendCube(
                        center: item.position,
                        axis: item.handle.axis.unitVector,
                        halfExtent: alignHandleLength * 0.10,
                        color: color,
                        vertices: &vertices,
                        indices: &indices
                    )
                }
            }
        }
        return (vertices, indices)
    }

    private static func orthonormalBasis(for axis: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let upHint = abs(axis.z) < 0.9 ? SIMD3<Float>(0, 0, 1) : SIMD3<Float>(1, 0, 0)
        let u = simd_normalize(simd_cross(axis, upHint))
        let v = simd_normalize(simd_cross(axis, u))
        return (u, v)
    }

    private static func appendArrow(
        origin: SIMD3<Float>,
        axis: SIMD3<Float>,
        length: Float,
        shaftRadius: Float,
        coneRadius: Float,
        coneLength: Float,
        color: SIMD4<Float>,
        vertices: inout [WorldLitVertex],
        indices: inout [UInt32]
    ) {
        let shaftLen = max(length - coneLength, length * 0.5)
        let (u, v) = orthonormalBasis(for: axis)
        let sides = 8

        // Shaft cylinder
        let baseStart = UInt32(vertices.count)
        for i in 0 ..< sides {
            let theta = Float(i) * (2.0 * .pi / Float(sides))
            let radial = u * cos(theta) + v * sin(theta)
            let p0 = origin + radial * shaftRadius
            let p1 = origin + axis * shaftLen + radial * shaftRadius
            vertices.append(WorldLitVertex(position: p0, normal: radial, color: color))
            vertices.append(WorldLitVertex(position: p1, normal: radial, color: color))
        }
        for i in 0 ..< sides {
            let next = (i + 1) % sides
            let a = baseStart + UInt32(i * 2)
            let b = a + 1
            let c = baseStart + UInt32(next * 2)
            let d = c + 1
            indices.append(contentsOf: [a, b, c, c, b, d])
        }

        // Cone head
        let coneBase = origin + axis * shaftLen
        let tip = origin + axis * length
        let tipIndex = UInt32(vertices.count)
        vertices.append(WorldLitVertex(position: tip, normal: axis, color: color))
        let ringStart = UInt32(vertices.count)
        for i in 0 ..< sides {
            let theta = Float(i) * (2.0 * .pi / Float(sides))
            let radial = u * cos(theta) + v * sin(theta)
            let p = coneBase + radial * coneRadius
            vertices.append(WorldLitVertex(position: p, normal: simd_normalize(radial + axis * 0.4), color: color))
        }
        for i in 0 ..< sides {
            let next = (i + 1) % sides
            indices.append(contentsOf: [ringStart + UInt32(i), tipIndex, ringStart + UInt32(next)])
        }
    }

    private static func appendScaleHandle(
        origin: SIMD3<Float>,
        axis: SIMD3<Float>,
        length: Float,
        shaftRadius: Float,
        cubeHalfExtent: Float,
        color: SIMD4<Float>,
        vertices: inout [WorldLitVertex],
        indices: inout [UInt32]
    ) {
        let shaftLen = max(length - cubeHalfExtent, length * 0.65)
        let (u, v) = orthonormalBasis(for: axis)
        let sides = 6

        // Shaft
        let baseStart = UInt32(vertices.count)
        for i in 0 ..< sides {
            let theta = Float(i) * (2.0 * .pi / Float(sides))
            let radial = u * cos(theta) + v * sin(theta)
            vertices.append(WorldLitVertex(position: origin + radial * shaftRadius, normal: radial, color: color))
            vertices.append(WorldLitVertex(position: origin + axis * shaftLen + radial * shaftRadius, normal: radial, color: color))
        }
        for i in 0 ..< sides {
            let next = (i + 1) % sides
            let a = baseStart + UInt32(i * 2)
            let b = a + 1
            let c = baseStart + UInt32(next * 2)
            let d = c + 1
            indices.append(contentsOf: [a, b, c, c, b, d])
        }

        // Cube tip centered at origin + axis * length
        let center = origin + axis * length
        let h = cubeHalfExtent
        let corners: [SIMD3<Float>] = [
            center + (-u - v - axis) * h,
            center + (u - v - axis) * h,
            center + (u + v - axis) * h,
            center + (-u + v - axis) * h,
            center + (-u - v + axis) * h,
            center + (u - v + axis) * h,
            center + (u + v + axis) * h,
            center + (-u + v + axis) * h,
        ]
        let cubeBase = UInt32(vertices.count)
        for corner in corners {
            let n = simd_normalize(corner - center)
            vertices.append(WorldLitVertex(position: corner, normal: n, color: color))
        }
        let cubeTris: [UInt32] = [
            0, 1, 2, 0, 2, 3,
            4, 6, 5, 4, 7, 6,
            0, 4, 5, 0, 5, 1,
            2, 6, 7, 2, 7, 3,
            0, 3, 7, 0, 7, 4,
            1, 5, 6, 1, 6, 2,
        ]
        for idx in cubeTris {
            indices.append(cubeBase + idx)
        }
    }

    private static func appendRing(
        center: SIMD3<Float>,
        normalAxis: SIMD3<Float>,
        majorRadius: Float,
        tubeRadius: Float,
        segments: Int,
        color: SIMD4<Float>,
        vertices: inout [WorldLitVertex],
        indices: inout [UInt32]
    ) {
        let (u, v) = orthonormalBasis(for: normalAxis)
        let ringBase = UInt32(vertices.count)
        for i in 0 ..< segments {
            let theta = Float(i) * (2.0 * .pi / Float(segments))
            let radial = u * cos(theta) + v * sin(theta)
            let inner = center + radial * (majorRadius - tubeRadius)
            let outer = center + radial * (majorRadius + tubeRadius)
            let top = center + radial * majorRadius + normalAxis * tubeRadius
            vertices.append(WorldLitVertex(position: inner, normal: -radial, color: color))
            vertices.append(WorldLitVertex(position: outer, normal: radial, color: color))
            vertices.append(WorldLitVertex(position: top, normal: normalAxis, color: color))
        }
        for i in 0 ..< segments {
            let next = (i + 1) % segments
            let a = ringBase + UInt32(i * 3)
            let b = ringBase + UInt32(next * 3)
            indices.append(contentsOf: [
                a, a + 1, b, b, a + 1, b + 1,
                a + 1, a + 2, b + 1, b + 1, a + 2, b + 2,
                a + 2, a, b + 2, b + 2, a, b,
            ])
        }
    }

    private static func appendCube(
        center: SIMD3<Float>,
        axis: SIMD3<Float>,
        halfExtent: Float,
        color: SIMD4<Float>,
        vertices: inout [WorldLitVertex],
        indices: inout [UInt32]
    ) {
        let (u, v) = orthonormalBasis(for: axis)
        let h = halfExtent
        let corners: [SIMD3<Float>] = [
            center + (-u - v - axis) * h,
            center + (u - v - axis) * h,
            center + (u + v - axis) * h,
            center + (-u + v - axis) * h,
            center + (-u - v + axis) * h,
            center + (u - v + axis) * h,
            center + (u + v + axis) * h,
            center + (-u + v + axis) * h,
        ]
        let cubeBase = UInt32(vertices.count)
        for corner in corners {
            let n = simd_normalize(corner - center)
            vertices.append(WorldLitVertex(position: corner, normal: n, color: color))
        }
        let cubeTris: [UInt32] = [
            0, 1, 2, 0, 2, 3,
            4, 6, 5, 4, 7, 6,
            0, 4, 5, 0, 5, 1,
            2, 6, 7, 2, 7, 3,
            0, 3, 7, 0, 7, 4,
            1, 5, 6, 1, 6, 2,
        ]
        for idx in cubeTris {
            indices.append(cubeBase + idx)
        }
    }

    private static func appendBoundsWireframe(
        bounds: WorldGizmoBounds,
        rodRadius: Float,
        color: SIMD4<Float>,
        vertices: inout [WorldLitVertex],
        indices: inout [UInt32]
    ) {
        let lo = bounds.min
        let hi = bounds.max
        let corners: [SIMD3<Float>] = [
            SIMD3<Float>(lo.x, lo.y, lo.z),
            SIMD3<Float>(hi.x, lo.y, lo.z),
            SIMD3<Float>(hi.x, hi.y, lo.z),
            SIMD3<Float>(lo.x, hi.y, lo.z),
            SIMD3<Float>(lo.x, lo.y, hi.z),
            SIMD3<Float>(hi.x, lo.y, hi.z),
            SIMD3<Float>(hi.x, hi.y, hi.z),
            SIMD3<Float>(lo.x, hi.y, hi.z),
        ]
        let edges: [(Int, Int)] = [
            (0, 1), (1, 2), (2, 3), (3, 0),
            (4, 5), (5, 6), (6, 7), (7, 4),
            (0, 4), (1, 5), (2, 6), (3, 7),
        ]
        for (i0, i1) in edges {
            let p0 = corners[i0]
            let p1 = corners[i1]
            let delta = p1 - p0
            let len = simd_length(delta)
            guard len > 1e-4 else { continue }
            let dir = delta / len
            let (u, v) = orthonormalBasis(for: dir)
            let sides = 4
            let baseStart = UInt32(vertices.count)
            for i in 0 ..< sides {
                let theta = Float(i) * (2.0 * .pi / Float(sides))
                let radial = u * cos(theta) + v * sin(theta)
                vertices.append(WorldLitVertex(position: p0 + radial * rodRadius, normal: radial, color: color))
                vertices.append(WorldLitVertex(position: p1 + radial * rodRadius, normal: radial, color: color))
            }
            for i in 0 ..< sides {
                let next = (i + 1) % sides
                let a = baseStart + UInt32(i * 2)
                let b = a + 1
                let c = baseStart + UInt32(next * 2)
                let d = c + 1
                indices.append(contentsOf: [a, b, c, c, b, d])
            }
        }
    }
}

/// Pure-Swift 3D gizmo ray-casting, axis drag projection, and grid/angle/scale snapping math.
enum WorldGizmoMath {
    /// Computes a world-space handle length proportional to camera distance so gizmos stay easy to grab.
    static func gizmoScale(for anchor: SIMD3<Float>, cameraEye: SIMD3<Float>) -> Float {
        let dist = max(simd_length(anchor - cameraEye), 1.0)
        return min(max(dist * 0.16, 0.45), 6.0)
    }

    /// Snaps `value` to the nearest multiple of `step` when `step > 0`.
    static func snapValue(_ value: Float, step: Float) -> Float {
        guard value.isFinite, step > 0, step.isFinite else { return value }
        return round(value / step) * step
    }

    /// Resolves the world-space rotation quaternion of the active ruler frame.
    static func rulerRotation(
        for mode: WorldGizmoRulerMode,
        objectRotation: simd_quatf,
        referenceRotation: simd_quatf?
    ) -> simd_quatf {
        switch mode {
        case .world:
            return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        case .local:
            return simd_normalize(objectRotation)
        case .reference:
            if let referenceRotation {
                return simd_normalize(referenceRotation)
            }
            return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        }
    }

    /// Rotates a canonical axis unit vector into the active ruler coordinate frame.
    static func axisDirection(
        for axis: WorldGizmoAxis,
        frameRotation: simd_quatf
    ) -> SIMD3<Float> {
        let rotated = simd_normalize(frameRotation).act(axis.unitVector)
        let len = simd_length(rotated)
        return len > 1e-5 ? rotated / len : axis.unitVector
    }

    /// Returns world-space anchor and pick positions for the 3D Align gizmo handles (Min, Center, Max per axis).
    static func alignHandlePositions(
        for bounds: WorldGizmoBounds,
        handleLength: Float
    ) -> [(handle: WorldGizmoAlignHandle, anchor: SIMD3<Float>, position: SIMD3<Float>)] {
        guard bounds.isValid else { return [] }
        let center = bounds.center
        let extents = bounds.extents
        var results: [(handle: WorldGizmoAlignHandle, anchor: SIMD3<Float>, position: SIMD3<Float>)] = []
        for axis in WorldGizmoAxis.allCases {
            let u = axis.unitVector
            let halfExtent = max(abs(simd_dot(extents, u)) * 0.5, handleLength * 0.35)
            let minFace = center - u * halfExtent
            let maxFace = center + u * halfExtent
            let minTip = minFace - u * (handleLength * 0.30)
            let maxTip = maxFace + u * (handleLength * 0.30)
            let centerPos = center + u * max(halfExtent * 0.45, handleLength * 0.28)
            results.append((WorldGizmoAlignHandle(axis: axis, operation: .min), minFace, minTip))
            results.append((WorldGizmoAlignHandle(axis: axis, operation: .center), center, centerPos))
            results.append((WorldGizmoAlignHandle(axis: axis, operation: .max), maxFace, maxTip))
        }
        return results
    }

    /// Ray-casts a viewport point against the 3D Align bounding-box handles.
    static func pickAlignHandle(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose,
        gizmoState: WorldGizmoState
    ) -> WorldGizmoAlignHandle? {
        guard gizmoState.mode == .align,
              gizmoState.isVisible,
              let bounds = gizmoState.selectionBounds,
              bounds.isValid,
              let ray = screenRay(at: point, viewportSize: viewportSize, pose: pose) else {
            return nil
        }
        let handleLength = gizmoScale(for: bounds.center, cameraEye: pose.eye)
        let hitTolerance = handleLength * 0.22
        let handles = alignHandlePositions(for: bounds, handleLength: handleLength)
        var bestHandle: WorldGizmoAlignHandle?
        var bestDistance = Float.greatestFiniteMagnitude
        for item in handles {
            let dist = rayToPointDistance(
                rayOrigin: ray.origin,
                rayDir: ray.direction,
                point: item.position
            )
            if dist <= hitTolerance && dist < bestDistance {
                bestDistance = dist
                bestHandle = item.handle
            }
        }
        return bestHandle
    }

    /// Computes the union axis-aligned bounding box across all alignment items.
    static func computeSelectionBounds(items: [WorldGizmoAlignItem]) -> WorldGizmoBounds? {
        guard var union = items.first?.bounds, union.isValid else { return nil }
        for item in items.dropFirst() where item.bounds.isValid {
            union = union.union(item.bounds)
        }
        return union
    }

    /// Computes aligned, clamped target positions for two or more objects along `axis`.
    static func computeAlignedPositions(
        items: [WorldGizmoAlignItem],
        axis: WorldGizmoAxis,
        operation: WorldGizmoAlignOperation,
        coordinateSpace: BuildStudioCoordinateSpace = .region
    ) -> [Int64: SIMD3<Float>] {
        guard items.count >= 2,
              let selectionBounds = computeSelectionBounds(items: items) else {
            return [:]
        }
        var updated: [Int64: SIMD3<Float>] = [:]
        switch operation {
        case .min:
            let targetMin = axisComponent(of: selectionBounds.min, axis: axis)
            for item in items {
                let delta = targetMin - axisComponent(of: item.bounds.min, axis: axis)
                let nextPos = BuildStudioObjectTransform.clampPosition(
                    item.position + axis.unitVector * delta,
                    coordinateSpace: coordinateSpace
                )
                updated[item.localId] = nextPos
            }
        case .max:
            let targetMax = axisComponent(of: selectionBounds.max, axis: axis)
            for item in items {
                let delta = targetMax - axisComponent(of: item.bounds.max, axis: axis)
                let nextPos = BuildStudioObjectTransform.clampPosition(
                    item.position + axis.unitVector * delta,
                    coordinateSpace: coordinateSpace
                )
                updated[item.localId] = nextPos
            }
        case .center:
            let targetCenter = axisComponent(of: selectionBounds.center, axis: axis)
            for item in items {
                let delta = targetCenter - axisComponent(of: item.bounds.center, axis: axis)
                let nextPos = BuildStudioObjectTransform.clampPosition(
                    item.position + axis.unitVector * delta,
                    coordinateSpace: coordinateSpace
                )
                updated[item.localId] = nextPos
            }
        case .pack:
            let sorted = items.sorted { lhs, rhs in
                let lMin = axisComponent(of: lhs.bounds.min, axis: axis)
                let rMin = axisComponent(of: rhs.bounds.min, axis: axis)
                if lMin != rMin { return lMin < rMin }
                return lhs.localId < rhs.localId
            }
            var cursor = axisComponent(of: selectionBounds.min, axis: axis)
            for item in sorted {
                let itemMin = axisComponent(of: item.bounds.min, axis: axis)
                let itemExtent = max(axisComponent(of: item.bounds.max, axis: axis) - itemMin, 0)
                let delta = cursor - itemMin
                let nextPos = BuildStudioObjectTransform.clampPosition(
                    item.position + axis.unitVector * delta,
                    coordinateSpace: coordinateSpace
                )
                updated[item.localId] = nextPos
                cursor += itemExtent
            }
        }
        return updated
    }

    private static func axisComponent(of vector: SIMD3<Float>, axis: WorldGizmoAxis) -> Float {
        switch axis {
        case .x: return vector.x
        case .y: return vector.y
        case .z: return vector.z
        }
    }

    private static func replacingAxisComponent(
        of vector: SIMD3<Float>,
        axis: WorldGizmoAxis,
        with value: Float
    ) -> SIMD3<Float> {
        var result = vector
        switch axis {
        case .x: result.x = value
        case .y: result.y = value
        case .z: result.z = value
        }
        return result
    }

    /// Computes a normalized world-space ray `(origin, direction)` from a viewport point (top-left origin).
    static func screenRay(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose
    ) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard viewportSize.x > 0, viewportSize.y > 0 else { return nil }
        let ndcX = (point.x / viewportSize.x) * 2.0 - 1.0
        let ndcY = 1.0 - (point.y / viewportSize.y) * 2.0
        let fwd = simd_normalize(pose.center - pose.eye)
        let right = simd_normalize(simd_cross(fwd, pose.up))
        let camUp = simd_normalize(simd_cross(right, fwd))
        let halfFov = min(max(pose.fovDegrees * 0.5, 5.0), 85.0) * (.pi / 180.0)
        let tanHalf = tan(halfFov)
        let aspect = max(viewportSize.x / viewportSize.y, 0.2)
        let rightScale = ndcX * aspect * tanHalf
        let upScale = ndcY * tanHalf
        let rightOffset = right * rightScale
        let upOffset = camUp * upScale
        let rayDir = simd_normalize(fwd + rightOffset + upOffset)
        return (pose.eye, rayDir)
    }

    /// Ray-casts a viewport point against the active 3D gizmo handles and returns the closest hit axis.
    static func pickAxis(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose,
        gizmoState: WorldGizmoState
    ) -> WorldGizmoAxis? {
        guard gizmoState.isVisible,
              let ray = screenRay(at: point, viewportSize: viewportSize, pose: pose) else {
            return nil
        }

        let handleLength = gizmoScale(for: gizmoState.anchorPosition, cameraEye: pose.eye)
        let frameRot = gizmoState.effectiveRulerRotation
        let hitTolerance = handleLength * 0.20
        var bestAxis: WorldGizmoAxis?
        var bestDistance = Float.greatestFiniteMagnitude

        switch gizmoState.mode {
        case .none, .align:
            return nil
        case .move, .scale:
            for axis in WorldGizmoAxis.allCases {
                let axisDir = axisDirection(for: axis, frameRotation: frameRot)
                let segStart = gizmoState.anchorPosition + axisDir * (handleLength * 0.12)
                let segEnd = gizmoState.anchorPosition + axisDir * (handleLength * 1.08)
                let dist = rayToSegmentDistance(
                    rayOrigin: ray.origin,
                    rayDir: ray.direction,
                    segStart: segStart,
                    segEnd: segEnd
                )
                if dist <= hitTolerance && dist < bestDistance {
                    bestDistance = dist
                    bestAxis = axis
                }
            }
        case .rotate:
            let ringRadius = handleLength * 0.85
            for axis in WorldGizmoAxis.allCases {
                let axisDir = axisDirection(for: axis, frameRotation: frameRot)
                guard let hit = intersectRayPlane(
                    rayOrigin: ray.origin,
                    rayDir: ray.direction,
                    planePoint: gizmoState.anchorPosition,
                    planeNormal: axisDir
                ) else { continue }
                let radialDist = abs(simd_length(hit - gizmoState.anchorPosition) - ringRadius)
                if radialDist <= hitTolerance && radialDist < bestDistance {
                    bestDistance = radialDist
                    bestAxis = axis
                }
            }
        }
        return bestAxis
    }

    /// Computes an updated clamped & optionally snapped `BuildStudioObjectTransform` from a gizmo drag.
    static func computeDragTransform(
        mode: WorldGizmoMode,
        axis: WorldGizmoAxis,
        startPoint: SIMD2<Float>,
        currentPoint: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose,
        initialTransform: BuildStudioObjectTransform,
        snap: WorldGizmoSnapConfig,
        referenceRotation: simd_quatf? = nil
    ) -> BuildStudioObjectTransform {
        guard let startRay = screenRay(at: startPoint, viewportSize: viewportSize, pose: pose),
              let currentRay = screenRay(at: currentPoint, viewportSize: viewportSize, pose: pose) else {
            return initialTransform
        }

        let frameRot = rulerRotation(
            for: snap.rulerMode,
            objectRotation: initialTransform.quaternion,
            referenceRotation: referenceRotation
        )
        let axisDir = axisDirection(for: axis, frameRotation: frameRot)
        let anchor = initialTransform.position

        switch mode {
        case .none, .align:
            return initialTransform
        case .move:
            let t0 = closestParamOnAxis(rayOrigin: startRay.origin, rayDir: startRay.direction, axisOrigin: anchor, axisDir: axisDir)
            let t1 = closestParamOnAxis(rayOrigin: currentRay.origin, rayDir: currentRay.direction, axisOrigin: anchor, axisDir: axisDir)
            var delta = t1 - t0
            let rawPos: SIMD3<Float>
            if snap.enabled {
                let step = snap.effectiveGridStepMeters
                if snap.absoluteWorldGrid && snap.rulerMode == .world {
                    let candidate = anchor + axisDir * delta
                    let snappedAxisValue = snapValue(axisComponent(of: candidate, axis: axis), step: step)
                    rawPos = replacingAxisComponent(of: candidate, axis: axis, with: snappedAxisValue)
                } else {
                    delta = snapValue(delta, step: step)
                    rawPos = anchor + axisDir * delta
                }
            } else {
                rawPos = anchor + axisDir * delta
            }
            let nextPos = BuildStudioObjectTransform.clampPosition(
                rawPos,
                coordinateSpace: initialTransform.coordinateSpace
            )
            return BuildStudioObjectTransform(
                position: nextPos,
                rotationDegrees: initialTransform.rotationDegrees,
                scale: initialTransform.scale,
                coordinateSpace: initialTransform.coordinateSpace
            )
        case .scale:
            let t0 = closestParamOnAxis(rayOrigin: startRay.origin, rayDir: startRay.direction, axisOrigin: anchor, axisDir: axisDir)
            let t1 = closestParamOnAxis(rayOrigin: currentRay.origin, rayDir: currentRay.direction, axisOrigin: anchor, axisDir: axisDir)
            var delta = (t1 - t0) * 2.0
            if snap.enabled {
                delta = snapValue(delta, step: snap.effectiveScaleStepMeters)
            }
            var nextScale = initialTransform.scale
            switch axis {
            case .x: nextScale.x += delta
            case .y: nextScale.y += delta
            case .z: nextScale.z += delta
            }
            return BuildStudioObjectTransform(
                position: initialTransform.position,
                rotationDegrees: initialTransform.rotationDegrees,
                scale: BuildStudioObjectTransform.clampScale(nextScale),
                coordinateSpace: initialTransform.coordinateSpace
            )
        case .rotate:
            let deltaDeg: Float
            if let p0 = intersectRayPlane(rayOrigin: startRay.origin, rayDir: startRay.direction, planePoint: anchor, planeNormal: axisDir),
               let p1 = intersectRayPlane(rayOrigin: currentRay.origin, rayDir: currentRay.direction, planePoint: anchor, planeNormal: axisDir) {
                let v0 = p0 - anchor
                let v1 = p1 - anchor
                let len0 = simd_length(v0)
                let len1 = simd_length(v1)
                if len0 > 1e-4 && len1 > 1e-4 {
                    let n0 = v0 / len0
                    let n1 = v1 / len1
                    let sinA = simd_dot(simd_cross(n0, n1), axisDir)
                    let cosA = min(max(simd_dot(n0, n1), -1.0), 1.0)
                    deltaDeg = atan2(sinA, cosA) * 180.0 / Float.pi
                } else {
                    deltaDeg = (currentPoint.x - startPoint.x) * 0.5
                }
            } else {
                deltaDeg = (currentPoint.x - startPoint.x) * 0.5
            }
            let effectiveDeg = snap.enabled ? snapValue(deltaDeg, step: snap.effectiveAngleStepDegrees) : deltaDeg
            let deltaQ = simd_quatf(angle: effectiveDeg * Float.pi / 180.0, axis: axisDir)
            let nextQ = simd_normalize(deltaQ * initialTransform.quaternion)
            return BuildStudioObjectTransform(
                position: initialTransform.position,
                rotationDegrees: BuildStudioObjectTransform.eulerDegrees(from: nextQ),
                scale: initialTransform.scale,
                coordinateSpace: initialTransform.coordinateSpace
            )
        }
    }

    /// Resolves a parcel rez position by intersecting a screen tap ray with the horizontal ground plane.
    static func pickTerrainPoint(
        at point: SIMD2<Float>,
        viewportSize: SIMD2<Float>,
        pose: WorldEngineCameraPose,
        terrainHeights: [Float],
        fallbackPosition: SIMD3<Float>
    ) -> SIMD3<Float> {
        let groundZ = terrainHeights.isEmpty
            ? fallbackPosition.z
            : WorldProceduralGeometry.terrainHeight(
                x: fallbackPosition.x,
                y: fallbackPosition.y
            )
        guard let ray = screenRay(at: point, viewportSize: viewportSize, pose: pose),
              let hit = intersectRayPlane(
                  rayOrigin: ray.origin,
                  rayDir: ray.direction,
                  planePoint: SIMD3<Float>(fallbackPosition.x, fallbackPosition.y, groundZ),
                  planeNormal: SIMD3<Float>(0, 0, 1)
              ) else {
            return BuildStudioObjectTransform.clampPosition(fallbackPosition)
        }
        let dist = simd_length(hit - pose.eye)
        if dist > 64.0 || !dist.isFinite {
            let clamped = pose.eye + ray.direction * 4.0
            return BuildStudioObjectTransform.clampPosition(SIMD3<Float>(clamped.x, clamped.y, groundZ + 0.5))
        }
        return BuildStudioObjectTransform.clampPosition(SIMD3<Float>(hit.x, hit.y, groundZ + 0.5))
    }

    private static func intersectRayPlane(
        rayOrigin: SIMD3<Float>,
        rayDir: SIMD3<Float>,
        planePoint: SIMD3<Float>,
        planeNormal: SIMD3<Float>
    ) -> SIMD3<Float>? {
        let denom = simd_dot(rayDir, planeNormal)
        guard abs(denom) > 1e-4 else { return nil }
        let t = simd_dot(planePoint - rayOrigin, planeNormal) / denom
        guard t > 0 else { return nil }
        return rayOrigin + rayDir * t
    }

    private static func closestParamOnAxis(
        rayOrigin: SIMD3<Float>,
        rayDir: SIMD3<Float>,
        axisOrigin: SIMD3<Float>,
        axisDir: SIMD3<Float>
    ) -> Float {
        let w0 = axisOrigin - rayOrigin
        let a = simd_dot(axisDir, axisDir)
        let b = simd_dot(axisDir, rayDir)
        let c = simd_dot(rayDir, rayDir)
        let d = simd_dot(axisDir, w0)
        let e = simd_dot(rayDir, w0)
        let denom = a * c - b * b
        guard abs(denom) > 1e-5 else { return 0 }
        return (b * e - c * d) / denom
    }

    private static func rayToSegmentDistance(
        rayOrigin: SIMD3<Float>,
        rayDir: SIMD3<Float>,
        segStart: SIMD3<Float>,
        segEnd: SIMD3<Float>
    ) -> Float {
        let seg = segEnd - segStart
        let segLenSq = simd_length_squared(seg)
        guard segLenSq > 1e-6 else { return Float.greatestFiniteMagnitude }
        let segDir = seg / sqrt(segLenSq)
        let sRaw = closestParamOnAxis(rayOrigin: rayOrigin, rayDir: rayDir, axisOrigin: segStart, axisDir: segDir)
        let sClamped = min(max(sRaw, 0), sqrt(segLenSq))
        let closestOnSeg = segStart + segDir * sClamped
        let tRay = max(simd_dot(closestOnSeg - rayOrigin, rayDir), 0)
        let closestOnRay = rayOrigin + rayDir * tRay
        return simd_length(closestOnSeg - closestOnRay)
    }

    private static func rayToPointDistance(
        rayOrigin: SIMD3<Float>,
        rayDir: SIMD3<Float>,
        point: SIMD3<Float>
    ) -> Float {
        let t = max(simd_dot(point - rayOrigin, rayDir), 0)
        let closestOnRay = rayOrigin + rayDir * t
        return simd_length(point - closestOnRay)
    }
}

extension BaseWorldRenderEngine {
    func pickGizmoAxis(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldGizmoAxis? {
        WorldGizmoMath.pickAxis(
            at: point,
            viewportSize: viewportSize,
            pose: cameraPose,
            gizmoState: gizmoState
        )
    }

    func pickGizmoAlignHandle(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> WorldGizmoAlignHandle? {
        WorldGizmoMath.pickAlignHandle(
            at: point,
            viewportSize: viewportSize,
            pose: cameraPose,
            gizmoState: gizmoState
        )
    }

    func applyOptimisticPrimTransform(
        localId: Int64,
        transform: BuildStudioObjectTransform
    ) {
        guard transform.hasFiniteComponents,
              let idx = scenePrims.firstIndex(where: { $0.localId == localId }) else { return }
        if transform.coordinateSpace == .attachmentLocal {
            scenePrims[idx].attachmentLocalOffset = transform.position
            scenePrims[idx].rotation = transform.quaternion
            scenePrims[idx].scale = transform.scale
            let parentId = scenePrims[idx].parentId
            if let parentAvatar = scenePrims.first(where: { $0.isAvatar && $0.localId == parentId })
                ?? scenePrims.first(where: { $0.isSelfAvatar }) {
                scenePrims[idx].position = parentAvatar.position + parentAvatar.rotation.act(transform.position)
            }
            rebuildSceneCaches()
            onScenePrimsUpdated?(scenePrims)
            return
        }
        applyOptimisticPrimTransform(
            localId: localId,
            position: transform.position,
            rotation: transform.quaternion,
            scale: transform.scale
        )
    }

    func applyOptimisticPrimTransform(
        localId: Int64,
        position: SIMD3<Float>,
        rotation: simd_quatf,
        scale: SIMD3<Float>
    ) {
        guard let idx = scenePrims.firstIndex(where: { $0.localId == localId }) else { return }
        scenePrims[idx].position = position
        scenePrims[idx].rotation = rotation
        scenePrims[idx].scale = scale
        if gizmoState.targetLocalId == localId {
            gizmoState.anchorPosition = position
            gizmoState.anchorRotation = rotation
            gizmoState.anchorScale = scale
        }
        rebuildSceneCaches()
        onScenePrimsUpdated?(scenePrims)
    }

    func evictTextures(_ ids: Set<UUID>) {
        _ = resourcePool.evictTextures(ids)
    }

    func evictLocalTextures() {
        _ = resourcePool.evictLocalTextures()
    }

    func applyLocalFaceTextureOverride(localId: Int64, faceIndex: Int, textureId: UUID) {
        guard let idx = scenePrims.firstIndex(where: { $0.localId == localId }) else { return }
        if faceIndex < 0 {
            scenePrims[idx].defaultTextureId = textureId
            for key in scenePrims[idx].faceAppearances.keys {
                scenePrims[idx].faceAppearances[key]?.textureId = textureId
            }
        } else {
            var face = scenePrims[idx].faceAppearances[faceIndex]
                ?? WorldPrimFaceAppearance(faceIndex: faceIndex, textureId: scenePrims[idx].defaultTextureId)
            face.textureId = textureId
            scenePrims[idx].faceAppearances[faceIndex] = face
        }
        rebuildSceneCaches()
        onScenePrimsUpdated?(scenePrims)
    }

    func pickTerrainPoint(at point: SIMD2<Float>, viewportSize: SIMD2<Float>) -> SIMD3<Float> {
        let fallback = avatarPosition + SIMD3<Float>(cos(avatarYaw) * 2.5, sin(avatarYaw) * 2.5, 0.5)
        return WorldGizmoMath.pickTerrainPoint(
            at: point,
            viewportSize: viewportSize,
            pose: cameraPose,
            terrainHeights: terrainHeights,
            fallbackPosition: fallback
        )
    }
}

// Mirror cycle 895 (iOS): mouselook self-visibility
// persistence (s1734 stage, Android @02c81807
// Prefs.mouselookSelfVisibility + core fromKey).
// Canonical key wins even if unknown (-> hideAll);
// else legacy hide_self_in_mouselook true->hideAll
// false->showAll; neither -> hideAll. Save writes
// both keys (legacy = mode != showAll). Pick filter
// below now loads this instead of hardcoded .hideAll.
// Controls selector + 7 catalog keys x11 still owed,
// disclosed. iOS: touch mouselook, single window.
extension MouselookSelfVisibility {
    /// Android `storageKey`, verbatim.
    var storageKey: String {
        switch self {
        case .hideAll: return "hide_all"
        case .hideHeadOnly: return "hide_head_only"
        case .showAll: return "show_all"
        }
    }

    /// Android `fromKey`: storageKey or enum name,
    /// case-insensitive; anything else is hideAll.
    static func fromKey(_ key: String?) -> MouselookSelfVisibility {
        guard let key else { return .hideAll }
        for mode in [MouselookSelfVisibility.hideAll,
                     .hideHeadOnly, .showAll] {
            if mode.storageKey.caseInsensitiveCompare(key)
                == .orderedSame
                || mode.androidName
                .caseInsensitiveCompare(key)
                == .orderedSame {
                return mode
            }
        }
        return .hideAll
    }

    private var androidName: String {
        switch self {
        case .hideAll: return "HIDE_ALL"
        case .hideHeadOnly: return "HIDE_HEAD_ONLY"
        case .showAll: return "SHOW_ALL"
        }
    }
}

enum MouselookSelfVisibilityStore {
    static let canonicalKey = "mouselook_self_visibility"
    static let legacyKey = "hide_self_in_mouselook"

    /// Pure Android load order, for tests and for
    /// backup-import mapping.
    static func resolve(
        stored: String?, legacyHide: Bool?
    ) -> MouselookSelfVisibility {
        if let stored {
            return MouselookSelfVisibility.fromKey(stored)
        }
        if let legacyHide {
            return legacyHide ? .hideAll : .showAll
        }
        return .hideAll
    }

    static func load(
        from defaults: UserDefaults = .standard
    ) -> MouselookSelfVisibility {
        resolve(
            stored: defaults.string(forKey: canonicalKey),
            legacyHide: defaults.object(forKey: legacyKey)
                as? Bool
        )
    }

    static func save(
        _ mode: MouselookSelfVisibility,
        to defaults: UserDefaults = .standard
    ) {
        defaults.set(mode.storageKey, forKey: canonicalKey)
        defaults.set(mode != .showAll, forKey: legacyKey)
    }
}

// MARK: - MouselookSelfVisibilityLabels (s1738)

/// Android MouselookVisibilitySelector copy
/// (settings_mouselook_self_visibility_* x11): title,
/// three option labels, three per-mode summaries.
/// Per-field English degradation on blank / raw-key /
/// Android-key / placeholder / control / U+FFFD
/// values.
struct MouselookSelfVisibilityLabels: Equatable {
    var title = "Mouselook Self Visibility"
    var hideAll = "Hide All"
    var hideHeadOnly = "Hide Head Only"
    var showAll = "Show All"
    var summaryHideAll =
        "Hides your avatar body and all body "
            + "attachments while in first-person Mouselook."
    var summaryHideHeadOnly =
        "Hides your classic head, eyes, and "
            + "head-region attachments while keeping body "
            + "and held attachments visible in Mouselook."
    var summaryShowAll =
        "Renders your full avatar body and all body "
            + "attachments during Mouselook."

    static let english = MouselookSelfVisibilityLabels()

    /// Android selector order (enum entries).
    static let orderedModes: [MouselookSelfVisibility] =
        [.hideAll, .hideHeadOnly, .showAll]

    func label(for mode: MouselookSelfVisibility) -> String {
        switch mode {
        case .hideAll: return hideAll
        case .hideHeadOnly: return hideHeadOnly
        case .showAll: return showAll
        }
    }

    func summary(
        for mode: MouselookSelfVisibility
    ) -> String {
        switch mode {
        case .hideAll: return summaryHideAll
        case .hideHeadOnly: return summaryHideHeadOnly
        case .showAll: return summaryShowAll
        }
    }

    static func localized(
        in locale: Locale
    ) -> MouselookSelfVisibilityLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> MouselookSelfVisibilityLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return MouselookSelfVisibilityLabels(
            title: field(
                L10n.Shell.Controls.mouselookSelfVisibilityTitle,
                "settings_mouselook_self_visibility_title",
                e.title
            ),
            hideAll: field(
                L10n.Shell.Controls.mouselookSelfVisibilityHideAll,
                "settings_mouselook_self_visibility"
                    + "_hide_all",
                e.hideAll
            ),
            hideHeadOnly: field(
                L10n.Shell.Controls.mouselookSelfVisibilityHideHeadOnly,
                "settings_mouselook_self_visibility"
                    + "_hide_head_only",
                e.hideHeadOnly
            ),
            showAll: field(
                L10n.Shell.Controls.mouselookSelfVisibilityShowAll,
                "settings_mouselook_self_visibility"
                    + "_show_all",
                e.showAll
            ),
            summaryHideAll: field(
                L10n.Shell.Controls.mouselookSelfVisibilitySummaryHideAll,
                "settings_mouselook_self_visibility"
                    + "_summary_hide_all",
                e.summaryHideAll
            ),
            summaryHideHeadOnly: field(
                L10n.Shell.Controls.mouselookSelfVisibilitySummaryHideHeadOnly,
                "settings_mouselook_self_visibility"
                    + "_summary_hide_head_only",
                e.summaryHideHeadOnly
            ),
            summaryShowAll: field(
                L10n.Shell.Controls.mouselookSelfVisibilitySummaryShowAll,
                "settings_mouselook_self_visibility"
                    + "_summary_show_all",
                e.summaryShowAll
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ShowHudsInMouselook (s1747)

/// Android PR #3003 (277d7070): worn HUDs hide in
/// Mouselook by default; the Controls toggle
/// `show_huds_in_mouselook` (Prefs, default false)
/// keeps them visible/interactive, and RLVa
/// `@showhud=n` always wins over the toggle
/// (SharedHudControlCoordinator.canShowHuds).
enum ShowHudsInMouselookPolicy {
    static func canShowHuds(
        rlvaCanShowHud: Bool,
        isMouselook: Bool,
        showHudsInMouselook: Bool
    ) -> Bool {
        rlvaCanShowHud
            && !suppressedByMouselook(
                isMouselook: isMouselook,
                showHudsInMouselook: showHudsInMouselook
            )
    }

    /// Mouselook-only suppression, independent of
    /// the RLVa flag so each gate lifts on its own.
    static func suppressedByMouselook(
        isMouselook: Bool,
        showHudsInMouselook: Bool
    ) -> Bool {
        isMouselook && !showHudsInMouselook
    }
}

enum ShowHudsInMouselookStore {
    static let key = "show_huds_in_mouselook"

    static func load(
        from defaults: UserDefaults = .standard
    ) -> Bool {
        defaults.object(forKey: key) as? Bool ?? false
    }

    static func save(
        _ value: Bool,
        to defaults: UserDefaults = .standard
    ) {
        defaults.set(value, forKey: key)
    }
}

/// Android settings_show_huds_in_mouselook_* +
/// world_hud_mouselook_hidden_notice copy x11.
/// Per-field English degradation on blank / raw-key /
/// Android-key / placeholder / control / U+FFFD.
struct ShowHudsInMouselookLabels: Equatable {
    var title = "Show HUDs in mouselook"
    var summary =
        "Keep worn HUD attachments visible and "
            + "interactive during first-person Mouselook "
            + "unless blocked by RLVa."
    var hiddenNotice =
        "Worn HUDs are hidden in Mouselook. Exit "
            + "Mouselook or enable Show HUDs in mouselook "
            + "in Controls settings."

    static let english = ShowHudsInMouselookLabels()

    static func localized(
        in locale: Locale
    ) -> ShowHudsInMouselookLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ShowHudsInMouselookLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return ShowHudsInMouselookLabels(
            title: field(
                L10n.Shell.Controls.showHudsInMouselookTitle,
                "settings_show_huds_in_mouselook_title",
                e.title
            ),
            summary: field(
                L10n.Shell.Controls.showHudsInMouselookSummary,
                "settings_show_huds_in_mouselook_summary",
                e.summary
            ),
            hiddenNotice: field(
                L10n.Shell.Controls.showHudsInMouselookHiddenNotice,
                "world_hud_mouselook_hidden_notice",
                e.hiddenNotice
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}
