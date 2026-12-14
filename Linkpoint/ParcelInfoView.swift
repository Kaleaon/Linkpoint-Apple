// ParcelInfoView.swift — Parcel details, native `AVPlayer` parcel audio
// controls, explicit `SFSafariViewController` handoff for validated `mediaUrl`,
// and policy-gated parcel administration (`MoreScreen.parcel` and docked
// `parcel` panel) backed by `ParcelAdminGatingPolicy`, `ParcelSaveSyncWait`,
// and `ParcelAudioPlayerController`.

#if canImport(SafariServices) && canImport(UIKit)
    import SafariServices
#endif
import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(\.openURL) private var openURL

    @State private var draftName: String = ""
    @State private var draftDescription: String = ""
    @State private var draftMusicUrl: String = ""
    @State private var draftMediaUrl: String = ""
    @State private var loadedParcelLocalId: Int?

    @State private var showingAccessListSheet = false
    @State private var accessListIsBanList = false
    @State private var accessListUUIDInput = ""
    @State private var accessListEntries: [UUID] = []

    @State private var showingReturnConfirmation = false
    @State private var selectedReturnMode: ParcelReturnObjectsMode = .nonGroup

    @State private var activeSafariMediaUrl: IdentifiableMediaUrl?
    @State private var mediaErrorMessage: String?

    private var parcel: ParcelSnapshot? {
        teleportStore.currentParcel
    }

    private var regionName: String? {
        teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
    }

    private var adminGroups: [ParcelAdminGroup] {
        socialChatStore.groupMemberships.map {
            ParcelAdminGroup(id: $0.id, powers: $0.powers)
        }
    }

    private var authorityContext: ParcelAdminAuthorityContext {
        ParcelAdminAuthorityContext(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: teleportStore.currentRegionEstateOwnerId,
            isGodlike: teleportStore.isCurrentSessionGodlike
        )
    }

    private var authority: ParcelAdminAuthority {
        ParcelAdminGatingPolicy.authority(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: teleportStore.currentRegionEstateOwnerId,
            isGodlike: teleportStore.isCurrentSessionGodlike
        )
    }

    private var canManage: Bool {
        ParcelAdminGatingPolicy.canManageParcel(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: teleportStore.currentRegionEstateOwnerId,
            isGodlike: teleportStore.isCurrentSessionGodlike
        )
    }

    private var controlState: ParcelAdminControlState {
        ParcelAdminGatingPolicy.controlState(
            canManage: canManage,
            saving: teleportStore.parcelAdminSaving
        )
    }

    private var canEditIdentity: Bool {
        authorityContext.canPerform(.editIdentity)
    }

    private var canChangeMedia: Bool {
        authorityContext.canPerform(.changeMedia)
    }

    private var canSaveProperties: Bool {
        controlState.saveEnabled && (canEditIdentity || canChangeMedia || authorityContext.canPerform(.changeOptions))
    }

    private var canManageAccess: Bool {
        controlState.accessControlsEnabled && (
            authorityContext.canPerform(.manageAllowed)
                || authorityContext.canPerform(.manageBanned)
                || authorityContext.canPerform(.managePasses)
        )
    }

    private var availableReturnModes: [ParcelReturnObjectsMode] {
        ParcelReturnObjectsMode.allCases.filter { mode in
            authorityContext.canPerform(mode.requiredAction)
        }
    }

    private var canReturnObjects: Bool {
        controlState.returnEnabled && !availableReturnModes.isEmpty
    }

    private var authorityLabel: String {
        switch authority {
        case .none: return "Visitor (read-only)"
        case .owner: return "Parcel Owner"
        case .estateOwner: return "Estate Owner"
        case .godlike: return "Godlike"
        case .groupOfficer: return "Group Officer"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if controlState.bannerVisible {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Read-Only Mode")
                                    .linkpointFont(.subheadline)
                                    .fontWeight(.semibold)
                                Text(ParcelAdminGatingPolicy.readOnlyNotice)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(ParcelAdminGatingPolicy.readOnlyBannerAccessibilityId)
                    }
                }

                if let parcel {
                    Section {
                        if canEditIdentity {
                            TextField("Parcel Name", text: $draftName)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("parcel_name_field")
                            TextField("Description", text: $draftDescription, axis: .vertical)
                                .lineLimit(2 ... 5)
                                .accessibilityIdentifier("parcel_description_field")
                        } else {
                            infoRow("Parcel", value: parcel.displayName)
                            if !parcel.descriptionText.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Description")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(parcel.descriptionText)
                                        .linkpointFont(.body)
                                        .textSelection(.enabled)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        if let regionName, !regionName.isEmpty {
                            infoRow("Region", value: regionName)
                        }
                        infoRow("Local ID", value: "\(parcel.localId)")
                        if let area = parcel.area {
                            infoRow("Area", value: "\(area) m\u{00B2}")
                        }
                        if let total = parcel.totalPrims, let max = parcel.maxPrims {
                            infoRow("Land Impact", value: "\(total) / \(max)")
                        } else if let max = parcel.maxPrims {
                            infoRow("Max Land Impact", value: "\(max)")
                        }
                    } header: {
                        Text("Parcel Details")
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        infoRow("Access", value: authorityLabel)
                        infoRow("Owner", value: parcel.ownerId?.uuidString ?? "Public / Unowned")
                        infoRow("Group Owned", value: parcel.isGroupOwned ? "Yes" : "No")
                        if let groupId = parcel.groupId {
                            infoRow("Group ID", value: groupId.uuidString)
                        }
                        if let salePrice = parcel.salePrice, salePrice > 0 {
                            infoRow("For Sale", value: "L$ \(salePrice)")
                        }
                    } header: {
                        Text("Ownership")
                            .accessibilityAddTraits(.isHeader)
                    }

                    if parcel.musicUrl != nil || parcel.mediaUrl != nil || canChangeMedia {
                        Section {
                            if canChangeMedia {
                                TextField("Audio Stream URL", text: $draftMusicUrl)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("parcel_music_url_field")
                            }
                            if let musicUrl = parcel.musicUrl {
                                parcelAudioStreamSection(musicUrl: musicUrl)
                            }
                            if canChangeMedia {
                                TextField("Parcel Media URL", text: $draftMediaUrl)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("parcel_media_url_field")
                            }
                            if let mediaUrl = parcel.mediaUrl {
                                parcelMediaHandoffSection(mediaUrl: mediaUrl)
                            }
                        } header: {
                            Text("Media & Audio")
                                .accessibilityAddTraits(.isHeader)
                        }
                    }

                    if !parcel.flagLabels.isEmpty {
                        Section {
                            ForEach(parcel.flagLabels, id: \.self) { label in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                    Text(label)
                                }
                                .frame(minHeight: 44)
                            }
                        } header: {
                            Text("Parcel Flags")
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(ParcelAdminGatingPolicy.waitingMessage)
                                .linkpointFont(.body)
                                .foregroundStyle(.secondary)
                            if let regionName, !regionName.isEmpty {
                                Text("Current region: \(regionName)")
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("parcel_waiting_message")
                    } header: {
                        Text("Parcel Details")
                            .accessibilityAddTraits(.isHeader)
                    }
                }

                administrationSection
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(MoreScreen.parcel.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .onAppear { syncDraftFromParcel(force: false) }
            .onChange(of: parcel?.localId) { _, _ in syncDraftFromParcel(force: true) }
            .sheet(isPresented: $showingAccessListSheet) {
                accessListEditorSheet
            }
            .confirmationDialog(
                "Return Parcel Objects?",
                isPresented: $showingReturnConfirmation,
                titleVisibility: .visible
            ) {
                ForEach(availableReturnModes, id: \.self) { mode in
                    Button("Return \(mode.label)", role: .destructive) {
                        selectedReturnMode = mode
                        performReturnObjects(mode: mode)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Returning objects to their owners cannot be undone. Choose which objects to return from this parcel.")
            }
        }
        .accessibilityIdentifier("parcel_info_view")
        .sheet(item: $activeSafariMediaUrl) { item in
            #if canImport(SafariServices) && canImport(UIKit)
                SafariMediaSheetView(url: item.url)
                    .ignoresSafeArea()
            #else
                VStack(spacing: 12) {
                    Text(item.url.absoluteString)
                        .linkpointFont(.footnote)
                    Button("Open in Browser") {
                        openURL(item.url)
                        activeSafariMediaUrl = nil
                    }
                }
                .padding()
            #endif
        }
    }

    @ViewBuilder
    private func parcelAudioStreamSection(musicUrl: String) -> some View {
        let state = parcelAudioPlayer.playbackState
        let isPlayingOrLoading = state.isPlayingOrLoading
        let isMuted = parcelAudioPlayer.isParcelMuted

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Audio Stream")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(state.statusLabel)
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(audioStatusColor(for: state))
                    .accessibilityIdentifier("parcel_audio_status_label")
            }

            Text(musicUrl)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)

            if case .blocked(let reason) = state {
                Text(reason)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("parcel_audio_blocked_notice")
            } else if case .failed(let message) = state {
                Text(message)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("parcel_audio_failed_notice")
            }

            HStack(spacing: 12) {
                Button {
                    parcelAudioPlayer.togglePlayPause()
                } label: {
                    Label(
                        isPlayingOrLoading ? "Pause" : "Play",
                        systemImage: isPlayingOrLoading ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAudioBlocked(state))
                .accessibilityIdentifier("parcel_audio_play_pause_button")

                Button {
                    parcelAudioPlayer.toggleParcelMuted()
                } label: {
                    Label(
                        isMuted ? "Unmute" : "Mute",
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("parcel_audio_mute_button")
            }

            if parcelAudioPlayer.suspensionReason != .none, parcelAudioPlayer.validatedStreamUrl != nil {
                Button {
                    parcelAudioPlayer.play()
                } label: {
                    Label("Resume Audio", systemImage: "arrow.clockwise.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("parcel_audio_recover_button")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func parcelMediaHandoffSection(mediaUrl: String) -> some View {
        let previewValidation = ParcelMediaUrlValidation.validate(
            mediaUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Parcel Media")
                    .foregroundStyle(.secondary)
                Spacer()
                if case .allowed(_, let host) = previewValidation, !host.isEmpty {
                    Text(host)
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("parcel_media_destination_host")
                }
            }

            Text(mediaUrl)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)

            if let mediaErrorMessage {
                Text(mediaErrorMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("parcel_media_error_notice")
            }

            Button {
                openValidatedParcelMedia(mediaUrl)
            } label: {
                Label("Open Media", systemImage: "safari")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("parcel_media_open_button")
        }
        .padding(.vertical, 4)
    }

    private func openValidatedParcelMedia(_ rawUrl: String) {
        let validation = ParcelMediaUrlValidation.validate(
            rawUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        switch validation {
        case .allowed(let url, _):
            mediaErrorMessage = nil
            #if canImport(SafariServices) && canImport(UIKit)
                activeSafariMediaUrl = IdentifiableMediaUrl(url: url)
            #else
                openURL(url)
            #endif
        case .blocked(let reason):
            mediaErrorMessage = reason
        case .empty:
            mediaErrorMessage = "No parcel media URL is set for this parcel."
        }
    }

    private func isAudioBlocked(_ state: ParcelAudioPlaybackState) -> Bool {
        if case .blocked = state { return true }
        return false
    }

    private func audioStatusColor(for state: ParcelAudioPlaybackState) -> Color {
        switch state {
        case .playing:
            return .green
        case .ducked:
            return .orange
        case .blocked, .failed:
            return .red
        case .idle, .stopped, .loading, .pausedByFocus:
            return .secondary
        }
    }

    // MARK: - Administration Section

    private var administrationSection: some View {
        Section {
            if let status = teleportStore.parcelAdminStatusMessage, !status.isEmpty {
                Text(status)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("parcel_admin_status_message")
            }

            Button {
                performSaveProperties()
            } label: {
                Label(
                    canSaveProperties ? "Save Parcel Settings" : "Save Parcel Settings (Read-Only)",
                    systemImage: "square.and.arrow.down"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canSaveProperties)
            .accessibilityIdentifier(canSaveProperties ? "parcel_save_button" : "parcel_save_disabled_button")

            Button {
                showingAccessListSheet = true
            } label: {
                Label(
                    canManageAccess ? "Manage Access & Ban Lists" : "Manage Access & Ban Lists (Read-Only)",
                    systemImage: "person.2.slash"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canManageAccess)
            .accessibilityIdentifier(canManageAccess ? "parcel_access_button" : "parcel_access_disabled_button")

            Button(role: .destructive) {
                showingReturnConfirmation = true
            } label: {
                Label(
                    canReturnObjects ? "Return Parcel Objects" : "Return Parcel Objects (Read-Only)",
                    systemImage: "arrow.uturn.backward.circle"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!canReturnObjects)
            .accessibilityIdentifier(canReturnObjects ? "parcel_return_button" : "parcel_return_disabled_button")
        } header: {
            Text("Administration")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(
                canManage
                    ? "Changes are verified against simulator parcel confirmation within 5 seconds."
                    : ParcelAdminGatingPolicy.readOnlyNotice
            )
            .linkpointFont(.footnote)
        }
    }

    private var accessListEditorSheet: some View {
        NavigationStack {
            List {
                Section {
                    Picker("List Type", selection: $accessListIsBanList) {
                        Text("Allowed Residents").tag(false)
                        Text("Banned Residents").tag(true)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        TextField("Resident UUID", text: $accessListUUIDInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") {
                            if let parsed = UUID(uuidString: accessListUUIDInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                               !accessListEntries.contains(parsed) {
                                accessListEntries.append(parsed)
                                accessListUUIDInput = ""
                            }
                        }
                        .frame(minHeight: 44)
                    }
                } header: {
                    Text("Access Entry")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if accessListEntries.isEmpty {
                        Text("No entries queued.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(accessListEntries, id: \.self) { id in
                            Text(id.uuidString)
                                .linkpointFont(.footnote)
                        }
                        .onDelete { offsets in
                            accessListEntries.remove(atOffsets: offsets)
                        }
                    }
                } header: {
                    Text("Queued Entries")
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Access & Ban Lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingAccessListSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        performUpdateAccessList()
                        showingAccessListSheet = false
                    }
                    .disabled(!canManageAccess)
                }
            }
        }
    }

    // MARK: - Actions

    private func syncDraftFromParcel(force: Bool) {
        guard let parcel else { return }
        if !force, loadedParcelLocalId == parcel.localId { return }
        loadedParcelLocalId = parcel.localId
        draftName = parcel.name
        draftDescription = parcel.descriptionText
        draftMusicUrl = parcel.musicUrl ?? ""
        draftMediaUrl = parcel.mediaUrl ?? ""
    }

    private func performSaveProperties() {
        guard let parcel else { return }
        let requiredAction: ParcelAdminAction = canEditIdentity
            ? .editIdentity
            : (canChangeMedia ? .changeMedia : .changeOptions)
        let request = ParcelPropertiesUpdateRequest(
            parcelLocalId: parcel.localId,
            name: draftName,
            descriptionText: draftDescription,
            musicUrl: draftMusicUrl,
            mediaUrl: draftMediaUrl,
            flags: parcel.flags,
            requiredAction: requiredAction
        )
        teleportStore.saveParcelProperties(request, authority: authorityContext)
    }

    private func performUpdateAccessList() {
        guard let parcel else { return }
        let request = ParcelAccessListUpdateRequest(
            parcelLocalId: parcel.localId,
            isBanList: accessListIsBanList,
            entryIds: accessListEntries
        )
        teleportStore.updateParcelAccessList(request, authority: authorityContext)
    }

    private func performReturnObjects(mode: ParcelReturnObjectsMode) {
        guard let parcel else { return }
        let request = ParcelReturnObjectsRequest(
            parcelLocalId: parcel.localId,
            mode: mode
        )
        teleportStore.returnParcelObjects(request, authority: authorityContext)
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

private struct IdentifiableMediaUrl: Identifiable {
    let id = UUID()
    let url: URL
}

#if canImport(SafariServices) && canImport(UIKit)
    private struct SafariMediaSheetView: UIViewControllerRepresentable {
        let url: URL

        func makeUIViewController(context: Context) -> SFSafariViewController {
            let config = SFSafariViewController.Configuration()
            config.entersReaderIfAvailable = false
            let controller = SFSafariViewController(url: url, configuration: config)
            controller.dismissButtonStyle = .close
            return controller
        }

        func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
    }
#endif
