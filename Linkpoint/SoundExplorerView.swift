// Linkpoint — Dedicated Sound Explorer view for inspecting active and recent
// in-world sounds, previewing locally, focusing the camera, stopping voices,
// and one-tap temporary or permanent sound blacklisting.

import SwiftUI

struct SoundExplorerView: View {
    var embeddedInNavigationStack: Bool = false

    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var filter = SoundExplorerFilter()
    @State private var frozenEntries: [SoundExplorerEntry]?
    @State private var statusMessage: String?

    private var displayedEntries: [SoundExplorerEntry] {
        SoundExplorerPolicy.displayedEntries(
            liveEntries: voiceStore.soundExplorerEntries,
            frozenEntries: frozenEntries,
            filter: filter
        )
    }

    private var currentRegionName: String {
        if case .connected(let session) = lifecycleStore.state {
            let trimmed = (session.regionName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return ""
    }

    var body: some View {
        List {
            filterSection
            soundsSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if voiceStore.previewingSoundId != nil {
                    Button {
                        voiceStore.stopLocalSoundPreview()
                    } label: {
                        Label(L10n.Shell.Sound.soundExplorerStopLocally.key, systemImage: "stop.circle.fill")
                    }
                    .accessibilityIdentifier("sound_explorer_stop_local_toolbar")
                }
                Button {
                    frozenEntries = nil
                    voiceStore.clearSoundExplorerHistory()
                } label: {
                    Label(L10n.Shell.Sound.soundExplorerClearHistory.key, systemImage: "trash")
                }
                .disabled(voiceStore.soundExplorerEntries.isEmpty)
                .accessibilityIdentifier("sound_explorer_clear_history")
            }
        }
        .onDisappear {
            if voiceStore.previewingSoundId != nil {
                voiceStore.stopLocalSoundPreview()
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Sound.soundExplorer,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    private var filterSection: some View {
        Section {
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.soundExplorerFilterAvatars.localized(in: locale),
                isOn: $filter.showAvatars,
                accessibilityIdentifier: "sound_explorer_filter_avatars"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.soundExplorerFilterObjects.localized(in: locale),
                isOn: $filter.showObjects,
                accessibilityIdentifier: "sound_explorer_filter_objects"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.soundExplorerFilterRepeated.localized(in: locale),
                isOn: $filter.showRepeatedAssets,
                accessibilityIdentifier: "sound_explorer_filter_repeated"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Sound.soundExplorerPauseLog.localized(in: locale),
                isOn: Binding(
                    get: { filter.pauseLog },
                    set: { paused in
                        filter.pauseLog = paused
                        if paused {
                            frozenEntries = voiceStore.soundExplorerEntries
                        } else {
                            frozenEntries = nil
                        }
                    }
                ),
                accessibilityIdentifier: "sound_explorer_pause_log"
            )
        } header: {
            Text(L10n.Shell.Sound.soundExplorerFilters.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            if let statusMessage {
                Text(statusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPoliteStatus(statusMessage)
            }
        }
    }

    private var soundsSection: some View {
        Section {
            if displayedEntries.isEmpty {
                Text(L10n.Shell.Sound.soundExplorerEmpty.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("sound_explorer_empty_state")
            } else {
                ForEach(displayedEntries) { entry in
                    soundRow(for: entry)
                }
            }
        } header: {
            Text(L10n.Shell.Sound.soundExplorerSoundsSection.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func soundRow(for entry: SoundExplorerEntry) -> some View {
        let isBlacklisted = socialChatStore.assetBlacklistSnapshot.soundIds.contains(entry.soundId)
        let isPreviewing = (voiceStore.previewingSoundId == entry.soundId)
        let ownerLabel = entry.displayOwnerLabel
        let objectLabel = entry.displayObjectLabel

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(
                    entry.isPlaying
                        ? L10n.Shell.Sound.soundExplorerPlaying.key
                        : L10n.Shell.Sound.soundExplorerRecent.key
                )
                .linkpointFont(.caption)
                .foregroundStyle(entry.isPlaying ? theme.extra.ok.color : Color.secondary)

                Text(sourceLabel(for: entry.sourceKind).key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)

                Text(playbackLabel(for: entry.playbackKind).key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)

                if entry.repeatCount > 1 {
                    Text("×\(entry.repeatCount)")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if isBlacklisted {
                    Text(L10n.Shell.Sound.soundExplorerBlacklistedBadge.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.error.color)
                }
            }

            if !ownerLabel.isEmpty {
                HStack(spacing: 4) {
                    Text(L10n.Shell.Sound.soundExplorerOwnerLabel.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Text(ownerLabel)
                        .linkpointFont(.subheadline)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 4) {
                Text(L10n.Shell.Sound.soundExplorerObjectLabel.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(objectLabel)
                    .linkpointFont(.subheadline)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                Text(L10n.Shell.Sound.soundExplorerSoundUuidLabel.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Text(entry.soundId.uuidString.lowercased())
                    .linkpointFont(.caption, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        if isPreviewing {
                            voiceStore.stopLocalSoundPreview()
                        } else {
                            voiceStore.previewSoundLocally(entry.soundId)
                        }
                    } label: {
                        Label(
                            isPreviewing
                                ? L10n.Shell.Sound.soundExplorerStopLocally.key
                                : L10n.Shell.Sound.soundExplorerPlayLocally.key,
                            systemImage: isPreviewing ? "stop.fill" : "play.fill"
                        )
                        .linkpointFont(.caption)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("sound_explorer_preview_\(entry.soundId.uuidString.lowercased())")

                    Button {
                        focusCamera(on: entry)
                    } label: {
                        Label(L10n.Shell.Sound.soundExplorerLookAt.key, systemImage: "scope")
                            .linkpointFont(.caption)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!entry.hasValidPosition)
                    .accessibilityIdentifier("sound_explorer_look_at_\(entry.soundId.uuidString.lowercased())")

                    Button {
                        voiceStore.stopActiveSound(
                            channelId: entry.activeChannelId,
                            soundId: entry.soundId
                        )
                    } label: {
                        Label(L10n.Shell.Sound.soundExplorerStop.key, systemImage: "speaker.slash.fill")
                            .linkpointFont(.caption)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!entry.isPlaying)
                    .accessibilityIdentifier("sound_explorer_stop_\(entry.soundId.uuidString.lowercased())")

                    if isBlacklisted {
                        Button {
                            _ = socialChatStore.removeAssetBlacklistEntry(id: entry.soundId)
                        } label: {
                            Label(
                                L10n.Shell.Sound.soundExplorerRemoveBlacklist.key,
                                systemImage: "arrow.uturn.backward.circle"
                            )
                            .linkpointFont(.caption)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("sound_explorer_unblacklist_\(entry.soundId.uuidString.lowercased())")
                    } else {
                        Button {
                            blacklistSound(entry: entry, permanent: false)
                        } label: {
                            Label(
                                L10n.Shell.Sound.soundExplorerBlacklistTemp.key,
                                systemImage: "hand.raised"
                            )
                            .linkpointFont(.caption)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("sound_explorer_blacklist_temp_\(entry.soundId.uuidString.lowercased())")

                        Button(role: .destructive) {
                            blacklistSound(entry: entry, permanent: true)
                        } label: {
                            Label(
                                L10n.Shell.Sound.soundExplorerBlacklistPerm.key,
                                systemImage: "hand.raised.slash.fill"
                            )
                            .linkpointFont(.caption)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("sound_explorer_blacklist_perm_\(entry.soundId.uuidString.lowercased())")
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func sourceLabel(for kind: SoundExplorerSourceKind) -> L10nKey {
        switch kind {
        case .avatar:
            return L10n.Shell.Sound.soundExplorerSourceAvatar
        case .object:
            return L10n.Shell.Sound.soundExplorerSourceObject
        }
    }

    private func playbackLabel(for kind: SoundExplorerPlaybackKind) -> L10nKey {
        switch kind {
        case .looping:
            return L10n.Shell.Sound.soundExplorerPlaybackLooping
        case .triggered:
            return L10n.Shell.Sound.soundExplorerPlaybackTriggered
        case .attached:
            return L10n.Shell.Sound.soundExplorerPlaybackAttached
        }
    }

    private func focusCamera(on entry: SoundExplorerEntry) {
        guard let pos = entry.position, pos.isFinite else {
            statusMessage = L10n.Shell.Sound.soundExplorerFocusUnavailable.localized(in: locale)
            return
        }
        let focused = renderingSettingsStore.focusCameraOnWorldPoint(
            x: Double(pos.x),
            y: Double(pos.y),
            z: Double(pos.z)
        )
        statusMessage = focused
            ? L10n.Shell.Sound.soundExplorerFocusedStatus.localized(in: locale)
            : L10n.Shell.Sound.soundExplorerFocusUnavailable.localized(in: locale)
    }

    private func blacklistSound(entry: SoundExplorerEntry, permanent: Bool) {
        let label = entry.displayOwnerLabel.isEmpty
            ? entry.displayObjectLabel
            : "\(entry.displayObjectLabel) (\(entry.displayOwnerLabel))"
        let blacklistEntry = AssetBlacklistEntry(
            id: entry.soundId,
            name: label,
            type: .sound,
            regionName: currentRegionName,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        _ = socialChatStore.addAssetBlacklistEntry(blacklistEntry, permanent: permanent)
    }
}
