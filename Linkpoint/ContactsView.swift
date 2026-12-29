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
    @Environment(ContactSetsStore.self) private var contactSetsStore

    @State private var searchQuery = ""
    @State private var selectedSetId: UUID?
    @State private var showingAddSheet = false
    @State private var editingContact: LocalContact?
    @State private var prefilledDraft: ContactEditorDraft?
    @State private var setPickerTarget: ContactSetResidentTarget?
    @State private var aliasTarget: ContactSetResidentTarget?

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
                ContactSetHeaderSection(
                    selectedSetId: $selectedSetId,
                    confirmBatchTeleportAccessibilityId: "contacts_confirm_batch_teleport"
                )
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
                .linkpointHeading(.h2)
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
                    } else if let rawUUID = entry.localContact?.residentUUID, !rawUUID.isEmpty,
                        !LocalContact.isNilResidentUUIDString(rawUUID) {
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
                .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.contactIdentifier(
                        prefix: "contact_edit",
                        entryId: entry.id) ?? "")

                if ContactsDeleteLabels.showsDeleteButton(
                    isFriend: entry.isFriend,
                    hasLocalContact: entry.localContact != nil
                ), let local = entry.localContact {
                    Button {
                        store.delete(ids: [local.id])
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.linkpointFocusable)
                    .accessibilityLabel(
                        ContactsDeleteLabels
                            .localized(in: locale)
                            .label(name: entry.displayName)
                    )
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.contactIdentifier(
                            prefix: "contact_delete",
                            entryId: entry.id) ?? "")
                }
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
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.contactIdentifier(
                            prefix: "contact_profile",
                            entryId: entry.id) ?? "")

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
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.contactIdentifier(
                            prefix: "contact_message",
                            entryId: entry.id) ?? "")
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
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.contactIdentifier(
                            prefix: "contact_sets",
                            entryId: entry.id) ?? "")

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
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.contactIdentifier(
                            prefix: "contact_alias",
                            entryId: entry.id) ?? "")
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
                .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.contactIdentifier(
                        prefix: "contact_slurl",
                        entryId: entry.id) ?? "")
            } else if !entry.slurl.isEmpty {
                Text(entry.slurl)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.contactIdentifier(
                prefix: "contact_row",
                entryId: entry.id) ?? "")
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
    @Environment(\.linkpointTheme) private var theme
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
                // Bevel per-field adoption
                // (session 2184): the contact
                // editor resident-name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not to
                // the section. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, name binding,
                // accessibilityIdentifier
                // and the UUID/SLURL/notes
                // siblings untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.residentName.key,
                    text: $name,
                    accessibilityIdentifier: "contact_editor_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )

                // Bevel per-field adoption
                // (session 2185): the contact
                // editor resident-UUID well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not to
                // the section. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, UUID binding,
                // accessibilityIdentifier,
                // autocapitalization and
                // autocorrection modifiers
                // and the SLURL/notes
                // siblings untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.residentUuidOptional.key,
                    text: $residentUUID,
                    accessibilityIdentifier: "contact_editor_uuid_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            } header: {
                Text(L10n.Shell.Contacts.residentSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                // Bevel per-field adoption
                // (mirror cycle 1227): the
                // contact editor SLURL well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not to
                // the section. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, SLURL binding,
                // accessibilityIdentifier,
                // autocapitalization,
                // autocorrection and
                // URL-keyboard modifiers
                // and the notes sibling
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.slurlLinkOptional.key,
                    text: $slurl,
                    accessibilityIdentifier: "contact_editor_slurl_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

                // Bevel per-field adoption
                // (session 2186): the contact
                // editor notes well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not to
                // the section. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, notes binding,
                // vertical axis,
                // accessibilityIdentifier
                // and line-limit modifier
                // untouched; contact editor
                // labeled fields complete.
                AccessibleLabeledTextField(
                    L10n.Shell.Contacts.notesOptional.key,
                    text: $notes,
                    axis: .vertical,
                    accessibilityIdentifier: "contact_editor_notes_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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

// MARK: - ContactsDeleteLabels (session 1723)

/// Android e32c4bef: the contact-row delete icon's
/// content description is the name-specific localized
/// social_contacts_delete_cd (x11) instead of hardcoded
/// English "Delete", matching its send-IM/open-profile
/// siblings. iOS local-only contacts were swipe-delete
/// only (onDelete), with no visible delete affordance
/// for VoiceOver/keyboard users to discover; the row
/// now also carries a trash button for exactly the
/// rows swipe-delete covers (local-only, never grid
/// friends whose local entry is just a note), labelled
/// through this seam in the in-app locale. Blank,
/// raw-key, placeholder-less, or control-character
/// catalog values degrade to English.
struct ContactsDeleteLabels: Equatable {
    var deleteTemplate = "Delete contact {name}"

    static let english = ContactsDeleteLabels()

    static func localized(
        in locale: Locale
    ) -> ContactsDeleteLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ContactsDeleteLabels {
        ContactsDeleteLabels(
            deleteTemplate: template(
                localized(
                    L10n.Shell.Contacts.deleteContactNameA11y
                )
            ) ?? english.deleteTemplate
        )
    }

    func label(name: String) -> String {
        deleteTemplate.replacingOccurrences(
            of: "{name}", with: name
        )
    }

    /// Exactly the onDelete scope: local-only rows.
    static func showsDeleteButton(
        isFriend: Bool, hasLocalContact: Bool
    ) -> Bool {
        !isFriend && hasLocalContact
    }

    private static func template(
        _ value: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != L10n.Shell.Contacts
                  .deleteContactNameA11y.rawValue,
              trimmed != "social_contacts_delete_cd",
              trimmed.components(
                  separatedBy: "{name}"
              ).count == 2,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}
