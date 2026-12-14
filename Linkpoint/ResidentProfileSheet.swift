// Linkpoint for iOS — Unified Resident Profile sheet.
//
// Canonical profile view presented from every resident entry point
// (FriendsView, FriendsScreenView, MessagesView, ChatScreenView,
// LocalChatView, GroupChatView, GridSearchView, ContactsView, and the
// docked profile panel).
//
// Displays live grid bio, born-on date, avatar & first-life photos and
// pick thumbnails (fetched via ViewerAssetTextureFetchSource while
// honoring No-Asset-Fetch mode), picks, groups, and full social actions:
// Message, Copy UUID, Add/Remove Friend, Pay L$ (two-step
// LindenPaymentModal), Offer Teleport, Mute/Block, and Edit Profile
// when viewing self.

import CoreGraphics
import SwiftUI

struct ResidentProfileSheet: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss

    let initialProfile: ResidentProfile

    @State private var copiedId = false
    @State private var actionBanner: String?
    @State private var actionBannerIsError = false
    @State private var confirmingRemoveFriend = false
    @State private var showingEditSheet = false

    init(profile: ResidentProfile) {
        self.initialProfile = profile
    }

    /// Reads live profile updates from `socialChatStore.residentProfileTarget`
    /// while keeping the initial snapshot as a fallback when hosted in a
    /// docked panel.
    private var profile: ResidentProfile {
        if let active = socialChatStore.residentProfileTarget, active.id == initialProfile.id {
            return active
        }
        return initialProfile
    }

    private var isSelf: Bool {
        profile.isSelf || lifecycleStore.selfId == profile.id
    }

    private var matchingFriend: FriendRow? {
        guard profile.hasValidUUID else { return nil }
        return socialChatStore.friendsList.first(where: { $0.id == profile.id })
    }

    private var isFriend: Bool {
        matchingFriend != nil || profile.isFriend
    }

    private var isOnline: Bool? {
        matchingFriend?.online ?? profile.isOnline
    }

    private var matchingNearby: NearbyResidentRow? {
        guard profile.hasValidUUID else { return nil }
        return socialChatStore.nearbyResidents.first(where: { $0.id == profile.id })
    }

    private var isMuted: Bool {
        profile.hasValidUUID && (socialChatStore.isResidentMuted(id: profile.id) || profile.isMuted)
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
        return profile.displayName
    }

    private var distanceText: String {
        if isSelf {
            return "0 m (you)"
        }
        if let distance = matchingNearby?.distanceMetres ?? profile.distanceMeters {
            return "\(Int(distance.rounded())) m away"
        }
        if matchingNearby != nil {
            return "Nearby in current region"
        }
        return "Not currently nearby"
    }

    private var displayedGroups: [String] {
        if !profile.groups.isEmpty {
            return profile.groups.map { $0.name.isEmpty ? $0.id.uuidString : $0.name }
        }
        if !profile.sharedGroups.isEmpty {
            return profile.sharedGroups
        }
        if isSelf {
            return socialChatStore.groupMemberships.map { $0.name.isEmpty ? $0.id.uuidString : $0.name }
        }
        let lowerName = resolvedName.lowercased()
        let seenGroupIds = Set(
            socialChatStore.groupChatEntries
                .filter { entry in
                    entry.fromId == profile.id
                        || (!lowerName.isEmpty && entry.fromName.lowercased() == lowerName)
                }
                .map(\.groupId)
        )
        return socialChatStore.groupMemberships
            .filter { seenGroupIds.contains($0.id) }
            .map { $0.name.isEmpty ? $0.id.uuidString : $0.name }
    }

    var body: some View {
        NavigationStack {
            List {
                headerSection

                if let actionBanner {
                    Section {
                        AccessibleStatusBanner(
                            actionBanner,
                            role: actionBannerIsError ? .error : .status
                        )
                    }
                }

                actionsSection
                aboutSection
                picksSection
                groupsSection
                detailsSection
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        socialChatStore.dismissResidentProfile()
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("resident_profile_done_button")
                }
                if isSelf && profile.hasValidUUID {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") {
                            showingEditSheet = true
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("resident_profile_edit_toolbar_button")
                    }
                }
            }
            .confirmationDialog(
                "Remove \(resolvedName) from your friends list?",
                isPresented: $confirmingRemoveFriend,
                titleVisibility: .visible
            ) {
                Button("Remove Friend", role: .destructive) {
                    performRemoveFriend()
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showingEditSheet) {
                ResidentProfileEditorSheet(
                    initialDraft: ResidentProfileEditDraft(
                        about: profile.bio ?? "",
                        firstLifeAbout: profile.firstLifeBio ?? "",
                        allowPublish: profile.allowPublish
                    ),
                    onSave: { draft, completion in
                        socialChatStore.updateOwnProfile(draft) { outcome in
                            switch outcome {
                            case .live:
                                actionBannerIsError = false
                                actionBanner = "Profile updated."
                                completion(nil)
                            case .unsupported(let reason), .failed(let reason):
                                completion(reason)
                            }
                        }
                    }
                )
            }
            .onAppear {
                if profile.hasValidUUID && profile.loadState == .loading {
                    socialChatStore.refreshResidentProfile(id: profile.id, fallbackName: resolvedName)
                }
            }
        }
        .accessibilityIdentifier("resident_profile_sheet")
    }

    // MARK: - Sections

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                ProfileAssetImageView(
                    assetId: profile.imageId,
                    size: CGSize(width: 68, height: 68),
                    cornerRadius: 34,
                    fallbackInitials: initials(for: resolvedName),
                    placeholderSystemImage: "person.fill",
                    accessibilityDescription: "Avatar photo for \(resolvedName)"
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(resolvedName)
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

                    if let bornOn = profile.bornOn, !bornOn.isEmpty {
                        Text("Born \(bornOn)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 8) {
            if isSelf {
                Text("Your account")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } else if isFriend {
                Label(
                    isOnline == true ? "Friend · Online" : "Friend · Offline",
                    systemImage: isOnline == true ? "checkmark.circle.fill" : "circle"
                )
                .linkpointFont(.caption)
                .foregroundStyle(isOnline == true ? Color.green : Color.secondary)
            } else {
                Text("Resident")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if isMuted {
                Text("· Muted")
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.red)
            } else if let distance = matchingNearby?.distanceMetres ?? profile.distanceMeters {
                Text("· \(Int(distance.rounded())) m away")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var actionsSection: some View {
        Section("Actions") {
            if isSelf {
                if profile.hasValidUUID {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label("Edit Profile", systemImage: "pencil")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("resident_profile_edit_button")
                }
            } else if profile.hasValidUUID {
                Button {
                    let id = profile.id
                    let name = resolvedName
                    socialChatStore.dismissResidentProfile()
                    dismiss()
                    socialChatStore.openIm(partnerId: id, partnerName: name)
                } label: {
                    Label("Message \(resolvedName)", systemImage: "bubble.left.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("resident_profile_message_button")

                if isFriend {
                    Button(role: .destructive) {
                        confirmingRemoveFriend = true
                    } label: {
                        Label("Remove Friend", systemImage: "person.badge.minus")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("resident_profile_remove_friend_button")
                } else {
                    Button {
                        performAddFriend()
                    } label: {
                        Label("Add Friend", systemImage: "person.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("resident_profile_add_friend_button")
                }

                Button {
                    let target = PaymentTarget.resident(id: profile.id, name: resolvedName)
                    socialChatStore.dismissResidentProfile()
                    dismiss()
                    commerceInventoryStore.openPaymentModal(target)
                } label: {
                    Label("Pay L$", systemImage: "dollarsign.circle")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("resident_profile_pay_button")

                Button {
                    performOfferTeleport()
                } label: {
                    Label("Offer Teleport", systemImage: "location.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("resident_profile_offer_teleport_button")

                Button(role: isMuted ? nil : .destructive) {
                    performToggleMute()
                } label: {
                    Label(
                        isMuted ? "Unmute Resident" : "Mute / Block Resident",
                        systemImage: isMuted ? "speaker.wave.2" : "speaker.slash.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("resident_profile_mute_button")
            }

            if profile.hasValidUUID {
                Button {
                    PlatformBridge.copyToClipboard(profile.id.uuidString.lowercased())
                    copiedId = true
                } label: {
                    Label(
                        copiedId ? "Resident UUID Copied" : "Copy Resident UUID",
                        systemImage: copiedId ? "checkmark" : "doc.on.doc"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("resident_profile_copy_uuid_button")
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            switch profile.loadState {
            case .loading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading grid profile…")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("resident_profile_loading")

            case .loaded:
                if let bio = profile.bio, !bio.isEmpty {
                    Text(bio)
                        .linkpointFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("No bio set on this resident's profile.")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let firstLife = profile.firstLifeBio, !firstLife.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("First Life")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let flImage = profile.firstLifeImageId {
                            ProfileAssetImageView(
                                assetId: flImage,
                                size: CGSize(width: 96, height: 96),
                                cornerRadius: 10,
                                fallbackInitials: nil,
                                placeholderSystemImage: "photo",
                                accessibilityDescription: "First life photo for \(resolvedName)"
                            )
                        }
                        Text(firstLife)
                            .linkpointFont(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }

            case .pendingBaseVerb:
                Text("Grid profile details are not available in this session.")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)

            case .unavailable(let reason):
                Text(reason)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var picksSection: some View {
        if !profile.picks.isEmpty {
            Section("Picks (\(profile.picks.count))") {
                ForEach(profile.picks) { pick in
                    HStack(alignment: .top, spacing: 12) {
                        if let snapshotId = pick.snapshotId {
                            ProfileAssetImageView(
                                assetId: snapshotId,
                                size: CGSize(width: 56, height: 56),
                                cornerRadius: 8,
                                fallbackInitials: nil,
                                placeholderSystemImage: "photo",
                                accessibilityDescription: "Pick image for \(pick.name)"
                            )
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(pick.name.isEmpty ? "Untitled Pick" : pick.name)
                                .linkpointFont(.body)
                                .fontWeight(.semibold)
                            if !pick.simName.isEmpty {
                                Text(pick.simName)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !pick.description.isEmpty {
                                Text(pick.description)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var groupsSection: some View {
        Section("Groups (\(displayedGroups.count))") {
            if displayedGroups.isEmpty {
                Text(isSelf
                    ? "No group memberships loaded yet."
                    : "No groups listed for this resident.")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(displayedGroups, id: \.self) { groupName in
                    Text(groupName)
                        .linkpointFont(.body)
                }
            }
        }
    }

    private var detailsSection: some View {
        Section("Resident Details") {
            LabeledContent("Distance", value: distanceText)
            if profile.hasValidUUID {
                LabeledContent("Resident ID") {
                    Text(profile.id.uuidString.lowercased())
                        .linkpointFont(.caption, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Actions

    private func performAddFriend() {
        switch socialChatStore.sendFriendRequest(toId: profile.id) {
        case .live:
            actionBannerIsError = false
            actionBanner = "Friend request sent to \(resolvedName)."
        case .unsupported(let reason), .failed(let reason):
            actionBannerIsError = true
            actionBanner = reason
        }
    }

    private func performRemoveFriend() {
        switch socialChatStore.removeFriend(friendId: profile.id) {
        case .live:
            actionBannerIsError = false
            actionBanner = "Removed \(resolvedName) from friends."
        case .unsupported(let reason), .failed(let reason):
            actionBannerIsError = true
            actionBanner = reason
        }
    }

    private func performOfferTeleport() {
        switch socialChatStore.offerTeleport(toId: profile.id) {
        case .live:
            actionBannerIsError = false
            actionBanner = "Teleport offer sent to \(resolvedName)."
        case .unsupported(let reason), .failed(let reason):
            actionBannerIsError = true
            actionBanner = reason
        }
    }

    private func performToggleMute() {
        let wasMuted = isMuted
        let outcome = wasMuted
            ? socialChatStore.unmuteResident(id: profile.id, name: resolvedName)
            : socialChatStore.muteResident(id: profile.id, name: resolvedName)
        switch outcome {
        case .live:
            actionBannerIsError = false
            actionBanner = wasMuted
                ? "\(resolvedName) has been unmuted."
                : "\(resolvedName) has been muted."
        case .unsupported(let reason), .failed(let reason):
            actionBannerIsError = true
            actionBanner = reason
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

// MARK: - Profile Photo & Pick Thumbnail Loader (ViewerAsset + No-Asset-Fetch)

/// Renders a JPEG 2000 profile photo or pick snapshot fetched through
/// `ViewerAssetTextureFetchSource` while honoring `No-Asset-Fetch` mode.
private struct ProfileAssetImageView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let assetId: UUID?
    let size: CGSize
    let cornerRadius: CGFloat
    let fallbackInitials: String?
    let placeholderSystemImage: String
    let accessibilityDescription: String

    @State private var decodedImage: CGImage?
    @State private var blockedByNoAssetFetch = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color.accentColor.opacity(0.16))
            if let decodedImage {
                Image(decorative: decodedImage, scale: 1.0)
                    .resizable()
                    .scaledToFill()
            } else if let fallbackInitials, !fallbackInitials.isEmpty {
                Text(fallbackInitials)
                    .linkpointFont(.title3)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.accentColor)
            } else {
                Image(systemName: blockedByNoAssetFetch ? "eye.slash" : placeholderSystemImage)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .accessibilityLabel(
            blockedByNoAssetFetch
                ? "\(accessibilityDescription) hidden in No-Asset-Fetch mode"
                : accessibilityDescription
        )
        .task(id: assetId) {
            decodedImage = nil
            blockedByNoAssetFetch = false
            guard let assetId, assetId != ResidentProfile.nilUUID else { return }
            let result = await commerceInventoryStore.textureFetchSource.fetchDecodedImage(
                id: assetId,
                maxDimension: 512
            )
            switch result {
            case .success(let image):
                decodedImage = image.cgImage
            case .failure(.assetFetchDisabled):
                blockedByNoAssetFetch = true
            case .failure:
                break
            }
        }
    }
}

// MARK: - Self Profile Editor Sheet

private struct ResidentProfileEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var about: String
    @State private var firstLifeAbout: String
    @State private var allowPublish: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    let onSave: (ResidentProfileEditDraft, @escaping (String?) -> Void) -> Void

    init(
        initialDraft: ResidentProfileEditDraft,
        onSave: @escaping (ResidentProfileEditDraft, @escaping (String?) -> Void) -> Void
    ) {
        _about = State(initialValue: initialDraft.about)
        _firstLifeAbout = State(initialValue: initialDraft.firstLifeAbout)
        _allowPublish = State(initialValue: initialDraft.allowPublish)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        AccessibleStatusBanner(errorMessage, role: .error)
                    }
                }

                Section("About (Second Life)") {
                    TextField("Tell other residents about yourself", text: $about, axis: .vertical)
                        .lineLimit(4 ... 10)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("profile_editor_about_field")
                }

                Section("First Life Notes") {
                    TextField("Optional first-life notes", text: $firstLifeAbout, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("profile_editor_first_life_field")
                }

                Section("Visibility") {
                    AccessibleSwitchRow(
                        title: "Show in search",
                        isOn: $allowPublish,
                        subtitle: "Allow other residents to find your profile in grid search."
                    )
                    .accessibilityIdentifier("profile_editor_publish_toggle")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: 44)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") {
                        isSaving = true
                        errorMessage = nil
                        let draft = ResidentProfileEditDraft(
                            about: about,
                            firstLifeAbout: firstLifeAbout,
                            allowPublish: allowPublish
                        )
                        onSave(draft) { error in
                            isSaving = false
                            if let error {
                                errorMessage = error
                            } else {
                                dismiss()
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    .accessibilityIdentifier("profile_editor_save_button")
                }
            }
        }
        .accessibilityIdentifier("resident_profile_editor_sheet")
    }
}
