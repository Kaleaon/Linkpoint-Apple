// Linkpoint for iOS — predictive texture preloading (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5
// (`PredictiveTexturePreloader.kt`, 568 lines, + `FrustumCuller.kt` and
// the `AvatarTextureSlots` / `AvatarAppearanceResolver` surface of
// `AvatarAppearance.kt`). Discovers objects & avatars in the player's
// immediate outer frustum (expanded peripheral cone + camera
// velocity/pan look-ahead + close-range 360° proximity halo) and preloads
// lower-resolution JPEG 2000 mipmaps (32–128 px) BEFORE those objects
// fully enter the active viewport.
//
// `tick()` returns an empty list when disabled — carried verbatim; the
// preloader is NEVER always-on. Viewport objects are NOT preloaded
// (they already get full-res priority in syncObjects); the budget goes
// to imminent arrivals.
//
// Bridge boundary (deliberate): the planner operates on plain Swift value
// types (`PreloadSceneObject`, `AvatarAppearanceSnapshot`) supplied by a
// `PredictivePreloadSceneSource` the bridge implements from base types.
// Base has no `CameraPose`, no `FrustumCuller`, no `AvatarTextureSlots`,
// and no `SceneStore.avatarAppearance()` — the first three are ported in
// this file; the last is bridged from `session.appearances`
// (`AvatarAppearanceStore`, base) — see `BackgroundAssetCache.swift`.
// The `requestMip` closure the bridge wires to the base `TextureFetcher`
// is base follow-up F120-B2 (base `TextureFetcher` has only `request(id)`,
// no `requestMip`/preview-mip surface yet); until it lands the closure
// returns false and the planner queues nothing — the gap is logged, not
// faked. `peekMaterial` returns a Swift `[TextureSlot: UUID]` dict the
// bridge casts from base `GltfMaterial.textures` (base-color first).
//
// Goldens (trunk `PredictiveTexturePreloaderTest`, vectors.py R37):
// eye (0,0,20), center (1,0,20), FOV 60, aspect 1, draw 100 — center prim
// (20,0,20) NOT preloaded; peripheral (20,-15,20) preloaded; near halo
// (-10,0,20) preloaded target 64; far behind (-55,0,20) NOT; distant
// peripheral (38,-27,20) preloaded target 32; outerCount >= 3. Avatar
// test: baked head + glTF base tex prioritized ahead of world prim; HUD
// skipped; avatar target 128. Pan look-ahead: after right pan, rightTex
// first; battery saver caps world mips <= 32; disabled -> empty +
// telemetry.enabled false.

import Foundation
import simd
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

// MARK: - Camera pose & frustum (trunk `CameraPose` + `FrustumCuller`)

/// Camera pose in region space (Z-up). The trunk's `CameraPose` lives in
/// the trunk's scene package with no base equivalent; these four fields
/// are everything `FrustumCuller.fromCamera` and the planner read.
struct CameraPose {
    var eye: SIMD3<Float>
    var center: SIMD3<Float>
    var up: SIMD3<Float>
    var fovYDegrees: Float

    func withEye(_ eye: SIMD3<Float>) -> CameraPose {
        CameraPose(eye: eye, center: center, up: up, fovYDegrees: fovYDegrees)
    }

    func withCenter(_ center: SIMD3<Float>) -> CameraPose {
        CameraPose(eye: eye, center: center, up: up, fovYDegrees: fovYDegrees)
    }

    func withFovYDegrees(_ fov: Float) -> CameraPose {
        CameraPose(eye: eye, center: center, up: up, fovYDegrees: fov)
    }
}

/// Lightweight 6-plane perspective view frustum culler in region space (Z-up).
struct FrustumCuller {
    private struct Plane {
        let nx: Float; let ny: Float; let nz: Float; let d: Float
        func signedDistance(_ p: SIMD3<Float>) -> Float { nx * p.x + ny * p.y + nz * p.z + d }
    }

    private let planes: [Plane]

    /// True when the sphere `(center, radius)` intersects or lies inside the view frustum.
    func intersectsSphere(center: SIMD3<Float>, radius: Float) -> Bool {
        let r = max(0, radius)
        for p in planes where p.signedDistance(center) < -r { return false }
        return true
    }

    /// True when the axis-aligned box `[min, max]` intersects or lies
    /// inside the view frustum — positive p-vertex test against all 6
    /// planes (Android `FrustumCuller.intersectsAabb` rule, c6c98df0;
    /// landed for the cycle-185 adaptive-optimization pipeline so the
    /// octree can prune whole nodes instead of only per-entry spheres).
    func intersectsAabb(min: SIMD3<Float>, max: SIMD3<Float>) -> Bool {
        for p in planes {
            let px: Float = p.nx >= 0 ? max.x : min.x
            let py: Float = p.ny >= 0 ? max.y : min.y
            let pz: Float = p.nz >= 0 ? max.z : min.z
            if p.signedDistance(SIMD3<Float>(px, py, pz)) < 0 { return false }
        }
        return true
    }

    /// Construct the 6 frustum planes directly from a `CameraPose`,
    /// viewport aspect ratio, and near/far clip distances (meters).
    static func fromCamera(pose: CameraPose, aspect: Float, near: Float = 0.1, far: Float = 256) -> FrustumCuller {
        let fwd = SceneMath.normalized(pose.center - pose.eye)
        let right = SceneMath.normalized(simd_cross(fwd, pose.up))
        let up = SceneMath.normalized(simd_cross(right, fwd))

        let halfV = far * Float(tan(Double((pose.fovYDegrees * 0.5).clamped(to: 5 ... 85)) * .pi / 180))
        let halfH = halfV * max(0.2, aspect)
        let frontFar = fwd * far

        let nearCenter = pose.eye + fwd * near
        let farCenter = pose.eye + frontFar

        func planeFromPointNormal(_ point: SIMD3<Float>, _ normal: SIMD3<Float>) -> Plane {
            let n = SceneMath.normalized(normal)
            return Plane(nx: n.x, ny: n.y, nz: n.z, d: -(n.x * point.x + n.y * point.y + n.z * point.z))
        }

        let nearP = planeFromPointNormal(nearCenter, fwd)
        let farP = planeFromPointNormal(farCenter, -fwd)
        let rightP = planeFromPointNormal(pose.eye, SceneMath.normalized(simd_cross(up, frontFar + right * halfH)))
        let leftP = planeFromPointNormal(pose.eye, SceneMath.normalized(simd_cross(frontFar - right * halfH, up)))
        let topP = planeFromPointNormal(pose.eye, SceneMath.normalized(simd_cross(frontFar + up * halfV, right)))
        let bottomP = planeFromPointNormal(pose.eye, SceneMath.normalized(simd_cross(right, frontFar - up * halfV)))

        return FrustumCuller(planes: [nearP, farP, leftP, rightP, topP, bottomP])
    }
}

// MARK: - Avatar texture slots & BoM resolution (trunk `AvatarTextureSlots` + `AvatarAppearanceResolver`)

/// Second Life / OpenSim avatar appearance slots. Face indices and
/// sentinel UUIDs follow the official viewer's `LLAvatarAppearanceDefines`.
enum AvatarTextureSlots {
    // Classic layer slots (fallbacks when a simulator sends unbaked textures).
    // s1126: canonical LLAvatarAppearanceDefines order —
    // shirt/pants are 1/2, bodypaint 5/6 (was swapped).
    static let headBodypaint: Int = 0
    static let upperShirt: Int = 1
    static let lowerPants: Int = 2
    static let eyesIris: Int = 3
    static let hair: Int = 4
    static let upperBodypaint: Int = 5
    static let lowerBodypaint: Int = 6
    static let skirt: Int = 18

    // Server-side baked / Bakes on Mesh slots.
    static let headBaked: Int = 8
    static let upperBaked: Int = 9
    static let lowerBaked: Int = 10
    static let eyesBaked: Int = 11
    static let skirtBaked: Int = 19
    static let hairBaked: Int = 20
    static let leftArmBaked: Int = 40
    static let leftLegBaked: Int = 41
    static let aux1Baked: Int = 42
    static let aux2Baked: Int = 43
    static let aux3Baked: Int = 44

    /// Official `IMG_INVISIBLE`: fully hides the avatar/attachment face.
    static let imgInvisible = UUID(uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
    /// Official `IMG_TRANSPARENT`: built-in fully transparent texture
    /// (Android AvatarTextureSlots.IMG_TRANSPARENT, session 1868).
    static let imgTransparent = UUID(uuidString: "8dcd4a48-2d37-4909-9f78-f7a9eb4ef903")!
    /// Official `IMG_DEFAULT_AVATAR`: default fallback avatar texture.
    static let imgDefaultAvatar = UUID(uuidString: "c228d1cf-4b5d-4ba8-84f4-899a0796aa97")!

    /// Official Bakes on Mesh (`IMG_USE_BAKED_*`) sentinel UUIDs mapped to their avatar TE slot.
    static let bomHead = UUID(uuidString: "5a9f4a74-30f2-821c-b88d-70499d3e7183")!
    static let bomUpper = UUID(uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
    static let bomLower = UUID(uuidString: "24daea5f-0539-cfcf-047f-fbc40b2786ba")!
    static let bomEyes = UUID(uuidString: "52cc6bb6-2ee5-e632-d3ad-50197b1dcb8a")!
    static let bomSkirt = UUID(uuidString: "43529ce8-7faa-ad92-165a-bc4078371687")!
    static let bomHair = UUID(uuidString: "09aac1fb-6bce-0bee-7d44-caac6dbb6c63")!
    static let bomLeftArm = UUID(uuidString: "ff62763f-d60a-9855-890b-0c96f8f8cd98")!
    static let bomLeftLeg = UUID(uuidString: "8e915e25-31d1-cc95-ae08-d58a47488251")!
    static let bomAux1 = UUID(uuidString: "9742065b-19b5-297c-858a-29711d539043")!
    static let bomAux2 = UUID(uuidString: "03642e83-2bd1-4eb9-34b4-4c47ed586d2d")!
    static let bomAux3 = UUID(uuidString: "edd51b77-fc10-ce7a-4b3d-011dfc349e4f")!

    static let bomUUIDToSlot: [UUID: Int] = [
        bomHead: headBaked, bomUpper: upperBaked, bomLower: lowerBaked,
        bomEyes: eyesBaked, bomSkirt: skirtBaked, bomHair: hairBaked,
        bomLeftArm: leftArmBaked, bomLeftLeg: leftLegBaked,
        bomAux1: aux1Baked, bomAux2: aux2Baked, bomAux3: aux3Baked,
    ]

    /// Classic fallback slot order when a baked slot has not landed yet on legacy sims.
    /// Exactly the six classic channels (Android
    /// FALLBACK_SLOTS, pinned dd00b7ab, session 1915):
    /// shirt/pants before bodypaint, no aux/left-limb
    /// entries -- BoM-only channels never fall back.
    static let fallbackSlots: [Int: [Int]] = [
        headBaked: [headBodypaint],
        upperBaked: [upperShirt, upperBodypaint],
        lowerBaked: [lowerPants, lowerBodypaint],
        eyesBaked: [eyesIris],
        hairBaked: [hair],
        skirtBaked: [skirt],
    ]

    static let nullId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    /// The grid's built-in plain white texture.
    static let blankId = UUID(uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")!

    /// True only for the null UUID and `IMG_DEFAULT_AVATAR`
    /// (Android AvatarTextureSlots.isUnsetTexture, pinned
    /// 66251240, session 1912): blank is a real fetchable
    /// texture, and invisible/transparent/BoM sentinels
    /// carry their own resolution paths, so none of them
    /// count as unset. AppearanceWire148Policy carries the
    /// same predicate for the legacy bake handshake; the
    /// session-1912 XCTest pins both to this exact set.
    static func isUnsetTexture(_ id: UUID) -> Bool {
        id == nullId || id == imgDefaultAvatar
    }

    /// True for built-in fully transparent textures
    /// (`IMG_INVISIBLE` and `IMG_TRANSPARENT`); mirrors
    /// Android AvatarTextureSlots.isInvisibleTexture.
    static func isInvisibleTexture(_ id: UUID) -> Bool {
        id == imgInvisible || id == imgTransparent
    }

    /// True for a Bakes on Mesh sentinel UUID; mirrors
    /// Android AvatarTextureSlots.isBomSentinel.
    static func isBomSentinel(_ id: UUID) -> Bool {
        bomUUIDToSlot[id] != nil
    }

    /// True for ids that can never name a glTF material asset: the
    /// null/blank UUIDs, built-in invisible/default-avatar
    /// textures, and Bakes on Mesh sentinels (Android
    /// MaterialFetcher.isSentinelMaterialId, 790bde89, widened
    /// with `IMG_DEFAULT_AVATAR` in fcd9f46c, session 1904).
    /// A face or terrain layer carrying one in its material
    /// slot has no material to fetch; requesting it would
    /// enqueue a doomed capability download and a failure
    /// tombstone for a sentinel. iOS has no MaterialFetcher
    /// type, so the refusal lives here and at every
    /// peek/request seam; MeshLodStore inherits it exactly
    /// as Android MeshFetcher widened in the same commit.
    static func isSentinelMaterialId(_ id: UUID) -> Bool {
        id == nullId || id == blankId
            || isInvisibleTexture(id)
            || id == imgDefaultAvatar || isBomSentinel(id)
    }

    /// True for ids that name no fetchable avatar-prefetch
    /// asset of any kind (Android 5161f206): the material
    /// sentinel set, which since session 1904 (Android
    /// fcd9f46c) itself includes `IMG_DEFAULT_AVATAR`, so
    /// the two sets now coincide. One predicate gates
    /// texture, anim, sculpt/mesh, and material prefetch
    /// so the paths cannot drift apart.
    static func isSentinelPrefetchAssetId(_ id: UUID) -> Bool {
        isSentinelMaterialId(id) || id == imgDefaultAvatar
    }

    /// Resolve a material or texture UUID with no owning avatar
    /// (terrain layers, unowned faces) for fetching/uploading:
    /// null/blank/invisible/default-avatar/BoM sentinels
    /// resolve to nil so the
    /// layer keeps its fallback colour / factor-only shading
    /// instead of enqueueing a fetch for a sentinel id (Android
    /// resolveTerrainTextureId, 363989aa, via
    /// resolveSecondaryTexture with hasOwnerAvatar = false).
    static func resolveUnownedTextureId(_ id: UUID?) -> UUID? {
        guard let id, !isSentinelMaterialId(id) else { return nil }
        return id
    }
}

struct ResolvedAvatarTexture {
    let textureId: UUID?
    /// True when the face resolved to `IMG_INVISIBLE` and must be hidden.
    let isInvisible: Bool
    /// True when the face resolved through a Bakes on Mesh sentinel.
    let isBom: Bool
    /// The avatar baked slot index when `isBom` is true, else nil.
    let bomSlot: Int?
}

/// Bakes on Mesh resolution (trunk `AvatarAppearanceResolver`).
/// `appearance` carries the avatar's baked channels pre-resolved by the
/// bridge from base `AppearanceTextures` (explicit faces only, keyed by
/// the trunk slot ints); `avatarFaceTextures` carries the avatar
/// object's own TextureEntry explicit faces (face index -> id).
enum AvatarAppearanceResolver {
    /// Look up the concrete texture UUID for one avatar baked slot,
    /// checking optional client-only BoM overrides first, then `appearance` and `avatarFaceTextures`.
    static func bakedTextureFor(
        slot: Int,
        appearance: AvatarAppearanceSnapshot?,
        avatarFaceTextures: [Int: UUID]?,
        localBomOverrideResolver: ((Int) -> UUID?)? = nil
    ) -> UUID? {
        if let localOverride = localBomOverrideResolver?(slot),
           !AvatarTextureSlots.isUnsetTexture(localOverride) {
            return localOverride
        }
        func lookup(_ faces: [Int: UUID]?, _ faceIndex: Int) -> UUID? {
            guard let faces, let id = faces[faceIndex], !AvatarTextureSlots.isUnsetTexture(id) else { return nil }
            return id
        }
        // 1. Primary baked slot from AvatarAppearance, then avatar ObjectUpdate TE.
        if let found = lookup(appearance?.stateBakedTextureIds, slot) { return found }
        if let found = lookup(avatarFaceTextures, slot) { return found }
        // 2. Fallback to classic layer slots (e.g., OpenSim grids sending unbaked wearables).
        for fallback in AvatarTextureSlots.fallbackSlots[slot] ?? [] {
            if let found = lookup(appearance?.stateBakedTextureIds, fallback) { return found }
            if let found = lookup(avatarFaceTextures, fallback) { return found }
        }
        return nil
    }

    /// Resolve any texture UUID on an avatar or body attachment,
    /// substituting Bakes on Mesh sentinels (`IMG_USE_BAKED_*`) with the
    /// owning avatar's client-only BoM override (for self avatar) or real baked texture UUID
    /// and flagging `IMG_INVISIBLE`.
    static func resolveTexture(
        _ id: UUID?,
        appearance: AvatarAppearanceSnapshot?,
        avatarFaceTextures: [Int: UUID]?,
        localBomOverrideResolver: ((Int) -> UUID?)? = nil
    ) -> ResolvedAvatarTexture {
        guard let id, id != AvatarTextureSlots.nullId, id != AvatarTextureSlots.blankId else {
            return ResolvedAvatarTexture(textureId: nil, isInvisible: false, isBom: false, bomSlot: nil)
        }
        if id == AvatarTextureSlots.imgInvisible {
            return ResolvedAvatarTexture(textureId: nil, isInvisible: true, isBom: false, bomSlot: nil)
        }
        guard let slot = AvatarTextureSlots.bomUUIDToSlot[id] else {
            return ResolvedAvatarTexture(textureId: id, isInvisible: false, isBom: false, bomSlot: nil)
        }
        let baked = bakedTextureFor(
            slot: slot,
            appearance: appearance,
            avatarFaceTextures: avatarFaceTextures,
            localBomOverrideResolver: localBomOverrideResolver
        )
        if baked == AvatarTextureSlots.imgInvisible {
            return ResolvedAvatarTexture(textureId: nil, isInvisible: true, isBom: true, bomSlot: slot)
        }
        let usable = baked.flatMap { $0 == AvatarTextureSlots.blankId || AvatarTextureSlots.isUnsetTexture($0) ? nil : $0 }
        return ResolvedAvatarTexture(textureId: usable, isInvisible: false, isBom: true, bomSlot: slot)
    }
}

// MARK: - Request & telemetry

/// One predictive low-resolution mipmap preload decision.
struct PredictiveTextureRequest {
    let textureId: UUID
    let targetMaxDimension: Int
    let priorityScore: Float
    let isAvatarAsset: Bool
    let inOuterFrustumZone: Bool
}

/// Live diagnostics emitted by `PredictiveTexturePreloader` for Settings UI and world HUD.
struct PredictivePreloadTelemetry {
    var enabled: Bool = true
    var outerZoneObjects: Int = 0
    var queuedThisPass: Int = 0
    var totalMipsQueued: Int64 = 0
    var totalMipsDecoded: Int64 = 0
    var totalMipsUpgraded: Int64 = 0
    var lastPassTimestampMs: Int64 = 0
}

// MARK: - Scene source (bridge adapter boundary)

/// One scene object, pre-resolved by the bridge from base `SimObject`.
struct PreloadSceneObject {
    let localId: Int64
    let fullId: UUID?
    let parentId: Int64
    let isAvatar: Bool
    /// The attachment point id for attachments (`SimObject.state` is the
    /// attachment point for attachments, per base `Objects.kt`; 0 when the
    /// object is not an attachment). The planner skips HUD roots via
    /// `isHudAttachmentPoint` (points 31...38). The bridge supplies it
    /// (`SessionBridge.preloadObject(from:)`); the field was missing from
    /// this shape, so the HUD check at the plan step could not compile
    /// (run 124).
    let attachmentPoint: Int
    let scale: SIMD3<Float>
    /// Default face texture id (nil when the face has no texture).
    let defaultTextureId: UUID?
    /// Explicit face texture ids (face index -> id), BoM sentinels NOT resolved.
    let explicitFaceTextures: [Int: UUID]
    /// Non-null per-face material asset ids.
    let materialIds: [UUID]
}

/// One avatar's appearance for the planner: the baked channels from
/// base `AppearanceTextures` (explicit faces only, keyed by trunk slot
/// ints) plus the active `.anim` ids. See `BackgroundAssetCache.swift`
/// for the bridge wiring.
extension AvatarAppearanceSnapshot {
    /// Baked channels from base `AppearanceTextures`, keyed by trunk slot int.
    var stateBakedTextureIds: [Int: UUID] { bakedTextureIds }
}

protocol PredictivePreloadSceneSource: AnyObject {
    func snapshotObjects() -> [PreloadSceneObject]
    func sceneVersion() -> Int64
    func worldPosition(of localId: Int64) -> SIMD3<Float>?
    func attachmentRoot(of object: PreloadSceneObject) -> PreloadSceneObject?
    func object(localId: Int64) -> PreloadSceneObject?
    func avatarAppearance(for fullId: UUID) -> AvatarAppearanceSnapshot?
}

// MARK: - PredictiveTexturePreloader

/// Predictive texture preloading engine (trunk `PredictiveTexturePreloader`).
final class PredictiveTexturePreloader {
    static let defaultMinIntervalMs: Int64 = 240
    static let defaultMaxRequestsPerPass: Int = 12
    static let batterySaverMaxRequestsPerPass: Int = 5
    static let outerFovMarginDegrees: Float = 32
    static let outerRangeMultiplier: Float = 1.18
    static let outerRangeExtraMeters: Float = 36
    static let nearHaloRadiusMeters: Float = 18
    static let batterySaverNearHaloMeters: Float = 10
    static let peripheralPullbackMeters: Float = 2.5
    static let lookaheadSeconds: Float = 0.65
    static let maxPredictedSpeedMps: Float = 24
    static let avatarBoundsRadius: Float = 2.2

    /// Mipmap target dimensions (trunk `TextureFetcher` constants —
    /// base follow-up F120-B2 owns the fetcher side).
    static let minPreloadMipDim: Int = 32
    static let defaultPreloadMipDim: Int = 64
    static let avatarPreloadMipDim: Int = 128

    /// The 6 baked slots the planner warms (trunk `BAKED_SLOTS`).
    static let bakedSlots: [Int] = [
        AvatarTextureSlots.headBaked, AvatarTextureSlots.upperBaked,
        AvatarTextureSlots.lowerBaked, AvatarTextureSlots.eyesBaked,
        AvatarTextureSlots.hairBaked, AvatarTextureSlots.skirtBaked,
    ]

    private let minIntervalMs: Int64
    private let stateGate = PredictivePreloaderStateGate()
    let workerQueue = PredictivePreloadWorkerQueue()
    let residentFullIndex = ResidentFullTextureIndex()
    private(set) var telemetry = PredictivePreloadTelemetry()
    var telemetryDidChange: ((PredictivePreloadTelemetry) -> Void)?

    var enabled: Bool = true {
        didSet {
            let active = effectiveEnabled
            stateGate.enabled = active
            if !active {
                workerQueue.invalidate()
            }
            telemetry.enabled = active
            telemetryDidChange?(telemetry)
        }
    }

    /// Non-destructive runtime suspension driven by `CellularDataSaverPolicy`.
    /// Never mutates `enabled` so returning to unmetered Wi-Fi restores the
    /// user's saved predictive preloading preference immediately.
    var suspendedByDataSaver: Bool = false {
        didSet {
            let active = effectiveEnabled
            stateGate.enabled = active
            if !active {
                workerQueue.invalidate()
            }
            telemetry.enabled = active
            telemetryDidChange?(telemetry)
        }
    }

    /// Non-destructive runtime suspension driven by the
    /// reactive preloading policy (mirror cycle 899 /
    /// session 1741): constrained device tier, effective
    /// battery saver (app or Low Power Mode), or thermal
    /// protection. Like the Data Saver flag it never
    /// mutates `enabled`, so the saved preference restores
    /// the moment every gate clears.
    var suspendedByReactivePolicy: Bool = false {
        didSet {
            let active = effectiveEnabled
            stateGate.enabled = active
            if !active {
                workerQueue.invalidate()
            }
            telemetry.enabled = active
            telemetryDidChange?(telemetry)
        }
    }

    var effectiveEnabled: Bool {
        enabled && !suspendedByDataSaver
            && !suspendedByReactivePolicy
    }

    private var prevEye: SIMD3<Float>?
    private var prevForward: SIMD3<Float>?
    private var prevPoseMs: Int64 = 0

    init(minIntervalMs: Int64 = defaultMinIntervalMs) {
        self.minIntervalMs = minIntervalMs
    }

    /// Run a throttled predictive preload pass from the 3D render/sync
    /// loop. Returns the list of newly queued predictive mipmap requests
    /// (empty when throttled, disabled, or suspended by Data Saver).
    @discardableResult
    func tick(
        pose: CameraPose,
        aspect: Float,
        viewportFovDegrees: Float,
        drawDistanceMeters: Float,
        scene: PredictivePreloadSceneSource,
        selfId: UUID?,
        nowMs: Int64,
        peekMaterial: (UUID) -> [TextureSlot: UUID]? = { _ in nil },
        isTextureAlreadyReadyOrQueued: (UUID) -> Bool = { _ in false },
        requestMip: (UUID, Int) -> Bool,
        decodedMipsCount: () -> Int64 = { 0 },
        upgradedMipsCount: () -> Int64 = { 0 },
        batterySaver: Bool = false,
        maxRequestsPerPass: Int? = nil
    ) -> [PredictiveTextureRequest] {
        guard effectiveEnabled else {
            telemetry.enabled = false
            telemetry.queuedThisPass = 0
            telemetry.totalMipsDecoded = decodedMipsCount()
            telemetry.totalMipsUpgraded = upgradedMipsCount()
            telemetryDidChange?(telemetry)
            return []
        }

        let maxRequests = maxRequestsPerPass ?? (batterySaver ? Self.batterySaverMaxRequestsPerPass : Self.defaultMaxRequestsPerPass)
        let motion = updateCameraMotion(pose: pose, nowMs: nowMs)
        let significantMove = PredictivePreloaderStateGate.isSignificantMove(
            speedMps: motion.speedMetersPerSec,
            angularTurnDot: motion.angularTurnDot
        )
        guard stateGate.tryBeginPass(
            nowMs: nowMs,
            minIntervalMs: minIntervalMs,
            significantMove: significantMove
        ) else { return [] }

        let (outerCount, plan) = planPreloads(
            pose: pose, aspect: aspect, viewportFovDegrees: viewportFovDegrees,
            drawDistanceMeters: drawDistanceMeters, scene: scene, selfId: selfId,
            motion: motion, peekMaterial: peekMaterial,
            isTextureAlreadyReadyOrQueued: { [residentFullIndex] id in
                residentFullIndex.isResidentFull(id) || isTextureAlreadyReadyOrQueued(id)
            },
            batterySaver: batterySaver, maxRequests: maxRequests
        )

        var queued: [PredictiveTextureRequest] = []
        for req in plan where requestMip(req.textureId, req.targetMaxDimension) {
            queued.append(req)
        }
        stateGate.noteQueued(queued.count)
        workerQueue.enqueueResults(queued.map(\.textureId), preloaderEnabled: effectiveEnabled)

        telemetry = PredictivePreloadTelemetry(
            enabled: true,
            outerZoneObjects: outerCount,
            queuedThisPass: queued.count,
            totalMipsQueued: stateGate.totalMipsQueued,
            totalMipsDecoded: decodedMipsCount(),
            totalMipsUpgraded: upgradedMipsCount(),
            lastPassTimestampMs: nowMs
        )
        telemetryDidChange?(telemetry)
        return queued
    }

    /// Evaluates whether the renderer may submit a new off-thread predictive
    /// preload pass under `PredictivePreloadSchedulePolicy` (100 ms throttle).
    func shouldScheduleOffload(
        predictivePreloadsAllowed: Bool,
        nowNs: UInt64,
        lastScheduleNs: UInt64
    ) -> Bool {
        PredictivePreloadSchedulePolicy.shouldSchedule(
            predictivePreloadsAllowed: predictivePreloadsAllowed,
            enabled: effectiveEnabled,
            nowNs: nowNs,
            lastScheduleNs: lastScheduleNs
        )
    }

    /// Drains buffered preload texture IDs produced by background passes for
    /// the renderer's Metal warm queue (bounded by `PredictivePreloadOffload`).
    func drainOffloadResults(
        maxCount: Int = PredictivePreloadOffload.maxPredictiveWarmQueue
    ) -> [UUID] {
        workerQueue.drain(maxCount: maxCount)
    }

    /// Reset motion history (e.g., on region change or teleport).
    func resetMotion() {
        prevEye = nil
        prevForward = nil
        prevPoseMs = 0
        stateGate.resetMotion()
        workerQueue.invalidate()
    }

    struct CameraMotion {
        let forward: SIMD3<Float>
        let velocity: SIMD3<Float>
        let turnDirection: SIMD3<Float>
        let speedMetersPerSec: Float
        let angularTurnDot: Float
    }

    private func updateCameraMotion(pose: CameraPose, nowMs: Int64) -> CameraMotion {
        let fwd = SceneMath.normalized(pose.center - pose.eye)
        let pe = prevEye
        let pf = prevForward
        let dtSec: Float = prevPoseMs > 0 ? Float(nowMs - prevPoseMs) / 1000 : 0
        let dtClamped = min(2.0, max(0.016, dtSec))

        var vel = SIMD3<Float>(0, 0, 0)
        var speed: Float = 0
        var turnDir = SIMD3<Float>(0, 0, 0)
        var turnDot: Float = 1

        if let pe, let pf, dtSec > 0 {
            let dx = pose.eye.x - pe.x
            let dy = pose.eye.y - pe.y
            let dz = pose.eye.z - pe.z
            let distMoved = sqrt(dx * dx + dy * dy + dz * dz)
            // Ignore sudden teleports (> 30 m jump in a single interval).
            if distMoved <= 30 {
                let rawSpeed = min(distMoved / dtClamped, Self.maxPredictedSpeedMps)
                if distMoved > 1e-4 {
                    let inv = rawSpeed / distMoved
                    vel = SIMD3<Float>(dx * inv, dy * inv, dz * inv)
                    speed = rawSpeed
                }
            }
            turnDot = max(-1, min(1, fwd.x * pf.x + fwd.y * pf.y + fwd.z * pf.z))
            let tx = fwd.x - pf.x, ty = fwd.y - pf.y, tz = fwd.z - pf.z
            let tLen = sqrt(tx * tx + ty * ty + tz * tz)
            if tLen > 0.005 {
                turnDir = SIMD3<Float>(tx / tLen, ty / tLen, tz / tLen)
            }
        }

        prevEye = pose.eye
        prevForward = fwd
        prevPoseMs = nowMs
        return CameraMotion(forward: fwd, velocity: vel, turnDirection: turnDir, speedMetersPerSec: speed, angularTurnDot: turnDot)
    }

    /// Pure, deterministic planner evaluating every scene object against
    /// the viewport frustum, expanded peripheral predictive frustum,
    /// motion/turn look-ahead frustum, and near halo.
    /// Returns `(outerZoneObjectCount, prioritizedTextureRequests)`.
    func planPreloads(
        pose: CameraPose,
        aspect: Float,
        viewportFovDegrees: Float,
        drawDistanceMeters: Float,
        scene: PredictivePreloadSceneSource,
        selfId: UUID?,
        motion: CameraMotion? = nil,
        peekMaterial: (UUID) -> [TextureSlot: UUID]? = { _ in nil },
        isTextureAlreadyReadyOrQueued: (UUID) -> Bool = { _ in false },
        batterySaver: Bool = false,
        maxRequests: Int = defaultMaxRequestsPerPass
    ) -> (Int, [PredictiveTextureRequest]) {
        let all = scene.snapshotObjects()
        guard !all.isEmpty, maxRequests > 0 else { return (0, []) }
        let motion = motion ?? CameraMotion(
            forward: SceneMath.normalized(pose.center - pose.eye),
            velocity: SIMD3<Float>(0, 0, 0),
            turnDirection: SIMD3<Float>(0, 0, 0),
            speedMetersPerSec: 0,
            angularTurnDot: 1
        )

        let safeAspect = max(0.2, aspect)
        let clampedDraw = max(16, drawDistanceMeters)
        let outerFar: Float = batterySaver
            ? min(clampedDraw * 1.08, clampedDraw + 16)
            : min(clampedDraw * Self.outerRangeMultiplier, clampedDraw + Self.outerRangeExtraMeters)
        let outerFarSq = outerFar * outerFar
        let nearHaloRadius: Float = batterySaver ? Self.batterySaverNearHaloMeters : Self.nearHaloRadiusMeters
        let nearHaloSq = nearHaloRadius * nearHaloRadius

        let viewportFrustum = FrustumCuller.fromCamera(
            pose: pose.withFovYDegrees(min(120, max(20, viewportFovDegrees))),
            aspect: safeAspect, near: 0.1, far: clampedDraw
        )

        // Expanded peripheral frustum: widens FOV margin and pulls origin
        // slightly back so objects just beyond the screen edges are captured early.
        let outerFovMargin: Float = batterySaver ? 18 : Self.outerFovMarginDegrees
        let pulledBackEye = pose.eye - motion.forward * Self.peripheralPullbackMeters
        let outerFrustum = FrustumCuller.fromCamera(
            pose: pose.withEye(pulledBackEye).withCenter(pulledBackEye + motion.forward)
                .withFovYDegrees(min(142, viewportFovDegrees + outerFovMargin)),
            aspect: safeAspect, near: 0.1, far: outerFar + Self.peripheralPullbackMeters
        )

        // Motion / angular pan look-ahead frustum projecting where the camera is heading in ~0.65 s.
        let hasMotion = motion.speedMetersPerSec >= 0.4 || motion.angularTurnDot < 0.997
        let lookAheadFrustum: FrustumCuller? = hasMotion ? {
            let leadEye = pose.eye + motion.velocity * Self.lookaheadSeconds
            let leadFwd = SceneMath.normalized(motion.forward + motion.turnDirection * 0.45)
            return FrustumCuller.fromCamera(
                pose: pose.withEye(leadEye).withCenter(leadEye + leadFwd)
                    .withFovYDegrees(min(135, viewportFovDegrees + 18)),
                aspect: safeAspect, near: 0.1, far: outerFar
            )
        }() : nil

        var bestByTexture: [UUID: PredictiveTextureRequest] = [:]
        var outerZoneObjects = 0

        func considerTexture(_ texId: UUID?, targetDim: Int, score: Float, isAvatar: Bool, inOuterZone: Bool) {
            guard let texId,
                  texId != AvatarTextureSlots.nullId,
                  texId != AvatarTextureSlots.blankId,
                  !AvatarTextureSlots.isInvisibleTexture(texId),
                  !AvatarTextureSlots.isBomSentinel(texId),
                  texId != AvatarTextureSlots.imgDefaultAvatar else { return }
            guard !isTextureAlreadyReadyOrQueued(texId) else { return }
            if let existing = bestByTexture[texId] {
                bestByTexture[texId] = PredictiveTextureRequest(
                    textureId: texId,
                    targetMaxDimension: max(existing.targetMaxDimension, targetDim),
                    priorityScore: min(existing.priorityScore, score),
                    isAvatarAsset: existing.isAvatarAsset || isAvatar,
                    inOuterFrustumZone: existing.inOuterFrustumZone || inOuterZone
                )
            } else {
                bestByTexture[texId] = PredictiveTextureRequest(
                    textureId: texId, targetMaxDimension: targetDim, priorityScore: score,
                    isAvatarAsset: isAvatar, inOuterFrustumZone: inOuterZone
                )
            }
        }

        // Pre-index body attachments by owner avatar localId so we inspect each avatar's position once.
        var bodyAttachmentsByOwner: [Int64: [PreloadSceneObject]] = [:]
        var avatars: [PreloadSceneObject] = []
        var worldObjects: [PreloadSceneObject] = []
        for o in all {
            if o.isAvatar {
                avatars.append(o)
            } else if let root = scene.attachmentRoot(of: o) {
                if isHudAttachmentPoint(root.attachmentPoint) { continue }
                guard let owner = scene.object(localId: root.parentId), owner.isAvatar else { continue }
                bodyAttachmentsByOwner[owner.localId, default: []].append(o)
            } else {
                worldObjects.append(o)
            }
        }

        // Helper: approach bonus (higher when object lies along camera turn or velocity direction).
        func approachBonus(_ dirX: Float, _ dirY: Float, _ dirZ: Float, _ invDist: Float) -> Float {
            let nx = dirX * invDist, ny = dirY * invDist, nz = dirZ * invDist
            var bonus: Float = 0
            if motion.speedMetersPerSec >= 0.4 {
                let velNorm = SceneMath.normalized(motion.velocity)
                let dot = max(0, nx * velNorm.x + ny * velNorm.y + nz * velNorm.z)
                bonus += dot * 18
            }
            if motion.angularTurnDot < 0.997 {
                let dot = max(0, nx * motion.turnDirection.x + ny * motion.turnDirection.y + nz * motion.turnDirection.z)
                bonus += dot * 22
            }
            return bonus
        }

        // 1. Evaluate avatars + their body attachments (highest visual impact when entering viewport).
        for avatar in avatars {
            guard let pos = scene.worldPosition(of: avatar.localId) else { continue }
            let dx = pos.x - pose.eye.x, dy = pos.y - pose.eye.y, dz = pos.z - pose.eye.z
            let d2 = dx * dx + dy * dy + dz * dz
            guard d2 <= outerFarSq else { continue }

            let isSelf = selfId != nil && avatar.fullId == selfId
            let inViewport = isSelf || viewportFrustum.intersectsSphere(center: pos, radius: Self.avatarBoundsRadius)
            let inPredictive = inViewport
                || d2 <= nearHaloSq
                || outerFrustum.intersectsSphere(center: pos, radius: Self.avatarBoundsRadius)
                || (lookAheadFrustum?.intersectsSphere(center: pos, radius: Self.avatarBoundsRadius) == true)
            guard inPredictive else { continue }

            let inOuterOnly = !inViewport
            if inOuterOnly { outerZoneObjects += 1 }

            let dist = sqrt(d2)
            let invDist: Float = dist > 1e-4 ? 1 / dist : 0
            let targetDim = Self.selectTargetMipDimension(
                distanceMeters: dist, radiusMeters: Self.avatarBoundsRadius, isAvatar: true, batterySaver: batterySaver
            )
            let baseScore: Float
            if isSelf {
                baseScore = 0
            } else if inOuterOnly {
                baseScore = 10 + dist * 0.6 - approachBonus(dx, dy, dz, invDist)
            } else {
                baseScore = 40 + dist * 0.8
            }

            let appearance = avatar.fullId.flatMap { scene.avatarAppearance(for: $0) }
            for slot in Self.bakedSlots {
                let baked = AvatarAppearanceResolver.bakedTextureFor(
                    slot: slot, appearance: appearance, avatarFaceTextures: avatar.explicitFaceTextures
                )
                considerTexture(baked, targetDim: targetDim, score: baseScore, isAvatar: true, inOuterZone: inOuterOnly)
            }

            for att in bodyAttachmentsByOwner[avatar.localId] ?? [] {
                collectObjectTextures(
                    obj: att, ownerAppearance: appearance,
                    ownerFaceTextures: avatar.explicitFaceTextures, peekMaterial: peekMaterial
                ) { texId in
                    considerTexture(texId, targetDim: targetDim, score: baseScore + 2, isAvatar: true, inOuterZone: inOuterOnly)
                }
            }
        }

        // 2. Evaluate world prims & meshes in the immediate predictive frustum / near halo.
        for obj in worldObjects {
            guard obj.defaultTextureId != nil || !obj.explicitFaceTextures.isEmpty || !obj.materialIds.isEmpty else { continue }
            guard let pos = scene.worldPosition(of: obj.localId) else { continue }
            let dx = pos.x - pose.eye.x, dy = pos.y - pose.eye.y, dz = pos.z - pose.eye.z
            let d2 = dx * dx + dy * dy + dz * dz
            guard d2 <= outerFarSq else { continue }

            let radius = Self.boundingRadius(obj)
            let inViewport = viewportFrustum.intersectsSphere(center: pos, radius: radius)
            // Viewport objects already get full-res priority in syncObjects;
            // focus preload budget on imminent arrivals.
            let inPredictive: Bool
            if inViewport {
                inPredictive = false
            } else {
                inPredictive = d2 <= nearHaloSq
                    || outerFrustum.intersectsSphere(center: pos, radius: radius)
                    || (lookAheadFrustum?.intersectsSphere(center: pos, radius: radius) == true)
            }
            guard inPredictive else { continue }

            outerZoneObjects += 1
            let dist = sqrt(d2)
            let invDist: Float = dist > 1e-4 ? 1 / dist : 0
            let targetDim = Self.selectTargetMipDimension(
                distanceMeters: dist, radiusMeters: radius, isAvatar: false, batterySaver: batterySaver
            )
            // Favor larger, closer objects moving toward the viewport center.
            let sizeBonus = min(radius * 2, 12)
            let score = 100 + dist - sizeBonus - approachBonus(dx, dy, dz, invDist)

            collectObjectTextures(
                obj: obj, ownerAppearance: nil, ownerFaceTextures: nil, peekMaterial: peekMaterial
            ) { texId in
                considerTexture(texId, targetDim: targetDim, score: score, isAvatar: false, inOuterZone: true)
            }
        }

        let sorted = bestByTexture.values.sorted { $0.priorityScore < $1.priorityScore }.prefix(maxRequests)
        return (outerZoneObjects, Array(sorted))
    }

    private func collectObjectTextures(
        obj: PreloadSceneObject,
        ownerAppearance: AvatarAppearanceSnapshot?,
        ownerFaceTextures: [Int: UUID]?,
        peekMaterial: (UUID) -> [TextureSlot: UUID]?,
        emit: (UUID) -> Void
    ) {
        if let defaultId = obj.defaultTextureId, hasTexture(defaultId) {
            resolveAndEmit(defaultId, ownerAppearance: ownerAppearance, ownerFaceTextures: ownerFaceTextures, emit: emit)
        }
        for (_, faceId) in obj.explicitFaceTextures where hasTexture(faceId) {
            resolveAndEmit(faceId, ownerAppearance: ownerAppearance, ownerFaceTextures: ownerFaceTextures, emit: emit)
        }
        for matId in obj.materialIds {
            guard !AvatarTextureSlots.isSentinelMaterialId(matId), let mat = peekMaterial(matId) else { continue }
            // Prioritize baseColor first, then secondary PBR channels.
            if let base = mat[.baseColor] {
                resolveAndEmit(base, ownerAppearance: ownerAppearance, ownerFaceTextures: ownerFaceTextures, emit: emit)
            }
            for (slot, texId) in mat where slot != .baseColor {
                resolveAndEmit(texId, ownerAppearance: ownerAppearance, ownerFaceTextures: ownerFaceTextures, emit: emit)
            }
        }
    }

    private func resolveAndEmit(
        _ rawId: UUID,
        ownerAppearance: AvatarAppearanceSnapshot?,
        ownerFaceTextures: [Int: UUID]?,
        emit: (UUID) -> Void
    ) {
        if ownerAppearance != nil || ownerFaceTextures != nil {
            let resolved = AvatarAppearanceResolver.resolveTexture(
                rawId, appearance: ownerAppearance, avatarFaceTextures: ownerFaceTextures
            )
            if !resolved.isInvisible, let texId = resolved.textureId {
                emit(texId)
            }
        } else {
            emit(rawId)
        }
    }

    private func hasTexture(_ id: UUID) -> Bool {
        id != AvatarTextureSlots.nullId && id != AvatarTextureSlots.blankId
    }

    /// Select the target low-resolution mipmap max dimension (32, 64, or 128 px)
    /// for an object entering the immediate predictive frustum.
    static func selectTargetMipDimension(
        distanceMeters: Float,
        radiusMeters: Float,
        isAvatar: Bool,
        batterySaver: Bool = false
    ) -> Int {
        let raw: Int
        if isAvatar {
            raw = distanceMeters <= 28 ? avatarPreloadMipDim : defaultPreloadMipDim
        } else if distanceMeters <= 24 || (radiusMeters / max(distanceMeters, 1)) >= 0.14 {
            raw = defaultPreloadMipDim
        } else {
            raw = minPreloadMipDim
        }
        if batterySaver {
            return min(raw, isAvatar ? defaultPreloadMipDim : minPreloadMipDim)
        }
        return raw
    }

    private static func boundingRadius(_ o: PreloadSceneObject) -> Float {
        let sx = abs(o.scale.x), sy = abs(o.scale.y), sz = abs(o.scale.z)
        return max(1.0, 0.5 * sqrt(sx * sx + sy * sy + sz * sz))
    }
}

// MARK: - Small helpers

extension Float {
    fileprivate func clamped(to range: ClosedRange<Float>) -> Float {
        min(range.upperBound, max(range.lowerBound, self))
    }
}
