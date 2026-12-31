// RegionEstateView.swift — Dedicated Region & Estate administration workspace
// (`MoreScreen.regionEstate`, docked `region_estate` panel, and split cockpit
// `.regionEstate` pane) with Region & Debug, Access, Top Objects, and Estate
// & Covenant tabs, authority gating, runtime capability notices, and explicit
// confirmation dialogs for destructive simulator commands.

import SwiftUI

struct RegionEstateView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var selectedTab: RegionEstateTab = .regionDebug
    @State private var selectedRestartDelay: Int = RegionEstatePolicy.restartDelayPresetsSeconds[0]
    @State private var estateMessageDraft: String = ""
    @State private var kickResidentUuidDraft: String = ""
    @State private var selectedAccessKind: EstateAccessListKind = .estateManagers
    @State private var accessEntryUuidDraft: String = ""
    @State private var topObjectsKind: TopObjectsKind = .topScripts
    @State private var topObjectsFilter: String = ""
    @State private var topObjectsSort: TopObjectsSortOrder = .scoreDescending
    @State private var pendingDestructiveAction: RegionEstateDestructiveAction?
    @State private var refreshingCovenant: Bool = false

    private var authority: RegionEstateAuthorityContext {
        teleportStore.regionEstateAuthority(selfId: lifecycleStore.selfId)
    }

    private var capabilities: LinkpointBaseCapabilities {
        teleportStore.parcelCapabilities
    }

    private var currentDebugFlags: RegionDebugFlags {
        teleportStore.regionEstateInfo?.debugFlags ?? RegionDebugFlags()
    }

    private var regionDisplayName: String {
        if let infoName = teleportStore.regionEstateInfo?.regionName, !infoName.isEmpty {
            return infoName
        }
        if let miniName = teleportStore.minimapSnapshot?.regionName, !miniName.isEmpty {
            return miniName
        }
        return lifecycleStore.activeShellSession?.regionName ?? ""
    }

    private var estateDisplayName: String {
        if let infoEstate = teleportStore.regionEstateInfo?.estateName, !infoEstate.isEmpty {
            return infoEstate
        }
        if let covEstate = teleportStore.currentCovenant?.estateName, !covEstate.isEmpty {
            return covEstate
        }
        return teleportStore.currentParcel?.estateName ?? ""
    }

    private var filteredTopObjects: [TopObjectEntry] {
        RegionEstatePolicy.filterAndSortTopObjects(
            teleportStore.topObjectsEntries,
            query: topObjectsFilter,
            sortOrder: topObjectsSort
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            tabPicker
            Divider()
            List {
                statusHeaderSection
                switch selectedTab {
                case .regionDebug:
                    regionDebugTabSections
                case .access:
                    accessTabSections
                case .topObjects:
                    topObjectsTabSections
                case .estateCovenant:
                    estateCovenantTabSections
                }
            }
            .linkpointFormSurface()
        }
        .linkpointSheetChrome(
            verbatimTitle: MoreScreen.regionEstate.localizedLabel(in: locale),
            showsDismissButton: false
        )
        .accessibilityIdentifier("region_estate_view")
        .confirmationDialog(
            L10n.Shell.RegionEstate.confirmTitle.key,
            isPresented: Binding(
                get: { pendingDestructiveAction != nil },
                set: { if !$0 { pendingDestructiveAction = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDestructiveAction
        ) { action in
            Button(L10n.Shell.RegionEstate.confirmProceed.key, role: .destructive) {
                executeConfirmedAction(action)
                pendingDestructiveAction = nil
            }
            .accessibilityIdentifier("region_estate_confirm_proceed_button")
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingDestructiveAction = nil
            }
        } message: { action in
            Text(confirmationMessage(for: action).key)
        }
        .task {
            if teleportStore.regionEstateInfo == nil, capabilities.requestRegionInfo {
                _ = await teleportStore.refreshRegionEstateInfo()
            }
        }
    }

    // MARK: - Top Tab Picker

    private var tabPicker: some View {
        Picker(
            L10n.Shell.RegionEstate.sectionRegionSummary.key,
            selection: $selectedTab
        ) {
            ForEach(RegionEstateTab.allCases) { tab in
                Text(tabTitle(for: tab).key).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityIdentifier("region_estate_tab_picker")
    }

    // MARK: - Status & Authority Header

    @ViewBuilder
    private var statusHeaderSection: some View {
        Section {
            HStack(spacing: 8) {
                Label(roleLabel(for: authority.role).key, systemImage: roleIcon(for: authority.role))
                    .linkpointFont(.subheadline, weight: .semibold)
                Spacer()
                if teleportStore.regionEstateLoading {
                    ProgressView()
                        .accessibilityLabel(L10n.Shell.RegionEstate.loadingLabel.key)
                }
            }
            .accessibilityIdentifier("region_estate_role_banner")

            if !authority.canAdministerRegion {
                Text(L10n.Shell.RegionEstate.readOnlyNotice.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_read_only_notice")
            }

            if !capabilities.supportsRegionEstateAny {
                Text(L10n.Shell.RegionEstate.capabilityUnavailable.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_capability_unavailable")
            }

            if let status = teleportStore.regionEstateStatusMessage, !status.isEmpty {
                Text(status)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_status_message")
            }
        }
    }

    // MARK: - Tab 1: Region & Debug

    @ViewBuilder
    private var regionDebugTabSections: some View {
        Section {
            if !regionDisplayName.isEmpty {
                LabeledContent(L10n.Shell.RegionEstate.sectionRegionSummary.key, value: regionDisplayName)
            }
            if !estateDisplayName.isEmpty {
                LabeledContent(L10n.Shell.RegionEstate.covenantTitle.key, value: estateDisplayName)
            }
            Button {
                Task {
                    _ = await teleportStore.refreshRegionEstateInfo()
                }
            } label: {
                Label(L10n.Shell.RegionEstate.refreshRegionInfo.key, systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(teleportStore.regionEstateLoading || !capabilities.requestRegionInfo)
            .accessibilityIdentifier("region_estate_refresh_info_button")
        } header: {
            Text(L10n.Shell.RegionEstate.sectionRegionSummary.key)
                .accessibilityAddTraits(.isHeader)
        }

        Section {
            AccessibleSwitchRow(
                isOn: Binding(
                    get: { currentDebugFlags.disableScripts },
                    set: { handleDebugFlagChange(action: .toggleDisableScripts, enabling: $0) }
                ),
                accessibilityIdentifier: "region_estate_disable_scripts_toggle"
            ) {
                Text(L10n.Shell.RegionEstate.disableScripts.key)
                    .linkpointFont(.body)
            }
            .disabled(!authority.canPerform(.toggleDisableScripts) || !capabilities.estateOwnerMessage)

            AccessibleSwitchRow(
                isOn: Binding(
                    get: { currentDebugFlags.disableCollisions },
                    set: { handleDebugFlagChange(action: .toggleDisableCollisions, enabling: $0) }
                ),
                accessibilityIdentifier: "region_estate_disable_collisions_toggle"
            ) {
                Text(L10n.Shell.RegionEstate.disableCollisions.key)
                    .linkpointFont(.body)
            }
            .disabled(!authority.canPerform(.toggleDisableCollisions) || !capabilities.estateOwnerMessage)

            AccessibleSwitchRow(
                isOn: Binding(
                    get: { currentDebugFlags.disablePhysics },
                    set: { handleDebugFlagChange(action: .toggleDisablePhysics, enabling: $0) }
                ),
                accessibilityIdentifier: "region_estate_disable_physics_toggle"
            ) {
                Text(L10n.Shell.RegionEstate.disablePhysics.key)
                    .linkpointFont(.body)
            }
            .disabled(!authority.canPerform(.toggleDisablePhysics) || !capabilities.estateOwnerMessage)
        } header: {
            Text(L10n.Shell.RegionEstate.sectionDebugFlags.key)
                .accessibilityAddTraits(.isHeader)
        }

        Section {
            Picker(L10n.Shell.RegionEstate.restartDelayLabel.key, selection: $selectedRestartDelay) {
                ForEach(RegionEstatePolicy.restartDelayPresetsSeconds, id: \.self) { seconds in
                    Text("\(seconds / 60)m").tag(seconds)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!authority.canPerform(.scheduleRestart) || !capabilities.estateOwnerMessage)
            .accessibilityIdentifier("region_estate_restart_delay_picker")

            Button(role: .destructive) {
                if RegionEstatePolicy.requiresConfirmation(for: .scheduleRestart) {
                    pendingDestructiveAction = .scheduleRestart(delaySeconds: selectedRestartDelay)
                }
            } label: {
                Label(L10n.Shell.RegionEstate.scheduleRestart.key, systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!authority.canPerform(.scheduleRestart) || !capabilities.estateOwnerMessage)
            .accessibilityIdentifier("region_estate_schedule_restart_button")

            Button {
                _ = teleportStore.cancelRegionRestart(authority: authority)
            } label: {
                Label(L10n.Shell.RegionEstate.cancelRestart.key, systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!authority.canPerform(.cancelRestart) || !capabilities.estateOwnerMessage)
            .accessibilityIdentifier("region_estate_cancel_restart_button")
        } header: {
            Text(L10n.Shell.RegionEstate.sectionRestart.key)
                .accessibilityAddTraits(.isHeader)
        }

        Section {
            // Bevel per-field adoption
            // (mirror c1216): the estate
            // message well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded from the
            // same authority/capability
            // gate that disables the
            // field), host on the field
            // control inside the
            // min-height frame, caption
            // label outside the overlay,
            // per field not to the form.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // send action, draft
            // clearing and the disabled
            // gate untouched.
            AccessibleLabeledTextField(
                L10n.Shell.RegionEstate.estateMessagePlaceholder.localized(in: locale),
                text: $estateMessageDraft,
                accessibilityIdentifier: "region_estate_message_input",
                bevelEnabled: authority.canPerform(.sendEstateMessage)
                    && capabilities.estateOwnerMessage,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!authority.canPerform(.sendEstateMessage) || !capabilities.estateOwnerMessage)

            Button {
                let sender = lifecycleStore.activeShellSession?.displayName ?? ""
                let outcome = teleportStore.sendEstateMessage(
                    senderName: sender,
                    message: estateMessageDraft,
                    authority: authority
                )
                if outcome == .sent {
                    estateMessageDraft = ""
                }
            } label: {
                Label(L10n.Shell.RegionEstate.sendEstateMessage.key, systemImage: "megaphone.fill")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(
                !authority.canPerform(.sendEstateMessage)
                    || !capabilities.estateOwnerMessage
                    || estateMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .accessibilityIdentifier("region_estate_send_message_button")
        } header: {
            Text(L10n.Shell.RegionEstate.sectionEstateMessage.key)
                .accessibilityAddTraits(.isHeader)
        }

        Section {
            // Bevel per-field adoption
            // (session s2168): the kick
            // resident UUID well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded from the
            // same authority/capability
            // gate that disables the
            // field), host on the field
            // control inside the
            // min-height frame, caption
            // label outside the overlay,
            // per field not to the form.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // UUID parsing, destructive
            // confirmation, kick/kick-all
            // actions and the disabled
            // gate untouched.
            AccessibleLabeledTextField(
                L10n.Shell.RegionEstate.kickResidentPlaceholder.localized(in: locale),
                text: $kickResidentUuidDraft,
                accessibilityIdentifier: "region_estate_kick_uuid_input",
                bevelEnabled: authority.canPerform(.kickResident)
                    && capabilities.estateOwnerMessage,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .disabled(!authority.canPerform(.kickResident) || !capabilities.estateOwnerMessage)

            Button(role: .destructive) {
                let trimmed = kickResidentUuidDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if let uuid = UUID(uuidString: trimmed) {
                    pendingDestructiveAction = .kickResident(id: uuid, name: uuid.uuidString)
                }
            } label: {
                Label(L10n.Shell.RegionEstate.kickResidentAction.key, systemImage: "person.fill.xmark")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(
                !authority.canPerform(.kickResident)
                    || !capabilities.estateOwnerMessage
                    || UUID(uuidString: kickResidentUuidDraft.trimmingCharacters(in: .whitespacesAndNewlines)) == nil
            )
            .accessibilityIdentifier("region_estate_kick_resident_button")

            Button(role: .destructive) {
                pendingDestructiveAction = .kickAllResidents
            } label: {
                Label(L10n.Shell.RegionEstate.kickAllAction.key, systemImage: "person.3.sequence.fill")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!authority.canPerform(.kickAllResidents) || !capabilities.estateOwnerMessage)
            .accessibilityIdentifier("region_estate_kick_all_button")
        } header: {
            Text(L10n.Shell.RegionEstate.sectionModeration.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Tab 2: Access

    @ViewBuilder
    private var accessTabSections: some View {
        Section {
            Picker(L10n.Shell.RegionEstate.tabAccess.key, selection: $selectedAccessKind) {
                ForEach(EstateAccessListKind.allCases) { kind in
                    Text(accessListTitle(for: kind).key).tag(kind)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("region_estate_access_kind_picker")

            if selectedAccessKind == .estateManagers, !authority.canManageEstateManagers {
                Text(L10n.Shell.RegionEstate.accessManagersOwnerOnly.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_managers_owner_only")
            }

            let entries = teleportStore.estateAccessLists.entries(for: selectedAccessKind)
            if entries.isEmpty {
                Text(L10n.Shell.RegionEstate.accessEmpty.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_access_empty")
            } else {
                ForEach(entries) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.displayName)
                                .linkpointFont(.body)
                            Text(entry.id.uuidString)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if authority.canPerform(selectedAccessKind.requiredAction), capabilities.estateOwnerMessage {
                            Button(role: .destructive) {
                                removeAccessEntry(entry, from: selectedAccessKind)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(L10n.Shell.RegionEstate.accessRemoveA11y.key)
                        }
                    }
                }
            }

            if authority.canPerform(selectedAccessKind.requiredAction), capabilities.estateOwnerMessage {
                // Bevel per-field adoption
                // (mirror c1217): the estate
                // access-add UUID well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded from the
                // same authority/capability
                // gate that conditionally
                // renders the field), host on
                // the field control inside the
                // min-height frame, caption
                // label outside the overlay,
                // per field not to the form.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // UUID parsing, add action,
                // draft clearing and the
                // conditional gate untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.RegionEstate.accessAddPlaceholder.localized(in: locale),
                    text: $accessEntryUuidDraft,
                    accessibilityIdentifier: "region_estate_access_add_input",
                    bevelEnabled: authority.canPerform(selectedAccessKind.requiredAction)
                        && capabilities.estateOwnerMessage,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                Button {
                    addAccessEntryFromDraft()
                } label: {
                    Label(L10n.Shell.RegionEstate.accessAddButton.key, systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(
                    UUID(uuidString: accessEntryUuidDraft.trimmingCharacters(in: .whitespacesAndNewlines)) == nil
                )
                .accessibilityIdentifier("region_estate_access_add_button")

                if selectedAccessKind == .allowedGroups, !socialChatStore.groupMemberships.isEmpty {
                    ForEach(socialChatStore.groupMemberships, id: \.groupId) { group in
                        Button {
                            addAccessEntry(
                                EstateAccessEntry(id: group.groupId, displayName: group.name),
                                to: .allowedGroups
                            )
                        } label: {
                            Label(group.name, systemImage: "person.3")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }
                }
            }
        } header: {
            Text(accessListTitle(for: selectedAccessKind).key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Tab 3: Top Objects

    @ViewBuilder
    private var topObjectsTabSections: some View {
        Section {
            Picker(L10n.Shell.RegionEstate.tabTopObjects.key, selection: $topObjectsKind) {
                Text(L10n.Shell.RegionEstate.topScripts.key).tag(TopObjectsKind.topScripts)
                Text(L10n.Shell.RegionEstate.topColliders.key).tag(TopObjectsKind.topColliders)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("region_estate_top_objects_kind_picker")

            Picker(L10n.Shell.RegionEstate.topSortScore.key, selection: $topObjectsSort) {
                Text(L10n.Shell.RegionEstate.topSortScore.key).tag(TopObjectsSortOrder.scoreDescending)
                Text(L10n.Shell.RegionEstate.topSortName.key).tag(TopObjectsSortOrder.nameAscending)
                Text(L10n.Shell.RegionEstate.topSortOwner.key).tag(TopObjectsSortOrder.ownerAscending)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("region_estate_top_objects_sort_picker")

            // Bevel per-field adoption
            // (session s2169): the estate
            // top-objects filter well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded; the field
            // carries no disabled gate),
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
            // filter binding, sort picker
            // and request action untouched.
            AccessibleLabeledTextField(
                L10n.Shell.RegionEstate.topFilterPlaceholder.localized(in: locale),
                text: $topObjectsFilter,
                accessibilityIdentifier: "region_estate_top_objects_filter_input",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )

            Button {
                Task {
                    _ = await teleportStore.requestTopObjects(
                        kind: topObjectsKind,
                        filter: topObjectsFilter,
                        authority: authority
                    )
                }
            } label: {
                Label(L10n.Shell.Docked.refresh.key, systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(
                !authority.canPerform(.queryTopObjects)
                    || !capabilities.landStatTopObjects
                    || teleportStore.regionEstateLoading
            )
            .accessibilityIdentifier("region_estate_top_objects_refresh_button")
        }

        Section {
            if filteredTopObjects.isEmpty {
                Text(L10n.Shell.RegionEstate.topEmpty.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_top_objects_empty")
            } else {
                ForEach(filteredTopObjects) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.name)
                                .linkpointFont(.headline)
                            Spacer()
                            Text(RegionEstatePolicy.formattedScore(for: entry, kind: topObjectsKind))
                                .linkpointFont(.subheadline, weight: .semibold)
                        }
                        HStack {
                            Text(entry.ownerName)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(RegionEstatePolicy.formattedLocation(for: entry))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Button {
                                teleportStore.setTopObjectBeacon(entry)
                            } label: {
                                Text(L10n.Shell.RegionEstate.topBeacon.key)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                teleportStore.teleportToTopObject(entry)
                            } label: {
                                Text(L10n.Shell.RegionEstate.topTeleport.key)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)

                            if authority.canPerform(.returnTopObject), capabilities.estateOwnerMessage {
                                Button(role: .destructive) {
                                    pendingDestructiveAction = .returnSelectedObject(entry: entry)
                                } label: {
                                    Text(L10n.Shell.RegionEstate.topReturnSelected.key)
                                        .frame(minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                            }

                            if authority.canPerform(.returnTopObjectsByOwner), capabilities.estateOwnerMessage {
                                Button(role: .destructive) {
                                    let ownerIds = filteredTopObjects
                                        .filter { $0.ownerName.caseInsensitiveCompare(entry.ownerName) == .orderedSame }
                                        .map(\.taskId)
                                    pendingDestructiveAction = .returnAllByOwner(
                                        ownerName: entry.ownerName,
                                        ownerId: entry.ownerId,
                                        taskIds: ownerIds
                                    )
                                } label: {
                                    Text(L10n.Shell.RegionEstate.topReturnOwner.key)
                                        .frame(minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Tab 4: Estate & Covenant

    @ViewBuilder
    private var estateCovenantTabSections: some View {
        Section {
            if !estateDisplayName.isEmpty {
                LabeledContent(L10n.Shell.RegionEstate.covenantTitle.key, value: estateDisplayName)
            }
            if let covenantId = teleportStore.currentCovenant?.covenantId ?? teleportStore.currentParcel?.covenantId {
                Text(covenantId.uuidString)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            let covenantText = teleportStore.currentCovenant?.covenantText
                ?? teleportStore.currentParcel?.covenantText
                ?? ""
            if covenantText.isEmpty {
                Text(L10n.Shell.RegionEstate.covenantEmpty.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("region_estate_covenant_empty")
            } else {
                Text(covenantText)
                    .linkpointFont(.body)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("region_estate_covenant_body")
            }

            Button {
                refreshCovenant()
            } label: {
                Label(L10n.Shell.RegionEstate.covenantRefresh.key, systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(refreshingCovenant || !capabilities.fetchEstateCovenant)
            .accessibilityIdentifier("region_estate_covenant_refresh_button")
        } header: {
            Text(L10n.Shell.RegionEstate.covenantTitle.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Helpers

    private func handleDebugFlagChange(action: RegionEstateAction, enabling: Bool) {
        if RegionEstatePolicy.requiresConfirmation(for: action, enabling: enabling) {
            if action == .toggleDisableScripts {
                pendingDestructiveAction = .disableScripts
            } else if action == .toggleDisablePhysics {
                pendingDestructiveAction = .disablePhysics
            }
            return
        }
        var updated = currentDebugFlags
        switch action {
        case .toggleDisableScripts: updated.disableScripts = enabling
        case .toggleDisableCollisions: updated.disableCollisions = enabling
        case .toggleDisablePhysics: updated.disablePhysics = enabling
        default: break
        }
        _ = teleportStore.setRegionDebugFlags(updated, authority: authority, requiredAction: action)
    }

    private func executeConfirmedAction(_ action: RegionEstateDestructiveAction) {
        switch action {
        case .disableScripts:
            var updated = currentDebugFlags
            updated.disableScripts = true
            _ = teleportStore.setRegionDebugFlags(
                updated,
                authority: authority,
                requiredAction: .toggleDisableScripts
            )
        case .disablePhysics:
            var updated = currentDebugFlags
            updated.disablePhysics = true
            _ = teleportStore.setRegionDebugFlags(
                updated,
                authority: authority,
                requiredAction: .toggleDisablePhysics
            )
        case .scheduleRestart(let delaySeconds):
            _ = teleportStore.scheduleRegionRestart(
                delaySeconds: delaySeconds,
                authority: authority
            )
        case .kickResident(let id, _):
            let outcome = teleportStore.kickResidentFromEstate(residentId: id, authority: authority)
            if outcome == .sent {
                kickResidentUuidDraft = ""
            }
        case .kickAllResidents:
            _ = teleportStore.kickAllResidentsFromEstate(authority: authority)
        case .returnSelectedObject(let entry):
            _ = teleportStore.returnTopObject(entry, authority: authority)
        case .returnAllByOwner(let ownerName, let ownerId, let taskIds):
            _ = teleportStore.returnTopObjectsByOwner(
                ownerName: ownerName,
                ownerId: ownerId,
                taskIds: taskIds,
                authority: authority
            )
        }
    }

    private func addAccessEntryFromDraft() {
        let trimmed = accessEntryUuidDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmed) else { return }
        addAccessEntry(EstateAccessEntry(id: uuid, displayName: uuid.uuidString), to: selectedAccessKind)
        accessEntryUuidDraft = ""
    }

    private func addAccessEntry(_ entry: EstateAccessEntry, to kind: EstateAccessListKind) {
        let agentId = lifecycleStore.selfId ?? UUID()
        _ = teleportStore.updateEstateAccessEntry(
            agentId: agentId,
            entry: entry,
            kind: kind,
            add: true,
            authority: authority
        )
    }

    private func removeAccessEntry(_ entry: EstateAccessEntry, from kind: EstateAccessListKind) {
        let agentId = lifecycleStore.selfId ?? UUID()
        _ = teleportStore.updateEstateAccessEntry(
            agentId: agentId,
            entry: entry,
            kind: kind,
            add: false,
            authority: authority
        )
    }

    private func refreshCovenant() {
        let localId = teleportStore.currentParcel?.localId ?? 0
        refreshingCovenant = true
        Task {
            _ = await teleportStore.requestEstateCovenant(parcelLocalId: localId)
            refreshingCovenant = false
        }
    }

    private func tabTitle(for tab: RegionEstateTab) -> L10nKey {
        switch tab {
        case .regionDebug: return L10n.Shell.RegionEstate.tabRegionDebug
        case .access: return L10n.Shell.RegionEstate.tabAccess
        case .topObjects: return L10n.Shell.RegionEstate.tabTopObjects
        case .estateCovenant: return L10n.Shell.RegionEstate.tabEstateCovenant
        }
    }

    private func roleLabel(for role: RegionEstateRole) -> L10nKey {
        switch role {
        case .godlike: return L10n.Shell.RegionEstate.roleGodlike
        case .estateOwner: return L10n.Shell.RegionEstate.roleOwner
        case .estateManager: return L10n.Shell.RegionEstate.roleManager
        case .resident: return L10n.Shell.RegionEstate.roleResident
        }
    }

    private func roleIcon(for role: RegionEstateRole) -> String {
        switch role {
        case .godlike: return "shield.lefthalf.filled"
        case .estateOwner: return "crown.fill"
        case .estateManager: return "person.badge.key.fill"
        case .resident: return "eye.fill"
        }
    }

    private func accessListTitle(for kind: EstateAccessListKind) -> L10nKey {
        switch kind {
        case .estateManagers: return L10n.Shell.RegionEstate.accessManagers
        case .allowedResidents: return L10n.Shell.RegionEstate.accessAllowedResidents
        case .allowedGroups: return L10n.Shell.RegionEstate.accessAllowedGroups
        case .bannedResidents: return L10n.Shell.RegionEstate.accessBannedResidents
        }
    }

    private func confirmationMessage(for action: RegionEstateDestructiveAction) -> L10nKey {
        switch action {
        case .disableScripts: return L10n.Shell.RegionEstate.confirmDisableScripts
        case .disablePhysics: return L10n.Shell.RegionEstate.confirmDisablePhysics
        case .scheduleRestart: return L10n.Shell.RegionEstate.confirmRestart
        case .kickResident: return L10n.Shell.RegionEstate.confirmKickResident
        case .kickAllResidents: return L10n.Shell.RegionEstate.confirmKickAll
        case .returnSelectedObject: return L10n.Shell.RegionEstate.confirmReturnSelected
        case .returnAllByOwner: return L10n.Shell.RegionEstate.confirmReturnOwner
        }
    }
}
