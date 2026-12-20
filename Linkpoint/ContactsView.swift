// ContactsView.swift — Unified resident contacts view (`MoreScreen.contacts`)
// displaying synced grid friends with live online status alongside per-account
// on-device entries from `SocialChatStore.localContactsStore`
// (`LocalContactsStore`), with quick Profile, IM, and local note/SLurl actions.

import SwiftUI

struct ContactsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.openURL) private var openURL
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore

    @State private var searchQuery = ""
    @State private var selectedSetId: UUID?
    @State private var showingAddSheet = false
    @State private var showingCreateSetSheet = false
    @State private var editingSet: ContactSet?
    @State private var editingContact: LocalContact?
    @State private var prefilledDraft: ContactEditorDraft?
    @State private var setPickerTarget: ContactSetResidentTarget?
    @State private var aliasTarget: ContactSetResidentTarget?
    @State private var pendingBatchTeleport: ContactSetBatchTeleportPlan?
    @State private var batchTeleportFeedback: String?

    private var activeContactSet: ContactSet? {
        guard let selectedSetId else { return nil }
        return contactSetsStore.set(id: selectedSetId)
    }

    private var store: LocalContactsStore {
        socialChatStore.localContactsStore
    }

    private var allEntries: [ContactDirectoryEntry] {
        ContactsDirectoryMerger.merge(
            friends: socialChatStore.friendsList,
            localContacts: store.contacts,
            query: ""
        )
    }

    private var filteredEntries: [ContactDirectoryEntry] {
        ContactSetsPolicy.filterContacts(
            allEntries,
            query: searchQuery,
            set: activeContactSet,
            aliases: contactSetsStore.aliases
        )
    }

    private var filteredFriends: [ContactDirectoryEntry] {
        filteredEntries.filter(\.isFriend)
    }

    private var filteredLocalOnly: [ContactDirectoryEntry] {
        filteredEntries.filter { !$0.isFriend }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !allEntries.isEmpty || !contactSetsStore.sets.isEmpty {
                ContactSetFilterBar(
                    sets: contactSetsStore.sets,
                    selectedSetId: $selectedSetId,
                    onCreateSet: { showingCreateSetSheet = true }
                )

                if let activeSet = activeContactSet {
                    let plan = ContactSetsPolicy.batchTeleportPlan(
                        forSet: activeSet,
                        friends: socialChatStore.friendsList,
                        excluding: lifecycleStore.selfId
                    )
                    ContactSetActiveHeaderBar(
                        set: activeSet,
                        onlineFriendCount: plan.count,
                        isConnected: socialChatStore.isSessionConnected,
                        onOfferTeleport: {
                            guard plan.count > 0 else { return }
                            pendingBatchTeleport = plan
                        },
                        onEditSet: { editingSet = activeSet }
                    )
                }

                if let feedback = batchTeleportFeedback, !feedback.isEmpty {
                    HStack(spacing: 8) {
                        Text(verbatim: feedback)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button(L10n.Common.dismiss.key) {
                            batchTeleportFeedback = nil
                        }
                        .linkpointFont(.footnote)
                        .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }

                Divider()
            }

            Group {
                if allEntries.isEmpty {
                    emptyStateView
                } else if filteredEntries.isEmpty {
                    if activeContactSet != nil && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(spacing: 12) {
                            Spacer()
                            Text(verbatim: "No contacts in this set yet.")
                                .linkpointFont(.body)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .linkpointScreenSurface()
                    } else {
                        ContentUnavailableView.search(text: searchQuery)
                    }
                } else {
                    List {
                        if !filteredFriends.isEmpty {
                            Section(
                                L10n.Shell.Contacts.gridFriendsSection.formatted(
                                    in: locale,
                                    values: ["count": "\(filteredFriends.count)"]
                                )
                            ) {
                                ForEach(filteredFriends) { entry in
                                    contactRow(entry)
                                }
                            }
                        }

                        if !filteredLocalOnly.isEmpty {
                            Section(
                                L10n.Shell.Contacts.onDeviceContactsSection.formatted(
                                    in: locale,
                                    values: ["count": "\(filteredLocalOnly.count)"]
                                )
                            ) {
                                ForEach(filteredLocalOnly) { entry in
                                    contactRow(entry)
                                }
                                .onDelete { offsets in
                                    let ids = offsets.compactMap { filteredLocalOnly[$0].localContact?.id }
                                    store.delete(ids: ids)
                                }
                            }
                        }
                    }
                    .linkpointFormSurface()
                }
            }
        }
        .linkpointFont(.body)
        .navigationTitle(MoreScreen.contacts.label)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: L10n.Shell.Contacts.searchPrompt.key)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showingAddSheet = true
                } label: {
                    Label(L10n.Shell.Contacts.addContact.key, systemImage: "plus")
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("contacts_add_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            ContactEditorSheet(contact: nil) { name, uuid, notes, slurl in
                store.add(name: name, residentUUID: uuid, notes: notes, slurl: slurl)
            }
        }
        .sheet(item: $editingContact) { contact in
            ContactEditorSheet(contact: contact) { name, uuid, notes, slurl in
                var updated = contact
                updated.name = name
                updated.residentUUID = uuid
                updated.notes = notes
                updated.slurl = slurl
                store.update(updated)
            }
        }
        .sheet(item: $prefilledDraft) { draft in
            ContactEditorSheet(
                contact: nil,
                initialName: draft.name,
                initialResidentUUID: draft.residentUUID
            ) { name, uuid, notes, slurl in
                store.add(name: name, residentUUID: uuid, notes: notes, slurl: slurl)
            }
        }
        .sheet(isPresented: $showingCreateSetSheet) {
            ContactSetEditorSheet(existingSet: nil) { name, hex in
                if let created = contactSetsStore.createSet(name: name, colorHex: hex) {
                    selectedSetId = created.id
                }
            }
        }
        .sheet(item: $editingSet) { set in
            ContactSetEditorSheet(
                existingSet: set,
                onSave: { name, hex in
                    contactSetsStore.renameSet(id: set.id, name: name)
                    contactSetsStore.recolorSet(id: set.id, colorHex: hex)
                },
                onDelete: {
                    contactSetsStore.deleteSet(id: set.id)
                    if selectedSetId == set.id {
                        selectedSetId = nil
                    }
                }
            )
        }
        .sheet(item: $setPickerTarget) { target in
            ResidentContactSetPickerSheet(
                residentId: target.id,
                residentName: target.name
            )
        }
        .sheet(item: $aliasTarget) { target in
            ResidentAliasEditorSheet(
                residentId: target.id,
                residentName: target.name
            )
        }
        .confirmationDialog(
            L10n.Shell.Contacts.offerTeleportOnlineTitle.key,
            isPresented: Binding(
                get: { pendingBatchTeleport != nil },
                set: { isPresented in
                    if !isPresented { pendingBatchTeleport = nil }
                }
            ),
            titleVisibility: .visible
        ) {
            if let plan = pendingBatchTeleport {
                Button(
                    L10n.Shell.Contacts.sendTeleportOffersCount.formatted(
                        in: locale,
                        values: ["count": "\(plan.count)"]
                    )
                ) {
                    dispatchBatchTeleport(plan)
                    pendingBatchTeleport = nil
                }
                .accessibilityIdentifier("contacts_confirm_batch_teleport")
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingBatchTeleport = nil
                }
            }
        } message: {
            if let plan = pendingBatchTeleport {
                if plan.requiresLargeSetWarning {
                    Text(verbatim: "This set has \(plan.count) online friends (more than \(ContactSetBatchTeleportPlan.spamWarningThreshold)). Sending many teleport offers at once may be perceived as spam. Continue?")
                } else {
                    Text(verbatim: "Send a teleport offer to \(plan.count) online friend\(plan.count == 1 ? "" : "s") in \"\(plan.setName)\"?")
                }
            }
        }
        .linkpointPoliteStatus(batchTeleportFeedback)
        .linkpointSheetChrome(
            verbatimTitle: MoreScreen.contacts.label,
            showsDismissButton: false
        )
        .accessibilityIdentifier("contacts_view")
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: MoreScreen.contacts.sfSymbol)
                .linkpointFont(44)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.Contacts.noSavedContacts.key)
                .linkpointFont(.title3)
                .fontWeight(.semibold)
            Text(L10n.Shell.Contacts.emptySubtitle.key)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                showingAddSheet = true
            } label: {
                Label(L10n.Shell.Contacts.addContact.key, systemImage: "person.badge.plus")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("contacts_empty_add_button")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .linkpointScreenSurface()
    }

    private func contactRow(_ entry: ContactDirectoryEntry) -> some View {
        let rowSpec = NarrowRowMigrationPolicy.spec(for: .moreContact)
        let gridName = NarrowRowMigrationPolicy.displayName(entry.displayName)
        let resolvedName = entry.residentId.map {
            contactSetsStore.displayName(for: $0, gridName: gridName)
        } ?? gridName
        let subtitleGridName = entry.residentId.flatMap {
            contactSetsStore.secondaryGridName(for: $0, gridName: gridName)
        }
        let memberSets = entry.residentId.map { contactSetsStore.sets(for: $0) } ?? []
        let rowMinHeight = CGFloat(
            SafeListRowPolicy.layoutHeight(
                tallestSlotHeight: 44,
                verticalPadding: SafeListRowPolicy.defaultVerticalPadding,
                minHeight: SafeListRowPolicy.defaultMinHeight
            )
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: CGFloat(SafeListRowPolicy.defaultItemSpacing)) {
                if entry.isFriend {
                    if differentiateWithoutColor {
                        Image(systemName: entry.isOnline ? "checkmark.circle.fill" : "circle")
                            .linkpointFont(.caption)
                            .foregroundStyle(
                                theme.statusChromeColor(
                                    entry.isOnline ? .positive : .neutral,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: highContrast
                                )
                            )
                            .padding(.top, 4)
                            .accessibilityHidden(true)
                    } else {
                        Circle()
                            .fill(
                                theme.statusChromeColor(
                                    entry.isOnline ? .positive : .neutral,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: highContrast
                                )
                            )
                            .frame(width: 10, height: 10)
                            .padding(.top, 6)
                            .accessibilityHidden(true)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(resolvedName)
                            .linkpointFont(.body)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                            .lineLimit(rowSpec.headlineLineLimit)
                            .truncationMode(.tail)
                        if entry.isFriend {
                            Text(
                                entry.isOnline
                                    ? L10n.Shell.Contacts.onlineStatus.key
                                    : L10n.Shell.Contacts.offlineStatus.key
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(
                                theme.statusColor(
                                    entry.isOnline ? .positive : .neutral,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: highContrast
                                )
                            )
                        }
                    }

                    if let subtitleGridName {
                        Text(verbatim: subtitleGridName)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    ContactSetBadgesRow(sets: memberSets)

                    if let residentId = entry.residentId {
                        Text(residentId.uuidString.lowercased())
                            .linkpointFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let rawUUID = entry.localContact?.residentUUID, !rawUUID.isEmpty {
                        Text(rawUUID)
                            .linkpointFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !entry.notes.isEmpty {
                        let supporting = NarrowRowMigrationPolicy.contactSupporting(
                            note: entry.notes,
                            linkLabels: []
                        )
                        Text(supporting)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(rowSpec.supportingLineLimit)
                            .truncationMode(.tail)
                    }
                }

                Spacer()

                Button {
                    if let local = entry.localContact {
                        editingContact = local
                    } else {
                        prefilledDraft = ContactEditorDraft(
                            name: entry.displayName,
                            residentUUID: entry.residentId?.uuidString.lowercased() ?? ""
                        )
                    }
                } label: {
                    Image(systemName: entry.localContact != nil ? "pencil" : "note.text.badge.plus")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    entry.localContact != nil
                        ? L10n.Shell.Contacts.editLocalContactNameA11y.formatted(
                            in: locale,
                            values: ["name": entry.displayName]
                        )
                        : L10n.Shell.Contacts.addLocalNoteForNameA11y.formatted(
                            in: locale,
                            values: ["name": entry.displayName]
                        )
                )
                .accessibilityIdentifier("contact_edit_\(entry.id)")
            }
            .frame(minHeight: rowMinHeight, alignment: .leading)

            if let residentId = entry.residentId {
                HStack(spacing: 8) {
                    Button {
                        socialChatStore.openProfile(id: residentId, name: entry.displayName)
                        dismiss()
                    } label: {
                        Label(L10n.Screen.profile.key, systemImage: "person.crop.circle")
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(
                        L10n.Shell.Contacts.openProfileForNameA11y.formatted(
                            in: locale,
                            values: ["name": entry.displayName]
                        )
                    )
                    .accessibilityIdentifier("contact_profile_\(entry.id)")

                    Button {
                        socialChatStore.openIm(partnerId: residentId, partnerName: entry.displayName)
                        dismiss()
                    } label: {
                        Label(L10n.Shell.Contacts.messageAction.key, systemImage: "bubble.left.and.bubble.right")
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(
                        L10n.Shell.Contacts.messageNameA11y.formatted(
                            in: locale,
                            values: ["name": entry.displayName]
                        )
                    )
                    .accessibilityIdentifier("contact_message_\(entry.id)")
                }

                HStack(spacing: 8) {
                    Button {
                        setPickerTarget = ContactSetResidentTarget(id: residentId, name: gridName)
                    } label: {
                        Label(L10n.Shell.Contacts.setsLabel.key, systemImage: "tag.fill")
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("contact_sets_\(entry.id)")

                    Button {
                        aliasTarget = ContactSetResidentTarget(id: residentId, name: gridName)
                    } label: {
                        Label(
                            contactSetsStore.alias(for: residentId) == nil ? "Alias" : "Edit Alias",
                            systemImage: "person.text.rectangle"
                        )
                        .linkpointFont(.caption)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("contact_alias_\(entry.id)")
                }
            }

            if let url = entry.validSlurlURL {
                Button {
                    openURL(url)
                } label: {
                    Label(entry.slurl, systemImage: "link")
                        .linkpointFont(.caption)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(L10n.Shell.Contacts.openSlurlForNameA11y.formatted(in: locale, values: ["name": entry.displayName]))
                .accessibilityIdentifier("contact_slurl_\(entry.id)")
            } else if !entry.slurl.isEmpty {
                Text(entry.slurl)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("contact_row_\(entry.id)")
    }

    private func dispatchBatchTeleport(_ plan: ContactSetBatchTeleportPlan) {
        var sent = 0
        for member in plan.recipients {
            let result = socialChatStore.offerTeleport(toId: member.id, name: member.name)
            if case .succeeded = result {
                sent += 1
            }
        }
        batchTeleportFeedback = "Sent \(sent) of \(plan.count) teleport offer\(plan.count == 1 ? "" : "s") for \"\(plan.setName)\"."
    }
}

private struct ContactEditorDraft: Identifiable {
    let id = UUID()
    let name: String
    let residentUUID: String
}

private struct ContactEditorSheet: View {
    let contact: LocalContact?
    let onSave: (_ name: String, _ residentUUID: String, _ notes: String, _ slurl: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var residentUUID: String
    @State private var notes: String
    @State private var slurl: String

    init(
        contact: LocalContact?,
        initialName: String = "",
        initialResidentUUID: String = "",
        onSave: @escaping (_ name: String, _ residentUUID: String, _ notes: String, _ slurl: String) -> Void
    ) {
        self.contact = contact
        self.onSave = onSave
        _name = State(initialValue: contact?.name ?? initialName)
        _residentUUID = State(initialValue: contact?.residentUUID ?? initialResidentUUID)
        _notes = State(initialValue: contact?.notes ?? "")
        _slurl = State(initialValue: contact?.slurl ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section {
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.residentName.key,
                    text: $name,
                    accessibilityIdentifier: "contact_editor_name_field"
                )

                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.residentUuidOptional.key,
                    text: $residentUUID,
                    accessibilityIdentifier: "contact_editor_uuid_field"
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            } header: {
                Text(L10n.Shell.Contacts.residentSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.slurlLinkOptional.key,
                    text: $slurl,
                    accessibilityIdentifier: "contact_editor_slurl_field"
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.notesOptional.key,
                    text: $notes,
                    axis: .vertical,
                    accessibilityIdentifier: "contact_editor_notes_field"
                )
                .lineLimit(3 ... 8)
            } header: {
                Text(L10n.Shell.Contacts.detailsSection.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Contacts.localStorageFooter.key)
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    onSave(name, residentUUID, notes, slurl)
                    dismiss()
                }
                .disabled(!canSave)
                .frame(minHeight: 44)
                .accessibilityIdentifier("contact_editor_save_button")
            }
        }
        .linkpointSheetChrome(
            title: contact == nil ? L10n.Shell.Contacts.newContact : L10n.Shell.Contacts.editContact,
            showsDismissButton: false
        )
        .accessibilityIdentifier("contact_editor_sheet")
    }
}
