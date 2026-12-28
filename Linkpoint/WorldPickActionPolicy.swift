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

/// Social and session context used to resolve avatar-specific 3D pick actions.
struct WorldPickAvatarContext: Equatable, Sendable {
    let signedInAgentId: UUID?
    let isFriend: Bool
    let isMuted: Bool
    let isConnected: Bool
    let isSeated: Bool
    let canSitOnGround: Bool
    let canUnsit: Bool
    let sitOnGroundDisabledReason: String?
    let standUpDisabledReason: String?

    init(
        signedInAgentId: UUID? = nil,
        isFriend: Bool = false,
        isMuted: Bool = false,
        isConnected: Bool = true,
        isSeated: Bool = false,
        canSitOnGround: Bool = true,
        canUnsit: Bool = true,
        sitOnGroundDisabledReason: String? = nil,
        standUpDisabledReason: String? = nil
    ) {
        self.signedInAgentId = signedInAgentId
        self.isFriend = isFriend
        self.isMuted = isMuted
        self.isConnected = isConnected
        self.isSeated = isSeated
        self.canSitOnGround = canSitOnGround
        self.canUnsit = canUnsit
        self.sitOnGroundDisabledReason = sitOnGroundDisabledReason
        self.standUpDisabledReason = standUpDisabledReason
    }
}

/// Typed action kinds exposed for a picked avatar in touch cards and macOS menus.
enum WorldPickAvatarActionKind: String, CaseIterable, Equatable, Sendable {
    case profile
    case sitOnGround
    case standUp
    case sendIm
    case addFriend
    case offerTeleport
    case pay
    case zoomIn
    case toggleMute
    case derender
    case derenderBlacklist
    case textureRefresh
    case inspect
}

/// Logical menu grouping for macOS avatar context menus.
enum WorldPickAvatarActionSection: String, CaseIterable, Equatable, Sendable {
    case social
    case camera
    case commerce
    case moderationAndInfo
}

/// Resolved, UI-ready avatar pick action produced by `WorldPickActionResolver`.
struct WorldPickAvatarAction: Identifiable, Equatable, Sendable {
    let kind: WorldPickAvatarActionKind
    let section: WorldPickAvatarActionSection
    let label: String
    let l10nKey: String
    let systemImage: String
    let isEnabled: Bool
    let isDestructive: Bool
    let disabledReason: String?
    let accessibilityIdentifier: String

    var id: String { kind.rawValue }
}

/// Resolved interaction actions for a picked 3D object or avatar.
struct WorldPickResolvedActions: Equatable {
    let object: TextModeObject
    let paymentTarget: PaymentTarget?
    let isAvatar: Bool
    let showTouch: Bool
    let showBuild: Bool
    let showScanSign: Bool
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
    let showDerender: Bool
    let showTextureRefresh: Bool
    let showDelete: Bool
    let needsObjectPropertiesFetch: Bool
    let avatarId: UUID?
    let isSelfAvatar: Bool
    let avatarActions: [WorldPickAvatarAction]

    /// Session 1712: sale-type label in the caller's
    /// in-app locale (ObjectSaleTypeLabels, c870 x11
    /// catalog), not the model's English saleTypeLabel,
    /// which stays debug/fallback as on Android.
    func localizedSaleTypeLabel(
        labels: ObjectSaleTypeLabels
    ) -> String {
        labels.label(for: saleType)
    }

    /// Session 1712: Buy affordance label with the
    /// localized buy word (shell.docked.area_buy_action
    /// x11); blank, raw-key, or placeholder words degrade
    /// to English, so English output is byte-identical
    /// to formattedBuyLabel. Nil when Buy is not shown.
    func localizedBuyLabel(buyWord: String) -> String? {
        guard showBuy else { return nil }
        let trimmed = buyWord.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let word = (trimmed.isEmpty
            || trimmed
            == L10n.Shell.Docked.areaBuyAction.rawValue
            || trimmed.contains("%")
            || trimmed.contains("{"))
            ? "Buy" : trimmed
        return "\(word) \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(salePrice)))"
    }
}

enum WorldPickActionResolver {
    /// Resolves `TextModeObject`, optional `PaymentTarget`, `WorldClickAction`,
    /// and visible top-level action affordances for a 3D viewport `WorldPickResult`.
    ///
    /// - Object picks evaluate Touch, Sit, Buy (when for sale & previewable),
    ///   Pay L$ (when UUID resolves), Open (when task inventory is available),
    ///   Take / Take Copy (via `ObjectTakePolicy`), Delete (when capable),
    ///   Inspect, and Build.
    /// - Avatar picks omit object-only actions (Touch, Sit, Buy, Open, Take, Take Copy,
    ///   Delete, Build), route Pay L$ to `.resident` (for other residents),
    ///   and expose a unified ordered list of social, camera, commerce, and moderation actions.
    static func resolve(
        pick: WorldPickResult,
        nearbyObjects: [TextModeObject],
        metadata: WorldObjectMetadata? = nil,
        saleMetadata: ObjectSaleMetadata? = nil,
        hasActiveSession: Bool = false,
        capabilities: LinkpointBaseCapabilities = .none,
        selfId: UUID? = nil,
        canPreviewPurchase: Bool = false,
        canMutateContents: Bool = false,
        avatarContext: WorldPickAvatarContext = WorldPickAvatarContext()
    ) -> WorldPickResolvedActions {
        let matched = nearbyObjects.first { $0.localId == pick.localId }
        let isAvatar = pick.isAvatar || (matched?.isAvatar ?? false)
        let resolvedUuid = pick.fullId ?? matched?.fullId.flatMap(UUID.init(uuidString:)) ?? metadata?.fullId
        let resolvedFullIdString = resolvedUuid?.uuidString ?? matched?.fullId
        let resolvedObject = TextModeObject(
            localId: pick.localId,
            fullId: resolvedFullIdString,
            isAvatar: isAvatar,
            isAnimeshRoot: pick.isAnimesh || (matched?.isAnimeshRoot ?? false)
        )

        let resolvedOwnerId = saleMetadata?.ownerId ?? metadata?.ownerId
        let resolvedGroupId = saleMetadata?.groupId ?? metadata?.groupId
        let isSelfAvatar = isAvatar
            && resolvedUuid != nil
            && avatarContext.signedInAgentId != nil
            && resolvedUuid == avatarContext.signedInAgentId

        let paymentTarget: PaymentTarget?
        if let uuid = resolvedUuid {
            if isAvatar {
                paymentTarget = isSelfAvatar ? nil : .resident(id: uuid, name: pick.label)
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
        let showDerender = !isAvatar && hasActiveSession && !pick.isHudPrim && resolvedUuid != nil
        let showTextureRefresh = !isAvatar && hasActiveSession
        let showDelete = !isAvatar && hasActiveSession && capabilities.deleteObject
        let hasCachedMetadata = metadata != nil || saleMetadata != nil
        let needsObjectPropertiesFetch = !isAvatar && !pick.isHudPrim && !hasCachedMetadata

        let avatarActions: [WorldPickAvatarAction]
        if isAvatar {
            avatarActions = resolveAvatarActions(
                avatarId: resolvedUuid,
                isSelfAvatar: isSelfAvatar,
                paymentTarget: paymentTarget,
                context: avatarContext
            )
        } else {
            avatarActions = []
        }

        return WorldPickResolvedActions(
            object: resolvedObject,
            paymentTarget: paymentTarget,
            isAvatar: isAvatar,
            showTouch: !isAvatar,
            showBuild: !isAvatar,
            showScanSign: !isAvatar,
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
            showDerender: showDerender,
            showTextureRefresh: showTextureRefresh,
            showDelete: showDelete,
            needsObjectPropertiesFetch: needsObjectPropertiesFetch,
            avatarId: isAvatar ? resolvedUuid : nil,
            isSelfAvatar: isSelfAvatar,
            avatarActions: avatarActions
        )
    }

    private static func resolveAvatarActions(
        avatarId: UUID?,
        isSelfAvatar: Bool,
        paymentTarget: PaymentTarget?,
        context: WorldPickAvatarContext
    ) -> [WorldPickAvatarAction] {
        let hasUuid = avatarId != nil
        let isConnected = context.isConnected

        let profileAction = WorldPickAvatarAction(
            kind: .profile,
            section: .social,
            label: "Profile",
            l10nKey: "screen.profile",
            systemImage: "person.crop.circle",
            isEnabled: hasUuid,
            isDestructive: false,
            disabledReason: hasUuid
                ? nil
                : "Profile is unavailable until this resident's UUID resolves.",
            accessibilityIdentifier: "world_pick_profile_button"
        )

        let zoomInAction = WorldPickAvatarAction(
            kind: .zoomIn,
            section: .camera,
            label: "Zoom In",
            l10nKey: "typed.world_action.zoom_in",
            systemImage: "plus.magnifyingglass",
            isEnabled: true,
            isDestructive: false,
            disabledReason: nil,
            accessibilityIdentifier: "world_pick_zoom_in_button"
        )

        let textureRefreshAction = WorldPickAvatarAction(
            kind: .textureRefresh,
            section: .moderationAndInfo,
            label: TextureRefreshPolicy.Label.action,
            l10nKey: L10n.World.actionTextureRefresh.rawValue,
            systemImage: "arrow.clockwise",
            isEnabled: isConnected,
            isDestructive: false,
            disabledReason: isConnected
                ? nil
                : "Connect to Second Life to refresh textures.",
            accessibilityIdentifier: "world_pick_texture_refresh_button"
        )

        let inspectAction = WorldPickAvatarAction(
            kind: .inspect,
            section: .moderationAndInfo,
            label: "Inspect",
            l10nKey: "shell.docked.inspect",
            systemImage: "info.circle.fill",
            isEnabled: true,
            isDestructive: false,
            disabledReason: nil,
            accessibilityIdentifier: "world_pick_inspect_button"
        )

        if isSelfAvatar {
            let postureAction: WorldPickAvatarAction
            if context.isSeated {
                let standUpDisabledReason: String? = if !isConnected {
                    "Connect to Second Life to stand up."
                } else if !context.canUnsit {
                    context.standUpDisabledReason ?? "Blocked by RLVa: standing up is restricted."
                } else {
                    nil
                }
                postureAction = WorldPickAvatarAction(
                    kind: .standUp,
                    section: .social,
                    label: "Stand Up",
                    l10nKey: "shell.text_mode.stand_up",
                    systemImage: "figure.stand",
                    isEnabled: isConnected && context.canUnsit,
                    isDestructive: false,
                    disabledReason: standUpDisabledReason,
                    accessibilityIdentifier: "world_pick_stand_up_button"
                )
            } else {
                let sitOnGroundDisabledReason: String? = if !isConnected {
                    "Connect to Second Life to sit on the ground."
                } else if !context.canSitOnGround {
                    context.sitOnGroundDisabledReason ?? "Blocked by RLVa: ground sitting is restricted."
                } else {
                    nil
                }
                postureAction = WorldPickAvatarAction(
                    kind: .sitOnGround,
                    section: .social,
                    label: "Sit on Ground",
                    l10nKey: "shell.text_mode.sit_on_ground",
                    systemImage: "figure.seated.side",
                    isEnabled: isConnected && context.canSitOnGround,
                    isDestructive: false,
                    disabledReason: sitOnGroundDisabledReason,
                    accessibilityIdentifier: "world_pick_sit_on_ground_button"
                )
            }
            return [profileAction, postureAction, zoomInAction, textureRefreshAction, inspectAction]
        }

        let sendImDisabledReason: String? = if !hasUuid {
            "Instant messaging is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to send instant messages."
        } else {
            nil
        }
        let sendImAction = WorldPickAvatarAction(
            kind: .sendIm,
            section: .social,
            label: "Send IM",
            l10nKey: "profile.send_im",
            systemImage: "bubble.left.and.bubble.right.fill",
            isEnabled: hasUuid && isConnected,
            isDestructive: false,
            disabledReason: sendImDisabledReason,
            accessibilityIdentifier: "world_pick_send_im_button"
        )

        let addFriendDisabledReason: String? = if context.isFriend {
            "Already in your friends list."
        } else if !hasUuid {
            "Adding a friend is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to send friend requests."
        } else {
            nil
        }
        let addFriendAction = WorldPickAvatarAction(
            kind: .addFriend,
            section: .social,
            label: context.isFriend ? "Friends" : "Add Friend",
            l10nKey: context.isFriend ? "screen.friends" : "chrome.add_friend",
            systemImage: context.isFriend ? "person.2.fill" : "person.badge.plus",
            isEnabled: hasUuid && isConnected && !context.isFriend,
            isDestructive: false,
            disabledReason: addFriendDisabledReason,
            accessibilityIdentifier: "world_pick_add_friend_button"
        )

        let offerTeleportDisabledReason: String? = if !hasUuid {
            "Offering a teleport is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to offer a teleport."
        } else {
            nil
        }
        let offerTeleportAction = WorldPickAvatarAction(
            kind: .offerTeleport,
            section: .social,
            label: "Offer Teleport",
            l10nKey: "profile.offer_teleport",
            systemImage: "paperplane.fill",
            isEnabled: hasUuid && isConnected,
            isDestructive: false,
            disabledReason: offerTeleportDisabledReason,
            accessibilityIdentifier: "world_pick_offer_teleport_button"
        )

        let payDisabledReason: String? = if !hasUuid || paymentTarget == nil {
            "Payment is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to pay residents."
        } else {
            nil
        }
        let payAction = WorldPickAvatarAction(
            kind: .pay,
            section: .commerce,
            label: "Pay",
            l10nKey: "shell.text_mode.pay",
            systemImage: "dollarsign.circle.fill",
            isEnabled: hasUuid && isConnected && paymentTarget != nil,
            isDestructive: false,
            disabledReason: payDisabledReason,
            accessibilityIdentifier: "world_pick_pay_button"
        )

        let muteDisabledReason: String? = if !hasUuid {
            "Muting is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to mute or unmute residents."
        } else {
            nil
        }
        let toggleMuteAction = WorldPickAvatarAction(
            kind: .toggleMute,
            section: .moderationAndInfo,
            label: context.isMuted ? "Unmute" : "Mute",
            l10nKey: context.isMuted ? "shell.ui.unmute" : "shell.radar.mute",
            systemImage: context.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill",
            isEnabled: hasUuid && isConnected,
            isDestructive: !context.isMuted,
            disabledReason: muteDisabledReason,
            accessibilityIdentifier: "world_pick_mute_button"
        )

        let derenderDisabledReason: String? = if !hasUuid {
            "Derendering is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to derender residents."
        } else {
            nil
        }
        let derenderAction = WorldPickAvatarAction(
            kind: .derender,
            section: .moderationAndInfo,
            label: "Derender",
            l10nKey: "shell.ui.derender",
            systemImage: "eye.slash",
            isEnabled: hasUuid && isConnected,
            isDestructive: false,
            disabledReason: derenderDisabledReason,
            accessibilityIdentifier: "world_pick_derender_button"
        )

        let blacklistDisabledReason: String? = if !hasUuid {
            "Blacklisting is unavailable until this resident's UUID resolves."
        } else if !isConnected {
            "Connect to Second Life to blacklist residents."
        } else {
            nil
        }
        let derenderBlacklistAction = WorldPickAvatarAction(
            kind: .derenderBlacklist,
            section: .moderationAndInfo,
            label: "Blacklist",
            l10nKey: "shell.ui.blacklist",
            systemImage: "eye.slash.fill",
            isEnabled: hasUuid && isConnected,
            isDestructive: true,
            disabledReason: blacklistDisabledReason,
            accessibilityIdentifier: "world_pick_blacklist_button"
        )

        return [
            profileAction,
            sendImAction,
            addFriendAction,
            offerTeleportAction,
            payAction,
            zoomInAction,
            toggleMuteAction,
            derenderAction,
            derenderBlacklistAction,
            textureRefreshAction,
            inspectAction,
        ]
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

    var canAlign: Bool {
        selectedLocalIds.count >= 2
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

    /// Resolves the ordered linkset parts (root first, then child prims sorted by `localId` ascending)
    /// containing `selectedLocalId`.
    ///
    /// Stops parent traversal at missing parents, cycles, or avatar roots (`isAvatar == true`) so worn
    /// attachments never traverse into the wearing avatar or sibling attachments.
    static func resolveLinksetParts(
        for selectedLocalId: Int64,
        in nodesByLocalId: [Int64: WorldLinksetPrimNode]
    ) -> [WorldLinksetPart] {
        guard selectedLocalId > 0,
              let selectedNode = nodesByLocalId[selectedLocalId],
              !selectedNode.isAvatar
        else {
            return []
        }

        // Traverse parentId chain up to the linkset root.
        var rootId = selectedLocalId
        var visitedAncestors: Set<Int64> = [selectedLocalId]
        while let current = nodesByLocalId[rootId], current.parentId > 0 {
            let parentId = current.parentId
            guard !visitedAncestors.contains(parentId),
                  let parent = nodesByLocalId[parentId],
                  !parent.isAvatar
            else {
                break
            }
            visitedAncestors.insert(parentId)
            rootId = parentId
        }

        guard let rootNode = nodesByLocalId[rootId] else {
            return []
        }

        // Build children adjacency for non-avatar prims so we can collect all descendants of `rootId`.
        var childrenByParent: [Int64: [WorldLinksetPrimNode]] = [:]
        for node in nodesByLocalId.values where !node.isAvatar && node.parentId > 0 {
            childrenByParent[node.parentId, default: []].append(node)
        }

        var collectedIds: Set<Int64> = [rootId]
        var queue: [Int64] = [rootId]
        var childNodes: [WorldLinksetPrimNode] = []
        while !queue.isEmpty {
            let parentId = queue.removeFirst()
            for child in childrenByParent[parentId] ?? [] {
                guard !collectedIds.contains(child.localId) else { continue }
                collectedIds.insert(child.localId)
                childNodes.append(child)
                queue.append(child.localId)
            }
        }

        childNodes.sort { $0.localId < $1.localId }

        var parts: [WorldLinksetPart] = [
            WorldLinksetPart(
                localId: rootNode.localId,
                name: normalizedPartName(rootNode),
                linkNumber: 1,
                isRoot: true
            ),
        ]
        parts.reserveCapacity(1 + childNodes.count)
        for (offset, child) in childNodes.enumerated() {
            parts.append(
                WorldLinksetPart(
                    localId: child.localId,
                    name: normalizedPartName(child),
                    linkNumber: offset + 2,
                    isRoot: false
                )
            )
        }
        return parts
    }

    /// Steps forward (`delta > 0`) or backward (`delta < 0`) with wrap-around across ordered linkset parts.
    /// Returns `nil` for empty or single-prim linksets.
    static func stepLinkedPart(
        in parts: [WorldLinksetPart],
        currentLocalId: Int64,
        delta: Int
    ) -> WorldLinksetPart? {
        guard parts.count > 1 else { return nil }
        guard let currentIndex = parts.firstIndex(where: { $0.localId == currentLocalId }) else {
            return parts.first
        }
        let count = parts.count
        let nextIndex = ((currentIndex + delta) % count + count) % count
        return parts[nextIndex]
    }

    private static func normalizedPartName(_ node: WorldLinksetPrimNode) -> String {
        let trimmed = node.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Prim \(node.localId)" : trimmed
    }
}

/// Lightweight prim node used by `WorldBuildSelectionState.resolveLinksetParts(for:in:)`.
struct WorldLinksetPrimNode: Equatable, Sendable {
    let localId: Int64
    let parentId: Int64
    let name: String
    let isAvatar: Bool
}

/// One ordered prim entry inside a resolved Second Life linkset (root is `linkNumber == 1`).
struct WorldLinksetPart: Identifiable, Equatable, Sendable {
    let localId: Int64
    let name: String
    let linkNumber: Int
    let isRoot: Bool

    var id: Int64 { localId }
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

// MARK: - CLICK_ACTION_IGNORE pick pass-through (mirror cycle 1035)

/// Minimal scene node for click-action inheritance. The caller
/// (single-window touch viewport pick/hover-equivalent) supplies
/// nodes from its scene store; this policy owns no scene state,
/// no rendering, and no entitlement or lifecycle behaviour.
public struct WorldClickActionNode: Equatable, Sendable {
    public let localId: Int64
    /// 0 = no parent, matching the wire/scene convention.
    public let parentId: Int64
    public let isAvatar: Bool
    public let clickAction: WorldClickAction

    public init(
        localId: Int64,
        parentId: Int64 = 0,
        isAvatar: Bool = false,
        clickAction: WorldClickAction = .touch
    ) {
        self.localId = localId
        self.parentId = parentId
        self.isAvatar = isAvatar
        self.clickAction = clickAction
    }
}

/// Android 2f96d54d parity: CLICK_ACTION_IGNORE prims are
/// pass-through for ordinary picks, selectable in build mode.
public enum WorldClickActionIgnorePolicy {
    /// Effective click action for `node`. Non-avatar prims with
    /// the default `.touch` action inherit the first non-`.touch`
    /// action from non-avatar linkset ancestors (at most 8 hops,
    /// stopping before a wearing/seated avatar parent). Avatars
    /// never inherit from a seat prim. A missing parent falls
    /// back to `fallbackRoot` only when it is a non-avatar node
    /// other than `node` itself.
    public static func resolveEffective(
        node: WorldClickActionNode,
        lookup: (Int64) -> WorldClickActionNode?,
        fallbackRoot: WorldClickActionNode? = nil
    ) -> WorldClickAction {
        if node.isAvatar || node.clickAction != .touch {
            return node.clickAction
        }
        var current = node
        var hops = 0
        while current.parentId != 0 && hops < 8 {
            hops += 1
            guard let parent = lookup(current.parentId) else {
                if let fallbackRoot, !fallbackRoot.isAvatar,
                   fallbackRoot.localId != node.localId {
                    return fallbackRoot.clickAction
                }
                return node.clickAction
            }
            if parent.isAvatar { break }
            if parent.clickAction != .touch {
                return parent.clickAction
            }
            current = parent
        }
        return node.clickAction
    }

    /// True when a pick candidate must be skipped before any
    /// candidate-cap accounting: pass-through enabled, prim is
    /// not an avatar, and its effective action is `.ignore`.
    /// `.disabled` never passes through.
    public static func shouldSkipInPick(
        node: WorldClickActionNode,
        lookup: (Int64) -> WorldClickActionNode?,
        ignoreClickActionIgnore: Bool,
        fallbackRoot: WorldClickActionNode? = nil
    ) -> Bool {
        ignoreClickActionIgnore && !node.isAvatar
            && resolveEffective(
                node: node, lookup: lookup, fallbackRoot: fallbackRoot
            ) == .ignore
    }

    /// Mode rule from Android's pick coordinator: ordinary
    /// touch pick/hover passes IGNORE prims through; build-mode
    /// selection (explicit, or implied by an active build pick
    /// filter) keeps them selectable so they can be edited.
    public static func ignoreClickActionIgnore(
        buildModeSelectionActive: Bool,
        hasBuildPickFilter: Bool
    ) -> Bool {
        !(buildModeSelectionActive || hasBuildPickFilter)
    }
}

// MARK: - Targeted Texture Refresh Collector

/// Pure-Swift collector that gathers non-local, fetchable texture UUIDs for a
/// targeted object/linkset, prim face, or avatar (including baked slots and
/// worn attachments) without clearing unrelated scene textures.
enum WorldTextureRefreshCollector {
    /// Filters a set of candidate texture UUIDs for targeted refresh:
    /// resolves BoM sentinels to `bakedBySlot` when available and excludes
    /// synthetic local textures, null/unset/invisible/blank sentinels, and
    /// unresolved BoM sentinels.
    static func filterRefreshableTextureIds(
        _ ids: Set<UUID>,
        bakedBySlot: [Int: UUID] = [:]
    ) -> Set<UUID> {
        var result = Set<UUID>()
        func add(_ id: UUID?) {
            guard let id else { return }
            if let slot = AvatarTextureSlots.bomUUIDToSlot[id] {
                if let baked = bakedBySlot[slot] {
                    add(baked)
                }
                return
            }
            guard !LocalTextureRegistry.isLocalTextureId(id),
                  !TextureFetcherNullIdPolicy.isNonFetchableTextureId(id),
                  !AvatarTextureSlots.isUnsetTexture(id),
                  !AvatarTextureSlots.isInvisibleTexture(id),
                  id != AvatarTextureSlots.blankId
            else {
                return
            }
            result.insert(id)
        }
        for id in ids {
            add(id)
        }
        return result
    }

    /// Collects refreshable texture UUIDs for a single prim face (when
    /// `faceIndex >= 0`) or for the prim's entire linkset (when `faceIndex` is
    /// `nil` or `< 0`).
    static func collectObjectTextureIds(
        targetLocalId: Int64,
        primsByLocalId: [Int64: WorldRenderPrim],
        faceIndex: Int? = nil,
        includeLinkset: Bool = true,
        bakedBySlot: [Int: UUID] = [:]
    ) -> Set<UUID> {
        guard let selected = primsByLocalId[targetLocalId] else {
            return []
        }

        if let faceIndex, faceIndex >= 0 {
            var candidates = Set<UUID>()
            if let face = selected.faceAppearances[faceIndex] {
                if let diffuse = face.textureId ?? selected.defaultTextureId {
                    candidates.insert(diffuse)
                }
                if let normal = face.normalTextureId {
                    candidates.insert(normal)
                }
                if let metallicRoughness = face.metallicRoughnessTextureId {
                    candidates.insert(metallicRoughness)
                }
                if let emissive = face.emissiveTextureId {
                    candidates.insert(emissive)
                }
            } else if let defaultTex = selected.defaultTextureId {
                candidates.insert(defaultTex)
            }
            return filterRefreshableTextureIds(candidates, bakedBySlot: bakedBySlot)
        }

        let members = includeLinkset
            ? linksetMembers(of: selected, in: primsByLocalId)
            : [selected]
        return collectTextures(from: members, bakedBySlot: bakedBySlot)
    }

    /// Collects refreshable texture UUIDs for an avatar, including all
    /// `bakedTextureIds` and every worn attachment (and its child prims).
    static func collectAvatarTextureIds(
        avatarLocalId: Int64? = nil,
        avatarId: UUID? = nil,
        primsByLocalId: [Int64: WorldRenderPrim],
        bakedTextureIds: [Int: UUID] = [:]
    ) -> Set<UUID> {
        var candidates = Set<UUID>(bakedTextureIds.values)
        let avatarPrim: WorldRenderPrim? = if let avatarLocalId, let prim = primsByLocalId[avatarLocalId] {
            prim
        } else if let avatarId {
            primsByLocalId.values.first { $0.isAvatar && $0.fullId == avatarId }
        } else {
            primsByLocalId.values.first { $0.isAvatar && $0.isSelfAvatar }
        }

        if let avatarPrim {
            let members = linksetMembers(of: avatarPrim, in: primsByLocalId)
            candidates.formUnion(rawTextures(from: members))
        }
        return filterRefreshableTextureIds(candidates, bakedBySlot: bakedTextureIds)
    }

    /// Collects refreshable texture UUIDs directly from a `TextureEntry` (used
    /// as a fallback in Build Studio when a prim is not in the live render map).
    static func collectTextureEntryIds(
        _ entry: TextureEntry,
        faceIndex: Int
    ) -> Set<UUID> {
        var candidates = Set<UUID>()
        if faceIndex >= 0 {
            candidates.insert(entry.face(faceIndex).textureId)
        } else {
            candidates.insert(entry.defaultFace.textureId)
            for face in entry.explicitFaces {
                candidates.insert(entry.face(face).textureId)
            }
        }
        return filterRefreshableTextureIds(candidates)
    }

    private static func linksetMembers(
        of selected: WorldRenderPrim,
        in primsByLocalId: [Int64: WorldRenderPrim]
    ) -> [WorldRenderPrim] {
        var policyPrims: [Int64: TextureRefreshPolicy.Prim] = [:]
        policyPrims.reserveCapacity(primsByLocalId.count)
        for (localId, prim) in primsByLocalId {
            policyPrims[localId] = TextureRefreshPolicy.Prim(
                localId: prim.localId,
                parentId: prim.parentId,
                isAvatar: prim.isAvatar
            )
        }
        let selectedNode = policyPrims[selected.localId] ?? TextureRefreshPolicy.Prim(
            localId: selected.localId,
            parentId: selected.parentId,
            isAvatar: selected.isAvatar
        )
        let rootNode = TextureRefreshPolicy.linksetRoot(of: selectedNode, in: policyPrims)
        guard let root = primsByLocalId[rootNode.localId] else {
            return [selected]
        }

        var childrenByParent: [Int64: [WorldRenderPrim]] = [:]
        for prim in primsByLocalId.values where prim.parentId != 0 {
            childrenByParent[prim.parentId, default: []].append(prim)
        }

        var members: [WorldRenderPrim] = []
        var frontier: [WorldRenderPrim] = [root]
        var seen: Set<Int64> = []
        while let next = frontier.popLast() {
            guard seen.insert(next.localId).inserted else { continue }
            members.append(next)
            if let children = childrenByParent[next.localId] {
                for child in children {
                    frontier.append(child)
                }
            }
        }
        return members
    }

    private static func collectTextures(
        from members: [WorldRenderPrim],
        bakedBySlot: [Int: UUID]
    ) -> Set<UUID> {
        filterRefreshableTextureIds(rawTextures(from: members), bakedBySlot: bakedBySlot)
    }

    private static func rawTextures(from members: [WorldRenderPrim]) -> Set<UUID> {
        var candidates = Set<UUID>()
        for prim in members {
            if let defaultTex = prim.defaultTextureId {
                candidates.insert(defaultTex)
            }
            if prim.sculptKind != .mesh, prim.sculptType != 5, let sculpt = prim.sculptAssetId {
                candidates.insert(sculpt)
            }
            if let lightTex = prim.lightImageParams?.texture {
                candidates.insert(lightTex)
            }
            for face in prim.faceAppearances.values {
                if let diffuse = face.textureId {
                    candidates.insert(diffuse)
                }
                if let normal = face.normalTextureId {
                    candidates.insert(normal)
                }
                if let metallicRoughness = face.metallicRoughnessTextureId {
                    candidates.insert(metallicRoughness)
                }
                if let emissive = face.emissiveTextureId {
                    candidates.insert(emissive)
                }
            }
        }
        return candidates
    }
}
