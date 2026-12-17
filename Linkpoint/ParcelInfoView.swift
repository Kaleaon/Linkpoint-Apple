// ParcelInfoView.swift — Live parcel details, native `AVPlayer` parcel audio
// controls, explicit `SFSafariViewController` handoff for validated `mediaUrl`,
// and per-action `ParcelAdminGatingPolicy` administration (`MoreScreen.parcel`
// and docked `parcel` panel) backed by `ParcelSaveSyncWait` and
// `ParcelAudioPlayerController`.

#if canImport(SafariServices) && canImport(UIKit)
    import SafariServices
#endif
import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(SharedMediaController.self) private var sharedMediaController
    @Environment(\.openURL) private var openURL

    @State private var draftName = ""
    @State private var draftDescription = ""
    @State private var draftMusicUrl = ""
    @State private var draftMediaUrl = ""
    @State private var draftFlags = 0
    @State private var editDraft: ParcelEditDraftPolicy?
    @State private var loadedParcelLocalId: Int?
    @State private var saving = false
    @State private var statusMessage: String?
    @State private var showingAccessSheet = false
    @State private var pendingReturnKind: ParcelReturnKind?
    @State private var activeSafariMediaUrl: IdentifiableMediaUrl?
    @State private var activeParcelVideo: ParcelVideoTarget?
    @State private var activeParcelWebMedia: SharedMediaTarget?
    @State private var pendingMediaApproval: SharedMediaApprovalPrompt?
    @State private var mediaErrorMessage: String?

    private var parcel: ParcelSnapshot? {
        teleportStore.currentParcel
    }

    private var regionName: String? {
        teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
    }

    private var adminGroups: [ParcelAdminGroup] {
        socialChatStore.groupMemberships.map(\.parcelAdminGroup)
    }

    private var capabilities: LinkpointBaseCapabilities {
        teleportStore.parcelCapabilities
    }

    private var effectiveEstateOwnerId: UUID? {
        teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId
    }

    private var effectiveIsGodlike: Bool {
        teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
    }

    private var authority: ParcelAdminAuthority {
        ParcelAdminGatingPolicy.authority(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike
        )
    }

    private func canPerform(_ action: ParcelAdminAction) -> Bool {
        ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: effectiveEstateOwnerId,
            isGodlike: effectiveIsGodlike
        )
    }

    private var canEditIdentity: Bool {
        capabilities.updateParcelProperties && canPerform(.editIdentity)
    }

    private var canEditMedia: Bool {
        capabilities.updateParcelProperties && canPerform(.changeMedia)
    }

    private var canEditFlags: Bool {
        capabilities.updateParcelProperties && canPerform(.changeOptions)
    }

    private var canSaveProperties: Bool {
        !saving && (canEditIdentity || canEditMedia || canEditFlags)
    }

    private var canManageAccessLists: Bool {
        capabilities.updateParcelAccessList && (canPerform(.manageAllowed) || canPerform(.manageBanned))
    }

    private var canReturnOthers: Bool {
        capabilities.returnParcelObjects && canPerform(.returnNonGroup)
    }

    private var canReturnGroup: Bool {
        capabilities.returnParcelObjects && canPerform(.returnGroupOwned)
    }

    private var canManageAnyLive: Bool {
        canEditIdentity || canEditMedia || canEditFlags || canManageAccessLists || canReturnOthers || canReturnGroup
    }

    private var controlState: ParcelAdminControlState {
        ParcelAdminGatingPolicy.controlState(canManage: canManageAnyLive, saving: saving)
    }

    private var authorityLabel: String {
        let suffix = capabilities.supportsSlice2AnyParcelMutation ? "" : " (read-only on this build)"
        switch authority {
        case .none: return "Visitor (read-only)"
        case .owner: return "Parcel Owner\(suffix)"
        case .estateOwner: return "Estate Owner\(suffix)"
        case .godlike: return "Godlike\(suffix)"
        case .groupOfficer: return "Group Officer\(suffix)"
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
                                Text(LocalizedStringKey("parcel.read_only_mode"))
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

                if let editDraft, editDraft.serverChangedWhileDirty {
                    Section {
                        Text(L10n.Parcel.editServerChanged.key)
                            .linkpointFont(.footnote)
                        Button(L10n.Parcel.editKeepMyEdits.key) {
                            var draft = editDraft
                            draft.keepLocalEdits()
                            self.editDraft = draft
                        }
                        .frame(minHeight: 44)
                        Button(L10n.Parcel.editReloadServerValues.key) {
                            var draft = editDraft
                            draft.reloadServerValues()
                            self.editDraft = draft
                            applyEditDraftToFields()
                        }
                        .frame(minHeight: 44)
                    }
                }

                if let editDraft, editDraft.pendingParcelSwitch != nil {
                    Section {
                        Text(L10n.Parcel.editUnsavedEdits.key)
                            .linkpointFont(.footnote)
                        Button(L10n.Parcel.editDiscardAndLoadNewParcel.key, role: .destructive) {
                            var draft = editDraft
                            draft.discardAndLoadPendingParcel()
                            self.editDraft = draft
                            loadedParcelLocalId = draft.localId
                            applyEditDraftToFields()
                        }
                        .frame(minHeight: 44)
                        Button(L10n.Parcel.editKeepEditing.key) {
                            var draft = editDraft
                            draft.keepEditingAfterParcelSwitch()
                            self.editDraft = draft
                        }
                        .frame(minHeight: 44)
                    }
                }

                if let parcel {
                    Section {
                        if canEditIdentity {
                            AccessibleLabeledTextField(
                                "Parcel Name",
                                text: $draftName,
                                accessibilityIdentifier: "parcel_name_input"
                            )
                            AccessibleLabeledTextField(
                                "Description",
                                text: $draftDescription,
                                axis: .vertical,
                                accessibilityIdentifier: "parcel_description_input"
                            )
                            .lineLimit(2 ... 5)
                        } else {
                            infoRow("Parcel", value: parcel.displayName)
                            if !parcel.descriptionText.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(L10n.Parcel.description.key)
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
                        Text(LocalizedStringKey("docked.parcel_details"))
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
                        Text(LocalizedStringKey("parcel.section.ownership"))
                            .accessibilityAddTraits(.isHeader)
                    }

                    if canEditMedia || parcel.musicUrl != nil || parcel.mediaUrl != nil {
                        Section {
                            if canEditMedia {
                                AccessibleLabeledTextField(
                                    "Audio Stream URL",
                                    text: $draftMusicUrl,
                                    accessibilityIdentifier: "parcel_music_url_input"
                                )
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                AccessibleLabeledTextField(
                                    "Parcel Media URL",
                                    text: $draftMediaUrl,
                                    accessibilityIdentifier: "parcel_media_url_input"
                                )
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                            }
                            if let musicUrl = parcel.musicUrl {
                                parcelAudioStreamSection(musicUrl: musicUrl)
                                parcelStreamCoordinatorControlsSection()
                            }
                            if let mediaUrl = parcel.mediaUrl {
                                parcelMediaHandoffSection(mediaUrl: mediaUrl)
                            }
                        } header: {
                            Text(LocalizedStringKey("parcel.section.media_audio"))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }

                    if canEditFlags {
                        Section {
                            flagToggleRow(title: "Allow Fly", bit: 1 << 0, id: "parcel_flag_fly")
                            flagToggleRow(title: "Allow Scripts", bit: 1 << 1, id: "parcel_flag_scripts")
                            flagToggleRow(title: "Allow Landmark", bit: 1 << 3, id: "parcel_flag_landmark")
                            flagToggleRow(title: "Allow Create Objects", bit: 1 << 6, id: "parcel_flag_create")
                            flagToggleRow(title: "Allow Voice", bit: 1 << 15, id: "parcel_flag_voice")
                            flagToggleRow(title: "Restrict Push", bit: 1 << 21, id: "parcel_flag_push")
                        } header: {
                            Text(L10n.Parcel.sectionFlags.key)
                                .accessibilityAddTraits(.isHeader)
                        }
                    } else if !parcel.flagLabels.isEmpty {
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
                            Text(LocalizedStringKey("parcel.section.flags"))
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
                                Text(AppLocalization.string("parcel.current_region_value", locale: locale, placeholders: ["region": regionName]))
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("parcel_waiting_message")
                    } header: {
                        Text(LocalizedStringKey("docked.parcel_details"))
                            .accessibilityAddTraits(.isHeader)
                    }
                }

                Section {
                    Button {
                        saveParcelSettings()
                    } label: {
                        Label(
                            saving ? ParcelAdminGatingPolicy.savingMessage
                                : (canSaveProperties ? "Save Parcel Settings" : "Save Parcel Settings (Read-Only)"),
                            systemImage: "square.and.arrow.down"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!canSaveProperties)
                    .accessibilityIdentifier("parcel_save_button")

                    Button {
                        showingAccessSheet = true
                    } label: {
                        Label(
                            canManageAccessLists ? "Manage Access & Ban Lists" : "Manage Access & Ban Lists (Read-Only)",
                            systemImage: "person.2.slash"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!canManageAccessLists)
                    .accessibilityIdentifier("parcel_access_button")

                    Button(role: .destructive) {
                        pendingReturnKind = .others
                    } label: {
                        Label(
                            canReturnOthers ? "Return Others' Objects" : "Return Others' Objects (Read-Only)",
                            systemImage: "arrow.uturn.backward.circle"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!canReturnOthers)
                    .accessibilityIdentifier("parcel_return_others_button")

                    Button(role: .destructive) {
                        pendingReturnKind = .group
                    } label: {
                        Label(
                            canReturnGroup ? "Return Group Objects" : "Return Group Objects (Read-Only)",
                            systemImage: "person.3.sequence"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!canReturnGroup)
                    .accessibilityIdentifier("parcel_return_group_button")
                } header: {
                    Text(LocalizedStringKey("parcel.section.administration"))
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(capabilities.supportsSlice2AnyParcelMutation
                        ? "Each administrative action is gated by your parcel ownership and group power bits."
                        : AppLocalization.string("parcel.read_only_note", locale: locale))
                        .linkpointFont(.footnote)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(statusMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(
                MoreScreen.parcel.localizedLabel(
                    in: locale,
                    parcelMutationAvailable: teleportStore.supportsParcelMutation
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .onAppear {
                syncDraftFromParcel(force: true)
            }
            .onChange(of: parcel?.localId) { _, _ in
                syncDraftFromParcel(force: true)
            }
            .onChange(of: draftName) { _, value in
                editDraft?.setName(value)
            }
            .onChange(of: draftDescription) { _, value in
                editDraft?.setDescription(value)
            }
            .onChange(of: draftMusicUrl) { _, value in
                editDraft?.setMusicUrl(value)
            }
            .onChange(of: draftMediaUrl) { _, value in
                editDraft?.setMediaUrl(value)
            }
            .onChange(of: draftFlags) { _, value in
                editDraft?.setFlags(Int64(value))
            }
            .interactiveDismissDisabled(
                editDraft?.interactiveDismissDisabled ?? false
            )
            .sheet(isPresented: $showingAccessSheet) {
                ParcelAccessListSheetView(
                    canManageAllowed: capabilities.updateParcelAccessList && canPerform(.manageAllowed),
                    canManageBanned: capabilities.updateParcelAccessList && canPerform(.manageBanned),
                    adminGroups: adminGroups
                )
            }
            .confirmationDialog(
                returnConfirmSpec(for: pendingReturnKind)?.title ?? "Return Parcel Objects?",
                isPresented: Binding(
                    get: { pendingReturnKind != nil },
                    set: { if !$0 { pendingReturnKind = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingReturnKind
            ) { kind in
                Button(returnConfirmSpec(for: kind)?.confirmLabel ?? "Return", role: .destructive) {
                    executeReturn(kind: kind)
                    pendingReturnKind = nil
                }
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingReturnKind = nil
                }
            } message: { kind in
                Text(returnConfirmSpec(for: kind)?.message ?? "Return objects from this parcel?")
            }
        }
        .accessibilityIdentifier("parcel_info_view")
        .sheet(item: $activeParcelVideo) { videoTarget in
            ParcelVideoPlayerSheetView(
                target: videoTarget,
                effectiveVolume: sharedMediaController.effectiveParcelVideoVolume,
                isMuted: voiceStore.soundAudioSettings.mainMuted || sharedMediaController.isParcelVideoMuted,
                isMainMuted: voiceStore.soundAudioSettings.mainMuted,
                onToggleMute: {
                    sharedMediaController.toggleParcelVideoMuted()
                },
                onClose: {
                    activeParcelVideo = nil
                    parcelAudioPlayer.setParcelVideoActive(false)
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(item: $activeParcelWebMedia) { mediaTarget in
            SharedMediaSheetView(
                target: mediaTarget,
                endpointPolicy: lifecycleStore.endpointSecurityPolicy,
                hostFilter: sharedMediaController.activeHostFilter,
                autoplayMedia: voiceStore.soundAudioSettings.autoplayMedia,
                isMuted: sharedMediaController.effectiveSharedMediaMuted,
                isMainMuted: voiceStore.soundAudioSettings.mainMuted,
                onToggleMute: {
                    sharedMediaController.toggleSharedMediaMuted()
                },
                onClose: {
                    activeParcelWebMedia = nil
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(item: $pendingMediaApproval) { prompt in
            SharedMediaApprovalSheetView(
                prompt: prompt,
                onAllowOnce: {
                    sharedMediaController.allowOnce(prompt)
                    pendingMediaApproval = nil
                    mediaErrorMessage = nil
                    presentValidatedParcelMedia(url: prompt.url, host: prompt.host)
                },
                onAllowDomain: {
                    sharedMediaController.allowDomain(prompt, voiceStore: voiceStore)
                    pendingMediaApproval = nil
                    mediaErrorMessage = nil
                    presentValidatedParcelMedia(url: prompt.url, host: prompt.host)
                },
                onOpenExternally: {
                    pendingMediaApproval = nil
                    openUrlInSafari(prompt.url)
                },
                onCancel: {
                    pendingMediaApproval = nil
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(item: $activeSafariMediaUrl) { item in
            #if canImport(SafariServices) && canImport(UIKit)
                SafariMediaSheetView(url: item.url)
                    .ignoresSafeArea()
            #else
                VStack(spacing: 12) {
                    Text(item.url.absoluteString)
                        .linkpointFont(.footnote)
                    Button(L10n.Shell.Ui.openInBrowser.key) {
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
                Text(LocalizedStringKey("parcel.audio_stream"))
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
                    Label(L10n.Shell.Ui.resumeAudio.key, systemImage: "arrow.clockwise.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("parcel_audio_recover_button")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func parcelStreamCoordinatorControlsSection() -> some View {
        HStack {
            Text(LocalizedStringKey("parcel.playback_status"))
                .foregroundStyle(.secondary)
            Spacer()
            Text(voiceStore.parcelAudioStreamState.statusLabel)
                .linkpointFont(.footnote)
                .foregroundStyle(parcelAudioStatusColor)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("parcel_audio_stream_status")

        HStack(spacing: 12) {
            Button {
                voiceStore.setParcelAudioEnabled(true)
            } label: {
                Label(L10n.Shell.Common.play.key, systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(voiceStore.parcelAudioEnabled && !voiceStore.parcelAudioStreamState.isError)
            .accessibilityIdentifier("parcel_audio_play_button")

            Button {
                voiceStore.setParcelAudioEnabled(false)
            } label: {
                Label(L10n.Shell.Common.stop.key, systemImage: "stop.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!voiceStore.parcelAudioEnabled && voiceStore.parcelAudioStreamState == .stopped)
            .accessibilityIdentifier("parcel_audio_stop_button")
        }
        .padding(.vertical, 4)

        AccessibleLabeledSlider(
            label: L10n.Shell.Ui.streamVolume.localized(in: locale),
            value: Binding(
                get: { voiceStore.soundAudioSettings.parcelStreamVolume },
                set: { voiceStore.setParcelStreamVolume($0) }
            ),
            range: 0.0 ... 1.0,
            step: 0.05,
            unit: .percent,
            enabled: !voiceStore.soundAudioSettings.mainMuted
        )
        .accessibilityIdentifier("parcel_audio_stream_volume")
    }

    @ViewBuilder
    private func parcelMediaHandoffSection(mediaUrl: String) -> some View {
        let previewValidation = ParcelMediaUrlValidation.validate(
            mediaUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        let isDirectVideo: Bool = {
            if case .allowed(let url, _) = previewValidation {
                return ParcelMediaContentKind.classify(url: url) == .directVideo
            }
            return false
        }()
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LocalizedStringKey("parcel.media"))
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

            HStack(spacing: 10) {
                Button {
                    openValidatedParcelMedia(mediaUrl)
                } label: {
                    if isDirectVideo {
                        Label("Play Video", systemImage: "play.rectangle.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        Label(L10n.Settings.openMedia.key, systemImage: "globe")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("parcel_media_open_button")

                Button {
                    openValidatedParcelMediaInSafari(mediaUrl)
                } label: {
                    Label("Safari", systemImage: "safari")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Open parcel media in Safari")
                .accessibilityIdentifier("parcel_media_safari_button")
            }
        }
        .padding(.vertical, 4)
    }

    private func openValidatedParcelMedia(_ rawUrl: String) {
        let evaluation = ParcelMediaUrlValidation.evaluate(
            rawUrl,
            policy: lifecycleStore.endpointSecurityPolicy,
            hostFilter: sharedMediaController.activeHostFilter,
            source: .parcelMedia
        )
        switch evaluation {
        case .allowed(let url, let host):
            mediaErrorMessage = nil
            presentValidatedParcelMedia(url: url, host: host)
        case .requiresUserApproval(let url, let host, let reason):
            mediaErrorMessage = reason
            pendingMediaApproval = SharedMediaApprovalPrompt(
                title: parcel?.displayName ?? "Parcel Media",
                url: url,
                host: host,
                source: .parcelMedia,
                navBarStyle: .standard,
                homeUrl: url
            )
        case .blocked(let reason):
            mediaErrorMessage = reason
        case .empty:
            mediaErrorMessage = "No parcel media URL is set for this parcel."
        }
    }

    private func presentValidatedParcelMedia(url: URL, host: String) {
        let kind = ParcelMediaContentKind.classify(url: url)
        switch kind {
        case .directVideo:
            parcelAudioPlayer.setParcelVideoActive(true)
            activeParcelVideo = ParcelVideoTarget(
                title: parcel?.displayName ?? "Parcel Video",
                url: url,
                verifiedHost: host,
                source: .parcelMedia
            )
        case .webPage:
            guard voiceStore.soundAudioSettings.sharedMediaEnabled else {
                mediaErrorMessage = "Shared Media is disabled in Sound & Media settings."
                return
            }
            activeParcelWebMedia = SharedMediaTarget(
                title: parcel?.displayName ?? "Parcel Media",
                currentUrl: url,
                homeUrl: url,
                verifiedHost: host,
                navBarStyle: .standard,
                source: .parcelMedia
            )
        }
    }

    private func openValidatedParcelMediaInSafari(_ rawUrl: String) {
        let validation = ParcelMediaUrlValidation.validate(
            rawUrl,
            policy: lifecycleStore.endpointSecurityPolicy
        )
        switch validation {
        case .allowed(let url, _):
            mediaErrorMessage = nil
            openUrlInSafari(url)
        case .blocked(let reason):
            mediaErrorMessage = reason
        case .empty:
            mediaErrorMessage = "No parcel media URL is set for this parcel."
        }
    }

    private func openUrlInSafari(_ url: URL) {
        #if canImport(SafariServices) && canImport(UIKit)
            activeSafariMediaUrl = IdentifiableMediaUrl(url: url)
        #else
            openURL(url)
        #endif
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

    private var parcelAudioStatusColor: Color {
        switch voiceStore.parcelAudioStreamState {
        case .playing:
            return .green
        case .error:
            return .red
        case .stopped, .buffering, .pausedForVoice, .pausedForInterruption:
            return .secondary
        }
    }

    private func flagToggleRow(title: String, bit: Int, id: String) -> some View {
        AccessibleSwitchRow(
            title: title,
            isOn: Binding(
                get: { (draftFlags & bit) != 0 },
                set: { enabled in
                    if enabled {
                        draftFlags |= bit
                    } else {
                        draftFlags &= ~bit
                    }
                }
            ),
            accessibilityIdentifier: id
        )
    }

    private func draftSnapshot(
        for parcel: ParcelSnapshot
    ) -> ParcelDraftSnapshot {
        ParcelDraftSnapshot(
            localId: parcel.localId,
            name: parcel.name,
            description: parcel.descriptionText,
            musicUrl: parcel.musicUrl ?? "",
            mediaUrl: parcel.mediaUrl ?? "",
            parcelFlags: Int64(parcel.flags ?? 0),
            landingTypeCode: 0,
            userLocation: ParcelDraftVec(x: 0, y: 0, z: 0),
            userLookAt: ParcelDraftVec(x: 0, y: 0, z: 0),
            otherCleanTime: 0,
            passPrice: 0,
            passHours: 0
        )
    }

    private func applyEditDraftToFields() {
        guard let editDraft else { return }
        draftName = editDraft.name
        draftDescription = editDraft.description
        draftMusicUrl = editDraft.musicUrl
        draftMediaUrl = editDraft.mediaUrl
        draftFlags = Int(editDraft.flags)
    }

    private func syncDraftFromParcel(force: Bool) {
        guard let parcel else { return }
        if !force && loadedParcelLocalId == parcel.localId { return }
        let snapshot = draftSnapshot(for: parcel)
        if var draft = editDraft {
            draft.reconcile(snapshot)
            editDraft = draft
            if draft.pendingParcelSwitch != nil {
                return
            }
            loadedParcelLocalId = draft.localId
            applyEditDraftToFields()
            return
        }
        loadedParcelLocalId = parcel.localId
        editDraft = ParcelEditDraftPolicy(parcel: snapshot)
        applyEditDraftToFields()
    }

    private func saveParcelSettings() {
        guard canSaveProperties else { return }
        saving = true
        statusMessage = ParcelAdminGatingPolicy.savingMessage
        let draft = ParcelPropertyUpdateDraft(
            name: canEditIdentity ? draftName : (parcel?.name ?? ""),
            descriptionText: canEditIdentity ? draftDescription : (parcel?.descriptionText ?? ""),
            musicUrl: canEditMedia ? draftMusicUrl : (parcel?.musicUrl ?? ""),
            mediaUrl: canEditMedia ? draftMediaUrl : (parcel?.mediaUrl ?? ""),
            flags: canEditFlags ? draftFlags : (parcel?.flags ?? 0)
        )
        Task {
            let outcome = await teleportStore.updateParcelProperties(
                draft: draft,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            saving = false
            statusMessage = teleportStore.parcelAdminStatusMessage ?? ParcelSaveSyncWait.message(
                for: outcome,
                confirmedMessage: ParcelAdminGatingPolicy.savedMessage
            )
        }
    }

    private func executeReturn(kind: ParcelReturnKind) {
        Task {
            let ok = await teleportStore.returnParcelObjects(
                kind: kind,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            statusMessage = ok
                ? "Requested \(kind.label.lowercased())."
                : (teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage)
        }
    }

    private func returnConfirmSpec(for kind: ParcelReturnKind?) -> ConfirmDestructiveSpec? {
        guard let kind else { return nil }
        let action: ConfirmDestructiveAction = kind == .group ? .returnParcelGroup : .returnParcelOthers
        return ConfirmDestructiveUndoPolicy.spec(for: action, name: parcel?.displayName ?? "this parcel")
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

/// Sheet for managing a parcel's Allow and Ban access lists (Slice 2).
private struct ParcelAccessListSheetView: View {
    let canManageAllowed: Bool
    let canManageBanned: Bool
    let adminGroups: [ParcelAdminGroup]

    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale

    @State private var selectedTab: AccessTab = .allowed
    @State private var newResidentUuid = ""
    @State private var newResidentName = ""
    @State private var statusMessage: String?

    private enum AccessTab: String, CaseIterable {
        case allowed = "Allowed"
        case banned = "Banned"
    }

    private var activeEntries: [ParcelAccessEntry] {
        selectedTab == .banned ? teleportStore.parcelBanList : teleportStore.parcelAccessList
    }

    private var canEditCurrentTab: Bool {
        selectedTab == .banned ? canManageBanned : canManageAllowed
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(L10n.Shell.Ui.accessList.key, selection: $selectedTab) {
                        ForEach(AccessTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                }

                if canEditCurrentTab {
                    Section {
                        AccessibleLabeledTextField("Resident UUID", text: $newResidentUuid)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        AccessibleLabeledTextField("Display Name", text: $newResidentName, prompt: "Display Name (optional)")
                        Button(L10n.Shell.Ui.addToList.formatted(in: locale, ["v1": "\(selectedTab.rawValue)"])) {
                            addEntry()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(UUID(uuidString: newResidentUuid.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                    } header: {
                        Text(L10n.Parcel.addEntry.key)
                            .accessibilityAddTraits(.isHeader)
                    }
                }

                Section {
                    if activeEntries.isEmpty {
                        Text(AppLocalization.string("parcel.no_entries_in_list", locale: locale, placeholders: ["tab": selectedTab.rawValue.lowercased()]))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(activeEntries) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.displayName)
                                        .linkpointFont(.body)
                                    Text(entry.id.uuidString)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if canEditCurrentTab {
                                    Button(L10n.Shell.Common.remove.key, role: .destructive) {
                                        removeEntry(entry)
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("\(selectedTab.rawValue) (\(activeEntries.count))")
                        .accessibilityAddTraits(.isHeader)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(statusMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Ui.accessBanLists.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .task {
                await teleportStore.refreshParcelAccessLists()
            }
        }
    }

    private func addEntry() {
        let trimmedId = newResidentUuid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmedId) else { return }
        let entry = ParcelAccessEntry(id: uuid, name: newResidentName)
        var updated = activeEntries
        if !updated.contains(where: { $0.id == uuid }) {
            updated.append(entry)
        }
        let isBan = selectedTab == .banned
        Task {
            let ok = await teleportStore.updateParcelAccessList(
                isBanList: isBan,
                entries: updated,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            if ok {
                newResidentUuid = ""
                newResidentName = ""
                statusMessage = "Updated \(selectedTab.rawValue.lowercased()) list."
            } else {
                statusMessage = teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage
            }
        }
    }

    private func removeEntry(_ entry: ParcelAccessEntry) {
        let updated = activeEntries.filter { $0.id != entry.id }
        let isBan = selectedTab == .banned
        Task {
            let ok = await teleportStore.updateParcelAccessList(
                isBanList: isBan,
                entries: updated,
                selfId: lifecycleStore.selfId,
                groups: adminGroups
            )
            statusMessage = ok
                ? "Removed \(entry.displayName)."
                : (teleportStore.parcelAdminStatusMessage ?? ParcelAdminGatingPolicy.notAuthorizedMessage)
        }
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
