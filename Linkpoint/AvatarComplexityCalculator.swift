// AvatarComplexityCalculator.swift — Second Life-aligned weighted Avatar Rendering Cost
// (ARC) evaluator and per-attachment breakdown models (parity with Android AvatarComplexity.kt).

import Foundation
import simd

/// Per-attachment Avatar Rendering Cost (ARC) breakdown entry, grouped by linkset root.
struct AttachmentComplexity: Equatable, Hashable, Sendable, Identifiable {
    let localId: Int64
    let fullId: UUID?
    let attachItemId: UUID?
    let displayName: String?
    let attachmentPoint: Int
    let score: Int
    let triangleEstimate: Int
    let isMesh: Bool

    var id: Int64 { localId }

    init(
        localId: Int64,
        fullId: UUID? = nil,
        attachItemId: UUID? = nil,
        displayName: String? = nil,
        attachmentPoint: Int = 0,
        score: Int,
        triangleEstimate: Int,
        isMesh: Bool
    ) {
        self.localId = localId
        self.fullId = fullId
        self.attachItemId = attachItemId
        self.displayName = displayName
        self.attachmentPoint = attachmentPoint
        self.score = score
        self.triangleEstimate = triangleEstimate
        self.isMesh = isMesh
    }
}

/// Evaluated complexity report for one avatar in the region.
struct AvatarComplexityReport: Equatable, Sendable {
    let avatarId: UUID
    let localId: Int64
    let score: Int
    let attachmentCount: Int
    let triangleEstimate: Int
    let isJellyDoll: Bool
    let attachments: [AttachmentComplexity]
    let isCrasherSpike: Bool

    init(
        avatarId: UUID,
        localId: Int64,
        score: Int,
        attachmentCount: Int,
        triangleEstimate: Int,
        isJellyDoll: Bool,
        attachments: [AttachmentComplexity] = [],
        isCrasherSpike: Bool = false
    ) {
        self.avatarId = avatarId
        self.localId = localId
        self.score = score
        self.attachmentCount = attachmentCount
        self.triangleEstimate = triangleEstimate
        self.isJellyDoll = isJellyDoll
        self.attachments = attachments
        self.isCrasherSpike = isCrasherSpike
    }
}

/// Second Life-aligned Avatar Rendering Cost (ARC) calculator and JellyDoll threshold evaluator.
/// Mirrors `app.linkpoint.core.scene.AvatarComplexity` (Android PR #1897).
enum AvatarComplexityCalculator {
    static let defaultMaxComplexity: Int = 120_000
    static let minComplexityLimit: Int = 15_000
    static let maxComplexityLimit: Int = 350_000
    static let defaultCrasherComplexityThreshold: Int = 350_000
    static let baseSystemAvatarCost: Int = 1_500
    static let baseSystemAvatarTriangles: Int = 2_400

    private static let maxParentHops: Int = 16

    private final class AttachmentAccumulator {
        let root: WorldRenderPrim
        var score: Int = 0
        var triangles: Int = 0
        var isMesh: Bool = false

        init(root: WorldRenderPrim) {
            self.root = root
        }
    }

    /// Estimate weighted ARC score for an avatar from its non-HUD body attachments and known
    /// decoded triangle counts, retaining per-attachment costs grouped by linkset root and
    /// sorted descending by `(score, triangleEstimate)` then ascending by `localId`.
    static func evaluate(
        avatar: WorldRenderPrim,
        bodyAttachments: [WorldRenderPrim],
        triangleLookup: (WorldRenderPrim) -> Int = { defaultTriangleEstimate(for: $0) },
        maxComplexity: Int = defaultMaxComplexity,
        isSelf: Bool = false,
        nameLookup: ((WorldRenderPrim) -> String?)? = nil,
        crasherComplexityThreshold: Int = defaultCrasherComplexityThreshold,
        forceJellyDoll: Bool = false,
        isFriend: Bool = false,
        alwaysShowFriends: Bool = false
    ) -> AvatarComplexityReport {
        var score = baseSystemAvatarCost
        var totalTris = baseSystemAvatarTriangles

        var byLocalId: [Int64: WorldRenderPrim]?
        if bodyAttachments.count > 1 {
            var map: [Int64: WorldRenderPrim] = [:]
            map.reserveCapacity(bodyAttachments.count)
            for att in bodyAttachments {
                map[att.localId] = att
            }
            byLocalId = map
        }

        var accumulators: [Int64: AttachmentAccumulator] = [:]
        var accumulatorOrder: [Int64] = []
        var evaluatedAttachmentCount = 0

        for att in bodyAttachments {
            if att.isAvatar || isHudAttachmentPoint(att.attachmentPoint) {
                continue
            }
            let root = resolveAttachmentRoot(att, avatarLocalId: avatar.localId, byLocalId: byLocalId)
            if isHudAttachmentPoint(root.attachmentPoint) {
                continue
            }

            evaluatedAttachmentCount += 1
            let tris = max(triangleLookup(att), 12)
            totalTris += tris

            let isMesh = att.sculptKind == .mesh
            var partCost = isMesh
                ? Int(Float(tris) * 2.5) + 150
                : Int(Float(tris) * 1.4) + 80

            if att.flexibleParams != nil {
                partCost += 500
            }
            if att.hasParticles {
                partCost += 400
            }
            if att.isLight {
                partCost += 350
            }

            let hasAlpha = att.color.w < 0.99
                || att.faceAppearances.values.contains { $0.color.w < 0.99 }
            if hasAlpha {
                partCost = Int(Float(partCost) * 1.25)
            }

            let hasGlow = att.faceAppearances.values.contains { $0.glow > 0 }
            if hasGlow {
                partCost += 120
            }

            score += partCost

            let acc: AttachmentAccumulator
            if let existing = accumulators[root.localId] {
                acc = existing
            } else {
                let created = AttachmentAccumulator(root: root)
                accumulators[root.localId] = created
                accumulatorOrder.append(root.localId)
                acc = created
            }
            acc.score += partCost
            acc.triangles += tris
            if isMesh {
                acc.isMesh = true
            }
        }

        var attachmentEntries: [AttachmentComplexity] = []
        attachmentEntries.reserveCapacity(accumulatorOrder.count)
        for rootId in accumulatorOrder {
            guard let acc = accumulators[rootId] else { continue }
            let root = acc.root
            let rawName = nameLookup?(root) ?? root.name
            let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            attachmentEntries.append(AttachmentComplexity(
                localId: root.localId,
                fullId: root.fullId,
                attachItemId: root.attachItemId,
                displayName: trimmedName.isEmpty ? nil : trimmedName,
                attachmentPoint: root.attachmentPoint,
                score: acc.score,
                triangleEstimate: acc.triangles,
                isMesh: acc.isMesh
            ))
        }

        attachmentEntries.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.triangleEstimate != rhs.triangleEstimate {
                return lhs.triangleEstimate > rhs.triangleEstimate
            }
            return lhs.localId < rhs.localId
        }

        let crasherSpike = !isSelf
            && crasherComplexityThreshold > 0
            && score >= crasherComplexityThreshold

        let isJellyDoll: Bool
        if isSelf {
            isJellyDoll = false
        } else if forceJellyDoll || crasherSpike {
            isJellyDoll = true
        } else if alwaysShowFriends && isFriend {
            // Android e6374d72: friends render in full
            // detail above the ceiling when the pref is
            // on; safety (force/crasher) above and the
            // explicit per-avatar override in
            // AvatarRenderExceptionPolicy still win.
            isJellyDoll = false
        } else if maxComplexity <= 0 {
            isJellyDoll = false
        } else {
            isJellyDoll = score > maxComplexity
        }

        return AvatarComplexityReport(
            avatarId: avatar.fullId ?? fallbackAvatarUUID(localId: avatar.localId),
            localId: avatar.localId,
            score: score,
            attachmentCount: evaluatedAttachmentCount,
            triangleEstimate: totalTris,
            isJellyDoll: isJellyDoll,
            attachments: attachmentEntries,
            isCrasherSpike: crasherSpike
        )
    }

    /// Group non-HUD body attachments by their owning avatar `localId`, walking up to
    /// 16 `parentId` hops so child prims of linked attachments are attributed to their owner.
    static func bodyAttachmentsByOwner(in prims: [WorldRenderPrim]) -> [Int64: [WorldRenderPrim]] {
        guard !prims.isEmpty else { return [:] }
        var primsByLocalId: [Int64: WorldRenderPrim] = [:]
        primsByLocalId.reserveCapacity(prims.count)
        var avatarIds: Set<Int64> = []
        for prim in prims {
            primsByLocalId[prim.localId] = prim
            if prim.isAvatar {
                avatarIds.insert(prim.localId)
            }
        }
        guard !avatarIds.isEmpty else { return [:] }

        var grouped: [Int64: [WorldRenderPrim]] = [:]
        for prim in prims where !prim.isAvatar {
            if isHudAttachmentPoint(prim.attachmentPoint) {
                continue
            }
            guard let ownerId = resolveOwningAvatarLocalId(
                for: prim,
                avatarIds: avatarIds,
                primsByLocalId: primsByLocalId
            ) else {
                continue
            }
            grouped[ownerId, default: []].append(prim)
        }
        return grouped
    }

    /// Evaluate the self avatar's ARC report from a scene prim array and optional decoded mesh supply.
    static func evaluateSelf(
        in prims: [WorldRenderPrim],
        selfAvatarLocalId: Int64?,
        meshSupply: WaterPrimMeshSupply?,
        maxComplexity: Int = defaultMaxComplexity,
        nameLookup: ((WorldRenderPrim) -> String?)? = nil
    ) -> AvatarComplexityReport? {
        guard let selfAvatar = prims.first(where: { prim in
            prim.isAvatar && (prim.isSelfAvatar || (selfAvatarLocalId != nil && prim.localId == selfAvatarLocalId))
        }) else {
            return nil
        }

        let grouped = bodyAttachmentsByOwner(in: prims)
        let bodyAttachments = grouped[selfAvatar.localId] ?? []
        return evaluate(
            avatar: selfAvatar,
            bodyAttachments: bodyAttachments,
            triangleLookup: { prim in
                if let assetId = prim.sculptAssetId, let mesh = meshSupply?.peek(assetId: assetId) {
                    return meshTriangleCount(mesh)
                }
                return defaultTriangleEstimate(for: prim)
            },
            maxComplexity: maxComplexity,
            isSelf: true,
            nameLookup: nameLookup
        )
    }

    /// Fallback triangle estimate when a prim's mesh asset is not yet decoded in `meshSupply`.
    static func defaultTriangleEstimate(for prim: WorldRenderPrim) -> Int {
        switch prim.sculptKind {
        case .mesh:
            return 1_800
        case .other:
            return 2_048
        case .none:
            return 108
        }
    }

    /// Count triangles across all faces of a decoded `PrimMesh`.
    static func meshTriangleCount(_ mesh: PrimMesh) -> Int {
        mesh.faces.reduce(0) { acc, face in
            let count = face.indices.isEmpty ? face.vertexCount : face.indices.count
            return acc + max(count / 3, 1)
        }
    }

    /// Whether an attachment's ARC score should be highlighted as heavy in Outfits and Avatar Health.
    static func isHeavyAttachment(score: Int, maxAvatarComplexity: Int) -> Bool {
        let threshold: Int = maxAvatarComplexity > 0
            ? max(maxAvatarComplexity / 4, minComplexityLimit)
            : 30_000
        return score >= threshold
    }

    private static func resolveAttachmentRoot(
        _ prim: WorldRenderPrim,
        avatarLocalId: Int64,
        byLocalId: [Int64: WorldRenderPrim]?
    ) -> WorldRenderPrim {
        guard let byLocalId, prim.parentId != avatarLocalId, prim.parentId != 0 else {
            return prim
        }
        var current = prim
        var hops = 0
        while hops < maxParentHops, current.parentId != avatarLocalId, current.parentId != 0 {
            guard let parent = byLocalId[current.parentId] else { break }
            current = parent
            hops += 1
        }
        return current
    }

    private static func resolveOwningAvatarLocalId(
        for prim: WorldRenderPrim,
        avatarIds: Set<Int64>,
        primsByLocalId: [Int64: WorldRenderPrim]
    ) -> Int64? {
        var currentParentId = prim.parentId
        var hops = 0
        while hops < maxParentHops, currentParentId > 0 {
            if avatarIds.contains(currentParentId) {
                return currentParentId
            }
            guard let parent = primsByLocalId[currentParentId] else {
                return nil
            }
            if isHudAttachmentPoint(parent.attachmentPoint) {
                return nil
            }
            currentParentId = parent.parentId
            hops += 1
        }
        return nil
    }

    private static func fallbackAvatarUUID(localId: Int64) -> UUID {
        let bits = UInt64(bitPattern: localId)
        let bytes: uuid_t = (
            0, 0, 0, 0, 0, 0, 0, 0,
            UInt8((bits >> 56) & 0xFF),
            UInt8((bits >> 48) & 0xFF),
            UInt8((bits >> 40) & 0xFF),
            UInt8((bits >> 32) & 0xFF),
            UInt8((bits >> 24) & 0xFF),
            UInt8((bits >> 16) & 0xFF),
            UInt8((bits >> 8) & 0xFF),
            UInt8(bits & 0xFF)
        )
        return UUID(uuid: bytes)
    }
}

// Mirror cycle 998 (iOS), landed session 1869, for
// Linkpoint/AvatarComplexityCalculator.swift — Android
// 5763cf99..95b6e7de telemetry ARC summary
// (SceneDiagnostics.kt AvatarComplexitySummary.fromReports,
// AvatarComplexity.isHeavy). Audit @30323f76: iOS has
// AvatarComplexityReport + calculator constants but no
// summary aggregate, no report-level isHeavy, no
// top-heaviest ordering. Append-only; no pbxproj change.
// iOS parameters: pure value types for the single-window
// diagnostics sheet; no touch/safe-area/lifecycle surface
// invented here — the sheet caller owns presentation.
// UNVERIFIED-ON-APPLE (no Xcode on this VM).

/// Immutable summary entry for one heavy avatar in
/// `AvatarComplexitySummary`.
struct AvatarComplexityEntry: Equatable, Sendable {
    let avatarId: UUID
    let score: Int
    let attachmentCount: Int
    let triangleEstimate: Int
    let isJellyDoll: Bool
    let isOverLimit: Bool
    let isCrasherSpike: Bool
    let isSelf: Bool

    init(
        avatarId: UUID,
        score: Int,
        attachmentCount: Int,
        triangleEstimate: Int,
        isJellyDoll: Bool,
        isOverLimit: Bool,
        isCrasherSpike: Bool = false,
        isSelf: Bool = false
    ) {
        self.avatarId = avatarId
        self.score = score
        self.attachmentCount = attachmentCount
        self.triangleEstimate = triangleEstimate
        self.isJellyDoll = isJellyDoll
        self.isOverLimit = isOverLimit
        self.isCrasherSpike = isCrasherSpike
        self.isSelf = isSelf
    }
}

/// Immutable snapshot of nearby and self Avatar Rendering
/// Cost (ARC) telemetry, including capped/JellyDoll counts
/// and a bounded list of the heaviest avatars.
struct AvatarComplexitySummary: Equatable, Sendable {
    static let defaultTopHeaviestLimit: Int = 5

    let nearbyAvatarCount: Int
    let totalNearbyArc: Int64
    let selfArc: Int?
    let jellyDollCount: Int
    let overLimitCount: Int
    let maxComplexityLimit: Int
    let topHeaviestAvatars: [AvatarComplexityEntry]

    var hasAnyData: Bool {
        nearbyAvatarCount > 0 || selfArc != nil
            || !topHeaviestAvatars.isEmpty
    }

    init(
        nearbyAvatarCount: Int = 0,
        totalNearbyArc: Int64 = 0,
        selfArc: Int? = nil,
        jellyDollCount: Int = 0,
        overLimitCount: Int = 0,
        maxComplexityLimit: Int =
            AvatarComplexityCalculator.defaultMaxComplexity,
        topHeaviestAvatars: [AvatarComplexityEntry] = []
    ) {
        self.nearbyAvatarCount = nearbyAvatarCount
        self.totalNearbyArc = totalNearbyArc
        self.selfArc = selfArc
        self.jellyDollCount = jellyDollCount
        self.overLimitCount = overLimitCount
        self.maxComplexityLimit = maxComplexityLimit
        self.topHeaviestAvatars = topHeaviestAvatars
    }

    /// Builds a summary from evaluated nearby reports and an
    /// optional self report. Returns nil when neither exists.
    /// Ordering and clamps mirror Android verbatim: total
    /// sums non-negative scores only, top-heaviest sorts by
    /// score descending then avatarId string ascending,
    /// a non-positive top limit yields an empty list.
    static func fromReports(
        nearbyReports: [UUID: AvatarComplexityReport],
        selfReport: AvatarComplexityReport?,
        maxComplexityLimit: Int =
            AvatarComplexityCalculator.defaultMaxComplexity,
        topLimit: Int = defaultTopHeaviestLimit
    ) -> AvatarComplexitySummary? {
        if nearbyReports.isEmpty && selfReport == nil {
            return nil
        }
        var totalNearbyArc: Int64 = 0
        var jellyDollCount = 0
        var overLimitCount = 0
        for report in nearbyReports.values {
            totalNearbyArc += Int64(max(report.score, 0))
            if report.isJellyDoll { jellyDollCount += 1 }
            if AvatarComplexityCalculator.isHeavy(
                report: report,
                maxComplexity: maxComplexityLimit
            ) {
                overLimitCount += 1
            }
        }
        let safeLimit = max(topLimit, 0)
        let topHeaviest: [AvatarComplexityEntry]
        if safeLimit == 0 || nearbyReports.isEmpty {
            topHeaviest = []
        } else {
            topHeaviest = nearbyReports.values
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score {
                        return lhs.score > rhs.score
                    }
                    return lhs.avatarId.uuidString
                        < rhs.avatarId.uuidString
                }
                .prefix(safeLimit)
                .map { report in
                    AvatarComplexityEntry(
                        avatarId: report.avatarId,
                        score: report.score,
                        attachmentCount: report.attachmentCount,
                        triangleEstimate: report.triangleEstimate,
                        isJellyDoll: report.isJellyDoll,
                        isOverLimit:
                            AvatarComplexityCalculator.isHeavy(
                                report: report,
                                maxComplexity: maxComplexityLimit
                            ),
                        isCrasherSpike: report.isCrasherSpike,
                        isSelf: selfReport != nil
                            && report.avatarId
                                == selfReport?.avatarId
                    )
                }
        }
        return AvatarComplexitySummary(
            nearbyAvatarCount: nearbyReports.count,
            totalNearbyArc: totalNearbyArc,
            selfArc: selfReport?.score,
            jellyDollCount: jellyDollCount,
            overLimitCount: overLimitCount,
            maxComplexityLimit: maxComplexityLimit,
            topHeaviestAvatars: topHeaviest
        )
    }
}

extension AvatarComplexityCalculator {
    /// True when the report exceeds `maxComplexity` (when
    /// positive) or triggers a crasher spike, matching
    /// Android `AvatarComplexity.isHeavy` / Nearby Radar
    /// HEAVY criteria. Distinct from `isHeavyAttachment`.
    static func isHeavy(
        report: AvatarComplexityReport,
        maxComplexity: Int = defaultMaxComplexity
    ) -> Bool {
        report.isCrasherSpike
            || (maxComplexity > 0 && report.score > maxComplexity)
    }
}
