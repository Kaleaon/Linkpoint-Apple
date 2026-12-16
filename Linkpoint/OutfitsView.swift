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
    var controller: WearablesController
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

    var body: some View {
        let snapshot = commerceInventoryStore.inventorySnapshot
        let wornEntries = controller.wornSorted
        let attachments = controller.wornAttachments(in: snapshot)
        let outfits = controller.myOutfitFolders(in: snapshot)
        let totalWorn = AgentWearablesFoundationPolicy.currentlyWornTotal(
            wornWearables: wornEntries.count,
            uncountedAttachments: attachments.count
        )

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
                        Text(L10n.Shell.Outfits.noWornWearables.key)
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
                    Text(L10n.Shell.Outfits.currentlyWornCount.formatted(in: locale, values: ["count": "\(totalWorn)"]))
                }

                Section(L10n.Shell.Outfits.attachmentsCount.formatted(in: locale, values: ["count": "\(attachments.count)"])) {
                    if attachments.isEmpty {
                        Text(L10n.Shell.Outfits.noAdditionalAttachments.key)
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

                Section(L10n.Shell.Outfits.myOutfitsCount.formatted(in: locale, values: ["count": "\(outfits.count)"])) {
                    if outfits.isEmpty {
                        Text(L10n.Shell.Outfits.noSavedOutfits.key)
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
                                    Label(L10n.Shell.Common.delete.key, systemImage: "trash")
                                }
                                Button {
                                    renameOutfitText = folder.name
                                    renamingOutfitFolder = folder
                                } label: {
                                    Label(L10n.Shell.Outfits.rename.key, systemImage: "pencil")
                                }
                                .tint(.accentColor)
                            }
                            .contextMenu {
                                Button {
                                    renameOutfitText = folder.name
                                    renamingOutfitFolder = folder
                                } label: {
                                    Label(L10n.Shell.Outfits.renameOutfit.key, systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deletingOutfitFolder = folder
                                } label: {
                                    Label(L10n.Shell.Outfits.deleteOutfit.key, systemImage: "trash")
                                }
                            }
                            .accessibilityIdentifier("outfits_folder_\(folder.id.uuidString)")
                        }
                    }
                }

                Section(L10n.Shell.Outfits.bodyShape.key) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(BodyShapeEditorPolicy.shapeCategories.joined(separator: " · "))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            openShapeStudioInSaveAs = false
                            showingShapeStudio = true
                        } label: {
                            Label(L10n.Shell.Outfits.editBodyShape.key, systemImage: "slider.horizontal.3")
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt)
                                )
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!commerceInventoryStore.supportsBodyShapeSave)
                        .accessibilityLabel(L10n.Shell.Outfits.editShapeA11y.key)
                        .accessibilityIdentifier("outfits_edit_body_shape_button")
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
            .navigationTitle(L10n.Shell.Outfits.title.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.Shell.Common.done.key) {
                        dismiss()
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if controller.isBusy {
                        ProgressView()
                            .linkpointLoadingStatus(L10n.Shell.Outfits.updatingOutfit.localized(in: locale))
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
                    .accessibilityLabel(L10n.Shell.Outfits.refreshOutfits.key)
                    .accessibilityIdentifier("outfits_refresh_button")

                    Button {
                        newOutfitName = ""
                        showingSaveOutfitAlert = true
                    } label: {
                        Label(L10n.Common.save.key, systemImage: "square.and.arrow.down")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(L10n.Shell.Outfits.saveCurrentOutfit.key)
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
            .alert(L10n.Shell.Outfits.saveCurrentOutfit.key, isPresented: $showingSaveOutfitAlert) {
                TextField(L10n.Shell.Outfits.outfitName.key, text: $newOutfitName)
                Button(L10n.Common.save.key) {
                    let name = newOutfitName
                    Task { _ = await controller.saveCurrentOutfit(named: name) }
                }
                .disabled(newOutfitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) {}
            } message: {
                Text(L10n.Shell.Outfits.saveOutfitMessage.key)
            }
            .alert(
                L10n.Shell.Outfits.renameOutfit.key,
                isPresented: Binding(
                    get: { renamingOutfitFolder != nil },
                    set: { if !$0 { renamingOutfitFolder = nil } }
                )
            ) {
                TextField(L10n.Shell.Outfits.outfitName.key, text: $renameOutfitText)
                Button(L10n.Shell.Outfits.rename.key) {
                    guard let folder = renamingOutfitFolder else { return }
                    let trimmed = renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines)
                    renamingOutfitFolder = nil
                    guard !trimmed.isEmpty else { return }
                    let currentLocale = locale
                    commerceInventoryStore.renameInventoryFolder(folderId: folder.id, newName: trimmed) { error in
                        if let error {
                            controller.recordNotice(
                                L10n.Shell.Outfits.renameFailed.formatted(
                                    in: currentLocale,
                                    values: ["error": error.localizedDescription]
                                )
                            )
                        } else {
                            controller.recordNotice(
                                L10n.Shell.Outfits.renamedOutfit.formatted(
                                    in: currentLocale,
                                    values: ["name": trimmed]
                                )
                            )
                            Task { await controller.refreshOutfitsInventory() }
                        }
                    }
                }
                .disabled(renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) { renamingOutfitFolder = nil }
            } message: {
                if let folder = renamingOutfitFolder {
                    Text(L10n.Shell.Outfits.renamePrompt.formatted(in: locale, values: ["name": folder.name]))
                }
            }
            .confirmationDialog(
                L10n.Shell.Outfits.deleteOutfit.key,
                isPresented: Binding(
                    get: { deletingOutfitFolder != nil },
                    set: { if !$0 { deletingOutfitFolder = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let folder = deletingOutfitFolder {
                    Button(L10n.Shell.Outfits.moveToTrash.key) {
                        deletingOutfitFolder = nil
                        let currentLocale = locale
                        commerceInventoryStore.trashInventoryFolder(folderId: folder.id) { error in
                            if let error {
                                controller.recordNotice(
                                    L10n.Shell.Outfits.moveToTrashFailed.formatted(
                                        in: currentLocale,
                                        values: ["error": error.localizedDescription]
                                    )
                                )
                            } else {
                                controller.recordNotice(
                                    L10n.Shell.Outfits.movedToTrash.formatted(
                                        in: currentLocale,
                                        values: ["name": folder.name]
                                    )
                                )
                                Task { await controller.refreshOutfitsInventory() }
                            }
                        }
                    }
                    Button(L10n.Shell.Outfits.deletePermanently.key, role: .destructive) {
                        deletingOutfitFolder = nil
                        let currentLocale = locale
                        commerceInventoryStore.removeInventoryFolder(folderId: folder.id) { error in
                            if let error {
                                controller.recordNotice(
                                    L10n.Shell.Outfits.deleteFailed.formatted(
                                        in: currentLocale,
                                        values: ["error": error.localizedDescription]
                                    )
                                )
                            } else {
                                controller.recordNotice(
                                    L10n.Shell.Outfits.deletedOutfit.formatted(
                                        in: currentLocale,
                                        values: ["name": folder.name]
                                    )
                                )
                                Task { await controller.refreshOutfitsInventory() }
                            }
                        }
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) { deletingOutfitFolder = nil }
            } message: {
                if let folder = deletingOutfitFolder {
                    Text(L10n.Shell.Outfits.deleteMessage.formatted(in: locale, values: ["name": folder.name]))
                }
            }
        }
    }

    private func folderOutcomeSummary(_ result: OutfitActionPolicy.FolderWearResult) -> String? {
        switch result {
        case .applied:
            return nil
        case .empty(let name):
            return L10n.Shell.Outfits.folderEmpty.formatted(in: locale, values: ["name": name])
        case .syncing:
            return L10n.Shell.Outfits.syncInProgress.localized(in: locale)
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
                        Text(L10n.Shell.Outfits.required.key)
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
                        Text(L10n.Shell.Outfits.bom.key)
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
                        ? L10n.Shell.Outfits.requiredBodyPartNote.localized(in: locale)
                        : L10n.Shell.Outfits.removeFromSlot.formatted(in: locale, values: ["slot": entry.slot.label])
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
                    Text(L10n.Shell.Outfits.edit.key)
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Outfits.editShapeA11y.key)
                .accessibilityIdentifier("outfits_edit_shape_slot_\(entry.slot.code)")
            } else {
                Button {
                    onTakeOff()
                } label: {
                    Text(L10n.Shell.Outfits.takeOff.key)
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
                .accessibilityLabel(
                    L10n.Shell.Outfits.takeOffSlotA11y.formatted(in: locale, values: ["slot": entry.slot.label])
                )
                .accessibilityIdentifier("outfits_take_off_slot_\(entry.slot.code)")
            }
        }
        .frame(minHeight: 44)
    }
}

private struct WornAttachmentRow: View {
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
                Text(L10n.Shell.Outfits.attachment.key)
                    .linkpointFont(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onDetach()
            } label: {
                Text(L10n.Shell.Outfits.detach.key)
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
                                Text(L10n.Shell.Outfits.replaceDescription.key)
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
                                Text(L10n.Shell.Outfits.addDescription.key)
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

                Section(L10n.Shell.Outfits.manageFolder.key) {
                    Button {
                        onRename()
                    } label: {
                        Label(L10n.Shell.Outfits.renameOutfit.key, systemImage: "pencil")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("outfits_sheet_rename")

                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label(L10n.Shell.Outfits.deleteOutfit.key, systemImage: "trash")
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
