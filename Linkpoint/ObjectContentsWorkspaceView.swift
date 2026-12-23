// ObjectContentsWorkspaceView.swift — Shared interactive object contents workspace
// and promoted inventory picker sheet used by both BuildStudioSheetView and
// ObjectInteractionSheetView.

import SwiftUI

/// Shared interactive object contents workspace backed by `CommerceInventoryStore`.
///
/// Unifies Build Studio's Content tab and Object Inspector's Contents section on a single
/// task-inventory mutation controller, script control surface, inventory picker, LSL editor,
/// and read-only contained notecard viewer.
struct ObjectContentsWorkspaceView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let localId: Int64
    let objectId: UUID?
    let objectTitle: String
    var canModifyObject: Bool = true
    var objectLocked: Bool = false
    var showsCopyAndWear: Bool = true
    var showsInlineStatusMessage: Bool = true
    var emptyStateMessage: String?
    var refreshToken: Int = 0
    var onItemsLoaded: (([ShoppingTaskItem]) -> Void)?
    var onStatusChanged: ((_ message: String, _ isError: Bool) -> Void)?

    @State private var items: [ShoppingTaskItem] = []
    @State private var isLoading = false
    @State private var actionBusy = false
    @State private var resetAllScriptsBusy = false
    @State private var scriptRunningStates: [UUID: Bool] = [:]
    @State private var scriptControlBusyIds: Set<UUID> = []
    @State private var statusMessage: String?

    @State private var showingAddInventoryPicker = false
    @State private var editingScriptTarget: LSLEditorTarget?
    @State private var readingContainedNotecard: ShoppingTaskItem?
    @State private var containedNotecardBody: String?
    @State private var containedNotecardLoading = false
    @State private var containedNotecardError: String?

    private var capabilities: LinkpointBaseCapabilities {
        commerceInventoryStore.baseCapabilities
    }

    private var canMutateTaskInventory: Bool {
        commerceInventoryStore.canMutateTaskInventory
    }

    private var gate: ContentsActionsPolicy.CapabilitiesGate {
        ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: commerceInventoryStore.hasActiveSession,
            canModifyObject: canModifyObject,
            objectLocked: objectLocked,
            capabilities: capabilities
        )
    }

    private var displayedItems: [ShoppingTaskItem] {
        if capabilities.taskInventory || capabilities.taskInventoryRead {
            return items
        }
        guard canMutateTaskInventory else { return items }
        return commerceInventoryStore.taskInventoryContents(localId: localId) ?? items
    }

    private var resolvedCapabilityNotice: String? {
        if !commerceInventoryStore.hasActiveSession || objectLocked || !canModifyObject {
            return gate.notice
        }
        if !canMutateTaskInventory && !capabilities.taskInventory && !capabilities.taskInventoryRead {
            return PendingBaseTaskInventoryGateway.pendingBaseNotice
        }
        return gate.notice
    }

    var body: some View {
        ContentsActionsView(
            items: displayedItems,
            copyBusy: actionBusy,
            statusMessage: showsInlineStatusMessage ? statusMessage : nil,
            onCopyToInventory: {
                handleCopyAllToInventory()
            },
            onCopyAndWear: {
                handleCopyAndWear()
            },
            onCopyItem: { item in
                handleCopySingleItem(item)
            },
            onRemoveItem: { item in
                handleRemoveItem(item)
            },
            isLoading: isLoading,
            canCopyItems: gate.canCopy,
            canAddItems: gate.canInsert,
            canCreateScript: gate.canCreateScript,
            canRemoveItems: gate.canRemove,
            canControlScripts: gate.canControlScripts,
            scriptRunningStates: scriptRunningStates,
            scriptControlBusyIds: scriptControlBusyIds,
            resetAllScriptsBusy: resetAllScriptsBusy,
            showsCopyAndWear: showsCopyAndWear,
            emptyStateMessage: emptyStateMessage,
            capabilityNotice: resolvedCapabilityNotice,
            onAddFromInventory: {
                showingAddInventoryPicker = true
            },
            onNewScript: {
                handleCreateNewScript()
            },
            onResetAllScripts: {
                handleResetAllScripts()
            },
            onOpenItem: { item in
                handleOpenTaskItem(item)
            },
            onToggleScriptRunning: { item, running in
                handleToggleScriptRunning(item, running: running)
            },
            onResetScript: { item in
                handleResetScript(item)
            }
        )
        .task(id: "\(localId)-\(refreshToken)") {
            await reloadContents(announceStatus: refreshToken > 0)
        }
        .sheet(item: $editingScriptTarget) { target in
            LSLEditorSheetView(target: target) {
                let editedItemId = target.itemId
                editingScriptTarget = nil
                Task { @MainActor in
                    await refreshSingleScriptRunningState(itemId: editedItemId)
                }
            }
        }
        .sheet(isPresented: $showingAddInventoryPicker) {
            ContentsInventoryItemPickerSheet(
                objectTitle: objectTitle,
                onSelect: { item in
                    showingAddInventoryPicker = false
                    handleAddInventoryItem(item)
                },
                onDismiss: {
                    showingAddInventoryPicker = false
                }
            )
        }
        .sheet(item: $readingContainedNotecard) { notecardItem in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if containedNotecardLoading {
                        AccessibleLoadingRow(ContentsActionsPolicy.loadingNotecardText)
                    } else if let containedNotecardError {
                        Text(containedNotecardError)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(theme.scheme.error.color)
                            .linkpointPoliteStatus(containedNotecardError)
                    } else {
                        Text(containedNotecardBody ?? "")
                            .linkpointFont(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .linkpointSheetChrome(
                title: notecardItem.name,
                dismissLabel: L10n.Common.close,
                dismissPlacement: .cancellationAction,
                onDismiss: { readingContainedNotecard = nil }
            )
        }
    }

    // MARK: - Status & Loading

    private func reportStatus(_ message: String, isError: Bool) {
        statusMessage = message
        onStatusChanged?(message, isError)
    }

    private func handleTaskInventoryResult(_ result: TaskInventoryActionResult) {
        switch result {
        case .succeeded(let message):
            reportStatus(message, isError: false)
        case .pendingBase(let message), .failed(let message):
            reportStatus(message, isError: true)
        case .noSession:
            reportStatus("Not connected to grid.", isError: true)
        }
    }

    @MainActor
    private func reloadContents(announceStatus: Bool) async {
        guard localId > 0 else {
            items = []
            onItemsLoaded?([])
            return
        }
        guard commerceInventoryStore.hasActiveSession else {
            items = []
            onItemsLoaded?([])
            if announceStatus {
                reportStatus("Connect to a simulator session to refresh object contents.", isError: true)
            }
            return
        }

        isLoading = true
        defer { isLoading = false }

        let loaded: [ShoppingTaskItem]?
        if capabilities.taskInventoryRead || capabilities.taskInventory {
            loaded = await commerceInventoryStore.loadTaskInventory(localId: localId)
        } else if commerceInventoryStore.taskInventoryCapabilityStatus == .available {
            commerceInventoryStore.requestTaskInventory(localId: localId)
            loaded = commerceInventoryStore.taskInventoryContents(localId: localId)
        } else if let objectId {
            loaded = await commerceInventoryStore.requestTaskInventory(objectId: objectId)
        } else {
            loaded = nil
        }

        if let loaded {
            items = loaded
            onItemsLoaded?(loaded)
            if announceStatus {
                let countLabel = loaded.count == 1 ? "1 item" : "\(loaded.count) items"
                reportStatus("Loaded \(countLabel) from \(objectTitle).", isError: false)
            }
            await refreshAllScriptRunningStates(for: loaded)
        } else {
            items = []
            onItemsLoaded?([])
            if announceStatus {
                reportStatus("Viewing and editing object contents is not available in this build yet.", isError: true)
            }
        }
    }

    @MainActor
    private func refreshAllScriptRunningStates(for loadedItems: [ShoppingTaskItem]) async {
        guard commerceInventoryStore.hasActiveSession, capabilities.scriptControl else { return }
        let scripts = ContentsActionsPolicy.scriptItems(in: loadedItems)
        var updated = scriptRunningStates
        for script in scripts {
            if let running = await commerceInventoryStore.requestScriptRunning(
                localId: localId,
                itemId: script.itemId
            ) {
                updated[script.itemId] = running
            }
        }
        scriptRunningStates = updated
    }

    @MainActor
    private func refreshSingleScriptRunningState(itemId: UUID) async {
        guard commerceInventoryStore.hasActiveSession, capabilities.scriptControl else { return }
        if let running = await commerceInventoryStore.requestScriptRunning(
            localId: localId,
            itemId: itemId
        ) {
            scriptRunningStates[itemId] = running
        }
    }

    // MARK: - Task Inventory Mutations

    private func handleCopyAllToInventory() {
        guard gate.canCopy else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Copying object contents to Inventory is not available in this build yet.",
                isError: true
            )
            return
        }
        if capabilities.taskInventory || capabilities.taskInventoryCopy {
            guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
                reportStatus("Inventory root folder is not loaded yet.", isError: true)
                return
            }
            let ids = displayedItems.map(\.itemId)
            guard !ids.isEmpty else {
                reportStatus("No task inventory items to copy.", isError: true)
                return
            }
            actionBusy = true
            Task { @MainActor in
                let ok = await commerceInventoryStore.copyTaskInventory(
                    localId: localId,
                    destinationFolderId: rootId,
                    itemIds: ids
                )
                actionBusy = false
                reportStatus(
                    ok
                        ? "Copied \(ids.count) \(ids.count == 1 ? "item" : "items") to Inventory."
                        : "Could not copy contents from \(objectTitle).",
                    isError: !ok
                )
            }
        } else {
            handleTaskInventoryResult(
                commerceInventoryStore.copyTaskInventoryToInventory(localId: localId)
            )
        }
    }

    private func handleCopyAndWear() {
        guard gate.canCopy else {
            reportStatus(
                resolvedCapabilityNotice ?? "Copy & Wear is not available in this build yet.",
                isError: true
            )
            return
        }
        if capabilities.taskInventory || capabilities.taskInventoryCopy {
            let ids = displayedItems.map(\.itemId)
            guard !ids.isEmpty else {
                reportStatus("No task inventory items to copy and wear.", isError: true)
                return
            }
            actionBusy = true
            Task { @MainActor in
                let ok = await commerceInventoryStore.copyAndWearTaskInventory(
                    localId: localId,
                    objectName: objectTitle,
                    itemIds: ids
                )
                actionBusy = false
                reportStatus(
                    ok
                        ? "Copied and wore items from \(objectTitle)."
                        : "Could not copy and wear items from \(objectTitle).",
                    isError: !ok
                )
            }
        } else {
            handleTaskInventoryResult(
                commerceInventoryStore.copyTaskInventoryAndWear(localId: localId)
            )
        }
    }

    private func handleCopySingleItem(_ item: ShoppingTaskItem) {
        guard gate.canCopy else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Copying \(item.name) to Inventory is not available in this build yet.",
                isError: true
            )
            return
        }
        if capabilities.taskInventory || capabilities.taskInventoryCopy {
            guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
                reportStatus("Inventory root folder is not loaded yet.", isError: true)
                return
            }
            actionBusy = true
            Task { @MainActor in
                let ok = await commerceInventoryStore.copyTaskInventory(
                    localId: localId,
                    destinationFolderId: rootId,
                    itemIds: [item.itemId]
                )
                actionBusy = false
                reportStatus(
                    ok
                        ? "Copied \"\(item.name)\" to Inventory."
                        : "Could not copy \"\(item.name)\".",
                    isError: !ok
                )
            }
        } else {
            handleTaskInventoryResult(
                commerceInventoryStore.copyTaskInventoryItem(localId: localId, item: item)
            )
        }
    }

    private func handleRemoveItem(_ item: ShoppingTaskItem) {
        guard gate.canRemove else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Removing \(item.name) from object contents is not available in this build yet.",
                isError: true
            )
            return
        }
        if capabilities.taskInventory || capabilities.taskInventoryRemove {
            actionBusy = true
            Task { @MainActor in
                let removed = await commerceInventoryStore.removeTaskInventoryItem(
                    localId: localId,
                    itemId: item.itemId
                )
                actionBusy = false
                if removed {
                    items.removeAll { $0.itemId == item.itemId }
                    scriptRunningStates.removeValue(forKey: item.itemId)
                    onItemsLoaded?(items)
                    reportStatus("Removed \"\(item.name)\" from \(objectTitle).", isError: false)
                } else {
                    reportStatus("Could not remove \"\(item.name)\".", isError: true)
                }
            }
        } else {
            handleTaskInventoryResult(
                commerceInventoryStore.removeTaskInventoryItem(localId: localId, item: item)
            )
        }
    }

    private func handleAddInventoryItem(_ item: InventoryItemInfo) {
        guard gate.canInsert else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Adding items to object contents is not available in this build yet.",
                isError: true
            )
            return
        }
        actionBusy = true
        Task { @MainActor in
            let inserted = await commerceInventoryStore.insertTaskInventoryItem(
                localId: localId,
                itemId: item.id
            )
            if inserted {
                let refreshed = await commerceInventoryStore.loadTaskInventory(localId: localId) ?? items
                items = refreshed
                onItemsLoaded?(refreshed)
                await refreshAllScriptRunningStates(for: refreshed)
                reportStatus("Added \"\(item.name)\" to \(objectTitle).", isError: false)
            } else {
                reportStatus("Could not add \"\(item.name)\" to \(objectTitle).", isError: true)
            }
            actionBusy = false
        }
    }

    private func handleCreateNewScript() {
        guard gate.canCreateScript else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Creating scripts inside object contents is not available in this build yet.",
                isError: true
            )
            return
        }
        let existingIds = Set(displayedItems.map(\.itemId))
        actionBusy = true
        Task { @MainActor in
            let created = await commerceInventoryStore.createTaskScript(localId: localId)
            if created {
                let refreshed = await commerceInventoryStore.loadTaskInventory(localId: localId) ?? []
                items = refreshed
                onItemsLoaded?(refreshed)
                await refreshAllScriptRunningStates(for: refreshed)
                reportStatus("Created a new script in \(objectTitle).", isError: false)
                if let newScript = refreshed.first(where: { $0.isScript && !existingIds.contains($0.itemId) })
                    ?? refreshed.last(where: \.isScript) {
                    editingScriptTarget = .objectScript(
                        localId: localId,
                        objectName: objectTitle,
                        item: newScript,
                        objectId: objectId
                    )
                }
            } else {
                reportStatus("Could not create a new script in \(objectTitle).", isError: true)
            }
            actionBusy = false
        }
    }

    // MARK: - Script Control & Item Viewers

    private func handleToggleScriptRunning(_ item: ShoppingTaskItem, running: Bool) {
        guard gate.canControlScripts, item.canModify else {
            reportStatus(
                resolvedCapabilityNotice
                    ?? "Changing script running state is not available for \"\(item.name)\".",
                isError: true
            )
            return
        }
        let previousState = scriptRunningStates[item.itemId] ?? true
        scriptRunningStates[item.itemId] = running
        scriptControlBusyIds.insert(item.itemId)
        Task { @MainActor in
            let updated = await commerceInventoryStore.setScriptRunning(
                localId: localId,
                itemId: item.itemId,
                running: running
            )
            scriptControlBusyIds.remove(item.itemId)
            if !updated {
                scriptRunningStates[item.itemId] = previousState
            } else if let confirmed = await commerceInventoryStore.requestScriptRunning(
                localId: localId,
                itemId: item.itemId
            ) {
                scriptRunningStates[item.itemId] = confirmed
            }
            let outcome = ContentsActionsPolicy.scriptRunningStatus(
                name: item.name,
                running: running,
                succeeded: updated
            )
            reportStatus(outcome.message, isError: outcome.isError)
        }
    }

    private func handleResetScript(_ item: ShoppingTaskItem) {
        guard gate.canControlScripts, item.canModify else {
            reportStatus(
                resolvedCapabilityNotice ?? "Resetting \"\(item.name)\" is not available.",
                isError: true
            )
            return
        }
        scriptControlBusyIds.insert(item.itemId)
        Task { @MainActor in
            let reset = await commerceInventoryStore.resetScript(
                localId: localId,
                itemId: item.itemId
            )
            scriptControlBusyIds.remove(item.itemId)
            if reset {
                await refreshSingleScriptRunningState(itemId: item.itemId)
            }
            let outcome = ContentsActionsPolicy.resetSingleScriptStatus(
                name: item.name,
                succeeded: reset
            )
            reportStatus(outcome.message, isError: outcome.isError)
        }
    }

    private func handleResetAllScripts() {
        guard gate.canControlScripts else {
            reportStatus(
                resolvedCapabilityNotice ?? "Resetting scripts is not available in this build yet.",
                isError: true
            )
            return
        }
        let modifiableScripts = ContentsActionsPolicy.scriptItems(in: displayedItems).filter(\.canModify)
        guard !modifiableScripts.isEmpty else {
            let outcome = ContentsActionsPolicy.resetScriptsSummary(resetCount: 0, totalCount: 0)
            reportStatus(outcome.message, isError: outcome.isError)
            return
        }
        resetAllScriptsBusy = true
        Task { @MainActor in
            var resetCount = 0
            for script in modifiableScripts {
                let reset = await commerceInventoryStore.resetScript(
                    localId: localId,
                    itemId: script.itemId
                )
                if reset {
                    resetCount += 1
                }
            }
            resetAllScriptsBusy = false
            await refreshAllScriptRunningStates(for: modifiableScripts)
            let outcome = ContentsActionsPolicy.resetScriptsSummary(
                resetCount: resetCount,
                totalCount: modifiableScripts.count
            )
            reportStatus(outcome.message, isError: outcome.isError)
        }
    }

    private func handleOpenTaskItem(_ item: ShoppingTaskItem) {
        if item.isScript {
            editingScriptTarget = .objectScript(
                localId: localId,
                objectName: objectTitle,
                item: item,
                objectId: objectId
            )
            return
        }
        if item.isNotecard {
            readingContainedNotecard = item
            containedNotecardBody = nil
            containedNotecardError = nil
            guard let assetId = item.assetId else {
                containedNotecardLoading = false
                containedNotecardError = "This contained notecard has no readable asset ID."
                return
            }
            containedNotecardLoading = true
            commerceInventoryStore.fetchNotecardText(assetId: assetId) { body, error in
                Task { @MainActor in
                    containedNotecardLoading = false
                    if let error {
                        containedNotecardError = error.localizedDescription
                    } else {
                        containedNotecardBody = body ?? ""
                    }
                }
            }
        }
    }
}

/// Compact picker sheet for selecting an inventory item to insert into a rezzed object's contents.
struct ContentsInventoryItemPickerSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    let objectTitle: String
    let onSelect: (InventoryItemInfo) -> Void
    let onDismiss: () -> Void

    @State private var searchQuery = ""

    private var matchingItems: [InventoryItemInfo] {
        let allItems = commerceInventoryStore.inventorySnapshot.items.values.flatMap { $0 }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = trimmed.isEmpty
            ? allItems
            : allItems.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if matchingItems.isEmpty {
                Text(L10n.Shell.Ui.noMatchingInventoryItems.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matchingItems) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: ObjectBuySheetLogic.taskItemSymbol(assetType: item.assetType))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(
                                    ContentsInventoryPickerLabels
                                        .typeLabel(
                                            assetType: item.assetType,
                                            labels: AssetTypeLabels
                                                .localized(in: locale)
                                        )
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .linkpointFont(.body)
                                    .lineLimit(1)
                                Text(ContentsInventoryPickerLabels.typeLabel(
                                    assetType: item.assetType,
                                    labels: AssetTypeLabels.localized(in: locale)
                                ))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("contents_picker_item")
                }
            }
        }
        .linkpointFormSurface()
        .searchable(text: $searchQuery, prompt: ContentsActionsPolicy.searchInventoryPrompt)
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.addToObject.formatted(in: locale, ["name": objectTitle]),
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
    }
}
