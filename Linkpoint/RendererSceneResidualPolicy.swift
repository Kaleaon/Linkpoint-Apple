// RendererSceneResidualPolicy.swift — STAGED mirror cycle 448 (iOS leg).
// Android 5959400e1f409846bf418f3b11eb1c38b9743f84 sub-chunk D
// RESIDUAL only: Models.kt WornWearable + TeleportHistoryState
// .recentLocations (TeleportHistoryEntry/Filter + inventory-link
// resolution credited to cycle 447, NOT duplicated), Hud.kt,
// LlMesh.kt, SceneStore.kt, WorldPicker.kt, WorldRenderer.kt +
// GlesWorldRenderer.kt twins mirrored ONCE, HudRenderer.kt, and
// GlesShaderLibrary.kt skinning. A=445, B=446, C=447 credited;
// E (tests) is NOT mirrored here.
//
// iOS translation, never a copy of Android/macOS shell code: touch
// tap-ray picking (no hover/mouse), single-window, safe-area insets
// applied by the caller before NDC conversion, strict lifecycle
// (pick work is generation-guarded and dropped on scenePhase
// backgrounding / teardown), Filament on Metal (the GLES shader
// change becomes a Metal skinning contract — there is no GLES or
// Vulkan path on iOS). iOS has no wired HUD-mesh pick, rigged-mesh
// pick, or CPU skinning surface today — this policy is honestly
// UNWIRED. Apple proof pending (no Xcode), UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - Shared value type (Float, matching Android Vec3 precision)

public struct Vec3D448: Equatable {
    public var x: Float
    public var y: Float
    public var z: Float
    public init(_ x: Float, _ y: Float, _ z: Float) {
        self.x = x; self.y = y; self.z = z
    }

    public static func + (a: Vec3D448, b: Vec3D448) -> Vec3D448 {
        Vec3D448(a.x + b.x, a.y + b.y, a.z + b.z)
    }

    public static func * (a: Vec3D448, s: Float) -> Vec3D448 {
        Vec3D448(a.x * s, a.y * s, a.z * s)
    }
}

// MARK: - Models.kt residual ONLY (WornWearable, recentLocations)

/// One classic or BoM wearable currently reported/worn by the
/// simulator. `wearableTypeCode` is WearableType.code at wiring
/// (the existing iOS WearableType is referenced, not duplicated).
public struct WornWearableD448: Equatable {
    public let itemId: UUID
    public let assetId: UUID
    public let wearableTypeCode: Int
    public init(itemId: UUID, assetId: UUID, wearableTypeCode: Int) {
        self.itemId = itemId
        self.assetId = assetId
        self.wearableTypeCode = wearableTypeCode
    }
}

public enum ModelsResidualD448 {
    /// TeleportHistoryState gains `recentLocations` beside the
    /// existing back/forward stacks; default empty. Entry type,
    /// dedup (MAX 32, 2 m) and filtering are cycle 447's contract.
    public static let recentLocationsDefaultIsEmpty = true
    public static func canGoBack(backStackCount: Int) -> Bool { backStackCount > 0 }
    public static func canGoForward(forwardStackCount: Int) -> Bool { forwardStackCount > 0 }
    /// Recent locations never affect back/forward availability.
    public static func recentAffectsNavigation() -> Bool { false }
}

// MARK: - Hud.kt (scale clamp, mesh ray-triangle pick, depth)

public enum HudPickD448 {
    /// Signed scale clamp: |s| < 1e-4 becomes -1e-4 when s < 0,
    /// else +1e-4 (zero and tiny positives become +1e-4).
    public static func clampedScaleComponent(_ s: Float) -> Float {
        if abs(s) < 1e-4 {
            return s < 0 ? -1e-4 : 1e-4
        }
        return s
    }

    public static func clampedScale(_ scale: Vec3D448) -> Vec3D448 {
        Vec3D448(clampedScaleComponent(scale.x),
                 clampedScaleComponent(scale.y),
                 clampedScaleComponent(scale.z))
    }

    /// Local-space ray: origin/direction divided by clamped scale.
    public static func localRay(origin lo: Vec3D448, direction ld: Vec3D448,
                                scale: Vec3D448) -> (origin: Vec3D448, direction: Vec3D448) {
        let s = clampedScale(scale)
        return (Vec3D448(lo.x / s.x, lo.y / s.y, lo.z / s.z),
                Vec3D448(ld.x / s.x, ld.y / s.y, ld.z / s.z))
    }

    /// Index guard: a,b,c = i*3 must satisfy >= 0 and +2 < count.
    public static func positionIndicesValid(_ i0: Int, _ i1: Int, _ i2: Int,
                                            positionCount: Int) -> Bool {
        let a = i0 * 3, b = i1 * 3, c = i2 * 3
        return a >= 0 && b >= 0 && c >= 0
            && a + 2 < positionCount && b + 2 < positionCount && c + 2 < positionCount
    }

    public static func uvIndicesValid(_ i0: Int, _ i1: Int, _ i2: Int,
                                      uvCount: Int) -> Bool {
        let u0 = i0 * 2, u1 = i1 * 2, u2 = i2 * 2
        return u0 >= 0 && u1 >= 0 && u2 >= 0
            && u0 + 1 < uvCount && u1 + 1 < uvCount && u2 + 1 < uvCount
    }

    /// Barycentric UV: w0 = 1-bu-bv; when UV indices are out of
    /// range, fall back to (bu, bv) each coerced into 0...1.
    public static func barycentricUv(bu: Float, bv: Float,
                                     uv0: (Float, Float), uv1: (Float, Float),
                                     uv2: (Float, Float), uvsValid: Bool) -> (u: Float, v: Float) {
        if !uvsValid {
            return (min(max(bu, 0), 1), min(max(bv, 0), 1))
        }
        let w0 = 1 - bu - bv
        return (w0 * uv0.0 + bu * uv1.0 + bv * uv2.0,
                w0 * uv0.1 + bu * uv1.1 + bv * uv2.1)
    }

    /// Depth along the HUD ray, which runs along +x in HUD space.
    public static func depth(hudPos: Vec3D448, origin: Vec3D448) -> Float {
        hudPos.x - origin.x
    }

    /// Nearest hit wins: replace best only when depth < bestDepth.
    public static func isBetter(depth: Float, bestDepth: Float?) -> Bool {
        guard let bestDepth else { return true }
        return depth < bestDepth
    }

    /// HUD position rebuild uses the CLAMPED scale, not raw scale:
    /// placement.position + rotation * (local * clampedScale).
    /// Rotation is applied by the caller (existing iOS quat type);
    /// this returns the pre-rotation scaled local point.
    public static func scaledLocal(_ local: Vec3D448, scale: Vec3D448) -> Vec3D448 {
        let s = clampedScale(scale)
        return Vec3D448(local.x * s.x, local.y * s.y, local.z * s.z)
    }
}

// MARK: - LlMesh.kt (alt bind matrix, u16 triangles, u16 normals)

public enum LlMeshD448 {
    /// inverse_bind_matrix is strict (any invalid entry or a count
    /// != names.count rejects the skin); alt_inverse_bind_matrix
    /// drops invalid entries first (mapNotNull) and is kept only
    /// when the surviving count == names.count, else nil.
    public static func altInverseBindAccepted(validAltCount: Int, nameCount: Int) -> Bool {
        validAltCount == nameCount
    }

    public static func inverseBindAccepted(inverseCount: Int, nameCount: Int,
                                           allValid: Bool) -> Bool {
        allValid && inverseCount == nameCount
    }

    /// A face with zero vertices (posBytes/6 == 0) is skipped.
    public static func faceSkipped(vertexCount: Int) -> Bool { vertexCount <= 0 }
    /// u16 position decode: min + u16/65535 * (max - min).
    public static func decodePosition(u16: Int, min lo: Float, max hi: Float) -> Float {
        lo + Float(u16) / 65535 * (hi - lo)
    }

    /// Whole-triangle u16 validation: a triangle survives only
    /// when ALL three indices are < n; trailing partial triples
    /// are dropped (never filter-then-rechunk, which would splice
    /// indices across triangle boundaries).
    public static func validTriangles(indices: [Int], vertexCount n: Int) -> [Int] {
        var out: [Int] = []
        var t = 0
        while t + 2 < indices.count {
            let i0 = indices[t], i1 = indices[t + 1], i2 = indices[t + 2]
            if i0 < n && i1 < n && i2 < n {
                out.append(i0); out.append(i1); out.append(i2)
            }
            t += 3
        }
        return out
    }

    /// u16 normal decode: u16/65535*2-1 per component, then
    /// normalize when length > 1e-6, else (0, 0, 1). Encoded
    /// normals are used only when byte count >= n*6; otherwise
    /// normals are computed from positions/indices at wiring.
    public static func decodeNormal(u16x: Int, u16y: Int, u16z: Int) -> Vec3D448 {
        let nx = Float(u16x) / 65535 * 2 - 1
        let ny = Float(u16y) / 65535 * 2 - 1
        let nz = Float(u16z) / 65535 * 2 - 1
        let len = (nx * nx + ny * ny + nz * nz).squareRoot()
        if len > 1e-6 {
            return Vec3D448(nx / len, ny / len, nz / len)
        }
        return Vec3D448(0, 0, 1)
    }

    public static func encodedNormalsUsable(byteCount: Int, vertexCount n: Int) -> Bool {
        byteCount >= n * 6
    }
}

// MARK: - SceneStore.kt (visited-set traversal)

public enum SceneStoreD448 {
    /// collectLinksetSubtree: visited set seeded with the root
    /// (a repeat root collects nothing), BFS by frontier, each
    /// child id visited at most once — cycles/shared children
    /// cannot loop or duplicate. Depth cap is the existing
    /// linkset cap at wiring (unchanged by this commit).
    public static func collectSubtree(rootId: Int64,
                                      childrenByParent: [Int64: [Int64]],
                                      existing: Set<Int64>) -> [Int64] {
        var visited = Set<Int64>()
        if !visited.insert(rootId).inserted { return [] }
        var out: [Int64] = [rootId]
        var frontier: [Int64] = [rootId]
        while !frontier.isEmpty {
            var next: [Int64] = []
            for pid in frontier {
                for cid in childrenByParent[pid] ?? [] {
                    if !visited.insert(cid).inserted { continue }
                    if !existing.contains(cid) { continue }
                    out.append(cid)
                    next.append(cid)
                }
            }
            frontier = next
        }
        return out
    }

    /// Orphan cleanup on removal: walk ALL descendant levels of
    /// the removed object's children (not just direct children),
    /// visited-guarded, while frontier non-empty and
    /// depth++ <= 8 (Android post-increment: up to 9 levels).
    /// Each visited id leaves the spatial index + animesh set.
    /// No initial children -> nothing to clean.
    public static func orphanRemovalOrder(initialChildren: [Int64],
                                          childrenByParent: [Int64: [Int64]]) -> [Int64] {
        if initialChildren.isEmpty { return [] }
        var visited = Set<Int64>()
        var order: [Int64] = []
        var frontier = initialChildren
        var depth = 0
        while !frontier.isEmpty {
            // depth++ <= 8, evaluated exactly as Android.
            let withinCap = depth <= 8
            depth += 1
            if !withinCap { break }
            var next: [Int64] = []
            for cid in frontier {
                if !visited.insert(cid).inserted { continue }
                order.append(cid)
                if let kids = childrenByParent[cid] { next.append(contentsOf: kids) }
            }
            frontier = next
        }
        return order
    }
}

// MARK: - WorldPicker.kt (rigged envelope, pad, triScale)

public enum WorldPickerD448 {
    public static let avatarHalfX: Float = 0.32
    public static let avatarHalfY: Float = 0.38
    public static let riggedHalfExtents = Vec3D448(1.5, 1.5, 1.8)
    public static let minHalfExtent: Float = 0.025
    public static let shearPad: Float = 0.65
    public static let plainPad: Float = 0.5
    public static let padThreshold: Float = 1e-4

    /// transformProvider wins; else scene worldTransform; a nil
    /// provider result skips the candidate (continue).
    public static func transformSource(hasProvider: Bool, providerReturnedNil: Bool) -> String {
        if hasProvider { return providerReturnedNil ? "skip" : "provider" }
        return "scene"
    }

    /// isRigged = !isAvatar && isRiggedProvider == true.
    public static func isRigged(isAvatar: Bool, providerSaysRigged: Bool?) -> Bool {
        !isAvatar && providerSaysRigged == true
    }

    public static func pad(shearX: Float, shearY: Float, radiusOffset: Float) -> Float {
        if abs(shearX) > padThreshold || abs(shearY) > padThreshold
            || abs(radiusOffset) > padThreshold {
            return shearPad
        }
        return plainPad
    }

    /// Avatar: h = scale.z clamped 0.6...4.0, half (0.32, 0.38,
    /// h*0.5). Rigged: fixed posed envelope (1.5, 1.5, 1.8).
    /// Else |scale| * pad, each at least 0.025.
    public static func halfExtents(isAvatar: Bool, isRigged: Bool, scale: Vec3D448,
                                   shearX: Float, shearY: Float,
                                   radiusOffset: Float) -> Vec3D448 {
        if isAvatar {
            let h = min(max(scale.z, 0.6), 4.0)
            return Vec3D448(avatarHalfX, avatarHalfY, h * 0.5)
        }
        if isRigged { return riggedHalfExtents }
        let p = pad(shearX: shearX, shearY: shearY, radiusOffset: radiusOffset)
        return Vec3D448(max(abs(scale.x) * p, minHalfExtent),
                        max(abs(scale.y) * p, minHalfExtent),
                        max(abs(scale.z) * p, minHalfExtent))
    }

    /// Skinned faces are already in avatar space: triangle scale
    /// is (1,1,1) for rigged, object scale otherwise. Note this
    /// re-asks the provider (no !isAvatar guard here in Android).
    public static func triScale(providerSaysRigged: Bool?, scale: Vec3D448) -> Vec3D448 {
        providerSaysRigged == true ? Vec3D448(1, 1, 1) : scale
    }
}

// MARK: - WorldRenderer/GlesWorldRenderer twins, mirrored ONCE

// (Filament/Metal is the iOS renderer; there is no GLES twin.)

public enum RendererPickD448 {
    /// isRiggedMeshObject: not avatar, pcode PRIM, sculpt MESH,
    /// body attachment (non-HUD root) or animesh, decoded mesh
    /// present with skin != nil and some face isRigged.
    public static func isRiggedMeshObject(isAvatar: Bool, isPrim: Bool, isMeshSculpt: Bool,
                                          isBodyAttach: Bool, isAnimesh: Bool,
                                          decodedPresent: Bool, hasSkin: Bool,
                                          anyFaceRigged: Bool) -> Bool {
        if isAvatar || !isPrim { return false }
        if !isMeshSculpt { return false }
        if !isBodyAttach && !isAnimesh { return false }
        if !decodedPresent { return false }
        return hasSkin && anyFaceRigged
    }

    /// pickTransformForObject decision tree. HUD attachment ->
    /// nil (never world-picked); rigged -> owner avatar transform
    /// verbatim; rigid attachment -> bone-anchored composition;
    /// no attachment root / no avatar owner -> scene transform.
    public static func pickTransformKind(hasAttachRoot: Bool, isHudAttach: Bool,
                                         ownerIsAvatar: Bool, isRigged: Bool,
                                         ownerTransformPresent: Bool) -> String {
        if !hasAttachRoot { return "scene" }
        if isHudAttach { return "nil" }
        if !ownerIsAvatar { return "scene" }
        if !ownerTransformPresent { return "nil" }
        if isRigged { return "ownerAvatar" }
        return "boneAnchored"
    }

    /// Rigid-attachment composition (rotations applied by caller
    /// with the existing iOS quat type):
    /// finalLocalPos = bonePos + boneRot.rotate(relPos)
    /// finalLocalRot = boneRot * relRot
    /// world = avPos + avRot.rotate(finalLocalPos), avRot*finalLocalRot.
    /// rel = root position/rotation when picking the root itself,
    /// else relativeTransform(obj, root); nil relative -> nil pick.
    public static func relSource(isAttachRootItself: Bool, relativePresent: Bool) -> String {
        if isAttachRootItself { return "root" }
        return relativePresent ? "relative" : "nil"
    }

    /// CPU skinning for pick faces: only when skin present, some
    /// face rigged, and (non-HUD attachment owner avatar or
    /// animesh). Pose height = owner scale.z, else animesh
    /// scale.z clamped 0.5...3. Palette = MeshSkinner.palette
    /// (skin, pose); every face skinFace'd. Otherwise raw faces.
    public static func skinPickHeight(hasSkin: Bool, anyFaceRigged: Bool,
                                      ownerHeight: Float?, isAnimesh: Bool,
                                      objectScaleZ: Float) -> Float? {
        if !hasSkin || !anyFaceRigged { return nil }
        if let ownerHeight { return ownerHeight }
        if isAnimesh { return min(max(objectScaleZ, 0.5), 3) }
        return nil
    }

    /// All three pick entry points (async tap pick, pickCenter,
    /// synchronous pick) pass transform+isRigged providers.
    /// iOS: tap pick only; generation guard drops stale results
    /// after backgrounding/teardown (Android destroyed/gen check).
    public static func pickResultAccepted(destroyed: Bool, generationMatches: Bool) -> Bool {
        !destroyed && generationMatches
    }

    /// Gles twin extra: gpuSkinningEnabled joins the render hash
    /// (h = h*31 + (enabled ? 1 : 0)) so toggling skinning
    /// rebuilds. On iOS this is the Metal skinning toggle.
    public static func hashWithSkinning(_ h: Int, gpuSkinningEnabled: Bool) -> Int {
        h * 31 + (gpuSkinningEnabled ? 1 : 0)
    }
}

public enum RendererFaceIndexD448 {
    /// Media texture id is indexed by f.faceIndex, NOT loop index
    /// i; out-of-range -> nil; NULL_ID -> nil.
    public static func mediaTextureId(mediaIds: [String], faceIndex: Int,
                                      nullId: String) -> String? {
        guard faceIndex >= 0, faceIndex < mediaIds.count else { return nil }
        let id = mediaIds[faceIndex]
        return id == nullId ? nil : id
    }

    /// Baked slot likewise by f.faceIndex; missing -> UPPER_BAKED.
    public static let upperBakedFallback = "UPPER_BAKED"
    public static func bakedSlot(faceToBakedSlot: [Int: String], faceIndex: Int) -> String {
        faceToBakedSlot[faceIndex] ?? upperBakedFallback
    }

    /// Render priority (non-HUD only; HUD priority untouched):
    /// transparent+particles when ANY applied face uses
    /// prim_blend, else opaque world — re-evaluated per face
    /// application, so losing the last blend face restores opaque.
    public static func priority(hud: Bool, appliedShaderPaths: [String]) -> String? {
        if hud { return nil }
        return appliedShaderPaths.contains("prim_blend")
            ? "PRIORITY_TRANSPARENT_AND_PARTICLES" : "PRIORITY_OPAQUE_WORLD"
    }
}

// MARK: - HudRenderer.kt (failed vs incomplete, appearances)

public enum HudRendererD448 {
    /// faces == nil: incomplete (retry next sync) UNLESS the
    /// sculpt asset has a recorded failure — mesh sculpts consult
    /// the mesh cache, other sculpts the sculpt cache; a failed
    /// asset is skipped without marking the HUD incomplete.
    /// No sculpt at all -> incomplete.
    public static func marksIncomplete(hasSculpt: Bool, isMeshSculpt: Bool,
                                       meshFailurePresent: Bool,
                                       sculptFailurePresent: Bool) -> Bool {
        if !hasSculpt { return true }
        let failed = isMeshSculpt ? meshFailurePresent : sculptFailurePresent
        return !failed
    }

    /// appearancesFor: empty faces -> empty; array size is
    /// max(0, maxFaceIndex)+1; negative/out-of-range faceIndex
    /// entries are skipped, never crash.
    public static func appearancesCount(faceIndices: [Int]) -> Int {
        if faceIndices.isEmpty { return 0 }
        return max(faceIndices.max() ?? 0, 0) + 1
    }

    public static func appearanceSlotValid(faceIndex: Int, count: Int) -> Bool {
        faceIndex >= 0 && faceIndex < count
    }

    /// HUD faces always request the closest (highest) mesh LOD:
    /// facesFor(obj, distance 0).
    public static let hudLodDistance: Float = 0
}

// MARK: - GlesShaderLibrary skinning -> Metal contract

// Android fixed both ES3 and ES2 vertex shaders identically; iOS
// has one Metal path, so the contract is stated once.

public enum MetalSkinningD448 {
    public static let weightSumEpsilon: Float = 1e-5
    /// Joint index: int(clamp(aJoints + 0.5, 0, MAX_BONES-1)).
    public static func jointIndex(_ aJoint: Float, maxBones: Int) -> Int {
        Int(min(max(aJoint + 0.5, 0), Float(maxBones - 1)))
    }

    /// wSum = sum of 4 weights; skinMat is the weighted bone sum
    /// DIVIDED by wSum when wSum > 1e-5, else identity mat4(1).
    /// (Previously unnormalized: partial weights shrank vertices
    /// toward the origin; zero weights collapsed them.)
    public static func usesIdentity(weights: [Float]) -> Bool {
        weights.reduce(0, +) <= weightSumEpsilon
    }

    public static func normalizedWeights(_ weights: [Float]) -> [Float]? {
        let wSum = weights.reduce(0, +)
        if wSum <= weightSumEpsilon { return nil }
        return weights.map { $0 / wSum }
    }

    /// 16-element column-major weighted bone sum / wSum, or
    /// identity when wSum <= 1e-5. Bones are caller-supplied
    /// palette matrices (Filament/Metal skinning at wiring).
    public static func skinMatrix(bones: [[Float]], weights: [Float]) -> [Float] {
        let identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        guard let w = normalizedWeights(weights), bones.count == w.count else {
            return identity
        }
        var out = [Float](repeating: 0, count: 16)
        for (bone, weight) in zip(bones, w) {
            for i in 0 ..< 16 { out[i] += bone[i] * weight }
        }
        return out
    }

    /// Metal shader form of the same contract (for the .mat /
    /// Metal library at wiring; not compiled here).
    public static let metalSnippet = """
    float wSum = weights.x + weights.y + weights.z + weights.w;
    float4x4 skinMat = wSum > 1e-5
        ? (bones[j0] * weights.x + bones[j1] * weights.y
           + bones[j2] * weights.z + bones[j3] * weights.w) / wSum
        : float4x4(1.0);
    """
}
