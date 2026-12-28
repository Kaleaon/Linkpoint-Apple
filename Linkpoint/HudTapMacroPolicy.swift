// HudTapMacroPolicy.swift — Pure-Swift durable cross-region HUD tap macro
// model, 3-tier child-prim resolver, JSON store, and runtime dispatch registry.
//
// Mirrors Android `HudTapMacro.kt` (PR #3269, `d6673f081f`):
// - Anchors macros to durable `attachItemId` or `fullId` (never transient `localId`)
//   so pinned macros survive teleports and region crossings.
// - Resolves child prims in 3 tiers: exact `childFullId`, case-insensitive `childName`
//   (tie-broken by nearest relative transform), and nearest linkset-relative transform
//   within 0.25 m.
// - Enforces RLVa `@showhud=n`, `@touchhud`, and `@touchall` guards before capture
//   and replay.

import Foundation
#if canImport(simd)
    import simd
#endif

// MARK: - Durable Value Types

/// Portable 3D float vector for JSON-encoded HUD macro geometry.
struct HudTapMacroVec3: Codable, Equatable, Hashable, Sendable {
    var x: Float
    var y: Float
    var z: Float

    static let zero = HudTapMacroVec3(x: 0, y: 0, z: 0)

    #if canImport(simd)
        init(_ simd: SIMD3<Float>) {
            self.x = simd.x
            self.y = simd.y
            self.z = simd.z
        }

        var simd3: SIMD3<Float> {
            SIMD3<Float>(x, y, z)
        }
    #endif

    init(x: Float, y: Float, z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Portable unit quaternion for JSON-encoded linkset-relative HUD prim rotation.
struct HudTapMacroQuat: Codable, Equatable, Hashable, Sendable {
    var x: Float
    var y: Float
    var z: Float
    var w: Float

    static let identity = HudTapMacroQuat(x: 0, y: 0, z: 0, w: 1)

    #if canImport(simd)
        init(_ quat: simd_quatf) {
            self.x = quat.imag.x
            self.y = quat.imag.y
            self.z = quat.imag.z
            self.w = quat.real
        }

        var simdQuat: simd_quatf {
            simd_quatf(ix: x, iy: y, iz: z, r: w)
        }
    #endif

    init(x: Float, y: Float, z: Float, w: Float) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }
}

/// Durable identity key anchoring a HUD tap macro across teleports and region crossings.
enum HudStableKey: Codable, Equatable, Hashable, Sendable {
    case attachItem(UUID)
    case objectUuid(UUID)
    case local(Int64)

    private static let zeroUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Returns `true` iff this key survives region crossings (never transient `localId`).
    var isDurable: Bool {
        switch self {
        case .attachItem(let id), .objectUuid(let id):
            return id != Self.zeroUuid
        case .local:
            return false
        }
    }

    static func resolve(attachItemId: UUID?, fullId: UUID?, localId: Int64) -> HudStableKey {
        if let attachItemId, attachItemId != zeroUuid {
            return .attachItem(attachItemId)
        }
        if let fullId, fullId != zeroUuid {
            return .objectUuid(fullId)
        }
        return .local(localId)
    }
}

/// Persisted one-tap macro targeting a specific child prim face and UV/ST coordinate
/// on a worn 3D HUD linkset.
struct HudTapMacro: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var label: String
    var hudKey: HudStableKey
    var hudLabel: String
    var childFullId: UUID?
    var childName: String?
    var relativePosition: HudTapMacroVec3
    var relativeRotation: HudTapMacroQuat
    var faceIndex: Int
    var hitPosition: HudTapMacroVec3
    var uv: HudTapMacroVec3
    var st: HudTapMacroVec3
    var normal: HudTapMacroVec3
    var binormal: HudTapMacroVec3
    var pinned: Bool

    init(
        id: String = UUID().uuidString,
        label: String,
        hudKey: HudStableKey,
        hudLabel: String,
        childFullId: UUID? = nil,
        childName: String? = nil,
        relativePosition: HudTapMacroVec3 = .zero,
        relativeRotation: HudTapMacroQuat = .identity,
        faceIndex: Int = 0,
        hitPosition: HudTapMacroVec3 = .zero,
        uv: HudTapMacroVec3 = HudTapMacroVec3(x: 0.5, y: 0.5, z: 0),
        st: HudTapMacroVec3 = HudTapMacroVec3(x: 0.5, y: 0.5, z: 0),
        normal: HudTapMacroVec3 = .zero,
        binormal: HudTapMacroVec3 = .zero,
        pinned: Bool = true
    ) {
        self.id = id
        self.label = label
        self.hudKey = hudKey
        self.hudLabel = hudLabel
        self.childFullId = childFullId
        self.childName = childName
        self.relativePosition = relativePosition
        self.relativeRotation = relativeRotation
        self.faceIndex = faceIndex
        self.hitPosition = hitPosition
        self.uv = uv
        self.st = st
        self.normal = normal
        self.binormal = binormal
        self.pinned = pinned
    }
}

/// Lightweight prim descriptor used by `HudTapMacroResolver` so resolution logic
/// is 100% pure-Swift and independent of Metal or UIKit.
struct HudTapMacroPrimCandidate: Equatable, Sendable {
    var localId: Int64
    var parentId: Int64
    var fullId: UUID?
    var attachItemId: UUID?
    var name: String
    var position: HudTapMacroVec3
    var rotation: HudTapMacroQuat
    var isHudRoot: Bool

    init(
        localId: Int64,
        parentId: Int64,
        fullId: UUID? = nil,
        attachItemId: UUID? = nil,
        name: String = "",
        position: HudTapMacroVec3 = .zero,
        rotation: HudTapMacroQuat = .identity,
        isHudRoot: Bool = false
    ) {
        self.localId = localId
        self.parentId = parentId
        self.fullId = fullId
        self.attachItemId = attachItemId
        self.name = name
        self.position = position
        self.rotation = rotation
        self.isHudRoot = isHudRoot
    }

    #if canImport(simd)
        init(prim: WorldRenderPrim, isHudRoot: Bool) {
            self.localId = prim.localId
            self.parentId = prim.parentId
            self.fullId = prim.fullId
            self.attachItemId = prim.attachItemId
            self.name = prim.name
            self.position = HudTapMacroVec3(prim.position)
            self.rotation = HudTapMacroQuat(prim.rotation)
            self.isHudRoot = isHudRoot
        }
    #endif
}

/// Captured hit data used to construct a durable `HudTapMacro`.
struct HudTapMacroCaptureInput: Equatable, Sendable {
    var hudRootLocalId: Int64
    var targetLocalId: Int64
    var faceIndex: Int
    var hitPosition: HudTapMacroVec3
    var uv: HudTapMacroVec3
    var st: HudTapMacroVec3
    var normal: HudTapMacroVec3
    var binormal: HudTapMacroVec3
    var fallbackHudLabel: String?
    var fallbackAttachItemId: UUID?
    var fallbackRootFullId: UUID?
}

/// Result of resolving a `HudTapMacro` against currently worn HUD linksets and RLVa guards.
enum HudTapMacroResolution: Equatable, Sendable {
    enum MatchStrategy: String, Equatable, Sendable {
        case childFullId = "CHILD_FULL_ID"
        case childName = "CHILD_NAME"
        case relativeTransform = "RELATIVE_TRANSFORM"
    }

    struct ResolvedPayload: Equatable, Sendable {
        var rootLocalId: Int64
        var rootFullId: UUID?
        var targetLocalId: Int64
        var faceIndex: Int
        var hitPosition: HudTapMacroVec3
        var uv: HudTapMacroVec3
        var st: HudTapMacroVec3
        var normal: HudTapMacroVec3
        var binormal: HudTapMacroVec3
        var matchStrategy: MatchStrategy
    }

    case resolved(ResolvedPayload)
    case blockedByRlva(hudHidden: Bool)
    case hudNotWorn(hudLabel: String)
    case childPrimNotFound(macroLabel: String)
}

/// Outcome returned by Routines, Auto-Rules, MCP, and AppIntents when triggering a HUD macro.
struct HudTapMacroTriggerResult: Equatable, Sendable {
    var succeeded: Bool
    var macroId: String?
    var macroLabel: String?
    var matchStrategy: HudTapMacroResolution.MatchStrategy?
    var blockedByRlva: Bool
    var hudHiddenByRlva: Bool
    var message: String

    static func success(
        macro: HudTapMacro,
        strategy: HudTapMacroResolution.MatchStrategy,
        message: String
    ) -> HudTapMacroTriggerResult {
        HudTapMacroTriggerResult(
            succeeded: true,
            macroId: macro.id,
            macroLabel: macro.label,
            matchStrategy: strategy,
            blockedByRlva: false,
            hudHiddenByRlva: false,
            message: message
        )
    }

    static func failure(
        macroId: String? = nil,
        macroLabel: String? = nil,
        blockedByRlva: Bool = false,
        hudHiddenByRlva: Bool = false,
        message: String
    ) -> HudTapMacroTriggerResult {
        HudTapMacroTriggerResult(
            succeeded: false,
            macroId: macroId,
            macroLabel: macroLabel,
            matchStrategy: nil,
            blockedByRlva: blockedByRlva,
            hudHiddenByRlva: hudHiddenByRlva,
            message: message
        )
    }
}

// MARK: - 3-Tier Cross-Region Resolver

enum HudTapMacroResolver {
    private static let zeroUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Maximum Euclidean distance (in HUD-space meters) allowed for transform fallback matching.
    private static let defaultTransformMatchToleranceMeters: Float = 0.25

    /// Captures a durable `HudTapMacro` from a committed HUD pick hit.
    /// Returns `nil` if the HUD root lacks a durable `attachItemId` or `fullId`, or if RLVa blocks it.
    static func captureFromHit(
        _ input: HudTapMacroCaptureInput,
        wornPrims: [HudTapMacroPrimCandidate],
        label: String,
        id: String = UUID().uuidString,
        canShowHud: () -> Bool = { true },
        canTouchHud: (UUID?) -> Bool = { _ in true }
    ) -> HudTapMacro? {
        guard canShowHud() else { return nil }

        let root = wornPrims.first { $0.localId == input.hudRootLocalId }
        let rootFullId = nonZeroUuid(root?.fullId) ?? nonZeroUuid(input.fallbackRootFullId)
        let rootAttachItemId = nonZeroUuid(root?.attachItemId) ?? nonZeroUuid(input.fallbackAttachItemId)
        guard canTouchHud(rootFullId) else { return nil }

        let stableKey = HudStableKey.resolve(
            attachItemId: rootAttachItemId,
            fullId: rootFullId,
            localId: input.hudRootLocalId
        )
        guard stableKey.isDurable else { return nil }

        let target = wornPrims.first { $0.localId == input.targetLocalId }
        let rel: (HudTapMacroVec3, HudTapMacroQuat)
        if let root, let target {
            rel = relativeTransform(member: target, root: root)
        } else {
            rel = (.zero, .identity)
        }

        let childFullId = nonZeroUuid(target?.fullId)
        let childName = trimmedNonEmpty(target?.name).map { String($0.prefix(64)) }
        let hudLabel = trimmedNonEmpty(root?.name)
            ?? trimmedNonEmpty(input.fallbackHudLabel)
            ?? "HUD"
        let cleanLabel = trimmedNonEmpty(label)
            .map { String($0.prefix(64)) }
            ?? childName
            ?? String(hudLabel.prefix(64))
        let cleanId = trimmedNonEmpty(id) ?? UUID().uuidString

        return HudTapMacro(
            id: cleanId,
            label: cleanLabel,
            hudKey: stableKey,
            hudLabel: String(hudLabel.prefix(64)),
            childFullId: childFullId,
            childName: childName,
            relativePosition: rel.0,
            relativeRotation: rel.1,
            faceIndex: input.faceIndex,
            hitPosition: input.hitPosition,
            uv: input.uv,
            st: input.st,
            normal: input.normal,
            binormal: input.binormal,
            pinned: true
        )
    }

    /// Resolves `macro` to a live worn HUD prim while enforcing RLVa `@showhud` and `@touchhud` guards.
    ///
    /// Resolution priority within the matched linkset:
    /// 1. Exact child prim `fullId` match (`.childFullId`).
    /// 2. Case-insensitive child prim `name` match (`.childName`), tie-broken by nearest relative transform.
    /// 3. Nearest linkset-relative transform within `transformToleranceMeters` (`.relativeTransform`).
    static func resolve(
        macro: HudTapMacro,
        wornPrims: [HudTapMacroPrimCandidate],
        canShowHud: () -> Bool,
        canTouchHud: (UUID?) -> Bool,
        transformToleranceMeters: Float = defaultTransformMatchToleranceMeters
    ) -> HudTapMacroResolution {
        guard canShowHud() else {
            return .blockedByRlva(hudHidden: true)
        }

        let rootCandidates = wornPrims.filter { $0.isHudRoot }
        let searchRoots = rootCandidates.isEmpty ? wornPrims : rootCandidates
        guard let root = searchRoots.first(where: { matchesHudKey($0, key: macro.hudKey) }) else {
            return .hudNotWorn(hudLabel: macro.hudLabel)
        }

        guard canTouchHud(nonZeroUuid(root.fullId)) else {
            return .blockedByRlva(hudHidden: false)
        }

        let members = wornPrims.filter { $0.localId == root.localId || $0.parentId == root.localId }
        guard !members.isEmpty else {
            return .childPrimNotFound(macroLabel: macro.label)
        }

        let membersWithTransform = members.map { member -> (HudTapMacroPrimCandidate, HudTapMacroVec3, HudTapMacroQuat) in
            let rel = relativeTransform(member: member, root: root)
            return (member, rel.0, rel.1)
        }

        // 1. Exact child fullId match.
        if let wantedFullId = nonZeroUuid(macro.childFullId),
           let byFullId = membersWithTransform.first(where: { nonZeroUuid($0.0.fullId) == wantedFullId }) {
            return .resolved(buildPayload(root: root, target: byFullId.0, macro: macro, strategy: .childFullId))
        }

        // 2. Case-insensitive child prim name match, tie-broken by nearest relative transform.
        if let wantedName = trimmedNonEmpty(macro.childName) {
            let matchingByName = membersWithTransform.filter { entry in
                guard let memberName = trimmedNonEmpty(entry.0.name) else { return false }
                return memberName.caseInsensitiveCompare(wantedName) == .orderedSame
            }
            if let bestByName = matchingByName.min(by: { lhs, rhs in
                transformDistanceScore(
                    posA: lhs.1,
                    rotA: lhs.2,
                    posB: macro.relativePosition,
                    rotB: macro.relativeRotation
                ) < transformDistanceScore(
                    posA: rhs.1,
                    rotA: rhs.2,
                    posB: macro.relativePosition,
                    rotB: macro.relativeRotation
                )
            }) {
                return .resolved(buildPayload(root: root, target: bestByName.0, macro: macro, strategy: .childName))
            }
        }

        // 3. Nearest linkset-relative transform within tolerance.
        // If the recorded macro targeted an offset child prim, do not silently fall back to tapping
        // the HUD root background prim when that child prim is missing.
        let safeTolerance = max(transformToleranceMeters, 0.001)
        let recordedAtRootOrigin = positionDistance(.zero, macro.relativePosition) <= 0.001
        let withinTolerance = membersWithTransform.compactMap { entry -> (HudTapMacroPrimCandidate, Float)? in
            if !recordedAtRootOrigin && entry.0.localId == root.localId {
                return nil
            }
            let posDist = positionDistance(entry.1, macro.relativePosition)
            guard posDist <= safeTolerance else { return nil }
            let score = transformDistanceScore(
                posA: entry.1,
                rotA: entry.2,
                posB: macro.relativePosition,
                rotB: macro.relativeRotation
            )
            return (entry.0, score)
        }
        if let bestByTransform = withinTolerance.min(by: { $0.1 < $1.1 }) {
            return .resolved(buildPayload(root: root, target: bestByTransform.0, macro: macro, strategy: .relativeTransform))
        }

        return .childPrimNotFound(macroLabel: macro.label)
    }

    // MARK: - Math & Helpers

    private static func relativeTransform(
        member: HudTapMacroPrimCandidate,
        root: HudTapMacroPrimCandidate
    ) -> (HudTapMacroVec3, HudTapMacroQuat) {
        if member.localId == root.localId {
            return (.zero, .identity)
        }
        let invRootRot = conjugate(normalized(root.rotation))
        let delta = HudTapMacroVec3(
            x: member.position.x - root.position.x,
            y: member.position.y - root.position.y,
            z: member.position.z - root.position.z
        )
        let relPos = rotate(vector: delta, by: invRootRot)
        let relRot = normalized(multiply(invRootRot, normalized(member.rotation)))
        return (relPos, relRot)
    }

    private static func matchesHudKey(_ candidate: HudTapMacroPrimCandidate, key: HudStableKey) -> Bool {
        switch key {
        case .attachItem(let attachId):
            guard let candidateAttach = nonZeroUuid(candidate.attachItemId) else { return false }
            return candidateAttach == attachId
        case .objectUuid(let fullId):
            guard let candidateFull = nonZeroUuid(candidate.fullId) else { return false }
            return candidateFull == fullId
        case .local(let localId):
            return candidate.localId == localId
        }
    }

    private static func buildPayload(
        root: HudTapMacroPrimCandidate,
        target: HudTapMacroPrimCandidate,
        macro: HudTapMacro,
        strategy: HudTapMacroResolution.MatchStrategy
    ) -> HudTapMacroResolution.ResolvedPayload {
        HudTapMacroResolution.ResolvedPayload(
            rootLocalId: root.localId,
            rootFullId: nonZeroUuid(root.fullId),
            targetLocalId: target.localId,
            faceIndex: macro.faceIndex,
            hitPosition: macro.hitPosition,
            uv: macro.uv,
            st: macro.st,
            normal: macro.normal,
            binormal: macro.binormal,
            matchStrategy: strategy
        )
    }

    private static func nonZeroUuid(_ id: UUID?) -> UUID? {
        guard let id, id != zeroUuid else { return nil }
        return id
    }

    private static func trimmedNonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func positionDistance(_ a: HudTapMacroVec3, _ b: HudTapMacroVec3) -> Float {
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    private static func transformDistanceScore(
        posA: HudTapMacroVec3,
        rotA: HudTapMacroQuat,
        posB: HudTapMacroVec3,
        rotB: HudTapMacroQuat
    ) -> Float {
        let posDist = positionDistance(posA, posB)
        let dot = min(max(abs(rotA.x * rotB.x + rotA.y * rotB.y + rotA.z * rotB.z + rotA.w * rotB.w), 0), 1)
        let rotPenalty = (1.0 - dot) * 0.05
        return posDist + rotPenalty
    }

    private static func normalized(_ q: HudTapMacroQuat) -> HudTapMacroQuat {
        let len = sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
        guard len > 1e-6 else { return .identity }
        return HudTapMacroQuat(x: q.x / len, y: q.y / len, z: q.z / len, w: q.w / len)
    }

    private static func conjugate(_ q: HudTapMacroQuat) -> HudTapMacroQuat {
        HudTapMacroQuat(x: -q.x, y: -q.y, z: -q.z, w: q.w)
    }

    private static func multiply(_ a: HudTapMacroQuat, _ b: HudTapMacroQuat) -> HudTapMacroQuat {
        HudTapMacroQuat(
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    private static func rotate(vector v: HudTapMacroVec3, by q: HudTapMacroQuat) -> HudTapMacroVec3 {
        let qv = HudTapMacroQuat(x: v.x, y: v.y, z: v.z, w: 0)
        let rotated = multiply(multiply(q, qv), conjugate(q))
        return HudTapMacroVec3(x: rotated.x, y: rotated.y, z: rotated.z)
    }
}

// MARK: - JSON Persistence Store

enum HudTapMacroStore {
    static let defaultsKey = "linkpoint.world.hudTapMacros.v1"
    private static let maxSavedMacros = 64

    static func load(from defaults: UserDefaults = .standard) -> [HudTapMacro] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([HudTapMacro].self, from: data) else {
            return []
        }
        return decoded.filter { $0.hudKey.isDurable }
    }

    static func save(_ macros: [HudTapMacro], to defaults: UserDefaults = .standard) {
        let durable = Array(macros.filter { $0.hudKey.isDurable }.prefix(maxSavedMacros))
        if let data = try? JSONEncoder().encode(durable) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    @discardableResult
    static func upsert(_ macro: HudTapMacro, in defaults: UserDefaults = .standard) -> [HudTapMacro] {
        guard macro.hudKey.isDurable else { return load(from: defaults) }
        var current = load(from: defaults)
        if let idx = current.firstIndex(where: { $0.id == macro.id }) {
            current[idx] = macro
        } else {
            current.append(macro)
        }
        save(current, to: defaults)
        return load(from: defaults)
    }

    @discardableResult
    static func remove(id: String, from defaults: UserDefaults = .standard) -> [HudTapMacro] {
        var current = load(from: defaults)
        current.removeAll { $0.id == id }
        save(current, to: defaults)
        return current
    }

    static func find(
        id: String?,
        label: String?,
        in defaults: UserDefaults = .standard
    ) -> HudTapMacro? {
        let all = load(from: defaults)
        if let cleanId = id?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanId.isEmpty,
           let byId = all.first(where: { $0.id == cleanId }) {
            return byId
        }
        if let cleanLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanLabel.isEmpty {
            if let exact = all.first(where: { $0.label.caseInsensitiveCompare(cleanLabel) == .orderedSame }) {
                return exact
            }
            if let partial = all.first(where: { $0.label.localizedCaseInsensitiveContains(cleanLabel) }) {
                return partial
            }
        }
        return nil
    }
}

// MARK: - Runtime Bridge Registry

/// Main-actor registry connecting the active `WorldViewportHostView` to
/// Routines, Auto-Rules, `McpBridgeCoordinator`, and Apple `AppIntents`.
@MainActor
final class HudTapMacroRuntimeRegistry {
    static let shared = HudTapMacroRuntimeRegistry()

    var triggerHandler: ((_ macroId: String?, _ macroLabel: String?) -> HudTapMacroTriggerResult)?

    private init() {}

    func trigger(macroId: String?, macroLabel: String?) -> HudTapMacroTriggerResult {
        if let triggerHandler {
            return triggerHandler(macroId, macroLabel)
        }
        return .failure(
            macroId: macroId,
            macroLabel: macroLabel,
            message: "World viewport is not active to replay HUD tap macros."
        )
    }
}
