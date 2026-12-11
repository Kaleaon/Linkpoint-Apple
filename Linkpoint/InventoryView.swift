// Linkpoint for iOS — inventory workspace (Android PR #15 mirror,
// cycle 83; PR #22 load-failure retry mirror, cycle 179).
//
// The trunk's InventoryScreen (InfoScreens.kt, PR #15) as a
// SwiftUI workspace in iOS parameters: a NavigationStack list of
// the current folder's children (or the global search across all
// loaded folders and items), tap = primary action (landmark
// teleport confirm / notecard reader / action sheet), long-press
// or ••• = the same action sheet, plus create / rename / move /
// trash / delete dialogs. The bridge owns the snapshot and the
// verbs; this view only renders them and calls the verbs.
//
// What is NOT here, and why (see docs/INVENTORY-MUTATIONS-IOS.md):
// - Empty Trash: the base has no purge verb (BF-83-1) — no row,
//   no dialog, no fake success. The capabilities still compute
//   canEmptyTrashWithConfirm; the row returns when the base lands
//   the verb.
// - Wear / Attach / Rez in World / Activate Gesture: the base has
//   no attachInventoryItem / rezInventoryItem / activateGesture
//   (BF-83-6, O83-1). Play Gesture IS here — it rides the
//   existing bridge playGesture(itemId:) (U-60 v2 player).
// - Folder contents arrive on demand: the view fetches the
//   current folder the first time it is opened, exactly as the
//   trunk's LaunchedEffect(current) does; the path is trimmed
//   when a parent is moved or deleted.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import SwiftUI

/// The inventory workspace: folder navigation, global search, and
/// the organisation actions for one folder or item at a time.
struct InventoryView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @State private var path: [UUID] = []
    @State private var filterQuery = ""
    // Mirror cycle 140: the active filter tab — in-memory view
    // state only (the pc keeps it in a panel field too, never
    // persisted). The tab filter composes AFTER the text search,
    // exactly as the pc composes filterInventoryTreeByTab(
    // filterInventoryTree(tree, query), tab, favourites).
    @State private var filterTab: InventoryFilterTab = .all
    @State private var error: String?
    @State private var loading = false
    @State private var mutationBusy = false
    // Mirror cycle 179 (Android PR #22): a failed folder load
    // offers Retry — the fetch effect re-runs on attempt bump,
    // exactly as the trunk's inventoryLoadAttempt does.
    @State private var inventoryLoadAttempt = 0
    @State private var canRetryInventoryLoad = false
    // Mirror cycle 463 (#117B): Refresh bypasses the loaded
    // guard (Android forceRefreshNonce / lastHandledRefreshNonce).
    @State private var forceRefreshNonce = 0
    @State private var lastHandledRefreshNonce = 0

    // Organisation & item action sheets / dialogs.
    @State private var activeSheetTarget: InventoryTarget?
    @State private var createFolderParentId: UUID?
    @State private var newFolderName = ""
    @State private var renamingTarget: InventoryTarget?
    @State private var renameText = ""
    @State private var movingTarget: InventoryTarget?
    @State private var moveSearchQuery = ""
    @State private var confirmPermanentDelete: InventoryTarget?
    // Primary tap modals: landmark teleport confirmation and the
    // notecard UTF-8 reader.
    @State private var confirmLandmarkTeleport: InventoryItemInfo?
    @State private var readingNotecard: InventoryItemInfo?
    @State private var notecardBody: String?
    @State private var notecardLoading = false
    @State private var notecardError: String?
    @State private var notecardReloadNonce = 0
    // Mirror cycle 342: texture preview modal (primary tap on a
    // texture item) and the create/edit notecard editor.
    @State private var previewingTexture: InventoryItemInfo?
    @State private var notecardEditorMode: NotecardEditMode?

    private var snapshot: InventorySnapshot { bridge.inventorySnapshot }

    private var current: UUID? { path.last ?? snapshot.rootId }

    private var currentFolder: InventoryFolderInfo? {
        current.flatMap { snapshot.folders[$0] }
    }

    private var trashId: UUID? { snapshot.trashFolderId() }

    private var isTrash: Bool {
        guard let current else { return false }
        return currentFolder?.typeDefault == 14 || (trashId != nil && current == trashId)
    }

    private var visible: InventoryVisibleEntries {
        guard let current else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        return filterVisibleEntries(
            InventoryActionLogic.resolveVisibleEntries(
                state: snapshot, currentFolderId: current, query: filterQuery),
            state: snapshot, tab: filterTab,
            favouriteIds: bridge.inventoryFavouriteIds)
    }

    private var isLoaded: Bool {
        guard let current else { return false }
        return (visible.isGlobalSearch || snapshot.loaded.contains(current)) && !loading && error == nil
    }

    private var renameAlertTitle: String {
        if case .folder = renamingTarget { return "Rename Folder" }
        return "Rename Item"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerRow
                if bridge.unpackProgress != .idle {
                    InventoryUnpackStatusBanner(
                        state: bridge.unpackProgress,
                        onDismiss: { bridge.dismissUnpackProgress() },
                        onDeleteBox: { bridge.deleteUnpackedBox(localId: $0) })
                }
                InventoryWearablesNoticeBanner(controller: bridge.wearablesController)
                searchField
                filterTabRow
                if let error {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if canRetryInventoryLoad {
                            Button("Retry") { inventoryLoadAttempt += 1 }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("inventory_retry_load")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                if visible.folders.isEmpty && visible.items.isEmpty && !loading && error == nil {
                    emptyState
                } else {
                    entryList
                }
            }
            .navigationTitle(visible.isGlobalSearch ? "Search Results" : (currentFolder?.name ?? "Inventory"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { bridge.refreshInventorySnapshot() }
        .task(id: "\(current?.uuidString ?? "none")-\(inventoryLoadAttempt)-\(forceRefreshNonce)") { fetchCurrentIfNeeded() }
        .task(id: "\(readingNotecard?.id.uuidString ?? "none")-\(notecardReloadNonce)") {
            await loadNotecardIfNeeded()
        }
        .onChange(of: bridge.inventorySnapshot) { _, snap in
            // Keep the navigation path valid if a parent folder
            // was moved or deleted (trunk LaunchedEffect).
            let validPrefix = Array(path.prefix(while: { snap.folders[$0] != nil }))
            if validPrefix.count != path.count {
                path = validPrefix
            }
        }
        .sheet(item: $activeSheetTarget) { target in
            InventoryActionSheetView(
                target: target,
                snapshot: snapshot,
                onPrimaryLandmarkTeleport: { item in
                    activeSheetTarget = nil
                    confirmLandmarkTeleport = item
                },
                onPrimaryReadNotecard: { item in
                    activeSheetTarget = nil
                    notecardReloadNonce = 0
                    readingNotecard = item
                },
                onCreateSubfolder: { parentId in
                    activeSheetTarget = nil
                    newFolderName = ""
                    createFolderParentId = parentId
                },
                onRename: { target in
                    activeSheetTarget = nil
                    renameText = target.name
                    renamingTarget = target
                },
                onMove: { target in
                    activeSheetTarget = nil
                    moveSearchQuery = ""
                    movingTarget = target
                },
                onMoveToTrash: { target in
                    activeSheetTarget = nil
                    runMutation("move to Trash") { done in
                        switch target {
                        case .folder(let folder):
                            bridge.trashInventoryFolder(folderId: folder.id, completion: done)
                        case .item(let item):
                            bridge.trashInventoryItem(itemId: item.id, completion: done)
                        }
                    }
                },
                onDeletePermanentlyRequest: { target in
                    activeSheetTarget = nil
                    confirmPermanentDelete = target
                },
                onToggleFavourite: { item in
                    activeSheetTarget = nil
                    bridge.toggleInventoryFavourite(itemId: item.id)
                },
                onEditNotecard: { item in
                    activeSheetTarget = nil
                    if let assetId = item.assetId {
                        Task {
                            let existing = await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
                                bridge.fetchNotecardText(assetId: assetId) { body, _ in
                                    continuation.resume(returning: body ?? "")
                                }
                            }
                            notecardEditorMode = .edit(item: item, initialText: existing)
                        }
                    } else {
                        notecardEditorMode = .edit(item: item, initialText: "")
                    }
                },
                onUnpackBox: { item in
                    activeSheetTarget = nil
                    bridge.unpackBoxItem(item: item)
                },
                onWear: { item in
                    activeSheetTarget = nil
                    Task { _ = await bridge.wearablesController.wearItem(item) }
                },
                onTakeOff: { item in
                    activeSheetTarget = nil
                    Task { _ = await bridge.wearablesController.takeOffOrDetachItem(item) }
                },
                onAttach: { item in
                    activeSheetTarget = nil
                    Task { _ = await bridge.wearablesController.attachItem(item) }
                },
                onDetach: { item in
                    activeSheetTarget = nil
                    Task { _ = await bridge.wearablesController.takeOffOrDetachItem(item) }
                },
                onRezInWorld: { item in
                    activeSheetTarget = nil
                    bridge.rezInventoryItemInWorld(item: item)
                })
        }
        .sheet(item: $movingTarget) { target in
            InventoryMovePickerView(
                target: target,
                snapshot: snapshot,
                searchQuery: $moveSearchQuery,
                onPick: { dest in
                    movingTarget = nil
                    runMutation("move") { done in
                        switch target {
                        case .folder(let folder):
                            bridge.moveInventoryFolder(folderId: folder.id, newParentId: dest.id, completion: done)
                        case .item(let item):
                            bridge.moveInventoryItem(itemId: item.id, newFolderId: dest.id, completion: done)
                        }
                    }
                },
                onCancel: { movingTarget = nil })
        }
        .alert("New Folder", isPresented: Binding(
            get: { createFolderParentId != nil },
            set: { if !$0 { createFolderParentId = nil } })) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                guard let parentId = createFolderParentId else { return }
                let name = newFolderName
                createFolderParentId = nil
                runMutation("create folder") { done in
                    bridge.createInventoryFolder(parentId: parentId, name: name, completion: done)
                }
            }
            .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) { createFolderParentId = nil }
        } message: {
            if let parentId = createFolderParentId {
                Text("Inside: \(snapshot.folders[parentId]?.name ?? "Inventory")")
            }
        }
        .alert(
            renameAlertTitle,
            isPresented: Binding(
                get: { renamingTarget != nil },
                set: { if !$0 { renamingTarget = nil } })
        ) {
            TextField("New name", text: $renameText)
            Button("Save") {
                guard let target = renamingTarget else { return }
                let name = renameText
                renamingTarget = nil
                runMutation("rename") { done in
                    switch target {
                    case .folder(let folder):
                        bridge.renameInventoryFolder(folderId: folder.id, newName: name, completion: done)
                    case .item(let item):
                        bridge.renameInventoryItem(itemId: item.id, newName: name, completion: done)
                    }
                }
            }
            .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) { renamingTarget = nil }
        }
        .alert("Delete Permanently?", isPresented: Binding(
            get: { confirmPermanentDelete != nil },
            set: { if !$0 { confirmPermanentDelete = nil } })) {
            Button("Delete Permanently", role: .destructive) {
                guard let target = confirmPermanentDelete else { return }
                confirmPermanentDelete = nil
                runMutation("delete") { done in
                    switch target {
                    case .folder(let folder):
                        bridge.removeInventoryFolder(folderId: folder.id, completion: done)
                    case .item(let item):
                        bridge.removeInventoryItem(itemId: item.id, completion: done)
                    }
                }
            }
            Button("Cancel", role: .cancel) { confirmPermanentDelete = nil }
        } message: {
            if let target = confirmPermanentDelete {
                Text("Permanently delete \"\(target.name)\"? This cannot be undone.")
            }
        }
        .alert("Teleport to Landmark?", isPresented: Binding(
            get: { confirmLandmarkTeleport != nil },
            set: { if !$0 { confirmLandmarkTeleport = nil } })) {
            Button("Teleport") {
                guard let landmark = confirmLandmarkTeleport else { return }
                confirmLandmarkTeleport = nil
                bridge.teleportToLandmark(id: landmark.id.uuidString)
            }
            .disabled(confirmLandmarkTeleport?.assetId == nil)
            Button("Cancel", role: .cancel) { confirmLandmarkTeleport = nil }
        } message: {
            if let landmark = confirmLandmarkTeleport {
                if landmark.assetId == nil {
                    Text("This landmark has no destination asset ID.")
                } else if !landmark.description.isEmpty {
                    Text(landmark.description)
                } else {
                    Text("Confirm to start teleporting to this landmark.")
                }
            }
        }
        .sheet(item: $readingNotecard) { notecard in
            InventoryNotecardReaderView(
                notecard: notecard,
                bodyText: notecardBody,
                loading: notecardLoading,
                error: notecardError,
                onRetry: { notecardReloadNonce += 1 },
                onEdit: {
                    let currentBody = notecardBody ?? ""
                    guard let card = readingNotecard else { return }
                    readingNotecard = nil
                    notecardEditorMode = .edit(item: card, initialText: currentBody)
                },
                onOpenSlurl: { dest in
                    readingNotecard = nil
                    bridge.queueTeleportPrompt(dest)
                },
                onClose: { readingNotecard = nil })
        }
        .sheet(item: $previewingTexture) { item in
            InventoryTexturePreviewView(item: item, loadImage: { _ in
                // D342.3: no J2K fetch source on iOS yet.
                .failure(TexturePreviewLoadError.noFetchSource)
            }, onDismiss: { previewingTexture = nil })
        }
        .sheet(item: $notecardEditorMode) { mode in
            NotecardEditorView(
                mode: mode,
                onSave: { title, body in
                    switch mode {
                    case .create(let folderId):
                        try await bridge.createNotecard(folderId: folderId, name: title, body: body)
                    case .edit(let item, _):
                        try await bridge.saveNotecardText(item: item, body: body)
                    }
                },
                onSaved: { _ in notecardEditorMode = nil },
                onDismiss: { notecardEditorMode = nil })
        }
    }

    // MARK: - Header, search, list

    private var headerRow: some View {
        HStack {
            if !path.isEmpty && !visible.isGlobalSearch {
                Button {
                    path.removeLast()
                } label: {
                    Image(systemName: "chevron.backward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Up")
            }
            if loading || mutationBusy {
                ProgressView()
                    .padding(.trailing, 8)
                    .accessibilityLabel("Loading inventory")
            }
            Spacer()
            if InventoryRefreshPolicy.showRefreshButton(isGlobalSearch: visible.isGlobalSearch) {
                Button {
                    forceRefreshNonce += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!InventoryRefreshPolicy.refreshEnabled(
                    loading: loading, mutationBusy: mutationBusy))
                .accessibilityLabel("Refresh folder")
                .accessibilityIdentifier("inventory_refresh")
            }
            if !isTrash {
                Button {
                    newFolderName = ""
                    createFolderParentId = current
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("New Folder")
                .accessibilityIdentifier("inventory_new_folder")
            }
        }
        .padding(.horizontal, 8)
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search loaded folders & items…", text: $filterQuery)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !filterQuery.isEmpty {
                Button {
                    filterQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    /// The filter-tab row — the iOS form of the pc's
    /// JToggleButton tab row: a horizontally scrolling pill row
    /// (the 8 tabs never fit a phone width side by side), one
    /// tap switches the tab and re-renders the list. The
    /// selected tab is a filled accent pill; the rest are
    /// bordered. 44 pt touch floor throughout.
    private var filterTabRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(InventoryFilterTab.allCases) { tab in
                    Button {
                        filterTab = tab
                    } label: {
                        Text(tab.label)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .background(
                                filterTab == tab ? Color.accentColor : Color.secondary.opacity(0.12),
                                in: Capsule())
                            .foregroundStyle(filterTab == tab ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Filter: \(tab.label)")
                    .accessibilityAddTraits(filterTab == tab ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 4)
    }

    private var emptyState: some View {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let message: String
        if filterTab != .all {
            message = q.isEmpty
                ? "No \(filterTab.label) items here."
                : "No \(filterTab.label) items match \"\(q)\"."
        } else {
            message = q.isEmpty ? "This folder is empty." : "No loaded folders or items match \"\(q)\"."
        }
        return VStack(spacing: 8) {
            Spacer()
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }

    private var entryList: some View {
        List {
            ForEach(visible.folders) { folder in
                InventoryFolderRow(
                    folder: folder,
                    snapshot: snapshot,
                    showLocation: visible.isGlobalSearch,
                    onOpen: {
                        if visible.isGlobalSearch {
                            path = snapshot.navigationPathTo(folder.id)
                            filterQuery = ""
                        } else {
                            path.append(folder.id)
                        }
                    },
                    onOpenActions: { activeSheetTarget = .folder(folder) })
            }
            ForEach(visible.items) { item in
                InventoryItemRow(
                    item: item,
                    snapshot: snapshot,
                    showLocation: visible.isGlobalSearch,
                    isFavourite: bridge.isInventoryFavourite(itemId: item.id),
                    onPrimaryTap: { handlePrimaryItemTap(item) },
                    onOpenActions: { activeSheetTarget = .item(item) })
            }
        }
        .listStyle(.plain)
        .refreshable {
            await refreshCurrentFolder()
        }
    }

    // MARK: - Behaviour

    private func handlePrimaryItemTap(_ item: InventoryItemInfo) {
        switch InventoryActionLogic.primaryTapDecision(item) {
        case .openLandmarkTeleportConfirm:
            confirmLandmarkTeleport = item
        case .openNotecardReader:
            notecardReloadNonce = 0
            readingNotecard = item
        case .openTexturePreview:
            previewingTexture = item
        case .openActionSheet:
            activeSheetTarget = .item(item)
        }
    }

    /// Runs a mutation through the bridge, showing the busy
    /// indicator while it is in flight and the error (live region)
    /// when it fails. The snapshot re-reads on success — the
    /// trunk's local-model update is the base's job (U-22), not
    /// the view's. A mutation clears the load-retry offer (the
    /// trunk clears canRetryInventoryLoad on mutation start —
    /// PR #22, cycle 179): a mutation error is not a load
    /// failure, so Retry must not re-fetch the folder.
    private func runMutation(_ actionLabel: String, _ work: @escaping (@escaping (Error?) -> Void) -> Void) {
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        work { err in
            Task { @MainActor in
                mutationBusy = false
                if let err {
                    error = err.localizedDescription
                } else {
                    bridge.refreshInventorySnapshot()
                }
            }
        }
    }

    /// Fetches the current folder the first time it is opened
    /// (the trunk's LaunchedEffect(current, inventoryLoadAttempt)
    /// — PR #22, cycle 179). On failure the error stays up with
    /// a Retry button; a retry bumps inventoryLoadAttempt and
    /// re-runs this effect. A result that arrives after the
    /// effect was superseded (folder changed, or a retry
    /// started) is dropped instead of painting a stale error —
    /// the trunk rethrows CancellationException here for the
    /// same reason.
    private func fetchCurrentIfNeeded() {
        let isForcedRefresh = forceRefreshNonce != lastHandledRefreshNonce
        if isForcedRefresh { lastHandledRefreshNonce = forceRefreshNonce }
        guard let current, !loading,
              InventoryRefreshPolicy.shouldFetch(
                loaded: snapshot.loaded.contains(current),
                isForcedRefresh: isForcedRefresh) else { return }
        loading = true
        error = nil
        canRetryInventoryLoad = false
        let folderId = current
        let attempt = inventoryLoadAttempt
        bridge.fetchInventoryFolder(id: current) { err in
            Task { @MainActor in
                guard folderId == self.current, attempt == self.inventoryLoadAttempt else { return }
                loading = false
                if let err {
                    error = err.localizedDescription
                    canRetryInventoryLoad = true
                } else {
                    bridge.refreshInventorySnapshot()
                }
            }
        }
    }

    private func refreshCurrentFolder() async {
        guard let current else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.fetchInventoryFolder(id: current) { _ in
                Task { @MainActor in
                    bridge.refreshInventorySnapshot()
                    continuation.resume()
                }
            }
        }
    }

    private func loadNotecardIfNeeded() async {
        guard let card = readingNotecard, let assetId = card.assetId else {
            notecardBody = nil
            notecardError = readingNotecard == nil ? nil : "This notecard has no readable asset ID."
            return
        }
        notecardLoading = true
        notecardError = nil
        notecardBody = nil
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bridge.fetchNotecardText(assetId: assetId) { body, err in
                Task { @MainActor in
                    notecardLoading = false
                    if let err {
                        notecardError = err.localizedDescription
                    } else {
                        notecardBody = body
                    }
                    continuation.resume()
                }
            }
        }
    }
}

// MARK: - Rows

private struct InventoryFolderRow: View {
    let folder: InventoryFolderInfo
    let snapshot: InventorySnapshot
    let showLocation: Bool
    let onOpen: () -> Void
    let onOpenActions: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .lineLimit(1)
                if showLocation, let parentId = folder.parentId {
                    Text(snapshot.folderBreadcrumb(parentId))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                onOpenActions()
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Folder actions")
            .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onLongPressGesture(perform: onOpenActions)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Folder, \(folder.name)")
        .accessibilityAddTraits(.isButton)
    }
}

private struct InventoryItemRow: View {
    let item: InventoryItemInfo
    let snapshot: InventorySnapshot
    let showLocation: Bool
    /// Mirror cycle 140: starred items carry the pc's "★ "
    /// prefix on the row name, exactly as the pc's cell
    /// renderer prefixes `inventoryItemLine`.
    let isFavourite: Bool
    let onPrimaryTap: () -> Void
    let onOpenActions: () -> Void

    private var subtitle: String {
        var parts = [InventoryActionLogic.assetTypeLabel(item.assetType)]
        if showLocation {
            parts.append(snapshot.folderBreadcrumb(item.parentId))
        }
        if !item.description.isEmpty {
            parts.append(item.description)
        }
        return parts.joined(separator: " · ")
    }

    private var leadingIcon: String? {
        switch item.assetType {
        case InventoryActionLogic.assetLandmark: return "mappin"
        case InventoryActionLogic.assetNotecard: return "doc.text"
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if let icon = leadingIcon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text((isFavourite ? "★ " : "") + item.name)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                onOpenActions()
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Item actions")
            .buttonStyle(.plain)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPrimaryTap)
        .onLongPressGesture(perform: onOpenActions)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(InventoryActionLogic.assetTypeLabel(item.assetType)), \(item.name)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Action sheet (trunk ModalBottomSheet, iOS .sheet)

/// The long-press / ••• action list for one folder or item.
/// Rows follow the trunk's sheet order and the capabilities the
/// trunk computes; rows the base cannot serve are omitted, never
/// faked (Empty Trash — BF-83-1; Wear / Attach / Rez / Activate
/// — BF-83-6).
private struct InventoryActionSheetView: View {
    @EnvironmentObject private var bridge: SessionBridge
    let target: InventoryTarget
    let snapshot: InventorySnapshot
    let onPrimaryLandmarkTeleport: (InventoryItemInfo) -> Void
    let onPrimaryReadNotecard: (InventoryItemInfo) -> Void
    let onCreateSubfolder: (UUID) -> Void
    let onRename: (InventoryTarget) -> Void
    let onMove: (InventoryTarget) -> Void
    let onMoveToTrash: (InventoryTarget) -> Void
    let onDeletePermanentlyRequest: (InventoryTarget) -> Void
    /// Mirror cycle 140: star / unstar one item (the pc's
    /// "★ Favourite" button, as an action-sheet row on iOS).
    let onToggleFavourite: (InventoryItemInfo) -> Void
    /// Mirror cycle 342: edit this notecard (Android's "Edit
    /// Notecard" sheet row) and unpack a boxed object (Android's
    /// "Unpack Box (Rez & Copy Contents)" row, assetType 6 only).
    let onEditNotecard: (InventoryItemInfo) -> Void
    let onUnpackBox: (InventoryItemInfo) -> Void
    let onWear: (InventoryItemInfo) -> Void
    let onTakeOff: (InventoryItemInfo) -> Void
    let onAttach: (InventoryItemInfo) -> Void
    let onDetach: (InventoryItemInfo) -> Void
    /// Mirror cycle 463 (#117B): Rez in World row.
    let onRezInWorld: (InventoryItemInfo) -> Void

    @Environment(\.dismiss) private var dismiss

    private var caps: InventoryActionCapabilities {
        InventoryActionLogic.capabilitiesFor(state: snapshot, target: target)
    }

    private var meta: String {
        switch target {
        case .folder(let folder):
            let kind = caps.isProtectedSystemFolder ? "System folder" : "Folder"
            return "\(kind) · \(snapshot.folderBreadcrumb(folder.id))"
        case .item(let item):
            return "\(InventoryActionLogic.assetTypeLabel(item.assetType)) · \(snapshot.folderBreadcrumb(item.parentId))"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(minHeight: 44)
                }
                Section {
                    if case .item(let item) = target {
                        // Mirror cycle 140: the pc's "★ Favourite"
                        // button. The label flips with the state,
                        // like the pc's status line ("Favourited
                        // X." / "Removed X from favourites.").
                        Button {
                            onToggleFavourite(item)
                        } label: {
                            Label(
                                bridge.isInventoryFavourite(itemId: item.id)
                                    ? "Remove from Favourites" : "Favourite",
                                systemImage: bridge.isInventoryFavourite(itemId: item.id)
                                    ? "star.slash" : "star")
                        }
                        let wearableSpec = InventoryWearableActionSpec.evaluate(
                            item: item,
                            snapshot: snapshot,
                            worn: bridge.wearablesController.wornSorted)
                        if wearableSpec.showsWearRow {
                            Button {
                                onWear(item)
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Wear")
                                        if let subtitle = wearableSpec.wearSubtitle {
                                            Text(subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                } icon: {
                                    Image(systemName: "tshirt")
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("inventory_sheet_wear")
                        }
                        if wearableSpec.showsTakeOffRow {
                            Button {
                                onTakeOff(item)
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Take Off")
                                        Text(wearableSpec.takeOffSubtitle)
                                            .font(.caption)
                                            .foregroundStyle(
                                                wearableSpec.isMandatoryBodyPart
                                                    ? Color.primary.opacity(
                                                        AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha)
                                                    : .secondary)
                                    }
                                } icon: {
                                    Image(systemName: "minus.circle")
                                }
                                .frame(minHeight: 44)
                            }
                            .disabled(!wearableSpec.takeOffEnabled)
                            .opacity(
                                wearableSpec.takeOffEnabled
                                    ? 1.0
                                    : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha)
                            .accessibilityIdentifier("inventory_sheet_take_off")
                        }
                        if wearableSpec.showsAttachRow {
                            Button {
                                onAttach(item)
                            } label: {
                                Label("Attach", systemImage: "paperclip")
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("inventory_sheet_attach")
                        }
                        if wearableSpec.showsDetachRow {
                            Button {
                                onDetach(item)
                            } label: {
                                Label("Detach", systemImage: "xmark.circle")
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("inventory_sheet_detach")
                        }
                        switch item.assetType {
                        case InventoryActionLogic.assetLandmark:
                            Button {
                                onPrimaryLandmarkTeleport(item)
                            } label: {
                                Label("Teleport to Landmark…", systemImage: "mappin")
                            }
                        case InventoryActionLogic.assetNotecard:
                            Button {
                                onPrimaryReadNotecard(item)
                            } label: {
                                Label("Read Notecard", systemImage: "doc.text")
                            }
                            Button {
                                onEditNotecard(item)
                            } label: {
                                Label("Edit Notecard", systemImage: "square.and.pencil")
                            }
                            .accessibilityIdentifier("inventory_sheet_edit_notecard")
                        case InventoryActionLogic.assetGesture:
                            Button {
                                dismiss()
                                _ = bridge.playGesture(itemId: item.id.uuidString)
                            } label: {
                                Label("Play Gesture", systemImage: "play")
                            }
                        default:
                            EmptyView()
                        }
                        if item.assetType == InventoryActionLogic.assetObject {
                            Button {
                                onRezInWorld(item)
                            } label: {
                                Label {
                                    Text(InventoryRefreshPolicy.rezInWorldTitle)
                                    Text(InventoryRefreshPolicy.rezInWorldSubtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } icon: {
                                    Image(systemName: "cube")
                                }
                            }
                            .accessibilityIdentifier("inventory_sheet_rez_in_world")
                            Button {
                                onUnpackBox(item)
                            } label: {
                                Label {
                                    Text("Unpack Box (Rez & Copy Contents)")
                                    Text(InventoryRefreshPolicy.unpackSubtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } icon: {
                                    Image(systemName: "archivebox")
                                }
                            }
                            .accessibilityIdentifier("inventory_sheet_unpack_box")
                        }
                    }
                    if caps.canCreateSubfolder {
                        Button {
                            let parentId: UUID
                            switch target {
                            case .folder(let folder): parentId = folder.id
                            case .item(let item): parentId = item.parentId
                            }
                            onCreateSubfolder(parentId)
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                    }
                    if caps.canRename {
                        Button {
                            onRename(target)
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                    }
                    if caps.canMove {
                        Button {
                            onMove(target)
                        } label: {
                            Label("Move to Folder…", systemImage: "folder")
                        }
                    }
                    if caps.canMoveToTrash {
                        Button {
                            onMoveToTrash(target)
                        } label: {
                            Label("Move to Trash", systemImage: "trash")
                        }
                    }
                    if caps.canDeletePermanentlyWithConfirm {
                        Button(role: .destructive) {
                            onDeletePermanentlyRequest(target)
                        } label: {
                            Label("Delete Permanently…", systemImage: "trash.fill")
                        }
                    }
                }
                if caps.isProtectedSystemFolder && !caps.isTrashRootFolder {
                    Section {
                        Text("Protected system folders cannot be renamed, moved, or deleted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if case .item(let item) = target {
                    let wearableSpec = InventoryWearableActionSpec.evaluate(
                        item: item,
                        snapshot: snapshot,
                        worn: bridge.wearablesController.wornSorted)
                    if wearableSpec.isMandatoryBodyPart {
                        Section {
                            Text(wearableSpec.mandatoryRefusalNotice)
                                .font(.caption)
                                .foregroundStyle(
                                    Color.primary.opacity(
                                        AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha))
                                .accessibilityIdentifier("inventory_sheet_body_part_notice")
                        }
                    }
                }
            }
            .navigationTitle(target.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Move destination picker

/// The move-destination picker: eligible folders (Trash and the
/// moving folder's own subtree excluded by the snapshot), with a
/// filter field and the breadcrumb + "Current folder" marker the
/// trunk shows. The current parent is not tappable.
private struct InventoryMovePickerView: View {
    let target: InventoryTarget
    let snapshot: InventorySnapshot
    @Binding var searchQuery: String
    let onPick: (InventoryFolderInfo) -> Void
    let onCancel: () -> Void

    private var movingFolderId: UUID? {
        if case .folder(let folder) = target { return folder.id }
        return nil
    }

    private var currentParentId: UUID? {
        switch target {
        case .folder(let folder): return folder.parentId
        case .item(let item): return item.parentId
        }
    }

    private var destinations: [InventoryFolderInfo] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return snapshot.eligibleMoveTargets(movingFolderId: movingFolderId).filter { dest in
            q.isEmpty ||
            dest.name.localizedCaseInsensitiveContains(q) ||
            snapshot.folderBreadcrumb(dest.id).localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter destination folders…", text: $searchQuery)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                if destinations.isEmpty {
                    Text("No matching destination folders.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding()
                    Spacer()
                } else {
                    List(destinations) { dest in
                        let isCurrentParent = dest.id == currentParentId
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dest.name.isEmpty ? "My Inventory" : dest.name)
                                    .lineLimit(1)
                                Text(isCurrentParent
                                     ? "\(snapshot.folderBreadcrumb(dest.id)) · Current folder"
                                     : snapshot.folderBreadcrumb(dest.id))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !isCurrentParent else { return }
                            onPick(dest)
                        }
                        .accessibilityLabel("Move to \(snapshot.folderBreadcrumb(dest.id))")
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Move \"\(target.name)\"")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
    }
}

// MARK: - Notecard reader

/// The notecard UTF-8 reader: the body text (selectable), a retry
/// on fetch failure, and the embedded SLurl destinations as
/// teleport chips — the trunk's reader modal, with the trunk's
/// `host.pendingTeleportPrompt = dest` spelled as the bridge's
/// queueTeleportPrompt (the ConnectedView alert presents it).
private struct InventoryNotecardReaderView: View {
    let notecard: InventoryItemInfo
    let bodyText: String?
    let loading: Bool
    let error: String?
    let onRetry: () -> Void
    let onEdit: () -> Void
    let onOpenSlurl: (SlurlDestination) -> Void
    let onClose: () -> Void

    private var slurls: [SlurlDestination] {
        NotecardParser.extractSlurls(bodyText ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if loading {
                        ProgressView("Loading notecard…")
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    } else if let error {
                        Text(error)
                            .font(.body)
                            .foregroundStyle(.red)
                        Button("Retry") { onRetry() }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                    } else {
                        Text((bodyText ?? "").isEmpty ? "This notecard is empty." : bodyText!)
                            .font(.body)
                            .foregroundStyle((bodyText ?? "").isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                        if !slurls.isEmpty {
                            Divider()
                            Text("Embedded SLurl Destinations")
                                .font(.headline)
                            ForEach(slurls, id: \.self) { dest in
                                Button {
                                    onOpenSlurl(dest)
                                } label: {
                                    Label("TP: \(dest.toDisplayLabel())", systemImage: "mappin.and.ellipse")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(notecard.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { onClose() }
                }
                if !loading {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { onEdit() }
                            .accessibilityIdentifier("inventory_notecard_edit_button")
                    }
                }
            }
        }
    }
}

// MARK: - Wearables notice banner

private struct InventoryWearablesNoticeBanner: View {
    @ObservedObject var controller: WearablesController

    var body: some View {
        if let notice = controller.lastNotice {
            HStack(alignment: .center, spacing: 8) {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Dismiss") {
                    controller.clearNotice()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: 44)
                .accessibilityIdentifier("inventory_wearables_notice_dismiss")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .accessibilityIdentifier("inventory_wearables_notice_banner")
        }
    }
}

// MARK: - Sheet identity

// InventoryTarget is Identifiable through the `id` it already
// carries (Inventory.swift) — no second `id` here; a duplicate
// would not compile. The action sheet and the move picker are
// separate bindings, so both can key on the same target type.
