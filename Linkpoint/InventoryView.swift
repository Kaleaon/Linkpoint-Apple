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

/// The inventory workspace host: enforces RLVa `@showinv=n` across all
/// open windows and split panes, and optionally renders two independent
/// `InventoryPaneView` instances side by side on wide layouts (iPad and
/// wide macOS windows) while preserving single-pane layout on compact iPhone.
struct InventoryView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    #if !os(macOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var embeddedInNavigationStack: Bool = false
    var paneId: UUID = UUID()
    var allowsDualPane: Bool = true

    @State private var isDualPaneEnabled = false
    @State private var secondaryPaneId = UUID()
    @State private var hostWidth: Double = 0
    @State private var primaryFolderId: UUID?
    @State private var secondaryFolderId: UUID?

    private var isCompactHorizontal: Bool {
        #if os(macOS)
            return false
        #else
            return horizontalSizeClass == .compact
        #endif
    }

    private var canShowDualPane: Bool {
        allowsDualPane && InventoryDualPanePolicy.supportsDualPane(
            availableWidth: hostWidth,
            isCompactHorizontalSizeClass: isCompactHorizontal
        )
    }

    private var rlvaBlockedNotice: String? {
        RlvaUiGateDecision.inventoryBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        )
    }

    var body: some View {
        Group {
            if let rlvaBlockedNotice {
                VStack(spacing: theme.spacing(.regular)) {
                    // ThemedInline adoption
                    // (s2111): RLVa-blocked
                    // .warning assertive via
                    // explicit override, no
                    // bottom action;
                    // incumbent default
                    // .footnote kept explicit
                    // (host default
                    // .subheadline); padding
                    // + container identifier
                    // kept. Twin site in the
                    // staged body remains.
                    let rlvaBlockedPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .warning,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: rlvaBlockedNotice,
                        tone: rlvaBlockedPlan.tone,
                        announcementOverride:
                            rlvaBlockedPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .padding(.horizontal)
                    Spacer()
                }
                .linkpointPadding(.top, .regular)
                .accessibilityIdentifier("rlva_inventory_blocked")
                .linkpointSheetChrome(
                    verbatimTitle: "Inventory",
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    showsDismissButton: false
                )
            } else if canShowDualPane && isDualPaneEnabled {
                HStack(spacing: theme.spacing(.none)) {
                    InventoryPaneView(
                        embeddedInNavigationStack: embeddedInNavigationStack,
                        paneId: paneId,
                        canToggleDualPane: true,
                        isDualPaneActive: true,
                        otherPaneFolderId: secondaryFolderId,
                        onToggleDualPane: { isDualPaneEnabled = false },
                        onCurrentFolderChange: { primaryFolderId = $0 }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("inventory_primary_pane")

                    Divider()

                    InventoryPaneView(
                        embeddedInNavigationStack: true,
                        paneId: secondaryPaneId,
                        canToggleDualPane: false,
                        isDualPaneActive: true,
                        otherPaneFolderId: primaryFolderId,
                        onToggleDualPane: { isDualPaneEnabled = false },
                        onCurrentFolderChange: { secondaryFolderId = $0 }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("inventory_secondary_pane")
                }
            } else {
                InventoryPaneView(
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    paneId: paneId,
                    canToggleDualPane: canShowDualPane,
                    isDualPaneActive: false,
                    otherPaneFolderId: nil,
                    onToggleDualPane: { isDualPaneEnabled = true },
                    onCurrentFolderChange: { primaryFolderId = $0 }
                )
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        hostWidth = Double(proxy.size.width)
                    }
                    .onChange(of: proxy.size.width) { _, width in
                        hostWidth = Double(width)
                    }
            }
        }
        .onChange(of: canShowDualPane) { _, supported in
            if !supported && isDualPaneEnabled {
                isDualPaneEnabled = false
            }
        }
    }
}

/// One independent inventory pane: folder navigation, scoped search,
/// permission/creator/link filters, and organisation actions.
private struct InventoryPaneView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    #if os(macOS)
        @Environment(\.openWindow) private var openWindow
    #endif
    var embeddedInNavigationStack: Bool = false
    let paneId: UUID
    let canToggleDualPane: Bool
    let isDualPaneActive: Bool
    let otherPaneFolderId: UUID?
    let onToggleDualPane: () -> Void
    let onCurrentFolderChange: (UUID?) -> Void
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @State private var path: [UUID] = []
    // Session 1852 (c984): session back/forward history,
    // per pane, memory only -- cleared on disconnect /
    // account switch, pruned on snapshot revision.
    @State private var navigationHistory =
        InventoryNavigationHistoryState()
    // Session 1853 (c985 wiring): bounded mutation
    // undo/redo, per pane, memory only -- cleared on
    // disconnect / account switch, pruned on revision.
    // Single-target rename/move/trash record on success;
    // bulk move/trash record succeeded targets only
    // (session 1857).
    @State private var undoState = InventoryUndoState()
    @State private var filterQuery = ""
    @State private var filterState = InventoryFilterState()
    @State private var showFilterSheet = false
    @State private var highlightedEntryId: UUID?
    @State private var pendingScrollTargetId: UUID?
    @State private var highlightClearTask: Task<Void, Never>?
    // Mirror cycle 140: the active filter tab — in-memory view
    // state only (the pc keeps it in a panel field too, never
    // persisted). The tab filter composes AFTER the text search,
    // exactly as the pc composes filterInventoryTreeByTab(
    // filterInventoryTree(tree, query), tab, favourites).
    @State private var filterTab: InventoryFilterTab = .all
    // Wave 1 (InventoryRecentGivePolicy): inline All/Recent mode,
    // Recent time window, multi-select asset-type chips, A-Z / Newest
    // sort, and Give-to-resident sheet state.
    @State private var viewMode: InventoryRecentViewMode = .all
    @State private var recentWindow: InventoryRecentTimeWindow = .last24Hours
    @State private var selectedAssetTypes: Set<Int> = []
    @State private var sortOrder: InventoryItemSortOrder = .nameAscending
    @State private var giveTargetItem: InventoryItemInfo?
    @State private var error: String?
    @State private var loading = false
    @State private var mutationBusy = false
    @State private var containerWidth: Double = 0
    // Mirror cycle 179 (Android PR #22): a failed folder load
    // offers Retry — the fetch effect re-runs on attempt bump,
    // exactly as the trunk's inventoryLoadAttempt does.
    @State private var inventoryLoadAttempt = 0
    @State private var canRetryInventoryLoad = false
    @State private var actionErrorFeedback = ActionErrorFeedbackState()
    // Mirror cycle 463 (#117B): Refresh bypasses the loaded
    // guard (Android forceRefreshNonce / lastHandledRefreshNonce).
    @State private var forceRefreshNonce = 0
    @State private var lastHandledRefreshNonce = 0

    // Organisation & item action sheets / dialogs.
    @State private var activeSheetTarget: InventoryTarget?
    @State private var editingThumbnailTarget: InventoryThumbnailTarget?
    @State private var createFolderParentId: UUID?
    @State private var newFolderName = ""
    @State private var renamingTarget: InventoryTarget?
    @State private var renameText = ""
    @State private var moveRequest: InventoryMoveRequest?
    @State private var moveSearchQuery = ""
    @State private var confirmPermanentDelete: InventoryTarget?
    @State private var confirmEmptyTrashFolder: InventoryFolderInfo?
    @State private var linkManagerRequest: LinkManagerLaunchRequest?
    // Multi-select bulk edit mode state (InventoryMultiSelectBulkPolicy).
    @State private var multiSelectState = InventoryMultiSelectState()
    @State private var bulkTask: Task<Void, Never>?
    @State private var bulkProgressText: String?
    @State private var bulkSummaryMessage: String?
    @State private var confirmBulkDeleteToTrash = false
    @State private var confirmBulkNoCopyShare = false
    @State private var showBulkSharePicker = false
    @State private var pendingBulkShareRecipientId: UUID?
    @State private var pendingBulkShareRecipientName = ""
    // Deep-search unloaded-folder fetch state (throttled + cancellable).
    @State private var deepSearchTask: Task<Void, Never>?
    @State private var deepSearchTotal = 0
    @State private var deepSearchCompleted = 0
    @State private var deepSearchErrors = 0
    // Primary tap modals: About Landmark inspector sheet and the
    // notecard UTF-8 reader.
    @State private var inspectingLandmark: InventoryItemInfo?
    @State private var propertiesItem: InventoryItemInfo?
    @State private var readingNotecard: InventoryItemInfo?
    @State private var notecardBody: String?
    @State private var notecardEditContext: NotecardEmbeddedItemsPolicy.EditContext?
    @State private var notecardLoading = false
    @State private var notecardError: String?
    @State private var notecardReloadNonce = 0
    // Mirror cycle 342: texture preview modal (primary tap on a
    // texture item) and the create/edit notecard editor.
    @State private var previewingTexture: InventoryItemInfo?
    @State private var notecardEditorMode: NotecardEditMode?
    @State private var editingScriptTarget: LSLEditorTarget?
    @State private var editingGestureItem: InventoryItemInfo?
    @State private var attachmentPickerItem: InventoryItemInfo?
    @State private var attachmentPickerModel = OutfitActionPolicy.AttachmentPicker(itemName: "")
    @State private var presentedMarketplace: MarketplaceSheetURL?
    @State private var showMarketplaceListingsSheet = false

    private var isDeepSearching: Bool { deepSearchTask != nil }

    private var isBulkRunning: Bool { bulkTask != nil }

    private var snapshot: InventorySnapshot { commerceInventoryStore.inventorySnapshot }

    // Session 1852 (c984): pane mode -> history location.
    // Received is the .inbox tab and keeps its subfolder
    // path; Recent is path-free; .worn has no pane surface
    // and is never recorded.
    private func navigationLocation(
        mode: InventoryRecentViewMode, path: [UUID]
    ) -> InventoryNavigationLocation {
        switch mode {
        case .all:
            return InventoryNavigationLocation(tab: .all, path: path)
        case .recent:
            return InventoryNavigationLocation(tab: .recent, path: [])
        case .received:
            return InventoryNavigationLocation(tab: .inbox, path: path)
        }
    }

    private var currentNavigationLocation: InventoryNavigationLocation {
        navigationLocation(mode: viewMode, path: path)
    }

    private func recordNavigation(
        to target: InventoryNavigationLocation
    ) {
        navigationHistory = navigationHistory.recordTransition(
            from: currentNavigationLocation, to: target)
    }

    private func stepNavigationHistory(backward: Bool) {
        let result = backward
            ? navigationHistory.stepBack(
                current: currentNavigationLocation,
                snapshot: snapshot)
            : navigationHistory.stepForward(
                current: currentNavigationLocation,
                snapshot: snapshot)
        navigationHistory = result.state
        guard let target = result.target else { return }
        // Direct assignment, not viewModeBinding: stepping
        // must not record itself as a fresh transition.
        switch target.tab {
        case .all:
            viewMode = .all
            path = target.path
        case .recent:
            viewMode = .recent
        case .inbox:
            viewMode = .received
            path = target.path
            loading = false
        case .worn:
            break
        }
    }

    private var current: UUID? {
        if let last = path.last {
            return last
        }
        if viewMode == .received {
            return InventoryTabsPolicy.receivedItemsFolderId(snapshot)
        }
        return snapshot.rootId
    }

    private var currentFolder: InventoryFolderInfo? {
        current.flatMap { snapshot.folders[$0] }
    }

    private var trashId: UUID? { snapshot.trashFolderId() }

    private var isTrash: Bool {
        guard let current else { return false }
        return currentFolder?.typeDefault == 14 || (trashId != nil && current == trashId)
    }

    private var visible: InventoryVisibleEntries {
        if viewMode == .recent {
            let recent = commerceInventoryStore.recentInventoryItems(
                window: recentWindow,
                selectedAssetTypes: selectedAssetTypes,
                query: filterQuery,
                filter: filterState,
                sortOrder: sortOrder
            )
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: recent)
        }
        guard let current else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        let resolved: InventoryVisibleEntries
        if viewMode == .received && path.isEmpty {
            var receivedFilter = filterState
            receivedFilter.tab = .inbox
            resolved = InventoryTabsPolicy.resolveVisibleEntries(
                state: snapshot,
                currentFolderId: current,
                query: filterQuery,
                filter: receivedFilter,
                selfId: commerceInventoryStore.selfId,
                lastLogoffEpochSec: commerceInventoryStore.lastLogoffEpochSec,
                loginEpochSec: commerceInventoryStore.sessionLoginEpochSec
            )
        } else if viewMode == .all && filterState.hasActiveItemFilter {
            var allFilter = filterState
            allFilter.tab = .all
            resolved = InventoryTabsPolicy.resolveVisibleEntries(
                state: snapshot,
                currentFolderId: current,
                query: filterQuery,
                filter: allFilter,
                selfId: commerceInventoryStore.selfId,
                lastLogoffEpochSec: commerceInventoryStore.lastLogoffEpochSec,
                loginEpochSec: commerceInventoryStore.sessionLoginEpochSec
            )
        } else {
            resolved = InventoryActionLogic.resolveVisibleEntries(
                state: snapshot,
                currentFolderId: current,
                query: filterQuery,
                searchScope: filterState.searchScope
            )
        }
        let base = filterVisibleEntries(
            resolved,
            state: snapshot, tab: filterTab,
            favouriteIds: commerceInventoryStore.inventoryFavouriteIds
        )
        let sortedItems = commerceInventoryStore.filterAndSortInventoryItems(
            base.items,
            selectedAssetTypes: selectedAssetTypes,
            filter: filterState,
            query: filterQuery,
            sortOrder: sortOrder
        )
        return InventoryVisibleEntries(
            isGlobalSearch: base.isGlobalSearch,
            folders: base.folders,
            items: sortedItems
        )
    }

    private var renameAlertTitle: String {
        if case .folder = renamingTarget { return "Rename Folder" }
        return "Rename Item"
    }

    /// Session 1480: `@showinv=n` hides the whole workspace
    /// (folder/item names must not leak through any surface
    /// that embeds this view: modal, docked panel, desktop
    /// window, split cockpit).
    private var rlvaBlockedNotice: String? {
        RlvaUiGateDecision.inventoryBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        )
    }

    var body: some View {
        bodyStage5
    }

    // Session 1604: macOS type-check timeout at body (215);
    // the modifier chain is staged through AnyView boundaries
    // (s1595 hostLifecycle shape), order unchanged.
    private var bodyStage1: some View {
        Group {
            if let rlvaBlockedNotice {
                VStack(spacing: theme.spacing(.regular)) {
                    // ThemedInline adoption
                    // (s2112): staged-body
                    // RLVa-blocked twin,
                    // .warning assertive via
                    // explicit override, no
                    // bottom action;
                    // incumbent default
                    // .footnote kept explicit
                    // (host default
                    // .subheadline); padding
                    // + container identifier
                    // kept.
                    let rlvaBlockedStagedPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .warning,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: rlvaBlockedNotice,
                        tone: rlvaBlockedStagedPlan.tone,
                        announcementOverride:
                            rlvaBlockedStagedPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .padding(.horizontal)
                    Spacer()
                }
                .linkpointPadding(.top, .regular)
                .accessibilityIdentifier("rlva_inventory_blocked")
            } else {
                inventoryBody
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: rlvaBlockedNotice == nil
                ? navigationTitleText(visible: visible)
                : "Inventory",
            embeddedInNavigationStack: embeddedInNavigationStack,
            showsDismissButton: false
        )
        .onAppear {
            guard rlvaBlockedNotice == nil else { return }
            commerceInventoryStore.refreshInventorySnapshot()
            commerceInventoryStore.updateInventoryFolderIfFocused(
                paneId: paneId,
                folderId: current
            )
            onCurrentFolderChange(current)
        }
        .onChange(of: current) { _, newFolderId in
            commerceInventoryStore.updateInventoryFolderIfFocused(
                paneId: paneId,
                folderId: newFolderId
            )
            onCurrentFolderChange(newFolderId)
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                commerceInventoryStore.setFocusedInventoryPane(
                    paneId,
                    folderId: current
                )
            }
        )
        .onChange(of: lifecycleStore.state) { _, newState in
            // Session 1852 (c984): history is session-only;
            // disconnect / logout / account switch (which
            // passes through a non-connected state) clears it.
            if case .connected = newState {
            } else {
                navigationHistory = navigationHistory.clear()
                undoState = undoState.clear()
            }
        }
        .onDisappear {
            cancelDeepSearch()
            cancelBulkTask()
        }
        .onChange(of: filterQuery) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cancelDeepSearch()
            }
        }
        .task(id: "\(current?.uuidString ?? "none")-\(inventoryLoadAttempt)-\(forceRefreshNonce)") { if rlvaBlockedNotice == nil { fetchCurrentIfNeeded() } }
        .task(id: "\(readingNotecard?.id.uuidString ?? "none")-\(notecardReloadNonce)") {
            await loadNotecardIfNeeded()
        }
        .onChange(of: commerceInventoryStore.inventoryRevision) { _, _ in
            let snap = commerceInventoryStore.inventorySnapshot
            // Keep the navigation path valid if a parent folder
            // was moved or deleted (trunk LaunchedEffect).
            let validPrefix = Array(path.prefix(while: { snap.folders[$0] != nil }))
            if validPrefix.count != path.count {
                path = validPrefix
            }
            // Session 1852 (c984): prune stale history
            // entries; never against a rootless snapshot
            // (pre-load), which would drop every entry.
            if snap.rootId != nil {
                navigationHistory =
                    navigationHistory.pruneMissing(snap)
                undoState = undoState.pruneStale(snap)
            }
            if !multiSelectState.selectedIds.isEmpty {
                multiSelectState = multiSelectState.retainingValid(in: snap)
            }
        }
        .onChange(
            of: commerceInventoryStore.unpackProgress
        ) { oldState, newState in
            // Session 1508: cue the completed
            // Quick Unpacker run once, on entering
            // .done. The unpack is started from
            // this surface and its banner lives
            // here; if the user has navigated
            // away by completion, no cue sounds.
            let wasDone: Bool
            if case .done = oldState {
                wasDone = true
            } else {
                wasDone = false
            }
            let isDone: Bool
            if case .done = newState {
                isDone = true
            } else {
                isDone = false
            }
            if UiSoundEventCuePolicy
                .effectForUnpackCompletion(
                    previousWasDone: wasDone,
                    isDone: isDone
                ) != nil {
                UiInteractionCuePlayer.shared
                    .playEffect(
                        .inventoryUnpacked,
                        settings: voiceStore
                            .soundAudioSettings
                    )
            }
        }
        .sheet(item: $activeSheetTarget) { target in
            InventoryActionSheetView(
                target: target,
                snapshot: snapshot,
                clipboard: commerceInventoryStore.inventoryClipboard,
                onWearOrAttach: { item, replace in
                    activeSheetTarget = nil
                    runMutation(replace ? "wear" : "attach") { done in
                        commerceInventoryStore.attachInventoryItem(itemId: item.id, replace: replace, completion: done)
                    }
                },
                onRezInWorld: { item in
                    activeSheetTarget = nil
                    runMutation("rez object") { done in
                        commerceInventoryStore.rezInventoryItem(itemId: item.id, completion: done)
                    }
                },
                onToggleGestureActive: { item, active in
                    activeSheetTarget = nil
                    runMutation(active ? "activate gesture" : "deactivate gesture") { done in
                        commerceInventoryStore.setGestureActive(itemId: item.id, active: active, completion: done)
                    }
                },
                onEmptyTrashRequest: { folder in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        confirmEmptyTrashFolder = folder
                    }
                },
                onPrimaryLandmarkTeleport: { item in
                    activeSheetTarget = nil
                    navigation.teleportToLandmark(id: item.id.uuidString, name: item.name)
                },
                onAboutLandmark: { item in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        inspectingLandmark = item
                    }
                },
                onProperties: { item in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        propertiesItem = item
                    }
                },
                onShowLandmarkOnMap: { item in
                    activeSheetTarget = nil
                    showLandmarkOnMap(item)
                },
                onCopyLandmarkSlurl: { item in
                    activeSheetTarget = nil
                    copyLandmarkSlurl(item)
                },
                onToggleLandmarkFavorite: { item in
                    activeSheetTarget = nil
                    toggleLandmarkFavorite(item)
                },
                onPrimaryReadNotecard: { item in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        notecardReloadNonce = 0
                        readingNotecard = item
                    }
                },
                onCreateEntry: { parentId, kind in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        handleCreateEntry(kind, in: parentId)
                    }
                },
                onRename: { target in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        renameText = target.name
                        renamingTarget = target
                    }
                },
                onMove: { target in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        moveSearchQuery = ""
                        moveRequest = .single(target)
                    }
                },
                onMoveToTrash: { target in
                    activeSheetTarget = nil
                    runMutation(
                        "move to Trash",
                        undoCommand: .trashCommand(target: target)
                    ) { done in
                        switch target {
                        case .folder(let folder):
                            commerceInventoryStore.trashInventoryFolder(folderId: folder.id, completion: done)
                        case .item(let item):
                            commerceInventoryStore.trashInventoryItem(itemId: item.id, completion: done)
                        }
                    }
                },
                onDeletePermanentlyRequest: { target in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        confirmPermanentDelete = target
                    }
                },
                onToggleFavourite: { item in
                    activeSheetTarget = nil
                    commerceInventoryStore.toggleInventoryFavourite(itemId: item.id)
                },
                onEditNotecard: { item in
                    activeSheetTarget = nil
                    openNotecardEditor(for: item)
                },
                onOpenScript: { item in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        editingScriptTarget = .inventoryScript(item: item)
                    }
                },
                onUnpackBox: { item in
                    activeSheetTarget = nil
                    commerceInventoryStore.unpackBoxItem(item: item)
                },
                onPlayGesture: { item in
                    activeSheetTarget = nil
                    playGesture(item)
                },
                onWear: { item in
                    activeSheetTarget = nil
                    Task { _ = await commerceInventoryStore.wearablesController.wearItem(item) }
                },
                onTakeOff: { item in
                    activeSheetTarget = nil
                    Task { _ = await commerceInventoryStore.wearablesController.takeOffOrDetachItem(item) }
                },
                onAttach: { item in
                    activeSheetTarget = nil
                    if OutfitActionPolicy.isAttachableObject(snapshot: snapshot, item: item) {
                        deferModalPresentation {
                            attachmentPickerModel = OutfitActionPolicy.AttachmentPicker(
                                itemName: item.name,
                                addMode: true
                            )
                            attachmentPickerItem = item
                        }
                    } else {
                        Task { _ = await commerceInventoryStore.wearablesController.wearItem(item) }
                    }
                },
                onDetach: { item in
                    activeSheetTarget = nil
                    Task { _ = await commerceInventoryStore.wearablesController.takeOffOrDetachItem(item) }
                },
                onGiveToResident: { item in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        giveTargetItem = item
                    }
                },
                onFindOriginal: { item in
                    activeSheetTarget = nil
                    handleFindOriginal(for: item)
                },
                onFindAllLinks: { target in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        let source: LinkManagerSource
                        switch target {
                        case .item(let item):
                            source = InventoryLinkScanner.linkManagerSource(for: item, in: snapshot)
                        case .folder(let folder):
                            source = InventoryLinkScanner.linkManagerSource(forFolderId: folder.id, in: snapshot)
                        }
                        linkManagerRequest = LinkManagerLaunchRequest(
                            initialTab: .findLinks,
                            source: source
                        )
                    }
                },
                onCopy: { item in
                    activeSheetTarget = nil
                    commerceInventoryStore.copyToInventoryClipboard(item)
                    bulkSummaryMessage = L10n.Shell.InventoryExt.copiedToClipboardNotice.formatted(
                        in: locale,
                        ["name": item.name]
                    )
                },
                onPaste: { folderId in
                    activeSheetTarget = nil
                    handlePasteClipboard(into: folderId)
                },
                onPasteAsLink: { folderId in
                    activeSheetTarget = nil
                    handlePasteClipboardAsLink(into: folderId)
                },
                onRestoreFromTrash: { target in
                    activeSheetTarget = nil
                    handleRestoreFromTrash(target)
                },
                onChangeThumbnail: { target in
                    activeSheetTarget = nil
                    deferModalPresentation {
                        switch target {
                        case .folder(let folder):
                            editingThumbnailTarget = .folder(folder)
                        case .item(let item):
                            editingThumbnailTarget = .item(item)
                        }
                    }
                },
                otherPaneDestination: isDualPaneActive ? otherPaneFolderId.flatMap { snapshot.folders[$0] } : nil,
                onMoveToOtherPane: { target, destinationId in
                    activeSheetTarget = nil
                    runMutation(
                        "move",
                        undoCommand: .moveCommand(
                            target: target,
                            destinationFolderId: destinationId,
                            destinationName: snapshot
                                .folders[destinationId]?.name ?? "")
                    ) { done in
                        switch target {
                        case .folder(let folder):
                            commerceInventoryStore.moveInventoryFolder(
                                folderId: folder.id,
                                newParentId: destinationId,
                                completion: done
                            )
                        case .item(let item):
                            commerceInventoryStore.moveInventoryItem(
                                itemId: item.id,
                                newFolderId: destinationId,
                                completion: done
                            )
                        }
                    }
                }
            )
        }
        .sheet(item: $editingThumbnailTarget) { target in
            let isOutfit: Bool = {
                guard case .folder(let folder) = target,
                      let myOutfitsId = snapshot.myOutfitsFolderId() else {
                    return false
                }
                return folder.parentId == myOutfitsId
            }()
            ChangeThumbnailSheetView(
                target: target,
                isOutfitFolder: isOutfit,
                onCompleted: { notice in
                    bulkSummaryMessage = notice
                }
            )
            .environment(commerceInventoryStore)
        }
        .onAppear {
            consumePendingRevealIfNeeded()
        }
        .onChange(of: commerceInventoryStore.pendingInventoryReveal) { _, _ in
            consumePendingRevealIfNeeded()
        }
        .onDisappear {
            highlightClearTask?.cancel()
            highlightClearTask = nil
        }
    }

    private var bodyStage2: some View {
        AnyView(bodyStage1)
            .sheet(item: $giveTargetItem) { item in
                InventoryGiveSheetView(
                    item: item,
                    friends: socialChatStore.friendsList,
                    nearbyResidents: socialChatStore.nearbyResidents,
                    onDismiss: { giveTargetItem = nil }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $linkManagerRequest) { request in
                InventoryLinkManagerSheetView(
                    request: request,
                    onRevealLink: { link in
                        linkManagerRequest = nil
                        commerceInventoryStore.revealInventoryLink(link)
                    }
                )
                .environment(commerceInventoryStore)
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $attachmentPickerItem) { item in
                AttachmentPointPickerSheet(
                    title: L10n.Shell.InventoryExt.attachItemTitle.formatted(
                        in: locale,
                        ["item": attachmentPickerModel.itemName]
                    ),
                    picker: $attachmentPickerModel,
                    accessibilityPrefix: "inventory_attach",
                    onSelectPoint: { pointId in
                        let addMode = attachmentPickerModel.addMode
                        attachmentPickerItem = nil
                        Task {
                            _ = await commerceInventoryStore.wearablesController.attachItem(
                                item,
                                pointId: pointId,
                                add: addMode
                            )
                        }
                    },
                    onCancel: {
                        attachmentPickerItem = nil
                    }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $moveRequest) { request in
                InventoryMovePickerView(
                    request: request,
                    snapshot: snapshot,
                    searchQuery: $moveSearchQuery,
                    onPick: { dest in
                        moveRequest = nil
                        switch request {
                        case .single(let target):
                            runMutation(
                                "move",
                                undoCommand: .moveCommand(
                                    target: target,
                                    destinationFolderId: dest.id,
                                    destinationName: dest.name)
                            ) { done in
                                switch target {
                                case .folder(let folder):
                                    commerceInventoryStore.moveInventoryFolder(folderId: folder.id, newParentId: dest.id, completion: done)
                                case .item(let item):
                                    commerceInventoryStore.moveInventoryItem(itemId: item.id, newFolderId: dest.id, completion: done)
                                }
                            }
                        case .bulk:
                            runBulkAction(.move, destinationId: dest.id)
                        }
                    },
                    onCancel: { moveRequest = nil }
                )
            }
            .alert(L10n.Shell.Inventory.newFolder.key, isPresented: Binding(
                get: { createFolderParentId != nil },
                set: { if !$0 { createFolderParentId = nil } }
            )) {
                TextField(L10n.Shell.Inventory.folderName.key, text: $newFolderName)
                Button(L10n.Shell.Common.create.key) {
                    guard let parentId = createFolderParentId else { return }
                    let name = newFolderName
                    createFolderParentId = nil
                    runMutation("create folder") { done in
                        commerceInventoryStore.createInventoryFolder(parentId: parentId, name: name, completion: done)
                    }
                }
                .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) { createFolderParentId = nil }
            } message: {
                if let parentId = createFolderParentId {
                    let folderName = snapshot.folders[parentId]?.name ?? L10n.Shell.InventoryExt.inventoryRootFallback.localized(in: locale)
                    Text(L10n.Shell.InventoryExt.insideFolder.formatted(in: locale, ["folder": folderName]))
                }
            }
            .alert(
                renameAlertTitle,
                isPresented: Binding(
                    get: { renamingTarget != nil },
                    set: { if !$0 { renamingTarget = nil } }
                )
            ) {
                TextField(L10n.Shell.Inventory.newName.key, text: $renameText)
                Button(L10n.Common.save.key) {
                    guard let target = renamingTarget else { return }
                    let name = renameText
                    renamingTarget = nil
                    runMutation(
                        "rename",
                        undoCommand: .renameCommand(
                            target: target, newName: name)
                    ) { done in
                        switch target {
                        case .folder(let folder):
                            commerceInventoryStore.renameInventoryFolder(folderId: folder.id, newName: name, completion: done)
                        case .item(let item):
                            commerceInventoryStore.renameInventoryItem(itemId: item.id, newName: name, completion: done)
                        }
                    }
                }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.Common.cancel.key, role: .cancel) { renamingTarget = nil }
            }
            .alert(L10n.Shell.InventoryExt.deletePermanentlyTitle.key, isPresented: Binding(
                get: { confirmPermanentDelete != nil },
                set: { if !$0 { confirmPermanentDelete = nil } }
            )) {
                Button(L10n.Shell.Inventory.deletePermanently.key, role: .destructive) {
                    guard let target = confirmPermanentDelete else { return }
                    confirmPermanentDelete = nil
                    runMutation("delete") { done in
                        switch target {
                        case .folder(let folder):
                            commerceInventoryStore.removeInventoryFolder(folderId: folder.id, completion: done)
                        case .item(let item):
                            commerceInventoryStore.removeInventoryItem(itemId: item.id, completion: done)
                        }
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) { confirmPermanentDelete = nil }
            } message: {
                if let target = confirmPermanentDelete {
                    Text(L10n.Shell.InventoryExt.deletePermanentlyMessage.formatted(in: locale, ["name": target.name]))
                }
            }
            .alert(L10n.Shell.InventoryExt.emptyTrashTitle.key, isPresented: Binding(
                get: { confirmEmptyTrashFolder != nil },
                set: { if !$0 { confirmEmptyTrashFolder = nil } }
            )) {
                Button(L10n.Shell.InventoryExt.emptyTrashAction.key, role: .destructive) {
                    guard let folder = confirmEmptyTrashFolder else { return }
                    confirmEmptyTrashFolder = nil
                    runMutation("empty Trash") { done in
                        commerceInventoryStore.purgeInventoryFolder(folderId: folder.id, completion: done)
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) { confirmEmptyTrashFolder = nil }
            } message: {
                if let folder = confirmEmptyTrashFolder {
                    Text(L10n.Shell.InventoryExt.emptyTrashMessage.formatted(in: locale, ["name": folder.name]))
                }
            }
            .alert(L10n.Shell.InventoryExt.moveToTrashTitle.key, isPresented: $confirmBulkDeleteToTrash) {
                Button(L10n.Shell.Inventory.moveToTrash.key, role: .destructive) {
                    confirmBulkDeleteToTrash = false
                    runBulkAction(.deleteToTrash)
                }
                Button(L10n.Common.cancel.key, role: .cancel) { confirmBulkDeleteToTrash = false }
            } message: {
                let count = multiSelectState.bulkSelection(in: snapshot).resolvedTargets(in: snapshot).count
                if count == 1 {
                    Text(L10n.Shell.InventoryExt.moveToTrashOneMessage.key)
                } else {
                    Text(L10n.Shell.InventoryExt.moveToTrashManyMessage.formatted(in: locale, ["count": "\(count)"]))
                }
            }
            .alert(L10n.Shell.InventoryExt.shareNoCopyTitle.key, isPresented: $confirmBulkNoCopyShare) {
                Button(L10n.Shell.Common.share.key, role: .destructive) {
                    let recipientId = pendingBulkShareRecipientId
                    pendingBulkShareRecipientId = nil
                    pendingBulkShareRecipientName = ""
                    confirmBulkNoCopyShare = false
                    if let recipientId {
                        runBulkAction(.share, recipientId: recipientId)
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingBulkShareRecipientId = nil
                    pendingBulkShareRecipientName = ""
                    confirmBulkNoCopyShare = false
                }
            } message: {
                let recipient = pendingBulkShareRecipientName.isEmpty
                    ? L10n.Shell.InventoryExt.thisResidentFallback.localized(in: locale)
                    : pendingBulkShareRecipientName
                Text(L10n.Shell.InventoryExt.shareNoCopyMessage.formatted(in: locale, ["recipient": recipient]))
            }
            .sheet(isPresented: $showBulkSharePicker) {
                let count = multiSelectState.bulkSelection(in: snapshot).resolvedTargets(in: snapshot).count
                InventoryBulkSharePickerSheet(
                    selectedCount: count,
                    friends: socialChatStore.friendsList,
                    nearbyResidents: socialChatStore.nearbyResidents,
                    onPickRecipient: { recipientId, recipientName in
                        showBulkSharePicker = false
                        let selectedTargets = InventoryMultiSelectBulkPolicy.resolveSelectedTargets(
                            snapshot: snapshot,
                            selectedIds: multiSelectState.selectedIds
                        )
                        let caps = InventoryMultiSelectBulkPolicy.bulkCapabilities(
                            facts: commerceInventoryStore.bulkTargetFacts(for: selectedTargets)
                        )
                        if caps.requiresNoCopyTransferConfirm {
                            pendingBulkShareRecipientId = recipientId
                            pendingBulkShareRecipientName = recipientName
                            confirmBulkNoCopyShare = true
                        } else {
                            runBulkAction(.share, recipientId: recipientId)
                        }
                    },
                    onCancel: { showBulkSharePicker = false }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
    }

    private var bodyStage3: some View {
        AnyView(bodyStage2)
            .sheet(item: $inspectingLandmark) { landmark in
                InventoryLandmarkInspectorSheet(
                    landmark: landmark,
                    onDismiss: { inspectingLandmark = nil },
                    onNotice: { message in
                        bulkSummaryMessage = message
                    }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $propertiesItem) { item in
                InventoryItemPropertiesSheetView(
                    item: item,
                    onDismiss: { propertiesItem = nil },
                    onNotice: { message in
                        bulkSummaryMessage = message
                    }
                )
                .linkpointScreenSurface()
                .presentationDetents([.medium, .large])
            }
    }

    private var bodyStage4: some View {
        AnyView(bodyStage3)
            .sheet(item: $readingNotecard) { notecard in
                InventoryNotecardReaderView(
                    notecard: notecard,
                    bodyText: notecardBody,
                    editContext: notecardEditContext,
                    loading: notecardLoading,
                    error: notecardError,
                    supportsNotecardEditing: commerceInventoryStore.supportsNotecardEditing,
                    onRetry: { notecardReloadNonce += 1 },
                    onEdit: {
                        guard let card = readingNotecard,
                              NotecardEditorRules.canOpenEditorFromReader(
                                  loading: notecardLoading,
                                  error: notecardError,
                                  supportsNotecardEditing: commerceInventoryStore.supportsNotecardEditing,
                                  canOwnerModify: card.canOwnerModify
                              ) else { return }
                        let currentBody = notecardBody ?? ""
                        let currentContext = notecardEditContext
                        readingNotecard = nil
                        deferModalPresentation {
                            notecardEditorMode = .edit(
                                item: card,
                                initialText: currentBody,
                                editContext: currentContext
                            )
                        }
                    },
                    onOpenSlurl: { dest in
                        readingNotecard = nil
                        deferModalPresentation {
                            commerceInventoryStore.queueTeleportPrompt(dest)
                        }
                    },
                    onOpenEmbeddedItem: { embeddedItem in
                        openEmbeddedNotecardItem(embeddedItem, parentNotecard: notecard, dismissReader: true)
                    },
                    onCopyEmbeddedItem: { embeddedItem in
                        await copyEmbeddedNotecardItem(embeddedItem, from: notecard)
                    },
                    linkLabelProvider: { span in
                        viewerUriRouter.cachedEntityLabel(
                            for: span,
                            socialChatStore: socialChatStore,
                            teleportStore: teleportStore
                        )
                    },
                    onTapLink: { span in
                        let currentBody = notecardBody ?? ""
                        let senderTitle = notecard.name
                        readingNotecard = nil
                        notecardEditContext = nil
                        deferModalPresentation {
                            viewerUriRouter.openInlineLink(
                                span,
                                senderName: senderTitle,
                                body: currentBody,
                                socialChatStore: socialChatStore,
                                teleportStore: teleportStore,
                                lifecycleStore: lifecycleStore
                            )
                        }
                    },
                    onClose: {
                        readingNotecard = nil
                        notecardEditContext = nil
                    }
                )
            }
            .sheet(item: $previewingTexture) { item in
                InventoryTexturePreviewView(item: item, loadImage: { assetId in
                    await commerceInventoryStore.loadTexturePreview(assetId: assetId)
                }, onDismiss: { previewingTexture = nil })
            }
            .sheet(item: $notecardEditorMode) { mode in
                NotecardEditorView(
                    mode: mode,
                    onSave: { title, body, updatedBlock in
                        switch mode {
                        case .create(let folderId):
                            try await commerceInventoryStore.createNotecard(
                                folderId: folderId,
                                name: title,
                                body: body,
                                embeddedItemsBlock: updatedBlock
                            )
                        case .edit(let item, _, let originalContext):
                            let updatedContext: NotecardEmbeddedItemsPolicy.EditContext?
                            if let updatedBlock {
                                let parsedCount = NotecardEmbeddedItemsPolicy.parseEmbeddedItems(from: updatedBlock).count
                                let count = parsedCount > 0
                                    ? parsedCount
                                    : NotecardEmbeddedItemsPolicy.embeddedItemNames(from: updatedBlock).count
                                updatedContext = NotecardEmbeddedItemsPolicy.EditContext(
                                    itemId: item.id.uuidString,
                                    embeddedItemsBlock: updatedBlock,
                                    embeddedItemCount: count,
                                    embeddedSectionPresent: true
                                )
                            } else {
                                updatedContext = originalContext
                            }
                            try await commerceInventoryStore.saveNotecardText(
                                item: item,
                                body: body,
                                editContext: updatedContext
                            )
                        }
                    },
                    onSaved: { _ in notecardEditorMode = nil },
                    onDismiss: { notecardEditorMode = nil },
                    onOpenEmbeddedItem: { embeddedItem in
                        if case .edit(let item, _, _) = mode {
                            notecardEditorMode = nil
                            openEmbeddedNotecardItem(embeddedItem, parentNotecard: item, dismissReader: false)
                        }
                    },
                    onCopyEmbeddedItem: { embeddedItem in
                        if case .edit(let item, _, _) = mode {
                            return await copyEmbeddedNotecardItem(embeddedItem, from: item)
                        }
                        return .failure(InventoryBridgeError.unsupportedVerb)
                    },
                    attachmentPickerSheet: { onSelect, onDismiss in
                        AnyView(
                            InventoryAssetPickerSheetView(
                                filterMode: .notecardAttachment,
                                title: L10n.Shell.Groups.attachInventoryItem.localized(in: locale),
                                onSelectItem: onSelect,
                                onDismiss: onDismiss
                            )
                        )
                    }
                )
            }
    }

    private var bodyStage5: some View {
        AnyView(bodyStage4)
            .sheet(item: $editingScriptTarget) { target in
                LSLEditorSheetView(target: target) {
                    editingScriptTarget = nil
                }
            }
            .sheet(item: $editingGestureItem) { item in
                GestureEditorSheetView(item: item, initialDocument: .empty) {
                    commerceInventoryStore.refreshInventorySnapshot()
                }
            }
            .sheet(
                item: $presentedMarketplace,
                onDismiss: {
                    commerceInventoryStore.refreshAfterMarketplaceDismissal()
                    forceRefreshNonce += 1
                },
                content: { sheetURL in
                    MarketplaceSafariSheetContainer(url: sheetURL.url)
                }
            )
            .sheet(isPresented: $showFilterSheet) {
                InventoryFilterSheetView(
                    filterState: $filterState,
                    hasLastLogoff: commerceInventoryStore.lastLogoffEpochSec != nil,
                    onReset: {
                        filterState = filterState.resettingItemFilters()
                        selectedAssetTypes = []
                    }
                )
            }
            .sheet(isPresented: $showMarketplaceListingsSheet) {
                MarketplaceListingsSheetView()
            }
    }

    private var inventoryBody: some View {
        let visible = self.visible
        return VStack(spacing: theme.spacing(.none)) {
            headerRow(visible: visible)
            if commerceInventoryStore.unpackProgress != .idle {
                InventoryUnpackStatusBanner(
                    state: commerceInventoryStore.unpackProgress,
                    onDismiss: { commerceInventoryStore.dismissUnpackProgress() },
                    onDeleteBox: { commerceInventoryStore.deleteUnpackedBox(localId: $0) }
                )
            }
            InventoryWearablesNoticeBanner(controller: commerceInventoryStore.wearablesController)
            if let summary = bulkSummaryMessage {
                bulkSummaryBanner(message: summary)
            }
            searchField(isGlobalSearch: visible.isGlobalSearch)
            recentAndSortBar
            if viewMode == .recent {
                recentWindowBar
            } else {
                filterTabRow
            }
            assetTypeChipsRow
            if filterState.activeFilterCount > 0 || !selectedAssetTypes.isEmpty {
                activeFilterChipsRow
            }
            if let error {
                ActionErrorBanner(
                    message: error,
                    onRetry: canRetryInventoryLoad ? { inventoryLoadAttempt += 1 } : nil,
                    onDismiss: {
                        self.error = nil
                        canRetryInventoryLoad = false
                    },
                    retryAccessibilityIdentifier: "inventory_retry_load"
                )
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .compact)
            }
            if let actionError = actionErrorFeedback.currentError {
                ActionErrorBanner(
                    message: actionError.message,
                    retryLabel: actionError.retryLabel,
                    onRetry: actionErrorFeedback.canRetry ? { actionErrorFeedback.retry() } : nil,
                    onDismiss: { actionErrorFeedback.dismiss() }
                )
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.vertical, .compact)
            }
            if visible.folders.isEmpty && visible.items.isEmpty && !loading && error == nil {
                emptyState
            } else {
                entryList(visible: visible)
            }
            if multiSelectState.isMultiSelectMode {
                bulkActionToolbar(visible: visible)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(navigationTitleText(visible: visible))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func navigationTitleText(visible: InventoryVisibleEntries) -> String {
        if visible.isGlobalSearch {
            return "Search Results"
        }
        if viewMode == .received && path.isEmpty {
            return currentFolder?.name ?? "Received Items"
        }
        return currentFolder?.name ?? "Inventory"
    }

    // MARK: - Header, search, list

    private func headerRow(visible: InventoryVisibleEntries) -> some View {
        HStack {
            // Session 1852 (c984): back/forward history,
            // disabled-not-hidden so layout never jumps.
            Button {
                stepNavigationHistory(backward: true)
            } label: {
                Image(systemName: "arrow.backward")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!navigationHistory.canGoBack || isBulkRunning)
            .accessibilityLabel(L10n.Shell.Common.back.key)
            .accessibilityIdentifier("inventory_nav_back")
            Button {
                stepNavigationHistory(backward: false)
            } label: {
                Image(systemName: "arrow.forward")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!navigationHistory.canGoForward || isBulkRunning)
            .accessibilityLabel(L10n.Shell.Common.forward.key)
            .accessibilityIdentifier("inventory_nav_forward")
            // Session 1853: undo/redo, disabled-not-hidden,
            // gated on mutation/bulk like Android
            // (!mutationBusy && isConnected && canUndo; the
            // connected gate is the lifecycle clear above).
            Button {
                runUndoRedo(redo: false)
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!undoState.canUndo || mutationBusy
                || isBulkRunning)
            .accessibilityLabel(L10n.Common.undo.key)
            .accessibilityIdentifier("inventory_undo")
            Button {
                runUndoRedo(redo: true)
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(!undoState.canRedo || mutationBusy
                || isBulkRunning)
            .accessibilityLabel(L10n.Common.redo.key)
            .accessibilityIdentifier("inventory_redo")
            if !path.isEmpty && !visible.isGlobalSearch {
                Button {
                    switch InventoryMultiSelectBulkPolicy.backDecision(state: multiSelectState) {
                    case .exitMultiSelect:
                        multiSelectState = multiSelectState.exited()
                    case .navigateBack:
                        if !path.isEmpty {
                            recordNavigation(to: navigationLocation(
                                mode: viewMode,
                                path: Array(path.dropLast())))
                            path.removeLast()
                        }
                    }
                } label: {
                    Image(systemName: "chevron.backward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(isBulkRunning)
                .accessibilityLabel(L10n.Shell.Common.up.key)
            }
            if loading || mutationBusy {
                ProgressView()
                    .linkpointPadding(.trailing, .cozy)
                    .linkpointLoadingStatus(mutationBusy ? "Updating inventory" : "Loading inventory")
            }
            Spacer()
            if commerceInventoryStore.isMarketplaceSlmSupported {
                Button {
                    showMarketplaceListingsSheet = true
                } label: {
                    Label(
                        L10n.Shell.MarketplaceListings.openWorkspaceAction.key,
                        systemImage: "storefront"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(minHeight: CGFloat(MarketplacePolicy.minTouchHeight))
                    .linkpointPadding(.horizontal, .cozy)
                }
                .buttonStyle(.bordered)
                .disabled(mutationBusy)
                .accessibilityLabel(L10n.Shell.MarketplaceListings.openWorkspaceA11y.key)
                .accessibilityIdentifier("inventory_marketplace_listings_button")
            }
            if viewMode == .received && path.isEmpty,
               let offer = MarketplacePolicy.offer(
                   url: commerceInventoryStore.marketplaceUrl,
                   placement: .inventoryReceivedHeader
               ) {
                Button {
                    launchMarketplace(offer)
                } label: {
                    Label(offer.label, systemImage: offer.symbolName)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(minHeight: CGFloat(offer.minTouchHeight))
                        .linkpointPadding(.horizontal, .cozy)
                }
                .buttonStyle(.bordered)
                .disabled(presentedMarketplace != nil)
                .accessibilityLabel(offer.label)
                .accessibilityHint(offer.accessibilityHint)
                .accessibilityIdentifier(offer.accessibilityIdentifier)
            }
            if isTrash && commerceInventoryStore.supportsPurgeInventoryFolder, let folder = currentFolder {
                Button(role: .destructive) {
                    confirmEmptyTrashFolder = folder
                } label: {
                    Label(L10n.Shell.InventoryExt.emptyTrashAction.key, systemImage: "trash.slash")
                        .linkpointFont(.subheadline)
                        .frame(minHeight: 44)
                        .linkpointPadding(.horizontal, .cozy)
                }
                .disabled(mutationBusy)
                .accessibilityLabel(L10n.Shell.InventoryExt.emptyTrashAction.key)
                .accessibilityIdentifier("inventory_empty_trash")
            }
            if !multiSelectState.isMultiSelectMode && InventoryRefreshPolicy.showRefreshButton(isGlobalSearch: visible.isGlobalSearch) {
                Button {
                    forceRefreshNonce += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!InventoryRefreshPolicy.refreshEnabled(
                    loading: loading, mutationBusy: mutationBusy
                ))
                .accessibilityLabel(L10n.Shell.InventoryExt.refreshFolder.key)
                .accessibilityIdentifier("inventory_refresh")
            }
            if !multiSelectState.isMultiSelectMode,
               let currentFolderId = current,
               !commerceInventoryStore.inventoryClipboardEntries.isEmpty {
                let folderName = currentFolder?.name
                    ?? L10n.Shell.InventoryExt.inventoryRootFallback.localized(in: locale)
                if InventoryActionLogic.canPasteInCurrentFolder(
                    state: snapshot,
                    currentFolderId: currentFolderId,
                    isGlobalSearch: visible.isGlobalSearch,
                    isRecentView: viewMode == .recent,
                    clipboard: commerceInventoryStore.inventoryClipboardEntries
                ) && commerceInventoryStore.supportsCopyInventoryItem {
                    Button {
                        handlePasteClipboard(into: currentFolderId)
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(mutationBusy)
                    .accessibilityLabel(
                        L10n.Shell.InventoryExt.pasteIntoFolderA11y.formatted(
                            in: locale,
                            ["folder": folderName]
                        )
                    )
                    .accessibilityIdentifier("inventory_toolbar_paste")
                }
                if InventoryActionLogic.canPasteAsLinkInCurrentFolder(
                    state: snapshot,
                    currentFolderId: currentFolderId,
                    isGlobalSearch: visible.isGlobalSearch,
                    isRecentView: viewMode == .recent,
                    clipboard: commerceInventoryStore.inventoryClipboardEntries
                ) && commerceInventoryStore.supportsCreateInventoryLink {
                    Button {
                        handlePasteClipboardAsLink(into: currentFolderId)
                    } label: {
                        Image(systemName: "link.badge.plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(mutationBusy)
                    .accessibilityLabel(
                        L10n.Shell.InventoryExt.pasteAsLinkIntoFolderA11y.formatted(
                            in: locale,
                            ["folder": folderName]
                        )
                    )
                    .accessibilityIdentifier("inventory_toolbar_paste_as_link")
                }
            }
            if !multiSelectState.isMultiSelectMode {
                let activeCount = filterState.activeFilterCount + selectedAssetTypes.count
                Button {
                    showFilterSheet = true
                } label: {
                    HStack(spacing: theme.spacing(.compact)) {
                        Image(
                            systemName: activeCount > 0
                                ? "line.3.horizontal.decrease.circle.fill"
                                : "line.3.horizontal.decrease.circle"
                        )
                        if activeCount > 0 {
                            Text("\(activeCount)")
                                .linkpointFont(.caption2, weight: .semibold)
                        }
                    }
                    .frame(
                        minWidth: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints),
                        minHeight: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
                    )
                }
                .accessibilityLabel(L10n.Shell.InventoryExt.filterButton.key)
                .accessibilityIdentifier("inventory_filter_button")
            }
            if !multiSelectState.isMultiSelectMode && (canToggleDualPane || isDualPaneActive) {
                Button {
                    onToggleDualPane()
                } label: {
                    Image(systemName: isDualPaneActive ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                        .frame(
                            minWidth: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints),
                            minHeight: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
                        )
                }
                .accessibilityLabel(
                    isDualPaneActive
                        ? L10n.Shell.InventoryExt.splitViewExitA11y.key
                        : L10n.Shell.InventoryExt.splitViewEnterA11y.key
                )
                .accessibilityIdentifier("inventory_split_view_toggle")
            }
            #if os(macOS)
                if !multiSelectState.isMultiSelectMode {
                    Button {
                        openWindow(id: LinkpointDesktopWindow.inventory.id, value: UUID())
                    } label: {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .frame(
                                minWidth: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints),
                                minHeight: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
                            )
                    }
                    .accessibilityLabel(L10n.Shell.InventoryExt.newInventoryWindow.key)
                    .accessibilityIdentifier("inventory_new_window_button")
                }
            #endif
            if !multiSelectState.isMultiSelectMode {
                Button {
                    linkManagerRequest = LinkManagerLaunchRequest(
                        initialTab: .brokenLinks,
                        initialBrokenScope: .allInventory
                    )
                } label: {
                    Image(systemName: "link")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.LinkManager.auditBrokenLinksA11y.key)
                .accessibilityIdentifier("inventory_toolbar_broken_links")
            }
            if let targetFolderId = current,
               InventoryActionLogic.canCreateInCurrentFolder(
                   state: snapshot,
                   currentFolderId: targetFolderId,
                   isGlobalSearch: visible.isGlobalSearch,
                   isRecentView: viewMode == .recent,
                   isMultiSelectMode: multiSelectState.isMultiSelectMode,
                   isReadOnly: !commerceInventoryStore.hasActiveSession
               ) {
                Menu {
                    InventoryCreateNewMenuContent { kind in
                        handleCreateEntry(kind, in: targetFolderId)
                    }
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(mutationBusy)
                .accessibilityLabel(L10n.Shell.InventoryExt.createNewA11y.key)
                .accessibilityIdentifier("inventory_create_new_menu")
            }
            Button {
                if multiSelectState.isMultiSelectMode {
                    multiSelectState = multiSelectState.exited()
                } else {
                    multiSelectState = multiSelectState.entered()
                }
            } label: {
                Text(multiSelectState.isMultiSelectMode ? L10n.Shell.Common.done.key : L10n.Shell.InventoryExt.selectAction.key)
                    .linkpointFont(.subheadline)
                    .fontWeight(.medium)
                    .frame(
                        minWidth: CGFloat(InventoryMultiSelectBulkPolicy.touchTargetPt),
                        minHeight: CGFloat(InventoryMultiSelectBulkPolicy.touchTargetPt)
                    )
                    .linkpointPadding(.horizontal, .compact)
            }
            .disabled(isBulkRunning)
            .accessibilityLabel(
                multiSelectState.isMultiSelectMode
                    ? L10n.Shell.InventoryExt.doneSelectingA11y.key
                    : L10n.Shell.InventoryExt.selectItemsA11y.key
            )
            .accessibilityIdentifier(InventoryMultiSelectBulkPolicy.multiSelectToggleIdentifier)
        }
        .linkpointPadding(.horizontal, .cozy)
    }

    private func searchField(isGlobalSearch: Bool) -> some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        return VStack(spacing: theme.spacing(.compact)) {
            HStack(spacing: theme.spacing(.cozy)) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(L10n.Shell.Inventory.searchLoadedFoldersItems.key, text: $filterQuery)
                        .linkpointFont(.body)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !filterQuery.isEmpty {
                        Button {
                            filterQuery = ""
                            cancelDeepSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(minWidth: minTouch, minHeight: minTouch)
                        }
                        .accessibilityLabel(L10n.Inventory.clearSearch.key)
                    }
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.vertical, .cozy)
                .background(.secondary.opacity(0.12), in: theme.roundedRectangle(.small))
                // Bevel per-field adoption
                // (s2147): the inventory
                // search well takes the
                // s2066 text-field bevel
                // host (sunken, rimless,
                // enabled forwarded --
                // this field is never
                // disabled), following
                // s2138-s2146, c1201 and
                // c1202. The s2063 gate
                // keeps every
                // non-skeuomorph pack on
                // the secondary-opacity
                // well above unchanged;
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // so entry, the clear
                // button, the scope menu
                // sibling, and the touch
                // target are untouched.
                // Corner is the pack
                // cornerSmall floored at
                // 8 pt, 0 when the pack
                // geometry is
                // rectangular.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)

                Menu {
                    ForEach(InventorySearchScope.allCases, id: \.self) { scope in
                        Button {
                            filterState.searchScope = scope
                        } label: {
                            HStack {
                                Text(searchScopeLabel(scope))
                                if filterState.searchScope == scope {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: theme.spacing(.compact)) {
                        Text(searchScopeLabel(filterState.searchScope))
                            .linkpointFont(.caption)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .linkpointFont(.caption2)
                            .accessibilityHidden(true)
                    }
                    .linkpointPadding(.horizontal, .regular)
                    .frame(minWidth: minTouch, minHeight: minTouch)
                    .background(.secondary.opacity(0.12), in: theme.roundedRectangle(.small))
                }
                .accessibilityLabel(L10n.Shell.InventoryExt.filterSearchBySection.key)
                .accessibilityIdentifier("inventory_search_scope_menu")
            }
            .linkpointPadding(.horizontal, .relaxed)

            if isGlobalSearch {
                deepSearchBanner
            }
        }
        .linkpointPadding(.bottom, .compact)
    }

    private func searchScopeLabel(_ scope: InventorySearchScope) -> String {
        switch scope {
        case .all: return L10n.Shell.InventoryExt.modeAll.localized(in: locale)
        case .name: return L10n.Shell.InventoryExt.searchScopeName.localized(in: locale)
        case .description: return L10n.Shell.InventoryExt.searchScopeDescription.localized(in: locale)
        case .creator: return L10n.Shell.InventoryExt.searchScopeCreator.localized(in: locale)
        case .uuid: return L10n.Shell.InventoryExt.searchScopeUuid.localized(in: locale)
        }
    }

    private var activeFilterChipsRow: some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.cozy)) {
                ForEach(
                    [InventoryPermissionFilter.modifiable, .copyable, .transferable].filter {
                        filterState.permissionFilters.contains($0)
                    },
                    id: \.self
                ) { permission in
                    let label = permissionFilterLabel(permission)
                    activeFilterChip(
                        label: label,
                        identifier: "inventory_active_filter_\(permission)"
                    ) {
                        filterState.permissionFilters.remove(permission)
                    }
                }
                if filterState.creatorFilter != .all {
                    activeFilterChip(
                        label: creatorFilterLabel(filterState.creatorFilter),
                        identifier: "inventory_active_filter_creator"
                    ) {
                        filterState.creatorFilter = .all
                    }
                }
                if filterState.hasActiveLinkFilter {
                    activeFilterChip(
                        label: linkFilterLabel(
                            filterState.effectiveLinkFilter
                        ),
                        identifier: "inventory_active_filter_links"
                    ) {
                        filterState.linkFilter = nil
                    }
                }
                if filterState.searchScope != .all {
                    activeFilterChip(
                        label: searchScopeLabel(filterState.searchScope),
                        identifier: "inventory_active_filter_scope"
                    ) {
                        filterState.searchScope = .all
                    }
                }
                if filterState.dateFilter.isActive {
                    activeFilterChip(
                        label: dateFilterLabel(filterState.dateFilter),
                        identifier: "inventory_active_filter_date"
                    ) {
                        filterState.dateFilter = InventoryDateFilter()
                    }
                }
                Button {
                    filterState = filterState.resettingItemFilters()
                    selectedAssetTypes = []
                } label: {
                    Text(L10n.Shell.InventoryExt.filterReset.key)
                        .linkpointFont(.caption, weight: .semibold)
                        .linkpointPadding(.horizontal, .regular)
                        .frame(minHeight: minTouch)
                        .background(theme.scheme.error.color.opacity(0.12), in: Capsule())
                        .foregroundStyle(theme.scheme.error.color)
                }
                .buttonStyle(.linkpointFocusableCapsule)
                .accessibilityIdentifier("inventory_filter_reset")
            }
            .linkpointPadding(.horizontal, .relaxed)
        }
        .linkpointPadding(.bottom, .compact)
    }

    private func activeFilterChip(
        label: String,
        identifier: String,
        onRemove: @escaping () -> Void
    ) -> some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        return Button(action: onRemove) {
            HStack(spacing: theme.spacing(.compact)) {
                Text(label)
                    .linkpointFont(.caption)
                Image(systemName: "xmark.circle.fill")
                    .linkpointFont(.caption)
                    .accessibilityHidden(true)
            }
            .linkpointPadding(.horizontal, .regular)
            .frame(minHeight: minTouch)
            .background(Color.accentColor.opacity(0.16), in: Capsule())
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityLabel(
            L10n.Shell.InventoryExt.filterRemoveChipA11y.formatted(
                in: locale,
                ["filter": label]
            )
        )
        .accessibilityIdentifier(identifier)
    }

    private func permissionFilterLabel(_ permission: InventoryPermissionFilter) -> String {
        switch permission {
        case .modifiable: return L10n.Shell.InventoryExt.filterModify.localized(in: locale)
        case .copyable: return L10n.Shell.InventoryExt.filterCopy.localized(in: locale)
        case .transferable: return L10n.Shell.InventoryExt.filterTransfer.localized(in: locale)
        }
    }

    private func creatorFilterLabel(_ filter: InventoryCreatorFilter) -> String {
        switch filter {
        case .all: return L10n.Shell.InventoryExt.modeAll.localized(in: locale)
        case .createdByMe: return L10n.Shell.InventoryExt.filterCreatorMe.localized(in: locale)
        case .createdByOthers: return L10n.Shell.InventoryExt.filterCreatorOthers.localized(in: locale)
        }
    }

    private func linkFilterLabel(_ filter: InventoryLinkFilter) -> String {
        switch filter {
        case .include: return L10n.Shell.InventoryExt.filterLinksInclude.localized(in: locale)
        case .hide: return L10n.Shell.InventoryExt.filterLinksHide.localized(in: locale)
        case .onlyLinks: return L10n.Shell.InventoryExt.filterLinksOnly.localized(in: locale)
        }
    }

    private func dateFilterLabel(_ filter: InventoryDateFilter) -> String {
        if filter.sinceLogoff {
            return L10n.Shell.InventoryExt.filterSinceLogoff.localized(in: locale)
        }
        let direction = filter.direction == .newerThan
            ? L10n.Shell.InventoryExt.filterDateNewerThan.localized(in: locale)
            : L10n.Shell.InventoryExt.filterDateOlderThan.localized(in: locale)
        let parts = filter.ageComponents.map { part in
            let unit = part.isDays
                ? L10n.Shell.InventoryExt.filterDateDays.localized(in: locale)
                : L10n.Shell.InventoryExt.filterDateHours.localized(in: locale)
            return "\(part.value) \(unit)"
        }
        return ([direction] + parts).joined(separator: " ")
    }

    @ViewBuilder
    private var deepSearchBanner: some View {
        if isDeepSearching {
            HStack(spacing: theme.spacing(.regular)) {
                ProgressView()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    Text(
                        L10n.Shell.InventoryExt.searchingUnloadedProgress.formatted(
                            in: locale,
                            [
                                "completed": "\(deepSearchCompleted)",
                                "total": "\(max(deepSearchTotal, deepSearchCompleted))",
                            ]
                        )
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    if deepSearchTotal > 0 {
                        AccessibleDeterminateProgressView(
                            label: L10n.Shell.InventoryExt.searchingUnloadedFolders.localized(in: locale),
                            value: Double(deepSearchCompleted),
                            total: Double(max(deepSearchTotal, 1)),
                            valueText: L10n.Shell.InventoryExt.searchingUnloadedFoldersValue.formatted(
                                in: locale,
                                [
                                    "completed": "\(deepSearchCompleted)",
                                    "total": "\(max(deepSearchTotal, deepSearchCompleted))",
                                ]
                            ),
                            announce: true
                        )
                    }
                }
                Spacer()
                Button(L10n.Common.cancel.key, role: .cancel) {
                    cancelDeepSearch()
                }
                .linkpointFont(.subheadline)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(L10n.Shell.InventoryExt.cancelDeepSearch.key)
                .accessibilityIdentifier("inventory_deep_search_cancel")
            }
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPoliteStatus(
                deepSearchTotal == 0
                    ? L10n.Shell.InventoryExt.searchingUnloadedFolders.localized(in: locale)
                    : nil
            )
        } else {
            let unloadedCount = InventoryDeepSearchLogic.unloadedFolderCount(in: snapshot)
            if unloadedCount > 0 {
                let unloadedLabel = unloadedCount == 1
                    ? L10n.Shell.InventoryExt.searchUnloadedOne.localized(in: locale)
                    : L10n.Shell.InventoryExt.searchUnloadedMany.formatted(in: locale, ["count": "\(unloadedCount)"])
                HStack {
                    Button {
                        startDeepSearch()
                    } label: {
                        Label(
                            unloadedLabel,
                            systemImage: "arrow.down.circle"
                        )
                        .linkpointFont(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityLabel(unloadedLabel)
                    .accessibilityIdentifier("inventory_deep_search_start")
                }
                .linkpointPadding(.horizontal, .relaxed)
            }
        }
    }

    private func bulkSummaryBanner(message: String) -> some View {
        HStack(alignment: .center, spacing: theme.spacing(.cozy)) {
            Text(message)
                .linkpointFont(.caption)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(L10n.Common.dismiss.key) {
                bulkSummaryMessage = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: 44)
            .accessibilityIdentifier("inventory_bulk_summary_dismiss")
        }
        .linkpointPadding(.horizontal, .relaxed)
        .linkpointPadding(.vertical, .compact)
        .accessibilityIdentifier("inventory_bulk_summary_banner")
    }

    private func bulkActionToolbar(visible: InventoryVisibleEntries) -> some View {
        let visibleIds = visible.folders.map(\.id) + visible.items.map(\.id)
        let selectedTargets = InventoryMultiSelectBulkPolicy.resolveSelectedTargets(
            snapshot: snapshot,
            selectedIds: multiSelectState.selectedIds
        )
        let selectedFacts = commerceInventoryStore.bulkTargetFacts(for: selectedTargets)
        var capabilities = InventoryMultiSelectBulkPolicy.bulkCapabilities(facts: selectedFacts)
        if !commerceInventoryStore.supportsInventoryShare {
            capabilities.canShare = false
            capabilities.requiresNoCopyTransferConfirm = false
        }
        let plan = InventoryMultiSelectBulkPolicy.bulkBarPlan(
            state: multiSelectState,
            capabilities: capabilities,
            visibleIds: visibleIds,
            isRunning: isBulkRunning
        )
        let minTouch = CGFloat(plan.touchTargetPt)

        return VStack(spacing: theme.spacing(.none)) {
            Divider()
            if plan.showsProtectedHint {
                HStack(spacing: theme.spacing(.compact)) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(InventoryMultiSelectBulkPolicy.protectedHintText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .linkpointPadding(.horizontal, .relaxed)
                .linkpointPadding(.top, .cozy)
                .accessibilityIdentifier("inventory_bulk_protected_hint")
            }
            HStack(spacing: theme.spacing(.cozy)) {
                if plan.isRunning, let progress = bulkProgressText {
                    ProgressView()
                        .accessibilityHidden(true)
                        .linkpointPadding(.trailing, .compact)
                    Text(progress)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("inventory_bulk_progress")
                } else {
                    Text(plan.countText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("inventory_bulk_count")
                }
                Spacer()
                Button(L10n.Shell.InventoryExt.selectAllAction.key) {
                    multiSelectState = multiSelectState.selectedAll(visibleIds: visibleIds)
                }
                .linkpointFont(.subheadline)
                .frame(minWidth: minTouch, minHeight: minTouch)
                .disabled(!plan.selectAllEnabled)
                .accessibilityIdentifier("inventory_bulk_select_all")

                Button(L10n.Common.clear.key) {
                    multiSelectState = multiSelectState.cleared()
                }
                .linkpointFont(.subheadline)
                .frame(minWidth: minTouch, minHeight: minTouch)
                .disabled(!plan.clearEnabled)
                .accessibilityIdentifier("inventory_bulk_clear")
            }
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPoliteStatus(plan.isRunning ? bulkProgressText : nil)

            let capturedCopyItems = InventoryActionLogic.captureSelection(
                state: snapshot,
                items: selectedTargets.compactMap { target in
                    if case .item(let item) = target { return item }
                    return nil
                }
            )
            if !plan.enabledActions.isEmpty || !capturedCopyItems.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.regular)) {
                        if !capturedCopyItems.isEmpty {
                            Button {
                                handleBulkCopy(capturedCopyItems)
                            } label: {
                                Label(
                                    L10n.Shell.InventoryExt.copyAction.key,
                                    systemImage: "doc.on.doc"
                                )
                                .linkpointFont(.subheadline)
                                .linkpointPadding(.horizontal, .regular)
                                .frame(minWidth: minTouch, minHeight: minTouch)
                                .background(
                                    Color.secondary.opacity(0.12),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                            .disabled(plan.isRunning)
                            .accessibilityLabel(
                                L10n.Shell.InventoryExt.copyAction.key
                            )
                            .accessibilityIdentifier("inventory_bulk_copy")
                        }
                        if isDualPaneActive,
                           let destId = otherPaneFolderId,
                           !selectedTargets.isEmpty,
                           InventoryMultiSelectBulkPolicy.isValidBulkMoveDestination(
                               snapshot: snapshot,
                               targets: selectedTargets,
                               destinationId: destId
                           ) {
                            Button {
                                runBulkAction(.move, destinationId: destId)
                            } label: {
                                Label(
                                    L10n.Shell.InventoryExt.moveToOtherPane.key,
                                    systemImage: "arrow.left.arrow.right.square"
                                )
                                .linkpointFont(.subheadline)
                                .linkpointPadding(.horizontal, .regular)
                                .frame(minWidth: minTouch, minHeight: minTouch)
                                .background(
                                    Color.secondary.opacity(0.12),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.linkpointFocusableCapsule)
                            .foregroundStyle(Color.accentColor)
                            .disabled(plan.isRunning)
                            .accessibilityLabel(L10n.Shell.InventoryExt.moveToOtherPane.key)
                            .accessibilityIdentifier("inventory_bulk_move_to_other_pane")
                        }
                        ForEach(plan.enabledActions, id: \.self) { action in
                            Button(role: action == .deleteToTrash ? .destructive : nil) {
                                handleBulkActionTap(action)
                            } label: {
                                Label(action.label, systemImage: bulkActionIcon(action))
                                    .linkpointFont(.subheadline)
                                    .linkpointPadding(.horizontal, .regular)
                                    .frame(minWidth: minTouch, minHeight: minTouch)
                                    .background(
                                        action == .deleteToTrash
                                            ? theme.scheme.error.color.opacity(0.12)
                                            : Color.secondary.opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(action == .deleteToTrash ? theme.scheme.error.color : Color.accentColor)
                            .disabled(plan.isRunning)
                            .accessibilityLabel(action.label)
                            .accessibilityIdentifier("inventory_bulk_\(action.rawValue)")
                        }
                    }
                    .linkpointPadding(.horizontal, .relaxed)
                    .linkpointPadding(.bottom, .cozy)
                }
            }
        }
        .background(theme.translucentBarStyle(reduceTransparency: reduceTransparency))
    }

    private func bulkActionIcon(_ action: InventoryBulkAction) -> String {
        switch action {
        case .move: return "folder"
        case .deleteToTrash: return "trash"
        case .wearOrAdd: return "tshirt"
        case .detach: return "xmark.circle"
        case .share: return "gift"
        }
    }

    private func handleBulkActionTap(_ action: InventoryBulkAction) {
        switch action {
        case .move:
            moveSearchQuery = ""
            moveRequest = .bulk(multiSelectState.bulkSelection(in: snapshot))
        case .deleteToTrash:
            confirmBulkDeleteToTrash = true
        case .wearOrAdd:
            runBulkAction(.wearOrAdd)
        case .detach:
            runBulkAction(.detach)
        case .share:
            guard commerceInventoryStore.supportsInventoryShare else { return }
            showBulkSharePicker = true
        }
    }

    private var viewModeBinding: Binding<InventoryRecentViewMode> {
        Binding(
            get: { viewMode },
            set: { newMode in
                guard newMode != viewMode else { return }
                let previousMode = viewMode
                let clearsPath = newMode == .received
                    || previousMode == .received
                recordNavigation(to: navigationLocation(
                    mode: newMode, path: clearsPath ? [] : path))
                viewMode = newMode
                if clearsPath {
                    path = []
                    loading = false
                }
            }
        )
    }

    /// The filter-tab row — the iOS form of the pc's
    /// JToggleButton tab row: a horizontally scrolling pill row
    /// (the 8 tabs never fit a phone width side by side), one
    /// Segmented All/Recent/Received control + A-Z / Newest sort toggle driven by
    /// `InventoryRecentGivePolicy` (44pt minimum touch target).
    private var recentAndSortBar: some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        return HStack(spacing: theme.spacing(.cozy)) {
            Picker(L10n.Shell.InventoryExt.inventoryMode.key, selection: viewModeBinding) {
                Text(L10n.Shell.InventoryExt.modeAll.key).tag(InventoryRecentViewMode.all)
                Text(L10n.Shell.InventoryExt.modeRecent.key).tag(InventoryRecentViewMode.recent)
                Text(L10n.Shell.InventoryExt.modeReceived.key).tag(InventoryRecentViewMode.received)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: minTouch)
            .accessibilityIdentifier("inventory_view_mode_picker")

            Button {
                sortOrder = sortOrder == .nameAscending ? .newestFirst : .nameAscending
            } label: {
                Label(
                    sortOrder == .nameAscending ? L10n.Shell.InventoryExt.sortAZ.key : L10n.Shell.InventoryExt.sortNewest.key,
                    systemImage: sortOrder == .nameAscending ? "textformat.abc" : "clock"
                )
                .linkpointFont(.caption)
                .linkpointPadding(.horizontal, .regular)
                .frame(minHeight: minTouch)
                .background(.secondary.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                sortOrder == .nameAscending ? L10n.Shell.InventoryExt.sortAZA11y.key : L10n.Shell.InventoryExt.sortNewestA11y.key
            )
            .accessibilityIdentifier("inventory_sort_toggle")
        }
        .linkpointPadding(.horizontal, .relaxed)
        .linkpointPadding(.bottom, .compact)
    }

    private var recentWindowBar: some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        let unloadedCount = commerceInventoryStore.unloadedInventoryFolderCount()
        return VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: theme.spacing(.cozy)) {
                    ForEach(InventoryRecentTimeWindow.allCases, id: \.self) { window in
                        let selected = recentWindow == window
                        Button {
                            recentWindow = window
                        } label: {
                            Text(recentWindowTitle(window))
                                .linkpointFont(.caption)
                                .linkpointPadding(.horizontal, .regular)
                                .frame(minHeight: minTouch)
                                .background(
                                    selected ? Color.accentColor : Color.secondary.opacity(0.12),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? theme.scheme.onPrimary.color : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("inventory_recent_window_\(recentWindowIdentifier(window))")
                    }
                }
                .linkpointPadding(.horizontal, .relaxed)
            }
            if unloadedCount > 0 {
                let unloadedHint = unloadedCount == 1
                    ? L10n.Shell.InventoryExt.unloadedNotInRecentOne.localized(in: locale)
                    : L10n.Shell.InventoryExt.unloadedNotInRecentMany.formatted(in: locale, ["count": "\(unloadedCount)"])
                Text(unloadedHint)
                    .linkpointFont(.caption2)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.horizontal, .relaxed)
                    .accessibilityIdentifier("inventory_recent_unloaded_hint")
            }
        }
        .linkpointPadding(.bottom, .compact)
    }

    private var assetTypeChipsRow: some View {
        let minTouch = CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.cozy)) {
                ForEach(InventoryRecentGivePolicy.assetTypeChips, id: \.assetType) { chip in
                    let isSelected = selectedAssetTypes.contains(chip.assetType)
                    Button {
                        selectedAssetTypes = InventoryRecentGivePolicy.togglingChip(
                            chip,
                            in: selectedAssetTypes
                        )
                    } label: {
                        Text(assetChipLabel(for: chip))
                            .linkpointFont(.caption)
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: minTouch)
                            .background(
                                isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? theme.scheme.onPrimary.color : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("inventory_chip_\(chip.assetType)")
                }
            }
            .linkpointPadding(.horizontal, .relaxed)
        }
        .linkpointPadding(.bottom, .compact)
    }

    private func recentWindowTitle(_ window: InventoryRecentTimeWindow) -> String {
        switch window {
        case .sinceLogin: return L10n.Shell.InventoryExt.windowSinceLogin.localized(in: locale)
        case .last24Hours: return L10n.Shell.InventoryExt.window24Hours.localized(in: locale)
        case .last7Days: return L10n.Shell.InventoryExt.window7Days.localized(in: locale)
        case .last30Days: return L10n.Shell.InventoryExt.window30Days.localized(in: locale)
        }
    }

    private func recentWindowIdentifier(_ window: InventoryRecentTimeWindow) -> String {
        switch window {
        case .sinceLogin: return "since_login"
        case .last24Hours: return "24h"
        case .last7Days: return "7d"
        case .last30Days: return "30d"
        }
    }

    private func assetChipLabel(for chip: InventoryAssetTypeChip) -> String {
        switch chip.assetType {
        case 5: return L10n.Shell.InventoryExt.chipClothing.localized(in: locale)
        case 6: return L10n.Shell.InventoryExt.chipObject.localized(in: locale)
        case 3: return L10n.Shell.InventoryExt.chipLandmark.localized(in: locale)
        case 7: return L10n.Shell.InventoryExt.chipNotecard.localized(in: locale)
        case 0: return L10n.Shell.InventoryExt.chipTexture.localized(in: locale)
        case 20: return L10n.Shell.InventoryExt.chipAnimation.localized(in: locale)
        case 21: return L10n.Shell.InventoryExt.chipGesture.localized(in: locale)
        case 10: return L10n.Shell.InventoryExt.chipScript.localized(in: locale)
        case 1: return L10n.Shell.InventoryExt.chipSound.localized(in: locale)
        default: return AssetTypeLabels.localized(in: locale).inventoryLabel(for: chip.assetType)
        }
    }

    /// tap switches the tab and re-renders the list. The
    /// selected tab is a filled accent pill; the rest are
    /// bordered. 44 pt touch floor throughout.
    private var filterTabRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.cozy)) {
                ForEach(InventoryFilterTab.allCases) { tab in
                    Button {
                        filterTab = tab
                    } label: {
                        Text(tab.label)
                            .linkpointFont(.subheadline)
                            .linkpointPadding(.horizontal, .regular)
                            .linkpointPadding(.vertical, .cozy)
                            .frame(minHeight: 44)
                            .background(
                                filterTab == tab ? Color.accentColor : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundStyle(filterTab == tab ? theme.scheme.onPrimary.color : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.InventoryExt.filterA11y.formatted(in: locale, ["tab": tab.label]))
                    .accessibilityAddTraits(filterTab == tab ? [.isButton, .isSelected] : .isButton)
                }
            }
            .linkpointPadding(.horizontal, .relaxed)
        }
        .linkpointPadding(.bottom, .compact)
    }

    private var emptyState: some View {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let message: String
        if viewMode == .received && path.isEmpty {
            if filterTab != .all {
                message = q.isEmpty
                    ? "No \(filterTab.label) items in Received Items."
                    : "No \(filterTab.label) items in Received Items match \"\(q)\"."
            } else {
                message = q.isEmpty ? "No received items yet." : "No received items match \"\(q)\"."
            }
        } else if filterTab != .all {
            message = q.isEmpty
                ? "No \(filterTab.label) items here."
                : "No \(filterTab.label) items match \"\(q)\"."
        } else {
            message = q.isEmpty ? "This folder is empty." : "No loaded folders or items match \"\(q)\"."
        }
        return VStack(spacing: theme.spacing(.regular)) {
            Spacer()
            Text(message)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .linkpointPadding(.horizontal, .spacious)
            if viewMode == .received && path.isEmpty,
               let offer = MarketplacePolicy.offer(
                   url: commerceInventoryStore.marketplaceUrl,
                   placement: .inventoryReceivedEmptyState
               ) {
                MarketplaceShopButton(
                    offer: offer,
                    isProminent: true,
                    isDisabled: presentedMarketplace != nil
                ) {
                    launchMarketplace(offer)
                }
                .linkpointPadding(.horizontal, .spacious)
            }
            Spacer()
        }
    }

    private func launchMarketplace(_ offer: MarketplaceOffer) {
        switch MarketplacePolicy.launchDecision(
            offer: offer,
            sheetPresented: presentedMarketplace != nil
        ) {
        case .present(let url):
            presentedMarketplace = MarketplaceSheetURL(url: url)
        case .ignoreDuplicateTap, .unavailable:
            break
        }
    }

    private var reduceMotion: Bool {
        accessibilityReduceMotion || linkpointReduceMotion
    }

    private func entryList(visible: InventoryVisibleEntries) -> some View {
        let isGlobalSearch = visible.isGlobalSearch
        let inMultiSelect = multiSelectState.isMultiSelectMode
        return ScrollViewReader { proxy in
            entryListContent(
                visible: visible,
                isGlobalSearch: isGlobalSearch,
                inMultiSelect: inMultiSelect,
                proxy: proxy
            )
        }
    }

    // Session 1604: macOS type-check timeout at entryList
    // (1696); rows and the list modifier chain are separate
    // expressions now, order and modifiers unchanged.
    private func entryListContent(
        visible: InventoryVisibleEntries,
        isGlobalSearch: Bool,
        inMultiSelect: Bool,
        proxy: ScrollViewProxy
    ) -> some View {
        List {
            folderRows(
                visible: visible,
                isGlobalSearch: isGlobalSearch,
                inMultiSelect: inMultiSelect
            )
            itemRows(
                visible: visible,
                isGlobalSearch: isGlobalSearch,
                inMultiSelect: inMultiSelect
            )
        }
        .listStyle(.plain)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        containerWidth = Double(geometry.size.width)
                    }
                    .onChange(of: geometry.size.width) { _, width in
                        containerWidth = Double(width)
                    }
            }
        }
        .refreshable {
            await refreshCurrentFolder()
        }
        .onChange(of: pendingScrollTargetId) { _, targetId in
            guard let targetId else { return }
            scrollToRevealedRow(targetId, visible: visible, proxy: proxy)
        }
        .onChange(of: visible.folders.map(\.id)) { _, _ in
            if let targetId = pendingScrollTargetId {
                scrollToRevealedRow(targetId, visible: visible, proxy: proxy)
            }
        }
        .onChange(of: visible.items.map(\.id)) { _, _ in
            if let targetId = pendingScrollTargetId {
                scrollToRevealedRow(targetId, visible: visible, proxy: proxy)
            }
        }
        .onAppear {
            if let targetId = pendingScrollTargetId {
                scrollToRevealedRow(targetId, visible: visible, proxy: proxy)
            }
        }
    }

    @ViewBuilder
    private func folderRows(
        visible: InventoryVisibleEntries,
        isGlobalSearch: Bool,
        inMultiSelect: Bool
    ) -> some View {
        ForEach(visible.folders) { folder in
            let isProtected = InventoryMultiSelectBulkPolicy.isProtectedForBulk(
                snapshot: snapshot,
                folder: folder,
                activeMarketplaceVersionFolderIds: commerceInventoryStore.activeMarketplaceVersionFolderIds
            )
            InventoryFolderRow(
                folder: folder,
                snapshot: snapshot,
                showLocation: isGlobalSearch,
                isSelecting: inMultiSelect,
                isSelected: multiSelectState.contains(folder.id),
                isProtected: isProtected,
                onTap: {
                    switch InventoryMultiSelectBulkPolicy.rowTapDecision(state: multiSelectState) {
                    case .toggleSelection:
                        multiSelectState = multiSelectState.toggled(folder.id)
                    case .inspect:
                        highlightClearTask?.cancel()
                        highlightedEntryId = nil
                        if isGlobalSearch {
                            let targetPath =
                                snapshot.navigationPathTo(folder.id)
                            recordNavigation(to: navigationLocation(
                                mode: viewMode, path: targetPath))
                            path = targetPath
                            filterQuery = ""
                        } else {
                            recordNavigation(to: navigationLocation(
                                mode: viewMode,
                                path: path + [folder.id]))
                            path.append(folder.id)
                        }
                    }
                },
                onLongPress: {
                    if multiSelectState.isMultiSelectMode {
                        multiSelectState = multiSelectState.toggled(folder.id)
                    } else {
                        multiSelectState = multiSelectState.entered(initialId: folder.id)
                    }
                },
                onOpenActions: {
                    activeSheetTarget = .folder(folder)
                }
            )
            .id(folder.id)
            .listRowBackground(
                highlightedEntryId == folder.id
                    ? theme.scheme.primaryContainer.color.opacity(0.45)
                    : Color.clear
            )
        }
    }

    @ViewBuilder
    private func itemRows(
        visible: InventoryVisibleEntries,
        isGlobalSearch: Bool,
        inMultiSelect: Bool
    ) -> some View {
        ForEach(visible.items) { item in
            itemRow(item, isGlobalSearch: isGlobalSearch, inMultiSelect: inMultiSelect)
        }
    }

    // Session 1606: macOS type-check timeout at itemRows (1839);
    // the row, its drag payload/enabled state, background, and
    // tap handlers are separate expressions now, order and
    // modifiers unchanged.
    private func itemRow(
        _ item: InventoryItemInfo,
        isGlobalSearch: Bool,
        inMultiSelect: Bool
    ) -> some View {
        InventoryItemRow(
            item: item,
            snapshot: snapshot,
            showLocation: isGlobalSearch,
            isFavourite: commerceInventoryStore.isInventoryFavourite(itemId: item.id),
            isSelecting: inMultiSelect,
            isSelected: multiSelectState.contains(item.id),
            onPrimaryTap: { itemPrimaryTap(item) },
            onLongPress: { itemLongPress(item) },
            onOpenActions: { activeSheetTarget = .item(item) }
        )
        .id(item.id)
        .cockpitInventoryDragSource(
            payload: itemDragPayload(item),
            enabled: itemDragEnabled(inMultiSelect: inMultiSelect)
        )
        .listRowBackground(itemRowBackground(item))
    }

    private func itemPrimaryTap(_ item: InventoryItemInfo) {
        switch InventoryMultiSelectBulkPolicy.rowTapDecision(state: multiSelectState) {
        case .toggleSelection:
            multiSelectState = multiSelectState.toggled(item.id)
        case .inspect:
            handlePrimaryItemTap(item)
        }
    }

    private func itemLongPress(_ item: InventoryItemInfo) {
        if multiSelectState.isMultiSelectMode {
            multiSelectState = multiSelectState.toggled(item.id)
        } else {
            multiSelectState = multiSelectState.entered(initialId: item.id)
        }
    }

    private func itemDragPayload(_ item: InventoryItemInfo) -> CockpitDragDropPolicy.Payload {
        CockpitDragDropPolicy.Payload(
            itemId: item.id.uuidString,
            assetKind: CockpitDragDropPolicy.assetKind(forAssetType: item.assetType),
            name: item.name,
            canTransfer: item.canOwnerTransfer,
            isCopyable: item.canOwnerCopy
        )
    }

    private func itemDragEnabled(inMultiSelect: Bool) -> Bool {
        AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
            availableWidth: containerWidth,
            isMultiSelectMode: inMultiSelect,
            busy: mutationBusy || loading
        )
    }

    private func itemRowBackground(_ item: InventoryItemInfo) -> Color {
        highlightedEntryId == item.id
            ? theme.scheme.primaryContainer.color.opacity(0.45)
            : Color.clear
    }

    private func scrollToRevealedRow(
        _ targetId: UUID,
        visible: InventoryVisibleEntries,
        proxy: ScrollViewProxy
    ) {
        let isPresent = visible.folders.contains { $0.id == targetId }
            || visible.items.contains { $0.id == targetId }
        guard isPresent else { return }
        if reduceMotion {
            proxy.scrollTo(targetId, anchor: .center)
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(targetId, anchor: .center)
            }
        }
        pendingScrollTargetId = nil
    }

    private func consumePendingRevealIfNeeded() {
        guard let request = commerceInventoryStore.consumePendingInventoryReveal() else {
            return
        }
        applyRevealRequest(request)
    }

    private func handleFindOriginal(for item: InventoryItemInfo) {
        let resolution = InventoryFindOriginalPolicy.resolve(state: snapshot, item: item)
        switch InventoryFindOriginalPolicy.presentation(for: resolution, linkName: item.name) {
        case .navigate(let targetId, let isFolder, let navigationPath):
            let request = InventoryRevealRequest(
                targetId: targetId,
                isFolder: isFolder,
                containerFolderId: navigationPath.last ?? snapshot.rootId,
                navigationPath: navigationPath,
                isInLibrary: false,
                label: item.name
            )
            applyRevealRequest(request)
        case .libraryUnsupported(let message), .stillLoading(let message), .brokenLink(let message):
            highlightClearTask?.cancel()
            highlightedEntryId = nil
            error = message
        }
    }

    private func applyRevealRequest(_ request: InventoryRevealRequest) {
        // Session 1852 (c984): a reveal jump is a navigation;
        // record it so Back returns to where the user was.
        recordNavigation(to: InventoryNavigationLocation(
            tab: .all, path: request.navigationPath))
        // Clear active search and filters so the original row is visible.
        filterQuery = ""
        filterTab = .all
        viewMode = .all
        selectedAssetTypes = []
        error = nil
        path = request.navigationPath

        if let containerId = request.containerFolderId,
           !snapshot.loaded.contains(containerId) {
            commerceInventoryStore.fetchInventoryFolder(id: containerId) { _ in }
        }

        highlightClearTask?.cancel()
        if reduceMotion {
            highlightedEntryId = request.targetId
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                highlightedEntryId = request.targetId
            }
        }
        pendingScrollTargetId = request.targetId

        highlightClearTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2_500))
            guard !Task.isCancelled else { return }
            if reduceMotion {
                highlightedEntryId = nil
            } else {
                withAnimation(.easeOut(duration: 0.35)) {
                    highlightedEntryId = nil
                }
            }
        }
    }

    // MARK: - Behaviour

    private func handlePrimaryItemTap(_ item: InventoryItemInfo) {
        switch InventoryActionLogic.primaryTapDecision(item) {
        case .openLandmarkTeleportConfirm:
            inspectingLandmark = item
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
    private func runMutation(
        _ actionLabel: String,
        undoCommand: InventoryUndoCommand? = nil,
        _ work: @escaping (@escaping (Error?) -> Void) -> Void
    ) {
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        work { err in
            Task { @MainActor in
                mutationBusy = false
                if let err {
                    error = err.localizedDescription
                } else {
                    // Session 1853: record only on success;
                    // permanent operations never pass a
                    // command, as on Android.
                    if let undoCommand {
                        undoState = undoState.record(undoCommand)
                    }
                    commerceInventoryStore.refreshInventorySnapshot()
                }
            }
        }
    }

    // MARK: - Undo/redo executor (session 1853, c985 plan)

    /// Executes the top undo/redo plan through the
    /// existing inventory verbs, in plan order. Bulk plan
    /// actions run as sequential singles (iOS has no bulk
    /// verb; the bulk executor does the same). Resolution
    /// follows Android: applied when at least one target
    /// applied, failed when every verb errored (stacks
    /// untouched, retryable), stale when the plan had no
    /// live targets.
    /// Session 1858: resolve undo feedback through the
    /// catalog in the pane locale (Android getString with
    /// the localized action label as {name}); the policy
    /// English fallback covers a bundle miss.
    private func undoFeedbackMessage(
        _ feedback: InventoryUndoFeedbackPolicy.Feedback
    ) -> String {
        let key = L10nKey(rawValue: feedback.messageKey)
        guard let labelKey = feedback.actionLabelKey else {
            let resolved = key.localized(in: locale)
            return resolved == feedback.messageKey
                ? feedback.fallbackMessage : resolved
        }
        let label = L10nKey(rawValue: labelKey)
            .localized(in: locale)
        let resolved = key.formatted(
            in: locale, ["name": label])
        return resolved.contains("{name}")
            || resolved == feedback.messageKey
            ? feedback.fallbackMessage : resolved
    }

    private func runUndoRedo(redo: Bool) {
        guard !mutationBusy, !isBulkRunning else { return }
        guard let plan = redo
            ? undoState.planRedo(snapshot)
            : undoState.planUndo(snapshot)
        else { return }
        if plan.isStale {
            undoState = undoState.resolving(plan, .stale)
            // Cycle 989: Android StaleTarget snackbar;
            // was a silent drop on iOS.
            bulkSummaryMessage =
                InventoryUndoFeedbackPolicy.feedback(
                    redo: redo, resolution: .stale,
                    command: plan.command)
                .map(undoFeedbackMessage)
            return
        }
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        Task { @MainActor in
            var applied = 0
            var failed = 0
            for action in plan.actions {
                let outcome = await executeUndoAction(action)
                applied += outcome.applied
                failed += outcome.failed
            }
            mutationBusy = false
            let resolution: InventoryUndoResolution =
                applied > 0 ? .applied
                : (failed > 0 ? .failed : .stale)
            undoState = undoState.resolving(plan, resolution)
            // Cycle 989: Android Applied/StaleTarget
            // snackbar via the bulk-summary banner host;
            // .failed keeps the error line only.
            if let feedback =
                InventoryUndoFeedbackPolicy.feedback(
                    redo: redo, resolution: resolution,
                    command: plan.command) {
                bulkSummaryMessage =
                    undoFeedbackMessage(feedback)
            }
            if resolution == .failed {
                error = redo ? "Redo failed" : "Undo failed"
            }
            commerceInventoryStore.refreshInventorySnapshot()
        }
    }

    private func executeUndoAction(
        _ action: InventoryUndoAction
    ) async -> (applied: Int, failed: Int) {
        func verb(
            _ work: (@escaping (Error?) -> Void) -> Void
        ) async -> Bool {
            await withCheckedContinuation { continuation in
                work { err in
                    continuation.resume(returning: err == nil)
                }
            }
        }
        func tally(_ ok: Bool) -> (applied: Int, failed: Int) {
            ok ? (1, 0) : (0, 1)
        }
        func restore(id: UUID, isFolder: Bool) async -> Bool {
            let target: InventoryTarget?
            if isFolder {
                target = snapshot.folders[id].map { .folder($0) }
            } else {
                target = snapshot.findItem(id: id).map { .item($0) }
            }
            guard let target else { return false }
            return await withCheckedContinuation { continuation in
                commerceInventoryStore.restoreFromTrash(
                    target: target
                ) { result in
                    if case .success = result {
                        continuation.resume(returning: true)
                    } else {
                        continuation.resume(returning: false)
                    }
                }
            }
        }
        switch action {
        case .renameFolder(let id, let name):
            return tally(await verb {
                commerceInventoryStore.renameInventoryFolder(
                    folderId: id, newName: name, completion: $0)
            })
        case .renameItem(let id, let name):
            return tally(await verb {
                commerceInventoryStore.renameInventoryItem(
                    itemId: id, newName: name, completion: $0)
            })
        case .moveFolder(let id, let destinationFolderId):
            return tally(await verb {
                commerceInventoryStore.moveInventoryFolder(
                    folderId: id, newParentId: destinationFolderId,
                    completion: $0)
            })
        case .moveItem(let id, let destinationFolderId):
            return tally(await verb {
                commerceInventoryStore.moveInventoryItem(
                    itemId: id, newFolderId: destinationFolderId,
                    completion: $0)
            })
        case .moveBulk(let folderIds, let itemIds,
                       let destinationFolderId):
            var applied = 0
            var failed = 0
            for id in folderIds {
                let outcome = await executeUndoAction(
                    .moveFolder(id: id,
                                destinationFolderId: destinationFolderId))
                applied += outcome.applied
                failed += outcome.failed
            }
            for id in itemIds {
                let outcome = await executeUndoAction(
                    .moveItem(id: id,
                              destinationFolderId: destinationFolderId))
                applied += outcome.applied
                failed += outcome.failed
            }
            return (applied, failed)
        case .trashFolder(let id):
            return tally(await verb {
                commerceInventoryStore.trashInventoryFolder(
                    folderId: id, completion: $0)
            })
        case .trashItem(let id):
            return tally(await verb {
                commerceInventoryStore.trashInventoryItem(
                    itemId: id, completion: $0)
            })
        case .trashBulk(let folderIds, let itemIds):
            var applied = 0
            var failed = 0
            for id in folderIds {
                let outcome = await executeUndoAction(
                    .trashFolder(id: id))
                applied += outcome.applied
                failed += outcome.failed
            }
            for id in itemIds {
                let outcome = await executeUndoAction(
                    .trashItem(id: id))
                applied += outcome.applied
                failed += outcome.failed
            }
            return (applied, failed)
        case .restoreFolderFromTrash(let id):
            return tally(await restore(id: id, isFolder: true))
        case .restoreItemFromTrash(let id):
            return tally(await restore(id: id, isFolder: false))
        case .restoreBulkFromTrash(let folderIds, let itemIds):
            var applied = 0
            var failed = 0
            for id in folderIds {
                let outcome = await executeUndoAction(
                    .restoreFolderFromTrash(id: id))
                applied += outcome.applied
                failed += outcome.failed
            }
            for id in itemIds {
                let outcome = await executeUndoAction(
                    .restoreItemFromTrash(id: id))
                applied += outcome.applied
                failed += outcome.failed
            }
            return (applied, failed)
        }
    }

    private func handleCreateEntry(_ kind: InventoryCreateItemKind, in folderId: UUID) {
        switch kind {
        case .folder:
            newFolderName = ""
            createFolderParentId = folderId
        case .notecard:
            notecardEditorMode = .create(folderId: folderId)
        case .script, .gesture, .material, .clothing, .bodyPart, .settings:
            guard !mutationBusy else { return }
            mutationBusy = true
            error = nil
            canRetryInventoryLoad = false
            Task { @MainActor in
                defer { mutationBusy = false }
                do {
                    let result = try await commerceInventoryStore.createInventoryEntry(
                        kind: kind,
                        in: folderId
                    )
                    commerceInventoryStore.refreshInventorySnapshot()
                    if case .item(let created) = result {
                        highlightedEntryId = created.id
                        switch kind {
                        case .script:
                            editingScriptTarget = .inventoryScript(item: created)
                        case .gesture:
                            editingGestureItem = created
                        default:
                            break
                        }
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func handleBulkCopy(_ captured: [InventoryClipboardItem]) {
        let items = captured.compactMap { snapshot.findItem(id: $0.itemId) }
        let count = commerceInventoryStore
            .copySelectionToInventoryClipboard(items)
        guard count > 0 else { return }
        if count == 1, let first = captured.first {
            bulkSummaryMessage = L10n.Shell.InventoryExt
                .copiedToClipboardNotice.formatted(
                    in: locale, ["name": first.name]
                )
        } else {
            bulkSummaryMessage = L10n.Shell.InventoryExt
                .copiedManyToClipboardNotice.formatted(
                    in: locale, ["count": String(count)]
                )
        }
        multiSelectState = multiSelectState.exited()
    }

    private func handlePasteClipboard(into folderId: UUID) {
        let entries = commerceInventoryStore.inventoryClipboardEntries
        let itemName = entries.first?.name ?? ""
        let folderName = snapshot.folders[folderId]?.name
            ?? L10n.Shell.InventoryExt.inventoryRootFallback.localized(in: locale)
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        Task { @MainActor in
            let result = await commerceInventoryStore
                .pasteClipboardItems(into: folderId)
            mutationBusy = false
            if result.pasted == 0, let err = result.error {
                error = InventoryClipboardPasteAndTextureClipLabels
                    .localized(in: locale)
                    .pasteFailureMessage(
                        detail: err.localizedDescription
                    )
            } else if result.pasted == 1 {
                bulkSummaryMessage = L10n.Shell.InventoryExt
                    .pastedIntoFolderNotice.formatted(
                        in: locale,
                        ["name": itemName, "folder": folderName]
                    )
            } else {
                bulkSummaryMessage = L10n.Shell.InventoryExt
                    .pastedManyIntoFolderNotice.formatted(
                        in: locale,
                        ["count": String(result.pasted), "folder": folderName]
                    )
            }
        }
    }

    private func handlePasteClipboardAsLink(into folderId: UUID) {
        let entries = commerceInventoryStore.inventoryClipboardEntries
        let itemName = entries.first?.name ?? ""
        let folderName = snapshot.folders[folderId]?.name
            ?? L10n.Shell.InventoryExt.inventoryRootFallback.localized(in: locale)
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        Task { @MainActor in
            let result = await commerceInventoryStore
                .pasteClipboardAsLinks(into: folderId)
            mutationBusy = false
            switch result {
            case .success(let count) where count == 1:
                bulkSummaryMessage = L10n.Shell.InventoryExt
                    .pastedLinkIntoFolderNotice.formatted(
                        in: locale,
                        ["name": itemName, "folder": folderName]
                    )
            case .success(let count):
                bulkSummaryMessage = L10n.Shell.InventoryExt
                    .pastedLinkManyIntoFolderNotice.formatted(
                        in: locale,
                        ["count": String(count), "folder": folderName]
                    )
            case .failure(let err):
                error = InventoryClipboardPasteAndTextureClipLabels
                    .localized(in: locale)
                    .pasteAsLinkFailureMessage(
                        detail: err.localizedDescription
                    )
            }
        }
    }

    private func handleRestoreFromTrash(_ target: InventoryTarget) {
        mutationBusy = true
        error = nil
        canRetryInventoryLoad = false
        commerceInventoryStore.restoreFromTrash(target: target) { result in
            Task { @MainActor in
                mutationBusy = false
                switch result {
                case .success(let destination):
                    bulkSummaryMessage = L10n.Shell.InventoryExt.restoredFromTrashNotice.formatted(
                        in: locale,
                        ["name": target.name, "folder": destination.folderName]
                    )
                case .failure(let err):
                    error = err.localizedDescription
                }
            }
        }
    }

    /// Executes a throttled, sequential bulk action driven by
    /// `InventoryMultiSelectBulkPolicy.executionPlan(action:facts:transport:)`,
    /// preserving ancestor deduplication, inline progress, clean cancellation on
    /// disappear, and partial-failure selection retention.
    private func runBulkAction(
        _ action: InventoryBulkAction,
        destinationId: UUID? = nil,
        recipientId: UUID? = nil
    ) {
        guard !isBulkRunning else { return }
        let targets = multiSelectState.bulkSelection(in: snapshot).resolvedTargets(in: snapshot)
        guard !targets.isEmpty else { return }

        if action == .move {
            guard let destinationId,
                  InventoryMultiSelectBulkPolicy.isValidBulkMoveDestination(
                      snapshot: snapshot,
                      targets: targets,
                      destinationId: destinationId
                  ) else {
                error = "Selected folder cannot be moved into that destination."
                return
            }
        }

        let facts = commerceInventoryStore.bulkTargetFacts(for: targets)
        let transport = commerceInventoryStore.bulkInventoryTransport
        let plan = InventoryMultiSelectBulkPolicy.executionPlan(
            action: action,
            facts: facts,
            transport: transport
        )
        guard plan.total > 0 else { return }

        let targetsById = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0) })
        mutationBusy = true
        error = nil
        bulkSummaryMessage = nil
        canRetryInventoryLoad = false
        bulkProgressText = plan.progressText(done: 0)

        bulkTask = Task { @MainActor in
            var result = InventoryBulkResult()
            var succeededIds: [UUID] = []
            var done = 0

            for step in plan.steps {
                if Task.isCancelled { break }
                if step.delayBeforeMs > 0 {
                    do {
                        try await Task.sleep(for: .milliseconds(step.delayBeforeMs))
                    } catch {
                        break
                    }
                }
                if Task.isCancelled { break }

                if step.blockedProtected {
                    result.failed += 1
                    result.failedIds.append(step.id)
                    result.errors.append(InventoryMultiSelectBulkPolicy.protectedHintText)
                    done += 1
                    bulkProgressText = plan.progressText(done: done)
                    continue
                }

                guard let target = targetsById[step.id] else {
                    result.failed += 1
                    result.failedIds.append(step.id)
                    result.errors.append("Item is no longer available.")
                    done += 1
                    bulkProgressText = plan.progressText(done: done)
                    continue
                }

                let stepError = await executeBulkStep(
                    action: action,
                    target: target,
                    destinationId: destinationId,
                    recipientId: recipientId
                )
                if Task.isCancelled { break }

                if let stepError {
                    result.failed += 1
                    result.failedIds.append(step.id)
                    result.errors.append(stepError)
                } else {
                    result.succeeded += 1
                    succeededIds.append(step.id)
                }
                done += 1
                bulkProgressText = plan.progressText(done: done)
            }

            let wasCancelled = Task.isCancelled
            bulkTask = nil
            bulkProgressText = nil
            mutationBusy = false

            // Session 1857: record exactly the bulk
            // targets that succeeded (even when the
            // task was cancelled part-way -- those
            // changes really happened), captured from
            // the pre-execution targets so previous
            // parents are the return addresses.
            if let command = InventoryUndoCommand
                .bulkCommand(
                    action: action,
                    targets: targets,
                    succeededIds: succeededIds,
                    destinationFolderId: destinationId,
                    destinationName: destinationId
                        .flatMap {
                            snapshot.folders[$0]?.name
                        } ?? "") {
                undoState = undoState.record(command)
            }

            if wasCancelled {
                return
            }

            multiSelectState = multiSelectState.afterBulkResult(result)
            let refreshSnapshot: () -> Void = commerceInventoryStore.refreshInventorySnapshot
            refreshSnapshot()
            bulkSummaryMessage = result.summary(action: action)
        }
    }

    private func executeBulkStep(
        action: InventoryBulkAction,
        target: InventoryTarget,
        destinationId: UUID?,
        recipientId: UUID?
    ) async -> String? {
        switch action {
        case .move:
            guard let destinationId else { return "Missing destination folder." }
            if case .folder(let folder) = target,
               !snapshot.isValidMarketplaceMove(
                   folderId: folder.id,
                   destinationParentId: destinationId,
                   activeVersionFolderIds: commerceInventoryStore.activeMarketplaceVersionFolderIds
               ) {
                return "Protected Marketplace folders cannot be moved to this destination."
            }
            let err: Error? = await withCheckedContinuation { continuation in
                switch target {
                case .folder(let folder):
                    commerceInventoryStore.moveInventoryFolder(folderId: folder.id, newParentId: destinationId) { err in
                        continuation.resume(returning: err)
                    }
                case .item(let item):
                    commerceInventoryStore.moveInventoryItem(itemId: item.id, newFolderId: destinationId) { err in
                        continuation.resume(returning: err)
                    }
                }
            }
            return err?.localizedDescription

        case .deleteToTrash:
            if case .folder(let folder) = target,
               snapshot.isMarketplaceProtectedFolder(
                   folder.id,
                   activeVersionFolderIds: commerceInventoryStore.activeMarketplaceVersionFolderIds
               ) {
                return "Protected Marketplace folders cannot be moved to Trash."
            }
            let err: Error? = await withCheckedContinuation { continuation in
                switch target {
                case .folder(let folder):
                    commerceInventoryStore.trashInventoryFolder(folderId: folder.id) { err in
                        continuation.resume(returning: err)
                    }
                case .item(let item):
                    commerceInventoryStore.trashInventoryItem(itemId: item.id) { err in
                        continuation.resume(returning: err)
                    }
                }
            }
            return err?.localizedDescription

        case .wearOrAdd:
            guard case .item(let item) = target else { return "Folders cannot be worn." }
            let ok: Bool
            if OutfitActionPolicy.isAttachableObject(snapshot: snapshot, item: item) {
                ok = await commerceInventoryStore.wearablesController.attachItem(item, pointId: 0, add: true)
            } else {
                ok = await commerceInventoryStore.wearablesController.wearItem(item)
            }
            return ok ? nil : (commerceInventoryStore.wearablesController.lastNotice ?? "Could not wear \(item.name).")

        case .detach:
            guard case .item(let item) = target else { return "Folders cannot be detached." }
            let ok = await commerceInventoryStore.wearablesController.takeOffOrDetachItem(item)
            return ok ? nil : (commerceInventoryStore.wearablesController.lastNotice ?? "Could not detach \(item.name).")

        case .share:
            guard let recipientId else { return "Missing share recipient." }
            guard commerceInventoryStore.supportsInventoryShare else {
                return "Inventory sharing is not available."
            }
            let err: Error? = await withCheckedContinuation { continuation in
                commerceInventoryStore.shareInventoryTarget(target, recipientId: recipientId) { err in
                    continuation.resume(returning: err)
                }
            }
            return err?.localizedDescription
        }
    }

    private func cancelBulkTask() {
        bulkTask?.cancel()
        bulkTask = nil
        bulkProgressText = nil
        mutationBusy = false
    }

    /// Fetches unloaded folders incrementally with bounded concurrency
    /// (`InventoryDeepSearchLogic.maxConcurrentFetches`) so search results
    /// update live as folders arrive and large inventories never stall.
    private func startDeepSearch() {
        cancelDeepSearch()
        deepSearchErrors = 0
        deepSearchCompleted = 0
        let initialQueue = InventoryDeepSearchLogic.unloadedFolderIds(in: snapshot)
        guard !initialQueue.isEmpty else { return }
        _ = commerceInventoryStore.planBatchFolderFetch(folderIds: initialQueue)
        let plannedBatchCount = commerceInventoryStore.batchFolderChunks(for: initialQueue).count
        deepSearchTotal = max(initialQueue.count, plannedBatchCount)

        deepSearchTask = Task { @MainActor in
            var attempted = Set<UUID>()
            let maxConcurrent = InventoryDeepSearchLogic.maxConcurrentFetches
            var waveQueue = initialQueue
            var waveCursor = 0

            while !Task.isCancelled {
                let currentSnapshot = commerceInventoryStore.inventorySnapshot
                let batch = InventoryDeepSearchLogic.nextWaveBatch(
                    from: waveQueue,
                    cursor: &waveCursor,
                    in: currentSnapshot,
                    attempted: &attempted,
                    limit: maxConcurrent
                )
                if batch.isEmpty {
                    let nextWave = InventoryDeepSearchLogic.unloadedFolderIds(
                        in: currentSnapshot,
                        excluding: attempted
                    )
                    if nextWave.isEmpty { break }
                    deepSearchTotal = max(deepSearchTotal, deepSearchCompleted + nextWave.count)
                    waveQueue = nextWave
                    waveCursor = 0
                    continue
                }

                await withTaskGroup(of: Error?.self) { group in
                    for folderId in batch {
                        group.addTask {
                            guard !Task.isCancelled else { return nil }
                            return await withCheckedContinuation { continuation in
                                Task { @MainActor in
                                    commerceInventoryStore.fetchInventoryFolder(id: folderId) { err in
                                        continuation.resume(returning: err)
                                    }
                                }
                            }
                        }
                    }
                    for await err in group {
                        if Task.isCancelled { break }
                        deepSearchCompleted += 1
                        if err != nil {
                            deepSearchErrors += 1
                        }
                        let refreshSnapshot: () -> Void = commerceInventoryStore.refreshInventorySnapshot
                        refreshSnapshot()
                    }
                }
            }

            deepSearchTask = nil
            if !Task.isCancelled && deepSearchErrors > 0 {
                error = "Deep search completed with \(deepSearchErrors) folder fetch \(deepSearchErrors == 1 ? "error" : "errors")."
            }
        }
    }

    private func cancelDeepSearch() {
        deepSearchTask?.cancel()
        deepSearchTask = nil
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
        guard let current else { return }
        if !loading {
            let hydrateFolderId = current
            let forceHydrate = isForcedRefresh
            Task {
                await commerceInventoryStore.hydrateCategoryThumbnails(
                    folderId: hydrateFolderId,
                    force: forceHydrate
                )
            }
        }
        guard !loading,
              InventoryRefreshPolicy.shouldFetch(
                  loaded: snapshot.loaded.contains(current),
                  isForcedRefresh: isForcedRefresh
              ) else { return }
        loading = true
        error = nil
        canRetryInventoryLoad = false
        let folderId = current
        let attempt = inventoryLoadAttempt
        commerceInventoryStore.fetchInventoryFolder(id: current) { err in
            Task { @MainActor in
                guard folderId == self.current, attempt == self.inventoryLoadAttempt else { return }
                loading = false
                if let err {
                    error = err.localizedDescription
                    canRetryInventoryLoad = true
                } else {
                    commerceInventoryStore.refreshInventorySnapshot()
                }
            }
        }
    }

    private func refreshCurrentFolder() async {
        guard let current else { return }
        let folderId = current
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commerceInventoryStore.fetchInventoryFolder(id: folderId) { err in
                Task { @MainActor in
                    if folderId == self.current {
                        if let err {
                            error = err.localizedDescription
                            canRetryInventoryLoad = true
                        } else {
                            error = nil
                            canRetryInventoryLoad = false
                            commerceInventoryStore.refreshInventorySnapshot()
                            Task {
                                await commerceInventoryStore.hydrateCategoryThumbnails(
                                    folderId: folderId,
                                    force: true
                                )
                            }
                        }
                    }
                    continuation.resume()
                }
            }
        }
    }

    private func playGesture(_ item: InventoryItemInfo) {
        if commerceInventoryStore.playGesture(itemId: item.id.uuidString) {
            actionErrorFeedback.dismiss()
        } else {
            actionErrorFeedback.show(
                "Could not play gesture \"\(item.name)\". Check your connection and try again.",
                onRetry: { playGesture(item) }
            )
        }
    }

    private func deferModalPresentation(_ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            await Task.yield()
            action()
        }
    }

    private func openNotecardEditor(for item: InventoryItemInfo) {
        guard commerceInventoryStore.supportsNotecardEditing else { return }
        guard let assetId = item.assetId else {
            actionErrorFeedback.show(
                "Could not open \"\(item.name)\" for editing because its content is unavailable."
            )
            return
        }
        mutationBusy = true
        actionErrorFeedback.dismiss()
        Task { @MainActor in
            await Task.yield()
            let result: Result<NotecardParser.ParsedNotecard, Error> = await withCheckedContinuation { continuation in
                commerceInventoryStore.fetchNotecard(assetId: assetId) { parsed, err in
                    if let err {
                        continuation.resume(returning: .failure(err))
                    } else if let parsed {
                        continuation.resume(returning: .success(parsed))
                    } else {
                        continuation.resume(
                            returning: .failure(
                                InventoryBridgeError.notecardUploadFailed(
                                    NotecardEmbeddedItemsPolicy.loadFailureMessage
                                )
                            )
                        )
                    }
                }
            }
            mutationBusy = false
            switch result {
            case .success(let parsed):
                actionErrorFeedback.dismiss()
                let context = NotecardEmbeddedItemsPolicy.EditContext(
                    itemId: item.id.uuidString,
                    parsed: parsed
                )
                notecardEditorMode = .edit(
                    item: item,
                    initialText: parsed.bodyText,
                    editContext: context
                )
            case .failure(let err):
                let detail = err.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                let message = detail.isEmpty
                    ? "Could not load \"\(item.name)\" for editing. Try again."
                    : "Could not load \"\(item.name)\" for editing: \(detail)"
                actionErrorFeedback.show(
                    message,
                    onRetry: { openNotecardEditor(for: item) }
                )
            }
        }
    }

    private func loadNotecardIfNeeded() async {
        guard let card = readingNotecard, let assetId = card.assetId else {
            notecardBody = nil
            notecardEditContext = nil
            notecardError = readingNotecard == nil ? nil : "This notecard has no readable asset ID."
            return
        }
        notecardLoading = true
        notecardError = nil
        notecardBody = nil
        notecardEditContext = nil
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commerceInventoryStore.fetchNotecard(assetId: assetId) { parsed, err in
                Task { @MainActor in
                    notecardLoading = false
                    if let err {
                        notecardError = err.localizedDescription
                        notecardEditContext = nil
                    } else if let parsed {
                        notecardBody = parsed.bodyText
                        notecardEditContext = NotecardEmbeddedItemsPolicy.EditContext(
                            itemId: card.id.uuidString,
                            parsed: parsed
                        )
                    } else {
                        notecardBody = nil
                        notecardEditContext = nil
                    }
                    continuation.resume()
                }
            }
        }
    }

    private func openEmbeddedNotecardItem(
        _ embeddedItem: NotecardEmbeddedItemsPolicy.EmbeddedItem,
        parentNotecard: InventoryItemInfo,
        dismissReader: Bool
    ) {
        let syntheticItem = embeddedItem.toInventoryItemInfo(parentId: parentNotecard.parentId)
        switch embeddedItem.openBehavior {
        case .openTexture:
            if dismissReader {
                readingNotecard = nil
                notecardEditContext = nil
            }
            deferModalPresentation {
                previewingTexture = syntheticItem
            }
        case .teleportLandmark:
            if dismissReader {
                readingNotecard = nil
                notecardEditContext = nil
            }
            let embeddedLandmark = embeddedItem.toInventoryItemInfo(parentId: InventoryStreaming.nullUuid)
            deferModalPresentation {
                inspectingLandmark = embeddedLandmark
            }
        case .openNotecard:
            readingNotecard = syntheticItem
            notecardEditContext = nil
            notecardReloadNonce += 1
        case .promptCopyToInventory:
            break
        }
    }

    private var activeGridHost: String? {
        let customUrl = lifecycleStore.lastCustomGridUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !customUrl.isEmpty,
              let host = URL(string: customUrl)?.host,
              !host.isEmpty
        else {
            return nil
        }
        return host
    }

    private func showLandmarkOnMap(_ item: InventoryItemInfo) {
        if let info = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: item,
            snapshot: snapshot,
            cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
            gridHost: activeGridHost
        ) {
            _ = navigation.focusWorldMap(
                destination: info.destination,
                label: item.name,
                regionHandle: info.regionHandle
            )
            shellCommandRouter.send(.openWorldMap)
            return
        }
        deferModalPresentation {
            inspectingLandmark = item
        }
    }

    private func copyLandmarkSlurl(_ item: InventoryItemInfo) {
        if let info = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: item,
            snapshot: snapshot,
            cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
            gridHost: activeGridHost
        ) {
            PlatformBridge.copyToClipboard(info.slurl)
            bulkSummaryMessage = L10n.Shell.Places.slurlCopied.localized(in: locale)
            return
        }
        deferModalPresentation {
            inspectingLandmark = item
        }
    }

    private func toggleLandmarkFavorite(_ item: InventoryItemInfo) {
        guard LandmarkOrganizationPolicy.canToggleLandmarkFavorite(item, in: snapshot) else { return }
        let favorites = commerceInventoryStore.landmarkFavoritesStore
        let resolved = snapshot.resolveLinkedItem(item)
        let targetId = favorites.isPinned(item.id.uuidString)
            ? item.id.uuidString
            : (favorites.isPinned(resolved.id.uuidString) ? resolved.id.uuidString : item.id.uuidString)
        let wasPinned = favorites.isPinned(targetId)
        favorites.togglePin(itemId: targetId)
        bulkSummaryMessage = wasPinned
            ? L10n.Shell.Places.unpinnedFavoriteFeedback.localized(in: locale)
            : L10n.Shell.Places.pinnedFavoriteFeedback.localized(in: locale)
    }

    private func copyEmbeddedNotecardItem(
        _ embeddedItem: NotecardEmbeddedItemsPolicy.EmbeddedItem,
        from notecard: InventoryItemInfo
    ) async -> Result<String, Error> {
        do {
            let folderId = try await commerceInventoryStore.copyInventoryFromNotecard(
                notecardItemId: notecard.id,
                embeddedItem: embeddedItem
            )
            let folderName = commerceInventoryStore.inventorySnapshot.folders[folderId]?.name
            let savedLabel = L10n.Shell.Groups.savedToInventory.localized(in: locale)
            if let folderName, !folderName.isEmpty {
                return .success("\(savedLabel): \(folderName)")
            }
            return .success(savedLabel)
        } catch {
            return .failure(error)
        }
    }
}

// MARK: - Rows

private struct InventoryFolderRow: View {
    @Environment(\.linkpointTheme) private var theme
    let folder: InventoryFolderInfo
    let snapshot: InventorySnapshot
    let showLocation: Bool
    let isSelecting: Bool
    let isSelected: Bool
    let isProtected: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onOpenActions: () -> Void

    var body: some View {
        AccessibleActionRow(
            accessibilityLabel: InventoryMultiSelectBulkPolicy.rowAccessibilityLabel(
                name: "Folder, \(folder.name)",
                isSelected: isSelected,
                inMultiSelectMode: isSelecting
            ),
            action: onTap,
            isSelected: isSelecting && isSelected,
            minHeight: isSelecting ? CGFloat(InventoryMultiSelectBulkPolicy.touchTargetPt) : 44,
            secondaryActionName: isSelecting ? nil : "Folder actions",
            secondaryAction: isSelecting ? nil : onOpenActions,
            onLongPress: onLongPress,
            content: {
                HStack(spacing: theme.spacing(.regular)) {
                    if isSelecting {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    Image(systemName: "folder.fill")
                        .foregroundStyle(isSelecting && isProtected ? .tertiary : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        HStack(spacing: theme.spacing(.compact)) {
                            Text(folder.name)
                                .linkpointFont(.body)
                                .lineLimit(2)
                                .foregroundStyle(isSelecting && isProtected ? .secondary : .primary)
                            if isSelecting && isProtected {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        if showLocation, let parentId = folder.parentId {
                            Text(snapshot.folderBreadcrumb(parentId))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            },
            secondaryLabel: {
                Image(systemName: "ellipsis")
            }
        )
    }
}

private struct InventoryItemRow: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let item: InventoryItemInfo
    let snapshot: InventorySnapshot
    let showLocation: Bool
    /// Mirror cycle 140: starred items carry the pc's "★ "
    /// prefix on the row name, exactly as the pc's cell
    /// renderer prefixes `inventoryItemLine`.
    let isFavourite: Bool
    let isSelecting: Bool
    let isSelected: Bool
    let onPrimaryTap: () -> Void
    let onLongPress: () -> Void
    let onOpenActions: () -> Void

    private var subtitle: String {
        var parts = [AssetTypeLabels.localized(in: locale).inventoryLabel(for: item.assetType)]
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
        AccessibleActionRow(
            accessibilityLabel: InventoryMultiSelectBulkPolicy.rowAccessibilityLabel(
                name: "\(AssetTypeLabels.localized(in: locale).inventoryLabel(for: item.assetType)), \(item.name)",
                isSelected: isSelected,
                inMultiSelectMode: isSelecting
            ),
            action: onPrimaryTap,
            isSelected: isSelecting && isSelected,
            minHeight: isSelecting ? CGFloat(InventoryMultiSelectBulkPolicy.touchTargetPt) : 44,
            secondaryActionName: isSelecting ? nil : "Item actions",
            secondaryAction: isSelecting ? nil : onOpenActions,
            onLongPress: onLongPress
        ) {
            HStack(spacing: theme.spacing(.regular)) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                }
                if let icon = leadingIcon {
                    Image(systemName: icon)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    Text((isFavourite ? "★ " : "") + item.name)
                        .linkpointFont(.body)
                        .lineLimit(2)
                    Text(subtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        } secondaryLabel: {
            Image(systemName: "ellipsis")
        }
    }
}

// MARK: - Action sheet (trunk ModalBottomSheet, iOS .sheet)

/// The long-press / ••• action list for one folder or item.
/// Rows follow the trunk's sheet order and the capabilities computed
/// by `InventoryActionLogic.capabilitiesFor`.
private struct InventoryActionSheetView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    let target: InventoryTarget
    let snapshot: InventorySnapshot
    let clipboard: InventoryClipboardItem?
    let onWearOrAttach: (InventoryItemInfo, Bool) -> Void
    let onRezInWorld: (InventoryItemInfo) -> Void
    let onToggleGestureActive: (InventoryItemInfo, Bool) -> Void
    let onEmptyTrashRequest: (InventoryFolderInfo) -> Void
    let onPrimaryLandmarkTeleport: (InventoryItemInfo) -> Void
    let onAboutLandmark: (InventoryItemInfo) -> Void
    let onProperties: (InventoryItemInfo) -> Void
    let onShowLandmarkOnMap: (InventoryItemInfo) -> Void
    let onCopyLandmarkSlurl: (InventoryItemInfo) -> Void
    let onToggleLandmarkFavorite: (InventoryItemInfo) -> Void
    let onPrimaryReadNotecard: (InventoryItemInfo) -> Void
    let onCreateEntry: (UUID, InventoryCreateItemKind) -> Void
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
    let onOpenScript: (InventoryItemInfo) -> Void
    let onUnpackBox: (InventoryItemInfo) -> Void
    let onPlayGesture: (InventoryItemInfo) -> Void
    let onWear: (InventoryItemInfo) -> Void
    let onTakeOff: (InventoryItemInfo) -> Void
    let onAttach: (InventoryItemInfo) -> Void
    let onDetach: (InventoryItemInfo) -> Void
    let onGiveToResident: (InventoryItemInfo) -> Void
    /// Mirror cycle 676: reveal a link's original (Android
    /// PR #1086 sheet row; shown only for AT_LINK items).
    let onFindOriginal: (InventoryItemInfo) -> Void
    let onFindAllLinks: (InventoryTarget) -> Void
    let onCopy: (InventoryItemInfo) -> Void
    let onPaste: (UUID) -> Void
    let onPasteAsLink: (UUID) -> Void
    let onRestoreFromTrash: (InventoryTarget) -> Void
    let onChangeThumbnail: (InventoryTarget) -> Void
    let otherPaneDestination: InventoryFolderInfo?
    let onMoveToOtherPane: ((InventoryTarget, UUID) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    private var caps: InventoryActionCapabilities {
        InventoryActionLogic.capabilitiesFor(
            state: snapshot,
            target: target,
            clipboard: clipboard,
            activeMarketplaceVersionFolderIds: commerceInventoryStore.activeMarketplaceVersionFolderIds,
            isReadOnly: !commerceInventoryStore.hasActiveSession,
            activeWornItemIds: commerceInventoryStore.activeWornItemIds
        )
    }

    private func sheetVisibility(showsWearableAttachRow: Bool) -> InventoryActionSheetVisibility {
        InventoryActionSheetVisibility.evaluate(
            target: target,
            capabilities: caps,
            showsWearableAttachRow: showsWearableAttachRow,
            supportsPurgeInventoryFolder: commerceInventoryStore.supportsPurgeInventoryFolder,
            supportsNotecardEditing: commerceInventoryStore.supportsNotecardEditing,
            supportsBoxUnpacking: commerceInventoryStore.supportsBoxUnpacking,
            supportsCopyInventoryItem: commerceInventoryStore.supportsCopyInventoryItem,
            supportsCreateInventoryLink: commerceInventoryStore.supportsCreateInventoryLink,
            state: snapshot
        )
    }

    private var meta: String {
        switch target {
        case .folder(let folder):
            let kind = caps.isProtectedSystemFolder ? "System folder" : "Folder"
            return "\(kind) · \(snapshot.folderBreadcrumb(folder.id))"
        case .item(let item):
            return "\(AssetTypeLabels.localized(in: locale).inventoryLabel(for: item.assetType)) · \(snapshot.folderBreadcrumb(item.parentId))"
        }
    }

    private var targetThumbnailId: UUID? {
        switch target {
        case .folder(let folder):
            return LlsdXmlCodec.normalizeThumbnailId(
                snapshot.folders[folder.id]?.thumbnailId ?? folder.thumbnailId
            )
        case .item(let item):
            return LlsdXmlCodec.normalizeThumbnailId(
                snapshot.findItem(id: item.id)?.thumbnailId ?? item.thumbnailId
            )
        }
    }

    private var canChangeThumbnail: Bool {
        commerceInventoryStore.isAisThumbnailSupported
            && InventoryThumbnailLogic.canEditThumbnail(inventoryTarget: target, in: snapshot)
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: theme.spacing(.regular)) {
                    if let thumbnailId = targetThumbnailId {
                        let fallbackIcon: String = {
                            if case .folder = target { return "folder.fill" }
                            return "shippingbox"
                        }()
                        InventoryThumbnailPreviewView(
                            targetName: target.name,
                            thumbnailId: thumbnailId,
                            outfitFolderId: nil,
                            fallbackSystemImage: fallbackIcon,
                            size: 56,
                            cornerRadius: theme.cornerRadius(.small)
                        )
                    }
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(target.name)
                            .linkpointFont(.headline)
                            .lineLimit(2)
                            .linkpointHeading(.h2)
                        Text(meta)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(minHeight: 44)
            }
            Section {
                if case .item(let item) = target {
                    if InventoryFindOriginalPolicy.canFindOriginal(item) {
                        Button {
                            onFindOriginal(item)
                        } label: {
                            Label(L10n.Shell.Inventory.findOriginal.key, systemImage: "magnifyingglass.circle")
                                .frame(minHeight: 48)
                        }
                        .accessibilityLabel(
                            L10n.Shell.Inventory.findOriginalItemA11y.formatted(in: locale, values: ["name": item.name])
                        )
                        .accessibilityIdentifier("inventory_sheet_find_original")
                    }
                    // Mirror cycle 140: the pc's "★ Favourite"
                    // button. The label flips with the state,
                    // like the pc's status line ("Favourited
                    // X." / "Removed X from favourites.").
                    Button {
                        onToggleFavourite(item)
                    } label: {
                        Label(
                            commerceInventoryStore.isInventoryFavourite(itemId: item.id)
                                ? "Remove from Favourites" : "Favourite",
                            systemImage: commerceInventoryStore.isInventoryFavourite(itemId: item.id)
                                ? "star.slash" : "star"
                        )
                    }
                    let wearableSpec = InventoryWearableActionSpec.evaluate(
                        item: item,
                        snapshot: snapshot,
                        worn: commerceInventoryStore.wearablesController.wornSorted
                    )
                    let visibility = sheetVisibility(showsWearableAttachRow: wearableSpec.showsAttachRow)
                    if wearableSpec.showsWearRow {
                        Button {
                            onWear(item)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(L10n.Shell.InventoryExt.wearAction.key)
                                    if let subtitle = wearableSpec.wearSubtitle {
                                        Text(subtitle)
                                            .linkpointFont(.caption)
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
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(L10n.Shell.InventoryExt.takeOffAction.key)
                                    Text(wearableSpec.takeOffSubtitle)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(
                                            wearableSpec.isMandatoryBodyPart
                                                ? Color.primary.opacity(
                                                    AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                                                )
                                                : .secondary
                                        )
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
                                : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                        )
                        .accessibilityIdentifier("inventory_sheet_take_off")
                    }
                    if wearableSpec.showsAttachRow {
                        Button {
                            onAttach(item)
                        } label: {
                            Label(L10n.Shell.InventoryExt.attachAction.key, systemImage: "paperclip")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("inventory_sheet_attach")
                    }
                    if wearableSpec.showsDetachRow {
                        Button {
                            onDetach(item)
                        } label: {
                            Label(L10n.Shell.InventoryExt.detachAction.key, systemImage: "xmark.circle")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("inventory_sheet_detach")
                    }
                    switch item.assetType {
                    case InventoryActionLogic.assetLandmark:
                        Button {
                            onPrimaryLandmarkTeleport(item)
                        } label: {
                            Label(L10n.Shell.Inventory.teleportToLandmark.key, systemImage: "mappin")
                                .frame(minHeight: 44)
                        }
                        .disabled(item.assetId == nil)
                        .accessibilityLabel(L10n.Shell.Inventory.teleportToLandmark.key)
                        .accessibilityIdentifier("inventory_sheet_landmark_teleport")

                        Button {
                            onAboutLandmark(item)
                        } label: {
                            Label(L10n.Shell.Places.aboutLandmark.key, systemImage: "info.circle")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(L10n.Shell.Places.aboutLandmark.key)
                        .accessibilityIdentifier("inventory_sheet_landmark_about")

                        Button {
                            onShowLandmarkOnMap(item)
                        } label: {
                            Label(L10n.Shell.Places.showOnMap.key, systemImage: "map")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(L10n.Shell.Places.showOnMap.key)
                        .accessibilityIdentifier("inventory_sheet_landmark_show_on_map")

                        Button {
                            onCopyLandmarkSlurl(item)
                        } label: {
                            Label(L10n.Shell.Places.copySlurl.key, systemImage: "doc.on.doc")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(L10n.Shell.Places.copySlurl.key)
                        .accessibilityIdentifier("inventory_sheet_landmark_copy_slurl")

                        if LandmarkOrganizationPolicy.canToggleLandmarkFavorite(item, in: snapshot) {
                            let resolvedLandmark = snapshot.resolveLinkedItem(item)
                            let isPinnedFavorite = commerceInventoryStore.landmarkFavoritesStore.isPinned(
                                item.id.uuidString
                            ) || commerceInventoryStore.landmarkFavoritesStore.isPinned(
                                resolvedLandmark.id.uuidString
                            )
                            Button {
                                onToggleLandmarkFavorite(item)
                            } label: {
                                Label(
                                    isPinnedFavorite
                                        ? L10n.Shell.Places.unpinFromFavorites.key
                                        : L10n.Shell.Places.pinToFavorites.key,
                                    systemImage: isPinnedFavorite ? "star.slash" : "star"
                                )
                                .frame(minHeight: 44)
                            }
                            .accessibilityLabel(
                                isPinnedFavorite
                                    ? L10n.Shell.Places.unpinFromFavorites.key
                                    : L10n.Shell.Places.pinToFavorites.key
                            )
                            .accessibilityIdentifier("inventory_sheet_landmark_favorite")
                        }
                    case InventoryActionLogic.assetNotecard:
                        Button {
                            onPrimaryReadNotecard(item)
                        } label: {
                            Label(L10n.Shell.Inventory.readNotecard.key, systemImage: "doc.text")
                        }
                        if visibility.showsEditNotecard {
                            Button {
                                onEditNotecard(item)
                            } label: {
                                Label(L10n.Shell.Inventory.editNotecard.key, systemImage: "square.and.pencil")
                            }
                            .accessibilityIdentifier("inventory_sheet_edit_notecard")
                        }
                    case InventoryActionLogic.assetScript:
                        Button {
                            onOpenScript(item)
                        } label: {
                            let canModify = (Int64(item.ownerMask) & LSLEditorRules.permModifyMask) != 0
                            Label(
                                canModify ? "Edit Script" : "View Script",
                                systemImage: "chevron.left.forwardslash.chevron.right"
                            )
                        }
                        .accessibilityIdentifier("inventory_sheet_edit_script")
                    case InventoryActionLogic.assetGesture:
                        Button {
                            onPlayGesture(item)
                        } label: {
                            Label(L10n.Shell.Inventory.playGesture.key, systemImage: "play")
                        }
                        if caps.canToggleGestureActive {
                            let isActive = commerceInventoryStore.isGestureActive(itemId: item.id)
                            Button {
                                onToggleGestureActive(item, !isActive)
                            } label: {
                                Label(
                                    isActive
                                        ? L10n.Shell.InventoryExt.deactivateGesture.key
                                        : L10n.Shell.InventoryExt.activateGesture.key,
                                    systemImage: isActive ? "bolt.slash" : "bolt.fill"
                                )
                            }
                            .accessibilityIdentifier("inventory_sheet_toggle_gesture")
                        }
                    default:
                        EmptyView()
                    }
                    if visibility.showsAddAttachment {
                        Button {
                            onWearOrAttach(item, false)
                        } label: {
                            Label(L10n.Shell.InventoryExt.addAction.key, systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("inventory_sheet_add_attachment")
                    }
                    if visibility.showsRezInWorld {
                        Button {
                            onRezInWorld(item)
                        } label: {
                            Label {
                                Text(InventoryRefreshPolicy.rezInWorldTitle)
                                    .linkpointFont(.body)
                                Text(InventoryRefreshPolicy.rezInWorldSubtitle)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            } icon: {
                                Image(systemName: "cube")
                            }
                        }
                        .accessibilityIdentifier("inventory_sheet_rez_in_world")
                    }
                    if visibility.showsUnpackBox {
                        Button {
                            onUnpackBox(item)
                        } label: {
                            Label {
                                Text(L10n.Shell.Inventory.unpackBoxRezCopyContents.key)
                                    .linkpointFont(.body)
                                Text(InventoryRefreshPolicy.unpackSubtitle)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            } icon: {
                                Image(systemName: "archivebox")
                            }
                        }
                        .accessibilityIdentifier("inventory_sheet_unpack_box")
                    }
                    Button {
                        onGiveToResident(item)
                    } label: {
                        Label(L10n.Shell.InventoryExt.giveToResidentEllipsis.key, systemImage: "gift")
                            .frame(minHeight: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints))
                    }
                    .accessibilityIdentifier("inventory_sheet_give")
                    if visibility.showsCopy {
                        Button {
                            onCopy(item)
                        } label: {
                            Label(L10n.Shell.InventoryExt.copyAction.key, systemImage: "doc.on.doc")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            L10n.Shell.InventoryExt.copyItemA11y.formatted(in: locale, ["name": item.name])
                        )
                        .accessibilityIdentifier("inventory_sheet_copy")
                    }
                    if visibility.showsProperties {
                        Button {
                            onProperties(item)
                        } label: {
                            Label(L10n.InventoryProperties.action.key, systemImage: "info.circle")
                                .frame(minHeight: CGFloat(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints))
                        }
                        .accessibilityLabel(
                            L10n.InventoryProperties.actionA11y.formatted(in: locale, values: ["name": item.name])
                        )
                        .accessibilityIdentifier("inventory_sheet_properties")
                    }
                }
                Button {
                    onFindAllLinks(target)
                } label: {
                    Label(L10n.Shell.LinkManager.findAllLinksAction.key, systemImage: "link")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel(
                    L10n.Shell.LinkManager.findAllLinksA11y.formatted(in: locale, values: ["name": target.name])
                )
                .accessibilityIdentifier("inventory_sheet_find_all_links")
                let baseVisibility = sheetVisibility(showsWearableAttachRow: false)
                if case .folder(let folder) = target {
                    if baseVisibility.showsPaste {
                        Button {
                            onPaste(folder.id)
                        } label: {
                            Label(L10n.Shell.InventoryExt.pasteAction.key, systemImage: "doc.on.clipboard")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            L10n.Shell.InventoryExt.pasteIntoFolderA11y.formatted(in: locale, ["folder": folder.name])
                        )
                        .accessibilityIdentifier("inventory_sheet_paste")
                    }
                    if baseVisibility.showsPasteAsLink {
                        Button {
                            onPasteAsLink(folder.id)
                        } label: {
                            Label(L10n.Shell.InventoryExt.pasteAsLinkAction.key, systemImage: "link.badge.plus")
                                .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            L10n.Shell.InventoryExt.pasteAsLinkIntoFolderA11y.formatted(
                                in: locale,
                                ["folder": folder.name]
                            )
                        )
                        .accessibilityIdentifier("inventory_sheet_paste_as_link")
                    }
                }
                if baseVisibility.showsRestoreFromTrash {
                    Button {
                        onRestoreFromTrash(target)
                    } label: {
                        Label(L10n.Shell.InventoryExt.restoreFromTrashAction.key, systemImage: "arrow.uturn.backward")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(
                        L10n.Shell.InventoryExt.restoreFromTrashItemA11y.formatted(in: locale, ["name": target.name])
                    )
                    .accessibilityIdentifier("inventory_sheet_restore_from_trash")
                }
                if canChangeThumbnail {
                    Button {
                        onChangeThumbnail(target)
                    } label: {
                        Label(L10n.Shell.Thumbnail.changeThumbnail.key, systemImage: "photo.badge.plus")
                            .frame(minHeight: 48)
                    }
                    .accessibilityLabel(
                        L10n.Shell.Thumbnail.changeThumbnailA11y.formatted(in: locale, values: ["name": target.name])
                    )
                    .accessibilityHint(L10n.Shell.Thumbnail.changeThumbnailHint.key)
                    .accessibilityIdentifier("inventory_sheet_change_thumbnail")
                }
                if baseVisibility.showsCreateNew {
                    let parentId: UUID = {
                        switch target {
                        case .folder(let folder): return folder.id
                        case .item(let item): return item.parentId
                        }
                    }()
                    Menu {
                        InventoryCreateNewMenuContent { kind in
                            onCreateEntry(parentId, kind)
                        }
                    } label: {
                        Label(L10n.Shell.InventoryExt.createNewAction.key, systemImage: "plus.circle")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(L10n.Shell.InventoryExt.createNewA11y.key)
                    .accessibilityIdentifier("inventory_sheet_create_new")
                }
                if caps.canRename {
                    Button {
                        onRename(target)
                    } label: {
                        Label(L10n.Shell.Inventory.rename.key, systemImage: "pencil")
                    }
                }
                if caps.canMove {
                    if let otherDest = otherPaneDestination,
                       let onMoveToOtherPane,
                       InventoryDualPanePolicy.canMoveToOtherPane(
                           state: snapshot,
                           target: target,
                           destinationFolderId: otherDest.id
                       ) {
                        Button {
                            onMoveToOtherPane(target, otherDest.id)
                        } label: {
                            Label(
                                L10n.Shell.InventoryExt.moveToOtherPaneNamed.formatted(
                                    in: locale,
                                    ["folder": otherDest.name]
                                ),
                                systemImage: "arrow.left.arrow.right.square"
                            )
                            .frame(minHeight: CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints))
                        }
                        .accessibilityIdentifier("inventory_sheet_move_to_other_pane")
                    }
                    Button {
                        onMove(target)
                    } label: {
                        Label(L10n.Shell.Inventory.moveToFolder.key, systemImage: "folder")
                    }
                }
                if caps.canMoveToTrash {
                    Button {
                        onMoveToTrash(target)
                    } label: {
                        Label(L10n.Shell.Inventory.moveToTrash.key, systemImage: "trash")
                    }
                }
                if sheetVisibility(showsWearableAttachRow: false).showsEmptyTrash,
                   case .folder(let folder) = target {
                    Button(role: .destructive) {
                        onEmptyTrashRequest(folder)
                    } label: {
                        Label(L10n.Shell.InventoryExt.emptyTrashEllipsis.key, systemImage: "trash.slash")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(L10n.Shell.InventoryExt.emptyTrashAction.key)
                    .accessibilityIdentifier("inventory_sheet_empty_trash")
                }
                if caps.canDeletePermanentlyWithConfirm {
                    Button(role: .destructive) {
                        onDeletePermanentlyRequest(target)
                    } label: {
                        Label(L10n.Shell.Inventory.deletePermanently2.key, systemImage: "trash.fill")
                    }
                }
            }
            if caps.isProtectedSystemFolder && !caps.isTrashRootFolder {
                Section {
                    Text(L10n.Shell.Inventory.protectedSystemFoldersCannotBe.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if case .item(let item) = target {
                let wearableSpec = InventoryWearableActionSpec.evaluate(
                    item: item,
                    snapshot: snapshot,
                    worn: commerceInventoryStore.wearablesController.wornSorted
                )
                if wearableSpec.isMandatoryBodyPart {
                    Section {
                        Text(wearableSpec.mandatoryRefusalNotice)
                            .linkpointFont(.caption)
                            .foregroundStyle(
                                Color.primary.opacity(
                                    AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                                )
                            )
                            .accessibilityIdentifier("inventory_sheet_body_part_notice")
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetPaneTitle(headerTitle: target.name)
        .linkpointSheetChrome(
            title: target.name,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction
        )
    }
}

/// Shared Create New menu content matching Firestorm Viewer and Official Second Life
/// Viewer `menu_inventory_add.xml` across both the Inventory toolbar and folder action sheet.
private struct InventoryCreateNewMenuContent: View {
    let onSelect: (InventoryCreateItemKind) -> Void

    var body: some View {
        Button {
            onSelect(.folder)
        } label: {
            Label(L10n.Shell.Inventory.newFolder.key, systemImage: "folder.badge.plus")
        }
        Divider()
        Button {
            onSelect(.script)
        } label: {
            Label(L10n.Shell.Ui.newScript.key, systemImage: "chevron.left.forwardslash.chevron.right")
        }
        Button {
            onSelect(.notecard)
        } label: {
            Label(L10n.Shell.Inventory.notecardNewTitle.key, systemImage: "doc.text")
        }
        Button {
            onSelect(.gesture)
        } label: {
            Label(L10n.Shell.Gestures.newGesture.key, systemImage: "hand.wave")
        }
        Button {
            onSelect(.material)
        } label: {
            Label(L10n.Shell.InventoryExt.newMaterial.key, systemImage: "paintpalette")
        }
        Divider()
        Menu {
            ForEach(InventoryCreateItemKind.clothingSlots, id: \.self) { slot in
                Button {
                    onSelect(.clothing(slot))
                } label: {
                    Text(slot.labelKey.key)
                }
            }
        } label: {
            Label(L10n.Shell.InventoryExt.newClothes.key, systemImage: "tshirt")
        }
        Menu {
            ForEach(InventoryCreateItemKind.bodyPartSlots, id: \.self) { slot in
                Button {
                    onSelect(.bodyPart(slot))
                } label: {
                    Text(slot.labelKey.key)
                }
            }
        } label: {
            Label(L10n.Shell.InventoryExt.newBodyParts.key, systemImage: "figure.stand")
        }
        Menu {
            Button {
                onSelect(.settings(.sky))
            } label: {
                Label(L10n.Shell.InventoryExt.newSky.key, systemImage: "sun.max")
            }
            Button {
                onSelect(.settings(.water))
            } label: {
                Label(L10n.Shell.InventoryExt.newWater.key, systemImage: "drop")
            }
            Button {
                onSelect(.settings(.dayCycle))
            } label: {
                Label(L10n.Shell.InventoryExt.newDayCycle.key, systemImage: "clock")
            }
        } label: {
            Label(L10n.Shell.InventoryExt.newSettings.key, systemImage: "sun.horizon")
        }
    }
}

// MARK: - Move destination picker

/// Identifies a single-target or bulk move request for the move picker sheet.
private enum InventoryMoveRequest: Identifiable {
    case single(InventoryTarget)
    case bulk(InventoryBulkSelection)

    var id: String {
        switch self {
        case .single(let target): return "single-\(target.id.uuidString)"
        case .bulk(let sel): return "bulk-\(sel.count)"
        }
    }
}

/// The move-destination picker: eligible folders (Trash and the
/// moving folder(s)' own subtrees excluded), with a filter field
/// and the breadcrumb + "Current folder" marker the trunk shows.
private struct InventoryMovePickerView: View {
    let request: InventoryMoveRequest
    let snapshot: InventorySnapshot
    @Binding var searchQuery: String
    let onPick: (InventoryFolderInfo) -> Void
    let onCancel: () -> Void
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.linkpointTheme) private var theme

    private var currentParentId: UUID? {
        switch request {
        case .single(.folder(let folder)): return folder.parentId
        case .single(.item(let item)): return item.parentId
        case .bulk: return nil
        }
    }

    private var title: String {
        switch request {
        case .single(let target):
            return "Move \"\(target.name)\""
        case .bulk(let selection):
            let count = selection.resolvedTargets(in: snapshot).count
            return "Move \(count) \(count == 1 ? "Item" : "Items")"
        }
    }

    private struct DestinationEntry: Identifiable {
        let folder: InventoryFolderInfo
        let breadcrumb: String
        var id: UUID { folder.id }
    }

    private var destinations: [DestinationEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let eligible: [InventoryFolderInfo]
        switch request {
        case .single(.folder(let folder)):
            eligible = snapshot.eligibleMoveTargets(
                movingFolderId: folder.id,
                activeMarketplaceVersionFolderIds: commerceInventoryStore.activeMarketplaceVersionFolderIds
            )
        case .single(.item):
            eligible = snapshot.eligibleMoveTargets(movingFolderId: nil)
        case .bulk(let selection):
            eligible = InventoryMultiSelectBulkPolicy.eligibleBulkMoveTargets(
                snapshot: snapshot,
                targets: selection.resolvedTargets(in: snapshot)
            )
        }
        return eligible.compactMap { dest in
            let breadcrumb = snapshot.folderBreadcrumb(dest.id)
            guard q.isEmpty ||
                dest.name.localizedCaseInsensitiveContains(q) ||
                breadcrumb.localizedCaseInsensitiveContains(q)
            else {
                return nil
            }
            return DestinationEntry(folder: dest, breadcrumb: breadcrumb)
        }
    }

    var body: some View {
        let destinations = self.destinations
        VStack(spacing: theme.spacing(.none)) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(L10n.Shell.Inventory.filterDestinationFolders.key, text: $searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .cozy)
            .background(.secondary.opacity(0.12), in: theme.roundedRectangle(.small))
            // Bevel per-field adoption
            // (c1203): the inventory
            // destination filter well
            // takes the s2066
            // text-field bevel host
            // (sunken, rimless,
            // enabled forwarded --
            // this field is never
            // disabled), following
            // s2138-s2147, c1201 and
            // c1202. Applied before
            // the outer padding so
            // the overlay matches
            // the well. The s2063
            // gate keeps every
            // non-skeuomorph pack on
            // the secondary-opacity
            // well above unchanged;
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // so entry, the
            // destination list, and
            // the touch target are
            // untouched. Corner is
            // the pack cornerSmall
            // floored at 8 pt, 0
            // when the pack geometry
            // is rectangular.
            .textFieldWellBevelHost(
                enabled: true,
                isRectangular: theme.layout.cornerSmall == 0,
                cornerSmallPt: theme.layout.cornerSmall)
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPadding(.vertical, .cozy)
            if destinations.isEmpty {
                Text(L10n.Shell.Inventory.noMatchingDestinationFolders.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer()
            } else {
                List(destinations) { entry in
                    let dest = entry.folder
                    let breadcrumb = entry.breadcrumb
                    let isCurrentParent = dest.id == currentParentId
                    AccessibleActionRow(
                        accessibilityLabel: isCurrentParent
                            ? "\(breadcrumb), current folder"
                            : "Move to \(breadcrumb)",
                        accessibilityHint: isCurrentParent
                            ? "Current parent folder, unavailable as a move destination."
                            : "Double-tap to move here.",
                        action: {
                            guard !isCurrentParent else { return }
                            onPick(dest)
                        },
                        enabled: !isCurrentParent,
                        content: {
                            HStack(spacing: theme.spacing(.regular)) {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(dest.name.isEmpty ? "My Inventory" : dest.name)
                                        .linkpointFont(.body)
                                        .lineLimit(2)
                                    Text(isCurrentParent
                                        ? "\(breadcrumb) · Current folder"
                                        : breadcrumb)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    )
                }
                .listStyle(.plain)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: title,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onCancel
        )
    }
}

// MARK: - Notecard reader

/// The notecard UTF-8 reader: the body text (selectable), a retry
/// on fetch failure, and the embedded SLurl destinations as
/// teleport chips — the trunk's reader modal, with the trunk's
/// `host.pendingTeleportPrompt = dest` spelled as the bridge's
/// queueTeleportPrompt (the ConnectedView alert presents it).
private struct InventoryNotecardReaderView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let notecard: InventoryItemInfo
    let bodyText: String?
    let editContext: NotecardEmbeddedItemsPolicy.EditContext?
    let loading: Bool
    let error: String?
    let supportsNotecardEditing: Bool
    let onRetry: () -> Void
    let onEdit: () -> Void
    let onOpenSlurl: (SlurlDestination) -> Void
    let onOpenEmbeddedItem: (NotecardEmbeddedItemsPolicy.EmbeddedItem) -> Void
    let onCopyEmbeddedItem: (NotecardEmbeddedItemsPolicy.EmbeddedItem) async -> Result<String, Error>
    var linkLabelProvider: ((InlineChatLinkSpan) -> String?)?
    var onTapLink: ((InlineChatLinkSpan) -> Void)?
    let onClose: () -> Void

    @State private var copyingItemId: String?
    @State private var copyStatusMessage: String?
    @State private var copyErrorMessage: String?
    @State private var pendingCopyPromptItem: NotecardEmbeddedItemsPolicy.EmbeddedItem?

    private var extractedLinks: [InlineChatLinkSpan] {
        NotecardParser.extractLinks(bodyText ?? "")
    }

    private var embeddedItems: [NotecardEmbeddedItemsPolicy.EmbeddedItem] {
        editContext?.embeddedItems ?? []
    }

    private var minTouchTarget: CGFloat {
        CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget)
    }

    private func performCopy(_ item: NotecardEmbeddedItemsPolicy.EmbeddedItem) {
        guard copyingItemId == nil else { return }
        copyingItemId = item.id
        copyStatusMessage = nil
        copyErrorMessage = nil
        Task {
            let result = await onCopyEmbeddedItem(item)
            copyingItemId = nil
            switch result {
            case .success(let message):
                copyStatusMessage = message
            case .failure(let err):
                copyErrorMessage = err.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var notecardBodyText: some View {
        let displayBody = NotecardParser.sanitizedDisplayText(
            bodyText ?? "",
            embeddedItems: embeddedItems
        )
        let content = Text(
            displayBody.isEmpty
                ? L10n.Shell.InventoryExt.notecardEmpty.localized(in: locale)
                : displayBody
        )
        .linkpointFont(.body)
        .foregroundStyle(displayBody.isEmpty ? .secondary : .primary)

        if NotecardEditorRules.canCopyText(canOwnerCopy: notecard.canOwnerCopy) {
            content.textSelection(.enabled)
        } else {
            content
                .textSelection(.disabled)
                .accessibilityHint(L10n.Shell.Inventory.notecardNoCopyHint.localized(in: locale))
        }
    }

    @ViewBuilder
    private var embeddedAttachmentsSection: some View {
        if !embeddedItems.isEmpty || editContext?.isUnreadableSection == true {
            Divider()
            AccessibleSectionHeader(L10n.Shell.Groups.attachmentLabel.localized(in: locale))

            if let copyStatusMessage {
                // ThemedInline adoption
                // (c1177): notecard
                // copy-status, .status
                // neutral polite via
                // adoptionPlan, no bottom
                // action; incumbent
                // .footnote explicit
                // (host default
                // .subheadline);
                // identifier kept.
                let notecardCopyStatusPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: copyStatusMessage,
                    tone: notecardCopyStatusPlan.tone,
                    announcementOverride:
                        notecardCopyStatusPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("notecard_reader_copy_status_banner")
            }
            if let copyErrorMessage {
                // ThemedInline adoption
                // (s2113): notecard
                // copy-error, .error
                // assertive via
                // adoptionPlan, no bottom
                // action; incumbent
                // .footnote explicit
                // (host default
                // .subheadline);
                // identifier kept.
                let notecardCopyErrorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: copyErrorMessage,
                    tone: notecardCopyErrorPlan.tone,
                    announcementOverride:
                        notecardCopyErrorPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("notecard_reader_copy_error_banner")
            }

            if embeddedItems.isEmpty,
               let fallbackNotice = NotecardEmbeddedItemsPolicy.notice(
                   embeddedItemCount: editContext?.embeddedItemCount ?? 0,
                   hasEmbeddedBlock: editContext?.embeddedSectionPresent ?? false
               ) {
                let fallbackNames = NotecardEmbeddedItemsPolicy.embeddedItemNames(
                    from: editContext?.embeddedItemsBlock
                )
                let displayNotice = fallbackNames.isEmpty
                    ? fallbackNotice
                    : "\(fallbackNotice) (\(fallbackNames.joined(separator: ", ")))"
                Text(displayNotice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("notecard_reader_unreadable_attachments_notice")
            } else {
                VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                    ForEach(Array(embeddedItems.enumerated()), id: \.element.id) { index, item in
                        let displayName = item.name.isEmpty
                            ? assetTypeLabel(for: item.assetType)
                            : item.name
                        let typeWord = assetTypeLabel(for: item.assetType)
                        HStack(spacing: theme.spacing(.regular)) {
                            Button {
                                if item.openBehavior == .promptCopyToInventory {
                                    pendingCopyPromptItem = item
                                } else {
                                    onOpenEmbeddedItem(item)
                                }
                            } label: {
                                HStack(spacing: theme.spacing(.regular)) {
                                    Image(systemName: NotecardEmbeddedItemsPolicy.systemImage(for: item.assetType))
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                        Text(displayName)
                                            .linkpointFont(.body)
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(typeWord)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: minTouchTarget, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(displayName), \(typeWord)")
                            .accessibilityIdentifier("notecard_reader_embedded_open_\(index)")

                            Button {
                                performCopy(item)
                            } label: {
                                Label(
                                    L10n.Shell.Ui.copyToInventory.key,
                                    systemImage: "square.and.arrow.down"
                                )
                                .labelStyle(.iconOnly)
                                .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .disabled(copyingItemId != nil)
                            .accessibilityLabel(
                                "\(L10n.Shell.Ui.copyToInventory.localized(in: locale)): \(displayName)"
                            )
                            .accessibilityIdentifier("notecard_reader_embedded_copy_\(index)")
                        }
                        .linkpointPadding(.horizontal, .regular)
                        .linkpointPadding(.vertical, .compact)
                        .background(Color.primary.opacity(0.05), in: theme.roundedRectangle(.small))
                    }
                }
                .accessibilityIdentifier("notecard_reader_embedded_items_list")
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                if loading {
                    AccessibleLoadingRow("Loading notecard…")
                        .linkpointPadding(.vertical, .spacious)
                } else if let error {
                    // ThemedInline adoption
                    // (c1178): notecard
                    // load-error, .error
                    // assertive via
                    // adoptionPlan, no bottom
                    // action (Retry stays a
                    // sibling below);
                    // incumbent .body explicit
                    // (host default
                    // .subheadline); no banner
                    // identifier existed.
                    let notecardLoadErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: error,
                        tone: notecardLoadErrorPlan.tone,
                        announcementOverride:
                            notecardLoadErrorPlan
                            .announcementOverride,
                        font: .body
                    )
                    Button(L10n.Common.retry.key) { onRetry() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                } else {
                    notecardBodyText
                    embeddedAttachmentsSection
                    if !extractedLinks.isEmpty {
                        Divider()
                        AccessibleSectionHeader(L10n.Shell.Inventory.embeddedSlurlDestinations.localized(in: locale))
                        SharedLinkListView(
                            links: extractedLinks,
                            labelProvider: linkLabelProvider,
                            onTapLink: { span in
                                if let onTapLink {
                                    onTapLink(span)
                                } else if let dest = span.slurl {
                                    onOpenSlurl(dest)
                                }
                            }
                        )
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .alert(
            L10n.Shell.Ui.copyToInventory.key,
            isPresented: Binding(
                get: { pendingCopyPromptItem != nil },
                set: { if !$0 { pendingCopyPromptItem = nil } }
            )
        ) {
            Button(L10n.Shell.Ui.copyToInventory.key) {
                guard let item = pendingCopyPromptItem else { return }
                pendingCopyPromptItem = nil
                performCopy(item)
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingCopyPromptItem = nil
            }
        } message: {
            if let item = pendingCopyPromptItem {
                Text(item.name.isEmpty ? assetTypeLabel(for: item.assetType) : item.name)
            }
        }
        .toolbar {
            if NotecardEditorRules.canOpenEditorFromReader(
                loading: loading,
                error: error,
                supportsNotecardEditing: supportsNotecardEditing,
                canOwnerModify: notecard.canOwnerModify
            ) {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.Shell.Common.edit.key) { onEdit() }
                        .accessibilityIdentifier("inventory_notecard_edit_button")
                }
            }
        }
        .linkpointSheetChrome(
            title: notecard.name,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: onClose
        )
    }
}

// MARK: - Wearables notice banner

private struct InventoryWearablesNoticeBanner: View {
    @Environment(\.linkpointTheme) private var theme
    var controller: WearablesController

    var body: some View {
        if let notice = controller.lastNotice {
            HStack(alignment: .center, spacing: theme.spacing(.cozy)) {
                Text(notice)
                    .linkpointFont(.caption)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(L10n.Common.dismiss.key) {
                    controller.clearNotice()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: 44)
                .accessibilityIdentifier("inventory_wearables_notice_dismiss")
            }
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPadding(.vertical, .compact)
            .linkpointPoliteStatus(notice)
            .accessibilityIdentifier("inventory_wearables_notice_banner")
        }
    }
}

// MARK: - Give to Resident sheet (InventoryRecentGivePolicy)

private struct InventoryGiveSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    let item: InventoryItemInfo
    let friends: [FriendRow]
    let nearbyResidents: [NearbyResidentRow]
    let onDismiss: () -> Void

    @State private var selectedRecipientId: UUID?
    @State private var selectedRecipientName: String = ""
    @State private var isSending = false
    @State private var showNoCopyConfirm = false
    @State private var sendError: String?

    private var minTouch: CGFloat {
        CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
    }

    private var recipients: [(id: UUID, name: String, subtitle: String)] {
        var seen = Set<UUID>()
        var list: [(id: UUID, name: String, subtitle: String)] = []
        for friend in friends where seen.insert(friend.id).inserted {
            list.append((
                friend.id,
                friend.name,
                friend.online
                    ? L10n.Shell.InventoryExt.friendOnlineSubtitle.localized(in: locale)
                    : L10n.Shell.InventoryExt.friendSubtitle.localized(in: locale)
            ))
        }
        for resident in nearbyResidents where seen.insert(resident.id).inserted {
            list.append((resident.id, resident.name, L10n.Shell.InventoryExt.nearbySubtitle.localized(in: locale)))
        }
        return list
    }

    private var decision: InventoryGiveDecision? {
        guard let recipientId = selectedRecipientId else { return nil }
        return commerceInventoryStore.evaluateGiveDecision(item: item, recipientId: recipientId)
    }

    var body: some View {
        List {
            Section(L10n.Shell.InventoryExt.itemSection.key) {
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Text(item.name)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    Text(AssetTypeLabels.localized(in: locale).inventoryLabel(for: item.assetType))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: minTouch)
            }

            if !commerceInventoryStore.supportsGiveInventoryItem {
                Section {
                    Label {
                        Text(L10n.Shell.InventoryExt.giveItemUnavailable.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: minTouch)
                    .accessibilityIdentifier("inventory_give_capability_notice")
                }
            }

            Section(L10n.Shell.InventoryExt.selectRecipientSection.key) {
                if recipients.isEmpty {
                    Text(L10n.Shell.InventoryExt.noRecipientsAvailable.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: minTouch)
                } else {
                    ForEach(recipients, id: \.id) { recipient in
                        Button {
                            selectedRecipientId = recipient.id
                            selectedRecipientName = recipient.name
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(recipient.name)
                                        .linkpointFont(.body)
                                    Text(recipient.subtitle)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedRecipientId == recipient.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .frame(minHeight: minTouch)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let decision {
                Section(L10n.Shell.InventoryExt.deliveryCheckSection.key) {
                    Text(decisionSummary(decision))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("inventory_give_decision_summary")
                }
            }

            if let sendError {
                Section {
                    Text(sendError)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .accessibilityIdentifier("inventory_give_error_text")
                }
            }

            Section {
                Button {
                    handleSendTap()
                } label: {
                    Text(
                        selectedRecipientName.isEmpty
                            ? L10n.Shell.InventoryExt.giveItemAction.localized(in: locale)
                            : L10n.Shell.InventoryExt.giveToRecipientAction.formatted(
                                in: locale,
                                ["name": selectedRecipientName]
                            )
                    )
                    .frame(maxWidth: .infinity, minHeight: minTouch)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canLiveSend || isSending)
                .accessibilityIdentifier("inventory_give_send_button")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key, action: onDismiss)
                    .disabled(isSending)
                    .frame(minWidth: minTouch, minHeight: minTouch)
            }
        }
        .alert(L10n.Shell.InventoryExt.giveNoCopyTitle.key, isPresented: $showNoCopyConfirm) {
            Button(L10n.Shell.InventoryExt.giveItemAction.key, role: .destructive) {
                if let recipientId = selectedRecipientId {
                    performGive(recipientId: recipientId)
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(
                L10n.Shell.InventoryExt.giveNoCopyMessage.formatted(
                    in: locale,
                    values: [
                        "item": item.name,
                        "recipient": selectedRecipientName.isEmpty
                            ? L10n.Shell.InventoryExt.thisResidentFallback.localized(in: locale)
                            : selectedRecipientName,
                    ]
                )
            )
        }
        .linkpointSheetChrome(
            title: L10n.Shell.InventoryExt.giveToResidentTitle,
            showsDismissButton: false
        )
    }

    private var canLiveSend: Bool {
        guard commerceInventoryStore.supportsGiveInventoryItem,
              let decision,
              case .allowed = decision
        else { return false }
        return true
    }

    private func handleSendTap() {
        guard !isSending,
              let recipientId = selectedRecipientId,
              let decision,
              case .allowed(let requiresNoCopyConfirm, _) = decision
        else { return }
        sendError = nil
        if requiresNoCopyConfirm {
            showNoCopyConfirm = true
        } else {
            performGive(recipientId: recipientId)
        }
    }

    private func performGive(recipientId: UUID) {
        isSending = true
        sendError = nil
        Task {
            do {
                try await commerceInventoryStore.giveInventoryItem(item: item, recipientId: recipientId)
                isSending = false
                onDismiss()
            } catch {
                isSending = false
                sendError = error.localizedDescription
            }
        }
    }

    private func decisionSummary(_ decision: InventoryGiveDecision) -> String {
        switch decision {
        case .allowed(let requiresNoCopyConfirm, _):
            if requiresNoCopyConfirm {
                return L10n.Shell.InventoryExt.giveNoCopyConfirm.localized(in: locale)
            }
            return L10n.Shell.InventoryExt.giveReadyToOffer.formatted(in: locale, ["item": item.name])
        case .denied(.notConnected):
            return L10n.Shell.InventoryExt.giveDeniedNotConnected.localized(in: locale)
        case .denied(.invalidRecipient):
            return L10n.Shell.InventoryExt.giveDeniedInvalidRecipient.localized(in: locale)
        case .denied(.selfRecipient):
            return L10n.Shell.InventoryExt.giveDeniedSelf.localized(in: locale)
        case .denied(.isLink):
            return L10n.Shell.InventoryExt.giveDeniedIsLink.localized(in: locale)
        case .denied(.noTransferPermission):
            return L10n.Shell.InventoryExt.giveDeniedNoTransfer.localized(in: locale)
        case .denied(.inTrash):
            return L10n.Shell.InventoryExt.giveDeniedInTrash.localized(in: locale)
        }
    }
}

// MARK: - Bulk Share Resident Picker sheet

private struct InventoryBulkSharePickerSheet: View {
    @Environment(\.linkpointTheme) private var theme
    let selectedCount: Int
    let friends: [FriendRow]
    let nearbyResidents: [NearbyResidentRow]
    let onPickRecipient: (UUID, String) -> Void
    let onCancel: () -> Void
    @Environment(\.locale) private var locale

    private var minTouch: CGFloat {
        CGFloat(InventoryMultiSelectBulkPolicy.touchTargetPt)
    }

    private var recipients: [(id: UUID, name: String, subtitle: String)] {
        var seen = Set<UUID>()
        var list: [(id: UUID, name: String, subtitle: String)] = []
        for friend in friends where seen.insert(friend.id).inserted {
            let subtitle = friend.online
                ? L10n.Shell.InventoryExt.friendOnlineSubtitle.localized(in: locale)
                : L10n.Shell.InventoryExt.friendSubtitle.localized(in: locale)
            list.append((friend.id, friend.name, subtitle))
        }
        for resident in nearbyResidents where seen.insert(resident.id).inserted {
            list.append((resident.id, resident.name, L10n.Shell.InventoryExt.nearbySubtitle.localized(in: locale)))
        }
        return list
    }

    private var navigationTitleText: String {
        if selectedCount == 1 {
            return L10n.Shell.InventoryExt.shareSelectedOneTitle.localized(in: locale)
        }
        return L10n.Shell.InventoryExt.shareSelectedManyTitle.formatted(in: locale, ["count": "\(selectedCount)"])
    }

    var body: some View {
        List {
            Section(L10n.Shell.InventoryExt.selectRecipientSection.key) {
                if recipients.isEmpty {
                    Text(L10n.Shell.InventoryExt.noRecipientsAvailable.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: minTouch)
                } else {
                    ForEach(recipients, id: \.id) { recipient in
                        Button {
                            onPickRecipient(recipient.id, recipient.name)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(recipient.name)
                                        .linkpointFont(.body)
                                    Text(recipient.subtitle)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                DirectionalIcon(.chevronForward)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: minTouch)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("inventory_bulk_share_recipient_\(recipient.id.uuidString)")
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: navigationTitleText,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onCancel
        )
    }
}

// MARK: - Unified Filter Sheet

private struct InventoryFilterSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var filterState: InventoryFilterState
    let hasLastLogoff: Bool
    let onReset: () -> Void

    private var minTouch: CGFloat {
        CGFloat(InventoryRecentGivePolicy.minimumTouchTargetPoints)
    }

    private func permissionBinding(_ permission: InventoryPermissionFilter) -> Binding<Bool> {
        Binding(
            get: { filterState.permissionFilters.contains(permission) },
            set: { enabled in
                if enabled {
                    filterState.permissionFilters.insert(permission)
                } else {
                    filterState.permissionFilters.remove(permission)
                }
            }
        )
    }

    private func ageBinding(
        _ keyPath: WritableKeyPath<InventoryDateFilter, Int>
    ) -> Binding<String> {
        Binding(
            get: {
                let value = filterState.dateFilter[keyPath: keyPath]
                return value > 0 ? String(value) : ""
            },
            set: { raw in
                filterState.dateFilter[keyPath: keyPath] =
                    InventoryDateFilter.parseAgeInput(raw)
            }
        )
    }

    var body: some View {
        List {
            Section(L10n.Shell.InventoryExt.filterPermissionsSection.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.InventoryExt.filterModify.localized(in: locale),
                    isOn: permissionBinding(.modifiable),
                    accessibilityIdentifier: "inventory_filter_modify_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.InventoryExt.filterCopy.localized(in: locale),
                    isOn: permissionBinding(.copyable),
                    accessibilityIdentifier: "inventory_filter_copy_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.InventoryExt.filterTransfer.localized(in: locale),
                    isOn: permissionBinding(.transferable),
                    accessibilityIdentifier: "inventory_filter_transfer_toggle"
                )
            }

            Section(L10n.Shell.InventoryExt.filterCreatorSection.key) {
                Picker(
                    L10n.Shell.InventoryExt.filterCreatorSection.key,
                    selection: $filterState.creatorFilter
                ) {
                    Text(L10n.Shell.InventoryExt.modeAll.key).tag(InventoryCreatorFilter.all)
                    Text(L10n.Shell.InventoryExt.filterCreatorMe.key).tag(InventoryCreatorFilter.createdByMe)
                    Text(L10n.Shell.InventoryExt.filterCreatorOthers.key).tag(InventoryCreatorFilter.createdByOthers)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: minTouch)
                .accessibilityIdentifier("inventory_filter_creator_picker")
            }

            Section(L10n.Shell.InventoryExt.filterLinksSection.key) {
                Picker(
                    L10n.Shell.InventoryExt.filterLinksSection.key,
                    selection: Binding(
                        get: { filterState.effectiveLinkFilter },
                        set: { filterState.selectLinkFilter($0) }
                    )
                ) {
                    Text(L10n.Shell.InventoryExt.filterLinksInclude.key).tag(InventoryLinkFilter.include)
                    Text(L10n.Shell.InventoryExt.filterLinksHide.key).tag(InventoryLinkFilter.hide)
                    Text(L10n.Shell.InventoryExt.filterLinksOnly.key).tag(InventoryLinkFilter.onlyLinks)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: minTouch)
                .accessibilityIdentifier("inventory_filter_links_picker")
            }

            Section(L10n.Shell.InventoryExt.filterSearchBySection.key) {
                Picker(
                    L10n.Shell.InventoryExt.filterSearchBySection.key,
                    selection: $filterState.searchScope
                ) {
                    Text(L10n.Shell.InventoryExt.modeAll.key).tag(InventorySearchScope.all)
                    Text(L10n.Shell.InventoryExt.searchScopeName.key).tag(InventorySearchScope.name)
                    Text(L10n.Shell.InventoryExt.searchScopeDescription.key).tag(InventorySearchScope.description)
                    Text(L10n.Shell.InventoryExt.searchScopeCreator.key).tag(InventorySearchScope.creator)
                    Text(L10n.Shell.InventoryExt.searchScopeUuid.key).tag(InventorySearchScope.uuid)
                }
                .frame(minHeight: minTouch)
                .accessibilityIdentifier("inventory_filter_search_scope_picker")
            }

            Section(L10n.Shell.InventoryExt.filterDateSection.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.InventoryExt.filterSinceLogoff.localized(in: locale),
                    isOn: $filterState.dateFilter.sinceLogoff,
                    summary: hasLastLogoff
                        ? L10n.Shell.InventoryExt.filterSinceLogoffSummary.localized(in: locale)
                        : L10n.Shell.InventoryExt.filterSinceLogoffFallbackSummary.localized(in: locale),
                    accessibilityIdentifier: "inventory_filter_since_logoff_toggle"
                )
                Picker(
                    L10n.Shell.InventoryExt.filterDateSection.key,
                    selection: $filterState.dateFilter.direction
                ) {
                    Text(L10n.Shell.InventoryExt.filterDateNewerThan.key).tag(InventoryDateDirection.newerThan)
                    Text(L10n.Shell.InventoryExt.filterDateOlderThan.key).tag(InventoryDateDirection.olderThan)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: minTouch)
                .disabled(filterState.dateFilter.sinceLogoff)
                .accessibilityIdentifier("inventory_filter_date_direction_picker")
                HStack {
                    Text(L10n.Shell.InventoryExt.filterDateHours.key)
                    Spacer()
                    TextField(
                        L10n.Shell.InventoryExt.filterDateHours.key,
                        text: ageBinding(\.hoursAgo)
                    )
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90, minHeight: minTouch)
                    .accessibilityIdentifier("inventory_filter_date_hours_field")
                    // Bevel per-field adoption
                    // (session 2252): the
                    // inventory filter date
                    // hours field takes the
                    // s2066 text-field bevel
                    // host (sunken, rimless),
                    // applied on the field
                    // control, caption and
                    // days sibling outside.
                    // One hundred eighty-
                    // fifth per-field adoption
                    // site, eighteenth plain-
                    // field census gap after
                    // the labeled census
                    // completed at 144 opt-in
                    // call sites (mirror cycle
                    // 1273 spend guardrails
                    // duplicate window
                    // seventeenth; AO rename,
                    // Graphics preset-name and
                    // inventory folder/rename
                    // alert fields deferred,
                    // system alert chrome).
                    // Enabled forwarded from
                    // !filterState.dateFilter
                    // .sinceLogoff, matching
                    // the row disabled gate;
                    // theme env added to the
                    // filter sheet. The s2063
                    // gate keeps non-
                    // skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // caption, binding,
                    // keyboard, alignment,
                    // frame, disabled gate and
                    // accessibility untouched.
                    .textFieldWellBevelHost(
                        enabled: !filterState.dateFilter.sinceLogoff,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                }
                .disabled(filterState.dateFilter.sinceLogoff)
                HStack {
                    Text(L10n.Shell.InventoryExt.filterDateDays.key)
                    Spacer()
                    TextField(
                        L10n.Shell.InventoryExt.filterDateDays.key,
                        text: ageBinding(\.daysAgo)
                    )
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 90, minHeight: minTouch)
                    .accessibilityIdentifier("inventory_filter_date_days_field")
                    // Bevel per-field adoption
                    // (session 2253): the
                    // inventory filter date
                    // days field takes the
                    // s2066 text-field bevel
                    // host (sunken, rimless),
                    // applied on the field
                    // control, caption and
                    // hours sibling outside.
                    // One hundred eighty-
                    // sixth per-field adoption
                    // site, nineteenth plain-
                    // field census gap after
                    // the labeled census
                    // completed at 144 opt-in
                    // call sites (session
                    // 2252 filter date hours
                    // eighteenth; AO rename,
                    // Graphics preset-name and
                    // inventory folder/rename
                    // alert fields deferred,
                    // system alert chrome).
                    // Enabled forwarded from
                    // !filterState.dateFilter
                    // .sinceLogoff, matching
                    // the row disabled gate;
                    // theme env already
                    // present on the filter
                    // sheet. The s2063 gate
                    // keeps non-skeuomorph
                    // packs unchanged (host
                    // nil on shipped packs,
                    // G-544-1); overlay
                    // decorative and hit-test-
                    // transparent, caption,
                    // binding, keyboard,
                    // alignment, frame,
                    // disabled gate and
                    // accessibility untouched.
                    .textFieldWellBevelHost(
                        enabled: !filterState.dateFilter.sinceLogoff,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                }
                .disabled(filterState.dateFilter.sinceLogoff)
            }

            Section {
                Button(role: .destructive) {
                    onReset()
                } label: {
                    Text(L10n.Shell.InventoryExt.filterReset.key)
                        .frame(maxWidth: .infinity, minHeight: minTouch)
                }
                .disabled(filterState.activeFilterCount == 0)
                .accessibilityIdentifier("inventory_filter_sheet_reset")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.InventoryExt.filterSheetTitle,
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction,
            onDismiss: { dismiss() }
        )
    }
}

// MARK: - Sheet identity

// InventoryTarget is Identifiable through the `id` it already
// carries (Inventory.swift) — no second `id` here; a duplicate
// would not compile. The action sheet and the move picker are
// separate bindings, so both can key on the same target type.
