import Foundation

// MARK: - Inventory multi-select + bulk actions

// (mirror cycle 547, Android PR #356)
//
// Origin: Linkpoint-Android PR #356 "feat(inventory): add
// multi-select mode and bulk actions" (merge
// b281bbdf8a3e8e97492538e99d96fd8553b3b683, head e39e1992,
// 7 files +2054/-641). This is the iOS translation — touch,
// single-window phone/tablet, safe areas, strict scene
// lifecycle; never the Android or macOS shell.
//
// Android semantics mirrored, as one bounded contract:
//  * Immutable selection state: enter (optionally seeding
//    one id), exit (clears), toggle, select-all (union with
//    the visible ids), clear (mode stays), retain-valid
//    (prune ids that vanished).
//  * Bulk capabilities are the INTERSECTION over every
//    selected target: Move, Delete to Trash, Wear / Add,
//    Detach, Share, plus requires-no-copy-transfer-confirm
//    (only meaningful when Share survives) and a
//    has-protected-selection flag. Empty selection allows
//    nothing.
//  * Protected for bulk delete/move/share: protected
//    system folder, root, Trash root (typeDefault 14) and
//    Lost & Found root (typeDefault 16).
//  * Wear/Add: every target a non-trashed wearable
//    (clothing 5 / body part 13) or attachable (object 6 /
//    mesh 49) item. Detach: every target currently worn
//    (non-mandatory body part) or attached. Share: every
//    target transferable non-link item outside Trash, or
//    non-protected folder outside Trash.
//  * Eligible bulk-move destinations exclude Trash and
//    its descendants and every selected folder's subtree
//    (cycle guard).
//  * Bulk session ops run sequentially, folders then
//    items, deduped, with (done,total) progress, partial
//    failures collected (failedIds + errors) instead of
//    aborting, cancellation propagating, and a 50 ms
//    inter-step throttle on the UDP fallback (move/trash/
//    share only when AIS InventoryAPIv3 is absent or
//    disabled; wear/detach are always UDP). Bulk trash
//    re-checks protected folders in the session layer.
//  * Completion: full success exits multi-select; partial
//    failure keeps exactly the failed ids selected; one
//    concise summary ("Moved 3 items (1 failed).").
//  * UI: Select toolbar toggle, long-press row entry,
//    per-row checkbox semantics, Select All / Clear, back
//    exits the mode, single-tap inspection preserved while
//    the mode is off, contextual bulk bar with inline
//    progress, one destructive confirmation for bulk
//    Delete, destination picker for Move, resident picker
//    for Share.
//
// Credited, not duplicated: Inventory.swift already carries
// InventorySnapshot / InventoryTarget /
// InventoryActionLogic.capabilitiesFor (single-target) and
// InventoryBulkSelection (split folder/item selection,
// protected folders unselectable, prune, eligible move
// targets, ancestor-deduped resolvedTargets). None of it
// carried an explicit multi-select MODE, a capability
// intersection, wear/detach/share bulk gates, a bulk
// result/summary, or a throttled execution plan — that is
// this slice. Execution targets still come from
// InventoryBulkSelection.resolvedTargets so a selected
// folder and its descendant are never double-processed.
//
// Origin defects NOT copied:
//  * selectedIds is an unordered Set, so resolve order
//    (and bulk dispatch order) is nondeterministic; iOS
//    keeps insertion order.
//  * selectAll unions hidden ids from earlier folders
//    with no visible-count distinction; iOS reports
//    visible vs total so the bar cannot lie.
//  * Session bulk-move/share have no protected/cycle
//    guard (only trash re-checks, and it omits rootId);
//    iOS blocks protected steps in the plan for every
//    action and validates the move destination.
//  * A folder id and item id that collide are counted
//    and dispatched twice; iOS dedupes across kinds.
//  * Wear/detach failures record result.toString() as
//    the user error; iOS carries typed failure reasons.
//  * toggle() silently enters the mode from any caller;
//    iOS requires an explicit enter (toolbar/long-press)
//    before row toggles take effect.

/// One bulk action, with Android's exact user-facing
/// strings (strings.xml inventory_bulk_*).
enum InventoryBulkAction: String, CaseIterable, Equatable {
    case move
    case deleteToTrash
    case wearOrAdd
    case detach
    case share

    var label: String {
        switch self {
        case .move: return "Move"
        case .deleteToTrash: return "Delete"
        case .wearOrAdd: return "Wear / Add"
        case .detach: return "Detach"
        case .share: return "Share"
        }
    }

    /// Progress verb (inventory_bulk_verb_*).
    var progressVerb: String {
        switch self {
        case .move: return "Moving"
        case .deleteToTrash: return "Moving to Trash"
        case .wearOrAdd: return "Wearing"
        case .detach: return "Detaching"
        case .share: return "Sharing"
        }
    }

    /// Completion past tense (inventory_bulk_past_*).
    var pastTense: String {
        switch self {
        case .move: return "Moved"
        case .deleteToTrash: return "Moved to Trash"
        case .wearOrAdd: return "Wore/added"
        case .detach: return "Detached"
        case .share: return "Shared"
        }
    }

    /// Destructive actions get the single confirmation
    /// dialog ("Move to Trash?" / "Move to Trash").
    var requiresDestructiveConfirmation: Bool {
        self == .deleteToTrash
    }

    /// Move needs a destination-folder picker; Share a
    /// resident picker. The rest dispatch directly.
    var requiresPicker: Bool {
        self == .move || self == .share
    }
}

/// Immutable multi-select mode state (Android
/// InventorySelectionState), insertion-ordered.
struct InventoryMultiSelectState: Equatable {
    private(set) var isMultiSelectMode: Bool = false
    private(set) var selectedIds: [UUID] = []

    var selectedCount: Int { selectedIds.count }
    var hasSelection: Bool { !selectedIds.isEmpty }

    func contains(_ id: UUID) -> Bool {
        selectedIds.contains(id)
    }

    /// Enter the mode, optionally seeding one id (the
    /// long-pressed row). Existing selection is kept.
    func entered(initialId: UUID? = nil) -> InventoryMultiSelectState {
        var next = self
        next.isMultiSelectMode = true
        if let initialId, !next.selectedIds.contains(initialId) {
            next.selectedIds.append(initialId)
        }
        return next
    }

    /// Exit the mode and clear the selection (Done button,
    /// back/swipe-back, full-success completion).
    func exited() -> InventoryMultiSelectState {
        InventoryMultiSelectState()
    }

    /// Toggle one row. No-op outside the mode — entry is
    /// explicit (toolbar Select or long-press), so a stray
    /// tap can never silently start selecting.
    func toggled(_ id: UUID) -> InventoryMultiSelectState {
        guard isMultiSelectMode else { return self }
        var next = self
        if let index = next.selectedIds.firstIndex(of: id) {
            next.selectedIds.remove(at: index)
        } else {
            next.selectedIds.append(id)
        }
        return next
    }

    /// Select All: union with the currently visible ids,
    /// in visible order. Ids selected in other folders are
    /// retained (Android semantics); `visibleSelectedCount`
    /// keeps the bar honest about the difference.
    func selectedAll(visibleIds: [UUID]) -> InventoryMultiSelectState {
        var next = entered()
        for id in visibleIds where !next.selectedIds.contains(id) {
            next.selectedIds.append(id)
        }
        return next
    }

    func visibleSelectedCount(visibleIds: [UUID]) -> Int {
        let visible = Set(visibleIds)
        return selectedIds.filter { visible.contains($0) }.count
    }

    /// Clear keeps the mode active (Android clearSelection).
    func cleared() -> InventoryMultiSelectState {
        var next = self
        next.selectedIds = []
        return next
    }

    /// Prune ids that no longer exist after a refresh.
    /// Mode is preserved even when nothing survives.
    func retainingValid(_ validIds: Set<UUID>) -> InventoryMultiSelectState {
        var next = self
        next.selectedIds = selectedIds.filter { validIds.contains($0) }
        return next
    }

    /// Prune ids that no longer exist in `snapshot` in O(K) for K selected IDs,
    /// avoiding a full-inventory `Set<UUID>` allocation.
    /// Mode is preserved even when nothing survives.
    func retainingValid(in snapshot: InventorySnapshot) -> InventoryMultiSelectState {
        guard !selectedIds.isEmpty else { return self }
        var next = self
        next.selectedIds = selectedIds.filter { id in
            snapshot.folders[id] != nil || snapshot.findItem(id: id) != nil
        }
        return next
    }

    /// After a bulk run: full success exits; partial
    /// failure keeps exactly the failed ids selected
    /// (still in the mode) so the user can retry.
    func afterBulkResult(_ result: InventoryBulkResult) -> InventoryMultiSelectState {
        if result.hasFailures {
            var next = self
            next.isMultiSelectMode = true
            next.selectedIds = selectedIds.filter {
                result.failedIds.contains($0)
            }
            // A failed id that was not in the selection
            // (defensive) is appended, never dropped.
            for id in result.failedIds where !next.selectedIds.contains(id) {
                next.selectedIds.append(id)
            }
            return next
        }
        return exited()
    }

    /// Bridge into the credited InventoryBulkSelection for
    /// ancestor-deduped execution targets. Protected
    /// folders are dropped there, as before.
    func bulkSelection(in snapshot: InventorySnapshot) -> InventoryBulkSelection {
        var selection = InventoryBulkSelection()
        for id in selectedIds {
            if snapshot.folders[id] != nil {
                selection.toggleFolder(id, in: snapshot)
            } else {
                selection.toggleItem(id)
            }
        }
        return selection
    }
}

/// Aggregated bulk result (Android BulkInventoryResult).
struct InventoryBulkResult: Equatable {
    var succeeded: Int = 0
    var failed: Int = 0
    var failedIds: [UUID] = []
    var errors: [String] = []

    var total: Int { succeeded + failed }
    var allSucceeded: Bool { failed == 0 && succeeded > 0 }
    var hasFailures: Bool { failed > 0 }

    /// Android formatBulkActionSummary, verbatim shapes.
    func summary(action: InventoryBulkAction) -> String {
        let noun = succeeded == 1 ? "item" : "items"
        if failed == 0 && succeeded > 0 {
            return "\(action.pastTense) \(succeeded) \(noun)."
        }
        if succeeded > 0 && failed > 0 {
            return "\(action.pastTense) \(succeeded) \(noun) (\(failed) failed)."
        }
        if failed > 0 {
            return "Failed for \(failed) \(failed == 1 ? "item" : "items")."
        }
        return "No items were changed."
    }
}

/// Per-target bulk facts. The bridge supplies the sets it
/// alone knows (worn/attached/mandatory, transferable and
/// no-copy item ids after link resolution); everything
/// derivable from the snapshot is derived here.
struct InventoryBulkTargetFacts: Equatable {
    let id: UUID
    let isFolder: Bool
    let isProtectedForBulk: Bool
    let canMove: Bool
    let canMoveToTrash: Bool
    let canWearOrAdd: Bool
    let canDetach: Bool
    let canShare: Bool
    let requiresNoCopyTransferConfirm: Bool
}

/// Intersection of allowed bulk actions (Android
/// InventoryBulkCapabilities).
struct InventoryBulkCapabilities: Equatable {
    var selectedCount: Int = 0
    var canMove: Bool = false
    var canMoveToTrash: Bool = false
    var canWearOrAdd: Bool = false
    var canDetach: Bool = false
    var canShare: Bool = false
    var requiresNoCopyTransferConfirm: Bool = false
    var hasProtectedSelection: Bool = false

    var hasAnyAction: Bool {
        canMove || canMoveToTrash || canWearOrAdd || canDetach || canShare
    }

    func allows(_ action: InventoryBulkAction) -> Bool {
        switch action {
        case .move: return canMove
        case .deleteToTrash: return canMoveToTrash
        case .wearOrAdd: return canWearOrAdd
        case .detach: return canDetach
        case .share: return canShare
        }
    }
}

enum InventoryMultiSelectBulkPolicy {
    static let folderTypeTrash = 14
    static let folderTypeLostAndFound = 16
    /// Android UDP_BULK_THROTTLE_MS.
    static let udpBulkThrottleMs = 50
    /// iOS touch floor for toolbar/bar/checkbox targets.
    static let touchTargetPt: Double = 48

    static let assetClothing = 5
    static let assetObject = 6
    static let assetBodyPart = 13
    static let assetMesh = 49

    /// Protected system folder, root, Trash root, Lost & Found root,
    /// or Marketplace protected folder (listings root, stock, version,
    /// active version) — never bulk-moved/deleted/shared.
    static func isProtectedForBulk(
        snapshot: InventorySnapshot,
        folder: InventoryFolderInfo,
        activeMarketplaceVersionFolderIds: Set<UUID> = []
    ) -> Bool {
        snapshot.isProtectedFolder(folder.id)
            || snapshot.isMarketplaceProtectedFolder(
                folder.id,
                activeVersionFolderIds: activeMarketplaceVersionFolderIds
            )
            || folder.id == snapshot.rootId
            || folder.id == snapshot.trashFolderId()
            || folder.typeDefault == folderTypeTrash
            || folder.typeDefault == folderTypeLostAndFound
    }

    /// Resolve selected ids to targets in selection order,
    /// skipping ids that vanished. (Execution uses the
    /// ancestor-deduped InventoryBulkSelection targets.)
    static func resolveSelectedTargets(
        snapshot: InventorySnapshot, selectedIds: [UUID]
    ) -> [InventoryTarget] {
        var seen = Set<UUID>()
        var targets: [InventoryTarget] = []
        for id in selectedIds where seen.insert(id).inserted {
            if let folder = snapshot.folders[id] {
                targets.append(.folder(folder))
                continue
            }
            for list in snapshot.items.values {
                if let item = list.first(where: { $0.id == id }) {
                    targets.append(.item(item))
                    break
                }
            }
        }
        return targets
    }

    static func facts(
        snapshot: InventorySnapshot,
        target: InventoryTarget,
        wornWearableIds: Set<UUID> = [],
        attachedIds: Set<UUID> = [],
        mandatoryBodyPartIds: Set<UUID> = [],
        transferableItemIds: Set<UUID> = [],
        noCopyItemIds: Set<UUID> = [],
        activeMarketplaceVersionFolderIds: Set<UUID> = []
    ) -> InventoryBulkTargetFacts {
        let trashId = snapshot.trashFolderId()
        switch target {
        case .folder(let folder):
            let protectedFolder = isProtectedForBulk(
                snapshot: snapshot,
                folder: folder,
                activeMarketplaceVersionFolderIds: activeMarketplaceVersionFolderIds
            )
            let isTrashRoot = folder.typeDefault == folderTypeTrash
                || (trashId != nil && folder.id == trashId)
            let inTrash = snapshot.isFolderInTrash(folder.id)
            let canShareFolder = !protectedFolder && !inTrash && !isTrashRoot
            let folderHasNoCopy = canShareFolder && snapshot.subtreeFolderIds(folder.id).contains { folderId in
                (snapshot.items[folderId] ?? []).contains { item in
                    !item.isLink && (!item.canOwnerCopy || noCopyItemIds.contains(item.id))
                }
            }
            return InventoryBulkTargetFacts(
                id: folder.id, isFolder: true,
                isProtectedForBulk: protectedFolder,
                canMove: !protectedFolder,
                canMoveToTrash: !protectedFolder && trashId != nil
                    && !inTrash && !isTrashRoot,
                canWearOrAdd: false, canDetach: false,
                canShare: canShareFolder,
                requiresNoCopyTransferConfirm: folderHasNoCopy
            )
        case .item(let item):
            let inTrash = snapshot.isItemInTrash(item)
            let wearableOrAttachable = [
                assetClothing, assetBodyPart, assetObject, assetMesh,
            ].contains(item.assetType)
            let detachable = (wornWearableIds.contains(item.id)
                && !mandatoryBodyPartIds.contains(item.id))
                || attachedIds.contains(item.id)
            let shareable = !inTrash && transferableItemIds.contains(item.id)
            return InventoryBulkTargetFacts(
                id: item.id, isFolder: false,
                isProtectedForBulk: false,
                canMove: true,
                canMoveToTrash: trashId != nil && !inTrash,
                canWearOrAdd: !inTrash && wearableOrAttachable,
                canDetach: detachable,
                canShare: shareable,
                requiresNoCopyTransferConfirm: shareable
                    && noCopyItemIds.contains(item.id)
            )
        }
    }

    /// Intersection over every selected target; empty
    /// selection allows nothing.
    static func bulkCapabilities(
        facts: [InventoryBulkTargetFacts]
    ) -> InventoryBulkCapabilities {
        guard !facts.isEmpty else { return InventoryBulkCapabilities() }
        var caps = InventoryBulkCapabilities(
            selectedCount: facts.count,
            canMove: true, canMoveToTrash: true,
            canWearOrAdd: true, canDetach: true, canShare: true
        )
        var requiresNoCopy = false
        for fact in facts {
            if fact.isProtectedForBulk {
                caps.hasProtectedSelection = true
                caps.canMove = false
                caps.canMoveToTrash = false
                caps.canShare = false
            }
            if !fact.canMove { caps.canMove = false }
            if !fact.canMoveToTrash { caps.canMoveToTrash = false }
            if !fact.canWearOrAdd { caps.canWearOrAdd = false }
            if !fact.canDetach { caps.canDetach = false }
            if !fact.canShare { caps.canShare = false }
            if fact.requiresNoCopyTransferConfirm { requiresNoCopy = true }
        }
        caps.requiresNoCopyTransferConfirm = caps.canShare && requiresNoCopy
        return caps
    }

    /// Eligible bulk-move destinations: no Trash subtree,
    /// no selected folder's subtree.
    static func eligibleBulkMoveTargets(
        snapshot: InventorySnapshot, targets: [InventoryTarget]
    ) -> [InventoryFolderInfo] {
        let movingFolderIds = targets.compactMap { target -> UUID? in
            if case .folder(let folder) = target { return folder.id }
            return nil
        }
        let base = snapshot.eligibleMoveTargets(movingFolderId: nil)
        if movingFolderIds.isEmpty { return base }
        return base.filter { candidate in
            !movingFolderIds.contains {
                snapshot.isInSubtree(candidate.id, $0)
            }
        }
    }

    // MARK: Execution plan

    enum Transport: Equatable {
        /// AIS InventoryAPIv3 available: no pacing needed
        /// for move/trash/share.
        case ais
        /// UDP fallback (cap absent/blank or AIS disabled):
        /// 50 ms between steps.
        case udpFallback
    }

    struct Step: Equatable {
        let id: UUID
        let isFolder: Bool
        /// Protected steps are never dispatched; they count
        /// as failed with the protected reason.
        let blockedProtected: Bool
        /// Delay before this step (0 for the first).
        let delayBeforeMs: Int
    }

    struct ExecutionPlan: Equatable {
        let action: InventoryBulkAction
        let steps: [Step]
        var total: Int { steps.count }
        /// Inline progress text, Android
        /// inventory_bulk_progress "%1$s (%2$d/%3$d)…".
        func progressText(done: Int) -> String {
            "\(action.progressVerb) (\(done)/\(total))…"
        }
    }

    /// Sequential plan: folders first, then items (Android
    /// session order), deduped across kinds, throttled
    /// between steps on UDP. Wear/detach always throttle
    /// (always UDP); move/trash/share only on fallback.
    static func executionPlan(
        action: InventoryBulkAction,
        facts: [InventoryBulkTargetFacts],
        transport: Transport
    ) -> ExecutionPlan {
        var seen = Set<UUID>()
        let ordered = facts.filter { $0.isFolder }
            + facts.filter { !$0.isFolder }
        let throttles = action == .wearOrAdd || action == .detach
            || transport == .udpFallback
        var steps: [Step] = []
        for fact in ordered where seen.insert(fact.id).inserted {
            steps.append(Step(
                id: fact.id, isFolder: fact.isFolder,
                blockedProtected: fact.isProtectedForBulk
                    && action != .wearOrAdd && action != .detach,
                delayBeforeMs: steps.isEmpty || !throttles
                    ? 0 : udpBulkThrottleMs
            ))
        }
        return ExecutionPlan(action: action, steps: steps)
    }

    /// A move destination must be an eligible target;
    /// anything else (Trash, a selected subtree, unknown)
    /// rejects the whole plan before dispatch.
    static func isValidBulkMoveDestination(
        snapshot: InventorySnapshot,
        targets: [InventoryTarget],
        destinationId: UUID
    ) -> Bool {
        eligibleBulkMoveTargets(snapshot: snapshot, targets: targets)
            .contains { $0.id == destinationId }
    }

    /// Fold per-step outcomes into the aggregate result.
    /// Blocked-protected steps fail without dispatch;
    /// other failures never abort the remaining steps.
    /// Cancellation is the caller's to propagate — it is
    /// never folded into a failure count.
    static func foldOutcomes(
        plan: ExecutionPlan,
        outcome: (Step) -> String?
    ) -> InventoryBulkResult {
        var result = InventoryBulkResult()
        for step in plan.steps {
            if step.blockedProtected {
                result.failed += 1
                result.failedIds.append(step.id)
                result.errors.append(
                    "System folders cannot be moved or deleted."
                )
                continue
            }
            if let error = outcome(step) {
                result.failed += 1
                result.failedIds.append(step.id)
                result.errors.append(error)
            } else {
                result.succeeded += 1
            }
        }
        return result
    }

    // MARK: iOS UI plan

    /// What a row tap does right now.
    enum RowTapDecision: Equatable {
        case inspect
        case toggleSelection
    }

    static func rowTapDecision(
        state: InventoryMultiSelectState
    ) -> RowTapDecision {
        state.isMultiSelectMode ? .toggleSelection : .inspect
    }

    /// Back / swipe-back / Done: exit the mode first,
    /// consuming the gesture; only navigate when the mode
    /// is already off.
    enum BackDecision: Equatable {
        case exitMultiSelect
        case navigateBack
    }

    static func backDecision(
        state: InventoryMultiSelectState
    ) -> BackDecision {
        state.isMultiSelectMode ? .exitMultiSelect : .navigateBack
    }

    struct BulkBarPlan: Equatable {
        let isVisible: Bool
        let countText: String
        let enabledActions: [InventoryBulkAction]
        let showsProtectedHint: Bool
        let selectAllEnabled: Bool
        let clearEnabled: Bool
        /// While a bulk run is in flight the bar shows
        /// inline progress and every action is disabled;
        /// the scene must stay active for the run to
        /// continue (strict iOS lifecycle — no background
        /// completion promise).
        let isRunning: Bool
        let touchTargetPt: Double
        let respectsSafeArea: Bool
    }

    static func bulkBarPlan(
        state: InventoryMultiSelectState,
        capabilities: InventoryBulkCapabilities,
        visibleIds: [UUID],
        isRunning: Bool
    ) -> BulkBarPlan {
        let count = state.selectedCount
        return BulkBarPlan(
            isVisible: state.isMultiSelectMode,
            countText: "\(count) selected",
            enabledActions: isRunning ? [] : InventoryBulkAction.allCases
                .filter { capabilities.allows($0) },
            showsProtectedHint: capabilities.hasProtectedSelection,
            selectAllEnabled: !isRunning
                && state.visibleSelectedCount(visibleIds: visibleIds)
                < Set(visibleIds).count,
            clearEnabled: !isRunning && state.hasSelection,
            isRunning: isRunning,
            touchTargetPt: touchTargetPt,
            respectsSafeArea: true
        )
    }

    /// VoiceOver for one row in the mode: checkbox role
    /// with the selected trait, name first.
    static func rowAccessibilityLabel(
        name: String, isSelected: Bool, inMultiSelectMode: Bool
    ) -> String {
        if !inMultiSelectMode { return name }
        return isSelected ? "\(name), selected" : "\(name), not selected"
    }

    /// Accessibility identifiers, Android test-tag parity.
    static let multiSelectToggleIdentifier = "inventory_multi_select_toggle"
    static let protectedHintText =
        "System folders cannot be moved or deleted."
}
