// Linkpoint for iOS — Friends and Nearby residents directory.
//
// Displays `SessionBridge.friendsList` and
// `SessionBridge.nearbyResidents` with case-insensitive search,
// online/distance presence indicators, and one-tap Message and
// Profile actions. Friend add/remove mutations remain out of scope.

import SwiftUI

struct FriendsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @State private var searchQuery = ""

    private var filteredFriends: [FriendRow] {
        FriendsDirectory.filterFriends(socialChatStore.friendsList, query: searchQuery)
    }

    private var filteredNearby: [NearbyResidentRow] {
        FriendsDirectory.filterNearby(socialChatStore.nearbyResidents, query: searchQuery)
    }

    private var onlineFriendsCount: Int {
        filteredFriends.filter(\.online).count
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                friendsContent
            } else {
                NavigationStack {
                    friendsContent
                        .navigationTitle("People")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .accessibilityIdentifier("friends_view")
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
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search friends and nearby…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("friends_search_field")
                if !searchQuery.isEmpty {
                    Button("Clear") {
                        searchQuery = ""
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            List {
                Section("Friends (\(onlineFriendsCount) online / \(filteredFriends.count))") {
                    if filteredFriends.isEmpty {
                        Text(searchQuery.isEmpty
                            ? "No friends loaded yet."
                            : "No friends matching \"\(searchQuery)\".")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredFriends) { friend in
                            FriendDirectoryRowView(
                                friend: friend,
                                canCall: voiceStore.voiceAvailability.permitsJoin && !voiceStore.voiceConnecting,
                                onCall: {
                                    voiceStore.callResident(agentId: friend.id, residentName: friend.name)
                                },
                                onMessage: {
                                    socialChatStore.openIm(partnerId: friend.id, partnerName: friend.name)
                                },
                                onProfile: {
                                    socialChatStore.openProfile(id: friend.id, name: friend.name)
                                }
                            )
                        }
                    }
                }

                Section("Nearby (\(filteredNearby.count))") {
                    if filteredNearby.isEmpty {
                        Text(searchQuery.isEmpty
                            ? "No nearby residents detected right now."
                            : "No nearby residents matching \"\(searchQuery)\".")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredNearby) { resident in
                            NearbyDirectoryRowView(
                                resident: resident,
                                canCall: voiceStore.voiceAvailability.permitsJoin && !voiceStore.voiceConnecting,
                                onCall: {
                                    voiceStore.callResident(agentId: resident.id, residentName: resident.name)
                                },
                                onMessage: {
                                    socialChatStore.openIm(partnerId: resident.id, partnerName: resident.name)
                                },
                                onProfile: {
                                    socialChatStore.openProfile(id: resident.id, name: resident.name)
                                }
                            )
                        }
                    }
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("friends_directory_list")
            .refreshable {
                refreshFeeds()
            }
        }
    }

    private func refreshFeeds() {
        socialChatStore.refreshGroupChat()
        teleportStore.refreshMinimap()
    }
}

private struct FriendDirectoryRowView: View {
    let friend: FriendRow
    let canCall: Bool
    let onCall: () -> Void
    let onMessage: () -> Void
    let onProfile: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onProfile) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(friend.online ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 10, height: 10)
                        .accessibilityLabel(friend.online ? "Online" : "Offline")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(friend.name)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        Text(friend.online ? "Online" : "Offline")
                            .linkpointFont(.caption)
                            .foregroundStyle(friend.online ? Color.green : Color.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .frame(minHeight: 48)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("friend_row_\(friend.id.uuidString)")

            Button(action: onCall) {
                Image(systemName: "phone.fill")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!canCall)
            .accessibilityIdentifier("friend_call_button_\(friend.id.uuidString)")
            .accessibilityLabel("Call \(friend.name)")

            Button(action: onMessage) {
                Image(systemName: "bubble.left.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Message \(friend.name)")
            .accessibilityIdentifier("friend_dir_message_\(friend.id.uuidString)")

            Button(action: onProfile) {
                Image(systemName: "person.crop.circle")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Profile for \(friend.name)")
            .accessibilityIdentifier("friend_dir_profile_\(friend.id.uuidString)")

            ResidentSocialQuickMenu(
                residentId: friend.id,
                residentName: friend.name
            )
        }
    }
}

private struct NearbyDirectoryRowView: View {
    let resident: NearbyResidentRow
    let canCall: Bool
    let onCall: () -> Void
    let onMessage: () -> Void
    let onProfile: () -> Void

    private var distanceText: String {
        if let distance = resident.distanceMetres {
            return "\(Int(distance.rounded())) m"
        }
        return "Nearby"
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onProfile) {
                HStack(spacing: 10) {
                    Image(systemName: resident.isFriend ? "person.fill.checkmark" : "person.fill")
                        .foregroundStyle(resident.isFriend ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(resident.name)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                            if resident.isFriend {
                                Text(LocalizedStringKey("radar.badge.friend"))
                                    .linkpointFont(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.18))
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        Text(distanceText)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
                .frame(minHeight: 48)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nearby_row_\(resident.id.uuidString)")

            Button(action: onCall) {
                Image(systemName: "phone.fill")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!canCall)
            .accessibilityIdentifier("nearby_call_button_\(resident.id.uuidString)")
            .accessibilityLabel("Call \(resident.name)")

            Button(action: onMessage) {
                Image(systemName: "bubble.left.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Message \(resident.name)")
            .accessibilityIdentifier("nearby_dir_message_\(resident.id.uuidString)")

            Button(action: onProfile) {
                Image(systemName: "person.crop.circle")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Profile for \(resident.name)")
            .accessibilityIdentifier("nearby_dir_profile_\(resident.id.uuidString)")

            ResidentSocialQuickMenu(
                residentId: resident.id,
                residentName: resident.name
            )
        }
    }
}
