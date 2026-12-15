// Linkpoint for iOS — Resident Profile sheet.
//
// Shows resident name, UUID, friend status, distance, shared groups,
// an honest unavailable state for unfetched grid bio fields, and a
// quick Message button that launches a 1:1 IM thread. Full grid
// profile bio fetching and friend add/remove mutations remain out of
// scope.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

struct ResidentProfileSheet: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss

    let target: ResidentProfileTarget
    @State private var copiedId = false

    private var isSelf: Bool {
        lifecycleStore.selfId == target.id
    }

    private var matchingFriend: FriendRow? {
        socialChatStore.friendsList.first(where: { $0.id == target.id })
    }

    private var matchingNearby: NearbyResidentRow? {
        socialChatStore.nearbyResidents.first(where: { $0.id == target.id })
    }

    private var resolvedName: String {
        if let friend = matchingFriend, !friend.name.isEmpty {
            return friend.name
        }
        if let nearby = matchingNearby, !nearby.name.isEmpty {
            return nearby.name
        }
        if isSelf, let signedIn = lifecycleStore.signedInDisplayName, !signedIn.isEmpty {
            return signedIn
        }
        return target.name.isEmpty ? target.id.uuidString : target.name
    }

    private var friendStatusText: String {
        if isSelf {
            return "Your account"
        }
        if let friend = matchingFriend {
            let online = target.isOnlineOverride ?? friend.online
            return online ? "Friend · Online" : "Friend · Offline"
        }
        if let online = target.isOnlineOverride {
            return online ? "Online" : "Offline"
        }
        return "Not on friends list"
    }

    private var distanceText: String {
        if isSelf {
            return "0 m (you)"
        }
        if let distance = matchingNearby?.distanceMetres {
            return "\(Int(distance.rounded())) m away"
        }
        if matchingNearby != nil {
            return "Nearby in current region"
        }
        return "Not currently nearby"
    }

    private var bioLoadState: ResidentProfileLoadState {
        if target.loadState != .pendingBaseVerb {
            return target.loadState
        }
        return lifecycleStore.hasLiveSession
            ? .pendingBaseVerb
            : .unavailable("Not connected to Second Life.")
    }

    private var displayedGroupNames: [String] {
        var names = sharedGroups.map { $0.name.isEmpty ? $0.id.uuidString : $0.name }
        var seen = Set(names.map { $0.lowercased() })
        for groupName in target.fetchedGroups where !groupName.isEmpty {
            if seen.insert(groupName.lowercased()).inserted {
                names.append(groupName)
            }
        }
        return names
    }

    private var sharedGroups: [GroupMembership] {
        if isSelf {
            return socialChatStore.groupMemberships
        }
        let lowerName = resolvedName.lowercased()
        let seenGroupIds = Set(
            socialChatStore.groupChatEntries
                .filter { entry in
                    entry.fromId == target.id
                        || (!lowerName.isEmpty && entry.fromName.lowercased() == lowerName)
                }
                .map(\.groupId)
        )
        return socialChatStore.groupMemberships.filter { seenGroupIds.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Resident") {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.18))
                                .frame(width: 56, height: 56)
                            Text(initials(for: resolvedName))
                                .linkpointFont(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(Color.accentColor)
                        }
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(resolvedName)
                                    .linkpointFont(.title3)
                                    .fontWeight(.semibold)
                                if isSelf {
                                    Text(LocalizedStringKey("profile.badge.you"))
                                        .linkpointFont(.caption)
                                        .fontWeight(.semibold)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.2))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                            }
                            Text(target.id.uuidString.lowercased())
                                .linkpointFont(.caption, design: .monospaced)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .accessibilityLabel("Resident UUID \(target.id.uuidString)")
                        }
                    }
                    .padding(.vertical, 4)

                    LabeledContent("Friend status", value: friendStatusText)
                    if let bornOn = target.bornOn, !bornOn.isEmpty {
                        LabeledContent("Born On", value: bornOn)
                    }
                    LabeledContent("Distance", value: distanceText)
                }

                if !isSelf {
                    Section("Social Actions") {
                        Button {
                            let id = target.id
                            let name = resolvedName
                            socialChatStore.dismissProfile()
                            dismiss()
                            socialChatStore.openIm(partnerId: id, partnerName: name)
                        } label: {
                            Label("Message \(resolvedName)", systemImage: "bubble.left.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Message \(resolvedName)")
                        .accessibilityIdentifier("resident_profile_message_button")

                        Button {
                            let id = target.id
                            let name = resolvedName
                            socialChatStore.dismissProfile()
                            dismiss()
                            voiceStore.callResident(agentId: id, residentName: name)
                        } label: {
                            Label("Call \(resolvedName)", systemImage: "phone.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                        .accessibilityIdentifier("resident_profile_call_button")

                        #if canImport(UIKit)
                            ResidentSocialActionsSection(
                                residentId: target.id,
                                residentName: resolvedName,
                                isSelf: isSelf
                            )
                        #endif
                    }
                }

                Section("Actions") {
                    Button {
                        copyResidentUuid()
                    } label: {
                        Label(
                            copiedId ? "Resident UUID Copied" : "Copy Resident UUID",
                            systemImage: copiedId ? "checkmark" : "doc.on.doc"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .accessibilityLabel(copiedId ? "Resident UUID Copied" : "Copy Resident UUID")
                    .accessibilityIdentifier("profile_copy_uuid_button")
                }

                Section(isSelf ? "Groups (\(displayedGroupNames.count))" : "Shared Groups (\(displayedGroupNames.count))") {
                    if displayedGroupNames.isEmpty {
                        Text(isSelf
                            ? "No group memberships loaded yet."
                            : "No shared group activity observed in this session.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(displayedGroupNames, id: \.self) { groupName in
                            Text(groupName)
                        }
                    }
                }

                Section("Grid Profile Bio") {
                    VStack(alignment: .leading, spacing: 4) {
                        if let bio = target.bio, !bio.isEmpty {
                            Text(bio)
                                .linkpointFont(.subheadline)
                        } else {
                            switch bioLoadState {
                            case .loading:
                                #if canImport(UIKit)
                                    AccessibleLoadingRow("Loading resident profile…", font: .footnote)
                                #else
                                    ProgressView("Loading resident profile…")
                                #endif
                            case .pendingBaseVerb:
                                Text(LocalizedStringKey("common.unavailable"))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                Text(LocalizedStringKey("profile.sheet.bio_unavailable"))
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                            case .loaded:
                                Text(LocalizedStringKey("profile.bio.empty"))
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                            case .unavailable(let reason):
                                Text(LocalizedStringKey("common.unavailable"))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                Text(reason)
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("resident_profile_bio_unavailable")
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        socialChatStore.dismissProfile()
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("resident_profile_done_button")
                }
            }
        }
        .accessibilityIdentifier("resident_profile_sheet")
    }

    private func copyResidentUuid() {
        let uuidString = target.id.uuidString.lowercased()
        #if canImport(UIKit)
            UIPasteboard.general.string = uuidString
        #else
            PlatformBridge.copyToClipboard(uuidString)
        #endif
        copiedId = true
    }

    private func initials(for name: String) -> String {
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        if parts.isEmpty { return "?" }
        if parts.count == 1 { return String(parts[0].prefix(2)).uppercased() }
        let first = parts[0].prefix(1)
        let second = parts[1].prefix(1)
        return "\(first)\(second)".uppercased()
    }
}
