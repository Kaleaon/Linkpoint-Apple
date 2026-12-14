// Linkpoint for iOS — Outfits workspace (Currently Worn slots 0–16,
// uncounted attachments, My Outfits folder switching, and Save Outfit).
//
// iOS touch-first navigation using SwiftUI NavigationStack + .sheet
// presentations with shell-owned safe areas and 44pt minimum touch
// targets. Excluded from SwiftPM LinkpointCore (references
// SessionBridge and iOS-only NavigationBarTitleDisplayMode); compiled
// in the Xcode iOS target.

import SwiftUI

struct OutfitsView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    var body: some View {
        OutfitsContentView(controller: commerceInventoryStore.wearablesController)
    }
}

private struct OutfitsContentView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @ObservedObject var controller: WearablesController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var selectedOutfitFolder: InventoryFolderInfo?
    @State private var showingSaveOutfitAlert = false
    @State private var newOutfitName = ""
    @State private var renamingOutfitFolder: InventoryFolderInfo?
    @State private var renameOutfitText = ""
    @State private var deletingOutfitFolder: InventoryFolderInfo?
    @State private var showingShapeStudio = false
    @State private var openShapeStudioInSaveAs = false

    private var snapshot: InventorySnapshot { commerceInventoryStore.inventorySnapshot }
    private var wornEntries: [WearableResolutionPolicy.Worn] { controller.wornSorted }
    private var attachments: [InventoryItemInfo] { controller.wornAttachments(in: snapshot) }
    private var outfits: [InventoryFolderInfo] { controller.myOutfitFolders(in: snapshot) }
    private var totalWorn: Int { controller.currentlyWornTotal(in: snapshot) }

    var body: some View {
        NavigationStack {
            List {
                if !controller.supportsLiveWearablePackets {
                    Section {
                        Label {
                            Text(WearablesController.liveWearablesUnavailableNotice)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("outfits_capability_banner")
                    }
                }

                if commerceInventoryStore.appearanceSyncState != .idle {
                    Section {
                        SsaAppearanceSyncBannerView(
                            state: commerceInventoryStore.appearanceSyncState,
                            onRetry: {
                                Task { await commerceInventoryStore.retryLastAppearanceSync() }
                            },
                            onSaveAsNew: {
                                openShapeStudioInSaveAs = true
                                showingShapeStudio = true
                            },
                            onDismiss: {
                                commerceInventoryStore.clearAppearanceSyncStatus()
                            }
                        )
                    }
                }

                if let notice = controller.lastNotice {
                    Section {
                        HStack(alignment: .center, spacing: 12) {
                            Text(notice)
                                .linkpointFont(.footnote)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L10n.Common.dismiss.key) {
                                controller.clearNotice()
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("outfits_dismiss_notice")
                        }
                        .accessibilityIdentifier("outfits_notice_banner")
                    }
                }

                Section {
                    if wornEntries.isEmpty {
                        Text(AppLocalization.string("outfits.empty.worn", locale: locale))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                    } else {
                        ForEach(wornEntries, id: \.slot.code) { entry in
                            WornWearableRow(
                                entry: entry,
                                livePacketsAvailable: controller.supportsLiveWearablePackets,
                                onEditShape: {
                                    openShapeStudioInSaveAs = false
                                    showingShapeStudio = true
                                },
                                onTakeOff: {
                                    Task {
                                        _ = await controller.takeOffWearable(slot: entry.slot)
                                    }
                                }
                            )
                        }
                    }
                } header: {
                    Text(
                        AppLocalization.string(
                            "outfits.section.currently_worn",
                            locale: locale,
                            placeholders: ["count": "\(totalWorn)"]
                        )
                    )
                }

                Section(
                    AppLocalization.string(
                        "outfits.section.attachments",
                        locale: locale,
                        placeholders: ["count": "\(attachments.count)"]
                    )
                ) {
                    if attachments.isEmpty {
                        Text(AppLocalization.string("outfits.empty.attachments", locale: locale))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                    } else {
                        ForEach(attachments) { item in
                            WornAttachmentRow(
                                item: item,
                                resolvedName: snapshot.resolveLinkedItem(item).name,
                                livePacketsAvailable: controller.supportsLiveWearablePackets,
                                onDetach: {
                                    Task {
                                        _ = await controller.takeOffOrDetachItem(item)
                                    }
                                }
                            )
                        }
                    }
                }

                Section(
                    AppLocalization.string(
                        "outfits.section.my_outfits",
                        locale: locale,
                        placeholders: ["count": "\(outfits.count)"]
                    )
                ) {
                    if outfits.isEmpty {
                        Text(AppLocalization.string("outfits.empty.my_outfits", locale: locale))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                    } else {
                        ForEach(outfits) { folder in
                            Button {
                                selectedOutfitFolder = folder
                            } label: {
                                HStack {
                                    Label(folder.name, systemImage: "hanger")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    deletingOutfitFolder = folder
                                } label: {
                                    Label(
                                        AppLocalization.string("settings_outfits_appearance_delete_2", locale: locale),
                                        systemImage: "trash"
                                    )
                                }
                                Button {
                                    renameOutfitText = folder.name
                                    renamingOutfitFolder = folder
                                } label: {
                                    Label(
                                        AppLocalization.string("settings_outfit_bom_dialogs_rename", locale: locale),
                                        systemImage: "pencil"
                                    )
                                }
                                .tint(.accentColor)
                            }
                            .contextMenu {
                                Button {
                                    renameOutfitText = folder.name
                                    renamingOutfitFolder = folder
                                } label: {
                                    Label(
                                        AppLocalization.string("settings_outfit_bom_dialogs_rename_outfit", locale: locale),
                                        systemImage: "pencil"
                                    )
                                }
                                Button(role: .destructive) {
                                    deletingOutfitFolder = folder
                                } label: {
                                    Label(
                                        AppLocalization.string("outfits.action.delete_outfit", locale: locale),
                                        systemImage: "trash"
                                    )
                                }
                            }
                            .accessibilityIdentifier("outfits_folder_\(folder.id.uuidString)")
                        }
                    }
                }

                Section(AppLocalization.string("settings_outfits_appearance_body_shape", locale: locale)) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(BodyShapeEditorPolicy.shapeCategories.joined(separator: " · "))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if !commerceInventoryStore.supportsBodyShapeSave {
                            Text(CommerceInventoryStore.bodyShapeCapabilityNotice)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("outfits_body_shape_capability_notice")
                        }
                    }
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt), alignment: .leading)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(AppLocalization.string("settings_outfits_appearance_outfits", locale: locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppLocalization.string(.commonDone, locale: locale)) {
                        dismiss()
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if controller.isBusy {
                        ProgressView()
                            .linkpointLoadingStatus("Updating outfit")
                    }
                    Button {
                        Task { _ = await commerceInventoryStore.requestManualRebake() }
                    } label: {
                        Text(L10nKey(rawValue: "settings_outfit_bom_dialogs_rebake").key)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(
                        !SsaShapeSaveBakePolicy.rebakeEnabled(
                            state: commerceInventoryStore.appearanceSyncState
                        ) || !commerceInventoryStore.isConnected
                    )
                    .accessibilityLabel(L10nKey(rawValue: "settings_outfit_bom_dialogs_rebake").key)
                    .accessibilityIdentifier("outfits_rebake_button")

                    Button {
                        Task { await controller.refreshOutfitsInventory() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Refresh Outfits")
                    .accessibilityIdentifier("outfits_refresh_button")

                    Button {
                        newOutfitName = ""
                        showingSaveOutfitAlert = true
                    } label: {
                        Label("Save", systemImage: "square.and.arrow.down")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Save Current Outfit")
                    .accessibilityIdentifier("outfits_save_button")
                }
            }
            .task {
                _ = commerceInventoryStore.planOutfitScreenFolderIds()
                _ = await controller.requestWearablesIfNeeded()
                await controller.refreshOutfitsInventory()
            }
            .sheet(item: $selectedOutfitFolder) { folder in
                let replaceOutcome = commerceInventoryStore.evaluateFolderWearAction(
                    folder: folder,
                    mode: .replace
                )
                OutfitActionSheetView(
                    folder: folder,
                    livePacketsAvailable: controller.supportsLiveWearablePackets,
                    folderGateSummary: folderOutcomeSummary(replaceOutcome),
                    onReplace: {
                        selectedOutfitFolder = nil
                        _ = commerceInventoryStore.planWearOutfitFolder(folderId: folder.id)
                        Task { _ = await controller.wearOutfitFolder(folder, replace: true) }
                    },
                    onAdd: {
                        selectedOutfitFolder = nil
                        _ = commerceInventoryStore.planWearOutfitFolder(folderId: folder.id)
                        Task { _ = await controller.wearOutfitFolder(folder, replace: false) }
                    },
                    onRename: {
                        selectedOutfitFolder = nil
                        renameOutfitText = folder.name
                        renamingOutfitFolder = folder
                    },
                    onDelete: {
                        selectedOutfitFolder = nil
                        deletingOutfitFolder = folder
                    }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showingShapeStudio) {
                ShapeStudioSheet(initialOpenSaveAs: openShapeStudioInSaveAs)
                    .environment(commerceInventoryStore)
            }
            .alert(
                AppLocalization.string("settings_outfit_bom_dialogs_save_current_outfit", locale: locale),
                isPresented: $showingSaveOutfitAlert
            ) {
                TextField(
                    AppLocalization.string("settings_outfit_bom_dialogs_outfit_name", locale: locale),
                    text: $newOutfitName
                )
                Button(AppLocalization.string(.commonSave, locale: locale)) {
                    let name = newOutfitName
                    Task { _ = await controller.saveCurrentOutfit(named: name) }
                }
                .disabled(newOutfitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) {}
            } message: {
                Text(AppLocalization.string("outfits.save.message", locale: locale))
            }
            .alert(
                AppLocalization.string("settings_outfit_bom_dialogs_rename_outfit", locale: locale),
                isPresented: Binding(
                    get: { renamingOutfitFolder != nil },
                    set: { if !$0 { renamingOutfitFolder = nil } }
                )
            ) {
                TextField(
                    AppLocalization.string("settings_outfit_bom_dialogs_outfit_name", locale: locale),
                    text: $renameOutfitText
                )
                Button(AppLocalization.string("settings_outfit_bom_dialogs_rename", locale: locale)) {
                    guard let folder = renamingOutfitFolder else { return }
                    let trimmed = renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines)
                    renamingOutfitFolder = nil
                    guard !trimmed.isEmpty else { return }
                    commerceInventoryStore.renameInventoryFolder(folderId: folder.id, newName: trimmed) { error in
                        if let error {
                            controller.recordNotice("Could not rename outfit: \(error.localizedDescription)")
                        } else {
                            controller.recordNotice("Renamed outfit to \"\(trimmed)\".")
                            Task { await controller.refreshOutfitsInventory() }
                        }
                    }
                }
                .disabled(renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) { renamingOutfitFolder = nil }
            } message: {
                if let folder = renamingOutfitFolder {
                    Text(
                        AppLocalization.string(
                            "outfits.rename.message",
                            locale: locale,
                            placeholders: ["name": folder.name]
                        )
                    )
                }
            }
            .confirmationDialog(
                AppLocalization.string("outfits.action.delete_outfit", locale: locale),
                isPresented: Binding(
                    get: { deletingOutfitFolder != nil },
                    set: { if !$0 { deletingOutfitFolder = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let folder = deletingOutfitFolder {
                    Button(AppLocalization.string("social_info_move_to_trash", locale: locale)) {
                        deletingOutfitFolder = nil
                        commerceInventoryStore.trashInventoryFolder(folderId: folder.id) { error in
                            if let error {
                                controller.recordNotice("Could not move outfit to Trash: \(error.localizedDescription)")
                            } else {
                                controller.recordNotice("Moved \"\(folder.name)\" to Trash.")
                                Task { await controller.refreshOutfitsInventory() }
                            }
                        }
                    }
                    Button(AppLocalization.string("social_info_delete_permanently_2", locale: locale), role: .destructive) {
                        deletingOutfitFolder = nil
                        commerceInventoryStore.removeInventoryFolder(folderId: folder.id) { error in
                            if let error {
                                controller.recordNotice("Could not delete outfit: \(error.localizedDescription)")
                            } else {
                                controller.recordNotice("Deleted outfit \"\(folder.name)\".")
                                Task { await controller.refreshOutfitsInventory() }
                            }
                        }
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) { deletingOutfitFolder = nil }
            } message: {
                if let folder = deletingOutfitFolder {
                    Text(
                        AppLocalization.string(
                            "outfits.delete.message",
                            locale: locale,
                            placeholders: ["name": folder.name]
                        )
                    )
                }
            }
        }
    }

    private func folderOutcomeSummary(_ result: OutfitActionPolicy.FolderWearResult) -> String? {
        switch result {
        case .applied:
            return nil
        case .empty(let name):
            return "\(name) has no wearable items loaded yet."
        case .syncing:
            return "Outfit sync is in progress."
        case .notConnected:
            return commerceInventoryStore.formatOutfitActionResult(.notConnected)
        case .blockedByRlva(let reason):
            return commerceInventoryStore.formatOutfitActionResult(.blockedByRlva(reason: reason))
        case .failed(let reason):
            return commerceInventoryStore.formatOutfitActionResult(.failed(reason: reason))
        }
    }
}

private struct WornWearableRow: View {
    @Environment(\.locale) private var locale
    let entry: WearableResolutionPolicy.Worn
    let livePacketsAvailable: Bool
    let onEditShape: () -> Void
    let onTakeOff: () -> Void

    private var bomChipKind: OutfitActionPolicy.BomChipKind {
        OutfitActionPolicy.bomChipKind(slotCode: entry.slot.code)
    }

    private var isMandatory: Bool {
        if case .mandatoryBadge = bomChipKind { return true }
        return entry.isMandatoryBodyPart
    }

    private var chipActions: SsaShapeSaveBakePolicy.ChipActions {
        SsaShapeSaveBakePolicy.chipActions(slotCode: entry.slot.code)
    }

    private var canTakeOff: Bool {
        chipActions.takeOff && AgentWearablesFoundationPolicy.takeOffRowEnabled(isMandatory: isMandatory)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.slot.label)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.secondary)
                    if isMandatory {
                        Text(AppLocalization.string("outfits.badge.required", locale: locale))
                            .linkpointFont(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.16), in: Capsule())
                            .foregroundStyle(
                                Color.primary.opacity(
                                    AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                                )
                            )
                    } else if entry.slot.isBomLayer {
                        Text(AppLocalization.string("outfits.badge.bom", locale: locale))
                            .linkpointFont(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }
                Text(WearableResolutionPolicy.isBlank(entry.name) ? entry.slot.label : entry.name)
                    .linkpointFont(.body)
                    .lineLimit(1)
                Text(
                    isMandatory
                        ? AppLocalization.string("social_info_required_body_part_cannot_be", locale: locale)
                        : AppLocalization.string(
                            "outfits.row.remove_from_slot",
                            locale: locale,
                            placeholders: ["slot": entry.slot.label]
                        )
                )
                .linkpointFont(.caption2)
                .foregroundStyle(
                    isMandatory
                        ? Color.primary.opacity(AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha)
                        : Color.secondary
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if chipActions.editInShapeStudio {
                Button {
                    onEditShape()
                } label: {
                    Text(AppLocalization.string("social_info_edit", locale: locale))
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(AppLocalization.string("outfits.a11y.edit_shape", locale: locale))
                .accessibilityIdentifier("outfits_edit_shape_slot_\(entry.slot.code)")
            } else {
                Button {
                    onTakeOff()
                } label: {
                    Text(AppLocalization.string("social_info_take_off", locale: locale))
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.bordered)
                .disabled(!canTakeOff)
                .opacity(
                    (!canTakeOff || !livePacketsAvailable)
                        ? AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                        : 1.0
                )
                .accessibilityLabel("Take off \(entry.slot.label)")
                .accessibilityIdentifier("outfits_take_off_slot_\(entry.slot.code)")
            }
        }
        .frame(minHeight: 44)
    }
}

private struct WornAttachmentRow: View {
    @Environment(\.locale) private var locale
    let item: InventoryItemInfo
    let resolvedName: String
    let livePacketsAvailable: Bool
    let onDetach: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(WearableResolutionPolicy.isBlank(resolvedName) ? item.name : resolvedName)
                    .linkpointFont(.body)
                    .lineLimit(1)
                Text(AppLocalization.string("settings_outfits_appearance_attachment", locale: locale))
                    .linkpointFont(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onDetach()
            } label: {
                Text(AppLocalization.string("outfits.action.detach", locale: locale))
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)
            .opacity(
                livePacketsAvailable
                    ? 1.0
                    : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
            )
            .accessibilityIdentifier("outfits_detach_\(item.id.uuidString)")
        }
        .frame(minHeight: 44)
    }
}

private struct OutfitActionSheetView: View {
    let folder: InventoryFolderInfo
    let livePacketsAvailable: Bool
    let folderGateSummary: String?
    let onReplace: () -> Void
    let onAdd: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                if let folderGateSummary {
                    Section {
                        Text(folderGateSummary)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("outfits_sheet_gate_summary")
                    }
                }
                Section {
                    Button {
                        onReplace()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(OutfitActionPolicy.FolderWearMode.replace.rawValue)
                                Text(AppLocalization.string("outfits.sheet.replace_detail", locale: locale))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        .frame(minHeight: 44)
                    }
                    .opacity(
                        livePacketsAvailable
                            ? 1.0
                            : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                    )
                    .accessibilityIdentifier("outfits_sheet_replace")

                    Button {
                        onAdd()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(OutfitActionPolicy.FolderWearMode.add.rawValue)
                                Text(AppLocalization.string("outfits.sheet.add_detail", locale: locale))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "plus.circle")
                        }
                        .frame(minHeight: 44)
                    }
                    .opacity(
                        livePacketsAvailable
                            ? 1.0
                            : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                    )
                    .accessibilityIdentifier("outfits_sheet_add")
                }

                Section(AppLocalization.string("outfits.sheet.manage_folder", locale: locale)) {
                    Button {
                        onRename()
                    } label: {
                        Label(
                            AppLocalization.string("settings_outfit_bom_dialogs_rename_outfit", locale: locale),
                            systemImage: "pencil"
                        )
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("outfits_sheet_rename")

                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label(
                            AppLocalization.string("outfits.action.delete_outfit", locale: locale),
                            systemImage: "trash"
                        )
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("outfits_sheet_delete")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(folder.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.cancel.key) { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
    }
}
