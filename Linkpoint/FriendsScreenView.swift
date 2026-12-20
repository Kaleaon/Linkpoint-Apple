// Linkpoint for iOS — Unified People / Friends directory (`FriendsScreenView`).
//
// Displays typed Friends (Online / Offline) and Nearby resident lists
// backed by `SocialChatStore.friendsList` and
// `SocialChatStore.nearbyResidents` with case-insensitive `FriendsDirectory`
// filtering, nearby Friend badges, and 2-second live refreshes. Tapping
// any resident opens `ResidentProfileSheet`; the message button launches
// a 1-to-1 IM.

import SwiftUI

enum PeopleSegment: String, CaseIterable, Identifiable {
    case friends = "Friends"
    case nearby = "Nearby"

    var id: String { rawValue }
}

struct FriendsScreenView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    var embeddedInNavigationStack: Bool = true
    var showsNotificationBell: Bool = true
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(ContactSetsStore.self) private var contactSetsStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @State private var segment: PeopleSegment = .friends
    @State private var searchText = ""
    @State private var selectedSetId: UUID?
    @State private var showingCreateSetSheet = false
    @State private var editingSet: ContactSet?
    @State private var pendingBatchTeleport: ContactSetBatchTeleportPlan?
    @State private var batchTeleportFeedback: String?
    @State private var pendingPermissionConfirm: SocialDestructiveAction?
    @State private var permissionFeedback: String?

    private var permissionConfirmationSpec: ConfirmDestructiveSpec? {
        guard let pendingPermissionConfirm else { return nil }
        return SocialDestructiveConfirmationPolicy.spec(for: pendingPermissionConfirm)
    }

    private var activeContactSet: ContactSet? {
        guard let selectedSetId else { return nil }
        return contactSetsStore.set(id: selectedSetId)
    }

    /// `@shownames=n` live value (mirror c776, same gate as
    /// MinimapView s1485); root injects the commerce store.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    private var filteredFriends: [FriendRow] {
        ContactSetsPolicy.filterFriends(
            socialChatStore.friendsList,
            query: searchText,
            set: activeContactSet,
            aliases: contactSetsStore.aliases
        )
    }

    private var onlineFriends: [FriendRow] {
        filteredFriends.filter(\.online)
    }

    private var offlineFriends: [FriendRow] {
        filteredFriends.filter { !$0.online }
    }

    private var filteredNearby: [NearbyResidentRow] {
        ContactSetsPolicy.filterNearby(
            socialChatStore.nearbyResidents,
            query: searchText,
            set: activeContactSet,
            aliases: contactSetsStore.aliases
        )
    }

    var body: some View {
        friendsContent
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.people,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
            .accessibilityIdentifier("friends_screen_view")
            .onAppear {
                refreshFeeds()
            }
            .sheet(isPresented: $showingCreateSetSheet) {
                ContactSetEditorSheet(existingSet: nil) { name, hex in
                    if let created = contactSetsStore.createSet(name: name, colorHex: hex) {
                        selectedSetId = created.id
                    }
                }
            }
            .sheet(item: $editingSet) { set in
                ContactSetEditorSheet(
                    existingSet: set,
                    onSave: { name, hex in
                        contactSetsStore.renameSet(id: set.id, name: name)
                        contactSetsStore.recolorSet(id: set.id, colorHex: hex)
                    },
                    onDelete: {
                        contactSetsStore.deleteSet(id: set.id)
                        if selectedSetId == set.id {
                            selectedSetId = nil
                        }
                    }
                )
            }
            .confirmationDialog(
                L10n.Shell.Contacts.offerTeleportOnlineTitle.key,
                isPresented: Binding(
                    get: { pendingBatchTeleport != nil },
                    set: { isPresented in
                        if !isPresented { pendingBatchTeleport = nil }
                    }
                ),
                titleVisibility: .visible
            ) {
                if let plan = pendingBatchTeleport {
                    Button(
                        L10n.Shell.Contacts.sendTeleportOffersCount.formatted(
                            in: locale,
                            values: ["count": "\(plan.count)"]
                        )
                    ) {
                        dispatchBatchTeleport(plan)
                        pendingBatchTeleport = nil
                    }
                    .accessibilityIdentifier("contact_set_confirm_batch_teleport")
                    Button(L10n.Common.cancel.key, role: .cancel) {
                        pendingBatchTeleport = nil
                    }
                }
            } message: {
                if let plan = pendingBatchTeleport {
                    if plan.requiresLargeSetWarning {
                        Text(verbatim: "This set has \(plan.count) online friends (more than \(ContactSetBatchTeleportPlan.spamWarningThreshold)). Sending many teleport offers at once may be perceived as spam. Continue?")
                    } else {
                        Text(verbatim: "Send a teleport offer to \(plan.count) online friend\(plan.count == 1 ? "" : "s") in \"\(plan.setName)\"?")
                    }
                }
            }
            .linkpointPoliteStatus(batchTeleportFeedback)
            .linkpointPoliteStatus(permissionFeedback)
            .confirmationDialog(
                permissionConfirmationSpec?.title ?? "",
                isPresented: Binding(
                    get: { pendingPermissionConfirm != nil },
                    set: { isPresented in
                        if !isPresented { pendingPermissionConfirm = nil }
                    }
                ),
                titleVisibility: .visible
            ) {
                if let action = pendingPermissionConfirm, let spec = permissionConfirmationSpec {
                    Button(spec.confirmLabel, role: .destructive) {
                        pendingPermissionConfirm = nil
                        if case .grantModifyObjects(let id, _) = action {
                            let updated = RadarFriendRights.toggling(
                                RadarFriendRights.modify,
                                enabled: true,
                                in: socialChatStore.friendRightsGiven(for: id)
                            )
                            let result = socialChatStore.grantUserRights(friendId: id, rightsMask: updated)
                            permissionFeedback = result.statusMessage
                        }
                    }
                    .accessibilityIdentifier(spec.confirmAccessibilityId)

                    Button(L10n.Common.cancel.key, role: .cancel) {
                        pendingPermissionConfirm = nil
                    }
                    .accessibilityIdentifier(spec.dismissAccessibilityId)
                }
            } message: {
                if let spec = permissionConfirmationSpec {
                    Text(verbatim: spec.message)
                }
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { break }
                    refreshFeeds()
                }
            }
    }

    private var friendsContent: some View {
        VStack(spacing: 0) {
            // c638 (Android #853): in a narrow docked panel the segmented
            // Picker beside the bell truncates its labels. Side-by-side
            // only when it fits; otherwise the bell takes its own
            // trailing row and the Picker gets the full panel width so
            // segment labels stay whole. Panel width, not window width.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    peopleSegmentPicker
                    if showsNotificationBell {
                        NotificationBellButton()
                    }
                }
                VStack(alignment: .trailing, spacing: 8) {
                    if showsNotificationBell {
                        NotificationBellButton()
                    }
                    peopleSegmentPicker
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(L10n.Shell.Ui.filterResidents.key, text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("people_search_field")
                if !searchText.isEmpty {
                    Button(L10n.Common.clear.key) {
                        searchText = ""
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Inventory.clearSearch.key)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            ContactSetFilterBar(
                sets: contactSetsStore.sets,
                selectedSetId: $selectedSetId,
                onCreateSet: { showingCreateSetSheet = true }
            )

            if let activeSet = activeContactSet {
                let plan = ContactSetsPolicy.batchTeleportPlan(
                    forSet: activeSet,
                    friends: socialChatStore.friendsList,
                    excluding: lifecycleStore.selfId
                )
                ContactSetActiveHeaderBar(
                    set: activeSet,
                    onlineFriendCount: plan.count,
                    isConnected: socialChatStore.isSessionConnected,
                    onOfferTeleport: {
                        guard plan.count > 0 else { return }
                        pendingBatchTeleport = plan
                    },
                    onEditSet: { editingSet = activeSet }
                )
            }

            if let feedback = batchTeleportFeedback, !feedback.isEmpty {
                HStack(spacing: 8) {
                    Text(verbatim: feedback)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button(L10n.Common.dismiss.key) {
                        batchTeleportFeedback = nil
                    }
                    .linkpointFont(.footnote)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }

            Divider()

            switch segment {
            case .friends:
                friendsListView
            case .nearby:
                nearbyListView
            }
        }
    }

    private var peopleSegmentPicker: some View {
        Picker(L10n.Shell.Ui.peopleSection.key, selection: $segment) {
            Text(AppLocalization.string("people.segment.friends_count", locale: locale, placeholders: ["count": "\(socialChatStore.friendsList.count)"])).tag(PeopleSegment.friends)
            Text(AppLocalization.string("people.segment.nearby_count", locale: locale, placeholders: ["count": "\(socialChatStore.nearbyResidents.count)"])).tag(PeopleSegment.nearby)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("people_segment_picker")
    }

    private var friendsListView: some View {
        List {
            if filteredFriends.isEmpty {
                Text(socialChatStore.friendsList.isEmpty
                    ? "No friends reported by the grid yet."
                    : "No friends match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                if !onlineFriends.isEmpty {
                    Section(L10n.Shell.Ui.online.formatted(in: locale, ["v1": "\(onlineFriends.count)"])) {
                        ForEach(onlineFriends) { friend in
                            friendRow(friend)
                        }
                    }
                }
                if !offlineFriends.isEmpty {
                    Section(L10n.Shell.Ui.offline.formatted(in: locale, ["v1": "\(offlineFriends.count)"])) {
                        ForEach(offlineFriends) { friend in
                            friendRow(friend)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .linkpointFormSurface()
        .accessibilityIdentifier("friends_list")
        .refreshable {
            refreshFeeds()
        }
    }

    private func friendRow(_ friend: FriendRow) -> some View {
        let gridName = PeopleResidentFallbackPolicy.displayName(
            friend.name, hideNames: hideResidentNames,
            residentFallback: L10n.Shell.Chat.residentFallback.localized(in: locale),
            aResidentFallback: L10n.Shell.People.aResidentFallback.localized(in: locale))
        let displayName = contactSetsStore.displayName(for: friend.id, gridName: gridName)
        let subtitleGridName = contactSetsStore.secondaryGridName(for: friend.id, gridName: gridName)
        let memberSets = contactSetsStore.sets(for: friend.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Button {
                    socialChatStore.openProfile(id: friend.id, name: gridName)
                } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(friend.online ? theme.extra.ok.color : Color.secondary.opacity(0.4))
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            HStack(spacing: 6) {
                                Text(friend.online ? "Online" : "Offline")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(friend.online ? theme.extra.ok.color : Color.secondary)
                                if let subtitleGridName {
                                    Text(verbatim: "· \(subtitleGridName)")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            ContactSetBadgesRow(sets: memberSets)
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .frame(minHeight: 48)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.Ui.openProfile.formatted(in: locale, ["v1": "\(displayName)", "v2": "\(friend.online ? "Online" : "Offline")"]))

                Button {
                    voiceStore.callResident(agentId: friend.id, residentName: displayName)
                } label: {
                    Image(systemName: "phone.fill")
                        .frame(minWidth: 48, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                .accessibilityIdentifier("friend_call_button_\(friend.id.uuidString)")
                .accessibilityLabel(L10n.Shell.Ui.call.formatted(in: locale, ["v1": "\(displayName)"]))

                Button {
                    socialChatStore.openIm(partnerId: friend.id, partnerName: displayName)
                } label: {
                    Image(systemName: "message.fill")
                        .frame(minWidth: 48, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("friend_im_button_\(friend.id.uuidString)")
                .accessibilityLabel(L10n.Shell.Ui.message.formatted(in: locale, ["v1": "\(displayName)"]))

                ResidentSocialQuickMenu(
                    residentId: friend.id,
                    residentName: displayName
                )
            }

            friendPermissionsStrip(for: friend, displayName: displayName)
        }
        .accessibilityIdentifier("friend_row_\(friend.id.uuidString)")
    }

    private func friendPermissionsStrip(for friend: FriendRow, displayName: String) -> some View {
        let givenMask = RadarFriendRights.clamped(Int(friend.rightsGiven))
        let hasMask = RadarFriendRights.clamped(Int(friend.rightsHas))
        let isConnected = socialChatStore.isSessionConnected

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                grantedPermissionControls(
                    friend: friend,
                    displayName: displayName,
                    givenMask: givenMask,
                    isConnected: isConnected
                )
                Divider()
                    .frame(height: 20)
                    .accessibilityHidden(true)
                receivedPermissionBadges(
                    friend: friend,
                    displayName: displayName,
                    hasMask: hasMask
                )
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                grantedPermissionControls(
                    friend: friend,
                    displayName: displayName,
                    givenMask: givenMask,
                    isConnected: isConnected
                )
                receivedPermissionBadges(
                    friend: friend,
                    displayName: displayName,
                    hasMask: hasMask
                )
            }
        }
        .accessibilityIdentifier("friend_permissions_strip_\(friend.id.uuidString)")
    }

    private func grantedPermissionControls(
        friend: FriendRow,
        displayName: String,
        givenMask: Int,
        isConnected: Bool
    ) -> some View {
        HStack(spacing: 6) {
            grantedPermissionToggleButton(
                friend: friend,
                displayName: displayName,
                bit: RadarFriendRights.online,
                isOn: RadarFriendRights.has(RadarFriendRights.online, in: givenMask),
                givenMask: givenMask,
                isConnected: isConnected,
                activeIcon: "eye.fill",
                inactiveIcon: "eye.slash",
                shortTitle: L10n.Shell.Ui.seeOnlineStatus.localized(in: locale),
                idSuffix: "online"
            )

            grantedPermissionToggleButton(
                friend: friend,
                displayName: displayName,
                bit: RadarFriendRights.map,
                isOn: RadarFriendRights.has(RadarFriendRights.map, in: givenMask),
                givenMask: givenMask,
                isConnected: isConnected,
                activeIcon: "map.fill",
                inactiveIcon: "map",
                shortTitle: L10n.Shell.Ui.seeOnMap.localized(in: locale),
                idSuffix: "map"
            )

            grantedPermissionToggleButton(
                friend: friend,
                displayName: displayName,
                bit: RadarFriendRights.modify,
                isOn: RadarFriendRights.has(RadarFriendRights.modify, in: givenMask),
                givenMask: givenMask,
                isConnected: isConnected,
                activeIcon: "wrench.and.screwdriver.fill",
                inactiveIcon: "wrench.and.screwdriver",
                shortTitle: L10n.Shell.Ui.modifyMyObjects.localized(in: locale),
                idSuffix: "modify"
            )
        }
    }

    private func grantedPermissionToggleButton(
        friend: FriendRow,
        displayName: String,
        bit: Int,
        isOn: Bool,
        givenMask: Int,
        isConnected: Bool,
        activeIcon: String,
        inactiveIcon: String,
        shortTitle: String,
        idSuffix: String
    ) -> some View {
        let a11yLabel = "\(shortTitle) — \(displayName)"
        let a11yValue = isOn ? "On" : "Off"
        return Button {
            let nextEnabled = !isOn
            if RadarFriendRights.requiresConfirmation(toggling: bit, enabled: nextEnabled) {
                pendingPermissionConfirm = .grantModifyObjects(id: friend.id, name: displayName)
                return
            }
            let updated = RadarFriendRights.toggling(bit, enabled: nextEnabled, in: givenMask)
            let result = socialChatStore.grantUserRights(friendId: friend.id, rightsMask: updated)
            permissionFeedback = result.statusMessage
        } label: {
            Image(systemName: isOn ? activeIcon : inactiveIcon)
                .linkpointFont(.caption)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isOn ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            isOn ? Color.accentColor.opacity(0.55) : Color.secondary.opacity(0.25),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.borderless)
        .disabled(!isConnected)
        .opacity(isConnected ? 1.0 : 0.55)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(a11yValue)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("friend_perm_given_\(idSuffix)_\(friend.id.uuidString)")
    }

    private func receivedPermissionBadges(
        friend: FriendRow,
        displayName: String,
        hasMask: Int
    ) -> some View {
        let canMapFriend = RadarFriendRights.has(RadarFriendRights.map, in: hasMask)
        let canModifyFriend = RadarFriendRights.has(RadarFriendRights.modify, in: hasMask)
        return HStack(spacing: 6) {
            receivedPermissionBadge(
                icon: canMapFriend ? "mappin.and.ellipse" : "mappin.slash",
                isGranted: canMapFriend,
                a11yLabel: "\(displayName): \(L10n.Shell.Ui.seeOnMap.localized(in: locale))",
                identifier: "friend_perm_has_map_\(friend.id.uuidString)"
            )
            receivedPermissionBadge(
                icon: canModifyFriend ? "hammer.fill" : "hammer",
                isGranted: canModifyFriend,
                a11yLabel: "\(displayName): \(L10n.Shell.Ui.modifyMyObjects.localized(in: locale))",
                identifier: "friend_perm_has_modify_\(friend.id.uuidString)"
            )
        }
    }

    private func receivedPermissionBadge(
        icon: String,
        isGranted: Bool,
        a11yLabel: String,
        identifier: String
    ) -> some View {
        let a11yValue = isGranted ? "Granted" : "Not granted"
        return HStack(spacing: 3) {
            Image(systemName: icon)
                .linkpointFont(.caption2)
                .accessibilityHidden(true)
            Image(systemName: isGranted ? "checkmark" : "minus")
                .linkpointFont(.caption2)
                .accessibilityHidden(true)
        }
        .foregroundStyle(isGranted ? theme.extra.ok.color : Color.secondary.opacity(0.6))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(isGranted ? theme.extra.ok.color.opacity(0.14) : Color.secondary.opacity(0.08))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(a11yValue)
        .accessibilityIdentifier(identifier)
    }

    private var nearbyListView: some View {
        List {
            if filteredNearby.isEmpty {
                Text(socialChatStore.nearbyResidents.isEmpty
                    ? "No nearby avatars reported in this region yet."
                    : "No nearby avatars match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(filteredNearby) { resident in
                    nearbyRow(resident)
                }
            }
        }
        .listStyle(.plain)
        .linkpointFormSurface()
        .accessibilityIdentifier("nearby_list")
        .refreshable {
            refreshFeeds()
        }
    }

    private func nearbyRow(_ resident: NearbyResidentRow) -> some View {
        let gridName = PeopleResidentFallbackPolicy.displayName(
            resident.name, hideNames: hideResidentNames,
            residentFallback: L10n.Shell.Chat.residentFallback.localized(in: locale),
            aResidentFallback: L10n.Shell.People.aResidentFallback.localized(in: locale))
        let displayName = contactSetsStore.displayName(for: resident.id, gridName: gridName)
        let subtitleGridName = contactSetsStore.secondaryGridName(for: resident.id, gridName: gridName)
        let memberSets = contactSetsStore.sets(for: resident.id)
        let distanceLabel = formattedDistance(resident.distanceMetres)
        return HStack(spacing: 12) {
            Button {
                socialChatStore.openProfile(id: resident.id, name: gridName)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: resident.isFriend ? "person.fill.checkmark" : "person.fill")
                        .foregroundStyle(resident.isFriend ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(displayName)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if resident.isFriend {
                                Text(LocalizedStringKey("radar.badge.friend"))
                                    .fixedSize()
                                    .linkpointFont(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.18))
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        HStack(spacing: 6) {
                            Text(AppLocalization.string("people.distance_value", locale: locale, placeholders: ["distance": distanceLabel]))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            if let subtitleGridName {
                                Text(verbatim: "· \(subtitleGridName)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        ContactSetBadgesRow(sets: memberSets)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .frame(minHeight: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Shell.Ui.openProfile.formatted(in: locale, ["v1": "\(displayName)", "v2": "\(distanceLabel)"]))

            Button {
                voiceStore.callResident(agentId: resident.id, residentName: displayName)
            } label: {
                Image(systemName: "phone.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
            .accessibilityIdentifier("nearby_call_button_\(resident.id.uuidString)")
            .accessibilityLabel(L10n.Shell.Ui.call.formatted(in: locale, ["v1": "\(displayName)"]))

            Button {
                socialChatStore.openIm(partnerId: resident.id, partnerName: displayName)
            } label: {
                Image(systemName: "message.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("nearby_im_button_\(resident.id.uuidString)")
            .accessibilityLabel(L10n.Shell.Ui.message.formatted(in: locale, ["v1": "\(displayName)"]))

            ResidentSocialQuickMenu(
                residentId: resident.id,
                residentName: displayName
            )
        }
        .accessibilityIdentifier("nearby_row_\(resident.id.uuidString)")
    }

    private func formattedDistance(_ distanceMetres: Double?) -> String {
        guard let distance = distanceMetres, distance.isFinite, distance >= 0 else {
            return "—"
        }
        return "\(Int(distance.rounded())) m"
    }

    private func dispatchBatchTeleport(_ plan: ContactSetBatchTeleportPlan) {
        var sent = 0
        for member in plan.recipients {
            let result = socialChatStore.offerTeleport(toId: member.id, name: member.name)
            if case .succeeded = result {
                sent += 1
            }
        }
        batchTeleportFeedback = "Sent \(sent) of \(plan.count) teleport offer\(plan.count == 1 ? "" : "s") for \"\(plan.setName)\"."
    }

    private func refreshFeeds() {
        socialChatStore.refreshGroupChat()
        teleportStore.refreshMinimap()
    }
}
