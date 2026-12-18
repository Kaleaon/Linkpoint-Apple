// WorldPickActionPolicy.swift — Pure-Swift resolution helpers for 3D viewport
// pick actions (object vs. avatar inspection and L$ payment) and RLVa audit
// snapshot projection. Compiled into `LinkpointCore` for fast unit testing.

import Foundation

// MARK: - 3D Viewport Pick Action Resolution

/// Social and session context used to resolve avatar-specific 3D pick actions.
struct WorldPickAvatarContext: Equatable, Sendable {
    let signedInAgentId: UUID?
    let isFriend: Bool
    let isMuted: Bool
    let isConnected: Bool

    init(
        signedInAgentId: UUID? = nil,
        isFriend: Bool = false,
        isMuted: Bool = false,
        isConnected: Bool = true
    ) {
        self.signedInAgentId = signedInAgentId
        self.isFriend = isFriend
        self.isMuted = isMuted
        self.isConnected = isConnected
    }
}

/// Typed action kinds exposed for a picked avatar in touch cards and macOS menus.
enum WorldPickAvatarActionKind: String, CaseIterable, Equatable, Sendable {
    case profile
    case sendIm
    case addFriend
    case offerTeleport
    case pay
    case zoomIn
    case toggleMute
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
    let avatarId: UUID?
    let isSelfAvatar: Bool
    let avatarActions: [WorldPickAvatarAction]
}

enum WorldPickActionResolver {
    /// Resolves `TextModeObject`, optional `PaymentTarget`, and visible action
    /// affordances for a 3D viewport `WorldPickResult`.
    ///
    /// - Object picks show Touch, Inspect, Build, and Pay L$ (when UUID resolves).
    /// - Avatar picks omit Touch, Sit, and Build, route Pay L$ to `.resident` (for other residents),
    ///   and expose a unified ordered list of social, camera, commerce, and moderation actions.
    static func resolve(
        pick: WorldPickResult,
        nearbyObjects: [TextModeObject],
        avatarContext: WorldPickAvatarContext = WorldPickAvatarContext()
    ) -> WorldPickResolvedActions {
        let matched = nearbyObjects.first { $0.localId == pick.localId }
        let isAvatar = pick.isAvatar || (matched?.isAvatar ?? false)
        let resolvedUuid = pick.fullId ?? matched?.fullId.flatMap(UUID.init(uuidString:))
        let resolvedFullIdString = resolvedUuid?.uuidString ?? matched?.fullId

        let resolvedObject = TextModeObject(
            localId: pick.localId,
            fullId: resolvedFullIdString,
            isAvatar: isAvatar,
            isAnimeshRoot: pick.isAnimesh || (matched?.isAnimeshRoot ?? false)
        )

        let isSelfAvatar = isAvatar
            && resolvedUuid != nil
            && avatarContext.signedInAgentId != nil
            && resolvedUuid == avatarContext.signedInAgentId

        let paymentTarget: PaymentTarget?
        if let uuid = resolvedUuid {
            if isAvatar {
                paymentTarget = isSelfAvatar ? nil : .resident(id: uuid, name: pick.label)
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
            return [profileAction, zoomInAction, inspectAction]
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

        return [
            profileAction,
            sendImAction,
            addFriendAction,
            offerTeleportAction,
            payAction,
            zoomInAction,
            toggleMuteAction,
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
