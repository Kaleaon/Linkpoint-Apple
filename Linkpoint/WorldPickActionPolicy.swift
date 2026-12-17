// WorldPickActionPolicy.swift — Pure-Swift resolution helpers for 3D viewport
// pick actions (object vs. avatar inspection and L$ payment) and RLVa audit
// snapshot projection. Compiled into `LinkpointCore` for fast unit testing.

import Foundation

// MARK: - 3D Viewport Pick Action Resolution

/// Resolved interaction actions for a picked 3D object or avatar.
struct WorldPickResolvedActions: Equatable {
    let object: TextModeObject
    let paymentTarget: PaymentTarget?
    let isAvatar: Bool
    let showTouch: Bool
    let showBuild: Bool
}

enum WorldPickActionResolver {
    /// Resolves `TextModeObject`, optional `PaymentTarget`, and visible action
    /// affordances for a 3D viewport `WorldPickResult`.
    ///
    /// - Object picks show Touch, Inspect, Build, and Pay L$ (when UUID resolves).
    /// - Avatar picks omit Touch and Build, and route Pay L$ to `.resident`.
    static func resolve(
        pick: WorldPickResult,
        nearbyObjects: [TextModeObject]
    ) -> WorldPickResolvedActions {
        let matched = nearbyObjects.first { $0.localId == pick.localId }
        let isAvatar = pick.isAvatar || (matched?.isAvatar ?? false)

        let resolvedObject = TextModeObject(
            localId: pick.localId,
            fullId: matched?.fullId,
            isAvatar: isAvatar,
            isAnimeshRoot: matched?.isAnimeshRoot ?? false
        )

        let paymentTarget: PaymentTarget?
        if let fullId = resolvedObject.fullId, let uuid = UUID(uuidString: fullId) {
            if isAvatar {
                paymentTarget = .resident(id: uuid, name: pick.label)
            } else {
                paymentTarget = .inWorldObject(
                    id: uuid,
                    name: pick.label,
                    localId: pick.localId,
                    ownerId: nil
                )
            }
        } else {
            paymentTarget = nil
        }

        return WorldPickResolvedActions(
            object: resolvedObject,
            paymentTarget: paymentTarget,
            isAvatar: isAvatar,
            showTouch: !isAvatar,
            showBuild: !isAvatar
        )
    }
}

// MARK: - Build Studio Multi-Object Selection & Edit Linked Policy

/// Pure-Swift multi-object selection and Edit Linked state for in-world building.
struct WorldBuildSelectionState: Equatable, Sendable {
    var primaryLocalId: Int64?
    var selectedLocalIds: [Int64] = []
    var editLinked: Bool = false
    var multiSelectMode: Bool = false

    var selectionCount: Int {
        selectedLocalIds.count
    }

    var canLink: Bool {
        selectedLocalIds.count >= 2 && !editLinked
    }

    var canUnlink: Bool {
        !selectedLocalIds.isEmpty
    }

    var canDuplicate: Bool {
        !selectedLocalIds.isEmpty
    }

    var canTake: Bool {
        !selectedLocalIds.isEmpty
    }

    mutating func selectSingle(_ localId: Int64) {
        guard localId > 0 else {
            clear()
            return
        }
        primaryLocalId = localId
        selectedLocalIds = [localId]
    }

    mutating func toggleSelection(_ localId: Int64) {
        guard localId > 0 else { return }
        if let existingIndex = selectedLocalIds.firstIndex(of: localId) {
            selectedLocalIds.remove(at: existingIndex)
            if primaryLocalId == localId {
                primaryLocalId = selectedLocalIds.last
            }
        } else {
            selectedLocalIds.append(localId)
            primaryLocalId = localId
        }
    }

    mutating func handlePick(_ localId: Int64) {
        if multiSelectMode {
            toggleSelection(localId)
        } else {
            selectSingle(localId)
        }
    }

    mutating func clear() {
        primaryLocalId = nil
        selectedLocalIds.removeAll()
    }
}

// MARK: - RLVa Audit Snapshot

/// Status of one high-level viewer capability gate under RLVa.
struct RlvaAuditGateStatus: Identifiable, Equatable {
    let id: String
    let label: String
    let allowed: Bool
}

/// Restrictions currently issued by a single in-world object UUID.
struct RlvaAuditObjectGroup: Identifiable, Equatable {
    let id: UUID
    let restrictions: [String]
}

/// Deterministic, UI-ready projection of `RlvaRestrictionStore`.
struct RlvaAuditSnapshot: Equatable {
    let enabled: Bool
    let totalRestrictionCount: Int
    let objectGroups: [RlvaAuditObjectGroup]
    let gates: [RlvaAuditGateStatus]
    let visionSphereActive: Bool
}

enum RlvaAuditPolicy {
    static func snapshot(from store: RlvaRestrictionStore) -> RlvaAuditSnapshot {
        let groups = store.byObject
            .filter { !$0.value.isEmpty }
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map { objectId, rules in
                RlvaAuditObjectGroup(
                    id: objectId,
                    restrictions: rules.sorted()
                )
            }

        let totalCount = groups.reduce(0) { $0 + $1.restrictions.count }
        let gates: [RlvaAuditGateStatus] = [
            RlvaAuditGateStatus(id: "setenv", label: "Environment Editing", allowed: store.canSetEnvironment()),
            RlvaAuditGateStatus(id: "showinv", label: "Inventory", allowed: store.canOpenInventory()),
            RlvaAuditGateStatus(id: "showworldmap", label: "World Map", allowed: store.canOpenWorldMap()),
            RlvaAuditGateStatus(id: "shownames", label: "Resident Names", allowed: store.canShowNames()),
            RlvaAuditGateStatus(id: "showloc", label: "Location Display", allowed: store.canShowLocation()),
            RlvaAuditGateStatus(id: "tphome", label: "Teleport Home", allowed: store.canTeleportHome()),
            RlvaAuditGateStatus(id: "outfit", label: "Outfit Changes", allowed: store.canModifyOutfit()),
        ]

        return RlvaAuditSnapshot(
            enabled: store.enabled,
            totalRestrictionCount: totalCount,
            objectGroups: groups,
            gates: gates,
            visionSphereActive: store.visionSphereState().active
        )
    }
}
