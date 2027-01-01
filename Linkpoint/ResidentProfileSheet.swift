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
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(ContactSetsStore.self) private var contactSetsStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let initialTarget: ResidentProfileTarget

    @State private var copiedId = false
    @State private var actionFeedback: AsyncActionFeedback = .idle
    @State private var showingEditSheet = false
    @State private var showingSharePicker = false
    @State private var showingContactSetPicker = false
    @State private var showingAliasEditor = false
    @State private var selectedPick: ResidentProfilePick?
    @State private var selectedClassified: ResidentProfileClassified?
    @State private var editingPickDraft: ResidentProfilePickDraft?
    @State private var editingClassifiedDraft: ResidentProfileClassifiedDraft?
    @State private var notesDraft = ""
    @State private var notesSyncedFromGrid = false
    @State private var isSavingNotes = false
    @State private var notesStatusMessage: String?
    @State private var notesStatusIsError = false

    private func postActionBanner(_ message: String, isError: Bool = false) {
        let running = actionFeedback.transitioned(to: .running(label: nil)) ?? .running(label: nil)
        let terminal: AsyncActionFeedback = isError ? .error(message: message) : .success(message: message)
        actionFeedback = running.transitioned(to: terminal) ?? terminal
    }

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
        List {
            headerSection

            if actionFeedback.isTerminalBanner,
               let resolvedBanner = resolvedFeedbackMessage571(actionFeedback) {
                let plan = asyncFeedbackPresentationPlan571(
                    feedback: actionFeedback,
                    hasRetryHandler: false,
                    hasDismissHandler: true,
                    sceneIsActive: scenePhase == .active,
                    reduceMotion: reduceMotion
                )
                Section {
                    // Session 2124: ThemedInline
                    // adoption, first census
                    // site in file; dynamic
                    // error/status -> error
                    // assertive / neutral
                    // polite, no override, no
                    // bottom action, touch
                    // target frame kept,
                    // incumbent default
                    // .footnote explicit, no
                    // banner identifier
                    // existed.
                    let feedbackBannerPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: plan.kind == .error
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: resolvedBanner,
                        tone: feedbackBannerPlan.tone,
                        announcementOverride:
                            feedbackBannerPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .frame(minHeight: plan.minimumTouchTargetPoints)
                }
            }

            actionsSection
            aboutSection
            picksSection
            classifiedsSection
            notesSection
            groupsSection
            detailsSection
        }
        .linkpointFormSurface()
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
                    allowPublish: profile.allowPublish,
                    imageId: profile.imageId,
                    firstLifeImageId: profile.firstLifeImageId,
                    profileUrl: profile.profileUrl ?? ""
                ),
                onSave: { draft, completion in
                    socialChatStore.updateOwnProfile(draft) { outcome in
                        switch outcome {
                        case .live:
                            postActionBanner("Profile updated.", isError: false)
                            completion(nil)
                        case .unsupported(let reason), .failed(let reason):
                            completion(reason)
                        }
                    }
                }
            )
        }
        .sheet(item: $selectedPick) { pick in
            ResidentProfilePickDetailSheet(
                pick: pick,
                isSelf: isSelf,
                onTeleport: {
                    selectedPick = nil
                    teleportToLocation(
                        name: pick.name,
                        simName: pick.simName,
                        coords: pick.directoryCoords
                    )
                },
                onShowOnMap: {
                    selectedPick = nil
                    showLocationOnMap(
                        name: pick.name,
                        simName: pick.simName,
                        coords: pick.directoryCoords
                    )
                },
                onEdit: {
                    selectedPick = nil
                    let draft = ResidentProfilePickDraft(from: pick)
                    Task { @MainActor in
                        editingPickDraft = draft
                    }
                },
                onDelete: {
                    let outcome = await socialChatStore.deletePick(pickId: pick.id)
                    switch outcome {
                    case .live:
                        selectedPick = nil
                        postActionBanner("Pick deleted.", isError: false)
                        return nil
                    case .unsupported(let reason), .failed(let reason):
                        return reason
                    }
                }
            )
        }
        .sheet(item: $selectedClassified) { classified in
            ResidentProfileClassifiedDetailSheet(
                classified: classified,
                isSelf: isSelf,
                onTeleport: {
                    selectedClassified = nil
                    teleportToLocation(
                        name: classified.name,
                        simName: classified.simName,
                        coords: classified.directoryCoords
                    )
                },
                onShowOnMap: {
                    selectedClassified = nil
                    showLocationOnMap(
                        name: classified.name,
                        simName: classified.simName,
                        coords: classified.directoryCoords
                    )
                },
                onEdit: {
                    selectedClassified = nil
                    let draft = ResidentProfileClassifiedDraft(from: classified)
                    Task { @MainActor in
                        editingClassifiedDraft = draft
                    }
                },
                onDelete: {
                    let outcome = await socialChatStore.deleteClassified(classifiedId: classified.id)
                    switch outcome {
                    case .live:
                        selectedClassified = nil
                        postActionBanner("Classified deleted.", isError: false)
                        return nil
                    case .unsupported(let reason), .failed(let reason):
                        return reason
                    }
                }
            )
        }
        .sheet(item: $editingPickDraft) { draft in
            ResidentProfilePickEditorSheet(initialDraft: draft) { updatedDraft in
                let outcome = await socialChatStore.savePick(updatedDraft)
                switch outcome {
                case .live:
                    postActionBanner(
                        updatedDraft.isNew ? "Pick added." : "Pick updated.",
                        isError: false
                    )
                    return nil
                case .unsupported(let reason), .failed(let reason):
                    return reason
                }
            }
            .environment(commerceInventoryStore)
        }
        .sheet(item: $editingClassifiedDraft) { draft in
            ResidentProfileClassifiedEditorSheet(initialDraft: draft) { updatedDraft in
                let outcome = await socialChatStore.saveClassified(updatedDraft)
                switch outcome {
                case .live:
                    postActionBanner(
                        updatedDraft.isNew ? "Classified published." : "Classified updated.",
                        isError: false
                    )
                    return nil
                case .unsupported(let reason), .failed(let reason):
                    return reason
                }
            }
            .environment(commerceInventoryStore)
        }
        .sheet(isPresented: $showingSharePicker) {
            InventorySharePickerSheetView(
                recipientId: profile.id,
                recipientName: resolvedName
            ) { message in
                postActionBanner(message, isError: false)
            }
        }
        .sheet(isPresented: $showingContactSetPicker) {
            ResidentContactSetPickerSheet(
                residentId: profile.id,
                residentName: resolvedName
            )
        }
        .sheet(isPresented: $showingAliasEditor) {
            ResidentAliasEditorSheet(
                residentId: profile.id,
                residentName: resolvedName
            )
        }
        .onAppear {
            if profile.hasValidUUID && profile.loadState == .loading {
                socialChatStore.refreshProfile(id: profile.id, fallbackName: resolvedName)
            }
        }
        .task(id: profile.id) {
            guard profile.hasValidUUID else { return }
            if let existingNotes = profile.notes {
                notesDraft = existingNotes
                notesSyncedFromGrid = true
            } else {
                notesSyncedFromGrid = false
                if socialChatStore.hasActiveSession {
                    let outcome = await socialChatStore.loadNotes(for: profile.id)
                    if case .live(let fetchedNotes) = outcome {
                        notesDraft = fetchedNotes
                        notesSyncedFromGrid = true
                    }
                }
            }
        }
        .onChange(of: profile.notes) { _, newNotes in
            guard let newNotes, !notesSyncedFromGrid else { return }
            notesDraft = newNotes
            notesSyncedFromGrid = true
        }
        .linkpointSheetChrome(
            title: L10n.Screen.profile,
            showsDismissButton: false
        )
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
                        Text(
                            profile.hasValidUUID && !isSelf
                                ? contactSetsStore.displayName(for: profile.id, gridName: resolvedName)
                                : resolvedName
                        )
                        .linkpointFont(.title3)
                        .fontWeight(.bold)
                        .linkpointHeading(.h1)
                        if isSelf {
                            Text(LocalizedStringKey("profile.badge.you"))
                                .linkpointFont(.caption)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.2))
                                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        }
                    }

                    if profile.hasValidUUID, !isSelf,
                       let gridSubtitle = contactSetsStore.secondaryGridName(for: profile.id, gridName: resolvedName) {
                        Text(verbatim: gridSubtitle)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if profile.hasValidUUID, !isSelf {
                        ContactSetBadgesRow(sets: contactSetsStore.sets(for: profile.id), maxVisible: 3)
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
                .foregroundStyle(isOnline == true ? theme.extra.ok.color : Color.secondary)
            } else {
                Text(L10n.Profile.resident.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if isMuted {
                Text(L10n.Profile.mutedSuffix.key)
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.error.color)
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

                Button {
                    showingContactSetPicker = true
                } label: {
                    Label(L10n.Shell.Contacts.addToContactSet.key, systemImage: "tag.fill")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("resident_profile_contact_sets_button")

                Button {
                    showingAliasEditor = true
                } label: {
                    Label(
                        contactSetsStore.alias(for: profile.id) == nil ? "Set Alias" : "Edit Alias",
                        systemImage: "person.text.rectangle"
                    )
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("resident_profile_set_alias_button")

                #if canImport(UIKit)
                    ResidentSocialActionsSection(
                        residentId: profile.id,
                        residentName: resolvedName,
                        isSelf: isSelf
                    )
                #endif

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.Shell.QuickPrefs.avatarRender.key)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                    Picker(
                        L10n.Shell.QuickPrefs.avatarRender.localized(in: locale),
                        selection: Binding(
                            get: { renderingSettingsStore.avatarRenderSetting(for: profile.id) },
                            set: { nextSetting in
                                let accepted = renderingSettingsStore.setAvatarRenderSetting(
                                    nextSetting,
                                    for: profile.id,
                                    name: resolvedName,
                                    selfAvatarId: lifecycleStore.selfId
                                )
                                if accepted {
                                    postActionBanner("Set \(resolvedName) to \(nextSetting.label).")
                                } else {
                                    postActionBanner(
                                        "Could not update render setting for \(resolvedName).",
                                        isError: true
                                    )
                                }
                            }
                        )
                    ) {
                        ForEach(AvatarRenderSetting.allCases, id: \.self) { setting in
                            Text(AvatarRenderOverrideLabels.settingLabel(setting, locale: locale)).tag(setting)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("resident_profile_avatar_render_picker")
                    Text(L10n.Shell.QuickPrefs.avatarRenderOverridesComplexity.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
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
                .accessibilityValue(
                    ProfileClassifiedAndUuidClipLabels
                        .localized(in: locale).residentUuidClipLabel
                )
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

                let hasFirstLifeBio = !(profile.firstLifeBio ?? "").isEmpty
                if hasFirstLifeBio || profile.firstLifeImageId != nil {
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
                        if let firstLife = profile.firstLifeBio, !firstLife.isEmpty {
                            Text(firstLife)
                                .linkpointFont(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if let rawUrl = profile.profileUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawUrl.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Profile.webProfile.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let normalized = AgentProfileUpdateCodec.normalizedProfileUrl(rawUrl),
                           let destination = URL(string: normalized) {
                            Link(destination: destination) {
                                HStack(spacing: 6) {
                                    Image(systemName: "globe")
                                        .foregroundStyle(Color.accentColor)
                                    Text(normalized)
                                        .linkpointFont(.subheadline)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    DirectionalIcon(.externalLink)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .accessibilityLabel(L10n.Profile.openWebProfile.formatted(in: locale, ["url": normalized]))
                            .accessibilityIdentifier("resident_profile_web_url_link")
                        } else {
                            Text(rawUrl)
                                .linkpointFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("resident_profile_web_url_text")
                        }
                    }
                    .padding(.vertical, 2)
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
        if !profile.picks.isEmpty || isSelf || profile.picksLoadState.isRetryable || profile.picksLoadState.kind == .loading {
            Section(L10n.Shell.Ui.picks.formatted(in: locale, ["v1": "\(profile.picks.count)"])) {
                if profile.picksLoadState.isRetryable {
                    AsyncLoadStateView(
                        state: profile.picksLoadState,
                        accessibilityIdentifierPrefix: "profile_picks",
                        onRetry: {
                            socialChatStore.refreshProfile(id: profile.id, fallbackName: resolvedName)
                        },
                        content: { _ in
                            EmptyView()
                        }
                    )
                } else if profile.picksLoadState.kind == .loading && profile.picks.isEmpty {
                    AsyncLoadStateView(
                        state: profile.picksLoadState,
                        loadingMessage: "Loading picks…",
                        accessibilityIdentifierPrefix: "profile_picks"
                    ) { _ in
                        EmptyView()
                    }
                }

                if profile.picks.isEmpty {
                    if !profile.picksLoadState.isRetryable && profile.picksLoadState.kind != .loading {
                        Text(L10n.Profile.noPicks.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(profile.picks) { pick in
                        Button {
                            selectedPick = pick
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                ProfileAssetImageView(
                                    assetId: pick.snapshotId,
                                    size: CGSize(width: 56, height: 56),
                                    cornerRadius: 8,
                                    fallbackInitials: nil,
                                    placeholderSystemImage: "mappin.and.ellipse",
                                    accessibilityDescription: "Pick image for \(pick.name.isEmpty ? "Untitled Pick" : pick.name)"
                                )
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(pick.name.isEmpty ? "Untitled Pick" : pick.name)
                                        .linkpointFont(.body)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.primary)
                                    if !pick.simName.isEmpty {
                                        Text(pick.simName)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if !pick.description.isEmpty {
                                        Text(pick.description)
                                            .linkpointFont(.footnote)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 4)
                                DirectionalIcon(.chevronForward)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(pickRowAccessibilityLabel(pick))
                        .accessibilityHint(L10n.Profile.pickRowHint.key)
                        .accessibilityIdentifier("resident_profile_pick_row_\(pick.id.uuidString.lowercased())")
                    }
                }

                if isSelf && profile.hasValidUUID {
                    Button {
                        editingPickDraft = makeNewPickDraft()
                    } label: {
                        Label(L10n.Profile.addPick.key, systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityLabel(L10n.Profile.addPick.key)
                    .accessibilityIdentifier("resident_profile_add_pick_button")
                }
            }
        }
    }

    @ViewBuilder
    private var classifiedsSection: some View {
        if !profile.classifieds.isEmpty || isSelf || profile.classifiedsLoadState.isRetryable || profile.classifiedsLoadState.kind == .loading {
            Section(L10n.Profile.classifiedsCount.formatted(in: locale, ["v1": "\(profile.classifieds.count)"])) {
                if profile.classifiedsLoadState.isRetryable {
                    AsyncLoadStateView(
                        state: profile.classifiedsLoadState,
                        accessibilityIdentifierPrefix: "profile_classifieds",
                        onRetry: {
                            socialChatStore.refreshProfile(id: profile.id, fallbackName: resolvedName)
                        },
                        content: { _ in
                            EmptyView()
                        }
                    )
                } else if profile.classifiedsLoadState.kind == .loading && profile.classifieds.isEmpty {
                    AsyncLoadStateView(
                        state: profile.classifiedsLoadState,
                        loadingMessage: "Loading classifieds…",
                        accessibilityIdentifierPrefix: "profile_classifieds"
                    ) { _ in
                        EmptyView()
                    }
                }

                if profile.classifieds.isEmpty {
                    if !profile.classifiedsLoadState.isRetryable && profile.classifiedsLoadState.kind != .loading {
                        Text(L10n.Profile.noClassifieds.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(profile.classifieds) { classified in
                        Button {
                            selectedClassified = classified
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                ProfileAssetImageView(
                                    assetId: classified.snapshotId,
                                    size: CGSize(width: 56, height: 56),
                                    cornerRadius: 8,
                                    fallbackInitials: nil,
                                    placeholderSystemImage: "megaphone",
                                    accessibilityDescription: "Classified image for \(classified.name.isEmpty ? "Untitled Classified" : classified.name)"
                                )
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(classified.name.isEmpty ? "Untitled Classified" : classified.name)
                                        .linkpointFont(.body)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.primary)
                                    HStack(spacing: 8) {
                                        Text("L$\(classified.priceForListing)")
                                            .linkpointFont(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.accentColor)
                                        if !classified.simName.isEmpty {
                                            Text(classified.simName)
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    if !classified.description.isEmpty {
                                        Text(classified.description)
                                            .linkpointFont(.footnote)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 4)
                                DirectionalIcon(.chevronForward)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(classifiedRowAccessibilityLabel(classified))
                        .accessibilityHint(L10n.Profile.classifiedRowHint.key)
                        .accessibilityIdentifier("resident_profile_classified_row_\(classified.id.uuidString.lowercased())")
                    }
                }

                if isSelf && profile.hasValidUUID {
                    Button {
                        editingClassifiedDraft = makeNewClassifiedDraft()
                    } label: {
                        Label(L10n.Profile.addClassified.key, systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityLabel(L10n.Profile.addClassified.key)
                    .accessibilityIdentifier("resident_profile_add_classified_button")
                }
            }
        }
    }

    @ViewBuilder
    private var notesSection: some View {
        if profile.hasValidUUID {
            Section(L10n.Profile.notes.key) {
                if let notesStatusMessage {
                    // Mirror c1185: ThemedInline
                    // adoption; dynamic
                    // error/status -> error
                    // assertive / neutral
                    // polite, no override, no
                    // bottom action, incumbent
                    // default .footnote
                    // explicit,
                    // resident_profile_notes_
                    // status_banner kept.
                    let notesBannerPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: notesStatusIsError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: notesStatusMessage,
                        tone: notesBannerPlan.tone,
                        announcementOverride:
                            notesBannerPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("resident_profile_notes_status_banner")
                }

                // Bevel per-field adoption
                // (s2162): the resident
                // profile notes well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // line limit, save action
                // and status banner above
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Profile.notes.localized(in: locale),
                    text: $notesDraft,
                    prompt: "Add private reminders about this resident",
                    axis: .vertical,
                    accessibilityIdentifier: "resident_profile_notes_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3 ... 8)

                Button {
                    if let error = ResidentProfileWriteValidator.validateNotes(notesDraft) {
                        notesStatusMessage = error
                        notesStatusIsError = true
                        return
                    }
                    isSavingNotes = true
                    notesStatusMessage = nil
                    notesStatusIsError = false
                    let textToSave = notesDraft
                    Task { @MainActor in
                        let outcome = await socialChatStore.saveNotes(textToSave, for: profile.id)
                        isSavingNotes = false
                        switch outcome {
                        case .live(let saved):
                            notesDraft = saved
                            notesSyncedFromGrid = true
                            notesStatusMessage = "Notes saved."
                            notesStatusIsError = false
                        case .unsupported(let reason), .failed(let reason):
                            notesStatusMessage = reason
                            notesStatusIsError = true
                        }
                    }
                } label: {
                    Label(
                        isSavingNotes ? "Saving…" : L10n.Profile.saveNotes.localized(in: locale),
                        systemImage: "square.and.arrow.down"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(isSavingNotes || !socialChatStore.hasActiveSession)
                .accessibilityLabel(L10n.Profile.saveNotes.key)
                .accessibilityIdentifier("resident_profile_save_notes_button")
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

    private func makeNewPickDraft() -> ResidentProfilePickDraft {
        let regionName = lifecycleStore.activeShellSession?.regionName ?? ""
        let parcelName = teleportStore.currentParcel?.name ?? ""
        let globalPos = ResidentGlobalPosition.from(
            regionHandle: teleportStore.minimapSnapshot?.regionHandle ?? 0,
            localPosition: teleportStore.minimapSnapshot?.selfPosition
        )
        return ResidentProfilePickDraft(
            name: parcelName.isEmpty ? regionName : parcelName,
            simName: regionName,
            parcelName: parcelName,
            posGlobal: globalPos,
            isNew: true
        )
    }

    private func makeNewClassifiedDraft() -> ResidentProfileClassifiedDraft {
        let regionName = lifecycleStore.activeShellSession?.regionName ?? ""
        let parcelName = teleportStore.currentParcel?.name ?? ""
        let globalPos = ResidentGlobalPosition.from(
            regionHandle: teleportStore.minimapSnapshot?.regionHandle ?? 0,
            localPosition: teleportStore.minimapSnapshot?.selfPosition
        )
        return ResidentProfileClassifiedDraft(
            name: parcelName.isEmpty ? regionName : parcelName,
            simName: regionName,
            parcelName: parcelName,
            posGlobal: globalPos,
            isNew: true
        )
    }

    private func teleportToLocation(
        name: String,
        simName: String,
        coords: MapSearchTeleportPolicy.DirectoryCoords
    ) {
        socialChatStore.dismissProfile()
        dismiss()
        navigationCoordinator.teleportFromInspector(
            name: name,
            simName: simName,
            coords: coords
        )
    }

    private func showLocationOnMap(
        name: String,
        simName: String,
        coords: MapSearchTeleportPolicy.DirectoryCoords
    ) {
        navigationCoordinator.focusWorldMap(
            name: name,
            simName: simName,
            coords: coords
        )
        socialChatStore.dismissProfile()
        dismiss()
        shellCommandRouter.send(.openWorldMap)
    }

    private func pickRowAccessibilityLabel(_ pick: ResidentProfilePick) -> String {
        let title = pick.name.isEmpty ? "Untitled Pick" : pick.name
        if pick.simName.isEmpty {
            return "Pick: \(title)"
        }
        return "Pick: \(title), region \(pick.simName)"
    }

    private func classifiedRowAccessibilityLabel(_ classified: ResidentProfileClassified) -> String {
        let title = classified.name.isEmpty ? "Untitled Classified" : classified.name
        if classified.simName.isEmpty {
            return "Classified: \(title), L$\(classified.priceForListing)"
        }
        return "Classified: \(title), L$\(classified.priceForListing), region \(classified.simName)"
    }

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
            // Mirror cycle 1018 (Android efdff931
            // ProfileTexturePreview): a BoM sentinel names a
            // bake slot, never a fetchable profile/pick image.
            guard let assetId, assetId != ResidentProfile.nilUUID,
                !AvatarTextureSlots.isBomSentinel(assetId)
            else { return }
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

// MARK: - Pick Detail Sheet

private struct ResidentProfilePickDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let pick: ResidentProfilePick
    let isSelf: Bool
    let onTeleport: () -> Void
    let onShowOnMap: () -> Void
    let onEdit: () -> Void
    let onDelete: () async -> String?

    @State private var showingDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    private var coords: MapSearchTeleportPolicy.DirectoryCoords {
        pick.directoryCoords
    }

    private var canTeleport: Bool {
        pick.inspectorTeleport != .unavailable
    }

    private var displayTitle: String {
        pick.name.isEmpty ? "Untitled Pick" : pick.name
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    ProfileAssetImageView(
                        assetId: pick.snapshotId,
                        size: CGSize(width: 240, height: 150),
                        cornerRadius: 12,
                        fallbackInitials: nil,
                        placeholderSystemImage: "mappin.and.ellipse",
                        accessibilityDescription: "Pick snapshot for \(displayTitle)"
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                Text(displayTitle)
                    .linkpointFont(.title3)
                    .fontWeight(.bold)
                    .linkpointHeading(.h1)

                if !pick.simName.isEmpty {
                    LabeledContent(L10n.Profile.region.key, value: pick.simName)
                }
                if coords.hasPosition {
                    LabeledContent(
                        L10n.Profile.coordinates.key,
                        value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                    )
                }
            }

            if !pick.description.isEmpty {
                Section(L10n.Parcel.description.key) {
                    Text(pick.description)
                        .linkpointFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section(L10n.Profile.locationActions.key) {
                Button {
                    onTeleport()
                } label: {
                    Label(L10n.Screen.teleport.key, systemImage: "figure.walk")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canTeleport)
                .accessibilityLabel(L10n.Profile.teleportToA11y.formatted(in: locale, ["title": displayTitle]))
                .accessibilityIdentifier("pick_detail_teleport_button")

                Button {
                    onShowOnMap()
                } label: {
                    Label(L10n.Profile.showOnMap.key, systemImage: "map")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!coords.hasPosition)
                .accessibilityLabel(L10n.Profile.showOnWorldMapA11y.formatted(in: locale, ["title": displayTitle]))
                .accessibilityIdentifier("pick_detail_show_on_map_button")
            }

            if isSelf {
                Section {
                    if let deleteError {
                        // s2125: ThemedInline
                        // adoption; pick-detail
                        // delete error -> .error
                        // assertive, no override,
                        // no bottom action,
                        // incumbent default
                        // .footnote explicit, no
                        // banner identifier
                        // existed.
                        let pickDeleteErrorPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: deleteError,
                            tone: pickDeleteErrorPlan.tone,
                            announcementOverride:
                                pickDeleteErrorPlan
                                .announcementOverride,
                            font: .footnote
                        )
                    }

                    Button {
                        onEdit()
                    } label: {
                        Label(L10n.Profile.editPick.key, systemImage: "pencil")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDeleting)
                    .accessibilityLabel(L10n.Profile.editPick.key)
                    .accessibilityIdentifier("pick_detail_edit_button")

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label(
                            isDeleting ? "Deleting…" : L10n.Profile.deletePick.localized(in: locale),
                            systemImage: "trash"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDeleting)
                    .accessibilityLabel(L10n.Profile.deletePick.key)
                    .accessibilityIdentifier("pick_detail_delete_button")
                }
            }
        }
        .linkpointFormSurface()
        .alert(L10n.Profile.deletePick.key, isPresented: $showingDeleteConfirmation) {
            Button(L10n.Common.cancel.key, role: .cancel) {}
            Button(L10n.Profile.deletePick.key, role: .destructive) {
                isDeleting = true
                deleteError = nil
                Task { @MainActor in
                    let error = await onDelete()
                    isDeleting = false
                    if let error {
                        deleteError = error
                    } else {
                        dismiss()
                    }
                }
            }
        } message: {
            Text(L10n.Profile.deletePickConfirmMessage.formatted(in: locale, ["title": displayTitle]))
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Shell.Common.done.key) {
                    dismiss()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("pick_detail_done_button")
            }
        }
        .linkpointSheetChrome(
            title: L10n.Profile.pick,
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_profile_pick_detail_sheet")
    }
}

// MARK: - Classified Detail Sheet

private struct ResidentProfileClassifiedDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let classified: ResidentProfileClassified
    let isSelf: Bool
    let onTeleport: () -> Void
    let onShowOnMap: () -> Void
    let onEdit: () -> Void
    let onDelete: () async -> String?

    @State private var showingDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    private var coords: MapSearchTeleportPolicy.DirectoryCoords {
        classified.directoryCoords
    }

    private var canTeleport: Bool {
        classified.inspectorTeleport != .unavailable
    }

    private var displayTitle: String {
        classified.name.isEmpty ? "Untitled Classified" : classified.name
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    ProfileAssetImageView(
                        assetId: classified.snapshotId,
                        size: CGSize(width: 240, height: 150),
                        cornerRadius: 12,
                        fallbackInitials: nil,
                        placeholderSystemImage: "megaphone",
                        accessibilityDescription: "Classified snapshot for \(displayTitle)"
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                Text(displayTitle)
                    .linkpointFont(.title3)
                    .fontWeight(.bold)
                    .linkpointHeading(.h1)

                LabeledContent(L10n.Profile.price.key, value: "L$\(classified.priceForListing)")
                LabeledContent(L10n.Profile.category.key, value: classified.categoryLabel)
                LabeledContent(L10n.Profile.maturity.key, value: classified.maturityLabel)
                if !classified.simName.isEmpty {
                    LabeledContent(L10n.Profile.region.key, value: classified.simName)
                }
                if !classified.parcelName.isEmpty {
                    LabeledContent(L10n.Screen.parcel.key, value: classified.parcelName)
                }
                if coords.hasPosition {
                    LabeledContent(
                        L10n.Profile.coordinates.key,
                        value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                    )
                }
            }

            if !classified.description.isEmpty {
                Section(L10n.Parcel.description.key) {
                    Text(classified.description)
                        .linkpointFont(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section(L10n.Profile.locationActions.key) {
                Button {
                    onTeleport()
                } label: {
                    Label(L10n.Screen.teleport.key, systemImage: "figure.walk")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canTeleport)
                .accessibilityLabel(L10n.Profile.teleportToA11y.formatted(in: locale, ["title": displayTitle]))
                .accessibilityIdentifier("classified_detail_teleport_button")

                Button {
                    onShowOnMap()
                } label: {
                    Label(L10n.Profile.showOnMap.key, systemImage: "map")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(!coords.hasPosition)
                .accessibilityLabel(L10n.Profile.showOnWorldMapA11y.formatted(in: locale, ["title": displayTitle]))
                .accessibilityIdentifier("classified_detail_show_on_map_button")
            }

            if isSelf {
                Section {
                    if let deleteError {
                        // c1186: ThemedInline
                        // adoption; classified-
                        // detail delete error
                        // -> .error assertive,
                        // no override, no
                        // bottom action,
                        // incumbent default
                        // .footnote explicit,
                        // no banner identifier
                        // existed.
                        let classifiedDeleteErrorPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: deleteError,
                            tone: classifiedDeleteErrorPlan.tone,
                            announcementOverride:
                                classifiedDeleteErrorPlan
                                .announcementOverride,
                            font: .footnote
                        )
                    }

                    Button {
                        onEdit()
                    } label: {
                        Label(L10n.Profile.editClassified.key, systemImage: "pencil")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDeleting)
                    .accessibilityLabel(L10n.Profile.editClassified.key)
                    .accessibilityIdentifier("classified_detail_edit_button")

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label(
                            isDeleting ? "Deleting…" : L10n.Profile.deleteClassified.localized(in: locale),
                            systemImage: "trash"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isDeleting)
                    .accessibilityLabel(L10n.Profile.deleteClassified.key)
                    .accessibilityIdentifier("classified_detail_delete_button")
                }
            }
        }
        .linkpointFormSurface()
        .alert(L10n.Profile.deleteClassified.key, isPresented: $showingDeleteConfirmation) {
            Button(L10n.Common.cancel.key, role: .cancel) {}
            Button(L10n.Profile.deleteClassified.key, role: .destructive) {
                isDeleting = true
                deleteError = nil
                Task { @MainActor in
                    let error = await onDelete()
                    isDeleting = false
                    if let error {
                        deleteError = error
                    } else {
                        dismiss()
                    }
                }
            }
        } message: {
            Text(L10n.Profile.deleteClassifiedConfirmMessage.formatted(in: locale, ["title": displayTitle]))
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Shell.Common.done.key) {
                    dismiss()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("classified_detail_done_button")
            }
        }
        .linkpointSheetChrome(
            title: L10n.Profile.classified,
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_profile_classified_detail_sheet")
    }
}

// MARK: - Self Profile Editor Sheet

private struct ResidentProfileEditorSheet: View {
    private enum PhotoTarget: String, Identifiable {
        case secondLife
        case firstLife

        var id: String { rawValue }

        var pickerTitle: String {
            switch self {
            case .secondLife: return "Choose Second Life Photo"
            case .firstLife: return "Choose First Life Photo"
            }
        }
    }

    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    @State private var about: String
    @State private var firstLifeAbout: String
    @State private var allowPublish: Bool
    @State private var imageId: UUID?
    @State private var firstLifeImageId: UUID?
    @State private var profileUrl: String
    @State private var activePhotoPicker: PhotoTarget?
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
        _imageId = State(initialValue: initialDraft.imageId)
        _firstLifeImageId = State(initialValue: initialDraft.firstLifeImageId)
        _profileUrl = State(initialValue: initialDraft.profileUrl)
        self.onSave = onSave
    }

    var body: some View {
        Form {
            if let errorMessage {
                Section {
                    // s2126: ThemedInline
                    // adoption; profile-
                    // editor error
                    // -> .error assertive,
                    // no override, no
                    // bottom action,
                    // incumbent default
                    // .footnote explicit,
                    // no banner identifier
                    // existed.
                    let profileEditorErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: profileEditorErrorPlan.tone,
                        announcementOverride:
                            profileEditorErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }

            Section(L10n.Profile.photos.key) {
                photoEditorRow(
                    title: "Second Life Photo",
                    assetId: imageId,
                    chooseIdentifier: "profile_editor_choose_sl_photo_button",
                    clearIdentifier: "profile_editor_clear_sl_photo_button",
                    onChoose: { activePhotoPicker = .secondLife },
                    onClear: { imageId = nil }
                )

                photoEditorRow(
                    title: "First Life Photo",
                    assetId: firstLifeImageId,
                    chooseIdentifier: "profile_editor_choose_fl_photo_button",
                    clearIdentifier: "profile_editor_clear_fl_photo_button",
                    onChoose: { activePhotoPicker = .firstLife },
                    onClear: { firstLifeImageId = nil }
                )
            }

            Section(L10n.Shell.Ui.aboutSecondLife.key) {
                // Bevel per-field adoption
                // (c1213): the profile editor
                // about well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // line limit, photo rows and
                // save action untouched.
                AccessibleLabeledTextField(
                    "About (Second Life)",
                    text: $about,
                    prompt: "Tell other residents about yourself",
                    axis: .vertical,
                    accessibilityIdentifier: "profile_editor_about_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(4 ... 10)
            }

            Section(L10n.Shell.Ui.firstLifeNotes.key) {
                // Bevel per-field adoption
                // (s2163): the profile editor
                // first-life well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // line limit, web URL field
                // and save action untouched.
                AccessibleLabeledTextField(
                    "First Life Notes",
                    text: $firstLifeAbout,
                    prompt: "Optional first-life notes",
                    axis: .vertical,
                    accessibilityIdentifier: "profile_editor_first_life_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3 ... 8)
            }

            Section(L10n.Profile.webProfile.key) {
                // Bevel per-field adoption
                // (s2164): the profile editor
                // web URL well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // URL keyboard, autocap,
                // autocorrection, visibility
                // toggle and save action
                // untouched.
                AccessibleLabeledTextField(
                    "Profile Web URL",
                    text: $profileUrl,
                    prompt: "https://example.com",
                    accessibilityIdentifier: "profile_editor_web_url_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                #if canImport(UIKit)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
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
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
                    .disabled(isSaving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "Saving…" : "Save") {
                    if let urlError = AgentProfileUpdateCodec.validateProfileUrl(profileUrl) {
                        errorMessage = urlError
                        return
                    }
                    isSaving = true
                    errorMessage = nil
                    let draft = ResidentProfileEditDraft(
                        about: about,
                        firstLifeAbout: firstLifeAbout,
                        allowPublish: allowPublish,
                        imageId: imageId,
                        firstLifeImageId: firstLifeImageId,
                        profileUrl: AgentProfileUpdateCodec.normalizedProfileUrl(profileUrl) ?? ""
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
        .sheet(item: $activePhotoPicker) { target in
            InventoryAssetPickerSheetView(
                assetType: InventoryAssetPickerLogic.assetTexture,
                title: target.pickerTitle,
                onSelect: { assetId, _ in
                    switch target {
                    case .secondLife:
                        imageId = assetId
                    case .firstLife:
                        firstLifeImageId = assetId
                    }
                    activePhotoPicker = nil
                },
                onDismiss: {
                    activePhotoPicker = nil
                }
            )
            .environment(commerceInventoryStore)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.editProfile,
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_profile_editor_sheet")
    }

    @ViewBuilder
    private func photoEditorRow(
        title: String,
        assetId: UUID?,
        chooseIdentifier: String,
        clearIdentifier: String,
        onChoose: @escaping () -> Void,
        onClear: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            ProfileAssetImageView(
                assetId: assetId,
                size: CGSize(width: 56, height: 56),
                cornerRadius: 10,
                fallbackInitials: nil,
                placeholderSystemImage: "photo",
                accessibilityDescription: title
            )
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                HStack(spacing: 8) {
                    Button(L10n.Profile.chooseTexture.key, action: onChoose)
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(isSaving)
                        .accessibilityLabel(L10n.Profile.chooseTextureFor.formatted(in: locale, ["title": title]))
                        .accessibilityIdentifier(chooseIdentifier)

                    if assetId != nil {
                        Button(L10n.Common.clear.key, role: .destructive, action: onClear)
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .disabled(isSaving)
                            .accessibilityLabel(L10n.Profile.clearPhoto.formatted(in: locale, ["title": title]))
                            .accessibilityIdentifier(clearIdentifier)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Pick Editor Sheet

private struct ResidentProfilePickEditorSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    @State private var draft: ResidentProfilePickDraft
    @State private var showingSnapshotPicker = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    let onSave: (ResidentProfilePickDraft) async -> String?

    init(
        initialDraft: ResidentProfilePickDraft,
        onSave: @escaping (ResidentProfilePickDraft) async -> String?
    ) {
        _draft = State(initialValue: initialDraft)
        self.onSave = onSave
    }

    private var coords: MapSearchTeleportPolicy.DirectoryCoords {
        MapSearchTeleportPolicy.directoryCoords(
            globalX: draft.posGlobal.x,
            globalY: draft.posGlobal.y,
            globalZ: draft.posGlobal.z,
            flags: 0
        )
    }

    var body: some View {
        Form {
            if let errorMessage {
                Section {
                    // s2127: ThemedInline
                    // adoption; pick-
                    // editor error
                    // -> .error assertive,
                    // no override, no
                    // bottom action,
                    // incumbent default
                    // .footnote explicit,
                    // no banner identifier
                    // existed.
                    let pickEditorErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: pickEditorErrorPlan.tone,
                        announcementOverride:
                            pickEditorErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }

            Section(L10n.Profile.pick.key) {
                // Bevel per-field adoption
                // (c1214): the pick editor
                // name well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // description field, snapshot
                // picker and save action
                // untouched.
                AccessibleLabeledTextField(
                    "Title",
                    text: $draft.name,
                    prompt: "Favorite venue or hangout",
                    accessibilityIdentifier: "pick_editor_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                // Bevel per-field adoption
                // (s2165): the pick editor
                // description well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // line limit, snapshot picker
                // and save action untouched.
                AccessibleLabeledTextField(
                    L10n.Parcel.description.localized(in: locale),
                    text: $draft.description,
                    prompt: "Optional description",
                    axis: .vertical,
                    accessibilityIdentifier: "pick_editor_description_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3 ... 8)
            }

            Section(L10n.Profile.photos.key) {
                HStack(spacing: 12) {
                    ProfileAssetImageView(
                        assetId: draft.snapshotId,
                        size: CGSize(width: 64, height: 64),
                        cornerRadius: 10,
                        fallbackInitials: nil,
                        placeholderSystemImage: "mappin.and.ellipse",
                        accessibilityDescription: "Pick snapshot"
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        Button(L10n.Profile.chooseTexture.key) {
                            showingSnapshotPicker = true
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(isSaving)
                        .accessibilityIdentifier("pick_editor_choose_snapshot_button")

                        if draft.snapshotId != nil {
                            Button(L10n.Common.clear.key, role: .destructive) {
                                draft.snapshotId = nil
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .disabled(isSaving)
                            .accessibilityIdentifier("pick_editor_clear_snapshot_button")
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Section(L10n.Profile.locationActions.key) {
                if !draft.simName.isEmpty {
                    LabeledContent(L10n.Profile.region.key, value: draft.simName)
                }
                if !draft.parcelName.isEmpty {
                    LabeledContent(L10n.Screen.parcel.key, value: draft.parcelName)
                }
                if coords.hasPosition {
                    LabeledContent(
                        L10n.Profile.coordinates.key,
                        value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                    )
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    .accessibilityIdentifier("pick_editor_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "Saving…" : L10n.Common.save.localized(in: locale)) {
                    if let validationError = ResidentProfileWriteValidator.validatePick(draft) {
                        errorMessage = validationError
                        return
                    }
                    isSaving = true
                    errorMessage = nil
                    let submitted = draft
                    Task { @MainActor in
                        let error = await onSave(submitted)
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
                .accessibilityIdentifier("pick_editor_save_button")
            }
        }
        .sheet(isPresented: $showingSnapshotPicker) {
            InventoryAssetPickerSheetView(
                assetType: InventoryAssetPickerLogic.assetTexture,
                title: "Choose Pick Snapshot",
                onSelect: { assetId, _ in
                    draft.snapshotId = assetId
                    showingSnapshotPicker = false
                },
                onDismiss: {
                    showingSnapshotPicker = false
                }
            )
            .environment(commerceInventoryStore)
        }
        .linkpointSheetChrome(
            title: draft.isNew ? L10n.Profile.addPick : L10n.Profile.editPick,
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_profile_pick_editor_sheet")
    }
}

// MARK: - Classified Editor Sheet

private struct ResidentProfileClassifiedEditorSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    @State private var draft: ResidentProfileClassifiedDraft
    @State private var priceText: String
    @State private var showingSnapshotPicker = false
    @State private var showingFeeConfirmation = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    let onSave: (ResidentProfileClassifiedDraft) async -> String?

    init(
        initialDraft: ResidentProfileClassifiedDraft,
        onSave: @escaping (ResidentProfileClassifiedDraft) async -> String?
    ) {
        _draft = State(initialValue: initialDraft)
        _priceText = State(initialValue: "\(initialDraft.priceForListing)")
        self.onSave = onSave
    }

    private var coords: MapSearchTeleportPolicy.DirectoryCoords {
        MapSearchTeleportPolicy.directoryCoords(
            globalX: draft.posGlobal.x,
            globalY: draft.posGlobal.y,
            globalZ: draft.posGlobal.z,
            flags: Int64(draft.classifiedFlags)
        )
    }

    private func buildValidatedDraft() -> ResidentProfileClassifiedDraft? {
        let trimmedPrice = priceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsedPrice = Int(trimmedPrice) else {
            errorMessage = "Enter a whole-number L$ listing price."
            return nil
        }
        var candidate = draft
        candidate.priceForListing = parsedPrice
        candidate.name = ProfileClassifiedAndUuidClipLabels
            .localized(in: locale)
            .classifiedTitle(input: candidate.name)
        if let validationError = ResidentProfileWriteValidator.validateClassified(candidate) {
            errorMessage = validationError
            return nil
        }
        draft.priceForListing = parsedPrice
        return candidate
    }

    private func submitClassified(_ submitted: ResidentProfileClassifiedDraft) {
        isSaving = true
        errorMessage = nil
        Task { @MainActor in
            let error = await onSave(submitted)
            isSaving = false
            if let error {
                errorMessage = error
            } else {
                dismiss()
            }
        }
    }

    var body: some View {
        Form {
            if let errorMessage {
                Section {
                    // c1187: ThemedInline
                    // adoption; classified-
                    // editor error
                    // -> .error assertive,
                    // no override, no
                    // bottom action,
                    // incumbent default
                    // .footnote explicit,
                    // no banner identifier
                    // existed.
                    let classifiedEditorErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: classifiedEditorErrorPlan.tone,
                        announcementOverride:
                            classifiedEditorErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }

            Section(L10n.Profile.classified.key) {
                // Bevel per-field adoption
                // (c1215): the classified
                // editor name well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // description, pickers, price,
                // snapshot and save action
                // untouched.
                AccessibleLabeledTextField(
                    "Title",
                    text: $draft.name,
                    prompt: "Store, event, or service name",
                    accessibilityIdentifier: "classified_editor_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                // Bevel per-field adoption
                // (s2166): the classified
                // editor description well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // axis, line limit, pickers,
                // price, snapshot and save
                // action untouched.
                AccessibleLabeledTextField(
                    L10n.Parcel.description.localized(in: locale),
                    text: $draft.description,
                    prompt: "Describe your listing (up to 255 characters)",
                    axis: .vertical,
                    accessibilityIdentifier: "classified_editor_description_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3 ... 6)

                Picker(L10n.Profile.category.key, selection: $draft.category) {
                    ForEach(ResidentClassifiedCategory.allCases) { category in
                        Text(category.title).tag(category.rawValue)
                    }
                }
                .accessibilityIdentifier("classified_editor_category_picker")

                Picker(L10n.Profile.maturity.key, selection: $draft.maturity) {
                    ForEach(ResidentClassifiedMaturity.allCases) { maturity in
                        Text(maturity.title).tag(maturity)
                    }
                }
                .accessibilityIdentifier("classified_editor_maturity_picker")
            }

            Section(L10n.Profile.price.key) {
                // Bevel per-field adoption
                // (s2167): the classified
                // editor price well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
                // host on the field control
                // inside the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // number-pad keyboard,
                // auto-renew toggle,
                // snapshot and save action
                // untouched.
                AccessibleLabeledTextField(
                    "Listing Price (L$)",
                    text: $priceText,
                    prompt: "50",
                    accessibilityIdentifier: "classified_editor_price_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                #if canImport(UIKit)
                .keyboardType(.numberPad)
                #endif

                AccessibleSwitchRow(
                    title: L10n.Profile.autoRenew.localized(in: locale),
                    isOn: $draft.autoRenew,
                    summary: "Automatically charge the weekly listing fee to renew this classified."
                )
                .accessibilityIdentifier("classified_editor_auto_renew_toggle")
            }

            Section(L10n.Profile.photos.key) {
                HStack(spacing: 12) {
                    ProfileAssetImageView(
                        assetId: draft.snapshotId,
                        size: CGSize(width: 64, height: 64),
                        cornerRadius: 10,
                        fallbackInitials: nil,
                        placeholderSystemImage: "megaphone",
                        accessibilityDescription: "Classified snapshot"
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        Button(L10n.Profile.chooseTexture.key) {
                            showingSnapshotPicker = true
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(isSaving)
                        .accessibilityIdentifier("classified_editor_choose_snapshot_button")

                        if draft.snapshotId != nil {
                            Button(L10n.Common.clear.key, role: .destructive) {
                                draft.snapshotId = nil
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .disabled(isSaving)
                            .accessibilityIdentifier("classified_editor_clear_snapshot_button")
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Section(L10n.Profile.locationActions.key) {
                if !draft.simName.isEmpty {
                    LabeledContent(L10n.Profile.region.key, value: draft.simName)
                }
                if !draft.parcelName.isEmpty {
                    LabeledContent(L10n.Screen.parcel.key, value: draft.parcelName)
                }
                if coords.hasPosition {
                    LabeledContent(
                        L10n.Profile.coordinates.key,
                        value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                    )
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    .accessibilityIdentifier("classified_editor_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? "Saving…" : L10n.Common.save.localized(in: locale)) {
                    guard let validated = buildValidatedDraft() else { return }
                    if validated.requiresFeeConfirmation {
                        showingFeeConfirmation = true
                    } else {
                        submitClassified(validated)
                    }
                }
                .frame(minHeight: 44)
                .disabled(isSaving)
                .accessibilityIdentifier("classified_editor_save_button")
            }
        }
        .alert(L10n.Profile.classifiedFeeConfirmTitle.key, isPresented: $showingFeeConfirmation) {
            Button(L10n.Common.cancel.key, role: .cancel) {}
            Button(L10n.Profile.classifiedPayAndPublish.formatted(in: locale, ["amount": "\(draft.feeConfirmationAmount)"])) {
                submitClassified(draft)
            }
        } message: {
            Text(
                draft.isNew
                    ? L10n.Profile.classifiedFeeNewMessage.formatted(in: locale, ["price": "\(draft.priceForListing)"])
                    : L10n.Profile.classifiedFeeIncreaseMessage.formatted(in: locale, [
                        "price": "\(draft.priceForListing)",
                        "delta": "\(draft.feeConfirmationAmount)",
                    ])
            )
        }
        .sheet(isPresented: $showingSnapshotPicker) {
            InventoryAssetPickerSheetView(
                assetType: InventoryAssetPickerLogic.assetTexture,
                title: "Choose Classified Snapshot",
                onSelect: { assetId, _ in
                    draft.snapshotId = assetId
                    showingSnapshotPicker = false
                },
                onDismiss: {
                    showingSnapshotPicker = false
                }
            )
            .environment(commerceInventoryStore)
        }
        .linkpointSheetChrome(
            title: draft.isNew ? L10n.Profile.addClassified : L10n.Profile.editClassified,
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_profile_classified_editor_sheet")
    }
}

/// Session 1698 (iOS): Android ef5f69be render-override
/// chips + ARC label localization. Android chips are
/// Auto / Always Render / JellyDoll; iOS settings are
/// alwaysRender / renderNormally / doNotRender, so only
/// Always Render maps byte-identically onto a live iOS
/// surface today. The Auto/JellyDoll/ARC catalog keys
/// land verbatim x11 for the world action sheet seam;
/// Render Normally / Do Not Render keep their English
/// labels until Android ships those exact strings --
/// never relabelled Auto/JellyDoll by analogy.
enum AvatarRenderOverrideLabels {
    static func settingLabel(
        _ setting: AvatarRenderSetting, locale: Locale
    ) -> String {
        switch setting {
        case .alwaysRender:
            return L10n.World.actionRenderOverrideAlwaysRender
                .localized(in: locale)
        case .renderNormally, .doNotRender:
            return setting.label
        }
    }

    static func filterLabel(
        _ filter: AvatarRenderExceptionFilter, locale: Locale
    ) -> String {
        switch filter {
        case .alwaysRender:
            return L10n.World.actionRenderOverrideAlwaysRender
                .localized(in: locale)
        case .all, .doNotRender:
            return filter.label
        }
    }

    static func arcLabel(
        score: Int, attachmentCount: Int,
        isJellyDoll: Bool, locale: Locale
    ) -> String {
        // Android 7036f94b plurals: the catalog forms put
        // the attachment count at %1$lld (the plural
        // selector AppLocalization.plural formats first)
        // and the ARC score at %2$lld, so the rendered
        // label still prints the score first.
        let key = isJellyDoll
            ? L10n.World.actionArcLabelJellydoll
            : L10n.World.actionArcLabel
        let resolved = AppLocalization.plural(
            key.rawValue, count: attachmentCount,
            locale: locale,
            additionalArguments: [Int64(score)]
        )
        if !resolved.isEmpty, resolved != key.rawValue,
           !resolved.contains("%") {
            return resolved
        }
        let noun = attachmentCount == 1
            ? "attachment" : "attachments"
        let base = "ARC \(score) \u{00B7} "
            + "\(attachmentCount) \(noun)"
        return isJellyDoll ? base + " (JellyDoll)" : base
    }
}
