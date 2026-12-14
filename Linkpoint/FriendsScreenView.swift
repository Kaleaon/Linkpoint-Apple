// Linkpoint for iOS — People tab (`FriendsScreenView`, Requirement 4).
//
// Replaces the `.people` fallback to `GroupChatView` in
// `AppContentDispatcher.swift` with typed Friends (Online / Offline)
// and Nearby resident lists backed by `SessionBridge.friendsList` and
// `SessionBridge.nearbyAvatars`. Tapping any resident opens
// `ResidentProfileView`; the message button launches a 1-to-1 IM.

import SwiftUI

enum PeopleSegment: String, CaseIterable, Identifiable {
    case friends = "Friends"
    case nearby = "Nearby"

    var id: String { rawValue }
}

struct FriendsScreenView: View {

    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(VoiceStore.self) private var voiceStore
    @State private var segment: PeopleSegment = .friends
    @State private var searchText = ""

    private var filteredFriends: [FriendEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return socialChatStore.friendEntries }
        return socialChatStore.friendEntries.filter { $0.displayName.localizedCaseInsensitiveContains(q) }
    }

    private var onlineFriends: [FriendEntry] {
        filteredFriends.filter(\.isOnline)
    }

    private var offlineFriends: [FriendEntry] {
        filteredFriends.filter { !$0.isOnline }
    }

    private var filteredNearby: [NearbyResidentEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return socialChatStore.nearbyAvatars }
        return socialChatStore.nearbyAvatars.filter { $0.displayName.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("People Section", selection: $segment) {
                    Text(AppLocalization.string("people.segment.friends_count", locale: locale, placeholders: ["count": "\(socialChatStore.friendEntries.count)"])).tag(PeopleSegment.friends)
                    Text(AppLocalization.string("people.segment.nearby_count", locale: locale, placeholders: ["count": "\(socialChatStore.nearbyAvatars.count)"])).tag(PeopleSegment.nearby)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("people_segment_picker")

                NotificationBellButton()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Filter residents…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("people_search_field")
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
        .accessibilityIdentifier("friends_screen_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
        }
    }

    private var friendsListView: some View {
        List {
            if filteredFriends.isEmpty {
                Text(socialChatStore.friendEntries.isEmpty
                    ? "No friends reported by the grid yet."
                    : "No friends match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                if !onlineFriends.isEmpty {
                    Section("Online (\(onlineFriends.count))") {
                        ForEach(onlineFriends) { friend in
                            friendRow(friend)
                        }
                    }
                }
                if !offlineFriends.isEmpty {
                    Section("Offline (\(offlineFriends.count))") {
                        ForEach(offlineFriends) { friend in
                            friendRow(friend)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("friends_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }

    private func friendRow(_ friend: FriendEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                socialChatStore.openResidentProfile(id: friend.id, fallbackName: friend.displayName)
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(friend.isOnline ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 10, height: 10)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(friend.displayName)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        Text(friend.isOnline ? "Online" : "Offline")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .frame(minHeight: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(friend.displayName), \(friend.isOnline ? "Online" : "Offline"). Open profile.")

            Button {
                voiceStore.callResident(agentId: friend.id, residentName: friend.displayName)
            } label: {
                Image(systemName: "phone.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
            .accessibilityIdentifier("friend_call_button_\(friend.id.uuidString)")
            .accessibilityLabel("Call \(friend.displayName)")

            Button {
                socialChatStore.openImConversation(partnerId: friend.id, partnerName: friend.displayName)
            } label: {
                Image(systemName: "message.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("friend_im_button_\(friend.id.uuidString)")
            .accessibilityLabel("Message \(friend.displayName)")

            ResidentSocialQuickMenu(
                residentId: friend.id,
                residentName: friend.displayName
            )
        }
        .accessibilityIdentifier("friend_row_\(friend.id.uuidString)")
    }

    private var nearbyListView: some View {
        List {
            if filteredNearby.isEmpty {
                Text(socialChatStore.nearbyAvatars.isEmpty
                    ? "No nearby avatars reported in this region yet."
                    : "No nearby avatars match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(filteredNearby) { resident in
                    HStack(spacing: 12) {
                        Button {
                            socialChatStore.openResidentProfile(id: resident.id, fallbackName: resident.displayName)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(resident.displayName)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.primary)
                                    Text(AppLocalization.string("people.distance_value", locale: locale, placeholders: ["distance": resident.distanceLabel]))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .frame(minHeight: 48)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(resident.displayName), \(resident.distanceLabel). Open profile.")

                        Button {
                            voiceStore.callResident(agentId: resident.id, residentName: resident.displayName)
                        } label: {
                            Image(systemName: "phone.fill")
                                .frame(minWidth: 48, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                        .accessibilityIdentifier("nearby_call_button_\(resident.id.uuidString)")
                        .accessibilityLabel("Call \(resident.displayName)")

                        Button {
                            socialChatStore.openImConversation(partnerId: resident.id, partnerName: resident.displayName)
                        } label: {
                            Image(systemName: "message.fill")
                                .frame(minWidth: 48, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("nearby_im_button_\(resident.id.uuidString)")
                        .accessibilityLabel("Message \(resident.displayName)")

                        ResidentSocialQuickMenu(
                            residentId: resident.id,
                            residentName: resident.displayName
                        )
                    }
                    .accessibilityIdentifier("nearby_row_\(resident.id.uuidString)")
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("nearby_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }
}
