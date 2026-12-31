// MuteAndBlacklistView.swift — Dedicated native SwiftUI view for Slice 3
// moderation: server-synced Mute List (`MoreScreen.blocked`, docked `mute_list`)
// and local Asset Blacklist / derender manager (docked `blacklist`).
// Kept strictly separate from `OmnifilterSettingsView` (message rules).

import SwiftUI

enum MuteAndBlacklistTab: String, CaseIterable {
    case muted = "Muted (Server)"
    case blacklist = "Asset Blacklist"

    var labelKey: L10nKey {
        switch self {
        case .muted: return L10n.Shell.Typed.EnumLabel.muteTabMuted
        case .blacklist: return L10n.Shell.Typed.EnumLabel.muteTabBlacklist
        }
    }
}

struct MuteAndBlacklistView: View {
    var initialTab: MuteAndBlacklistTab = .muted
    var showsDoneButton: Bool = false

    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var selectedTab: MuteAndBlacklistTab = .muted
    @State private var searchQuery = ""
    @State private var muteTypeFilter: MuteEntryType?
    @State private var blacklistScope: AssetBlacklistScope = .all
    @State private var showingAddMuteSheet = false
    @State private var showingAddBlacklistSheet = false
    @State private var pendingUnmuteEntry: MuteEntry?
    @State private var showingClearTemporaryConfirm = false
    @State private var initializedTab = false

    private var filteredMutes: [MuteEntry] {
        MuteListPolicy.filtered(
            socialChatStore.muteList,
            query: searchQuery,
            typeFilter: muteTypeFilter
        )
    }

    private var filteredBlacklist: [(entry: AssetBlacklistEntry, isPermanent: Bool)] {
        AssetBlacklistPolicy.filter(
            socialChatStore.assetBlacklistSnapshot,
            scope: blacklistScope,
            type: nil,
            query: searchQuery
        )
    }

    var body: some View {
        List {
            Section {
                Picker(L10n.Shell.Ui.moderationSection.key, selection: $selectedTab) {
                    ForEach(MuteAndBlacklistTab.allCases, id: \.self) { tab in
                        Text(tab.labelKey.key).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mute_blacklist_tab_picker")

                AccessibleLabeledTextField(
                    "Search",
                    text: $searchQuery,
                    prompt: selectedTab == .muted ? "Search muted residents or objects" : "Search derendered assets",
                    accessibilityIdentifier: "mute_blacklist_search_field"
                )
                // Bevel per-field adoption
                // (c1206): the mute/blacklist
                // search well takes the s2066
                // text-field bevel host
                // (sunken, rimless, enabled
                // forwarded -- this field is
                // never disabled), following
                // s2138-s2148, c1201-c1205.
                // Applied on the field itself
                // so the overlay matches the
                // well across both tabs. The
                // view gains the
                // linkpointTheme environment
                // value the host parameters
                // read. The s2063 gate keeps
                // every non-skeuomorph pack
                // on the existing well
                // unchanged; the overlay is
                // decorative and
                // hit-test-transparent, so
                // entry, filtering, and the
                // touch target are
                // untouched. Corner is the
                // pack cornerSmall floored
                // at 8 pt, 0 when the pack
                // geometry is rectangular.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }

            if selectedTab == .muted {
                mutedSection
            } else {
                blacklistSection
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(selectedTab == .muted ? "Blocked & Muted" : "Asset Blacklist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if selectedTab == .muted {
                    Button {
                        showingAddMuteSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(!socialChatStore.muteCapabilities.muteListSync)
                    .accessibilityLabel(L10n.Shell.Ui.addMutedEntry.key)
                    .accessibilityIdentifier("mute_list_add_button")
                } else {
                    Button {
                        showingAddBlacklistSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(L10n.Shell.Ui.addAssetToBlacklist.key)
                    .accessibilityIdentifier("blacklist_add_button")
                }
            }
        }
        .onAppear {
            if !initializedTab {
                selectedTab = initialTab
                initializedTab = true
            }
        }
        .task {
            if socialChatStore.muteCapabilities.muteListSync {
                await socialChatStore.refreshMuteList()
            }
        }
        .sheet(isPresented: $showingAddMuteSheet) {
            AddMuteEntrySheetView()
        }
        .sheet(isPresented: $showingAddBlacklistSheet) {
            AddBlacklistEntrySheetView(
                regionName: teleportStore.minimapSnapshot?.regionName ?? ""
            )
        }
        .alert(
            L10n.Shell.Ui.unmuteEntry.key,
            isPresented: Binding(
                get: { pendingUnmuteEntry != nil },
                set: { if !$0 { pendingUnmuteEntry = nil } }
            ),
            presenting: pendingUnmuteEntry
        ) { entry in
            Button(L10n.Shell.Ui.unmute.key, role: .destructive) {
                Task {
                    _ = await socialChatStore.removeMuteEntry(entry)
                }
                pendingUnmuteEntry = nil
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingUnmuteEntry = nil
            }
        } message: { entry in
            Text(AppLocalization.string("mutelist.remove_confirm", locale: locale, placeholders: ["name": entry.displayName]))
        }
        .alert(L10n.Shell.Ui.clearTemporaryDerenders.key, isPresented: $showingClearTemporaryConfirm) {
            Button(L10n.Shell.AssetBlacklist.clearTemporary.key, role: .destructive) {
                _ = socialChatStore.clearTemporaryAssetBlacklist()
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(L10n.Shell.AssetBlacklist.restoreSessionTemporaryConfirm.key)
        }
        .linkpointSheetChrome(
            verbatimTitle: selectedTab == .muted ? "Blocked & Muted" : "Asset Blacklist",
            showsDismissButton: false
        )
        .accessibilityIdentifier("mute_and_blacklist_view")
    }

    @ViewBuilder
    private var mutedSection: some View {
        if !socialChatStore.muteCapabilities.muteListSync {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.AssetBlacklist.muteSyncUnavailable.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("mute_list_pending_banner")
            }
        }

        Section {
            HStack {
                Menu {
                    Button(L10n.Shell.AssetBlacklist.allTypes.key) { muteTypeFilter = nil }
                    ForEach(MuteEntryType.allCases, id: \.self) { type in
                        Button(type.label) { muteTypeFilter = type }
                    }
                } label: {
                    Label(muteTypeFilter?.label ?? "All Types", systemImage: "line.3.horizontal.decrease.circle")
                        .frame(minHeight: 44)
                }
                Spacer()
                Button(L10n.Shell.Common.refresh.key) {
                    Task {
                        await socialChatStore.refreshMuteList()
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(socialChatStore.muteListLoading || !socialChatStore.muteCapabilities.muteListSync)
            }
        } header: {
            Text(AppLocalization.string("mutelist.server_list_count", locale: locale, placeholders: ["count": "\(filteredMutes.count)"]))
                .accessibilityAddTraits(.isHeader)
        }

        Section {
            if socialChatStore.muteListLoading {
                AccessibleLoadingRow("Syncing mute list from simulator…", font: .subheadline)
            } else if filteredMutes.isEmpty {
                Text(socialChatStore.muteList.isEmpty
                    ? "No muted residents or objects."
                    : "No muted entries match your filter.")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filteredMutes) { entry in
                    let activeFlags = entry.effectiveFlags
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: entry.type.sfSymbol)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.displayName)
                                    .linkpointFont(.body)
                                Text(entry.type.label)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(L10n.Shell.Ui.unmute.key, role: .destructive) {
                                pendingUnmuteEntry = entry
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .disabled(!socialChatStore.muteCapabilities.muteListSync)
                        }

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 6),
                                GridItem(.flexible(), spacing: 6),
                            ],
                            spacing: 6
                        ) {
                            ForEach(MuteFlags.Channel.allCases) { channel in
                                muteChannelToggleButton(
                                    channel: channel,
                                    entry: entry,
                                    isActive: activeFlags.contains(channel.flag)
                                )
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }

        if let status = socialChatStore.muteListStatusMessage {
            Section {
                Text(status)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPoliteStatus(status)
            }
        }
    }

    @ViewBuilder
    private func muteChannelToggleButton(
        channel: MuteFlags.Channel,
        entry: MuteEntry,
        isActive: Bool
    ) -> some View {
        let button = Button {
            toggleMuteChannel(channel, for: entry)
        } label: {
            Label(channel.label, systemImage: channel.sfSymbol)
                .linkpointFont(.caption)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .disabled(!socialChatStore.muteCapabilities.muteListSync)
        .accessibilityLabel(
            L10n.Shell.AssetBlacklist.channelMuteForA11y.formatted(
                in: locale,
                values: [
                    "channel": channel.label,
                    "name": entry.displayName,
                ]
            )
        )
        .accessibilityValue(isActive ? "Muted" : "Allowed")
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "mute_flag_\(channel.id)",
                personId: entry.id.uuidString) ?? "")

        if isActive {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func toggleMuteChannel(_ channel: MuteFlags.Channel, for entry: MuteEntry) {
        var nextFlags = entry.effectiveFlags
        if nextFlags.contains(channel.flag) {
            nextFlags.remove(channel.flag)
            if nextFlags.isEmpty {
                pendingUnmuteEntry = entry
                return
            }
        } else {
            nextFlags.insert(channel.flag)
        }
        Task {
            _ = await socialChatStore.addMuteEntry(
                id: entry.id,
                name: entry.name,
                type: entry.type,
                flags: nextFlags.rawValue
            )
        }
    }

    @ViewBuilder
    private var blacklistSection: some View {
        Section {
            Picker(L10n.Shell.AssetBlacklist.scope.key, selection: $blacklistScope) {
                Text(L10n.Shell.AssetBlacklist.all.key).tag(AssetBlacklistScope.all)
                Text(L10n.Shell.AssetBlacklist.session.key).tag(AssetBlacklistScope.temporary)
                Text(L10n.Shell.AssetBlacklist.permanent.key).tag(AssetBlacklistScope.permanent)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)

            if !socialChatStore.assetBlacklistSnapshot.temporaryEntries.isEmpty {
                Button(role: .destructive) {
                    showingClearTemporaryConfirm = true
                } label: {
                    Label(L10n.Shell.Ui.clearSessionDerenders.key, systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("blacklist_clear_temporary_button")
            }
        } header: {
            Text(AppLocalization.string("mutelist.local_blacklist_count", locale: locale, placeholders: ["count": "\(filteredBlacklist.count)"]))
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.AssetBlacklist.sessionDerendersFooter.key)
                .linkpointFont(.footnote)
        }

        Section {
            if filteredBlacklist.isEmpty {
                Text(socialChatStore.assetBlacklistSnapshot.isEmpty
                    ? "No locally derendered objects, avatars, textures, or sounds."
                    : "No blacklisted assets match your filter.")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filteredBlacklist, id: \.entry.id) { row in
                    let entry = row.entry
                    let isPerm = row.isPermanent
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name.isEmpty ? entry.id.uuidString : entry.name)
                                .linkpointFont(.body)
                            Text(L10n.Shell.Ui.label5.formatted(in: locale, ["v1": "\(entry.type.label)", "v2": "\(isPerm ? "Permanent" : "Session")"]))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L10n.Shell.AssetBlacklist.restore.key) {
                            _ = socialChatStore.removeAssetBlacklistEntry(id: entry.id)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

private struct AddMuteEntrySheetView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    @State private var name = ""
    @State private var uuidText = ""
    @State private var type: MuteEntryType = .resident
    @State private var selectedFlags: MuteFlags = .all
    @State private var submitting = false

    private var resolvedUUID: UUID {
        UUID(uuidString: uuidText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? MuteListPolicy.zeroUUID
    }

    private var canSubmit: Bool {
        !submitting
            && !selectedFlags.isEmpty
            && MuteListPolicy.isValidEntry(id: resolvedUUID, name: name, type: type)
    }

    var body: some View {
        Form {
            Section {
                Picker(L10n.Shell.Ui.type.key, selection: $type) {
                    ForEach(MuteEntryType.allCases, id: \.self) { entryType in
                        Text(entryType.label).tag(entryType)
                    }
                }
                .frame(minHeight: 44)

                // Bevel per-field adoption
                // (s2212): the add-mute-entry
                // name well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the sheet body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label and binding
                // untouched. The search
                // well above already
                // carries the c1206
                // external host.
                AccessibleLabeledTextField(
                    "Name",
                    text: $name,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                if type != .byName {
                    // Bevel per-field adoption
                    // (c1244): the add-mute-entry
                    // UUID well takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself), host on
                    // the field control,
                    // caption label outside
                    // the overlay, per field
                    // not to the sheet body.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, binding, prompt
                    // and keyboard traits
                    // untouched.
                    AccessibleLabeledTextField(
                        "UUID",
                        text: $uuidText,
                        prompt: "UUID (optional for name-only)",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
            } header: {
                Text(L10n.Shell.AssetBlacklist.muteEntry.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ForEach(MuteFlags.Channel.allCases) { channel in
                    AccessibleSwitchRow(
                        title: channel.label,
                        isOn: Binding(
                            get: { selectedFlags.contains(channel.flag) },
                            set: { enabled in
                                if enabled {
                                    selectedFlags.insert(channel.flag)
                                } else {
                                    selectedFlags.remove(channel.flag)
                                }
                            }
                        ),
                        accessibilityIdentifier: "mute_add_flag_\(channel.id)"
                    )
                }
            } header: {
                Text(L10n.Shell.AssetBlacklist.mutedChannelsHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Ui.addToMuteList.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Radar.mute.key) {
                    submitting = true
                    Task {
                        let ok = await socialChatStore.addMuteEntry(
                            id: resolvedUUID,
                            name: name,
                            type: type,
                            flags: selectedFlags.rawValue
                        )
                        submitting = false
                        if ok { dismiss() }
                    }
                }
                .disabled(!canSubmit)
                .frame(minHeight: 44)
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.addToMuteList,
            showsDismissButton: false
        )
    }
}

private struct AddBlacklistEntrySheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    let regionName: String
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var uuidText = ""
    @State private var name = ""
    @State private var type: AssetBlacklistType = .object
    @State private var permanent = false

    private var parsedUUID: UUID? {
        UUID(uuidString: uuidText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        Form {
            Section {
                // Bevel per-field adoption
                // (s2213): the add-blacklist
                // asset/object UUID well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the sheet body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // keyboard traits
                // untouched.
                AccessibleLabeledTextField(
                    "Asset or Object UUID",
                    text: $uuidText,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                // Bevel per-field adoption
                // (s2214): the add-blacklist
                // label well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the sheet body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // prompt untouched.
                AccessibleLabeledTextField(
                    "Label",
                    text: $name,
                    prompt: "Label (optional)",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Picker(L10n.Shell.Ui.assetType.key, selection: $type) {
                    ForEach(AssetBlacklistType.allCases, id: \.self) { assetType in
                        Text(assetType.label).tag(assetType)
                    }
                }
                .frame(minHeight: 44)
                AccessibleSwitchRow(
                    title: L10n.Shell.Ui.persistPermanently.localized(in: locale),
                    isOn: $permanent,
                    accessibilityIdentifier: "blacklist_add_permanent_toggle"
                )
            } header: {
                Text(L10n.Shell.AssetBlacklist.derenderEntry.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Ui.addToAssetBlacklist.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Ui.derender.key) {
                    guard let uuid = parsedUUID else { return }
                    let entry = AssetBlacklistEntry(
                        id: uuid,
                        name: name,
                        type: type,
                        regionName: regionName,
                        timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                    if socialChatStore.addAssetBlacklistEntry(entry, permanent: permanent) {
                        dismiss()
                    }
                }
                .disabled(parsedUUID == nil)
                .frame(minHeight: 44)
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.addToAssetBlacklist,
            showsDismissButton: false
        )
    }
}
