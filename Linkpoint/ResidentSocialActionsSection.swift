// ResidentSocialActionsSection.swift — Shared accessible SwiftUI component
// for resident social actions (Offer Teleport, Request Teleport, Add/Remove
// Friend, Friend Permissions, and Mute/Unmute).
//
// Embedded in ResidentProfileSheet, FriendsScreenView,
// and AppContentDispatcher.RadarResidentActionSheet.

import SwiftUI

struct ResidentSocialActionsSection: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore

    let residentId: UUID
    let residentName: String
    var isSelf: Bool = false
    var onActionCompleted: ((SocialActionResult) -> Void)?

    @State private var statusMessage: String?
    @State private var pendingDestructive: SocialDestructiveAction?
    @State private var showingPermissions = false
    @State private var showingGroupInvitePicker = false
    @State private var abuseReportPrefill: AbuseReportPrefill?

    private var isConnected: Bool {
        socialChatStore.isSessionConnected
    }

    private var isFriend: Bool {
        socialChatStore.isFriend(residentId)
    }

    private var isMuted: Bool {
        socialChatStore.isResidentMuted(residentId, name: residentName)
    }

    private var currentRightsMask: Int {
        socialChatStore.friendRightsGiven(for: residentId)
    }

    private var currentRightsHasMask: Int {
        socialChatStore.friendRightsHas(for: residentId)
    }

    private var resolvedName: String {
        let trimmed = residentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? residentId.uuidString : trimmed
    }

    var body: some View {
        if !isSelf {
            VStack(alignment: .leading, spacing: 10) {
                if !isConnected {
                    Text(LocalizedStringKey("social.actions.offline_notice"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("social_actions_offline_notice")
                }

                if let statusMessage {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("social_actions_status_banner")
                        .linkpointPoliteStatus(statusMessage)
                }

                Button {
                    dispatch(socialChatStore.offerTeleport(toId: residentId, name: resolvedName))
                } label: {
                    Label(L10n.Profile.offerTeleport.key, systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!isConnected)
                .accessibilityLabel(L10n.Shell.Ui.offerTeleportTo.formatted(in: locale, ["v1": "\(resolvedName)"]))
                .accessibilityIdentifier("social_action_offer_teleport")

                if socialChatStore.supportsTeleportRequest {
                    Button {
                        dispatch(socialChatStore.requestTeleport(toId: residentId, name: resolvedName))
                    } label: {
                        Label(L10n.Shell.Ui.requestTeleport.key, systemImage: "location.fill.viewfinder")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!socialChatStore.canRequestTeleport)
                    .accessibilityLabel(L10n.Shell.Ui.requestTeleportFrom.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_request_teleport")
                }

                if isFriend {
                    Button {
                        showingPermissions.toggle()
                    } label: {
                        Label(
                            showingPermissions ? "Hide Friend Permissions" : "Friend Permissions",
                            systemImage: "person.badge.key.fill"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Ui.manageFriendPermissionsFor.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_friend_permissions")

                    if showingPermissions {
                        friendPermissionsControls
                    }

                    Button(role: .destructive) {
                        pendingDestructive = .removeFriend(id: residentId, name: resolvedName)
                    } label: {
                        Label(L10n.Shell.Ui.removeFriend.key, systemImage: "person.badge.minus")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected)
                    .accessibilityLabel(L10n.Shell.Ui.removeFromFriends.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_remove_friend")
                } else {
                    Button {
                        dispatch(socialChatStore.offerFriendship(toId: residentId, name: resolvedName))
                    } label: {
                        Label(L10n.Chrome.addFriend.key, systemImage: "person.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected)
                    .accessibilityLabel(L10n.Shell.Ui.addAsAFriend.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_add_friend")
                }

                if !socialChatStore.invitableGroups.isEmpty {
                    Button {
                        showingGroupInvitePicker = true
                    } label: {
                        Label(L10n.Shell.Groups.inviteToGroup.key, systemImage: "person.3.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected)
                    .accessibilityLabel(
                        L10n.Shell.Groups.inviteToGroupA11y.formatted(in: locale, values: ["name": resolvedName])
                    )
                    .accessibilityIdentifier("social_action_invite_to_group")
                }

                if isMuted {
                    Button {
                        dispatch(socialChatStore.unmuteResident(agentId: residentId, name: resolvedName))
                    } label: {
                        Label(L10n.Shell.Ui.unmuteResident.key, systemImage: "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected)
                    .accessibilityLabel(L10n.Shell.Ui.unmute2.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_unmute")
                } else {
                    Button(role: .destructive) {
                        pendingDestructive = .muteResident(id: residentId, name: resolvedName)
                    } label: {
                        Label(L10n.Shell.Ui.muteResident.key, systemImage: "speaker.slash.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!isConnected)
                    .accessibilityLabel(L10n.Shell.Ui.mute.formatted(in: locale, ["v1": "\(resolvedName)"]))
                    .accessibilityIdentifier("social_action_mute")
                }

                Button(role: .destructive) {
                    let snapshot = teleportStore.minimapSnapshot
                    let coordinates = snapshot?.selfPosition.map {
                        AbuseReportCoordinates(x: $0.x, y: $0.y, z: $0.z)
                    }
                    abuseReportPrefill = AbuseReportPrefill(
                        source: .profile,
                        abuserName: resolvedName,
                        abuserId: residentId,
                        regionName: snapshot?.regionName ?? "",
                        coordinates: coordinates
                    )
                } label: {
                    Label(L10n.Shell.AbuseReport.reportAbuse.key, systemImage: "exclamationmark.shield")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(
                    L10n.Shell.AbuseReport.reportAbuseForA11y.formatted(
                        in: locale,
                        values: ["name": resolvedName]
                    )
                )
                .accessibilityIdentifier("social_action_report_abuse")
            }
            .accessibilityIdentifier("resident_social_actions_section")
            .sheet(isPresented: $showingGroupInvitePicker) {
                ResidentGroupInvitePickerSheet(
                    residentId: residentId,
                    residentName: resolvedName
                ) { outcome in
                    statusMessage = outcome.message
                }
            }
            .sheet(item: $abuseReportPrefill) { prefill in
                AbuseReportSheetView(prefill: prefill) { confirmation in
                    statusMessage = confirmation
                }
            }
            .confirmationDialog(
                confirmationSpec?.title ?? "",
                isPresented: Binding(
                    get: { pendingDestructive != nil },
                    set: { isPresented in
                        if !isPresented { pendingDestructive = nil }
                    }
                ),
                titleVisibility: .visible
            ) {
                if let action = pendingDestructive, let spec = confirmationSpec {
                    Button(spec.confirmLabel, role: .destructive) {
                        pendingDestructive = nil
                        switch action {
                        case .removeFriend(let id, let name):
                            dispatch(socialChatStore.terminateFriendship(friendId: id, name: name))
                        case .muteResident(let id, let name):
                            dispatch(socialChatStore.muteResident(agentId: id, name: name))
                        case .grantModifyObjects(let id, _):
                            let updated = RadarFriendRights.toggling(
                                RadarFriendRights.modify,
                                enabled: true,
                                in: socialChatStore.friendRightsGiven(for: id)
                            )
                            dispatch(socialChatStore.grantUserRights(friendId: id, rightsMask: updated))
                        }
                    }
                    .accessibilityIdentifier(spec.confirmAccessibilityId)

                    Button(L10n.Common.cancel.key, role: .cancel) {
                        pendingDestructive = nil
                    }
                    .accessibilityIdentifier(spec.dismissAccessibilityId)
                }
            } message: {
                if let spec = confirmationSpec {
                    Text(spec.message)
                }
            }
        }
    }

    private var confirmationSpec: ConfirmDestructiveSpec? {
        guard let pendingDestructive else { return nil }
        return SocialDestructiveConfirmationPolicy.spec(for: pendingDestructive)
    }

    private var friendPermissionsControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            AccessibleSwitchRow(
                title: L10n.Shell.Ui.seeOnlineStatus.localized(in: locale),
                isOn: rightBinding(for: RadarFriendRights.online),
                summary: "Allow \(resolvedName) to see when you are online.",
                enabled: isConnected,
                accessibilityLabelOverride: "Allow \(resolvedName) to see online status",
                accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "social_perm_online",
                        personId: residentId.uuidString) ?? ""
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Ui.seeOnMap.localized(in: locale),
                isOn: rightBinding(for: RadarFriendRights.map),
                summary: "Allow \(resolvedName) to locate you on the world map.",
                enabled: isConnected,
                accessibilityLabelOverride: "Allow \(resolvedName) to see you on the map",
                accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "social_perm_map",
                        personId: residentId.uuidString) ?? ""
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Ui.modifyMyObjects.localized(in: locale),
                isOn: rightBinding(for: RadarFriendRights.modify),
                summary: "Allow \(resolvedName) to edit, delete, or take your objects.",
                enabled: isConnected,
                accessibilityLabelOverride: "Allow \(resolvedName) to modify your objects",
                accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "social_perm_modify",
                        personId: residentId.uuidString) ?? ""
            )

            Divider()
                .padding(.vertical, 2)

            receivedPermissionsSection(
                rightsHasMask: currentRightsHasMask,
                residentId: residentId,
                residentName: resolvedName
            )
        }
        .padding(10)
        .linkpointCardSurface(cornerRole: .small)
        .accessibilityIdentifier("social_friend_permissions_panel")
    }

    private func receivedPermissionsSection(
        rightsHasMask: Int,
        residentId: UUID,
        residentName: String
    ) -> some View {
        let canSeeOnMap = RadarFriendRights.has(RadarFriendRights.map, in: rightsHasMask)
        let canModifyObjects = RadarFriendRights.has(RadarFriendRights.modify, in: rightsHasMask)
        let mapTitle = L10n.Shell.Ui.seeOnMap.localized(in: locale)
        let modifyTitle = L10n.Shell.Ui.modifyMyObjects.localized(in: locale)

        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(residentName) grants you")
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            receivedPermissionRow(
                icon: canSeeOnMap ? "mappin.and.ellipse" : "mappin.slash",
                title: mapTitle,
                isGranted: canSeeOnMap,
                a11yLabel: "\(residentName) grants you: \(mapTitle)",
                identifier: "social_perm_has_map_\(residentId.uuidString)"
            )

            receivedPermissionRow(
                icon: canModifyObjects ? "hammer.fill" : "hammer",
                title: modifyTitle,
                isGranted: canModifyObjects,
                a11yLabel: "\(residentName) grants you: \(modifyTitle)",
                identifier: "social_perm_has_modify_\(residentId.uuidString)"
            )
        }
    }

    private func receivedPermissionRow(
        icon: String,
        title: String,
        isGranted: Bool,
        a11yLabel: String,
        identifier: String
    ) -> some View {
        let statusText = isGranted ? "Granted" : "Not granted"
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(isGranted ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .linkpointFont(.subheadline)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(verbatim: statusText)
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(isGranted ? Color.accentColor : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(statusText)
        .accessibilityIdentifier(identifier)
    }

    private func rightBinding(for bit: Int) -> Binding<Bool> {
        Binding(
            get: { RadarFriendRights.has(bit, in: currentRightsMask) },
            set: { enabled in
                if RadarFriendRights.requiresConfirmation(toggling: bit, enabled: enabled) {
                    pendingDestructive = .grantModifyObjects(id: residentId, name: resolvedName)
                    return
                }
                let updated = RadarFriendRights.toggling(bit, enabled: enabled, in: currentRightsMask)
                dispatch(socialChatStore.grantUserRights(friendId: residentId, rightsMask: updated))
            }
        )
    }

    private func dispatch(_ result: SocialActionResult) {
        statusMessage = result.statusMessage
        onActionCompleted?(result)
    }
}

/// Compact 48pt social actions menu for People / Friends list rows, sharing
/// the same `SocialChatStore` gateway and destructive confirmation policy.
struct ResidentSocialQuickMenu: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ContactSetsStore.self) private var contactSetsStore

    let residentId: UUID
    let residentName: String

    @State private var pendingDestructive: SocialDestructiveAction?
    @State private var showingPermissionsSheet = false
    @State private var showingGroupInvitePicker = false
    @State private var showingContactSetPicker = false
    @State private var showingAliasEditor = false
    @State private var lastAnnouncement: String?

    private var isConnected: Bool {
        socialChatStore.isSessionConnected
    }

    private var isFriend: Bool {
        socialChatStore.isFriend(residentId)
    }

    private var isMuted: Bool {
        socialChatStore.isResidentMuted(residentId, name: residentName)
    }

    private var resolvedName: String {
        let trimmed = residentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? residentId.uuidString : trimmed
    }

    private var confirmationSpec: ConfirmDestructiveSpec? {
        guard let pendingDestructive else { return nil }
        return SocialDestructiveConfirmationPolicy.spec(for: pendingDestructive)
    }

    var body: some View {
        Menu {
            Button {
                let res = socialChatStore.offerTeleport(toId: residentId, name: resolvedName)
                lastAnnouncement = res.statusMessage
            } label: {
                Label(L10n.Profile.offerTeleport.key, systemImage: "paperplane.fill")
            }
            .disabled(!isConnected)

            if socialChatStore.supportsTeleportRequest {
                Button {
                    let res = socialChatStore.requestTeleport(toId: residentId, name: resolvedName)
                    lastAnnouncement = res.statusMessage
                } label: {
                    Label(L10n.Shell.Ui.requestTeleport.key, systemImage: "location.fill.viewfinder")
                }
                .disabled(!socialChatStore.canRequestTeleport)
            }

            if isFriend {
                Button {
                    showingPermissionsSheet = true
                } label: {
                    let permissionsTitle = L10n.Shell.Ui.manageFriendPermissionsFor.formatted(in: locale, ["v1": resolvedName])
                    Label {
                        Text(verbatim: permissionsTitle)
                    } icon: {
                        Image(systemName: "person.badge.key.fill")
                    }
                }
                .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.personIdentifier(
                        prefix: "resident_social_menu_permissions",
                        personId: residentId.uuidString) ?? "")

                Button(role: .destructive) {
                    pendingDestructive = .removeFriend(id: residentId, name: resolvedName)
                } label: {
                    Label(L10n.Shell.Ui.removeFriend.key, systemImage: "person.badge.minus")
                }
                .disabled(!isConnected)
            } else {
                Button {
                    let res = socialChatStore.offerFriendship(toId: residentId, name: resolvedName)
                    lastAnnouncement = res.statusMessage
                } label: {
                    Label(L10n.Chrome.addFriend.key, systemImage: "person.badge.plus")
                }
                .disabled(!isConnected)
            }

            if !socialChatStore.invitableGroups.isEmpty {
                Button {
                    showingGroupInvitePicker = true
                } label: {
                    Label(L10n.Shell.Groups.inviteToGroup.key, systemImage: "person.3.fill")
                }
                .disabled(!isConnected)
            }

            Button {
                showingContactSetPicker = true
            } label: {
                Label(L10n.Shell.Contacts.addToContactSet.key, systemImage: "tag.fill")
            }

            Button {
                showingAliasEditor = true
            } label: {
                Label(
                    contactSetsStore.alias(for: residentId) == nil ? "Set Alias" : "Edit Alias",
                    systemImage: "person.text.rectangle"
                )
            }

            if isMuted {
                Button {
                    let res = socialChatStore.unmuteResident(agentId: residentId, name: resolvedName)
                    lastAnnouncement = res.statusMessage
                } label: {
                    Label(L10n.Shell.Ui.unmuteResident.key, systemImage: "speaker.wave.2.fill")
                }
                .disabled(!isConnected)
            } else {
                Button(role: .destructive) {
                    pendingDestructive = .muteResident(id: residentId, name: resolvedName)
                } label: {
                    Label(L10n.Shell.Ui.muteResident.key, systemImage: "speaker.slash.fill")
                }
                .disabled(!isConnected)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 48, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(L10n.Shell.Ui.socialActionsFor.formatted(in: locale, ["v1": "\(resolvedName)"]))
        .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.personIdentifier(
                        prefix: "resident_social_menu",
                        personId: residentId.uuidString) ?? "")
        .linkpointPoliteStatus(lastAnnouncement)
        .sheet(isPresented: $showingPermissionsSheet) {
            ResidentFriendPermissionsSheet(
                residentId: residentId,
                residentName: resolvedName
            ) { result in
                lastAnnouncement = result.statusMessage
            }
        }
        .sheet(isPresented: $showingGroupInvitePicker) {
            ResidentGroupInvitePickerSheet(
                residentId: residentId,
                residentName: resolvedName
            ) { outcome in
                lastAnnouncement = outcome.message
            }
        }
        .sheet(isPresented: $showingContactSetPicker) {
            ResidentContactSetPickerSheet(
                residentId: residentId,
                residentName: resolvedName
            )
        }
        .sheet(isPresented: $showingAliasEditor) {
            ResidentAliasEditorSheet(
                residentId: residentId,
                residentName: resolvedName
            )
        }
        .confirmationDialog(
            confirmationSpec?.title ?? "",
            isPresented: Binding(
                get: { pendingDestructive != nil },
                set: { isPresented in
                    if !isPresented { pendingDestructive = nil }
                }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingDestructive, let spec = confirmationSpec {
                Button(spec.confirmLabel, role: .destructive) {
                    pendingDestructive = nil
                    switch action {
                    case .removeFriend(let id, let name):
                        lastAnnouncement = socialChatStore.terminateFriendship(friendId: id, name: name).statusMessage
                    case .muteResident(let id, let name):
                        lastAnnouncement = socialChatStore.muteResident(agentId: id, name: name).statusMessage
                    case .grantModifyObjects(let id, _):
                        let updated = RadarFriendRights.toggling(
                            RadarFriendRights.modify,
                            enabled: true,
                            in: socialChatStore.friendRightsGiven(for: id)
                        )
                        lastAnnouncement = socialChatStore.grantUserRights(friendId: id, rightsMask: updated).statusMessage
                    }
                }
                .accessibilityIdentifier(spec.confirmAccessibilityId)

                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingDestructive = nil
                }
                .accessibilityIdentifier(spec.dismissAccessibilityId)
            }
        } message: {
            if let spec = confirmationSpec {
                Text(spec.message)
            }
        }
    }
}

/// Modal sheet presented from `ResidentSocialQuickMenu` to view and edit
/// granted friend permissions and inspect received permissions.
private struct ResidentFriendPermissionsSheet: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore

    let residentId: UUID
    let residentName: String
    var onActionCompleted: ((SocialActionResult) -> Void)?

    @State private var statusMessage: String?
    @State private var pendingDestructive: SocialDestructiveAction?

    private var isConnected: Bool {
        socialChatStore.isSessionConnected
    }

    private var currentRightsMask: Int {
        socialChatStore.friendRightsGiven(for: residentId)
    }

    private var currentRightsHasMask: Int {
        socialChatStore.friendRightsHas(for: residentId)
    }

    private var confirmationSpec: ConfirmDestructiveSpec? {
        guard let pendingDestructive else { return nil }
        return SocialDestructiveConfirmationPolicy.spec(for: pendingDestructive)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !isConnected {
                    Text(LocalizedStringKey("social.actions.offline_notice"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let statusMessage {
                    Text(verbatim: statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .linkpointPoliteStatus(statusMessage)
                }

                VStack(alignment: .leading, spacing: 6) {
                    AccessibleSwitchRow(
                        title: L10n.Shell.Ui.seeOnlineStatus.localized(in: locale),
                        isOn: rightBinding(for: RadarFriendRights.online),
                        summary: "Allow \(residentName) to see when you are online.",
                        enabled: isConnected,
                        accessibilityLabelOverride: "Allow \(residentName) to see online status",
                        accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "quick_perm_online",
                        personId: residentId.uuidString) ?? ""
                    )

                    AccessibleSwitchRow(
                        title: L10n.Shell.Ui.seeOnMap.localized(in: locale),
                        isOn: rightBinding(for: RadarFriendRights.map),
                        summary: "Allow \(residentName) to locate you on the world map.",
                        enabled: isConnected,
                        accessibilityLabelOverride: "Allow \(residentName) to see you on the map",
                        accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "quick_perm_map",
                        personId: residentId.uuidString) ?? ""
                    )

                    AccessibleSwitchRow(
                        title: L10n.Shell.Ui.modifyMyObjects.localized(in: locale),
                        isOn: rightBinding(for: RadarFriendRights.modify),
                        summary: "Allow \(residentName) to edit, delete, or take your objects.",
                        enabled: isConnected,
                        accessibilityLabelOverride: "Allow \(residentName) to modify your objects",
                        accessibilityIdentifier: GroupRowAccessibilityPolicy
                    .personIdentifier(
                        prefix: "quick_perm_modify",
                        personId: residentId.uuidString) ?? ""
                    )

                    Divider()
                        .padding(.vertical, 2)

                    receivedSection
                }
                .padding(10)
                .linkpointCardSurface(cornerRole: .small)
            }
            .padding(16)
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.manageFriendPermissionsFor.formatted(in: locale, ["v1": residentName]),
            embeddedInNavigationStack: true,
            showsDismissButton: true
        )
        .accessibilityIdentifier("resident_friend_permissions_sheet")
        .confirmationDialog(
            confirmationSpec?.title ?? "",
            isPresented: Binding(
                get: { pendingDestructive != nil },
                set: { isPresented in
                    if !isPresented { pendingDestructive = nil }
                }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingDestructive, let spec = confirmationSpec {
                Button(spec.confirmLabel, role: .destructive) {
                    pendingDestructive = nil
                    if case .grantModifyObjects(let id, _) = action {
                        let updated = RadarFriendRights.toggling(
                            RadarFriendRights.modify,
                            enabled: true,
                            in: socialChatStore.friendRightsGiven(for: id)
                        )
                        dispatch(socialChatStore.grantUserRights(friendId: id, rightsMask: updated))
                    }
                }
                .accessibilityIdentifier(spec.confirmAccessibilityId)

                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingDestructive = nil
                }
                .accessibilityIdentifier(spec.dismissAccessibilityId)
            }
        } message: {
            if let spec = confirmationSpec {
                Text(verbatim: spec.message)
            }
        }
    }

    private var receivedSection: some View {
        let canSeeOnMap = RadarFriendRights.has(RadarFriendRights.map, in: currentRightsHasMask)
        let canModifyObjects = RadarFriendRights.has(RadarFriendRights.modify, in: currentRightsHasMask)
        let mapTitle = L10n.Shell.Ui.seeOnMap.localized(in: locale)
        let modifyTitle = L10n.Shell.Ui.modifyMyObjects.localized(in: locale)

        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(residentName) grants you")
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)

            receivedRow(
                icon: canSeeOnMap ? "mappin.and.ellipse" : "mappin.slash",
                title: mapTitle,
                isGranted: canSeeOnMap,
                a11yLabel: "\(residentName) grants you: \(mapTitle)",
                identifier: "quick_perm_has_map_\(residentId.uuidString)"
            )

            receivedRow(
                icon: canModifyObjects ? "hammer.fill" : "hammer",
                title: modifyTitle,
                isGranted: canModifyObjects,
                a11yLabel: "\(residentName) grants you: \(modifyTitle)",
                identifier: "quick_perm_has_modify_\(residentId.uuidString)"
            )
        }
    }

    private func receivedRow(
        icon: String,
        title: String,
        isGranted: Bool,
        a11yLabel: String,
        identifier: String
    ) -> some View {
        let statusText = isGranted ? "Granted" : "Not granted"
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(isGranted ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .linkpointFont(.subheadline)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Text(verbatim: statusText)
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(isGranted ? Color.accentColor : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(statusText)
        .accessibilityIdentifier(identifier)
    }

    private func rightBinding(for bit: Int) -> Binding<Bool> {
        Binding(
            get: { RadarFriendRights.has(bit, in: currentRightsMask) },
            set: { enabled in
                if RadarFriendRights.requiresConfirmation(toggling: bit, enabled: enabled) {
                    pendingDestructive = .grantModifyObjects(id: residentId, name: residentName)
                    return
                }
                let updated = RadarFriendRights.toggling(bit, enabled: enabled, in: currentRightsMask)
                dispatch(socialChatStore.grantUserRights(friendId: residentId, rightsMask: updated))
            }
        )
    }

    private func dispatch(_ result: SocialActionResult) {
        statusMessage = result.statusMessage
        onActionCompleted?(result)
    }
}
