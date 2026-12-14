// Linkpoint for iOS — Resident Profile sheet (Requirement 5 & O-139-3).
//
// Displays live known facts for a resident (display name, friend/online
// status, nearby distance, agent UUID) and direct actions (Start IM,
// Copy Resident ID). Keeps grid-fetched bio/picks/groups strictly
// honest until the Layer B `linkpoint-base` profile verb lands — never
// fabricates simulator profile text.

import SwiftUI

struct ResidentProfileView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss

    let profile: ResidentProfile
    @State private var copiedId = false

    private var isSelf: Bool {
        lifecycleStore.selfId == profile.id
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                profileContent
            } else {
                NavigationStack {
                    profileContent
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") {
                                    socialChatStore.dismissResidentProfile()
                                    dismiss()
                                }
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("resident_profile_close_button")
                            }
                        }
                }
            }
        }
        .accessibilityIdentifier("resident_profile_view")
    }

    private var profileContent: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.18))
                            .frame(width: 56, height: 56)
                        Text(initials(for: profile.displayName))
                            .linkpointFont(.title3)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.accentColor)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(profile.displayName)
                                .linkpointFont(.title3)
                                .fontWeight(.bold)
                            if isSelf {
                                Text("You")
                                    .linkpointFont(.caption)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.2))
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        statusLine
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Actions") {
                if !isSelf {
                    Button {
                        voiceStore.callResident(agentId: profile.id, residentName: profile.displayName)
                        dismiss()
                    } label: {
                        Label("Voice Call", systemImage: "phone.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                    .accessibilityIdentifier("profile_call_button")

                    Button {
                        socialChatStore.openImConversation(partnerId: profile.id, partnerName: profile.displayName)
                        dismiss()
                    } label: {
                        Label("Send Instant Message", systemImage: "message.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .accessibilityIdentifier("profile_send_im_button")
                }

                Button {
                    PlatformBridge.copyToClipboard(profile.id.uuidString.lowercased())
                    copiedId = true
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

            if !isSelf {
                Section("Social Actions") {
                    ResidentSocialActionsSection(
                        residentId: profile.id,
                        residentName: profile.displayName,
                        isSelf: isSelf
                    )
                }
            }

            Section("Profile Details") {
                LabeledContent("Resident ID") {
                    Text(profile.id.uuidString.lowercased())
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if let bornOn = profile.bornOn, !bornOn.isEmpty {
                    LabeledContent("Born On") {
                        Text(bornOn)
                    }
                }

                if let distance = profile.distanceMeters {
                    LabeledContent("Nearby Distance") {
                        Text("\(Int(distance.rounded())) m")
                    }
                }

                if let bio = profile.bio, !bio.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bio")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(bio)
                    }
                } else {
                    switch profile.loadState {
                    case .loading:
                        AccessibleLoadingRow("Loading resident profile…", font: .footnote)
                    case .pendingBaseVerb:
                        Text("Grid profile bio, join date, and group list are not available in this build yet.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    case .loaded:
                        Text("No bio set on this resident's profile.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    case .unavailable(let reason):
                        Text(reason)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !profile.sharedGroups.isEmpty {
                Section(isSelf ? "Groups" : "Shared Groups") {
                    ForEach(profile.sharedGroups, id: \.self) { groupName in
                        Text(groupName)
                    }
                }
            }
        }
        .navigationTitle("Resident Profile")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 8) {
            if isSelf {
                Text("Your account")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } else if profile.isFriend {
                Label(
                    profile.isOnline == true ? "Friend · Online" : "Friend · Offline",
                    systemImage: profile.isOnline == true ? "checkmark.circle.fill" : "circle"
                )
                .linkpointFont(.caption)
                .foregroundStyle(profile.isOnline == true ? Color.green : Color.secondary)
            } else {
                Text("Resident")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if !isSelf, let distance = profile.distanceMeters {
                Text("· \(Int(distance.rounded())) m away")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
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
