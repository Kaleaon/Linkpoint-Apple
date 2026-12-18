// WorldPickActionPolicy.swift — Pure-Swift resolution helpers for 3D viewport
// pick actions (object vs. avatar inspection and L$ payment) and RLVa audit
// snapshot projection. Compiled into `LinkpointCore` for fast unit testing.

import Foundation

// MARK: - 3D Viewport Click Action & Pick Action Resolution

/// Second Life protocol `ClickAction` values (`indra/llcommon/indra_constants.h`
/// `CLICK_ACTION_TOUCH` through `CLICK_ACTION_IGNORE`).
public enum WorldClickAction: Int, CaseIterable, Equatable, Hashable, Sendable {
    case touch = 0
    case sit = 1
    case buy = 2
    case pay = 3
    case open = 4
    case playMedia = 5
    case openMedia = 6
    case zoom = 7
    case disabled = 8
    case ignore = 9

    /// Decodes a raw protocol byte/int into a `WorldClickAction`, safely
    /// defaulting unknown or out-of-range values to `.touch`.
    public static func fromWireValue(_ raw: Int) -> WorldClickAction {
        WorldClickAction(rawValue: raw) ?? .touch
    }

    /// True when the server configured a non-default click action that should
    /// dispatch directly on primary click/tap even when `quickTouchEnabled` is off.
    public var isExplicitNonTouch: Bool {
        self != .touch
    }
}

/// Resolved interaction actions for a picked 3D object or avatar.
struct WorldPickResolvedActions: Equatable {
    let object: TextModeObject
    let paymentTarget: PaymentTarget?
    let isAvatar: Bool
    let showTouch: Bool
    let showBuild: Bool
    let clickAction: WorldClickAction
    let isForSale: Bool
    let saleType: Int
    let saleTypeLabel: String
    let salePrice: Int
    let formattedBuyLabel: String?
    let showBuy: Bool
    let showOpen: Bool
    let showTake: Bool
    let showTakeCopy: Bool
    let showDelete: Bool
    let needsObjectPropertiesFetch: Bool
}

enum WorldPickActionResolver {
    /// Resolves `TextModeObject`, optional `PaymentTarget`, `WorldClickAction`,
    /// and visible top-level action affordances for a 3D viewport `WorldPickResult`.
    ///
    /// - Object picks evaluate Touch, Sit, Buy (when for sale & previewable),
    ///   Pay L$ (when UUID resolves), Open (when task inventory is available),
    ///   Take / Take Copy (via `ObjectTakePolicy`), Delete (when capable),
    ///   Inspect, and Build.
    /// - Avatar picks omit object-only actions (Touch, Buy, Open, Take, Take Copy,
    ///   Delete, Build) and route Pay L$ to `.resident`.
    static func resolve(
        pick: WorldPickResult,
        nearbyObjects: [TextModeObject],
        metadata: WorldObjectMetadata? = nil,
        saleMetadata: ObjectSaleMetadata? = nil,
        hasActiveSession: Bool = false,
        capabilities: LinkpointBaseCapabilities = .none,
        selfId: UUID? = nil,
        canPreviewPurchase: Bool = false,
        canMutateContents: Bool = false
    ) -> WorldPickResolvedActions {
        let matched = nearbyObjects.first { $0.localId == pick.localId }
        let isAvatar = pick.isAvatar || (matched?.isAvatar ?? false)

        let resolvedFullIdString = pick.fullId?.uuidString ?? matched?.fullId ?? metadata?.fullId?.uuidString
        let resolvedObject = TextModeObject(
            localId: pick.localId,
            fullId: resolvedFullIdString,
            isAvatar: isAvatar,
            isAnimeshRoot: pick.isAnimesh || (matched?.isAnimeshRoot ?? false)
        )

        let resolvedOwnerId = saleMetadata?.ownerId ?? metadata?.ownerId
        let resolvedGroupId = saleMetadata?.groupId ?? metadata?.groupId
        let paymentTarget: PaymentTarget?
        if let fullId = resolvedObject.fullId, let uuid = UUID(uuidString: fullId) {
            if isAvatar {
                paymentTarget = .resident(id: uuid, name: pick.label)
            } else {
                paymentTarget = PaymentTarget.objectTarget(
                    id: uuid,
                    name: pick.label,
                    localId: pick.localId,
                    knownOwnerId: resolvedOwnerId,
                    objectOwnerId: resolvedGroupId
                )
            }
        } else {
            paymentTarget = nil
        }

        let rawClickAction = pick.clickAction != 0 ? pick.clickAction : (metadata?.clickAction ?? 0)
        let clickAction: WorldClickAction = isAvatar ? .touch : WorldClickAction.fromWireValue(rawClickAction)

        let resolvedSaleType: Int
        let resolvedSalePrice: Int
        let resolvedSaleTypeLabel: String
        if let saleMetadata {
            resolvedSaleType = saleMetadata.saleType
            resolvedSalePrice = max(0, saleMetadata.salePrice)
            resolvedSaleTypeLabel = saleMetadata.saleTypeLabel
        } else if let metadata {
            resolvedSaleType = metadata.saleType
            resolvedSalePrice = max(0, metadata.salePrice)
            resolvedSaleTypeLabel = metadata.saleTypeLabel
        } else {
            resolvedSaleType = 0
            resolvedSalePrice = 0
            resolvedSaleTypeLabel = "Not for sale"
        }

        let isForSale = !isAvatar && resolvedSaleType != 0
        let showBuy = isForSale && canPreviewPurchase
        let formattedBuyLabel: String? = showBuy
            ? "Buy \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(resolvedSalePrice)))"
            : nil

        let resolvedBaseMask = saleMetadata?.baseMask ?? metadata?.baseMask ?? 0
        let resolvedOwnerMask = saleMetadata?.ownerMask ?? metadata?.ownerMask ?? 0
        let resolvedEveryoneMask = saleMetadata?.everyoneMask ?? metadata?.everyoneMask ?? 0
        let takeEligibility = ObjectTakePolicy.evaluate(
            isAvatar: isAvatar,
            hasActiveSession: hasActiveSession,
            capabilities: capabilities,
            selfId: selfId,
            ownerId: resolvedOwnerId,
            baseMask: resolvedBaseMask,
            ownerMask: resolvedOwnerMask,
            everyoneMask: resolvedEveryoneMask
        )

        let showOpen = !isAvatar
            && (capabilities.taskInventory || capabilities.taskInventoryCopy || canMutateContents)
        let showDelete = !isAvatar && hasActiveSession && capabilities.deleteObject
        let hasCachedMetadata = metadata != nil || saleMetadata != nil
        let needsObjectPropertiesFetch = !isAvatar && !pick.isHudPrim && !hasCachedMetadata

        return WorldPickResolvedActions(
            object: resolvedObject,
            paymentTarget: paymentTarget,
            isAvatar: isAvatar,
            showTouch: !isAvatar,
            showBuild: !isAvatar,
            clickAction: clickAction,
            isForSale: isForSale,
            saleType: resolvedSaleType,
            saleTypeLabel: resolvedSaleTypeLabel,
            salePrice: resolvedSalePrice,
            formattedBuyLabel: formattedBuyLabel,
            showBuy: showBuy,
            showOpen: showOpen,
            showTake: takeEligibility.canTake,
            showTakeCopy: takeEligibility.canTakeCopy,
            showDelete: showDelete,
            needsObjectPropertiesFetch: needsObjectPropertiesFetch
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
