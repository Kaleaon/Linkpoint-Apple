// ContactsView.swift — Unified resident contacts view (`MoreScreen.contacts`)
// displaying synced grid friends with live online status alongside local
// on-device entries from `LocalContactsStore` (`linkpoint.local_contacts.v1`),
// with quick Profile, IM, and local note/SLurl actions.

import SwiftUI

struct ContactsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var store = LocalContactsStore()
    @State private var searchQuery = ""
    @State private var showingAddSheet = false
    @State private var editingContact: LocalContact?
    @State private var prefilledDraft: ContactEditorDraft?

    private var allEntries: [ContactDirectoryEntry] {
        ContactsDirectoryMerger.merge(
            friends: socialChatStore.friendsList,
            localContacts: store.contacts,
            query: ""
        )
    }

    private var filteredEntries: [ContactDirectoryEntry] {
        ContactsDirectoryMerger.merge(
            friends: socialChatStore.friendsList,
            localContacts: store.contacts,
            query: searchQuery
        )
    }

    private var filteredFriends: [ContactDirectoryEntry] {
        filteredEntries.filter(\.isFriend)
    }

    private var filteredLocalOnly: [ContactDirectoryEntry] {
        filteredEntries.filter { !$0.isFriend }
    }

    var body: some View {
        NavigationStack {
            Group {
                if allEntries.isEmpty {
                    emptyStateView
                } else if filteredEntries.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                } else {
                    List {
                        if !filteredFriends.isEmpty {
                            Section("Grid Friends (\(filteredFriends.count))") {
                                ForEach(filteredFriends) { entry in
                                    contactRow(entry)
                                }
                            }
                        }

                        if !filteredLocalOnly.isEmpty {
                            Section("On-Device Contacts (\(filteredLocalOnly.count))") {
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
            .linkpointFont(.body)
            .navigationTitle(MoreScreen.contacts.label)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchQuery, prompt: "Search friends, contacts, notes, or SLurls")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("Add Contact", systemImage: "plus")
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("contacts_add_button")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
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
            Text("No Contacts Yet")
                .linkpointFont(.title3)
                .fontWeight(.semibold)
            Text("Synced grid friends appear here when signed in. You can also save resident names, UUIDs, notes, and favourite SLurls on this device.")
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                showingAddSheet = true
            } label: {
                Label("Add Contact", systemImage: "person.badge.plus")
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                if entry.isFriend {
                    Circle()
                        .fill(entry.isOnline ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 10, height: 10)
                        .padding(.top, 6)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.displayName)
                            .linkpointFont(.body)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        if entry.isFriend {
                            Text(entry.isOnline ? "Online" : "Offline")
                                .linkpointFont(.caption)
                                .foregroundStyle(entry.isOnline ? .green : .secondary)
                        }
                    }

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
                        Text(entry.notes)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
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
                        ? "Edit local contact \(entry.displayName)"
                        : "Add local note for \(entry.displayName)"
                )
                .accessibilityIdentifier("contact_edit_\(entry.id)")
            }

            if let residentId = entry.residentId {
                HStack(spacing: 8) {
                    Button {
                        socialChatStore.openResidentProfile(id: residentId, fallbackName: entry.displayName)
                        dismiss()
                    } label: {
                        Label("Profile", systemImage: "person.crop.circle")
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Open profile for \(entry.displayName)")
                    .accessibilityIdentifier("contact_profile_\(entry.id)")

                    Button {
                        socialChatStore.openIm(partnerId: residentId, partnerName: entry.displayName)
                        dismiss()
                    } label: {
                        Label("Message", systemImage: "bubble.left.and.bubble.right")
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Message \(entry.displayName)")
                    .accessibilityIdentifier("contact_message_\(entry.id)")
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
                .accessibilityLabel("Open SLurl for \(entry.displayName)")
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
        NavigationStack {
            Form {
                Section {
                    TextField("Resident name", text: $name)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Resident name")
                        .accessibilityIdentifier("contact_editor_name_field")

                    TextField("Resident UUID (optional)", text: $residentUUID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 44)
                        .accessibilityLabel("Resident UUID, optional")
                        .accessibilityIdentifier("contact_editor_uuid_field")
                } header: {
                    Text("Resident")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    TextField("SLurl link (optional)", text: $slurl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .frame(minHeight: 44)
                        .accessibilityLabel("SLurl link, optional")
                        .accessibilityIdentifier("contact_editor_slurl_field")

                    TextField("Notes (optional)", text: $notes, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Notes, optional")
                        .accessibilityIdentifier("contact_editor_notes_field")
                } header: {
                    Text("Details")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Contacts are stored locally on this device and are not synced to the grid.")
                        .linkpointFont(.footnote)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(contact == nil ? "New Contact" : "Edit Contact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: 44)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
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
