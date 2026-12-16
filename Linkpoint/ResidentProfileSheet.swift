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
#if canImport(UIKit)
    import UIKit
#endif

struct ResidentProfileSheet: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let initialTarget: ResidentProfileTarget

    @State private var copiedId = false
    @State private var actionBanner: String?
    @State private var actionBannerIsError = false
    @State private var showingEditSheet = false
    @State private var showingSharePicker = false

    init(target: ResidentProfileTarget) {
        self.initialTarget = target
    }

    /// Reads live profile updates from `socialChatStore.profileTarget` or
    /// the observable profile cache while keeping the initial snapshot as a
    /// fallback when hosted without a valid UUID.
    private var profile: ResidentProfileTarget {
        if let active = socialChatStore.profileTarget, active.id == initialTarget.id {
            return active
        }
        if initialTarget.hasValidUUID {
            return socialChatStore.resolvedProfileTarget(
                id: initialTarget.id,
                fallbackName: initialTarget.displayName
            )
        }
        return initialTarget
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
        profile.isOnlineOverride ?? matchingFriend?.online
    }

    private var matchingNearby: NearbyResidentRow? {
        guard profile.hasValidUUID else { return nil }
        return socialChatStore.nearbyResidents.first(where: { $0.id == profile.id })
    }

    private var isMuted: Bool {
        profile.hasValidUUID
            && (socialChatStore.isResidentMuted(profile.id, name: resolvedName) || profile.isMuted)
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
        if !profile.fetchedGroups.isEmpty {
            return profile.fetchedGroups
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
            .navigationTitle(L10n.Screen.profile.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Common.done.key) {
                        socialChatStore.dismissProfile()
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("resident_profile_done_button")
                }
                if isSelf && profile.hasValidUUID {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L10n.Shell.Common.edit.key) {
                            showingEditSheet = true
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("resident_profile_edit_toolbar_button")
                    }
                }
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
            .sheet(isPresented: $showingSharePicker) {
                InventorySharePickerSheetView(
                    recipientId: profile.id,
                    recipientName: resolvedName
                ) { message in
                    actionBannerIsError = false
                    actionBanner = message
                }
            }
            .onAppear {
                if profile.hasValidUUID && profile.loadState == .loading {
                    socialChatStore.refreshProfile(id: profile.id, fallbackName: resolvedName)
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
                            Text(LocalizedStringKey("profile.badge.you"))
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
                        Text(AppLocalization.string("profile.born_on", locale: locale, placeholders: ["date": bornOn]))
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
                Text(L10n.Profile.yourAccount.key)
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
                Text(L10n.Profile.resident.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if isMuted {
                Text(L10n.Profile.mutedSuffix.key)
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.red)
            } else if let distance = matchingNearby?.distanceMetres ?? profile.distanceMeters {
                Text(AppLocalization.string("profile.distance_away", locale: locale, placeholders: ["distance": "\(Int(distance.rounded()))"]))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var actionsSection: some View {
        Section(L10n.Shell.Docked.actions.key) {
            if isSelf {
                if profile.hasValidUUID {
                    Button {
                        showingEditSheet = true
                    } label: {
                        Label(L10n.Shell.Ui.editProfile.key, systemImage: "pencil")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("resident_profile_edit_button")
                }
            } else if profile.hasValidUUID {
                Button {
                    let id = profile.id
                    let name = resolvedName
                    socialChatStore.dismissProfile()
                    dismiss()
                    socialChatStore.openIm(partnerId: id, partnerName: name)
                } label: {
                    Label(L10n.Shell.Ui.message.formatted(in: locale, ["v1": "\(resolvedName)"]), systemImage: "bubble.left.fill")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Ui.message.formatted(in: locale, ["v1": "\(resolvedName)"]))
                .accessibilityIdentifier("resident_profile_message_button")

                Button {
                    let id = profile.id
                    let name = resolvedName
                    socialChatStore.dismissProfile()
                    dismiss()
                    voiceStore.callResident(agentId: id, residentName: name)
                } label: {
                    Label(L10n.Shell.Ui.call.formatted(in: locale, ["v1": "\(resolvedName)"]), systemImage: "phone.fill")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(voiceStore.voiceConnecting || !voiceStore.voiceAvailability.permitsJoin)
                .accessibilityIdentifier("resident_profile_call_button")

                Button {
                    let target = PaymentTarget.resident(id: profile.id, name: resolvedName)
                    socialChatStore.dismissProfile()
                    dismiss()
                    commerceInventoryStore.openPaymentModal(target)
                } label: {
                    Label(L10n.Shell.Radar.payLinden.key, systemImage: "dollarsign.circle")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("resident_profile_pay_button")

                Button {
                    showingSharePicker = true
                } label: {
                    Label(L10n.Shell.Ui.shareInventory.key, systemImage: "gift")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Ui.shareInventoryWith.formatted(in: locale, ["v1": "\(resolvedName)"]))
                .accessibilityIdentifier("resident_profile_share_inventory_button")

                #if canImport(UIKit)
                    ResidentSocialActionsSection(
                        residentId: profile.id,
                        residentName: resolvedName,
                        isSelf: isSelf
                    )
                #endif
            }

            if profile.hasValidUUID {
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
                .accessibilityIdentifier("resident_profile_copy_uuid_button")
            }
        }
    }

    private var aboutSection: some View {
        Section(L10n.Shell.Ui.about.key) {
            switch profile.loadState {
            case .loading:
                AccessibleLoadingRow("Loading grid profile…", font: .subheadline)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("resident_profile_loading")

            case .loaded:
                if let bio = profile.bio, !bio.isEmpty {
                    Text(bio)
                        .linkpointFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(LocalizedStringKey("profile.bio.empty"))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let firstLife = profile.firstLifeBio, !firstLife.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Profile.firstLife.key)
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
                Text(L10n.Profile.gridProfileUnavailable.key)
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
            Section(L10n.Shell.Ui.picks.formatted(in: locale, ["v1": "\(profile.picks.count)"])) {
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
        Section(L10n.Shell.Ui.groups.formatted(in: locale, ["v1": "\(displayedGroups.count)"])) {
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
        Section(L10n.Shell.Ui.residentDetails.key) {
            LabeledContent(L10n.Shell.Ui.distance.key, value: distanceText)
            if profile.hasValidUUID {
                LabeledContent(L10n.Shell.Ui.residentId.key) {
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

    // MARK: - Helpers

    private func copyResidentUuid() {
        let uuidString = profile.id.uuidString.lowercased()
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
    @Environment(\.locale) private var locale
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

                Section(L10n.Shell.Ui.aboutSecondLife.key) {
                    AccessibleLabeledTextField(
                        "About (Second Life)",
                        text: $about,
                        prompt: "Tell other residents about yourself",
                        axis: .vertical,
                        accessibilityIdentifier: "profile_editor_about_field"
                    )
                    .lineLimit(4 ... 10)
                }

                Section(L10n.Shell.Ui.firstLifeNotes.key) {
                    AccessibleLabeledTextField(
                        "First Life Notes",
                        text: $firstLifeAbout,
                        prompt: "Optional first-life notes",
                        axis: .vertical,
                        accessibilityIdentifier: "profile_editor_first_life_field"
                    )
                    .lineLimit(3 ... 8)
                }

                Section(L10n.Shell.Ui.visibility.key) {
                    AccessibleSwitchRow(
                        title: L10n.Shell.Ui.showInSearch.localized(in: locale),
                        isOn: $allowPublish,
                        summary: "Allow other residents to find your profile in grid search."
                    )
                    .accessibilityIdentifier("profile_editor_publish_toggle")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Ui.editProfile.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel.key) { dismiss() }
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
