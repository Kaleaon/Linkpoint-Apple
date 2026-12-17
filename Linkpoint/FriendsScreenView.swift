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
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @State private var segment: PeopleSegment = .friends
    @State private var searchText = ""

    private var filteredFriends: [FriendRow] {
        FriendsDirectory.filterFriends(socialChatStore.friendsList, query: searchText)
    }

    private var onlineFriends: [FriendRow] {
        filteredFriends.filter(\.online)
    }

    private var offlineFriends: [FriendRow] {
        filteredFriends.filter { !$0.online }
    }

    private var filteredNearby: [NearbyResidentRow] {
        FriendsDirectory.filterNearby(socialChatStore.nearbyResidents, query: searchText)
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
        let displayName = friend.name.isEmpty ? "Resident" : friend.name
        return HStack(spacing: 12) {
            Button {
                socialChatStore.openProfile(id: friend.id, name: displayName)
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
                        Text(friend.online ? "Online" : "Offline")
                            .linkpointFont(.caption)
                            .foregroundStyle(friend.online ? theme.extra.ok.color : Color.secondary)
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
        .accessibilityIdentifier("friend_row_\(friend.id.uuidString)")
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
        let displayName = resident.name.isEmpty ? "Resident" : resident.name
        let distanceLabel = formattedDistance(resident.distanceMetres)
        return HStack(spacing: 12) {
            Button {
                socialChatStore.openProfile(id: resident.id, name: displayName)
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
                        Text(AppLocalization.string("people.distance_value", locale: locale, placeholders: ["distance": distanceLabel]))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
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

    private func refreshFeeds() {
        socialChatStore.refreshGroupChat()
        teleportStore.refreshMinimap()
    }
}
