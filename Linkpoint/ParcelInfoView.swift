// ParcelInfoView.swift — Parcel details view (`MoreScreen.parcel`
// and docked `parcel` panel) displaying live `session.parcel` metadata,
// native `AVPlayer` parcel audio controls, explicit `SFSafariViewController`
// handoff for validated `mediaUrl`, and `ParcelAdminGatingPolicy` read-only status.

#if canImport(SafariServices) && canImport(UIKit)
    import SafariServices
#endif
import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(\.openURL) private var openURL

    @State private var activeSafariMediaUrl: IdentifiableMediaUrl?
    @State private var mediaErrorMessage: String?

    private var parcel: ParcelSnapshot? {
        teleportStore.currentParcel
    }

    private var regionName: String? {
        teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
    }

    /// Evaluates parcel authority using `ParcelAdminGatingPolicy`. Group powers
    /// and parcel mutation verbs are not yet exposed by the shared core, so
    /// `controlState` remains strictly read-only on iOS.
    private var authority: ParcelAdminAuthority {
        ParcelAdminGatingPolicy.authority(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: []
        )
    }

    private var controlState: ParcelAdminControlState {
        ParcelAdminGatingPolicy.controlState(canManage: false, saving: false)
    }

    private var authorityLabel: String {
        switch authority {
        case .none: return "Visitor (read-only)"
        case .owner: return "Parcel Owner (read-only on iOS)"
        case .estateOwner: return "Estate Owner (read-only on iOS)"
        case .godlike: return "Godlike (read-only on iOS)"
        case .groupOfficer: return "Group Officer (read-only on iOS)"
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
                        infoRow("Parcel", value: parcel.displayName)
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

                    if parcel.musicUrl != nil || parcel.mediaUrl != nil {
                        Section {
                            if let musicUrl = parcel.musicUrl {
                                parcelAudioStreamSection(musicUrl: musicUrl)
                                parcelStreamCoordinatorControlsSection()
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

                Section {
                    Button {} label: {
                        Label("Save Parcel Settings (Read-Only)", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!controlState.saveEnabled)
                    .accessibilityIdentifier("parcel_save_disabled_button")

                    Button {} label: {
                        Label("Manage Access & Ban Lists (Read-Only)", systemImage: "person.2.slash")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!controlState.accessControlsEnabled)
                    .accessibilityIdentifier("parcel_access_disabled_button")

                    Button {} label: {
                        Label("Return Parcel Objects (Read-Only)", systemImage: "arrow.uturn.backward.circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!controlState.returnEnabled)
                    .accessibilityIdentifier("parcel_return_disabled_button")
                } header: {
                    Text("Administration")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Parcel editing, access-list updates, and object returns are currently read-only on iOS.")
                        .linkpointFont(.footnote)
                }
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
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func parcelStreamCoordinatorControlsSection() -> some View {
        HStack {
            Text("Playback Status")
                .foregroundStyle(.secondary)
            Spacer()
            Text(voiceStore.parcelAudioState.statusLabel)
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
                Label("Play", systemImage: "play.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(voiceStore.parcelAudioEnabled && !voiceStore.parcelAudioState.isError)
            .accessibilityIdentifier("parcel_audio_play_button")

            Button {
                voiceStore.setParcelAudioEnabled(false)
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!voiceStore.parcelAudioEnabled && voiceStore.parcelAudioState == .stopped)
            .accessibilityIdentifier("parcel_audio_stop_button")
        }
        .padding(.vertical, 4)

        AccessibleLabeledSlider(
            label: "Stream volume",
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

    private var parcelAudioStatusColor: Color {
        switch voiceStore.parcelAudioState {
        case .playing:
            return .green
        case .error:
            return .red
        case .stopped, .buffering, .pausedForVoice, .pausedForInterruption:
            return .secondary
        }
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
