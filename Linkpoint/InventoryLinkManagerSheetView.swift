// InventoryLinkManagerSheetView.swift — Unified three-tab Inventory Link Manager sheet
// (Find Links, Replace, Broken Links) for iOS, macOS, and visionOS.
// Excluded from SwiftPM LinkpointCore (references CommerceInventoryStore and app-only
// SwiftUI chrome); compiled in Linkpoint.xcodeproj.

import SwiftUI

private enum LinkManagerPickerMode: String, Identifiable {
    case source
    case replacement

    var id: String { rawValue }
}

private struct GroupedLinkMatches: Identifiable {
    let breadcrumb: String
    let matches: [LinkMatch]

    var id: String { breadcrumb }
}

private struct GroupedBrokenLinks: Identifiable {
    let breadcrumb: String
    let entries: [BrokenLinkEntry]

    var id: String { breadcrumb }
}

struct InventoryLinkManagerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let request: LinkManagerLaunchRequest
    let onRevealLink: (InventoryItemInfo) -> Void

    @State private var activeTab: LinkManagerTab
    @State private var source: LinkManagerSource?
    @State private var replacementItem: InventoryItemInfo?
    @State private var brokenScope: BrokenLinkScope

    @State private var pickerMode: LinkManagerPickerMode?
    @State private var crawlProgress = InventoryLinkCrawlProgress()
    @State private var crawlTask: Task<Void, Never>?

    @State private var bulkTask: Task<Void, Never>?
    @State private var bulkProgress: LinkBulkProgress?
    @State private var bulkResult: LinkBulkOperationResult?

    @State private var confirmingReplace = false
    @State private var confirmingDeleteBroken = false

    init(
        request: LinkManagerLaunchRequest,
        onRevealLink: @escaping (InventoryItemInfo) -> Void
    ) {
        self.request = request
        self.onRevealLink = onRevealLink
        _activeTab = State(initialValue: request.initialTab)
        _source = State(initialValue: request.source)
        _brokenScope = State(initialValue: request.initialBrokenScope)
    }

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var unloadedFolderCount: Int {
        InventoryDeepSearchLogic.unloadedFolderIds(in: snapshot).count
    }

    private var isCrawlComplete: Bool {
        crawlProgress.isComplete || InventoryLinkScanner.isInventoryCrawlComplete(in: snapshot)
    }

    private var linkMatches: [LinkMatch] {
        guard let source else { return [] }
        return InventoryLinkScanner.findAllLinks(in: snapshot, targetId: source.targetId)
    }

    private var mutableMatches: [LinkMatch] {
        linkMatches.filter(\.isMutableInBulk)
    }

    private var protectedMatchCount: Int {
        linkMatches.count - mutableMatches.count
    }

    private var brokenLinks: [BrokenLinkEntry] {
        InventoryLinkScanner.findBrokenLinks(
            in: snapshot,
            scope: brokenScope,
            isCrawlComplete: isCrawlComplete
        )
    }

    private var deletableBrokenLinks: [BrokenLinkEntry] {
        brokenLinks.filter(\.isDeletableInBulk)
    }

    private var isBulkRunning: Bool {
        bulkTask != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            tabSelectorBar
            List {
                if let progress = bulkProgress {
                    bulkProgressSection(progress)
                }
                if let result = bulkResult {
                    bulkResultSection(result)
                }
                crawlBannerSection

                switch activeTab {
                case .findLinks:
                    findLinksTabSections
                case .replace:
                    replaceTabSections
                case .brokenLinks:
                    brokenLinksTabSections
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.LinkManager.title,
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .cancellationAction
        )
        .accessibilityIdentifier("inventory_link_manager_sheet")
        .sheet(item: $pickerMode) { mode in
            LinkManagerItemPickerSheetView(
                mode: mode,
                snapshot: snapshot,
                excludingItemId: mode == .replacement ? source?.targetId : nil,
                onPickItem: { pickedItem in
                    pickerMode = nil
                    switch mode {
                    case .source:
                        source = InventoryLinkScanner.linkManagerSource(
                            for: pickedItem,
                            in: snapshot
                        )
                        bulkResult = nil
                    case .replacement:
                        replacementItem = pickedItem
                        bulkResult = nil
                    }
                }
            )
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
        }
        .alert(
            L10n.Shell.LinkManager.replaceConfirmTitle.key,
            isPresented: $confirmingReplace
        ) {
            Button(L10n.Shell.LinkManager.replaceConfirmButton.key, role: .destructive) {
                confirmingReplace = false
                startBulkReplace()
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                confirmingReplace = false
            }
        } message: {
            if let replacement = replacementItem {
                Text(
                    L10n.Shell.LinkManager.replaceConfirmMessage.formatted(
                        in: locale,
                        values: [
                            "count": "\(mutableMatches.count)",
                            "name": replacement.name,
                        ]
                    )
                )
            }
        }
        .alert(
            L10n.Shell.LinkManager.deleteBrokenConfirmTitle.key,
            isPresented: $confirmingDeleteBroken
        ) {
            Button(L10n.Shell.LinkManager.deleteBrokenConfirmButton.key, role: .destructive) {
                confirmingDeleteBroken = false
                startBulkDeleteBroken()
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                confirmingDeleteBroken = false
            }
        } message: {
            Text(
                L10n.Shell.LinkManager.deleteBrokenConfirmMessage.formatted(
                    in: locale,
                    values: ["count": "\(deletableBrokenLinks.count)"]
                )
            )
        }
        .onDisappear {
            crawlTask?.cancel()
            crawlTask = nil
            bulkTask?.cancel()
            bulkTask = nil
        }
    }

    // MARK: - Tab Selector

    private var tabSelectorBar: some View {
        HStack(spacing: 8) {
            tabButton(.findLinks, label: L10n.Shell.LinkManager.tabFindLinks, identifier: "link_manager_tab_find")
            tabButton(.replace, label: L10n.Shell.LinkManager.tabReplace, identifier: "link_manager_tab_replace")
            tabButton(.brokenLinks, label: L10n.Shell.LinkManager.tabBrokenLinks, identifier: "link_manager_tab_broken")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func tabButton(
        _ tab: LinkManagerTab,
        label: L10nKey,
        identifier: String
    ) -> some View {
        let isSelected = activeTab == tab
        return Button {
            activeTab = tab
        } label: {
            Text(label.key)
                .linkpointFont(.subheadline, weight: isSelected ? .semibold : .regular)
                .foregroundStyle(
                    isSelected
                        ? theme.scheme.onPrimaryContainer.color
                        : theme.scheme.onSurfaceVariant.color
                )
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                        .fill(
                            isSelected
                                ? theme.scheme.primaryContainer.color
                                : theme.scheme.surfaceContainerHigh.color
                        )
                )
        }
        .buttonStyle(.linkpointFocusable(cornerRadius: 10))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Crawl & Progress Banners

    @ViewBuilder
    private var crawlBannerSection: some View {
        if crawlProgress.isCrawling {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    AccessibleLoadingRow(
                        L10n.Shell.LinkManager.crawlingProgress.formatted(
                            in: locale,
                            values: [
                                "completed": "\(crawlProgress.completedFolders)",
                                "total": "\(max(crawlProgress.totalFolders, 1))",
                            ]
                        ),
                        font: .footnote
                    )
                    Button(L10n.Shell.LinkManager.cancelScan.key, role: .cancel) {
                        cancelCrawl()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("link_manager_cancel_crawl")
                }
            }
        } else if unloadedFolderCount > 0 {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        activeTab == .brokenLinks
                            ? L10n.Shell.LinkManager.crawlIncompleteBrokenWarning.localized(in: locale)
                            : L10n.Shell.LinkManager.unloadedFoldersWarning.formatted(
                                in: locale,
                                values: ["count": "\(unloadedFolderCount)"]
                            )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)

                    Button {
                        startCrawl()
                    } label: {
                        Label(
                            L10n.Shell.LinkManager.scanRemainingFolders.key,
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBulkRunning)
                    .accessibilityIdentifier("link_manager_scan_remaining")
                }
            }
        }
    }

    private func bulkProgressSection(_ progress: LinkBulkProgress) -> some View {
        let titleText = L10n.Shell.LinkManager.bulkProgressTitle.formatted(
            in: locale,
            values: [
                "completed": "\(progress.completedFolders)",
                "total": "\(max(progress.totalFolders, 1))",
            ]
        )
        let countsText = L10n.Shell.LinkManager.bulkProgressCounts.formatted(
            in: locale,
            values: [
                "succeeded": "\(progress.succeededCount)",
                "skipped": "\(progress.skippedCount)",
                "failed": "\(progress.failedCount)",
            ]
        )
        return Section {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleLoadingRow(titleText, font: .subheadline)
                if let folderName = progress.currentFolderName, !folderName.isEmpty {
                    Text(folderName)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(countsText)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                Button(L10n.Shell.LinkManager.cancelOperation.key, role: .destructive) {
                    cancelBulkOperation()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("link_manager_cancel_bulk")
            }
            .accessibilityIdentifier("link_manager_bulk_progress")
        }
    }

    private func bulkResultSection(_ result: LinkBulkOperationResult) -> some View {
        let countsText = L10n.Shell.LinkManager.bulkProgressCounts.formatted(
            in: locale,
            values: [
                "succeeded": "\(result.succeededCount)",
                "skipped": "\(result.skippedCount)",
                "failed": "\(result.failedCount)",
            ]
        )
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    result.cancelled
                        ? L10n.Shell.LinkManager.resultCancelledTitle.key
                        : L10n.Shell.LinkManager.resultCompleteTitle.key
                )
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
                Text(countsText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(Array(result.errors.prefix(3).enumerated()), id: \.offset) { _, error in
                    Text(error.debugMessage)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.error.color)
                }
                Button(L10n.Shell.LinkManager.dismissResult.key) {
                    bulkResult = nil
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("link_manager_dismiss_result")
            }
            .accessibilityIdentifier("link_manager_result_summary")
        }
    }

    // MARK: - Find Links Tab

    @ViewBuilder
    private var findLinksTabSections: some View {
        sourceSelectionSection

        if source != nil {
            Section {
                Text(
                    L10n.Shell.LinkManager.matchesSummary.formatted(
                        in: locale,
                        values: [
                            "total": "\(linkMatches.count)",
                            "mutable": "\(mutableMatches.count)",
                            "protected": "\(protectedMatchCount)",
                        ]
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("link_manager_matches_summary")
            }

            if linkMatches.isEmpty {
                Section {
                    Text(L10n.Shell.LinkManager.noLinksFound.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("link_manager_no_matches")
                }
            } else {
                ForEach(groupedMatches) { group in
                    Section(group.breadcrumb) {
                        ForEach(group.matches) { match in
                            linkMatchRow(match)
                        }
                    }
                }
            }
        }
    }

    private var sourceSelectionSection: some View {
        Section(L10n.Shell.LinkManager.sourceSectionTitle.key) {
            if let source {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(source.displayName)
                            .linkpointFont(.headline)
                            .lineLimit(2)
                        if source.isBrokenSource {
                            badgeCapsule(
                                L10n.Shell.LinkManager.brokenSourceBadge.key,
                                tint: theme.scheme.error.color
                            )
                        }
                    }
                    Text(source.folderBreadcrumb)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.vertical, 2)
            } else {
                Text(L10n.Shell.LinkManager.noSourceSelected.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button {
                pickerMode = .source
            } label: {
                Label(
                    source == nil
                        ? L10n.Shell.LinkManager.chooseSource.key
                        : L10n.Shell.LinkManager.changeSource.key,
                    systemImage: "magnifyingglass"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(isBulkRunning)
            .accessibilityIdentifier("link_manager_pick_source")
        }
    }

    private func linkMatchRow(_ match: LinkMatch) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(match.linkItem.name)
                    .linkpointFont(.body)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if match.isInCurrentOutfit {
                        badgeCapsule(
                            L10n.Shell.LinkManager.protectedCurrentOutfit.key,
                            tint: theme.scheme.secondary.color
                        )
                    }
                    if match.isInLibrary {
                        badgeCapsule(
                            L10n.Shell.LinkManager.protectedLibrary.key,
                            tint: theme.scheme.secondary.color
                        )
                    }
                    if match.preservesWearableLayerOrder {
                        badgeCapsule(
                            L10n.Shell.LinkManager.layerOrderPreserved.key,
                            tint: theme.scheme.primary.color
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                revealAndDismiss(match.linkItem)
            } label: {
                Label(
                    L10n.Shell.LinkManager.revealInInventory.key,
                    systemImage: "arrow.up.forward.square"
                )
                .linkpointFont(.footnote, weight: .medium)
                .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(
                L10n.Shell.LinkManager.revealInInventoryA11y.formatted(
                    in: locale,
                    values: ["name": match.linkItem.name]
                )
            )
            .accessibilityIdentifier("link_manager_reveal_\(match.linkItem.id.uuidString)")
        }
        .frame(minHeight: 48)
    }

    // MARK: - Replace Tab

    @ViewBuilder
    private var replaceTabSections: some View {
        if !commerceInventoryStore.supportsBulkLinkReplacement {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(L10n.Shell.LinkManager.ais3UnavailableTitle.key)
                            .linkpointFont(.headline)
                            .linkpointHeading(.h2)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                    Text(L10n.Shell.LinkManager.ais3UnavailableMessage.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("link_manager_ais3_unavailable")
            }
        }

        sourceSelectionSection

        if let source, source.isFolder {
            Section {
                Text(L10n.Shell.LinkManager.folderReplaceUnsupported.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section(L10n.Shell.LinkManager.replacementSectionTitle.key) {
                if let replacement = replacementItem {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(replacement.name)
                            .linkpointFont(.headline)
                            .lineLimit(2)
                        Text(InventoryLinkScanner.folderBreadcrumb(in: snapshot, folderId: replacement.parentId))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                } else {
                    Text(L10n.Shell.LinkManager.noReplacementSelected.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button {
                    pickerMode = .replacement
                } label: {
                    Label(
                        replacementItem == nil
                            ? L10n.Shell.LinkManager.chooseReplacement.key
                            : L10n.Shell.LinkManager.changeReplacement.key,
                        systemImage: "arrow.triangle.swap"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(isBulkRunning || !commerceInventoryStore.supportsBulkLinkReplacement)
                .accessibilityIdentifier("link_manager_pick_replacement")
            }

            if source != nil {
                Section {
                    Text(
                        L10n.Shell.LinkManager.replaceSummary.formatted(
                            in: locale,
                            values: [
                                "eligible": "\(mutableMatches.count)",
                                "protected": "\(protectedMatchCount)",
                            ]
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)

                    Button {
                        confirmingReplace = true
                    } label: {
                        Text(
                            L10n.Shell.LinkManager.replaceActionCount.formatted(
                                in: locale,
                                values: ["count": "\(mutableMatches.count)"]
                            )
                        )
                        .linkpointFont(.body, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        !commerceInventoryStore.supportsBulkLinkReplacement
                            || replacementItem == nil
                            || mutableMatches.isEmpty
                            || isBulkRunning
                    )
                    .accessibilityIdentifier("link_manager_replace_submit")
                }
            }
        }
    }

    // MARK: - Broken Links Tab

    @ViewBuilder
    private var brokenLinksTabSections: some View {
        Section {
            HStack(spacing: 8) {
                scopeButton(.myOutfits, label: L10n.Shell.LinkManager.scopeMyOutfits, identifier: "link_manager_scope_outfits")
                scopeButton(.allInventory, label: L10n.Shell.LinkManager.scopeAllInventory, identifier: "link_manager_scope_all")
            }
        }

        if brokenLinks.isEmpty {
            Section {
                Text(L10n.Shell.LinkManager.noBrokenLinksFound.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("link_manager_no_broken")
            }
        } else {
            Section {
                Button(role: .destructive) {
                    confirmingDeleteBroken = true
                } label: {
                    Text(
                        L10n.Shell.LinkManager.deleteBrokenActionCount.formatted(
                            in: locale,
                            values: ["count": "\(deletableBrokenLinks.count)"]
                        )
                    )
                    .linkpointFont(.body, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.scheme.error.color)
                .disabled(deletableBrokenLinks.isEmpty || isBulkRunning)
                .accessibilityIdentifier("link_manager_delete_broken_submit")
            }

            ForEach(groupedBrokenLinks) { group in
                Section(group.breadcrumb) {
                    ForEach(group.entries) { entry in
                        brokenLinkRow(entry)
                    }
                }
            }
        }
    }

    private func scopeButton(
        _ scope: BrokenLinkScope,
        label: L10nKey,
        identifier: String
    ) -> some View {
        let isSelected = brokenScope == scope
        return Button {
            brokenScope = scope
        } label: {
            Text(label.key)
                .linkpointFont(.footnote, weight: isSelected ? .semibold : .regular)
                .foregroundStyle(
                    isSelected
                        ? theme.scheme.onPrimaryContainer.color
                        : theme.scheme.onSurfaceVariant.color
                )
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    Capsule()
                        .fill(
                            isSelected
                                ? theme.scheme.primaryContainer.color
                                : theme.scheme.surfaceContainerHigh.color
                        )
                )
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func brokenLinkRow(_ entry: BrokenLinkEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.linkItem.name)
                    .linkpointFont(.body)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    badgeCapsule(
                        brokenReasonKey(entry.reason).key,
                        tint: theme.scheme.error.color
                    )
                    if entry.isInCurrentOutfit {
                        badgeCapsule(
                            L10n.Shell.LinkManager.protectedCurrentOutfit.key,
                            tint: theme.scheme.secondary.color
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                revealAndDismiss(entry.linkItem)
            } label: {
                Label(
                    L10n.Shell.LinkManager.revealInInventory.key,
                    systemImage: "arrow.up.forward.square"
                )
                .linkpointFont(.footnote, weight: .medium)
                .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(
                L10n.Shell.LinkManager.revealInInventoryA11y.formatted(
                    in: locale,
                    values: ["name": entry.linkItem.name]
                )
            )
            .accessibilityIdentifier("link_manager_broken_reveal_\(entry.linkItem.id.uuidString)")
        }
        .frame(minHeight: 48)
    }

    private func brokenReasonKey(_ reason: BrokenLinkReason) -> L10nKey {
        switch reason {
        case .targetMissing:
            return L10n.Shell.LinkManager.brokenReasonMissing
        case .nullOrZeroTarget:
            return L10n.Shell.LinkManager.brokenReasonNull
        case .selfOrCycle:
            return L10n.Shell.LinkManager.brokenReasonCycle
        }
    }

    private func badgeCapsule(_ text: LocalizedStringKey, tint: Color) -> some View {
        Text(text)
            .linkpointFont(.caption2, weight: .medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
    }

    // MARK: - Grouping Helpers

    private var groupedMatches: [GroupedLinkMatches] {
        var order: [String] = []
        var map: [String: [LinkMatch]] = [:]
        for match in linkMatches {
            if map[match.folderBreadcrumb] == nil {
                order.append(match.folderBreadcrumb)
                map[match.folderBreadcrumb] = [match]
            } else {
                map[match.folderBreadcrumb]?.append(match)
            }
        }
        return order.compactMap { crumb in
            map[crumb].map { GroupedLinkMatches(breadcrumb: crumb, matches: $0) }
        }
    }

    private var groupedBrokenLinks: [GroupedBrokenLinks] {
        var order: [String] = []
        var map: [String: [BrokenLinkEntry]] = [:]
        for entry in brokenLinks {
            if map[entry.folderBreadcrumb] == nil {
                order.append(entry.folderBreadcrumb)
                map[entry.folderBreadcrumb] = [entry]
            } else {
                map[entry.folderBreadcrumb]?.append(entry)
            }
        }
        return order.compactMap { crumb in
            map[crumb].map { GroupedBrokenLinks(breadcrumb: crumb, entries: $0) }
        }
    }

    // MARK: - Actions

    private func startCrawl() {
        crawlTask?.cancel()
        crawlTask = Task { @MainActor in
            _ = await commerceInventoryStore.crawlUnloadedInventoryFolders { progress in
                crawlProgress = progress
            }
            crawlTask = nil
        }
    }

    private func cancelCrawl() {
        crawlTask?.cancel()
        crawlTask = nil
        crawlProgress = InventoryLinkCrawlProgress(
            completedFolders: crawlProgress.completedFolders,
            totalFolders: crawlProgress.totalFolders,
            isCrawling: false,
            isComplete: false,
            errorCount: crawlProgress.errorCount
        )
    }

    private func startBulkReplace() {
        guard let replacement = replacementItem else { return }
        let targetLinks = linkMatches.map(\.linkItem)
        guard !targetLinks.isEmpty else { return }

        bulkTask?.cancel()
        bulkResult = nil
        bulkTask = Task { @MainActor in
            let result = await commerceInventoryStore.replaceInventoryLinks(
                links: targetLinks,
                replacementTarget: replacement,
                onProgress: { progress in
                    Task { @MainActor in
                        bulkProgress = progress
                    }
                }
            )
            bulkProgress = nil
            bulkResult = result
            bulkTask = nil
        }
    }

    private func startBulkDeleteBroken() {
        let targetLinks = brokenLinks.map(\.linkItem)
        guard !targetLinks.isEmpty else { return }

        bulkTask?.cancel()
        bulkResult = nil
        bulkTask = Task { @MainActor in
            let result = await commerceInventoryStore.deleteInventoryLinks(
                links: targetLinks,
                onProgress: { progress in
                    Task { @MainActor in
                        bulkProgress = progress
                    }
                }
            )
            bulkProgress = nil
            bulkResult = result
            bulkTask = nil
        }
    }

    private func cancelBulkOperation() {
        bulkTask?.cancel()
    }

    private func revealAndDismiss(_ link: InventoryItemInfo) {
        dismiss()
        onRevealLink(link)
    }
}

// MARK: - Searchable Item Picker Sheet

private struct LinkManagerItemPickerSheetView: View {
    @Environment(\.linkpointTheme) private var theme
    let mode: LinkManagerPickerMode
    let snapshot: InventorySnapshot
    let excludingItemId: UUID?
    let onPickItem: (InventoryItemInfo) -> Void

    @State private var query = ""

    private var candidateItems: [InventoryItemInfo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var items: [InventoryItemInfo] = []
        var seen = Set<UUID>()
        for (folderId, folderItems) in snapshot.items {
            if InventoryLinkScanner.isLibraryFolder(folderId, in: snapshot) { continue }
            if snapshot.isCurrentOutfitFolder(folderId) { continue }
            if snapshot.isInTrashSubtree(folderId) { continue }
            for item in folderItems {
                if mode == .replacement && InventoryLinkScanner.isLink(item) { continue }
                if let excludingItemId, item.id == excludingItemId { continue }
                if !trimmed.isEmpty && !item.name.localizedCaseInsensitiveContains(trimmed) {
                    continue
                }
                if seen.insert(item.id).inserted {
                    items.append(item)
                }
            }
        }
        items.sort {
            let cmp = $0.name.localizedCaseInsensitiveCompare($1.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return $0.id.uuidString < $1.id.uuidString
        }
        return Array(items.prefix(150))
    }

    var body: some View {
        List {
            Section {
                // Bevel per-field adoption
                // (mirror cycle 1238): the
                // link-manager picker
                // search well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the picker sheet. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.LinkManager.pickerSearchLabel.key,
                    text: $query,
                    prompt: L10n.Shell.LinkManager.pickerSearchPrompt.key,
                    accessibilityIdentifier: "link_manager_picker_search",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
            }

            Section {
                if candidateItems.isEmpty {
                    Text(L10n.Shell.LinkManager.pickerNoResults.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                } else {
                    ForEach(candidateItems) { item in
                        Button {
                            onPickItem(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .linkpointFont(.body)
                                    .lineLimit(2)
                                Text(
                                    InventoryLinkScanner.folderBreadcrumb(
                                        in: snapshot,
                                        folderId: item.parentId
                                    )
                                )
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.linkpointFocusable)
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: mode == .source
                ? L10n.Shell.LinkManager.pickerSourceTitle
                : L10n.Shell.LinkManager.pickerReplacementTitle,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction
        )
    }
}
