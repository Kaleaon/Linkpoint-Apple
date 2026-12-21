// Linkpoint for iOS — Post-login Offline Outbox Ready Banner & Review Sheet
// (parity with Android PR #1875 `OfflineOutboxUi.kt`).
//
// Queued offline actions NEVER replay automatically on login or during iOS
// background grace time. After login, `OfflineOutboxReadyBannerView` alerts the
// resident when pending items exist for the active account, and
// `OfflineOutboxReviewSheet` lets them inspect stale badges, deselect or edit
// items, and explicitly approve sequential replay.

import SwiftUI

/// Non-modal post-login banner displayed above the connected session when the
/// active account has pending encrypted outbox items.
struct OfflineOutboxReadyBannerView: View {
    let pendingCount: Int
    let onReview: () -> Void
    let onDismiss: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.full")
                .foregroundStyle(.accent)
                .accessibilityHidden(true)

            Text(verbatim: bannerMessage)
                .linkpointFont(.subheadline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(
                action: onReview,
                label: {
                    Text(L10n.Shell.OfflineOutbox.bannerReviewAction.key)
                }
            )
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityIdentifier("offline_outbox_banner_review")

            Button(
                action: onDismiss,
                label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 32, minHeight: 32)
                }
            )
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(L10n.Common.dismiss.key))
            .accessibilityIdentifier("offline_outbox_banner_dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .accessibilityIdentifier("offline_outbox_ready_banner")
    }

    private var bannerMessage: String {
        L10n.Shell.OfflineOutbox.bannerTitle
            .localized(in: locale)
            .substitutingPlaceholders(["count": "\(pendingCount)"])
    }
}

/// Explicit post-login review sheet where residents approve, deselect, edit, or
/// delete queued actions before `OfflineOutboxSyncCoordinator` replays them.
struct OfflineOutboxReviewSheet: View {
    let accountScope: String
    let outboxStore: OfflineOutboxStore
    let onComplete: () -> Void

    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var items: [OfflineOutboxItem] = []
    @State private var selectedIds: Set<String> = []
    @State private var editingItem: OfflineOutboxItem?
    @State private var isSyncing = false
    @State private var encryptionUnavailable = false
    @State private var lastReport: OfflineOutboxSyncReport?

    init(
        accountScope: String,
        outboxStore: OfflineOutboxStore = .shared,
        onComplete: @escaping () -> Void = {}
    ) {
        self.accountScope = accountScope
        self.outboxStore = outboxStore
        self.onComplete = onComplete
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(L10n.Shell.OfflineOutbox.reviewApprovalNotice.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)

            if encryptionUnavailable {
                Text(L10n.Shell.OfflineOutbox.encryptionUnavailable.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            if let report = lastReport {
                Text(verbatim: summaryText(for: report))
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            report.failedCount > 0 ? .warning : .positive,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            if isSyncing {
                ProgressView()
                    .linkpointLoadingStatus(L10n.Shell.OfflineOutbox.reviewSendingStatus.localized(in: locale))
                    .padding(.vertical, 4)
            }

            List {
                if items.isEmpty {
                    Text(L10n.Shell.OfflineOutbox.emptyOutbox.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Button(
                                action: { toggleSelection(item.id) },
                                label: {
                                    Image(systemName: selectedIds.contains(item.id) ? "checkmark.square.fill" : "square")
                                        .frame(minWidth: 32, minHeight: 32)
                                }
                            )
                            .buttonStyle(.borderless)
                            .disabled(isSyncing)

                            OfflineOutboxItemRowView(
                                item: item,
                                onEdit: { editingItem = item },
                                onDelete: {
                                    _ = outboxStore.removeItem(accountScope: accountScope, itemId: item.id)
                                    selectedIds.remove(item.id)
                                    reloadItems(selectAll: false)
                                }
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .linkpointFormSurface()

            Button(
                action: {
                    Task { await runApprovedSync() }
                },
                label: {
                    Text(verbatim: sendButtonTitle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            )
            .buttonStyle(.borderedProminent)
            .disabled(isSyncing || selectedIds.isEmpty || encryptionUnavailable)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .accessibilityIdentifier("offline_outbox_review_send_selected")
        }
        .padding(.top, 8)
        .linkpointSheetChrome(title: L10n.Shell.OfflineOutbox.reviewTitle)
        .onAppear {
            _ = outboxStore.recoverInterruptedSyncingItems(accountScope: accountScope)
            reloadItems(selectAll: true)
        }
        .sheet(item: $editingItem) { item in
            OfflineOutboxEditSheet(
                item: item,
                accountScope: accountScope,
                outboxStore: outboxStore,
                onSaved: {
                    editingItem = nil
                    reloadItems(selectAll: false)
                }
            )
            .linkpointScreenSurface()
        }
    }

    private var sendButtonTitle: String {
        L10n.Shell.OfflineOutbox.reviewSendAction
            .localized(in: locale)
            .substitutingPlaceholders(["count": "\(selectedIds.count)"])
    }

    private func summaryText(for report: OfflineOutboxSyncReport) -> String {
        L10n.Shell.OfflineOutbox.reviewSummary
            .localized(in: locale)
            .substitutingPlaceholders([
                "succeeded": "\(report.succeededCount)",
                "failed": "\(report.failedCount)",
                "skipped": "\(report.skippedCount)",
            ])
    }

    private func toggleSelection(_ itemId: String) {
        if selectedIds.contains(itemId) {
            selectedIds.remove(itemId)
        } else {
            selectedIds.insert(itemId)
        }
    }

    private func reloadItems(selectAll: Bool) {
        switch outboxStore.loadItemsResult(accountScope: accountScope) {
        case .ok(let loaded):
            items = loaded
            encryptionUnavailable = false
            if selectAll {
                selectedIds = Set(loaded.map(\.id))
            } else {
                selectedIds = selectedIds.intersection(Set(loaded.map(\.id)))
            }
        case .encryptionUnavailable:
            items = []
            selectedIds = []
            encryptionUnavailable = true
        }
    }

    private func runApprovedSync() async {
        guard !isSyncing, !selectedIds.isEmpty else { return }
        isSyncing = true
        defer { isSyncing = false }

        let gateway = LiveOfflineOutboxSyncGateway(
            lifecycleStore: lifecycleStore,
            socialChatStore: socialChatStore,
            commerceInventoryStore: commerceInventoryStore
        )
        let coordinator = OfflineOutboxSyncCoordinator(store: outboxStore, gateway: gateway)
        let approved = selectedIds
        let report = await coordinator.syncApproved(
            accountScope: accountScope,
            approvedIds: approved,
            onProgress: { updatedItems in
                Task { @MainActor in
                    items = updatedItems
                }
            }
        )
        lastReport = report
        reloadItems(selectAll: false)
        if items.isEmpty {
            onComplete()
        }
    }
}
