// ParcelInfoView.swift — Live parcel details and administration view
// (`MoreScreen.parcel` and docked `parcel` panel) enforcing per-action
// `ParcelAdminGatingPolicy` permissions and `linkpoint_base` runtime
// capability checks.

import SwiftUI

struct ParcelInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var draftName = ""
    @State private var draftDescription = ""
    @State private var draftMusicUrl = ""
    @State private var draftMediaUrl = ""
    @State private var draftFlags = 0
    @State private var loadedParcelLocalId: Int?
    @State private var saving = false
    @State private var statusMessage: String?
    @State private var showingAccessSheet = false
    @State private var pendingReturnKind: ParcelReturnKind?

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

    private var authority: ParcelAdminAuthority {
        ParcelAdminGatingPolicy.authority(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: teleportStore.estateOwnerId,
            isGodlike: teleportStore.isGodlike
        )
    }

    private func canPerform(_ action: ParcelAdminAction) -> Bool {
        ParcelAdminGatingPolicy.canPerform(
            action,
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: adminGroups,
            estateOwnerId: teleportStore.estateOwnerId,
            isGodlike: teleportStore.isGodlike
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
                                .accessibilityIdentifier("parcel_name_input")
                            TextField("Description", text: $draftDescription, axis: .vertical)
                                .lineLimit(2 ... 5)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("parcel_description_input")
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

                    if canEditMedia || parcel.musicUrl != nil || parcel.mediaUrl != nil {
                        Section {
                            if canEditMedia {
                                TextField("Audio Stream URL", text: $draftMusicUrl)
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("parcel_music_url_input")
                                TextField("Parcel Media URL", text: $draftMediaUrl)
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("parcel_media_url_input")
                            } else {
                                if let musicUrl = parcel.musicUrl {
                                    infoRow("Audio Stream", value: musicUrl)
                                }
                                if let mediaUrl = parcel.mediaUrl {
                                    infoRow("Parcel Media", value: mediaUrl)
                                }
                            }
                        } header: {
                            Text("Media & Audio")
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
                            Text("Parcel Flags")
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
                    Text("Administration")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(capabilities.supportsSlice2AnyParcelMutation
                        ? "Each administrative action is gated by your parcel ownership and group power bits."
                        : "Parcel editing, access-list updates, and object returns are disabled until parcel mutation and group-power APIs are supported in the shared viewer core.")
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
            .navigationTitle(MoreScreen.parcel.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .onAppear {
                syncDraftFromParcel(force: true)
            }
            .onChange(of: parcel?.localId) { _, _ in
                syncDraftFromParcel(force: true)
            }
            .sheet(isPresented: $showingAccessSheet) {
                ParcelAccessListSheetView(
                    canManageAllowed: capabilities.updateParcelAccessList && canPerform(.manageAllowed),
                    canManageBanned: capabilities.updateParcelAccessList && canPerform(.manageBanned),
                    adminGroups: adminGroups
                )
            }
            .alert(
                returnConfirmSpec(for: pendingReturnKind)?.title ?? "Return Parcel Objects?",
                isPresented: Binding(
                    get: { pendingReturnKind != nil },
                    set: { if !$0 { pendingReturnKind = nil } }
                ),
                presenting: pendingReturnKind
            ) { kind in
                Button(returnConfirmSpec(for: kind)?.confirmLabel ?? "Return", role: .destructive) {
                    executeReturn(kind: kind)
                    pendingReturnKind = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingReturnKind = nil
                }
            } message: { kind in
                Text(returnConfirmSpec(for: kind)?.message ?? "Return objects from this parcel?")
            }
        }
        .accessibilityIdentifier("parcel_info_view")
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

    private func syncDraftFromParcel(force: Bool) {
        guard let parcel else { return }
        if !force && loadedParcelLocalId == parcel.localId { return }
        loadedParcelLocalId = parcel.localId
        draftName = parcel.name
        draftDescription = parcel.descriptionText
        draftMusicUrl = parcel.musicUrl ?? ""
        draftMediaUrl = parcel.mediaUrl ?? ""
        draftFlags = parcel.flags ?? 0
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
            statusMessage = ParcelSaveSyncWait.message(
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
                : ParcelAdminGatingPolicy.notAuthorizedMessage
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
                    Picker("Access List", selection: $selectedTab) {
                        ForEach(AccessTab.allCases, id: \.self) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                }

                if canEditCurrentTab {
                    Section {
                        TextField("Resident UUID", text: $newResidentUuid)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .frame(minHeight: 44)
                        TextField("Display Name (optional)", text: $newResidentName)
                            .frame(minHeight: 44)
                        Button("Add to \(selectedTab.rawValue) List") {
                            addEntry()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(UUID(uuidString: newResidentUuid.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                    } header: {
                        Text("Add Entry")
                            .accessibilityAddTraits(.isHeader)
                    }
                }

                Section {
                    if activeEntries.isEmpty {
                        Text("No entries in \(selectedTab.rawValue.lowercased()) list.")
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
                                    Button("Remove", role: .destructive) {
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
            .navigationTitle("Access & Ban Lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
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
                statusMessage = ParcelAdminGatingPolicy.notAuthorizedMessage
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
                : ParcelAdminGatingPolicy.notAuthorizedMessage
        }
    }
}
