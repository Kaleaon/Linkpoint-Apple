// Linkpoint for iOS — recipient-first inventory share picker sheet.
//
// Mirror cycle 677 (Android PR #1178 InventorySharePickerSheet):
// opened from a resident profile (the canonical entry point every
// Friends / IM / nearby surface already routes through) to choose
// an inventory item or folder to offer that resident. iOS
// parameters: SwiftUI sheet in the single window, searchable list,
// 48pt touch rows, safe areas, VoiceOver-readable blocked reasons.
// Validation is InventorySharePickerPolicy; dispatch goes through
// CommerceInventoryStore.shareInventoryTarget (the same verb the
// inventory-first bulk share uses). Direct IM/friend-row entries
// are catch-up G-677-1. UNVERIFIED-ON-APPLE (no Xcode).

import SwiftUI

struct InventorySharePickerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var store
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let recipientId: UUID
    let recipientName: String
    let onShared: (String) -> Void

    @State private var currentFolderId: UUID?
    @State private var query = ""
    @State private var pendingTarget: InventoryTarget?
    @State private var isVerifyingSubtree = false
    @State private var isSending = false
    @State private var feedback: String?
    @State private var feedbackIsError = false
    // Mirror cycle 1134: s2047 fetch-state host. Folder
    // fetches route through runFetch so failures surface
    // as a classified banner with retry instead of being
    // discarded.
    @State private var fetchState = InventoryPickerFetchState()

    private var snapshot: InventorySnapshot { store.inventorySnapshot }

    private var guardMessage: String? {
        if !lifecycleStore.hasLiveSession {
            return "Not connected. Reconnect before sharing inventory."
        }
        if recipientId == InventorySnapshot.zeroUUID
            || recipientId == lifecycleStore.selfId {
            return "Inventory cannot be shared with this resident."
        }
        if !store.supportsInventoryShare {
            return "Inventory sharing is not available."
        }
        return nil
    }

    private var activeFolderId: UUID? {
        currentFolderId ?? snapshot.rootId
    }

    private var visible: InventoryVisibleEntries {
        guard let activeFolderId else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        return InventorySharePickerPolicy.filterEntries(state: snapshot, currentFolderId: activeFolderId, query: query)
    }

    // Split into section builders: the monolithic body tripped the
    // device Release type checker ("failed to produce diagnostic
    // for expression" at `body`, a45d5341 CI).
    @ViewBuilder
    private var bannerSection: some View {
        if let guardMessage {
            Section {
                // ThemedInline adoption
                // (c1175): guard .error ->
                // error assertive, no
                // override, no bottom
                // action; incumbent
                // default .footnote kept
                // explicit (host default
                // .subheadline); container
                // identifier kept.
                let guardPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: guardMessage,
                    tone: guardPlan.tone,
                    announcementOverride:
                        guardPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier(
                    "inventory_share_picker_guard_banner"
                )
            }
        } else if let feedback {
            Section {
                // ThemedInline adoption
                // (s2110): feedback dynamic
                // error assertive / status
                // neutral polite, no
                // override, no bottom
                // action; incumbent
                // default .footnote kept
                // explicit (host default
                // .subheadline); container
                // identifier kept.
                let feedbackPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: feedbackIsError
                            ? .error : .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: feedback,
                    tone: feedbackPlan.tone,
                    announcementOverride:
                        feedbackPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier(
                    "inventory_share_picker_feedback_banner"
                )
            }
        }
        if let banner = fetchState.errorBanner(
            visible: guardMessage == nil
        ) {
            Section {
                // ThemedInline adoption
                // (c1176): fetch-error
                // .error assertive, no
                // override, no bottom
                // action (Retry stays a
                // sibling touch target);
                // incumbent default
                // .footnote kept explicit
                // (host default
                // .subheadline); container
                // identifier kept. Last
                // census site in file.
                let fetchErrorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10nKey(
                        rawValue: banner.messageKey
                    )
                    .localized(in: locale),
                    tone: fetchErrorPlan.tone,
                    announcementOverride:
                        fetchErrorPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier(
                    "inventory_share_picker_fetch_error_banner"
                )
                if banner.showsRetry {
                    Button(L10n.Common.retry.key) {
                        retryFetch()
                    }
                    .frame(
                        minHeight: CGFloat(
                            InventoryGiveConsolidationPolicy
                                .minimumTouchTargetPoints
                        )
                    )
                    .accessibilityIdentifier(
                        "inventory_share_picker_fetch_retry"
                    )
                }
            }
        }
        if fetchState.isLoading, !isVerifyingSubtree {
            Section {
                ProgressView()
                    .frame(minHeight: 48)
                    .accessibilityIdentifier(
                        "inventory_share_picker_fetch_loading"
                    )
            }
        }
    }

    @ViewBuilder
    private var breadcrumbSection: some View {
        if !visible.isGlobalSearch, let activeFolderId {
            Section {
                HStack(spacing: 8) {
                    if activeFolderId != snapshot.rootId,
                       let parentId = snapshot.folders[activeFolderId]?.parentId {
                        Button {
                            currentFolderId = parentId
                        } label: {
                            DirectionalIcon(.chevronBackward)
                                .frame(minWidth: 48, minHeight: 48)
                        }
                        .accessibilityLabel(L10n.Shell.Ui.upOneFolder.localized(in: locale))
                        .accessibilityIdentifier("inventory_share_picker_up")
                    }
                    Text(snapshot.folderBreadcrumb(activeFolderId))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    private var entriesSection: some View {
        Section {
            if visible.folders.isEmpty && visible.items.isEmpty {
                Text(L10n.Shell.Ui.nothingToShareHereYet.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("inventory_share_picker_empty")
            }
            ForEach(visible.folders) { folder in
                folderRow(folder)
            }
            ForEach(visible.items) { item in
                itemRow(item)
            }
        }
    }

    // Body decomposed further (s1591): the section split alone
    // still left a diagnostic-less type-checker failure at `body`
    // on device/simulator (554625d2 CI), so the toolbar, alert
    // actions/message, presentation binding, and title each get
    // their own typed builder/computed property.
    private var confirmPresented: Binding<Bool> {
        Binding(
            get: { pendingTarget != nil },
            set: { if !$0 { pendingTarget = nil } }
        )
    }

    private var sheetTitle: String {
        L10n.Shell.Ui.shareWith.formatted(in: locale, ["v1": "\(recipientName)"])
    }

    private var sheetList: some View {
        List {
            bannerSection
            breadcrumbSection
            entriesSection
        }
        .linkpointFormSurface()
        .searchable(text: $query, prompt: "Search inventory")
    }

    @ToolbarContentBuilder
    private var sheetToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L10n.Common.close.key) { dismiss() }
                .frame(minHeight: CGFloat(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints))
                .accessibilityIdentifier("inventory_share_picker_close")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                refreshCurrentFolder()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(
                        minWidth: CGFloat(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints),
                        minHeight: CGFloat(InventoryGiveConsolidationPolicy.minimumTouchTargetPoints)
                    )
            }
            .disabled(fetchState.isLoading)
            .accessibilityLabel(L10n.Shell.InventoryExt.refreshFolder.key)
            .accessibilityIdentifier("inventory_share_picker_refresh")
        }
    }

    @ViewBuilder
    private func confirmActions(for target: InventoryTarget) -> some View {
        let targetEvaluation = evaluateTarget(target)
        Button(L10n.Shell.Common.share.key) {
            pendingTarget = nil
            dispatch(target)
        }
        .disabled(
            isVerifyingSubtree
                || guardMessage != nil
                || !targetEvaluation.canShare
                || targetEvaluation.hasUnloadedSubtree
        )
        Button(L10n.Common.cancel.key, role: .cancel) {
            pendingTarget = nil
        }
    }

    private func confirmMessage(for target: InventoryTarget) -> some View {
        Text(confirmAlertMessage(for: target))
    }

    var body: some View {
        sheetStage2
    }

    private var sheetStage1: some View {
        sheetList
            .toolbar { sheetToolbar }
            .alert(
                confirmAlertTitle,
                isPresented: confirmPresented,
                presenting: pendingTarget
            ) { target in
                confirmActions(for: target)
            } message: { target in
                confirmMessage(for: target)
            }
    }

    private var sheetStage2: some View {
        sheetStage1
            .task(id: activeFolderId) {
                if let activeFolderId, !snapshot.loaded.contains(activeFolderId) {
                    await fetchFolder(activeFolderId)
                }
            }
            .task(id: pendingTarget?.id) {
                await verifyPendingSubtree()
            }
            .linkpointSheetChrome(
                verbatimTitle: sheetTitle,
                showsDismissButton: false
            )
            .accessibilityIdentifier("inventory_share_picker_sheet")
    }

    private func folderRow(_ folder: InventoryFolderInfo) -> some View {
        let evaluation = InventorySharePickerPolicy.evaluateFolder(state: snapshot, folder: folder)
        return HStack(spacing: 8) {
            Button {
                currentFolderId = folder.id
                query = ""
            } label: {
                Label(folder.name, systemImage: "folder")
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(L10n.Shell.Ui.openFolder.formatted(in: locale, ["v1": "\(folder.name)"]))
            Button {
                pendingTarget = .folder(folder)
            } label: {
                Image(systemName: "gift")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(isSending)
            .accessibilityLabel(evaluation.canShare ? "Share folder \(folder.name) with \(recipientName)" : "Share folder \(folder.name): \(evaluation.blockedReason?.message ?? "")")
            .accessibilityIdentifier("inventory_share_picker_folder_\(folder.id.uuidString)")
        }
    }

    private func itemRow(_ item: InventoryItemInfo) -> some View {
        let evaluation = InventorySharePickerPolicy.evaluateItem(state: snapshot, item: item)
        return Button {
            shareItem(item, evaluation: evaluation)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(item.name, systemImage: "gift")
                    .lineLimit(2)
                if let blocked = evaluation.blockedReason {
                    Text(blocked.message)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if evaluation.requiresNoCopyConfirm {
                    Text(L10n.Shell.Ui.noCopySharingGivesAwayOnlyCopy.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .buttonStyle(.linkpointFocusable)
        .disabled(isSending)
        .accessibilityLabel(L10n.Shell.Ui.shareItemWith.formatted(in: locale, ["v1": "\(item.name)", "v2": "\(recipientName)"]))
        .accessibilityIdentifier("inventory_share_picker_item_\(item.id.uuidString)")
    }

    private var confirmAlertTitle: String {
        guard let pendingTarget else { return "Share inventory?" }
        return evaluateTarget(pendingTarget).requiresNoCopyConfirm
            ? "Share no-copy item?" : "Share inventory?"
    }

    private func evaluateTarget(_ target: InventoryTarget) -> InventoryShareCandidateEvaluation {
        switch target {
        case .folder(let folder):
            return InventorySharePickerPolicy.evaluateFolder(state: snapshot, folder: folder)
        case .item(let item):
            return InventorySharePickerPolicy.evaluateItem(state: snapshot, item: item)
        }
    }

    private func confirmAlertMessage(for target: InventoryTarget) -> String {
        let evaluation = evaluateTarget(target)
        let blocked = guardMessage ?? evaluation.blockedReason?.message
        if isVerifyingSubtree {
            return "Verifying subfolders before sharing…"
        } else if let blocked {
            return blocked
        } else if evaluation.requiresNoCopyConfirm {
            return "\(target.name) is no-copy. Sharing it with "
                + "\(recipientName) gives away your only copy."
        } else {
            return "Share \(target.name) with \(recipientName)?"
        }
    }

    private func shareItem(
        _ item: InventoryItemInfo,
        evaluation: InventoryShareCandidateEvaluation
    ) {
        if let guardMessage {
            feedback = guardMessage
            feedbackIsError = true
            return
        }
        if let blocked = evaluation.blockedReason {
            feedback = blocked.message
            feedbackIsError = true
            return
        }
        if evaluation.requiresNoCopyConfirm {
            pendingTarget = .item(item)
        } else {
            dispatch(.item(item))
        }
    }

    private func dispatch(_ target: InventoryTarget) {
        if let guardMessage {
            feedback = guardMessage
            feedbackIsError = true
            return
        }
        if isVerifyingSubtree {
            feedback = "Still verifying subfolders. Try again in a moment."
            feedbackIsError = true
            return
        }
        let evaluation: InventoryShareCandidateEvaluation
        switch target {
        case .folder(let folder):
            evaluation = InventorySharePickerPolicy.evaluateFolder(state: snapshot, folder: folder)
        case .item(let item):
            evaluation = InventorySharePickerPolicy.evaluateItem(state: snapshot, item: item)
        }
        if let blocked = evaluation.blockedReason {
            feedback = blocked.message
            feedbackIsError = true
            return
        }
        if evaluation.hasUnloadedSubtree {
            feedback = InventoryShareFolderError.unloadedSubtree.localizedDescription
            feedbackIsError = true
            return
        }
        if case .item(let item) = target {
            let offerRequest = InventoryGiveOfferRequest(
                entryPoint: .shareInventoryItem,
                isConnected: lifecycleStore.hasLiveSession,
                hasCircuit: lifecycleStore.hasLiveSession,
                itemId: item.id,
                assetType: item.assetType,
                itemName: item.name,
                isLink: item.isLink,
                canOwnerTransfer: item.canOwnerTransfer,
                canOwnerCopy: item.canOwnerCopy,
                inTrash: evaluation.blockedReason == .trashItem,
                recipientId: recipientId,
                recipientName: recipientName,
                selfId: lifecycleStore.selfId,
                loginFullName: lifecycleStore.signedInDisplayName,
                selfName: lifecycleStore.signedInDisplayName,
                transactionId: UUID()
            )
            switch InventoryGiveConsolidationPolicy.plan(offerRequest) {
            case .send:
                break
            case .denied, .removedEntryPoint:
                feedback = "This item cannot be shared right now."
                feedbackIsError = true
                return
            }
        }
        isSending = true
        store.shareInventoryTarget(target, recipientId: recipientId) { error in
            isSending = false
            if let error {
                feedback = error.localizedDescription
                feedbackIsError = true
            } else {
                onShared("Shared \(target.name) with \(recipientName).")
                dismiss()
            }
        }
    }

    /// Folder offers must not dispatch on an unverified subtree:
    /// iteratively fetch every unloaded descendant (bounded at 200
    /// fetches so newly discovered nested subfolders are also loaded),
    /// then the alert re-evaluates against the refreshed snapshot
    /// (Android `onFetchSubtree` verifying state).
    private func verifyPendingSubtree() async {
        guard let pendingTarget, case .folder(let folder) = pendingTarget else {
            return
        }
        let initialUnloaded = snapshot.subtreeFolderIds(folder.id)
            .filter { !snapshot.loaded.contains($0) }
        guard !initialUnloaded.isEmpty else { return }
        isVerifyingSubtree = true
        defer { isVerifyingSubtree = false }
        var attempted = Set<UUID>()
        let maxFetches = 200
        while attempted.count < maxFetches, !Task.isCancelled {
            let unloaded = snapshot.subtreeFolderIds(folder.id)
                .filter { !snapshot.loaded.contains($0) && !attempted.contains($0) }
            guard !unloaded.isEmpty else { break }
            for folderId in unloaded {
                if Task.isCancelled || attempted.count >= maxFetches { break }
                attempted.insert(folderId)
                await fetchFolder(folderId)
            }
        }
    }

    private func refreshCurrentFolder() {
        guard let activeFolderId else { return }
        _ = fetchState.consumeManualRefresh()
        Task { await fetchFolder(activeFolderId) }
    }

    private func retryFetch() {
        fetchState.retry()
        refreshCurrentFolder()
    }

    private func fetchFolder(_ folderId: UUID) async {
        do {
            _ = try await fetchState.runFetch {
                try await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<Void, Error>) in
                    store.fetchInventoryFolder(id: folderId) { error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    }
                }
            }
        } catch {
            // runFetch rethrows only cancellation (sheet or
            // task teardown); classified failures already
            // landed in fetchState for the banner.
        }
    }
}
