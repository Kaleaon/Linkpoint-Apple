// ContactSetsViews.swift — Reusable SwiftUI views for local Contact Sets:
// self-contained header section, horizontal filter chip bar, active-set action
// header, inline set colour badges, Contact Set editor sheet, resident
// set-membership picker sheet, and resident alias editor sheet.

import SwiftUI

/// Lightweight identifiable target for presenting Contact Set or Alias sheets.
struct ContactSetResidentTarget: Identifiable, Equatable {
    let id: UUID
    let name: String
}

/// Self-contained Contact Set header section combining the horizontal filter
/// bar, active set action header, dismissible batch teleport feedback banner,
/// trailing divider, create/edit editor sheets, and batch teleport confirmation
/// dialog.
struct ContactSetHeaderSection: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore

    @Binding var selectedSetId: UUID?
    let confirmBatchTeleportAccessibilityId: String

    @State private var showingCreateSetSheet = false
    @State private var editingSet: ContactSet?
    @State private var pendingBatchTeleport: ContactSetBatchTeleportPlan?
    @State private var batchTeleportFeedback: String?

    private var activeContactSet: ContactSet? {
        guard let selectedSetId else { return nil }
        return contactSetsStore.set(id: selectedSetId)
    }

    var body: some View {
        VStack(spacing: 0) {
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
                    batchTeleportFeedback = socialChatStore.dispatchBatchTeleport(plan)
                    pendingBatchTeleport = nil
                }
                .accessibilityIdentifier(confirmBatchTeleportAccessibilityId)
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
    }
}

/// Horizontal scrollable filter chip bar for Contact Sets (`All`, each saved
/// set with its colour swatch and member count, plus a `+ New Set` action).
struct ContactSetFilterBar: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast

    let sets: [ContactSet]
    @Binding var selectedSetId: UUID?
    var showsCreateButton: Bool = true
    var onCreateSet: (() -> Void)?

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                allChip
                ForEach(sets) { set in
                    setChip(set)
                }
                if showsCreateButton, let onCreateSet {
                    Button {
                        onCreateSet()
                    } label: {
                        Label(L10n.Shell.Contacts.newSet.key, systemImage: "plus")
                            .linkpointFont(.caption)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(
                                theme.scheme.surfaceContainerHigh.color,
                                in: Capsule()
                            )
                            .foregroundStyle(theme.scheme.onSurface.color)
                    }
                    .buttonStyle(.linkpointFocusableCapsule)
                    .accessibilityIdentifier("contact_set_new_button")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .accessibilityIdentifier("contact_set_filter_bar")
    }

    private var allChip: some View {
        let isSelected = selectedSetId == nil
        return Button {
            selectedSetId = nil
        } label: {
            Text(verbatim: "All")
                .linkpointFont(.caption)
                .fontWeight(isSelected ? .bold : .medium)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(
                    isSelected ? theme.scheme.primary.color : theme.scheme.surfaceContainerLow.color,
                    in: Capsule()
                )
                .foregroundStyle(
                    isSelected ? theme.scheme.onPrimary.color : theme.scheme.onSurface.color
                )
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("contact_set_chip_all")
    }

    private func setChip(_ set: ContactSet) -> some View {
        let isSelected = selectedSetId == set.id
        let surface = theme.scheme.surface
        let swatch = ContactSetsPolicy.resolvedColorRGB(
            rawHex: set.colorHex,
            against: surface,
            colourblindPreset: colourblindPreset,
            highContrast: effectiveHighContrast
        ).color
        let fg = ContactSetsPolicy.resolvedBadgeForegroundRGB(
            rawHex: set.colorHex,
            onSurface: surface,
            tintAlpha: isSelected ? 0.24 : 0.14,
            colourblindPreset: colourblindPreset,
            highContrast: effectiveHighContrast
        ).color

        return Button {
            selectedSetId = isSelected ? nil : set.id
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(swatch)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(verbatim: "\(set.name) (\(set.memberIds.count))")
                    .linkpointFont(.caption)
                    .fontWeight(isSelected ? .bold : .medium)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                swatch.opacity(isSelected ? 0.24 : 0.14),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? swatch : swatch.opacity(0.4), lineWidth: isSelected ? 2 : 1)
            )
            .foregroundStyle(fg)
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.entityIdentifier(
                prefix: "contact_set_chip",
                entityId: set.id.uuidString) ?? "")
    }
}

/// Active Contact Set summary and action header (Edit Set + Offer Teleport to
/// online friends in the set).
struct ContactSetActiveHeaderBar: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast

    let set: ContactSet
    let onlineFriendCount: Int
    let isConnected: Bool
    let onOfferTeleport: () -> Void
    let onEditSet: () -> Void

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    var body: some View {
        let swatch = ContactSetsPolicy.resolvedColorRGB(
            rawHex: set.colorHex,
            against: theme.scheme.surfaceContainerLow,
            colourblindPreset: colourblindPreset,
            highContrast: effectiveHighContrast
        ).color

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(swatch)
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: set.name)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .lineLimit(1)
                    Text(verbatim: "\(set.memberIds.count) members • \(onlineFriendCount) online")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    onEditSet()
                } label: {
                    Label(L10n.Shell.Contacts.editSet.key, systemImage: "pencil")
                        .linkpointFont(.caption)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("contact_set_edit_active_button")
            }

            Button {
                onOfferTeleport()
            } label: {
                Label(
                    L10n.Shell.Contacts.offerTeleportOnlineCount.formatted(
                        in: locale,
                        values: ["count": "\(onlineFriendCount)"]
                    ),
                    systemImage: "paperplane.fill"
                )
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isConnected || onlineFriendCount == 0)
            .accessibilityIdentifier("contact_set_batch_teleport_button")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.scheme.surfaceContainerLow.color)
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.entityIdentifier(
                prefix: "contact_set_active_header",
                entityId: set.id.uuidString) ?? "")
    }
}

/// Compact inline badges displaying up to `maxVisible` Contact Sets for a resident.
struct ContactSetBadgesRow: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast

    let sets: [ContactSet]
    var maxVisible: Int = 2

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    var body: some View {
        if !sets.isEmpty {
            let visible = Array(sets.prefix(maxVisible))
            let overflow = max(0, sets.count - visible.count)
            HStack(spacing: 4) {
                ForEach(visible) { set in
                    let swatch = ContactSetsPolicy.resolvedColorRGB(
                        rawHex: set.colorHex,
                        against: theme.scheme.surface,
                        colourblindPreset: colourblindPreset,
                        highContrast: effectiveHighContrast
                    ).color
                    let fg = ContactSetsPolicy.resolvedBadgeForegroundRGB(
                        rawHex: set.colorHex,
                        onSurface: theme.scheme.surface,
                        tintAlpha: 0.16,
                        colourblindPreset: colourblindPreset,
                        highContrast: effectiveHighContrast
                    ).color
                    HStack(spacing: 4) {
                        Circle()
                            .fill(swatch)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(verbatim: set.name)
                            .linkpointFont(.caption2)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(swatch.opacity(0.16), in: Capsule())
                    .foregroundStyle(fg)
                }
                if overflow > 0 {
                    Text(verbatim: "+\(overflow)")
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(sets.map(\.name).joined(separator: ", "))
        }
    }
}

/// Sheet for creating, renaming, recolouring, or deleting a Contact Set.
struct ContactSetEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast

    let existingSet: ContactSet?
    let onSave: (_ name: String, _ colorHex: UInt32) -> Void
    var onDelete: (() -> Void)?

    @State private var name: String
    @State private var selectedHex: UInt32
    @State private var showingDeleteConfirm = false

    init(
        existingSet: ContactSet?,
        onSave: @escaping (_ name: String, _ colorHex: UInt32) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.existingSet = existingSet
        self.onSave = onSave
        self.onDelete = onDelete
        _name = State(initialValue: existingSet?.name ?? "")
        _selectedHex = State(initialValue: existingSet?.colorHex ?? ContactSetColorPreset.defaultHex)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var previewColor: Color {
        ContactSetsPolicy.resolvedColorRGB(
            rawHex: selectedHex,
            against: theme.scheme.surface,
            colourblindPreset: colourblindPreset,
            highContrast: effectiveHighContrast
        ).color
    }

    var body: some View {
        Form {
            Section {
                // Bevel per-field adoption
                // (session 2183): the contact
                // set-name well takes the
                // s2157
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
                // and the alias sibling
                // untouched.
                AccessibleLabeledTextField(
                    "Set Name",
                    text: $name,
                    accessibilityIdentifier: "contact_set_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
            } header: {
                Text(verbatim: "Contact Set")
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 64), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(ContactSetColorPreset.presets) { preset in
                        let isSelected = (selectedHex | 0xFF00_0000) == (preset.hex | 0xFF00_0000)
                        let resolved = ContactSetsPolicy.resolvedColorRGB(
                            rawHex: preset.hex,
                            against: theme.scheme.surface,
                            colourblindPreset: colourblindPreset,
                            highContrast: effectiveHighContrast
                        ).color
                        Button {
                            selectedHex = preset.hex
                        } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle()
                                        .fill(resolved)
                                        .frame(width: 34, height: 34)
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .linkpointFont(.caption)
                                            .fontWeight(.bold)
                                            .foregroundStyle(theme.scheme.onPrimary.color)
                                    }
                                }
                                Text(verbatim: preset.name)
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 56, minHeight: 56)
                            .padding(4)
                            .background(
                                isSelected ? resolved.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                                    .strokeBorder(isSelected ? resolved : Color.clear, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.linkpointFocusable(cornerRadius: 10))
                        .accessibilityLabel(preset.name)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier("contact_set_color_\(preset.id)")
                    }
                }
                .padding(.vertical, 4)

                HStack(spacing: 8) {
                    Circle()
                        .fill(previewColor)
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    Text(verbatim: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Preview Resident" : name)
                        .linkpointFont(.body)
                        .fontWeight(.bold)
                        .foregroundStyle(previewColor)
                    Spacer()
                }
                .padding(.vertical, 4)
            } header: {
                Text(verbatim: "Set Colour")
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(verbatim: "Colours automatically adjust for WCAG contrast and your active colourblind preset.")
                    .linkpointFont(.footnote)
            }

            if existingSet != nil, onDelete != nil {
                Section {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label(L10n.Shell.Contacts.deleteContactSet.key, systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("contact_set_delete_button")
                }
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
                    onSave(name, selectedHex)
                    dismiss()
                }
                .disabled(!canSave)
                .frame(minHeight: 44)
                .accessibilityIdentifier("contact_set_save_button")
            }
        }
        .confirmationDialog(
            L10n.Shell.Contacts.deleteContactSetTitle.key,
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.Contacts.deleteSet.key, role: .destructive) {
                onDelete?()
                dismiss()
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(verbatim: "Members will remain in your friends and contacts lists, but this set will be removed.")
        }
        .linkpointSheetChrome(
            verbatimTitle: existingSet == nil ? "New Contact Set" : "Edit Contact Set",
            showsDismissButton: false
        )
        .accessibilityIdentifier("contact_set_editor_sheet")
    }
}

/// Sheet for assigning or removing a resident UUID (friend or non-friend)
/// across any local Contact Sets, with inline new-set creation.
struct ResidentContactSetPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(ContactSetsStore.self) private var contactSetsStore

    let residentId: UUID
    let residentName: String

    @State private var showingCreateSet = false

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    var body: some View {
        List {
            Section {
                Text(verbatim: "Choose Contact Sets for \(residentName). Residents can belong to multiple sets.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }

            if contactSetsStore.sets.isEmpty {
                Section {
                    Text(verbatim: "No Contact Sets created yet.")
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                    Button {
                        showingCreateSet = true
                    } label: {
                        Label(L10n.Shell.Contacts.createContactSet.key, systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("resident_set_picker_create_first_button")
                }
            } else {
                Section {
                    ForEach(contactSetsStore.sets) { set in
                        let isMember = set.contains(residentId)
                        let swatch = ContactSetsPolicy.resolvedColorRGB(
                            rawHex: set.colorHex,
                            against: theme.scheme.surface,
                            colourblindPreset: colourblindPreset,
                            highContrast: effectiveHighContrast
                        ).color
                        Button {
                            contactSetsStore.toggleMember(residentId, inSet: set.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isMember ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isMember ? swatch : Color.secondary)
                                    .accessibilityHidden(true)
                                Circle()
                                    .fill(swatch)
                                    .frame(width: 10, height: 10)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: set.name)
                                        .linkpointFont(.body)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(verbatim: "\(set.memberIds.count) members")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .frame(minHeight: 48)
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityAddTraits(isMember ? .isSelected : [])
                        .accessibilityIdentifier(
                            GroupRowAccessibilityPolicy.entityIdentifier(
                                prefix: "resident_set_toggle",
                                entityId: set.id.uuidString) ?? "")
                    }
                }

                Section {
                    Button {
                        showingCreateSet = true
                    } label: {
                        Label(L10n.Shell.Contacts.newContactSet.key, systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("resident_set_picker_new_button")
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $showingCreateSet) {
            ContactSetEditorSheet(existingSet: nil) { name, hex in
                contactSetsStore.createSet(
                    name: name,
                    colorHex: hex,
                    initialMembers: [residentId]
                )
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: "Contact Sets",
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_contact_set_picker_sheet")
    }
}

/// Sheet for setting or clearing a local per-resident alias (pseudonym).
struct ResidentAliasEditorSheet: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(ContactSetsStore.self) private var contactSetsStore

    let residentId: UUID
    let residentName: String

    @State private var aliasText: String = ""

    var body: some View {
        Form {
            Section {
                // Bevel per-field adoption
                // (mirror c1226): the
                // resident local-alias well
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
                // label, alias binding and
                // accessibilityIdentifier
                // untouched.
                AccessibleLabeledTextField(
                    "Local Alias (Pseudonym)",
                    text: $aliasText,
                    accessibilityIdentifier: "resident_alias_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
            } header: {
                Text(verbatim: residentName)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(verbatim: "Stored locally for this account only. Leave blank to show the resident's grid name.")
                    .linkpointFont(.footnote)
            }

            if contactSetsStore.alias(for: residentId) != nil {
                Section {
                    Button(role: .destructive) {
                        contactSetsStore.setAlias(nil, for: residentId)
                        dismiss()
                    } label: {
                        Label(L10n.Shell.Contacts.clearAlias.key, systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("resident_alias_clear_button")
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            aliasText = contactSetsStore.alias(for: residentId) ?? ""
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 44)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    contactSetsStore.setAlias(aliasText, for: residentId)
                    dismiss()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("resident_alias_save_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: "Set Alias",
            showsDismissButton: false
        )
        .accessibilityIdentifier("resident_alias_editor_sheet")
    }
}
