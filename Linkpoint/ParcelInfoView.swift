// ParcelInfoView.swift — Read-only parcel details view (`MoreScreen.parcel`
// and docked `parcel` panel) displaying live `session.parcel` metadata and
// enforcing `ParcelAdminGatingPolicy` read-only status.

import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore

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
                                infoRow("Audio Stream", value: musicUrl)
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
                            if let mediaUrl = parcel.mediaUrl {
                                infoRow("Parcel Media", value: mediaUrl)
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
                    Text("Parcel editing, access-list updates, and object returns are disabled until parcel mutation and group-power APIs are supported in the shared viewer core.")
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
