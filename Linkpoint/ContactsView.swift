// ContactsView.swift — Local on-device resident contacts view
// (`MoreScreen.contacts`) with searchable resident names, optional UUIDs,
// notes, and SLurl links.

import SwiftUI

struct ContactsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL

    @State private var store = LocalContactsStore()
    @State private var searchQuery = ""
    @State private var showingAddSheet = false
    @State private var editingContact: LocalContact?

    private var filteredContacts: [LocalContact] {
        store.filtered(query: searchQuery)
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.contacts.isEmpty {
                    emptyStateView
                } else if filteredContacts.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                } else {
                    List {
                        ForEach(filteredContacts) { contact in
                            contactRow(contact)
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { filteredContacts[$0].id }
                            store.delete(ids: ids)
                        }
                    }
                    .linkpointFormSurface()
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
        }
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

    private func contactRow(_ contact: LocalContact) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                editingContact = contact
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(contact.name)
                            .linkpointFont(.body)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        if !contact.residentUUID.isEmpty {
                            Text(contact.residentUUID)
                                .linkpointFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !contact.notes.isEmpty {
                            Text(contact.notes)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    Spacer()
                    Image(systemName: "pencil")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Shell.Contacts.editNameA11y.formatted(in: locale, values: ["name": contact.name]))
            .accessibilityIdentifier("contact_row_\(contact.id.uuidString)")

            if let url = contact.validSlurlURL {
                Button {
                    openURL(url)
                } label: {
                    Label(contact.slurl, systemImage: "link")
                        .linkpointFont(.caption)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(L10n.Shell.Contacts.openSlurlForNameA11y.formatted(in: locale, values: ["name": contact.name]))
                .accessibilityIdentifier("contact_slurl_\(contact.id.uuidString)")
            } else if !contact.slurl.isEmpty {
                Text(contact.slurl)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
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
        onSave: @escaping (_ name: String, _ residentUUID: String, _ notes: String, _ slurl: String) -> Void
    ) {
        self.contact = contact
        self.onSave = onSave
        _name = State(initialValue: contact?.name ?? "")
        _residentUUID = State(initialValue: contact?.residentUUID ?? "")
        _notes = State(initialValue: contact?.notes ?? "")
        _slurl = State(initialValue: contact?.slurl ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.Shell.Contacts.residentName.key, text: $name)
                        .frame(minHeight: 44)
                        .accessibilityLabel(L10n.Shell.Contacts.residentName.key)
                        .accessibilityIdentifier("contact_editor_name_field")

                    TextField(L10n.Shell.Contacts.residentUuidOptional.key, text: $residentUUID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 44)
                        .accessibilityLabel(L10n.Shell.Contacts.residentUuidOptionalA11y.key)
                        .accessibilityIdentifier("contact_editor_uuid_field")
                } header: {
                    Text(L10n.Shell.Contacts.residentSection.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    TextField(L10n.Shell.Contacts.slurlLinkOptional.key, text: $slurl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .frame(minHeight: 44)
                        .accessibilityLabel(L10n.Shell.Contacts.slurlLinkOptionalA11y.key)
                        .accessibilityIdentifier("contact_editor_slurl_field")

                    TextField(L10n.Shell.Contacts.notesOptional.key, text: $notes, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .frame(minHeight: 44)
                        .accessibilityLabel(L10n.Shell.Contacts.notesOptionalA11y.key)
                        .accessibilityIdentifier("contact_editor_notes_field")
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
            .navigationTitle(contact == nil ? L10n.Shell.Contacts.newContact.key : L10n.Shell.Contacts.editContact.key)
            .navigationBarTitleDisplayMode(.inline)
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
        }
        .accessibilityIdentifier("contact_editor_sheet")
    }
}
